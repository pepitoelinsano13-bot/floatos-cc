-- FloatPrint: Multi-page Book Printer for CC: Tweaked Printer peripheral
-- Auto-detects printer on any side, paginates 25x21 pages, supports tray-full pause & resume

local ui = require("floatos.lib.ui")

local printerApp = {}

local MAX_BOOK_PAGES = 16

local function findPrinter()
  if not peripheral or not peripheral.getNames then return nil, nil end
  for _, side in ipairs(peripheral.getNames()) do
    if peripheral.getType(side) == "printer" then
      local p = peripheral.wrap(side)
      if p then return p, side end
    end
  end
  return nil, nil
end

local function listPrintableFiles()
  local out = {}
  local function scan(dir, depth)
    if depth > 2 or not fs.exists(dir) or not fs.isDir(dir) then return end
    local names = fs.list(dir)
    table.sort(names)
    for _, name in ipairs(names) do
      local full = fs.combine(dir, name)
      if fs.isDir(full) then
        if name ~= "rom" and name ~= "data" and string.sub(name, 1, 1) ~= "." then
          scan(full, depth + 1)
        end
      else
        local low = string.lower(name)
        if string.match(low, "%.txt$") or string.match(low, "%.md$") or string.match(low, "%.lua$") or string.match(low, "%.cfg$") or dir == "/floatos/downloads" then
          out[#out + 1] = full
        end
      end
    end
  end
  scan("/", 0)
  return out
end

local function paginate(title, text, pageW, pageH)
  pageW = math.max(12, tonumber(pageW) or 25)
  pageH = math.max(6, tonumber(pageH) or 21)
  local bodyLines = {}
  local raw = tostring(text or "")
  for line in string.gmatch(raw .. "\n", "([^\n]*)\n") do
    if #line == 0 then
      bodyLines[#bodyLines + 1] = ""
    else
      local wrapped = ui.wrapText(line, pageW)
      for _, wl in ipairs(wrapped) do
        bodyLines[#bodyLines + 1] = wl
      end
    end
  end
  if #bodyLines == 0 then
    bodyLines[1] = "(empty)"
  end

  local pages = {}
  local idx = 1
  local pageNum = 1
  while idx <= #bodyLines do
    local lines = {}
    local cap = pageH - 2 -- leave 1 blank/footer row for "Pg i/N"
    if pageNum == 1 and title and #title > 0 then
      lines[#lines + 1] = ui.truncate(title, pageW)
      lines[#lines + 1] = string.rep("-", math.min(pageW, math.max(4, #title)))
      cap = pageH - 4
    end
    for _ = 1, math.max(1, cap) do
      if idx > #bodyLines then break end
      lines[#lines + 1] = bodyLines[idx]
      idx = idx + 1
    end
    pages[#pages + 1] = lines
    pageNum = pageNum + 1
  end

  local total = #pages
  local volCount = math.ceil(total / MAX_BOOK_PAGES)
  local formatted = {}
  for i, lines in ipairs(pages) do
    local vol = math.floor((i - 1) / MAX_BOOK_PAGES) + 1
    local pageTitle = ui.truncate(title or "FloatBook", 20)
    if volCount > 1 then
      pageTitle = ui.truncate(title or "FloatBook", 14) .. " V" .. tostring(vol)
    end
    formatted[i] = {
      lines = lines,
      footer = "Pg " .. tostring(i) .. "/" .. tostring(total),
      pageTitle = pageTitle,
    }
  end
  return formatted, pageW, pageH
end

local function refreshPrinter(st)
  local p, side = findPrinter()
  st.printer = p
  st.printerSide = side
  if p then
    local okI, ink = pcall(p.getInkLevel)
    local okP, paper = pcall(p.getPaperLevel)
    local okS, pw, ph = pcall(p.getPageSize)
    st.ink = okI and tonumber(ink) or 0
    st.paper = okP and tonumber(paper) or 0
    st.pageW = (okS and tonumber(pw)) or 25
    st.pageH = (okS and tonumber(ph)) or 21
  else
    st.ink = 0
    st.paper = 0
    st.pageW = 25
    st.pageH = 21
  end
end

local function rebuildPages(st)
  st.pages = paginate(st.title, st.text, st.pageW, st.pageH)
  if st.previewIdx > #st.pages then st.previewIdx = #st.pages end
  if st.previewIdx < 1 then st.previewIdx = 1 end
end

local function loadFromFile(st, path)
  if not path or not fs.exists(path) or fs.isDir(path) then
    st.status = "File not found"
    return false
  end
  local f = fs.open(path, "r")
  if not f then
    st.status = "Cannot open file"
    return false
  end
  st.text = f.readAll() or ""
  f.close()
  st.title = fs.getName(path)
  st.status = "Loaded " .. st.title
  rebuildPages(st)
  return true
end

local function runPrintStep(st, sys)
  refreshPrinter(st)
  if not st.printer then
    st.printing = false
    st.paused = true
    st.status = "No printer attached!"
    return
  end
  local p = st.printer
  local total = #st.pages
  if total == 0 then
    rebuildPages(st)
    total = #st.pages
  end
  st.printing = true
  st.paused = false

  while st.nextPage <= total do
    -- Attempt to start a new page (fails if tray full [6 pages] or out of ink/paper)
    local okNew, started = pcall(p.newPage)
    if not okNew or not started then
      st.paused = true
      st.printing = false
      refreshPrinter(st)
      local reason = "empty output tray"
      if st.paper <= 0 then reason = "add paper"
      elseif st.ink <= 0 then reason = "add ink"
      end
      st.status = "Paused Pg " .. st.nextPage .. "/" .. total .. ": " .. reason
      if sys and sys.notify then
        sys.notify.push("FloatPrint", st.status, { kind = "warn", duration = 5 })
      end
      return
    end

    local pg = st.pages[st.nextPage]
    pcall(p.setPageTitle, pg.pageTitle)
    for row, line in ipairs(pg.lines) do
      if row < st.pageH then
        pcall(p.setCursorPos, 1, row)
        pcall(p.write, line)
      end
    end
    local fx = math.max(1, st.pageW - #pg.footer + 1)
    pcall(p.setCursorPos, fx, st.pageH)
    pcall(p.write, pg.footer)
    local okEnd, ended = pcall(p.endPage)
    if not okEnd or not ended then
      st.paused = true
      st.printing = false
      refreshPrinter(st)
      st.status = "Paused Pg " .. st.nextPage .. "/" .. total .. ": check tray/ink"
      return
    end
    st.nextPage = st.nextPage + 1
  end

  st.printing = false
  st.paused = false
  st.nextPage = 1
  refreshPrinter(st)
  st.status = "Printed " .. total .. " page(s)! Craft w/ String"
  if sys and sys.notify then
    sys.notify.push("FloatPrint", "Done! " .. total .. " page(s) printed", { kind = "msg", duration = 5 })
  end
end

function printerApp.init(win, sys, args)
  local st = {
    tab = "compose", -- "compose", "files", "preview"
    title = "My FloatBook",
    text = "Hello from FloatOS!\n\nConnect a CC:Tweaked Printer to any side, add Paper and Ink, then tap Print Book.\n\nTip: Craft printed pages with String to bind a Printed Book.",
    editing = nil, -- "title" or "text"
    pages = {},
    previewIdx = 1,
    files = {},
    fileScroll = 0,
    printer = nil,
    printerSide = nil,
    ink = 0,
    paper = 0,
    pageW = 25,
    pageH = 21,
    printing = false,
    paused = false,
    nextPage = 1,
    status = "Ready",
  }
  win.state = st
  refreshPrinter(st)
  if args then
    if args.path then
      loadFromFile(st, args.path)
    end
    if args.title then st.title = tostring(args.title) end
    if args.text then st.text = tostring(args.text) end
  end
  rebuildPages(st)
end

function printerApp.onOpenArgs(win, args)
  local st = win.state
  if not args then return end
  refreshPrinter(st)
  if args.path then
    loadFromFile(st, args.path)
  end
  if args.title then st.title = tostring(args.title) end
  if args.text then st.text = tostring(args.text) end
  st.nextPage = 1
  st.paused = false
  st.tab = "compose"
  rebuildPages(st)
end

function printerApp.onBackgroundEvent(win, ev)
  if ev.type == "peripheral" or ev.type == "peripheral_detach" then
    refreshPrinter(win.state)
  end
end

function printerApp.draw(win, comp, roles)
  local st = win.state
  local x, y, w, h = win.cx, win.cy, win.cw, win.ch

  -- Tab strip
  comp.fillRect(x, y, w, 1, roles.surfaceAlt, roles.text, " ")
  local tabs = {
    { id = "compose", lbl = "Compose" },
    { id = "files",   lbl = "Files" },
    { id = "preview", lbl = "Preview" },
  }
  local tx = x + 1
  for _, t in ipairs(tabs) do
    local act = (st.tab == t.id)
    ui.drawButton(comp, win.hm, "pr_tab", tx, y, #t.lbl + 2, t.lbl, act and roles.selFg or roles.text, act and roles.accent or roles.btnBg, { tab = t.id })
    tx = tx + #t.lbl + 3
  end

  -- Printer hardware status strip
  local sy = y + 1
  if st.printer then
    comp.fillRect(x, sy, w, 1, roles.barBg, roles.success, " ")
    local info = "\7 " .. tostring(st.printerSide) .. " | Ink:" .. st.ink .. " Paper:" .. st.paper .. " | " .. #st.pages .. "pg"
    comp.drawText(x + 1, sy, ui.truncate(info, w - 8), roles.success, roles.barBg)
  else
    comp.fillRect(x, sy, w, 1, roles.danger, colors.white, " ")
    comp.drawText(x + 1, sy, ui.truncate("No printer found! Attach on any side", w - 8), colors.white, roles.danger)
  end
  ui.drawButton(comp, win.hm, "pr_ref", x + w - 6, sy, 5, "Ref", roles.text, roles.btnBg)

  local by = y + 2
  local bh = math.max(1, h - 4)

  if st.tab == "compose" then
    comp.drawText(x + 1, by, "Book Title:", roles.accent, roles.surface)
    ui.drawInput(comp, win.hm, "pr_title", x + 1, by + 1, math.max(10, w - 2), st.title, "Book title...", st.editing == "title", roles)

    comp.drawText(x + 1, by + 3, "Text (tap to edit/add line):", roles.accent, roles.surface)
    local boxH = math.max(2, bh - 5)
    comp.fillRect(x + 1, by + 4, math.max(8, w - 2), boxH, roles.inputBg, roles.inputFg, " ")
    win.hm.add("pr_text", x + 1, by + 4, math.max(8, w - 2), boxH)
    local lines = ui.wrapText(st.text, math.max(8, w - 4))
    for i = 1, math.min(#lines, boxH) do
      comp.drawText(x + 2, by + 3 + i, lines[i], st.editing == "text" and roles.accent or roles.inputFg, roles.inputBg, w - 4)
    end

  elseif st.tab == "files" then
    comp.drawText(x + 1, by, "Select a file to print:", roles.accent, roles.surface)
    local listH = math.max(1, bh - 2)
    local maxS = math.max(0, #st.files - listH)
    if st.fileScroll > maxS then st.fileScroll = maxS end
    if #st.files == 0 then
      comp.drawText(x + 2, by + 2, "No printable files found.", roles.textMuted, roles.surface)
    else
      for row = 0, listH - 1 do
        local p = st.files[st.fileScroll + row + 1]
        if p then
          ui.drawButton(comp, win.hm, "pr_pick", x + 1, by + 1 + row, math.max(10, w - 2), p, roles.text, roles.surfaceAlt, { path = p })
        end
      end
    end

  elseif st.tab == "preview" then
    local pg = st.pages[st.previewIdx]
    local total = #st.pages
    ui.drawButton(comp, win.hm, "pr_prev", x + 1, by, 6, "<Prev", roles.text, roles.btnBg)
    comp.drawTextCenter(x + 7, by, math.max(6, w - 14), "Pg " .. st.previewIdx .. "/" .. math.max(1, total), roles.accent, roles.surface)
    ui.drawButton(comp, win.hm, "pr_next", x + w - 7, by, 6, "Next>", roles.text, roles.btnBg)

    local pw = math.min(w - 2, st.pageW)
    local px = x + math.floor((w - pw) / 2)
    local py = by + 1
    local ph = math.max(1, bh - 1)
    comp.fillRect(px, py, pw, ph, colors.white, colors.black, " ")
    if pg then
      for i = 1, math.min(#pg.lines, ph - 1) do
        comp.drawText(px, py + i - 1, ui.truncate(pg.lines[i], pw), colors.black, colors.white, pw)
      end
      comp.drawText(px + math.max(0, pw - #pg.footer), py + ph - 1, pg.footer, colors.gray, colors.white, pw)
    end
  end

  -- Bottom action bar + status
  local barY = y + h - 2
  comp.fillRect(x, barY, w, 2, roles.barBg, roles.text, " ")
  if st.paused then
    ui.drawButton(comp, win.hm, "pr_cont", x + 1, barY, 12, "Continue", colors.black, roles.warning)
    ui.drawButton(comp, win.hm, "pr_cancel", x + 14, barY, 9, "Cancel", colors.white, roles.danger)
  else
    ui.drawButton(comp, win.hm, "pr_print", x + 1, barY, 13, "Print Book", colors.black, st.printer and roles.success or roles.surfaceAlt)
    ui.drawButton(comp, win.hm, "pr_prevtab", x + 15, barY, 9, "Preview", roles.text, roles.btnBg)
    ui.drawButton(comp, win.hm, "pr_clear", x + 25, barY, 7, "Clear", colors.white, roles.danger)
  end
  comp.drawText(x + 1, barY + 1, ui.truncate(st.status, w - 2), st.paused and roles.warning or roles.textMuted, roles.barBg)
end

function printerApp.onEvent(win, ev, sys)
  local st = win.state
  if ev.type == "scroll" and st.tab == "files" then
    st.fileScroll = math.max(0, st.fileScroll + (ev.param or 0))
    return
  elseif ev.type == "char" and st.editing then
    if st.editing == "title" then
      st.title = st.title .. ev.char
    else
      st.text = st.text .. ev.char
    end
    rebuildPages(st)
    return
  elseif ev.type == "paste" and st.editing then
    if st.editing == "title" then
      st.title = st.title .. tostring(ev.text or "")
    else
      st.text = st.text .. tostring(ev.text or "")
    end
    rebuildPages(st)
    return
  elseif ev.type == "key" and st.editing then
    if ev.key == keys.backspace then
      if st.editing == "title" then
        st.title = string.sub(st.title, 1, math.max(0, #st.title - 1))
      else
        st.text = string.sub(st.text, 1, math.max(0, #st.text - 1))
      end
      rebuildPages(st)
    elseif ev.key == keys.enter then
      if st.editing == "title" then
        st.editing = nil
      else
        st.text = st.text .. "\n"
        rebuildPages(st)
      end
    elseif ev.key == keys.escape then
      st.editing = nil
    end
    return
  end

  if (ev.type == "touch" or ev.type == "click") and ev.hit then
    local id = ev.hit.id
    if id == "pr_tab" and ev.hit.data then
      st.tab = ev.hit.data.tab
      st.editing = nil
      if st.tab == "files" then
        st.files = listPrintableFiles()
      elseif st.tab == "preview" then
        rebuildPages(st)
      end
    elseif id == "pr_ref" then
      refreshPrinter(st)
      rebuildPages(st)
      st.status = st.printer and ("Printer ready on " .. st.printerSide) or "No printer detected"
    elseif id == "pr_title" then
      st.editing = "title"
      if ev.type == "touch" then
        sys.osk.open({
          label = "Book Title",
          value = st.title,
          winId = win.id,
          onChar = function(ch) st.title = st.title .. ch; rebuildPages(st); sys.requestRedraw() end,
          onKey = function(k)
            if k == keys.backspace then st.title = string.sub(st.title, 1, math.max(0, #st.title - 1)) end
            rebuildPages(st); sys.requestRedraw()
          end,
        })
      end
    elseif id == "pr_text" then
      st.editing = "text"
      if ev.type == "touch" then
        sys.osk.open({
          label = "Add text",
          value = "",
          winId = win.id,
          onChar = function(ch) st.text = st.text .. ch; rebuildPages(st); sys.requestRedraw() end,
          onKey = function(k)
            if k == keys.backspace then st.text = string.sub(st.text, 1, math.max(0, #st.text - 1))
            elseif k == keys.enter then st.text = st.text .. "\n" end
            rebuildPages(st); sys.requestRedraw()
          end,
        })
      end
    elseif id == "pr_pick" and ev.hit.data then
      if loadFromFile(st, ev.hit.data.path) then
        st.nextPage = 1
        st.paused = false
        st.tab = "compose"
      end
    elseif id == "pr_prev" then
      st.previewIdx = math.max(1, st.previewIdx - 1)
    elseif id == "pr_next" then
      st.previewIdx = math.min(#st.pages, st.previewIdx + 1)
    elseif id == "pr_prevtab" then
      rebuildPages(st)
      st.tab = "preview"
    elseif id == "pr_clear" then
      st.text = ""
      st.nextPage = 1
      st.paused = false
      st.status = "Cleared"
      rebuildPages(st)
    elseif id == "pr_print" then
      st.nextPage = 1
      rebuildPages(st)
      runPrintStep(st, sys)
    elseif id == "pr_cont" then
      runPrintStep(st, sys)
    elseif id == "pr_cancel" then
      st.paused = false
      st.printing = false
      st.nextPage = 1
      st.status = "Print cancelled"
    end
  end
end

return printerApp

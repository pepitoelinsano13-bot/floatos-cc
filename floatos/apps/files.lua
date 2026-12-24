-- FloatFiles: File manager with Edit, Run, New, Mkdir, Delete, and Mesh Send

local ui = require("floatos.lib.ui")

local files = {}

local function listDir(path)
  local entries = {}
  if not fs.exists(path) or not fs.isDir(path) then
    return entries
  end
  local names = fs.list(path)
  local dirs, regular = {}, {}
  for _, name in ipairs(names) do
    local full = fs.combine(path, name)
    local isD = fs.isDir(full)
    local sz = 0
    if not isD and fs.getSize then
      local ok, s = pcall(fs.getSize, full)
      if ok then sz = s or 0 end
    end
    local rec = { name = name, path = full, isDir = isD, size = sz }
    if isD then dirs[#dirs + 1] = rec else regular[#regular + 1] = rec end
  end
  table.sort(dirs, function(a, b) return a.name < b.name end)
  table.sort(regular, function(a, b) return a.name < b.name end)
  for _, d in ipairs(dirs) do entries[#entries + 1] = d end
  for _, f in ipairs(regular) do entries[#entries + 1] = f end
  return entries
end

function files.init(win, sys, args)
  local p = (args and args.path) or "/"
  win.state = {
    path = p,
    entries = listDir(p),
    selected = nil,
    scroll = 0,
    mode = "browse", -- "browse", "newfile", "mkdir", "send"
    nameInput = "",
  }
end

function files.onOpenArgs(win, args)
  if args and args.path then
    win.state.path = args.path
    win.state.entries = listDir(args.path)
    win.state.selected = nil
    win.state.scroll = 0
  end
end

function files.draw(win, comp, roles, sys)
  local st = win.state
  local x, y, w, h = win.cx, win.cy, win.cw, win.ch

  -- Top breadcrumb bar
  comp.fillRect(x, y, w, 1, roles.surfaceAlt, roles.text, " ")
  ui.drawButton(comp, win.hm, "fs_up", x, y, 4, "Up", roles.selFg, roles.accent)
  ui.drawButton(comp, win.hm, "fs_refresh", x + w - 4, y, 4, "Ref", roles.text, roles.btnBg)
  comp.drawText(x + 5, y, ui.truncate(st.path, math.max(4, w - 10)), roles.text, roles.surfaceAlt)

  -- Modal modes
  if st.mode == "newfile" or st.mode == "mkdir" then
    comp.fillRect(x, y + 2, w, h - 2, roles.surface, roles.text, " ")
    local title = (st.mode == "mkdir") and "New folder name:" or "New file name:"
    comp.drawText(x + 2, y + 3, title, roles.accent, roles.surface, w - 4)
    ui.drawInput(comp, win.hm, "fs_name_inp", x + 2, y + 5, math.max(10, w - 4), st.nameInput, "name...", true, roles)
    ui.drawButton(comp, win.hm, "fs_modal_ok", x + 2, y + 7, 10, "Create", roles.selFg, roles.success)
    ui.drawButton(comp, win.hm, "fs_modal_cancel", x + 13, y + 7, 10, "Cancel", colors.white, roles.danger)
    return
  elseif st.mode == "send" then
    comp.fillRect(x, y + 2, w, h - 2, roles.surface, roles.text, " ")
    comp.drawText(x + 2, y + 2, "Send " .. ui.truncate(st.selected or "", w - 8) .. " to:", roles.accent, roles.surface, w - 4)
    ui.drawButton(comp, win.hm, "fs_modal_cancel", x + w - 8, y + 2, 7, "Back", colors.white, roles.danger)
    local peers = sys.net.sortedPeers()
    if #peers == 0 then
      comp.drawText(x + 2, y + 4, "No FloatMesh peers discovered.", roles.textMuted, roles.surface, w - 4)
    else
      local ry = y + 4
      for _, p in ipairs(peers) do
        if ry < y + h - 1 then
          local lbl = (p.online and "[ON] " or "[--] ") .. p.username .. " (#" .. p.id .. ")"
          ui.drawButton(comp, win.hm, "fs_send_peer", x + 2, ry, math.max(12, w - 4), lbl, roles.text, roles.surfaceAlt, { peerId = p.id })
          ry = ry + 1
        end
      end
    end
    return
  end

  -- File list area
  local listTop = y + 1
  local listH = math.max(1, h - 3)
  local maxScroll = math.max(0, #st.entries - listH)
  if st.scroll > maxScroll then st.scroll = maxScroll end
  if st.scroll < 0 then st.scroll = 0 end

  for row = 0, listH - 1 do
    local entry = st.entries[st.scroll + row + 1]
    if entry then
      local sel = (st.selected == entry.path)
      local bg = sel and roles.selBg or roles.surface
      local fg = sel and roles.selFg or (entry.isDir and roles.accent or roles.text)
      local prefix = entry.isDir and "\16 [" or "  "
      local suffix = entry.isDir and "]" or ""
      local rightStr = entry.isDir and "DIR" or ui.formatBytes(entry.size)
      comp.fillRect(x, listTop + row, w, 1, bg, fg, " ")
      comp.drawText(x + 1, listTop + row, ui.truncate(prefix .. entry.name .. suffix, math.max(4, w - #rightStr - 3)), fg, bg)
      comp.drawText(x + w - #rightStr - 1, listTop + row, rightStr, sel and roles.selFg or roles.textMuted, bg)
      win.hm.add("fs_item", x, listTop + row, w, 1, entry)
    end
  end

  -- Action toolbar
  local barY = y + h - 2
  comp.fillRect(x, barY, w, 2, roles.barBg, roles.text, " ")
  local bx = x + 1
  ui.drawButton(comp, win.hm, "fs_new", bx, barY, 5, "New", roles.text, roles.btnBg); bx = bx + 6
  ui.drawButton(comp, win.hm, "fs_mkdir", bx, barY, 5, "Dir", roles.text, roles.btnBg); bx = bx + 6
  if st.selected and not fs.isDir(st.selected) then
    ui.drawButton(comp, win.hm, "fs_edit", bx, barY, 6, "Edit", roles.selFg, roles.accent); bx = bx + 7
    if string.sub(st.selected, -4) == ".lua" and bx + 5 <= x + w then
      ui.drawButton(comp, win.hm, "fs_run", bx, barY, 5, "Run", colors.black, roles.success); bx = bx + 6
    end
    if bx + 6 <= x + w then
      ui.drawButton(comp, win.hm, "fs_send", bx, barY, 6, "Send", colors.white, roles.accentAlt); bx = bx + 7
    end
    if bx + 4 <= x + w then
      ui.drawButton(comp, win.hm, "fs_prt", bx, barY, 4, "Prt", colors.black, colors.white); bx = bx + 5
    end
  end
  if st.selected and bx + 5 <= x + w then
    ui.drawButton(comp, win.hm, "fs_del", bx, barY, 5, "Del", colors.white, roles.danger)
  end

  local free = fs.getFreeSpace and fs.getFreeSpace("/") or 0
  comp.drawText(x + 1, barY + 1, ui.truncate("Free: " .. ui.formatBytes(free) .. " | " .. tostring(#st.entries) .. " items", w - 2), roles.textMuted, roles.barBg)
end

function files.onEvent(win, ev, sys)
  local st = win.state
  if ev.type == "scroll" then
    st.scroll = math.max(0, st.scroll + (ev.param or 0))
    return
  elseif ev.type == "char" and (st.mode == "newfile" or st.mode == "mkdir") then
    st.nameInput = st.nameInput .. ev.char
    return
  elseif ev.type == "key" and (st.mode == "newfile" or st.mode == "mkdir") then
    if ev.key == keys.backspace then
      st.nameInput = string.sub(st.nameInput, 1, math.max(0, #st.nameInput - 1))
    elseif ev.key == keys.enter then
      local target = fs.combine(st.path, st.nameInput)
      if #st.nameInput > 0 then
        if st.mode == "mkdir" then
          pcall(fs.makeDir, target)
        else
          local f = fs.open(target, "w")
          if f then f.close() end
        end
        st.entries = listDir(st.path)
      end
      st.mode = "browse"
      st.nameInput = ""
    end
    return
  end

  if (ev.type == "touch" or ev.type == "click") and ev.hit then
    local id = ev.hit.id
    if id == "fs_up" then
      local parent = fs.getDir(st.path)
      if parent == "" then parent = "/" end
      if string.sub(parent, 1, 1) ~= "/" then parent = "/" .. parent end
      st.path = parent
      st.entries = listDir(st.path)
      st.selected = nil
      st.scroll = 0
    elseif id == "fs_refresh" then
      st.entries = listDir(st.path)
    elseif id == "fs_item" and ev.hit.data then
      local item = ev.hit.data
      if st.selected == item.path and item.isDir then
        st.path = item.path
        st.entries = listDir(st.path)
        st.selected = nil
        st.scroll = 0
      else
        st.selected = item.path
      end
    elseif id == "fs_new" then
      st.mode = "newfile"
      st.nameInput = ""
    elseif id == "fs_mkdir" then
      st.mode = "mkdir"
      st.nameInput = ""
    elseif id == "fs_name_inp" and ev.type == "touch" then
      sys.osk.open({
        label = st.mode == "mkdir" and "Folder" or "File",
        value = st.nameInput,
        winId = win.id,
        onChar = function(ch) st.nameInput = st.nameInput .. ch; sys.requestRedraw() end,
        onKey = function(k)
          if k == keys.backspace then st.nameInput = string.sub(st.nameInput, 1, math.max(0, #st.nameInput - 1)) end
          sys.requestRedraw()
        end,
      })
    elseif id == "fs_modal_cancel" then
      st.mode = "browse"
      st.nameInput = ""
    elseif id == "fs_modal_ok" then
      if #st.nameInput > 0 then
        local target = fs.combine(st.path, st.nameInput)
        if st.mode == "mkdir" then
          pcall(fs.makeDir, target)
        else
          local f = fs.open(target, "w")
          if f then f.close() end
        end
        st.entries = listDir(st.path)
      end
      st.mode = "browse"
      st.nameInput = ""
    elseif id == "fs_edit" and st.selected then
      sys.launchApp("editor", { path = st.selected })
    elseif id == "fs_prt" and st.selected then
      sys.launchApp("printer", { path = st.selected })
    elseif id == "fs_run" and st.selected then
      sys.launchApp("terminal", { cmd = st.selected })
    elseif id == "fs_del" and st.selected then
      if st.selected ~= "/startup.lua" and st.selected ~= "/floatos" then
        pcall(fs.delete, st.selected)
        st.selected = nil
        st.entries = listDir(st.path)
      else
        sys.notify.push("FloatFiles", "Protected system path", { kind = "warn", duration = 3 })
      end
    elseif id == "fs_send" and st.selected then
      st.mode = "send"
    elseif id == "fs_send_peer" and ev.hit.data then
      local ok, info = sys.net.offerFile(ev.hit.data.peerId, st.selected)
      if ok then
        sys.notify.push("FloatFiles", "Offered " .. tostring(info), { kind = "info", duration = 4 })
      else
        sys.notify.push("FloatFiles", tostring(info), { kind = "error", duration = 4 })
      end
      st.mode = "browse"
    end
  end
end

return files

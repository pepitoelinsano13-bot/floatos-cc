-- FloatCode: Multi-line Lua & text editor with basic syntax coloring

local ui = require("floatos.lib.ui")

local editor = {}

local KEYWORDS = {
  ["local"] = true, ["function"] = true, ["end"] = true, ["if"] = true,
  ["then"] = true, ["else"] = true, ["elseif"] = true, ["for"] = true,
  ["while"] = true, ["do"] = true, ["repeat"] = true, ["until"] = true,
  ["return"] = true, ["break"] = true, ["and"] = true, ["or"] = true,
  ["not"] = true, ["true"] = true, ["false"] = true, ["nil"] = true,
  ["in"] = true,
}

local function loadLines(path)
  local lines = {}
  if path and fs.exists(path) and not fs.isDir(path) then
    local f = fs.open(path, "r")
    if f then
      while true do
        local l = f.readLine()
        if l == nil then break end
        lines[#lines + 1] = l
      end
      f.close()
    end
  end
  if #lines == 0 then lines[1] = "" end
  return lines
end

function editor.init(win, sys, args)
  local p = (args and args.path) or "/untitled.lua"
  win.state = {
    path = p,
    lines = loadLines(p),
    cx = 1,
    cy = 1,
    scrollY = 0,
    scrollX = 0,
    dirty = false,
    status = "Ready",
  }
end

function editor.onOpenArgs(win, args)
  if args and args.path then
    win.state.path = args.path
    win.state.lines = loadLines(args.path)
    win.state.cx = 1
    win.state.cy = 1
    win.state.scrollY = 0
    win.state.dirty = false
    win.state.status = "Loaded " .. fs.getName(args.path)
  end
end

local function saveFile(st)
  local dir = fs.getDir(st.path)
  if dir and dir ~= "" and not fs.exists(dir) then fs.makeDir(dir) end
  local f = fs.open(st.path, "w")
  if not f then
    st.status = "Save failed!"
    return false
  end
  for i, line in ipairs(st.lines) do
    f.write(line)
    if i < #st.lines then f.write("\n") end
  end
  f.close()
  st.dirty = false
  st.status = "Saved!"
  return true
end

local function drawLuaLine(comp, sx, sy, line, scrollX, maxW, roles)
  local trimmed = string.sub(line, scrollX + 1, scrollX + maxW)
  -- Simple comment check
  local commentPos = string.find(line, "--", 1, true)
  local pos = 1
  local screenX = sx
  while pos <= #trimmed do
    local absPos = scrollX + pos
    if commentPos and absPos >= commentPos then
      comp.drawText(screenX, sy, string.sub(trimmed, pos), roles.textMuted, roles.inputBg, maxW - pos + 1)
      break
    end
    local ch = string.sub(trimmed, pos, pos)
    if ch == "\"" or ch == "'" then
      local q = ch
      local e = pos + 1
      while e <= #trimmed and string.sub(trimmed, e, e) ~= q do
        e = e + 1
      end
      comp.drawText(screenX, sy, string.sub(trimmed, pos, e), roles.success, roles.inputBg)
      screenX = screenX + (e - pos + 1)
      pos = e + 1
    elseif string.match(ch, "[%a_]") then
      local e = pos
      while e <= #trimmed and string.match(string.sub(trimmed, e, e), "[%w_]") do
        e = e + 1
      end
      local word = string.sub(trimmed, pos, e - 1)
      local col = KEYWORDS[word] and roles.accent or roles.text
      comp.drawText(screenX, sy, word, col, roles.inputBg)
      screenX = screenX + #word
      pos = e
    elseif string.match(ch, "%d") then
      comp.setCell(screenX, sy, ch, roles.warning, roles.inputBg)
      screenX = screenX + 1
      pos = pos + 1
    else
      comp.setCell(screenX, sy, ch, roles.text, roles.inputBg)
      screenX = screenX + 1
      pos = pos + 1
    end
  end
end

function editor.draw(win, comp, roles)
  local st = win.state
  local x, y, w, h = win.cx, win.cy, win.cw, win.ch

  -- Toolbar
  comp.fillRect(x, y, w, 1, roles.surfaceAlt, roles.text, " ")
  local label = (st.dirty and "*" or "") .. fs.getName(st.path)
  comp.drawText(x + 1, y, ui.truncate(label, math.max(4, w - 25)), roles.accent, roles.surfaceAlt)
  ui.drawButton(comp, win.hm, "ed_save", x + w - 23, y, 5, "Save", roles.selFg, roles.accent)
  ui.drawButton(comp, win.hm, "ed_run", x + w - 17, y, 5, "Run", colors.black, roles.success)
  ui.drawButton(comp, win.hm, "ed_prt", x + w - 11, y, 4, "Prt", colors.black, colors.white)
  ui.drawButton(comp, win.hm, "ed_keys", x + w - 6, y, 5, "Keys", roles.text, roles.btnBg)

  local bodyY = y + 1
  local bodyH = math.max(1, h - 2)
  local gutterW = 4
  local codeW = math.max(4, w - gutterW)

  -- Ensure cursor visible
  if st.cy - 1 < st.scrollY then st.scrollY = st.cy - 1 end
  if st.cy > st.scrollY + bodyH then st.scrollY = st.cy - bodyH end
  if st.cx - 1 < st.scrollX then st.scrollX = st.cx - 1 end
  if st.cx > st.scrollX + codeW then st.scrollX = st.cx - codeW end

  comp.fillRect(x, bodyY, w, bodyH, roles.inputBg, roles.text, " ")
  comp.fillRect(x, bodyY, gutterW, bodyH, roles.barBg, roles.textMuted, " ")

  for row = 0, bodyH - 1 do
    local ln = st.scrollY + row + 1
    if ln <= #st.lines then
      comp.drawText(x, bodyY + row, string.format("%3d", ln), (ln == st.cy) and roles.accent or roles.textMuted, roles.barBg, 3)
      drawLuaLine(comp, x + gutterW, bodyY + row, st.lines[ln], st.scrollX, codeW, roles)
    end
  end

  -- Draw cursor block
  local curSY = bodyY + (st.cy - st.scrollY - 1)
  local curSX = x + gutterW + (st.cx - st.scrollX - 1)
  if curSY >= bodyY and curSY < bodyY + bodyH and curSX >= x + gutterW and curSX < x + w then
    local chAt = string.sub(st.lines[st.cy] or "", st.cx, st.cx)
    if chAt == "" then chAt = " " end
    comp.setCell(curSX, curSY, chAt, roles.selFg, roles.accent)
  end

  -- Status line
  comp.fillRect(x, y + h - 1, w, 1, roles.barBg, roles.textMuted, " ")
  comp.drawText(x + 1, y + h - 1, ui.truncate(string.format("Ln %d:%d | %s", st.cy, st.cx, st.status), w - 2), roles.textMuted, roles.barBg)
end

local function insertChar(st, ch)
  local line = st.lines[st.cy] or ""
  st.lines[st.cy] = string.sub(line, 1, st.cx - 1) .. ch .. string.sub(line, st.cx)
  st.cx = st.cx + #ch
  st.dirty = true
end

local function handleKey(st, k)
  local line = st.lines[st.cy] or ""
  if k == keys.left then
    if st.cx > 1 then st.cx = st.cx - 1
    elseif st.cy > 1 then st.cy = st.cy - 1; st.cx = #(st.lines[st.cy] or "") + 1 end
  elseif k == keys.right then
    if st.cx <= #line then st.cx = st.cx + 1
    elseif st.cy < #st.lines then st.cy = st.cy + 1; st.cx = 1 end
  elseif k == keys.up then
    if st.cy > 1 then st.cy = st.cy - 1; st.cx = math.min(st.cx, #(st.lines[st.cy] or "") + 1) end
  elseif k == keys.down then
    if st.cy < #st.lines then st.cy = st.cy + 1; st.cx = math.min(st.cx, #(st.lines[st.cy] or "") + 1) end
  elseif k == keys.home then
    st.cx = 1
  elseif k == keys["end"] then
    st.cx = #line + 1
  elseif k == keys.backspace then
    if st.cx > 1 then
      st.lines[st.cy] = string.sub(line, 1, st.cx - 2) .. string.sub(line, st.cx)
      st.cx = st.cx - 1
      st.dirty = true
    elseif st.cy > 1 then
      local prev = st.lines[st.cy - 1]
      st.cx = #prev + 1
      st.lines[st.cy - 1] = prev .. line
      table.remove(st.lines, st.cy)
      st.cy = st.cy - 1
      st.dirty = true
    end
  elseif k == keys.enter then
    local before = string.sub(line, 1, st.cx - 1)
    local after = string.sub(line, st.cx)
    st.lines[st.cy] = before
    table.insert(st.lines, st.cy + 1, after)
    st.cy = st.cy + 1
    st.cx = 1
    st.dirty = true
  elseif k == keys.tab then
    insertChar(st, "  ")
  end
end

function editor.onEvent(win, ev, sys)
  local st = win.state
  if ev.type == "char" then
    insertChar(st, ev.char)
  elseif ev.type == "key" then
    handleKey(st, ev.key)
  elseif ev.type == "scroll" then
    st.scrollY = math.max(0, st.scrollY + (ev.param or 0) * 2)
  elseif (ev.type == "touch" or ev.type == "click") then
    if ev.hit then
      if ev.hit.id == "ed_save" then
        saveFile(st)
      elseif ev.hit.id == "ed_run" then
        if saveFile(st) then sys.launchApp("terminal", { cmd = st.path }) end
      elseif ev.hit.id == "ed_prt" then
        sys.launchApp("printer", { title = fs.getName(st.path), text = table.concat(st.lines, "\n") })
      elseif ev.hit.id == "ed_keys" then
        sys.osk.open({
          label = "Code",
          value = "",
          winId = win.id,
          onChar = function(ch) insertChar(st, ch); sys.requestRedraw() end,
          onKey = function(k) handleKey(st, k); sys.requestRedraw() end,
        })
      end
    elseif ev.y > 1 and ev.y < win.ch then
      local ln = st.scrollY + (ev.y - 1)
      if ln >= 1 and ln <= #st.lines then
        st.cy = ln
        local col = st.scrollX + (ev.x - 4)
        st.cx = math.max(1, math.min(#st.lines[ln] + 1, col))
      end
    end
  end
end

return editor

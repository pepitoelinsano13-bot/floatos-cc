-- FloatTerm: Real CraftOS shell running inside a FloatOS virtual terminal window

local wm = require("floatos.lib.wm")
local ui = require("floatos.lib.ui")

local terminal = {}

local function resumeShell(win, evName, ...)
  local st = win.state
  if not st.coro or coroutine.status(st.coro) == "dead" then return end
  if st.filter and st.filter ~= evName and evName ~= "terminate" then
    return
  end
  local prev = term.redirect(st.vterm)
  local ok, param = coroutine.resume(st.coro, evName, ...)
  term.redirect(prev)
  if ok then
    st.filter = param
  else
    st.deadMsg = tostring(param)
    st.coro = nil
  end
end

local function spawnShell(win, sys, cmd)
  local st = win.state
  local vtH = math.max(4, win.ch - 1)
  st.vterm = wm.createVTerm(win.cw, vtH, sys.display.isColor and sys.display.isColor(), sys.display)
  st.filter = nil
  st.deadMsg = nil
  st.coro = coroutine.create(function()
    local shellPath = "/rom/programs/shell.lua"
    if fs.exists(shellPath) and os.run then
      local env = { shell = shell, multishell = multishell }
      setmetatable(env, { __index = _G })
      if cmd and #cmd > 0 then
        local parts = {}
        for tok in string.gmatch(tostring(cmd), "%S+") do
          parts[#parts + 1] = tok
        end
        local unpackFn = table.unpack or unpack
        os.run(env, shellPath, unpackFn(parts))
      else
        os.run(env, shellPath)
      end
    else
      term.setTextColor(colors.cyan)
      term.setCursorPos(1, 1)
      term.write("FloatTerm Shell (Fallback Mode)")
      term.setCursorPos(1, 2)
      term.setTextColor(colors.lightGray)
      term.write("Type commands or press Ctrl+T / Restart.")
      local buf = ""
      while true do
        term.setCursorPos(1, 4)
        term.clearLine()
        term.setTextColor(colors.lime)
        term.write("> " .. buf)
        local ev, p1 = os.pullEvent()
        if ev == "char" then
          buf = buf .. p1
        elseif ev == "key" and p1 == keys.backspace then
          buf = string.sub(buf, 1, math.max(0, #buf - 1))
        elseif ev == "key" and p1 == keys.enter then
          term.scroll(1)
          buf = ""
        end
      end
    end
  end)
  resumeShell(win, "mouse_up", 1, 1, 1)
end

function terminal.init(win, sys, args)
  win.state = {}
  spawnShell(win, sys, args and args.cmd)
end

function terminal.onResize(win, nw, nh)
  local st = win.state
  if st.vterm then
    st.vterm.resize(nw, math.max(4, nh - 1))
    resumeShell(win, "term_resize")
  end
end

function terminal.draw(win, comp, roles)
  local st = win.state
  local x, y, w, h = win.cx, win.cy, win.cw, win.ch
  -- Mini toolbar row
  comp.fillRect(x, y, w, 1, roles.surfaceAlt, roles.text, " ")
  comp.drawText(x + 1, y, "CraftOS Shell", roles.accent, roles.surfaceAlt, math.max(4, w - 20))
  ui.drawButton(comp, win.hm, "term_keys", x + w - 18, y, 5, "Keys", roles.selFg, roles.accent)
  ui.drawButton(comp, win.hm, "term_int", x + w - 12, y, 5, "CtrlT", colors.black, roles.warning)
  ui.drawButton(comp, win.hm, "term_rst", x + w - 6, y, 5, "Reset", colors.white, roles.btnBg)

  if st.vterm then
    comp.blitVTerm(x, y + 1, st.vterm, w, h - 1)
    if st.vterm.blink and st.vterm.cx >= 1 and st.vterm.cx <= w and st.vterm.cy >= 1 and st.vterm.cy <= h - 1 then
      comp.setCell(x + st.vterm.cx - 1, y + st.vterm.cy, "_", roles.accent, st.vterm.bg)
    end
  end
  if st.deadMsg or not st.coro then
    comp.drawText(x + 1, y + h - 1, ui.truncate(st.deadMsg or "Shell exited. Tap Reset.", w - 2), roles.warning, colors.black)
  end
end

function terminal.onBackgroundEvent(win, ev)
  if ev.type == "timer" then
    resumeShell(win, "timer", ev.tick)
  end
end

function terminal.onEvent(win, ev, sys)
  local st = win.state
  if ev.type == "touch" or ev.type == "click" then
    if ev.hit then
      if ev.hit.id == "term_int" then
        resumeShell(win, "terminate")
        return
      elseif ev.hit.id == "term_rst" then
        spawnShell(win, sys, nil)
        return
      elseif ev.hit.id == "term_keys" then
        sys.osk.open({
          label = "Shell",
          value = "",
          winId = win.id,
          onChar = function(ch) resumeShell(win, "char", ch); sys.requestRedraw() end,
          onKey = function(k) resumeShell(win, "key", k, false); sys.requestRedraw() end,
        })
        return
      end
    end
    if ev.y > 1 then
      resumeShell(win, "mouse_click", 1, ev.x, ev.y - 1)
      resumeShell(win, "mouse_up", 1, ev.x, ev.y - 1)
    end
  elseif ev.type == "key" then
    resumeShell(win, "key", ev.key, ev.held == true)
  elseif ev.type == "key_up" then
    resumeShell(win, "key_up", ev.key)
  elseif ev.type == "char" then
    resumeShell(win, "char", ev.char)
  elseif ev.type == "paste" then
    resumeShell(win, "paste", ev.text)
  elseif ev.type == "scroll" then
    resumeShell(win, "mouse_scroll", ev.param or 1, ev.x or 1, math.max(1, (ev.y or 2) - 1))
  end
end

return terminal

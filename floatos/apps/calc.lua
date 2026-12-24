-- FloatCalc: Touch-friendly calculator with history

local ui = require("floatos.lib.ui")

local calc = {}

local GRID = {
  { "C", "(", ")", "/" },
  { "7", "8", "9", "*" },
  { "4", "5", "6", "-" },
  { "1", "2", "3", "+" },
  { "0", ".", "<", "=" },
}

local function evalExpr(expr)
  if not expr or #expr == 0 then return "0" end
  if string.find(expr, "[^%d%.%+%-%*/%^%(%)%s]") then
    return "Err"
  end
  local fn = load("return " .. expr)
  if not fn then return "Err" end
  local ok, res = pcall(fn)
  if not ok or type(res) ~= "number" or res ~= res then
    return "Err"
  end
  if math.floor(res) == res then
    return string.format("%.0f", res)
  end
  return string.format("%.4f", res):gsub("0+$", ""):gsub("%.$", "")
end

function calc.init(win)
  win.state = {
    expr = "",
    lastResult = "",
  }
end

function calc.draw(win, comp, roles)
  local st = win.state
  local x, y, w, h = win.cx, win.cy, win.cw, win.ch

  comp.fillRect(x + 1, y + 1, w - 2, 2, roles.inputBg, roles.text, " ")
  comp.drawText(x + 2, y + 1, ui.truncate(st.lastResult, w - 4), roles.textMuted, roles.inputBg)
  local disp = (#st.expr > 0) and st.expr or "0"
  if #disp > w - 4 then disp = string.sub(disp, #disp - (w - 4) + 1) end
  comp.drawText(x + 2, y + 2, disp, roles.accent, roles.inputBg)

  local topY = y + 4
  local btnH = math.max(1, math.floor((h - 5) / #GRID))
  local btnW = math.max(3, math.floor((w - 5) / 4))
  for r, row in ipairs(GRID) do
    local ry = topY + (r - 1) * btnH
    if ry < y + h then
      for c, lbl in ipairs(row) do
        local cx = x + 1 + (c - 1) * (btnW + 1)
        local bg = roles.surfaceAlt
        local fg = roles.text
        if lbl == "=" then bg = roles.accent; fg = roles.selFg
        elseif lbl == "C" or lbl == "<" then bg = roles.danger; fg = colors.white
        elseif lbl == "+" or lbl == "-" or lbl == "*" or lbl == "/" then bg = roles.btnBg; fg = roles.accent
        end
        ui.drawButton(comp, win.hm, "calc_btn", cx, ry, btnW, lbl, fg, bg, { key = lbl })
      end
    end
  end
end

local function press(st, k)
  if k == "C" then
    st.expr = ""
    st.lastResult = ""
  elseif k == "<" then
    st.expr = string.sub(st.expr, 1, math.max(0, #st.expr - 1))
  elseif k == "=" then
    local res = evalExpr(st.expr)
    st.lastResult = st.expr .. " = " .. res
    st.expr = (res == "Err") and "" or res
  else
    st.expr = st.expr .. k
  end
end

function calc.onEvent(win, ev)
  local st = win.state
  if (ev.type == "touch" or ev.type == "click") and ev.hit and ev.hit.id == "calc_btn" then
    press(st, ev.hit.data.key)
  elseif ev.type == "char" then
    if string.match(ev.char, "[%d%.%+%-%*/%^%(%)]") then
      press(st, ev.char)
    end
  elseif ev.type == "key" then
    if ev.key == keys.enter then press(st, "=")
    elseif ev.key == keys.backspace then press(st, "<")
    elseif ev.key == keys.c then press(st, "C")
    end
  end
end

return calc

-- FloatOS Bootloader & Animated Splash Screen
-- Press DEL or TAB during boot on the computer terminal to drop into CraftOS shell

local function addRequirePath()
  if package and package.path then
    if not string.find(package.path, "/?.lua", 1, true) then
      package.path = "/?.lua;/?/init.lua;" .. package.path
    end
  end
end

addRequirePath()

local config = require("floatos.lib.config")
local theme = require("floatos.lib.theme")
local compositor = require("floatos.lib.compositor")
local ui = require("floatos.lib.ui")

config.load()

local function getSplashDisplay()
  local pref = config.get("monitorSide") or "bottom"
  if pref ~= "term" and pref ~= "auto" and peripheral.getType(pref) == "monitor" then
    local mon = peripheral.wrap(pref)
    if mon then
      if mon.setTextScale then pcall(mon.setTextScale, config.get("textScale") or 0.5) end
      return mon, pref, true
    end
  end
  if peripheral.getType("bottom") == "monitor" then
    local mon = peripheral.wrap("bottom")
    if mon then
      if mon.setTextScale then pcall(mon.setTextScale, config.get("textScale") or 0.5) end
      return mon, "bottom", true
    end
  end
  local anyMon = peripheral.find("monitor")
  if anyMon then
    local side = peripheral.getName and peripheral.getName(anyMon) or "monitor"
    if anyMon.setTextScale then pcall(anyMon.setTextScale, config.get("textScale") or 0.5) end
    return anyMon, side, true
  end
  return term.native(), nil, false
end

local display, monSide, isMon = getSplashDisplay()
local roles = theme.apply(display, config.get("theme"))
if not (display.isColor and display.isColor()) then
  roles = theme.roles(config.get("theme"), false)
end
local comp = compositor.new(display)

local modemCount = 0
for _, side in ipairs(peripheral.getNames()) do
  if peripheral.getType(side) == "modem" then modemCount = modemCount + 1 end
end

local steps = {
  { pct = 0.20, msg = "Display: " .. (isMon and (monSide .. " monitor") or "native term") },
  { pct = 0.45, msg = "Peripherals: " .. tostring(#peripheral.getNames()) .. " detected" },
  { pct = 0.70, msg = "Modems: " .. tostring(modemCount) .. " ready for FloatMesh" },
  { pct = 0.90, msg = "Loading FloatOS compositor..." },
  { pct = 1.00, msg = "Launching desktop..." },
}

local aborted = false
for i, st in ipairs(steps) do
  local w, h = comp.w, comp.h
  local cy = math.floor(h / 2) - 2
  comp.drawWallpaper(roles, i, config.get("wallpaper"))
  local boxW = math.min(w - 4, 38)
  local boxX = math.floor((w - boxW) / 2) + 1
  comp.drawShadow(boxX, cy, boxW, 7, roles.shadow)
  comp.fillRect(boxX, cy, boxW, 7, roles.barBg, roles.text, " ")
  comp.drawBox(boxX, cy, boxW, 7, roles.barBg, roles.borderActive)
  comp.drawTextCenter(boxX, cy + 1, boxW, "\4  F L O A T   O S", roles.accent, roles.barBg)
  comp.drawTextCenter(boxX, cy + 2, boxW, "v" .. tostring(config.get("version")) .. "  Mesh Edition", roles.textMuted, roles.barBg)
  ui.drawProgressBar(comp, boxX + 3, cy + 4, boxW - 6, st.pct, roles.accent, roles.surfaceAlt)
  comp.drawTextCenter(boxX, cy + 5, boxW, ui.truncate(st.msg, boxW - 2), roles.text, roles.barBg)
  comp.flush(i == 1)

  if isMon then
    local nt = term.native()
    nt.setBackgroundColor(colors.black)
    nt.setTextColor(colors.cyan)
    nt.clear()
    nt.setCursorPos(2, 2)
    nt.write("FloatOS booting on [" .. tostring(monSide) .. "] monitor...")
    nt.setCursorPos(2, 4)
    nt.setTextColor(colors.white)
    nt.write(st.msg)
    nt.setCursorPos(2, 6)
    nt.setTextColor(colors.lightGray)
    nt.write("Press DEL or TAB to abort to CraftOS")
  end

  local t = os.startTimer(0.28)
  while true do
    local ev, p1 = os.pullEvent()
    if ev == "timer" and p1 == t then
      break
    elseif ev == "key" and (p1 == keys.delete or p1 == keys.tab) then
      aborted = true
      break
    end
  end
  if aborted then break end
end

if aborted then
  term.native().setBackgroundColor(colors.black)
  term.native().setTextColor(colors.yellow)
  term.native().clear()
  term.native().setCursorPos(1, 1)
  print("FloatOS boot aborted. Welcome to CraftOS.")
  return
end

local kernel = require("floatos.kernel")
kernel.run()

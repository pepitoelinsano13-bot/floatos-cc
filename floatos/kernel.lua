-- FloatOS Kernel & Desktop Shell
-- Renders primarily on the "bottom" monitor with a live Companion Console on the computer terminal

local config = require("floatos.lib.config")
local theme = require("floatos.lib.theme")
local compositor = require("floatos.lib.compositor")
local ui = require("floatos.lib.ui")
local oskLib = require("floatos.lib.osk")
local notifyLib = require("floatos.lib.notify")
local netLib = require("floatos.lib.net")
local wmLib = require("floatos.lib.wm")
local typewriterLib = require("floatos.lib.typewriter")
local registry = require("floatos.apps.registry")
local launcher = require("floatos.apps.launcher")

local kernel = {}

local function nowSec()
  if os.epoch then
    return os.epoch("utc") / 1000
  end
  return os.clock and os.clock() or 0
end

local function findDisplay(preferredSide, textScale)
  -- Priority: preferred side ("bottom" default) -> any monitor -> term.native()
  local pref = preferredSide or "bottom"
  if pref == "term" then
    return term.native(), nil, false
  end
  if pref ~= "auto" and peripheral and peripheral.getType then
    if peripheral.getType(pref) == "monitor" then
      local mon = peripheral.wrap(pref)
      if mon then
        if mon.setTextScale then pcall(mon.setTextScale, textScale or 0.5) end
        return mon, pref, true
      end
    end
  end
  if peripheral and peripheral.getNames then
    -- Check "bottom" explicitly before other sides in auto mode
    if peripheral.getType("bottom") == "monitor" then
      local mon = peripheral.wrap("bottom")
      if mon then
        if mon.setTextScale then pcall(mon.setTextScale, textScale or 0.5) end
        return mon, "bottom", true
      end
    end
    for _, side in ipairs(peripheral.getNames()) do
      if peripheral.getType(side) == "monitor" then
        local mon = peripheral.wrap(side)
        if mon then
          if mon.setTextScale then pcall(mon.setTextScale, textScale or 0.5) end
          return mon, side, true
        end
      end
    end
  end
  return term.native(), nil, false
end

local function drawCompanionConsole(sys)
  if not sys.isMonitor then return end
  local nt = term.native()
  if not nt then return end
  local nw, nh = nt.getSize()
  nt.setBackgroundColor(colors.black)
  nt.setTextColor(colors.cyan)
  nt.clear()

  local function line(y, txt, col)
    if y > nh then return end
    nt.setCursorPos(1, y)
    nt.setTextColor(col or colors.white)
    nt.write(ui.truncate(txt, nw))
  end

  nt.setBackgroundColor(colors.blue)
  nt.setCursorPos(1, 1)
  nt.write(string.rep(" ", nw))
  nt.setCursorPos(2, 1)
  nt.setTextColor(colors.white)
  nt.write("\4 FloatOS v" .. tostring(sys.config.get("version")) .. " Companion")
  nt.setBackgroundColor(colors.black)

  local w, h = sys.comp.w, sys.comp.h
  line(3, "Node:    " .. tostring(sys.config.get("username")) .. " (#" .. tostring(sys.net.id) .. ")", colors.white)
  line(4, "Display: " .. tostring(sys.monitorSide) .. " monitor (" .. w .. "x" .. h .. ")", colors.lightBlue)
  line(5, "Modems:  " .. tostring(#sys.net.modems) .. " | Peers online: " .. tostring(sys.net.onlinePeerCount()), colors.lime)
  line(6, "Unread:  " .. tostring(sys.net.totalUnread()) .. " msg | TX:" .. sys.net.txCount .. " RX:" .. sys.net.rxCount, colors.yellow)

  local fw = sys.wm.focused()
  line(8, "Focused: " .. (fw and fw.title or "Desktop"), colors.cyan)
  line(9, "Theme:   " .. tostring(sys.config.get("theme")), colors.lightGray)

  line(11, string.rep("\140", math.max(1, nw)), colors.gray)
  line(12, "Keyboard forwards to bottom monitor!", colors.white)
  line(13, "F1:Chat F2:Files F3:Term F4:Prefs", colors.lightGray)
  line(14, "F5:Apps F6:Mon F7:Web F8:Prt F9:YT", colors.lightGray)
  line(15, "F12:Exit to CraftOS", colors.lightGray)
  if sys.tw and sys.tw.hasTypewriter() then
    line(16, "Typewriter: " .. tostring(sys.tw.primarySide()) .. (sys.tw.oskMuted and " (OSK off)" or " (OSK on)"), colors.lime)
  elseif #sys.net.pendingOffers > 0 then
    line(16, "Incoming file: " .. sys.net.pendingOffers[1].name, colors.orange)
  end
  line(nh, "Touch monitor or type here...", colors.gray)
end

local function drawTopBar(comp, roles, sys, hm)
  local w = comp.w
  -- Soft floating top bar strip (row 1) + spacer line (row 2)
  comp.fillRect(1, 1, w, 1, roles.barBg, roles.text, " ")
  comp.drawText(1, 2, string.rep("\140", w), roles.wallpaperDot, roles.bg)

  -- Left pill: Float launcher
  local lx = 1
  local launchBg = sys.launcherOpen and roles.accent or roles.btnBg
  local launchFg = sys.launcherOpen and roles.selFg or roles.accent
  ui.drawButton(comp, hm, "bar_launch", lx, 1, 9, "\4 Float", launchFg, launchBg)

  -- Active window chip (if space)
  local fw = sys.wm.focused()
  local midX = lx + 10
  local clockStr = ui.formatClock(sys.config.get("clockFormat"))
  local netLabel = "NET:" .. tostring(sys.net.onlinePeerCount())
  local rightW = #clockStr + #netLabel + 12
  if fw and w > midX + rightW + 4 then
    local chipW = math.min(20, w - midX - rightW - 2)
    comp.drawText(midX + 1, 1, ui.truncate(fw.title, chipW), roles.textMuted, roles.barBg, chipW)
  end

  -- Right floating islands: NET, Alerts/Unread, Power
  local rx = w
  -- Power button
  ui.drawButton(comp, hm, "bar_power", rx - 2, 1, 3, "X", colors.white, roles.danger)
  rx = rx - 4

  -- Clock
  comp.drawText(rx - #clockStr + 1, 1, clockStr, roles.text, roles.barBg, #clockStr)
  rx = rx - #clockStr - 1

  -- Unread/Notify badge
  local unread = sys.net.totalUnread()
  local badgeStr = unread > 0 and ("!" .. tostring(unread)) or "\7"
  local badgeBg = unread > 0 and roles.badge or roles.btnBg
  local badgeFg = unread > 0 and colors.white or roles.textMuted
  if rx - 3 > midX then
    ui.drawButton(comp, hm, "bar_notify", rx - 2, 1, 3, badgeStr, badgeFg, badgeBg)
    rx = rx - 4
  end

  -- Mesh network pill
  if rx - (#netLabel + 1) > midX then
    local netCol = sys.net.hasModem() and roles.success or roles.warning
    local nW = #netLabel + 2
    ui.drawButton(comp, hm, "bar_net", rx - nW + 1, 1, nW, netLabel, netCol, roles.surfaceAlt)
    rx = rx - nW - 1
  end

  -- Linked Typewriter indicator pill (tap to toggle on-screen keyboard)
  if sys.tw and sys.tw.hasTypewriter() and rx - 4 > midX then
    local twFg = sys.tw.oskMuted and colors.black or roles.selFg
    local twBg = sys.tw.oskMuted and roles.success or roles.accent
    ui.drawButton(comp, hm, "bar_tw", rx - 3, 1, 4, "TW", twFg, twBg)
  end
end

local function drawDock(comp, roles, sys, hm)
  local w, h = comp.w, comp.h
  local dockApps = {}
  for _, a in ipairs(registry.apps) do
    if a.showInDock then
      dockApps[#dockApps + 1] = a
    end
  end
  -- Add any open non-dock app dynamically
  for _, win in ipairs(sys.wm.windows) do
    local found = false
    for _, a in ipairs(dockApps) do
      if a.id == win.appId then found = true; break end
    end
    if not found and win.appDef then
      dockApps[#dockApps + 1] = win.appDef
    end
  end

  local n = #dockApps
  local availInner = math.max(10, w - 6)
  local itemW, gap = 6, 1
  if (n * 6 + math.max(0, n - 1) * 1) > availInner then
    if (n * 5 + math.max(0, n - 1) * 1) <= availInner then
      itemW, gap = 5, 1
    elseif (n * 4 + math.max(0, n - 1) * 1) <= availInner then
      itemW, gap = 4, 1
    elseif (n * 4) <= availInner then
      itemW, gap = 4, 0
    else
      itemW, gap = 3, 0
    end
  end
  local compact = (itemW <= 4)
  local innerW = (n * itemW) + math.max(0, n - 1) * gap
  local dockW = math.min(w - 2, innerW + 4)
  local dockX = math.floor((w - dockW) / 2) + 1
  local dockY = h - 2

  -- Floating dock card (rows h-2 .. h-1, with shadow on row h)
  comp.drawShadow(dockX, dockY, dockW, 2, roles.shadow)
  comp.fillRect(dockX, dockY, dockW, 2, roles.dockBg, roles.text, " ")
  comp.drawText(dockX, dockY, "\149", roles.border, roles.dockBg, 1)
  comp.drawText(dockX + dockW - 1, dockY, "\149", roles.dockBg, roles.border, 1)
  comp.drawText(dockX, dockY + 1, "\149", roles.border, roles.dockBg, 1)
  comp.drawText(dockX + dockW - 1, dockY + 1, "\149", roles.dockBg, roles.border, 1)

  local cx = dockX + 2
  local unread = sys.net.totalUnread()
  local fw = sys.wm.focused()
  for _, a in ipairs(dockApps) do
    if cx + itemW - 1 <= dockX + dockW - 2 then
      local openWin = sys.wm.findByApp(a.id)
      local isFoc = (fw and fw.appId == a.id)
      local bg = isFoc and roles.accent or (openWin and roles.surfaceAlt or roles.btnBg)
      local fg = isFoc and roles.selFg or (openWin and a.accent or roles.text)
      local lbl = compact and string.sub(a.dockLabel, 1, 3) or a.dockLabel
      if a.id == "chat" and unread > 0 and not isFoc then
        bg = roles.badge
        fg = colors.white
        lbl = compact and ("C" .. math.min(9, unread)) or ("C:" .. math.min(99, unread))
      end
      ui.drawButton(comp, hm, "dock_app", cx, dockY, itemW, lbl, fg, bg, { appId = a.id })
      -- Running dot under icon
      if openWin then
        local dotCol = isFoc and roles.accent or roles.success
        comp.drawTextCenter(cx, dockY + 1, itemW, openWin.minimized and "-" or "\7", dotCol, roles.dockBg)
      end
      cx = cx + itemW + gap
    end
  end
end

local function drawPowerMenu(comp, roles, hm)
  local mw, mh = 24, 9
  local mx = comp.w - mw - 1
  local my = 2
  comp.drawShadow(mx, my, mw, mh, roles.shadow)
  comp.fillRect(mx, my, mw, mh, roles.barBg, roles.text, " ")
  comp.drawBox(mx, my, mw, mh, roles.barBg, roles.borderActive)
  comp.drawTextCenter(mx, my + 1, mw, "Power & System", roles.accent, roles.barBg)
  ui.drawButton(comp, hm, "pwr_reboot", mx + 2, my + 3, mw - 4, "Reboot", roles.selFg, roles.warning)
  ui.drawButton(comp, hm, "pwr_shutdown", mx + 2, my + 4, mw - 4, "Shutdown", colors.white, roles.danger)
  ui.drawButton(comp, hm, "pwr_exit", mx + 2, my + 5, mw - 4, "Exit to CraftOS", roles.text, roles.btnBg)
  ui.drawButton(comp, hm, "pwr_close", mx + 2, my + 7, mw - 4, "Cancel", roles.textMuted, roles.surfaceAlt)
end

local function drawNotifyDrawer(comp, roles, sys, hm)
  local dw = math.min(34, comp.w - 2)
  local dh = math.min(13, comp.h - 4)
  local dx = comp.w - dw - 1
  local dy = 2
  comp.drawShadow(dx, dy, dw, dh, roles.shadow)
  comp.fillRect(dx, dy, dw, dh, roles.barBg, roles.text, " ")
  comp.drawBox(dx, dy, dw, dh, roles.barBg, roles.borderActive)
  comp.drawText(dx + 2, dy + 1, "Notifications", roles.accent, roles.barBg, dw - 10)
  ui.drawButton(comp, hm, "nd_clear", dx + dw - 8, dy + 1, 6, "Clear", roles.selFg, roles.danger)

  local hist = sys.notify.history
  if #hist == 0 then
    comp.drawTextCenter(dx, dy + 4, dw, "No notifications yet", roles.textMuted, roles.barBg)
  else
    local y = dy + 3
    for i = 1, math.min(#hist, dh - 4) do
      local item = hist[i]
      if y < dy + dh - 1 then
        comp.drawText(dx + 1, y, ui.truncate(item.ts .. " " .. item.title, dw - 2), roles.accent, roles.barBg, dw - 2)
        if y + 1 < dy + dh - 1 then
          comp.drawText(dx + 2, y + 1, ui.truncate(item.body, dw - 3), roles.text, roles.barBg, dw - 3)
          y = y + 2
        else
          y = y + 1
        end
      end
    end
  end
  hm.add("nd_bg", dx, dy, dw, dh)
end

function kernel.run()
  config.load()
  local display, monSide, isMon = findDisplay(config.get("monitorSide"), config.get("textScale"))
  local roles = theme.apply(display, config.get("theme"))
  if not (display.isColor and display.isColor()) then
    roles = theme.roles(config.get("theme"), false)
  end
  local comp = compositor.new(display)
  local notify = notifyLib.new()
  notify.soundEnabled = config.get("soundAlerts") ~= false
  local net = netLib.new(config, notify)
  local osk = oskLib.new()
  local tw = typewriterLib.new()

  local sys = {
    config = config,
    theme = theme,
    roles = roles,
    display = display,
    monitorSide = monSide,
    isMonitor = isMon,
    comp = comp,
    notify = notify,
    net = net,
    osk = osk,
    tw = tw,
    registry = registry,
    running = true,
    exitMode = "shell", -- "shell", "reboot", "shutdown"
    launcherOpen = false,
    powerOpen = false,
    notifyDrawerOpen = false,
    tick = 0,
    startedAt = nowSec(),
    dirty = true,
    barHM = ui.newHitMap(),
    dockHM = ui.newHitMap(),
    overlayHM = ui.newHitMap(),
  }

  local wm = wmLib.new(sys)
  sys.wm = wm

  osk.setAutoSuppress(function()
    return sys.tw and sys.tw.hasTypewriter() and sys.tw.oskMuted
  end)

  function sys.requestRedraw()
    sys.dirty = true
  end

  function sys.applyTheme(themeName)
    config.set("theme", themeName)
    local r = theme.apply(sys.display, themeName)
    if not (sys.display.isColor and sys.display.isColor()) then
      r = theme.roles(themeName, false)
    end
    sys.roles = r
    sys.comp.flush(true)
    sys.dirty = true
  end

  function sys.setDisplay(side, scale)
    if side then config.set("monitorSide", side) end
    if scale then config.set("textScale", tonumber(scale) or 0.5) end
    local nd, ns, nim = findDisplay(config.get("monitorSide"), config.get("textScale"))
    sys.display = nd
    sys.monitorSide = ns
    sys.isMonitor = nim
    local r = theme.apply(nd, config.get("theme"))
    if not (nd.isColor and nd.isColor()) then
      r = theme.roles(config.get("theme"), false)
    end
    sys.roles = r
    sys.comp.resize(nd)
    sys.wm.onScreenResize()
    drawCompanionConsole(sys)
    sys.dirty = true
  end

  function sys.launchApp(appId, args)
    local def = registry.get(appId)
    if not def then return nil end
    sys.launcherOpen = false
    sys.powerOpen = false
    sys.notifyDrawerOpen = false
    local win = sys.wm.open(def, args)
    sys.dirty = true
    return win
  end

  net.onChange = function()
    sys.dirty = true
  end

  -- Render full compositor frame
  local function render(force)
    sys.barHM.clear()
    sys.dockHM.clear()
    sys.overlayHM.clear()
    local r = sys.roles

    comp.drawWallpaper(r, sys.tick, config.get("wallpaper"))
    wm.drawAll(comp, r)
    drawTopBar(comp, r, sys, sys.barHM)
    drawDock(comp, r, sys, sys.dockHM)
    if sys.launcherOpen then
      launcher.draw(comp, r, sys, sys.overlayHM)
    end
    if sys.notifyDrawerOpen then
      drawNotifyDrawer(comp, r, sys, sys.overlayHM)
    end
    if sys.powerOpen then
      drawPowerMenu(comp, r, sys.overlayHM)
    end
    notify.draw(comp, r)
    osk.draw(comp, r)
    comp.flush(force)
    drawCompanionConsole(sys)
    sys.dirty = false
  end

  -- Welcome notification & initial FloatChat launch
  net.broadcastPresence("hello")
  sys.launchApp("chat", { room = "#general" })
  notify.push("FloatOS Ready", sys.isMonitor and ("Monitor: " .. tostring(sys.monitorSide)) or "Terminal mode", {
    kind = "info",
    duration = 4,
    chime = false,
  })
  render(true)

  local timerId = os.startTimer(1)

  while sys.running do
    local raw = { os.pullEventRaw() }
    local evName = raw[1]

    if evName == "terminate" then
      sys.running = false
      sys.exitMode = "shell"

    elseif evName == "timer" then
      if raw[2] == timerId then
        sys.tick = sys.tick + 1
        if notify.tick() then sys.dirty = true end
        if net.tick() then sys.dirty = true end
        sys.dirty = true
        wm.dispatchGlobalEvent({ type = "timer", tick = sys.tick })
        timerId = os.startTimer(1)
      else
        local deferredChar = sys.tw.onTimer(raw[2])
        if deferredChar then
          wm.dispatchFocusedEvent({ type = "char", char = deferredChar })
          sys.dirty = true
        else
          wm.dispatchGlobalEvent({ type = "app_timer", timerId = raw[2] })
        end
      end

    elseif evName == "speaker_audio_empty" then
      wm.dispatchGlobalEvent({ type = "speaker_audio_empty", side = raw[2] })

    elseif evName == "rednet_message" then
      if net.handleMessage(raw[2], raw[3], raw[4]) then
        sys.dirty = true
      end

    elseif evName == "modem_message" then
      if net.handleModemMessage(raw[2], raw[3], raw[4], raw[5], raw[6]) then
        sys.dirty = true
      end

    elseif evName == "http_success" or evName == "http_failure" then
      wm.dispatchGlobalEvent({ type = evName, url = raw[2], handle = raw[3], err = raw[3] })
      sys.dirty = true

    elseif evName == "peripheral" or evName == "peripheral_detach" then
      net.scanModems()
      sys.tw.scan()
      net.broadcastPresence("hello")
      if evName == "peripheral" and raw[2] == config.get("monitorSide") then
        sys.setDisplay(config.get("monitorSide"), config.get("textScale"))
      elseif evName == "peripheral_detach" and raw[2] == sys.monitorSide then
        sys.setDisplay("auto", config.get("textScale"))
      end
      wm.dispatchGlobalEvent({ type = evName, side = raw[2] })
      sys.dirty = true

    elseif evName == "monitor_resize" then
      if raw[2] == sys.monitorSide then
        sys.comp.resize(sys.display)
        sys.wm.onScreenResize()
        sys.dirty = true
      end

    elseif evName == "monitor_touch" or evName == "mouse_click" then
      local isTouch = (evName == "monitor_touch")
      local accept = false
      local px, py
      if isTouch then
        if raw[2] == sys.monitorSide then
          accept = true
          px, py = raw[3], raw[4]
        end
      else
        if not sys.isMonitor then
          accept = true
          px, py = raw[3], raw[4]
        end
      end
      if accept and px and py then
        local handled = false
        -- 1. OSK overlay wins
        if osk.visible then
          local okH, synType, synVal = osk.handleTouch(px, py, comp.w, comp.h)
          if okH then
            handled = true
            sys.dirty = true
          end
        end
        -- 2. Toast notifications
        if not handled then
          local tr = notify.handleTouch(px, py)
          if tr then
            handled = true
            if tr.action == "open" and tr.toast and tr.toast.appId then
              sys.launchApp(tr.toast.appId, tr.toast.appArgs)
            end
            sys.dirty = true
          end
        end
        -- 3. Active overlays (Power / Launcher / Notifications Drawer)
        if not handled and (sys.powerOpen or sys.launcherOpen or sys.notifyDrawerOpen) then
          local oh = sys.overlayHM.hit(px, py)
          if oh then
            handled = true
            if oh.id == "pwr_reboot" then sys.running = false; sys.exitMode = "reboot"
            elseif oh.id == "pwr_shutdown" then sys.running = false; sys.exitMode = "shutdown"
            elseif oh.id == "pwr_exit" then sys.running = false; sys.exitMode = "shell"
            elseif oh.id == "pwr_close" then sys.powerOpen = false
            elseif oh.id == "nd_clear" then notify.clearAll()
            elseif oh.id == "launch_app" and oh.data then sys.launchApp(oh.data.appId)
            end
            sys.dirty = true
          else
            sys.powerOpen = false
            sys.launcherOpen = false
            sys.notifyDrawerOpen = false
            sys.dirty = true
            handled = true
          end
        end
        -- 4. Top bar
        if not handled then
          local bh = sys.barHM.hit(px, py)
          if bh then
            handled = true
            if bh.id == "bar_launch" then
              sys.launcherOpen = not sys.launcherOpen
              sys.powerOpen = false
              sys.notifyDrawerOpen = false
            elseif bh.id == "bar_power" then
              sys.powerOpen = not sys.powerOpen
              sys.launcherOpen = false
              sys.notifyDrawerOpen = false
            elseif bh.id == "bar_notify" then
              sys.notifyDrawerOpen = not sys.notifyDrawerOpen
              sys.launcherOpen = false
              sys.powerOpen = false
            elseif bh.id == "bar_net" then
              sys.launchApp("hardware", { tab = "mesh" })
            elseif bh.id == "bar_tw" then
              sys.tw.oskMuted = not sys.tw.oskMuted
              if sys.tw.oskMuted then osk.close() end
              notify.push("Linked Typewriter", sys.tw.oskMuted and "Touch OSK hidden" or "Touch OSK enabled", { kind = "info", duration = 2 })
            end
            sys.dirty = true
          end
        end
        -- 5. Bottom dock
        if not handled then
          local dh = sys.dockHM.hit(px, py)
          if dh and dh.id == "dock_app" and dh.data then
            handled = true
            local appId = dh.data.appId
            local existing = wm.findByApp(appId)
            local top = wm.focused()
            if existing and top and top.id == existing.id and not existing.minimized then
              wm.minimize(existing)
            elseif existing then
              wm.focus(existing)
            else
              sys.launchApp(appId)
            end
            sys.dirty = true
          end
        end
        -- 6. Windows
        if not handled then
          wm.handlePointer(isTouch and "touch" or "click", px, py, raw[2])
          sys.dirty = true
        end
      end

    elseif evName == "mouse_scroll" and not sys.isMonitor then
      wm.handlePointer("scroll", raw[3], raw[4], raw[2])
      sys.dirty = true

    elseif evName == "key" then
      local normKey, synthChar = sys.tw.onKey(raw[2])
      if normKey == keys.f1 then
        sys.launchApp("chat")
      elseif normKey == keys.f2 then
        sys.launchApp("files")
      elseif normKey == keys.f3 then
        sys.launchApp("terminal")
      elseif normKey == keys.f4 then
        sys.launchApp("settings")
      elseif normKey == keys.f5 then
        sys.launcherOpen = not sys.launcherOpen
        sys.dirty = true
      elseif normKey == keys.f6 then
        sys.launchApp("sysmon")
      elseif normKey == keys.f7 then
        sys.launchApp("browser")
      elseif normKey == keys.f8 then
        sys.launchApp("printer")
      elseif normKey == keys.f9 then
        sys.launchApp("youtube")
      elseif normKey == keys.f12 then
        sys.running = false
        sys.exitMode = "shell"
      else
        wm.dispatchFocusedEvent({ type = "key", key = normKey, held = raw[3] })
        if synthChar then
          wm.dispatchFocusedEvent({ type = "char", char = synthChar })
        end
        sys.dirty = true
      end

    elseif evName == "char" then
      if sys.tw.onRealChar(raw[2]) then
        wm.dispatchFocusedEvent({ type = "char", char = raw[2] })
        sys.dirty = true
      end

    elseif evName == "paste" then
      wm.dispatchFocusedEvent({ type = "paste", text = raw[2] })
      sys.dirty = true

    elseif evName == "key_up" then
      sys.tw.onKeyUp(raw[2])
      wm.dispatchFocusedEvent({ type = "key_up", key = raw[2] })
    end

    if sys.dirty and sys.running then
      render(false)
    end
  end

  -- Clean restore on exit
  net.saveStore()
  config.save()
  local nt = term.native()
  if nt then
    term.redirect(nt)
    nt.setBackgroundColor(colors.black)
    nt.setTextColor(colors.white)
    nt.clear()
    nt.setCursorPos(1, 1)
  end
  if sys.exitMode == "reboot" then
    os.reboot()
  elseif sys.exitMode == "shutdown" then
    os.shutdown()
  else
    print("Exited FloatOS cleanly. Run /startup.lua to restart.")
  end
end

return kernel

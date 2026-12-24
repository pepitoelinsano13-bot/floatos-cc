-- SysMon: System monitor, disk usage, network traffic, and window manager task list

local ui = require("floatos.lib.ui")

local sysmon = {}

function sysmon.init(win)
  win.state = {}
end

function sysmon.draw(win, comp, roles, sys)
  local x, y, w, h = win.cx, win.cy, win.cw, win.ch
  local free = fs.getFreeSpace and fs.getFreeSpace("/") or 0
  local cap = fs.getCapacity and fs.getCapacity("/") or 1000000
  if not cap or cap <= 0 then cap = 1000000 end
  local used = math.max(0, cap - free)
  local pct = math.min(1, used / cap)

  local up = 0
  if os.epoch then
    up = math.floor(os.epoch("utc") / 1000 - (sys.startedAt or 0))
  end

  comp.drawText(x + 1, y + 1, "Node: " .. tostring(sys.config.get("hostname")) .. " (#" .. tostring(sys.net.id) .. ")", roles.accent, roles.surface, w - 2)
  comp.drawText(x + 1, y + 2, "Lua: " .. tostring(_VERSION) .. " | Up: " .. up .. "s", roles.text, roles.surface, w - 2)

  comp.drawText(x + 1, y + 4, "Disk: " .. ui.formatBytes(used) .. " / " .. ui.formatBytes(cap) .. " (" .. math.floor(pct * 100) .. "%)", roles.textMuted, roles.surface, w - 2)
  ui.drawProgressBar(comp, x + 1, y + 5, math.max(8, w - 2), pct, pct > 0.85 and roles.danger or roles.accent, roles.surfaceAlt)

  comp.drawText(x + 1, y + 7, "Mesh: " .. #sys.net.modems .. " modems | " .. sys.net.onlinePeerCount() .. " peers | TX:" .. sys.net.txCount .. " RX:" .. sys.net.rxCount, roles.success, roles.surface, w - 2)

  comp.drawText(x + 1, y + 9, "WINDOWS (" .. #sys.wm.windows .. "):", roles.textMuted, roles.surface, w - 2)
  local ry = y + 10
  for _, wobj in ipairs(sys.wm.windows) do
    if ry >= y + h then break end
    local lbl = ui.truncate(wobj.title .. (wobj.minimized and " [min]" or ""), math.max(6, w - 16))
    comp.drawText(x + 2, ry, lbl, roles.text, roles.surface)
    if w - 14 >= 6 then
      ui.drawButton(comp, win.hm, "sm_foc", x + w - 12, ry, 5, "Show", roles.selFg, roles.accent, { id = wobj.id })
      ui.drawButton(comp, win.hm, "sm_kill", x + w - 6, ry, 5, "Kill", colors.white, roles.danger, { id = wobj.id })
    end
    ry = ry + 1
  end
end

function sysmon.onEvent(win, ev, sys)
  if (ev.type == "touch" or ev.type == "click") and ev.hit and ev.hit.data then
    local target = sys.wm.findById(ev.hit.data.id)
    if not target then return end
    if ev.hit.id == "sm_foc" then
      sys.wm.focus(target)
    elseif ev.hit.id == "sm_kill" then
      sys.wm.close(target.id)
    end
  end
end

return sysmon

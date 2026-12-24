-- Control IO: Peripherals inspector, 6-side Redstone control, and Modem/Mesh status

local ui = require("floatos.lib.ui")

local hardware = {}

local SIDES = { "top", "bottom", "left", "right", "front", "back" }

function hardware.init(win, sys, args)
  win.state = {
    tab = (args and args.tab) or "peripherals", -- "peripherals", "redstone", "mesh"
    selectedSide = nil,
  }
end

function hardware.onOpenArgs(win, args)
  if args and args.tab then
    win.state.tab = args.tab
  end
end

function hardware.draw(win, comp, roles, sys)
  local st = win.state
  local x, y, w, h = win.cx, win.cy, win.cw, win.ch

  -- Tab strip
  comp.fillRect(x, y, w, 1, roles.surfaceAlt, roles.text, " ")
  local tabs = {
    { id = "peripherals", lbl = "Periphs" },
    { id = "redstone", lbl = "Redstone" },
    { id = "mesh", lbl = "Mesh/Net" },
  }
  local tx = x + 1
  for _, t in ipairs(tabs) do
    local act = (st.tab == t.id)
    ui.drawButton(comp, win.hm, "hw_tab", tx, y, #t.lbl + 2, t.lbl, act and roles.selFg or roles.text, act and roles.accent or roles.btnBg, { tab = t.id })
    tx = tx + #t.lbl + 3
  end

  local by = y + 2
  if st.tab == "peripherals" then
    local names = peripheral.getNames()
    if #names == 0 then
      comp.drawText(x + 2, by, "No peripherals attached.", roles.textMuted, roles.surface)
      return
    end
    for i, side in ipairs(names) do
      if by + i - 1 >= y + h - 1 then break end
      local ptype = peripheral.getType(side) or "unknown"
      local methods = peripheral.getMethods and peripheral.getMethods(side) or {}
      local sel = (st.selectedSide == side)
      local bg = sel and roles.selBg or roles.surface
      local fg = sel and roles.selFg or roles.text
      comp.fillRect(x + 1, by + i - 1, w - 2, 1, bg, fg, " ")
      comp.drawText(x + 2, by + i - 1, ui.truncate(side .. " : " .. ptype .. " (" .. #methods .. "m)", w - 4), fg, bg)
      win.hm.add("hw_periph", x + 1, by + i - 1, w - 2, 1, { side = side })
    end
    if st.selectedSide and peripheral.isPresent(st.selectedSide) then
      local methods = peripheral.getMethods and peripheral.getMethods(st.selectedSide) or {}
      local infoY = y + h - 2
      comp.fillRect(x, infoY, w, 2, roles.barBg, roles.text, " ")
      comp.drawText(x + 1, infoY, "Methods (" .. st.selectedSide .. "):", roles.accent, roles.barBg, w - 2)
      comp.drawText(x + 1, infoY + 1, ui.truncate(table.concat(methods, ", "), w - 2), roles.textMuted, roles.barBg)
    end

  elseif st.tab == "redstone" then
    comp.drawText(x + 1, by, "Side     IN   OUT  Control", roles.textMuted, roles.surface, w - 2)
    for i, side in ipairs(SIDES) do
      local ry = by + i
      if ry < y + h then
        local inLvl = redstone and redstone.getAnalogInput and redstone.getAnalogInput(side) or 0
        local outLvl = redstone and redstone.getAnalogOutput and redstone.getAnalogOutput(side) or 0
        comp.drawText(x + 1, ry, string.format("%-7s %2d   %2d", side, inLvl, outLvl), roles.text, roles.surface)
        local bx = x + 18
        if bx + 12 <= x + w then
          ui.drawButton(comp, win.hm, "rs_dec", bx, ry, 3, "-", roles.text, roles.btnBg, { side = side, val = math.max(0, outLvl - 1) })
          ui.drawButton(comp, win.hm, "rs_tog", bx + 4, ry, 5, outLvl > 0 and "OFF" or "ON", outLvl > 0 and colors.white or colors.black, outLvl > 0 and roles.danger or roles.success, { side = side, val = outLvl > 0 and 0 or 15 })
          ui.drawButton(comp, win.hm, "rs_inc", bx + 10, ry, 3, "+", roles.text, roles.btnBg, { side = side, val = math.min(15, outLvl + 1) })
        end
      end
    end

  elseif st.tab == "mesh" then
    local net = sys.net
    comp.drawText(x + 1, by, "FloatMesh Protocol: " .. tostring(net.PROTOCOL or "floatos_mesh_v1"), roles.accent, roles.surface, w - 2)
    comp.drawText(x + 1, by + 1, "Node ID: #" .. tostring(net.id) .. " | TX:" .. net.txCount .. " RX:" .. net.rxCount, roles.text, roles.surface, w - 2)
    ui.drawButton(comp, win.hm, "hw_rescan", x + 1, by + 2, 11, "Rescan", roles.selFg, roles.accent)
    ui.drawButton(comp, win.hm, "hw_ping", x + 13, by + 2, 12, "Broadcast", colors.black, roles.success)

    local ry = by + 4
    comp.drawText(x + 1, ry, "MODEMS (" .. #net.modems .. "):", roles.textMuted, roles.surface, w - 2)
    ry = ry + 1
    for _, m in ipairs(net.modems) do
      if ry >= y + h then break end
      comp.drawText(x + 2, ry, "\7 " .. m.side .. " (" .. m.modemType .. ")", roles.success, roles.surface, w - 3)
      ry = ry + 1
    end
    ry = ry + 1
    if ry < y + h then
      comp.drawText(x + 1, ry, "PEERS (" .. net.onlinePeerCount() .. " online):", roles.textMuted, roles.surface, w - 2)
      ry = ry + 1
    end
    for _, p in ipairs(net.sortedPeers()) do
      if ry >= y + h then break end
      local dot = p.online and roles.success or roles.textMuted
      comp.setCell(x + 2, ry, "\7", dot, roles.surface)
      comp.drawText(x + 4, ry, ui.truncate(p.username .. " (#" .. p.id .. ") v" .. tostring(p.version or "?"), w - 5), roles.text, roles.surface)
      ry = ry + 1
    end
  end
end

function hardware.onEvent(win, ev, sys)
  local st = win.state
  if (ev.type == "touch" or ev.type == "click") and ev.hit then
    local id = ev.hit.id
    if id == "hw_tab" and ev.hit.data then
      st.tab = ev.hit.data.tab
    elseif id == "hw_periph" and ev.hit.data then
      st.selectedSide = ev.hit.data.side
    elseif (id == "rs_dec" or id == "rs_inc" or id == "rs_tog") and ev.hit.data then
      if redstone and redstone.setAnalogOutput then
        pcall(redstone.setAnalogOutput, ev.hit.data.side, ev.hit.data.val)
      end
    elseif id == "hw_rescan" then
      sys.net.scanModems()
      sys.notify.push("FloatMesh", tostring(#sys.net.modems) .. " modem(s) active", { kind = "info", duration = 3 })
    elseif id == "hw_ping" then
      sys.net.broadcastPresence("hello")
      sys.notify.push("FloatMesh", "Discovery beacon sent", { kind = "info", duration = 3 })
    end
  end
end

return hardware

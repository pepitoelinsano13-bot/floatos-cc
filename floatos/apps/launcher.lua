-- FloatOS App Launcher Overlay

local ui = require("floatos.lib.ui")

local launcher = {}

function launcher.draw(comp, roles, sys, hm)
  local apps = sys.registry.apps
  local cols = comp.w >= 54 and 4 or 2
  local rows = math.ceil(#apps / cols)
  local cardW = comp.w >= 54 and 12 or 11
  local cardH = 3
  local padX = 2
  local padY = 1
  local lw = math.min(comp.w - 4, cols * cardW + (cols - 1) * 1 + padX * 2)
  local lh = math.min(comp.h - 4, rows * cardH + (rows - 1) * 1 + padY * 2 + 3)
  local lx = math.floor((comp.w - lw) / 2) + 1
  local ly = math.max(3, math.floor((comp.h - lh) / 2))

  comp.drawShadow(lx, ly, lw, lh, roles.shadow)
  comp.fillRect(lx, ly, lw, lh, roles.barBg, roles.text, " ")
  comp.drawBox(lx, ly, lw, lh, roles.barBg, roles.borderActive)

  -- Header
  comp.drawText(lx + 2, ly + 1, "\4 FloatOS Apps", roles.accent, roles.barBg, lw - 14)
  comp.drawText(lx + lw - 12, ly + 1, ui.truncate("ID #" .. tostring(sys.net.id), 10), roles.textMuted, roles.barBg, 10)
  hm.add("launcher_bg", lx, ly, lw, lh)

  local startY = ly + 3
  local unread = sys.net.totalUnread()
  for i, a in ipairs(apps) do
    local col = (i - 1) % cols
    local row = math.floor((i - 1) / cols)
    local cx = lx + padX + col * (cardW + 1)
    local cy = startY + row * (cardH + 1)
    if cy + cardH - 1 < ly + lh then
      local isChatBadge = (a.id == "chat" and unread > 0)
      local cBg = isChatBadge and roles.badge or roles.surfaceAlt
      comp.fillRect(cx, cy, cardW, cardH, cBg, roles.text, " ")
      comp.drawTextCenter(cx, cy, cardW, a.icon, isChatBadge and colors.white or a.accent, cBg)
      comp.drawTextCenter(cx, cy + 1, cardW, ui.truncate(a.shortTitle, cardW - 2), isChatBadge and colors.white or roles.text, cBg)
      if isChatBadge then
        comp.drawTextCenter(cx, cy + 2, cardW, tostring(unread) .. " new", colors.white, cBg)
      else
        comp.drawTextCenter(cx, cy + 2, cardW, "open", roles.textMuted, cBg)
      end
      hm.add("launch_app", cx, cy, cardW, cardH, { appId = a.id })
    end
  end

  -- Bottom info line
  if lh >= 6 then
    local info = tostring(sys.config.get("username")) .. " | Peers: " .. tostring(sys.net.onlinePeerCount())
    comp.drawTextCenter(lx + 1, ly + lh - 2, lw - 2, ui.truncate(info, lw - 4), roles.textMuted, roles.barBg)
  end
end

return launcher

-- FloatSettings: Appearance, Display (bottom monitor), Profile, and GitHub OTA updates

local ui = require("floatos.lib.ui")

local settings = {}

local MON_SIDES = { "bottom", "auto", "top", "left", "right", "front", "back", "term" }
local SCALES = { 0.5, 1.0, 1.5, 2.0 }
local WALLPAPERS = { "grid", "horizon", "clean" }
local AVATAR_COLORS = { colors.cyan, colors.lightBlue, colors.lime, colors.yellow, colors.orange, colors.pink, colors.purple }

function settings.init(win)
  win.state = {
    tab = "appearance",
    statusMsg = "",
    editingField = nil, -- "username" or "hostname"
  }
end

function settings.draw(win, comp, roles, sys)
  local st = win.state
  local cfg = sys.config
  local x, y, w, h = win.cx, win.cy, win.cw, win.ch

  comp.fillRect(x, y, w, 1, roles.surfaceAlt, roles.text, " ")
  local tabs = {
    { id = "appearance", lbl = "Theme" },
    { id = "display", lbl = "Display" },
    { id = "profile", lbl = "Profile" },
    { id = "system", lbl = "System" },
  }
  local tx = x + 1
  for _, t in ipairs(tabs) do
    local act = (st.tab == t.id)
    ui.drawButton(comp, win.hm, "set_tab", tx, y, #t.lbl + 2, t.lbl, act and roles.selFg or roles.text, act and roles.accent or roles.btnBg, { tab = t.id })
    tx = tx + #t.lbl + 3
  end

  local by = y + 2
  if st.tab == "appearance" then
    comp.drawText(x + 1, by, "Color Theme:", roles.accent, roles.surface)
    local cur = cfg.get("theme")
    local ry = by + 1
    for _, tid in ipairs(sys.theme.order) do
      local tdef = sys.theme.get(tid)
      local act = (cur == tid)
      ui.drawButton(comp, win.hm, "set_theme", x + 2, ry, math.min(24, w - 4), (act and "\7 " or "  ") .. tdef.name, act and roles.selFg or roles.text, act and roles.accent or roles.surfaceAlt, { theme = tid })
      ry = ry + 1
    end
    ry = ry + 1
    if ry < y + h - 2 then
      comp.drawText(x + 1, ry, "Wallpaper Style:", roles.accent, roles.surface)
      local wx = x + 2
      for _, wp in ipairs(WALLPAPERS) do
        local act = (cfg.get("wallpaper") == wp)
        ui.drawButton(comp, win.hm, "set_wp", wx, ry + 1, #wp + 2, wp, act and roles.selFg or roles.text, act and roles.accent or roles.btnBg, { wp = wp })
        wx = wx + #wp + 3
      end
    end

  elseif st.tab == "display" then
    comp.drawText(x + 1, by, "Target Monitor Side:", roles.accent, roles.surface)
    comp.drawText(x + 1, by + 1, "Active: " .. tostring(sys.monitorSide or "term") .. " (" .. comp.w .. "x" .. comp.h .. ")", roles.textMuted, roles.surface)
    local sx, sy = x + 2, by + 3
    for _, s in ipairs(MON_SIDES) do
      if sx + #s + 3 > x + w then sx = x + 2; sy = sy + 1 end
      local act = (cfg.get("monitorSide") == s)
      ui.drawButton(comp, win.hm, "set_mon", sx, sy, #s + 2, s, act and roles.selFg or roles.text, act and roles.accent or roles.btnBg, { side = s })
      sx = sx + #s + 3
    end
    sy = sy + 2
    if sy + 1 < y + h then
      comp.drawText(x + 1, sy, "Monitor Text Scale:", roles.accent, roles.surface)
      local cx = x + 2
      for _, sc in ipairs(SCALES) do
        local lbl = tostring(sc)
        local act = (tonumber(cfg.get("textScale")) == sc)
        ui.drawButton(comp, win.hm, "set_scale", cx, sy + 1, #lbl + 2, lbl, act and roles.selFg or roles.text, act and roles.accent or roles.btnBg, { scale = sc })
        cx = cx + #lbl + 3
      end
    end

  elseif st.tab == "profile" then
    comp.drawText(x + 1, by, "Username:", roles.accent, roles.surface)
    ui.drawInput(comp, win.hm, "set_user", x + 1, by + 1, math.max(12, w - 4), tostring(cfg.get("username")), "username", st.editingField == "username", roles)
    comp.drawText(x + 1, by + 3, "Hostname:", roles.accent, roles.surface)
    ui.drawInput(comp, win.hm, "set_host", x + 1, by + 4, math.max(12, w - 4), tostring(cfg.get("hostname")), "hostname", st.editingField == "hostname", roles)
    comp.drawText(x + 1, by + 6, "Chat Color:", roles.accent, roles.surface)
    local cx = x + 2
    for _, col in ipairs(AVATAR_COLORS) do
      local act = (cfg.get("avatarColor") == col)
      ui.drawButton(comp, win.hm, "set_acol", cx, by + 7, 3, act and "\7" or " ", colors.black, col, { col = col })
      cx = cx + 4
    end

  elseif st.tab == "system" then
    comp.drawText(x + 1, by, "FloatOS v" .. tostring(cfg.get("version")), roles.accent, roles.surface)
    local sa = cfg.get("soundAlerts") ~= false
    ui.drawButton(comp, win.hm, "set_sound", x + 1, by + 2, 20, "Sound Alerts: " .. (sa and "ON" or "OFF"), sa and roles.selFg or roles.text, sa and roles.success or roles.btnBg)
    ui.drawButton(comp, win.hm, "set_ota", x + 1, by + 4, 24, "Update from GitHub", colors.white, roles.accentAlt)
    ui.drawButton(comp, win.hm, "set_reset", x + 1, by + 6, 20, "Reset Defaults", colors.white, roles.danger)
    if #st.statusMsg > 0 then
      comp.drawText(x + 1, by + 8, ui.truncate(st.statusMsg, w - 2), roles.warning, roles.surface)
    end
  end
end

function settings.onEvent(win, ev, sys)
  local st = win.state
  local cfg = sys.config

  if ev.type == "char" and st.editingField then
    local cur = tostring(cfg.get(st.editingField) or "")
    cfg.set(st.editingField, cur .. ev.char)
    sys.net.broadcastPresence("heartbeat")
    return
  elseif ev.type == "key" and st.editingField then
    if ev.key == keys.backspace then
      local cur = tostring(cfg.get(st.editingField) or "")
      cfg.set(st.editingField, string.sub(cur, 1, math.max(0, #cur - 1)))
    elseif ev.key == keys.enter then
      st.editingField = nil
      sys.net.broadcastPresence("heartbeat")
    end
    return
  end

  if (ev.type == "touch" or ev.type == "click") and ev.hit then
    local id = ev.hit.id
    if id == "set_tab" and ev.hit.data then
      st.tab = ev.hit.data.tab
      st.editingField = nil
    elseif id == "set_theme" and ev.hit.data then
      sys.applyTheme(ev.hit.data.theme)
    elseif id == "set_wp" and ev.hit.data then
      cfg.set("wallpaper", ev.hit.data.wp)
    elseif id == "set_mon" and ev.hit.data then
      sys.setDisplay(ev.hit.data.side, cfg.get("textScale"))
    elseif id == "set_scale" and ev.hit.data then
      sys.setDisplay(cfg.get("monitorSide"), ev.hit.data.scale)
    elseif id == "set_user" or id == "set_host" then
      local field = (id == "set_user") and "username" or "hostname"
      st.editingField = field
      if ev.type == "touch" then
        sys.osk.open({
          label = field,
          value = tostring(cfg.get(field) or ""),
          winId = win.id,
          onChar = function(ch)
            cfg.set(field, tostring(cfg.get(field) or "") .. ch)
            sys.requestRedraw()
          end,
          onKey = function(k)
            if k == keys.backspace then
              local cur = tostring(cfg.get(field) or "")
              cfg.set(field, string.sub(cur, 1, math.max(0, #cur - 1)))
            elseif k == keys.enter then
              st.editingField = nil
              sys.net.broadcastPresence("heartbeat")
            end
            sys.requestRedraw()
          end,
        })
      end
    elseif id == "set_acol" and ev.hit.data then
      cfg.set("avatarColor", ev.hit.data.col)
      sys.net.broadcastPresence("heartbeat")
    elseif id == "set_sound" then
      local nextVal = not (cfg.get("soundAlerts") ~= false)
      cfg.set("soundAlerts", nextVal)
      sys.notify.soundEnabled = nextVal
    elseif id == "set_ota" then
      local url = "https://raw.githubusercontent.com/" .. cfg.get("repoOwner") .. "/" .. cfg.get("repoName") .. "/" .. cfg.get("repoBranch") .. "/install.lua"
      sys.launchApp("terminal", { cmd = "wget run " .. url .. " --update" })
      st.statusMsg = "Running OTA updater..."
    elseif id == "set_reset" then
      cfg.reset()
      sys.applyTheme(cfg.get("theme"))
      sys.setDisplay(cfg.get("monitorSide"), cfg.get("textScale"))
      st.statusMsg = "Defaults restored"
    end
  end
end

return settings

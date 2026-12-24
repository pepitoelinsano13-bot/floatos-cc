-- FloatOS toast notification center & history

local ui = require("floatos.lib.ui")

local notify = {}

local function nowSec()
  if os.epoch then
    return os.epoch("utc") / 1000
  end
  return os.clock and os.clock() or 0
end

function notify.new()
  local self = {
    toasts = {},
    history = {},
    maxHistory = 30,
    hm = ui.newHitMap(),
    soundEnabled = true,
  }

  local function chime(kind)
    if not self.soundEnabled then return end
    local spk = peripheral.find and peripheral.find("speaker")
    if spk and spk.playNote then
      local pitch = (kind == "buzz") and 18 or ((kind == "error") and 6 or 12)
      pcall(spk.playNote, "bell", 0.5, pitch)
    end
  end

  function self.push(title, body, opts)
    opts = opts or {}
    local entry = {
      id = tostring(nowSec()) .. "-" .. tostring(math.random(100, 999)),
      title = tostring(title or "FloatOS"),
      body = tostring(body or ""),
      kind = opts.kind or "info", -- info, msg, buzz, warn, error
      appId = opts.appId,
      appArgs = opts.appArgs,
      expiresAt = nowSec() + (opts.duration or 5),
      ts = ui.formatClock("24h"),
    }
    self.toasts[#self.toasts + 1] = entry
    while #self.toasts > 2 do
      table.remove(self.toasts, 1)
    end
    table.insert(self.history, 1, entry)
    while #self.history > self.maxHistory do
      table.remove(self.history)
    end
    if opts.chime ~= false then
      chime(entry.kind)
    end
    return entry
  end

  function self.tick()
    local now = nowSec()
    local changed = false
    for i = #self.toasts, 1, -1 do
      if now >= self.toasts[i].expiresAt then
        table.remove(self.toasts, i)
        changed = true
      end
    end
    return changed
  end

  function self.clearAll()
    self.toasts = {}
    self.history = {}
  end

  function self.draw(comp, roles)
    self.hm.clear()
    if #self.toasts == 0 then return end
    local tw = math.min(34, comp.w - 4)
    local tx = comp.w - tw - 1
    local ty = 3
    for i = #self.toasts, 1, -1 do
      local t = self.toasts[i]
      if ty + 2 < comp.h - 2 then
        local accent = roles.accent
        if t.kind == "buzz" then accent = roles.warning
        elseif t.kind == "error" then accent = roles.danger
        elseif t.kind == "msg" then accent = roles.success
        end
        comp.drawShadow(tx, ty, tw, 3, roles.shadow)
        comp.fillRect(tx, ty, tw, 3, roles.barBg, roles.text, " ")
        comp.drawBox(tx, ty, tw, 3, roles.barBg, accent)
        comp.drawText(tx + 1, ty, "\7 " .. ui.truncate(t.title, tw - 6), accent, roles.barBg, tw - 5)
        comp.drawText(tx + tw - 2, ty, "X", roles.textMuted, roles.barBg, 1)
        comp.drawText(tx + 1, ty + 1, ui.truncate(t.body, tw - 2), roles.text, roles.barBg, tw - 2)
        self.hm.add("toast", tx, ty, tw, 3, t)
        self.hm.add("toast_close", tx + tw - 3, ty, 3, 1, t)
        ty = ty + 4
      end
    end
  end

  function self.handleTouch(px, py)
    if #self.toasts == 0 then return nil end
    local hit = self.hm.hit(px, py)
    if not hit then return nil end
    local target = hit.data
    for i = #self.toasts, 1, -1 do
      if self.toasts[i].id == target.id then
        table.remove(self.toasts, i)
        break
      end
    end
    if hit.id == "toast_close" then
      return { action = "dismiss" }
    end
    return { action = "open", toast = target }
  end

  return self
end

return notify

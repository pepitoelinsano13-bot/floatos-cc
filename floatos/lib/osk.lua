-- FloatOS On-Screen Touch Keyboard (OSK)
-- Enables full typing on bottom monitor via monitor_touch

local ui = require("floatos.lib.ui")

local osk = {}

local ROWS_LOWER = {
  { "q","w","e","r","t","y","u","i","o","p" },
  { "a","s","d","f","g","h","j","k","l","-" },
  { "SH","z","x","c","v","b","n","m",".","BS" },
  { "123","SPACE","!","?","OK" },
}

local ROWS_UPPER = {
  { "Q","W","E","R","T","Y","U","I","O","P" },
  { "A","S","D","F","G","H","J","K","L","_" },
  { "SH","Z","X","C","V","B","N","M",",","BS" },
  { "123","SPACE",":","/","OK" },
}

local ROWS_NUM = {
  { "1","2","3","4","5","6","7","8","9","0" },
  { "@","#","$","%","&","*","(",")","+","=" },
  { "ABC","-","_","/","\\","\"","'",".",",","BS" },
  { "ABC","SPACE","<",">","OK" },
}

function osk.new()
  local self = {
    visible = false,
    shift = false,
    numMode = false,
    label = "Input",
    preview = "",
    targetWinId = nil,
    onChar = nil,
    onKey = nil,
    onDone = nil,
    autoSuppress = nil,
    hm = ui.newHitMap(),
    height = 7,
  }

  function self.setAutoSuppress(fn)
    self.autoSuppress = fn
  end

  function self.open(opts)
    if self.autoSuppress and self.autoSuppress() then
      return false
    end
    opts = opts or {}
    self.visible = true
    self.label = opts.label or "Input"
    self.preview = tostring(opts.value or "")
    self.targetWinId = opts.winId
    self.onChar = opts.onChar
    self.onKey = opts.onKey
    self.onDone = opts.onDone
    return true
  end

  function self.setPreview(val)
    self.preview = tostring(val or "")
  end

  function self.close()
    self.visible = false
    self.onChar = nil
    self.onKey = nil
    self.onDone = nil
    self.targetWinId = nil
  end

  function self.getRect(screenW, screenH)
    local h = math.min(7, math.max(6, screenH - 3))
    local w = math.min(screenW - 2, math.max(26, math.min(54, screenW - 2)))
    local x = math.floor((screenW - w) / 2) + 1
    local y = screenH - h
    if y < 2 then y = 2 end
    return x, y, w, h
  end

  function self.draw(comp, roles)
    self.hm.clear()
    if not self.visible then return end
    local x, y, w, h = self.getRect(comp.w, comp.h)
    comp.drawShadow(x, y, w, h, roles.shadow)
    comp.fillRect(x, y, w, h, roles.barBg, roles.text, " ")
    comp.drawBox(x, y, w, h, roles.barBg, roles.borderActive)

    -- Header preview row
    local prevW = w - 6
    comp.drawText(x + 1, y + 1, ui.truncate(self.label .. ": " .. self.preview, prevW), roles.accent, roles.barBg, prevW)
    ui.drawButton(comp, self.hm, "osk_close", x + w - 4, y + 1, 3, "X", roles.white or colors.white, roles.danger)

    local rows = self.numMode and ROWS_NUM or (self.shift and ROWS_UPPER or ROWS_LOWER)
    local innerW = w - 2
    for r = 1, #rows do
      local ry = y + 1 + r
      if ry <= y + h - 2 then
        local keysRow = rows[r]
        local totalUnits = 0
        for _, k in ipairs(keysRow) do
          if k == "SPACE" then
            totalUnits = totalUnits + 4
          elseif k == "SH" or k == "BS" or k == "123" or k == "ABC" or k == "OK" then
            totalUnits = totalUnits + 2
          else
            totalUnits = totalUnits + 1
          end
        end
        local gap = (innerW >= totalUnits * 2 + #keysRow) and 1 or 0
        local avail = innerW - gap * (#keysRow - 1)
        local cx = x + 1
        local used = 0
        for i, k in ipairs(keysRow) do
          local units = 1
          if k == "SPACE" then
            units = 4
          elseif k == "SH" or k == "BS" or k == "123" or k == "ABC" or k == "OK" then
            units = 2
          end
          local kw
          if i == #keysRow then
            kw = math.max(1, (x + 1 + innerW) - cx)
          else
            kw = math.max(1, math.floor((units * avail) / totalUnits))
          end
          if cx + kw > x + w - 1 then kw = (x + w - 1) - cx end
          if kw >= 1 then
            local bg = roles.surfaceAlt
            local fg = roles.text
            local label = k
            if k == "OK" then
              bg = roles.accent
              fg = roles.selFg
            elseif k == "BS" then
              bg = roles.danger
              fg = colors.white
              label = "<-"
            elseif k == "SH" then
              bg = self.shift and roles.accentAlt or roles.btnBg
              fg = self.shift and roles.selFg or roles.text
              label = "SH"
            elseif k == "123" or k == "ABC" then
              bg = roles.btnBg
              label = k
            elseif k == "SPACE" then
              bg = roles.surface
              label = "SPACE"
            end
            ui.drawButton(comp, self.hm, "key", cx, ry, kw, label, fg, bg, { key = k })
            cx = cx + kw + gap
            used = used + kw
          end
        end
      end
    end
  end

  function self.handleTouch(px, py, screenW, screenH)
    if not self.visible then return false end
    local x, y, w, h = self.getRect(screenW or 51, screenH or 19)
    local hit = self.hm.hit(px, py)
    if not hit then
      if px >= x and px <= x + w - 1 and py >= y and py <= y + h - 1 then
        return true
      end
      return false
    end

    if hit.id == "osk_close" then
      self.close()
      return true
    end

    if hit.id == "key" and hit.data and hit.data.key then
      local k = hit.data.key
      if k == "SH" then
        self.shift = not self.shift
        return true
      elseif k == "123" then
        self.numMode = true
        return true
      elseif k == "ABC" then
        self.numMode = false
        return true
      elseif k == "SPACE" then
        self.preview = self.preview .. " "
        if self.onChar then self.onChar(" ") end
        return true, "char", " "
      elseif k == "BS" then
        if #self.preview > 0 then
          self.preview = string.sub(self.preview, 1, #self.preview - 1)
        end
        if self.onKey then self.onKey(keys.backspace) end
        return true, "key", keys.backspace
      elseif k == "OK" then
        local cb = self.onKey
        local doneCb = self.onDone
        if cb then cb(keys.enter) end
        if doneCb then doneCb(self.preview) end
        self.close()
        return true, "key", keys.enter
      else
        self.preview = self.preview .. k
        if self.onChar then self.onChar(k) end
        if self.shift and not self.numMode then
          self.shift = false
        end
        return true, "char", k
      end
    end
    return true
  end

  return self
end

return osk

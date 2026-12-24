-- FloatOS Linked Typewriter Driver (Create: Aeronautics / Simulated)
-- Converts GLFW key-only events from "linked_typewriter" peripherals into clean "char" events
-- Prevents double-typing when the user types from the regular Computer GUI

local typewriter = {}

-- CC:Tweaked 1.122.0 / GLFW keycode -> { normal, shifted }
local CHAR_MAP = {
  [32] = { " ", " " },   -- space
  [39] = { "'", "\"" },  -- apostrophe
  [44] = { ",", "<" },   -- comma
  [45] = { "-", "_" },   -- minus
  [46] = { ".", ">" },   -- period
  [47] = { "/", "?" },   -- slash
  [48] = { "0", ")" },
  [49] = { "1", "!" },
  [50] = { "2", "@" },
  [51] = { "3", "#" },
  [52] = { "4", "$" },
  [53] = { "5", "%" },
  [54] = { "6", "^" },
  [55] = { "7", "&" },
  [56] = { "8", "*" },
  [57] = { "9", "(" },
  [59] = { ";", ":" },   -- semicolon
  [61] = { "=", "+" },   -- equals
  [91] = { "[", "{" },   -- leftBracket
  [92] = { "\\", "|" },  -- backslash
  [93] = { "]", "}" },   -- rightBracket
  [96] = { "`", "~" },   -- grave
  -- Numpad
  [320] = { "0", "0" },
  [321] = { "1", "1" },
  [322] = { "2", "2" },
  [323] = { "3", "3" },
  [324] = { "4", "4" },
  [325] = { "5", "5" },
  [326] = { "6", "6" },
  [327] = { "7", "7" },
  [328] = { "8", "8" },
  [329] = { "9", "9" },
  [330] = { ".", "." },
  [331] = { "/", "/" },
  [332] = { "*", "*" },
  [333] = { "-", "-" },
  [334] = { "+", "+" },
  [336] = { "=", "=" },
}

for c = 65, 90 do
  local lower = string.char(c + 32)
  local upper = string.char(c)
  CHAR_MAP[c] = { lower, upper }
end

local KEY_LSHIFT = (keys and keys.leftShift) or 340
local KEY_RSHIFT = (keys and keys.rightShift) or 344
local KEY_CAPSLOCK = (keys and keys.capsLock) or 280
local KEY_LCTRL = (keys and keys.leftCtrl) or 341
local KEY_RCTRL = (keys and keys.rightCtrl) or 345
local KEY_LALT = (keys and keys.leftAlt) or 342
local KEY_RALT = (keys and keys.rightAlt) or 346
local KEY_NUMPAD_ENTER = (keys and keys.numPadEnter) or 335
local KEY_ENTER = (keys and keys.enter) or 257

local function nowSec()
  if os.epoch then return os.epoch("utc") / 1000 end
  return os.clock and os.clock() or 0
end

function typewriter.new()
  local self = {
    devices = {},       -- { { side = "back", dev = <peripheral> }, ... }
    shiftLeft = false,
    shiftRight = false,
    capsLock = false,
    ctrlHeld = false,
    altHeld = false,
    oskMuted = true,    -- hide touch OSK by default while a Linked Typewriter is attached
    pending = nil,      -- { char = "a", timerId = N }
    suppressChar = nil, -- { char = "a", untilTs = t }
  }

  function self.scan()
    self.devices = {}
    if not peripheral or not peripheral.getNames then return self.devices end
    for _, side in ipairs(peripheral.getNames()) do
      if peripheral.getType(side) == "linked_typewriter" then
        local dev = peripheral.wrap(side)
        if dev then
          self.devices[#self.devices + 1] = { side = side, dev = dev }
        end
      end
    end
    return self.devices
  end

  function self.hasTypewriter()
    return #self.devices > 0
  end

  function self.primarySide()
    if self.devices[1] then return self.devices[1].side end
    return nil
  end

  function self.isKeyPressedOnTypewriter(keyCode)
    for _, entry in ipairs(self.devices) do
      if entry.dev and entry.dev.getPressedKeyCodes then
        local ok, list = pcall(entry.dev.getPressedKeyCodes)
        if ok and type(list) == "table" then
          for _, k in ipairs(list) do
            if tonumber(k) == keyCode then
              return true
            end
          end
        end
      end
    end
    return false
  end

  local function isShiftActive()
    if self.shiftLeft or self.shiftRight then return true end
    if self.isKeyPressedOnTypewriter(KEY_LSHIFT) or self.isKeyPressedOnTypewriter(KEY_RSHIFT) then
      return true
    end
    return false
  end

  function self.keyToChar(keyCode)
    local pair = CHAR_MAP[keyCode]
    if not pair then return nil end
    local shifted = isShiftActive()
    if keyCode >= 65 and keyCode <= 90 then
      local upper = (shifted ~= self.capsLock)
      return upper and pair[2] or pair[1]
    end
    return shifted and pair[2] or pair[1]
  end

  -- Returns (normalizedKeyCode, immediateCharOrNil)
  function self.onKey(keyCode)
    if keyCode == KEY_LSHIFT then
      self.shiftLeft = true
      return keyCode, nil
    elseif keyCode == KEY_RSHIFT then
      self.shiftRight = true
      return keyCode, nil
    elseif keyCode == KEY_CAPSLOCK then
      self.capsLock = not self.capsLock
      return keyCode, nil
    elseif keyCode == KEY_LCTRL or keyCode == KEY_RCTRL then
      self.ctrlHeld = true
      return keyCode, nil
    elseif keyCode == KEY_LALT or keyCode == KEY_RALT then
      self.altHeld = true
      return keyCode, nil
    elseif keyCode == KEY_NUMPAD_ENTER then
      return KEY_ENTER, nil
    end

    if not self.hasTypewriter() then
      return keyCode, nil
    end
    if self.ctrlHeld or self.altHeld then
      return keyCode, nil
    end

    local ch = self.keyToChar(keyCode)
    if not ch then
      return keyCode, nil
    end

    if self.isKeyPressedOnTypewriter(keyCode) then
      self.pending = nil
      self.suppressChar = { char = ch, untilTs = nowSec() + 0.08 }
      return keyCode, ch
    end

    -- Ultra-fast tap OR normal Computer GUI key: defer 50ms so real "char" wins cleanly
    if os.startTimer then
      local tid = os.startTimer(0.05)
      self.pending = { char = ch, timerId = tid }
    end
    return keyCode, nil
  end

  function self.onKeyUp(keyCode)
    if keyCode == KEY_LSHIFT then
      self.shiftLeft = false
    elseif keyCode == KEY_RSHIFT then
      self.shiftRight = false
    elseif keyCode == KEY_LCTRL or keyCode == KEY_RCTRL then
      self.ctrlHeld = false
    elseif keyCode == KEY_LALT or keyCode == KEY_RALT then
      self.altHeld = false
    end
  end

  -- Returns true if the real "char" event should be forwarded, false to drop duplicate
  function self.onRealChar(ch)
    self.pending = nil
    if self.suppressChar then
      if self.suppressChar.char == ch and nowSec() <= self.suppressChar.untilTs then
        self.suppressChar = nil
        return false
      end
      if nowSec() > self.suppressChar.untilTs then
        self.suppressChar = nil
      end
    end
    return true
  end

  -- Returns synthesized char string if deferred tap timer expired, else nil
  function self.onTimer(timerId)
    if self.pending and self.pending.timerId == timerId then
      local ch = self.pending.char
      self.pending = nil
      return ch
    end
    return nil
  end

  self.scan()
  return self
end

return typewriter

-- FloatOS double-buffered blit compositor
-- Guarantees #text == #fg == #bg and lowercase hex chars on every row

local compositor = {}

local COLOR_TO_HEX = {
  [colors.white]     = "0",
  [colors.orange]    = "1",
  [colors.magenta]   = "2",
  [colors.lightBlue] = "3",
  [colors.yellow]    = "4",
  [colors.lime]      = "5",
  [colors.pink]      = "6",
  [colors.gray]      = "7",
  [colors.lightGray] = "8",
  [colors.cyan]      = "9",
  [colors.purple]    = "a",
  [colors.blue]      = "b",
  [colors.brown]     = "c",
  [colors.green]     = "d",
  [colors.red]       = "e",
  [colors.black]     = "f",
}

local VALID_HEX = {}
for _, h in pairs(COLOR_TO_HEX) do
  VALID_HEX[h] = true
end

local function toHex(col, fallback)
  if type(col) == "string" then
    local lc = string.lower(string.sub(col, 1, 1))
    if VALID_HEX[lc] then return lc end
    return fallback or "0"
  end
  return COLOR_TO_HEX[col] or fallback or "0"
end

-- Sanitize string to single-byte safe characters (replace newlines/tabs)
local function sanitizeText(s)
  if type(s) ~= "string" then s = tostring(s or "") end
  s = string.gsub(s, "\r", "")
  s = string.gsub(s, "\n", " ")
  s = string.gsub(s, "\t", " ")
  return s
end

compositor.toHex = toHex

function compositor.new(display)
  local w, h = display.getSize()
  local self = {
    display = display,
    w = math.max(1, math.floor(w)),
    h = math.max(1, math.floor(h)),
    chars = {},
    fgs = {},
    bgs = {},
    prevText = {},
    prevFg = {},
    prevBg = {},
    clip = nil,
  }

  local function allocRows(bgHex)
    local b = bgHex or "f"
    for y = 1, self.h do
      local rc, rf, rb = {}, {}, {}
      for x = 1, self.w do
        rc[x] = " "
        rf[x] = "0"
        rb[x] = b
      end
      self.chars[y] = rc
      self.fgs[y] = rf
      self.bgs[y] = rb
    end
  end

  allocRows("f")

  function self.resize(newDisplay)
    if newDisplay then self.display = newDisplay end
    local nw, nh = self.display.getSize()
    self.w = math.max(1, math.floor(nw))
    self.h = math.max(1, math.floor(nh))
    self.chars, self.fgs, self.bgs = {}, {}, {}
    self.prevText, self.prevFg, self.prevBg = {}, {}, {}
    allocRows("f")
  end

  function self.setClip(x, y, cw, ch)
    if not x then
      self.clip = nil
      return
    end
    local x1 = math.max(1, math.floor(x))
    local y1 = math.max(1, math.floor(y))
    local x2 = math.min(self.w, math.floor(x + cw - 1))
    local y2 = math.min(self.h, math.floor(y + ch - 1))
    self.clip = { x1 = x1, y1 = y1, x2 = x2, y2 = y2 }
  end

  function self.clearClip()
    self.clip = nil
  end

  function self.clear(bg, fg)
    local bh = toHex(bg, "f")
    local fh = toHex(fg, "0")
    for y = 1, self.h do
      local rc, rf, rb = self.chars[y], self.fgs[y], self.bgs[y]
      for x = 1, self.w do
        rc[x] = " "
        rf[x] = fh
        rb[x] = bh
      end
    end
  end

  function self.setCell(x, y, ch, fg, bg)
    x = math.floor(x)
    y = math.floor(y)
    if x < 1 or y < 1 or x > self.w or y > self.h then return end
    if self.clip then
      if x < self.clip.x1 or x > self.clip.x2 or y < self.clip.y1 or y > self.clip.y2 then
        return
      end
    end
    if ch ~= nil then
      local c = type(ch) == "string" and string.sub(ch, 1, 1) or " "
      if c == "" or c == "\n" or c == "\r" or c == "\t" then c = " " end
      self.chars[y][x] = c
    end
    if fg ~= nil then self.fgs[y][x] = toHex(fg, "0") end
    if bg ~= nil then self.bgs[y][x] = toHex(bg, "f") end
  end

  function self.fillRect(x, y, rw, rh, bg, fg, ch)
    x = math.floor(x)
    y = math.floor(y)
    rw = math.floor(rw)
    rh = math.floor(rh)
    if rw <= 0 or rh <= 0 then return end
    local x1 = math.max(1, x)
    local y1 = math.max(1, y)
    local x2 = math.min(self.w, x + rw - 1)
    local y2 = math.min(self.h, y + rh - 1)
    if self.clip then
      x1 = math.max(x1, self.clip.x1)
      y1 = math.max(y1, self.clip.y1)
      x2 = math.min(x2, self.clip.x2)
      y2 = math.min(y2, self.clip.y2)
    end
    if x1 > x2 or y1 > y2 then return end
    local bh = bg ~= nil and toHex(bg, "f") or nil
    local fh = fg ~= nil and toHex(fg, "0") or nil
    local c = nil
    if ch ~= nil then
      c = type(ch) == "string" and string.sub(ch, 1, 1) or " "
      if c == "" then c = " " end
    end
    for py = y1, y2 do
      local rc, rf, rb = self.chars[py], self.fgs[py], self.bgs[py]
      for px = x1, x2 do
        if c ~= nil then rc[px] = c end
        if fh ~= nil then rf[px] = fh end
        if bh ~= nil then rb[px] = bh end
      end
    end
  end

  function self.drawText(x, y, str, fg, bg, maxW)
    y = math.floor(y)
    x = math.floor(x)
    if y < 1 or y > self.h then return end
    local s = sanitizeText(str)
    if maxW and maxW >= 0 and #s > maxW then
      s = string.sub(s, 1, math.floor(maxW))
    end
    local fh = fg ~= nil and toHex(fg, "0") or nil
    local bh = bg ~= nil and toHex(bg, "f") or nil
    local rc, rf, rb = self.chars[y], self.fgs[y], self.bgs[y]
    local c1, c2 = 1, self.w
    if self.clip then
      if y < self.clip.y1 or y > self.clip.y2 then return end
      c1 = self.clip.x1
      c2 = self.clip.x2
    end
    local len = #s
    for i = 1, len do
      local px = x + i - 1
      if px >= c1 and px <= c2 then
        rc[px] = string.sub(s, i, i)
        if fh ~= nil then rf[px] = fh end
        if bh ~= nil then rb[px] = bh end
      end
    end
  end

  function self.drawTextCenter(x, y, areaW, str, fg, bg)
    local s = sanitizeText(str)
    if #s > areaW then s = string.sub(s, 1, math.max(0, areaW)) end
    local tx = x + math.floor((areaW - #s) / 2)
    self.drawText(tx, y, s, fg, bg, areaW)
  end

  function self.drawBox(x, y, bw, bh, bg, borderFg)
    if bw <= 0 or bh <= 0 then return end
    self.fillRect(x, y, bw, bh, bg, borderFg, " ")
    if bw < 2 or bh < 2 then return end
    local topStr = string.rep("\140", bw - 2)
    self.drawText(x + 1, y, topStr, borderFg, bg)
    self.drawText(x + 1, y + bh - 1, topStr, borderFg, bg)
    for py = y + 1, y + bh - 2 do
      self.setCell(x, py, "\149", borderFg, bg)
      self.setCell(x + bw - 1, py, "\149", bg, borderFg)
    end
    self.setCell(x, y, "\151", borderFg, bg)
    self.setCell(x + bw - 1, y, "\148", bg, borderFg)
    self.setCell(x, y + bh - 1, "\138", borderFg, bg)
    self.setCell(x + bw - 1, y + bh - 1, "\133", borderFg, bg)
  end

  function self.drawPill(x, y, text, fg, bg, outerBg)
    local s = sanitizeText(text)
    local cap = outerBg
    if cap ~= nil then
      self.setCell(x, y, "\149", cap, bg)
      self.drawText(x + 1, y, s, fg, bg)
      self.setCell(x + 1 + #s, y, "\149", bg, cap)
      return #s + 2
    else
      self.drawText(x, y, " " .. s .. " ", fg, bg)
      return #s + 2
    end
  end

  function self.drawShadow(x, y, sw, sh, shadowBg)
    local shHex = toHex(shadowBg, "f")
    -- Right vertical shadow (1 col)
    for py = y + 1, y + sh do
      if py >= 1 and py <= self.h then
        local px = x + sw
        if px >= 1 and px <= self.w then
          if not self.clip or (px >= self.clip.x1 and px <= self.clip.x2 and py >= self.clip.y1 and py <= self.clip.y2) then
            self.chars[py][px] = " "
            self.fgs[py][px] = shHex
            self.bgs[py][px] = shHex
          end
        end
      end
    end
    -- Bottom horizontal shadow (1 row)
    local by = y + sh
    if by >= 1 and by <= self.h then
      for px = x + 1, x + sw do
        if px >= 1 and px <= self.w then
          if not self.clip or (px >= self.clip.x1 and px <= self.clip.x2 and by >= self.clip.y1 and by <= self.clip.y2) then
            self.chars[by][px] = " "
            self.fgs[by][px] = shHex
            self.bgs[by][px] = shHex
          end
        end
      end
    end
  end

  function self.blitVTerm(dstX, dstY, vterm, clipW, clipH)
    if not vterm or not vterm.chars then return end
    local maxW = math.min(vterm.w, clipW or vterm.w)
    local maxH = math.min(vterm.h, clipH or vterm.h)
    for vy = 1, maxH do
      local sy = dstY + vy - 1
      if sy >= 1 and sy <= self.h then
        local srcC, srcF, srcB = vterm.chars[vy], vterm.fgs[vy], vterm.bgs[vy]
        local rc, rf, rb = self.chars[sy], self.fgs[sy], self.bgs[sy]
        for vx = 1, maxW do
          local sx = dstX + vx - 1
          if sx >= 1 and sx <= self.w then
            if not self.clip or (sx >= self.clip.x1 and sx <= self.clip.x2 and sy >= self.clip.y1 and sy <= self.clip.y2) then
              rc[sx] = srcC[vx]
              rf[sx] = srcF[vx]
              rb[sx] = srcB[vx]
            end
          end
        end
      end
    end
  end

  function self.drawWallpaper(roles, tick, style)
    local st = style or "grid"
    self.clear(roles.bg, roles.textMuted)
    if st == "clean" then
      return
    end
    local w, h = self.w, self.h
    if st == "horizon" then
      local horizonY = math.floor(h * 0.62)
      -- Subtle layered horizon bands
      self.fillRect(1, horizonY, w, h - horizonY + 1, roles.wallpaperAccent, roles.wallpaperDot, " ")
      for x = 1, w do
        local wave = math.floor(math.sin((x + (tick or 0) * 0.4) * 0.14) * 1.1)
        local wy = horizonY + wave
        if wy >= 3 and wy <= h - 3 then
          self.setCell(x, wy, "\140", roles.wallpaperDot, roles.bg)
        end
      end
      -- Subtle corner dots in sky
      for y = 4, horizonY - 2, 4 do
        for x = 4, w - 3, 8 do
          self.setCell(x, y, ".", roles.wallpaperDot, roles.bg)
        end
      end
    else
      -- "grid": signature FloatOS dotted floating canvas
      local horizonY = math.floor(h * 0.72)
      self.fillRect(1, horizonY, w, h - horizonY + 1, roles.wallpaperAccent, roles.wallpaperDot, " ")
      self.fillRect(1, horizonY, w, 1, roles.wallpaperAccent, roles.wallpaperDot, "\140")
      for y = 4, h - 4, 3 do
        local bgCol = (y >= horizonY) and roles.wallpaperAccent or roles.bg
        for x = 3, w - 2, 6 do
          self.setCell(x, y, ".", roles.wallpaperDot, bgCol)
        end
      end
      -- Subtle floating geometric accent top-right
      if w >= 36 and h >= 14 then
        local cx = math.floor(w * 0.78)
        local cy = math.floor(h * 0.36)
        self.setCell(cx, cy, "\4", roles.wallpaperDot, roles.bg)
        self.setCell(cx - 4, cy + 2, "\7", roles.wallpaperDot, roles.bg)
        self.setCell(cx + 5, cy - 2, "\7", roles.wallpaperDot, roles.bg)
      end
    end
  end

  function self.flush(force)
    local disp = self.display
    if disp.setCursorBlink then disp.setCursorBlink(false) end
    for y = 1, self.h do
      local txt = table.concat(self.chars[y])
      local fg = table.concat(self.fgs[y])
      local bg = table.concat(self.bgs[y])
      if force or self.prevText[y] ~= txt or self.prevFg[y] ~= fg or self.prevBg[y] ~= bg then
        disp.setCursorPos(1, y)
        disp.blit(txt, fg, bg)
        self.prevText[y] = txt
        self.prevFg[y] = fg
        self.prevBg[y] = bg
      end
    end
  end

  return self
end

return compositor

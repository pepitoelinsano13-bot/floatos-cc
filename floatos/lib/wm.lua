-- FloatOS Window Manager + Virtual Terminal (vterm)
-- Provides floating windows, Float Move mode, z-order, crash isolation, and term.redirect buffers

local compositor = require("floatos.lib.compositor")
local ui = require("floatos.lib.ui")

local wm = {}

local toHex = compositor.toHex

local HEX_TO_COLOR = {
  ["0"] = colors.white,
  ["1"] = colors.orange,
  ["2"] = colors.magenta,
  ["3"] = colors.lightBlue,
  ["4"] = colors.yellow,
  ["5"] = colors.lime,
  ["6"] = colors.pink,
  ["7"] = colors.gray,
  ["8"] = colors.lightGray,
  ["9"] = colors.cyan,
  ["a"] = colors.purple,
  ["b"] = colors.blue,
  ["c"] = colors.brown,
  ["d"] = colors.green,
  ["e"] = colors.red,
  ["f"] = colors.black,
}

function wm.createVTerm(w, h, isColor, paletteSource)
  w = math.max(10, math.floor(w))
  h = math.max(4, math.floor(h))
  local vt = {
    w = w,
    h = h,
    cx = 1,
    cy = 1,
    blink = false,
    fg = colors.white,
    bg = colors.black,
    color = (isColor ~= false),
    palette = {},
    chars = {},
    fgs = {},
    bgs = {},
  }

  local function initRows()
    local bh = toHex(vt.bg, "f")
    local fh = toHex(vt.fg, "0")
    vt.chars, vt.fgs, vt.bgs = {}, {}, {}
    for y = 1, vt.h do
      local rc, rf, rb = {}, {}, {}
      for x = 1, vt.w do
        rc[x] = " "
        rf[x] = fh
        rb[x] = bh
      end
      vt.chars[y] = rc
      vt.fgs[y] = rf
      vt.bgs[y] = rb
    end
  end

  initRows()

  function vt.resize(nw, nh)
    nw = math.max(10, math.floor(nw))
    nh = math.max(4, math.floor(nh))
    if nw == vt.w and nh == vt.h then return end
    local oldC, oldF, oldB = vt.chars, vt.fgs, vt.bgs
    local oldW, oldH = vt.w, vt.h
    vt.w, vt.h = nw, nh
    initRows()
    for y = 1, math.min(oldH, nh) do
      for x = 1, math.min(oldW, nw) do
        vt.chars[y][x] = oldC[y][x]
        vt.fgs[y][x] = oldF[y][x]
        vt.bgs[y][x] = oldB[y][x]
      end
    end
    vt.cx = math.max(1, math.min(vt.w, vt.cx))
    vt.cy = math.max(1, math.min(vt.h, vt.cy))
  end

  function vt.scroll(n)
    n = math.floor(tonumber(n) or 0)
    if n == 0 then return end
    local bh = toHex(vt.bg, "f")
    local fh = toHex(vt.fg, "0")
    if n > 0 then
      for y = 1, vt.h do
        local src = y + n
        if src <= vt.h then
          vt.chars[y] = vt.chars[src]
          vt.fgs[y] = vt.fgs[src]
          vt.bgs[y] = vt.bgs[src]
        else
          local rc, rf, rb = {}, {}, {}
          for x = 1, vt.w do rc[x] = " "; rf[x] = fh; rb[x] = bh end
          vt.chars[y] = rc; vt.fgs[y] = rf; vt.bgs[y] = rb
        end
      end
    else
      for y = vt.h, 1, -1 do
        local src = y + n
        if src >= 1 then
          vt.chars[y] = vt.chars[src]
          vt.fgs[y] = vt.fgs[src]
          vt.bgs[y] = vt.bgs[src]
        else
          local rc, rf, rb = {}, {}, {}
          for x = 1, vt.w do rc[x] = " "; rf[x] = fh; rb[x] = bh end
          vt.chars[y] = rc; vt.fgs[y] = rf; vt.bgs[y] = rb
        end
      end
    end
  end

  function vt.write(text)
    local s = tostring(text or "")
    if vt.cy < 1 or vt.cy > vt.h then
      vt.cx = vt.cx + #s
      return
    end
    local fh = toHex(vt.fg, "0")
    local bh = toHex(vt.bg, "f")
    local rc, rf, rb = vt.chars[vt.cy], vt.fgs[vt.cy], vt.bgs[vt.cy]
    for i = 1, #s do
      local x = vt.cx + i - 1
      if x >= 1 and x <= vt.w then
        local c = string.sub(s, i, i)
        if c == "\n" or c == "\r" or c == "\t" then c = " " end
        rc[x] = c
        rf[x] = fh
        rb[x] = bh
      end
    end
    vt.cx = vt.cx + #s
  end

  function vt.blit(text, fgStr, bgStr)
    text = tostring(text or "")
    fgStr = tostring(fgStr or "")
    bgStr = tostring(bgStr or "")
    if #text ~= #fgStr or #text ~= #bgStr then
      error("Arguments must be the same length", 2)
    end
    if vt.cy < 1 or vt.cy > vt.h then
      vt.cx = vt.cx + #text
      return
    end
    local rc, rf, rb = vt.chars[vt.cy], vt.fgs[vt.cy], vt.bgs[vt.cy]
    for i = 1, #text do
      local x = vt.cx + i - 1
      if x >= 1 and x <= vt.w then
        local c = string.sub(text, i, i)
        if c == "\n" or c == "\r" or c == "\t" then c = " " end
        rc[x] = c
        rf[x] = toHex(string.sub(fgStr, i, i), "0")
        rb[x] = toHex(string.sub(bgStr, i, i), "f")
      end
    end
    vt.cx = vt.cx + #text
  end

  function vt.clear()
    initRows()
  end

  function vt.clearLine()
    if vt.cy < 1 or vt.cy > vt.h then return end
    local bh = toHex(vt.bg, "f")
    local fh = toHex(vt.fg, "0")
    local rc, rf, rb = vt.chars[vt.cy], vt.fgs[vt.cy], vt.bgs[vt.cy]
    for x = 1, vt.w do
      rc[x] = " "
      rf[x] = fh
      rb[x] = bh
    end
  end

  function vt.getCursorPos() return vt.cx, vt.cy end
  function vt.setCursorPos(x, y)
    vt.cx = math.floor(tonumber(x) or 1)
    vt.cy = math.floor(tonumber(y) or 1)
  end
  function vt.setCursorBlink(b) vt.blink = (b == true) end
  function vt.getCursorBlink() return vt.blink end
  function vt.isColor() return vt.color end
  vt.isColour = vt.isColor
  function vt.getSize() return vt.w, vt.h end

  function vt.setTextColor(col)
    if type(col) == "number" then vt.fg = col end
  end
  vt.setTextColour = vt.setTextColor
  function vt.getTextColor() return vt.fg end
  vt.getTextColour = vt.getTextColor

  function vt.setBackgroundColor(col)
    if type(col) == "number" then vt.bg = col end
  end
  vt.setBackgroundColour = vt.setBackgroundColor
  function vt.getBackgroundColor() return vt.bg end
  vt.getBackgroundColour = vt.getBackgroundColor

  function vt.setPaletteColor(col, r, g, b)
    if r and g and b then
      vt.palette[col] = { r, g, b }
    elseif type(r) == "number" then
      local cr = math.floor(r / 65536) % 256
      local cg = math.floor(r / 256) % 256
      local cb = r % 256
      vt.palette[col] = { cr / 255, cg / 255, cb / 255 }
    end
  end
  vt.setPaletteColour = vt.setPaletteColor

  function vt.getPaletteColor(col)
    if vt.palette[col] then
      return vt.palette[col][1], vt.palette[col][2], vt.palette[col][3]
    end
    if paletteSource and paletteSource.getPaletteColor then
      local ok, r, g, b = pcall(paletteSource.getPaletteColor, col)
      if ok and r then return r, g, b end
    end
    return 1, 1, 1
  end
  vt.getPaletteColour = vt.getPaletteColor

  return vt
end

function wm.new(sys)
  local self = {
    sys = sys,
    windows = {},     -- ordered bottom-to-top (last element = topmost/focused)
    nextId = 1,
    movingWinId = nil,
    chromeHM = ui.newHitMap(),
    topReserve = 2,   -- rows 1..2 reserved for floating top bar
    bottomReserve = 3 -- bottom 3 rows reserved for floating dock
  }

  local function deskBounds()
    local sw = self.sys.comp.w
    local sh = self.sys.comp.h
    local top = self.topReserve + 1
    local bottom = math.max(top + 5, sh - self.bottomReserve)
    return 1, top, sw, bottom - top + 1
  end

  function self.desktopBounds()
    return deskBounds()
  end

  function self.focused()
    for i = #self.windows, 1, -1 do
      if not self.windows[i].minimized then
        return self.windows[i]
      end
    end
    return nil
  end

  function self.findById(id)
    for _, w in ipairs(self.windows) do
      if w.id == id then return w end
    end
    return nil
  end

  function self.findByApp(appId)
    for i = #self.windows, 1, -1 do
      if self.windows[i].appId == appId then
        return self.windows[i]
      end
    end
    return nil
  end

  function self.focus(win)
    if not win then return end
    win.minimized = false
    for i, w in ipairs(self.windows) do
      if w.id == win.id then
        table.remove(self.windows, i)
        self.windows[#self.windows + 1] = win
        break
      end
    end
  end

  local function clampWindow(win)
    local dx, dy, dw, dh = deskBounds()
    if win.maximized then
      win.x = dx
      win.y = dy
      win.w = dw
      win.h = dh
    else
      win.w = math.max(math.min(win.minW or 20, dw), math.min(win.w, dw))
      win.h = math.max(math.min(win.minH or 8, dh), math.min(win.h, dh))
      win.x = math.max(dx, math.min(dx + dw - win.w, win.x))
      win.y = math.max(dy, math.min(dy + dh - win.h, win.y))
    end
    win.cx = win.x + 1
    win.cy = win.y + 1
    win.cw = math.max(1, win.w - 2)
    win.ch = math.max(1, win.h - 2)
  end

  function self.open(appDef, args)
    args = args or {}
    -- Single-instance check for singleton apps
    if appDef.singleton then
      local existing = self.findByApp(appDef.id)
      if existing then
        self.focus(existing)
        if existing.app and existing.app.onOpenArgs then
          pcall(existing.app.onOpenArgs, existing, args, self.sys)
        end
        return existing
      end
    end

    local dx, dy, dw, dh = deskBounds()
    local prefW = math.min(appDef.defaultW or math.floor(dw * 0.78), dw)
    local prefH = math.min(appDef.defaultH or math.floor(dh * 0.84), dh)
    if dw <= 42 then
      prefW = dw
      prefH = dh
    end
    local cascade = (#self.windows % 5) * 2
    local wx = dx + math.floor((dw - prefW) / 2) + (cascade - 2)
    local wy = dy + math.floor((dh - prefH) / 2) + (cascade % 3)

    local appMod = appDef.load and appDef.load() or require(appDef.module)
    local win = {
      id = self.nextId,
      appId = appDef.id,
      title = appDef.title,
      shortTitle = appDef.shortTitle or appDef.title,
      icon = appDef.icon or "\7",
      accentColor = appDef.accent,
      app = appMod,
      appDef = appDef,
      x = wx,
      y = wy,
      w = prefW,
      h = prefH,
      minW = appDef.minW or 20,
      minH = appDef.minH or 8,
      minimized = false,
      maximized = (dw <= 42 or appDef.startMaximized == true),
      prevRect = nil,
      state = {},
      hm = ui.newHitMap(),
      errorMsg = nil,
    }
    self.nextId = self.nextId + 1
    clampWindow(win)
    self.windows[#self.windows + 1] = win

    if appMod and appMod.init then
      local ok, err = pcall(appMod.init, win, self.sys, args)
      if not ok then
        win.errorMsg = tostring(err)
      end
    end
    return win
  end

  function self.close(winId)
    if self.movingWinId == winId then self.movingWinId = nil end
    for i, w in ipairs(self.windows) do
      if w.id == winId then
        if w.app and w.app.onClose then
          pcall(w.app.onClose, w, self.sys)
        end
        table.remove(self.windows, i)
        if self.sys.osk and self.sys.osk.targetWinId == winId then
          self.sys.osk.close()
        end
        return true
      end
    end
    return false
  end

  function self.toggleMaximize(win)
    if not win then return end
    if win.maximized then
      win.maximized = false
      if win.prevRect then
        win.x, win.y, win.w, win.h = win.prevRect.x, win.prevRect.y, win.prevRect.w, win.prevRect.h
      end
    else
      win.prevRect = { x = win.x, y = win.y, w = win.w, h = win.h }
      win.maximized = true
    end
    clampWindow(win)
    if win.app and win.app.onResize then
      pcall(win.app.onResize, win, win.cw, win.ch, self.sys)
    end
  end

  function self.minimize(win)
    if not win then return end
    win.minimized = true
    if self.movingWinId == win.id then self.movingWinId = nil end
    if self.sys.osk and self.sys.osk.targetWinId == win.id then
      self.sys.osk.close()
    end
  end

  function self.reload(win)
    if not win then return end
    win.errorMsg = nil
    win.state = {}
    if win.app and win.app.init then
      local ok, err = pcall(win.app.init, win, self.sys, {})
      if not ok then
        win.errorMsg = tostring(err)
      end
    end
  end

  function self.onScreenResize()
    for _, w in ipairs(self.windows) do
      clampWindow(w)
      if w.app and w.app.onResize then
        pcall(w.app.onResize, w, w.cw, w.ch, self.sys)
      end
    end
  end

  function self.dispatchGlobalEvent(ev)
    for _, w in ipairs(self.windows) do
      if not w.errorMsg and w.app and w.app.onBackgroundEvent then
        local ok, err = pcall(w.app.onBackgroundEvent, w, ev, self.sys)
        if not ok then
          w.errorMsg = tostring(err)
        end
      end
    end
  end

  function self.dispatchFocusedEvent(ev)
    local w = self.focused()
    if not w or w.errorMsg then return false end
    if w.app and w.app.onEvent then
      local ok, err = pcall(w.app.onEvent, w, ev, self.sys)
      if not ok then
        w.errorMsg = tostring(err)
      end
      return true
    end
    return false
  end

  function self.handlePointer(kind, px, py, param)
    -- If in Float Move Mode, next tap repositions the moving window
    if kind == "touch" and self.movingWinId then
      local mw = self.findById(self.movingWinId)
      self.movingWinId = nil
      if mw then
        mw.maximized = false
        mw.x = px - math.floor(mw.w / 2)
        mw.y = py
        clampWindow(mw)
        self.focus(mw)
        return true
      end
    end

    -- Hit-test top-to-bottom windows
    for i = #self.windows, 1, -1 do
      local w = self.windows[i]
      if not w.minimized then
        if px >= w.x and px <= w.x + w.w - 1 and py >= w.y and py <= w.y + w.h - 1 then
          self.focus(w)

          -- Error overlay buttons
          if w.errorMsg then
            local hit = w.hm.hit(px, py)
            if hit then
              if hit.id == "err_reload" then self.reload(w); return true end
              if hit.id == "err_close" then self.close(w.id); return true end
            end
          end

          -- Title bar interactions
          if py == w.y then
            -- Right-side traffic light pills
            local rx = w.x + w.w - 1
            if px == rx - 1 or px == rx then
              self.close(w.id)
              return true
            elseif px == rx - 3 or px == rx - 2 then
              self.toggleMaximize(w)
              return true
            elseif px == rx - 5 or px == rx - 4 then
              self.minimize(w)
              return true
            elseif px >= rx - 8 and px <= rx - 6 then
              if self.movingWinId == w.id then
                self.movingWinId = nil
              else
                self.movingWinId = w.id
              end
              return true
            else
              -- Tapping title bar toggles Float Move mode
              if kind == "touch" and not w.maximized then
                self.movingWinId = w.id
              end
              return true
            end
          end

          -- Content area
          if px >= w.cx and px <= w.cx + w.cw - 1 and py >= w.cy and py <= w.cy + w.ch - 1 then
            if w.errorMsg then return true end
            local localX = px - w.cx + 1
            local localY = py - w.cy + 1
            local hit = w.hm.hit(px, py)
            local ev = {
              type = kind, -- "touch", "click", "scroll"
              x = localX,
              y = localY,
              screenX = px,
              screenY = py,
              param = param,
              hit = hit,
            }
            if w.app and w.app.onEvent then
              local ok, err = pcall(w.app.onEvent, w, ev, self.sys)
              if not ok then
                w.errorMsg = tostring(err)
              end
            end
            return true
          end
          return true
        end
      end
    end
    return false
  end

  function self.drawAll(comp, roles)
    local topWin = self.focused()
    for _, w in ipairs(self.windows) do
      if not w.minimized then
        local isFocused = (topWin and topWin.id == w.id)
        local isMoving = (self.movingWinId == w.id)
        local borderCol = isMoving and roles.warning or (isFocused and roles.borderActive or roles.border)

        -- Subtle FloatOS drop shadow
        comp.drawShadow(w.x, w.y, w.w, w.h, roles.shadow)

        -- Window frame & body
        comp.fillRect(w.x, w.y, w.w, w.h, roles.surface, roles.text, " ")
        comp.drawBox(w.x, w.y, w.w, w.h, roles.surface, borderCol)

        -- Titlebar strip
        local tbBg = isMoving and roles.warning or (isFocused and roles.barBg or roles.surfaceAlt)
        local tbFg = isMoving and colors.black or (isFocused and roles.text or roles.textMuted)
        comp.fillRect(w.x, w.y, w.w, 1, tbBg, tbFg, " ")
        local titlePrefix = isMoving and "[MOVE TAP DEST] " or (w.icon .. " ")
        local maxTitleW = math.max(4, w.w - 11)
        comp.drawText(w.x + 1, w.y, ui.truncate(titlePrefix .. w.title, maxTitleW), isMoving and colors.black or (isFocused and roles.accent or roles.textMuted), tbBg, maxTitleW)

        -- Traffic-light controls (touch friendly 2-col hit areas)
        local rx = w.x + w.w - 1
        if w.w >= 16 then
          comp.drawText(rx - 8, w.y, "M", isMoving and colors.black or roles.textMuted, tbBg, 1)
          comp.drawText(rx - 5, w.y, "\7", roles.warning, tbBg, 1)
          comp.drawText(rx - 3, w.y, "\7", roles.success, tbBg, 1)
          comp.drawText(rx - 1, w.y, "\7", roles.danger, tbBg, 1)
        end

        -- Content render clipped strictly to window interior
        w.hm.clear()
        comp.setClip(w.cx, w.cy, w.cw, w.ch)
        if w.errorMsg then
          comp.fillRect(w.cx, w.cy, w.cw, w.ch, roles.surface, roles.text, " ")
          comp.drawText(w.cx + 1, w.cy + 1, "App Error:", roles.danger, roles.surface, w.cw - 2)
          local lines = ui.wrapText(w.errorMsg, math.max(8, w.cw - 2))
          for li = 1, math.min(#lines, math.max(1, w.ch - 5)) do
            comp.drawText(w.cx + 1, w.cy + 2 + li, lines[li], roles.text, roles.surface, w.cw - 2)
          end
          local btnY = math.min(w.cy + w.ch - 2, w.cy + 4 + #lines)
          ui.drawButton(comp, w.hm, "err_reload", w.cx + 1, btnY, 10, "Reload", roles.selFg, roles.accent)
          ui.drawButton(comp, w.hm, "err_close", w.cx + 12, btnY, 9, "Close", colors.white, roles.danger)
        elseif w.app and w.app.draw then
          local ok, err = pcall(w.app.draw, w, comp, roles, self.sys)
          if not ok then
            w.errorMsg = tostring(err)
          end
        end
        comp.clearClip()
      end
    end
  end

  return self
end

return wm

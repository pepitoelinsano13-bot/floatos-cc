-- FloatOS UI helpers: hit-testing, wrapping, buttons, inputs, bars

local ui = {}

function ui.newHitMap()
  local hm = { items = {} }

  function hm.clear()
    hm.items = {}
  end

  function hm.add(id, x, y, w, h, data)
    hm.items[#hm.items + 1] = {
      id = id,
      x = x,
      y = y,
      w = w,
      h = h,
      data = data,
    }
  end

  function hm.hit(px, py)
    -- Iterate in reverse so later-drawn overlays win
    for i = #hm.items, 1, -1 do
      local it = hm.items[i]
      if px >= it.x and px <= it.x + it.w - 1 and py >= it.y and py <= it.y + it.h - 1 then
        return it
      end
    end
    return nil
  end

  return hm
end

function ui.truncate(s, maxW)
  s = tostring(s or "")
  if maxW <= 0 then return "" end
  if #s <= maxW then return s end
  if maxW <= 2 then return string.sub(s, 1, maxW) end
  return string.sub(s, 1, maxW - 2) .. ".."
end

function ui.wrapText(str, maxW)
  local out = {}
  maxW = math.max(4, math.floor(maxW or 20))
  str = tostring(str or "")
  if #str == 0 then
    out[1] = ""
    return out
  end
  for line in string.gmatch(str .. "\n", "([^\n]*)\n") do
    if #line == 0 then
      out[#out + 1] = ""
    else
      local pos = 1
      while pos <= #line do
        local chunkEnd = pos + maxW - 1
        if chunkEnd >= #line then
          out[#out + 1] = string.sub(line, pos)
          break
        end
        local cut = chunkEnd
        while cut > pos and string.sub(line, cut, cut) ~= " " do
          cut = cut - 1
        end
        if cut == pos then
          out[#out + 1] = string.sub(line, pos, chunkEnd)
          pos = chunkEnd + 1
        else
          out[#out + 1] = string.sub(line, pos, cut - 1)
          pos = cut + 1
          while pos <= #line and string.sub(line, pos, pos) == " " do
            pos = pos + 1
          end
        end
      end
    end
  end
  if #out == 0 then out[1] = "" end
  return out
end

function ui.drawButton(comp, hm, id, x, y, w, label, fg, bg, data)
  if w < 1 then return end
  comp.fillRect(x, y, w, 1, bg, fg, " ")
  local lbl = ui.truncate(label, w)
  comp.drawTextCenter(x, y, w, lbl, fg, bg)
  if hm and id then
    hm.add(id, x, y, w, 1, data)
  end
end

function ui.drawInput(comp, hm, id, x, y, w, value, placeholder, focused, roles)
  local bg = focused and roles.surfaceAlt or roles.inputBg
  local fg = (#value > 0) and roles.inputFg or roles.textMuted
  comp.fillRect(x, y, w, 1, bg, fg, " ")
  local display = (#value > 0) and value or (placeholder or "")
  if focused and #value > 0 then
    display = value .. "_"
  elseif focused and #value == 0 then
    display = "_"
  end
  local avail = math.max(1, w - 1)
  if #display > avail then
    display = string.sub(display, #display - avail + 1)
  end
  comp.drawText(x + 1, y, display, fg, bg, avail)
  if hm and id then
    hm.add(id, x, y, w, 1, { input = true })
  end
end

function ui.drawProgressBar(comp, x, y, w, pct, fillCol, trackCol)
  if w < 1 then return end
  pct = math.max(0, math.min(1, pct or 0))
  local filled = math.floor(w * pct + 0.5)
  comp.fillRect(x, y, w, 1, trackCol, trackCol, " ")
  if filled > 0 then
    comp.fillRect(x, y, filled, 1, fillCol, fillCol, " ")
  end
end

function ui.formatClock(fmt)
  local t = os.time and os.time() or 0
  if textutils and textutils.formatTime then
    local ok, s = pcall(textutils.formatTime, t, fmt ~= "12h")
    if ok and s then return s end
  end
  local h = math.floor(t) % 24
  local m = math.floor((t - math.floor(t)) * 60) % 60
  return string.format("%02d:%02d", h, m)
end

function ui.formatBytes(n)
  n = tonumber(n) or 0
  if n >= 1024 * 1024 then
    return string.format("%.1fM", n / (1024 * 1024))
  elseif n >= 1024 then
    return string.format("%.1fK", n / 1024)
  end
  return string.format("%dB", math.floor(n))
end

return ui

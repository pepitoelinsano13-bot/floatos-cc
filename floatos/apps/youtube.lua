-- FloatTube: YouTube Video (2x3 Teletext mosaic) + Speaker Audio (DFPWM1a) Player
-- Also plays direct .dfpwm audio URLs standalone without a bridge server

local ui = require("floatos.lib.ui")

local youtube = {}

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

-- Pure 7-bit ASCII decoder map: chr(64+mask) -> string.char(128+mask)
local TELETEXT_DECODE = {}
for m = 0, 31 do
  TELETEXT_DECODE[string.char(64 + m)] = string.char(128 + m)
end

local function nowSec()
  if os.epoch then return os.epoch("utc") / 1000 end
  return os.clock and os.clock() or 0
end

local function urlEncode(str)
  str = tostring(str or "")
  str = string.gsub(str, "([^%w %-%_%.%~])", function(c)
    return string.format("%%%02X", string.byte(c))
  end)
  str = string.gsub(str, " ", "+")
  return str
end

local function findSpeakers()
  local list = {}
  if not peripheral or not peripheral.getNames then return list end
  for _, side in ipairs(peripheral.getNames()) do
    if peripheral.getType(side) == "speaker" then
      local spk = peripheral.wrap(side)
      if spk and spk.playAudio then
        list[#list + 1] = { side = side, dev = spk }
      end
    end
  end
  return list
end

local function loadDecoder()
  local ok, mod = pcall(require, "cc.audio.dfpwm")
  if ok and mod and mod.make_decoder then
    return mod.make_decoder()
  end
  return nil
end

local function serverBase(sys)
  local s = tostring(sys.config.get("tubeServer") or "http://127.0.0.1:8765")
  return string.gsub(s, "/+$", "")
end

local function parseJson(raw)
  if textutils and textutils.unserializeJSON then
    local ok, obj = pcall(textutils.unserializeJSON, raw or "")
    if ok and type(obj) == "table" then return obj end
  end
  return nil
end

local function asyncGet(url, isBinary)
  if not http or not http.request then return false end
  local ok = pcall(http.request, {
    url = url,
    binary = (isBinary == true),
    headers = { ["User-Agent"] = "FloatTube/1.3 (CC:Tweaked)" },
  })
  return ok
end

local function feedSpeaker(st)
  if not st.playing or st.paused or not st.decoder or #st.speakers == 0 then return end
  if #st.audioQueue == 0 then return end
  local chunk = st.audioQueue[1]
  if not chunk or #chunk == 0 then
    table.remove(st.audioQueue, 1)
    return
  end
  -- Feed up to 48000 samples (~6000 bytes) per call, split cleanly if speaker buffer is busy
  local piece = chunk
  if #chunk > 3000 then
    piece = string.sub(chunk, 1, 3000)
    st.audioQueue[1] = string.sub(chunk, 3001)
  else
    table.remove(st.audioQueue, 1)
  end
  local okD, pcm = pcall(st.decoder, piece)
  if not okD or not pcm then return end
  for _, sp in ipairs(st.speakers) do
    local okP, accepted = pcall(sp.dev.playAudio, pcm, st.volume)
    if okP and not accepted then
      -- Speaker buffer full; put piece back for next speaker_audio_empty event
      table.insert(st.audioQueue, 1, piece)
      return
    end
  end
end

local function stopPlayback(st)
  st.playing = false
  st.paused = false
  st.directMode = false
  st.jobId = nil
  st.jobStatus = nil
  st.pending = {}
  st.frameBuf = {}
  st.audioQueue = {}
  st.currentFrame = nil
  st.nextFrameFetch = 0
  st.nextAudioFetch = 0
  st.totalFrames = 0
  st.audioChunks = 0
  st.frameIdx = 0
  st.frameTimer = nil
  st.pollTimer = nil
  st.decoder = nil
  for _, sp in ipairs(st.speakers or {}) do
    if sp.dev and sp.dev.stop then pcall(sp.dev.stop) end
  end
end

local function requestNextMedia(st, sys)
  if not st.playing or not st.jobId then return end
  local base = serverBase(sys)
  -- Prefetch frames batch
  local bufLen = #st.frameBuf
  if bufLen < st.fps and not st.pending.frames and st.nextFrameFetch < st.totalFrames then
    local url = base .. "/api/frames/" .. st.jobId .. "/" .. tostring(st.nextFrameFetch) .. "?count=" .. tostring(st.fps)
    if asyncGet(url, false) then
      st.pending.frames = url
    end
  end
  -- Prefetch audio chunks (raw binary DFPWM)
  if #st.audioQueue < 2 and not st.pending.audio and st.nextAudioFetch < st.audioChunks then
    local url = base .. "/api/audio/" .. st.jobId .. "/" .. tostring(st.nextAudioFetch)
    if asyncGet(url, true) then
      st.pending.audio = url
    end
  end
end

local function startSearch(win, sys, query)
  local st = win.state
  query = string.gsub(tostring(query or ""), "^%s*(.-)%s*$", "%1")
  if #query == 0 then return end

  -- Direct .dfpwm audio URL (works without FloatTube bridge!)
  if string.match(string.lower(query), "^https?://.+%.dfpwm") then
    stopPlayback(st)
    st.speakers = findSpeakers()
    st.directMode = true
    st.title = string.match(query, "([^/?#]+)$") or "Audio Stream"
    st.status = "Downloading DFPWM audio..."
    st.pending.direct = query
    asyncGet(query, true)
    return
  end

  -- Direct YouTube URL -> prepare immediately
  if string.match(query, "^https?://[%w%.%-]*youtu") then
    stopPlayback(st)
    st.mode = "player"
    local vw = math.max(16, math.min(80, win.cw))
    local vh = math.max(8, math.min(34, win.ch - 4))
    local url = serverBase(sys) .. "/api/prepare?url=" .. urlEncode(query)
      .. "&w=" .. tostring(vw) .. "&h=" .. tostring(vh)
      .. "&fps=8&theme=" .. tostring(sys.config.get("theme") or "midnight")
    st.title = "Preparing video..."
    st.jobStatus = "downloading"
    st.progress = 5
    st.status = "Connecting to FloatTube bridge..."
    st.pending.prepare = url
    asyncGet(url, false)
    return
  end

  -- Search via FloatTube bridge
  st.mode = "search"
  st.results = {}
  st.status = "Searching YouTube..."
  local url = serverBase(sys) .. "/api/search?q=" .. urlEncode(query) .. "&limit=8"
  st.pending.search = url
  if not asyncGet(url, false) then
    st.status = "HTTP disabled or bridge unreachable"
  end
end

function youtube.init(win, sys, args)
  win.state = {
    mode = "search", -- "search", "player", "server"
    query = "",
    editing = nil, -- "query" or "server"
    serverInput = tostring(sys.config.get("tubeServer") or "http://127.0.0.1:8765"),
    results = {},
    speakers = findSpeakers(),
    volume = 1.0,
    status = "Search YouTube or paste a .dfpwm URL",
    title = "",
    jobId = nil,
    jobStatus = nil,
    progress = 0,
    fps = 8,
    totalFrames = 0,
    audioChunks = 0,
    playing = false,
    paused = false,
    directMode = false,
    fullscreen = false,
    frameBuf = {},
    audioQueue = {},
    currentFrame = nil,
    nextFrameFetch = 0,
    nextAudioFetch = 0,
    frameIdx = 0,
    playStartedAt = 0,
    pending = {},
    frameTimer = nil,
    pollTimer = nil,
    decoder = nil,
    eqTick = 0,
  }
  if args and args.url then
    win.state.query = args.url
    startSearch(win, sys, args.url)
  elseif args and args.query then
    win.state.query = args.query
    startSearch(win, sys, args.query)
  end
end

function youtube.onClose(win)
  stopPlayback(win.state)
end

local function handleHttpSuccess(win, url, handle, sys)
  local st = win.state
  local matched = nil
  for k, pUrl in pairs(st.pending) do
    if pUrl == url then matched = k; break end
  end
  if not matched then return end
  st.pending[matched] = nil

  local raw = ""
  if handle and handle.readAll then
    local ok, data = pcall(handle.readAll)
    if ok and data then raw = data end
  end
  if handle and handle.close then pcall(handle.close) end

  if matched == "search" then
    local obj = parseJson(raw)
    if obj and type(obj.results) == "table" then
      st.results = obj.results
      st.status = tostring(#st.results) .. " result(s). Tap to play."
    else
      st.status = "Invalid search response from bridge"
    end

  elseif matched == "prepare" or matched == "status" then
    local obj = parseJson(raw)
    if not obj then
      st.status = "Invalid bridge status"
      return
    end
    if obj.status == "error" then
      st.jobStatus = "error"
      st.status = "Error: " .. tostring(obj.error or "prepare failed")
      return
    end
    st.jobId = obj.jobId or st.jobId
    st.title = tostring(obj.title or st.title or "YouTube Video")
    st.progress = tonumber(obj.progress) or st.progress
    st.fps = tonumber(obj.fps) or 8
    st.totalFrames = tonumber(obj.totalFrames) or 0
    st.audioChunks = tonumber(obj.audioChunks) or 0
    st.jobStatus = obj.status

    if obj.status == "ready" then
      st.mode = "player"
      st.playing = true
      st.paused = false
      st.speakers = findSpeakers()
      st.decoder = loadDecoder()
      st.frameIdx = 0
      st.nextFrameFetch = 0
      st.nextAudioFetch = 0
      st.frameBuf = {}
      st.audioQueue = {}
      st.playStartedAt = nowSec()
      st.status = (#st.speakers > 0) and "Playing (A/V)" or "Playing (No speaker!)"
      requestNextMedia(st, sys)
      st.frameTimer = os.startTimer(1 / math.max(2, st.fps))
    else
      st.status = tostring(obj.status or "preparing") .. " " .. tostring(st.progress) .. "%"
      st.pollTimer = os.startTimer(1.0)
    end

  elseif matched == "frames" then
    local obj = parseJson(raw)
    if obj and type(obj.frames) == "table" then
      for _, f in ipairs(obj.frames) do
        st.frameBuf[#st.frameBuf + 1] = f
      end
      st.nextFrameFetch = st.nextFrameFetch + #obj.frames
    end

  elseif matched == "audio" then
    if #raw > 0 then
      st.audioQueue[#st.audioQueue + 1] = raw
      st.nextAudioFetch = st.nextAudioFetch + 1
      feedSpeaker(st)
    end

  elseif matched == "direct" then
    if #raw > 0 then
      st.directMode = true
      st.playing = true
      st.paused = false
      st.decoder = loadDecoder()
      st.audioQueue = { raw }
      st.status = (#st.speakers > 0) and "Playing .dfpwm audio" or "Attach a speaker for audio!"
      feedSpeaker(st)
      st.frameTimer = os.startTimer(0.25)
    end
  end
  if sys and sys.requestRedraw then sys.requestRedraw() end
end

local function handleHttpFailure(win, url, err, sys)
  local st = win.state
  local matched = nil
  for k, pUrl in pairs(st.pending) do
    if pUrl == url then matched = k; break end
  end
  if not matched then return end
  st.pending[matched] = nil
  if matched == "search" or matched == "prepare" or matched == "status" then
    st.jobStatus = "error"
    st.status = "Bridge offline (" .. serverBase(sys) .. "): run ./start_floattube.sh"
  elseif matched == "direct" then
    st.status = "Audio download failed: " .. tostring(err)
  end
  if sys and sys.requestRedraw then sys.requestRedraw() end
end

function youtube.onBackgroundEvent(win, ev, sys)
  local st = win.state
  if ev.type == "peripheral" or ev.type == "peripheral_detach" then
    st.speakers = findSpeakers()
  elseif ev.type == "http_success" then
    handleHttpSuccess(win, ev.url, ev.handle, sys)
  elseif ev.type == "http_failure" then
    handleHttpFailure(win, ev.url, ev.err, sys)
  elseif ev.type == "speaker_audio_empty" then
    feedSpeaker(st)
  elseif ev.type == "app_timer" then
    if st.pollTimer and ev.timerId == st.pollTimer then
      st.pollTimer = nil
      if st.jobId and st.jobStatus ~= "ready" and st.jobStatus ~= "error" then
        local url = serverBase(sys) .. "/api/status/" .. st.jobId
        st.pending.status = url
        asyncGet(url, false)
      end
    elseif st.frameTimer and ev.timerId == st.frameTimer then
      st.frameTimer = nil
      if st.playing and not st.paused then
        st.eqTick = st.eqTick + 1
        if st.directMode then
          if #st.audioQueue == 0 then
            st.playing = false
            st.status = "Finished"
          else
            feedSpeaker(st)
            st.frameTimer = os.startTimer(0.25)
          end
        else
          if #st.frameBuf > 0 then
            st.currentFrame = table.remove(st.frameBuf, 1)
            st.frameIdx = st.frameIdx + 1
          end
          requestNextMedia(st, sys)
          if st.frameIdx >= st.totalFrames and st.totalFrames > 0 and #st.frameBuf == 0 then
            st.playing = false
            st.status = "Video finished"
          else
            st.frameTimer = os.startTimer(1 / math.max(2, st.fps))
          end
        end
        if sys and sys.requestRedraw then sys.requestRedraw() end
      end
    end
  end
end

local function drawTeletextFrame(comp, frame, vx, vy, vw, vh)
  if not frame or type(frame.t) ~= "table" then return end
  local rows = math.min(vh, #frame.t)
  for r = 1, rows do
    local tr = frame.t[r] or ""
    local fr = frame.f[r] or ""
    local br = frame.b[r] or ""
    local cols = math.min(vw, #tr)
    for c = 1, cols do
      local enc = string.sub(tr, c, c)
      local ch = TELETEXT_DECODE[enc] or " "
      local fg = HEX_TO_COLOR[string.sub(fr, c, c)] or colors.white
      local bg = HEX_TO_COLOR[string.sub(br, c, c)] or colors.black
      comp.setCell(vx + c - 1, vy + r - 1, ch, fg, bg)
    end
  end
end

function youtube.draw(win, comp, roles, sys)
  local st = win.state
  local x, y, w, h = win.cx, win.cy, win.cw, win.ch

  -- Row 1: Search bar
  comp.fillRect(x, y, w, 1, roles.barBg, roles.text, " ")
  local srchW = math.max(6, w - 16)
  ui.drawInput(comp, win.hm, "yt_query", x + 1, y, srchW, st.query, "YouTube search / URL / .dfpwm", st.editing == "query", roles)
  ui.drawButton(comp, win.hm, "yt_go", x + srchW + 2, y, 5, "Play", colors.white, roles.danger)
  ui.drawButton(comp, win.hm, "yt_srv", x + srchW + 8, y, 4, "Srv", roles.text, roles.btnBg)
  ui.drawButton(comp, win.hm, "yt_list", x + srchW + 13, y, 3, "Lst", roles.text, roles.surfaceAlt)

  if st.mode == "server" then
    comp.fillRect(x, y + 1, w, h - 1, roles.surface, roles.text, " ")
    comp.drawText(x + 2, y + 2, "FloatTube Bridge Server URL:", roles.accent, roles.surface)
    ui.drawInput(comp, win.hm, "yt_srv_inp", x + 2, y + 4, math.max(12, w - 4), st.serverInput, "http://127.0.0.1:8765", st.editing == "server", roles)
    ui.drawButton(comp, win.hm, "yt_srv_save", x + 2, y + 6, 10, "Save", roles.selFg, roles.success)
    ui.drawButton(comp, win.hm, "yt_srv_cancel", x + 13, y + 6, 9, "Back", colors.white, roles.danger)
    comp.drawText(x + 2, y + 8, ui.truncate("Run ./start_floattube.sh on your PC", w - 4), roles.textMuted, roles.surface)
    comp.drawText(x + 2, y + 9, ui.truncate("Speakers detected: " .. tostring(#st.speakers), w - 4), roles.lime or colors.lime, roles.surface)
    return
  end

  local bodyY = y + 1
  local bodyH = math.max(1, h - 3)

  if st.mode == "search" then
    comp.fillRect(x, bodyY, w, bodyH, roles.surface, roles.text, " ")
    if #st.results == 0 then
      comp.drawText(x + 2, bodyY + 1, "\16 FloatTube YouTube + Speaker", roles.danger, roles.surface)
      comp.drawText(x + 2, bodyY + 3, ui.truncate("1. Start ./start_floattube.sh on PC", w - 4), roles.textMuted, roles.surface)
      comp.drawText(x + 2, bodyY + 4, ui.truncate("2. Search any video or paste URL", w - 4), roles.textMuted, roles.surface)
      comp.drawText(x + 2, bodyY + 5, ui.truncate("3. Direct .dfpwm URLs work standalone!", w - 4), roles.success, roles.surface)
    else
      local ry = bodyY
      for i, item in ipairs(st.results) do
        if ry + 1 >= bodyY + bodyH then break end
        local bg = (i % 2 == 0) and roles.surfaceAlt or roles.surface
        comp.fillRect(x, ry, w, 2, bg, roles.text, " ")
        comp.drawText(x + 1, ry, ui.truncate("\16 " .. item.title, w - 9), roles.accent, bg)
        comp.drawText(x + w - 7, ry, ui.truncate(item.duration or "", 6), roles.warning, bg)
        comp.drawText(x + 3, ry + 1, ui.truncate(item.channel or "", w - 4), roles.textMuted, bg)
        win.hm.add("yt_pick", x, ry, w, 2, item)
        ry = ry + 2
      end
    end
  else
    -- Player viewport
    comp.fillRect(x, bodyY, w, bodyH, colors.black, colors.white, " ")
    if st.directMode then
      comp.drawTextCenter(x, bodyY + 1, w, st.title, roles.accent, colors.black)
      -- Animated audio equalizer bars
      local eqW = math.min(w - 4, 24)
      local ex = x + math.floor((w - eqW) / 2)
      local maxH = math.max(2, bodyH - 4)
      for col = 1, eqW do
        local barH = 1 + math.floor((math.abs(math.sin((col + st.eqTick) * 0.7)) * (maxH - 1)))
        for bh = 0, barH - 1 do
          local colr = bh > maxH * 0.6 and colors.red or (bh > maxH * 0.3 and colors.yellow or colors.lime)
          comp.setCell(ex + col - 1, bodyY + bodyH - 2 - bh, "\143", colr, colors.black)
        end
      end
    elseif st.currentFrame then
      drawTeletextFrame(comp, st.currentFrame, x, bodyY, w, bodyH)
    else
      comp.drawTextCenter(x, bodyY + math.floor(bodyH / 2) - 1, w, ui.truncate(st.title, w - 2), roles.accent, colors.black)
      if st.jobStatus and st.jobStatus ~= "error" then
        local bw = math.max(10, math.min(30, w - 6))
        local bx = x + math.floor((w - bw) / 2)
        ui.drawProgressBar(comp, bx, bodyY + math.floor(bodyH / 2) + 1, bw, st.progress / 100, roles.danger, colors.gray)
      end
    end
  end

  -- Bottom transport controls + status
  local barY = y + h - 2
  comp.fillRect(x, barY, w, 2, roles.barBg, roles.text, " ")
  local bx = x + 1
  local ppLbl = (st.playing and not st.paused) and "Pause" or "Play"
  ui.drawButton(comp, win.hm, "yt_pp", bx, barY, 6, ppLbl, colors.black, st.playing and roles.warning or roles.success); bx = bx + 7
  ui.drawButton(comp, win.hm, "yt_stop", bx, barY, 5, "Stop", colors.white, roles.danger); bx = bx + 6
  ui.drawButton(comp, win.hm, "yt_vm", bx, barY, 3, "-", roles.text, roles.btnBg); bx = bx + 3
  comp.drawText(bx, barY, string.format("%d%%", math.floor(st.volume * 100)), roles.accent, roles.barBg, 4); bx = bx + 4
  ui.drawButton(comp, win.hm, "yt_vp", bx, barY, 3, "+", roles.text, roles.btnBg); bx = bx + 4
  local spkTxt = "Spk:" .. tostring(#st.speakers)
  if bx + #spkTxt <= x + w then
    comp.drawText(bx, barY, spkTxt, #st.speakers > 0 and roles.success or roles.danger, roles.barBg)
  end
  comp.drawText(x + 1, barY + 1, ui.truncate(st.status, w - 2), roles.textMuted, roles.barBg)
end

function youtube.onEvent(win, ev, sys)
  local st = win.state
  if ev.type == "char" then
    if not st.editing then
      if st.mode == "search" then
        st.editing = "query"
      else
        return
      end
    end
    if st.editing == "query" then st.query = st.query .. ev.char
    else st.serverInput = st.serverInput .. ev.char end
    return
  elseif ev.type == "paste" and st.editing then
    if st.editing == "query" then st.query = st.query .. tostring(ev.text or "")
    else st.serverInput = st.serverInput .. tostring(ev.text or "") end
    return
  elseif ev.type == "key" and st.editing then
    if ev.key == keys.backspace then
      if st.editing == "query" then st.query = string.sub(st.query, 1, math.max(0, #st.query - 1))
      else st.serverInput = string.sub(st.serverInput, 1, math.max(0, #st.serverInput - 1)) end
    elseif ev.key == keys.enter then
      if st.editing == "query" then
        st.editing = nil
        startSearch(win, sys, st.query)
      else
        sys.config.set("tubeServer", st.serverInput)
        st.editing = nil
        st.mode = "search"
      end
    elseif ev.key == keys.escape then
      st.editing = nil
    end
    return
  end

  if (ev.type == "touch" or ev.type == "click") and ev.hit then
    local id = ev.hit.id
    if id == "yt_query" then
      st.editing = "query"
      if ev.type == "touch" then
        sys.osk.open({
          label = "Search / URL",
          value = st.query,
          winId = win.id,
          onChar = function(ch) st.query = st.query .. ch; sys.requestRedraw() end,
          onKey = function(k)
            if k == keys.backspace then st.query = string.sub(st.query, 1, math.max(0, #st.query - 1))
            elseif k == keys.enter then st.editing = nil; startSearch(win, sys, st.query) end
            sys.requestRedraw()
          end,
        })
      end
    elseif id == "yt_go" then
      st.editing = nil
      startSearch(win, sys, st.query)
    elseif id == "yt_list" then
      st.mode = "search"
    elseif id == "yt_srv" then
      st.mode = "server"
      st.serverInput = tostring(sys.config.get("tubeServer") or "http://127.0.0.1:8765")
    elseif id == "yt_srv_inp" then
      st.editing = "server"
      if ev.type == "touch" then
        sys.osk.open({
          label = "Bridge URL",
          value = st.serverInput,
          winId = win.id,
          onChar = function(ch) st.serverInput = st.serverInput .. ch; sys.requestRedraw() end,
          onKey = function(k)
            if k == keys.backspace then st.serverInput = string.sub(st.serverInput, 1, math.max(0, #st.serverInput - 1)) end
            sys.requestRedraw()
          end,
        })
      end
    elseif id == "yt_srv_save" then
      sys.config.set("tubeServer", st.serverInput)
      st.mode = "search"
      st.editing = nil
      st.status = "Saved bridge: " .. st.serverInput
    elseif id == "yt_srv_cancel" then
      st.mode = "search"
      st.editing = nil
    elseif id == "yt_pick" and ev.hit.data and ev.hit.data.url then
      st.query = ev.hit.data.url
      startSearch(win, sys, ev.hit.data.url)
    elseif id == "yt_pp" then
      if st.playing then
        st.paused = not st.paused
        st.status = st.paused and "Paused" or "Playing"
        if not st.paused then
          feedSpeaker(st)
          st.frameTimer = os.startTimer(st.directMode and 0.25 or (1 / math.max(2, st.fps)))
        end
      end
    elseif id == "yt_stop" then
      stopPlayback(st)
      st.status = "Stopped"
    elseif id == "yt_vm" then
      st.volume = math.max(0, math.floor((st.volume - 0.25) * 100 + 0.5) / 100)
    elseif id == "yt_vp" then
      st.volume = math.min(3.0, math.floor((st.volume + 0.25) * 100 + 0.5) / 100)
    end
  end
end

return youtube

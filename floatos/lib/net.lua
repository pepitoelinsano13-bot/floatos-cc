-- FloatMesh v1.2.0 networking & FloatChat store
-- Zero-config dual-transport auto-connect: rednet + raw modem channel 44700

local ui = require("floatos.lib.ui")

local net = {}

net.PROTOCOL = "floatos_mesh_v1"
net.MESH_CHANNEL = 44700
net.HEARTBEAT_INTERVAL = 4
net.PEER_STALE_SEC = 15
net.RESCAN_INTERVAL = 3
net.MAX_HISTORY = 120
net.MAX_SYNC_MSGS = 10
net.MAX_FILE_BYTES = 65536
net.SEEN_TTL_SEC = 30

local HISTORY_PATH = "/floatos/data/chat_history.cfg"
local DOWNLOADS_DIR = "/floatos/downloads"

local function nowSec()
  if os.epoch then
    return os.epoch("utc") / 1000
  end
  return os.clock and os.clock() or 0
end

local function ensureDir(dir)
  if dir and dir ~= "" and not fs.exists(dir) then
    fs.makeDir(dir)
  end
end

local function sanitizeFilename(name)
  name = tostring(name or "file.txt")
  name = fs.getName(name)
  name = string.gsub(name, "[^%w%.%-%_]", "_")
  if #name == 0 then name = "received.txt" end
  return name
end

local pktSeq = 0
local function makeMsgId(myId)
  pktSeq = pktSeq + 1
  return tostring(myId) .. "-" .. tostring(math.floor(nowSec() * 1000)) .. "-" .. tostring(pktSeq) .. "-" .. tostring(math.random(100, 999))
end

local function hasMessageId(list, msgId)
  if not list or not msgId then return false end
  for i = #list, 1, -1 do
    if list[i].id == msgId then return true end
  end
  return false
end

function net.new(config, notify)
  local myId = os.getComputerID and os.getComputerID() or 0
  local self = {
    id = myId,
    PROTOCOL = net.PROTOCOL,
    MESH_CHANNEL = net.MESH_CHANNEL,
    config = config,
    notify = notify,
    modems = {},         -- { {side="left", isWireless=true, modemType="wireless"}, ... }
    peers = {},          -- [peerId] = { id, name, username, color, status, version, channels, lastSeen, online, distance, linkType }
    rooms = { "#general", "#ops" },
    messages = {},       -- [key] = { {id, room, fromId, fromUser, fromColor, text, ts, isDM, outgoing, ack} ... }
    unread = {},         -- [key] = count
    pendingOffers = {},  -- list of incoming file offers awaiting accept/decline
    outgoingOffers = {}, -- [offerId] = { offerId, toId, name, path, content, size }
    seenPkts = {},       -- [pktId] = timestamp for dual-transport dedup
    txCount = 0,
    rxCount = 0,
    lastHeartbeat = 0,
    lastRescan = 0,
    bootTicks = 0,
    syncedOnce = false,
    onChange = nil,
  }

  local function emitChange()
    if self.onChange then self.onChange() end
  end

  local function loadStore()
    if fs.exists(HISTORY_PATH) and not fs.isDir(HISTORY_PATH) then
      local f = fs.open(HISTORY_PATH, "r")
      if f then
        local raw = f.readAll()
        f.close()
        local ok, parsed = pcall(textutils.unserialize, raw or "")
        if ok and type(parsed) == "table" then
          if type(parsed.rooms) == "table" then
            self.rooms = parsed.rooms
          end
          if type(parsed.messages) == "table" then
            self.messages = parsed.messages
          end
        end
      end
    end
    local hasGeneral = false
    for _, r in ipairs(self.rooms) do
      if r == "#general" then hasGeneral = true end
    end
    if not hasGeneral then table.insert(self.rooms, 1, "#general") end
    if not self.messages["#general"] then
      self.messages["#general"] = {}
    end
  end

  function self.saveStore()
    ensureDir("/floatos/data")
    local payload = {
      rooms = self.rooms,
      messages = self.messages,
    }
    local ok, raw = pcall(textutils.serialize, payload)
    if ok and raw then
      local f = fs.open(HISTORY_PATH, "w")
      if f then
        f.write(raw)
        f.close()
      end
    end
  end

  function self.roomKeyForPeer(peerId)
    return "@" .. tostring(peerId)
  end

  function self.addRoom(roomName)
    roomName = tostring(roomName or ""):gsub("%s+", "")
    if #roomName == 0 then return nil end
    if string.sub(roomName, 1, 1) ~= "#" then
      roomName = "#" .. roomName
    end
    roomName = string.lower(string.sub(roomName, 1, 20))
    for _, r in ipairs(self.rooms) do
      if r == roomName then return roomName end
    end
    self.rooms[#self.rooms + 1] = roomName
    if not self.messages[roomName] then self.messages[roomName] = {} end
    self.saveStore()
    self.broadcastPresence("heartbeat")
    emitChange()
    return roomName
  end

  local function appendMessage(key, msg)
    if not self.messages[key] then self.messages[key] = {} end
    local list = self.messages[key]
    if msg.id and hasMessageId(list, msg.id) then return false end
    list[#list + 1] = msg
    while #list > net.MAX_HISTORY do
      table.remove(list, 1)
    end
    self.saveStore()
    return true
  end

  local function markSeen(pktId)
    if not pktId then return true end
    local now = nowSec()
    if self.seenPkts[pktId] then
      return false
    end
    self.seenPkts[pktId] = now
    return true
  end

  local function pruneSeen()
    local now = nowSec()
    for pid, ts in pairs(self.seenPkts) do
      if (now - ts) > net.SEEN_TTL_SEC then
        self.seenPkts[pid] = nil
      end
    end
  end

  function self.getMessages(key)
    if not self.messages[key] then self.messages[key] = {} end
    return self.messages[key]
  end

  function self.markRead(key)
    self.unread[key] = 0
  end

  function self.totalUnread()
    local total = 0
    for _, c in pairs(self.unread) do
      total = total + (c or 0)
    end
    return total
  end

  local function modemSignature(list)
    local parts = {}
    for _, m in ipairs(list) do
      parts[#parts + 1] = m.side .. ":" .. m.modemType
    end
    table.sort(parts)
    return table.concat(parts, ",")
  end

  function self.scanModems()
    local prevSig = modemSignature(self.modems)
    self.modems = {}
    if not peripheral or not peripheral.getNames then return self.modems, false end
    local names = peripheral.getNames()
    for _, side in ipairs(names) do
      if peripheral.getType(side) == "modem" then
        local m = peripheral.wrap(side)
        local isW = false
        if m and m.isWireless then
          local ok, res = pcall(m.isWireless)
          if ok then isW = (res == true) end
        end
        if rednet and rednet.open then
          pcall(rednet.open, side)
        end
        if m and m.open then
          pcall(m.open, net.MESH_CHANNEL)
        end
        self.modems[#self.modems + 1] = {
          side = side,
          isWireless = isW,
          modemType = isW and "wireless" or "wired",
        }
      end
    end
    if #self.modems > 0 and rednet and rednet.host then
      local host = tostring(self.config.get("hostname") or ("Float-" .. tostring(self.id)))
      pcall(rednet.host, net.PROTOCOL, host)
    end
    self.lastRescan = nowSec()
    local newSig = modemSignature(self.modems)
    return self.modems, (newSig ~= prevSig and #self.modems > 0)
  end

  function self.hasModem()
    return #self.modems > 0
  end

  function self.connectionState()
    if not self.hasModem() then return "offline" end
    if self.onlinePeerCount() > 0 then return "connected" end
    return "searching"
  end

  function self.autoConnectSummary()
    if not self.hasModem() then
      return "NO MODEM - attach wired/wireless/ender"
    end
    local primary = self.modems[1]
    local mlabel = primary.side .. "/" .. (primary.isWireless and "wifi" or "cable")
    local count = self.onlinePeerCount()
    if count > 0 then
      return "ONLINE: " .. tostring(count) .. (count == 1 and " peer" or " peers") .. " (" .. mlabel .. ")"
    end
    return "AUTO-CONNECTING... (" .. mlabel .. ")"
  end

  local function stampPacket(pkt, targetId)
    if type(pkt) ~= "table" then return pkt end
    if not pkt.pktId then
      pkt.pktId = makeMsgId(self.id)
    end
    pkt.fromId = pkt.fromId or self.id
    if targetId ~= nil then
      pkt.targetId = tonumber(targetId)
    end
    return pkt
  end

  local function transmitRaw(pkt)
    if not peripheral or not peripheral.wrap then return false end
    local sentAny = false
    local env = {
      protocol = net.PROTOCOL,
      senderId = self.id,
      targetId = pkt.targetId,
      pkt = pkt,
    }
    for _, m in ipairs(self.modems) do
      local wrap = peripheral.wrap(m.side)
      if wrap and wrap.transmit then
        local ok = pcall(wrap.transmit, net.MESH_CHANNEL, net.MESH_CHANNEL, env)
        if ok then sentAny = true end
      end
    end
    return sentAny
  end

  function self.broadcast(pkt)
    if not self.hasModem() then return false end
    stampPacket(pkt, nil)
    markSeen(pkt.pktId)
    local okR = false
    if rednet and rednet.broadcast then
      okR = pcall(rednet.broadcast, pkt, net.PROTOCOL)
    end
    local okM = transmitRaw(pkt)
    if okR or okM then self.txCount = self.txCount + 1 end
    return okR or okM
  end

  function self.sendTo(targetId, pkt)
    if not self.hasModem() then return false end
    local tid = tonumber(targetId)
    if not tid then return false end
    stampPacket(pkt, tid)
    markSeen(pkt.pktId)
    local okR = false
    if rednet and rednet.send then
      okR = pcall(rednet.send, tid, pkt, net.PROTOCOL)
    end
    local okM = transmitRaw(pkt)
    if okR or okM then self.txCount = self.txCount + 1 end
    return okR or okM
  end

  function self.broadcastPresence(kind)
    local pkt = {
      type = kind or "heartbeat",
      id = self.id,
      name = self.config.get("hostname"),
      username = self.config.get("username"),
      color = self.config.get("avatarColor"),
      status = self.config.get("status"),
      version = self.config.get("version"),
      channels = self.rooms,
      ts = nowSec(),
    }
    self.lastHeartbeat = nowSec()
    return self.broadcast(pkt)
  end

  function self.sendPresenceTo(targetId, kind)
    local pkt = {
      type = kind or "hello_ack",
      id = self.id,
      name = self.config.get("hostname"),
      username = self.config.get("username"),
      color = self.config.get("avatarColor"),
      status = self.config.get("status"),
      version = self.config.get("version"),
      channels = self.rooms,
      ts = nowSec(),
    }
    return self.sendTo(targetId, pkt)
  end

  function self.onlinePeerCount()
    local c = 0
    for _, p in pairs(self.peers) do
      if p.online then c = c + 1 end
    end
    return c
  end

  function self.sortedPeers()
    local list = {}
    for _, p in pairs(self.peers) do
      list[#list + 1] = p
    end
    table.sort(list, function(a, b)
      if a.online ~= b.online then return a.online end
      return (a.username or "") < (b.username or "")
    end)
    return list
  end

  function self.sendMessage(targetKey, text)
    text = tostring(text or "")
    if #text == 0 then return false end
    local isDM = string.sub(targetKey, 1, 1) == "@"
    local msgId = makeMsgId(self.id)
    local ts = ui.formatClock("24h")
    local pkt = {
      type = "chat_msg",
      msgId = msgId,
      room = isDM and "dm" or targetKey,
      fromId = self.id,
      fromUser = self.config.get("username"),
      fromColor = self.config.get("avatarColor"),
      text = text,
      ts = ts,
      isDM = isDM,
    }
    local localEntry = {
      id = msgId,
      room = targetKey,
      fromId = self.id,
      fromUser = pkt.fromUser,
      fromColor = pkt.fromColor,
      text = text,
      ts = ts,
      isDM = isDM,
      outgoing = true,
      ack = not isDM,
    }
    appendMessage(targetKey, localEntry)
    if isDM then
      local peerId = tonumber(string.sub(targetKey, 2))
      if peerId then
        self.sendTo(peerId, pkt)
      end
    else
      self.broadcast(pkt)
    end
    emitChange()
    return true
  end

  function self.sendBuzz(targetKey)
    local isDM = string.sub(targetKey, 1, 1) == "@"
    local pkt = {
      type = "buzz",
      fromId = self.id,
      fromUser = self.config.get("username"),
      room = isDM and "dm" or targetKey,
      text = "Ping!",
    }
    if isDM then
      local peerId = tonumber(string.sub(targetKey, 2))
      if peerId then self.sendTo(peerId, pkt) end
    else
      self.broadcast(pkt)
    end
    appendMessage(targetKey, {
      id = makeMsgId(self.id),
      room = targetKey,
      fromId = self.id,
      fromUser = "SYSTEM",
      fromColor = colors.yellow,
      text = "* You sent a buzz *",
      ts = ui.formatClock("24h"),
      isDM = isDM,
      outgoing = true,
      ack = true,
    })
    emitChange()
  end

  function self.offerFile(targetPeerId, filePath)
    if not filePath or not fs.exists(filePath) or fs.isDir(filePath) then
      return false, "File not found"
    end
    local f = fs.open(filePath, "r")
    if not f then return false, "Cannot read file" end
    local content = f.readAll() or ""
    f.close()
    if #content > net.MAX_FILE_BYTES then
      return false, "File too large (max 64KB)"
    end
    local offerId = makeMsgId(self.id)
    local name = sanitizeFilename(filePath)
    self.outgoingOffers[offerId] = {
      offerId = offerId,
      toId = tonumber(targetPeerId),
      name = name,
      path = filePath,
      content = content,
      size = #content,
    }
    self.sendTo(targetPeerId, {
      type = "file_offer",
      offerId = offerId,
      fromId = self.id,
      fromUser = self.config.get("username"),
      name = name,
      size = #content,
    })
    local roomKey = self.roomKeyForPeer(targetPeerId)
    appendMessage(roomKey, {
      id = offerId,
      room = roomKey,
      fromId = self.id,
      fromUser = "SYSTEM",
      fromColor = colors.cyan,
      text = "* Offering file: " .. name .. " (" .. ui.formatBytes(#content) .. ") *",
      ts = ui.formatClock("24h"),
      isDM = true,
      outgoing = true,
      ack = true,
    })
    emitChange()
    return true, name
  end

  function self.respondFileOffer(offerId, accept)
    local idx = nil
    local offer = nil
    for i, o in ipairs(self.pendingOffers) do
      if o.offerId == offerId then
        idx = i
        offer = o
        break
      end
    end
    if not offer then return false end
    table.remove(self.pendingOffers, idx)
    self.sendTo(offer.fromId, {
      type = "file_accept",
      offerId = offerId,
      fromId = self.id,
      accept = accept == true,
    })
    emitChange()
    return true
  end

  local function updatePeerMeta(senderId, pkt, now, meta)
    local existing = self.peers[senderId]
    local wasOffline = (not existing) or (not existing.online)
    local linkType = (meta and meta.linkType) or (existing and existing.linkType) or "rednet"
    local dist = (meta and meta.distance) or (existing and existing.distance)
    local username = tostring((pkt and (pkt.username or pkt.fromUser)) or (existing and existing.username) or ("User-" .. tostring(senderId)))
    local p = {
      id = senderId,
      name = tostring((pkt and pkt.name) or (existing and existing.name) or ("Float-" .. tostring(senderId))),
      username = username,
      color = (pkt and (pkt.color or pkt.fromColor)) or (existing and existing.color) or colors.cyan,
      status = (pkt and pkt.status) or (existing and existing.status) or "online",
      version = (pkt and pkt.version) or (existing and existing.version) or "1.2",
      channels = (pkt and pkt.channels) or (existing and existing.channels) or { "#general" },
      lastSeen = now,
      online = true,
      linkType = linkType,
      distance = dist,
    }
    self.peers[senderId] = p

    if wasOffline then
      appendMessage("#general", {
        id = "join-" .. tostring(senderId) .. "-" .. tostring(math.floor(now)),
        room = "#general",
        fromId = senderId,
        fromUser = "SYSTEM",
        fromColor = colors.lime,
        text = "* " .. username .. " (#" .. tostring(senderId) .. ") connected *",
        ts = ui.formatClock("24h"),
        isDM = false,
        outgoing = false,
        ack = true,
      })
      if self.notify then
        self.notify.push("Peer Connected", username .. " (#" .. tostring(senderId) .. ")", {
          kind = "info",
          appId = "chat",
          appArgs = { room = "#general" },
          duration = 4,
        })
      end
    end
    return wasOffline
  end

  local function sendRecentGeneralSync(targetId)
    local list = self.messages["#general"] or {}
    local slice = {}
    for i = #list, 1, -1 do
      local m = list[i]
      if m.fromUser ~= "SYSTEM" then
        table.insert(slice, 1, {
          id = m.id,
          room = "#general",
          fromId = m.fromId,
          fromUser = m.fromUser,
          fromColor = m.fromColor,
          text = m.text,
          ts = m.ts,
        })
        if #slice >= net.MAX_SYNC_MSGS then break end
      end
    end
    if #slice > 0 then
      self.sendTo(targetId, {
        type = "sync_res",
        room = "#general",
        messages = slice,
      })
    end
  end

  function self.handleMessage(senderId, pkt, protocol, meta)
    if protocol ~= net.PROTOCOL or type(pkt) ~= "table" then return false end
    if senderId == self.id then return false end
    if pkt.targetId ~= nil and tonumber(pkt.targetId) ~= self.id then
      return false
    end
    if pkt.pktId and not markSeen(pkt.pktId) then
      return false
    end
    self.rxCount = self.rxCount + 1
    local ptype = pkt.type
    local now = nowSec()

    if ptype == "hello" or ptype == "hello_ack" or ptype == "heartbeat" then
      local wasOffline = updatePeerMeta(senderId, pkt, now, meta)
      -- Always answer hello immediately so rebooted peers pair in < 1 second
      if ptype == "hello" then
        self.sendPresenceTo(senderId, "hello_ack")
      end
      -- Request recent #general messages on first connection if we have none
      if wasOffline and not self.syncedOnce then
        self.syncedOnce = true
        self.sendTo(senderId, { type = "sync_req", room = "#general" })
      end
      emitChange()
      return true

    elseif ptype == "sync_req" then
      sendRecentGeneralSync(senderId)
      return true

    elseif ptype == "sync_res" then
      if type(pkt.messages) == "table" then
        local added = false
        for _, m in ipairs(pkt.messages) do
          if type(m) == "table" and m.id and m.text then
            local ok = appendMessage("#general", {
              id = m.id,
              room = "#general",
              fromId = m.fromId,
              fromUser = tostring(m.fromUser or ("User-" .. tostring(m.fromId))),
              fromColor = m.fromColor or colors.lightBlue,
              text = tostring(m.text),
              ts = m.ts or "--:--",
              isDM = false,
              outgoing = (m.fromId == self.id),
              ack = true,
            })
            if ok then added = true end
          end
        end
        if added then emitChange() end
      end
      return true

    elseif ptype == "chat_msg" then
      local isDM = pkt.isDM == true
      local key = isDM and self.roomKeyForPeer(senderId) or tostring(pkt.room or "#general")
      if not isDM then
        local found = false
        for _, r in ipairs(self.rooms) do
          if r == key then found = true; break end
        end
        if not found then
          self.rooms[#self.rooms + 1] = key
        end
      end
      updatePeerMeta(senderId, pkt, now, meta)
      local msg = {
        id = pkt.msgId or makeMsgId(senderId),
        room = key,
        fromId = senderId,
        fromUser = tostring(pkt.fromUser or ("User-" .. tostring(senderId))),
        fromColor = pkt.fromColor or colors.lightBlue,
        text = tostring(pkt.text or ""),
        ts = pkt.ts or ui.formatClock("24h"),
        isDM = isDM,
        outgoing = false,
        ack = true,
      }
      local inserted = appendMessage(key, msg)
      if inserted then
        self.unread[key] = (self.unread[key] or 0) + 1
      end
      if isDM then
        self.sendTo(senderId, {
          type = "chat_ack",
          msgId = msg.id,
          fromId = self.id,
        })
      end
      if inserted and self.notify then
        local title = isDM and ("DM " .. msg.fromUser) or (key .. " " .. msg.fromUser)
        self.notify.push(title, msg.text, {
          kind = "msg",
          appId = "chat",
          appArgs = { room = key },
          duration = 5,
        })
      end
      emitChange()
      return true

    elseif ptype == "chat_ack" then
      local key = self.roomKeyForPeer(senderId)
      local list = self.messages[key]
      if list then
        for i = #list, 1, -1 do
          if list[i].id == pkt.msgId then
            list[i].ack = true
            self.saveStore()
            emitChange()
            break
          end
        end
      end
      return true

    elseif ptype == "buzz" then
      local isDM = pkt.room == "dm"
      local key = isDM and self.roomKeyForPeer(senderId) or tostring(pkt.room or "#general")
      local fromUser = tostring(pkt.fromUser or ("User-" .. tostring(senderId)))
      updatePeerMeta(senderId, pkt, now, meta)
      appendMessage(key, {
        id = makeMsgId(senderId),
        room = key,
        fromId = senderId,
        fromUser = "SYSTEM",
        fromColor = colors.yellow,
        text = "* " .. fromUser .. " buzzed you! *",
        ts = ui.formatClock("24h"),
        isDM = isDM,
        outgoing = false,
        ack = true,
      })
      self.unread[key] = (self.unread[key] or 0) + 1
      if self.notify then
        self.notify.push("BUZZ! " .. fromUser, isDM and "Direct ping" or ("In " .. key), {
          kind = "buzz",
          appId = "chat",
          appArgs = { room = key },
          duration = 6,
        })
      end
      emitChange()
      return true

    elseif ptype == "file_offer" then
      updatePeerMeta(senderId, pkt, now, meta)
      local offer = {
        offerId = pkt.offerId,
        fromId = senderId,
        fromUser = tostring(pkt.fromUser or ("User-" .. tostring(senderId))),
        name = sanitizeFilename(pkt.name),
        size = tonumber(pkt.size) or 0,
      }
      self.pendingOffers[#self.pendingOffers + 1] = offer
      if self.notify then
        self.notify.push("File Offer", offer.fromUser .. ": " .. offer.name, {
          kind = "info",
          appId = "chat",
          appArgs = { room = self.roomKeyForPeer(senderId) },
          duration = 8,
        })
      end
      emitChange()
      return true

    elseif ptype == "file_accept" then
      local out = self.outgoingOffers[pkt.offerId]
      if out then
        self.outgoingOffers[pkt.offerId] = nil
        local key = self.roomKeyForPeer(senderId)
        if pkt.accept then
          self.sendTo(senderId, {
            type = "file_data",
            offerId = out.offerId,
            fromId = self.id,
            name = out.name,
            content = out.content,
          })
          appendMessage(key, {
            id = makeMsgId(self.id),
            room = key,
            fromId = self.id,
            fromUser = "SYSTEM",
            fromColor = colors.lime,
            text = "* Sent file: " .. out.name .. " *",
            ts = ui.formatClock("24h"),
            isDM = true,
            outgoing = true,
            ack = true,
          })
        else
          appendMessage(key, {
            id = makeMsgId(self.id),
            room = key,
            fromId = self.id,
            fromUser = "SYSTEM",
            fromColor = colors.red,
            text = "* File declined: " .. out.name .. " *",
            ts = ui.formatClock("24h"),
            isDM = true,
            outgoing = true,
            ack = true,
          })
        end
        emitChange()
      end
      return true

    elseif ptype == "file_data" then
      ensureDir(DOWNLOADS_DIR)
      local fname = sanitizeFilename(pkt.name)
      local path = fs.combine(DOWNLOADS_DIR, fname)
      local f = fs.open(path, "w")
      if f then
        f.write(tostring(pkt.content or ""))
        f.close()
        local key = self.roomKeyForPeer(senderId)
        appendMessage(key, {
          id = makeMsgId(senderId),
          room = key,
          fromId = senderId,
          fromUser = "SYSTEM",
          fromColor = colors.lime,
          text = "* Saved: " .. path .. " *",
          ts = ui.formatClock("24h"),
          isDM = true,
          outgoing = false,
          ack = true,
        })
        if self.notify then
          self.notify.push("File Received", path, {
            kind = "msg",
            appId = "files",
            appArgs = { path = DOWNLOADS_DIR },
            duration = 6,
          })
        end
        emitChange()
      end
      return true
    end
    return false
  end

  function self.handleModemMessage(side, channel, replyChannel, payload, distance)
    if channel ~= net.MESH_CHANNEL or type(payload) ~= "table" then return false end
    if payload.protocol ~= net.PROTOCOL or type(payload.pkt) ~= "table" then return false end
    local senderId = tonumber(payload.senderId or payload.pkt.fromId)
    if not senderId or senderId == self.id then return false end
    local linkType = "wired"
    local distVal = nil
    if distance ~= nil then
      linkType = "wireless"
      distVal = math.floor(tonumber(distance) or 0)
    end
    return self.handleMessage(senderId, payload.pkt, payload.protocol, {
      side = side,
      linkType = linkType,
      distance = distVal,
    })
  end

  function self.tick()
    local now = nowSec()
    self.bootTicks = self.bootTicks + 1
    local changed = false

    -- Periodic modem auto-discovery (detects newly plugged cables/modems automatically)
    if (now - self.lastRescan) >= net.RESCAN_INTERVAL then
      local _, added = self.scanModems()
      if added then
        self.broadcastPresence("hello")
        changed = true
      end
    end

    -- Fast boot discovery burst (t=1s and t=3s), then 4s heartbeats
    if self.bootTicks == 1 or self.bootTicks == 3 then
      if self.hasModem() then
        self.broadcastPresence("hello")
      end
    elseif (now - self.lastHeartbeat) >= net.HEARTBEAT_INTERVAL then
      if self.hasModem() then
        self.broadcastPresence("heartbeat")
      end
    end

    for _, p in pairs(self.peers) do
      if p.online and (now - (p.lastSeen or 0)) > net.PEER_STALE_SEC then
        p.online = false
        changed = true
      end
    end

    pruneSeen()
    if changed then emitChange() end
    return changed
  end

  loadStore()
  self.scanModems()
  return self
end

return net

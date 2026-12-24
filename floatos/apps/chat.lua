-- FloatChat: Inter-system mesh messaging app (channels, DMs, ACKs, buzz, file transfer)

local ui = require("floatos.lib.ui")

local chat = {}

local function openOSKForInput(win, sys, mode)
  local st = win.state
  local label = (mode == "room") and "New #room" or ("Msg " .. st.activeRoom)
  local startVal = (mode == "room") and st.newRoomText or st.input
  sys.osk.open({
    label = label,
    value = startVal,
    winId = win.id,
    onChar = function(ch)
      if st.inputMode == "room" then
        st.newRoomText = st.newRoomText .. ch
      else
        st.input = st.input .. ch
      end
      sys.requestRedraw()
    end,
    onKey = function(k)
      if k == keys.backspace then
        if st.inputMode == "room" then
          st.newRoomText = string.sub(st.newRoomText, 1, math.max(0, #st.newRoomText - 1))
        else
          st.input = string.sub(st.input, 1, math.max(0, #st.input - 1))
        end
      elseif k == keys.enter then
        if st.inputMode == "room" then
          if #st.newRoomText > 0 then
            local created = sys.net.addRoom(st.newRoomText)
            if created then st.activeRoom = created end
          end
          st.newRoomText = ""
          st.inputMode = "msg"
        else
          if #st.input > 0 then
            sys.net.sendMessage(st.activeRoom, st.input)
            st.input = ""
            st.scroll = 0
          end
        end
      end
      sys.requestRedraw()
    end,
    onDone = function()
      sys.requestRedraw()
    end,
  })
end

function chat.init(win, sys, args)
  win.state = {
    activeRoom = (args and args.room) or "#general",
    input = "",
    newRoomText = "",
    inputMode = "msg", -- "msg" or "room"
    scroll = 0,
    sidebarOpen = false,
    pickingFile = false,
    fileList = {},
  }
  sys.net.markRead(win.state.activeRoom)
end

function chat.onOpenArgs(win, args, sys)
  if args and args.room then
    win.state.activeRoom = args.room
    win.state.scroll = 0
    sys.net.markRead(args.room)
  end
end

local function refreshFileList(st)
  st.fileList = {}
  local items = fs.list("/")
  table.sort(items)
  for _, name in ipairs(items) do
    local p = fs.combine("/", name)
    if not fs.isDir(p) and name ~= "startup.lua" then
      st.fileList[#st.fileList + 1] = p
    end
  end
  if fs.exists("/floatos/downloads") and fs.isDir("/floatos/downloads") then
    for _, name in ipairs(fs.list("/floatos/downloads")) do
      local p = fs.combine("/floatos/downloads", name)
      if not fs.isDir(p) then
        st.fileList[#st.fileList + 1] = p
      end
    end
  end
end

function chat.draw(win, comp, roles, sys)
  local st = win.state
  local x, y, w, h = win.cx, win.cy, win.cw, win.ch
  local net = sys.net

  net.markRead(st.activeRoom)
  local wide = (w >= 44)
  local sbW = wide and math.min(16, math.floor(w * 0.30)) or (st.sidebarOpen and math.min(20, w - 4) or 0)
  local mainX = x + (wide and sbW or 0)
  local mainW = w - (wide and sbW or 0)

  -- File picker overlay inside window
  if st.pickingFile then
    comp.fillRect(x, y, w, h, roles.surface, roles.text, " ")
    comp.drawText(x + 1, y, "Select file to send to " .. st.activeRoom, roles.accent, roles.surface, w - 8)
    ui.drawButton(comp, win.hm, "fp_cancel", x + w - 7, y, 6, "Close", colors.white, roles.danger)
    if #st.fileList == 0 then
      comp.drawText(x + 2, y + 3, "No root/download files found.", roles.textMuted, roles.surface, w - 4)
    else
      local ry = y + 2
      for i = 1, math.min(#st.fileList, h - 3) do
        local p = st.fileList[i]
        ui.drawButton(comp, win.hm, "fp_pick", x + 1, ry, w - 2, p, roles.text, roles.surfaceAlt, { path = p })
        ry = ry + 1
      end
    end
    return
  end

  -- Helper to draw sidebar
  local function drawSidebar(sx, sy, sw, sh)
    comp.fillRect(sx, sy, sw, sh, roles.barBg, roles.text, " ")
    for py = sy, sy + sh - 1 do
      comp.setCell(sx + sw - 1, py, "\149", roles.border, roles.barBg)
    end
    local r = sy
    comp.drawText(sx + 1, r, "CHANNELS", roles.textMuted, roles.barBg, sw - 2)
    r = r + 1
    for _, room in ipairs(net.rooms) do
      if r >= sy + sh - 1 then break end
      local active = (st.activeRoom == room)
      local ur = net.unread[room] or 0
      local bg = active and roles.selBg or roles.barBg
      local fg = active and roles.selFg or roles.text
      local lbl = room
      if ur > 0 then lbl = ui.truncate(room, sw - 5) .. "!" .. math.min(9, ur) end
      comp.fillRect(sx, r, sw - 1, 1, bg, fg, " ")
      comp.drawText(sx + 1, r, ui.truncate(lbl, sw - 2), fg, bg, sw - 2)
      win.hm.add("select_room", sx, r, sw - 1, 1, { room = room })
      r = r + 1
    end
    if r < sy + sh - 1 then
      ui.drawButton(comp, win.hm, "new_room", sx + 1, r, sw - 3, "+ Room", roles.accent, roles.btnBg)
      r = r + 2
    end
    if r < sy + sh - 1 then
      comp.drawText(sx + 1, r, "PEERS (" .. tostring(net.onlinePeerCount()) .. ")", roles.textMuted, roles.barBg, sw - 2)
      r = r + 1
    end
    local peers = net.sortedPeers()
    if #peers == 0 and r < sy + sh then
      comp.drawText(sx + 1, r, "No peers yet", roles.textMuted, roles.barBg, sw - 2)
    end
    for _, p in ipairs(peers) do
      if r >= sy + sh then break end
      local key = net.roomKeyForPeer(p.id)
      local active = (st.activeRoom == key)
      local ur = net.unread[key] or 0
      local bg = active and roles.selBg or roles.barBg
      local dotCol = p.online and roles.success or roles.textMuted
      comp.fillRect(sx, r, sw - 1, 1, bg, roles.text, " ")
      comp.setCell(sx + 1, r, "\7", dotCol, bg)
      local uname = ur > 0 and (ui.truncate(p.username, sw - 7) .. "!" .. math.min(9, ur)) or p.username
      comp.drawText(sx + 2, r, ui.truncate(uname, sw - 3), active and roles.selFg or (p.online and roles.text or roles.textMuted), bg, sw - 3)
      win.hm.add("select_room", sx, r, sw - 1, 1, { room = key })
      r = r + 1
    end
  end

  if wide then
    drawSidebar(x, y, sbW, h)
  end

  -- Main chat header
  comp.fillRect(mainX, y, mainW, 1, roles.surfaceAlt, roles.text, " ")
  local hx = mainX + 1
  if not wide then
    ui.drawButton(comp, win.hm, "toggle_sb", hx, y, 5, st.sidebarOpen and "Hide" or "List", roles.selFg, roles.accent)
    hx = hx + 6
  end
  local headerTitle = st.activeRoom
  if string.sub(st.activeRoom, 1, 1) == "@" then
    local pid = tonumber(string.sub(st.activeRoom, 2))
    local p = pid and net.peers[pid]
    if p then
      local link = ""
      if p.online then
        if p.distance ~= nil then
          link = " [" .. tostring(p.distance) .. "m]"
        elseif p.linkType == "wired" then
          link = " [CABLE]"
        else
          link = " [ON]"
        end
      else
        link = " [OFF]"
      end
      headerTitle = "@" .. p.username .. link
    end
  end
  local btnRight = mainX + mainW
  local roomTitleW = math.max(4, btnRight - hx - 16)
  comp.drawText(hx, y, ui.truncate(headerTitle, roomTitleW), roles.accent, roles.surfaceAlt, roomTitleW)
  ui.drawButton(comp, win.hm, "btn_buzz", btnRight - 14, y, 6, "Buzz", colors.black, roles.warning)
  ui.drawButton(comp, win.hm, "btn_file", btnRight - 7, y, 6, "File", colors.white, roles.btnBg)

  local msgTop = y + 1
  -- Pending incoming file offer banner
  if #net.pendingOffers > 0 then
    local offer = net.pendingOffers[1]
    comp.fillRect(mainX, msgTop, mainW, 1, roles.btnBg, colors.white, " ")
    comp.drawText(mainX + 1, msgTop, ui.truncate("File " .. offer.fromUser .. ": " .. offer.name, math.max(4, mainW - 14)), roles.warning, roles.btnBg)
    ui.drawButton(comp, win.hm, "offer_yes", btnRight - 11, msgTop, 5, "Get", colors.black, roles.success, { offerId = offer.offerId })
    ui.drawButton(comp, win.hm, "offer_no", btnRight - 5, msgTop, 4, "No", colors.white, roles.danger, { offerId = offer.offerId })
    msgTop = msgTop + 1
  end

  -- Live Auto-Connect status strip
  local connState = net.connectionState and net.connectionState() or (net.hasModem() and "searching" or "offline")
  local stripBg = roles.surfaceAlt
  local stripFg = roles.accent
  if connState == "connected" then
    stripBg = roles.barBg
    stripFg = roles.success
  elseif connState == "offline" then
    stripBg = roles.danger
    stripFg = colors.white
  end
  local statusTxt = net.autoConnectSummary and net.autoConnectSummary() or "Attach a modem to auto-connect"
  comp.fillRect(mainX, msgTop, mainW, 1, stripBg, stripFg, " ")
  comp.drawText(mainX + 1, msgTop, ui.truncate("\7 " .. statusTxt, mainW - 2), stripFg, stripBg)
  msgTop = msgTop + 1

  -- Build wrapped message lines
  local msgBottom = y + h - 3
  local viewH = math.max(1, msgBottom - msgTop + 1)
  local msgs = net.getMessages(st.activeRoom)
  local renderLines = {}
  local wrapW = math.max(8, mainW - 4)
  if #msgs == 0 then
    renderLines[1] = { text = "No messages in " .. st.activeRoom .. " yet.", fg = roles.textMuted }
    renderLines[2] = { text = "Tap input below or type on computer.", fg = roles.textMuted }
  else
    for _, m in ipairs(msgs) do
      local ackStr = ""
      if m.isDM and m.outgoing and m.fromUser ~= "SYSTEM" then
        ackStr = m.ack and " [OK]" or " [>>]"
      end
      if m.fromUser == "SYSTEM" then
        for _, wl in ipairs(ui.wrapText(m.text, wrapW)) do
          renderLines[#renderLines + 1] = { text = wl, fg = roles.warning }
        end
      else
        local head = "[" .. tostring(m.ts or "--:--") .. "] " .. tostring(m.fromUser) .. ackStr
        renderLines[#renderLines + 1] = { text = head, fg = m.outgoing and roles.accent or (m.fromColor or roles.lightBlue) }
        for _, wl in ipairs(ui.wrapText(m.text, wrapW)) do
          renderLines[#renderLines + 1] = { text = "  " .. wl, fg = roles.text }
        end
      end
    end
  end

  local maxScroll = math.max(0, #renderLines - viewH)
  if st.scroll > maxScroll then st.scroll = maxScroll end
  if st.scroll < 0 then st.scroll = 0 end
  local startIdx = math.max(1, #renderLines - viewH + 1 - st.scroll)
  for row = 0, viewH - 1 do
    local entry = renderLines[startIdx + row]
    if entry then
      comp.drawText(mainX + 1, msgTop + row, ui.truncate(entry.text, mainW - 3), entry.fg, roles.surface, mainW - 3)
    end
  end

  -- Scroll touch buttons on right edge
  if viewH >= 2 then
    ui.drawButton(comp, win.hm, "scroll_up", btnRight - 1, msgTop, 1, "\30", roles.text, roles.surfaceAlt)
    ui.drawButton(comp, win.hm, "scroll_dn", btnRight - 1, msgBottom, 1, "\31", roles.text, roles.surfaceAlt)
  end

  -- Input bar at bottom
  local inY = y + h - 2
  comp.fillRect(mainX, inY, mainW, 2, roles.barBg, roles.text, " ")
  local inpVal = (st.inputMode == "room") and st.newRoomText or st.input
  local ph = (st.inputMode == "room") and "Channel name (e.g. aero)..." or ("Message " .. st.activeRoom .. "...")
  local inpW = math.max(6, mainW - 9)
  ui.drawInput(comp, win.hm, "chat_input", mainX + 1, inY, inpW, inpVal, ph, true, roles)
  local sendLbl = (st.inputMode == "room") and "Add" or "Send"
  ui.drawButton(comp, win.hm, "chat_send", mainX + inpW + 2, inY, 6, sendLbl, roles.selFg, roles.accent)
  comp.drawText(mainX + 1, inY + 1, ui.truncate("Tap input for touch keyboard | Enter to send", mainW - 2), roles.textMuted, roles.barBg, mainW - 2)

  -- Narrow sidebar overlay drawn on top
  if not wide and st.sidebarOpen then
    drawSidebar(x, y + 1, sbW, h - 1)
  end
end

function chat.onEvent(win, ev, sys)
  local st = win.state
  if ev.type == "scroll" then
    st.scroll = math.max(0, st.scroll - (ev.param or 0) * 2)
    return
  elseif ev.type == "char" then
    if st.inputMode == "room" then
      st.newRoomText = st.newRoomText .. ev.char
    else
      st.input = st.input .. ev.char
    end
    if sys.osk.visible and sys.osk.targetWinId == win.id then
      sys.osk.setPreview(st.inputMode == "room" and st.newRoomText or st.input)
    end
    return
  elseif ev.type == "paste" then
    if st.inputMode == "room" then
      st.newRoomText = st.newRoomText .. tostring(ev.text or "")
    else
      st.input = st.input .. tostring(ev.text or "")
    end
    return
  elseif ev.type == "key" then
    if ev.key == keys.backspace then
      if st.inputMode == "room" then
        st.newRoomText = string.sub(st.newRoomText, 1, math.max(0, #st.newRoomText - 1))
      else
        st.input = string.sub(st.input, 1, math.max(0, #st.input - 1))
      end
    elseif ev.key == keys.enter then
      if st.inputMode == "room" then
        if #st.newRoomText > 0 then
          local created = sys.net.addRoom(st.newRoomText)
          if created then st.activeRoom = created end
        end
        st.newRoomText = ""
        st.inputMode = "msg"
      else
        if #st.input > 0 then
          sys.net.sendMessage(st.activeRoom, st.input)
          st.input = ""
          st.scroll = 0
        end
      end
    elseif ev.key == keys.pageUp then
      st.scroll = st.scroll + 5
    elseif ev.key == keys.pageDown then
      st.scroll = math.max(0, st.scroll - 5)
    elseif ev.key == keys.escape and st.inputMode == "room" then
      st.inputMode = "msg"
      st.newRoomText = ""
    end
    return
  end

  if (ev.type == "touch" or ev.type == "click") and ev.hit then
    local id = ev.hit.id
    if id == "toggle_sb" then
      st.sidebarOpen = not st.sidebarOpen
    elseif id == "select_room" and ev.hit.data then
      st.activeRoom = ev.hit.data.room
      st.inputMode = "msg"
      st.sidebarOpen = false
      st.scroll = 0
      sys.net.markRead(st.activeRoom)
    elseif id == "new_room" then
      st.inputMode = "room"
      st.newRoomText = ""
      st.sidebarOpen = false
      if ev.type == "touch" then openOSKForInput(win, sys, "room") end
    elseif id == "btn_buzz" then
      sys.net.sendBuzz(st.activeRoom)
    elseif id == "btn_file" then
      if string.sub(st.activeRoom, 1, 1) ~= "@" then
        sys.notify.push("FloatChat", "Select a @peer DM to send files", { kind = "warn", duration = 4 })
      else
        refreshFileList(st)
        st.pickingFile = true
      end
    elseif id == "fp_cancel" then
      st.pickingFile = false
    elseif id == "fp_pick" and ev.hit.data then
      local peerId = tonumber(string.sub(st.activeRoom, 2))
      st.pickingFile = false
      if peerId then
        local ok, info = sys.net.offerFile(peerId, ev.hit.data.path)
        if not ok then
          sys.notify.push("File Error", tostring(info), { kind = "error", duration = 4 })
        end
      end
    elseif id == "offer_yes" and ev.hit.data then
      sys.net.respondFileOffer(ev.hit.data.offerId, true)
    elseif id == "offer_no" and ev.hit.data then
      sys.net.respondFileOffer(ev.hit.data.offerId, false)
    elseif id == "scroll_up" then
      st.scroll = st.scroll + 3
    elseif id == "scroll_dn" then
      st.scroll = math.max(0, st.scroll - 3)
    elseif id == "chat_input" then
      if ev.type == "touch" then
        openOSKForInput(win, sys, st.inputMode)
      end
    elseif id == "chat_send" then
      if st.inputMode == "room" then
        if #st.newRoomText > 0 then
          local created = sys.net.addRoom(st.newRoomText)
          if created then st.activeRoom = created end
        end
        st.newRoomText = ""
        st.inputMode = "msg"
      else
        if #st.input > 0 then
          sys.net.sendMessage(st.activeRoom, st.input)
          st.input = ""
          st.scroll = 0
        end
      end
    end
  end
end

return chat

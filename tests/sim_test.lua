-- Headless CC: Tweaked Simulator & Integration Test Suite for FloatOS
-- Run with: luajit tests/sim_test.lua

local PROJECT_ROOT = "."

-- Determine project root cleanly
local function readHostFile(rel)
  local p = PROJECT_ROOT .. "/" .. rel
  local f = io.open(p, "rb")
  if not f then return nil end
  local d = f:read("*a")
  f:close()
  return d
end

local function assertTrue(cond, msg)
  if not cond then
    error("ASSERT FAILED: " .. tostring(msg), 2)
  end
end

local function assertEq(a, b, msg)
  if a ~= b then
    error("ASSERT EQ FAILED: " .. tostring(msg) .. " (got=" .. tostring(a) .. ", exp=" .. tostring(b) .. ")", 2)
  end
end

-- Build CC:Tweaked colors table
local function makeColors()
  local c = {
    white = 1, orange = 2, magenta = 4, lightBlue = 8,
    yellow = 16, lime = 32, pink = 64, gray = 128,
    lightGray = 256, cyan = 512, purple = 1024, blue = 2048,
    brown = 4096, green = 8192, red = 16384, black = 32768,
  }
  return c
end

-- Build CC:Tweaked 1.122.0 GLFW keys table
local function makeKeys()
  local k = {
    space = 32, apostrophe = 39, comma = 44, minus = 45, period = 46, slash = 47,
    zero = 48, one = 49, two = 50, three = 51, four = 52,
    five = 53, six = 54, seven = 55, eight = 56, nine = 57,
    semicolon = 59, equals = 61,
    leftBracket = 91, backslash = 92, rightBracket = 93, grave = 96,
    enter = 257, tab = 258, backspace = 259, insert = 260, delete = 261,
    right = 262, left = 263, down = 264, up = 265,
    pageUp = 266, pageDown = 267, home = 268, ["end"] = 269,
    capsLock = 280, escape = 256,
    f1 = 290, f2 = 291, f3 = 292, f4 = 293, f5 = 294,
    f6 = 295, f7 = 296, f8 = 297, f9 = 298, f10 = 299, f11 = 300, f12 = 301,
    numPadEnter = 335,
    leftShift = 340, leftCtrl = 341, leftAlt = 342,
    rightShift = 344, rightCtrl = 345, rightAlt = 346,
  }
  for c = 65, 90 do
    k[string.char(c + 32)] = c
  end
  return k
end

-- In-memory virtual filesystem mimicking CC:Tweaked fs API
local function makeVFS()
  local files = {} -- [normPath] = content string
  local dirs = { ["/"] = true }

  local function norm(p)
    p = tostring(p or "/")
    p = p:gsub("\\", "/"):gsub("//+", "/")
    if p == "" then return "/" end
    if p:sub(1, 1) ~= "/" then p = "/" .. p end
    if #p > 1 and p:sub(-1) == "/" then p = p:sub(1, -2) end
    return p
  end

  local vfs = {}
  function vfs.combine(a, b)
    a = tostring(a or "")
    b = tostring(b or "")
    if b == "" then return norm(a) end
    if a == "" or a == "/" then return norm("/" .. b) end
    return norm(a .. "/" .. b)
  end
  function vfs.getDir(p)
    p = norm(p)
    if p == "/" then return "" end
    local d = p:match("^(.*)/[^/]+$")
    if not d or d == "" then return "" end
    return d:sub(1, 1) == "/" and d:sub(2) or d
  end
  function vfs.getName(p)
    p = norm(p)
    if p == "/" then return "" end
    return p:match("[^/]+$") or ""
  end
  function vfs.exists(p)
    p = norm(p)
    return files[p] ~= nil or dirs[p] == true
  end
  function vfs.isDir(p)
    return dirs[norm(p)] == true
  end
  function vfs.makeDir(p)
    p = norm(p)
    local acc = ""
    for part in p:gmatch("[^/]+") do
      acc = acc .. "/" .. part
      dirs[acc] = true
    end
  end
  function vfs.list(p)
    p = norm(p)
    local seen = {}
    local out = {}
    local prefix = (p == "/") and "/" or (p .. "/")
    for k in pairs(files) do
      if k:sub(1, #prefix) == prefix then
        local rest = k:sub(#prefix + 1)
        local child = rest:match("^[^/]+")
        if child and not seen[child] then seen[child] = true; out[#out + 1] = child end
      end
    end
    for k in pairs(dirs) do
      if k ~= p and k:sub(1, #prefix) == prefix then
        local rest = k:sub(#prefix + 1)
        local child = rest:match("^[^/]+")
        if child and not seen[child] then seen[child] = true; out[#out + 1] = child end
      end
    end
    table.sort(out)
    return out
  end
  function vfs.open(p, mode)
    p = norm(p)
    if mode == "r" then
      if files[p] == nil then return nil end
      local content = files[p]
      local pos = 1
      return {
        readAll = function() return content end,
        readLine = function()
          if pos > #content then return nil end
          local nl = content:find("\n", pos, true)
          if nl then
            local line = content:sub(pos, nl - 1)
            pos = nl + 1
            return line
          else
            local line = content:sub(pos)
            pos = #content + 1
            return line
          end
        end,
        close = function() end,
      }
    elseif mode == "w" then
      local buf = {}
      return {
        write = function(s) buf[#buf + 1] = tostring(s or "") end,
        writeLine = function(s) buf[#buf + 1] = tostring(s or "") .. "\n" end,
        close = function()
          local d = vfs.getDir(p)
          if d ~= "" then vfs.makeDir(d) end
          files[p] = table.concat(buf)
        end,
      }
    end
    return nil
  end
  function vfs.delete(p)
    p = norm(p)
    files[p] = nil
    dirs[p] = nil
  end
  function vfs.copy(a, b)
    a, b = norm(a), norm(b)
    if files[a] ~= nil then files[b] = files[a] end
  end
  function vfs.getSize(p)
    p = norm(p)
    return files[p] and #files[p] or 0
  end
  function vfs.getFreeSpace() return 800000 end
  function vfs.getCapacity() return 1000000 end
  vfs._files = files
  return vfs
end

-- Strict mock display validating every blit() call
local function makeDisplay(w, h, isCol, name)
  local d = {
    w = w, h = h, cx = 1, cy = 1, fg = 1, bg = 32768,
    blink = false, color = (isCol ~= false), scale = 0.5,
    blitCount = 0, name = name or "display",
    rows = {},
  }
  for y = 1, h do
    d.rows[y] = { txt = string.rep(" ", w), fg = string.rep("0", w), bg = string.rep("f", w) }
  end
  function d.getSize() return d.w, d.h end
  function d.setSize(nw, nh)
    d.w, d.h = nw, nh
    d.rows = {}
    for y = 1, nh do
      d.rows[y] = { txt = string.rep(" ", nw), fg = string.rep("0", nw), bg = string.rep("f", nw) }
    end
  end
  function d.setCursorPos(x, y) d.cx, d.cy = x, y end
  function d.getCursorPos() return d.cx, d.cy end
  function d.setCursorBlink(b) d.blink = b end
  function d.getCursorBlink() return d.blink end
  function d.setTextColor(c) d.fg = c end
  d.setTextColour = d.setTextColor
  function d.getTextColor() return d.fg end
  function d.setBackgroundColor(c) d.bg = c end
  d.setBackgroundColour = d.setBackgroundColor
  function d.getBackgroundColor() return d.bg end
  function d.isColor() return d.color end
  d.isColour = d.isColor
  function d.setTextScale(s) d.scale = s end
  function d.setPaletteColor() end
  d.setPaletteColour = d.setPaletteColor
  function d.getPaletteColor() return 1, 1, 1 end
  function d.clear() end
  function d.clearLine() end
  function d.write() end
  function d.blit(txt, fg, bg)
    assertEq(#txt, #fg, "blit len txt==fg on " .. d.name .. " row " .. tostring(d.cy))
    assertEq(#txt, #bg, "blit len txt==bg on " .. d.name .. " row " .. tostring(d.cy))
    assertTrue(d.cy >= 1 and d.cy <= d.h, "blit y in bounds: " .. tostring(d.cy))
    assertTrue(fg:match("^[0-9a-f]*$") ~= nil, "blit valid fg hex: " .. fg)
    assertTrue(bg:match("^[0-9a-f]*$") ~= nil, "blit valid bg hex: " .. bg)
    d.blitCount = d.blitCount + 1
    d.rows[d.cy] = { txt = txt, fg = fg, bg = bg }
  end
  return d
end

-- Simple serialize/unserialize mock for Lua tables
local function serialize(val, indent)
  local t = type(val)
  if t == "number" or t == "boolean" then
    return tostring(val)
  elseif t == "string" then
    return string.format("%q", val)
  elseif t == "table" then
    local parts = { "{" }
    for k, v in pairs(val) do
      local ks = type(k) == "string" and ("[" .. string.format("%q", k) .. "]") or ("[" .. tostring(k) .. "]")
      parts[#parts + 1] = ks .. "=" .. serialize(v) .. ","
    end
    parts[#parts + 1] = "}"
    return table.concat(parts)
  end
  return "nil"
end

local function unserialize(s)
  local fn = load("return " .. tostring(s or ""))
  if not fn then return nil end
  local ok, res = pcall(fn)
  if not ok then return nil end
  return res
end

-- Build a virtual rednet switch shared between multiple nodes
local function makeRednetSwitch()
  local switch = { nodes = {}, queue = {} }
  function switch.register(nodeId, handler)
    switch.nodes[nodeId] = handler
  end
  function switch.send(fromId, toId, msg, proto)
    if switch.nodes[toId] then
      switch.queue[#switch.queue + 1] = { fromId = fromId, toId = toId, msg = msg, proto = proto }
    end
  end
  function switch.broadcast(fromId, msg, proto)
    for nid in pairs(switch.nodes) do
      if nid ~= fromId then
        switch.queue[#switch.queue + 1] = { fromId = fromId, toId = nid, msg = msg, proto = proto }
      end
    end
  end
  function switch.drain()
    local guard = 0
    while #switch.queue > 0 and guard < 200 do
      guard = guard + 1
      local item = table.remove(switch.queue, 1)
      local h = switch.nodes[item.toId]
      if h then h(item.fromId, item.msg, item.proto) end
    end
  end
  return switch
end

-- Setup isolated CC:Tweaked global environment for tests
local function installMockGlobals(opts)
  local colors = makeColors()
  local keys = makeKeys()
  local fs = opts.fs or makeVFS()
  local nativeTerm = makeDisplay(51, 19, true, "native")
  local bottomMon = opts.mon or makeDisplay(57, 24, true, "bottom")
  local curTerm = nativeTerm
  local rsState = { top = 0, bottom = 0, left = 0, right = 0, front = 0, back = 0 }
  local epochMs = 1700000000000
  local eventQueue = opts.eventQueue or {}

  _G.colors = colors
  _G.colours = colors
  _G.keys = keys
  _G.fs = fs
  _G.term = {
    native = function() return nativeTerm end,
    current = function() return curTerm end,
    redirect = function(t)
      local prev = curTerm
      curTerm = t or nativeTerm
      return prev
    end,
    getSize = function() return curTerm.getSize() end,
    setCursorPos = function(x, y) return curTerm.setCursorPos(x, y) end,
    setCursorBlink = function(b) return curTerm.setCursorBlink(b) end,
    setTextColor = function(c) return curTerm.setTextColor(c) end,
    setBackgroundColor = function(c) return curTerm.setBackgroundColor(c) end,
    clear = function() return curTerm.clear() end,
    clearLine = function() return curTerm.clearLine() end,
    write = function(s) return curTerm.write(s) end,
    blit = function(a, b, c) return curTerm.blit(a, b, c) end,
  }
  _G.peripheral = {
    getNames = function() return { "bottom", "left", "right" } end,
    getType = function(side)
      if side == "bottom" then return "monitor"
      elseif side == "left" then return "modem"
      elseif side == "right" then return "speaker"
      end
      return nil
    end,
    isPresent = function(side) return side == "bottom" or side == "left" or side == "right" end,
    wrap = function(side)
      if side == "bottom" then return bottomMon
      elseif side == "left" then return { isWireless = function() return true end, open = function() end }
      elseif side == "right" then return { playNote = function() end }
      end
      return nil
    end,
    find = function(ptype)
      if ptype == "monitor" then return bottomMon end
      if ptype == "speaker" then return { playNote = function() end } end
      return nil
    end,
    getMethods = function(side)
      if side == "bottom" then return { "write", "blit", "setTextScale", "getSize" } end
      if side == "left" then return { "isWireless", "open", "transmit" } end
      return { "playNote" }
    end,
  }
  _G.redstone = {
    getAnalogInput = function(s) return rsState[s] or 0 end,
    getAnalogOutput = function(s) return rsState[s] or 0 end,
    setAnalogOutput = function(s, v) rsState[s] = v end,
  }
  _G.rednet = {
    open = function() end,
    broadcast = function() end,
    send = function() end,
  }
  _G.textutils = {
    serialize = serialize,
    unserialize = unserialize,
    formatTime = function() return "12:34" end,
    unserializeJSON = nil, -- exercise fallback parser in install.lua too
  }
  _G.http = opts.http or {
    get = function() return nil end,
  }
  _G.sleep = function() end
  _G.os = setmetatable({
    getComputerID = function() return opts.id or 1 end,
    getComputerLabel = function() return opts.label or "FloatNode-1" end,
    time = function() return 12.5 end,
    epoch = function() epochMs = epochMs + 1000; return epochMs end,
    clock = function() return epochMs / 1000 end,
    startTimer = function() return 1 end,
    pullEvent = function(filter)
      local co, isMain = coroutine.running()
      if co and not isMain then
        return coroutine.yield(filter)
      end
      local ev = table.remove(eventQueue, 1)
      if ev then return (table.unpack or unpack)(ev) end
      return "timer", 1
    end,
    pullEventRaw = function(filter)
      local co, isMain = coroutine.running()
      if co and not isMain then
        return coroutine.yield(filter)
      end
      local ev = table.remove(eventQueue, 1)
      if ev then return (table.unpack or unpack)(ev) end
      return "key", keys.f12
    end,
    reboot = function() _G.__rebooted = true end,
    shutdown = function() _G.__shutdown = true end,
  }, { __index = os })

  return {
    fs = fs,
    nativeTerm = nativeTerm,
    bottomMon = bottomMon,
    eventQueue = eventQueue,
    rsState = rsState,
  }
end

local function reloadFloatOSModules()
  for k in pairs(package.loaded) do
    if k:sub(1, 8) == "floatos." then
      package.loaded[k] = nil
    end
  end
end

print("=== TEST 1: manifest.json & install.lua ===")
do
  local manifestRaw = readHostFile("manifest.json")
  assertTrue(manifestRaw ~= nil, "manifest.json exists")
  local files = {}
  local block = manifestRaw:match('"files"%s*:%s*%[(.-)%]')
  for item in block:gmatch('"([^"]+)"') do
    files[#files + 1] = item
    assertTrue(readHostFile(item) ~= nil, "Manifest file missing on disk: " .. item)
  end
  assertTrue(#files >= 20, "Manifest has >= 20 OS files (got " .. #files .. ")")

  local vfs = makeVFS()
  local env = installMockGlobals({
    fs = vfs,
    eventQueue = { { "timer", 1 } },
    http = {
      get = function(url)
        local path = url:match("main/([^?]+)")
        local body = readHostFile(path)
        if not body then return nil end
        return {
          readAll = function() return body end,
          close = function() end,
        }
      end,
    },
  })
  local instSrc = assert(readHostFile("install.lua"), "install.lua exists")
  local chunk = assert(load(instSrc, "install.lua"))
  chunk()
  assertTrue(_G.__rebooted == true, "install.lua triggers reboot")
  for _, rel in ipairs(files) do
    assertTrue(vfs.exists("/" .. rel), "Installed file exists in VFS: /" .. rel)
  end
  print("  PASS (" .. #files .. " files installed cleanly)")
end

print("=== TEST 2: Compositor blit discipline (39x19, 57x24, 82x40) ===")
do
  reloadFloatOSModules()
  installMockGlobals({})
  local compositor = require("floatos.lib.compositor")
  local theme = require("floatos.lib.theme")
  local sizes = { { 39, 19 }, { 57, 24 }, { 82, 40 } }
  for _, sz in ipairs(sizes) do
    local disp = makeDisplay(sz[1], sz[2], true, "mon_" .. sz[1] .. "x" .. sz[2])
    for _, tname in ipairs(theme.order) do
      local roles = theme.apply(disp, tname)
      local comp = compositor.new(disp)
      comp.drawWallpaper(roles, 3, "grid")
      comp.drawShadow(4, 4, 20, 10, roles.shadow)
      comp.drawBox(4, 4, 20, 10, roles.surface, roles.borderActive)
      comp.drawPill(6, 5, "FloatOS", roles.selFg, roles.accent, roles.surface)
      comp.drawText(6, 7, "Single-byte \4 \7 \15 \16 \30 \31", roles.text, roles.surface, 16)
      comp.flush(true)
      assertEq(disp.blitCount, sz[2], "Full blit flush row count")
      disp.blitCount = 0
    end
  end
  print("  PASS (all 4 themes x 3 resolutions)")
end

print("=== TEST 3: Full Kernel boot, all 8 apps, OSK, FloatMove, resize ===")
do
  reloadFloatOSModules()
  local vfs = makeVFS()
  local f = vfs.open("/hello.lua", "w")
  f.write("print('hi')\n")
  f.close()
  local mon = makeDisplay(57, 24, true, "bottom")
  local env = installMockGlobals({
    fs = vfs,
    mon = mon,
    eventQueue = {
      -- Press F5 to open launcher
      { "key", _G.keys.f5 },
      -- Press F2 to open FloatFiles
      { "key", _G.keys.f2 },
      -- Press F3 to open FloatTerm
      { "key", _G.keys.f3 },
      -- Press F4 to open Settings
      { "key", _G.keys.f4 },
      -- Press F6 to open SysMon
      { "key", _G.keys.f6 },
      -- Resize monitor dynamically
      { "monitor_resize", "bottom" },
      -- Trigger timer tick
      { "timer", 1 },
      -- Clean exit via F12
      { "key", _G.keys.f12 },
    },
  })
  local kernel = require("floatos.kernel")
  -- Run kernel with scripted events
  kernel.run()
  assertTrue(mon.blitCount > 0, "Kernel rendered frames to bottom monitor")
  print("  PASS (kernel rendered " .. mon.blitCount .. " blit rows, exited cleanly)")
end

print("=== TEST 4: Every App direct init/draw/event smoke test ===")
do
  reloadFloatOSModules()
  local vfs = makeVFS()
  local f = vfs.open("/demo.lua", "w"); f.write("local x = 1 -- comment\n"); f.close()
  local env = installMockGlobals({ fs = vfs })
  local config = require("floatos.lib.config")
  local theme = require("floatos.lib.theme")
  local compositor = require("floatos.lib.compositor")
  local notifyLib = require("floatos.lib.notify")
  local netLib = require("floatos.lib.net")
  local oskLib = require("floatos.lib.osk")
  local wmLib = require("floatos.lib.wm")
  local registry = require("floatos.apps.registry")

  config.load()
  local disp = makeDisplay(64, 28, true, "bottom")
  local roles = theme.apply(disp, "midnight")
  local comp = compositor.new(disp)
  local notify = notifyLib.new()
  local net = netLib.new(config, notify)
  local osk = oskLib.new()
  local sys = {
    config = config, theme = theme, roles = roles, display = disp,
    monitorSide = "bottom", isMonitor = true, comp = comp, notify = notify,
    net = net, osk = osk, registry = registry, startedAt = 0,
    requestRedraw = function() end,
    applyTheme = function(t) sys.roles = theme.apply(disp, t) end,
    setDisplay = function() end,
    launchApp = function(id, args) return sys.wm.open(registry.get(id), args) end,
  }
  sys.wm = wmLib.new(sys)

  for _, def in ipairs(registry.apps) do
    local win = sys.wm.open(def, def.id == "editor" and { path = "/demo.lua" } or nil)
    assertTrue(win.errorMsg == nil, "App init error in " .. def.id .. ": " .. tostring(win.errorMsg))
    sys.wm.drawAll(comp, sys.roles)
    comp.flush(true)
    assertTrue(win.errorMsg == nil, "App draw error in " .. def.id .. ": " .. tostring(win.errorMsg))
    -- Test maximize & restore & OSK overlay
    sys.wm.toggleMaximize(win)
    sys.wm.drawAll(comp, sys.roles)
    sys.wm.toggleMaximize(win)
    assertTrue(win.errorMsg == nil, "App resize error in " .. def.id .. ": " .. tostring(win.errorMsg))
  end

  -- Test FloatCalc math
  local calcWin = sys.wm.findByApp("calc")
  calcWin.app.onEvent(calcWin, { type = "char", char = "6" }, sys)
  calcWin.app.onEvent(calcWin, { type = "char", char = "*" }, sys)
  calcWin.app.onEvent(calcWin, { type = "char", char = "7" }, sys)
  calcWin.app.onEvent(calcWin, { type = "key", key = _G.keys.enter }, sys)
  assertEq(calcWin.state.expr, "42", "FloatCalc 6*7 == 42")

  -- Test OSK typing
  osk.open({ label = "Test", value = "", onChar = function() end, onKey = function() end })
  osk.draw(comp, sys.roles)
  comp.flush(true)
  local ox, oy = osk.getRect(comp.w, comp.h)
  assertTrue(osk.handleTouch(ox + 2, oy + 2, comp.w, comp.h) == true, "OSK touch handled")
  osk.close()

  -- Test Float Move mode on compact calc window so it has room to move
  local moveWin = sys.wm.findByApp("calc")
  local origX, origY = moveWin.x, moveWin.y
  sys.wm.movingWinId = moveWin.id
  sys.wm.handlePointer("touch", 16, 4)
  assertTrue(sys.wm.movingWinId == nil, "FloatMove completed")
  assertTrue(moveWin.x ~= origX or moveWin.y ~= origY, "Window repositioned via FloatMove")

  -- Regression test: exercise ALL tabs of hardware.lua (incl. Mesh/Net net.PROTOCOL) & settings.lua
  local hwWin = sys.wm.findByApp("hardware")
  for _, tab in ipairs({ "peripherals", "redstone", "mesh" }) do
    hwWin.state.tab = tab
    sys.wm.drawAll(comp, sys.roles)
    assertTrue(hwWin.errorMsg == nil, "hardware.lua tab '" .. tab .. "' error: " .. tostring(hwWin.errorMsg))
  end
  local setWin = sys.wm.findByApp("settings")
  for _, tab in ipairs({ "appearance", "display", "profile", "system" }) do
    setWin.state.tab = tab
    sys.wm.drawAll(comp, sys.roles)
    assertTrue(setWin.errorMsg == nil, "settings.lua tab '" .. tab .. "' error: " .. tostring(setWin.errorMsg))
  end

  print("  PASS (all 9 apps + hardware/settings tabs + OSK + FloatCalc + FloatMove verified)")
end

print("=== TEST 5: 2-Node FloatMesh & FloatChat (discovery, #general, DM ACK, buzz, file transfer) ===")
do
  reloadFloatOSModules()
  installMockGlobals({})
  local netLib = require("floatos.lib.net")
  local notifyLib = require("floatos.lib.notify")

  local switch = makeRednetSwitch()
  local rawBus = { nodes = {}, queue = {} }
  function rawBus.register(nodeId, handler) rawBus.nodes[nodeId] = handler end
  function rawBus.transmit(fromId, ch, repCh, env, distance)
    for nid in pairs(rawBus.nodes) do
      if nid ~= fromId then
        rawBus.queue[#rawBus.queue + 1] = { fromId = fromId, toId = nid, ch = ch, repCh = repCh, env = env, distance = distance }
      end
    end
  end
  local function drainAll()
    local guard = 0
    while (#switch.queue > 0 or #rawBus.queue > 0) and guard < 300 do
      guard = guard + 1
      if #switch.queue > 0 then
        local item = table.remove(switch.queue, 1)
        local h = switch.nodes[item.toId]
        if h then h(item.fromId, item.msg, item.proto) end
      end
      if #rawBus.queue > 0 then
        local item = table.remove(rawBus.queue, 1)
        local h = rawBus.nodes[item.toId]
        if h then h("left", item.ch, item.repCh, item.env, item.distance) end
      end
    end
  end

  local function nonSysMsgs(list)
    local out = {}
    for _, m in ipairs(list or {}) do
      if m.fromUser ~= "SYSTEM" then out[#out + 1] = m end
    end
    return out
  end

  local function makeNode(id, username, opts)
    opts = opts or {}
    local vfs = makeVFS()
    local cfgData = { username = username, hostname = "Host-" .. id, avatarColor = _G.colors.cyan, status = "online", version = "1.2.0" }
    local cfg = {
      get = function(k) return cfgData[k] end,
      set = function(k, v) cfgData[k] = v end,
    }
    local savedFs, savedId, savedRednet, savedWrap = _G.fs, _G.os.getComputerID, _G.rednet, _G.peripheral.wrap
    local function enterCtx()
      _G.fs = vfs
      _G.os.getComputerID = function() return id end
      _G.rednet = opts.disableRednet and {
        open = function() end,
        host = function() end,
        broadcast = function() end,
        send = function() end,
      } or {
        open = function() end,
        host = function() end,
        broadcast = function(pkt, proto) switch.broadcast(id, pkt, proto) end,
        send = function(toId, pkt, proto) switch.send(id, toId, pkt, proto) end,
      }
      _G.peripheral.wrap = function(side)
        if side == "left" then
          return {
            isWireless = function() return opts.wireless ~= false end,
            open = function() end,
            transmit = function(ch, repCh, env) rawBus.transmit(id, ch, repCh, env, opts.distance) end,
          }
        end
        return savedWrap(side)
      end
    end
    local function exitCtx()
      _G.fs, _G.os.getComputerID, _G.rednet, _G.peripheral.wrap = savedFs, savedId, savedRednet, savedWrap
    end

    enterCtx()
    local notify = notifyLib.new()
    local n = netLib.new(cfg, notify)
    exitCtx()

    local origHandle = n.handleMessage
    local origModem = n.handleModemMessage
    if not opts.disableRednet then
      switch.register(id, function(senderId, pkt, proto)
        enterCtx()
        local r = origHandle(senderId, pkt, proto)
        exitCtx()
        return r
      end)
    end
    rawBus.register(id, function(side, ch, repCh, env, dist)
      enterCtx()
      local r = origModem(side, ch, repCh, env, dist)
      exitCtx()
      return r
    end)
    return {
      net = n,
      vfs = vfs,
      notify = notify,
      run = function(fn)
        enterCtx()
        local ok, a, b = pcall(fn)
        exitCtx()
        if not ok then error(a) end
        return a, b
      end,
    }
  end

  local n1 = makeNode(1, "Jose", { distance = 12 })
  -- Pre-existing message on Node 1 BEFORE Node 2 boots
  n1.run(function() n1.net.sendMessage("#general", "Mensaje previo al arranque") end)
  drainAll()

  -- Node 2 boots and sends hello -> instant discovery + hello_ack + history auto-sync!
  local n2 = makeNode(2, "AeroPilot", { distance = 12 })
  n2.run(function() n2.net.broadcastPresence("hello") end)
  drainAll()
  assertEq(n2.net.onlinePeerCount(), 1, "Node 2 auto-connected to Node 1")
  assertEq(n1.net.onlinePeerCount(), 1, "Node 1 auto-connected to Node 2")
  assertEq(n2.net.connectionState(), "connected", "Node 2 connectionState == connected")
  assertTrue(string.find(n2.net.autoConnectSummary(), "ONLINE: 1 peer", 1, true) ~= nil, "autoConnectSummary shows ONLINE")

  local synced2 = nonSysMsgs(n2.net.getMessages("#general"))
  assertEq(#synced2, 1, "Node 2 auto-synced recent #general message on connect")
  assertEq(synced2[1].text, "Mensaje previo al arranque", "Synced text intact")

  -- Reboot Node 2: Node 1 ALREADY knows Node 2, must still reply with hello_ack immediately!
  local n2b = makeNode(2, "AeroPilot", { distance = 12 })
  n2b.run(function() n2b.net.broadcastPresence("hello") end)
  drainAll()
  assertEq(n2b.net.onlinePeerCount(), 1, "Rebooted Node 2 immediately re-discovered Node 1 via hello_ack")
  n2 = n2b

  -- Channel message over BOTH transports must be delivered EXACTLY ONCE (dedup)!
  n1.run(function() n1.net.sendMessage("#general", "Hola desde nodo 1!") end)
  drainAll()
  local chMsgs = nonSysMsgs(n2.net.getMessages("#general"))
  assertEq(#chMsgs, 2, "Dual-transport #general deduped to exact count (sync + live)")
  assertEq(chMsgs[2].text, "Hola desde nodo 1!", "Channel text intact")

  -- Private DM + ACK
  n1.run(function() n1.net.sendMessage("@2", "Mensaje privado") end)
  drainAll()
  local dm2 = nonSysMsgs(n2.net.getMessages("@1"))
  assertEq(#dm2, 1, "Node 2 received DM exactly once")
  local dm1 = nonSysMsgs(n1.net.getMessages("@2"))
  assertTrue(dm1[1].ack == true, "Node 1 DM received ACK [OK]")

  -- Buzz notification
  n2.run(function() n2.net.sendBuzz("@1") end)
  drainAll()
  assertTrue(#n1.notify.history >= 1, "Node 1 received Buzz toast")

  -- File transfer offer -> accept -> save
  n1.run(function()
    local f = n1.vfs.open("/flight.lua", "w")
    f.write("return 'cleared for takeoff'")
    f.close()
    local ok = n1.net.offerFile(2, "/flight.lua")
    assertTrue(ok == true, "File offer sent")
  end)
  drainAll()
  assertEq(#n2.net.pendingOffers, 1, "Node 2 has pending file offer")
  local offerId = n2.net.pendingOffers[1].offerId
  n2.run(function() n2.net.respondFileOffer(offerId, true) end)
  drainAll()
  assertTrue(n2.vfs.exists("/floatos/downloads/flight.lua"), "File saved to /floatos/downloads/flight.lua")
  local rf = n2.vfs.open("/floatos/downloads/flight.lua", "r")
  assertEq(rf.readAll(), "return 'cleared for takeoff'", "Transferred file content matches")
  rf.close()

  -- Raw modem_message-ONLY path (rednet completely silent!)
  local n3 = makeNode(3, "RawA", { disableRednet = true, distance = 15 })
  local n4 = makeNode(4, "RawB", { disableRednet = true, distance = 15 })
  n3.run(function() n3.net.broadcastPresence("hello") end)
  drainAll()
  assertEq(n3.net.peers[4] and n3.net.peers[4].distance, 15, "Raw modem_message peer distance captured")
  assertEq(n4.net.peers[3] and n4.net.peers[3].online, true, "Raw-only node auto-connected without rednet")

  print("  PASS (auto-connect, reboot hello_ack, sync, dual-transport dedup, raw-only modem, DM ACK, buzz, file transfer)")
end

print("\n=== TEST 6: Strict CC:Tweaked _ENV require sandbox (startup.lua -> boot.lua -> kernel.lua) ===")
do
  local vfs = makeVFS()
  -- Copy FloatOS files into VFS so cc.require-like loader reads them from VFS
  local manifestRaw = readHostFile("manifest.json")
  local block = manifestRaw:match('"files"%s*:%s*%[(.-)%]')
  for item in block:gmatch('"([^"]+)"') do
    local body = assert(readHostFile(item), "Missing file: " .. item)
    local wf = vfs.open("/" .. item, "w")
    wf.write(body)
    wf.close()
  end

  local mon = makeDisplay(57, 24, true, "bottom")
  local evs = {}
  -- 5 splash steps emit timers; then exit kernel immediately with F12
  for i = 1, 5 do evs[#evs + 1] = { "timer", 1 } end
  evs[#evs + 1] = { "key", _G.keys.f12 }
  installMockGlobals({ fs = vfs, mon = mon, eventQueue = evs })

  -- Strict CC:Tweaked _G: require & package are NOT present in _G!
  local savedGlobalRequire = _G.require
  local savedGlobalPackage = _G.package
  local strictG = setmetatable({
    dofile = function(path)
      local rf = vfs.open(path, "r")
      assertTrue(rf ~= nil, "strict dofile missing: " .. tostring(path))
      local src = rf.readAll()
      rf.close()
      local chunk = assert(load(src, path, "t", strictG))
      return chunk()
    end,
    require = nil,
    package = nil,
  }, { __index = function(_, k)
    if k == "require" or k == "package" then return nil end
    return _G[k]
  end })

  -- Build per-program env with require/package ONLY inside startup.lua's env (like cc.require.make)
  local loadedMods = {}
  local progPkg = { path = "/?.lua;/?/init.lua", loaded = loadedMods }
  local progEnv
  local function progRequire(name)
    if loadedMods[name] ~= nil then return loadedMods[name] end
    local rel = "/" .. name:gsub("%.", "/") .. ".lua"
    local rf = vfs.open(rel, "r")
    if not rf then error("module '" .. name .. "' not found (" .. rel .. ")", 2) end
    local src = rf.readAll()
    rf.close()
    -- Real CC:Tweaked cc.require calls loadfile(sPath, nil, env), passing progEnv!
    local fn = assert(load(src, rel, "t", progEnv))
    local res = fn(name)
    if res == nil then res = true end
    loadedMods[name] = res
    return res
  end
  progEnv = setmetatable({
    require = progRequire,
    package = progPkg,
    dofile = strictG.dofile,
  }, { __index = strictG })

  local startupRF = assert(vfs.open("/startup.lua", "r"))
  local startupSrc = startupRF.readAll()
  startupRF.close()
  local startupFn = assert(load(startupSrc, "/startup.lua", "t", progEnv))
  startupFn()

  -- Restore LuaJIT globals
  _G.require = savedGlobalRequire
  _G.package = savedGlobalPackage

  assertTrue(mon.blitCount > 0, "Strict startup.lua -> boot.lua -> kernel.lua rendered to bottom monitor")
  print("  PASS (startup.lua boots cleanly with require/package ONLY in _ENV, rendered " .. mon.blitCount .. " blit rows)")
end

print("\n=== TEST 7: FloatWeb Browser & HTML Engine ===")
do
  reloadFloatOSModules()
  local vfs = makeVFS()
  local lastReq = nil
  local mockHttp = {
    get = function() return nil end,
    request = function(opts)
      lastReq = (type(opts) == "table") and opts.url or opts
      return true
    end,
  }
  installMockGlobals({ fs = vfs, http = mockHttp })
  local html = require("floatos.lib.html")
  local config = require("floatos.lib.config")
  local theme = require("floatos.lib.theme")
  local compositor = require("floatos.lib.compositor")
  local notifyLib = require("floatos.lib.notify")
  local netLib = require("floatos.lib.net")
  local oskLib = require("floatos.lib.osk")
  local wmLib = require("floatos.lib.wm")
  local registry = require("floatos.apps.registry")

  -- 1. UTF-8 Spanish sanitization (using escapes so source stays 7-bit ASCII)
  local utf8Sample = "Aeron\195\161utica espa\195\177ola \226\128\148 \194\161Hola!"
  assertEq(html.sanitize(utf8Sample), "Aeronautica espanola - !Hola!", "html.sanitize UTF-8 Spanish")

  -- 2. URL resolution incl. DDG redirect
  assertEq(html.resolveUrl("https://example.com/a/b.html", "c.html"), "https://example.com/a/c.html", "relative URL")
  assertEq(html.resolveUrl("https://example.com/a/b.html", "/root"), "https://example.com/root", "root-relative URL")
  assertEq(html.resolveUrl("https://lite.duckduckgo.com/lite/", "//duckduckgo.com/l/?uddg=https%3A%2F%2Ftweaked.cc%2F"), "https://tweaked.cc/", "DDG uddg unwrap")

  -- 3. FloatWeb async navigation, link tap, back, bookmark, save raw .lua
  config.load()
  local disp = makeDisplay(64, 28, true, "bottom")
  local roles = theme.apply(disp, "midnight")
  local comp = compositor.new(disp)
  local notify = notifyLib.new()
  local net = netLib.new(config, notify)
  local osk = oskLib.new()
  local sys = {
    config = config, theme = theme, roles = roles, display = disp,
    monitorSide = "bottom", isMonitor = true, comp = comp, notify = notify,
    net = net, osk = osk, registry = registry, startedAt = 0,
    requestRedraw = function() end,
    applyTheme = function(t) roles = theme.apply(disp, t) end,
    setDisplay = function() end,
    launchApp = function(id, args) return sys.wm.open(registry.get(id), args) end,
  }
  sys.wm = wmLib.new(sys)

  local win = sys.wm.open(registry.get("browser"), {})
  assertTrue(win.errorMsg == nil, "FloatWeb init ok")
  sys.wm.drawAll(comp, roles)
  comp.flush(true)
  assertEq(win.state.url, "float://home", "Starts at float://home")

  -- Navigate to HTML page 1
  win.app.onOpenArgs(win, { url = "https://example.com/index.html" }, sys)
  assertEq(lastReq, "https://example.com/index.html", "Async http.request issued")
  local page1Html = "<html><head><title>Aero Hub</title></head><body><h1>Bienvenido</h1><p>Sistema operativo flotante</p><a href='/script.lua'>Descargar Script</a></body></html>"
  win.app.onBackgroundEvent(win, {
    type = "http_success",
    url = "https://example.com/index.html",
    handle = {
      getResponseHeaders = function() return { ["Content-Type"] = "text/html; charset=utf-8" } end,
      readAll = function() return page1Html end,
      close = function() end,
    },
  }, sys)
  assertEq(win.state.pageTitle, "Aero Hub", "Parsed HTML title")
  sys.wm.drawAll(comp, roles)
  comp.flush(true)

  -- Find clickable link in hit map and tap it
  local linkHit = nil
  for _, it in ipairs(win.hm.items) do
    if it.id == "web_link" then linkHit = it; break end
  end
  assertTrue(linkHit ~= nil, "Clickable link registered in HitMap")
  win.app.onEvent(win, { type = "touch", hit = linkHit }, sys)
  assertEq(lastReq, "https://example.com/script.lua", "Link tap navigated to /script.lua")

  -- Complete raw .lua download and save
  win.app.onBackgroundEvent(win, {
    type = "http_success",
    url = "https://example.com/script.lua",
    handle = {
      getResponseHeaders = function() return { ["Content-Type"] = "text/plain" } end,
      readAll = function() return "print('hello web')\n" end,
      close = function() end,
    },
  }, sys)
  assertTrue(win.state.isPlain == true, "Detected raw Lua plaintext")
  win.app.onEvent(win, { type = "touch", hit = { id = "web_bm" } }, sys)
  win.app.onEvent(win, { type = "touch", hit = { id = "web_save" } }, sys)
  assertTrue(vfs.exists("/floatos/downloads/script.lua"), "Saved raw script to /floatos/downloads/script.lua")

  -- Back button returns to page 1
  win.app.onEvent(win, { type = "touch", hit = { id = "web_back" } }, sys)
  assertEq(win.state.url, "https://example.com/index.html", "Back button returned to index.html")

  -- Verify DDG failure auto-falls back to Wikipedia ES
  win.app.onOpenArgs(win, { url = "create aeronautics" }, sys)
  assertTrue(string.find(lastReq or "", "duckduckgo.com", 1, true) ~= nil, "Search uses DDG Lite first")
  win.app.onBackgroundEvent(win, { type = "http_failure", url = lastReq, err = "429" }, sys)
  assertTrue(string.find(lastReq or "", "es.wikipedia.org/w/api.php", 1, true) ~= nil, "Auto-fallback to Wikipedia ES on DDG failure")
  win.app.onBackgroundEvent(win, {
    type = "http_success",
    url = lastReq,
    handle = {
      getResponseHeaders = function() return { ["Content-Type"] = "application/json" } end,
      readAll = function() return '["create",["Minecraft"],["Juego"],["https://es.wikipedia.org/wiki/Minecraft"]]' end,
      close = function() end,
    },
  }, sys)
  assertTrue(win.errorMsg == nil, "Wikipedia fallback parsed cleanly")
  sys.wm.drawAll(comp, roles)
  comp.flush(true)

  print("  PASS (sanitize, resolveUrl, async HTTP, links, back, bookmark, save, Wiki fallback)")
end

print("\n=== TEST 8: FloatPrint Book Printer (pagination, tray-full pause & resume) ===")
do
  reloadFloatOSModules()
  local vfs = makeVFS()
  installMockGlobals({ fs = vfs })
  local config = require("floatos.lib.config")
  local theme = require("floatos.lib.theme")
  local compositor = require("floatos.lib.compositor")
  local notifyLib = require("floatos.lib.notify")
  local netLib = require("floatos.lib.net")
  local oskLib = require("floatos.lib.osk")
  local wmLib = require("floatos.lib.wm")
  local registry = require("floatos.apps.registry")

  local printedPages = {}
  local trayCount = 0
  local mockPrinter = {
    getInkLevel = function() return 64 end,
    getPaperLevel = function() return 64 end,
    getPageSize = function() return 25, 21 end,
    newPage = function()
      if trayCount >= 6 then return false end
      printedPages[#printedPages + 1] = { title = "", lines = {} }
      return true
    end,
    setPageTitle = function(t) printedPages[#printedPages].title = t end,
    setCursorPos = function() end,
    write = function(s)
      local pg = printedPages[#printedPages]
      pg.lines[#pg.lines + 1] = s
    end,
    endPage = function()
      trayCount = trayCount + 1
      return true
    end,
  }
  local oldGetNames, oldGetType, oldWrap = _G.peripheral.getNames, _G.peripheral.getType, _G.peripheral.wrap
  _G.peripheral.getNames = function() return { "bottom", "left", "right", "back" } end
  _G.peripheral.getType = function(side)
    if side == "back" then return "printer" end
    return oldGetType(side)
  end
  _G.peripheral.wrap = function(side)
    if side == "back" then return mockPrinter end
    return oldWrap(side)
  end

  config.load()
  local disp = makeDisplay(64, 28, true, "bottom")
  local roles = theme.apply(disp, "midnight")
  local comp = compositor.new(disp)
  local notify = notifyLib.new()
  local net = netLib.new(config, notify)
  local osk = oskLib.new()
  local sys = {
    config = config, theme = theme, roles = roles, display = disp,
    monitorSide = "bottom", isMonitor = true, comp = comp, notify = notify,
    net = net, osk = osk, registry = registry, startedAt = 0,
    requestRedraw = function() end,
    applyTheme = function(t) roles = theme.apply(disp, t) end,
    setDisplay = function() end,
    launchApp = function(id, args) return sys.wm.open(registry.get(id), args) end,
  }
  sys.wm = wmLib.new(sys)

  -- Build a 10-page document (each page holds ~19 body lines at 25x21)
  local bodyLines = {}
  for i = 1, 180 do bodyLines[i] = "Line " .. tostring(i) end
  local win = sys.wm.open(registry.get("printer"), {
    title = "Manual Aero",
    text = table.concat(bodyLines, "\n"),
  })
  assertTrue(win.errorMsg == nil, "FloatPrint init ok")
  assertEq(#win.state.pages, 10, "Paginated into exactly 10 pages")

  -- Print -> should print 6 pages, then pause at page 7 due to tray limit!
  win.app.onEvent(win, { type = "touch", hit = { id = "pr_print" } }, sys)
  assertEq(#printedPages, 6, "Printed first 6 pages before tray full")
  assertTrue(win.state.paused == true, "Paused cleanly when tray full")
  assertEq(win.state.nextPage, 7, "Saved resume cursor at page 7")

  -- Empty tray and tap Continue -> finishes pages 7..10!
  trayCount = 0
  win.app.onEvent(win, { type = "touch", hit = { id = "pr_cont" } }, sys)
  assertEq(#printedPages, 10, "Resumed and finished all 10 pages")
  assertTrue(win.state.paused == false, "Not paused after completion")
  assertEq(printedPages[1].title, "Manual Aero", "Page title set correctly")

  sys.wm.drawAll(comp, roles)
  comp.flush(true)
  assertTrue(win.errorMsg == nil, "FloatPrint draw ok")

  _G.peripheral.getNames, _G.peripheral.getType, _G.peripheral.wrap = oldGetNames, oldGetType, oldWrap
  print("  PASS (auto-detect printer, 10-page pagination, tray-full pause at pg 7, resume to 10/10)")
end

print("\n=== TEST 9: FloatTube YouTube Video (Teletext) + Speaker DFPWM Audio ===")
do
  reloadFloatOSModules()
  local vfs = makeVFS()
  local lastReq = nil
  local lastBin = nil
  local mockHttp = {
    get = function() return nil end,
    request = function(opts)
      lastReq = (type(opts) == "table") and opts.url or opts
      lastBin = (type(opts) == "table") and opts.binary or false
      return true
    end,
  }
  installMockGlobals({ fs = vfs, http = mockHttp })

  -- Minimal JSON parser for FloatTube unit test
  _G.textutils.unserializeJSON = function(s)
    -- Use tiny Lua table conversion for test JSON payloads
    if s:find('"results"', 1, true) then
      return { results = { { id = "abc123", title = "Minecraft Song", channel = "Noteblock", duration = "2:30", url = "https://www.youtube.com/watch?v=abc123" } } }
    elseif s:find('"jobId"', 1, true) then
      return { jobId = "job1", status = "ready", progress = 100, title = "Minecraft Song", fps = 8, totalFrames = 2, audioChunks = 1 }
    elseif s:find('"frames"', 1, true) then
      return {
        start = 0,
        eof = true,
        frames = {
          {
            t = { string.rep("O", 20), string.rep("@", 20) },
            f = { string.rep("9", 20), string.rep("0", 20) },
            b = { string.rep("f", 20), string.rep("b", 20) },
          },
          {
            t = { string.rep("A", 20), string.rep("_", 20) },
            f = { string.rep("e", 20), string.rep("4", 20) },
            b = { string.rep("f", 20), string.rep("f", 20) },
          },
        },
      }
    end
    return nil
  end

  local audioCalls = 0
  local mockSpeaker = {
    playAudio = function(pcm, vol)
      audioCalls = audioCalls + 1
      return true
    end,
    stop = function() end,
  }
  local oldWrap = _G.peripheral.wrap
  _G.peripheral.wrap = function(side)
    if side == "right" then return mockSpeaker end
    return oldWrap(side)
  end

  -- Mock cc.audio.dfpwm
  package.loaded["cc.audio.dfpwm"] = {
    make_decoder = function()
      return function(bytes) return { 1, -1, 0, 2 } end
    end,
  }

  local config = require("floatos.lib.config")
  local theme = require("floatos.lib.theme")
  local compositor = require("floatos.lib.compositor")
  local notifyLib = require("floatos.lib.notify")
  local netLib = require("floatos.lib.net")
  local oskLib = require("floatos.lib.osk")
  local wmLib = require("floatos.lib.wm")
  local registry = require("floatos.apps.registry")

  config.load()
  local disp = makeDisplay(64, 28, true, "bottom")
  local roles = theme.apply(disp, "midnight")
  local comp = compositor.new(disp)
  local notify = notifyLib.new()
  local net = netLib.new(config, notify)
  local osk = oskLib.new()
  local sys = {
    config = config, theme = theme, roles = roles, display = disp,
    monitorSide = "bottom", isMonitor = true, comp = comp, notify = notify,
    net = net, osk = osk, registry = registry, startedAt = 0,
    requestRedraw = function() end,
    applyTheme = function(t) roles = theme.apply(disp, t) end,
    setDisplay = function() end,
    launchApp = function(id, args) return sys.wm.open(registry.get(id), args) end,
  }
  sys.wm = wmLib.new(sys)

  local win = sys.wm.open(registry.get("youtube"), {})
  assertTrue(win.errorMsg == nil, "FloatTube init ok")

  -- Search YouTube
  win.state.query = "minecraft music"
  win.app.onEvent(win, { type = "touch", hit = { id = "yt_go" } }, sys)
  assertTrue(string.find(lastReq or "", "/api/search", 1, true) ~= nil, "Issued /api/search")
  win.app.onBackgroundEvent(win, {
    type = "http_success",
    url = lastReq,
    handle = { readAll = function() return '{"results":[]}' end, close = function() end },
  }, sys)
  assertEq(#win.state.results, 1, "Search results populated")

  -- Pick result -> prepare -> ready
  local resUrl = win.state.results[1].url
  win.app.onEvent(win, { type = "touch", hit = { id = "yt_pick", data = { url = resUrl } } }, sys)
  assertTrue(string.find(lastReq or "", "/api/prepare", 1, true) ~= nil, "Issued /api/prepare")
  win.app.onBackgroundEvent(win, {
    type = "http_success",
    url = lastReq,
    handle = { readAll = function() return '{"jobId":"job1"}' end, close = function() end },
  }, sys)
  assertTrue(win.state.playing == true, "Playback started on ready status")

  -- Deliver frame batch + binary DFPWM audio chunk
  local fUrl = win.state.pending.frames
  local aUrl = win.state.pending.audio
  assertTrue(fUrl ~= nil and aUrl ~= nil, "Prefetched both frames and audio")
  win.app.onBackgroundEvent(win, {
    type = "http_success",
    url = fUrl,
    handle = { readAll = function() return '{"frames":[]}' end, close = function() end },
  }, sys)
  win.app.onBackgroundEvent(win, {
    type = "http_success",
    url = aUrl,
    handle = { readAll = function() return string.rep("\85", 200) end, close = function() end },
  }, sys)
  assertTrue(audioCalls >= 1, "Speaker playAudio invoked with decoded DFPWM PCM")

  -- Advance frame timer & blit teletext mosaic with strict blit assertions
  win.state.frameTimer = 777
  win.app.onBackgroundEvent(win, { type = "app_timer", timerId = 777 }, sys)
  assertTrue(win.state.currentFrame ~= nil, "Current teletext frame decoded")
  sys.wm.drawAll(comp, roles)
  comp.flush(true)
  assertTrue(win.errorMsg == nil, "FloatTube draw Teletext frame ok")

  -- Direct .dfpwm standalone mode
  win.app.onEvent(win, { type = "touch", hit = { id = "yt_stop" } }, sys)
  win.state.query = "https://example.com/song.dfpwm"
  win.app.onEvent(win, { type = "touch", hit = { id = "yt_go" } }, sys)
  assertTrue(lastBin == true, "Direct .dfpwm requested with binary=true")
  win.app.onBackgroundEvent(win, {
    type = "http_success",
    url = lastReq,
    handle = { readAll = function() return string.rep("\170", 100) end, close = function() end },
  }, sys)
  assertTrue(win.state.directMode == true and audioCalls >= 2, "Direct .dfpwm played to speaker")
  sys.wm.drawAll(comp, roles)
  comp.flush(true)

  _G.peripheral.wrap = oldWrap
  package.loaded["cc.audio.dfpwm"] = nil
  print("  PASS (search, prepare, teletext blit, DFPWM speaker audio, direct .dfpwm mode)")
end

print("\n=== TEST 10: Create Aeronautics Linked Typewriter (key -> char, Shift, dedup, OSK mute) ===")
do
  reloadFloatOSModules()
  local vfs = makeVFS()
  installMockGlobals({ fs = vfs })

  local pressed = {}
  local mockTW = {
    getPressedKeyCodes = function()
      local out = {}
      for _, v in ipairs(pressed) do out[#out + 1] = v end
      return out
    end,
  }
  local oldGetNames, oldGetType, oldWrap = _G.peripheral.getNames, _G.peripheral.getType, _G.peripheral.wrap
  _G.peripheral.getNames = function() return { "bottom", "left", "right", "top" } end
  _G.peripheral.getType = function(side)
    if side == "top" then return "linked_typewriter" end
    return oldGetType(side)
  end
  _G.peripheral.wrap = function(side)
    if side == "top" then return mockTW end
    return oldWrap(side)
  end

  local twLib = require("floatos.lib.typewriter")
  local oskLib = require("floatos.lib.osk")
  local tw = twLib.new()
  assertTrue(tw.hasTypewriter() == true, "Detected linked_typewriter on top")
  assertEq(tw.primarySide(), "top", "Primary typewriter side is top")

  -- 1. Held lowercase letter 'h' (72) within same 80ms window
  local fixedMs = 1700000000000
  local savedEpoch = _G.os.epoch
  _G.os.epoch = function() return fixedMs end
  pressed = { 72 }
  local k, ch = tw.onKey(72)
  assertEq(k, 72, "Key h preserved")
  assertEq(ch, "h", "Synthesized lowercase 'h'")
  fixedMs = fixedMs + 20 -- 20ms later, still within 80ms suppress window
  assertTrue(tw.onRealChar("h") == false, "Suppressed duplicate real 'h' within window")
  _G.os.epoch = savedEpoch
  pressed = {}
  tw.onKeyUp(72)

  -- 2. Shift + 'i' (340 + 73) -> 'I'
  tw.onKey(340)
  pressed = { 340, 73 }
  _, ch = tw.onKey(73)
  assertEq(ch, "I", "Shift + i synthesized uppercase 'I'")
  pressed = { 340 }
  tw.onKeyUp(73)

  -- 3. Shift + '1' (340 + 49) -> '!'
  pressed = { 340, 49 }
  _, ch = tw.onKey(49)
  assertEq(ch, "!", "Shift + 1 synthesized '!'")
  pressed = {}
  tw.onKeyUp(49)
  tw.onKeyUp(340)

  -- 4. numPadEnter (335) normalized to enter (257)
  local nk = tw.onKey(335)
  assertEq(nk, 257, "numPadEnter normalized to enter")

  -- 5. Ultra-fast tap (not in getPressedKeyCodes, no real char follows) -> deferred timer emits char
  local origStartTimer = _G.os.startTimer
  _G.os.startTimer = function() return 991 end
  pressed = {}
  _, ch = tw.onKey(65) -- 'a'
  assertTrue(ch == nil, "Deferred fast tap returns nil immediately")
  local deferred = tw.onTimer(991)
  assertEq(deferred, "a", "Deferred timer emitted 'a'")

  -- 6. Normal Computer GUI typing (key followed by real 'char') -> cancels deferred, NO duplicate!
  _G.os.startTimer = function() return 992 end
  _, ch = tw.onKey(66) -- 'b'
  assertTrue(ch == nil, "GUI key deferred")
  assertTrue(tw.onRealChar("b") == true, "Real GUI char allowed through")
  assertTrue(tw.onTimer(992) == nil, "Deferred synth cancelled after real GUI char")
  _G.os.startTimer = origStartTimer

  -- 7. OSK auto-suppress when Linked Typewriter connected & oskMuted=true
  local osk = oskLib.new()
  osk.setAutoSuppress(function() return tw.hasTypewriter() and tw.oskMuted end)
  assertTrue(osk.open({ label = "Msg" }) == false, "OSK muted while typewriter active")
  assertTrue(osk.visible == false, "OSK stayed hidden")
  tw.oskMuted = false
  assertTrue(osk.open({ label = "Msg" }) == true, "OSK opens when user unmutes [TW]")
  assertTrue(osk.visible == true, "OSK visible after unmute")

  -- 8. Verify FloatOS kernel boots and renders [TW] badge with linked_typewriter attached
  local mon = makeDisplay(64, 28, true, "bottom")
  installMockGlobals({
    fs = vfs,
    mon = mon,
    eventQueue = {
      { "key", _G.keys.f12 },
    },
  })
  local tGetType, tWrap = _G.peripheral.getType, _G.peripheral.wrap
  _G.peripheral.getNames = function() return { "bottom", "left", "right", "top" } end
  _G.peripheral.getType = function(side)
    if side == "top" then return "linked_typewriter" end
    return tGetType(side)
  end
  _G.peripheral.wrap = function(side)
    if side == "top" then return mockTW end
    return tWrap(side)
  end
  reloadFloatOSModules()
  local kernel = require("floatos.kernel")
  kernel.run()
  local foundTW = false
  for y = 1, 2 do
    if mon.rows[y] and mon.rows[y].txt:find("TW", 1, true) then
      foundTW = true
      break
    end
  end
  assertTrue(foundTW, "Top bar displayed [TW] Linked Typewriter pill")

  _G.peripheral.getNames, _G.peripheral.getType, _G.peripheral.wrap = oldGetNames, oldGetType, oldWrap
  print("  PASS (linked_typewriter detect, Shift/symbol synth, numPadEnter, dedup, OSK mute, [TW] badge)")
end

print("\nALL FLOATOS TESTS PASSED SUCCESSFULLY!")

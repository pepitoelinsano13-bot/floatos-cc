-- FloatOS Single-Command Installer & OTA Updater for CC: Tweaked
-- Usage:
--   wget run https://raw.githubusercontent.com/pepitoelinsano13-bot/floatos-cc/main/install.lua
--   wget run https://raw.githubusercontent.com/pepitoelinsano13-bot/floatos-cc/main/install.lua --update

local REPO_OWNER = "pepitoelinsano13-bot"
local REPO_NAME  = "floatos-cc"
local BRANCH     = "main"
local RAW_BASE   = "https://raw.githubusercontent.com/" .. REPO_OWNER .. "/" .. REPO_NAME .. "/" .. BRANCH .. "/"

local args = { ... }
local isUpdate = false
for _, a in ipairs(args) do
  if a == "--update" then isUpdate = true end
end

local displays = { term.native() }
if peripheral and peripheral.getType and peripheral.getType("bottom") == "monitor" then
  local mon = peripheral.wrap("bottom")
  if mon then
    if mon.setTextScale then pcall(mon.setTextScale, 0.5) end
    displays[#displays + 1] = mon
  end
end

local function clearAll()
  for _, d in ipairs(displays) do
    d.setBackgroundColor(colors.black)
    d.setTextColor(colors.white)
    d.clear()
    d.setCursorPos(1, 1)
  end
end

local function drawUI(status, pct, sub)
  for _, d in ipairs(displays) do
    local w, h = d.getSize()
    d.setBackgroundColor(colors.black)
    d.clear()
    local bx = math.max(1, math.floor((w - math.min(w - 2, 42)) / 2) + 1)
    local bw = math.min(w - 2, 42)
    local by = math.max(1, math.floor(h / 2) - 3)

    d.setCursorPos(bx, by)
    d.setTextColor(colors.cyan)
    d.write(isUpdate and "FloatOS OTA Updater" or "FloatOS Installer")

    d.setCursorPos(bx, by + 2)
    d.setTextColor(colors.white)
    d.write(string.sub(tostring(status or ""), 1, bw))

    -- Progress bar
    local barW = math.max(10, bw - 2)
    local filled = math.floor(barW * math.max(0, math.min(1, pct or 0)) + 0.5)
    d.setCursorPos(bx, by + 4)
    d.setBackgroundColor(colors.gray)
    d.write(string.rep(" ", barW))
    if filled > 0 then
      d.setCursorPos(bx, by + 4)
      d.setBackgroundColor(colors.cyan)
      d.write(string.rep(" ", filled))
    end
    d.setBackgroundColor(colors.black)

    d.setCursorPos(bx, by + 6)
    d.setTextColor(colors.lightGray)
    d.write(string.sub(tostring(sub or ""), 1, bw))
  end
end

local function cacheBust()
  local t = os.epoch and os.epoch("utc") or math.floor((os.clock and os.clock() or 0) * 1000)
  return "?t=" .. tostring(t)
end

local function fetch(url, retries)
  retries = retries or 3
  local lastErr = "unknown"
  for attempt = 1, retries do
    local ok, resp = pcall(http.get, url .. cacheBust())
    if ok and resp then
      local body = resp.readAll()
      resp.close()
      if body and #body > 0 then
        return body, nil
      end
      lastErr = "empty response"
    else
      lastErr = tostring(resp or "http error")
    end
    if attempt < retries and sleep then
      sleep(0.4)
    end
  end
  return nil, lastErr
end

local function parseManifest(raw)
  if textutils and textutils.unserializeJSON then
    local ok, obj = pcall(textutils.unserializeJSON, raw)
    if ok and type(obj) == "table" and type(obj.files) == "table" then
      return obj
    end
  end
  -- Minimal fallback parser for {"files": ["a", "b"]}
  local files = {}
  local block = string.match(raw, '"files"%s*:%s*%[(.-)%]')
  if block then
    for item in string.gmatch(block, '"([^"]+)"') do
      files[#files + 1] = item
    end
  end
  if #files > 0 then
    local ver = string.match(raw, '"version"%s*:%s*"([^"]+)"') or "1.0.0"
    return { version = ver, files = files }
  end
  return nil
end

local function ensureParent(path)
  local dir = fs.getDir(path)
  if dir and dir ~= "" and not fs.exists(dir) then
    fs.makeDir(dir)
  end
end

if not http or not http.get then
  clearAll()
  print("ERROR: HTTP API is disabled in CC: Tweaked config.")
  print("Enable http.enabled = true in computercraft-server.toml")
  return
end

local free = fs.getFreeSpace and fs.getFreeSpace("/") or 999999
if free < 120000 then
  clearAll()
  print("ERROR: Not enough disk space. Free: " .. tostring(free) .. " bytes")
  return
end

local function resolveRawBase()
  local apiUrl = "https://api.github.com/repos/" .. REPO_OWNER .. "/" .. REPO_NAME .. "/commits/" .. BRANCH
  local ok, resp = pcall(http.get, apiUrl, { ["User-Agent"] = "FloatOS-Installer" })
  if ok and resp then
    local body = resp.readAll()
    resp.close()
    local sha = body and string.match(body, '"sha"%s*:%s*"([0-9a-fA-F]+)"')
    if sha and #sha == 40 then
      return "https://raw.githubusercontent.com/" .. REPO_OWNER .. "/" .. REPO_NAME .. "/" .. sha .. "/", sha
    end
  end
  return RAW_BASE, BRANCH
end

drawUI("Resolving latest version...", 0.03, REPO_OWNER .. "/" .. REPO_NAME)
local resolvedBase, resolvedRef = resolveRawBase()
RAW_BASE = resolvedBase

drawUI("Fetching manifest.json...", 0.05, "ref: " .. string.sub(tostring(resolvedRef), 1, 10))
local rawManifest, mErr = fetch(RAW_BASE .. "manifest.json", 3)
if not rawManifest then
  clearAll()
  print("ERROR: Failed to fetch manifest.json: " .. tostring(mErr))
  return
end

local manifest = parseManifest(rawManifest)
if not manifest or #manifest.files == 0 then
  clearAll()
  print("ERROR: Invalid manifest.json")
  return
end

-- Backup existing non-FloatOS startup.lua
if not isUpdate and fs.exists("/startup.lua") and not fs.isDir("/startup.lua") then
  local f = fs.open("/startup.lua", "r")
  local old = f and f.readAll() or ""
  if f then f.close() end
  if not string.find(old, "FloatOS", 1, true) and not fs.exists("/startup.lua.bak") then
    fs.copy("/startup.lua", "/startup.lua.bak")
  end
end

local total = #manifest.files
for i, relPath in ipairs(manifest.files) do
  local skipData = (isUpdate and string.sub(relPath, 1, 13) == "floatos/data/")
  if not skipData then
    local pct = 0.08 + (i / total) * 0.88
    drawUI("Downloading (" .. i .. "/" .. total .. ")", pct, relPath)
    local content, err = fetch(RAW_BASE .. relPath, 3)
    if not content then
      clearAll()
      print("ERROR downloading " .. relPath .. ": " .. tostring(err))
      return
    end
    local dest = "/" .. relPath
    ensureParent(dest)
    local f = fs.open(dest, "w")
    if not f then
      clearAll()
      print("ERROR writing " .. dest)
      return
    end
    f.write(content)
    f.close()
  end
end

drawUI("FloatOS v" .. tostring(manifest.version) .. " installed!", 1.0, "Rebooting in 3s (press key now)...")

local timerId = os.startTimer(3)
while true do
  local ev, p1 = os.pullEvent()
  if (ev == "timer" and p1 == timerId) or ev == "key" or ev == "monitor_touch" then
    break
  end
end

if os.reboot then os.reboot() end

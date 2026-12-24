-- FloatOS persistent configuration manager
-- Stores settings in /floatos/data/config.cfg

local config = {}

local CONFIG_PATH = "/floatos/data/config.cfg"
local state = nil

local function defaultConfig()
  local id = os.getComputerID and os.getComputerID() or 0
  local label = (os.getComputerLabel and os.getComputerLabel()) or ("Float-" .. tostring(id))
  return {
    theme = "midnight",
    monitorSide = "bottom",
    textScale = 0.5,
    username = "User-" .. tostring(id),
    hostname = label,
    avatarColor = colors.cyan,
    status = "online",
    wallpaper = "grid",
    soundAlerts = true,
    clockFormat = "24h",
    version = "1.4.0",
    tubeServer = "http://127.0.0.1:8765",
    repoOwner = "pepitoelinsano13-bot",
    repoName = "floatos-cc",
    repoBranch = "main",
  }
end

local function ensureDir(path)
  local dir = fs.getDir(path)
  if dir and dir ~= "" and not fs.exists(dir) then
    fs.makeDir(dir)
  end
end

function config.load()
  local defaults = defaultConfig()
  state = {}
  for k, v in pairs(defaults) do
    state[k] = v
  end
  if fs.exists(CONFIG_PATH) and not fs.isDir(CONFIG_PATH) then
    local f = fs.open(CONFIG_PATH, "r")
    if f then
      local raw = f.readAll()
      f.close()
      if raw and #raw > 0 then
        local ok, parsed = pcall(textutils.unserialize, raw)
        if ok and type(parsed) == "table" then
          for k, v in pairs(parsed) do
            if v ~= nil then
              state[k] = v
            end
          end
        end
      end
    end
  end
  return state
end

function config.save()
  if not state then config.load() end
  ensureDir(CONFIG_PATH)
  local ok, serialized = pcall(textutils.serialize, state)
  if not ok or not serialized then return false end
  local f = fs.open(CONFIG_PATH, "w")
  if not f then return false end
  f.write(serialized)
  f.close()
  return true
end

function config.get(key)
  if not state then config.load() end
  return state[key]
end

function config.set(key, val, skipSave)
  if not state then config.load() end
  state[key] = val
  if not skipSave then
    config.save()
  end
end

function config.all()
  if not state then config.load() end
  return state
end

function config.reset()
  state = defaultConfig()
  config.save()
  return state
end

return config

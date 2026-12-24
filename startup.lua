-- FloatOS Startup Entrypoint
-- Safe recovery wrapper: drops cleanly to CraftOS on unexpected errors

if not require and fs.exists("/rom/modules/main/cc/require.lua") then
  local env = _ENV or (getfenv and getfenv(1)) or _G
  local makeReq = dofile("/rom/modules/main/cc/require.lua").make
  env.require, env.package = makeReq(env, "/")
end

if package and package.path and not string.find(package.path, "/?.lua", 1, true) then
  package.path = "/?.lua;/?/init.lua;" .. package.path
end

if not fs.exists("/floatos/boot.lua") then
  print("FloatOS files missing (/floatos/boot.lua).")
  print("Re-run installer to repair.")
  return
end

local ok, err = xpcall(function()
  if package and package.loaded then
    package.loaded["floatos.boot"] = nil
  end
  require("floatos.boot")
end, function(e)
  return tostring(e)
end)

if not ok then
  local nt = term.native()
  term.redirect(nt)
  nt.setBackgroundColor(colors.black)
  nt.setTextColor(colors.red)
  nt.clear()
  nt.setCursorPos(1, 1)
  print("=== FloatOS Recovery Mode ===")
  nt.setTextColor(colors.white)
  print("Error: " .. tostring(err))
  print("")
  print("You are safely in CraftOS shell.")
  print("Type 'reboot' to try again.")
end

-- FloatOS Startup Entrypoint
-- Safe recovery wrapper: drops cleanly to CraftOS on unexpected errors

if package and package.path and not string.find(package.path, "/?.lua", 1, true) then
  package.path = "/?.lua;/?/init.lua;" .. package.path
end

if not fs.exists("/floatos/boot.lua") then
  print("FloatOS files missing (/floatos/boot.lua).")
  print("Re-run installer to repair.")
  return
end

local ok, err = xpcall(function()
  dofile("/floatos/boot.lua")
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

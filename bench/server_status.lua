-- bench/server_status.lua - what a mining fleet's status packets cost the fleet server
--
--   lua bench/server_status.lua [miners] [seconds] [runs] [server file]
--   defaults: 8 miners, 300 simulated seconds, 7 runs, server.lua
--
-- Boots the real server.lua in the mock CC runtime (tests/mocks.lua) with the repo's
-- scripts on its disk, a full 200-line log and a hub mirror. Then it plays a fleet:
-- every miner sends one status packet per 2 seconds (miner.lua's publish throttle while
-- it moves), the hub mirrors every 5 seconds, and the server's 1-second timer fires.
-- It prints the CPU time (whole loop, and the status packets alone), the state saves and
-- the bytes written to disk.
--
-- textutils.serialize below follows CC: Tweaked's own (string concatenation per table,
-- repeated tables rejected), so the cost profile matches a real computer. Times are from
-- plain Lua on the machine that runs this; in game the same work runs on Cobalt.

local MINERS = tonumber(arg[1]) or 8
local SECONDS = tonumber(arg[2]) or 300
local RUNS = tonumber(arg[3]) or 7
local SERVER = arg[4] or "server.lua"

local mocks = dofile("tests/mocks.lua")
local unpack = table.unpack or unpack

local function readFile(path)
  local f = assert(io.open(path, "rb"))
  local s = f:read("*a")
  f:close()
  return s
end

local KEYWORDS = {}
for w in ("and break do else elseif end false for function if in local nil not or repeat return then true until while"):gmatch("%a+") do
  KEYWORDS[w] = true
end
local function serialize(t, tracking)
  local kind = type(t)
  if kind == "table" then
    if tracking[t] ~= nil then error("Cannot serialize table with repeated entries", 0) end
    tracking[t] = true
    local result
    if next(t) == nil then
      result = "{}"
    else
      result = "{"
      local seen = {}
      for k, v in ipairs(t) do
        seen[k] = true
        result = result .. serialize(v, tracking) .. ","
      end
      for k, v in pairs(t) do
        if not seen[k] then
          if type(k) == "string" and not KEYWORDS[k] and k:match("^[%a_][%a%d_]*$") then
            result = result .. k .. "=" .. serialize(v, tracking) .. ","
          else
            result = result .. "[" .. serialize(k, tracking) .. "]=" .. serialize(v, tracking) .. ","
          end
        end
      end
      result = result .. "}"
    end
    tracking[t] = false
    return result
  elseif kind == "string" then
    return string.format("%q", t)
  elseif kind == "number" or kind == "boolean" or kind == "nil" then
    return tostring(t)
  end
  error("Cannot serialize type " .. kind, 0)
end

local SCRIPTS = { "miner.lua", "hub.lua", "relay.lua", "smartmine.lua", "sorter.lua", "roomsorter.lua",
  "lumber.lua", "farmer.lua", "lava.lua", "builder.lua", "buddy.lua", "panel.lua", "factory.lua", "gpshost.lua",
  "server.lua", "install.lua", "update.lua", "fleetview.lua" }
local ROLES = { "east", "south", "west", "north" }

local function packet(i, second)
  local x, z = 100 + 4 * i, -20
  return { type = "status", v = 2, hash = "0badc0de", id = i, label = "Miner-" .. i, role = ROLES[i % 4 + 1],
    status = "Branch " .. (second % 9 + 1) .. " (" .. (second % 64) .. "/64)", phase = "mining", facing = "east",
    x = x + second % 64, y = -58, z = z + i, shaft = { x = x, y = 64, z = z, bottom = -58 }, reach = 96,
    fuel = 7000 - second, free = 9, ore = "diamond", level = -58, branch = second % 9 + 1, step = second % 64,
    branchLen = 64, found = 12, dug = 3000 + second, recall = false, scooped = 2,
    items = { ["minecraft:diamond"] = 7, ["minecraft:raw_iron"] = 31, ["minecraft:redstone"] = 44,
      ["minecraft:coal"] = 20, ["minecraft:lapis_lazuli"] = 12, ["minecraft:raw_gold"] = 5 } }
end

local function run()
  local m = mocks.new(false)
  local env, timers = m.env, {}
  local writes, bytes = 0, 0
  for _, f in ipairs(SCRIPTS) do m.files[f] = readFile(f) end
  m.files["hub.state"] = nil
  env.textutils.serialize = function(value) return serialize(value, {}) end
  env.textutils.unserialize = function(s)
    local f = load("return " .. s, "=state", "t", {})
    if f then local ok, t = pcall(f) if ok then return t end end
  end
  env.fs.delete = function(path) m.files[path] = nil end
  env.fs.move = function(a, b) m.files[b], m.files[a] = m.files[a], nil end
  env.fs.getFreeSpace = function() return 16 * 1024 * 1024 end
  local open = env.fs.open
  env.fs.open = function(path, mode)
    local h = open(path, mode)
    if h and mode == "w" then
      local write = h.write
      h.write = function(text) writes, bytes = writes + 1, bytes + #text write(text) end
    end
    return h
  end
  env.http = nil
  -- The mock records every screen call as text. Draw on a plain terminal that records
  -- nothing, so the clock sees the server's drawing work and not the mock's bookkeeping.
  local blank = { getSize = function() return 51, 19 end, isColor = function() return true end }
  for _, method in ipairs({ "setTextScale", "setBackgroundColor", "setTextColor", "clear", "setCursorPos",
    "write", "blit" }) do
    blank[method] = function() end
  end
  env.term = { native = function() return blank end }
  env.peripheral.getNames = function() return { "radio" } end
  local find = env.peripheral.find
  env.peripheral.find = function(kind, filter) if kind ~= "monitor" then return find(kind, filter) end end
  env.write = env.print
  local startTimer = env.os.startTimer
  env.os.startTimer = function(delay)
    local id = startTimer(delay)
    timers[id] = m.time + delay
    return id
  end
  env.sleep = function(delay)
    local timer = env.os.startTimer(delay)
    repeat local _, id = env.os.pullEvent("timer") until id == timer
  end
  local function advance()
    m.time = m.time + 1
    local due = {}
    for id, at in pairs(timers) do if at <= m.time then due[#due + 1] = id end end
    table.sort(due)
    for _, id in ipairs(due) do timers[id] = nil m.push("timer", id) end
  end

  m.start(readFile(SERVER))
  -- A lived-in server: a full log and a hub that mirrors its state
  for i = 1, 210 do
    m.status(900 + i % 3, { type = "status", phase = "mining", lastError = "Stuck: blocked at branch " .. i })
  end
  local hub = { target = "diamond", recallAll = false, overrides = {}, bores = {}, progress = {}, totals = {
    ["minecraft:diamond"] = 240, ["minecraft:raw_iron"] = 3100, ["minecraft:redstone"] = 5200 },
    mode = "thorough", reach = 96, sessionLen = 1800 }
  for i = 1, MINERS do
    hub.progress["shaft:" .. (100 + 4 * i) .. ",-20"] = { [-58] = { spine = 40, branch = 9, step = 12, junction = 36 } }
  end
  local function mirrorPacket(second)
    local fleet = {}
    for i = 1, MINERS do fleet[i] = { p = packet(i, second), age = 1 } end
    return { type = "hub_put", rid = "mirror", hub = hub, turtles = fleet }
  end
  m.push("rednet_message", 99, mirrorPacket(0), "fleetserver")
  advance()
  m.output = {}

  -- Build the packets first, so the clock only sees the server's work
  local plan, packets = {}, 0
  for second = 1, SECONDS do
    local p = { status = {} }
    for i = 1, MINERS do
      if (second + i) % 2 == 0 then
        p.status[#p.status + 1] = { i, packet(i, second) }
        packets = packets + 1
      end
    end
    if second % 5 == 0 then p.mirror = mirrorPacket(second) end
    plan[second] = p
  end

  writes, bytes = 0, 0
  local inStatus = 0
  collectgarbage()
  local t0 = os.clock()
  for second = 1, SECONDS do
    local c0 = os.clock()
    for _, s in ipairs(plan[second].status) do m.status(s[1], s[2]) end
    inStatus = inStatus + os.clock() - c0
    if plan[second].mirror then m.push("rednet_message", 99, plan[second].mirror, "fleetserver") end
    advance()
    m.output, m.messages = {}, {} -- the mock records every screen call; don't let that grow
  end
  local elapsed = os.clock() - t0
  local stateSize = #(m.files["server.state"] or "")
  return { ms = elapsed * 1000, status = inStatus * 1000, writes = writes, bytes = bytes, packets = packets,
    state = stateSize }
end

local results = {}
for i = 1, RUNS do
  results[i] = run()
  collectgarbage()
end
local function median(field)
  local l = {}
  for i, r in ipairs(results) do l[i] = r[field] end
  table.sort(l)
  local shown = {}
  for i, t in ipairs(l) do shown[i] = ("%.0f"):format(t) end
  return l[math.ceil(#l / 2)], table.concat(shown, " ")
end
local r = results[1]
local total, totals = median("ms")
local status, statuses = median("status")
print(("%s: %d miners, %d simulated s, %d status packets, state file %d bytes, %d runs"):format(SERVER, MINERS,
  SECONDS, r.packets, r.state, RUNS))
print(("whole loop (packets, hub mirrors, timer, drawing): median %.0f ms (runs: %s)"):format(total, totals))
print(("status packets alone: median %.1f ms = %.1f us per packet (runs: %s)"):format(status,
  status * 1000 / r.packets, statuses))
print(("state saves %d (%.2f per simulated second), %.1f MB written (%.1f KB per simulated second)"):format(
  r.writes, r.writes / SECONDS, r.bytes / 1e6, r.bytes / 1e3 / SECONDS))

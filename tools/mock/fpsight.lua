-- 开镜后炮塔会不会自己慢慢转（模拟器）：python3 tools/mock/run.py tools/mock/fpsight.lua [veh=us_m1a1]
--   用户 11-29「开镜又开始自动旋转了」：sightturn 量的是开镜那一下炮塔跳不跳（0.5 秒），这里量开镜以后鼠标不动、
--   炮塔会不会一直慢慢转（6 秒），第三人称开镜、按 V 进车里（M1A1 / M1A2 的车内）再开镜都量；
--   还量第三人称不开镜时（鼠标不动炮塔也不该转）
local T = dofile(MOCK_DIR .. "/common.lua")
pcall(function() io.stdout:setvbuf("line") end)
local R, V3, CF, Enum = T.R, T.V3, T.CF, T.Enum
local check = T.check
local ONLY = TEST_ARGS:match("veh=([%w_]+)")

T.wtMode = true
local G = T.boot()
G.fortsHold = true
G.navyNoAI = true
G.aiVehOff = true
G.Config.Bots.minPerTeam = 0
T.runUntil(function() return G.worldReady end, 900)
local me = T.join("P1", 9892, true)
T.runUntil(function() return G.round ~= nil and G.P[me] ~= nil end, 30)
local P = G.P[me]
local C = T.C
T.leaveMenu()
R.run(1)

local LIST = ONLY and { ONLY } or { "us_m1a1", "us_m1a2", "us_m1", "de_leo2a4", "ru_t72b" }
local function angDiff(a, b) return ((a - b + 180) % 360) - 180 end
local bad = {}
-- 量 secs 秒里炮塔转了多少（每 0.5 秒记一次，取跟开头差得最多的）
local function drift(st, secs)
  local t0 = st.ty
  local worst = 0
  for _ = 1, math.floor(secs / 0.5) do
    R.run(0.5)
    worst = math.max(worst, math.abs(angDiff(st.ty, t0)))
  end
  return worst, st.ty
end
for _, key in ipairs(LIST) do
  T.act("testDrive", key)
  local ok = T.runUntil(function() return P.alive and P.vehicle ~= nil and P.vehicle.testDrive and C.drive ~= nil end, 120)
  local st = C.drive
  if not ok or not st then
    print("   " .. key .. "：没坐进去")
  else
    R.run(2)
    st.camYaw = (st.camYaw or 0) - math.rad(40)
    R.run(4)
    local d0 = drift(st, 3)
    R.as("client", function() C.driveToggleSight() end)
    R.run(0.6)
    local d1 = drift(st, 6)
    print(string.format("   %-10s 第三人称不动 3 秒转了 %.2f°；开镜以后 6 秒转了 %.2f°（在镜里 %s）", key, d0, d1, tostring(st.sight)))
    R.as("client", function() C.driveToggleSight() end)
    R.run(1.5)
    local fpOk = C.interiorAllowed and C.interiorAllowed(st.d and st.d.id or "")
    local d2, d3 = 0, 0
    if fpOk then
      T.tap(Enum.KeyCode.V)
      T.runUntil(function() return C.interiorOn and C.interiorOn() end, 6)
      local inside = C.interiorOn and C.interiorOn()
      R.run(1)
      d2 = drift(st, 4)
      R.as("client", function() C.driveToggleSight() end)
      R.run(1.5)
      local sightIn = st.sight or (C.interiorOptic ~= nil)
      d3 = drift(st, 6)
      print(string.format("   %-10s 按 V 进车里（%s）不动 4 秒转了 %.2f°；车里开镜（%s）6 秒转了 %.2f°", key, tostring(inside), d2, tostring(sightIn), d3))
      R.as("client", function() C.driveToggleSight() end)
      R.run(1)
      if C.interiorOn and C.interiorOn() then T.tap(Enum.KeyCode.V) R.run(1) end
    end
    local worst = math.max(d0, d1, d2, d3)
    if worst > 0.5 then table.insert(bad, string.format("%s %.1f°", key, worst)) end
  end
  T.remoteAs(me, "Drive", { op = "exit", hangar = true })
  T.runUntil(function() return P.vehicle == nil and not P.alive end, 15)
  R.run(2.5)
end
check(#bad == 0, "开镜以后鼠标不动、炮塔不自己转" .. (#bad > 0 and ("：转了的 " .. table.concat(bad, "、")) or ""))
check(#R.errors == 0, "没有报错：" .. table.concat(R.errors, " | "):sub(1, 600))
T.summary()

-- 开镜炮塔不自己转（模拟器）：python3 tools/mock/run.py tools/mock/sightturn.lua [veh=leo2a7v]
--   用户 11-28 夜「有的坦克开镜会自动选择炮塔」（「旋转」打成了「选择」）：坐进车、镜头转到一个方向等炮塔跟过去停稳，
--   按 Shift 开镜——炮塔不该再自己转开（开镜前后炮指的方向差不过 1°），开镜 2 秒里也不该慢慢漂走；退镜也一样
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
local VD = R.require(R.services.ReplicatedStorage:FindFirstChild("VehDefs"))
local me = T.join("P1", 9891, true)
T.runUntil(function() return G.round ~= nil and G.P[me] ~= nil end, 30)
local P = G.P[me]
local C = T.C
T.leaveMenu()
R.run(1)

local LIST = ONLY and { ONLY } or { "de_leo2a7v", "us_m1a2", "ru_t90m", "cn_99a", "jp_type10", "cn_su100", "ru_t72b3", "cn_59", "de_leo1" }
local function angDiff(a, b) return ((a - b + 180) % 360) - 180 end
local bad = {}
for _, key in ipairs(LIST) do
  T.act("testDrive", key)
  local ok = T.runUntil(function() return P.alive and P.vehicle ~= nil and P.vehicle.testDrive and C.drive ~= nil end, 120)
  local st = C.drive
  if not ok or not st then
    print("   " .. key .. "：没坐进去（科技树没有这个编号？）")
  else
    R.run(2)
    -- 镜头往右转 40° 等炮塔跟过去
    st.camYaw = (st.camYaw or 0) - math.rad(40)
    R.run(4)
    local ty0 = st.ty
    R.as("client", function() C.driveToggleSight() end)
    R.run(0.5)
    local ty1 = st.ty
    R.run(2)
    local ty2 = st.ty
    local d1, d2 = math.abs(angDiff(ty1, ty0)), math.abs(angDiff(ty2, ty0))
    print(string.format("   %-12s 开镜前炮塔 %.1f°，开镜 0.5 秒 %.1f°（差 %.1f°），2.5 秒 %.1f°（差 %.1f°）、在镜里 %s", key, ty0, ty1, d1, ty2, d2, tostring(st.sight)))
    R.as("client", function() C.driveToggleSight() end)
    R.run(1.5)
    local ty3 = st.ty
    local d3 = math.abs(angDiff(ty3, ty2))
    print(string.format("   %-12s 退镜 1.5 秒炮塔 %.1f°（比镜里差 %.1f°）", key, ty3, d3))
    if d1 > 1 or d2 > 1 or d3 > 1 then table.insert(bad, string.format("%s %.1f°", key, math.max(d1, d2, d3))) end
  end
  T.remoteAs(me, "Drive", { op = "exit", hangar = true })
  T.runUntil(function() return P.vehicle == nil and not P.alive end, 15)
  R.run(2.5)
end
check(#bad == 0, "开镜炮塔不自己转" .. (#bad > 0 and ("：转了的 " .. table.concat(bad, "、")) or ""))
check(#R.errors == 0, "没有报错：" .. table.concat(R.errors, " | "):sub(1, 600))
T.summary()

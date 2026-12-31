-- 阿哈加尔上试飞的靶机（模拟器）：python3 tools/mock/run.py tools/mock/testsky.lua
--   12-02 测试员：米格-29G 试飞一分多钟雷达一个目标都没有（R、Y 都说 No radar contacts）；试飞的提示说「三架靶机绕圈」
--   ① 试飞坐进去以后：三架靶机活着、在作战区里、在出生点前方雷达看得到的地方
--   ② 一分钟里靶机一直在（没有出界读秒炸掉、没被收走）
--   ③ 机载雷达（搜索）扫得到靶机：屏上有目标
--   battle：没在打一局的时候（用户、测试员在 Studio 里就是这样）试飞就在阿哈加尔这张图上（Tech.lua chooseRM 的 battle）——
--      用户 12-02「训练场飞机飞的很高还是会出现撞墙」：交战区四周看不见的墙高 2340 格（836 米），八百来米还在墙顶以下；平飞 12 秒不能判撞
local T = dofile(MOCK_DIR .. "/common.lua")
pcall(function() io.stdout:setvbuf("line") end)
local R, V3 = T.R, T.V3
local check = T.check

T.mapName = "hoggar"
T.wtMode = true
local G = T.boot()
G.fortsHold = true
G.navyNoAI = true
G.aiVehOff = true
G.Config.Bots.minPerTeam = 0
T.runUntil(function() return G.worldReady end, 900)
local me = T.join("P1", 9851, true)
T.runUntil(function() return G.round ~= nil end, 30)
local P = G.P[me]
local C = T.C
T.leaveMenu()
R.run(2)
local BATTLE = TEST_ARGS:match("battle") ~= nil
if BATTLE and G.round then G.round.phase = "queue" end   -- 不在打一局：试飞走这张图自己的靶场
T.act("testDrive", "de_mig29g")
T.runUntil(function() return P.alive and P.vehicle ~= nil and P.vehicle.air and C.fly ~= nil end, 90, 0.2)
local e = P.vehicle
check(e ~= nil and e.testDrive, "坐进了试飞的米格-29G")
if not e then T.summary() return end
local Zn = G.Map.Zones
local function drones()
  local out = {}
  for _, x in ipairs(G.ents or {}) do
    if x.alive and x.air and x.testDummy then table.insert(out, x) end
  end
  return out
end
R.run(2)
local p0 = e.root.CFrame.Position
local list = drones()
print(string.format("   我在 (%.0f, %.0f, %.0f)、作战区 %s", p0.X, p0.Y, p0.Z, Zn and Zn.of(p0.X, p0.Z) or "?"))
for _, x in ipairs(list) do
  local q = x.root.CFrame.Position
  print(string.format("   靶机 %s（%s）在 (%.0f, %.0f, %.0f)，离我 %.0f 格，%s；出界读秒 %s", x.id, x.def and x.def.id or "?", q.X, q.Y, q.Z, (q - p0).Magnitude,
    Zn and Zn.of(q.X, q.Z) or "?", tostring(x.model:GetAttribute("Oob"))))
end
check(#list >= 3, "三架靶机都在（" .. #list .. "）")
-- ② 雷达：前十几秒靶机就在前方 4～7 公里（雷达 10 公里）：扫到几个（飞机不操纵、一直往北平飞，一分钟会飞出训练场判毁——只看前面这段）
local st = C.fly
local seenMax, t0 = 0, R.clock()
while R.clock() - t0 < 12 do
  R.run(0.5, 1 / 20)
  local n = 0
  for _, x in ipairs(drones()) do if C.radarHas and C.radarHas(st, x.model) then n = n + 1 end end
  seenMax = math.max(seenMax, n)
end
local rs = C.radarState and C.radarState()
print(string.format("   雷达：开着 %s、模式 %s、屏上最多 %d 架", tostring(rs and rs.on), tostring(rs and rs.mode), seenMax))
for _, x in ipairs(drones()) do
  local q = x.root.CFrame.Position
  local me2 = e.root.CFrame.Position
  local rel = (q - me2)
  local fwd = e.root.CFrame.LookVector
  local dd = rel.Unit:Dot(fwd)
  local ang = math.deg(math.acos(math.max(-1, math.min(1, dd))))
  print(string.format("   靶机 %s：离我 %.0f 格、离机头 %.0f°、高差 %.0f", x.id, rel.Magnitude, ang, rel.Y))
end
check(seenMax >= 1, "机载雷达扫得到靶机")
if BATTLE then
  print("   试飞在：" .. tostring(G.testWhere and G.testWhere()))
  check(not (C.fly and C.fly.crashed), "平飞这十几秒没被判撞（" .. tostring(C.fly and C.fly.crashInfo) .. "）")
end
check(#R.errors == 0, "没有报错：" .. table.concat(R.errors, " | "):sub(1, 600))
T.summary()

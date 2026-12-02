-- 炸弹落点标记（模拟器）：python3 tools/mock/run.py tools/mock/marks.lua
--   用户：飞机空投炸弹在地面要有标记，方便查看投到哪（手雷抛物线是 Nade.lua）
--   炸弹：客户端按服务器的炸弹物理算的落点和真投下去的炸弹炸的地方对得上；开飞机选中炸弹时地上有红圈、十字、光柱；
--      扔出去的炸弹落地前地上也标着落点，炸了就收掉
local T = dofile(MOCK_DIR .. "/common.lua")
local R, V3, CF = T.R, T.V3, T.CF
local check = T.check

local G = T.boot()
T.runUntil(function() return G.worldReady end, 120)
local me = T.join("P1", 7101, true)
T.runUntil(function() return G.round and (G.round.phase == "prep" or G.round.phase == "battle") end, 30)
local P = G.P[me]
P.team = "atk"
me.Team = G.TEAM.atk
me.Neutral = false
me:SetAttribute("Side", "atk")
G.pushOne(P)
R.run(1)
local C = T.C
T.act("deploy", "rifle", "af2")
R.run(2)
-- 12-02 起战场上没有步兵（只出载具）：步兵出生可能不成，这一条不再算（后面按地图中间的一点测）
print(P.alive and "  （步兵出生了）" or "  （没有步兵出生：按地图中间测）")
local folder = R.workspace:FindFirstChild("Marks")
local function count(name)
  local n = 0
  for _, c in ipairs(folder:GetChildren()) do if c.Name == name then n = n + 1 end end
  return n
end

print("炸弹落点")
local hrp = (me.Character and me.Character:FindFirstChild("HumanoidRootPart")) or { Position = V3(0, G.Map.ground(0, 0), 0) }
local AD = R.require(R.services.ReplicatedStorage:FindFirstChild("AirDefs"))
local p0, v0 = V3(hrp.Position.X, 900, hrp.Position.Z - 600), V3(160, 0, -40)
local pred
R.as("client", function() pred = C.bombImpact(p0, v0) end)
local boomAt
local ex0 = G.explode
G.explode = function(pos, w, src, sc) if w == AD.W.mk82 then boomAt = pos end return ex0(pos, w, src, sc) end
local myId = "e-test-jet"
G.launch({ kind = "bomb", pos = p0, vel = v0, w = AD.W.mk82, src = { team = "atk", name = "test" }, ignore = {}, life = 30, step = G.airBombStep, age = 0, byEnt = myId })
-- 客户端假装在开这架飞机、选着 mk82（Marks 的选中炸弹落点；扔出去的炸弹按 by 认是自己的）
C.fly = { id = myId, pilot = true, wl = { "mk82" }, wi = 1, cf = CF(p0.X, p0.Y, p0.Z), vel = v0, d = { H = 4 }, ground = false, crashed = false }
R.run(0.3)
-- 12-02 晚用户「投弹的准心我要的是 一个在地面上的圈 就是要根据地形要能变动的那个圈」：选着炸弹时落点是地上一圈白色亮线（贴着地形），屏幕上不再画大白圈
local bc = me.PlayerGui:FindFirstChild("BombCircle", true)
check(count("BombCross") == 0 and count("BombBeam") == 0 and count("BombRingSeg") == 48 and not (bc and bc.Visible) and C.bombHit ~= nil,
  "选着炸弹：落点是地上的一圈（48 段，贴着地形），屏幕上不画大白圈（" .. count("BombRingSeg") .. " 段）")
local ringN = count("MarkRing")
check(ringN >= 1, "扔出去的炸弹：地上也标着落点（圈 " .. ringN .. " 个）")
T.runUntil(function() return boomAt ~= nil end, 20)
local db = (boomAt and pred) and ((boomAt.X - pred.X) ^ 2 + (boomAt.Z - pred.Z) ^ 2) ^ 0.5 or -1
check(boomAt ~= nil and db >= 0 and db < 12, string.format("预测落点和炸弹真炸的地方差 %.1f 格（从 %.0f 格高、%.0f 格 / 秒投下）", db, p0.Y - G.Map.ground(p0.X, p0.Z), v0.Magnitude))
G.explode = ex0
R.run(0.5)
C.fly = nil
R.run(0.3)
check(count("MarkRing") == 0 and count("BombBeam") == 0 and count("BombRingSeg") == 0 and not (bc and bc.Visible), "炸了、下了飞机：标记都收掉了")
T.summary()

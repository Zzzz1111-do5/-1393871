-- 炮塔顶的笼子防攻顶（模拟器）：python3 tools/mock/run.py tools/mock/cope.lua
--   用户 12-03「有个带帽子的坦克应该能防攻顶吧」：T-72 一家（共用 T-72B3 的原模型，炮塔顶焊了一个笼子）
--   ① 哪几辆有笼子：T-72 乌拉尔 / T-72A / T-72B / T-72B3 有，M1A2、T-80U 没有
--   ② 从上面砸下来的单装药破甲弹 / 火箭弹：穿深剩三成五；串联导弹（短号）剩八成；穿甲弹照打；平着从侧面打来的不经过笼子；炮塔转了笼子跟着转
--   ③ 从上面砸在炮塔顶的火箭弹：五成哑火（200 发里 70～130 发）；没笼子的车一发都不哑
--   ④ 服务器真打一发（G.wtShellHit）：从上面来的破甲弹经过笼子（计数 +1）
local T = dofile(MOCK_DIR .. "/common.lua")
local R, V3, CF = T.R, T.V3, T.CF
local check = T.check

local G = T.boot()
G.fortsHold = true
G.navyNoAI = true
G.aiVehOff = true
G.Config.Bots.minPerTeam = 0
T.runUntil(function() return G.worldReady end, 900)
if G.botsClear then G.botsClear() end
local me = T.join("P1", 8813, true)
T.runUntil(function() return G.round and (G.round.phase == "prep" or G.round.phase == "battle") end, 30)
R.run(1)
local RS = R.services.ReplicatedStorage
local VD = R.require(RS:FindFirstChild("VehDefs"))
local TM = R.require(RS:FindFirstChild("TankMods"))
local P = G.P[me]

print("① 哪几辆有笼子")
for _, id in ipairs({ "t72ural", "t72a", "t72b", "t72b3" }) do check(TM.copeOf(id) ~= nil, id .. "：炮塔顶有笼子") end
for _, id in ipairs({ "m1a2sep", "t80u", "leo2a6" }) do check(TM.copeOf(id) == nil, id .. "：没有") end

local Map = G.Map
local n = 0
local function spawn(id)
  n = n + 1
  local d = VD.get(id)
  local e = G.newVehicle("atk", id, G.vehBaseAt(d, Map.CAMP.x + 60 + n * 30, Map.CAMP.z + 60, V3(0, 0, -1)))
  R.run(0.05)
  return e, d
end
local function roofPt(e, d)   -- 炮塔顶面正中（笼子下面）
  local base = e.root.CFrame * CF(0, -d.H / 2, 0)
  return base:PointToWorldSpace(V3(0.1, 6.68, 0.4))
end
local DOWN = V3(0.15, -0.95, 0.25).Unit
local function shot(kind, w, dv) return { w = w, vel = dv * 900, kind = kind, src = { P = P, name = "P1" } } end

print("② 从上面砸下来")
local e, d = spawn("t72b3")
local p = roofPt(e, d)
local heat = shot("shell", { ammo = "m830", kind = "shell" }, DOWN)
local k1 = G.kitCopeShell(e, heat, { Position = p })
check(k1 and math.abs(k1 - 0.35) < 1e-6, "单装药破甲弹（M830）从上面来：穿深 × " .. tostring(k1))
local kornet = VD.W.kornet
local k2 = G.kitCopeShell(e, shot("missile", kornet, DOWN), { Position = p })
check(k2 and math.abs(k2 - 0.8) < 1e-6, "串联导弹（短号）从上面来：穿深 × " .. tostring(k2))
local rkt = G.kitCopeShell(e, shot("rocket", { kind = "rkt" }, DOWN), { Position = p })
check(rkt and math.abs(rkt - 0.35) < 1e-6, "火箭弹（没哑的）：× " .. tostring(rkt))
check(G.kitCopeShell(e, shot("shell", { ammo = "dm43", kind = "shell" }, DOWN), { Position = p }) == nil, "穿甲弹照打（不打折）")
local side = (e.root.CFrame.RightVector * -1)
local ps = e.root.CFrame * CF(0, 0.5, 0)
check(G.kitCopeShell(e, heat and shot("shell", { ammo = "m830", kind = "shell" }, side), { Position = ps.Position + side * -5 }) == nil, "平着从侧面打来的不经过笼子")
e.ty = 90   -- 炮塔转 90°：笼子跟着转（这辆笼子前后不对称，转了照样罩着炮塔顶）
check(G.kitCopeShell(e, shot("shell", { ammo = "m830", kind = "shell" }, DOWN), { Position = roofPt(e, d) }) ~= nil, "炮塔转了 90°：笼子跟着转，照样罩着")
e.ty = 0
local m1, dm = spawn("m1a2sep")
check(G.kitCopeShell(m1, shot("shell", { ammo = "m830", kind = "shell" }, DOWN), { Position = roofPt(m1, dm) }) == nil, "M1A2 没笼子：不打折")

print("③ 火箭弹从上面砸：五成哑火")
local duds, duds2 = 0, 0
for _ = 1, 200 do
  if G.kitRocket(shot("rocket", { kind = "rkt" }, DOWN), { Position = p, Instance = e.root }) then duds = duds + 1 end
  if G.kitRocket(shot("rocket", { kind = "rkt" }, DOWN), { Position = roofPt(m1, dm), Instance = m1.root }) then duds2 = duds2 + 1 end
end
check(duds >= 70 and duds <= 130, "T-72B3：200 发哑了 " .. duds .. " 发")
check(duds2 == 0, "M1A2：一发都不哑（" .. duds2 .. "）")

print("④ 服务器真打一发")
local h0 = G.copeHits or 0
local lastHit
G.R.Drive.OnClientEvent:Connect(function(m) if type(m) == "table" and m.op == "wtHit" then lastHit = m end end)
local gun = VD.W.gun120
local w = setmetatable({ ammo = "m830", base = gun, kind = "shell" }, { __index = gun })
G.wtShellHit(e, { w = w, vel = DOWN * 1100, p0 = p - DOWN * 900, kind = "shell", src = { P = P, name = "P1" } }, { Position = p, Normal = V3(0, 1, 0), Instance = e.root })
R.run(0.05)
check((G.copeHits or 0) > h0, "M830 从上面打 T-72B3：经过笼子（" .. tostring(G.copeHits) .. "），命中结果 " .. tostring(lastHit and lastHit.r) .. "、穿深 " .. tostring(lastHit and lastHit.pen))

T.summary()

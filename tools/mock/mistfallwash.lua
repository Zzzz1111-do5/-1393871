-- 《雾冠河谷》上直升机的旋翼下洗（模拟器）：python3 tools/mock/run.py tools/mock/mistfallwash.lua
--   AirMotion（12-21 接 codex 的飞机更新）里水面上和陆地上的下洗不一样；阿哈加尔基地附近没有水，airmotion.lua 查不到水面那一半——在这张有河的图上查：
--   ① 河面上低空悬停：白的短水雾，贴着水面（水面在 y = 0） ② 挪到岸上的平地：换成飘得久的尘土 ③ 没有报错
local T = dofile(MOCK_DIR .. "/common.lua")
pcall(function() io.stdout:setvbuf("line") end)
local R, V3, CF, Enum = T.R, T.V3, T.CF, T.Enum
local check = T.check
local fake = dofile(MOCK_DIR .. "/mistfall_world.lua")
T.mapName = "mistfall"
T.preBoot = function() fake(R, {}) end
local G = T.boot()
G.fortsHold = true
G.navyNoAI = true
G.aiVehOff = true
G.Config.Bots.minPerTeam = 0
T.runUntil(function() return G.worldReady end, 900)
local me = T.join("P1", 8821, true)
T.runUntil(function() return G.round ~= nil end, 30)
-- 这张图的地形是烘好的，开服一下就好：T.boot 还没来得及关匹配（G.matchOff），第一局就开在「匹配中」了——直接转进准备阶段（同 vermilionbridge.lua）
if G.round.phase == "queue" then G.round.phase, G.round.t0, G.round.prepEnds = "prep", R.clock(), R.clock() + 3 end
T.runUntil(function() return G.round and (G.round.phase == "prep" or G.round.phase == "battle") end, 60)
local P = G.P[me]
P.team = "atk"
me.Team = G.TEAM.atk
me.Neutral = false
me:SetAttribute("Side", "atk")
G.pushOne(P)
R.run(1)
local C = T.C
local Map = C.Map
check(Map.id == "mistfall", "开的是雾冠河谷")
if C.menuShown and C.menuShown() then C.menuEnter() end
T.actAs(me, "deploy", "rifle", "base")
T.runUntil(function() return P.alive and P.char ~= nil end, 15)
T.runUntil(function() return G.round.phase == "battle" end, 200)
R.run(1)
check(P.alive and me.Character ~= nil, "人出生了（出了机库，镜头跟着人）")
if not me.Character then T.summary() return end
local cam = R.workspace.CurrentCamera

print("① 河面上")
local wx, wz
for x = -400, 400, 8 do
  if Map.terrain(x, 100) < -1.5 and Map.terrain(x + 16, 100) < -1.5 then wx, wz = x + 8, 100 break end
end
check(wx ~= nil, "找得到一段够宽的河面")
if not wx then T.summary() return end
-- 人站到河边的岸上（最近的干地）
local bx
for dx = 10, 200, 6 do
  if not bx and Map.terrain(wx - dx, wz) > 1 then bx = wx - dx end
end
bx = bx or (wx - 60)
me.Character:PivotTo(CF(bx, Map.terrain(bx, wz) + 4, wz))
R.run(0.5)
local e = G.spawnAircraft("atk", "ah64e", CF(wx, 13, wz), nil, nil)
R.run(0.5)
e.model:SetAttribute("Rpm", 100)
-- 模拟器里没有 Roblox 自带的跟人镜头：自己把镜头摆到跟前
R.as("client", function() cam.CFrame = CF(wx + 40, 20, wz + 60) end)
R.run(2.5)
local v = C.views[e.model]
check(v ~= nil, "客户端有这架 AH-64E 的视图")
if not v then T.summary() return end
local dist = (v.cf.Position - cam.CFrame.Position).Magnitude
print(string.format("   镜头离直升机 %.0f 格；转速 %.0f", dist, v.c.rpm or -1))
local W = v.wash
check(W ~= nil and W.pe.Enabled and W.pe.Rate > 5 and (v.washK or 0) > 0.3, string.format("河面上 13 格高悬停：有下洗（强度 %.2f）", v.washK or 0))
if W then
  check(W.water == true and W.pe.Lifetime.Max < 1 and W.pe.Acceleration.Y < 0, "是水雾：又快又短、往下落")
  check(math.abs(W.part.CFrame.Position.Y - 0.56) < 0.3, string.format("贴着水面（y = %.2f；水面在 0）", W.part.CFrame.Position.Y))
  local col = W.pe.Color.Keypoints[1].Value
  check(col.R > 0.8 and col.G > 0.85 and col.B > 0.85, "颜色是白的")
end

print("② 岸上")
local lx, lz
for x = -1000, -700, 10 do
  if not lx and Map.terrain(x, 0) > 20 and Map.slope(x, 0) < 0.1 then lx, lz = x, 0 end
end
check(lx ~= nil, "找得到一块岸上的平地")
if lx then
  me.Character:PivotTo(CF(lx + 40, Map.terrain(lx + 40, lz) + 4, lz))
  G.moveEnt(e, CF(lx, Map.terrain(lx, lz) + 13, lz))
  R.as("client", function() cam.CFrame = CF(lx + 40, Map.terrain(lx, lz) + 20, lz + 60) end)
  R.run(2.5)
  W = v.wash
  check(W ~= nil and W.pe.Enabled and W.water == false and W.pe.Lifetime.Max > 1.5 and W.pe.Acceleration.Y > 0, "挪到岸上：换成尘土（飘得久、往上扬）")
  if W then
    local col = W.pe.Color.Keypoints[1].Value
    check(col.B < 0.6, "颜色是土色")
    check(math.abs(W.part.CFrame.Position.Y - (Map.terrain(lx, lz) + 0.56)) < 1.5, "贴着地面")
  end
end

print("③ 没有报错")
T.summary()

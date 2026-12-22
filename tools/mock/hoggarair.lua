-- 阿哈加尔：两边不建基地、不建机场，固定翼召唤出来直接在空中飞过来（12-01 用户「算了不要机场了」「飞机召唤状态直接飞过来就行」）：
--   python3 tools/mock/run.py tools/mock/hoggarair.lua
--   ① 开服：两边什么都没盖（没有围墙、跑道）
--   ② 召唤一架歼-20：在自己一侧后方的空中，带速度，机头朝战场；直升机照旧停在地上
--      12-01 用户「而且召唤的位置离战场太近了」：后方四万格（原来一万四）、离地 2800 格（原来 1800）；轰炸机再高一点（4200）
local T = dofile(MOCK_DIR .. "/common.lua")
local R, V3, CF = T.R, T.V3, T.CF
local check = T.check

-- 不开战雷模式：老的步兵出生能用（先有个人，再召唤）
T.mapName = "hoggar"
local G = T.boot()
G.fortsHold = true
G.navyNoAI = true
G.aiVehOff = true
G.Config.Bots.minPerTeam = 0
T.runUntil(function() return G.worldReady end, 900)
local Map = G.Map
print("① 两边不建基地")
local sc = R.workspace:FindFirstChild("Map") and R.workspace.Map:FindFirstChild("Scenery")
local fa = sc and sc:FindFirstChild("FOB_atk")
local fd = sc and sc:FindFirstChild("FOB_def")
local nA = fa and #fa:GetDescendants() or 0
local nD = fd and #fd:GetDescendants() or 0
check(nA == 0 and nD == 0, string.format("两边主基地、跑道都没盖（攻方 %d 件、守方 %d 件）", nA, nD))

print("② 召唤飞机")
T.join("P1", 9201, false)
R.run(1)
local P = nil
for _, q in pairs(G.P) do P = q end
P.team = "atk"
if G.ACT.deploy then pcall(G.ACT.deploy, P, "rifle", "base") end
T.runUntil(function() return P.alive and P.char ~= nil end, 30)
check(P.alive and P.char ~= nil, "人出生了")
local jetPad, heliPad = nil, nil
for _, p in pairs(G.pads or {}) do
  if p.team == "atk" and p.kind == "air" then
    if p.heli then heliPad = heliPad or p else jetPad = jetPad or p end
  end
end
check(jetPad ~= nil and heliPad ~= nil, "攻方有飞机、直升机的召唤位")
local function spawnOn(p, vid)
  -- 人先站到召唤台跟前（模拟器里挪人要过一帧才算数）
  P.char:PivotTo(CF(p.term + V3(0, 3, 0)))
  R.run(0.2)
  P.padT = 0
  P.treeSpawn = true
  -- 战雷式的规矩（WtMatch.lua）：这一局先出过地面车才能出飞机、SP 要够——测试直接算他出过了、SP 管够
  P.wtm = { round = G.round and G.round.n or 0, sp = 99999, earned = 0, paid = 0, free = true, ln = {}, order = {}, lost = {}, vk = 0, ak = 0, ground = true }
  local ok, e = pcall(G.padSpawnAt, P, p, nil, vid)
  P.treeSpawn = nil
  if not ok then print("   出错：" .. tostring(e)) return nil end
  return e
end
local jetId = "j20"
for _, v in ipairs(jetPad and jetPad.vids or {}) do
  local d = G.AD and G.AD.get(v)
  if d and not d.heli and (d.vMil or 0) > 150 then jetId = v break end
end
local e = jetPad and spawnOn(jetPad, jetId)
check(e ~= nil, "召唤出来了（" .. tostring(jetId) .. "）")
if e then
  local p = e.root.CFrame.Position
  local g = Map.height(p.X, p.Z)
  local v = e.vel or V3(0, 0, 0)
  print(string.format("   位置 (%.0f, %.0f, %.0f)，离地 %.0f 格，速度 %.0f 格/秒，朝 (%.2f, %.2f)", p.X, p.Y, p.Z, p.Y - g, v.Magnitude, e.root.CFrame.LookVector.X, e.root.CFrame.LookVector.Z))
  check(p.Y - g > 2000 and not e.onGround, "在空中（离地两千格以上、没在地上）")
  check(v.Magnitude > 100, "带着速度飞（不会一出来就失速）")
  local B = Map.BASES.atk
  check(e.root.CFrame.LookVector.Z * B.face > 0.9 and math.abs(p.Z) > math.abs(B.z) + 30000, string.format("在自己一侧后方 %.0f 格（三万格以上）、机头朝战场", math.abs(p.Z) - math.abs(B.z)))
end
-- 轰炸机出得更高（AIR_START.hBomber）
local AD = R.require(R.services.ReplicatedStorage:FindFirstChild("AirDefs"))
local bid = nil
for _, v in ipairs(jetPad and jetPad.vids or {}) do
  local d = AD.get(v)
  if d and d.bomber then bid = v break end
end
if not bid and AD.get("h6k") then bid = "h6k" end
P.padT = 0
local eb = jetPad and bid and spawnOn(jetPad, bid)
if eb then
  local p = eb.root.CFrame.Position
  local agl = p.Y - Map.height(p.X, p.Z)
  print(string.format("   轰炸机 %s 离地 %.0f 格", tostring(bid), agl))
  check(agl > (Map.AIR_START.hBomber or 0) - 50 and not eb.onGround, string.format("轰炸机出得更高（离地 %.0f 格）", agl))
else
  check(false, "轰炸机召唤出来了（" .. tostring(bid) .. "）")
end
local hid = nil
for _, v in ipairs(heliPad and heliPad.vids or {}) do hid = v break end
P.padT = 0
local h = heliPad and hid and spawnOn(heliPad, hid)
if h then
  local p = h.root.CFrame.Position
  print(string.format("   直升机 %s 离地 %.0f 格", tostring(hid), p.Y - Map.height(p.X, p.Z)))
  check(p.Y - Map.height(p.X, p.Z) < 30, "直升机照旧停在地上")
else
  check(false, "直升机召唤出来了（" .. tostring(hid) .. "）")
end
local errs = R.errors or {}
check(#errs == 0, "没有报错（" .. #errs .. "）" .. (errs[1] and ("：" .. tostring(errs[1]):sub(1, 300)) or ""))
if T.fails > 0 then TEST_CODE = 1 end
print(T.fails == 0 and "全部通过" or ("不对 " .. T.fails .. " 条"))

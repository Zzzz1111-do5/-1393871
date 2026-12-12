-- 阿哈加尔对战里出飞机（战雷式，开着匹配那一套）：python3 tools/mock/run.py tools/mock/hoggarairwt.lua
--   12-01 用户「飞机不是从天上召唤来的 还是在地面上走」「而且召唤的位置离战场太近了」——两条出车路线都查：
--   ① 出击界面 / 机库阵容「出击」（Tech.lua G.ACT.deployVeh）：固定翼在空中出来、人坐在里面；在自己一侧后方 4 万多格
--      （离坦克交战区边上三万格以上、原来不到一万四）、离地 2000 格以上、机头朝战场；客户端接管时在空中（不在地上）、3 秒后还在飞
--   ② 战场出车栏（WtMatch.lua G.ACT.wtDeployVeh；战雷式不让当步兵出去，只有放开步兵的玩法走得到）：同样在空中、坐得进去
--      （原来出车后等 0.25 秒才挪人过去，没人开的飞机在天上往下掉、已经飞出去几十格，人够不着、坐不进去）
local T = dofile(MOCK_DIR .. "/common.lua")
pcall(function() io.stdout:setvbuf("line") end)
local R = T.R
local check = T.check

T.mapName = "hoggar"
T.wtMode = true
local G = T.boot()
G.fortsHold = true
G.navyNoAI = true
G.aiVehOff = true
G.Config.Bots.minPerTeam = 0
T.runUntil(function() return G.worldReady end, 900)
local RS = R.services.ReplicatedStorage
local TT = R.require(RS:FindFirstChild("TechTree"))
local HT = R.require(RS:FindFirstChild("HoggarTerrain"))
local AD = R.require(RS:FindFirstChild("AirDefs"))
local Map = G.Map
local me = T.join("P1", 9231, true)
T.runUntil(function() return G.round and (G.round.phase == "prep" or G.round.phase == "battle") end, 60)
local P = G.P[me]
P.team = "atk"
me.Team = G.TEAM.atk
me.Neutral = false
me:SetAttribute("Side", "atk")
G.pushOne(P)
T.leaveMenu()
T.runUntil(function() return G.round.phase == "battle" end, 200, 1 / 10)
R.run(1)
local C = T.C
local B = Map.BASES.atk
local AS = Map.AIR_START
check(AS ~= nil and AS.back >= 30000, "空中出生往后挪了（后方 " .. tostring(AS and AS.back) .. " 格）")

-- 这一系的起步飞机写进科技树存档、放进阵容（11-28 起飞机拿金币买，同 wttestair.lua）
local t = G.treeOf(P)
local L2 = {}
for _, k in ipairs(G.treeLineup(P)) do table.insert(L2, k) end
local airIt = TT.pickStarter(TT.list[t.nat].air, "air")
if airIt and not t.own[airIt.key] then
  t.res[airIt.key], t.own[airIt.key] = true, true
  table.insert(L2, airIt.key)
end
G.ACT.treeLineup(P, t.nat, L2)
G.treePublish(P)
R.run(1)
check(airIt ~= nil, "阵容里有一架固定翼（" .. tostring(airIt and airIt.key) .. "）")
-- 战雷式的规矩：这一局先出过地面车才能出飞机、SP 要够——直接算他出过了、SP 管够
local function enoughSp()
  local s = G.wtState(P)
  s.ground, s.sp = true, 99999
end

-- 坐进去的这架：在空中、够远、朝战场；客户端在空中接管、过几秒还在飞
local function judge(e, who)
  check(e ~= nil and e.air and not e.def.heli, who .. "出来的是固定翼（" .. tostring(e and e.def and e.def.id) .. "）")
  if not (e and e.air) then return end
  check(P.vehicle == e and e.driver == P, who .. "人坐在里面开")
  local p = e.root.CFrame.Position
  local agl = p.Y - Map.height(p.X, p.Z)
  local edge = math.abs(p.Z) - HT.CORE.z1   -- 离坦克交战区（体素那一块）边上多远
  print(string.format("   %s位置 (%.0f, %.0f, %.0f)，离地 %.0f 格，离交战区边上 %.0f 格（%.1f 公里），机头朝 (%.2f, %.2f)",
    who, p.X, p.Y, p.Z, agl, edge, edge / 2800, e.root.CFrame.LookVector.X, e.root.CFrame.LookVector.Z))
  check(not e.onGround and agl > 2000, string.format("%s在空中（离地 %.0f 格，不在地上）", who, agl))
  check(math.abs(p.Z) > math.abs(B.z) + 30000 and edge > 30000, string.format("%s离战场够远：在自己一侧后方 %.0f 格", who, math.abs(p.Z) - math.abs(B.z)))
  check(e.root.CFrame.LookVector.Z * B.face > 0.9, who .. "机头朝战场")
  R.run(0.5)
  local st = C.fly
  check(st ~= nil and st.pilot and st.ground == false, who .. "客户端接管时在空中（ground = " .. tostring(st and st.ground) .. "）")
  R.run(3)
  st = C.fly
  local q = st and st.cf.Position
  local agl2 = q and (q.Y - Map.height(q.X, q.Z)) or 0
  check(st ~= nil and not st.crashed and e.alive and agl2 > 1500 and st.spd > st.d.stall,
    string.format("%s3 秒后还在飞（离地 %.0f 格、%.0f 格 / 秒）", who, agl2, st and st.spd or 0))
end
local function backToHangar()
  T.remoteAs(me, "Drive", { op = "exit", hangar = true })
  T.runUntil(function() return not P.alive end, 15)
  R.run(1)
  P.canDeployAt = 0
end

-- 服务器发给这个人的提示（出不来的时候看为什么）
local function msgsSince(n0)
  local out = {}
  for i = n0 + 1, #R.sent do
    local s = R.sent[i]
    if s.name == "Msg" and type(s.args[2]) == "string" then table.insert(out, s.args[2]) end
  end
  return table.concat(out, " ")
end
-- 战斗等级（出击按这一局的 BR 上限拦）不在这里测：放开
G.treeBrCap = function() return 99 end
print("① 出击（Tech.lua deployVeh）")
enoughSp()
local n0 = #R.sent
T.act("deployVeh", airIt.key)
T.runUntil(function() return P.alive and P.vehicle ~= nil end, 20)
if not P.vehicle then print("   没出来，提示：" .. msgsSince(n0)) end
judge(P.vehicle, "出击：")
backToHangar()

print("② 战场出车栏（WtMatch.lua wtDeployVeh）")
-- 这条路先按步兵在主基地出生、再挪到召唤位出车：战雷式（Config.Wt.noInfantry）里不让当步兵出去（Round.lua「请在机库出击」），
--   只有放开步兵的玩法（G.allowInfantry：PvE、老测试）走得到——这里放开测它；还照召唤位那套查金币解锁（科技树买下的不走这条）：算解锁了
local unl0, pass0, inf0 = G.vehUnlocked, G.passOkFor, G.allowInfantry
G.vehUnlocked = function() return true end
G.passOkFor = function() return true end
G.allowInfantry = true
local vid
for _, p in ipairs(G.pads or {}) do
  if p.team == "atk" and p.kind == "air" and not p.heli and p.summon and p.vids then
    for _, v in ipairs(p.vids) do
      local d = AD.get(v)
      if d and not d.heli and not d.drone and (d.vMil or 0) > 150 then vid = v break end
    end
  end
  if vid then break end
end
if not vid then
  for _, p in ipairs(G.pads or {}) do
    if p.team == "atk" and p.kind == "air" then
      print(string.format("   召唤位 %s：summon=%s heli=%s 机型 %s", tostring(p.id), tostring(p.summon), tostring(p.heli), table.concat(p.vids or {}, ",")))
    end
  end
end
check(vid ~= nil, "攻方的飞机召唤位上有固定翼（" .. tostring(vid) .. "）")
enoughSp()
if vid then
  local n1 = #R.sent
  T.actAsRemote(me, "wtDeployVeh", vid)
  T.runUntil(function() return P.alive and P.vehicle ~= nil end, 20)
  if not P.vehicle then print("   没出来，提示：" .. msgsSince(n1)) end
  judge(P.vehicle, "出车栏：")
end
G.vehUnlocked, G.passOkFor, G.allowInfantry = unl0, pass0, inf0

local errs = R.errors or {}
check(#errs == 0, "没有报错（" .. #errs .. "）" .. (errs[1] and ("：" .. tostring(errs[1]):sub(1, 300)) or ""))
if T.fails > 0 then TEST_CODE = 1 end
print(T.fails == 0 and "全部通过" or ("不对 " .. T.fails .. " 条"))

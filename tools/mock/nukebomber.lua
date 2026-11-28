-- 挂核弹的飞机：出击页 / 机库卡片挂 ☢、出击全场响警报（模拟器）：python3 tools/mock/run.py tools/mock/nukebomber.lua
--   用户 11-28 夜「然后挂载核弹的飞机要在召唤界面有核弹标识 部署要全场响警报」：
--   ① 轰-6K 默认方案（炸弹）：卡片上没有 ☢；挂载换成「核」方案（弹舱一枚惊雷-1）：机库阵容卡、出击页的卡片上「☢ 挂核弹」，
--      出击页的挂载按钮写着 ☢
--   ② 开战后挂着核弹出击：服务器发 nukeBomber（全场），客户端顶上警报条（自己队琥珀色「☢ 我方核轰炸机出动」、写着机型）、汽笛响，
--      九秒后收
--   ③ 换回炸弹方案再出击：不响
local T = dofile(MOCK_DIR .. "/common.lua")
pcall(function() io.stdout:setvbuf("line") end)
local R = T.R
local check = T.check
local KEY = "cn_h6k"

T.wtMode = true
T.matchMode = true
local G = T.boot()
G.fortsHold = true
G.navyNoAI = true
G.aiVehOff = true
G.Config.Bots.minPerTeam = 0
G.Config.Match.wait = 3
T.runUntil(function() return G.worldReady end, 900)
local RS = R.services.ReplicatedStorage
local TT = R.require(RS:FindFirstChild("TechTree"))
local AD = R.require(RS:FindFirstChild("AirDefs"))

local d = AD.get("h6k")
check(d ~= nil and AD.canNuke(d), "轰-6K 有挂核弹的方案")
check(not AD.loadNuke(AD.presetLoad(d, "bomb")) and AD.loadNuke(AD.presetLoad(d, "nuke")), "炸弹方案没有核弹、「核」方案有")

local me = T.join("P1", 9931, true)
T.runUntil(function() return G.round ~= nil and G.P[me] ~= nil and G.P[me].data ~= nil end, 30)
local P = G.P[me]
local C = T.C
T.leaveMenu()
R.run(1)
local t = G.treeOf(P)
t.nat = "cn"
t.res[KEY], t.own[KEY] = true, true
local L0 = G.treeLineup(P)
local GROUND = L0[1]
G.ACT.treeLineup(P, "cn", { GROUND, KEY })
G.treePublish(P)
R.run(1)
check(G.treeLineup(P)[2] == KEY, "阵容：第一位地面车 " .. tostring(GROUND) .. "、第二位轰-6K")

local function badges()
  local n, where = 0, {}
  for _, x in ipairs(me.PlayerGui:GetDescendants()) do
    if x.Name == "NukeBadge" then
      local p = x.Parent
      n = n + 1
      where[#where + 1] = p and p.Name or "?"
    end
  end
  return n, table.concat(where, " ")
end
local it = TT.get(KEY)
print("① 卡片上的核弹标识")
if C.refreshLineup then C.refreshLineup() end
R.run(0.5)
check(C.treeNuke and C.treeNuke(it) == false, "默认方案（炸弹）：不算挂核弹")
local n0 = badges()
check(n0 == 0, "卡片上没有 ☢（" .. n0 .. "）")
-- 整备里换成「核」方案（同出击页、整备的挂载按钮：G.treeSaveLoad）
R.as("client", function() C.treeSaveLoad(KEY, AD.presetLoad(d, "nuke"), "nuke", 1, true) end)
R.run(1)
check(t.load and t.load[KEY] and t.load[KEY].p == "nuke", "服务器记下了「核」方案")
check(C.treeNuke(it) == true, "客户端认出挂着核弹")
if C.refreshLineup then C.refreshLineup() end
R.run(0.5)
local n1, w1 = badges()
check(n1 >= 1 and w1:find("Line_" .. KEY, 1, true) ~= nil, "机库阵容卡上「☢ 挂核弹」（" .. n1 .. "：" .. w1 .. "）")

print("② 进了这一局、回到出击页（召唤界面）：卡片、挂载按钮")
T.act("matchJoin", GROUND)
T.runUntil(function() return G.round.phase ~= "queue" end, 20)
T.runUntil(function() return P.vehicle ~= nil end, 20)
R.run(1)
T.remoteAs(me, "Drive", { op = "exit", hangar = true })
T.runUntil(function() return P.vehicle == nil end, 10)
T.runUntil(function() return C.wtSpawnOn and C.wtSpawnOn() end, 10, 0.1)
if C.techSelectSlot then R.as("client", function() C.techSelectSlot(2) end) end
R.run(1)
local n2, w2 = badges()
local presetBtn
for _, x in ipairs(me.PlayerGui:GetDescendants()) do if x.Name == "Preset_nuke" then presetBtn = x end end
print(string.format("   出击页：%s；☢ %d 个（%s）；挂载按钮「%s」", tostring(C.wtSpawnOn and C.wtSpawnOn()), n2, w2, presetBtn and presetBtn.Text or "?"))
check(C.wtSpawnOn and C.wtSpawnOn(), "出击页开着")
check(w2:find("Spawn_" .. KEY, 1, true) ~= nil, "出击页的卡片上「☢ 挂核弹」")
check(presetBtn ~= nil and presetBtn.Text:find("☢", 1, true) ~= nil, "出击页的挂载按钮写着 ☢")

print("③ 开战，挂着核弹出击：全场响警报")
T.runUntil(function() return G.round.phase == "battle" end, 200, 1 / 10)
do   -- 飞机要攒 SP（WtMatch）——这里测核弹本身，当作已经攒够了
  local s0 = G.wtState(P)
  s0.ground, s0.sp = true, 50000
end
P.canDeployAt = 0
local fxSeen = {}
local fx0 = G.fx
G.fx = function(e)
  if type(e) == "table" and e.k == "nukeBomber" then fxSeen[#fxSeen + 1] = e end
  return fx0(e)
end
T.act("deployVeh", KEY)
T.runUntil(function() return P.alive and P.vehicle ~= nil end, 30)
local e = P.vehicle
check(e ~= nil and e.def and e.def.id == "h6k" and e.nukeBomber == true, "坐进挂核弹的轰-6K（" .. tostring(e and e.def and e.def.id) .. "）")
check(#fxSeen == 1 and fxSeen[1].team == P.team and fxSeen[1].key == KEY, "服务器发了一次 nukeBomber（全场）：" .. #fxSeen)
R.run(0.6)
local NU = me.PlayerGui:FindFirstChild("NukeUI")
local title
for _, x in ipairs(NU and NU:GetDescendants() or {}) do
  if x:IsA("TextLabel") and x.Text == C.T("nuke.bomberOurs") then title = x end
end
check(title ~= nil and title.Parent.Visible, "顶上警报条：自己队「" .. C.T("nuke.bomberOurs") .. "」")
local sub
for _, x in ipairs(NU and NU:GetDescendants() or {}) do
  if x:IsA("TextLabel") and x.Text:find(C.T("veh.h6k") ~= "veh.h6k" and C.T("veh.h6k") or "6K", 1, true) then sub = x end
end
check(sub ~= nil, "写着是哪一架（" .. tostring(sub and sub.Text) .. "）")
check(C.nukeBomberActive and C.nukeBomberActive(), "汽笛响着")
R.run(9.5)
check(not C.nukeBomberActive(), "九秒后警报收了")

print("④ 换回炸弹方案再出击：不响")
T.remoteAs(me, "Drive", { op = "exit", hangar = true })
T.runUntil(function() return not P.alive end, 15)
local q = P.vehicle
if q and q.alive then pcall(G.removeEnt, q) end
R.run(3)
R.as("client", function() C.treeSaveLoad(KEY, AD.presetLoad(d, "bomb"), "bomb", 1, true) end)
R.run(1)
local nB = #fxSeen
P.canDeployAt = 0
local s1 = G.wtState(P)
s1.sp = 50000
if s1.ln then s1.ln[KEY] = 0 end
T.act("deployVeh", KEY)
T.runUntil(function() return P.alive and P.vehicle ~= nil end, 30)
check(P.vehicle ~= nil and P.vehicle.nukeBomber ~= true, "炸弹方案出击了（" .. tostring(P.vehicle and P.vehicle.def and P.vehicle.def.id) .. "）")
check(#fxSeen == nB, "没有响警报")
check(#R.errors == 0, "没有报错：" .. table.concat(R.errors, " | "):sub(1, 800))
T.summary()

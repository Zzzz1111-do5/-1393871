-- 机库匹配：实际按钮、退出/重排、手机英文界面和跨局的延迟请求。
-- python3 tools/mock/run.py tools/mock/queue.lua [touch]
local T = dofile(MOCK_DIR .. "/common.lua")
local R, check = T.R, T.check
R.touch = TEST_ARGS:find("touch", 1, true) ~= nil
R.locale = R.touch and "en-us" or "zh-cn"
if R.touch then R.vpW, R.vpH = 844, 390 end
T.wtMode, T.matchMode, T.mapName = true, true, "hoggar"
local G = T.boot()
G.aiVehOff, G.noEnterPrep = true, true
T.runUntil(function() return G.worldReady end, 900)
local me = T.join("Me", 9881, true)
local friend = T.join("Other", 9882, false)
local P, Q, C = G.P[me], G.P[friend], T.C
T.leaveMenu()
T.runUntil(function() return T.findNamed("HangarGo") ~= nil and C.S.phase == "queue" end, 10)
local go = T.findNamed("HangarGo")
local sub = go:FindFirstChild("GoSub")
local block = go.Parent:FindFirstChild("Match")
local meter = block:FindFirstChild("QueueProgress")
local function press()
  if R.touch then
    R.as("client", function() go.Activated:Fire({ UserInputType = R.Enum.UserInputType.Touch }, 1) end)
  else
    T.press(go)
  end
  R.run(0.6)
end
local key = G.treeLineup(P)[1]
local theirKey = G.treeLineup(Q)[1]
local function has(str, part) return str:find(part, 1, true) ~= nil end
local function textIs(zh, en) return has(block.Phase.Text, R.touch and en or zh) end
local before = sub.Text
R.workspace:SetAttribute("TerrainBusy", true)
R.workspace:SetAttribute("TerrainPct", 14)

press()
check(P.queued == key and meter.Visible, "从机库进入匹配，显示进度")
check(textIs("人机补位", "Bots fill gaps") and has(block.Phase.Text, "1/16"), "排队人数与补位说明")
check(has(sub.Text, "0:") or has(sub.Text, "1:"), "按钮显示剩余时间")
local terrain = block:FindFirstChild("TerrainStatus")
check(terrain and terrain.Visible and terrain.Text:find("%%"), "载入进度独立于排队按钮")
local oldEnd = G.round.queueEnds
T.actAs(friend, "matchJoin", theirKey)
R.run(1.1)
check(meter.Fill.Size.X.Scale > 0 and has(block.Phase.Text, "2/16"), "进度和人数随服务器刷新")
T.act("testDrive", key)
R.run(0.2)
check(P.queued == key and not P.inTest and not P.testBusy and not P.vehicle, "排队中不能同时进入试驾")
press()
check(not P.queued and not meter.Visible and sub.Text == before, "取消后立即恢复原车名，不残留匹配倒计时")
check(G.round.queueEnds == oldEnd and textIs("可加入", "Open"), "其他人仍在排队时保留原倒计时")
T.actAs(friend, "matchCancel")
check(not G.round.queueEnds, "最后一人同帧取消即停表")
T.actAs(me, "matchJoin", key)
local left = G.queueState().left
check(G.round.queueEnds > oldEnd and left == G.Config.Match.wait, "同帧重新排队有完整等待时间 " .. tostring(left))
T.actAs(me, "matchCancel")
Q.alive, Q.inTest = true, true
T.actAs(friend, "matchJoin", theirKey)
check(not Q.queued, "正在试驾时不能同时排队")
check(G.matchPlayers(Q.team) == 0, "试驾玩家不占对局人数")
Q.alive, Q.inTest = false, nil
G.round.phase = "prep"
P.canDeployAt = R.clock() + 1
T.actAs(me, "deployVeh", key)
check(P.treeQueued ~= nil, "阵亡等待期间已预约出击")
T.actAs(me, "matchLeave")
R.run(1.5)
check(not P.match and not P.treeQueued and not P.alive and not P.vehicle, "退出后旧的预约不能重新入局")
P.canDeployAt = R.clock() + 1
T.actAs(me, "deployVeh", key)
G.roundStart()
R.run(1.5)
check(not P.queued and not P.vehicle, "下一局不会执行上一局的预约")
-- 进图预加载跨帧。加载期间退出，旧回调不能继续把人放回场上。
G.round.phase, G.round.prepEnds = "prep", R.clock() + 30
P.canDeployAt, G.noEnterPrep = 0, false
T.act("deployVeh", key)
T.runUntil(function() return P.prepBusy ~= nil end, 2)
check(P.prepBusy and P.match == G.round.n, "准备期间已进入预加载")
T.actAs(me, "matchLeave")
R.run(0.8)
check(not P.prepBusy and not P.match and not P.vehicle and not P.alive, "取消预加载后没有出击")
G.round.phase = "end"
G.round.nextAt = R.clock() + 10
G.pushAll()
R.run(0.6)
T.actAs(me, "matchJoin", key)
check(P.match ~= G.round.n and not P.queued, "结算期间不会进入已结束的对局")
check(#R.errors == 0, "无模拟错误 " .. table.concat(R.errors, " | "):sub(1, 500))
T.summary()

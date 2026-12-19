-- 阿哈加尔：从排队到结算，再开下一局。覆盖三种任务、据点边界、触屏地图和机库旁观者。
-- python3 tools/mock/run.py tools/mock/objectives.lua [touch]
local T = dofile(MOCK_DIR .. "/common.lua")
local R, check = T.R, T.check
R.touch = TEST_ARGS:match("touch") ~= nil
if R.touch then R.vpW, R.vpH = 568, 320 end
T.wtMode, T.matchMode, T.mapName = true, true, "hoggar"
local G = T.boot()
G.noEnterPrep, G.aiVehOff = true, true
G.Config.Match.wait, G.Config.Round.prep = 1, 3
T.runUntil(function() return G.worldReady end, 900)
local me = T.join("Me", 8451, true)
local guest = T.join("Guest", 8452, false)
local P, Q, C = G.P[me], G.P[guest], T.C
T.leaveMenu()
local function find(name) return me.PlayerGui:FindFirstChild(name, true) end
local round = G.round
round.missionI = 1
G.roundStart()
G.setTeamOf(P, "atk")
T.act("matchJoin", G.treeLineup(P)[1])
T.runUntil(function() return P.vehicle and round.phase == "battle" end, 20)
R.run(0.3)
local meter = find("ZoneProgress")
local function diamond(id) return meter.Parent:FindFirstChild("Point_" .. id) end
check(round.mission == "dom" and C.S.mission == "dom" and #C.S.points == 3, "统治只有 B、C、D")
check(not diamond("A").Visible and diamond("B").Visible and not diamond("E").Visible, "比分条只留本局据点")
check(P.vehicle and P.alive and P.match == round.n, "参战者已入场")
local pt = G.points.C
local function move(dx)
  P.char:PivotTo(T.CF(pt.x + dx, pt.y, pt.z))
  G.roundStep(1)
  G.pushAll()
  R.run(0.06)
end
move(91)
check(not C.S.captureZone and not meter.Visible, "圈外不显示进度")
move(80)
check(C.S.captureZone == "C" and pt.cap > 0 and meter.Visible, "地面圈内 80 格可以占领")
local goal = meter.Parent:FindFirstChild("Objective")
check(goal.Text:find("正在占领", 1, true) and meter.Fill.Size.X.Scale > 0, "显示自己的占领进度 " .. goal.Text .. " " .. tostring(meter.Fill.Size.X.Scale))
if R.touch then
  local mini = C.hudParts.miniBox
  local pad = C.touchDriveUI[1]
  check(mini.Position.Y.Offset + mini.Size.Y.Offset <= pad.Position.Y.Offset, "地图和方向键分开")
  local right = C.touchDriveUI[2]
  local sc = right:FindFirstChildOfClass("UIScale")
  check(right.Position.Y.Offset - 30 * sc.Scale >= 0, "右侧按钮组没有超出屏幕")
  check(C.hudParts.crewPanel.Position.Y.Offset >= 0, "状态面板留在顶栏右侧")
end
local old = C.S
local function zoneText(cap, motion, owner, contested)
  local snap = {}
  for k, v in pairs(old) do snap[k] = v end
  snap.points = { { id = "C", owner = owner, cap = cap, prog = math.abs(cap), motion = motion,
    act = true, atk = 1, def = contested and 1 or 0 } }
  snap.captureZone = "C"
  R.as("client", function() C.S = snap C.stepHud(0.03) end)
  return goal.Text
end
check(zoneText(-0.65, 1, "def"):find("35%%") and goal.Text:find("解除敌方控制"), "先解除敌方控制")
check(zoneText(0.45, 0, "none", true):find("争夺中"), "双方同时在圈内")
check(zoneText(1, 0, "atk"):find("我方控制"), "完全占领")
C.S = old
move(100)
check(not meter.Visible and goal.Text == "", "出圈清掉进度和文字")

local map = me.PlayerGui:FindFirstChild("WtMap")
local function openMap()
  if R.touch then
    local b = find("MapExpand")
    check(b and b.Visible, "小地图可以点开")
    R.as("client", function() b.Activated:Fire({UserInputType = R.Enum.UserInputType.Touch}, 1) end)
  else
    T.tap(R.Enum.KeyCode.B)
  end
  R.run(0.1)
end
openMap()
check(C.wtMapOpen() and map.Enabled and C.menuOpen(), "展开地图时释放鼠标")
local side = map:FindFirstChild("Side", true)
local row = side:FindFirstChild("Point_C", true)
G.pushAll()
R.run(0.1)
check(row ~= nil and side:FindFirstChild("Point_C", true) == row, "有新战况也保留据点行")
check(C.mapGridRef(pt.x, pt.z) == C.gridRef(pt.x, pt.z), "大地图与小地图的坐标一致")
T.press(map:FindFirstChild("MapClose", true))
R.run(0.1)
check(not C.wtMapOpen() and C.mapRoot.Parent == C.hudParts.miniClip, "关闭后还给小地图")
openMap()

round.ticketsDef = 0
G.roundStep(0.1)
R.run(0.2)
local res = find("WtResults")
check(C.S.endReason == "tickets" and C.wtResultsOn() and res.Visible, "兵力耗尽，参战者看到本局结算")
check(not C.wtMapOpen() and not map.Enabled, "结算时收起地图")
check(Q.score == 0 and Q.roundXp == 0, "留在机库的玩家没有获得本局分数或经验")
local reason = res:FindFirstChild("Reason", true)
check(reason.Text:find("统治") and reason.Text:find("对方兵力耗尽"), "结算写清本局模式和胜负原因 " .. reason.Text)
check(res:FindFirstChild("Countdown", true).Text:find("机库"), "结算后返回机库的倒计时")
check(res:FindFirstChild("Me", true) ~= nil, "标出本人队内名次")
local body = res:FindFirstChild("Summary")
check(body.Size.X.Offset <= (R.vpW or 1280) and body.Size.Y.Offset <= (R.vpH or 720), "结算内容适配视口")
local list = {}
for i = 1, 11 do list[i] = { id = i, n = "P" .. i, s = 100 - i, t = "atk" } end
list[12] = { id = me.UserId, n = "Me", s = 1, t = "atk" }
R.as("client", function() C.onBoard(list) end)
R.run(0.1)
check(#T.texts("队内第 12 名") > 0, "超过十人仍能看到自己排第几")
round.nextAt = 0
G.roundStep(0.1)
R.run(0.3)
check(round.phase == "queue" and not res.Visible and C.hangarGui.Visible, "下一局回机库")
check(C.S.mission == "conq" and #C.S.points == 1 and not C.S.endReason, "征服只留中央据点，清空上局胜负")
round.phase = "prep"
round.prepEnds = 0
G.wtEnterMatch(Q)
G.roundStep(0.1)
round.endsAt = 0
G.roundStep(0.1)
R.run(0.2)
check(C.S.endReason == "time" and C.S.showResults == false and not res.Visible and C.hangarGui.Visible, "旁观者留在机库，不弹其他人的结算")
G.roundStart()
R.run(0.1)
check(C.S.mission == "break" and C.S.mode == "assault" and #C.S.points == 5, "突破恢复五个据点")
check(#R.errors == 0 and (C.perfErr or 0) == 0, "客户端和服务端没有脚本错误")
T.summary()

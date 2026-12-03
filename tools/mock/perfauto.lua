-- 性能面板自己弹出来（模拟器）：python3 tools/mock/run.py tools/mock/perfauto.lua
--   用户 12-01「然后就是游戏现在非常的卡」：卡在哪要看 F7 面板上的数（Mac 上 F7 还要按 Fn，多半没人按）——
--   ① Studio 里帧率连着 6 秒不到 30 帧、人在战场上：面板自己弹出来、提示一句；三分钟内不重复弹
--   ② 面板上有：服务器每帧毫秒（workspace 属性 SrvMs，服务器每秒报一次）、后台是不是在写地形、远处地形 / 流式加载 / 景物那几行
--   ③ 帧率正常不弹；上线的游戏（不是 Studio）不弹
local T = dofile(MOCK_DIR .. "/common.lua")
local R, V3, CF = T.R, T.V3, T.CF
local check = T.check
if TEST_ARGS:match("live=1") then R.notStudio = true end

T.mapName = "hoggar"
T.wtMode = true
local G = T.boot()
G.fortsHold = true
G.navyNoAI = true
G.aiVehOff = true
G.Config.Bots.minPerTeam = 0
T.runUntil(function() return G.worldReady end, 900)
local me = T.join("P1", 9301, true)
R.run(2)
local C = T.C
local pg = me:FindFirstChildOfClass("PlayerGui")
local panel = pg and pg:FindFirstChild("PerfPanel")
check(panel ~= nil and panel.Enabled == false, "有性能面板，一开始关着")
check(type(R.workspace:GetAttribute("SrvMs")) == "number", "服务器报了自己一帧多少毫秒（SrvMs = " .. tostring(R.workspace:GetAttribute("SrvMs")) .. "）")
-- 人在大厅（机库）里帧率低不弹：先查这一条
C.perfFixed = false   -- 测试台默认当帧率是假的：这里要看自动弹出
C.perfAutoOn = true   -- 12-02 晚起默认不自己弹（用户「把侧面那个统计数据的东西关掉」）：这里打开开关看弹出那套逻辑还对
for _ = 1, 10 * 8 do R.step(1 / 10) end
check(panel.Enabled == false and (C.perfAutoShown or 0) == 0, "人在机库里卡 8 秒：不弹（只在战场上弹）")
C.perfFixed = true
-- 进战场：照出击界面的路子出一辆车（同 airlong.lua）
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
local s = G.wtState(P)
s.ground, s.sp = true, 99999
G.treeBrCap = function() return 99 end
T.act("deployVeh", G.treeLineup(P)[1])
T.runUntil(function() return P.alive and P.vehicle ~= nil end, 20)
check(P.vehicle ~= nil, "出了一辆车，人在战场上")
R.run(2)
local cam = R.workspace.CurrentCamera
local cp = cam.CFrame.Position
check(G.Map.Zones.of(cp.X, cp.Z) == "battle", "镜头在战场那一块")
C.perfFixed = false

print("③ 帧率正常：不弹")
for _ = 1, 60 * 8 do R.step(1 / 60) end
check(panel.Enabled == false and (C.perfAutoShown or 0) == 0, "60 帧跑 8 秒：没弹")

print("① 帧率一直低：自己弹出来")
for _ = 1, 10 * 8 do R.step(1 / 10) end
if R.notStudio then
  check(panel.Enabled == false and (C.perfAutoShown or 0) == 0, "上线的游戏（不是 Studio）：不弹")
else
  check(panel.Enabled == true and C.perfAutoShown == 1, "10 帧跑 8 秒：面板弹出来了（" .. tostring(C.perfAutoShown) .. " 次）")
  local box = panel:FindFirstChild("Stats")
  for _ = 1, 10 do R.step(1 / 10) end
  local text = box and box.Text or ""
  print("②")
  check(text:find("服务器") ~= nil, "面板上有服务器那一行")
  check(text:find("远处地形") ~= nil or C.hoggarFarStats == nil, "面板上有远处地形那一行")
  check(text:find("流式加载") ~= nil, "面板上有流式加载那一行")
  check((C.perfDumped or 0) == 1, "弹出来以后往输出窗口打了一份面板（" .. tostring(C.perfDumped) .. " 次）")
  print(text)
  -- 关掉以后三分钟内不再弹
  R.as("client", function() panel.Enabled = false end)
  for _ = 1, 10 * 20 do R.step(1 / 10) end
  check(panel.Enabled == false and C.perfAutoShown == 1, "关掉以后接着卡 20 秒：三分钟内不重复弹")
end
local errs = R.errors or {}
check(#errs == 0, "没有报错（" .. #errs .. "）" .. (errs[1] and ("：" .. tostring(errs[1]):sub(1, 300)) or ""))
if T.fails > 0 then TEST_CODE = 1 end
print(T.fails == 0 and "全部通过" or ("不对 " .. T.fails .. " 条"))

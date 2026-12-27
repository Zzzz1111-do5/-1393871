-- 开飞机时标敌方导弹（模拟器，开服）：python3 tools/mock/run.py tools/mock/mslmarks.lua
--   用户 12-11「敌导弹要能显示 在开飞机的时候 跟战雷一样要能标记敌导弹」（B 第七十九包，MslMarks.lua）：
--   ① 左前方 2.3 公里、发动机开着的敌方导弹：红菱形落在弹上、上面「导弹」、下面距离
--   ② 8 公里外的敌方导弹：不标；友方导弹：不标
--   ③ 抛射还没点火的：800 米以内标（看得见弹体）、1.4 公里不标；一点火就标（战雷：发动机点着才出现）
--   ④ 发动机烧完：3 秒以内还标；过了 3 秒、还在 800 米外 5 公里内：不标
--   ⑤ 冲我来的（rwr）从右后方 6 公里来：画面外贴着右边画空心菱形、写距离；顶上闪「规避导弹」
--   ⑥ V 进座舱：照样标（原来座舱视角整套平显不画，弹也不标）
--   ⑦ 座舱里 U 藏界面：标记也藏；再按 U 回来
--   ⑧ P 开吊舱：不标（吊舱有自己的画面）；关了回来
--   ⑨ 下飞机：收起
local T = dofile(MOCK_DIR .. "/common.lua")
T.fpAll = true   -- 歼-20 的座舱（默认只有 M1A1、M1A2 有第一人称）
pcall(function() io.stdout:setvbuf("line") end)
local R, V3, CF, Enum = T.R, T.V3, T.CF, T.Enum
local check = T.check

local G = T.boot()
G.fortsHold = true
G.navyNoAI = true
G.aiVehOff = true
G.Config.Bots.minPerTeam = 0
T.runUntil(function() return G.worldReady end, 900)
if G.botsClear then G.botsClear() end
local me = T.join("P1", 8179, true)
T.runUntil(function() return G.round and (G.round.phase == "prep" or G.round.phase == "battle") end, 30)
local P = G.P[me]
P.team = "def"
me.Team = G.TEAM.def
me.Neutral = false
me:SetAttribute("Side", "def")
G.pushOne(P)
R.run(1)
local C = T.C
if C.menuShown and C.menuShown() then C.menuEnter() end
T.actAs(me, "deploy", "rifle", "base")
R.run(1.5)
local RS = R.services.ReplicatedStorage
local AD = R.require(RS:FindFirstChild("AirDefs"))
local cam = R.workspace.CurrentCamera
local M = AD.M

print("坐进歼-20（1500 格高，机头朝 -Z）")
local hrp = me.Character and me.Character:FindFirstChild("HumanoidRootPart")
local hp = hrp and hrp.Position or V3(G.Map.CAMP.x, 0, G.Map.CAMP.z)
local gy = G.Map.height(hp.X, hp.Z)
local p0 = V3(hp.X, gy + 1500, hp.Z)
local jet = G.spawnAircraft("def", "j20", CF(p0.X, p0.Y, p0.Z), nil, P)
for _ = 1, 3 do
  if C.fly then break end
  if P.char then P.char:PivotTo(CF(p0.X + 4, p0.Y, p0.Z)) end
  T.act("enterVeh", jet and jet.id)
  R.run(0.5)
end
local fst = C.fly
check(fst ~= nil and fst.pilot, "坐进歼-20")
if not fst then T.summary() return end
fst.ground, fst.gear, fst.gearWant = false, 0, 0
local FWD = V3(0, 0, -1)
local hold = R.Heartbeat:Connect(function()
  if C.fly then
    C.fly.cf = R.CFrame.lookAt(p0, p0 + FWD)
    C.fly.vdir, C.fly.spd, C.fly.vel = FWD, 0, V3()
  end
end)
R.run(0.5)

local function msl(team, pos, vel, wid, extra)
  local s = { kind = "missile", pos = pos, vel = vel, w = AD.W[wid or "r73"], src = { team = team, name = "AI" }, ignore = {}, life = 40 }
  for k, v in pairs(extra or {}) do s[k] = v end
  return G.launch(s)
end
local function kill(s) for _, x in ipairs(G.shots) do if x == s then x.life = 0 end end end
local function st() return C.mslMarksState() end
local function marked(id) return st().ids[id] end
local function markOf(s, id) for _, m in ipairs(s.marks) do if m.id == id then return m end end return nil end
local function edgeOf(s, id) for _, m in ipairs(s.edges) do if m.id == id then return m end end return nil end
local function km(id)   -- 客户端这发弹离我多少公里
  local f = C.flyingShots[id]
  return f and (f.p - C.fly.cf.Position).Magnitude / M / 1000 or -1
end
local function onScreen(id)   -- 客户端这发弹投到画面上（像素）
  local f = C.flyingShots[id]
  if not f then return nil end
  local sp = cam:WorldToViewportPoint(f.p)
  return sp
end

-- ① 的弹从左前方 2.3 公里横着往右飞（④ 接着用它：烧完 3 秒多时还在 5 公里以内，不会因为太远才不标）
print("① 左前方 2.3 公里、发动机开着的敌方导弹")
local m1 = msl("atk", p0 + V3(-4000, 0, -5000), V3(300, 0, 0))
R.run(0.5)
local s1 = st()
check(s1.on, "开飞机：敌导弹标记的界面开着")
check(marked(m1.id) == "seen", "标上了（" .. tostring(marked(m1.id)) .. "）")
local mk1 = markOf(s1, m1.id)
local sp1 = onScreen(m1.id)
check(mk1 ~= nil and sp1 ~= nil and math.abs(mk1.x - sp1.X) < 2 and math.abs(mk1.y - sp1.Y) < 2,
  string.format("红菱形落在弹上（菱形 %s、弹 %s）", mk1 and string.format("%.0f,%.0f", mk1.x, mk1.y) or "无", sp1 and string.format("%.0f,%.0f", sp1.X, sp1.Y) or "无"))
check(mk1 ~= nil and (mk1.name == "导弹" or mk1.name == "MISSILE"), "上面写「导弹」（" .. tostring(mk1 and mk1.name) .. "）")
local dk = mk1 and tonumber((mk1.dist or ""):match("([%d%.]+) km"))
check(dk ~= nil and math.abs(dk - km(m1.id)) < 0.02, string.format("下面写距离（%s，实际 %.2f km）", tostring(mk1 and mk1.dist), km(m1.id)))

print("② 8 公里外的敌方导弹、友方导弹：不标")
local m2 = msl("atk", p0 + V3(0, 0, -22400), V3(300, 0, 0))
local m3 = msl("def", p0 + V3(500, 0, -5600), V3(0, 0, -300))
R.run(0.4)
check(C.flyingShots[m2.id] ~= nil and km(m2.id) > 5, string.format("客户端有这发（%.1f km）", km(m2.id)))
check(marked(m2.id) == nil, "8 公里外、发动机开着：不标（看不见）")
check(C.flyingShots[m3.id] ~= nil and marked(m3.id) == nil, "友方导弹：不标")

print("③ 抛射还没点火的")
local u1 = msl("atk", p0 + V3(-300, 0, -1500), V3(250, 0, 0), "r73", { ejT = 3 })
local u2 = msl("atk", p0 + V3(300, 0, -4000), V3(250, 0, 0), "r73", { ejT = 3 })
R.run(0.4)
local fu1, fu2 = C.flyingShots[u1.id], C.flyingShots[u2.id]
check(fu1 ~= nil and fu1.burning == false and fu2 ~= nil and fu2.burning == false, "抛射还没点火：发动机没开")
check(marked(u1.id) == "seen", string.format("没点火、800 米以内（%.0f 米）：看得见弹体，标", km(u1.id) * 1000))
check(marked(u2.id) == nil, string.format("没点火、%.1f 公里：不标", km(u2.id)))
T.runUntil(function() local f = C.flyingShots[u2.id] return f == nil or f.burning end, 6)
R.run(0.05)
check(C.flyingShots[u2.id] ~= nil and C.flyingShots[u2.id].burning, "点火了")
check(marked(u2.id) == "seen", string.format("一点火就标（%.1f 公里；战雷：发动机点着才出现）", km(u2.id)))
kill(u1)
kill(u2)

print("④ 发动机烧完")
T.runUntil(function() local f = C.flyingShots[m1.id] return f == nil or f.burning == false end, 12)
local f1 = C.flyingShots[m1.id]
check(f1 ~= nil and f1.burning == false, string.format("发动机烧完了（飞了 %.1f 秒）", f1 and f1.t or -1))
R.run(1.5)
check(marked(m1.id) == "seen", string.format("灭了 1.5 秒（%.1f 公里）：还标", km(m1.id)))
T.runUntil(function() local f = C.flyingShots[m1.id] return f == nil or (f.t - (f.burnT or 0)) > 3.2 end, 5)
R.run(0.05)
local d1 = km(m1.id)
check(C.flyingShots[m1.id] ~= nil and d1 > 0.8 and d1 < 5, string.format("还在 800 米外、5 公里内（%.2f km）", d1))
check(marked(m1.id) == nil, "灭了 3 秒多：不标了（战雷：发动机停了过一会儿消失）")
kill(m1)
kill(m2)
kill(m3)

print("⑤ 冲我来的、从右后方 6 公里来")
local bp = p0 + V3(9000, 0, 14000)
local im = msl("atk", bp, (p0 - bp).Unit * 500, "aim120", { tgId = jet.id })
G.R.Drive:FireClient(me, { op = "rwr", id = im.id, w = "aim120" })
local sawEvade, eg = false, nil
for _ = 1, 24 do
  R.run(0.05)
  local s = st()
  if s.evade then sawEvade = true end
  eg = edgeOf(s, im.id) or eg
end
local vs = cam.ViewportSize
check(marked(im.id) == "mine", string.format("冲我来的（%.1f km）：标（%s）", km(im.id), tostring(marked(im.id))))
check(markOf(st(), im.id) == nil, "在身后：画面里不画菱形")
check(eg ~= nil and eg.x > vs.X * 0.5 and eg.x <= vs.X - 40 and eg.y >= 40 and eg.y <= vs.Y - 40,
  string.format("画面外：贴着右边指过去（%s，画面 %.0f×%.0f）", eg and string.format("%.0f,%.0f", eg.x, eg.y) or "无", vs.X, vs.Y))
check(eg ~= nil and (eg.dist or ""):find("km", 1, true) ~= nil, "写距离（" .. tostring(eg and eg.dist) .. "）")
check(sawEvade, "顶上闪「规避导弹」")
kill(im)
R.run(0.3)
check(marked(im.id) == nil and edgeOf(st(), im.id) == nil, "弹没了：箭头收掉")

print("⑥ V 进座舱：照样标")
local m4 = msl("atk", p0 + V3(250, 60, -5000), V3(300, 0, 0))
T.tap(Enum.KeyCode.V)
R.run(0.6)
local I = C.interiorState()
check(C.interiorOn() and I.cur ~= nil and I.cur.spec.air and I.mode == "seat", "按 V：坐进座舱（" .. tostring(I.cur and I.cur.key) .. "）")
R.run(0.1)
local s6 = st()
check(s6.on and marked(m4.id) == "seen", "座舱视角：照样标")
local mk4 = markOf(s6, m4.id)
local sp4 = onScreen(m4.id)
check(mk4 ~= nil and sp4 ~= nil and math.abs(mk4.x - sp4.X) < 2 and math.abs(mk4.y - sp4.Y) < 2,
  string.format("红菱形落在弹上（菱形 %s、弹 %s）", mk4 and string.format("%.0f,%.0f", mk4.x, mk4.y) or "无", sp4 and string.format("%.0f,%.0f", sp4.X, sp4.Y) or "无"))
local wg = me.PlayerGui:FindFirstChild("WtFlight")
check(wg == nil or not wg.Enabled, "座舱里外面那套平显不画（标记不靠它）")

print("⑦ 座舱里 U 藏界面")
T.tap(Enum.KeyCode.U)
R.run(0.2)
check(not st().on and not C.mslMarksGui.Enabled, "U 藏界面：标记也藏")
T.tap(Enum.KeyCode.U)
R.run(0.2)
check(st().on and marked(m4.id) == "seen", "再按 U：回来")
T.tap(Enum.KeyCode.V)
R.run(0.6)
check(C.interiorState().mode == nil, "再按 V：出座舱")
R.run(0.1)
check(st().on and marked(m4.id) == "seen", "第三人称：照样标")

print("⑧ P 开吊舱：不标")
T.tap(Enum.KeyCode.P)
R.run(0.3)
check(C.fly and C.fly.eo == true, "开了吊舱")
check(not st().on, "吊舱画面里：不画")
T.tap(Enum.KeyCode.P)
R.run(0.3)
check(C.fly and not C.fly.eo and st().on and marked(m4.id) == "seen", "关了吊舱：回来")
kill(m4)

print("⑨ 下飞机：收起")
hold:Disconnect()
T.remoteAs(me, "Drive", { op = "exit" })
T.runUntil(function() return C.fly == nil end, 5)
R.run(0.3)
check(C.fly == nil and not st().on, "下了飞机：不画")

T.summary()

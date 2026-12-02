-- 开飞机时远处目标的标记、按 Y 锁准星附近的目标（模拟器）：python3 tools/mock/run.py tools/mock/airmarks.lua
--   用户 12-01 深夜「而且我要能清晰看见几公里外的目标 并且锁定 目前飞机我不知道怎么 那个雷达跟摆设一样」——
--   原来没锁上以前画面里的敌机什么标记都没有（只有右边雷达屏上的小亮点、航向带上的小三角），锁一架要等波束扫到、R 选、Y 锁。
--   现在（Client/AirMarks.lua、Radar.lua G.radarAcquire、Fly.lua G.flyRadarLock）：
--   ① 4 公里外的敌机：画面上有红菱形 + 距离；3 公里外地面的敌车：红方框 + 距离；埋在地形后面的、友机、残骸不标
--   ② 准星对着的那架：框大一号、写型号，下面一行「Y 锁定」；按 Y 当场锁上（没等波束扫到、没按 R 选），锁上的那架不再画标记（归锁定框）
--   ③ 12 公里外（出了目视 10 公里）的敌机：雷达扫到以后也标出来（绿的）
--   ④ 锁不上说原因：雷达关着；准星附近那架侧着飞（置零）
local T = dofile(MOCK_DIR .. "/common.lua")
local R, V3, CF, Enum = T.R, T.V3, T.CF, T.Enum
local check = T.check

local G = T.boot()
G.fortsHold = true
G.navyNoAI = true
G.Config.Bots.minPerTeam = 0
T.runUntil(function() return G.worldReady end, 900)
local me = T.join("P1", 6511, true)
T.runUntil(function() return G.round and (G.round.phase == "prep" or G.round.phase == "battle") end, 60)
local P = G.P[me]
P.team = "atk"
me.Team = G.TEAM.atk
me.Neutral = false
me:SetAttribute("Side", "atk")
G.pushOne(P)
R.run(1)
local C = T.C
local CFr = R.CFrame
T.actAs(me, "deploy", "rifle", "base")
R.run(2)
T.runUntil(function() return G.round.phase == "battle" end, 120)
local Map = G.Map
local gy = math.max(Map.ground(0, 0), 0)
local p0 = V3(0, gy + 1500, 0)
local jet = G.spawnAircraft("atk", "j10", CF(p0.X, p0.Y, p0.Z), nil, P)
P.char:PivotTo(CF(p0.X + 4, p0.Y, p0.Z))
T.act("enterVeh", jet.id)
R.run(0.2)
local st = C.fly
check(st ~= nil and st.pilot and st.rd ~= nil, "坐进歼-10，有雷达：" .. tostring(st and st.rd and st.rd.short))
check(type(C.airMarks) == "function" and type(C.radarAcquire) == "function", "有目标标记（G.airMarks）、准星附近截获（G.radarAcquire）")
if not st or not C.airMarks then T.summary() return end
-- 摆平、朝 −Z，停在原地：每帧把飞机放回去；镜头从机尾往前看
st.ground, st.gear, st.gearWant = false, 0, 0
local hold = R.Heartbeat:Connect(function()
  if C.fly then
    C.fly.cf = CFr.lookAt(p0, p0 + V3(0, 0, -1))
    C.fly.vdir, C.fly.spd, C.fly.vel = V3(0, 0, -1), 0, V3()
  end
end)
local cam = R.workspace.CurrentCamera
local function camHold() cam.CFrame = CFr.lookAt(p0 + V3(0, 6, 40), p0 + V3(0, 0, -4000)) end
local camConn = R.RenderStepped and R.RenderStepped:Connect(camHold) or R.Heartbeat:Connect(camHold)

-- 目标：迎着飞过来的敌机（4.3 公里）、远处的敌机（12.1 公里）、地面的敌车（3.2 公里）、埋在地下的车（看不见）、友机
local function airAt(team, pos, v, model)
  local e = G.newEnt({ kind = "air", team = team, cat = "air", hp = 900, size = V3(16, 6, 24), cf = CF(pos.X, pos.Y, pos.Z), air = true })
  e.model:SetAttribute("Model", model or "su27")
  local s = { p = pos, v = v }
  R.Heartbeat:Connect(function(dt)
    if e.alive then
      -- 位置不动（标记的距离好核对），速度照 v 报（雷达按两次挪之间的位移算速度：来回挪一点）
      s.t = (s.t or 0) + dt
      local q = s.p + s.v * (math.sin(s.t * 0.8) * 0.5)
      G.moveEnt(e, CFr.lookAt(q, q + (s.v.Magnitude > 1 and s.v or V3(0, 0, 1))))
    end
  end)
  return e
end
local function vehAt(team, x, z, dy)
  local y = math.max(Map.ground(x, z), 0) + (dy or 3)
  local e = G.newEnt({ kind = "veh", team = team, cat = "tank", hp = 900, size = V3(12, 8, 22), cf = CF(x, y, z) })
  e.model:SetAttribute("Model", "t90a")
  return e
end
local foeA = airAt("def", p0 + V3(0, 0, -12000), V3(0, 0, 420), "su27")
local foeB = airAt("def", p0 + V3(3000, 600, -33800), V3(0, 0, 420), "su27")
local mate = airAt("atk", p0 + V3(-3000, 0, -9000), V3(0, 0, 300), "j10")
local tank = vehAt("def", 1200, -9000)
local buried = vehAt("def", -1500, -9000, -400)
R.run(1.5)

local function marks() return C.airMarks() end
local function markOf(e)
  for _, m in ipairs(marks()) do if m.em == e.model then return m end end
  return nil
end
local function gui(name)
  local pg = me:FindFirstChild("PlayerGui")
  local g = pg and pg:FindFirstChild("AirMarks")
  return g and g:FindFirstChild(name)
end
local function shownText(e)
  -- 画出来的那一行字：按标记的顺序找（Mark i / MarkText i）
  for i, m in ipairs(marks()) do
    if m.em == e.model then
      local t = gui("MarkText" .. i)
      return t and t.Visible and t.Text or nil, gui("Mark" .. i)
    end
  end
  return nil
end

print("① 几公里外的目标标出来")
local mA, mT = markOf(foeA), markOf(tank)
local tA, bA = shownText(foeA)
local tT, bT = shownText(tank)
print(string.format("   敌机：%s；敌车：%s", tostring(tA), tostring(tT)))
check(mA ~= nil and mA.kind == "air" and mA.vis == true and math.abs(mA.dist - 12000) < 400, "4.3 公里外的敌机有标记（" .. tostring(mA and mA.dist) .. " 格）")
check(tA ~= nil and tA:find("4%.[23]") ~= nil, "敌机标记写着距离（" .. tostring(tA) .. "）")
check(bA ~= nil and bA.Visible and bA.Rotation == 45, "敌机是菱形")
check(mT ~= nil and mT.kind == "gnd" and mT.vis == true, "3 公里外地面的敌车有标记")
check(tT ~= nil and tT:find("3%.[0-4]") ~= nil and bT ~= nil and bT.Rotation == 0, "敌车是方框、写着距离（" .. tostring(tT) .. "）")
check(markOf(buried) == nil, "埋在地形后面的不标")
check(markOf(mate) == nil, "友机不标")

print("② 准星对着的那架：写型号、「Y 锁定」，按 Y 当场锁上")
check(mA ~= nil and mA.aim == true, "准星对着的敌机框大一号")
check(tA ~= nil and #tA > 8, "写着型号（" .. tostring(tA) .. "）")
local hint = gui("LockHint")
check(hint ~= nil and hint.Visible and hint.Text == C.T("am.lockKey"), "下面一行「Y 锁定」（" .. tostring(hint and hint.Text) .. "）")
check(st.rdLock == nil, "这时还没锁")
local t0 = R.clock()
T.tap(Enum.KeyCode.Y)
R.run(0.1)
check(st.rdLock ~= nil and st.rdLock.em == foeA.model, string.format("按 Y 当场锁上了准星对着的那架（%.2f 秒，没按 R 选）", R.clock() - t0))
R.run(0.3)
check(markOf(foeA) == nil, "锁上的那架不再画标记（归锁定框）")
check(hint ~= nil and not hint.Visible, "「Y 锁定」收了")
T.tap(Enum.KeyCode.Y)
R.run(0.3)
check(st.rdLock == nil, "再按 Y 解锁")
check(markOf(foeA) ~= nil, "解锁以后标记又回来")

print("③ 出了目视距离的敌机：雷达扫到以后也标出来")
local okB = T.runUntil(function()
  local m = markOf(foeB)
  return m ~= nil and m.radar == true
end, 14, 0.1)
local mB = markOf(foeB)
check(okB and mB ~= nil and mB.vis ~= true and mB.dist > 28000, string.format("12 公里外的敌机：雷达扫到了就有标记（%.1f 公里，不在目视距离里）", (mB and mB.dist or 0) / 2.8 / 1000))

print("④ 锁不上说原因")
local toasts = {}
local toast0 = C.toast
C.toast = function(text, kind)
  toasts[#toasts + 1] = text
  if toast0 then return toast0(text, kind) end
end
T.tap(Enum.KeyCode.Zero)   -- 关雷达
R.run(0.2)
toasts = {}
T.tap(Enum.KeyCode.Y)
R.run(0.2)
check(st.rdLock == nil and toasts[1] == C.T("rd.isOff"), "雷达关着：提示打开（" .. tostring(toasts[1]) .. "）")
T.tap(Enum.KeyCode.Zero)
R.run(0.3)
-- 准星附近那架改成侧着飞（置零）；别的敌机都收掉（不然 Y 会退回去锁雷达屏上另一架，那是对的，只是这里要看提示）
for _, e in ipairs({ foeA, foeB }) do
  e.alive = false
  if e.model then e.model:Destroy() end
end
R.run(0.3)
local foeC = airAt("def", p0 + V3(0, 0, -12000), V3(420, 0, 0), "su27")
R.run(2.5)
toasts = {}
T.tap(Enum.KeyCode.Y)
R.run(0.2)
print("   提示：" .. tostring(toasts[1]))
check(st.rdLock == nil or st.rdLock.em ~= foeC.model, "侧着飞的那架锁不上")
check(toasts[1] == C.T("rd.whyNotch"), "提示侧着飞被滤掉了（" .. tostring(toasts[1]) .. "）")
hold:Disconnect()
camConn:Disconnect()
check(#R.errors == 0, "没有报错：" .. table.concat(R.errors, " | "):sub(1, 800))
T.summary()

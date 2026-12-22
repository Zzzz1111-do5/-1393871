-- 防空车雷达照战雷 + 拦截来袭弹药 + 飞机平显的跟踪框 / 来袭导弹标识（模拟器，开服）：python3 tools/mock/run.py tools/mock/aaradar.lua
--   用户 12-02「雷达开机要有一个扫描图 圆形的雷达图 不同雷达的能力要有不一样的区别 去查战雷的资料」「这个目标跟踪和锁定框我没有在游戏里看到」
--     「防空车拦截机制还原战雷」「拦截导弹这些」「包括敌导弹要有标识」：
--   ① 猎豹 1A2：雷达屏是圆的（AaRadar，正北朝上）、扫描线在转；前方 3 公里多的敌机：扫描线扫过去才更新亮点（一秒一次，不是一直看得见）
--   ② 各车雷达不一样（GroundRadars，战雷的数）：猎豹 15 / 15 公里、跟踪区 ±100°、俯仰 15°；铠甲 50 / 30 公里、俯仰 60°；M163 没有搜索
--   ③ 俯仰覆盖：头顶 45° 的敌机搜索雷达扫不到（不出亮点），准星对着它按 Q 跟踪雷达照样锁得住
--   ④ R 选目标（跟踪区里的雷达目标）、Q 锁定；车后面的（出了跟踪区）锁不住（arc）
--   ⑤ 锁着的飞出跟踪距离：先记忆（MEM），两秒以后丢锁
--   ⑥ 来袭的敌方导弹：雷达看得见（雷达屏上的弹药、画面里框上写「来袭」），Q 锁得住（锁定号 s<弹号>）；
--      服务器：炮弹扫过它就打掉、爆炸波及也打掉；地空导弹追它的替身（G.shotProxy）把它炸掉
--   ⑦ 飞机：敌方导弹冲我来（服务器 rwr）——平显上红菱形、「导弹」、距离；顶上闪「规避导弹」
--   ⑧ 飞机：边扫边跟（8 换 TWS）指定的航迹画锁定框（距离、接近速度）
local T = dofile(MOCK_DIR .. "/common.lua")
pcall(function() io.stdout:setvbuf("line") end)
local R, V3, CF, Enum = T.R, T.V3, T.CF, T.Enum
local check = T.check
local function clamp(x, a, b) return x < a and a or (x > b and b or x) end

local G = T.boot()
G.fortsHold = true
G.navyNoAI = true
G.aiVehOff = true
G.Config.Bots.minPerTeam = 0
T.runUntil(function() return G.worldReady end, 900)
if G.botsClear then G.botsClear() end
local me = T.join("P1", 8131, true)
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
local VD = R.require(RS:FindFirstChild("VehDefs"))
local GR = R.require(RS:FindFirstChild("GroundRadars"))
local AD = R.require(RS:FindFirstChild("AirDefs"))
local Map = G.Map
local cam = R.workspace.CurrentCamera

print("② 各车雷达（战雷的数）")
do
  local g, p, m = GR.of("gepard1a2"), GR.of("pantsir"), GR.of("m163")
  check(g and g.search and g.km == 15 and g.tkm == 15 and g.arc == 100 and g.el == 15 and g.per == 1 and g.iff and g.mun,
    "猎豹 1A2：搜索 15 公里、跟踪 15 公里、跟踪区 ±100°、俯仰 15°、一秒一圈、敌我识别、看得见弹药")
  check(p and p.km == 50 and p.tkm == 30 and p.el == 60 and p.per == 2 and p.range > g.range and p.eo ~= nil, "铠甲-S1：搜索 50 公里（2 秒一圈、俯仰 60°）、跟踪 30 公里、光电 23 公里")
  check(m and not m.search and m.tkm == 7 and not m.iff, "M163：没有搜索雷达、7 公里测距跟踪")
end

local VEH = "gepard1a2"
print("① 坐上猎豹 1A2：圆形雷达屏、扫描线扫过才更新")
local def = VD.get(VEH)
local hrp = me.Character and me.Character:FindFirstChild("HumanoidRootPart")
local hp = hrp and hrp.Position or V3(Map.CAMP.x, 0, Map.CAMP.z)
local bx, bz = hp.X + 16, hp.Z
for k = 0, 23 do
  local a = k / 24 * math.pi * 2
  local x, z = hp.X + math.cos(a) * 20, hp.Z + math.sin(a) * 20
  if Map.isLand(x, z) and Map.slope(x, z) < 0.2 then bx, bz = x, z break end
end
local e = G.newVehicle("def", VEH, G.vehBaseAt(def, bx, bz, V3(0, 0, -1)))
if hrp then me.Character:PivotTo(CF(bx + def.W / 2 + 4, Map.height(bx, bz) + 3, bz)) end
R.run(0.5)
T.act("enterVeh", e.id)
R.run(1)
local st = C.drive
if not (P.vehicle == e and st ~= nil) then
  local h2 = me.Character and me.Character:FindFirstChild("HumanoidRootPart")
  print(string.format("   没坐上：活着 %s、人在 %s、车在 %s", tostring(P.alive), tostring(h2 and h2.Position), tostring(e and e.root and e.root.Position)))
end
check(P.vehicle == e and st ~= nil, "坐上了 " .. VEH)
if not st then T.summary() return end
T.runUntil(function() return G.round.phase == "battle" end, 60)
T.runUntil(function() local pw = C.aaRadarPower and C.aaRadarPower() return pw == "on" or pw == "none" end, 12, 0.1)   -- 坐进来先开机自检、预热（12-02）
local base = st.root * CF(0, -def.H / 2, 0)
local fwd = V3(base.LookVector.X, 0, base.LookVector.Z).Unit
local right = V3(-fwd.Z, 0, fwd.X)
local gy = Map.height(bx, bz)
local o0 = V3(bx, gy, bz)
-- 敌机（同 aafcs.lua 的做法：每帧按速度挪）
local foes = {}
local function newFoe(p, v, model)
  local f = G.newEnt({ kind = "air", team = "atk", cat = "air", hp = 900, size = V3(16, 6, 24), cf = R.CFrame.lookAt(p, p + (v.Magnitude > 1 and v or fwd)), air = true })
  f.model:SetAttribute("Model", model or "j20")
  local rec = { e = f, p = p, v = v }
  table.insert(foes, rec)
  return rec
end
local conn = R.Heartbeat:Connect(function(dt)
  for _, r in ipairs(foes) do
    if r.e.alive then
      r.p = r.p + r.v * dt
      G.moveEnt(r.e, R.CFrame.lookAt(r.p, r.p + (r.v.Magnitude > 1 and r.v or fwd)))
      r.e.vel = r.v
    end
  end
end)
local function lookAt(p)
  local d = (p - cam.CFrame.Position).Unit
  st.camYaw = math.atan2(-d.X, -d.Z)
  st.camPitch = clamp(math.asin(d.Y), -0.75, 1.2)
end
-- 前方 9000 格（约 3.2 公里）、高 1400 格（俯仰约 9°：在 15° 以内）、横着飞（径向速度不低：不在地杂波里，离地也高）
local A = newFoe(o0 + fwd * 9000 + V3(0, 1400, 0), right * 160 + fwd * -120)
lookAt(A.p)
R.run(1.5)
local gui = me.PlayerGui:FindFirstChild("AaFcs")
local ppi = gui and gui:FindFirstChild("AaRadar")
check(gui ~= nil and gui.Enabled and ppi ~= nil, "火控和雷达屏开着")
check(ppi and ppi:FindFirstChildOfClass("UICorner") ~= nil and math.abs(ppi.Size.X.Offset - ppi.Size.Y.Offset) < 1, "雷达屏是圆的")
local sw = ppi and ppi:FindFirstChild("AaSweep")
local r0 = sw and sw.Rotation
R.run(0.3)
local r1 = sw and sw.Rotation
check(sw ~= nil and sw.Visible and r0 ~= r1, string.format("扫描线在转（%.0f° → %.0f°）", r0 or -1, r1 or -1))
-- 亮点只在扫描线扫过时更新：记下 4 秒里更新的时刻，间隔约一秒（一圈）
local aid = A.e.model:GetAttribute("EntId") or A.e.model.Name
local times, lastU = {}, nil
for _ = 1, 160 do
  R.run(1 / 40)
  local b = C.aaRadarDbg().blip[aid]
  if b and b.t ~= lastU then
    lastU = b.t
    table.insert(times, b.t)
  end
end
local gaps = {}
for i = 2, #times do gaps[#gaps + 1] = string.format("%.2f", times[i] - times[i - 1]) end
local okGap = #times >= 3
for i = 2, #times do if math.abs((times[i] - times[i - 1]) - 1) > 0.2 then okGap = false end end
check(okGap, "扫描线扫过才更新：4 秒更新了 " .. #times .. " 次，间隔 " .. table.concat(gaps, " / ") .. " 秒（一秒一圈）")
local nBlip = 0
for _, f in ipairs(ppi:GetChildren()) do if f.Name == "AaBlip" and f.Visible then nBlip = nBlip + 1 end end
check(nBlip >= 1, "雷达屏上有亮点（" .. nBlip .. "）")

print("③ 俯仰覆盖：头顶 45° 的搜索雷达扫不到，准星对着它 Q 跟踪雷达照样锁")
local B = newFoe(o0 + fwd * 2500 + V3(0, 2500, 0), right * 120)
local bid = B.e.model:GetAttribute("EntId") or B.e.model.Name
R.run(2.5)
check(C.aaRadarDbg().blip[bid] == nil, "头顶 45° 的：搜索雷达（俯仰 15°）扫不到")
lookAt(B.p + B.v * 0.4)
R.run(0.8)
lookAt(B.p + B.v * 0.2)
R.run(0.1)
T.tap(Enum.KeyCode.Q)
R.run(0.2)
local fs = C.aaFcsState()
check(fs.lockId == bid, "准星对着它按 Q：跟踪雷达锁上了（" .. tostring(fs.lockId) .. "）")
T.tap(Enum.KeyCode.Q)
R.run(0.2)
check(C.aaFcsState().lockId == nil, "再按 Q 解锁")
B.e.alive = false
G.removeEnt(B.e)

print("④ R 选目标、Q 锁定；车后面的（出了跟踪区）锁不住")
lookAt(A.p)
R.run(1.2)
T.tap(Enum.KeyCode.R)
R.run(0.1)
fs = C.aaFcsState()
check(fs.selId == aid, "R 选中了跟踪区里的那架（" .. tostring(fs.selId) .. "）")
T.tap(Enum.KeyCode.Q)
R.run(0.3)
fs = C.aaFcsState()
check(fs.lockId == aid and not fs.mem, "Q 锁定选中的")
local lsq = ppi:FindFirstChild("AaLockSq")
check(lsq ~= nil and lsq.Visible, "雷达屏上锁着的套方框")
T.tap(Enum.KeyCode.Q)
R.run(0.2)
local Cb = newFoe(o0 - fwd * 6000 + V3(0, 1200, 0), right * 150)
local cid = Cb.e.model:GetAttribute("EntId") or Cb.e.model.Name
R.run(1.5)
local okC, whyC = C.aaRadarTrackOk(cid)
check(okC == false and whyC == "arc", "车后面的那架：出了跟踪区（炮塔左右 100°）锁不住（" .. tostring(whyC) .. "）")
Cb.e.alive = false
G.removeEnt(Cb.e)

print("⑤ 锁着的飞出跟踪距离：先记忆，两秒后丢锁")
lookAt(A.p)
R.run(0.5)
C.aaRadarLock()
R.run(0.2)
check(C.aaFcsState().lockId == aid, "锁上了")
A.p = o0 + fwd * 46000 + V3(0, 1400, 0)   -- 跟踪雷达 15 公里（12-05 起量程是真实公里：42000 格）以外
R.run(0.4)
fs = C.aaFcsState()
check(fs.lockId == aid and fs.mem == true, "跟不住了：先按记忆外推（MEM，锁还在）")
R.run(2.4)
check(C.aaFcsState().lockId == nil, "两秒还没找回来：丢锁")
A.p = o0 + fwd * 9000 + V3(0, 1400, 0)

print("⑥ 来袭的敌方导弹：雷达看得见、锁得住，打得下来")
local function enemyMissile(p, v)
  return G.launch({ kind = "missile", pos = p, vel = v, w = AD.W.agm65, src = { team = "atk", name = "AI" }, ignore = {}, life = 30 })
end
-- 12-05：4500 → 3600 格。画框要在所选武器射程的 1.6 倍以内（炮：约 3800 格）；这枚靶弹没有服务器的导引步（不发校正），
--   客户端照发动机自己往前推——原来的推力模型一秒多就把它推进 3800 格以内，照战雷卡的推力（慢得多）推不进去
local m1p = o0 + fwd * 3600 + right * 300 + V3(0, 700, 0)   -- 弹药截面小：猎豹看得见 / 锁得住的距离 × 0.45（15 公里 × 0.45 ≈ 18900 格）
local m1 = enemyMissile(m1p, (o0 - m1p).Unit * 120)   -- 慢一点（测锁定、显示）
R.run(1.6)
local dbg = C.aaRadarDbg()
local munT = nil
for _, t in ipairs(dbg.list) do if t.mun and t.id == "s" .. m1.id then munT = t end end
check(munT ~= nil and dbg.blip[munT.id] ~= nil, "敌方导弹在雷达目标里、扫描线扫到了（" .. tostring(munT and munT.id) .. "）")
local tagOk = false
for _, f in ipairs(gui:GetChildren()) do
  if f:IsA("Frame") and f.Visible then
    for _, l in ipairs(f:GetChildren()) do
      if l:IsA("TextLabel") and l.Visible and (l.Text:find("来袭", 1, true) or l.Text:find("INBOUND", 1, true)) then tagOk = true end
    end
  end
end
check(tagOk, "画面里它的框上写着「来袭」")
lookAt(m1.pos)
R.run(0.3)
lookAt(m1.pos)
C.aaRadarLock()
R.run(0.2)
fs = C.aaFcsState()
check(fs.lockId == "s" .. m1.id, "Q 锁住了来袭的导弹（" .. tostring(fs.lockId) .. "）")
-- 服务器：一发炮弹正好扫过它
local k0 = G.munKills or 0
local mu = m1.vel.Unit
G.launch({ kind = "shell", pos = m1.pos + mu * 40, vel = -mu * 900, w = { dmg = 30, splash = 3, cal = 0.3 }, src = { team = "def", P = P, name = "P1" }, ignore = {}, life = 2 })   -- 迎面一发
R.run(0.3)
local alive1 = false
for _, s in ipairs(G.shots) do if s == m1 then alive1 = true end end
check((G.munKills or 0) > k0 and not alive1, "炮弹扫过来袭导弹：打掉了（拦截 " .. tostring(G.munKills) .. "）")
R.run(0.3)
check(C.aaFcsState().lockId == nil, "打掉了：锁定解除")
-- 爆炸波及
local m2p = o0 + fwd * 5000 + V3(0, 800, 0)
local m2 = enemyMissile(m2p, (o0 - m2p).Unit * 300)
R.run(0.1)
local k1 = G.munKills or 0
G.explode(m2.pos + V3(3, 0, 0), { dmg = 60, splash = 10 }, { team = "def", name = "P1" })
R.run(0.2)
check((G.munKills or 0) > k1, "旁边的爆炸（地空导弹近炸、空爆弹）把它也打掉了")
-- 地空导弹追导弹（替身目标）
local m3p = o0 + fwd * 7000 + V3(0, 1500, 0)
local m3 = enemyMissile(m3p, (o0 - m3p).Unit * 250)
R.run(0.1)
local px = G.shotProxy("s" .. m3.id, "def")
check(px ~= nil and px.alive and px.mun, "来袭导弹有替身目标（地空导弹的导引追它）")
local k2 = G.munKills or 0
local sam = AD.W.s57e6 or AD.W.aim120
local lp = o0 + V3(0, 30, 0)
G.launch({ kind = "missile", pos = lp, vel = (m3.pos - lp).Unit * 300, w = sam, src = { team = "def", P = P, name = "P1" }, ignore = {}, life = 20,
  step = G.airGuideMissile, age = 0, tgt = px, tgId = px.id })
T.runUntil(function() return (G.munKills or 0) > k2 end, 15, 1 / 30)
check((G.munKills or 0) > k2 and not px.alive, "地空导弹追上去把来袭导弹炸掉了")
conn:Disconnect()
for _, r in ipairs(foes) do if r.e.alive then G.removeEnt(r.e) end end

print("⑦⑧ 飞机：来袭导弹标识、边扫边跟的跟踪框")
T.remoteAs(me, "Drive", { op = "exit" })   -- 下车（同 gradar.lua 的做法；G.ACT.exitVeh 只管步兵那边）
T.runUntil(function() return P.vehicle == nil end, 5)
R.run(1)
local p0 = V3(o0.X, gy + 1500, o0.Z)
local jet = G.spawnAircraft("def", "j20", CF(p0.X, p0.Y, p0.Z), nil, P)
for _ = 1, 3 do
  if C.fly then break end
  if P.char then P.char:PivotTo(CF(p0.X + 4, p0.Y, p0.Z)) end
  T.act("enterVeh", jet and jet.id)
  R.run(0.5)
end
local fst = C.fly
if not fst then
  print(string.format("   没坐进：活着 %s、车 %s、飞机 %s、P.vehicle %s", tostring(P.alive), tostring(P.vehicle and P.vehicle.id), tostring(jet and jet.id), tostring(P.vehicle == jet)))
end
check(fst ~= nil and fst.pilot, "坐进歼-20")
if not fst then T.summary() return end
fst.ground, fst.gear, fst.gearWant = false, 0, 0
local hold = R.Heartbeat:Connect(function()
  if C.fly then
    C.fly.cf = R.CFrame.lookAt(p0, p0 + V3(0, 0, -1))
    C.fly.vdir, C.fly.spd, C.fly.vel = V3(0, 0, -1), 0, V3()
  end
end)
local wgui = me.PlayerGui:FindFirstChild("WtFlight")
-- ⑦ 敌方导弹冲我来（服务器的告警同 Air.lua：rwr 带弹号）
local mp = p0 + V3(600, 200, -9000)
local im = G.launch({ kind = "missile", pos = mp, vel = (p0 - mp).Unit * 500, w = AD.W.aim120, src = { team = "atk", name = "AI" }, ignore = {}, life = 30, tgId = jet.id })
G.R.Drive:FireClient(me, { op = "rwr", id = im.id, w = "aim120" })
local sawMark, sawName, sawDist, sawEvade = false, nil, nil, false
local mgui = me.PlayerGui:FindFirstChild("MslMarks")   -- 第七十九包：敌导弹标记从 WtFlight 挪到 MslMarks（座舱视角也画）
check(mgui ~= nil, "有敌导弹标记的界面（MslMarks）")
for _ = 1, 30 do
  R.run(0.05)
  for _, f in ipairs(mgui and mgui:GetChildren() or {}) do
    if f.Name == "WtMslMark" and f.Visible then sawMark = true end
    if f.Name == "WtMslName" and f.Visible then sawName = f.Text end
    if f.Name == "WtMslDist" and f.Visible then sawDist = f.Text end
    if f.Name == "WtEvade" and f.Visible then sawEvade = true end
  end
end
check(sawMark, "平显上来袭导弹一个红菱形")
check(sawName == "导弹" or sawName == "MISSILE", "写着「导弹」（" .. tostring(sawName) .. "）")
check(sawDist ~= nil and sawDist:find("km", 1, true) ~= nil, "下面写距离（" .. tostring(sawDist) .. "）")
check(sawEvade, "顶上闪「规避导弹」")
for i, s in ipairs(G.shots) do if s == im then s.life = 0 end end
-- ⑧ 边扫边跟：前方迎头飞来的敌机，8 换 TWS、R 指定航迹 → 锁定框（距离、接近速度）
local F = G.newEnt({ kind = "air", team = "atk", cat = "air", hp = 900, size = V3(16, 6, 24), cf = CF(p0.X, p0.Y, p0.Z - 5000), air = true })
F.model:SetAttribute("Model", "f15")
local fp = p0 + V3(0, 0, -5000)
local fconn = R.Heartbeat:Connect(function(dt)
  if F.alive then
    fp = fp + V3(0, 0, 200) * dt
    if fp.Z > p0.Z - 2500 then fp = p0 + V3(0, 0, -5000) end
    G.moveEnt(F, R.CFrame.lookAt(fp, fp + V3(0, 0, 1)))
    F.vel = V3(0, 0, 200)
  end
end)
R.run(2)
T.tap(Enum.KeyCode.Eight)   -- RWS → TWS
R.run(0.2)
local mode = C.radarState and C.radarState().mode
check(mode == "tws", "8 换到边扫边跟（" .. tostring(mode) .. "）")
T.runUntil(function() return #(C.radarTwsTracks(fst)) > 0 end, 12)
check(#(C.radarTwsTracks(fst)) > 0, "建了航迹")
T.tap(Enum.KeyCode.R)
R.run(0.3)
local box = wgui:FindFirstChild("WtLockBox")
local rng = box and box:FindFirstChild("Range")
check(box ~= nil and box.Visible and rng and rng.Text:find("km", 1, true) ~= nil, "指定的航迹画了锁定框、写着距离（" .. tostring(rng and rng.Text) .. "）")
local vc = box and box:FindFirstChild("Closure")
check(vc and vc.Text:find("m/s", 1, true) ~= nil, "写着接近速度（" .. tostring(vc and vc.Text) .. "）")
fconn:Disconnect()
hold:Disconnect()
T.summary()

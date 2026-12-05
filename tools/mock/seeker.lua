-- 空空弹的导引头、锁定圈照战雷（模拟器）：python3 tools/mock/run.py tools/mock/seeker.lua
--   用户 11-28 夜「然后目前飞机驾驶的导弹ui不够还原战雷 我们的锁定圈貌似比战雷小 你去对照一下以及各种音效以及锁定机制」
--   「我记得有雷达锁定和导弹火控锁定两种吧 有时候那个大环会变红」（对照战雷官方 wiki「Infrared Missiles in War Thunder」和截图）：
--   ① 红外弹（F-16C 的 AIM-9X）：小圈是导引头的截获圈，约占屏幕高的 8～9%（原来固定 26 像素）；目标在大圈里、小圈外——不截获（原来大圈里自动挑）
--   ② 目标进了小圈：截获（嗡嗡变响）、锁定时间到了锁上——大圈、小圈一起变红，小圈套在目标上，底下写「导引头：已锁定」
--   ③ 能离轴的导引头锁上以后自己跟着目标转：目标偏到 25°（大圈里）照旧锁着，小圈跟着目标
--   ④ 目标出了大圈：不能发射（圈变白），过一会儿丢锁
--   ⑤ 雷达弹（AIM-120）：雷达锁上（Alt+F）小圈马上跳到目标上（白的）——导弹还没锁上；锁定时间到了两个圈一起变红（「大环变红」）
--   ⑥ 旧式不能离轴的（歼-6 的霹雳-2）：只有一个圈；锁上以后目标出了这个圈就丢
--   ⑦ 不锁发射（「然后有的导弹不需要雷达锁定就能发射吧」）：主动雷达弹「疯狗」打出去，飞一段自己开导引头咬上前方的敌机；
--      红外弹打出去自己盯着前方找；半主动雷达弹（要发射机的雷达一直照着）没锁打不出去、提示要雷达锁定
local T = dofile(MOCK_DIR .. "/common.lua")
pcall(function() io.stdout:setvbuf("line") end)
local R, V3, CF = T.R, T.V3, T.CF
local check = T.check

local G = T.boot()
G.fortsHold = true
G.navyNoAI = true
G.Config.Bots.minPerTeam = 0
T.runUntil(function() return G.worldReady end, 900)
local me = T.join("P1", 6531, true)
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
local AD = R.require(R.services.ReplicatedStorage:FindFirstChild("AirDefs"))
local gy = math.max(G.Map.ground(0, 0), 0)
local p0 = V3(0, gy + 1500, 0)

-- 换一架（同 radar.lua 的 fly2：空格下飞机，新的一架摆在旁边，人挪过去坐进去）
local holdP = p0
local nBoard = 0
local function board(id)
  if C.fly and P.vehicle then
    T.tap(R.Enum.KeyCode.Space)
    R.run(1)
  end
  if not P.alive then T.actAs(me, "deploy", "rifle", "base") R.run(2) end
  holdP = p0 + V3(nBoard * 300, 0, 0)
  nBoard = nBoard + 1
  local jet = G.spawnAircraft("atk", id, CF(holdP.X, holdP.Y, holdP.Z), nil, P)
  P.char:PivotTo(CF(holdP.X + 4, holdP.Y, holdP.Z))
  R.run(0.2)
  if jet then T.act("enterVeh", jet.id) end
  R.run(0.4)
  return C.fly, jet
end
-- 机头朝 −Z 钉在原地（测锁定，不管飞）；holdDir：机头朝哪（测太阳的时候抬头）
local holdDir = V3(0, 0, -1)
local hold = R.Heartbeat:Connect(function()
  if C.fly then
    C.fly.cf = CFr.lookAt(holdP, holdP + holdDir)
    C.fly.vdir, C.fly.spd, C.fly.vel = holdDir, 0, V3()
    C.fly.ground, C.fly.gear, C.fly.gearWant = false, 0, 0
  end
end)
-- 敌机：放在机头前 dist 格、偏 az 度（往右为正），迎头飞（不置零）；红外弹锁得到的距离近（AIM-9X 1900 格、霹雳-2 1100 格）
local foe = G.newEnt({ kind = "air", team = "def", cat = "air", hp = 900, size = V3(16, 6, 24), cf = CF(p0.X, p0.Y, p0.Z - 3000), air = true })
foe.model:SetAttribute("Model", "su27")
local foeP = p0 + V3(0, 0, -3000)
local foeMove = false   -- 雷达看多普勒：要真的在动（钉在原地只给速度，雷达当它置零看不见）；测红外的时候钉住
local foeAway = false   -- 背对着我飞（给我看尾喷口）：只能后半球的导引头要这样才锁得上
local conn = R.Heartbeat:Connect(function(dt)
  if foe.alive then
    local v = (holdP - foeP).Unit * 150
    if foeAway then v = -v end
    if foeMove then foeP = foeP + v * (dt or 1 / 60) end
    G.moveEnt(foe, CFr.lookAt(foeP, foeP + v))
    foe.vel = v
  end
end)
local function putFoe(az, dist)
  local a = math.rad(az)
  foeP = holdP + V3(math.sin(a), 0, -math.cos(a)) * (dist or 3000)
  R.run(0.05)
end
local function ui(name)   -- 平显上的圈、字（T.findNamed 只找按钮）
  for _, d in ipairs(me.PlayerGui:GetDescendants()) do if d.Name == name then return d end end
end
local function strokeOf(f)
  for _, c in ipairs(f and f:GetChildren() or {}) do if c.ClassName == "UIStroke" then return c end end
end
local RED = nil
local function isRed(col) return col and col.R > 0.8 and col.G < 0.5 and col.B < 0.5 end
local function isWhite(col) return col and col.R > 0.85 and col.G > 0.85 and col.B > 0.85 end
local function isGreen(col) return col and col.G > 0.7 and col.R < 0.6 and col.B < 0.6 end
-- 开导引头、跳过冷却（12-05 照战雷：选上红外弹导引头是关的，R 开，冷却一秒）
local function seekOn()
  if C.flySeeker() == "off" then T.tap(R.Enum.KeyCode.R) R.run(0.05) end
  C.flySeekerSkipWarm()
  R.run(0.1)
end
local function scr(p)
  local cam = R.workspace.CurrentCamera
  local v = cam:WorldToViewportPoint(p)
  return v.X, v.Y
end
local function near2(f, p, tol)
  local x, y = scr(p)
  local fx, fy = f.Position.X.Offset, f.Position.Y.Offset
  return math.abs(fx - x) < tol and math.abs(fy - y) < tol, string.format("圈 (%.0f, %.0f) 目标 (%.0f, %.0f)", fx, fy, x, y)
end
local function slotOf(st, pred)
  for i, w in ipairs(st.wl or {}) do
    local ww = AD.W[w]
    if ww and pred(ww) then return i end
  end
end

print("① 红外弹：小圈是截获圈，大圈里、小圈外的不截获")
local st = board("f16")
check(st ~= nil and st.pilot, "坐进 F-16C")
if not st then T.summary() return end
local sI = slotOf(st, function(w) return w.kind == "aam" and w.seeker ~= "radar" end)
check(sI ~= nil, "挂着红外弹（" .. tostring(sI and st.wl[sI]) .. "）")
st.wi = sI
local wI = AD.W[st.wl[sI]]
putFoe(1.5, 1500)
R.run(1)
local head, cone = ui("SeekerHead"), ui("SeekerCone")
local sel = ui("WtSeeker")
-- 12-05 照战雷官方文档：先开导引头——选上弹是关的（没有圈、目标在正前方也不锁），R 开；冷却一秒（圈常亮、还不锁）；之后才看得见
check(C.flySeeker() == "off" and not (head and head.Visible) and st.lock == nil, "选上红外弹：导引头关着——没有圈、正前方的目标也不锁")
check(sel and sel.Text:find(C.T("wt.seekOff"), 1, true) ~= nil, "底下写「导引头：关闭」（" .. tostring(sel and sel.Text) .. "）")
T.tap(R.Enum.KeyCode.R)
R.run(0.3)
check(C.flySeeker() == "warm" and head.Visible and st.lock == nil, "按 R 开导引头：先冷却——圈出来了、还不锁")
check(sel.Text:find(C.T("wt.seekWarm"), 1, true) ~= nil, "底下写「导引头：冷却中」（" .. tostring(sel.Text) .. "）")
R.run(AD.IR.warm)
check(C.flySeeker() == "on" and st.lock ~= nil and st.lock.em == foe.model and st.lockT >= (wI.lockTime or 1), "冷却完（" .. AD.IR.warm .. " 秒）：正前方的目标立刻锁上（没有锁定进度）")
T.tap(R.Enum.KeyCode.R)
R.run(0.2)
check(C.flySeeker() == "off" and st.lock == nil, "再按 R：关了，丢掉咬着的")
putFoe(15, 1500)
seekOn()
R.run(1)
T.runUntil(function() return head.Visible end, 1, 0.03)   -- 搜索时小圈一闪一闪：等它亮的那一下
check(head and head.Visible and cone and cone.Visible, "大圈、小圈都在")
local vh = R.workspace.CurrentCamera.ViewportSize.Y
local dHead = head and head.Size.X.Offset or 0
print(string.format("   小圈直径 %.0f 像素（屏幕高 %.0f 的 %.1f%%）、大圈直径 %.0f 像素；%s 的离轴角 %d°", dHead, vh, 100 * dHead / vh, cone and cone.Size.X.Offset or 0, st.wl[sI], wI.cone))
check(dHead / vh > 0.075 and dHead / vh < 0.12, "小圈约占屏幕高的 8～9%（战雷截图；原来 26 像素）")
check(st.lock == nil, "目标偏 15°（大圈里、小圈外）：导引头不截获（原来大圈里自动挑）")
check(sel and sel.Text:find(C.T("wt.seekOn"), 1, true) ~= nil, "底下写「导引头：开启」（" .. tostring(sel and sel.Text) .. "）")
check(isGreen(strokeOf(head) and strokeOf(head).Color) and isGreen(strokeOf(cone) and strokeOf(cone).Color), "没锁：两个圈都是绿的（战雷：绿圈，锁上变红）")
do   -- 搜索的时候小圈一闪一闪（官方文档：冷却完圈开始闪）
  local seen, hid = false, false
  for _ = 1, 30 do
    R.run(0.05)
    if head.Visible then seen = true else hid = true end
  end
  check(seen and hid, "没锁上：小圈一闪一闪")
end

print("② 目标进了小圈：截获、锁上，两个圈变红")
putFoe(1.5, 1500)
R.run(0.3)
check(st.lock ~= nil and st.lock.em == foe.model, "截获（目标在小圈里）")
check(st.lock ~= nil and st.lockT >= (wI.lockTime or 1), "进圈就锁上（" .. string.format("%.2f 秒", st.lockT or 0) .. "；战雷没有锁定进度）")
R.run(0.3)
check(isRed(strokeOf(head).Color) and isRed(strokeOf(cone).Color), "大圈、小圈一起变红")
local okP, why = near2(head, foeP, 25)
check(okP, "小圈套在目标上（" .. why .. "）")
check(sel.Text:find(C.T("wt.seekLock"), 1, true) ~= nil, "底下写「导引头：已锁定」")

print("③ 能离轴：锁上以后目标偏到 25°（大圈里）照旧锁着、小圈跟着")
for a = 3, 25, 2 do putFoe(a, 1500) end
R.run(0.4)
check(st.lock ~= nil and not st.lock.out and st.lockT >= (wI.lockTime or 1), "目标偏 25°：照旧锁着")
okP, why = near2(head, foeP, 30)
check(okP and isRed(strokeOf(head).Color), "小圈跟着目标、红的（" .. why .. "）")

print("④ 出了大圈：圈变白（不能发射），过一会儿丢锁")
putFoe(wI.cone + 12, 1500)
R.run(0.4)
check(st.lock ~= nil and st.lock.out == true, "出了离轴角：锁还留着、标成出界")
check(not isRed(strokeOf(cone).Color), "大圈不红了（不能发射）")
R.run(4.5)
check(st.lock == nil or st.lock.em ~= foe.model, "偏出去 4 秒：丢锁")

print("⑤ 雷达弹：雷达先锁、导弹再锁（锁上了大圈变红）")
local sR = slotOf(st, function(w) return w.kind == "aam" and w.seeker == "radar" end)
check(sR ~= nil, "挂着雷达弹（" .. tostring(sR and st.wl[sR]) .. "）")
if sR then
  st.wi = sR
  local wR = AD.W[st.wl[sR]]
  foeMove = true
  putFoe(8, 4000)
  R.run(4.5)   -- 雷达扫一帧（±60° × 2 行约 4 秒，迎头 3000 格）
  T.runUntil(function() return C.flyRadarLockOn and C.flyRadarLockOn(foe.model) end, 8, 0.25)
  R.run(0.2)
  check(st.rdLock ~= nil and st.rdLock.em == foe.model, "雷达锁上（单目标跟踪）")
  -- 12-05 照战雷：雷达弹没有自己的「锁定进度」——雷达单目标跟踪着它，弹就能打（原来还要再等两秒）
  R.run(0.6)
  check(st.lock ~= nil and st.lockT >= (wR.lockTime or 2), "雷达锁上、导弹就锁上了")
  check(isRed(strokeOf(cone).Color) and isRed(strokeOf(head).Color), "大环、小圈一起变红")
  okP, why = near2(head, foeP, 30)
  check(okP, "锁上了：小圈滑到目标身上（" .. why .. "）")
  foeMove = false
end

print("⑥ 旧式不能离轴的（歼-6 的霹雳-2）：只有一个圈，出了圈就丢")
local s6 = board("j6")
local sC = s6 and slotOf(s6, function(w) return w.caged == true end)
if not sC then
  print("   歼-6 这一架没挂霹雳-2：跳过")
else
  s6.wi = sC
  local wC = AD.W[s6.wl[sC]]
  -- 12-05 照战雷资料卡：霹雳-2 只能后半球（卡上只有后半球截获 3.5 公里）——迎头过来的锁不上，背对着飞的才行
  putFoe(0.5, 800)
  seekOn()
  R.run(0.5)
  check(wC.rear == true and s6.lock == nil, "迎头飞过来的：锁不上（只能后半球）")
  foeAway = true
  R.run(0.5)
  check(s6.lock ~= nil and s6.lockT >= (wC.lockTime or 1.5), "背对着飞（看得见尾喷口）、正前方：锁上")
  check(not ui("SeekerCone").Visible, "只有一个圈（没有大圈）")
  for a = 1, 9, 2 do putFoe(a, 800) end
  R.run(0.5)
  check(s6.lock == nil, "目标偏到 9°（出了小圈）：丢锁（导引头不跟着转）")
  -- 后半球 3.5 公里以外看不见
  putFoe(0.5, 3.5 * 2800 * 1.15)
  R.run(0.5)
  check(s6.lock == nil, "背对着飞、4 公里：锁不上（卡上后半球 3.5 公里）")
  foeAway = false
end
print("⑦ 不锁发射（用户「有的导弹不需要雷达锁定就能发射吧」）：主动雷达弹「疯狗」、红外弹打出去自己找；半主动没锁不让打")
local function newShot(n0, wid)
  for i = n0 + 1, #G.shots do
    local sh = G.shots[i]
    if sh and sh.wid == wid then return sh end
  end
end
local s7 = board("f16")
local sA = s7 and slotOf(s7, function(w) return w.kind == "aam" and w.seeker == "radar" and w.act ~= nil end)
check(sA ~= nil, "F-16C 挂着主动雷达弹（" .. tostring(sA and s7.wl[sA]) .. "）")
if sA then
  s7.wi = sA
  foeMove = true
  putFoe(4, 2600)
  R.run(0.5)
  check(s7.rdLock == nil and (s7.lock == nil or (s7.lockT or 0) < 0.1), "雷达没锁")
  local n0 = #G.shots
  local Fk = R.Enum.KeyCode.F
  T.key(Fk, true) R.run(0.1) T.key(Fk, false)
  R.run(0.1)
  local sh = newShot(n0, s7.wl[sA])
  check(sh ~= nil and sh.search == "arh" and sh.tgt == nil, "没锁也打出去了（「疯狗」：先直飞，没目标）")
  check(#T.texts(C.T("air.madDog")) > 0, "提示「未锁定发射：导弹自己开导引头找」")
  local hp0 = foe.hp
  T.runUntil(function() return sh and (sh.tgt == foe or sh.life == 0 or not foe.alive) end, 4, 0.05)
  check(sh and (sh.tgt == foe or not foe.alive or (foe.hp or 0) < hp0), "飞了一段自己开导引头、咬上前方的敌机")
end
-- 红外弹：目标在小圈外（客户端没锁上），打出去以后弹头前方 12° 里找
local sI7 = s7 and slotOf(s7, function(w) return w.kind == "aam" and w.seeker ~= "radar" end)
foeMove = false
if not foe.alive then   -- 上面那发打下来了：再放一架
  foe = G.newEnt({ kind = "air", team = "def", cat = "air", hp = 900, size = V3(16, 6, 24), cf = CF(p0.X, p0.Y, p0.Z - 1500), air = true })
  foe.model:SetAttribute("Model", "su27")
  R.run(0.2)
end
if sI7 then
  s7.wi = sI7
  putFoe(6, 1500)
  R.run(0.5)
  seekOn()
  R.run(0.3)
  check(s7.lock == nil, "目标偏 6°（小圈外）：没锁")
  s7.nextFire = 0
  local n0 = #G.shots
  T.key(R.Enum.KeyCode.F, true) R.run(0.1) T.key(R.Enum.KeyCode.F, false)
  R.run(0.1)
  local sh = newShot(n0, s7.wl[sI7])
  check(sh ~= nil and sh.search == "ir", "红外弹没锁也打出去了")
  T.runUntil(function() return sh and (sh.tgt == foe or not foe.alive) end, 2, 0.05)
  check(sh and (sh.tgt == foe or not foe.alive), "打出去以后自己盯上前方的敌机")
end
-- 半主动（苏-27 的 R-27R / ER）：没有雷达锁不让打
local s8 = board("su27")
local sS = s8 and slotOf(s8, function(w) return w.kind == "aam" and w.seeker == "radar" and w.act == nil end)
if not sS then
  print("   这一架没挂半主动雷达弹：跳过")
else
  s8.wi = sS
  R.run(0.3)
  local n0 = #G.shots
  T.key(R.Enum.KeyCode.F, true) R.run(0.1) T.key(R.Enum.KeyCode.F, false)
  R.run(0.2)
  check(newShot(n0, s8.wl[sS]) == nil, "半主动雷达弹（" .. s8.wl[sS] .. "）没锁：打不出去")
  check(#T.texts(C.T("air.needRadar")) > 0, "提示「需要雷达锁定」")
end
print("⑧ 全向的导引头：截获距离看方位和加力（战雷资料卡：后半球 / 全向各一个数）")
do
  local s9 = board("f16")
  local sJ = s9 and slotOf(s9, function(w) return w.kind == "aam" and w.seeker ~= "radar" and not w.rear and (w.lockA or 0) > 0 end)
  check(sJ ~= nil, "F-16C 挂着全向红外弹（" .. tostring(sJ and s9.wl[sJ]) .. "）")
  if sJ then
    s9.wi = sJ
    local wJ = AD.W[s9.wl[sJ]]
    local c = wJ.wt
    print(string.format("   %s：后半球 %.1f 公里、全向 %.1f 公里", c.n, c.lockR, c.lockA))
    foeAway, foeMove = false, false
    foe.model:SetAttribute("Thr", 90)
    putFoe(0.5, c.lockA * 2800 * 0.85)
    seekOn()
    R.run(0.4)
    check(s9.lock ~= nil, string.format("迎头、%.1f 公里（全向距离以内）：锁上", c.lockA * 0.85))
    putFoe(0.5, c.lockA * 2800 * 1.3)
    R.run(0.5)
    check(s9.lock == nil, string.format("迎头、%.1f 公里（全向距离以外）：锁不上", c.lockA * 1.3))
    foe.model:SetAttribute("Thr", 120)
    R.run(0.5)
    check(s9.lock ~= nil, "它开了加力：同一个距离锁上了")
    foe.model:SetAttribute("Thr", 90)
    R.run(0.5)
    check(s9.lock == nil, "收了加力：丢了")
    foeAway = true
    putFoe(0.5, c.lockR * 2800 * 0.85)
    R.run(0.5)
    check(s9.lock ~= nil, string.format("背对着飞、%.1f 公里（后半球距离以内）：锁上", c.lockR * 0.85))
    putFoe(0.5, c.lockR * 2800 * 1.25)
    R.run(0.5)
    check(s9.lock == nil, string.format("背对着飞、%.1f 公里（后半球距离以外）：锁不上", c.lockR * 1.25))
    foeAway = false
    print("⑨ 打出去一枚：下一枚的导引头要再开；通电太久自己关")
    putFoe(0.5, 1500)
    R.run(0.4)
    check(s9.lock ~= nil, "正前方 1500 格：锁着")
    s9.nextFire = 0
    T.key(R.Enum.KeyCode.F, true) R.run(0.1) T.key(R.Enum.KeyCode.F, false)
    R.run(0.3)
    check(C.flySeeker() == "off" and s9.lock == nil, "打出去以后导引头关了")
    -- 这种弹还有没有（挂架上没有弹就没有导引头可开）
    local function leftOf(stx, wid)
      local n = 0
      for i in ipairs(stx.d.st or {}) do if stx.load[i] == wid then n = n + ((stx.stores and stx.stores[i]) or 0) end end
      return n
    end
    local widJ = s9.wl[sJ]
    T.tap(R.Enum.KeyCode.R)
    R.run(0.1)
    C.flySeekerSkipWarm()
    R.run(0.2)
    if leftOf(s9, widJ) > 0 then
      check(C.flySeeker() == "on", "再按 R：又开了")
    else
      check(C.flySeeker() == "off", "这种弹打光了：按 R 也开不了导引头")
      s9 = board("f16")   -- 换一架新的接着测通电时限
      s9.wi = sJ
      seekOn()
      check(C.flySeeker() == "on", "换一架（挂着弹）：开得了")
    end
    C.flySeekerSkipWarm(AD.IR.work + 1)
    R.run(0.2)
    check(C.flySeeker() == "off", "通电 " .. AD.IR.work .. " 秒：自己关了")
  end
end
print("⑩ 导引头不分敌我、会咬太阳（战雷官方：「this includes friendly aircraft (RB and SB) and the sun」）")
do
  local sx = board("f16")
  local sJ = sx and slotOf(sx, function(w) return w.kind == "aam" and w.seeker ~= "radar" and not w.rear and (w.lockA or 0) > 0 end)
  local sRd = sx and slotOf(sx, function(w) return w.kind == "aam" and w.seeker == "radar" end)
  if sJ then
    sx.wi = sJ
    local wJ = AD.W[sx.wl[sJ]]
    -- 友机：同一队的飞机进了小圈照样锁
    foeAway, foeMove = true, false
    foe.model:SetAttribute("Team", "atk")
    foe.team = "atk"
    putFoe(0.5, 1500)
    seekOn()
    R.run(0.4)
    check(sx.lock ~= nil and sx.lock.em == foe.model and sx.lock.friend == true, "同一队的飞机进了小圈：导引头照样咬上（友机）")
    -- 打出去：服务器也认（误伤）
    local n0 = #G.shots
    sx.nextFire = 0
    T.key(R.Enum.KeyCode.F, true) R.run(0.1) T.key(R.Enum.KeyCode.F, false)
    R.run(0.3)
    local shot = nil
    for i = n0 + 1, #G.shots do if G.shots[i].w == wJ then shot = G.shots[i] end end
    check(shot ~= nil and shot.tgt == foe, "打出去：弹追着那架友机（" .. tostring(shot and shot.tgt and shot.tgt.id) .. "）")
    if shot then shot.life = 0 end
    if sRd then   -- 雷达弹不锁友机（敌我识别）
      sx.wi = sRd
      R.run(0.3)
      check(sx.lock == nil, "换成雷达弹：不锁友机")
      sx.wi = sJ
    end
    foe.model:SetAttribute("Team", "def")
    foe.team = "def"
    -- 太阳：机头抬 10°，太阳在机头上方 5°（全向的导引头 7° 以内就咬；仰角 15°，在地平线上面）
    putFoe(60, 30000)   -- 敌机挪到看不见的地方
    local function el(deg) local r = math.rad(deg) return V3(0, math.sin(r), -math.cos(r)) end
    holdDir = el(10)
    local sunV = el(15)
    R.sunDir = function() return sunV end
    seekOn()
    R.run(0.4)
    check(AD.sunAngle(wJ) == ((AD.IRCCM[sx.wl[sJ]] == 0.5) and 3 or 7), "这一型离太阳多少度就咬：" .. AD.sunAngle(wJ) .. "°")
    local want = 5 < AD.sunAngle(wJ)
    check((sx.lock ~= nil and sx.lock.sun ~= nil) == want, string.format("太阳在机头前 5°：%s（%s）", want and "导引头被太阳拉走" or "成像导引头不上当", tostring(sx.lock and sx.lock.id)))
    -- 把太阳挪到离机头 1°：哪一型都咬
    sunV = el(11)
    sx.lock, sx.lockT = nil, 0
    R.run(0.4)
    check(sx.lock ~= nil and sx.lock.id == "sun", "太阳在机头正前方 1°：咬太阳")
    local lkD = ui("LkDist")
    check(lkD == nil or lkD.Text == "" or not T.visible(lkD), "咬着太阳：不写距离")
    -- 敌机也在小圈里（机头正前方 1500 格）：还是太阳（比飞机亮得多）
    foeP = holdP + holdDir * 1500
    R.run(0.05)
    sx.lock, sx.lockT = nil, 0
    R.run(0.4)
    check(sx.lock ~= nil and sx.lock.id == "sun", "敌机和太阳都在圈里：咬的是太阳")
    -- 咬着太阳打出去：服务器让弹朝太阳飞
    R.run(2.5)   -- 等客户端把太阳方向报上去（两秒看一次）
    check(G.sunDir ~= nil and (G.sunDir - sunV).Magnitude < 0.01, "客户端把太阳方向报给了服务器")
    sx = board("f16")   -- 这一型的红外弹只挂了一枚（刚才打友机用掉了）：换一架新的
    sx.wi = sJ
    foeP = holdP + holdDir * 1500
    R.run(0.05)
    n0 = #G.shots
    sx.nextFire = 0
    seekOn()
    R.run(0.3)
    check(sx.lock ~= nil and sx.lock.id == "sun", "换了一架：导引头照样咬太阳")
    T.key(R.Enum.KeyCode.F, true) R.run(0.1) T.key(R.Enum.KeyCode.F, false)
    R.run(0.3)
    shot = nil
    for i = n0 + 1, #G.shots do if G.shots[i].w == wJ then shot = G.shots[i] end end
    check(shot ~= nil and shot.sun == true and shot.tgt == nil and shot.search == nil, "咬着太阳打出去：弹朝太阳飞，不追那架敌机")
    if shot then shot.life = 0 end
    -- 太阳落山：不咬
    sunV = V3(0, -0.2, -0.98).Unit
    sx.lock, sx.lockT = nil, 0
    putFoe(60, 30000)
    seekOn()
    R.run(0.4)
    check(sx.lock == nil, "太阳在地平线下面：不咬")
    R.sunDir = nil
    holdDir = V3(0, 0, -1)
  end
end
hold:Disconnect()
conn:Disconnect()
check(#R.errors == 0, "没有报错：" .. table.concat(R.errors, " | "):sub(1, 800))
T.summary()

-- 直升机机炮的真弹道、火控解算、弹链、炮塔转角（模拟器）：python3 tools/mock/run.py tools/mock/heligunfc.lua [air=ah64e|mi28|ka52|mi24|ah1z|z10]
--   用户 12-03「操控机枪很鸡肋」「我需要完美还原 百分百还原」：直升机的炮原来射程只有五百多米、没有穿深数据（落到兜底的 8 毫米）、
--   没有弹着点预测。现在照真炮真弹（AirDefs 的 mv / kd / effM / belt、WtDamage.AMMO），火控按真弹道解算（AirDefs.gunSolve）。
--   ① 数：各炮的飞行时间跟公开数据对得上（M230 1000 米约 2.0 秒、1500 米约 3.7 秒……）；每种弹有自己的穿深、装药
--   ② 解算：照解出来的方向积分弹道，500～有效射程各距离上离目标不到 1.5 格（载机在横飞、目标在跑也一样）
--   ③ 弹链一发一发轮（2A42：穿甲 / 榴弹）；穿甲弹不炸；④ 炮塔转角按型号（卡-52 只有往右 9°）
--   ⑤ 真打：悬停着瞄一公里外的地面点，服务器打出去的弹落在准心附近；平显拿到弹着点、射程
local T = dofile(MOCK_DIR .. "/common.lua")
local R, V3, CF, Enum = T.R, T.V3, T.CF, T.Enum
local check = T.check
local AIR = TEST_ARGS:match("air=(%w+)") or "ah64e"

local G = T.boot()
G.fortsHold = true
G.navyNoAI = true
G.Config.Bots.minPerTeam = 0
local AD = R.require(R.services.ReplicatedStorage:FindFirstChild("AirDefs"))
local WD = R.require(R.services.ReplicatedStorage:FindFirstChild("WtDamage"))
local M = AD.M

print("① 各炮照真弹道：初速、飞行时间、弹链里每种弹的穿深")
local function tof(w, distM)   -- 平射 distM 米要飞几秒（照游戏里的积分）
  local p, v = V3(0, 0, 0), V3(0, 0, -w.speed)
  local t = 0
  while -p.Z < distM * M and t < 30 do
    p, v = AD.shellStep(p, v, 1 / 60, w.drag, 0)
    t = t + 1 / 60
  end
  return t
end
-- 公开数据（弹道表 / 手册）：{ 距离米, 秒, 允许差 }
local REAL = {
  m230 = { { 1000, 2.0, 0.25 }, { 1500, 3.7, 0.4 }, { 2000, 5.8, 0.7 } },   -- M789
  a42 = { { 2000, 3.0, 0.5 } },
  m197 = { { 1000, 1.6, 0.3 } },
  yakb = { { 1000, 1.8, 0.3 } },
}
for id, rows in pairs(REAL) do
  local w = AD.W[id]
  check(w.real == true and math.abs(w.speed - w.mv * M) < 0.01, string.format("%s 出膛速度 = 真初速 %d 米 / 秒", id, w.mv))
  for _, r in ipairs(rows) do
    local t = tof(w, r[1])
    check(math.abs(t - r[2]) <= r[3], string.format("%s 飞 %d 米 %.2f 秒（公开数据约 %.1f 秒）", id, r[1], t, r[2]))
  end
end
do   -- 积分步长不影响弹道：服务器每 0.1 秒一步、客户端每帧一步，落点差不到两格
  local w = AD.W.m230
  local function at(dt)
    local p, v = V3(0, 0, 0), (V3(0, 0.12, -1)).Unit * w.speed
    local t = 0
    while t < 5.0 - 1e-6 do
      p, v = AD.shellStep(p, v, dt, w.drag, AD.G_REAL)
      t = t + dt
    end
    return p
  end
  local a, b = at(0.1), at(1 / 240)
  check((a - b).Magnitude < 0.5, string.format("M230 飞 5 秒（%.0f 米）：每 0.1 秒一步和每 1/240 秒一步差 %.2f 格", -b.Z / M, (a - b).Magnitude))
end
for _, id in ipairs({ "m230", "a42", "yakb", "m197", "zh23", "xm301", "m230e", "m296", "m134" }) do
  local w = AD.W[id]
  local ok = w.belt ~= nil and #w.belt > 0
  for _, k in ipairs(w.belt or {}) do
    if not WD.AMMO[k] then ok = false end
  end
  check(ok, id .. " 的弹链每种弹都有穿深表项（" .. table.concat(w.belt or {}, " / ") .. "）")
  check(w.life > 0.9 and w.life < 8 and w.range == w.effM * M, string.format("%s 有效射程 %d 米、飞 %.1f 秒", id, w.effM, w.life))
end
do
  local p1 = WD.pen({ ammo = "m789" }, 100)
  local p2 = WD.pen({ ammo = "m789" }, 2000)
  check(p1 == 51 and p2 == 51, string.format("M789 破甲 51 毫米、不随距离掉（%d / %d）", p1, p2))
  local a1, a2, a3 = WD.pen({ ammo = "ubr6" }, 10), WD.pen({ ammo = "ubr6" }, 1000), WD.pen({ ammo = "ubr6" }, 2000)
  check(a1 > 60 and math.abs(a2 - 44) <= 3 and math.abs(a3 - 29) <= 4, string.format("3UBR6 穿深 %.0f / %.0f / %.0f（战雷 65 / 44 / 29）", a1, a2, a3))
  local b1, b2 = WD.pen({ ammo = "m53" }, 1000), WD.pen({ ammo = "m53" }, 2000)
  check(math.abs(b1 - 11) <= 2 and b2 <= 5, string.format("20 毫米 M53 远了穿深掉得厉害：1000 米 %.0f、2000 米 %.0f（战雷 11 / 3）", b1, b2))
  local y1, y2 = WD.pen({ ammo = "b32" }, 500), WD.pen({ ammo = "b32" }, 1000)
  check(math.abs(y1 - 20) <= 2 and math.abs(y2 - 13) <= 2, string.format("12.7 毫米 B-32：500 米 %.0f、1000 米 %.0f（战雷 20 / 13）", y1, y2))
  check(WD.pen({ ammo = "m789" }, 800) > 8 * 5, "比原来兜底的 8 毫米强得多（步战车侧面打得穿）")
end

print("② 火控解算：照解出来的方向打，弹落在目标上")
local function fly(o, vOwn, dir, w, tgt, tgtV)   -- 积分到最接近目标：返回最近时离目标几格、飞了几秒（每一步按线段到点的距离算）
  local p, v = o, vOwn + dir * w.speed
  local t, best, bt = 0, math.huge, 0
  local DT = 1 / 30
  while t < (w.life + 1) do
    local np, nv = AD.shellStep(p, v, DT, w.drag, AD.G_REAL)
    local tp0 = tgtV and (tgt + tgtV * t) or tgt
    local tp1 = tgtV and (tgt + tgtV * (t + DT)) or tgt
    -- 弹相对目标走的这一段（目标也在动）：相对位置从 a 到 b，离原点最近的那一点
    local a, b = p - tp0, np - tp1
    local ab = b - a
    local k = (ab.Magnitude > 1e-6) and math.max(0, math.min(1, -a:Dot(ab) / ab:Dot(ab))) or 0
    local dd = (a + ab * k).Magnitude
    if dd < best then best, bt = dd, t + DT * k end
    p, v, t = np, nv, t + DT
  end
  return best, bt
end
local worst = 0
for _, id in ipairs({ "m230", "a42", "yakb", "m197", "zh23" }) do
  local w = AD.W[id]
  for _, frac in ipairs({ 0.25, 0.5, 0.75, 0.95 }) do
    local dist = w.effM * frac * M
    local o = V3(0, 300, 0)
    local tgt = V3(dist * 0.3, 20, -dist * 0.95)
    local dir, t = AD.gunSolve(o, V3(0, 0, 0), tgt, nil, w, AD.G_REAL)
    local miss = t and fly(o, V3(0, 0, 0), dir, w, tgt) or math.huge
    worst = math.max(worst, miss)
    if miss > 1.5 then check(false, string.format("%s %.0f 米：偏 %.1f 格", id, dist / M, miss)) end
  end
end
check(worst <= 1.5, string.format("五种炮、四个距离，悬停着打固定点：最多偏 %.2f 格", worst))
do
  local w = AD.W.m230
  local o, vOwn = V3(0, 250, 0), V3(40 * M, 0, -10 * M)   -- 自己横着飞 40 米 / 秒
  local tgt, tgtV = V3(-300, 10, -1200 * M), V3(12 * M, 0, 3 * M)   -- 目标每秒跑 12 米
  local dir, t = AD.gunSolve(o, vOwn, tgt, tgtV, w, AD.G_REAL)
  local miss, bt = fly(o, vOwn, dir, w, tgt, tgtV)
  check(t ~= nil and miss <= 2.5, string.format("横飞着打 1200 米外在跑的车：偏 %.2f 格（飞 %.1f 秒，提前量 %.0f 格）", miss, bt, (tgtV * bt).Magnitude))
  local dir0 = (tgt - o).Unit
  local miss0 = fly(o, vOwn, dir0, w, tgt, tgtV)
  check(miss0 > 100, string.format("不解算、直指目标打：偏 %.0f 格（所以原来打不中）", miss0))
  local _, far = AD.gunSolve(o, V3(0, 0, 0), V3(0, 10, -4500 * M), nil, w, AD.G_REAL)
  check(far == nil, "有效射程外（4.5 公里）：解不出来（平显写「超出射程」）")
end

T.runUntil(function() return G.worldReady end, 900)
local me = T.join("P1", 5001, true)
T.runUntil(function() return G.round and (G.round.phase == "prep" or G.round.phase == "battle") end, 30)
local d = AD.get(AIR)
local side = "def"
for s2, tb in pairs(G.Config.Vehicles) do
  for _, id in ipairs(tb.heli or {}) do if id == AIR then side = s2 end end
end
local P = G.P[me]
P.team = side
me.Team = G.TEAM[side]
me.Neutral = false
me:SetAttribute("Side", side)
G.pushOne(P)
R.run(1)
local C = T.C
G.allowInfantry = true
if C.menuShown and C.menuShown() then C.menuEnter() end
T.runUntil(function() return G.round.phase == "battle" end, 90)
T.actAs(me, "deploy", "rifle", "base")
R.run(2)
check(P.alive and me.Character ~= nil, "出生了")
if not me.Character then T.summary() return end

print("③ 弹链一发一发轮；穿甲弹不炸")
do
  local w = AD.W.a42
  local r1, r2, r3 = G.airGunRound(w, 1), G.airGunRound(w, 2), G.airGunRound(w, 3)
  check(r1.ammo == "ubr6" and r2.ammo == "uof8" and r3 == r1, "2A42：穿甲曳光 / 榴弹燃烧 轮着来（同一种弹共用一份表）")
  check(r1.cls == "ap" and r1.tnt == 0 and r1.splash == 0, "穿甲弹：实心、不炸")
  check(r2.cls == nil and r2.tnt > 0.05, "榴弹：有装药（" .. tostring(r2.tnt) .. " 公斤）")
  check(WD.ammoOf(r1).p0 == 65 and WD.ammoOf(r2).t == "he", "伤害按那一发自己的弹种算")
  local m = G.airGunRound(AD.W.m230, 5)
  check(WD.ammoOf(m).p0 == 51 and WD.ammoOf(m).t == "ce", "M230：M789 破甲 51 毫米（原来落到兜底的 8 毫米）")
end

print("④ 生成 " .. AIR .. "、升空悬停")
local hrp = me.Character:FindFirstChild("HumanoidRootPart")
local hp = hrp.Position
local pos = V3(hp.X + 30, G.airSurface(hp.X + 30, hp.Z) + d.gearH, hp.Z)
local e = G.spawnAircraft(side, AIR, CF(pos), nil, P, 1)
R.run(1)
if e and P.vehicle ~= e then T.act("enterVeh", e.id) R.run(1) end
local st = C.fly
check(e ~= nil and P.vehicle == e and st ~= nil, "坐上了 " .. AIR)
if not st then T.summary() return end
local gw = AD.W[d.gun]
check(gw ~= nil and gw.real == true, "这架的炮：" .. tostring(d.gun))
T.key(Enum.KeyCode.W, true)
T.runUntil(function() return not st.ground and st.cf.Position.Y > pos.Y + 150 end, 40)
T.key(Enum.KeyCode.W, false)
T.tap(Enum.KeyCode.H)
R.run(2.5)
check(st.hover == true, "悬停着")

print("⑤ 炮塔转角按这一型")
local lim = d.gunTur
if gw.turret and lim then
  local lk = st.cf.LookVector
  local yaw0 = math.atan2(-lk.X, -lk.Z)
  st.noseYaw = yaw0   -- 机头钉住（只转镜头：看炮塔自己能转多少）
  st.camYaw = yaw0 - math.rad(100)   -- 往右看 100°
  st.camPitch = -0.25
  R.run(2.5)
  check((st.ty or 0) <= lim[2] + 0.01 and (st.ty or 0) >= lim[1] - 0.01,
    string.format("往右看 100°：炮塔方位 %.1f°（这一型最多往右 %.1f°）", st.ty or 0, lim[2]))
  if lim[2] < 100 then check(st.gunFc ~= nil and st.gunFc.lim == true, "转到头了：火控报「转角到头」") end
  st.camYaw = yaw0 + math.rad(100)   -- 往左看
  R.run(2.5)
  check((st.ty or 0) >= lim[1] - 0.01, string.format("往左看 100°：炮塔方位 %.1f°（这一型最多往左 %.1f°）", st.ty or 0, -lim[1]))
  st.camYaw = yaw0
  st.noseYaw = nil
  R.run(2)
end

print("⑥ 悬停着瞄地面点开火：弹落在准心附近")
do
  local lk = st.cf.LookVector
  st.camYaw = math.atan2(-lk.X, -lk.Z)
  -- 往下看到瞄准点大约一公里外
  local alt = st.cf.Position.Y - G.Map.ground(st.cf.Position.X, st.cf.Position.Z)
  local want = math.min(gw.effM * 0.6, 1100) * M
  st.camPitch = -math.atan(alt / want)
  R.run(2)
  local aim = st.aimPt
  local distM = (aim - st.cf.Position).Magnitude / M
  check(st.aimHit == true and distM > 300 and distM < gw.effM, string.format("准心落在 %.0f 米外的地面", distM))
  local fc = st.gunFc
  check(fc ~= nil and fc.imp ~= nil, "火控算出了弹着点")
  if fc then
    local off = (fc.imp - aim).Magnitude
    check(off < math.max(6, distM * M * 0.006), string.format("炮塔转到位以后，预测的弹着点离准心 %.1f 格（%.0f 米外）", off, distM))
    check(fc.ready == true and not fc.far, "火控就绪（炮口对上了、在有效射程里）")
    check(math.abs(fc.rng / M - distM) < distM * 0.1 + 15, string.format("平显写的距离 %.0f 米", fc.rng / M))
  end
  -- 真打：散布调成 0，看服务器的弹落在哪
  local disp0 = gw.disp
  gw.disp = 0
  e.gunHeat = 0
  local hits = {}
  local explode0 = G.explode
  G.explode = function(p, w2, ...)
    if w2 and (w2.boom == "gun" or (w2.he and w2.he.fx == "agun")) then table.insert(hits, p) end
    return explode0(p, w2, ...)
  end
  local ammo0 = e.gunAmmo
  T.mouse(true)
  R.run(0.8)
  T.mouse(false)
  R.run(gw.life + 1.5)
  G.explode = explode0
  gw.disp = disp0
  check(e.gunAmmo < ammo0, string.format("打出去 %d 发", ammo0 - e.gunAmmo))
  check(#hits >= 2, string.format("落地 %d 发", #hits))
  if #hits >= 1 then
    local sum, worstH = V3(0, 0, 0), 0
    for _, p in ipairs(hits) do
      sum = sum + p
      worstH = math.max(worstH, (p - aim).Magnitude)
    end
    local mean = sum / #hits
    local tol = math.max(8, distM * M * 0.003)   -- 千分之三（服务器 / 客户端的积分步长不一样、炮口位置差一点）
    check((mean - aim).Magnitude < tol, string.format("平均弹着点离准心 %.1f 格（容差 %.0f 格；%.0f 米外）", (mean - aim).Magnitude, tol, distM))
    check(worstH < tol * 2.5, string.format("最远的一发离准心 %.1f 格", worstH))
  end
end

print("⑦ 平显：机炮准星在弹着点上、写着距离")
do
  R.run(0.5)
  local W = C.wtFlight
  local HG = W and W.heli
  check(HG ~= nil and HG.gun ~= nil and HG.gun.Visible == true, "机炮准星画着")
  if HG and HG.gun then
    local vp = R.services.Workspace.CurrentCamera.ViewportSize
    local gx, gy = HG.gun.Position.X.Offset, HG.gun.Position.Y.Offset
    check(math.abs(gx - vp.X / 2) < 30 and math.abs(gy - vp.Y / 2) < 30, string.format("炮转到位：准星回到鼠标环里（偏 %.0f, %.0f 像素）", gx - vp.X / 2, gy - vp.Y / 2))
    -- 12-06（第五十包，照战雷）：机炮准星旁边不再写距离（官方截图上没有）；原来这里查「写着距离」
    check(not (HG.gunTxt.Visible and tonumber(HG.gunTxt.Text) ~= nil), "准星旁不写距离（战雷不写）")
    check(HG.aim.Visible == true, "鼠标环画着")
  end
  local big = W and me.PlayerGui:FindFirstChild("WtFlight")
  local cone = big and big:FindFirstChild("SeekerCone")
  check(cone == nil or cone.Visible == false or cone.Size.X.Offset <= R.services.Workspace.CurrentCamera.ViewportSize.Y * 0.9, "没有套住整个画面的假大圈")
end
check(#R.errors == 0, "没有报错：" .. table.concat(R.errors, " | "))
T.summary()

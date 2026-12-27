-- M270 多管火箭炮（模拟器）：python3 tools/mock/run.py tools/mock/m270.lua
--   12-11 B 第七十五包（用户「做 继续打磨」：上一包说的「把发射箱切出来、打的时候转向抬起、火箭弹拖着烟飞出去」）：
--   ① 型号表：座圈 / 耳轴照切出来的模型量的（元数据 off 把原模型整车偏右的 1.1 格挪回车中心）、12 个箱口、GMLRS 的数
--   ② 导入的模型：发射装填模块（Gun_L1）跟着俯仰，车体剩下的两块（Body_1x / Body_2x）换掉原来连着发射箱的两块
--   ⑧' 12-11 第七十六包：打过的管口盖黑的（服务器车模属性 Tf）；打空换箱：换好以前还是空的、换好了复原，箱口序号归零从第 1 个打起
--   ③ 停稳 1 秒自动起竖：先抬到 15°（离开托架）方位才动，俯仰每秒 6°
--   ④ 没竖起来按开火：不发（提示）
--   ⑤ 炮兵视角瞄到右前方：发射架转过去、照射程抬（VehDefs.mlrsElev）；还没转到位按开火：不发（提示「还在转向」）
--   ⑥ 开火：火箭弹从第 1 个箱口、顺着发射箱的方向出去；服务器、客户端同一条弧线（rkPath）；箱口火光、箱尾燃气、罩车的烟
--   ⑦ 弧线飞完落在瞄准点的散布圈里、炸了瞄准点上的敌车；炮兵视角的飞行时间 = 弧线的总时间
--   ⑧ 按住开火：3 秒一发连射，第二发从第 2 个箱口出去
--   ⑨ 踩油门：先转回正前（还抬着）、再放平，收好以前车不动；收好以后开走
local T = dofile(MOCK_DIR .. "/common.lua")
pcall(function() io.stdout:setvbuf("line") end)
local R, V3, CF, Enum = T.R, T.V3, T.CF, T.Enum
local check = T.check

-- ② 用的假导入模型：元数据 m270 那一行的每一块一个零件（MeshPart 在模拟器里用普通 Part 顶：VehModels 只认 BasePart）
local RS = R.services.ReplicatedStorage
do
  local imp = RS:FindFirstChild("Imported") or R.Instance.new("Folder")
  imp.Name = "Imported"
  imp.Parent = RS
  local veh = imp:FindFirstChild("Veh") or R.Instance.new("Folder")
  veh.Name = "Veh"
  veh.Parent = imp
  local f = R.Instance.new("Folder")
  f.Name = "m270"
  f.Parent = veh
  for _, nm in ipairs({ "Body_1x", "Body_2x", "Gun_L1", "Body_1", "Body_2", "Body_3", "Body_4", "Body_5", "Body_6", "Body_7", "Body_8", "Body_9" }) do
    local p = R.Instance.new("Part")
    p.Name = "V_m270__" .. nm
    p.Parent = f
  end
end

local G = T.boot()
G.fortsHold = true
G.navyNoAI = true
G.aiVehOff = true
G.Config.Bots.minPerTeam = 0
T.runUntil(function() return G.worldReady end, 900)
if G.botsClear then G.botsClear() end
local me = T.join("P1", 8175, true)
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
local VD = R.require(RS:FindFirstChild("VehDefs"))
local AD = R.require(RS:FindFirstChild("AirDefs"))
local WMd = R.require(RS:FindFirstChild("WeaponModels"))
local IM = R.require(RS:FindFirstChild("ImportedMeta"))
local Map = G.Map

print("① 型号表")
local def = VD.get("m270")
local info = IM.m.m270
local w = VD.W.mlrs
check(def.weapons[1] == "mlrs" and w.rkt == true and w.mag == 12, "武器：12 发 GMLRS（看得见的火箭弹）")
check((def.turret.pivot - V3(0, 4.6, 5.39)).Magnitude < 0.01, string.format("座圈转轴照切出来的模型（%.2f, %.2f, %.2f）：元数据的 tur 加上 off",
  def.turret.pivot.X, def.turret.pivot.Y, def.turret.pivot.Z))
check((def.gun.pivot - V3(0, -0.058, 3.528)).Magnitude < 0.01 and math.abs(def.gun.len - info.muz) < 1e-6,
  string.format("耳轴在座圈后 %.2f、箱长 %.2f", def.gun.pivot.Z, def.gun.len))
check(#def.mlrs.tubes == 12, "12 个箱口")
local lr = 0
for i = 1, 12, 2 do if def.mlrs.tubes[i].X < 0 and def.mlrs.tubes[i + 1].X > 0 then lr = lr + 1 end end
check(lr == 6, "左右两箱轮着打（单号左箱、双号右箱）")
check(def.turret.erect and def.turret.erect.aim and def.turret.erect.deg == 15, "起竖：先抬到 15°，之后俯仰跟着瞄准点")
check(AD.W.mlrs and AD.W.mlrs.kind == "ssm" and AD.W.mlrs.shape.L > 10, "客户端画弹用的那一行（AirDefs.W.mlrs）")
local spec = WMd.spec(AD.W.mlrs, true)
check(#spec >= 10, "弹的外形拼得出来（" .. #spec .. " 块：尖头、色带、四片鸭舵、四片尾翼）")
do
  local P0, P3 = V3(0, 10, 0), V3(0, 0, -3000)
  local el = math.rad(VD.mlrsElev(w, 3000))
  local Pp, tf, xb = VD.rocketPath(P0, V3(0, math.sin(el), -math.cos(el)), P3)
  local a0 = VD.rocketAt(Pp, tf, xb, 0)
  local a1 = VD.rocketAt(Pp, tf, xb, 1)
  local _, vEnd = VD.rocketAt(Pp, tf, xb, 1)
  local top = 0
  for i = 0, 40 do top = math.max(top, VD.rocketAt(Pp, tf, xb, i / 40).Y) end
  local dive = math.deg(math.atan2(-vEnd.Y, math.sqrt(vEnd.X ^ 2 + vEnd.Z ^ 2)))
  check((a0 - P0).Magnitude < 0.01 and (a1 - P3).Magnitude < 0.01, "弧线从箱口到落点")
  check(top > 600 and dive > 60 and tf > 3 and tf < 6, string.format("3000 格：最高 %.0f 格、末段 %.0f° 往下扎、飞 %.1f 秒", top, dive, tf))
end

T.runUntil(function() return G.round.phase == "battle" end, 60)
-- 出车（开战以后再上车：准备阶段停着不动，发射架会先竖起来）；右前方 3000 格要是陆地（落点要在地上）
local hrp = me.Character and me.Character:FindFirstChild("HumanoidRootPart")
local hp = hrp and hrp.Position or V3(Map.CAMP.x, 0, Map.CAMP.z)
local bx, bz = hp.X + 30, hp.Z
local RANGE, AZ = 3000, nil
for k = 0, 35 do
  local a = k / 36 * math.pi * 2
  local x, z = hp.X + math.cos(a) * 40, hp.Z + math.sin(a) * 40
  local ok = Map.isLand(x, z) and Map.slope(x, z) < 0.12
  for _, dz in ipairs({ -12, 12 }) do ok = ok and Map.isLand(x, z + dz) and Map.slope(x, z + dz) < 0.15 end
  if ok then bx, bz = x, z break end
end
for _, rg in ipairs({ 3000, 2400, 1800 }) do
  for _, az in ipairs({ 50, 70, 90, 30, 110, -50, -90, 130 }) do
    local a = math.rad(az)
    local tx, tz = bx + math.sin(a) * rg, bz - math.cos(a) * rg   -- 车头朝 −Z：方位往右为正
    if Map.isLand(tx, tz) and Map.slope(tx, tz) < 0.2 then RANGE, AZ = rg, az break end
  end
  if AZ then break end
end
AZ = AZ or 50
local e = G.newVehicle("def", "m270", G.vehBaseAt(def, bx, bz, V3(0, 0, -1)))
if hrp then me.Character:PivotTo(CF(bx + def.W / 2 + 4, Map.height(bx, bz) + 3, bz)) end
R.run(0.5)
T.act("enterVeh", e.id)
R.run(0.3)
local st = C.drive
check(P.vehicle == e and st ~= nil, "坐上了 M270")
if not st then T.summary() return end
print(string.format("   （瞄准点：方位 %d°、%d 格）", AZ, RANGE))

print("② 导入的模型：发射装填模块跟着俯仰，车体换成切过的两块")
do
  local v = C.views and C.views[e.model]
  local gunPart, b1x, b1old = nil, nil, nil
  local gs = info.parts.Gun_L1.s
  if v and v.model then
    for _, x in ipairs(v.model:GetDescendants()) do
      if x:IsA("BasePart") then
        if math.abs(x.Size.Z - gs[3]) < 1e-3 and math.abs(x.Size.X - gs[1]) < 1e-3 then gunPart = x end
        if math.abs(x.Size.Z - info.parts.Body_1x.s[3]) < 1e-3 then b1x = x end
        if math.abs(x.Size.Z - info.parts.Body_1.s[3]) < 1e-3 and math.abs(x.Size.X - info.parts.Body_1.s[1]) < 1e-3 then b1old = x end
      end
    end
  end
  check(gunPart ~= nil, "客户端用了导入的模型（找到发射装填模块那一块）")
  check(b1x ~= nil and b1old == nil, "车体：切过的 Body_1x 换掉了原来连着发射箱的 Body_1")
  if gunPart then
    local base = e.root.CFrame * CF(0, -def.H / 2, 0)
    local lp = base:PointToObjectSpace(gunPart.Position)
    local c = info.parts.Gun_L1.c
    local want = V3(c[1] + info.off[1], c[2] + info.off[2], c[3] + info.off[3])
    check((lp - want).Magnitude < 0.6, string.format("行军姿势：发射箱在车尾平放（中心 %.2f, %.2f, %.2f；该在 %.2f, %.2f, %.2f）",
      lp.X, lp.Y, lp.Z, want.X, want.Y, want.Z))
    check(math.abs(lp.X) < 0.2, string.format("整车挪回中心（发射箱左右偏 %.2f 格）", lp.X))
  end
  G.__gunPart = gunPart
end

print("③ 停稳 1 秒自动起竖：先抬到 15° 方位才动")
check((st.gp or 0) < 0.5, string.format("刚出车发射架是放平的（%.1f°）", st.gp or -1))
-- 进炮兵视角、瞄准点挪到右前方（还没竖起来：方位不该动）
R.as("client", function() C.driveToggleSight() end)
R.run(0.3)
check(st.arty == true and C.artyOn(), "Shift 进了炮兵视角")
local p0 = st.root.Position
local a0 = st.aimPt
local fwd0 = V3(a0.X - p0.X, 0, a0.Z - p0.Z).Unit   -- 炮兵视角的「上」：进的时候朝哪（ArtyView 的 A.yaw）
local right0 = V3(-fwd0.Z, 0, fwd0.X)
local base0 = st.root * CF(0, -def.H / 2, 0)
local bf = V3(base0.LookVector.X, 0, base0.LookVector.Z).Unit
local br = V3(-bf.Z, 0, bf.X)
local tgtFlat = V3(p0.X, 0, p0.Z) + (bf * math.cos(math.rad(AZ)) + br * math.sin(math.rad(AZ))) * RANGE
local function aimTo(T3)
  local k = 620 * 0.0017   -- ArtyView：A.h × 0.0017（镜头默认 620 格高）
  local d = V3(T3.X - st.aimPt.X, 0, T3.Z - st.aimPt.Z)
  R.as("client", function() C.artyMouse(V3(d:Dot(right0) / k, -d:Dot(fwd0) / k, 0), 1 / 60) end)
end
aimTo(tgtFlat)
R.run(0.2)
local ap = st.aimPt
check(ap and V3(ap.X - tgtFlat.X, 0, ap.Z - tgtFlat.Z).Magnitude < 3, string.format("瞄准点挪到了右前方（差 %.1f 格）", ap and V3(ap.X - tgtFlat.X, 0, ap.Z - tgtFlat.Z).Magnitude or -1))
T.runUntil(function() return st.erectOn == true end, 4, 1 / 30)
check(st.erectOn == true, "停稳以后开始起竖")
local tE = R.clock()
local toasts = {}
local oldToast = C.toast
C.toast = function(msg, kind) table.insert(toasts, tostring(msg)) if oldToast then return oldToast(msg, kind) end end
R.run(1.5)
local gpA = st.gp
check(gpA > 4 and gpA < 14, string.format("起竖中（%.1f°）", gpA))
check(math.abs(gpA - (R.clock() - tE) * def.turret.erect.rate) < 2.5, string.format("每秒 %d°：%.1f 秒抬到 %.1f°", def.turret.erect.rate, R.clock() - tE, gpA))
check(math.abs(((st.ty + 180) % 360) - 180) < 0.3, string.format("还没抬到 15°：方位不动（%.1f°）", ((st.ty + 180) % 360) - 180))

print("④ 没竖起来按开火：不发")
local function myShots()
  local out = {}
  for _, x in ipairs(G.shots) do if x.byEnt == e.id and x.kind == "missile" then out[#out + 1] = x end end
  return out
end
R.as("client", function() C.driveTryFire() end)
R.run(0.4)
local saidNot = false
for _, m in ipairs(toasts) do if string.find(m, "竖起来", 1, true) or string.find(m, "raised", 1, true) then saidNot = true end end
check(#myShots() == 0, "没竖起来：没发出去")
check(saidNot, "提示发射架还没竖起来：" .. table.concat(toasts, " / "))

print("⑤ 抬过 15°：方位转向瞄准点、俯仰照射程")
T.runUntil(function() return st.gp > 16 end, 4, 1 / 30)
R.run(0.3)
local tyMid = ((st.ty + 180) % 360) - 180
check(tyMid > 0.5 and tyMid < AZ - 2, string.format("抬过 15° 方位开始转（%.1f°，往 %d° 转）", tyMid, AZ))
toasts = {}
R.as("client", function() C.driveTryFire() end)
R.run(0.4)
local saidLay = false
for _, m in ipairs(toasts) do if string.find(m, "转向", 1, true) or string.find(m, "laying", 1, true) then saidLay = true end end
check(#myShots() == 0 and saidLay, "还没转到位按开火：不发，提示「还在转向」（" .. table.concat(toasts, " / ") .. "）")
local elWant = VD.mlrsElev(w, RANGE)
T.runUntil(function()
  return math.abs(((st.ty - AZ + 180) % 360) - 180) < 0.5 and math.abs(st.gp - elWant) < 0.6
end, 14, 1 / 30)
local tyL = ((st.ty + 180) % 360) - 180
check(math.abs(tyL - AZ) < 1.5, string.format("发射架转到瞄准点的方位（%.1f°，该 %d°）", tyL, AZ))
check(math.abs(st.gp - elWant) < 1.5, string.format("俯仰照射程：%.1f°（%d 格该 %.1f°）", st.gp, RANGE, elWant))
check((e.root.Position - p0).Magnitude < 0.5, "架着的时候车没动")
if G.__gunPart then   -- 发射装填模块跟着转、跟着抬（模型那一块的朝向）
  R.run(0.3)
  local base = e.root.CFrame * CF(0, -def.H / 2, 0)
  local up = base:VectorToObjectSpace(G.__gunPart.CFrame.UpVector)
  -- 导入的零件绕自己的竖轴补了半圈（VehModels 的 TURN）：「上」不受它影响，它偏离竖直多少度就是抬了多少
  local el = math.deg(math.acos(math.max(-1, math.min(1, up.Y))))
  check(math.abs(el - st.gp) < 3, string.format("模型上的发射箱抬起来了（%.1f°，发射架 %.1f°）", el, st.gp))
end

print("⑥ 开火：从第 1 个箱口出去，服务器、客户端同一条弧线")
-- 瞄准点上放一辆敌车（落点打它）
local gy = Map.ground(tgtFlat.X, tgtFlat.Z)
local foe = G.newVehicle("atk", "ztz99a", G.vehBaseAt(VD.get("ztz99a"), tgtFlat.X, tgtFlat.Z, V3(1, 0, 0)))
local foeHp0 = foe.hp
local booms = {}
local oldEx = G.explode
G.explode = function(pos, ww, src, sc, inf)
  table.insert(booms, { p = pos, w = ww, t = R.clock() })
  return oldEx(pos, ww, src, sc, inf)
end
R.run(4)   -- 散布圈收小
C.vfx.logOn = true
C.vfx.log = {}
local mlrsN0 = (C.fxMslFL and C.fxMslFL.mlrsN) or 0
local tF = R.clock()
R.as("client", function() C.driveTryFire() end)
local s = nil
for _ = 1, 30 do
  s = myShots()[1]
  if s then break end
  R.run(0.02)
end
check(s ~= nil, "打出去了一发：" .. table.concat(toasts, " / "))
if not s then
  print(string.format("   调试：gp %.1f ty %.1f  服务器 gp %.1f ty %.1f", st.gp, st.ty, e.gp or -1, e.ty or -1))
  T.summary() return
end
do
  local base = e.root.CFrame * CF(0, -def.H / 2, 0)
  local g = VD.gunCF(def, base, e.ty, e.gp)
  local want = (g * CF(def.mlrs.tubes[1])).Position
  check((s.rkP[1] - want).Magnitude < 0.05, string.format("从第 1 个箱口出去（左箱上排外侧，离箱口 %.2f 格）", (s.rkP[1] - want).Magnitude))
  local d0 = (s.rkP[2] - s.rkP[1]).Unit
  check(d0:Dot(g.LookVector) > 0.999, "顺着发射箱的方向出去")
  local el = math.deg(math.asin(d0.Y))
  check(math.abs(el - st.gp) < 3, string.format("出箱仰角 %.1f°（发射架 %.1f°）", el, st.gp))
  check((s.rkP[4] - V3(tgtFlat.X, s.rkP[4].Y, tgtFlat.Z)).Magnitude < 20, string.format("弧线落点在瞄准点边上（%.1f 格）",
    V3(s.rkP[4].X - tgtFlat.X, 0, s.rkP[4].Z - tgtFlat.Z).Magnitude))
end
R.run(0.3)
local fs = C.flyingShots and C.flyingShots[s.id]
check(fs ~= nil and fs.pathB ~= nil and fs.path and (fs.path[4] - s.rkP[4]).Magnitude < 0.01 and math.abs(fs.pathTf - s.rkTf) < 1e-6,
  "客户端照同一条弧线画（rkPath：四个点、总时间一样）")
if fs then
  check(fs.wm ~= nil and #fs.wm.parts >= 10, "客户端画的是按型号拼的 GMLRS（" .. (fs.wm and #fs.wm.parts or 0) .. " 块）")
  local dc = (fs.p - s.pos).Magnitude
  check(dc < 60, string.format("飞着的时候两边位置对得上（差 %.1f 格）", dc))
end
local cnt = {}
for _, x in ipairs(C.vfx.log or {}) do cnt[x.name] = (cnt[x.name] or 0) + 1 end
check(((C.fxMslFL and C.fxMslFL.mlrsN) or 0) > mlrsN0, "火箭炮的发射效果放了")
check((cnt.samPuff or 0) >= 1 and (cnt.samBlast or 0) >= 1, string.format("炮兵视角（镜头离发射车远）：箱口往前涌的白烟、箱尾往后喷的燃气（%s / %s）",
  tostring(cnt.samPuff), tostring(cnt.samBlast)))
do   -- 镜头就在发射车旁边（LOD 1）：箱尾燃气顶到地上四面掀尘、罩住发射车的烟云
  local base = e.root.CFrame * CF(0, -def.H / 2, 0)
  local g = VD.gunCF(def, base, e.ty, e.gp)
  C.vfx.log = {}
  R.as("client", function() C.fxMslFL.mlrsLaunch((g * CF(def.mlrs.tubes[1])).Position, g.LookVector, 1) end)
  local c2, nG = {}, 0
  for _, x in ipairs(C.vfx.log or {}) do
    c2[x.name] = (c2[x.name] or 0) + 1
    if string.sub(x.name, 1, 1) == "g" then nG = nG + 1 end
  end
  check((c2.samCloud or 0) >= 2 and nG >= 1, string.format("近看：罩住发射车的烟云（%s 团）、箱尾下面地上掀起的尘（%d 层）", tostring(c2.samCloud), nG))
end
C.vfx.logOn = false
local mag0 = e.wst.mlrs.mag
check(mag0 == 11, "还剩 11 发（" .. tostring(mag0) .. "）")

print("⑦ 飞完弧线落在瞄准点、炸了那辆敌车；炮兵视角报的飞行时间 = 弧线的总时间")
local tfS = s.rkTf
T.runUntil(function() return s.gone == true end, tfS + 4, 1 / 30)
check(s.gone == true, "这一发落地了")
local bm = booms[#booms]
check(bm ~= nil and bm.w == w, "按 GMLRS 的伤害炸（" .. tostring(bm and bm.w and bm.w.dmg) .. "）")
if bm then
  local fd = V3(bm.p.X - tgtFlat.X, 0, bm.p.Z - tgtFlat.Z).Magnitude
  local sc = (w.scatter + RANGE * w.scatterK) * 2 + 6
  check(fd < sc, string.format("落在瞄准点边上（%.1f 格，散布圈最大 %.0f）", fd, sc))
  check(math.abs((bm.t - tF) - tfS) < 0.8, string.format("飞了 %.1f 秒（弧线 %.1f 秒）", bm.t - tF, tfS))
  check(math.abs(bm.p.Y - Map.ground(bm.p.X, bm.p.Z)) < 12, string.format("在地上 / 车上炸（离地 %.1f 格）", bm.p.Y - Map.ground(bm.p.X, bm.p.Z)))
end
local nHurt = 0
if foe.wt then
  for _, c in ipairs(foe.wt.crew) do if c.hp < c.max then nHurt = nHurt + 1 end end
  for _, c in ipairs(foe.wt.mods) do if c.hp < c.max then nHurt = nHurt + 1 end end
end
check(not foe.alive or foe.hp < foeHp0 or nHurt > 0,
  string.format("瞄准点上的敌车挨了（%s；伤了 %d 个乘员 / 模块）", foe.alive and "还活着" or "打掉了", nHurt))
local tofShown = nil
for _, t in ipairs(T.texts("秒")) do
  local n = tonumber(string.match(t, "^(%d+%.%d)"))
  if n then tofShown = n end
end
check(tofShown ~= nil and math.abs(tofShown - tfS) < 0.35, string.format("炮兵视角写的飞行时间 %s 秒（这一发飞了 %.1f）", tostring(tofShown), tfS))
check(R.workspace:FindFirstChild("ArtyMarks") ~= nil, "地上画了弧线、散布圈")

print("⑧ 按住开火：3 秒一发连射，第二发从第 2 个箱口出去")
local n0 = #myShots()
local seen = {}
local hb = R.Heartbeat:Connect(function()
  for _, x in ipairs(G.shots) do if x.byEnt == e.id and x.kind == "missile" and not seen[x] then seen[x] = R.clock() end end
end)
local nSend = 0
local sendC = G.R.Drive.OnServerEvent:Connect(function(_, d) if type(d) == "table" and d.op == "fire" then nSend = nSend + 1 end end)
toasts = {}
T.mouse(true)
R.run(4.0)
T.mouse(false)
hb:Disconnect()
sendC:Disconnect()
local list = {}
for x, t in pairs(seen) do list[#list + 1] = { s = x, t = t } end
table.sort(list, function(a, b) return a.t < b.t end)
check(nSend == #list, string.format("客户端发了几次服务器就认了几次（%d / %d）：按射速正好连发的那一条不再因为早到几毫秒被丢掉", #list, nSend))
check(#list >= 2, "按住开火：连着出去了 " .. #list .. " 发")
if #list >= 2 then
  local gap = list[2].t - list[1].t
  check(math.abs(gap - w.rate) < 0.4, string.format("间隔 %.1f 秒（%d 秒一发）", gap, w.rate))
  local base = e.root.CFrame * CF(0, -def.H / 2, 0)
  local g = VD.gunCF(def, base, e.ty, e.gp)
  local i2, best = nil, 1e9
  for i, tb in ipairs(def.mlrs.tubes) do
    local dd = ((g * CF(tb)).Position - list[1].s.rkP[1]).Magnitude
    if dd < best then i2, best = i, dd end
  end
  local i3, best3 = nil, 1e9
  for i, tb in ipairs(def.mlrs.tubes) do
    local dd = ((g * CF(tb)).Position - list[2].s.rkP[1]).Magnitude
    if dd < best3 then i3, best3 = i, dd end
  end
  check(i2 == 2 and i3 == 3, string.format("箱口轮着用（第 %s、%s 个）", tostring(i2), tostring(i3)))
end
check(e.wst.mlrs.mag == 12 - 1 - #list, string.format("弹数对得上（还剩 %d）", e.wst.mlrs.mag))

print("⑧' 打过的管口盖黑的；打空换箱：换好以前还是空的，换好了复原、从第 1 个管子打起")
do
  local function capsShown()   -- 客户端车模上显出来的黑圆柱：{ 第几个 = true }、一共几个
    local v = C.views and C.views[e.model]
    local caps = v and v.M and v.M.tubeCaps
    if not caps then return nil, 0 end
    local on, n = {}, 0
    for i, cp in ipairs(caps) do if cp.Transparency == 0 then on[i] = true n = n + 1 end end
    return on, #caps, caps
  end
  local nShot = 1 + #list
  R.run(0.1)
  check(e.model:GetAttribute("Tf") == nShot, string.format("服务器车模属性 Tf = 打过的管子数（%s；打了 %d 发）", tostring(e.model:GetAttribute("Tf")), nShot))
  local on, nCaps, caps = capsShown()
  local okOn = on ~= nil and nCaps == #def.mlrs.tubes
  for i = 1, #def.mlrs.tubes do if on and (on[i] == true) ~= (i <= nShot) then okOn = false end end
  check(okOn, string.format("客户端：前 %d 个管口盖了黑的、别的还露着弹头（一共 %d 个圆柱）", nShot, nCaps))
  if caps then
    local base = e.root.CFrame * CF(0, -def.H / 2, 0)
    local g = VD.gunCF(def, base, st.ty, st.gp)
    local tip = (g * CF(def.mlrs.tubes[1])).Position
    local dd = (caps[1].Position - tip).Magnitude
    check(dd < 0.6 and math.abs(caps[1].CFrame.XVector:Dot(g.LookVector)) > 0.99,
      string.format("黑圆柱罩在第 1 个管口上、顺着管子（离弹头尖 %.2f 格）——跟着发射箱抬起、转过去", dd))
  end
  -- 打空：服务器上弹匣只剩 1 发（不用再打 8 发），换箱时间临时改短（真的是 120 秒）
  local reload0 = w.reload
  w.reload = 6
  e.wst.mlrs.mag = 1
  R.run(w.rate + 0.3)
  local nBefore = #myShots()
  R.as("client", function() C.driveTryFire() end)
  T.runUntil(function() return #myShots() > nBefore end, 2, 0.02)
  R.run(0.2)
  check(#myShots() == nBefore + 1 and e.model:GetAttribute("Tf") == nShot + 1, string.format("打最后一发：Tf = %s", tostring(e.model:GetAttribute("Tf"))))
  check(e.wst.mlrs.mag == 12 and (e.mlrsI or -1) == 0, string.format("换上新发射箱（弹匣 %d），箱口序号归零（%s）", e.wst.mlrs.mag, tostring(e.mlrsI)))
  R.run(3)
  on, nCaps = capsShown()
  check(e.model:GetAttribute("Tf") == nShot + 1 and on and on[nShot + 1] == true, "换箱的时候管口还是打空的样子")
  T.runUntil(function() return e.model:GetAttribute("Tf") == 0 end, 5, 0.1)
  R.run(0.1)
  on, nCaps = capsShown()
  local nOn = 0
  for _ in pairs(on or {}) do nOn = nOn + 1 end
  check(e.model:GetAttribute("Tf") == 0 and nOn == 0, string.format("换好了：Tf 归零、黑圆柱全藏了（还显着 %d 个）", nOn))
  -- 换好以后打：从第 1 个管子出去
  R.run(0.3)
  local nB2 = #myShots()
  R.as("client", function() C.driveTryFire() end)
  T.runUntil(function() return #myShots() > nB2 end, 2, 0.02)
  local s2 = nil
  for _, x in ipairs(G.shots) do if x.byEnt == e.id and x.kind == "missile" and x ~= s then s2 = x end end
  local all = myShots()
  s2 = all[#all]
  if s2 and s2.rkP then
    local base = e.root.CFrame * CF(0, -def.H / 2, 0)
    local g = VD.gunCF(def, base, e.ty, e.gp)
    local bi, bd = nil, 1e9
    for i, tb in ipairs(def.mlrs.tubes) do
      local dd = ((g * CF(tb)).Position - s2.rkP[1]).Magnitude
      if dd < bd then bi, bd = i, dd end
    end
    check(bi == 1 and e.model:GetAttribute("Tf") == 1, string.format("新发射箱从第 %s 个管子打起（Tf = %s）", tostring(bi), tostring(e.model:GetAttribute("Tf"))))
  else
    check(false, "换好以后没打出去：" .. table.concat(toasts, " / "))
  end
  w.reload = reload0
end

print("⑨ 踩油门：先转回正前、再放平，收好以前车不动")
R.as("client", function() C.driveToggleSight() end)
R.run(0.3)
local pos0 = e.root.Position
T.key(Enum.KeyCode.W, true)
R.run(1.0)
check(st.erectOn == false, "踩油门：开始收发射架")
check((e.root.Position - pos0).Magnitude < 0.5, string.format("收好以前车不动（挪了 %.2f 格）", (e.root.Position - pos0).Magnitude))
local minGpTurning = 99
T.runUntil(function()
  if math.abs(((st.ty + 180) % 360) - 180) > 0.6 then minGpTurning = math.min(minGpTurning, st.gp) end
  return math.abs(((st.ty + 180) % 360) - 180) < 0.6
end, 12, 1 / 30)
check(math.abs(((st.ty + 180) % 360) - 180) < 0.6, "转回正前")
check(minGpTurning >= def.turret.erect.deg - 0.5, string.format("转的时候一直抬着（最低 %.1f°）：发射箱不会砸在车上", minGpTurning))
local tD = R.clock()
T.runUntil(function() return (st.gp or 99) < 0.3 end, 12, 1 / 30)
check(st.gp < 0.3, string.format("再放平（%.1f 秒）", R.clock() - tD))
check((e.root.Position - pos0).Magnitude < 1.5, "放平以前没开走")
R.run(3)
check((e.root.Position - pos0).Magnitude > 4, string.format("收好以后开走了（%.1f 格）", (e.root.Position - pos0).Magnitude))
T.key(Enum.KeyCode.W, false)
G.explode = oldEx

check(#R.errors == 0, "没有报错：" .. table.concat(R.errors, " | "):sub(1, 600))
T.summary()

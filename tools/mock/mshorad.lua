-- M-SHORAD（模拟器）：python3 tools/mock/run.py tools/mock/mshorad.lua
--   12-11 B 第七十七包（用户「继续打磨」：第七十四包推迟的那件——M-SHORAD 原来是 M1126 运兵车 + 一个小机枪站、只有 30 毫米炮）：
--   ① 型号表：座圈 / 耳轴 / 炮口 / 并列机枪口 / 光电头照 RIwP 炮塔模型的元数据（tools/models/riwp.py 写的）；
--      四个毒刺管口、两枚地狱火的弹心落在模型那几块上；地狱火的数（伤害表、弹药栏的图、客户端画弹借的型、名字）
--   ② 导入的模型：RIwP 炮塔换掉原来的小机枪站（Turret_1 / 2、Gun_1 不摆）、车体换成切掉车顶立柱的两块、四角的雷达；
--      看得见的弹（毒刺前盖 / 地狱火）按组记好（VehModels M.ammoVis），跟着炮俯仰
--   ③ 毒刺：Q 锁住靶机发一枚，从第 1 个管口出去；车模属性 Sf = 1，客户端第 1 个前盖藏起来（别的还在）
--   ④ 地狱火：压着敌车打，从上面那根导轨挂着的那枚的位置出去、打中；Af = 1，上面那枚藏起来；第二枚从下面那根出去
--   ⑤ 30 毫米炮从炮口、并列机枪从炮右边的枪口出去
--   ⑥ 在自己的据点里补给：打过的毒刺管、两根导轨马上装上（Sf / Af 归零），车模复原；补完从第 1 个打起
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
local RS = R.services.ReplicatedStorage
local nImp = T.fakeImport("stryker")
local me = T.join("P1", 8177, true)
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
local IM = R.require(RS:FindFirstChild("ImportedMeta"))
local WD = R.require(RS:FindFirstChild("WtDamage"))
local AP = R.require(RS:FindFirstChild("AmmoPics"))
local Lang = R.require(RS:FindFirstChild("Lang"))
local Map = G.Map
local cam = R.workspace.CurrentCamera

print("① 型号表")
local def = VD.get("mshorad")
local info = IM.m.stryker
local function v3(t) return V3(t[1], t[2], t[3]) end
local TUR, GUN = v3(info.tur), v3(info.gun)
check(IM.alias.mshorad == "stryker" and nImp > 20, "用斯特赖克的模型（导入了 " .. nImp .. " 块）")
check(table.concat(def.weapons, ",") == "ac30,sfim92,hf114l,coax", "武器：30 毫米炮、毒刺、地狱火、并列机枪（" .. table.concat(def.weapons, ",") .. "）")
check((def.turret.pivot - TUR).Magnitude < 0.01, string.format("座圈转轴照元数据（%.2f, %.2f, %.2f）", def.turret.pivot.X, def.turret.pivot.Y, def.turret.pivot.Z))
check((def.gun.pivot - (GUN - TUR)).Magnitude < 0.01 and math.abs(def.gun.len - info.muz) < 1e-6,
  string.format("耳轴在座圈上 %.2f、前 %.2f；炮口离耳轴 %.2f", def.gun.pivot.Y, -def.gun.pivot.Z, def.gun.len))
check(def.coax and (def.coax - (v3(info.coax) - TUR)).Magnitude < 0.01, "并列机枪口照元数据（炮右边）")
check(def.sight and (def.sight - (v3(info.sight) - TUR)).Magnitude < 0.01, "光电头照元数据（炮左边）")
check(def.sam and #def.sam.tubes == 4 and def.sam.frame == nil, "毒刺：四个管口，耳轴系（跟着炮俯仰）")
local okS = true
for i, t in ipairs(def.sam.tubes) do
  local p = info.parts["Gun_S" .. i]
  local c = p and (v3(p.c) - GUN)
  if not c or math.abs(c.X - t.X) > 0.01 or math.abs(c.Y - t.Y) > 0.01 or math.abs(c.Z - t.Z) > 0.12 then okS = false end
end
check(okS, "四个管口正好在模型上那四个前盖的位置（Gun_S1～4，左边的发射箱：左右两列、上下两排）")
check(def.sam.tubes[1].X < -1.5, "毒刺在炮左边（配图：车左边毒刺、右边地狱火）")
check(def.atgmTubes and #def.atgmTubes == 2, "地狱火：两根导轨")
local okH = true
for i, t in ipairs(def.atgmTubes) do
  local p = info.parts["Gun_H" .. i]
  local c = p and (v3(p.c) - GUN)
  if not c or math.abs(c.X - t.X) > 0.02 or math.abs(c.Y - t.Y) > 0.02 or math.abs(c.Z - t.Z) > 0.5 or t.X < 1.5 then okH = false end
end
check(okH and def.atgmTubes[1].Y > def.atgmTubes[2].Y, "两枚地狱火的弹心照模型（炮右边上下两枚，先打上面那枚）")
local hw = VD.W.hf114l
check(hw and hw.kind == "atgm" and hw.mag == 2 and hw.range >= 20000, "AGM-114L：两发、射程 8 公里")
check(WD.WPN.hf114l and WD.WPN.hf114l.tandem == true, "伤害表：串联破甲战斗部")
check(AP.w.hf114l == "hf114l" and AP.pics.hf114l ~= nil and AP.pics1.hf114l ~= nil, "弹药栏有地狱火自己的图（2 倍、1 倍两套）")
check(AD.W.agm114 ~= nil, "客户端画弹借直升机的 AGM-114（XrRound.ATGM_LIKE）")
check(Lang.t("en", "vw.hf114l") == "AGM-114L Hellfire" and Lang.t("zh", "vw.hf114l") == "「地狱火」反坦克导弹", "武器名字（" .. tostring(Lang.t("en", "vw.hf114l")) .. "）")

T.runUntil(function() return G.round.phase == "battle" end, 60)
-- 出车：找块平地，前方 500～900 格要是看得见的平地（地狱火打的敌车放在那儿）
local hrp = me.Character and me.Character:FindFirstChild("HumanoidRootPart")
local hp = hrp and hrp.Position or V3(Map.CAMP.x, 0, Map.CAMP.z)
-- 看得见：从炮（离地约 9 格）到敌车（离地 3 格）的视线，沿途地面都在视线下面 4 格以上（地狱火贴着视线飞，中间有坡会扎进去）
local function flatLine(x0, z0, x1, z1)
  local h0, h1 = Map.ground(x0, z0) + 9, Map.ground(x1, z1) + 3
  for k = 1, 39 do
    local f = k / 40
    local x, z = x0 + (x1 - x0) * f, z0 + (z1 - z0) * f
    if not Map.isLand(x, z) or Map.ground(x, z) > h0 + (h1 - h0) * f - 4 then return false end
  end
  return Map.isLand(x1, z1) and Map.slope(x1, z1) < 0.2
end
local bx, bz, tgt = nil, nil, nil
for k = 0, 47 do
  local a = k / 48 * math.pi * 2
  for _, r in ipairs({ 40, 80, 140 }) do
    local x, z = hp.X + math.cos(a) * r, hp.Z + math.sin(a) * r
    local ok = Map.isLand(x, z) and Map.slope(x, z) < 0.12
    for _, dz in ipairs({ -12, 12 }) do ok = ok and Map.isLand(x, z + dz) and Map.slope(x, z + dz) < 0.15 end
    if ok then
      for _, rg in ipairs({ 700, 550, 900, 450 }) do
        for _, az in ipairs({ 0, 15, -15, 30, -30 }) do
          local aa = math.rad(az)
          local tx, tz = x + math.sin(aa) * rg, z - math.cos(aa) * rg   -- 车头朝 −Z：方位往右为正
          if flatLine(x, z, tx, tz) then bx, bz, tgt = x, z, V3(tx, 0, tz) break end
        end
        if tgt then break end
      end
    end
    if tgt then break end
  end
  if tgt then break end
end
if not tgt then
  bx, bz = hp.X + 40, hp.Z
  tgt = V3(bx, 0, bz - 600)
  print("   （没找到前面一路平的地方：照常放，地狱火打不打得中看地形）")
end
local e = G.newVehicle("def", "mshorad", G.vehBaseAt(def, bx, bz, V3(0, 0, -1)))
if hrp then me.Character:PivotTo(CF(bx + def.W / 2 + 4, Map.height(bx, bz) + 3, bz)) end
R.run(0.5)
T.act("enterVeh", e.id)
R.run(0.3)
local st = C.drive
check(P.vehicle == e and st ~= nil, "坐上了 M-SHORAD")
if not st then T.summary() return end
T.runUntil(function() return not (C.aaRadarPower and C.aaRadarPower() == "boot") end, 10, 0.1)   -- 雷达开机预热

print("② 导入的模型：RIwP 炮塔换掉原来的机枪站，四角的雷达，看得见的弹按组记好")
local v = C.views and C.views[e.model]
local byName = {}
if v and v.model then
  for _, x in ipairs(v.model:GetDescendants()) do
    if x:IsA("BasePart") then byName[string.gsub(x.Name, "^V_stryker__", "")] = x end
  end
end
check(byName.Turret_R1 ~= nil and byName.Gun_R1 ~= nil and byName.Gun_R2 ~= nil, "摆上了 RIwP 炮塔（Turret_R1、Gun_R1～3）")
check(byName.Turret_1 == nil and byName.Turret_2 == nil and byName.Gun_1 == nil, "原来的小机枪站（Turret_1 / 2、Gun_1）不摆")
check(byName.Body_1x ~= nil and byName.Body_2x ~= nil and byName.Body_1 == nil and byName.Body_2 == nil, "车体换成切掉车顶立柱的两块（Body_1x / 2x）")
check(byName.Body_M1 ~= nil and byName.Body_M2 ~= nil, "四角的雷达（Body_M1 罩子、Body_M2 天线面）")
local AV = v and v.M and v.M.ammoVis
local function nParts(t) local n = 0 for _ in pairs(t or {}) do n = n + 1 end return n end
check(AV and AV.sam and #AV.sam == 4 and AV.atgm and #AV.atgm == 2, string.format("看得见的弹：毒刺前盖 %d 组、地狱火 %d 组",
  AV and AV.sam and #AV.sam or 0, AV and AV.atgm and #AV.atgm or 0))
check(AV and AV.atgm and AV.atgm[1] and #AV.atgm[1] == 4, "一枚地狱火 4 块（弹体、头罩、黄环、棕环）一起藏")
local function base() return e.root.CFrame * CF(0, -def.H / 2, 0) end
if byName.Turret_R1 then
  local lp = base():PointToObjectSpace(byName.Turret_R1.Position)
  local want = v3(info.parts.Turret_R1.c)
  check((lp - want).Magnitude < 0.1, string.format("炮塔摆在座圈上（差 %.2f 格）", (lp - want).Magnitude))
end
local function capAt(i)   -- 第 i 个毒刺前盖（客户端的那一块）离管口多远
  local g = VD.gunCF(def, base(), st.ty, st.gp)
  local part = AV and AV.sam and AV.sam[i] and AV.sam[i][1]
  return part and (part.Position - (g * CF(def.sam.tubes[i])).Position).Magnitude or 99
end
check(capAt(1) < 0.15 and capAt(4) < 0.15, string.format("前盖罩在管口上（第 1 个差 %.2f、第 4 个差 %.2f 格）", capAt(1), capAt(4)))
local function shown(list) local n = 0 for _, it in ipairs(list or {}) do for _, p in ipairs(it) do if p.Transparency < 0.5 then n = n + 1 break end end end return n end
local function hiddenSet(list)   -- 藏起来的那几组：{ [i] = true }
  local out = {}
  for i, it in ipairs(list or {}) do
    local all = #it > 0
    for _, p in ipairs(it) do if p.Transparency < 0.5 then all = false end end
    if all then out[i] = true end
  end
  return out
end
check(shown(AV and AV.sam) == 4 and shown(AV and AV.atgm) == 2, "刚出车：四个前盖、两枚地狱火都在")

local function fireFor(sec)
  local n = math.max(1, math.floor(sec * 30))
  for _ = 1, n do
    R.as("client", function() C.driveTryFire() end)
    R.run(1 / 30)
  end
end
local function lookAt(p)
  local d = (p - cam.CFrame.Position).Unit
  st.camYaw = math.atan2(-d.X, -d.Z)
  st.camPitch = clamp(math.asin(d.Y), -0.75, 0.6)
end
local launch0, mg0 = G.launch, G.mgShot
local launched = {}
G.mgShot = function(o, dir, w, S, ign, wid, ...)   -- 机枪走真弹道那条路（Weapons.lua G.mgShot），不经过 G.launch
  if type(ign) == "table" and ign[1] == e.model then table.insert(launched, { pos = o, vel = dir, w = w, kind = "mg", t = R.clock() }) end
  return mg0(o, dir, w, S, ign, wid, ...)
end
local booms = {}
local ex0 = G.explode
G.explode = function(pos, ww, ...)
  table.insert(booms, { p = pos, w = ww, t = R.clock() })
  return ex0(pos, ww, ...)
end
G.launch = function(s)
  if s.byEnt == e.id or (s.ignore and s.ignore[1] == e.model) then
    table.insert(launched, { s = s, pos = s.pos, vel = s.vel, w = s.w, kind = s.kind, t = R.clock() })
  end
  return launch0(s)
end
local function lastOf(pred) for i = #launched, 1, -1 do if pred(launched[i]) then return launched[i] end end return nil end

print("③ 毒刺：Q 锁住靶机发一枚，从第 1 个管口出去，车模上第 1 个前盖掉了")
local vp = e.root.Position
local bf = base().LookVector
local fwd = V3(bf.X, 0, bf.Z).Unit
local right = V3(-fwd.Z, 0, fwd.X)
local gy = Map.ground(vp.X, vp.Z)
local slant = 4200
local p0 = V3(vp.X, gy + 320, vp.Z) + fwd * math.sqrt(slant * slant - 320 * 320) - right * 100
local foe = G.newEnt({ kind = "air", team = "atk", cat = "air", hp = 900, size = V3(16, 6, 24), cf = R.CFrame.lookAt(p0, p0 + right), air = true })
foe.model:SetAttribute("Model", "j20")
-- 斜着朝车飞过来（径向速度够大：横着飞的落在雷达的多普勒盲区里，GroundRadars notch）
local fly = { p = p0, v = (right * 0.45 - fwd * 0.9).Unit * 120 }
local conn = R.Heartbeat:Connect(function(dt)
  if foe.alive then
    fly.p = fly.p + fly.v * dt
    G.moveEnt(foe, R.CFrame.lookAt(fly.p, fly.p + fly.v))
  end
end)
local toasts = {}
local oldToast = C.toast
C.toast = function(msg, kind) table.insert(toasts, tostring(msg)) if oldToast then return oldToast(msg, kind) end end
C.driveWeapon(2)
R.run(0.2)
for _ = 1, 8 do lookAt(fly.p) R.run(0.25) end   -- 雷达扫一圈、炮塔转过去
local fs
for _ = 1, 3 do
  lookAt(fly.p)
  T.tap(Enum.KeyCode.Q)
  R.run(0.2)
  fs = C.aaFcsState and C.aaFcsState()
  if fs and fs.lockId == foe.id then break end
  if fs and fs.lockId then T.tap(Enum.KeyCode.Q) R.run(0.1) end
  R.run(0.8)
end
if not (fs and fs.lockId == foe.id) then print("   （锁不上：" .. table.concat(toasts, " / ") .. "）") end
check(fs and fs.lockId == foe.id, "Q 锁住了靶机（" .. tostring(fs and fs.lockId) .. "）")
local magS = e.wst.sfim92.mag
for _ = 1, 6 do lookAt(fly.p) R.run(0.3) end   -- 炮塔 / 发射箱转过去
local nL = #launched
fireFor(0.1)
R.run(0.3)
local Ls = lastOf(function(x) return x.kind == "missile" and x.w and (x.w == AD.W.sfim92 or x.w.base == AD.W.sfim92) end)
check(#launched == nL + 1 and Ls ~= nil and Ls.s.tgt == foe, "发了一枚毒刺，追锁住的那架")
if Ls then
  local g = VD.gunCF(def, base(), e.ty, e.gp)
  local dd = (Ls.pos - (g * CF(def.sam.tubes[1])).Position).Magnitude
  check(dd < 0.3, string.format("从第 1 个管口出去（差 %.2f 格）", dd))
end
check(e.wst.sfim92.mag == magS - 1, string.format("毒刺 %d → %d 枚", magS, e.wst.sfim92.mag))
check(e.model:GetAttribute("Sf") == 1, "车模属性 Sf = 1（打过 1 个管子）")
R.run(0.2)
local hs = hiddenSet(AV and AV.sam)
check(hs[1] == true and not hs[2] and not hs[3] and not hs[4], "客户端：第 1 个前盖藏起来了，别的三个还在")
do
  local hp0 = foe.hp
  T.runUntil(function() return not foe.alive or foe.hp < hp0 end, 14)
  check(not foe.alive or foe.hp < hp0, string.format("打中了（靶机 %d → %d）", hp0, math.floor(foe.alive and foe.hp or 0)))
end
conn:Disconnect()
if foe.alive then foe.alive = false if foe.model then foe.model:Destroy() end end

print("④ 地狱火：压着敌车打，从上面那根导轨出去、打中；Af = 1，第二枚从下面那根出去")
local gT = Map.ground(tgt.X, tgt.Z)
local tank = G.newVehicle("atk", "ztz99a", G.vehBaseAt(VD.get("ztz99a"), tgt.X, tgt.Z, V3(1, 0, 0)))
local aimP = V3(tgt.X, gT + 3, tgt.Z)
print(string.format("   （敌车在 %.0f 格外）", (V3(tgt.X, 0, tgt.Z) - V3(vp.X, 0, vp.Z)).Magnitude))
C.driveWeapon(3)
R.run(0.2)
for _ = 1, 10 do lookAt(aimP) R.run(0.2) end
local tankHp0 = tank.hp
local function tankHurt()
  if not tank.alive or tank.hp < tankHp0 then return true end
  if tank.wt then
    for _, c in ipairs(tank.wt.crew) do if c.hp < c.max then return true end end
    for _, c in ipairs(tank.wt.mods) do if c.hp < c.max then return true end end
  end
  return false
end
local function isHf(x) return x.kind == "missile" and x.w and (x.w == hw or x.w.base == hw) end
nL = #launched
fireFor(0.1)
R.run(0.1)
local L1 = lastOf(isHf)
check(L1 ~= nil and #launched == nL + 1, "发了一枚地狱火")
if L1 then
  local g = VD.gunCF(def, base(), e.ty, e.gp)
  local dd = (L1.pos - (g * CF(def.atgmTubes[1])).Position).Magnitude
  check(dd < 0.3, string.format("从上面那根导轨挂着的那枚的位置出去（差 %.2f 格）", dd))
  check(L1.vel.Unit:Dot(g.LookVector) > 0.99, "顺着炮的指向出去")
end
check(e.wst.hf114l.mag == 1 and e.model:GetAttribute("Af") == 1, string.format("还剩 %d 枚，车模属性 Af = %s", e.wst.hf114l.mag, tostring(e.model:GetAttribute("Af"))))
R.run(0.2)
local ha = hiddenSet(AV and AV.atgm)
check(ha[1] == true and not ha[2], "客户端：上面那枚藏起来了，下面那枚还在")
for _ = 1, 15 do
  lookAt(aimP)
  R.run(0.1)
  if tankHurt() then break end
end
T.runUntil(function() lookAt(aimP) return tankHurt() or (L1 and L1.s.gone) end, 3)
R.run(0.2)
check(tankHurt(), string.format("打中了敌车（%s）", tank.alive and "还活着、挨了" or "打掉了"))
if not tankHurt() and L1 then
  local sp = L1.s.pos
  local tp = tank.root and tank.root.Position or tgt
  print(string.format("   调试：导弹 gone=%s 在 (%.0f, %.0f, %.0f)，离敌车 %.1f 格；敌车 (%.0f, %.0f, %.0f)；爆炸 %d 次", tostring(L1.s.gone), sp.X, sp.Y, sp.Z,
    (sp - tp).Magnitude, tp.X, tp.Y, tp.Z, #booms))
  for _, b in ipairs(booms) do print(string.format("     爆炸 (%.0f, %.0f, %.0f) 离敌车 %.1f 格、离地 %.1f", b.p.X, b.p.Y, b.p.Z, (b.p - tp).Magnitude, b.p.Y - Map.ground(b.p.X, b.p.Z))) end
end
-- 第二枚：从下面那根出去
R.run(hw.rate + 0.3)
if not tank.alive then   -- 第一枚就打掉了：再放一辆
  tank = G.newVehicle("atk", "ztz99a", G.vehBaseAt(VD.get("ztz99a"), tgt.X + 12, tgt.Z, V3(1, 0, 0)))
  tankHp0 = tank.hp
  aimP = V3(tgt.X + 12, gT + 3, tgt.Z)
end
for _ = 1, 6 do lookAt(aimP) R.run(0.2) end
nL = #launched
fireFor(0.1)
R.run(0.2)
local L2 = lastOf(isHf)
check(L2 ~= nil and L2 ~= L1, "第二枚发出去了")
if L2 and L2 ~= L1 then
  local g = VD.gunCF(def, base(), e.ty, e.gp)
  local dd = (L2.pos - (g * CF(def.atgmTubes[2])).Position).Magnitude
  check(dd < 0.3, string.format("第二枚从下面那根导轨出去（差 %.2f 格）", dd))
end
R.run(0.2)
ha = hiddenSet(AV and AV.atgm)
check(e.wst.hf114l.mag == 0 and e.model:GetAttribute("Af") == 2 and ha[1] and ha[2], "两枚都打了：Af = 2、导轨上都空了")
R.run(3)
nL = #launched
fireFor(0.1)
R.run(0.2)
check(lastOf(isHf) == L2, "打空了不再发（没有备弹）")

print("⑤ 30 毫米炮从炮口、并列机枪从炮右边的枪口出去")
do
  -- 静止时（炮塔朝前、炮放平）元数据里的炮口 / 枪口
  local b0 = CF(0, 0, 0)
  local mz0 = VD.muzzle(def, b0, 0, 0).Position
  check((mz0 - (GUN + V3(0, 0, -info.muz))).Magnitude < 0.01, string.format("炮口：耳轴前 %.2f 格（模型炮管最前头）", info.muz))
  local cx0 = VD.muzzle(def, b0, 0, 0, "coax").Position
  check((cx0 - (v3(info.coax) + V3(0, 0, -(def.coaxLen or 1.2)))).Magnitude < 0.01 and cx0.X > GUN.X, "并列机枪口在炮右边（元数据 coax 再往前一点）")
end
for _, it in ipairs({ { 1, "ac30", nil, "30 毫米炮" }, { 4, "coax", "coax", "并列机枪" } }) do
  C.driveWeapon(it[1])
  R.run(0.3)
  for _ = 1, 3 do lookAt(aimP) R.run(0.1) end
  nL = #launched
  fireFor(0.1)
  local got = launched[nL + 1]
  check(got ~= nil, it[4] .. "打出去了")
  if got then
    local mz = VD.muzzle(def, base(), e.ty, e.gp, it[3]).Position
    local dd = (got.pos - mz).Magnitude
    check(dd < 1.0, string.format("%s从%s出去（差 %.2f 格）", it[4], it[3] and "枪口" or "炮口", dd))
  end
  R.run(0.5)
end

print("⑥ 据点补给：打过的毒刺管、两根导轨马上装上，车模复原；补完从第 1 个打起")
do
  local pt = nil
  for _, s in pairs(G.points or {}) do pt = s break end
  check(pt ~= nil, "有据点")
  if pt then
    local keep = { x = pt.x, y = pt.y, z = pt.z, owner = pt.owner, locked = pt.locked }
    local p = e.root.Position
    pt.x, pt.y, pt.z, pt.owner, pt.locked = p.X, p.Y, p.Z, "def", false   -- 把一个据点挪到车底下、算我方的
    T.runUntil(function() return e.wst.hf114l.mag == 2 and e.wst.sfim92.mag == 4 end, 20, 0.25)
    check(e.wst.hf114l.mag == 2 and e.wst.sfim92.mag == 4, string.format("补满了：地狱火 %d、毒刺 %d（装在发射架上，不是备弹）", e.wst.hf114l.mag, e.wst.sfim92.mag))
    check((e.model:GetAttribute("Af") or 0) == 0 and (e.model:GetAttribute("Sf") or 0) == 0, string.format("Af = %s、Sf = %s（归零）", tostring(e.model:GetAttribute("Af")), tostring(e.model:GetAttribute("Sf"))))
    R.run(0.3)
    check(shown(AV and AV.sam) == 4 and shown(AV and AV.atgm) == 2, "客户端：四个前盖、两枚地狱火都回来了")
    pt.x, pt.y, pt.z, pt.owner, pt.locked = keep.x, keep.y, keep.z, keep.owner, keep.locked
    -- 补完再打一枚地狱火：从上面那根（第 1 根）出去
    C.driveWeapon(3)
    R.run(0.3)
    for _ = 1, 4 do lookAt(aimP) R.run(0.2) end
    R.run(hw.rate)
    nL = #launched
    fireFor(0.1)
    R.run(0.2)
    local L3 = lastOf(isHf)
    if L3 and L3 ~= L2 then
      local g = VD.gunCF(def, base(), e.ty, e.gp)
      local dd = (L3.pos - (g * CF(def.atgmTubes[1])).Position).Magnitude
      check(dd < 0.3 and e.model:GetAttribute("Af") == 1, string.format("补完从第 1 根打起（差 %.2f 格，Af = %s）", dd, tostring(e.model:GetAttribute("Af"))))
    else
      check(false, "补完没打出去")
    end
  end
end
G.launch, G.mgShot, G.explode = launch0, mg0, ex0

check(#R.errors == 0, "没有报错：" .. table.concat(R.errors, " | "):sub(1, 600))
T.summary()

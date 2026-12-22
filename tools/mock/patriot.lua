-- 爱国者发射车（模拟器）：python3 tools/mock/run.py tools/mock/patriot.lua
--   12-09 B 第七十四包（用户「导弹发射车啥的也搞起来」）：爱国者原来武器表是空的、不给选（needsAir），现在做成真能打的——
--   ① 能选：经典模式的召唤点 / 出车列表里有它；武器是 4 枚 MIM-104E GEM-T，射程照估算卡（160 公里）
--   ② 原模型的发射箱抬着 38°：导入的模型按 gun.rest 绕铰链放平当零位（俯仰 0 = 行军，38 = 原模型的姿势）
--   ③ 刚出车：发射架放平；停稳 1 秒以后自动起竖，约 9 秒到 38°；起竖到一半时角度对得上液压的速度
--   ④ 没竖起来按开火：不发（提示「发射架还没竖起来」）
--   ⑤ 竖起来以后方位跟着准星转（左右 110° 射界；射界外的不让车体自己转过去）
--   ⑥ 锁住一架敌机发射：弹从发射箱口出去（4 个口轮流）、朝发射架的方向（38° 仰角）冲出去；箱盖碎片、箱尾燃气、罩车的白烟
--   ⑦ 经弹跟踪（TVM）：发射车的雷达一直跟着——打中
--   ⑧ 踩油门：先转回正前、再放平，收好以前车不动；收好以后才走
--   12-11 B 第七十六包（用户「继续打磨」）：四条支腿切出来了（tools/models/legsplit.py，元数据 g = "Leg"）——
--   ②' 刚出车支腿是收起来的（绕铰链往上折 75°、千斤顶提起），车身那块换成切过的 Body_2x
--   ③' 停稳以后先放支腿（先放平、再落千斤顶，legs.t 秒），零件跟着本地的展开程度摆；支腿落地了发射架才起竖；服务器车模属性 Lg 跟着
--   ⑧' 收的时候发射架先放平，支腿才收，支腿收好以前车不动
local T = dofile(MOCK_DIR .. "/common.lua")
pcall(function() io.stdout:setvbuf("line") end)
local R, V3, CF, Enum = T.R, T.V3, T.CF, T.Enum
local check = T.check

-- ② 用的假导入模型：车体两块、发射箱一块（MeshPart 在模拟器里用普通 Part 顶：VehModels 只认 BasePart）
local RS = R.services.ReplicatedStorage
do
  local imp = RS:FindFirstChild("Imported") or R.Instance.new("Folder")
  imp.Name = "Imported"
  imp.Parent = RS
  local veh = imp:FindFirstChild("Veh") or R.Instance.new("Folder")
  veh.Name = "Veh"
  veh.Parent = imp
  local f = R.Instance.new("Folder")
  f.Name = "patriot"
  f.Parent = veh
  for _, nm in ipairs({ "Body_1", "Body_2", "Body_2x", "Gun_1", "Leg_A1", "Leg_A2", "Leg_A3", "Leg_A4", "Leg_J1", "Leg_J2", "Leg_J3", "Leg_J4" }) do
    local p = R.Instance.new("Part")
    p.Name = "V_patriot__" .. nm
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
local me = T.join("P1", 8153, true)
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
local Map = G.Map
local cam = R.workspace.CurrentCamera

print("① 能选、武器")
local def = VD.get("patriot")
check(def ~= nil and not def.needsAir, "爱国者不再要等「有飞机」才给选")
local inList = false
for _, id in ipairs(G.vehModels("def")) do if id == "patriot" then inList = true end end
check(inList, "守方出车列表里有爱国者")
check(def.weapons[1] == "spac2" and VD.W.spac2.mag == 4, "武器：4 枚 GEM-T（模型上 4 个发射箱）")
local aw = AD.W.spac2
check(aw and aw.wt and aw.wt.n == "MIM-104E GEM-T" and aw.wt.est == true, "飞行参数照估算卡（标了「估」）：" .. tostring(aw and aw.wt and aw.wt.n))
check(VD.W.spac2.range > 100000, string.format("射程照卡：%.0f 公里", VD.W.spac2.range / 2800))
check(#def.sam.tubes == 4, "4 个发射箱口")

T.runUntil(function() return G.round.phase == "battle" end, 60)
-- 出车（开战以后再上车：准备阶段停着不动，发射架会先竖起来）
local hrp = me.Character and me.Character:FindFirstChild("HumanoidRootPart")
local hp = hrp and hrp.Position or V3(Map.CAMP.x, 0, Map.CAMP.z)
local bx, bz = hp.X + 30, hp.Z
for k = 0, 35 do
  local a = k / 36 * math.pi * 2
  local x, z = hp.X + math.cos(a) * 40, hp.Z + math.sin(a) * 40
  local ok = Map.isLand(x, z) and Map.slope(x, z) < 0.12
  for _, dz in ipairs({ -16, 16 }) do ok = ok and Map.isLand(x, z + dz) and Map.slope(x, z + dz) < 0.15 end
  if ok then bx, bz = x, z break end
end
local e = G.newVehicle("def", "patriot", G.vehBaseAt(def, bx, bz, V3(0, 0, -1)))
if hrp then me.Character:PivotTo(CF(bx + def.W / 2 + 4, Map.height(bx, bz) + 3, bz)) end
R.run(0.5)
T.act("enterVeh", e.id)
R.run(0.3)
local st = C.drive
check(P.vehicle == e and st ~= nil, "坐上了爱国者")
if not st then T.summary() return end

print("② 导入的模型：发射箱绕铰链放平当零位")
do
  local info = IM.m.patriot
  local gp = info.parts.Gun_1
  local c = V3(gp.c[1], gp.c[2], gp.c[3])
  local hinge = def.turret.pivot + def.gun.pivot
  local rel = c - hinge
  local a = math.rad(-def.gun.rest)
  local flat = hinge + V3(rel.X, rel.Y * math.cos(a) - rel.Z * math.sin(a), rel.Y * math.sin(a) + rel.Z * math.cos(a))
  local v = C.views and C.views[e.model]
  local gunPart = nil
  if v and v.model then
    for _, x in ipairs(v.model:GetDescendants()) do
      if x:IsA("BasePart") and math.abs(x.Size.Y - gp.s[2]) < 1e-3 and math.abs(x.Size.Z - gp.s[3]) < 1e-3 then gunPart = x end
    end
  end
  check(gunPart ~= nil, "客户端用了导入的模型（找到发射箱那一块）")
  if gunPart then
    local base = e.root.CFrame * CF(0, -def.H / 2, 0)
    local lp = base:PointToObjectSpace(gunPart.Position)
    check((lp - flat).Magnitude < 0.8, string.format("俯仰 0：发射箱中心在放平的位置（%.1f, %.1f, %.1f；该在 %.1f, %.1f, %.1f）",
      lp.X, lp.Y, lp.Z, flat.X, flat.Y, flat.Z))
    print(string.format("   发射箱中心离地 %.1f 格（原模型抬着时 %.1f）", lp.Y, c.Y))
  end
  G.__gunPart, G.__gunC = gunPart, c
end

-- 支腿那几块：在客户端的车模里按名字找（克隆的零件名字照原样），算它在车底座系里该在哪（VehDefs.legCF：展开程度 k）
local legParts = {}
do
  local v = C.views and C.views[e.model]
  for _, nm in ipairs({ "Leg_A1", "Leg_A2", "Leg_A3", "Leg_A4", "Leg_J1", "Leg_J2", "Leg_J3", "Leg_J4" }) do
    local found = nil
    if v and v.model then
      for _, x in ipairs(v.model:GetDescendants()) do
        if x:IsA("BasePart") and x.Name == "V_patriot__" .. nm then found = x end
      end
    end
    local mp = IM.m.patriot.parts[nm]
    legParts[nm] = { part = found, meta = mp }
  end
end
local function legWant(nm, k)
  local mp = legParts[nm].meta
  local h = V3(mp.hp[1], mp.hp[2], mp.hp[3])
  local c = V3(mp.c[1], mp.c[2], mp.c[3])
  return (VD.legCF(def, h, (h.X < 0) and -1 or 1, k, mp.lk == "j") * CF(c - h)).Position
end
local function legErr(k)   -- 八块零件离该在的地方最远差多少格（在 View 上一次摆零件用的车身坐标系里比：车身带着悬挂的起伏，跟车底座差零点几格）
  local v = C.views and C.views[e.model]
  local base = (v and (v.putH or v.hullF)) or (e.root.CFrame * CF(0, -def.H / 2, 0))
  local worst = 0
  for nm, L in pairs(legParts) do
    if not L.part then return 99 end
    worst = math.max(worst, (base:PointToObjectSpace(L.part.Position) - legWant(nm, k)).Magnitude)
  end
  return worst
end
print("②' 支腿：刚出车是收起来的")
do
  local v = C.views and C.views[e.model]
  local n2, n2x = 0, 0
  local s2, s2x = IM.m.patriot.parts.Body_2.s, IM.m.patriot.parts.Body_2x.s
  for _, x in ipairs(v and v.model and v.model:GetDescendants() or {}) do
    if x:IsA("BasePart") then
      if math.abs(x.Size.X - s2[1]) < 1e-3 and math.abs(x.Size.Y - s2[2]) < 1e-3 then n2 = n2 + 1 end
      if math.abs(x.Size.X - s2x[1]) < 1e-3 and math.abs(x.Size.Y - s2x[2]) < 1e-3 then n2x = n2x + 1 end
    end
  end
  check(n2 == 0 and n2x == 1, string.format("车身用切过支腿的 Body_2x（原来那块 %d 个、切过的 %d 个）", n2, n2x))
  local nFound = 0
  for _, L in pairs(legParts) do if L.part then nFound = nFound + 1 end end
  check(nFound == 8, "四条支腿的横梁、千斤顶八块都在车模里（" .. nFound .. "）")
  check((st.legK or -1) == 0 and legErr(0) < 0.05, string.format("支腿收着：绕铰链往上折 %d°、千斤顶提起（离该在的地方最远 %.3f 格）", def.legs.fold, legErr(0)))
  local base = e.root.CFrame * CF(0, -def.H / 2, 0)
  local wMax = 0
  for nm, L in pairs(legParts) do
    if L.part then wMax = math.max(wMax, math.abs(base:PointToObjectSpace(L.part.Position).X) + L.meta.s[1] / 2) end
  end
  check(wMax < 6.2, string.format("收起来不伸出车外太多（离车中线最远约 %.1f 格；放下时 8 格）", wMax))
end

print("③ 停稳 1 秒：先放支腿、落千斤顶，再起竖，约 9 秒到 38°")
check((st.gp or 0) < 0.5, string.format("刚出车发射架是放平的（%.1f°）", st.gp or -1))
T.runUntil(function() return st.erectOn == true end, 4, 1 / 30)
check(st.erectOn == true, "停稳以后开始起竖")
local tL = R.clock()
local toasts = {}
local oldToast = C.toast
C.toast = function(msg, kind) table.insert(toasts, tostring(msg)) if oldToast then return oldToast(msg, kind) end end
R.run(def.legs.t * 0.3)
check(st.legK > 0.1 and st.legK < def.legs.split and st.gp < 0.05, string.format("先放支腿（放下了 %.0f%%，还在放平横梁），发射架还平躺着（%.2f°）", (st.legK or 0) * 100, st.gp))
do   -- View 这一帧摆零件用的展开程度（自己开的车 = 本地的 st.legK；Drive / View 谁先跑差一帧）
  local vk = C.views and C.views[e.model] and C.views[e.model].legK or -1
  check(math.abs(vk - st.legK) < 0.03 and legErr(vk) < 0.05, string.format("支腿零件跟着展开程度摆（View %.3f / 本地 %.3f；离该在的地方最远 %.3f 格）", vk, st.legK, legErr(vk)))
end
R.run(0.2)
check(math.abs((e.model:GetAttribute("Lg") or -1) - st.legK) < 0.1, string.format("服务器车模属性 Lg 跟着（%.2f；本地 %.2f）——别人那边的支腿照它摆", e.model:GetAttribute("Lg") or -1, st.legK))
T.runUntil(function() return (st.legK or 0) >= 1 end, def.legs.t + 2, 1 / 30)
check(st.legK >= 1 and math.abs(R.clock() - tL - def.legs.t) < 0.5, string.format("支腿放好用了 %.1f 秒（照 %d 秒）", R.clock() - tL, def.legs.t))
R.run(0.1)
check(legErr(1) < 0.05, string.format("支腿放平、千斤顶落地：零件回到原模型的位置（最远差 %.3f 格）", legErr(1)))
do
  local base = e.root.CFrame * CF(0, -def.H / 2, 0)
  local lowest = 99
  for _, nm in ipairs({ "Leg_J1", "Leg_J2", "Leg_J3", "Leg_J4" }) do
    local L = legParts[nm]
    if L.part then lowest = math.min(lowest, base:PointToObjectSpace(L.part.Position).Y - L.meta.s[2] / 2) end
  end
  check(lowest < 0.15, string.format("垫板着地（垫板底离车底 %.2f 格）", lowest))
end
R.run(0.2)
check(e.model:GetAttribute("Lg") == 1, "服务器上支腿放好了（Lg = " .. tostring(e.model:GetAttribute("Lg")) .. "）")
local tE = R.clock() - 0.3
R.run(3 - 0.3)
local gpHalf = st.gp
check(gpHalf > 1 and gpHalf < 37, string.format("起竖中（%.1f°）", gpHalf))
do
  local want = math.max(0, R.clock() - tE - 0.05) * def.turret.erect.deg / def.turret.erect.up
  check(math.abs(gpHalf - want) < 2.5, string.format("液压起竖的速度对：%.1f 秒竖到 %.1f°（照 %d 秒竖到 38° 该是 %.1f°）", R.clock() - tE, gpHalf, def.turret.erect.up, want))
end

print("④ 没竖起来按开火：不发")
local function nShots() local n = 0 for _, x in ipairs(G.shots) do if x.byEnt == e.id then n = n + 1 end end return n end
local n0 = nShots()
T.mouse(true)
R.run(0.05)
T.mouse(false)
R.run(0.4)
local saidNot = false
for _, m in ipairs(toasts) do if string.find(m, "竖起来", 1, true) or string.find(m, "raised", 1, true) then saidNot = true end end
check(nShots() == n0, "没竖起来：没发出去")
check(saidNot, "提示发射架还没竖起来：" .. table.concat(toasts, " / "))

print("⑤ 竖好：方位跟着准星（射界左右 110°）")
T.runUntil(function() return (st.gp or 0) > 37.9 end, 12, 1 / 30)
check(st.gp > 37.9, string.format("竖到发射角（%.1f°，用了 %.1f 秒）", st.gp, R.clock() - tE))
local base0 = st.root * CF(0, -def.H / 2, 0)
local fwd = V3(base0.LookVector.X, 0, base0.LookVector.Z).Unit
local right = V3(-fwd.Z, 0, fwd.X)
local gy = Map.height(bx, bz)
local function lookAt(p)
  local d = (p - cam.CFrame.Position).Unit
  st.camYaw = math.atan2(-d.X, -d.Z)
  st.camPitch = math.max(-0.75, math.min(0.6, math.asin(d.Y)))
end
local function dirAt(deg) return (fwd * math.cos(math.rad(deg)) + right * math.sin(math.rad(deg))).Unit end
local yaw0 = st.yaw
lookAt(V3(bx, gy + 300, bz) + dirAt(40) * 3000)
R.run(5)
local tyNow = ((st.ty + 180) % 360) - 180
check(math.abs(tyNow - 40) < 4, string.format("发射架转向准星（方位 %.1f°，准星在 40° 上下）", tyNow))
lookAt(V3(bx, gy + 300, bz) + dirAt(150) * 3000)
R.run(9)
local ty2 = ((st.ty + 180) % 360) - 180
check(math.abs(ty2 - 110) < 2, string.format("瞄到 150°：发射架停在射界边上（%.1f°）", ty2))
check(math.abs(((st.yaw - yaw0 + math.pi) % (2 * math.pi)) - math.pi) < math.rad(1), "车体没有自己转过去（架着的车不动）")

-- 敌机：前偏右 30°、六公里、一千米高（爱国者的雷达扇区是车头左右 60°）
T.runUntil(function() local pw = C.aaRadarPower and C.aaRadarPower() return pw == "on" or pw == "none" end, 12, 0.1)
local p0 = V3(bx, gy + 2800, bz) + dirAt(30) * 16800
local foe = G.newEnt({ kind = "air", team = "atk", cat = "air", hp = 900, size = V3(16, 6, 24), cf = R.CFrame.lookAt(p0, p0 - fwd), air = true })
foe.model:SetAttribute("Model", "j20")
foe.def = AD.D.j20 or AD.D.su27   -- 真飞机都有机型（指令 / 经弹跟踪的弹按它认「要火控一直跟着」）
local fly = { p = p0, v = -fwd * 60 }
R.Heartbeat:Connect(function(dt)
  if foe.alive then
    fly.p = fly.p + fly.v * dt
    G.moveEnt(foe, R.CFrame.lookAt(fly.p, fly.p + fly.v))
  end
end)
lookAt(fly.p)
R.run(6)
T.tap(Enum.KeyCode.Q)
R.run(0.5)
check(C.aaFcsState and C.aaFcsState().lockId ~= nil, "雷达锁上了敌机")
R.run(4)   -- 发射架转过去
print("⑥ 发射：从箱口出去、朝发射架方向冲出去")
C.vfx.logOn = true
C.vfx.log = {}
lookAt(fly.p)
if not (C.aaFcsState().lockId) then T.tap(Enum.KeyCode.Q) R.run(0.5) end
local hp0 = foe.hp
local tyF, gpF = e.ty, e.gp
T.mouse(true)
R.run(0.05)
T.mouse(false)
local s = nil
for i = 1, 30 do
  for _, x in ipairs(G.shots) do if x.kind == "missile" and x.byEnt == e.id then s = x end end
  if s then break end
  R.run(0.02)
end
check(s ~= nil, "打出去了一发：" .. table.concat(toasts, " / "))
if not s then
  print(string.format("   调试：gp %.1f  ty %.1f  服务器 gp %.1f  锁定 %s", st.gp, st.ty, e.gp or -1, tostring(C.aaFcsState().lockId)))
  T.summary() return
end
do
  local base = e.root.CFrame * CF(0, -def.H / 2, 0)
  local fr = VD.gunCF(def, base, e.ty, e.gp)
  local want = (fr * CF(def.sam.tubes[1])).Position
  check((s.pos - want).Magnitude < 25, string.format("从第一个发射箱口出去（离箱口 %.1f 格）", (s.pos - want).Magnitude))
  local v = s.vel
  local el = math.deg(math.atan2(v.Y, math.sqrt(v.X * v.X + v.Z * v.Z)))
  check(el > 30 and el < 60, string.format("出箱方向仰角 %.0f°（发射架 38°）", el))
  local hz = V3(v.X, 0, v.Z).Unit
  local bf = V3(base.LookVector.X, 0, base.LookVector.Z).Unit
  local az = math.deg(math.atan2(hz:Dot(V3(-bf.Z, 0, bf.X)), hz:Dot(bf)))
  check(math.abs(az - (((e.ty + 180) % 360) - 180)) < 6, string.format("出箱方位 %.0f° = 发射架方位 %.0f°", az, ((e.ty + 180) % 360) - 180))
end
R.run(0.5)
local cnt = {}
for _, x in ipairs(C.vfx.log or {}) do cnt[x.name] = (cnt[x.name] or 0) + 1 end
check((cnt.samCover or 0) >= 1, "发射箱前盖崩碎的碎片（" .. tostring(cnt.samCover) .. "）")
check((cnt.samCloud or 0) >= 1, "罩住发射车的大团白烟（" .. tostring(cnt.samCloud) .. "）")
check((cnt.samBlast or 0) >= 2, "箱口 + 箱尾两处燃气（" .. tostring(cnt.samBlast) .. "）")
check(C.fxMslFL and C.fxMslFL.samK and C.fxMslFL.samK > 2.0, string.format("按 900 公斤的弹画（%.2f 倍）", C.fxMslFL and C.fxMslFL.samK or -1))
C.vfx.logOn = false
check(s.cmdSam == true, "经弹跟踪：要发射车的雷达一直跟着（同指令制导一路）")

print("⑦ 打中")
local tHit = R.clock()
T.runUntil(function() lookAt(fly.p) return not foe.alive or foe.hp < hp0 end, 40, 1 / 30)
check(not foe.alive or foe.hp < hp0, string.format("打中了（%.1f 秒，血 %d → %s）", R.clock() - tHit, hp0, foe.alive and tostring(math.floor(foe.hp)) or "打掉"))
local st0 = e.wst and e.wst.spac2
check(st0 and st0.mag == 3, "还剩 3 枚（" .. tostring(st0 and st0.mag) .. "）")

print("⑧ 踩油门：先转回正前、放平，收好以前车不动")
local pos0 = e.root.Position
T.key(Enum.KeyCode.W, true)
R.run(1.0)
check(st.erectOn == false, "踩油门：开始收发射架")
check((e.root.Position - pos0).Magnitude < 0.5, string.format("收好以前车不动（挪了 %.2f 格）", (e.root.Position - pos0).Magnitude))
local sawYawFirst = math.abs(((st.ty + 180) % 360) - 180) > 0.5 and st.gp > 37.5
T.runUntil(function() return math.abs(((st.ty + 180) % 360) - 180) < 0.6 end, 12, 1 / 30)
check(sawYawFirst or st.gp > 37, string.format("先转回正前（转回来时还竖着：%.1f°）", st.gp))
local tD = R.clock()
T.runUntil(function() return (st.gp or 99) < 0.3 end, 12, 1 / 30)
check(st.gp < 0.3, string.format("再放平（%.1f 秒，照 %d 秒）", R.clock() - tD, def.turret.erect.down))
check((st.legK or 0) > 0.95, string.format("发射架放平以前支腿一直放着（%.2f）", st.legK or -1))
check((e.root.Position - pos0).Magnitude < 1.5, "放平以前没开走")
local tS = R.clock()
T.runUntil(function() return (st.legK or 1) <= 0 end, def.legs.t + 2, 1 / 30)
check(st.legK <= 0 and math.abs(R.clock() - tS - def.legs.t) < 0.6, string.format("再收支腿（%.1f 秒，照 %d 秒）", R.clock() - tS, def.legs.t))
check((e.root.Position - pos0).Magnitude < 1.5, string.format("支腿收好以前没开走（挪了 %.2f 格）", (e.root.Position - pos0).Magnitude))
R.run(0.1)
check(legErr(0) < 0.05, string.format("支腿收回去了（离收起的位置最远 %.3f 格）", legErr(0)))
R.run(3)
check((e.root.Position - pos0).Magnitude > 4, string.format("收好以后开走了（%.1f 格）", (e.root.Position - pos0).Magnitude))
check(e.model:GetAttribute("Lg") == 0, "服务器上支腿收好了（Lg = " .. tostring(e.model:GetAttribute("Lg")) .. "）")
T.key(Enum.KeyCode.W, false)

check(#R.errors == 0, "没有报错：" .. table.concat(R.errors, " | "):sub(1, 600))
T.summary()

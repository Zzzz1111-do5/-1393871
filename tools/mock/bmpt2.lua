-- BMPT 第二轮（模拟器）：python3 tools/mock/run.py tools/mock/bmpt2.lua
--   用户 11-29 的七条差距里这几条：
--   ① 机库配弹：「攻击-T」单独一栏，能配成 2 发串联 + 2 发温压（按 − / + 配），发给服务器的就是这个数；没研究 9M120-1F 那一行锁着、点 + 不动
--   ② 出车照配的配：试驾的 BMPT 带 2 串联 + 2 温压；选着串联连打四发 → 串联、串联、温压、温压（打光了换还有的那种）
--   ③ 研究分开：9M120-1F 是自己的一项改装（12-04 照战雷：每种弹一项），跟弹带那几项不搭界——没研究温压就只带串联
--   ④ 温压爆炸：9M120-1F 打在地上，服务器发的爆炸是「tb」那一类，客户端画温压那一套（G.fxTb）没报错
--   ⑤ 双联防空炮：猎豹、铠甲两门炮的炮口一左一右（照模型量的），试驾猎豹连打几发——出膛点左右轮流、开火特效带门号
--   ⑥ 爆反被旁边的大榴弹炸掉：T-90M 侧面的爆反块旁边炸一发 152 毫米榴弹，附近几块跟着炸；机关炮榴弹不够
--   ⑦ 无人模块：战雷炮塔装甲 0 / 0 / 0（PROF.tur 全 0）；30 毫米弹在模块里、跟乘员舱隔开
--   ⑧ 车长、驾驶员各自的夜视：BMPT 车长热像、驾驶员微光——第三人称按 N 只有微光，望远镜里按两下 N 是热像，收起望远镜热像换成微光
--   ⑨ 两具 AG-30M 跟着瞄准转：选着它、准星在左前方——左边那具往左转（画面上的炮管也转），开火后服务器记下方位，榴弹从车体顶前角的罩口出去
--   没有报错
local T = dofile(MOCK_DIR .. "/common.lua")
pcall(function() io.stdout:setvbuf("line") end)
local R, V3, CF = T.R, T.V3, T.CF
local check = T.check
local function copy(t) local o = {} for k, v in pairs(t or {}) do o[k] = v end return o end

T.wtMode = true
local G = T.boot()
G.fortsHold = true
G.navyNoAI = true
G.aiVehOff = true
G.Config.Bots.minPerTeam = 0
T.runUntil(function() return G.worldReady end, 900)
if G.botsClear then G.botsClear() end   -- 电脑步兵（Bots.lua）12-01 删了
local me = T.join("P1", 8435, true)
T.runUntil(function() return G.round ~= nil end, 30)
local P = G.P[me]
T.leaveMenu()
T.runUntil(function() return G.round.phase == "battle" end, 200, 1 / 10)
R.run(1)
local RS = R.services.ReplicatedStorage
local VD = R.require(RS:FindFirstChild("VehDefs"))
local TM = R.require(RS:FindFirstChild("TankMods"))
local W = R.require(RS:FindFirstChild("WtDamage"))
local e0 = #R.errors
local C = R.Gs.client or T.C
local pg = me.PlayerGui

local function rowOf(k)
  for _, x in ipairs(pg:GetDescendants()) do
    if x.Name == "Ammo_" .. k and x:IsA("Frame") then return x end
  end
end
local function cntOf(k)
  local r = rowOf(k)
  local c = r and r:FindFirstChild("Count")
  return c and tonumber(c.Text)
end

print("① 机库配弹：「攻击-T」单独一栏")
R.as("client", function() C.openAmmo("ru_bmpt", { shells = { m120f = true } }) end)
R.run(0.3)
local rT, rF = rowOf("m120"), rowOf("m120f")
check(rT ~= nil and rF ~= nil, "有 9M120-1 串联、9M120-1F 温压两行")
check(rowOf("b30def") ~= nil, "2A42 的弹带那一栏也在")
local sumA = nil
for _, x in ipairs(pg:GetDescendants()) do if x.Name == "Sum_ataka" then sumA = x end end
check(sumA ~= nil and sumA.Text:find("/ 4", 1, true) ~= nil, "「攻击-T」那栏总数按 4 发算（" .. tostring(sumA and sumA.Text) .. "）")
print(string.format("   默认：串联 %s、温压 %s", tostring(cntOf("m120")), tostring(cntOf("m120f"))))
-- 配成 2 + 2
for _ = 1, 6 do
  if (cntOf("m120") or 0) > 2 then T.press(rT:FindFirstChild("Minus")) R.run(0.05) end
end
for _ = 1, 6 do
  if (cntOf("m120f") or 0) < 2 then T.press(rF:FindFirstChild("Plus")) R.run(0.05) end
end
for _ = 1, 4 do
  if (cntOf("m120") or 0) < 2 then T.press(rT:FindFirstChild("Plus")) R.run(0.05) end
end
R.run(0.3)
local want = P.wtAmmo and P.wtAmmo.ru_bmpt
print(string.format("   配成：串联 %s、温压 %s；服务器记的：串联 %s、温压 %s", tostring(cntOf("m120")), tostring(cntOf("m120f")),
  tostring(want and want.m120), tostring(want and want.m120f)))
check(cntOf("m120") == 2 and cntOf("m120f") == 2, "窗口里配成 2 串联 + 2 温压")
check(want and want.m120 == 2 and want.m120f == 2, "服务器记下了 2 + 2")
check(want and (want.b30def or 0) + (want.b30hei or 0) > 0, "弹带那栏的数也一起发了")
R.as("client", function() if C.closeAmmo then C.closeAmmo() end end)
R.run(0.2)
-- 没研究温压：那一行锁着，点 + 不动
local saved = want and copy(want)
R.as("client", function() C.openAmmo("ru_bmpt", { shells = {} }) end)
R.run(0.3)
local rF2 = rowOf("m120f")
local before = cntOf("m120f")
if rF2 then T.press(rF2:FindFirstChild("Plus")) R.run(0.1) end
local lockT = false
for _, x in ipairs(rF2 and rF2:GetDescendants() or {}) do
  if x:IsA("TextLabel") and x.Text == C.T("wta2.locked") then lockT = true end
end
check(rF2 ~= nil and lockT and cntOf("m120f") == before, "没研究 9M120-1F：那一行锁着、点 + 不动")
R.as("client", function() if C.closeAmmo then C.closeAmmo() end end)
R.run(0.2)
P.wtAmmo.ru_bmpt = saved

print("② 出车照配的配")
local shots, booms = {}, {}
local launch0, fx0 = G.launch, G.fx
G.launch = function(s) table.insert(shots, s) return launch0(s) end
G.fx = function(m)
  if type(m) == "table" and (m.k == "boom" or m.k == "vfire") then table.insert(booms, m) end
  return fx0(m)
end
T.act("testDrive", "ru_bmpt")
T.runUntil(function() return P.alive and P.vehicle ~= nil end, 20)
R.run(1.5)
T.runUntil(function() C = R.Gs.client or T.C return C.drive ~= nil end, 8)
local e = P.vehicle
local st = C.drive
local d0 = VD.get("bmpt")
check(e and e.def.id == "bmpt" and st ~= nil, "试驾坐进了 BMPT")
local L = e and e.amL and e.amL.ataka
print(string.format("   车上：串联 %s、温压 %s", tostring(L and L.m120), tostring(L and L.m120f)))
check(L and L.m120 == 2 and L.m120f == 2, "车上带 2 串联 + 2 温压")
R.as("client", function() C.driveWeapon(2) end)
R.run(0.3)
R.as("client", function() C.driveAmmo("m120") end)
R.run(0.8)
shots = {}
for _ = 1, 4 do
  R.as("client", function() C.driveTryFire() end)
  R.run(0.75)
end
local kinds = {}
for _, s in ipairs(shots) do if s.kind == "missile" then kinds[#kinds + 1] = s.w and s.w.ammo or "?" end end
print("   选着串联连打四发：" .. table.concat(kinds, " "))
check(#kinds == 4 and kinds[1] == "m120" and kinds[2] == "m120" and kinds[3] == "m120f" and kinds[4] == "m120f", "串联、串联、温压、温压")

print("③ 研究分开")
check(e.wtFx and e.wtFx.shells and e.wtFx.shells.m120f == true, "试驾：9M120-1F 那项研究也装上了")
local fx1 = e.wtFx
e.wtFx = copy(fx1)
e.wtFx.shells = { b30apt = true, b30apds = true }   -- 弹带研究了两条、9M120-1F 没研究
P.wtAmmo.ru_bmpt = nil
G.wtAmmoInit(e, P)
local L2 = e.amL.ataka
print(string.format("   没研究温压（弹种研究照样有）：串联 %s、温压 %s", tostring(L2 and L2.m120), tostring(L2 and L2.m120f)))
check(L2 and L2.m120 == 4 and (L2.m120f or 0) == 0, "没研究 9M120-1F：只带串联")
local Lb = e.amL.ac30x2
local nb = 0
for _, v in pairs(Lb or {}) do if v > 0 then nb = nb + 1 end end
check(nb >= 3, "弹带那边照各自的改装（研究了 AP-T、APDS 两条）：能配三种以上（" .. nb .. "）")
e.wtFx = fx1
P.wtAmmo.ru_bmpt = saved
G.wtAmmoInit(e, P)

print("⑧ 车长、驾驶员各自的夜视")
print(string.format("   炮长 %s、车长 %s、驾驶员 %s", tostring(C.driveNv()), tostring(C.driveNv("cmd")), tostring(C.driveNv("drv"))))
check(C.driveNv("cmd") == "th2" and C.driveNv("drv") == "ii", "BMPT：车长热像、驾驶员微光")
R.as("client", function() C.nvgToggle() end)
R.run(0.2)
check(C.nvgOn() == true and not C.vehThermal(), "第三人称按 N：驾驶员的微光夜视")
R.as("client", function() C.nvgToggle() end)
R.run(0.2)
check(not C.nvgOn() and not C.vehThermal(), "驾驶员只有微光：再按就关（没有热像）")
R.as("client", function() C.driveBinoc(true) end)
R.run(0.3)
R.as("client", function() C.nvgToggle() end)
R.run(0.1)
R.as("client", function() C.nvgToggle() end)
R.run(0.2)
check(C.vehThermal() == true, "望远镜里按两下 N：车长的热像")
R.as("client", function() C.driveBinoc(false) end)
R.run(0.3)
check(not C.vehThermal() and C.nvgOn() == true, "收起望远镜：热像换成驾驶员的微光")
R.as("client", function() C.nvgToggle() end)
R.run(0.2)

print("⑨ 两具 AG-30M 跟着瞄准转")
R.as("client", function() C.driveWeapon(3) end)
R.run(0.3)
local baseA = e.root.CFrame * CF(0, -d0.H / 2, 0)
C.aglAimTest = (baseA * CF(-40, 0, -120)).Position   -- 车头左前方
R.run(1.2)
local vv = nil
for k2, v2 in pairs(C.views or {}) do if k2 == e.model or v2.id == e.id then vv = v2 end end
local yL = vv and vv.aglY and vv.aglY[1]
print(string.format("   左边那具转到 %.1f°（本地解的 %s）", yL or -999, tostring(C.aglLocal and C.aglLocal[1] and string.format("%.1f", C.aglLocal[1][1]))))
check(C.aglLocal ~= nil and C.aglLocal[1][1] < -10, "选着榴弹发射器：本地按准星解出左边那具往左转")
if vv and vv.M and vv.M.agl then
  check(yL ~= nil and yL < -10, "画面上左边那具的炮管也转过去了")
else
  print("   （模拟器里没有原模型的零件：画面上转没转在 Studio 里看）")
end
booms = {}
for _ = 1, 12 do
  R.as("client", function() C.driveTryFire() end)
  R.run(1 / 30)
end
R.run(0.3)
local aa = e.model:GetAttribute("Agl1")
print("   服务器写的左边那具：" .. tostring(aa))
local ay = aa and tonumber(string.match(aa, "^([%-%d%.]+)"))
check(ay ~= nil and ay < -10, "服务器记下左边那具的方位（别人看得见它转）")
local mzOK = false
for _, m in ipairs(booms) do
  if m.k == "vfire" and m.g == "agl1" then
    local lp = baseA:PointToObjectSpace(m.p)
    mzOK = lp.Z < -4 and lp.Z > -6.5 and lp.X < -3 and lp.Y > 3.6
  end
end
check(mzOK, "榴弹从车体顶前角的罩口出去（不是挡泥板前端）")
C.aglAimTest = nil
R.as("client", function() C.driveWeapon(2) end)
R.run(0.3)

print("④ 温压爆炸")
local nTb = 0
local tb0 = C.fxTb
C.fxTb = function(...) nTb = nTb + 1 return tb0(...) end
R.as("client", function() C.driveAmmo("m120f") end)
R.run(0.8)
st.camPitch = math.rad(-4)
R.run(2)
booms = {}
R.as("client", function() C.driveTryFire() end)
local got = nil
T.runUntil(function()
  for _, m in ipairs(booms) do if m.k == "boom" and m.c == "tb" then got = m end end
  return got ~= nil
end, 12)
R.run(1.5)
print(string.format("   服务器的爆炸：%s；客户端画了温压 %d 次", got and ("tb，s " .. string.format("%.2f", got.s or 0)) or "没有", nTb))
check(got ~= nil, "9M120-1F 的爆炸是「tb」（温压）")
check(nTb >= 1, "客户端画了温压那一套（燃料雾 + 云爆火球）")
st.camPitch = 0
T.remoteAs(me, "Drive", { op = "exit", hangar = true })
R.run(2)

print("⑤ 双联防空炮左右各自出")
for _, vid in ipairs({ "gepard1a1", "pantsir", "pgz07" }) do
  local dv = VD.get(vid)
  local b0 = CF(0, 0, 0)
  local m1 = VD.muzzle(dv, b0, 0, 0, nil, nil, nil, 1)
  local m2 = VD.muzzle(dv, b0, 0, 0, nil, nil, nil, 2)
  local dx = (m2.Position - m1.Position).X
  print(string.format("   %s：两门炮口相差 %.2f 格", vid, dx))
  check(dv.gun.barrels and dx > 3, vid .. "：炮口一左一右")
end
T.act("testDrive", "de_gepard")
T.runUntil(function() return P.alive and P.vehicle ~= nil and P.vehicle.def.id == "gepard1a1" end, 20)
R.run(1.5)
T.runUntil(function() C = R.Gs.client or T.C return C.drive ~= nil end, 8)
local ge = P.vehicle
booms = {}
for _ = 1, 15 do
  R.as("client", function() C.driveTryFire() end)
  R.run(1 / 30)
end
R.run(0.3)
local gs, xs = {}, {}
for _, m in ipairs(booms) do
  if m.k == "vfire" and m.id == (ge and ge.id) then
    gs[#gs + 1] = tostring(m.g)
    local base = ge.root.CFrame * CF(0, -ge.def.H / 2, 0)
    xs[#xs + 1] = base:PointToObjectSpace(m.p).X
  end
end
local alt = 0
for i = 2, #gs do if gs[i] ~= gs[i - 1] then alt = alt + 1 end end
print(string.format("   猎豹打了 %d 发：门号 %s", #gs, table.concat(gs, " ", 1, math.min(#gs, 10))))
check(#gs >= 4 and alt >= #gs - 2, "一发左一发右（换了 " .. alt .. " 次）")
local lx, rx = 0, 0
for _, x in ipairs(xs) do if x < 0 then lx = lx + 1 else rx = rx + 1 end end
check(lx >= 2 and rx >= 2, string.format("出膛点在炮塔两边（左 %d、右 %d）", lx, rx))
T.remoteAs(me, "Drive", { op = "exit", hangar = true })
R.run(2)

print("⑥ 爆反被旁边的大榴弹炸掉")
local Map = G.Map
local tp = Map.POINTS and Map.POINTS[1] or { x = 0, z = 0 }
local dT = VD.get("t90m")
local ve = G.newVehicle("atk", "t90m", G.vehBaseAt(dT, tp.x + 90, tp.z + 90, V3(0, 0, -1)))
R.run(0.1)
local E = ve and ve.era
check(E ~= nil and E.left > 0, "T-90M 带爆反（" .. tostring(E and E.left) .. " 块）")
if E then
  local base = ve.root.CFrame * CF(0, -dT.H / 2, 0)
  -- 找车体侧面的一块（法线朝左右）
  local bi, bcf = nil, nil
  for i, b in ipairs(E.L.b) do
    local _, bn = TM.block(b)
    if not E.dead[i] and b[1] ~= "t" and math.abs(bn.X) > 0.8 then
      bi = i
      bcf = TM.blockCF(E.L, b, base, ve.ty or 0, TM.own(E.L, b) and 1 or E.kind.th)
      break
    end
  end
  check(bi ~= nil, "找到侧面的一块")
  if bi then
    local out = bcf.Position + bcf.LookVector * 0 + (bcf.Position - ve.root.CFrame.Position).Unit * 2.5
    local left0 = E.left
    G.explode(out, { kind = "shell", dmg = 60, splash = 5 }, nil, 0.4)   -- 机关炮的小榴弹
    R.run(0.1)
    local small = left0 - E.left
    G.explode(out, { kind = "shell", dmg = 520, splash = 16 }, nil, 1.3)   -- 152 毫米榴弹
    R.run(0.1)
    local big = left0 - small - E.left
    print(string.format("   机关炮榴弹炸掉 %d 块、152 毫米榴弹炸掉 %d 块（还剩 %d）", small, big, E.left))
    check(small == 0, "机关炮的小榴弹不够")
    check(big >= 1 and big <= 3, "大榴弹炸掉旁边一到三块")
    check(E.dead[bi] == true, "挨着的那块炸了")
  end
  G.removeEnt(ve)
  R.run(0.1)
end

print("⑦ 无人模块")
local pr = W.PROF.bmpt
local z = pr and pr.tur
check(z and z.f[1] == 0 and z.s[1] == 0 and z.r[1] == 0 and z.t[1] == 0, "炮塔（无人模块）装甲 0 / 0 / 0（同战雷）")
local lay = W.layout(VD.get("bmpt"))
local am = nil
for _, x in ipairs(lay.list) do if x.k == "ammo" then am = x end end
check(am and am.tur and am.blow, "30 毫米弹在模块里、跟乘员舱隔开（炸了往外泄）")

R.run(1)
check(#R.errors == e0, "没有报错：" .. table.concat(R.errors, " | ", e0 + 1):sub(1, 900))
T.summary()

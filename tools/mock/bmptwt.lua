-- BMPT 照战雷补全 + 栅栏能打掉（模拟器）：python3 tools/mock/run.py tools/mock/bmptwt.lua
--   用户 11-29「bmpt好像是交替开火的 两个机炮」「你根据战雷资料把bmpt功能都实现哈」「很多坦克带的栏栅可以被打掉的」：
--   ① 两门 2A42 左右交替：连着几发的出膛点在炮塔系里左右换（相差 0.9 格上下），服务器的开火特效带上哪一门
--   ② 弹带一发一发轮：默认弹带 AP-T、榴弹交替；换 HEI 弹带以后三发榴弹一发穿甲；850 发
--   ③ 「攻击-T」：4 发、两发之间 0.6 秒；能选 9M120-1F（温压）；炮抬到 30°（超过发射俯仰 +25°）不发
--   ④ 两具 AG-30M：瞄准车头左前方的点，左边那具打；瞄准正后方，两具都打不到；左边榴弹手阵亡以后左边那具不响
--   ⑤ 发动机烟幕：按了以后排气口一团团冒烟（挡视线的烟团进了 G.smokes），45 秒内再按不响
--   ⑥ 双重控制：炮长阵亡，车长在——还能开炮
--   ⑦ 栅栏（M1A2 带栅栏改装）：车尾那段挨一发破甲弹就掉、穿深剩三成五；机枪扫侧面那段几十发掉；炮塔尾那段被旁边的榴弹掀掉；
--      掉了的那段火箭弹不再哑火
--   没有报错
local T = dofile(MOCK_DIR .. "/common.lua")
pcall(function() io.stdout:setvbuf("line") end)
local R, V3, CF = T.R, T.V3, T.CF
local check = T.check

T.wtMode = true
local G = T.boot()
G.fortsHold = true
G.navyNoAI = true
G.aiVehOff = true
G.Config.Bots.minPerTeam = 0
T.runUntil(function() return G.worldReady end, 900)
if G.botsClear then G.botsClear() end   -- 电脑步兵（Bots.lua）12-01 删了
local me = T.join("P1", 8433, true)
T.runUntil(function() return G.round ~= nil end, 30)
local P = G.P[me]
T.leaveMenu()
T.runUntil(function() return G.round.phase == "battle" end, 200, 1 / 10)
R.run(1)
local RS = R.services.ReplicatedStorage
local VD = R.require(RS:FindFirstChild("VehDefs"))
local BAL = R.require(RS:FindFirstChild("Ballistics"))
local TM = R.require(RS:FindFirstChild("TankMods"))
local e0 = #R.errors
local d = VD.get("bmpt")

local shots, fxs = {}, {}
local launch0, fx0 = G.launch, G.fx
G.launch = function(s) table.insert(shots, s) return launch0(s) end
G.fx = function(m) if type(m) == "table" and (m.k == "vfire" or m.k == "essPuff") then table.insert(fxs, m) end return fx0(m) end

T.act("testDrive", "ru_bmpt")
T.runUntil(function() return P.alive and P.vehicle ~= nil end, 20)
R.run(1.5)
local C = R.Gs.client or T.C
T.runUntil(function() C = R.Gs.client or T.C return C.drive ~= nil end, 8)
local e = P.vehicle
local st = C.drive
check(e and e.def.id == "bmpt" and st ~= nil, "试驾坐进了 BMPT")
local function fireFor(sec, wi)
  if wi then R.as("client", function() C.driveWeapon(wi) end) R.run(0.3) end
  local n = math.floor(sec * 30)
  for _ = 1, n do
    R.as("client", function() C.driveTryFire() end)
    R.run(1 / 30)
  end
  R.run(0.3)
end
local function baseOf(x) return x.root.CFrame * CF(0, -x.def.H / 2, 0) end

print("① 两门 2A42 左右交替")
shots, fxs = {}, {}
fireFor(0.6, 1)
local xs, gs = {}, {}
for _, s in ipairs(shots) do
  if s.kind == "shell" and s.w and (s.w.base == VD.W.ac30x2 or s.w == VD.W.ac30x2) then
    local lp = VD.turretCF(d, baseOf(e), e.ty):PointToObjectSpace(s.pos)
    xs[#xs + 1] = lp.X
  end
end
for _, m in ipairs(fxs) do if m.k == "vfire" and m.g then gs[#gs + 1] = m.g end end
local alt = 0
for i = 2, #xs do if (xs[i] > 0) ~= (xs[i - 1] > 0) and math.abs(xs[i] - xs[i - 1]) > 0.6 then alt = alt + 1 end end
print(string.format("   %d 发，出膛点左右换了 %d 次；开火特效带门号 %d 次", #xs, alt, #gs))
check(#xs >= 6 and alt >= #xs - 2, "一发左一发右")
check(#gs >= #xs - 1, "开火特效带上是哪一门（客户端那一门后坐）")

print("② 弹带一发一发轮")
local function seq()
  local out = {}
  for _, s in ipairs(shots) do if s.kind == "shell" and s.w and s.w.ammo then out[#out + 1] = s.w.ammo end end
  return out
end
local sq = seq()
print("   默认弹带：" .. table.concat(sq, " ", 1, math.min(#sq, 8)))
local nAP, nHE = 0, 0
for _, k in ipairs(sq) do if k == "ubr6" then nAP = nAP + 1 elseif k == "uof8" then nHE = nHE + 1 end end
check(nAP >= 2 and nHE >= 2 and math.abs(nAP - nHE) <= 1, "AP-T、榴弹交替")
R.as("client", function() C.driveAmmo("b30hei") end)
R.run(6.5)   -- 换弹带要 6 秒
shots = {}
fireFor(0.6, nil)
sq = seq()
print("   HEI 弹带：" .. table.concat(sq, " ", 1, math.min(#sq, 8)))
local h, a = 0, 0
for _, k in ipairs(sq) do if k == "uof8" then h = h + 1 elseif k == "ubr6" then a = a + 1 end end
check(#sq >= 4 and h >= a * 2 and a >= 1, "三发榴弹一发穿甲")
check(VD.W.ac30x2.mag + VD.W.ac30x2.reserve == 850, "一共 850 发")

print("③ 「攻击-T」")
check(VD.W.ataka.mag == 4 and VD.W.ataka.rate <= 0.6, "4 发、0.6 秒一发")
shots = {}
R.as("client", function() C.driveWeapon(2) end)
R.run(0.3)
R.as("client", function() C.driveAmmo("m120f") end)
R.run(0.8)
fireFor(0.2, nil)
local nm, kinds = 0, {}
for _, s in ipairs(shots) do if s.kind == "missile" then nm = nm + 1 kinds[#kinds + 1] = s.w and s.w.ammo or "?" end end
print("   打出 " .. nm .. " 枚：" .. table.concat(kinds, " "))
check(nm >= 1 and kinds[1] == "m120f", "9M120-1F 温压弹")
-- 炮抬到 30°：不发
shots = {}
st.camPitch = math.rad(40)
R.run(3)
print(string.format("   炮抬到 %.0f°", st.gp or 0))
fireFor(0.4, nil)
local nm2 = 0
for _, s in ipairs(shots) do if s.kind == "missile" then nm2 = nm2 + 1 end end
check((st.gp or 0) > 26 and nm2 == 0, "超过 +25° 不发（" .. nm2 .. "）")
st.camPitch = 0
R.run(3)

print("④ 两具 AG-30M")
local base = baseOf(e)
local okL, dL = VD.aglAim(d, base, 1, (base * CF(-60, 0, -300)).Position)
local okR = VD.aglAim(d, base, 2, (base * CF(-60, 0, -300)).Position)
check(okL and not okR, "左前方的点：左边那具打得到、右边那具打不到")
local okB1 = VD.aglAim(d, base, 1, (base * CF(0, 0, 300)).Position)
local okB2 = VD.aglAim(d, base, 2, (base * CF(0, 0, 300)).Position)
check(not okB1 and not okB2, "正后方两具都打不到")
shots = {}
C.aglAimTest = (base * CF(-60, 0, -300)).Position   -- 瞄准点（Drive 每帧按镜头重算 aimPt，测试另给）
local wiA = nil
for i, w in ipairs(d.weapons) do if w == "ag30" then wiA = i end end   -- 测试脚本跑在标准 Lua 里：没有 table.find
fireFor(0.5, wiA)
local nG, fromL = 0, 0
for _, s in ipairs(shots) do
  if s.kind == "shell" and s.w and s.w.agl then
    nG = nG + 1
    if baseOf(e):PointToObjectSpace(s.pos).X < 0 then fromL = fromL + 1 end
  end
end
print(string.format("   打出 %d 发榴弹（左边那具 %d 发）", nG, fromL))
check(nG >= 2 and fromL == nG, "都从左边那具出去")
check(nG <= 5, "一具 400 发 / 分（半秒最多三四发）")
-- 左边榴弹手阵亡
local cL = e.wt and e.wt.seat.aglL
if cL then cL.hp = 0 end
G.wtPush(e)
shots = {}
fireFor(0.5, nil)
local nG2 = 0
for _, s in ipairs(shots) do if s.kind == "shell" and s.w and s.w.agl then nG2 = nG2 + 1 end end
check(cL ~= nil and nG2 == 0, "左边榴弹手阵亡：左边那具不响（" .. nG2 .. "）")
C.aglAimTest = nil

print("⑤ 发动机烟幕")
local sm0 = #(G.smokes or {})
fxs = {}
G.vehEss(e)
R.run(3)
local puffs = 0
for _, m in ipairs(fxs) do if m.k == "essPuff" then puffs = puffs + 1 end end
print(string.format("   三秒冒了 %d 团，挡视线的烟团多了 %d", puffs, #(G.smokes or {}) - sm0))
check(puffs >= 5 and #(G.smokes or {}) - sm0 >= 5, "排气口一团团冒烟、挡视线")
R.run(8)   -- 第一次的 10 秒放完（3 + 8 秒）
fxs = {}   -- 从这里开始数：原来在等的那 8 秒前就清了，把第一次还在冒的烟算成了第二次的
G.vehEss(e)
R.run(2)
local p2 = 0
for _, m in ipairs(fxs) do if m.k == "essPuff" then p2 = p2 + 1 end end
check(p2 == 0, "45 秒内再按不响")

print("⑥ 双重控制")
local g = e.wt and e.wt.seat.gnr
if g then g.hp = 0 end
G.wtPush(e)
R.run(0.2)
check(g ~= nil and G.wtCanFire(e, "ac30x2"), "炮长阵亡、车长在：还能开炮")

T.remoteAs(me, "Drive", { op = "exit", hangar = true })
R.run(2)

print("⑦ 栅栏（M1A2 带栅栏改装）")
local Map = G.Map
local tp = Map.POINTS and Map.POINTS[1] or { x = 0, z = 0 }
local dm = VD.get("m1a2")
local ve = G.newVehicle("def", "m1a2", G.vehBaseAt(dm, tp.x + 80, tp.z + 60, V3(0, 0, -1)), nil, { slat = "slat" })
R.run(0.2)
local SL = ve and ve.slat
check(SL and #SL.secs >= 3, "栅栏分了几段（" .. tostring(SL and #SL.secs) .. "）")
local function secAt(zone)
  for i, sec in ipairs(SL.secs) do if sec.zone == zone then return i, TM.slatCF(sec, baseOf(ve), ve.ty or 0) end end
end
local iR, cfR = secAt("rear")
local src = { P = P, name = "P1", team = "atk" }
local hit = { Position = cfR.Position - cfR.ZVector * 1.6, Normal = cfR.ZVector, Instance = ve.root }
local k = G.kitSlatShell(ve, { w = { fx = "tank", ammo = "m830", dmg = 400, kind = "shell" }, vel = -cfR.ZVector * 1100, kind = "shell", src = src }, hit)
print(string.format("   车尾挨一发破甲弹：那段 %s，穿深剩 %s", SL.dead[iR] and "掉了" or "还在", tostring(k)))
check(SL.dead[iR] and k and k < 0.5, "车尾那段掉了、破甲弹穿深打折")
check(ve.model:GetAttribute("SlatX") ~= nil, "掉了的写进属性（客户端藏那一段）")
local iS, cfS = secAt("sideL")
local n = 0
while not SL.dead[iS] and n < 200 do
  n = n + 1
  G.kitSlatChip(ve, cfS.Position + cfS.ZVector * 0.3, VD.W.coax, VD.W.coax.dmg, -cfS.ZVector)
end
print("   机枪扫左后那段：" .. n .. " 发打掉")
check(SL.dead[iS] and n >= 20 and n <= 80, "机枪几十发打掉")
local iT, cfT = secAt("tur")
G.kitSlatBlast(cfT.Position + cfT.ZVector * 3, 10, 300)
check(iT and SL.dead[iT], "炮塔尾那段被旁边的榴弹掀掉")
-- 掉了的那段：火箭弹不再哑火
local dud = 0
for _ = 1, 30 do
  local s = { vel = -cfR.ZVector * 300, kind = "rocket", w = { kind = "rocket" } }
  if G.kitRocket(s, hit) then dud = dud + 1 end
end
check(dud == 0, "掉了的那段火箭弹不再哑火（" .. dud .. "）")

R.run(1)
check(#R.errors == e0, "没有报错：" .. table.concat(R.errors, " | ", e0 + 1):sub(1, 900))
T.summary()

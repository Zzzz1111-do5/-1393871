-- 超压（战雷的 overpressure，国内玩家叫「负压」）和炮塔座圈单独一区（模拟器）：python3 tools/mock/run.py tools/mock/overpressure.lua
--   用户 12-01「坦克盖子和车体中间的缝隙要设置单独的穿深度 去查资料 然后加一个战雷那种的负压系统」：
--   ① 数据：超压 100 / 30 千帕、穿甲爆破弹 170 克（战雷）；高爆穿深表照战雷资料卡（1 公斤 13.9、5.24 公斤 42.4、Mk 82 117.59 公斤 82）；
--      坦克炮杀爆弹的穿深 = 按装药查表；100 / 30 千帕的半径按萨道夫斯基公式（1 公斤 3.4 / 6.6 米）；座圈表（M1 一族 72、没写的按公式）
--   ② 125 毫米杀爆弹（3OF26，5.24 公斤）砸在 BMP-2 车顶：高爆效应炸开 6 毫米顶甲、破片进了战斗室 → 超压，车组全倒（击毁原因 ovp）
--   ③ 同一发打 T-90M 正面：炸不开，车里一个人都没伤
--   ④ 打在动力舱顶上（T-72B3，35 毫米顶甲炸得开）：爆炸只进了动力舱（没有人）——乘员不挨超压
--   ⑤ 敞篷车：85 毫米杀爆弹打在 M163 车体侧面（炸不开），敞篷炮塔里的炮手照样挨，车体里的驾驶员没事
--   ⑥ 炸弹（Mk 82）：落在 T-72B3 旁边 3 米——主战坦克侧面炸不开，乘员没事；落在 BMP-2 旁边 3 米——炸开、超压；砸在 T-72B3 炮塔顶上——车组全灭
--   ⑦ 碎甲弹不算超压；穿甲爆破弹装药 100 克不算、200 克算
--   ⑧ 炮塔座圈：M1A2 打在座圈那一条按座圈的 72 毫米（100 毫米的穿甲弹打得穿），同一发打炮塔正面打不穿；30 毫米脱壳穿甲弹近距离也打得穿座圈
--   ⑨ 客户端：命中提示写「超压」、击毁写「已击毁——超压」、X 光两个红球（里小外大、按 100 / 30 千帕）、击杀信息「超压击毁」；
--      资料卡装甲查看器指着 M1A2 的座圈写「炮塔座圈 72 毫米」
local T = dofile(MOCK_DIR .. "/common.lua")
pcall(function() io.stdout:setvbuf("line") end)
local R, V3, CF = T.R, T.V3, T.CF
local check = T.check

local G = T.boot()
G.fortsHold = true
G.navyNoAI = true
G.aiVehOff = true
G.Config.Bots.minPerTeam = 0
T.runUntil(function() return G.worldReady end, 900)
if G.botsClear then G.botsClear() end   -- 电脑步兵（Bots.lua）12-01 删了
local me = T.join("P1", 8312, true)
T.runUntil(function() return G.round and (G.round.phase == "prep" or G.round.phase == "battle") end, 30)
R.run(1)
local RS = R.services.ReplicatedStorage
local VD = R.require(RS:FindFirstChild("VehDefs"))
local W = R.require(RS:FindFirstChild("WtDamage"))
local AD = R.require(RS:FindFirstChild("AirDefs"))
local Map = G.Map
local P = G.P[me]
local C = T.C
local M = W.M
local foe = (P.team == "atk") and "def" or "atk"
local SRC = { P = P, team = P.team, name = "P1" }
local bx, bz = Map.CAMP.x + 60, Map.CAMP.z + 60
local e0 = #R.errors

-- 截住服务器发给开炮的人的命中消息
local lastHit = nil
G.R.Drive.OnClientEvent:Connect(function(m)
  if type(m) == "table" and m.op == "wtHit" then lastHit = m end
end)

local function near(a, b, tol) return math.abs(a - b) <= (tol or 0.05) end
local function newVeh(id, dx)
  local d = VD.get(id)
  local e = G.newVehicle(foe, id, G.vehBaseAt(d, bx + (dx or 0), bz, V3(0, 0, -1)))
  R.run(0.05)
  return e, d
end
local function base(e) return e.root.CFrame * CF(0, -e.def.H / 2, 0) end
-- 一发直接打中：pL 底座系的命中点、dirL 底座系的来向（单位）
--   返回：服务器的结果、打完那一刻每个乘员的血（后面 R.run 等命中消息的时候起火可能接着烧人：只看这一发本身的）
local function shoot(e, w, pL, dirL)
  local b = base(e)
  local pos, dir = b:PointToWorldSpace(pL), b:VectorToWorldSpace(dirL)
  lastHit = nil
  local s = { w = w, vel = dir * 1500, p0 = pos - dir * 400, kind = "shell", src = SRC }
  local r = G.wtShellHit(e, s, { Position = pos, Normal = -dir, Instance = e.root })
  local snap = {}
  for _, c in ipairs(e.wt and e.wt.crew or {}) do snap[#snap + 1] = { k = c.it.k, hp = c.hp } end
  R.run(0.03)
  return r, snap
end
local function crew(snap)
  local dead, hurt, list = 0, 0, {}
  for _, c in ipairs(snap) do
    if c.hp <= 0 then dead = dead + 1 elseif c.hp < 100 then hurt = hurt + 1 end
    list[#list + 1] = string.format("%s %.0f", c.k, c.hp)
  end
  return dead, hurt, table.concat(list, "、")
end
local function done(e) if e and e.alive then G.removeEnt(e) end R.run(0.05) end

print("① 数据")
check(W.OP.kill == 100 and W.OP.hurt == 30 and W.OP.apheMin == 0.17, "超压 100 / 30 千帕、穿甲爆破弹 170 克（战雷）")
check(near(W.hePen(1), 13.9) and near(W.hePen(5.24), 42.4) and near(W.hePen(10.12), 62.1) and near(W.hePen(117.59), 82, 0.1),
  string.format("高爆穿深照战雷资料卡：1 公斤 %.1f、5.24 公斤 %.1f、10.12 公斤 %.1f、Mk 82 %.1f 毫米", W.hePen(1), W.hePen(5.24), W.hePen(10.12), W.hePen(117.59)))
local mono = true
for i = 2, #W.HEPEN do if W.HEPEN[i][1] <= W.HEPEN[i - 1][1] or W.HEPEN[i][2] < W.HEPEN[i - 1][2] then mono = false end end
check(mono, "高爆穿深表按装药从小到大、穿深不降")
local badHE = {}
for k, a in pairs(W.AMMO) do
  if a.t == "he" and a.tnt and a.tnt >= 0.5 and math.abs(a.p0 - W.hePen(a.tnt)) > 1 then badHE[#badHE + 1] = k end
end
check(#badHE == 0, "坦克炮杀爆弹的穿深 = 按装药查表" .. (#badHE > 0 and ("（不对：" .. table.concat(badHE, "、") .. "）") or ""))
local r1, r2 = W.opR(1, 100), W.opR(1, 30)
print(string.format("   1 公斤 TNT：100 千帕 %.2f 米、30 千帕 %.2f 米；5.24 公斤：%.2f / %.2f 米", r1, r2, W.opR(5.24, 100), W.opR(5.24, 30)))
check(r1 > 3.2 and r1 < 3.7 and r2 > 6.2 and r2 < 7.0 and near(W.opKpa(1, r1), 100, 0.5), "萨道夫斯基公式（地面爆炸）：100 千帕 3.4 米、30 千帕 6.6 米")
check(W.ringOf(VD.get("m1a2"))[1] == 72 and W.ringOf(VD.get("t72b3"))[1] == W.PROF.t72b3.tur.s[1] + W.PROF.t72b3.hull.t[1]
  and W.ringOf(VD.get("su100")) == nil, "座圈：M1A2 72（战雷）、T-72B3 = 炮塔侧面 + 车顶（估）、SU-100 没有座圈")
check(W.tntOf({ ammo = "of26", kind = "shell" }) == 5.24 and W.tntOf(AD.W.mk82) == 117.59 and W.tntOf({ ammo = "bm42", kind = "shell" }) == nil,
  "装药按弹查得到：3OF26 5.24、Mk 82 117.59，穿甲弹没有")

print("② 125 毫米杀爆弹砸在 BMP-2 车顶")
local OF26 = { ammo = "of26", kind = "shell" }
do
  local e, d = newVeh("bmp2")
  local lay = W.layout(d)
  local dr
  for _, it in ipairs(lay.list) do if it.k == "drv" then dr = it end end
  local c = W.center(d, 0, dr)
  local pL = V3(c.X, lay.hH, c.Z)   -- 驾驶员头顶上的车顶
  local n0 = G.wtOvpN or 0
  local _, snap = shoot(e, OF26, pL, V3(0, -1, 0))
  local dead, hurt, s = crew(snap)
  print(string.format("   结果 %s · 超压伤了 %d 人 · %s · 击毁原因 %s", tostring(lastHit and lastHit.r), (G.wtOvpN or 0) - n0, s, tostring(e.wtWhy)))
  check(lastHit and lastHit.r == "pen" and lastHit.ovp == true, "炸开了顶甲（击穿）、有超压")
  check(not e.alive and e.wtWhy == "ovp" and lastHit.kill == true and lastHit.why == "ovp", "车组全倒：击毁原因「超压」")
  local ov = lastHit and lastHit.xr and lastHit.xr.ovp
  check(ov ~= nil and near(ov.r1, math.floor(W.opR(5.24, 100) * M * 10 + 0.5) / 10, 0.11) and near(ov.r2, math.floor(W.opR(5.24, 30) * M * 10 + 0.5) / 10, 0.11),
    string.format("X 光带着两个半径（%.1f / %.1f 格，按表算的）", ov and ov.r1 or -1, ov and ov.r2 or -1))
  done(e)
end

print("③ 同一发打 T-90M 正面")
do
  local e, d = newVeh("t90m")
  local hH = d.hullH or d.H * 0.55
  local n0 = G.wtOvpN or 0
  local _, snap = shoot(e, OF26, V3(0, hH * 0.6, -d.L / 2), V3(0, 0, 1))
  local dead, hurt, s = crew(snap)
  print(string.format("   结果 %s · %s", tostring(lastHit and lastHit.r), s))
  check(lastHit and lastHit.r == "np" and not lastHit.ovp and (G.wtOvpN or 0) == n0, "炸不开（未击穿），没有超压")
  check(e.alive and dead == 0 and hurt == 0, "车里一个人都没伤")
  done(e)
end

print("④ 动力舱顶上（T-72B3）")
do
  local e, d = newVeh("t72b3")
  local hH = d.hullH or d.H * 0.55
  local lay = W.layout(d)
  local eng
  for _, it in ipairs(lay.list) do if it.k == "engine" then eng = it end end
  local c = W.center(d, 0, eng)
  local _, snap = shoot(e, OF26, V3(0, hH, c.Z), V3(0, -1, 0))
  local dead, hurt, s = crew(snap)
  local engS = e.wt.byK.engine and e.wt.byK.engine.hp or -1
  print(string.format("   结果 %s · 发动机 %.0f · %s", tostring(lastHit and lastHit.r), engS, s))
  check(lastHit and lastHit.r == "pen", "35 毫米的动力舱顶炸开了")
  check(engS < 100 and dead == 0 and hurt == 0 and not lastHit.ovp, "爆炸只进了动力舱：发动机伤了，乘员没挨超压")
  done(e)
end

print("⑤ 敞篷车：M163")
do
  local e, d = newVeh("m163")
  local lay = W.layout(d)
  local gnr
  for _, it in ipairs(lay.list) do if it.k == "gnr" then gnr = it end end
  check(gnr and W.exposed(d, gnr), "M163 的炮手在敞篷炮塔里（露着）")
  local c = W.center(d, 0, gnr)
  local hH = d.hullH or d.H * 0.55
  local O365 = { ammo = "o365", kind = "shell" }
  local _, snap = shoot(e, O365, V3(d.W / 2, hH - 1.0, c.Z), V3(-1, 0, 0))
  local hpG, hpD = 100, 100
  for _, x in ipairs(snap) do
    if x.k == "gnr" then hpG = x.hp elseif x.k == "drv" then hpD = x.hp end
  end
  print(string.format("   结果 %s · 炮手 %.0f、驾驶员 %.0f · 超压 %s", tostring(lastHit and lastHit.r), hpG, hpD, tostring(lastHit and lastHit.ovp)))
  check(lastHit and lastHit.r == "np", "85 毫米杀爆弹（高爆穿深 11）炸不开 25 毫米侧面")
  check(hpG < 100 and hpD == 100 and lastHit.ovp == true, "敞篷炮塔里的炮手挨了超压，车体里的驾驶员没事")
  done(e)
end

print("⑥ 炸弹（Mk 82）")
local function crewHurt(e)
  local n = 0
  for _, c in ipairs(e.wt.crew) do if c.hp < 100 then n = n + 1 end end
  return n
end
do
  -- 炸点：在离那个乘员最近的那一侧外面 3 米、跟他一样高
  local function sideBlast(e, d, role)
    local lay = W.layout(d)
    local it
    for _, x in ipairs(lay.list) do if x.k == role then it = x end end
    local c = W.center(d, 0, it)
    local sx = (c.X >= 0) and 1 or -1
    local pL = V3(sx * (d.W / 2 + 3 * M), c.Y, c.Z)
    lastHit = nil
    G.explode(base(e):PointToWorldSpace(pL), AD.W.mk82, SRC)
    R.run(0.05)
  end
  local e1, d1 = newVeh("t72b3")
  sideBlast(e1, d1, "drv")
  local n1 = crewHurt(e1)
  print(string.format("   T-72B3 旁边 3 米：%s 伤了 %d 人", e1.alive and "还在" or "毁了", n1))
  check(e1.alive and n1 == 0, "主战坦克的侧面炸不开、破片打不穿：乘员没事")
  done(e1)
  local e2, d2 = newVeh("bmp2", 40)
  sideBlast(e2, d2, "drv")
  local n2 = crewHurt(e2)
  print(string.format("   BMP-2 旁边 3 米：%s · 伤 %d 人 · 击毁原因 %s · 命中 %s", e2.alive and "还在" or "毁了", n2, tostring(e2.wtWhy), tostring(lastHit and lastHit.r)))
  check(n2 >= 2 and lastHit and lastHit.ovp == true and lastHit.r == "pen", "步战车 18 毫米侧面炸开了：超压伤了车组")
  done(e2)
  local e3, d3 = newVeh("t72b3", 80)
  local ts = d3.turret.size
  lastHit = nil
  G.explode(base(e3):PointToWorldSpace(V3(d3.turret.pivot.X, d3.turret.pivot.Y + ts.Y + 0.2, d3.turret.pivot.Z)), AD.W.mk82, SRC)
  R.run(0.05)
  print(string.format("   砸在 T-72B3 炮塔顶上：%s · 击毁原因 %s · 超压 %s", e3.alive and "还在" or "毁了", tostring(e3.wtWhy), tostring(lastHit and lastHit.ovp)))
  -- 炸开的破片也可能先把车底的转盘弹药打殉爆（原因写「弹药殉爆」）：两种都是这一下打掉的，超压都要有
  check(not e3.alive and (e3.wtWhy == "ovp" or e3.wtWhy == "ammo") and lastHit and lastHit.ovp == true,
    "炮塔顶炸开（82 毫米 > 40 毫米）：超压，车毁了（超压或者顺带殉爆）")
  done(e3)
end

print("⑥b 单独隔开的舱：M1A2 的炮塔尾舱（隔板 + 泄压板）、BMPT 的无人模块")
do
  local e, d = newVeh("m1a2", 120)
  local tp, ts = d.turret.pivot, d.turret.size
  -- Mk 82 砸在尾舱顶上：炸得开 45 毫米的炮塔顶，但炸开的地方是尾舱——只进尾舱（弹没了、泄压），战斗室里的人不挨超压
  local snapBefore = {}
  for _, c in ipairs(e.wt.crew) do snapBefore[#snapBefore + 1] = c.hp end
  lastHit = nil
  G.explode(base(e):PointToWorldSpace(V3(tp.X, tp.Y + ts.Y + 0.2, tp.Z + ts.Z / 2 - 1.6)), AD.W.mk82, SRC)
  local dead = 0
  for _, c in ipairs(e.wt.crew) do if c.hp <= 0 then dead = dead + 1 end end
  R.run(0.05)
  print(string.format("   M1A2 尾舱顶：%s · 命中 %s · 超压 %s · 泄压 %s · 阵亡 %d", e.alive and "还在" or "毁了", tostring(lastHit and lastHit.r),
    tostring(lastHit and lastHit.ovp), tostring(lastHit and lastHit.blow), dead))
  check(lastHit and lastHit.r == "pen" and not lastHit.ovp and dead == 0 and e.alive, "炸开的是尾舱：战斗室里的人不挨超压（战雷：M1 尾舱的弹在单独的舱里）")
  done(e)
  local e2, d2 = newVeh("bmpt", 160)
  local tp2, ts2 = d2.turret.pivot, d2.turret.size
  local _, snap = shoot(e2, { ammo = "uof8", kind = "shell" }, V3(tp2.X, tp2.Y + ts2.Y, tp2.Z), V3(0, -1, 0))
  print(string.format("   BMPT 模块顶挨 30 毫米榴弹：%s · 超压 %s", tostring(lastHit and lastHit.r), tostring(lastHit and lastHit.ovp)))
  check(lastHit and lastHit.r == "pen" and not lastHit.ovp, "模块没装甲（炸得开），但炸不开下面 40 毫米的车顶：战斗室不挨超压")
  done(e2)
end

print("⑦ 碎甲弹、穿甲爆破弹")
do
  W.AMMO.test_hesh2 = { p0 = 130, t = "he", spall = 20, n = 14, core = 0, blast = 2.0, sub = "hesh", tnt = 2.0 }
  W.AMMO.test_aphe1 = { p0 = 300, fall = 45, t = "ke", spall = 20, n = 14, core = 2.4, sub = "aphe", tnt = 0.1 }
  W.AMMO.test_aphe2 = { p0 = 300, fall = 45, t = "ke", spall = 20, n = 14, core = 2.4, sub = "aphe", tnt = 0.2 }
  local function side(am, id)
    local e, d = newVeh(id)
    local hH = d.hullH or d.H * 0.55
    local n0 = G.wtOvpN or 0
    math.randomseed(77)
    shoot(e, { ammo = am, kind = "shell" }, V3(d.W / 2, hH * 0.8, 0), V3(-1, 0, 0))
    local n = (G.wtOvpN or 0) - n0
    local r, ov = lastHit and lastHit.r, lastHit and lastHit.ovp
    done(e)
    return n, r, ov
  end
  local nH, rH, oH = side("test_hesh2", "bmp2")
  print(string.format("   碎甲弹打 BMP-2 侧面：%s，超压 %d 人", tostring(rH), nH))
  check(rH == "pen" and nH == 0 and not oH, "碎甲弹崩得开内壁，但不算超压（战雷：只有炸药的高爆效应算）")
  local n1, r1a = side("test_aphe1", "t72b3")
  local n2, r2a = side("test_aphe2", "t72b3")
  print(string.format("   穿甲爆破弹 100 克：%s 超压 %d 人；200 克：%s 超压 %d 人", tostring(r1a), n1, tostring(r2a), n2))
  check(n1 == 0 and n2 > 0, "穿甲爆破弹装药不到 170 克不算超压，够了算")
end

print("⑧ 炮塔座圈（M1A2）")
do
  local e, d = newVeh("m1a2")
  local tp, ts = d.turret.pivot, d.turret.size
  local ring = W.ringOf(d)
  local pR = V3(tp.X, W.ringY(d) + 0.15, tp.Z - ts.Z / 2)
  local zone, face, weak = W.where(d, pR, V3(0, 0, 1), 0)
  print(string.format("   座圈那一条：%s %s %.2f，%d 毫米", zone, face, weak, W.armor(d, zone, face, "ke")))
  check(zone == "tur" and face == "ring" and W.armor(d, zone, face, "ke") == ring[1] and W.armor(d, zone, face, "ce") == ring[2], "打在座圈那一条：按座圈的厚度（不是炮塔正面打折）")
  local zf, ff = W.where(d, V3(tp.X + 2.6, tp.Y + 1.4, tp.Z - ts.Z / 2), V3(0, 0, 1), 0)
  check(zf == "tur" and ff == "f", "往上一点就是炮塔正面")
  W.AMMO.test_ke100 = { p0 = 100, fall = 0, t = "ke", spall = 16, n = 14, core = 2.0 }
  local KE = { ammo = "test_ke100", kind = "shell" }
  shoot(e, KE, pR, V3(0, 0, 1))
  local rRing = lastHit and lastHit.r
  if e.alive then G.removeEnt(e) end
  R.run(0.05)
  local e2 = newVeh("m1a2")
  shoot(e2, KE, V3(tp.X + 2.6, tp.Y + 1.4, tp.Z - ts.Z / 2), V3(0, 0, 1))
  local rCheek = lastHit and lastHit.r
  print(string.format("   100 毫米穿甲弹：座圈 %s、炮塔正面 %s", tostring(rRing), tostring(rCheek)))
  check(rRing == "pen" and rCheek == "np", "座圈打得穿（72 毫米）、炮塔正面打不穿")
  done(e2)
  local p30 = W.pen({ ammo = "ubr8", kind = "shell" }, 100)
  check(p30 > ring[1], string.format("30 毫米 3UBR8 脱壳穿甲弹 100 米 %.0f 毫米 > 座圈 %d（战雷里 M1 的座圈也是机炮的弱点）", p30, ring[1]))
end

print("⑨ 客户端")
do
  -- 真打一发：BMP-2 车顶（同 ②），看开炮的人这边的命中提示、X 光
  local e, d = newVeh("bmp2")
  local lay = W.layout(d)
  local dr
  for _, it in ipairs(lay.list) do if it.k == "drv" then dr = it end end
  local c = W.center(d, 0, dr)
  shoot(e, OF26, V3(c.X, lay.hH, c.Z), V3(0, -1, 0))
  R.run(1.6)   -- 慢放：炸开 0.62 秒、损伤行 1.3 秒左右冒出来
  local pg = me.PlayerGui
  local res, det, xr, inner, outer
  for _, x in ipairs(pg:GetDescendants()) do
    if x.Name == "Result" and x:IsA("TextLabel") then res = x end
    if x.Name == "Detail" and x:IsA("TextLabel") then det = x end
    if x.Name == "WtXray" then xr = x end
    if x.Name == "OvpInner" then inner = x end
    if x.Name == "OvpOuter" then outer = x end
  end
  print(string.format("   命中提示：「%s」/「%s」", res and res.Text or "?", det and det.Text or "?"))
  check(res and res.Text == C.T("wt.killOvp"), "击毁写「已击毁——超压」")
  check(det and string.find(det.Text, C.T("wt.ovp"), 1, true) == nil, "下面一行不再重复写「超压」（12-04 用户「文字太尴尬了」：怎么死的已经在上面那行；这里只剩打在哪）")
  check(xr and xr.Visible, "X 光回放开着")
  local O = C.wtXrOvp and C.wtXrOvp()
  print(string.format("   红球：里 %s、外 %s（直径 %.1f / %.1f 格，缩放 %.2f）", tostring(inner ~= nil), tostring(outer ~= nil), O and O.d1 or -1, O and O.d2 or -1, O and O.k or -1))
  check(inner ~= nil and outer ~= nil and inner.Transparency < 1 and outer.Transparency < 1 and inner.Size.X < outer.Size.X, "X 光里两个红球（里面的小、外面的大）")
  check(O and near(O.d2 / O.d1, W.opR(5.24, 30) / W.opR(5.24, 100), 0.05), "两个球的比例 = 30 千帕和 100 千帕的半径比")
  local found = false
  for _, x in ipairs(pg:GetDescendants()) do
    if x:IsA("TextLabel") and x.Name:match("^XrDmg") and x.Visible and string.find(x.Text, "100", 1, true) and string.find(x.Text, "30", 1, true) then found = true end
  end
  check(found, "X 光的损伤行写了 100 千帕、30 千帕各多少米")
  done(e)
  -- 击杀信息
  G.R.Drive:FireClient(me, { op = "wtFeed", k = "P1", kt = P.team, kv = "t72b3", v = "AI", vt = foe, vv = "bmp2", why = "ovp" })
  R.run(0.3)
  local rows = C.wtFeedRows and C.wtFeedRows() or {}
  local txt = rows[1] and rows[1].txt or ""
  print("   击杀信息：" .. txt)
  check(string.find(txt, C.T("wtm.ovp"), 1, true) ~= nil, "击杀信息写「超压击毁」")
end

print("⑨b 资料卡装甲查看器：指着 M1A2 的座圈")
do
  local TT = R.require(RS:FindFirstChild("TechTree"))
  local it = TT.get("us_m1a2sep2") or TT.get("us_m1a2")
  local d = it and VD.get(it.play)
  if it and d and C.openInfo and C.armorHover then
    R.as("client", function() C.openInfo(it) end)
    R.run(0.5)
    local vp
    for _, x in ipairs(C.infoGui:GetDescendants()) do if x.Name == "ArmorView" then vp = x end end
    local cam = vp and vp.CurrentCamera
    check(cam ~= nil, "查看器有镜头")
    if cam then
      -- 镜头摆到车正前方、跟座圈一样高，把座圈那一条上的几个点投到查看器上（TechUI hoverArmor 反过来算），鼠标挨个放过去
      local tp, ts = d.turret.pivot, d.turret.size
      local yR = W.ringY(d)
      local ap, as = vp.AbsolutePosition, vp.AbsoluteSize
      local hit, info, tip = nil, nil, nil
      for _, dy in ipairs({ 0.15, 0.3, 0.0, 0.4, -0.1 }) do
        for _, dx in ipairs({ 0, 1.5, -1.5, 2.5, -2.5 }) do
          if not hit then
            local pt = V3(tp.X + dx, yR + dy, tp.Z - ts.Z / 2)
            cam.CFrame = R.CFrame.lookAt(V3(pt.X, pt.Y, pt.Z - 60), pt)
            local lv = cam.CFrame:PointToObjectSpace(pt)
            local tanY = math.tan(math.rad(cam.FieldOfView) / 2)
            local sx = (lv.X / -lv.Z) / (tanY * as.X / as.Y)
            local sy = (lv.Y / -lv.Z) / tanY
            R.mouseAt = R.Vector2.new(ap.X + (sx + 1) / 2 * as.X, ap.Y + (1 - sy) / 2 * as.Y)
            R.as("client", function() info, tip = C.armorHover() end)
            if info and info.face == "ring" then hit = info end
          end
        end
      end
      local t1, t2 = tip and tip:FindFirstChild("Plate"), tip and tip:FindFirstChild("Mm")
      print(string.format("   提示：%s / %s", t1 and t1.Text or "?", t2 and t2.Text or "?"))
      check(hit ~= nil and t1 and t1.Text == C.L("炮塔座圈", "Turret ring") and hit.mm == W.ringOf(d)[1]
        and string.find(t2.Text, tostring(W.ringOf(d)[1]), 1, true) ~= nil, "写「炮塔座圈」和座圈的毫米数（" .. tostring(hit and hit.mm) .. "）")
    end
  else
    check(false, "科技树里找不到 M1A2")
  end
end

R.run(0.5)
check(#R.errors == e0, "没有报错：" .. table.concat(R.errors, " | ", e0 + 1):sub(1, 900))
T.summary()

-- 导弹照战雷资料卡（模拟器）：python3 tools/mock/run.py tools/mock/wtmissiles.lua
--   用户 12-05「导弹还原不对 跟战雷全部对齐」——数据来自官方维基的资料卡（tools/wt/missiles.py → WtMissiles.lua），机制照官方文档：
--   ① 每型的数就是卡上的数：最大速度（封顶）、最大过载、制导时间、发射距离、红外的后半球 / 全向截获距离、雷达导引头的截获距离；地空弹的射程
--   ② 飞起来：最快不超过卡上的最大速度、跟生成器算的对得上；不再「没能量就自毁」，飞满制导时间才炸
--   ③ 红外导引头看方位和加力：只能后半球的迎头看不见；全向的迎头近、尾后远；开加力远、收到慢车近、直升机近
--   ④ 半主动雷达弹全程要发射机照着：照射断了丢目标（带惯导的朝拦截点飞），照射回来接上
--   ⑤ 主动雷达弹：离目标 16 公里（卡上的截获距离）以内导引头开机
--   ⑥ 热诱弹：信号比飞机强才骗得走（后半球不开加力骗得走、开加力骗不走、迎头一放就掉）；缩视场的只有顺着航迹看才上当；AIM-9M 暂停制导
--   ⑦ 直升机的半自动指令弹跟着瞄准线：瞄准点挪了弹跟着挪；瞄准线断了、飞出发射距离就失控
--   ⑧ 地空弹：铠甲的 95Ya6 两秒到 1300 米 / 秒、打得中三公里外横飞的靶机；毒刺打得中两公里外慢的
--   ⑨ 防空车的指令 / 驾束弹（铠甲、红旗-17、FK-2000、ADATS）：火控的跟踪断了弹就失控，重新跟上接回来
--   ⑩ 飞行中的红外弹会被太阳（各型的 minAngleToSun）、视场里更亮的另一架飞机（不分敌我）引走；红外弹锁得住友机、雷达弹锁不住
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
local RS = R.services.ReplicatedStorage
local AD = R.require(RS:FindFirstChild("AirDefs"))
local VD = R.require(RS:FindFirstChild("VehDefs"))
local WM = AD.WM
local M = AD.M
local function near(a, b, tol) return a ~= nil and b ~= nil and math.abs(a - b) <= (tol or 1e-6) * math.max(1, math.abs(b)) end
local function run(t) T.runUntil(function() return false end, t, 1 / 30) end
local function alive(s)
  for _, x in ipairs(G.shots) do if x == s then return true end end
  return false
end

print("① 每型的数就是卡上的数")
check(WM ~= nil and WM.C ~= nil and WM.K ~= nil, "WtMissiles 数据表在")
do
  local n, bad = 0, {}
  for id, c in pairs(WM.C) do
    local w = AD.W[id]
    n = n + 1
    if not w then
      bad[#bad + 1] = id .. " 没有这个武器"
    else
      if not near(w.speed, c.v * M, 1e-4) then bad[#bad + 1] = id .. " 最大速度" end
      if not near(w.life, c.gt, 1e-6) then bad[#bad + 1] = id .. " 制导时间" end
      if c.g and w.g ~= c.g then bad[#bad + 1] = id .. " 过载" end
      if c.rng and not near(w.rng, c.rng * 1000 * M, 1e-4) then bad[#bad + 1] = id .. " 发射距离" end
      if c.lockR and not near(w.lockR, c.lockR * 1000 * M, 1e-4) then bad[#bad + 1] = id .. " 后半球截获" end
      if c.lockA and not near(w.lockA, c.lockA * 1000 * M, 1e-4) then bad[#bad + 1] = id .. " 全向截获" end
      if (c.asp == "rear") ~= (w.rear == true) then bad[#bad + 1] = id .. " 只能后半球" end
      if w.wt ~= c or w.cap ~= true or (w.out or 1) ~= 0 then bad[#bad + 1] = id .. " 没盖上" end
      if not (w.thr and #w.thr >= 1 and w.k and w.vG) then bad[#bad + 1] = id .. " 没有推力 / 阻力" end
    end
  end
  check(n >= 50 and #bad == 0, string.format("%d 型导弹的速度 / 过载 / 制导时间 / 距离都等于卡上的数%s", n, (#bad > 0) and ("：" .. table.concat(bad, "；"):sub(1, 400)) or ""))
end
-- 抄官方维基页面上的数（防生成器 / 映射被改坏）
local function card(id, want)
  local c = WM.C[id]
  local bad = {}
  for k, v in pairs(want) do if c[k] ~= v then bad[#bad + 1] = k .. "=" .. tostring(c[k]) .. "（应 " .. tostring(v) .. "）" end end
  check(#bad == 0, id .. "（" .. tostring(c and c.n) .. "）照官方维基的卡" .. ((#bad > 0) and ("：" .. table.concat(bad, "，")) or ""))
end
card("aim9m", { kg = 84.5, gd = "IR", asp = "all", lockR = 11, lockA = 3, rng = 18, mach = 2.5, g = 30, gt = 60, irccm = true })
card("aim9l", { kg = 84.5, lockR = 11, lockA = 3, mach = 2.5, g = 30, gt = 60 })
card("r73", { kg = 105, asp = "all", lockR = 11, lockA = 3.4, rng = 30, mach = 2.5, g = 60, gt = 20, irccm = true })
card("r60", { n = "R-60M", kg = 44, asp = "all", lockR = 7.4, lockA = 2, rng = 16, mach = 2.5, g = 30, gt = 25 })
card("pl2", { kg = 75.3, asp = "rear", lockR = 3.5, rng = 9, mach = 1.7, g = 10, gt = 21 })
card("pl5", { n = "PL-5B", asp = "rear", lockR = 5.5, rng = 16, mach = 2.5, g = 30, gt = 23 })
card("pl8", { n = "PL-8B", kg = 121, lockR = 11, lockA = 3.4, mach = 3.5, g = 40, gt = 20 })
card("aim120", { n = "AIM-120A AMRAAM", kg = 156.5, gd = "ARH+IOG+DL", lock = 16, rng = 80, mach = 4, g = 35, gt = 80 })
card("pl12", { kg = 198, gd = "ARH+IOG+DL", lock = 16, rng = 80, mach = 4, g = 38, gt = 80 })
card("r77", { n = "R-77-1", kg = 190, lock = 16, rng = 120, mach = 4, g = 50, gt = 120 })
card("aim54", { kg = 446.6, lock = 16, rng = 185, mach = 5.7, g = 22, gt = 160 })
card("aim7m", { kg = 231.3, gd = "SARH", lock = 80, rng = 100, mach = 4, g = 25, gt = 75 })
card("r27r", { kg = 253, gd = "SARH+IOG+DL", lock = 25, rng = 55, mach = 3.5, g = 35, gt = 60 })
card("r27er", { kg = 350, gd = "SARH+IOG+DL", lock = 25, rng = 100, mach = 5.8, g = 35, gt = 60 })
card("aim92", { kg = 10.1, lockR = 11, lockA = 6, rng = 5, mach = 2, g = 13, gt = 17 })
card("igla", { kg = 10.6, lockR = 11, lockA = 6, rng = 5.2, mach = 1.7, g = 10, gt = 14 })
card("ty90", { kg = 24, lockR = 11, lockA = 6, rng = 6, mach = 2.2, g = 20, gt = 12 })
card("agm114", { n = "AGM-114K Hellfire II", kg = 45.1, gd = "Laser+IOG", rng = 8, v = 475, gt = 45 })
card("tow", { n = "BGM-71D TOW-2", kg = 21.5, gd = "Semi-Automatic (SACLOS)", rng = 3.75, v = 329, gt = 25 })
card("hot3", { kg = 23.6, rng = 4.3, v = 250, gt = 19 })
card("hj8", { n = "HJ-8E", kg = 12, rng = 4, v = 240, gt = 19 })
card("shturm", { kg = 31.4, rng = 5, v = 550, gt = 20 })
card("ataka", { kg = 33.5, rng = 6, v = 550, gt = 25 })
card("vikhr", { kg = 47, gd = "Beam riding", rng = 10, v = 600, gt = 28 })
card("kh29", { n = "Kh-29L", kg = 657, gd = "Laser", rng = 10, mach = 1.8, gt = 40 })
card("agm65", { n = "AGM-65D", kg = 226.8, rng = 23, mach = 0.9, gt = 105 })
card("s57e6", { n = "95Ya6", kg = 72.5, rng = 20, v = 1300, gt = 30 })
card("sfk1000", { n = "FK-2000", kg = 72, rng = 25, v = 1350, gt = 35 })
card("shq17", { n = "HQ17", kg = 165, rng = 15, v = 885, gt = 27 })
card("sadats", { n = "MIM-146", kg = 51, gd = "Beam riding", rng = 10, v = 1065, gt = 22 })
card("sfim92", { n = "FIM-92E", kg = 10.1, lockR = 11, lockA = 6, rng = 5, mach = 2, g = 13, gt = 17 })
card("sfb10", { n = "FB-10", kg = 46, lockR = 12, lockA = 9, rng = 10, v = 670, g = 20, gt = 30 })
card("saim120", { n = "AIM-120C-7", kg = 161.5, lock = 16, rng = 25, mach = 4.4, g = 35, gt = 120 })
check(WM.C.pl10.est == true and WM.C.pl15.est == true and WM.C.r74.est == true and WM.C.k77m.est == true, "战雷里没有的四型（霹雳-10 / 15、R-74M2、K-77M）标了 est（估）")
check(WM.V.fb10a and WM.V.fb10a.rng == 18 and WM.V.fb10a.v == 725 and WM.V.fim92k and WM.V.fim92k.base == "sfim92", "地空弹换型的卡：FB-10A 18 公里 / 725 米每秒、FIM-92K")
do
  local bad = {}
  for id, w in pairs(VD.W) do
    local c = WM.C[id]
    if w.kind == "sam" and not (c and near(w.range, c.rng * 1000 * 2.8, 1e-4)) then bad[#bad + 1] = id end
  end
  check(#bad == 0, "地空弹发射架的射程 = 卡上的发射距离（铠甲 " .. string.format("%.0f", VD.W.s57e6.range / 2800) .. " 公里、毒刺 " .. string.format("%.0f", VD.W.sfim92.range / 2800) .. " 公里）" .. table.concat(bad, " "))
end
check(near(AD.W.aim120.act, 16000 * M, 1e-4) and near(AD.W.pl15.act, 16000 * M, 1e-4), "主动雷达弹 16 公里开机（卡上的 Lock range）")
check(AD.W.aim7m.act == nil and near(AD.W.aim7m.seekLock, 80000 * M, 1e-4) and AD.W.aim7m.iog == nil, "AIM-7M 半主动：导引头截获 80 公里、没有惯导")
check(AD.W.r27r.act == nil and near(AD.W.r27r.seekLock, 25000 * M, 1e-4) and AD.W.r27r.iog == true, "R-27R 半主动 + 惯导：导引头截获 25 公里")
check(AD.W.tow.saclos == true and AD.W.hot3.saclos == true and AD.W.shturm.saclos == true and AD.W.ataka.saclos == true and AD.W.hj8.saclos == true
  and AD.W.agm114.saclos == nil and AD.W.vikhr.saclos == nil and AD.W.s57e6.saclos == nil, "半自动指令的空地弹：陶式、HOT、突击、攻击、红箭-8（地狱火、旋风、地空弹不是）")

print("② 飞起来：最快不超过卡上的最大速度、跟生成器算的对得上；飞满制导时间才炸")
local gy = math.max(G.Map.ground(0, 0), 0)
local HIGH = gy + 14000
local fwd = V3(0, 0, -1)
local function fire(w, pos, vel, extra)
  local s = G.launch({ kind = "missile", pos = pos, vel = vel, w = w, src = { team = "atk", name = "test" }, ignore = {}, life = w.life or 90,
    step = G.airGuideMissile, age = 0 })
  for k, v in pairs(extra or {}) do s[k] = v end
  return s
end
do
  -- 每型一枚，一字排开同时打出去（直飞，不制导），记最快到多少
  local list = {}
  local i = 0
  for id, kn in pairs(WM.K) do
    local w = AD.W[id]
    if w and not w.nuke then
      i = i + 1
      local v0 = math.max(kn.v0, 30) * M
      list[#list + 1] = { id = id, w = w, kn = kn, s = fire(w, V3(-30000 + i * 1200, HIGH, 20000), fwd * v0), pk = 0, v0 = v0 }
    end
  end
  -- 最快速度只在发动机烧着的时候记（烧完以后弹道被重力压弯、往下掉会再快起来，跟生成器的直线算法不是一回事）；
  --   烧得最久的 AIM-54 27 秒：跑 29 秒
  local function powered(it) local p = it.w.pulse return it.s.age <= it.w.burn + 0.3 or (p and it.s.age <= p.at + p.t + 0.3) end
  local t0 = R.clock()
  local at11 = {}
  while R.clock() - t0 < 29 do
    run(0.1)
    for _, it in ipairs(list) do
      if alive(it.s) and powered(it) then it.pk = math.max(it.pk, it.s.vel.Magnitude) end
    end
    if not at11.done and R.clock() - t0 >= 11 then
      at11.done = true
      for _, it in ipairs(list) do at11[it.id] = alive(it.s) end
    end
  end
  local over, off, dead = {}, {}, {}
  for _, it in ipairs(list) do
    local cap = it.w.speed
    if it.pk > cap * 1.002 then over[#over + 1] = string.format("%s %.0f > %.0f", it.id, it.pk / M, cap / M) end
    -- 生成器按直线、不算重力算的；服务器多了重力垂直分量把弹道压弯（速度方向往下，重力帮着加一点）、推力起来那一下的整形——差 6% 以内算对上
    local ref = math.min(it.kn.pk, it.w.wt.v) * M
    if math.abs(it.pk - ref) > ref * 0.06 then off[#off + 1] = string.format("%s %.0f（算的 %.0f）", it.id, it.pk / M, ref / M) end
    if not at11[it.id] and (it.w.life or 0) > 12 then dead[#dead + 1] = it.id end
  end
  check(#over == 0, #list .. " 型都没超过卡上的最大速度（封顶）" .. table.concat(over, "；"))
  check(#off == 0, "最快速度跟生成器算的对得上（6% 以内）" .. table.concat(off, "；"):sub(1, 500))
  check(#dead == 0, "飞了 11 秒（制导时间比这长的）都还在：没有半路自毁" .. table.concat(dead, " "))
  local function pkOf(id) for _, it in ipairs(list) do if it.id == id then return it.pk / M end end end
  print(string.format("   0.9 马赫打出去最快：AIM-9M %.0f、R-73 %.0f、AIM-120 %.0f、R-27ER %.0f、AIM-54 %.0f 米 / 秒；悬停打：地狱火 %.0f、陶式 %.0f；车上打：95Ya6 %.0f、毒刺 %.0f",
    pkOf("aim9m"), pkOf("r73"), pkOf("aim120"), pkOf("r27er"), pkOf("aim54"), pkOf("agm114"), pkOf("tow"), pkOf("s57e6"), pkOf("sfim92")))
  for _, it in ipairs(list) do it.s.life = 0 end
  run(0.3)
end
do
  -- R-73（制导时间 20 秒）：从高处平着打出去不管它——19 秒还在，21.5 秒以前没了（到点自毁）；原来十几秒掉到三成速度就自毁
  local w = AD.W.r73
  local s = fire(w, V3(0, HIGH + 20000, 20000), (fwd + V3(0, 0.25, 0)).Unit * 306 * M)
  run(19)
  local was = alive(s)
  local spd19 = was and s.vel.Magnitude / M or 0
  run(2.5)
  check(was and not alive(s), string.format("R-73 没有目标：19 秒还在飞（%.0f 米 / 秒）、制导时间 20 秒到了自毁", spd19))
end

print("③ 红外导引头看方位和加力")
do
  local w9, w2, w60 = AD.W.aim9m, AD.W.pl2, AD.W.r60
  local km = function(x) return x / M / 1000 end
  check(near(km(AD.irRange(w9, 1, 90)), 11, 1e-3) and near(km(AD.irRange(w9, -1, 90)), 3, 1e-3), string.format("AIM-9M：正尾后 %.1f 公里、迎头 %.1f 公里（卡：11 / 3）", km(AD.irRange(w9, 1, 90)), km(AD.irRange(w9, -1, 90))))
  local c60 = math.cos(math.rad(60))
  check(km(AD.irRange(w9, c60, 90)) > 3 and km(AD.irRange(w9, c60, 90)) < 11, string.format("后侧方（离正尾后 60°）：在两者之间（%.1f 公里）", km(AD.irRange(w9, c60, 90))))
  check(near(km(AD.irRange(w9, 0, 90)), 3, 1e-3), "正侧面往前：只剩全向那个距离")
  check(near(km(AD.irRange(w2, 1, 90)), 3.5, 1e-3) and AD.irRange(w2, -1, 90) == 0 and AD.irRange(w2, math.cos(math.rad(120)), 90) == 0, "霹雳-2 只能后半球：尾后 3.5 公里，迎头、前侧方看不见")
  check(km(AD.irRange(w2, -1, 120)) > 0.5 and km(AD.irRange(w2, -1, 120)) < 2, string.format("它开着加力：迎头也看得见一点（%.2f 公里）", km(AD.irRange(w2, -1, 120))))
  check(AD.irRange(w9, 1, 120) > AD.irRange(w9, 1, 90) * 1.3 and AD.irRange(w9, 1, 10) < AD.irRange(w9, 1, 90) * 0.8, "开加力看得远、收到慢车看得近")
  check(near(AD.irRange(w60, 1, 90, true), AD.irRange(w60, 1, 90) * AD.IR.heli, 1e-6), "直升机的信号小")
  -- 服务器复核：飞机上的弹（validTarget 用的 irSees）
  local foe = G.newEnt({ kind = "air", team = "def", cat = "air", hp = 900, size = V3(16, 6, 24), cf = CF(0, HIGH, 0), air = true })
  foe.def = AD.D.su27
  foe.model:SetAttribute("Thr", 90)
  local from = V3(0, HIGH, 5 * 1000 * M)   -- 我在它南边 5 公里
  G.moveEnt(foe, R.CFrame.lookAt(V3(0, HIGH, 0), V3(0, HIGH, -100)))   -- 它往北飞：背对着我
  R.run(0.1)
  local tail = G.airIrSees(w9, from, foe)
  G.moveEnt(foe, R.CFrame.lookAt(V3(0, HIGH, 0), V3(0, HIGH, 100)))    -- 掉头朝我飞
  R.run(0.1)
  local head = G.airIrSees(w9, from, foe)
  check(tail == true and head == false, "5 公里：背对着飞的看得见、迎头的看不见（AIM-9M）")
  G.removeEnt(foe)
end

print("④ 半主动雷达弹全程要发射机照着")
do
  local function setup(w, off)
    local sh = G.newEnt({ kind = "air", team = "atk", cat = "air", hp = 900, size = V3(16, 6, 24), cf = CF(off, HIGH, 0), air = true })
    local foe = G.newEnt({ kind = "air", team = "def", cat = "air", hp = 9000, size = V3(16, 6, 24), cf = CF(off, HIGH, -9000 * M), air = true })
    foe.vel = V3(300, 0, 0)
    sh.radarTgt, sh.radarT, sh.radarTws = foe.id, 1e15, nil   -- 一直单目标跟踪着
    local s = fire(w, V3(off, HIGH, -30), fwd * 306 * M, { tgt = foe, tgId = foe.id, sref = foe, byEnt = sh.id })
    return sh, foe, s
  end
  local sh, foe, s = setup(AD.W.aim7m, -8000)
  run(2)
  check(alive(s) and s.tgt == foe and s.lit == true, "AIM-7M：发射机照着——跟着目标")
  sh.radarTgt = nil
  run(1)
  check(alive(s) and s.tgt == nil and s.aimPt == nil, "照射断了 0.6 秒：丢目标、直飞（没有惯导）")
  sh.radarTgt = foe.id
  run(0.5)
  check(alive(s) and s.tgt == foe, "照射回来、目标还在弹头前面：重新接上")
  s.life = 0
  G.removeEnt(sh)
  G.removeEnt(foe)
  sh, foe, s = setup(AD.W.r27r, 8000)
  run(2)
  sh.radarTgt = nil
  run(1)
  check(alive(s) and s.tgt == nil and s.aimPt ~= nil, "R-27R（带惯导）：照射断了朝最后估的拦截点飞")
  sh.radarTws = 2
  sh.radarTgt = foe.id
  run(1)
  check(alive(s) and s.tgt == nil, "边扫边跟不算照射：接不上")
  sh.radarTws = nil
  run(0.5)
  check(alive(s) and s.tgt == foe, "回到单目标跟踪：接上")
  s.life = 0
  G.removeEnt(sh)
  G.removeEnt(foe)
  run(0.3)
end

print("⑤ 主动雷达弹：16 公里以内导引头开机")
do
  local w = AD.W.aim120
  local sh = G.newEnt({ kind = "air", team = "atk", cat = "air", hp = 900, size = V3(16, 6, 24), cf = CF(-16000, HIGH, 0), air = true })
  local foe = G.newEnt({ kind = "air", team = "def", cat = "air", hp = 9000, size = V3(16, 6, 24), cf = CF(-16000, HIGH, -20000 * M), air = true })
  foe.vel = V3(0, 0, 300 * M)   -- 迎头过来
  local conn = R.Heartbeat:Connect(function(dt) if foe.alive then G.moveEnt(foe, foe.root.CFrame + foe.vel * dt) end end)
  sh.radarTgt, sh.radarT = foe.id, 1e15
  local s = fire(w, V3(-16000, HIGH, -30), fwd * 306 * M, { tgt = foe, tgId = foe.id, ref = foe, byEnt = sh.id })
  run(0.5)
  local d0 = (foe.root.CFrame.Position - s.pos).Magnitude / M / 1000
  check(not s.active and d0 > 16, string.format("离目标 %.1f 公里：导引头没开（靠数据链）", d0))
  T.runUntil(function() return s.active or not alive(s) end, 20, 0.05)
  local d1 = (foe.root.CFrame.Position - s.pos).Magnitude / M / 1000
  check(s.active == true and d1 < 16.2 and d1 > 14.5, string.format("飞到离目标 %.1f 公里：导引头开机", d1))
  conn:Disconnect()
  s.life = 0
  G.removeEnt(sh)
  G.removeEnt(foe)
  run(0.3)
end

print("⑥ 热诱弹：信号比飞机强才骗得走")
do
  local tp, tf, tv = V3(0, HIGH, 0), V3(0, 0, -1), V3(0, 0, -250 * M)   -- 飞机往北飞
  local behind = V3(0, HIGH, 3000 * M)       -- 正尾后 3 公里
  local front = V3(0, HIGH, -2000 * M)       -- 正迎头 2 公里
  local side = V3(2000 * M, HIGH, 500 * M)   -- 右后侧 2 公里（离正尾后约 76°）
  local F = AD.flareHit
  local w9l, w9m, w73 = AD.W.aim9l, AD.W.aim9m, AD.W.r73
  check(F(w9l, "aim9l", behind, tp, tf, tv, 90) == "decoy", "AIM-9L 从尾后追、目标没开加力：放诱弹骗得走")
  check(F(w9l, "aim9l", behind, tp, tf, tv, 125) == nil, "目标开着加力：骗不走（官方文档：放了诱弹要收加力）")
  check(F(w9l, "aim9l", front, tp, tf, tv, 125) == "decoy", "迎头打过来的（全向截获、信号弱）：开着加力也一放就掉")
  check(F(w9l, "aim9l", V3(0, HIGH, 150 * M), tp, tf, tv, 90) == nil, "弹已经到了 150 米：来不及了")
  check(F(w73, "r73", behind, tp, tf, tv, 90) == "decoy" and F(w73, "r73", side, tp, tf, tv, 90) == nil, "R-73（缩视场）：正尾后还骗得走，从侧面看诱弹一下就出了视场——骗不走")
  check(F(w9m, "aim9m", behind, tp, tf, tv, 90) == "susp" and F(w9m, "aim9m", side, tp, tf, tv, 90) == "susp", "AIM-9M：暂停制导")
  -- 真打一发：AIM-9M 追尾，目标放诱弹以后直飞——暂停一下接着追；放诱弹以后急转——甩掉
  local function chase(turn)
    local foe = G.newEnt({ kind = "air", team = "def", cat = "air", hp = 9000, size = V3(16, 6, 24), cf = CF(0, HIGH, -2500 * M), air = true })
    foe.def = AD.D.su27
    foe.flares = 30
    foe.model:SetAttribute("Thr", 90)
    foe.vel = V3(0, 0, -250 * M)
    local conn = R.Heartbeat:Connect(function(dt)
      if foe.alive then G.moveEnt(foe, R.CFrame.lookAt(foe.root.CFrame.Position + foe.vel * dt, foe.root.CFrame.Position + foe.vel * (dt + 1))) end
    end)
    local s = fire(w9m, V3(0, HIGH, 0), fwd * 306 * M, { tgt = foe, tgId = foe.id, wid = "aim9m" })
    run(2)
    G.airFlare(foe)
    local sus = s.susp ~= nil and s.tgt == nil
    if turn then foe.vel = V3(250 * M, 0, 0) end
    run(AD.FLARE.susp + 0.3)
    local back = s.tgt == foe
    conn:Disconnect()
    s.life = 0
    G.removeEnt(foe)
    run(0.2)
    return sus, back
  end
  local sus, back = chase(false)
  check(sus and back, "AIM-9M 追尾，目标放诱弹后照直飞：暂停 " .. AD.FLARE.susp .. " 秒、接着追")
  sus, back = chase(true)
  check(sus and not back, "放诱弹的同时急转：暂停完找不到了——甩掉")
end

print("⑦ 直升机的半自动指令弹跟着瞄准线")
do
  local w = AD.W.tow
  local hp = V3(20000, gy + 800, 20000)
  local heli = G.newEnt({ kind = "air", team = "atk", cat = "air", hp = 900, size = V3(16, 6, 24), cf = CF(hp.X, hp.Y, hp.Z), air = true })
  local aim = V3(hp.X, gy + 500, hp.Z - 2000 * M)
  local on = true
  local conn = R.Heartbeat:Connect(function() if on and heli.alive then G.airSight(heli, aim) end end)
  R.run(0.1)
  local s = fire(w, hp + V3(0, -5, -10), fwd * 70 * M, { saclos = true, sightLast = 0, byEnt = heli.id, aimPt = aim, wid = "tow" })
  run(3)
  check(alive(s) and s.sightOn == true and s.aimPt ~= nil and (s.aimPt - aim).Magnitude < 1, "陶式：朝瞄准点飞")
  local a2 = aim + V3(300 * M, 0, 0)   -- 瞄准点往右挪 300 米
  aim = a2
  run(1)
  check(alive(s) and (s.aimPt - a2).Magnitude < 1, "瞄准点挪了，弹跟着改")
  local d0 = ((s.pos - hp) * V3(1, 0, 0)).Magnitude
  run(3)
  local d1 = alive(s) and ((s.pos - hp) * V3(1, 0, 0)).Magnitude or d0
  check(d1 > d0 + 100 * M * 0.5, string.format("弹往新的瞄准点拐过去了（横向 %.0f → %.0f 米）", d0 / M, d1 / M))
  on = false
  run(1.2)
  check(alive(s) and s.tgt == nil and s.aimPt == nil and s.sightOn == false, "瞄准线断了 0.6 秒：失控（不再修）")
  s.life = 0
  run(0.2)
  -- 飞出发射距离（陶式 3.75 公里：导线到头）
  on = true
  aim = V3(hp.X, hp.Y, hp.Z - 6000 * M)
  s = fire(w, hp + V3(0, -5, -(w.rng - 300)), fwd * 250 * M, { saclos = true, sightLast = 0, byEnt = heli.id, aimPt = aim, wid = "tow", age = 12 })
  run(0.3)
  local inR = s.sightOn
  T.runUntil(function() return not alive(s) or (s.pos - hp).Magnitude > w.rng * 1.05 end, 6, 0.05)
  run(0.8)
  check(inR == true and (not alive(s) or (s.sightOn == false and s.aimPt == nil)), "飞出卡上的发射距离（3.75 公里）：失控")
  conn:Disconnect()
  s.life = 0
  G.removeEnt(heli)
  run(0.2)
end

print("⑧ 地空弹照卡飞、打得中")
do
  local function shoot(wid, dist, alt, tv)
    local w = AD.W[wid]
    local lp = V3(-20000, gy + 30, -20000)
    local foe = G.newEnt({ kind = "air", team = "def", cat = "air", hp = 9000, size = V3(16, 6, 24), cf = CF(lp.X, gy + alt, lp.Z - dist), air = true })
    foe.def = AD.D.su27
    foe.model:SetAttribute("Thr", 90)
    foe.vel = V3((tv or 200) * M, 0, 0)   -- 横着飞，默认 200 米 / 秒
    local conn = R.Heartbeat:Connect(function(dt)
      if foe.alive then G.moveEnt(foe, R.CFrame.lookAt(foe.root.CFrame.Position + foe.vel * dt, foe.root.CFrame.Position + foe.vel * (dt + 1))) end
    end)
    R.run(0.1)
    local to = (foe.root.CFrame.Position - lp).Unit
    local s = fire(w, lp, to * 80 + V3(0, 12, 0), { tgt = foe, tgId = foe.id, wid = wid, ejT = w.ejT })
    local hp0, pk, t0 = foe.hp, 0, R.clock()
    T.runUntil(function()
      if alive(s) then pk = math.max(pk, s.vel.Magnitude) end
      return foe.hp < hp0 or not alive(s)
    end, 25, 0.03)
    local hit, tHit = foe.hp < hp0, R.clock() - t0
    conn:Disconnect()
    s.life = 0
    G.removeEnt(foe)
    run(0.2)
    return hit, tHit, pk / M
  end
  local hit, t, pk = shoot("s57e6", 3000 * M, 1200)
  check(hit and pk > 1250 and pk <= 1300.5, string.format("铠甲的 95Ya6：3 公里外横飞的靶机——%.1f 秒打中，最快 %.0f 米 / 秒（卡 1300；原来 393）", t, pk))
  -- 毒刺只有 13 G（卡上的数）：横飞的喷气机近距离追不上（战雷里也是），打慢的——两公里外每秒 80 米横飞的
  hit, t, pk = shoot("sfim92", 2000 * M, 500, 80)
  check(hit and pk > 600 and pk <= 680.5, string.format("毒刺：2 公里外每秒 80 米横飞的——%.1f 秒打中，最快 %.0f 米 / 秒（卡 2 马赫 = 680；原来 200）", t, pk))
  hit = shoot("sfim92", 1500 * M, 500, 200)
  check(not hit, "毒刺打 1.5 公里外每秒 200 米横飞的：过载不够（13 G），追不上")
  hit, t, pk = shoot("shq17", 4000 * M, 1500)
  check(hit and pk > 800 and pk <= 885.5, string.format("红旗-17：4 公里外——%.1f 秒打中，最快 %.0f 米 / 秒（卡 885）", t, pk))
  hit, t, pk = shoot("sadats", 4000 * M, 1500)
  check(hit and pk > 1000 and pk <= 1065.5, string.format("ADATS 的 MIM-146：4 公里外——%.1f 秒打中，最快 %.0f 米 / 秒（卡 1065）", t, pk))
end
print("⑨ 防空车的指令 / 驾束弹：火控得一直跟踪着目标")
do
  local w = AD.W.s57e6
  local lp = V3(20000, gy + 30, -20000)
  local veh = G.newEnt({ kind = "veh", team = "atk", cat = "light", hp = 900, size = V3(10, 8, 20), cf = CF(lp.X, lp.Y, lp.Z) })
  local foe = G.newEnt({ kind = "air", team = "def", cat = "air", hp = 9000, size = V3(16, 6, 24), cf = CF(lp.X, gy + 4000, lp.Z - 9000 * M), air = true })
  foe.def = AD.D.su27
  foe.vel = V3(150 * M, 0, 0)
  veh.samTrkId, veh.samTrkT = foe.id, 1e15   -- 一直跟踪着
  local to = (foe.root.CFrame.Position - lp).Unit
  local s = fire(w, lp + V3(0, 60, 0), to * 80 + V3(0, 12, 0), { tgt = foe, tgId = foe.id, sref = foe, cmdSam = true, byEnt = veh.id, wid = "s57e6" })   -- 从车顶上方出去（不撞自己的车）
  run(2)
  check(alive(s) and s.tgt == foe and s.lit == true, "95Ya6：火控跟踪着——弹朝目标飞")
  veh.samTrkId = nil
  run(1.2)
  check(alive(s) and s.tgt == nil and s.aimPt == nil, "跟踪断了一秒：弹失控（不再修，按弹道飞）")
  veh.samTrkId = foe.id
  run(0.5)
  check(alive(s) and s.tgt == foe, "重新跟踪上、目标还在弹头前面：接回来")
  s.life = 0
  G.removeEnt(veh)
  G.removeEnt(foe)
  run(0.3)
end
print("⑩ 飞行中的红外弹会被太阳、别的飞机引走；红外弹锁得住友机")
do
  check(AD.sunAngle(AD.W.pl2) == 20 and AD.sunAngle(AD.W.aim9l) == 7 and AD.sunAngle(AD.W.aim9x) == 3,
    string.format("离太阳多少度就咬：只能后半球的霹雳-2 %d°、全向的 AIM-9L %d°、成像的 AIM-9X %d°", AD.sunAngle(AD.W.pl2), AD.sunAngle(AD.W.aim9l), AD.sunAngle(AD.W.aim9x)))
  local function dirEl(deg) local a = math.rad(deg) return V3(0, math.sin(a), -math.cos(a)) end
  G.ACT.sunDir(nil, V3(0, 5, 0))
  check(G.sunDir == nil, "不是单位向量的太阳方向不收")
  G.ACT.sunDir(nil, dirEl(30))   -- 太阳在正北、仰角 30°
  check(G.sunDir ~= nil and near(G.sunDir.Y, 0.5, 1e-3), "客户端报的太阳方向记下了")
  local O = V3(-20000, HIGH, 30000)
  -- 打一枚：目标在 O 的 el 度仰角方向、3 公里外，背对着弹飞；返回一秒后弹的状态
  local function shoot(wid, el)
    local d = dirEl(el)
    local fp = O + d * 3000 * M
    local foe = G.newEnt({ kind = "air", team = "def", cat = "air", hp = 9000, size = V3(16, 6, 24), cf = R.CFrame.lookAt(fp, fp + d), air = true })
    foe.def = AD.D.su27
    foe.model:SetAttribute("Thr", 90)
    foe.vel = d * 200 * M
    local conn = R.Heartbeat:Connect(function(dt)
      if foe.alive then
        local p = foe.root.CFrame.Position
        G.moveEnt(foe, R.CFrame.lookAt(p + foe.vel * dt, p + foe.vel * (dt + 1)))
      end
    end)
    local s = fire(AD.W[wid], O, d * 300 * M, { tgt = foe, tgId = foe.id, wid = wid, byEnt = "none", team = "atk" })
    run(1.0)
    local r = { sun = s.sun == true, tgt = s.tgt, aim = s.aimPt, foe = foe }
    conn:Disconnect()
    s.life = 0
    G.removeEnt(foe)
    run(0.2)
    return r
  end
  local r = shoot("aim9l", 0)
  check(not r.sun and r.tgt == r.foe, "AIM-9L 打正北平飞的目标（离太阳 30°）：照常追")
  r = shoot("aim9l", 27)
  check(r.sun and r.tgt == nil and r.aim ~= nil and (r.aim - O).Unit:Dot(dirEl(30)) > 0.999, "目标背后 3° 就是太阳：弹改追太阳（朝太阳直飞）")
  r = shoot("aim9l", 15)
  local r2 = shoot("pl2", 15)
  check(not r.sun and r2.sun, "离太阳 15°：全向的 AIM-9L（7°）不上当，只能后半球的霹雳-2（20°）被拉走")
  r = shoot("aim9x", 25)
  r2 = shoot("aim9x", 28.5)
  check(not r.sun and r2.sun, "成像的 AIM-9X（3°）：离太阳 5° 不上当、1.5° 才被拉走")
  G.ACT.sunDir(nil, V3(0, 0.02, -1).Unit)
  r = shoot("aim9l", 1)
  check(not r.sun, "太阳贴着地平线（落山了）：不算")
  G.sunDir = nil
  r = shoot("aim9l", 27)
  check(not r.sun, "没人报过太阳方向：不算这一条")

  -- 别的飞机：弹追着 3 公里外的 A，更近的 B 进了视场——改追 B
  local function swap(wid, offDeg, bTeam, asLauncher)
    local d = V3(0, 0, -1)
    local function mk(pos, team, thr)
      local e = G.newEnt({ kind = "air", team = team, cat = "air", hp = 9000, size = V3(16, 6, 24), cf = R.CFrame.lookAt(pos, pos + d), air = true })
      e.def = AD.D.su27
      e.model:SetAttribute("Thr", thr)
      e.vel = d * 200 * M
      return e
    end
    local A = mk(O + d * 3000 * M, "def", 90)
    local a = math.rad(offDeg)
    local B = mk(O + V3(math.sin(a), 0, -math.cos(a)) * 1500 * M, bTeam, 125)
    local conn = R.Heartbeat:Connect(function(dt)
      for _, e in ipairs({ A, B }) do
        if e.alive then
          local p = e.root.CFrame.Position
          G.moveEnt(e, R.CFrame.lookAt(p + e.vel * dt, p + e.vel * (dt + 1)))
        end
      end
    end)
    local s = fire(AD.W[wid], O, d * 300 * M, { tgt = A, tgId = A.id, wid = wid, byEnt = asLauncher and B.id or "none", team = "atk" })
    run(0.6)
    local got = (s.tgt == B) and "B" or ((s.tgt == A) and "A" or "无")
    conn:Disconnect()
    s.life = 0
    G.removeEnt(A)
    G.removeEnt(B)
    run(0.2)
    return got
  end
  check(swap("aim9l", 0.5, "atk") == "B", "AIM-9L 追着敌机，一架开着加力的友机横进视场（更近）：改追友机")
  check(swap("aim9l", 0.5, "def") == "B", "进来的是另一架敌机：一样改追（不分敌我）")
  check(swap("aim9l", 8, "atk") == "A", "那架在视场外（偏 8°）：不换")
  check(swap("aim9l", 1.5, "atk") == "B" and swap("r73", 1.5, "atk") == "A", "偏 1.5°：AIM-9L（视场 2°）换了，R-73（缩视场 0.75°）不换")
  check(swap("aim9l", 0.5, "atk", true) == "A", "发射机自己不算")

  -- 发射前：红外弹锁得住友机，雷达弹锁不住
  local sh = G.newEnt({ kind = "air", team = "atk", cat = "air", hp = 9000, size = V3(16, 6, 24), cf = R.CFrame.lookAt(O, O + V3(0, 0, -1)), air = true })
  sh.def = AD.D.f16
  local fr = G.newEnt({ kind = "air", team = "atk", cat = "air", hp = 9000, size = V3(16, 6, 24), cf = R.CFrame.lookAt(O + V3(0, 0, -2000 * M), O + V3(0, 0, -3000 * M)), air = true })
  fr.def = AD.D.su27
  fr.model:SetAttribute("Thr", 90)
  check(G.airValidTarget(sh, AD.W.aim9l, fr.id) == fr, "红外空空弹：同一队的飞机也算目标（误伤）")
  check(G.airValidTarget(sh, AD.W.aim120, fr.id) == nil, "雷达弹：同一队的不算")
  check(G.airValidTarget(sh, AD.W.aim9l, sh.id) == nil, "自己不算")
  -- 没锁就打的红外弹：前面只有友机，也咬
  local found = G.airSearchFor({ w = AD.W.aim9l, pos = O, vel = V3(0, 0, -300 * M), team = "atk", search = "ir", byEnt = sh.id })
  check(found == fr, "没锁就打出去的红外弹：前面的友机也咬")
  found = G.airSearchFor({ w = AD.W.aim9l, pos = O, vel = V3(0, 0, -300 * M), team = "atk", search = "ir", byEnt = fr.id })
  check(found == nil, "发射机自己不咬")
  found = G.airSearchFor({ w = AD.W.aim120, pos = O, vel = V3(0, 0, -300 * M), team = "atk", search = "arh", byEnt = sh.id })
  check(found == nil, "「疯狗」打出去的主动雷达弹：不找友机")
  G.removeEnt(sh)
  G.removeEnt(fr)
  run(0.2)
end
check(#R.errors == 0, "没有报错：" .. table.concat(R.errors, " | "):sub(1, 800))
T.summary()

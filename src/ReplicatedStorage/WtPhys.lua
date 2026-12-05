--!optimize 2
-- 全面大战场（服务器、客户端共用）——炮弹、导弹、机炮打进车里以后的物理（WtPhys）
--   用户 12-01：「给炮弹 导弹 机炮引入物理引擎在打到坦克内部的时候」。
--   原来（Wt.lua inside，客户端 WtHud 的 X 光照着重算）：弹芯按表里写死的长度走一条直线，破片是一锥固定长度的射线，
--   打到第一个零件就算完——弹还剩多少劲、零件挡不挡得住、打到对面的装甲会不会穿出去 / 弹回来都不管。
--   现在车里的每一颗东西都是有质量、有速度的粒子，按真的物理一段一段走：
--   · 弹芯（长杆、脱壳、全口径、机炮弹）：先按 Lambert–Jonas 算打穿这块板以后还剩多少速度
--       v 剩 = v · √(1 − (等效厚度 / 穿深)^1.4)，穿深随速度按 1.43 次方变（德马尔公式的指数）；
--     穿过乘员、模块时按它们的等效厚度（下面 ABS，毫米均质钢 / 每格路径）再这样减速一次，减掉的动能就是这个零件挨的；
--     打到车里的装甲内壁：剩的穿深够就从对面穿出去（过穿），太斜就弹回来（剩一半出头的速度），
--     不然嵌在板上——长杆、全口径弹芯撞碎成几块往回崩；
--   · 破片（装甲背面崩下来的、穿甲弹顶进来的装甲塞子、弹体碎片、撞碎的弹芯块、碎甲片）：各有质量和速度，
--     穿深按破片穿甲的经验式 4.5 · 克数^(1/3) · (速度 / 1000)^1.43 毫米；同样按零件的等效厚度减速、停下，
--     打到内壁太斜也会弹开，薄皮车（装甲车）的破片能从对面穿出去；
--   · 穿甲爆破弹：板够厚（≥ 10 毫米）引信才发火，飞够延时距离（1.2 米）炸开——弹体碎片四散 + 一团超压；
--     还没飞到就停下了（嵌在零件、内壁上）就在那里炸；
--   · 破甲射流：穿深按飞过的空气距离衰减（每 2.5 米掉到 1/e，估）、穿过零件直接扣毫米，后面跟一锥小而烫的碎屑；
--   · 碎甲弹：不用打穿，装甲内壁崩下一大锥慢而重的碎片；杀爆弹（含温压）打穿了在里面炸。
--   车里几米的距离上重力让东西下坠不到一毫米，不算。
--   全程用确定的伪随机（种子）：服务器算伤害、客户端 X 光回放按同样的输入重算，画出来的路径和服务器算的一模一样。
--
--   用法：local r = WtPhys.run({ d = 车型, yaw = 炮塔转角（度）, p = 打进去的点（底座系，装甲外表面）, dir = 弹道方向（底座系单位向量）,
--           sub = 弹种（Wt.lua xrSub：fs / ds / ap / aphe / ac / heat / tandem / hesh / he）, a = 伤害表项（WtDamage.AMMO 那一行）,
--           fx = 弹种效果表（Wt.lua SUBFX 那一行：n 片数倍数、half 锥角倍数，可省）, pen = 打到时的穿深（毫米）,
--           eff = 这块板的等效厚度（毫米）, v = 撞击速度（米 / 秒，可省：按弹种的典型值）, seed = 种子 })
--   返回 r.hits = { { it 零件, cls 谁打的（core 弹芯 / jet 射流 / frag 破片 / plug 装甲塞子 / shard 弹芯碎块 / bfrag 弹体碎片 /
--           scab 碎甲片 / blast 爆炸超压 / press 击穿后的冲击）, dE 留下的动能（焦）, k 超压的强弱（0～1）, t 毫秒, p 位置, pid 第几条路径 } … }（按时间）
--        r.paths = { { k 种类, pts 折线（底座系）, ts 每个点的时间（毫秒）, fin 怎么结束（stop 停在零件里 / wall 嵌在内壁 / exit 穿出去 /
--           shatter 撞碎 / burst 炸开）, ric 弹开几次, m 质量（千克）, v0 初速（米 / 秒）, hot 烫的（射流碎屑） } … }
--        r.burst = { p, t, r 超压半径（格）} 或 nil；r.exit 主弹芯 / 射流穿出去的点或 nil；r.main 主弹芯 / 射流那条路径的序号
local WtPhys = {}

local W = require(script.Parent:WaitForChild("WtDamage"))
local V = Vector3.new
local M = 2.8                 -- 1 米 = 2.8 格
local EXP = 1.43              -- 穿深 ∝ 速度^1.43
local LJ = 2 / EXP            -- Lambert–Jonas：v 剩 = v · √(1 − (厚 / 穿深)^(2/1.43))
local CAP = 90                -- 一发最多算几颗粒子（撞碎、炸开的都算）
WtPhys.M, WtPhys.EXP = M, EXP

---------------------------------------------------------------- 零件挡东西的本事

-- 每格路径相当于多少毫米均质钢（估：按密度、实心的程度——发动机缸体和传动是成块的铸铁 / 钢，乘员是人体（水），
--   燃油是液体，载员舱大半是空的）。战雷里打穿发动机、炮闩后面的人常常没事，就是它们把破片吃掉了
WtPhys.ABS = {
  engine = 35, trans = 45, breech = 180, ammo = 30, ammoH = 30, fuelL = 10, fuelR = 10,
  tdrive = 30, edrive = 30, troops = 3, optics = 15,
}
WtPhys.ABS_CREW = 8
WtPhys.ABS0 = 12
local function absOf(it)
  if it.kind == "crew" then return WtPhys.ABS_CREW end
  return WtPhys.ABS[it.k] or WtPhys.ABS0
end

---------------------------------------------------------------- 各弹种

-- core：弹芯的样子（rod 长杆 / slug 粗短的全口径弹、机炮弹）；mk 弹芯质量 = mk · 表里的穿深（千克 / 毫米，估：
--   120 / 125 毫米长杆 4～5 千克、105 毫米 3.5 千克、100 毫米全口径穿甲弹 16 千克、30 毫米穿甲弹 0.4 千克），mMin / mMax 限住；
--   v 没给撞击速度时按的典型速度（米 / 秒）；fm 背面破片平均质量（克）、fv 破片速度：弹芯类是剩余速度的倍数，别的是米 / 秒；
--   shatter 嵌在内壁上撞碎成几块；plug 全口径弹顶进来的装甲塞子占弹重的比例；ric 打到内壁开始弹开 / 一定弹开的角度（度，和法线的夹角）；
--   fuse 穿甲爆破弹的延时距离（米）、fuseMin 引信发火要的板厚（毫米）、bn 弹体碎片数、bm 碎片平均质量（克）、bv 碎片速度、br 超压半径（米）；
--   jet 射流：ej 每毫米穿深的能量（焦，估：600 毫米的破甲弹射流约 1.5 兆焦）、lam 在空气里衰减的距离（米，估）
WtPhys.SUB = {
  fs = { core = "rod", mk = 0.0065, mMin = 0.2, mMax = 6, v = 1550, fm = 30, fv = { 0.45, 0.85 }, shatter = 4, ric = { 76, 84 } },
  ds = { core = "rod", mk = 0.012, mMin = 0.25, mMax = 6, v = 1400, fm = 35, fv = { 0.4, 0.8 }, shatter = 4, ric = { 72, 82 } },
  ap = { core = "slug", mk = 0.08, mMin = 0.4, mMax = 25, v = 900, fm = 60, fv = { 0.35, 0.75 }, shatter = 3, plug = 0.06, ric = { 62, 76 } },
  aphe = { core = "slug", mk = 0.075, mMin = 0.4, mMax = 25, v = 850, fm = 45, fv = { 0.35, 0.75 }, shatter = 0, plug = 0.05, ric = { 62, 76 },
    fuse = 1.2, fuseMin = 10, bn = 26, bm = 12, bv = { 1300, 1900 }, br = 1.6 },
  ac = { core = "slug", ac = true, v = 1000, fm = 5, fv = { 0.35, 0.75 }, shatter = 2, ric = { 66, 78 } },
  -- 射流后面的碎屑比动能弹崩下来的破片小而散（战雷里破甲弹打穿以后伤害偏小，靠射流本身）：平均 8 克、700～1400 米 / 秒
  heat = { jet = true, ej = 2500, lam = 2.5, fm = 8, fv = { 700, 1400 } },
  tandem = { jet = true, ej = 2700, lam = 2.5, fm = 8, fv = { 700, 1400 } },
  hesh = { scab = true, fm = 110, fv = { 120, 340 } },
  he = { he = true, fm = 15, fv = { 1200, 1800 } },
}

-- 弹芯质量（千克）
local function coreMass(S, a)
  local p0 = (a and a.p0) or 300
  if S.ac then return math.clamp(0.4 * (p0 / 70) ^ 2, 0.03, 0.9) end   -- 机炮、大口径机枪：30 毫米穿甲弹 0.4 千克、14.5 毫米 0.06
  return math.clamp((S.mk or 0.01) * p0, S.mMin or 0.1, S.mMax or 10)
end

-- 破片的穿深（毫米均质钢）：m 千克、v 米 / 秒
local function fragPen(m, v)
  if v <= 0 or m <= 0 then return 0 end
  return 4.5 * (m * 1000) ^ (1 / 3) * (v / 1000) ^ EXP
end
WtPhys.fragPen = fragPen

---------------------------------------------------------------- 粒子的劲

-- 粒子：k 种类、pos 位置、dv 方向（底座系）、v 速度（米 / 秒）、m 质量（千克）、t 时间（毫秒）、bounce 弹开过几次；
--   弹芯另有 Pr / vr（速度 vr 时穿深 Pr，穿深随速度按 1.43 次方变）；射流 P 剩的穿深（毫米）、ej、lam
local function penOf(q)
  if q.k == "jet" then return q.P end
  if q.k == "core" then return q.Pr * (math.max(q.v, 0) / q.vr) ^ EXP end
  return fragPen(q.m, q.v)
end
WtPhys.penOf = penOf
local function energyOf(q)
  if q.k == "jet" then return q.P * q.ej end
  return 0.5 * q.m * q.v * q.v
end
-- 穿过 A 毫米（等效均质钢）：返回 走完了这一截的比例（1 = 穿过去了，< 1 = 停在里面）、留下的动能（焦）
local function consume(q, A)
  local E0 = energyOf(q)
  if A <= 0 then return 1, 0 end
  if q.k == "jet" then   -- 射流：一毫米一毫米地扣
    if A >= q.P then
      local f = q.P / A
      q.P = 0
      return f, E0
    end
    q.P -= A
    return 1, E0 - energyOf(q)
  end
  local pen = penOf(q)
  if A >= pen then   -- 停在里面
    q.v = 0
    return (pen > 0) and (pen / A) or 0, E0
  end
  q.v = q.v * math.sqrt(1 - (A / pen) ^ LJ)
  return 1, E0 - energyOf(q)
end
-- 飞得多快（算时间用，米 / 秒）：射流头约 6 千米 / 秒
local function speedOf(q)
  if q.k == "jet" then return 6000 end
  return math.max(q.v, 30)
end

---------------------------------------------------------------- 车里的空间（内壁）

-- 车体、炮塔各一块凸体（一组平面：n · x ≤ d 在里面；炮塔那块在炮塔系）；WtDamage 有按原模型量的装甲外形（cavity）就用它，
--   没有就按 VehDefs 的尺寸拼两个盒子（和 WtDamage.where 的车体 / 炮塔盒一样）
local volCache = setmetatable({}, { __mode = "k" })
local function boxPlanes(lo, hi)
  return {
    { n = V(1, 0, 0), d = hi.X, f = "s" }, { n = V(-1, 0, 0), d = -lo.X, f = "s" },
    { n = V(0, 1, 0), d = hi.Y, f = "t" }, { n = V(0, -1, 0), d = -lo.Y, f = "b" },
    { n = V(0, 0, 1), d = hi.Z, f = "r" }, { n = V(0, 0, -1), d = -lo.Z, f = "f" },
  }
end
function WtPhys.volumes(d)
  local c = volCache[d]
  if c then return c end
  if type(W.cavity) == "function" then c = W.cavity(d) end
  if not c then
    local lay = W.layout(d)
    local cl = d.clear or 1.2
    c = { { zone = "hull", planes = boxPlanes(V(-d.W / 2, cl, -d.L / 2), V(d.W / 2, lay.hH, d.L / 2)) } }
    if d.turret then
      local ts = lay.ts
      table.insert(c, { zone = "tur", planes = boxPlanes(V(-ts.X / 2, 0, -ts.Z / 2), V(ts.X / 2, ts.Y, ts.Z / 2)) })
    end
  end
  volCache[d] = c
  return c
end

-- 射线和凸体（Cyrus–Beck）：返回 进、出（沿射线的距离）、出去的那一面
local function clip(planes, o, dv)
  local t0, t1, p1 = -math.huge, math.huge, nil
  for _, pl in ipairs(planes) do
    local dn = pl.n:Dot(dv)
    local dist = pl.d - pl.n:Dot(o)
    if math.abs(dn) < 1e-9 then
      if dist < 0 then return nil end
    else
      local t = dist / dn
      if dn > 0 then
        if t < t1 then t1, p1 = t, pl end
      elseif t > t0 then
        t0 = t
      end
    end
  end
  if t0 > t1 then return nil end
  return t0, t1, p1
end

-- 炮塔系的方向换回底座系（WtDamage.fromTur 去掉平移）
local function fromTurDir(n, yaw)
  local a = math.rad(yaw or 0)
  local c, s = math.cos(a), math.sin(a)
  return V(n.X * c - n.Z * s, n.Y, n.X * s + n.Z * c)
end

-- 从 o 顺着 dv 走到车里空间的边：返回 距离（格）、那一面、哪一块、外法线（底座系）；o 不在车里返回 nil
local function toWall(d, yaw, vols, o, dv)
  local iv = {}
  for i = 1, #vols do
    local vol = vols[i]
    local oo, dd = o, dv
    if vol.zone == "tur" then oo, dd = W.toTur(d, o, yaw), W.toTurDir(dv, yaw) end
    local t0, t1, pl = clip(vol.planes, oo, dd)
    if t0 and pl then iv[i] = { t0 = t0, t1 = t1, pl = pl, vol = vol } end
  end
  local cur = nil
  for i = 1, #vols do
    local x = iv[i]
    if x and x.t0 <= 1e-4 and x.t1 > 1e-4 and (not cur or x.t1 > cur.t1) then cur = x end
  end
  if not cur then return nil end
  -- 车体和炮塔是连着的（座圈那里）：从一块飞进另一块，接着算到另一块的边
  for _ = 1, #vols do
    local grew = false
    for i = 1, #vols do
      local x = iv[i]
      if x and x.vol ~= cur.vol and x.t0 <= cur.t1 + 1e-3 and x.t1 > cur.t1 + 1e-4 then
        cur = x
        grew = true
      end
    end
    if not grew then break end
  end
  local n = cur.pl.n
  if cur.vol.zone == "tur" then n = fromTurDir(n, yaw) end
  return cur.t1, cur.pl, cur.vol, n
end

-- o 在车里空间外面（打在挡泥板、炮盾这种伸出来的地方，或者装甲外形和这里的盒子差一点）：顺着 dv 多远进到里面（格），够不着 nil
local function toInside(d, yaw, vols, o, dv, maxL)
  local best = nil
  for i = 1, #vols do
    local vol = vols[i]
    local oo, dd = o, dv
    if vol.zone == "tur" then oo, dd = W.toTur(d, o, yaw), W.toTurDir(dv, yaw) end
    local t0, t1 = clip(vol.planes, oo, dd)
    if t0 and t1 > math.max(t0, 0) + 1e-3 and t0 > 0 and t0 <= maxL and (not best or t0 < best) then best = t0 end
  end
  return best
end

-- 内壁那块板多厚（毫米）：凸体的面自己写了厚度（mm = { ke, ce }）就用它，不然按 WtDamage.PROF 这一面
local function wallMM(d, yaw, vol, pl, t, at)
  if pl.mm then return (t == "ce") and (pl.mm[2] or pl.mm[1]) or pl.mm[1] end
  local Pf = W.prof(d)
  local z = (vol.zone == "tur" and Pf.tur) or Pf.hull or {}
  local f = pl.f
  if f == "b" then f = "t" end   -- 车底：按顶甲算（都是二三十毫米）
  if f == "s" and vol.zone == "tur" and at and W.toTur(d, at, yaw).Z < 0 then f = "sf" end
  local a = z[f] or z.s or z.f
  if not a then return 10 end
  return (t == "ce") and (a[2] or a[1]) or a[1]
end

---------------------------------------------------------------- 盒子

-- 射线和零件盒子：返回 进、出（沿射线的距离，夹在 0～len）
local function slab2(o, dv, lo, hi, len)
  local t0, t1 = 0, len
  local oo, dd, l, h = o.X, dv.X, lo.X, hi.X
  if math.abs(dd) < 1e-9 then
    if oo < l or oo > h then return nil end
  else
    local a, b = (l - oo) / dd, (h - oo) / dd
    if a > b then a, b = b, a end
    if a > t0 then t0 = a end
    if b < t1 then t1 = b end
    if t0 > t1 then return nil end
  end
  oo, dd, l, h = o.Y, dv.Y, lo.Y, hi.Y
  if math.abs(dd) < 1e-9 then
    if oo < l or oo > h then return nil end
  else
    local a, b = (l - oo) / dd, (h - oo) / dd
    if a > b then a, b = b, a end
    if a > t0 then t0 = a end
    if b < t1 then t1 = b end
    if t0 > t1 then return nil end
  end
  oo, dd, l, h = o.Z, dv.Z, lo.Z, hi.Z
  if math.abs(dd) < 1e-9 then
    if oo < l or oo > h then return nil end
  else
    local a, b = (l - oo) / dd, (h - oo) / dd
    if a > b then a, b = b, a end
    if a > t0 then t0 = a end
    if b < t1 then t1 = b end
    if t0 > t1 then return nil end
  end
  return t0, t1
end

-- 点到零件盒子的距离（格；在里面 0）
local function boxDist(d, yaw, p, it)
  local q = it.tur and W.toTur(d, p, yaw) or p
  local dx = math.max(it.lo.X - q.X, 0, q.X - it.hi.X)
  local dy = math.max(it.lo.Y - q.Y, 0, q.Y - it.hi.Y)
  local dz = math.max(it.lo.Z - q.Z, 0, q.Z - it.hi.Z)
  return math.sqrt(dx * dx + dy * dy + dz * dz)
end

---------------------------------------------------------------- 伪随机（服务器、客户端一样）

-- 单个乘法同余（16807）对挨着的种子（1、2、3……）出来的数是线性相关的——同一步上一串种子会全落在同一边
--   （测试里二十个连着的种子在同一处全都 > 0.68）；服务器的种子按命中点和时间算，挨得近的两发也会这样。
--   换成 L'Ecuyer 的组合发生器（两个不同模数的乘法同余相减），种子先过一道二次式、再按种子跳过不同的步数——
--   全是整数运算（乘积不到 2^53，双精度里是准的），服务器和各种平台的客户端算出来一模一样
local function rng(seed)
  local x = math.floor(math.abs(seed or 1)) % 1000003
  local s1 = (x * x * 7 + x * 7919 + 104729) % 2147483562 + 1
  local s2 = (x * 48271 + 39916801) % 2147483398 + 1
  local function nxt()
    s1 = (s1 * 40014) % 2147483563
    s2 = (s2 * 40692) % 2147483399
    local z = (s1 - s2) % 2147483562
    if z < 1 then z += 2147483562 end
    return z / 2147483563
  end
  for _ = 1, 3 + x % 7 do nxt() end
  return nxt
end

-- 绕 axis 半角 half 度的一锥里挑一个方向（越靠近轴越密，同 WtDamage.cone）
local function coneDir(R, axis, half)
  local up = math.abs(axis.Y) < 0.9 and V(0, 1, 0) or V(1, 0, 0)
  local r1 = axis:Cross(up).Unit
  local r2 = axis:Cross(r1).Unit
  local a = R() * math.pi * 2
  local t = math.rad(half) * math.sqrt(R())
  return (axis * math.cos(t) + (r1 * math.cos(a) + r2 * math.sin(a)) * math.sin(t)).Unit
end
-- 球面上均匀的一个方向
local function sphereDir(R)
  local z = R() * 2 - 1
  local a = R() * math.pi * 2
  local r = math.sqrt(math.max(0, 1 - z * z))
  return V(r * math.cos(a), z, r * math.sin(a))
end
-- 破片质量（千克）：平均 mbar 克，按指数分布（莫特分布的简化：小片多、大片少），夹在 0.15～3.5 倍
local function fragMass(R, mbar)
  local u = math.clamp(-math.log(1 - R() * 0.999), 0.15, 3.5)
  return mbar * u / 1000
end
local function ramp(x, a, b)
  if b <= a then return (x >= a) and 1 or 0 end
  return math.clamp((x - a) / (b - a), 0, 1)
end
local function reflect(dv, n)
  return dv - n * (2 * dv:Dot(n))
end

---------------------------------------------------------------- 跑一发

function WtPhys.run(spec)
  local d, yaw = spec.d, spec.yaw or 0
  local a = spec.a or {}
  local sub = spec.sub or "ap"
  local S = WtPhys.SUB[sub] or WtPhys.SUB.ap
  local fx = spec.fx or {}
  local R = rng(spec.seed)
  local items = {}
  for _, it in ipairs(W.layout(d).list) do
    if not it.ext then table.insert(items, it) end
  end
  local vols = WtPhys.volumes(d)
  local out = { hits = {}, paths = {}, burst = nil, exit = nil, main = nil, parts = 0 }
  local queue = {}
  local dv0 = spec.dir.Unit
  local p0 = spec.p + dv0 * 0.05
  local pen, eff = spec.pen or 0, spec.eff or 0

  local function push(q)
    if out.parts >= CAP then return nil end
    out.parts += 1
    q.bounce = q.bounce or 0
    q.t = q.t or 0
    table.insert(queue, q)
    return q
  end
  local function hit(it, cls, dE, t, p, pid, k)
    table.insert(out.hits, { it = it, cls = cls, dE = dE, t = t, p = p, pid = pid, k = k })
  end

  -- 炸开：超压（盒子离炸点 r 以内的乘员、模块，越近越重）+ 四面八方的碎片（往前偏一点）；
  --   在封闭的车厢里炸，冲击波在战斗室里来回反射——r 外到 2r 的乘员也挨一下（拖尾，最多四成，越远越轻；模块不算）
  local function burst(c, t, fwd, n, mbar, vr, rM)
    local rS = rM * M
    out.burst = { p = c, t = t, r = rS }
    for _, it in ipairs(items) do
      local dd = boxDist(d, yaw, c, it)
      if dd < rS then hit(it, "blast", 0, t, c, nil, 1 - 0.6 * dd / rS)
      elseif it.kind == "crew" and dd < 2 * rS then hit(it, "blast", 0, t, c, nil, 0.4 * (1 - (dd - rS) / rS)) end
    end
    for _ = 1, n do
      local u = (sphereDir(R) + fwd * 0.6).Unit
      push({ k = "bfrag", m = fragMass(R, mbar), v = vr[1] + (vr[2] - vr[1]) * R(), pos = c, dv = u, t = t })
    end
  end

  -- 一锥破片（装甲背面、射流碎屑、碎甲片）
  local function spray(k, n, half, mbar, vlo, vhi, from, axis, t, hot)
    for _ = 1, n do
      push({ k = k, m = fragMass(R, mbar), v = vlo + (vhi - vlo) * R(), pos = from, dv = coneDir(R, axis, half), t = t, hot = hot })
    end
  end

  local nSp = math.max(0, math.floor((a.n or 0) * (fx.n or 1) + 0.5))
  local half = (a.spall or 18) * (fx.half or 1)
  if S.jet then
    -- 破甲射流：打穿以后剩的穿深按毫米往里钻；后面一锥小而烫的碎屑
    local Pj = math.max(0, pen - eff)
    if Pj > 0 then
      local q = push({ k = "jet", P = Pj, ej = S.ej, lam = S.lam, pos = p0, dv = dv0, t = 0 })
      if q then q.main = true end
    end
    spray("frag", nSp, half, S.fm, S.fv[1], S.fv[2], p0, dv0, 0.05, true)
  elseif S.scab then
    -- 碎甲弹：炸药饼把装甲内壁拍下来一大锥慢而重的碎片（从内壁往里一点出来）
    spray("scab", nSp, half, S.fm, S.fv[1], S.fv[2], p0 + dv0 * 0.25, dv0, 0.2)
  elseif S.he or a.t == "he" then
    -- 杀爆弹（含温压）打穿了薄板：进去 0.3 米炸开
    local c = p0 + dv0 * (0.3 * M)
    burst(c, 0.3, dv0, math.max(nSp, S.bn0 or 12), S.fm, S.fv, math.max(0.6, (a.blast or 1.5) * 0.6))
  else
    -- 动能弹：打穿这块板以后剩多少速度（Lambert–Jonas）
    local vi = spec.v or S.v or 1000
    local ratio = (pen > 0) and math.clamp(eff / pen, 0, 0.999) or 0.999
    local vr = vi * math.sqrt(1 - ratio ^ LJ)
    local m = coreMass(S, a)
    local q = push({ k = "core", m = m, v = vr, vr = math.max(vr, 1), Pr = pen * (vr / vi) ^ EXP, pos = p0, dv = dv0, t = 0,
      ric = S.ric, shatter = S.shatter, fuse = (S.fuse and eff >= (S.fuseMin or 0)) and S.fuse * M or nil })
    if q then q.main = true end
    if S.plug then   -- 全口径弹顶进来的装甲塞子：一大块，跟着弹头往里冲
      push({ k = "plug", m = math.clamp(S.plug * m, 0.05, 3), v = vr * 0.9, pos = p0, dv = coneDir(R, dv0, 4), t = 0.02 })
    end
    local vlo, vhi = math.max(250, vr * S.fv[1]), math.max(300, vr * S.fv[2])
    spray("frag", nSp, half, S.fm, vlo, vhi, p0, dv0, 0.05)
  end

  -- 一颗粒子从头走到停
  local function simulate(q)
    local path = { k = q.k, pts = { q.pos }, ts = { q.t }, m = q.m, v0 = (q.k == "jet") and nil or q.v, hot = q.hot, ric = 0 }
    table.insert(out.paths, path)
    local pid = #out.paths
    if q.main then out.main = pid end
    local maxB = (q.k == "core") and 2 or 1
    -- 一开始在车里空间外面：先顺着弹道飞进来（中间没东西可伤）
    if not toWall(d, yaw, vols, q.pos, q.dv) then
      local tin = toInside(d, yaw, vols, q.pos, q.dv, 6)
      if tin then
        q.t += tin / M / speedOf(q) * 1000
        q.pos = q.pos + q.dv * (tin + 0.02)
        table.insert(path.pts, q.pos)
        table.insert(path.ts, q.t)
      end
    end
    for _ = 1, 6 do
      local Lw, pl, vol, n = toWall(d, yaw, vols, q.pos, q.dv)
      if not Lw then   -- 不在车里（打在边上）：没东西可伤
        path.fin = "exit"
        break
      end
      local Lmax, fuseHit = Lw, false
      if q.fuse and q.fuse < Lmax then Lmax, fuseHit = q.fuse, true end
      -- 这一段上穿过的零件（按进去的先后）
      local ev = {}
      for i, it in ipairs(items) do
        local o, dd = q.pos, q.dv
        if it.tur then o, dd = W.toTur(d, q.pos, yaw), W.toTurDir(q.dv, yaw) end
        local t0, t1 = slab2(o, dd, it.lo, it.hi, Lmax)
        if t0 and t1 > t0 + 1e-4 then table.insert(ev, { it = it, t0 = t0, t1 = t1, i = i }) end
      end
      table.sort(ev, function(x, y)
        if x.t0 ~= y.t0 then return x.t0 < y.t0 end
        return x.i < y.i
      end)
      local pos0, at, stopAt = q.pos, 0, nil
      for _, e in ipairs(ev) do
        local s0 = math.max(e.t0, at)
        local len = e.t1 - s0
        if len > 1e-4 then
          -- 空气里飞到这个零件
          local gap = s0 - at
          if gap > 0 then
            q.t += gap / M / speedOf(q) * 1000
            if q.k == "jet" then q.P *= math.exp(-gap / M / q.lam) end
          end
          local vIn = speedOf(q)
          local f, dE = consume(q, absOf(e.it) * len)
          hit(e.it, q.k, dE, q.t, pos0 + q.dv * s0, pid)
          local vOut = speedOf(q)
          if f < 1 then   -- 停在这个零件里
            stopAt = s0 + len * f
            q.t += len * f / M / math.max((vIn + vOut) / 2, 30) * 1000
            break
          end
          q.t += len / M / math.max((vIn + vOut) / 2, 30) * 1000
          at = e.t1
        end
      end
      if stopAt then
        q.pos = pos0 + q.dv * stopAt
        table.insert(path.pts, q.pos)
        table.insert(path.ts, q.t)
        if q.fuse then   -- 穿甲爆破弹还没飞到延时距离就停下了：在这里炸
          burst(q.pos, q.t, q.dv, S.bn or 20, S.bm or 12, S.bv or { 1300, 1800 }, S.br or 1.5)
          path.fin = "burst"
        else
          path.fin = "stop"
        end
        break
      end
      -- 飞到这一段的尽头
      local gap = Lmax - at
      if gap > 0 then
        q.t += gap / M / speedOf(q) * 1000
        if q.k == "jet" then q.P *= math.exp(-gap / M / q.lam) end
      end
      q.pos = pos0 + q.dv * Lmax
      table.insert(path.pts, q.pos)
      table.insert(path.ts, q.t)
      if fuseHit then   -- 穿甲爆破弹飞够了延时距离：炸开
        burst(q.pos, q.t, q.dv, S.bn or 20, S.bm or 12, S.bv or { 1300, 1800 }, S.br or 1.5)
        path.fin = "burst"
        break
      end
      if q.fuse then q.fuse -= Lmax end
      -- 打到车里的装甲内壁：正不正、多厚
      local cosI = math.clamp(q.dv:Dot(n), 0, 1)
      local ang = math.deg(math.acos(cosI))
      local t = (q.k == "jet") and "ce" or "ke"
      local mm = wallMM(d, yaw, vol, pl, t, q.pos)
      local effW = mm / (math.max(cosI, 0.12) ^ ((t == "ke") and 0.82 or 1))
      local penNow = penOf(q)
      local ricP = 0
      if q.k == "core" and q.ric then ricP = ramp(ang, q.ric[1], q.ric[2])
      elseif q.k ~= "jet" then ricP = ramp(ang, 62, 76) end
      if q.bounce < maxB and ricP > 0 and R() < ricP and penNow > 0 then
        -- 太斜：弹回来（速度剩一半出头），方向有一点乱
        q.dv = (reflect(q.dv, n) + V(R() - 0.5, R() - 0.5, R() - 0.5) * 0.12).Unit
        if q.dv:Dot(n) > -0.05 then q.dv = (q.dv - n * 0.2).Unit end
        if q.k ~= "jet" then q.v *= (q.k == "core") and 0.55 or 0.5 end
        q.bounce += 1
        path.ric += 1
        q.pos = q.pos - n * 0.03
      elseif penNow > effW then
        -- 剩的劲够：从对面穿出去（外面再画两格）
        consume(q, effW)
        path.fin = "exit"
        if q.main then out.exit = q.pos end
        table.insert(path.pts, q.pos + q.dv * 2)
        table.insert(path.ts, q.t + 2 / M / speedOf(q) * 1000)
        break
      else
        -- 嵌在内壁上；弹芯够快就撞碎成几块往回崩，穿甲爆破弹在这里炸
        path.fin = "wall"
        if q.fuse then
          burst(q.pos - n * 0.05, q.t, q.dv, S.bn or 20, S.bm or 12, S.bv or { 1300, 1800 }, S.br or 1.5)
          path.fin = "burst"
        elseif q.k == "core" and (q.shatter or 0) > 0 and q.v > 250 then
          local refl = reflect(q.dv, n).Unit
          for _ = 1, q.shatter do
            push({ k = "shard", m = q.m * 0.5 / q.shatter * (0.5 + R()), v = q.v * (0.2 + 0.25 * R()),
              pos = q.pos - n * 0.05, dv = coneDir(R, refl, 55), t = q.t })
          end
          path.fin = "shatter"
        end
        break
      end
    end
    path.tEnd = q.t
    if not path.fin then path.fin = "stop" end
  end

  local guard = 0
  while #queue > 0 and guard < CAP + 10 do
    guard += 1
    simulate(table.remove(queue, 1))
  end

  -- 击穿以后车里的冲击、灼热（战雷的「装甲后效应」）：主弹芯 / 射流那条路两米以内的乘员挨一下，越近越重；
  --   原来按一条直线算，现在按它真走的折线（弹开了就跟着拐）
  local mp = out.main and out.paths[out.main]
  if mp and #mp.pts >= 1 then
    local Ro = 2 * M
    -- 冲击沿的那条折线至少两米（同原来）：弹芯走不到两米就停 / 炸了（穿甲爆破弹 1.2 米就炸），顺着最后的方向补够两米——
    --   冲进来的碎块、灼热的气浪不会在弹芯停下的地方一刀切断
    local line = { table.unpack(mp.pts) }
    local total = 0
    for i = 1, #line - 1 do total += (line[i + 1] - line[i]).Magnitude end
    if total < Ro then
      local last = line[#line]
      local dirL = (#line >= 2 and (last - line[#line - 1]).Magnitude > 1e-6) and (last - line[#line - 1]).Unit or dv0
      table.insert(line, last + dirL * (Ro - total))
    end
    for _, it in ipairs(items) do
      if it.kind == "crew" then
        local c = (it.lo + it.hi) / 2
        if it.tur then c = W.fromTur(d, c, yaw) end
        local best = math.huge
        for i = 1, #line - 1 do
          local A, B = line[i], line[i + 1]
          local ab = B - A
          local L2 = ab:Dot(ab)
          local u = (L2 > 1e-9) and math.clamp((c - A):Dot(ab) / L2, 0, 1) or 0
          local dd = (c - (A + ab * u)).Magnitude
          if dd < best then best = dd end
        end
        if best < Ro then hit(it, "press", 0, mp.ts[1], c, out.main, 1 - 0.7 * best / Ro) end
      end
    end
  end
  table.sort(out.hits, function(x, y)
    if x.t ~= y.t then return x.t < y.t end
    return (x.pid or 0) < (y.pid or 0)
  end)
  return out
end

---------------------------------------------------------------- 动能 → 伤害

-- 留下 dE 焦的动能，乘员 / 模块掉多少血（满血 100）：1 − e^(−dE/E0)——一片 25 克、七百米 / 秒（约 6 千焦）的破片
--   打进人身上约 58（同原来每片破片的 58）、打进模块约 34（同原来）；弹芯、射流穿过人身上留下几万焦，一下就是重伤到阵亡
WtPhys.E_CREW = 6900
WtPhys.E_MOD = 14400
function WtPhys.crewDmg(dE) return 100 * (1 - math.exp(-math.max(dE, 0) / WtPhys.E_CREW)) end
function WtPhys.modDmg(dE) return 100 * (1 - math.exp(-math.max(dE, 0) / WtPhys.E_MOD)) end
-- 打进弹药架：殉爆的机会（× 弹药架里还有多少弹）。15 千焦（一片 25 克、一千一百米 / 秒）以上就一定炸
function WtPhys.detK(dE) return math.clamp(math.max(dE, 0) / 15000, 0, 1) end
-- 打进油箱、发动机：起火的机会
function WtPhys.fireK(dE) return math.clamp(math.max(dE, 0) / 20000, 0, 1) end

return WtPhys

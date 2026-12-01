--!native
-- 全面大战场——阿哈加尔 65 × 65 公里的地形（ReplicatedStorage.HoggarTerrain）：纯数学（只用 math），服务器、客户端、测试台（Lune）算出来一模一样
--   用户 12-01：「整个做到65kmx65km 我需要你做到每一平方米都是你自己雕刻出来的 不要用roblox自带的沙漠生成一个特别大的敷衍我」
--   地图 x、z ∈ [−91000, 91000]（1 米 = 2.8 格；北是 −z）。一层一层雕：
--   ① 大地形（手摆的）：西边塔西利砂岩台地——两级大断崖（折线 + 侵蚀出来的岬角、海湾）、台地顶上峡谷迷宫、八条切进台地的大峡谷、
--     崖前一座座孤立的方山；北边阿塔科尔火山高原（玄武岩穹窿、放射状的深谷、熔岩台阶、二十几根火山颈）；
--     东边的沙海（新月形沙丘、纵向沙垄、星状沙山，按区域换）；南边的砾石平原（深色砾石、顺风的沙带、花岗岩穹丘、盐沼）；
--     中间的坦克盆地；一条从火山高原流下来、穿过盆地、流进南边盐沼的大干河，五条支流。几大区的边界都是扭过的（像真的地图，不是直线）
--   ② 中尺度：沙丘、圆顶的砂岩丘（成片的「石头城」）、台地顶上的石林（石柱）、花岗岩穹丘、散落的大石头、灌木下的小沙包（nebkha）
--   ③ 细节：砂岩丘上两组垂直的节理裂缝（一块块「象皮」，上面深、下面浅；方向按区域走）、迎风面堆上来的沙坡、断崖上的岩层台阶
--   坦克战场那一块（T.CORE）开服写成体素（MapHoggar 再加路、基地、房子脚下的平台、弹坑……）；外面客户端按同一个函数生成地形网格
--   （Client/HoggarFar.lua）——远看近看是同一套形状。没有用 Roblox 自带的地形生成器
--   T.sample(x, z, lod) → h 高, kind 种类, ex 岩石露出多高, cr 裂缝深, rk 哪种岩石, reg 砾石平原（0～1）, rh 那块岩石多高, aux（按种类：台地顶的峡谷深、
--   火山高原的谷、沙地的顺风沙带）；lod：采样间距（格），远处跳过比它小的东西
--   T.natural(x, z, lod)：只要高；T.material(x, z, y, slope[, …sample 的结果])：材质名；T.COLORS：材质颜色
local T = {}
local abs, sqrt, floor, min, max, sin, cos, atan2, exp = math.abs, math.sqrt, math.floor, math.min, math.max, math.sin, math.cos, math.atan2, math.exp
local noise = math.noise
local PI = math.pi

local function clamp(v, a, b) return v < a and a or (v > b and b or v) end
local function smooth(a, b, v)
  local t = (v - a) / (b - a)
  if t <= 0 then return 0 elseif t >= 1 then return 1 end
  return t * t * (3 - 2 * t)
end
local function lerp(a, b, t) return a + (b - a) * t end
T.clamp, T.smooth, T.lerp = clamp, smooth, lerp

local PLAIN = 12
T.PLAIN = PLAIN
-- 沙丘地块（12-01 夜，用户「你就把这个地形当成8x8平方公里 然后 复制套用得了」：Rostenbach 的「Dune - Arrakis」，见 DuneTile.lua）：
--   坦克交战区（±8400）里还是原来雕的那片宽谷（矮梁、石头城、干河……车要开、房子要摆）；从 DUNE0 起往外慢慢换成沙丘地块，
--   DUNE1（12288 = 6 × 2048）以外整片都是它一块接一块平铺——台地、火山高原、盐沼这些原来雕在外面的都不要了。
--   地块最低处落在 DUNE_BASE：谷底在十几到几十格，四周是一两百米高的沙丘（最高 875 格），像一片沙丘海中间的洼地
local DT = require(script.Parent:WaitForChild("DuneTile"))
T.DUNE = DT
local DUNE0, DUNE1, DUNE_BASE = 8800, 12288, PLAIN
T.DUNE0, T.DUNE1, T.DUNE_BASE = DUNE0, DUNE1, DUNE_BASE
local function duneW(x, z)
  local d = max(abs(x), abs(z))
  if d <= DUNE0 then return 0 end
  if d >= DUNE1 then return 1 end
  local t = (d - DUNE0) / (DUNE1 - DUNE0)
  return t * t * (3 - 2 * t)
end
T.duneW = duneW
T.HALF = 91000
-- 体素那一块（坦克的宽谷 + 四周的石头城、沙丘）：x ±6144、z ±14336（2048 的倍数：客户端远处那圈平地按 2048 一块对齐）
-- 体素那一块：6 × 6 公里的坦克交战区（±8400，12-01 用户「坦克交战区做到6km x6km」）外面再留 1840 格，按 2048 对齐（远处地形一圈圈的格线正好落在边上）
T.CORE = { x0 = -10240, x1 = 10240, z0 = -10240, z1 = 10240 }
local CX0, CX1, CZ0, CZ1 = T.CORE.x0, T.CORE.x1, T.CORE.z0, T.CORE.z1

-- 种类（T.sample 的 kind）
local K_SAND, K_PLAT, K_CLIFF, K_MASSIF, K_TALUS, K_PLUG, K_WADI, K_SEBKHA, K_ROCK = 0, 1, 2, 3, 5, 6, 7, 8, 9
T.K = { sand = K_SAND, plateau = K_PLAT, cliff = K_CLIFF, massif = K_MASSIF, talus = K_TALUS, plug = K_PLUG, wadi = K_WADI, sebkha = K_SEBKHA, rock = K_ROCK }

---------------------------------------------------------------- 随机：置换表（8192 个），按整数格子取 0～1
local P = table.create(8192, 0)
do
  local s = 20261201
  for i = 1, 8192 do P[i] = i - 1 end
  for i = 8192, 2, -1 do
    s = (s * 48271) % 2147483647
    local j = s % i + 1
    P[i], P[j] = P[j], P[i]
  end
end
local function rnd(i, k, s)
  return P[(P[(P[i % 8192 + 1] + k) % 8192 + 1] + s) % 8192 + 1] / 8192
end
T.rnd = rnd

---------------------------------------------------------------- 折线：按格子登记，查最近的距离、里程、在哪边
local function polyNew(pts, cell, reach)
  local Q = { pts = pts, segs = {}, grid = {}, cell = cell, L = 0 }
  local acc = 0
  for i = 1, #pts - 1 do
    local a, b = pts[i], pts[i + 1]
    local dx, dz = b[1] - a[1], b[2] - a[2]
    local L = sqrt(dx * dx + dz * dz)
    Q.segs[i] = { a[1], a[2], dx, dz, max(L * L, 1e-6), acc, L }
    acc += L
    for gx = floor((min(a[1], b[1]) - reach) / cell), floor((max(a[1], b[1]) + reach) / cell) do
      for gz = floor((min(a[2], b[2]) - reach) / cell), floor((max(a[2], b[2]) + reach) / cell) do
        local key = gx * 65536 + gz
        local l = Q.grid[key]
        if not l then l = {} Q.grid[key] = l end
        if l[#l] ~= i then table.insert(l, i) end
      end
    end
  end
  Q.L = acc
  return Q
end
-- 离折线多远、最近点的里程、在左（+1）还是右（−1）（顺着折线看）；不在登记的格子里：nil
local function polyNear(Q, x, z)
  local l = Q.grid[floor(x / Q.cell) * 65536 + floor(z / Q.cell)]
  if not l then return nil end
  local best, bs, side = 1e18, 0, 1
  for n = 1, #l do
    local sg = Q.segs[l[n]]
    local ax, az, dx, dz = sg[1], sg[2], sg[3], sg[4]
    local t = ((x - ax) * dx + (z - az) * dz) / sg[5]
    if t < 0 then t = 0 elseif t > 1 then t = 1 end
    local px, pz = ax + dx * t - x, az + dz * t - z
    local d = px * px + pz * pz
    if d < best then
      best, bs = d, sg[6] + sg[7] * t
      side = (dx * (z - az) - dz * (x - ax) > 0) and 1 or -1
    end
  end
  return sqrt(best), bs, side
end
T.polyNew, T.polyNear = polyNew, polyNear
-- 平滑的折线（Catmull-Rom，每 step 格一个点）
local function spline(pts, step)
  local out = {}
  local n = #pts
  for i = 1, n - 1 do
    local p0, p1, p2, p3 = pts[max(1, i - 1)], pts[i], pts[i + 1], pts[min(n, i + 2)]
    local L = sqrt((p2[1] - p1[1]) ^ 2 + (p2[2] - p1[2]) ^ 2)
    local m = max(2, floor(L / step))
    for q = 0, m - 1 do
      local t = q / m
      local t2, t3 = t * t, t * t * t
      local function cr(a, b, c, d) return 0.5 * ((2 * b) + (-a + c) * t + (2 * a - 5 * b + 4 * c - d) * t2 + (-a + 3 * b - 3 * c + d) * t3) end
      table.insert(out, { cr(p0[1], p1[1], p2[1], p3[1]), cr(p0[2], p1[2], p2[2], p3[2]) })
    end
  end
  table.insert(out, { pts[n][1], pts[n][2] })
  return out
end

---------------------------------------------------------------- 坦克的交战区（四周看不见的墙在 valleyD = 0.97，HoggarBuild 立）
--   12-01 用户「坦克交战区做到6km x6km目前这个地图坦克交战区太小了」：原来南北一条 2.4 × 6.4 公里的谷，现在 6 × 6 公里的一块
--   （圆角方形：墙在 ±8400 格上下，边上缓缓地弯一点，不是尺子画的直线）；谷边一圈石头城、大沙丘照旧（天然的屏障）
local ZONE_R = 8660   -- valleyD = 1 的地方（墙在 0.97：±8400）
local function valleyHalf(z) return ZONE_R + 160 * noise(z / 1900, 1.7, 0.4) end
local function valleyX(z) return 0 end
local function valleyD(x, z)
  local W = valleyHalf(z)
  local L = ZONE_R + 160 * noise(x / 2600, 5.1, 0.3)
  local u, v = x / W, z / L
  local u2, v2 = u * u, v * v
  local u6, v6 = u2 * u2 * u2, v2 * v2 * v2
  local s = u6 + v6
  local wz = v6 / max(s, 1e-9)
  return s ^ (1 / 6), W + (L - W) * wz
end
T.valleyHalf, T.valleyX, T.valleyD = valleyHalf, valleyX, valleyD

local function coreDist(x, z)
  local dx = max(CX0 - x, 0, x - CX1)
  local dz = max(CZ0 - z, 0, z - CZ1)
  if dx == 0 and dz == 0 then return 0 end
  return sqrt(dx * dx + dz * dz)
end
T.coreDist = coreDist

---------------------------------------------------------------- 大区：扭过的坐标（三层：30 / 11 / 3.6 公里的弯）→ 沙海（东、东北）、砾石平原（南）
local function macroWarp(x, z)
  local wx = 9000 * noise(x / 30000, z / 30000, 101.1) + 3500 * noise(x / 11000, z / 11000, 102.2) + 1200 * noise(x / 3600, z / 3600, 103.3)
  local wz = 9000 * noise(x / 30000, z / 30000, 104.4) + 3500 * noise(x / 11000, z / 11000, 105.5) + 1200 * noise(x / 3600, z / 3600, 106.6)
  return x + wx, z + wz
end
local function ergOf(X, Z) return smooth(6500, 19000, X - 0.14 * Z) * (1 - smooth(30000, 44000, Z)) end
local function regOf(X, Z, erg) return smooth(17000, 33000, Z + 0.16 * X) * (1 - 0.85 * erg) end
local function ergMask(x, z)
  local X, Z = macroWarp(x, z)
  return ergOf(X, Z)
end
local function regMask(x, z)
  local X, Z = macroWarp(x, z)
  return regOf(X, Z, ergOf(X, Z))
end
T.macroWarp, T.ergMask, T.regMask = macroWarp, ergMask, regMask

-- 底子：盆地里就是 PLAIN；出了体素那一块慢慢抬起来一点（北边一路往上），大尺度的缓起伏
local function baseLevel(x, z, cd)
  local f = smooth(0, 7000, cd)
  if f <= 0 then return PLAIN end
  return PLAIN + f * (24 + 0.00042 * max(0, -z - 16000) + 15 * noise(x / 17000, z / 17000, 81.3) + 6 * noise(x / 5200, z / 5200, 82.4))
end

---------------------------------------------------------------- 沙丘（风往西南吹：东北信风）
local WX, WZ = -0.7071, 0.7071
-- 新月形 / 横向沙丘：相位顺着风走——迎风坡缓（七成）、背风坡陡（三成，滑落面）；每道沙丘顺着脊一段段高低（像连在一起的新月）
local function crescent(x, z, lam, seed)
  local along = x * WX + z * WZ
  local across = -x * WZ + z * WX
  local ph = along / lam + 0.55 * noise(across / (lam * 3.1), along / (lam * 6), seed) + 0.16 * noise(x / (lam * 0.9), z / (lam * 0.9), seed + 1.7)
  local fl = floor(ph)
  local t = ph - fl
  local y
  -- 迎风坡缓（九成）、背风坡陡（一成：滑落面三十来度），脊尖
  if t < 0.89 then
    y = smooth(0, 0.89, t) ^ 1.15
  else
    y = 1 - ((t - 0.89) / 0.11) ^ 0.8
  end
  -- 一道道沙丘顺着脊一段段高低（像连在一起的新月）；小沙丘（几百格）连成片的波纹，不断成一个个圆包（盲评：像泡泡纸）
  local seg
  if lam < 700 then
    seg = clamp(0.82 + 0.3 * noise(across / (lam * 2.2), fl * 0.37, seed + 4.4), 0.5, 1)
  else
    seg = clamp(0.62 + 0.6 * noise(across / (lam * 1.3), fl * 0.37, seed + 4.4), 0.2, 1)
  end
  return (y ^ 1.25) * seg
end
-- 纵向沙垄（顺着风的长脊，两边对称、脊尖）
local function seif(x, z, lam, seed)
  local along = x * WX + z * WZ
  local across = -x * WZ + z * WX
  local ph = across / lam + 0.45 * noise(along / (lam * 4), across / (lam * 4), seed) + 0.12 * noise(x / (lam * 0.7), z / (lam * 0.7), seed + 2)
  local fl = floor(ph)
  local t = ph - fl
  local y = smooth(0, 1, 1 - abs(2 * t - 1)) ^ 1.6
  return y * (0.55 + 0.45 * noise(along / (lam * 5), fl * 0.53, seed + 3))
end
-- 星状沙山：抖动的格点上一座座金字塔，三个方向伸出脊
local function star(x, z, lam, seed)
  local gx, gz = floor(x / lam), floor(z / lam)
  local best, bx, bz = 1e18, 0, 0
  for i = gx - 1, gx + 1 do
    for k = gz - 1, gz + 1 do
      local px = (i + 0.05 + 0.9 * rnd(i, k, 11)) * lam
      local pz = (k + 0.05 + 0.9 * rnd(i, k, 12)) * lam
      local d = (x - px) ^ 2 + (z - pz) ^ 2
      if d < best then best, bx, bz = d, px, pz end
    end
  end
  local env = 1 - smooth(0, 0.62 * lam, sqrt(best))
  if env <= 0 then return 0 end
  local arms = 0
  local ang = atan2(z - bz, x - bx)
  for i = 0, 2 do
    local w = abs(cos((ang - i * 2.094 - seed) * 1.5))
    arms += w ^ 6
  end
  return env ^ 1.6 * (0.62 + 0.38 * min(1, arms))
end
-- 沙面的起伏（不算台地、火山）：kv 0 是交战的谷里（沙丘矮，车开得过、车体能藏）
T.duneFns = { crescent = crescent, seif = seif, star = star }   -- 测试用（tools/mock/hoggarband.lua 量各层沙丘的平均高）

-- 带限（用户 12-01「把远景做到以假乱真」）：远处地形（HoggarFar）的格子比这层沙丘的波长还粗时，按格子去取会一会儿取到峰、
--   一会儿取到谷——远看一道道斜纹、摩尔纹（混叠），粗圈按五点取最高还把它放大，三角面之间明暗乱跳，就是「一块块」的假。
--   这里按「波长 / 采样间距」平滑地淡出：三倍多照原样，两倍以下换成这一层的平均高（tools/mock/hoggarband.lua 量的：
--   新月形小的 0.348、几百格以上的 0.262，纵向沙垄 0.227，星状沙山 0.188；噪声那层平均 0）——平均高不变，远处整体不会抬高、压低。
--   坦克战场的体素、Map.height（撞地、寻路）采样间距只有几格，比值远大于三倍，完全不变
local function band(lam, lod) if not lod or lod <= 0 then return 1 end return smooth(2, 3.2, lam / lod) end
local function cres(x, z, lam, seed, lod)
  local f = band(lam, lod)
  local mu = (lam < 700) and 0.348 or 0.262
  if f >= 1 then return crescent(x, z, lam, seed) end
  if f <= 0 then return mu end
  return mu + f * (crescent(x, z, lam, seed) - mu)
end
local function seifB(x, z, lam, seed, lod)
  local f = band(lam, lod)
  if f >= 1 then return seif(x, z, lam, seed) end
  if f <= 0 then return 0.227 end
  return 0.227 + f * (seif(x, z, lam, seed) - 0.227)
end
local function starB(x, z, lam, seed, lod)
  local f = band(lam, lod)
  if f >= 1 then return star(x, z, lam, seed) end
  if f <= 0 then return 0.188 end
  return 0.188 + f * (star(x, z, lam, seed) - 0.188)
end

-- 12-01 夜（用户发了一张沙丘海的照片：「多弄点凹凸不平的丘想这样」）：坦克宽谷外面的沙地原来只有十来格高的缓起伏（最大的一层 28 格、
--   四百多米一道），从天上看一马平川。谷外面三层沙丘都加高：一百多米一道的 10 → 16 格、两百多米一道的 10 → 38 格、四百多米一道的 28 → 72 格
--   （二十多米高的沙丘，背风坡十几二十度），再加一层一公里半的大起伏；谷里（坦克开的地方）只高一点点（5 / 6 / 8 → 6 / 8 / 12 格）：
--   车照样开得过、车体藏得住，房子、路不会被埋
local function duneH(x, z, vd, erg, reg, X, Z, lod)
  local kv = smooth(0.86, 1.06, vd)
  local mod = 0.55 + 0.45 * noise(x / 6000, z / 6000, 9.9)
  local a1 = (6 + 10 * kv) * (1 - 0.85 * reg)
  local a2 = (12 + 60 * kv) * (1 - reg) * mod
  local h = 0
  if lod < 160 then h += a1 * (cres(x, z, 330, 1.1, lod) - 0.3) end
  if lod < 300 then h += (8 + 30 * kv) * (1 - reg) * (cres(x, z, 640, 1.6, lod) - 0.3) * (0.4 + 0.6 * mod) end
  h += a2 * (cres(x, z, 1250, 2.2, lod) - 0.35)
  h += (5 + 24 * kv) * noise(x / 4300, z / 4300, 5.5) * band(4300, lod)
  -- 沙海边上：一片片新月形沙丘往盆地里爬
  local edge = erg * (1 - erg) * 4
  if edge > 0.02 then h += 26 * edge * cres(x, z, 560, 6.1, lod) * smooth(-0.1, 0.4, noise(x / 2600, z / 2600, 6.2)) end
  if erg > 0.01 then
    local wStar = smooth(0.05, 0.45, noise(X / 26000, Z / 26000, 7.1)) * smooth(0.55, 0.95, erg)
    local wSeif = smooth(0.0, 0.4, noise(X / 22000, Z / 22000, 8.2)) * (1 - wStar)
    local wCres = max(0, 1 - wStar - wSeif)
    local A = 400 * erg * (0.62 + 0.38 * noise(x / 21000, z / 21000, 6.6))
    local big = 0
    if wCres > 0 then big += wCres * cres(x, z, 2300, 3.3, lod) end
    if wSeif > 0 then big += wSeif * 0.8 * seifB(x, z, 1700, 3.9, lod) end
    if wStar > 0 then big += wStar * 1.25 * starB(x, z, 3600, 4.4, lod) end
    h += A * big
    if lod < 200 then h += 30 * erg * (cres(x, z, 420, 7.7, lod) - 0.3) end
  end
  return h
end

---------------------------------------------------------------- 西边：塔西利砂岩台地（从北到南的大断崖；东边是盆地，西边是台地）
-- 两头一直延到 ±17 万格（交战区 ±88000 最边上往外看也是连着的断崖，不是到了图边就成了一级级台阶）
local ESC = polyNew({
  { -21000, -172000 }, { -15500, -150000 }, { -19500, -128000 }, { -14800, -110000 },
  { -16500, -95000 }, { -15000, -74000 }, { -19500, -61000 }, { -14500, -47000 }, { -11800, -35000 }, { -14200, -24000 },
  { -12600, -15000 }, { -15400, -5200 }, { -13800, 4800 }, { -16800, 14000 }, { -14600, 23500 }, { -19800, 33000 },
  { -24500, 44000 }, { -22600, 55000 }, { -29000, 66000 }, { -34500, 79000 }, { -38000, 95000 },
  { -36500, 112000 }, { -41500, 130000 }, { -39000, 150000 }, { -44000, 172000 },
}, 2048, 5400)
T.ESC = ESC
local ESIDE = {}
local function escSideFar(x, z)
  local gx, gz = floor(x / 4096), floor(z / 4096)
  local key = gx * 65536 + gz
  local v = ESIDE[key]
  if v == nil then
    local cx, cz = (gx + 0.5) * 4096, (gz + 0.5) * 4096
    local best, side = 1e18, 1
    for _, sg in ipairs(ESC.segs) do
      local t = clamp(((cx - sg[1]) * sg[3] + (cz - sg[2]) * sg[4]) / sg[5], 0, 1)
      local px, pz = sg[1] + sg[3] * t - cx, sg[2] + sg[4] * t - cz
      local d = px * px + pz * pz
      if d < best then
        best = d
        side = (sg[3] * (cz - sg[2]) - sg[4] * (cx - sg[1]) > 0) and 1 or -1
      end
    end
    v = side
    ESIDE[key] = v
  end
  return v
end
-- 带符号的距离：正的在台地上（离断崖 4400 格以外按 ±6000 算）
local function escS(x, z)
  local d, _, side = polyNear(ESC, x, z)
  if d then return d * side end
  return escSideFar(x, z) * 6000
end
T.escS = escS
local PLAT = 360
local function plateauTop(x, z)
  return PLAIN + PLAT + 120 * smooth(-16000, -60000, x) + 24 * noise(x / 5400, z / 5400, 3.1) + 9 * noise(x / 1350, z / 1350, 4.7)
    + 58 * noise(x / 2600, z / 2600, 3.7) + 22 * noise(x / 820, z / 820, 3.8)
end
T.plateauTop = plateauTop
-- 切进台地的大峡谷（从崖口往西）
local CANYONS = {}
for _, c in ipairs({
  { { { -14400, -24200 }, { -18800, -25600 }, { -23800, -23400 }, { -30000, -26500 }, { -37000, -24000 } }, 320 },
  { { { -15200, -5300 }, { -19500, -3800 }, { -24500, -6800 }, { -29500, -4200 } }, 250 },
  { { { -16500, 13900 }, { -21000, 15200 }, { -26500, 12500 } }, 270 },
  { { { -19600, 32900 }, { -24000, 30500 }, { -30500, 33500 }, { -38000, 31000 } }, 330 },
  { { { -14700, -47300 }, { -20500, -49500 }, { -27000, -47000 } }, 230 },
  { { { -22900, 55300 }, { -28500, 57500 }, { -34500, 54500 } }, 270 },
  { { { -12200, -35100 }, { -17000, -37500 }, { -21500, -35800 } }, 210 },
  { { { -14100, 4600 }, { -18000, 7200 } }, 190 },
}) do
  local Q = polyNew(spline(c[1], 300), 1024, c[2] + 600)
  Q.w = c[2]
  table.insert(CANYONS, Q)
end
local function canyonNear(x, z)
  local bd, ba, bQ, bv = nil, 0, nil, 1e18
  for _, Q in ipairs(CANYONS) do
    local d, a = polyNear(Q, x, z)
    if d then
      local v = d - Q.w * (1 - 0.5 * a / Q.L)
      if v < bv then bd, ba, bQ, bv = d, a, Q, v end
    end
  end
  return bd, ba, bQ
end
-- 台地顶上的峡谷迷宫（塔西利那种：一条条窄峡谷弯来弯去、彼此连着，谷底是沙）：两层脊形噪声的「谷线」，坐标扭过
local function mazeDepth(x, z, lod)
  if lod >= 260 then return 0 end
  local wx = 520 * noise(x / 2300, z / 2300, 121.1)
  local wz = 520 * noise(x / 2300, z / 2300, 122.2)
  local c1 = 1 - abs(noise((x + wx) / 2100, (z + wz) / 2100, 123.3))
  local d = 150 * smooth(0.88, 0.975, c1)
  if lod < 90 then
    local c2 = 1 - abs(noise((x + wx * 0.6) / 760, (z + wz * 0.6) / 760, 124.4))
    d = max(d, 70 * smooth(0.9, 0.98, c2) * smooth(-0.2, 0.3, noise(x / 3000, z / 3000, 125.5)))
  end
  return d
end
-- 崖前孤立的方山（「见证山」）：沿着断崖往东 900～3700 格一座座
local BUTTES = {}
local BUG, BUGC = {}, 2048
do
  local s = 9917
  local function R() s = (s * 48271) % 2147483647 return s / 2147483647 end
  for _, sg in ipairs(ESC.segs) do
    local L = sg[7]
    local n = floor(L / 2600) + 1
    for q = 1, n do
      local keep = R() < 0.85
      local t = (q - 0.5 + (R() - 0.5) * 0.6) / n
      local off, r, asp, ang, drop = 900 + R() * 2800, 240 + R() * 560, 1 + R() * 0.7, R() * PI, R() * 80
      if keep then
        local px, pz = sg[1] + sg[3] * t, sg[2] + sg[4] * t
        local ex, ez = sg[4] / L, -sg[3] / L   -- 断崖的东边（顺着折线往南走的右手）
        local B = { x = px + ex * off, z = pz + ez * off, ra = r * asp, rb = r, c = cos(ang), s = sin(ang), sd = R() * 100 }
        B.top = plateauTop(B.x, B.z) - drop
        local rr = r * asp * 1.9
        B.bb = rr * rr
        if coreDist(B.x, B.z) > rr + 1500 then
          table.insert(BUTTES, B)
          for gx = floor((B.x - rr) / BUGC), floor((B.x + rr) / BUGC) do
            for gz = floor((B.z - rr) / BUGC), floor((B.z + rr) / BUGC) do
              local key = gx * 65536 + gz
              BUG[key] = BUG[key] or {}
              table.insert(BUG[key], B)
            end
          end
        end
      end
    end
  end
end
T.BUTTES = BUTTES

---------------------------------------------------------------- 北边：阿塔科尔火山高原（玄武岩穹窿 + 放射状的深谷 + 熔岩台阶）
local MC = { x = 6000, z = -60000, rx = 34000, rz = 27000, h = 2300 }   -- 12-01：1550 → 2300（原来整个高原只高五百多米、铺二十多公里，远看是一张平饼）
T.MASSIF = MC
-- 比底子高多少、离中心多远（归一）、谷（0 脊 ～ 1 谷底）
local function massifH(x, z)
  local u, v = (x - MC.x) / MC.rx, (z - MC.z) / MC.rz
  if u * u + v * v > 2.4 then return 0, 9, 0 end
  local wx = 0.24 * noise(x / 16000, z / 16000, 11.1) + 0.09 * noise(x / 5200, z / 5200, 13.3)
  local wz = 0.24 * noise(x / 16000, z / 16000, 12.2) + 0.09 * noise(x / 5200, z / 5200, 14.4)
  local r = sqrt((u + wx) ^ 2 + (v + wz) ^ 2)
  if r >= 1 then return 0, r, 0 end
  local dome = (1 - r * r) ^ 1.15
  -- 放射状的谷（火山穹窿的水往四面八方流下来）：22 条大谷从中间往外，越往外越宽、越深；外半圈再分出 60 条小沟；谷线弯弯曲曲
  local th = atan2(v + wz, u + wx)
  local s1 = th * 22 / (2 * PI) + 0.22 * noise(r * 3.1, th * 2.3, 25.1) + 0.07 * noise(r * 9.7, th * 6.1, 26.2)
  local f1 = abs(s1 - floor(s1 + 0.5))   -- 0 在谷线上，0.5 在两条谷中间的脊上
  local w1 = 0.05 + 0.1 * r
  local v1 = (1 - smooth(0, w1, f1)) * smooth(0.08, 0.35, r)
  local s2 = th * 60 / (2 * PI) + 0.3 * noise(r * 5.3, th * 4.1, 27.3) + 0.1 * noise(r * 14.9, th * 9.7, 28.4)
  local f2 = abs(s2 - floor(s2 + 0.5))
  local v2 = (1 - smooth(0, 0.07 + 0.08 * r, f2)) * smooth(0.35, 0.6, r)
  local val = max(v1, v2 * 0.6)
  local n3 = abs(noise(x / 900, z / 900, 27.9))
  local rid = (1 - val) * (0.85 + 0.15 * n3) * (0.8 + 0.2 * smooth(0, 0.5, f1))
  -- 山脊（ridged 噪声：尖的脊、宽的谷）：一道道锯齿一样的山梁，不是一张平饼（原来整个高原平均坡度两三度，远看像一摊黑油）
  local rg, ra, rf, rw = 0, 1, 1 / 6400, 0
  for o = 1, 4 do
    local nn = 1 - abs(noise(x * rf, z * rf, 40.3 + o * 1.37))
    rg += ra * nn * nn
    rw += ra
    ra *= 0.5
    rf *= 2.07
  end
  rg /= rw
  local e = MC.h * dome * (0.2 + 0.8 * rid) * (0.42 + 0.78 * rg)
  -- 熔岩台阶（淡一点：原来一层层平台太规整）
  local st = 70
  local q = e / st
  local fq = q - floor(q)
  e = lerp(e, (floor(q) + smooth(0.3, 0.75, fq)) * st, 0.22 * smooth(0.12, 0.4, dome))
  return e, r, val
end

-- 火山颈（phonolite：平地上拔起来的岩柱，柱状节理一条条竖棱）：{ x, z, 半径, 高（比脚下高多少）, 竖棱几条 }
local PLUGS = {}
local PG, PGC = {}, 2048
for _, p in ipairs({
  { -2000, -55000, 300, 1500, 11 }, { 9500, -66000, 520, 900, 7 }, { -5200, -50500, 160, 620, 9 }, { -4300, -51800, 120, 520, 8 },
  { -6400, -49200, 140, 700, 9 }, { -3600, -49500, 100, 420, 7 }, { 4200, -52000, 220, 980, 10 }, { 6800, -49500, 160, 760, 9 },
  { 11200, -53500, 240, 1100, 10 }, { 14500, -58500, 180, 820, 9 }, { 2000, -62500, 260, 1250, 11 }, { -8500, -60000, 200, 900, 9 },
  { 17000, -64500, 150, 700, 8 }, { 12000, -72000, 230, 1000, 10 }, { 4000, -74000, 170, 760, 9 }, { -4000, -70000, 210, 980, 10 },
  { 21000, -55000, 130, 540, 8 }, { -12000, -54000, 160, 640, 9 }, { 8000, -43000, 150, 620, 9 }, { 0, -45000, 120, 480, 8 },
  { 3800, -30500, 200, 820, 10 }, { -6500, -26500, 140, 560, 9 }, { 12500, -27000, 170, 680, 9 }, { -8000, 30000, 160, 520, 9 },
  { 26000, 62000, 200, 640, 9 }, { 30000, -40000, 180, 600, 8 }, { -26000, -76000, 170, 700, 9 },
}) do
  local Pl = { x = p[1], z = p[2], r = p[3] * 1.6, h = p[4] * 1.25, nf = p[5], ph = rnd(p[1] // 7, p[2] // 7, 5) * 6.28, sd = rnd(p[1] // 3, p[2] // 3, 9) * 100 }
  Pl.rt = Pl.r * 4.2
  table.insert(PLUGS, Pl)
  for gx = floor((Pl.x - Pl.rt) / PGC), floor((Pl.x + Pl.rt) / PGC) do
    for gz = floor((Pl.z - Pl.rt) / PGC), floor((Pl.z + Pl.rt) / PGC) do
      local key = gx * 65536 + gz
      PG[key] = PG[key] or {}
      table.insert(PG[key], Pl)
    end
  end
end
T.PLUGS = PLUGS
-- 这一点的火山颈比脚下高多少（没有 nil），第二个返回：在岩柱上（不是碎石坡）
local function plugAt(x, z)
  local l = PG[floor(x / PGC) * 65536 + floor(z / PGC)]
  if not l then return nil end
  local best, col = nil, false
  for n = 1, #l do
    local Pl = l[n]
    local dx, dz = x - Pl.x, z - Pl.z
    local d2 = dx * dx + dz * dz
    if d2 < Pl.rt * Pl.rt then
      local d = sqrt(d2)
      local ang = atan2(dz, dx)
      local R = Pl.r * (1 + 0.07 * cos(Pl.nf * ang + Pl.ph) + 0.05 * noise(cos(ang) * 1.8 + Pl.sd, sin(ang) * 1.8, Pl.sd))
      local h = 0
      local onCol = false
      if d < R then
        local t = d / R
        h = Pl.h * (1 - t ^ 3.2) ^ 0.42 * (1 - 0.12 * t) * (1 + 0.05 * noise(dx / 90, dz / 90, Pl.sd + 3))
        onCol = true
      end
      local tal = Pl.h * 0.34 * (1 - smooth(R * 0.75, Pl.rt, d)) ^ 1.5
      if tal > h then h, onCol = tal, false end
      if not best or h > best then best, col = h, onCol end
    end
  end
  return best, col
end

---------------------------------------------------------------- 南边：盐沼（不规则的一片，边上一圈湿泥、几个小沙岛）
local SEB = { x = 16500, z = 52000, rx = 7600, rz = 5200 }
T.SEBKHA = SEB
local function sebkhaK(x, z)
  local u, v = (x - SEB.x) / SEB.rx, (z - SEB.z) / SEB.rz
  local q = u * u + v * v
  if q > 3.4 then return 0, 9 end
  local r = sqrt(q) + 0.34 * noise(x / 5200, z / 5200, 41.1) + 0.14 * noise(x / 1800, z / 1800, 45.5) + 0.06 * noise(x / 600, z / 600, 42.2) + 0.03 * noise(x / 200, z / 200, 43.3)
  return 1 - smooth(0.9, 1.06, r), r
end

---------------------------------------------------------------- 干河（wadi）：从北边火山高原下来，穿过坦克盆地（路、桥、房子照它摆），流进南边的盐沼；五条支流
--   主河在体素那一块里：河床半宽 70、两岸坡 70、比两边低 7（出了那一块宽、深一点）；弯：控制点连成平滑曲线、沿法向左右摆
local MAINPTS = {
  { 3500, -44000 }, { -1500, -37500 }, { -6200, -30500 }, { -10200, -22500 }, { -12800, -14500 }, { -12288, -6800 }, { -7600, -5300 },
  { -4300, -3600 }, { -2400, -1700 }, { -900, -420 }, { 250, 520 }, { 1500, 1900 }, { 3000, 3300 }, { 5200, 4700 }, { 8200, 6100 },
  { 12288, 7600 }, { 17500, 12500 }, { 22000, 21500 }, { 23500, 31000 }, { 20000, 41000 }, { 16500, 48500 },
}
local RIVER_W, RIVER_BANK, RIVER_D = 70, 70, 7
T.RIVER_W, T.RIVER_BANK, T.RIVER_D = RIVER_W, RIVER_BANK, RIVER_D
local MEANDER_A, MEANDER_L = 430, 2300
local RPTS = {}
do
  local base = spline(MAINPTS, 60)
  local acc = 0
  for i = 1, #base do
    if i > 1 then acc += sqrt((base[i][1] - base[i - 1][1]) ^ 2 + (base[i][2] - base[i - 1][2]) ^ 2) end
    local a2, b2 = base[max(1, i - 1)], base[min(#base, i + 1)]
    local tx, tz = b2[1] - a2[1], b2[2] - a2[2]
    local tl = max(sqrt(tx * tx + tz * tz), 1e-6)
    local dc = sqrt(base[i][1] ^ 2 + base[i][2] ^ 2)
    local amp = MEANDER_A * (0.62 + 0.38 * noise(acc / 3100, 4.2, 0.7) * 2)
    local off = amp * sin(acc / MEANDER_L * 2 * PI + 0.6 + 1.2 * noise(acc / 2700, 8.8, 0.3)) * smooth(350, 1300, dc)
    RPTS[i] = { base[i][1] - tz / tl * off, base[i][2] + tx / tl * off }
  end
end
T.RIVER_PTS = RPTS
local MAIN = polyNew(RPTS, 256, 1100)
T.MAIN = MAIN
local function riverNear(x, z)
  local d, s, side = polyNear(MAIN, x, z)
  if not d then return 1e4, 0, 1 end
  return d, s, side
end
T.riverNear = riverNear
local TRIBS = {}
for _, t in ipairs({
  { { { -14400, -24200 }, { -12200, -21600 }, { -10600, -20800 } }, 46 },
  { { { 17000, -40000 }, { 11500, -33000 }, { 4500, -31500 }, { -3400, -34600 } }, 52 },
  { { { -26000, 47000 }, { -14000, 50500 }, { -2000, 53500 }, { 9000, 53000 } }, 58 },
  { { { -19600, 32900 }, { -11000, 34500 }, { 2000, 36500 }, { 14000, 40500 }, { 20200, 40600 } }, 54 },
  { { { -8000, -58000 }, { -9500, -46000 }, { -8800, -36000 }, { -6400, -30900 } }, 50 },
}) do
  local Q = polyNew(spline(t[1], 120), 512, 700)
  Q.w = t[2]
  table.insert(TRIBS, Q)
end
T.TRIBS = TRIBS
-- 离最近的干河多远：返回 距离、河床半宽、两岸坡宽、比两边低多少（没有：nil）
local function wadiNear(x, z, cd)
  local d = riverNear(x, z)
  local best, bw, bb, bdep = nil, 0, 0, 0
  if d < 1e4 then
    local out = smooth(0, 4000, cd)
    best, bw, bb, bdep = d, RIVER_W + 45 * out, RIVER_BANK + 90 * out, RIVER_D + 5 * out
  end
  for _, Q in ipairs(TRIBS) do
    local dt = polyNear(Q, x, z)
    if dt and (not best or dt - Q.w < best - bw) then best, bw, bb, bdep = dt, Q.w, 80, 6 end
  end
  return best, bw, bb, bdep
end

---------------------------------------------------------------- 岩石：每种一张抖动的格子，一格几块（有没有、多大、朝哪按格子号查随机数；按这一带的密度）
--   格子不小于一块石头能伸出去的距离 ÷ 1.12（查 3 × 3 格就够，石头不会被格子边切掉）
--   排除（MapHoggar 给：路、基地、据点、村子）：T.setExclusion(f)，f(x, z) → 0～1（乘在体素那一块里的岩石密度上）
local EXCL = nil
local CACHE, nCache = {}, 0   -- 岩石格子的缓存（每种岩石一格一项）
function T.setExclusion(f)
  EXCL = f
  table.clear(CACHE)
  nCache = 0
end
-- 节理的方向：一大片一个方向（缓缓地变）
local function jointAng(x, z) return 0.6 + 0.9 * noise(x / 14000, z / 14000, 91.1) end
-- 石头城：一片一片（几百米到两三公里），片和片之间是开阔的沙地；越往西（台地脚下）越密
local function cluster(x, z)
  local n = noise(x / 3800, z / 3800, 31.3) + 0.42 * noise(x / 1450, z / 1450, 32.7)
  n += 0.26 * smooth(-2200, -9000, x)
  return smooth(-0.12, 0.32, n)
end
T.cluster = cluster
local sampleNoRock   -- 下面定义（岩石脚下的地面：不算岩石）

local DOME = {
  name = "dome", cell = 300, per = 6, seed = 101, rmin = 18, rmax = 82, h0 = 0.5, h1 = 1.15, p = 2.4, q = 0.4, bury = 0.12, crack = 1, apron = 0.16,
}
function DOME.dens(x, z, cd, vd)
  local X, Z = macroWarp(x, z)
  local erg = ergOf(X, Z)
  local reg = regOf(X, Z, erg)
  local _, mr = massifH(x, z)
  if mr < 1 then return 0 end
  local se = escS(x, z)
  local k = (1 - 0.88 * erg) * (1 - 0.6 * reg)
  if se > 250 then k *= 0.3 end
  local d = (0.025 + 0.72 * cluster(x, z)) * k
  if cd <= 0 then
    -- 交战的谷里少一些（有开阔的沙地对射）；谷边一圈石头城（谷的边界是一道天然的屏障，不是空地上一堵看不见的墙）
    local rim = smooth(0.9, 1.0, vd) * (1 - smooth(1.05, 1.14, vd))   -- 体素那一块的边上 valleyD ≥ 1.16：这之前收完（接得上外面）
    d = d * (0.55 + 0.45 * smooth(0.86, 1.04, vd)) + 0.55 * rim
    if EXCL then d *= EXCL(x, z) end
  end
  return d
end
local TOWER = {   -- 台地上的石林：高矮、胖瘦、顶的圆尖每根都不一样（vary：每块石头的 p、q 各自浮动多少）
  name = "tower", cell = 130, per = 3, seed = 211, rmin = 11, rmax = 34, h0 = 0.9, h1 = 3.6, p = 4.0, q = 0.22, bury = 0.04, crack = 1, apron = 0.1, vary = 0.6,
}
function TOWER.dens(x, z, cd, vd)
  if cd <= 0 then return 0 end
  local se = escS(x, z)
  if se < 300 then return 0 end
  local band = smooth(-0.2, 0.25, noise(x / 2600, z / 2600, 71.7) + 0.3 * noise(x / 900, z / 900, 72.9))
  return (0.06 + 0.6 * band) * smooth(300, 900, se)
end
local INSEL = {   -- 岛山（bornhardt）：边陡、顶圆，高是宽的两三成；表面一层层剥落的砂岩、两组节理裂缝
  name = "insel", cell = 2600, per = 1, seed = 307, rmin = 220, rmax = 640, h0 = 0.42, h1 = 0.85, p = 3.2, q = 0.5, bury = 0.05, crack = 0.6, apron = 0.1,
}
function INSEL.dens(x, z, cd, vd)
  if cd < 2500 then return 0 end
  if sebkhaK(x, z) > 0 then return 0 end
  local X, Z = macroWarp(x, z)
  local erg = ergOf(X, Z)
  local reg = regOf(X, Z, erg)
  return 0.34 * reg + 0.05 * (1 - erg)
end
local BOULD = {   -- 落石、散石：棱角多一点（轮廓的起伏大），矮一点；一半是深色的（沙漆），一半是砂岩
  name = "boulder", cell = 44, per = 1, seed = 401, rmin = 6, rmax = 12, h0 = 0.42, h1 = 0.82, p = 2.6, q = 0.45, bury = 0.18, crack = 0.5, rough = 0.34,
}
function BOULD.dens(x, z, cd, vd)
  local erg = ergMask(x, z)
  local d = (0.004 + 0.16 * cluster(x, z) ^ 1.5) * (1 - erg)
  local se = escS(x, z)
  if se > -700 and se < 0 then d += 0.35 end   -- 断崖脚下的落石
  if cd <= 0 and EXCL then d *= EXCL(x, z) end
  return d
end
local NEB = {
  name = "nebkha", cell = 64, per = 1, seed = 503, rmin = 5, rmax = 18, h0 = 0.14, h1 = 0.4, p = 2.0, q = 0.9, bury = 0, crack = 0, sand = true, vary = 0.5,
}
function NEB.dens(x, z, cd, vd)
  local erg = ergMask(x, z)
  if erg > 0.6 then return 0 end
  local wd = riverNear(x, z)
  -- 小沙包只在干河两岸成片（有点水、长过灌木的地方），别处零零星星（12-01 盲评：一片同样大小的圆包，像泡泡纸）
  local d = 0.015 + 0.3 * (1 - smooth(150, 900, wd)) * (0.4 + 0.6 * smooth(-0.2, 0.4, noise(x / 700, z / 700, 504.4))) + 0.03 * regMask(x, z)
  if cd <= 0 and EXCL then d *= EXCL(x, z) end
  return d * (1 - erg)
end
local STY = { TOWER, INSEL, BOULD, NEB }
T.STYLES = STY
local RK_TOWER, RK_INSEL, RK_BOULD, RK_FIELD = 1, 2, 3, 9
T.RK = { tower = 1, insel = 2, boulder = 3, nebkha = 4, field = 9 }

local function cellKey(si, i, k) return (si * 1048576 + (i + 524288)) * 1048576 + (k + 524288) end
-- 一格里的石头（没有：false）。每块：格子里抖动的位置、大小、长宽比、朝向（顺着这一片的节理）、高、脚下的地面
local function rockCell(S, si, i, k)
  local key = cellKey(si, i, k)
  local c = CACHE[key]
  if c ~= nil then return c end
  c = false
  local C = S.cell
  for slot = 0, S.per - 1 do
    local sd = S.seed + slot * 16
    local x = (i + 0.12 + 0.76 * rnd(i, k, sd)) * C
    local z = (k + 0.12 + 0.76 * rnd(i, k, sd + 1)) * C
    local cd = coreDist(x, z)
    local vd = (cd <= 0) and valleyD(x, z) or 9
    local d = S.dens(x, z, cd, vd)
    if d > 0 and rnd(i, k, sd + 2) < d then
      local r3, r4, r5, r6, r7 = rnd(i, k, sd + 3), rnd(i, k, sd + 4), rnd(i, k, sd + 5), rnd(i, k, sd + 6), rnd(i, k, sd + 7)
      local R = S.rmin + (S.rmax - S.rmin) * r3 ^ 1.6
      local asp = 1 + 1.1 * r4
      local ja = jointAng(x, z)
      local ang = ja + (r5 - 0.5) * 0.5
      local H = R * (S.h0 + (S.h1 - S.h0) * r6)
      local g = sampleNoRock(x, z)
      local ra = R * asp
      local reach = ra * max(S.apron and 1.8 or 1.3, 1 / (0.94 - (S.rough or 0.17)) + 0.05) + 4
      c = c or {}
      table.insert(c, {
        x = x, z = z, ra = ra, rb = R, c = cos(ang), s = sin(ang), h = H, base = g - H * S.bury, sd = r7 * 97 + si * 13 + slot * 3.7,
        bb = reach * reach, wf = max(14, R * 0.6), jc = cos(ja), js = sin(ja), j1 = max(18, R * (0.42 + 0.3 * r4)), j2 = max(18, R * (0.5 + 0.3 * r5)),
        cw = clamp(R * 0.07, 3.2, 7), cd = H * (0.16 + 0.14 * r6), ox = r6 * 400, oz = r7 * 400,
        p = S.p * (1 + (S.vary or 0.25) * (rnd(i, k, sd + 8) - 0.5) * 2), q = S.q * (1 + (S.vary or 0.25) * (rnd(i, k, sd + 9) - 0.5) * 2),
      })
    end
  end
  CACHE[key] = c
  nCache += 1
  if nCache > 160000 then
    table.clear(CACHE)
    nCache = 0
  end
  return c
end
-- 裂缝：两组垂直的节理（这一片的方向），线的位置每块石头错开；顶上深、往下浅
local function crackDepth(R, x, z, hr)
  local dx, dz = x - R.x + R.ox, z - R.z + R.oz
  local u = dx * R.jc + dz * R.js + 5 * noise(x / 33, z / 33, R.sd + 7.7)
  local v = -dx * R.js + dz * R.jc + 5 * noise(x / 33, z / 33, R.sd + 9.1)
  local fu = u / R.j1
  fu = abs(fu - floor(fu + 0.5)) * R.j1
  local fv = v / R.j2
  fv = abs(fv - floor(fv + 0.5)) * R.j2
  local w = R.cw
  local c = max(1 - smooth(0, w, fu), 0.85 * (1 - smooth(0, w, fv)))
  if c <= 0 then return 0 end
  return c * R.cd * (0.3 + 0.7 * hr / R.h)
end
-- 石头城（成片的砂岩丘，像撒哈拉的「岩石之城」）：一张扭过的三层噪声，超过门槛的地方就是岩石——轮廓弯弯曲曲、一片片连成大岩体，
--   中间是沙道；高度按门槛往上的那一截走：边上陡、顶上圆而平（风化的穹顶）；整片的高低一大块一大块地变（有的高大、有的矮）。
--   裂缝：不规则的多边形节理（Voronoi 的边，56 格一格）：一块块岩体（每块高一点低一点），缝在上面深、下面浅。外沿一圈风吹上来的沙坡
--   门槛按密度：石头城的中心几乎一半是岩石，外围零星几块；交战的谷里少（留出开阔的沙地），谷边一圈密（天然的屏障）
local JC = 56
-- 节理（12-01 盲评「裂缝像龟壳、干泥，不像岩石」）：两组直的缝（这一片的方向），第二组一排排错开（砖缝那样，不是棋盘）；
--   块的边是圆的（缝口宽、往里收：一块块分开的圆石），每块高一点低一点、歪一点，偶尔一块整个落掉了（缺口）
local function joints(x, z, J, H, seed)
  local ja = jointAng(x, z)
  local c, s = cos(ja), sin(ja)
  local wig = 0.14 * J
  local u = x * c + z * s + wig * noise(x / (J * 2.7), z / (J * 2.7), seed)
  local v = -x * s + z * c + wig * noise(x / (J * 2.7), z / (J * 2.7), seed + 1.3)
  local J2 = J * 0.78
  local iu = floor(u / J)
  local off = rnd(iu, 7, seed + 2) * J2
  local iv = floor((v + off) / J2)
  local fu = u / J - iu
  local fv = (v + off) / J2 - iv
  local du = min(fu, 1 - fu) * J
  local dv = min(fv, 1 - fv) * J2
  local rb = rnd(iu, iv, seed + 3)
  local step = (rb - 0.5) * 0.3 * H
  local tilt = (rnd(iu, iv, seed + 4) - 0.5) * 0.26 * H * (fu - 0.5) * 2
  if rb < 0.06 then step -= 0.55 * H end   -- 落掉的一块
  local round = J * (0.15 + 0.12 * rnd(iu, iv, seed + 5))
  local e = 1 - smooth(0, round, min(du, dv))
  local cr = H * (0.28 + 0.22 * rb) * e ^ 1.6
  return step + tilt - cr, cr
end
---------------------------------------------------------------- 交战区里的起伏（12-01「坦克交战区做到6km x6km」：六公里见方一整片平沙地没法打）
--   · 一道道东西向的矮梁（隔 2050 格上下一道，约七百米；高 26～56 格，宽四五百格，两边缓坡五到十度），梁上一段段有豁口（车从这儿过），
--     梁顶一溜岩石（石头城的密度加上去）：攻守双方一道梁一道梁地推，梁后面是反斜面（车体藏在梁后只露炮塔）
--   · 大片的缓起伏（两三公里、一公里两层，正负十几格）：远一点就有车体掩蔽的地方，不是一张平桌子
--   · 靠墙那一圈（valleyD 0.86～1.02）淡出去：墙外照原来的地形（体素那一块的边上接得上外面）
local ZR_P = 2050
local function ridgeAt(x, z)
  local zw = z + 340 * noise(x / 2600, z / 2600, 51.7) + 110 * noise(x / 820, z / 820, 52.9)
  local p = zw / ZR_P + 0.5
  local k = floor(p)
  local d = abs(p - k - 0.5) * ZR_P
  local hk = smooth(-0.3, 0.3, noise(x / 1500, k * 1.37 + 0.3, 53.3) + 0.25 * noise(x / 520, k * 2.11, 54.4))
  local w = 240 + 90 * noise(x / 1900, k * 0.71, 55.5)
  return 1 - smooth(0, w, d), hk
end
local function zoneRelief(x, z, vd)
  local fade = 1 - smooth(0.86, 1.02, vd)
  if fade <= 0 then return 0 end
  local prof, hk = ridgeAt(x, z)
  local hgt = 26 + 30 * clamp(noise(x / 3000, z / 3000, 56.6) + 0.3, 0, 1)
  local roll = 30 * noise(x / 2700, z / 2700, 57.7) + 12 * noise(x / 1150, z / 1150, 58.8)
  return fade * (hgt * hk * prof ^ 1.4 + roll)
end
T.zoneRelief = zoneRelief
-- 梁顶（0～1）：石头城的密度加在这儿
local function zoneCrest(x, z, vd)
  local fade = 1 - smooth(0.86, 1.02, vd)
  if fade <= 0 then return 0 end
  local prof, hk = ridgeAt(x, z)
  return fade * hk * smooth(0.55, 0.9, prof)
end
local function fieldDens(x, z, cd, vd, erg, reg)
  local c = cluster(x, z)
  local d = (0.03 + 0.97 * c) * (1 - 0.92 * erg) * (1 - 0.55 * reg)
  if cd <= 0 then
    local rim = smooth(0.9, 1.0, vd) * (1 - smooth(1.05, 1.14, vd))   -- 体素那一块的边上 valleyD ≥ 1.16：这之前收完（接得上外面）
    -- 交战区里：一片片石头城（比原来窄谷里多一点：六公里见方要有掩体）+ 矮梁的梁顶一溜岩石（硬掩体）
    d = d * (0.55 + 0.45 * smooth(0.86, 1.04, vd)) + 0.5 * rim + 0.5 * zoneCrest(x, z, vd)
    if EXCL then d *= EXCL(x, z) end
  end
  return d
end
local function bigDens(x, z, cd, vd, erg, reg)
  local m = smooth(-0.05, 0.4, noise(x / 7000, z / 7000, 174.4) + 0.35 * noise(x / 2600, z / 2600, 175.5))
  local d = m * (1 - 0.95 * erg) * (1 - 0.5 * reg)
  if cd <= 0 then
    d *= 0.3 + 0.7 * smooth(0.95, 1.12, vd)   -- 交战区里也有几座大鲸背岩丘（大掩体、制高点）
    if EXCL then d *= EXCL(x, z) end
  end
  return d
end
-- 大鲸背岩丘：一两百米宽、二三十到六十米高（720 格的大噪声），同样的圆顶、裂缝（缝的格子大一点）
local function bigField(x, z, lod, dB)
  if dB < 0.05 then return nil end
  local th = 0.62 - 0.5 * dB
  local wx = 160 * noise(x / 900, z / 900, 171.7)
  local wz = 160 * noise(x / 900, z / 900, 172.8)
  local X, Z = x + wx, z + wz
  local G = noise(X / 720, Z / 720, 176.6)
  if G + 0.45 < th - 0.05 then return nil end
  G += 0.38 * noise(X / 300, Z / 300, 177.7)
  if lod < 60 then G += 0.14 * noise(X / 120, Z / 120, 178.8) end
  local t = (G - th) / 0.32
  if t <= -0.2 then return nil end
  local H = 70 + 110 * smooth(-0.2, 0.4, noise(x / 2400, z / 2400, 179.9))
  if t < 0 then
    local a = 1 + t / 0.2
    return nil, H * 0.08 * a * a
  end
  local u = clamp((t - 0.05) / 0.95, 0, 1)
  local p = 0.35 * smooth(0, 0.07, t) + 0.65 * (1 - (1 - u) ^ 2.0)
  local top = H * p
  local cr = 0
  if lod < 16 then
    local dt, c2 = joints(x, z, 88, H * p ^ 0.6, 181)
    top += dt
    cr = c2
  end
  return top, 0, cr, H
end
local function rockField(x, z, lod, dens)
  -- 这一带岩石多高（0 矮 ～ 1 高）：矮的石头城稀稀拉拉几块，高大的才连成片（12-01：矮的连成一大片圆包，像泡泡纸）
  local hf = smooth(-0.25, 0.35, noise(x / 950, z / 950, 156.6))
  local th = 0.72 - 0.68 * dens * (0.35 + 0.65 * hf)
  local wx = 70 * noise(x / 320, z / 320, 151.1)
  local wz = 70 * noise(x / 320, z / 320, 152.2)
  local X, Z = x + wx, z + wz
  local F = noise(X / 260, Z / 260, 153.3)
  if F + 0.55 < th - 0.08 then return nil end
  F += 0.45 * noise(X / 110, Z / 110, 154.4)
  if lod < 40 then F += 0.18 * noise(X / 48, Z / 48, 155.5) end
  local t = (F - th) / 0.3
  if t <= -0.28 then return nil end
  local H = (22 + 70 * hf) * (0.55 + 0.45 * min(1, dens * 1.4))
  if t < 0 then
    -- 沙坡：岩脚一圈堆上来的沙
    local a = 1 + t / 0.28
    return nil, H * 0.1 * a * a
  end
  local u = clamp((t - 0.06) / 0.94, 0, 1)
  local p = 0.4 * smooth(0, 0.08, t) + 0.6 * (1 - (1 - u) ^ 2.2)
  local top = H * p
  local cr = 0
  if lod < 12 then
    local dt, c2 = joints(x, z, JC, H * p ^ 0.6, 161)
    top += dt
    cr = c2
  end
  return top, 0, cr, H
end
T.rockField = rockField

-- 这一点的岩石：最高的岩顶（没有 −1e9）、裂缝深、哪种、沙坡 / 小沙包、那块石头多高
local function rocksAt(x, z, lod)
  local best, bestCr, bestK, bestH = -1e9, 0, 0, 0
  local apron, bump = 0, 0
  for si = 1, #STY do
    local S = STY[si]
    if S.rmax * 1.6 > lod then
      local C = S.cell
      local gx, gz = floor(x / C), floor(z / C)
      local rawMax = max(S.apron and 1.8 or 1.3, 1 / (0.94 - (S.rough or 0.17)) + 0.05)   -- 轮廓的起伏能把石头往外推多少
      for i = gx - 1, gx + 1 do
        for k = gz - 1, gz + 1 do
          local list = rockCell(S, si, i, k)
          if list then
            for n = 1, #list do
              local R = list[n]
              local dx, dz = x - R.x, z - R.z
              if dx * dx + dz * dz < R.bb then
                local u = (dx * R.c + dz * R.s) / R.ra
                local v = (-dx * R.s + dz * R.c) / R.rb
                local rho = sqrt(u * u + v * v)
                if rho < rawMax then
                  rho *= 1 + (S.rough or 0.17) * noise(x / R.wf, z / R.wf, R.sd) + 0.06 * noise(x * 3 / R.wf, z * 3 / R.wf, R.sd + 1.7)
                  if rho < 1 then
                    local hr = R.h * (1 - rho ^ R.p) ^ R.q
                    if S.sand then
                      if hr > bump then bump = hr end
                    else
                      local cr = 0
                      if S.crack > 0 and lod < 8 then cr = crackDepth(R, x, z, hr) * S.crack end
                      local top = R.base + hr - cr
                      if top > best then best, bestCr, bestK, bestH = top, cr, si, R.h end
                    end
                  elseif S.apron and rho < 1.7 then
                    local a = R.h * S.apron * (1 - smooth(1, 1.7, rho))
                    if a > apron then apron = a end
                  end
                end
              end
            end
          end
        end
      end
    end
  end
  return best, bestCr, bestK, max(apron, bump), bestH
end
T.rocksAt = rocksAt

---------------------------------------------------------------- 合起来
-- 不算岩石的地面：h、种类、砾石平原、aux（台地顶：峡谷深 0～1；火山高原：谷 0～1；沙地：顺风沙带 0～1）
local function ground(x, z, lod)
  local dw = duneW(x, z)
  if dw >= 1 then return DUNE_BASE + DT.h(x, z, lod), K_SAND, 0, 0, 0 end   -- 外面：整片是沙丘地块
  local cd = coreDist(x, z)
  local b = baseLevel(x, z, cd)
  local vd = (cd <= 0) and valleyD(x, z) or 9
  local X, Z = macroWarp(x, z)
  local erg = ergOf(X, Z)
  local reg = regOf(X, Z, erg)
  local sand = b + duneH(x, z, vd, erg, reg, X, Z, lod)
  if cd <= 0 then sand += zoneRelief(x, z, vd) end   -- 交战区里的矮梁、缓起伏
  local h, kind, aux = sand, K_SAND, 0
  -- 砾石平原上顺着风的一条条沙带（深色砾石里夹着金黄的沙）
  if reg > 0.05 then
    local along = x * WX + z * WZ
    local across = -x * WZ + z * WX
    local bend = 900 * noise(x / 5200, z / 5200, 133.3) + 300 * noise(x / 1700, z / 1700, 134.4)
    aux = smooth(0.1, 0.45, noise(along / 14000, (across + bend) / 1100, 131.1) + 0.35 * noise(x / 2200, z / 2200, 132.2))
    sand += 4 * aux * reg
    h = sand
  end
  -- 台地、断崖、峡谷
  local se = escS(x, z)
  if se > -5200 then
    local e = se + 950 * noise(x / 6800, z / 6800, 7.1) + 520 * noise(x / 2400, z / 2400, 7.7) + 200 * noise(x / 1100, z / 1100, 7.9) + 150 * noise(x / 760, z / 760, 2.3)
    if lod < 120 then e += 46 * noise(x / 230, z / 230, 9.1) end
    local baseC = b
    local cdist, ca, cQ = canyonNear(x, z)
    if cdist then
      local wc = cQ.w * (1 - 0.5 * ca / cQ.L) + 40 * noise(x / 500, z / 500, 13.3)
      local ec = cdist - wc
      if ec < e then
        e = ec
        baseC = b + 150 * (ca / cQ.L) ^ 1.3
        sand = baseC + 0.3 * (sand - b)
      end
    end
    if e > 0 then
      -- 台地顶：上一级（离崖 3～5 公里再起一道 120 格的崖）、峡谷迷宫
      local top = plateauTop(x, z)
      local e2 = e - 3600 - 1500 * noise(x / 3000, z / 3000, 15.5)
      if e2 > -60 then
        local t = smooth(-60, 0, e2)
        top += 120 * t ^ 0.7
      end
      local cover = smooth(0.0, 0.45, noise(x / 9500, z / 9500, 141.1) + 0.35 * noise(x / 3300, z / 3300, 142.2))   -- 盖着沙的台面
      local md = mazeDepth(x, z, lod) * smooth(0, 400, e) * (1 - 0.85 * cover)
      top += 14 * cover * (crescent(x, z, 900, 143.3) - 0.3)
      local dn = (lod < 160) and 5 * (crescent(x, z, 280, 8.8) - 0.3) or 0
      h, kind, aux = top - md + dn * smooth(20, 80, md), K_PLAT, max(smooth(0, 60, md), smooth(0.35, 0.7, cover))
    elseif e > -470 then
      local top = plateauTop(x, z)
      local bot = baseC + (top - baseC) * 0.34
      if e > -46 then
        -- 断崖：几道岩层的台阶
        local t = (-e / 46) ^ 0.62
        local hc = lerp(top, bot, t)
        local ledge = 7 * smooth(0.6, 1, noise(hc / 38, x / 900, z / 900))
        h, kind = hc + ledge * (1 - t) * t * 4, K_CLIFF
      else
        local t = (-e - 46) / 424
        local ht = lerp(bot, baseC, 1 - (1 - t) ^ 2.1)
        if ht > sand then h, kind = ht, K_TALUS else h, kind = sand, K_SAND end
      end
    else
      h = sand
    end
  end
  -- 崖前的方山
  do
    local l = BUG[floor(x / BUGC) * 65536 + floor(z / BUGC)]
    if l then
      for n = 1, #l do
        local B = l[n]
        local dx, dz = x - B.x, z - B.z
        if dx * dx + dz * dz < B.bb then
          local u = (dx * B.c + dz * B.s) / B.ra
          local v = (-dx * B.s + dz * B.c) / B.rb
          local rho = sqrt(u * u + v * v) * (1 + 0.14 * noise(x / 420, z / 420, B.sd) + 0.05 * noise(x / 130, z / 130, B.sd + 2))
          if rho < 1.75 then
            local top, bot = B.top, b + (B.top - b) * 0.36
            local hb, kb
            if rho < 0.86 then hb, kb = top, K_PLAT
            elseif rho < 1 then hb, kb = lerp(top, bot, ((rho - 0.86) / 0.14) ^ 0.6), K_CLIFF
            else
              local t = (rho - 1) / 0.75
              hb, kb = lerp(bot, b, 1 - (1 - t) ^ 2.2), K_TALUS
            end
            if hb > h then h, kind, aux = hb, kb, 0 end
          end
        end
      end
    end
  end
  -- 火山高原
  local me, _, mval = massifH(x, z)
  if me > 0 then
    local hm = b + me
    -- 外圈（矮的那一圈）：碎石坡；再矮就是盖着沙的地
    if hm > h then h, kind, aux = hm, (me > 90) and K_MASSIF or ((me > 22) and K_TALUS or kind), mval end
  end
  -- 火山颈
  local ph, col = plugAt(x, z)
  if ph then
    local hp = b + me + ph
    if hp > h then h, kind = hp, (col and K_PLUG or K_TALUS) end
  end
  -- 干河：挖河床（两岸缓坡）；沙海里没有（沙丘把它埋了）
  if erg < 0.75 then
    local wd, ww, wb, wdep = wadiNear(x, z, cd)
    if wd and wd < ww + wb * 4 then
      local bed = b - wdep
      if kind == K_MASSIF or kind == K_PLUG or kind == K_TALUS or kind == K_PLAT then bed = b + me * 0.12 - wdep end
      if wd <= ww then
        if bed < h then h, kind = bed, K_WADI end
      else
        local hb = lerp(bed, h, smooth(ww, ww + wb * (1 + me / 400), wd))
        if hb < h then h = hb end
      end
    end
  end
  -- 盐沼
  local sk = sebkhaK(x, z)
  if sk > 0 then
    local lv = b - 5 + 2.5 * smooth(0.55, 0.95, noise(x / 1400, z / 1400, 44.4))   -- 盐壳里几块高出来一点的沙岛
    h = lerp(h, lv, sk)
    if sk > 0.6 then kind = K_SEBKHA end
  end
  if dw > 0 then   -- 交战区外面一圈：往沙丘地块过渡
    h += (DUNE_BASE + DT.h(x, z, lod) - h) * dw
    reg *= 1 - dw
    if dw > 0.55 then kind, aux = K_SAND, 0 end
  end
  return h, kind, reg, aux, erg
end
sampleNoRock = function(x, z) return (ground(x, z, 0)) end
T.ground = ground

-- 远处地形的大尺度深浅、冷暖（用户 12-01「把远景做到以假乱真」；只给客户端 HoggarFar 用，服务器写的体素不用）：
--   真沙漠从天上看不是一种颜色——一大片一大片深浅不一样（地表砾石、风化层、沙子薄厚不同），顺着风还有一道道拉长的沙纹
--   （和沙丘、沙垄同一个风向 WX / WZ）；原来同一种材质几十公里一个颜色，远看像一块块平涂的色块。
--   返回 b 深浅（约 −0.6～0.6）、w 冷暖（约 −0.5～0.5）；离坦克战场越远越足：战场边上 400 格以内是 0（和体素接得上，用户 12-01
--   「战区和战区外的颜色风格也要统一」），再往外 3000 格里慢慢加满。都是很平缓的噪声（八公里、两公里半、七百米三层），
--   不是一块块的斑——原来按噪声一片片铺沙子被说过「像迷彩」，所以只改深浅、幅度很小（HoggarFar 乘 ±6% 上下）
do
  --   lod：取色的格子（同 sample）——细的那两层也按格子淡出（同下面沙丘的带限：格子比它粗还硬取，颜色一样会混叠成花斑）
  function T.macro(x, z, lod)
    local dx = max(CX0 - x, 0, x - CX1)
    local dz = max(CZ0 - z, 0, z - CZ1)
    local w = clamp((sqrt(dx * dx + dz * dz) - 400) / 3000, 0, 1)
    if w <= 0 then return 0, 0 end
    local along, across = x * WX + z * WZ, -x * WZ + z * WX
    local lo = lod or 0
    local f3 = (lo > 0) and smooth(2, 3.2, 1900 / lo) or 1
    local f4 = (lo > 0) and smooth(2, 3.2, 700 / lo) or 1
    local b = 0.5 * noise(x / 23000, z / 23000, 211.3) + 0.3 * noise(x / 7000, z / 7000, 212.7)
      + 0.15 * f3 * noise(x / 1900, z / 1900, 213.1) + 0.25 * f4 * noise(along / 9000, across / 700, 214.9)
    return b * w, noise(x / 15000, z / 15000, 215.5) * w
  end
end

-- 地面高 h、种类、岩石露出多高、裂缝深、哪种岩石、砾石平原（0～1）、那块岩石多高、aux
function T.sample(x, z, lod)
  lod = lod or 0
  local h, kind, reg, aux, erg = ground(x, z, lod)
  local dw = duneW(x, z)
  if dw >= 1 then return h, K_SAND, 0, 0, 0, 0, 0, 0 end   -- 沙丘地块：没有岩石
  if kind == K_SEBKHA or kind == K_WADI then return h, kind, 0, 0, 0, reg, 0, aux end
  local top, cr, rk, sandAdd, rh = rocksAt(x, z, lod)
  -- 石头城（只在沙地、碎石坡上）
  if (kind == K_SAND or kind == K_TALUS) and lod < 300 then
    local cd = coreDist(x, z)
    local vd = (cd <= 0) and valleyD(x, z) or 9
    local dens = fieldDens(x, z, cd, vd, erg, reg)
    if dens > 0.03 then
      local ft, ap, fcr, fH = rockField(x, z, lod, dens)
      if ft then
        if h + ft > top then top, cr, rk, rh = h + ft, fcr, RK_FIELD, fH end
      elseif ap and ap > sandAdd then
        sandAdd = ap
      end
    end
    local dB = bigDens(x, z, cd, vd, erg, reg)
    if dB > 0.05 then
      local bt, ap, bcr, bH = bigField(x, z, lod, dB)
      if bt then
        if h + bt > top then top, cr, rk, rh = h + bt, bcr, RK_FIELD, bH end
      elseif ap and ap > sandAdd then
        sandAdd = ap
      end
    end
  end
  if dw > 0 then sandAdd *= 1 - dw end
  if sandAdd > 0 and (kind == K_SAND or kind == K_PLAT) then h += sandAdd end
  if dw > 0 and top > h then top = h + (top - h) * (1 - dw) end   -- 过渡那一圈：岩石慢慢埋进沙里
  if top > h + ((dw > 0) and 1.5 or 0) then
    return top, K_ROCK, top - h, cr, rk, reg, rh, aux
  end
  return h, kind, 0, 0, 0, reg, 0, aux
end
local sample = T.sample
function T.natural(x, z, lod) return (sample(x, z, lod)) end

---------------------------------------------------------------- 材质（名字；MapHoggar 换成 Enum.Material）
function T.material(x, z, y, slope, kind, ex, cr, rk, reg, rh, aux)
  if kind == nil then
    local h
    h, kind, ex, cr, rk, reg, rh, aux = sample(x, z, 0)
    y = y or h
  end
  slope = slope or 0
  aux = aux or 0
  if kind == K_SEBKHA then
    local _, r = sebkhaK(x, z)
    local n = noise(x / 90, z / 90, 3.3) + 0.5 * noise(x / 23, z / 23, 3.4)
    if r > 0.86 + 0.06 * n then return (n > 0.05) and "Mud" or "Sand" end   -- 最外一圈：湿的沙、泥
    if r > 0.66 + 0.12 * n and n > -0.25 then return "Mud" end              -- 灰褐的盐壳（带着泥）
    return (n > 0.62) and "Sand" or "Salt"
  end
  if kind == K_WADI then return "Sand" end   -- 河床：沙（原来夹着一块块深色的土，远看成了方块斑点）
  if kind == K_ROCK then
    if rk == RK_INSEL then
      if cr > 1.5 then return "Rock" end   -- 裂缝里深色
      return "Sandstone"
    end
    if rk == RK_BOULD then return (cr > 0.6 or noise(x / 31, z / 31, 3.7) > 0.05) and "Rock" or "Sandstone" end
    if rk == RK_TOWER then
      -- 石林：发黑的沙漆（Rock），柱顶新鲜的一层浅色
      if rh > 0 and ex > rh * 0.82 and cr < 1 then return "Sandstone" end
      return "Rock"
    end
    -- 参考图那样：整块是浅赭的砂岩，只有裂缝里深（原来陡的侧面、岩脚一圈也是深褐色：侧面一道道锯齿条纹，矮的岩丘整块成了深褐色的饼）
    if cr > max(2, (rh or 0) * 0.2) then return "Rock" end   -- 只有缝的最深处是深色（细细一道，不成一片片深色方块）
    if ex < 3 then return "Sand" end   -- 刚冒出沙面的一点：还盖着沙
    return "Sandstone"
  end
  if kind == K_PLUG then return (slope > 0.9) and "Basalt" or "Slate" end
  if kind == K_MASSIF then
    if slope > 1.1 then return "Basalt" end
    if slope < 0.3 and aux > 0.3 + 0.15 * noise(x / 160, z / 160, 5.7) then return "Sand" end   -- 谷里、缓坡上积的沙
    if slope > 0.55 then return "Slate" end
    return (slope < 0.22) and "Ground" or "Slate"
  end
  if kind == K_CLIFF then
    local band = floor((y + 9 * noise(x / 300, z / 300, 1.3)) / 31) % 4
    if band == 0 and slope > 1.6 then return "Rock" end   -- 一层深色的（硬一点、突出来的那层）
    return (band == 2) and "Limestone" or "Sandstone"
  end
  if kind == K_TALUS then return (slope > 0.62) and "Rock" or "Ground" end   -- 碎石坡：陡的是岩块，缓的是碎石土（原来按 60 格的噪声一点点交错）
  if kind == K_PLAT then
    -- 台地顶：峡谷里是沙；台面上是发黑的砂岩（沙漆），一片片浅色的新鲜岩面
    if aux > 0.3 then return (slope > 0.9) and "Rock" or "Sand" end
    if slope > 0.9 then return "Rock" end
    local n = noise(x / 700, z / 700, 3.3) + 0.4 * noise(x / 180, z / 180, 3.9)
    if n > 0.38 then return "Sand" end
    return (n > 0.1) and "Sandstone" or "Rock"
  end
  -- 沙地：砾石平原上一片片深色的砾石（中间夹着顺风的沙带）；沙丘的陡坡照样是沙
  if slope > 1.15 then return "Sandstone" end
  -- 砾石平原：一整片砾石（不再东一块西一块，原来像迷彩），只在顺风的沙带（aux）、平原边上过渡的那一圈是沙
  if reg > 0.12 and aux < 0.45 + 0.22 * noise(x / 46, z / 46, 6.8) then
    local n = 0.6 * noise(x / 2600, z / 2600, 6.4) + 0.25 * noise(x / 700, z / 700, 6.1)
    if reg > 0.42 + n * 0.3 then return "Cobblestone" end
  end
  return "Sand"
end

-- 材质的颜色（World.lua 写地形前 SetMaterialColor、客户端远处的地形网格用同一套）：撒哈拉的金黄沙、浅赭的砂岩、深红褐的沙漆岩面和裂缝、
--   黑玄武岩、深褐的砾石、发白的盐壳、盐沼边的湿泥
-- 12-01 盲评：沙要更亮更黄（参考图近处 248,200,114）、岩石比沙暗两三成（188,140,92）、裂缝深褐、玄武岩是灰褐（不发黑）
-- 12-01 夜（用户截图 + 「你把这泛黑的地方也改成黄色吧」）：岩石、玄武岩、砾石、裸地原来是深褐 / 灰黑（Rock 100,72,52、Basalt 98,86,78……），
--   背光的面打出来发黑，和金黄的沙子差得太多、一块块的。都提到黄 / 赭黄一路（还留一点深浅：岩石比沙子暗两成左右）；
--   坦克战场的体素（World.lua SetMaterialColor）和远处地形（Client/HoggarFar.lua）用的是同一张表，一起变
T.COLORS = {
  Sand = { 238, 192, 112 }, Sandstone = { 216, 170, 104 }, Rock = { 190, 148, 94 }, Basalt = { 168, 136, 92 }, Slate = { 182, 146, 98 },
  Ground = { 208, 164, 102 }, Salt = { 228, 216, 194 }, Mud = { 196, 156, 102 }, LeafyGrass = { 102, 110, 56 }, Grass = { 112, 116, 60 },
  Asphalt = { 60, 58, 56 }, Limestone = { 224, 182, 116 }, Cobblestone = { 202, 160, 104 }, Concrete = { 168, 160, 148 },
  Pavement = { 150, 140, 128 }, Snow = { 232, 226, 216 }, Glacier = { 200, 196, 186 }, Ice = { 200, 196, 186 }, Brick = { 150, 96, 70 },
  WoodPlanks = { 130, 96, 66 }, CrackedLava = { 150, 118, 82 },
}

-- 最高的地形（Map.rayGround 在这以下一步步找落点）：火山颈的顶、火山高原的顶
do
  local hi = PLAIN + PLAT + 300
  for _, Pl in ipairs(PLUGS) do
    local h = ground(Pl.x, Pl.z, 0)
    if h > hi then hi = h end
  end
  for q = 0, 40 do
    local a = q / 40 * PI * 2
    for _, r in ipairs({ 0, 0.15, 0.3, 0.45 }) do
      local h = ground(MC.x + cos(a) * r * MC.rx, MC.z + sin(a) * r * MC.rz, 0)
      if h > hi then hi = h end
    end
  end
  hi = max(hi, DUNE_BASE + DT.RELIEF)   -- 沙丘地块的丘顶
  T.MAXH = math.ceil(hi + 160)
end

return T

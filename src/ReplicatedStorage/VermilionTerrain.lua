--!native
--!optimize 2
-- 全面大战场——《赤桥雪谷》的地形（ReplicatedStorage.VermilionTerrain）：纯查表，服务器、客户端、测试台算出来一模一样
--   用户 12-19：「codex 做了个 100 多 mb 的地图模型，你给我想办法一比一把这个 blender 变成我的游戏地图」——
--   地形不是公式，是从 Blender 源文件里一格不差取出来的高程表（tools/vermilion/dump.py → build.py）：
--   · 谷地 4 × 4 公里（±5600 格）：整片 4 米一格（VermilionH1 / H2，1001 × 1001）；河两岸（东西 ±400 米、南北通长）和镇上
--     （东西 ±800 米、南北 ±400 米）codex 原来就是 2 米一格，照样 2 米一格（H3 / H4、H5.F2）——河岸、码头、采石场的台阶都在
--   · 谷外的雪山（一直到 ±11350 米 = ±31780 格，最高两千四百多米）：贴着谷的一圈 16 米一格（H5.M，到 ±3200 米），再往外 50 米一格（H5.FAR）
--   · 水面在 y = 0（河床最深 −20 格）；1 米 = 2.8 格；X 东、Z 南（Blender 的 +Y 北 = 游戏的 −Z）
--   每个数两个字符（0..8463），按格子双线性插值；谷边往外 48 米从谷地的高慢慢接到山的高（codex 的谷和山在接缝上本来就差一米上下），
--   16 米那一档往外 64 米接到 50 米那一档——整张面处处连续（tools/mock/vermilionmap.lua 对着 Python 那份同样的算法量过）。
--   T.height(x, z)：地面高（格）；T.grad(x, z)：坡度（往 +X、+Z 每格升多少）；T.sample(x, z, lod)：远处地形（HoggarFar）要的那一套
local T = {}
local RS = script.Parent
local byte, floor, abs, sqrt, max, min = string.byte, math.floor, math.abs, math.sqrt, math.max, math.min

-- 字符 → 数：ASCII 33..126 去掉双引号、反斜杠，共 92 个
local DEC, DH = {}, {}
for c = 0, 255 do DEC[c], DH[c] = 0, 0 end
do
  local n = 0
  for c = 33, 126 do
    if c ~= 34 and c ~= 92 then
      DEC[c], DH[c] = n, n * 92
      n += 1
    end
  end
end
T.DEC = DEC

local function rowsOf(...)
  local out = {}
  for _, name in ipairs({ ... }) do
    local m = require(RS:WaitForChild(name))
    for _, r in ipairs(m) do out[#out + 1] = r end
  end
  return out
end
local C = rowsOf("VermilionH1", "VermilionH2")     -- 4 米一格，1001 行 × 1001 列
local F1 = rowsOf("VermilionH3", "VermilionH4")    -- 2 米一格，2001 行 × 401 列（东西 ±1120 格）
local H5 = require(RS:WaitForChild("VermilionH5"))
local F2, M, FAR = H5.F2, H5.M, H5.FAR             -- 801 × 401、401 × 401、455 × 455
if #C ~= 1001 or #F1 ~= 2001 or #F2 ~= 401 or #M ~= 401 or #FAR ~= 455 then
  error(string.format("赤桥雪谷的高程表不全（%d / %d / %d / %d / %d 行）：VermilionH1～H5 没换全？", #C, #F1, #F2, #M, #FAR))
end

local VH = 5600                       -- 谷地半边长（格）
local V0, VQ = -22.4, 851.2 / 8463    -- 谷地：高 = V0 + q × VQ
local R0, RQ = -22.4, 6966.4 / 8463   -- 山：高 = R0 + q × RQ
local C_INV, F_INV = 1 / 11.2, 1 / 5.6
local M_HALF, M_INV = 8960, 1 / 44.8
local FAR_HALF, FAR_INV = 31780, 1 / 140
local BAND_V, BAND_M = 134.4, 179.2
local FX1, FX2, FZ2 = 1120, 2240, 1120
T.VH, T.HALF, T.M_HALF = VH, FAR_HALF, M_HALF
T.MAXH = 6760                         -- 最高的山（格；表里最高 6737）
T.MEAN = 90

-- 一张表上按格子坐标 (u, v) 双线性插值，返回 q（没乘比例）；nx、nz 是列数、行数
local function bil(G, nx, nz, u, v)
  if u < 0 then u = 0 elseif u > nx - 1 then u = nx - 1 end
  if v < 0 then v = 0 elseif v > nz - 1 then v = nz - 1 end
  local ix, iz = floor(u), floor(v)
  if ix > nx - 2 then ix = nx - 2 end
  if iz > nz - 2 then iz = nz - 2 end
  local tx, tz = u - ix, v - iz
  local p = ix * 2
  local a1, a2, b1, b2 = byte(G[iz + 1], p + 1, p + 4)
  local c1, c2, d1, d2 = byte(G[iz + 2], p + 1, p + 4)
  local h00, h10 = DH[a1] + DEC[a2], DH[b1] + DEC[b2]
  local h01, h11 = DH[c1] + DEC[c2], DH[d1] + DEC[d2]
  local a = h00 + (h10 - h00) * tx
  return a + (h01 + (h11 - h01) * tx - a) * tz
end

-- 谷地里（|x|、|z| ≤ 5600）
local function valley(x, z)
  local ax = x < 0 and -x or x
  if ax <= FX1 then
    return V0 + VQ * bil(F1, 401, 2001, (x + FX1) * F_INV, (z + VH) * F_INV)
  elseif ax <= FX2 and z >= -FZ2 and z <= FZ2 then
    return V0 + VQ * bil(F2, 801, 401, (x + FX2) * F_INV, (z + FZ2) * F_INV)
  end
  return V0 + VQ * bil(C, 1001, 1001, (x + VH) * C_INV, (z + VH) * C_INV)
end
T.valley = valley

local function smooth01(t)
  if t <= 0 then return 0 elseif t >= 1 then return 1 end
  return t * t * (3 - 2 * t)
end

-- 谷外的山
local function ring(x, z)
  local ax, az = x < 0 and -x or x, z < 0 and -z or z
  local m = ax > az and ax or az
  local h
  if m <= M_HALF - BAND_M then
    h = R0 + RQ * bil(M, 401, 401, (x + M_HALF) * M_INV, (z + M_HALF) * M_INV)
  elseif m >= M_HALF then
    h = R0 + RQ * bil(FAR, 455, 455, (x + FAR_HALF) * FAR_INV, (z + FAR_HALF) * FAR_INV)
  else
    local hm = R0 + RQ * bil(M, 401, 401, (x + M_HALF) * M_INV, (z + M_HALF) * M_INV)
    local hf = R0 + RQ * bil(FAR, 455, 455, (x + FAR_HALF) * FAR_INV, (z + FAR_HALF) * FAR_INV)
    h = hm + (hf - hm) * smooth01((m - (M_HALF - BAND_M)) / BAND_M)
  end
  local dx, dz = ax - VH, az - VH
  if dx < 0 then dx = 0 end
  if dz < 0 then dz = 0 end
  local d = sqrt(dx * dx + dz * dz)
  if d < BAND_V then
    local ex = x < -VH and -VH or (x > VH and VH or x)
    local ez = z < -VH and -VH or (z > VH and VH or z)
    local he = valley(ex, ez)
    h = he + (h - he) * smooth01(d / BAND_V)
  end
  return h
end
T.ring = ring

-- 地面高（格）。非数的坐标（NaN、无穷大）按平均高度答，不报错（同 DuneTile：一处算出非数，报错的却是取高度的地方）
local function height(x, z)
  if not (x == x and z == z) or x - x ~= 0 or z - z ~= 0 then return T.MEAN end
  if x >= -VH and x <= VH and z >= -VH and z <= VH then return valley(x, z) end
  return ring(x, z)
end
T.height = height

-- 坡度：往 +X、+Z 每格升多少（谷里按 4 格取差，山上按 24 格）
function T.grad(x, z)
  local e = (x >= -VH and x <= VH and z >= -VH and z <= VH) and 4 or 24
  return (height(x + e, z) - height(x - e, z)) / (2 * e), (height(x, z + e) - height(x, z - e)) / (2 * e)
end

---------------------------------------------------------------- 远处地形（Client/HoggarFar.lua 的接口：同 MapRange.FAR_T）
-- 谷地那一块（±6144）写体素，再往外是客户端照这张面画的：没导入远山网格（vermilion_far.glb）时用楔形零件拼，导入了就摆光滑的网格
T.name = "vermilion"
T.CORE = { x0 = -6144, x1 = 6144, z0 = -6144, z1 = 6144 }
-- lod：取样的间距（格）。比表的格子粗得多的时候（远处一格几百上千格），一个点取到尖峰 / 深谷会一格高一格低地跳：取这一格里五个点的平均
function T.sample(x, z, lod)
  if lod and lod > 400 then
    local e = lod * 0.3
    return (height(x, z) * 2 + height(x - e, z - e) + height(x + e, z - e) + height(x - e, z + e) + height(x + e, z + e)) / 6
  end
  return height(x, z)
end
T.natural = T.sample
-- 山上的材质（照 Blender 里那个材质的算法：矮处是林子的深绿，往上是灰岩，再往上按高度和坡度挂雪；噪声换成低频的值噪声，够看出雪线参差）
local function hash2(i, k)
  local v = (i * 7919 + k * 104729 + 1013904223) % 2147483647
  v = (v * 48271) % 2147483647
  v = (v * 48271) % 2147483647
  return v / 2147483647
end
local function vnoise(x, z)
  local i, k = floor(x), floor(z)
  local fx, fz = x - i, z - k
  local u, v = fx * fx * (3 - 2 * fx), fz * fz * (3 - 2 * fz)
  local a, b = hash2(i, k), hash2(i + 1, k)
  local c, d = hash2(i, k + 1), hash2(i + 1, k + 1)
  return a + (b - a) * u + (c - a) * v + (a - b - c + d) * u * v
end
T.vnoise = vnoise
-- 雪有多满（0～1）：h 高（格）、slope 坡度（升 / 走）
function T.snowK(x, z, h, slope)
  local nz = 1 / sqrt(1 + slope * slope)               -- 法线的竖直分量
  local n1 = vnoise(x / 1200, z / 1200) * 0.6 + vnoise(x / 420 + 31.7, z / 420 - 8.3) * 0.4
  local n2 = vnoise(x / 64 + 5.1, z / 64 + 9.7)
  local s = (h / 2.8 + 1040 * n1 + 1210 * nz + 468 * n2) / 4620
  return smooth01((s - 0.545) / 0.044)
end
function T.material(x, z, h, slope)
  slope = slope or 0
  -- 谷里：照材质图（MapVermilion 加载时挂上 T.valleyMat；体素没画到的远处，HoggarFar 垫的替身也是草场、土路的颜色）
  if T.valleyMat and x >= -VH and x <= VH and z >= -VH and z <= VH then return T.valleyMat(x, z) end
  if T.snowK(x, z, h, slope) > 0.5 then return (slope > 0.9) and "Glacier" or "Snow" end
  local hm = h / 2.8
  if hm < 300 + 120 * (vnoise(x / 900 + 3.3, z / 900 + 7.7) - 0.5) and slope < 0.75 then return "LeafyGrass" end
  return (slope > 0.8) and "Slate" or "Rock"
end
T.COLORS = {
  Snow = { 222, 231, 237 },
  Glacier = { 196, 214, 226 },
  Rock = { 122, 118, 108 },
  Slate = { 84, 86, 88 },
  -- 四种软地面的颜色 = Blender 那张地表图上这种地面的平均色（tools/vermilion/build.py mat 打印出来的；12-19 重刷地面时换的：
  --   原来草 132,137,76、密草 62,78,48、土 169,134,82、沙 205,179,138 是凭感觉配的，比地表图艳）
  LeafyGrass = { 86, 91, 54 },     -- 密草：深色的草场、林下、深色的田、树篱
  Grass = { 127, 123, 69 },        -- 草场
  Ground = { 175, 141, 76 },       -- 金黄的田（收过的茬地）
  Sand = { 135, 121, 89 },         -- 土路（浅灰褐）、河边的砾石滩
  Mud = { 103, 76, 57 },
  Limestone = { 178, 168, 151 },
  Asphalt = { 73, 71, 68 },
  Cobblestone = { 138, 126, 112 },
}

return T

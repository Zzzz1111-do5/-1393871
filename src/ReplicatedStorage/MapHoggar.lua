--!native
--!optimize 2
-- 全面大战场地图「阿哈加尔」（ReplicatedStorage.MapHoggar，地图 id "hoggar"）：撒哈拉的沙丘海。纯数学，服务器、客户端算出来一样
--   第三版（12-01 夜）。用户：「你就把这个地形当成8x8平方公里 然后 复制套用得了」「总之在能渲染非常远的基础上我不想看到任何棱角」
--   「两边交战的地图我觉得也是从简 但是地形多变然后有点可以交互的仙人掌和枯木就行 以及像战雷那样你从sketch找一些大石头放上去
--   让坦克交战打起来有意思」「我想驾驶坦克的时候 能够渲染出整个战区的石头」——
--   · 地形：整张图（65 × 65 公里）就是沙丘地块一块接一块平铺（HoggarTerrain / DuneTile），坦克交战区（8 × 8 公里，界在 ±11200；
--     12-06 以前 6 × 6 公里、四周一道看不见的墙）里也一点不改——远处的光滑网格、近处的体素、判撞地的高度是同一张面；交战区里从洼地（高 12 格）到丘顶（八百多格）都有
--   · 12-06 用户「交战区有点小 衔接有点不自然」——照战雷：交战区边上没有墙（出了界读 30 秒，Armor.lua；小地图、大地图上界外画红色斜线，MapUI.lua），
--     出了交战区地照样是那片地：石头、仙人掌、枯树越过界线照样有，往外慢慢变稀（下面 edgeW）；再往外整张图零星散着风化的岩体（ROCKS ⑤）
--   · 原来谷里那一套（村子、清真寺、大坝、老堡、路、桥、干河、战壕、沙袋、废车、椰枣林）都拿掉了：只留两边的出生点、五个据点
--   · 掩体：摆上去的大石头（Map.ROCKS：Sketchfab 上 CC BY 的石头模型，RockMeta.lua）——据点四周一圈、出生点前面一道、丘顶和丘肩上
--     （车体隐蔽的位置）、洼地里零散几堆；交战区外面慢慢变稀（12-06）。服务器只给界外 2600 格以内的摆碰撞（HoggarBuild.lua，q.col），
--     画面在客户端按远近换粗细（Client/BigRocks.lua）：整个战区的石头一直画着，不是走近了才冒出来
--   · 仙人掌、枯树、枯灌木（Map.TREES）：撞得倒、炸得倒、打得断（Trees.lua），只在本机画（Scenery.lua）
--   · 出生点、据点的位置是在地块上挑的平缓处（tools/models/dune_layout.py）：两边出生的洼地一样高（差两格）、中间隔着沙丘互相看不见
--   · 空域：整张图 65 × 65 公里（±91000 格，1 米 = 2.8 格），作战区 ±88000，升限 22400 格（8 公里）
--   接口同原来（height / ground / material / POINTS / BASES / FOB / chunkKind / TREES……），Map.use("hoggar") 换进 Map 表
local Map = {}
local abs, sin, cos, sqrt, max, min, floor = math.abs, math.sin, math.cos, math.sqrt, math.max, math.min, math.floor
local HT = require(script.Parent:WaitForChild("HoggarTerrain"))
local RM = require(script.Parent:WaitForChild("RockMeta"))
Map.HT = HT

local function clamp(v, a, b) return v < a and a or (v > b and b or v) end
local function smooth(a, b, v) local t = clamp((v - a) / (b - a), 0, 1) return t * t * (3 - 2 * t) end
local function lerp(a, b, t) return a + (b - a) * t end
Map.clamp, Map.smooth, Map.lerp = clamp, smooth, lerp

Map.NAME = "hoggar"
Map.DESERT = true      -- 沙漠图：Flora 撒枯灌木，Scenery 远处那圈平地画成沙，弹着点扬沙
Map.HOGGAR = true
Map.SIMPLE = true      -- 纯沙丘（第三版）：没有路、房子、河；Flora 不在陡坡上撒小石头（沙丘的落沙坡上不长石头）
Map.LANDONLY = true    -- 不打登陆战（没有港口、登陆艇、舰艇）
Map.SEA = false
Map.GRASS = false      -- 不写 Grass（不长草叶）
Map.NOMIDAF = true
Map.FOB_NONE = true    -- 12-01 用户「不要搞军事基地了」「算了不要机场了」：两边什么都不盖
-- 固定翼在自己一侧后方、带速度朝战场飞（12-01「飞机召唤状态直接飞过来就行」「召唤的位置离战场太近了」）：后方 40000 格（约 14 公里）、
--   出生高度按海拔给——1600 米（4480 格，从最低的洼地算；用户「在1600米 能够看到全部的景象」），轰炸机再高 500 米；
--   试驾（Tech.lua）也按这个高度；不管哪儿出来至少离脚下的地面 1200 格（丘顶八百多格高）
Map.AIR_START = { back = 40000, h = 2800, hBomber = 4200, spread = 900, alt = 12 + 4480, altBomber = 12 + 5880 }
-- 交战区外面服务器判飞机撞地放宽多少格（Air.lua；客户端按画出来的判）：没导入光滑网格时远处是楔形零件拼的，和地形函数差一点
function Map.farTol(x, z)
  local C = HT.CORE
  if x > C.x0 and x < C.x1 and z > C.z0 and z < C.z1 then return 0 end
  -- 12-01 晚（G 加的，第三版照用）：没导入光滑网格时，远处粗的圈按格子大小抹平过的高度画——飞机俯冲下来、
  --   细的圈还没拼好的那一会儿，画出来的地面在大沙丘顶上能比地形函数低一两百格。按这一点比「512 格那一档」高出多少再放宽
  --   （导入了光滑网格的：身边五块用的是最细那一档，和地形函数是同一张面，放宽了也只是服务器这道保险松一点，客户端照画出来的判）
  return 60 + math.max(0, HT.natural(x, z, 0) - HT.natural(x, z, 512))
end
local K, HK = 3, 2
Map.K, Map.HK = K, HK
Map.R = 14336          -- 地面车、炮弹能到的半边长（Zones.land）：交战区（±11200）外面再留 3136 格——出了界读 30 秒（Armor.lua），开最快的车也到不了
Map.PLAY = 88000       -- 飞机的作战区：整张图 65 × 65 公里（±91000 格，边上留 3000 格掉头）
Map.SEA_R = 12288      -- 体素地形只写坦克战场那一块（HT.CORE：±12288，12-06 以前 ±10240）；外面是客户端画的远处地形（光滑网格 / 楔形零件）
Map.SEA_LIM = 0
Map.SEA_DEPTH = 60
Map.WATER_COLOR = Color3.fromRGB(52, 92, 84)
Map.SHELF = 0
Map.MAXH = HT.MAXH     -- 最高的地形（Map.rayGround 只在这以下一步步找落点）
Map.RES = 4
Map.UNDERLAY_FOLLOW = true
Map.UNDER_MAT = Enum.Material.Sand
-- 地形版本（World.bake 烘焙地形 / World.terrain 开服对版本）：地形一改就换一个
Map.TERRAIN_VER = "1206z"   -- 12-06：交战区 8 × 8 公里，体素写到 ±12288（第三版：整张图沙丘地块，地块对着地图 5,7，体素只写一层壳）
Map.CEIL = 22400       -- 飞机最高飞到多高（8 公里）
Map.HALF = 12000
local PLAIN = HT.PLAIN
Map.PLAIN = PLAIN
Map.ZONE = HT.ZONE     -- 交战区半边长（11200）：出了界读秒（Armor.lua），没有墙（12-06 以前 HoggarBuild.lua 在这里立了一圈看不见的墙）
-- 客户端远处那圈平地（Scenery.lua）：沉在沙丘最低处的底下
Map.FAR = { color = Color3.fromRGB(table.unpack(HT.COLORS.Sand)), mat = "Sand", y = PLAIN - 16 }
Map.FAR_N = 14
Map.BUILD = "HoggarBuild"   -- 开服时摆东西的模块（ServerScriptService.Main.HoggarBuild，World.build 调）

local MAT = Enum.Material
local RGB = Color3.fromRGB
Map.COLORS = {}
for k, c in pairs(HT.COLORS) do Map.COLORS[k] = RGB(c[1], c[2], c[3]) end

local function rng(seed)
  local s = seed % 2147483647
  if s <= 0 then s += 2147483646 end
  return function()
    s = (s * 48271) % 2147483647
    return s / 2147483647
  end
end

---------------------------------------------------------------- 高度（整张图一张面：沙丘地块）
-- 同 HT.natural(x, z, 0)（地块最低处 + 沙丘高）：直接调沙丘的取高函数（12-02：每次取地形高度少一层函数）
local DTh, HBASE = HT.DT.h, HT.PLAIN
local function heightAt(x, z) return HBASE + DTh(x, z, 0) end
function Map.height(x, z) return heightAt(x, z), 1e9 end
function Map.ground(x, z) return heightAt(x, z) end
function Map.groundAir(x, z) return heightAt(x, z) end
-- 12-28 第一百一十包：能现场烘焙平滑沙丘时（World.lua 开服试过），看得见的地面是客户端那层网格、正好在 Map.height 上；体素往下沉 drop 格，只管碰撞、射线——
--   体素在坡上有高有低（半格上下），不沉就从网格里一片片戳出来。没这一层时 drop = 0，和原来一样
Map.BAKE_ART = true
local drop = 0
function Map.setDrop(v) drop = v or 0 end
function Map.voxelHeight(x, z) return heightAt(x, z) - drop end
Map.SKIN = { lift = 0.02, drop = 0 }   -- 客户端 DuneTiles.lua 填：网格比地形函数高多少、体素沉了多少
function Map.skinCovers() return true end
-- 看得见的地面多高、比体素高出多少（赤桥雪谷同一套：Drive.lua 的 terrainLift、View.lua 的履带印、Fx.lua 的焦痕）；石头跟前照旧打射线（石头长在体素里）
function Map.skinTop(x, z)
  local S = Map.SKIN
  local y = (S.at and S.at(x, z) or heightAt(x, z)) + S.lift   -- S.at：这一处现在摆着的那块网格的面（三角形是平的，和地形函数差一两分米）
  if Map.rockVoxOn and Map.rockAt and Map.rockAt(x, z, 3) then return y, 0 end
  return y, S.lift + S.drop
end
Map.terrain = Map.terrain or heightAt
-- 落在看得见的地面底下一点点的位置（射线打到的是沉下去的体素）抬上来；没沉的时候原样
function Map.fxTop(p)
  if drop <= 0 then return p end
  local y = heightAt(p.X, p.Z)
  if p.Y < y and p.Y > y - 3.5 then return Vector3.new(p.X, y + 0.02, p.Z) end
  return p
end
function Map.peakLive() return true end
function Map.isLand() return true end
local function slopeAt(x, z)
  local gx, gz = HT.grad(x, z)
  return sqrt(gx * gx + gz * gz)
end
function Map.slope(x, z) return slopeAt(x, z) end
function Map.onIce() return false end

---------------------------------------------------------------- 两边的出生点（什么都不盖：只是洼地里一片平缓的沙地）
--   位置在地块上挑的（dune_layout.py）：320 格以内最陡 6°～7.5°，车场、直升机坪、出生点各处坡度都不到 5°
local FOB = {
  camp = { x0 = -360, x1 = 360, z0 = -360, z1 = 360 },
  runway = { lz = 300, len = 840, wid = 90 },      -- 没有跑道：固定翼在空中出生，这里只是召唤位排在哪（出生点后面三百格）
  motor = { lx = -170, lz = -200 },                -- 车位（一排，车头朝战场）
  heli = { lx = 220, lz = -120 },                  -- 直升机位（三个）
  spawn = { lx = 0, lz = -60 },                    -- 人
  air = { lx = -49, lz = 300 },
  rect = { x0 = -360, x1 = 360, z0 = -360, z1 = 360 },
}
Map.FOB = FOB
Map.BASES = {
  atk = { x = 436, z = 7516, yaw = 0 },            -- 攻方：南边
  def = { x = -532, z = -7724, yaw = math.pi },    -- 守方：北边
}
local function baseW(B, lx, lz)
  local c, s = cos(B.yaw), sin(B.yaw)
  return B.x + lx * c + lz * s, B.z - lx * s + lz * c
end
Map.baseW = baseW
for side, B in pairs(Map.BASES) do
  B.side = side
  B.face = (side == "atk") and -1 or 1
  local function at(lx, lz) local x, z = baseW(B, lx, lz) return { x = x, z = z } end
  B.camp = at(0, 0)
  B.motor = at(FOB.motor.lx, FOB.motor.lz)
  B.heli = at(FOB.heli.lx, FOB.heli.lz)
  B.spawn = at(FOB.spawn.lx, FOB.spawn.lz)
  B.spawns = {}
  for i = 0, 3 do
    for k = 0, 3 do table.insert(B.spawns, at(FOB.spawn.lx + (i - 1.5) * 12, FOB.spawn.lz + (k - 1.5) * 12)) end
  end
  B.airSpawn = at(FOB.air.lx, FOB.air.lz)
  B.airSpawns = {}
  for i = 0, 7 do table.insert(B.airSpawns, at(FOB.air.lx + i * 14, FOB.air.lz)) end
  local rx, rz = baseW(B, 0, FOB.runway.lz)
  B.airfield = { x = rx, z = rz, len = FOB.runway.len, wid = FOB.runway.wid, rot = 0, team = side }
  local xs, zs = {}, {}
  for _, c in ipairs({ { FOB.rect.x0, FOB.rect.z0 }, { FOB.rect.x1, FOB.rect.z0 }, { FOB.rect.x0, FOB.rect.z1 }, { FOB.rect.x1, FOB.rect.z1 } }) do
    local x, z = baseW(B, c[1], c[2])
    table.insert(xs, x) table.insert(zs, z)
  end
  B.rect = { x0 = min(table.unpack(xs)), x1 = max(table.unpack(xs)), z0 = min(table.unpack(zs)), z1 = max(table.unpack(zs)) }
end
Map.REDBASE = Map.BASES.atk.camp
Map.AFIELD2 = Map.BASES.atk.airfield
Map.CAMP = Map.BASES.def.camp
Map.AFIELD3 = Map.BASES.def.airfield
Map.AIRFIELD = Map.AFIELD3
local function inBase(x, z, m)
  m = m or 0
  for _, B in pairs(Map.BASES) do
    local r = B.rect
    if x > r.x0 - m and x < r.x1 + m and z > r.z0 - m and z < r.z1 + m then return true end
  end
  return false
end
Map.inBase = inBase
function Map.flatW(x, z) return inBase(x, z, 0) and 1 or 0 end
Map.FLAT = {}

---------------------------------------------------------------- 据点（名字照原来的五段：Config.Stages、Lang 的 stage.*@hoggar）
--   从攻方（南）到守方（北）左右错开：A 南边的洼地、B 西边的高丘、C 中间的丘顶、D 东边的深洼地、E 北边的丘肩；各自 150 格以内坡度不到 6°
local P_A = { id = "A", x = -2578, z = 3422, name = "oasis" }
local P_B = { id = "B", x = -4046, z = 174, name = "assekrem" }
local P_C = { id = "C", x = -508, z = -1004, name = "ksar" }
local P_D = { id = "D", x = 3494, z = -334, name = "dam" }
local P_E = { id = "E", x = 1802, z = -3934, name = "bordj" }
Map.POINTS = { P_A, P_B, P_C, P_D, P_E }
Map.POINT_R = 90
for _, p in ipairs(Map.POINTS) do p.y = heightAt(p.x, p.z) end
Map.TOWN = { x = P_C.x, z = P_C.z, y = P_C.y }
Map.PORT = Map.TOWN
Map.COMMAND = { x = P_E.x, z = P_E.z, y = P_E.y }
Map.FLEET, Map.BEACHES, Map.LANDINGS, Map.ISLES, Map.CAPES = {}, {}, {}, {}, {}
Map.BARGE = nil
function Map.landingOf() return nil end
function Map.landOf() return "main" end
function Map.beachAt() return nil end
function Map.coastS() return nil end
function Map.coastN() return nil end
function Map.inHarbor() return false end

---------------------------------------------------------------- 没有路、河、房子、废车、战壕（接口留着：别的模块照旧问）
Map.SEGS, Map.POLYS, Map.ROADS, Map.BRIDGES, Map.GALLERIES = {}, {}, {}, {}, {}
Map.RAIL_YARD = nil
function Map.roadNear() return nil end
function Map.roadDist() return 1e9 end
function Map.onRoad() return false end
function Map.riverDist() return 1e9 end
Map.BLD, Map.BLD_DOWN = {}, {}
function Map.bldAt() return nil end
Map.CIV, Map.CIV_DIMS = {}, {}
Map.CRATERS, Map.TRENCH = {}, {}
Map.PROPS = { sandbag = {}, wire = {}, fence = {}, pole = {}, logs = {}, hay = {}, wreck = {} }
Map.PEAKS, Map.SPIRES, Map.STARTS = {}, {}, {}
function Map.peakH() return nil end

---------------------------------------------------------------- 交战区里外的疏密（12-06）
-- 用户 12-06「交战区有点小 衔接有点不自然」：原来石头、仙人掌、枯树只摆在交战区（6 × 6 公里）里，边上一刀切，再往外一道看不见的墙——
--   从天上看是一块方的「有东西的地」贴在光秃秃的沙丘海上，开到边上又一头撞在墙上。战雷的图出了交战区地照样是那片地（只是远处画得粗一点），
--   界线只画在小地图上。现在：交战区边上疏密不变（界线在地上看不出来），往外慢慢变稀，到 EXT（交战区外 4800 格）没有；
--   再往外整张图零星散着风化的岩体（ROCKS ⑤），从天上看一直到雾里都不是光板。
--   变稀的那一圈按「圆角方」距离（|x|⁴ + |z|⁴ 开四次方）再加一点低频起伏量——不是一条直线、也不是正方形
local ZONE = HT.ZONE
local EXT = ZONE + 4800    -- 一般的石头摆到哪（交战区外 4800 格，约 1.7 公里）
local TEXT = ZONE + 2400   -- 仙人掌、枯树摆到哪（从天上看不见，只管地上开到边上看过去）
local COLR = ZONE + 2600   -- 服务器给石头摆碰撞体的范围：出了界读 30 秒，开最快的车也就开出去一千六百多格
Map.EXT, Map.TEXT, Map.COLR = EXT, TEXT, COLR
-- 整数格点上的伪随机（0～1）：只用乘、取余（不用 math.noise / sin——服务器、各种客户端算出来一模一样，碰撞体和画的石头对得上）
local function hash2(i, k)
  local v = (i * 7919 + k * 104729 + 1013904223) % 2147483647
  v = (v * 48271) % 2147483647
  v = (v * 48271) % 2147483647
  return v / 2147483647
end
-- 平滑的值噪声（0～1）
local function vnoise(x, z)
  local i, k = floor(x), floor(z)
  local fx, fz = x - i, z - k
  local u, v = fx * fx * (3 - 2 * fx), fz * fz * (3 - 2 * fz)
  local a, b2 = hash2(i, k), hash2(i + 1, k)
  local c, d = hash2(i, k + 1), hash2(i + 1, k + 1)
  return a + (b2 - a) * u + (c - a) * v + (a - b2 - c + d) * u * v
end
Map.vnoise = vnoise
-- 离交战区中心多远（圆角方、带起伏）
local function edgeD(x, z)
  local a, b2 = x * x, z * z
  return (a * a + b2 * b2) ^ 0.25 + (vnoise(x / 4600, z / 4600) - 0.5) * 2600
end
Map.edgeD = edgeD
-- 这一点的「有东西长」的疏密（0～1）：离中心 d0 以内是 1，往外平滑落到 ext 处的 0。
--   石头从交战区里离边 1200 格起慢慢变稀（交战区靠边那一圈离对打的地方三四公里，石头少一点不碍事）——从天上看是一片边缘不齐的多石的地，
--   不是一个方块；界线在地上一点看不出来（界线只在小地图上）
local function edgeW(x, z, d0, ext)
  local d = edgeD(x, z)
  d0 = d0 or (ZONE - 1200)
  if d <= d0 then return 1 end
  ext = ext or EXT
  if d >= ext then return 0 end
  return 1 - smooth(d0, ext, d)
end
Map.edgeW = edgeW

---------------------------------------------------------------- 大石头（Map.ROCKS）
--   { id, x, y 底面埋到哪, z, k 模型键（RockMeta）, s 缩放, yaw, r 占地半径（格）, h 露出地面多高（格）, top 顶面的高, gy 地面高, col 服务器摆不摆碰撞体 }
--   硬掩体：坦克开不上去、炮弹打不穿（服务器摆的碰撞体）。按 128 格的格子登记：寻路、视线、摆树都问 Map.rockAt
--   （12-06：占地半径超过 60 格的大岩体登记在它盖到的每一格里——原来只登记在中心那一格，rockAt 只往外找 60 格，大岩体的边上漏看）
local ROCKS = {}
Map.ROCKS = ROCKS
local QCELL = 128
local qgrid = {}
local function qkey(gx, gz) return (gx + 1024) * 4096 + (gz + 1024) end
local function rockAt(x, z, pad)
  pad = pad or 0
  local g0, g1 = floor((x - pad - 60) / QCELL), floor((x + pad + 60) / QCELL)
  local h0, h1 = floor((z - pad - 60) / QCELL), floor((z + pad + 60) / QCELL)
  for gx = g0, g1 do
    for gz = h0, h1 do
      local l = qgrid[qkey(gx, gz)]
      if l then
        for _, q in ipairs(l) do
          local dx, dz = x - q.x, z - q.z
          local rr = q.r + pad
          if dx * dx + dz * dz < rr * rr then return q end
        end
      end
    end
  end
  return nil
end
Map.rockAt = rockAt
local function nearPoint(x, z, pad)
  for _, p in ipairs(Map.POINTS) do
    local dx, dz = x - p.x, z - p.z
    if dx * dx + dz * dz < (Map.POINT_R + pad) ^ 2 then return true end
  end
  return false
end
local LIM = Map.PLAY       -- 整张图的作战区（±88000）
local function addRock(x, z, k, s, yaw, force)
  local m = RM[k]
  if not m then return nil end
  if abs(x) > LIM or abs(z) > LIM then return nil end
  local r = m.r * s
  if not force then
    if inBase(x, z, 60 + r) or nearPoint(x, z, 30 + r) then return nil end
    if rockAt(x, z, r * 0.55) then return nil end
  end
  local sl = slopeAt(x, z)
  if sl > 0.5 then return nil end
  local gy = heightAt(x, z)
  -- 半埋在沙里：本来埋的那一截，再按坡度多埋一点（下坡那一侧不悬空）
  local sink = m.sink * s + r * sl * 0.7
  local q = { id = #ROCKS + 1, x = x, y = gy - sink, z = z, k = k, s = s, yaw = yaw, r = r * 0.86, h = max(2, m.h * s - sink), gy = gy }
  q.top = q.y + m.h * s
  q.col = max(abs(x), abs(z)) - q.r < COLR
  ROCKS[q.id] = q
  if q.r <= 60 then
    local key = qkey(floor(x / QCELL), floor(z / QCELL))
    local l = qgrid[key]
    if not l then l = {} qgrid[key] = l end
    table.insert(l, q)
  else
    for gx = floor((x - q.r) / QCELL), floor((x + q.r) / QCELL) do
      for gz = floor((z - q.r) / QCELL), floor((z + q.r) / QCELL) do
        local key = qkey(gx, gz)
        local l = qgrid[key]
        if not l then l = {} qgrid[key] = l end
        table.insert(l, q)
      end
    end
  end
  return q
end
do
  local R = rng(90217)
  local TAU = math.pi * 2
  local BIG = { "pile", "slab", "pile", "slab", "slab", "pile", "pile", "butte" }       -- 一堆石头里打头的那块（车体隐蔽得住）
  local TALL = { "pillar", "column", "pillar" }
  local MID = { "boulder", "round", "boulder" }
  local function pick(list) return list[1 + floor(R() * #list) % #list] end
  -- 一堆：打头的一块（lead）+ 四周几块小的
  local function cluster(x, z, lead, ls, nMid, spread)
    if lead == "butte" then ls = ls * 0.6 end   -- 方山当堆头：小一号（真正的大地标在下面 ④）
    local q = lead and addRock(x, z, lead, ls, R() * TAU) or nil
    local r0 = q and q.r or 8
    for _ = 1, nMid do
      local a, d = R() * TAU, r0 + 6 + R() * (spread or 46)
      addRock(x + cos(a) * d, z + sin(a) * d, pick(MID), 0.7 + R() * 0.9, R() * TAU)
    end
    return q
  end
  -- 这一点比四周高出多少（丘顶、丘肩是正的，洼地是负的）
  local function prominence(x, z, rad)
    local s = 0
    for i = 0, 7 do
      local a = i * TAU / 8
      s += heightAt(x + cos(a) * rad, z + sin(a) * rad)
    end
    return heightAt(x, z) - s / 8
  end
  -- ① 据点四周一圈（圈外 60～250 格）：六七堆，大的小的间着——进点、守点都有地方躲
  for _, p in ipairs(Map.POINTS) do
    local n = 6 + floor(R() * 2)
    local a0 = R() * TAU
    for i = 1, n do
      local a = a0 + (i - 1 + (R() - 0.5) * 0.5) * TAU / n
      local d = Map.POINT_R + 60 + R() * 190
      local x, z = p.x + cos(a) * d, p.z + sin(a) * d
      if i % 3 == 0 then cluster(x, z, pick(TALL), 0.9 + R() * 0.5, 2, 30)
      else cluster(x, z, pick(BIG), 0.8 + R() * 0.5, 2 + floor(R() * 2), 40) end
    end
  end
  -- ② 出生点前面、两侧一道弧（离出生点 430～760 格）：出来的车先有东西挡着
  --   （按固定的先后摆：pairs 的顺序不保证，两台机器随机数用的先后一岔，服务器的碰撞体和客户端画的石头就对不上）
  for _, side in ipairs({ "atk", "def" }) do
    local B = Map.BASES[side]
    for i = -3, 3 do
      local a = i * 0.36 + (R() - 0.5) * 0.14
      local d = 430 + R() * 330
      local x, z = B.x + sin(a) * d, B.z + B.face * cos(a) * d
      cluster(x, z, pick(BIG), 0.85 + R() * 0.5, 2 + floor(R() * 2), 44)
    end
  end
  -- ③ 整个交战区和界外一圈（到 EXT）：700 格一格，一格里试一处——丘顶、丘肩（比四周高）摆大石头堆 / 石柱（开到后面只露炮塔），
  --   平缓的洼地、坡脚摆几块零散的圆石头；陡的落沙坡上不摆。界外按 edgeW 慢慢变稀（12-06：原来摆到交战区边上一刀切）
  local STEP = 700
  local nc = floor(EXT * 2 / STEP)
  for i = 0, nc - 1 do
    for k = 0, nc - 1 do
      local x = -EXT + (i + 0.05 + R() * 0.9) * STEP   -- 12-06：格子里随便哪儿（原来留着两边各 15%：一排排看得出格子）
      local z = -EXT + (k + 0.05 + R() * 0.9) * STEP
      local roll, roll2, keep = R(), R(), R()
      local sl = slopeAt(x, z)
      if sl < 0.34 and keep < edgeW(x, z) then
        local pr = prominence(x, z, 240)
        if pr > 14 then
          if roll < 0.62 then
            if roll2 < 0.3 then cluster(x, z, pick(TALL), 0.9 + R() * 0.6, 2 + floor(R() * 2), 36)
            else cluster(x, z, pick(BIG), 0.8 + R() * 0.6, 2 + floor(R() * 3), 48) end
          end
        elseif sl < 0.16 then
          if roll < 0.42 then
            if roll2 < 0.45 then cluster(x, z, pick(BIG), 0.7 + R() * 0.5, 1 + floor(R() * 3), 50)
            else cluster(x, z, nil, 1, 3 + floor(R() * 3), 70) end
          end
        elseif roll < 0.3 then
          cluster(x, z, nil, 1, 2 + floor(R() * 3), 60)
        end
      end
    end
  end
  -- ④ 几处大的地标（方山一样的大岩体）：交战区里比四周高得最多的十四个丘顶（12-06 以前 6 × 6 公里里九个）——老远就认得出来，也是制高点上的硬掩体
  do
    local cand = {}
    for x = -ZONE + 500, ZONE - 500, 350 do
      for z = -ZONE + 500, ZONE - 500, 350 do
        if not inBase(x, z, 900) and not nearPoint(x, z, 380) and slopeAt(x, z) < 0.2 then
          table.insert(cand, { x, z, prominence(x, z, 600) })
        end
      end
    end
    table.sort(cand, function(a, b) return a[3] > b[3] end)
    local got = {}
    for _, c in ipairs(cand) do
      if #got >= 14 then break end
      local ok = true
      for _, g in ipairs(got) do
        if (g[1] - c[1]) ^ 2 + (g[2] - c[2]) ^ 2 < 2600 * 2600 then ok = false break end
      end
      if ok then
        table.insert(got, c)
        local q = addRock(c[1], c[2], "butte", 1.25 + R() * 0.5, R() * TAU, true)
        if q then
          for _ = 1, 3 do
            local a, d = R() * TAU, q.r + 14 + R() * 40
            addRock(c[1] + cos(a) * d, c[2] + sin(a) * d, pick(MID), 0.9 + R() * 0.8, R() * TAU)
          end
        end
      end
    end
  end
  -- ⑤ 交战区外整张图零星的岩体（12-06：从天上看一直到雾里都不是光板，交战区不再是一块方的「有东西的地」）：
  --   3200 格一格，挨着交战区那一圈就开始有（和上面 ③ 慢慢变稀的那些接上，中间不空出一道），再往外按大尺度的起伏分出
  --   「多石的一片片」和「光沙丘」（同一张图上有的地方一格里九成有、有的地方一成）；格子里挑三处最平的一处摆一处岩体：
  --   方山一样的大岩体（放大 1.3～2.9 倍：高六七十到两百来格）、一道砂岩矮崖、或者一簇石柱，四周两到五块碎石堆 / 圆石头。
  --   界外 2600 格以内的服务器摆碰撞体（col），再远的只画（坦克开不到；飞机撞上照 Map.rockAt 判：Fly.lua）
  local FC = 3200
  local nf = floor(LIM / FC)
  local OUTER = { "pile", "slab", "pile", "boulder", "round", "slab" }
  for i = -nf, nf - 1 do
    for k = -nf, nf - 1 do
      local roll, kind, sc, yaw, nb = R(), R(), R(), R() * TAU, 2 + floor(R() * 4)
      local bx, bz, bs = 0, 0, 1e9
      for _ = 1, 3 do
        local x = (i + 0.12 + R() * 0.76) * FC
        local z = (k + 0.12 + R() * 0.76) * FC
        local sl = slopeAt(x, z)
        if sl < bs then bx, bz, bs = x, z, sl end
      end
      local rocky = 0.1 + 0.8 * smooth(0.3, 0.72, vnoise(bx / 15000 + 17.3, bz / 15000 - 4.1))
      if bs < 0.2 and roll < rocky * smooth(ZONE + 300, ZONE + 3000, edgeD(bx, bz)) then
        local q
        if kind < 0.55 then q = addRock(bx, bz, "butte", 1.3 + sc * 1.6, yaw, true)
        elseif kind < 0.8 then q = addRock(bx, bz, "slab", 2.2 + sc * 1.6, yaw, true)
        else
          q = addRock(bx, bz, "pillar", 1.4 + sc * 1.1, yaw, true)
          if q then   -- 一簇石柱：旁边再立两三根矮一点的
            for _ = 1, 2 + floor(R() * 2) do
              local a, dd = R() * TAU, q.r * (1.4 + R() * 1.2)
              local q3 = addRock(bx + cos(a) * dd, bz + sin(a) * dd, "pillar", (1.4 + sc * 1.1) * (0.55 + R() * 0.35), R() * TAU)
              if q3 then q3.far = true end
            end
          end
        end
        if q then
          q.far = true
          for _ = 1, nb do
            local a, dd = R() * TAU, q.r + 10 + R() * (60 + q.r * 0.8)
            local q2 = addRock(bx + cos(a) * dd, bz + sin(a) * dd, pick(OUTER), 0.7 + R() * 1.1, R() * TAU)
            if q2 then q2.far = true end
          end
        end
      end
    end
  end
end
Map.ROCK_N = #ROCKS

---------------------------------------------------------------- 石头长在地形里（12-28 第一百零九包后，用户实拍里坡上一颗颗光溜溜的「泥球」）
--   地点里没导入石头模型时，服务器写体素地形的时候按 RockRelief.lua（七种石头实物扫描的高度图）把石头直接写进去：外形是真石头的，
--   表面是 Roblox 官方的岩石材质，和沙地连成一体。原来那些圆球留着当碰撞体（挡车、挡炮弹、寻路都照旧），看不见。
--   只管体素那一块里面的（CORE）；再往外照旧
local RELIEF = nil
local function relief()
  if RELIEF == nil then
    RELIEF = false
    pcall(function()
      local D = require(script.Parent:WaitForChild("RockRelief", 5))
      local B64, n = {}, D.n
      local abc = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
      for i = 1, 64 do B64[string.byte(abc, i)] = i - 1 end
      local out = { n = n, k = {} }
      for _, k in ipairs({ "pile", "butte", "boulder", "pillar", "slab", "column", "round" }) do
        local e, t, j = D[k], table.create(n * n, 0), 0
        for i = 1, #e.d, 4 do
          local a, b, c, d = string.byte(e.d, i, i + 3)
          local x = B64[a] * 262144 + B64[b] * 4096 + (B64[c] or 0) * 64 + (B64[d] or 0)
          for s = 16, 0, -8 do
            j += 1
            if j <= n * n then t[j] = floor(x / 2 ^ s) % 256 end
          end
        end
        out.k[k] = { t = t, R = e.R, top = e.top }
      end
      RELIEF = out
    end)
  end
  return RELIEF or nil
end
-- 这块石头写进地形吗（整块都在体素里面）
function Map.rockInVox(q)
  local C = HT.CORE
  local r = q.r * 1.8 + 8
  return q.x - r > C.x0 and q.x + r < C.x1 and q.z - r > C.z0 and q.z + r < C.z1
end
-- 从 (x0, z0) 起 N × N 列里有石头的列：返回 [i * N + k + 1] = 石头顶的高, 同下标的材质名；没有返回 nil
function Map.rockCols(x0, z0, N, RES)
  local D = relief()
  if not D then return nil end
  local w, n = N * RES, D.n
  local top, mat, seen = nil, nil, {}
  for gx = floor((x0 - 260) / QCELL), floor((x0 + w + 260) / QCELL) do
    for gz = floor((z0 - 260) / QCELL), floor((z0 + w + 260) / QCELL) do
      for _, q in ipairs(qgrid[qkey(gx, gz)] or {}) do
        local e = D.k[q.k]
        local R = e and e.R * q.s
        if e and not seen[q] and q.x + R * 1.42 > x0 and q.x - R * 1.42 < x0 + w and q.z + R * 1.42 > z0 and q.z - R * 1.42 < z0 + w and Map.rockInVox(q) then
          seen[q] = true
          local cy, sy = cos(q.yaw), sin(q.yaw)
          local t, k = e.t, n / (2 * R)
          local name = (q.k == "boulder" or q.k == "round" or q.k == "pile") and "Rock" or "Sandstone"
          local i0, i1 = max(0, floor((q.x - R * 1.42 - x0) / RES)), min(N - 1, floor((q.x + R * 1.42 - x0) / RES))
          local k0, k1 = max(0, floor((q.z - R * 1.42 - z0) / RES)), min(N - 1, floor((q.z + R * 1.42 - z0) / RES))
          for i = i0, i1 do
            local dx = x0 + (i + 0.5) * RES - q.x
            for kk = k0, k1 do
              local dz = z0 + (kk + 0.5) * RES - q.z
              local far = sqrt(dx * dx + dz * dz) / q.r   -- 碰撞体（圆球）外面只留一圈：不然车开到跟前先被抬上碎石
              -- 转回石头自己的朝向（同 CFrame.Angles(0, yaw, 0) 的逆）
              local u, v = (cy * dx - sy * dz + R) * k, (sy * dx + cy * dz + R) * k
              local a, b = floor(u), floor(v)
              if far < 1.3 and a >= 0 and b >= 0 and a < n and b < n then
                local c = t[a * n + b + 1]
                if c > 0 then
                  local y = q.y + (c - 1) / 254 * e.top * q.s * min(1, (1.34 - far) / 0.24)
                  local idx = i * N + kk + 1
                  if not top then top, mat = {}, {} end
                  if y > (top[idx] or -1e9) then top[idx], mat[idx] = y, name end
                end
              end
            end
          end
        end
      end
    end
  end
  return top, mat
end

---------------------------------------------------------------- 打过仗的地方（12-28 第一百零八包）
--   用户「这个游戏的整体让没有震撼3a拟真大作的感觉 / 要那种震撼3a拟真坦克对战的感觉」：图上除了沙子、石头什么都没有，看不出这里在打仗。
--   两边出生点到据点、据点到据点的路上（错开正路两百来格，不挡进攻的路线）各有一处先前打过的战场：一到三辆烧毁的坦克、一片弹坑、履带印；
--   · Map.HULKS：烧毁的坦克 { id, x, y, z, k = "hulk", v 哪一型（VehDefs 的型号）, side, yaw, tur 炮塔朝哪（相对车身）, off 炮塔掀掉没有,
--     r 占地半径, h 高, top 顶, gy 地面高 }——和石头登记在同一张格子表里：寻路绕开、挡视线、挡炮弹（服务器摆的碰撞体：HoggarBuild.lua），画面在客户端（Scars.lua）
--   · Map.SCARS：一处处战场 { x, z, y, r 多大一片, smoke 还在冒烟（几公里外看得见的烟柱）, seed }
--   摆的位置只用自己的随机数，不动上面石头、下面仙人掌的序列
local HULKS, SCARS = {}, {}
Map.HULKS, Map.SCARS = HULKS, SCARS
do
  local R = rng(55127)
  local TAU = math.pi * 2
  local node = { atk = Map.BASES.atk, def = Map.BASES.def, A = P_A, B = P_B, C = P_C, D = P_D, E = P_E }
  local LEGS = { { "atk", "A", 0.56 }, { "atk", "D", 0.5 }, { "A", "B", 0.5 }, { "A", "C", 0.45 }, { "B", "C", 0.52 }, { "C", "D", 0.5 },
    { "B", "E", 0.5 }, { "C", "E", 0.5 }, { "D", "E", 0.5 }, { "def", "E", 0.54 }, { "def", "B", 0.42 } }
  local TYPES = { atk = { "t72b3", "type59", "bmp1", "ztz96", "t64b" }, def = { "m1a1", "m60a3", "leo1a5", "m2a3", "m1a1" } }
  local function addHulk(x, z, v, side, yaw)
    local gy = heightAt(x, z)
    local q = { id = #HULKS + 1, x = x, y = gy, z = z, k = "hulk", v = v, side = side, yaw = yaw, r = 9.5, h = 8, gy = gy, top = gy + 8,
      tur = (R() - 0.5) * 2.4, off = R() < 0.35, seed = floor(R() * 1e6) }
    HULKS[q.id] = q
    local key = qkey(floor(x / QCELL), floor(z / QCELL))
    local l = qgrid[key]
    if not l then l = {} qgrid[key] = l end
    table.insert(l, q)
    return q
  end
  for li, L in ipairs(LEGS) do
    local a, b2 = node[L[1]], node[L[2]]
    local dx, dz = b2.x - a.x, b2.z - a.z
    local len = sqrt(dx * dx + dz * dz)
    local bx, bz, bs = nil, nil, 1e9
    for _ = 1, 14 do   -- 离正路 170～520 格，挑最平的一处
      local t = L[3] + (R() - 0.5) * 0.16
      local o = (170 + R() * 350) * ((R() < 0.5) and -1 or 1)
      local x, z = a.x + dx * t - dz / len * o, a.z + dz * t + dx / len * o
      local sl = slopeAt(x, z)
      if sl < bs and not inBase(x, z, 500) and not nearPoint(x, z, 170) and not rockAt(x, z, 34) then bx, bz, bs = x, z, sl end
    end
    if bx and bs < 0.3 then
      local S = { x = bx, z = bz, y = heightAt(bx, bz), r = 90 + R() * 70, smoke = li % 3 == 1, seed = floor(R() * 1e6), hulks = {} }
      SCARS[#SCARS + 1] = S
      local n = 1 + floor(R() * 2.4)
      local a0 = R() * TAU
      for i = 1, n do
        for _ = 1, 6 do
          local an = a0 + i * TAU / n + (R() - 0.5) * 0.9
          local d = ((n == 1) and 0 or 34) + R() * S.r * 0.75
          local x, z = bx + cos(an) * d, bz + sin(an) * d
          if slopeAt(x, z) < 0.34 and not rockAt(x, z, 14) and not nearPoint(x, z, 60) then
            local side = ((i + li) % 2 == 0) and "atk" or "def"
            local list = TYPES[side]
            S.hulks[#S.hulks + 1] = addHulk(x, z, list[1 + floor(R() * #list) % #list], side, R() * TAU).id
            break
          end
        end
      end
    end
  end
end
-- 残骸的底座（贴着坡、埋进沙里半格多）：服务器的碰撞体、客户端画的都照它摆
function Map.hulkCF(q)
  local e = 7
  local gx = (heightAt(q.x + e, q.z) - heightAt(q.x - e, q.z)) / (2 * e)
  local gz = (heightAt(q.x, q.z + e) - heightAt(q.x, q.z - e)) / (2 * e)
  local up = Vector3.new(-gx, 1, -gz).Unit
  local f0 = Vector3.new(-sin(q.yaw), 0, -cos(q.yaw))
  return CFrame.fromMatrix(Vector3.new(q.x, q.gy - 0.6, q.z), f0:Cross(up).Unit, up)
end
-- 寻路、视线：石头挡路、挡视线（房子没有了）
function Map.navBlocked(x, z) return rockAt(x, z, 10) ~= nil end
function Map.segBlocked(ax, az, bx, bz, pad)
  -- 原来：沿线每 10 格取一个点（t = k / n），每个点问一次 rockAt。12-02 卡顿排查（服务器上电脑车寻路每步都问，服务器脚本里最热的一处）：
  --   等价的算法——先把线段范围里（加上 pad 和石头最大占地 60，同 rockAt 找的范围）格子里的石头挑出来（通常一两块，没有就不挡），
  --   每块石头只看离它最近的那两三个取样点（同样的取样点、同样的比法：点到线上的距离平方随 t 是开口向上的抛物线，最近的取样点就在投影两边）。
  --   占地半径不超过 60 的石头（rockAt 按这个找）这样算和原来逐点问一模一样；碰到更大的、或者线段太长（范围超过 64 格），照旧逐点问
  pad = pad or 8
  local dx, dz = bx - ax, bz - az
  local L = sqrt(dx * dx + dz * dz)
  local n = max(1, floor(L / 10))
  local m = pad + 60
  local g0, g1 = floor((min(ax, bx) - m) / QCELL), floor((max(ax, bx) + m) / QCELL)
  local h0, h1 = floor((min(az, bz) - m) / QCELL), floor((max(az, bz) + m) / QCELL)
  local function sampled()   -- 原来的逐点问
    for q = 0, n do
      local t = q / n
      if rockAt(ax + dx * t, az + dz * t, pad) then return true end
    end
    return false
  end
  if (g1 - g0 + 1) * (h1 - h0 + 1) > 64 then return sampled() end
  local LL = L * L
  -- 取样点都在线段的外框里：外框四边各放 rr（再多一点点，盖住浮点误差）都框不住的石头，x 或 z 上就差了 rr 以上，哪个取样点都碰不到它——
  --   不用找最近的点（12-02：扫的格子比线段宽 60 多格，扫到的石头大多在框外）
  local x0, x1, z0, z1 = min(ax, bx) - 1e-6, max(ax, bx) + 1e-6, min(az, bz) - 1e-6, max(az, bz) + 1e-6
  for gx = g0, g1 do
    for gz = h0, h1 do
      local l = qgrid[qkey(gx, gz)]
      if l then
        for _, q in ipairs(l) do
          -- 占地半径超过 60 的大石头：rockAt 按 60 找，贴边的取样点会漏看它——照原来逐点问，结果才一样
          if q.r > 60 then return sampled() end
          local rr = q.r + pad
          local qx, qz = q.x, q.z
          if qx > x0 - rr and qx < x1 + rr and qz > z0 - rr and qz < z1 + rr then
            local kc = (LL > 1e-12) and floor(((qx - ax) * dx + (qz - az) * dz) / LL * n) or 0
            if kc < 0 then kc = 0 elseif kc > n then kc = n end
            for k = max(0, kc - 1), min(n, kc + 2) do
              local t = k / n
              local ex, ez = ax + dx * t - qx, az + dz * t - qz
              if ex * ex + ez * ez < rr * rr then return true end
            end
          end
        end
      end
    end
  end
  return false
end
function Map.lineClear(a, b, step)
  step = step or 12
  local dv = b - a
  local L = dv.Magnitude
  local n = max(1, floor(L / step))
  for i = 1, n - 1 do
    local p = a + dv * (i / n)
    if heightAt(p.X, p.Z) > p.Y then return false end
    local q = rockAt(p.X, p.Z, 0)
    if q and p.Y < q.top - 2 then return false end
  end
  return true
end

---------------------------------------------------------------- 材质：整张图都是沙
function Map.material() return MAT.Sand end
function Map.underMat() return MAT.Sand end
function Map.farSeaOk() return false end

---------------------------------------------------------------- 写地形（World.lua 用）
--   体素只写坦克战场那一块（COLL：±10240），按真高度写一层壳（Map.shellCol / hollowAt：从地面往下 SHELL 格，底下是空的）——
--   沙丘从 12 格到八百多格高，整列填实心要几十亿个体素；壳够厚（24 格：弹坑最深 5.5 格、核爆坑 14 格都挖不穿），
--   底下垫着远处地形的光滑网格（沉 5 格：Client/DuneTiles.lua），远处体素不画的地方也不露空
local CH = 256
Map.SHELL = 24
Map.COLL = { x0 = HT.CORE.x0, x1 = HT.CORE.x1, z0 = HT.CORE.z0, z1 = HT.CORE.z1 }
local function inColl(x0, z0)
  local C = Map.COLL
  return x0 >= C.x0 and x0 + CH <= C.x1 and z0 >= C.z0 and z0 + CH <= C.z1
end
function Map.chunkKind(x0, z0)
  if not inColl(x0, z0) then return "none" end
  return "relief"
end
function Map.shellCol() return true end
function Map.hollowAt() return true end
-- 开服先写两边出生点一带，再据点；别的在后台
Map.CORE = { x = 0, z = 0, r = 4000 }
Map.CORES = {}
for _, side in ipairs({ "atk", "def" }) do table.insert(Map.CORES, { x = Map.BASES[side].x, z = Map.BASES[side].z, r = 1500 }) end
Map.HOTS = {}
for _, c in ipairs(Map.CORES) do table.insert(Map.HOTS, c) end
for _, p in ipairs(Map.POINTS) do table.insert(Map.HOTS, { x = p.x, z = p.z, r = 900 }) end
table.insert(Map.HOTS, { x = 0, z = 0, r = 4200 })
function Map.landBoxes() return { { HT.CORE.x0, HT.CORE.z0, HT.CORE.x1, HT.CORE.z1 } } end
-- 坦克的小地图 / 大地图（M）：8 × 8 公里的交战区（界在 ±11200）再带界外一圈 1088 格——照战雷，界外画红色斜线（MapUI.lua）
Map.UIBOX = { x0 = -12288, z0 = -12288, x1 = 12288, z1 = 12288 }
-- 开飞机时的地图（M 图、小地图）：整张 65 × 65 公里（照战雷：飞机看整个空域，坦克只看坦克那一块）
Map.AIRBOX = { x0 = -91000, z0 = -91000, x1 = 91000, z1 = 91000 }
Map.NAVBOX = { x0 = -11264, z0 = -11264, x1 = 11264, z1 = 11264 }   -- 电脑车寻路的网格：盖住交战区
Map.NAVCELL = 64

---------------------------------------------------------------- 仙人掌、枯树、枯灌木（Map.TREES）：撞得倒、炸得倒、打得断（Trees.lua）
--   { id, x, y, z, k 模型键, s 缩放, yaw, r 碰得到的半径（格：树干；一丛的按外沿）, h 高 }；按 64 格的格子登记。交战区里，界外慢慢变稀（到 TEXT：12-06）。
--   洼地、坡脚（有一点水汽的地方）枯树、枯灌木多；开阔的缓坡上是一棵棵仙人掌（柱状的大仙人掌、分叉的、一丛丛矮的）；陡的落沙坡上不长
local TREES = {}
Map.TREES = TREES
local TCELL = 64
Map.TREE_CELL = TCELL
local tgrid = {}
local function tkey(gx, gz) return (gx + 1024) * 4096 + (gz + 1024) end
-- 各种的高（格，缩放 1）、碰得到的半径：Scenery.lua 照同一张表画
--   12-12 用户「仙人掌交互逻辑很奇怪」：半径原来都按中间那根主干算——一丛柱子（cactus2，外圈的柱子离中心 3 格多）、矮胖的一丛（cactus3，
--   外沿离中心 7 格）车身穿进去好几格才碰上；现在按模型贴地那一圈的外沿（稍往里一点，碰上的时候车身正好挨着）
local TH = { cactus1 = 30, cactus2 = 24, cactus3 = 9, deadtree1 = 22, deadtree2 = 16, deadbush = 6 }
local TR = { cactus1 = 1.6, cactus2 = 4.4, cactus3 = 6.4, deadtree1 = 1.0, deadtree2 = 0.8, deadbush = 0.4 }
Map.TREE_KEYS = { "cactus1", "cactus2", "cactus3", "deadtree1", "deadtree2", "deadbush" }
Map.TREE_H = TH
local function addTree(x, z, k, s, yaw)
  local id = #TREES + 1
  local t = { id = id, x = x, y = heightAt(x, z) - 0.3, z = z, k = k, s = s, yaw = yaw, h = (TH[k] or 20) * s, r = (TR[k] or 1) * s + 0.3 }
  TREES[id] = t
  local key = tkey(floor(x / TCELL), floor(z / TCELL))
  local l = tgrid[key]
  if not l then l = {} tgrid[key] = l end
  table.insert(l, t)
  return t
end
local function nearTree(x, z, r)
  local g0, g1 = floor((x - r) / TCELL), floor((x + r) / TCELL)
  local h0, h1 = floor((z - r) / TCELL), floor((z + r) / TCELL)
  for gx = g0, g1 do
    for gz = h0, h1 do
      local l = tgrid[tkey(gx, gz)]
      if l then
        for _, t in ipairs(l) do
          if (t.x - x) ^ 2 + (t.z - z) ^ 2 < r * r then return true end
        end
      end
    end
  end
  return false
end
do
  local R = rng(73311)
  local TAU = math.pi * 2
  local function try(x, z, k, s, gap)
    if abs(x) > TEXT or abs(z) > TEXT then return false end
    if inBase(x, z, 40) or nearPoint(x, z, 20) then return false end
    if rockAt(x, z, 6) or nearTree(x, z, gap) then return false end
    if slopeAt(x, z) > 0.4 then return false end
    addTree(x, z, k, s, R() * TAU)
    return true
  end
  -- 320 格一格：一格里一处「有东西长」的地方，按地势定长什么、长几棵；界外按 edgeW 慢慢变稀，到 TEXT 没有（12-06）
  local STEP = 320
  local nc = floor(TEXT * 2 / STEP)
  for i = 0, nc - 1 do
    for k = 0, nc - 1 do
      local x = -TEXT + (i + 0.1 + R() * 0.8) * STEP
      local z = -TEXT + (k + 0.1 + R() * 0.8) * STEP
      local roll = R()
      local sl = slopeAt(x, z)
      if sl < 0.36 and roll < 0.5 * edgeW(x, z, ZONE - 600, TEXT) then
        -- 洼不洼：比四周 200 格一圈低的算洼地
        local s8 = 0
        for q = 0, 7 do s8 += heightAt(x + cos(q * TAU / 8) * 200, z + sin(q * TAU / 8) * 200) end
        local low = s8 / 8 - heightAt(x, z)
        if low > 6 and sl < 0.2 then
          -- 洼地：一小片枯树、枯灌木
          local n = 2 + floor(R() * 4)
          for _ = 1, n do
            local a, d = R() * TAU, R() * 70
            local r2 = R()
            local kk = (r2 < 0.3) and "deadtree1" or ((r2 < 0.55) and "deadtree2" or "deadbush")
            try(x + cos(a) * d, z + sin(a) * d, kk, 0.75 + R() * 0.6, 12)
          end
        else
          -- 缓坡、丘顶：仙人掌（大的一两棵，旁边偶尔一丛矮的）
          local r2 = R()
          try(x, z, (r2 < 0.5) and "cactus1" or "cactus2", 0.7 + R() * 0.65, 16)
          if R() < 0.5 then
            local a, d = R() * TAU, 14 + R() * 40
            try(x + cos(a) * d, z + sin(a) * d, (R() < 0.5) and "cactus3" or "cactus2", 0.7 + R() * 0.6, 12)
          end
          if R() < 0.2 then
            local a, d = R() * TAU, 20 + R() * 50
            try(x + cos(a) * d, z + sin(a) * d, "deadtree2", 0.7 + R() * 0.5, 12)
          end
        end
      end
    end
  end
  -- 大石头脚下背风处：偶尔一棵枯树 / 一丛矮仙人掌
  for _, q in ipairs(ROCKS) do
    if q.r > 14 and R() < 0.35 then
      local a, d = R() * TAU, q.r + 8 + R() * 16
      try(q.x + cos(a) * d, q.z + sin(a) * d, (R() < 0.5) and "deadtree2" or "cactus3", 0.7 + R() * 0.5, 10)
    end
  end
end
Map.TREE_N = #TREES
function Map.treesNear(x, z, r, out)
  out = out or {}
  table.clear(out)
  local g0, g1 = floor((x - r) / TCELL), floor((x + r) / TCELL)
  local h0, h1 = floor((z - r) / TCELL), floor((z + r) / TCELL)
  for gx = g0, g1 do
    for gz = h0, h1 do
      local l = tgrid[tkey(gx, gz)]
      if l then
        for _, t in ipairs(l) do
          if (t.x - x) ^ 2 + (t.z - z) ^ 2 < (r + t.r) ^ 2 then table.insert(out, t) end
        end
      end
    end
  end
  return out
end
function Map.treesInCell(cx, cz) return tgrid[tkey(cx, cz)] or {} end

return Map

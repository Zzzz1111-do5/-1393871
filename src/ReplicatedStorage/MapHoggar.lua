--!native
--!optimize 2
-- 全面大战场地图「阿哈加尔」（ReplicatedStorage.MapHoggar，地图 id "hoggar"）：撒哈拉的沙丘海。纯数学，服务器、客户端算出来一样
--   第三版（12-01 夜）。用户：「你就把这个地形当成8x8平方公里 然后 复制套用得了」「总之在能渲染非常远的基础上我不想看到任何棱角」
--   「两边交战的地图我觉得也是从简 但是地形多变然后有点可以交互的仙人掌和枯木就行 以及像战雷那样你从sketch找一些大石头放上去
--   让坦克交战打起来有意思」「我想驾驶坦克的时候 能够渲染出整个战区的石头」——
--   · 地形：整张图（65 × 65 公里）就是沙丘地块一块接一块平铺（HoggarTerrain / DuneTile），坦克交战区（6 × 6 公里，四周看不见的墙在 ±8400）
--     里也一点不改——远处的光滑网格、近处的体素、判撞地的高度是同一张面；交战区里从洼地（高 12 格）到丘顶（八百多格）都有
--   · 原来谷里那一套（村子、清真寺、大坝、老堡、路、桥、干河、战壕、沙袋、废车、椰枣林）都拿掉了：只留两边的出生点、五个据点
--   · 掩体：摆上去的大石头（Map.ROCKS：Sketchfab 上 CC BY 的石头模型，RockMeta.lua）——据点四周一圈、出生点前面一道、丘顶和丘肩上
--     （车体隐蔽的位置）、洼地里零散几堆；只摆在交战区里（外面只有飞机去，当不了掩体）。服务器摆碰撞（HoggarBuild.lua），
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
Map.R = 12288          -- 地图（坦克那一块）的范围
Map.PLAY = 88000       -- 飞机的作战区：整张图 65 × 65 公里（±91000 格，边上留 3000 格掉头）
Map.SEA_R = 10240      -- 体素地形只写坦克战场那一块（HT.CORE：±10240）；外面是客户端画的远处地形（光滑网格 / 楔形零件）
Map.SEA_LIM = 0
Map.SEA_DEPTH = 60
Map.WATER_COLOR = Color3.fromRGB(52, 92, 84)
Map.SHELF = 0
Map.MAXH = HT.MAXH     -- 最高的地形（Map.rayGround 只在这以下一步步找落点）
Map.RES = 4
Map.UNDERLAY_FOLLOW = true
Map.UNDER_MAT = Enum.Material.Sand
-- 地形版本（World.bake 烘焙地形 / World.terrain 开服对版本）：地形一改就换一个
Map.TERRAIN_VER = "1201p"   -- 第三版：整张图沙丘地块（地块对着地图 5,7），体素只写一层壳
Map.CEIL = 22400       -- 飞机最高飞到多高（8 公里）
Map.HALF = 12000
local PLAIN = HT.PLAIN
Map.PLAIN = PLAIN
Map.ZONE = HT.ZONE     -- 交战区半边长：四周看不见的墙（HoggarBuild.lua）
-- 客户端远处那圈平地（Scenery.lua）：沉在沙丘最低处的底下
Map.FAR = { color = Color3.fromRGB(238, 192, 112), mat = "Sand", y = PLAIN - 16 }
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
function Map.voxelHeight(x, z) return heightAt(x, z) end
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

---------------------------------------------------------------- 大石头（Map.ROCKS）
--   { id, x, y 底面埋到哪, z, k 模型键（RockMeta）, s 缩放, yaw, r 占地半径（格）, h 露出地面多高（格）, top 顶面的高 }
--   硬掩体：坦克开不上去、炮弹打不穿（服务器摆的碰撞体）。按 128 格的格子登记：寻路、视线、摆树都问 Map.rockAt
local ROCKS = {}
Map.ROCKS = ROCKS
local QCELL = 128
local qgrid = {}
local function qkey(gx, gz) return (gx + 1024) * 4096 + (gz + 1024) end
local ZONE = HT.ZONE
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
local function addRock(x, z, k, s, yaw, force)
  local m = RM[k]
  if not m then return nil end
  if abs(x) > ZONE - 120 or abs(z) > ZONE - 120 then return nil end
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
  ROCKS[q.id] = q
  local key = qkey(floor(x / QCELL), floor(z / QCELL))
  local l = qgrid[key]
  if not l then l = {} qgrid[key] = l end
  table.insert(l, q)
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
  -- ③ 整个交战区：700 格一格，一格里试一处——丘顶、丘肩（比四周高）摆大石头堆 / 石柱（开到后面只露炮塔），
  --   平缓的洼地、坡脚摆几块零散的圆石头；陡的落沙坡上不摆
  local STEP = 700
  local nc = floor(ZONE * 2 / STEP)
  for i = 0, nc - 1 do
    for k = 0, nc - 1 do
      local x = -ZONE + (i + 0.15 + R() * 0.7) * STEP
      local z = -ZONE + (k + 0.15 + R() * 0.7) * STEP
      local roll, roll2 = R(), R()
      local sl = slopeAt(x, z)
      if sl < 0.34 then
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
  -- ④ 几处大的地标（方山一样的大岩体）：交战区里比四周高得最多的几个丘顶——老远就认得出来，也是制高点上的硬掩体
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
      if #got >= 9 then break end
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
end
Map.ROCK_N = #ROCKS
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
Map.UIBOX = { x0 = -9000, z0 = -9000, x1 = 9000, z1 = 9000 }   -- 6 × 6 公里的交战区（墙在 ±8400）
-- 开飞机时的地图（M 图、小地图）：整张 65 × 65 公里（照战雷：飞机看整个空域，坦克只看坦克那一块）
Map.AIRBOX = { x0 = -91000, z0 = -91000, x1 = 91000, z1 = 91000 }
Map.NAVBOX = { x0 = -8448, z0 = -8448, x1 = 8448, z1 = 8448 }
Map.NAVCELL = 64

---------------------------------------------------------------- 仙人掌、枯树、枯灌木（Map.TREES）：撞得倒、炸得倒、打得断（Trees.lua）
--   { id, x, y, z, k 模型键, s 缩放, yaw, r 树干半径（格）, h 高 }；按 64 格的格子登记。只在交战区里（外面只有飞机去）。
--   洼地、坡脚（有一点水汽的地方）枯树、枯灌木多；开阔的缓坡上是一棵棵仙人掌（柱状的大仙人掌、分叉的、一丛丛矮的）；陡的落沙坡上不长
local TREES = {}
Map.TREES = TREES
local TCELL = 64
Map.TREE_CELL = TCELL
local tgrid = {}
local function tkey(gx, gz) return (gx + 1024) * 4096 + (gz + 1024) end
-- 各种的高（格，缩放 1）、树干半径：Scenery.lua 照同一张表画
local TH = { cactus1 = 30, cactus2 = 24, cactus3 = 9, deadtree1 = 22, deadtree2 = 16, deadbush = 6 }
local TR = { cactus1 = 1.5, cactus2 = 1.3, cactus3 = 1.6, deadtree1 = 1.0, deadtree2 = 0.8, deadbush = 0.4 }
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
    if abs(x) > ZONE - 60 or abs(z) > ZONE - 60 then return false end
    if inBase(x, z, 40) or nearPoint(x, z, 20) then return false end
    if rockAt(x, z, 6) or nearTree(x, z, gap) then return false end
    if slopeAt(x, z) > 0.4 then return false end
    addTree(x, z, k, s, R() * TAU)
    return true
  end
  -- 320 格一格：一格里一处「有东西长」的地方，按地势定长什么、长几棵
  local STEP = 320
  local nc = floor(ZONE * 2 / STEP)
  for i = 0, nc - 1 do
    for k = 0, nc - 1 do
      local x = -ZONE + (i + 0.1 + R() * 0.8) * STEP
      local z = -ZONE + (k + 0.1 + R() * 0.8) * STEP
      local roll = R()
      local sl = slopeAt(x, z)
      if sl < 0.36 and roll < 0.5 then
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

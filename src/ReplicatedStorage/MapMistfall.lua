--!native
--!optimize 2
-- 全面大战场地图《雾冠河谷》（ReplicatedStorage.MapMistfall，地图 id "mistfall"）：纯查表，服务器、客户端算出来一样
--   用户 12-21「看最新提交 新版本然后完善」：codex 那天提交了一张雨林河谷（Mistfall_Rainforest，自带「坦克对直升机」的小玩法）。
--   这里把它接进全面大战场当第三张图——地形、石头、树照它的原样，玩法换成游戏自己的（三点统治、出击、电脑、所有载具）。
--   · 一条河从北边的瀑布往南流进海；河谷东西 ±1130 格、南北 ±776 格能开车（约 800 × 550 米，近战图），北边是五百格高的山，
--     东、西、南三面是海。1 米 = 2.8 格（同全游戏），不缩放
--   · 地形：MistfallTerrain（codex 的高度表，一格不差）。它的水面在 20 格，游戏里水面一律 y = 0：整张图往下挪了 20 格
--   · 河能蹚：Map.WADE——水深 4.8 格（1.7 米）以内车开得过去（别的图是 2.5 格；Drive.lua、AIVeh.lua、Nav.lua 问它）。
--     codex 的六条路线里四条要蹚水（最深 4 格）；中间那个据点在河心的沙洲上
--   · 据点：A 双帘瀑布（北）、B 榕心洲（河心）、C 白沙湾（南），三点统治；两边基地一西一东，各两处出车位（北 / 南）
--   · 石头、大树的树干、石柱（codex 标了碰撞的零件里撞不倒的 2125 个）：位置在 MistfallMeta.col，服务器 MistfallBuild 照着摆看不见的
--     碰撞体；这里只管寻路、视线要问的那一套（按占地的圆算）
--   · 小树、椰树（710 棵，MistfallMeta.trees）：撞得倒、炸得倒、打得断（Map.TREES + Trees.lua，同别的图）；倒下去的样子归 Client/MistfallView.lua
--   · 大灌木（1493 丛，MistfallMeta.soft）：不挡车不挡弹，挡视线——电脑隔着灌木丛看不见人（Map.lineClear）
--   接口同 MapVermilion（height / ground / material / POINTS / BASES / chunkKind……），Map.use("mistfall") 换进 Map 表
local Map = {}
local RS = script.Parent
local abs, sin, cos, sqrt, max, min, floor = math.abs, math.sin, math.cos, math.sqrt, math.max, math.min, math.floor
local MT = require(RS:WaitForChild("MistfallTerrain"))
local META = require(RS:WaitForChild("MistfallMeta"))
Map.MT, Map.META = MT, META

local function clamp(v, a, b) return v < a and a or (v > b and b or v) end
local function smooth(a, b, v) local t = clamp((v - a) / (b - a), 0, 1) return t * t * (3 - 2 * t) end
local function lerp(a, b, t) return a + (b - a) * t end
Map.clamp, Map.smooth, Map.lerp = clamp, smooth, lerp

Map.NAME = "mistfall"
Map.MISTFALL = true
Map.OWN_FLORA = true   -- 树、灌木、石头是地点文件里 codex 摆的零件：Scenery 不另撒石头、不画 Map.TREES
Map.CONQUEST = true    -- 三点统治（Round.lua conquest()）
Map.LANDONLY = true    -- 不打登陆战
Map.GRASS = true       -- 草地照写 Grass（地点文件的 Terrain 开了草叶就长草）
Map.NOMIDAF = true
Map.FOB_NONE = true    -- 两边不盖基地：出生区是河谷两头的两块平地
Map.NO_PEBBLES = true
Map.FORTS_NONE = true
Map.WADE = 4.8         -- 水深这么多格以内车能蹚过去（1.7 米；codex 自己的玩法里是 5.35 格）
local K, HK = 1, 1
Map.K, Map.HK = K, HK
Map.ZONE = 1180        -- 交战区半边长（东西）：河谷 ±1130；南北靠北边的山、南边的海自己拦着
Map.R = 2048           -- 地面车、炮弹能到的半边长（体素地形就写到这）
Map.PLAY = 9000        -- 飞机的作战区（外面是海）
Map.SEA_R = 2048       -- 体素地形写 ±2048（高度表盖的那一块 + 外面一圈海；2048 的倍数，接得上远处那圈海面）
Map.SEA_LIM = 0
Map.SEA_DEPTH = 30
Map.WATER_COLOR = Color3.fromRGB(29, 109, 106)      -- codex 调的河水
Map.WATER = { tr = 0.44, refl = 0.36, wave = 0.14, speed = 11 }
Map.SEA_FAR_COLOR = Color3.fromRGB(26, 96, 98)      -- 远处那圈海面（Scenery）
Map.SHELF = 0
Map.MAXH = MT.MAXH
Map.RES = 4
Map.UNDERLAY_FOLLOW = true
Map.UNDER_MAT = Enum.Material.Rock
Map.TERRAIN_VER = "mf102a"   -- 地形版本（烘焙对版本）：高度表、材质一改就换
-- 地点文件里的地形是离线写好的（tools/mistfall：照 codex 的格式重新生成，水面挪到 0）。引擎认不认没法离线验证——
--   开服时打几条射线核对（World.terrain），对不上就照老办法现写
Map.BAKE_CHECK = true
Map.CEIL = 4000        -- 飞机最高飞到多高（山最高 490 格）
Map.HALF = 1280
Map.PLAIN = 12
Map.BUILD = "MistfallBuild"
Map.RANGE_LAZY = true  -- 试驾不在这张图上（太小，摆不下靶道）；训练场区块等有人点试驾才建（init.server.lua）
-- 固定翼在自己一侧后方的海上、带速度朝河谷飞：后方 6000 格，海拔 1500 格（轰炸机 2200）
Map.AIR_START = { back = 6000, h = 1200, hBomber = 1800, spread = 400, alt = 1500, altBomber = 2200 }
function Map.farTol() return 0 end
-- 天气（服务器 Battle.lua 的暴风雨那一套，这张图自己的参数）：雨林里的阵雨——开战一分半到四分钟来第一阵，一阵 55～100 秒，
--   过后隔四到七分钟再来；雨不大（强度最多 0.4：不打闪，雾近一点、云厚一点）。codex 自己的工程里也是「偶尔一阵暖雨」
Map.STORM = { chance = 1, at = { 90, 240 }, dur = { 55, 100 }, ramp = 16, kmax = 0.4, every = { 240, 420 } }

local MAT = Enum.Material
local RGB = Color3.fromRGB
Map.COLORS = {}
for k, c in pairs(MT.COLORS) do Map.COLORS[k] = RGB(c[1], c[2], c[3]) end

---------------------------------------------------------------- 地形
local terrainH = MT.height
function Map.height(x, z) return terrainH(x, z), 1e9 end
function Map.ground(x, z) return terrainH(x, z) end
function Map.groundAir(x, z) return terrainH(x, z) end
function Map.voxelHeight(x, z) return terrainH(x, z) end
function Map.terrain(x, z) return terrainH(x, z) end
function Map.peakLive() return true end
function Map.isLand(x, z) return terrainH(x, z) > 0.4 end
local function slopeAt(x, z)
  local gx, gz = MT.grad(x, z)
  return sqrt(gx * gx + gz * gz)
end
Map.slope = slopeAt
function Map.onIce() return false end
local MATS = { MAT.Sand, MAT.Rock, MAT.Grass, MAT.Slate, MAT.Limestone, MAT.LeafyGrass, MAT.Ground, MAT.Mud }
local matIndex = MT.matIndex
function Map.material(x, z) return MATS[matIndex(x, z)] end
Map.matName = MT.matName
function Map.underMat(top)
  if top == MAT.Grass or top == MAT.LeafyGrass or top == MAT.Ground or top == MAT.Mud or top == MAT.Sand then return MAT.Ground end
  return MAT.Rock
end
function Map.farSeaOk() return true end
function Map.inWater(x, z) return terrainH(x, z) < -1.5 end
function Map.riverDist(x, z) return (terrainH(x, z) < 0) and 0 or 1e9 end

---------------------------------------------------------------- 路（codex 的六条进攻路线 + 十二条岔路）：小地图上画、电脑车问
Map.ROADS = {}
local SEGS = {}
local RCELL, rgrid = 64, {}
local function rkey(gx, gz) return (gx + 512) * 2048 + (gz + 512) end
for _, key in ipairs({ "roads", "links" }) do
  for _, ln in ipairs(META[key]) do
    local r = { x = {}, z = {}, main = key == "roads" }
    for i, p in ipairs(ln) do
      r.x[i], r.z[i] = p[1], p[2]
      if i > 1 then
        local s = { ln[i - 1][1], ln[i - 1][2], p[1], p[2] }
        SEGS[#SEGS + 1] = s
        for gx = floor((min(s[1], s[3]) - 12) / RCELL), floor((max(s[1], s[3]) + 12) / RCELL) do
          for gz = floor((min(s[2], s[4]) - 12) / RCELL), floor((max(s[2], s[4]) + 12) / RCELL) do
            local kk = rkey(gx, gz)
            local l = rgrid[kk]
            if not l then l = {} rgrid[kk] = l end
            l[#l + 1] = s
          end
        end
      end
    end
    Map.ROADS[#Map.ROADS + 1] = r
  end
end
Map.ROAD_SEGS = SEGS
-- 离最近的路多远（12 格以外不管：返回 1e9）
function Map.roadDist(x, z)
  local l = rgrid[rkey(floor(x / RCELL), floor(z / RCELL))]
  if not l then return 1e9 end
  local best = 1e9
  for i = 1, #l do
    local s = l[i]
    local dx, dz = s[3] - s[1], s[4] - s[2]
    local t = clamp(((x - s[1]) * dx + (z - s[2]) * dz) / (dx * dx + dz * dz), 0, 1)
    local ex, ez = x - s[1] - dx * t, z - s[2] - dz * t
    local d = sqrt(ex * ex + ez * ez)
    if d < best then best = d end
  end
  return best <= 12 and best or 1e9
end
function Map.onRoad(x, z) return Map.roadDist(x, z) <= 7 end
function Map.roadNear() return nil end

---------------------------------------------------------------- 两边的出生区
--   攻方在西（面朝东）、守方在东（面朝西）。codex 在河谷两头各留了一块平地（x = ∓820…∓1000、z = ±120，高 28 格）：
--   分成北、南两处出车位（各三个地面车位、一个直升机位）——北边的离 A 近、南边的离 C 近（出击页那一行「出生区」）
local FOB = {
  camp = { x0 = -100, x1 = 100, z0 = -120, z1 = 120 },
  runway = { lz = 140, len = 240, wid = 60 },
  motor = { lx = 0, lz = -40 },
  heli = { lx = 0, lz = 84 },
  spawn = { lx = 0, lz = 20 },
  air = { lx = 0, lz = 140 },
  rect = { x0 = -100, x1 = 100, z0 = -120, z1 = 120 },
}
Map.FOB = FOB
Map.BASES = {
  atk = { x = -900, z = 0, yaw = -math.pi / 2, fx = 1, fz = 0, zones = { { x = -900, z = -64, id = "n" }, { x = -900, z = 64, id = "s" } } },
  def = { x = 900, z = 0, yaw = math.pi / 2, fx = -1, fz = 0, zones = { { x = 900, z = -64, id = "n" }, { x = 900, z = 64, id = "s" } } },
}
local function baseW(B, lx, lz)
  local c, s = cos(B.yaw), sin(B.yaw)
  return B.x + lx * c + lz * s, B.z - lx * s + lz * c
end
Map.baseW = baseW
Map.PADS = { atk = { veh = {}, heli = {} }, def = { veh = {}, heli = {} } }
for _, side in ipairs({ "atk", "def" }) do
  local B = Map.BASES[side]
  B.side = side
  B.face = (side == "atk") and -1 or 1   -- 老接口（南北向的图用）；这张图看 fx / fz
  local function at(lx, lz) local x, z = baseW(B, lx, lz) return { x = x, z = z } end
  B.camp = { x = B.x, z = B.z }
  B.motor = { x = B.x + B.fx * 40, z = B.z }
  B.heli = { x = B.x - B.fx * 84, z = B.z }
  B.spawn = { x = B.x - B.fx * 20, z = B.z }
  B.spawns = {}
  for zi, Zn in ipairs(B.zones) do
    for i = -1, 1 do
      table.insert(Map.PADS[side].veh, { x = Zn.x + B.fx * 40, z = Zn.z + i * 32, zone = zi })
      table.insert(B.spawns, { x = Zn.x - B.fx * 20, z = Zn.z + i * 14 })
    end
    table.insert(Map.PADS[side].heli, { x = Zn.x - B.fx * 84, z = Zn.z, zone = zi })
    Zn.rect = { x0 = Zn.x - 110, x1 = Zn.x + 100, z0 = Zn.z - 62, z1 = Zn.z + 62 }
    if side == "def" then Zn.rect.x0, Zn.rect.x1 = Zn.x - 100, Zn.x + 110 end
  end
  B.airSpawn = at(FOB.air.lx, FOB.air.lz)
  B.airSpawns = {}
  for i = 0, 7 do table.insert(B.airSpawns, at(FOB.air.lx + (i - 3.5) * 14, FOB.air.lz)) end
  local rx, rz = baseW(B, 0, FOB.runway.lz)
  B.airfield = { x = rx, z = rz, len = FOB.runway.len, wid = FOB.runway.wid, rot = 0, team = side }
  B.rect = { x0 = B.x - 110, x1 = B.x + 110, z0 = B.z - 126, z1 = B.z + 126 }
end
Map.REDBASE = Map.BASES.atk.camp
Map.AFIELD2 = Map.BASES.atk.airfield
Map.CAMP = Map.BASES.def.camp
Map.CAMP_ATK = Map.BASES.atk.camp
Map.AFIELD3 = Map.BASES.def.airfield
Map.AIRFIELD = Map.AFIELD3
local function inBase(x, z, m)
  m = m or 0
  for _, side in ipairs({ "atk", "def" }) do
    local r = Map.BASES[side].rect
    if x > r.x0 - m and x < r.x1 + m and z > r.z0 - m and z < r.z1 + m then return true end
  end
  return false
end
Map.inBase = inBase
function Map.flatW(x, z) return inBase(x, z, 0) and 1 or 0 end
Map.FLAT = {}

---------------------------------------------------------------- 据点（codex 的三个区）
local NAMES = { A = "falls", B = "isle", C = "bay" }
Map.POINTS = {}
for i, s in ipairs(META.sectors) do
  Map.POINTS[i] = { id = s[1], x = s[3], z = s[5], y = terrainH(s[3], s[5]), name = NAMES[s[1]] or string.lower(s[1]), title = s[2] }
end
Map.POINT_R = 70
Map.POINT_NO_BAGS = true   -- 据点不摆沙袋圈（林子里地方小，一圈沙袋把路堵了）
function Map.pointR() return nil end
function Map.pointHold() return nil end
local P_B = Map.POINTS[2]
Map.TOWN = { x = P_B.x, z = P_B.z, y = P_B.y }
Map.PORT = Map.TOWN
Map.COMMAND = { x = P_B.x, z = P_B.z, y = P_B.y }
Map.FLEET, Map.BEACHES, Map.LANDINGS, Map.ISLES, Map.CAPES = {}, {}, {}, {}, {}
Map.BARGE = nil
function Map.landingOf() return nil end
function Map.landOf() return "main" end
function Map.beachAt() return nil end
function Map.coastS() return nil end
function Map.coastN() return nil end
function Map.inHarbor() return false end
Map.SEGS, Map.POLYS, Map.GALLERIES = {}, {}, {}
Map.RAIL_YARD = nil
Map.CIV, Map.CIV_DIMS = {}, {}
Map.CRATERS, Map.TRENCH = {}, {}
Map.PROPS = { sandbag = {}, wire = {}, fence = {}, pole = {}, logs = {}, hay = {}, wreck = {} }
Map.PEAKS, Map.SPIRES, Map.STARTS = {}, {}, {}
function Map.peakH() return nil end
Map.BLD, Map.BLD_DOWN = {}, {}

---------------------------------------------------------------- 挡东西的零件（石头、大树的树干、石柱）：按占地的圆记，寻路、视线、挑位置问
--   Map.OBS[i] = { id, k 种（1 石灰岩、2 大树、5 石柱）, x, z, r 占地半径, y0 底, top 顶 }
local OBS = {}
Map.OBS = OBS
local OCELL, ogrid = 64, {}
local function okey(gx, gz) return (gx + 512) * 2048 + (gz + 512) end
for i, c in ipairs(META.col) do
  local sx, sy, sz, rx, ry, rz = c[5], c[6], c[7], c[8], c[9], c[10]
  local cx, sxn, cy, syn, cz, szn = cos(rx), sin(rx), cos(ry), sin(ry), cos(rz), sin(rz)
  -- R = Ry · Rx · Rz（CFrame.fromOrientation）
  local r00, r01, r02 = cy * cz + syn * sxn * szn, -cy * szn + syn * sxn * cz, syn * cx
  local r10, r11, r12 = cx * szn, cx * cz, -sxn
  local r20, r21, r22 = -syn * cz + cy * sxn * szn, syn * szn + cy * sxn * cz, cy * cx
  local hx, hy, hz
  if c[11] == 2 then   -- 圆柱（轴是零件的 X）：轴方向半长 + 垂直方向的半径
    local L, rad = sx / 2, max(sy, sz) / 2
    hx = abs(r00) * L + rad * sqrt(max(0, 1 - r00 * r00))
    hy = abs(r10) * L + rad * sqrt(max(0, 1 - r10 * r10))
    hz = abs(r20) * L + rad * sqrt(max(0, 1 - r20 * r20))
  else
    hx = (abs(r00) * sx + abs(r01) * sy + abs(r02) * sz) / 2
    hy = (abs(r10) * sx + abs(r11) * sy + abs(r12) * sz) / 2
    hz = (abs(r20) * sx + abs(r21) * sy + abs(r22) * sz) / 2
  end
  local q = { id = i, k = c[1], x = c[2], z = c[4], r = (hx + hz) / 2, y0 = c[3] - hy, top = c[3] + hy }
  if q.k ~= 1 and q.k ~= 5 then q.r = min(q.r, max(sy, sz) / 2 + 2.5) end   -- 树干：斜着长的也只按树根那一截算
  OBS[i] = q
  for gx = floor((q.x - q.r) / OCELL), floor((q.x + q.r) / OCELL) do
    for gz = floor((q.z - q.r) / OCELL), floor((q.z + q.r) / OCELL) do
      local kk = okey(gx, gz)
      local l = ogrid[kk]
      if not l then l = {} ogrid[kk] = l end
      l[#l + 1] = q
    end
  end
end
-- 这一点（外扩 pad）压着哪个：rockOnly = 只看石头、石柱
local function obsAt(x, z, pad, rockOnly)
  pad = pad or 0
  local g0, g1 = floor((x - pad - 20) / OCELL), floor((x + pad + 20) / OCELL)
  local h0, h1 = floor((z - pad - 20) / OCELL), floor((z + pad + 20) / OCELL)
  for gx = g0, g1 do
    for gz = h0, h1 do
      local l = ogrid[okey(gx, gz)]
      if l then
        for i = 1, #l do
          local q = l[i]
          if not rockOnly or q.k == 1 or q.k == 5 then
            local dx, dz = x - q.x, z - q.z
            local rr = q.r + pad
            if dx * dx + dz * dz < rr * rr then return q end
          end
        end
      end
    end
  end
  return nil
end
Map.obsAt = obsAt
function Map.rockAt(x, z, pad) return obsAt(x, z, pad, true) end
-- 「这里有没有房子」的口子（这张图没有房子）：电脑车问它往前一步会不会开进实心的东西里（AIVeh.lua：会就停住、倒一下绕开）——
--   石头、大树的树干、石柱照样算。外扩比车身半宽少 2.5 格（占地的圆本来就画得宽；寻路那边留的是 6 格，这里再宽就把窄路堵死了）
function Map.bldAt(x, z, pad) return obsAt(x, z, max(0, (pad or 0) - 2.5)) end

---------------------------------------------------------------- 撞得倒、打得断的树（小树、椰树）：Trees.lua、Drive.lua、AIVeh.lua 问
--   Map.TREES[编号] = { id, k "sapling" / "palm", x, y, z 树根, r 树干半径（碰撞用，放宽一点）, h 树高, s 大小（0～1：掉多少速、几枪打断） }
--   编号 = MistfallMeta.trees 的第几行 = 地点文件里那棵树的模型名 T<编号>
local TREES = {}
Map.TREES = TREES
local TCELL, tgrid = 64, {}
for i, c in ipairs(META.trees or {}) do
  local palm = c[1] == 4
  local t = { id = i, k = palm and "palm" or "sapling", x = c[2], y = c[3], z = c[4], r = c[5] + 0.5, h = c[6], s = palm and 0.8 or 0.4 }
  TREES[i] = t
  local kk = okey(floor(t.x / TCELL), floor(t.z / TCELL))
  local l = tgrid[kk]
  if not l then l = {} tgrid[kk] = l end
  l[#l + 1] = t
end
Map.TREE_N = #TREES
function Map.treesNear(x, z, r, out)
  out = out or {}
  table.clear(out)
  local g0, g1 = floor((x - r - 4) / TCELL), floor((x + r + 4) / TCELL)
  local h0, h1 = floor((z - r - 4) / TCELL), floor((z + r + 4) / TCELL)
  for gx = g0, g1 do
    for gz = h0, h1 do
      local l = tgrid[okey(gx, gz)]
      if l then
        for i = 1, #l do
          local t = l[i]
          local dx, dz = t.x - x, t.z - z
          local rr = r + t.r
          if dx * dx + dz * dz < rr * rr then out[#out + 1] = t end
        end
      end
    end
  end
  return out
end

---------------------------------------------------------------- 大灌木：挡视线（电脑隔着它看不见人），不挡车、不挡弹
--   Map.SOFT[i] = { x, y, z, r 水平半径, hy 上下半高 }。视线从它中间穿过去（离中心不到半径的七成、高度在它上下八成以内）就算挡住
local SOFT = {}
Map.SOFT = SOFT
local sgrid = {}
for i, c in ipairs(META.soft or {}) do
  local q = { x = c[1], y = c[2], z = c[3], r = c[4] * 0.7, hy = c[5] * 0.8 }
  SOFT[i] = q
  for gx = floor((q.x - q.r) / OCELL), floor((q.x + q.r) / OCELL) do
    for gz = floor((q.z - q.r) / OCELL), floor((q.z + q.r) / OCELL) do
      local kk = okey(gx, gz)
      local l = sgrid[kk]
      if not l then l = {} sgrid[kk] = l end
      l[#l + 1] = q
    end
  end
end
-- 线段 a → b（Vector3）有没有穿过哪一丛：两头各让开 skip 格（自己蹲在灌木里往外看、目标紧贴着灌木：不算）
local function softHit(a, b, skip)
  local dx, dy, dz = b.X - a.X, b.Y - a.Y, b.Z - a.Z
  local L2 = dx * dx + dz * dz
  if L2 < 1 then return nil end
  local L = sqrt(L2)
  skip = skip or 14
  if L < skip * 2 + 4 then return nil end
  local u0, u1 = skip / L, 1 - skip / L
  local n = max(1, floor(L / OCELL) + 1)
  for q = 0, n do
    local t = q / n
    local gx, gz = floor((a.X + dx * t) / OCELL), floor((a.Z + dz * t) / OCELL)
    for ix = gx - 1, gx + 1 do
      for iz = gz - 1, gz + 1 do
        local l = sgrid[okey(ix, iz)]
        if l then
          for i = 1, #l do
            local s = l[i]
            local u = ((s.x - a.X) * dx + (s.z - a.Z) * dz) / L2
            if u > u0 and u < u1 then
              local ex, ez = a.X + dx * u - s.x, a.Z + dz * u - s.z
              if ex * ex + ez * ez < s.r * s.r and abs(a.Y + dy * u - s.y) < s.hy then return s end
            end
          end
        end
      end
    end
  end
  return nil
end
Map.softHit = softHit

---------------------------------------------------------------- 寻路、视线
-- 车身半宽六格上下：石头、树干、石柱外扩 6 格。
-- 陡坡（坡度 0.85 以上，约 40°）也算不通：这张图是石灰岩的孤峰、陡坎，Nav.lua 自己只看顺着走的方向陡不陡（0.9 以内就走），
--   横着从陡坡上斜穿过去不拦——12-21 模拟对局里有坦克横在 56° 的坡上（车身歪到快翻）
Map.NAV_SLOPE = 0.85
function Map.navBlocked(x, z) return obsAt(x, z, 6) ~= nil or slopeAt(x, z) > Map.NAV_SLOPE end
function Map.segBlocked(ax, az, bx, bz, pad)
  pad = pad or 8
  local dx, dz = bx - ax, bz - az
  local n = max(1, floor(sqrt(dx * dx + dz * dz) / 8))
  for q = 0, n do
    local t = q / n
    if obsAt(ax + dx * t, az + dz * t, pad - 2) then return true end
  end
  return false
end
function Map.lineClear(a, b, step)
  step = step or 10
  local dv = b - a
  local n = max(1, floor(dv.Magnitude / step))
  for i = 1, n - 1 do
    local p = a + dv * (i / n)
    if terrainH(p.X, p.Z) > p.Y then return false end
    local q = obsAt(p.X, p.Z, 0)
    if q and p.Y < q.top - 1 and p.Y > q.y0 - 1 then return false end
  end
  if softHit(a, b) then return false end
  return true
end

---------------------------------------------------------------- 写地形（World.lua 用；地点文件里已经写好的话开服不再写）
local CH = 256
Map.SHELL = 24
Map.COLL = { x0 = -2048, x1 = 2048, z0 = -2048, z1 = 2048 }
function Map.chunkKind(x0, z0)
  local C = Map.COLL
  if x0 >= C.x0 and x0 + CH <= C.x1 and z0 >= C.z0 and z0 + CH <= C.z1 then return "relief" end
  return "none"
end
function Map.shellCol() return true end
function Map.hollowAt() return true end
Map.CORE = { x = 0, z = 0, r = 1300 }
Map.CORES = {}
for _, side in ipairs({ "atk", "def" }) do table.insert(Map.CORES, { x = Map.BASES[side].x, z = Map.BASES[side].z, r = 400 }) end
Map.HOTS = {}
for _, c in ipairs(Map.CORES) do table.insert(Map.HOTS, c) end
for _, p in ipairs(Map.POINTS) do table.insert(Map.HOTS, { x = p.x, z = p.z, r = 400 }) end
table.insert(Map.HOTS, { x = 0, z = 0, r = 1300 })
function Map.landBoxes() return { { -2048, -2048, 2048, 2048 } } end
Map.UIBOX = { x0 = -1280, z0 = -1280, x1 = 1280, z1 = 1280 }
Map.AIRBOX = { x0 = -9000, z0 = -9000, x1 = 9000, z1 = 9000 }
-- 电脑车寻路：14 格一格（5 米；林子里路窄）
Map.NAVBOX = { x0 = -1204, z0 = -840, x1 = 1204, z1 = 840 }
Map.NAVCELL = 14

return Map

--!native
--!optimize 2
-- 全面大战场地图《赤桥雪谷》（ReplicatedStorage.MapVermilion，地图 id "vermilion"）：纯查表，服务器、客户端算出来一样
--   用户 12-19：「codex 做了个 100 多 mb 的地图模型，你给我想办法一比一把这个 blender 变成我的游戏地图」「小地图你直接用这个就行」
--   「整个地图各个维度的交互逻辑都给我做出来」。codex 在 Blender 里做的阿尔卑斯河谷（4 × 4 公里）：一条河从北到南穿过谷地，
--   三座桥（北边采石场的石拱桥、中间镇上的红色钢桁架桥、南边风车旁的木栈桥）、两处浅滩，秋天的林子，四周是雪山。
--   · 比例 1 : 1（1 米 = 2.8 格，同全游戏）；Blender (x 东, y 北, z 上) → 游戏 (2.8x, 2.8z, −2.8y)：谷地 ±5600 格，雪山到 ±31780 格
--   · 地形：VermilionTerrain（高程表，一格不差）；河面 y = 0，河床最深 −20 格——不会游的车下不去（Drive.lua：水深过 2.5 格不让进），
--     只能走三座桥、两处浅滩（河床高出水面一格：干的砾石滩）
--   · 桥面：Map.height / Map.ground 在桥面那块长方形里是桥面的高（车是照 Map.ground 摆的，开得上去）；Map.voxelHeight 还是河床
--     （体素照它写：桥下是水）。桥被炸断（Map.BRIDGE_DOWN[编号]，服务器 VermilionBuild 定、属性同步给客户端）以后那一座的桥面不算
--   · 据点：A 北岗采石场（石拱桥西头）、B 河心赤桥（钢桥正中，在桥面上）、C 南岸风车（木栈桥东头）——三点统治（Map.CONQUEST：
--     开局中立、两边都能占、据点少的一边掉兵力，同战雷的「统治」）
--   · 两边：攻方（红）在西、守方（绿）在东，各两处出生区（北 / 南，codex 摆的四个车场）；朝向是东西向（BASES[side].fx / fz）
--   · 房子、桥、掩体、岩石：VermilionMeta / VermilionFlora 里是位置和碰撞盒，服务器 VermilionBuild.lua 摆；这里只管寻路、视线要问的那一套
--   · 树、灌木、电线杆（五万九千多棵，撞得倒、打得断）：照 Blender 的散布表，按 64 格一格现解现用（Map.TREES 是个按编号现解的表，不整张铺开）
--   接口同 MapHoggar（height / ground / material / POINTS / BASES / chunkKind / TREES……），Map.use("vermilion") 换进 Map 表
local Map = {}
local RS = script.Parent
local abs, sin, cos, sqrt, max, min, floor, byte = math.abs, math.sin, math.cos, math.sqrt, math.max, math.min, math.floor, string.byte
local VT = require(RS:WaitForChild("VermilionTerrain"))
local FL = require(RS:WaitForChild("VermilionFlora"))
local META = require(RS:WaitForChild("VermilionMeta"))
local MATROWS = require(RS:WaitForChild("VermilionMat"))
Map.HT = VT          -- 远处地形（Client/HoggarFar.lua 没导入远山网格时照它拼）
Map.VT, Map.FLORA, Map.META = VT, FL, META

local function clamp(v, a, b) return v < a and a or (v > b and b or v) end
local function smooth(a, b, v) local t = clamp((v - a) / (b - a), 0, 1) return t * t * (3 - 2 * t) end
local function lerp(a, b, t) return a + (b - a) * t end
Map.clamp, Map.smooth, Map.lerp = clamp, smooth, lerp

Map.NAME = "vermilion"
Map.VERMILION = true
Map.CONQUEST = true    -- 三点统治（Round.lua conquest()）
Map.LANDONLY = true    -- 不打登陆战
Map.SEA = false        -- 没有海（Scenery 不铺远海）；河水是地形里 y = 0 以下的体素
Map.GRASS = true       -- 草地照写 Grass（地点文件的 Terrain 开了草叶就长草）
Map.NOMIDAF = true
Map.FOB_NONE = true    -- 两边不盖基地：出生区就是 codex 摆的车场
Map.NO_PEBBLES = true  -- 不撒碎石子（石头都在散布表里）
Map.FORTS_NONE = true  -- 不摆高炮阵地（FortDefs.layout）
local K, HK = 1, 1
Map.K, Map.HK = K, HK
local ZONE = 5460      -- 交战区半边长：谷地 ±5600，最外面 50 米是陡的岩坡
Map.ZONE = ZONE
Map.R = 7000           -- 地面车、炮弹能到的半边长（Zones.land）：出了交战区读 30 秒（Armor.lua）
Map.PLAY = 30000       -- 飞机的作战区：雪山铺到 ±31780
Map.SEA_R = 6144       -- 体素地形写到 ±6144（谷地 + 山脚一圈；2048 的倍数）
Map.SEA_LIM = 0
Map.SEA_DEPTH = 30
Map.WATER_COLOR = Color3.fromRGB(32, 100, 108)   -- codex 调的冰川水的青绿
Map.WATER = { tr = 0.27, refl = 0.41, wave = 0.17, speed = 9 }   -- 水面：透明度、反光、浪高、浪速（World.terrain；也是 codex 调的那一套）
Map.SHELF = 0
Map.MAXH = VT.MAXH
Map.RES = 4
Map.UNDERLAY_FOLLOW = true
Map.UNDER_MAT = Enum.Material.Rock
Map.TERRAIN_VER = "vp100c"   -- 地形版本（烘焙对版本）：高程表、材质图一改就换
Map.CEIL = 22400       -- 飞机最高飞到多高（8 公里；最高的山 6737 格）
Map.HALF = 5600
Map.PLAIN = 12
Map.FAR = { color = Color3.fromRGB(122, 118, 108), mat = "Rock", y = -40 }
Map.FAR_N = 14
Map.BUILD = "VermilionBuild"
-- 固定翼在自己一侧后方、带速度朝战场飞：后方 20000 格（约 7 公里，在山上空），至少离脚下的山 1200 格；
--   海拔 7600 格（2700 米；轰炸机 9000）——最高的山 6737 格，出生以后一路平飞进谷，前面没有比它高的山
Map.AIR_START = { back = 20000, h = 2800, hBomber = 4200, spread = 900, alt = 7600, altBomber = 9000 }
function Map.farTol(x, z)
  if abs(x) < 6144 and abs(z) < 6144 then return 0 end
  return 60     -- 谷外：山是网格 / 楔形零件画的，和地形函数差一点
end

local MAT = Enum.Material
local RGB = Color3.fromRGB
Map.COLORS = {}
for k, c in pairs(VT.COLORS) do Map.COLORS[k] = RGB(c[1], c[2], c[3]) end
Map.COLORS.Concrete = RGB(150, 148, 140)

---------------------------------------------------------------- 桥
--   { id, i 编号, x / z 桥面中心, hx 半长（东西向）, hz 半宽, y 桥面高, name }：桥都是东西向的、平的
local BRIDGES = {
  { id = "A", i = 1, x = 0, z = -3332, hx = 213.6, hz = 21.0, y = 53.2, name = "viaduct" },    -- 石拱桥（采石场）
  { id = "B", i = 2, x = 0, z = 0, hx = 247.2, hz = 25.2, y = 26.88, name = "truss" },        -- 红色钢桁架桥（镇上）
  { id = "C", i = 3, x = 0, z = 3276, hx = 233.2, hz = 19.6, y = 13.44, name = "causeway" },  -- 木栈桥（风车）
}
Map.BRIDGES = BRIDGES
Map.BRIDGE_DOWN = {}   -- [编号] = true：这一座被炸断了（桥面不算；服务器 VermilionBuild 定，客户端照 workspace 属性 VpBridgeDown 换）
local BDOWN = Map.BRIDGE_DOWN
-- 浅滩（河床高出水面一格的砾石滩；只是给小地图、电脑车看的记号，地形本来就是那样）
Map.FORDS = { { x = 369.6, z = -1461.6, hx = 134, hz = 62 }, { x = -246.4, z = 1652, hx = 134, hz = 62 } }

local terrainH = VT.height
-- 桥面：这一点在哪座（没断的）桥的桥面上就返回桥面高
local function deckAt(x, z)
  if x < -248 or x > 248 then return nil end
  for i = 1, 3 do
    local b = BRIDGES[i]
    local dz = z - b.z
    if dz >= -b.hz and dz <= b.hz and x >= -b.hx and x <= b.hx and not BDOWN[i] then return b.y, b end
  end
  return nil
end
Map.deckAt = deckAt
local function heightAt(x, z)
  local h = terrainH(x, z)
  if x > -248 and x < 248 then
    local d = deckAt(x, z)
    if d and d > h then return d end
  end
  return h
end
function Map.height(x, z) return heightAt(x, z), 1e9 end
function Map.ground(x, z) return heightAt(x, z) end
function Map.groundAir(x, z) return heightAt(x, z) end
function Map.voxelHeight(x, z) return terrainH(x, z) end   -- （下面「地表皮」那一段换成沉下去的）
function Map.terrain(x, z) return terrainH(x, z) end
function Map.peakLive() return true end
function Map.isLand(x, z) return heightAt(x, z) > 0.4 end
local function slopeAt(x, z)
  local gx, gz = VT.grad(x, z)
  return sqrt(gx * gx + gz * gz)
end
function Map.slope(x, z)
  if x > -248 and x < 248 and deckAt(x, z) then return 0 end
  return slopeAt(x, z)
end
function Map.onIce() return false end

---------------------------------------------------------------- 材质（2 米一格。形状照 codex 的 Roblox 版材质图、颜色照 Blender 的地表图：
--   草场 Grass、深色的草场 / 田 / 树篱 LeafyGrass、金黄的田 Ground、土路 Sand、河床和河边的烂泥 Mud、谷边的岩壁 Rock / Slate、
--   采石场 Limestone、柏油路 Asphalt、镇上的石板 Cobblestone——tools/vermilion/build.py 的 mat_grid）
local MATS = { MAT.Grass, MAT.LeafyGrass, MAT.Ground, MAT.Mud, MAT.Sand, MAT.Rock, MAT.Slate, MAT.Limestone, MAT.Asphalt, MAT.Cobblestone }
local DEC, MROW = VT.DEC, {}
-- 一行（从北往南第 r 行，0 起）解成 2000 个字符的串：第 i 格的材质序号 = byte(串, i + 1) - 48
local function matRow(r)
  local s = MROW[r]
  if s then return s end
  local src = MATROWS[r + 1]
  local out = {}
  for p = 1, #src, 2 do
    local a, b = byte(src, p, p + 1)
    local v = DEC[a] * 92 + DEC[b]
    out[#out + 1] = string.rep(string.char(48 + v % 10), v // 10 + 1)
  end
  s = table.concat(out)
  MROW[r] = s
  return s
end
local function matIndex(x, z)
  local ix, iz = floor((x + 5600) / 5.6), floor((z + 5600) / 5.6)
  if ix < 0 then ix = 0 elseif ix > 1999 then ix = 1999 end
  if iz < 0 then iz = 0 elseif iz > 1999 then iz = 1999 end
  return byte(matRow(iz), ix + 1) - 47
end
local BYNAME = { Snow = MAT.Snow, Glacier = MAT.Glacier, Rock = MAT.Rock, Slate = MAT.Slate, LeafyGrass = MAT.LeafyGrass }
local MATNAMES = { "Grass", "LeafyGrass", "Ground", "Mud", "Sand", "Rock", "Slate", "Limestone", "Asphalt", "Cobblestone" }
local mountainMat = VT.material
VT.valleyMat = function(x, z) return MATNAMES[matIndex(x, z)] end   -- 远处地形（HoggarFar）问谷里的材质名
-- 桥面是什么路面（车在桥上时问：Drive.lua 的手感、View.lua 的扬尘和履带印——先问 Map.surface，不在桥面上返回 nil 再问 Map.material）：
--   石拱桥的石板、钢桥的柏油、木栈桥的木板。Map.material 只管地形（写体素也用它：桥下的河床照材质图，木板不是地形材质）
local DECK_MAT = { viaduct = MAT.Cobblestone, truss = MAT.Asphalt, causeway = MAT.WoodPlanks }
function Map.surface(x, z, h)
  if h and x > -248 and x < 248 then
    local d, b = deckAt(x, z)
    if d and h >= d - 0.5 then return DECK_MAT[b.name] or MAT.Asphalt end
  end
  return nil
end
function Map.material(x, z, h, slope)
  if x >= -5600 and x <= 5600 and z >= -5600 and z <= 5600 then return MATS[matIndex(x, z)] end
  return BYNAME[mountainMat(x, z, h or terrainH(x, z), slope or slopeAt(x, z))] or MAT.Rock
end
Map.matName = function(x, z) return MATNAMES[matIndex(x, z)] end   -- 谷里这一点的材质名（小地图兜底画法、测试用）

---------------------------------------------------------------- 地表皮（12-19 用户「为什么不能把原地面一比一放进来」）
--   Roblox 的体素地形贴不了自己的图（一种材质一个颜色），所以谷地的地面另铺一层带 Blender 那张 4096² 地表图的网格
--   （models/vermilion/vermilion_ground.glb，客户端 VermilionView.lua 铺：照地形函数切的，车、树、房子正好落在它上面）。
--   体素地形还在——炮弹、射线、物理打的都是它——只是沉在皮下面 SKIN.sink 格，看不见。哪儿沉、沉多少，和出网格的那一边
--   （tools/vermilion/build.py 的 skin_y / step_ground）是同一套规则，两边要一起改：
--   · 水边不沉：地面离水面不到 0.5 格的不沉，到 2 格才沉满——水线那一条露出来的是体素的泥、沙（皮在那儿往下收）
--   · 岩石 / 板岩上、上下左右一格（5.6 格）挨着岩石的不沉：谷边的岩壁、陡坡不铺皮，看到的是体素的岩石
--   · 谷边 120 格以内渐渐不沉（谷外没有皮）
--   上面的材质图在皮盖着的地方看不见了，管的是「这儿是什么地面」：开起来的手感、扬的土、履带印的颜色（没导入皮的时候看到的也还是它）
Map.SKIN = { sink = 1.0 }
-- 材质格（5.6 格一格，2000 × 2000）里这一格是不是岩石 / 板岩；出了边按边上那一格
local function rockCell(ix, iz)
  if ix < 0 then ix = 0 elseif ix > 1999 then ix = 1999 end
  if iz < 0 then iz = 0 elseif iz > 1999 then iz = 1999 end
  local m = byte(matRow(iz), ix + 1) - 47
  return m == 6 or m == 7
end
-- 这一点离岩石几格：0 = 就在岩石上，1 = 上下左右有一格是岩石，2 = 更远（同 build.py step_ground 的 RD）
local function rockD(x, z)
  local ix, iz = floor((x + 5600) / 5.6), floor((z + 5600) / 5.6)
  if ix < 0 then ix = 0 elseif ix > 1999 then ix = 1999 end
  if iz < 0 then iz = 0 elseif iz > 1999 then iz = 1999 end
  if rockCell(ix, iz) then return 0 end
  if rockCell(ix - 1, iz) or rockCell(ix + 1, iz) or rockCell(ix, iz - 1) or rockCell(ix, iz + 1) then return 1 end
  return 2
end
local function voxelSink(x, z, h)
  if x <= -5600 or x >= 5600 or z <= -5600 or z >= 5600 then return 0 end
  h = h or terrainH(x, z)
  if h <= 0.5 then return 0 end
  if rockD(x, z) < 2 then return 0 end
  local k = (h - 0.5) / 1.5
  if k > 1 then k = 1 end
  local e = min(5600 - abs(x), 5600 - abs(z))
  if e < 120 then k = k * e / 120 end
  return Map.SKIN.sink * k
end
function Map.voxelSink(x, z) return voxelSink(x, z) end                     -- 这一点体素比地形函数低多少（0 = 皮不盖这儿）
-- 皮在这一点比地形函数低多少（这儿没有皮：nil）——同 build.py 的 skin_y：水边往下收（离水面 1.2 格以内，最多 0.6）、谷边 120 格以内往下收
--   （最多 1）、挨着岩石的收 0.5；岩石上、水面下 0.8 格以下、谷外没有皮。
--   看得见的地面 = 皮和体素里高的那个：客户端摆车（Drive.lua 的 terrainLift）、摆履带印（View.lua 的 markGround）、摆残骸照这个算
local function skinDip(x, z, h)
  if x <= -5600 or x >= 5600 or z <= -5600 or z >= 5600 then return nil end
  h = h or terrainH(x, z)
  if h < -0.8 then return nil end
  local rd = rockD(x, z)
  if rd == 0 then return nil end
  local d = 0
  if h < 1.2 then
    d = 0.6 * (1.2 - h) / 1.2
    if d > 0.6 then d = 0.6 end
  end
  local e = min(5600 - abs(x), 5600 - abs(z))
  if e < 120 then d = d + (1 - e / 120) end
  if rd == 1 then d = d + 0.5 end
  return d
end
Map.skinDip = skinDip

-- 皮在一点的精确高度：照导出的网格算。网格一块 560 格、129 × 129 个节点（4.375 格一格），按误差自适应切的（RTIN：直角三角形一层层对半切）；
--   VermilionGround.bits 记着每块里哪些节点「切开了」。从这一块的两个大三角形往下走：斜边中点切开了就进包含这一点的那一半，
--   走到没切开的（叶子）在三个顶点之间线性插值——顶点的高 = 地形函数 − 往下收的那一截（同 build.py 的 skin_y）。
--   VermilionGround 用到才 require（服务器用不着：一兆多的表）；没这个模块、这一块没有皮：nil
local GBITS, GIDX = nil, nil
local SKROWS, skCount = {}, 0
local function skinLoad()
  GBITS, GIDX = {}, {}
  local m = RS:FindFirstChild("VermilionGround")
  local ok, GM = pcall(function() return m and require(m) end)
  if not ok or type(GM) ~= "table" or type(GM.bits) ~= "table" then return end
  GBITS = GM.bits
  for i, t in ipairs(GM.tiles) do
    local c, r = string.match(t[1], "^(%d+)_(%d+)$")
    if c then GIDX[tonumber(r) * 20 + tonumber(c)] = i end
  end
end
local function skinBits(ti)
  local s = SKROWS[ti]
  if s then return s end
  local src = GBITS[ti]
  local out, bit, p, n = {}, 48, 1, #src
  while p <= n do
    local v = DEC[byte(src, p)]
    if v == 91 then
      local a, b, c = byte(src, p + 1, p + 3)
      v = DEC[a] * 8464 + DEC[b] * 92 + DEC[c]
      p = p + 4
    else
      p = p + 1
    end
    if v > 0 then out[#out + 1] = string.rep(string.char(bit), v) end
    bit = 97 - bit
  end
  s = table.concat(out)
  if skCount >= 64 then SKROWS, skCount = {}, 0 end   -- 解开的块最多留 64 块（一块 16 KB）
  SKROWS[ti] = s
  skCount = skCount + 1
  return s
end
local function skinVert(x, z)
  local h = terrainH(x, z)
  local d = 0
  if h < 1.2 then
    d = 0.6 * (1.2 - h) / 1.2
    if d > 0.6 then d = 0.6 end
  end
  local e = min(5600 - abs(x), 5600 - abs(z))
  if e < 120 then d = d + (1 - e / 120) end
  local rd = rockD(x, z)
  if rd == 0 then d = d + 1 elseif rd == 1 then d = d + 0.5 end
  return h - d
end
local function skinMeshY(x, z)
  if x < -5600 or x > 5600 or z < -5600 or z > 5600 then return nil end
  if not GBITS then skinLoad() end
  local c, r = floor((x + 5600) / 560), floor((z + 5600) / 560)
  if c > 19 then c = 19 end
  if r > 19 then r = 19 end
  local ti = GIDX[r * 20 + c]
  if not ti then return nil end
  local bits = skinBits(ti)
  local x0, z0 = (c - 10) * 560, (r - 10) * 560
  local u, v = (x - x0) / 4.375, (z - z0) / 4.375
  local ax, ay, bx, by, cx, cy
  if u >= v then ax, ay, bx, by, cx, cy = 0, 0, 128, 128, 128, 0 else ax, ay, bx, by, cx, cy = 128, 128, 0, 0, 0, 128 end
  while abs(ax - cx) + abs(ay - cy) > 1 do
    local mx, my = (ax + bx) / 2, (ay + by) / 2
    if byte(bits, my * 129 + mx + 1) ~= 49 then break end
    -- 两半：(c, a, m)、(b, c, m)；这一点在 c→m 这条线的哪一边（和 a 同一边就是前一半）
    local dx, dy = mx - cx, my - cy
    local sp = dx * (v - cy) - dy * (u - cx)
    local sa = dx * (ay - cy) - dy * (ax - cx)
    if sp * sa >= 0 then
      ax, ay, bx, by, cx, cy = cx, cy, ax, ay, mx, my
    else
      ax, ay, bx, by, cx, cy = bx, by, cx, cy, mx, my
    end
  end
  local ha, hb, hc = skinVert(x0 + ax * 4.375, z0 + ay * 4.375), skinVert(x0 + bx * 4.375, z0 + by * 4.375), skinVert(x0 + cx * 4.375, z0 + cy * 4.375)
  local det = (bx - ax) * (cy - ay) - (cx - ax) * (by - ay)
  local wb = ((u - ax) * (cy - ay) - (cx - ax) * (v - ay)) / det
  local wc = ((bx - ax) * (v - ay) - (u - ax) * (by - ay)) / det
  return ha + (hb - ha) * wb + (hc - ha) * wc
end
Map.skinY = skinMeshY
-- 皮盖着、而且照规则皮该比体素高的地方：返回皮的高度、比（照规则算的）体素的地面高出多少——不到 0.75 的地方体素有可能冒出来
--   （水边、谷边、紧挨着岩石的那一两格：皮的三角形有一个角在岩石上，往下收的那一截带过来一点），问的人自己再打一条射线、取高的；
--   别处 nil——那儿看得见的是体素，照射线打
function Map.skinTop(x, z)
  local h = terrainH(x, z)
  local d = skinDip(x, z, h)
  if not d then return nil end
  local s = voxelSink(x, z, h)
  if s <= d then return nil end
  local y = skinMeshY(x, z)
  if not y then return nil end
  return y, y - (h - s)
end
function Map.voxelHeight(x, z)
  local h = terrainH(x, z)
  return h - voxelSink(x, z, h)
end
-- 这张图上两种材质开起来的手感和别的图不一样（客户端 Drive.lua 的 surfAt 先看这张表）：
--   Sand 在这里是土路（压实了的，好走——别的图上是松沙：又拖又滑）；Ground 是收过的田（茬地：和草地差不多，略涩——别的图上是压实的土路）
Map.SURF = {
  [MAT.Sand] = { speed = 1.06, accel = 1.05, grip = 1.0, rough = 0.5 },
  [MAT.Ground] = { speed = 0.98, accel = 0.98, grip = 0.9, rough = 0.8 },
}
function Map.underMat(top)
  if top == MAT.Asphalt or top == MAT.Cobblestone then return MAT.Ground end
  if top == MAT.Grass or top == MAT.LeafyGrass or top == MAT.Ground or top == MAT.Mud or top == MAT.Sand then return MAT.Ground end
  return MAT.Rock
end
function Map.farSeaOk() return false end
-- 路：柏油、镇上的石板算路（电脑车、测试问）
function Map.onRoad(x, z)
  if abs(x) > 5600 or abs(z) > 5600 then return false end
  local m = matIndex(x, z)
  return m == 9 or m == 10
end
function Map.roadNear() return nil end
function Map.roadDist(x, z) return Map.onRoad(x, z) and 0 or 1e9 end
function Map.riverDist(x, z) return (terrainH(x, z) < 0) and 0 or 1e9 end
function Map.inWater(x, z) return heightAt(x, z) < -1.5 end

---------------------------------------------------------------- 两边的出生区
--   攻方在西（面朝东）、守方在东（面朝西），各两处（北、南）：就是 codex 摆的四个车场（地垫平了，高 98 格），中间那块空地出车。
--   baseW：基地自己的坐标（lx 横向、lz 纵向，−lz 朝战场）换成世界坐标——yaw −π/2 时 −lz 朝 +X（东），+π/2 时朝 −X
local FOB = {
  camp = { x0 = -200, x1 = 200, z0 = -200, z1 = 200 },
  runway = { lz = 300, len = 840, wid = 90 },
  motor = { lx = 0, lz = -40 },
  heli = { lx = 0, lz = 90 },
  spawn = { lx = 0, lz = 20 },
  air = { lx = 0, lz = 300 },
  rect = { x0 = -200, x1 = 200, z0 = -200, z1 = 200 },
}
Map.FOB = FOB
Map.BASES = {
  atk = { x = -4704, z = 0, yaw = -math.pi / 2, fx = 1, fz = 0, zones = { { x = -4704, z = -1848, id = "n" }, { x = -4704, z = 1848, id = "s" } } },
  def = { x = 4704, z = 0, yaw = math.pi / 2, fx = -1, fz = 0, zones = { { x = 4704, z = -1848, id = "n" }, { x = 4704, z = 1848, id = "s" } } },
}
local function baseW(B, lx, lz)
  local c, s = cos(B.yaw), sin(B.yaw)
  return B.x + lx * c + lz * s, B.z - lx * s + lz * c
end
Map.baseW = baseW
-- 出车位（Depots.lua 照这张表摆，不按 FOB.motor 一排）：每处车场中间一排 5 个地面车位（南北排开、车头朝战场），后面一个直升机位
Map.PADS = { atk = { veh = {}, heli = {} }, def = { veh = {}, heli = {} } }
for _, side in ipairs({ "atk", "def" }) do
  local B = Map.BASES[side]
  B.side = side
  B.face = (side == "atk") and -1 or 1   -- 老接口（南北向的图用）；这张图看 fx / fz
  local function at(lx, lz) local x, z = baseW(B, lx, lz) return { x = x, z = z } end
  B.camp = { x = B.zones[1].x, z = B.zones[1].z }      -- 「营地」记在北边那处车场（寻路、地图上的记号）
  B.motor = { x = B.zones[1].x + B.fx * 40, z = B.zones[1].z }
  B.heli = { x = B.zones[1].x - B.fx * 90, z = B.zones[1].z }
  B.spawn = { x = B.zones[1].x - B.fx * 20, z = B.zones[1].z }
  B.spawns = {}
  for zi, Zn in ipairs(B.zones) do
    for i = -2, 2 do
      table.insert(Map.PADS[side].veh, { x = Zn.x + B.fx * 40, z = Zn.z + i * 32, zone = zi })
      table.insert(B.spawns, { x = Zn.x - B.fx * 20, z = Zn.z + i * 14 })
    end
    table.insert(Map.PADS[side].heli, { x = Zn.x - B.fx * 84, z = Zn.z, zone = zi })
    Zn.rect = { x0 = Zn.x - 180, x1 = Zn.x + 180, z0 = Zn.z - 124, z1 = Zn.z + 124 }
  end
  B.airSpawn = at(FOB.air.lx, FOB.air.lz)
  B.airSpawns = {}
  for i = 0, 7 do table.insert(B.airSpawns, at(FOB.air.lx + i * 14, FOB.air.lz)) end
  local rx, rz = baseW(B, 0, FOB.runway.lz)
  B.airfield = { x = rx, z = rz, len = FOB.runway.len, wid = FOB.runway.wid, rot = 0, team = side }
  B.rect = { x0 = B.x - 200, x1 = B.x + 200, z0 = B.zones[1].z - 140, z1 = B.zones[2].z + 140 }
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
    for _, Zn in ipairs(Map.BASES[side].zones) do
      local r = Zn.rect
      if x > r.x0 - m and x < r.x1 + m and z > r.z0 - m and z < r.z1 + m then return true end
    end
  end
  return false
end
Map.inBase = inBase
function Map.flatW(x, z) return inBase(x, z, 0) and 1 or 0 end
Map.FLAT = {}

---------------------------------------------------------------- 据点（codex 的三面旗）
--   flag：旗杆立在哪（World.points；圈还是画在据点正中）——三个点都在路中间 / 桥面上，旗杆立在正中会挡车：A、C 挪到路边，
--   B 立在桥中间那个桥墩探出桥面的墩头上（桥面宽 ±25.2，墩顶到 ±30.8、高 22.6）
local P_A = { id = "A", x = -341.6, z = -3332, name = "quarry", flag = { x = -341.6, z = -3360 } }    -- 北岗采石场：石拱桥西头
local P_B = { id = "B", x = 0, z = 0, name = "bridge", flag = { x = 0, z = -28.5, y = 22.6 } }        -- 河心赤桥：钢桥正中（在桥面上）
local P_C = { id = "C", x = 341.6, z = 3276, name = "mill", flag = { x = 341.6, z = 3304 } }          -- 南岸风车：木栈桥东头
Map.POINTS = { P_A, P_B, P_C }
Map.POINT_R = 90
Map.POINT_NO_BAGS = true   -- 据点不另摆沙袋圈（codex 在三个点周围摆了自己的掩体；B 在桥面上，一圈沙袋会把桥堵死）
-- 这个点的圈现在多大（nil = 照 POINT_R）：B 在钢桥正中，桥被炸断以后车到不了桥中间——圈放大到两岸的桥头（半长 247 格），隔着断桥对峙。
--   Round.lua 数圈里的人、Nav.lua 给这个点算流场（圈里够得着的陆地都算到了）、服务器 VermilionBuild 改地上那个圈都问它
Map.POINT_R_DOWN = 300
function Map.pointR(id)
  if id == "B" and BDOWN[2] then return Map.POINT_R_DOWN end
  return nil
end
-- 电脑车守这个点时停在哪（nil = 照老办法在点周围挑，AIVeh.lua holdSpot）：B 的桥断了——守在自己来的那一岸的桥头
--   （引桥的路面上，离桥端 12 ~ 46 格，都在放大了的圈里；两岸沿河是步道、护栏、房子，随便挑一处多半开不到）
function Map.pointHold(id, fromX)
  if id == "B" and BDOWN[2] then
    local b = BRIDGES[2]
    local side = ((fromX or 0) < b.x) and -1 or 1
    return b.x + side * (b.hx + 12 + math.random() * 34), b.z + (math.random() - 0.5) * 24
  end
  return nil
end
for _, p in ipairs(Map.POINTS) do p.y = heightAt(p.x, p.z) end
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
Map.SEGS, Map.POLYS, Map.ROADS, Map.GALLERIES = {}, {}, {}, {}
Map.RAIL_YARD = nil
Map.CIV, Map.CIV_DIMS = {}, {}
Map.CRATERS, Map.TRENCH = {}, {}
Map.PROPS = { sandbag = {}, wire = {}, fence = {}, pole = {}, logs = {}, hay = {}, wreck = {} }
Map.PEAKS, Map.SPIRES, Map.STARTS = {}, {}, {}
function Map.peakH() return nil end

---------------------------------------------------------------- 房子、墙、掩体的占地（寻路、视线、电脑车问；碰撞体是服务器 VermilionBuild 摆的）
--   Map.BLD[i] = { id, x, z, hw 半宽, hd 半深, c / s 朝向的余弦正弦, y0 底, top 顶, obj 第几件（VermilionMeta.objs）, r 外接圆半径 }
--   只收立着的方盒（屋顶的斜板不算），太矮的（不到 4 格）、太小的不算——车开不过去、挡视线的那些
local BLD = {}
Map.BLD, Map.BLD_DOWN = BLD, {}
local BCELL = 128
local bgrid = {}
local function bkey(gx, gz) return (gx + 1024) * 4096 + (gz + 1024) end
for oi, o in ipairs(META.objs) do
  if o.k ~= "bridge" then
    for _, c in ipairs(o.c) do
      local sx, sy, sz = c[5], c[6], c[7]
      if c[1] == 1 then sx, sy, sz = max(c[6], c[7]), c[5], max(c[6], c[7]) end   -- 圆柱（轴是 X，竖着摆的）：占地按直径
      local upright = (abs(c[8]) < 0.05 and abs(c[10]) < 0.05) or c[1] == 1
      if upright and sy >= 4 and sx >= 3 and sz >= 3 and (sx >= 8 or sz >= 8) then
        local q = { id = #BLD + 1, x = c[2], z = c[4], hw = sx / 2, hd = sz / 2, c = cos(c[9]), s = sin(c[9]), y0 = c[3] - sy / 2, top = c[3] + sy / 2, obj = oi }
        q.r = sqrt(q.hw * q.hw + q.hd * q.hd)
        BLD[q.id] = q
        for gx = floor((q.x - q.r) / BCELL), floor((q.x + q.r) / BCELL) do
          for gz = floor((q.z - q.r) / BCELL), floor((q.z + q.r) / BCELL) do
            local key = bkey(gx, gz)
            local l = bgrid[key]
            if not l then l = {} bgrid[key] = l end
            l[#l + 1] = q
          end
        end
      end
    end
  end
end
-- 这一点（外扩 pad）压着哪个占地：返回那一项
local function bldAt(x, z, pad)
  pad = pad or 0
  local l = bgrid[bkey(floor(x / BCELL), floor(z / BCELL))]
  if not l then return nil end
  for i = 1, #l do
    local q = l[i]
    if not Map.BLD_DOWN[q.obj] then
      local dx, dz = x - q.x, z - q.z
      -- 转到盒子自己的坐标（CFrame.fromOrientation 的 ry：X 轴 = (c, 0, −s)，Z 轴 = (s, 0, c)）
      local lx, lz = dx * q.c - dz * q.s, dx * q.s + dz * q.c
      if lx > -q.hw - pad and lx < q.hw + pad and lz > -q.hd - pad and lz < q.hd + pad then return q end
    end
  end
  return nil
end
Map.bldAt = bldAt

---------------------------------------------------------------- 岩石（散布表，按格现解）
--   { id, x, y 中心, z, k 种（0～7）, key 模型键, sx / sy / sz 三个方向的大小（格，原型自己的轴）, rx / ry / rz 朝向, r 占地半径, top 顶, gy 地面高, col 挡不挡车 }
local CELL, NC = FL.CELL, FL.NC
local rockRows, rockIds = FL.rocks, FL.rockIds
local rockIdx, rockCells = {}, {}
local function rowIndex(cache, rows, r, recLen)   -- 一行里每格的记录从哪开始：{ [格的 X 序号] = { 偏移, 几条, 这一格第一条在行里排第几 } }
  local t = cache[r]
  if t then return t end
  t = {}
  local s = rows[r + 1]
  local p, n0 = 1, 0
  local len = #s
  while p < len do
    local a, b, c, d = byte(s, p, p + 3)
    local cx, n = DEC[a] * 92 + DEC[b], DEC[c] * 92 + DEC[d]
    t[cx] = { p + 4, n, n0 }
    p += 4 + n * recLen
    n0 += n
  end
  cache[r] = t
  return t
end
-- 大石头（服务器摆碰撞体，挡车、挡弹、挡视线）：最窄处 3.5 米以上、露出地面一格以上。两万多块岩石里一万多块在谷边最外面那一圈陡坡上
--   （离边不到 125 米：车开不上去，只是景）——那一圈不摆碰撞体，摆的一共五千来块
local ROCK_COL_MIN, ROCK_COL_LIM = 9.8, 5250
-- 这一点在哪一块远景林块里（谷里 560 格一块，20 × 20 块，从 0 起：列 + 20 × 行）。客户端 VermilionView 按块决定画远景块还是一棵棵画
local FT = FL.TILE
local function tileOf(x, z)
  local c, r = floor(x / FT) + 10, floor(z / FT) + 10
  if c < 0 then c = 0 elseif c > 19 then c = 19 end
  if r < 0 then r = 0 elseif r > 19 then r = 19 end
  return c + 20 * r
end
Map.tileOf = tileOf
local function rocksInCell(cx, cz)
  local r, ci = cz + NC, cx + NC
  if r < 0 or r >= 2 * NC or ci < 0 or ci >= 2 * NC then return nil end
  local key = r * 4096 + ci
  local list = rockCells[key]
  if list ~= nil then return list or nil end
  local e = rowIndex(rockIdx, rockRows, r, 11)[ci]
  if not e then
    rockCells[key] = false
    return nil
  end
  list = {}
  local s = rockRows[r + 1]
  local id0 = rockIds[r + 1] + e[3]
  for i = 0, e[2] - 1 do
    local p = e[1] + i * 11
    local a, b, c, d, f, g, h2, j, k2, l, m = byte(s, p, p + 10)
    local pos = DEC[a] * 8464 + DEC[b] * 92 + DEC[c]
    local x, z = cx * CELL + (pos % 256) * 0.25, cz * CELL + (pos // 256) * 0.25
    local gy = terrainH(x, z)
    local sx, sy, sz = 0.7 * 1.047 ^ DEC[g], 0.7 * 1.047 ^ DEC[h2], 0.7 * 1.047 ^ DEC[j]   -- 0.25 米 × 2.8 = 0.7 格
    local q = { id = id0 + i + 1, x = x, z = z, gy = gy, y = gy + DEC[f] * 0.2 - 9.2, k = DEC[d], key = "vprk" .. DEC[d],
      sx = sx, sy = sy, sz = sz, rx = (DEC[k2] / 91 - 0.5) * math.pi, ry = (DEC[l] / 91 * 2 - 1) * math.pi, rz = (DEC[m] / 91 * 2 - 1) * math.pi }
    q.r = 0.42 * max(sx, sz)
    q.top = q.y + 0.42 * sy
    q.h = q.top - gy
    q.col = min(sx, sz) >= ROCK_COL_MIN and q.h >= 3 and abs(x) < ROCK_COL_LIM and abs(z) < ROCK_COL_LIM
    q.big = max(sx, sz) >= 7          -- 2.5 米以上的：远景林块（vermilion_forest.glb）里也有它
    q.tile = tileOf(x, z)
    list[#list + 1] = q
  end
  rockCells[key] = list
  return list
end
Map.rocksInCell = rocksInCell
Map.ROCK_N = rockIds[#rockIds]
-- 这一点（外扩 pad）压着哪块大石头
local function rockAt(x, z, pad)
  pad = pad or 0
  local c0, k0 = floor(x / CELL), floor(z / CELL)
  for cx = c0 - 1, c0 + 1 do
    for cz = k0 - 1, k0 + 1 do
      local l = rocksInCell(cx, cz)
      if l then
        for i = 1, #l do
          local q = l[i]
          if q.col then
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
Map.rockAt = rockAt
-- 所有要摆碰撞体的大石头（服务器 VermilionBuild 开服时走一遍）
function Map.bigRocks()
  local out = {}
  for cz = -NC, NC - 1 do
    for cx = -NC, NC - 1 do
      local l = rocksInCell(cx, cz)
      if l then for i = 1, #l do if l[i].col then out[#out + 1] = l[i] end end end
    end
  end
  return out
end

---------------------------------------------------------------- 寻路、视线
function Map.navBlocked(x, z) return bldAt(x, z, 9) ~= nil or rockAt(x, z, 7) ~= nil end
function Map.segBlocked(ax, az, bx, bz, pad)
  pad = pad or 8
  local dx, dz = bx - ax, bz - az
  local n = max(1, floor(sqrt(dx * dx + dz * dz) / 10))
  for q = 0, n do
    local t = q / n
    local x, z = ax + dx * t, az + dz * t
    if bldAt(x, z, pad) or rockAt(x, z, pad) then return true end
  end
  return false
end
function Map.lineClear(a, b, step)
  step = step or 12
  local dv = b - a
  local n = max(1, floor(dv.Magnitude / step))
  for i = 1, n - 1 do
    local p = a + dv * (i / n)
    if heightAt(p.X, p.Z) > p.Y then return false end
    local q = bldAt(p.X, p.Z, 0)
    if q and p.Y < q.top and p.Y > q.y0 - 2 then return false end
    local rk = rockAt(p.X, p.Z, 0)
    if rk and p.Y < rk.top - 1 then return false end
  end
  return true
end

---------------------------------------------------------------- 写地形（World.lua 用）
--   体素写谷地 + 山脚一圈（±6144）：按真高度写一层壳（谷边的岩坡八百多格高，整列填实心太多；壳 24 格厚，弹坑挖不穿），
--   河床比水面低的地方引擎自己灌水（World.writeChunk：y = 0 以下、地面以上写 Water）
local CH = 256
Map.SHELL = 24
Map.COLL = { x0 = -6144, x1 = 6144, z0 = -6144, z1 = 6144 }
function Map.chunkKind(x0, z0)
  local C = Map.COLL
  if x0 >= C.x0 and x0 + CH <= C.x1 and z0 >= C.z0 and z0 + CH <= C.z1 then return "relief" end
  return "none"
end
function Map.shellCol() return true end
function Map.hollowAt() return true end
Map.CORE = { x = 0, z = 0, r = 2400 }
Map.CORES = {}
for _, side in ipairs({ "atk", "def" }) do
  for _, Zn in ipairs(Map.BASES[side].zones) do table.insert(Map.CORES, { x = Zn.x, z = Zn.z, r = 900 }) end
end
Map.HOTS = {}
for _, c in ipairs(Map.CORES) do table.insert(Map.HOTS, c) end
for _, p in ipairs(Map.POINTS) do table.insert(Map.HOTS, { x = p.x, z = p.z, r = 900 }) end
table.insert(Map.HOTS, { x = 0, z = 0, r = 5600 })
function Map.landBoxes() return { { -6144, -6144, 6144, 6144 } } end
-- 小地图 / 大地图：正好是 codex 那张 4096² 地表图盖的范围（谷地 ±5600）——烘好的图（vermilion_map.glb）一张不差地对上
Map.UIBOX = { x0 = -5600, z0 = -5600, x1 = 5600, z1 = 5600 }
Map.AIRBOX = { x0 = -31780, z0 = -31780, x1 = 31780, z1 = 31780 }
-- 电脑车寻路：28 格一格（10 米），格子的行正好压在三座桥的中线上（桥面 39～50 格宽）
Map.NAVBOX = { x0 = -5614, z0 = -5614, x1 = 5614, z1 = 5614 }
Map.NAVCELL = 28

---------------------------------------------------------------- 树、灌木、电线杆（Map.TREES）：撞得倒、炸得倒、打得断（Trees.lua），只在本机画（Scenery.lua）
--   { id, x, y 根, z, k 模型键, s 结实程度（撞上去掉多少速、要打几枪：树 = 高的倍数，灌木 0.15，电线杆 0.6）, yaw, r 碰得到的半径, h 高,
--     fx / fy 宽、高的倍数, sp 种的序号, fam 族, tile 在哪一块远景林块里 }
--   按 64 格的格子存在 VermilionFlora.trees 里，问到哪格解哪格（解出来的表留着：同一棵树始终是同一张表，Scenery 往上面记画的是哪一版）
local SPECIES = FL.species
local treeRows, treeIds = FL.trees, FL.treeIds
local treeIdx = {}
local treeCells = setmetatable({}, { __mode = "v" })
local SINK = FL.SINK
local TCELL = CELL
Map.TREE_CELL = TCELL
Map.TREE_KEYS, Map.TREE_H = {}, {}
for i = 0, #SPECIES do
  local sp = SPECIES[i]
  if sp then
    table.insert(Map.TREE_KEYS, sp.key)
    Map.TREE_H[sp.key] = sp.h
  end
end
Map.TREE_N = treeIds[#treeIds]
local TAU = math.pi * 2
local function treesInCell(cx, cz)
  local r, ci = cz + NC, cx + NC
  if r < 0 or r >= 2 * NC or ci < 0 or ci >= 2 * NC then return nil end
  local key = r * 4096 + ci
  local list = treeCells[key]
  if list then return list end
  local e = rowIndex(treeIdx, treeRows, r, 7)[ci]
  if not e then return nil end
  list = {}
  local s = treeRows[r + 1]
  local id0 = treeIds[r + 1] + e[3]
  for i = 0, e[2] - 1 do
    local p = e[1] + i * 7
    local a, b, c, d, f, g, h2 = byte(s, p, p + 6)
    local pos = DEC[a] * 8464 + DEC[b] * 92 + DEC[c]
    local x, z = cx * TCELL + (pos % 256) * 0.25, cz * TCELL + (pos // 256) * 0.25
    local sp = SPECIES[DEC[d]]
    local fx, fy = DEC[f] * 0.02 + 0.3, DEC[g] * 0.02 + 0.3
    local fam = sp.fam
    local rr
    if fam == "bush" then rr = sp.w * fx * 0.3
    elseif fam == "pole" then rr = 0.7
    else rr = max(0.7, sp.w * fx * 0.045) end
    list[i + 1] = { id = id0 + i + 1, x = x, y = terrainH(x, z) - ((fam == "pole") and 0.6 or SINK), z = z, k = sp.key,
      s = (fam == "bush") and 0.15 or ((fam == "pole") and 0.6 or fy), yaw = DEC[h2] * TAU / 92,
      r = rr + 0.3, h = sp.h * fy, fx = fx, fy = fy, sp = DEC[d], fam = fam, tile = tileOf(x, z) }
  end
  treeCells[key] = list
  return list
end
local NONE = {}
function Map.treesInCell(cx, cz) return treesInCell(cx, cz) or NONE end
function Map.treesNear(x, z, r, out)
  out = out or {}
  table.clear(out)
  local g0, g1 = floor((x - r - 8) / TCELL), floor((x + r + 8) / TCELL)
  local h0, h1 = floor((z - r - 8) / TCELL), floor((z + r + 8) / TCELL)
  for gx = g0, g1 do
    for gz = h0, h1 do
      local l = treesInCell(gx, gz)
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
-- 按编号找一棵：先按每行第一棵的编号二分找到行，再在行里找到格
local function treeById(id)
  if type(id) ~= "number" or id < 1 or id > Map.TREE_N or id % 1 ~= 0 then return nil end
  local lo, hi = 1, 2 * NC
  while lo < hi do
    local mid = (lo + hi + 1) // 2
    if treeIds[mid] < id then lo = mid else hi = mid - 1 end
  end
  local r = lo - 1
  local ord = id - treeIds[lo] - 1
  for ci, e in pairs(rowIndex(treeIdx, treeRows, r, 7)) do
    if ord >= e[3] and ord < e[3] + e[2] then
      local l = treesInCell(ci - NC, r - NC)
      return l and l[ord - e[3] + 1] or nil
    end
  end
  return nil
end
Map.treeById = treeById
Map.TREES = setmetatable({}, { __index = function(_, id) return treeById(id) end })

return Map

--!native
--!optimize 2
-- 全面大战场——《雾冠河谷》的地形（ReplicatedStorage.MistfallTerrain）：纯查表，服务器、客户端、测试台算出来一模一样
--   codex 12-21 做的雨林河谷（分支 claude/keen-heisenberg-6zzaoc 的 maps/Mistfall/Mistfall_Rainforest.zip）：它的工程里有一张
--   832 × 704 的高度表（Land 模块，4 格一格，盖 x −1664…1664、z −1408…1408），地形就是照它写的体素。这里用的是同一张表
--   （tools/mistfall/mist_place.py data → MistfallH / MistfallMat），一格不差：
--   · 它的水面在 y = 20，游戏里水面一律在 y = 0：整张图往下挪了 20 格（T.LIFT）；东西南北、比例都不动
--   · 表里每格的数是那一列的高，按格子中心双线性插值；表外面（海、北边山的背面）：最近的边上的高，往外 560 格平滑接到海底（−17 格）
--   · 河、海的水面 y = 0；河床最深处 −5 格上下，海底 −17 格
--   T.height(x, z)：地面高（格）；T.grad(x, z)：坡度；T.matName(x, z)：这一格地表的材质名
local T = {}
local RS = script.Parent
local byte, floor, sqrt = string.byte, math.floor, math.sqrt

-- 字符 → 数：ASCII 33..126 去掉双引号、反斜杠，共 92 个（同 VermilionTerrain）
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

local G = require(RS:WaitForChild("MistfallH"))
local MROWS = require(RS:WaitForChild("MistfallMat"))
local NX, NZ = 832, 704
local CELL, X0, Z0 = 4, -1664, -1408
local LIFT = 20
local SEA_FLOOR, FALL = -17, 560
T.NX, T.NZ, T.CELL, T.X0, T.Z0, T.LIFT, T.SEA_FLOOR = NX, NZ, CELL, X0, Z0, LIFT, SEA_FLOOR
T.MAXH = 490                          -- 最高的山（格；表里最高 486）
T.MEAN = 20
assert(#G == NZ and #G[1] == NX * 2, "MistfallH 的行列数不对")

-- 地面高（格）。非数的坐标（NaN、无穷大）按平均高度答，不报错（同 VermilionTerrain）
local function height(x, z)
  if not (x == x and z == z) or x - x ~= 0 or z - z ~= 0 then return T.MEAN end
  local u, v = (x - X0 - 2) / CELL, (z - Z0 - 2) / CELL
  local uc, vc = u, v
  if uc < 0 then uc = 0 elseif uc > NX - 1 then uc = NX - 1 end
  if vc < 0 then vc = 0 elseif vc > NZ - 1 then vc = NZ - 1 end
  local ix, iz = floor(uc), floor(vc)
  if ix > NX - 2 then ix = NX - 2 end
  if iz > NZ - 2 then iz = NZ - 2 end
  local tx, tz = uc - ix, vc - iz
  local p = ix * 2
  local a1, a2, b1, b2 = byte(G[iz + 1], p + 1, p + 4)
  local c1, c2, d1, d2 = byte(G[iz + 2], p + 1, p + 4)
  local h00, h10 = DH[a1] + DEC[a2], DH[b1] + DEC[b2]
  local h01, h11 = DH[c1] + DEC[c2], DH[d1] + DEC[d2]
  local a = h00 + (h10 - h00) * tx
  local h = (a + (h01 + (h11 - h01) * tx - a) * tz) / 8 - LIFT
  if u ~= uc or v ~= vc then   -- 表外面：往外慢慢接到海底
    local dx, dz = (u - uc) * CELL, (v - vc) * CELL
    local t = sqrt(dx * dx + dz * dz) / FALL
    if t > 1 then t = 1 end
    h = h + (SEA_FLOOR - h) * (t * t * (3 - 2 * t))
  end
  return h
end
T.height = height

-- 坡度：往 +X、+Z 每格升多少（按 4 格取差）
function T.grad(x, z)
  return (height(x + 4, z) - height(x - 4, z)) / 8, (height(x, z + 4) - height(x, z - 4)) / 8
end

---------------------------------------------------------------- 材质（codex 那张表：每格顶上是什么）
local MATNAMES = { "Sand", "Rock", "Grass", "Slate", "Limestone", "LeafyGrass", "Ground", "Mud" }
T.MATNAMES = MATNAMES
local MROW = {}
-- 一行（从北往南第 r 行，0 起）解成 832 个字符的串：第 i 格的材质序号（1～8）= byte(串, i + 1) - 48
local function matRow(r)
  local s = MROW[r]
  if s then return s end
  local src = MROWS[r + 1]
  local out = {}
  for p = 1, #src, 2 do
    local a, b = byte(src, p, p + 1)
    local v = DH[a] + DEC[b]
    out[#out + 1] = string.rep(string.char(49 + v % 8), v // 8 + 1)
  end
  s = table.concat(out)
  MROW[r] = s
  return s
end
local function matIndex(x, z)
  local ix, iz = floor((x - X0) / CELL), floor((z - Z0) / CELL)
  if ix < 0 then ix = 0 elseif ix > NX - 1 then ix = NX - 1 end
  if iz < 0 then iz = 0 elseif iz > NZ - 1 then iz = NZ - 1 end
  return byte(matRow(iz), ix + 1) - 48
end
T.matIndex = matIndex
function T.matName(x, z) return MATNAMES[matIndex(x, z)] end
function T.material(x, z) return MATNAMES[matIndex(x, z)] end

T.name = "mistfall"
T.CORE = { x0 = -2048, x1 = 2048, z0 = -2048, z1 = 2048 }   -- 写体素的那一块
function T.sample(x, z) return height(x, z) end
T.natural = T.sample
-- 地形各种材质的颜色：codex 的工程里设的原样（Land.Palette）
T.COLORS = {
  Grass = { 101, 149, 68 },
  Slate = { 96, 100, 88 },
  Sand = { 219, 201, 158 },
  Rock = { 115, 125, 105 },
  Mud = { 117, 80, 55 },
  Ground = { 160, 130, 88 },
  LeafyGrass = { 67, 99, 51 },
  Limestone = { 173, 167, 133 },
  Concrete = { 160, 165, 148 },
  Asphalt = { 48, 53, 61 },
  Cobblestone = { 146, 138, 123 },
  Basalt = { 80, 91, 83 },
  Sandstone = { 183, 165, 119 },
}

return T

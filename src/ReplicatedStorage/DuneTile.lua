--!native
--!optimize 2
-- 全面大战场——沙丘地块（用户 12-01：Sketchfab 上 Rostenbach 的「Dune - Arrakis (WIP)」，CC BY 4.0——
--   「你就把这个地形当成8x8平方公里 然后 复制套用得了」）：一块 22528 格见方（11 × 2048，约 8 公里）的沙丘，四条边修成接得上，一块接一块平铺。
--   高度表 256 × 256（DuneTileA / DuneTileB，tools/models/dune_tile.py 从原模型取的），这里按周期的 Catmull-Rom 取任意一点的高——
--   同一份数切出来的光滑网格（models/terrain/dune_arrakis.glb，Client/DuneTiles.lua 摆）每个顶点就在这张面上：看见的沙丘就是撞得到的沙丘。
--   D.h(x, z, lod)：这一点比地块最低处高多少格（0～RELIEF）。lod 是取样的间距（远处地形的格子）：比两格高度表还粗的换抹平过的那几层
--   （一道沙丘只取到一两个点会一峰一谷地乱跳）
--   地块怎么对着地图（12-01 夜，整张图都是它）：地图正中 (0, 0) 落在地块里第 OPX 列、第 OPZ 行那一块的西北角——挑的是这样摆
--   两边出生的地方都在平缓的洼地里、一样高（差两格），中间隔着几道沙丘互相看不见，8 × 8 公里的交战区（12-06 以前 6 × 6）里从最低处到最高的丘顶都有
--   （tools/models/dune_layout.py 把 121 种摆法都量了一遍）。D.OPX / D.OPZ：网格那边（DuneTiles.lua）按它找哪一格用哪一块
local D = {}
local M = require(script.Parent:WaitForChild("ImportedDune"))
local N = 256
local RELIEF = M.RELIEF
D.L, D.N, D.RELIEF, D.PN, D.PS = M.L, N, RELIEF, M.PN, M.PS
local CELL = M.L / N
local floor = math.floor
local OPX, OPZ = 5, 7
local OX, OZ = OPX * M.PS, OPZ * M.PS
D.OPX, D.OPZ, D.OX, D.OZ = OPX, OPZ, OX, OZ

local H = table.create(N * N, 0)   -- H[i * N + j + 1]：i 沿 X、j 沿 Z
do
  local AL = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
  local val = {}
  for i = 1, 64 do val[string.byte(AL, i)] = i - 1 end
  local byte = string.byte
  local k = 0
  for _, name in ipairs({ "DuneTileA", "DuneTileB" }) do
    local s = require(script.Parent:WaitForChild(name))
    for p = 1, #s, 3 do
      local a, b, c = byte(s, p, p + 2)
      k += 1
      H[k] = (val[a] * 4096 + val[b] * 64 + val[c]) / 65535 * RELIEF
    end
  end
  if k ~= N * N then error("沙丘地块的高度表不全（" .. k .. " / " .. N * N .. "）：DuneTileA / DuneTileB 没换全？") end
end
D.H = H   -- 原样的高度表（客户端 DuneBake.lua 拼平滑网格用）
-- 抹平过的几层：每层把上一层 2 × 2 取平均（第 m 层一格 = 2^m 格高度表，结点在那 2^m 个点的正中）
local MIP, MN = {}, {}
do
  local src, n = H, N
  for m = 1, 4 do
    local hn = n // 2
    local dst = table.create(hn * hn, 0)
    for i = 0, hn - 1 do
      for j = 0, hn - 1 do
        local a = (2 * i) * n + 2 * j + 1
        dst[i * hn + j + 1] = (src[a] + src[a + 1] + src[a + n] + src[a + n + 1]) * 0.25
      end
    end
    MIP[m], MN[m] = dst, hn
    src, n = dst, hn
  end
end
local mean = 0
for i = 1, N * N do mean += H[i] end
D.MEAN = mean / (N * N)
local MEAN = D.MEAN
-- 非数的坐标（NaN、正负无穷大）：按地块的平均高度答，不报错。12-02 凌晨用户截图：一帧卡了 6 秒，红字
--   「DuneTile:80: attempt to perform arithmetic (mul) on nil and number」——有人把非数的坐标传了进来（地形高度全图几十处在用，
--   一处算出非数，报错的却是这里；没有保护的每帧回调里一报错那一帧后面的活就不干了）。D.bad 记着来过几次、头一次是谁传的
--   （调用栈的前几层）：性能面板（Client/Perf.lua）上有一行，截图里就看得到是哪个模块
local bad = { n = 0, first = nil }
D.bad = bad
local function badIn(x, z)
  bad.n += 1
  if not bad.first then
    -- 调用栈：这个文件自己的几层不要（从调 D.h / D.grad 的人起），留 6 层
    local tb = debug.traceback("", 1)
    local lines = {}
    if type(tb) == "string" then
      for line in string.gmatch(tb, "[^\n]+") do
        if #lines >= 6 then break end
        -- 不要的：标题行、本文件的（DuneTile 后面不跟字母：不是客户端摆网格的 DuneTiles）、C 函数（pcall 之类）、尾调用的占位行
        if line ~= "" and not string.find(line, "stack traceback", 1, true) and not string.find(line, "DuneTile[^%a]")
          and not string.find(line, "[C]", 1, true) and not string.find(line, "tail call", 1, true) then
          lines[#lines + 1] = line
        end
      end
    end
    bad.first = string.format("x=%s z=%s | %s", tostring(x), tostring(z), table.concat(lines, " < "))
  end
  if D.onBad then pcall(D.onBad, x, z) end   -- 测试用
end

local function cubic(u, v)
  local i0, j0 = floor(u), floor(v)
  local t, s = u - i0, v - j0
  local t2, s2 = t * t, s * s
  local a0 = ((-t + 2) * t - 1) * t * 0.5
  local a1 = ((3 * t - 5) * t2 + 2) * 0.5
  local a2 = ((-3 * t + 4) * t + 1) * t * 0.5
  local a3 = (t - 1) * t2 * 0.5
  local b0 = ((-s + 2) * s - 1) * s * 0.5
  local b1 = ((3 * s - 5) * s2 + 2) * 0.5
  local b2 = ((-3 * s + 4) * s + 1) * s * 0.5
  local b3 = (s - 1) * s2 * 0.5
  local j1 = j0 % N
  local jm, j2, j3 = (j1 - 1) % N + 1, (j1 + 1) % N + 1, (j1 + 2) % N + 1
  j1 += 1
  local i1 = i0 % N
  local r0 = ((i1 - 1) % N) * N
  local r1 = i1 * N
  local r2 = ((i1 + 1) % N) * N
  local r3 = ((i1 + 2) % N) * N
  return a0 * (H[r0 + jm] * b0 + H[r0 + j1] * b1 + H[r0 + j2] * b2 + H[r0 + j3] * b3)
    + a1 * (H[r1 + jm] * b0 + H[r1 + j1] * b1 + H[r1 + j2] * b2 + H[r1 + j3] * b3)
    + a2 * (H[r2 + jm] * b0 + H[r2 + j1] * b1 + H[r2 + j2] * b2 + H[r2 + j3] * b3)
    + a3 * (H[r3 + jm] * b0 + H[r3 + j1] * b1 + H[r3 + j2] * b2 + H[r3 + j3] * b3)
end
local function linear(P, n, u, v)
  local i0, j0 = floor(u), floor(v)
  local t, s = u - i0, v - j0
  local i1, j1 = i0 % n, j0 % n
  local i2, j2 = (i1 + 1) % n, (j1 + 1) % n
  local a = P[i1 * n + j1 + 1] * (1 - s) + P[i1 * n + j2 + 1] * s
  local b = P[i2 * n + j1 + 1] * (1 - s) + P[i2 * n + j2 + 1] * s
  return a + (b - a) * t
end
function D.h(x, z, lod)
  if x - x ~= 0 or z - z ~= 0 then   -- NaN、无穷大：自己减自己不是 0
    badIn(x, z)
    return MEAN
  end
  x += OX
  z += OZ
  if lod and lod > 180 then
    local m = (lod > 1500) and 4 or ((lod > 750) and 3 or ((lod > 380) and 2 or 1))
    local k = 2 ^ m
    local o = (k - 1) * 0.5
    return linear(MIP[m], MN[m], (x / CELL - o) / k, (z / CELL - o) / k)
  end
  return cubic(x / CELL, z / CELL)
end
-- 这一点的坡度（往 +X、+Z 每格升多少）
function D.grad(x, z)
  if x - x ~= 0 or z - z ~= 0 then
    badIn(x, z)
    return 0, 0
  end
  x += OX
  z += OZ
  local e = 6
  return (cubic((x + e) / CELL, z / CELL) - cubic((x - e) / CELL, z / CELL)) / (2 * e),
    (cubic(x / CELL, (z + e) / CELL) - cubic(x / CELL, (z - e) / CELL)) / (2 * e)
end
D.CREDIT = "Dune - Arrakis (WIP) by Rostenbach (sketchfab.com/Rostenbach), CC BY 4.0 — resampled, made seamless, vertical scale 0.75"

return D

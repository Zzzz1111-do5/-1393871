--!native
--!optimize 2
-- 地图的底图：把 Map.height 算成一张有明暗的地形浮雕（用户 12-27「目前这套ui做的太不像真正的游戏了」：原来的小地图是一块平涂的土黄色，看不出哪里是坡）
--   · 用一行行带 UIGradient 的色条拼：96 行，每行 3 段，每段 20 个颜色点（ColorSequence 的上限）——一行 58 个点，中间引擎自己过渡。
--     不用 EditableImage：上线的游戏里画不出来（紫黑块，用户 11-29），Studio 和上线的游戏看到的是同一张
--   · 光从西北上方来；谷底压暗、脊线提亮；水面按深浅上色
--   只管算颜色（客户端 MapUI.lua 摆色条；测试、离线预览也用它）
local Relief = {}

local floor, sqrt, max, min = math.floor, math.sqrt, math.max, math.min
local ROWS, SEGS = 96, 3
Relief.ROWS, Relief.SEGS = ROWS, SEGS

-- 配色（低处 → 高处；都压得偏暗偏灰，上面要放得住据点、图标）。ex = 坡夸张几倍；shallow / deep = 水
local function v3(r, g, b) return { r, g, b } end
local PAL = {
  sand = { lo = v3(92, 71, 47), hi = v3(158, 128, 90), ex = 2.2 },
  mistfall = { lo = v3(50, 64, 40), hi = v3(108, 110, 88), ex = 1.6, shallow = v3(40, 78, 78), deep = v3(18, 42, 50) },
  vermilion = { lo = v3(76, 84, 54), hi = v3(140, 138, 132), ex = 1.2, shallow = v3(44, 84, 90), deep = v3(22, 50, 60) },
  snow = { lo = v3(112, 120, 130), hi = v3(186, 192, 200), ex = 1.4 },
  land = { lo = v3(62, 72, 50), hi = v3(118, 116, 100), ex = 1.8, shallow = v3(42, 62, 74), deep = v3(19, 30, 43) },
}
-- air：开飞机看的整片大图（一条色条盖一两公里）——沙丘在这个比例上只剩重复的碎纹，坡压平、颜色收窄
function Relief.pal(Map, air)
  local p = (Map.HOGGAR and PAL.sand) or (Map.MISTFALL and PAL.mistfall) or (Map.VERMILION and PAL.vermilion) or (Map.SNOW and PAL.snow) or PAL.land
  local mid = {}
  for i = 1, 3 do mid[i] = (p.lo[i] + p.hi[i]) / 2 end
  p.mean = Color3.fromRGB(mid[1], mid[2], mid[3])
  if not air or not Map.HOGGAR then return p end
  local q = { ex = 0.35, mean = p.mean, lo = {}, hi = {} }
  for i = 1, 3 do q.lo[i], q.hi[i] = mid[i] + (p.lo[i] - mid[i]) * 0.3, mid[i] + (p.hi[i] - mid[i]) * 0.3 end
  return q
end

-- 光的方向（北 = −Z = 图的上边；西 = −X = 图的左边）
local LX, LY, LZ = -0.58, 0.62, -0.53
do
  local l = sqrt(LX * LX + LY * LY + LZ * LZ)
  LX, LY, LZ = LX / l, LY / l, LZ / l
end

-- 算一张正方形的图：左上角 (x0, z0)、边长 span。返回 rows[r][s]（r = 0～ROWS：第 r 行的上边那条线；s = 1～SEGS）= ColorSequence。
--   pause()：每算完一行叫一次（客户端在这里让出时间）；返回 false = 不用算了（返回 nil）
function Relief.rows(Map, x0, z0, span, pal, pause)
  local KEYS = SEGS * 19
  local nx, nz = KEYS * 2 + 1, ROWS * 2 + 1   -- 高度格子：两个颜色点之间、两行之间各多取一个，再平均——窄沟、陡坡不会漏掉
  local dx, dz = span / (nx - 1), span / (nz - 1)
  local W = nx + 2
  local H = table.create(W * (nz + 2), 0)
  local height = Map.height
  local lo, hi = math.huge, -math.huge
  for j = -1, nz do
    local z, o = z0 + j * dz, (j + 1) * W + 2
    for i = -1, nx do
      local h = (height(x0 + i * dx, z))
      H[o + i] = h
      if h < lo then lo = h end
      if h > hi then hi = h end
    end
    if pause and pause() == false then return nil end
  end
  if pal.shallow then lo = max(lo, 0) end
  local rng = max(hi - lo, 1)
  -- 周围一公里来的平均高度（前缀和）：比周围低的是谷、高的是脊
  local SW = W + 1
  local sum = table.create(SW * (nz + 3), 0)
  for j = 1, nz + 2 do
    local acc = 0
    for i = 1, W do
      acc += H[(j - 1) * W + i]
      sum[j * SW + i + 1] = sum[(j - 1) * SW + i + 1] + acc
    end
  end
  if pause and pause() == false then return nil end
  local rx, rz = 6, 10
  local function wide(i, j)   -- i、j 从 0 起
    local a, b = max(0, i + 1 - rx), min(W, i + 2 + rx)
    local c, d = max(0, j + 1 - rz), min(nz + 2, j + 2 + rz)
    return (sum[d * SW + b + 1] - sum[c * SW + b + 1] - sum[d * SW + a + 1] + sum[c * SW + a + 1]) / ((b - a) * (d - c))
  end
  local ex = pal.ex
  local lr, lg, lb = pal.lo[1], pal.lo[2], pal.lo[3]
  local hr, hg, hb = pal.hi[1], pal.hi[2], pal.hi[3]
  local sh, dp = pal.shallow, pal.deep
  -- 每个高度格子的颜色
  local R, G, B = table.create(nx * nz, 0), table.create(nx * nz, 0), table.create(nx * nz, 0)
  for j = 0, nz - 1 do
    local o, q = (j + 1) * W + 2, j * nx + 1
    for i = 0, nx - 1 do
      local h = H[o + i]
      if sh and h <= 0.3 then
        local k = min(max(-h / 12, 0), 1)
        R[q + i], G[q + i], B[q + i] = sh[1] + (dp[1] - sh[1]) * k, sh[2] + (dp[2] - sh[2]) * k, sh[3] + (dp[3] - sh[3]) * k
      else
        local gx = (H[o + i + 1] - H[o + i - 1]) / (2 * dx) * ex
        local gz = (H[o + i + W] - H[o + i - W]) / (2 * dz) * ex
        local s = (LY - gx * LX - gz * LZ) / sqrt(1 + gx * gx + gz * gz) / LY   -- 平地 = 1
        local cv = min(max((h - wide(i, j)) / (0.12 * rng), -1), 1)
        local k = min(max(0.36 + 0.64 * s, 0.24), 1.6) * (1 + 0.12 * cv)
        local t = min(max((h - lo) / rng, 0), 1)
        R[q + i] = min((lr + (hr - lr) * t) * k, 255)
        G[q + i] = min((lg + (hg - lg) * t) * k, 255)
        B[q + i] = min((lb + (hb - lb) * t) * k * (1 + 0.1 * max(1 - k, 0)), 255)   -- 背光面略冷
      end
    end
    if pause and pause() == false then return nil end
  end
  -- 收成 ROWS + 1 行、每行 KEYS + 1 个点（1-2-1 平均）
  local out = {}
  local new, key = Color3.new, ColorSequenceKeypoint.new
  local function at(A, i, j)
    local i0, i1 = max(i - 1, 0), min(i + 1, nx - 1)
    local j0, j1 = max(j - 1, 0) * nx + 1, min(j + 1, nz - 1) * nx + 1
    local jm = j * nx + 1
    return (A[jm + i] * 4 + (A[jm + i0] + A[jm + i1] + A[j0 + i] + A[j1 + i]) * 2 + A[j0 + i0] + A[j0 + i1] + A[j1 + i0] + A[j1 + i1]) / 4080
  end
  for r = 0, ROWS do
    local row, prev = {}, nil
    for s = 0, SEGS - 1 do
      local pts = {}
      for k = 0, 19 do
        if k == 0 and prev then
          pts[1] = key(0, prev)
        else
          local i = (s * 19 + k) * 2
          local c = new(at(R, i, r * 2), at(G, i, r * 2), at(B, i, r * 2))
          pts[k + 1] = key(k / 19, c)
          prev = c
        end
      end
      row[s + 1] = ColorSequence.new(pts)
    end
    out[r] = row
    if pause and pause() == false then return nil end
  end
  return out
end

return Relief

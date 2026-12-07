--!optimize 2
-- 建国（沙盘指挥）——地图「河谷」：按种子算出高度、材质、网格（通行、高低、矿、树、路）、出生点、油井、城镇。
--   服务器（寻路、高地、矿）和客户端（写地形、摆树、摆城镇）各算一遍，结果一样（不用 math.noise：自己的散列噪声，Luau 和模拟器的 Lua 5.4 算出来一模一样）。
--   布局绕地图中心转 180° 对称（1 对 1 西北对东南、2 对 2 西对东都公平）：
--     四角基地高地（两条坡道 = 咽喉）· 中间一条南北向的河、北中南三座桥 · 正中跨河的中立城镇 · 东西两块台地（高地，顶上有油井）·
--     城镇边上四口油井 · 每个基地两片矿 · 中路四片富矿 · 林地（挡路）
local RS = game:GetService("ReplicatedStorage")
local D = require(RS:WaitForChild("RtsDefs"))

local M = {}
M.GROUND, M.PLAT, M.MESA, M.BED, M.WATER = 24, 18, 14, 12, 21
M.BOTTOM = -32
M.DECK = 25.6
M.VOX = 4
M.NV = D.MAP / M.VOX   -- 448 列体素

local HALF, CELL, N = D.HALF, D.CELL, D.N
local floor, abs, sqrt, max, min, sin, pi = math.floor, math.abs, math.sqrt, math.max, math.min, math.sin, math.pi

local function clamp01(x) if x < 0 then return 0 elseif x > 1 then return 1 end return x end
local function smooth(t) t = clamp01(t) return t * t * (3 - 2 * t) end

-- 散列噪声：中间值都在 2^53 以内（模拟器的整数和 Luau 的浮点结果一样）
local P = 1000003
local function hash2(ix, iz, s)
  local n = (ix * 73856093 + iz * 19349663 + s * 83492791) % P
  n = (n * n) % P
  n = (n * 7919 + 104729) % P
  return n / P
end
local function vnoise(x, z, s)
  local ix, iz = floor(x), floor(z)
  local fx, fz = x - ix, z - iz
  local ux, uz = fx * fx * (3 - 2 * fx), fz * fz * (3 - 2 * fz)
  local a, b = hash2(ix, iz, s), hash2(ix + 1, iz, s)
  local c, d = hash2(ix, iz + 1, s), hash2(ix + 1, iz + 1, s)
  local ab = a + (b - a) * ux
  return ab + ((c + (d - c) * ux) - ab) * uz
end
M.vnoise = vnoise
M.hash2 = hash2

-- 圆角矩形的有符号距离（里面是负的）
local function sdRect(px, pz, hx, hz, rc)
  local qx, qz = abs(px) - (hx - rc), abs(pz) - (hz - rc)
  local ox, oz = max(qx, 0), max(qz, 0)
  return sqrt(ox * ox + oz * oz) + min(max(qx, qz), 0) - rc
end

-- 河：x = xr(z)（奇函数：绕中心转 180° 对称）
local function riverX(z) return 55 * sin(z * pi / 700) + 18 * sin(z * pi / 260) end
M.riverX = riverX

---------------------------------------------------------------- 布局（固定；种子只改起伏、林地、城镇的样子）

local S2 = 0.70710678
-- 出生点：1 西北、2 东南、3 东北、4 西南（两个人用 1、2）；dirs：两条坡道朝哪（第一条朝中间）
local STARTS = {
  { x = -560, z = -560, dirs = { { S2, S2 }, { 1, 0 } } },
  { x = 560, z = 560, dirs = { { -S2, -S2 }, { -1, 0 } } },
  { x = 560, z = -560, dirs = { { -S2, S2 }, { -1, 0 } } },
  { x = -560, z = 560, dirs = { { S2, -S2 }, { 1, 0 } } },
}
local PLAT_HX, PLAT_RC, PLAT_CLIFF = 140, 50, 14
local RAMP_W, RAMP_L = 26, 76
local MESAS = { { x = -380, z = 0, hx = 64, hz = 88 }, { x = 380, z = 0, hx = 64, hz = 88 } }
local MESA_RC, MESA_CLIFF, MRAMP_W, MRAMP_L = 26, 10, 22, 64
local TOWN_HX, TOWN_HZ = 160, 110
local BRIDGE_Z = { -500, 0, 500 }
-- 油井：城镇边上四口、两块台地顶上各一口（抢的），每个基地高地外面不远一口（开局工程兵先去占）
local OILS = { { -205, -62 }, { 205, 62 }, { -205, 62 }, { 205, -62 }, { -380, 0 }, { 380, 0 },
  { -560, -330 }, { 560, 330 }, { 560, -330 }, { -560, 330 } }
local FIELDS = {
  { x = -470, z = -650, r = 28 }, { x = 470, z = 650, r = 28 },          -- 西北、东南高地上的近矿（开局就有钱进）
  { x = 470, z = -650, r = 28 }, { x = -470, z = 650, r = 28 },          -- 东北、西南高地上的近矿
  { x = -330, z = -440, r = 38 }, { x = 330, z = 440, r = 38 },          -- 西北、东南坡道下的主矿
  { x = -300, z = -650, r = 30 }, { x = 300, z = 650, r = 30 },          -- 西北、东南的副矿
  { x = 330, z = -440, r = 38 }, { x = -330, z = 440, r = 38 },          -- 东北、西南的主矿
  { x = 300, z = -650, r = 30 }, { x = -300, z = 650, r = 30 },          -- 东北、西南的副矿
  { x = -300, z = -200, r = 26, rich = true }, { x = 300, z = 200, r = 26, rich = true },
  { x = 300, z = -200, r = 26, rich = true }, { x = -300, z = 200, r = 26, rich = true },
}
-- 路（只是样子：沥青）：几条折线
local ROADS = {
  { { -175, 0 }, { 175, 0 } },
  { { -381, -381 }, { -230, -150 }, { -175, -20 }, { -175, 0 } },
  { { 381, 381 }, { 230, 150 }, { 175, 20 }, { 175, 0 } },
  { { 381, -381 }, { 230, -150 }, { 175, -20 }, { 175, 0 } },
  { { -381, 381 }, { -230, 150 }, { -175, 20 }, { -175, 0 } },
  { { -344, -560 }, { -160, -505 }, { -90, -500 }, { 12, -500 }, { 90, -505 }, { 344, -560 } },
  { { 344, 560 }, { 160, 505 }, { 90, 500 }, { -12, 500 }, { -90, 505 }, { -344, 560 } },
  { { -100, -104 }, { -100, 104 } }, { { 100, -104 }, { 100, 104 } },
}

-- 坡道：从高地边上往外的走廊（A 起点、u 方向、v 横向）
local function makeRamps()
  local ramps = {}
  for si, s in ipairs(STARTS) do
    for _, d in ipairs(s.dirs) do
      local ux, uz = d[1], d[2]
      local t = 0
      while sdRect(ux * t, uz * t, PLAT_HX, PLAT_HX, PLAT_RC) < 0 do t += 1 end
      ramps[#ramps + 1] = { ax = s.x + ux * t, az = s.z + uz * t, ux = ux, uz = uz, vx = -uz, vz = ux, w = RAMP_W, L = RAMP_L, plat = si }
    end
  end
  for mi, m in ipairs(MESAS) do
    for _, sz in ipairs({ -1, 1 }) do
      ramps[#ramps + 1] = { ax = m.x, az = m.z + sz * m.hz, ux = 0, uz = sz, vx = -sz, vz = 0, w = MRAMP_W, L = MRAMP_L, mesa = mi }
    end
  end
  return ramps
end
local RAMPS = makeRamps()

local function rampF(r, x, z)
  local dx, dz = x - r.ax, z - r.az
  local s = dx * r.ux + dz * r.uz + 4
  if s > r.L + 2 or s < -20 then return 0 end   -- 往回只延到高地里面一点（里面本来就是满高）：不能一直穿过去把对面也抬高
  local lat = abs(dx * r.vx + dz * r.vz)
  local hw = r.w / 2
  if lat > hw + 5 then return 0 end
  local lm = 1 - smooth((lat - hw) / 5)
  local along = 1 - clamp01(s / r.L)
  return along * lm
end

-- 一个点的地面高（不含桥面）
local function rawHeight(x, z, seed)
  -- 起伏：低频丘陵 + 小起伏；按 (x, z) 和 (−x, −z) 平均（对称）
  local n1 = vnoise(x / 170 + 50, z / 170 + 50, seed) + vnoise(-x / 170 + 50, -z / 170 + 50, seed)
  local n2 = vnoise(x / 46 + 9, z / 46 + 9, seed + 1) + vnoise(-x / 46 + 9, -z / 46 + 9, seed + 1)
  local h = M.GROUND + (n1 - 1) * 3.2 + (n2 - 1) * 0.9
  -- 基地高地
  for si, s in ipairs(STARTS) do
    local px, pz = x - s.x, z - s.z
    if abs(px) < PLAT_HX + RAMP_L + 30 and abs(pz) < PLAT_HX + RAMP_L + 30 then
      local d = sdRect(px, pz, PLAT_HX, PLAT_HX, PLAT_RC)
      local f = 1 - smooth(d / PLAT_CLIFF)
      for _, r in ipairs(RAMPS) do
        if r.plat == si then f = max(f, rampF(r, x, z)) end
      end
      if f > 0 then
        -- 高地顶上平一些（好摆建筑）
        local top = M.GROUND + M.PLAT + (n2 - 1) * 0.35
        h = h + (top - h) * f
      end
    end
  end
  -- 台地
  for mi, m in ipairs(MESAS) do
    local px, pz = x - m.x, z - m.z
    if abs(px) < m.hx + 40 and abs(pz) < m.hz + MRAMP_L + 20 then
      local d = sdRect(px, pz, m.hx, m.hz, MESA_RC)
      local f = 1 - smooth(d / MESA_CLIFF)
      for _, r in ipairs(RAMPS) do
        if r.mesa == mi then f = max(f, rampF(r, x, z)) end
      end
      if f > 0 then
        local top = M.GROUND + M.MESA + (n2 - 1) * 0.3
        h = h + (top - h) * f
      end
    end
  end
  -- 城镇：压平
  local dt = sdRect(x, z, TOWN_HX, TOWN_HZ, 30)
  if dt < 40 then
    local tf = 1 - smooth(dt / 40)
    h = h + (M.GROUND + (n2 - 1) * 0.15 - h) * tf
  end
  -- 河：城里是石砌的窄河道（陡岸），城外是缓坡的河滩
  local dxr = abs(x - riverX(z))
  if dxr < 42 then
    local inTown = (abs(z) < TOWN_HZ - 10)
    local t = inTown and smooth((dxr - 19) / 4) or smooth((dxr - 14) / 26)
    h = M.BED + (h - M.BED) * t
  end
  return h
end
M.rawHeight = rawHeight

local function distSeg(px, pz, ax, az, bx, bz)
  local abx, abz = bx - ax, bz - az
  local L2 = abx * abx + abz * abz
  local t = 0
  if L2 > 0 then t = clamp01(((px - ax) * abx + (pz - az) * abz) / L2) end
  local cx, cz = ax + abx * t - px, az + abz * t - pz
  return sqrt(cx * cx + cz * cz)
end
local function roadDist(x, z)
  local best = 1e9
  for _, r in ipairs(ROADS) do
    for k = 1, #r - 1 do
      local a, b = r[k], r[k + 1]
      local d = distSeg(x, z, a[1], a[2], b[1], b[2])
      if d < best then best = d end
    end
  end
  return best
end
M.roadDist = roadDist

---------------------------------------------------------------- 建一张图

function M.new(seed)
  seed = floor(tonumber(seed) or 1) % 9973
  local map = { seed = seed, N = N, NV = M.NV }
  local NV = M.NV
  -- 体素列中心的高
  local HV = table.create and table.create(NV * NV, 0) or {}
  for gz = 0, NV - 1 do
    local z = -HALF + (gz + 0.5) * M.VOX
    local row = gz * NV
    for gx = 0, NV - 1 do
      HV[row + gx + 1] = rawHeight(-HALF + (gx + 0.5) * M.VOX, z, seed)
    end
  end
  map.HV = HV
  local function hv(gx, gz)
    if gx < 0 then gx = 0 elseif gx > NV - 1 then gx = NV - 1 end
    if gz < 0 then gz = 0 elseif gz > NV - 1 then gz = NV - 1 end
    return HV[gz * NV + gx + 1]
  end
  map.hv = hv
  -- 任意一点的地面高：体素列中心之间双线性插值
  function map.height(x, z)
    local fx = (x + HALF) / M.VOX - 0.5
    local fz = (z + HALF) / M.VOX - 0.5
    local ix, iz = floor(fx), floor(fz)
    local tx, tz = fx - ix, fz - iz
    local a, b = hv(ix, iz), hv(ix + 1, iz)
    local c, d = hv(ix, iz + 1), hv(ix + 1, iz + 1)
    local ab = a + (b - a) * tx
    return ab + ((c + (d - c) * tx) - ab) * tz
  end
  -- 桥
  map.bridges = {}
  for _, bz in ipairs(BRIDGE_Z) do
    local xc = riverX(bz)
    local half = (abs(bz) < TOWN_HZ) and 30 or 46
    map.bridges[#map.bridges + 1] = { x0 = xc - half, x1 = xc + half, z0 = bz - 12, z1 = bz + 12, y = M.DECK, xc = xc, zc = bz }
  end
  local function deckAt(x, z)
    for _, b in ipairs(map.bridges) do
      if x >= b.x0 and x <= b.x1 and z >= b.z0 and z <= b.z1 then return b.y end
    end
    return nil
  end
  map.deckAt = deckAt
  -- 单位站在哪个高度（桥上是桥面）
  function map.surfaceY(x, z) return deckAt(x, z) or map.height(x, z) end
  function map.isHigh(x, z) return map.height(x, z) >= M.GROUND + D.HIGH_DY end

  -- 网格
  local NN = N * N
  local cellH, flat, pass, kind, ore, oreMax, road, tree = {}, {}, {}, {}, {}, {}, {}, {}
  map.cellH, map.flat, map.pass, map.kind, map.ore, map.oreMax, map.road, map.tree = cellH, flat, pass, kind, ore, oreMax, road, tree
  local function idx(i, j) return j * N + i + 1 end
  map.idx = idx
  -- 林地的噪声（对称）
  local function forestN(x, z)
    local a = vnoise(x / 110 + 300, z / 110 + 300, seed + 7) * 0.7 + vnoise(x / 36 + 70, z / 36 + 70, seed + 9) * 0.3
    local b = vnoise(-x / 110 + 300, -z / 110 + 300, seed + 7) * 0.7 + vnoise(-x / 36 + 70, -z / 36 + 70, seed + 9) * 0.3
    return (a + b) / 2
  end
  local function nearStart(x, z, r)
    for _, s in ipairs(STARTS) do
      local dx, dz = x - s.x, z - s.z
      if dx * dx + dz * dz < r * r then return true end
    end
    return false
  end
  local function inOilArea(x, z, r)
    for _, o in ipairs(OILS) do
      local dx, dz = x - o[1], z - o[2]
      if dx * dx + dz * dz < r * r then return true end
    end
    return false
  end
  local function inField(x, z, extra)
    for _, f in ipairs(FIELDS) do
      local dx, dz = x - f.x, z - f.z
      local r = f.r + extra
      if dx * dx + dz * dz < r * r then return f end
    end
    return nil
  end
  local function onRamp(x, z)
    for _, r in ipairs(RAMPS) do
      if rampF(r, x, z) > 0.02 then
        local s = (x - r.ax) * r.ux + (z - r.az) * r.uz
        if s > -6 then return true end
      end
    end
    return false
  end
  for j = 0, N - 1 do
    for i = 0, N - 1 do
      local k = idx(i, j)
      local a, b = hv(2 * i, 2 * j), hv(2 * i + 1, 2 * j)
      local c, d = hv(2 * i, 2 * j + 1), hv(2 * i + 1, 2 * j + 1)
      local lo, hi = min(min(a, b), min(c, d)), max(max(a, b), max(c, d))
      local x, z = D.cellCenter(i, j)
      local h = (a + b + c + d) / 4
      local dk = deckAt(x, z)
      cellH[k] = dk or h
      flat[k] = hi - lo
      local kd = 0   -- 0 地面 1 水 2 陡坡 3 林 4 桥
      if dk then kd = 4
      elseif h < M.WATER - 0.3 then kd = 1
      elseif hi - lo > 5.5 then kd = 2 end
      if i < 2 or j < 2 or i >= N - 2 or j >= N - 2 then kd = 2 end   -- 沙盘框边上
      local rd = roadDist(x, z)
      road[k] = (rd < 6) and true or false
      if kd == 0 and not road[k] and rd > 12 then
        local dxr = abs(x - riverX(z))
        if dxr > 54 and sdRect(x, z, TOWN_HX, TOWN_HZ, 30) > 30 and not nearStart(x, z, 205) and not inOilArea(x, z, 34)
          and not inField(x, z, 12) and not onRamp(x, z) and hi - lo < 3.5 then
          local onMesa = false
          for _, m in ipairs(MESAS) do
            if sdRect(x - m.x, z - m.z, m.hx + 14, m.hz + 14, MESA_RC) < 0 then onMesa = true end
          end
          if not onMesa and forestN(x, z) > 0.64 then kd = 3 end
        end
      end
      kind[k] = kd
      tree[k] = (kd == 3)
      pass[k] = (kd == 0 or kd == 4) and 1 or 0
      ore[k], oreMax[k] = 0, 0
    end
  end
  -- 矿：田里平的、能走的格（边缘按噪声缺一点，不是正圆）
  map.fields = {}
  for fi, f in ipairs(FIELDS) do
    local cells = {}
    local ci, cj = D.toCell(f.x, f.z)
    local R = floor(f.r / CELL) + 2
    for j = cj - R, cj + R do
      for i = ci - R, ci + R do
        if D.inMap(i, j) then
          local k = idx(i, j)
          local x, z = D.cellCenter(i, j)
          local dx, dz = x - f.x, z - f.z
          local d = sqrt(dx * dx + dz * dz)
          local wob = 0.72 + 0.42 * vnoise(x / 18 + fi * 13, z / 18, seed + 11)
          if d < f.r * wob and pass[k] == 1 and kind[k] == 0 and not road[k] and flat[k] < 3 then
            local amt = D.ORE_CELL * (f.rich and 1.6 or 1) * (0.75 + 0.5 * vnoise(x / 9, z / 9, seed + 12))
            amt = floor(amt)
            ore[k], oreMax[k] = amt, amt
            cells[#cells + 1] = k
          end
        end
      end
    end
    map.fields[fi] = { x = f.x, z = f.z, r = f.r, rich = f.rich, cells = cells }
  end
  -- 出生点
  map.starts = {}
  for si, s in ipairs(STARTS) do
    local i, j = D.toCell(s.x, s.z)
    map.starts[si] = { x = s.x, z = s.z, i = i, j = j, dirs = s.dirs }
  end
  -- 油井（2 × 2 格，左上角那格）
  map.oils = {}
  for _, o in ipairs(OILS) do
    local i, j = D.toCell(o[1] - CELL / 2, o[2] - CELL / 2)
    map.oils[#map.oils + 1] = { i0 = i, j0 = j }
  end
  -- 城镇的楼：西岸按块排，东岸 = 西岸转 180°
  map.civs = {}
  do
    local west = {}
    -- 街区：z 方向三段（主路 z = 0 两边、北边、南边），x 方向两段（十字街 x = −100 两边）
    local blocksZ = { { -100, -60 }, { -48, -12 }, { 12, 48 }, { 60, 100 } }
    local blocksX = { { -158, -112 }, { -88, -46 } }
    -- 12-07 晚：城里多几种楼（学校、仓库、加油站、教堂、市政厅）
    local kinds = { "apart", "house", "shop", "office", "house", "apart", "tower", "shop", "school", "warehouse", "house", "gas", "apart", "church", "shop", "hall" }
    for _, bx in ipairs(blocksX) do
      for bj, bz in ipairs(blocksZ) do
        local i0, j0 = D.toCell(bx[1] + 1, bz[1] + 1)
        local i1, j1 = D.toCell(bx[2] - 1, bz[2] - 1)
        local i = i0
        while i <= i1 do
          local w = (i1 - i + 1 >= 3 and hash2(i, bj, seed + 31) > 0.5) and 3 or 2
          if i + w - 1 > i1 then w = i1 - i + 1 end
          local j = j0
          while j <= j1 do
            local dd = (j1 - j + 1 >= 3 and hash2(i, j, seed + 33) > 0.6) and 3 or 2
            if j + dd - 1 > j1 then dd = j1 - j + 1 end
            if w >= 2 and dd >= 2 then
              local kd = kinds[(floor(hash2(i, j, seed + 35) * #kinds) % #kinds) + 1]
              west[#west + 1] = { i0 = i, j0 = j, w = w, d = dd, kind = kd, floors = 1 + floor(hash2(j, i, seed + 37) * ((kd == "tower") and 6 or 3)) }
            end
            j += dd + ((hash2(i, j, seed + 39) > 0.7) and 1 or 0)
          end
          i += w + 1
        end
      end
    end
    for _, c in ipairs(west) do
      map.civs[#map.civs + 1] = c
      -- 转 180°：格 (i, j) → (N − 1 − i, N − 1 − j)；左上角换成新的左上角
      map.civs[#map.civs + 1] = { i0 = N - c.i0 - c.w, j0 = N - c.j0 - c.d, w = c.w, d = c.d, kind = c.kind, floors = c.floors, rot = true }
    end
  end
  -- 城里的楼、油井占的格不长树、不长矿
  local function clearRect(i0, j0, w, d)
    for j = j0, j0 + d - 1 do
      for i = i0, i0 + w - 1 do
        if D.inMap(i, j) then
          local k = idx(i, j)
          if kind[k] == 3 then kind[k], tree[k], pass[k] = 0, false, 1 end
          ore[k], oreMax[k] = 0, 0
        end
      end
    end
  end
  for _, o in ipairs(map.oils) do clearRect(o.i0 - 1, o.j0 - 1, 4, 4) end
  for _, c in ipairs(map.civs) do clearRect(c.i0, c.j0, c.w, c.d) end

  -- 走一步的规则（静态）：8 个方向能不能从这一格走到隔壁——两格都能走、高差不大、斜着走两边不能是障碍
  local DIRS = { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 }, { 1, 1 }, { 1, -1 }, { -1, 1 }, { -1, -1 } }
  map.DIRS = DIRS
  local mask = {}
  map.mask = mask
  for j = 0, N - 1 do
    for i = 0, N - 1 do
      local k = idx(i, j)
      local m = 0
      if pass[k] == 1 then
        for di, dd in ipairs(DIRS) do
          local ni, nj = i + dd[1], j + dd[2]
          if D.inMap(ni, nj) then
            local nk = idx(ni, nj)
            if pass[nk] == 1 then
              local step = abs(cellH[nk] - cellH[k])
              local ok = step <= ((di > 4) and 6.5 or 5)
              if ok and di > 4 then
                ok = pass[idx(i + dd[1], j)] == 1 and pass[idx(i, j + dd[2])] == 1
              end
              if ok then m += 2 ^ (di - 1) end
            end
          end
        end
      end
      mask[k] = m
    end
  end
  -- 连通块（静态）：寻路先看起点、终点在不在一块里
  local region = {}
  map.region = region
  local nreg = 0
  for k = 1, NN do region[k] = 0 end
  local BIT = {}
  for m = 0, 255 do
    for d = 1, 8 do BIT[m * 8 + d] = (floor(m / 2 ^ (d - 1)) % 2) == 1 end
  end
  map.BIT = BIT
  for k0 = 1, NN do
    if pass[k0] == 1 and region[k0] == 0 then
      nreg += 1
      local stack, sp = { k0 }, 1
      region[k0] = nreg
      while sp > 0 do
        local k = stack[sp]
        sp -= 1
        local i, j = (k - 1) % N, floor((k - 1) / N)
        local m = mask[k]
        for d = 1, 8 do
          if BIT[m * 8 + d] then
            local nk = idx(i + DIRS[d][1], j + DIRS[d][2])
            if region[nk] == 0 then
              region[nk] = nreg
              sp += 1
              stack[sp] = nk
            end
          end
        end
      end
    end
  end
  map.nRegions = nreg

  -- 地面材质（客户端写体素用）：路、城里的街、河床、岸、陡坡、高地、平原（草和土按噪声）
  local MAT = {
    grass = "LeafyGrass", dirt = "Ground", sand = "Sand", rock = "Rock", road = "Asphalt", pave = "Pavement", mud = "Mud", slate = "Slate",
    bank = "Cobblestone", base = "Ground", ore = "Ground",
  }
  map.MAT = MAT
  -- 一列体素的表层材质
  function map.surfaceMat(gx, gz)
    local x, z = -HALF + (gx + 0.5) * M.VOX, -HALF + (gz + 0.5) * M.VOX
    local h = hv(gx, gz)
    local slope = max(abs(hv(gx + 1, gz) - hv(gx - 1, gz)), abs(hv(gx, gz + 1) - hv(gx, gz - 1))) / (2 * M.VOX)
    local i, j = floor(gx / 2), floor(gz / 2)
    local k = idx(min(i, N - 1), min(j, N - 1))
    local dxr = abs(x - riverX(z))
    local inTown = sdRect(x, z, TOWN_HX, TOWN_HZ, 30) < 0
    if h < M.WATER - 0.2 then return (inTown and dxr > 17) and MAT.bank or MAT.mud end
    if inTown and dxr < 26 then return MAT.bank end
    if slope > 0.75 then return MAT.rock end
    if road[k] then return inTown and MAT.road or MAT.road end
    if inTown then return MAT.pave end
    if oreMax[k] > 0 then return MAT.ore end
    if dxr < 50 then return MAT.sand end
    if slope > 0.42 then return MAT.slate end
    if h > M.GROUND + 10 then
      return (vnoise(x / 30, z / 30, seed + 41) > 0.68) and MAT.dirt or MAT.grass
    end
    local n = vnoise(x / 60 + 5, z / 60 + 5, seed + 43) * 0.75 + vnoise(x / 14, z / 14, seed + 44) * 0.25
    if n > 0.72 then return MAT.dirt elseif n < 0.16 then return MAT.sand end
    return MAT.grass
  end
  -- 土层（剖面）：表层往下 3 格是土、再往下岩石、最底下板岩
  function map.layerMat(depth)
    if depth < 3 then return nil elseif depth < 12 then return MAT.dirt elseif depth < 28 then return MAT.rock end
    return MAT.slate
  end
  return map
end

-- 给别处用的布局常数
M.STARTS, M.MESAS, M.OILS, M.FIELDS, M.ROADS, M.BRIDGE_Z = STARTS, MESAS, OILS, FIELDS, ROADS, BRIDGE_Z
M.TOWN_HX, M.TOWN_HZ = TOWN_HX, TOWN_HZ
M.sdRect = sdRect

return M

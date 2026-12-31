--!optimize 2
-- 「铁冠」战场地图（服务器、客户端共用，按种子算出来一模一样）：起伏的草场、北边一道缓坡、两翼的树林、东边一个小村子、一条土路。
--   服务器用它算高度（箭落点、居高临下）、树林里走得慢；客户端用它写 Roblox 地形、种树、盖房子。
--   坐标：格。x 东西、z 南北；一方（D.SIDES[1]）在南边（z > 0）布阵、朝北（−z）打；二方在北边朝南。
local D = require(script.Parent:WaitForChild("MedDefs"))

local M = {}
local sin, cos, exp, floor, sqrt, abs, max = math.sin, math.cos, math.exp, math.floor, math.sqrt, math.abs, math.max

-- 自己的伪随机（服务器、客户端结果一样，不依赖 Random 的实现）
local function rng(seed)
  local s = (seed or 1) % 2147483647
  if s <= 0 then s = s + 2147483646 end
  return function(a, b)
    s = (s * 48271) % 2147483647
    local u = s / 2147483647
    if a == nil then return u end
    return a + (b - a) * u
  end
end
M.rng = rng

function M.new(seed)
  local map = { seed = seed or 1, HALF = D.HALF }
  local r = rng(seed or 1)
  local a1, a2, a3, a4 = r(0, 6.28), r(0, 6.28), r(0, 6.28), r(0, 6.28)
  -- 北边的岭（二方背后）、西南一个小丘、东边村子那块平地
  local hills = {
    { x = r(-200, 200), z = -760, rx = 520, rz = 300, h = 34 },
    { x = r(-700, -500), z = r(250, 450), rx = 260, rz = 240, h = 22 },
    { x = r(500, 700), z = r(-450, -250), rx = 300, rz = 260, h = 18 },
  }
  local VX, VZ = r(380, 520), r(-80, 120)     -- 村子中心
  map.village = { x = VX, z = VZ }
  local ROADX = r(-120, 120)                  -- 土路（南北向，弯弯曲曲）

  local function roadX(z)
    return ROADX + 70 * sin(z / 300 + a2) + 30 * sin(z / 97 + a1)
  end
  map.roadX = roadX

  local function raw(x, z)
    local v = 7 * sin(x / 270 + a1) * cos(z / 330 + a2) + 3.5 * sin(x / 123 + a3) * sin(z / 141 + a4) + 1.2 * sin(x / 41 + a4) * cos(z / 53 + a3)
    for _, hl in ipairs(hills) do
      local dx, dz = (x - hl.x) / hl.rx, (z - hl.z) / hl.rz
      v = v + hl.h * exp(-(dx * dx + dz * dz) * 1.4)
    end
    -- 地图边上往外慢慢抬高（看不到地平线外的空）
    local e = max(abs(x), abs(z)) / D.HALF
    if e > 0.82 then v = v + (e - 0.82) * 260 end
    return v
  end
  -- 村子那块压平一点
  function map.h(x, z)
    local v = raw(x, z)
    local dv = sqrt((x - VX) ^ 2 + (z - VZ) ^ 2)
    if dv < 220 then
      local k = 1 - dv / 220
      k = k * k * (3 - 2 * k)
      v = v * (1 - k * 0.75) + raw(VX, VZ) * k * 0.75
    end
    return v
  end
  -- 坡度（客户端铺地表材质用：陡的地方露土、石头）
  function map.slope(x, z)
    local e = 4
    local dx = map.h(x + e, z) - map.h(x - e, z)
    local dz = map.h(x, z + e) - map.h(x, z - e)
    return sqrt(dx * dx + dz * dz) / (2 * e)
  end

  -- 树林：两翼各一片大的 + 零星几片小的
  map.forests = {
    { x = -760 + r(-60, 60), z = r(-200, 100), rx = 220, rz = 420, dens = 1.0 },
    { x = 780 + r(-60, 60), z = r(-650, -350), rx = 200, rz = 260, dens = 0.9 },
    { x = r(-350, -150), z = r(-120, 60), rx = 90, rz = 70, dens = 0.7 },
    { x = r(200, 320), z = r(520, 700), rx = 110, rz = 80, dens = 0.6 },
  }
  local function forestK(x, z)
    local best = 0
    for _, f in ipairs(map.forests) do
      local dx, dz = (x - f.x) / f.rx, (z - f.z) / f.rz
      local d = dx * dx + dz * dz
      if d < 1 then
        local k = (1 - d) * f.dens
        if k > best then best = k end
      end
    end
    return best
  end
  map.forestK = forestK
  -- 树：每棵 {x, z, kind 1 阔叶 2 松 3 枯树, s 缩放, rot}
  map.trees = {}
  for _, f in ipairs(map.forests) do
    local n = floor(f.rx * f.rz / 900 * f.dens)
    for _ = 1, n do
      local a, d = r(0, 6.283), sqrt(r())
      local x, z = f.x + cos(a) * d * f.rx, f.z + sin(a) * d * f.rz
      if forestK(x, z) > 0.05 then
        local kind = (r() < 0.62) and 1 or ((r() < 0.85) and 2 or 3)
        map.trees[#map.trees + 1] = { x = x, z = z, kind = kind, s = r(0.8, 1.35), rot = r(0, 6.283) }
      end
    end
  end
  -- 零星的树（田边、路边）
  for _ = 1, 70 do
    local x, z = r(-D.HALF * 0.85, D.HALF * 0.85), r(-D.HALF * 0.85, D.HALF * 0.85)
    if abs(z) > 380 or abs(x) > 520 then
      map.trees[#map.trees + 1] = { x = x, z = z, kind = (r() < 0.75) and 1 or 2, s = r(0.9, 1.3), rot = r(0, 6.283) }
    end
  end

  -- 村子：房子 {x, z, rot, w, d, h, kind}（kind 1 木骨泥墙、2 石屋、3 谷仓）+ 篱笆、田
  map.houses = {}
  local nH = 9
  for i = 1, nH do
    local a = i / nH * 6.283 + r(-0.25, 0.25)
    local d = r(45, 120)
    local x, z = VX + cos(a) * d, VZ + sin(a) * d
    local kind = (i % 4 == 0) and 3 or ((i % 3 == 0) and 2 or 1)
    local w, dd = r(26, 38), r(20, 28)
    if kind == 3 then w, dd = r(40, 52), r(26, 32) end
    map.houses[#map.houses + 1] = { x = x, z = z, rot = a + 1.5708 + r(-0.2, 0.2), w = w, d = dd, h = (kind == 3) and r(26, 32) or r(18, 24), kind = kind }
  end
  -- 田：村子周围几块耕地（客户端铺成 Ground 的条纹）
  map.fields = {}
  for i = 1, 5 do
    local a = r(0, 6.283)
    local d = r(170, 260)
    map.fields[#map.fields + 1] = { x = VX + cos(a) * d, z = VZ + sin(a) * d, w = r(90, 140), d = r(60, 100), rot = r(0, 3.14) }
  end

  function map.inHouse(x, z, pad)
    pad = pad or 0
    for _, hs in ipairs(map.houses) do
      local dx, dz = x - hs.x, z - hs.z
      local c, s = cos(-hs.rot), sin(-hs.rot)
      local lx, lz = dx * c - dz * s, dx * s + dz * c
      if abs(lx) < hs.w / 2 + pad and abs(lz) < hs.d / 2 + pad then return hs end
    end
    return nil
  end

  function map.inField(x, z)
    for _, f in ipairs(map.fields) do
      local dx, dz = x - f.x, z - f.z
      local c, s = cos(-f.rot), sin(-f.rot)
      local lx, lz = dx * c - dz * s, dx * s + dz * c
      if abs(lx) < f.w / 2 and abs(lz) < f.d / 2 then return f, lx, lz end
    end
    return nil
  end

  -- 地表材质（客户端写地形用）
  function map.surface(x, z)
    if abs(x - roadX(z)) < 7 then return "Ground" end
    local f, lx = map.inField(x, z)
    if f then
      return (floor(lx / 6) % 2 == 0) and "Ground" or "Grass"
    end
    local sl = map.slope(x, z)
    if sl > 0.9 then return "Rock" end
    if sl > 0.55 then return "Ground" end
    local fk = forestK(x, z)
    if fk > 0.25 then return "LeafyGrass" end
    return "Grass"
  end

  -- 走路的快慢（树林里慢、路上快一点）
  function map.slow(x, z)
    local fk = forestK(x, z)
    if fk > 0.2 then return 0.7 end
    if abs(x - roadX(z)) < 7 then return 1.05 end
    return 1.0
  end

  -- 布阵区：一方南边、二方北边（中心 z、半宽、半深）
  map.deploy = {
    [1] = { x = 0, z = 440, w = 560, d = 170, face = 0 },        -- 朝北（−z）：两军相距约 250 米
    [2] = { x = 0, z = -440, w = 560, d = 170, face = math.pi },  -- 朝南（+z）
  }
  return map
end

return M

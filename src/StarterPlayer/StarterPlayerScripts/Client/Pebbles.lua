-- 全面大战场（客户端）——阿哈加尔地上的碎石（只在本机画、跟着镜头）
--   12-01 盲评（拿战雷截图当标准）：「参考图沙地上撒着成千上万颗深色的小石子，疏密一片片不一样——这才看得出尺度；我们的近处一片光溜溜」
--   · 镜头周围 160 格里按 7 格的格子撒：每格有没有、几颗、多大、朝哪按格子号查随机数（同一个地方每次都一样，来回飞不会变）
--   · 疏密按地面：砾石平原、火山高原最密，石头城附近（落下来的碎块）密，开阔的沙地稀，沙海里几乎没有；路、基地、盐沼、菜园里没有
--   · 大多是深褐发黑的（太阳晒黑的沙漆），一成多是砂岩色的；方块、楔形、角锥混着摆，半埋在沙里
--   · 镜头离地超过 400 格、在大厅 / 训练场时收起来；不碰撞、不挡射线、不投影子
local Pebbles = {}

function Pebbles.init(G)
  local Map = G.Map
  local RunService = game:GetService("RunService")
  local V, CF, RGB = Vector3.new, CFrame.new, Color3.fromRGB
  local floor, max, min, sqrt = math.floor, math.max, math.min, math.sqrt
  local now = os.clock

  local CELL, RAD, POOL = 7, 160, 2600
  local PARK = CF(0, -60000, 0)
  local folder = nil
  local pool, free = {}, {}
  local cells = {}       -- [键] = { 零件… }（空格子 = false）
  local nCells, nShown = 0, 0
  local on = false
  local MAT = Enum.Material

  -- 格子号 → 0～1 的随机数（不用 math.random：同一个格子每次都一样）
  local function rnd(i, k, s)
    local n = math.sin(i * 12.9898 + k * 78.233 + s * 37.719) * 43758.5453
    return n - floor(n)
  end
  local function key(i, k) return (i + 65536) * 131072 + (k + 65536) end

  local SHAPES = { "Part", "WedgePart", "CornerWedgePart" }
  local DARK = { RGB(62, 48, 38), RGB(74, 58, 44), RGB(54, 44, 38), RGB(86, 66, 48), RGB(66, 56, 50) }
  local LIGHT = { RGB(176, 132, 90), RGB(160, 118, 80) }
  local function newPart(kind)
    local p = Instance.new(kind)
    p.Anchored = true
    p.CanCollide, p.CanQuery, p.CanTouch = false, false, false
    p.CastShadow = false
    p.Locked = true
    p.TopSurface, p.BottomSurface = Enum.SurfaceType.Smooth, Enum.SurfaceType.Smooth
    p.CFrame = PARK
    p.Parent = folder
    return p
  end
  local function take(kind)
    local list = free[kind]
    local p = list and table.remove(list)
    if p then return p end
    if #pool >= POOL then return nil end
    p = newPart(kind)
    table.insert(pool, p)
    return p
  end
  local moveL, moveCF = {}, {}
  local function park(p)
    moveL[#moveL + 1] = p
    moveCF[#moveCF + 1] = PARK
    local kind = p.ClassName
    free[kind] = free[kind] or {}
    table.insert(free[kind], p)
  end
  local function flush()
    if #moveL > 0 then
      workspace:BulkMoveTo(moveL, moveCF, Enum.BulkMoveMode.FireCFrameChanged)
      table.clear(moveL)
      table.clear(moveCF)
    end
  end

  -- 这一点有多密（每格有一颗的机会）
  local function density(x, z, m)
    local HT = Map.HT
    if m == MAT.Cobblestone then return 0.95 end
    if m == MAT.Slate or m == MAT.Basalt then return 0.6 end
    if m == MAT.Sandstone or m == MAT.Rock then return 0.14 end
    if m == MAT.Sand then
      local c = (HT and HT.cluster) and HT.cluster(x, z) or 0
      local erg = (HT and HT.ergMask) and HT.ergMask(x, z) or 0
      return (0.07 + 0.55 * c ^ 1.2) * (1 - 0.92 * erg)
    end
    if m == MAT.Ground then return 0.03 end
    return 0
  end

  -- 地面多高：坦克战场外面按远处地形画出来的那一层（HoggarFar 的 G.farGround：楔形拼的三角形，和地形函数差一点），石子不会悬空、埋掉
  local function gh(x, z)
    local f = G.farGround and G.farGround(x, z)
    return f or Map.height(x, z)
  end
  local function fill(i, k)
    local list = false
    local x0, z0 = i * CELL, k * CELL
    local cx, cz = x0 + CELL * (0.15 + 0.7 * rnd(i, k, 3)), z0 + CELL * (0.15 + 0.7 * rnd(i, k, 4))
    local h = gh(cx, cz)
    local m = Map.material(cx, cz, h, 0)
    local d = density(cx, cz, m)
    if d > 0.005 then
      for q = 0, 2 do
        if rnd(i, k, 10 + q) < d * (1 / (1 + q * 1.4)) then
          local x = x0 + CELL * rnd(i, k, 20 + q)
          local z = z0 + CELL * rnd(i, k, 30 + q)
          local y = (q == 0) and h or gh(x, z)
          local u = rnd(i, k, 40 + q)
          local s = 0.45 + 1.7 * u ^ 2.2
          if m ~= MAT.Sand and rnd(i, k, 45 + q) < 0.12 then s *= 1.8 end
          local kind = SHAPES[1 + floor(rnd(i, k, 50 + q) * 3) % 3]
          local p = take(kind)
          if not p then break end
          local sx, sy, sz = s * (0.8 + 0.5 * rnd(i, k, 60 + q)), s * (0.42 + 0.35 * rnd(i, k, 70 + q)), s * (0.8 + 0.5 * rnd(i, k, 80 + q))
          p.Size = V(sx, sy, sz)
          local light = rnd(i, k, 90 + q) < 0.14
          local pal = light and LIGHT or DARK
          p.Color = pal[1 + floor(rnd(i, k, 95 + q) * #pal) % #pal]
          p.Material = light and MAT.Sandstone or MAT.Slate
          local cf = CF(x, y - sy * 0.28, z) * CFrame.Angles((rnd(i, k, 100 + q) - 0.5) * 0.5, rnd(i, k, 110 + q) * 6.283, (rnd(i, k, 120 + q) - 0.5) * 0.5)
          moveL[#moveL + 1] = p
          moveCF[#moveCF + 1] = cf
          list = list or {}
          table.insert(list, p)
        end
      end
    end
    cells[key(i, k)] = list
    nCells += 1
    if list then nShown += #list end
  end
  local function release(kk)
    local list = cells[kk]
    if list then
      for _, p in ipairs(list) do park(p) end
      nShown -= #list
    end
    cells[kk] = nil
    nCells -= 1
  end
  local function clearAll()
    for kk in pairs(cells) do release(kk) end
    flush()
  end

  local lastScan, ci0, ck0 = 0, nil, nil
  local queue = {}
  local function scan(p)
    local ci, ck = floor(p.X / CELL), floor(p.Z / CELL)
    if ci == ci0 and ck == ck0 then return end
    ci0, ck0 = ci, ck
    local R = math.ceil(RAD / CELL)
    local R2 = (R + 0.5) ^ 2
    -- 远了的格子收回来
    for kk, _ in pairs(cells) do
      local i = kk // 131072 - 65536
      local k = kk % 131072 - 65536
      if (i - ci) ^ 2 + (k - ck) ^ 2 > (R + 2) ^ 2 then release(kk) end
    end
    -- 没摆的格子排队：近的先
    table.clear(queue)
    for di = -R, R do
      for dk = -R, R do
        local d2 = di * di + dk * dk
        if d2 <= R2 and cells[key(ci + di, ck + dk)] == nil then
          queue[#queue + 1] = { ci + di, ck + dk, d2 }
        end
      end
    end
    table.sort(queue, function(a, b) return a[3] > b[3] end)   -- 从尾巴上拿：近的在后面
  end

  local function start()
    clearAll()
    table.clear(queue)
    ci0, ck0 = nil, nil
    on = (Map.HT ~= nil) and not workspace:GetAttribute("FarMeshOff")
    if on and not folder then
      folder = Instance.new("Folder")
      folder.Name = "Pebbles"
      folder.Parent = workspace
    end
    if folder then folder.Parent = on and workspace or nil end
  end

  RunService.Heartbeat:Connect(function()
    if not on or not folder then return end
    local cam = workspace.CurrentCamera
    if not cam then return end
    local p = cam.CFrame.Position
    local zn = Map.Zones and Map.Zones.of(p.X, p.Z) or "battle"
    local t = now()
    if t - lastScan > 0.2 then
      lastScan = t
      local g = (zn == "battle") and Map.height(p.X, p.Z) or nil
      local want = g ~= nil and (p.Y - g) < 400
      if (folder.Parent ~= nil) ~= want then folder.Parent = want and workspace or nil end
      if not want then return end
      scan(p)
    end
    if folder.Parent == nil then return end
    -- 每帧最多 1.5 毫秒（画质低的时候少一点）
    local budget = 0.0015 * math.clamp(G.perfK or 1, 0.5, 1.2)
    if G.preload then budget = 0.006 end   -- 进图前先加载（盖着加载画面，TestLoad.lua）：这几秒只管快摆完
    local t0 = now()
    while #queue > 0 and now() - t0 < budget do
      local c = table.remove(queue)
      if cells[key(c[1], c[2])] == nil then fill(c[1], c[2]) end
    end
    flush()
  end)

  G.onMap(function() start() end)
  start()
  G.pebbleStats = function() return { cells = nCells, shown = nShown, pool = #pool, queue = #queue } end
end

return Pebbles

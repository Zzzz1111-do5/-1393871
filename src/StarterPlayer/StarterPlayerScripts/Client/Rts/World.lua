--!optimize 2
-- 建国（客户端）——地形和景物：开局按种子把「河谷」写成 Roblox 地形（客户端自己写，不走网络），
--   沙盘的底座（木框、铜铭牌、下面的桌面）、树、石头、矿（按剩多少长大缩小）、桥、城里的路灯和停着的车。
--   一个体素 4 格；地形一直填到 −32 格，边上露出土层的剖面——从远处看就是一块切下来的沙盘
local World = {}

function World.init(C)
  local D, RM = C.D, C.RM
  local V, CF, RGB = Vector3.new, CFrame.new, Color3.fromRGB
  local MAT = Enum.Material
  local floor, min, sqrt = math.floor, math.min, math.sqrt
  local HALF = D.HALF
  local Terrain = workspace.Terrain

  local root = Instance.new("Folder")
  root.Name = "RtsWorld"
  root.Parent = workspace
  C.worldFolder = root

  local function part(parent, size, cf, color, mat, shape, shadow)
    local p = Instance.new("Part")
    if shape then p.Shape = shape end
    p.Size, p.CFrame, p.Color = size, cf, color
    p.Material = mat or MAT.SmoothPlastic
    p.Anchored, p.CanCollide, p.CanQuery, p.CanTouch = true, false, false, false
    p.TopSurface, p.BottomSurface = Enum.SurfaceType.Smooth, Enum.SurfaceType.Smooth
    p.CastShadow = shadow ~= false
    p.Parent = parent
    return p
  end
  C.part = part

  -- 地形的颜色（压一点饱和、暖一点：微缩模型的颜料感）
  local COLORS = {
    LeafyGrass = RGB(90, 100, 62), Ground = RGB(108, 94, 74), Sand = RGB(178, 164, 132), Rock = RGB(112, 108, 100),
    Asphalt = RGB(62, 62, 64), Pavement = RGB(148, 144, 136), Mud = RGB(84, 72, 58), Slate = RGB(96, 94, 90), Cobblestone = RGB(132, 126, 116),
  }
  local function setColors()
    for name, col in pairs(COLORS) do
      pcall(function() Terrain:SetMaterialColor(MAT[name], col) end)
    end
    pcall(function()
      Terrain.WaterColor = RGB(52, 88, 80)
      Terrain.WaterTransparency = 0.42
      Terrain.WaterReflectance = 0.35
      Terrain.WaterWaveSize = 0.04
      Terrain.WaterWaveSpeed = 4
    end)
  end

  ---------------------------------------------------------------- 地形

  local NY = 20   -- −32 … 48
  local CH = 32   -- 一次写 32 × 32 列
  local function writeTerrain(map, progress)
    pcall(function() Terrain:Clear() end)
    setColors()
    local NV = RM.NV
    local Y0 = RM.BOTTOM
    local WATER = RM.WATER
    local AIR, WAT = MAT.Air, MAT.Water
    local matCache = {}
    local function mat(name)
      local m = matCache[name]
      if not m then m = MAT[name] matCache[name] = m end
      return m
    end
    local total = math.ceil(NV / CH) ^ 2
    local done = 0
    for cz = 0, NV - 1, CH do
      for cx = 0, NV - 1, CH do
        local sx, sz = min(CH, NV - cx), min(CH, NV - cz)
        local mats, occ = {}, {}
        for x = 1, sx do
          local mx, ox = {}, {}
          mats[x], occ[x] = mx, ox
          for y = 1, NY do mx[y], ox[y] = {}, {} end
        end
        for x = 1, sx do
          local gx = cx + x - 1
          local mx, ox = mats[x], occ[x]
          for z = 1, sz do
            local gz = cz + z - 1
            local h = map.hv(gx, gz)
            local top = mat(map.surfaceMat(gx, gz))
            for y = 1, NY do
              local y0 = Y0 + (y - 1) * 4
              local fill = (h - y0) / 4
              if fill > 1 then fill = 1 end
              local m, o
              if fill > 0 then
                local depth = h - (y0 + 2)
                local ln = map.layerMat(depth)
                m = ln and mat(ln) or top
                o = fill
                if fill < 0.5 and y0 + 4 <= WATER + 0.01 then m, o = WAT, 1 end
              elseif y0 < WATER then
                local wf = (WATER - y0) / 4
                m, o = WAT, (wf > 1) and 1 or wf
              else
                m, o = AIR, 0
              end
              mx[y][z] = m
              ox[y][z] = o
            end
          end
        end
        local region = Region3.new(V(-HALF + cx * 4, Y0, -HALF + cz * 4), V(-HALF + (cx + sx) * 4, Y0 + NY * 4, -HALF + (cz + sz) * 4))
        local ok, err = pcall(function() Terrain:WriteVoxels(region, 4, mats, occ) end)
        if not ok then C.showError("写地形：" .. tostring(err)) return end
        done += 1
        if progress then progress(done / total) end
        if done % 3 == 0 then task.wait() end
      end
    end
  end

  ---------------------------------------------------------------- 沙盘的底座

  local function buildFrame(parent)
    local Y0 = RM.BOTTOM
    local wood = RGB(58, 40, 28)
    local wood2 = RGB(78, 56, 38)
    local brass = RGB(176, 142, 82)
    local W = D.MAP
    -- 底座（地形下面一块厚木板，四边比地图宽一点）
    part(parent, V(W + 20, 10, W + 20), CF(0, Y0 - 5, 0), wood, MAT.Wood)
    -- 底座四边的木线条、铜边
    for _, s in ipairs({ -1, 1 }) do
      part(parent, V(W + 24, 3, 3), CF(0, Y0 - 1, s * (W / 2 + 10.5)), wood2, MAT.WoodPlanks)
      part(parent, V(3, 3, W + 24), CF(s * (W / 2 + 10.5), Y0 - 1, 0), wood2, MAT.WoodPlanks)
      part(parent, V(W + 22, 0.5, 0.5), CF(0, Y0 + 0.6, s * (W / 2 + 9.2)), brass, MAT.Metal)
      part(parent, V(0.5, 0.5, W + 22), CF(s * (W / 2 + 9.2), Y0 + 0.6, 0), brass, MAT.Metal)
    end
    -- 南边正中的铜铭牌
    local plate = part(parent, V(70, 7, 0.6), CF(0, Y0 - 5, W / 2 + 10.4), brass, MAT.Metal)
    local sg = Instance.new("SurfaceGui")
    sg.Face = Enum.NormalId.Back
    sg.PixelsPerStud = 20
    sg.LightInfluence = 1
    sg.Parent = plate
    local tl = Instance.new("TextLabel")
    tl.BackgroundTransparency = 1
    tl.Size = UDim2.fromScale(1, 1)
    tl.Font = Enum.Font.Garamond
    tl.TextScaled = true
    tl.TextColor3 = RGB(60, 42, 20)
    tl.Text = "河 谷"
    tl.Parent = sg
    -- 桌面（远远的下面，景深里是糊的）
    part(parent, V(8000, 4, 8000), CF(0, Y0 - 60, 0), RGB(42, 34, 28), MAT.Wood, nil, false)
  end

  ---------------------------------------------------------------- 树、石头

  local hash2 = RM.hash2
  local TREE_G = { RGB(78, 104, 56), RGB(92, 116, 60), RGB(70, 92, 52), RGB(104, 118, 66), RGB(86, 98, 58) }
  local function tree(parent, x, z, y, h, seed)
    -- 写实的树（BldArt.treeSpec：多团不规整的树冠、杨树、松树）；美术模块没起来才用下面老的两团
    if C.Art and C.Art.treeSpec then
      local s = 0.8 + 0.5 * hash2(seed, 7, 93)
      C.Art.plant(parent, CF(x, y, z), C.Art.treeSpec(seed, s))
      return
    end
    local k = hash2(seed, 3, 91)
    local col = TREE_G[floor(hash2(seed, 5, 92) * #TREE_G) + 1]
    local s = 0.8 + 0.5 * hash2(seed, 7, 93)
    if k < 0.45 then
      -- 针叶：树干 + 两团往上收的树冠
      part(parent, V(0.35 * s, 2.4 * s, 0.35 * s), CF(x, y + 1.2 * s, z), RGB(74, 58, 44), MAT.Wood, nil, false)
      part(parent, V(3.0 * s, 2.6 * s, 3.0 * s), CF(x, y + 2.6 * s, z), col:Lerp(RGB(40, 60, 40), 0.3), MAT.Grass, Enum.PartType.Ball)
      part(parent, V(2.0 * s, 2.4 * s, 2.0 * s), CF(x, y + 4.1 * s, z), col:Lerp(RGB(40, 60, 40), 0.2), MAT.Grass, Enum.PartType.Ball)
    else
      -- 阔叶：树干 + 一大团树冠
      part(parent, V(0.4 * s, 2.0 * s, 0.4 * s), CF(x, y + 1.0 * s, z), RGB(82, 64, 48), MAT.Wood, nil, false)
      part(parent, V(3.8 * s, 3.0 * s, 3.8 * s), CF(x, y + 2.8 * s, z) * CFrame.Angles(0, k * 6, 0), col, MAT.Grass, Enum.PartType.Ball)
    end
  end

  local function buildScenery(map, parent)
    local N = D.N
    local trees = Instance.new("Folder")
    trees.Name = "Trees"
    trees.Parent = parent
    local n = 0
    for k = 1, N * N do
      if map.tree[k] then
        local i, j = (k - 1) % N, floor((k - 1) / N)
        local cx, cz = D.cellCenter(i, j)
        local cnt = (hash2(i, j, 81) > 0.55) and 2 or 1
        for t = 1, cnt do
          local x = cx + (hash2(i * 3 + t, j, 82) - 0.5) * 6
          local z = cz + (hash2(i, j * 3 + t, 83) - 0.5) * 6
          tree(trees, x, z, map.height(x, z) - 0.2, 0, i * 977 + j * 31 + t)
          n += 1
        end
        if n % 400 == 0 then task.wait() end
      end
    end
    -- 平原上零星的石头、灌木
    local rocks = Instance.new("Folder")
    rocks.Name = "Rocks"
    rocks.Parent = parent
    for r = 1, 520 do
      local x = (hash2(r, 1, 84) - 0.5) * (D.MAP - 60)
      local z = (hash2(r, 2, 85) - 0.5) * (D.MAP - 60)
      local i, j = D.toCell(x, z)
      local k = map.idx(i, j)
      if map.kind[k] == 0 and not map.road[k] and map.oreMax[k] == 0 and map.flat[k] < 3 then
        local y = map.height(x, z)
        if hash2(r, 3, 86) < 0.5 then
          local s = 0.5 + hash2(r, 4, 87) * 1.2
          part(rocks, V(s * 1.4, s, s * 1.1), CF(x, y + s * 0.3, z) * CFrame.Angles(hash2(r, 5, 88), hash2(r, 6, 89) * 6, hash2(r, 7, 90) * 0.5),
            RGB(126, 120, 110):Lerp(RGB(96, 90, 82), hash2(r, 8, 94)), MAT.Rock)
        else
          local s = 0.7 + hash2(r, 4, 87) * 0.8
          if C.Art and C.Art.treeSpec then
            C.Art.plant(rocks, CF(x, y, z), C.Art.treeSpec(r * 7 + 3, s, "bush"))
          else
            part(rocks, V(s * 1.6, s, s * 1.6), CF(x, y + s * 0.35, z), TREE_G[(r % #TREE_G) + 1]:Lerp(RGB(120, 110, 70), 0.3), MAT.Grass, Enum.PartType.Ball)
          end
        end
      end
    end
  end

  ---------------------------------------------------------------- 矿

  local oreParts = {}   -- 格 → { 零件… }
  local ORE = { RGB(206, 164, 72), RGB(184, 138, 58), RGB(222, 186, 96) }
  local function oreCell(map, parent, k, level)
    local old = oreParts[k]
    if old then
      for _, p in ipairs(old) do p:Destroy() end
      oreParts[k] = nil
    end
    if level <= 0 then return end
    local N = D.N
    local i, j = (k - 1) % N, floor((k - 1) / N)
    local cx, cz = D.cellCenter(i, j)
    local list = {}
    local nn = 1 + level
    for t = 1, nn do
      local x = cx + (hash2(i * 7 + t, j, 71) - 0.5) * 6.2
      local z = cz + (hash2(i, j * 7 + t, 72) - 0.5) * 6.2
      local y = map.height(x, z)
      local s = (0.45 + hash2(i + t, j + t, 73) * 0.55) * (0.6 + level * 0.18)
      local p = part(parent, V(s, s * 1.5, s), CF(x, y + s * 0.5, z) * CFrame.Angles(hash2(t, i, 74) * 0.8 - 0.4, hash2(t, j, 75) * 6, hash2(j, t, 76) * 0.8 - 0.4),
        ORE[(t % #ORE) + 1], MAT.Foil)
      list[#list + 1] = p
    end
    oreParts[k] = list
  end
  local oreFolder

  ---------------------------------------------------------------- 桥、路灯、停着的车

  C.lamps = {}   -- 夜里亮的灯（Look.lua 按天色开关）
  local function lamp(parent, x, z, y)
    part(parent, V(0.18, 3.2, 0.18), CF(x, y + 1.6, z), RGB(60, 62, 64), MAT.Metal, nil, false)
    local head = part(parent, V(0.5, 0.18, 0.3), CF(x, y + 3.25, z), RGB(220, 214, 196), MAT.SmoothPlastic, nil, false)
    local l = Instance.new("PointLight")
    l.Range, l.Brightness, l.Color, l.Shadows = 10, 0, RGB(255, 206, 140), false
    l.Parent = head
    C.lamps[#C.lamps + 1] = { part = head, light = l }
  end
  local function buildBridges(map, parent)
    for _, b in ipairs(map.bridges) do
      local L = b.x1 - b.x0
      local w = b.z1 - b.z0
      local cx = (b.x0 + b.x1) / 2
      local y = b.y
      part(parent, V(L, 1.0, w), CF(cx, y - 0.5, b.zc), RGB(150, 146, 138), MAT.Concrete)
      part(parent, V(L, 0.08, w - 3), CF(cx, y + 0.04, b.zc), RGB(64, 64, 66), MAT.Asphalt)
      part(parent, V(L, 0.06, 0.18), CF(cx, y + 0.1, b.zc), RGB(220, 210, 160), MAT.SmoothPlastic, nil, false)
      for _, s in ipairs({ -1, 1 }) do
        part(parent, V(L, 0.9, 0.4), CF(cx, y + 0.45, b.zc + s * (w / 2 - 0.2)), RGB(170, 166, 156), MAT.Concrete)
        part(parent, V(L, 0.12, 0.12), CF(cx, y + 1.25, b.zc + s * (w / 2 - 0.2)), RGB(80, 84, 86), MAT.Metal, nil, false)
        for t = 0, 2 do lamp(parent, b.x0 + L * (0.2 + 0.3 * t), b.zc + s * (w / 2 - 0.5), y) end
      end
      -- 桥墩
      local nP = math.max(2, floor(L / 18))
      for t = 1, nP - 1 do
        local px = b.x0 + L * t / nP
        local by = RM.BED - 2
        part(parent, V(3.2, y - 1 - by, w * 0.55), CF(px, (y - 1 + by) / 2, b.zc), RGB(140, 136, 128), MAT.Concrete)
      end
    end
  end
  local CAR = { RGB(170, 40, 36), RGB(220, 220, 214), RGB(40, 42, 46), RGB(110, 120, 124), RGB(200, 170, 70), RGB(60, 80, 70) }
  local function buildTownProps(map, parent)
    -- 城里沿街的路灯、停着的车（只在路边、不压楼）
    local seed = 0
    for _, r in ipairs(RM.ROADS) do
      for k = 1, #r - 1 do
        local a, b = r[k], r[k + 1]
        local dx, dz = b[1] - a[1], b[2] - a[2]
        local L = sqrt(dx * dx + dz * dz)
        local ux, uz = dx / L, dz / L
        local inTown = RM.sdRect((a[1] + b[1]) / 2, (a[2] + b[2]) / 2, RM.TOWN_HX, RM.TOWN_HZ, 30) < 0
        local step = inTown and 18 or 46
        local t = step / 2
        while t < L do
          local x, z = a[1] + ux * t, a[2] + uz * t
          local side = ((floor(t / step)) % 2 == 0) and 1 or -1
          local lx, lz = x - uz * 6.5 * side, z + ux * 6.5 * side
          local i, j = D.toCell(lx, lz)
          local kk = map.idx(i, j)
          if D.inMap(i, j) and map.kind[kk] == 0 and not map.deckAt(lx, lz) then
            lamp(parent, lx, lz, map.height(lx, lz))
            -- 城里：路边停一辆车
            seed += 1
            if inTown and hash2(seed, 3, 61) < 0.55 then
              local cx, cz = x + uz * 4.2 * side, z - ux * 4.2 * side
              local y = map.height(cx, cz)
              local yaw = math.atan2(-ux, -uz)
              local col = CAR[(seed % #CAR) + 1]
              local base = CF(cx, y, cz) * CFrame.Angles(0, yaw, 0)
              part(parent, V(1.25, 0.42, 2.9), base * CF(0, 0.38, 0), col, MAT.SmoothPlastic)
              part(parent, V(1.1, 0.38, 1.5), base * CF(0, 0.78, 0.15), col:Lerp(RGB(0, 0, 0), 0.1), MAT.SmoothPlastic)
              part(parent, V(1.12, 0.3, 1.3), base * CF(0, 0.8, 0.15), RGB(40, 52, 58), MAT.Glass, nil, false)
            end
          end
          t += step
        end
      end
    end
  end

  ---------------------------------------------------------------- 开局：建世界

  C.worldReady = false
  function C.buildWorld(map, progress)
    root:ClearAllChildren()
    table.clear(oreParts)
    table.clear(C.lamps)
    C.worldReady = false
    writeTerrain(map, function(f) if progress then progress(f * 0.8) end end)
    local deco = Instance.new("Folder")
    deco.Name = "Deco"
    deco.Parent = root
    buildFrame(deco)
    buildBridges(map, deco)
    buildTownProps(map, deco)
    if progress then progress(0.85) end
    buildScenery(map, deco)
    oreFolder = Instance.new("Folder")
    oreFolder.Name = "Ore"
    oreFolder.Parent = root
    for k = 1, D.N * D.N do
      if map.oreMax[k] > 0 then oreCell(map, oreFolder, k, 4) end
    end
    if progress then progress(1) end
    C.worldReady = true
    C.emit("worldReady", map)
  end
  -- 服务器发来的矿的变化：{ 格, 档（0～4）, 格, 档, … }
  function C.onOre(list)
    if not C.map or not oreFolder then return end
    for i = 1, #list - 1, 2 do
      local k, lv = list[i], list[i + 1]
      if type(k) == "number" and type(lv) == "number" then oreCell(C.map, oreFolder, k, lv) end
    end
  end
  -- 只在「沙盘」场景里铺（首都场景里的看客不铺：点了观战再铺）；回首都：沙盘的地形、景物全收掉
  local builtSeed = nil
  local function ensure()
    if C.scene ~= "match" or not C.map or builtSeed == C.seed then return end
    builtSeed = C.seed
    task.spawn(function()
      C.buildWorld(C.map, function(f) C.loadFrac = f C.emit("loading", f) end)
    end)
  end
  C.on("matchStart", function()
    builtSeed = nil
    ensure()
  end)
  C.on("scene", function(s)
    if s == "match" then
      ensure()
    else
      builtSeed = nil
      C.worldReady = false
      root:ClearAllChildren()
      table.clear(oreParts)
      table.clear(C.lamps)
      pcall(function() Terrain:Clear() end)
    end
  end)
end

return World

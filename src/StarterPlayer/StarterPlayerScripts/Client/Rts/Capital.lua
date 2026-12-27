--!optimize 2
-- 建国（客户端）——首都（第②步：「长线（存档）首都一直保存；住宅提供人口，工厂、电厂撑经济，离线有少量产出；科技树解锁新装备」）。
--   规则和数在 ReplicatedStorage/CapDefs.lua，服务器 Main/Rts/Capital.lua 说了算；这里管看的和点的：
--   场景：首都那块地（36 × 36 格）+ 四周的丘陵、河、林子（客户端自己写地形）；两条大道、内环路、中心广场（国旗、喷泉、路灯）、
--     还没开放的外圈是农田；楼用 BldArt.lua 拼（跟阵营的建筑语言），按你那边的真实时间昼夜（Look.lua），夜里窗户、路灯亮；
--     新盖的在脚手架里升起来
--   操作：跟沙盘一样的镜头（WASD、滚轮、Q E、中键拖），左键点楼选中（左下面板：升级 U、拆除 Del），建设页点卡片 → 地上点一下盖（绿格能盖、
--     红格不能，右键 / Esc 取消），H 回国家大厦
--   界面（指挥台）：顶栏（国名 · 时间 · 国库和每分钟收入 · 科技点 · 人口和就业 · 电力）、右栏（建设 / 科技 / 国家三页 + 最下面「出征」主按钮）、
--     左下选中面板、离线补的那一下、提示
--   场景切换：自己出征 → 沙盘；打完「回首都」→ 首都；别人在打的时候自己留在首都，顶上一条「观战」
local Capital = {}

function Capital.init(C)
  local RS = game:GetService("ReplicatedStorage")
  local Players = game:GetService("Players")
  local UIS = game:GetService("UserInputService")
  local D, RM, Th = C.D, C.RM, C.Theme
  local T, F, S, A = Th.C, Th.F, Th.S, Th.A
  local L = C.G.L or function(zh) return zh end
  local CD = require(RS:WaitForChild("CapDefs"))
  C.CD = CD
  local Art = C.Art
  local K = C.ui
  local V, CF, RGB, U2 = Vector3.new, CFrame.new, Color3.fromRGB, UDim2.new
  local MAT = Enum.Material
  local floor, max, min, abs, sin, cos, pi = math.floor, math.max, math.min, math.abs, math.sin, math.cos, math.pi
  local hash2 = RM.hash2
  local cam = workspace.CurrentCamera
  local pg = Players.LocalPlayer:WaitForChild("PlayerGui")
  local Terrain = workspace.Terrain
  local CELL, N, OX, OZ, GY, HALF = CD.CELL, CD.N, CD.OX, CD.OZ, CD.GY, CD.HALF
  local fmtN = C.fmtN or function(n) return tostring(floor(n + 0.5)) end

  C.capCam = { x = OX, z = OZ, half = HALF + 30, gy = GY, minD = 30, maxD = 380 }

  local function part(parent, size, cf, color, mat, shape, shadow)
    local p = Instance.new("Part")
    if shape then p.Shape = shape end
    p.Size, p.CFrame, p.Color = size, cf, color
    p.Material = mat or MAT.SmoothPlastic
    p.Anchored, p.CanCollide, p.CanQuery, p.CanTouch = true, false, false, false
    pcall(function() p.TopSurface, p.BottomSurface = Enum.SurfaceType.Smooth, Enum.SurfaceType.Smooth end)
    p.CastShadow = shadow ~= false
    p.Parent = parent
    return p
  end
  local UPRIGHT = CFrame.Angles(0, 0, pi / 2)

  ---------------------------------------------------------------- 地形

  -- 简单的值噪声（按格子散列插值）
  local function vnoise(x, z, s)
    local ix, iz = floor(x), floor(z)
    local fx, fz = x - ix, z - iz
    local a, b = hash2(ix, iz, s), hash2(ix + 1, iz, s)
    local c, d = hash2(ix, iz + 1, s), hash2(ix + 1, iz + 1, s)
    fx = fx * fx * (3 - 2 * fx)
    fz = fz * fz * (3 - 2 * fz)
    return (a + (b - a) * fx) * (1 - fz) + (c + (d - c) * fx) * fz
  end
  local WATER = 21
  -- 河：在首都南边，弯一点
  local function riverZ(x) return OZ + HALF + 66 + 16 * sin((x - OX) / 95) end
  local function capH(x, z)
    local d = max(abs(x - OX), abs(z - OZ)) - (HALF + 10)
    local h = GY
    if d > 0 then
      local t = min(1, d / 130)
      h = GY + t * t * (8 + 30 * vnoise(x / 80, z / 80, 71)) + 5 * t * vnoise(x / 24, z / 24, 72)
    end
    local rd = abs(z - riverZ(x))
    if rd < 30 and d > -4 then
      local k = 1 - rd / 30
      k = k * k * (3 - 2 * k)
      h = h + (13 - h) * k
    end
    return h
  end
  C.capH = capH
  local function surfMat(x, z, h)
    local d = max(abs(x - OX), abs(z - OZ)) - (HALF + 4)
    if d <= 0 then return MAT.Grass end
    if h < WATER + 0.8 then return MAT.Sand end
    if h > GY + 24 and vnoise(x / 18, z / 18, 73) > 0.45 then return MAT.Rock end
    if vnoise(x / 30, z / 30, 74) > 0.72 then return MAT.Ground end
    return MAT.LeafyGrass
  end
  local function setColors()
    for m, col in pairs({ Grass = RGB(86, 98, 62), LeafyGrass = RGB(82, 94, 58), Ground = RGB(104, 90, 72), Sand = RGB(172, 160, 130), Rock = RGB(112, 108, 102), Mud = RGB(80, 70, 58) }) do
      pcall(function() Terrain:SetMaterialColor(MAT[m], col) end)
    end
    pcall(function()
      Terrain.WaterColor = RGB(52, 88, 80)
      Terrain.WaterTransparency = 0.42
      Terrain.WaterReflectance = 0.35
      Terrain.WaterWaveSize = 0.04
      Terrain.WaterWaveSpeed = 4
    end)
  end
  local EXT = 320           -- 地形写到首都四周各 320 格
  local NY, Y0 = 24, 0      -- 0 … 96 格
  local function writeTerrain()
    pcall(function() Terrain:Clear() end)
    setColors()
    local NV = EXT * 2 / 4
    local CH = 32
    local x0, z0 = OX - EXT, OZ - EXT
    local done = 0
    for cz = 0, NV - 1, CH do
      for cx = 0, NV - 1, CH do
        if C.scene ~= "capital" then return end
        local sx, sz = min(CH, NV - cx), min(CH, NV - cz)
        local mats, occ = {}, {}
        for x = 1, sx do
          local mx, ox = {}, {}
          mats[x], occ[x] = mx, ox
          for y = 1, NY do mx[y], ox[y] = {}, {} end
        end
        for x = 1, sx do
          local wx = x0 + (cx + x - 1) * 4 + 2
          local mx, ox = mats[x], occ[x]
          for z = 1, sz do
            local wz = z0 + (cz + z - 1) * 4 + 2
            local h = capH(wx, wz)
            local top = surfMat(wx, wz, h)
            for y = 1, NY do
              local yb = Y0 + (y - 1) * 4
              local fill = (h - yb) / 4
              if fill > 1 then fill = 1 end
              local m, o
              if fill > 0 then
                m = (h - yb > 6) and MAT.Ground or top
                if h - yb > 14 then m = MAT.Rock end
                o = fill
                if fill < 0.5 and yb + 4 <= WATER + 0.01 then m, o = MAT.Water, 1 end
              elseif yb < WATER then
                local wf = (WATER - yb) / 4
                m, o = MAT.Water, (wf > 1) and 1 or wf
              else
                m, o = MAT.Air, 0
              end
              mx[y][z] = m
              ox[y][z] = o
            end
          end
        end
        local region = Region3.new(V(x0 + cx * 4, Y0, z0 + cz * 4), V(x0 + (cx + sx) * 4, Y0 + NY * 4, z0 + (cz + sz) * 4))
        local ok, err = pcall(function() Terrain:WriteVoxels(region, 4, mats, occ) end)
        if not ok then C.showError("首都地形：" .. tostring(err)) return end
        done += 1
        C.emit("capLoading", done / (math.ceil(NV / CH) ^ 2))   -- 标题页的进度条（Title.lua）
        if done % 4 == 0 then task.wait() end
      end
    end
  end

  ---------------------------------------------------------------- 路、广场、灯、树、农田

  local root, decoF, lotF, bldF, ghostF
  local lamps = {}
  local function lampAt(parent, x, z, side)
    local y = GY + 0.3
    part(parent, V(0.22, 5.2, 0.22), CF(x, y + 2.6, z), RGB(58, 60, 62), MAT.Metal)
    part(parent, V(1.3, 0.16, 0.2), CF(x + side * 0.55, y + 5.1, z), RGB(58, 60, 62), MAT.Metal)
    local head = part(parent, V(0.7, 0.22, 0.4), CF(x + side * 1.1, y + 5.0, z), RGB(220, 214, 196), MAT.SmoothPlastic, nil, false)
    local l = Instance.new("PointLight")
    l.Range, l.Brightness, l.Color, l.Shadows = 18, 0, RGB(255, 206, 150), false
    l.Parent = head
    lamps[#lamps + 1] = { light = l, part = head }
  end
  -- 树：BldArt.treeSpec（多团不规整的树冠、杨树、松树、灌木；压暗的灰绿、叶子材质）
  local function treeAt(parent, x, z, s, seed, kind)
    local y = capH(x, z)
    Art.plant(parent, CF(x, y, z), Art.treeSpec(seed or floor(x * 7 + z * 13), (s or 1) * 1.15, kind))
  end
  local function buildDeco()
    if decoF then decoF:Destroy() end
    decoF = Instance.new("Folder")
    decoF.Name = "Deco"
    decoF.Parent = root
    table.clear(lamps)
    local x0, z0 = OX - HALF, OZ - HALF
    local asph, walk, line = RGB(66, 66, 68), RGB(164, 160, 150), RGB(226, 222, 210)
    local P0, P1 = CD.PLAZA[1], CD.PLAZA[2] + 1
    -- 大道（两格宽）：南北一条、东西一条，到广场为止；往外伸出去 60 格
    local aveX0, aveX1 = x0 + CD.AVE[1] * CELL, x0 + (CD.AVE[2] + 1) * CELL
    local function aveNS(za, zb)
      local L = zb - za
      part(decoF, V(aveX1 - aveX0, 0.5, L), CF((aveX0 + aveX1) / 2, GY + 0.05, (za + zb) / 2), asph, MAT.Asphalt)
      for _, s in ipairs({ -1, 1 }) do
        part(decoF, V(1.6, 0.6, L), CF((aveX0 + aveX1) / 2 + s * ((aveX1 - aveX0) / 2 + 0.8), GY + 0.1, (za + zb) / 2), walk, MAT.Pavement)
      end
      for z = za + 4, zb - 4, 10 do part(decoF, V(0.3, 0.52, 4), CF((aveX0 + aveX1) / 2, GY + 0.06, z), line, MAT.SmoothPlastic, nil, false) end
    end
    local function aveEW(xa, xb)
      local L = xb - xa
      local zc0, zc1 = z0 + CD.AVE[1] * CELL, z0 + (CD.AVE[2] + 1) * CELL
      part(decoF, V(L, 0.5, zc1 - zc0), CF((xa + xb) / 2, GY + 0.05, (zc0 + zc1) / 2), asph, MAT.Asphalt)
      for _, s in ipairs({ -1, 1 }) do
        part(decoF, V(L, 0.6, 1.6), CF((xa + xb) / 2, GY + 0.1, (zc0 + zc1) / 2 + s * ((zc1 - zc0) / 2 + 0.8)), walk, MAT.Pavement)
      end
      for x = xa + 4, xb - 4, 10 do part(decoF, V(4, 0.52, 0.3), CF(x, GY + 0.06, (zc0 + zc1) / 2), line, MAT.SmoothPlastic, nil, false) end
    end
    aveNS(z0 - 60, z0 + P0 * CELL)
    aveNS(z0 + P1 * CELL, z0 + N * CELL + 60)
    aveEW(x0 - 60, x0 + P0 * CELL)
    aveEW(x0 + P1 * CELL, x0 + N * CELL + 60)
    -- 内环路（一格宽，略低一点：跟大道交叉的地方不打架）
    local r0, r1 = CD.RING[1], CD.RING[2]
    for _, ri in ipairs({ r0, r1 }) do
      local xc = x0 + (ri + 0.5) * CELL
      local zc = z0 + (ri + 0.5) * CELL
      local za, zb = z0 + r0 * CELL, z0 + (r1 + 1) * CELL
      part(decoF, V(CELL, 0.46, zb - za), CF(xc, GY + 0.03, (za + zb) / 2), asph, MAT.Asphalt)
      part(decoF, V(zb - za, 0.46, CELL), CF((za + zb) / 2 - z0 + x0, GY + 0.03, zc), asph, MAT.Asphalt)
    end
    -- 中心广场：石板、一圈深色边、四角国旗、喷泉、花坛、长椅、灯
    local cam0 = C.cap
    local ncol = RGB(168, 58, 48)
    if cam0 and D.NATION_COLORS[cam0.color or 1] then
      local c = D.NATION_COLORS[cam0.color or 1]
      ncol = RGB(c[1], c[2], c[3])
    end
    local px0, px1 = x0 + P0 * CELL, x0 + P1 * CELL
    local pz0, pz1 = z0 + P0 * CELL, z0 + P1 * CELL
    local pc = V((px0 + px1) / 2, GY, (pz0 + pz1) / 2)
    part(decoF, V(px1 - px0, 0.5, pz1 - pz0), CF(pc.X, GY + 0.06, pc.Z), RGB(196, 190, 176), MAT.Pavement)
    for _, s in ipairs({ -1, 1 }) do
      part(decoF, V(px1 - px0, 0.56, 1.2), CF(pc.X, GY + 0.08, pc.Z + s * ((pz1 - pz0) / 2 - 0.6)), RGB(150, 144, 132), MAT.Granite)
      part(decoF, V(1.2, 0.56, pz1 - pz0), CF(pc.X + s * ((px1 - px0) / 2 - 0.6), GY + 0.08, pc.Z), RGB(150, 144, 132), MAT.Granite)
    end
    -- 石板缝（一米多一块的方砖）
    for k = 1, floor((px1 - px0) / 4) - 1 do
      part(decoF, V(0.08, 0.52, pz1 - pz0 - 2.4), CF(px0 + k * 4, GY + 0.065, pc.Z), RGB(160, 154, 142), MAT.Pavement, nil, false)
      part(decoF, V(px1 - px0 - 2.4, 0.52, 0.08), CF(pc.X, GY + 0.065, pz0 + k * 4), RGB(160, 154, 142), MAT.Pavement, nil, false)
    end
    -- 斑马线：大道进广场的四个口
    for _, d in ipairs({ { 0, -1 }, { 0, 1 }, { -1, 0 }, { 1, 0 } }) do
      for k = -3, 3 do
        if d[1] == 0 then
          part(decoF, V(1.2, 0.54, 3.2), CF(pc.X + k * 2.2, GY + 0.07, (d[2] < 0) and (pz0 - 2.4) or (pz1 + 2.4)), RGB(214, 212, 204), MAT.SmoothPlastic, nil, false)
        else
          part(decoF, V(3.2, 0.54, 1.2), CF((d[1] < 0) and (px0 - 2.4) or (px1 + 2.4), GY + 0.07, pc.Z + k * 2.2), RGB(214, 212, 204), MAT.SmoothPlastic, nil, false)
        end
      end
    end
    for _, q in ipairs({ { -1, -1 }, { 1, -1 }, { -1, 1 }, { 1, 1 } }) do
      local fx, fz = pc.X + q[1] * ((px1 - px0) / 2 - 4), pc.Z + q[2] * ((pz1 - pz0) / 2 - 4)
      part(decoF, V(0.22, 12, 0.22), CF(fx, GY + 6.3, fz), RGB(206, 206, 202), MAT.Metal)
      local fl = part(decoF, V(3.2, 1.9, 0.08), CF(fx + 1.65, GY + 11.2, fz), ncol, MAT.Fabric, nil, false)
      fl.Name = "Flag"
      -- 花坛 + 树
      part(decoF, V(5, 0.9, 5), CF(fx - q[1] * 7, GY + 0.45, fz), RGB(170, 164, 152), MAT.Limestone)
      treeAt(decoF, fx - q[1] * 7, fz, 0.8, q[1] * 3 + q[2], "broad")
      lampAt(decoF, fx - q[1] * 7, fz - q[2] * 6, q[1])
    end
    -- 广场南边两座小喷泉
    for _, s in ipairs({ -1, 1 }) do
      local fx, fz = pc.X + s * 10, pz1 - 6
      part(decoF, V(0.8, 6, 6), CF(fx, GY + 0.6, fz) * UPRIGHT, RGB(200, 194, 182), MAT.Limestone, Enum.PartType.Cylinder)
      local w = part(decoF, V(0.14, 5.2, 5.2), CF(fx, GY + 0.98, fz) * UPRIGHT, RGB(86, 132, 136), MAT.Glass, Enum.PartType.Cylinder, false)
      w.Transparency = 0.25
      part(decoF, V(2.2, 0.6, 0.6), CF(fx, GY + 1.9, fz) * UPRIGHT, RGB(206, 200, 188), MAT.Limestone, Enum.PartType.Cylinder)
    end
    -- 大道两边的路灯、行道树
    local ax = (aveX0 + aveX1) / 2
    local azc = z0 + (CD.AVE[1] + 1) * CELL
    for z = z0 - 50, z0 + N * CELL + 50, 24 do
      if z < pz0 - 4 or z > pz1 + 4 then
        lampAt(decoF, ax - 10.4, z, 1)
        lampAt(decoF, ax + 10.4, z + 12, -1)
        treeAt(decoF, ax - 10.6, z + 12, 0.7, floor(z), "broad")
        treeAt(decoF, ax + 10.6, z, 0.7, floor(z) + 1, "broad")
      end
    end
    for x = x0 - 50, x0 + N * CELL + 50, 24 do
      if x < px0 - 4 or x > px1 + 4 then
        lampAt(decoF, x, azc - 10.4, 1)
        lampAt(decoF, x + 12, azc + 10.4, -1)
      end
    end
    -- 四周的林子（地块外面、河以北、山坡上）
    local seed = 0
    for gx = OX - EXT + 10, OX + EXT - 10, 15 do
      for gz = OZ - EXT + 10, OZ + EXT - 10, 15 do
        seed += 1
        local d = max(abs(gx - OX), abs(gz - OZ)) - (HALF + 18)
        if d > 0 then
          local x, z = gx + (hash2(seed, 1, 93) - 0.5) * 10, gz + (hash2(seed, 2, 94) - 0.5) * 10
          local h = capH(x, z)
          local dens = 0.12 + 0.36 * vnoise(x / 60, z / 60, 75)
          if h > WATER + 1.5 and hash2(seed, 3, 95) < dens and abs(x - ax) > 16 and abs(z - azc) > 16 then
            treeAt(decoF, x, z, 0.9 + hash2(seed, 4, 96) * 0.6, seed)
          end
        end
      end
    end
    -- 灯照现在的天色
    for _, l in ipairs(lamps) do
      l.light.Brightness = 1.6 * (C.night or 0)
      if (C.night or 0) > 0.3 then l.part.Material = MAT.Neon l.part.Color = RGB(255, 214, 150) end
    end
  end
  -- 空地：内圈零星几棵树；外圈没开放的是农田（一条条庄稼）
  local function buildLots()
    if lotF then lotF:Destroy() end
    lotF = Instance.new("Folder")
    lotF.Name = "Lots"
    lotF.Parent = root
    local cap = C.cap
    if not cap then return end
    local occ = CD.occupancy(cap)
    local zone2 = cap.tech and cap.tech.suburb
    local function farm(i, j)
      return not zone2 and CD.zoneOf(i, j) == 2 and not occ[j * N + i + 1] and not CD.roadAt(i, j)
    end
    for j = 0, N - 1 do
      -- 农田：一行里连着的几格并成一条（一块地 + 两垄庄稼），零件少
      local i = 0
      while i < N do
        if farm(i, j) then
          local i1 = i
          while i1 + 1 < N and farm(i1 + 1, j) do i1 += 1 end
          local xa = OX - HALF + i * CELL
          local xb = OX - HALF + (i1 + 1) * CELL
          local zc = OZ - HALF + (j + 0.5) * CELL
          -- 田：土、庄稼两垄（颜色压暗：麦黄、灰绿、刚翻的土），每隔几行田埂上一排灌木
          local hv = hash2(floor(i / 4), floor(j / 3), 101)
          local crop = (hv > 0.66) and RGB(138, 128, 88) or ((hv > 0.33) and RGB(96, 102, 64) or RGB(90, 78, 62))
          part(lotF, V(xb - xa - 0.4, 0.3, CELL - 0.4), CF((xa + xb) / 2, GY + 0.05, zc), RGB(92, 80, 64), MAT.Ground, nil, false)
          for r = -1, 1, 2 do part(lotF, V(xb - xa - 1.2, 0.45, 1.5), CF((xa + xb) / 2, GY + 0.18, zc + r * 1.8), crop, MAT.Grass, nil, false) end
          if j % 3 == 0 then
            for x = xa + 2, xb - 2, 5 do
              if hash2(floor(x), j, 102) < 0.7 then treeAt(lotF, x, zc - CELL / 2 + 0.4, 0.55, floor(x) * 31 + j, "bush") end
            end
          end
          i = i1 + 1
        else
          -- 空地：零星的树，有的地方两三棵一丛，有的是灌木
          local hv = hash2(i, j, 97)
          if not occ[j * N + i + 1] and not CD.roadAt(i, j) and CD.zoneOf(i, j) == 1 and hv < 0.16 then
            local x, z = CD.cellCenter(i, j)
            local nT = (hv < 0.05) and 3 or 1
            for t = 1, nT do
              local kind = (hash2(i, j, 103 + t) < 0.25) and "bush" or nil
              treeAt(lotF, x + (hash2(i + t, j, 98) - 0.5) * 5, z + (hash2(j, i + t, 99) - 0.5) * 5, 0.7 + hash2(i, j + t, 100) * 0.4, i * 37 + j + t * 101, kind)
            end
          end
          i += 1
        end
      end
    end
  end

  ---------------------------------------------------------------- 楼

  local views = {}    -- [id] = { b = 记录, B = 模型, key, lv, rise = 剩几秒, riseT }
  local initialSync = true
  local WIN_ON = { RGB(255, 214, 150), RGB(255, 226, 176), RGB(255, 200, 130) }
  local function natCol(cap)
    local c = D.NATION_COLORS[(cap and cap.color) or 1] or D.NATION_COLORS[1]
    return RGB(c[1], c[2], c[3])
  end
  local function newArt(key, origin, camp, ncol, seed)
    local def = CD.B[key]
    local B = Art.newB(origin, Art.PAL[camp] or Art.PAL.west, ncol, seed, camp)
    local art = def.art
    local kind = string.match(art, "^civ:(%a+)$")
    local ok, err = pcall(function()
      if kind then Art.build(B, "civ", def.w, def.d, { kind = kind, fl = 2 })
      else Art.build(B, art, def.w, def.d) end
    end)
    if not ok then C.showError("首都的楼 " .. key .. "：" .. tostring(err)) end
    return B
  end
  local function applyNight(v)
    local B = v.B
    local n = C.night or 0
    local lit = B.lit or 0.75
    for i, p in ipairs(B.wins) do
      if p.Size.Y >= 0.4 then
        if n > 0.25 and hash2(v.b.id, i, 55) < lit then
          p.Material = MAT.Neon
          p.Color = WIN_ON[(i % #WIN_ON) + 1]:Lerp(RGB(60, 40, 20), 0.35)
        else
          p.Material = MAT.Glass
          p.Color = B.pal.glass
        end
      end
    end
    for _, l in ipairs(B.lights) do l.light.Brightness = l.bright * n end
  end
  local function poseRise(v, frac)
    local B = v.B
    local o = v.origin * CF(0, -(B.top or 6) * frac, 0)
    local pl, cl = {}, {}
    for _, e in ipairs(B.parts) do
      if e.p.Parent then
        pl[#pl + 1] = e.p
        cl[#cl + 1] = (e.grp == "scaf") and (v.origin * e.off) or (o * e.off)
      end
    end
    if #pl > 0 then workspace:BulkMoveTo(pl, cl, Enum.BulkMoveMode.FireCFrameChanged) end
  end
  local function dropScaffold(v)
    local keep = {}
    for _, e in ipairs(v.B.parts) do
      if e.grp == "scaf" then e.p:Destroy() else keep[#keep + 1] = e end
    end
    v.B.parts = keep
  end
  local function makeView(b, rising)
    local cap = C.cap
    local def = CD.B[b.k]
    if not def then return nil end
    local x, z = CD.bldCenter(b.i, b.j, def.w, def.d)
    local origin = CF(x, GY, z)
    local B = newArt(b.k, origin, cap.camp or "west", natCol(cap), b.i * 131 + b.j * 17)
    if rising then
      pcall(function() Art.scaffold(B, def.w * CELL - 1, def.d * CELL - 1, max(3, (B.top or 6) + 0.6)) end)
    end
    -- 选中、悬停用的格子框
    B.model.Name = "cap_" .. b.k .. "_" .. b.id
    B.model.Parent = bldF
    local v = { b = b, B = B, key = b.k, lv = b.lv, origin = origin, x = x, z = z, def = def }
    if rising then
      v.rise, v.riseT = 1.4, 1.4
      poseRise(v, 1)
    end
    applyNight(v)
    return v
  end
  local function syncBlds()
    if not bldF or not C.cap then return end
    local seen = {}
    local campNow = C.cap.camp
    for _, b in ipairs(C.cap.blds or {}) do
      seen[b.id] = true
      local v = views[b.id]
      if v and (v.key ~= b.k or v.camp ~= campNow or v.colorIdx ~= C.cap.color) then
        v.B.model:Destroy()
        views[b.id] = nil
        v = nil
      end
      if not v then
        v = makeView(b, not initialSync)
        if v then
          v.camp, v.colorIdx = campNow, C.cap.color
          views[b.id] = v
        end
      else
        if v.lv ~= b.lv then v.lvUpT = os.clock() end
        v.b, v.lv = b, b.lv
      end
    end
    for id, v in pairs(views) do
      if not seen[id] then
        v.B.model:Destroy()
        views[id] = nil
        if C.capSel == id then C.capSel = nil end
      end
    end
    initialSync = false
    buildLots()
  end

  ---------------------------------------------------------------- 进 / 出首都

  local entering = false
  local function enter()
    if root or entering then return end
    entering = true
    root = Instance.new("Folder")
    root.Name = "RtsCapital"
    root.Parent = workspace
    bldF = Instance.new("Folder")
    bldF.Name = "Blds"
    bldF.Parent = root
    ghostF = Instance.new("Folder")
    ghostF.Name = "Ghost"
    ghostF.Parent = root
    initialSync = true
    C.camJump(OX + 12, OZ + 20)
    if C.cam then
      C.cam.yaw, C.cam.tyaw = math.rad(35), math.rad(35)
      C.cam.dist, C.cam.tdist = 210, 210
      C.cam.fy = GY
    end
    writeTerrain()
    if C.scene ~= "capital" then entering = false return end
    buildDeco()
    syncBlds()
    C.capReady = true
    entering = false
    C.emit("capReady")
  end
  local function leave()
    C.capReady = false
    if root then root:Destroy() end
    root, decoF, lotF, bldF, ghostF = nil, nil, nil, nil, nil
    table.clear(views)
    table.clear(lamps)
    C.capSel, C.capPlace = nil, nil
  end
  C.on("scene", function(s)
    if s == "capital" then task.spawn(enter) else leave() end
  end)
  -- 自己出征：去沙盘；回大厅（打完了）：回首都；别人在打：留在首都
  C.on("matchStart", function()
    if (C.you or 0) ~= 0 then C.setScene("match") end
  end)
  C.on("lobby", function() C.setScene("capital") end)
  C.on("night", function()
    for _, v in pairs(views) do applyNight(v) end
    for _, l in ipairs(lamps) do
      local n = C.night or 0
      l.light.Brightness = 1.6 * n
      l.part.Material = (n > 0.3) and MAT.Neon or MAT.SmoothPlastic
      l.part.Color = (n > 0.3) and RGB(255, 214, 150) or RGB(220, 214, 196)
    end
  end)

  ---------------------------------------------------------------- 3D 小图（建设卡、选中面板）

  local previewCache = {}
  function C.capPreview(key)
    local cap = C.cap or { camp = "west", color = 1 }
    local B = newArt(key, CF(), cap.camp or "west", natCol(cap), 7)
    for _, l in ipairs(B.lights) do l.light:Destroy() end
    for _, o in ipairs(B.model:GetDescendants()) do
      if o:IsA("ParticleEmitter") or o:IsA("Fire") or o:IsA("Light") or o:IsA("Smoke") then o:Destroy() end
    end
    return B.model
  end

  ---------------------------------------------------------------- 界面

  local gui = Instance.new("ScreenGui")
  gui.Name = "RtsCapitalHud"
  gui.ResetOnSpawn = false
  gui.IgnoreGuiInset = true
  gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
  gui.DisplayOrder = 6
  gui.Parent = pg
  local scales = {}
  local function scaled(f)
    local sc = Instance.new("UIScale")
    sc.Parent = f
    scales[#scales + 1] = sc
    return f
  end
  local RW = 340
  local UIK = 1

  -- 顶栏
  local top = scaled(K.frame(gui, U2(1, 0, 0, 34), U2(), T.PANEL, A.panel))
  top.Active = true
  K.line(top, U2(1, 0, 0, 1), U2(0, 0, 1, -1))
  local nBar = K.frame(top, U2(0, 4, 0, 18), U2(0, 14, 0, 8), T.GOOD, 0)
  local nName = K.text(top, "", S.body, F.body, T.TEXT, nil, U2(0, 26, 0, 7), U2(0, 300, 0, 20))
  local nCamp = K.text(top, "", S.tiny, F.mono, T.MUTE, nil, U2(0, 26, 0, 8), U2(0, 200, 0, 20))
  local clockT = K.text(top, "", S.body, F.mono, T.TEXT, Enum.TextXAlignment.Center, U2(0.5, -60, 0, 7), U2(0, 120, 0, 20))
  local saveT = K.text(top, "", S.tiny, F.cond, T.WARN, nil, U2(0.5, 70, 0, 9), U2(0, 220, 0, 16))
  -- 读数：上面一行小字标签，下面数字；国库、人口后面跟一小行（每分钟收入、就业率）
  local function readout(x, label, w)
    K.text(top, label, S.tiny, F.cond, T.MUTE, nil, U2(1, x, 0, 1), U2(0, 140, 0, 13))
    return K.text(top, "", S.sub, F.mono, T.TEXT, nil, U2(1, x, 0, 12), U2(0, w or 120, 0, 20))
  end
  local fundsT = readout(-760, L("国库", "Treasury"), 96)
  local incT = K.text(top, "", S.tiny, F.mono, T.MUTE, nil, U2(1, -760 + 98, 0, 17), U2(0, 96, 0, 13))
  local tpT = readout(-556, L("科技点", "Tech"), 60)
  local popT = readout(-484, L("人口", "Population"), 72)
  local empT = K.text(top, "", S.tiny, F.mono, T.MUTE, nil, U2(1, -484 + 74, 0, 17), U2(0, 90, 0, 13))
  local powT = readout(-300, L("电力（用 / 发）", "Power (use / gen)"), 130)
  -- 第八十七包：右头「设置」（Prefs.lua）
  local prefsB = K.button(top, L("设置", "Settings"), U2(0, 60, 0, 24), U2(1, -70, 0, 5))
  prefsB.TextSize = S.small
  prefsB.MouseButton1Click:Connect(function() if C.openPrefs then C.openPrefs() end end)

  -- 右栏：三页 + 出征
  local right = scaled(K.frame(gui, U2(0, RW, 1, -34), U2(1, 0, 0, 34), T.PANEL, A.panel))
  right.AnchorPoint = Vector2.new(1, 0)
  right.Active = true
  K.line(right, U2(0, 1, 1, 0), U2())
  local tabs = K.frame(right, U2(1, -16, 0, 30), U2(0, 8, 0, 8), T.PANEL, 1)
  local pages, tabBtns = {}, {}
  local curTab = "build"
  local function showPage(id)
    curTab = id
    for pid, pf in pairs(pages) do pf.Visible = pid == id end
    for tid, tb in pairs(tabBtns) do
      local on = tid == id
      tb.btn.BackgroundTransparency = on and 0 or 1
      tb.label.TextColor3 = on and T.TEXT or T.MUTE
    end
    C.emit("capTab", id)
  end
  local TABS = { { id = "build", name = L("建设", "Build") }, { id = "tech", name = L("科技", "Tech") }, { id = "nation", name = L("国家", "Nation") } }
  for i, t in ipairs(TABS) do
    local b = Instance.new("TextButton")
    b.AutoButtonColor = false
    b.Text = ""
    b.Size = U2(1 / #TABS, -2, 1, 0)
    b.Position = U2((i - 1) / #TABS, 1, 0, 0)
    b.BackgroundColor3 = T.SEL
    b.BackgroundTransparency = 1
    b.BorderSizePixel = 0
    b.Parent = tabs
    local lab = K.text(b, t.name, S.small, F.cond, T.MUTE, Enum.TextXAlignment.Center, U2(0, 0, 0, 6), U2(1, 0, 0, 17))
    tabBtns[t.id] = { btn = b, label = lab }
    b.MouseButton1Click:Connect(function() showPage(t.id) end)
    local pf = K.frame(right, U2(1, -16, 1, -(46 + 74)), U2(0, 8, 0, 46), T.PANEL, 1)
    pf.Visible = false
    pages[t.id] = pf
  end
  K.line(tabs, U2(1, 0, 0, 1), U2(0, 0, 1, 0))
  local sortie = K.button(right, L("出征", "Deploy"), U2(1, -16, 0, 50), U2(0, 8, 1, -62), true)
  sortie.TextSize = S.sub + 4
  sortie.MouseButton1Click:Connect(function()
    if not C.cap then return end
    if (C.cap.name or "") == "" then C.openNation(true) return end
    C.openSortie()
  end)

  -- 提示（顶栏下面，三秒淡掉）
  local toastF = scaled(K.frame(gui, U2(0, 520, 0, 80), U2(0.5, -RW / 2, 0, 44), T.PANEL, 1))
  toastF.AnchorPoint = Vector2.new(0.5, 0)
  local toasts = {}
  local function toast(str, col)
    local l = K.text(toastF, str, S.body, F.body, col or T.TEXT, Enum.TextXAlignment.Center, U2(0, 0, 0, 0), U2(1, 0, 0, 22))
    local st = Instance.new("UIStroke")
    st.Color = T.INK
    st.Transparency = A.stroke
    st.Parent = l
    table.insert(toasts, 1, { l = l, t = os.clock() })
    while #toasts > 3 do table.remove(toasts).l:Destroy() end
    for i, o in ipairs(toasts) do o.l.Position = U2(0, 0, 0, (i - 1) * 24) end
  end
  C.capToast = toast
  local MSG = {
    funds = L("资金不足", "Not enough funds"), road = L("这里是路，不能盖", "That's a road"), zone = L("外圈还没开放：先研究「城区扩建」", "Outer ring locked: research Suburbs"),
    occupied = L("这里已经有建筑", "Occupied"), edge = L("超出首都的地界", "Outside the capital"), locked = L("还没解锁：先研究科技", "Locked: research first"),
    full = L("首都放不下更多建筑了", "Capital is full"), max = L("已经是最高级", "Already max level"), palace = L("先把国家大厦升级（别的建筑最高到它的等级）", "Upgrade the national palace first"),
    tp = L("科技点不够", "Not enough tech points"), req = L("先研究前一项", "Research the prerequisite first"), done = L("已经研究过", "Already researched"),
    bad = L("做不了", "Not allowed"),
  }

  -- 左下：选中的楼
  local selP = scaled(K.frame(gui, U2(0, 600, 0, 150), U2(0, 12, 1, -12), T.PANEL, A.panel))
  selP.AnchorPoint = Vector2.new(0, 1)
  selP.Active = true
  K.stroke(selP, A.line)
  selP.Visible = false
  local selBody = K.frame(selP, U2(1, 0, 1, 0), U2(), T.PANEL, 1)

  -- 离线补的那一下
  local offF = scaled(K.frame(gui, U2(0, 440, 0, 168), U2(0.5, 0, 0.42, 0), T.PANEL, 0))
  offF.AnchorPoint = Vector2.new(0.5, 0.5)
  offF.Visible = false
  K.stroke(offF, A.line)
  K.text(offF, L("你不在的时候", "While you were away"), S.sub, F.body, T.TEXT, nil, U2(0, 24, 0, 18), U2(1, -48, 0, 22))
  local offT = K.text(offF, "", S.body, F.mono, T.TEXT, nil, U2(0, 24, 0, 56), U2(1, -48, 0, 22))
  local offSub = K.text(offF, "", S.tiny, F.cond, T.MUTE, nil, U2(0, 24, 0, 82), U2(1, -48, 0, 16))
  local offOk = K.button(offF, L("好", "OK"), U2(0, 120, 0, 36), U2(1, -144, 1, -52), true)
  offOk.MouseButton1Click:Connect(function() offF.Visible = false end)
  local function showOffline(o)
    local h, m = floor(o.sec / 3600), floor((o.sec % 3600) / 60)
    offT.Text = string.format(L("国库 +%s　科技点 +%.1f", "Treasury +%s   TP +%.1f"), fmtN(o.funds or 0), o.tp or 0)
    offSub.Text = string.format(L("离开了 %d 小时 %d 分 · 离线按一成产出算，最多八小时", "Away %dh %dm · offline at 10%%, up to 8 hours"), h, m)
    offF.Visible = true
  end

  -- 别人在打：观战；观战时回首都
  local busyF = scaled(K.frame(gui, U2(0, 440, 0, 36), U2(0.5, -RW / 2, 0, 42), T.PANEL, A.panel))
  busyF.AnchorPoint = Vector2.new(0.5, 0)
  busyF.Visible = false
  K.stroke(busyF, A.line)
  K.text(busyF, L("另一位指挥官正在作战", "Another commander is in battle"), S.small, F.cond, T.WARN, nil, U2(0, 14, 0, 9), U2(0, 260, 0, 18))
  local watchB = K.button(busyF, L("观战", "Watch"), U2(0, 100, 0, 26), U2(1, -106, 0, 5))
  watchB.MouseButton1Click:Connect(function()
    C.setScene("match")
    C.cmd("resync")
  end)
  -- 第八十四包：组队——同一个服务器里别人开着出征窗（房间），顶上一条：「某某（国名）在组一局 · 加入盟友 / 加入对手」；
  --   加入了：「已加入某某的一局（你在盟友 / 对手一边）· 等他开战」+ 换边、退出。自己是房主的不显示（出征窗里管）
  local roomF = scaled(K.frame(gui, U2(0, 620, 0, 36), U2(0.5, -RW / 2, 0, 42), T.PANEL, A.panel))
  roomF.AnchorPoint = Vector2.new(0.5, 0)
  roomF.Visible = false
  K.stroke(roomF, A.line)
  local roomT = K.text(roomF, "", S.small, F.cond, T.TEXT, nil, U2(0, 14, 0, 9), U2(0, 330, 0, 18))
  roomT.TextTruncate = Enum.TextTruncate.AtEnd
  local joinA = K.button(roomF, L("加入盟友", "Join as ally"), U2(0, 120, 0, 26), U2(1, -258, 0, 5))
  local joinB = K.button(roomF, L("加入对手", "Join as enemy"), U2(0, 120, 0, 26), U2(1, -132, 0, 5))
  local roomMine = nil   -- 自己在房间里的那一条（side）
  joinA.MouseButton1Click:Connect(function()
    if roomMine then C.cmd("roomJoin", (roomMine.side == "ally") and "enemy" or "ally") else C.cmd("roomJoin", "ally") end
  end)
  joinB.MouseButton1Click:Connect(function()
    if roomMine then C.cmd("roomLeave") else C.cmd("roomJoin", "enemy") end
  end)
  local function refreshRoom()
    local r = C.match and C.match.room
    local me = C.me and C.me.UserId
    roomMine = nil
    if not r or r.host == me or C.phase == "play" or C.phase == "over" then
      roomF.Visible = false
      return
    end
    for _, m in ipairs(r.members or {}) do
      if m.uid == me then roomMine = m end
    end
    local who = (r.hostNation ~= "" and (r.hostNation .. "（" .. r.hostName .. "）")) or r.hostName
    local n = 1 + #(r.members or {})
    if roomMine then
      roomT.Text = string.format(L("已加入 %s 的一局 · 你在%s · 等开战", "In %s's battle · %s side · waiting"), who,
        (roomMine.side == "enemy") and L("对手", "enemy") or L("盟友", "ally"))
      roomT.TextColor3 = T.GOOD
      joinA.Text = L("换边", "Switch side")
      joinB.Text = L("退出", "Leave")
    else
      roomT.Text = string.format(L("%s 在组一局 · %d / %d 人", "%s is forming a battle · %d / %d"), who, n, r.max or 4)
      roomT.TextColor3 = T.TEXT
      joinA.Text = L("加入盟友", "Join as ally")
      joinB.Text = L("加入对手", "Join as enemy")
    end
    local full = (not roomMine) and n >= (r.max or 4)
    joinA.Active, joinB.Active = not full, not full
    joinA.BackgroundTransparency = full and 0.6 or 0
    joinB.BackgroundTransparency = full and 0.6 or 0
    roomF.Visible = true
  end
  C.on("match", refreshRoom)
  C.refreshRoomStrip = refreshRoom
  local backF = Instance.new("ScreenGui")
  backF.Name = "RtsSpectate"
  backF.ResetOnSpawn = false
  backF.IgnoreGuiInset = true
  backF.DisplayOrder = 7
  backF.Enabled = false
  backF.Parent = pg
  local backB = K.button(backF, L("回首都", "Back to capital"), U2(0, 140, 0, 32), U2(0, 14, 0, 42))
  backB.MouseButton1Click:Connect(function() C.setScene("capital") end)

  local function relayout()
    local vs = cam.ViewportSize
    UIK = math.clamp(min(vs.X / 1920, vs.Y / 1080) * 1.05, 0.6, 1.15) * (C.uiMul or 1)   -- 第八十七包：设置里的界面大小
    for _, sc in ipairs(scales) do sc.Scale = UIK end
    top.Size = U2(1 / UIK, 0, 0, 34)
    right.Position = U2(1, 0, 0, 34 * UIK)
    right.Size = U2(0, RW, 1 / UIK, -34)
    toastF.Position = U2(0.5, -RW * UIK / 2, 0, 44 * UIK)
    busyF.Position = U2(0.5, -RW * UIK / 2, 0, 42 * UIK)
    roomF.Position = U2(0.5, -RW * UIK / 2, 0, 42 * UIK)
  end
  relayout()
  cam:GetPropertyChangedSignal("ViewportSize"):Connect(relayout)
  C.on("prefs", relayout)

  function C.capOverUI()
    local m = UIS:GetMouseLocation()
    local ok, objs = pcall(function() return pg:GetGuiObjectsAtPosition(m.X, m.Y) end)
    if not ok or type(objs) ~= "table" then return false end
    for _, o in ipairs(objs) do
      if o.Visible and o.BackgroundTransparency < 1 then
        if o:IsDescendantOf(gui) or (pg:FindFirstChild("RtsLobby") and o:IsDescendantOf(pg.RtsLobby)) then return true end
      end
    end
    return false
  end

  ---------------------------------------------------------------- 建设页

  local buildPage = pages.build
  local catBar = K.frame(buildPage, U2(1, 0, 0, 26), U2(0, 0, 0, 0), T.PANEL, 1)
  local catBtns = {}
  local curCat = "home"
  local grid = Instance.new("ScrollingFrame")
  grid.Size = U2(1, 0, 1, -34)
  grid.Position = U2(0, 0, 0, 34)
  grid.BackgroundTransparency = 1
  grid.BorderSizePixel = 0
  grid.ScrollBarThickness = 3
  grid.ScrollBarImageColor3 = T.MUTE
  grid.CanvasSize = U2()
  grid.AutomaticCanvasSize = Enum.AutomaticSize.Y
  grid.Parent = buildPage
  local gl = Instance.new("UIGridLayout")
  gl.CellSize = U2(0, 158, 0, 132)
  gl.CellPadding = U2(0, 8, 0, 8)
  gl.SortOrder = Enum.SortOrder.LayoutOrder
  gl.Parent = grid
  local cards = {}
  local cardCamp = nil
  local function techName(tk) return CD.T[tk] and CD.T[tk].name or tk end
  local function makeCard(key, order)
    local def = CD.B[key]
    local b = Instance.new("TextButton")
    b.AutoButtonColor = false
    b.Text = ""
    b.LayoutOrder = order
    b.BackgroundColor3 = T.PANEL
    b.BackgroundTransparency = 0.35
    b.BorderSizePixel = 0
    b.Parent = grid
    local st = K.stroke(b, A.line)
    local glow = K.frame(b, U2(1, 0, 0, 78), U2(0, 0, 0, 2), RGB(255, 255, 255), 0.92)
    local gr = Instance.new("UIGradient")
    gr.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(0.5, 0), NumberSequenceKeypoint.new(1, 1) })
    gr.Parent = glow
    local ok, mdl = pcall(C.capPreview, key)
    local vp = K.preview(b, ok and mdl or nil, U2(1, 0, 0, 80), U2(0, 0, 0, 0), 150)
    local name = K.text(b, def.name, S.small, F.cond, T.TEXT, nil, U2(0, 8, 0, 80), U2(1, -60, 0, 17))
    local cost = K.text(b, fmtN(def.cost), S.tiny, F.mono, T.MUTE, Enum.TextXAlignment.Right, U2(1, -58, 0, 81), U2(0, 50, 0, 16))
    local sub = K.text(b, CD.effectText(key, 1), S.tiny, F.cond, T.MUTE, nil, U2(0, 8, 0, 98), U2(1, -14, 0, 30))
    sub.TextWrapped = true
    sub.TextYAlignment = Enum.TextYAlignment.Top
    local c = { key = key, btn = b, stroke = st, vp = vp, name = name, cost = cost, sub = sub, def = def }
    b.MouseEnter:Connect(function() c.hover = true end)
    b.MouseLeave:Connect(function() c.hover = false end)
    b.MouseButton1Click:Connect(function()
      local cap = C.cap
      if not cap then return end
      local okU, need = CD.bldUnlocked(cap, key)
      if not okU then toast(L("先研究「", "Research \"") .. techName(need) .. L("」", "\" first"), T.WARN) return end
      C.capStartPlace(key)
    end)
    cards[key] = c
    return c
  end
  local function showCat(id)
    curCat = id
    for _, c in pairs(cards) do c.btn.Visible = false end
    for i, key in ipairs(CD.B_ORDER[id] or {}) do
      local c = cards[key] or makeCard(key, i)
      c.btn.LayoutOrder = i
      c.btn.Visible = true
    end
    for cid, cb in pairs(catBtns) do
      local on = cid == id
      cb.btn.BackgroundTransparency = on and 0 or 1
      cb.label.TextColor3 = on and T.TEXT or T.MUTE
    end
  end
  for i, ct in ipairs(CD.CATS) do
    local b = Instance.new("TextButton")
    b.AutoButtonColor = false
    b.Text = ""
    b.Size = U2(1 / #CD.CATS, -2, 1, 0)
    b.Position = U2((i - 1) / #CD.CATS, 1, 0, 0)
    b.BackgroundColor3 = T.RAISE
    b.BackgroundTransparency = 1
    b.BorderSizePixel = 0
    b.Parent = catBar
    local lab = K.text(b, ct.name, S.tiny, F.cond, T.MUTE, Enum.TextXAlignment.Center, U2(0, 0, 0, 5), U2(1, 0, 0, 16))
    catBtns[ct.id] = { btn = b, label = lab }
    b.MouseButton1Click:Connect(function() showCat(ct.id) end)
  end
  local function refreshCards()
    local cap = C.cap
    if not cap then return end
    -- 换了阵营 / 国色：小图重拼
    if cardCamp ~= (cap.camp .. "/" .. tostring(cap.color)) then
      cardCamp = cap.camp .. "/" .. tostring(cap.color)
      for k, c in pairs(cards) do c.btn:Destroy() cards[k] = nil end
      showCat(curCat)
    end
    for key, c in pairs(cards) do
      if c.btn.Visible then
        local okU, need = CD.bldUnlocked(cap, key)
        if not okU then
          c.btn.BackgroundTransparency = 0.6
          c.name.TextColor3 = T.FAINT
          c.vp.ImageTransparency = 0.65
          c.cost.Text = L("需 ", "Needs ") .. techName(need)
          c.cost.Size = U2(0, 120, 0, 16)
          c.cost.Position = U2(1, -128, 0, 81)
          c.cost.TextColor3 = T.FAINT
        else
          c.btn.BackgroundTransparency = 0.35
          c.name.TextColor3 = T.TEXT
          c.vp.ImageTransparency = 0
          c.cost.Text = fmtN(c.def.cost)
          c.cost.Size = U2(0, 50, 0, 16)
          c.cost.Position = U2(1, -58, 0, 81)
          c.cost.TextColor3 = (cap.funds >= c.def.cost) and T.MUTE or T.BAD
        end
        local placing = C.capPlace and C.capPlace.key == key
        c.stroke.Color = placing and T.WARN or T.LINE
        c.stroke.Transparency = placing and 0 or (c.hover and A.lineHi or A.line)
      end
    end
  end

  ---------------------------------------------------------------- 科技页

  local techPage = pages.tech
  local brBar = K.frame(techPage, U2(1, 0, 0, 26), U2(0, 0, 0, 0), T.PANEL, 1)
  local brBtns = {}
  local curBr = "arm"
  local list = Instance.new("ScrollingFrame")
  list.Size = U2(1, 0, 1, -34)
  list.Position = U2(0, 0, 0, 34)
  list.BackgroundTransparency = 1
  list.BorderSizePixel = 0
  list.ScrollBarThickness = 3
  list.ScrollBarImageColor3 = T.MUTE
  list.CanvasSize = U2()
  list.AutomaticCanvasSize = Enum.AutomaticSize.Y
  list.Parent = techPage
  local ll = Instance.new("UIListLayout")
  ll.Padding = UDim.new(0, 6)
  ll.SortOrder = Enum.SortOrder.LayoutOrder
  ll.Parent = list
  local rows = {}
  local SLOT_NAMES = { mbt = L("主战坦克", "MBT"), ifv = L("步战车", "IFV"), spaa = L("防空车", "SPAA"), heli = L("武装直升机", "Gunship"), jet = L("战机", "Jet") }
  local function techTip(tk)
    local t = CD.T[tk]
    if t.gen then
      local cap = C.cap
      local camp = (cap and cap.camp) or "west"
      local c = D.CAMPS[camp]
      local names = c and c.genSub and c.genSub[t.gen[2]] and c.genSub[t.gen[2]][t.gen[1]] or ""
      return names .. string.format(L(" · 血 ×%.2f 伤害 ×%.2f", " · HP ×%.2f DMG ×%.2f"), D.GEN_HP[t.gen[2]], D.GEN_DMG[t.gen[2]])
    end
    return t.tip or ""
  end
  local function makeRow(tk, order)
    local t = CD.T[tk]
    local f = K.frame(list, U2(1, -6, 0, 70), U2(), T.PANEL, 0.35)
    f.LayoutOrder = order
    local st = K.stroke(f, A.line)
    local name = K.text(f, t.name, S.body, F.body, T.TEXT, nil, U2(0, 10, 0, 6), U2(1, -110, 0, 20))
    local tip = K.text(f, "", S.tiny, F.cond, T.MUTE, nil, U2(0, 10, 0, 28), U2(1, -110, 0, 16))
    tip.TextTruncate = Enum.TextTruncate.AtEnd
    local cost = K.text(f, string.format(L("科技点 %d · 资金 %s", "TP %d · %s"), t.tp, fmtN(t.cost)), S.tiny, F.mono, T.MUTE, nil, U2(0, 10, 0, 48), U2(1, -110, 0, 16))
    local btn = K.button(f, L("研究", "Research"), U2(0, 88, 0, 28), U2(1, -96, 0, 21))
    local stT = K.text(f, "", S.small, F.cond, T.GOOD, Enum.TextXAlignment.Right, U2(1, -110, 0, 26), U2(0, 100, 0, 18))
    btn.MouseButton1Click:Connect(function() C.capCmd("research", tk) end)
    local r = { tk = tk, f = f, st = st, name = name, tip = tip, cost = cost, btn = btn, stT = stT }
    rows[tk] = r
    return r
  end
  local function showBr(id)
    curBr = id
    for _, r in pairs(rows) do r.f.Visible = false end
    for i, tk in ipairs(CD.T_ORDER[id] or {}) do
      local r = rows[tk] or makeRow(tk, i)
      r.f.LayoutOrder = i
      r.f.Visible = true
    end
    for bid, bb in pairs(brBtns) do
      local on = bid == id
      bb.btn.BackgroundTransparency = on and 0 or 1
      bb.label.TextColor3 = on and T.TEXT or T.MUTE
    end
  end
  for i, br in ipairs(CD.BRANCHES) do
    local b = Instance.new("TextButton")
    b.AutoButtonColor = false
    b.Text = ""
    b.Size = U2(1 / #CD.BRANCHES, -2, 1, 0)
    b.Position = U2((i - 1) / #CD.BRANCHES, 1, 0, 0)
    b.BackgroundColor3 = T.RAISE
    b.BackgroundTransparency = 1
    b.BorderSizePixel = 0
    b.Parent = brBar
    local lab = K.text(b, br.name, S.tiny, F.cond, T.MUTE, Enum.TextXAlignment.Center, U2(0, 0, 0, 5), U2(1, 0, 0, 16))
    brBtns[br.id] = { btn = b, label = lab }
    b.MouseButton1Click:Connect(function() showBr(br.id) end)
  end
  local function refreshRows()
    local cap = C.cap
    if not cap then return end
    for tk, r in pairs(rows) do
      if r.f.Visible then
        r.tip.Text = techTip(tk)
        local ok, why, x = CD.techOk(cap, tk)
        if why == "done" then
          r.btn.Visible = false
          r.stT.Text = L("已研究", "Done")
          r.stT.TextColor3 = T.GOOD
          r.name.TextColor3 = T.MUTE
          r.f.BackgroundTransparency = 0.5
        elseif why == "req" then
          r.btn.Visible = false
          r.stT.Text = L("需 ", "Needs ") .. techName(x)
          r.stT.TextColor3 = T.FAINT
          r.name.TextColor3 = T.FAINT
          r.f.BackgroundTransparency = 0.6
        else
          r.btn.Visible = true
          r.stT.Text = ""
          r.name.TextColor3 = T.TEXT
          r.f.BackgroundTransparency = 0.35
          r.btn.TextColor3 = ok and T.TEXT or T.FAINT
          r.cost.TextColor3 = ok and T.MUTE or T.BAD
        end
      end
    end
  end

  ---------------------------------------------------------------- 国家页

  local natPage = pages.nation
  local natName = K.text(natPage, "", S.sub + 4, F.body, T.TEXT, nil, U2(0, 0, 0, 4), U2(1, -100, 0, 26))
  local natSub = K.text(natPage, "", S.tiny, F.cond, T.MUTE, nil, U2(0, 0, 0, 34), U2(1, 0, 0, 16))
  local editB = K.button(natPage, L("修改", "Edit"), U2(0, 80, 0, 28), U2(1, -82, 0, 4))
  editB.MouseButton1Click:Connect(function() C.openNation(false) end)
  K.line(natPage, U2(1, 0, 0, 1), U2(0, 0, 0, 58))
  K.text(natPage, L("首都", "Capital"), S.small, F.cond, T.MUTE, nil, U2(0, 0, 0, 68), U2(1, 0, 0, 17))
  local cityT = {}
  local CITY = { { "pop", L("人口", "Population") }, { "jobs", L("岗位 · 就业率", "Jobs · employment") }, { "pow", L("电力（用 / 发）", "Power (use / gen)") },
    { "inc", L("收入", "Income") }, { "tp", L("科技点产出", "Tech output") }, { "n", L("建筑", "Buildings") } }
  for i, r in ipairs(CITY) do
    local y = 90 + (i - 1) * 22
    K.text(natPage, r[2], S.small, F.cond, T.MUTE, nil, U2(0, 0, 0, y), U2(0, 150, 0, 18))
    cityT[r[1]] = K.text(natPage, "", S.small, F.mono, T.TEXT, Enum.TextXAlignment.Right, U2(1, -170, 0, y), U2(0, 170, 0, 18))
  end
  K.line(natPage, U2(1, 0, 0, 1), U2(0, 0, 0, 228))
  K.text(natPage, L("出征带的装备", "Field equipment"), S.small, F.cond, T.MUTE, nil, U2(0, 0, 0, 238), U2(1, 0, 0, 17))
  local gearT = {}
  for i, slot in ipairs(CD.GEN_SLOTS) do
    local y = 260 + (i - 1) * 22
    K.text(natPage, SLOT_NAMES[slot], S.small, F.cond, T.MUTE, nil, U2(0, 0, 0, y), U2(0, 90, 0, 18))
    gearT[slot] = K.text(natPage, "", S.small, F.cond, T.TEXT, nil, U2(0, 92, 0, y), U2(1, -92, 0, 18))
    gearT[slot].TextTruncate = Enum.TextTruncate.AtEnd
  end
  K.line(natPage, U2(1, 0, 0, 1), U2(0, 0, 0, 378))
  K.text(natPage, L("战绩", "Record"), S.small, F.cond, T.MUTE, nil, U2(0, 0, 0, 388), U2(1, 0, 0, 17))
  local recT = K.text(natPage, "", S.small, F.mono, T.TEXT, nil, U2(0, 0, 0, 410), U2(1, 0, 0, 18))
  local function refreshNation()
    local cap = C.cap
    if not cap then return end
    local r = cap.rates or {}
    natName.Text = (cap.name ~= "" and cap.name) or L("（还没起名）", "(unnamed)")
    natSub.Text = (D.CAMPS[cap.camp] and D.CAMPS[cap.camp].name or "") .. "  " .. ((cap.save == false) and L("· 这一次存不了档", "· not saving this session") or "")
    cityT.pop.Text = fmtN(r.pop or 0)
    cityT.jobs.Text = string.format("%s · %d%%", fmtN(r.jobs or 0), floor((r.emp or 1) * 100 + 0.5))
    cityT.pow.Text = string.format("%d / %d", r.powU or 0, r.powP or 0)
    cityT.pow.TextColor3 = ((r.pw or 1) < 1) and T.BAD or T.TEXT
    cityT.inc.Text = string.format(L("%s / 分", "%s / min"), fmtN(r.income or 0))
    cityT.tp.Text = string.format(L("%.2f / 时", "%.2f / h"), r.tpH or 0)
    cityT.n.Text = tostring(#(cap.blds or {}))
    local gen = cap.gen or {}
    for _, slot in ipairs(CD.GEN_SLOTS) do
      local g = gen[slot] or 1
      local c = D.CAMPS[cap.camp]
      gearT[slot].Text = CD.GEN_NAMES[g] .. "  " .. ((c and c.genSub and c.genSub[g] and c.genSub[g][slot]) or "")
      gearT[slot].TextColor3 = (g >= 3) and T.GOOD or T.TEXT
    end
    local st = cap.st or {}
    recT.Text = string.format(L("打过 %d 局 · 胜 %d", "%d played · %d won"), st.games or 0, st.wins or 0)
  end

  ---------------------------------------------------------------- 选中面板

  local function selected()
    local id = C.capSel
    return id and views[id] or nil
  end
  local demolishArm = 0
  local function buildSel()
    for _, ch in ipairs(selBody:GetChildren()) do ch:Destroy() end
    local v = selected()
    if not v or not C.cap then selP.Visible = false return end
    selP.Visible = true
    local b, def = v.b, v.def
    local ok, mdl = pcall(C.capPreview, b.k)
    K.preview(selBody, ok and mdl or nil, U2(0, 150, 0, 130), U2(0, 8, 0, 10), 150)
    K.text(selBody, def.name, S.sub, F.body, T.TEXT, nil, U2(0, 172, 0, 10), U2(0, 260, 0, 22))
    K.text(selBody, string.format("Lv %d / %d", b.lv or 1, CD.LV_MAX), S.small, F.mono, T.MUTE, nil, U2(0, 172, 0, 34), U2(0, 120, 0, 18))
    local eff = K.text(selBody, CD.effectText(b.k, b.lv or 1), S.tiny, F.cond, T.TEXT, nil, U2(0, 172, 0, 56), U2(0, 260, 0, 34))
    eff.TextWrapped = true
    eff.TextYAlignment = Enum.TextYAlignment.Top
    if def.tip then K.text(selBody, def.tip, S.tiny, F.cond, T.MUTE, nil, U2(0, 172, 0, 94), U2(0, 260, 0, 16)) end
    local nxt = CD.upCost(b.k, b.lv or 1)
    if nxt then
      local nt = K.text(selBody, L("下一级：", "Next: ") .. CD.effectText(b.k, (b.lv or 1) + 1), S.tiny, F.cond, T.MUTE, nil, U2(0, 172, 0, 112), U2(0, 260, 0, 30))
      nt.TextWrapped = true
      nt.TextYAlignment = Enum.TextYAlignment.Top
    end
    local function cmdBtn(str, key, y, f)
      local bt = K.button(selBody, "", U2(0, 140, 0, 30), U2(1, -150, 0, y))
      K.key(bt, key, U2(0, 6, 0, 8))
      K.text(bt, str, S.small, F.body, T.TEXT, nil, U2(0, 26, 0, 6), U2(1, -28, 0, 18))
      bt.MouseButton1Click:Connect(f)
      return bt
    end
    if nxt then
      cmdBtn(L("升级 ", "Upgrade ") .. fmtN(nxt), "U", 12, function() C.capCmd("upgrade", b.id) end)
    end
    if not def.fixed then
      cmdBtn(L("拆除 · 退 ", "Demolish · +") .. fmtN(CD.refund(b.k, b.lv or 1)), "Del", 48, function()
        if os.clock() - demolishArm < 3 then
          demolishArm = 0
          C.capCmd("demolish", b.id)
        else
          demolishArm = os.clock()
          toast(L("再点一次确认拆除", "Click again to confirm"), T.WARN)
        end
      end)
    end
  end
  C.on("cap", function() if selP.Visible then buildSel() end end)

  ---------------------------------------------------------------- 选中、悬停、摆放

  local hoverBox, selBox
  local function boxFor(v, col, tr)
    local m = Instance.new("Model")
    local w, d = v.def.w * CELL, v.def.d * CELL
    for _, s in ipairs({ { V(w, 0.14, 0.3), V(0, 0, d / 2) }, { V(w, 0.14, 0.3), V(0, 0, -d / 2) }, { V(0.3, 0.14, d), V(w / 2, 0, 0) }, { V(0.3, 0.14, d), V(-w / 2, 0, 0) } }) do
      local p = part(m, s[1], CF(v.x, GY + 0.5, v.z) * CF(s[2]), col, MAT.SmoothPlastic, nil, false)
      p.Transparency = tr
    end
    m.Parent = root
    return m
  end
  local function setSel(id)
    C.capSel = id
    if selBox then selBox:Destroy() selBox = nil end
    local v = selected()
    if v and root then selBox = boxFor(v, T.GOOD, 0.1) end
    demolishArm = 0
    buildSel()
  end
  C.capSetSel = setSel
  local function groundAt(pos)
    local ray = cam:ViewportPointToRay(pos.X, pos.Y)
    if abs(ray.Direction.Y) < 1e-4 then return nil end
    local t = (GY - ray.Origin.Y) / ray.Direction.Y
    if t < 0 then return nil end
    return ray.Origin + ray.Direction * t
  end
  local occCache, occVer = nil, nil
  local function occ()
    if occVer ~= C.cap then
      occCache = CD.occupancy(C.cap)
      occVer = C.cap
    end
    return occCache
  end
  local ghostParts, ghostModel, ghostKey = {}, nil, nil
  local function clearGhost()
    for _, p in ipairs(ghostParts) do p:Destroy() end
    table.clear(ghostParts)
    if ghostModel then ghostModel:Destroy() ghostModel = nil end
    ghostKey = nil
  end
  function C.capStartPlace(key)
    if not root then return end
    setSel(nil)
    C.capPlace = { key = key }
    clearGhost()
    if C.isTouch then toast(L("点地面放下 · 左边「取消」", "Tap the ground to place · Cancel on the left"))
    else toast(L("左键放下 · 右键取消", "LMB place · RMB cancel")) end
  end
  local function cancelPlace()
    C.capPlace = nil
    clearGhost()
  end
  local function placeCell(pos)
    local pl = C.capPlace
    local def = pl and CD.B[pl.key]
    local g = groundAt(pos)
    if not def or not g then return nil end
    -- 鼠标在占地中心
    local i = floor((g.X - (OX - HALF)) / CELL - def.w / 2 + 0.5)
    local j = floor((g.Z - (OZ - HALF)) / CELL - def.d / 2 + 0.5)
    return i, j, def
  end
  local function updateGhost(pos)
    local pl = C.capPlace
    if not pl or not root then clearGhost() return end
    local i, j, def = placeCell(pos or UIS:GetMouseLocation())
    if not i then return end
    local cap = C.cap
    local ok, why = CD.canPlace(cap, pl.key, i, j, occ())
    if ok and cap.funds < def.cost then ok, why = false, "funds" end
    pl.i, pl.j, pl.ok, pl.why = i, j, ok, why
    -- 每格一块绿 / 红
    local need = def.w * def.d
    while #ghostParts < need do
      ghostParts[#ghostParts + 1] = part(ghostF, V(CELL - 0.6, 0.2, CELL - 0.6), CF(), T.GOOD, MAT.SmoothPlastic, nil, false)
    end
    local n = 0
    for jj = j, j + def.d - 1 do
      for ii = i, i + def.w - 1 do
        n += 1
        local p = ghostParts[n]
        local x, z = CD.cellCenter(ii, jj)
        p.CFrame = CF(x, GY + 0.45, z)
        local cellOk = CD.inPlot(ii, jj) and not CD.roadAt(ii, jj) and not occ()[jj * N + ii + 1]
          and (CD.zoneOf(ii, jj) == 1 or (cap.tech and cap.tech.suburb))
        p.Color = (cellOk and ok) and T.GOOD or (cellOk and T.WARN or T.BAD)
        p.Transparency = 0.45
      end
    end
    -- 半透明的楼
    if ghostKey ~= pl.key then
      if ghostModel then ghostModel:Destroy() end
      local okM, mdl = pcall(C.capPreview, pl.key)
      ghostModel = okM and mdl or nil
      if ghostModel then
        for _, o in ipairs(ghostModel:GetDescendants()) do
          if o:IsA("BasePart") then
            o.Transparency = max(o.Transparency, 0.5)
            o.CastShadow = false
          end
        end
        ghostModel.Parent = ghostF
      end
      ghostKey = pl.key
    end
    if ghostModel then
      local x, z = CD.bldCenter(i, j, def.w, def.d)
      pcall(function() ghostModel:PivotTo(CF(x, GY, z)) end)
    end
  end
  local function tryPlace()
    local pl = C.capPlace
    if not pl or pl.i == nil then return end
    if not pl.ok then
      toast(MSG[pl.why] or MSG.bad, T.BAD)
      return
    end
    C.capCmd("build", pl.key, pl.i, pl.j)
    -- 按着 Shift 接着盖同一种
    if not (UIS:IsKeyDown(Enum.KeyCode.LeftShift) or UIS:IsKeyDown(Enum.KeyCode.RightShift)) then cancelPlace() end
  end
  local function hoverId(pos)
    local g = groundAt(pos)
    if not g or not C.cap then return nil end
    local i, j = CD.toCell(g.X, g.Z)
    if not CD.inPlot(i, j) then return nil end
    return occ()[j * N + i + 1]
  end
  local function active()
    return C.scene == "capital" and root ~= nil and C.cap ~= nil and not (C.modalOpen and C.modalOpen())
  end
  -- 第八十六包：手机在首都点一下（Touch.lua）——摆放中：就摆在点的地方（不行就提示为什么）；不然选中点到的楼（点空地取消）
  function C.capTapAt(pos)
    if not active() then return end
    if C.capPlace then
      updateGhost(pos)
      tryPlace()
      return
    end
    setSel(hoverId(pos))
  end
  function C.capCancelPlace() if C.capPlace then cancelPlace() end end
  UIS.InputBegan:Connect(function(io, gp)
    if not active() then return end
    local t = io.UserInputType
    if t == Enum.UserInputType.MouseButton1 then
      if C.capOverUI() then return end
      if C.capPlace then tryPlace() return end
      setSel(hoverId(UIS:GetMouseLocation()))
    elseif t == Enum.UserInputType.MouseButton2 then
      if C.capPlace then cancelPlace() return end
      if C.capSel then setSel(nil) end
    elseif t == Enum.UserInputType.Keyboard then
      if UIS:GetFocusedTextBox() then return end
      local kc = io.KeyCode
      if kc == Enum.KeyCode.Escape then
        if C.prefsOpen and C.prefsOpen() then C.closePrefs()
        elseif C.capPlace then cancelPlace() else setSel(nil) end
      elseif kc == Enum.KeyCode.U and C.capSel then
        C.capCmd("upgrade", C.capSel)
      elseif (kc == Enum.KeyCode.Delete or kc == Enum.KeyCode.Backspace) and C.capSel then
        local v = selected()
        if v and not v.def.fixed then
          if os.clock() - demolishArm < 3 then
            demolishArm = 0
            C.capCmd("demolish", C.capSel)
          else
            demolishArm = os.clock()
            toast(L("再按一次确认拆除", "Press again to confirm"), T.WARN)
          end
        end
      elseif kc == Enum.KeyCode.H then
        C.camTo(OX, OZ, 200)
      end
    end
  end)

  ---------------------------------------------------------------- 服务器来的

  local function onState(m)
    if type(m) ~= "table" then return end
    if m.msg then
      toast(MSG[m.msg] or tostring(m.msg), T.BAD)
      return
    end
    if m.light then
      if C.cap then
        C.cap.funds, C.cap.tp = m.funds or C.cap.funds, m.tp or C.cap.tp
        if m.rates then C.cap.rates = m.rates end
        C.capT = os.clock()
      end
      return
    end
    local first = C.cap == nil
    local oldTech = C.cap and C.cap.tech or {}
    C.cap = m
    C.capT = os.clock()
    occVer = nil
    if C.scene == "capital" and root and C.capReady then
      -- 研究了「城区扩建」：外圈的农田变空地；换了国色：广场的旗换色
      local re = false
      if (oldTech.suburb ~= m.tech.suburb) then re = true end
      syncBlds()
      if re then buildLots() end
      for _, f in ipairs(decoF and decoF:GetChildren() or {}) do
        if f.Name == "Flag" then f.Color = natCol(m) end
      end
    end
    if m.offline then showOffline(m.offline) end
    if first and (m.name or "") == "" and C.openNation then C.openNation(true) end
    -- 新研究完：提示
    for tk in pairs(m.tech or {}) do
      if not first and not oldTech[tk] and CD.T[tk] then toast(CD.T[tk].name .. L(" 研究完成", " researched"), T.GOOD) end
    end
    C.emit("cap", m)
  end
  task.spawn(function()
    local folder = RS:WaitForChild("RtsRemotes", 60)
    local r = folder and folder:WaitForChild("Cap", 60)
    if not r then C.showError("拿不到首都的远程事件") return end
    C.R.Cap = r
    r.OnClientEvent:Connect(function(m)
      local ok, err = pcall(onState, m)
      if not ok then C.showError("首都：" .. tostring(err)) end
    end)
  end)
  function C.capCmd(op, ...)
    if C.R.Cap then C.R.Cap:FireServer(op, ...) end
  end

  ---------------------------------------------------------------- 每帧

  local acc = 0
  C.step("capital", 72, function(dt)
    local inCap = C.scene == "capital"
    gui.Enabled = inCap and C.cap ~= nil
    backF.Enabled = (C.scene == "match") and (C.you or 0) == 0
    if not inCap then return end
    -- 别人在打
    busyF.Visible = (C.phase == "play" or C.phase == "over") and (C.you or 0) == 0
    -- 新盖的往上升
    for _, v in pairs(views) do
      if v.rise then
        v.rise = max(0, v.rise - dt)
        poseRise(v, v.rise / v.riseT)
        if v.rise <= 0 then
          v.rise = nil
          dropScaffold(v)
          poseRise(v, 0)
        end
      end
    end
    -- 摆放
    if C.capPlace then updateGhost((C.isTouch and C.touchPos) or nil) end
    -- 悬停框
    if root and not C.capPlace and not C.capOverUI() then
      local id = hoverId(UIS:GetMouseLocation())
      if id ~= (hoverBox and hoverBox:GetAttribute("Id")) then
        if hoverBox then hoverBox:Destroy() hoverBox = nil end
        local v = id and views[id]
        if v and id ~= C.capSel then
          hoverBox = boxFor(v, T.TEXT, 0.55)
          hoverBox:SetAttribute("Id", id)
        end
      end
    elseif hoverBox then
      hoverBox:Destroy()
      hoverBox = nil
    end
    acc += dt
    if acc < 0.1 then return end
    acc = 0
    local cap = C.cap
    if not cap then return end
    local r = cap.rates or {}
    -- 国库：按产出在两次推送之间往前走（看着在涨）
    local shown = cap.funds + (r.income or 0) / 60 * (os.clock() - (C.capT or os.clock()))
    local c = D.NATION_COLORS[cap.color or 1] or D.NATION_COLORS[1]
    nBar.BackgroundColor3 = RGB(c[1], c[2], c[3])
    nName.Text = (cap.name ~= "" and cap.name) or L("未命名的国家", "Unnamed nation")
    local okB, nb = pcall(function() return nName.TextBounds.X end)
    if not okB then nb = utf8.len(nName.Text or "") * 15 end
    nCamp.Position = U2(0, 26 + nb + 10, 0, 8)
    nCamp.Text = (D.CAMPS[cap.camp] and D.CAMPS[cap.camp].name) or ""
    local okT, tt = pcall(os.date, "*t")
    clockT.Text = (okT and type(tt) == "table" and tt.hour) and string.format("%02d:%02d", tt.hour, tt.min or 0) or ""
    saveT.Text = (cap.save == false) and L("存档不可用：这次的进度只留在本服务器", "Saving off: progress stays on this server") or ""
    fundsT.Text = fmtN(shown)
    incT.Text = string.format(L("+%s / 分", "+%s / min"), fmtN(r.income or 0))
    tpT.Text = string.format("%d", floor(cap.tp or 0))
    popT.Text = fmtN(r.pop or 0)
    empT.Text = string.format(L("就业 %d%%", "Employed %d%%"), floor((r.emp or 1) * 100 + 0.5))
    empT.TextColor3 = ((r.emp or 1) < 0.95) and T.WARN or T.MUTE
    powT.Text = string.format("%d / %d", r.powU or 0, r.powP or 0)
    powT.TextColor3 = ((r.pw or 1) < 1) and T.BAD or T.TEXT
    if curTab == "build" then refreshCards() elseif curTab == "tech" then refreshRows() else refreshNation() end
    -- 提示淡掉
    for i = #toasts, 1, -1 do
      local o = toasts[i]
      local age = os.clock() - o.t
      if age > 3.4 then
        o.l:Destroy()
        table.remove(toasts, i)
      elseif age > 2.8 then
        o.l.TextTransparency = (age - 2.8) / 0.6
      end
    end
  end)

  showCat("home")
  showBr("arm")
  showPage("build")
  -- 进服就在首都
  if C.scene == "capital" then task.defer(function() task.spawn(enter) end) end
end

return Capital

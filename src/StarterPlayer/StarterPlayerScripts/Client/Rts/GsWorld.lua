--!optimize 2
-- 大战略（客户端）——地图：按种子把大陆写成 Roblox 地形（客户端自己写，不走网络）：
--   政治地图：每个国家一种地面材质、材质的颜色就是国色（压一点灰，不刺眼），被占的省按占领者的颜色重写那一块；
--   高度放大 1.8 倍（山、丘陵看得出起伏）；海是地形的水，地图外面四块深色的海面接到天边；
--   省界（细、淡，拉近了才显示）、国界（粗、深，控制者一变就重画）；城市（一簇楼，等级越高越多越高，首都多一座塔）、名字牌；
--   林地省长几丛写实的树（BldArt.treeSpec）；国名大字（拉远才显示）；鼠标悬停的省、选中的地区描一圈亮边
local GsWorld = {}

function GsWorld.init(C)
  local GM = C.GM
  local S = C.gs
  local Terrain = workspace.Terrain
  local V, CF, RGB = Vector3.new, CFrame.new, Color3.fromRGB
  local MAT = Enum.Material
  local floor, min, max, abs, sqrt = math.floor, math.min, math.max, math.abs, math.sqrt
  local CELL = GM.CELL
  local SEA = GM.SEA
  local VEX = 1.8

  local root = Instance.new("Folder")
  root.Name = "GsWorld"
  root.Parent = workspace
  C.gsFolder = root

  local function part(parent, size, cf, color, mat, shape, shadow)
    local p = Instance.new("Part")
    if shape then p.Shape = shape end
    p.Size, p.CFrame, p.Color = size, cf, color
    p.Material = mat or MAT.SmoothPlastic
    p.Anchored, p.CanCollide, p.CanQuery, p.CanTouch = true, false, false, false
    pcall(function() p.TopSurface, p.BottomSurface = Enum.SurfaceType.Smooth, Enum.SurfaceType.Smooth end)
    p.CastShadow = shadow == true
    p.Parent = parent
    return p
  end

  ---------------------------------------------------------------- 高度

  -- 放大过的高度：陆地往上拉，海底往上收一点（浅海看得见）
  local function hy(h)
    if h >= SEA then return SEA + (h - SEA) * VEX end
    return SEA - (SEA - h) * 0.6
  end
  -- 一点的原始高度（格中心双线性插值，海底也算）
  local function rawH(x, z)
    local m = S.map
    local W, H = m.W, m.H
    local fx, fz = (x - m.OX) / CELL + W / 2 - 0.5, (z - m.OZ) / CELL + H / 2 - 0.5
    local i0, j0 = floor(fx), floor(fz)
    local tx, tz = fx - i0, fz - j0
    local hh = m.h
    local function hv(i, j)
      i = max(0, min(W - 1, i))
      j = max(0, min(H - 1, j))
      return hh[j * W + i + 1]
    end
    local a, b = hv(i0, j0), hv(i0 + 1, j0)
    local c, d = hv(i0, j0 + 1), hv(i0 + 1, j0 + 1)
    return (a + (b - a) * tx) + ((c + (d - c) * tx) - (a + (b - a) * tx)) * tz
  end
  -- 地面（海上 = 海面）
  function C.gsHeight(x, z)
    if not S.map then return SEA end
    return max(SEA, hy(rawH(x, z)))
  end

  ---------------------------------------------------------------- 国家的材质、颜色

  -- 每个国家一种材质（纹理都是不显眼的那几种；不用 Grass：会长草叶）
  local NAT_MAT = { MAT.Mud, MAT.Ground, MAT.Slate, MAT.Limestone, MAT.Sandstone, MAT.Concrete, MAT.Salt, MAT.Basalt, MAT.Pavement, MAT.Rock,
    MAT.Snow, MAT.Asphalt, MAT.Cobblestone, MAT.Glacier, MAT.LeafyGrass, MAT.Brick }
  -- 各材质的纹理本身深浅不一：颜色按它补一点（深的纹理调亮）
  local MAT_GAIN = { Mud = 1.25, Ground = 1.12, Slate = 1.3, Limestone = 0.95, Sandstone = 1.0, Concrete = 1.04, Salt = 0.9, Basalt = 1.45, Pavement = 1.0,
    Rock = 1.1, Snow = 0.82, Asphalt = 1.55, Cobblestone = 1.15, Glacier = 0.9, LeafyGrass = 1.1, Brick = 1.05 }
  local EARTH = RGB(122, 114, 98)
  local function natMat(nid) return NAT_MAT[((nid or 1) - 1) % #NAT_MAT + 1] end
  C.gsNatMat = natMat
  local function setColors()
    for nid in pairs(S.nats) do
      local m = natMat(nid)
      local c = C.gsColor(nid):Lerp(EARTH, 0.22)
      local g = MAT_GAIN[m.Name] or 1
      c = Color3.new(min(1, c.R * g), min(1, c.G * g), min(1, c.B * g))
      pcall(function() Terrain:SetMaterialColor(m, c) end)
    end
    pcall(function()
      Terrain:SetMaterialColor(MAT.Sand, RGB(150, 140, 112))
      Terrain.WaterColor = RGB(38, 66, 72)
      Terrain.WaterTransparency = 0.55
      Terrain.WaterReflectance = 0.25
      Terrain.WaterWaveSize = 0.02
      Terrain.WaterWaveSpeed = 2
    end)
  end

  ---------------------------------------------------------------- 地形

  local Y0, NY = 0, 23       -- 0 … 92 格
  local x0w, z0w             -- 地图左上角（世界坐标）
  -- 写一块：格 [ci0, ci1) × [cj0, cj1)（一格 = 2 × 2 个体素列）
  local function writeCells(ci0, cj0, ci1, cj1)
    local m = S.map
    local W = m.W
    local AIR, WAT, SAND = MAT.Air, MAT.Water, MAT.Sand
    local sx, sz = (ci1 - ci0) * 2, (cj1 - cj0) * 2
    local mats, occ = {}, {}
    for x = 1, sx do
      local mx, ox = {}, {}
      mats[x], occ[x] = mx, ox
      for y = 1, NY do mx[y], ox[y] = {}, {} end
    end
    for x = 1, sx do
      local wx = x0w + (ci0 * 2 + x - 1) * 4 + 2
      local ci = ci0 + floor((x - 1) / 2)
      local mx, ox = mats[x], occ[x]
      for z = 1, sz do
        local wz = z0w + (cj0 * 2 + z - 1) * 4 + 2
        local cj = cj0 + floor((z - 1) / 2)
        local k = cj * W + ci + 1
        local land = m.land[k]
        local top
        if land then
          local p = m.prov[k]
          top = natMat(p and S.ctrl[p] or 1)
        else
          top = SAND
        end
        local h = hy(rawH(wx, wz))
        if land and h < SEA + 0.6 then h = SEA + 0.6 end
        for y = 1, NY do
          local yb = Y0 + (y - 1) * 4
          local fill = (h - yb) / 4
          local mm, o
          if fill > 0 then
            mm, o = top, (fill > 1) and 1 or fill
            -- 表层以下用同一种（剖面看不到）
          elseif yb < SEA then
            local wf = (SEA - yb) / 4
            mm, o = WAT, (wf > 1) and 1 or wf
          else
            mm, o = AIR, 0
          end
          mx[y][z] = mm
          ox[y][z] = o
        end
      end
    end
    local region = Region3.new(V(x0w + ci0 * CELL, Y0, z0w + cj0 * CELL), V(x0w + ci1 * CELL, Y0 + NY * 4, z0w + cj1 * CELL))
    local ok, err = pcall(function() Terrain:WriteVoxels(region, 4, mats, occ) end)
    if not ok then C.showError("写大战略地形：" .. tostring(err)) end
  end
  local building = 0
  local function writeAll(progress)
    local m = S.map
    local CH = 32
    local total = math.ceil(m.W / CH) * math.ceil(m.H / CH)
    local done = 0
    local myBuild = building
    for cj = 0, m.H - 1, CH do
      for ci = 0, m.W - 1, CH do
        if C.scene ~= "strat" or myBuild ~= building then return false end
        writeCells(ci, cj, min(m.W, ci + CH), min(m.H, cj + CH))
        done += 1
        if progress then progress(done / total) end
        task.wait()
      end
    end
    return true
  end
  -- 一个省换了控制者：重写它那一块（包围盒）
  local function rewriteProv(p)
    local m = S.map
    local pr = m and m.P[p]
    if not pr then return end
    local i0, j0, i1, j1 = 1e9, 1e9, -1, -1
    for _, k in ipairs(pr.cells) do
      local i, j = m.ij(k)
      if i < i0 then i0 = i end
      if j < j0 then j0 = j end
      if i > i1 then i1 = i end
      if j > j1 then j1 = j end
    end
    writeCells(i0, j0, i1 + 1, j1 + 1)
  end

  ---------------------------------------------------------------- 线（省界、国界、描边）

  -- 边：格 (i, j) 和右边 / 下边那格之间的那条；kind(k1, k2) 决定画不画
  -- 同一条直线上挨着的、高度差不多的边并成一段
  local function buildLines(parent, want, thick, tall, color, tr, lift)
    local m = S.map
    local W, H = m.W, m.H
    local n = 0
    local function seg(xa, za, xb, zb, y)
      local len = max(abs(xb - xa), abs(zb - za))
      local sz = (abs(xb - xa) > abs(zb - za)) and V(len + thick, tall, thick) or V(thick, tall, len + thick)
      local p = part(parent, sz, CF((xa + xb) / 2, y, (za + zb) / 2), color, MAT.SmoothPlastic)
      p.Transparency = tr
      n += 1
    end
    -- 竖的边（格和右边那格之间）：一列一列往下并
    for i = 0, W - 2 do
      local run = nil
      for j = 0, H do
        local on = false
        local y = 0
        if j < H then
          local k1, k2 = j * W + i + 1, j * W + i + 2
          on = want(k1, k2)
          if on then
            local x = x0w + (i + 1) * CELL
            local z = z0w + (j + 0.5) * CELL
            y = C.gsHeight(x, z) + lift
          end
        end
        if run and (not on or abs(y - run.y) > 1.4) then
          seg(run.x, run.z0, run.x, z0w + j * CELL, run.y)
          run = nil
        end
        if on and not run then run = { x = x0w + (i + 1) * CELL, z0 = z0w + j * CELL, y = y } end
        if run and on then run.y = max(run.y, y) end
      end
    end
    -- 横的边（格和下边那格之间）：一行一行往右并
    for j = 0, H - 2 do
      local run = nil
      for i = 0, W do
        local on = false
        local y = 0
        if i < W then
          local k1, k2 = j * W + i + 1, (j + 1) * W + i + 1
          on = want(k1, k2)
          if on then
            local x = x0w + (i + 0.5) * CELL
            local z = z0w + (j + 1) * CELL
            y = C.gsHeight(x, z) + lift
          end
        end
        if run and (not on or abs(y - run.y) > 1.4) then
          seg(run.x0, run.z, x0w + i * CELL, run.z, run.y)
          run = nil
        end
        if on and not run then run = { x0 = x0w + i * CELL, z = z0w + (j + 1) * CELL, y = y } end
        if run and on then run.y = max(run.y, y) end
      end
    end
    return n
  end
  local provLines, natLines
  local function buildProvLines()
    if provLines then provLines:Destroy() end
    provLines = Instance.new("Folder")
    provLines.Name = "ProvLines"
    local m = S.map
    buildLines(provLines, function(k1, k2)
      local p1, p2 = m.prov[k1], m.prov[k2]
      return p1 ~= nil and p2 ~= nil and p1 ~= p2 and S.ctrl[p1] == S.ctrl[p2]
    end, 0.22, 0.2, RGB(30, 30, 28), 0.55, 0.35)
    provLines.Parent = root
  end
  local function buildNatLines()
    if natLines then natLines:Destroy() end
    natLines = Instance.new("Folder")
    natLines.Name = "NatLines"
    local m = S.map
    buildLines(natLines, function(k1, k2)
      local p1, p2 = m.prov[k1], m.prov[k2]
      return p1 ~= nil and p2 ~= nil and S.ctrl[p1] ~= S.ctrl[p2]
    end, 0.7, 0.3, RGB(16, 16, 14), 0.2, 0.45)
    natLines.Parent = root
  end
  -- 描边：一组省的外圈（悬停的省、选中的地区、能盖的地区）
  local outlines = {}
  function C.gsOutline(key, provs, color, tr)
    if outlines[key] then
      outlines[key]:Destroy()
      outlines[key] = nil
    end
    if not provs or #provs == 0 or not S.map then return end
    local set = {}
    for _, p in ipairs(provs) do set[p] = true end
    local m = S.map
    local f = Instance.new("Folder")
    f.Name = "Outline_" .. key
    buildLines(f, function(k1, k2)
      local a, b = set[m.prov[k1] or -1] == true, set[m.prov[k2] or -1] == true
      return a ~= b and (m.land[k1] or m.land[k2]) and true or false
    end, 0.55, 0.35, color or RGB(240, 240, 232), tr or 0.1, 0.6)
    f.Parent = root
    outlines[key] = f
  end

  ---------------------------------------------------------------- 城市、树、名字

  local deco, labels
  local hash2 = C.RM.hash2
  local CITY_COL = { RGB(176, 172, 162), RGB(160, 158, 150), RGB(188, 182, 168), RGB(150, 146, 138), RGB(170, 160, 144) }
  local function city(pr, cat, capital)
    local n = ({ 2, 3, 5, 8, 11 })[cat] or 3
    if capital then n += 4 end
    local cy = C.gsHeight(pr.x, pr.z)
    local seed = pr.id * 31
    -- 一块灰色的城区底
    local base = part(deco, V(6 + n * 1.3, 0.4, 6 + n * 1.3), CF(pr.x, cy + 0.1, pr.z), RGB(120, 118, 112), MAT.Concrete)
    base.Transparency = 0.15
    for b = 1, n do
      local a = b * 2.39996 + hash2(seed, b, 3) * 0.5
      local r = (b == 1) and 0 or (1.6 + sqrt(b) * 1.5)
      local x, z = pr.x + math.cos(a) * r, pr.z + math.sin(a) * r
      local w = 1.6 + hash2(seed, b, 5) * 1.6
      local d = 1.6 + hash2(seed, b, 7) * 1.6
      local h = 1.4 + hash2(seed, b, 9) * (1.2 + cat * 1.1) * ((b <= 3) and 1.6 or 1)
      local col = CITY_COL[floor(hash2(seed, b, 11) * #CITY_COL) + 1]
      local y = C.gsHeight(x, z)
      local blk = part(deco, V(w, h, d), CF(x, y + h / 2, z) * CFrame.Angles(0, a * 0.3, 0), col, MAT.Concrete, nil, true)
      blk.Name = "Bld"
    end
    if capital then
      -- 首都：中间一座高塔 + 塔顶一圈
      local th = 9 + cat * 1.5
      part(deco, V(1.8, th, 1.8), CF(pr.x + 0.4, cy + th / 2, pr.z - 0.4), RGB(196, 192, 184), MAT.Concrete, nil, true)
      part(deco, V(2.6, 0.5, 2.6), CF(pr.x + 0.4, cy + th + 0.25, pr.z - 0.4), RGB(120, 118, 112), MAT.Metal)
    end
  end
  local function label(parent, pos, text, size, maxD, col, name)
    local a = part(parent, V(0.2, 0.2, 0.2), CF(pos), RGB(0, 0, 0))
    a.Transparency = 1
    a.Name = name or "Lbl"
    local bb = Instance.new("BillboardGui")
    bb.Size = UDim2.new(0, 220, 0, size + 8)
    bb.AlwaysOnTop = false
    bb.LightInfluence = 0
    bb.MaxDistance = maxD
    bb.Adornee = a
    bb.Parent = a
    local t = Instance.new("TextLabel")
    t.BackgroundTransparency = 1
    t.Size = UDim2.new(1, 0, 1, 0)
    t.Text = text
    t.TextSize = size
    t.Font = C.Theme.F.cond
    t.TextColor3 = col or C.Theme.C.TEXT
    t.TextStrokeTransparency = 0.35
    t.TextStrokeColor3 = RGB(0, 0, 0)
    t.Parent = bb
    return a, bb, t
  end
  local function tree(parent, x, z, seed, s)
    local y = C.gsHeight(x, z)
    if C.Art and C.Art.treeSpec then
      C.Art.plant(parent, CF(x, y, z), C.Art.treeSpec(seed, s))
    else
      part(parent, V(0.5 * s, 2.2 * s, 0.5 * s), CF(x, y + 1.1 * s, z), RGB(74, 58, 44), MAT.Wood)
      part(parent, V(2.6 * s, 3 * s, 2.6 * s), CF(x, y + 3 * s, z), RGB(66, 88, 52), MAT.Grass, Enum.PartType.Ball)
    end
  end
  local function buildDeco()
    if deco then deco:Destroy() end
    deco = Instance.new("Folder")
    deco.Name = "Deco"
    local m = S.map
    -- 城市（地区首府里够大的）和首都
    for _, st in ipairs(m.S) do
      local pr = m.P[st.capProv]
      if pr.capital or st.cat >= 3 then city(pr, st.cat, pr.capital) end
    end
    -- 林地：每个林地省三丛
    for _, pr in ipairs(m.P) do
      if pr.terrain == "forest" then
        local cells = pr.cells
        for c = 1, 3 do
          local k = cells[floor(hash2(pr.id, c, 41) * #cells) + 1]
          local i, j = m.ij(k)
          local cx, cz = m.cellCenter(i, j)
          for t = 1, 5 do
            local a = hash2(pr.id * 7 + c, t, 43) * 6.283
            local r = hash2(pr.id * 7 + c, t, 45) * 5
            tree(deco, cx + math.cos(a) * r, cz + math.sin(a) * r, pr.id * 100 + c * 10 + t, 1.5 + hash2(pr.id, t, 47) * 0.6)
          end
        end
      end
    end
    deco.Parent = root
  end
  local function buildLabels()
    if labels then labels:Destroy() end
    labels = Instance.new("Folder")
    labels.Name = "Labels"
    local m = S.map
    for _, st in ipairs(m.S) do
      local pr = m.P[st.capProv]
      if pr.capital or st.cat >= 3 then
        local sz = pr.capital and 17 or ((st.cat >= 4) and 14 or 12)
        local maxD = pr.capital and 2600 or ((st.cat >= 4) and 1500 or 950)
        label(labels, V(pr.x, C.gsHeight(pr.x, pr.z) + 9 + st.cat, pr.z - 3), pr.cityName or st.name, sz, maxD, nil, "City")
      end
    end
    labels.Parent = root
  end
  -- 国名：每国控制的格的重心，大字；拉远才显示（GsUI 每帧按镜头远近开关）
  local natLabels = {}
  local function buildNatLabels()
    for _, l in pairs(natLabels) do l.part:Destroy() end
    table.clear(natLabels)
    local m = S.map
    local sum = {}
    for k = 1, m.W * m.H do
      local p = m.prov[k]
      if p then
        local c = S.ctrl[p]
        local s = sum[c]
        if not s then
          s = { x = 0, z = 0, n = 0 }
          sum[c] = s
        end
        local i, j = m.ij(k)
        s.x += i
        s.z += j
        s.n += 1
      end
    end
    for nid, s in pairs(sum) do
      local n = S.nats[nid]
      if n and s.n > 0 then
        local x, z = m.cellCenter(s.x / s.n, s.z / s.n)
        local size = math.clamp(floor(12 + sqrt(s.n) * 0.55), 14, 34)
        local a, bb, t = label(root, V(x, 110, z), n.name, size, 1e5, RGB(236, 232, 222), "NatName")
        bb.Size = UDim2.new(0, 420, 0, size + 10)
        t.Font = C.Theme.F.body
        t.TextTransparency = 0.12
        natLabels[nid] = { part = a, bb = bb }
      end
    end
  end
  C.gsNatLabels = natLabels

  -- 地图外面的海：四块深色平面接到天边（地图里面是地形的水）
  local function buildOcean()
    local m = S.map
    local w, h = m.W * CELL, m.H * CELL
    local cx, cz = m.OX, m.OZ
    local col = RGB(30, 52, 58)
    local E = 9000
    local y = SEA - 0.4
    part(root, V(E, 1, E), CF(cx - w / 2 - E / 2, y, cz), col, MAT.SmoothPlastic).Name = "Ocean"
    part(root, V(E, 1, E), CF(cx + w / 2 + E / 2, y, cz), col, MAT.SmoothPlastic).Name = "Ocean"
    part(root, V(w, 1, E), CF(cx, y, cz - h / 2 - E / 2), col, MAT.SmoothPlastic).Name = "Ocean"
    part(root, V(w, 1, E), CF(cx, y, cz + h / 2 + E / 2), col, MAT.SmoothPlastic).Name = "Ocean"
  end

  ---------------------------------------------------------------- 铺 / 收

  local builtSeed = nil
  local function clear()
    building += 1
    root:ClearAllChildren()
    provLines, natLines, deco, labels = nil, nil, nil, nil
    table.clear(outlines)
    table.clear(natLabels)
    C.gsWorldReady = false
  end
  local function build()
    if not S.map then return end
    clear()
    local myBuild = building
    builtSeed = S.seed
    local m = S.map
    x0w, z0w = m.OX - m.W * CELL / 2, m.OZ - m.H * CELL / 2
    C.stratCam = { x0 = x0w + 40, x1 = x0w + m.W * CELL - 40, z0 = z0w + 40, z1 = z0w + m.H * CELL - 40, minD = 70, maxD = 2100,
      height = function(x, z) return C.gsHeight(x, z) end }
    C.gsLoadFrac = 0
    C.emit("gsLoading", 0)
    setColors()
    local ok = writeAll(function(f)
      C.gsLoadFrac = f * 0.85
      C.emit("gsLoading", C.gsLoadFrac)
    end)
    if not ok or myBuild ~= building then return end
    buildOcean()
    buildProvLines()
    task.wait()
    buildNatLines()
    task.wait()
    buildDeco()
    buildLabels()
    buildNatLabels()
    C.gsLoadFrac = 1
    C.gsWorldReady = true
    C.gsLoading = false
    C.emit("gsLoading", 1)
    C.emit("gsWorldReady")
  end
  C.on("gsInit", function(newMap)
    if C.scene ~= "strat" then return end
    if newMap or builtSeed ~= S.seed or not C.gsWorldReady then
      task.spawn(build)
    else
      -- 同一张图（重发的整份）：颜色、国界重画
      setColors()
      for p in ipairs(S.map.P) do rewriteProv(p) end
      buildNatLines()
      buildNatLabels()
    end
  end)
  C.on("scene", function(s)
    if s == "strat" then
      if S.map and (builtSeed ~= S.seed or not C.gsWorldReady) then task.spawn(build) end
    else
      -- 离开：只收自己的东西（地形由沙盘 / 首都那边清、重写）
      builtSeed = nil
      clear()
    end
  end)
  -- 省换了控制者：重写那一块地形、国界和国名稍后重画（一秒内多次合成一次）
  local natDirty = false
  C.on("gsProvs", function(list)
    if C.scene ~= "strat" or not C.gsWorldReady then return end
    for _, e in ipairs(list) do rewriteProv(e.id) end
    natDirty = true
  end)
  local acc = 0
  C.step("gsWorld", 30, function(dt)
    if C.scene ~= "strat" or not C.gsWorldReady then return end
    acc += dt
    if natDirty and acc > 0.6 then
      acc = 0
      natDirty = false
      buildNatLines()
      buildProvLines()
      buildNatLabels()
    end
    -- 省界：拉近了才显示；国名：拉远了才显示
    local d = C.camDist or 800
    if provLines then
      local show = d < 900
      if provLines:GetAttribute("Shown") ~= show then
        provLines:SetAttribute("Shown", show)
        for _, p in ipairs(provLines:GetChildren()) do p.Transparency = show and 0.55 or 1 end
      end
    end
    for _, l in pairs(natLabels) do l.bb.Enabled = d > 520 end
  end)
end

return GsWorld

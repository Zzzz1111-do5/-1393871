--!optimize 2
-- 大战略（客户端）——地图（第六十九包重做，用户 12-08「画面细节不够好看 ai感重」）：
--   地形：按种子把大陆写成 Roblox 地形（客户端自己写，不走网络），高度放大 1.8 倍；
--     每个国家一种地面材质、颜色是往土色靠过的国色（地形纹理照样看得到）；山顶积雪（雪线带噪声）、低平的海岸是沙滩、
--     河道往下挖、荒漠有沙丘起伏、沼泽里有水洼；被占的省按占领者重写那一块
--   线：格子的边连成折线 → 去掉台阶（DP 简化）→ 磨圆（Chaikin）→ 一段段沿着地面摆：
--     国界（深色细线，两边各一条国色带；交战两国之间是红线 = 战线）、地区界、省界（拉近才显示）；悬停 / 选中 / 能盖的地方描边也一样
--   河（从山里流到海，越往下游越宽，坐在挖低的河谷里）、铁路（连起各地区首府）
--   城市：一簇楼，中间高外面低、坡顶 / 平顶、几栋玻璃高楼、大城市有放射的街道；首都有圆顶议会大厦和广场
--   每个地区：民用厂房、带锯齿顶和烟囱的军工厂（数量跟着建设变）；要塞（混凝土工事）、防空（雷达）
--   林地成片的树（阔叶、针叶）、平原丘陵零星几丛、沼泽低矮的灌丛；城市名（窄体）、国名（字拉开的大字，拉远才显示）
--   远近：拉远了省界、树、厂房收起来（整个文件夹挪走，一次就好）
local GsWorld = {}

function GsWorld.init(C)
  local GM = C.GM
  local S = C.gs
  local Terrain = workspace.Terrain
  local V, CF, RGB = Vector3.new, CFrame.new, Color3.fromRGB
  local MAT = Enum.Material
  local floor, min, max, abs, sqrt, cos, sin = math.floor, math.min, math.max, math.abs, math.sqrt, math.cos, math.sin
  local CELL, SEA = GM.CELL, GM.SEA
  local VEX = 1.8
  local hash2, vnoise = C.RM.hash2, C.RM.vnoise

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
  local function wedge(parent, size, cf, color, mat)
    local w = Instance.new("WedgePart")
    w.Size, w.CFrame, w.Color = size, cf, color
    w.Material = mat or MAT.SmoothPlastic
    w.Anchored, w.CanCollide, w.CanQuery, w.CanTouch = true, false, false, false
    w.CastShadow = true
    w.Parent = parent
    return w
  end

  ---------------------------------------------------------------- 高度

  local hr = {}      -- 每格「画出来」的高度（放大过、河道挖低、沙丘起伏、海岸修圆）
  local coast = {}   -- 每格：陆 = +1、海 = −1 做 5 × 5 模糊以后的值（0 = 岸线；离岸两格以外是 ±1）
  local x0w, z0w = 0, 0
  local KW = { 1, 4, 6, 4, 1 }
  local function prep()
    local m = S.map
    local W, H = m.W, m.H
    x0w, z0w = m.OX - W * CELL / 2, m.OZ - H * CELL / 2
    table.clear(hr)
    table.clear(coast)
    local sg, tmp = {}, {}
    for k = 1, W * H do
      local h = m.h[k]
      if m.land[k] then
        local i, j = m.ij(k)
        local y = SEA + (h - SEA) * VEX
        if m.cls[k] == "desert" then y += (vnoise(i / 2.2, j / 5.3, 77) - 0.5) * 2.6 end
        if m.river[k] then y -= 1.6 end
        hr[k] = max(SEA + 0.5, y)
        sg[k] = 1
      else
        hr[k] = SEA - (SEA - h) * 0.6
        sg[k] = -1
      end
    end
    -- 海岸（第六十九包）：陆 +1、海 −1 做 5 × 5 模糊；离岸两格以内的高度往岸线收——岸线顺着模糊后的零线走（平滑的曲线，
    --   原来是一格一格的台阶），岸边一道浅滩；陆地格的中心总在水面以上、海的格中心总在水面以下（省的面积不丢）
    for j = 0, H - 1 do
      for i = 0, W - 1 do
        local s, w = 0, 0
        for d = -2, 2 do
          local ii = i + d
          if ii >= 0 and ii < W then
            s += sg[j * W + ii + 1] * KW[d + 3]
            w += KW[d + 3]
          end
        end
        tmp[j * W + i + 1] = s / w
      end
    end
    for j = 0, H - 1 do
      for i = 0, W - 1 do
        local s, w = 0, 0
        for d = -2, 2 do
          local jj = j + d
          if jj >= 0 and jj < H then
            s += tmp[jj * W + i + 1] * KW[d + 3]
            w += KW[d + 3]
          end
        end
        local k = j * W + i + 1
        local b = s / w
        coast[k] = b
        if b > -0.995 and b < 0.995 then
          if m.land[k] then
            local t = max(0.12, b)
            local y = SEA + t * 3.2
            hr[k] = y + (hr[k] - y) * t * t
          else
            hr[k] = max(hr[k], SEA + min(-0.12, b) * 3.2)
          end
        end
      end
    end
  end
  local function surfH(x, z)
    local m = S.map
    local W, H = m.W, m.H
    local fx, fz = (x - m.OX) / CELL + W / 2 - 0.5, (z - m.OZ) / CELL + H / 2 - 0.5
    local i0, j0 = floor(fx), floor(fz)
    local tx, tz = fx - i0, fz - j0
    if i0 < 0 then i0, tx = 0, 0 elseif i0 >= W - 1 then i0, tx = W - 2, 1 end
    if j0 < 0 then j0, tz = 0, 0 elseif j0 >= H - 1 then j0, tz = H - 2, 1 end
    local k = j0 * W + i0 + 1
    local a, b, c, d = hr[k], hr[k + 1], hr[k + W], hr[k + W + 1]
    local ab = a + (b - a) * tx
    return ab + ((c + (d - c) * tx) - ab) * tz
  end
  -- 离岸多远（模糊值按格插值：0 = 岸线、1 = 两格以外的内陆）：沙滩按它收边，不出台阶
  local function shoreAt(x, z)
    local m = S.map
    local W, H = m.W, m.H
    local fx, fz = (x - m.OX) / CELL + W / 2 - 0.5, (z - m.OZ) / CELL + H / 2 - 0.5
    local i0, j0 = floor(fx), floor(fz)
    local tx, tz = fx - i0, fz - j0
    if i0 < 0 then i0, tx = 0, 0 elseif i0 >= W - 1 then i0, tx = W - 2, 1 end
    if j0 < 0 then j0, tz = 0, 0 elseif j0 >= H - 1 then j0, tz = H - 2, 1 end
    local k = j0 * W + i0 + 1
    local a, b, c, d = coast[k], coast[k + 1], coast[k + W], coast[k + W + 1]
    local ab = a + (b - a) * tx
    return ab + ((c + (d - c) * tx) - ab) * tz
  end
  -- 地面（海上 = 海面）：部队、城市、线都按它摆
  function C.gsHeight(x, z)
    if not S.map or not hr[1] then return SEA end
    return max(SEA, surfH(x, z))
  end

  ---------------------------------------------------------------- 国家的材质、颜色

  -- 每个国家一种地形材质（材质的颜色是全局的，国家要分得出就得一国一种）。第七十包（用户「ai感太强」）：
  --   原来后面几国用的是混凝土、柏油、铺路砖、砖墙、木板——整个国家铺成停车场、砖墙，一看就假。现在十二种全是天然的，
  --   而且按这个国家的地形挑：林多、湿的用草叶地、泥地，荒漠多的用砂岩、盐碱、石灰岩，山多的用岩石、板岩、玄武岩，剩下的土、碎石（Asphalt 的颗粒像碎石）、
  --   裂岩、冰川。不用 Grass（会长草叶）；沙、雪留给海滩、山顶
  local ALL_MAT = { MAT.LeafyGrass, MAT.Mud, MAT.Ground, MAT.Sandstone, MAT.Salt, MAT.Limestone, MAT.Rock, MAT.Slate, MAT.Basalt, MAT.Asphalt,
    MAT.CrackedLava, MAT.Glacier }
  local MAT_POOL = {
    green = { MAT.LeafyGrass, MAT.Mud, MAT.Ground },
    arid = { MAT.Sandstone, MAT.Salt, MAT.Limestone },
    rock = { MAT.Rock, MAT.Slate, MAT.Basalt },
  }
  -- 纹理本身深浅不一：颜色按它补一点（深的纹理调亮）
  local MAT_GAIN = { Ground = 1.1, LeafyGrass = 1.05, Sandstone = 0.95, Rock = 1.1, Slate = 1.3, Mud = 1.3, Limestone = 0.92, Basalt = 1.45, Salt = 0.86,
    Asphalt = 1.5, Glacier = 0.9, CrackedLava = 1.35 }
  -- 各种地形「本来」的颜色（近看的自然色按这个国家的地形占比混出来：荒漠多的偏沙黄、林多的偏深绿、山多的偏灰）
  local CLS_COL = {
    plains = Vector3.new(112, 118, 76), forest = Vector3.new(80, 98, 62), hills = Vector3.new(118, 110, 80), mountain = Vector3.new(122, 116, 104),
    marsh = Vector3.new(86, 94, 68), desert = Vector3.new(184, 164, 120), urban = Vector3.new(118, 114, 104),
  }
  local natMatOf, natNatural, natPolitical = {}, {}, {}
  local function natMat(nid) return natMatOf[nid or 1] or ALL_MAT[((nid or 1) - 1) % #ALL_MAT + 1] end
  C.gsNatMat = natMat
  -- 开局按各国自己的地形分材质、算自然色和国色（地形占比按地图上开局的国界算；以后打下来的地方用打下它的国家的材质）
  local function assignMats()
    local m = S.map
    table.clear(natMatOf)
    local comp = {}
    for nid in pairs(S.nats) do comp[nid] = { n = 0 } end
    for k = 1, m.W * m.H do
      local p = m.prov[k]
      if p then
        local nid = m.S[m.P[p].state].nation
        local c = comp[nid]
        if c then
          local cls = m.cls[k] or "plains"
          c[cls] = (c[cls] or 0) + 1
          c.n += 1
        end
      end
    end
    local order = {}
    for nid, c in pairs(comp) do
      local n = max(1, c.n)
      local f = function(key) return (c[key] or 0) / n end
      local sc = { green = f("forest") + f("marsh") + f("plains") * 0.45, arid = f("desert") * 1.8, rock = f("mountain") + f("hills") * 0.5 }
      local best = math.max(sc.green, sc.arid, sc.rock)
      order[#order + 1] = { nid = nid, sc = sc, best = best }
      -- 自然色：各地形的颜色按占比混
      local v, wsum = Vector3.zero, 0
      for cls, col in pairs(CLS_COL) do
        local w = f(cls)
        v += col * w
        wsum += w
      end
      v = (wsum > 0) and (v / wsum) or CLS_COL.plains
      natNatural[nid] = Color3.fromRGB(v.X, v.Y, v.Z)
      natPolitical[nid] = C.gsColor(nid):Lerp(natNatural[nid], 0.3)
    end
    -- 特点最突出的国家先挑；挑自己最像的那一类里没被用的，没有就挑别的
    table.sort(order, function(a, b) if a.best ~= b.best then return a.best > b.best end return a.nid < b.nid end)
    local taken = {}
    for _, o in ipairs(order) do
      local kinds = { "green", "arid", "rock" }
      table.sort(kinds, function(a, b) return o.sc[a] > o.sc[b] end)
      local got = nil
      for _, kind in ipairs(kinds) do
        for _, mt in ipairs(MAT_POOL[kind]) do
          if not got and not taken[mt] then got = mt end
        end
      end
      for _, mt in ipairs(ALL_MAT) do
        if not got and not taken[mt] then got = mt end
      end
      got = got or ALL_MAT[((o.nid - 1) % #ALL_MAT) + 1]
      taken[got] = true
      natMatOf[o.nid] = got
    end
  end
  -- 国色的浓淡跟着镜头远近（同这类游戏：拉远了是政区图，拉近了看得见地形本来的样子）：0 = 自然色带一点国色，1 = 国色
  local curTint = -1
  local function tintOf(d) local t = math.clamp(((d or 800) - 450) / 1050, 0, 1) return t * t * (3 - 2 * t) end
  local function natTerrainColor(nid, t)
    local nat, pol = natNatural[nid] or Color3.fromRGB(112, 118, 76), natPolitical[nid] or C.gsColor(nid)
    local c = nat:Lerp(C.gsColor(nid), 0.14):Lerp(pol, t)
    local g = MAT_GAIN[natMat(nid).Name] or 1
    return Color3.new(min(1, c.R * g), min(1, c.G * g), min(1, c.B * g))
  end
  C.gsNatTerrainColor = natTerrainColor
  local function setColors(t)
    t = t or tintOf(C.camDist)
    curTint = t
    C.gsTint = t
    for nid in pairs(S.nats) do
      local m = natMat(nid)
      local c = natTerrainColor(nid, t)
      pcall(function() Terrain:SetMaterialColor(m, c) end)
    end
    pcall(function()
      Terrain:SetMaterialColor(MAT.Sand, RGB(186, 174, 140))
      Terrain:SetMaterialColor(MAT.Snow, RGB(232, 236, 240))
      Terrain.WaterColor = RGB(36, 64, 72)
      Terrain.WaterTransparency = 0.5
      Terrain.WaterReflectance = 0.3
      Terrain.WaterWaveSize = 0.03
      Terrain.WaterWaveSpeed = 3
    end)
  end

  ---------------------------------------------------------------- 地形

  local Y0, NY = 0, 23       -- 0 … 92 格
  local SNOW_Y = SEA + 27.5 * VEX   -- 雪线：最高的百分之三四的山顶
  -- 陆上一点的地面材质：国家的材质；山顶积雪（雪线带一点起伏）、海边的沙滩；沼泽里有水洼（返回第二个值）
  -- 一点的地面归谁（第七十包）：按国界线的弯反着挪回去，再看周围四格的主人、按远近加权——颜色的边是顺的、跟着国界线走
  --   （原来按格子：8 格一个台阶，跟磨圆、弯过的国界线对不上，远看一圈锯齿）
  local function ownerAt(wx, wz)
    local m = S.map
    local W, H = m.W, m.H
    local dx, dz = GM.warp(wx, wz)
    local fx, fz = (wx - dx - x0w) / CELL - 0.5, (wz - dz - z0w) / CELL - 0.5
    local i0, j0 = floor(fx), floor(fz)
    local tx, tz = fx - i0, fz - j0
    local function own(i, j)
      if i < 0 or j < 0 or i >= W or j >= H then return 0 end
      local p = m.prov[j * W + i + 1]
      return p and (S.ctrl[p] or 0) or 0
    end
    local a, b, c, d = own(i0, j0), own(i0 + 1, j0), own(i0, j0 + 1), own(i0 + 1, j0 + 1)
    if a == b and a == c and a == d then return a end
    local wa, wb, wc, wd = (1 - tx) * (1 - tz), tx * (1 - tz), (1 - tx) * tz, tx * tz
    local best, bw = 0, -1
    for q = 1, 4 do
      local o = (q == 1 and a) or (q == 2 and b) or (q == 3 and c) or d
      if o ~= 0 then
        local w = ((a == o) and wa or 0) + ((b == o) and wb or 0) + ((c == o) and wc or 0) + ((d == o) and wd or 0)
        if w > bw or (w == bw and o < best) then best, bw = o, w end
      end
    end
    return best
  end
  local function topAt(wx, wz, k, h)
    local m = S.map
    local p = m.prov[k]
    local own = ownerAt(wx, wz)
    local top = natMat((own ~= 0) and own or (p and S.ctrl[p]) or 1)
    -- 雪线：两层噪声（大块 + 碎边），雪顶的边是参差的、不是一团团的圆斑
    if h > SNOW_Y + (vnoise(wx / 23, wz / 23, 91) - 0.5) * 8 + (vnoise(wx / 6, wz / 6, 97) - 0.5) * 4.5 then
      top = MAT.Snow
    else
      -- 沙滩：顺着岸线一道——离岸越近、地势越低越是沙（按插值的离岸距离和高度，不按格子，内边不出台阶）
      local b = coast[k] < 0.995 and shoreAt(wx, wz) or 1
      if b < 0.9 and h < SEA + 0.3 + (0.9 - b) * 2.2 + (vnoise(wx / 13, wz / 13, 95) - 0.5) * 0.9 then top = MAT.Sand end
    end
    return top, m.cls[k] == "marsh" and vnoise(wx / 7, wz / 7, 93) > 0.78
  end
  -- 一列地面（写体素、预览图共用）：高度、顶上的材质、是不是水洼；海里的格子顶上是沙（露出水面的就是沙洲、浅滩）
  local function column(wx, wz, k)
    local h = surfH(wx, wz)
    if not S.map.land[k] then return h, MAT.Sand, false end
    local top, puddle = topAt(wx, wz, k, h)
    return h, top, puddle
  end
  -- 一点的地面（预览图、测试用）：水面 / 地面高度、材质名、"sea" / "puddle" / "land"、水深
  function C.gsSurface(x, z)
    local m = S.map
    if not m or not hr[1] then return SEA, "Water", "sea", 0 end
    local ci = math.clamp(floor((x - x0w) / CELL), 0, m.W - 1)
    local cj = math.clamp(floor((z - z0w) / CELL), 0, m.H - 1)
    local h, top, puddle = column(x, z, cj * m.W + ci + 1)
    if h < SEA then return SEA, "Water", "sea", SEA - h end
    if puddle then return h, "Water", "puddle", 0.3 end
    return h, top.Name, "land", 0
  end
  -- 写一块：格 [ci0, ci1) × [cj0, cj1)（一格 = 2 × 2 个体素列）
  local function writeCells(ci0, cj0, ci1, cj1)
    local m = S.map
    local W = m.W
    local AIR, WAT = MAT.Air, MAT.Water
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
        local h, top, puddle = column(wx, wz, cj * W + ci + 1)
        for y = 1, NY do
          local yb = Y0 + (y - 1) * 4
          local fill = (h - yb) / 4
          local mm, o
          if fill > 0 then
            mm, o = top, (fill > 1) and 1 or fill
            -- 沼泽的水洼：最上面那一层薄的换成水（水面和地面齐平）
            if puddle and fill < 1 then mm = WAT end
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
    -- 边上的地面看周围格子、还按国界线的弯挪过：往外多写两格
    writeCells(max(0, i0 - 2), max(0, j0 - 2), min(m.W, i1 + 3), min(m.H, j1 + 3))
  end

  ---------------------------------------------------------------- 折线：格边连成链 → DP 去台阶 → Chaikin 磨圆 → 沿地面摆成一段段

  -- key(k) 给每格一个「区」（0 = 海 / 不算）；相邻两格的区不同、want(a, b, k1, k2) 为真的格边收进来；
  --   同一对区之间的边首尾相连成链。返回 { { pts = { {x, z} … }, a = , b = , k1 = , k2 = } … }
  local function chains(key, want, bb)
    local m = S.map
    local W, H = m.W, m.H
    local VW = W + 1
    local i0, j0, i1, j1 = 0, 0, W - 1, H - 1
    if bb then i0, j0, i1, j1 = max(0, bb[1]), max(0, bb[2]), min(W - 1, bb[3]), min(H - 1, bb[4]) end
    local ev, at = {}, {}
    local function add(v1, v2, a, b, k1, k2)
      local lo, hi = (a < b) and a or b, (a < b) and b or a
      ev[#ev + 1] = { v1, v2, lo * 100003 + hi, a, b, k1, k2 }
      local id = #ev
      local l1 = at[v1]
      if not l1 then
        l1 = {}
        at[v1] = l1
      end
      l1[#l1 + 1] = id
      local l2 = at[v2]
      if not l2 then
        l2 = {}
        at[v2] = l2
      end
      l2[#l2 + 1] = id
    end
    for j = j0, j1 do
      for i = i0, i1 do
        local k = j * W + i + 1
        local a = key(k)
        if i < W - 1 then
          local b = key(k + 1)
          if a ~= b and want(a, b, k, k + 1) then add(j * VW + i + 2, (j + 1) * VW + i + 2, a, b, k, k + 1) end
        end
        if j < H - 1 then
          local b = key(k + W)
          if a ~= b and want(a, b, k, k + W) then add((j + 1) * VW + i + 1, (j + 1) * VW + i + 2, a, b, k, k + W) end
        end
      end
    end
    local used = {}
    local out = {}
    for id, e in ipairs(ev) do
      if not used[id] then
        used[id] = true
        local head, tail = { e[1] }, { e[2] }   -- head 倒着长，tail 正着长
        for side = 1, 2 do
          local seq = (side == 1) and tail or head
          while true do
            local v = seq[#seq]
            local nxt = nil
            for _, id2 in ipairs(at[v]) do
              if not used[id2] and ev[id2][3] == e[3] then
                nxt = id2
                break
              end
            end
            if not nxt then break end
            used[nxt] = true
            local e2 = ev[nxt]
            seq[#seq + 1] = (e2[1] == v) and e2[2] or e2[1]
          end
        end
        local verts = {}
        for i = #head, 1, -1 do verts[#verts + 1] = head[i] end
        for i = 1, #tail do verts[#verts + 1] = tail[i] end
        local pts = {}
        for i, v in ipairs(verts) do
          local gi, gj = (v - 1) % VW, floor((v - 1) / VW)
          pts[i] = { x0w + gi * CELL, z0w + gj * CELL }
        end
        out[#out + 1] = { pts = pts, verts = verts, a = e[4], b = e[5], k1 = e[6], k2 = e[7], pk = e[3] }
      end
    end
    return out
  end
  -- Douglas–Peucker：离首尾连线不到 tol 的点去掉（台阶变成斜线）
  local function dp(pts, tol)
    local n = #pts
    if n <= 2 then return pts end
    local keep = { [1] = true, [n] = true }
    local stack = { { 1, n } }
    while #stack > 0 do
      local seg = table.remove(stack)
      local a, b = seg[1], seg[2]
      local ax, az = pts[a][1], pts[a][2]
      local dx, dz = pts[b][1] - ax, pts[b][2] - az
      local L = sqrt(dx * dx + dz * dz)
      local best, bi = -1, nil
      for i = a + 1, b - 1 do
        local px, pz = pts[i][1] - ax, pts[i][2] - az
        local d = (L < 1e-6) and sqrt(px * px + pz * pz) or abs(px * dz - pz * dx) / L
        if d > best then best, bi = d, i end
      end
      if bi and best > tol then
        keep[bi] = true
        stack[#stack + 1] = { a, bi }
        stack[#stack + 1] = { bi, b }
      end
    end
    local out = {}
    for i = 1, n do if keep[i] then out[#out + 1] = pts[i] end end
    return out
  end
  -- Chaikin：每段切掉两个角（首尾不动）
  local function chaikin(pts, iters)
    for _ = 1, iters do
      if #pts < 3 then return pts end
      local out = { pts[1] }
      for i = 1, #pts - 1 do
        local a, b = pts[i], pts[i + 1]
        if i > 1 then out[#out + 1] = { a[1] * 0.75 + b[1] * 0.25, a[2] * 0.75 + b[2] * 0.25 } end
        if i < #pts - 1 then out[#out + 1] = { a[1] * 0.25 + b[1] * 0.75, a[2] * 0.25 + b[2] * 0.75 } end
      end
      out[#out + 1] = pts[#pts]
      pts = out
    end
    return pts
  end
  -- 边界的「自然弯曲」（第七十包，用户「ai感太强」：省是按格子长出来的，抽稀以后边是一段段直线，整张图像泰森多边形——一看就是程序生成的）。
  --   线先加密到每段不超过 seg 格，再按位置的二维噪声把每个点挪一点（弯的长度约 40 格、最多挪约 3.5 格）：同一个位置挪得一样，
  --   省界、地区界、国界、描边重合的地方还是重合；格子本身（谁的地）不动
  local function wig(pts, seg)
    local out = {}
    for i = 1, #pts do
      local a = pts[i]
      if i > 1 then
        local p0 = pts[i - 1]
        local dx, dz = a[1] - p0[1], a[2] - p0[2]
        local n = floor(sqrt(dx * dx + dz * dz) / seg)
        for q = 1, n do
          local f = q / (n + 1)
          out[#out + 1] = { p0[1] + dx * f, p0[2] + dz * f }
        end
      end
      out[#out + 1] = { a[1], a[2] }
    end
    for _, p in ipairs(out) do
      local dx, dz = GM.warp(p[1], p[2])
      p[1], p[2] = p[1] + dx, p[2] + dz
    end
    return out
  end
  -- 往左（顺着走的方向看）平移 off
  local function offsetLine(pts, off)
    local out = {}
    local n = #pts
    for i = 1, n do
      local a, b = pts[max(1, i - 1)], pts[min(n, i + 1)]
      local dx, dz = b[1] - a[1], b[2] - a[2]
      local L = sqrt(dx * dx + dz * dz)
      if L < 1e-6 then L = 1 end
      out[i] = { pts[i][1] - dz / L * off, pts[i][2] + dx / L * off }
    end
    return out
  end
  -- 沿着地面一段段摆；widthAt(t)（t = 0～1 沿线的位置）给宽度（河从上游到下游变宽）
  local function emit(parent, pts, width, tall, color, tr, lift, mat, widthAt, reflect)
    local n = 0
    local prev = nil
    local total = #pts
    for i = 1, total do
      local x, z = pts[i][1], pts[i][2]
      local p3 = V(x, C.gsHeight(x, z) + lift, z)
      if prev then
        local d = p3 - prev
        local len = d.Magnitude
        if len > 0.05 then
          local w = widthAt and widthAt((i - 1.5) / max(1, total - 1)) or width
          local mid = (p3 + prev) / 2
          local s = part(parent, V(w, tall, len + w * 0.9), CFrame.lookAt(mid, p3), color, mat)
          s.Transparency = tr
          if reflect then s.Reflectance = reflect end
          n += 1
        end
      end
      prev = p3
    end
    return n
  end
  -- 虚线：隔一段画一段（省界：同这类地图，省界是淡的虚线、地区界和国界才是实线）
  local function emitDashed(parent, pts, width, tall, color, tr, lift)
    local n = 0
    for i = 2, #pts, 2 do
      n += emit(parent, { pts[i - 1], pts[i] }, width, tall, color, tr, lift)
    end
    return n
  end

  ---------------------------------------------------------------- 线：省界、地区界（固定）、国界（跟着控制者变）、描边

  local lineF, natF, riverF, railF, decoF, indF, fortF, labelF
  local function provKey(k) return S.map.prov[k] or 0 end
  local function buildStaticLines()
    local m = S.map
    if lineF then lineF:Destroy() end
    lineF = Instance.new("Folder")
    lineF.Name = "ProvLines"
    local stateOf = function(p) return m.P[p].state end
    -- 省界：同一个地区里的；地区界：两个地区之间的（国界另画、压在上面）
    for _, c in ipairs(chains(provKey, function(a, b) return a ~= 0 and b ~= 0 and stateOf(a) == stateOf(b) end)) do
      emitDashed(lineF, wig(chaikin(dp(c.pts, 5), 1), 10), 0.22, 0.16, RGB(40, 38, 34), 0.68, 0.32)
    end
    for _, c in ipairs(chains(provKey, function(a, b) return a ~= 0 and b ~= 0 and stateOf(a) ~= stateOf(b) end)) do
      emit(lineF, wig(chaikin(dp(c.pts, 5), 1), 13), 0.3, 0.2, RGB(36, 34, 30), 0.52, 0.38)
    end
    lineF.Parent = root
  end
  -- 国界：每条链一个文件夹，按「两国 + 交战 + 顶点」记着；重画时没变的留着，只换变了的
  local natChains = {}
  local function natKey(k)
    local p = S.map.prov[k]
    return p and S.ctrl[p] or 0
  end
  local function buildNatLines()
    if not natF then
      natF = Instance.new("Folder")
      natF.Name = "NatLines"
      natF.Parent = root
    end
    local list = chains(natKey, function(a, b) return a ~= 0 and b ~= 0 end)
    local want = {}
    for _, c in ipairs(list) do
      local war = C.gsAtWar(c.a, c.b)
      local sig = c.pk .. (war and "w" or "p") .. ":" .. table.concat(c.verts, ",")
      want[sig] = c
      c.war = war
    end
    for sig, f in pairs(natChains) do
      if not want[sig] then
        f:Destroy()
        natChains[sig] = nil
      end
    end
    for sig, c in pairs(want) do
      if not natChains[sig] then
        local f = Instance.new("Folder")
        f.Name = "Chain"
        local pts = wig(chaikin(dp(c.pts, 5), 1), 12)
        -- 哪边是哪国：链中间那一段的中点往左偏 3 格，看落在谁的格里
        local i = max(1, floor(#pts / 2))
        local pa, pb = pts[i], pts[min(#pts, i + 1)]
        local dx, dz = pb[1] - pa[1], pb[2] - pa[2]
        local L = sqrt(dx * dx + dz * dz)
        if L < 1e-6 then L = 1 end
        local px, pz = (pa[1] + pb[1]) / 2 - dz / L * 3, (pa[2] + pb[2]) / 2 + dx / L * 3
        local leftNat = c.a
        local pp = C.gsProvAt(px, pz)
        if pp and S.ctrl[pp] == c.b then leftNat = c.b end
        local rightNat = (leftNat == c.a) and c.b or c.a
        local lc = C.gsColor(leftNat):Lerp(RGB(214, 210, 198), 0.16)
        local rc = C.gsColor(rightNat):Lerp(RGB(214, 210, 198), 0.16)
        -- 两边各一道国色带（拉近了地面是自然色，谁的地靠这道带子认）+ 中间一条深线（交战是红线）
        emit(f, offsetLine(pts, 1.5), 1.9, 0.22, lc, 0.3, 0.46)
        emit(f, offsetLine(pts, -1.5), 1.9, 0.22, rc, 0.3, 0.46)
        if c.war then
          emit(f, pts, 0.8, 0.32, RGB(196, 64, 50), 0.05, 0.56)
        else
          emit(f, pts, 0.55, 0.3, RGB(24, 22, 20), 0.1, 0.56)
        end
        f.Parent = natF
        natChains[sig] = f
      end
    end
  end
  -- 描边：一组省的外圈（悬停、选中、能盖的地方）
  local outlines = {}
  function C.gsOutline(key, provs, color, tr)
    if outlines[key] then
      outlines[key]:Destroy()
      outlines[key] = nil
    end
    if not provs or #provs == 0 or not S.map or not hr[1] then return end
    local set = {}
    local m = S.map
    local bb = { 1e9, 1e9, -1, -1 }
    for _, p in ipairs(provs) do
      set[p] = true
      for _, k in ipairs(m.P[p].cells) do
        local i, j = m.ij(k)
        bb[1], bb[2], bb[3], bb[4] = min(bb[1], i - 1), min(bb[2], j - 1), max(bb[3], i + 1), max(bb[4], j + 1)
      end
    end
    local f = Instance.new("Folder")
    f.Name = "Outline_" .. key
    for _, c in ipairs(chains(function(k) return set[m.prov[k] or -1] and 1 or 0 end, function() return true end, bb)) do
      emit(f, wig(chaikin(dp(c.pts, 2.6), 2), 6), 0.55, 0.3, color or RGB(240, 240, 232), tr or 0.1, 0.7)
    end
    f.Parent = root
    outlines[key] = f
  end

  ---------------------------------------------------------------- 河、铁路

  local RIVER_COL = RGB(62, 96, 108)
  local function buildRivers()
    local m = S.map
    if riverF then riverF:Destroy() end
    riverF = Instance.new("Folder")
    riverF.Name = "Rivers"
    for _, rv in ipairs(m.rivers or {}) do
      local pts = {}
      for _, k in ipairs(rv.cells) do
        local i, j = m.ij(k)
        local x, z = m.cellCenter(i, j)
        pts[#pts + 1] = { x, z }
      end
      local endK = rv.join or rv.mouth
      if endK then
        local i, j = m.ij(endK)
        local x, z = m.cellCenter(i, j)
        if rv.mouth then
          local l = pts[#pts]
          pts[#pts + 1] = { (l[1] + x) / 2, (l[2] + z) / 2 }
        else
          pts[#pts + 1] = { x, z }
        end
      end
      local last = rv.cells[#rv.cells]
      local flow = (m.river[last] or 1)
      local w0, w1 = 1.1, min(4.6, 1.6 + 0.55 * flow)
      -- 第七十包：原来顺着格子走、拐直角（像水渠）——先抽掉台阶、磨圆两遍，再按国界那套弯法挪一挪（河道是弯的）
      emit(riverF, wig(chaikin(dp(pts, 6), 2), 6), w0, 0.18, RIVER_COL, 0, 0.22, MAT.SmoothPlastic, function(t)
        return w0 + (w1 - w0) * math.clamp(t, 0, 1)
      end, 0.12)
    end
    riverF.Parent = root
  end
  local function buildRails()
    local m = S.map
    if railF then railF:Destroy() end
    railF = Instance.new("Folder")
    railF.Name = "Rails"
    -- 连成线：度数为 2 的省接着走
    local adj = {}
    for _, e in ipairs(m.rails or {}) do
      adj[e[1]] = adj[e[1]] or {}
      adj[e[2]] = adj[e[2]] or {}
      table.insert(adj[e[1]], e[2])
      table.insert(adj[e[2]], e[1])
    end
    local used = {}
    local function ekey(a, b) return min(a, b) * 10000 + max(a, b) end
    local function walk(a, b)
      local seq = { a, b }
      used[ekey(a, b)] = true
      while #(adj[b] or {}) == 2 do
        local nxt = nil
        for _, c in ipairs(adj[b]) do if not used[ekey(b, c)] then nxt = c end end
        if not nxt then break end
        used[ekey(b, nxt)] = true
        a, b = b, nxt
        seq[#seq + 1] = b
      end
      return seq
    end
    local lines = {}
    for _, e in ipairs(m.rails or {}) do
      if not used[ekey(e[1], e[2])] then
        -- 从链的一头开始走（不在中间切开）
        local a, b = e[1], e[2]
        local seq = walk(a, b)
        -- 往另一头也走
        if #(adj[a] or {}) == 2 then
          local other = nil
          for _, c in ipairs(adj[a]) do if c ~= b and not used[ekey(a, c)] then other = c end end
          if other then
            local back = walk(a, other)
            local merged = {}
            for i = #back, 2, -1 do merged[#merged + 1] = back[i] end
            for _, p in ipairs(seq) do merged[#merged + 1] = p end
            seq = merged
          end
        end
        lines[#lines + 1] = seq
      end
    end
    for _, seq in ipairs(lines) do
      -- 每 24 格取一个点（跟着地面起伏）
      local pts = {}
      for i = 1, #seq - 1 do
        local a, b = m.P[seq[i]], m.P[seq[i + 1]]
        local d = sqrt((b.x - a.x) ^ 2 + (b.z - a.z) ^ 2)
        local n = max(1, floor(d / 24))
        for s = 0, n - 1 do
          local t = s / n
          pts[#pts + 1] = { a.x + (b.x - a.x) * t, a.z + (b.z - a.z) * t }
        end
      end
      local lp = m.P[seq[#seq]]
      pts[#pts + 1] = { lp.x, lp.z }
      -- 第七十包：原来是省中心到省中心的直线（看着像网络图）——磨圆两遍再按位置弯一点，像顺着地势修的线
      emit(railF, wig(chaikin(pts, 1), 16), 0.45, 0.2, RGB(78, 72, 64), 0.25, 0.42)
    end
    railF.Parent = root
  end

  ---------------------------------------------------------------- 城市、工业、要塞、防空、树

  local WALL = { RGB(196, 190, 178), RGB(176, 170, 158), RGB(204, 196, 180), RGB(160, 156, 148), RGB(188, 176, 156), RGB(170, 162, 150) }
  local ROOF = { RGB(138, 82, 66), RGB(112, 72, 60), RGB(92, 90, 88), RGB(124, 96, 80) }
  local GLASS = RGB(96, 110, 120)
  local function city(pr, cat, capital)
    local cx, cz = pr.x, pr.z
    local seed = pr.id * 31
    local n = ({ 3, 5, 8, 12, 16 })[cat] + (capital and 6 or 0)
    local R = 3 + sqrt(n) * 1.9
    -- 大城市：放射的街道 + 一圈环路
    if cat >= 4 or capital then
      local cy = C.gsHeight(cx, cz)
      for s = 1, 6 do
        local a = s / 6 * 6.283 + hash2(seed, s, 3) * 0.4
        local ex, ez = cx + cos(a) * R * 0.95, cz + sin(a) * R * 0.95
        local mx, mz = (cx + ex) / 2, (cz + ez) / 2
        local y = max(cy, C.gsHeight(ex, ez), C.gsHeight(mx, mz)) + 0.12
        -- 街道：短、淡（原来伸出城外，远看一个个米字）
        part(decoF, V(0.4, 0.1, R * 0.95), CFrame.lookAt(V(mx, y, mz), V(ex, y, ez)), RGB(96, 92, 86), MAT.SmoothPlastic)
      end
    end
    for b = 1, n do
      local a = b * 2.39996 + hash2(seed, b, 5) * 0.6
      local r = sqrt(b / n) * R
      local x, z = cx + cos(a) * r, cz + sin(a) * r
      local tall = 1 - r / R
      local w = 1.4 + hash2(seed, b, 7) * 1.3
      local d = 1.4 + hash2(seed, b, 9) * 1.3
      local h = 1.1 + (0.4 + tall * tall) * (0.8 + cat * 1.05) * (0.6 + 0.8 * hash2(seed, b, 11))
      local y = C.gsHeight(x, z)
      local rot = CFrame.Angles(0, floor(hash2(seed, b, 13) * 4) * 1.5708 + (cat >= 3 and 0 or a), 0)
      local base = CF(x, y, z) * rot
      if h > 6.5 then
        -- 玻璃高楼：楼身 + 顶上一圈
        part(decoF, V(w * 0.8, h, d * 0.8), base * CF(0, h / 2, 0), GLASS, MAT.Glass, nil, true).Name = "Bld"
        part(decoF, V(w * 0.9, 0.35, d * 0.9), base * CF(0, h + 0.17, 0), RGB(70, 72, 74), MAT.SmoothPlastic)
      else
        local col = WALL[floor(hash2(seed, b, 15) * #WALL) + 1]
        part(decoF, V(w, h, d), base * CF(0, h / 2, 0), col, (h < 3.2) and MAT.Plaster or MAT.Concrete, nil, true).Name = "Bld"
        if h < 3.2 then
          -- 坡顶：两块楔子对拼
          local ri = floor(hash2(seed, b, 17) * #ROOF) + 1
          local rc = ROOF[ri]
          local rm = (ri <= 2) and MAT.ClayRoofTiles or MAT.RoofShingles
          local rh = 0.9 + w * 0.18
          -- 楔子的高边在它自己的 +Z：左半块转到朝 +X（屋脊在中间）、右半块朝 −X
          wedge(decoF, V(d, rh, w / 2), base * CF(-w / 4, h + rh / 2, 0) * CFrame.Angles(0, 1.5708, 0), rc, rm)
          wedge(decoF, V(d, rh, w / 2), base * CF(w / 4, h + rh / 2, 0) * CFrame.Angles(0, -1.5708, 0), rc, rm)
        else
          -- 平顶：深一点的顶板 + 小机房
          part(decoF, V(w + 0.12, 0.22, d + 0.12), base * CF(0, h + 0.11, 0), RGB(96, 94, 90), MAT.Concrete)
          if hash2(seed, b, 19) < 0.5 then part(decoF, V(w * 0.3, 0.5, d * 0.3), base * CF(w * 0.15, h + 0.47, 0), RGB(140, 138, 132), MAT.Concrete) end
        end
      end
    end
    if capital then
      -- 圆顶议会大厦 + 广场
      local y = C.gsHeight(cx, cz + R + 2.5)
      local px, pz = cx, cz + R + 2.5
      part(decoF, V(7.5, 0.2, 6), CF(px, y + 0.1, pz), RGB(176, 170, 160), MAT.Slate)
      part(decoF, V(5.4, 2.2, 3), CF(px, y + 1.2, pz - 0.6), RGB(214, 208, 196), MAT.Marble, nil, true)
      part(decoF, V(1.6, 2.2, 2.2), CF(px, y + 2.9, pz - 0.6) * CFrame.Angles(0, 0, 1.5708), RGB(214, 208, 196), MAT.Marble, Enum.PartType.Cylinder)
      part(decoF, V(2.3, 2.3, 2.3), CF(px, y + 3.7, pz - 0.6), RGB(120, 146, 136), MAT.Metal, Enum.PartType.Ball, true)
      part(decoF, V(0.18, 1.6, 0.18), CF(px + 2.2, y + 1.0, pz + 2), RGB(80, 80, 82), MAT.Metal)
    end
  end
  -- 地区的工业：首府旁边一片（民用厂房：浅色平顶的长条；军工厂：深色、锯齿顶、烟囱）；数量 = 工厂数 / 3（最多四座）
  local indParts = {}
  local function industry(sid)
    local m = S.map
    if indParts[sid] then
      indParts[sid]:Destroy()
      indParts[sid] = nil
    end
    local st = m.S[sid]
    local dyn = S.stl[sid]
    if not st or not dyn or not indF then return end
    local pr = m.P[st.capProv]
    local f = Instance.new("Folder")
    f.Name = "Ind" .. sid
    -- 找一块陆地：从城的东南边开始转一圈
    local ax, az = pr.x + 13, pr.z + 9
    for t = 0, 7 do
      local a = 0.6 + t * 0.785
      local x, z = pr.x + cos(a) * 14, pr.z + sin(a) * 14
      local p = C.gsProvAt(x, z)
      if p and S.map.P[p].state == sid then
        ax, az = x, z
        break
      end
    end
    local nCiv = min(3, math.ceil((dyn.civ or 0) / 4))
    local nMil = min(3, math.ceil((dyn.mil or 0) / 4))
    local i = 0
    local function slot()
      local col, row = i % 3, floor(i / 3)
      i += 1
      local x, z = ax + (col - 1) * 3.4, az + row * 3.2
      return x, C.gsHeight(x, z), z
    end
    for _ = 1, nCiv do
      local x, y, z = slot()
      part(f, V(2.8, 1.0, 1.8), CF(x, y + 0.5, z), RGB(186, 182, 172), MAT.Concrete, nil, true)
      part(f, V(2.9, 0.16, 1.9), CF(x, y + 1.08, z), RGB(120, 124, 126), MAT.Metal)
    end
    for c = 1, nMil do
      local x, y, z = slot()
      part(f, V(2.8, 1.2, 1.9), CF(x, y + 0.6, z), RGB(118, 116, 108), MAT.Concrete, nil, true)
      -- 锯齿顶：两块楔子
      for s = -1, 1, 2 do
        wedge(f, V(1.9, 0.6, 1.4), CF(x + s * 0.7, y + 1.5, z) * CFrame.Angles(0, 1.5708, 0), RGB(82, 86, 88), MAT.Metal)
      end
      if c % 2 == 1 then
        local ch = part(f, V(2.6, 0.45, 0.45), CF(x + 1.1, y + 1.9, z + 0.6) * CFrame.Angles(0, 0, 1.5708), RGB(132, 116, 102), MAT.Brick, Enum.PartType.Cylinder)
        ch.CastShadow = true
      end
    end
    -- 防空：雷达
    if (dyn.aa or 0) > 0 then
      local x, y, z = slot()
      part(f, V(0.3, 1.8, 0.3), CF(x, y + 0.9, z), RGB(96, 98, 96), MAT.Metal)
      part(f, V(0.2, 1.8, 1.8), CF(x, y + 2.0, z) * CFrame.Angles(0, 0, 0.5), RGB(196, 198, 196), MAT.Metal, Enum.PartType.Cylinder)
    end
    f.Parent = indF
    indParts[sid] = f
  end
  -- 要塞：省中心一圈混凝土工事（级数越高越多）
  local fortParts = {}
  local function fort(p)
    if fortParts[p] then
      fortParts[p]:Destroy()
      fortParts[p] = nil
    end
    local lv = S.forts[p] or 0
    if lv <= 0 or not fortF then return end
    local pr = S.map.P[p]
    local f = Instance.new("Folder")
    f.Name = "Fort" .. p
    for i = 1, lv * 2 do
      local a = i / (lv * 2) * 6.283
      local x, z = pr.x + cos(a) * 8, pr.z + sin(a) * 8
      local y = C.gsHeight(x, z)
      part(f, V(1.6, 0.7, 1.1), CF(x, y + 0.3, z) * CFrame.Angles(0, -a, 0), RGB(150, 148, 140), MAT.Concrete, nil, true)
    end
    f.Parent = fortF
    fortParts[p] = f
  end
  -- 树：阔叶（扁一点的团）、针叶（瘦高的椭球）；一丛几棵挨着
  local GREEN = { RGB(64, 88, 52), RGB(76, 98, 58), RGB(58, 80, 50), RGB(88, 104, 62), RGB(70, 92, 60) }
  local PINE = { RGB(44, 66, 50), RGB(50, 72, 54), RGB(40, 60, 46) }
  local function clump(cx, cz, n, seed, conifer, spread, scale)
    for t = 1, n do
      local a = hash2(seed, t, 41) * 6.283
      local r = sqrt(hash2(seed, t, 43)) * spread
      local x, z = cx + cos(a) * r, cz + sin(a) * r
      local y = surfH(x, z)
      local s = scale * (0.75 + hash2(seed, t, 45) * 0.6)
      local pine = conifer or (hash2(seed, t, 47) < 0.2)
      if y < SEA + 0.6 then
        -- 岸边、水里不长树
      elseif pine then
        local c = PINE[floor(hash2(seed, t, 49) * #PINE) + 1]
        part(decoF, V(1.4 * s, 3.4 * s, 1.4 * s), CF(x, y + 1.5 * s, z), c, MAT.Grass, Enum.PartType.Ball, true)
      else
        local c = GREEN[floor(hash2(seed, t, 49) * #GREEN) + 1]
        part(decoF, V(2.6 * s, 2.0 * s, 2.6 * s), CF(x, y + 1.15 * s, z), c, MAT.Grass, Enum.PartType.Ball, true)
      end
    end
  end
  local function buildDeco()
    local m = S.map
    if decoF then decoF:Destroy() end
    decoF = Instance.new("Folder")
    decoF.Name = "Deco"
    for _, st in ipairs(m.S) do
      local pr = m.P[st.capProv]
      if pr.capital or st.cat >= 3 then city(pr, st.cat, pr.capital) end
    end
    for _, pr in ipairs(m.P) do
      local cells = pr.cells
      local function cellXZ(t)
        local k = cells[floor(hash2(pr.id, t, 51) * #cells) + 1]
        if m.river[k] then return nil end
        local i, j = m.ij(k)
        return m.cellCenter(i, j)
      end
      local t = pr.terrain
      if t == "forest" then
        for c = 1, 4 do
          local x, z = cellXZ(c)
          if x then clump(x, z, 6, pr.id * 10 + c, false, 5, 1.3) end
        end
      elseif t == "hills" or t == "mountain" then
        if hash2(pr.id, 1, 53) < 0.45 then
          local x, z = cellXZ(1)
          if x then clump(x, z, 4, pr.id * 10 + 1, true, 4, 1.15) end
        end
      elseif t == "plains" then
        if hash2(pr.id, 1, 55) < 0.35 then
          local x, z = cellXZ(2)
          if x then clump(x, z, 3, pr.id * 10 + 2, false, 3, 1.1) end
        end
      elseif t == "marsh" then
        for c = 1, 2 do
          local x, z = cellXZ(c + 3)
          if x then clump(x, z, 3, pr.id * 10 + 4 + c, false, 4, 0.7) end
        end
      end
    end
    decoF.Parent = root
  end
  local function buildIndustry()
    if indF then indF:Destroy() end
    table.clear(indParts)
    indF = Instance.new("Folder")
    indF.Name = "Industry"
    indF.Parent = root
    for _, st in ipairs(S.map.S) do industry(st.id) end
    if fortF then fortF:Destroy() end
    table.clear(fortParts)
    fortF = Instance.new("Folder")
    fortF.Name = "Forts"
    fortF.Parent = root
    for p in pairs(S.forts) do fort(p) end
  end

  ---------------------------------------------------------------- 名字

  local function label(parent, pos, text, size, maxD, col, name, font)
    local a = part(parent, V(0.2, 0.2, 0.2), CF(pos), RGB(0, 0, 0))
    a.Transparency = 1
    a.Name = name or "Lbl"
    local bb = Instance.new("BillboardGui")
    bb.Size = UDim2.new(0, 260, 0, size + 8)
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
    t.Font = font or C.Theme.F.cond
    t.TextColor3 = col or RGB(232, 228, 216)
    t.TextStrokeTransparency = 0.45
    t.TextStrokeColor3 = RGB(16, 16, 14)
    t.Parent = bb
    return a, bb, t
  end
  local function spaced(s)
    local out = {}
    for _, c in utf8.codes(s) do out[#out + 1] = utf8.char(c) end
    return table.concat(out, " ")
  end
  local function buildLabels()
    if labelF then labelF:Destroy() end
    labelF = Instance.new("Folder")
    labelF.Name = "Labels"
    local m = S.map
    for _, st in ipairs(m.S) do
      local pr = m.P[st.capProv]
      if pr.capital or st.cat >= 3 then
        local sz = pr.capital and 16 or ((st.cat >= 4) and 14 or 12)
        local maxD = pr.capital and 2600 or ((st.cat >= 4) and 1500 or 950)
        local R = 3 + sqrt(({ 3, 5, 8, 12, 16 })[st.cat] + (pr.capital and 6 or 0)) * 1.9
        label(labelF, V(pr.x, C.gsHeight(pr.x, pr.z) + 7 + st.cat * 1.2, pr.z - R - 1), pr.cityName or st.name, sz, maxD, nil, "City")
      end
    end
    labelF.Parent = root
  end
  -- 国名：每国控制的格的重心；字拉开；拉远才显示（每帧按镜头远近开关）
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
        local size = math.clamp(floor(12 + sqrt(s.n) * 0.5), 14, 30)
        local a, bb, t = label(root, V(x, 112, z), spaced(n.name), size, 1e5, RGB(240, 236, 226), "NatName", C.Theme.F.body)
        bb.Size = UDim2.new(0, 520, 0, size + 10)
        t.TextTransparency = 0.1
        t.TextStrokeTransparency = 0.6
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
    lineF, natF, riverF, railF, decoF, indF, fortF, labelF = nil, nil, nil, nil, nil, nil, nil, nil
    table.clear(natChains)
    table.clear(outlines)
    table.clear(natLabels)
    table.clear(indParts)
    table.clear(fortParts)
    C.gsWorldReady = false
  end
  local function build()
    if not S.map then return end
    clear()
    local myBuild = building
    builtSeed = S.seed
    local m = S.map
    prep()
    C.stratCam = { x0 = x0w + 40, x1 = x0w + m.W * CELL - 40, z0 = z0w + 40, z1 = z0w + m.H * CELL - 40, minD = 70, maxD = 2100,
      height = function(x, z) return C.gsHeight(x, z) end }
    C.gsLoadFrac = 0
    C.emit("gsLoading", 0)
    assignMats()
    setColors()
    local ok = writeAll(function(f)
      C.gsLoadFrac = f * 0.8
      C.emit("gsLoading", C.gsLoadFrac)
    end)
    if not ok or myBuild ~= building then return end
    buildOcean()
    buildStaticLines()
    task.wait()
    if myBuild ~= building then return end
    buildNatLines()
    buildRivers()
    buildRails()
    C.emit("gsLoading", 0.9)
    task.wait()
    if myBuild ~= building then return end
    buildDeco()
    buildIndustry()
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
      -- 同一张图（重发的整份）：颜色、地形、国界、工业重画
      setColors()
      for p in ipairs(S.map.P) do rewriteProv(p) end
      buildNatLines()
      buildNatLabels()
      buildIndustry()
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
  -- 省换了控制者：重写那一块地形；国界、国名稍后重画（一会儿里多次合成一次）；要塞跟着变
  local natDirty = false
  C.on("gsProvs", function(list)
    if C.scene ~= "strat" or not C.gsWorldReady then return end
    for _, e in ipairs(list) do
      if e.from ~= e.to then
        rewriteProv(e.id)
        natDirty = true
      end
      fort(e.id)
    end
  end)
  -- 战争变了（宣战、停战）：战线要重画
  C.on("gsNats", function() natDirty = true end)
  -- 地区的建筑变了：那一片工业重画
  C.on("gsStl", function(list)
    if C.scene ~= "strat" or not C.gsWorldReady then return end
    for _, st in ipairs(list) do industry(st[1]) end
  end)
  local acc = 0
  local shownNear = nil
  C.step("gsWorld", 30, function(dt)
    if C.scene ~= "strat" or not C.gsWorldReady then return end
    acc += dt
    if natDirty and acc > 0.6 then
      acc = 0
      natDirty = false
      buildNatLines()
      buildNatLabels()
    end
    -- 远近：拉远了省界、树、厂房、要塞收起来（整个文件夹挪走）；国名拉远才显示
    local d = C.camDist or 800
    local near = shownNear
    if near == nil or (near and d > 1350) or (not near and d < 1200) then
      near = d < 1275
    end
    if near ~= shownNear then
      shownNear = near
      for _, f in pairs({ a = lineF, b = decoF, c = indF, d = fortF }) do f.Parent = near and root or nil end
    end
    for _, l in pairs(natLabels) do l.bb.Enabled = d > 520 end
    -- 国色跟着远近浓淡
    local t = tintOf(d)
    if math.abs(t - curTint) > 0.008 then setColors(t) end
  end)
end

return GsWorld

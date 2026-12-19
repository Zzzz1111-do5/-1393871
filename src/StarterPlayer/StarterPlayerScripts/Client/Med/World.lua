--!optimize 2
-- 「铁冠」客户端：战场的地形、树、村子、光照。开一场仗时按种子（MedMap）在本机写 Roblox 地形（服务器那边是空的，地点文件关了流式加载），
--   草地上长 Roblox 自带的草叶（地点文件里 Terrain.Decoration 开着）；树林、村舍、篱笆用零件搭（导入了 models/med 的景物以后换成原模型）。
--   光照：下午偏暖的太阳、薄雾、远处发蓝的大气，景深只在镜头压低时轻轻起作用。
local World = {}

function World.init(C)
  local D = C.D
  local V3, CFn, ANG, RGB = Vector3.new, CFrame.new, CFrame.Angles, Color3.fromRGB
  local MAT = Enum.Material
  local floor, min, max, sin, cos = math.floor, math.min, math.max, math.sin, math.cos
  local Terrain = workspace.Terrain
  local Lighting = game:GetService("Lighting")

  local root = Instance.new("Folder")
  root.Name = "MedWorld"
  root.Parent = workspace
  C.worldFolder = root

  local function part(parent, size, cf, color, mat, shape)
    local p = Instance.new("Part")
    if shape then p.Shape = shape end
    p.Size, p.CFrame, p.Color = size, cf, color
    p.Material = mat or MAT.SmoothPlastic
    p.Anchored, p.CanCollide, p.CanQuery, p.CanTouch = true, false, false, false
    p.TopSurface, p.BottomSurface = Enum.SurfaceType.Smooth, Enum.SurfaceType.Smooth
    p.Parent = parent
    return p
  end
  local function ellipsoid(parent, size, cf, color, mat)
    local p = part(parent, V3(1, 1, 1), cf, color, mat)
    local m = Instance.new("SpecialMesh")
    m.MeshType = Enum.MeshType.Sphere
    m.Scale = size
    m.Parent = p
    p.Size = size
    return p
  end
  local function wedge(parent, size, cf, color, mat)
    local p = Instance.new("WedgePart")
    p.Size, p.CFrame, p.Color = size, cf, color
    p.Material = mat or MAT.SmoothPlastic
    p.Anchored, p.CanCollide, p.CanQuery, p.CanTouch = true, false, false, false
    p.Parent = parent
    return p
  end

  ---------------------------------------------------------------- 光照
  local function lighting()
    pcall(function()
      Lighting.ClockTime = 15.6
      Lighting.GeographicLatitude = 48
      Lighting.Brightness = 2.6
      Lighting.EnvironmentDiffuseScale = 0.6
      Lighting.EnvironmentSpecularScale = 0.5
      Lighting.Ambient = RGB(70, 66, 60)
      Lighting.OutdoorAmbient = RGB(120, 116, 108)
      Lighting.ShadowSoftness = 0.25
      Lighting.ExposureCompensation = 0.1
    end)
    local function ensure(cls, name)
      local o = Lighting:FindFirstChild(name)
      if not o then
        o = Instance.new(cls)
        o.Name = name
        o.Parent = Lighting
      end
      return o
    end
    pcall(function()
      local atm = ensure("Atmosphere", "MedAtmosphere")
      atm.Density = 0.34
      atm.Offset = 0.12
      atm.Color = RGB(206, 200, 186)
      atm.Decay = RGB(112, 120, 136)
      atm.Glare = 0.4
      atm.Haze = 1.6
      local cc = ensure("ColorCorrectionEffect", "MedGrade")
      cc.Brightness = 0.01
      cc.Contrast = 0.08
      cc.Saturation = -0.1
      cc.TintColor = RGB(255, 246, 232)
      local bl = ensure("BloomEffect", "MedBloom")
      bl.Intensity = 0.35
      bl.Size = 28
      bl.Threshold = 1.6
      local sr = ensure("SunRaysEffect", "MedRays")
      sr.Intensity = 0.04
      sr.Spread = 0.6
      local dof = ensure("DepthOfFieldEffect", "MedDof")
      dof.FarIntensity = 0.12
      dof.FocusDistance = 120
      dof.InFocusRadius = 260
      dof.NearIntensity = 0
      C.dof = dof
    end)
    pcall(function()
      local cl = Terrain:FindFirstChildOfClass("Clouds") or Instance.new("Clouds")
      cl.Cover = 0.52
      cl.Density = 0.62
      cl.Color = RGB(250, 248, 244)
      cl.Parent = Terrain
    end)
  end
  lighting()

  ---------------------------------------------------------------- 地形
  local COLORS = {
    Grass = RGB(92, 112, 58), LeafyGrass = RGB(74, 92, 50), Ground = RGB(112, 94, 70), Rock = RGB(118, 114, 104), Mud = RGB(86, 72, 56),
  }
  local Y0, NY, CH = -32, 30, 32
  local function writeTerrain(map, progress)
    pcall(function() Terrain:Clear() end)
    for name, col in pairs(COLORS) do pcall(function() Terrain:SetMaterialColor(MAT[name], col) end) end
    local HALF = D.HALF
    local NV = floor(HALF * 2 / 4)
    local mc = {}
    local function mat(n)
      local m = mc[n]
      if not m then m = MAT[n] mc[n] = m end
      return m
    end
    local AIR = MAT.Air
    local total = math.ceil(NV / CH) ^ 2
    local done = 0
    for cz = 0, NV - 1, CH do
      for cx = 0, NV - 1, CH do
        if C.noTerrain then return end
        local sx, sz = min(CH, NV - cx), min(CH, NV - cz)
        local mats, occ = {}, {}
        for x = 1, sx do
          local mx, ox = {}, {}
          mats[x], occ[x] = mx, ox
          for y = 1, NY do mx[y], ox[y] = {}, {} end
        end
        for x = 1, sx do
          local wx = -HALF + (cx + x - 1) * 4 + 2
          local mx, ox = mats[x], occ[x]
          for z = 1, sz do
            local wz = -HALF + (cz + z - 1) * 4 + 2
            local h = map.h(wx, wz)
            local top = mat(map.surface(wx, wz))
            for y = 1, NY do
              local y0 = Y0 + (y - 1) * 4
              local fill = (h - y0) / 4
              if fill > 1 then fill = 1 end
              if fill > 0 then
                local depth = h - (y0 + 2)
                mx[y][z] = (depth > 6) and MAT.Ground or top
                ox[y][z] = fill
              else
                mx[y][z] = AIR
                ox[y][z] = 0
              end
            end
          end
        end
        local region = Region3.new(V3(-HALF + cx * 4, Y0, -HALF + cz * 4), V3(-HALF + (cx + sx) * 4, Y0 + NY * 4, -HALF + (cz + sz) * 4))
        local ok, err = pcall(function() Terrain:WriteVoxels(region, 4, mats, occ) end)
        if not ok then C.showError("写地形：" .. tostring(err)) return end
        done += 1
        if progress then progress(done / total) end
        if done % 4 == 0 then task.wait() end
      end
    end
  end

  ---------------------------------------------------------------- 树（导入了景物就用原模型，这里先用零件搭：树干 + 几团叶子）
  local TREE = {
    { trunk = RGB(78, 60, 44), leaves = { RGB(70, 94, 46), RGB(84, 106, 52), RGB(60, 82, 40) } },   -- 阔叶
    { trunk = RGB(70, 52, 38), leaves = { RGB(46, 70, 46), RGB(40, 62, 42), RGB(52, 78, 50) } },    -- 松
    { trunk = RGB(96, 88, 80), leaves = {} },                                                       -- 枯树
  }
  local function tree(parent, t, map)
    local y = map.h(t.x, t.z)
    local s = t.s * D.M
    local kind = TREE[t.kind] or TREE[1]
    local rnd = C.MM.rng(floor(t.x * 13 + t.z * 7))
    if t.kind == 2 then
      local hgt = 7.5 * s
      part(parent, V3(0.45 * s, hgt, 0.45 * s), CFn(t.x, y + hgt / 2, t.z), kind.trunk, MAT.Wood)
      for i = 0, 3 do
        local r = (2.4 - i * 0.5) * s
        ellipsoid(parent, V3(r * 2, 2.6 * s, r * 2), CFn(t.x, y + (2.6 + i * 1.5) * s, t.z), kind.leaves[(i % 3) + 1], MAT.Grass)
      end
    elseif t.kind == 3 then
      local hgt = 6 * s
      part(parent, V3(0.5 * s, hgt, 0.5 * s), CFn(t.x, y + hgt / 2, t.z) * ANG(0, t.rot, 0.08), kind.trunk, MAT.Wood)
      for i = 1, 3 do
        local a = t.rot + i * 2.1
        part(parent, V3(0.22 * s, 2.6 * s, 0.22 * s), CFn(t.x + cos(a) * 0.8 * s, y + (3.6 + i * 0.7) * s, t.z + sin(a) * 0.8 * s) * ANG(0, -a, 0.75), kind.trunk, MAT.Wood)
      end
    else
      local hgt = 4.4 * s
      part(parent, V3(0.6 * s, hgt, 0.6 * s), CFn(t.x, y + hgt / 2, t.z) * ANG(0, t.rot, 0), kind.trunk, MAT.Wood)
      for i = 1, 5 do
        local a = t.rot + i * 1.3
        local d = rnd(0.4, 1.5) * s
        local r = rnd(1.8, 2.6) * s
        ellipsoid(parent, V3(r * 2, r * 1.6, r * 2), CFn(t.x + cos(a) * d, y + hgt + rnd(0.2, 1.6) * s, t.z + sin(a) * d), kind.leaves[(i % 3) + 1], MAT.Grass)
      end
    end
  end

  ---------------------------------------------------------------- 村舍（木骨泥墙、石屋、谷仓）+ 篱笆
  local function house(parent, h, map)
    local y = map.h(h.x, h.z) - 0.5
    local base = CFn(h.x, y, h.z) * ANG(0, h.rot, 0)
    local w, d, hh = h.w, h.d, h.h * 0.62
    local wallC, wallM = RGB(214, 204, 182), MAT.Plaster
    if h.kind == 2 then wallC, wallM = RGB(150, 142, 128), MAT.Cobblestone end
    if h.kind == 3 then wallC, wallM = RGB(112, 82, 58), MAT.WoodPlanks end
    -- 石头墙基
    part(parent, V3(w + 0.6, 2.2, d + 0.6), base * CFn(0, 1.1, 0), RGB(120, 114, 104), MAT.Cobblestone)
    part(parent, V3(w, hh, d), base * CFn(0, hh / 2 + 1, 0), wallC, wallM)
    -- 木骨（深色梁柱）
    if h.kind == 1 then
      local beam = RGB(58, 42, 30)
      for _, sx in ipairs({ -1, 1 }) do
        for i = 0, 3 do
          local x = -w / 2 + w * i / 3
          part(parent, V3(0.7, hh, 0.4), base * CFn(x, hh / 2 + 1, sx * (d / 2 + 0.1)), beam, MAT.Wood)
        end
        part(parent, V3(w, 0.6, 0.4), base * CFn(0, hh * 0.55 + 1, sx * (d / 2 + 0.1)), beam, MAT.Wood)
        part(parent, V3(w, 0.6, 0.4), base * CFn(0, hh + 0.8, sx * (d / 2 + 0.1)), beam, MAT.Wood)
      end
      -- 窗
      for _, sx in ipairs({ -1, 1 }) do
        part(parent, V3(2.2, 2.4, 0.3), base * CFn(-w / 4, hh * 0.72 + 1, sx * (d / 2 + 0.2)), RGB(40, 34, 30), MAT.Wood)
        part(parent, V3(2.2, 2.4, 0.3), base * CFn(w / 4, hh * 0.72 + 1, sx * (d / 2 + 0.2)), RGB(40, 34, 30), MAT.Wood)
      end
    end
    -- 门
    part(parent, V3(3.2, 5.6, 0.4), base * CFn(0, 3.8, d / 2 + 0.15), RGB(76, 54, 36), MAT.WoodPlanks)
    -- 屋顶：两片斜面（茅草 / 石板）
    local rh = d * 0.55
    local roofC, roofM = RGB(132, 110, 72), MAT.Fabric
    if h.kind == 2 then roofC, roofM = RGB(78, 76, 80), MAT.Slate end
    if h.kind == 3 then roofC, roofM = RGB(96, 70, 50), MAT.WoodPlanks end
    local top = hh + 1
    -- 楔形零件的高边在 +z（背面）：+z 那半片转 180°（高边朝屋脊），−z 那半片照原样
    wedge(parent, V3(w + 2.4, rh, d / 2 + 1.4), base * CFn(0, top + rh / 2, d / 4 + 0.35) * ANG(0, math.pi, 0), roofC, roofM)
    wedge(parent, V3(w + 2.4, rh, d / 2 + 1.4), base * CFn(0, top + rh / 2, -d / 4 - 0.35), roofC, roofM)
    -- 山墙两头
    for _, sx in ipairs({ -1, 1 }) do
      wedge(parent, V3(0.6, rh, d / 2), base * CFn(sx * w / 2, top + rh / 2, d / 4) * ANG(0, math.pi, 0), wallC, wallM)
      wedge(parent, V3(0.6, rh, d / 2), base * CFn(sx * w / 2, top + rh / 2, -d / 4), wallC, wallM)
    end
    -- 烟囱
    if h.kind ~= 3 then
      part(parent, V3(2.2, rh + 4, 2.2), base * CFn(w * 0.3, top + rh / 2 + 1.2, -d * 0.12), RGB(110, 100, 92), MAT.Cobblestone)
    end
  end

  local function fences(parent, map)
    local post, rail = RGB(92, 72, 52), RGB(110, 88, 64)
    for _, f in ipairs(map.fields) do
      local c, s = cos(f.rot), sin(f.rot)
      local corners = {}
      for _, p in ipairs({ { -1, -1 }, { 1, -1 }, { 1, 1 }, { -1, 1 } }) do
        local lx, lz = p[1] * f.w / 2, p[2] * f.d / 2
        corners[#corners + 1] = V3(f.x + lx * c - lz * s, 0, f.z + lx * s + lz * c)
      end
      for i = 1, 4 do
        local a, b = corners[i], corners[(i % 4) + 1]
        local n = floor((b - a).Magnitude / 9)
        for k = 0, n do
          local p = a:Lerp(b, k / max(1, n))
          local y = map.h(p.X, p.Z)
          part(parent, V3(0.5, 4.2, 0.5), CFn(p.X, y + 2.1, p.Z), post, MAT.Wood)
          if k < n then
            local q = a:Lerp(b, (k + 1) / max(1, n))
            local yq = map.h(q.X, q.Z)
            local mid = (p + q) / 2
            local len = (q - p).Magnitude
            local cf = CFrame.lookAt(V3(mid.X, (y + yq) / 2 + 3, mid.Z), V3(q.X, (y + yq) / 2 + 3, q.Z))
            part(parent, V3(0.3, 0.35, len), cf, rail, MAT.Wood)
            part(parent, V3(0.3, 0.35, len), cf * CFn(0, -1.4, 0), rail, MAT.Wood)
          end
        end
      end
    end
  end

  ---------------------------------------------------------------- 开一场
  local built = nil
  function C.buildWorld(map, progress)
    if built == map.seed then return end
    built = map.seed
    root:ClearAllChildren()
    local props = Instance.new("Folder")
    props.Name = "Props"
    props.Parent = root
    if not C.noTerrain then writeTerrain(map, progress) end
    local trees = Instance.new("Folder")
    trees.Name = "Trees"
    trees.Parent = props
    for i, t in ipairs(map.trees) do
      tree(trees, t, map)
      if i % 40 == 0 then task.wait() end
    end
    local vil = Instance.new("Folder")
    vil.Name = "Village"
    vil.Parent = props
    for _, h in ipairs(map.houses) do house(vil, h, map) end
    fences(vil, map)
    C.emit("worldBuilt")
  end

  C.on("battle", function(st)
    task.spawn(function()
      local ok, err = pcall(C.buildWorld, C.map, function(f) C.worldProgress = f end)
      if not ok then C.showError("搭战场：" .. tostring(err)) end
      C.worldProgress = 1
    end)
  end)
end

return World

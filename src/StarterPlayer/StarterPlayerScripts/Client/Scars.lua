--!native
--!optimize 2
-- 打过仗的战场（12-28 第一百零八包）
--   用户「这个游戏的整体让没有震撼3a拟真大作的感觉 / 要那种震撼3a拟真坦克对战的感觉」「整体画质做的不够好」：图上除了沙子和石头什么都没有，
--   看不出这里在打仗。摆在哪由 MapHoggar 定（Map.HULKS / Map.SCARS，服务器按同一张表摆碰撞体），这里只管画（只在本机）：
--   · 烧毁的坦克：用导入的原模型拼（没导入用零件拼的那套），烧成锈铁（Surf.lua 的官方锈铁表面），炮塔歪着、三成多的掀掉在旁边；
--     近的画整车（一次最多几辆、分帧拼），远的换三块零件的影子；开镜放大了按放大后的远近算
--   · 弹坑：熏黑的坑底、一圈翻起来的沙、崩出来的土块——太阳压得低，沙沿自己带明暗
--   · 浓烟柱：还在烧的残骸、交战区外几公里的地方，一根根一两公里高的黑烟，往下风歪过去，几公里外看得见。光带（Beam）叠的：
--     底下一截用爆炸芯那张贴图染黑（不透明），往上换成烟的贴图、越来越宽越淡；贴图慢慢往上走。先在预览里照这两张贴图调过。
--     贴近了（五百格以内）光带看着是片，淡掉，换成真的粒子烟、火
--   · 地平线上的炮火：Warfx 那一声远处的炮响之前，先闪几下、扬起尘柱（G.farFlash）；都在交战区外
--   机器跟不上（自动画质低）：烟柱少叠几层、整车少画几辆
local Scars = {}

function Scars.init(G)
  local RS = game:GetService("ReplicatedStorage")
  local RunService = game:GetService("RunService")
  local Map = G.Map
  local V, CF, RGB, ANG = Vector3.new, CFrame.new, Color3.fromRGB, CFrame.Angles
  local clamp, floor, sin, cos, rad, tan, max, min, abs = math.clamp, math.floor, math.sin, math.cos, math.rad, math.tan, math.max, math.min, math.abs
  local MAT = Enum.Material
  local VM = require(script.Parent:WaitForChild("VehModels"))
  local VD = require(RS:WaitForChild("VehDefs"))
  local Surf = require(script.Parent:WaitForChild("Surf"))
  G.surf = Surf   -- View 的残骸也用（打爆的车烧成锈铁）
  local DIR = "rbxasset://textures/particles/"
  local T_SMOKE, T_CORE, T_GLOW = DIR .. "smoke_main.dds", DIR .. "explosion01_core_main.dds", DIR .. "explosion01_implosion_main.dds"

  local root = nil
  local stat = { hulkNear = 0, hulkFar = 0, craters = 0, columns = 0, flashes = 0, puffs = 0 }
  G.scarStat = stat   -- 测试看

  local function solid(p)
    p.Anchored = true
    p.CanCollide, p.CanQuery, p.CanTouch = false, false, false
    p.TopSurface, p.BottomSurface = Enum.SurfaceType.Smooth, Enum.SurfaceType.Smooth
    return p
  end
  local function block(size, cf, col, mat, parent)
    local p = solid(Instance.new("Part"))
    p.Size, p.CFrame, p.Color, p.Material = size, cf, col, mat
    p.Parent = parent
    return p
  end
  local function rnd(seed, i)   -- 编号 → 0～1（每台机器一样）
    local v = sin(seed * 12.9898 + i * 78.233) * 43758.5453
    return v - floor(v)
  end
  -- 镜头放大了多少（开镜看两公里外 = 在跟前看）
  local K70 = tan(rad(35))
  local function zoomOf(cam) return tan(rad(cam.FieldOfView) / 2) / K70 end

  ---------------------------------------------------------------- 烧毁的坦克
  local BURN = { hull = RGB(158, 138, 122), turret = RGB(126, 110, 98), gun = RGB(120, 106, 95), wheel = RGB(112, 98, 87) }
  local KILL = { ParticleEmitter = true, Beam = true, Trail = true, PointLight = true, SpotLight = true, SurfaceLight = true, Sound = true, Decal = true, Texture = true,
    Highlight = true, BillboardGui = true, SurfaceGui = true }
  local hulks = {}
  -- 炮塔掀在旁边：离车身十来格，歪着扣在沙里
  local function tossed(q, B)
    local a = rnd(q.seed, 1) * math.pi * 2
    local d = 12 + rnd(q.seed, 2) * 6
    local x, z = q.x + cos(a) * d, q.z + sin(a) * d
    return CF(x, Map.height(x, z) + 1.1, z) * ANG(0, rnd(q.seed, 3) * 6.28, 0) * ANG(rad(-14 + 40 * rnd(q.seed, 4)), 0, rad((rnd(q.seed, 5) < 0.4) and 165 or 24))
  end
  local function buildNear(h)
    local q = h.q
    local d = VD.get(q.v)
    if not d then return nil end
    local ok, M = pcall(VM.build, d, q.side)
    if not ok or not M or not M.model then return nil end
    local B = h.cf
    local tp = M.tpiv or (d.turret and d.turret.pivot) or V()
    local tF = q.off and tossed(q, B) or (B * CF(tp) * ANG(0, q.tur, 0))
    local gF = tF * CF(M.gpiv or (d.gun and d.gun.pivot) or V()) * ANG(rad(-3 - 5 * rnd(q.seed, 6)), 0, 0)   -- 没了液压，炮管耷拉着
    local rF = M.rpiv and (tF * CF(M.rpiv)) or tF
    local kept = {}
    for _, it in ipairs(M.parts) do
      local p, grp, off, idx = it[1], it[2], it[3], it[4]
      local s = p.Size
      local a, b, c = s.X, s.Y, s.Z
      local long = max(a, b, c)
      local mid = max(min(a, b), min(max(a, b), c))
      -- 看不见的、小零碎、天线、玻璃不要
      if p.Transparency < 0.5 and long > 1.1 and not (long > 4 and mid < 0.3) then
        local cf, col = nil, BURN.hull
        if grp == "turret" or grp == "kit" or grp == "aps" then cf, col = tF * off, BURN.turret
        elseif grp == "gun" then cf, col = gF * off, BURN.gun
        elseif grp == "rws" then cf, col = rF * off, BURN.turret
        elseif grp == "las" then cf, col = tF * CF(M.laspiv) * off, BURN.turret
        elseif grp == "lah" then cf, col = tF * CF(M.laspiv + M.lahpiv) * off, BURN.turret
        elseif grp == "wheel" then
          local w = M.wheels and M.wheels[idx]
          cf, col = B * ((w and CF(w.x, w.r, w.z)) or CF()) * off, BURN.wheel
        elseif grp ~= "rwg" then cf = B * off end
        if cf then
          solid(p)
          p.CFrame = cf
          p.CastShadow = long > 3
          p.Transparency = 0
          p.Color, p.Material = RGB(66, 55, 47), MAT.CorrodedMetal
          if p:IsA("MeshPart") then
            pcall(function() p.TextureID = "" end)
            for _, x in ipairs(p:GetChildren()) do if x:IsA("SurfaceAppearance") then x:Destroy() end end
            local k = 0.86 + 0.24 * rnd(q.seed, #kept)
            Surf.dress(p, "rust", Color3.new(col.R * k, col.G * k, col.B * k))
          end
          kept[p] = true
        end
      end
    end
    for _, x in ipairs(M.model:GetDescendants()) do
      if KILL[x.ClassName] or (x:IsA("BasePart") and not kept[x]) then x:Destroy() end
    end
    if q.off then   -- 掀了盖：座圈那里一个黑窟窿
      local s = block(V(0.3, 5.2, 5.2), B * CF(tp) * ANG(0, 0, math.pi / 2), RGB(16, 14, 13), MAT.Slate, M.model)
      s.Shape = Enum.PartType.Cylinder
      s.CastShadow = false
    end
    h.real = M.imported ~= nil
    M.model.Name = "Hulk_" .. q.id
    M.model.Parent = root
    return M.model
  end
  local function buildFar(h)
    local q, B = h.q, h.cf
    local m = Instance.new("Model")
    m.Name = "HulkFar_" .. q.id
    local col = RGB(58, 49, 43)
    block(V(9.4, 3.6, 19), B * CF(0, 3, 0), col, MAT.CorrodedMetal, m)
    local tF = q.off and tossed(q, B) or (B * CF(0, 5.8, -1) * ANG(0, q.tur, 0))
    block(V(6.4, 2.3, 7.4), tF, col, MAT.CorrodedMetal, m)
    block(V(0.7, 0.7, 12), tF * CF(0, 0.2, -9) * ANG(rad(-4), 0, 0), col, MAT.CorrodedMetal, m)
    for _, p in ipairs(m:GetChildren()) do p.CastShadow = false end
    m.Parent = root
    return m
  end
  local function setHulk(h, want)
    if h.lod == want then return end
    if h.model then h.model:Destroy() h.model = nil end
    if h.lod then stat[h.lod == "near" and "hulkNear" or "hulkFar"] -= 1 end
    h.lod = nil
    if want == "near" then
      h.model = buildNear(h)
      if not h.model then want = "far" end   -- 这一型拼不出来：用影子顶
    end
    if want == "far" then h.model = buildFar(h) end
    if want then
      h.lod = want
      stat[want == "near" and "hulkNear" or "hulkFar"] += 1
    end
  end
  local function stepHulks(C, zm, k)
    local maxNear = (k < 0.7) and 2 or ((G.mobile and 2) or 6)
    for _, h in ipairs(hulks) do
      local dx, dy, dz = h.q.x - C.X, h.q.gy - C.Y, h.q.z - C.Z
      h.d = math.sqrt(dx * dx + dy * dy + dz * dz)
    end
    table.sort(hulks, function(a, b) return a.d < b.d end)
    local built, now = false, os.clock()
    for i, h in ipairs(hulks) do
      local e = h.d * zm
      local want = nil
      local need = i <= maxNear and (e < 620 or h.d < 420 or (h.lod == "near" and e < 760)) and h.d < 4200
      if need then h.t = now end
      -- 开镜、收镜来回切：拼好的整车留二十秒，不反复拆了又拼
      if need or (h.lod == "near" and i <= maxNear + 2 and h.d < 4200 and now - (h.t or 0) < 20) then want = "near"
      elseif h.d < 9000 and e < 5200 then want = "far" end
      if want ~= h.lod then
        if want == "near" then   -- 一次只拼一辆整车
          if not built then
            built = true
            setHulk(h, want)
          elseif not h.lod then setHulk(h, "far") end
        else setHulk(h, want) end
      end
    end
  end

  -- 真模型装好了（VehArt.lua）：跟前那几辆零件拼的残骸换成真的
  if G.onArt then
    G.onArt(function(kind)
      if kind ~= "veh" then return end
      for _, h in ipairs(hulks) do
        if h.lod == "near" and not h.real then
          local d = VD.get(h.q.v)
          if d and VM.importedFor(d) then setHulk(h, nil) end   -- 下一步 stepHulks 重拼
        end
      end
    end)
  end

  ---------------------------------------------------------------- 弹坑
  local sites = {}
  local function sandCol()   -- 同 DuneTiles / HoggarFar：零件画的沙要乘这一组才和体素对得上
    local c = (Map.COLORS and Map.COLORS.Sand) or RGB(222, 189, 138)
    return Color3.new(c.R * 0.85, c.G * 0.745, c.B * 0.545)
  end
  local function normalAt(x, z)
    local e = 3
    return V(Map.height(x - e, z) - Map.height(x + e, z), 2 * e, Map.height(x, z - e) - Map.height(x, z + e)).Unit
  end
  local function flatCF(x, z, lift, yaw)
    local n = normalAt(x, z)
    local r = n:Cross(V(sin(yaw), 0, cos(yaw))).Unit
    local y = (G.groundSkin and Map.skinTop) and Map.skinTop(x, z) or Map.height(x, z)
    return CFrame.fromMatrix(V(x, y, z) + n * lift, r, n)
  end
  local CM = require(script.Parent:WaitForChild("CraterMesh"))
  local function crater(f, x, z, rc, seed)
    if CM.put(flatCF(x, z, 0, rnd(seed, 1) * 6.28), rc, seed, f) then return end   -- 现场烤的弹坑网格（没有就照下面用零件拼）
    local sand = sandCol()
    local lip, dirt = sand:Lerp(RGB(96, 78, 58), 0.22), RGB(88, 72, 56)
    -- 坑底：两层烟的贴图染黑，软边
    local p = block(V(rc * 3.1, 0.05, rc * 3.1), flatCF(x, z, 0.14, rnd(seed, 1) * 6.28), RGB(0, 0, 0), MAT.SmoothPlastic, f)
    p.Transparency, p.CastShadow = 1, false
    for i = 1, 3 do
      local d = Instance.new("Decal")
      d.Face, d.Texture = Enum.NormalId.Top, T_SMOKE
      d.Color3, d.Transparency = (i == 3) and RGB(46, 38, 30) or RGB(34, 27, 22), 0
      d.Parent = p
    end
    -- 一圈翻起来的沙：压扁的椭球，一半埋着，高低宽窄各不一样，留一两处缺口
    local n = 8
    for i = 1, n do
      if rnd(seed, 10 + i) > 0.12 then
        local a = (i + (rnd(seed, 20 + i) - 0.5) * 0.5) * math.pi * 2 / n
        local R = rc * (0.98 + 0.16 * rnd(seed, 30 + i))
        local px, pz = x + cos(a) * R, z + sin(a) * R
        local s = block(V(rc * (0.8 + 0.35 * rnd(seed, 40 + i)), rc * (0.26 + 0.16 * rnd(seed, 50 + i)), rc * (0.5 + 0.2 * rnd(seed, 60 + i))),
          flatCF(px, pz, rc * 0.02, 0) * ANG(0, -a + math.pi / 2, 0) * ANG(rad(-8), 0, 0), lip:Lerp(sand, rnd(seed, 70 + i) * 0.7), MAT.Sand, f)
        local m = Instance.new("SpecialMesh")
        m.MeshType = Enum.MeshType.Sphere
        m.Parent = s
        s.CastShadow = false
      end
    end
    for i = 1, 4 do   -- 崩出来的土块
      local a, R = rnd(seed, 80 + i) * 6.28, rc * (1.3 + 1.6 * rnd(seed, 90 + i))
      local s = 0.3 + 0.55 * rnd(seed, 100 + i)
      block(V(s, s * 0.7, s * 0.85), flatCF(x + cos(a) * R, z + sin(a) * R, s * 0.12, rnd(seed, 110 + i) * 6.28) * ANG(0.4, 0, 0.3), dirt, MAT.Slate, f).CastShadow = false
    end
  end
  local function buildSite(S)
    local f = Instance.new("Folder")
    f.Name = "Craters"
    local q = S.s
    local n = 7 + floor(q.r / 16)
    for i = 1, n do
      local a, d = rnd(q.seed, i) * 6.28, q.r * 1.1 * math.sqrt(rnd(q.seed, 40 + i))
      local x, z = q.x + cos(a) * d, q.z + sin(a) * d
      local rc = 2.4 + 3.6 * rnd(q.seed, 80 + i) ^ 1.6
      local clear = not (Map.rockAt and Map.rockAt(x, z, rc * 1.4))
      if clear then
        crater(f, x, z, rc, q.seed + i * 17)
        S.n += 1
      end
    end
    for _, id in ipairs(q.hulks or {}) do   -- 残骸底下烧黑的一片
      local h = Map.HULKS[id]
      if h then
        local p = block(V(30, 0.05, 30), flatCF(h.x, h.z, 0.12, rnd(h.seed, 9) * 6.28), RGB(0, 0, 0), MAT.SmoothPlastic, f)
        p.Transparency, p.CastShadow = 1, false
        for i = 1, 3 do
          local d = Instance.new("Decal")
          d.Face, d.Texture, d.Color3, d.Transparency = Enum.NormalId.Top, T_SMOKE, RGB(30, 25, 21), (i == 3) and 0.35 or 0.05
          d.Parent = p
        end
      end
    end
    stat.craters += S.n
    f.Parent = root
    S.f = f
  end
  local function stepSites(C)
    for _, S in ipairs(sites) do
      local dx, dz = S.s.x - C.X, S.s.z - C.Z
      local d = math.sqrt(dx * dx + dz * dz)
      if not S.f and d < 900 and C.Y - S.s.y < 700 then
        S.n = 0
        buildSite(S)
        return   -- 一次一处
      elseif S.f and (d > 1150 or C.Y - S.s.y > 900) then
        S.f:Destroy()
        S.f = nil
        stat.craters -= S.n
      end
    end
  end

  ---------------------------------------------------------------- 浓烟柱
  -- 每条光带：从多高到多高（占全高）、两头多宽（占顶宽）、贴图多长一段（占顶宽）、错开几成、横着偏多少（占顶宽）、多透、颜色 0 底 ～ 1 顶、贴图 k 爆炸芯 / s 烟
  local STRANDS = {
    { 0, 0.34, 0.14, 0.46, 0.34, 0, -0.1, 0, 0, "k" }, { 0.02, 0.38, 0.161, 0.396, 0.411, 0.333, 0, 0, 0, "k" }, { 0.04, 0.42, 0.182, 0.331, 0.483, 0.667, 0.1, 0, 0, "k" },
    { 0, 0.36, 0.184, 0.43, 0.436, 0.123, 0, 0, 0.1, "s" }, { 0.02, 0.4, 0.208, 0.36, 0.511, 0.457, 0.1, 0, 0.1, "s" }, { 0.04, 0.44, 0.16, 0.5, 0.587, 0.79, -0.05, 0, 0.1, "s" },
    { 0.16, 0.66, 0.39, 0.547, 0.852, 0.37, 0.18, 0.2, 0.2, "k" }, { 0.18, 0.7, 0.3, 0.76, 0.978, 0.87, -0.09, 0.2, 0.2, "k" },
    { 0.14, 0.64, 0.345, 0.688, 0.75, 0.092, 0, 0, 0.4, "s" }, { 0.16, 0.68, 0.39, 0.576, 0.88, 0.343, 0.18, 0, 0.4, "s" },
    { 0.18, 0.72, 0.3, 0.8, 1.011, 0.593, -0.09, 0, 0.4, "s" }, { 0.2, 0.76, 0.345, 0.688, 0.62, 0.843, 0.09, 0, 0.4, "s" },
    { 0.42, 0.9, 0.55, 1.1, 0.95, 0, -0.26, 0, 0.8, "s" }, { 0.44, 0.94, 0.632, 0.946, 1.149, 0.2, 0, 0, 0.8, "s" }, { 0.46, 0.98, 0.715, 0.792, 1.349, 0.4, 0.26, 0, 0.8, "s" },
    { 0.48, 1.02, 0.55, 1.1, 1.548, 0.6, -0.13, 0, 0.8, "s" }, { 0.5, 1.06, 0.632, 0.946, 0.95, 0.8, 0.13, 0, 0.8, "s" },
  }
  local SM0, SM1 = RGB(30, 26, 23), RGB(104, 95, 86)
  local columns = {}
  local wind = V(-0.87, 0, 0.48)
  local function mul(c, k) return Color3.new(min(1, c.R * k), min(1, c.G * k), min(1, c.B * k)) end
  local function newColumn(x, y, z, H, W, lean, seed, live)
    local p = solid(Instance.new("Part"))
    p.Name, p.Size, p.Transparency, p.CastShadow = "SmokeColumn", V(1, 1, 1), 1, false
    p.CFrame = CF(x, y, z)
    local side = V(-wind.Z, 0, wind.X)
    -- 中线：底下直着上去，越高越往下风歪
    local function at(h) return V(0, h * H, 0) + wind * (lean * H * clamp(h, 0, 1.1) ^ 1.6) end
    local beams = {}
    for i, S in ipairs(STRANDS) do
      local h0, h1 = S[1], S[2]
      local p0, p1 = at(h0) + side * (S[7] * W * max(h0, 0.1)), at(h1) + side * (S[7] * W * h1)
      local a0, a1 = Instance.new("Attachment"), Instance.new("Attachment")
      -- 挂点的 X 轴顺着中线：光带照它弯
      local function dir(h) return (at(h + 0.02) - at(h - 0.02)).Unit end
      local function face(pos, d) return CFrame.fromMatrix(pos, d, (abs(d.X) < 0.9 and V(1, 0, 0) or V(0, 0, 1)):Cross(d).Unit) end
      a0.CFrame, a1.CFrame = face(p0, dir(max(h0, 0.02))), face(p1, dir(h1))
      a0.Parent, a1.Parent = p, p
      local len = (p1 - p0).Magnitude
      local b = Instance.new("Beam")
      b.Attachment0, b.Attachment1 = a0, a1
      b.CurveSize0, b.CurveSize1, b.Segments = len / 3, len / 3, 9
      b.Width0, b.Width1 = S[3] * W, S[4] * W
      b.FaceCamera, b.LightInfluence, b.LightEmission = true, 0, 0
      b.Texture = (S[10] == "k") and T_CORE or T_SMOKE
      b.TextureMode, b.TextureLength = Enum.TextureMode.Wrap, S[5] * W
      b.TextureSpeed = (13 + 5 * rnd(seed, i)) / (S[5] * W)   -- 一秒往上十几格
      pcall(function() b:SetTextureOffset((S[6] + rnd(seed, 50 + i)) % 1) end)
      b.ZOffset = -i * 0.01
      b.Enabled = false
      b.Parent = p
      beams[i] = { b = b, s = S }
    end
    p.Parent = root
    local col = { p = p, beams = beams, x = x, y = y, z = z, H = H, W = W, live = live, on = false }
    columns[#columns + 1] = col
    stat.columns += 1
    return col
  end
  -- 上色、浓淡：a 整根多浓（贴近了、太远了淡），hz 掺多少霾，light 天多亮
  local function paint(c, a, hz, haze, light, thin)
    for i, e in ipairs(c.beams) do
      local S, b = e.s, e.b
      local use = a > 0.02 and not (thin and i % 2 == 0 and i > 3)
      if b.Enabled ~= use then b.Enabled = use end
      if use then
        local k = (S[10] == "k")
        local function shade(t)
          local base = SM0:Lerp(SM1, clamp(S[9] + t, 0, 1))
          local q = mul(mul(base, light), k and 2.2 or 1.49)   -- 贴图自己是灰的（171）、爆炸芯是暗橙的：乘回来
          return q:Lerp(mul(haze, k and 1 or 1.49), hz)
        end
        b.Color = ColorSequence.new(shade(-0.17), shade(0.17))
        local tr = 1 - (1 - S[8]) * a * (k and (1 - 0.5 * hz) or 1)
        b.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(0.12, tr), NumberSequenceKeypoint.new(0.7, tr + (1 - tr) * 0.1),
          NumberSequenceKeypoint.new(1, 1) })
      end
    end
  end
  local function stepColumns(C, k)
    local hz = G.hazeNow
    local haze = hz and hz.col or RGB(209, 200, 186)
    local day = G.dayK and G.dayK() or 1
    local show = not (G.podIr or G.nvLight == true)   -- 热像、夜视里不画（烟柱在那里不是这个样子）
    for _, c in ipairs(columns) do
      local dx, dz = c.x - C.X, c.z - C.Z
      local d = math.sqrt(dx * dx + dz * dz)
      local a = show and clamp((d - 380) / 520, 0, 1) or 0
      local f = clamp((d - 500) / 33500, 0, 1)
      if d > 34000 then a = 0 end
      local key = string.format("%d %d %d %s", floor(a * 20 + 0.5), floor(f * 14 + 0.5), floor(day * 12 + 0.5), k < 0.75 and "t" or "")
      if key ~= c.key then
        c.key = key
        paint(c, a, f * 0.55, haze, 0.16 + 0.84 * day, k < 0.75)
      end
      c.d = d
    end
  end
  -- 贴近了：真的粒子烟和火（WreckFx 里残骸用的那两层）
  local fireT = 0
  local function stepFire(t)
    if t < fireT then return end
    fireT = t + 0.32
    local VL = G.vfx
    if not (VL and VL.has and VL.has("wfFire")) then return end
    for i, c in ipairs(columns) do
      -- 12-28 第一百一十三包：火和黑烟换成流体模拟的连续帧（SimFx.lua），没装好的时候照旧粒子
      if c.live and c.d and c.d < 2600 and G.simFx and G.simFx.hulk and not (c.sim and c.sim.o) then
        c.sim = G.simFx.hulk(V(c.x, c.y - 3, c.z), 1.35, function() return clamp((2500 - (c.d or 0)) / 700, 0, 1) end)
      elseif c.sim and c.d and c.d > 2800 then
        G.simFx.stop(c.sim)
        c.sim = nil
      end
      if c.live and c.d and c.d < 1500 and not (c.sim and c.sim.o) then
        local at = V(c.x, c.y + 1, c.z)
        VL.emit("wfFire", 0.8, VL.upCF(at, V(0, 1, 0)), 2)
        if floor(t / 0.32 + i) % 2 == 0 then VL.emit("wfSmoke", 0.8, VL.upCF(at + V(0, 5, 0), V(0, 1, 0)), 1) end
      end
    end
  end

  ---------------------------------------------------------------- 地平线上的炮火
  local fx = {}   -- 正在演的：{ kind, part, beam…, t0, life }
  local idle = { flash = {}, puff = {} }
  local function sprite(kind)
    local e = table.remove(idle[kind])
    if e then return e end
    local p = solid(Instance.new("Part"))
    p.Name, p.Size, p.Transparency, p.CastShadow = "FarFx", V(1, 1, 1), 1, false
    local a0, a1 = Instance.new("Attachment"), Instance.new("Attachment")
    a0.Parent, a1.Parent = p, p
    local b = Instance.new("Beam")
    b.Attachment0, b.Attachment1 = a1, a0
    b.CurveSize0, b.CurveSize1, b.Segments, b.FaceCamera, b.LightInfluence = 0, 0, 1, true, 0
    b.TextureMode, b.TextureLength, b.TextureSpeed = Enum.TextureMode.Stretch, 1, 0
    b.Texture = (kind == "flash") and T_GLOW or T_SMOKE
    b.LightEmission = (kind == "flash") and 1 or 0
    b.Enabled = false
    b.Parent = p
    p.Parent = root
    return { kind = kind, p = p, a0 = a0, a1 = a1, b = b }
  end
  local function size(e, w, h, lift)
    e.b.Width0, e.b.Width1 = w, w
    e.a0.Position, e.a1.Position = V(0, lift + h, 0), V(0, lift, 0)
  end
  -- n 发一轮：返回往哪边、晚几秒听见
  function G.farFlash(n)
    if not root or not root.Parent then return nil end
    local cam = workspace.CurrentCamera
    if not cam then return nil end
    local C, L = cam.CFrame.Position, cam.CFrame.LookVector
    local a = (math.random() < 0.7) and (math.atan2(L.X, L.Z) + (math.random() - 0.5) * 1.9) or math.random() * 6.28
    local dir = V(sin(a), 0, cos(a))
    local D = 8500 + math.random() * 5000
    local Z = (Map.ZONE or 11200) + 900
    for _ = 1, 14 do   -- 推到交战区外面去
      local q = C + dir * D
      if abs(q.X) > Z or abs(q.Z) > Z then break end
      D += 1200
    end
    local now = os.clock()
    for i = 1, n or 1 do
      local off = V(-dir.Z, 0, dir.X) * ((math.random() - 0.5) * 1600 * ((i > 1) and 1 or 0.2))
      local q = C + dir * (D + (math.random() - 0.5) * 900) + off
      q = V(q.X, Map.height(q.X, q.Z), q.Z)
      local t0 = now + (i - 1) * (0.45 + math.random() * 0.5)
      local w = 520 + math.random() * 420
      fx[#fx + 1] = { kind = "flash", pos = q, t0 = t0, life = 0.34, w = w, seed = math.random() * 9 }
      for j = 1, 2 do
        fx[#fx + 1] = { kind = "puff", pos = q + V((math.random() - 0.5) * 90, -8, (math.random() - 0.5) * 90), t0 = t0 + 0.05 + (j - 1) * 0.3, life = 13 + math.random() * 6,
          w = (150 + math.random() * 110) * ((j == 1) and 1 or 0.75), h = (260 + math.random() * 180) * ((j == 1) and 1 or 0.6) }
      end
      stat.flashes += 1
    end
    return { dir = dir, delay = clamp(D / 960, 4, 11) }   -- 声速 343 米 / 秒（一米 2.8 格），最多晚十来秒
  end
  local function stepFx(now)
    if #fx == 0 then return end
    local hz = G.hazeNow
    local haze = hz and hz.col or RGB(209, 200, 186)
    for i = #fx, 1, -1 do
      local e = fx[i]
      local u = (now - e.t0) / e.life
      if u >= 1 then
        if e.s then
          e.s.b.Enabled = false
          table.insert(idle[e.kind], e.s)
        end
        fx[i] = fx[#fx]
        fx[#fx] = nil
      elseif u >= 0 then
        if not e.s then
          e.s = sprite(e.kind)
          e.s.p.CFrame = CF(e.pos)
          if e.kind == "flash" then
            size(e.s, e.w, e.w, -e.w * 0.42)
            e.s.b.Color = ColorSequence.new(RGB(255, 214, 156))
          else e.s.b.Color = ColorSequence.new(mul(RGB(150, 130, 106):Lerp(haze, 0.35), 1.4)) end
          e.s.b.Enabled = true
        end
        if e.kind == "flash" then   -- 闪两三下就灭
          local k = max(0, 1 - u) * (0.55 + 0.45 * sin(now * 70 + e.seed))
          e.s.b.Transparency = NumberSequence.new(clamp(1 - 0.95 * k, 0, 1))
        elseif now >= (e.nt or 0) then   -- 尘柱：先窜起来，再慢慢鼓开、淡掉
          e.nt = now + 0.1
          local g = 1 - (1 - u) ^ 3
          size(e.s, e.w * (0.35 + 0.85 * g + 0.5 * u), e.h * (0.25 + 0.75 * g), 0)
          e.s.b.Transparency = NumberSequence.new(clamp(0.05 + 0.95 * u ^ 1.4, 0, 1))
        end
      end
    end
    stat.puffs = #fx
  end

  ---------------------------------------------------------------- 开关
  local running, built = false, false
  local function clear()
    for _, h in ipairs(hulks) do setHulk(h, nil) end
    for _, S in ipairs(sites) do
      if S.f then S.f:Destroy() S.f = nil end
    end
    table.clear(hulks) table.clear(sites) table.clear(columns) table.clear(fx) table.clear(idle.flash) table.clear(idle.puff)
    if root then root:Destroy() root = nil end
    stat.hulkNear, stat.hulkFar, stat.craters, stat.columns = 0, 0, 0, 0
    built = false
  end
  local function setup()
    root = Instance.new("Folder")
    root.Name = "Scars"
    Surf.warm("rust")
    pcall(function()
      local w = require(RS:WaitForChild("LightLooks", 5)).WIND[Map.NAME]
      if w and w.Magnitude > 0.5 then wind = V(w.X, 0, w.Z).Unit end
    end)
    for _, q in ipairs(Map.HULKS) do hulks[#hulks + 1] = { q = q, cf = Map.hulkCF(q) } end
    for _, s in ipairs(Map.SCARS) do sites[#sites + 1] = { s = s, n = 0 } end
    -- 还在烧的残骸
    for _, s in ipairs(Map.SCARS) do
      local h = s.smoke and s.hulks[1] and Map.HULKS[s.hulks[1]]
      if h then newColumn(h.x, h.gy + 3, h.z, 820 + 420 * rnd(s.seed, 3), 170 + 60 * rnd(s.seed, 4), 0.2 + 0.08 * rnd(s.seed, 5), s.seed % 997, true) end
    end
    -- 交战区外一圈：四面八方都看得见远处在打
    for i = 1, 6 do
      local a = (i + (rnd(77, i) - 0.5) * 0.6) * math.pi / 3
      local d = 15500 + 7500 * rnd(78, i)
      local x, z = sin(a) * d, cos(a) * d
      newColumn(x, Map.height(x, z) - 6, z, 2300 + 1700 * rnd(79, i), 520 + 380 * rnd(80, i), 0.19 + 0.09 * rnd(81, i), 100 + i, false)
    end
    built = true
  end
  local acc, slow = 0, 0
  ---------------------------------------------------------------- 打出来的弹坑（平滑沙丘盖着体素的时候：服务器不挖，只记在 workspace 属性 VpScorch 上，见 Battle.lua）
  --   「第几局:一共几个:x,z,r;x,z,r;…」，只留最近六十个；新一局全收掉
  local DYN = { gen = nil, seen = 0, parts = {} }
  local function dynClear()
    for _, p in ipairs(DYN.parts) do p:Destroy() end
    table.clear(DYN.parts)
    DYN.seen = 0
  end
  local function syncDyn()
    if not (Map.BAKE_ART and workspace:GetAttribute("BakeArt") == true) then return end
    local sv = workspace:GetAttribute("VpScorch")
    if type(sv) ~= "string" or sv == "" then
      if DYN.gen ~= nil then dynClear() DYN.gen = nil end
      return
    end
    local gen, total, body = string.match(sv, "^(%d+):(%d+):(.*)$")
    gen, total = tonumber(gen), tonumber(total)
    if not gen then return end
    if gen ~= DYN.gen then
      dynClear()
      DYN.gen = gen
    end
    local items = {}
    for item in string.gmatch(body, "[^;]+") do items[#items + 1] = item end
    for i, item in ipairs(items) do
      local idx = total - #items + i
      if idx > DYN.seen then
        local x, z, r = string.match(item, "^(%-?[%d%.]+),(%-?[%d%.]+),([%d%.]+)$")
        x, z, r = tonumber(x), tonumber(z), tonumber(r)
        if x and z and r then
          local f = Instance.new("Folder")
          f.Name = "Crater"
          crater(f, x, z, r * 0.8, floor(x * 3 + z * 7) % 997)
          f.Parent = root
          DYN.parts[#DYN.parts + 1] = f
          while #DYN.parts > 60 do table.remove(DYN.parts, 1):Destroy() end
        end
      end
    end
    DYN.seen = max(DYN.seen, total)
    stat.dug = #DYN.parts
  end
  workspace:GetAttributeChangedSignal("VpScorch"):Connect(function() pcall(syncDyn) end)
  local function artOn()
    if Map.BAKE_ART and workspace:GetAttribute("BakeArt") == true then CM.start() end
  end
  artOn()
  workspace:GetAttributeChangedSignal("BakeArt"):Connect(artOn)

  RunService.Heartbeat:Connect((G.perfWrap or function(_, f) return f end)("scars", function(dt)
    acc += dt
    if running and acc >= 0.03 then stepFx(os.clock()) end
    if acc < 0.03 then return end
    slow += acc
    acc = 0
    if slow < 0.25 then return end
    slow = 0
    local cam = workspace.CurrentCamera
    if not cam then return end
    local C = cam.CFrame.Position
    local s0 = C.X + C.Y + C.Z
    if s0 - s0 ~= 0 then return end   -- 镜头的位置不是正常的数：这一拍不动
    local want = Map.NAME == "hoggar" and Map.HULKS ~= nil and (not Map.Zones or Map.Zones.of(C.X, C.Z) == "battle")
    if want and not built then setup() end
    if want ~= running then
      running = want
      if root then root.Parent = want and workspace or nil end
    end
    if not running then return end
    local k = G.perfK or 1
    stepHulks(C, zoomOf(cam), k)
    stepSites(C)
    for _, f in ipairs(DYN.parts) do if f.Parent == nil then f.Parent = root end end   -- 刚进图、场景还没搭好时打出来的坑
    stepColumns(C, k)
    stepFire(os.clock())
  end))
  if G.onMap then
    G.onMap(function()
      dynClear()
      clear()
      running = false
    end)
  end
  G.scars = { hulks = hulks, sites = sites, columns = columns, fx = fx }   -- 测试用
end

return Scars

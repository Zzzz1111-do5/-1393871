--!optimize 2
-- 全面大战场（客户端）——远处的载具看得见（12-02 用户「吊舱和其他部分情况看不到远处载具」）
--   原因：Roblox 自己按距离不画远处的零件（画质档越低剔得越近、越小的零件越早不画），开镜、开吊舱把画面放大了也照样剔——
--   几公里外的车在吊舱里整辆没了，开镜看一两公里外也会少零件。
--   做法：远处的车 / 飞机在一层全屏的 ViewportFrame 里再画一份（它不做距离剔除）：镜头和主画面同一个位置、同一个视场，
--   替身就摆在真车同一个位置（每个大零件照真车那块零件的 CFrame），所以和真车严丝合缝地叠在一起；
--   中间被地形、楼挡住的（每 0.3 秒按射线查一次，长距离分段打）不画；这一层压在所有界面下面（瞄准镜的黑边、吊舱的字照样盖在上面）。
--   什么时候画：放大了（视场 ≤ 45°：吊舱、瞄准镜、望远镜）离镜头 1100 格以外，或者不管放没放大 2400 格以外；最多 30 辆（近的先）
--   颜色：吊舱热成像白热整辆发白、黑热发黑、电视黑白（主画面那几层调色、高亮管不到这一层）；坦克瞄准镜的热像同样
--   替身只留大零件（三边最长的那边 ≥ 0.8 格，最多 48 块）：远处小零件本来就看不见，少挪几百块
--   12-03（用户「爆炸……要能在光电吊舱清晰看清」）：
--   · 刚被打爆的车照样画替身（原来一成残骸就不画：远处的车被打掉那一刻整辆从吊舱里消失）——变成残骸那一帧重新拷一份
--     （烧黑了的颜色、掀飞的炮塔照真车的零件走）；热成像里烧着的残骸是热的（白热发白 / 黑热发黑）。活着的车先排，残骸排后面
--   · 这一层也给远处的爆炸用：G.farSee = { world（视口里的 WorldModel）、mode()（这一刻的颜色模式）、clear(a, b)（中间挡没挡着）、
--     veil(p, R, 秒)、NEAR_ZOOM、NEAR_ANY }——FarBoom.lua 在这一层画带火的碎块；VfxLib.lua 用 clear 查远处的爆炸挡没挡着。
--     veil：p 四周 R 格以内的替身先收起来这么多秒——替身是界面层、画在所有粒子上面，车刚被打爆时不收的话它一直盖在火球前面
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Lighting = game:GetService("Lighting")

local FarSee = {}

function FarSee.init(G)
  local me = Players.LocalPlayer
  local V = Vector3.new
  local RGB = Color3.fromRGB
  -- 12-06 夜（用户「为什么开镜能看穿障碍物后的载具」）：替身画在所有东西上面（界面层没法按深度被山、楼、树挡住半截），所以——
  --   · 只在真车确实可能被引擎剔掉的距离才用：放大了 2200 格（约 790 米）以外、不放大 4000 格以外（原来 1100 / 2400：坦克镜里
  --     四百米外的车就全换成了替身，躲在土坡、矮墙后面露个炮塔，整辆车照样画在坡上）
  --   · 整辆车都露着才画（车身六个点：中间、顶、前、后、左、右，每一条视线都没被挡）；挡住一点就不画，交给真车（引擎按深度画，露多少看多少）
  --   · 挡的东西：地形、楼、树、远处楼的简化替身（FarLod，原来排除在外——远处的楼挡不住）、没加载的远山（G.terrainBlocks）、烟幕（G.smokeBlocksC）
  --   · 0.2 秒查一次（原来 0.3 秒：车开到墙后面还露 0.3 秒）
  local NEAR_ZOOM, NEAR_ANY, MAXN, MAXP = 2200, 4000, 30, 48

  local gui = Instance.new("ScreenGui")
  gui.Name = "FarSee"
  gui.ResetOnSpawn = false
  gui.IgnoreGuiInset = true
  gui.DisplayOrder = -5   -- 压在所有界面下面
  gui.Parent = me:WaitForChild("PlayerGui")
  local vpf = Instance.new("ViewportFrame")
  vpf.Name = "FarView"
  vpf.Size = UDim2.fromScale(1, 1)
  vpf.BackgroundTransparency = 1
  -- 这一层不吃场景的曝光和调色，明暗要自己配得和近处的真车一样。12-27 阿哈加尔、训练场换成微电影的低太阳：受光面、背光面各落在
  --   场景里算出来的那个数上（绿漆受光 96,98,70、背光 43,49,38）；别的图照原来
  local function litNow()
    if (G.lightKey == "hoggar" or G.lightKey == "range") and (G.dayK == nil or G.dayK() > 0.5) then
      return RGB(130, 127, 142), RGB(170, 138, 128)
    end
    return RGB(150, 150, 150), RGB(230, 226, 218)
  end
  vpf.Ambient, vpf.LightColor = litNow()
  vpf.Parent = gui
  local vcam = Instance.new("Camera")
  vcam.Parent = vpf
  vpf.CurrentCamera = vcam
  local world = Instance.new("WorldModel")
  world.Parent = vpf

  local SKIP = { BillboardGui = true, SurfaceGui = true, ParticleEmitter = true, PointLight = true, SpotLight = true, SurfaceLight = true,
    Sound = true, Beam = true, Trail = true, Highlight = true, Script = true, LocalScript = true, Fire = true, Smoke = true, Sparkles = true,
    Decal = true, Texture = true }
  local proxies = {}   -- [view] = { m, map = { { src, dst, col } … }, vis, losT, losOk, mode }
  local nProx = 0
  local rp = RaycastParams.new()
  rp.FilterType = Enum.RaycastFilterType.Exclude
  rp.IgnoreWater = true

  -- 替身：只拷大零件（按体积排，最多 MAXP 块），带着原来的颜色、材质；不挡射线、不投影子
  --   th：热像用的那一份（12-18 用户「远处坦克不是纯白色而是白色轮廓」）——原来热像里替身只改了颜色：贴图（MeshPart 的贴图、
  --   SurfaceAppearance）照旧盖着，还按太阳打光（背光面发灰），叠在真车上面只剩真车高亮露出来的那一圈白边。热像这一份去掉贴图、
  --   换成不反光的材质，视口里改成满环境光（不分明暗）：整辆纯白 / 纯黑，和近处高亮的车一个样子；切回彩色时重拷一份
  local function build(v, th)
    local src = v.model
    if not src then return nil end
    local list = {}
    for _, d in ipairs(src:GetDescendants()) do
      if d:IsA("BasePart") and d.Transparency < 0.95 then
        local s = d.Size
        if math.max(s.X, s.Y, s.Z) >= 0.8 then list[#list + 1] = { d, s.X * s.Y * s.Z } end
      end
    end
    table.sort(list, function(a, b) return a[2] > b[2] end)
    local m = Instance.new("Model")
    m.Name = "Far"
    local map = {}
    for i = 1, math.min(#list, MAXP) do
      local s = list[i][1]
      local ok, c = pcall(function()
        local old = s.Archivable
        s.Archivable = true
        local x = s:Clone()
        s.Archivable = old
        return x
      end)
      if ok and c then
        for _, k in ipairs(c:GetChildren()) do
          if SKIP[k.ClassName] or k:IsA("BasePart") or (th and k.ClassName == "SurfaceAppearance") then k:Destroy() end
        end
        if th then
          pcall(function() if c:IsA("MeshPart") then c.TextureID = "" end end)
          pcall(function() if c:IsA("UnionOperation") then c.UsePartColor = true end end)
          c.Material = Enum.Material.SmoothPlastic
          c.Reflectance = 0
        end
        c.Anchored, c.CanCollide, c.CanQuery, c.CanTouch, c.CastShadow = true, false, false, false, false
        c.Parent = m
        map[#map + 1] = { src = s, dst = c, col = c.Color }
      end
    end
    if #map == 0 then m:Destroy() return nil end
    m.Parent = world
    nProx += 1
    return { m = m, map = map, vis = true, losT = 0, losOk = true, mode = "color", wrk = v.wrecked == true, th = th == true }
  end
  local function drop(v)
    local P = proxies[v]
    if not P then return end
    proxies[v] = nil
    nProx -= 1
    pcall(function() P.m:Destroy() end)
  end

  -- 这一刻该用什么颜色（主画面的热成像、黑白调色、高亮管不到这一层）
  local function modeNow()
    if G.farSeeMode then return G.farSeeMode end   -- 测试用：强制颜色模式
    local fl = G.fly
    if fl and fl.eo then
      if G.podIr == "whot" then return "white" elseif G.podIr == "bhot" then return "black" end
      return "gray"
    end
    local dr = G.drive
    if dr and dr.sight then
      if dr.mode == 3 then return "white" elseif dr.mode == 4 then return "black" end
    end
    return "color"
  end
  local function paint(P, mode)
    if P.mode == mode then return end
    P.mode = mode
    for _, it in ipairs(P.map) do
      local c = it.col
      if mode == "white" then c = RGB(250, 250, 248)
      elseif mode == "black" then c = RGB(18, 18, 18)
      elseif mode == "gray" then
        local l = math.floor((c.R * 0.299 + c.G * 0.587 + c.B * 0.114) * 255 + 0.5)
        c = RGB(l, l, l)
      end
      it.dst.Color = c
    end
  end

  -- 中间挡没挡着：镜头 → 车身中间、车顶各一条（长距离分段打：一条射线最长 15000 格）
  local function segClear(a, b)
    local d = b - a
    local L = d.Magnitude
    if L < 1 then return true end
    local u = d / L
    local s = 0
    while s < L - 2 do
      local n = math.min(14000, L - 2 - s)
      local hit = workspace:Raycast(a + u * s, u * n, rp)
      if hit then return false end
      s += n
    end
    return true
  end
  local function exclude()
    local ex = {}
    if G.viewFolder then ex[#ex + 1] = G.viewFolder end
    if me.Character then ex[#ex + 1] = me.Character end
    for _, n in ipairs({ "ClientFx", "Marks", "Ents", "OwnAir" }) do   -- FarLod（远处楼的简化替身）不排除：它也挡视线
      local f = workspace:FindFirstChild(n)
      if f then ex[#ex + 1] = f end
    end
    return ex
  end

  -- 先收起来的地方（车被打爆的头一秒多：让火球盖住它）
  local veils = {}
  local function veiled(p, now)
    for i = #veils, 1, -1 do
      local v = veils[i]
      if now > v.till then table.remove(veils, i)
      elseif (v.p - p).Magnitude < v.R then return true end
    end
    return false
  end
  -- 整辆车都露着没有：车身六个点（中间、顶、前、后、左、右）到镜头的视线都没被地形、楼、树、远山、烟挡住
  local function fullyClear(v, piv, camPos)
    local d = v.def or {}
    local H, L, W = d.H or 4, d.L or 12, d.W or 6
    local cf = (typeof(v.cf) == "CFrame") and v.cf or CFrame.new(piv)
    local pts = {
      piv, cf * V(0, H * 0.45, 0),
      cf * V(0, 0, -L * 0.42), cf * V(0, 0, L * 0.42),
      cf * V(-W * 0.42, 0, 0), cf * V(W * 0.42, 0, 0),
    }
    for _, p in ipairs(pts) do
      local ok, clear = pcall(segClear, camPos, p)
      if not (ok and clear) then return false end
      if G.terrainBlocks and G.terrainBlocks(camPos, p) then return false end
    end
    if G.smokeBlocksC and G.smokeBlocksC(camPos, piv) then return false end
    return true
  end
  local exT, sunT = 0, 0
  local flatLit = false   -- 视口现在是不是热像那种满环境光
  local function step(dt)
    local cam = workspace.CurrentCamera
    if not cam then return end
    local camCF, fov = cam.CFrame, cam.FieldOfView
    vcam.CFrame, vcam.FieldOfView = camCF, fov
    sunT -= dt
    if sunT <= 0 then   -- 光照方向跟着太阳（一秒对一次；拿不到太阳方向就照旧）
      sunT = 1
      local okS, sun = pcall(function() return Lighting:GetSunDirection() end)
      if okS and typeof(sun) == "Vector3" and sun.Magnitude > 0.1 then vpf.LightDirection = -sun end
      if not flatLit then   -- 换图、换区块：明暗跟着换
        local a, l = litNow()
        if vpf.Ambient ~= a then vpf.Ambient, vpf.LightColor = a, l end
      end
    end
    local camPos, look = camCF.Position, camCF.LookVector
    local zoomed = fov <= 45
    local cosV = math.cos(math.rad(math.min(fov * 0.5 * 1.9, 85)))   -- 画面对角线的一半再放宽一点
    exT -= dt
    if exT <= 0 then
      exT = 1
      rp.FilterDescendantsInstances = exclude()
    end
    -- 挑：近的先，最多 MAXN 辆
    local want = {}
    for _, v in pairs(G.views or {}) do
      if (v.kind == "veh" or v.kind == "air") and v.model and v.model.Parent then
        local own = (G.drive and G.drive.em == v.em) or (G.fly and G.fly.em == v.em)
        if not own then
          -- 车在哪：View / Fly 每帧摆好的 v.cf（12-03：原来每帧问模型的 GetPivot——没有主零件的模型要现算包围盒，三十辆车一帧三十次）
          local ok, piv = true, nil
          if typeof(v.cf) == "CFrame" then piv = v.cf.Position
          else ok, piv = pcall(function() return v.model:GetPivot().Position end) end
          if ok then
            local rel = piv - camPos
            local d = rel.Magnitude
            if (d > NEAR_ANY or (zoomed and d > NEAR_ZOOM)) and rel:Dot(look) > d * cosV then
              want[#want + 1] = { v, d, piv, d + (v.wrecked and 1e6 or 0) }   -- 残骸排在活着的车后面（满 30 辆时先画活的）
            end
          end
        end
      end
    end
    table.sort(want, function(a, b) return a[4] < b[4] end)
    local keep = {}
    local mode = modeNow()
    local th = mode == "white" or mode == "black"
    -- 热像：视口满环境光、不打方向光（替身整辆一个颜色，不分向阳背光）；彩色、黑白照太阳打光
    if th ~= flatLit then
      flatLit = th
      if th then vpf.Ambient, vpf.LightColor = RGB(255, 255, 255), RGB(0, 0, 0)
      else vpf.Ambient, vpf.LightColor = litNow() end
    end
    local built = false
    for i = 1, math.min(#want, MAXN) do
      local v, d, piv = want[i][1], want[i][2], want[i][3]
      local P = proxies[v]
      if P and (P.wrk ~= (v.wrecked == true) or P.th ~= th) and not built then   -- 刚变成残骸（烧黑、去了贴图）、热像进出：重新拷一份
        drop(v)
        P = nil
      end
      if not P and not built then   -- 一帧最多新建一个替身
        P = build(v, th)
        proxies[v] = P
        built = true
      end
      if P then
        keep[v] = true
        P.losT -= dt
        if P.losT <= 0 then
          P.losT = 0.2 + (i % 5) * 0.02
          P.losOk = fullyClear(v, piv, camPos)
        end
        if P.losOk and not (#veils > 0 and veiled(piv, os.clock())) then
          paint(P, mode)
          for _, it in ipairs(P.map) do
            local s = it.src
            if s.Parent then it.dst.CFrame = s.CFrame end
          end
          if not P.vis then P.vis = true P.m.Parent = world end
        elseif P.vis then
          P.vis = false
          P.m.Parent = nil
        end
      end
    end
    for v in pairs(proxies) do
      if not keep[v] then drop(v) end
    end
  end
  -- 给远处的爆炸（FarBoom.lua）用：同一个视口（零件跟替身按深度互相挡：火球在车前面就盖住车、在车后面就被车挡住）
  G.farSee = {
    world = world, vpf = vpf, mode = modeNow, NEAR_ZOOM = NEAR_ZOOM, NEAR_ANY = NEAR_ANY,
    veil = function(p, R, secs)
      if #veils >= 12 then table.remove(veils, 1) end
      veils[#veils + 1] = { p = p, R = R, till = os.clock() + secs }
    end,
    clear = function(a, b)
      local ok, r = pcall(segClear, a, b)
      return (ok and r) or false
    end,
  }
  if G.frameConn then G.frameConn("FarSee", function(dt) G.try_(step, dt) end)
  else RunService.RenderStepped:Connect(step) end
  G.farSeeStats = function()   -- 测试、性能面板看
    local n, shown = 0, 0
    for _, P in pairs(proxies) do
      n += 1
      if P.vis then shown += 1 end
    end
    return { n = n, shown = shown, mode = modeNow() }
  end
end

return FarSee

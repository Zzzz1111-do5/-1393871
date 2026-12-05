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
  local NEAR_ZOOM, NEAR_ANY, MAXN, MAXP = 1100, 2400, 30, 48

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
  vpf.Ambient = RGB(150, 150, 150)
  vpf.LightColor = RGB(230, 226, 218)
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
  local function build(v)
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
          if SKIP[k.ClassName] or k:IsA("BasePart") then k:Destroy() end
        end
        c.Anchored, c.CanCollide, c.CanQuery, c.CanTouch, c.CastShadow = true, false, false, false, false
        c.Parent = m
        map[#map + 1] = { src = s, dst = c, col = c.Color }
      end
    end
    if #map == 0 then m:Destroy() return nil end
    m.Parent = world
    nProx += 1
    return { m = m, map = map, vis = true, losT = 0, losOk = true, mode = "color", wrk = v.wrecked == true }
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
      if mode == "white" then c = RGB(240, 240, 238)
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
    for _, n in ipairs({ "ClientFx", "Marks", "Ents", "OwnAir", "FarLod" }) do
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
  local exT, sunT = 0, 0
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
    local built = false
    for i = 1, math.min(#want, MAXN) do
      local v, d, piv = want[i][1], want[i][2], want[i][3]
      local P = proxies[v]
      if P and P.wrk ~= (v.wrecked == true) and not built then   -- 刚变成残骸（烧黑、去了贴图）：重新拷一份
        drop(v)
        P = nil
      end
      if not P and not built then   -- 一帧最多新建一个替身
        P = build(v)
        proxies[v] = P
        built = true
      end
      if P then
        keep[v] = true
        P.losT -= dt
        if P.losT <= 0 then
          P.losT = 0.3 + (i % 5) * 0.03
          local top = piv + V(0, (v.def and v.def.H or 4) * 0.6, 0)
          local okA, a = pcall(segClear, camPos, piv)
          local okB, b = pcall(segClear, camPos, top)
          P.losOk = (okA and a) or (okB and b) or false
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

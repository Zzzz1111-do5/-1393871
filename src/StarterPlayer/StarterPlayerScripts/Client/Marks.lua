--!native
--!optimize 2
-- Roblox全面大战场（客户端）——炸弹落点标记（用户：飞机空投炸弹在地面要有标记，方便查看投到哪）
--   开飞机选中炸弹时，按服务器炸弹的算法（Air.lua guideBomb：投出去带着飞机的速度、往下 4 格 / 秒，重力 AD.GRAV、一点阻力）
--   算出落在哪，地上画一个杀伤半径的红圈、中间十字、一道竖光柱（高空也看得见）；制导炸弹锁上了就标在目标上。
--   扔出去的炸弹落地前，地上也一直标着它要落在哪（小一点的圈）。
--   （手雷的抛物线在 Nade.lua，另一个会话做的：按住右键瞄时画，算了弹跳和引信爆点）
--   标记零件都只在本地、不碰撞、不挡射线
local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")

local Marks = {}

function Marks.init(G)
  local AD = require(RS:WaitForChild("AirDefs"))
  local Map = G.Map or require(RS:WaitForChild("Map"))
  local W = G.Config.Weapons
  local me = Players.LocalPlayer
  local V, RGB = Vector3.new, Color3.fromRGB
  local GR = AD.GRAV or 27.5
  local function ground(x, z) return AD.ground and AD.ground(Map, x, z) or Map.ground(x, z) end

  local folder = Instance.new("Folder")
  folder.Name = "Marks"
  folder.Parent = workspace
  local function part(size, color, shape, tr)
    local p = Instance.new("Part")
    if shape then p.Shape = shape end
    p.Size, p.Color = size, color
    p.Material = Enum.Material.Neon
    p.Transparency = tr or 0
    p.Anchored, p.CanCollide, p.CanQuery, p.CanTouch, p.CastShadow = true, false, false, false, false
    p.Parent = nil
    return p
  end
  -- 地上的一个圈：扁圆柱（轴竖着）+ 中间一个亮点
  local function ring(color, tr)
    local disc = part(V(0.3, 10, 10), color, Enum.PartType.Cylinder, tr)
    disc.Name = "MarkRing"
    return disc
  end
  local function placeRing(disc, pos, r)
    disc.Size = V(0.3, r * 2, r * 2)
    disc.CFrame = CFrame.new(pos + V(0, 0.25, 0)) * CFrame.Angles(0, 0, math.pi / 2)
    disc.Parent = folder
  end

  ---------------------------------------------------------------- 炸弹落点

  local bombRing = ring(RGB(255, 60, 40), 0.68)
  local crossA = part(V(0.4, 0.4, 14), RGB(255, 70, 50), nil, 0.1)
  local crossB = part(V(14, 0.4, 0.4), RGB(255, 70, 50), nil, 0.1)
  local beam = part(V(0.6, 160, 0.6), RGB(255, 90, 60), nil, 0.55)
  crossA.Name, crossB.Name, beam.Name = "BombCross", "BombCross", "BombBeam"
  -- 落点改成屏幕上一个大白圈（12-02 用户「投弹改成这样的标记 一个大的白色的圈」+ 战雷截图）：地上那套红圈、十字、光柱不再画——
  --   圈心是炸弹现在投下去的落点，圈约 0.12 屏高、两像素白线（外面一圈很淡的黑边，沙地上也看得清），中间一个小白点
  local mgui = Instance.new("ScreenGui")
  mgui.Name = "BombMark"
  mgui.ResetOnSpawn = false
  mgui.IgnoreGuiInset = true
  mgui.DisplayOrder = 3
  mgui.Parent = me:WaitForChild("PlayerGui")
  local bc = Instance.new("Frame")
  bc.Name = "BombCircle"
  bc.AnchorPoint = Vector2.new(0.5, 0.5)
  bc.BackgroundTransparency = 1
  bc.Visible = false
  bc.Parent = mgui
  do
    local cr = Instance.new("UICorner")
    cr.CornerRadius = UDim.new(0.5, 0)
    cr.Parent = bc
    local sk = Instance.new("UIStroke")
    sk.Color, sk.Thickness, sk.Transparency = Color3.new(1, 1, 1), 2, 0.05
    sk.Parent = bc
    local halo = Instance.new("Frame")   -- 外面一圈很淡的黑边
    halo.Name = "Halo"
    halo.AnchorPoint = Vector2.new(0.5, 0.5)
    halo.Position = UDim2.fromScale(0.5, 0.5)
    halo.Size = UDim2.new(1, 4, 1, 4)
    halo.BackgroundTransparency = 1
    halo.Parent = bc
    local hc = Instance.new("UICorner")
    hc.CornerRadius = UDim.new(0.5, 0)
    hc.Parent = halo
    local hs = Instance.new("UIStroke")
    hs.Color, hs.Thickness, hs.Transparency = Color3.new(0, 0, 0), 1, 0.75
    hs.Parent = halo
    local dot = Instance.new("Frame")
    dot.Name = "Dot"
    dot.AnchorPoint = Vector2.new(0.5, 0.5)
    dot.Position = UDim2.fromScale(0.5, 0.5)
    dot.Size = UDim2.fromOffset(4, 4)
    dot.BackgroundColor3 = Color3.new(1, 1, 1)
    dot.BorderSizePixel = 0
    dot.Parent = bc
    local dc = Instance.new("UICorner")
    dc.CornerRadius = UDim.new(0.5, 0)
    dc.Parent = dot
  end
  -- 地上的落点圈（12-02 晚用户「投弹的准心我要的是 一个在地面上的圈 就是要根据地形要能变动的那个圈」）：
  --   屏幕上那个大白圈收起来，改成画在地上的一圈白色亮线——48 段，每段两头按那一点的地面高度摆（沙丘起伏、坡上整圈跟着弯），
  --   圈的大小就是这颗炸弹的杀伤半径；中间一个贴地的小白点。线按离镜头多远撑粗（至少两个像素，几公里高空也看得清）
  local RING_N = 48
  local segs = {}
  for i = 1, RING_N do
    local q = part(V(0.6, 0.3, 1), Color3.new(1, 1, 1), nil, 0.05)
    q.Name = "BombRingSeg"
    segs[i] = q
  end
  local ctrDot = part(V(1, 1, 1), Color3.new(1, 1, 1), Enum.PartType.Ball, 0.05)
  ctrDot.Name = "BombRingDot"
  local ringOn, ringR, ringW = false, -1, -1
  local rMoveP, rMoveC = {}, {}
  local function hideGroundRing()
    if not ringOn then return end
    ringOn = false
    for _, q in ipairs(segs) do q.Parent = nil end
    ctrDot.Parent = nil
  end
  local function drawGroundRing(c, R)
    local cam = workspace.CurrentCamera
    if not cam then return end
    local pxA = 2 * math.tan(math.rad(cam.FieldOfView) * 0.5) / math.max(cam.ViewportSize.Y, 1)
    local w = math.max(0.6, (c - cam.CFrame.Position).Magnitude * pxA * 2.2)
    if math.abs(w - ringW) > ringW * 0.1 or math.abs(R - ringR) > 0.5 then   -- 粗细、半径变了一成以上才改大小
      ringW, ringR = w, R
      local L = 2 * math.pi * R / RING_N * 1.12
      for _, q in ipairs(segs) do q.Size = V(w, w * 0.4, L + w * 0.5) end
      ctrDot.Size = V(w * 1.8, w * 0.6, w * 1.8)
    end
    local pts = table.create(RING_N)
    local lift = 0.35 + w * 0.2
    for i = 1, RING_N do
      local a = (i - 1) / RING_N * 2 * math.pi
      local x, z = c.X + math.cos(a) * R, c.Z + math.sin(a) * R
      pts[i] = V(x, math.max(ground(x, z), 0) + lift, z)
    end
    for i = 1, RING_N do
      local a, b = pts[i], pts[i % RING_N + 1]
      rMoveP[i], rMoveC[i] = segs[i], CFrame.lookAt((a + b) * 0.5, b)
    end
    rMoveP[RING_N + 1], rMoveC[RING_N + 1] = ctrDot, CFrame.new(c.X, math.max(ground(c.X, c.Z), 0) + lift, c.Z)
    if not ringOn then
      ringOn = true
      for _, q in ipairs(segs) do q.Parent = folder end
      ctrDot.Parent = folder
    end
    workspace:BulkMoveTo(rMoveP, rMoveC, Enum.BulkMoveMode.FireCFrameChanged)
  end
  G.bombRingOn = function() return ringOn end   -- 测试用
  local function hideBomb()
    hideGroundRing()
    if bc.Visible then bc.Visible = false end
    if not (bombRing.Parent or crossA.Parent or crossB.Parent or beam.Parent) then return end   -- 已经收着：不每帧再写一遍（11-27）
    bombRing.Parent, crossA.Parent, crossB.Parent, beam.Parent = nil, nil, nil, nil
  end
  -- 按服务器的炸弹物理往前推，落到地面（或海面）为止；第二个返回值是落下要几秒（Fly.lua 的轰炸瞄准镜、CCRP 用）
  local function bombImpact(p, v)
    local dt = 0.05
    for n = 1, 1200 do
      v += V(0, -GR, 0) * dt
      v = v * (1 - 0.02 * dt)
      local np = p + v * dt
      local g = math.max(ground(np.X, np.Z), 0)
      if np.Y <= g then
        local k = math.clamp((p.Y - g) / math.max(p.Y - np.Y, 1e-3), 0, 1)
        local hit = p:Lerp(np, k)
        return V(hit.X, g, hit.Z), (n - 1 + k) * dt
      end
      p = np
    end
    return V(p.X, math.max(ground(p.X, p.Z), 0), p.Z), 60
  end
  G.bombImpact = bombImpact   -- 测试用

  local function stepBomb()
    local st = G.fly
    if not st or not st.pilot or st.crashed or st.ground or not st.wl or st.bsight then   -- 轰炸瞄准镜里十字就是落点（战雷那样），地上不再画圈
      hideBomb()
      return
    end
    local wid = st.wl[st.wi]
    local w = wid and AD.W[wid]
    if not w or w.kind ~= "bomb" then
      -- 选的是炮：看看挂载里第一种是不是炸弹（F 打的是它）
      for _, wid2 in ipairs(st.wl) do
        local w2 = AD.W[wid2]
        if w2 and w2.kind ~= "gun" then w = w2 break end
      end
    end
    if not w or w.kind ~= "bomb" then
      hideBomb()
      return
    end
    local hit
    local locked = st.lock and st.lockT and st.lockT >= (w.lockTime or 1)
    if w.guided and locked then   -- 制导炸弹锁上了：标在目标上
      local em = st.lock.em
      local root = em and em.Parent and em:FindFirstChild("Root")
      local tp = root and root.CFrame.Position or st.lock.pos
      if tp then hit = V(tp.X, math.max(ground(tp.X, tp.Z), 0), tp.Z) end
    end
    if not hit then
      local cf = st.cf
      local p0 = (cf * CFrame.new(0, -(st.d.H or 4) * 0.35 - 1.5, 0)).Position
      hit = bombImpact(p0, (st.vel or V()) - cf.UpVector * 4)
    end
    G.bombHit = hit   -- 测试用
    if bc.Visible then bc.Visible = false end   -- 屏幕上的大白圈不再画（12-02 晚）
    drawGroundRing(hit, math.max(w.splash or 30, 12))
  end

  -- 目标点（战雷的「兴趣点」，开飞机时选着炸弹按中键标的，Fly.lua 的 st.poi）：地上一个红方框（四条边）、一道细光柱
  local poiParts = {}
  for i = 1, 4 do
    poiParts[i] = part(V(1, 0.5, 1), RGB(255, 60, 50), nil, 0.05)
    poiParts[i].Name = "PoiMark"
  end
  poiParts[5] = part(V(0.5, 220, 0.5), RGB(255, 80, 60), nil, 0.5)
  poiParts[5].Name = "PoiBeam"
  local function stepPoi()
    local st = G.fly
    local p = st and st.pilot and not st.crashed and st.poi
    if not p then
      if poiParts[1].Parent or poiParts[5].Parent then
        for _, q in ipairs(poiParts) do q.Parent = nil end
      end
      return
    end
    local h = 18   -- 方框半边长（格）
    local y = p.Y + 0.6
    poiParts[1].Size, poiParts[1].CFrame = V(h * 2 + 1.2, 0.5, 1.2), CFrame.new(p.X, y, p.Z - h)
    poiParts[2].Size, poiParts[2].CFrame = V(h * 2 + 1.2, 0.5, 1.2), CFrame.new(p.X, y, p.Z + h)
    poiParts[3].Size, poiParts[3].CFrame = V(1.2, 0.5, h * 2 + 1.2), CFrame.new(p.X - h, y, p.Z)
    poiParts[4].Size, poiParts[4].CFrame = V(1.2, 0.5, h * 2 + 1.2), CFrame.new(p.X + h, y, p.Z)
    poiParts[5].CFrame = CFrame.new(p.X, p.Y + 110, p.Z)
    for _, q in ipairs(poiParts) do q.Parent = folder end
  end

  -- 扔出去的炸弹：每颗地上一个小圈，跟着算到落地
  local live = {}   -- [弹编号] = 圈
  local function stepDropped()
    local fs = G.flyingShots or {}
    for id, s in pairs(fs) do
      if s.gb and s.my and s.p and s.v then
        local r = live[id]
        if not r then
          r = ring(RGB(255, 150, 60), 0.6)
          live[id] = r
        end
        local aw = s.w and AD.W[s.w]
        placeRing(r, bombImpact(s.p, s.v), math.max(8, (aw and aw.splash or 30) * 0.45))
      end
    end
    for id, r in pairs(live) do
      if not fs[id] then
        r:Destroy()
        live[id] = nil
      end
    end
  end

  G.frameConn("Marks", function()
    G.try_(stepBomb)
    G.try_(stepDropped)
    G.try_(stepPoi)
  end)
end

return Marks

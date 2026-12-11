--!optimize 2
-- Roblox全面大战场（客户端）——导弹视角
--   用户 11-25「我发射导弹就不要加那个导弹视角小窗了 而是按一个键可以第三人称看跟踪我的导弹就像战雷那样」：
--   发射以后不再自动弹小窗，屏幕下方提示「L 跟踪导弹」；按 L 镜头切到导弹后上方跟着飞（第三人称，追尾），
--   命中 / 没打中以后在落点停一秒半再回到原来的镜头，飞的时候再按一次 L 马上回来。下面原来的小窗代码留着（不再打开）
-- 原注释（用户：继续做导弹视角小窗）：
--   自己开飞机打出去的导弹 / 制导炸弹：右上角开一个小窗，从弹上往目标看——导引头的画面：暗灰的底、目标白热、十字线、
--   目标多远、还剩几秒；导引头视场跟着距离缩（目标在画面里大小差不多，越近越大）
--   Roblox 的小窗（ViewportFrame）画不了地形和别的东西，只把目标的模型复制进去（一次，之后只挪小窗里的镜头）：
--   空中目标背后是天，地面 / 海上目标脚下铺一块暗灰的地；没有目标（没锁定就打的）就顺着弹飞的方向看那块地
--   弹没了：离目标 30 格以内写「命中」，不然「未命中」，停一秒多再关；同时只看最后发的那一枚
local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")

local MslCam = {}

function MslCam.init(G)
  local AD = require(RS:WaitForChild("AirDefs"))
  local me = Players.LocalPlayer
  local pg = me:WaitForChild("PlayerGui")
  local V = Vector3.new
  local RGB = Color3.fromRGB
  local M_PER = AD.M or 2.8
  local function T(k, ...) return G.T(k, ...) end

  local gui = Instance.new("ScreenGui")
  gui.Name = "MslCam"
  gui.ResetOnSpawn = false
  gui.IgnoreGuiInset = true
  gui.DisplayOrder = 8
  gui.Enabled = false
  gui.Parent = pg
  local box = Instance.new("Frame")
  box.Name = "Box"
  box.Size = UDim2.fromOffset(300, 196)
  box.AnchorPoint = Vector2.new(1, 0)
  box.Position = UDim2.new(1, -20, 0, 92)
  box.BackgroundColor3 = RGB(0, 0, 0)
  box.BackgroundTransparency = 0.35
  box.BorderSizePixel = 0
  box.Parent = gui
  local stroke = Instance.new("UIStroke")
  stroke.Color, stroke.Transparency, stroke.Thickness = RGB(150, 255, 170), 0.35, 1
  stroke.Parent = box
  local vpf = Instance.new("ViewportFrame")
  vpf.Name = "View"
  vpf.Size = UDim2.new(1, -8, 1, -30)
  vpf.Position = UDim2.fromOffset(4, 4)
  vpf.BackgroundColor3 = RGB(26, 28, 30)
  vpf.BorderSizePixel = 0
  vpf.Ambient = RGB(170, 170, 170)
  vpf.LightColor = RGB(255, 255, 255)
  vpf.LightDirection = V(-0.3, -1, -0.2)
  vpf.Parent = box
  local vcam = Instance.new("Camera")
  vcam.FieldOfView = 12
  vcam.Parent = vpf
  vpf.CurrentCamera = vcam
  local GREEN = RGB(150, 255, 170)
  local function line(size, pos)
    local f = Instance.new("Frame")
    f.Size, f.Position, f.AnchorPoint = size, pos, Vector2.new(0.5, 0.5)
    f.BackgroundColor3, f.BackgroundTransparency, f.BorderSizePixel = GREEN, 0.25, 0
    f.Parent = vpf
    return f
  end
  -- 十字线（中间留空）
  line(UDim2.fromOffset(26, 1), UDim2.new(0.5, -24, 0.5, 0))
  line(UDim2.fromOffset(26, 1), UDim2.new(0.5, 24, 0.5, 0))
  line(UDim2.fromOffset(1, 18), UDim2.new(0.5, 0, 0.5, -18))
  line(UDim2.fromOffset(1, 18), UDim2.new(0.5, 0, 0.5, 18))
  local function label(name, pos, anchor, align, size, color)
    local l = Instance.new("TextLabel")
    l.Name = name
    l.BackgroundTransparency = 1
    l.Size = UDim2.fromOffset(150, 18)
    l.Position, l.AnchorPoint = pos, anchor
    l.Font = Enum.Font.RobotoMono
    l.TextSize = size or 13
    l.TextColor3 = color or GREEN
    l.TextXAlignment = align
    l.TextStrokeTransparency = 0.6
    l.Text = ""
    l.Parent = box
    return l
  end
  local title = label("Title", UDim2.new(0, 8, 1, -4), Vector2.new(0, 1), Enum.TextXAlignment.Left)
  local winInfo = label("Info", UDim2.new(1, -8, 1, -4), Vector2.new(1, 1), Enum.TextXAlignment.Right)   -- 小窗右下角（12-11 改名：原来和下面跟踪时那一行同名，
  --   G.stepMslCam 里写的是后面那个——跟着导弹时底下那行「弹名 · 马赫数」每帧被「几公里 T-几秒」盖掉）
  local result = label("Result", UDim2.new(0.5, 0, 0.5, -14), Vector2.new(0.5, 0.5), Enum.TextXAlignment.Center, 22, RGB(255, 240, 200))
  result.Size = UDim2.fromOffset(280, 30)
  result.Font = Enum.Font.Roboto

  local cur = nil   -- { id, w, tgt = { em, anchor, cl0 }, clone, ground, t0, done, endAt }

  local function clearView()
    for _, c in ipairs(vpf:GetChildren()) do
      if not c:IsA("Camera") and not (c:IsA("Frame") and c.Name ~= "Model") then c:Destroy() end
    end
  end
  -- 目标的实体：服务器的模型（workspace.Ents 里 EntId 对得上的）；客户端画的那一份（View 的视图）拿来复制
  local function findTarget(tg)
    if not tg then return nil end
    local ents = workspace:FindFirstChild("Ents")
    for _, m in ipairs(ents and ents:GetChildren() or {}) do
      if m:GetAttribute("EntId") == tg then
        local v = G.views and G.views[m]
        local anchor = (v and v.anchor) or m:FindFirstChild("Root")
        return m, v and v.model, anchor
      end
    end
    return nil
  end
  -- 复制一份白热的：去掉贴图、特效、灯，零件刷成亮白（导引头的红外画面）
  local function thermalClone(src)
    local ok, cl = pcall(function() return src:Clone() end)
    if not ok or not cl then return nil end
    for _, d in ipairs(cl:GetDescendants()) do
      if d:IsA("BasePart") then
        if d:IsA("MeshPart") then pcall(function() d.TextureID = "" end) end
        d.Color = RGB(236, 236, 232)
        d.Material = Enum.Material.SmoothPlastic
      elseif d:IsA("SurfaceAppearance") or d:IsA("ParticleEmitter") or d:IsA("Beam") or d:IsA("Trail") or d:IsA("Light") or d:IsA("Decal")
        or d:IsA("BillboardGui") or d:IsA("SurfaceGui") or d:IsA("Sound") or d:IsA("Attachment") then
        d:Destroy()
      end
    end
    cl.Name = "Model"
    return cl
  end
  local function groundPlane(at)
    local p = Instance.new("Part")
    p.Name = "Ground"
    p.Anchored = true
    p.Size = V(6000, 1, 6000)
    p.CFrame = CFrame.new(at.X, math.max(G.Map.ground(at.X, at.Z), 0) - 0.5, at.Z)
    p.Color = RGB(54, 56, 58)
    p.Material = Enum.Material.SmoothPlastic
    p.Parent = vpf
    return p
  end

  function G.onMyShot(e)
    clearView()
    local aw = e.w and AD.W[e.w]
    cur = { id = e.id, w = e.w, t0 = os.clock() }
    title.Text = T("mcam.title", aw and T("aw." .. e.w) or "")
    result.Text = ""
    local em, src, anchor = findTarget(e.tg)
    if em and src and anchor then
      local cl = thermalClone(src)
      if cl then
        cl.Parent = vpf
        local lo, hi = nil, nil   -- 目标多大（各零件的包围盒）：导引头视场按它缩
        for _, d in ipairs(cl:GetDescendants()) do
          if d:IsA("BasePart") and d.Transparency < 1 then
            local c, h = d.Position, d.Size * 0.5
            lo = lo and V(math.min(lo.X, c.X - h.X), math.min(lo.Y, c.Y - h.Y), math.min(lo.Z, c.Z - h.Z)) or (c - h)
            hi = hi and V(math.max(hi.X, c.X + h.X), math.max(hi.Y, c.Y + h.Y), math.max(hi.Z, c.Z + h.Z)) or (c + h)
          end
        end
        cur.tgt = { em = em, anchor = anchor, cl0 = anchor.CFrame, size = math.max(lo and (hi - lo).Magnitude or 0, 8) }
        local p = anchor.Position
        if p.Y - math.max(G.Map.ground(p.X, p.Z), 0) < 40 then groundPlane(p) end   -- 地面、海上的目标：脚下一块地
      end
    end
    if not cur.tgt then groundPlane(e.p) end
    local L = G.hudLayout   -- 右上是小地图（Hud.lua）：镜头框放到它左边
    box.Position = (L and L.radarRight) and UDim2.new(1, -(L.radarX + L.radarSize + 12), 0, L.radarY) or UDim2.new(1, -20, 0, 92)
    -- 11-25：小窗不再自动打开（gui.Enabled 一直关着），只提示按 L 跟踪
    if G.mslFollowHint then G.mslFollowHint() end
  end

  function G.onShotEnd(id, s)
    if not cur or cur.id ~= id or cur.done then return end
    cur.done, cur.endAt = true, os.clock() + 1.3
    local hit = false
    local t = cur.tgt
    if t and t.anchor and t.anchor.Parent then hit = (t.anchor.Position - s.p).Magnitude < 30 end
    result.Text = T(hit and "mcam.hit" or "mcam.miss")
    result.TextColor3 = hit and RGB(255, 236, 170) or RGB(200, 210, 210)
  end
  G.mslCamState = function() return cur end   -- 测试用

  ---------------------------------------------------------------- 按 L 跟踪自己的导弹（第三人称追尾）
  local UIS = game:GetService("UserInputService")
  local RunService = game:GetService("RunService")
  local hintGui = Instance.new("ScreenGui")
  hintGui.Name = "MslFollow"
  hintGui.ResetOnSpawn = false
  hintGui.IgnoreGuiInset = true
  hintGui.DisplayOrder = 9
  hintGui.Parent = pg
  local TH = G.Theme
  local hint = Instance.new("TextLabel")
  hint.Name = "Hint"
  hint.AnchorPoint = Vector2.new(0.5, 1)
  hint.Position = UDim2.new(0.5, 0, 1, -150)
  hint.Size = UDim2.fromOffset(260, 26)
  hint.BackgroundColor3, hint.BackgroundTransparency, hint.BorderSizePixel = RGB(8, 10, 12), 0.35, 0
  hint.Font = (TH and TH.F.bold) or Enum.Font.Roboto
  hint.TextSize = 15
  hint.TextColor3 = RGB(236, 238, 236)
  hint.TextStrokeTransparency = 0.5
  hint.Visible = false
  hint.Parent = hintGui
  -- 跟着导弹飞的时候画面下方一行：弹名 · 马赫数 / 公里每时（12-01 晚「观察导弹视角……主要在视觉效果上」：战雷的武器镜头下面写着弹和速度）
  local info = hint:Clone()
  info.Name = "Info"
  info.Size = UDim2.fromOffset(340, 24)
  info.Position = UDim2.new(0.5, 0, 1, -118)
  info.TextSize = 14
  info.BackgroundTransparency = 0.5
  info.Parent = hintGui
  -- 12-11 B 第七十八包（用户「这游戏整体还需要打磨 画面等一系列的 以及导弹视角」；老账「切到导弹视角更顺滑」）：
  --   · 切进去、切回来不再一下跳过去：镜头 0.45 秒从原来的位置飞到弹后面（视场一起变），弹没了在落点停一会儿以后 0.6 秒飞回原来的镜头
  --     （回去的那一段每帧拿别的镜头——开车 / 开飞机 / 步兵——这一帧摆好的位置当终点：车、飞机还在动也接得上）
  --   · 镜头不钻地、不让山包 / 楼挡住弹（同阵亡镜头：从弹往镜头打一条射线，碰到就挪到碰到的地方前面；再垫在地面以上）
  --   · 平滑按帧时间算（1 − e^(−k·dt)），帧率高低一个样；越快视场越宽一点（马赫 0.8 → 3：55° → 64°），有速度感
  --   · 停在落点那一会儿镜头慢慢往后上方退，看得清爆炸；跟着的时候阵亡了：马上让给阵亡镜头
  --   · 跟着的时候下了车（或者本来就是步兵打的）：结束时把镜头类型还回去（原来一直是 Scriptable，人物镜头卡住不动）
  --   · 开车打的也能跟（原来只认自己开的飞机：Fx.lua 的 mine 只比 G.fly.id）——M-SHORAD 的地狱火 / 毒刺、陶式、M270 的火箭弹……
  local BLEND_IN, BLEND_OUT, HOLD = 0.45, 0.6, 1.6
  local function ease(x)   -- 0～1 的平滑起止（smoothstep）
    x = math.clamp(x, 0, 1)
    return x * x * (3 - 2 * x)
  end
  local follow = nil   -- 跟着的那一枚：{ id, last 弹的位置, dir 平滑后的朝向, yaw / pitch 鼠标绕弹转的角度, L 弹长, off 镜头相对弹, camCF, fov,
  --                     t0 / fromCF / fromFov 切进来的起点, outCF / fovOut 这一帧实际摆的, endAt 弹没了以后停到几时, camType0, inVeh }
  local ret = nil      -- 切回原来的镜头：{ t0, fromCF, fromFov }
  local hintUntil = 0
  function G.mslFollowHint()
    hintUntil = os.clock() + 4
    hint.Text = T("mcam.followHint")
    hint.Visible = true
  end
  local function liveShot() return cur and not cur.done and G.flyingShots and G.flyingShots[cur.id] end
  G.mslFollowAvail = function() return liveShot() ~= nil or follow ~= nil end   -- Interior.lua：座舱里 L 是灯光，有弹在飞时让给这里
  G.mslFollowing = function() return follow ~= nil end
  G.mslCamFollowState = function() return follow, ret end   -- 测试用
  local rpC = RaycastParams.new()
  rpC.FilterType = Enum.RaycastFilterType.Include
  -- 镜头不钻地、不让山包 / 楼挡住弹：从弹（往上抬一点）往镜头打一条射线，碰到就挪到碰到的地方前面；再垫在看得见的地面以上 2.5 格
  local function clearCam(focus, camP)
    local m = workspace:FindFirstChild("Map")
    rpC.FilterDescendantsInstances = m and { workspace.Terrain, m } or { workspace.Terrain }
    local o = focus + V(0, 1.5, 0)
    local d = camP - o
    if d.Magnitude > 0.5 then
      local ok, hit = pcall(function() return workspace:Raycast(o, d, rpC) end)
      if ok and hit and not (hit.Instance and hit.Instance.Name == "Bound") then   -- 交战区四周看不见的墙不算
        camP = o + d.Unit * math.max(1.5, (hit.Position - o).Magnitude - 1.2)
      end
    end
    local gy = G.camGroundAt and G.camGroundAt(camP.X, camP.Z, camP.Y) or (G.Map and G.Map.ground(camP.X, camP.Z)) or -1e9
    if camP.Y < gy + 2.5 then camP = V(camP.X, gy + 2.5, camP.Z) end
    return camP
  end
  G.mslCamClear = clearCam   -- 测试用
  local function humanoid()
    local ch = me.Character
    return ch and ch:FindFirstChildOfClass("Humanoid")
  end
  -- 结束跟踪：instant 不飞回去（阵亡镜头要马上接手）
  local function stopFollow(instant)
    if not follow then return end
    local s0 = G.flyingShots and G.flyingShots[follow.id]
    if s0 then s0.camFollow = nil end
    local cam = workspace.CurrentCamera
    local menu = G.menuShown and G.menuShown()
    -- 跟着的时候下了车 / 本来就是步兵：镜头类型还回去（跟的时候一直摆成 Scriptable；开车、开飞机的那边自己每帧摆，不用管）
    if cam and not menu and cam.CameraType == Enum.CameraType.Scriptable and G.drive == nil and G.fly == nil then
      local t0 = follow.camType0
      local hum = humanoid()
      if hum and hum.Health > 0 and (follow.inVeh or (t0 and t0 ~= Enum.CameraType.Scriptable)) then
        local want = (t0 and t0 ~= Enum.CameraType.Scriptable) and t0 or Enum.CameraType.Custom
        pcall(function()
          cam.CameraType = want
          if want == Enum.CameraType.Custom then cam.CameraSubject = hum end
        end)
      end
    end
    if not instant and not menu and follow.outCF then
      ret = { t0 = os.clock(), fromCF = follow.outCF, fromFov = follow.fovOut or 55 }
    else
      ret = nil
    end
    follow = nil
    info.Visible = false
  end
  G.mslFollowStop = stopFollow   -- 测试用
  UIS.InputBegan:Connect(function(io, gp)
    if gp or io.KeyCode ~= Enum.KeyCode.L then return end
    if follow then
      stopFollow(false)
      return
    end
    local s = liveShot()
    if s then
      local cam = workspace.CurrentCamera
      follow = { id = cur.id, last = s.p, dir = (s.v and s.v.Magnitude > 1) and s.v.Unit or Vector3.new(0, 0, -1), yaw = 0, pitch = 0,
        L = (s.half and s.half * 2) or 10, w = s.w, sp = s.v and s.v.Magnitude or 0, t0 = os.clock(),
        fromCF = cam and cam.CFrame, fromFov = cam and cam.FieldOfView, camType0 = cam and cam.CameraType,
        inVeh = G.drive ~= nil or G.fly ~= nil, tgA = cur.tgt and cur.tgt.anchor, snapN = s.snapN }
      ret = nil
      s.camFollow = true   -- MslSmoke：跟着看的这一枚不撒烟团（镜头贴在弹后面，等于钻在自己的烟里飞：一条白带、还卡）；烟绳近的那一截藏起来
      hint.Visible = false
    end
  end)
  -- 跟着导弹的镜头（12-03 用户「按l跟着导弹的时候 导弹是一下一下往前走的 不顺滑」）：镜头在主循环里紧跟着 Fx 算（G.stepMslCam，和弹挪到的位置是同一帧），
  --   渲染步骤最后（Last + 5）只把算好的再摆一次（压住别的镜头）；切进来、切回去的那一段也在这里混
  local function applyCam()
    local cam = workspace.CurrentCamera
    if not cam then return end
    if follow and follow.camCF then
      if cam.CameraType ~= Enum.CameraType.Scriptable then cam.CameraType = Enum.CameraType.Scriptable end
      local cf, fov = follow.camCF, follow.fov or 55
      local b = (os.clock() - follow.t0) / BLEND_IN
      if b < 1 and follow.fromCF then   -- 切进来：从原来的镜头飞到弹后面
        local e = ease(b)
        local f0 = follow.fromFov or fov
        cf = follow.fromCF:Lerp(cf, e)
        fov = f0 + (fov - f0) * e
      end
      follow.outCF, follow.fovOut = cf, fov
      cam.CFrame = cf
      if math.abs(cam.FieldOfView - fov) > 1e-3 then cam.FieldOfView = fov end
    elseif ret then   -- 切回去：终点是别的镜头这一帧摆好的（开车 / 开飞机 / 步兵）
      local b = (os.clock() - ret.t0) / BLEND_OUT
      if b >= 1 or (G.deathFxOn and G.deathFxOn()) then
        ret = nil
        return
      end
      -- 一帧里会来两次（主循环 G.stepMslCam 一次、渲染最后又一次）：这一帧混过了、别人没再动过镜头就不再混（不然混两遍，回得慢）
      local want = cam.CFrame
      if ret.lastOut and want == ret.lastOut then return end
      local e = ease(b)
      local out = ret.fromCF:Lerp(want, e)
      cam.CFrame = out
      cam.FieldOfView = ret.fromFov + (cam.FieldOfView - ret.fromFov) * e
      ret.lastOut = out
    end
  end
  local function followStep(dt)
    if hint.Visible and os.clock() > hintUntil then hint.Visible = false end
    if not follow then return end
    if G.deathFxOn and G.deathFxOn() then   -- 阵亡了：马上让给阵亡镜头（它自己记镜头类型、自己还原）
      stopFollow(true)
      return
    end
    local s = G.flyingShots and G.flyingShots[follow.id]
    local tNow = os.clock()
    if s then
      -- 服务器校正差太远、弹一下跳过去（Fx.lua fixShot 的 s.snapN）：镜头不跟着瞬移——相对弹的偏移改成镜头原来的位置，下面按偏移平滑慢慢追上去
      if follow.snapN ~= s.snapN then
        if follow.camCF then follow.off = follow.camCF.Position - s.p end
        follow.snapN = s.snapN
      end
      follow.last = s.p
      if s.v and s.v.Magnitude > 1 then
        follow.dir = follow.dir:Lerp(s.v.Unit, 1 - math.exp(-dt * 6)).Unit
        follow.sp = s.v.Magnitude
      end
    elseif not follow.endAt then
      follow.endAt = tNow + HOLD   -- 弹没了：在落点停一会儿（镜头慢慢往后上方退，看清爆炸），再飞回去
    end
    if follow.endAt and tNow >= follow.endAt then
      stopFollow(false)
      return
    end
    local cam = workspace.CurrentCamera
    if not cam then return end
    local dir = follow.dir
    -- 战雷的武器镜头（12-01 晚「观察导弹视角……主要在视觉效果上」）：贴着弹后上方，弹和尾焰占画面一大块；离多远按弹长；
    -- 12-02 用户「导弹视角我要能移动视野」：鼠标直接绕着弹转（不用按住右键）；飞机 / 炮塔这时不吃鼠标（Fly / Drive 看 G.mslFollowing）
    do
      local md = (G.mouseDelta and G.mouseDelta(false)) or UIS:GetMouseDelta()
      follow.yaw = follow.yaw - md.X * 0.006
      follow.pitch = math.clamp(follow.pitch - md.Y * 0.006, -1.2, 1.2)
    end
    local L = follow.L or 10
    local back, up = L * 1.6 + 6, L * 0.32 + 2.2
    if follow.endAt then   -- 停在落点：慢慢往后上方退（停的那 1.6 秒退到 1.8 倍远、高出十来格）
      local k = 1 + (tNow - (follow.endAt - HOLD)) * 0.5
      back, up = back * k, up * k + (k - 1) * 8
    end
    local base = CFrame.lookAt(Vector3.zero, dir)   -- 弹的朝向：+Z 朝后、+Y 朝上
    local orbit = base * CFrame.Angles(0, follow.yaw, 0) * CFrame.Angles(follow.pitch, 0, 0)
    local wantOff = orbit:VectorToWorldSpace(Vector3.new(0, up, back))
    -- 镜头相对弹的位置平滑（原来按世界坐标插值：弹一秒飞两千多格，镜头拖在后面一两百格，看着像没跟上）
    follow.off = follow.off and follow.off:Lerp(wantOff, 1 - math.exp(-dt * 10)) or wantOff
    local camP = clearCam(follow.last, follow.last + follow.off)
    follow.camCF = CFrame.lookAt(camP, follow.last + dir * L * 1.5)
    local mach = (follow.sp or 0) / M_PER / 340
    local fovWant = 55 + 9 * math.clamp((mach - 0.8) / 2.2, 0, 1)
    follow.fov = follow.fov and (follow.fov + (fovWant - follow.fov) * (1 - math.exp(-dt * 3))) or fovWant
    applyCam()
    -- 下面一行：弹名 · 马赫数 / 公里每时（弹没了就停在最后那个数）；知道打谁的：离目标还有多远
    if s and s.v then
      local mps = s.v.Magnitude / M_PER
      local name = G.T and follow.w and G.T("aw." .. follow.w) or ""
      if name == ("aw." .. tostring(follow.w)) then name = "" end
      local txt = string.format("%s%sM %.1f    %d km/h", name, (name ~= "") and "    " or "", mps / 340, math.floor(mps * 3.6 + 0.5))
      local a = follow.tgA
      if a and a.Parent then txt = txt .. string.format("    %.1f km", (a.Position - s.p).Magnitude / M_PER / 1000) end
      info.Text = txt
      info.Visible = true
    end
  end
  pcall(function()
    RunService:BindToRenderStep("IAMslFollow", Enum.RenderPriority.Last.Value + 5, function()
      if follow or ret then applyCam() end
    end)
  end)

  function G.stepMslCam(dt)
    followStep(dt or 1 / 60)
    if ret and not follow then applyCam() end   -- 飞回去：别的镜头（开车 / 开飞机）在主循环里先摆好了，这里接着混
    if not cur then return end
    if cur.done then
      if os.clock() >= cur.endAt then
        cur = nil
        gui.Enabled = false
        clearView()
      end
      return
    end
    local s = G.flyingShots and G.flyingShots[cur.id]
    if not s then return end
    local p = s.p
    local t = cur.tgt
    if t and t.anchor and t.anchor.Parent then
      local a = t.anchor.CFrame
      local tp = a.Position
      local dist = (tp - p).Magnitude
      -- 小窗里的目标一直摆在复制时的位置：把「弹看目标」换到那个位置上（目标转了、动了，镜头跟着相对地转）
      local camWorld = CFrame.lookAt(p, tp)
      vcam.CFrame = t.cl0 * a:Inverse() * camWorld
      vcam.FieldOfView = math.clamp(math.deg(2 * math.atan(t.size * 1.6 / math.max(dist, 1))), 2, 50)
      local close = (s.v and s.v.Magnitude or 0)
      winInfo.Text = string.format("%.1f km  T-%.1f", dist / M_PER / 1000, dist / math.max(close, 1))
    else
      local fwd = (s.v and s.v.Magnitude > 1) and s.v.Unit or V(0, -1, 0)
      vcam.CFrame = CFrame.lookAt(p, p + fwd)
      vcam.FieldOfView = 30
      winInfo.Text = T("mcam.noTgt")
    end
  end
end

return MslCam

--!optimize 2
-- 识别图（用户 12-27「现在整套ui缺了那种硬核拟真坦克类游戏的感觉」）：技术手册里那种黑轮廓——发黄的资料纸上，左边侧面、右边正面（飞机是俯视），
--   同一个比例，下面各一条尺寸线写长、宽，右边写高。轮廓就是游戏里这辆车自己的模型（ViewportFrame，压成纯黑），尺寸从模型量，不用任何上传的图
--   G.vehProfile(父物体) → { f, show(科技树条目, 宽, 高) }；做好的几套轮廓留着，来回换车不重做
local RS = game:GetService("ReplicatedStorage")
local VehProfile = {}

function VehProfile.init(G)
  local K, TH = G.Kit, G.Theme
  if not (K and TH) then return end
  local VD = require(RS:WaitForChild("VehDefs"))
  local AD = require(RS:WaitForChild("AirDefs"))
  local TT = require(RS:WaitForChild("TechTree"))
  local VM = require(script.Parent:WaitForChild("VehModels"))
  local okA, AM = pcall(function() return require(script.Parent:WaitForChild("AirModels", 5)) end)
  local RGB, V3, CF = Color3.fromRGB, Vector3.new, CFrame.new
  local M = AD.M or 2.8
  local PAPER, INK = RGB(150, 146, 125), RGB(24, 25, 20)
  local FOV = 2   -- 几乎没有透视：像图纸

  -- 一辆车 → 两份压黑的模型 + 各自的外形（studs）：侧面（车头朝左）、正面 / 俯视
  local function makeShape(it)
    local d = VD.get(it.play)
    local model, air = nil, nil
    if d then
      local ok, m = pcall(VM.build, d, "atk", nil, TT.paint(it))
      if not (ok and m) then return nil end
      pcall(VM.pose, m, d)
      model = m.model
    else
      air = AD.get(it.play, it.key)
      if not (air and okA and AM) then return nil end
      local ok, m = pcall(AM.build, air, "atk", AD.presetLoad(air))
      if not (ok and m) then return nil end
      pcall(AM.pose, m, CF(), { gear = 1, thr = 0 }, 0)
      model = m.model
    end
    if not model then return nil end
    local lo, hi = V3(1, 1, 1) * 1e9, V3(1, 1, 1) * -1e9
    local n = 0
    for _, p in ipairs(model:GetDescendants()) do
      if p:IsA("BasePart") then
        local a, b, c = p.Size.X, p.Size.Y, p.Size.Z
        local long, mid = math.max(a, b, c), math.max(math.min(a, b), math.min(math.max(a, b), c))
        if p.Transparency > 0.85 or (d and long > 4 and mid < 0.3) then   -- 看不见的块、天线
          p.Transparency = 1
        else
          p.Transparency, p.CastShadow, p.Anchored = 0, false, true
          local r, u, l, q = p.CFrame.RightVector, p.CFrame.UpVector, p.CFrame.LookVector, p.CFrame.Position
          local ex = V3(math.abs(r.X) * a + math.abs(u.X) * b + math.abs(l.X) * c, math.abs(r.Y) * a + math.abs(u.Y) * b + math.abs(l.Y) * c,
            math.abs(r.Z) * a + math.abs(u.Z) * b + math.abs(l.Z) * c) / 2
          lo, hi = lo:Min(q - ex), hi:Max(q + ex)
          n += 1
        end
      elseif p:IsA("ParticleEmitter") or p:IsA("Beam") or p:IsA("Trail") or p:IsA("Light") or p:IsA("Decal") or p:IsA("SurfaceAppearance") or p:IsA("Highlight") then
        p:Destroy()
      end
    end
    if n == 0 then model:Destroy() return nil end
    local two = model:Clone()
    -- 第二份：地面车、直升机转成车头朝镜头（−Z → −X）；喷气机翻成俯视（+Y → −X）
    local top = air ~= nil and air.kind == "jet"
    local rot = top and CFrame.Angles(0, 0, math.pi / 2) or CFrame.Angles(0, math.pi / 2, 0)
    for _, p in ipairs(two:GetDescendants()) do if p:IsA("BasePart") then p.CFrame = rot * p.CFrame end end
    local s = hi - lo
    return { a = model, b = two, top = top, size = s,
      aLo = lo.Z, aW = s.Z, aY = lo.Y, aH = s.Y,
      bLo = top and lo.Z or -hi.X, bW = top and s.Z or s.X, bY = top and lo.X or lo.Y, bH = top and s.X or s.Y }
  end

  local cache, order = {}, {}
  local function shapeOf(it)
    local c = cache[it.key]
    if c == nil then
      c = makeShape(it) or false
      cache[it.key] = c
      order[#order + 1] = it.key
      if #order > 6 then   -- 只留最近几套
        local k = table.remove(order, 1)
        local old = cache[k]
        cache[k] = nil
        if old then old.a:Destroy() old.b:Destroy() end
      end
    end
    return c or nil
  end

  G.vehProfile = function(parent)
    local f = K.mk("Frame", parent, "Profile", 1)
    f.BackgroundColor3, f.ClipsDescendants, f.Visible = PAPER, true, false
    TH.corner(f, 2)
    local g = Instance.new("UIGradient")   -- 纸边压暗一点
    g.Rotation, g.Color = 90, ColorSequence.new({ ColorSequenceKeypoint.new(0, RGB(206, 206, 206)), ColorSequenceKeypoint.new(0.2, RGB(240, 240, 240)),
      ColorSequenceKeypoint.new(0.75, RGB(236, 236, 236)), ColorSequenceKeypoint.new(1, RGB(190, 190, 190)) })
    g.Parent = f
    local grain = K.tex(f, K.TX.noise, "Grain", 0, 0.93, Color3.new(0, 0, 0))
    grain.ScaleType, grain.TileSize = Enum.ScaleType.Tile, UDim2.fromOffset(64, 64)
    local vp = Instance.new("ViewportFrame")
    vp.Name = "Shape"
    vp.BackgroundTransparency, vp.ZIndex, vp.Size = 1, 2, UDim2.fromScale(1, 1)
    vp.ImageColor3, vp.Ambient, vp.LightColor = Color3.new(0, 0, 0), Color3.new(0, 0, 0), Color3.new(0, 0, 0)
    vp.ImageTransparency = 0.14
    vp.Parent = f
    local cam = Instance.new("Camera")
    cam.FieldOfView = FOV
    cam.Parent = vp
    vp.CurrentCamera = cam
    local ink = K.mk("Frame", f, "Ink", 3)
    ink.Size, ink.BackgroundTransparency = UDim2.fromScale(1, 1), 1
    local shown, token = nil, 0

    local function line(x, y, w, h, t)
      local l = K.mk("Frame", ink, "Ln", 1)
      l.Position, l.Size, l.BackgroundColor3, l.BackgroundTransparency = UDim2.fromOffset(x, y), UDim2.fromOffset(w, h), INK, t or 0.35
      return l
    end
    local function label(str, x, y, w, al)
      local t = K.text(ink, str, 11, INK, UDim2.fromOffset(w, 13), UDim2.fromOffset(x, y), al or Enum.TextXAlignment.Center, "num")
      t.Name, t.ZIndex, t.TextTransparency = "Dim", 3, 0.1
      return t
    end
    -- 横的尺寸线：两头短竖线，中间留出数字的空
    local function dimH(x0, x1, y, str)
      line(x0, y - 4, 1, 8)
      line(x1, y - 4, 1, 8)
      local w = math.min(#str * 6 + 8, math.max(0, x1 - x0 - 8))
      local mid = (x0 + x1) / 2
      line(x0, y, math.max(0, mid - w / 2 - x0), 1)
      line(mid + w / 2, y, math.max(0, x1 - mid - w / 2), 1)
      label(str, mid - 40, y - 7, 80)
    end

    local function draw(it, W, H)
      local s = shapeOf(it)
      ink:ClearAllChildren()
      if shown then shown.a.Parent, shown.b.Parent = nil, nil end
      shown = s
      if not s then return end
      s.a.Parent, s.b.Parent = vp, vp
      -- 版面（像素）：左右各 14，两张图中间隔 26，右边 34 写高；下面 20 给尺寸线
      local PL, GAP, PR, PT, PB = 14, 26, 36, 10, 21
      local h = math.max(s.aH, s.bH)
      local k = math.min((W - PL - GAP - PR) / (s.aW + s.bW), (H - PT - PB) / h)   -- 一格几像素
      local used = (s.aW + s.bW) * k + GAP
      local x0 = PL + (W - PL - PR - used) / 2
      local yg = H - PB   -- 地面线
      local xb = x0 + s.aW * k + GAP
      -- 世界里：横 = Z、竖 = Y；镜头在 −X 往 +X 看（右手是 +Z）。让侧面那份的左下角落在 (x0, yg)
      local zc, yc = s.aLo + (W / 2 - x0) / k, s.aY + (yg - H / 2) / k
      local shift = CF(0, s.aY - s.bY, (s.aLo + (xb - x0) / k) - s.bLo)
      if s.at ~= shift then
        local mv = s.at and shift * s.at:Inverse() or shift
        for _, p in ipairs(s.b:GetDescendants()) do if p:IsA("BasePart") then p.CFrame = mv * p.CFrame end end
        s.at = shift
      end
      local dist = (H / k / 2) / math.tan(math.rad(FOV) / 2)
      local eye = V3(-dist, yc, zc)
      cam.CFrame = CFrame.lookAt(eye, eye + V3(1, 0, 0))
      local ax1, bx1 = x0 + s.aW * k, xb + s.bW * k
      if not s.top then line(x0 - 6, yg, bx1 - x0 + 12, 1, 0.55) end   -- 地面线
      dimH(math.floor(x0), math.floor(ax1), yg + 11, string.format("%.1f m", s.size.Z / M))
      dimH(math.floor(xb), math.floor(bx1), yg + 11, string.format("%.1f m", (s.top and s.size.Z or s.size.X) / M))
      -- 高（飞机俯视那张写翼展）
      local top0, bot = yg - s.bH * k, yg
      local x = math.floor(bx1 + 9)
      line(x - 4, math.floor(top0), 8, 1)
      line(x - 4, math.floor(bot), 8, 1)
      line(x, math.floor(top0), 1, math.max(1, math.floor(bot - top0)))
      label(string.format("%.1f", (s.top and s.size.X or s.size.Y) / M), x + 5, (top0 + bot) / 2 - 7, 30, Enum.TextXAlignment.Left)
    end

    local o = { f = f }
    function o.show(it, W, H)
      local id = it.key .. "|" .. W .. "x" .. H
      if o.id == id then return end
      o.id = id
      token += 1
      local my = token
      local function go()
        if token ~= my then return end
        local ok, err = pcall(draw, it, W, H)
        if not ok then warn("[识别图] " .. tostring(err)) end
      end
      if cache[it.key] ~= nil or (K.still and K.still()) then go()
      else   -- 第一次要搭模型：晚一拍，连着翻几辆的时候不白搭
        ink:ClearAllChildren()
        if shown then shown.a.Parent, shown.b.Parent = nil, nil shown = nil end
        task.delay(0.15, go)
      end
    end
    return o
  end
end

return VehProfile

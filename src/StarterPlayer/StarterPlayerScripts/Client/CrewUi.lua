--!optimize 2
-- 机库的「乘员」页（用户 12-27 贴着乘员窗口的截图说「这个做的不好」：原来是一张五行的表，看不出这些人在车里干什么）
--   左边：这辆车的透视图——车体半透明，乘员坐在各自的位置上（人形、位置同按 X 的透视：XrayOwn / WtDamage），中间是炮闩、座圈、瞄准镜；
--     每个人头上引一条线到一块牌子：什么岗位、他管的那一项几级。左键拖动转、滚轮远近
--   右边：等级、经验、技能点；五项技能写这辆车现在的真实数值和升一级以后的数值（装填几秒、炮塔一秒几度、车体一秒几度、接一条履带几秒、每个人的血量）
--   指着一项，图里管它的人亮起来；指着一个人的牌子，他管的那一项亮起来
--   TechUI.lua 调 CrewUi.build(G, H, A)：A = { root, tree = function() return 存档 end, act, nm, mobile }；返回 open(系, 第几位, 车), refresh()
local RS = game:GetService("ReplicatedStorage")
local UIS = game:GetService("UserInputService")
local RunService = game:GetService("RunService")

local CrewUi = {}

function CrewUi.build(G, H, A)
  local K, TH = G.Kit, G.Theme
  local TT = require(RS:WaitForChild("TechTree"))
  local VD = require(RS:WaitForChild("VehDefs"))
  local AD = require(RS:WaitForChild("AirDefs"))
  local WC = require(RS:WaitForChild("WtCrew"))
  local WM = require(RS:WaitForChild("WtMods"))
  local VM = require(script.Parent:WaitForChild("VehModels"))
  local XR = require(script.Parent:WaitForChild("XrayOwn"))
  local RGB, V3, CF = Color3.fromRGB, Vector3.new, CFrame.new
  local TEXT, DIM, FAINT, GOOD, GOLD = TH.C.TEXT, TH.C.MUTE, TH.C.FAINT, TH.C.GOOD, TH.C.WARN
  local mobile = A.mobile
  local function L(a, b) return G.L(a, b) end
  local function T(k, fb)
    local s = G.T and G.T(k)
    return (s and s ~= k) and s or fb
  end
  local function fmtNum(n)
    local s = tostring(math.floor(n + 0.5))
    local r = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
    return (r:gsub("^,", ""))
  end

  local W, Hh = mobile and 940 or 1120, mobile and 470 or 604
  local layer, card = K.dialog(A.root, "Crew", W, Hh)
  G.crewGui = layer   -- Workshop.lua、测试用
  H.addDialog(card, W, Hh)
  local fu = K.frameUp(card, { icon = "crew", title = L("乘员", "Crew"), sub = "", close = function() layer.Visible = false end })
  local RW = mobile and 420 or 464   -- 右边一栏的宽

  ---------------------------------------------------------------- 左边：透视图
  local bay = K.mk("Frame", card, "Bay", 1)
  bay.Size, bay.Position, bay.ClipsDescendants = UDim2.new(1, -(RW + 44), 1, -76), UDim2.fromOffset(16, 60), true
  K.skin(bay, "well", { hi = false, t = 0.05, line = Color3.new(1, 1, 1), lineT = 0.9 })
  K.pool(bay, UDim2.fromScale(1.1, 1.2), UDim2.fromScale(0.5, 0.6), RGB(206, 214, 216), 0.76, 0)
  local vp = Instance.new("ViewportFrame")
  vp.Name = "CrewView"
  vp.Size, vp.BackgroundTransparency, vp.BorderSizePixel, vp.Active = UDim2.fromScale(1, 1), 1, 0, true
  vp.Ambient, vp.LightColor, vp.LightDirection = RGB(118, 121, 124), RGB(150, 146, 138), V3(-0.5, -1, -0.35)
  vp.Parent = bay
  local cam = Instance.new("Camera")
  cam.FieldOfView = 30
  cam.Parent = vp
  vp.CurrentCamera = cam
  local tags = K.mk("Frame", bay, "Tags", 2)
  tags.Size, tags.BackgroundTransparency = UDim2.fromScale(1, 1), 1
  local av = { yaw = math.pi - 0.95, pitch = 0.3, dist = 50, at = V3(0, 4, 0), dirty = true, drag = false }
  local COL = { man = RGB(188, 184, 172), dim = RGB(104, 104, 100), lit = GOLD, inner = RGB(84, 90, 94), hull = RGB(146, 156, 162) }

  -- 哪个岗位管哪一项；维修、耐力是全车人的事。没有装填手的车（自动装弹机）装填归炮长按着选弹
  local JOB = { drv = "drive", gnr = "aim", ldr = "load", cmd = "repair", agl = "aim", aglL = "aim", aglR = "aim" }
  local men = {}      -- { role, job = { [技能] = true }, parts, head（世界坐标）, tag, … }
  local hot = nil     -- 亮着的那一项
  local rows = {}
  local at = nil      -- { nat, slot, key }

  local function crewOfSlot()
    local t = A.tree()
    local c = at and t.crew and t.crew[at.nat] and t.crew[at.nat][tostring(at.slot)]
    return c or { xp = 0, sk = {} }
  end
  local function paintMen()
    for _, m in ipairs(men) do
      local on = hot and (m.job[hot] or hot == "repair" or hot == "vital")
      local c = on and COL.lit or (hot and COL.dim or COL.man)
      for _, q in ipairs(m.parts) do q[1].Color = (q[2] <= 1) and Color3.new(0, 0, 0):Lerp(c, q[2]) or c:Lerp(Color3.new(1, 1, 1), q[2] - 1) end
      if m.tag then
        m.stroke.Color, m.stroke.Transparency = on and GOLD or Color3.new(1, 1, 1), on and 0 or 0.86
        m.name.TextColor3 = (hot and not on) and DIM or TEXT
        for _, l in ipairs(m.lines) do l.BackgroundColor3, l.BackgroundTransparency = on and GOLD or RGB(200, 204, 206), on and 0.1 or 0.55 end
        m.dot.BackgroundColor3 = on and GOLD or RGB(200, 204, 206)
      end
    end
    for k, r in pairs(rows) do r.lit(hot == k) end
  end
  local function setHot(k)
    if hot == k then return end
    hot = k
    paintMen()
  end

  local function clearView()
    for _, c in ipairs(vp:GetChildren()) do if c ~= cam then c:Destroy() end end
    for _, c in ipairs(tags:GetChildren()) do c:Destroy() end
    men = {}
  end
  -- 牌子：岗位 + 这个人管的那一项的五格
  local TW, TH1 = mobile and 88 or 104, 40
  local function mkTag(m)
    local sk = crewOfSlot().sk or {}
    local f = K.mk("Frame", tags, "Seat_" .. m.role, 3)
    f.Size = UDim2.fromOffset(TW, TH1)
    K.skin(f, "card", { t = 0.06, line = Color3.new(1, 1, 1), lineT = 0.86 })
    m.stroke = f:FindFirstChild("SkinS")
    m.name = K.text(f, T("wt.r." .. m.role, m.role), TH.S.small, TEXT, UDim2.new(1, -8, 0, 18), UDim2.fromOffset(4, 4), Enum.TextXAlignment.Center)
    m.name.Name = "Role"
    local n = (sk[m.main]) or 0
    local pw = 11
    local x0 = (TW - (WC.MAXLV * pw + (WC.MAXLV - 1) * 3)) / 2
    m.pips = {}
    for i = 1, WC.MAXLV do
      local p = K.mk("Frame", f, "Dot", 1)
      p.Size, p.Position = UDim2.fromOffset(pw, 4), UDim2.fromOffset(x0 + (i - 1) * (pw + 3), 27)
      p.BackgroundColor3, p.BackgroundTransparency = (i <= n) and GOLD or RGB(150, 154, 156), (i <= n) and 0 or 0.72
      m.pips[i] = p
    end
    m.lines = {}
    for i = 1, 3 do
      local l = K.mk("Frame", tags, "Lead", 2)
      l.BackgroundColor3, l.BackgroundTransparency = RGB(200, 204, 206), 0.55
      m.lines[i] = l
    end
    m.dot = K.mk("Frame", tags, "Dot", 2)
    m.dot.AnchorPoint, m.dot.Size = Vector2.new(0.5, 0.5), UDim2.fromOffset(5, 5)
    f.MouseEnter:Connect(function() setHot(m.main) end)
    f.MouseLeave:Connect(function() setHot(nil) end)
    m.tag = f
  end
  -- 一个坐着的人：XrayOwn 给的是方条（头 1、躯干 1、骨盆 1、每边 上臂 / 前臂 / 大腿 / 小腿 / 脚 各 1，共 13 件），这里磨圆——
  --   四肢圆柱 + 关节圆球、躯干两侧圆角、脖子、手、坦克帽（帽壳 + 两边耳罩），坐着的再配座垫和靠背。每件 { 大小, 位置, 形状, 深浅 }；seat = 座椅
  local HALF = CFrame.Angles(0, math.pi / 2, 0)
  local function figure(L0, stand)
    local out = {}
    local function add(sz, cf, sh, k, seat) out[#out + 1] = { s = sz, cf = cf, sh = sh, k = k or 1, seat = seat } end
    local function ball(pos, d, k) add(V3(d, d, d), CF(pos), "S", k) end
    local function limb(q, d)   -- 方条 → 圆柱 + 两头的球（条的 −Z 朝着末端）
      local len = q.s.Z
      add(V3(len, d, d), q.cf * HALF, "C")
      ball((q.cf * CF(0, 0, len / 2)).Position, d * 1.04)
      ball((q.cf * CF(0, 0, -len / 2)).Position, d * 1.04)
    end
    local function trunk(q)   -- 躯干：中间一块 + 两侧圆柱
      local w, h, len = q.s.X, q.s.Y, q.s.Z
      add(V3(w - h, h, len), q.cf, "B")
      for sx = -1, 1, 2 do add(V3(len, h, h), q.cf * CF(sx * (w - h) / 2, 0, 0) * HALF, "C") end
    end
    local hd, tr, pv = L0[1], L0[2], L0[3]
    if not (hd and tr and pv and #L0 >= 13) then
      for _, q in ipairs(L0) do add(q.s, q.cf, q.sh) end
      return out
    end
    local hc, d = hd.cf.Position, hd.s.X
    local neck = (tr.cf * CF(0, 0, -tr.s.Z / 2)).Position
    local dv = hc - neck
    if dv.Magnitude > 0.05 then add(V3(dv.Magnitude, d * 0.5, d * 0.5), CFrame.lookAt((hc + neck) / 2, hc, tr.cf.RightVector) * HALF, "C", 1.04) end
    local back = tr.cf.UpVector   -- 朝背后
    ball(hc, d, 1.06)
    ball(hc + V3(0, d * 0.09, 0) + back * (d * 0.07), d * 1.12, 0.5)   -- 帽壳
    out[#out].cap = true
    add(V3(d * 1.3, d * 0.42, d * 0.42), CFrame.fromMatrix(hc + back * (d * 0.05) - V3(0, d * 0.05, 0), tr.cf.RightVector, V3(0, 1, 0)), "C", 0.42)   -- 两边耳罩
    trunk(tr)
    trunk(pv)
    for i = 0, 1 do
      local o = 3 + i * 5
      local ua, fa, th, sh, ft = L0[o + 1], L0[o + 2], L0[o + 3], L0[o + 4], L0[o + 5]
      limb(ua, ua.s.X * 1.08)
      limb(fa, fa.s.X * 1.02)
      ball((fa.cf * CF(0, 0, -fa.s.Z / 2)).Position, fa.s.X * 1.3, 0.6)   -- 手（手套）
      limb(th, th.s.X)
      limb(sh, sh.s.X)
      add(ft.s, ft.cf, "B", 0.55)   -- 靴子
      add(V3(ft.s.X, ft.s.Y, ft.s.Y), ft.cf * CF(0, 0, -ft.s.Z / 2), "C", 0.55)
    end
    if not stand then
      local w = tr.s.X
      add(V3(w * 1.12, w * 0.16, tr.s.Z * 1.15), tr.cf * CF(0, tr.s.Y / 2 + w * 0.12, 0.1), "B", 1, true)   -- 靠背
      add(V3(w * 1.2, w * 0.2, w * 1.15), CF(pv.cf.Position + V3(0, -pv.s.Y * 0.95, -w * 0.18)), "B", 1, true)   -- 座垫
    end
    return out
  end
  local SHAPE = { B = Enum.PartType.Block, S = Enum.PartType.Ball, C = Enum.PartType.Cylinder }
  local function buildView(it)
    clearView()
    local d = VD.get(it.play)
    if not d then   -- 飞机：只看外形（乘员技能管的是地面车）
      local a = AD.get(it.play)
      local okA, AM = pcall(function() return require(script.Parent:WaitForChild("AirModels", 2)) end)
      if a and okA and AM then
        local okB, M = pcall(AM.build, a, "atk", AD.presetLoad(a))
        if okB and M and M.model then
          pcall(AM.pose, M, CF(), { gear = 1, thr = 0 }, os.clock())
          M.model.Parent = vp
          local hb = a.hitbox or V3(40, 12, 50)
          av.at, av.dist = V3(0, 0, 0), math.max(hb.X, hb.Z) * 2
        end
      end
      av.dirty = true
      return
    end
    local okB, M = pcall(VM.build, d, "atk", nil, TT.paint(it))
    if okB and M then
      pcall(VM.pose, M, d)
      for _, x in ipairs(M.parts) do   -- 车体：去掉贴图、半透明；轮子和履带更淡一点
        local p, grp = x[1], x[2]
        if p:IsA("BasePart") then
          for _, c in ipairs(p:GetChildren()) do
            if c:IsA("SurfaceAppearance") or c:IsA("Decal") or c:IsA("Texture") or c:IsA("ParticleEmitter") or c:IsA("Light") then c:Destroy() end
          end
          pcall(function() p.TextureID = "" end)
          p.Material = Enum.Material.SmoothPlastic
          p.Color = COL.hull
          local a, b, c = p.Size.X, p.Size.Y, p.Size.Z
          local long, thin = math.max(a, b, c), math.min(math.max(a, b), math.max(b, c), math.max(a, c))
          if long > 4 and thin < 0.3 and p.CFrame.Position.Y > (d.hullH or 5) then p.Transparency = 1   -- 天线：会穿到牌子后面去
          elseif p.Transparency < 0.95 then p.Transparency = (grp == "wheel" or grp == "seg") and 0.92 or 0.87 end
        end
      end
      M.model.Parent = vp
    end
    -- 车里：人、炮闩、座圈、瞄准镜
    local okP, P = pcall(XR.plan, d, { limit = 260 })
    if okP and P then
      local inside = Instance.new("Model")
      inside.Name = "Inside"
      local tF = d.turret and CF(d.turret.pivot) or CF()
      local FR = { hull = CF(), tur = tF, gun = d.gun and (tF * CF(d.gun.pivot)) or tF }
      local hasLdr = false
      for _, x in ipairs(P.items) do if x.cat == "crew" and x.it and x.it.role == "ldr" then hasLdr = true end end
      local sum, n = V3(0, 0, 0), 0
      for _, x in ipairs(P.items) do
        local man = x.cat == "crew" and x.specs
        if man or x.cat == "breech" or x.cat == "optics" or x.cat == "tdrive" then
          local fr = FR[x.frame] or CF()
          local m = man and { role = (x.it and x.it.role) or x.k, parts = {}, job = {} } or nil
          local top = nil
          for _, s in ipairs(man and figure(x.specs, m.role == "ldr") or x.specs or {}) do
            local p = Instance.new("Part")
            p.Anchored, p.CanCollide, p.CastShadow = true, false, false
            p.Shape, p.Size, p.CFrame = SHAPE[s.sh] or Enum.PartType.Block, s.s, fr * s.cf
            p.Material = Enum.Material.SmoothPlastic
            p.Color, p.Transparency = (man and not s.seat) and COL.man or COL.inner, man and 0 or 0.25
            p.Parent = inside
            if m and not s.seat then
              m.parts[#m.parts + 1] = { p, s.k or 1 }
              if s.cap or (s.sh == "S" and not top) then top = p.CFrame.Position + V3(0, s.s.Y * 0.3, 0) end
            end
          end
          if m and top then
            m.main = JOB[m.role] or "vital"
            m.job[m.main] = true
            if m.role == "gnr" and not hasLdr then m.job.load = true end
            m.head = top
            men[#men + 1] = m
            sum += top
            n += 1
          end
        end
      end
      inside.Parent = vp
      for _, m in ipairs(men) do mkTag(m) end
      local mid = (n > 0) and sum / n or V3(0, 5, 0)
      av.at = V3(0, mid.Y * 0.62, mid.Z * 0.45)
    end
    av.dist = math.max(d.L or 20, (d.W or 10) * 1.6) * 1.82
    av.dirty = true
    paintMen()
  end
  -- 镜头、牌子：转了 / 大小变了才重算
  local function place()
    local cp = math.cos(av.pitch)
    cam.CFrame = CFrame.lookAt(av.at + V3(math.sin(av.yaw) * cp, math.sin(av.pitch), math.cos(av.yaw) * cp) * av.dist, av.at)
    local bw, bh = bay.AbsoluteSize.X, bay.AbsoluteSize.Y
    local k = math.max(card.AbsoluteSize.X / W, 0.05)   -- 屏幕像素 ÷ 它 = 窗口自己的坐标
    bw, bh = bw / k, bh / k
    if bw < 20 or #men == 0 then return end
    local f = (bh / 2) / math.tan(math.rad(cam.FieldOfView) / 2)
    for _, m in ipairs(men) do
      local q = cam.CFrame:PointToObjectSpace(m.head)
      local z = math.max(-q.Z, 0.1)
      m.sx, m.sy = bw / 2 + q.X * f / z, bh / 2 - q.Y * f / z
    end
    table.sort(men, function(a, b) return a.sx < b.sx end)
    -- 牌子排在顶上一排：对着各自的人；挤在一起的并成一组，整组对着这几个人的正中
    local gap, y = 8, 14
    local grp = {}
    for i, m in ipairs(men) do
      grp[#grp + 1] = { a = i, n = 1, sum = m.sx }   -- sum：每个人希望的「组中心」之和
      while #grp > 1 do
        local g2, g1 = grp[#grp], grp[#grp - 1]
        local w1, w2 = g1.n * (TW + gap), g2.n * (TW + gap)
        if g1.sum / g1.n + w1 / 2 <= g2.sum / g2.n - w2 / 2 then break end
        g1.sum, g1.n = g1.sum + g2.sum, g1.n + g2.n
        grp[#grp] = nil
      end
    end
    for _, g in ipairs(grp) do
      local w = g.n * (TW + gap) - gap
      local x = math.clamp(g.sum / g.n - w / 2, 12, math.max(12, bw - 12 - w))
      for k = 0, g.n - 1 do men[g.a + k].tx = x + k * (TW + gap) end
    end
    for i = 2, #men do men[i].tx = math.max(men[i].tx, men[i - 1].tx + TW + gap) end   -- 贴着边让过之后还压着的，往右挪
    for i, m in ipairs(men) do
      m.tag.Position = UDim2.fromOffset(math.floor(m.tx + 0.5), y)
      local x1, x2 = math.floor(m.tx + TW / 2 + 0.5), math.floor(m.sx + 0.5)
      local y1, y2 = y + TH1, math.floor(math.max(m.sy, y + TH1 + 14) + 0.5)
      local ym = y1 + 10 + ((i % 2 == 0) and 6 or 0)
      local a, b, c = m.lines[1], m.lines[2], m.lines[3]
      if math.abs(x1 - x2) <= 2 then
        a.Position, a.Size, b.Visible, c.Visible = UDim2.fromOffset(x2, y1), UDim2.fromOffset(1, y2 - y1), false, false
      else
        b.Visible, c.Visible = true, true
        a.Position, a.Size = UDim2.fromOffset(x1, y1), UDim2.fromOffset(1, ym - y1)
        b.Position, b.Size = UDim2.fromOffset(math.min(x1, x2), ym), UDim2.fromOffset(math.abs(x1 - x2) + 1, 1)
        c.Position, c.Size = UDim2.fromOffset(x2, ym), UDim2.fromOffset(1, math.max(1, y2 - ym))
      end
      m.dot.Position = UDim2.fromOffset(x2, y2)
    end
  end
  local note = K.mk("Frame", bay, "Note", 3)
  note.AnchorPoint, note.Position, note.Size, note.Visible = Vector2.new(0.5, 1), UDim2.new(0.5, 0, 1, -14), UDim2.fromOffset(320, 26), false
  note.BackgroundColor3, note.BackgroundTransparency = RGB(10, 11, 12), 0.3
  TH.corner(note)
  local nIc = K.icon(note, "circle-i", 14, DIM)
  nIc.AnchorPoint, nIc.Position = Vector2.new(0, 0.5), UDim2.new(0, 9, 0.5, 0)
  local nT = K.text(note, L("乘员技能在地面载具里生效", "Crew skills take effect in ground vehicles"), TH.S.small, DIM, UDim2.new(1, -40, 1, 0), UDim2.fromOffset(30, 0))
  local function layNote()
    local w = 0
    pcall(function() w = nT.TextBounds.X end)
    if w > 0 then note.Size = UDim2.fromOffset(math.min(w + 42, 560), 26) end
  end
  layNote()
  pcall(function() nT:GetPropertyChangedSignal("TextBounds"):Connect(layNote) end)

  local function press(io) return io.UserInputType == Enum.UserInputType.MouseButton1 or io.UserInputType == Enum.UserInputType.Touch end
  vp.InputBegan:Connect(function(io) if press(io) then av.drag = true end end)
  UIS.InputEnded:Connect(function(io) if press(io) then av.drag = false end end)
  vp.InputChanged:Connect(function(io)
    if io.UserInputType == Enum.UserInputType.MouseWheel then
      av.dist = math.clamp(av.dist * (1 - 0.1 * io.Position.Z), 14, 260)
      av.dirty = true
    elseif av.drag and (io.UserInputType == Enum.UserInputType.MouseMovement or io.UserInputType == Enum.UserInputType.Touch) then
      av.yaw -= io.Delta.X * 0.01
      av.pitch = math.clamp(av.pitch + io.Delta.Y * 0.008, -0.1, 1.3)
      av.dirty = true
    end
  end)
  bay:GetPropertyChangedSignal("AbsoluteSize"):Connect(function() av.dirty = true end)
  RunService.RenderStepped:Connect(function()
    if not layer.Visible or not av.dirty then return end
    av.dirty = false
    place()
  end)

  ---------------------------------------------------------------- 右边：等级、技能
  local col = K.mk("Frame", card, "Side", 1)
  col.Size, col.Position, col.BackgroundTransparency = UDim2.new(0, RW, 1, -76), UDim2.new(1, -(RW + 16), 0, 60), 1
  local HD = 66
  local head = K.mk("Frame", col, "Top", 1)
  head.Size, head.BackgroundTransparency = UDim2.new(1, 0, 0, HD), 1
  local lvBox = K.mk("Frame", head, "Lv", 1)
  lvBox.Size = UDim2.fromOffset(60, 58)
  K.skin(lvBox, "well", { hi = false, line = Color3.new(1, 1, 1), lineT = 0.84 })
  local lvT = K.text(lvBox, "0", TH.S.big, GOLD, UDim2.new(1, 0, 0, 34), UDim2.fromOffset(0, 3), Enum.TextXAlignment.Center, "num")
  lvT.Name = "Level"
  K.text(lvBox, L("等级", "Level"), TH.S.tiny, FAINT, UDim2.new(1, 0, 0, 14), UDim2.fromOffset(0, 38), Enum.TextXAlignment.Center)
  local PX = 112   -- 技能点那一格的宽
  K.text(head, L("经验", "Experience"), TH.S.small, DIM, UDim2.fromOffset(120, 20), UDim2.fromOffset(74, 8))
  local xpT = K.text(head, "", TH.S.body, TEXT, UDim2.new(1, -74 - PX - 14, 0, 20), UDim2.fromOffset(74, 8), Enum.TextXAlignment.Right, "num")
  xpT.Name = "Xp"
  local _, setXp = K.bar(head, UDim2.new(1, -74 - PX - 14, 0, 6), UDim2.fromOffset(74, 38), GOLD)
  local ptBox = K.mk("Frame", head, "Points", 1)
  ptBox.Size, ptBox.Position = UDim2.fromOffset(PX - 14, 58), UDim2.new(1, -(PX - 14), 0, 0)
  K.skin(ptBox, "well", { hi = false, line = Color3.new(1, 1, 1), lineT = 0.84 })
  local ptT = K.text(ptBox, "0", TH.S.big, TEXT, UDim2.new(1, 0, 0, 34), UDim2.fromOffset(0, 3), Enum.TextXAlignment.Center, "num")
  ptT.Name = "Free"
  K.text(ptBox, L("技能点", "Skill points"), TH.S.tiny, FAINT, UDim2.new(1, 0, 0, 14), UDim2.fromOffset(0, 38), Enum.TextXAlignment.Center)

  -- 这一项在这辆车上的数值：{ 叫什么（带单位）, 函数(级) → 文字 }；飞机没有
  local function valueOf(it, key)
    local d = it and VD.get(it.play)
    if not d then return nil end
    local t = A.tree()
    local fx = WM.fx(it, (t.mods and t.mods[it.key] and t.mods[it.key].done) or {})
    local function at1(lv) return WC.fx({ [key] = lv }) end
    local function dec(v) return string.format("%.1f", v) end
    if key == "load" then
      for _, wid in ipairs(d.weapons or {}) do
        local w = VD.W[wid]
        if w and w.kind == "shell" and w.rate then
          if w.rate >= 0.5 then return { L("装填时间  秒", "Reload  s"), function(lv) return string.format("%.1f", w.rate * at1(lv).rel) end } end
          return { L("射速  发/分", "Rate of fire  rds/min"), function(lv) return string.format("%.0f", 60 / (w.rate * at1(lv).rel)) end }
        end
      end
      return nil
    elseif key == "aim" then
      local tr = d.turret and d.turret.trav
      return tr and { L("炮塔转速  °/s", "Turret traverse  °/s"), function(lv) return dec(tr * (fx.trav or 1) * at1(lv).trav) end } or nil
    elseif key == "drive" then
      return d.turn and { L("车体转向  °/s", "Hull turn rate  °/s"), function(lv) return dec(d.turn * (fx.turn or 1) * at1(lv).drive) end } or nil
    elseif key == "repair" then   -- 断一条履带：4 秒底 + 3 秒（服务器 Wt.lua fixTime）
      return { L("接一条履带  秒", "Fix one track  s"), function(lv) return string.format("%.1f", 7 * (fx.repK or 1) * at1(lv).repK) end }
    end
    return { L("每人血量", "Health per member"), function(lv) return string.format("%.0f", 100 * at1(lv).vital) end }
  end

  local SK_IC = { load = "ammo", aim = "pen", drive = "drive", repair = "repair", vital = "heart" }
  local n = #WC.SKILLS
  local GAP = mobile and 6 or 8
  local avail = Hh - 76 - HD - 6
  local RH = math.floor((avail - (n - 1) * GAP) / n)
  for i, s in ipairs(WC.SKILLS) do
    local r = K.mk("Frame", col, "Sk_" .. s.key, 1)
    r.Size, r.Position, r.Active = UDim2.new(1, 0, 0, RH), UDim2.fromOffset(0, HD + 6 + (i - 1) * (RH + GAP)), true
    K.skin(r, "card", { line = Color3.new(1, 1, 1), lineT = 0.92 })
    local st = r:FindFirstChild("SkinS")
    local box = K.mk("Frame", r, "IcoBox", 1)
    box.AnchorPoint, box.Size, box.Position = Vector2.new(0, 0.5), UDim2.fromOffset(46, 46), UDim2.new(0, 14, 0.5, 0)
    K.skin(box, "well", { hi = false, line = Color3.new(1, 1, 1), lineT = 0.88 })
    local ic = K.icon(box, SK_IC[s.key] or "rank", 24, DIM, true)
    ic.AnchorPoint, ic.Position = Vector2.new(0.5, 0.5), UDim2.fromScale(0.5, 0.5)
    local top = math.floor((RH - 56) / 2)
    local nmL = K.text(r, G.L(s.zh, s.en), TH.S.sub, TEXT, UDim2.new(0, 160, 0, 22), UDim2.fromOffset(74, top - 2))
    nmL.Name = "Name"
    local lab = K.text(r, "", TH.S.small, DIM, UDim2.new(0, 170, 0, 18), UDim2.fromOffset(74, top + 20))
    lab.Name = "What"
    local pips = {}
    for q = 1, WC.MAXLV do   -- 五格：练了的亮
      local p = K.mk("Frame", r, "Pip", 1)
      p.Size, p.Position = UDim2.fromOffset(26, 5), UDim2.fromOffset(74 + (q - 1) * 30, top + 46)
      pips[q] = p
    end
    -- 现在 → 升一级
    local now = K.text(r, "", TH.S.title, TEXT, UDim2.new(0, 70, 0, 28), UDim2.new(1, -108 - 156, 0.5, -14), Enum.TextXAlignment.Right, "num")
    now.Name = "Now"
    local arr = K.icon(r, "next", 12, FAINT, true)
    arr.AnchorPoint, arr.Position = Vector2.new(0.5, 0.5), UDim2.new(1, -108 - 74, 0.5, 0)
    local nxt = K.text(r, "", TH.S.title, GOOD, UDim2.new(0, 64, 0, 28), UDim2.new(1, -108 - 62, 0.5, -14), nil, "num")
    nxt.Name = "Next"
    local ent = { s = s }
    local up, upP = K.button(r, { name = "Up", text = L("提升", "Train"), align = "center", kind = "main", mark = false, size = UDim2.fromOffset(86, 34), pos = UDim2.new(1, -12, 0.5, -9), anchor = Vector2.new(1, 0.5), z = 2,
      onClick = function() if ent.can then A.act("crewUp", at.nat, at.slot, s.key) end end })
    local cost = K.text(r, "", TH.S.tiny, DIM, UDim2.fromOffset(86, 16), UDim2.new(1, -98, 0.5, 12), Enum.TextXAlignment.Center, "num")
    cost.Name = "Cost"
    function ent.lit(on)
      TH.tween(ic, { TextColor3 = on and GOLD or DIM }, "hover", "hover")
      st.Color, st.Transparency = on and GOLD or Color3.new(1, 1, 1), on and 0.25 or 0.92
    end
    function ent.show(it, lv, free)
      for q = 1, WC.MAXLV do
        pips[q].BackgroundColor3, pips[q].BackgroundTransparency = (q <= lv) and GOLD or RGB(150, 154, 156), (q <= lv) and 0 or 0.78
      end
      local full = lv >= WC.MAXLV
      local v = valueOf(it, s.key)
      if v then
        lab.Text, now.Text, nxt.Text = v[1], v[2](lv), full and "" or v[2](lv + 1)
      else   -- 飞机：不写数值，写每级加多少
        lab.Text, now.Text, nxt.Text = G.L(s.dz, s.de), "", ""
      end
      lab.Size = UDim2.new(0, v and 150 or 260, 0, 18)
      arr.Visible = v ~= nil and not full
      now.Position = full and UDim2.new(1, -108 - 86, 0.5, -14) or UDim2.new(1, -108 - 156, 0.5, -14)
      local c = WC.stepCost(lv + 1)
      ent.can = not full and free >= c
      upP.label.Text = full and L("满级", "Max") or L("提升", "Train")
      upP.off(not ent.can)
      cost.Text = full and "" or (c .. L(" 技能点", (c == 1) and " point" or " points"))
      cost.TextColor3 = ent.can and GOLD or FAINT
      up.Position = full and UDim2.new(1, -12, 0.5, 0) or UDim2.new(1, -12, 0.5, -9)
    end
    r.MouseEnter:Connect(function() setHot(s.key) end)
    r.MouseLeave:Connect(function() if hot == s.key then setHot(nil) end end)
    rows[s.key] = ent
  end

  ---------------------------------------------------------------- 打开、刷新
  local shown = nil   -- 图里现在是哪辆车
  local function refresh()
    if not at or not layer.Visible then return end
    local cs = crewOfSlot()
    local it = TT.get(at.key)
    local lv, free = WC.level(cs.xp), WC.free(cs)
    fu.sub.Text = it and A.nm(it) or ""
    local a, b = WC.xpFor(lv), WC.xpFor(lv + 1)
    lvT.Text = tostring(lv)
    xpT.Text = fmtNum(cs.xp or 0) .. " / " .. fmtNum(b)
    setXp(((cs.xp or 0) - a) / math.max(b - a, 1))
    ptT.Text, ptT.TextColor3 = tostring(free), (free > 0) and GOLD or TEXT
    for k, r in pairs(rows) do r.show(it, (cs.sk and cs.sk[k]) or 0, free) end
    for _, m in ipairs(men) do
      local q = (cs.sk and cs.sk[m.main]) or 0
      for i, p in ipairs(m.pips or {}) do p.BackgroundColor3, p.BackgroundTransparency = (i <= q) and GOLD or RGB(150, 154, 156), (i <= q) and 0 or 0.72 end
    end
    note.Visible = it ~= nil and VD.get(it.play) == nil
    if it and shown ~= at.key then
      shown = at.key
      hot = nil
      buildView(it)
    end
  end
  layer:GetPropertyChangedSignal("Visible"):Connect(function()
    if not layer.Visible then   -- 关了：车模清掉，不占内存
      shown, hot = nil, nil
      clearView()
    end
  end)
  local function open(nat, slot, key)
    at = { nat = nat, slot = slot, key = key }
    layer.Visible = true
    av.yaw, av.pitch = math.pi - 0.95, 0.3
    refresh()
    av.dirty = true
  end
  G.crewHot = function(k) setHot(k) end   -- 测试用
  return open, refresh
end

return CrewUi

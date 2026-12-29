--!native
--!optimize 2
-- 全面大战场（客户端）——坦克炮长瞄准镜里画的东西、车长望远镜（用户 11-27：「坦克的开镜你直接去按照战雷的做」+ 截图「这个样子」、
--   「然后再做一个望远镜」；11-26：「照真镜子重画」）。Drive.lua 建它、每帧调；分划的数和算法在 ReplicatedStorage/SightDefs.lua。
--   · 全屏，不套圆形目镜；分划是细线（白天黑色），尺寸按密位、跟着倍率缩放（每密位多少像素 = 屏幕半高 ÷ tan(半视场) × 一密位的弧度）
--   · 截图那样：中心一根横线（每 4 密位一格、每 8 密位写数），中心往下一根竖线，竖线左边是这一发弹的表尺（4 8 12 …，百米）；
--     苏式光学镜子上方还有各弹种表尺 + 指示线、左下 2.7 米测距曲线；数字火控的镜子镜下写距离、弹种、待发
--   · 顶上方位刻度（度，中间一个 ^），炮管实际指着哪里画一个小圈（炮塔还没转过来时它追着中心走）
--   · 装定距离一改（PageUp / PageDown、R 测距 / 估距），镜里左边写一会儿「表尺 1200 米」
--   · 车长望远镜（C）：两个圆的视场、8 倍、6000 制密位刻度（横、竖）和 2.7 米测距曲线；R 车长估距
--   外观（字体）用游戏自己的 Theme；分划的样子照真镜子
local RS = game:GetService("ReplicatedStorage")
local Lighting = game:GetService("Lighting")

local GunSight = {}

function GunSight.new(G, sightFrame, gui)
  local SD = require(RS:WaitForChild("SightDefs"))
  local BAL = require(RS:WaitForChild("Ballistics"))
  local cam = workspace.CurrentCamera
  local V2, UD2, RGB = Vector2.new, UDim2.new, Color3.fromRGB
  local function T(k, ...) return G.T and G.T(k, ...) or k end
  -- 用户 11-27「镜子里的线条和字太粗了而且不够清晰」：线一律 1 像素（不加光晕），刻度上的数用等宽的 RobotoMono（细、数字对得齐）
  local FONT = Enum.Font.RobotoMono
  local o = {}

  ---------------------------------------------------------------- 画布：线、字的对象池（每次重画从头用，没用到的藏起来）
  local function canvas(parent, name, z)
    local c = { L = {}, T = {}, nl = 0, nt = 0, col = RGB(14, 14, 14), tr = 0, w = 1 }
    local root = Instance.new("Frame")
    root.Name = name
    root.BackgroundTransparency = 1
    root.Size = UDim2.fromScale(1, 1)
    root.ZIndex = z
    root.Parent = parent
    c.root = root
    function c.begin() c.nl, c.nt = 0, 0 end
    -- 一根线：两端的像素坐标（相对画布中心），宽 w 像素
    function c.line(x1, y1, x2, y2, w)
      c.nl += 1
      local f = c.L[c.nl]
      if not f then
        f = Instance.new("Frame")
        f.Name = "L"
        f.BorderSizePixel = 0
        f.AnchorPoint = V2(0.5, 0.5)
        f.ZIndex = z
        f.Parent = root
        c.L[c.nl] = f
      end
      w = w or c.w
      local dx, dy = x2 - x1, y2 - y1
      if math.abs(dx) < 0.01 then
        f.Size = UDim2.fromOffset(w, math.max(math.abs(dy), w))
        f.Rotation = 0
      elseif math.abs(dy) < 0.01 then
        f.Size = UDim2.fromOffset(math.max(math.abs(dx), w), w)
        f.Rotation = 0
      else
        f.Size = UDim2.fromOffset(math.sqrt(dx * dx + dy * dy), w)
        f.Rotation = math.deg(math.atan2(dy, dx))
      end
      local px, py = math.floor((x1 + x2) / 2 + 0.5), math.floor((y1 + y2) / 2 + 0.5)
      -- 一像素（奇数宽）的横线 / 竖线：中心挪半个像素，正好压在一排像素上——不然糊成两排半透明的、看着又粗又虚
      --   （12-02 用户：防空镜「而且线条一点也不细」）
      if f.Rotation == 0 and (w % 2) == 1 then
        if math.abs(dx) < 0.01 then px += 0.5 else py += 0.5 end
      end
      f.Position = UD2(0.5, px, 0.5, py)
      f.BackgroundColor3 = c.col
      f.BackgroundTransparency = c.tr
      f.Visible = true
      return f
    end
    -- 一行字：ax 0 左对齐（x 是左边）、0.5 居中、1 右对齐（x 是右边）
    function c.text(x, y, s, size, ax, ay)
      c.nt += 1
      local t = c.T[c.nt]
      if not t then
        t = Instance.new("TextLabel")
        t.Name = "T"
        t.BackgroundTransparency = 1
        t.Font = FONT
        t.ZIndex = z
        t.Parent = root
        c.T[c.nt] = t
      end
      size = size or 13
      ax = ax or 0.5
      if t.Font ~= (c.font or FONT) then t.Font = c.font or FONT end   -- 战雷的分划用粗体（drawWt 设 c.font）
      t.Text = s
      t.TextSize = size
      t.TextColor3 = c.col
      t.TextTransparency = c.tr
      t.AnchorPoint = V2(ax, ay or 0.5)
      t.TextXAlignment = (ax >= 0.99) and Enum.TextXAlignment.Right or ((ax <= 0.01) and Enum.TextXAlignment.Left or Enum.TextXAlignment.Center)
      t.Size = UDim2.fromOffset(math.max(28, #s * size * 0.62 + 6), size + 4)
      t.Position = UD2(0.5, math.floor(x + 0.5), 0.5, math.floor(y + 0.5))
      t.Visible = true
      return t
    end
    function c.finish()
      for i = c.nl + 1, #c.L do if c.L[i].Visible then c.L[i].Visible = false end end
      for i = c.nt + 1, #c.T do if c.T[i].Visible then c.T[i].Visible = false end end
    end
    return c
  end

  ---------------------------------------------------------------- 瞄准镜
  local root = Instance.new("Frame")
  root.Name = "GunSight"
  root.BackgroundTransparency = 1
  root.Size = UDim2.fromScale(1, 1)
  root.ZIndex = 6
  root.Parent = sightFrame
  -- 镜框的黑色渐变框（用户 11-28「开镜目前周围没有那个开镜的黑色渐变框」；原来只有四角很轻的暗角，11-27「这个做的没有3a游戏的感觉啊」）：
  --   同战雷开镜：中间一大块完全清楚，往四边越来越暗，贴着屏幕边那一道和四个角是纯黑。
  --   做法：一层层圆角矩形的描边（UIStroke 画在框外面），从清楚区的边往外一圈比一圈不透明（S 形曲线，看不出一道道环）；
  --   最外一圈描得很粗、纯黑，盖到屏幕边和四个角。窗口大小变了才重排。分划、读数的 ZIndex 在它上面（压着黑边的那截分划线跟着隐进黑里）
  --   进镜对焦（从糊到清楚 0.28 秒）、开炮那一下画面一糊（炮口冲击、镜子震）照旧
  -- 12-04（照战雷的开镜截图）：暗角只压画面，不压界面——比分条、弹药栏、损伤图、小地图在镜里照样是亮的。
  --   暗角单独放一层、垫在所有界面下面（DisplayOrder -1；主界面 Main 是 0），跟着瞄准镜的框显示 / 收起；分划、读数照旧在 root 里（在界面那一层）
  local vgui = Instance.new("ScreenGui")
  vgui.Name = "SightVig"
  vgui.ResetOnSpawn = false
  vgui.IgnoreGuiInset = true
  vgui.DisplayOrder = -1
  vgui.Enabled = sightFrame.Visible
  vgui.Parent = gui.Parent
  local vroot = Instance.new("Frame")
  vroot.Name = "Vig"
  vroot.BackgroundTransparency = 1
  vroot.Size = UDim2.fromScale(1, 1)
  vroot.Parent = vgui
  vgui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
  -- 遮罩单独一层：开炮一震、开车轻晃的时候整个挪一点（SightArt），分划不动
  local mroot = Instance.new("Frame")
  mroot.Name = "Mask"
  mroot.BackgroundTransparency = 1
  mroot.Size = UDim2.fromScale(1, 1)
  mroot.ZIndex = 5
  mroot.Parent = vroot
  sightFrame:GetPropertyChangedSignal("Visible"):Connect(function() vgui.Enabled = sightFrame.Visible end)
  o.vigGui = vgui
  -- 12-06 夜（用户「开镜没有渐变 太生硬了」）：圆框不再用一圈套一圈的描边（真机上一道道台阶），换成十六块转了角度的黑底 + UIGradient。
  -- 12-27：再换成 Roblox 自带的一张图——VR 的边缘遮罩（512 × 512：纯黑，中间一个软边的圆洞），逐像素的渐变就在图里。
  --   十六块的毛病：用户 12-19 的真机截图里镜子是个十六边形的硬边（一起显示的 UIGradient 超过一千来个，多出来的就按没有渐变画）；
  --   而且每块都比半个屏幕大，叠起来等于把整屏画七八遍，开镜白白多吃显卡。现在三张图、四条黑边。
  --   这张图的不透明度（离圆心多少像素）：80 → 0.01、108 → 0.21、126 → 0.5、150 → 0.85、180 → 0.99；叠 n 张 = 1 − (1 − a)ⁿ，越叠边越利落。
  --   图加载不出来（没有这个文件的客户端）：退回十六块渐变那一套，不至于没有圆框
  local EDGE = "rbxasset://textures/ui/VR/edgeBlur.png"
  local EDGE_MID = { 126.4, 114, 108 }   -- 叠一张、两张、三张时，一半黑的那一圈在图上离圆心多少像素
  local NVIG_P = 16
  local edgeBad = false
  local function black(parent, name, z)
    local f = Instance.new("Frame")
    f.Name = name
    f.BackgroundColor3 = Color3.new(0, 0, 0)
    f.BorderSizePixel = 0
    f.ZIndex = z
    f.Visible = false
    f.Parent = parent
    return f
  end
  local function vigParts(parent, z)
    local t = { img = {}, side = {}, parent = parent, z = z }
    for i = 1, 3 do
      local m = Instance.new("ImageLabel")
      m.Name = "VigEdge"
      m.BackgroundTransparency = 1
      m.BorderSizePixel = 0
      m.Image = EDGE
      m.AnchorPoint = V2(0.5, 0.5)
      m.ZIndex = z
      m.Visible = false
      m.Parent = parent
      t.img[i] = m
    end
    for i = 1, 4 do t.side[i] = black(parent, "VigSide", z) end   -- 图盖不到的四边（带鱼屏）：纯黑
    return t
  end
  -- 圆心在 (sx, cx)、(sy, cy)（比例 + 像素），r0 以内清楚、R 以外全黑，往外盖到 far
  local vigAll = {}
  local function vigPlace(t, sx, cx, sy, cy, r0, R, far)
    t.args = { sx, cx, sy, cy, r0, R, far }
    vigAll[t] = true
    if edgeBad then   -- 退路：十六块渐变
      if not t.wedge then
        t.wedge = {}
        for i = 1, NVIG_P do
          local f = black(t.parent, "VigP", t.z)
          f.AnchorPoint = V2(0.5, 0.5)
          local g = Instance.new("UIGradient")
          g.Parent = f
          t.wedge[i] = { f = f, g = g }
        end
      end
      for _, m in ipairs(t.img) do m.Visible = false end
      for _, f in ipairs(t.side) do f.Visible = false end
      local a, b = r0 * 0.89, R * 1.05   -- 每一块的渐变从 a 开始、到 b 全黑
      local xEnd = math.max(far, b + 8)
      local w, h = xEnd - a, far * 2.2
      local tb = (b - a) / w
      local kp = {}
      for k = 0, 14 do
        local u = k / 14
        local sm = u * u * (3 - 2 * u)
        kp[#kp + 1] = NumberSequenceKeypoint.new(tb * u, 1 - sm ^ 1.8)
      end
      kp[#kp + 1] = NumberSequenceKeypoint.new(1, 0)
      local seq = NumberSequence.new(kp)
      for i, v in ipairs(t.wedge) do
        local th = (i - 1) * 2 * math.pi / NVIG_P
        local c = (a + xEnd) / 2
        v.f.Size = UDim2.fromOffset(w, h)
        v.f.Position = UDim2.new(sx, cx + math.cos(th) * c, sy, cy + math.sin(th) * c)
        v.f.Rotation = math.deg(th)
        v.g.Transparency = seq
        v.f.Visible = true
      end
      return
    end
    local n = (R / math.max(r0, 1) > 1.8) and 1 or 3   -- 要的渐变宽（防空镜）：一张；窄：叠三张
    local k = (r0 + R) / 2 / EDGE_MID[n]   -- 图上一像素画成屏幕上几像素
    local half = 256 * k
    for i, m in ipairs(t.img) do
      m.Visible = i <= n
      m.Size = UDim2.fromOffset(half * 2, half * 2)
      m.Position = UDim2.new(sx, cx - 0.4 * k, sy, cy)   -- 图里的圆心偏右 0.4 像素
    end
    -- 图外面的四条：各往里压两像素，不漏缝
    local e, out = half - 2, math.max(far - half, 0) + 4
    local on = far > half - 2
    local L = { { -e - out, -far - 4, out, far * 2 + 8 }, { e, -far - 4, out, far * 2 + 8 }, { -e, -e - out, e * 2, out }, { -e, e, e * 2, out } }
    for i, f in ipairs(t.side) do
      local q = L[i]
      f.Visible = on
      f.Position = UDim2.new(sx, cx + q[1], sy, cy + q[2])
      f.Size = UDim2.fromOffset(q[3], q[4])
    end
  end
  task.spawn(function()
    pcall(function()
      game:GetService("ContentProvider"):PreloadAsync({ EDGE }, function(_, status)
        if status == Enum.AssetFetchStatus.Failure or status == Enum.AssetFetchStatus.TimedOut then
          edgeBad = true
          for t in pairs(vigAll) do vigPlace(t, table.unpack(t.args)) end
        end
      end)
    end)
  end)
  local VIGP = vigParts(mroot, 5)
  -- 进镜那一下从黑里淡出来（0.22 秒）：原来一按就整屏硬切到镜里（用户 12-06 夜「开镜…太生硬了」）；同对焦的模糊一起放
  local vfade = Instance.new("Frame")
  vfade.Name = "VigFade"
  vfade.BackgroundColor3 = Color3.new(0, 0, 0)
  vfade.BackgroundTransparency = 1
  vfade.BorderSizePixel = 0
  vfade.Size = UDim2.fromScale(1, 1)
  vfade.ZIndex = 20
  vfade.Parent = vroot
  local ART = require(script.Parent:WaitForChild("SightArt")).new(G, SD, BAL, vroot, mroot)   -- 真镜子的分划、读数（SightDefs.look = "real"）
  o.art = ART
  -- 光阑：真镜子的圆视场是一圈干净的边（渐变到边上大约六成暗，出了圈就是黑的）。一块透明的圆、外面套一圈很粗的黑边
  local stopF = Instance.new("Frame")
  stopF.Name = "Stop"
  stopF.BackgroundTransparency = 1
  stopF.AnchorPoint = V2(0.5, 0.5)
  stopF.Position = UDim2.fromScale(0.5, 0.5)
  stopF.ZIndex = 6
  stopF.Visible = false
  local stopS = Instance.new("UIStroke")
  do
    local u = Instance.new("UICorner")
    u.CornerRadius = UDim.new(0.5, 0)
    u.Parent = stopF
    stopS.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
    stopS.Color = Color3.new(0, 0, 0)
    stopS.Parent = stopF
  end
  stopF.Parent = mroot
  local vigSig, vigR = nil, nil
  -- kind："aa" 防空镜；"old" / "mod" 坦克镜（SightDefs.WT.mask）。
  --   old：老式光学镜子——半径 0.5185 屏高以内清楚、0.7037 屏高以外全黑（官方维基《Optics》历史模式的截图逐点量的）
  --   mod：带热像的新镜子——按半条对角线算（0.705 开始暗、1.035 全黑：四个角是黑的；官方 2024 视频是 1600 × 860 量的，
  --        换成对角线的比例，16:10 的屏幕上四个角照样黑——原来按屏高算，窄屏上暗角几乎出不来）
  local function layoutVig(vp, kind, stop)
    local sig = vp.X .. "x" .. vp.Y .. kind
    if sig == vigSig then return end
    vigSig = sig
    local hd = 0.5 * math.sqrt(vp.X * vp.X + vp.Y * vp.Y)
    local r0, R
    stopF.Visible = stop ~= nil
    if stop then   -- 真镜子：镜筒里一圈清楚的光阑（圈外全黑），圈里靠边的一段慢慢暗下去；屏高的几倍，窄屏按宽折算，左右照样看得见圆
      local h = math.min(vp.Y, vp.X / 1.6)
      local rs = math.floor(h * stop + 0.5)
      r0, R = rs * 0.6, rs * 1.31
      stopF.Size = UDim2.fromOffset(rs * 2, rs * 2)
      stopS.Thickness = math.ceil(rs * 0.42)   -- 再往外遮罩自己已经是黑的
    elseif kind == "aa" then
      -- 防空镜：从屏幕高的 45%（半径）开始往外慢慢暗，到半条对角线的 0.92 纯黑——上下边几乎是亮的、左右两边和四个角暗
      R = hd * 0.92
      r0 = math.min(vp.Y * 0.45, R * 0.6)
    elseif kind == "old" then
      r0, R = vp.Y * SD.WT.mask.old[1], vp.Y * SD.WT.mask.old[2]
    else
      r0, R = hd * SD.WT.mask.mod[1], hd * SD.WT.mask.mod[2]
    end
    vigR = { r0, R }
    vigPlace(VIGP, 0.5, 0, 0.5, 0, r0, R, hd * 1.3)
  end
  o.vigState = function() return { sig = vigSig, parts = VIGP, r = vigR } end   -- 测试用
  G.gunSightVig = o.vigState
  local focus = Instance.new("BlurEffect")
  focus.Name = "SightFocus"
  focus.Size = 0
  focus.Enabled = false
  focus.Parent = Lighting
  local RC = canvas(root, "Reticle", 6)      -- 分划（视场、弹种、装定距离变了才重画）
  local DC = canvas(root, "Dyn", 7)          -- 每帧：炮管指向、跟踪框
  -- 方位刻度（11-27 M3 丝滑：原来每帧重画 17 根线、7 个字，一帧 160 来次属性写入）：画成一条长带（镜头两边各三个窗口半宽的刻度），
  --   放在只露出窗口那么宽的裁剪框里，每帧只挪带子的 X；转出一个窗口半宽、视场 / 窗口大小 / 颜色变了才重画
  local tapeClip = Instance.new("Frame")
  tapeClip.Name = "TapeClip"
  tapeClip.BackgroundTransparency = 1
  tapeClip.ClipsDescendants = true
  tapeClip.AnchorPoint = V2(0.5, 0.5)
  tapeClip.ZIndex = 7
  tapeClip.Visible = false
  -- 12-04：方位带放在 Drive 的界面层上（不在瞄准镜的框里）——战雷车外也一直有这条带子（o.tape3），镜里照旧（o.step）；
  --   哪边都没调（望远镜、下车）0.25 秒后自己收起
  tapeClip.Parent = gui
  local HC = canvas(tapeClip, "Tape", 7)     -- 带子（名字、子零件跟原来一样：L 线、T 字）
  HC.root.AnchorPoint = V2(0.5, 0.5)
  local MC = canvas(gui, "TapeMark", 7)     -- 中间那个小三角（不跟着挪；图标字体的字形，边是光滑的——原来两根转过的 1 像素细条）
  MC.root.Visible = false
  local tapeOn, tapeT = false, 0
  local function tapeShow(on)
    if on then tapeT = os.clock() end
    if tapeOn ~= on then
      tapeOn = on
      tapeClip.Visible, MC.root.Visible = on, on
    end
  end
  if G.frameConn then
    G.frameConn("GsTape", function()
      if tapeOn and os.clock() - tapeT > 0.25 then tapeShow(false) end
    end)
  end
  -- 镜下读数（数字火控）
  local function lbl(name, size, z)
    local t = Instance.new("TextLabel")
    t.Name = name
    t.BackgroundTransparency = 1
    t.Font = Enum.Font.RobotoMono
    t.TextSize = size
    t.AnchorPoint = V2(0.5, 0.5)
    t.Size = UDim2.fromOffset(260, size + 6)
    t.ZIndex = z or 7
    t.Text = ""
    t.Parent = root
    return t
  end
  local rangeT = lbl("GsRange", 22)
  local ammoT = lbl("GsAmmo", 15)
  local statT = lbl("GsStatus", 13)
  local setT = lbl("GsSet", 15)            -- 「表尺 1200 米」（改了装定距离写一会儿）
  setT.AnchorPoint = V2(0, 0.5)
  setT.TextXAlignment = Enum.TextXAlignment.Left
  local readyB = Instance.new("Frame")
  readyB.Name = "GsReady"
  readyB.AnchorPoint = V2(0.5, 0.5)
  readyB.Size = UDim2.fromOffset(11, 11)
  readyB.BorderSizePixel = 0
  readyB.ZIndex = 7
  readyB.Parent = root
  local readyS = Instance.new("UIStroke")
  readyS.Thickness = 1.5
  readyS.Parent = readyB

  local AA_GREEN = RGB(70, 206, 98)   -- 防空瞄准镜的航向带（同防空火控的绿）
  local cur = { fam = nil, famName = nil, mode = "day", col = RGB(14, 14, 14), tr = 0, sig = nil, setMsg = nil, setT = -99, lastR = nil }
  do   -- 测距进度条（战雷默认瞄准镜：rangefinderProgressBarColor1 绿 0,255,0 / 2 白 255,255,255，都是四分之一不透明）
    local W = SD.WT.rfBar
    local back = Instance.new("Frame")
    back.Name = "GsRfBar"
    back.AnchorPoint = V2(0, 0.5)
    back.BorderSizePixel = 0
    back.BackgroundColor3 = RGB(W.back[1], W.back[2], W.back[3])
    back.BackgroundTransparency = 1 - W.back[4] / 255
    back.ZIndex = 7
    back.Visible = false
    back.Parent = root
    local fill = Instance.new("Frame")
    fill.Name = "Fill"
    fill.BorderSizePixel = 0
    fill.BackgroundColor3 = RGB(W.fill[1], W.fill[2], W.fill[3])
    fill.BackgroundTransparency = 1 - W.fill[4] / 255
    fill.Size = UDim2.new(0, 0, 1, 0)
    fill.ZIndex = 7
    fill.Parent = back
    cur.rfBack, cur.rfFill = back, fill
  end
  do   -- 防空瞄准镜的大圆圈（12-02 用户「它是圆形 非常细的线 清晰的线」）：和十字同心、一像素的绿线（UIStroke 描的圆，边缘干净）
    local f = Instance.new("Frame")
    f.Name = "AaRing"
    f.BackgroundTransparency = 1
    f.AnchorPoint = V2(0.5, 0.5)
    f.Position = UDim2.fromScale(0.5, 0.5)
    f.ZIndex = 6
    f.Visible = false
    f.Parent = root
    local cr = Instance.new("UICorner")
    cr.CornerRadius = UDim.new(0.5, 0)
    cr.Parent = f
    local sk = Instance.new("UIStroke")
    sk.Color, sk.Thickness = AA_GREEN, 1
    sk.Parent = f
    cur.ring = f
    -- 中间那个白色小圈：鼠标指的地方（12-02 用户「那个圆环不是提前量 是我的鼠标」）——镜头跟着鼠标，所以就在正中；一像素白线
    local mf = Instance.new("Frame")
    mf.Name = "AaMouse"
    mf.BackgroundTransparency = 1
    mf.AnchorPoint = V2(0.5, 0.5)
    mf.Position = UDim2.fromScale(0.5, 0.5)
    mf.ZIndex = 7
    mf.Visible = false
    mf.Parent = root
    local mc = Instance.new("UICorner")
    mc.CornerRadius = UDim.new(0.5, 0)
    mc.Parent = mf
    local ms = Instance.new("UIStroke")
    ms.Color, ms.Thickness = RGB(244, 244, 242), 1
    ms.Parent = mf
    cur.mouse, cur.mouseS = mf, ms
  end
  o.cur = cur
  local COL = {
    day = RGB(14, 14, 14), nv = RGB(10, 18, 10), ir = RGB(206, 236, 206), whot = RGB(238, 238, 238), bhot = RGB(14, 14, 14),
    night = RGB(232, 92, 56),   -- 白天通道夜里分划照明（真镜子的红色照明）：天黑了自动开，不然黑线看不见
  }

  -- 光电模式、年代变了（Drive applyMode 调）：分划是哪一家、什么颜色、亮度
  --   m 光电模式（day / nv / ir / whot / bhot），kit WtOptics.kit 的结果，st 正在开的车（retNight、retLvl、symLvl）
  function o.mode(m, kit, st)
    local tk = st and st.em and st.em:GetAttribute("TreeKey")
    local name, fam = SD.familyOf(kit, st and st.d and st.d.id, tk, st and st.d and st.d.cat)
    cur.famName, cur.fam, cur.mode, cur.kit = name, fam, m, kit
    cur.night = (G.isNight and G.isNight()) and true or false
    cur.east = kit and kit.east == true
    local col = COL[m] or COL.day
    cur.lit = m == "day" and ((st and st.retNight) or cur.night) and true or false
    if cur.lit then col = COL.night end
    if fam and fam.real and m == "day" then   -- 真镜子：刻的线白天是黑的、夜里照明成橙色；M1 的淡红、豹 2 的淡黄是射进来的，白天也亮着
      if fam.ret == "pink" then col = cur.lit and RGB(214, 92, 92) or RGB(255, 118, 126)
      elseif fam.ret == "cream" then col = cur.lit and RGB(222, 206, 160) or RGB(255, 246, 218)
      elseif fam.ret == "glow" then col = cur.lit and RGB(142, 196, 126) or RGB(189, 255, 168)
      elseif cur.lit then col = RGB(240, 134, 94)
      else col = RGB(8, 9, 8) end
    end
    cur.col = col
    cur.tr = ({ 0, 0.25, 0.5, 0.75 })[((st and st.retLvl) or 0) + 1] or 0
    cur.symTr = ({ 0, 0.3, 0.6, 1 })[((st and st.symLvl) or 0) + 1] or 0
    for _, c in ipairs({ RC, DC, HC, MC }) do c.col, c.tr = col, cur.tr end
    if fam and fam.aa then   -- 防空瞄准镜：顶上航向带是绿的；十字、刻度是深灰的细线（截图）
      HC.col, MC.col = AA_GREEN, AA_GREEN
      if col == COL.day then RC.col = RGB(30, 30, 30) end
    end
    for _, t in ipairs({ rangeT, ammoT, statT, setT }) do t.TextColor3, t.TextTransparency = col, cur.symTr end
    readyS.Color, readyS.Transparency = col, cur.symTr
    readyB.BackgroundColor3 = col
    cur.sig = nil
    G.gunSightFamily = name   -- 测试、车里的面板看
    G.gunSightKit = kit   -- 测试看（圆框按有没有热像分两种）
  end

  -- 密位 → 像素
  local function geom(fov, unit)
    local vp = cam.ViewportSize
    local F = (vp.Y / 2) / math.tan(math.rad(fov) / 2)
    local rpm = SD.rad(unit)
    return { F = F, rpm = rpm, vp = vp, hw = vp.X / 2, hh = vp.Y / 2, m = function(mil) return F * math.tan(mil * rpm) end }
  end
  o.geom = geom

  -- 横线 + 刻度（每 step 密位一格，每 label 密位写数），full：线一直画到屏幕边（光学镜子），不然只画到刻度外一点（数字火控）
  local function drawLat(c, P, L, full)
    local m = P.m
    local gap = math.max(m(L.gap), 9)
    local tickPx = m(L.step)
    local outer = full and (P.hw + 4) or math.max(m(L.ext + 4), gap + 30)
    c.line(-outer, 0, -gap, 0)
    c.line(gap, 0, outer, 0)
    if tickPx < 3 then return end   -- 倍率太低、刻度挤成一团：只留横线
    local labEvery = L.label
    while m(labEvery) < 22 do labEvery *= 2 end   -- 字之间至少 22 像素
    local k = L.step
    while k <= L.ext + 1e-6 do
      local x = m(k)
      local lab = (k % L.label) == 0
      local len = lab and math.max(m(1.6), 7) or math.max(m(0.9), 4)
      for s = -1, 1, 2 do
        c.line(s * x, 0, s * x, -len)
        if lab and (k % labEvery) == 0 then c.text(s * x, -len - 9, tostring(k), 12) end
      end
      k += L.step
    end
  end

  -- 表尺：竖线左边一列（苏式，截图那样）或者北约式的横杠，每 200 米一格、400 米写数；装定的那个距离在中心
  local function drawLadder(c, P, fam, lad)
    local m = P.m
    local lastLab = -1e9
    for i, it in ipairs(lad) do
      local y = m(it.y)
      if y > -P.hh * 0.45 and y < P.hh + 4 and math.abs(y) >= 3 then
        local lab = it.label ~= nil
        if fam.ladder == "bars" then   -- 北约：横杠居中、越远越短，数写在右边
          local half = math.max(5, 12 - i * 0.35)
          c.line(-half, y, half, y)
          if lab and y - lastLab >= 13 then c.text(half + 5, y, it.label, 12, 0) lastLab = y end
        else
          local len = lab and 13 or 7
          c.line(-1, y, -len, y)
          if lab and y - lastLab >= 13 then c.text(-len - 4, y, it.label, 12, 1) lastLab = y end
        end
      end
    end
  end

  -- 上方各弹种表尺 + 指示线（苏式；这一块按像素排，不随倍率缩放——真镜子上它也是表尺不是角度）
  local function drawTop(c, P, ts)
    if not ts then return end
    local s = math.clamp(P.vp.Y / 720, 0.8, 1.6)
    local x0, y0, h = -P.hw * 0.36, -P.hh * 0.5, P.hh * 0.3   -- 中心左上方（左上角是提示框、比分条下面是目标那行字）
    local dxc = 34 * s
    local zh = G.isZh()   -- 多语言（11-28）：中文（简 / 繁）
    for ci, col in ipairs(ts.cols) do
      local x = x0 + (ci - 1) * dxc
      c.line(x, y0, x, y0 + h, 1)
      local name = ({ ap = G.L("穿", "AP"), heat = G.L("破", "HEAT"), mpat = G.L("多", "MP"), he = G.L("榴", "HE") })[col.cls] or col.cls
      c.text(x, y0 - 12, name, 12)
      local lastY = -1e9
      for _, tk in ipairs(col.ticks) do
        local y = y0 + tk.t * h
        c.line(x, y, x + (tk.label and 6 or 3) * s, y, 1)
        if tk.label and y - lastY >= 11 then c.text(x + 8 * s, y, tk.label, 10, 0) lastY = y end
      end
    end
    -- 指示线：横着跨所有列（装定的距离；一根线在每一列上读出那种弹的距离）
    local yi = y0 + ts.ind * h
    c.line(x0 - 8 * s, yi, x0 + (#ts.cols - 1) * dxc + 14 * s, yi, 1)
    c.line(x0 - 8 * s, yi, x0 - 14 * s, yi - 4 * s, 1)
    c.line(x0 - 8 * s, yi, x0 - 14 * s, yi + 4 * s, 1)
  end

  -- 测距曲线：目标高 h 米，在各距离（百米）上有多高（密位，真角度）；底线上一排竖杠，杠顶连成曲线，数写在底线下面
  local function drawStadia(c, P, h, unit, cx, cy, span)
    local m = P.m
    local R = SD.STADIA_R
    local pts = {}
    c.line(cx, cy, cx + span, cy, 1)
    for i, r in ipairs(R) do
      local x = cx + (i - 1) / (#R - 1) * span
      local hp = m(SD.stadiaMils(h, r, unit))
      c.line(x, cy, x, cy - hp, 1)
      c.text(x, cy + 9, tostring(r), 10)
      pts[i] = { x, cy - hp }
    end
    for i = 1, #pts - 1 do c.line(pts[i][1], pts[i][2], pts[i + 1][1], pts[i + 1][2], 1) end
  end

  -- 瞄准标
  local function drawCenter(c, P, fam)
    local m = P.m
    if fam.center == "chev" then   -- 苏式 ^：尖在瞄准点
      local hgt, wid = math.max(m(2.0), 9), math.max(m(1.25), 5.5)
      c.line(0, 0, -wid, hgt)
      c.line(0, 0, wid, hgt)
    elseif fam.center == "box" then   -- 方框，四个角留空
      local s = math.max(m(1.0), 6)
      local e = s * 0.55
      c.line(-e, -s, e, -s)
      c.line(-e, s, e, s)
      c.line(-s, -e, -s, e)
      c.line(s, -e, s, e)
    elseif fam.center == "dot" then   -- 十字留空 + 中心一个点
      local g, l = math.max(m(fam.lat.gap), 9), math.max(m(fam.lat.gap + 2), 16)
      c.line(0, -g, 0, -l)
      c.line(-1, 0, 1, 0, 2)   -- 中心一个 2 像素的点
    else   -- cross：十字留空（上面那根细线一直到顶）
      local g = math.max(m(fam.lat.gap), 9)
      c.line(0, -g, 0, -P.hh - 4, 1)
    end
  end

  -- 防空瞄准镜（SightDefs aa，12-02 用户「防空车开镜是这样的」）：横线、竖线铺满全屏、从中心穿过不留空；横线上每 4 密位一格、
  --   每 8 密位写数（写在线上面），刻度上下都出头、写数的那根长一点。截图上这把尺子是电子分划、按屏幕大小画的（换倍率不缩放）：
  --   ±32 一共占屏幕高的 0.53，每格（4）0.033 屏高
  local function drawAa(c, P, L)
    local H = P.vp.Y
    c.line(-P.hw - 4, 0, P.hw + 4, 0)
    c.line(0, -P.hh - 4, 0, P.hh + 4)
    local u = H * 0.033 / L.step   -- 一个单位多少像素
    local lenL, lenS = math.max(H * 0.022, 7), math.max(H * 0.014, 4)
    local ts = math.max(9, math.floor(H * 0.0135))   -- 刻度上的数小小的（截图上约 0.012 屏高）
    local k = L.step
    while k <= L.ext + 1e-6 do
      local x = k * u
      if x > P.hw then break end
      local lab = (k % L.label) == 0
      local len = lab and lenL or lenS
      for s = -1, 1, 2 do
        c.line(s * x, -len, s * x, len)
        if lab then c.text(s * x, -lenL - math.max(H * 0.014, 8), tostring(k), ts) end
      end
      k += L.step
    end
  end

  -- 战雷的默认网格瞄准镜（SightDefs wt / S.WT，12-04）：横线、竖线从中心穿过铺满全屏；横线上每 4 密位一格（上下都出头：写数的 3 密位、
  --   不写数的 2 密位，跟着倍率缩放）、每 8 密位写数；竖线左边一列距离刻度（位置、长短按屏幕高度的比例：不随倍率变）——每 200 米一根、
  --   每 400 米一根长的写百米数；中心竖线上同样的距离各一根小刻度。刻度往下排到屏幕底；装定了距离整列往上挪（装定的那个距离对着横线）
  local function drawWt(c, P, L, lad)
    local W = SD.WT
    local H, m = P.vp.Y, P.m
    local K = P.k or 1   -- 当前倍率 ÷ 最低倍率：按「屏高」定的那些尺寸（字、距离刻度的位置和长短）跟着放大（12-06，见 SightDefs.WT）
    local HK = H * K
    c.font = Enum.Font.SourceSansBold
    local lw = math.max(1, math.floor(H / 1080 * W.lineW + 0.5))
    c.line(-P.hw - 4, 0, P.hw + 4, 0, lw)
    c.line(0, -P.hh - 4, 0, P.hh + 4, lw)
    local ts = math.max(9, math.floor(HK * W.font + 0.5))
    if m(L.step) >= 3 then
      local labEvery = L.label
      while m(labEvery) < ts * 1.6 do labEvery *= 2 end
      local lenL = math.max(m(W.hTick[1]), 6)
      local k = L.step
      while k <= L.ext + 1e-6 do
        local x = m(k)
        if x > P.hw then break end
        local lab = (k % L.label) == 0
        local len = lab and lenL or math.max(m(W.hTick[2]), 4)
        for sg = -1, 1, 2 do
          c.line(sg * x, -len, sg * x, len, lw)
          if lab and (k % labEvery) == 0 then c.text(sg * x, -lenL - HK * W.hLabGap - ts * 0.36, tostring(k), ts) end
        end
        k += L.step
      end
    end
    if not lad or #lad == 0 then return end
    -- 低倍率、初速高的弹（尾翼稳定脱壳穿甲弹 200 米才一两个像素）刻度会糊成一块黑：两根之间不到 3 像素就隔几格画一根
    --   （每 400 / 800 / 2000 米一根，长的那根照旧是隔一根一长、写百米数）。倍率够、弹道弯的照战雷：每 200 米一根、每 400 米写数
    local stride = 1
    do
      local px = lad[2] and math.abs(m(lad[2].y) - m(lad[1].y)) or 99   -- 头两格的间距（越远越稀，头上最密）
      for _, n in ipairs({ 1, 2, 4, 10, 20 }) do
        stride = n
        if px * n >= 3 then break end
      end
    end
    local lastLab = -1e9
    for _, it in ipairs(lad) do
      local y = m(it.y)
      if y > P.hh + 4 then break end
      local idx = math.floor(it.r / 200 + 0.5)
      if y > -P.hh and idx % stride == 0 then
        local major = idx % (2 * stride) == 0
        local e = major and W.ladMajor or W.ladMinor
        c.line(e[1] * HK, y, e[2] * HK, y, lw)
        local ah = (major and W.axis[2] or W.axis[1]) * HK
        if math.abs(y) > lw then c.line(-ah, y, ah, y, lw) end
        if major and math.abs(y - lastLab) >= ts * 0.82 then
          c.text(W.ladLab * HK, y, tostring(math.floor(it.r / 100 + 0.5)), ts, 1)
          lastLab = y
        end
      end
    end
  end

  local function drawReticle(fam, P, info)
    RC.begin()
    RC.font = nil   -- 别的分划用等宽字；战雷那套在 drawWt 里换粗体
    local isAa = fam ~= nil and fam.aa == true
    cur.ring.Visible, cur.mouse.Visible = isAa, false   -- 12-06 夜用户「开镜那个白圈去掉吧」：镜里不画鼠标的白圈（坦克、防空车都不画）
    if cur.mouse.Position.X.Offset ~= 0 or cur.mouse.Position.Y.Offset ~= 0 then cur.mouse.Position = UDim2.fromScale(0.5, 0.5) end
    if fam and fam.wt then
      drawWt(RC, P, fam.lat, info.ladder)
    elseif isAa then
      drawAa(RC, P, fam.lat)
      local d = math.floor(P.vp.Y * 0.6 + 0.5)   -- 截图上圆的半径约 0.215 屏高；12-03「镜子太小了」放大到直径 0.6 屏高
      cur.ring.Size = UDim2.fromOffset(d, d)
      local md = math.floor(P.vp.Y * 0.038 + 0.5)   -- 截图上小圈约 0.04 屏高
      cur.mouse.Size = UDim2.fromOffset(md, md)
    elseif fam then
      local classic = fam.ladder ~= nil
      drawLat(RC, P, fam.lat, classic)
      drawCenter(RC, P, fam)
      -- 中心往下的竖线：光学镜子画到屏幕底（表尺挂在上面），数字火控只一小截
      local y0 = math.max(P.m(fam.vline or 3), 9)
      local y1 = classic and (P.hh + 4) or math.max(P.m(fam.vlen or 10), y0 + 14)
      RC.line(0, y0, 0, y1)
      if classic and info.ladder then drawLadder(RC, P, fam, info.ladder) end
      if fam.top and info.top then drawTop(RC, P, info.top) end
      if fam.stadia then drawStadia(RC, P, fam.stadia, fam.unit, -P.hw * 0.56, P.hh * 0.32, P.hw * 0.3) end   -- 左下（再往下是损伤图）
    end
    RC.finish()
  end

  -- 顶上方位刻度：镜头朝向（度），刻度跟着视场——一度多少像素和画面上一样
  local CARD = { [0] = "N", [90] = "E", [180] = "S", [270] = "W" }
  local tape = { vx = nil, vy = nil, px = nil, col = nil, tr = nil, base = 0, xo = nil }
  local function drawTape(P, hdg, wt, tp)   -- tp：车外（第三人称）那条——位置高一点、白字带描边
    local s = math.clamp(P.vp.Y / 720, 0.9, 1.7)   -- 同顶上那一行（TopLine）的缩放
    local y = -P.hh + (tp and 88 or 128) * s   -- 顶上是比分、时间、占领进度（TopLine，到 66）：刻度放在它下面
    local half = P.hw * 0.34
    if wt then half = P.vp.Y * (tp and 0.17 or SD.WT.tape.fade) end   -- 窄窄一段，离中心越远越淡（下面每帧算）；车外再窄一点
    local pxDeg = P.F * math.rad(1)
    local d = ((hdg - tape.base + 540) % 360) - 180   -- 镜头离带子中间多少度
    if tape.vx ~= P.vp.X or tape.vy ~= P.vp.Y or math.abs((tape.px or 0) - pxDeg) > 1e-3 or tape.col ~= HC.col or tape.tr ~= HC.tr
      or tape.tp ~= tp or tape.wt ~= wt or math.abs(d) * pxDeg > half then
      tape.vx, tape.vy, tape.px, tape.col, tape.tr, tape.tp, tape.wt = P.vp.X, P.vp.Y, pxDeg, HC.col, HC.tr, tp, wt
      tape.base, d, tape.xo = hdg, 0, nil
      local H = math.floor(34 * s + 0.5)
      local yc = y - 2 * s   -- 框的中线：字在上、刻度在下
      local ty = y - yc
      local span = half * 3
      tapeClip.Size = UDim2.fromOffset(math.floor(2 * half + 0.5), H)
      tapeClip.Position = UD2(0.5, 0, 0.5, math.floor(yc + 0.5))
      HC.root.Size = UDim2.fromOffset(math.floor(2 * span + 0.5), H)
      HC.font = tp and G.Theme.F.num or nil   -- 车外：同顶上那一行的窄体数字
      HC.begin()
      local minor, major = SD.tapeSteps(pxDeg, wt and P.vp.Y or nil)
      local a = math.floor((hdg - span / pxDeg) / minor) * minor
      tape.items = wt and {} or nil
      while (a - hdg) * pxDeg <= span do
        local x = (a - hdg) * pxDeg
        if x >= -span then
          local aa = a % 360
          local big = math.abs(aa / major - math.floor(aa / major + 0.5)) < 1e-6   -- 小刻度可能是 2.5°：不能用 % 判整除
          local ln = HC.line(x, ty, x, ty + (big and 8 or 4) * s, 1)
          local tx = nil
          if big then
            local ai = math.floor(aa + 0.5) % 360
            tx = HC.text(x, ty - 8 * s, CARD[ai] or tostring(ai), tp and math.floor((CARD[ai] and 14 or 12) * s + 0.5) or 13)   -- 正北 / 东 / 南 / 西写字母（官方截图：345 350 355 N 5 10）
          end
          if tx then tx.TextStrokeTransparency = tp and 0.7 or 1 end   -- 车外：白字压在景物上，带一圈暗描边
          if wt then table.insert(tape.items, { x = x, l = ln, t = tx }) end
        end
        a += minor
      end
      HC.finish()
      MC.begin()
      if tp then
        tape.pin = MC.line(0, y + 11 * s, 0, y + 17 * s, math.max(1, math.floor(1.6 * s + 0.5)))   -- 正中一小竖
      else
        tape.pin = nil
        MC.line(-6 * s, y + 16 * s, 0, y + 10 * s, 1)
        MC.line(6 * s, y + 16 * s, 0, y + 10 * s, 1)
      end
      MC.finish()
    end
    local lit = tp and tape.lit or 1   -- 车外那条平时不出现，转着找目标时才浮出来（o.tape3 算）
    local xo = math.floor(-d * pxDeg + 0.5)
    if xo ~= tape.xo or lit ~= tape.was then
      tape.xo, tape.was = xo, lit
      if tape.pin then tape.pin.BackgroundTransparency = 1 - 0.8 * lit end
      HC.root.Position = UD2(0.5, xo, 0.5, 0)
      if tape.items then   -- 战雷的方位带：正中间最清楚，往两边淡下去（只有带子挪了才算）
        local base = 1 - (1 - HC.tr) * lit
        for _, it in ipairs(tape.items) do
          local u = math.abs(it.x + xo) / half
          if u < 1.15 then
            local tr = base + (1 - base) * math.clamp((u - 0.85) / 0.15, 0, 1)   -- 中间一大段清楚，最外一成半淡出
            tr = math.floor(tr * 16 + 0.5) / 16   -- 十六档：转镜头时大多数刻度这一帧不用写
            if it.tr ~= tr then
              it.tr = tr
              it.l.BackgroundTransparency = tr
              if it.t then
                it.t.TextTransparency = tr
                if tp then it.t.TextStrokeTransparency = 0.7 + 0.3 * tr end
              end
            end
          end
        end
      end
    end
  end
  o.tapeState = function() return { base = tape.base, xo = tape.xo, clip = tapeClip, strip = HC.root } end   -- 测试用

  G.gunSightReal = function() return cur.fam ~= nil and cur.fam.real == true end   -- Hud：真镜子里把比分条、据点收起来
  local function drawTrack(trk, P)   -- 自动跟踪锁着的车：四个角的框
    local ok, pv = pcall(function() return trk:GetPivot().Position end)
    if not ok then return end
    local sp, on = cam:WorldToViewportPoint(pv)
    if not on then return end
    local dx, dy, b = sp.X - P.hw, sp.Y - P.hh, 22
    DC.line(dx - b, dy - b, dx - b * 0.4, dy - b, 1) DC.line(dx + b * 0.4, dy - b, dx + b, dy - b, 1)
    DC.line(dx - b, dy + b, dx - b * 0.4, dy + b, 1) DC.line(dx + b * 0.4, dy + b, dx + b, dy + b, 1)
    DC.line(dx - b, dy - b, dx - b, dy - b * 0.4, 1) DC.line(dx - b, dy + b * 0.4, dx - b, dy + b, 1)
    DC.line(dx + b, dy - b, dx + b, dy - b * 0.4, 1) DC.line(dx + b, dy + b * 0.4, dx + b, dy + b, 1)
  end

  -- info（Drive 每帧给）：
  --   am / wid / amKey 弹、炮、弹种键（不是坦克炮时 nil）；R0 装定距离（米，没装定是 bs 战斗瞄准距离）；man / est 手动装定、车长估的；
  --   markPt 炮管实际指着的点（世界坐标，不含超高角）；trk 自动跟踪锁着的车；fcs 火控状态（数字读数）；ready 装好弹；yaw 镜头偏航
  function o.step(st, info)
    local fam = cur.fam
    if not fam then return end
    -- 天黑了 / 天亮了：白天通道的分划自动开 / 关照明（不然半夜黑线看不见）
    local nightNow = (G.isNight and G.isNight()) and true or false
    if nightNow ~= cur.night and cur.kit then o.mode(cur.mode, cur.kit, st) end
    local fov = cam.FieldOfView
    local P = geom(fov, fam.unit)
    -- 当前倍率 ÷ 最低倍率（战雷的分划跟着放大）：视场的正切之比
    P.k = (fam.wt and info.fov1) and math.max(1, math.tan(math.rad(info.fov1) / 2) / math.tan(math.rad(fov) / 2)) or 1
    if fam.real then layoutVig(P.vp, fam.key, fam.stop)
    else layoutVig(P.vp, (fam.aa == true) and "aa" or ((cur.kit and string.sub(cur.kit.nv or "", 1, 2) == "th") and "mod" or "old")) end
    -- 对焦、开炮的一糊
    do
      local now = os.clock()
      if st.hazeT and st.hazeT ~= cur.lastFire then cur.lastFire, cur.fireSeen = st.hazeT, now end   -- 单发的炮才糊一下（机炮连射不糊）
      local fs = 0
      if cur.focusT then
        local u = math.clamp((now - cur.focusT) / 0.28, 0, 1)
        fs = 9 * (1 - u) ^ 3
      end
      if cur.fireSeen then fs += 3 * math.exp(-(now - cur.fireSeen) * 10) end
      focus.Size = fs
      focus.Enabled = fs > 0.05
      local ft = cur.focusT and math.clamp((now - cur.focusT) / 0.22, 0, 1) or 1
      vfade.BackgroundTransparency = ft * ft * (3 - 2 * ft)
    end
    -- 真镜子：分划、读数全在 SightArt 里画（遮罩底下）；这里只剩自动跟踪的框
    if fam.real then
      local now = os.clock()
      if cur.sig ~= "real" then
        cur.sig = "real"
        RC.begin()
        RC.finish()
        cur.ring.Visible, cur.mouse.Visible = false, false
        rangeT.Visible, ammoT.Visible, readyB.Visible, statT.Visible, setT.Visible, cur.rfBack.Visible = false, false, false, false, false, false
        tapeShow(false)
      end
      DC.begin()
      if info.trk and info.trk.Parent then drawTrack(info.trk, P) end
      DC.finish()
      ART.step(st, info, fam, cur.mode, geom, cur.col, cur.tr, cur.lit, now, math.clamp(now - (cur.artT or now), 0, 0.1))
      cur.artT = now
      return
    end
    ART.hide()
    -- 表尺、上方表尺（弹种、装定距离变了才重算）
    local R0 = info.R0 or 0
    local key = info.amKey or ""
    local sig = string.format("%s|%d|%d|%.3f|%s|%d|%s|%s|%.2f", cur.famName, P.vp.X, P.vp.Y, fov, key, math.floor(R0 + 0.5), cur.mode,
      tostring(cur.col), cur.tr)
    if sig ~= cur.sig then
      cur.sig = sig
      if fam.ladder and info.am then info.ladder = SD.ladder(BAL, info.am, R0, fam.unit, fam.wt and SD.WT.rmax or nil) end
      if fam.top and info.wid then info.top = SD.topScales(BAL, info.wid, key, R0, G.driveAmmoList and G.driveAmmoList() or nil) end
      drawReticle(fam, P, info)
      o.lastLadder, o.lastTop = info.ladder, info.top
    end
    -- 每帧：炮管指向（小圈）、自动跟踪框
    DC.begin()
    local mouseOn = false
    if info.markPt and info.markMouse and fam.wt then
      -- 战雷式：画面跟着炮走。镜里不画鼠标的圈（12-06 夜用户先说「那是鼠标的圈啊而且没那么小」，接着「开镜那个白圈去掉吧」）
      if cur.mouse.Visible ~= mouseOn then cur.mouse.Visible = mouseOn end
    elseif fam.aa then
      -- 防空镜：正中那个白色细圈只在选着防空导弹时画（它就是导引头的圈：没锁时停在正中）；打炮时不画（用户「开镜那个白圈去掉吧」）
      local want = info.sam == true
      if cur.mouse.Visible ~= want then cur.mouse.Visible = want end
    elseif info.markPt then
      local sp, on = cam:WorldToViewportPoint(info.markPt)
      if on then
        local dx, dy = sp.X - P.hw, sp.Y - P.hh
        if dx * dx + dy * dy > 16 then   -- 偏出中心 4 像素以上才画（炮塔还没转过来）
          local r = 8
          DC.line(dx - r, dy, dx - 3, dy, 1)
          DC.line(dx + 3, dy, dx + r, dy, 1)
          DC.line(dx, dy - r, dx, dy - 3, 1)
          DC.line(dx, dy + 3, dx, dy + r, 1)
        end
      end
    end
    if info.trk and info.trk.Parent then drawTrack(info.trk, P) end
    DC.finish()
    -- 方位刻度
    do   -- 镜里的方位带：颜色跟分划（防空镜是绿的）
      local tc = (fam.aa and AA_GREEN) or cur.col
      HC.col, HC.tr, MC.col, MC.tr = tc, cur.tr, tc, cur.tr
      tapeShow(true)
      drawTape(P, SD.heading(info.yaw or 0), fam.wt == true, false)
    end
    -- 数字读数（数字火控、TPD-K1 一类有激光的）：镜下一行
    local digital = fam.digital == true or (fam.digital == "lrf" and info.lrf)
    local s = math.clamp(P.vp.Y / 720, 0.8, 1.6)
    local yb = P.hh * 0.44
    rangeT.Visible, ammoT.Visible, readyB.Visible, statT.Visible = digital and info.am ~= nil, digital and info.am ~= nil, digital and info.am ~= nil, digital
    if fam.wt then
      -- 战雷的默认瞄准镜：镜里只有两个读数——测距的结果（中心线右边、上方，一个数，单位米）和装定的距离（中心左下）。
      --   测距中是一根进度条（绿的填充、半透明的底）。弹种、待发看下面的弹药栏
      local W = SD.WT
      local H = P.vp.Y * (P.k or 1)   -- 位置、字号跟着倍率放大（同分划）
      local f = info.fcs or {}
      local fs = math.max(12, math.floor(H * W.rf.font + 0.5))
      if rangeT.Font ~= Enum.Font.SourceSansBold then rangeT.Font, setT.Font = Enum.Font.SourceSansBold, Enum.Font.SourceSansBold end
      local measured = f.R ~= nil and f.laseT ~= nil and not f.man
      rangeT.Visible = measured and not f.estimating
      if rangeT.Visible then
        rangeT.Text = tostring(math.floor(f.R + 0.5))
        rangeT.TextSize = fs
        rangeT.TextTransparency = cur.symTr
        rangeT.TextXAlignment = Enum.TextXAlignment.Left
        rangeT.AnchorPoint = V2(0, 0.5)
        rangeT.Size = UDim2.fromOffset(fs * 5, fs + 6)
        rangeT.Position = UD2(0.5, math.floor(H * W.rf.x + 0.5), 0.5, math.floor(H * W.rf.y + 0.5))
      end
      local bw, bh = math.floor(H * W.rfBar.w + 0.5), math.max(3, math.floor(H * W.rfBar.h + 0.5))
      cur.rfBack.Visible = f.estimating == true
      if f.estimating then
        if not cur.rfT0 then cur.rfT0 = os.clock() end
        local total = math.max((f.estT or (cur.rfT0 + 2)) - cur.rfT0, 0.05)
        local k = math.clamp((os.clock() - cur.rfT0) / total, 0, 1)
        cur.rfBack.Size = UDim2.fromOffset(bw, bh)
        cur.rfBack.Position = UD2(0.5, math.floor(H * W.rf.x + 0.5), 0.5, math.floor(H * W.rf.y + 0.5))
        cur.rfFill.Size = UDim2.new(k, 0, 1, 0)
      else
        cur.rfT0 = nil
      end
      -- 装定的距离（手动拨的、测距以后自动装的）：一直写着；0 不写
      local R0n = math.floor((info.R0 or 0) + 0.5)
      setT.Visible = R0n > 0 and info.am ~= nil
      if setT.Visible then
        setT.Text = T("gs.sightSet", R0n)
        setT.TextTransparency = cur.symTr
        local fz = math.max(11, math.floor(H * W.corr.font + 0.5))
        setT.TextSize = fz
        setT.AnchorPoint = V2(0.5, 0.5)   -- 以那一点为中心（战雷：距离刻度的左上方）
        setT.TextXAlignment = Enum.TextXAlignment.Center
        setT.Size = UDim2.fromOffset(math.floor(H * 0.2), fz + 6)
        setT.Position = UD2(0.5, math.floor(H * W.corr.x + 0.5), 0.5, math.floor(H * W.corr.y + 0.5))
      end
      cur.lastR = f.R or -1
      return
    end
    if cur.rfBack.Visible then cur.rfBack.Visible = false end
    if rangeT.Font ~= Enum.Font.RobotoMono then rangeT.Font, setT.Font = Enum.Font.RobotoMono, Enum.Font.RobotoMono end
    if rangeT.AnchorPoint.X ~= 0.5 then   -- 从战雷那套换回来：读数的摆法复位
      rangeT.AnchorPoint, rangeT.TextXAlignment, rangeT.TextSize, rangeT.Size = V2(0.5, 0.5), Enum.TextXAlignment.Center, 22, UDim2.fromOffset(260, 28)
      setT.AnchorPoint, setT.TextXAlignment, setT.TextSize, setT.Size = V2(0, 0.5), Enum.TextXAlignment.Left, 15, UDim2.fromOffset(260, 21)
    end
    if digital and info.am then
      local f = info.fcs or {}
      -- 12-02 晚（「中间的分划和字」太丑）：只写四位数（没测距时是战斗装定距离，写淡一点），不再前面加「BS」
      rangeT.Text = f.R and ((f.lrf == "FIRST" and "F " or "") .. string.format("%04d", f.R)) or (f.noRet and "----" or string.format("%04d", info.bs or 0))
      rangeT.TextTransparency = f.R and cur.symTr or math.min(1, cur.symTr + 0.45)
      rangeT.Position = UD2(0.5, 0, 0.5, yb)
      ammoT.Text = info.am.sym or ""
      ammoT.Position = UD2(0.5, -120 * s, 0.5, yb)
      readyB.Visible = false   -- 待发的小黑方块不画了（12-02 晚）：待没待发看下面弹药栏
      statT.Text = info.status or ""
      statT.Position = UD2(0.5, 0, 0.5, yb - 26 * s)
    elseif digital then
      statT.Text = info.status or ""
      statT.Position = UD2(0.5, 0, 0.5, yb - 26 * s)
    end
    -- 装定距离改了：左边写一会儿（光学镜子没有数字读数，真车是看表尺上的指示线；这里照游戏那样提示一下）
    local now = os.clock()
    local f = info.fcs
    local Rk = f and (f.R or -1) or -1
    if cur.lastR ~= nil and Rk ~= cur.lastR and Rk >= 0 then
      cur.setMsg = info.est and T("gs.estR", Rk) or T("gs.sightSet", Rk)
      cur.setT = now
    end
    cur.lastR = Rk
    local estimating = f and f.estimating
    setT.Position = UD2(0.5, 26, 0.5, P.hh * 0.2)   -- 竖线右边（左边是表尺）
    if estimating then
      setT.Text = T("wtt.est")
      setT.TextTransparency = cur.symTr
      setT.Visible = true
    elseif cur.setMsg and now - cur.setT < 2.6 then
      setT.Text = cur.setMsg
      setT.TextTransparency = math.max(cur.symTr, math.clamp((now - cur.setT - 1.8) / 0.8, 0, 1))
      setT.Visible = true
    else
      setT.Visible = false
    end
  end

  -- 车外（第三人称）的方位带（12-04 照战雷：顶上比分条下面一直有一条，镜头朝哪边哪边在中间）；Drive 每帧调，yaw 镜头偏航
  --   12-27 用户「不要抢戏 游戏的重点在对局上」：没有底带，平时也不在——转着视角找目标（半秒里转过 12° 以上）才浮出来，停下一秒多自己淡掉
  local TP_COL = RGB(226, 226, 214)
  local scan = { yaw = nil, sum = 0, hot = 0, k = 0, t = 0 }
  function o.tape3(yaw)
    yaw = yaw or 0
    local now = os.clock()
    local dt = math.clamp(now - scan.t, 0, 0.2)
    scan.t = now
    if scan.yaw then
      local dy = math.abs((yaw - scan.yaw + math.pi) % (2 * math.pi) - math.pi)
      scan.sum = scan.sum * math.exp(-dt / 0.5) + math.deg(dy)
    end
    scan.yaw = yaw
    if scan.sum > 12 then scan.hot = now + 1.3 end
    local want = (now < scan.hot) and 1 or 0
    scan.k = (want > scan.k) and math.min(1, scan.k + dt / 0.18) or math.max(want, scan.k - dt / 0.7)
    if scan.k <= 0 then return end   -- 不调 tapeShow：四分之一秒后自己收起
    tape.lit = math.floor(scan.k * 10 + 0.5) / 10
    HC.col, HC.tr, MC.col, MC.tr = TP_COL, 0.2, TP_COL, 0.2
    tapeShow(true)
    drawTape(geom(cam.FieldOfView, 6000), SD.heading(yaw), true, true)
  end
  o.tapeScan = scan   -- 测试用

  function o.reset(on)   -- 进镜 / 出镜（Drive setSight）：下次进镜从头画；进镜对焦、出镜撤掉模糊
    cur.sig, cur.lastR, cur.setMsg, cur.artT = nil, nil, nil, nil
    ART.hide()
    if on then
      cur.focusT, cur.lastFire = os.clock(), nil
      focus.Size, focus.Enabled = 9, true
      vfade.BackgroundTransparency = 0
    else
      cur.focusT = nil
      focus.Size, focus.Enabled = 0, false
      vfade.BackgroundTransparency = 1
    end
  end

  ---------------------------------------------------------------- 车长望远镜
  -- 用户 11-27：「再做一个望远镜」，又「望远镜没有渐变啊」「这个做的没有3a游戏的感觉啊」——
  --   镜筒：两个圆（左右各在半边屏幕的裁剪框里：半边里两圆的并集正好是那一边的圆），圆外纯黑；
  --   圆里：边缘平滑地渐暗。12-27 换成炮长镜那种画法（一张自带的软边贴图）——原来 24 圈细环描边在真机上是一道道台阶
  --     （用户 12-02、12-03 说过炮长镜那一版「一道道台阶」「没有渐变」）；边上的色散细圈、斜着的白反光也去掉（战雷没有）；
  --   举起来：先黑、镜筒从小放到正常、画面从糊到清楚（0.35 秒）；转得快画面微糊、停下来清楚；镀膜偏暖、对比高一点；
  --   手的呼吸晃动在 Drive 的镜头上（只晃画面，不带炮塔）
  -- 单独一层、压在界面下面（DisplayOrder 2）：两个圆外面的黑只盖画面，比分条、小地图、弹药栏、损伤图照样在上面（战雷的望远镜也是这样）
  local bgui = Instance.new("ScreenGui")
  bgui.Name = "BinoView"
  bgui.ResetOnSpawn = false
  bgui.IgnoreGuiInset = true
  bgui.DisplayOrder = 2
  bgui.Parent = gui.Parent
  local bino = Instance.new("Frame")
  bino.Name = "Binoculars"
  bino.BackgroundTransparency = 1
  bino.Size = UDim2.fromScale(1, 1)
  bino.Visible = false
  bino.ZIndex = 8
  bino.Parent = bgui
  local function half(x)
    local clip = Instance.new("Frame")
    clip.Name = (x == 0) and "ClipL" or "ClipR"
    clip.BackgroundTransparency = 1
    clip.ClipsDescendants = true
    clip.Size = UDim2.fromScale(0.5, 1)
    clip.Position = UDim2.fromScale(x, 0)
    clip.ZIndex = 8
    clip.Parent = bino
    local function circle(name)
      local f = Instance.new("Frame")
      f.Name = name
      f.BackgroundTransparency = 1
      f.AnchorPoint = V2(0.5, 0.5)
      f.ZIndex = 8
      f.Parent = clip
      local cr = Instance.new("UICorner")
      cr.CornerRadius = UDim.new(0.5, 0)
      cr.Parent = f
      return f
    end
    local function ring(name, col, tr)
      local f = circle(name)
      local sk = Instance.new("UIStroke")
      sk.Color = col or Color3.new(0, 0, 0)
      sk.Transparency = tr or 0
      sk.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
      sk.Parent = f
      return { f = f, s = sk }
    end
    local L = { clip = clip }
    L.eye = ring("Eye")
    L.eye.s.Thickness = 1600
    L.parts = vigParts(clip, 8)
    return L
  end
  local LL = half(0)
  local RR = half(0.5)
  local function layoutLens(L, cx, cy, D)
    local pos = UDim2.fromOffset(cx, cy)
    L.eye.f.Size, L.eye.f.Position = UDim2.fromOffset(D, D), pos
    local R = D / 2
    vigPlace(L.parts, 0, cx, 0, cy, R * 0.68, R * 0.97, R * 1.25)   -- 到镜筒边上九成多黑，接上外面的纯黑
  end
  o.binoLens = { LL, RR }   -- 测试看
  local BC = canvas(bino, "BinoRet", 9)
  -- 底下的读数：垫一条两头渐隐的暗底（亮的天、雪地上也看得清）
  local strip = Instance.new("Frame")
  strip.Name = "BinoStrip"
  strip.AnchorPoint = V2(0.5, 1)
  strip.Size = UDim2.fromOffset(560, 52)
  strip.Position = UD2(0.5, 0, 1, -94)
  strip.BackgroundColor3 = Color3.new(0, 0, 0)
  strip.BackgroundTransparency = 0.45
  strip.BorderSizePixel = 0
  strip.ZIndex = 9
  strip.Parent = bino
  do
    local g = Instance.new("UIGradient")
    g.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(0.22, 0), NumberSequenceKeypoint.new(0.78, 0), NumberSequenceKeypoint.new(1, 1) })
    g.Parent = strip
  end
  local binoT = Instance.new("TextLabel")
  binoT.Name = "BinoInfo"
  binoT.BackgroundTransparency = 1
  binoT.Font = Enum.Font.RobotoMono
  binoT.TextSize = 16
  binoT.TextColor3 = (G.Theme and G.Theme.C.TEXT) or RGB(230, 232, 226)
  binoT.AnchorPoint = V2(0.5, 1)
  binoT.Size = UDim2.fromOffset(700, 22)
  binoT.Position = UD2(0.5, 0, 1, -100)   -- 弹药栏上面
  binoT.ZIndex = 10
  binoT.Parent = bino
  local binoH = binoT:Clone()
  binoH.Name = "BinoHint"
  binoH.TextSize = 13
  binoH.TextColor3 = (G.Theme and (G.Theme.C.MUTE or G.Theme.C.FAINT)) or RGB(170, 174, 168)
  binoH.Position = UD2(0.5, 0, 1, -124)
  binoH.Parent = bino
  -- 举起来那一下：先黑再亮
  local fade = Instance.new("Frame")
  fade.Name = "BinoFade"
  fade.BackgroundColor3 = Color3.new(0, 0, 0)
  fade.BorderSizePixel = 0
  fade.Size = UDim2.fromScale(1, 1)
  fade.BackgroundTransparency = 1
  fade.ZIndex = 12
  fade.Parent = bino
  local blurB = Instance.new("BlurEffect")   -- 对焦：举起来时从糊到清楚；转得快微糊
  blurB.Name = "BinoBlur"
  blurB.Size = 0
  blurB.Enabled = false
  blurB.Parent = Lighting
  local ccB = Instance.new("ColorCorrectionEffect")   -- 镀膜：偏暖、对比高一点、饱和度低一点
  ccB.Name = "BinoCC"
  ccB.Contrast, ccB.Saturation, ccB.Brightness, ccB.TintColor = 0.07, -0.06, 0.015, RGB(255, 247, 234)
  ccB.Enabled = false
  ccB.Parent = Lighting
  local banim = { t0 = -99, look = nil, pan = 0, lastT = nil }
  local binoSig, lensSig = nil, nil
  -- 倍率：举起来默认 SD.BINOC.mag（8 倍），滚轮在 mags 里一格一格换（用户 11-28「望远镜要能缩放」）；换了以后 Drive 把视场缓过去，
  --   分划按现在的视场重画（密位刻度、估距的格子跟着放大缩小，读数照样对）；下次举起来还是上次的倍率
  local BMAGS = SD.BINOC.mags or { SD.BINOC.mag }
  o.binoMag = SD.BINOC.mag
  o.binoFov = 70 / o.binoMag
  function o.binoZoom(dir)
    local at = 1
    for i, v in ipairs(BMAGS) do if v == o.binoMag then at = i end end
    local m = BMAGS[math.clamp(at + (dir or 0), 1, #BMAGS)]
    if m ~= o.binoMag then
      o.binoMag = m
      o.binoFov = 70 / m
      if G.sfx then pcall(G.sfx, "uiClick") end
    end
    return o.binoMag
  end

  function o.binoShow(on, kit)
    bino.Visible = on and true or false
    binoSig, lensSig = nil, nil
    if kit then cur.east = kit.east == true end   -- 望远镜的密位制跟着东西方（北约 6400）
    blurB.Enabled, ccB.Enabled = bino.Visible, bino.Visible
    if on then
      banim.t0, banim.look, banim.pan, banim.lastT = os.clock(), nil, 0, nil
      blurB.Size = 14
      fade.BackgroundTransparency = 0
    else
      blurB.Size = 0
    end
  end
  function o.binoOn() return bino.Visible end
  -- 手持的呼吸晃动（Drive 乘在镜头上；瞄准点、炮塔照旧按没晃的算）：两三个慢正弦叠起来，±0.05° 左右，8 倍下是几个像素的漂
  function o.binoSway()
    local t = os.clock()
    return CFrame.Angles(math.sin(t * 0.9 + 2) * 0.0006 + math.sin(t * 2.3) * 0.00022, math.sin(t * 1.1) * 0.0008 + math.sin(t * 2.7 + 1) * 0.00025, 0)
  end

  -- info：{ R 估的距离（米）, est 正在估, yaw 镜头偏航 }
  function o.binoStep(info)
    local vp = cam.ViewportSize
    local now = os.clock()
    local u = math.clamp((now - banim.t0) / 0.35, 0, 1)
    local e = 1 - (1 - u) ^ 3
    local D = vp.Y * 0.9 * (0.9 + 0.1 * e)   -- 举起来：镜筒从小放到正常
    local off = D * 0.27
    -- 举起来那 0.35 秒以后镜筒大小不变，窗口、镜筒没变就不再每帧重写（原来每帧写 170 来个属性）
    if not lensSig or lensSig[1] ~= vp.X or lensSig[2] ~= vp.Y or math.abs(lensSig[3] - D) > 0.01 then
      lensSig = { vp.X, vp.Y, D }
      layoutLens(LL, vp.X / 2 - off, vp.Y / 2, D)
      layoutLens(RR, off, vp.Y / 2, D)
    end
    local fa = math.clamp((now - banim.t0) / 0.16, 0, 1)
    if fade.BackgroundTransparency ~= fa then fade.BackgroundTransparency = fa end
    -- 转得快：画面微糊（眼睛、焦距跟不上），停下来清楚
    local lv = cam.CFrame.LookVector
    local dtv = banim.lastT and (now - banim.lastT) or 0
    banim.lastT = now
    if banim.look and dtv > 0 then
      local ang = math.acos(math.clamp(lv:Dot(banim.look), -1, 1)) / dtv
      local target = math.clamp((ang - 0.12) * 5, 0, 3)
      banim.pan += (target - banim.pan) * math.min(1, dtv * 8)
    end
    banim.look = lv
    -- 对焦放完、没在转：模糊几乎是 0——关掉（11-27 M3 丝滑：Size 0 也开着是白画一遍全屏后期）
    local bs = 14 * (1 - e) + banim.pan
    blurB.Size = bs
    local bOn = bino.Visible and bs > 0.05
    if blurB.Enabled ~= bOn then blurB.Enabled = bOn end
    local B = SD.BINOC
    local unit = (cur.east == false) and 6400 or B.unit   -- 北约的车：6400 制望远镜（M22 一类）
    local P = geom(cam.FieldOfView, unit)
    local sig = string.format("%d|%d|%.2f|%d", vp.X, vp.Y, cam.FieldOfView, unit)
    if sig ~= binoSig then
      binoSig = sig
      BC.begin()
      BC.col, BC.tr = RGB(22, 22, 20), 0.08   -- 刻在镜片上的线：深灰、一点点透（不是死黑的贴纸）
      local m = P.m
      -- 横的密位尺：每 5 密位一格、每 10 写数（苏式 BPC 望远镜的分划：10 20 30 40）
      local ext = m(B.lat.ext)
      BC.line(-ext, 0, ext, 0, 1)
      local k2 = B.lat.step
      while k2 <= B.lat.ext do
        local x = m(k2)
        local lab = (k2 % B.lat.label) == 0
        local len = lab and 9 or 5
        BC.line(x, 0, x, -len, 1)
        BC.line(-x, 0, -x, -len, 1)
        if lab then
          BC.text(x, -len - 8, tostring(k2), 11)
          BC.text(-x, -len - 8, tostring(k2), 11)
        end
        k2 += B.lat.step
      end
      -- 竖的密位尺：中心往下
      BC.line(0, 4, 0, m(B.vext), 1)
      local j = B.vstep
      while j <= B.vext do
        local y = m(j)
        BC.line(0, y, (j % 10 == 0) and 9 or 5, y, 1)
        if j % 10 == 0 then BC.text(16, y, tostring(j), 11, 0) end
        j += B.vstep
      end
      BC.line(-5, -4, 0, 0, 1)   -- 中心一个小 ^
      BC.line(5, -4, 0, 0, 1)
      drawStadia(BC, P, B.stadia, unit, P.hw * 0.18, P.hh * 0.42, P.hw * 0.24)
      BC.finish()
    end
    local hdg = SD.heading(info.yaw or 0)
    local rtxt
    if info.est then rtxt = T("wtt.est")
    elseif info.R then rtxt = T("gs.estR", info.R)
    else rtxt = T("gs.binoR") end
    binoT.Text = string.format("%s    %s    ×%d", rtxt, T("gs.hdg", math.floor(hdg + 0.5) % 360), o.binoMag or B.mag)
    binoH.Text = T("gs.binoHint")
  end

  return o
end

return GunSight

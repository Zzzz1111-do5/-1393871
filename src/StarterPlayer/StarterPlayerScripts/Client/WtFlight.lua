--!native
--!optimize 2
-- 全面大战场（客户端）——战雷式的开飞机界面
--   用户 11-24 夜：「飞机操作ui我记得有个版本已经帮我改成战争雷霆的了 现在完全不是」「战雷ui压根不是这样的」，发了 B 站战雷视频的截图
--   （米格-29、F-15 的空战）；「不同导弹有不同锁定范围 锁定前大圈和小圈都是白色的 锁定就都变成红色」「那个雷达屏在右侧」。
--   照截图和战雷 wiki（官方英文 wiki「Airborne radars」、中文 wiki「机载雷达」「雷达告警接收器」）做，图都是框和字拼的：
--   · 左上一列小字（标签灰白、数白色等宽）：节流阀（开加力写红色「110 % 加力」）、表速、速度、马赫数、海拔高、雷达高；
--     挂的弹一种一行（「空对空 4[左] R-73」：剩几发、下一发从哪边挂架打，选中的那行前面「›」；红外导引头追踪时标签换成红色「追踪」）、
--     热焰弹、干扰箔（每组诱饵弹里两样都有：一个数）、机炮（「机 炮 自动 150 30 毫米 GSh-30-1」）、燃油量（照现在的油门还能飞几分几秒）；
--     每台发动机的油温、引擎温度（开加力油温往上走、变橙色，后面写还能撑多久）
--   · 机头一个小 ⊕（固定机炮顺着机头打）；选了导弹：大圈是这种弹导引头能锁的离轴角（每种弹不一样大，近距格斗弹的大到出屏幕），
--     小圈是导引头看着哪（追踪时滑到目标上）——锁定前都是白的，锁上都变红
--   · 雷达跟踪着的目标：方框，右边距离、接近速度（越飞越远是负的），左下高度差，下面一个圈带一根线（目标往哪飞：线朝下迎头冲你来，朝上背对你跑）
--   · 顶上一条航向罗盘（雷达看到的敌机在上面是小三角，锁着的套框）；左边雷达告警圆盘（RWR：敌机雷达扫到你标型号，锁着你一条虚线连到中间，
--     导弹打过来「MSL」红色闪、实线）；底下中间「已选武器」「导引头」两行；右边雷达屏在 Radar.lua；右上圆形小地图（TankHud 的飞机模式）；
--     左下损伤图是 C 的 WtAir.lua
--   G.wtFlightStep(st, info)：AirHud 每帧调（G.wtFlightOn 开着时 AirHud 原来那套 MWT 式的收起来）；G.wtFlightOff() 下飞机收起
local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local UIS = game:GetService("UserInputService")

local WtFlight = {}

function WtFlight.init(G)
  local me = Players.LocalPlayer
  local cam = workspace.CurrentCamera
  local AD = require(RS:WaitForChild("AirDefs"))
  local V, V2, UD2 = Vector3.new, Vector2.new, UDim2.new
  local RGB = Color3.fromRGB
  local clamp, rad, deg = math.clamp, math.rad, math.deg
  local function T(k, ...) return G.T and G.T(k, ...) or k end
  local mobile = UIS.TouchEnabled and not UIS.KeyboardEnabled
  local TH = G.Theme   -- 统一外观（docs/style.md）
  local HUD = TH.C.HUD                     -- 战雷平显的绿（界面一律绿色：用户 11-21）
  local TXT, LAB = TH.C.TEXT, TH.C.MUTE   -- 左上：数白、标签灰白
  local RED, ORG, WHITE = TH.C.BAD, TH.C.WARN, Color3.new(1, 1, 1)
  local INK = RGB(0, 0, 0)
  local MONO, SANS = Enum.Font.RobotoMono, Enum.Font.Roboto
  G.wtFlightOn = true

  local gui = Instance.new("ScreenGui")
  gui.Name = "WtFlight"
  gui.ResetOnSpawn = false
  gui.IgnoreGuiInset = true
  gui.DisplayOrder = 5
  gui.Enabled = false
  gui.Parent = me:WaitForChild("PlayerGui")

  local function frame(parent, size, pos, col, tr, anchor)
    local f = Instance.new("Frame")
    f.Size, f.Position, f.AnchorPoint = size, pos or UD2(), anchor or V2()
    f.BackgroundColor3, f.BackgroundTransparency, f.BorderSizePixel = col or INK, tr or 1, 0
    f.Parent = parent
    return f
  end
  local function label(parent, size, pos, ts, col, font, anchor, align)
    local l = Instance.new("TextLabel")
    l.BackgroundTransparency = 1
    l.Size, l.Position, l.AnchorPoint = size, pos or UD2(), anchor or V2()
    l.Text, l.TextSize, l.TextColor3, l.Font = "", ts or 13, col or TXT, font or MONO
    l.TextXAlignment = align or Enum.TextXAlignment.Left
    l.TextStrokeTransparency, l.TextStrokeColor3 = 0.55, INK
    l.Parent = parent
    return l
  end
  local function ringOf(parent, px, col, th)   -- 一个圈：圆角框 + 描边
    local f = frame(parent, UDim2.fromOffset(px, px), UD2(0.5, 0, 0.5, 0), INK, 1, V2(0.5, 0.5))
    local c = Instance.new("UICorner")
    c.CornerRadius = UDim.new(0.5, 0)
    c.Parent = f
    local s = Instance.new("UIStroke")
    s.Color, s.Thickness, s.Transparency = col or WHITE, th or 1.4, 0
    s.Parent = f
    return f, s
  end
  local function seg(parent, col, th)   -- 一段线（setSeg 摆两头）
    local f = frame(parent, UDim2.fromOffset(2, th or 1.4), UD2(), col or HUD, 0, V2(0.5, 0.5))
    f.Visible = false
    return f
  end
  local function setSeg(f, x0, y0, x1, y1)
    local dx, dy = x1 - x0, y1 - y0
    f.Size = UDim2.fromOffset(math.sqrt(dx * dx + dy * dy), f.Size.Y.Offset)
    f.Position = UDim2.fromOffset((x0 + x1) / 2, (y0 + y1) / 2)
    f.Rotation = deg(math.atan2(dy, dx))
    f.Visible = true
  end

  local W = {}
  G.wtFlight = W   -- 测试用

  ---------------------------------------------------------------- 左上：参数表
  local LIST_X = mobile and 12 or 70   -- 让开左上角的菜单键（≡）、Roblox 自己那排按钮
  local list = frame(gui, UDim2.fromOffset(330, 470), UD2(0, LIST_X, 0, mobile and 64 or 58))
  list.Name = "WtParams"
  local ROW, COL1, COL2 = 16, 74, 178
  -- 行距、字号、两列的位置：飞机一套固定的；直升机按屏幕高度放大（米-24 截图：字大、行距约屏高 2.2%，参数表占屏高 46%～83%）
  -- x1 > 0（飞机，12-04 照官方截图——维基「Airborne radars」那篇 1920 × 1080 的图）：数右对齐到一条竖线（x1），单位 / 型号在线右边另起一列（xu）、
  --   单位颜色暗一档；行距屏高的 2.04%（1080 高 22 像素）、字高按大写字母 13 像素反推约屏高的 1.65%；标签那一列离屏幕左边屏高的 2.84%。
  --   官方图是英文（标签最长 5 个字母，线在屏高 13.8% 处）：列宽跟着字走——我们的标签长（「机　炮 自动」），线按字宽往右排
  local LAY = { rh = ROW, fs = 13, c1 = COL1, c2 = COL2, x1 = 0, xu = 0 }
  local rows = {}
  local function place(r, i)
    local y = (i - 1) * LAY.rh
    r.mk.Size, r.mk.Position, r.mk.TextSize = UDim2.fromOffset(10, LAY.rh), UD2(0, -2 - (LAY.fs - 13), 0, y), LAY.fs
    r.lab.Size, r.lab.Position, r.lab.TextSize = UDim2.fromOffset(LAY.c1 - 10, LAY.rh), UD2(0, 10, 0, y), LAY.fs
    if LAY.x1 > 0 then
      r.val.Size, r.val.Position, r.val.TextSize = UDim2.fromOffset(LAY.x1 - 10, LAY.rh), UD2(0, 10, 0, y), LAY.fs
      r.val.TextXAlignment = Enum.TextXAlignment.Right
      r.ext.Size, r.ext.Position, r.ext.TextSize = UDim2.fromOffset(220, LAY.rh), UD2(0, LAY.xu, 0, y), LAY.fs
    else
      r.val.Size, r.val.Position, r.val.TextSize = UDim2.fromOffset(LAY.c2 - LAY.c1, LAY.rh), UD2(0, LAY.c1 + 8, 0, y), LAY.fs
      r.val.TextXAlignment = Enum.TextXAlignment.Left
      r.ext.Size, r.ext.Position, r.ext.TextSize = UDim2.fromOffset(160, LAY.rh), UD2(0, LAY.c2 + 8, 0, y), LAY.fs
    end
  end
  local function row(i)
    local r = rows[i]
    if r then return r end
    r = {}
    r.mk = label(list, UDim2.fromOffset(10, ROW), UD2(), 13, TXT, MONO)
    r.lab = label(list, UDim2.fromOffset(COL1 - 10, ROW), UD2(), 13, LAB, SANS)
    r.val = label(list, UDim2.fromOffset(COL2 - COL1, ROW), UD2(), 13, TXT, MONO)
    r.ext = label(list, UDim2.fromOffset(160, ROW), UD2(), 13, TXT, MONO)
    r.lab.Name, r.val.Name, r.ext.Name = "Lab" .. i, "Val" .. i, "Ext" .. i
    place(r, i)
    rows[i] = r
    return r
  end
  local layKey = ""
  local function layoutRows(heli, vh)
    local key = (heli and "h" or "j") .. math.floor(vh / 8)
    if key == layKey then return end
    layKey = key
    if heli then
      -- 12-03 照战雷截图量：行距屏高的 3%（1080 高 32 像素）、字号按 Theme.S 的档（1080 高 21）；值那一列离标签 5.4 个字宽，型号那一列再往右 5.2 个字宽
      local rh = math.floor(clamp(vh * 0.0296, 18, 36) + 0.5)
      local fs = (vh >= 1000) and 21 or ((vh >= 780) and 17 or 15)
      LAY.rh, LAY.fs, LAY.c1 = rh, fs, math.floor(fs * 5.4)
      LAY.c2 = LAY.c1 + math.floor(fs * 5.2)
      LAY.x1, LAY.xu = 0, 0
    else
      -- 飞机：按屏高放大（手机屏矮：照旧 16 像素一行、13 号字）
      local rh = mobile and ROW or math.floor(clamp(vh * 0.02037, 15, 34) + 0.5)
      local fs = mobile and 13 or math.floor(clamp(vh * 0.0165, 12, 26) + 0.5)
      LAY.rh, LAY.fs = rh, fs
      LAY.c1 = 10 + math.floor(fs * 6.2)          -- 标签一列：最长「机　炮 自动」
      LAY.x1 = LAY.c1 + math.floor(fs * 4.1)      -- 数右对齐到这（最长「38[左]」「12:28」）
      LAY.xu = LAY.x1 + math.floor(fs * 0.45 + 0.5)
      LAY.c2 = LAY.xu
    end
    for i, r in pairs(rows) do place(r, i) end
  end
  local nRows = 0
  local heliMode = false   -- 直升机：参数表挪到画面中间偏左、一律绿色（用户 11-30 照战雷直升机的截图）
  -- 每帧都要填一遍参数表（十几行 × 4 格）：只在值变了时才写——原来每帧写两百多次 Text / TextColor3 / Visible（12-02 卡顿排查）
  local function setT(l, v) if l.Text ~= v then l.Text = v end end
  local function setC(l, v) if l.TextColor3 ~= v then l.TextColor3 = v end end
  local function setV(l, v) if l.Visible ~= v then l.Visible = v end end
  local function setC2(f, v) if f.BackgroundColor3 ~= v then f.BackgroundColor3 = v end end
  -- unit = true：ext 那一格是单位（%、km/h、米、°C）——飞机的表里暗一档（官方截图：数是亮的粗字，单位细、灰）；
  --   飞机的表 val 里带着单位的（「558 km/h」「375 米」「94 °C 熄火」）在这里从第一个空格拆开：数留在 val、右对齐，后面的进 ext
  local function put(mk, lab, val, ext, labCol, valCol, unit)
    nRows += 1
    local r = row(nRows)
    if heliMode and lab then lab = string.gsub(lab, "　", "") end   -- 直升机的表：标签不用全角空格撑齐（「转　速」→「转速」），一律左对齐
    if unit and not heliMode and val and not ext then
      local a, b = string.match(val, "^(%S+)%s+(.+)$")
      if a then val, ext = a, b end
    end
    setT(r.mk, mk or "") setT(r.lab, lab or "") setT(r.val, val or "") setT(r.ext, ext or "")
    local dl, dv = heliMode and HUD or LAB, heliMode and HUD or TXT
    if heliMode and valCol == TXT then valCol = nil end
    local uc = valCol or dv
    if unit and not heliMode and (valCol == nil or valCol == TXT) then uc = LAB end
    setC(r.lab, labCol or dl) setC(r.val, valCol or dv) setC(r.ext, uc)
    setV(r.mk, true) setV(r.lab, true) setV(r.val, true) setV(r.ext, true)
  end
  local function gap()
    nRows += 1
    local r = row(nRows)
    setT(r.mk, "") setT(r.lab, "") setT(r.val, "") setT(r.ext, "")
  end
  W.rows = rows

  -- 大气（国际标准大气，对流层）：表速 = 真速 × √(ρ / ρ0)，声速按温度
  local function atmo(hM)
    local h = clamp(hM, -500, 20000)
    local Tk = math.max(216.65, 288.15 - 0.0065 * h)
    local rho = (h < 11000) and (1 - 2.25577e-5 * h) ^ 4.25588 or 0.2971 * math.exp(-(h - 11000) / 6341.6)
    return rho, 20.05 * math.sqrt(Tk)
  end
  -- 发动机温度（只是看的：油门越大越热，开加力油温慢慢往上走、过了 105 °C 变橙色，写还能撑多久——战雷那样；不影响推演）
  local eng = { oil = 88, egt = 520, abT = 0 }
  local KIND_LAB = { aam = "wt.aam", agm = "wt.agm", bomb = "wt.bomb", rkt = "wt.rkt" }

  ---------------------------------------------------------------- 机头 ⊕、导弹的大圈小圈
  -- 12-05（用户「所有准心」）：照战雷官方维基《Ballistic Computer》那几张 1920×1080 截图量了重画——
  --   战雷的机炮准星是中心一个点 + 上下左右四道短杠（离中心 7～13 像素、粗 2.5，白芯黑边），不是圈；开着弹道计算机、机头对着 2.6 公里内的
  --   地面时挪到炮弹的落点上、多出四道斜杠（八芒星）。原来画的是一个 16 像素的绿圈 + 四道刻度。
  --   一小段短杠：ang 朝哪（弧度，0 朝右、顺时针）、r0～r1 离中心多远、th 粗细
  local function dashOf(parent, ang, r0, r1, th, col, name, strokeCol, strokeTr)
    local f = frame(parent, UDim2.fromOffset(r1 - r0, th), UD2(0.5, math.cos(ang) * (r0 + r1) / 2, 0.5, math.sin(ang) * (r0 + r1) / 2), col, 0, V2(0.5, 0.5))
    f.Rotation = math.deg(ang)
    f.Name = name
    local c = Instance.new("UICorner")
    c.CornerRadius = UDim.new(0.5, 0)
    c.Parent = f
    local sk = Instance.new("UIStroke")
    sk.Color, sk.Thickness, sk.Transparency = strokeCol or INK, 1, strokeTr or 0.25
    sk.Parent = f
    return f
  end
  local bore = frame(gui, UDim2.fromOffset(30, 30), UD2(0.5, 0, 0.5, 0), INK, 1, V2(0.5, 0.5))
  bore.Name = "WtBore"
  local boreScale = Instance.new("UIScale")
  boreScale.Parent = bore
  -- 12-06（用户「不够还原」）：把官方截图放大到逐个像素看了重画——每道杠分两截：靠中心的半截是一根 1 像素的黑线（离中心 5.5～9.5），
  --   外半截才是白芯（1 像素宽、离中心 9.5～13）外面包 1 像素黑边；斜杠（弹道计算机）是白芯黑边、离中心 7.5～13.5；中心点 3 像素。
  --   上一版是 2.5 像素粗的白胶囊（比战雷粗一倍，显得卡通）
  local boreDiag = {}
  for i = 0, 3 do
    dashOf(bore, i * math.pi / 2, 5.5, 9.5, 1.2, INK, "Stem", INK, 1)
    dashOf(bore, i * math.pi / 2, 9.5, 13, 1.2, WHITE, "Dash", INK, 0.05)
  end
  for i = 0, 3 do
    boreDiag[i + 1] = dashOf(bore, math.pi / 4 + i * math.pi / 2, 7.5, 13.5, 1.2, WHITE, "Diag", INK, 0.05)
    boreDiag[i + 1].Visible = false
  end
  dashOf(bore, 0, -1.5, 1.5, 3, WHITE, "Dot", INK, 0.35)
  bore.Visible = false
  local bigC, bigS = ringOf(gui, 200, WHITE, 1.5)
  bigC.Name = "SeekerCone"
  bigC.Visible = false
  local smallC, smallS = ringOf(gui, 26, WHITE, 1.6)
  smallC.Name = "SeekerHead"
  smallC.Visible = false
  -- 电视 / 红外成像导引头的对地弹、制导炸弹（AGM-65、KD-88……）：战雷平显上是个方框（官方 2021「平显」开发日志：方框 + 点 = 导引头在找，
  --   方框 + 十字 = 截获了目标；2.47 更新：只有方框 = 截获的是地面上的一点）
  local tvSq = frame(gui, UDim2.fromOffset(26, 26), UD2(), INK, 1, V2(0.5, 0.5))
  tvSq.Name = "SeekerTvBox"
  tvSq.Visible = false
  local tvSqS = Instance.new("UIStroke")
  tvSqS.Color, tvSqS.Thickness = WHITE, 1.6
  tvSqS.Parent = tvSq
  local tvDot = frame(tvSq, UDim2.fromOffset(3, 3), UDim2.fromScale(0.5, 0.5), WHITE, 0, V2(0.5, 0.5))
  tvDot.Name = "Dot"
  local tvH = frame(tvSq, UDim2.new(1, 0, 0, 2), UDim2.fromScale(0.5, 0.5), WHITE, 0, V2(0.5, 0.5))
  local tvV = frame(tvSq, UDim2.new(0, 2, 1, 0), UDim2.fromScale(0.5, 0.5), WHITE, 0, V2(0.5, 0.5))
  tvH.Name, tvV.Name = "Cross", "Cross"
  -- 雷达近战模式的扫描区（Radar.lua 的 G.radarAcmZone，机体坐标）：竖扫两条竖线、平显视场 / 可挪一个框、瞄准线 / 头盔一个小圈
  local acmZ = frame(gui, UDim2.fromScale(1, 1), UD2(), INK, 1)
  acmZ.Name = "WtAcmZone"
  acmZ.Visible = false
  local acmSeg = {}
  for i = 1, 4 do
    acmSeg[i] = seg(acmZ, HUD, 1.4)
    acmSeg[i].Name = "AcmEdge"
  end
  local acmRing = ringOf(acmZ, 20, HUD, 1.4)
  acmRing.Name = "AcmRing"

  ---------------------------------------------------------------- 锁定框（雷达 / 导引头跟踪着的目标）
  local box = frame(gui, UDim2.fromOffset(30, 30), UD2(), INK, 1, V2(0.5, 0.5))
  box.Name = "WtLockBox"
  local boxS = Instance.new("UIStroke")
  boxS.Color, boxS.Thickness = HUD, 1.6
  boxS.Parent = box
  box.Visible = false
  local bDist = label(box, UDim2.fromOffset(90, 15), UD2(1, 4, 0, -2), 13, HUD, MONO)
  local bVc = label(box, UDim2.fromOffset(90, 15), UD2(1, 4, 0, 14), 13, HUD, MONO)
  local bAlt = label(box, UDim2.fromOffset(70, 15), UD2(0, 0, 1, 3), 13, HUD, MONO, V2(1, 0), Enum.TextXAlignment.Right)
  bDist.Name, bVc.Name, bAlt.Name = "Range", "Closure", "AltDiff"
  for _, l in ipairs({ bDist, bVc, bAlt }) do l.TextStrokeTransparency = 0.3 end
  -- 目标往哪飞：一个小圈、从圈心伸出一根线（线朝下迎头、朝上背对着跑；左右按它横着飞的方向）
  local asp = frame(box, UDim2.fromOffset(24, 24), UD2(0.5, 0, 1, 18), INK, 1, V2(0.5, 0.5))
  asp.Name = "Aspect"
  ringOf(asp, 10, HUD, 1.4)
  local aspLine = frame(asp, UDim2.fromOffset(1.6, 11), UD2(0.5, 0, 0.5, 0), HUD, 0, V2(0.5, 0))
  aspLine.Name = "AspectLine"
  local tracks = setmetatable({}, { __mode = "k" })
  local function velOf(em, p, t)   -- 目标的速度（服务器不发速度）：只在服务器真挪了它时按两次挪之间的时间算、按时间平滑（View.lua G.velTrack）
    local r = tracks[em]
    if not r then
      r = {}
      tracks[em] = r
    end
    if G.velTrack then return G.velTrack(r, p, t, 3000) end
    r.p, r.t, r.v = p, t, r.v or V()
    return r.v
  end

  -- 边扫边跟的航迹（12-02 用户「这个目标跟踪和锁定框我没有在游戏里看到」，战雷 F/A-18 的截图）：指定的那条用上面的锁定框（距离、接近速度），
  --   别的航迹各一个小方框
  local twsBoxes = {}
  local function twsBox(i)
    local b = twsBoxes[i]
    if b then return b end
    b = frame(gui, UDim2.fromOffset(16, 16), UD2(), INK, 1, V2(0.5, 0.5))
    b.Name = "WtTwsBox"
    local sk = Instance.new("UIStroke")
    sk.Color, sk.Thickness, sk.Transparency = HUD, 1.2, 0.15
    sk.Parent = b
    twsBoxes[i] = b
    return b
  end
  -- 来袭的敌方导弹（12-02 用户「包括敌导弹要有标识」，战雷截图：红菱形、下面「导弹」、再下面距离）：冲我来的（服务器的 rwr）一直标，
  --   附近（MSL_NEAR 格以内）别的敌方导弹也标；有冲我来的、还在靠近：顶上闪「规避导弹」
  local MSL_NEAR = 7000
  local mslMarks = {}
  local function mslMark(i)
    local m = mslMarks[i]
    if m then return m end
    local f = frame(gui, UDim2.fromOffset(12, 12), UD2(), RED, 0, V2(0.5, 0.5))
    f.Name = "WtMslMark"
    f.Rotation = 45
    local sk = Instance.new("UIStroke")
    sk.Color, sk.Thickness = INK, 1
    sk.Parent = f
    local nm = label(gui, UDim2.fromOffset(80, 15), UD2(), 13, RED, SANS, V2(0.5, 1), Enum.TextXAlignment.Center)
    local dist = label(gui, UDim2.fromOffset(80, 15), UD2(), 13, RED, MONO, V2(0.5, 0), Enum.TextXAlignment.Center)
    nm.Name, dist.Name = "WtMslName", "WtMslDist"
    m = { f = f, nm = nm, dist = dist }
    mslMarks[i] = m
    return m
  end
  local evade = label(gui, UDim2.fromOffset(240, 26), UD2(0.5, 0, 0, 96), 22, RED, SANS, V2(0.5, 0), Enum.TextXAlignment.Center)
  evade.Name = "WtEvade"
  evade.TextStrokeTransparency = 0.2
  evade.Visible = false

  -- 直升机的锁定框（用户 11-30「直升机锁定改成这样」，战雷卡-50 的截图）：长方形框、四边中间各伸出一根短刻度、正中一个小圈；
  --   锁上了红色，导引头 / 雷达还在跟踪时白色一闪一闪；右边写距离
  local hbox = frame(gui, UDim2.fromOffset(104, 64), UD2(), INK, 1, V2(0.5, 0.5))
  hbox.Name = "WtHeliLock"
  local hboxS = Instance.new("UIStroke")
  hboxS.Color, hboxS.Thickness = RED, 1.8
  hboxS.Parent = hbox
  local hparts = { hboxS }
  for _, t0 in ipairs({ { 0.5, 0, 1.8, 10, V2(0.5, 1) }, { 0.5, 1, 1.8, 10, V2(0.5, 0) }, { 0, 0.5, 10, 1.8, V2(1, 0.5) }, { 1, 0.5, 10, 1.8, V2(0, 0.5) } }) do
    local tk = frame(hbox, UDim2.fromOffset(t0[3], t0[4]), UD2(t0[1], 0, t0[2], 0), RED, 0, t0[5])
    tk.Name = "Tick"
    table.insert(hparts, tk)
  end
  local hcirc, hcircS = ringOf(hbox, 16, RED, 1.6)
  hcirc.Name = "Center"
  table.insert(hparts, hcircS)
  local hDist = label(hbox, UDim2.fromOffset(90, 15), UD2(1, 8, 0, 0), 13, RED, MONO)
  hDist.Name = "Range"
  hDist.TextStrokeTransparency = 0.3
  hDist.Visible = false   -- 12-02 晚：目标下面 AirMarks 已经写着距离，框右边这一行跟它重复、又贴着 W 符号（「准星一带东西太挤」）
  table.insert(hparts, hDist)
  hbox.Visible = false
  W.heliLock = hbox   -- 测试用

  -- 吊舱瞄准点（用户 12-01「把吊舱瞄准给做了」；Fly.lua 的 st.tgp）：出了吊舱画面也在平显上标着——小菱形、下面写多远；
  --   激光在照时右边一个「L」闪；吊舱看不到它（转角 / 被挡住 / 太远）变橙色
  local tgpMk = frame(gui, UDim2.fromOffset(14, 14), UD2(), INK, 1, V2(0.5, 0.5))
  tgpMk.Name = "WtTgpMark"
  tgpMk.Rotation = 45
  local tgpS = Instance.new("UIStroke")
  tgpS.Color, tgpS.Thickness = HUD, 1.6
  tgpS.Parent = tgpMk
  local tgpTxt = label(gui, UDim2.fromOffset(90, 15), UD2(), 13, HUD, MONO, V2(0.5, 0), Enum.TextXAlignment.Center)
  tgpTxt.Name = "WtTgpRange"
  tgpTxt.TextStrokeTransparency = 0.35
  local tgpL = label(gui, UDim2.fromOffset(16, 15), UD2(), 14, RED, MONO, V2(0, 0.5))
  tgpL.Name = "WtTgpLase"
  tgpL.Text = "L"
  tgpMk.Visible, tgpTxt.Visible, tgpL.Visible = false, false, false
  W.tgpMark = tgpMk   -- 测试用
  -- 激光照射器、自己那枚激光弹的状态（12-04 照战雷，Fly.lua G.flyLaserInfo）：
  --   屏幕下方中间一行：「激光 开 / 关」，有激光弹在飞接着写它的状态——惯性 IOG / 跟踪 TRK / 丢失，后面是还有几秒到；
  --   惯性飞着的那枚 5 秒以内就到、激光还没照上：顶上闪「开启激光照射」（战雷：约五秒前提醒）
  local lsrTxt = label(gui, UDim2.fromOffset(320, 18), UD2(0.5, 0, 1, -126), 15, HUD, MONO, V2(0.5, 0), Enum.TextXAlignment.Center)
  lsrTxt.Name = "WtLaserState"
  lsrTxt.TextStrokeTransparency = 0.3
  lsrTxt.Visible = false
  local lsrAlert = label(gui, UDim2.fromOffset(360, 26), UD2(0.5, 0, 0, 126), 22, ORG, SANS, V2(0.5, 0), Enum.TextXAlignment.Center)
  lsrAlert.Name = "WtLaserAlert"
  lsrAlert.TextStrokeTransparency = 0.2
  lsrAlert.Visible = false
  W.laserTxt, W.laserAlert = lsrTxt, lsrAlert   -- 测试用

  ---------------------------------------------------------------- 顶上：航向罗盘
  -- 12-04 对官方截图（维基「Airborne radars」那篇，1920 × 1080）：带子按视场画——画面上一度多宽带子上就多宽（那张图每度 16 像素），
  --   两头各 0.23 屏高（±250 像素）；每 5° 写一个数、每 2.5° 一根小刻度，正北 / 东 / 南 / 西写字母；整条是平显的绿色。
  --   原来是固定的 ±30° 挤在 380 像素里、只有写数的刻度、白字
  local TAPE_W, TAPE_DEG = 380, 30   -- 宽多少像素、两头各多少度（每帧按屏高、视场重算）
  -- 12-03：电脑上从屏幕顶（y = 6）挪到比分条下面（y = 112）——原来压在比分条的数字上；直升机不画（战雷的直升机平显没有航向带，方位看右上小地图）
  local TAPE_Y = mobile and 40 or 112
  local tape = frame(gui, UDim2.fromOffset(TAPE_W, 34), UD2(0.5, 0, 0, TAPE_Y), INK, 1, V2(0.5, 0))
  tape.Name = "WtHeading"
  tape.ClipsDescendants = true
  local tapeMarks = {}
  for i = 1, 26 do   -- 一格 2.5°：整 5° 的写数、刻度长一点
    local l = label(tape, UDim2.fromOffset(40, 14), UD2(), 12, HUD, MONO, V2(0.5, 0), Enum.TextXAlignment.Center)
    local tk = frame(tape, UDim2.fromOffset(1.4, 5), UD2(), HUD, 0.1, V2(0.5, 0))
    tapeMarks[i] = { l = l, tk = tk }
  end
  local caret = label(gui, UDim2.fromOffset(20, 12), UD2(0.5, 0, 0, TAPE_Y + 30), 11, HUD, MONO, V2(0.5, 0), Enum.TextXAlignment.Center)
  caret.Text = "^"
  caret.Name = "WtHeadingCaret"
  local tapeTri = {}   -- 雷达看到的敌机：罗盘上一个小菱形（锁着的换成方框）
  for i = 1, 10 do
    local tr = frame(tape, UDim2.fromOffset(7, 7), UD2(), RED, 0, V2(0.5, 0.5))
    tr.Name = "Contact"
    local s = Instance.new("UIStroke")
    s.Color, s.Thickness, s.Transparency = HUD, 1.4, 1
    s.Parent = tr
    tr.Visible = false
    tapeTri[i] = { f = tr, s = s }
  end

  ---------------------------------------------------------------- 左边：雷达告警圆盘（RWR）
  local RW = 150
  local rwr = frame(gui, UDim2.fromOffset(RW, RW), UD2(0, mobile and 18 or 46, 0.5, 70), INK, 1, V2(0, 0.5))
  rwr.Name = "WtRwr"
  do
    local o = ringOf(rwr, RW, HUD, 1.4)
    o.Name = "Outer"
    local i2 = ringOf(rwr, RW * 0.62, HUD, 1)
    i2.Name = "Inner"
    local plus = label(rwr, UDim2.fromOffset(20, 20), UD2(0.5, 0, 0.5, 0), 16, HUD, MONO, V2(0.5, 0.5), Enum.TextXAlignment.Center)
    plus.Text = "+"
  end
  local rwrBg = Instance.new("UICorner")
  rwrBg.CornerRadius = UDim.new(0.5, 0)
  rwrBg.Parent = rwr
  rwr.BackgroundColor3, rwr.BackgroundTransparency = RGB(0, 30, 10), 0.75
  local rwrTags, rwrLines = {}, {}
  for i = 1, 8 do
    local l = label(rwr, UDim2.fromOffset(40, 14), UD2(), 12, HUD, MONO, V2(0.5, 0.5), Enum.TextXAlignment.Center)
    l.Visible = false
    rwrTags[i] = l
    local dashes = {}
    for k = 1, 6 do
      dashes[k] = seg(rwr, HUD, 1.4)
      dashes[k].Name = "RwrDash"
    end
    rwrLines[i] = dashes
  end
  local threats = {}   -- [实体 id] = { t 最后一次, lock 锁着我到什么时候, msl 导弹打过来到什么时候 }
  -- 地面防空车的雷达（用户 11-28 夜「然后 部分地面载具开雷达要会暴露自身位置」）：开着雷达（RadarOn）、我在它的作用距离里、
  --   中间没有山挡着——告警器上画「▲代号」（敌机雷达不带 ▲）；它 Q 锁上我（服务器转告 rwrLock）变虚线、嘀嘀响
  local GR = require(game:GetService("ReplicatedStorage"):WaitForChild("GroundRadars"))
  local gLosP = RaycastParams.new()
  gLosP.FilterType = Enum.RaycastFilterType.Include
  gLosP.FilterDescendantsInstances = { workspace.Terrain }
  local gLosC = {}
  local function gLos(id, a, b)
    local c = gLosC[id]
    local tn = os.clock()
    if c and tn - c.t < 0.3 then return c.ok end
    local dv = b - a
    local hit = workspace:Raycast(a + Vector3.new(0, 4, 0), dv, gLosP)
    local ok = (hit == nil) or ((hit.Position - a).Magnitude > dv.Magnitude - 30)
    gLosC[id] = { t = tn, ok = ok }
    return ok
  end
  function G.wtRwrEvent(op, m)   -- Fly.lua 收到服务器的 rwr / rwrLock 时转过来
    if op == "rwrLock" and m.by then
      local r = threats[m.by] or {}
      r.lock = os.clock() + 1.1
      threats[m.by] = r
    elseif op == "rwr" then
      W.mslUntil = os.clock() + 4
      W.mslBy = W.lastLockBy
    end
    if op == "rwrLock" then W.lastLockBy = m.by end
  end

  ---------------------------------------------------------------- 底下中间：已选武器、导引头
  local selW = label(gui, UDim2.fromOffset(420, 16), UD2(0.5, -130, 1, mobile and -150 or -118), 14, TXT, SANS)
  local selS = label(gui, UDim2.fromOffset(420, 16), UD2(0.5, -130, 1, mobile and -132 or -100), 14, TXT, SANS)
  selW.Name, selS.Name = "WtSelWeapon", "WtSeeker"
  -- 12-06 用户「现在的文字和ui ai感强」：底下这两行字（「已选武器：…」「导引头：…」）战雷没有——选的是哪种看左边参数表的「>」和底下亮着的武器格，
  --   导引头开没开、咬没咬住看平显上的导引头圈（关：没圈；冷却 / 在找：白圈；咬住：红）。字照旧算（测试、调试看），不显示
  selW.Visible, selS.Visible = false, false

  ---------------------------------------------------------------- 直升机：姿态指示 W、武器瞄准圈、右边高度尺（用户 11-30「直升机操作 ui 改成这样」，给了战雷直升机平显的截图；
  --   又说「这个准心不是随着机头移动的，你要根据战雷去解读这个准心各个 icon 的意义」）——照战雷直升机平显各个图标的意思：
  --   · 「—\/\/—」：姿态指示（小飞机符号），钉在画面正中、不跟着机头跑——跟着机身滚转倾斜、按俯仰上下挪（机头往下压，它就往下沉）
  --   · 小圆圈（带三根短线）：武器瞄准点——机炮 / 炮塔现在指着哪（炮塔跟着准心转，还没转到位时落后；固定的武器就是机头指向）
  --   图都是线段、字拼的：
  --   画面中间偏右一根竖的高度尺（每 10 米一格、50 米一个数，跟着高度上下走；正中间一根横线、左边写现在的高度「117 米」），
  --   尺子顶上写升降速度「8.3 m/s」、尺子右边一个小块按升降速度上下挪（往上爬在中线上面）
  --   用户 11-30 又发了米-24 的截图「直升机 ui 没有按照游戏那样还原」——照那张摆：
  --   · 两边各一根横杠：固定的地平线基准，钉在画面正中不动；中间「—\/\—」W 形小飞机符号跟着机身滚转倾斜、机头抬起来往上走（1° 3 像素）
  --     （12-01 用户「直升机准心那俩横杠不应该动 而是那个w形动」；11-30 那版做反了：W 不动、横杠动）
  --   · 从中间伸出去一根带箭头的线：水平速度矢量（往前飞朝上、横着漂朝左右，240 公里 / 时约 85 像素长；悬停不动时缩没了）
  --   · 右边（画面横向 67%）一根竖的高度尺：刻度往左伸（每 10 米一格、50 米长一格），跟着雷达高度上下走，左边写现在的高度「31 米」；
  --     尺子右边一个往左指的三角按升降速度上下挪（往上爬在中线上面，1 m/s 7 像素），三角右边写「0.3 m/s」
  --   12-03 用户「目前直升机的ui丑死了 而且乱 而且有ai感 而且跟战雷不一样 而且操控机枪很鸡肋」「ui也要完美还原」——照战雷直升机第三人称平显的截图
  --   （战雷维基《Ballistic Computer》AH-64A 的四张 1920×1080）一样样量了重摆，符号自己画：
  --   · 鼠标环：绿色细圈（直径屏高的 4%：1080 高 44 像素），钉在画面正中——鼠标想让机头 / 炮口去的地方
  --   · 机炮准星：四个直角围成的小方框 + 中心点，画在炮弹真落下去的那一点上（Fly.lua 的火控：照真弹道解算，info.gun）；右下写多远（公里）；
  --     炮塔还没转到位时淡一半、转到头了（准心在它够不着的地方）变琥珀色写「转角」、超出有效射程写「超出射程」、卡壳变红
  --   · 火箭准星：工字（真机 AH-64 的火箭操纵光标也是工字），画在火箭弹的落点上（info.rkt），下面写多远
  --   · W 形小飞机符号只转不挪（滚转），两边短横杠钉着不动；速度箭头照旧
  --   · 高度尺挪到画面横向 72.4%（战雷的位置），高 200 像素；左边「58 米」、右边三角 + 升降速度
  --   所有线条带一圈很淡的黑边：沙地、雪地上也看得清（战雷的平显线条也有深色描边）
  local HG = { w = {}, hz = {}, arr = {}, tri = {}, tape = nil }
  local function ol(f)   -- 线条的黑边
    local sk = Instance.new("UIStroke")
    sk.Color, sk.Thickness, sk.Transparency = INK, 1, 0.62
    sk.Parent = f
    return f
  end
  for i = 1, 6 do HG.w[i] = ol(seg(gui, HUD, 1.8)) end
  for i = 1, 2 do HG.hz[i] = ol(seg(gui, HUD, 1.6)) end
  for i = 1, 3 do HG.arr[i] = ol(seg(gui, HUD, 1.6)) end
  for i = 1, 3 do HG.tri[i] = ol(seg(gui, HUD, 1.6)) end
  -- 鼠标环
  HG.aim = frame(gui, UDim2.fromOffset(38, 38), UD2(0.5, 0, 0.5, 0), INK, 1, V2(0.5, 0.5))   -- 12-05：官方截图上量是 37～38 像素（1080 高），原来 44
  HG.aim.Name = "HeliAim"
  do
    local c = Instance.new("UICorner")
    c.CornerRadius = UDim.new(0.5, 0)
    c.Parent = HG.aim
    local sk = Instance.new("UIStroke")
    sk.Color, sk.Thickness, sk.Transparency = HUD, 1.5, 0.05
    sk.Parent = HG.aim
  end
  -- 机炮准星
  -- 12-05（「所有准心」，官方截图放大了量）：战雷直升机的机炮准星是一个闭合的小方框（边长 18 像素），四条边的中点各一道小刻度；
  --   弹道计算机开着（我们一直开着）四个角再各往外伸一道斜线。原来画的是四个直角 + 中心点、24 像素
  HG.gun = frame(gui, UDim2.fromOffset(18, 18), UD2(), INK, 1, V2(0.5, 0.5))
  HG.gun.Name = "HeliGunRet"
  HG.gunParts = {}
  for _, q in ipairs({
    { 1, 0, 0, 1.8, 0.5, 0, 0.5, 0, "Side" }, { 1, 0, 0, 1.8, 0.5, 1, 0.5, 1, "Side" },     -- 上、下边
    { 0, 1.8, 1, 0, 0, 0.5, 0, 0.5, "Side" }, { 0, 1.8, 1, 0, 1, 0.5, 1, 0.5, "Side" },     -- 左、右边
    { 0, 1.8, 0, 4.4, 0.5, 0, 0.5, 0.5, "Mid" }, { 0, 1.8, 0, 4.4, 0.5, 1, 0.5, 0.5, "Mid" },   -- 上、下边中点的刻度（12-06 逐像素量：只比边线每侧多出 1 像素，原来画了 6 长）
    { 0, 4.4, 0, 1.8, 0, 0.5, 0.5, 0.5, "Mid" }, { 0, 4.4, 0, 1.8, 1, 0.5, 0.5, 0.5, "Mid" },   -- 左、右边中点的刻度
  }) do
    local f = ol(frame(HG.gun, UD2(q[1], q[2], q[3], q[4]), UD2(q[5], 0, q[6], 0), HUD, 0, V2(q[7], q[8])))
    f.Name = q[9]
    table.insert(HG.gunParts, f)
  end
  for _, c in ipairs({ { 0, 0, -135 }, { 1, 0, -45 }, { 1, 1, 45 }, { 0, 1, 135 } }) do   -- 四个角往外的斜线
    local a = math.rad(c[3])
    local f = ol(frame(HG.gun, UDim2.fromOffset(6, 1.8), UD2(c[1], math.cos(a) * 3.5, c[2], math.sin(a) * 3.5), HUD, 0, V2(0.5, 0.5)))
    f.Rotation = c[3]
    f.Name = "Whisker"
    table.insert(HG.gunParts, f)
  end
  HG.gunTxt = label(gui, UDim2.fromOffset(70, 15), UD2(), 13, HUD, MONO, V2(0, 0))
  HG.gunTxt.Name = "HeliGunRange"
  HG.gunTag = label(gui, UDim2.fromOffset(110, 15), UD2(), 12, ORG, SANS, V2(0, 0))
  HG.gunTag.Name = "HeliGunTag"
  -- 火箭准星（工字）
  -- 12-05：照用户 11-30 那张战雷截图量——工字又细又高（约 14 × 54 像素，1080p），原来 16 × 30 矮了一半
  -- 12-05 晚（「所有准心」，官方截图放大了量）：战雷直升机的火箭准星是双竖线的工字（上下两横宽 19、高 42，两道竖线隔 4 像素）；
  --   弹道计算机开着，上下四分之一处各往外伸一对斜线
  HG.rkt = frame(gui, UDim2.fromOffset(19, 42), UD2(), INK, 1, V2(0.5, 0.5))
  HG.rkt.Name = "HeliRktRet"
  do
    ol(frame(HG.rkt, UD2(1, 0, 0, 1.8), UD2(0.5, 0, 0, 0), HUD, 0, V2(0.5, 0))).Name = "Top"
    ol(frame(HG.rkt, UD2(1, 0, 0, 1.8), UD2(0.5, 0, 1, 0), HUD, 0, V2(0.5, 1))).Name = "Bottom"
    ol(frame(HG.rkt, UD2(0, 1.6, 1, 0), UD2(0.5, -2.4, 0.5, 0), HUD, 0, V2(0.5, 0.5))).Name = "StemL"
    ol(frame(HG.rkt, UD2(0, 1.6, 1, 0), UD2(0.5, 2.4, 0.5, 0), HUD, 0, V2(0.5, 0.5))).Name = "StemR"
    -- 12-06（用户「火箭弹ui太复杂」）：上下四道往外伸的小斜线去掉，只留工字本身
  end
  HG.rktTxt = label(gui, UDim2.fromOffset(70, 15), UD2(), 13, HUD, MONO, V2(0.5, 0), Enum.TextXAlignment.Center)
  HG.rktTxt.Name = "HeliRktRange"
  for _, l in ipairs({ HG.gunTxt, HG.gunTag, HG.rktTxt }) do l.TextStrokeTransparency = 0.4 end
  local TAPE_H, TAPE_PX = 200, 2.0   -- 尺子高 200 像素，1 米 2 像素（上下各看得到 50 米）
  local TAPE_X = 0.724               -- 竖线在画面横向哪里（战雷截图：1390 / 1920）
  HG.tape = frame(gui, UDim2.fromOffset(40, TAPE_H), UD2(TAPE_X, -40, 0.5, 0), INK, 1, V2(0, 0.5))
  HG.tape.Name = "HeliAlt"
  HG.tape.ClipsDescendants = true
  HG.ticks = {}
  for i = 1, 16 do
    local tk = ol(frame(HG.tape, UDim2.fromOffset(8, 1.6), UD2(), HUD, 0, V2(1, 0.5)))   -- 刻度右端对齐（战雷的尺子没有竖线，只有一排刻度）
    HG.ticks[i] = { tk = tk }
  end
  HG.altText = label(gui, UDim2.fromOffset(110, 22), UD2(), 17, HUD, MONO, V2(1, 0.5), Enum.TextXAlignment.Right)
  HG.altText.Name = "HeliAltText"
  HG.vsText = label(gui, UDim2.fromOffset(110, 20), UD2(), 17, HUD, MONO, V2(0, 0.5))
  HG.vsText.Name = "HeliVsText"
  for _, l in ipairs({ HG.altText, HG.vsText }) do l.TextStrokeTransparency = 0.4 end
  local heliShown = nil   -- 上一次是开着还是收着（12-02：开固定翼时每帧收一遍、十几次写的都是 false）
  local function heliShow(on)
    if not on and heliShown == false then return end
    heliShown = on
    if not on then
      for _, grp in ipairs({ HG.w, HG.hz, HG.arr, HG.tri }) do
        for _, f in ipairs(grp) do f.Visible = false end
      end
      HG.gun.Visible, HG.gunTxt.Visible, HG.gunTag.Visible, HG.rkt.Visible, HG.rktTxt.Visible = false, false, false, false, false
    end
    HG.aim.Visible, HG.tape.Visible, HG.altText.Visible, HG.vsText.Visible = on, on, on, on
  end
  heliShow(false)
  W.heli = HG   -- 测试用

  ---------------------------------------------------------------- 每帧
  local lastT = -9
  local function px(degs)   -- 离轴角 → 屏幕上离画面中心多少像素（按镜头视场）
    local vh = math.max(cam.ViewportSize.Y, 1)
    return (vh / 2) / math.tan(rad(cam.FieldOfView / 2)) * math.tan(rad(clamp(degs, 0, 85)))
  end
  local function proj(p)
    local sp, on = cam:WorldToViewportPoint(p)
    return UDim2.fromOffset(sp.X, sp.Y), on and sp.Z > 0, sp
  end

  function G.wtFlightStep(st, info)
    if not G.wtFlightOn or not info.pilot or st.uav then
      gui.Enabled = false
      return
    end
    gui.Enabled = true
    local t = os.clock()
    local dt = math.min(0.1, t - lastT)
    lastT = t
    local d = info.d
    local cf = st.cf
    local pos = cf.Position
    local jet = d.kind == "jet"

    -- ① 左上参数表（直升机：画面中间偏左、全绿，转速 / 总距 / 速度，用户 11-30 的截图）
    nRows = 0
    heliMode = not jet
    local vhL = cam.ViewportSize.Y
    local listY = mobile and 64 or 58
    if heliMode then
      list.Position = UD2(0.156, 0, mobile and 0.3 or 0.405, 0)   -- 战雷截图：画面横向 15.6%、第一行在屏高 41.5%
    elseif mobile then
      list.Position = UD2(0, LIST_X, 0, listY)
    else
      -- 官方截图：标签离左边屏高的 2.84%、第一行顶在屏高 4.56%（Roblox 自己的顶栏占 58 像素：矮屏上让到它下面）
      listY = math.max(58, math.floor(vhL * 0.0456 + 0.5))
      list.Position = UD2(0, math.max(10, math.floor(vhL * 0.0284 + 0.5) - 10), 0, listY)
    end
    layoutRows(heliMode, vhL)
    -- 雷达告警圆盘：直升机挪到右下（截图），左边让给参数表；手机上右下是开火键，照旧在左边（飞机的在下面填完表以后摆：别压着表）
    if heliMode and not mobile then rwr.Position = UD2(0.802, -RW / 2, 0.8, 0)   -- 战雷截图：圆心在横向 80.2%、屏高 80%
    elseif mobile then rwr.Position = UD2(0, 18, 0.5, 70) end
    local thr = st.thr or 0
    local hM = pos.Y / AD.M
    local rho, a = atmo(hM)
    local tas = st.vel.Magnitude / AD.M
    if jet then
      if thr > 100.5 then put(nil, T("wt.thr"), string.format("%d %% %s", math.floor(thr + 0.5), T("wt.ab")), nil, nil, RED, true)
      else put(nil, T("wt.thr"), string.format("%d %%", math.floor(thr + 0.5)), nil, nil, nil, true) end
      put(nil, T("wt.ias"), string.format("%d km/h", math.floor(tas * math.sqrt(rho) * 3.6 + 0.5)), nil, nil, nil, true)
      put(nil, T("wt.tas"), string.format("%d km/h", math.floor(tas * 3.6 + 0.5)), nil, nil, nil, true)
      put(nil, T("wt.mach"), string.format("%.2f", tas / a))
      put(nil, T("wt.alt"), T("wt.m", math.floor(hM + 0.5)), nil, nil, nil, true)
      put(nil, T("wt.ralt"), T("wt.m", math.max(0, info.agl or 0)), nil, nil, nil, true)
    else
      -- 第七十三包（HeliPhys 刚体）：转速、总距、扭矩都是物理算出来的——转速掉到 95% 以下变橙、90% 以下红（拉力跟着转速平方掉）；
      --   总距 0～100%（原来 −1～1 映射到 0～100）；扭矩 = 需用功率 ÷ 可用功率（按住 W 就是用到 100%，超了转速往下掉）
      local rpm = st.rpm or 0
      put(nil, T("wt.hRotor"), string.format("%d %%", math.floor(rpm + 0.5)), nil, nil, (rpm < 90) and RED or ((rpm < 95) and ORG or nil))
      put(nil, T("wt.coll"), string.format("%d %%", math.floor(100 * clamp((st.c and st.c.col) or st.col or 0, 0, 1) + 0.5)))
      put(nil, T("wt.tas"), string.format("%d km/h", math.floor(tas * 3.6 + 0.5)))
      local tq = st.tq or 0   -- 扭矩接在速度后面（头三行照旧是战雷截图的转速 / 总距 / 速度）
      put(nil, T("wt.torque"), string.format("%d %%", math.floor(100 * tq + 0.5)), nil, nil, (tq > 1.02) and RED or ((tq > 0.95) and ORG or nil))
      if st.hover then put(nil, T("wt.hover"), T("wt.hoverOn")) end   -- 悬停开着（H）：定高
    end
    if jet then gap() end   -- 直升机的表一行接一行（截图里速度下面直接是挂的弹）
    -- 挂的弹：一种一行（机炮放最后），选中的前面「›」
    local items = info.wl or {}
    local gunIt, flareIt = nil, nil
    local lk = info.lock
    for _, it in ipairs(items) do
      if it.flare then flareIt = it
      elseif it.w and it.w.kind == "gun" then gunIt = gunIt or it
      elseif it.w then
        local labK = KIND_LAB[it.w.kind] or "wt.agm"
        local labCol = nil
        if it.sel and lk and lk.on and lk.seeker == "ir" and not lk.locked then labK, labCol = "wt.track", RED end   -- 红外导引头在追踪
        local n = it.n or 0
        local side = (n % 2 == 0) and T("wt.left") or T("wt.right")   -- 左右挂架轮着打
        local val = (n > 0) and string.format("%d[%s]", n, side) or "0"
        if heliMode then val = tostring(n) end   -- 直升机：只写还剩几枚（火箭弹的命中计算看准星：工字落在弹着点上）
        put(it.sel and ">" or "", T(labK), val, T("aw." .. it.wid), labCol, (n > 0) and TXT or RED)
      end
    end
    local nf = flareIt and flareIt.n or st.flares or 0
    put("", T("wt.flare"), tostring(nf), nil, nil, (nf > 0) and TXT or RED)
    if not heliMode then   -- 直升机不带干扰箔：不占一行（12-03 清理；原来照米-24 的截图写一行红的「干扰弹 0」）
      put("", T("wt.chaff"), tostring(nf), nil, nil, (nf > 0) and TXT or RED)
    end
    if gunIt then
      local gn = gunIt.n or 0
      if heliMode then   -- 「机炮  1200  M230」；过热（琥珀）/ 卡壳 N 秒（红）写在型号那一列
        local pm = st.em or (st.e and st.e.model)
        local jam, hot = pm and pm:GetAttribute("GunJam"), pm and pm:GetAttribute("GunHot")
        local ext, col = T("aw." .. gunIt.wid), (gn > 0) and TXT or RED
        if jam then ext, col = T("air.gunJamT", jam), RED
        elseif hot and hot >= 1 then ext, col = T("air.gunHot"), ORG end
        put(gunIt.sel and ">" or "", T("wt.gunH"), tostring(gn), ext, nil, col)
      else
        -- 机炮过热、卡壳（服务器 Air.lua：连着打太久卡壳几秒）：后面写「过热」（橙）/「卡壳 N 秒」（红）
        local pm = st.em or (st.e and st.e.model)
        local jam, hot = pm and pm:GetAttribute("GunJam"), pm and pm:GetAttribute("GunHot")
        local ext = T("aw." .. gunIt.wid)
        local col = (gn > 0) and TXT or RED
        if jam then ext, col = T("air.gunJamT", jam), RED
        elseif hot and hot >= 1 then ext, col = T("air.gunHot"), ORG end
        put(gunIt.sel and ">" or "", T("wt.gun"), tostring(gn), ext, nil, col)
      end
    end
    if heliMode and d.ircm then put("", T("wt.ircm"), T("wt.on")) end   -- 红外干扰机（米-24 的「利帕」、AH-64 的 ALQ-144）：挂着就开着（只是显示）
    if jet then
      put("", T("wt.fuel"), info.fuelT or "--:--", nil, nil, info.fuelCol or TXT)
      gap()
    end
    -- 发动机：每台一组油温、引擎温度——跟着发动机真实的状态走（用户 11-26「飞机发动机有 bug」）：
    --   原来开加力一分钟油温过 105 °C 就挂一个橙色的「还能撑多久」倒计时，可油温最高只到 116 °C，倒计时永远停在 0:33 走不完
    --   （喷气机在这里不会过热坏掉，战雷的喷气机也不过热）——倒计时去掉；
    --   发动机受伤：排气温度高、发涩（橙）；打坏 / 没油熄火：两个温度一路往下掉（红，写「熄火」）
    local k = clamp(thr / 100, 0, 1.3)
    local wae = G.wtaFlight and G.wtaFlight(st.em)
    local engK = wae and wae.eng or 1
    local dead = st.out == true or engK <= 0
    if jet then
      local ab = thr > 100.5 and not dead
      eng.abT = ab and math.min(eng.abT + dt, 120) or math.max(0, eng.abT - dt * 0.5)
      local oilT = dead and 45 or (84 + 14 * math.min(k, 1) + eng.abT / 120 * 6)
      local egtT = dead and 160 or (520 + 330 * math.min(k, 1) + (ab and 100 or 0) + (1 - engK) * 160)
      eng.oil += (oilT - eng.oil) * math.min(1, dt * (dead and 0.08 or 0.4))
      eng.egt += (egtT - eng.egt) * math.min(1, dt * (dead and 0.35 or 1.5))
    else
      local r = clamp((st.rpm or 0) / 100, 0, 1)
      eng.oil += (((dead and 45) or (80 + 20 * r)) - eng.oil) * math.min(1, dt * (dead and 0.08 or 0.4))
      eng.egt += (((dead and 160) or (480 + 260 * r + (1 - engK) * 140)) - eng.egt) * math.min(1, dt * (dead and 0.35 or 1.5))
    end
    local nEng = (d.eng and #d.eng > 0) and #d.eng or 1
    local hurt = not dead and engK < 1
    local col = (dead and RED) or (hurt and ORG) or TXT
    -- 直升机都是双发（截图：油温 1、引擎 1、油温 2、引擎 2），燃油量放最后
    local nShow = jet and math.min(nEng, 3) or (d.engines or 2)   -- 直升机：几台发动机照型号（AH-1S、OH-58D 单发；AirDefs 的 engines，不写是双发）
    for ei = 1, nShow do
      local sfx = jet and "" or (" " .. ei)
      local dg = jet and "%d °C" or "%d°C"   -- 飞机：数和单位分两列（「76 °C」，官方截图）；直升机照原来连着写
      put("", T("wt.oil") .. sfx, string.format(dg, math.floor(eng.oil + 0.5)), nil, (dead or hurt) and col or nil, col, true)
      put("", T("wt.eng") .. sfx, dead and string.format(dg .. " %s", math.floor(eng.egt + 0.5), T("wt.engOff")) or string.format(dg, math.floor(eng.egt + 0.5)),
        nil, (dead or hurt) and col or nil, col, true)
    end
    if not jet then put("", T("wt.fuel"), info.fuelT or "--:--", nil, nil, info.fuelCol or TXT) end
    for i = nRows + 1, #rows do
      local r = rows[i]
      setV(r.mk, false) setV(r.lab, false) setV(r.val, false) setV(r.ext, false)
    end
    -- 飞机：左边的告警圆盘别压着参数表——表长的（双发、挂的弹种多）圆盘跟着往下让
    --   （原来固定在屏高一半往下 70 像素：A-10 那样 18 行的表最后两行被圈压着）
    if jet and not mobile then
      local cy = math.max(vhL * 0.5 + 70, listY + nRows * LAY.rh + 12 + RW / 2)
      rwr.Position = UD2(0, 46, 0, math.floor(cy + 0.5))
    end

    -- ② 机头 ⊕、导弹的大圈小圈
    local bp, bon = proj(pos + cf.LookVector * 600)
    -- 机炮的落点（Fly.lua 的 info.gunCc：机头对着 2.6 公里内的地面）：准星挪过去、斜杠亮起来
    local gcc = jet and info.gunCc or nil
    bore.Position, bore.Visible = gcc or bp, (gcc ~= nil or bon) and not st.eo and not st.bsight and jet
    boreScale.Scale = clamp((cam.ViewportSize.Y) / 1080, 0.75, 1.5)
    for _, f in ipairs(boreDiag) do f.Visible = gcc ~= nil end
    -- 直升机：机头 W 标记（跟着机身滚转转）、速度矢量、右边高度尺
    local heliOn = not jet and not st.eo and not st.bsight
    heliShow(heliOn)
    if heliOn then
      local rv, uv = cf.RightVector, cf.UpVector
      local roll = math.atan2(-rv.Y, uv.Y)   -- 往右滚为正
      local vw, vh = cam.ViewportSize.X, cam.ViewportSize.Y
      local cx, cy = vw * 0.5, vh * 0.5
      local ks = clamp(vh / 1080, 0.75, 1.5)   -- 符号大小跟着屏幕高度（1080 高是 1）
      -- 用户 12-01（发了截图）「直升机准心那俩横杠不应该动 而是那个w形动」：两边那两根横杠是固定的基准——钉在画面正中、永远是平的；
      --   动的是中间的 W 形小飞机符号。紧接着又说「w我记得只能转不能位移 用来知道直升机倾斜角度的 飞机飞的方向我记得是那个小箭头指引 越快越长」：
      --   W 只在原地转（跟着机身滚转倾斜：往右滚，右边往下沉），不上下挪——不表示俯仰；往哪飞、飞多快看下面那根速度箭头（越快越长）。
      --   （最早是反过来的：W 钉着不动、两根横杠跟着滚转反着歪；中间一版 W 还跟着俯仰上下走，也不对）
      --   12-03 照战雷截图量：横杠离中心 56～82 像素（1080 高），W 宽 ±48、中间的折线 ±16、往下 14
      --   姿态符号这一组（横杠、W、速度箭头）画在鼠标环下面屏高 6.5% 处：战雷的镜头把准心放在画面偏上、姿态符号在画面正中，两样隔着一段；
      --   我们的镜头准心就在画面正中，原来 W 和鼠标环、机炮准星叠在一起（12-03「乱」）
      local dy0 = vh * 0.065
      local R0, R1 = 56 * ks, 82 * ks
      setSeg(HG.hz[1], cx - R1, cy + dy0, cx - R0, cy + dy0)
      setSeg(HG.hz[2], cx + R0, cy + dy0, cx + R1, cy + dy0)
      local cr, sr = math.cos(roll), math.sin(roll)
      local wx, wy = cx, cy + dy0
      local PTS = { { -48, 0 }, { -24, 0 }, { -12, 14 }, { 0, 0 }, { 12, 14 }, { 24, 0 }, { 48, 0 } }
      for i = 1, 6 do
        local a0, b0 = PTS[i], PTS[i + 1]
        local ax, ay, bx, by = a0[1] * ks, a0[2] * ks, b0[1] * ks, b0[2] * ks
        -- 屏幕坐标 y 朝下：正的滚转角顺时针转（右边往下）
        setSeg(HG.w[i], wx + ax * cr - ay * sr, wy + ax * sr + ay * cr, wx + bx * cr - by * sr, wy + bx * sr + by * cr)
      end
      local v = st.vel
      -- 水平速度矢量：从 W 的中心伸出去——机身前后、左右的分量（米 / 秒），往前朝上，1 m/s 0.75 像素（240 公里 / 时 50 像素），最长 52（不戳进上面的鼠标环）
      local lv = cf.LookVector
      local fh = Vector3.new(lv.X, 0, lv.Z)
      if fh.Magnitude > 1e-3 then
        fh = fh.Unit
        local rh = Vector3.new(-fh.Z, 0, fh.X)
        local vf, vr = v:Dot(fh) / AD.M, v:Dot(rh) / AD.M
        local sp = math.sqrt(vf * vf + vr * vr)
        if sp > 0.6 then
          local L = math.min(sp * 0.75, 52) * ks
          local dx, dy = vr / sp, -vf / sp
          local ex, ey = wx + dx * L, wy + dy * L
          setSeg(HG.arr[1], wx + dx * 4, wy + dy * 4, ex, ey)
          local ca, sa = math.cos(rad(150)), math.sin(rad(150))
          for k, sg in ipairs({ 1, -1 }) do   -- 箭头两边各一根（往回折 150°、8 像素）
            local ax, ay = dx * ca - dy * sa * sg, dx * sa * sg + dy * ca
            setSeg(HG.arr[k + 1], ex, ey, ex + ax * 9, ey + ay * 9)
          end
        else
          for _, f in ipairs(HG.arr) do f.Visible = false end
        end
      else
        for _, f in ipairs(HG.arr) do f.Visible = false end
      end
      -- 鼠标环（钉在画面正中；手机上没有鼠标：不画）。12-06：按住右键 / C 自由看时画在停住的准心方向上（Fly.lua info.maim）
      local aimD = math.floor(38 * ks + 0.5)
      HG.aim.Size = UDim2.fromOffset(aimD, aimD)
      HG.aim.Visible = info.maim ~= nil
      if info.maim and HG.aim.Position ~= info.maim then HG.aim.Position = info.maim end
      -- 机炮准星：画在弹着点上（Fly.lua 的 info.gun）
      local g = info.gun
      -- 12-06（用户「火箭弹ui太复杂」）：选着火箭弹时机炮准星收起来——画面中间只剩火箭准星（工字）、鼠标环、W 形符号，
      --   原来三样准星叠在一起（工字、机炮方框、鼠标环）分不清该看哪个；机炮照样能打（左键），换回机炮准星就回来
      local rktSel = info.w and info.w.kind == "rkt" and info.rkt ~= nil
      if rktSel then g = nil end
      if g and g.p then
        local hk = clamp(info.hk or 0, 0, 1)   -- 打中东西：放大一下、变红
        local col = HUD
        local tag = nil
        if g.jam then col, tag = RED, T("air.gunJamT", g.jam)
        elseif g.lim then col, tag = ORG, T("wt.gunLim")
        elseif g.far then col, tag = ORG, T("wt.gunFar")
        elseif g.hot and g.hot >= 1 then tag = T("air.gunHot") end
        if hk > 0.02 then col = col:Lerp(RED, hk * 0.8) end
        local tr = (g.ready or not g.turret) and 0 or 0.45   -- 炮塔还在转：淡一半
        local sz = math.floor(18 * ks * (1 + 0.35 * hk) + 0.5)
        HG.gun.Size = UDim2.fromOffset(sz, sz)
        HG.gun.Position, HG.gun.Visible = g.p, true
        for _, f in ipairs(HG.gunParts) do
          setC2(f, col)
          if f.BackgroundTransparency ~= tr then f.BackgroundTransparency = tr end
        end
        local gx, gy = g.p.X.Offset, g.p.Y.Offset
        HG.gunTxt.Position = UDim2.fromOffset(gx + sz / 2 + 6, gy + sz / 2 - 4)
        HG.gunTxt.Text = ""
        HG.gunTxt.TextColor3 = col
        HG.gunTxt.Visible = false   -- 12-05：战雷的机炮准星旁边不写距离
        HG.gunTag.Visible = tag ~= nil
        if tag then
          HG.gunTag.Position = UDim2.fromOffset(gx + sz / 2 + 6, gy - sz / 2 - 11)
          HG.gunTag.Text = tag
          HG.gunTag.TextColor3 = (col == HUD) and ORG or col
        end
      else
        HG.gun.Visible, HG.gunTxt.Visible, HG.gunTag.Visible = false, false, false
      end
      -- 火箭准星：画在火箭弹的落点上（info.rkt）
      local rk = info.rkt
      if rk and rk.p then
        local col = rk.far and ORG or HUD
        HG.rkt.Size = UDim2.fromOffset(math.floor(19 * ks + 0.5), math.floor(42 * ks + 0.5))
        HG.rkt.Position, HG.rkt.Visible = rk.p, true
        for _, f in ipairs(HG.rkt:GetChildren()) do
          if f:IsA("Frame") then setC2(f, col) end
        end
        HG.rktTxt.Position = UDim2.fromOffset(rk.p.X.Offset, rk.p.Y.Offset + 24 * ks)
        HG.rktTxt.Text = rk.far and T("wt.gunFar") or ""   -- 12-05：战雷的火箭准星下面不写距离；打不到地才提示
        HG.rktTxt.TextColor3 = col
        HG.rktTxt.Visible = rk.far == true
      else
        HG.rkt.Visible, HG.rktTxt.Visible = false, false
      end
      -- 高度尺（雷达高：离地多高，米）：一排右端对齐的刻度，跟着高度走；每 10 米一格、50 米长一格
      local altM = math.max(0, info.agl or 0)
      local base = math.floor(altM / 10) * 10
      for i, tkI in ipairs(HG.ticks) do
        local mark = base + (i - 8) * 10
        local y = TAPE_H / 2 - (mark - altM) * TAPE_PX
        local big = mark % 50 == 0
        tkI.tk.Visible = mark >= 0
        tkI.tk.Size = UDim2.fromOffset(big and 30 or 14, 1.6)
        tkI.tk.Position = UD2(1, 0, 0, y)
      end
      local tx = vw * TAPE_X   -- 刻度的右端（同上 HG.tape）
      local ty = cy
      HG.altText.Position = UDim2.fromOffset(tx - 46, ty)
      HG.altText.Text = T("wt.m", math.floor(altM + 0.5))
      -- 升降速度：刻度右边一个往左指的空心三角，右边写数
      local vsM = v.Y / AD.M
      local yT = ty - clamp(vsM, -12, 12) * 7
      setSeg(HG.tri[1], tx + 5, yT, tx + 28, yT - 7)
      setSeg(HG.tri[2], tx + 28, yT - 7, tx + 28, yT + 7)
      setSeg(HG.tri[3], tx + 28, yT + 7, tx + 5, yT)
      HG.vsText.Position = UDim2.fromOffset(tx + 52, yT)
      HG.vsText.Text = string.format("%.1f m/s", vsM)
    end
    -- 吊舱瞄准点（出了吊舱也画）
    do
      local tg, lasing = nil, false
      if G.flyTgp then tg, lasing = G.flyTgp() end
      local show = false
      -- 12-06 夜：吊舱稳定的那一点就是兴趣点（Fly.lua），第三人称照战雷画兴趣点标记（Bombsight.lua：红四角 + 距离 + 跟踪短线）——这里的小菱形不再画
      if tg and tg.p and not st.eo and not st.bsight and not (G.fly and G.fly.poi) then
        local sp, on = cam:WorldToViewportPoint(tg.p)
        if on and sp.Z > 0 then
          show = true
          local col = tg.mask and ORG or HUD
          tgpMk.Position = UDim2.fromOffset(sp.X, sp.Y)
          tgpS.Color = col
          tgpTxt.TextColor3 = col
          tgpTxt.Position = UDim2.fromOffset(sp.X, sp.Y + 12)
          tgpTxt.Text = string.format("%.1f km", (tg.p - cam.CFrame.Position).Magnitude / AD.M / 1000)
          tgpL.Position = UDim2.fromOffset(sp.X + 12, sp.Y)
          tgpL.Visible = lasing == true and (os.clock() % 0.5) < 0.32   -- 没照过激光时 lasing 是 nil：给 Visible 赋 nil 会报错（每帧报、后面的平显都不画了）
        end
      end
      tgpMk.Visible, tgpTxt.Visible = show, show
      if not show then tgpL.Visible = false end
    end
    -- 激光照射器、激光弹的状态
    do
      local LI = G.flyLaserInfo and G.flyLaserInfo() or nil
      local showL = LI ~= nil and LI.has == true and not st.eo and not st.bsight and st.pilot == true
      if showL and not LI.on and not LI.m and not LI.lasing then showL = false end   -- 关着、也没有激光弹在飞：不挂「激光 关」（12-04 文字收拾；开没开看动作栏那一格）
      if showL then
        local txt = T(LI.on and "air.lsrOn" or "air.lsrOff")
        if LI.m then
          txt = txt .. "   " .. T("air.lsr." .. LI.m) .. (LI.tti and string.format("  %d s", math.ceil(LI.tti)) or "")
        end
        lsrTxt.Text = txt
        lsrTxt.TextColor3 = (LI.m == "lost" and RED) or (LI.lasing and ORG) or HUD
      end
      lsrTxt.Visible = showL
      local al = LI ~= nil and LI.alert == true and not st.eo
      if al then lsrAlert.Text = T("air.laserNow") end
      lsrAlert.Visible = al and (os.clock() % 0.6) < 0.4
    end
    local w = info.w
    -- 12-03 用户：「所有锁定 都给我改成 大的圈锁定 小的圈跟着具体目标走」——
    --   大圈：导引头能看到、能锁的范围（目标进了这个圈才可能锁住；红外弹也是发射前导引头能转到的最大角度）；
    --   小圈：导引头此刻对着哪——没锁上停在大圈中间（机头正前方）、白色；锁上了滑到目标身上跟着它走、变红。小圈压在目标上、变红才是真锁上。
    --   「雷达锁定框不要给我变大变小 保持那个大小 就用这三个锁定就行 其他图标去掉」：空空弹、空地弹（直升机也一样）、制导炸弹都是这一套
    local guidedBomb = w and w.kind == "bomb" and w.guided == true
    local missile = w and (w.kind == "aam" or w.kind == "agm") and (w.cone or 0) > 0
    if (missile or guidedBomb) and bon and not st.eo and not st.bsight then
      local sk = info.seek   -- 空空弹的导引头（Fly.lua）：state off / warm / search / acq / lock
      local locked
      if sk then locked = sk.state == "lock" else locked = lk ~= nil and lk.on == true and lk.locked == true and lk.inCone ~= false end
      local col = locked and RED or WHITE
      -- 红外空空弹（12-05 照战雷官方文档）：开了导引头出绿圈——冷却中常亮，能用了一闪一闪，锁上实心红；导引头关着不画圈
      local irRing = sk ~= nil and w.kind == "aam" and w.seeker ~= "radar"
      local ringOff, blink = false, false
      if irRing then
        if not locked then col = HUD end
        ringOff = sk.state == "off"
        blink = sk.state == "search" and (os.clock() * 2.5) % 1 > 0.55
      end
      -- 大圈：直升机的空地弹按 Fly.lua inCone 多 20°；最大只画到平显中间的空当里（屏幕高的 64%，12-01「有一些重叠」）。
      --   制导炸弹的视场在飞机下前方、不在机头前：不画大圈，只画锁上以后压在目标上的小圈
      local cone = (w.cone or 0) + ((not jet and w.kind == "agm") and 20 or 0)
      local dTrue = px(cone) * 2
      local r0 = math.min(dTrue, cam.ViewportSize.Y * 0.64)
      -- 直升机（12-03「丑死了 而且乱」）：大圈只按真实的离轴角画——比画面还大（空地弹 40° 以上：画面里哪儿都锁得上）就不画；
      --   原来夹到屏高 64% 画一个假的大白圈，套住整个准星区。按 Y 会锁哪一辆，看小圈：没锁时小圈停在那一辆身上（白），锁上变红
      local showBig = missile and not (sk and sk.caged) and (jet or dTrue <= cam.ViewportSize.Y * 0.9)
      if not jet then r0 = dTrue end
      bigC.Size, bigC.Position, bigC.Visible = UDim2.fromOffset(r0, r0), bp, showBig and not ringOff
      bigS.Color = col
      -- 小圈：大小固定（空空弹按导引头截获圈 3.4°，放大镜头跟着变大；空地弹 26 像素），锁没锁只换位置和颜色
      local d0 = sk and math.max(px(sk.r) * 2, 28) or 26
      local want = bp
      if locked and lk and lk.on and lk.p then want = lk.p
      elseif locked and sk and sk.on and sk.p then want = sk.p
      elseif not jet and not locked and lk and lk.on and lk.p then want = lk.p   -- 直升机：正在锁的那一辆（进度没满）
      elseif not jet and info.hover then want = info.hover end                   -- 直升机：按 Y 会锁的那一辆
      -- 滑过去（不一下跳到目标上）：每秒走剩下距离的 14 倍
      local cur = W.seekCur
      if not cur or not smallC.Visible then cur = want
      else cur = cur:Lerp(want, math.min(1, dt * 14)) end
      W.seekCur = cur
      local show = (missile or locked) and not ringOff and not blink   -- 制导炸弹：锁上了才有小圈
      -- 电视 / 红外成像导引头：方框代替小圈——在找：方框 + 点（白）；截获了车：方框 + 十字（红）；截获的是吊舱稳定的地面点：只有方框（红）
      local tv = w.guide == "tv"
      local onPoint = false
      if tv and not locked and G.flyTgp then
        local tg0 = G.flyTgp()
        if tg0 and tg0.p and not tg0.em then
          local _, _, spT = proj(tg0.p)
          if spT.Z > 0 then
            onPoint, cur = true, UDim2.fromOffset(spT.X, spT.Y)
            W.seekCur = cur
          end
        end
      end
      if tv then
        local sqCol = (locked or onPoint) and RED or WHITE
        tvSq.Position, tvSq.Size, tvSq.Visible = cur, UDim2.fromOffset(d0, d0), show or onPoint
        tvSqS.Color = sqCol
        tvDot.BackgroundColor3, tvH.BackgroundColor3, tvV.BackgroundColor3 = sqCol, sqCol, sqCol
        tvDot.Visible = not locked and not onPoint
        tvH.Visible, tvV.Visible = locked, locked
        smallC.Visible = false
      else
        tvSq.Visible = false
        smallC.Position, smallC.Visible = cur, show
      end
      smallC.Size = UDim2.fromOffset(d0, d0)
      smallS.Color = col
      smallS.Thickness = 1.6
    else
      bigC.Visible, smallC.Visible, tvSq.Visible = false, false, false
      W.seekCur = nil
    end
    -- 雷达近战模式的扫描区：按机体坐标的角度投到画面上（离机头 800 格的那个面）；竖扫的上头（+50°）多半在画面外，线照样画（屏幕边上截断）
    local zA = G.radarAcmZone and G.radarAcmZone()
    if zA and not st.eo and not st.bsight then
      local function at(a, e)
        local ca, ce = math.cos(rad(a)), math.cos(rad(e))
        local dir = cf:VectorToWorldSpace(V(math.sin(rad(a)) * ce, math.sin(rad(e)), -ca * ce))
        local _, _, sp = proj(pos + dir * 800)
        return sp.X, sp.Y, sp.Z > 1
      end
      local okAll = true
      if zA.fixed or zA.head then
        local x, y, on = at(zA.cAz, zA.cEl)
        local r0 = math.max(px(math.max(zA.A, zA.H, zA.beam or 2)) * 2, 12)
        acmRing.Position, acmRing.Size, acmRing.Visible = UDim2.fromOffset(x, y), UDim2.fromOffset(r0, r0), on
        for _, s2 in ipairs(acmSeg) do s2.Visible = false end
        okAll = on
      else
        acmRing.Visible = false
        local a0, a1, e0, e1 = zA.cAz - zA.A, zA.cAz + zA.A, zA.cEl - zA.H, zA.cEl + zA.H
        local x00, y00, o1 = at(a0, e0)
        local x10, y10, o2 = at(a1, e0)
        local x01, y01, o3 = at(a0, e1)
        local x11, y11, o4 = at(a1, e1)
        okAll = o1 and o2 and o3 and o4
        if okAll then
          setSeg(acmSeg[1], x00, y00, x01, y01)   -- 左边
          setSeg(acmSeg[2], x10, y10, x11, y11)   -- 右边
          if zA.vert then   -- 竖扫只画两条竖线
            acmSeg[3].Visible, acmSeg[4].Visible = false, false
          else
            setSeg(acmSeg[3], x01, y01, x11, y11)
            setSeg(acmSeg[4], x00, y00, x10, y10)
          end
        else
          for _, s2 in ipairs(acmSeg) do s2.Visible = false end
        end
      end
      acmZ.Visible = okAll
    else
      acmZ.Visible = false
    end

    -- ③ 雷达锁定框（12-03「雷达锁定框不要给我变大变小 保持那个大小 就用这三个锁定就行 其他图标去掉」）：
    --   只画雷达锁着的那一架（STT，或者边扫边跟里指定的那条航迹）——导弹 / 空地弹的锁看小圈，不再套框；框一直 30 像素；
    --   框外照旧三行字（距离、接近速度、高度差）；目标往哪飞的小圈、别的航迹的小方框、直升机那种带刻度的框都去掉
    local tgt, blk = nil, nil
    if st.rdLock and not st.rdLock.mem and st.rdLock.p then
      local rp, ron = proj(st.rdLock.p)
      if ron then
        local vc = (lk and lk.on and st.lock and st.lock.em == st.rdLock.em) and lk.vc or nil
        blk, tgt = { on = true, p = rp, dist = st.rdLock.dist, vc = vc }, st.rdLock
      end
    end
    if not blk then
      for _, tr in ipairs(G.radarTwsTracks and G.radarTwsTracks(st) or {}) do
        if tr.sel then
          local tp, ton = proj(tr.p)
          if ton then
            local dv = (tr.v or V()) - (st.vel or V())
            local u = (tr.p - pos)
            local vc = (u.Magnitude > 1) and (-dv:Dot(u.Unit) / AD.M) or nil
            blk, tgt = { on = true, p = tp, dist = u.Magnitude, vc = vc }, { em = tr.em }
          end
          break
        end
      end
    end
    for i = 1, #twsBoxes do twsBoxes[i].Visible = false end
    -- 来袭的敌方导弹：红菱形、「导弹」、距离；冲我来的还在靠近：顶上闪「规避导弹」
    do
      local inM = st.inMsl
      local side = me:GetAttribute("Side")
      local nm, threat = 0, false
      for sid, sh in pairs(G.flyingShots or {}) do
        if sh.kind == "missile" and sh.p then
          local mine = inM ~= nil and inM[sid] ~= nil
          local rel = sh.p - pos
          local dist = rel.Magnitude
          if mine or (sh.tm ~= nil and sh.tm ~= side and dist < MSL_NEAR) then
            if mine and dist > 1 and (sh.v or V()):Dot(-rel.Unit) > 0 then threat = true end
            local mp, mon = proj(sh.p)
            if mon then
              nm += 1
              local mk = mslMark(nm)
              mk.f.Position = mp
              mk.nm.Position = UD2(mp.X.Scale, mp.X.Offset, mp.Y.Scale, mp.Y.Offset - 9)
              mk.dist.Position = UD2(mp.X.Scale, mp.X.Offset, mp.Y.Scale, mp.Y.Offset + 9)
              mk.nm.Text = G.L("导弹", "MISSILE")
              mk.dist.Text = string.format("%.2f km", dist / AD.M / 1000)
              mk.f.Visible, mk.nm.Visible, mk.dist.Visible = true, true, true
            end
          end
        end
      end
      if inM then   -- 已经没了的弹（打中 / 掉了 / 被打掉）从「冲我来的」里拿掉
        local fl = G.flyingShots or {}
        for sid, untilT in pairs(inM) do
          if not fl[sid] and t > 1 and (t > untilT or t - (untilT - 40) > 3) then inM[sid] = nil end
        end
      end
      for i = nm + 1, #mslMarks do
        local mk = mslMarks[i]
        mk.f.Visible, mk.nm.Visible, mk.dist.Visible = false, false, false
      end
      evade.Visible = threat and (t % 0.8) < 0.55
      evade.Text = G.L("规避导弹", "EVADE MISSILE")
    end
    hbox.Visible = false
    asp.Visible = false
    if blk and blk.on and blk.p and tgt and not st.eo and not st.bsight then
      box.Visible = true
      box.Position = blk.p
      box.Size = UDim2.fromOffset(30, 30)
      boxS.Color = HUD
      -- 距离 / 接近速度 / 高度差三行竖着写在框外、离画面中心远的那一边（12-01「完全按照战雷的来」）
      local leftSide = blk.p.X.Offset < cam.ViewportSize.X * 0.5 - 4
      local ax = leftSide and 1 or 0
      local ox = leftSide and -7 or 7
      local al = leftSide and Enum.TextXAlignment.Right or Enum.TextXAlignment.Left
      for i, l in ipairs({ bDist, bVc, bAlt }) do
        l.AnchorPoint = V2(ax, 0)
        l.Position = UD2(leftSide and 0 or 1, ox, 0, -3 + (i - 1) * 15)
        l.TextXAlignment = al
      end
      local m = (blk.dist or 0) / AD.M
      bDist.Text = (m >= 1000) and string.format("%.1f km", m / 1000) or string.format("%d m", math.floor(m + 0.5))
      local em = tgt.em
      local root = em and em.Parent and em:FindFirstChild("Root")
      local vc = blk.vc
      if root then
        local tp = root.CFrame.Position
        local dh = (tp.Y - pos.Y) / AD.M
        bAlt.Text = (math.abs(dh) >= 1000) and string.format("%+.0f km", dh / 1000) or string.format("%+d m", math.floor(dh / 10 + 0.5) * 10)
        if not vc then   -- 接近速度：目标的速度（View.lua G.velTrack 平滑过的）和自己的速度在视线上的分量
          local vT = velOf(em, tp, t)
          local u = tp - pos
          if u.Magnitude > 1 then vc = -((vT - (st.vel or V())):Dot(u.Unit)) / AD.M end
        end
      else
        bAlt.Text = ""
      end
      bVc.Text = vc and string.format("%d m/s", math.floor(vc + 0.5)) or ""
    else
      box.Visible = false
    end

    -- ④ 航向罗盘（直升机不画）
    setV(tape, jet) setV(caret, jet)
    local lv = cf.LookVector
    local hdg = (deg(math.atan2(lv.X, -lv.Z)) + 360) % 360
    do   -- 带子多宽、两头各多少度：按屏高和镜头视场（一度多少像素 = 画面中心那一度的宽）
      local vpT = cam.ViewportSize
      local pxDeg = (vpT.Y / 2) / math.tan(math.rad(cam.FieldOfView) / 2) * math.rad(1)
      local half = math.floor(vpT.Y * 0.23 + 0.5)
      if mobile then half = math.min(half, 150) end
      local w = half * 2
      if w ~= TAPE_W then
        TAPE_W = w
        tape.Size = UDim2.fromOffset(w, 34)
      end
      TAPE_DEG = math.clamp(half / math.max(pxDeg, 0.1), 6, 30)
    end
    local base = math.floor((hdg - TAPE_DEG) / 2.5) * 2.5
    local CARD = { [0] = "N", [90] = "E", [180] = "S", [270] = "W" }
    for i, mk in ipairs(tapeMarks) do
      local h = base + (i - 1) * 2.5
      local off = h - hdg
      local x = TAPE_W / 2 + off / TAPE_DEG * (TAPE_W / 2)
      local hh = (h % 360 + 360) % 360
      local lab = (hh % 5) == 0   -- 整 5° 写数；中间那根只有短刻度
      if lab then hh = math.floor(hh + 0.5) % 360 end   -- 写数用整数（2.5 一格以后 h 是小数：tostring 会写成「345.0」）
      local on = x > 8 and x < TAPE_W - 8
      setV(mk.l, on and lab) setV(mk.tk, on)
      if on then
        x = math.floor(x + 0.5)
        if mk.x ~= x or mk.lab ~= lab then   -- 位置只在航向变了时重设（原来每帧每个刻度都写一遍）
          mk.x, mk.lab = x, lab
          mk.l.Position = UDim2.fromOffset(x, 0)
          mk.tk.Position = UDim2.fromOffset(x, 15)
          mk.tk.Size = UDim2.fromOffset(1.4, lab and 7 or 4)
        end
        if lab then setT(mk.l, CARD[hh] or tostring(hh)) end
      end
    end
    local contacts = G.airRadarContacts and G.airRadarContacts() or {}   -- Radar.lua（Hud.lua 的 G.radarContacts 是小地图那份）
    local ni = 0
    for _, c in ipairs(contacts) do
      if ni < #tapeTri and math.abs(c.az) < TAPE_DEG then
        ni += 1
        local tr = tapeTri[ni]
        tr.f.Position = UDim2.fromOffset(TAPE_W / 2 + c.az / TAPE_DEG * (TAPE_W / 2), 26)
        tr.f.Rotation = c.locked and 0 or 45
        tr.f.Size = c.locked and UDim2.fromOffset(9, 9) or UDim2.fromOffset(6, 6)
        tr.f.BackgroundTransparency = c.locked and 1 or (c.friend and 0.65 or 0)   -- 敌我识别认出的友机：淡一点（Radar.lua contacts.friend）
        tr.s.Transparency = c.locked and 0 or 1
        tr.f.Visible = true
      end
    end
    for i = ni + 1, #tapeTri do setV(tapeTri[i].f, false) end

    -- ⑤ 雷达告警圆盘：敌机的雷达扫到我（在它的扫描范围里）标型号，锁着我虚线连到中间，导弹打过来实线、红色闪
    local ents = workspace:FindFirstChild("Ents")
    local side = me:GetAttribute("Side")
    local myYaw = math.atan2(lv.X, -lv.Z)
    local ti = 0
    local R0 = RW / 2
    local function place(i, bearing, rr, text, col, mode)   -- mode：nil 只有字、"dash" 虚线、"solid" 实线
      local x = R0 + math.sin(bearing) * rr
      local y = R0 - math.cos(bearing) * rr
      local tag = rwrTags[i]
      tag.Text, tag.TextColor3, tag.Visible = text, col, true
      tag.Position = UDim2.fromOffset(x, y)
      local dashes = rwrLines[i]
      for kq, dsh in ipairs(dashes) do
        if mode then
          local n = #dashes
          local a0, a1 = (kq - 1) / n, (kq - (mode == "dash" and 0.45 or 0)) / n
          local ex, ey = R0 + math.sin(bearing) * (rr - 9), R0 - math.cos(bearing) * (rr - 9)
          setSeg(dsh, R0 + (ex - R0) * a0, R0 + (ey - R0) * a0, R0 + (ex - R0) * a1, R0 + (ey - R0) * a1)
          dsh.BackgroundColor3 = col
        else
          dsh.Visible = false
        end
      end
    end
    local mslOn = W.mslUntil and t < W.mslUntil
    W.gEmit = 0
    for _, em in ipairs(ents and ents:GetChildren() or {}) do
      if ti >= #rwrTags then break end
      local mdl = em:GetAttribute("Model")
      -- 敌机的雷达按它的科技树版本取（Radars.lua：F-16A 是 APG-66、苏-30SM 是 N011M），不是只看型号
      local rd = mdl and AD.radarOf and AD.radarOf(mdl, em:GetAttribute("TreeKey"))
      local root = em:FindFirstChild("Root")
      -- 关着雷达的（RadarOn = false，12-02 晚）不发射、告警器上不出现
      if rd and root and em ~= st.em and em:GetAttribute("Team") ~= side and em:GetAttribute("Kind") == "air" and (em:GetAttribute("Hp") or 1) > 0
        and em:GetAttribute("RadarOn") ~= false then
        local rc = root.CFrame
        local to = pos - rc.Position
        local dist = to.Magnitude
        local id = em:GetAttribute("EntId")
        local th = id and threats[id]
        local locking = th and th.lock and t < th.lock
        local l = rc:VectorToObjectSpace(to / math.max(dist, 1))
        -- 扫到我：在它的量程里、它默认扫描方式的方位宽度里（第 4 步以前没有扫描中心；不然苏-35S 的 ±120° 万向架一下子全扫得到）、俯仰万向架里
        local elT = deg(math.asin(clamp(l.Y, -1, 1)))
        local inScan = dist <= rd.range and math.abs(deg(math.atan2(l.X, -l.Z))) <= (AD.Radars and AD.Radars.half(rd) or rd.az) and elT <= rd.elU and elT >= -rd.elD
        if inScan or locking then
          ti += 1
          local rel = -to
          local bearing = math.atan2(rel.X, -rel.Z) - myYaw
          local missileHere = mslOn and (W.mslBy == id)
          local rr = R0 * (missileHere and 0.42 or (locking and 0.6 or 0.8))
          local code = rd.rwr or string.upper(string.sub(mdl, 1, 4))   -- 告警器代号（Radars.lua 的 rwr：米格-29 写 29，不再是型号前四个字母 MIG2）
          if missileHere then
            place(ti, bearing, rr, ((t * 4) % 1 < 0.6) and "MSL" or "", RED, "solid")
          elseif locking then
            place(ti, bearing, rr, code, ORG, "dash")
          else
            place(ti, bearing, rr, code, HUD, nil)
          end
        end
      else
        -- 地面防空车（GroundRadars）：开着雷达在发射，我在它的作用距离里、视线没被山挡着
        local grd = mdl and em:GetAttribute("Kind") ~= "air" and GR.of(mdl) or nil
        if grd and root and em:GetAttribute("Team") ~= side and (em:GetAttribute("Hp") or 1) > 0 and not em:GetAttribute("Wreck") and GR.on(em) then
          local gp = root.Position
          local to = pos - gp
          local dist = to.Magnitude
          local id = em:GetAttribute("EntId")
          local th = id and threats[id]
          local locking = th and th.lock and t < th.lock
          if locking or (dist <= grd.emit and gLos(id or em.Name, gp, pos)) then
            ti += 1
            local rel = -to
            local bearing = math.atan2(rel.X, -rel.Z) - myYaw
            local missileHere = mslOn and (W.mslBy == id)
            local rr = R0 * (missileHere and 0.42 or (locking and 0.6 or 0.8))
            local code = "▲" .. grd.rwr
            if missileHere then
              place(ti, bearing, rr, ((t * 4) % 1 < 0.6) and "MSL" or "", RED, "solid")
            elseif locking then
              place(ti, bearing, rr, code, ORG, "dash")
            else
              place(ti, bearing, rr, code, HUD, nil)
            end
            W.gEmit = (W.gEmit or 0) + 1   -- 测试用：这一帧告警器上有几个地面雷达
          end
        end
      end
    end
    if mslOn and not (W.mslBy and threats[W.mslBy]) and ti < #rwrTags then   -- 导弹打过来、不知道是谁打的：正后方闪「MSL」
      ti += 1
      place(ti, math.pi, R0 * 0.42, ((t * 4) % 1 < 0.6) and "MSL" or "", RED, "solid")
    end
    for i = ti + 1, #rwrTags do
      setV(rwrTags[i], false)
      for _, dsh in ipairs(rwrLines[i]) do setV(dsh, false) end
    end
    for id, th in pairs(threats) do
      if not th.lock or t - th.lock > 5 then threats[id] = nil end
    end

    -- ⑥ 底下中间：已选武器、导引头（直升机不写：参数表里「>」那一行、底下的武器格已经标着选的是哪种，12-03 清理）
    if heliMode then
      selW.Text, selS.Text = "", ""
    elseif w and info.wid then
      selW.Text = T("wt.selW", T("aw." .. info.wid), T("air.k." .. (w.kind or "agm")))
      if w.kind == "aam" or (w.kind == "agm" and (w.cone or 0) > 0) then
        local sk = info.seek
        local stt
        if sk then stt = (sk.state == "lock") and "wt.seekLock" or ((sk.state == "acq") and "wt.seekTrack" or ((sk.state == "off") and "wt.seekOff" or ((sk.state == "warm") and "wt.seekWarm" or "wt.seekOn")))
        else stt = (lk and lk.on) and (lk.locked and "wt.seekLock" or "wt.seekTrack") or "wt.seekOn" end
        selS.Text = T("wt.seeker", T(stt))
        selS.TextColor3 = (stt == "wt.seekLock") and RED or TXT
      else
        selS.Text = ""
      end
    else
      selW.Text, selS.Text = "", ""
    end
  end

  function G.wtFlightOff()
    gui.Enabled = false
    heliShow(false)
    hbox.Visible = false
  end
  G.wtFlightGui = gui   -- 测试用
  G.frameConn("WtFlight", function()
    if gui.Enabled and os.clock() - lastT > 0.25 then gui.Enabled = false end
  end)
end

return WtFlight

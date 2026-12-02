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
  local MONO, SANS = Enum.Font.RobotoMono, Enum.Font.BuilderSans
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
  local LAY = { rh = ROW, fs = 13, c1 = COL1, c2 = COL2 }
  local rows = {}
  local function place(r, i)
    local y = (i - 1) * LAY.rh
    r.mk.Size, r.mk.Position, r.mk.TextSize = UDim2.fromOffset(10, LAY.rh), UD2(0, -2 - (LAY.fs - 13), 0, y), LAY.fs
    r.lab.Size, r.lab.Position, r.lab.TextSize = UDim2.fromOffset(LAY.c1 - 10, LAY.rh), UD2(0, 10, 0, y), LAY.fs
    r.val.Size, r.val.Position, r.val.TextSize = UDim2.fromOffset(LAY.c2 - LAY.c1, LAY.rh), UD2(0, LAY.c1 + 8, 0, y), LAY.fs
    r.ext.Size, r.ext.Position, r.ext.TextSize = UDim2.fromOffset(160, LAY.rh), UD2(0, LAY.c2 + 8, 0, y), LAY.fs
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
  local layKey = "j"
  local function layoutRows(heli, vh)
    local key = heli and ("h" .. math.floor(vh / 8)) or "j"
    if key == layKey then return end
    layKey = key
    if heli then
      local rh = math.floor(clamp(vh * 0.0215, 17, 26) + 0.5)
      local fs = math.floor(clamp(rh * 0.78, 14, 20) + 0.5)   -- 比飞机（13）至少大一号
      LAY.rh, LAY.fs, LAY.c1 = rh, fs, math.floor(fs * 5.4)
      LAY.c2 = LAY.c1 + math.floor(fs * 8.4)
    else
      LAY.rh, LAY.fs, LAY.c1, LAY.c2 = ROW, 13, COL1, COL2
    end
    for i, r in pairs(rows) do place(r, i) end
  end
  local nRows = 0
  local heliMode = false   -- 直升机：参数表挪到画面中间偏左、一律绿色（用户 11-30 照战雷直升机的截图）
  -- 每帧都要填一遍参数表（十几行 × 4 格）：只在值变了时才写——原来每帧写两百多次 Text / TextColor3 / Visible（12-02 卡顿排查）
  local function setT(l, v) if l.Text ~= v then l.Text = v end end
  local function setC(l, v) if l.TextColor3 ~= v then l.TextColor3 = v end end
  local function setV(l, v) if l.Visible ~= v then l.Visible = v end end
  local function put(mk, lab, val, ext, labCol, valCol)
    nRows += 1
    local r = row(nRows)
    setT(r.mk, mk or "") setT(r.lab, lab or "") setT(r.val, val or "") setT(r.ext, ext or "")
    local dl, dv = heliMode and HUD or LAB, heliMode and HUD or TXT
    if heliMode and valCol == TXT then valCol = nil end
    setC(r.lab, labCol or dl) setC(r.val, valCol or dv) setC(r.ext, valCol or dv)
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
  local bore = frame(gui, UDim2.fromOffset(26, 26), UD2(0.5, 0, 0.5, 0), INK, 1, V2(0.5, 0.5))
  bore.Name = "WtBore"
  do
    local _, s = ringOf(bore, 16, HUD, 1.4)
    s.Parent.Name = "Ring"
    for _, a in ipairs({ { 0, -10, 1.4, 8 }, { 0, 10, 1.4, 8 }, { -10, 0, 8, 1.4 }, { 10, 0, 8, 1.4 } }) do   -- 十字从圈里伸出来一点
      local f = frame(bore, UDim2.fromOffset(a[3], a[4]), UD2(0.5, a[1], 0.5, a[2]), HUD, 0, V2(0.5, 0.5))
      f.Name = "Tick"
    end
  end
  bore.Visible = false
  local bigC, bigS = ringOf(gui, 200, WHITE, 1.5)
  bigC.Name = "SeekerCone"
  bigC.Visible = false
  local smallC, smallS = ringOf(gui, 26, WHITE, 1.6)
  smallC.Name = "SeekerHead"
  smallC.Visible = false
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

  ---------------------------------------------------------------- 顶上：航向罗盘
  local TAPE_W, TAPE_DEG = 380, 30   -- 宽多少像素、两头各多少度
  local tape = frame(gui, UDim2.fromOffset(TAPE_W, 34), UD2(0.5, 0, 0, mobile and 40 or 6), INK, 1, V2(0.5, 0))
  tape.Name = "WtHeading"
  tape.ClipsDescendants = true
  local tapeMarks = {}
  for i = 1, 16 do
    local l = label(tape, UDim2.fromOffset(40, 14), UD2(), 12, TXT, MONO, V2(0.5, 0), Enum.TextXAlignment.Center)
    local tk = frame(tape, UDim2.fromOffset(1.4, 5), UD2(), TXT, 0.2, V2(0.5, 0))
    tapeMarks[i] = { l = l, tk = tk }
  end
  local caret = label(gui, UDim2.fromOffset(20, 12), UD2(0.5, 0, 0, (mobile and 40 or 6) + 30), 11, TXT, MONO, V2(0.5, 0), Enum.TextXAlignment.Center)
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
  local HG = { w = {}, hz = {}, arr = {}, tri = {}, vv = nil, tape = nil }
  for i = 1, 6 do HG.w[i] = seg(gui, HUD, 1.8) end
  for i = 1, 2 do HG.hz[i] = seg(gui, HUD, 1.6) end
  for i = 1, 3 do HG.arr[i] = seg(gui, HUD, 1.6) end
  for i = 1, 3 do HG.tri[i] = seg(gui, HUD, 1.6) end
  HG.vv = frame(gui, UDim2.fromOffset(40, 40), UD2(), INK, 1, V2(0.5, 0.5))
  HG.vv.Name = "HeliVV"
  do
    local f = ringOf(HG.vv, 12, HUD, 1.4)
    f.Name = "Ring"
    for _, d0 in ipairs({ { -14, 0, 8, 1.4 }, { 14, 0, 8, 1.4 }, { 0, -12, 1.4, 7 } }) do
      frame(HG.vv, UDim2.fromOffset(d0[3], d0[4]), UD2(0.5, d0[1], 0.5, d0[2]), HUD, 0, V2(0.5, 0.5))
    end
  end
  local TAPE_H, TAPE_PX = 260, 2.4   -- 尺子高 260 像素，1 米 2.4 像素（上下各看得到 54 米）
  HG.tape = frame(gui, UDim2.fromOffset(40, TAPE_H), UD2(0.76, -40, 0.5, 0), INK, 1, V2(0, 0.5))   -- 12-02 晚 0.67 → 0.76：离准星远一点
  HG.tape.Name = "HeliAlt"
  HG.tape.ClipsDescendants = true
  frame(HG.tape, UDim2.fromOffset(1.8, TAPE_H), UD2(1, -1.8, 0, 0), HUD, 0)   -- 竖线（尺子框的右边）
  HG.ticks = {}
  for i = 1, 16 do
    local tk = frame(HG.tape, UDim2.fromOffset(8, 1.6), UD2(), HUD, 0, V2(1, 0.5))   -- 刻度从竖线往左伸
    HG.ticks[i] = { tk = tk }
  end
  HG.altText = label(gui, UDim2.fromOffset(110, 22), UD2(), 18, HUD, MONO, V2(1, 0.5), Enum.TextXAlignment.Right)
  HG.altText.Name = "HeliAltText"
  HG.vsText = label(gui, UDim2.fromOffset(110, 20), UD2(), 16, HUD, MONO, V2(0, 0.5))
  HG.vsText.Name = "HeliVsText"
  for _, l in ipairs({ HG.altText, HG.vsText }) do l.TextStrokeTransparency = 0.45 end
  local heliShown = nil   -- 上一次是开着还是收着（12-02：开固定翼时每帧收一遍、十几次写的都是 false）
  local function heliShow(on)
    if not on and heliShown == false then return end
    heliShown = on
    if not on then
      for _, grp in ipairs({ HG.w, HG.hz, HG.arr, HG.tri }) do
        for _, f in ipairs(grp) do f.Visible = false end
      end
    end
    HG.vv.Visible, HG.tape.Visible, HG.altText.Visible, HG.vsText.Visible = on, on, on, on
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
    if heliMode then
      list.Position = UD2(0.17, 0, mobile and 0.3 or 0.46, 0)   -- 米-24 截图：画面横向 17%、从屏高 46% 往下排到 83% 左右
    else
      list.Position = UD2(0, LIST_X, 0, mobile and 64 or 58)
    end
    layoutRows(heliMode, cam.ViewportSize.Y)
    -- 雷达告警圆盘：直升机挪到右下（截图），左边让给参数表；手机上右下是开火键，照旧在左边
    rwr.Position = (heliMode and not mobile) and UD2(0.82, 0, 0.78, 0) or UD2(0, mobile and 18 or 46, 0.5, 70)
    local thr = st.thr or 0
    local hM = pos.Y / AD.M
    local rho, a = atmo(hM)
    local tas = st.vel.Magnitude / AD.M
    if jet then
      if thr > 100.5 then put(nil, T("wt.thr"), string.format("%d %% %s", math.floor(thr + 0.5), T("wt.ab")), nil, nil, RED)
      else put(nil, T("wt.thr"), string.format("%d %%", math.floor(thr + 0.5))) end
      put(nil, T("wt.ias"), string.format("%d km/h", math.floor(tas * math.sqrt(rho) * 3.6 + 0.5)))
      put(nil, T("wt.tas"), string.format("%d km/h", math.floor(tas * 3.6 + 0.5)))
      put(nil, T("wt.mach"), string.format("%.2f", tas / a))
      put(nil, T("wt.alt"), T("wt.m", math.floor(hM + 0.5)))
      put(nil, T("wt.ralt"), T("wt.m", math.max(0, info.agl or 0)))
    else
      put(nil, T("wt.hRotor"), string.format("%d %%", math.floor((st.rpm or 0) + 0.5)))
      put(nil, T("wt.coll"), string.format("%d %%", math.floor(50 + 50 * clamp((st.c and st.c.col) or st.col or 0, -1, 1) + 0.5)))
      put(nil, T("wt.tas"), string.format("%d km/h", math.floor(tas * 3.6 + 0.5)))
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
        if heliMode then   -- 直升机（截图）：火箭弹「命中计算 80」，导弹只写还剩几枚
          val = (it.w.kind == "rkt") and (T("wt.ccip") .. " " .. n) or tostring(n)
        end
        put(it.sel and ">" or "", T(labK), val, T("aw." .. it.wid), labCol, (n > 0) and TXT or RED)
      end
    end
    local nf = flareIt and flareIt.n or st.flares or 0
    put("", T("wt.flare"), tostring(nf), nil, nil, (nf > 0) and TXT or RED)
    if heliMode then
      -- 直升机不带干扰箔（截图：「干扰弹 0」红的）
      put("", T("wt.chaffH"), "0", nil, RED, RED)
    else
      put("", T("wt.chaff"), tostring(nf), nil, nil, (nf > 0) and TXT or RED)
    end
    if gunIt then
      local gn = gunIt.n or 0
      if heliMode then   -- 截图：「机炮  自动 / 命中计算 396」
        put(gunIt.sel and ">" or "", T("wt.gunH"), T("wt.auto") .. "/" .. T("wt.ccip") .. " " .. gn, nil, nil, (gn > 0) and TXT or RED)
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
    if heliMode then
      if d.ircm then put("", T("wt.ircm"), T("wt.on")) end   -- 红外干扰机（米-24 的「利帕」那种）：挂着就开着（只是显示）
      if gunIt then put("", T("wt.rof"), T("wt.rofHi")) end   -- 机炮射速：高
    end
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
    local nShow = jet and math.min(nEng, 3) or 2
    for ei = 1, nShow do
      local sfx = jet and "" or (" " .. ei)
      put("", T("wt.oil") .. sfx, string.format("%d°C", math.floor(eng.oil + 0.5)), nil, (dead or hurt) and col or nil, col)
      put("", T("wt.eng") .. sfx, dead and string.format("%d°C %s", math.floor(eng.egt + 0.5), T("wt.engOff")) or string.format("%d°C", math.floor(eng.egt + 0.5)),
        nil, (dead or hurt) and col or nil, col)
    end
    if not jet then put("", T("wt.fuel"), info.fuelT or "--:--", nil, nil, info.fuelCol or TXT) end
    for i = nRows + 1, #rows do
      local r = rows[i]
      setV(r.mk, false) setV(r.lab, false) setV(r.val, false) setV(r.ext, false)
    end

    -- ② 机头 ⊕、导弹的大圈小圈
    local bp, bon = proj(pos + cf.LookVector * 600)
    bore.Position, bore.Visible = bp, bon and not st.eo and not st.bsight and jet
    -- 直升机：机头 W 标记（跟着机身滚转转）、速度矢量、右边高度尺
    local heliOn = not jet and not st.eo and not st.bsight
    heliShow(heliOn)
    if heliOn then
      local rv, uv = cf.RightVector, cf.UpVector
      local roll = math.atan2(-rv.Y, uv.Y)   -- 往右滚为正
      local vw, vh = cam.ViewportSize.X, cam.ViewportSize.Y
      local cx, cy = vw * 0.5, vh * 0.5
      -- 用户 12-01（发了截图）「直升机准心那俩横杠不应该动 而是那个w形动」：两边那两根横杠是固定的基准——钉在画面正中、永远是平的；
      --   动的是中间的 W 形小飞机符号。紧接着又说「w我记得只能转不能位移 用来知道直升机倾斜角度的 飞机飞的方向我记得是那个小箭头指引 越快越长」：
      --   W 只在原地转（跟着机身滚转倾斜：往右滚，右边往下沉），不上下挪——不表示俯仰；往哪飞、飞多快看下面那根速度箭头（越快越长）。
      --   （最早是反过来的：W 钉着不动、两根横杠跟着滚转反着歪；中间一版 W 还跟着俯仰上下走，也不对）
      local R0, R1 = 54, 128   -- 12-02 晚 62～175 → 54～128（「准星一带东西太挤」：横杠短一截，右边让出高度尺的读数）
      setSeg(HG.hz[1], cx - R1, cy, cx - R0, cy)
      setSeg(HG.hz[2], cx + R0, cy, cx + R1, cy)
      local cr, sr = math.cos(roll), math.sin(roll)
      local wx, wy = cx, cy
      local PTS = { { -34, 0 }, { -14, 0 }, { -7, 8 }, { 0, 0 }, { 7, 8 }, { 14, 0 }, { 34, 0 } }
      for i = 1, 6 do
        local a0, b0 = PTS[i], PTS[i + 1]
        -- 屏幕坐标 y 朝下：正的滚转角顺时针转（右边往下）
        setSeg(HG.w[i], wx + a0[1] * cr - a0[2] * sr, wy + a0[1] * sr + a0[2] * cr, wx + b0[1] * cr - b0[2] * sr, wy + b0[1] * sr + b0[2] * cr)
      end
      local v = st.vel
      -- 水平速度矢量：机身前后、左右的分量（米 / 秒），往前朝上，1 m/s 1.27 像素（240 公里 / 时约 85 像素），最长 150
      local lv = cf.LookVector
      local fh = Vector3.new(lv.X, 0, lv.Z)
      if fh.Magnitude > 1e-3 then
        fh = fh.Unit
        local rh = Vector3.new(-fh.Z, 0, fh.X)
        local vf, vr = v:Dot(fh) / AD.M, v:Dot(rh) / AD.M
        local sp = math.sqrt(vf * vf + vr * vr)
        if sp > 0.6 then
          local L = math.min(sp * 1.27, 150)
          local dx, dy = vr / sp, -vf / sp
          local ex, ey = cx + dx * L, cy + dy * L
          setSeg(HG.arr[1], cx + dx * 4, cy + dy * 4, ex, ey)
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
      -- 武器瞄准点：炮现在指着哪（Fly.lua 算好的 G.hitMarkerAt：炮塔跟着准心、固定的顺着机头）；没有炮的照机头
      local ap = G.hitMarkerAt
      if typeof(ap) == "UDim2" then
        HG.vv.Position, HG.vv.Visible = ap, true
      else
        HG.vv.Position, HG.vv.Visible = bp, bon
      end
      -- 高度尺（雷达高：离地多高，米）：刻度往左伸，跟着高度走
      local altM = math.max(0, info.agl or 0)
      local base = math.floor(altM / 10) * 10
      for i, tkI in ipairs(HG.ticks) do
        local mark = base + (i - 8) * 10
        local y = TAPE_H / 2 - (mark - altM) * TAPE_PX
        local big = mark % 50 == 0
        tkI.tk.Visible = mark >= 0
        tkI.tk.Size = UDim2.fromOffset(big and 22 or 11, 1.6)
        tkI.tk.Position = UD2(1, -1.8, 0, y)
      end
      local tx = vw * 0.76   -- 竖线的位置（同上 HG.tape）
      local ty = cy
      HG.altText.Position = UDim2.fromOffset(tx - 50, ty)
      HG.altText.Text = T("wt.m", math.floor(altM + 0.5))
      -- 升降速度：竖线右边一个往左指的三角，右边写数
      local vsM = v.Y / AD.M
      local yT = ty - clamp(vsM, -15, 15) * 7
      setSeg(HG.tri[1], tx + 4, yT, tx + 15, yT - 7)
      setSeg(HG.tri[2], tx + 15, yT - 7, tx + 15, yT + 7)
      setSeg(HG.tri[3], tx + 15, yT + 7, tx + 4, yT)
      HG.vsText.Position = UDim2.fromOffset(tx + 22, yT)
      HG.vsText.Text = string.format("%.1f m/s", vsM)
    end
    -- 吊舱瞄准点（出了吊舱也画）
    do
      local tg, lasing = nil, false
      if G.flyTgp then tg, lasing = G.flyTgp() end
      local show = false
      if tg and tg.p and not st.eo and not st.bsight then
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
    local w = info.w
    local seekD, seekP = nil, nil   -- 导弹小圈这一帧画多大、在哪（锁定框按它让开）
    local missile = w and (w.kind == "aam" or w.kind == "agm") and (w.cone or 0) > 0
    if missile and bon and not st.eo and not st.bsight then
      local sk = info.seek   -- 空空弹的导引头（Fly.lua，用户 11-28 夜「锁定圈貌似比战雷小」）
      local locked = (sk and sk.state == "lock") or (not sk and lk and lk.on and lk.locked)
      local col = locked and RED or WHITE
      -- 大圈：导引头能转到的范围（万向架）；旧式不能离轴的红外弹只有一个圈（战雷的 AIM-9B 那样）。
      --   用户 12-01「飞机的观瞄锁定 有一些重叠」：近距格斗弹（霹雳-10、R-73、AIM-9X）离轴角大，原来大圈画得比屏幕还大，
      --   红线穿过左上一列数、顶上的条、右边雷达屏——最大只画到平显中间的空当里（屏幕高的 64%）
      local r0 = math.min(px(w.cone) * 2, cam.ViewportSize.Y * 0.64)
      -- 空地弹（地狱火、Kh-29L、攻击、红箭……）不画大圈（12-02 晚用户「直升机…准星一带东西太挤」「飞机目前 准心ui太乱了」：
      --   空地弹的大圈半径两三百像素，压着整个准星区；对地照战雷看吊舱 / 机头十字就行）；空空弹照旧
      bigC.Size, bigC.Position, bigC.Visible = UDim2.fromOffset(r0, r0), bp, not (sk and sk.caged) and w.kind ~= "agm"
      bigS.Color = col
      if sk then
        -- 小圈：导引头的截获圈（战雷截图里约屏幕高的 8～9%：按 3.4°，放大镜头跟着变大），画在导引头指着的地方——
        --   红外弹没锁上时在机头前（随动雷达在雷达锁着的那架上、有头盔的在看着的方向），锁上了跟着目标；雷达弹雷达锁着谁就在谁身上
        local d0 = math.max(px(sk.r) * 2, 28)
        seekD, seekP = d0, sk.on and sk.p or bp   -- 锁定框按它让开（下面 ③）
        smallC.Position, smallC.Visible = sk.on and sk.p or bp, true
        smallC.Size = UDim2.fromOffset(d0, d0)
        smallS.Color = col
        smallS.Thickness = (sk.state == "acq") and 2.2 or 1.6   -- 截获中描粗一点（嗡嗡变响的那一下看得见）
      else
        -- 空地弹：小圈看着哪——没目标在大圈中心；锁着滑到目标上
        local sp = bp
        if lk and lk.on and lk.p then
          local kk = locked and 1 or clamp(lk.k or 0, 0, 1)
          sp = bp:Lerp(lk.p, (lk.seeker == "ir") and kk or (locked and 1 or 0))
        end
        smallC.Position, smallC.Visible = sp, true
        smallC.Size = UDim2.fromOffset(locked and 22 or 26, locked and 22 or 26)
        seekD, seekP = locked and 22 or 26, sp
        smallS.Color = col
        smallS.Thickness = 1.6
      end
    else
      bigC.Visible, smallC.Visible = false, false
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

    -- ③ 锁定框：距离、接近速度、高度差、目标往哪飞（选的弹没锁、雷达 STT 锁着的也画：雷达锁定跟所选武器无关）
    local tgt, blk = st.lock, lk
    if not (blk and blk.on and blk.p and tgt) and st.rdLock and not st.rdLock.mem and st.rdLock.p then
      local rp, ron = proj(st.rdLock.p)
      if ron then blk, tgt = { on = true, p = rp, dist = st.rdLock.dist }, st.rdLock end
    end
    -- 边扫边跟：指定的航迹画锁定框（距离、接近速度），别的航迹小方框（12-02）
    local tws = G.radarTwsTracks and G.radarTwsTracks(st) or {}
    local nTw = 0
    for _, tr in ipairs(tws) do
      local tp, ton = proj(tr.p)
      if ton then
        if tr.sel and not (blk and blk.on and blk.p and tgt) then
          local dv = (tr.v or V()) - (st.vel or V())
          local u = (tr.p - pos)
          local vc = (u.Magnitude > 1) and (-dv:Dot(u.Unit) / AD.M) or nil
          blk, tgt = { on = true, p = tp, dist = u.Magnitude, vc = vc }, { em = tr.em }
        else
          nTw += 1
          local b = twsBox(nTw)
          b.Position, b.Visible = tp, true
        end
      end
    end
    for i = nTw + 1, #twsBoxes do twsBoxes[i].Visible = false end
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
    if blk and blk.on and blk.p and tgt and not st.eo and not st.bsight and not jet then   -- 直升机：截图那种红框
      box.Visible = false
      hbox.Visible = true
      hbox.Position = blk.p
      local locked = blk.locked == true or (tgt == st.rdLock)
      local col = locked and RED or WHITE
      local blink = locked or (math.floor(t * 4) % 2 == 0)
      for _, o in ipairs(hparts) do
        if o:IsA("UIStroke") then o.Color, o.Transparency = col, blink and 0 or 0.7
        elseif o:IsA("TextLabel") then o.TextColor3 = col
        else o.BackgroundColor3, o.BackgroundTransparency = col, blink and 0 or 0.7 end
      end
      local m = (blk.dist or 0) / AD.M
      hDist.Text = (m >= 1000) and string.format("%.2f km", m / 1000) or string.format("%d m", math.floor(m + 0.5))
    elseif blk and blk.on and blk.p and tgt and not st.eo and not st.bsight then
      box.Visible = true
      box.Position = blk.p
      -- 用户 12-01「飞机的观瞄锁定 有一些重叠 完全按照战雷的来」：原来导弹小圈（红）比锁定框（绿，30 像素）大一圈、两个缠在一起，
      --   高度差压在框左下、敌机靠近机头时字压着 ⊕。照战雷：小圈在同一个目标上时框套在小圈外面（同心，留 7 像素），
      --   距离 / 接近速度 / 高度差三行竖着写在框外、离画面中心远的那一边；目标往哪飞的小圈在框下面
      local bs = 30
      if seekD and seekP and smallC.Visible then
        local dxy = Vector2.new(seekP.X.Offset - blk.p.X.Offset, seekP.Y.Offset - blk.p.Y.Offset)
        if dxy.Magnitude < 12 then bs = math.max(bs, seekD + 14) end
      end
      box.Size = UDim2.fromOffset(bs, bs)
      local leftSide = blk.p.X.Offset < cam.ViewportSize.X * 0.5 - 4
      local ax = leftSide and 1 or 0
      local ox = leftSide and -7 or 7
      local al = leftSide and Enum.TextXAlignment.Right or Enum.TextXAlignment.Left
      for i, l in ipairs({ bDist, bVc, bAlt }) do
        l.AnchorPoint = V2(ax, 0)
        l.Position = UD2(leftSide and 0 or 1, ox, 0, -3 + (i - 1) * 15)
        l.TextXAlignment = al
      end
      asp.Position = UD2(0.5, 0, 1, 16)
      local m = (blk.dist or 0) / AD.M
      bDist.Text = (m >= 1000) and string.format("%.1f km", m / 1000) or string.format("%d m", math.floor(m + 0.5))
      bVc.Text = blk.vc and string.format("%d m/s", math.floor(blk.vc + 0.5)) or ""
      local em = tgt.em
      local root = em and em.Parent and em:FindFirstChild("Root")
      if root then
        local tp = root.CFrame.Position
        local dh = (tp.Y - pos.Y) / AD.M
        bAlt.Text = (math.abs(dh) >= 1000) and string.format("%+.0f km", dh / 1000) or string.format("%+d m", math.floor(dh / 10 + 0.5) * 10)
        local vT = velOf(em, tp, t)
        local los = (pos - tp)   -- 从目标看向我
        if vT.Magnitude > 5 and los.Magnitude > 1 then
          local u = los.Unit
          local head = vT.Unit:Dot(u)   -- 1 迎头冲我来、−1 背对我
          local side = cam.CFrame.RightVector:Dot(vT.Unit)
          local ang = deg(math.acos(clamp(head, -1, 1)))   -- 0 迎头、180 背对
          aspLine.Rotation = (side >= 0) and -ang or ang   -- 0°：线朝下（迎头）
          aspLine.Visible = true
        else
          aspLine.Visible = false
        end
      else
        bAlt.Text = ""
        aspLine.Visible = false
      end
    else
      box.Visible = false
    end
    -- 直升机不开吊舱：准星压到车上、还没锁——同一个框，白的、不闪（12-02 晚，照战雷；按 Y 锁上变红，Fly.lua heliManual）
    if not hbox.Visible and info.hover and not jet and not st.eo and not st.bsight then
      hbox.Visible = true
      hbox.Position = info.hover
      for _, o in ipairs(hparts) do
        if o:IsA("UIStroke") then o.Color, o.Transparency = WHITE, 0
        elseif o:IsA("TextLabel") then o.TextColor3 = WHITE
        else o.BackgroundColor3, o.BackgroundTransparency = WHITE, 0 end
      end
    end

    -- ④ 航向罗盘
    local lv = cf.LookVector
    local hdg = (deg(math.atan2(lv.X, -lv.Z)) + 360) % 360
    local base = math.floor((hdg - TAPE_DEG) / 5) * 5
    local CARD = { [0] = "N", [90] = "E", [180] = "S", [270] = "W" }
    for i, mk in ipairs(tapeMarks) do
      local h = base + (i - 1) * 5
      local off = h - hdg
      local x = TAPE_W / 2 + off / TAPE_DEG * (TAPE_W / 2)
      local hh = (h % 360 + 360) % 360
      local on = x > 8 and x < TAPE_W - 8 and (hh % 10 == 0 or hh % 5 == 0)
      setV(mk.l, on) setV(mk.tk, on)
      if on then
        if mk.x ~= x then   -- 位置只在航向变了时重设（原来每帧每个刻度都写一遍）
          mk.x = x
          mk.l.Position = UDim2.fromOffset(x, 0)
          mk.tk.Position = UDim2.fromOffset(x, 15)
        end
        setT(mk.l, CARD[hh] or tostring(hh))
        setC(mk.l, CARD[hh] and HUD or TXT)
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

    -- ⑥ 底下中间：已选武器、导引头
    if w and info.wid then
      selW.Text = T("wt.selW", T("aw." .. info.wid), T("air.k." .. (w.kind or "agm")))
      if w.kind == "aam" or (w.kind == "agm" and (w.cone or 0) > 0) then
        local sk = info.seek
        local stt
        if sk then stt = (sk.state == "lock") and "wt.seekLock" or ((sk.state == "acq") and "wt.seekTrack" or "wt.seekOn")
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

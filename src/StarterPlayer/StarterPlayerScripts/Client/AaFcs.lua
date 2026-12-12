--!native
--!optimize 2
-- Roblox全面大战场（客户端）——防空火控显示（用户 11-22：「高射炮加一个电子屏标记点位然后打」）
--   开防空车（Drive.lua：Cat = aa 的车、用炮的）、操作高炮工事（Gunner.lua：aaa）时每帧调 G.aaFcs(o)：
--   ① 雷达发现的每个目标：方框四角（离得越近框越大）、底下写型号和距离；屏幕外的在屏幕边上画个箭头指过去
--   ② 指定目标（锁定的、R 选中的，都没有就是准星附近 25° 里最近的）：框变琥珀色，算出提前量点（炮弹飞过去的时间里目标飞到哪、
--      炮弹往下掉多少都算上），画一个圈、从目标连一根线过去，写着弹丸飞行时间；准星压在圈上（2° 以内）圈变绿——这时开火就是按提前量打
--   ③ Q 雷达锁定 / 解锁：锁住以后炮塔自己跟着提前量点转（准星不用跟），框变红、写「锁定」
--   返回 { aimPt = 炮该指的点（锁定、或者准星压在圈上时；已经含弹道下坠，Drive 那边别再加）, locked, onTarget }
--
--   12-02（用户「雷达开机要有一个扫描图 圆形的雷达图 不同雷达的能力要有不一样的区别 去查战雷的资料」「防空车拦截机制还原战雷 拦截导弹这些」
--     「包括敌导弹要有标识」）——照战雷 wiki「SPAA radars and sensors」重做雷达：
--   · 雷达屏（左边一块圆屏，战雷的 PPI）：正北朝上，车在中间；四道距离环（量程 ÷ 4 一道）、每 30° 一道淡线；扫描线按这部雷达转一圈的时间
--     （GroundRadars per：猎豹 1 秒、铠甲 2 秒）转，**扫过去才发现 / 更新**——亮点停在扫到时的位置，一圈里慢慢变暗；扇区雷达（爱国者）
--     在车头左右来回扫；炮塔指向一根琥珀线；跟踪区（炮塔左右各 arc 度、跟踪距离以内）是一片暗扇面；P 换量程（全量程 / ½ / ¼）
--   · 目标：敌机红点（快的画成顺着飞的方向的一道）、敌方导弹 / 炸弹 / 火箭弹橙色小菱形（GroundRadars mun：雷达看得见弹药，截面小、
--     发现 / 锁定距离 × MUN_K）、有敌我识别的雷达把友机画成蓝点、下面一道横线（不能选、不能锁）；选中的两边两道竖线，锁定的套实心方框
--   · 发现：搜索雷达的作用距离、最近距离、俯仰覆盖（「360 × 15」：再高的扫不到）、视线（山挡着）、贴地（< 100 米）又径向速度低于速度门的滤掉
--   · R 选目标：在跟踪区里的雷达目标里轮着选；Q 锁定：锁选中的，没选就锁准星附近 4° 里第一个跟得住的（战雷：炮手视角按锁定键扫准星那里）——
--     锁得住要：跟踪距离里、离得够远（tmin）、在跟踪区里、视线没挡、不是贴地慢速；雷达关着有光电 / 红外跟踪的（eo）照样锁（不发射、敌方不告警）
--   · 锁着：跟踪点有误差——离跟踪距离上限越近锁定框越抖（战雷「lock-on scope shakes」）；目标贴地 100 米以下多路径把跟踪往地下拽
--     （提前量跟着偏低，太低了几秒就丢）；跟踪雷达分辨不开挨得很近的两个目标，会跳到另一个上（友机也会）；跟不住了先按记忆外推两秒
--     （方框漂着、闪），还是跟不住就丢锁；目标被打掉马上解锁
local Players = game:GetService("Players")
local UIS = game:GetService("UserInputService")
local RS = game:GetService("ReplicatedStorage")

local AaFcs = {}

function AaFcs.init(G)
  local me = Players.LocalPlayer
  local RGB = Color3.fromRGB
  local V = Vector3.new
  local UD2 = UDim2.new
  local TAU = math.pi * 2
  local function T(k, ...) return G.T and G.T(k, ...) or k end
  local function L(cn, en) return G.L(cn, en) end   -- 多语言（11-28）
  local AD = nil
  pcall(function() AD = require(RS:WaitForChild("AirDefs", 5)) end)
  local RCm = AD and AD.Rcs or nil   -- 雷达反射截面（Rcs.lua）
  local BAL = nil
  pcall(function() BAL = require(RS:WaitForChild("Ballistics", 5)) end)
  local balNow = nil   -- 这一帧选着的弹（Drive.lua 给的 o.bal：机炮的弹带照战雷以后，炮弹按真弹道飞——初速、空气阻力、重力）
  -- 地面防空车的雷达（用户 11-28 夜「然后 部分地面载具开雷达要会暴露自身位置」「然后地面载具也要有雷达探测能力和雷达图标哈」）：
  --   开着（0 开关；开着在发射，敌方飞行员的告警器看得到你）才发现得了；关着雷达：不标框、不算提前量，有光电跟踪的还能锁。
  --   没有雷达表的（高炮工事 Gunner.lua、没登记的车）照旧：射程里的都标、一直更新
  local GR = require(RS:WaitForChild("GroundRadars"))
  local LOW = GR.LOW * GR.M   -- 贴地多少格以下算在地杂波里

  local HOST, AMBER, LOCKC, GOOD, INK = RGB(255, 84, 70), RGB(255, 196, 60), RGB(255, 60, 60), RGB(110, 255, 140), RGB(230, 236, 232)
  local MUNC, FRIEND = RGB(255, 140, 40), RGB(120, 214, 130)   -- 12-04：友机绿（原来蓝；界面不用蓝：docs/style.md）
  -- 开镜（防空瞄准镜，12-02 用户「防空车开镜是这样的」+ 截图）：符号一律绿色细线、导引头小圈白色，框边不写字
  local SCOPE_G, SCOPE_D, SCOPE_W = RGB(70, 206, 98), RGB(62, 130, 80), RGB(240, 240, 236)
  local FONT, FONTB = Enum.Font.RobotoMono, Enum.Font.Roboto

  local gui = Instance.new("ScreenGui")
  gui.Name = "AaFcs"
  gui.ResetOnSpawn = false
  gui.IgnoreGuiInset = true
  gui.DisplayOrder = 4
  gui.Enabled = false
  gui.Parent = me:WaitForChild("PlayerGui")

  local function frame(parent, size, pos, col, tr, anchor)
    local f = Instance.new("Frame")
    f.Size, f.Position = size, pos or UD2()
    f.AnchorPoint = anchor or Vector2.new(0, 0)
    f.BackgroundColor3, f.BackgroundTransparency, f.BorderSizePixel = col or INK, tr or 0, 0
    f.Parent = parent
    return f
  end
  local function label(parent, size, pos, ts, col, anchor, font)
    local l = Instance.new("TextLabel")
    l.Size, l.Position = size, pos or UD2()
    l.AnchorPoint = anchor or Vector2.new(0, 0)
    l.BackgroundTransparency = 1
    l.TextSize, l.TextColor3, l.Font = ts or 12, col or INK, font or FONT
    l.TextStrokeTransparency, l.TextStrokeColor3 = 0.5, RGB(0, 0, 0)
    l.Text = ""
    l.Parent = parent
    return l
  end
  local function round(f)
    local c = Instance.new("UICorner")
    c.CornerRadius = UDim.new(0.5, 0)
    c.Parent = f
    return f
  end
  local function stroke(f, col, th)
    local s = Instance.new("UIStroke")
    s.Color, s.Thickness = col, th or 1.5
    s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
    s.Parent = f
    return s
  end
  local function angDiff(a, b)   -- a − b 落到 −π～π
    return (a - b + math.pi) % TAU - math.pi
  end
  local function bearingOf(q) return math.atan2(q.X, -q.Z) end   -- 方位（弧度）：0 正北（−Z）、顺时针为正（东 +X）

  local lockId, lastT, active   -- 锁定的那个、上一次调用的时间、开着没有（下面雷达开关、Q 锁定都看）
  ---------------------------------------------------------------- 目标框（四角）、屏幕边的箭头
  local boxes = {}
  local function box(i)
    local b = boxes[i]
    if b then return b end
    b = { f = frame(gui, UD2(0, 40, 0, 40), nil, INK, 1, Vector2.new(0.5, 0.5)), c = {} }
    b.f.Name = "AaBox"
    for _, k in ipairs({ { 0, 0 }, { 1, 0 }, { 0, 1 }, { 1, 1 } }) do
      table.insert(b.c, frame(b.f, UD2(0.3, 0, 0, 2), UD2(k[1], 0, k[2], 0), HOST, 0, Vector2.new(k[1], k[2])))
      table.insert(b.c, frame(b.f, UD2(0, 2, 0.3, 0), UD2(k[1], 0, k[2], 0), HOST, 0, Vector2.new(k[1], k[2])))
    end
    -- 敌方弹药（导弹 / 炸弹）：框中间一个小菱形（战雷来袭导弹的标识）
    b.dm = frame(b.f, UD2(0, 9, 0, 9), UD2(0.5, 0, 0.5, 0), MUNC, 0, Vector2.new(0.5, 0.5))
    b.dm.Rotation = 45
    b.dm.Visible = false
    b.t = label(b.f, UD2(0, 200, 0, 14), UD2(0.5, 0, 1, 4), 12, HOST, Vector2.new(0.5, 0))
    b.tag = label(b.f, UD2(0, 80, 0, 14), UD2(0.5, 0, 0, -4), 12, LOCKC, Vector2.new(0.5, 1), FONTB)
    -- 开镜时的样子（截图）：整个方框一圈细绿线；雷达看得见、还没锁的，框里一个小三角
    b.sq = stroke(b.f, SCOPE_G, 1)   -- 一像素：截图上的框是很细、很清楚的线
    b.sq.Enabled = false
    b.tri = {}
    for k = 1, 3 do
      local f = frame(b.f, UD2(0, 10, 0, 1.5), UD2(0.5, 0, 0.5, 0), SCOPE_G, 0, Vector2.new(0.5, 0.5))
      f.Visible = false
      b.tri[k] = f
    end
    boxes[i] = b
    return b
  end
  local function boxColor(b, col)
    if b.col == col then return end
    b.col = col
    for _, f in ipairs(b.c) do f.BackgroundColor3 = col end
    b.t.TextColor3 = col
    b.sq.Color = col
    for _, f in ipairs(b.tri) do f.BackgroundColor3 = col end
  end
  -- 开镜 / 不开镜换框的样子（变了才写）；tri：画不画小三角，px：框多大
  local function boxScope(b, scope, tri, px)
    if b.scope ~= scope then
      b.scope = scope
      b.sq.Enabled = scope
      for _, f in ipairs(b.c) do f.Visible = not scope end
      b.t.Visible = not scope
    end
    tri = scope and tri
    if b.triOn ~= tri or (tri and b.triPx ~= px) then
      b.triOn, b.triPx = tri, px
      local s = px * 0.42
      local h = s * 0.866
      local th = 1
      -- 底边、左边、右边（等边三角形，重心在框中心）
      local seg = { { 0, h / 3, s, 0 }, { -s / 4, -h / 6, s, -60 }, { s / 4, -h / 6, s, 60 } }
      for k, f in ipairs(b.tri) do
        f.Visible = tri
        if tri then
          local q = seg[k]
          f.Position = UD2(0.5, q[1], 0.5, q[2])
          f.Size = UD2(0, q[3], 0, th)
          f.Rotation = q[4]
        end
      end
    end
  end
  local arrows = {}
  local function arrow(i)
    local a = arrows[i]
    if a then return a end
    a = label(gui, UD2(0, 22, 0, 22), nil, 20, HOST, Vector2.new(0.5, 0.5), FONTB)
    a.Text = "▲"
    arrows[i] = a
    return a
  end

  ---------------------------------------------------------------- 提前量：圈、连线、飞行时间
  local lead = round(frame(gui, UD2(0, 20, 0, 20), nil, INK, 1, Vector2.new(0.5, 0.5)))
  local leadS = stroke(lead, AMBER, 2)
  local leadDot = round(frame(lead, UD2(0, 4, 0, 4), UD2(0.5, 0, 0.5, 0), AMBER, 0, Vector2.new(0.5, 0.5)))
  local leadLine = frame(gui, UD2(0, 10, 0, 1), nil, AMBER, 0.35, Vector2.new(0.5, 0.5))
  local leadT = label(gui, UD2(0, 120, 0, 14), nil, 12, AMBER, Vector2.new(0, 0.5))
  local status = label(gui, UD2(0, 520, 0, 16), UD2(0.5, 0, 0.5, 78), 13, INK, Vector2.new(0.5, 0), FONTB)
  status.Name = "AaStatus"

  ---------------------------------------------------------------- 雷达屏（12-02 重做：用户「aa车没有雷达画面 没有雷达开机关机这个机制」「这些文字非常尴尬雷达没有设计感」）
  -- 原来的扫描线、每 30° 的辐条、跟踪扇面都是锚点放在圆心、靠 Rotation 转——Roblox 的界面旋转绕的是元素自己的中心、不是锚点：
  --   真游戏里扫描线在上半圆里绕着半径的中点打转，根本不是从圆心扫出去，辐条乱成一团。现在每一道线都先把中点摆到
  --   「圆心 + 方向 × 半径中点」再转（绕自己的中心转就对了）
  -- 样子（荧光绿的仪表）：外面一圈表盘（每 5° 一格、10° 稍长、30° 最长；车头方向一个小菱形），屏里三道距离环（标公里）、
  --   正东西南北四个字、扫描线后面拖一片渐隐的余辉；炮塔指向一根琥珀线、跟踪区一片暗扇面。
  --   字只留：屏上面一行电源灯 + 状态（搜索 / 跟踪 / 自检 / 关机）+ 雷达型号 + 量程，屏下面一排按键帽；原来那几句长说明都不要了
  -- 开机（按 0）：表盘刻度顺时针一格格亮起来、距离环一道道点亮、屏中间 BIT 和进度，最后四成扫描线从慢转到全速——预热完才发现目标；
  --   关机：扫描线减速、变暗、停，屏中间 OFF
  local SC = {}   -- 雷达屏的界面元素（放一张表里：这个函数的局部变量快到 Luau 的上限）
  -- 开镜时的提前量：一个绿色小十字（12-02 用户「那个圆环不是提前量 是我的鼠标」：镜里的白色小圈是鼠标，提前量不能再是圈）
  SC.leadH = frame(lead, UD2(0, 13, 0, 1), UD2(0.5, 0, 0.5, 0), SCOPE_G, 0, Vector2.new(0.5, 0.5))
  SC.leadV = frame(lead, UD2(0, 1, 0, 13), UD2(0.5, 0, 0.5, 0), SCOPE_G, 0, Vector2.new(0.5, 0.5))
  SC.leadH.Visible, SC.leadV.Visible = false, false
  -- 地空导弹的大圈、小圈（12-02 用户「aa车的对空导弹也要有飞机的那种导弹的大环」，同飞机平显 WtFlight.lua 的 SeekerCone / SeekerHead）：
  --   选着地空导弹时，发射架指着的地方一个大圈（这种弹的视场：红外弹宽一点、指令制导窄一点），一个小圈是导引头 / 制导看着哪——
  --   没锁白色、在大圈正中；Q 锁上了都变红，小圈滑到锁着的那一架上。只是界面：锁定、发射照旧（Q 锁住才放得出去）
  SC.mslC = round(frame(gui, UD2(0, 200, 0, 200), UD2(0.5, 0, 0.5, 0), INK, 1, Vector2.new(0.5, 0.5)))
  SC.mslC.Name = "AaMslCone"
  SC.mslCS = stroke(SC.mslC, RGB(255, 255, 255), 1.5)
  SC.mslC.Visible = false
  SC.mslH = round(frame(gui, UD2(0, 26, 0, 26), UD2(0.5, 0, 0.5, 0), INK, 1, Vector2.new(0.5, 0.5)))
  SC.mslH.Name = "AaMslHead"
  SC.mslHS = stroke(SC.mslH, RGB(255, 255, 255), 1.6)
  SC.mslH.Visible = false
  local PR, BZ, CY = 100, 9, -36   -- 屏半径、表盘宽、圆心比屏幕正中高多少（像素）
  local X0 = 18 + BZ
  local PH, PH_D = RGB(110, 240, 150), RGB(46, 120, 74)   -- 荧光绿：亮、暗
  local OFFC = RGB(118, 128, 122)
  local function polar(b, r) return PR + math.sin(b) * r, PR - math.cos(b) * r end   -- 屏里方位 b（弧度，0 正北、顺时针）、离圆心 r 的点
  -- 一道从半径 r0 到 r1 的线：中点摆好再转
  local function seg(f, b, r0, r1)
    local mx, my = polar(b, (r0 + r1) * 0.5)
    f.Position = UD2(0, mx, 0, my)
    f.Size = UD2(0, f.Size.X.Offset, 0, math.max(1, r1 - r0))
    f.Rotation = math.deg(b)
  end
  local function line(parent, col, tr, w, z)
    local f = frame(parent, UD2(0, w or 1, 0, 1), nil, col, tr or 0, Vector2.new(0.5, 0.5))
    f.ZIndex = z or 1
    return f
  end
  local function fade(f, mid, inner)   -- 线上的渐变：外端实、往圆心淡（转了以后外端还是外端）
    local g = Instance.new("UIGradient")
    g.Rotation = 90
    g.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0), NumberSequenceKeypoint.new(0.7, mid), NumberSequenceKeypoint.new(1, inner) })
    g.Parent = f
  end
  -- 表盘
  SC.bez = round(frame(gui, UD2(0, (PR + BZ) * 2, 0, (PR + BZ) * 2), UD2(0, X0 - BZ, 0.5, CY - PR - BZ), RGB(13, 18, 16), 0.06))
  SC.bez.Name = "AaBezel"
  stroke(SC.bez, RGB(62, 82, 72), 1)
  SC.ticks = {}
  for k = 0, 71 do
    local deg = k * 5
    local major, mid = deg % 30 == 0, deg % 10 == 0
    local len = major and 7 or (mid and 4 or 2)
    local f = line(SC.bez, PH_D, 0, major and 2 or 1, 2)
    local rr = PR + BZ - 1.5 - len / 2
    local b = math.rad(deg)
    f.Position = UD2(0, PR + BZ + math.sin(b) * rr, 0, PR + BZ - math.cos(b) * rr)
    f.Size = UD2(0, major and 2 or 1, 0, len)
    f.Rotation = deg
    SC.ticks[k + 1] = { f = f, tr = major and 0.15 or (mid and 0.4 or 0.6) }
  end
  SC.hull = frame(SC.bez, UD2(0, 7, 0, 7), nil, RGB(222, 228, 230), 0, Vector2.new(0.5, 0.5))   -- 车头方向
  SC.hull.Name = "AaHull"
  SC.hull.Rotation = 45
  SC.hull.ZIndex = 3
  -- 屏
  local ppi = round(frame(gui, UD2(0, PR * 2, 0, PR * 2), UD2(0, X0, 0.5, CY - PR), RGB(3, 11, 7), 0.1))
  ppi.Name = "AaRadar"
  ppi.ZIndex = 2
  SC.edge = stroke(ppi, PH_D, 1)
  SC.rings, SC.ringT = {}, {}
  for i = 1, 3 do
    local r = PR * i / 4
    local c = round(frame(ppi, UD2(0, r * 2, 0, r * 2), UD2(0, PR, 0, PR), INK, 1, Vector2.new(0.5, 0.5)))
    SC.rings[i] = stroke(c, PH_D, 1)
    local x, y = polar(math.rad(135), r)
    local t = label(ppi, UD2(0, 34, 0, 10), UD2(0, x + 3, 0, y), 9, PH_D, Vector2.new(0, 0.5), FONT)
    t.TextXAlignment = Enum.TextXAlignment.Left
    t.TextStrokeTransparency = 1
    t.ZIndex = 2
    SC.ringT[i] = t
  end
  for k = 0, 11 do   -- 每 30° 一道淡线（正东西南北稍亮）
    seg(line(ppi, PH_D, (k % 3 == 0) and 0.7 or 0.86, 1, 1), math.rad(k * 30), PR * 0.06, PR - 1)
  end
  for i, s in ipairs({ "N", "E", "S", "W" }) do
    local x, y = polar(math.rad((i - 1) * 90), PR - 11)
    local t = label(ppi, UD2(0, 14, 0, 12), UD2(0, x, 0, y), 10, (i == 1) and PH or PH_D, Vector2.new(0.5, 0.5), FONTB)
    t.TextXAlignment = Enum.TextXAlignment.Center
    t.TextStrokeTransparency = 1
    t.Text = s
    t.ZIndex = 2
  end
  -- 跟踪区：一片暗扇面 + 两条边
  SC.fan = {}
  for i = 1, 36 do
    local f = line(ppi, RGB(40, 140, 80), 0.8, 3, 1)
    fade(f, 0.5, 1)
    f.Visible = false
    SC.fan[i] = f
  end
  SC.fanL, SC.fanR = line(ppi, PH, 0.5, 1, 2), line(ppi, PH, 0.5, 1, 2)
  SC.fanL.Visible, SC.fanR.Visible = false, false
  SC.fanKey = ""
  -- 扫描线 + 后面渐隐的余辉（22 道，拖 40°）
  SC.trail, SC.trT = {}, {}
  for i = 1, 22 do
    local f = line(ppi, PH, 1, 4, 3)
    fade(f, 0.45, 1)
    SC.trail[i] = f
    SC.trT[i] = 0.58 + 0.4 * (i / 22) ^ 0.8
  end
  SC.sweep = line(ppi, RGB(175, 255, 200), 0.02, 2, 4)
  fade(SC.sweep, 0.25, 0.85)
  SC.sweep.Name = "AaSweep"
  SC.gun = line(ppi, AMBER, 0.12, 2, 5)
  SC.gun.Name = "AaGun"
  round(frame(ppi, UD2(0, 6, 0, 6), UD2(0, PR, 0, PR), RGB(222, 228, 230), 0, Vector2.new(0.5, 0.5))).ZIndex = 6   -- 自己
  -- 屏中间的大字：关机 OFF、开机 BIT 和进度、只有测距雷达 RNG
  SC.mid = label(ppi, UD2(0, 140, 0, 22), UD2(0, PR, 0, PR - 40), 18, OFFC, Vector2.new(0.5, 0.5), FONT)   -- 上半屏：别压着圆心、炮塔那根线
  SC.mid.Name = "AaRadarOff"
  SC.mid.TextXAlignment = Enum.TextXAlignment.Center
  SC.mid.TextStrokeTransparency = 0.35
  SC.mid.ZIndex = 8
  SC.sub = label(ppi, UD2(0, 170, 0, 14), UD2(0, PR, 0, PR - 22), 11, OFFC, Vector2.new(0.5, 0.5), FONTB)
  SC.sub.TextXAlignment = Enum.TextXAlignment.Center
  SC.sub.ZIndex = 8
  -- 目标：敌机红点（带一圈光晕）、弹药橙色小菱形、友机青色空心圈；选中的两边两道竖线、锁定的套方框
  local dots, dotCorner, dotGlow = {}, {}, {}
  local function dot(i)
    local d = dots[i]
    if d then return d end
    d = frame(ppi, UD2(0, 6, 0, 6), nil, HOST, 0, Vector2.new(0.5, 0.5))
    d.Name = "AaBlip"
    d.ZIndex = 6
    local c = Instance.new("UICorner")   -- 圆点的圆角、光晕单独记着（Roblox 的实例上不能挂自己的字段）
    c.CornerRadius = UDim.new(0.5, 0)
    c.Parent = d
    dots[i], dotCorner[i], dotGlow[i] = d, c, stroke(d, HOST, 2)
    return d
  end
  SC.selL = frame(ppi, UD2(0, 2, 0, 12), nil, AMBER, 0, Vector2.new(0.5, 0.5))
  SC.selR = frame(ppi, UD2(0, 2, 0, 12), nil, AMBER, 0, Vector2.new(0.5, 0.5))
  SC.lock = frame(ppi, UD2(0, 14, 0, 14), nil, INK, 1, Vector2.new(0.5, 0.5))
  SC.lock.Name = "AaLockSq"
  stroke(SC.lock, LOCKC, 2)
  for _, f in ipairs({ SC.selL, SC.selR, SC.lock }) do f.ZIndex = 7 end
  -- 屏上面一行：电源灯、状态、雷达型号、量程
  SC.hdr = frame(gui, UD2(0, (PR + BZ) * 2, 0, 16), UD2(0, X0 - BZ, 0.5, CY - PR - BZ - 21), INK, 1)
  SC.hdr.Name = "AaRadarHdr"
  SC.led = round(frame(SC.hdr, UD2(0, 8, 0, 8), UD2(0, 3, 0.5, 0), OFFC, 0, Vector2.new(0, 0.5)))
  SC.ledGlow = stroke(SC.led, OFFC, 3)
  SC.state = label(SC.hdr, UD2(0, 50, 1, 0), UD2(0, 17, 0, 0), 13, PH, nil, FONTB)
  SC.state.Name = "AaRadarIcon"
  SC.state.TextXAlignment = Enum.TextXAlignment.Left
  SC.name = label(SC.hdr, UD2(1, -136, 1, 0), UD2(0, 66, 0, 1), 11, PH_D, nil, FONT)
  SC.name.Name = "AaRadarName"
  SC.name.TextXAlignment = Enum.TextXAlignment.Left
  SC.name.TextTruncate = Enum.TextTruncate.AtEnd
  SC.scale = label(SC.hdr, UD2(0, 66, 1, 0), UD2(1, -2, 0, 1), 11, PH, Vector2.new(1, 0), FONT)
  SC.scale.TextXAlignment = Enum.TextXAlignment.Right
  -- 屏下面一排按键帽
  SC.keys = frame(gui, UD2(0, (PR + BZ) * 2 + 60, 0, 16), UD2(0, X0 - BZ, 0.5, CY + PR + BZ + 7), INK, 1)
  SC.keys.Name = "AaKeys"
  SC.keyItems, SC.keySet = {}, nil
  SC.keys.Visible = false   -- 12-02 用户「很多文字很出戏 去掉」：雷达屏下面那排按键帽不显示
  local function keycaps(set)   -- set：{ { 键, 字 }, … }；条数变了才重摆（有雷达四个、没雷达一个）
    if #set == SC.keySet then return end
    SC.keySet = #set
    local x = 0
    for i, k in ipairs(set) do
      local it = SC.keyItems[i]
      if not it then
        local cap = frame(SC.keys, UD2(0, 15, 0, 15), nil, RGB(20, 27, 24), 0.1, Vector2.new(0, 0.5))
        local cc = Instance.new("UICorner")
        cc.CornerRadius = UDim.new(0, 3)
        cc.Parent = cap
        stroke(cap, RGB(92, 112, 102), 1)
        local kt = label(cap, UD2(1, 0, 1, 0), nil, 10, INK, nil, FONT)
        kt.TextXAlignment = Enum.TextXAlignment.Center
        kt.TextStrokeTransparency = 1
        local lt = label(SC.keys, UD2(0, 60, 1, 0), nil, 11, RGB(150, 166, 157), Vector2.new(0, 0.5), FONTB)
        lt.TextXAlignment = Enum.TextXAlignment.Left
        lt.TextStrokeTransparency = 0.75
        it = { cap = cap, k = kt, t = lt }
        SC.keyItems[i] = it
      end
      it.k.Text, it.t.Text = k[1], k[2]
      it.cap.Position = UD2(0, x, 0.5, 0)
      local w = 11 * (utf8.len(k[2]) or #k[2]) + 2
      it.t.Position, it.t.Size = UD2(0, x + 19, 0.5, 0), UD2(0, w, 1, 0)
      it.cap.Visible, it.t.Visible = true, true
      x += 19 + w + 10
    end
    for i = #set + 1, #SC.keyItems do SC.keyItems[i].cap.Visible, SC.keyItems[i].t.Visible = false, false end
  end

  local rad = { vid = nil, em = nil, want = nil, wantT = 0, los = {}, blip = {}, sweepB = 0, secPh = 0, scale = 1,
    selId = nil, mem = nil, jumpAcc = 0, lowT = 0, lastP = nil, lastV = nil, pingT = 0, why = nil,
    pw = "off", boot = 0, spin = 0, downT = -10, upEm = nil, dir = 1 }
  local function radarOf(o) return o.vid and GR.of(o.vid) or nil end
  -- 电源：off 关 / boot 开机自检、预热（进度 0～1）/ on 开着（没有雷达表的车：none）。服务器写的车模属性：RadarOn（false = 关；
  --   预热完才写 true）、RadarBoot（正在预热：要几秒）。进度客户端自己从按下开机（或第一次看到 RadarBoot）那一刻计时——
  --   不用服务器时间（两边时钟对不上），开好没开好以服务器写的 RadarOn 为准；刚按了 0、属性还没回来：先按自己按的显示
  local function power(o, rd)
    if not rd then return "none", 1 end
    local em = o.em
    local pend = rad.want ~= nil and os.clock() - rad.wantT < 1.5
    if pend and rad.want == false then rad.bootT0 = nil return "off", 0 end
    local booting = em ~= nil and type(em:GetAttribute("RadarBoot")) == "number"
    if booting or (pend and rad.want == true and not (em and em:GetAttribute("RadarOn") == true)) then
      if not rad.bootT0 then rad.bootT0 = os.clock() end
      return "boot", math.clamp((os.clock() - rad.bootT0) / (rd.boot or 3), 0, 0.99)
    end
    rad.bootT0 = nil
    return GR.on(em) and "on" or "off", 1
  end
  local losP = RaycastParams.new()
  losP.FilterType = Enum.RaycastFilterType.Include
  losP.FilterDescendantsInstances = { workspace.Terrain }
  -- 视线（山、地形挡着看不到）：一个目标 0.2 秒算一次
  local function losOk(id, a, b)
    local c = rad.los[id]
    local t = os.clock()
    if c and t - c.t < 0.2 then return c.ok end
    local dv = b - a
    local hit = workspace:Raycast(a + V(0, 2, 0), dv, losP)
    local ok = (hit == nil) or ((hit.Position - a).Magnitude > dv.Magnitude - 30)
    rad.los[id] = { t = t, ok = ok }
    return ok
  end
  local function recent() return active and os.clock() - lastT <= 0.3 end
  G.aaFcsActive = function() return recent() end   -- Drive.lua：火控开着时 R / Q 不再是激光测距 / 换弹种
  -- 开机 / 关机的声音（SoundLib：radarUp 伺服电机接合、天线转起来；radarDown 减速断电）；没载上就一下 uiClick
  local function powerSnd(on)
    local Ls = G.realCut and G.realCut(on and "radarUp" or "radarDown", 1, 1)
    if Ls and G.sfx then pcall(G.sfx, { Ls }, nil, { must = true })
    elseif G.sfx then pcall(G.sfx, "uiClick") end
  end
  local function setPower(v)
    rad.want, rad.wantT = v, os.clock()
    rad.bootT0 = v and os.clock() or nil   -- 开机：自检、预热从现在算
    if not v then rad.downT = os.clock() end
    if G.R and G.R.Act then pcall(function() G.R.Act:FireServer("gRadar", v) end) end
    powerSnd(v)
  end
  -- 雷达电源：0（用户 11-29「不要用到alt建」：原来 Alt+R；同飞机的雷达开关）——关着按：开机（自检、预热）；开着 / 预热到一半按：关机
  UIS.InputBegan:Connect(function(io, gp)
    if gp or io.KeyCode ~= Enum.KeyCode.Zero then return end
    if not recent() or not rad.vid or not GR.of(rad.vid) then return end
    setPower(rad.pw == "off")
  end)
  G.aaRadarSet = function(v) setPower(v) end   -- 测试用（同按 0）
  G.aaRadarPower = function() return rad.pw, rad.boot end   -- 测试用

  ---------------------------------------------------------------- 目标：飞机（每架按位置差估速度）、敌方弹药
  local track = {}
  lockId, lastT, active = nil, 0, false
  local cur = nil   -- 这一帧的指定目标
  local list = {}   -- 这一帧的全部目标
  local MUN_NAME = { missile = { "导弹", "MISSILE" }, bomb = { "炸弹", "BOMB" }, rocket = { "火箭弹", "ROCKET" } }
  local function collect(side)
    local out = {}
    local now = os.clock()
    local ents = workspace:FindFirstChild("Ents")
    if ents then
      for _, m in ipairs(ents:GetChildren()) do
        if m:GetAttribute("Kind") == "air" and (m:GetAttribute("Hp") or 1) > 0 then
          local r = m:FindFirstChild("Root")
          if r then
            local id = m:GetAttribute("EntId") or m.Name
            local p = r.Position
            local tr = track[id]
            if not tr then
              tr = {}
              track[id] = tr
            end
            -- 速度：只在服务器真挪了它时按两次挪之间的时间算、按时间平滑（View.lua G.velTrack；原来每帧差分 × 0.3，锁定圈一跳一跳）
            if G.velTrack then G.velTrack(tr, p, now, 1500)
            else tr.p, tr.t, tr.v = p, now, tr.v or V() end
            tr.seen = now
            table.insert(out, { id = id, m = m, p = p, v = tr.v or V(), model = m:GetAttribute("Model"), friend = m:GetAttribute("Team") == side })
          end
        end
      end
    end
    -- 敌方的导弹、炸弹、火箭弹（Fx.lua 画着的弹：开炮时服务器带了是哪一队的 tm）
    for sid, s in pairs(G.flyingShots or {}) do
      if MUN_NAME[s.kind] and s.tm ~= nil and s.tm ~= side and s.p then
        table.insert(out, { id = "s" .. tostring(sid), p = s.p, v = s.v or V(), mun = s.kind, w = s.w, friend = false })
      end
    end
    for id, tr in pairs(track) do if now - (tr.seen or 0) > 2 then track[id] = nil end end
    return out
  end
  -- 炮弹从 o 以速度 s 打出去、重力 g（向下）：打中速度 v 的目标该瞄哪（含下坠的抬高），飞行时间
  local function intercept(o, p, v, s, g)
    local a = balNow
    if a and BAL and (a.k or 0) > 0 and (a.v0 or 0) > 0 then
      -- 真弹道（12-04：服务器按这种弹的初速、阻力打出去，提前量也要按它算）：到那么远要飞多久、掉多少照 Ballistics.flight
      local t = (p - o).Magnitude / (a.v0 * BAL.S)
      for _ = 1, 5 do t = BAL.flight(a, math.min(((p + v * t) - o).Magnitude / BAL.S, 9000)) end
      local hit = p + v * t
      local _, drop = BAL.flight(a, math.min((hit - o).Magnitude / BAL.S, 9000))
      return hit, hit + V(0, drop * BAL.S, 0), t
    end
    local t = (p - o).Magnitude / s
    for _ = 1, 4 do t = ((p + v * t) - o).Magnitude / s end
    local hit = p + v * t
    return hit, hit + V(0, 0.5 * g * t * t, 0), t
  end
  local function typeName(t)
    if t.mun then
      local nm = MUN_NAME[t.mun]
      local wn = t.w and T("aw." .. t.w)
      if not wn or wn == "aw." .. tostring(t.w) then wn = t.w and string.upper(t.w) or "" end
      return L(nm[1], nm[2]) .. " " .. wn
    end
    local model = t.model
    local d = AD and AD.get and model and AD.get(model)
    local nm = model and T("veh." .. model) or nil
    if not nm or nm == "veh." .. tostring(model) then nm = (d and d.kind == "heli") and L("直升机", "HELO") or L("飞机", "AIR") end
    return nm
  end
  local function find(id)
    if not id then return nil end
    for _, t in ipairs(list) do if t.id == id then return t end end
    return nil
  end

  ---------------------------------------------------------------- 发现 / 跟踪的条件
  local ctx = { o = nil, rd = nil, rOn = false, turB = 0, hullB = 0 }
  -- 搜索雷达这一扫看不看得见（距离、最近、俯仰覆盖、贴地慢速、视线）
  local function searchOk(t)
    local rd = ctx.rd
    local reach = rd.range * (t.mun and GR.MUN_K or (t.rkS or 1))
    if t.dist > reach or t.dist < rd.smin then return false end
    if t.elev > rd.el or t.elev < -10 then return false end
    if rd.sec and math.abs(angDiff(t.bear, ctx.hullB)) > math.rad(rd.sec) then return false end
    if t.agl < LOW and t.vr < rd.vmin then return false end
    return losOk(t.id, ctx.o.origin, t.p)
  end
  -- 跟踪雷达（或光电）锁不锁得住：返回 ok、为什么不行
  local function trackOk(t)
    local rd = ctx.rd
    -- 没有雷达表的（光学瞄准、红外弹）：射程的 1.6 倍以内锁得住；最多 12000 格（12-02 地空弹射程放大以后，箭-1 不至于光学锁到七公里）
    if not rd then return t.dist <= math.min((ctx.o.range or 2000) * 1.6, 12000), "range" end
    local eoOnly = not ctx.rOn
    if eoOnly and not rd.eo then return false, "off" end
    local reach = (eoOnly and rd.eo or rd.track) * (t.mun and GR.MUN_K or (eoOnly and 1 or (t.rkT or 1)))   -- 光电跟踪不看 RCS
    if t.dist > reach then return false, "range" end
    if t.dist < rd.tmin then return false, "min" end
    if rd.arc < 180 and math.abs(angDiff(t.bear, ctx.turB)) > math.rad(rd.arc) then return false, "arc" end
    if not eoOnly and t.agl < LOW and t.vr < rd.vmin then return false, "clutter" end
    if not losOk(t.id, ctx.o.origin, t.p) then return false, "los" end
    return true
  end
  local WHY = {   -- 锁不上 / 丢了的原因（弹一下的短提示；12-02 用户「这些文字非常尴尬」：原来一整句）
    off = { "雷达未开机", "Radar off" },
    range = { "超出跟踪距离", "Out of tracking range" },
    min = { "距离太近", "Too close" },
    arc = { "不在跟踪区", "Outside tracking zone" },
    clutter = { "地杂波", "Ground clutter" },
    los = { "地形遮挡", "Terrain masked" },
    multipath = { "多路径", "Multipath" },
    none = { "无可锁定目标", "No lockable target" },
  }
  local function why(k) local w = WHY[k] or WHY.none return L(w[1], w[2]) end
  -- 能不能选 / 锁这个（友机：有敌我识别的不行）
  local function pickable(t) return not (t.friend and ctx.rd and ctx.rd.iff) end
  -- 在跟踪区里（选目标只在这里面轮）
  local function inZone(t)
    local rd = ctx.rd
    if not rd then return true end
    local reach = (ctx.rOn and rd.track or (rd.eo or 0)) * (t.mun and GR.MUN_K or (ctx.rOn and (t.rkT or 1) or 1))
    if t.dist > reach then return false end
    return rd.arc >= 180 or math.abs(angDiff(t.bear, ctx.turB)) <= math.rad(rd.arc)
  end
  local function fresh(t)
    if not ctx.rd then return true end   -- 没有雷达表：一直看得到
    local b = rad.blip[t.id]
    return b ~= nil and os.clock() - b.t <= ctx.rd.per * 1.3 + 0.3
  end

  local function lockTarget(t)
    lockId = t.id
    rad.mem, rad.jumpAcc, rad.lowT = nil, 0, 0
    rad.lastP, rad.lastV = t.p, t.v
    if G.sfx then pcall(G.sfx, "uiClick") end
  end
  -- Q：锁定 / 解锁
  local function doLock()
    if lockId then
      lockId, rad.mem = nil, nil
      if G.sfx then pcall(G.sfx, "uiClick") end
      return
    end
    local rd = ctx.rd
    if rd and not ctx.rOn and not rd.eo then
      if G.toast then G.toast(why("off"), "info") end
      return
    end
    -- 选中的（R）优先
    local sel = find(rad.selId)
    if sel and pickable(sel) then
      local ok, w = trackOk(sel)
      if ok then lockTarget(sel) return end
      if G.toast then G.toast(why(w), "info") end
      return
    end
    -- 准星附近 4° 里第一个跟得住的（炮手视角按锁定键：跟踪雷达扫准星那里）
    local look = ctx.look
    local best, bestA, w0 = nil, math.rad(4), nil
    for _, t in ipairs(list) do
      if pickable(t) then
        local a = math.acos(math.clamp((t.p - ctx.o.origin).Unit:Dot(look), -1, 1))
        if a < bestA then
          local ok, w = trackOk(t)
          if ok then best, bestA = t, a else w0 = w0 or w end
        end
      end
    end
    if best then lockTarget(best) return end
    -- 退一步：没对准，但准星 25° 里有指定的目标（老规矩：准星附近最近的那架）
    if cur and pickable(cur) then
      local ok, w = trackOk(cur)
      if ok then lockTarget(cur) return end
      w0 = w0 or w
    end
    if G.toast then G.toast(why(w0 or "none"), "info") end
  end
  -- R：在跟踪区里的雷达目标里轮着选（从炮塔左边往右）
  local function doSelect()
    local cands = {}
    for _, t in ipairs(list) do
      if t.dist and pickable(t) and fresh(t) and inZone(t) then table.insert(cands, t) end
    end
    if #cands == 0 then
      rad.selId = nil
      if G.toast then G.toast(L("跟踪区内无目标", "No target in zone"), "info") end
      return
    end
    table.sort(cands, function(a, b) return angDiff(a.bear, ctx.turB) < angDiff(b.bear, ctx.turB) end)
    local nxt = cands[1]
    for i, t in ipairs(cands) do
      if t.id == rad.selId then nxt = cands[i % #cands + 1] break end
    end
    rad.selId = nxt.id
    if G.sfx then pcall(G.sfx, "uiClick") end
  end
  UIS.InputBegan:Connect(function(io, gp)
    if gp or not recent() then return end
    local k = io.KeyCode
    if k == Enum.KeyCode.Q then doLock()
    elseif k == Enum.KeyCode.R and ctx.rd then doSelect()
    elseif k == Enum.KeyCode.P and ctx.rd then   -- 量程：全量程 → ½ → ¼
      rad.scale = (rad.scale >= 4) and 1 or rad.scale * 2
      if G.sfx then pcall(G.sfx, "uiClick") end
    end
  end)
  G.aaRadarSelect, G.aaRadarLock = doSelect, doLock   -- 测试用（同按 R / Q）
  G.aaRadarDbg = function() return { sweepB = rad.sweepB, blip = rad.blip, list = list } end   -- 测试用
  G.aaRadarTrackOk = function(id)   -- 测试用：这一个现在锁不锁得住、为什么
    local t = find(id)
    if not t then return false, "gone" end
    return trackOk(t)
  end

  function G.aaFcsHide()
    if gui.Enabled then gui.Enabled = false end
    active = false
    lockId, rad.selId, rad.mem = nil, nil, nil
    cur = nil
  end
  G.aaFcsState = function() return { lockId = lockId, target = cur, active = active, selId = rad.selId, mem = rad.mem ~= nil, scale = rad.scale } end   -- 测试用

  -- o = { origin（炮口 / 炮耳轴，世界坐标）, speed（弹速，格 / 秒）, g（弹道重力，格 / 秒²）, range（格）, look（准星方向）, side, hullYaw（车头方位，弧度）, gunYaw（炮指的方位，弧度）, vid, em,
  --       msl（选着的地空导弹的编号：画大圈小圈）, gunDir（炮 / 发射架指的方向） }
  function G.aaFcs(o)
    local cam = workspace.CurrentCamera
    if not cam then return {} end
    local tnow = os.clock()
    local dt = math.clamp(tnow - (lastT or tnow), 0, 0.25)
    active, lastT = true, tnow
    gui.Enabled = true
    local vp = cam.ViewportSize
    list = collect(o.side)
    balNow = o.bal
    local look = o.look or cam.CFrame.LookVector
    -- 雷达：这辆车有没有、电源（关 / 自检预热 / 开着）
    local rd = radarOf(o)
    rad.vid, rad.em = o.vid, o.em
    -- 刚坐进这辆车（出车时 RadarOn 没写 = 默认开着）：先要一次开机，屏上走一遍自检、预热
    if rd and o.em and rad.upEm ~= o.em then
      rad.upEm = o.em
      if o.em:GetAttribute("RadarOn") == nil and o.em:GetAttribute("RadarBoot") == nil then setPower(true) end
    end
    local pw, boot = power(o, rd)
    if pw ~= rad.pw then
      if rad.pw == "on" and pw == "off" then rad.downT = tnow end
      if pw == "on" and rad.pw == "boot" and G.sfx then pcall(G.sfx, "uiClick") end   -- 预热完：继电器咔一下
      rad.pw = pw
    end
    rad.boot = boot
    local rOn = pw == "on"
    if rad.want ~= nil and ((rad.want and o.em and o.em:GetAttribute("RadarOn") == true) or (not rad.want and not GR.on(o.em))) then rad.want = nil end
    local hullB, turB = -(o.hullYaw or 0), -(o.gunYaw or o.hullYaw or 0)   -- 车头、炮塔的方位（hullYaw / gunYaw 是 atan2(−x, −z)）
    ctx.o, ctx.rd, ctx.rOn, ctx.turB, ctx.hullB, ctx.look = o, rd, rOn, turB, hullB, look
    local Map = G.Map
    for _, t in ipairs(list) do
      local q = t.p - o.origin
      t.dist = q.Magnitude
      t.bear = bearingOf(q)
      t.elev = (t.dist > 1) and math.deg(math.asin(math.clamp(q.Y / t.dist, -1, 1))) or 0
      t.agl = (Map and Map.height) and (t.p.Y - math.max(Map.height(t.p.X, t.p.Z), 0)) or 999
      t.vr = (t.dist > 1) and math.abs(t.v:Dot(q / t.dist)) or 0
      t.inRange = t.dist < o.range
      -- RCS（12-08 用户「挂导弹要能影响隐身 你把rcs做的细节一点」，Rcs.lua）：从这辆车看这架飞机这一刻的 σ——外形、方位（含从下往上看）、
      --   还挂着的外挂、空挂架、弹舱门、起落架、损伤；搜索 / 跟踪雷达各按自己的波段（GroundRadars band / tband：S、L 波段的搜索雷达看隐身机大几倍）。
      --   量程乘 (σ / 5 m²)^(1/4)（表里的公里数是对 5 m² 的战斗机）；导弹、炸弹照旧按 GR.MUN_K
      t.rkS, t.rkT = 1, 1
      if not t.mun and t.m and RCm and rd then
        local r = t.m:FindFirstChild("Root")
        if r then
          t.rkS = RCm.rangeK(RCm.emAt(t.m, r.CFrame, o.origin, rd.band, AD))
          t.rkT = (rd.tband == rd.band) and t.rkS or RCm.rangeK(RCm.emAt(t.m, r.CFrame, o.origin, rd.tband, AD))
        end
      end
    end
    -- 扫描线：开着全速（转一圈 per 秒；扇区雷达在车头左右来回扫）；预热最后四成从慢转到全速；关机后 0.8 秒减速停下。
    --   只有开着的时候，这一帧扫过的方位里看得见的目标才更新亮点
    local down = math.clamp((tnow - rad.downT) / 0.8, 0, 1)
    local spin = 0
    if rd and rd.search then
      if pw == "on" then spin = 1
      elseif pw == "boot" then spin = math.clamp((boot - 0.6) / 0.4, 0, 1) ^ 2
      elseif down < 1 then spin = (1 - down) ^ 2 end
    end
    rad.spin = spin
    local scopeOn = rd ~= nil and rOn and rd.search
    -- 扫描线就是车上那副天线（View.lua G.radarBeam：同一份相位、同一个转速、顺时针；12-02「雷达图的转速和游戏里aa车的雷达对不上
    --   方向也对不上」）：这边把这一帧的转速几成推过去（预热、关机时天线跟屏上一起慢下来）
    local b1, ph = nil, nil
    if rd and rd.search and o.em and G.radarBeam then
      local bb, _, p = G.radarBeam(o.em, hullB, spin)
      b1, ph = bb % TAU, p
      if rad.sweepEm ~= o.em then rad.sweepEm, rad.sweepB = o.em, b1 end   -- 刚坐进来：从天线现在的方位起，不算一大片扫过
    end
    if spin > 0 then
      local b0 = rad.sweepB
      local swept
      if rd.sec then
        if not b1 then   -- （没有 View 的时候：照原来自己走）
          rad.secPh += dt / rd.per * spin
          ph = rad.secPh
          local u0 = ph % 2
          local f0 = (u0 < 1) and u0 or (2 - u0)
          b1 = hullB + math.rad(rd.sec) * (2 * f0 - 1)
        end
        local u = ph % 2
        rad.dir = (u < 1) and 1 or -1
        local r0, r1 = angDiff(b0, hullB), angDiff(b1, hullB)
        local lo, hi = math.min(r0, r1) - 0.03, math.max(r0, r1) + 0.03
        swept = function(t) local r = angDiff(t.bear, hullB) return r >= lo and r <= hi end
        rad.sweepB = b1
      else
        b1 = b1 or ((b0 + dt * TAU / rd.per * spin) % TAU)
        local db = (b1 - b0) % TAU
        if db > math.pi then db = 0 end   -- （卡了一下、相位往回跳：这一帧不算扫过）
        swept = function(t) return (t.bear - b0) % TAU <= db end
        rad.sweepB = b1
        rad.dir = 1
      end
      if scopeOn then
        local minGap = rd.per * 0.4   -- 一圈只更新一次（扇区雷达来回扫的两头不连着更新两次）
        for _, t in ipairs(list) do
          local b = rad.blip[t.id]
          if swept(t) and not (b and tnow - b.t < minGap) and searchOk(t) then rad.blip[t.id] = { t = tnow, p = t.p, v = t.v } end
        end
      end
    elseif b1 then
      rad.sweepB = b1   -- 停着：扫描线停在天线停下的方位
    end
    for id, b in pairs(rad.blip) do if tnow - b.t > 8 then rad.blip[id] = nil end end
    for _, t in ipairs(list) do t.det = (rd == nil) or (rOn and fresh(t)) end
    if rad.selId then   -- 选中的过时了 / 出了跟踪区：不选了
      local s = find(rad.selId)
      if not s or not (s.det and inZone(s)) then rad.selId = nil end
    end
    -- 锁着的：跟得住就更新跟踪点（带误差），跟不住先按记忆外推两秒，还是不行就丢；目标没了马上解锁
    local locked, lockP, lockV = nil, nil, nil
    if lockId then
      local t = find(lockId)
      if not t then
        lockId, rad.mem = nil, nil
      else
        local ok, w = trackOk(t)
        if ok and not t.mun and t.agl < LOW * 0.25 then   -- 贴地太低：多路径几秒就把跟踪拽进地里
          rad.lowT += dt
          if rad.lowT > 2.5 then ok, w = false, "multipath" end
        else
          rad.lowT = 0
        end
        if ok then
          rad.mem = nil
          -- 误差：离跟踪距离上限越近越抖；贴地 100 米以下多路径往下拽
          local reach = (rd and (rOn and rd.track or rd.eo) or (o.range * 1.6)) * (t.mun and GR.MUN_K or 1)
          local ph = (string.byte(tostring(t.id), -1) or 7) * 0.37
          local amp = 0.0015 * t.dist * (1 + 4 * (t.dist / math.max(reach, 1)) ^ 4)
          local jit = V(math.sin(tnow * 1.7 + ph), 0.6 * math.sin(tnow * 2.3 + ph * 1.3), math.sin(tnow * 1.9 + ph * 0.7)) * (amp * 0.6)
          local down = 0
          if rd and not t.mun and t.agl < LOW then down = (1 - t.agl / LOW) * t.agl * (0.55 + 0.35 * math.sin(tnow * 2.1 + ph)) end
          lockP, lockV = t.p + jit - V(0, down, 0), t.v
          rad.lastP, rad.lastV = lockP, lockV
          rad.why = (down > 6) and "multipath" or nil
          locked = t
          -- 挨得很近的另一个（方向差 < 1.5°、距离差 < 250 格）：跟踪雷达分辨不开，每秒三成五跳过去（友机也会）
          local near = nil
          for _, t2 in ipairs(list) do
            if t2 ~= t and math.abs(t2.dist - t.dist) < 250 then
              local a = math.acos(math.clamp((t2.p - o.origin).Unit:Dot((t.p - o.origin).Unit), -1, 1))
              if a < math.rad(1.5) then near = t2 break end
            end
          end
          if near then
            rad.jumpAcc += dt
            if rad.jumpAcc >= 1 then
              rad.jumpAcc -= 1
              if math.random() < 0.35 then
                lockId = near.id
                if G.toast then G.toast(near.friend and L("跟踪跳到友机", "Track jumped to FRIENDLY") or L("跟踪跳到其他目标", "Track jumped"), "info") end
              end
            end
          else
            rad.jumpAcc = 0
          end
        else
          if not rad.mem then rad.mem = { t0 = tnow, p = rad.lastP or t.p, v = rad.lastV or t.v, why = w } end
          if tnow - rad.mem.t0 > 2 then
            if G.toast then G.toast(L("丢失    ", "Lost    ") .. why(rad.mem.why), "info") end
            lockId, rad.mem = nil, nil
          else
            local age = tnow - rad.mem.t0
            lockP, lockV = rad.mem.p + rad.mem.v * age, rad.mem.v
            locked = t
          end
        end
      end
    end
    -- 指定目标：锁定的；R 选中的；都没有就挑准星附近 25° 里离得最近的（雷达看得见的敌方目标）
    local best, bestK = nil, math.huge
    for _, t in ipairs(list) do
      if t.inRange and t.det and not t.friend then
        local ang = math.deg(math.acos(math.clamp((t.p - o.origin).Unit:Dot(look), -1, 1)))
        if ang < 25 then
          local k = ang * 30 + t.dist * 0.01
          if k < bestK then best, bestK = t, k end
        end
      end
    end
    local sel = find(rad.selId)
    cur = locked or sel or best
    local curP, curV = cur and cur.p, cur and cur.v
    if locked then curP, curV = lockP, lockV end
    -- 锁着（雷达在发射、目标是飞机）：半秒报一次服务器（转告那架的飞行员：告警器上这辆车变虚线、嘀嘀响）
    -- 跟踪着（雷达或者光电，记忆外推的不算）：0.3 秒报一次——指令 / 驾束的地空弹（铠甲、红旗-17、FK-2000、ADATS）靠这条跟踪线飞，
    --   断了弹就失控（12-05 照战雷资料卡的制导方式；服务器 GroundRadar.lua samTrack → Air.lua sarhStep）
    if locked and not locked.mun and not rad.mem and (tnow - (rad.trkT or 0)) > 0.3 then
      rad.trkT = tnow
      if G.R and G.R.Act then pcall(function() G.R.Act:FireServer("samTrack", locked.id) end) end
    end
    if locked and rd and rOn and not locked.mun and not rad.mem and (tnow - rad.pingT) > 0.5 then
      rad.pingT = tnow
      if G.R and G.R.Act then pcall(function() G.R.Act:FireServer("gRadarLock", locked.id) end) end
    end
    local res = { locked = locked ~= nil, mem = rad.mem ~= nil }
    -- 开着瞄准镜（Drive 传 scope）：防空瞄准镜那套绿色符号（12-02 截图）——锁着的一个大方框、看得见没锁的小方框带三角，不写字
    local scope = o.scope == true
    local stk = scope and 1 or 0.5   -- 开镜：状态字细细的、不描边（同吊舱那几行字）
    if status.TextStrokeTransparency ~= stk then status.TextStrokeTransparency = stk end
    if status.Visible == scope then status.Visible = not scope end   -- 开镜不写字（截图上镜里没有字；超出射程按发射时会提示）
    -- 方框、屏幕边箭头（雷达看得见的敌方目标、锁着的那个）
    local nb, na = 0, 0
    for _, t in ipairs(list) do
      local show = (t.det and not t.friend) or t == locked
      if show and (t.dist < o.range * 1.6 or t == locked) then   -- 锁着的再远也画（12-02 测试员：地空弹锁着 4 公里外的，框没了）
        local pDraw = (t == locked and lockP) or t.p
        local sp, on = cam:WorldToViewportPoint(pDraw)
        if on and sp.Z > 0 then
          nb += 1
          local b = box(nb)
          -- 12-03「雷达锁定框不要给我变大变小 保持那个大小」：框一直一样大（原来按远近 26～70 像素、开镜锁上从 0.045 屏高涨到 0.11）
          local px = scope and math.floor(vp.Y * 0.045) or 34
          b.f.Size = UD2(0, px, 0, px)
          b.f.Position = UD2(0, sp.X, 0, sp.Y)
          b.f.Visible = true
          local col = (t == locked) and LOCKC or ((t == cur) and AMBER or (t.mun and MUNC or HOST))
          if not t.inRange then col = RGB(170, 120, 110) end
          if scope then col = t.mun and MUNC or ((t.inRange or t == locked) and SCOPE_G or SCOPE_D) end
          boxColor(b, col)
          b.dm.Visible = t.mun ~= nil
          boxScope(b, scope, false, px)   -- 12-03「其他图标去掉」：框里的小三角不画了
          b.t.Text = string.format("%s  %.1f km", typeName(t), t.dist / 2.8 / 1000)
          if scope then
            b.tag.Visible = false
            if t == locked then b.f.Visible = not rad.mem or (tnow % 0.4) < 0.25 end   -- 跟不住：方框闪
          elseif t == locked then
            b.tag.Text = rad.mem and L("记忆", "MEM") or L("锁定", "LOCK")
            b.tag.Visible = (tnow % 0.6) < (rad.mem and 0.3 or 0.42)
            b.f.Visible = not rad.mem or (tnow % 0.4) < 0.25   -- 跟不住：方框漂着、闪
          elseif t.mun then
            b.tag.Text = L("来袭", "INBOUND")
            b.tag.TextColor3 = MUNC
            b.tag.Visible = true
          else
            b.tag.Visible = false
          end
          if t == locked then b.tag.TextColor3 = LOCKC end
        elseif t.inRange then
          na += 1
          local a = arrow(na)
          local q = cam.CFrame:PointToObjectSpace(pDraw)
          local ang = math.atan2(q.X, q.Y)   -- 屏幕上往哪边（0 = 上）
          local cx, cy = vp.X / 2, vp.Y / 2
          local r = math.min(vp.X, vp.Y) * 0.42
          a.Position = UD2(0, cx + math.sin(ang) * r, 0, cy - math.cos(ang) * r)
          a.Rotation = math.deg(ang)
          a.TextColor3 = t.mun and MUNC or (scope and SCOPE_G or ((t == locked) and LOCKC or HOST))
          a.Visible = true
        end
      end
    end
    for i = nb + 1, #boxes do boxes[i].f.Visible = false end
    for i = na + 1, #arrows do arrows[i].Visible = false end
    -- 地空导弹的大圈、小圈（见上面 SC.mslC）：圈的大小按这种弹的视场角（度）——红外弹 14°、指令制导 10°；视野放大了圈跟着变大，
    --   最大只画到屏幕高的 64%（同飞机平显）
    do
      local mw = o.msl and AD and AD.W and AD.W[o.msl]
      local show, headOn = false, false
      if mw and o.gunDir then
        local sp, on = cam:WorldToViewportPoint(o.origin + o.gunDir * 3000)
        if on and sp.Z > 0 then
          show = true
          local cone = mw.hudCone or ((mw.seeker == "ir") and 14 or 10)
          local vh = cam.ViewportSize.Y
          local pxR = math.tan(math.rad(cone)) / math.tan(math.rad(cam.FieldOfView / 2)) * (vh / 2)
          local d0 = math.min(pxR * 2, vh * 0.64)
          local bp = UD2(0, sp.X, 0, sp.Y)
          local lk = lockId and find(lockId)
          local col = lk and LOCKC or RGB(255, 255, 255)
          SC.mslC.Size, SC.mslC.Position = UD2(0, d0, 0, d0), bp
          -- 开镜（截图）：大圈绿色、导引头小圈白色（锁上了小圈滑到那一架上，颜色不变——锁没锁看方框）
          SC.mslCS.Color = scope and SCOPE_G or col
          -- 12-03「所有锁定 都给我改成 大的圈锁定 小的圈跟着具体目标走」：小圈没锁停在大圈中间、白色；锁上了滑到那一架身上跟着走、变红
          local hp = bp
          if lk then
            local tp, on2 = cam:WorldToViewportPoint(lk.p)
            if on2 and tp.Z > 0 then hp = UD2(0, tp.X, 0, tp.Y) end
          end
          local hd = 26
          if scope then hd = math.floor(vh * 0.037) end   -- 截图上小圈约 0.04 屏高
          local prev = SC.mslHP
          if prev and SC.mslH.Visible then hp = prev:Lerp(hp, math.min(1, dt * 14)) end   -- 滑过去，不一下跳到目标上
          SC.mslHP = hp
          SC.mslH.Size, SC.mslH.Position = UD2(0, hd, 0, hd), hp
          SC.mslHS.Color = col
          headOn = not scope or lk ~= nil   -- 开镜没锁：正中那个白色小圈就是鼠标（GunSight 的 AaMouse），不再叠一个
        end
      end
      if not show then SC.mslHP = nil end
      -- 开镜时大圈就是瞄准镜上那个圆（GunSight 的 AaRing，和十字同心、一直在）：这里不再画第二个
      SC.mslC.Visible, SC.mslH.Visible = show and not scope, show and headOn
      local hth = scope and 1 or 1.6
      if SC.mslHS.Thickness ~= hth then SC.mslHS.Thickness = hth end
    end
    -- 提前量（锁着的按跟踪点：抖、多路径偏低都会带到提前量上）
    lead.Visible, leadLine.Visible, leadT.Visible = false, false, false
    if cur and (cur.inRange or cur == locked) then
      local hit, aim, tof = intercept(o.origin, curP, curV, o.speed, o.g or 0)
      local sp, on = cam:WorldToViewportPoint(hit)
      local onT = false
      do
        local toA = (hit - o.origin).Unit
        local ang = math.deg(math.acos(math.clamp(toA:Dot(look), -1, 1)))
        onT = ang < 2
      end
      if on and sp.Z > 0 then
        lead.Visible = true
        lead.Position = UD2(0, sp.X, 0, sp.Y)
        local col = locked and LOCKC or (onT and GOOD or AMBER)
        if scope then col = SCOPE_G end   -- 开镜：提前量是一个绿色小十字，不写飞行时间（预瞄线照拉，见下面）
        local lth = scope and 1 or 2
        if leadS.Thickness ~= lth then leadS.Thickness = lth end
        if SC.leadH.Visible ~= scope then   -- 开镜：圈收起来、换成绿色小十字
          SC.leadH.Visible, SC.leadV.Visible = scope, scope
          leadS.Transparency = scope and 1 or 0
          leadDot.Visible = not scope
        end
        leadS.Color, leadDot.BackgroundColor3 = col, col
        if scope then SC.leadH.BackgroundColor3, SC.leadV.BackgroundColor3 = col, col end
        -- 预瞄线：目标连到提前量（12-03 用户「aa车还是要加那个 预喵线」——开镜时原来照截图不拉，现在开不开镜都拉；开镜的是一像素绿线）
        local tp, on2 = cam:WorldToViewportPoint(curP)
        local lt = scope and 0.15 or 0.35
        if leadLine.BackgroundTransparency ~= lt then leadLine.BackgroundTransparency = lt end
        if on2 and tp.Z > 0 then
          local dx, dy = sp.X - tp.X, sp.Y - tp.Y
          local len = math.sqrt(dx * dx + dy * dy)
          if len > 14 then
            leadLine.Visible = true
            leadLine.Position = UD2(0, (sp.X + tp.X) / 2, 0, (sp.Y + tp.Y) / 2)
            leadLine.Size = UD2(0, len - 12, 0, 1)
            leadLine.Rotation = math.deg(math.atan2(dy, dx))
            leadLine.BackgroundColor3 = col
          end
        end
        leadT.Visible = not scope
        leadT.Position = UD2(0, sp.X + 14, 0, sp.Y)
        leadT.Text = string.format("%.1fs", tof)
        leadT.TextColor3 = col
      end
      res.target, res.tof = cur, tof
      res.onTarget = onT
      if locked or onT then res.aimPt = aim end
      -- 准星下面只留一个短标签（原来是一整句说明，用户 12-02「这些文字非常尴尬」）：锁着写锁定和距离；压在提前量圈上写「对准」
      if locked then
        local tag = rad.mem and L("记忆", "MEM") or ((rd and not rOn) and L("光电锁定", "EO LOCK") or L("锁定", "LOCK"))
        status.Text = string.format("%s  %.1f km", tag, cur.dist / 2.8 / 1000)
        status.TextColor3 = LOCKC
        if scope then   -- 开镜：只写距离（锁没锁看方框）
          status.Text = string.format("%.1f km", cur.dist / 2.8 / 1000)
          status.TextColor3 = SCOPE_G
        end
        if o.samRange and cur.dist > o.samRange then   -- 地空弹：锁着的还在射程外（发不出去，Drive 那边同样拦）
          status.Text = status.Text .. "    " .. L("超出射程", "OUT OF RANGE")
          status.TextColor3 = RGB(170, 120, 110)
        end
      elseif onT and not scope then
        status.Text = L("对准", "ON TARGET")
        status.TextColor3 = GOOD
      else
        status.Text = ""
      end
    else
      local nm = 0
      for _, t in ipairs(list) do if t.inRange and t.det and not t.friend and t.mun then nm += 1 end end
      if nm > 0 then
        status.Text = string.format(L("来袭 ×%d", "INBOUND ×%d"), nm)
        status.TextColor3 = MUNC
      else
        status.Text = ""
      end
    end
    -- 雷达屏（正北朝上）
    local Rmax = (rd and rd.search and rd.range) or (rd and rd.track) or (o.range * 1.5)
    local R = Rmax / rad.scale
    local function scr(bear, dist)
      local k = math.min(dist / R, 1) * (PR - 6)
      return PR + math.sin(bear) * k, PR - math.cos(bear) * k
    end
    local lit = (pw == "on" or pw == "none") and 1 or ((pw == "boot") and boot or 0)   -- 屏亮到哪（开机时距离环一道道点亮）
    -- 表盘刻度：开着照常；自检时顺时针亮到进度那一格（亮绿）、后面的暗；关着全暗
    if pw ~= SC.tickPw or pw == "boot" then
      SC.tickPw = pw
      local nOn = (pw == "boot") and math.floor(boot * 72 + 0.5) or ((pw == "off") and 0 or 72)
      for i, tk in ipairs(SC.ticks) do
        local on = i <= nOn
        tk.f.BackgroundColor3 = (pw == "boot" and on) and PH or PH_D
        tk.f.BackgroundTransparency = on and tk.tr or 0.82
      end
    end
    for i, s in ipairs(SC.rings) do s.Transparency = (lit >= i / 4) and 0.35 or 0.85 end
    SC.edge.Color = (pw == "off") and PH_D or PH
    SC.edge.Transparency = (pw == "off") and 0.5 or 0.3
    local litN = math.floor(lit * 4 + 1e-6)
    if R ~= SC.lastR or litN ~= SC.lastLit then   -- 量程、点亮到第几道变了才重写字
      SC.lastR, SC.lastLit = R, litN
      for i, t in ipairs(SC.ringT) do
        t.Text = (litN >= i) and string.format("%g", math.floor(R * i / 4 / 2800 * 10 + 0.5) / 10) or ""
      end
      SC.scale.Text = string.format("%g km", math.floor(R / 2800 * 10 + 0.5) / 10)
    end
    -- 扫描线和余辉：亮度跟着转速（开机越转越快越亮、关机减速变暗）
    local spinV = rad.spin
    local showSweep = rd ~= nil and rd.search and spinV > 0.02
    SC.sweep.Visible = showSweep
    for _, f in ipairs(SC.trail) do f.Visible = showSweep end
    if showSweep then
      local b, a = rad.sweepB, math.clamp(spinV, 0.15, 1)
      seg(SC.sweep, b, 2, PR - 2)
      SC.sweep.BackgroundTransparency = 1 - 0.98 * a
      local step = math.rad(40) / #SC.trail * (rd.sec and 0.5 or 1)
      for i, f in ipairs(SC.trail) do
        seg(f, b - rad.dir * i * step, 2, PR - 2)
        f.BackgroundTransparency = 1 - (1 - SC.trT[i]) * a
      end
    end
    seg(SC.gun, turB, 4, PR * 0.86)
    do
      local rr = PR + BZ / 2
      SC.hull.Position = UD2(0, PR + BZ + math.sin(hullB) * rr, 0, PR + BZ - math.cos(hullB) * rr)
    end
    -- 跟踪区：炮塔左右各 arc 度、跟踪距离以内的暗扇面（≥ 180：一整圈）；炮塔没转、量程没换就不重摆
    local showFan = rd ~= nil and rOn   -- 关着、预热中不画（光电照样能锁，屏上不画那片扇面：关机的屏就是暗的）
    if showFan then
      local reachT = (rOn and rd.track or rd.eo) / R
      local len = math.min(reachT, 1) * (PR - 2)
      local arc = math.rad(math.min(rd.arc, 180))
      if not (SC.fanKey == "on" and math.abs(angDiff(turB, SC.fanB)) < 0.003 and math.abs(len - SC.fanLen) < 0.3 and arc == SC.fanArc) then
        SC.fanKey, SC.fanB, SC.fanLen, SC.fanArc = "on", turB, len, arc
        local n = #SC.fan
        local w = math.max(3, 2 * len * arc / n + 1)
        for i, f in ipairs(SC.fan) do
          f.Size = UD2(0, w, 0, 1)
          seg(f, turB - arc + (i - 0.5) / n * 2 * arc, 2, len)
          f.Visible = true
        end
        local edge = rd.arc < 180
        SC.fanL.Visible, SC.fanR.Visible = edge, edge
        if edge then
          seg(SC.fanL, turB - arc, 2, len)
          seg(SC.fanR, turB + arc, 2, len)
        end
      end
    elseif SC.fanKey ~= "" then
      SC.fanKey = ""
      for _, f in ipairs(SC.fan) do f.Visible = false end
      SC.fanL.Visible, SC.fanR.Visible = false, false
    end
    -- 屏中间：关机 OFF、开机 BIT 和进度、只有测距雷达 RNG
    if pw == "off" then
      SC.mid.Text, SC.mid.TextColor3 = "OFF", OFFC
      SC.sub.Text = L("0 开机", "0 · POWER ON")
    elseif pw == "boot" then
      SC.mid.Text, SC.mid.TextColor3 = string.format("BIT %d%%", math.floor(boot * 100)), PH
      SC.sub.Text = (boot < 0.6) and L("自检", "SELF-TEST") or L("天线起转", "ANTENNA SPIN-UP")
    elseif rd and not rd.search then
      SC.mid.Text, SC.mid.TextColor3 = "RNG", PH_D
      SC.sub.Text = L("测距雷达", "RANGING ONLY")
    else
      SC.mid.Text, SC.sub.Text = "", ""
    end
    SC.mid.Visible = SC.mid.Text ~= ""
    SC.sub.Visible = SC.sub.Text ~= ""
    -- 目标：亮点停在扫到时的位置，一圈里慢慢变暗；锁着的跟着跟踪点走
    local nd = 0
    SC.selL.Visible, SC.selR.Visible, SC.lock.Visible = false, false, false
    for _, t in ipairs(list) do
      local b = rd and rad.blip[t.id]
      local p, age
      if t == locked then p, age = lockP, 0
      elseif rd == nil then p, age = t.p, 0
      elseif t.det and b then p, age = b.p, tnow - b.t end
      if p then
        local q = p - o.origin
        local dist = V(q.X, 0, q.Z).Magnitude
        if dist <= R then
          local x, y = scr(bearingOf(q), dist)
          nd += 1
          local d = dot(nd)
          local tr = rd and math.clamp(age / (rd.per * 1.3 + 0.3), 0, 0.8) or 0
          d.Position = UD2(0, x, 0, y)
          local col = (t == locked) and LOCKC or ((t == cur) and AMBER or (t.friend and FRIEND or (t.mun and MUNC or HOST)))
          local glow, corner = dotGlow[nd], dotCorner[nd]
          glow.Color = col
          if t.friend then   -- 友机（敌我识别）：空心圈
            d.Size, d.Rotation = UD2(0, 8, 0, 8), 0
            corner.Parent = d
            d.BackgroundTransparency = 1
            glow.Thickness, glow.Transparency = 1.5, tr
          else
            d.BackgroundColor3 = col
            d.BackgroundTransparency = tr
            glow.Thickness, glow.Transparency = 2, 0.62 + 0.38 * tr
            if t.mun then   -- 弹药：小菱形
              d.Size, d.Rotation = UD2(0, 6, 0, 6), 45
              corner.Parent = nil
            elseif t.v.Magnitude > 150 * 2.8 then   -- 快的：顺着飞的方向一道
              d.Size, d.Rotation = UD2(0, 2, 0, 11), math.deg(bearingOf(t.v))
              corner.Parent = nil
            else
              d.Size, d.Rotation = UD2(0, 6, 0, 6), 0
              corner.Parent = d
            end
          end
          d.Visible = true
          if t.id == rad.selId and t ~= locked then
            SC.selL.Position, SC.selR.Position = UD2(0, x - 8, 0, y), UD2(0, x + 8, 0, y)
            SC.selL.Visible, SC.selR.Visible = true, true
          end
          if t == locked then
            SC.lock.Position = UD2(0, x, 0, y)
            SC.lock.Visible = not rad.mem or (tnow % 0.4) < 0.25
          end
        end
      end
    end
    for i = nd + 1, #dots do dots[i].Visible = false end
    local nDet = 0
    for _, t in ipairs(list) do if t.det and not t.friend then nDet += 1 end end
    -- 上面一行：电源灯（开着绿、跟踪红、自检琥珀闪、关着灰）、状态、型号、量程
    local stTxt, stCol, blink
    if not rd then
      stTxt, stCol = L("光学", "OPTICAL"), PH_D
    elseif pw == "off" then
      stTxt, stCol = L("关机", "OFF"), OFFC
    elseif pw == "boot" then
      stTxt, stCol, blink = L("自检", "BIT"), AMBER, true
    elseif locked then
      stTxt, stCol = rad.mem and L("记忆", "MEM") or L("跟踪", "TRACK"), LOCKC
    elseif not rd.search then
      stTxt, stCol = L("测距", "RANGING"), PH
    else
      stTxt, stCol = L("搜索", "SEARCH"), PH
    end
    SC.state.Text, SC.state.TextColor3 = stTxt, stCol
    SC.led.BackgroundColor3, SC.ledGlow.Color = stCol, stCol
    SC.led.BackgroundTransparency = (blink and (tnow % 0.5) > 0.25) and 0.75 or 0
    SC.ledGlow.Transparency = (pw == "on" or blink) and 0.55 or 0.9
    -- 跟踪（火控）雷达锁着：型号那里换成它测出来的距离、接近速度（战雷：锁上以后火控雷达给距离和相对速度）
    if locked and lockP then
      local q = lockP - o.origin
      local vc = (q.Magnitude > 1) and -((lockV or V()):Dot(q.Unit)) or 0   -- 正：朝我飞来
      SC.name.Text = string.format("%.1f km  %+d m/s", q.Magnitude / 2800, math.floor(vc / 2.8 + 0.5))
    else
      SC.name.Text = rd and rd.short or L("无雷达", "NO RADAR")
    end
    if (rd and 4 or 1) ~= SC.keySet then
      keycaps(rd and { { "0", L("电源", "PWR") }, { "R", L("选目标", "SEL") }, { "Q", L("锁定", "LOCK") }, { "P", L("量程", "RNG") } }
        or { { "Q", L("锁定", "LOCK") } })
    end
    res.radarOn, res.det = rOn, nDet   -- 测试用
    G.aaFcsLast = res
    return res
  end

  -- 下车、换车、死了（Drive / Gunner 不调了）：收起来、解锁
  G.frameConn("AaFcs", function()
    if active and os.clock() - lastT > 0.3 then G.aaFcsHide() end
  end)
end

return AaFcs

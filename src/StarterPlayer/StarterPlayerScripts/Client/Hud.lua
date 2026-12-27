--!native
--!optimize 2
-- Roblox全面大战场（客户端）——战斗中的界面，照用户给的截图做，要比截图更精致、更简洁（用户：现在这个太卡通）：
--   顶部：四角括号框住比分——两头小字队名、队色大数字（手里的据点数）、细线，中间时间、下面小字模式；再下面 A～E 小菱形
--     （自己队的描边、对面的实心、正在被占的下面一道细进度线、争夺中描边闪）。部署界面也显示
--   世界里的据点：字母 + 距离（米），隔着东西也看得见
--   左下：方形小地图（跟着人走、北朝上），右上角镜头朝向读数；小地图右边是小队（同队真人按 UserId 每 5 人一队：阿尔法 / 布拉沃…；名字 + 细血条）
--   右下：武器名 + 射击方式，弹药「028/900」（前面补的 0 暗一点）
--   第一次出生：屏幕上方一块「目标与据点」说明（4 页，回车下一页、退格关掉）
--   UI.lua 原来的顶栏、血条、兵种字，Play.lua 原来的弹药字交给这里：挪进一个关着的 ScreenGui（照样刷新，只是不画）；小地图框挪到左下
local Players = game:GetService("Players")
local GuiService = game:GetService("GuiService")
local UIS = game:GetService("UserInputService")
local TweenService = game:GetService("TweenService")

local Hud = {}

function Hud.init(G)
  local Config, Map = G.Config, G.Map
  local ui, P = G.ui, G.hudParts
  if not (ui and P) then return end
  local me = Players.LocalPlayer
  local RGB = Color3.fromRGB
  local V2 = Vector2.new
  local W = G.W or Config.Weapons   -- 自己的枪按装的配件（init.client.lua 的 G.W）
  local WHITE = Color3.new(1, 1, 1)
  local TH = G.Theme   -- 统一外观（docs/style.md）
  local TEXT, MUTE, FAINT = TH.C.TEXT, TH.C.MUTE, TH.C.FAINT
  local NUM = Enum.Font.RobotoMono   -- 数字（弹药、距离、朝向）：统一用等宽（docs/style.md）
  local M_PER = 2.8            -- 1 米多少格（同 AirDefs.M）
  local function T(k, ...) return G.T(k, ...) end
  local NEUTRAL = TH.C.NEUTRAL   -- 征服模式的中立据点
  local function teamColor(t)
    -- 队伍的颜色按看的人算：自己这一边绿、对面红、中立灰（统一外观 docs/style.md，不再攻方一律红、守方一律绿）
    if t ~= "atk" and t ~= "def" then return NEUTRAL end
    return TH.side(t)
  end
  local function other(t) return (t == "atk") and "def" or "atk" end
  local function hex(c) return string.format("rgb(%d,%d,%d)", math.floor(c.R * 255 + 0.5), math.floor(c.G * 255 + 0.5), math.floor(c.B * 255 + 0.5)) end
  local function txt(parent, s, size, pos, ts, color, font, anchor, align, stroke)
    local l = ui.label(parent, s, size, pos, ts, color, font, anchor, align)
    l.TextWrapped = false
    l.TextStrokeTransparency = stroke or 0.75
    l.TextStrokeColor3 = Color3.new(0, 0, 0)
    return l
  end
  local function line(parent, size, pos, color, alpha, anchor) return ui.frame(parent, size, pos, color or WHITE, alpha or 0, anchor) end
  local mobile = G.mobile == true
  local reducedMotion = false
  pcall(function()
    local function syncMotion() reducedMotion = GuiService.ReducedMotionEnabled end
    syncMotion()
    GuiService:GetPropertyChangedSignal("ReducedMotionEnabled"):Connect(syncMotion)
  end)

  -- 旧的顶栏、血条、兵种字、弹药字：收进一个关着的 ScreenGui
  local stash = Instance.new("ScreenGui")
  stash.Name = "HudStash"
  stash.Enabled = false
  stash.ResetOnSpawn = false
  stash.Parent = me:WaitForChild("PlayerGui")
  for _, k in ipairs({ "topBar", "counts", "hpBg", "roleText" }) do
    if P[k] then P[k].Parent = stash end
  end
  if G.ammoLabel then G.ammoLabel.Parent = stash end

  ---------------------------------------------------------------- 顶部比分
  --   12-27 重做（用户「目前这套ui做的太不像真正的游戏了」）：一块熏黑玻璃的牌子——中间凹下去的一格是计时，两边是带刻度的兵力条
  --   （刚掉的那一截先留着发白、再慢慢收），兵力数在条的两头；牌子下面一排据点的菱形（UiKit 的 K.point：里面的颜色按占领进度从下往上涨），
  --   进了圈菱形下面多一条细牌子写自己的占领进度。整块按窗口高低缩放；地方窄的时候（手机）收掉兵力条，只留数字、计时、据点
  local K = G.Kit
  local BAR_H = 30                      -- 牌子多高
  local ROW_Y = BAR_H + 18              -- 据点那一排的中线
  local ZONE_Y = BAR_H + 34             -- 占领进度那条细牌子
  local BW, BH = 524, 60                -- 整块的设计尺寸（窗口 720 高）
  local BW0 = 212                       -- 收掉兵力条以后多宽
  local WELL, RAIL = 88, 150            -- 计时那一格、一根兵力条
  local PITCH = mobile and 30 or 35     -- 据点之间隔多远
  local top = ui.frame(G.gui, UDim2.fromOffset(BW, BH), UDim2.new(0.5, 0, 0, mobile and 4 or 8), WHITE, 1, V2(0.5, 0))
  top.Name = "ScoreBar"
  top.ZIndex = 12
  local topScale = Instance.new("UIScale")
  topScale.Parent = top
  local plate = ui.frame(top, UDim2.new(1, 0, 0, BAR_H), nil, WHITE, 1)
  plate.Name = "Panel"
  K.back(plate, "hud", { spread = 14, shadowT = 0.5 })
  local well = ui.frame(plate, UDim2.new(0, WELL, 1, -4), UDim2.new(0.5, 0, 0, 2), RGB(8, 9, 10), 0.38, V2(0.5, 0))
  well.Name = "Well"
  TH.corner(well, TH.R)
  local sides = {}
  for _, sx in ipairs({ -1, 1 }) do
    local left = sx < 0
    local s = {}
    local out = left and 1 or 0   -- 条从计时那头往外长：左边那根的里头是右边
    s.barBg = ui.frame(plate, UDim2.fromOffset(RAIL, 9), UDim2.new(0.5, sx * (WELL / 2 + 8 + RAIL / 2), 0.5, 0), RGB(6, 7, 8), 0.4, V2(0.5, 0.5))
    s.barBg.Name = left and "RailL" or "RailR"
    ui.stroke(s.barBg, Color3.new(0, 0, 0), 1, 0.5)
    s.ghost = ui.frame(s.barBg, UDim2.fromScale(0, 1), UDim2.fromScale(out, 0), RGB(236, 232, 220), 0.35, V2(out, 0))
    s.ghost.Name = "Ghost"
    s.bar = ui.frame(s.barBg, UDim2.fromScale(0, 1), UDim2.fromScale(out, 0), WHITE, 0, V2(out, 0))
    s.bar.Name = "Fill"
    s.bar.ZIndex = 2
    local g = Instance.new("UIGradient")
    g.Rotation = 90
    g.Color = ColorSequence.new({ ColorSequenceKeypoint.new(0, RGB(255, 255, 255)), ColorSequenceKeypoint.new(0.45, RGB(214, 214, 214)), ColorSequenceKeypoint.new(1, RGB(150, 150, 150)) })
    g.Parent = s.bar
    for i = 1, 3 do   -- 四分之一一道的刻度
      local tk = ui.frame(s.barBg, UDim2.new(0, 1, 1, 0), UDim2.fromScale(i / 4, 0), Color3.new(0, 0, 0), 0.5)
      tk.Name, tk.ZIndex = "Tick", 3
    end
    s.score = txt(plate, "", UDim2.fromOffset(46, 24), UDim2.new(0.5, sx * (WELL / 2 + RAIL + 16), 0.5, 0), 21, WHITE, TH.F.num, V2(left and 1 or 0, 0.5),
      left and Enum.TextXAlignment.Right or Enum.TextXAlignment.Left, 0.8)
    s.score.Name = left and "ScoreL" or "ScoreR"
    sides[sx] = s
  end
  -- 兵力条：k = 现在剩几成；掉了的那一截（Ghost）停一下再收过来
  local function setRail(s, k, col)
    k = math.clamp(k, 0, 1)
    s.bar.BackgroundColor3 = col
    if s.k == k then return end
    local was = s.k
    s.k = k
    local size = UDim2.fromScale(k, 1)
    if was == nil or reducedMotion or k > was then
      s.bar.Size, s.ghost.Size = size, size
    else
      s.bar.Size = size
      TH.tween(s.ghost, { Size = size }, 0.7, nil, 0.35)
    end
  end
  local timer = txt(plate, "", UDim2.fromOffset(WELL, 26), UDim2.fromScale(0.5, 0.5), 21, WHITE, TH.F.num, V2(0.5, 0.5), nil, 1)
  timer.Name = "Timer"
  -- 准备、加时：写在据点那一排的左头
  local mode = txt(top, "", UDim2.fromOffset(130, 16), UDim2.new(0.5, -100, 0, ROW_Y), 13, TH.C.WARN, Enum.Font.Roboto, V2(1, 0.5), Enum.TextXAlignment.Right, 0.5)
  mode.Name = "Mission"
  -- 进圈时才显示本人的占领进度：一条细牌子，底边就是进度条
  local zonePlate = ui.frame(top, UDim2.fromOffset(230, 22), UDim2.new(0.5, 0, 0, ZONE_Y), WHITE, 1, V2(0.5, 0))
  zonePlate.Name = "ZonePanel"
  zonePlate.Visible = false
  K.back(zonePlate, "hud", { spread = 10, shadowT = 0.6 })
  local goal = txt(top, "", UDim2.fromOffset(222, 18), UDim2.new(0.5, 0, 0, ZONE_Y), 13, TEXT, Enum.Font.Roboto, V2(0.5, 0), nil, 0.8)
  goal.RichText = true
  goal.Name = "Objective"
  goal.ZIndex = 3
  goal.TextTruncate = Enum.TextTruncate.AtEnd
  local meter = ui.frame(top, UDim2.fromOffset(226, 3), UDim2.new(0.5, 0, 0, ZONE_Y + 18), TH.C.INK, 0.35, V2(0.5, 0))
  meter.Name = "ZoneProgress"
  meter.ZIndex = 3
  meter.Visible = false
  local fill = ui.frame(meter, UDim2.fromScale(0, 1), nil, TH.C.GOOD, 0)
  fill.Name = "Fill"
  -- 服务器按车辆所在位置判定进圈，镜头拉远或切到第三人称时进度不会消失。
  local function showZone(s, mine, conquest)
    local motion = s.motion or 0
    local disputed = (s.atk or 0) > 0 and (s.def or 0) > 0
    local value, key, color = s.prog or 0, "zone.stalled", TH.C.WARN
    if conquest then
      local sign = mine == "atk" and 1 or -1
      local control, change = sign * (s.cap or 0), sign * motion
      value = math.abs(control)
      if change > 0 then
        if control < 0 then
          key, color, value = "zone.neutralize", TH.C.WARN, 1 + control
        else
          key, color = s.owner == mine and "zone.restore" or "zone.taking", TH.C.GOOD
        end
      elseif change < 0 then
        key, color = control > 0 and "zone.losing" or "zone.enemy", TH.C.BAD
      elseif s.owner == mine and control >= 1 then
        key, color = "zone.secure", TH.C.GOOD
      end
    elseif mine == "def" then
      value = 1 - value
      if motion > 0 then key, color = "zone.losing", TH.C.BAD
      elseif motion < 0 then key, color = "zone.restore", TH.C.GOOD
      elseif value >= 1 then key, color = "zone.secure", TH.C.GOOD end
    elseif motion > 0 then key, color = "zone.taking", TH.C.GOOD
    elseif motion < 0 then key, color = "zone.losing", TH.C.BAD end
    if disputed and motion == 0 then key, color = "zone.contested", TH.C.WARN end
    value = math.clamp(value, 0, 1)
    fill.BackgroundColor3 = color
    fill.Size = UDim2.fromScale(value, 1)
    local prefix = disputed and motion ~= 0 and (T("zone.contested") .. "  ") or ""
    goal.Text = string.format('%s   %s<font color="%s">%s  %d%%</font>', s.id, prefix, hex(color), T(key), math.floor(value * 100 + 0.5))
  end
  -- 据点的菱形（换地图时重摆：沙漠 A～G）
  local diamonds = {}
  local hudS, hudKey = nil, {}   -- 比分条、计时、目标、菱形上次按哪一份战况（G.S）、哪种语言 / 排版 / 阵营写的（stepHud）
  local function buildDiamonds()
    for _, d in pairs(diamonds) do d.f:Destroy() end
    table.clear(diamonds)
    for i, p in ipairs(Map.POINTS) do
      local d = K.point(top, p.id, 23)
      d.f.Position = UDim2.new(0.5, (i - (#Map.POINTS + 1) / 2) * PITCH, 0, ROW_Y)
      diamonds[p.id] = d
    end
    hudS = nil   -- 新摆的菱形：下一帧一定重写一遍
  end
  buildDiamonds()
  -- 一个据点现在什么样（比分条、世界里的标记都用它）：归谁就是谁的颜色，占领进度从下往上涨，两边都在圈里时边是琥珀色
  local function pointLook(o, s, mine, conq)
    local idle = s.locked == true or s.act == false   -- 锁着 / 还没轮到的阶段：暗着
    local fight = (s.atk or 0) > 0 and (s.def or 0) > 0
    local none = s.owner ~= "atk" and s.owner ~= "def"
    local oc = teamColor(s.owner)
    local edge = fight and TH.C.WARN or (none and RGB(206, 210, 212) or oc:Lerp(WHITE, 0.28))
    if conq then   -- 征服：往哪边推、推了几成（推满就是那边的了）；先把原来那边的颜色退掉
      local c = s.cap
      if c == nil then c = none and 0 or ((s.owner == "atk") and 1 or -1) end
      o.set(nil, math.abs(c), teamColor((c >= 0) and "atk" or "def"), edge, idle)
    else
      o.set(none and nil or oc, (s.owner == "def" and not idle) and (s.prog or 0) or 0, teamColor("atk"), edge, idle)
    end
  end
  G.pointLook = function(o, s, S) pointLook(o, s, me:GetAttribute("Side"), S.mode == "conquest") end   -- 地图、出击页、战况表上的据点也照这个画

  ---------------------------------------------------------------- 世界里的据点：字母 + 距离

  local pg = me:WaitForChild("PlayerGui")
  local marks = {}
  local function buildMarks()
  for _, m in pairs(marks) do
    if m.part then m.part:Destroy() end
    if m.bb then m.bb:Destroy() end
  end
  table.clear(marks)
  for _, p in ipairs(Map.POINTS) do
    local a = Instance.new("Part")
    a.Name = "Obj_" .. p.id
    a.Anchored, a.CanCollide, a.CanQuery, a.CanTouch, a.CastShadow = true, false, false, false, false
    a.Transparency = 1
    a.Size = Vector3.new(1, 1, 1)
    a.CFrame = CFrame.new(p.x, (p.y or 40) + 30, p.z)
    a.Parent = workspace.CurrentCamera   -- 只在自己这儿
    local bb = Instance.new("BillboardGui")
    bb.Name = "ObjMark_" .. p.id
    bb.Adornee = a
    bb.AlwaysOnTop = true
    bb.LightInfluence = 0
    bb.Size = UDim2.fromOffset(80, 60)
    bb.ResetOnSpawn = false
    bb.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
    bb.Parent = pg
    -- 菱形牌子 + 下面的距离（不写「进攻 / 防守」：颜色已经说了是谁的）
    local pt = K.point(bb, p.id, 24)
    pt.f.Position = UDim2.new(0.5, 0, 0, 20)
    local dist = txt(bb, "", UDim2.fromOffset(80, 16), UDim2.new(0.5, 0, 0, 35), 13, WHITE, TH.F.num, V2(0.5, 0), nil, 0.35)
    dist.Name = "Dist"
    marks[p.id] = { part = a, bb = bb, pt = pt, dist = dist, ok = p.y ~= nil, tries = 0, x = p.x, z = p.z }
  end
  end
  buildMarks()
  if G.onMap then G.onMap(function() buildDiamonds() buildMarks() end) end
  -- 据点高度：Map 里没写的照地面找（地形生成好以前找不到，过一会儿再试）
  local rp = RaycastParams.new()
  rp.FilterType = Enum.RaycastFilterType.Include
  local function ground(m)
    rp.FilterDescendantsInstances = { workspace.Terrain }
    local hit = G.rayFar(Vector3.new(m.x, 2000, m.z), Vector3.new(0, -4000, 0), rp)   -- 开了 streaming、据点在远处没加载：按地形高度算（Stream.lua）
    if hit then
      m.part.CFrame = CFrame.new(m.x, math.max(hit.Position.Y, 0) + 30, m.z)
      m.ok = true
    end
  end

  ---------------------------------------------------------------- 右上方形小地图（用户：右上角加个正方形小地图，不要那根绕圈转的扫描线；11-19：不要黑绿，改成正常的）
  --   方框（UI.lua 建的 CanvasGroup 裁边）里是按地形算的浮雕（MapUI / MapRelief，北朝上），外面一圈熏黑的边框（MiniPlate）；
  --   亮点按兵种画图标，友军、敌军各一色；敌人开枪的地方闪一个红圈
  --   哪些敌人上雷达见 Config.Radar（车船飞机在范围内就有；步兵要在视线里、开了枪或者被标记）
  --   手机：右边一列是开火、换枪、夜视、战术平板的按钮，小地图还放左上

  local RC = Config.Radar or { range = 520, ping = 3 }
  local LINE, LINE_DIM = RGB(244, 246, 248), RGB(214, 220, 226)   -- 框、网格、字：白（原来是雷达绿）
  local FRIEND, FOE = TH.C.FRIEND, TH.C.FOE
  local MS = mobile and 122 or 216   -- 手机：左上，往下是开车的方向键，小一点免得压着
  local box = P.miniBox
  local BOX_BG0 = box.BackgroundColor3
  box.AnchorPoint = mobile and V2(0, 0) or V2(1, 0)
  box.Position = mobile and UDim2.new(0, 16, 0, 118) or UDim2.new(1, -18, 0, 18)
  box.Size = UDim2.fromOffset(MS, MS)
  local function boxBg() box.BackgroundColor3 = Map.DESERT and RGB(86, 70, 50) or RGB(22, 36, 50) end   -- 地图外面：海岛是深海的蓝，沙漠是暗沙色
  boxBg()
  if G.onMap then G.onMap(boxBg) end
  box.BackgroundTransparency = 0.12
  do
    local c = Instance.new("UICorner")
    c.CornerRadius = UDim.new(0, 3)
    c.Parent = box
  end
  ui.stroke(box, RGB(6, 7, 8), 1, 0.25)
  -- 边框（12-27）：原来是一圈 1.5 像素的白线。换成垫在后面的一块熏黑底牌，四边露出 4 像素、带软阴影；小地图挪到哪、多大它就跟到哪，
  --   飞机的圆盘（圆角一半）不要
  do
    local M = 4
    local plate = ui.frame(box.Parent, UDim2.new(), nil, WHITE, 1)
    plate.Name = "MiniPlate"
    plate.ZIndex = box.ZIndex - 1
    K.back(plate, "hud", { spread = 14, shadowT = 0.5 })
    local corner = box:FindFirstChildOfClass("UICorner")
    local function follow()
      local round = corner.CornerRadius.Scale > 0.1
      plate.Visible = box.Visible and not round
      if box.Parent and plate.Parent ~= box.Parent then plate.Parent = box.Parent end
      local a, p, z = box.AnchorPoint, box.Position, box.Size
      plate.AnchorPoint = a
      plate.Position = UDim2.new(p.X.Scale, p.X.Offset + (a.X * 2 - 1) * M, p.Y.Scale, p.Y.Offset + (a.Y * 2 - 1) * M)
      plate.Size = UDim2.new(z.X.Scale, z.X.Offset + M * 2, z.Y.Scale, z.Y.Offset + M * 2)
    end
    for _, k in ipairs({ "AnchorPoint", "Position", "Size", "Visible" }) do box:GetPropertyChangedSignal(k):Connect(follow) end
    box.AncestryChanged:Connect(follow)   -- 开镜时整块挪到瞄准镜那一层
    corner:GetPropertyChangedSignal("CornerRadius"):Connect(follow)
    follow()
  end
  local hudLayout = { radarRight = not mobile, radarX = mobile and 16 or 18, radarY = mobile and 118 or 18, radarSize = MS }
  G.hudLayout = hudLayout
  -- 手机横屏分三列。小地图和菜单在左上，信息板在右上，左右两组触控留在下方。
  -- 输入区域跟着各自的容器一起缩放，地图没有透明热区盖在方向键上。
  local function fitMobile(vp, driving)
    local left, right = 12, 12
    if not mobile then return left, right end
    local pad = G.touchDriveUI
    local nv = P.hud:FindFirstChild("VehicleNightVision")
    if not driving then
      hudLayout.radarX, hudLayout.radarY, hudLayout.radarSize = 16, 118, MS
      if P.boardBtn then P.boardBtn.Position = UDim2.fromOffset(16, 70) end
      if nv then nv.Position, nv.Size = UDim2.new(1, -78, 0, 140), UDim2.fromOffset(52, 44) end
      if vp.Y < 360 and vp.X > vp.Y then right = G.infantryTouchWidth or 164 end
    else
      local side = math.clamp(math.floor(vp.X * 0.29), 148, 230)
      left, right = side, side
      local narrow = vp.X < 510
      if narrow then left, right = 10, 10 end
      local mapSize = math.clamp(math.floor(vp.Y * 0.32), 82, math.min(122, side - 64))
      local mapY = narrow and 100 or 50
      hudLayout.radarX, hudLayout.radarY, hudLayout.radarSize = 8, mapY, mapSize
      if P.boardBtn then P.boardBtn.Position = UDim2.fromOffset(mapSize + 12, mapY) end
      if nv then
        nv.Position = UDim2.fromOffset(mapSize + 12, mapY + 40)
        nv.Size = UDim2.fromOffset(44, 42)
      end
      local function place(node, x, y, scale)
        if not node then return end
        local sc = node:FindFirstChildOfClass("UIScale")
        if not sc then sc = Instance.new("UIScale") sc.Parent = node end
        sc.Scale = scale
        node.AnchorPoint = V2(0, 0)
        node.Position = UDim2.fromOffset(x, y)
      end
      local infoScale = (side - 14) / 254
      place(P.crewPanel, vp.X - side + 6, narrow and 100 or 6, infoScale)
      if pad then
        local ls = math.min(1, (vp.X * 0.36) / 250, (vp.Y - mapSize - 68) / 170)
        local rs = math.min(1, (vp.X * 0.33) / 252, (vp.Y - 104 - 96 * infoScale) / 240)
        ls, rs = math.max(0.5, ls), math.max(0.5, rs)
        place(pad[1], 4, vp.Y - 10 - 170 * ls, ls)
        place(pad[2], vp.X - 8 - 240 * rs, vp.Y - 92 - 210 * rs, rs)
      end
    end
    box.Position = UDim2.fromOffset(hudLayout.radarX, hudLayout.radarY)
    box.Size = UDim2.fromOffset(hudLayout.radarSize, hudLayout.radarSize)
    return left, right
  end
  local scoreViewport, scoreRight, scoreDriving, compactScore
  local function layoutScore(viewport)
    local edge = 12
    local right = hudLayout.radarRight and (hudLayout.radarX + hudLayout.radarSize + edge) or edge
    local driving = mobile and G.drive ~= nil and not G.fly
    if (scoreViewport == viewport and scoreRight == right and scoreDriving == driving) or viewport.X < 1 then return end
    scoreViewport, scoreRight, scoreDriving = viewport, right, driving
    if mobile then edge, right = fitMobile(viewport, driving) end
    local room = math.max(1, viewport.X - edge - right)
    local hs = math.clamp(viewport.Y / 720, mobile and 0.8 or 0.85, 1.7)   -- 跟着窗口高低走
    compactScore = room < BW * hs * 0.8
    local bw = compactScore and BW0 or BW
    local sc = math.max(0.6, math.min(hs, room / bw))
    local width = bw * sc
    local center = math.max(edge + width / 2, math.min(viewport.X / 2, viewport.X - right - width / 2))
    topScale.Scale = sc
    top.Size = UDim2.fromOffset(bw, BH)
    top.Position = UDim2.fromOffset(center, mobile and 4 or 8)
    for _, sx in ipairs({ -1, 1 }) do
      local s = sides[sx]
      s.barBg.Visible = not compactScore
      s.score.Position = UDim2.new(0.5, sx * (WELL / 2 + (compactScore and 9 or (RAIL + 16))), 0.5, 0)
    end
    hudLayout.scoreBottom = top.Position.Y.Offset + (ZONE_Y + 22) * sc
  end
  -- 坦克瞄准镜的目镜黑框（Drive，DisplayOrder 5）会盖住半个小地图：开镜时小地图挪到上面一层（像战雷，瞄准镜里也看得到小地图）
  local radarTop = Instance.new("ScreenGui")
  radarTop.Name = "RadarTop"
  radarTop.ResetOnSpawn = false
  radarTop.IgnoreGuiInset = true
  radarTop.DisplayOrder = 7
  radarTop.Parent = me:WaitForChild("PlayerGui")
  if P.feed and not mobile then P.feed.Position = UDim2.new(1, -16, 0, 18 + MS + 14) end
  -- 雷达范围跟着坐的东西变（用户：飞机的雷达有点近）：步兵 RC.range，地面载具 RC.veh，直升机 RC.heli，固定翼 RC.jet；换的时候慢慢缩放
  local curR = RC.range
  local hudMapHid = false   -- 训练场里把小地图收起来了（出来时放回去）
  local headHid = false     -- 飞机的圆图（机头朝上的灰盘，G.miniHeadUp）开着：地图底图收起来了
  local function wantRange()
    local f = G.fly
    if f and f.d then return (f.d.kind == "jet") and (RC.jet or 9000) or (RC.heli or 4000) end
    if G.drive then return RC.veh or 900 end
    return RC.range
  end
  local MAPW = 6100 * ((G.Map and G.Map.K) or 1)   -- 整张地图（6100 × K 格见方，MapUI；地图放大了 K 倍）：画多大让半边正好是雷达范围
  -- 网格：横竖各三道淡线（四等分），中间两道稍亮；四个角上一对短线的取景框
  for i = 1, 3 do
    local k = i / 4
    local a = (i == 2) and 0.82 or 0.9
    local lv = line(box, UDim2.new(0, 1, 1, 0), UDim2.fromScale(k, 0.5), LINE, a, V2(0.5, 0.5))
    lv.ZIndex = 18
    local lh = line(box, UDim2.new(1, 0, 0, 1), UDim2.fromScale(0.5, k), LINE, a, V2(0.5, 0.5))
    lh.ZIndex = 18
    lv.Name, lh.Name = "RadarDeco", "RadarDeco"   -- 开坦克时小地图变圆（TankHud）：方框式的网格、取景框、读数收起
  end
  for _, c in ipairs({ { 0, 0 }, { 1, 0 }, { 0, 1 }, { 1, 1 } }) do
    local ax = V2(c[1], c[2])
    local h = line(box, UDim2.fromOffset(12, 2), UDim2.new(c[1], c[1] == 0 and 4 or -4, c[2], c[2] == 0 and 4 or -4), LINE, 0.25, ax)
    local v = line(box, UDim2.fromOffset(2, 12), UDim2.new(c[1], c[1] == 0 and 4 or -4, c[2], c[2] == 0 and 4 or -4), LINE, 0.25, ax)
    h.ZIndex, v.ZIndex = 22, 22
    h.Name, v.Name = "RadarDeco", "RadarDeco"
  end
  local blipLayer = ui.frame(box, UDim2.fromScale(1, 1), nil, WHITE, 1)
  blipLayer.ZIndex = 20
  local arrow = txt(box, "▲", UDim2.fromOffset(14, 14), UDim2.fromScale(0.5, 0.5), 11, WHITE, Enum.Font.Roboto, V2(0.5, 0.5), nil, 0.3)
  arrow.ZIndex = 22
  -- 固定显示整张战区时（坦克）：自己是一个带视野的箭头，在图上走；平时（跟着人走的方框）还是正中间那个「▲」
  local selfMark = ui.frame(box, UDim2.fromOffset(2, 2), UDim2.fromScale(0.5, 0.5), WHITE, 1, V2(0.5, 0.5))
  selfMark.Name, selfMark.ZIndex, selfMark.Visible = "SelfMark", 22, false
  K.mapArrow(selfMark, 15)
  local north = txt(box, "N", UDim2.fromOffset(14, 14), UDim2.new(0.5, 0, 0, 4), 10, LINE, Enum.Font.Roboto, V2(0.5, 0), nil, 0.5)
  north.ZIndex = 22
  local heading = txt(box, "", UDim2.fromOffset(44, 14), UDim2.new(0.5, 0, 1, -4), 11, LINE, NUM, V2(0.5, 1), nil, 0.4)
  heading.ZIndex = 22
  local rangeL = txt(box, math.floor(RC.range / M_PER + 0.5) .. "m", UDim2.fromOffset(52, 12), UDim2.new(1, -8, 1, -6), 9, LINE_DIM, NUM, V2(1, 1), Enum.TextXAlignment.Right, 0.6)
  rangeL.ZIndex = 22
  north.Name, heading.Name, rangeL.Name = "RadarDeco", "RadarDeco", "RadarDeco"
  -- 12-04（去卡通感）：战雷式对局（玩家不当步兵）里，小地图是方框的时候（还没上车、吊舱画面……）四角的括号、网格、「180°」「186m」读数不画——
  --   这些是老的步兵模式那套「雷达」装饰。TechUI 定了 G.hangarActive 以后查一次（开车时 TankHud 自己管：见它的 deco）
  task.delay(1.5, function()
    if G.hangarActive and G.hangarActive() and not (G.tankHudDocked and G.tankHudDocked()) then
      for _, c in ipairs(box:GetChildren()) do
        if c.Name == "RadarDeco" and c:IsA("GuiObject") then c.Visible = false end
      end
    end
  end)
  -- 战雷式的小地图（12-04 用户「弄ui」「ui 全部百分百还原」；开坦克时 TankHud 把小地图挪到右下角、设 G.miniFixed）：
  --   整张战区固定显示（不跟着人走），10 × 10 的网格，行 A～J 写在左边、列 1～10 写在上边（同 B 键大地图 WtMap 的格子、G.mapGridRef），
  --   自己那个箭头在地图上走。平时收着
  --   （官方文档那几张截图：数字 1～10 写在图里最上面一排、每列正中；字母写在图里最左边一列、每行正中，A 那一格是「1」不写字母；
  --     图上的网格线是地图自己的那层（WtComms 的 WtGrid，10 × 10），这里只写字）
  local wtGrid = ui.frame(box, UDim2.fromScale(1, 1), nil, WHITE, 1)
  wtGrid.Name = "WtGrid"
  wtGrid.ZIndex = 21
  wtGrid.Visible = false
  local wtGridLabs = {}
  do
    local ROWS = { "A", "B", "C", "D", "E", "F", "G", "H", "I", "J" }
    for i = 1, 10 do
      local c = txt(wtGrid, tostring(i), UDim2.fromScale(0.1, 0.068), UDim2.fromScale((i - 1) / 10, 0), 10, WHITE, TH.F.num, V2(0, 0), nil, 0.6)
      c.Name = "Col_" .. i
      c.ZIndex = 21
      c.TextTransparency = 0.22
      table.insert(wtGridLabs, c)
      if i > 1 then
        local r = txt(wtGrid, ROWS[i], UDim2.fromScale(0.068, 0.1), UDim2.fromScale(0, (i - 1) / 10), 10, WHITE, TH.F.num, V2(0, 0), nil, 0.6)
        r.Name = "Row_" .. ROWS[i]
        r.ZIndex = 21
        r.TextTransparency = 0.22
        table.insert(wtGridLabs, r)
      end
    end
  end

  -- 亮点（对象池）：kind inf 圆点 / veh 方块 / air 菱形 / ping 红圈
  local pool, used = {}, 0
  local function blip()
    used += 1
    local b = pool[used]
    if not b then
      local f = Instance.new("Frame")
      f.AnchorPoint = V2(0.5, 0.5)
      f.BorderSizePixel = 0
      f.ZIndex = 21
      f.Parent = blipLayer
      local c = Instance.new("UICorner")
      c.Parent = f
      local st = Instance.new("UIStroke")
      st.Thickness = 1
      st.Parent = f
      b = { f = f, c = c, st = st }
      pool[used] = b
    end
    b.f.Visible = true
    return b
  end
  -- 战雷式的兵种图标（WtIcons.lua，用户 12-01「图标也和战雷对其」）：车、飞机、直升机、船按兵种画剪影（轻坦 / 中坦 / 歼击车 / 防空车、
  --   战斗机 / 攻击机 / 轰炸机、直升机、船），颜色按敌我；不跟着车头转（战雷的小地图也是这样）。步兵照旧小圆点，开枪的红圈照旧
  local GLYPH = 13
  local function shape(b, kind, col, alpha, cls)
    -- 这个点上一帧画的就是这样（同一种、同色、同透明度、同兵种）：不再把大小、圆角、描边、图标颜色写一遍（12-02 卡顿排查：
    --   小地图上每个点每帧都调；自己人的点一直不变，敌人的点透明度一明一暗照旧每帧画）。标记点（ping）画完外面还改大小：它的透明度每帧都变，不会跳过
    if b.sk == kind and b.sc == col and b.sa == alpha and b.scls == cls then return end
    b.sk, b.sc, b.sa, b.scls = kind, col, alpha, cls
    local f = b.f
    if cls and kind ~= "inf" and kind ~= "ping" and G.unitGlyph then
      f.Size = UDim2.fromOffset(GLYPH, GLYPH)
      f.Rotation = 0
      f.BackgroundTransparency = 1
      b.st.Transparency = 1
      if b.g then G.unitGlyphSet(b.g, cls, GLYPH, col) else b.g = G.unitGlyph(f, cls, GLYPH, col, "Glyph") end
      G.unitGlyphColor(b.g, col, alpha)
      b.g.Visible = true
      return
    end
    if b.g then b.g.Visible = false end
    if kind == "ping" then
      f.Size = UDim2.fromOffset(12, 12)
      f.Rotation = 0
      b.c.CornerRadius = UDim.new(0.5, 0)
      f.BackgroundTransparency = 1
      b.st.Color, b.st.Transparency, b.st.Thickness = col, alpha, 1.5
      return
    end
    local sz = (kind == "inf") and 5 or 7
    f.Size = UDim2.fromOffset(sz, sz)
    f.Rotation = (kind == "air") and 45 or 0
    b.c.CornerRadius = (kind == "inf") and UDim.new(0.5, 0) or UDim.new(0, 1)
    f.BackgroundColor3, f.BackgroundTransparency = col, alpha
    b.st.Color, b.st.Transparency, b.st.Thickness = Color3.new(0, 0, 0), 0.4 + alpha * 0.6, 1
  end

  -- 雷达里的东西：真人（角色带 Team）、实体（workspace.Ents：机器人、车、飞机、船；工事、地雷不上雷达）
  local CAT = { inf = "inf", light = "veh", armor = "veh", ship = "veh", air = "air" }
  local contacts = {}      -- { pos, team, kind, model }
  local seenT = {}         -- 敌人 → 最近一次看见（视线里）的时刻
  -- 历史 / 全真模式（workspace 属性 WtMode = rb / sb，用户 11-25「全部都做」①）：小地图上的敌人只画自己看得见的、
  --   队友看得见的、被侦察标记的——服务器 WtMatch.lua 每 0.5 秒发一次这一队看得见的实体号（fx teamSeen）
  local teamSeen = {}      -- 实体号 → 到什么时候还算看得见
  local teamSpot = {}      -- 实体号 → 到什么时候还算被侦察 / 标记着（小地图只画这些）
  local teamSeenAt = -99   -- 最近一次收到的时刻
  -- 炮兵视角（ArtyView.lua）问：这辆敌车全队看不看得见；最近 3 秒有没有收到过（PvE 不发）
  G.teamSeenId = function(id) return (teamSeen[id] or 0) > os.clock() end
  G.teamSpotId = function(id) return (teamSpot[id] or 0) > os.clock() end
  G.teamSeenFresh = function() return os.clock() - teamSeenAt < 3 end
  G.R.Fx.OnClientEvent:Connect(function(list)
    if type(list) ~= "table" then return end
    for _, e in ipairs(list) do
      if type(e) == "table" and e.k == "teamSeen" and type(e.ids) == "table" then
        local till = os.clock() + 1.6
        for _, id in ipairs(e.ids) do teamSeen[id] = till end
        if type(e.sp) == "table" then for _, id in ipairs(e.sp) do teamSpot[id] = till end end
        teamSeenAt = os.clock()
      end
    end
  end)
  local losT = {}          -- 敌人 → 下次查视线的时刻
  local pings = {}         -- 敌人开枪的地方：{ pos, t }
  local rayP = RaycastParams.new()
  rayP.FilterType = Enum.RaycastFilterType.Exclude
  local scanT, purgeT = 0, 5
  local function myEnt(m)
    local d = G.drive
    if d and d.em == m then return true end
    local uid = me.UserId
    return m:GetAttribute("Driver") == uid or m:GetAttribute("Pilot") == uid or m:GetAttribute("Gunner") == uid
  end
  local function scan(center, mine)
    table.clear(contacts)
    local R = curR * 1.04   -- 方框：横竖各在半边宽以内（角上比边上远）
    local function add(pos, team, kind, model)
      local dx, dz = pos.X - center.X, pos.Z - center.Z
      if math.abs(dx) <= R and math.abs(dz) <= R then table.insert(contacts, { pos = pos, team = team, kind = kind, model = model }) end
    end
    for _, pl in ipairs(Players:GetPlayers()) do
      local ch = pl.Character
      local hrp = ch and ch:FindFirstChild("HumanoidRootPart")
      local hum = ch and ch:FindFirstChildOfClass("Humanoid")
      if pl ~= me and hrp and hum and hum.Health > 0 then
        add(hrp.CFrame.Position, ch:GetAttribute("Team") or pl:GetAttribute("Side"), "inf", ch)
      end
    end
    local ents = workspace:FindFirstChild("Ents")
    for _, m in ipairs(ents and ents:GetChildren() or {}) do
      local kind = CAT[m:GetAttribute("Cat") or ""]
      local root = m.PrimaryPart or m:FindFirstChild("Root")
      if kind and root and not m:GetAttribute("Wreck") and (m:GetAttribute("Hp") or 1) > 0 and not myEnt(m) then
        add(root.CFrame.Position, m:GetAttribute("Team"), kind, m)
      end
    end
  end
  -- 敌人看不看得见：从镜头往它身上打一条线，先打到它自己（或者比它远的东西）就算看见
  local function visible(c, from)
    local to = c.pos + Vector3.new(0, 1.5, 0)
    local d = to - from
    local ex = { me.Character }
    if G.drive and G.drive.em then table.insert(ex, G.drive.em) end
    rayP.FilterDescendantsInstances = ex
    local hit = workspace:Raycast(from, d, rayP)
    return (not hit) or (c.model and hit.Instance:IsDescendantOf(c.model)) or (hit.Position - from).Magnitude > d.Magnitude - 3
  end
  -- 服务器发的开枪特效（Fx.lua）：敌人没消音的枪 → 雷达上开枪的地方闪一个红圈
  function G.radarShot(pos, team, quiet)
    if quiet or not pos or not team or team == me:GetAttribute("Side") then return end
    table.insert(pings, { pos = pos, t = os.clock() })
    if #pings > 40 then table.remove(pings, 1) end
  end
  G.radarContacts = function() return contacts end   -- 测试用
  G.radarShown = {}                                   -- 测试用：这一帧画出来的 { team, kind, enemy }

  ---------------------------------------------------------------- 小队（小地图右边）

  local squad = ui.frame(P.hud, UDim2.fromOffset(250, 150), UDim2.new(0, 22, 1, -18), RGB(0, 0, 0), 1, V2(0, 1))   -- 左下角（小地图搬到右上了）
  squad.Name = "Squad"
  squad.Visible = not mobile
  local sqHead = txt(squad, "", UDim2.new(1, 0, 0, 16), UDim2.fromOffset(0, 0), 13, WHITE, Enum.Font.Roboto, nil, Enum.TextXAlignment.Left, 0.6)
  local rows = {}
  for i = 1, 5 do
    local y = 24 + (i - 1) * 25
    local mark = ui.frame(squad, UDim2.fromOffset(6, 6), UDim2.fromOffset(4, y + 7), teamColor("atk"), 0, V2(0.5, 0.5))
    mark.Rotation = 45
    local nm = txt(squad, "", UDim2.fromOffset(200, 16), UDim2.fromOffset(16, y), 13, TEXT, Enum.Font.Roboto, nil, Enum.TextXAlignment.Left, 0.7)
    nm.TextTruncate = Enum.TextTruncate.AtEnd
    local hb = line(squad, UDim2.fromOffset(170, 1), UDim2.fromOffset(16, y + 18), WHITE, 0.82)
    local hf = line(hb, UDim2.new(1, 0, 0, 2), UDim2.fromScale(0, 0.5), WHITE, 0, V2(0, 0.5))
    local dead = txt(squad, "", UDim2.fromOffset(60, 16), UDim2.fromOffset(196, y), 11, RGB(230, 96, 84), Enum.Font.Roboto, nil, Enum.TextXAlignment.Left, 0.7)
    rows[i] = { mark = mark, nm = nm, hb = hb, hf = hf, dead = dead }
  end

  ---------------------------------------------------------------- 右下武器、弹药

  local wp = ui.frame(P.hud, UDim2.fromOffset(280, 64), mobile and UDim2.new(1, -260, 1, -62) or UDim2.new(1, -28, 1, -16), RGB(0, 0, 0), 1, V2(1, 1))   -- 手机：让开右下的开火按钮、下面的武器栏
  wp.Name = "Weapon"
  local wName = txt(wp, "", UDim2.new(1, 0, 0, 18), nil, 15, TEXT, NUM, nil, Enum.TextXAlignment.Right, 0.7)
  local wAmmo = txt(wp, "", UDim2.new(1, 0, 0, 40), UDim2.new(0, 0, 1, 0), 36, WHITE, NUM, V2(0, 1), Enum.TextXAlignment.Right, 0.6)
  wAmmo.RichText = true

  ---------------------------------------------------------------- 目标说明（第一次出生时）

  local tipW = mobile and 330 or 500
  local tip = ui.frame(P.hud, UDim2.fromOffset(tipW, 168), UDim2.new(mobile and 0.42 or 0.5, 0, 0, BH + (mobile and 10 or 24)), RGB(8, 10, 12), 0.12, V2(0.5, 0))   -- 手机：让开右边的按钮
  tip.Name = "Tips"
  tip.Visible = false
  local tipTitle = txt(tip, "", UDim2.new(1, -120, 0, 20), UDim2.fromOffset(20, 16), 16, WHITE, Enum.Font.Roboto, nil, Enum.TextXAlignment.Left, 1)
  local tipPage = txt(tip, "", UDim2.fromOffset(80, 16), UDim2.new(1, -20, 0, 18), 11, MUTE, Enum.Font.Roboto, V2(1, 0), Enum.TextXAlignment.Right, 1)
  local NT = 4
  local segs = {}
  for k = 1, NT do
    segs[k] = line(tip, UDim2.new(1 / NT, -3, 0, 2), UDim2.new((k - 1) / NT, 0, 0, 48), WHITE, 0.8)
  end
  local tipBody = ui.label(tip, "", UDim2.new(1, -40, 0, 54), UDim2.fromOffset(20, 60), 13, TEXT, Enum.Font.Roboto, nil, Enum.TextXAlignment.Left)
  tipBody.TextYAlignment = Enum.TextYAlignment.Top
  line(tip, UDim2.new(1, -40, 0, 1), UDim2.new(0, 20, 1, -46), WHITE, 0.88)
  local function keyChip(parent, x, anchorX)
    local b = Instance.new("TextButton")
    b.Size = UDim2.fromOffset(120, 26)
    b.Position = UDim2.new(anchorX, x, 1, -14)
    b.AnchorPoint = V2(anchorX, 1)
    b.BackgroundTransparency = 1
    b.Text = ""
    b.Parent = parent
    local k = ui.frame(b, UDim2.fromOffset(46, 20), UDim2.new(anchorX, 0, 0.5, 0), RGB(40, 44, 48), 0.2, V2(anchorX, 0.5))
    local kl = txt(k, "", UDim2.fromScale(1, 1), nil, 9, TEXT, Enum.Font.Roboto, nil, nil, 1)
    local wl = txt(b, "", UDim2.fromOffset(66, 20), UDim2.new(anchorX, (anchorX == 0) and 54 or -54, 0.5, 0), 12, TEXT, Enum.Font.Roboto, V2(anchorX, 0.5),
      (anchorX == 0) and Enum.TextXAlignment.Left or Enum.TextXAlignment.Right, 1)
    return b, kl, wl
  end
  local closeB, closeK, closeW = keyChip(tip, 20, 0)
  local nextB, nextK, nextW = keyChip(tip, -20, 1)
  -- 12-04 用户「文字太尴尬了」：第一次出生不再弹「目标与据点」那四页说明（G.hudTips = true 才出）
  local tipI, tipDone = 1, G.hudTips ~= true
  local function tipText(i)
    if i == 1 then return T("faction." .. ((G.S and G.S.team) or "atk") .. ".desc") end
    return T("hud.tip." .. i)
  end
  local function showTip()
    tipTitle.Text = T("hud.tip.title")
    tipPage.Text = T("hud.tip.page", tipI, NT)
    tipBody.Text = tipText(tipI)
    for k, s in ipairs(segs) do s.BackgroundTransparency = (k <= tipI) and 0 or 0.8 end
    closeK.Text, closeW.Text = T("hud.key.back"), T("hud.tip.close")
    nextK.Text, nextW.Text = T("hud.key.enter"), (tipI < NT) and T("hud.tip.next") or T("hud.tip.close")
  end
  local function closeTip()
    tipDone = true
    tip.Visible = false
  end
  local function nextTip()
    if tipI >= NT then closeTip() return end
    tipI += 1
    showTip()
  end
  closeB.Activated:Connect(closeTip)
  nextB.Activated:Connect(nextTip)
  UIS.InputBegan:Connect(function(io, gp)
    if gp or not tip.Visible then return end
    if io.KeyCode == Enum.KeyCode.Return then nextTip()
    elseif io.KeyCode == Enum.KeyCode.Backspace then closeTip() end
  end)
  local tipT0 = nil

  ---------------------------------------------------------------- 每帧

  local function fmtTime(s)
    s = math.max(0, math.floor(s or 0))
    return string.format("%02d:%02d", s // 60, s % 60)
  end
  -- 028 / 900：前面补的 0 暗一点
  local function padNum(n, dim)
    local s = string.format("%03d", math.max(0, n))
    local lead = string.match(s, "^0*")
    if #lead == #s then lead = string.sub(s, 1, #s - 1) end
    local rest = string.sub(s, #lead + 1)
    return (#lead > 0 and ('<font color="' .. dim .. '">' .. lead .. "</font>") or "") .. rest
  end
  local sqT, gT = 0, 0
  local function squadOf(team)
    local list = {}
    for _, pl in ipairs(Players:GetPlayers()) do
      if pl:GetAttribute("Side") == team then table.insert(list, pl) end
    end
    table.sort(list, function(a, b) return a.UserId < b.UserId end)
    local idx = table.find(list, me) or 1
    local g = (idx - 1) // 5
    local out = {}
    for i = g * 5 + 1, math.min(#list, g * 5 + 5) do table.insert(out, list[i]) end
    return out, g + 1
  end

  function G.stepHud(dt)
    local cam = workspace.CurrentCamera
    if cam then layoutScore(cam.ViewportSize) end
    local S = G.S
    local deployOn = G.menuOpen ~= nil and G.menuOpen() and not (G.hangarOpen and G.hangarOpen())
    -- 比分条：战斗中和部署界面都有；选阵营、结算、开服加载时不显示
    -- 试驾场（用户 11-25 晚「训练场为什么会有……一堆乱七八糟的据点占领啥的」）：比分条、据点菱形、地图上的据点字母都不画
    local td = G.inTestDrive and G.inTestDrive()
    -- 12-27：坦克的炮长镜里什么都不压（比分、据点、世界里的据点标记都收起来），真镜子里只有分划和读数；防空车的镜子照旧
    local dv = G.drive
    local inSight = dv ~= nil and dv.sight == true and dv.d ~= nil and dv.d.cat ~= "aa" and G.gunSightReal ~= nil and G.gunSightReal()
    top.Visible = not inSight and S ~= nil and S.picked ~= false and not G.factionOpen and (S.phase == "battle" or S.phase == "prep")
      and (S.progress or 1) >= 1 and (P.hud.Visible or deployOn) and not td and not (G.wtMapOpen and G.wtMapOpen())
    if not S or not top.Visible then
      for _, m in pairs(marks) do m.bb.Enabled = false end
      tip.Visible = false
      if not S then return end
    end
    local mine = S.team or "atk"
    local foe = other(mine)
    local pts = S.points or {}
    local conq = S.mode == "conquest"
    -- 比分条、计时、目标、据点菱形只跟服务器推的战况（G.S，一秒两次）有关：没来新的就不每帧重算、重写
    --   （11-27 M3 丝滑：原来每帧建表、拼富文本、写几十个界面属性）；在争的据点那圈闪烁照旧每帧
    local side = me:GetAttribute("Side")
    local fresh = S ~= hudS or G.lang ~= hudKey[1] or compactScore ~= hudKey[2] or side ~= hudKey[3]
    hudS, hudKey[1], hudKey[2], hudKey[3] = S, G.lang, compactScore, side
    if fresh then
      -- 比分：手里的据点数
      local held = { atk = 0, def = 0 }
      local inZone, present = nil, {}
      for i, s in ipairs(pts) do
        held[s.owner] = (held[s.owner] or 0) + 1
        if s.id == S.captureZone and s.act and not s.locked then inZone = s end
        present[s.id] = i
      end
      -- 统治只有三个目标，征服只有一个。清掉上一局的图标和进度，按本局顺序居中。
      for id, d in pairs(diamonds) do
        local index = present[id]
        d.f.Visible = index ~= nil
        if index then d.f.Position = UDim2.new(0.5, (index - (#pts + 1) / 2) * PITCH, 0, ROW_Y)
        elseif marks[id] then marks[id].bb.Enabled = false end
      end
      local n = math.max(1, #pts)
      -- 分阶段突破：攻方那头是兵力（剩多少、细线按开局的比例），守方那头还是手里的据点数
      local tk = S.tickets
      for sx, t in pairs({ [-1] = mine, [1] = foe }) do
        local s = sides[sx]
        local c = teamColor(t)
        local v, full, low   -- 数、满是多少、剩多少算告急
        if conq then   -- 征服：两边都是兵力
          v = (t == "atk") and (S.tickets or 0) or (S.ticketsDef or 0)
          full, low = math.max(S.ticketsMax or v, 1), 60
        elseif t == "atk" and tk then
          v, full, low = tk, math.max(S.ticketsMax or tk, 1), 30
        else
          v, full = held[t] or 0, n
        end
        s.score.Text = tostring(v)
        s.score.TextColor3 = (low and v <= low and t == mine) and TH.C.BAD:Lerp(WHITE, 0.2) or c:Lerp(WHITE, 0.55)
        setRail(s, v / full, c)
      end
      -- 12-04 用户「文字太尴尬了」：顶栏只留两边的数、计时、据点字母——阵营名、「兵力」、「阶段 1/5 · 地名」、「进攻 A 地名」都不写
      --   （哪边是自己看颜色和左右；现在打哪个点看亮着的字母）；准备阶段、加时各留两个字
      if S.phase == "prep" then
        timer.Text = fmtTime(S.left)
        mode.Text = T("hud.prep")
      elseif S.ot then timer.Text = fmtTime(S.ot) mode.Text = T("hud.ot")
      else timer.Text = fmtTime(S.left) mode.Text = "" end
      mode.Position = UDim2.new(0.5, -(#pts + 1) / 2 * PITCH + 6, 0, ROW_Y)
      meter.Visible, zonePlate.Visible = inZone ~= nil, inZone ~= nil
      if inZone then showZone(inZone, mine, conq) else goal.Text = "" end
    end   -- fresh
    if fresh then
      for _, s in ipairs(pts) do
        if diamonds[s.id] then pointLook(diamonds[s.id], s, mine, conq) end
        if marks[s.id] then pointLook(marks[s.id].pt, s, mine, conq) end
      end
    end
    local t = os.clock()
    if not P.hud.Visible or not cam then return end
    -- 世界里的据点：没拿下的才标
    gT -= dt
    local cp = cam.CFrame.Position
    for _, s in ipairs(pts) do
      local m = marks[s.id]
      if m then
        if not m.ok and gT <= 0 and m.tries < 30 then
          m.tries += 1
          ground(m)
        end
        local on = top.Visible and not s.locked and s.act ~= false and not G.scopeOn and s.id ~= S.captureZone
        if m.bb.Enabled ~= on then m.bb.Enabled = on end   -- 每帧都走这里：变了才写（12-02）
        if on then
          local dd = (Vector3.new(m.x, cp.Y, m.z) - cp).Magnitude / M_PER
          local dt2 = (dd >= 995) and string.format("%.1f km", dd / 1000) or (math.floor(dd / 10 + 0.5) * 10 .. " m")
          if m.dist.Text ~= dt2 then m.dist.Text = dt2 end
        end
      end
    end
    if gT <= 0 then gT = 2 end
    -- 雷达：跟着人走、北朝上
    local root = G.mapRoot
    local ch = me.Character
    local hrp = ch and ch:FindFirstChild("HumanoidRootPart")
    local pos = hrp and hrp.CFrame.Position or cp
    -- 视线从自己的眼睛（开车时从镜头）往外打：第三人称的镜头可能在墙外头
    local head = ch and ch:FindFirstChild("Head")
    local eye = (head and not G.drive) and head.CFrame.Position or cp
    -- 固定显示整张战区（战雷式，G.miniFixed）：中心是战区正中、半边就是半张图；平时跟着人走、范围按坐的东西
    local fixed = G.miniFixed == true and G.mapWorld ~= nil
    local center = pos
    if fixed then
      local cx, cz = G.mapWorld(0.5, 0.5)
      center = Vector3.new(cx, pos.Y, cz)
      curR = (G.mapSpan or MAPW) / 2
    else
      curR += (wantRange() - curR) * math.min(1, dt * 3)
    end
    if wtGrid.Visible ~= fixed then wtGrid.Visible = fixed end
    local MSn = box.Size.X.Offset   -- 小地图现在多宽（挪到别处时大小不一样：TankHud）
    if MSn < 8 then MSn = MS end
    if fixed and wtGrid:GetAttribute("W") ~= MSn then   -- 坐标字的大小跟着小地图（截图：图宽 325、字 15 像素）
      wtGrid:SetAttribute("W", MSn)
      local ts = math.max(8, math.floor(MSn * 0.046 + 0.5))
      for _, l in ipairs(wtGridLabs) do l.TextSize = ts end
    end
    rangeL.Text = (curR >= 2000 * M_PER) and string.format("%.1fkm", curR / M_PER / 1000) or (math.floor(curR / M_PER + 0.5) .. "m")
    -- 整张图多宽按 MapUI 现在的范围（G.mapSpan）：沙漠 ±EXT 比海岛宽两倍多，原来按海岛的 6100 × K 算，沙漠的小地图比雷达范围小了一截、亮点和地图对不上
    local ZOOM = (G.mapSpan or MAPW) * (MSn / 2) / curR
    -- 训练场（Zones.RANGE，十万格外的另一张图）：小地图那张是战场的图，在训练场里收起来（雷达的亮点照旧）
    local Zn = G.Map and G.Map.Zones
    if root and Zn then
      if Zn.inRange(pos.X, pos.Z) then
        root.Visible = false
        hudMapHid = true
      elseif hudMapHid then
        hudMapHid = false
        root.Visible = not G.scopeOn
      end
    end
    if root and (root.Parent == box or (P.miniClip ~= nil and root.Parent == P.miniClip)) and G.mapUV then
      G.mapTheme("mini")
      local u, v = G.mapUV(center.X, center.Z)
      root.AnchorPoint = V2(0, 0)
      root.Size = UDim2.fromOffset(ZOOM, ZOOM)
      root.Position = UDim2.new(0.5, -u * ZOOM, 0.5, -v * ZOOM)
    elseif root then
      G.mapTheme("map")
    end
    local lv = cam.CFrame.LookVector
    local hdg = (math.deg(math.atan2(lv.X, -lv.Z)) + 360) % 360   -- 北 = −Z（地图上方）
    heading.Text = string.format("%03d°", math.floor(hdg + 0.5) % 360)
    arrow.Rotation = hdg
    if fixed then selfMark.Rotation = hdg end
    -- 12-05 飞机的圆图照战雷官方空战截图（维基「Airborne radars」那篇）：机头朝上、整张盘跟着机头转（TankHud 设 G.miniHeadUp、G.miniDialHdg），
    --   半透明的灰盘、没有地图底图——亮点按机头方向转过去摆。坦克的固定大图、别的情况照旧北朝上
    local headUp = G.miniHeadUp == true and not fixed
    local hsin, hcos = 0, 1
    if headUp then
      local a = -math.rad(G.miniDialHdg or hdg)
      hsin, hcos = math.sin(a), math.cos(a)
    end
    if headUp ~= headHid then
      headHid = headUp
      if root then root.Visible = (not headUp) and not G.scopeOn and not hudMapHid end
      box.BackgroundColor3 = headUp and RGB(64, 72, 80) or BOX_BG0
      box.BackgroundTransparency = headUp and 0.45 or 1
    end
    do   -- 自己那个箭头：平时钉在正中；固定显示整张图时在地图上走
      local k = fixed and ((MSn / 2) / curR) or 0
      local ax, az = (pos.X - center.X) * k, (pos.Z - center.Z) * k
      if arrow.Position.X.Offset ~= ax or arrow.Position.Y.Offset ~= az then
        arrow.Position = UDim2.new(0.5, ax, 0.5, az)
        selfMark.Position = arrow.Position
      end
      if selfMark.Visible ~= fixed then selfMark.Visible, arrow.Visible = fixed, not fixed end
    end
    local now = os.clock()
    do   -- 开着坦克瞄准镜（战况表、战术平板没开）：小地图在目镜黑框上面
      local dv = G.myVeh
      local over = dv ~= nil and dv == G.drive and dv.sight == true
        and not (G.tacOpen and G.tacOpen()) and not (G.boardShown and G.boardShown())
      local want = over and radarTop or P.hud
      if box.Parent ~= want then box.Parent = want end
    end
    -- 亮点：0.1 秒收一次雷达范围里的东西；敌方步兵每个 0.3 秒查一次视线
    scanT -= dt
    local mine = me:GetAttribute("Side")
    if scanT <= 0 then
      scanT = 0.1
      scan(center, mine)
      purgeT -= 0.1
      if purgeT <= 0 then   -- 阵亡、消失了的模型不留在表里（长时间开着越积越多）
        purgeT = 5
        for mdl in pairs(seenT) do if not mdl.Parent then seenT[mdl] = nil end end
        for mdl in pairs(losT) do if not mdl.Parent then losT[mdl] = nil end end
      end
      local strictM = true   -- 只有历史（11-27）：车、飞机也要自己看得见才画
      for _, c in ipairs(contacts) do
        if c.team ~= mine and (c.kind == "inf" or strictM) and c.model and now >= (losT[c.model] or 0) then   -- 历史 / 全真：车、飞机也要自己看得见
          losT[c.model] = now + 0.3
          if visible(c, eye) then seenT[c.model] = now end
        end
      end
    end
    used = 0
    table.clear(G.radarShown)
    local px = (MSn / 2) / curR
    local function place(b, wpos)
      local dx, dz = (wpos.X - center.X) * px, (wpos.Z - center.Z) * px
      if headUp then dx, dz = dx * hcos - dz * hsin, dx * hsin + dz * hcos end   -- 机头朝上：整盘转过去
      b.f.Position = UDim2.new(0.5, dx, 0.5, dz)
    end
    local pulse = 0.08 + 0.14 * (0.5 + 0.5 * math.sin(now * 5))   -- 敌人的亮点轻轻地一明一暗（不靠扫描线也一眼看得到）
    local strict = true   -- 只有历史（11-27）
    for _, c in ipairs(contacts) do
      local enemy = c.team ~= mine
      local seenMe = c.model and now - (seenT[c.model] or -99) < 2
      local show
      if not enemy then show = true
      elseif strict then   -- 历史：只画被侦察 / 标记着的（12-02 晚，测试员对照战雷、用户转来：原来自己、队友看得见的也画）
        local id = c.model and c.model:GetAttribute("EntId")
        show = id ~= nil and (teamSpot[id] or 0) > now
      else show = RC.allEnemies or c.kind ~= "inf" or seenMe end
      if show then
        local b = blip()
        local cls = c.kind ~= "inf" and c.model and G.unitClass and G.unitClass(c.model) or nil
        shape(b, c.kind, enemy and FOE or FRIEND, enemy and pulse or 0.12, cls)
        place(b, c.pos)
        -- 12-06（用户「飞机小图标太假」）：飞机的兵种图标换成了俯视剪影（WtIcons.lua）——按它的航向转（盘跟着机头转时减去自己的航向）
        if b.g then
          local rot = 0
          if cls and G.unitTopView and G.unitTopView[cls] and b.g.Visible then
            local r = c.model and c.model:FindFirstChild("Root")
            local lv = r and r.CFrame.LookVector
            if lv and (lv.X * lv.X + lv.Z * lv.Z) > 1e-4 then
              rot = math.deg(math.atan2(lv.X, -lv.Z))
              if headUp then rot -= (G.miniDialHdg or hdg) end
            end
          end
          if b.g.Rotation ~= rot then b.g.Rotation = rot end
        end
        table.insert(G.radarShown, { team = c.team, kind = c.kind, enemy = enemy, cls = cls })
      end
    end
    for i = #pings, 1, -1 do
      local p = pings[i]
      local age = now - p.t
      if age > RC.ping then
        table.remove(pings, i)
      else
        local dx, dz = p.pos.X - center.X, p.pos.Z - center.Z
        if math.abs(dx) <= curR and math.abs(dz) <= curR then
          local b = blip()
          shape(b, "ping", FOE, math.clamp(age / RC.ping, 0, 1) * 0.9)
          b.f.Size = UDim2.fromOffset(8 + age * 6, 8 + age * 6)
          place(b, p.pos)
          table.insert(G.radarShown, { team = "ping", kind = "ping", enemy = true })
        end
      end
    end
    for i = used + 1, #pool do pool[i].f.Visible = false end
    -- 小队（0.25 秒一次）
    sqT -= dt
    if sqT <= 0 and not mobile then
      sqT = 0.25
      local list, gi = squadOf(mine)
      sqHead.Text = T("hud.squad", T("hud.squad." .. math.clamp(gi, 1, 8))) .. "  " .. #list .. "/5"
      local tc = teamColor(mine)
      for i, r in ipairs(rows) do
        local pl = list[i]
        local vis = pl ~= nil
        r.mark.Visible, r.nm.Visible, r.hb.Visible, r.dead.Visible = vis, vis, vis, vis
        if pl then
          local hum = pl.Character and pl.Character:FindFirstChildOfClass("Humanoid")
          local k = hum and math.clamp(hum.Health / math.max(1, hum.MaxHealth), 0, 1) or 0
          local alive = hum ~= nil and hum.Health > 0
          r.nm.Text = string.upper(pl.DisplayName)
          r.nm.TextColor3 = (pl == me) and WHITE or TEXT
          r.nm.Font = (pl == me) and Enum.Font.Roboto or Enum.Font.Roboto
          r.mark.BackgroundColor3 = tc
          r.hb.Visible = alive
          r.hf.Size = UDim2.new(k, 0, 0, 2)
          r.hf.BackgroundColor3 = (k > 0.35) and tc:Lerp(WHITE, 0.2) or RGB(235, 90, 70)
          r.dead.Text = alive and "" or T("hud.dead")
        end
      end
    end
    -- 武器、弹药
    local id, a = nil, nil
    if G.weaponNow then id, a = G.weaponNow() end
    local w = id and W[id]
    wp.Visible = w ~= nil and not G.drive
    if w then
      local name = T("weapon." .. id)
      if w.kind == "gun" then name = name .. "    [" .. T(w.auto and "hud.auto" or "hud.semi") .. "]" end
      wName.Text = name
      if w.kind == "heal" or w.kind == "repair" or w.kind == "spot" or w.kind == "breach" then
        wAmmo.Text = ""
      elseif a and a.r and a.r > 0 then
        wAmmo.Text = '<font size="18">' .. T("hud.reload") .. "</font>"
      elseif a then
        wAmmo.TextColor3 = ((a.n or 0) == 0) and RGB(235, 90, 70) or WHITE
        wAmmo.Text = padNum(a.n or 0, hex(FAINT)) .. '<font size="22" color="' .. hex(MUTE) .. '">/' .. (a.res and string.format("%03d", a.res) or "∞") .. "</font>"
      end
    end
    -- 目标说明：第一次出生后过一秒弹出来，一次进服只一次；开着战况表（Tab）时先让开
    local boardOn = G.boardShown ~= nil and G.boardShown()
    if not tipDone and S.alive and top.Visible and not (G.hangarActive and G.hangarActive()) then
      tipT0 = tipT0 or t
      local want = t - tipT0 > 1 and not boardOn and not (G.operationHudVisible and G.operationHudVisible()) and not G.tankHudActive
      if want and not tip.Visible then
        tip.Visible = true
        showTip()
      elseif not want and tip.Visible then
        tip.Visible = false
      end
    end
  end

  ---------------------------------------------------------------- 重新部署（H，服务器 Round.lua redeploy）：离当前目标多远（格），活着、开战了才算
  function G.objDist()
    local S = G.S
    local char = me.Character
    local hrp = char and char:FindFirstChild("HumanoidRootPart")
    if not (S and S.alive and S.phase == "battle" and hrp) then return nil end
    local best = nil
    for _, s in ipairs(S.points or {}) do
      if s.act ~= false and not s.locked then
        for _, p in ipairs(Map.POINTS) do
          if p.id == s.id then
            local pos = hrp.CFrame.Position
            local d = ((p.x - pos.X) ^ 2 + (p.z - pos.Z) ^ 2) ^ 0.5
            if not best or d < best then best = d end
          end
        end
      end
    end
    return best
  end
  -- 战雷式（不当步兵，TechUI.lua G.hangarActive）：在车里 / 飞机里长按 H 1.2 秒 = 回机库（Tech.lua treeLeave：车收走、人回机库，不放阵亡）；
  --   用户 11-25「在车上按空格也不要自动阵亡了」——原来空格就是下车 = 判毁阵亡，现在只有这一下有意的长按才离开载具
  local HOLD = 1.2
  local holdT = nil
  local holdBox = ui.frame(G.gui, UDim2.fromOffset(220, 34), UDim2.new(0.5, 0, 0.7, 0), TH.C.PANEL, 0.2, Vector2.new(0.5, 0.5))
  holdBox.Name = "HangarHold"
  holdBox.Visible = false
  local holdFill = ui.frame(holdBox, UDim2.new(0, 0, 0, 2), UDim2.new(0, 0, 1, -2), TEXT, 0)
  local holdT2 = Instance.new("TextLabel")
  holdT2.BackgroundTransparency = 1
  holdT2.Size = UDim2.fromScale(1, 1)
  holdT2.Font = TH.F and TH.F.bold or Enum.Font.Roboto
  holdT2.TextSize = 14
  holdT2.TextColor3 = TEXT
  holdT2.Text = T("ui.holdHangar")
  holdT2.Parent = holdBox
  local function inVehWt() return G.hangarActive and G.hangarActive() and (G.drive ~= nil or G.fly ~= nil) end
  UIS.InputBegan:Connect(function(io, gp)
    if gp or io.KeyCode ~= Enum.KeyCode.H then return end
    local S = G.S
    if inVehWt() then
      holdT = os.clock()
      return
    end
    if S and S.alive and S.phase == "battle" then G.R.Act:FireServer("redeploy") end
  end)
  G.frameConn("HangarHold", function()
    if not holdT then
      if holdBox.Visible then holdBox.Visible = false end
      return
    end
    if not UIS:IsKeyDown(Enum.KeyCode.H) or not inVehWt() then holdT = nil holdBox.Visible = false return end
    local u = (os.clock() - holdT) / HOLD
    holdBox.Visible = true
    holdFill.Size = UDim2.new(math.clamp(u, 0, 1), 0, 0, 2)
    if u >= 1 then
      holdT = nil
      holdBox.Visible = false
      G.R.Drive:FireServer({ op = "exit", hangar = true })
    end
  end)

  ---------------------------------------------------------------- 压制（Fx.lua 子弹擦身时调 G.suppress）：屏幕四边往里渐暗、微微模糊，两三秒退掉；越近、越密越重
  local vig = {}
  for _, e in ipairs({ { V2(0, 0), UDim2.new(1, 0, 0.32, 0), 90 }, { V2(0, 1), UDim2.new(1, 0, 0.32, 0), -90 },
    { V2(0, 0), UDim2.new(0.26, 0, 1, 0), 0 }, { V2(1, 0), UDim2.new(0.26, 0, 1, 0), 180 } }) do
    local f = ui.frame(G.gui, e[2], UDim2.fromScale(e[1].X, e[1].Y), RGB(0, 0, 0), 1, e[1])
    f.Name = "Suppress"
    f.ZIndex = 1
    f.BackgroundTransparency = 0
    local g = Instance.new("UIGradient")
    g.Rotation = e[3]
    g.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.15), NumberSequenceKeypoint.new(1, 1) })
    g.Parent = f
    f.Visible = false
    table.insert(vig, f)
  end
  local blur = Instance.new("BlurEffect")
  blur.Name = "SuppressBlur"
  blur.Size = 0
  blur.Enabled = false
  blur.Parent = workspace.CurrentCamera
  local supp = 0
  function G.suppress(k) supp = math.min(1, supp + (k or 0.3)) end
  G.frameConn("HudFx", function(dt)
    if supp <= 0 and not vig[1].Visible then return end
    supp = math.max(0, supp - dt * 0.45)
    local on = supp > 0.01
    for _, f in ipairs(vig) do
      f.Visible = on
      if on then f.BackgroundTransparency = 1 - supp * 0.85 end
    end
    blur.Enabled = supp > 0.12
    blur.Size = supp * 7
  end)

  ---------------------------------------------------------------- 准星下面弹一行（击杀、占领）：一两秒淡出，新的把旧的往上顶（用户：感受不到激烈对抗）
  local pops = {}
  function G.pop(text, kind)
    -- 击毁：WtHud（开车打中的结果）刚报过「击毁」就不再弹这一条（服务器的击杀消息和命中结果几乎同时到，两边都弹就叠成两行）
    if kind == "kill" and G.wtKillShownAt and math.abs(os.clock() - G.wtKillShownAt) < 1.6 then return end
    if kind == "kill" and G.drive ~= nil then   -- 开着车：命中结果可能晚一点到，等 0.25 秒再看
      task.delay(0.25, function()
        if not (G.wtKillShownAt and math.abs(os.clock() - G.wtKillShownAt) < 1.6) then G.pop(text, "killNow") end
      end)
      return
    end
    if kind == "killNow" then kind = "kill" end
    -- 统一外观：击杀白、跳弹琥珀、被跳弹灰、其他绿（不用蓝）
    local col = (kind == "kill") and TEXT or (kind == "ric") and TH.C.WARN or (kind == "ricIn") and MUTE or TH.C.GOOD
    local l = txt(G.gui, text, UDim2.fromOffset(420, 22), UDim2.fromScale(0.5, 0.6), mobile and 15 or 17, col, Enum.Font.Roboto, V2(0.5, 0.5), nil, 0.45)
    l.ZIndex = 25
    table.insert(pops, 1, l)
    for i, x in ipairs(pops) do
      if x.Parent then x.Position = UDim2.new(0.5, 0, 0.6, -(i - 1) * 24) end
    end
    while #pops > 3 do table.remove(pops):Destroy() end
    task.delay(1.4, function()
      if l.Parent then TweenService:Create(l, TweenInfo.new(0.6), { TextTransparency = 1, TextStrokeTransparency = 1 }):Play() end
      task.delay(0.65, function()
        local i = table.find(pops, l)
        if i then table.remove(pops, i) end
        l:Destroy()
      end)
    end)
  end
end

return Hud

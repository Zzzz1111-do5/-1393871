--!native
--!optimize 2
-- 全面大战场（客户端）——开飞机时标出看得见的敌方导弹（B 第七十九包；用户 12-11「敌导弹要能显示 在开飞机的时候 跟战雷一样要能标记敌导弹」）
--   原来画在 WtFlight（战雷式平显）里，三处不对：座舱视角（Interior）整个平显不画，敌导弹也跟着不标；只标 2.5 公里以内的；
--   冲我来的弹不在画面里就看不出从哪边来。
--   照战雷（官方新闻「New detection system for missile launch」：空战的街机 / 历史模式里，飞行员看得见的范围内，所有敌方制导导弹上
--   画一个菱形、写距离；发动机点着才出现，发动机停了过一小会儿就消失）：
--   · 敌方导弹：发动机开着（刚灭 3 秒以内也算）5 公里以内标；800 米以内（看得见弹体）不管发动机开没开都标
--   · 冲我来的（服务器 Air.lua 的 rwr 告警：雷达弹，有导弹逼近告警的飞机上的红外弹）：多远都标；不在画面里的贴着画面边画一个空心菱形、
--     一根短线指过去，旁边写距离
--   · 有冲我来的、还在靠近：顶上闪「规避导弹」
--   第三人称、座舱都画；开吊舱 / 轰炸瞄准镜（各有各的画面）、无人机、按 U 藏界面、阵亡效果、主菜单时不画
--   样子同 12-02 用户发的战雷截图：红菱形，上面「导弹」，下面距离（x.xx km）
--   G.stepMslMarks(dt)：init.client 的每帧最后一步（镜头这一帧都摆完了）；另外绑在渲染最后（Last + 20）按最终的镜头再摆一次位置
local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local MslMarks = {}

function MslMarks.init(G)
  local me = Players.LocalPlayer
  local AD = require(RS:WaitForChild("AirDefs"))
  local V2, UD2 = Vector2.new, UDim2.new
  local RGB = Color3.fromRGB
  local TH = G.Theme
  local RED = (TH and TH.C and TH.C.BAD) or RGB(232, 64, 52)
  local INK = RGB(0, 0, 0)
  local MONO, SANS = Enum.Font.RobotoMono, Enum.Font.Roboto
  local SEE_BURN = 5000 * AD.M   -- 发动机开着：尾焰、烟 5 公里外也看得见
  local SEE_NEAR = 800 * AD.M    -- 800 米以内：发动机关了也看得见弹体（战雷乘员「观察」的发现距离 400～800 米）
  local AFTER = 3                -- 发动机灭了以后还标几秒（战雷：停了「过一小会儿」才消失）
  local EDGE = 72                -- 画面外的弹：箭头离画面边多少像素

  local gui = Instance.new("ScreenGui")
  gui.Name = "MslMarks"
  gui.ResetOnSpawn = false
  gui.IgnoreGuiInset = true
  gui.DisplayOrder = 5   -- 跟平显一层：灰视、红视（Fly 的 6）盖在上面
  gui.Enabled = false
  gui.Parent = me:WaitForChild("PlayerGui")

  local function frame(size, col, tr)
    local f = Instance.new("Frame")
    f.Size, f.AnchorPoint = size, V2(0.5, 0.5)
    f.BackgroundColor3, f.BackgroundTransparency, f.BorderSizePixel = col, tr, 0
    f.Visible = false
    f.Parent = gui
    return f
  end
  local function label(w, ts, font, anchor)
    local l = Instance.new("TextLabel")
    l.BackgroundTransparency = 1
    l.Size, l.AnchorPoint = UDim2.fromOffset(w, ts + 3), anchor
    l.Text, l.TextSize, l.TextColor3, l.Font = "", ts, RED, font
    l.TextXAlignment = Enum.TextXAlignment.Center
    l.TextStrokeTransparency, l.TextStrokeColor3 = 0.4, INK
    l.Visible = false
    l.Parent = gui
    return l
  end
  local function stroke(f, col, th)
    local s = Instance.new("UIStroke")
    s.Color, s.Thickness = col, th
    s.Parent = f
  end

  -- 画面里的：实心红菱形（黑边）、上面「导弹」、下面距离
  local marks = {}
  local function mark(i)
    local m = marks[i]
    if m then return m end
    local f = frame(UDim2.fromOffset(12, 12), RED, 0)
    f.Name, f.Rotation = "WtMslMark", 45
    stroke(f, INK, 1)
    local nm = label(80, 13, SANS, V2(0.5, 1))
    local dist = label(80, 13, MONO, V2(0.5, 0))
    nm.Name, dist.Name = "WtMslName", "WtMslDist"
    m = { f = f, nm = nm, dist = dist }
    marks[i] = m
    return m
  end
  -- 画面外、冲我来的：贴着画面边一个空心菱形，外侧一根短线指向弹，里侧写距离
  local edges = {}
  local function edge(i)
    local m = edges[i]
    if m then return m end
    local f = frame(UDim2.fromOffset(13, 13), RED, 1)
    f.Name, f.Rotation = "WtMslEdge", 45
    stroke(f, RED, 2)
    local ln = frame(UDim2.fromOffset(12, 2), RED, 0)
    ln.Name = "WtMslEdgeLine"
    local dist = label(64, 13, MONO, V2(0.5, 0.5))
    dist.Name = "WtMslEdgeDist"
    m = { f = f, ln = ln, dist = dist }
    edges[i] = m
    return m
  end
  local evade = label(240, 22, SANS, V2(0.5, 0))
  evade.Name = "WtEvade"
  evade.Position = UD2(0.5, 0, 0, 96)
  evade.TextStrokeTransparency = 0.2

  local list, nList = {}, 0   -- 这一帧要标的弹：{ p 位置, d 离我多远, mine 冲我来的, id }

  -- 按现在的镜头摆：画面里的画菱形，画面外的（只画冲我来的）贴边指过去
  local function draw()
    local cam = workspace.CurrentCamera
    if not cam then return end
    local vs = cam.ViewportSize
    local cx, cy = vs.X * 0.5, vs.Y * 0.5
    local nm, ne = 0, 0
    for i = 1, nList do
      local it = list[i]
      local sp = cam:WorldToViewportPoint(it.p)
      local km = it.d / AD.M / 1000
      if sp.Z > 0 and sp.X >= 0 and sp.X <= vs.X and sp.Y >= 0 and sp.Y <= vs.Y then
        nm += 1
        local m = mark(nm)
        m.f.Position = UDim2.fromOffset(sp.X, sp.Y)
        m.nm.Position = UDim2.fromOffset(sp.X, sp.Y - 9)
        m.dist.Position = UDim2.fromOffset(sp.X, sp.Y + 9)
        m.nm.Text = G.L("导弹", "MISSILE")
        m.dist.Text = string.format("%.2f km", km)
        m.f.Visible, m.nm.Visible, m.dist.Visible = true, true, true
        m.id = it.id
      elseif it.mine then
        -- 方向：弹在镜头坐标里的左右、上下（在身后也照这个转过去），按画面中心往外推到离边 EDGE 像素的框上
        local lp = cam.CFrame:PointToObjectSpace(it.p)
        local ux, uy = lp.X, -lp.Y
        local l = math.sqrt(ux * ux + uy * uy)
        if l < 1e-3 then ux, uy = 0, 1 else ux, uy = ux / l, uy / l end
        local hx, hy = math.max(cx - EDGE, 8), math.max(cy - EDGE, 8)
        local k = math.min(hx / math.max(math.abs(ux), 1e-4), hy / math.max(math.abs(uy), 1e-4))
        local ex, ey = cx + ux * k, cy + uy * k
        ne += 1
        local m = edge(ne)
        m.f.Position = UDim2.fromOffset(ex, ey)
        m.ln.Position = UDim2.fromOffset(ex + ux * 15, ey + uy * 15)
        m.ln.Rotation = math.deg(math.atan2(uy, ux))
        m.dist.Position = UDim2.fromOffset(ex - ux * 34, ey - uy * 34)
        m.dist.Text = string.format("%.1f km", km)
        m.f.Visible, m.ln.Visible, m.dist.Visible = true, true, true
        m.id = it.id
      end
    end
    for i = nm + 1, #marks do
      local m = marks[i]
      if m.f.Visible then m.f.Visible, m.nm.Visible, m.dist.Visible = false, false, false end
    end
    for i = ne + 1, #edges do
      local m = edges[i]
      if m.f.Visible then m.f.Visible, m.ln.Visible, m.dist.Visible = false, false, false end
    end
  end

  local function active()
    local st = G.fly
    if not st or not st.cf or st.uav or st.eo or st.bsight then return nil end
    if G.uiHidden then return nil end   -- 座舱里按 U 藏界面（Interior.lua）
    if G.deathFxOn and G.deathFxOn() then return nil end
    if G.menuShown and G.menuShown() then return nil end
    return st
  end

  function G.stepMslMarks()
    local st = active()
    nList = 0
    if not st then
      if gui.Enabled then gui.Enabled = false end
      return
    end
    local t = os.clock()
    local pos = st.cf.Position
    local side = me:GetAttribute("Side")
    local inM = st.inMsl
    local fl = G.flyingShots or {}
    local threat = false
    for sid, sh in pairs(fl) do
      if sh.kind == "missile" and sh.p and not sh.my and (sh.by == nil or sh.by ~= st.id) then
        local mine = inM ~= nil and inM[sid] ~= nil
        if mine or (sh.tm ~= nil and side ~= nil and sh.tm ~= side) then
          local rel = sh.p - pos
          local d = rel.Magnitude
          -- 发动机：Fx 每帧记（burning、最后一次开着的 burnT）；没记的（不按型号拼的弹）当开着
          local lit = sh.burning ~= false or (sh.burnT ~= nil and (sh.t or 0) - sh.burnT < AFTER)
          if mine or d < SEE_NEAR or (lit and d < SEE_BURN) then
            if mine and d > 1 and (sh.v or Vector3.zero):Dot(-rel.Unit) > 0 then threat = true end
            nList += 1
            local it = list[nList]
            if not it then
              it = {}
              list[nList] = it
            end
            it.p, it.d, it.mine, it.id = sh.p, d, mine, sid
          end
        end
      end
    end
    if inM then   -- 已经没了的弹（打中 / 掉了 / 被打掉）从「冲我来的」里拿掉
      for sid, untilT in pairs(inM) do
        if not fl[sid] and t > 1 and (t > untilT or t - (untilT - 40) > 3) then inM[sid] = nil end
      end
    end
    gui.Enabled = true
    draw()
    evade.Visible = threat and (t % 0.8) < 0.55
    evade.Text = G.L("规避导弹", "EVADE MISSILE")
  end

  -- 镜头可能在这之后还被动过（导弹视角切回来的过渡、震屏）：画之前按最终的镜头再摆一次
  pcall(function()
    RunService:BindToRenderStep("IAMslMarksLate", Enum.RenderPriority.Last.Value + 20, function()
      if gui.Enabled and nList > 0 then draw() end
    end)
  end)

  -- 测试用
  G.mslMarksGui = gui
  function G.mslMarksState()
    local r = { on = gui.Enabled, marks = {}, edges = {}, evade = evade.Visible, ids = {} }
    for i = 1, #marks do
      local m = marks[i]
      if m.f.Visible then table.insert(r.marks, { id = m.id, x = m.f.Position.X.Offset, y = m.f.Position.Y.Offset, name = m.nm.Text, dist = m.dist.Text }) end
    end
    for i = 1, #edges do
      local m = edges[i]
      if m.f.Visible then table.insert(r.edges, { id = m.id, x = m.f.Position.X.Offset, y = m.f.Position.Y.Offset, rot = m.ln.Rotation, dist = m.dist.Text }) end
    end
    for i = 1, nList do r.ids[list[i].id] = list[i].mine and "mine" or "seen" end
    return r
  end
end

return MslMarks

--!optimize 2
-- 战斗画面顶上那一行（12-27 用户「我觉得这个东西不要抢戏 游戏的重点在对局上」）
--   原来是一块熏黑的牌子：格子条、方块、数字、占领进度条、方位带，一共占了一百二十多像素高。现在没有底牌、没有条、没有框，
--   贴着上沿只剩两行小字：
--       240   A  B  C  D  E   235        两边的兵力，中间是据点（字母是谁的就是谁的颜色，正在被占的下面一道细线）
--                 05:52                  剩余时间
--   平时压得很淡；有要紧的事那一个才亮起来，几秒以后自己暗回去：
--     据点易手 / 开始被占 → 那个字母；兵力见底 → 自己那个数；最后一分钟、准备、加时 → 时间
--   进了圈多两行（写着在干什么、一道进度线），出圈就没了
--   只管画：什么时候显示、比分怎么算在 Hud.lua
local TopLine = {}

local ROW1, ROW2, ZONE = 11, 28, 48   -- 三行的中线（窗口 720 高时的像素）
local PITCH = 22                      -- 字母之间隔多远
local W, H = 260, 66
local REST = 0.36                     -- 平时多透明
local HOLD = 4                        -- 亮多少秒

function TopLine.build(G, d)   -- d = { txt 写字, parent, mobile, color(阵营) }
  local TH, K = G.Theme, G.Kit
  local C = TH.C
  local V2, WHITE = Vector2.new, Color3.new(1, 1, 1)
  local LEFT, RIGHT = Enum.TextXAlignment.Left, Enum.TextXAlignment.Right
  local o = { w = W }

  local top = Instance.new("Frame")
  top.Name = "ScoreBar"
  top.AnchorPoint, top.BackgroundTransparency, top.BorderSizePixel = V2(0.5, 0), 1, 0
  top.Size = UDim2.fromOffset(W, H)
  top.ZIndex = 12
  top.Parent = d.parent
  local scale = Instance.new("UIScale")
  scale.Parent = top
  o.top = top

  -- 会亮会暗的一样东西：calm 平时多透明，hot 亮到什么时候
  local list = {}
  local function item(set, calm)
    local it = { set = set, calm = calm or REST, hot = 0, cur = nil }
    table.insert(list, it)
    return it
  end
  local function wake(it, sec) it.hot = math.max(it.hot, os.clock() + (sec or HOLD)) end
  local function label(name, size, pos, ts, col, font, ax, align, calm)
    local l = d.txt(top, "", size, pos, ts, col, font, V2(ax, 0.5), align, 0.6)
    l.Name = name
    return l, item(function(t) l.TextTransparency, l.TextStrokeTransparency = t, 1 - (1 - t) * 0.45 end, calm)
  end

  local scoreL, itL = label("ScoreL", UDim2.fromOffset(52, 18), UDim2.new(0.5, 0, 0, ROW1), 16, C.TEXT, TH.F.num, 1, RIGHT)
  local scoreR, itR = label("ScoreR", UDim2.fromOffset(52, 18), UDim2.new(0.5, 0, 0, ROW1), 16, C.TEXT, TH.F.num, 0, LEFT)
  local timer, itT = label("Timer", UDim2.fromOffset(60, 16), UDim2.new(0.5, 0, 0, ROW2), 14, C.TEXT, TH.F.num, 0.5, nil, 0.44)
  local mode, itM = label("Mission", UDim2.fromOffset(110, 16), UDim2.new(0.5, -24, 0, ROW2), 13, C.WARN, TH.F.body, 1, RIGHT, 0.1)
  local goal = label("Objective", UDim2.fromOffset(W, 18), UDim2.new(0.5, 0, 0, ZONE), 14, C.TEXT, TH.F.body, 0.5, nil, 0.05)
  local meter = Instance.new("Frame")
  meter.Name = "ZoneProgress"
  meter.AnchorPoint, meter.Position, meter.Size = V2(0.5, 0), UDim2.new(0.5, 0, 0, ZONE + 11), UDim2.fromOffset(120, 2)
  meter.BackgroundColor3, meter.BackgroundTransparency, meter.BorderSizePixel = C.INK, 0.6, 0
  meter.Visible = false
  meter.Parent = top
  local fill = Instance.new("Frame")
  fill.Name = "Fill"
  fill.BorderSizePixel, fill.Size = 0, UDim2.fromScale(0, 1)
  fill.Parent = meter

  -- 据点：一个字母一个（换地图时重摆）
  local pts = {}
  function o.rebuild(points)
    for _, p in pairs(pts) do
      p.pt.f:Destroy()
      table.remove(list, table.find(list, p.it))
    end
    table.clear(pts)
    for i, p in ipairs(points) do
      local pt = K.point(top, p.id, 15)
      pt.f.Position = UDim2.new(0.5, (i - (#points + 1) / 2) * PITCH, 0, ROW1)
      pts[p.id] = { pt = pt, it = item(pt.fade), was = nil }
    end
  end

  -- 新战况。a = { mine, foe 两边的数, low 自己这边告急, left 剩几秒, time 写成的字, note 准备 / 加时, points = { { id, 看样子的函数, 归谁, 在被占 } } }
  function o.write(a)
    scoreL.Text, scoreR.Text = tostring(a.mine), tostring(a.foe)
    scoreL.TextColor3 = a.low and C.BAD:Lerp(WHITE, 0.25) or d.color("mine"):Lerp(C.TEXT, 0.62)
    scoreR.TextColor3 = d.color("foe"):Lerp(C.TEXT, 0.62)
    if a.low then wake(itL) end
    timer.Text, mode.Text = a.time, a.note or ""
    local last = a.note ~= nil or (a.left or 999) <= 60
    timer.TextColor3 = (last and not a.note) and C.WARN or C.TEXT
    if last then wake(itT) end
    local here, n = {}, #a.points
    for i, p in ipairs(a.points) do
      local q = pts[p.id]
      if q then
        here[p.id] = true
        q.pt.f.Visible = true
        q.pt.f.Position = UDim2.new(0.5, (i - (n + 1) / 2) * PITCH, 0, ROW1)
        p.paint(q.pt)
        local now = tostring(p.owner) .. (p.busy and "+" or "")
        if q.was ~= nil and q.was ~= now then wake(q.it) end   -- 易手、开始被占、占完：亮一下
        q.was = now
      end
    end
    for id, q in pairs(pts) do if not here[id] then q.pt.f.Visible, q.was = false, nil end end
    local x = (math.max(n, 1) - 1) / 2 * PITCH + 24
    scoreL.Position, scoreR.Position = UDim2.new(0.5, -x, 0, ROW1), UDim2.new(0.5, x, 0, ROW1)
  end
  -- 人在圈里：text 写什么、k 进度、col 颜色；nil = 不在圈里
  function o.zone(text, k, col)
    meter.Visible = text ~= nil
    goal.Text = text or ""
    if text then
      fill.BackgroundColor3 = col
      fill.Size = UDim2.fromScale(k, 1)
    end
  end
  -- 摆位置：cx 横着的正中（像素）、y 离上沿多远、sc 缩放；返回这一块的下沿
  function o.place(cx, y, sc)
    scale.Scale = sc
    top.Position = UDim2.fromOffset(cx, y)
    return y + H * sc
  end
  -- 每帧：亮起来快、暗回去慢；变得够多才写
  function o.step(dt)
    local now = os.clock()
    for _, it in ipairs(list) do
      local want = (now < it.hot) and 0 or it.calm
      local c = it.cur
      if c == nil then
        c = want
      elseif c ~= want then
        local v = (want < c) and dt / 0.15 or dt / 1.1
        c = (want < c) and math.max(want, c - v) or math.min(want, c + v)
      end
      it.cur = c
      local q = math.floor(c * 32 + 0.5) / 32
      if it.wrote ~= q then
        it.wrote = q
        it.set(q)
      end
    end
  end
  o.parts = { top = top, timer = timer, mode = mode, goal = goal, meter = meter, fill = fill, points = pts }   -- 测试用
  itM.calm = 0.1
  return o
end

return TopLine

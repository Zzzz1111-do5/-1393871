--!optimize 2
-- 大战略（客户端）——图标：全用 Frame 拼（细线、圆、椭圆、转过的小块），不要贴图资源、不用 EditableImage，界面放大也不糊：
--   兵种符号：北约军用标图（APP-6，公开的标准）那一套——方框里：步兵 ×、装甲 椭圆、机械化 × 加椭圆、炮兵 圆点、自行火炮 圆点加椭圆、
--     火箭炮 圆点加箭头、反坦克 倒 V、防空 弧顶；支援连：侦察 斜线、工兵 梳子、医疗 十字、后勤 底下一道、炮兵 圆点、无人机 一对翅膀；
--     框上面 XX = 师
--   资源：石油（油滴）、钢铁（工字钢）、铝（锭）、稀土（晶体）
--   顶栏：政治点数（柱廊）、稳定度（盾）、战争支持（旗）、人力（人形）、民用工厂、军用工厂（锯齿顶 + 烟囱）、紧张度（表盘）
--   国策、科技的类别徽记：经济（齿轮）、军事（盾 + 剑）、科研（原子）、外交（两环相扣）；步兵（枪）、装甲（履带车）、火力（炮管）、工业、电子（天线）、学说（书）
--   建设：基础设施（铁轨）、防空（雷达弧 + 导弹）、要塞（地堡）
local GsIcons = {}

function GsIcons.init(C)
  local U2, RGB, V2 = UDim2.new, Color3.fromRGB, Vector2.new
  local atan2, deg, sqrt, max, min, cos, sin = math.atan2, math.deg, math.sqrt, math.max, math.min, math.cos, math.sin
  local I = {}
  C.gsIcon = I

  local function rect(p, x, y, w, h, col, tr)
    local f = Instance.new("Frame")
    f.BorderSizePixel = 0
    f.BackgroundColor3 = col
    f.BackgroundTransparency = tr or 0
    f.Position = U2(0, x, 0, y)
    f.Size = U2(0, w, 0, h)
    f.Parent = p
    return f
  end
  local function line(p, x1, y1, x2, y2, t, col)
    local dx, dy = x2 - x1, y2 - y1
    local len = sqrt(dx * dx + dy * dy)
    local f = Instance.new("Frame")
    f.BorderSizePixel = 0
    f.BackgroundColor3 = col
    f.AnchorPoint = V2(0.5, 0.5)
    f.Position = U2(0, (x1 + x2) / 2, 0, (y1 + y2) / 2)
    f.Size = U2(0, len + t * 0.4, 0, t)
    f.Rotation = deg(atan2(dy, dx))
    f.Parent = p
    return f
  end
  local function corner(f, r)
    local c = Instance.new("UICorner")
    c.CornerRadius = r or UDim.new(1, 0)
    c.Parent = f
  end
  local function stroke(f, col, t)
    local s = Instance.new("UIStroke")
    s.Color = col
    s.Thickness = t or 1
    s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
    s.Parent = f
    return s
  end
  local function circle(p, cx, cy, r, col, filled, t)
    local f = rect(p, cx - r, cy - r, r * 2, r * 2, col, filled and 0 or 1)
    corner(f)
    if not filled then stroke(f, col, t or 1) end
    return f
  end
  local function ellipse(p, cx, cy, rx, ry, col, t)
    local f = rect(p, cx - rx, cy - ry, rx * 2, ry * 2, col, 1)
    corner(f, UDim.new(0, min(rx, ry)))
    stroke(f, col, t or 1)
    return f
  end
  -- 一个透明的方框（图标都画在里面，坐标是框里的像素）
  local function holder(parent, w, h, pos)
    local f = Instance.new("Frame")
    f.Name = "Icon"
    f.BackgroundTransparency = 1
    f.BorderSizePixel = 0
    f.Size = U2(0, w, 0, h)
    f.Position = pos or U2()
    f.Parent = parent
    return f
  end
  I.rect, I.line, I.circle, I.ellipse, I.holder, I.corner, I.stroke = rect, line, circle, ellipse, holder, corner, stroke

  ---------------------------------------------------------------- 兵种符号

  local function fn(f, key, w, h, col, t)
    local cx, cy = w / 2, h / 2
    if key == "inf" then
      line(f, 0, 0, w, h, t, col)
      line(f, 0, h, w, 0, t, col)
    elseif key == "armor" then
      ellipse(f, cx, cy, w * 0.33, h * 0.27, col, t)
    elseif key == "mech" then
      line(f, 0, 0, w, h, t, col)
      line(f, 0, h, w, 0, t, col)
      ellipse(f, cx, cy, w * 0.33, h * 0.27, col, t)
    elseif key == "art" or key == "sart" then
      circle(f, cx, cy, max(1.5, h * 0.15), col, true)
    elseif key == "spg" then
      circle(f, cx, cy, max(1.5, h * 0.13), col, true)
      ellipse(f, cx, cy, w * 0.33, h * 0.27, col, t)
    elseif key == "mlrs" then
      circle(f, cx, cy + h * 0.16, max(1.4, h * 0.12), col, true)
      line(f, cx, cy + h * 0.06, cx, h * 0.16, t, col)
      line(f, cx - w * 0.09, h * 0.34, cx, h * 0.15, t, col)
      line(f, cx + w * 0.09, h * 0.34, cx, h * 0.15, t, col)
    elseif key == "at" or key == "sat" then
      line(f, w * 0.06, h, cx, h * 0.08, t, col)
      line(f, cx, h * 0.08, w * 0.94, h, t, col)
    elseif key == "aa" or key == "saa" then
      -- 弧顶：一个圆只露出上半截
      local clip = rect(f, 0, 0, w, h * 0.72, col, 1)
      clip.ClipsDescendants = true
      circle(clip, cx, h * 0.72, min(w * 0.36, h * 0.5), col, false, t)
    elseif key == "recon" then
      line(f, 0, h, w, 0, t, col)
    elseif key == "eng" then
      local y0 = cy - h * 0.14
      line(f, w * 0.24, y0, w * 0.76, y0, t, col)
      for i = 0, 2 do
        local x = w * 0.24 + i * w * 0.26
        line(f, x, y0, x, cy + h * 0.2, t, col)
      end
    elseif key == "med" then
      line(f, cx, h * 0.16, cx, h * 0.84, t, col)
      line(f, cx - h * 0.34, cy, cx + h * 0.34, cy, t, col)
    elseif key == "log" then
      line(f, 0, h * 0.8, w, h * 0.8, t, col)
    elseif key == "drone" then
      line(f, w * 0.18, h * 0.3, cx, h * 0.66, t, col)
      line(f, cx, h * 0.66, w * 0.82, h * 0.3, t, col)
    end
  end
  -- 框 + 符号：opts = { fill = 底色, fillTr, t = 线粗, echelon = "XX" }
  function I.unit(parent, key, w, h, pos, col, opts)
    opts = opts or {}
    local f = rect(parent, 0, 0, w, h, opts.fill or RGB(24, 26, 28), opts.fillTr or 0)
    f.Name = "Unit"
    f.Position = pos or U2()
    local t = opts.t or 1
    stroke(f, col, t)
    fn(f, key, w, h, col, t)
    if opts.echelon then
      local e = Instance.new("TextLabel")
      e.BackgroundTransparency = 1
      e.Text = opts.echelon
      e.TextSize = opts.echelonSize or 9
      e.Font = C.Theme.F.mono
      e.TextColor3 = col
      e.Size = U2(1, 0, 0, 10)
      e.Position = U2(0, 0, 0, -11)
      e.Parent = f
    end
    return f
  end

  ---------------------------------------------------------------- 资源、顶栏、类别

  -- 画在 s × s 的框里
  local DRAW = {}
  DRAW.oil = function(f, s, col)
    circle(f, s * 0.5, s * 0.62, s * 0.26, col, true)
    local d = rect(f, s * 0.5 - s * 0.18, s * 0.3, s * 0.36, s * 0.36, col)
    d.AnchorPoint = V2(0, 0)
    d.Rotation = 45
    d.Position = U2(0, s * 0.5 - s * 0.18, 0, s * 0.26)
  end
  DRAW.steel = function(f, s, col)
    rect(f, s * 0.18, s * 0.2, s * 0.64, s * 0.14, col)
    rect(f, s * 0.43, s * 0.3, s * 0.14, s * 0.42, col)
    rect(f, s * 0.18, s * 0.66, s * 0.64, s * 0.14, col)
  end
  DRAW.alu = function(f, s, col)
    rect(f, s * 0.14, s * 0.5, s * 0.72, s * 0.26, col)
    rect(f, s * 0.26, s * 0.32, s * 0.48, s * 0.2, col, 0.35)
  end
  DRAW.rare = function(f, s, col)
    local d = rect(f, s * 0.27, s * 0.27, s * 0.46, s * 0.46, col, 1)
    d.Rotation = 45
    stroke(d, col, 1.4)
    line(f, s * 0.5, s * 0.22, s * 0.5, s * 0.78, 1, col)
  end
  DRAW.pp = function(f, s, col)
    rect(f, s * 0.14, s * 0.2, s * 0.72, s * 0.1, col)
    for i = 0, 2 do rect(f, s * 0.22 + i * s * 0.22, s * 0.33, s * 0.1, s * 0.38, col) end
    rect(f, s * 0.1, s * 0.74, s * 0.8, s * 0.1, col)
  end
  DRAW.stab = function(f, s, col)
    local top = rect(f, s * 0.2, s * 0.16, s * 0.6, s * 0.4, col, 1)
    stroke(top, col, 1.2)
    local d = rect(f, s * 0.29, s * 0.36, s * 0.42, s * 0.42, col, 1)
    d.Rotation = 45
    stroke(d, col, 1.2)
  end
  DRAW.ws = function(f, s, col)
    line(f, s * 0.24, s * 0.12, s * 0.24, s * 0.9, 1.4, col)
    rect(f, s * 0.26, s * 0.14, s * 0.52, s * 0.34, col)
  end
  DRAW.man = function(f, s, col)
    circle(f, s * 0.5, s * 0.28, s * 0.15, col, true)
    local b = rect(f, s * 0.26, s * 0.48, s * 0.48, s * 0.4, col)
    corner(b, UDim.new(0, s * 0.18))
  end
  DRAW.civ = function(f, s, col)
    rect(f, s * 0.12, s * 0.42, s * 0.76, s * 0.44, col)
    rect(f, s * 0.2, s * 0.24, s * 0.22, s * 0.2, col)
    rect(f, s * 0.56, s * 0.3, s * 0.22, s * 0.14, col)
  end
  DRAW.mil = function(f, s, col)
    rect(f, s * 0.12, s * 0.5, s * 0.76, s * 0.36, col)
    for i = 0, 2 do
      local w = rect(f, s * 0.14 + i * s * 0.24, s * 0.36, s * 0.18, s * 0.18, col)
      w.Rotation = 45
    end
    rect(f, s * 0.72, s * 0.14, s * 0.1, s * 0.4, col)
  end
  DRAW.tension = function(f, s, col)
    local clip = rect(f, 0, 0, s, s * 0.66, col, 1)
    clip.ClipsDescendants = true
    circle(clip, s * 0.5, s * 0.66, s * 0.38, col, false, 1.4)
    line(f, s * 0.5, s * 0.64, s * 0.74, s * 0.36, 1.4, col)
  end
  DRAW.clock = function(f, s, col)
    circle(f, s * 0.5, s * 0.5, s * 0.36, col, false, 1.4)
    line(f, s * 0.5, s * 0.5, s * 0.5, s * 0.26, 1.4, col)
    line(f, s * 0.5, s * 0.5, s * 0.68, s * 0.56, 1.4, col)
  end
  -- 国策的四支
  DRAW.eco = function(f, s, col)
    circle(f, s * 0.5, s * 0.5, s * 0.22, col, false, 1.6)
    for i = 0, 5 do
      local a = i / 6 * 6.283
      local x, y = s * 0.5 + cos(a) * s * 0.32, s * 0.5 + sin(a) * s * 0.32
      local t = rect(f, x - s * 0.06, y - s * 0.06, s * 0.12, s * 0.12, col)
      t.Rotation = deg(a)
    end
  end
  DRAW.mil2 = function(f, s, col)
    local sh = rect(f, s * 0.24, s * 0.14, s * 0.52, s * 0.42, col, 1)
    stroke(sh, col, 1.4)
    local d = rect(f, s * 0.32, s * 0.4, s * 0.36, s * 0.36, col, 1)
    d.Rotation = 45
    stroke(d, col, 1.4)
    line(f, s * 0.5, s * 0.2, s * 0.5, s * 0.62, 1.4, col)
  end
  DRAW.sci = function(f, s, col)
    circle(f, s * 0.5, s * 0.5, s * 0.07, col, true)
    local e1 = ellipse(f, s * 0.5, s * 0.5, s * 0.38, s * 0.14, col, 1.2)
    e1.Rotation = 35
    local e2 = ellipse(f, s * 0.5, s * 0.5, s * 0.38, s * 0.14, col, 1.2)
    e2.Rotation = -35
  end
  DRAW.dip = function(f, s, col)
    circle(f, s * 0.38, s * 0.5, s * 0.22, col, false, 1.4)
    circle(f, s * 0.62, s * 0.5, s * 0.22, col, false, 1.4)
  end
  -- 科技的六类
  DRAW.t_inf = function(f, s, col)
    line(f, s * 0.12, s * 0.62, s * 0.88, s * 0.38, 1.6, col)
    line(f, s * 0.3, s * 0.58, s * 0.28, s * 0.8, 1.6, col)
  end
  DRAW.t_armor = function(f, s, col)
    local hull = rect(f, s * 0.12, s * 0.48, s * 0.76, s * 0.24, col, 1)
    corner(hull, UDim.new(0, s * 0.12))
    stroke(hull, col, 1.4)
    rect(f, s * 0.32, s * 0.32, s * 0.32, s * 0.16, col)
    line(f, s * 0.6, s * 0.38, s * 0.92, s * 0.32, 1.4, col)
  end
  DRAW.t_art = function(f, s, col)
    line(f, s * 0.2, s * 0.74, s * 0.84, s * 0.26, 2, col)
    circle(f, s * 0.32, s * 0.7, s * 0.12, col, false, 1.4)
  end
  DRAW.t_ind = DRAW.civ
  DRAW.t_elec = function(f, s, col)
    line(f, s * 0.5, s * 0.36, s * 0.5, s * 0.88, 1.4, col)
    local clip = rect(f, 0, 0, s, s * 0.42, col, 1)
    clip.ClipsDescendants = true
    circle(clip, s * 0.5, s * 0.42, s * 0.18, col, false, 1.2)
    circle(clip, s * 0.5, s * 0.42, s * 0.34, col, false, 1.2)
  end
  DRAW.t_doc = function(f, s, col)
    local b = rect(f, s * 0.2, s * 0.18, s * 0.6, s * 0.64, col, 1)
    stroke(b, col, 1.4)
    line(f, s * 0.5, s * 0.2, s * 0.5, s * 0.8, 1.2, col)
  end
  -- 建设的三种（工厂用上面的 civ / mil）：基础设施（铁轨）、防空（雷达弧 + 导弹）、要塞（地堡 + 射孔）
  DRAW.infra = function(f, s, col)
    line(f, s * 0.34, s * 0.1, s * 0.34, s * 0.9, 1.4, col)
    line(f, s * 0.66, s * 0.1, s * 0.66, s * 0.9, 1.4, col)
    for i = 0, 3 do rect(f, s * 0.2, s * 0.18 + i * s * 0.2, s * 0.6, s * 0.08, col) end
  end
  DRAW.aa = function(f, s, col)
    local clip = rect(f, 0, 0, s, s * 0.56, col, 1)
    clip.ClipsDescendants = true
    circle(clip, s * 0.5, s * 0.56, s * 0.36, col, false, 1.4)
    line(f, s * 0.5, s * 0.3, s * 0.5, s * 0.86, 1.6, col)
    rect(f, s * 0.2, s * 0.8, s * 0.6, s * 0.1, col)
  end
  DRAW.fort = function(f, s, col)
    local b = rect(f, s * 0.12, s * 0.36, s * 0.76, s * 0.46, col)
    corner(b, UDim.new(0, s * 0.1))
    rect(f, s * 0.3, s * 0.5, s * 0.4, s * 0.08, RGB(20, 22, 24))
    rect(f, s * 0.26, s * 0.24, s * 0.48, s * 0.14, col)
  end
  ---------------------------------------------------------------- 国旗（第七十包：原来各国只有一块国色）

  -- spec = { kind = 图案, c = { 颜色1, 颜色2, 颜色3 }, e = 徽记颜色 }；图案：
  --   tri_h 横三色、tri_v 竖三色、bi_h 横两色、cross 北欧十字（c3 是里面那道细十字）、canton 条纹 + 左上角一块（带圆徽）、
  --   chevron 横两色 + 旗杆那边一个三角、disc 底色 + 中间圆、disc_hoist 旗杆那边一道竖条 + 圆、tri_h_emblem 横三色 + 中间菱形徽记
  function I.flag(parent, spec, w, h, pos)
    local f = holder(parent, w, h, pos)
    f.Name = "Flag"
    f.ClipsDescendants = true
    local c1, c2, c3 = spec.c[1], spec.c[2] or spec.c[1], spec.c[3] or spec.c[1]
    local k = spec.kind
    if k == "tri_h" or k == "tri_h_emblem" then
      rect(f, 0, 0, w, h / 3 + 0.5, c1)
      rect(f, 0, h / 3, w, h / 3 + 0.5, c2)
      rect(f, 0, h * 2 / 3, w, h / 3 + 0.5, c3)
      if k == "tri_h_emblem" then
        local s = h * 0.42
        local d = rect(f, w * 0.5 - s / 2, h * 0.5 - s / 2, s, s, spec.e or c1)
        d.Rotation = 45
      end
    elseif k == "tri_v" then
      rect(f, 0, 0, w / 3 + 0.5, h, c1)
      rect(f, w / 3, 0, w / 3 + 0.5, h, c2)
      rect(f, w * 2 / 3, 0, w / 3 + 0.5, h, c3)
    elseif k == "bi_h" then
      rect(f, 0, 0, w, h / 2 + 0.5, c1)
      rect(f, 0, h / 2, w, h / 2 + 0.5, c2)
    elseif k == "cross" then
      rect(f, 0, 0, w, h, c1)
      local t = h * 0.24
      rect(f, 0, h / 2 - t / 2, w, t, c2)
      rect(f, w * 0.36 - t / 2, 0, t, h, c2)
      if spec.c[3] then
        local t2 = h * 0.1
        rect(f, 0, h / 2 - t2 / 2, w, t2, c3)
        rect(f, w * 0.36 - t2 / 2, 0, t2, h, c3)
      end
    elseif k == "canton" then
      local n = 5
      for i = 0, n - 1 do rect(f, 0, i * h / n, w, h / n + 0.5, (i % 2 == 0) and c1 or c2) end
      rect(f, 0, 0, w * 0.44, h * 0.6, c3)
      circle(f, w * 0.22, h * 0.3, h * 0.15, spec.e or c2, true)
    elseif k == "chevron" then
      rect(f, 0, 0, w, h / 2 + 0.5, c1)
      rect(f, 0, h / 2, w, h / 2 + 0.5, c2)
      -- 三角：一列列竖条拼（不转角度，小图也清楚）
      local cols = 8
      local tw = w * 0.4
      for i = 0, cols - 1 do
        local x = i * tw / cols
        local hh = h * (1 - (i + 0.5) / cols)
        rect(f, x, h / 2 - hh / 2, tw / cols + 0.5, hh, c3)
      end
    elseif k == "disc" then
      rect(f, 0, 0, w, h, c1)
      circle(f, w / 2, h / 2, h * 0.28, c2, true)
    elseif k == "disc_hoist" then
      rect(f, 0, 0, w, h, c1)
      rect(f, 0, 0, w * 0.28, h, c2)
      circle(f, w * 0.62, h / 2, h * 0.22, spec.e or c3, true)
    else
      rect(f, 0, 0, w, h, c1)
    end
    -- 布面：一点点从左到右的明暗 + 细边
    local sheen = rect(f, 0, 0, w, h, RGB(255, 255, 255), 0)
    local g = Instance.new("UIGradient")
    g.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.9), NumberSequenceKeypoint.new(0.45, 1), NumberSequenceKeypoint.new(1, 0.94) })
    g.Parent = sheen
    stroke(f, RGB(0, 0, 0), 1).Transparency = 0.55
    return f
  end

  function I.draw(parent, key, s, pos, col)
    local f = holder(parent, s, s, pos)
    local d = DRAW[key]
    if d then d(f, s, col or C.Theme.C.TEXT) end
    return f
  end
  I.has = function(key) return DRAW[key] ~= nil end
end

return GsIcons

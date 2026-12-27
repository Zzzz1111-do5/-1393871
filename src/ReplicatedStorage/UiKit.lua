--!optimize 2
-- 界面公用部件（用户 12-27：「你现在开始优化这个游戏的整套ui 增强代入感」「目前这套ui做的太不像真正的游戏了」）
--   原来每一页都是平涂的灰方块加字：没有材质、没有图标、所有东西一个分量。这里定一套「装甲车间」的部件，各页面都用它拼：
--   · 钢板（K.skin / K.back）：上亮下暗、顶边一线反光、底边压暗、横向拉丝纹、外面一圈软阴影
--   · 图标（K.icon）：Roblox 客户端自带的矢量图标字体 BuilderIcons（一个名字合成一个字形），不上传任何东西
--   · 按钮（K.button）、条形图（K.stat）、键帽（K.key）、小牌子（K.chip）、窗口框（K.frameUp）、进场退场（K.enter / K.leave）
--   颜色、字号、时长仍从 Theme 取（docs/style.md）。贴图都是客户端自带的 rbxasset://textures/…：某一张没有也只是少一层质感，界面照样能用
local Theme = require(script.Parent:WaitForChild("Theme"))
local K = {}
local RGB = Color3.fromRGB
local C, S, F = Theme.C, Theme.S, Theme.F

---------------------------------------------------------------- 自带贴图
K.TX = {
  noise = "rbxasset://textures/noise.dds",                                -- 32 × 32 灰噪点：横着拉长平铺 = 钢板的拉丝纹
  shadow = "rbxasset://textures/ui/Lobby/Buttons/glow_nine_slice.png",    -- 156 × 156 软边圆角块：染成黑的 = 面板底下的软阴影（九宫格）
  pool = "rbxasset://textures/ui/AvatarExperience/glowLight.png",         -- 512 × 512 一团柔光（车图后面的灯光）
  dark = "rbxasset://textures/ui/AvatarExperience/glowDark.png",          -- 512 × 512 一团暗（垫在 3D 画面上的字后面）
  band = "rbxasset://textures/gradient.png",                              -- 512 × 512 横着一条柔光（按钮上扫过的反光）
  vign = "rbxasset://textures/loading/loadingvignette.png",               -- 256 × 144 四周压暗
  camo = "rbxasset://textures/loading/darkLoadingTexture.png",            -- 512 × 512 深灰碎面纹（整屏底色页的底纹）
}

---------------------------------------------------------------- 钢板
-- 底色 + 从上到下的明暗（乘在底色上）+ 透明度。烤漆的几种（go / bad / main）不要拉丝纹：橙的、黄铜的带上横纹看着像木板
K.PL = {
  panel = { col = RGB(52, 56, 58), m = { 1, 0.7, 0.54 }, t = 0.05, grain = 0.968, hi = 0.66 },   -- 大面板
  bar = { col = RGB(46, 49, 51), m = { 1, 0.76, 0.56 }, t = 0.03, grain = 0.966, hi = 0.74 },      -- 顶栏、底栏
  btn = { col = RGB(70, 75, 78), m = { 1, 0.86, 0.7 }, t = 0.03, grain = 0.97, hi = 0.6 },        -- 按钮
  tab = { col = RGB(70, 75, 78), m = { 1, 0.9, 0.78 }, t = 1, grain = 1, hi = 1 },                -- 页签、导航（平时只有字，放上去才显出底）
  card = { col = RGB(48, 52, 54), m = { 1, 0.66, 0.46 }, t = 0.04, grain = 0.972, hi = 0.68 },    -- 车卡、物品格
  well = { col = RGB(17, 19, 20), m = { 0.62, 1, 1 }, t = 0.1, grain = 1, hi = 1 },               -- 凹下去的槽（数值条、输入框、空位）
  hud = { col = RGB(36, 40, 42), m = { 1, 0.74, 0.5 }, t = 0.2, grain = 1, hi = 0.8 },              -- 战斗画面上的底牌：熏黑的玻璃，压得住沙地和天空
  go = { col = RGB(222, 116, 34), m = { 1, 0.8, 0.56 }, t = 0, grain = 1, hi = 0.35 },         -- 全屏唯一的主按钮：橙色烤漆钢板
  bad = { col = RGB(150, 52, 40), m = { 1, 0.8, 0.62 }, t = 0.02, grain = 1, hi = 0.55 },      -- 危险操作
  main = { col = RGB(128, 100, 50), m = { 1, 0.84, 0.62 }, t = 0, grain = 1, hi = 0.5 },       -- 窗口里这一步该点的那个（研究、购买、放进阵容）：黄铜色；全屏的主按钮另有 go
}
local function gray(k) return Color3.new(k, k, k) end
local function multSeq(m)
  return ColorSequence.new({ ColorSequenceKeypoint.new(0, gray(m[1])), ColorSequenceKeypoint.new(0.5, gray(m[2])), ColorSequenceKeypoint.new(1, gray(m[3])) })
end
local FADE_ENDS = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(0.12, 0), NumberSequenceKeypoint.new(0.88, 0), NumberSequenceKeypoint.new(1, 1) })
K.FADE_ENDS = FADE_ENDS

local function mk(cls, parent, name, z)
  local o = Instance.new(cls)
  if name then o.Name = name end
  if z then o.ZIndex = z end
  o.BorderSizePixel = 0
  o.Parent = parent
  return o
end
K.mk = mk
-- 贴图层（不接收点击、不挡字）
local function tex(parent, id, name, z, t, col)
  local i = Instance.new("ImageLabel")
  i.Name = name or "Tex"
  i.BackgroundTransparency = 1
  i.BorderSizePixel = 0
  i.Image = id
  i.ImageTransparency = t or 0
  i.ImageColor3 = col or Color3.new(1, 1, 1)
  i.Size = UDim2.fromScale(1, 1)
  i.ZIndex = z or 0
  i.Parent = parent
  return i
end
K.tex = tex

-- 一条细线（两头淡出）：分隔线、顶边反光
function K.line(parent, size, pos, t, col, z, solid)
  local f = mk("Frame", parent, "Line", z or 1)
  f.Size, f.Position = size, pos or UDim2.new()
  f.BackgroundColor3, f.BackgroundTransparency = col or C.LINE, t or 0.82
  if not solid then
    local g = Instance.new("UIGradient")
    g.Transparency = FADE_ENDS
    if size.X.Scale == 0 and size.X.Offset <= 2 then g.Rotation = 90 end
    g.Parent = f
  end
  return f
end

-- 给一个框 / 按钮上钢板的样子：kind 见 K.PL；opt = { t 透明度, r 圆角, grain = false 不要拉丝纹, edge = false 不描边, z 装饰层的 ZIndex }
--   反复调用只改颜色，不会越叠越多。装饰层 ZIndex 0：要求所在的 ScreenGui 是 Sibling
function K.skin(o, kind, opt)
  opt = opt or {}
  local p = K.PL[kind or "panel"] or K.PL.panel
  o.BackgroundColor3 = opt.col or p.col
  o.BackgroundTransparency = opt.t or p.t
  o.BorderSizePixel = 0
  local g = o:FindFirstChild("SkinG")
  if not g then
    g = Instance.new("UIGradient")
    g.Name = "SkinG"
    g.Rotation = 90
    g.Parent = o
  end
  g.Color = multSeq(opt.m or p.m)
  Theme.corner(o, opt.r or Theme.R)
  if opt.edge ~= false then
    local s = o:FindFirstChild("SkinS")
    if not s then
      s = Instance.new("UIStroke")
      s.Name = "SkinS"
      s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
      s.Thickness = 1
      s.Parent = o
    end
    s.Color, s.Transparency = opt.line or RGB(6, 7, 8), opt.lineT or ((p.t >= 1) and 1 or 0.35)
  end
  local z = opt.z or 0
  local hi = o:FindFirstChild("SkinHi")
  if p.hi < 1 and opt.hi ~= false then
    if not hi then
      hi = K.line(o, UDim2.new(1, -2, 0, 1), UDim2.new(0, 1, 0, 0), p.hi, Color3.new(1, 1, 1), z)
      hi.Name = "SkinHi"
      local lo = mk("Frame", o, "SkinLo", z)
      lo.Size, lo.Position = UDim2.new(1, -2, 0, 1), UDim2.new(0, 1, 1, -1)
      lo.BackgroundColor3, lo.BackgroundTransparency = Color3.new(0, 0, 0), 0.55
    end
    hi.BackgroundTransparency = p.hi
  end
  if p.grain < 1 and opt.grain ~= false and not o:FindFirstChild("SkinGr") then
    local n = tex(o, K.TX.noise, "SkinGr", z, p.grain)
    n.ScaleType = Enum.ScaleType.Tile
    n.TileSize = UDim2.fromOffset(980, 34)   -- 一个噪点拉成三十像素长、一像素高：横向的拉丝
    Theme.corner(n, opt.r or Theme.R)
  end
  return o
end

-- 在一个（透明的）容器后面垫一块钢板 + 软阴影；o 里自己的东西 ZIndex 从 1 起都压在上面。返回那块钢板
function K.back(o, kind, opt)
  opt = opt or {}
  o.BackgroundTransparency = 1
  if opt.shadow ~= false then K.shadow(o, opt.spread or 26, opt.shadowT or 0.35) end
  local p = o:FindFirstChild("Plate")
  if not p then
    p = mk("Frame", o, "Plate", 0)
    p.Size = UDim2.fromScale(1, 1)
  end
  K.skin(p, kind, opt)
  return p
end
-- 软阴影（往外 spread 像素）：黑的软边块，九宫格拉伸
function K.shadow(o, spread, t, z)
  local s = o:FindFirstChild("Shadow")
  if not s then
    s = tex(o, K.TX.shadow, "Shadow", z or 0, t or 0.35, Color3.new(0, 0, 0))
    s.ScaleType = Enum.ScaleType.Slice
    s.SliceCenter = Rect.new(66, 66, 90, 90)
  end
  spread = spread or 26
  s.SliceScale = spread / 44
  s.Size, s.Position = UDim2.new(1, spread * 2, 1, spread * 2), UDim2.fromOffset(-spread, -spread + math.floor(spread * 0.22))
  s.ImageTransparency = t or 0.35
  return s
end
-- 一团柔光（车图后面的灯、选中的那张）
function K.pool(parent, size, pos, col, t, z)
  local i = tex(parent, K.TX.pool, "Pool", z or 0, t or 0.6, col)
  i.AnchorPoint = Vector2.new(0.5, 0.5)
  i.Size, i.Position = size, pos or UDim2.fromScale(0.5, 0.5)
  return i
end
-- 整屏不透明的底：近黑 + 淡淡的碎面纹 + 四周压暗（结算页、计分板、出击页、加载页）
function K.pageBack(o, col)
  o.BackgroundColor3, o.BackgroundTransparency = col or RGB(17, 19, 20), 0
  if not o:FindFirstChild("PageTex") then
    local a = tex(o, K.TX.camo, "PageTex", 0, 0.62)
    a.ScaleType = Enum.ScaleType.Tile
    a.TileSize = UDim2.fromOffset(620, 620)
    tex(o, K.TX.vign, "PageVign", 0, 0.12)
  end
  return o
end

---------------------------------------------------------------- 图标（BuilderIcons：客户端自带的矢量图标字体）
--   一个名字（"gear"）靠连字合成一个字形。字体没加载出来时引擎会照字母写出「gear」——所以先量一个探针：
--   合成了就约一个字号宽，没合成是一长串；确认了才给所有图标上字，确认不了就用备用的符号（× + ? …）或者空着，绝不把英文名字显示出来
local PATHS = {
  "rbxasset://LuaPackages/Packages/_Index/BuilderIcons/BuilderIcons/BuilderIcons.json",
  "rbxasset://fonts/families/BuilderIcons.json",
}
local ALT = {
  x = "×", ["x-small"] = "×", ["circle-x"] = "×", ["plus-large"] = "+", ["plus-small"] = "+", ["circle-plus"] = "+", minus = "−",
  ["circle-question"] = "?", ["circle-i"] = "i", check = "✓", ["check-large"] = "✓", ["circle-check"] = "✓",
  ["chevron-large-right"] = "›", ["chevron-large-left"] = "‹", ["chevron-large-up"] = "▴", ["chevron-large-down"] = "▾",
  ["double-chevron-large-up"] = "︽", ["double-chevron-large-down"] = "︾", star = "★", ["triangle-exclamation"] = "!",
  ["diamond-simplified"] = "◇", ["diamond-simplified/b"] = "◆", triangle = "△", ["triangle/b"] = "▲",
}
-- 用途 → 图标名（一处定，各页面一致）
K.IC = {
  menu = "house", spectate = "video-camera", help = "circle-question", settings = "gear", tree = "three-box-flowchart",
  ammo = "bullet-flying", loadout = "bullet-flying", mods = "hexagon-dot", crew = "headphones", info = "rectangle-list",
  drive = "speedometer", range = "crosshairs", hide = "eye", show = "eye", map = "location-pin-map", time = "clock",
  close = "x", add = "plus-large", lock = "lock-closed", research = "lab-beaker", speed = "speedometer", armor = "shield-check",
  pen = "crosshairs", gun = "bullet-flying", point = "flag", kill = "crosshairs", win = "trophy", rank = "star", leave = "door-open-arrow-to-bottom-right",
  sound = "speaker", mouse = "mouse-button-left", mic = "microphone", chat = "speech-bubble-round", keys = "keyboard", screen = "computer-monitor", lang = "globe-simplified",
  next = "chevron-large-right", back = "chevron-large-left", up = "chevron-large-up", down = "chevron-large-down", ok = "check-large",
  warn = "triangle-exclamation", skin = "paint-brush", gfx = "image", code = "gift-box", search = "magnifying-glass", fire = "flame",
  repair = "hexagon-dot", swap = "two-arrows-spin-clockwise", trash = "trash-can", fav = "star", alt = "arrow-large-up", radar = "wifi-signal-good", tag = "tag", wallet = "wallet", coin = "circle-star", fuel = "lightning-bolt",
}
local state, family = nil, nil   -- nil 还在确认 / true 能用 / false 用不了
local live = setmetatable({}, { __mode = "k" })
local function paintIcon(l, st)
  if state == true then
    l.FontFace = Font.new(family, st.bold and Enum.FontWeight.Bold or Enum.FontWeight.Regular)
    l.Text = st.name
  elseif state == false then
    l.Font = F.body
    l.Text = (st.bold and ALT[st.name .. "/b"]) or ALT[st.name] or ""
  else
    l.Text = ""
  end
end
local function settle(ok, fam)
  if state ~= nil then return end
  state, family = ok, fam
  for l, st in pairs(live) do pcall(paintIcon, l, st) end
end
function K.iconState() return state end
-- 开局确认一次（init.client.lua 调）：pg = PlayerGui
function K.start(pg)
  if state ~= nil or K.started then return end
  K.started = true
  local g = Instance.new("ScreenGui")
  g.Name = "IconProbe"
  g.ResetOnSpawn = false
  g.DisplayOrder = -100
  local probes = {}
  for i, p in ipairs(PATHS) do
    local l = Instance.new("TextLabel")
    l.Name = "Probe" .. i
    l.BackgroundTransparency = 1
    l.Size, l.Position = UDim2.fromOffset(600, 30), UDim2.fromOffset(-900, -100)
    l.TextSize = 20
    l.Parent = g
    local ok = pcall(function() l.FontFace = Font.new(p, Enum.FontWeight.Regular) end)
    l.Text = "double-chevron-large-right"
    if ok then table.insert(probes, { l, p }) end
  end
  g.Parent = pg
  local function check()
    for _, q in ipairs(probes) do
      local ok, w = pcall(function() return q[1].TextBounds.X end)
      if ok and w > 8 and w < 34 then
        settle(true, q[2])
        return true
      end
    end
    return false
  end
  if check() then
    g:Destroy()
    return
  end
  task.spawn(function()
    pcall(function()
      local ls = {}
      for _, q in ipairs(probes) do ls[#ls + 1] = q[1] end
      game:GetService("ContentProvider"):PreloadAsync(ls)
    end)
    local t0 = os.clock()
    while os.clock() - t0 < 20 do
      if check() then break end
      task.wait(0.2)
    end
    settle(false)
    g:Destroy()
  end)
end
-- 一个图标：px 见方；bold = 实心的那套（选中、主按钮用）。换图标、换粗细用 K.setIcon；颜色直接改 TextColor3
function K.icon(parent, name, px, col, bold, z)
  local l = Instance.new("TextLabel")
  l.Name = "Ico"
  l.BackgroundTransparency = 1
  l.BorderSizePixel = 0
  l.Size = UDim2.fromOffset(px, px)
  l.TextSize = px
  l.TextColor3 = col or C.TEXT
  l.TextXAlignment, l.TextYAlignment = Enum.TextXAlignment.Center, Enum.TextYAlignment.Center
  if z then l.ZIndex = z end
  local st = { name = K.IC[name] or name, bold = bold == true }
  live[l] = st
  l:SetAttribute("Icon", st.name)   -- 测试认图用
  paintIcon(l, st)
  l.Parent = parent
  return l
end
function K.setIcon(l, name, bold)
  local st = live[l]
  if not st then return end
  if name then
    st.name = K.IC[name] or name
    l:SetAttribute("Icon", st.name)
  end
  if bold ~= nil then st.bold = bold == true end
  paintIcon(l, st)
end

---------------------------------------------------------------- 字
-- kind = "body" | "num"（窄体数字）| "mono"；默认靠左、垂直居中、放不下截掉
function K.text(parent, str, ts, col, size, pos, align, kind)
  local t = Instance.new("TextLabel")
  t.BackgroundTransparency = 1
  t.BorderSizePixel = 0
  t.Font = (kind == "num") and F.num or F[kind or "body"] or F.body
  t.TextSize = ts or S.body
  t.TextColor3 = col or C.TEXT
  t.TextXAlignment = align or Enum.TextXAlignment.Left
  t.TextTruncate = Enum.TextTruncate.AtEnd
  t.Size = size or UDim2.new(1, 0, 0, (ts or S.body) + 5)
  t.Position = pos or UDim2.new()
  t.Text = str or ""
  t.Parent = parent
  return t
end

---------------------------------------------------------------- 据点的牌子
-- 比分条、世界里的标记、战况表共用一个样子：近黑的菱形底、归谁就是谁的颜色、占领进度从下往上涨、细边、中间一个字母。
--   菱形是图标字体里的字形（Roblox 里转了 45° 的方框边上有锯齿）。px = 菱形对角线有多宽
--   返回 o：o.f 框（名字 Point_<id>）、o.set(归属色 | nil, 进度 0–1, 进度的颜色, 边的颜色, 暗着)
function K.point(parent, id, px, z)
  local f = mk("Frame", parent, "Point_" .. id, z)
  f.BackgroundTransparency = 1
  f.AnchorPoint = Vector2.new(0.5, 0.5)
  f.Size = UDim2.fromOffset(px, px)
  local function glyph(name, bold, k, zz)
    local em = math.floor(px * 1.28 * k + 0.5)   -- 字形里菱形占一个字号的 78%
    local l = K.icon(f, "diamond-simplified", em, Color3.new(1, 1, 1), bold, zz)
    l.Name = name
    l.AnchorPoint = Vector2.new(0.5, 0.5)
    l.Position = UDim2.fromScale(0.5, 0.5)
    return l
  end
  local back = glyph("Back", true, 1.08, 1)
  back.TextColor3, back.TextTransparency = RGB(12, 14, 15), 0.34
  local own = glyph("Own", true, 0.92, 2)
  local cap = glyph("Cap", true, 0.92, 3)
  local g = Instance.new("UIGradient")
  g.Rotation = 90
  g.Parent = cap
  local edge = glyph("Edge", false, 1, 4)
  local l = K.text(f, id, math.floor(px * 0.54 + 0.5), Color3.new(1, 1, 1), UDim2.fromScale(1, 1), UDim2.new(), Enum.TextXAlignment.Center, "body")
  l.Name, l.ZIndex = "Id", 5
  l.TextTruncate = Enum.TextTruncate.None
  l.TextStrokeColor3, l.TextStrokeTransparency = Color3.new(0, 0, 0), 0.6
  own.Visible, cap.Visible = false, false
  local o, key = { f = f, letter = l, edge = edge, own = own, cap = cap }, nil
  function o.set(ownCol, k, capCol, edgeCol, dim)
    k = math.floor(math.clamp(k or 0, 0, 1) * 50 + 0.5) / 50
    local now = tostring(ownCol) .. k .. tostring(capCol) .. tostring(edgeCol) .. tostring(dim)
    if now == key then return end
    key = now
    own.Visible = ownCol ~= nil
    if ownCol then own.TextColor3, own.TextTransparency = ownCol:Lerp(Color3.new(0, 0, 0), 0.36), dim and 0.74 or 0.1 end
    cap.Visible = k > 0
    if k > 0 then
      cap.TextColor3, cap.TextTransparency = (capCol or Color3.new(1, 1, 1)):Lerp(Color3.new(0, 0, 0), 0.36), dim and 0.74 or 0.1
      if k >= 1 then
        g.Transparency = NumberSequence.new(0)
      else
        local y = 0.87 - 0.74 * k   -- 菱形的上尖、下尖在框里的 0.13、0.87
        g.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(y - 0.01, 1),
          NumberSequenceKeypoint.new(y + 0.01, 0), NumberSequenceKeypoint.new(1, 0) })
      end
    end
    edge.TextColor3, edge.TextTransparency = edgeCol or Color3.new(1, 1, 1), dim and 0.6 or 0.12
    l.TextTransparency = dim and 0.5 or 0
    l.TextStrokeTransparency = dim and 0.85 or 0.6
    back.TextTransparency = dim and 0.55 or 0.34
  end
  return o
end

-- 地图上自己那个箭头：白三角（底边缺一块、外面一圈黑）+ 前面一片淡淡的视野。parent 是放在自己位置上的小框（中心锚点），转它就行；
--   返回 { cone, arrow }
function K.mapArrow(parent, px, z)
  z = z or 1
  local function glyph(name, em, y, col, t, zz)
    local l = K.icon(parent, "triangle", em, col, true, zz)
    l.Name = name
    l.AnchorPoint = Vector2.new(0.5, 0.5)
    l.Position = UDim2.new(0.5, 0, 0.5, y)
    l.TextTransparency = t
    return l
  end
  local cw = math.floor(px * 3.2)
  local cone = glyph("Cone", cw, -math.floor(cw * 0.4), Color3.new(1, 1, 1), 0, z)
  cone.Rotation = 180   -- 尖朝自己、往前张开
  local g = Instance.new("UIGradient")
  g.Rotation = 90
  g.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(0.15, 1), NumberSequenceKeypoint.new(0.9, 0.5), NumberSequenceKeypoint.new(1, 0.5) })
  g.Parent = cone
  local ink = RGB(12, 14, 15)
  glyph("Rim", math.floor(px * 1.34 + 0.5), 0, ink, 0.15, z + 1)
  local arrow = glyph("Arrow", px, 0, Color3.new(1, 1, 1), 0, z + 2)
  glyph("Notch", math.floor(px * 0.44 + 0.5), math.floor(px * 0.3 + 0.5), ink, 0.1, z + 3)
  return { cone = cone, arrow = arrow }
end

-- 这个标签里的字有多宽（像素）：引擎量得出来就用它的，量不出来（还没挂上、字体没到）按字数估
function K.textW(l)
  local w = 0
  pcall(function() w = l.TextBounds.X end)
  if w < 1 then
    local n = 0
    for _, cp in utf8.codes(l.Text) do n += (cp < 0x2E80) and 0.55 or 1 end
    w = n * l.TextSize
  end
  return math.ceil(w)
end
-- 战斗画面上的小提示牌：图标 + 一句话，宽度跟着字走；底边可以带一道进度。
--   返回 { f, ic, t, set(图标, 字, 颜色), prog(0～1 或 nil), on(开关), w() }
function K.hudTag(parent, name, h, ts)
  h, ts = h or 24, ts or S.small
  local o = { f = mk("Frame", parent, name or "Tag", 1) }
  o.f.Size = UDim2.fromOffset(80, h)
  K.skin(o.f, "hud", { t = 0.16 })
  o.ic = K.icon(o.f, "circle-i", h - 10, C.TEXT, true, 2)
  o.ic.AnchorPoint, o.ic.Position = Vector2.new(0, 0.5), UDim2.new(0, 7, 0.5, 0)
  o.t = K.text(o.f, "", ts, C.TEXT, UDim2.new(1, -h - 4, 1, 0), UDim2.fromOffset(h + 3, 0))
  o.t.Name, o.t.ZIndex, o.t.TextTruncate = "T", 2, Enum.TextTruncate.None
  local bar = mk("Frame", o.f, "Prog", 2)
  bar.AnchorPoint, bar.Size, bar.Position = Vector2.new(0, 1), UDim2.new(1, 0, 0, 2), UDim2.fromScale(0, 1)
  bar.BackgroundColor3, bar.BackgroundTransparency, bar.Visible = Color3.new(0, 0, 0), 0.4, false
  local fl = mk("Frame", bar, "Fill", 3)
  fl.Size, fl.BackgroundColor3 = UDim2.fromScale(0, 1), C.WARN
  local lastT, lastI, lastC, lastP = nil, nil, nil, nil
  function o.w() return o.f.Size.X.Offset end
  function o.on(v) if o.f.Visible ~= v then o.f.Visible = v end end
  function o.set(icon, str, col)
    if icon and lastI ~= icon then lastI = icon K.setIcon(o.ic, icon) end
    if lastT ~= str then
      lastT = str
      o.t.Text = str
      o.f.Size = UDim2.fromOffset(h + 3 + K.textW(o.t) + 11, h)
    end
    if col and lastC ~= col then
      lastC = col
      o.t.TextColor3, o.ic.TextColor3 = col, col
    end
  end
  function o.prog(k)
    local v = k and math.floor(math.clamp(k, 0, 1) * 200 + 0.5) / 200 or nil
    if lastP == v then return end
    lastP = v
    bar.Visible = v ~= nil
    if v then fl.Size = UDim2.fromScale(v, 1) end
  end
  return o
end

---------------------------------------------------------------- 按钮
--   K.button(parent, { name, icon, text, value 右头的数值, hint 键帽, size, pos, anchor, kind = "btn" | "tab" | "go" | "well" | "bad", ts, order, align = "center", onClick })
--   放上去：底色亮一档、左边一道琥珀线从中间长出来、图标往右让 2 像素；主按钮扫过一道反光；按下去压暗。返回 按钮, { label, icon, hint, set(选中), off(不能点) }
local function lerpC(c, k) return (k >= 0) and c:Lerp(Color3.new(1, 1, 1), k) or c:Lerp(Color3.new(0, 0, 0), -k) end
function K.button(parent, o)
  local kind = o.kind or "btn"
  local pl = K.PL[kind] or K.PL.btn
  local b = Instance.new("TextButton")
  b.Name = o.name or "Btn"
  b.Text = ""
  b.AutoButtonColor = false
  b.Size, b.Position, b.AnchorPoint = o.size or UDim2.fromOffset(120, 34), o.pos or UDim2.new(), o.anchor or Vector2.zero
  if o.order then b.LayoutOrder = o.order end
  if o.z then b.ZIndex = o.z end
  K.skin(b, kind, o.skin)
  local parts = { btn = b }
  local mark = mk("Frame", b, "HoverLine", 2)
  mark.AnchorPoint = Vector2.new(0, 0.5)
  mark.Size, mark.Position = UDim2.new(0, 2, 0, 0), UDim2.new(0, 0, 0.5, 0)
  mark.BackgroundColor3 = C.WARN
  mark.Visible = o.mark ~= false   -- 横排的页签自己有下划线：不要左边这道
  local ih = o.iconSize or 18
  local center = o.align == "center" or (o.icon and not o.text)
  local tx = 12
  if o.icon then
    local ic = K.icon(b, o.icon, ih, (kind == "tab") and C.MUTE or C.TEXT, o.bold)
    if o.text then
      ic.AnchorPoint = Vector2.new(0, 0.5)
      ic.Position = UDim2.new(0, 12, 0.5, 0)
      tx = 12 + ih + 10
    else
      ic.AnchorPoint = Vector2.new(0.5, 0.5)
      ic.Position = UDim2.fromScale(0.5, 0.5)
    end
    parts.icon = ic
    parts.ix = ic.Position
  end
  if o.value ~= nil then   -- 右头一个数值（改装 5/12、乘员 3 级……）
    parts.value = K.text(b, o.value, S.small, C.MUTE, UDim2.new(0, 96, 1, 0), UDim2.new(1, -108, 0, 0), Enum.TextXAlignment.Right, "num")
    parts.value.Name = "Val"
  end
  if o.text then
    local hw = o.hint and (o.hintW or 30) or ((o.value ~= nil) and (o.valueW or 62) or 0)
    local l = K.text(b, o.text, o.ts or S.body, (kind == "tab") and C.MUTE or C.TEXT,
      center and UDim2.fromScale(1, 1) or UDim2.new(1, -tx - 10 - hw, 1, 0), center and UDim2.new() or UDim2.new(0, tx, 0, 0), center and Enum.TextXAlignment.Center or nil)
    l.Name = "Label"
    if center and o.icon then
      -- 图标 + 字整组居中：字宽定了再摆
      l.TextXAlignment = Enum.TextXAlignment.Left
      local function lay()
        local w = 0
        pcall(function() w = l.TextBounds.X end)
        local all = w + ih + 8
        parts.icon.Position = UDim2.new(0.5, -all / 2, 0.5, 0)
        parts.ix = parts.icon.Position
        l.Position = UDim2.new(0.5, -all / 2 + ih + 8, 0, 0)
        l.Size = UDim2.new(0, w + 6, 1, 0)
      end
      l.TextTruncate = Enum.TextTruncate.None
      lay()
      pcall(function() l:GetPropertyChangedSignal("TextBounds"):Connect(lay) end)
      l:GetPropertyChangedSignal("Text"):Connect(lay)
    end
    parts.label = l
  end
  if o.hint then
    parts.hint = K.key(b, o.hint, UDim2.new(1, -8, 0.5, 0), Vector2.new(1, 0.5))
  end
  local over, down = false, false
  local idleT = b.BackgroundTransparency
  local function paint(t)
    local off, sel = b:GetAttribute("Off") == true, b:GetAttribute("Sel") == true
    local k = (off and -0.35 or 0) + (sel and 0.08 or 0) + ((over and not off) and 0.13 or 0) - ((down and not off) and 0.2 or 0)
    local bt = idleT
    if kind == "tab" then bt = (over and not off) and 0.55 or (sel and 0.4 or 1) end
    if off and kind ~= "tab" then bt = math.max(idleT, 0.35) end
    Theme.tween(b, { BackgroundColor3 = lerpC((o.skin and o.skin.col) or pl.col, k), BackgroundTransparency = bt }, t or "hover", "hover")
    local fg = off and C.FAINT or ((kind == "tab" and not (over or sel)) and C.MUTE or C.TEXT)
    if parts.label then Theme.tween(parts.label, { TextColor3 = parts.labelCol or fg }, t or "hover", "hover") end
    if parts.icon then
      Theme.tween(parts.icon, { TextColor3 = parts.iconCol or fg, Position = parts.ix + UDim2.fromOffset((over and not off and o.text) and 2 or 0, 0) }, t or "hover", "hover")
    end
    local lit = (over or sel) and not off and kind ~= "go"
    Theme.tween(mark, { Size = UDim2.new(0, 2, lit and 1 or 0, 0) }, t or "hover", "hover")
  end
  parts.paint = paint
  function parts.set(on)
    b:SetAttribute("Sel", on == true)
    if parts.icon then K.setIcon(parts.icon, nil, on == true or o.bold == true) end
    paint()
  end
  function parts.off(v)
    b:SetAttribute("Off", v == true)
    paint()
  end
  if kind == "go" then K.sweep(b) end
  b.MouseEnter:Connect(function() over = true paint() if parts.sweep then parts.sweep() end end)
  b.MouseLeave:Connect(function() over, down = false, false paint() end)
  b.MouseButton1Down:Connect(function() down = true paint(0.05) end)
  b.MouseButton1Up:Connect(function() down = false paint() end)
  if o.onClick then b.MouseButton1Click:Connect(o.onClick) end
  b.Parent = parent
  return b, parts
end
-- 扫过一道反光：放上去扫一次（不循环）；返回那个触发函数
function K.sweep(b)
  local clip = mk("Frame", b, "Sweep", 0)
  clip.Size, clip.BackgroundTransparency, clip.ClipsDescendants = UDim2.fromScale(1, 1), 1, true
  local i = tex(clip, K.TX.band, "Band", 0, 1)
  i.AnchorPoint = Vector2.new(0.5, 0.5)
  i.Size, i.Position, i.Rotation = UDim2.new(0, 260, 0, 90), UDim2.fromScale(-0.3, 0.5), 72
  local last = -9
  local function go()
    if os.clock() - last < 0.7 then return end
    last = os.clock()
    i.Position, i.ImageTransparency = UDim2.fromScale(-0.25, 0.5), 0.62
    Theme.tween(i, { Position = UDim2.fromScale(1.25, 0.5), ImageTransparency = 0.8 }, 0.55, "hover")
  end
  b.MouseEnter:Connect(go)
  return go
end

-- 键帽：一个小方块写键名（出现在按钮右头、提示里）
function K.key(parent, str, pos, anchor, z)
  local w = math.max(20, 9 + 8 * utf8.len(str) + ((#str > utf8.len(str)) and 6 * utf8.len(str) or 0))
  local f = mk("Frame", parent, "Key", z or 2)
  f.AnchorPoint = anchor or Vector2.zero
  f.Size, f.Position = UDim2.fromOffset(w, 20), pos or UDim2.new()
  f.BackgroundColor3, f.BackgroundTransparency = RGB(20, 22, 24), 0.15
  Theme.corner(f, 3)
  local s = Theme.stroke(f)
  s.Transparency = 0.7
  local t = K.text(f, str, S.tiny, C.TEXT, UDim2.fromScale(1, 1), nil, Enum.TextXAlignment.Center, "num")
  t.Name = "T"
  return f, t
end
-- 小牌子（BR 1.0、III 级……）：深色凹槽里一个数
function K.chip(parent, str, size, pos, col, anchor)
  local f = mk("Frame", parent, "Chip", 2)
  f.AnchorPoint = anchor or Vector2.zero
  f.Size, f.Position = size or UDim2.fromOffset(44, 20), pos or UDim2.new()
  K.skin(f, "well", { hi = false, line = Color3.new(1, 1, 1), lineT = 0.86 })
  local t = K.text(f, str, S.small, col or C.TEXT, UDim2.fromScale(1, 1), nil, Enum.TextXAlignment.Center, "num")
  t.Name = "T"
  return f, t
end

---------------------------------------------------------------- 数值条
-- 凹槽 + 填充：返回 槽, set(0～1, 马上到位)
function K.bar(parent, size, pos, col, z)
  local w = mk("Frame", parent, "Bar", z or 1)
  w.Size, w.Position = size, pos or UDim2.new()
  w.BackgroundColor3, w.BackgroundTransparency = RGB(8, 9, 10), 0.35
  local fl = mk("Frame", w, "Fill", 1)
  fl.Size = UDim2.fromScale(0, 1)
  fl.BackgroundColor3 = col or C.NEUTRAL
  local g = Instance.new("UIGradient")
  g.Color = ColorSequence.new(gray(0.7), gray(1))
  g.Parent = fl
  local cur = nil
  return w, function(k, now)
    k = math.clamp(k or 0, 0, 1)
    if cur == k then return end
    cur = k
    if now then fl.Size = UDim2.fromScale(k, 1) else Theme.tween(fl, { Size = UDim2.fromScale(k, 1) }, "num", "out") end
  end, fl
end
-- 一行性能：图标 + 名字（灰）……数值（亮、靠右），下面一条细槽。返回 行, set(值文字, 0～1 或 nil)
function K.stat(parent, icon, label, y, w)
  local r = mk("Frame", parent, "Stat", 1)
  r.Size, r.Position, r.BackgroundTransparency = UDim2.new(1, w or 0, 0, 30), UDim2.new(0, 0, 0, y or 0), 1
  local x = 0
  if icon then
    local ic = K.icon(r, icon, 15, C.MUTE)
    ic.Position = UDim2.fromOffset(0, 3)
    x = 23
  end
  local lb = K.text(r, label, S.small, C.MUTE, UDim2.new(0.6, -x, 0, 20), UDim2.fromOffset(x, 1))
  lb.Name = "Lb"
  local v = K.text(r, "", S.body, C.TEXT, UDim2.new(0.75, 0, 0, 20), UDim2.new(0.25, 0, 0, 0), Enum.TextXAlignment.Right, "num")
  v.Name = "V"
  local bw, setB = K.bar(r, UDim2.new(1, 0, 0, 3), UDim2.new(0, 0, 0, 23))
  return r, function(str, k, now)
    v.Text = str or ""
    bw.Visible = k ~= nil
    if k then setB(k, now) end
  end, v, lb
end

---------------------------------------------------------------- 窗口
-- 给一个现成的面板装上窗口框：软阴影、钢板、46 高的标题栏（图标 + 标题 + 副标题 + 关闭）。
--   o = { icon, title, sub, close = function, h 标题栏高, closeName }；返回 { title, sub, close, head, plate }
function K.frameUp(panel, o)
  o = o or {}
  local h = o.h or 46
  local plate = K.back(panel, "panel", { t = o.t or 0.015, spread = o.spread or 34, shadowT = 0.25, r = o.r or 3 })
  local head = panel:FindFirstChild("Head")
  if not head then
    head = mk("Frame", panel, "Head", 1)
  end
  head.Size = UDim2.new(1, 0, 0, h)
  K.skin(head, "bar", { t = 0, edge = false, r = o.r or 3 })
  local under = K.line(head, UDim2.new(1, 0, 0, 1), UDim2.new(0, 0, 1, 0), 0.35, Color3.new(0, 0, 0), 2, true)
  under.Name = "Under"
  local x = o.x or 16   -- 标题从哪开始（左边要放车图的自己留）
  local ic = nil
  if o.icon then
    ic = K.icon(head, o.icon, 20, C.WARN, true)
    ic.AnchorPoint, ic.Position = Vector2.new(0, 0.5), UDim2.new(0, 16, 0.5, 0)
    x = 46
  end
  local t = K.text(head, o.title or "", S.title - 2, C.TEXT, UDim2.new(1, -x - 60, 1, 0), UDim2.fromOffset(x, 0))
  t.Name = "Title"
  local sub = nil
  if o.sub ~= nil then
    sub = K.text(head, o.sub, S.small, C.MUTE, UDim2.new(1, -x - 60, 1, 0), UDim2.fromOffset(x, 0), Enum.TextXAlignment.Left)
    sub.Name = "Sub"
    local function lay()
      local w = 0
      pcall(function() w = t.TextBounds.X end)
      sub.Position = UDim2.fromOffset(x + w + 14, 1)
      sub.Size = UDim2.new(1, -x - w - 74, 1, 0)
    end
    lay()
    pcall(function() t:GetPropertyChangedSignal("TextBounds"):Connect(lay) end)
    t:GetPropertyChangedSignal("Text"):Connect(lay)
  end
  local cb = nil
  if o.close then
    cb = K.closeBtn(head, o.close, o.closeName)
  end
  return { title = t, sub = sub, close = cb, head = head, plate = plate, icon = ic }
end
-- 右上角的关闭键：× 放上去变红
function K.closeBtn(parent, fn, name, pos)
  local b = Instance.new("TextButton")
  b.Name = name or "Close"
  b.Text, b.AutoButtonColor, b.BorderSizePixel = "", false, 0
  b.AnchorPoint = Vector2.new(1, 0.5)
  b.Size, b.Position = UDim2.fromOffset(34, 30), pos or UDim2.new(1, -9, 0.5, 0)
  b.BackgroundColor3, b.BackgroundTransparency = RGB(176, 58, 44), 1
  b.ZIndex = 3
  Theme.corner(b)
  local ic = K.icon(b, "close", 18, C.MUTE)
  ic.AnchorPoint, ic.Position = Vector2.new(0.5, 0.5), UDim2.fromScale(0.5, 0.5)
  b.MouseEnter:Connect(function()
    Theme.tween(b, { BackgroundTransparency = 0.05 }, "hover", "hover")
    Theme.tween(ic, { TextColor3 = C.TEXT }, "hover", "hover")
  end)
  b.MouseLeave:Connect(function()
    Theme.tween(b, { BackgroundTransparency = 1 }, "hover", "hover")
    Theme.tween(ic, { TextColor3 = C.MUTE }, "hover", "hover")
  end)
  b.Parent = parent
  if fn then b.MouseButton1Click:Connect(fn) end
  return b
end

-- 盖住下面一层的压暗（四周更暗）+ 居中的窗口：返回 整层, 窗口（窗口再用 K.frameUp 装框）
function K.dialog(parent, name, w, h, z)
  local d = mk("Frame", parent, name, z or 10)
  d.Size, d.BackgroundColor3, d.BackgroundTransparency = UDim2.fromScale(1, 1), RGB(8, 9, 10), 0.42
  d.Active, d.Visible = true, false
  local v = tex(d, K.TX.vign, "Vign", 0, 0.25)
  v.Size = UDim2.fromScale(1, 1)
  local p = mk("Frame", d, "Card", 1)
  p.AnchorPoint, p.Position = Vector2.new(0.5, 0.5), UDim2.fromScale(0.5, 0.5)
  p.Size, p.BackgroundTransparency, p.Active = UDim2.fromOffset(w, h), 1, true
  -- 打开时从下面滑上来一点
  d:GetPropertyChangedSignal("Visible"):Connect(function() if d.Visible then K.enter(p, "down", 1, 18) end end)
  return d, p
end
-- 一段的小标题：图标 + 字 + 后面一条淡线（right：右头再写几个淡字）。返回 那一行, 字
function K.section(parent, icon, str, pos, size, z, right)
  local r = mk("Frame", parent, "Section", z or 1)
  r.Size, r.Position, r.BackgroundTransparency = size or UDim2.new(1, 0, 0, 22), pos or UDim2.new(), 1
  local x = 0
  if icon then
    local ic = K.icon(r, icon, 15, C.WARN, true)
    ic.AnchorPoint, ic.Position = Vector2.new(0, 0.5), UDim2.new(0, 0, 0.5, 0)
    x = 22
  end
  local t = K.text(r, str, S.small, C.TEXT, UDim2.new(1, -x, 1, 0), UDim2.fromOffset(x, 0))
  t.Name = "T"
  local ln = K.line(r, UDim2.new(1, -x, 0, 1), UDim2.new(0, x, 0.5, 0), 0.86, nil, 1, true)
  local rw = 0
  if right then
    local rt = K.text(r, right, S.tiny, C.FAINT, UDim2.new(0, 160, 1, 0), UDim2.new(1, -166, 0, 0), Enum.TextXAlignment.Right)
    rt.Name = "R"
    pcall(function() rw = rt.TextBounds.X end)
    rw += 16
  else
    local g = Instance.new("UIGradient")
    g.Transparency = NumberSequence.new(0, 1)
    g.Parent = ln
  end
  local function lay()
    local w = 0
    pcall(function() w = t.TextBounds.X end)
    ln.Position, ln.Size = UDim2.new(0, x + w + 10, 0.5, 0), UDim2.new(1, -(x + w + 10 + rw), 0, 1)
  end
  lay()
  pcall(function() t:GetPropertyChangedSignal("TextBounds"):Connect(lay) end)
  return r, t
end
-- 自己占一层 ScreenGui 的窗口：按屏幕大小整体放大（1280 × 720 是 1 倍，最多 2.2），放不下就缩小；minH 给了就先压矮再缩小。
--   返回 重算()；onFit(宽, 高, 倍数)：窗口自己的坐标里现在多宽多高
function K.fit(card, w, h, minH, onFit)
  local sc = card:FindFirstChildOfClass("UIScale") or Instance.new("UIScale")
  sc.Parent = card
  local st = { w = w, h = h }
  local function go(w2, h2)
    st.w, st.h = w2 or st.w, h2 or st.h
    local c = workspace.CurrentCamera
    local vp = c and c.ViewportSize or Vector2.new(1280, 720)
    local s = math.clamp(math.min(vp.X / 1280, vp.Y / 720), 1, 2.2)
    local H = st.h
    if minH then H = math.clamp((vp.Y - 24) / s, minH, st.h) end
    local W = math.min(st.w, math.max((vp.X - 24) / s, st.w * 0.8))
    s = math.min(s, (vp.X - 16) / W, (vp.Y - 12) / H)
    sc.Scale = math.max(s, 0.3)
    card.Size = UDim2.fromOffset(W, H)
    if onFit then onFit(W, H, s) end
  end
  go()
  local c = workspace.CurrentCamera
  if c then
    local cn
    cn = c:GetPropertyChangedSignal("ViewportSize"):Connect(function()
      if not card.Parent then cn:Disconnect() return end
      go()
    end)
  end
  return go
end
-- 拖动条：凹槽 + 填充 + 一个小钢钮。返回 条, set(0～1)；onChange(0～1, 松手了没有)
function K.slider(parent, size, pos, onChange, col, z)
  local UIS = game:GetService("UserInputService")
  local b = Instance.new("TextButton")
  b.Name, b.Text, b.AutoButtonColor, b.BorderSizePixel, b.BackgroundTransparency = "Slider", "", false, 0, 1
  b.Size, b.Position = size, pos or UDim2.new()
  if z then b.ZIndex = z end
  local _, _, fl = K.bar(b, UDim2.new(1, 0, 0, 4), UDim2.new(0, 0, 0.5, -2), col)
  local knob = mk("Frame", b, "Knob", 3)
  knob.AnchorPoint, knob.Size, knob.Position = Vector2.new(0.5, 0.5), UDim2.fromOffset(10, 18), UDim2.fromScale(0, 0.5)
  K.skin(knob, "btn", { col = RGB(150, 156, 160), grain = false })
  local cur = nil
  local function set(k)
    k = math.clamp(k or 0, 0, 1)
    if k == cur then return end
    cur = k
    fl.Size, knob.Position = UDim2.fromScale(k, 1), UDim2.fromScale(k, 0.5)
  end
  local c1, c2 = nil, nil
  local function at(x) return math.clamp((x - b.AbsolutePosition.X) / math.max(b.AbsoluteSize.X, 1), 0, 1) end
  local function stop()
    if c1 then c1:Disconnect() c1 = nil end
    if c2 then c2:Disconnect() c2 = nil end
  end
  b.InputBegan:Connect(function(io)
    local t = io.UserInputType
    if t ~= Enum.UserInputType.MouseButton1 and t ~= Enum.UserInputType.Touch then return end
    stop()
    if b:GetAttribute("Off") then return end
    onChange(at(io.Position.X), false)
    -- 触屏认这一根手指（同一次触摸是同一个 InputObject）：别的手指滑动、抬起不影响
    local mouse = t == Enum.UserInputType.MouseButton1
    c1 = UIS.InputChanged:Connect(function(i2)
      if i2 == io or (mouse and i2.UserInputType == Enum.UserInputType.MouseMovement) then onChange(at(i2.Position.X), false) end
    end)
    c2 = UIS.InputEnded:Connect(function(i2)
      if i2 == io or (mouse and i2.UserInputType == t) then
        stop()
        onChange(at(i2.Position.X), true)
      end
    end)
  end)
  b.MouseEnter:Connect(function() Theme.tween(knob, { BackgroundColor3 = RGB(196, 200, 202) }, "hover", "hover") end)
  b.MouseLeave:Connect(function() Theme.tween(knob, { BackgroundColor3 = RGB(150, 156, 160) }, "hover", "hover") end)
  b.Destroying:Connect(stop)
  b.Parent = parent
  return b, set, knob, stop
end
-- 锁 + 一行字（这一级还差几辆 / 几项）：底下垫一小块深色，不被后面的连线穿过去
function K.lockNote(parent, name, str, pos, z)
  local f = mk("Frame", parent, name, z or 4)
  f.BackgroundColor3, f.BackgroundTransparency = RGB(26, 28, 30), 0.08
  f.Position, f.Size = pos, UDim2.fromOffset(200, 18)
  Theme.corner(f, 2)
  local li = K.icon(f, "lock", 12, C.MUTE, true, 2)
  li.AnchorPoint, li.Position = Vector2.new(0, 0.5), UDim2.new(0, 5, 0.5, 0)
  local t = K.text(f, str, S.tiny, C.MUTE, UDim2.new(0, 400, 1, 0), UDim2.fromOffset(23, 0))
  t.ZIndex = 2
  local function lay()
    local w = 0
    pcall(function() w = t.TextBounds.X end)
    f.Size = UDim2.fromOffset(((w > 0) and w or 160) + 31, 18)
  end
  lay()
  pcall(function() t:GetPropertyChangedSignal("TextBounds"):Connect(lay) end)
  return f
end
-- 上下滚的一块：细细的滚动条
function K.scroll(parent, name, size, pos)
  local f = Instance.new("ScrollingFrame")
  f.Name = name or "Scroll"
  f.Size, f.Position = size, pos or UDim2.new()
  f.BackgroundTransparency, f.BorderSizePixel = 1, 0
  f.ScrollBarThickness = 4
  f.ScrollBarImageColor3, f.ScrollBarImageTransparency = C.MUTE, 0.35
  f.CanvasSize = UDim2.new()
  f.ScrollingDirection = Enum.ScrollingDirection.Y
  f.ClipsDescendants = true
  f.Parent = parent
  return f
end

---------------------------------------------------------------- 进场
-- 从旁边滑进来（dir = "left" | "right" | "up" | "down"：从哪边来），i = 第几个（错开）。只动位置，不套 CanvasGroup
local base = setmetatable({}, { __mode = "k" })
function K.enter(o, dir, i, dist)
  local p = base[o] or o.Position
  base[o] = p
  dist = dist or 28
  local d = (dir == "left") and UDim2.fromOffset(-dist, 0) or (dir == "right") and UDim2.fromOffset(dist, 0)
    or (dir == "down") and UDim2.fromOffset(0, dist) or UDim2.fromOffset(0, -dist)
  if K.still and K.still() then o.Position = p return end
  o.Position = p + d
  Theme.tween(o, { Position = p }, "panel", "out", Theme.stagger(i or 1))
end
-- 位置变了（重新排版）：进场的终点跟着换
function K.rebase(o, pos)
  base[o] = pos
  o.Position = pos
end

return K

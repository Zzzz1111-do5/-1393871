-- 把玩家屏幕上显示着的界面元素按 Roblox 的排版算出方框（1280×720，UDim2 + AnchorPoint + UIListLayout + UIScale 的近似），写成 JSON
--   tools/mock/hud_render.py 画成图。hudshot.lua、uishots.lua 共用：local dump = dofile(MOCK_DIR .. "/uidump.lua")；dump(T, me, out, quiet)
return function(T, me, out, quiet)
local R, V3, Enum = T.R, T.V3, T.Enum
local print = quiet and function() end or print
local VW, VH, INSET = 1280, 720, 36
do   -- 画面多大照镜头的 ViewportSize（测试可以改：R.viewSize 手机横屏的截图、R.vpW / R.vpH hudshot 的 vp=1920x1080）；hud_render.py 用 WH=宽x高 画同样大
  local cam0 = R.services.Workspace and R.services.Workspace.CurrentCamera
  local vs0 = cam0 and cam0.ViewportSize
  if vs0 then VW, VH = vs0.X, vs0.Y end
end
local items, perGui = {}, {}
local function c3(c) return c and { math.floor(c.R * 255 + 0.5), math.floor(c.G * 255 + 0.5), math.floor(c.B * 255 + 0.5) } or nil end
local function isGui(o) return R.base.IsA(o, "GuiObject") end
local function cut(a, x, y, w, h, r)   -- 裁剪框（ClipsDescendants、CanvasGroup）：和上一层的取交集
  local b = { x, y, x + w, y + h, r or 0 }
  if not a then return b end
  return { math.max(a[1], b[1]), math.max(a[2], b[2]), math.min(a[3], b[3]), math.min(a[4], b[4]), (r and r > 0) and r or a[5] }
end
-- 3D 小窗（ViewportFrame）里的零件：镜头、光、每块的形状 / 大小 / 位置 / 颜色 / 透明度（hud_render.py 的 vp_layer 照着画，12-27）
local vpDump
local function cfN(cf) return { cf:GetComponents() } end
function vpDump(c, rec)
  local cam = c.CurrentCamera
  if not cam then return end
  local L = {}
  for _, p in ipairs(c:GetDescendants()) do
    if R.base.IsA(p, "BasePart") and (p.Transparency or 0) < 0.995 and #L < 6000 then
      local k = p._cls
      if k == "Part" then
        local sh = p.Shape
        k = sh and (sh.Name or tostring(sh)) or "Block"
      end
      local q = cfN(p.CFrame)
      local col = c3(p.Color) or { 160, 160, 160 }
      local r = { k, p.Size.X, p.Size.Y, p.Size.Z }
      for i = 1, 12 do r[4 + i] = string.format("%.5f", q[i]) + 0 end
      r[17], r[18], r[19], r[20] = col[1], col[2], col[3], p.Transparency or 0
      r[21] = p.Material and p.Material.Name or ""
      L[#L + 1] = r
    end
  end
  local q = cfN(cam.CFrame)
  local cq = {}
  for i = 1, 12 do cq[i] = q[i] end
  local ld = c.LightDirection
  rec.vpd = { cam = cq, fov = cam.FieldOfView or 70, amb = c3(c.Ambient) or { 200, 200, 200 }, lc = c3(c.LightColor) or { 140, 140, 140 },
    ld = ld and { ld.X, ld.Y, ld.Z } or { -1, -1, -1 }, ic = c3(c.ImageColor3), iT = c.ImageTransparency or 0, parts = L }
end
-- 排版（同 Roblox）：每个元素在父元素「没缩放」的坐标里按 Size / Position / AnchorPoint 排，再乘上祖先的 UIScale；
--   元素自己的 UIScale 以它的锚点为中心放大它自己和子孙（ScreenGui 底下的 UIScale 当成每个顶层元素自己的）
--   walk(o, ax, ay, uw, uh, s)：o 的框左上角在屏幕的 (ax, ay)，没缩放的大小 uw × uh，o 里面的坐标乘 s 才是屏幕像素
--   xf：祖先转过的角度合起来的变换 { deg, c, s, tx, ty }（Roblox 里子元素跟着父框绕父框的中心一起转）；cg：只算 CanvasGroup 的裁剪——
--   转过角度的元素 ClipsDescendants 裁不到（CanvasGroup 照裁）
local function xfAt(xf, x, y)
  if not xf then return x, y end
  return xf.c * x - xf.s * y + xf.tx, xf.s * x + xf.c * y + xf.ty
end
local function xfRot(xf, deg, cx, cy)   -- 先绕 (cx, cy) 转 deg，再过祖先的变换
  if not deg or math.abs(deg) < 1e-4 then return xf end
  local a = math.rad(deg)
  local c, s = math.cos(a), math.sin(a)
  local tx, ty = cx - (c * cx - s * cy), cy - (s * cx + c * cy)
  if not xf then return { deg = deg, c = c, s = s, tx = tx, ty = ty } end
  local nx, ny = xfAt(xf, tx, ty)
  return { deg = xf.deg + deg, c = xf.c * c - xf.s * s, s = xf.s * c + xf.c * s, tx = nx, ty = ny }
end
local function walk(o, ax, ay, uw, uh, s, guiName, depth, clip, ga, rootU, xf, cg)
  ga = ga or 1
  -- 子元素：有 UIListLayout 的按顺序排
  local layout = o:FindFirstChildOfClass("UIListLayout")
  local grid = o:FindFirstChildOfClass("UIGridLayout")   -- 12-07 建国的建造卡：一格一格横着排、排满换行
  local kids = {}
  for _, c in ipairs(o._kids) do if isGui(c) and c._p.Visible ~= false then kids[#kids + 1] = c end end
  if (layout or grid) and #kids > 0 then
    table.sort(kids, function(a, b)
      local la, lb = a.LayoutOrder or 0, b.LayoutOrder or 0
      if la ~= lb then return la < lb end
      return false
    end)
  elseif #kids > 1 then
    -- 12-13：没有排版的兄弟按 ZIndex 先后画（同 Roblox 的 Sibling 规则；一样大的照建的先后）——原来只按建的先后，
    --   出击页的「Dim」（ZIndex 0，后建）压在整页（Root，ZIndex 1）上面，截图整页发暗，游戏里其实在后面
    local at = {}
    for i, c in ipairs(kids) do at[c] = i end
    table.sort(kids, function(a, b)
      local za, zb = a.ZIndex or 1, b.ZIndex or 1
      if za ~= zb then return za < zb end
      return at[a] < at[b]
    end)
  end
  local cx, cy = 0, 0
  local horiz = layout and layout.FillDirection == Enum.FillDirection.Horizontal
  -- 卷动框：里面的东西按卷到的位置挪（CanvasPosition；整备的武器列表打开时卷到装着的那张）
  local scx, scy = 0, 0
  if o._cls == "ScrollingFrame" then
    local okc, cp = pcall(function() return o.CanvasPosition end)
    if okc and cp then scx, scy = cp.X, cp.Y end
  end
  local pad = layout and layout.Padding or nil
  local gidx = {}
  if grid then for gi, c in ipairs(kids) do gidx[c] = gi - 1 end end
  for _, c in ipairs(kids) do
    local sz, ps, ap = c.Size, c.Position, c.AnchorPoint
    local cuw = sz.XS * uw + sz.XO
    local cuh = sz.YS * uh + sz.YO
    local arc = c:FindFirstChildOfClass("UIAspectRatioConstraint")   -- 宽高比约束（默认 FitWithinMaxSize）：在原来的框里按比例缩
    if arc and (arc.AspectRatio or 0) > 0 then
      local ar = arc.AspectRatio
      local w2 = math.min(cuw, cuh * ar)
      cuw, cuh = w2, w2 / ar
    end
    local own = c:FindFirstChildOfClass("UIScale")
    local u = (own and own.Scale or 1) * (rootU or 1)
    local w, h = cuw * s * u, cuh * s * u
    local x, y
    if grid then
      local cs, cp = grid.CellSize, grid.CellPadding
      local gw, gh = cs.XS * uw + cs.XO, cs.YS * uh + cs.YO
      local px, py = cp.XS * uw + cp.XO, cp.YS * uh + cp.YO
      local perRow = math.max(1, math.floor((uw + px) / (gw + px)))
      local k = gidx[c] or 0
      cuw, cuh = gw, gh
      w, h = cuw * s * u, cuh * s * u
      x = ax + ((k % perRow) * (gw + px) - scx) * s
      y = ay + (math.floor(k / perRow) * (gh + py) - scy) * s
    elseif layout then
      x, y = ax + cx * s, ay + cy * s
      local padPx = pad and (pad.Scale * (horiz and uw or uh) + pad.Offset) or 0
      if horiz then cx = cx + cuw + padPx else cy = cy + cuh + padPx end
    else
      x = ax + (ps.XS * uw + ps.XO - scx) * s - ap.X * w
      y = ay + (ps.YS * uh + ps.YO - scy) * s - ap.Y * h
    end
    local sc = s * u
    local p = c._p
    local stroke = c:FindFirstChildOfClass("UIStroke")
    local corner = c:FindFirstChildOfClass("UICorner")
    local rec = { cls = c._cls, name = c._p.Name, gui = guiName, depth = depth, z = c.ZIndex or 1,
      x = x, y = y, w = w, h = h, rot = c.Rotation or 0,
      bg = c3(c.BackgroundColor3), bgT = c.BackgroundTransparency, }
    if corner then rec.corner = corner.CornerRadius.Scale * math.min(w, h) + corner.CornerRadius.Offset * sc end
    if stroke and stroke._p.Enabled ~= false then
      rec.st = c3(stroke.Color) rec.stT = stroke.Transparency rec.stW = stroke.Thickness * sc
      rec.stB = (stroke.ApplyStrokeMode == Enum.ApplyStrokeMode.Border) or nil   -- 框线（不是字的描边）：字标签上也画成框
      local sg = stroke:FindFirstChildOfClass("UIGradient")
      if sg then
        pcall(function()
          local kp = {}
          for _, k in ipairs(sg.Transparency.Keypoints) do kp[#kp + 1] = { k.Time, k.Value } end
          rec.stGrad = { rot = sg.Rotation or 0, kp = kp }
        end)
      end
    end
    if c._cls == "TextLabel" or c._cls == "TextButton" or c._cls == "TextBox" then
      rec.text, rec.tc, rec.tT, rec.ts = c.Text, c3(c.TextColor3), c.TextTransparency, (c.TextSize or 14) * sc
      rec.scaled = c.TextScaled
      rec.xa = tostring(c.TextXAlignment)
      rec.font = c.Font and c.Font.Name or nil
      rec.tsz = c.TextSize   -- 原本的字号（RichText 里 size="13" 按它换算）
      rec.tsT = c.TextStrokeTransparency   -- 字的黑描边（战场上的字）：小于 1 才画   -- 字体（hud_render.py 照它挑字：等宽、窄体、粗细；中文退到文泉驿，粗的描一圈模拟）
      rec.rich = c.RichText or nil
      rec.trunc = (c.TextTruncate == Enum.TextTruncate.AtEnd) or nil
      rec.wrap = (c.TextWrapped == true) or nil
      rec.ya = tostring(c.TextYAlignment)
      if c.FontFace then rec.ff, rec.fw = c.FontFace.Family, c.FontFace.Weight.Name end   -- 用 FontFace 设的（图标字体）
    end
    if c._cls == "ImageLabel" or c._cls == "ImageButton" then
      rec.img = c.Image rec.ic = c3(c.ImageColor3) rec.iT = c.ImageTransparency
      rec.icon = c:GetAttribute("Icon")   -- HudArt 装上的图标（HudIcons 里的名字）
      rec.pic = c:GetAttribute("PicName")   -- 写实车图（VehPics 里的名字；模拟器解不出 EditableImage，渲染时照游戏的解法还原）
      rec.apic = c:GetAttribute("AmmoPic")   -- 写实弹种图（AmmoPics 里的名字，「#g」结尾的是去色的）
      rec.apicK = c:GetAttribute("AmmoPicK")   -- 用的哪一套（1 倍 / 2 倍）
      rec.spic = c:GetAttribute("StorePic")   -- 挂载表的写实挂弹图（StorePics 里的图名）
      rec.actpic = c:GetAttribute("ActionPic")   -- 立体图标（ActionPics 里的名字：动作栏的弹、功能格、改装树的图标；「#g」结尾的是去色的）
      rec.atop = c:GetAttribute("AirTop")   -- 飞机俯视图（AirTop 里的名字：<模型键>/<层>、<模型键>/self、cls/<兵种><16 | 32>；12-06）
      rec.fit = (c.ScaleType == Enum.ScaleType.Fit) or nil
      if type(c.Image) == "string" and c.Image:match("^rbxasset://textures/") then   -- Roblox 自带的贴图：hud_render.py 按 RBXTEX 那个文件夹里的原图画
        rec.tex, rec.sty = c.Image:sub(12), c.ScaleType.Name
        if c.ScaleType == Enum.ScaleType.Tile then
          local t = c.TileSize
          rec.tile = { (t.XS * cuw + t.XO) * sc, (t.YS * cuh + t.YO) * sc }
        elseif c.ScaleType == Enum.ScaleType.Slice and c.SliceCenter then
          local q = c.SliceCenter
          rec.slice = { q.Min.X, q.Min.Y, q.Max.X, q.Max.Y, (c.SliceScale or 1) * sc }
        end
        if c.ImageRectSize.X > 0 and c.ImageRectSize.Y > 0 then rec.irect = { c.ImageRectOffset.X, c.ImageRectOffset.Y, c.ImageRectSize.X, c.ImageRectSize.Y } end
      end
    end
    rec.clip, rec.ga = clip, ga
    -- 转：自己的中心过祖先的变换，角度加起来
    local xf2 = xfRot(xf, rec.rot, x + w / 2, y + h / 2)
    if xf then
      local nx, ny = xfAt(xf, x + w / 2, y + h / 2)
      rec.x, rec.y = nx - w / 2, ny - h / 2
      rec.rot = xf.deg + (rec.rot or 0)
    end
    if xf2 and math.abs(((xf2.deg + 180) % 360) - 180) > 0.01 then rec.clip = cg end
    if c._cls == "ViewportFrame" then rec.vp = c._p.Name pcall(vpDump, c, rec) end
    local grad = c:FindFirstChildOfClass("UIGradient")
    if grad then
      pcall(function()
        local kp = {}
        for _, k in ipairs(grad.Transparency.Keypoints) do kp[#kp + 1] = { k.Time, k.Value } end
        local ck = {}   -- 颜色渐变（乘在底色上）：没开（Enabled = false）就不算
        if grad.Enabled ~= false then
          for _, k in ipairs(grad.Color.Keypoints) do ck[#ck + 1] = { k.Time, c3(k.Value) } end
        end
        rec.grad = { rot = grad.Rotation or 0, kp = kp, ck = (#ck > 0) and ck or nil, en = grad.Enabled ~= false }
        local of = grad.Offset
        if of and (of.X ~= 0 or of.Y ~= 0) then rec.grad.ox, rec.grad.oy = of.X, of.Y end
      end)
    end
    items[#items + 1] = rec
    perGui[guiName] = (perGui[guiName] or 0) + 1
    local kidClip, kidGa, kidCg = clip, ga, cg
    if c._cls == "CanvasGroup" then
      kidGa = ga * (1 - (c.GroupTransparency or 0))
      kidClip = cut(clip, x, y, w, h, rec.corner)
      kidCg = cut(cg, x, y, w, h, rec.corner)
    elseif c.ClipsDescendants then
      kidClip = cut(clip, x, y, w, h, nil)
    end
    if c._cls ~= "ViewportFrame" then walk(c, x, y, cuw, cuh, sc, guiName, depth + 1, kidClip, kidGa, nil, xf2, kidCg) end
  end
end
local pg = me:FindFirstChildOfClass("PlayerGui")
local guis = {}
for _, g in ipairs(pg._kids) do
  if g._cls == "ScreenGui" and g._p.Enabled ~= false then guis[#guis + 1] = g end
end
table.sort(guis, function(a, b) return (a.DisplayOrder or 0) < (b.DisplayOrder or 0) end)
for gi, g in ipairs(guis) do
  local top = g.IgnoreGuiInset and 0 or INSET
  local n0 = #items
  local gu = g:FindFirstChildOfClass("UIScale")
  walk(g, 0, top, VW, VH - top, 1, g._p.Name .. "#" .. gi, 0, nil, nil, gu and gu.Scale or nil)
  for i = n0 + 1, #items do items[i].order = (g.DisplayOrder or 0) * 1000 + gi end
end
-- 世界里的牌子（BillboardGui：大战略的部队计数牌、城市名）：按 Adornee 的位置投到屏幕上，大小按 Size 的像素部分
do
  local camO = R.services.Workspace.CurrentCamera
  local bbs = {}
  for _, d in ipairs(pg:GetDescendants()) do if d._cls == "BillboardGui" then bbs[#bbs + 1] = d end end
  for _, d in ipairs(R.services.Workspace:GetDescendants()) do if d._cls == "BillboardGui" then bbs[#bbs + 1] = d end end
  local nb = 0
  for _, bb in ipairs(bbs) do
    local ad = bb.Adornee or (bb._parent and R.base.IsA(bb._parent, "BasePart") and bb._parent) or nil
    if camO and bb._p.Enabled ~= false and ad then
      local okp, pos = pcall(function() return ad.Position + bb.StudsOffsetWorldSpace end)
      if okp then
        local dist = (pos - camO.CFrame.Position).Magnitude
        local sp, on = camO:WorldToViewportPoint(pos)
        if on and dist <= (bb.MaxDistance or math.huge) then
          local w, h = bb.Size.XO, bb.Size.YO
          local n0 = #items
          walk(bb, sp.X - w / 2, sp.Y - h / 2, w, h, 1, "Billboard", 0, nil, nil, nil)
          for i = n0 + 1, #items do items[i].order = (bb.AlwaysOnTop and -50 or -60) end   -- 世界里的牌子在所有 ScreenGui 底下
          nb = nb + 1
        end
      end
    end
  end
  if nb > 0 then print(string.format("世界里的牌子 %d 块", nb)) end
end
print(string.format("显示着的界面元素 %d 个；按 ScreenGui：", #items))
local rows = {}
for k, v in pairs(perGui) do rows[#rows + 1] = { k = k, v = v } end
table.sort(rows, function(a, b) return a.v > b.v end)
for _, r in ipairs(rows) do print(string.format("  %4d  %s", r.v, r.k)) end
-- 每个 ScreenGui 下面显示着的第一层（看是哪些面板）
print("各 ScreenGui 显示着的第一层：")
for _, g in ipairs(guis) do
  local names = {}
  for _, c in ipairs(g._kids) do
    if isGui(c) and c._p.Visible ~= false then names[#names + 1] = c._p.Name end
  end
  print(string.format("  %s（DisplayOrder %s）：%s", g._p.Name, tostring(g.DisplayOrder), table.concat(names, "、")))
end
-- 屏幕上有字的（找旧界面的提示、按键说明）
print("有字的元素：")
for _, it in ipairs(items) do
  if it.text and it.text ~= "" and (it.tT or 0) < 0.95 and it.x < VW and it.y < VH and it.x + it.w > 0 and it.y + it.h > 0 then
    print(string.format("  [%s] %s (%.0f,%.0f %.0fx%.0f) %q", it.gui, it.name, it.x, it.y, it.w, it.h, it.text:sub(1, 60)))
  end
end
-- 机头的全息标记（AirHud：机头前方 3D 的一块面，不在 ScreenGui 里）：四个角投到屏幕上，hud_render.py 按透视把图贴上去
do
  local camO = R.services.Workspace.CurrentCamera
  local hp = camO and camO:FindFirstChild("NoseHolo")
  local sg = hp and hp:FindFirstChild("NoseHoloGui")
  local im = sg and sg:FindFirstChild("NoseHoloArt")
  if hp and sg and sg.Enabled and im then
    local cf, sz = hp.CFrame, hp.Size
    local q = {}
    for _, c in ipairs({ { -1, 1 }, { 1, 1 }, { 1, -1 }, { -1, -1 } }) do   -- 背面（朝镜头）看过去：左上、右上、右下、左下
      local sp = camO:WorldToViewportPoint(cf * V3(c[1] * sz.X / 2, c[2] * sz.Y / 2, sz.Z / 2))
      q[#q + 1] = { sp.X, sp.Y }
    end
    table.insert(items, 1, { quad = q, icon = im:GetAttribute("Icon"), ic = c3(im.ImageColor3), iT = im.ImageTransparency, order = -100,
      x = q[1][1], y = q[1][2], w = 1, h = 1, gui = "NoseHolo", name = "NoseHolo" })
    print(string.format("机头全息标记：四个角 (%.0f,%.0f) (%.0f,%.0f) (%.0f,%.0f) (%.0f,%.0f)", q[1][1], q[1][2], q[2][1], q[2][2], q[3][1], q[3][2], q[4][1], q[4][2]))
  else
    print("机头全息标记：没显示")
  end
end
-- 瞄准镜的调色（Drive.lua 的 SightCC）：只作用在 3D 画面上，hud_render.py 先调背景再画界面
do
  local cc = R.services.Lighting and R.services.Lighting:FindFirstChild("SightCC")
  if cc and cc.Enabled then
    local t = cc.TintColor
    table.insert(items, 1, { cc = { t.R, t.G, t.B, cc.Saturation, cc.Contrast, cc.Brightness }, order = -200, x = 0, y = 0, w = 1, h = 1, gui = "SightCC", name = "SightCC" })
  end
end
if out then
  local function enc(v)
    local t = type(v)
    if t == "number" then return (v ~= v or v == math.huge or v == -math.huge) and "0" or ((v == math.floor(v) and string.format("%d", v)) or string.format(math.abs(v) < 2 and "%.5f" or "%.2f", v)) end
    if t == "string" then return '"' .. v:gsub('[%c"\\]', function(ch) return string.format("\\u%04x", ch:byte()) end) .. '"' end
    if t == "boolean" then return tostring(v) end
    if t == "table" then
      if #v > 0 or next(v) == nil then
        local o = {}
        for i, x in ipairs(v) do o[i] = enc(x) end
        return "[" .. table.concat(o, ",") .. "]"
      end
      local o = {}
      for k, x in pairs(v) do o[#o + 1] = enc(tostring(k)) .. ":" .. enc(x) end
      return "{" .. table.concat(o, ",") .. "}"
    end
    return "null"
  end
  local f = assert(io.open(out, "w"))
  f:write(enc(items))
  f:close()
  print("写到 " .. out)
end
return items
end

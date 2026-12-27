--!native
--!optimize 2
-- Roblox全面大战场（客户端）——战雷式伤害的界面（用户 11-24「把整个游戏做成战雷」：乘员和模块伤害 + X 光回放）
--   · 命中提示（打出去的）：准星下面一行——击穿（橙）/ 未击穿（灰）/ 跳弹（黄）/ 已击毁（红：弹药殉爆、车组全灭、烧毁），
--     后面跟这一发伤了谁：「炮长阵亡 · 炮闩损毁 · 起火」
--   · X 光命中回放（右上一个窗，照战雷：贴近命中点看，三到七秒）：目标车的外形半透明、里面的乘员和模块素模，打坏的上色（受损黄、
--     打坏近黑 + 橙框、乘员受伤黄 / 阵亡红），弹药 / 发动机标识色（洋红 / 电光蓝）；上面正中结果字，窗口下面车组和一行行损伤；
--     弹芯 / 射流一道橙线、破片一锥灰白线、打中东西的地方红点、命中点一团红光（服务器、客户端用同一个伪随机，画出来和算的一样）；
--     跳弹 / 没击穿也放（静止的，弹开的方向一截橙线）
--   · 自己的车挨打：底下一行红字「被击穿：装填手阵亡」；左下车组 / 模块面板（驾 / 炮 / 车 / 装，发 / 传 / 履 / 炮管 / 闩 / 驱 / 弹 / 油），
--     起火、维修进度、「Y 维修 / 灭火」提示；换位「装填手 6 秒后接替炮长」
--   服务器 Wt.lua 发 { op = "wtHit" / "wtHurt" / "wtSwap" / "wtSwapped" / "wtFireOut" / "wtFixed" }，车的状态在实体属性 WtC / WtM / WtF / WtFix
local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local UIS = game:GetService("UserInputService")
local TweenService = game:GetService("TweenService")

local WtHud = {}

function WtHud.init(G)
  local W = require(RS:WaitForChild("WtDamage"))
  local VD = require(RS:WaitForChild("VehDefs"))
  local okPH, PH = pcall(function() return require(RS:WaitForChild("WtPhys", 10)) end)   -- 车里的物理（12-01，X 光按它画弹芯、破片的真路径）
  if not okPH then PH = nil end
  local XO = nil   -- X 透视（XrayOwn.lua）的共用形状：X 光回放里的乘员也画成零件拼的人
  do
    local ms = script.Parent and script.Parent:FindFirstChild("XrayOwn")
    if ms then
      local ok, r = pcall(require, ms)
      if ok and type(r) == "table" then XO = r end
    end
  end
  local XR = nil   -- 回放里飞进去的那一发：按型号拼的弹 / 导弹模型（XrRound.lua，12-03）
  do
    local ms = script.Parent and script.Parent:FindFirstChild("XrRound")
    if ms then
      local ok, r = pcall(require, ms)
      if ok and type(r) == "table" then XR = r end
    end
  end
  local V2, V3, UD2 = Vector2.new, Vector3.new, UDim2.new
  local CF = CFrame.new
  local RGB = Color3.fromRGB
  local me = Players.LocalPlayer
  local function T(k, ...) return G.T and G.T(k, ...) or k end
  local BOLD, MONO = Enum.Font.Roboto, Enum.Font.RobotoMono
  local mobile = UIS.TouchEnabled and not UIS.KeyboardEnabled
  local TH = G.Theme   -- 统一外观（docs/style.md）
  local OK, HURT, DEAD, GREY = TH.C.GOOD, TH.C.WARN, TH.C.BAD, TH.C.MUTE
  -- 打中的结果（站在开炮的人这边说）：击毁白、击穿琥珀、跳弹 / 没击穿灰（统一外观：红只留给「敌人、危险」）
  local PEN, RIC, KILL = TH.C.WARN, TH.C.MUTE, TH.C.TEXT

  local gui = Instance.new("ScreenGui")
  gui.Name = "WtHud"
  gui.ResetOnSpawn = false
  gui.IgnoreGuiInset = true
  gui.DisplayOrder = 6
  gui.Parent = me:WaitForChild("PlayerGui")

  local function label(parent, text, size, pos, ts, color, font, anchor, align)
    local l = Instance.new("TextLabel")
    l.Size, l.Position, l.AnchorPoint = size, pos or UD2(), anchor or V2()
    l.BackgroundTransparency = 1
    l.Text, l.TextSize, l.TextColor3, l.Font = text or "", ts or 14, color or Color3.new(1, 1, 1), font or BOLD
    l.TextXAlignment = align or Enum.TextXAlignment.Center
    l.TextStrokeTransparency, l.TextStrokeColor3 = 0.35, RGB(0, 0, 0)
    l.Parent = parent
    return l
  end
  local function frame(parent, size, pos, color, tr, anchor)
    local f = Instance.new("Frame")
    f.Size, f.Position, f.AnchorPoint = size, pos or UD2(), anchor or V2()
    f.BackgroundColor3, f.BackgroundTransparency, f.BorderSizePixel = color or RGB(0, 0, 0), tr or 0, 0
    f.Parent = parent
    return f
  end

  -- 并列的几样用顿号隔开（中文「、」，别的语言「, 」）：12-06 用户「现在的文字和ui ai感强」——原来一律「 · 」串起来
  local function sep() return (G.isZh and G.isZh()) and "、" or ", " end
  local function partName(p)
    if p.kind == "crew" then return T("wt.r." .. (p.seat or p.k)) end
    return T("wt.m." .. p.k)
  end
  -- 击毁的原因（标题字）：弹药殉爆 / 烧毁 / 超压（12-01）/ 别的
  local function killWord(m)
    return T((m.why == "ammo") and "wt.killAmmo" or ((m.why == "fire") and "wt.killFire" or ((m.why == "ovp") and "wt.killOvp" or "wt.kill")))
  end
  -- 这一下伤了谁：「炮长阵亡 · 发动机损毁 · 起火」；有人挨了超压（12-01，服务器 Wt.lua overpress）打头写「超压」
  local function details(m)
    local bits = {}
    if m.ovp then table.insert(bits, T("wt.ovp")) end
    -- 同一个人 / 同一件这一下先伤后毁（破片先打伤、超压再打死）：只写最后那个状态（原来写成「驾驶员重伤 · 驾驶员阵亡」）
    local last, order = {}, {}
    for _, p in ipairs(m.parts or {}) do
      local key = ((p.kind == "crew") and "c:" or "m:") .. tostring((p.kind == "crew") and (p.seat or p.k) or p.k)
      if not last[key] then order[#order + 1] = key last[key] = p
      elseif (tonumber(p.s) or 2) < (tonumber(last[key].s) or 2) then last[key] = p end
    end
    for _, key in ipairs(order) do
      local p = last[key]
      if p.kind == "crew" then
        table.insert(bits, partName(p) .. T((p.s == 0) and "wt.dead" or "wt.hurt"))
      elseif p.s == 0 then
        table.insert(bits, partName(p) .. T("wt.broken"))
      elseif p.s == 1 then
        table.insert(bits, partName(p) .. T("wt.damaged"))
      end
    end
    if m.blow then table.insert(bits, T("wt.blowout")) end
    if m.fire then table.insert(bits, T("wt.onFire")) end
    return table.concat(bits, sep()), bits
  end

  ---------------------------------------------------------------- 命中提示（打出去的）

  local hitBox = frame(gui, UDim2.fromOffset(640, 52), UD2(0.5, 0, 0.5, 70), RGB(0, 0, 0), 1, V2(0.5, 0))
  hitBox.Name = "WtHitText"
  local hitTop = label(hitBox, "", UD2(1, 0, 0, 24), UD2(0, 0, 0, 0), 20, PEN, TH.F.bold)
  hitTop.Name = "Result"
  local hitSub = label(hitBox, "", UD2(1, 0, 0, 18), UD2(0, 0, 0, 26), 14, TH.C.TEXT)
  hitSub.Name = "Detail"
  hitBox.Visible = false
  local hitUntil = 0
  -- 出现、换内容、消失（11-27 审查）：原来每来一条都从 1.15 倍瞬间跳回去再缩——机炮一秒 3～30 条，缩放永远走不完，正中那行字一直在闪
  --   （docs/style.md「正中：命中提示（一闪就走）」）。现在只在三种时候轻轻弹一下（1.07 倍，0.12 秒）：原来没显示、结果升级了
  --   （击穿 → 击毁 / 致命）、离上次弹超过 0.4 秒；连着来的只换字。到点不再一下子没了：字 0.18 秒淡掉再藏（又来一条就接着显示）
  local HIT_FADE = 0.18
  local hitRank, hitPopAt = 0, -9
  local function hitShown(rank)
    local now = os.clock()
    local was = hitBox.Visible and now <= hitUntil   -- 正在淡出的当成没显示：重新弹出来
    if hitTop.TextTransparency ~= 0 then
      hitTop.TextTransparency, hitTop.TextStrokeTransparency = 0, 0.35
      hitSub.TextTransparency, hitSub.TextStrokeTransparency = 0, 0.35
    end
    hitBox.Visible = true
    if not was or rank > hitRank or now - hitPopAt > 0.4 then
      hitPopAt = now
      if G.uiPop then G.uiPop(hitBox, 1.07) end
    end
    hitRank = was and math.max(hitRank, rank) or rank   -- 显示期间只记最高一级（机炮打车击穿、跳弹混着来，跳弹 → 击穿不算升级）
  end
  local function showHit(m)
    local top, col
    if m.kill then
      top, col = killWord(m), KILL
    elseif m.r == "pen" then top, col = T("wt.pen"), PEN
    elseif m.r == "ric" then top, col = T("wt.ric"), RIC
    elseif m.r == "np" then top, col = T("wt.np"), GREY
    elseif m.r == "ram" then top, col = T("wt.ram"), PEN   -- 撞车撞伤了对面（用户「把123做掉」③，Wt.lua G.wtImpact）
    else top, col = T("wt.hit"), PEN end
    hitTop.Text, hitTop.TextColor3 = top, col
    if m.kill then G.wtKillShownAt = os.clock() end   -- Hud.lua 的 G.pop 看到就不再弹第二条「击毁 XX」（屏幕中间只留一处）
    -- 12-04 用户「文字太尴尬了」：击毁了只写那一个词（原来后面跟一长串「炮管损毁 · 观瞄损毁 · 驾驶员阵亡 · ……」）；
    --   没击毁的最多写三样（伤了谁、坏了什么看命中回放）
    local sub, bits = details(m)
    if m.kill then
      sub = ""
    elseif bits and #bits > 3 then
      sub = table.concat(bits, sep(), 1, 3)
    end
    if (m.r == "np" or m.r == "ric") and m.pen and m.arm then sub = T("wt.mm", m.arm, m.pen) .. ((sub ~= "") and ("   " .. sub) or "") end
    -- 打在哪块板上（12-01 真外形：服务器给的 lb，Lang 的 wt.pl.<名>：首上、炮盾、座圈……）
    --   有超压的：「超压」照旧打头（12-01 超压那边的规矩），板的名字跟在后面
    if type(m.lb) == "string" then
      local pk = "wt.pl." .. m.lb
      local pn = T(pk)
      if pn ~= pk then
        local ov = m.ovp and T("wt.ovp") or nil
        if ov and sub:sub(1, #ov) == ov then
          local rest = sub:sub(#ov + 1):gsub("^[%s、,]*", "")
          sub = ov .. sep() .. pn .. ((rest ~= "") and (sep() .. rest) or "")
        else
          sub = pn .. ((sub ~= "") and ("   " .. sub) or "")
        end
      end
    end
    hitSub.Text = sub
    hitShown(m.kill and 3 or ((m.r == "pen") and 2 or 1))
    hitUntil = os.clock() + (m.kill and 3.6 or 2.6)
  end

  -- 飞机（WtAir.lua）：打中了哪块、断翼 / 起火 / 漏油 / 飞行员昏迷
  local function airBits(m)
    local bits, seen = {}, {}
    for _, ev in ipairs(m.ev or {}) do
      if not seen[ev] then seen[ev] = true table.insert(bits, T("wta.e." .. ev)) end
    end
    if #bits == 0 then
      for _, k in ipairs(m.parts or {}) do
        if not seen[k] then seen[k] = true table.insert(bits, T("wta.p." .. k)) end
      end
    end
    return table.concat(bits, sep())
  end
  local function showAirHit(m)
    local big = false
    for _, ev in ipairs(m.ev or {}) do if ev ~= "leak" then big = true end end
    hitTop.Text = T(big and "wta.crit" or "wt.hit")
    hitTop.TextColor3 = big and KILL or PEN
    hitSub.Text = airBits(m)
    hitShown(big and 3 or 1)
    hitUntil = os.clock() + (big and 3 or 1.6)
  end

  ---------------------------------------------------------------- X 光命中回放

  -- 11-28（用户「跟战雷还是有区别」）：照战雷的命中回放重排——右上角（我们右上是小地图：在它下面）、没有边框和标题栏；
  --   上面正中一个结果字（命中 / 击穿 / 已击毁），窗口下面右对齐「车组 存活 / 总数」、红字一行行写打坏了什么，左边一排模块小牌
  local XW, XH = mobile and 270 or 400, mobile and 152 or 225
  local xr = frame(gui, UDim2.fromOffset(XW, XH + 132), mobile and UD2(1, -12, 0, 120) or UD2(1, -20, 0, 18), RGB(0, 0, 0), 1, V2(1, 0))
  G.wtHitWin = xr   -- 瞄准镜的读数让开它（FilmSight.lua）
  xr.Name = "WtXray"
  xr.Visible = false
  local vp = Instance.new("ViewportFrame")
  vp.Name = "View"
  vp.Size, vp.Position = UDim2.fromOffset(XW, XH), UD2(0, 0, 0, 0)
  -- 战雷的命中回放：整个是浅灰蓝的素模（车壳、部件一个色调），只有打坏的东西上色；底色近黑、一盏偏上的主光，面有明暗
  vp.BackgroundColor3, vp.BackgroundTransparency = RGB(12, 14, 17), 0.06
  vp.Ambient, vp.LightColor, vp.LightDirection = RGB(146, 152, 162), RGB(212, 216, 224), V3(-0.4, -1, -0.6)
  vp.Parent = xr
  do
    local c = Instance.new("UICorner")
    c.CornerRadius = UDim.new(0, 6)
    c.Parent = vp
  end
  local xTitle = label(xr, "", UD2(1, -20, 0, 22), UD2(0.5, 0, 0, 6), 17, RGB(240, 214, 70), TH.F.bold, V2(0.5, 0))
  xTitle.Name = "XrTitle"
  xTitle.ZIndex = 3
  xTitle.TextStrokeTransparency, xTitle.TextStrokeColor3 = 0.35, RGB(0, 0, 0)
  -- 窗口下面：右边「车组 2 / 4」，下面红字一行一个打坏的东西；左边一排模块小牌（这一发打到的亮起来）
  local xCrew = label(xr, "", UD2(0, 170, 0, 18), UD2(1, -2, 0, XH + 6), 14, RGB(206, 212, 218), BOLD, V2(1, 0), Enum.TextXAlignment.Right)
  xCrew.Name = "XrCrew"
  xCrew.RichText = true
  local xDmg = {}
  for i = 1, 6 do
    local l = label(xr, "", UD2(0, 240, 0, 17), UD2(1, -2, 0, XH + 6 + i * 17), 14, RGB(236, 64, 52), BOLD, V2(1, 0), Enum.TextXAlignment.Right)
    l.Name = "XrDmg" .. i
    l.TextStrokeTransparency = 0.25
    xDmg[i] = l
  end
  local XR_TAGS = { "breech", "engine", "trans", "track", "tdrive", "edrive" }   -- 炮、发动机、传动、履带、方向机、高低机
  local xTags = {}
  for i, k in ipairs(XR_TAGS) do
    local f = frame(xr, UDim2.fromOffset(22, 18), UD2(0, 2 + (i - 1) * 25, 0, XH + 6), RGB(16, 20, 24), 0.35)
    f.Name = "XrTag_" .. k
    local c = Instance.new("UICorner")
    c.CornerRadius = UDim.new(0, 3)
    c.Parent = f
    xTags[k] = label(f, T("wt.ms." .. k), UD2(1, 0, 1, 0), UD2(), 11, RGB(120, 126, 132), BOLD)
  end
  local vcam = Instance.new("Camera")
  vcam.FieldOfView = 46
  vcam.Parent = vp
  vp.CurrentCamera = vcam
  local world = Instance.new("WorldModel")
  world.Parent = vp
  local xrUntil, xrSpin, xrC, xrDist, xrDir = 0, 0, V3(), 12, V3(0, 0, -1)   -- xrC：静止的回放绕着看的那一点（命中点附近）

  local function box(size, cf, color, tr, mat)
    local p = Instance.new("Part")
    p.Anchored, p.CanCollide, p.CanQuery, p.CanTouch, p.CastShadow = true, false, false, false, false
    p.Size = V3(math.max(size.X, 0.05), math.max(size.Y, 0.05), math.max(size.Z, 0.05))
    p.CFrame = cf
    p.Color, p.Transparency = color, tr or 0
    p.Material = mat or Enum.Material.SmoothPlastic
    p.TopSurface, p.BottomSurface = Enum.SurfaceType.Smooth, Enum.SurfaceType.Smooth
    p.Parent = world
    return p
  end
  local function line(a, b, color, th)
    local d = b - a
    if d.Magnitude < 0.05 then return end
    return box(V3(th or 0.12, th or 0.12, d.Magnitude), CFrame.lookAt((a + b) / 2, b), color, 0, Enum.Material.Neon)
  end
  local function entModel(id)
    local f = workspace:FindFirstChild("Ents")
    if not f then return nil end
    for _, em in ipairs(f:GetChildren()) do if em:GetAttribute("EntId") == id then return em end end
    return nil
  end
  -- 状态：先看实体属性（服务器刚写的），这一发报来的（m.parts：打到的乘员 / 模块打完以后的状态）盖在上面——
  --   11-28：原来只看属性，开炮的人这边那辆车没流下来（远、刚出生）时全按没事画，打死的驾驶员还是绿的
  local function states(em, d, m)
    local lay = W.layout(d)
    local cs, ms = {}, {}
    local wc = em and em:GetAttribute("WtC")
    local wm = em and em:GetAttribute("WtM")
    local i = 0
    for tok in string.gmatch(wc or "", "[^,]+") do i += 1 cs[i] = tonumber(string.sub(tok, 1, 1)) or 2 end
    for j = 1, #(wm or "") do ms[j] = tonumber(string.sub(wm, j, j)) or 2 end
    local out = {}
    local ci, mi = 0, 0
    for _, it in ipairs(lay.list) do
      if it.kind == "crew" then ci += 1 out[it] = cs[ci] or 2 else mi += 1 out[it] = ms[mi] or 2 end
    end
    if m and m.parts then
      local byK = {}
      for _, it in ipairs(lay.list) do byK[it.k] = it end
      for _, pt in ipairs(m.parts) do
        local it = pt.k and byK[pt.k]
        if it and type(pt.s) == "number" then out[it] = math.min(out[it] or 2, pt.s) end
      end
    end
    return out
  end
  ---------------------------------------------------------------- X 光：射流的慢放动画
  --   用户 11-24 夜「射流弹击中别的坦克的 x 光动画要有特殊效果」：破甲 / 金属射流弹打穿时 X 光窗口里慢放——
  --   ① 弹飞进来（镜头从来弹方向斜上方推近到命中点）② 打上装甲：一团白闪、贴着装甲面一圈冲击波、窗口底色轻轻亮一下、镜头一震，弹坑烧红再冷下去
  --   ③ 白热的射流一点点钻进车里（越往里越慢），射流头一颗亮球、光套跳动，经过的地方甩出熔化的金属珠（白 → 橙 → 暗红），
  --      后面一截慢的杵体（真的聚能装药：射流头每秒七八公里，杵体只有几百米）④ 破片一根根往外长，打到的乘员 / 模块闪红再定色
  --   ⑤ 弹药殉爆一团火球 / 起火一簇火 ⑥ 镜头一直贴着命中点（11-28 照战雷，不再拉回去看整辆车），打完稍退一点；
  --   左下小字：车名 · 距离、弹种 · 穿深 / 等效毫米；击毁时上面的结果字换成「已击毁——弹药殉爆」
  local xInfo = label(xr, "", UD2(0, XW - 16, 0, 30), UD2(0, 8, 0, XH - 34), 11, RGB(196, 204, 212), BOLD, nil, Enum.TextXAlignment.Left)
  xInfo.Name = "XrInfo"
  xInfo.ZIndex = 3
  xInfo.TextWrapped, xInfo.TextYAlignment = true, Enum.TextYAlignment.Bottom   -- 长的字幕（弹种说明 + 穿深）折成两行，不再出框
  xInfo.TextStrokeTransparency, xInfo.TextStrokeColor3 = 0.3, RGB(6, 8, 10)
  local xName = ""   -- 车名 · 距离（字幕第一行）
  local VP_BG, INFO = RGB(12, 14, 17), RGB(196, 204, 212)
  local function setInfo(txt) xInfo.Text = (txt and txt ~= "") and (xName .. "\n" .. txt) or xName end
  -- 窗口下面（战雷的回放）：右边「车组 存活 / 总数」，下面一行一个这一发打坏的东西（打坏 / 阵亡红、受损 / 重伤黄、起火 / 殉爆橙）——
  --   慢放的时候跟着射流 / 破片到的那一刻一行行冒出来；左边的模块小牌：冒出来的那一行是哪块，那块亮起来（坏了红、伤了黄）
  local TAG_OF = { breech = "breech", engine = "engine", trans = "trans", trackL = "track", trackR = "track", tdrive = "tdrive", edrive = "edrive" }
  local TAG_IDLE, DMG_RED, DMG_YEL, DMG_FIRE = RGB(120, 126, 132), RGB(236, 64, 52), RGB(255, 206, 60), RGB(255, 140, 40)
  local KILLC_T = RGB(255, 92, 64)   -- 击毁（同下面 KILLC）
  local TITLE_Y, TITLE_GREY = RGB(240, 214, 70), RGB(196, 202, 208)
  local xrLines, xrSeen = {}, {}   -- 这一回放（连发叠画时这几发一起）的损伤行：{ text, col, at, rank, tag, s }
  local function hex(c) return string.format("#%02X%02X%02X", math.floor(c.R * 255 + 0.5), math.floor(c.G * 255 + 0.5), math.floor(c.B * 255 + 0.5)) end
  local function dmgReset()
    table.clear(xrLines)
    table.clear(xrSeen)
    for _, l in ipairs(xDmg) do l.Visible = false end
    for _, l in pairs(xTags) do l.TextColor3 = TAG_IDLE l.Parent.BackgroundTransparency = 0.35 end
    xCrew.Text = ""
  end
  local function dmgAdd(key, text, col, at, rank, tag, sv)
    local L = xrSeen[key]
    if L then   -- 同一件后来更坏了（受损 → 打坏）：改那一行
      if rank > L.rank then L.text, L.col, L.rank, L.s = text, col, rank, sv end
      L.at = math.min(L.at, at)
      return
    end
    L = { text = text, col = col, at = at, rank = rank, tag = tag, s = sv }
    xrSeen[key] = L
    table.insert(xrLines, L)
  end
  local function dmgFill(m, atOf)   -- atOf(p)：这一件慢放里第几秒到（nil：马上写）；p = nil 是起火 / 殉爆
    local ov = m.ovp and m.xr and m.xr.ovp   -- 超压（12-01）：第一行写 100 千帕、30 千帕各多少米（真的半径；窗口里的两个红球可能缩过）
    if type(ov) == "table" and ov.r1 and ov.r2 then
      dmgAdd("ovp", T("wt.xrOvp", string.format("%.1f", ov.r1 / W.M), string.format("%.1f", ov.r2 / W.M)), DMG_RED, atOf and atOf(nil) or 0, 2)
    end
    for _, p in ipairs(m.parts or {}) do
      local sv = type(p.s) == "number" and p.s or 1
      local at = atOf and atOf(p) or 0
      if p.kind == "crew" then
        if sv < 2 then dmgAdd("c:" .. tostring(p.seat or p.k), partName(p) .. T((sv == 0) and "wt.dead" or "wt.hurt"), (sv == 0) and DMG_RED or DMG_YEL, at, 2 - sv) end
      elseif sv < 2 then
        dmgAdd("m:" .. tostring(p.k), partName(p) .. T((sv == 0) and "wt.broken" or "wt.damaged"), (sv == 0) and DMG_RED or DMG_YEL, at, 2 - sv, TAG_OF[p.k], sv)
      end
    end
    if m.blow then dmgAdd("blow", T("wt.blowout"), DMG_FIRE, atOf and atOf(nil) or 0, 1) end
    if m.fire then dmgAdd("fire", T("wt.onFire"), DMG_FIRE, atOf and atOf(nil) or 0, 1) end
  end
  local function dmgStep(t)
    local n, worst = 0, {}
    for _, L in ipairs(xrLines) do
      if t >= L.at then
        if n < #xDmg then
          n += 1
          xDmg[n].Text, xDmg[n].TextColor3, xDmg[n].Visible = L.text, L.col, true
        end
        if L.tag then worst[L.tag] = math.min(worst[L.tag] or 2, L.s or 1) end
      end
    end
    for i = n + 1, #xDmg do xDmg[i].Visible = false end
    for k, l in pairs(xTags) do
      local sv = worst[k]
      l.TextColor3 = (sv == 0) and DMG_RED or ((sv == 1) and DMG_YEL or TAG_IDLE)
      l.Parent.BackgroundTransparency = sv and 0.1 or 0.35
    end
  end
  local function crewLine(st, lay)   -- 「车组 2 / 4」：活着的（受伤也算）/ 总数，活着的数字黄（全灭红）
    local alive, total = 0, 0
    for _, it in ipairs(lay.list) do
      if it.kind == "crew" then
        total += 1
        if (st[it] or 2) > 0 then alive += 1 end
      end
    end
    if total == 0 then xCrew.Text = "" return end
    local c = (alive == 0) and DMG_RED or TITLE_Y
    xCrew.Text = T("wtt.crew", '<font color="' .. hex(c) .. '">' .. alive .. "</font>", total)
  end
  local function resultWord(m, anim)   -- 上面正中的结果字：命中 / 击穿黄，跳弹 / 未击穿灰，击毁红（慢放的击毁到炸的那一刻才换）
    if m.kill and not anim then return killWord(m), KILLC_T, 3 end
    if m.r == "pen" or m.kill then return T("wt.pen"), TITLE_Y, 2 end
    if m.r == "ric" then return T("wt.ric"), TITLE_GREY, 0 end
    if m.r == "np" then return T("wt.np"), TITLE_GREY, 0 end
    return T("wt.hit"), TITLE_Y, 1
  end
  -- 颜色（用户 11-28「跟战雷还是有区别」：照战雷的命中回放）：没事的部件和乘员都是浅灰蓝 / 灰白的素模（不再按类别上色）；
  --   受损橙、打坏近黑（外面一圈橙色的框）、乘员受伤橙黄、阵亡红；破片打中的地方一个个红点，破片本身灰白
  --   用户 11-28「给弹药 发动机都搞一下特殊颜色的标识吧」「这个颜色你可以做的和战雷有些区别」：没事的弹药洋红、发动机电光蓝
  --   （我们自己的标识色，不是战雷的橙 / 绿；按 X 的透视用同一套，XrayOwn.MARK）；受损黄
  local CLAY, CLAY_CREW = RGB(170, 182, 194), RGB(206, 212, 218)
  local MARK = (XO and XO.MARK) or { ammo = RGB(236, 62, 196), engine = RGB(46, 156, 255) }
  local DMGC, DEADM, CREW_KO, CREW_HURT = RGB(255, 214, 48), RGB(24, 24, 28), RGB(222, 40, 32), RGB(255, 214, 48)
  local EDGE, FRAG, SPALL = RGB(255, 132, 28), RGB(236, 36, 28), RGB(232, 234, 238)
  local BLACKC = Color3.new(0, 0, 0)
  local function xrCol(kind, cat, s, hit)   -- 一件的颜色：坏了按状态，没事的素模（弹药、发动机有标识色）
    if kind == "crew" then return (s == 0) and CREW_KO or ((s == 1) and CREW_HURT or CLAY_CREW) end
    if s == 0 then return DEADM elseif s == 1 then return DMGC end
    return MARK[cat] or CLAY
  end
  local function catOfK(k)   -- 拿不到透视形状时按模块名分类（弹药、发动机要标识色）
    k = tostring(k or "")
    if string.sub(k, 1, 4) == "ammo" then return "ammo" end
    if k == "engine" then return "engine" end
    return "other"
  end
  local function xrTr(kind, s, hit)   -- 乘员、打到的、坏了的实心；没打到的没事部件稍微透一点（后面打坏的透得出来）
    if kind == "crew" or s < 2 or hit then return 0 end
    return 0.12
  end
  local function xrSub(col, g, s, cat)   -- 一件里的子件：深色件（排气、缸盖、炮管的箍）、弹头、玻璃——素模里只是深一点
    if g == "dk" or g == "tip" then return col:Lerp(BLACKC, (s == 2) and 0.24 or 0.3) end
    if g == "gl" then return (s == 2) and RGB(150, 176, 190) or col end
    return col
  end
  -- 打坏的模块外面一圈橙色的框（战雷的描边；ViewportFrame 里画不了 Highlight，用十二根细边围一个跟着模块那个框架的盒子）
  local function edgePart(a, b, col, th)
    local dd = b - a
    local p = Instance.new("Part")
    p.Anchored, p.CanCollide, p.CanQuery, p.CanTouch, p.CastShadow = true, false, false, false, false
    p.Size = V3(th, th, math.max(dd.Magnitude, 0.05))
    p.CFrame = CFrame.lookAt((a + b) / 2, b)
    p.Color, p.Material = col, Enum.Material.Neon
    p.Parent = world
    return p
  end
  local function edgeBox(F, parts, hidden)
    local mn, mx = nil, nil
    for _, q in ipairs(parts) do
      local cf, sz = q.p.CFrame, q.size or q.p.Size
      for i = 0, 7 do
        local w = cf * V3(((i % 2 == 0) and -1 or 1) * sz.X / 2, ((math.floor(i / 2) % 2 == 0) and -1 or 1) * sz.Y / 2, ((i < 4) and -1 or 1) * sz.Z / 2)
        local l = F:PointToObjectSpace(w)
        mn = mn and V3(math.min(mn.X, l.X), math.min(mn.Y, l.Y), math.min(mn.Z, l.Z)) or l
        mx = mx and V3(math.max(mx.X, l.X), math.max(mx.Y, l.Y), math.max(mx.Z, l.Z)) or l
      end
    end
    if not mn then return {} end
    mn, mx = mn - V3(0.08, 0.08, 0.08), mx + V3(0.08, 0.08, 0.08)
    local cs = {}
    for i = 0, 7 do cs[i] = F * V3((i % 2 == 0) and mn.X or mx.X, (math.floor(i / 2) % 2 == 0) and mn.Y or mx.Y, (i < 4) and mn.Z or mx.Z) end
    local out = {}
    for _, e in ipairs({ { 0, 1 }, { 2, 3 }, { 4, 5 }, { 6, 7 }, { 0, 2 }, { 1, 3 }, { 4, 6 }, { 5, 7 }, { 0, 4 }, { 1, 5 }, { 2, 6 }, { 3, 7 } }) do
      local p = edgePart(cs[e[1]], cs[e[2]], EDGE, 0.07)
      p.Transparency = hidden and 1 or 0.05
      out[#out + 1] = p
    end
    return out
  end
  local TI, JD = 0.7, 0.95   -- 弹飞进来 0.7 秒；射流钻进去 0.95 秒（都是慢放的）
  -- 飞进来的那一发（12-03 用户「导弹炮弹打中的x光里 我也要该型号武器的建模打进去的动画」）：按型号拼的模型（XrRound）代替原来那根发光的棍，
  --   弹头沿来向走到命中点（tip：这一刻弹头在哪）；打上那一刻收起来（之后照旧：射流、弹芯红热往里钻、破片）
  local function roundAt(A, tip, dv, on)
    local r = A and A.rd
    if not r then return false end
    if on then
      local c = tip - dv * (r.L * 0.5)
      XR.place(r, CFrame.lookAt(c, c + dv))
    end
    XR.show(r, on)
    return true
  end
  local function roundOf(x)
    if not XR or x.sub == "ac" then return nil end   -- 机枪 / 机炮的小弹不画（连发往里叠）
    local ok, r = pcall(XR.build, world, x)
    return ok and r or nil
  end
  local xa = nil
  local xr0 = nil   -- 静止的回放里飞进来的那一发：{ rd, t0, p0, dv, rv 跳弹弹开的方向 }
  local function xr0Step(t)
    local A = xr0
    if not A then return end
    local q = (t - A.t0) / 0.55
    if q < 1 then
      local tip = A.p0 - A.dv * (12 * (1 - q))
      roundAt(A, tip, A.dv, true)
      if A.line then   -- 来的那一段跟在弹后面长（原来一开始就整根画好，弹顺着线穿过去）
        local a0, a1 = A.p0 - A.dv * 9, tip - A.dv * A.rd.L
        local L = (a1 - a0):Dot(A.dv)
        A.line.Transparency = (L > 0.05) and 0 or 1
        if L > 0.05 then A.line.Size, A.line.CFrame = V3(A.line.Size.X, A.line.Size.Y, L), CFrame.lookAt(a0 + A.dv * (L / 2), a0 + A.dv * L) end
      end
    elseif A.rv and q < 2.2 then   -- 跳弹：顺着弹开的方向飞走、慢下来
      local u = (q - 1) / 1.2
      roundAt(A, A.p0 + A.rv * (6 * (1 - (1 - u) ^ 2)), A.rv, true)
    else
      roundAt(A, A.p0, A.dv, false)
      xr0 = nil
    end
    if q >= 1 and A.line and not A.lineDone then   -- 打上了：来的那一段整根
      A.lineDone = true
      A.line.Size, A.line.CFrame, A.line.Transparency = V3(A.line.Size.X, A.line.Size.Y, 9), CFrame.lookAt(A.p0 - A.dv * 4.5, A.p0), 0
    end
  end
  local function ease(q) q = math.clamp(q, 0, 1) return 1 - (1 - q) ^ 2.4 end
  local function lerp(a, b, q) return a + (b - a) * q end
  local function rng(seed)   -- 确定的伪随机（同一发每次放出来一样）
    local s = math.floor(seed or 1) % 2147483647
    if s <= 0 then s = 1 end
    return function() s = (s * 16807) % 2147483647 return s / 2147483647 end
  end
  local function nb(size, cf, col, shape)   -- 一个发光件，先藏着
    local p = box(size, cf, col, 1, Enum.Material.Neon)
    if shape then p.Shape = shape end
    return p
  end
  local function seg(p, a, b, th)   -- 把一根件摆成 a → b
    local L = (b - a).Magnitude
    if L < 0.03 then p.Transparency = 1 return false end
    p.Size = V3(th, th, L)
    p.CFrame = CFrame.lookAt((a + b) / 2, b)
    return true
  end
  local function heat(q, c0, c1, c2, k)   -- 白热 → 橙 → 暗红（k 那一点到橙）
    if q < k then return c0:Lerp(c1, q / k) end
    return c1:Lerp(c2, math.clamp((q - k) / (1 - k), 0, 1))
  end
  local WHITE, ORANGE, EMBER = RGB(255, 246, 225), RGB(255, 150, 55), RGB(140, 32, 22)
  local KILLC = KILLC_T   -- 标题：已击毁（命中 / 击穿是黄）
  -- 战雷的回放：破片打中东西的地方一个红点（到的那一刻冒出来）；命中点一团红光（弹在那里撞开装甲、破片从那里喷）
  local function addDot(A, pos, t)
    A.dots = A.dots or {}
    table.insert(A.dots, { p = nb(V3(0.36, 0.36, 0.36), CF(pos), FRAG, Enum.PartType.Ball), t = t })
  end
  local function dotsStep(A, t)
    for _, D in ipairs(A.dots or {}) do
      local q = (t - D.t) / 0.25
      if q >= 0 then
        D.p.Transparency = 0
        D.p.Size = V3(1, 1, 1) * ((q < 1) and lerp(0.62, 0.36, q) or 0.36)
      end
    end
  end
  local function redGlow(A, pos, big)
    A.rg = nb(V3(1, 1, 1), CF(pos), RGB(255, 46, 36), Enum.PartType.Ball)
    A.rgR = big and 2.6 or 1.9
  end
  local function redGlowStep(A, ti)
    if not A.rg then return end
    ti -= A.rgT or 0
    if ti < 0 then A.rg.Transparency = 1 return end
    A.rg.Size = V3(1, 1, 1) * lerp(0.5, A.rgR, ease(ti / 0.25))
    A.rg.Transparency = (ti < 1.2) and 0.32 or lerp(0.32, 0.72, math.clamp((ti - 1.2) / 1.8, 0, 1))
  end

  -- 车里的物理（WtPhys.lua，用户 12-01「给炮弹 导弹 机炮引入物理引擎在打到坦克内部的时候」）：服务器在 xr.ph 里给了它算伤害时的输入，
  --   这里按同样的输入（命中点、来向原样不归一、种子）重算一遍——弹芯 / 射流 / 破片真走的折线（弹开、拐弯、穿出去、撞碎、炸开）、
  --   打到谁、什么时候到，和服务器算伤害用的是同一套（各平台三角 / 对数函数的末位偶尔差一点，极少数擦边的地方画法会不一样；
  --   伤了谁、伤成什么样以服务器发来的为准）。老的回放数据（没有 ph）照原来按锥形射线画
  local function physOf(x, d, yaw, sub)
    local ph = x and x.ph
    if not (PH and ph and ph.pen and x.p and x.d) then return nil end
    local ok, r = pcall(PH.run, { d = d, yaw = yaw, p = V3(x.p[1], x.p[2], x.p[3]), dir = V3(x.d[1], x.d[2], x.d[3]), sub = sub or x.sub,
      a = { n = x.n, spall = x.half, blast = x.bl, p0 = ph.p0, t = ph.t },
      fx = { n = ph.fn or 1, half = ph.fh or 1 }, pen = ph.pen, eff = ph.eff, v = ph.v, seed = x.seed })
    return ok and r or nil
  end
  -- 物理的时间（毫秒：车里真的只有几毫秒）放慢到回放的秒：每毫秒 0.12 秒，最多拉长到 1.6 秒
  local PHS = 0.12
  local function phT(base, ms) return base + math.min(math.max(ms, 0) * PHS, 1.6) end
  -- 物理路径拆成一段段直线：{ o 起点, rv 方向, len 长, t0 / t1 这一段开始 / 走完的物理时间（毫秒）, k 种类, m 质量, hot 烫的, last 最后一段, fin 怎么结束 }
  local function physSegs(r, want)
    local out = {}
    for pid, P in ipairs(r.paths) do
      if want[P.k] and pid ~= r.main then
        for i = 1, #P.pts - 1 do
          local a, b = P.pts[i], P.pts[i + 1]
          local L = (b - a).Magnitude
          if L > 0.05 then
            table.insert(out, { o = a, rv = (b - a) / L, len = L, t0 = P.ts[i], t1 = P.ts[i + 1], k = P.k, m = P.m, hot = P.hot,
              last = (i == #P.pts - 1), fin = P.fin, pid = pid })
          end
        end
      end
    end
    return out
  end
  -- 破片粗细按质量（克）：几克的细、上百克的碎甲片粗
  local function physTh(m) return math.clamp(0.035 + ((m or 0.02) * 1000) ^ (1 / 3) * 0.012, 0.04, 0.14) end

  -- 打中那块装甲板朝外的法线（底座系）：服务器给了（xr.nv，12-01 真外形 WtDamage.hitPlate 的那块板）就用它；老的回放没给，顺着来向在命中点前后找那块板
  --   （W.where：炮塔上的法线按炮塔系，换回底座系）
  local function xrNormal(x, d, p0, dv, yaw)
    if x and type(x.nv) == "table" and #x.nv == 3 then return V3(x.nv[1], x.nv[2], x.nv[3]) end
    local zone, _, _, n = W.where(d, p0, dv, yaw)
    if zone == "tur" and n then n = W.fromTur(d, n, yaw) - W.fromTur(d, V3(), yaw) end
    return n
  end

  local function xaBuild(m, x, d, yaw, p0, dv, hitP)
    local big = x.big == true
    local M = W.M
    local core = math.max((x.core or 0) * M, 1.2)
    local R = rng(x.seed)
    local A = { t0 = os.clock(), p0 = p0, dv = dv, core = core, big = big, hitP = hitP }
    A.shell = nb(V3(0.24, 0.24, 1.2), CF(p0 - dv * 12), RGB(255, 205, 130))
    A.trail = nb(V3(0.08, 0.08, 0.1), CF(p0 - dv * 12), RGB(255, 120, 40))
    A.rd = roundOf(x)
    -- 装甲面的法线（冲击波贴着它扩开）
    local n = xrNormal(x, d, p0, dv, yaw)
    if not n or n.Magnitude < 0.5 then n = -dv end
    n = n.Unit
    A.flash = nb(V3(1, 1, 1), CF(p0), RGB(255, 255, 255), Enum.PartType.Ball)
    A.ring = nb(V3(0.05, 1, 1), CFrame.lookAt(p0 + n * 0.06, p0 + n * 1.06) * CFrame.Angles(0, math.pi / 2, 0), RGB(200, 230, 255), Enum.PartType.Cylinder)
    A.crater = nb(V3(0.9, 0.9, 0.9), CF(p0), ORANGE, Enum.PartType.Ball)
    -- 射流：白热的芯、青白的光套、外面一层淡光，射流头一颗亮球，后面一截慢的杵体
    local w = big and 0.2 or 0.15
    A.w = w
    A.jet = nb(V3(w, w, 0.1), CF(p0), RGB(245, 252, 255))
    A.glow = nb(V3(w, w, 0.1), CF(p0), RGB(130, 205, 255))
    A.halo = nb(V3(w, w, 0.1), CF(p0), RGB(90, 160, 255))
    A.tip = nb(V3(1, 1, 1), CF(p0), RGB(255, 255, 255), Enum.PartType.Ball)
    A.slug = nb(V3(w * 2.4, w * 2.4, w * 5.5), CF(p0), RGB(255, 200, 120))
    -- 熔化的金属珠：射流头经过那一刻甩出来（射流头的位置 = core · ease(τ / JD)，反过来求经过的时刻）
    A.beads = {}
    local r1 = dv:Cross(math.abs(dv.Y) < 0.9 and V3(0, 1, 0) or V3(1, 0, 0)).Unit
    local r2 = dv:Cross(r1).Unit
    local NB = big and 26 or 16
    for i = 1, NB do
      local u = (i - 0.5) / NB * 0.94
      local a = R() * math.pi * 2
      local v = (r1 * math.cos(a) + r2 * math.sin(a)) * (0.5 + R() * 1.7) + dv * (R() * 0.9 - 0.25)
      table.insert(A.beads, { p = nb(V3(0.3, 0.3, 0.3), CF(p0), WHITE, Enum.PartType.Ball), u = u, v = v, s = 0.16 + R() * 0.24,
        t = TI + JD * (1 - (1 - u) ^ (1 / 2.4)) })
    end
    -- 打到的乘员 / 模块什么时候「到」：射流经过、破片打到，都没有就在射流快钻完时
    local function mark(it, tt)
      for _, H in ipairs(hitP) do if H.it == it and (not H.at or tt < H.at) then H.at = tt end end
    end
    local r = physOf(x, d, yaw, x.sub)
    A.spall = {}
    if r then
      -- 车里的物理（12-01）：射流沿路打到的（按射流头经过的时刻）、碎屑真走的折线（打到内壁弹开的拐个弯）、打到谁什么时候到
      local jT = function(dist) return TI + JD * (1 - (1 - math.clamp(dist / core, 0, 1)) ^ (1 / 2.4)) end
      for _, h in ipairs(r.hits) do
        if h.cls == "jet" and h.pid == r.main then
          local th = jT((h.p - p0).Magnitude)
          mark(h.it, th)
          addDot(A, h.p, th)
        elseif h.cls ~= "press" and h.cls ~= "blast" then
          local th = phT(TI + 0.14, h.t)
          mark(h.it, th)
          addDot(A, h.p, th)
        end
      end
      redGlow(A, p0 + dv * 0.35, big)
      for _, sg in ipairs(physSegs(r, { frag = true, plug = true, shard = true, bfrag = true, scab = true })) do
        local t1 = phT(TI + 0.14, sg.t0)
        table.insert(A.spall, { p = nb(V3(0.06, 0.06, 0.1), CF(sg.o), SPALL), tip = nb(V3(0.26, 0.26, 0.26), CF(sg.o), RGB(255, 255, 255), Enum.PartType.Ball),
          o = sg.o, rv = sg.rv, len = sg.len, t = t1, d = math.max(0.06, phT(TI + 0.14, sg.t1) - t1), th = physTh(sg.m), hot = sg.hot })
      end
    end
    if not r then
    for _, h in ipairs(W.trace(d, yaw, p0 + dv * 0.1, dv, core, true)) do
      local th = TI + JD * (1 - (1 - math.clamp(h.t / core, 0, 1)) ^ (1 / 2.4))
      mark(h.it, th)
      addDot(A, p0 + dv * (0.1 + h.t), th)
    end
    redGlow(A, p0 + dv * 0.35, big)
    local cone = W.cone(dv, x.half or 18, x.n or 0, x.seed)
    for i, rv in ipairs(cone) do
      local len = (1.4 + (i % 4) * 0.35) * M
      local hits = W.trace(d, yaw, p0 + dv * 0.1, rv, len, true)
      local l2 = hits[1] and math.max(0.3, hits[1].t + 0.4) or len
      local t1 = TI + 0.14 + (i - 1) * (0.55 / math.max(#cone, 1)) + R() * 0.05
      local dur = 0.26 + l2 / M * 0.07
      table.insert(A.spall, { p = nb(V3(0.06, 0.06, 0.1), CF(p0), SPALL), tip = nb(V3(0.26, 0.26, 0.26), CF(p0), RGB(255, 255, 255), Enum.PartType.Ball),
        rv = rv, len = l2, t = t1, d = dur })
      if hits[1] then
        mark(hits[1].it, t1 + dur * 0.45)
        addDot(A, p0 + dv * 0.1 + rv * hits[1].t, t1 + dur * 0.45)
      end
    end
    end   -- 没有物理数据的老回放
    for _, H in ipairs(hitP) do
      if not H.at then H.at = W.inside(d, yaw, p0, H.it, 0.6) and TI or (TI + JD * 0.8) end   -- 车外的零件（履带、炮管）：打上那一下
    end
    -- 击毁：弹药殉爆（打到的那个弹药架）、起火（打到的油箱 / 发动机）
    local lay = W.layout(d)
    local hk = {}
    for _, H in ipairs(hitP) do hk[H.it.k] = H.it end
    local function find(keys)
      for _, k in ipairs(keys) do if hk[k] then return hk[k] end end
      for _, k in ipairs(keys) do for _, it in ipairs(lay.list) do if it.k == k then return it end end end
      return nil
    end
    if m.kill and m.why == "ammo" then
      local it = find({ "ammo", "ammoH" })
      if it then
        A.boom = nb(V3(1, 1, 1), CF(W.center(d, yaw, it)), WHITE, Enum.PartType.Ball)
        A.boomR = math.max(d.W or 6, 6) * 1.1
        A.boomT = TI + JD + 0.3
      end
    end
    if m.fire or (m.kill and m.why == "fire") then
      local it = find({ "fuelL", "fuelR", "engine", "ammoH" })
      if it then
        local c = W.center(d, yaw, it)
        A.fire, A.fireT = {}, TI + JD + (A.boom and 0.9 or 0.35)
        for i = 1, 4 do
          table.insert(A.fire, { p = nb(V3(1, 1, 1), CF(c), (i % 2 == 0) and RGB(255, 190, 70) or RGB(255, 110, 40), Enum.PartType.Ball),
            c = c + V3((R() - 0.5) * 1.6, (i - 1) * 0.45, (R() - 0.5) * 1.6), s = 1.1 + R() * 0.8 })
        end
      end
    end
    if x.tan then   -- 串联破甲：主装药前面一小段，前级先炸一下（引爆爆反、开路）
      A.pre = nb(V3(1, 1, 1), CF(p0 - dv * 0.9), RGB(255, 236, 200), Enum.PartType.Ball)
      A.preR = nb(V3(0.05, 1, 1), CFrame.lookAt(p0 - dv * 0.9, p0 - dv * 1.9) * CFrame.Angles(0, math.pi / 2, 0), RGB(255, 210, 150), Enum.PartType.Cylinder)
    end
    A.info = T(big and "wt.xrJetB" or (x.tan and "wt.xr.tandem" or "wt.xrJet"), m.pen or "?", m.arm or "?")
    A.info2 = m.kill and killWord(m) or nil
    return A
  end

  local function xaStep(t, dt)
    local A = xa
    local p0, dv, core, w = A.p0, A.dv, A.core, A.w
    local ti = t - TI
    -- 串联：前级在主装药打上前 0.14 秒先炸一小团
    if A.pre then
      local pq = (t - (TI - 0.14)) / 0.32
      if pq >= 0 and pq < 1 then
        A.pre.Size, A.pre.Transparency = V3(1, 1, 1) * lerp(0.4, 2.6, ease(pq)), pq
        A.preR.Size, A.preR.Transparency = V3(0.05, lerp(0.4, 3.4, ease(pq)), lerp(0.4, 3.4, ease(pq))), lerp(0.25, 1, pq)
      else A.pre.Transparency, A.preR.Transparency = 1, 1 end
    end
    -- ① 弹飞进来，尾巴拖一道曳光
    if ti < 0 then
      local sp = p0 - dv * (12 * (1 - t / TI))
      A.shell.CFrame = CFrame.lookAt(sp, sp + dv)
      A.shell.Transparency = roundAt(A, sp + dv * 0.6, dv, true) and 1 or 0
      if seg(A.trail, p0 - dv * 12, sp - dv * ((A.rd and A.rd.L or 0) + 0.6), 0.08) then A.trail.Transparency = 0.2 end
    else
      A.shell.Transparency = 1
      roundAt(A, p0, dv, false)
      if seg(A.trail, p0 - dv * 12, p0, 0.08) then A.trail.Transparency = math.clamp(0.2 + ti * 0.4, 0.2, 0.7) end
    end
    if ti >= 0 then
      -- ② 命中：白闪、冲击波、弹坑；窗口底色轻轻亮一下
      local fq = ti / 0.35
      A.flash.Transparency = (fq < 1) and fq or 1
      A.flash.Size = V3(1, 1, 1) * lerp(0.6, A.big and 4.4 or 3.4, ease(fq))
      local rq = ti / 0.6
      local r = lerp(0.4, A.big and 7.5 or 5.5, ease(rq))
      A.ring.Size = V3(0.05, r, r)
      A.ring.Transparency = (rq < 1) and lerp(0.15, 1, rq) or 1
      local cq = math.clamp(ti / 2.4, 0, 1)
      A.crater.Color = heat(cq, WHITE, ORANGE, EMBER, 0.2)
      A.crater.Transparency = lerp(0, 0.3, cq)
      vp.BackgroundColor3 = RGB(58, 64, 72):Lerp(VP_BG, math.clamp(ti / 0.3, 0, 1))
      -- ③ 射流
      local jq = ti / JD
      local a = p0 + dv * 0.05
      local pulse = 1 + 0.22 * math.sin(t * 47) + 0.12 * math.sin(t * 83)
      if jq < 1 then
        local b = p0 + dv * math.max(core * ease(jq), 0.08)
        if seg(A.jet, a, b, w) then A.jet.Transparency = 0 end
        if seg(A.glow, a, b, w * 3.2 * pulse) then A.glow.Transparency = 0.45 end
        if seg(A.halo, a, b, w * 7 * pulse) then A.halo.Transparency = 0.82 end
        A.tip.CFrame, A.tip.Size, A.tip.Transparency = CF(b), V3(1, 1, 1) * w * 4.6 * pulse, 0
      else   -- 射流用完了：芯子冷成一道烧红的孔道，光套、射流头淡掉
        local b = p0 + dv * core
        local cq2 = math.clamp((ti - JD) / 1.6, 0, 1)
        if seg(A.jet, a, b, w * lerp(1, 0.7, cq2)) then
          A.jet.Color = RGB(245, 252, 255):Lerp(RGB(255, 110, 50), cq2)
          A.jet.Transparency = lerp(0, 0.25, cq2)
        end
        if seg(A.glow, a, b, w * 3.2) then A.glow.Transparency = lerp(0.45, 1, cq2) end
        A.halo.Transparency = 1
        A.tip.Transparency = math.clamp((ti - JD) / 0.25, 0, 1)
      end
      -- 杵体：跟在后面慢慢走，只走到射流长度的三成多
      if ti > 0.1 then
        local sq = math.clamp((ti - 0.1) / (JD * 1.7), 0, 1)
        local sp = p0 + dv * (core * 0.36 * ease(sq))
        A.slug.CFrame = CFrame.lookAt(sp, sp + dv)
        A.slug.Color = heat(sq, RGB(255, 215, 140), ORANGE, EMBER, 0.35)
        A.slug.Transparency = lerp(0.05, 0.35, sq)
      end
      -- 熔化的金属珠：往外甩、慢慢往下掉、冷下去
      for _, B in ipairs(A.beads) do
        local bt = t - B.t
        if bt >= 0 then
          local q = bt / 1.5
          if q < 1 then
            B.p.CFrame = CF(p0 + dv * (core * B.u) + B.v * ease(q) + V3(0, -0.7 * q * q, 0))
            B.p.Size = V3(1, 1, 1) * lerp(B.s, B.s * 0.45, q)
            B.p.Color = heat(q, WHITE, ORANGE, EMBER, 0.3)
            B.p.Transparency = lerp(0, 0.65, q)
          else B.p.Transparency = 1 end
        end
      end
    end
    -- ④ 破片一根根往外长（头上一颗亮点），长完从黄冷成橙
    for _, Sx in ipairs(A.spall) do
      local st = t - Sx.t
      if st >= 0 then
        local q = st / Sx.d
        local cur = Sx.len * ease(q)
        local o = Sx.o or p0   -- 物理的折线：每一段从它自己的起点（拐弯的地方）长出去
        if seg(Sx.p, o, o + Sx.rv * math.max(cur, 0.06), Sx.th or 0.06) then
          if q < 1 then
            Sx.p.Color, Sx.p.Transparency = Sx.hot and RGB(255, 196, 120) or SPALL, 0
            Sx.tip.CFrame, Sx.tip.Transparency = CF(o + Sx.rv * cur), 0
          else
            local fq = math.clamp((st - Sx.d) / 1.2, 0, 1)
            Sx.p.Color, Sx.p.Transparency = SPALL:Lerp(RGB(150, 156, 164), fq), lerp(0, 0.4, fq)
            Sx.tip.Transparency = 1
          end
        end
      end
    end
    -- ⑤ 打到的乘员 / 模块：到的那一刻红白闪、胀一下，再定成最后的颜色（乘员是零件拼的人：H.ps 每个零件一起闪）
    for _, H in ipairs(A.hitP) do
      local ht = t - H.at
      if ht >= 0 then
        if ht < 0.7 then
          local fc = (math.floor(ht * 14) % 2 == 0) and RGB(255, 255, 255) or RGB(255, 40, 30)
          local gk = 1 + 0.3 * (1 - ht / 0.7)
          for _, q in ipairs(H.ps or { H }) do
            q.p.Color, q.p.Transparency, q.p.Size = fc, 0, q.size * gk
          end
        elseif not H.done then
          H.done = true
          for _, q in ipairs(H.ps or { H }) do q.p.Color, q.p.Transparency, q.p.Size = xrSub(H.col, q.g, H.s or 2, H.cat), H.tr, q.size end
          for _, e in ipairs(H.edges or {}) do e.Transparency = 0.05 end   -- 打坏 / 受损的：外面一圈橙框
        end
      end
    end
    -- ⑥ 弹药殉爆、起火
    if A.boom and t >= A.boomT then
      local q = (t - A.boomT) / 1.2
      if q < 1 then
        A.boom.Size = V3(1, 1, 1) * lerp(1, A.boomR, ease(q))
        A.boom.Color = heat(q, WHITE, ORANGE, EMBER, 0.3)
        A.boom.Transparency = lerp(0.05, 1, q ^ 1.5)
        vp.BackgroundColor3 = RGB(110, 66, 40):Lerp(VP_BG, math.clamp(q * 3, 0, 1))
      else A.boom.Transparency = 1 end
    end
    if A.fire and t >= A.fireT then
      for i, F in ipairs(A.fire) do
        local fl = 0.75 + 0.22 * math.sin(t * (9 + i * 3.7) + i) + 0.14 * math.sin(t * 23 + i * 2)
        F.p.Size = V3(1, 1, 1) * F.s * fl
        F.p.CFrame = CF(F.c + V3(0, (fl - 0.6) * 0.9, 0))
        F.p.Transparency = 0.25
      end
    end
    dotsStep(A, t)
    redGlowStep(A, ti)
    dmgStep(t)
    -- 字幕（左下小字：车名 · 距离、弹种和穿深）；击毁的原因换到上面正中的标题
    if ti >= 0 and not A.said then A.said = true setInfo(A.info) xInfo.TextColor3, xInfo.Visible = INFO, true end
    if A.info2 and not A.said2 and t >= (A.boomT or (TI + JD)) + 0.15 then A.said2 = true xTitle.Text, xTitle.TextColor3 = A.info2, KILLC end
    -- 镜头（战雷的回放：一直贴着命中的那一块看，不拉回去看整辆车）：从来弹方向斜后上方推近，跟一点射流，慢慢挪一点；打完稍微退一点看清打坏了什么
    xrSpin += dt * math.rad(5)
    local back = ease((t - (TI + JD + 0.6)) / 2.2)
    local tgt = p0 + dv * math.min(core * 0.35 * ease(ti / JD), 3)
    local dist = lerp(lerp(xrDist * 1.3, xrDist, ease(t / TI)), xrDist * 1.32, back)
    local eye = tgt + CFrame.Angles(0, xrSpin, 0) * xrDir * dist + V3(0, dist * 0.42, 0)
    if ti >= 0 and ti < 0.5 then
      local k = (1 - ti / 0.5) ^ 2 * (A.big and 0.45 or 0.32)
      eye += V3(math.sin(t * 91) * k, math.sin(t * 73 + 1) * k, math.sin(t * 57 + 2) * k)
    end
    vcam.CFrame = CFrame.lookAt(eye, tgt)
  end

  ---------------------------------------------------------------- X 光：动能弹、穿甲爆破、杀爆、碎甲的慢放（用户待办「不同弹种击中的 X 光效果不一样」）
  --   服务器给 x.sub（Wt.lua xrSub），这里一种一个样子（伤害上的区别在 Wt.lua SUBFX）：
  --   fs 长杆尾翼稳定脱壳穿甲弹：细长的杆扎进去，杆头被装甲啃短（入口往回溅一圈火花），里面一道窄而密的破片锥，剩下的杆接着往里钻
  --   ds 脱壳穿甲弹：粗短的钨芯，钻得浅一点、破片锥宽一点
  --   ap 全口径穿甲弹：胖弹头把一块烧红的装甲塞子顶进车里，破片锥最宽、块头最大
  --   aphe 穿甲爆破弹：先像 ap 一样钻进去，走一米多（引信延时）在车里炸开——一团火、破片四面八方、窗口一片橙
  --   ac 机炮 / 机枪的小弹：小闪、细孔、几片
  --   he 杀爆弹：在车外炸开——半个火球、贴着装甲的大冲击波、破片往外飞，烟往上冒；薄皮车才有几片钻进来
  --   hesh 碎甲弹：弹头拍扁成一张饼贴在装甲上、起爆，冲击波一圈圈穿过装甲，内壁烧红、崩成一大锥碎片往里飞（装甲没有洞）
  local KS = {
    fs = { len = 2.6, w = 0.09, col = RGB(255, 238, 180), TI = 0.5, P = 0.42, back = 10, deep = 1, erode = 0.6 },
    ds = { len = 1.5, w = 0.17, col = RGB(235, 235, 245), TI = 0.55, P = 0.48, back = 7, deep = 0.9, erode = 0.35 },
    ap = { len = 1.15, w = 0.38, col = RGB(205, 175, 120), TI = 0.62, P = 0.6, back = 4, deep = 1, plug = true, wide = true },
    aphe = { len = 1.15, w = 0.38, col = RGB(205, 175, 120), TI = 0.62, P = 0.6, back = 4, deep = 1, plug = true, wide = true, burst = 1.2 },
    ac = { len = 0.6, w = 0.07, col = RGB(255, 220, 150), TI = 0.4, P = 0.3, back = 4, deep = 1, small = true },
    he = { len = 1.0, w = 0.42, col = RGB(126, 132, 100), TI = 0.62, P = 0.5, blast = true },
    hesh = { len = 1.0, w = 0.44, col = RGB(160, 158, 118), TI = 0.62, P = 0.6, scab = true },
  }
  -- 方向随机散在一个锥里（半角 deg）
  local function coneDir(R, axis, deg)
    local a = R() * math.pi * 2
    local th = math.rad(deg) * math.sqrt(R())
    local u1 = axis:Cross(math.abs(axis.Y) < 0.9 and V3(0, 1, 0) or V3(1, 0, 0)).Unit
    local u2 = axis:Cross(u1).Unit
    return (axis * math.cos(th) + (u1 * math.cos(a) + u2 * math.sin(a)) * math.sin(th)).Unit
  end
  -- 击毁：弹药殉爆（打到的那个弹药架）、起火（打到的油箱 / 发动机），tB 殉爆的时刻
  local function killFx(A, m, d, yaw, hitP, R, tB)
    local lay = W.layout(d)
    local hk = {}
    for _, H in ipairs(hitP) do hk[H.it.k] = H.it end
    local function find(keys)
      for _, k in ipairs(keys) do if hk[k] then return hk[k] end end
      for _, k in ipairs(keys) do for _, it in ipairs(lay.list) do if it.k == k then return it end end end
      return nil
    end
    if m.kill and m.why == "ammo" then
      local it = find({ "ammo", "ammoH" })
      if it then
        A.boom = nb(V3(1, 1, 1), CF(W.center(d, yaw, it)), WHITE, Enum.PartType.Ball)
        A.boomR = math.max(d.W or 6, 6) * 1.1
        A.boomT = tB
      end
    end
    if m.fire or (m.kill and m.why == "fire") then
      local it = find({ "fuelL", "fuelR", "engine", "ammoH" })
      if it then
        local c = W.center(d, yaw, it)
        A.fire, A.fireT = {}, tB + (A.boom and 0.6 or 0.05)
        for i = 1, 4 do
          table.insert(A.fire, { p = nb(V3(1, 1, 1), CF(c), (i % 2 == 0) and RGB(255, 190, 70) or RGB(255, 110, 40), Enum.PartType.Ball),
            c = c + V3((R() - 0.5) * 1.6, (i - 1) * 0.45, (R() - 0.5) * 1.6), s = 1.1 + R() * 0.8 })
        end
      end
    end
  end
  -- 一根往外长的破片（头上一颗亮点）：o 起点、rv 方向、len 长、t 开始、d 长出来用的时间
  local function frag(list, o, rv, len, t, dur, th, col)
    table.insert(list, { p = nb(V3(th, th, 0.1), CF(o), col or SPALL), tip = nb(V3(th * 3.4, th * 3.4, th * 3.4), CF(o), RGB(255, 255, 255), Enum.PartType.Ball),
      o = o, rv = rv, len = len, t = t, d = dur, th = th, col = col or SPALL })
  end
  local function fragStep(list, t)
    for _, F in ipairs(list) do
      local ft = t - F.t
      if ft >= 0 then
        local q = ft / F.d
        local cur = F.len * ease(q)
        if seg(F.p, F.o, F.o + F.rv * math.max(cur, 0.06), F.th) then
          if q < 1 then
            F.p.Color, F.p.Transparency = F.col, 0
            F.tip.CFrame, F.tip.Transparency = CF(F.o + F.rv * cur), 0
          else   -- 长完：灰白冷成灰、淡一点（战雷的破片线）
            local fq = math.clamp((ft - F.d) / 1.2, 0, 1)
            F.p.Color, F.p.Transparency = F.col:Lerp(RGB(150, 156, 164), fq), lerp(0, 0.4, fq)
            F.tip.Transparency = 1
          end
        end
      end
    end
  end

  local function xkBuild(m, x, d, yaw, p0, dv, hitP, sub)
    local K = KS[sub]
    local M = W.M
    local R = rng(x.seed)
    local A = { t0 = os.clock(), p0 = p0, dv = dv, K = K, sub = sub, hitP = hitP, TI = K.TI, P = K.P, frags = {}, back = {} }
    A.step = nil   -- 下面赋值（xkStep 在后面定义）
    A.core = math.max((x.core or 0) * M, K.small and 0.6 or 1.0)
    local n = xrNormal(x, d, p0, dv, yaw)
    if not n or n.Magnitude < 0.5 then n = -dv end
    n = n.Unit
    A.n = n
    A.shell = nb(V3(K.w, K.w, K.len), CF(p0 - dv * 12), K.col)
    A.rd = roundOf(x)
    A.trail = nb(V3(0.06, 0.06, 0.1), CF(p0 - dv * 12), RGB(255, 140, 50))
    A.flash = nb(V3(1, 1, 1), CF(p0), RGB(255, 255, 255), Enum.PartType.Ball)
    A.ring = nb(V3(0.05, 1, 1), CFrame.lookAt(p0 + n * 0.06, p0 + n * 1.06) * CFrame.Angles(0, math.pi / 2, 0), RGB(220, 235, 255), Enum.PartType.Cylinder)
    A.crater = nb(V3(0.7, 0.7, 0.7), CF(p0), ORANGE, Enum.PartType.Ball)
    local function mark(it, tt)
      for _, H in ipairs(hitP) do if H.it == it and (not H.at or tt < H.at) then H.at = tt end end
    end
    -- 往回溅的火花（杆头被装甲啃下来的碎渣）
    for _ = 1, (K.back or 0) do
      table.insert(A.back, { p = nb(V3(0.16, 0.16, 0.16), CF(p0), WHITE, Enum.PartType.Ball), v = coneDir(R, n, 55) * (1.2 + R() * 2.2), t = K.TI + R() * 0.12, s = 0.1 + R() * 0.14 })
    end
    local half = x.half or 18
    local nF = math.max(4, x.n or 10)
    -- 车里的物理（12-01）：有 ph 就照它画——破片、装甲塞子、撞碎的弹芯块、弹体碎片、碎甲片真走的折线（内壁上弹开的拐弯），
    --   打到谁按它真到的那一刻（物理的毫秒放慢成回放的秒）；没有 ph（老回放）照原来的锥形射线
    local r = physOf(x, d, yaw, sub)
    local function physFrags(base, want, col)
      for _, sg in ipairs(physSegs(r, want)) do
        local t1 = phT(base, sg.t0)
        frag(A.frags, sg.o, sg.rv, sg.len, t1, math.max(0.06, phT(base, sg.t1) - t1), physTh(sg.m), col)
      end
    end
    local function physMarks(base, tMain)
      for _, h in ipairs(r.hits) do
        if h.cls ~= "press" then
          local th = (tMain and h.pid == r.main) and tMain(h) or phT(base, h.t)
          mark(h.it, th)
          if h.cls ~= "blast" then addDot(A, h.p, th) end   -- 超压是一团，不点红点
        end
      end
    end
    if K.blast then
      -- 杀爆：车外炸开（火球半个露在外面）、烟往上冒，破片往外飞；打穿了（薄皮车）几片钻进来
      A.fbR = math.max((x.bl or 2.2) * M * 0.45, 2.4)
      A.fb = nb(V3(1, 1, 1), CF(p0 + n * 0.4), WHITE, Enum.PartType.Ball)
      A.smoke = nb(V3(1, 1, 1), CF(p0 + n * 1.2), RGB(92, 90, 86), Enum.PartType.Ball)
      for _ = 1, 16 do frag(A.frags, p0 + n * 0.2, coneDir(R, n, 78), (1.6 + R() * 1.8) * M, K.TI + R() * 0.06, 0.32 + R() * 0.2, 0.07, RGB(255, 220, 130)) end
      if r then   -- 打穿了在里面炸：弹体碎片从炸点四散（物理）
        physMarks(K.TI + 0.06)
        physFrags(K.TI + 0.06, { bfrag = true, frag = true }, RGB(255, 220, 130))
      elseif m.r == "pen" or m.kill then
        for _ = 1, 6 do
          local rv = coneDir(R, dv, 35)
          local len = (0.8 + R() * 0.8) * M
          local hits = W.trace(d, yaw, p0 + dv * 0.2, rv, len, true)
          local l2 = hits[1] and math.max(0.3, hits[1].t + 0.3) or len
          local t1 = K.TI + 0.06 + R() * 0.08
          frag(A.frags, p0 + dv * 0.2, rv, l2, t1, 0.26, 0.06)
          if hits[1] then
            mark(hits[1].it, t1 + 0.15)
            addDot(A, p0 + dv * 0.2 + rv * hits[1].t, t1 + 0.15)
          end
        end
      end
    elseif K.scab then
      -- 碎甲：拍扁的炸药饼、穿过装甲的冲击波、内壁烧红崩落成一大锥
      A.pan = nb(V3(0.4, 0.4, 0.4), CFrame.lookAt(p0 + n * 0.08, p0 + n * 1.08) * CFrame.Angles(0, math.pi / 2, 0), RGB(232, 214, 150), Enum.PartType.Cylinder)
      A.wave = nb(V3(0.05, 1, 1), CF(p0), RGB(200, 230, 255), Enum.PartType.Cylinder)
      local inner = p0 + dv * 0.3 * M
      A.inner = inner
      A.scab = nb(V3(0.16, 1.3, 1.3), CFrame.lookAt(inner, inner + dv) * CFrame.Angles(0, math.pi / 2, 0), ORANGE, Enum.PartType.Cylinder)
      if r then   -- 碎甲片（物理）：慢而重，拍上去 0.4 秒以后从内壁崩出来
        physMarks(K.TI + 0.42)
        physFrags(K.TI + 0.42, { scab = true }, nil)
      end
      for _ = 1, (r and 0 or math.floor(nF * 1.6 + 0.5)) do
        local rv = coneDir(R, dv, half * 2.4)
        local len = (1.0 + R() * 1.3) * M
        local hits = W.trace(d, yaw, inner, rv, len, true)
        local l2 = hits[1] and math.max(0.3, hits[1].t + 0.3) or len
        local t1 = K.TI + 0.42 + R() * 0.1
        local dur = 0.24 + l2 / M * 0.06
        frag(A.frags, inner, rv, l2, t1, dur, 0.09)
        if hits[1] then
          mark(hits[1].it, t1 + dur * 0.5)
          addDot(A, inner + rv * hits[1].t, t1 + dur * 0.5)
        end
      end
    else
      -- 动能弹：孔道、杆头、（全口径）装甲塞子；破片从穿出来的地方喷；穿甲爆破弹走一米多炸开
      A.chan = nb(V3(K.w, K.w, 0.1), CF(p0), RGB(255, 200, 120))
      A.chanGlow = nb(V3(K.w, K.w, 0.1), CF(p0), RGB(255, 140, 60))
      if K.plug then A.plug = nb(V3(0.14, 1.0, 1.0), CF(p0), RGB(255, 160, 80), Enum.PartType.Cylinder) end
      -- 有物理：孔道就画到弹芯真走的第一段的尽头（服务器算的 x.core），不再按弹种乘个系数
      local deep = r and A.core or A.core * (K.deep or 1)
      A.deep = deep
      local function tOf(dist) return K.TI + K.P * (1 - (1 - math.clamp(dist / deep, 0, 1)) ^ (1 / 2.4)) end
      if r then
        local mp = r.main and r.paths[r.main]
        local tEnd1 = (mp and mp.ts[2]) or 0   -- 弹芯第一段走完的物理时间（毫秒）
        local function tAfter(ms) return tOf(deep) + math.min(math.max(ms - tEnd1, 0) * PHS, 1.2) end
        physMarks(K.TI + 0.06, function(h)
          if h.t <= tEnd1 + 1e-6 then return tOf((h.p - p0).Magnitude) end
          return tAfter(h.t)
        end)
        -- 弹芯拐弯以后：在内壁上弹开的那一截、撞碎前、从对面穿出去的那截，接着孔道画
        if mp then
          for i = 2, #mp.pts - 1 do
            local a, b = mp.pts[i], mp.pts[i + 1]
            local L = (b - a).Magnitude
            if L > 0.05 then
              local t1, t2 = tAfter(mp.ts[i]), tAfter(mp.ts[i + 1])
              frag(A.frags, a, (b - a) / L, L, t1, math.max(0.08, t2 - t1), K.w * 0.7, K.col)
            end
          end
        end
        physFrags(K.TI + 0.06, { frag = true, plug = true }, nil)
        physFrags(K.TI + 0.06, { shard = true }, K.col)   -- 撞碎的弹芯块：弹芯的颜色
        if r.burst then   -- 穿甲爆破弹：在物理算的那一点、那一刻炸开，弹体碎片四散
          A.bp = r.burst.p
          A.tb = (r.burst.t <= tEnd1 + 1e-6) and tOf((A.bp - p0).Magnitude) or tAfter(r.burst.t)
          A.fb = nb(V3(1, 1, 1), CF(A.bp), WHITE, Enum.PartType.Ball)
          for _, sg in ipairs(physSegs(r, { bfrag = true })) do
            local t1 = A.tb + math.max(sg.t0 - r.burst.t, 0) * PHS
            frag(A.frags, sg.o, sg.rv, sg.len, t1, math.max(0.06, (sg.t1 - sg.t0) * PHS), physTh(sg.m), RGB(255, 220, 130))
          end
        end
      end
      for _, h in ipairs(r and {} or W.trace(d, yaw, p0 + dv * 0.1, dv, deep, true)) do
        mark(h.it, tOf(h.t))
        addDot(A, p0 + dv * (0.1 + h.t), tOf(h.t))
      end
      local ex = p0 + dv * (K.small and 0.15 or 0.35)
      local nS = K.wide and math.floor(nF * 1.25 + 0.5) or nF
      if sub == "aphe" then nS = math.floor(nF * 0.6 + 0.5) end
      if r then nS = 0 end   -- 有物理：上面已经按真路径画了
      for i = 1, nS do
        local rv = coneDir(R, dv, half * (K.wide and 1.6 or (sub == "fs" and 0.8 or 1.1)))
        local len = (1.2 + R() * 1.3) * M * (K.small and 0.5 or 1)
        local hits = W.trace(d, yaw, ex, rv, len, true)
        local l2 = hits[1] and math.max(0.3, hits[1].t + 0.4) or len
        local t1 = K.TI + 0.06 + (i - 1) * (0.35 / nS) + R() * 0.04
        local dur = 0.22 + l2 / M * 0.06
        frag(A.frags, ex, rv, l2, t1, dur, (K.wide and 0.1 or 0.06) * (0.8 + R() * 0.6))
        if hits[1] then
          mark(hits[1].it, t1 + dur * 0.45)
          addDot(A, ex + rv * hits[1].t, t1 + dur * 0.45)
        end
      end
      if K.burst and not r then
        local bd = math.min(deep, K.burst * M)
        A.bp, A.tb = p0 + dv * bd, tOf(bd)
        A.fb = nb(V3(1, 1, 1), CF(A.bp), WHITE, Enum.PartType.Ball)
        for _ = 1, 18 do
          local rv = coneDir(R, dv, 175)
          local len = (1.0 + R() * 1.0) * M
          local hits = W.trace(d, yaw, A.bp, rv, len, true)
          local l2 = hits[1] and math.max(0.3, hits[1].t + 0.3) or len
          local dur = 0.18 + l2 / M * 0.05
          local t1 = A.tb + R() * 0.05
          frag(A.frags, A.bp, rv, l2, t1, dur, 0.07)
          if hits[1] then
            mark(hits[1].it, t1 + dur * 0.5)
            addDot(A, A.bp + rv * hits[1].t, t1 + dur * 0.5)
          end
        end
      end
    end
    for _, H in ipairs(hitP) do
      if not H.at then H.at = W.inside(d, yaw, p0, H.it, 0.6) and K.TI or (K.TI + K.P * 0.8) end
    end
    -- 命中点一团红光：碎甲在内壁崩落的地方（拍上去 0.4 秒以后）；杀爆没打穿的不画
    if K.scab then redGlow(A, A.inner, true) A.rgT = 0.4
    elseif not K.blast or m.r == "pen" or m.kill then redGlow(A, p0 + dv * 0.3, K.wide or K.blast) end
    killFx(A, m, d, yaw, hitP, R, (A.tb or (K.TI + K.P)) + 0.35)
    A.info = T("wt.xr." .. sub, m.pen or "?", m.arm or "?")
    A.info2 = m.kill and killWord(m) or nil
    return A
  end

  local function xkStep(t, dt)
    local A = xa
    local K, p0, dv, n = A.K, A.p0, A.dv, A.n
    local TIk, Pk = A.TI, A.P
    local ti = t - TIk
    -- ① 飞进来，尾巴拖一道曳光
    if ti < 0 then
      local sp = p0 - dv * (12 * (1 - t / TIk) + K.len * 0.5)
      A.shell.CFrame = CFrame.lookAt(sp, sp + dv)
      A.shell.Transparency = roundAt(A, sp + dv * K.len * 0.5, dv, true) and 1 or 0
      if seg(A.trail, p0 - dv * 12, sp + dv * K.len * 0.5 - dv * (A.rd and A.rd.L or K.len), 0.06) then A.trail.Transparency = 0.25 end
    else
      roundAt(A, p0, dv, false)
      if seg(A.trail, p0 - dv * 12, p0, 0.06) then A.trail.Transparency = math.clamp(0.25 + ti * 0.5, 0.25, 1) end
    end
    if ti >= 0 then
      -- ② 打上：白闪、贴着装甲的一圈、弹坑烧红；窗口底色轻轻亮一下
      local fq = ti / 0.3
      A.flash.Transparency = (fq < 1) and fq or 1
      A.flash.Size = V3(1, 1, 1) * lerp(0.4, (K.small and 1.4) or (K.blast and 5) or 2.8, ease(fq))
      local rq = ti / 0.55
      local r = lerp(0.3, (K.blast and 9) or (K.scab and 6) or (K.small and 2) or 4.5, ease(rq))
      A.ring.Size = V3(0.05, r, r)
      A.ring.Transparency = (rq < 1) and lerp(0.2, 1, rq) or 1
      local cq = math.clamp(ti / 2.2, 0, 1)
      A.crater.Color = heat(cq, WHITE, ORANGE, EMBER, 0.2)
      A.crater.Transparency = lerp(0, 0.35, cq)
      vp.BackgroundColor3 = RGB(58, 64, 72):Lerp(VP_BG, math.clamp(ti / 0.25, 0, 1))
      if K.blast or K.scab then A.shell.Transparency = 1 end
    end
    -- 往回溅的火花
    for _, B in ipairs(A.back) do
      local bt = t - B.t
      if bt >= 0 then
        local q = bt / 0.6
        if q < 1 then
          B.p.CFrame = CF(p0 + B.v * ease(q) + V3(0, -0.4 * q * q, 0))
          B.p.Size = V3(1, 1, 1) * lerp(B.s, B.s * 0.4, q)
          B.p.Color = heat(q, WHITE, ORANGE, EMBER, 0.35)
          B.p.Transparency = lerp(0, 0.7, q)
        else B.p.Transparency = 1 end
      end
    end
    -- ③ 钻进去：杆头往里走（越往里越慢），长杆被啃短；孔道一路烧红再冷下去；全口径弹顶着一块装甲塞子
    if A.chan and ti >= 0 then
      local q = math.clamp(ti / Pk, 0, 1)
      local tipD = A.deep * ease(q)
      local tip = p0 + dv * math.max(tipD, 0.05)
      local L = K.len * (1 - (K.erode or 0) * q)
      A.shell.CFrame = CFrame.lookAt(tip - dv * L * 0.5, tip)
      A.shell.Size = V3(K.w, K.w, math.max(L, 0.1))
      if q < 1 then
        A.shell.Color, A.shell.Transparency = K.col:Lerp(WHITE, 0.5), 0
      else
        local cq = math.clamp((ti - Pk) / 1.4, 0, 1)
        A.shell.Color, A.shell.Transparency = heat(cq, WHITE, ORANGE, EMBER, 0.25), lerp(0, 0.2, cq)
      end
      if A.tb and t >= A.tb then A.shell.Transparency = 1 end   -- 穿甲爆破弹：炸了就没了
      local hq = math.clamp(ti / 2, 0, 1)
      if seg(A.chan, p0, tip, K.w * 0.8) then A.chan.Transparency, A.chan.Color = 0.1, heat(hq, RGB(255, 230, 170), ORANGE, EMBER, 0.3) end
      if seg(A.chanGlow, p0, tip, K.w * 2.6) then A.chanGlow.Transparency = lerp(0.55, 1, math.clamp(ti / 1.6, 0, 1)) end
      if A.plug then
        local pq = math.clamp(ti / (Pk * 0.6), 0, 1)
        local pp = p0 + dv * (math.min(tipD, A.deep * 0.45) + 0.12)
        A.plug.CFrame = CFrame.lookAt(pp, pp + dv) * CFrame.Angles(0, math.pi / 2, 0) * CFrame.Angles(pq * 1.4, 0, 0)
        A.plug.Color, A.plug.Transparency = heat(math.clamp(ti / 1.8, 0, 1), RGB(255, 220, 160), ORANGE, EMBER, 0.3), 0
      end
    end
    -- ④ 破片
    fragStep(A.frags, t)
    -- ⑤ 穿甲爆破弹在车里炸开 / 杀爆在车外炸开 / 碎甲拍饼、冲击波、内壁崩落
    if A.tb and A.fb then
      local bt = t - A.tb
      if bt >= 0 then
        local q = bt / 0.8
        if q < 1 then
          A.fb.Size = V3(1, 1, 1) * lerp(0.5, 2.6 * W.M, ease(q))
          A.fb.Color = heat(q, WHITE, ORANGE, EMBER, 0.25)
          A.fb.Transparency = lerp(0, 0.9, q ^ 1.4)
          vp.BackgroundColor3 = RGB(110, 66, 40):Lerp(VP_BG, math.clamp(q * 3, 0, 1))
        else A.fb.Transparency = 1 end
      end
    end
    if K.blast and ti >= 0 then
      local q = ti / 0.9
      if q < 1 then
        A.fb.Size = V3(1, 1, 1) * lerp(0.8, A.fbR * 2, ease(q))
        A.fb.Color = heat(q, WHITE, ORANGE, RGB(70, 60, 55), 0.25)
        A.fb.Transparency = lerp(0, 0.85, q ^ 1.3)
      else A.fb.Transparency = 1 end
      local sq = (ti - 0.25) / 2.5
      if sq > 0 and sq < 1 then
        A.smoke.Size = V3(1, 1, 1) * lerp(1.5, A.fbR * 2.6, ease(sq))
        A.smoke.CFrame = CF(p0 + n * (1.2 + 2 * sq) + V3(0, 2.4 * sq, 0))
        A.smoke.Transparency = lerp(0.5, 1, sq)
      elseif sq >= 1 then A.smoke.Transparency = 1 end
    end
    if K.scab and ti >= 0 then
      local pq = math.clamp(ti / 0.15, 0, 1)
      local pr = lerp(0.4, 1.9, ease(pq))
      A.pan.Size = V3(lerp(0.4, 0.12, pq), pr, pr)
      A.pan.Transparency = (ti < 0.22) and 0 or 1
      local wq = (ti - 0.2) / 0.22
      if wq >= 0 and wq < 1 then
        local wp = p0 + dv * (0.3 * W.M * wq)
        A.wave.CFrame = CFrame.lookAt(wp, wp + dv) * CFrame.Angles(0, math.pi / 2, 0)
        A.wave.Size = V3(0.06, 1.6 + 1.4 * wq, 1.6 + 1.4 * wq)
        A.wave.Transparency = 0.2 + 0.6 * wq
      else A.wave.Transparency = 1 end
      local sq = (ti - 0.4) / 0.3
      if sq >= 0 then
        A.scab.Transparency = (sq < 1) and lerp(0, 1, sq) or 1
        A.scab.Color = heat(math.clamp(sq, 0, 1), WHITE, ORANGE, EMBER, 0.4)
      end
    end
    -- ⑥ 打到的乘员 / 模块：到的那一刻红白闪、胀一下，再定成最后的颜色（乘员是零件拼的人：H.ps 每个零件一起闪）
    for _, H in ipairs(A.hitP) do
      local ht = t - H.at
      if ht >= 0 then
        if ht < 0.7 then
          local fc = (math.floor(ht * 14) % 2 == 0) and RGB(255, 255, 255) or RGB(255, 40, 30)
          local gk = 1 + 0.3 * (1 - ht / 0.7)
          for _, q in ipairs(H.ps or { H }) do
            q.p.Color, q.p.Transparency, q.p.Size = fc, 0, q.size * gk
          end
        elseif not H.done then
          H.done = true
          for _, q in ipairs(H.ps or { H }) do q.p.Color, q.p.Transparency, q.p.Size = xrSub(H.col, q.g, H.s or 2, H.cat), H.tr, q.size end
          for _, e in ipairs(H.edges or {}) do e.Transparency = 0.05 end   -- 打坏 / 受损的：外面一圈橙框
        end
      end
    end
    -- ⑦ 弹药殉爆、起火
    if A.boom and t >= A.boomT then
      local q = (t - A.boomT) / 1.2
      if q < 1 then
        A.boom.Size = V3(1, 1, 1) * lerp(1, A.boomR, ease(q))
        A.boom.Color = heat(q, WHITE, ORANGE, EMBER, 0.3)
        A.boom.Transparency = lerp(0.05, 1, q ^ 1.5)
        vp.BackgroundColor3 = RGB(110, 66, 40):Lerp(VP_BG, math.clamp(q * 3, 0, 1))
      else A.boom.Transparency = 1 end
    end
    if A.fire and t >= A.fireT then
      for i, F in ipairs(A.fire) do
        local fl = 0.75 + 0.22 * math.sin(t * (9 + i * 3.7) + i) + 0.14 * math.sin(t * 23 + i * 2)
        F.p.Size = V3(1, 1, 1) * F.s * fl
        F.p.CFrame = CF(F.c + V3(0, (fl - 0.6) * 0.9, 0))
        F.p.Transparency = 0.25
      end
    end
    dotsStep(A, t)
    redGlowStep(A, ti)
    dmgStep(t)
    -- 字幕（左下小字）；击毁的原因换到上面正中的标题
    if ti >= 0 and not A.said then A.said = true setInfo(A.info) xInfo.TextColor3, xInfo.Visible = INFO, true end
    if A.info2 and not A.said2 and t >= (A.boomT or (TIk + Pk)) + 0.15 then A.said2 = true xTitle.Text, xTitle.TextColor3 = A.info2, KILLC end
    -- 镜头（同射流）：一直贴着命中的那一块，从来弹方向斜上方推近、跟一点弹芯，打完稍微退一点；打上那一下一震
    xrSpin += dt * math.rad(5)
    local back = ease((t - (TIk + Pk + 0.6)) / 2.2)
    local tgt = A.chan and (p0 + dv * math.min((A.deep or 0) * 0.35 * ease(math.max(ti, 0) / Pk), 3)) or p0
    local dist = lerp(lerp(xrDist * 1.3, xrDist, ease(t / TIk)), xrDist * 1.32, back)
    local eye = tgt + CFrame.Angles(0, xrSpin, 0) * xrDir * dist + V3(0, dist * 0.42, 0)
    if ti >= 0 and ti < 0.45 then
      local k = (1 - ti / 0.45) ^ 2 * ((K.blast and 0.5) or (K.small and 0.12) or 0.3)
      eye += V3(math.sin(t * 91) * k, math.sin(t * 73 + 1) * k, math.sin(t * 57 + 2) * k)
    end
    vcam.CFrame = CFrame.lookAt(eye, tgt)
  end

  local GHOST_N = 120   -- 回放里车的半透明影子最多几块
  -- 车壳影子的样子（11-28：浅一点、更透——原来 150,190,220 / 0.88，几层模型叠起来一片浑蓝，盖住里面的部件）
  local GHOST = { col = RGB(206, 220, 234), tr = 0.9, mat = Enum.Material.SmoothPlastic }
  local XR_LIMIT = 360   -- 回放里部件最多几个零件（XrayOwn.plan 的 limit：弹多的车一发一个零件、再多少画几发）
  local lastGhost = nil   -- 测试 / 截图用（tools/mock/xrshot.lua）：这一回放的车壳用哪个原模型、炮塔转角、样子
  local IMeta = nil       -- ImportedMeta（第一次用到时 require；没有记 false）
  G.wtXrStyle = function()
    if not lastGhost then return {} end
    local s = lastGhost.style
    return { ghost = { key = lastGhost.key, ty = lastGhost.ty, tur = lastGhost.tur,
      style = { col = { math.floor(s.col.R * 255 + 0.5), math.floor(s.col.G * 255 + 0.5), math.floor(s.col.B * 255 + 0.5) }, tr = s.tr,
        mat = tostring(s.mat):match("([%w_]+)$") } } }
  end
  -- 影子用哪几块（11-27 审查）：原来按包围盒体积挑最大的 120 块——履带板（Tracks.lua 挂在车模型下的 TrackLink，一辆八九十块）占了名额，
  --   细长的件（炮管、天线、机枪，体积小）被挤掉，而炮管是回放里最好认的东西。现在履带板不要，按最长的那条边排：丢的是螺栓、灯座这种小块
  local function ghostParts(model)
    local cand = {}
    for _, p in ipairs(model:GetDescendants()) do
      if p:IsA("BasePart") and p.Transparency < 0.9 and p.Name ~= "TrackLink" then
        local sz = p.Size
        cand[#cand + 1] = { p, math.max(sz.X, sz.Y, sz.Z) }
      end
    end
    if #cand > GHOST_N then table.sort(cand, function(a, b) return a[2] > b[2] end) end
    local out = {}
    for i = 1, math.min(#cand, GHOST_N) do out[i] = cand[i][1] end
    return out
  end
  G.wtGhostParts = ghostParts   -- 测试用
  local function ball(pos, r, col, tr)
    local b = box(V3(r, r, r), CF(pos), col, tr or 0, Enum.Material.Neon)
    b.Shape = Enum.PartType.Ball
    return b
  end
  local function staticShot(d, yaw, p0, dv, x, pen)
    local inL = line(p0 - dv * 9, p0, RGB(255, 120, 40), 0.16)   -- 来的那一段（有弹模型飞进来时跟在弹后面长：xr0Step）
    local r = pen and physOf(x, d, yaw, x.sub) or nil
    if r then
      -- 车里的物理（12-01）：弹芯 / 射流、破片真走的折线一段段画出来，打到的地方一个红点
      for pid, P in ipairs(r.paths) do
        local main = pid == r.main
        for i = 1, #P.pts - 1 do
          line(P.pts[i], P.pts[i + 1], main and RGB(255, 150, 50) or (P.hot and RGB(255, 196, 120) or SPALL), main and 0.2 or physTh(P.m))
        end
      end
      for _, h in ipairs(r.hits) do
        if h.cls ~= "press" and h.cls ~= "blast" then ball(h.p, 0.36, FRAG) end
      end
      if r.burst then ball(r.burst.p, 1.2, RGB(255, 220, 130), 0.35) end
      ball(p0 + dv * 0.3, 1.9, RGB(255, 46, 36), 0.4)
      pen = false   -- 下面老的那套不画了
    end
    if pen then
      local core = (x.core or 0) * W.M
      if core > 0 then
        line(p0, p0 + dv * core, RGB(255, 150, 50), 0.2)
        for _, h in ipairs(W.trace(d, yaw, p0 + dv * 0.1, dv, core, true)) do ball(p0 + dv * (0.1 + h.t), 0.36, FRAG) end
      end
      for i, rv in ipairs(W.cone(dv, x.half or 18, x.n or 0, x.seed)) do
        local len = (1.4 + (i % 4) * 0.35) * W.M
        local hits = W.trace(d, yaw, p0 + dv * 0.1, rv, len, true)
        local l2 = hits[1] and math.max(0.3, hits[1].t + 0.4) or len
        line(p0, p0 + rv * l2, SPALL, 0.06)
        if hits[1] then ball(p0 + dv * 0.1 + rv * hits[1].t, 0.36, FRAG) end
      end
      ball(p0 + dv * 0.3, 1.9, RGB(255, 46, 36), 0.4)
    end
    box(V3(0.5, 0.5, 0.5), CF(p0), RGB(255, 240, 200), 0, Enum.Material.Neon)
    return inL
  end
  -- 机枪 / 机炮连着打穿同一辆（用户 11-28「机枪连续贯穿车体的话 x光就同一个角度然后一直放各种子弹打进去的x透视吧」）：
  --   1.5 秒内同一辆的下一发小弹不重画、不换角度——这一发的弹道、弹芯、破片接着画进去，打到的乘员 / 模块按现在的状态改色，镜头停住不绕
  local xrBurst = nil   -- { id, t, n }
  local xrHold = false  -- 镜头停住（连发时）
  local xrParts = {}    -- 上一次完整画的乘员 / 模块：[布局项] = { p, ps }
  local function burstHit(m, d, x)
    local p0 = V3(x.p[1], x.p[2], x.p[3])
    local dv = V3(x.d[1], x.d[2], x.d[3]).Unit
    local yaw = x.ty or 0
    staticShot(d, yaw, p0, dv, x, m.r == "pen" or m.kill)
    local st = states(entModel(m.id), d, m)
    for it, P in pairs(xrParts) do
      local sv = st[it] or 2
      local hit = sv < 2
      local col = xrCol(P.kind, P.cat or "other", sv, hit)
      local tr = xrTr(P.kind, sv, hit)
      for _, q in ipairs(P.ps or { { p = P.p } }) do q.p.Color, q.p.Transparency = xrSub(col, q.g, sv, P.cat), tr end
      if hit and P.kind ~= "crew" and not P.edges then P.edges = edgeBox(P.F or CF(), P.ps or { { p = P.p, size = P.p.Size } }, false) end
    end
    xrBurst.n += 1
    xrBurst.t = os.clock()
    xrUntil = math.max(xrUntil, os.clock() + 2.5)
    setInfo(T("wt.xrBurst", xrBurst.n))
    xInfo.Visible = true
    local w, c, rk = resultWord(m, false)   -- 这几发里最好的结果（打穿过一发就一直写击穿）
    if rk >= (xrBurst.rank or 0) then xTitle.Text, xTitle.TextColor3, xrBurst.rank = w, c, rk end
    dmgFill(m)
    dmgStep(99)
    crewLine(st, W.layout(d))
  end
  -- 超压的两个红球（12-01，用户「加一个战雷那种的负压系统」；战雷维基：有超压伤害时命中回放里出现两个红球）：
  --   里面的 100 千帕（必死）、外面的 30 千帕（开始伤），中心在炸点（服务器 Wt.lua ovpInfo，底座系、格）；
  --   比窗口大的两个一起按同一个比例缩到放得下（镜头离炸点 xrDist 格，外面的球不能把镜头包进去——球里面看不见）；
  --   慢放的到炸开那一刻（at 秒）从小胀到大、静止的一出来就胀
  local xrOvp = nil
  local function ovpBuild(ov, at)
    xrOvp = nil
    if type(ov) ~= "table" or type(ov.e) ~= "table" or not ov.r1 or not ov.r2 or ov.r2 <= 0 then return end
    local ep = V3(tonumber(ov.e[1]) or 0, tonumber(ov.e[2]) or 0, tonumber(ov.e[3]) or 0)
    local k = math.min(1, xrDist * 0.8 / ov.r2)
    local function sphere(name, col, tr)
      local b = box(V3(0.2, 0.2, 0.2), CF(ep), col, 1, Enum.Material.SmoothPlastic)
      b.Shape = Enum.PartType.Ball
      b.Name = name
      return b, tr
    end
    local a, ta = sphere("OvpInner", RGB(232, 36, 28), 0.5)
    local b, tb = sphere("OvpOuter", RGB(255, 70, 52), 0.8)
    xrOvp = { a = a, b = b, ta = ta, tb = tb, d1 = ov.r1 * 2 * k, d2 = ov.r2 * 2 * k, t0 = os.clock() + (at or 0), p = ep, k = k }
  end
  local function ovpStep(t)
    local O = xrOvp
    if not O or not O.a.Parent then return end
    local q = (t - O.t0) / 0.35
    if q < 0 then O.a.Transparency, O.b.Transparency = 1, 1 return end
    local g = ease(math.min(q, 1))
    O.a.Size, O.b.Size = V3(1, 1, 1) * math.max(0.2, O.d1 * g), V3(1, 1, 1) * math.max(0.2, O.d2 * g)
    O.a.CFrame, O.b.CFrame = CF(O.p), CF(O.p)
    O.a.Transparency, O.b.Transparency = O.ta, O.tb
  end
  G.wtXrOvp = function() return xrOvp end   -- 测试用
  local function showXray(m)
    local d = VD.get and VD.get(m.veh) or VD[m.veh]
    local x = m.xr
    if not d or not x then return end
    if x.sub == "ac" and xrBurst and xrBurst.id == m.id and xr.Visible and os.clock() - xrBurst.t < 1.5 then
      burstHit(m, d, x)
      return
    end
    world:ClearAllChildren()
    table.clear(xrParts)
    xa = nil
    xr0 = nil
    vp.BackgroundColor3 = VP_BG
    xInfo.Visible = false
    dmgReset()
    local lay = W.layout(d)
    local yaw = x.ty or 0
    local base = CF()   -- 回放里车底座在原点
    -- 车的外形：看得见那辆车就照它的模型复制一份半透明的；看不见画车体、炮塔两个半透明的框
    local v = G.viewById and G.viewById(m.id)
    local n = 0
    if v and v.model and v.hullF then
      local inv = (v.hullF):Inverse()
      -- 只复制 GHOST_N 块（11-27 M3 丝滑：原来最多复制 400 块，命中那一下卡一顿；零件拼的车小零件上百块，
      --   88% 透明的影子里看不出来；原模型的车本来就没几块，照旧整辆）
      for _, p in ipairs(ghostParts(v.model)) do
        n += 1
        local c = p:Clone()
        for _, ch in ipairs(c:GetChildren()) do if not ch:IsA("SpecialMesh") then ch:Destroy() end end
        pcall(function() c.TextureID = "" end)
        c.Anchored, c.CanCollide, c.CastShadow = true, false, false
        c.Material, c.Color, c.Transparency = GHOST.mat, GHOST.col, GHOST.tr
        c.CFrame = inv * p.CFrame
        c.Parent = world
      end
    end
    if n == 0 then
      local hH = lay.hH
      local b1 = box(V3(d.W, hH - (d.clear or 1.2), d.L), CF(0, ((d.clear or 1.2) + hH) / 2, 0), GHOST.col, 0.86)
      b1:SetAttribute("XrGhost", true)
      if d.turret then
        local tcf = CF(W.fromTur(d, V3(), yaw)) * CFrame.Angles(0, -math.rad(yaw), 0)
        local b2 = box(lay.ts, tcf * CF(0, lay.ts.Y / 2, 0), GHOST.col, 0.84)
        b2:SetAttribute("XrGhost", true)
      end
    end
    do   -- 截图用：这辆车的原模型键（ImportedMeta 的 alias）、炮塔转角
      if IMeta == nil then
        local ms = RS:FindFirstChild("ImportedMeta")
        local okIM, r = ms ~= nil, nil
        if okIM then okIM, r = pcall(require, ms) end
        IMeta = (okIM and type(r) == "table") and r or false
      end
      local key = IMeta and IMeta.alias and IMeta.alias[d.id]
      local info = key and IMeta.m and IMeta.m[key]
      lastGhost = { key = key, ty = yaw, tur = info and info.tur, style = GHOST }
    end
    -- 乘员、模块（用户 11-28「目前x光效果还是不如战雷」：照战雷的命中回放重画）——每件照真东西的样子画（XrayOwn.plan，同按住 X 的透视：
    --   一发发的弹、发动机缸体、变速箱、油箱、炮闩炮管、人形乘员），实心、打光（原来除了乘员都是一个半透明的方块、统一一种蓝灰）；
    --   没事的按类别一种沉着的颜色（XC：弹药黄铜、油箱橄榄、发动机钢灰……），这一发没打到的淡一点、退后一点，打到的才醒目；
    --   伤了琥珀、毁了红、乘员阵亡暗红；拿不到形状的退回一个方块
    local st = states(entModel(m.id), d, m)
    local hitK = {}
    for _, p in ipairs(m.parts or {}) do hitK[p.k] = true end
    local sub = (not x.jet) and KS[x.sub or ""] and x.sub or nil   -- 动能弹 / 穿甲爆破 / 杀爆 / 碎甲：各自的慢放（xkBuild）
    local anim = (x.jet or sub) and (m.r == "pen" or m.kill) and x.sub ~= "ac" and true or false   -- 打穿了才放慢放动画（机枪 / 机炮的小弹不放：连发时同一个角度往里叠）
    local hitP = {}   -- 动画里打到的乘员 / 模块：先画成没事的样子，射流 / 破片到了才变色
    local tF = d.turret and (CF(W.fromTur(d, V3(), yaw)) * CFrame.Angles(0, -math.rad(yaw), 0)) or CF()
    local FR = { hull = CF(), tur = tF, gun = (d.gun and d.turret) and (tF * CF(d.gun.pivot) * CFrame.Angles(math.rad(x.gp or 0), 0, 0)) or tF }
    local plan = nil
    if XO and XO.plan then
      local okP, r = pcall(XO.plan, d, { limit = XR_LIMIT })
      if okP and type(r) == "table" and r.items then plan = r end
    end
    local byIt = {}
    if plan then for _, x2 in ipairs(plan.items) do if x2.it then byIt[x2.it] = x2 end end end
    local function partsOf(specs, F, colFn, tr)   -- 一件的零件：{ { p, size, g } … }
      local ps = {}
      for _, sp in ipairs(specs) do
        local q = box(sp.s, F * sp.cf, colFn(sp.g), tr)
        if sp.sh == "S" then q.Shape = Enum.PartType.Ball elseif sp.sh == "C" then q.Shape = Enum.PartType.Cylinder end
        q.Size = sp.s
        ps[#ps + 1] = { p = q, size = q.Size, g = sp.g }
      end
      return ps
    end
    for _, it in ipairs(lay.list) do
      local s = st[it] or 2
      local x2 = byIt[it]
      local cat = (it.kind == "crew") and "crew" or (x2 and x2.cat) or "other"
      local col = xrCol(it.kind, cat, s, hitK[it.k])
      local tr = xrTr(it.kind, s, hitK[it.k])
      local ps, F = nil, nil
      if x2 and x2.specs and #x2.specs > 0 then
        F = FR[x2.frame] or FR.hull
        ps = partsOf(x2.specs, F, function(g) return xrSub(col, g, s, cat) end, tr)
      end
      local p
      if ps and #ps > 0 then
        p = ps[1].p
      else
        local size = it.hi - it.lo
        local c = (it.lo + it.hi) / 2
        local cf = it.tur and (CF(W.fromTur(d, c, yaw)) * CFrame.Angles(0, -math.rad(yaw), 0)) or CF(c)
        F = it.tur and tF or CF()
        p = box((it.kind == "crew") and size * 0.8 or size, cf, col, tr)
        if it.kind == "crew" then
          local sm = Instance.new("SpecialMesh")
          sm.MeshType = Enum.MeshType.Sphere
          sm.Parent = p
        end
        ps = nil
      end
      -- 这一发打坏 / 打伤的模块：外面一圈橙框（慢放的到那一刻才亮）
      local edges = (hitK[it.k] and it.kind ~= "crew" and s < 2) and edgeBox(F, ps or { { p = p, size = p.Size } }, anim) or nil
      xrParts[it] = { p = p, ps = ps, kind = it.kind, cat = cat, F = F, edges = edges }
      if anim and hitK[it.k] then
        table.insert(hitP, { p = p, ps = ps, it = it, col = col, tr = tr, size = p.Size, cat = cat, s = s, edges = edges })
        local c0 = xrCol(it.kind, cat, 2, true)   -- 射流 / 破片到之前：没事的样子
        for _, q in ipairs(ps or { { p = p } }) do q.p.Color, q.p.Transparency = xrSub(c0, q.g, 2, cat), 0 end
      end
    end
    if plan then   -- 不算伤害的件（并列机枪、车长周视镜、热像仪、反坦克导弹发射架）：没事的颜色、淡一点
      for _, x2 in ipairs(plan.items) do
        if not x2.it and x2.specs and x2.cat ~= "era" then
          local col = xrCol("mod", x2.cat, 2, false)
          partsOf(x2.specs, FR[x2.frame] or FR.hull, function(g) return xrSub(col, g, 2, x2.cat) end, xrTr("mod", 2, false))
        end
      end
    end
    -- 弹道：外面一段、弹芯往里一段（橙），破片一锥（黄）；射流打穿的换成慢放动画
    local p0 = V3(x.p[1], x.p[2], x.p[3])
    local dv = V3(x.d[1], x.d[2], x.d[3]).Unit
    if anim and x.jet then
      xa = xaBuild(m, x, d, yaw, p0, dv, hitP)
      xa.step = xaStep
    elseif anim then
      xa = xkBuild(m, x, d, yaw, p0, dv, hitP, sub)
      xa.step = xkStep
    else
      local inL = staticShot(d, yaw, p0, dv, x, m.r == "pen" or m.kill)
      local rd = roundOf(x)
      if rd then
        xr0 = { rd = rd, t0 = os.clock(), p0 = p0, dv = dv, line = inL }
        if inL then inL.Transparency = 1 end   -- 弹飞到哪画到哪（xr0Step）
      end
      if m.r == "ric" then   -- 跳弹：照装甲面的法线反射，弹开的那一截（渐淡的橙线）
        local nn = xrNormal(x, d, p0, dv, yaw)
        if nn and nn.Magnitude > 0.5 then
          nn = nn.Unit
          local rv = dv - nn * 2 * dv:Dot(nn)
          if rv.Magnitude > 0.1 then
            rv = rv.Unit
            if xr0 then xr0.rv = rv end
            line(p0, p0 + rv * 4, RGB(255, 150, 60), 0.12)
            line(p0 + rv * 4, p0 + rv * 9, RGB(255, 196, 140), 0.07)
          end
        end
      end
    end
    -- 镜头（战雷的回放）：贴近命中点看——车长的六成左右远（原来 1.3 倍车长看整辆车），从来弹方向斜上方、偏开 30 度左右（弹道不缩成一个点）；
    --   没放慢放的绕着命中点和车中心之间那一点慢慢转
    local cen = V3(0, (d.H or 7) * 0.45, 0)
    xrC = anim and p0 or p0:Lerp(cen, 0.3)
    xrDist = math.clamp(math.max(d.L, d.W) * 0.62, 9, 16)
    xrDir = (-dv * V3(1, 0, 1))
    if xrDir.Magnitude < 0.1 then xrDir = V3(0, 0, 1) end
    xrDir = xrDir.Unit
    xrSpin = math.rad(anim and 32 or 26)
    ovpBuild(x.ovp, xa and (xa.TI or TI) or 0)
    local nm = (m.tk and T("tree." .. m.tk) ~= "tree." .. m.tk) and T("tree." .. m.tk) or T("veh." .. m.veh)   -- 科技树出的车写科技树里的名字
    -- 字：上面正中结果字；左下小字第一行车名 · 距离、第二行弹种和穿深（慢放的打上那一刻写）；窗口下面车组、损伤行
    local w, c, rk = resultWord(m, anim)
    xTitle.Text, xTitle.TextColor3 = w, c
    xName = T("wt.xrName", nm, m.dist or 0)
    if x.face == "ring" then xName = xName .. "   " .. T("wt.ringHit") end   -- 打在炮塔座圈（12-01 单独一区，服务器 xr.face）：字幕第一行写出来
    setInfo(nil)
    xInfo.TextColor3, xInfo.Visible = INFO, not anim
    if not anim and m.pen and m.arm then setInfo(T("wt.mm", m.arm, m.pen)) end
    local atK = {}
    for _, H in ipairs(hitP) do atK[H.it.k] = H.at end
    dmgFill(m, xa and function(p)
      if not p then return (xa.boomT or xa.fireT or ((xa.TI or TI) + (xa.P or JD))) + 0.2 end
      return (atK[p.k] or ((xa.TI or TI) + (xa.P or JD))) + 0.25
    end or nil)
    dmgStep(xa and 0 or 99)
    crewLine(st, lay)
    -- 摆在哪：右上（小地图在右上时——步兵、开飞机——挪到它下面）
    if not mobile then
      local box0 = G.hudParts and G.hudParts.miniBox
      local y = 18
      if box0 and box0.Visible and box0.AnchorPoint.X > 0.5 and box0.Position.X.Scale > 0.5 and box0.Position.Y.Scale < 0.5 then
        y = box0.Position.Y.Offset + box0.Size.Y.Offset + 12
      end
      xr.Position = UD2(1, -20, 0, y)
    end
    xr.Visible = true
    xrUntil = os.clock() + (anim and (m.kill and 7 or 6.2) or (m.kill and 5.5 or ((m.r == "pen") and 4.5 or 3.2)))   -- 跳弹 / 没击穿短一点
    xrBurst = (x.sub == "ac") and { id = m.id, t = os.clock(), n = 1, rank = rk } or nil   -- 机枪 / 机炮：接下来 1.5 秒内的同一辆往里叠
    xrHold = x.sub == "ac"   -- 连发：镜头停在这个角度
    if xa then G.try_(xa.step, 0, 0) end   -- 先摆好第一帧（不然头一帧是没藏好的件）
    local _ = base
  end

  ---------------------------------------------------------------- 左下：自己这辆车的车组 / 模块

  -- 12-04（去卡通感）：原来深绿底、绿描边、绿色粗字的一块（像终端窗口）——改成中性的深色、不描边；
  --   完好的字灰白（只有受伤琥珀、失能红才上颜色：docs/style.md「颜色只表示意思」）
  local panel = frame(gui, UDim2.fromOffset(254, 96), mobile and UD2(0, 12, 1, -238) or UD2(0, 254, 1, -24), RGB(12, 14, 16), 0.4, V2(0, 1))
  panel.Name = "WtCrew"
  if G.hudParts then G.hudParts.crewPanel = panel end
  panel.Visible = false
  local crewIcons, modIcons = {}, {}
  local CREW_ROW = { "drv", "gnr", "cmd", "ldr" }
  for i, r in ipairs(CREW_ROW) do
    local f = frame(panel, UDim2.fromOffset(48, 30), UD2(0, 6 + (i - 1) * 54, 0, 6), RGB(40, 44, 48), 0.35)
    local l = label(f, T("wt.rs." .. r), UD2(1, 0, 1, 0), UD2(), 14, GREY, BOLD)
    f.Name = "Crew_" .. r
    crewIcons[r] = { f = f, l = l }
  end
  local MOD_ROW = { "engine", "trans", "track", "barrel", "breech", "tdrive", "edrive", "ammo", "fuel" }
  for i, k in ipairs(MOD_ROW) do
    local f = frame(panel, UDim2.fromOffset(25, 20), UD2(0, 6 + (i - 1) * 27, 0, 42), RGB(40, 44, 48), 0.35)
    local l = label(f, T("wt.ms." .. k), UD2(1, 0, 1, 0), UD2(), 11, GREY, BOLD)
    f.Name = "Mod_" .. k
    modIcons[k] = { f = f, l = l }
  end
  local panelTip = label(panel, "", UD2(1, -8, 0, 16), UD2(0, 4, 0, 72), 12, Color3.new(1, 1, 1), BOLD, nil, Enum.TextXAlignment.Left)
  panelTip.Name = "Tip"
  local flashUntil = 0

  local hurtText = label(gui, "", UDim2.fromOffset(700, 22), UD2(0.5, 0, 1, -150), 17, DEAD, BOLD, V2(0.5, 1))
  hurtText.Name = "WtHurtText"
  hurtText.Visible = false
  local hurtUntil = 0
  local function say(text, col, dur)
    hurtText.Text, hurtText.TextColor3 = text, col or DEAD
    hurtText.Visible = true
    hurtUntil = os.clock() + (dur or 3)
  end

  local FINE = TH.C.MUTE:Lerp(TH.C.TEXT, 0.5)   -- 完好：灰白（不上颜色）
  local function colOf(s) return (s == 0) and DEAD or ((s == 1) and HURT or FINE) end
  local function updatePanel()
    local st = G.myVeh
    local em = st and st.em
    local wc = em and em:GetAttribute("WtC")
    if not wc or (G.S and G.S.veh == nil and not st) then panel.Visible = false return end
    if G.wtTankShown and G.wtTankShown() then panel.Visible = false return end   -- 电脑上是战雷那套的损伤示意图（WtTank.lua）
    if G.boardShown and G.boardShown() then panel.Visible = false return end   -- 战况表开着（Tab）：不从表底下冒出来
    panel.Visible = true
    local d = st.d or (VD.get and VD.get(em:GetAttribute("Model") or ""))
    if not d then panel.Visible = false return end
    local lay = W.layout(d)
    -- 乘员：按座位（谁坐在这个位子上、活没活）
    local seatState, have = {}, {}
    for tok in string.gmatch(wc, "[^,]+") do
      local s, seat = tonumber(string.sub(tok, 1, 1)) or 2, string.sub(tok, 2)
      if seatState[seat] == nil or s > seatState[seat] then seatState[seat] = s end
      have[seat] = true
    end
    for _, r in ipairs(CREW_ROW) do
      local ic = crewIcons[r]
      ic.f.Visible = have[r] == true
      if have[r] then ic.l.TextColor3 = colOf(seatState[r]) end
    end
    -- 模块：几块合成一个图标的取最差的（左右履带、几个弹药架、几个油箱）
    local wm = em:GetAttribute("WtM") or ""
    local worst = {}
    local mi = 0
    for _, it in ipairs(lay.list) do
      if it.kind ~= "crew" then
        mi += 1
        local s = tonumber(string.sub(wm, mi, mi)) or 2
        local k = it.k
        if k == "trackL" or k == "trackR" then k = "track" elseif k == "ammoH" then k = "ammo" elseif k == "fuelL" or k == "fuelR" then k = "fuel" end
        if worst[k] == nil or s < worst[k] then worst[k] = s end
      end
    end
    for _, k in ipairs(MOD_ROW) do
      local ic = modIcons[k]
      ic.f.Visible = worst[k] ~= nil
      if worst[k] then ic.l.TextColor3 = colOf(worst[k]) end
    end
    local t = os.clock()
    local flash = t < flashUntil and (t * 8) % 1 < 0.5
    panel.BackgroundColor3 = flash and RGB(90, 20, 14) or RGB(6, 10, 12)
    -- 提示：起火、维修中、坏了能修
    local fire = em:GetAttribute("WtF") == true
    local fix = em:GetAttribute("WtFix")
    local anyBad = false
    for _, s in pairs(worst) do if s < 2 then anyBad = true end end
    local afLeft = em:GetAttribute("WtAFLeft")   -- 弹药架起火：几秒内不灭就殉爆（服务器 Wt.lua，用户 11-28「弹药架起火如果不及时灭火修要爆炸」）
    if fire and type(afLeft) == "number" then panelTip.Text, panelTip.TextColor3 = T("wt.tipAmmoFire", afLeft), ((t * 5) % 1 < 0.6) and DEAD or Color3.new(1, 1, 1)
    elseif fire then panelTip.Text, panelTip.TextColor3 = T("wt.tipFire"), ((t * 3) % 1 < 0.6) and DEAD or HURT
    elseif fix then panelTip.Text, panelTip.TextColor3 = T("wt.tipFixing", math.ceil((1 - fix) * (em:GetAttribute("WtFixN") or 12))), HURT
    elseif em:GetAttribute("WtTrk") then panelTip.Text, panelTip.TextColor3 = T((G.drive and G.drive.d and G.drive.d.arch == "wheeled") and "wt.tipWhl" or "wt.tipTrk", math.ceil((1 - em:GetAttribute("WtTrk")) * (em:GetAttribute("WtTrkN") or 12))), HURT
    elseif anyBad then panelTip.Text, panelTip.TextColor3 = T("wt.tipFix"), Color3.new(1, 1, 1)
    else panelTip.Text = "" end
  end

  ---------------------------------------------------------------- 金属射流（破甲弹、金属射流弹打在车上）
  --   用户 11-24 夜「再做一个金属射流弹」：命中点一团白光、往外喷一圈火花，一道白热的射流顺着来向钻进去（从车外伸进去一截，
  --   打穿的钻得深、射流弹更粗更亮），零点几秒淡掉；没打穿只有一小截
  local TS = game:GetService("TweenService")
  local function jetFx(e)
    if typeof(e.p) ~= "Vector3" or typeof(e.d) ~= "Vector3" then return end
    if (e.p - workspace.CurrentCamera.CFrame.Position).Magnitude > 3000 then return end
    local d = (e.d.Magnitude > 0.01) and e.d.Unit or V3(0, 0, -1)
    local len = math.clamp(e.len or 2, 0.5, 24)
    local big = e.big == true
    local a0, a1 = e.p - d * 1.4, e.p + d * len
    local mid, L = (a0 + a1) / 2, (a1 - a0).Magnitude
    local f = Instance.new("Folder")
    f.Name = "WtJet"
    f.Parent = workspace
    local function mk(size, cf, col, tr, shape)
      local q = Instance.new("Part")
      q.Anchored, q.CanCollide, q.CanQuery, q.CanTouch, q.CastShadow = true, false, false, false, false
      q.Material, q.Color, q.Transparency, q.Size, q.CFrame = Enum.Material.Neon, col, tr, size, cf
      if shape then q.Shape = shape end
      q.Parent = f
      return q
    end
    local w = big and 0.22 or 0.14
    local core = mk(V3(w, w, L), CFrame.lookAt(mid, a1), RGB(240, 250, 255), 0.02)
    local glow = mk(V3(w * 4, w * 4, L), CFrame.lookAt(mid, a1), RGB(150, 210, 255), 0.6)
    local flash = mk(V3(1, 1, 1) * (big and 3.4 or 2.6), CFrame.new(e.p), RGB(255, 236, 200), 0.15, Enum.PartType.Ball)
    local lt = Instance.new("PointLight")
    lt.Color, lt.Brightness, lt.Range = RGB(200, 225, 255), big and 8 or 5, 22
    lt.Parent = flash
    local pe = Instance.new("ParticleEmitter")   -- 火花：从命中点往外喷（射流反溅出来的铜和钢的碎渣）
    pe.Texture = "rbxasset://textures/particles/sparkles_main.dds"
    pe.Color = ColorSequence.new(RGB(255, 236, 190), RGB(255, 140, 60))
    pe.LightEmission = 1
    pe.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.5), NumberSequenceKeypoint.new(1, 0.05) })
    pe.Lifetime = NumberRange.new(0.18, 0.45)
    pe.Speed = NumberRange.new(30, 70)
    pe.SpreadAngle = Vector2.new(55, 55)
    pe.Drag = 4
    pe.Rate = 0
    pe.EmissionDirection = Enum.NormalId.Front
    local emit = Instance.new("Attachment")
    emit.CFrame = CFrame.lookAt(Vector3.zero, -d)   -- 往来向那边喷
    emit.Parent = flash
    pe.Parent = emit
    pcall(function() pe:Emit(big and 46 or 30) end)
    local ti = TweenInfo.new(big and 0.32 or 0.22, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
    TS:Create(core, ti, { Transparency = 1 }):Play()
    TS:Create(glow, ti, { Transparency = 1, Size = V3(w * 7, w * 7, L) }):Play()
    TS:Create(flash, ti, { Transparency = 1, Size = flash.Size * 1.8 }):Play()
    TS:Create(lt, ti, { Brightness = 0 }):Play()
    task.delay(0.8, function() f:Destroy() end)
  end
  G.R.Fx.OnClientEvent:Connect(function(list)
    if type(list) ~= "table" then return end
    for _, e in ipairs(list) do
      if type(e) == "table" and e.k == "wtJet" then G.try_(jetFx, e) end
    end
  end)

  ---------------------------------------------------------------- 服务器发来的

  G.R.Drive.OnClientEvent:Connect(function(m)
    if type(m) ~= "table" then return end
    local op = m.op
    if op == "wtHit" then
      showHit(m)
      if G.wtVoice then   -- 车组语音（⑬，WtVoice.lua）
        G.wtVoice(m.kill and ((m.why == "ammo") and "killAmmo" or "kill") or ((m.r == "pen") and "pen" or ((m.r == "ric") and "ric" or ((m.r == "np") and "np" or "hit"))))
      end
      -- 命中回放：击穿 / 击毁，还有跳弹、没击穿（战雷也放：看弹打在哪、为什么没进去）——机枪 / 机炮的小弹没打穿的不放（一秒几十发刷屏）
      local small = m.xr and m.xr.sub == "ac"
      if m.xr and (m.r == "pen" or m.kill or m.ovp or ((m.r == "ric" or m.r == "np") and not small)) then G.try_(showXray, m) end   -- m.ovp：近炸 / 没炸开但超压伤了人（12-01）
    elseif op == "wtHurt" then
      flashUntil = os.clock() + 1.2
      if G.wtVoice then   -- 车组语音（⑬）：被击穿 / 跳弹、着火、谁阵亡、哪个模块坏了
        if m.r == "pen" then G.wtVoice("hurtPen") elseif m.r == "ric" then G.wtVoice("hurtRic") end
        if m.fire then G.wtVoice("fire") end
        for _, p in ipairs(m.parts or {}) do
          if p.kind == "crew" and p.s == 0 then G.wtVoice(p.seat or p.k)
          elseif p.s == 0 and (p.k == "engine" or p.k == "barrel" or p.k == "breech") then G.wtVoice(p.k)
          elseif p.s == 0 and (p.k == "trackL" or p.k == "trackR") then G.wtVoice("track") end
        end
      end
      local head = T((m.r == "pen") and "wt.youPen" or ((m.r == "fire") and "wt.youFire" or (m.ovp and "wt.youOvp" or ((m.r == "ric") and "wt.youRic" or ((m.r == "np") and "wt.youNp"
        or ((m.r == "ram") and "wt.youRam" or ((m.r == "fall") and "wt.youFall" or "wt.youHit")))))))   -- 撞车、摔落（用户「把123做掉」③）
      local sub = details(m)
      say(head .. ((sub ~= "") and ("：" .. sub) or ""), (m.r == "ric" or m.r == "np") and GREY or DEAD, 3.2)
    elseif op == "wtSwap" then
      if G.wtVoice then G.wtVoice("swap") end
      say(T("wt.swap", T("wt.r." .. m.from), T("wt.r." .. m.role), m.t or 6), HURT, 3)
    elseif op == "wtSwapped" then
      say(T("wt.swapped", T("wt.r." .. m.from), T("wt.r." .. m.role)), OK, 2.5)
    elseif op == "wtFireOut" then
      if G.wtVoice then G.wtVoice("fireOut") end
      say(T(m.ext and "wt.extOk" or "wt.fireOut"), OK, 2)
    elseif op == "wtSupply" then
      if G.wtVoice then G.wtVoice("resupply") end   -- 停在自己的据点里补给（服务器 Wt.lua supplyStep）
      local bits = {}
      if m.ammo then table.insert(bits, T("wt.supAmmo")) end
      if m.crew then table.insert(bits, T("wt.supCrew", T("wt.r." .. m.crew))) end
      say(table.concat(bits, sep()), OK, 2)
    elseif op == "wtFixed" then
      if G.wtVoice then G.wtVoice("fixed") end
      say(T(m.trk and ((G.drive and G.drive.d and G.drive.d.arch == "wheeled") and "wt.whlFixed" or "wt.trkFixed") or "wt.fixed"), OK, 2)
    elseif op == "wtKilled" then   -- 自己的车被打掉：「被 XX 的 YY 击毁」+ 那一发的 X 光（战雷的击毁回放）
      G.wtKiller = m.kid and { id = m.kid, t = os.clock() } or nil   -- 击杀镜头（⑮）：阵亡效果（DeathFx.lua）的镜头转去看打你的那辆
      local kv = m.kveh and (string.match(T("veh." .. m.kveh), "^(%S+)") or T("veh." .. m.kveh)) or nil
      if m.kk and T("tree." .. m.kk) ~= "tree." .. m.kk then kv = T("tree." .. m.kk) end   -- 打你的是科技树出的车：写科技树里的名字
      say(kv and T("wt.killedBy", m.from or "?", kv) or T("wt.killedBy2", m.from or "?"), DEAD, 5)
      if m.xr then G.try_(showXray, m) end
    elseif op == "wtaHit" then
      showAirHit(m)
    elseif op == "wtaHurt" then
      local only = #(m.ev or {}) == 1 and m.ev[1] == "fireOut"
      if only then say(T("wta.e.fireOut"), OK, 2)
      else say(T("wta.hurt") .. "：" .. airBits(m), DEAD, 3) end
    end
  end)

  G.frameConn("WtHud", function(dt)
    local t = os.clock()
    if hitBox.Visible and t > hitUntil then   -- 到点：字淡掉再藏
      local a = math.clamp((t - hitUntil) / HIT_FADE, 0, 1)
      if a >= 1 then
        hitBox.Visible = false
        hitRank = 0
      else
        local st = 0.35 + 0.65 * a
        hitTop.TextTransparency, hitTop.TextStrokeTransparency = a, st
        hitSub.TextTransparency, hitSub.TextStrokeTransparency = a, st
      end
    end
    if hurtText.Visible and t > hurtUntil then hurtText.Visible = false end
    if xr.Visible then
      if t > xrUntil then
        xr.Visible = false
        world:ClearAllChildren()
        xa = nil
        xr0 = nil
        xrOvp = nil
      elseif xa then
        G.try_(xa.step or xaStep, t - xa.t0, dt)
        if xrOvp then G.try_(ovpStep, t) end
      else
        if xrOvp then G.try_(ovpStep, t) end
        if xr0 then G.try_(xr0Step, t) end
        if not xrHold then xrSpin += dt * math.rad(6) end   -- 连发叠画时镜头停住（同一个角度）
        local d = CFrame.Angles(0, xrSpin, 0) * xrDir
        local eye = xrC + d * xrDist + V3(0, xrDist * 0.42, 0)
        vcam.CFrame = CFrame.lookAt(eye, xrC)
      end
    end
    G.try_(updatePanel)
  end)
end

return WtHud

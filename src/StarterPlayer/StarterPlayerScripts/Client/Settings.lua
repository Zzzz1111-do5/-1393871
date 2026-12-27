--!optimize 2
-- 全面大战场（客户端）——游戏设置（用户 11-25「设置一个兑换码 在设置里」「那个设置界面不好看 重做」，又发了截图「设置界面要能这样」）
--   整屏一页（机库顶栏的齿轮打开，打仗时按 F10）：背后的机库压暗、模糊；左上「‹ 机库 | 游戏设置」（点「机库」返回），右上 ×；
--   顶上一条搜索框（打字就把所有分类里名字对得上的项列出来）；左边「导航」一列分类，右边一行一项：名字靠右 + 控件（下拉框、滑块、勾选、按钮）；
--   右下「关闭」。外观照 docs/style.md（深色、细白线、2 像素圆角、选中的白底黑字）。分类和项：
--   · 主要参数：语言（简体中文 / English：多数界面重新进入游戏后才换）、界面比例（紧凑 / 标准 / 大 / 特大：机库、设置整体放大，字更清楚）、灰度校正
--   · 操作设置：鼠标灵敏度、开镜灵敏度（瞄准镜 / 光电里再乘一次）、反转鼠标上下——G.mouseDelta(开镜) 给 Drive / Fly / Gunner / Sail 用
--   · 陆战设置：第三人称视野（G.fov3）、镜头晃动（G.noShake）；空战设置：飞机 / 直升机第三人称视野（G.fov3Air）
--   · 声音：总音量（SoundService 里一个 Master 声音组，所有声音挂上去）、车组语音（G.voiceOff，WtVoice）
--   · 兑换码：输入框 + 「兑换」，服务器 Tech.lua ACT.redeem 判（码只在服务器上）；结果从玩家属性 Redeem 读回来写在下面
--   设置存在服务器存档里（Store.lua ACT.prefs → 玩家属性 Prefs），换台电脑也一样；拖滑块时 0.4 秒没再动才发一次
local Players = game:GetService("Players")
local UIS = game:GetService("UserInputService")
local Http = game:GetService("HttpService")
local Lighting = game:GetService("Lighting")

local Settings = {}

function Settings.init(G)
  local me = Players.LocalPlayer
  local TH = G.Theme
  local UD2, V2 = UDim2.new, Vector2.new
  local touch = UIS.TouchEnabled and not UIS.KeyboardEnabled
  local function L(a, b) return G.L(a, b) end   -- 中英对照：按现在的语言（G.L，多语言查译文包）
  local function act(...)
    local args = table.pack(...)
    pcall(function() G.R.Act:FireServer(table.unpack(args, 1, args.n)) end)
  end

  ---------------------------------------------------------------- 设置项和默认值
  -- airAim 固定翼操纵（mouse 战雷鼠标瞄准 / kb 纯键盘）、camRoll 纯键盘时镜头跟着机身滚转几成（0 地平线水平）
  --   用户 11-28「默认飞机不要准心控制吧 就键盘控制」：默认纯键盘（设置里、飞行中按 M 照样能换成鼠标瞄准）
  --   12-06 用户「直升机和战机都改成圆环跟着准心 然后右键摁住屏幕推动视角」：默认改回战雷鼠标瞄准（鼠标转视角 = 准心，飞机追着准星圈飞；
  --   按住右键拖动是自由视角），老存档里的 kb 不认（RESET.airAim = 4）；照样能在设置里、按 M 换回纯键盘
  -- pv 设置的版本：老存档（没有 pv）里的 airAim 是当时的默认（鼠标瞄准），读的时候不认，换成现在的默认；存一次就带上 pv
  -- sand：交战区沙色（见下面 sandTone）。12-02 默认 −20（用户第二次说「沙漠地图交战区发白」）：Roblox 体素地形的沙子贴图比零件的亮，
  --   同一个色值写到地形上要亮一截，交战区正好是体素那一块；默认把本机体素的沙色压深、压黄一档（外面的零件 / 网格不动），还不对在设置里拖
  --   12-27 默认归零：光照和沙子的底色照微电影一起重配了（LightLooks / HoggarTerrain.COLORS），不用再靠这一条压；老存档里的 −20 不认
  local DEF = { sens = 1, aim = 1, invY = false, fov = 70, fovAir = 70, shake = true, vol = 1, volEng = 1, volUi = 1, volAmb = 1, voice = true, ui = 1, gamma = 0, lang = "",
    airAim = "mouse", camRoll = 0, autoGear = true, sensAir = 1, sensVeh = 1, pv = 5, gfx = "auto", view = "far", sand = 0,
    -- 直升机按键（用户 11-30「h 键改成悬停……设置里要能调这些」，照战雷的按键设置那页）：存的是 Enum.KeyCode 的名字，Fly.lua 读 G.heliKeys
    hkHover = "H", hkUp = "LeftShift", hkDown = "Z", hkRollL = "A", hkRollR = "D", hkFwd = "W", hkBack = "S",
    hkYawL = "Q", hkYawR = "E", hkColUp = "W", hkColDown = "S",
    -- 激光照射器照战雷（12-04）：autoLaser「发射前自动打开激光照射器」（战雷同名设置，默认开）、akLaser 开关键（战雷「切换激光照射器」；战雷默认没绑键，
    --   这里给分号：字母键都占满了——U 在座舱 / 车内视角是「隐藏界面」，L 是跟踪导弹）
    autoLaser = true, akLaser = "Semicolon" }
  -- 直升机按键：设置项的键 → Fly.lua 用的名字
  local HELI_KEYS = { hover = "hkHover", up = "hkUp", down = "hkDown", rollL = "hkRollL", rollR = "hkRollR", fwd = "hkFwd", back = "hkBack",
    yawL = "hkYawL", yawR = "hkYawR", colUp = "hkColUp", colDown = "hkColDown" }
  -- 画质：auto 按帧率自己调（Fx.lua，G.perfK 1～1.2）；别的几档把 G.perfK 定死——
  --   树林石头画多远（Scenery）、爆炸烟火的粒子数（VfxLib.perfK）、士兵画多远、远处景深 / 太阳光束（低于 0.7 关）、特效阴影（低于 0.8 关）、
  --   飞机尾焰的细节（AirModels）都跟着它；「低」另外关掉整个场景的阴影（Lighting.GlobalShadows，只在本机）
  local GFX_K = { low = 0.55, mid = 0.8, high = 1.0, ultra = 1.2 }
  -- 视距（用户 11-29「我能不能把视距调整到能看到远方的细节但是不卡」）：远处的树林画多远（Scenery.lua 的远景层：一棵一块轮廓片，按大格子成片摆）。
  --   标准 = 跟以前一样（树只到一千三百格左右）；远 / 很远 = 再往外画轮廓片，到 4500 / 9000 格（跟着自动画质缩）
  local VIEW_R = { std = 0, far = 4500, max = 9000 }
  local P = {}
  for k, v in pairs(DEF) do P[k] = v end

  -- 总音量：SoundService 里的 Master 声音组，所有声音挂上去（已经有声音组的不动）
  local master = nil
  pcall(function()
    local SS = game:GetService("SoundService")
    master = SS:FindFirstChild("Master") or Instance.new("SoundGroup")
    master.Name = "Master"
    master.Parent = SS
  end)
  local function hook(o)
    if master and o:IsA("Sound") and o.SoundGroup == nil then pcall(function() o.SoundGroup = master end) end
  end
  if master then
    pcall(function()
      for _, o in ipairs(workspace:GetDescendants()) do hook(o) end
      workspace.DescendantAdded:Connect(hook)
      local pg = me:WaitForChild("PlayerGui", 5)
      if pg then
        for _, o in ipairs(pg:GetDescendants()) do hook(o) end
        pg.DescendantAdded:Connect(hook)
      end
      local SS = game:GetService("SoundService")
      for _, o in ipairs(SS:GetDescendants()) do hook(o) end
      SS.DescendantAdded:Connect(hook)
    end)
  end
  -- 灰度校正：自己的一层调色（Lighting 里别的调色照旧）
  local gammaCC = nil
  pcall(function()
    gammaCC = Instance.new("ColorCorrectionEffect")
    gammaCC.Name = "UserGamma"
    gammaCC.Parent = Lighting
  end)
  -- 打开设置时背后模糊（同截图：机库糊成一片）
  local blur = nil
  pcall(function()
    blur = Instance.new("BlurEffect")
    blur.Name = "SettingsBlur"
    blur.Size = 14
    blur.Enabled = false
    blur.Parent = Lighting
  end)
  -- 模糊淡进淡出（11-27「动画做出丝滑感」：原来一下子 0 → 14）：开 0.22 秒、关 0.18 秒（Theme.T.ui / out、Quart Out，docs/style.md「动效」）；
  --   关完了把效果关掉。系统开了「减少动态效果」就直接开关
  local TweenService = game:GetService("TweenService")
  local MT = (TH and type(TH.T) == "table") and TH.T or {}
  local BLUR_IN = TweenInfo.new(MT.ui or 0.22, Enum.EasingStyle.Quart, Enum.EasingDirection.Out)
  local BLUR_OUT = TweenInfo.new(MT.out or 0.18, Enum.EasingStyle.Quart, Enum.EasingDirection.Out)
  local blurTok = 0
  local function blurTo(on)
    if not blur then return end
    blurTok += 1
    local still = G.reducedMotion and G.reducedMotion()
    if on then
      if not blur.Enabled then blur.Size = still and 14 or 0 end
      blur.Enabled = true
      if not still then TweenService:Create(blur, BLUR_IN, { Size = 14 }):Play() end
    else
      if not blur.Enabled then return end
      if still then blur.Enabled = false return end
      local tok = blurTok
      TweenService:Create(blur, BLUR_OUT, { Size = 0 }):Play()
      task.delay(BLUR_OUT.Time, function()
        if blurTok == tok then blur.Enabled = false blur.Size = 14 end
      end)
    end
  end

  -- 交战区沙色（12-01 深夜用户「目前游戏地图交战区那个沙子太白了 跟外界不一样」）：交战区是 Roblox 的体素地形、外面是零件 / 网格——
  --   同一个色值（HoggarTerrain.COLORS.Sand）两套上色办法，画出来不一定一样深。地点文件里已经换成新版材质（tools/build.luau：
  --   Use2022Materials）；12-02 用户又说「交战区发白」：新版材质下体素还是亮一截，默认 −20（见上面 DEF.sand）；这里调：只动本机体素地形的沙色（外面的零件 / 网格不动），
  --   往负里调更深、更黄（红 × (1 + s)、绿 × (1 + 1.15 s)、蓝 × (1 + 1.5 s)：发白就是蓝、绿偏多），往正里调更浅；0 = 不动。
  --   服务器开服、换图时会重设地形颜色（复制过来把本机改的盖掉）：两秒看一次，不一样就再设一遍
  local function sandTone()
    local s = (tonumber(P.sand) or 0) / 100
    G.sandToneS = s   -- 12-06 起远处地形（HoggarFar / DuneTiles 的 sandFar）不跟：这一条只调交战区里面，拖它把里面往外面对
    local Map = G.Map
    if not Map then
      local okM, m = pcall(function() return require(game:GetService("ReplicatedStorage"):WaitForChild("Map", 5)) end)
      Map = okM and m or nil
    end
    -- 只管沙漠图（阿哈加尔）：别的图上 Sand 不是一地的沙（赤桥雪谷：土路、砾石滩，颜色照地表图定的，不能跟着这一条变）
    local c = Map and Map.DESERT and Map.COLORS and Map.COLORS.Sand
    if typeof(c) ~= "Color3" then return end
    if s == 0 and not G.sandToned then return end   -- 从来没调过：不碰地形
    G.sandBase = c   -- 调之前的原色（训练场远处的零件照它上色：HoggarFar.lua 的 liveColors）
    local kr, kg, kb = 1 + s, 1 + s * ((s < 0) and 1.15 or 1), 1 + s * ((s < 0) and 1.5 or 1)
    local want = Color3.new(math.clamp(c.R * kr, 0, 1), math.clamp(c.G * kg, 0, 1), math.clamp(c.B * kb, 0, 1))
    pcall(function()
      local T = workspace.Terrain
      local cur = T:GetMaterialColor(Enum.Material.Sand)
      if math.abs(cur.R - want.R) + math.abs(cur.G - want.G) + math.abs(cur.B - want.B) > 0.004 then
        T:SetMaterialColor(Enum.Material.Sand, want)
      end
      G.sandToned = true
    end)
  end
  G.sandToneNow = sandTone   -- 测试用
  task.spawn(function()
    while true do
      task.wait(2)
      pcall(sandTone)
    end
  end)

  G.uiRefit = G.uiRefit or {}   -- 界面比例变了要重新排的（TechUI 的机库、这一页）
  local function apply(key)
    G.sensK, G.aimSensK, G.invertY = P.sens, P.aim, P.invY == true
    G.fov3, G.fov3Air = P.fov, P.fovAir
    G.noShake = P.shake == false
    G.voiceOff = P.voice == false
    if master and (not key or key == "vol") then pcall(function() master.Volume = P.vol end) end
    if G.setVolK and (not key or key == "volEng" or key == "volUi" or key == "volAmb") then   -- 分开调的三组（SfxMix.lua）
      G.setVolK("eng", P.volEng) G.setVolK("ui", P.volUi) G.setVolK("amb", P.volAmb)
    end
    -- 灰度是 0（默认）就把这层调色关掉（11-27 M3 丝滑：亮度、对比都是 0 也开着是白画一遍全屏后期）
    if gammaCC and (not key or key == "gamma") then
      gammaCC.Brightness = P.gamma
      gammaCC.Contrast = math.abs(P.gamma) * 0.4
      gammaCC.Enabled = math.abs(P.gamma) > 1e-3
    end
    G.lang = (G.Lang.valid(P.lang) and P.lang) or G.langSys or G.lang   -- 「跟随系统」= 进游戏时按系统语言挑的那种
    -- 空战：操纵方式、镜头滚转（Fly.lua 读；飞着的时候改了马上换）
    G.airMouseAim, G.camRollK, G.autoGearOff = P.airAim ~= "kb", P.camRoll, P.autoGear == false
    G.sensAirK, G.sensVehK = P.sensAir, P.sensVeh   -- 开飞机 / 开车时再乘一档（用户 11-28「玩家要能调灵敏度」）
    if G.flyMouseAim and (not key or key == "airAim") then pcall(G.flyMouseAim, G.airMouseAim, true) end
    -- 直升机按键（名字不认得就用默认的）
    if not key or key:sub(1, 2) == "hk" then
      local hk = {}
      for name, pk in pairs(HELI_KEYS) do
        local ok, kc = pcall(function() return Enum.KeyCode[P[pk]] end)
        if not ok or kc == nil then kc = Enum.KeyCode[DEF[pk]] end
        hk[name] = kc
      end
      G.heliKeys = hk
    end
    -- 飞机 / 直升机通用的键：激光照射器
    local okL, kcL = pcall(function() return Enum.KeyCode[P.akLaser] end)
    if not okL or kcL == nil then kcL = Enum.KeyCode[DEF.akLaser] end
    G.airKeys = { laser = kcL }
    G.autoLaserOff = P.autoLaser == false
    -- 画质：定了档就把 G.perfK 钉在那一档（自动画质那段看 G.gfxK 就不调了）；「低」关场景阴影，别的档开回来
    G.viewDist = VIEW_R[P.view] or VIEW_R.far
    local wasK = G.gfxK
    G.gfx, G.gfxK = P.gfx, GFX_K[P.gfx]
    if G.gfxK then G.perfK = G.gfxK
    elseif wasK then G.perfK = 1 end   -- 从定了的档切回「自动」：从 1 重新起（原来停在那一档的 0.55 / 0.8，12-02 测试员复核）
    if not key or key == "gfx" then
      pcall(function()
        local want = P.gfx ~= "low"
        if Lighting.GlobalShadows ~= want then Lighting.GlobalShadows = want end
      end)
    end
    if G.uiScaleK ~= P.ui then
      G.uiScaleK = P.ui
      for _, f in ipairs(G.uiRefit) do pcall(f) end
    end
    if not key or key == "sand" then pcall(sandTone) end
  end
  apply()
  -- 鼠标这一帧挪了多少（已经乘过灵敏度、开镜灵敏度，反转了 Y）
  function G.mouseDelta(aim)
    local d = UIS:GetMouseDelta()
    local k = (G.sensK or 1) * (aim and (G.aimSensK or 1) or 1)
    if G.fly then k = k * (G.sensAirK or 1) elseif G.drive then k = k * (G.sensVehK or 1) end   -- 开飞机 / 开车各自再乘一档
    return V2(d.X * k, d.Y * k * (G.invertY and -1 or 1))
  end

  local sendAt = nil   -- 设置改了：到这个时候发一次给服务器存（拖滑块时 0.4 秒没再动才发）
  local function readPrefs()
    local s = me:GetAttribute("Prefs")
    if type(s) ~= "string" then return end
    local ok, t = pcall(function() return Http:JSONDecode(s) end)
    if not ok or type(t) ~= "table" then return end
    local spv = (type(t.pv) == "number") and t.pv or 1
    local old = spv < DEF.pv
    -- 存档的设置版本低于这个数：这一项不读、用现在的默认（airAim：11-28 默认改纯键盘；sand：12-02 交战区沙色默认调深——老存档里的 0 是当时的默认）
    local RESET = { airAim = 4, sand = 5 }   -- airAim 4：12-06 默认改回战雷鼠标瞄准；sand 5：12-27 沙子底色重配，默认归零
    for k, v in pairs(DEF) do
      local skip = (k == "pv" and old) or (RESET[k] ~= nil and spv < RESET[k])
      if type(t[k]) == type(v) and not skip then P[k] = t[k] end
    end
    apply()
    if old then sendAt = os.clock() + 1 end   -- 老存档：换成新默认以后存一次（带上 pv，下次照存的读）
  end
  readPrefs()

  local function changed(key)
    apply(key)
    sendAt = os.clock() + 0.4
  end
  -- 别处改设置（飞行中按 M 换操纵方式）：照设置页一样存到服务器
  function G.setPref(k, v)
    if DEF[k] == nil or type(v) ~= type(DEF[k]) or P[k] == v then return end
    P[k] = v
    changed(k)
  end
  task.spawn(function()
    while true do
      task.wait(0.2)
      if sendAt and os.clock() >= sendAt then
        sendAt = nil
        local t = {}
        for k in pairs(DEF) do t[k] = P[k] end
        act("prefs", t)
      end
    end
  end)

  ---------------------------------------------------------------- 界面
  local gui = Instance.new("ScreenGui")
  gui.Name = "Settings"
  gui.ResetOnSpawn = false
  gui.IgnoreGuiInset = true
  gui.DisplayOrder = 30   -- 在机库（12）、观战（15）上面
  gui.Enabled = false
  gui.Parent = me:WaitForChild("PlayerGui")

  local function frame(parent, size, pos, col, tr)
    local f = Instance.new("Frame")
    f.Size, f.Position = size, pos or UD2()
    f.BackgroundColor3, f.BackgroundTransparency, f.BorderSizePixel = col or TH.C.PANEL, tr or 0, 0
    f.Parent = parent
    return f
  end
  local function text(parent, s, size, pos, ts, col, font, align)
    local t = Instance.new("TextLabel")
    t.BackgroundTransparency = 1
    t.Size, t.Position = size, pos or UD2()
    t.Text, t.TextSize, t.TextColor3 = s, ts or TH.S.body, col or TH.C.TEXT
    t.Font = font or TH.F.body
    t.TextXAlignment = align or Enum.TextXAlignment.Left
    t.TextTruncate = Enum.TextTruncate.AtEnd
    t.Parent = parent
    return t
  end
  local function btn(parent, s, size, pos, ts)
    local b = Instance.new("TextButton")
    b.Size, b.Position = size, pos or UD2()
    b.BackgroundColor3, b.BackgroundTransparency, b.BorderSizePixel = TH.C.RAISE, 0.15, 0
    b.AutoButtonColor = true
    b.Text, b.Font, b.TextSize, b.TextColor3 = s, TH.F.body, ts or TH.S.body, TH.C.TEXT
    b.Parent = parent
    TH.corner(b)
    TH.stroke(b)
    return b
  end

  -- 整屏压暗；内容按 1280 × 720 画，窗口大小、界面比例变了整体缩放
  local dim = frame(gui, UD2(1, 0, 1, 0), nil, TH.C.BG, 0.3)
  dim.Name = "Dim"
  dim.Active = true   -- 挡住后面机库的点击
  local root = frame(gui, UD2(1, 0, 1, 0), nil, nil, 1)
  root.Name = "Root"
  local sc = Instance.new("UIScale")
  sc.Parent = root
  local VW, VH = 1280, 720
  local openDrop, drag, binding
  local function closeDrop()
    if openDrop then openDrop:Destroy() openDrop = nil end
  end
  local function stopInput()
    closeDrop()
    drag = nil
    if binding then
      local pending = binding
      binding = nil
      pending.refresh()
    end
  end
  local function fit()
    local c = workspace.CurrentCamera
    local vp = c and c.ViewportSize or V2(1280, 720)
    -- 留足导航、滑块和关闭按钮的空间。触屏优先放大可点击的控件，长页向下滚动。
    local base = touch and math.min(vp.X / 1080, vp.Y / 500) or math.min(vp.X / 1280, vp.Y / 720)
    local s = math.min(math.clamp(base, 0.5, 2.2) * (G.uiScaleK or 1), vp.X / 1000, vp.Y / 456)
    if s <= 0 then return end
    closeDrop()
    sc.Scale = s
    root.Size = UD2(1 / s, 0, 1 / s, 0)
    VW, VH = vp.X / s, vp.Y / s
  end
  fit()
  table.insert(G.uiRefit, fit)
  do
    local c = workspace.CurrentCamera
    if c then c:GetPropertyChangedSignal("ViewportSize"):Connect(fit) end
  end

  -- 左上：「‹ 机库 | 游戏设置」；右上 ×；底下一道细线
  local back = Instance.new("TextButton")
  back.Name = "Back"
  back.BackgroundTransparency, back.AutoButtonColor = 1, false
  back.Size, back.Position = UD2(0, 70, 0, 22), UD2(0, 28, 0, 30)
  back.Text, back.Font, back.TextSize, back.TextColor3 = "< " .. L("机库", "Hangar"), TH.F.body, TH.S.body, TH.C.MUTE
  back.TextXAlignment = Enum.TextXAlignment.Left
  back.Parent = root
  text(root, "|", UD2(0, 10, 0, 22), UD2(0, 96, 0, 30), TH.S.body, TH.C.FAINT)
  local head = text(root, L("游戏设置", "Game settings"), UD2(0, 300, 0, 34), UD2(0, 112, 0, 24), TH.S.title, TH.C.TEXT, TH.F.bold)   -- 12-04：21 号中等粗细（原来 29 号最粗）
  head.Name = "Title"
  -- 和性能面板共用半秒采样，触屏上也能边调画质边看这一段的流畅程度。
  local frameTime = text(root, "", UD2(0, 360, 0, 32), UD2(1, -438, 0, 24), TH.S.body, TH.C.MUTE, TH.F.mono, Enum.TextXAlignment.Right)
  frameTime.Name = "FrameTime"
  function G.settingsFrameTime(fps, ms)
    if not gui.Enabled or not frameTime.Visible then return end
    frameTime.Text = string.format(L("%d FPS  ·  最慢一帧 %d ms", "%d FPS  ·  Slowest frame %d ms"), fps, ms)
  end
  local closeX = Instance.new("TextButton")
  closeX.Name = "Close"
  closeX.Size, closeX.Position = UD2(0, 34, 0, 34), UD2(1, -58, 0, 22)
  closeX.BackgroundTransparency, closeX.AutoButtonColor = 1, false
  closeX.Text, closeX.Font, closeX.TextSize, closeX.TextColor3 = "×", TH.F.body, 30, TH.C.TEXT
  closeX.Parent = root
  frame(root, UD2(1, -48, 0, 1), UD2(0, 24, 0, 66), TH.C.LINE, TH.A.line)

  -- 搜索框（顶上一整条）
  local search = Instance.new("TextBox")
  search.Name = "Search"
  search.Size, search.Position = UD2(1, -330, 0, 30), UD2(0, 300, 0, 80)
  search.BackgroundColor3, search.BackgroundTransparency, search.BorderSizePixel = TH.C.BG, 0.25, 0
  search.Font, search.TextSize, search.TextColor3 = TH.F.body, TH.S.body, TH.C.TEXT
  search.PlaceholderText = L("搜索设置……", "Search settings…")
  search.PlaceholderColor3 = TH.C.FAINT
  search.Text, search.ClearTextOnFocus = "", false
  search.TextXAlignment = Enum.TextXAlignment.Left
  search.Parent = root
  TH.corner(search)
  TH.stroke(search)
  do
    local pad = Instance.new("UIPadding")
    pad.PaddingLeft = UDim.new(0, 12)
    pad.Parent = search
  end

  -- 左边导航
  text(root, L("导航", "Navigation"), UD2(0, 236, 0, 22), UD2(0, 24, 0, 82), TH.S.sub, TH.C.TEXT, TH.F.bold, Enum.TextXAlignment.Center)
  local CATS = {
    { key = "main", zh = "主要参数", en = "Main" },
    { key = "ctl", zh = "操作设置", en = "Controls" },
    { key = "ground", zh = "陆战设置", en = "Ground battles" },
    { key = "air", zh = "空战设置", en = "Air battles" },
    { key = "heli", zh = "直升机按键", en = "Helicopter keys" },
    { key = "snd", zh = "声音", en = "Sound" },
    { key = "code", zh = "兑换码", en = "Redeem code" },
  }
  local navBtns = {}
  local cur = "main"
  local content = Instance.new("ScrollingFrame")
  content.Name = "Content"
  content.Size, content.Position = UD2(1, -330, 1, -200), UD2(0, 300, 0, 126)
  content.BackgroundTransparency, content.BorderSizePixel = 1, 0
  content.ClipsDescendants = true
  content.ScrollingDirection = Enum.ScrollingDirection.Y
  content.ScrollBarThickness, content.ScrollBarImageColor3 = 5, TH.C.MUTE
  content:GetPropertyChangedSignal("CanvasPosition"):Connect(closeDrop)
  content.Parent = root

  -- 设置项：分类、键、名字、说明、类型（drop 下拉 / slider 滑块 / check 勾选 / code 兑换码）、参数
  local function pct(v) return string.format("%d%%", math.floor(v * 100 + 0.5)) end
  local function mult(v) return string.format("%.2f×", v) end
  local function deg(v) return string.format("%d°", v) end
  local ITEMS = {
    { cat = "main", key = "lang", kind = "drop", zh = "语言（Language）", en = "Language",
      opts = (function()   -- 11-28 多语言：跟随系统 + Lang.LIST 的十种（每种用它自己的写法）
        local o = { { "", L("跟随系统", "System") } }
        for _, l in ipairs(G.Lang.LIST) do o[#o + 1] = { l.code, l.name } end
        return o
      end)(),
      note = L("多数界面重新进入游戏后才换", "Most screens switch after rejoining") },
    { cat = "main", key = "ui", kind = "drop", zh = "界面比例", en = "Interface scale",
      opts = { { 0.85, L("紧凑（85%）", "Compact (85%)") }, { 1, L("标准（100%）", "Standard (100%)") }, { 1.15, L("大（115%）", "Large (115%)") }, { 1.3, L("特大（130%）", "Extra large (130%)") } },
      note = L("机库、科技树、设置整体放大，字更清楚", "Scales the hangar, tech tree and settings") },
    { cat = "main", key = "gamma", kind = "slider", zh = "灰度校正", en = "Brightness", lo = -0.1, hi = 0.1, step = 0.01, fmt = function(v) return string.format("%+.2f", v) end },
    { cat = "main", key = "sand", kind = "slider", zh = "交战区沙色", en = "Battle-zone sand tone", lo = -50, hi = 20, step = 2,
      fmt = function(v) return string.format("%+d%%", v) end,
      note = L("调整交战区沙地的色调", "Adjusts the sand tone of the battle area") },
    { cat = "main", key = "gfx", kind = "drop", zh = "画质", en = "Graphics quality",
      opts = { { "auto", L("自动（按帧率调）", "Auto (follows frame rate)") }, { "low", L("低", "Low") }, { "mid", L("中", "Medium") }, { "high", L("高", "High") },
        { "ultra", L("极高", "Ultra") } },
      note = L("低：关阴影、景深、太阳光束，烟火粒子少一半，树和石头画得近；极高：画得更远、更细",
        "Low: no shadows, depth of field or sun rays, half the particles, shorter scenery range; Ultra: draws farther and finer") },
    { cat = "main", key = "view", kind = "drop", zh = "视距", en = "View distance",
      opts = { { "std", L("标准", "Standard") }, { "far", L("远", "Far") }, { "max", L("很远", "Very far") } },
      note = L("远处树林的绘制距离", "Draw distance of distant forests") },
    { cat = "ctl", key = "sens", kind = "slider", zh = "鼠标灵敏度", en = "Mouse sensitivity", lo = 0.25, hi = 2.5, step = 0.05, fmt = mult },
    { cat = "ctl", key = "sensAir", kind = "slider", zh = "开飞机的鼠标灵敏度", en = "Aircraft mouse sensitivity", lo = 0.25, hi = 2.5, step = 0.05, fmt = mult,
      note = L("鼠标瞄准时准星的移动速度", "Cursor speed in mouse aim") },
    { cat = "ctl", key = "sensVeh", kind = "slider", zh = "开车的鼠标灵敏度", en = "Vehicle mouse sensitivity", lo = 0.25, hi = 2.5, step = 0.05, fmt = mult,
      note = L("转动炮塔与环视的速度", "Turret traverse and look speed") },
    { cat = "ctl", key = "aim", kind = "slider", zh = "开镜灵敏度", en = "Aim sensitivity", lo = 0.25, hi = 2, step = 0.05, fmt = mult,
      note = L("瞄准镜、光电吊舱里再乘一次", "Extra factor in sights and pods") },
    { cat = "ctl", key = "invY", kind = "check", zh = "反转鼠标上下", en = "Invert mouse Y" },
    { cat = "ground", key = "fov", kind = "slider", zh = "第三人称视野（载具）", en = "Chase camera FOV (vehicles)", lo = 60, hi = 90, step = 1, fmt = deg },
    { cat = "ground", key = "shake", kind = "check", zh = "镜头晃动", en = "Camera shake", note = L("爆炸、开炮、路面颠簸", "Explosions, gunfire, rough ground") },
    { cat = "air", key = "fovAir", kind = "slider", zh = "第三人称视野（飞机、直升机）", en = "Chase camera FOV (aircraft)", lo = 60, hi = 90, step = 1, fmt = deg },
    { cat = "air", key = "airAim", kind = "drop", zh = "固定翼操纵", en = "Aircraft controls",
      opts = { { "mouse", L("鼠标瞄准", "Mouse aim") }, { "kb", L("键盘", "Keyboard") } },
      note = L("鼠标瞄准：飞机跟随准星；键盘：直接操纵", "Mouse aim: the aircraft follows the cursor; keyboard: direct control") },
    { cat = "air", key = "camRoll", kind = "drop", zh = "纯键盘时镜头跟着滚转", en = "Camera roll (keyboard)",
      opts = { { 0, L("不跟（地平线水平）", "None (level horizon)") }, { 0.3, L("跟三成", "30%") }, { 1, L("完全跟着机身", "Full") } },
      note = L("鼠标瞄准时地平线一直是平的", "With mouse aim the horizon always stays level") },
    { cat = "air", key = "autoGear", kind = "check", zh = "起飞后自动收起落架", en = "Auto-retract landing gear after takeoff" },
    { cat = "air", key = "autoLaser", kind = "check", zh = "发射前自动开启激光照射器", en = "Enable laser designator before launch" },
    { cat = "air", key = "akLaser", kind = "key", zh = "激光照射器（开 / 关）", en = "Toggle laser designator" },
    -- 直升机按键（点一下再按一个键改；Esc 取消；右下「恢复默认」恢复这一页）
    { cat = "heli", key = "hkHover", kind = "key", zh = "悬停（开 / 关）", en = "Hover (toggle)", note = L("短按切换；长按返回机库", "Tap to toggle; hold to return to hangar") },
    { cat = "heli", key = "hkUp", kind = "key", zh = "悬停时：上升", en = "Hover: climb" },
    { cat = "heli", key = "hkDown", kind = "key", zh = "悬停时：下降", en = "Hover: descend" },
    { cat = "heli", key = "hkFwd", kind = "key", zh = "悬停时：往前", en = "Hover: forward" },
    { cat = "heli", key = "hkBack", kind = "key", zh = "悬停时：往后", en = "Hover: back" },
    { cat = "heli", key = "hkColUp", kind = "key", zh = "平时：升（总距）", en = "Collective up" },
    { cat = "heli", key = "hkColDown", kind = "key", zh = "平时：降（总距）", en = "Collective down" },
    { cat = "heli", key = "hkRollL", kind = "key", zh = "往左滚 / 悬停时往左倾斜", en = "Roll left / hover: bank left" },
    { cat = "heli", key = "hkRollR", kind = "key", zh = "往右滚 / 悬停时往右倾斜", en = "Roll right / hover: bank right" },
    { cat = "heli", key = "hkYawL", kind = "key", zh = "机头往左", en = "Nose left" },
    { cat = "heli", key = "hkYawR", kind = "key", zh = "机头往右", en = "Nose right" },
    { cat = "snd", key = "vol", kind = "slider", zh = "总音量", en = "Master volume", lo = 0, hi = 1, step = 0.05, fmt = pct },
    { cat = "snd", key = "volEng", kind = "slider", zh = "发动机音量", en = "Engine volume", lo = 0, hi = 1, step = 0.05, fmt = pct },
    { cat = "snd", key = "volAmb", kind = "slider", zh = "环境音量", en = "Ambience volume", lo = 0, hi = 1, step = 0.05, fmt = pct },
    { cat = "snd", key = "volUi", kind = "slider", zh = "界面音量", en = "Interface volume", lo = 0, hi = 1, step = 0.05, fmt = pct },
    { cat = "snd", key = "voice", kind = "check", zh = "车组语音", en = "Crew voice", note = L("装填完毕、发现敌人、被击中……", "Loaded, enemy spotted, hit…") },
    { cat = "code", key = "code", kind = "code", zh = "兑换码", en = "Redeem code" },
  }

  local rows = {}   -- [key] = 刷新函数
  -- 所有滑块共用一对输入监听。第二根手指滑动或抬起时，第一根手指拖的滑块不跟着变。
  UIS.InputChanged:Connect(function(io)
    if drag and (io == drag.input or (drag.mouse and io.UserInputType == Enum.UserInputType.MouseMovement)) then
      drag.setFromX(io.Position.X)
    end
  end)
  UIS.InputEnded:Connect(function(io)
    if drag and (io == drag.input or (drag.mouse and io.UserInputType == Enum.UserInputType.MouseButton1)) then
      drag = nil
    end
  end)
  local LX, CX, CW = 282, 302, 350
  local rowH = touch and 38 or 28
  -- 一行：名字（靠右）、控件、说明（控件下面一行小字）
  local function rowBase(it)
    local r = frame(content, UD2(1, -10, 0, rowH + (it.note and 42 or 4)), nil, nil, 1)
    r.Name = "Row_" .. it.key
    text(r, L(it.zh, it.en), UD2(0, LX, 0, rowH), UD2(0, 0, 0, 2), TH.S.body, TH.C.TEXT, TH.F.body, Enum.TextXAlignment.Right)
    if it.note then
      local note = text(r, it.note, UD2(1, -CX, 0, 36), UD2(0, CX, 0, rowH + 5), TH.S.small, TH.C.MUTE)
      note.TextWrapped, note.TextYAlignment = true, Enum.TextYAlignment.Top
    end
    return r
  end
  local function buildRow(r, it)
    local key = it.key
    if it.kind == "slider" then
      local track = frame(r, UD2(0, CW - 70, 0, 4), UD2(0, CX, 0, rowH / 2), TH.C.RAISE, 0)
      track.Name = "Track_" .. key
      TH.corner(track)
      local fill = frame(track, UD2(0, 0, 1, 0), nil, TH.C.TEXT, 0)
      TH.corner(fill)
      local knob = frame(track, UD2(0, 10, 0, 18), UD2(0, 0, 0.5, -9), TH.C.TEXT, 0)
      TH.corner(knob)
      local val = text(r, "", UD2(0, 60, 0, rowH), UD2(0, CX + CW - 60, 0, 2), TH.S.body, TH.C.TEXT, TH.F.mono, Enum.TextXAlignment.Right)
      val.Name = "Val_" .. key
      local hit = Instance.new("TextButton")
      hit.Name = "Hit_" .. key
      hit.Text, hit.BackgroundTransparency, hit.AutoButtonColor = "", 1, false
      hit.Size, hit.Position = UD2(0, CW - 56, 0, rowH), UD2(0, CX - 7, 0, 2)
      hit.Parent = r
      local function refresh()
        local k = math.clamp((P[key] - it.lo) / (it.hi - it.lo), 0, 1)
        fill.Size = UD2(k, 0, 1, 0)
        knob.Position = UD2(k, -5, 0.5, -9)
        val.Text = it.fmt(P[key])
      end
      local function setFromX(x)
        local ap, as = track.AbsolutePosition, track.AbsoluteSize
        if as.X <= 1 then return end
        local k = math.clamp((x - ap.X) / as.X, 0, 1)
        local v = it.lo + (it.hi - it.lo) * k
        v = math.floor(v / it.step + 0.5) * it.step
        if math.abs(v - P[key]) > 1e-9 then
          P[key] = v
          refresh()
          changed(key)
        end
      end
      hit.InputBegan:Connect(function(io)
        local mouse = io.UserInputType == Enum.UserInputType.MouseButton1
        if drag or not (mouse or io.UserInputType == Enum.UserInputType.Touch) then return end
        stopInput()
        drag = { input = io, mouse = mouse, setFromX = setFromX }
        setFromX(io.Position.X)
      end)
      return refresh
    elseif it.kind == "check" then
      local b = Instance.new("TextButton")
      b.Name = "Check_" .. key
      b.Size, b.Position = UD2(0, 120, 0, rowH), UD2(0, CX, 0, 2)
      b.BackgroundTransparency, b.AutoButtonColor, b.Text = 1, false, ""
      b.Parent = r
      local box = frame(b, UD2(0, 20, 0, 20), UD2(0, 0, 0.5, -10), TH.C.BG, 0.2)
      TH.corner(box)
      TH.stroke(box, true)
      local tick = frame(box, UD2(0, 10, 0, 10), UD2(0.5, -5, 0.5, -5), TH.C.BG, 0)   -- 勾上：白框里一个小实心方块
      local word = text(b, "", UD2(0, 80, 0, rowH), UD2(0, 30, 0, 0), TH.S.body, TH.C.TEXT)
      b.MouseButton1Click:Connect(function()
        stopInput()
        P[key] = not P[key]
        rows[key]()
        changed(key)
      end)
      return function()
        local on = P[key] == true
        box.BackgroundColor3, box.BackgroundTransparency = on and TH.C.TEXT or TH.C.BG, on and 0 or 0.2
        tick.Visible = on
        word.Text = on and L("是", "On") or L("否", "Off")
      end
    elseif it.kind == "drop" then
      local b = btn(r, "", UD2(0, CW, 0, rowH), UD2(0, CX, 0, 2), TH.S.body)
      b.Name = "Drop_" .. key
      b.TextXAlignment = Enum.TextXAlignment.Left
      local pad = Instance.new("UIPadding")
      pad.PaddingLeft = UDim.new(0, 10)
      pad.Parent = b
      text(b, "▼", UD2(0, 20, 1, 0), UD2(1, -26, 0, 0), 9, TH.C.MUTE, TH.F.body, Enum.TextXAlignment.Center)
      local function label()
        for _, o in ipairs(it.opts) do if o[1] == P[key] then return o[2] end end
        return tostring(it.opts[1][2])
      end
      b.MouseButton1Click:Connect(function()
        local same = openDrop and openDrop:GetAttribute("Key") == key
        stopInput()
        if same then return end
        local optH = math.min(rowH, math.floor((VH - 24) / #it.opts) - 2)
        local h = #it.opts * (optH + 2) + 6
        local x = math.clamp(b.AbsolutePosition.X / sc.Scale, 8, VW - CW - 8)
        local y = (b.AbsolutePosition.Y + b.AbsoluteSize.Y) / sc.Scale + 2
        if y + h > VH - 8 then y = b.AbsolutePosition.Y / sc.Scale - h - 2 end
        local list = frame(root, UD2(0, CW, 0, h), UD2(0, x, 0, math.clamp(y, 8, VH - h - 8)), TH.C.PANEL, 0.02)
        list:SetAttribute("Key", key)
        list.Name = "DropList"
        list.ZIndex = 20
        TH.corner(list)
        TH.stroke(list, true)
        for i, o in ipairs(it.opts) do
          local ob = Instance.new("TextButton")
          ob.Name = "Opt_" .. i
          ob.Size, ob.Position = UD2(1, -6, 0, optH), UD2(0, 3, 0, 3 + (i - 1) * (optH + 2))
          ob.BackgroundColor3, ob.BackgroundTransparency, ob.BorderSizePixel = TH.C.TEXT, (o[1] == P[key]) and 0 or 1, 0
          ob.Text, ob.Font, ob.TextSize = "  " .. o[2], TH.F.body, TH.S.body
          ob.TextColor3 = (o[1] == P[key]) and TH.C.BG or TH.C.TEXT
          ob.TextXAlignment = Enum.TextXAlignment.Left
          ob.ZIndex = 21
          ob.Parent = list
          TH.corner(ob)
          ob.MouseButton1Click:Connect(function()
            P[key] = o[1]
            closeDrop()
            rows[key]()
            changed(key)
          end)
        end
        openDrop = list
      end)
      return function() b.Text = label() end
    elseif it.kind == "key" then   -- 改键：点一下按钮写「按一个键……」，下一个按下的键盘键就是它；Esc 取消
      local b = btn(r, "", UD2(0, 150, 0, rowH), UD2(0, CX, 0, 2), TH.S.body)
      b.Name = "Key_" .. key
      b.Font = TH.F.mono
      local function keyName(n)
        local NICE = { LeftShift = "Shift", RightShift = "R-Shift", LeftControl = "Ctrl", RightControl = "R-Ctrl", LeftAlt = "Alt", Space = L("空格", "Space"),
          Semicolon = ";", Quote = "'", Comma = ",", Period = ".", LeftBracket = "[", RightBracket = "]", Equals = "=", Minus = "-" }
        return NICE[n] or n
      end
      local function refresh()
        if binding and binding.key == key then
          b.Text = L("按一个键……", "Press a key…")
          b.TextColor3 = TH.C.WARN
        else
          b.Text = keyName(P[key])
          b.TextColor3 = TH.C.TEXT
        end
      end
      b.MouseButton1Click:Connect(function()
        stopInput()
        binding = { key = key, refresh = refresh }
        refresh()
      end)
      G.settingsKeyBtn = G.settingsKeyBtn or {}
      G.settingsKeyBtn[key] = b   -- 测试用
      return refresh
    elseif it.kind == "code" then
      r.Size = UD2(1, 0, 0, 120)
      local box = Instance.new("TextBox")
      box.Name = "CodeBox"
      box.Size, box.Position = UD2(0, CW - 110, 0, 32), UD2(0, CX, 0, 0)
      box.BackgroundColor3, box.BackgroundTransparency, box.BorderSizePixel = TH.C.BG, 0.1, 0
      box.Font, box.TextSize, box.TextColor3 = TH.F.mono, TH.S.sub, TH.C.TEXT
      box.PlaceholderText = L("输入兑换码", "Enter code")
      box.PlaceholderColor3 = TH.C.FAINT
      box.Text, box.ClearTextOnFocus = "", false
      box.TextXAlignment = Enum.TextXAlignment.Left
      box.Parent = r
      TH.corner(box)
      TH.stroke(box, true)
      local pad = Instance.new("UIPadding")
      pad.PaddingLeft = UDim.new(0, 10)
      pad.Parent = box
      local go = TH.button(r, L("兑换", "Redeem"), UD2(0, 100, 0, 32), UD2(0, CX + CW - 100, 0, 0))
      go.Name = "RedeemBtn"
      local res = text(r, "", UD2(1, -CX, 0, 20), UD2(0, CX, 0, 40), TH.S.body, TH.C.MUTE, TH.F.bold)
      res.Name = "RedeemRes"
      local n = text(r, L("在此输入兑换码（不区分大小写）", "Enter a redeem code here (not case-sensitive)"),
        UD2(1, -CX, 0, 34), UD2(0, CX, 0, 64), TH.S.small, TH.C.MUTE)
      n.TextWrapped, n.TextTruncate, n.TextYAlignment = true, Enum.TextTruncate.None, Enum.TextYAlignment.Top
      local function send()
        local c = box.Text
        if c == nil or string.gsub(c, "%s", "") == "" then
          res.Text, res.TextColor3 = L("先输入兑换码", "Enter a code first"), TH.C.WARN
          return
        end
        res.Text, res.TextColor3 = L("兑换中……", "Redeeming…"), TH.C.MUTE
        act("redeem", c)
      end
      go.MouseButton1Click:Connect(send)
      box.FocusLost:Connect(function(enter) if enter then send() end end)
      me:GetAttributeChangedSignal("Redeem"):Connect(function()
        local s = me:GetAttribute("Redeem")
        if type(s) ~= "string" then return end
        local st, n2 = string.match(s, "^(%a+)|(%d+)|")
        n2 = tonumber(n2) or 0
        if st == "ok" then
          res.Text, res.TextColor3 = L("兑换成功：解锁了 " .. n2 .. " 辆载具，去科技树里看", "Redeemed: " .. n2 .. " vehicles unlocked — check the tech tree"), TH.C.GOOD
          box.Text = ""
        elseif st == "none" then
          res.Text, res.TextColor3 = L("这个兑换码的东西你都已经有了", "You already have everything from this code"), TH.C.MUTE
        elseif st == "wait" then
          res.Text, res.TextColor3 = L("太快了，等两秒再试", "Too fast — wait two seconds"), TH.C.WARN
        else
          res.Text, res.TextColor3 = L("兑换码不对", "Invalid code"), TH.C.BAD
        end
      end)
      G.settingsRedeemBox = box   -- 测试用
      return function() end
    end
    return function() end
  end

  -- 搜索、切分类都复用同一批控件。保留用户编辑状态，也避免每次输入都给 UIS 多挂一批监听。
  for _, it in ipairs(ITEMS) do
    it.row = rowBase(it)
    rows[it.key] = buildRow(it.row, it)
  end
  local empty = text(content, L("没有找到", "No matches"), UD2(1, 0, 0, 24), UD2(), TH.S.body, TH.C.MUTE, TH.F.body, Enum.TextXAlignment.Center)
  local function showCat(k)
    stopInput()
    cur = k
    local q = string.lower(search.Text or "")
    for kk, x in pairs(navBtns) do
      local on = kk == k and q == ""
      x.b.BackgroundTransparency = on and 0.75 or 1
      x.bar.Visible = on
      x.t.TextColor3 = on and TH.C.TEXT or TH.C.MUTE
      x.t.Font = on and TH.F.bold or TH.F.body
    end
    local y = 0
    frameTime.Visible = false
    for _, it in ipairs(ITEMS) do
      local visible = it.cat == k
      if q ~= "" then
        local names = it.zh .. " " .. it.en .. " " .. L(it.zh, it.en)
        visible = string.find(string.lower(names), q, 1, true) ~= nil
      end
      it.row.Visible = visible
      if visible then
        if it.key == "gfx" then frameTime.Visible = true end
        it.row.Position = UD2(0, 0, 0, y)
        y += it.row.Size.Y.Offset + 8
      end
    end
    empty.Visible = y == 0
    content.CanvasSize = UD2(0, 0, 0, y)
    content.CanvasPosition = V2(0, 0)
  end
  for i, c in ipairs(CATS) do
    local b = Instance.new("TextButton")
    b.Name = "Nav_" .. c.key
    local navH = touch and 38 or 32
    b.Size, b.Position = UD2(0, 236, 0, navH), UD2(0, 24, 0, 116 + (i - 1) * (navH + 2))
    b.BackgroundColor3, b.BackgroundTransparency, b.BorderSizePixel = TH.C.RAISE, 1, 0
    b.AutoButtonColor, b.Text = false, ""
    b.Parent = root
    TH.corner(b)
    local bar = frame(b, UD2(0, 2, 1, -8), UD2(0, 0, 0, 4), TH.C.TEXT, 0)
    local t = text(b, L(c.zh, c.en), UD2(1, -24, 1, 0), UD2(0, 16, 0, 0), TH.S.body, TH.C.MUTE)
    navBtns[c.key] = { b = b, bar = bar, t = t }
    b.MouseButton1Click:Connect(function()
      if search.Text ~= "" then search.Text = "" end
      showCat(c.key)
    end)
  end
  search:GetPropertyChangedSignal("Text"):Connect(function() showCat(cur) end)

  -- 右下：恢复默认（这一类的）、关闭（主按钮）
  local reset = btn(root, L("恢复默认", "Reset to default"), UD2(0, 150, 0, 36), UD2(1, -24 - 150 - 12 - 150, 1, -58))
  reset.Name = "Reset"
  local done = TH.button(root, L("关闭", "Close"), UD2(0, 150, 0, 36), UD2(1, -24 - 150, 1, -58), true)
  done.Name = "Done"
  reset.MouseButton1Click:Connect(function()
    stopInput()
    local any = false
    for _, it in ipairs(ITEMS) do
      if it.row.Visible and DEF[it.key] ~= nil and P[it.key] ~= DEF[it.key] then
        P[it.key] = DEF[it.key]
        any = true
      end
    end
    for _, f in pairs(rows) do f() end
    if any then changed() end
  end)

  -- 开着设置时机库的界面先藏起来（同截图：背后只有模糊的 3D 机库），关了放回来
  local hid = {}
  local function hideOthers(on)
    if on then
      table.clear(hid)
      local pg = me:FindFirstChild("PlayerGui")
      for _, n in ipairs({ "TechHangar", "WtCam" }) do
        local g = pg and pg:FindFirstChild(n)
        if g and g:IsA("ScreenGui") and g.Enabled then g.Enabled = false table.insert(hid, g) end
      end
    else
      for _, g in ipairs(hid) do g.Enabled = true end
      table.clear(hid)
    end
  end
  -- 12-18 用户「聊天框的位置会挡住我输入兑换码的那个位置」：Roblox 自带的聊天窗、输入条是 CoreGui——画在所有界面上面、也吃点击，
  --   盖在设置页左边导航（「兑换码」那一格）、搜索框上，窗口小的时候连兑换码输入框也盖住。开着设置时收起来，关了照原样放回
  --   （原来就关着的不动：车内视角 Interior.lua 会把 CoreGui 整个关掉）
  local chatWas = nil
  local function chatHide(on)
    local TCS = nil
    pcall(function() TCS = game:GetService("TextChatService") end)
    local cw, ci = nil, nil
    pcall(function()
      cw = TCS and TCS:FindFirstChildOfClass("ChatWindowConfiguration")
      ci = TCS and TCS:FindFirstChildOfClass("ChatInputBarConfiguration")
    end)
    if on then
      if chatWas then return end
      chatWas = {}
      pcall(function() if cw and cw.Enabled then cw.Enabled = false chatWas.cw = cw end end)
      pcall(function() if ci and ci.Enabled then ci.Enabled = false chatWas.ci = ci end end)
      pcall(function()
        local SG = game:GetService("StarterGui")
        if SG:GetCoreGuiEnabled(Enum.CoreGuiType.Chat) then
          SG:SetCoreGuiEnabled(Enum.CoreGuiType.Chat, false)
          chatWas.core = true
        end
      end)
    elseif chatWas then
      local w = chatWas
      chatWas = nil
      pcall(function() if w.cw then w.cw.Enabled = true end end)
      pcall(function() if w.ci then w.ci.Enabled = true end end)
      pcall(function() if w.core then game:GetService("StarterGui"):SetCoreGuiEnabled(Enum.CoreGuiType.Chat, true) end end)
    end
  end
  local function close()
    if gui.Enabled then hideOthers(false) end
    chatHide(false)
    gui.Enabled = false
    blurTo(false)
    stopInput()
    if sendAt then sendAt = os.clock() end   -- 关的时候马上发（不用等 0.4 秒）
  end
  closeX.MouseButton1Click:Connect(close)
  back.MouseButton1Click:Connect(close)
  done.MouseButton1Click:Connect(close)
  UIS.InputBegan:Connect(function(io, gp)
    if binding and io.UserInputType == Enum.UserInputType.Keyboard then
      local key = binding.key
      if not gp and io.KeyCode ~= Enum.KeyCode.Escape and io.KeyCode ~= Enum.KeyCode.Unknown then
        P[key] = io.KeyCode.Name
        changed(key)
      end
      stopInput()
      return
    end
    if gp then return end
    if gui.Enabled and io.KeyCode == Enum.KeyCode.Escape then close()
    elseif io.KeyCode == Enum.KeyCode.F10 then   -- 打仗的时候也能开（机库顶栏的齿轮是另一个入口）
      if gui.Enabled then close() elseif G.openSettings then G.openSettings() end
    end
  end)

  -- tab：兼容老入口（"ctl" / "gfx" / "snd" / "code"）
  local ALIAS = { gfx = "main", ctl = "ctl", snd = "snd", code = "code", main = "main", ground = "ground", air = "air" }
  function G.openSettings(tab)
    -- 打开时已有属性监听同步，不再读一遍旧的服务器回显覆盖刚刚改动、正在发送的值。
    frameTime.Text = ""
    for _, f in pairs(rows) do f() end
    search.Text = ""
    showCat(ALIAS[tab or ""] or cur)
    fit()
    if not gui.Enabled then hideOthers(true) end
    chatHide(true)
    gui.Enabled = true
    blurTo(true)
  end
  G.closeSettings = close
  function G.settingsShown() return gui.Enabled end
  G.settingsGui = gui   -- 测试用
  me:GetAttributeChangedSignal("Prefs"):Connect(function()
    if sendAt then return end   -- 自己刚改的还没发出去：别被服务器回来的旧值盖掉
    readPrefs()
    for _, f in pairs(rows) do f() end
  end)
  showCat("main")
end

return Settings

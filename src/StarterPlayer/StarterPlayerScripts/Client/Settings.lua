--!optimize 2
-- 全面大战场（客户端）——游戏设置（用户 11-25「设置一个兑换码 在设置里」「那个设置界面不好看 重做」，又发了截图「设置界面要能这样」）
--   整屏一页（机库顶栏的齿轮打开，打仗时按 F10）：版式见下面「界面」；外观照 docs/style.md。分类和项：
--   · 画面与界面：语言（部分界面重新进入游戏后才换）、界面比例（机库、设置整体放大，字更清楚）、亮度、画质、视距、交战区沙色
--   · 鼠标：基础灵敏度、地面载具 / 飞机 / 瞄准镜各再乘一档、反转上下——G.mouseDelta(开镜) 给 Drive / Fly / Gunner / Sail 用
--   · 陆战：第三人称视野（G.fov3）、镜头晃动（G.noShake）；空战：操纵方式、第三人称视野（G.fov3Air）……；直升机按键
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
  local DEF = { sens = 1, aim = 1, invY = false, fov = 70, fovAir = 70, shake = true, vol = 1, volEng = 1, volUi = 1, volAmb = 1, voice = true, ui = 1, gamma = 0, lang = "",
    airAim = "mouse", camRoll = 0, autoGear = true, sensAir = 1, sensVeh = 1, pv = 4, gfx = "auto", view = "far", sand = -20,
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
    -- 只管沙漠图（阿哈加尔）：别的图上 Sand 不是一地的沙（赤桥雪谷：土路、砾石滩，颜色照地表图定的，不能照默认的 −20 再压深）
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
    local RESET = { airAim = 4, sand = 3 }   -- airAim 4：12-06 默认改回战雷鼠标瞄准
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
  -- 12-27 重做（用户「你现在开始优化这个游戏的整套ui 增强代入感」）：不透明的一整页，部件都是 UiKit（G.Kit）那一套——
  --   顶上一条钢板（返回、标题、搜索、关闭），左边一列带图标的分类，中间一行一项，右边一块说明（鼠标放到哪一项就写哪一项；
  --   画质那项下面有每半秒最慢一帧的柱子，亮度那项下面有灰阶），底下「恢复本页默认」「完成」。
  --   拖亮度、沙色、视野的滑块时整页让开，只留那一行，直接看着画面调
  local K = G.Kit
  local gui = Instance.new("ScreenGui")
  gui.Name = "Settings"
  gui.ResetOnSpawn = false
  gui.IgnoreGuiInset = true
  gui.DisplayOrder = 30   -- 在机库（12）、观战（15）上面
  gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
  gui.Enabled = false
  gui.Parent = me:WaitForChild("PlayerGui")
  local Rt, Ct = Enum.TextXAlignment.Right, Enum.TextXAlignment.Center

  local function frame(parent, size, pos, col, tr, name)
    local f = Instance.new("Frame")
    f.Size, f.Position = size, pos or UD2()
    f.BackgroundColor3, f.BackgroundTransparency, f.BorderSizePixel = col or TH.C.PANEL, tr or 0, 0
    if name then f.Name = name end
    f.Parent = parent
    return f
  end
  local dim = frame(gui, UD2(1, 0, 1, 0), nil, TH.C.BG, 0, "Dim")
  dim.Active = true   -- 挡住后面机库的点击
  K.pageBack(dim)
  local root = frame(gui, UD2(1, 0, 1, 0), nil, nil, 1, "Root")
  local sc = Instance.new("UIScale")
  sc.Parent = root
  local VW, VH = 1280, 720
  local openDrop, binding
  local stops = {}   -- 每个滑块自己的「停下」
  local function closeDrop()
    if openDrop then openDrop:Destroy() openDrop = nil end
  end
  local peek   -- 下面定义
  local function stopInput()
    closeDrop()
    for _, f in ipairs(stops) do f() end
    if peek then peek(nil) end
    if binding then
      local pending = binding
      binding = nil
      pending.refresh()
    end
  end

  -- 顶上一条
  local TOP, FOOT, NAVW = 56, 58, 212
  local head = frame(root, UD2(1, 0, 0, TOP), nil, TH.C.PANEL, 0, "Head")
  K.skin(head, "bar", { r = 0, edge = false })
  K.line(head, UD2(1, 0, 0, 1), UD2(0, 0, 1, -1), 0.6, nil, 2, true)
  local back = K.button(head, { name = "Back", kind = "tab", icon = "back", iconSize = 14, text = L("返回", "Back"), size = UD2(0, 92, 0, 34), pos = UD2(0, 16, 0.5, -17) })
  K.line(head, UD2(0, 1, 0, 26), UD2(0, 118, 0.5, -13), 0.8)
  local hi = K.icon(head, "settings", 20, TH.C.WARN, true, 2)
  hi.AnchorPoint, hi.Position = V2(0, 0.5), UD2(0, 134, 0.5, 0)
  local title = K.text(head, L("设置", "Settings"), TH.S.title, TH.C.TEXT, UD2(0, 200, 1, 0), UD2(0, 164, 0, 0))
  title.Name = "Title"
  local closeX = K.closeBtn(head, nil, "Close", UD2(1, -20, 0.5, 0))
  local sbox = frame(head, UD2(0, 280, 0, 32), UD2(1, -72 - 280, 0.5, -16), TH.C.BG, 0, "SearchBox")
  K.skin(sbox, "well")
  local si = K.icon(sbox, "search", 14, TH.C.FAINT, false, 2)
  si.AnchorPoint, si.Position = V2(0, 0.5), UD2(0, 10, 0.5, 0)
  local search = Instance.new("TextBox")
  search.Name = "Search"
  search.Size, search.Position = UD2(1, -42, 1, 0), UD2(0, 34, 0, 0)
  search.BackgroundTransparency, search.BorderSizePixel = 1, 0
  search.Font, search.TextSize, search.TextColor3 = TH.F.body, TH.S.small, TH.C.TEXT
  search.PlaceholderText = L("搜索", "Search")
  search.PlaceholderColor3 = TH.C.FAINT
  search.Text, search.ClearTextOnFocus = "", false
  search.TextXAlignment = Enum.TextXAlignment.Left
  search.ZIndex = 2
  search.Parent = sbox

  -- 左边：分类
  local nav = frame(root, UD2(0, NAVW, 1, -(TOP + FOOT)), UD2(0, 0, 0, TOP), TH.C.PANEL, 0, "Nav")
  K.skin(nav, "panel", { r = 0, edge = false, col = Color3.fromRGB(38, 41, 43) })
  K.line(nav, UD2(0, 1, 1, 0), UD2(1, -1, 0, 0), 0.8, nil, 2, true)
  local CATS = {
    { key = "main", zh = "画面与界面", en = "Display", icon = "screen" },
    { key = "ctl", zh = "鼠标", en = "Mouse", icon = "mouse" },
    { key = "ground", zh = "陆战", en = "Ground battles", glyph = "mt" },
    { key = "air", zh = "空战", en = "Air battles", glyph = "fighter" },
    { key = "heli", zh = "直升机按键", en = "Helicopter keys", glyph = "heli" },
    { key = "snd", zh = "声音", en = "Sound", icon = "sound" },
    { key = "code", zh = "兑换码", en = "Redeem code", icon = "code" },
  }
  local navBtns = {}
  local cur = "main"

  -- 右边：说明
  local INFW = 304
  local info = frame(root, UD2(0, INFW, 0, 300), UD2(), TH.C.PANEL, 1, "Info")
  K.back(info, "panel", { spread = 16 })
  local inT = K.text(info, "", TH.S.sub, TH.C.TEXT, UD2(1, -32, 0, 24), UD2(0, 16, 0, 14))
  inT.Name = "InfoTitle"
  local inV = K.text(info, "", TH.S.small, TH.C.WARN, UD2(1, -32, 0, 18), UD2(0, 16, 0, 40))
  inV.Name = "InfoValue"
  local inN = K.text(info, "", TH.S.small, TH.C.MUTE, UD2(1, -32, 0, 76), UD2(0, 16, 0, 64))
  inN.Name = "InfoNote"
  inN.TextWrapped, inN.TextYAlignment, inN.TextTruncate = true, Enum.TextYAlignment.Top, Enum.TextTruncate.None
  local inD = K.text(info, "", TH.S.small, TH.C.FAINT, UD2(1, -32, 0, 18), UD2(0, 16, 1, -30))
  inD.Name = "InfoDefault"
  -- 帧率：现在多少帧 + 最近 40 个半秒里最慢的一帧各多长（性能面板的采样，Perf.lua）
  local fps = frame(info, UD2(1, -32, 0, 112), UD2(0, 16, 0, 146), nil, 1, "Fps")
  local frameTime = K.text(fps, "", TH.S.title, TH.C.TEXT, UD2(0.5, 0, 0, 24), UD2(), nil, "num")
  frameTime.Name = "FrameTime"
  local frameWorst = K.text(fps, "", TH.S.small, TH.C.MUTE, UD2(0.6, 0, 0, 24), UD2(0.4, 0, 0, 0), Rt)
  frameWorst.Name = "FrameWorst"
  local graph = frame(fps, UD2(1, 0, 0, 78), UD2(0, 0, 0, 32), TH.C.BG, 0, "Graph")
  K.skin(graph, "well")
  for i = 1, 2 do K.line(graph, UD2(1, -2, 0, 1), UD2(0, 1, 1, -math.floor(74 * i / 3)), 0.9, nil, 1, true) end   -- 三等分：16.7、33.3、50 毫秒
  local BARS, bars, hist = 40, {}, {}
  for i = 1, BARS do
    local b = frame(graph, UD2(1 / BARS, -2, 0, 0), UD2((i - 1) / BARS, 2, 1, -2), TH.C.NEUTRAL, 0.25, "B" .. i)
    b.AnchorPoint = V2(0, 1)
    b.ZIndex = 2
    bars[i] = b
  end
  function G.settingsFrameTime(n, ms)
    if not gui.Enabled then return end
    table.insert(hist, ms)
    if #hist > BARS then table.remove(hist, 1) end
    if not fps.Visible then return end
    frameTime.Text = string.format("%d FPS", n)
    frameWorst.Text = string.format(L("最慢一帧 %d 毫秒", "Slowest frame %d ms"), ms)
    for i = 1, BARS do
      local v = hist[#hist - BARS + i]
      bars[i].Size = UD2(1 / BARS, -2, 0, v and math.floor(math.clamp(v / 50, 0.02, 1) * 74) or 0)
      bars[i].BackgroundColor3 = (v and v > 33.5) and TH.C.WARN or TH.C.NEUTRAL
    end
  end
  -- 亮度：十一格灰阶（照这一档的亮度、对比算过的），最暗的两格刚好分得开就合适
  local gray = frame(info, UD2(1, -32, 0, 64), UD2(0, 16, 0, 146), TH.C.BG, 0, "Gray")
  K.skin(gray, "well")
  local steps = {}
  for i = 1, 11 do steps[i] = frame(gray, UD2(1 / 11, 0, 1, -2), UD2((i - 1) / 11, 0, 0, 1), nil, 0, "G" .. i) steps[i].ZIndex = 2 end
  local function paintGray()
    local br, ct = P.gamma, math.abs(P.gamma) * 0.4
    for i = 1, 11 do
      local v = math.clamp((((i - 1) / 10) ^ 1.6 - 0.5) * (1 + ct) + 0.5 + br, 0, 1)
      steps[i].BackgroundColor3 = Color3.new(v, v, v)
    end
  end

  -- 中间：一行一项
  local content = Instance.new("ScrollingFrame")
  content.Name = "Content"
  content.BackgroundTransparency, content.BorderSizePixel = 1, 0
  content.ClipsDescendants = true
  content.ScrollingDirection = Enum.ScrollingDirection.Y
  content.ScrollBarThickness, content.ScrollBarImageColor3, content.ScrollBarImageTransparency = 5, TH.C.MUTE, 0.35
  content:GetPropertyChangedSignal("CanvasPosition"):Connect(closeDrop)
  content.Parent = root
  -- 底下一条
  local foot = frame(root, UD2(1, 0, 0, FOOT), UD2(0, 0, 1, -FOOT), TH.C.PANEL, 0, "Foot")
  K.skin(foot, "bar", { r = 0, edge = false })
  local footTop = K.line(foot, UD2(1, 0, 0, 1), UD2(), 0.75, nil, 2, true)
  local _ = footTop

  local function fit()
    local c = workspace.CurrentCamera
    local vp = c and c.ViewportSize or V2(1280, 720)
    -- 窗口矮了不跟着缩字（最小 0.82 倍），长页向下滚动；界面比例再乘一次
    local base = touch and math.min(vp.X / 1080, vp.Y / 500) or math.min(vp.X / 1280, vp.Y / 720)
    local s = math.min(math.clamp(base, 0.82, 2.2) * (G.uiScaleK or 1), vp.X / 960, vp.Y / 430)
    if s <= 0 then return end
    closeDrop()
    sc.Scale = s
    root.Size = UD2(1 / s, 0, 1 / s, 0)
    VW, VH = vp.X / s, vp.Y / s
    local x0 = NAVW + 24
    local wide = VW >= 1040
    local infw = wide and INFW or 0
    local cw = math.min(VW - x0 - 24 - (wide and (infw + 24) or 0), 1040)
    content.Position, content.Size = UD2(0, x0, 0, TOP + 16), UD2(0, cw, 0, VH - TOP - FOOT - 32)
    info.Visible = wide
    info.Position, info.Size = UD2(0, x0 + cw + 24, 0, TOP + 20), UD2(0, infw, 0, math.min(VH - TOP - FOOT - 40, 312))
  end
  table.insert(G.uiRefit, fit)
  do
    local c = workspace.CurrentCamera
    if c then c:GetPropertyChangedSignal("ViewportSize"):Connect(fit) end
  end

  -- 设置项：分类、组、键、名字、说明、类型（drop 下拉 / slider 滑块 / check 开关 / key 改键 / code 兑换码）、参数；peek = 拖的时候整页让开
  --   下拉选项 { 值, 名字, 选中时的说明 }
  local function pct(v) return string.format("%d%%", math.floor(v * 100 + 0.5)) end
  local function mult(v) return string.format("%.2f×", v) end
  local function deg(v) return string.format("%d°", v) end
  local KEYNOTE = L("单击后按下新的按键，Esc 取消", "Click, then press the new key. Esc cancels")
  local ITEMS = {
    { cat = "main", grp = { "界面", "Interface" }, key = "lang", kind = "drop", zh = "语言", en = "Language",
      opts = (function()   -- 11-28 多语言：跟随系统 + Lang.LIST 的十种（每种用它自己的写法）
        local o = { { "", L("跟随系统", "System") } }
        for _, l in ipairs(G.Lang.LIST) do o[#o + 1] = { l.code, l.name } end
        return o
      end)(),
      note = L("部分界面在重新进入游戏后更新", "Some screens update after rejoining") },
    { cat = "main", key = "ui", kind = "drop", zh = "界面比例", en = "Interface scale",
      opts = { { 0.85, L("紧凑", "Compact") }, { 1, L("标准", "Standard") }, { 1.15, L("大", "Large") }, { 1.3, L("特大", "Extra large") } },
      note = L("机库、科技树和设置整体缩放", "Scales the hangar, tech tree and settings") },
    { cat = "main", key = "gamma", kind = "slider", peek = true, zh = "亮度", en = "Brightness", lo = -0.1, hi = 0.1, step = 0.01, fmt = function(v) return string.format("%+.2f", v) end,
      note = L("最暗的两格刚好能分开时最合适", "Best when the two darkest steps can just be told apart") },
    { cat = "main", grp = { "画面", "Graphics" }, key = "gfx", kind = "drop", zh = "画质", en = "Graphics quality",
      opts = { { "auto", L("自动", "Auto"), L("按帧率自动调整", "Adjusts to the frame rate") },
        { "low", L("低", "Low"), L("关闭阴影、景深和太阳光束，烟火粒子减半，树和石头绘制更近", "No shadows, depth of field or sun rays, half the particles, shorter scenery range") },
        { "mid", L("中", "Medium"), L("粒子和绘制距离减少两成", "Particles and draw distance reduced by a fifth") },
        { "high", L("高", "High"), L("完整的粒子和绘制距离", "Full particles and draw distance") },
        { "ultra", L("极高", "Ultra"), L("绘制更远，细节更多", "Draws farther with more detail") } } },
    { cat = "main", key = "view", kind = "drop", zh = "视距", en = "View distance",
      opts = { { "std", L("标准", "Standard") }, { "far", L("远", "Far") }, { "max", L("很远", "Very far") } },
      note = L("远处树林的绘制距离", "Draw distance of distant forests") },
    { cat = "main", key = "sand", kind = "slider", peek = true, zh = "交战区沙色", en = "Battle-zone sand tone", lo = -50, hi = 20, step = 2,
      fmt = function(v) return string.format("%+d%%", v) end,
      note = L("交战区沙地的颜色，向左更深，向右更浅", "Colour of the battle-zone sand. Left is darker, right is lighter") },
    { cat = "ctl", grp = { "灵敏度", "Sensitivity" }, key = "sens", kind = "slider", zh = "鼠标灵敏度", en = "Mouse sensitivity", lo = 0.25, hi = 2.5, step = 0.05, fmt = mult,
      note = L("所有鼠标操作的基础速度", "Base speed of all mouse input") },
    { cat = "ctl", key = "sensVeh", kind = "slider", zh = "地面载具", en = "Ground vehicles", lo = 0.25, hi = 2.5, step = 0.05, fmt = mult,
      note = L("转动炮塔和环视的速度，乘在基础速度上", "Turret traverse and look speed, multiplied by the base speed") },
    { cat = "ctl", key = "sensAir", kind = "slider", zh = "飞机", en = "Aircraft", lo = 0.25, hi = 2.5, step = 0.05, fmt = mult,
      note = L("准星移动的速度，乘在基础速度上", "Cursor speed, multiplied by the base speed") },
    { cat = "ctl", key = "aim", kind = "slider", zh = "瞄准镜", en = "Gun sight", lo = 0.25, hi = 2, step = 0.05, fmt = mult,
      note = L("使用瞄准镜时的速度，乘在基础速度上", "Speed while using a sight, multiplied by the base speed") },
    { cat = "ctl", grp = { "方向", "Direction" }, key = "invY", kind = "check", zh = "反转鼠标上下", en = "Invert mouse Y" },
    { cat = "ground", grp = { "镜头", "Camera" }, key = "fov", kind = "slider", peek = true, zh = "第三人称视野", en = "Third-person field of view", lo = 60, hi = 90, step = 1, fmt = deg },
    { cat = "ground", key = "shake", kind = "check", zh = "镜头晃动", en = "Camera shake", note = L("爆炸、开炮和路面颠簸", "Explosions, gunfire and rough ground") },
    { cat = "air", grp = { "操纵", "Controls" }, key = "airAim", kind = "drop", zh = "固定翼操纵", en = "Aircraft controls",
      opts = { { "mouse", L("鼠标瞄准", "Mouse aim"), L("飞机跟随准星", "The aircraft follows the cursor") }, { "kb", L("键盘", "Keyboard"), L("按键直接操纵舵面", "Keys move the control surfaces directly") } } },
    { cat = "air", key = "autoGear", kind = "check", zh = "起飞后自动收起落架", en = "Auto-retract landing gear after takeoff" },
    { cat = "air", key = "autoLaser", kind = "check", zh = "发射前自动开启激光照射器", en = "Enable laser designator before launch" },
    { cat = "air", key = "akLaser", kind = "key", zh = "激光照射器", en = "Toggle laser designator", note = KEYNOTE },
    { cat = "air", grp = { "镜头", "Camera" }, key = "fovAir", kind = "slider", peek = true, zh = "第三人称视野", en = "Third-person field of view", lo = 60, hi = 90, step = 1, fmt = deg },
    { cat = "air", key = "camRoll", kind = "drop", zh = "键盘操纵时镜头滚转", en = "Camera roll with keyboard controls",
      opts = { { 0, L("地平线水平", "Level horizon") }, { 0.3, L("部分跟随", "Partial") }, { 1, L("完全跟随", "Full") } },
      note = L("鼠标瞄准时地平线始终水平", "With mouse aim the horizon always stays level") },
    -- 直升机按键（点一下再按一个键改；Esc 取消；底下「恢复本页默认」恢复这一页）
    { cat = "heli", grp = { "悬停", "Hover" }, key = "hkHover", kind = "key", zh = "悬停开关", en = "Hover on / off", note = L("短按切换，长按返回机库", "Tap to toggle, hold to return to the hangar") },
    { cat = "heli", key = "hkUp", kind = "key", zh = "上升", en = "Climb", note = KEYNOTE },
    { cat = "heli", key = "hkDown", kind = "key", zh = "下降", en = "Descend", note = KEYNOTE },
    { cat = "heli", key = "hkFwd", kind = "key", zh = "前移", en = "Move forward", note = KEYNOTE },
    { cat = "heli", key = "hkBack", kind = "key", zh = "后移", en = "Move back", note = KEYNOTE },
    { cat = "heli", grp = { "飞行", "Flight" }, key = "hkColUp", kind = "key", zh = "增大总距", en = "Collective up", note = KEYNOTE },
    { cat = "heli", key = "hkColDown", kind = "key", zh = "减小总距", en = "Collective down", note = KEYNOTE },
    { cat = "heli", key = "hkRollL", kind = "key", zh = "向左滚转", en = "Roll left", note = L("悬停时向左倾斜", "Banks left while hovering") },
    { cat = "heli", key = "hkRollR", kind = "key", zh = "向右滚转", en = "Roll right", note = L("悬停时向右倾斜", "Banks right while hovering") },
    { cat = "heli", key = "hkYawL", kind = "key", zh = "机头向左", en = "Nose left", note = KEYNOTE },
    { cat = "heli", key = "hkYawR", kind = "key", zh = "机头向右", en = "Nose right", note = KEYNOTE },
    { cat = "snd", grp = { "音量", "Volume" }, key = "vol", kind = "slider", zh = "总音量", en = "Master volume", lo = 0, hi = 1, step = 0.05, fmt = pct },
    { cat = "snd", key = "volEng", kind = "slider", zh = "发动机", en = "Engine volume", lo = 0, hi = 1, step = 0.05, fmt = pct },
    { cat = "snd", key = "volAmb", kind = "slider", zh = "环境", en = "Ambience volume", lo = 0, hi = 1, step = 0.05, fmt = pct },
    { cat = "snd", key = "volUi", kind = "slider", zh = "界面音效", en = "Interface volume", lo = 0, hi = 1, step = 0.05, fmt = pct },
    { cat = "snd", grp = { "语音", "Voice" }, key = "voice", kind = "check", zh = "车组语音", en = "Crew voice", note = L("装填、发现目标和中弹的播报", "Calls for loading, spotted targets and hits") },
    { cat = "code", grp = { "兑换码", "Redeem code" }, key = "code", kind = "code", zh = "兑换码", en = "Redeem code", note = L("不区分大小写", "Not case-sensitive") },
  }

  local rows = {}   -- [key] = 刷新函数
  local rowH = touch and 50 or 42
  local CW = 268   -- 右边控件占多宽
  local NICE = { LeftShift = "Shift", RightShift = "R-Shift", LeftControl = "Ctrl", RightControl = "R-Ctrl", LeftAlt = "Alt", Space = L("空格", "Space"),
    Semicolon = ";", Quote = "'", Comma = ",", Period = ".", LeftBracket = "[", RightBracket = "]", Equals = "=", Minus = "-" }
  local function keyName(n) return NICE[n] or n end
  local function optOf(it, v)
    for _, o in ipairs(it.opts) do if o[1] == v then return o end end
    return it.opts[1]
  end
  -- 一个值写成字（说明里的「现在」「默认」）
  local function say(it, v)
    if it.kind == "slider" then return it.fmt(v) end
    if it.kind == "check" then return v and L("开", "On") or L("关", "Off") end
    if it.kind == "drop" then return optOf(it, v)[2] end
    if it.kind == "key" then return keyName(v) end
    return ""
  end
  local shown = nil   -- 说明里写的是哪一项
  local function showInfo(it)
    if it == nil then return end
    if shown and shown ~= it and shown.row then TH.tween(shown.row, { BackgroundColor3 = shown.rowCol }, "hover", "hover") end
    shown = it
    TH.tween(it.row, { BackgroundColor3 = Color3.fromRGB(66, 71, 74) }, "hover", "hover")
    inT.Text = L(it.zh, it.en)
    local code = it.kind == "code"
    inV.Text = code and "" or say(it, P[it.key])
    local note = it.note or ""
    if it.kind == "drop" then note = optOf(it, P[it.key])[3] or note end
    inN.Text = note
    inD.Text = code and "" or (L("默认", "Default") .. "  " .. say(it, DEF[it.key]))
    fps.Visible = it.key == "gfx" or it.key == "view"
    gray.Visible = it.key == "gamma"
    if gray.Visible then paintGray() end
  end
  local function rowBase(it)
    local r = frame(content, UD2(1, -12, 0, rowH - 4), nil, nil, 0, "Row_" .. it.key)
    K.skin(r, "card", { grain = false, col = Color3.fromRGB(46, 50, 52), t = 0.15 })
    it.rowCol = r.BackgroundColor3
    local l = K.text(r, L(it.zh, it.en), TH.S.body, TH.C.TEXT, UD2(1, -CW - 34, 1, 0), UD2(0, 16, 0, 0))
    l.Name = "Name"
    r.Active = true
    r.MouseEnter:Connect(function() showInfo(it) end)
    r.InputBegan:Connect(function(io) if io.UserInputType == Enum.UserInputType.Touch then showInfo(it) end end)
    return r
  end
  local function buildRow(r, it)
    local key = it.key
    if it.kind == "slider" then
      local val = K.text(r, "", TH.S.sub, TH.C.TEXT, UD2(0, 66, 1, 0), UD2(1, -80, 0, 0), Rt, "num")
      val.Name = "Val_" .. key
      local set, stop
      local function refresh()
        set((P[key] - it.lo) / (it.hi - it.lo))
        val.Text = it.fmt(P[key])
        if shown == it then showInfo(it) end
      end
      local s, set0, _, stop0 = K.slider(r, UD2(0, CW - 78, 1, 0), UD2(1, -CW - 14, 0, 0), function(k, released)
        if binding or openDrop then stopInput() end
        if it.peek then peek(not released and it or nil) end
        if k == nil then return end
        local v = it.lo + (it.hi - it.lo) * k
        v = math.floor(v / it.step + 0.5) * it.step
        if math.abs(v - P[key]) > 1e-9 then
          P[key] = v
          refresh()
          changed(key)
        end
      end)
      set, stop = set0, stop0
      s.Name = "Hit_" .. key
      s:FindFirstChild("Bar").Name = "Track_" .. key
      table.insert(stops, stop)
      return refresh
    elseif it.kind == "check" then   -- 两半的开关：哪一半亮着就是哪一档
      local b = Instance.new("TextButton")
      b.Name = "Check_" .. key
      b.Size, b.Position = UD2(0, 124, 1, -10), UD2(1, -138, 0, 5)
      b.AutoButtonColor, b.Text = false, ""
      K.skin(b, "well")
      b.Parent = r
      local half = {}
      for i, w in ipairs({ L("关", "Off"), L("开", "On") }) do
        local f = frame(b, UD2(0.5, -3, 1, -4), UD2((i - 1) * 0.5, (i == 1) and 2 or 1, 0, 2), TH.C.RAISE, 0, "H" .. i)
        K.skin(f, "btn", { grain = false })
        local ln = frame(f, UD2(1, 0, 0, 2), UD2(0, 0, 1, -2), TH.C.WARN, 0, "Lit")
        ln.ZIndex = 3
        half[i] = { f = f, t = K.text(b, w, TH.S.small, TH.C.TEXT, UD2(0.5, 0, 1, 0), UD2((i - 1) * 0.5, 0, 0, 0), Ct) }
        half[i].t.ZIndex = 4
      end
      b.MouseButton1Click:Connect(function()
        stopInput()
        P[key] = not P[key]
        rows[key]()
        changed(key)
      end)
      return function()
        local on = P[key] == true
        for i = 1, 2 do
          local lit = (i == 2) == on
          half[i].f.Visible = lit
          half[i].t.TextColor3 = lit and TH.C.TEXT or TH.C.FAINT
        end
        b:SetAttribute("On", on)
        if shown == it then showInfo(it) end
      end
    elseif it.kind == "drop" then
      local b, bp = K.button(r, { name = "Drop_" .. key, text = "", size = UD2(0, CW - 34, 1, -10), pos = UD2(1, -CW + 20, 0, 5), mark = false, skin = { grain = false } })
      local ar = K.icon(b, "down", 12, TH.C.MUTE, false, 2)
      ar.AnchorPoint, ar.Position = V2(1, 0.5), UD2(1, -10, 0.5, 0)
      b.MouseButton1Click:Connect(function()
        local same = openDrop and openDrop:GetAttribute("Key") == key
        stopInput()
        if same then return end
        showInfo(it)
        local optH = math.min(touch and 40 or 30, math.floor((VH - 24) / #it.opts) - 2)
        local w, h = CW - 34, #it.opts * (optH + 2) + 6
        local x = math.clamp(b.AbsolutePosition.X / sc.Scale, 8, VW - w - 8)
        local y = (b.AbsolutePosition.Y + b.AbsoluteSize.Y) / sc.Scale + 3
        if y + h > VH - 8 then y = b.AbsolutePosition.Y / sc.Scale - h - 3 end
        local list = frame(root, UD2(0, w, 0, h), UD2(0, x, 0, math.clamp(y, 8, VH - h - 8)), TH.C.PANEL, 1, "DropList")
        list:SetAttribute("Key", key)
        list.ZIndex = 20
        list.Active = true
        K.back(list, "panel", { spread = 18, col = Color3.fromRGB(44, 48, 50) })
        for i, o in ipairs(it.opts) do
          local ob, op = K.button(list, { name = "Opt_" .. i, kind = "tab", text = o[2], size = UD2(1, -6, 0, optH), pos = UD2(0, 3, 0, 3 + (i - 1) * (optH + 2)), z = 2 })
          if o[1] == P[key] then
            op.set(true)
            local tk = K.icon(ob, "ok", 12, TH.C.WARN, true, 3)
            tk.AnchorPoint, tk.Position = V2(1, 0.5), UD2(1, -10, 0.5, 0)
          end
          ob.MouseButton1Click:Connect(function()
            P[key] = o[1]
            closeDrop()
            rows[key]()
            changed(key)
          end)
        end
        openDrop = list
      end)
      return function()
        bp.label.Text = optOf(it, P[key])[2]
        b:SetAttribute("Text", bp.label.Text)
        if shown == it then showInfo(it) end
      end
    elseif it.kind == "key" then   -- 改键：点一下按钮写「按下新按键」，下一个按下的键盘键就是它；Esc 取消
      local b, bp = K.button(r, { name = "Key_" .. key, text = "", align = "center", size = UD2(0, 124, 1, -10), pos = UD2(1, -138, 0, 5), mark = false, skin = { grain = false } })
      local function refresh()
        local wait = binding ~= nil and binding.key == key
        bp.label.Text = wait and L("按下新按键", "Press a key") or keyName(P[key])
        bp.labelCol = wait and TH.C.WARN or nil
        bp.set(wait)
        if shown == it then showInfo(it) end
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
      r.Size = UD2(1, -12, 0, 112)
      return function() end
    end
    return function() end
  end
  local function buildCode(r)
    local nm = r:FindFirstChild("Name")
    if nm then nm.Visible = false end
    local bx = frame(r, UD2(1, -32 - 132, 0, 40), UD2(0, 16, 0, 18), TH.C.BG, 0, "BoxBg")
    K.skin(bx, "well")
    local box = Instance.new("TextBox")
    box.Name = "CodeBox"
    box.Size, box.Position = UD2(1, -24, 1, 0), UD2(0, 12, 0, 0)
    box.BackgroundTransparency, box.BorderSizePixel = 1, 0
    box.Font, box.TextSize, box.TextColor3 = TH.F.mono, TH.S.sub, TH.C.TEXT
    box.PlaceholderText = L("输入兑换码", "Enter code")
    box.PlaceholderColor3 = TH.C.FAINT
    box.Text, box.ClearTextOnFocus = "", false
    box.TextXAlignment = Enum.TextXAlignment.Left
    box.ZIndex = 2
    box.Parent = bx
    local go = K.button(r, { name = "RedeemBtn", kind = "main", text = L("兑换", "Redeem"), align = "center", mark = false, size = UD2(0, 120, 0, 40), pos = UD2(1, -136, 0, 18) })
    local res = K.text(r, "", TH.S.body, TH.C.MUTE, UD2(1, -32, 0, 24), UD2(0, 16, 0, 70))
    res.Name = "RedeemRes"
    local function send()
      local c = box.Text
      if c == nil or string.gsub(c, "%s", "") == "" then
        res.Text, res.TextColor3 = L("请先输入兑换码", "Enter a code first"), TH.C.WARN
        return
      end
      res.Text, res.TextColor3 = L("正在兑换", "Redeeming"), TH.C.MUTE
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
        res.Text, res.TextColor3 = string.format(L("兑换成功，解锁 %d 辆载具", "Redeemed, %d vehicles unlocked"), n2), TH.C.GOOD
        box.Text = ""
      elseif st == "none" then
        res.Text, res.TextColor3 = L("兑换内容已全部拥有", "You already own everything from this code"), TH.C.MUTE
      elseif st == "wait" then
        res.Text, res.TextColor3 = L("请稍后再试", "Try again in a moment"), TH.C.WARN
      else
        res.Text, res.TextColor3 = L("兑换码不对", "Invalid code"), TH.C.BAD
      end
    end)
    G.settingsRedeemBox = box   -- 测试用
  end

  -- 搜索、切分类都复用同一批控件。保留用户编辑状态，也避免每次输入都给 UIS 多挂一批监听。
  local heads = {}   -- 组标题：按分类里的组一份、搜索时按分类一份
  do
    local grp = nil
    for _, it in ipairs(ITEMS) do
      if it.grp then
        grp = it.cat .. "|" .. it.grp[1]
        heads[grp] = K.section(content, nil, L(it.grp[1], it.grp[2]), UD2(), UD2(1, -12, 0, 24))
        heads[grp].Name = "Grp"
      end
      it.group = grp
      it.row = rowBase(it)
      rows[it.key] = buildRow(it.row, it)
      if it.kind == "code" then buildCode(it.row) end
    end
    for _, c in ipairs(CATS) do
      heads[c.key] = K.section(content, nil, L(c.zh, c.en), UD2(), UD2(1, -12, 0, 24))
      heads[c.key].Name = "Cat"
    end
  end
  local empty = K.text(content, L("没有找到", "No matches"), TH.S.body, TH.C.MUTE, UD2(1, 0, 0, 40), UD2(0, 0, 0, 20), Ct)
  empty.Name = "Empty"
  local function showCat(k)
    stopInput()
    local moved = cur ~= k
    cur = k
    local q = string.lower(search.Text or "")
    for kk, x in pairs(navBtns) do
      local on = kk == k and q == ""
      x.p.set(on)
      if x.g then G.unitGlyphColor(x.g, on and TH.C.TEXT or TH.C.MUTE) end
    end
    for _, h in pairs(heads) do h.Visible = false end
    local y, last, first = 0, nil, nil
    for _, it in ipairs(ITEMS) do
      local visible = it.cat == k
      if q ~= "" then
        local names = it.zh .. " " .. it.en .. " " .. L(it.zh, it.en)
        visible = string.find(string.lower(names), q, 1, true) ~= nil
      end
      it.row.Visible = visible
      it.on = visible
      if visible then
        first = first or it
        local hk = (q ~= "") and it.cat or it.group
        if hk ~= last then
          if last then y += 10 end
          last = hk
          heads[hk].Visible = true
          heads[hk].Position = UD2(0, 0, 0, y)
          y += 28
        end
        it.row.Position = UD2(0, 0, 0, y)
        y += it.row.Size.Y.Offset + 4
      end
    end
    empty.Visible = first == nil
    content.CanvasSize = UD2(0, 0, 0, y)
    content.CanvasPosition = V2(0, 0)
    if first then
      local keep = shown and shown.on and not moved
      showInfo(keep and shown or first)
    end
  end
  for i, c in ipairs(CATS) do
    local navH = touch and 48 or 42
    local b, p = K.button(nav, { name = "Nav_" .. c.key, kind = "tab", icon = c.icon or "screen", iconSize = 17, text = L(c.zh, c.en),
      size = UD2(1, -13, 0, navH), pos = UD2(0, 6, 0, 14 + (i - 1) * (navH + 3)), onClick = function()
        if search.Text ~= "" then search.Text = "" end
        showCat(c.key)
      end })
    local g = nil
    if c.glyph and G.unitGlyph then   -- 陆战、空战、直升机：用游戏里的兵种图标
      p.icon.Visible = false
      g = G.unitGlyph(b, c.glyph, 20, TH.C.MUTE, "Glyph")
      if g then g.AnchorPoint, g.Position = V2(0.5, 0.5), UD2(0, 21, 0.5, 0) end
    end
    navBtns[c.key] = { b = b, p = p, g = g }
  end
  search:GetPropertyChangedSignal("Text"):Connect(function() showCat(cur) end)

  -- 整页让开：只留正在拖的这一行，直接看着画面调（亮度、沙色、视野）
  local peeking = nil
  peek = function(it)
    if peeking == it then return end
    peeking = it
    local on = it ~= nil
    for _, o in ipairs({ dim, head, nav, foot }) do o.Visible = not on end
    info.Visible = not on and VW >= 1040
    for _, h in pairs(heads) do
      if on then h:SetAttribute("Was", h.Visible) h.Visible = false
      elseif h:GetAttribute("Was") ~= nil then h.Visible = h:GetAttribute("Was") h:SetAttribute("Was", nil) end
    end
    for _, x in ipairs(ITEMS) do x.row.Visible = x.on == true and (not on or x == it) end
    content.ScrollBarImageTransparency = on and 1 or 0.35
  end

  -- 底下：恢复本页默认、完成
  local reset = K.button(foot, { name = "Reset", icon = "two-arrows-spin-clockwise", iconSize = 15, text = L("恢复本页默认", "Reset this page"), align = "center", mark = false,
    size = UD2(0, 176, 0, 36), pos = UD2(0, NAVW + 24, 0.5, -18) })
  local done = K.button(foot, { name = "Done", kind = "main", icon = "ok", iconSize = 15, text = L("完成", "Done"), align = "center", mark = false,
    size = UD2(0, 160, 0, 36), pos = UD2(1, -24, 0.5, -18), anchor = V2(1, 0) })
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
  fit()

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
  local ALIAS = { gfx = "main", ctl = "ctl", snd = "snd", code = "code", main = "main", ground = "ground", air = "air", heli = "heli" }
  function G.openSettings(tab)
    -- 打开时已有属性监听同步，不再读一遍旧的服务器回显覆盖刚刚改动、正在发送的值。
    for _, f in pairs(rows) do f() end
    search.Text = ""
    fit()
    showCat(ALIAS[tab or ""] or cur)
    if not gui.Enabled then hideOthers(true) end
    chatHide(true)
    gui.Enabled = true
    if not (K.still and K.still()) then   -- 进场：整页淡入，中间那列往上浮一点
      dim.BackgroundTransparency = 1
      TH.tween(dim, { BackgroundTransparency = 0 }, "ui", "out")
      K.enter(content, "down", 1, 14)
    end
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

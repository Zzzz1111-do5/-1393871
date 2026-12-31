--!optimize 2
-- 全面大战场（客户端）——界面的声音、环境声（第一百零三包；用户 12-27「全面把这个游戏的特效和音效做到极致」）
--   原来整套界面是哑的：点按钮、换页、买车、进战斗一点声音都没有；机库里、地图上也没有一点底噪，静得像没开声音。
--   界面：不在每个按钮上挂东西——鼠标不锁着的时候一秒二十次看它压在哪个按钮上（换了一个：很轻的一声继电器），按下去的那一刻照这个按钮是干什么的放：
--     返回 / 关闭（闷的一下）、确定 / 保存 / 装上（金属卡扣）、别的（小开关）；手机上手指抬起来、没拖动才算点，滑列表不响。
--     想单独指定：按钮上写属性 Snd = "uiTab" 之类；不要声音写 NoSnd = true
--     红字提示（做不了的事）：空气开关跳闸一声——按了没反应的时候知道是被拒了；绿字：卡扣一声；排上队、开战倒计时最后五秒、开战、结束各有自己的
--   环境：机库里厂房的底噪 + 通风机；沙漠的风、雪谷、雨林各一条，夜里有虫；隔一阵子来一阵风；飞高了、进了车里、发动机响着就收下去
--   没有配乐（用户只说了特效和音效）
local RS = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")
local UIS = game:GetService("UserInputService")
local GuiService = game:GetService("GuiService")

local UiSnd = {}

function UiSnd.init(G)
  local clamp = math.clamp
  local me = Players.LocalPlayer
  local stat = { hover = 0, click = 0, back = 0, ok = 0, err = 0, last = nil }

  ---------------------------------------------------------------- 按钮
  local BACK = { "hangar.back", "map.back", "gar.back", "gm.back", "arm.b.back", "menu.close", "ui.close", "pick.cancel", "coach.leave" }
  local OKS = { "hangar.save", "gm.apply", "gm.done", "gm.saveBtn", "wta2.close", "map.join", "faction.join", "ui.deployBtn", "gar.spawn" }
  local words, wordLang = nil, nil
  local function wordsOf()
    if words and wordLang == G.lang then return words end
    words, wordLang = {}, G.lang
    for _, k in ipairs(BACK) do
      local ok, t = pcall(function() return G.T(k) end)
      if ok and type(t) == "string" and t ~= k then words[string.lower(t)] = "uiBack" end
    end
    for _, k in ipairs(OKS) do
      local ok, t = pcall(function() return G.T(k) end)
      if ok and type(t) == "string" and t ~= k then words[string.lower(t)] = "uiOk" end
    end
    for _, t in ipairs({ "×", "✕", "✖", "x", "‹", "←", "<" }) do words[t] = "uiBack" end
    return words
  end
  local function textOf(b)
    local t = b:IsA("TextButton") and b.Text or ""
    if t == "" or t == "Button" then
      for _, c in ipairs(b:GetChildren()) do
        if c:IsA("TextLabel") and c.Text ~= "" then t = c.Text break end
      end
    end
    return string.lower((string.gsub(t, "^%s*(.-)%s*$", "%1")))
  end
  local function kindOf(b)   -- 这个按钮按下去放哪一声（nil：不响）
    if b:GetAttribute("NoSnd") then return nil end
    local s = b:GetAttribute("Snd")
    if type(s) == "string" then return s end
    local t = textOf(b)
    local w = wordsOf()
    if w[t] then return w[t] end
    local cut = string.match(t, "^(.-)%s*[%[%(（【]")   -- 「返回 [Esc]」
    if cut and w[cut] then return w[cut] end
    return "uiClick"
  end
  local function shown(o)   -- 自己和上面几层都显示着
    while o and not o:IsA("LayerCollector") do
      if o:IsA("GuiObject") and not o.Visible then return false end
      o = o.Parent
    end
    return o ~= nil and o.Enabled ~= false
  end
  local pg = me and me:FindFirstChildOfClass("PlayerGui")
  local function buttonAt(x, y)
    pg = pg or (me and me:FindFirstChildOfClass("PlayerGui"))
    if not pg then return nil end
    local ok, L = pcall(function() return pg:GetGuiObjectsAtPosition(x, y) end)
    if not ok or type(L) ~= "table" then return nil end
    local vp = workspace.CurrentCamera and workspace.CurrentCamera.ViewportSize or Vector2.new(1920, 1080)
    for _, o in ipairs(L) do
      local b = o:IsA("GuiButton") and o or o:FindFirstAncestorWhichIsA("GuiButton")
      if b then
        local sz = b.AbsoluteSize
        if sz.X * sz.Y > vp.X * vp.Y * 0.45 then return nil end   -- 铺满屏的那种（挡住背后的透明按钮、点空白处关窗）：不是按钮
        if not shown(b) then return nil end
        return b
      end
      if o:IsA("GuiObject") and o.BackgroundTransparency < 0.35 and o.AbsoluteSize.X > 60 then return nil end   -- 上面盖着一块不透明的板
    end
    return nil
  end
  local function play(name, o)
    if not G.sfx or not (G.mixHas and G.mixHas(name)) then return end
    o = o or {}
    o.must = true
    o.group = G.sndGroup and G.sndGroup("Ui") or nil
    stat.last = name
    G.sfx(name, nil, o)
  end
  G.uiSnd = play
  local function click(b)
    local k = kindOf(b)
    if not k then return end
    stat.click += 1
    play(k)
  end

  local hoverB, hoverT, hoverAt = nil, 0, 0
  local function pointer()
    if UIS.MouseBehavior ~= Enum.MouseBehavior.Default or not UIS.MouseEnabled then return nil end
    if not UIS.MouseIconEnabled and not (G.menuShown and G.menuShown()) then return nil end
    local p = UIS:GetMouseLocation()
    local ins = GuiService:GetGuiInset()
    return p.X - ins.X, p.Y - ins.Y
  end
  local function stepHover(dt)
    hoverT -= dt
    if hoverT > 0 then return end
    hoverT = 0.05
    local x, y = pointer()
    if not x then hoverB = nil return end
    local b = buttonAt(x, y)
    if b ~= hoverB then
      hoverB = b
      local now = os.clock()
      if b and now - hoverAt > 0.05 and not b:GetAttribute("NoSnd") then
        hoverAt = now
        stat.hover += 1
        play("uiHover")
      end
    end
  end
  local touches = {}
  UIS.InputBegan:Connect(function(io)
    local t = io.UserInputType
    if t == Enum.UserInputType.MouseButton1 then
      if UIS.MouseBehavior ~= Enum.MouseBehavior.Default then return end   -- 锁着鼠标：是在开火
      local b = buttonAt(io.Position.X, io.Position.Y)
      if b then click(b) end
    elseif t == Enum.UserInputType.Touch then
      touches[io] = { p = io.Position, t = os.clock() }
    end
  end)
  UIS.InputEnded:Connect(function(io)
    local s = touches[io]
    if not s then return end
    touches[io] = nil
    if os.clock() - s.t > 0.6 or (io.Position - s.p).Magnitude > 14 then return end   -- 长按、滑动：不算点
    local b = buttonAt(io.Position.X, io.Position.Y)
    if b and not (G.drive or G.fly) then click(b) end   -- 手机上开着车：那些是油门、开火键
  end)

  ---------------------------------------------------------------- 提示、对局阶段
  task.defer(function()   -- 等 UI.lua 把 G.toast 建好再包一层
    local old = G.toast
    if type(old) ~= "function" then return end
    local lastBad = 0
    G.toast = function(text, kind, ...)
      local now = os.clock()
      if now - lastBad > 0.3 then
        if kind == "bad" then lastBad = now stat.err += 1 play("uiErr")
        elseif kind == "good" then lastBad = now play("uiOk", { vol = 0.8 }) end
      end
      return old(text, kind, ...)
    end
  end)
  local P = { phase = nil, queued = nil, n = nil, menu = nil }
  local function stepPhase()
    local S = G.S
    if not S then return end
    local menu = G.menuShown ~= nil and G.menuShown()
    if P.menu ~= nil and menu ~= P.menu then play(menu and "uiBack" or "uiOpen") end
    P.menu = menu
    local q = S.queued == true
    if P.queued ~= nil and q ~= P.queued then
      if q then play("uiDeploy") elseif S.phase == "queue" or S.phase == "boot" then play("uiBack") end
    end
    P.queued = q
    local driving = G.drive ~= nil or G.myVeh ~= nil or G.fly ~= nil
    if S.phase == "prep" and S.inMatch == true and driving then
      local n = math.max(0, math.ceil(S.left or 0))
      if n ~= P.n then
        P.n = n
        if n >= 1 and n <= 5 then play("countdown", { vol = 1.15 - 0.09 * n, speed = (n == 1) and 1.12 or 1 }) end
      end
    else P.n = nil end
    if P.phase and S.phase ~= P.phase then
      if S.phase == "battle" and P.phase == "prep" and S.inMatch ~= false then play("battleStart")
      elseif S.phase == "end" then play("stingerEnd") end
      if S.phase == "prep" or S.phase == "battle" then if G.engFetch then G.engFetch() end end
    end
    P.phase = S.phase
  end

  ---------------------------------------------------------------- 环境声
  local lv = G.engLv or function(db) return 10 ^ ((db + 20) / 20) end
  local Map = nil
  pcall(function() Map = require(RS:WaitForChild("Map")) end)
  local amb = {}
  local function bed(key, mult, dt)
    local a = amb[key]
    if not a then
      if mult < 0.004 or not G.engLoop then return end
      local l = G.engLoop(key, nil, G.sndGroup and G.sndGroup("Ambience") or nil, math.random() * 0.8)
      if not l then return end
      a = { l = l, k = 0 }
      amb[key] = a
    end
    a.k += (mult - a.k) * math.min(1, dt * 1.1)
    if a.k < 0.004 and mult < 0.004 then
      a.l.kill()
      amb[key] = nil
      return
    end
    a.l.set(a.k, nil)
  end
  local BEDS = { hoggar = { "ambDesert", -31 }, vermilion = { "ambMount", -34 }, mistfall = { "ambJungle", -33 } }
  local gustT, altT, altK = os.clock() + 8, 0, 1
  local ambT = 0
  local function stepAmb(dt)
    ambT += dt
    if ambT < 0.1 then return end
    dt, ambT = ambT, 0
    local menu = G.menuShown ~= nil and G.menuShown()
    local ready = G.S ~= nil
    bed("ambHangar", (menu and ready) and lv(-31) or 0, dt)
    bed("ambVent", (menu and ready) and lv(-37) or 0, dt)
    local cam = workspace.CurrentCamera
    local now = os.clock()
    if now > altT and cam and Map and Map.height then   -- 离地多高：高了听不见地上的风声、虫声
      altT = now + 0.5
      local p = cam.CFrame.Position
      local ok, h = pcall(Map.height, p.X, p.Z)
      altK = ok and (1 - clamp((p.Y - h - 90) / 600, 0, 1)) or 1
    end
    local k = (menu or not ready) and 0 or altK
    if G.fly then k *= 0.15
    elseif G.drive then k *= ((G.interiorOn and G.interiorOn()) or G.drive.sight) and 0.22 or 0.55 end
    if G.duckK then k *= G.duckK() end
    local B = BEDS[Map and Map.NAME or "hoggar"] or BEDS.hoggar
    local night = G.dayK and (1 - clamp((G.dayK() - 0.25) / 0.4, 0, 1)) or 0
    bed(B[1], lv(B[2]) * k * (1 - 0.45 * night), dt)
    bed("ambNight", (B[1] == "ambDesert") and lv(-42) * k * night or lv(-34) * k * night, dt)
    if now > gustT then
      gustT = now + 9 + math.random() * 15
      if k > 0.2 and B[1] ~= "ambJungle" and G.realCut and G.makeSound then
        local L = G.realCut("ambGust", 0.9 + 0.2 * math.random(), 0.55 * k)
        if L then
          local s, len = G.makeSound(L, game:GetService("SoundService"), { group = G.sndGroup and G.sndGroup("Ambience") or nil })
          local v = s.Volume
          s.Volume = 0
          game:GetService("TweenService"):Create(s, TweenInfo.new(1.2), { Volume = v }):Play()
          game:GetService("Debris"):AddItem(s, len + 0.5)
        end
      end
    end
  end

  function G.stepUiSnd(dt)
    stepHover(dt)
    stepPhase()
    stepAmb(dt)
  end
  function G.uiSndState()   -- 测试用
    local L = {}
    for k, a in pairs(amb) do L[k] = a.k end
    return stat, L
  end
  G.uiSndKind = kindOf
end

return UiSnd

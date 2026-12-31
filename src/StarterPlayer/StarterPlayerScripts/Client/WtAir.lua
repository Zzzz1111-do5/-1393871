--!native
--!optimize 2
-- Roblox全面大战场（客户端）——战雷式飞机受伤（用户 11-24 夜「把整个游戏做成战雷」④）
--   服务器 WtAir.lua 写在飞机实体上的属性：WtaP（每个部件一位 0～9）、WtaEng 推力系数、WtaCtl 舵效系数、WtaWing 断了哪边翼（L / R）、
--   WtaTail 尾翼 / 尾桨没了、WtaLift 直升机旋翼还在不在、WtaFire 起火、WtaLeak 漏油、WtaKO 飞行员昏迷
--   · 飞控（Fly.lua 每帧问 G.wtaFlight）：推力、舵效打折；断翼往断的那边滚、升力少一大半；没了尾翼俯仰乱晃；昏迷松杆往下掉
--   · 外面看（谁的飞机都画，2500 格以内）：用户 11-25「发动机各种状态 冒烟什么的都要做出来」——按发动机那块的血分档，从每个喷口出来：
--     轻伤（≤ 66）拖一缕淡灰烟、重伤（≤ 33）浓的深灰烟、打坏了（0）熄火：喷口不亮（Fly.lua）、拖一道黑烟；
--     起火：喷口一团火（一闪一闪）+ 滚滚黑烟；漏油：受伤那边机翼拖一道白色油雾
--   · 断翼（用户 11-25「飞机如果断了机翼 那机翼应该要能掉下去」「机翼应该会消失才对」）：WtaWing 一变，那边外翼从模型上消失
--     （AirModels.breakWing：原模型按 wingcut.py 切出来的外翼块、挂在上面的弹、翼尖灯），断口一块烧黑的截面；
--     复制出来的那截外翼带着飞机的速度往外甩出去，翻滚着掉（重力、阻力），拖油雾和烟，落地躺一会儿再消失
--   · 自己开的：左下一个俯视的飞机损伤图（机翼、尾翼、发动机、油箱、座舱、操纵面按状态上色：淡灰好、黄伤、红没了；
--     12-06 起是这架飞机原模型的俯视剪影，ReplicatedStorage.AirTop，用户「飞机小图标太假」），
--     起火 / 漏油 / 断翼的字；飞行员昏迷整屏慢慢黑下去、写「飞行员昏迷」
local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")

local WtAir = {}

function WtAir.init(G)
  local AD = require(RS:WaitForChild("AirDefs"))
  local AM = require(script.Parent:WaitForChild("AirModels"))
  local WP = require(RS:WaitForChild("WreckPhys"))   -- 断下来的机翼、桨叶：同残骸一套刚体物理（12-02）
  local AF = require(script.Parent:WaitForChild("AirFire")).new(G)   -- 着火、冒烟、漏油：连续的火舌和烟带（12-02「跟战雷做到一样」）
  local V, UD2, V2 = Vector3.new, UDim2.new, Vector2.new
  local CF = CFrame.new
  local RGB = Color3.fromRGB
  local me = Players.LocalPlayer
  local function T(k, ...) return G.T and G.T(k, ...) or k end
  local BOLD = Enum.Font.Roboto
  local SMOKE = "rbxasset://textures/particles/smoke_main.dds"
  local FIRE = "rbxasset://textures/particles/fire_main.dds"
  local NEAR = 2500
  local TH = G.Theme   -- 统一外观（docs/style.md）
  local M_OK, M_HURT, M_BAD, M_DEAD = TH.C.NEUTRAL, TH.C.WARN, TH.C.WARN:Lerp(TH.C.BAD, 0.5), TH.C.BAD

  ---------------------------------------------------------------- 飞控要的数（每帧问一次，同一帧缓存）
  local cacheEm, cacheT, cache = nil, -1, nil
  function G.wtaFlight(em)
    if not em then return nil end
    local t = os.clock()
    if em == cacheEm and t == cacheT then return cache end
    cacheEm, cacheT = em, t
    if em:GetAttribute("WtaP") == nil then cache = nil return nil end
    cache = {
      eng = em:GetAttribute("WtaEng") or 1, ctl = em:GetAttribute("WtaCtl") or 1, wing = em:GetAttribute("WtaWing"),
      tail = em:GetAttribute("WtaTail") == true, lift = em:GetAttribute("WtaLift") or 1, ko = em:GetAttribute("WtaKO") == true,
    }
    return cache
  end

  ---------------------------------------------------------------- 外面看：起火、漏油
  local fx = setmetatable({}, { __mode = "k" })   -- [视图] = { M, fire, smoke, leak }
  local function mount(M, cf0)
    local p = Instance.new("Part")
    p.Name = "WtaFx"
    p.Size = V(0.4, 0.4, 0.4)
    p.Transparency = 1
    p.Anchored, p.CanCollide, p.CanQuery, p.CanTouch, p.CastShadow = true, false, false, false, false
    AM.attach(M, p, cf0)
    return p
  end
  local function emitter(parent, tex, col, size, life, rate, light)
    local pe = Instance.new("ParticleEmitter")
    pe.Texture = tex
    pe.Color = ColorSequence.new(col)
    pe.LightEmission, pe.LightInfluence = light or 0, light and 0 or 0.8
    pe.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, size[1]), NumberSequenceKeypoint.new(1, size[2]) })
    pe.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.25), NumberSequenceKeypoint.new(1, 1) })
    pe.Lifetime = NumberRange.new(life[1], life[2])
    pe.Speed = NumberRange.new(0.5, 3)
    pe.Rotation = NumberRange.new(0, 360)
    pe.RotSpeed = NumberRange.new(-60, 60)
    pe.Rate = rate
    pe.Enabled = false
    pe.Parent = parent
    return pe
  end
  local function build(v)
    local M, d = v.M, v.def
    local S = { M = M, fire = {}, smoke = {}, haze = {}, dark = {}, side = {} }
    -- 每个喷口一组（喷口往后半个喷口直径，烟不从机身里冒出来）：火舌、着火的浓黑烟带、轻伤的淡灰烟带、重伤 / 熄火的深灰烟带——
    --   12-02（用户「包括着火啥的」「跟战雷做到一样」）原来都是留在原地的粒子，飞起来是一颗颗断开的火球、一串珠子；
    --   现在是 AirFire.lua 的火舌（锁在挂点上往后吹，速度越快越长）和 Trail 烟带（多快都连成一整条，黑烟在空中挂十几秒）
    for _, nz in ipairs(AM.nozzles and AM.nozzles(M) or { { p = V(0, 0, d.L * 0.4), r = 0.8 } }) do
      local r = math.max(0.4, nz.r)
      local m = mount(M, CF(nz.p + V(0, 0, r)))
      table.insert(S.fire, AF.fire(m, r * 1.3))
      table.insert(S.smoke, AF.trail(m, "smoke", r * 1.6))
      table.insert(S.haze, AF.trail(m, "haze", r * 1.2))
      table.insert(S.dark, AF.trail(m, "dark", r * 1.4))
      table.insert(S.side, (nz.p.X < -0.1) and "L" or ((nz.p.X > 0.1) and "R" or false))   -- 双发：这个喷口是哪一台（服务器 engL / engR）
    end
    local wingX = (d.W or 20) * 0.28
    S.leakL = AF.trail(mount(M, CF(-wingX, 0, 0)), "leak", 1)   -- 漏油：机翼上一条白色油雾
    S.leakR = AF.trail(mount(M, CF(wingX, 0, 0)), "leak", 1)
    return S
  end
  local function setOn(pe, on)
    if pe == nil then return end
    if typeof(pe) == "Instance" then
      if pe.Enabled ~= on then pe.Enabled = on end
    elseif pe.on then   -- AirFire 的一份（火舌 / 烟带）
      pe:on(on)
    else   -- 每个喷口一个：一组
      for _, x in ipairs(pe) do setOn(x, on) end
    end
  end
  -- 发动机那块的血（WtaP 里 eng 那一位，0～9；没有就 9）；双发（8 块：wingL, wingR, tail, engL, engR…）取伤得重的那台
  local function engDigit(em)
    local wp = em:GetAttribute("WtaP")
    if type(wp) ~= "string" then return 9 end
    if #wp == 8 then return math.min(tonumber(wp:sub(4, 4)) or 9, tonumber(wp:sub(5, 5)) or 9) end
    local i = (#wp == 6) and 3 or 4   -- 直升机 6 块（rotor, tail, eng…），固定翼 7 块（wingL, wingR, tail, eng…）
    return tonumber(wp:sub(i, i)) or 9
  end

  ---------------------------------------------------------------- 自己开的：左下损伤图
  local gui = Instance.new("ScreenGui")
  gui.Name = "WtAirHud"
  gui.ResetOnSpawn = false
  gui.IgnoreGuiInset = true
  gui.DisplayOrder = 5
  gui.Enabled = false
  gui.Parent = me:WaitForChild("PlayerGui")
  local function frame(parent, size, pos, color, tr, anchor)
    local f = Instance.new("Frame")
    f.Size, f.Position, f.AnchorPoint = size, pos or UD2(), anchor or V2()
    f.BackgroundColor3, f.BackgroundTransparency, f.BorderSizePixel = color or M_OK, tr or 0, 0
    f.Parent = parent
    return f
  end
  local function round(f, r)
    local c = Instance.new("UICorner")
    c.CornerRadius = r or UDim.new(0, 2)
    c.Parent = f
    return f
  end
  local function label(parent, text, size, pos, ts, color, anchor, align)
    local l = Instance.new("TextLabel")
    l.Size, l.Position, l.AnchorPoint = size, pos or UD2(), anchor or V2()
    l.BackgroundTransparency = 1
    l.Text, l.TextSize, l.TextColor3, l.Font = text or "", ts or 12, color or Color3.new(1, 1, 1), BOLD
    l.TextXAlignment = align or Enum.TextXAlignment.Left
    l.TextStrokeTransparency, l.TextStrokeColor3 = 0.4, RGB(0, 0, 0)
    l.Parent = parent
    return l
  end
  -- 飞机放在左下（开飞机时圆形小地图在左上，左下空着）
  local DI = frame(gui, UD2(0, 230, 0, 128), UD2(0, 24, 1, -24), RGB(0, 0, 0), 1, V2(0, 1))
  DI.Name = "WtAirDamage"
  local scale = Instance.new("UIScale")
  scale.Parent = DI
  do
    local bg = round(frame(DI, UD2(1, 0, 1, 0), nil, RGB(0, 0, 0), 0.55), UDim.new(0, 4))
    local g = Instance.new("UIGradient")
    g.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.1), NumberSequenceKeypoint.new(0.6, 0.35), NumberSequenceKeypoint.new(1, 1) })
    g.Parent = bg
  end
  -- 俯视飞机（机头朝上），每块一个框
  local PL = {}
  local function part(name, size, pos)
    local f = round(frame(DI, size, pos, M_OK, 0.75, V2(0.5, 0.5)))
    local s = Instance.new("UIStroke")
    s.Color, s.Thickness, s.Transparency = M_OK, 1, 0.45
    s.Parent = f
    f.Name = name
    PL[name] = { f = f, s = s, last = 9, flash = 0 }
    return f
  end
  local CX, CY = 58, 64
  part("fuse", UD2(0, 12, 0, 96), UD2(0, CX, 0, CY))
  part("pilot", UD2(0, 8, 0, 14), UD2(0, CX, 0, CY - 34))
  part("fuel", UD2(0, 10, 0, 22), UD2(0, CX, 0, CY - 6))
  part("eng", UD2(0, 10, 0, 22), UD2(0, CX, 0, CY + 22))
  part("engL", UD2(0, 6, 0, 22), UD2(0, CX - 4, 0, CY + 22))   -- 双发：两台各一块（12-01 晚）
  part("engR", UD2(0, 6, 0, 22), UD2(0, CX + 4, 0, CY + 22))
  part("wingL", UD2(0, 44, 0, 18), UD2(0, CX - 28, 0, CY + 2))
  part("wingR", UD2(0, 44, 0, 18), UD2(0, CX + 28, 0, CY + 2))
  part("tail", UD2(0, 34, 0, 9), UD2(0, CX, 0, CY + 40))
  part("ctrl", UD2(0, 4, 0, 4), UD2(0, CX + 52, 0, CY + 52))   -- 操纵面：只在受损时亮（一个小点 + 字）
  part("rotor", UD2(0, 92, 0, 4), UD2(0, CX, 0, CY - 8))   -- 直升机的旋翼：一道横条
  PL.fuse.f.ZIndex, PL.fuel.f.ZIndex, PL.eng.f.ZIndex, PL.pilot.f.ZIndex = 1, 3, 3, 3
  PL.engL.f.ZIndex, PL.engR.f.ZIndex = 3, 3
  local fireDot = round(frame(DI, UD2(0, 16, 0, 16), UD2(0, CX, 0, CY + 22), RGB(255, 120, 30), 0.1, V2(0.5, 0.5)), UDim.new(0.5, 0))
  fireDot.ZIndex = 8

  -- 12-06（用户「飞机小图标太假」）：上面那些圆角方块是拼出来的「十字」，一看就假——换成这架飞机原模型从正上方投影的剪影
  --   （ReplicatedStorage.AirTop，tools/models/airtop.py）：机身、左右机翼、尾翼一块一块（中间一道细缝），舵面、发动机、油箱、座舱盖叠在上面，
  --   都按那一块的血上色（同战雷的损伤图：好的淡灰、伤了黄、重伤橙、坏了红）；直升机另画桨盘（细圈）和桨叶（细条，片数、角度照模型）。
  --   图用不了（没模块、没导入图集又不能现解）退回上面方块拼的
  local ART_BOX = 128
  local ART = frame(DI, UD2(0, ART_BOX, 0, ART_BOX), UD2(0, 4, 0, 4), RGB(0, 0, 0), 1)
  ART.Name = "Art"
  ART.Visible = false
  local ARTZ = { fuse = 1, wingL = 1, wingR = 1, tail = 1, ctrlL = 2, ctrlR = 2, ctrlT = 2, fuel = 3, engL = 3, engR = 3, engC = 3, eng = 3, pilot = 4 }
  local MOD = { fuel = true, engL = true, engR = true, engC = true, eng = true, pilot = true }   -- 机体里面的（发动机、油箱、座舱）：好的时候深一点
  local M_IN = M_OK:Lerp(Color3.new(0, 0, 0), 0.45)
  local art = { key = false, L = {}, rot = {}, ok = false }
  local function artClear()
    for _, c in ipairs(ART:GetChildren()) do c:Destroy() end
    art.L, art.rot, art.ok = {}, {}, false
  end
  local function artBuild(key)
    artClear()
    art.key = key or false
    local A = G.airTop and G.airTop()
    local m = key and A and A.m[key]
    if not (m and G.airTopOn) then return false end
    local k = ART_BOX / math.max(m.w, m.h)
    local ox, oy = (ART_BOX - m.w * k) / 2, (ART_BOX - m.h * k) / 2
    for name, xy in pairs(m.parts) do
      local e = A.at[key .. "/" .. name]
      if e then
        local im = Instance.new("ImageLabel")
        im.Name = name
        im.BackgroundTransparency = 1
        im.BorderSizePixel = 0
        im.Size = UD2(0, e[4] * k, 0, e[5] * k)
        im.Position = UD2(0, ox + xy[1] * k, 0, oy + xy[2] * k)
        im.ImageColor3 = MOD[name] and M_IN or M_OK
        im.ImageTransparency = 0.5
        im.ZIndex = ARTZ[name] or 1
        im.Parent = ART
        if not G.airTopOn(im, key .. "/" .. name) then
          artClear()
          return false
        end
        art.L[name] = { im = im, last = 9, flash = 0, c = V2(ox + (xy[1] + e[4] / 2) * k, oy + (xy[2] + e[5] / 2) * k) }
      end
    end
    -- 直升机的旋翼：桨盘一圈细线、桨叶一片一条（从桨毂往外）、桨毂一个点（操纵系统：倾斜盘）
    for _, q in ipairs(m.rotors or {}) do
      local cx, cy, R = ox + q.x * k, oy + q.y * k, q.r * k
      local ring = frame(ART, UD2(0, 2 * R, 0, 2 * R), UD2(0, cx, 0, cy), RGB(0, 0, 0), 1, V2(0.5, 0.5))
      round(ring, UDim.new(0.5, 0))
      local rs = Instance.new("UIStroke")
      rs.Color, rs.Thickness, rs.Transparency = M_OK, 1, 0.6
      rs.Parent = ring
      ring.Name, ring.ZIndex = "RotorDisc", 5
      local blades = {}
      local bw = math.max(1.5, q.w * k)
      for i = 0, q.n - 1 do
        local a = math.rad(q.a + 360 * i / q.n)
        local b = frame(ART, UD2(0, bw, 0, R * 0.97), UD2(0, cx + math.sin(a) * R * 0.485, 0, cy - math.cos(a) * R * 0.485), M_OK, 0.35, V2(0.5, 0.5))
        b.Rotation = math.deg(a)
        b.Name, b.ZIndex = "Blade", 5
        round(b, UDim.new(0.5, 0))
        table.insert(blades, b)
      end
      local hub = round(frame(ART, UD2(0, 6, 0, 6), UD2(0, cx, 0, cy), M_IN, 0.1, V2(0.5, 0.5)), UDim.new(0.5, 0))
      hub.Name, hub.ZIndex = "Hub", 6
      table.insert(art.rot, { ring = ring, rs = rs, blades = blades, hub = hub, last = 9, flash = 0, hlast = 9, hflash = 0 })
    end
    art.ok = next(art.L) ~= nil
    return art.ok
  end
  G.wtaArt = function() return art end   -- 测试用
  local tip = label(DI, "", UD2(0, 110, 0, 100), UD2(0, 118, 0, 12), 12)
  tip.TextWrapped = true
  tip.TextYAlignment = Enum.TextYAlignment.Top
  tip.RichText = true
  local black = frame(gui, UD2(1, 0, 1, 0), nil, RGB(0, 0, 0), 1)
  black.ZIndex = 10
  local koT = label(black, "", UD2(1, 0, 0, 30), UD2(0, 0, 0.5, -15), 24, RGB(255, 90, 76), nil, Enum.TextXAlignment.Center)
  koT.ZIndex = 11
  local koSince = nil

  local ORDER_JET = { "wingL", "wingR", "tail", "eng", "fuel", "pilot", "ctrl" }
  local ORDER_JET2 = { "wingL", "wingR", "tail", "engL", "engR", "fuel", "pilot", "ctrl" }   -- 双发（服务器 WtAir.lua JET2）
  local ORDER_HELI = { "rotor", "tail", "eng", "fuel", "pilot", "ctrl" }
  local function stepHud(st)
    local em = st and st.em
    local wp = em and em:GetAttribute("WtaP")
    if not wp or em:GetAttribute("Wreck") then gui.Enabled = false koSince = nil return end
    gui.Enabled = not G.uiHidden   -- 座舱里按 U 藏界面（Interior.lua）：每帧别再打开
    local vp = workspace.CurrentCamera.ViewportSize
    -- 手机：左下是摇杆和油门键，挪到右上小地图下面；开着光电吊舱时左下是吊舱的读数，先收起
    local touch = game:GetService("UserInputService").TouchEnabled and not game:GetService("UserInputService").KeyboardEnabled
    if touch then DI.AnchorPoint, DI.Position = V2(1, 0), UD2(1, -12, 0, 236) end
    scale.Scale = touch and 0.8 or math.clamp(math.min(vp.X / 1280, vp.Y / 720), 0.8, 1.25)
    DI.Visible = not st.eo
    local heli = st.d and st.d.kind == "heli"
    local twin2 = not heli and #wp == 8
    local order = heli and ORDER_HELI or (twin2 and ORDER_JET2 or ORDER_JET)
    -- 这架飞机的俯视剪影（换了飞机重建一次）；建不起来退回方块拼的
    local key = (G.airTopKey and G.airTopKey(st.d)) or false
    if key ~= art.key or (key and not art.ok and os.clock() > (art.retryT or 0)) then   -- 建不起来的（图集开局晚到）过 3 秒再试
      artBuild(key)
      art.retryT = os.clock() + 3
    end
    local useArt = art.ok
    if ART.Visible ~= useArt then
      ART.Visible = useArt
      DI.Size = useArt and UD2(0, 252, 0, 136) or UD2(0, 230, 0, 128)
      tip.Position = useArt and UD2(0, ART_BOX + 10, 0, 12) or UD2(0, 118, 0, 12)
      if not useArt then fireDot.Position = UD2(0, CX, 0, CY + 22) end
    end
    PL.wingL.f.Visible, PL.wingR.f.Visible, PL.rotor.f.Visible = not heli and not useArt, not heli and not useArt, heli and not useArt
    PL.eng.f.Visible, PL.engL.f.Visible, PL.engR.f.Visible = not twin2 and not useArt, twin2 and not useArt, twin2 and not useArt
    PL.fuse.f.Visible, PL.pilot.f.Visible, PL.fuel.f.Visible, PL.tail.f.Visible = not useArt, not useArt, not useArt, not useArt
    local t = os.clock()
    local states = {}
    for i, k in ipairs(order) do
      local s = tonumber(string.sub(wp, i, i)) or 9
      states[k] = s
      local o = PL[k]
      if s < o.last then o.flash = t + 1 end
      o.last = s
      local col, tr = M_OK, 0.75
      if s <= 0 then col, tr = M_DEAD, 0.1 elseif s <= 3 then col, tr = M_BAD, 0.15 elseif s <= 6 then col, tr = M_HURT, 0.25 end
      if t < o.flash and (t * 8) % 1 < 0.5 then col, tr = Color3.new(1, 1, 1), 0 end
      if (k == "wingL" or k == "wingR") and s <= 0 then tr = 0.6 end   -- 断了：只剩一个红框
      -- 每帧都走这里：变了才写（12-02：原来每帧 8 个部位各写 4 项，几乎都是一样的值）
      if o.ac ~= col or o.at ~= tr then
        o.f.BackgroundColor3, o.f.BackgroundTransparency = col, tr
        o.ac, o.at = col, tr
      end
      local sTr = (s >= 7) and 0.45 or 0
      if o.sc ~= col or o.st ~= sTr then
        o.s.Color, o.s.Transparency = col, sTr
        o.sc, o.st = col, sTr
      end
      if k == "ctrl" then
        local v = s < 7 and not useArt
        if o.f.Visible ~= v then o.f.Visible = v end
      end
    end
    local fire = em:GetAttribute("WtaFire") == true
    if useArt then
      -- 每一层的血：机翼、尾翼、油箱、座舱、舵面照部件；发动机按左右（单发三层都是同一台）；机身按整架的血（Hp / MaxHp，同战雷机身挨打变黑）
      local function stOf(name)
        if name == "fuse" then
          local hp, mx = em:GetAttribute("Hp"), em:GetAttribute("MaxHp")
          if type(hp) == "number" and type(mx) == "number" and mx > 0 then return math.clamp(math.ceil(hp / mx * 9), 0, 9) end
          return 9
        elseif name == "engL" then return states.engL or states.eng or 9
        elseif name == "engR" then return states.engR or states.eng or 9
        elseif name == "engC" or name == "eng" then return states.eng or math.min(states.engL or 9, states.engR or 9)
        elseif name == "ctrlL" or name == "ctrlR" or name == "ctrlT" then return states.ctrl or 9 end
        return states[name] or 9
      end
      local broke = em:GetAttribute("WtaWing")
      for name, o in pairs(art.L) do
        local s = stOf(name)
        if s < o.last then o.flash = t + 1 end
        o.last = s
        local inner, isCtrl = MOD[name] == true, string.sub(name, 1, 4) == "ctrl"
        local col, tr
        if s <= 0 then col, tr = M_DEAD, 0.12 elseif s <= 3 then col, tr = M_BAD, 0.15 elseif s <= 6 then col, tr = M_HURT, 0.2
        elseif isCtrl then col, tr = M_OK, 1   -- 舵面好的时候不另外画（同机翼一个颜色）
        else col, tr = inner and M_IN or M_OK, inner and 0.25 or 0.5 end
        if (name == "wingL" and broke == "L") or (name == "wingR" and broke == "R") then col, tr = M_DEAD, 0.72 end   -- 断了：只剩个淡红的影子
        if t < o.flash and (t * 8) % 1 < 0.5 then col, tr = Color3.new(1, 1, 1), 0 end
        if o.ac ~= col or o.at ~= tr then
          o.im.ImageColor3, o.im.ImageTransparency = col, tr
          o.ac, o.at = col, tr
        end
      end
      for _, r in ipairs(art.rot) do   -- 旋翼（桨叶、桨盘）照 rotor，桨毂照操纵（倾斜盘）
        local s, hs = states.rotor or 9, states.ctrl or 9
        if s < r.last then r.flash = t + 1 end
        if hs < r.hlast then r.hflash = t + 1 end
        r.last, r.hlast = s, hs
        local col, tr = M_OK, 0.35
        if s <= 0 then col, tr = M_DEAD, 0.55 elseif s <= 3 then col, tr = M_BAD, 0.15 elseif s <= 6 then col, tr = M_HURT, 0.2 end
        if t < r.flash and (t * 8) % 1 < 0.5 then col, tr = Color3.new(1, 1, 1), 0 end
        if r.ac ~= col or r.at ~= tr then
          for _, b in ipairs(r.blades) do b.BackgroundColor3, b.BackgroundTransparency = col, tr end
          r.rs.Color, r.rs.Transparency = col, (s >= 7) and 0.6 or 0.2
          r.ac, r.at = col, tr
        end
        local hc = (hs <= 0 and M_DEAD) or (hs <= 3 and M_BAD) or (hs <= 6 and M_HURT) or M_IN
        if t < r.hflash and (t * 8) % 1 < 0.5 then hc = Color3.new(1, 1, 1) end
        if r.hc ~= hc then
          r.hub.BackgroundColor3 = hc
          r.hc = hc
        end
      end
      if fire then   -- 火点在烧着的那台发动机上（双发按 WtaFireE 那一边）
        local fe = em:GetAttribute("WtaFireE")
        local L = art.L[(fe == "L" and "engL") or (fe == "R" and "engR") or "engC"] or art.L.eng or art.L.engL or art.L.engR or art.L.fuse
        if L then fireDot.Position = UD2(0, ART.Position.X.Offset + L.c.X, 0, ART.Position.Y.Offset + L.c.Y) end
      end
    end
    fireDot.Visible = fire
    if fire then
      local pu = 0.5 + 0.5 * math.sin(t * 9)
      fireDot.Size = UD2(0, 12 + 7 * pu, 0, 12 + 7 * pu)
      fireDot.BackgroundColor3 = RGB(255, 90 + math.floor(90 * pu), 30)
    end
    -- 右边的字：起火、漏油、断翼、发动机、尾翼、操纵
    local lines = {}
    local function add(key, col) table.insert(lines, string.format('<font color="#%02X%02X%02X">%s</font>', math.floor(col.R * 255), math.floor(col.G * 255), math.floor(col.B * 255), T(key))) end
    if fire then add("wta.tFire", ((t * 3) % 1 < 0.6) and M_DEAD or M_BAD) end
    if em:GetAttribute("WtaLeak") then add("wta.tLeak", M_HURT) end
    if em:GetAttribute("WtaWing") then add("wta.tWing", M_DEAD) end
    if heli and (states.rotor or 9) <= 0 then add("wta.tRotor", M_DEAD) end
    local eng = em:GetAttribute("WtaEng") or 1
    if twin2 then   -- 双发：哪一台坏了写哪一台（一台打坏还剩一半推力）
      for _, sd in ipairs({ "L", "R" }) do
        local s = states["eng" .. sd] or 9
        if s <= 0 then add("wta.tEng" .. sd .. "Dead", M_DEAD) elseif s < 7 then add("wta.tEng" .. sd, M_HURT) end
      end
    elseif eng <= 0 then add("wta.tEngDead", M_DEAD) elseif eng < 1 then add("wta.tEng", M_HURT) end
    if em:GetAttribute("WtaTail") then add(heli and "wta.tTailRotor" or "wta.tTail", M_DEAD) end
    if (states.ctrl or 9) < 7 then add("wta.tCtrl", M_HURT) end
    tip.Text = table.concat(lines, "\n")
    -- 飞行员昏迷：整屏慢慢黑下去
    local ko = em:GetAttribute("WtaKO") == true
    if ko and not koSince then koSince = t end
    if not ko then koSince = nil end
    local k = koSince and math.clamp((t - koSince) / 1.6, 0, 1) or 0
    black.BackgroundTransparency = 1 - 0.92 * k
    koT.Text = (k > 0.3) and T("wta.ko") or ""
  end
  G.wtaHudShown = function() return gui.Enabled end   -- 测试用

  ---------------------------------------------------------------- 断掉的外翼：翻滚着掉下去
  local GRAV = AD.GRAV or 27.5
  local debris = {}
  local function groundAt(p)
    local Map = G.Map
    local ok, h = pcall(function() return Map and AD.ground(Map, p.X, p.Z) end)
    return (ok and type(h) == "number") and h or -1e9
  end
  local DENV = { height = function(x, z) return groundAt(V(x, 0, z)) end }
  DENV.normal = WP.normalFrom(DENV.height)
  -- o（可选）：vel 甩出去的速度、spin 翻滚、noSmoke 不拖烟（桨叶）、vt 极限速度
  local function spawnDebris(list, v, side, o)
    if #list == 0 then return end
    o = o or {}
    local cf0 = v.cf or list[1].cf
    local c = V()
    for _, x in ipairs(list) do c += x.cf.Position end
    c /= #list
    local piv = CF(c) * (cf0 - cf0.Position)
    local m = Instance.new("Model")
    m.Name = "WingDebris"
    local plist, rel = {}, {}
    local big, bigV = nil, 0
    for _, x in ipairs(list) do
      x.p.Parent = m
      table.insert(plist, x.p)
      table.insert(rel, piv:ToObjectSpace(x.cf))
      local s = x.p.Size
      if s.X * s.Y * s.Z > bigV then big, bigV = x.p, s.X * s.Y * s.Z end
    end
    m.Parent = workspace
    if big and not o.noSmoke then   -- 断口那头拖油雾、黑烟（连续的烟带，12-02；几秒后停）
      local t1 = AF.trail(big, "leak", 1.3)
      local t2 = AF.trail(big, "dark", 1.5)
      t1:on(true)
      t2:on(true)
      task.delay(4, function() t1:on(false) end)
      task.delay(7, function() t2:on(false) end)
    end
    local sgn = (side == "L") and -1 or 1
    local vel = o.vel or ((v.vel or V()) + cf0.RightVector * sgn * 16 + cf0.UpVector * 6)
    local spin = o.spin or V((math.random() - 0.5) * 2, (math.random() - 0.5) * 1.5, -sgn * (2.5 + math.random() * 2.5))
    -- 这一截的外形：各零件八个角在 piv 坐标里的包围盒——物理按它的八个角碰地、按它算转动惯量（12-02「飞机爆炸后不符合物理引擎」：
    --   原来按一次方阻力飘、固定转速转，落地那一帧钉死；现在同残骸一套：平板翻滚阻力大、落地弹两下、刨着滑、翻个身停下）
    local mn, mx = V(1e9, 1e9, 1e9), V(-1e9, -1e9, -1e9)
    for k, x in ipairs(list) do
      local hs = x.p.Size * 0.5
      for _, sx in ipairs({ -1, 1 }) do
        for _, sy in ipairs({ -1, 1 }) do
          for _, sz in ipairs({ -1, 1 }) do
            local q = rel[k] * V(hs.X * sx, hs.Y * sy, hs.Z * sz)
            mn = V(math.min(mn.X, q.X), math.min(mn.Y, q.Y), math.min(mn.Z, q.Z))
            mx = V(math.max(mx.X, q.X), math.max(mx.Y, q.Y), math.max(mx.Z, q.Z))
          end
        end
      end
    end
    local size = V(math.max(0.3, mx.X - mn.X), math.max(0.2, mx.Y - mn.Y), math.max(0.3, mx.Z - mn.Z))
    local mid = (mn + mx) * 0.5
    local cs = {}
    for _, c in ipairs(WP.boxCorners(size)) do table.insert(cs, c + mid) end
    local body = WP.new(piv, vel, piv:VectorToWorldSpace(spin), { corners = cs, inertia = size, g = GRAV, vt = o.vt or 75, kd = 0.003,
      mu = 0.6, e = 0.25, plow = 1.2, hard = 1e9 })
    table.insert(debris, { m = m, plist = plist, rel = rel, cf = piv, vel = vel, spin = spin, t = 0, clist = {}, body = body })
  end
  local function stepDebris(dt)
    for i = #debris, 1, -1 do
      local D = debris[i]
      D.t += dt
      if D.t > 22 or not D.m.Parent then
        D.m:Destroy()
        table.remove(debris, i)
      elseif not D.landed then
        -- 一截机翼 / 一片桨叶：平板翻滚，阻力大（极限速度七十来格 / 秒），掉得比机身慢；落地弹、滑、翻个身停下
        WP.step(D.body, dt, DENV)
        D.cf = D.body.cf
        D.vel = D.body.v
        if D.body.rest or (D.body.everContact and D.body.slideT > 6) then D.landed = true end
        for k, r in ipairs(D.rel) do D.clist[k] = D.cf * r end
        workspace:BulkMoveTo(D.plist, D.clist, Enum.BulkMoveMode.FireCFrameChanged)
      elseif D.t > 16 then   -- 落地躺一会儿，淡掉
        local k = (D.t - 16) / 6
        for _, q in ipairs(D.plist) do q.Transparency = math.max(q.Transparency, k) end
      end
    end
  end
  G.wtaDebris = function() return #debris end   -- 测试用

  -- 空中炸开（WreckFx.lua G.airBlastFx；用户 11-28 夜发的战雷 P-61 截图：机翼从中间断开、碎片四散往下掉）：
  --   固定翼——没断过的话断一边外翼（随机一边），带着飞机的速度往外甩、翻滚着掉、断口拖烟（同断翼）；
  --   直升机——主旋翼、尾桨的桨叶一片片沿着各自的方向甩飞（转得快的桨叶整片飞出去、翻滚），桨盘没了
  G.airBreakApart = function(v, W)
    local M = v.M
    if not (M and v.def) then return end
    local cp = workspace.CurrentCamera and workspace.CurrentCamera.CFrame.Position or V()
    local pos = v.cf and v.cf.Position or cp
    local near = (pos - cp).Magnitude < NEAR
    local v0 = (W and W.vel) or v.vel or V()
    if v.def.kind == "heli" then
      local RD = v.def.rotor
      local hub = (RD and typeof(RD.hub) == "Vector3" and v.cf) and v.cf:PointToWorldSpace(RD.hub) or (pos + (v.cf and v.cf.UpVector or V(0, 1, 0)) * ((v.def.H or 8) * 0.4))
      for _, it in ipairs(M.blades or {}) do
        local ok, q = pcall(function() return it.p:Clone() end)
        if ok and q and near then
          q.Anchored, q.CanCollide, q.CanQuery, q.CanTouch = true, false, false, false
          q.Transparency = 0
          local cf = it.p.CFrame
          local out = cf.Position - hub
          out = V(out.X, 0, out.Z)
          out = (out.Magnitude > 0.1) and out.Unit or V(math.random() - 0.5, 0, math.random() - 0.5).Unit
          -- 桨叶甩出去：带着机身的速度 + 桨叶中段在桨盘里的切向速度（按画面上看到的转速）+ 一点往外
          local upv = (v.cf and v.cf.UpVector) or V(0, 1, 0)
          local rr = (cf.Position - hub).Magnitude
          local tang = upv:Cross(out)
          local om = ((RD and RD.rpm) or 290) / 60 * math.pi * 2 * 0.3
          spawnDebris({ { p = q, cf = cf } }, v, "R", {
            vel = v0 + tang * (om * rr * 0.5) + out * (15 + math.random() * 10) + V(0, 6 + math.random() * 8, 0),
            spin = V((math.random() - 0.5) * 6, (math.random() - 0.5) * 14, (math.random() - 0.5) * 6), noSmoke = true, vt = 90 })
        elseif ok and q then
          q:Destroy()
        end
        it.p.Transparency = 1
        it.tr0 = 1
      end
      for _, it in ipairs(M.discs or {}) do it.p.Transparency = 1 it.tr0 = 1 end
      M.blades, M.discs = {}, {}   -- AM.pose 不再按转速改它们的透明度
      M.bladesGone = true
    else
      local gone = M.wingGone or {}
      if gone.L or gone.R then return end
      local want = v.em and v.em:GetAttribute("WtaWing")   -- 最后那一下打断的是哪边（服务器 WtAir），没有就随机一边
      local rnd = WP.rng(WP.seedOf(v.id or 1))   -- 按实体编号定：每台客户端断的一样
      local side = (want == "L" or want == "R") and want or ((rnd() < 0.5) and "L" or "R")
      -- 战雷里空中大爆炸常常两边都断（12-02「跟战雷做到一样」）：四成多的机会另一边也断开甩出去——机身没了两边的升力，纯翻滚着掉
      local sides = { side }
      if rnd() < 0.45 then table.insert(sides, (side == "L") and "R" or "L") end
      local cf0 = v.cf or CFrame.new()
      for k, sd in ipairs(sides) do
        local list = AM.breakWing(M, sd)
        if near then
          local sgn = (sd == "L") and -1 or 1
          -- 带着飞机的全部速度（原来只给八成五：一断开就像被拽住）+ 往外、往上甩一点（第二边晚一点、轻一点）
          spawnDebris(list, v, sd, { vel = v0 + cf0.RightVector * sgn * (k == 1 and 22 or 16) + cf0.UpVector * (k == 1 and 12 or 7) })
        else
          for _, x in ipairs(list) do x.p:Destroy() end
        end
      end
    end
  end

  -- 着火飞完、一边机翼烧断（Fly.lua G.airWreckEnd 的 wing，12-02「先着火飞一会」）：那边外翼带着飞机这一刻的速度往外甩、翻滚着掉、
  --   断口拖油雾和黑烟（同断翼）；远处的只藏不掉
  G.airWingOff = function(v, side, vel)
    local M = v.M
    if not (M and v.def) or v.def.kind == "heli" then return end
    if (M.wingGone or {})[side] then return end
    local cp = workspace.CurrentCamera and workspace.CurrentCamera.CFrame.Position or V()
    local pos = v.cf and v.cf.Position or cp
    local list = AM.breakWing(M, side)
    if (pos - cp).Magnitude < NEAR then
      local cf0 = v.cf or CFrame.new()
      local sgn = (side == "L") and -1 or 1
      spawnDebris(list, v, side, { vel = (vel or v.vel or V()) + cf0.RightVector * sgn * 14 + cf0.UpVector * 8 })
    else
      for _, x in ipairs(list) do x.p:Destroy() end
    end
  end

  ---------------------------------------------------------------- 每帧
  local acc = 0
  G.frameConn("WtAir", function(dt)
    local st = G.fly
    G.try_(stepHud, st and st.pilot ~= false and st or nil)
    if #debris > 0 then G.try_(stepDebris, dt) end
    acc += dt
    if acc < 0.1 then return end
    acc = 0
    local cp = workspace.CurrentCamera.CFrame.Position
    for em, v in pairs(G.views or {}) do
      if v.kind == "air" and v.M and v.def and em.Parent then
        local wreck = em:GetAttribute("Wreck") == true
        local fire = not wreck and em:GetAttribute("WtaFire") == true
        local leak = not wreck and em:GetAttribute("WtaLeak") ~= nil
        local ed = wreck and 9 or engDigit(em)   -- 0 打坏、1～3 重伤、4～6 轻伤
        local hurt = ed <= 6
        local pos = v.cf and v.cf.Position or (v.root and v.root.CFrame.Position) or cp
        local dist = (pos - cp).Magnitude
        local near = dist < NEAR
        local seen = dist < NEAR * 3   -- 烟带远处也看得见（战雷几公里外就能看到一条黑烟）；火舌只画近处的
        local own = G.fly and G.fly.em == em and G.fly or nil
        local sp = (own and own.vel and own.vel.Magnitude) or (v.fl and v.fl.vel and v.fl.vel.Magnitude) or 0
        -- 断翼：那边外翼消失、掉下去（远处的只藏不掉）；落地修好了（WtaWing 清掉）外翼回来；成了残骸的不再变
        local wingA = em:GetAttribute("WtaWing")
        local gone = v.M.wingGone
        if (wingA == "L" or wingA == "R") and not (gone and gone[wingA]) then
          local list = AM.breakWing(v.M, wingA)
          if near then spawnDebris(list, v, wingA) else for _, x in ipairs(list) do x.p:Destroy() end end
        elseif wingA == nil and gone and not wreck then
          for sd in pairs(gone) do AM.restoreWing(v.M, sd) end
        end
        local S = fx[v]
        if (fire or leak or hurt) and seen and (not S or S.M ~= v.M) then
          S = build(v)
          fx[v] = S
        end
        local wp8 = em:GetAttribute("WtaP")
        if S and type(wp8) == "string" and #wp8 == 8 then
          -- 双发（12-01 晚）：每个喷口按自己那一台——打坏的那台冒烟、烧的那台喷火，好的那台照常
          local dL, dR = tonumber(wp8:sub(4, 4)) or 9, tonumber(wp8:sub(5, 5)) or 9
          if wreck then dL, dR = 9, 9 end
          local fe = em:GetAttribute("WtaFireE")
          for i = 1, #S.fire do
            local sd = S.side[i]
            local di = (sd == "L") and dL or ((sd == "R") and dR or math.min(dL, dR))
            local fi = fire and (fe == nil or fe == sd)
            setOn(S.fire[i], fi and near)
            setOn(S.smoke[i], fi and seen)
            setOn(S.haze[i], seen and not fi and di >= 4 and di <= 6)
            setOn(S.dark[i], seen and not fi and di <= 3)
          end
        elseif S then
          setOn(S.fire, fire and near)
          setOn(S.smoke, fire and seen)
          setOn(S.haze, seen and not fire and ed >= 4 and ed <= 6)
          setOn(S.dark, seen and not fire and ed <= 3)
        end
        if S then
          -- 火舌按空速吹长（慢的时候短、一团；飞得快拉成一长条）、火光一闪一闪；黑烟团按速度加密
          local t = os.clock()
          for _, f in ipairs(S.fire) do if f.on0 then f:speed(sp, t) end end
          for _, s2 in ipairs(S.smoke) do if s2.on0 then s2:speed(sp) end end
          -- 漏油：被打的那边机翼（不知道哪边就两边都冒一点；双发的也一样）
          local wing = em:GetAttribute("WtaWing")
          setOn(S.leakL, leak and seen and wing ~= "L")
          setOn(S.leakR, leak and seen and wing ~= "R")
        end
      end
    end
  end)
end

return WtAir

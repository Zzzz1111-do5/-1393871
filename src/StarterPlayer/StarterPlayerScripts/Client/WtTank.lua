--!native
--!optimize 2
-- Roblox全面大战场（客户端）——战雷式坦克界面（用户 11-24 夜「把整个游戏做成战雷」②：坦克战雷化）
--   电脑上开坦克时 VehHud 的 stepTank 每帧调 G.wtTankStep，原来 MWT 那套（右下全息车、六边形弹种钮、∧ 准星、车旁的车速牌）收起：
--   · 准星：炮现在指的地方一个圆（中心一点、左右下三道刻度），颜色就是战雷的穿深指示——照服务器 Wt.lua 同一套算
--     （WtDamage：瞄着的那一处几毫米、入射角换算的等效厚度、这种弹在这个距离的穿深、跳弹概率）：
--     绿 打得穿，黄 说不准（穿深和等效厚度差不多、或者可能跳弹），红 打不穿 / 会跳弹，没瞄着敌方车辆是白的；
--     圈外一道装填弧（顺时针走满就装好），左边剩几秒、右边测距
--   · 底部正中：弹药栏——主炮每种弹一格（数字键直接选，战雷那样）、机炮 / 机枪各一格，烟幕弹（M）、维修 / 灭火（Y）、望远镜（C）……；
--     每格一张写实弹种图（AmmoPics，Blender 按真弹渲的），选中琥珀描边 + 底边琥珀线，装填时底边进度条 + 剩几秒；打光了图去色、发数变红
--   · 左下（圆形小地图右边）：损伤示意图——俯视的车（车头朝上）：车体轮廓、履带、发动机、传动、弹药架、油箱，
--     炮塔跟着炮塔朝向转（炮管、炮闩、方向机、尾舱弹药在炮塔上）；乘员一个个小人在自己的位子上（白 好、橙 伤、灰 阵亡 / 空位）；
--     模块好的淡灰、受损黄、损毁红，刚坏的闪一下，起火的地方一团火；右边车速、档位，起火 / 维修中 / 按 Y 修的提示
local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")

local WtTank = {}

function WtTank.init(G)
  local W = require(RS:WaitForChild("WtDamage"))
  local VD = require(RS:WaitForChild("VehDefs"))
  local BAL = require(RS:WaitForChild("Ballistics"))
  local TM = require(RS:WaitForChild("TankMods"))   -- 爆反种类（穿深指示扣爆反，同服务器 Era.lua）
  local V2, UD2 = Vector2.new, UDim2.new
  local RGB = Color3.fromRGB
  local me = Players.LocalPlayer
  local cam = workspace.CurrentCamera
  local function T(k, ...) return G.T and G.T(k, ...) or k end
  local BOLD, MED = Enum.Font.Roboto, Enum.Font.Roboto
  local MONO_F = Enum.Font.RobotoMono
  local LEFT, RIGHT = Enum.TextXAlignment.Left, Enum.TextXAlignment.Right
  local TH = G.Theme   -- 统一外观（docs/style.md）
  local K = G.Kit      -- 界面公用部件（UiKit.lua）：熏黑的底牌、图标、小提示牌
  local WHITE, INK = TH.C.TEXT, TH.C.INK
  local PEN_OK, PEN_MAYBE, PEN_NO = TH.C.GOOD, TH.C.WARN, TH.C.BAD
  local AMBER = TH.C.WARN
  local M_OK, M_HURT, M_DEAD = TH.C.NEUTRAL, TH.C.WARN, TH.C.BAD
  local C_OK, C_HURT, C_DEAD = TH.C.TEXT, TH.C.WARN, TH.C.FAINT

  local gui = Instance.new("ScreenGui")
  gui.Name = "WtTank"
  gui.ResetOnSpawn = false
  gui.IgnoreGuiInset = true
  gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling   -- 底牌的反光、阴影那几层（UiKit，ZIndex 0）要压在自己的底上
  gui.DisplayOrder = 6   -- 瞄准镜的分划（Drive，5）上面：镜里弹药栏、损伤图照样是亮的（战雷）
  gui.Enabled = false
  gui.Parent = me:WaitForChild("PlayerGui")

  local function frame(parent, size, pos, color, tr, anchor)
    local f = Instance.new("Frame")
    f.Size, f.Position, f.AnchorPoint = size, pos or UD2(), anchor or V2()
    f.BackgroundColor3, f.BackgroundTransparency, f.BorderSizePixel = color or WHITE, tr or 0, 0
    f.Parent = parent
    return f
  end
  local function label(parent, text, size, pos, ts, color, font, anchor, align)
    local l = Instance.new("TextLabel")
    l.Size, l.Position, l.AnchorPoint = size, pos or UD2(), anchor or V2()
    l.BackgroundTransparency = 1
    l.Text, l.TextSize, l.TextColor3, l.Font = text or "", ts or 13, color or WHITE, font or BOLD
    l.TextXAlignment = align or Enum.TextXAlignment.Center
    l.TextStrokeTransparency, l.TextStrokeColor3 = 0.3, INK   -- 沙地、天空这种亮背景上也看得清
    l.Parent = parent
    return l
  end
  local function round(f, r)
    local c = Instance.new("UICorner")
    c.CornerRadius = r or UDim.new(0.5, 0)
    c.Parent = f
    return f
  end
  local function stroke(f, color, th, tr)
    local s = Instance.new("UIStroke")
    s.Color, s.Thickness, s.Transparency = color, th, tr or 0
    s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
    s.Parent = f
    return s
  end
  local function nk(t, v) return NumberSequenceKeypoint.new(t, v) end

  -- 平滑的进度弧（顺时针、从正上方起）：左右两半各裁一半，各自一个圆环描边，描边上的渐变一半透明、转渐变的角度就是走到哪
  --   （Roblox 没有画弧线的东西；转了角度的细方块拼的弧边缘有锯齿——用户 11-19 嫌像素感）
  local function progRing(parent, D, th, color)
    local o = { root = frame(parent, UD2(0, D, 0, D), UD2(0.5, 0, 0.5, 0), WHITE, 1, V2(0.5, 0.5)), g = {}, s = {} }
    for i = 1, 2 do   -- 1 右半、2 左半
      local clip = frame(o.root, UD2(0.5, 0, 1, 0), UD2(i == 1 and 0.5 or 0, 0, 0, 0), WHITE, 1)
      clip.ClipsDescendants = true
      local ring = round(frame(clip, UD2(2, -2 * th, 1, -2 * th), UD2(i == 1 and -1 or 0, th, 0, th), WHITE, 1))
      local s = stroke(ring, color, th, 0)
      local g = Instance.new("UIGradient")
      g.Transparency = NumberSequence.new({ nk(0, 0), nk(0.499, 0), nk(0.501, 1), nk(1, 1) })
      g.Parent = s
      o.g[i], o.s[i] = g, s
    end
    function o.set(k, col)
      local a = math.clamp(k, 0, 1) * 360
      -- 渐变方向转 a 度：方向反面那半个平面不透明——右半从正上方顺时针走到 a，过了半圈左半接着走
      o.g[1].Rotation = math.clamp(a, 0, 180)
      o.g[2].Rotation = math.clamp(a, 180, 360)
      if col then for _, s in ipairs(o.s) do s.Color = col end end
    end
    return o
  end

  ---------------------------------------------------------------- 准星（照战雷第三人称的三个标记）
  --   12-06 用户「所有准心」「不够还原」：照官方说明（warthunder.com 新闻 3781「Parallax and Updated Sights for Ground Vehicles」）和里面的截图量的重画——
  --     大圈（the large central marker）：镜头瞄的地方，炮往这里转。白色细圈，1080p 上中线直径 46 像素、线宽 2
  --     不透明小圈（the small opaque marker）：炮这一刻开火真打到的地方。直径 21 像素（大圈的 0.445）
  --     半透明小圈（the half-transparent small marker）：炮转到位以后会指着的地方（算上射界 / 俯仰限位、火线上的障碍）——
  --       和不透明小圈重合、又都在目标上，就可以开火；炮塔还在转时它先到，前面有矮墙 / 土坡挡着时它落在挡着的东西上
  --   历史模式没有穿深指示（战雷只有街机有）：小圈一直是白的，不再按打不打得穿变色；炮口被挡也不再画红叉（战雷是小圈落在挡着的东西上）。
  --   原来（用户 11-28 / 11-29）：28 像素的大圈 + 按穿深变色的小十字 + 被挡时的红叉
  --   尺寸跟着屏幕高度缩放（1080p 是 1 倍，同飞机的准星）
  local AIM = {}
  AIM.root = frame(gui, UD2(0, 90, 0, 90), UD2(0.5, 0, 0.5, 0), WHITE, 1, V2(0.5, 0.5))
  AIM.root.Name = "WtGunAim"
  AIM.scale = Instance.new("UIScale")
  AIM.scale.Parent = AIM.root
  -- 黑色的底：白线后面垫一道半透明黑（亮沙地上白线会看不见）
  stroke(round(frame(AIM.root, UD2(0, 43, 0, 43), UD2(0.5, 0, 0.5, 0), WHITE, 1, V2(0.5, 0.5))), INK, 3, 0.72)
  AIM.ring = round(frame(AIM.root, UD2(0, 44, 0, 44), UD2(0.5, 0, 0.5, 0), WHITE, 1, V2(0.5, 0.5)))
  AIM.ring.Name = "Ring"
  AIM.ringS = stroke(AIM.ring, WHITE, 2, 0.05)
  -- 两个小圈（不在大圈里面：各自跟着世界里的点走）
  local function smallRing(name, tr, z)
    local f = frame(gui, UD2(0, 30, 0, 30), UD2(0.5, 0, 0.5, 0), WHITE, 1, V2(0.5, 0.5))
    f.Name = name
    f.ZIndex = z
    local sc = Instance.new("UIScale")
    sc.Parent = f
    local sh = round(frame(f, UD2(0, 18, 0, 18), UD2(0.5, 0, 0.5, 0), WHITE, 1, V2(0.5, 0.5)))
    sh.Name = "Shade"
    sh.ZIndex = z
    stroke(sh, INK, 3, 1 - (1 - tr) * 0.3)
    local r = round(frame(f, UD2(0, 19, 0, 19), UD2(0.5, 0, 0.5, 0), WHITE, 1, V2(0.5, 0.5)))
    r.Name = "Ring"
    r.ZIndex = z
    return f, sc, stroke(r, WHITE, 2, tr)
  end
  AIM.want, AIM.wantScale, AIM.wantS = smallRing("WtGunWant", 0.6, 1)   -- 半透明：炮转到位以后
  AIM.gun, AIM.gunScale, AIM.gunS = smallRing("WtGunMark", 0.03, 2)   -- 不透明：这一刻
  -- 装填弧（用户 11-25「坦克开炮后外面那个大环装弹是顺时针从红色变成绿色」）：从正上方顺时针走满，颜色跟着进度从红经琥珀变绿，
  --   装好那一下整圈绿亮一下再收。用户 11-29「那个打完炮显示装弹的绿色环能不能和鼠标环合并」：就画在大圈上
  --   （同一道线：装填时白圈压暗，进度弧盖在上面走）
  AIM.rel = progRing(AIM.root, 48, 2, PEN_NO)
  AIM.relT = label(AIM.root, "", UD2(0, 50, 0, 14), UD2(0.5, -34, 0.5, 0), 14, AMBER, BOLD, V2(1, 0.5), RIGHT)
  AIM.rng = label(AIM.root, "", UD2(0, 70, 0, 14), UD2(0.5, 34, 0.5, 0), 14, WHITE, BOLD, V2(0, 0.5), LEFT)
  local function relColor(k)   -- 装填进度 → 红 → 琥珀 → 绿
    k = math.clamp(k or 0, 0, 1)
    if k < 0.5 then return PEN_NO:Lerp(AMBER, k / 0.5) end
    return AMBER:Lerp(PEN_OK, (k - 0.5) / 0.5)
  end
  local readyT, wasReady = -9, true

  ---------------------------------------------------------------- 穿深指示：照服务器（Wt.lua G.wtShellHit）同一套算
  local rayP = RaycastParams.new()
  rayP.FilterType = Enum.RaycastFilterType.Exclude
  local function entOf(inst)
    local ents = workspace:FindFirstChild("Ents")
    while inst and inst.Parent and inst.Parent ~= ents do inst = inst.Parent end
    return (inst and inst.Parent == ents) and inst or nil
  end
  local wq = {}   -- 给 WtDamage 查弹的：{ ammo 弹种键, id 武器号, kind }（同服务器那份武器表认弹的办法）
  -- 真外形（12-01，WtDamage.hitPlate，同服务器 Ents.lua G.castThrough）：射线碰到战雷式的车（Ents 里有 WtC 的）的命中盒（Root、车体 / 炮塔命中盒）
  --   不算——按这辆车的真外形看打没打着装甲板；没打着（盒子里的空当）这辆车的这几个盒子都不算（炮管的 GunHit 照算），接着往后找。
  --   返回 RaycastResult，或者打在板上的 { Instance, Position, Normal, Material, plate, em, d }（Position / Normal 是那块板的）
  --   t、sub：弹的类型（W.pen 的 .t）、弹种（W.subOf），板厚、跳弹按它算；out：hitPlate 的结果表（每帧复用）
  local castP = RaycastParams.new()
  castP.FilterType = Enum.RaycastFilterType.Exclude
  local function vehOf(em)
    local d = em and em:GetAttribute("WtC") and VD.get(em:GetAttribute("Model") or "")
    local root = em and em:FindFirstChild("Root")
    if not d or not root then return nil end
    return d, root
  end
  function G.rayThrough(o, v, params, ex, t, sub, out)
    local res = workspace:Raycast(o, v, params)
    if v.Magnitude < 1e-6 then return res end
    local skip = nil
    for _ = 1, 6 do
      local em = res and res.Instance and res.Instance.Name ~= "GunHit" and entOf(res.Instance)
      if not em then return res end
      local d, root = vehOf(em)
      if not d then return res end
      local H = W.plateWorld(d, root.CFrame, em:GetAttribute("Ty") or 0, o, v, t or "ke", sub, out)   -- 同服务器 Wt.lua G.wtShapeRay
      if H then
        return { Instance = res.Instance, Position = H.wp, Normal = H.wn, Material = res.Material, plate = H, em = em, d = d }
      end
      skip = skip or table.clone(ex or {})
      table.insert(skip, root)
      for _, nm in ipairs({ "HullHit", "TurHit" }) do
        local q = em:FindFirstChild(nm)
        if q then table.insert(skip, q) end
      end
      castP.FilterDescendantsInstances = skip
      res = workspace:Raycast(o, v, castP)
    end
    return res
  end
  local hp = {}   -- hitPlate 的结果表（每帧复用）
  local eraCF = nil
  local function penColor(st, I)
    local dir = I.p - I.o
    if dir.Magnitude < 1 then return nil end
    local ex = { st.em }
    if me.Character then table.insert(ex, me.Character) end
    if G.viewFolder then table.insert(ex, G.viewFolder) end
    rayP.FilterDescendantsInstances = ex
    wq.ammo, wq.id, wq.kind = I.am or (BAL.GUN[I.wid or ""] and BAL.default(I.wid, st and st.d and st.d.id, st and st.em and st.em:GetAttribute("ModShells"))) or nil,
      I.wid, I.w and I.w.kind   -- 还没换过弹种：这辆车这门炮的默认弹
    local _, a0 = W.pen(wq, 0)
    local res = G.rayThrough(I.o, dir.Unit * (dir.Magnitude + 6), rayP, ex, a0.t, W.subOf(a0), hp)
    local H = (type(res) == "table") and res.plate or nil   -- 打到地形 / 别的东西是原生的 RaycastResult：取 .plate 会报错（原来每帧报、被 pcall 吞了）
    local em = H and res.em
    if not em or em:GetAttribute("Wreck") or (em:GetAttribute("Hp") or 1) <= 0 then return nil end
    local tm = em:GetAttribute("Team")
    if tm == nil or tm == me:GetAttribute("Side") then return nil end
    local d = res.d
    local pen, a = W.pen(wq, (res.Position - I.o).Magnitude / W.M)
    if a.t == "he" and a.sub ~= "hesh" and W.tntOf then   -- 杀爆（12-01，同服务器 Wt.lua）：比这一面的厚度、不看入射角（W.effective），破片打得穿的薄皮也算
      local tnt = W.tntOf(wq)
      if tnt and tnt > 0 then pen = math.max(pen, W.fragPen(tnt, 0)) end
    end
    -- 打在还没炸的爆反块上（用户 11-27 挑刺：客户端穿深没算爆反，T-72B3、T-90M 会把破甲弹显示成能打穿）：按这辆车的爆反种类打折，同服务器 Era.lua G.eraShell
    --   12-01：照服务器的找法——顺着弹道、从打中那块板前 1.5 格往后 14 格，穿过哪一块还没炸的爆反块（原来比 res.Instance，射线不打车模，从来没对上过）
    local v = G.views and G.views[em]
    local era = v and v.M and v.M.era
    if era then
      local onBlock = false
      local du = dir.Unit
      local o2 = res.Position - du * 1.5
      for _, blk in ipairs(era) do
        if not blk.blown then
          for _, q in ipairs(blk.parts or {}) do
            if q:IsA("BasePart") then
              eraCF = q.CFrame
              local lo, ld = eraCF:PointToObjectSpace(o2), eraCF:VectorToObjectSpace(du)
              local hs = q.Size / 2
              if W.rayBox(-hs.X, -hs.Y, -hs.Z, hs.X, hs.Y, hs.Z, lo.X, lo.Y, lo.Z, ld.X, ld.Y, ld.Z, 14) then onBlock = true break end
            end
          end
        end
        if onBlock then break end
      end
      if onBlock then
        local L = TM.eraOf(d.id)
        -- 爆反型号：这辆车挂的（模型属性 Mods 的 era，同服务器 Era.lua G.eraSetup；11-27 起 96B 出厂也是 FY-4），没有才按模型自带的
        local mm = TM.decode(em:GetAttribute("Mods") or "")
        local kind = TM.ERA[mm.era or ""] or (L and TM.ERA[L.kind]) or TM.ERA.fy2
        -- 同服务器 Wt.lua（12-02 晚起）：爆反按型号减掉一截穿深（毫米）——破甲弹单装药 ce、串联 ct，穿甲弹 kem；榴弹不减
        local cut = 0
        if a.t == "ce" then cut = a.tandem and (kind.ct or 0) or (kind.ce or 400)
        elseif a.t == "ke" then cut = kind.kem or 0 end
        pen = math.max(0, pen - cut)
      end
    end
    -- 板厚、入射角、等效厚度、跳弹机会：打着的那块真板子（同服务器 Wt.lua G.wtShellHit）；先穿过履带的按间隔装甲扣穿深；只打在履带上的打不进车里
    if H.zone == "trk" then return PEN_NO end
    pen = W.spaced(H, pen, a.t)
    local eff, rp = H.eff, H.rp
    G.wtPenLast = H   -- 测试用：这一帧的穿深指示按的是哪块板
    if pen < eff * 0.92 or rp >= 0.6 then return PEN_NO end
    if pen >= eff * 1.12 and rp < 0.15 then return PEN_OK end
    return PEN_MAYBE
  end
  -- 12-06：准星不再按它变色（战雷的穿深指示只有街机模式有，历史模式没有）。算法留着：测试照样拿它和服务器对「打在同一块板上」，
  --   以后做街机模式再接回准星
  G.wtPenColor = penColor

  ---------------------------------------------------------------- 底部正中：弹药栏
  -- 用户 11-27 晚：「我需要你完全按照战雷的风格去做设计 而不是这种卡通风格……更拟真」（嫌上一版的单色剪影还是卡通）——
  --   弹种图换成写实渲染图（ReplicatedStorage.AmmoPics，tools/models/ammopics_blender.py：Blender 按真弹的结构建模、照实物涂装，
  --   真材质：黄铜、钢、可燃药筒、黑弹托……）：横放、弹头朝右、弹尖压在格子右边 6 像素，药筒往左伸出格子、最后 16 像素 UIGradient 渐隐；
  --   同一门炮的弹一个毫米 → 像素比例（M1028 就是比 M829A3 短、榴弹就是比穿甲弹粗），整排像一张弹药识别图；
  --   机枪格是一小段弹链，工具格（烟幕弹、扳手 / 灭火器、望远镜、电台话筒、激光测距仪）也是实物渲染，同一套光。
  --   用不了 EditableImage（游戏设置没开 Mesh / Image API）时退回单色剪影（icon）。
  --   界面骨架零装饰：格子平涂深色半透明底 + 1 像素细线、小圆角，不要玻璃渐变、不抬起；
  --   三组：主炮弹 | 机枪 / 其他武器 | 工具，组间一道细竖线，不要整排的底板；
  --   字只用 Theme.S 的字号，战场字黑描边：右上发数（等宽 15）、左上 12 × 12 键位框（等宽 12 灰）、选中那格左下类型（窄体 12）、
  --   右下冷却秒数（等宽 12）；整排上方名牌写这一发的全称（窄体 15 白「M829A3」+ 13 灰「· APFSDS-T」），装填时右边「装填 4.1 s」。
  --   颜色只表示状态（白、灰、琥珀、红，不用蓝）：选中（下一发装这种）琥珀细描边；装好了键位框右边一个 4 像素白点；
  --   装填中底边一道琥珀进度条从左往右匀速走、图压暗到八成，装好 120 毫秒内图回来；
  --   打空：图去色、35% 不透明、发数红 0，按它的键描边红闪两下、名牌写「无弹」；冷却：暗遮罩从上往下退 + 灰色秒数；
  --   主炮坏了（炮长阵亡 / 炮闩炮管损毁）：图 25%、发数变暗、键位框变暗，名牌右边一次红字「主炮损坏」；补给：发数每加 1 白闪 80 毫秒。
  --   动效 80～150 毫秒（线性），不跳、不缩放、不抬升、不循环闪；整排出现时淡入 150 毫秒
  -- 11-27 美术审查（17 条）以后：
  --   · 状态信号去重：「选中」和「膛内」在这个游戏里永远是同一格（换弹种就重新装填）——左边白竖条、平时的底边琥珀线去掉，
  --     底边线只在装填 / 维修时当进度条；装填秒数只写在名牌右边（格子里不再重复）；装填压暗六成 → 八成（DTC10 不再成一团泥）
  --   · 格子不挤：没选中的格子不写类型（名牌上有），图区 34 → 40 高、从 y 10 起，键位框 14 → 12；
  --     名牌后面垫一条两端渐隐的暗底（亮地面上浅灰字看得清；描边照规范 0.45）
  --   · 去掉图后面那块横向柔光（上下是硬边的一条亮横带）：渲染里加了一盏下后方的轮廓光，黑件的上下沿都勾出来了
  --   · 带药筒的左边 16 像素「先压暗、后透明」：颜色在 16 像素内从 0.25 灰到白、透明度只在最左 4 像素里从 1 到 0（读起来是药筒伸进阴影，不是雾）
  --   · 图两套：屏幕（逻辑像素）高 ≥ 850 用 2 倍图（1080p：正好 2:1；Retina Mac 1470 × 956 这类：接近 1:1），更矮的用 1 倍
  --     （1280 × 720、1366 × 768 这类低分屏格子只有 78 像素宽，2 倍图要缩 2.4 倍，没有 mipmap 时细杆断线、字成噪点）——
  --     Roblox 不给脚本看屏幕的 DPI 缩放，只能按逻辑屏高估
  --   · 上车时按格子排队解图（HudArt G.ammoPicPump：每帧一张，彩色的先、去色的后），整排都解好了才一起显示；
  --     有一格解不出 / 没有图就整排退回剪影（不混着）；只有 EditableImage 建不出来才算用不了，换车再试一次
  --   · 每帧只在值变了的时候才写属性（put；名牌的字串也只在内容变了时才拼）——M3 上省下每格每帧二十来次属性写入
  -- 11-27 美术审查第二轮以后：
  --   · 主炮坏了只说一次：原来 5 个弹种格都把发数换成红字「损坏」（左下损伤图、「按 Y 维修」也在说）——格子里发数照写
  --     （FAINT、透明 0.4），图照样压到 25%、键位框变暗；只在名牌这一行右边（装填秒数的位置）写一次红色「主炮损坏」
  --   · 装填秒数只说一次：车外的准星在屏幕上时它自己写着秒数 + 琥珀弧，名牌右边就不写；开镜、望远镜里没有那个准星
  --     （瞄准镜里只有一个装好的小方块），名牌照写
  --   · 换分辨率不闪：窗口跨过逻辑高 850（Mac 在窗口和全屏之间切）时，旧的那套图先留着显示，新的一套在后台每帧解一张，
  --     全解好了一起换（原来整排先清掉、约 18 帧后才淡入回来）
  -- 12-27 用户「目前这套ui做的太不像真正的游戏了」：整排重画。原来按 1080p 设计再缩，小窗口里字只剩七八个像素，看不清——现在按 720p 的像素设计。
  --   每格一块熏黑的底牌（上亮下暗、顶边一线反光），弹种图在上，底下一条暗带写弹种名和发数；选中的那格底牌亮起来、底边一道琥珀线；
  --   装填时淡琥珀从左往右涨满这一格，底边那道线跟着走；组与组之间只留空，不画竖线
  local AW, WW, TW, AH = 74, 62, 44, 54   -- 弹种格、别的武器格、工具格的宽；格高
  local GAP, GRP = 3, 11                  -- 格间距；组之间
  local PLATE = 25                        -- 名牌那一行
  local TAB = 15                          -- 键位牌：格子上面一条（12-04 照战雷的动作栏）
  local CAP = 17                          -- 格子底下写弹种名、发数的那条暗带
  local IMG_Y = 3                         -- 图从这里往下（图的宽高比：弹种 92 : 40、工具 56 : 40）
  local HUD_COL, HUD_SEL = K.PL.hud.col, RGB(92, 98, 100)   -- 底牌：平时、选中
  local NUM_F = TH.F.num
  local COND_F = (TH.F and TH.F.cond) or MED
  local SZ = TH.S or { tiny = 12, small = 13, body = 15 }
  local MUTE, FAINT = TH.C.MUTE, TH.C.FAINT
  local ICON = TH.C.TEXT
  local BAR = frame(gui, UD2(0, 0, 0, AH + TAB + PLATE), UD2(0.5, 0, 1, -16), WHITE, 1, V2(0.5, 1))
  BAR.Name = "WtAmmoBar"
  local barScale = Instance.new("UIScale")
  barScale.Parent = BAR
  -- 只在值变了时才写（每帧每格二十来个属性，大多数帧里都没变）：c 是这个东西自己的「上次写的值」表
  local function put(c, key, obj, prop, v)
    if c[key] ~= v then
      c[key] = v
      obj[prop] = v
    end
  end
  -- 整排后面一片软阴影（亮沙地上格子有个依托）
  local barBase = frame(BAR, UD2(1, 0, 0, AH + TAB), UD2(0, 0, 1, 0), WHITE, 1, V2(0, 1))
  barBase.Name, barBase.ZIndex = "Base", 0
  K.shadow(barBase, 16, 0.55, 0)
  -- 名牌：这一发的全称；右边装填剩几秒；后面垫一条往右渐隐的暗底（亮地面上也看得清）
  local plateBg = frame(BAR, UD2(0, 0, 0, 22), UD2(0, 0, 0, 0), RGB(12, 14, 15), 0.3)
  plateBg.Name = "PlateBg"
  do
    local g = Instance.new("UIGradient")
    g.Transparency = NumberSequence.new({ nk(0, 0), nk(0.62, 0.12), nk(1, 1) })
    g.Parent = plateBg
  end
  local ammoName = label(BAR, "", UD2(0, 420, 0, 22), UD2(0, 8, 0, 0), 16, TH.C.TEXT, COND_F, V2(0, 0), LEFT)
  ammoName.Name = "AmmoName"
  ammoName.RichText = true
  ammoName.ZIndex = 2
  ammoName.TextStrokeTransparency = 1
  local loadTxt = label(BAR, "", UD2(0, 140, 0, 22), UD2(0, 0, 0, 0), 15, AMBER, NUM_F, V2(1, 0), RIGHT)
  loadTxt.Name = "LoadTime"
  loadTxt.ZIndex = 2
  loadTxt.TextStrokeTransparency = 0.6
  local plateC = {}   -- 名牌这一行上次写的值（put）
  local function hex(c) return string.format("%02X%02X%02X", math.floor(c.R * 255 + 0.5), math.floor(c.G * 255 + 0.5), math.floor(c.B * 255 + 0.5)) end
  local MUTE_HEX = hex(MUTE)
  -- 型号（名牌）；类型（名牌「· 类型」）和每格左下的短类型按弹种（Ballistics.kindOf）、照现在的语言写（Lang 的 ammo.t / ammo.s：
  --   用户 11-28「目前局内我分辨不出来弹种 这些还是根据语言改变吧 比如我选了中文 穿甲弹就要写上」）；下表只用第一项（型号），没写的弹按 Ballistics.desig
  local AMMO_INFO = {
    m829a3 = { "M829A3", "APFSDS-T", "APFSDS" }, m830 = { "M830", "HEAT-MP-T", "HEAT-MP" }, m830a1 = { "M830A1", "MPAT", "MPAT" },
    m1028 = { "M1028", "Canister", "CAN" }, m900 = { "M900", "APFSDS-T", "APFSDS" }, m456 = { "M456A2", "HEAT-T", "HEAT" },
    m833 = { "M833", "APFSDS-T", "APFSDS" }, m392 = { "M392A2", "APDS-T", "APDS" }, m409 = { "M409", "HEAT-MP-T", "HEAT-MP" },
    dm53 = { "DM53", "APFSDS-T", "APFSDS" }, dm33 = { "DM33", "APFSDS-T", "APFSDS" }, dm43 = { "DM43", "APFSDS-T", "APFSDS" },
    t10ap = { "Type 10 APFSDS", "APFSDS", "APFSDS" }, dm12 = { "DM12", "HEAT-MP-T", "HEAT-MP" },
    dm13 = { "DM13", "APDS-T", "APDS" }, dm33l7 = { "DM33 (105)", "APFSDS-T", "APFSDS" }, dm12h = { "DM12 (105)", "HEAT-T", "HEAT" },
    dtc10 = { "DTC10-125", "APFSDS", "APFSDS" }, heat125 = { "125 mm", "HEAT-FS", "HEAT-FS" }, he125 = { "125 mm", "HE-FRAG", "HE-FRAG" },
    bm60 = { "3BM60 Svinets-2", "APFSDS", "APFSDS" }, bm42 = { "3BM42 Mango", "APFSDS", "APFSDS" }, bm22 = { "3BM22 Zakolka", "APFSDS", "APFSDS" },
    bm15 = { "3BM15", "APFSDS", "APFSDS" }, bk31 = { "3BK31", "HEAT-FS (tandem)", "HEAT-FS" }, bk18m = { "3BK18M", "HEAT-FS", "HEAT-FS" },
    of26 = { "3OF26", "HE-FRAG", "HE-FRAG" }, refleks = { "9M119M Refleks", "ATGM", "ATGM" },
    br412d = { "BR-412D", "APBC-T", "APBC" }, bk5m = { "BK-5M", "HEAT-FS", "HEAT-FS" }, of412 = { "OF-412", "HE-FRAG", "HE-FRAG" },
    apfsds69 = { "100 mm", "APFSDS", "APFSDS" },
  }
  local function ammoInfo(k)
    local a = BAL.AMMO[k]
    local kd = BAL.kindOf and BAL.kindOf(k)
    local ty = kd and T("ammo.t." .. kd) or ""
    local tag = kd and T("ammo.s." .. kd) or ((a and a.sym) or "")
    if a and a.cls == "belt" then   -- 弹带：BMPT 的 2A42 那几条按语言写了全名；别的（12-04 照战雷每辆车的弹带）用战雷的叫法，「Default」按语言写
      local nm = T("belt." .. k)
      if nm == nil or nm == "" or nm == "belt." .. k then nm = (a.name == "Default") and T("belt.def") or (a.name or k) end
      return nm, ty, tag
    end
    if a and a.cls == "jet" then   -- 游戏里的「金属射流弹」：按口径叫
      local cal = string.match(k, "%d+") or ""
      return T("wtt.jet", cal), ty, tag
    end
    local i = AMMO_INFO[k]
    if i and not (a and a.wt) then return i[1], ty, tag end   -- 照战雷弹药表盖过的弹（a.wt）：名字用战雷资料卡上的
    return (BAL.desig and BAL.desig(k)) or (a and a.name) or k, ty, tag
  end
  G.ammoInfo = ammoInfo   -- 型号、类型、短类型（测试、别的界面用）
  local slots = {}
  -- 后备图标（用不了 EditableImage 时）：单色剪影，横着放、弹头朝右，画在图片区正中 46 × 18 的一块里；b(x, y, w, h, 透明, 圆角, 转角) 以这块的中心为原点
  local function icon(box, kind)
    box:ClearAllChildren()
    local function b(x, y, w, h, tr, r, rot)
      local f = frame(box, UD2(0, w, 0, h), UD2(0.5, x, 0.5, y), ICON, tr or 0, V2(0.5, 0.5))
      f.ZIndex = 2
      if r then round(f, (r == true) and UDim.new(0.5, 0) or UDim.new(0, r)) end
      if rot then f.Rotation = rot end
      return f
    end
    local function ring(x, y, dd, th)   -- 空心圆（细线）
      local f = round(frame(box, UD2(0, dd, 0, dd), UD2(0.5, x, 0.5, y), ICON, 1, V2(0.5, 0.5)))
      f.ZIndex = 2
      stroke(f, ICON, th or 1.5, 0)
      return f
    end
    local function dark(x, y, w, h)   -- 剪影上挖一道（弹带、钨珠）：底板色
      local f = frame(box, UD2(0, w, 0, h), UD2(0.5, x, 0.5, y), TH.C.PANEL, 0.1, V2(0.5, 0.5))
      f.ZIndex = 3
      return f
    end
    if kind == "ap" then   -- 尾翼稳定脱壳穿甲弹：细长杆、三瓣弹托、尾翼
      b(1, 0, 32, 2)
      b(17.5, 0, 3, 3, nil, nil, 45)
      b(-3, 0, 10, 7, 0.35, 1)
      b(-14, -2.6, 6, 1.6, nil, nil, -32)
      b(-14, 2.6, 6, 1.6, nil, nil, 32)
      b(-16.5, 0, 1.6, 7)
    elseif kind == "heat" or kind == "mpat" or kind == "jet" then   -- 破甲 / 多用途 / 射流：弹体、圆头、炸高探针、尾翼
      b(-3, 0, 16, 7, nil, 1)
      b(6.5, 0, 7, 6, nil, 3)
      b(13.5, 0, 8, 1.6)
      b(18, 0, 3, 3, nil, true)
      b(-13.5, 0, 3, 10, 0.25, 1)
      if kind == "mpat" then b(13, 0, 2, 4) end      -- 多用途：探针上的近炸环
      if kind == "jet" then dark(-1, 0, 1.5, 7) end  -- 串联：前后两级装药中间一道
    elseif kind == "he" then   -- 杀爆弹：弹体、卵形头、引信、弹带
      b(-3, 0, 20, 8, nil, 2)
      b(8.5, 0, 9, 6.5, nil, 3.2)
      b(14, 0, 3.5, 3, nil, 1)
      dark(-8, 0, 2, 8)
    elseif kind == "can" then   -- 霰弹：平头圆筒、一排钨珠
      b(0, 0, 24, 9, nil, 1)
      for k2 = -1, 1 do dark(k2 * 6 + 3, 0, 2.5, 2.5) end
    elseif kind == "sam" then   -- 导弹：弹体、头、前后两组翼
      b(0, 0, 28, 3, nil, 1.5)
      b(15, 0, 4, 4, nil, true)
      b(7, 0, 2, 8, 0.2)
      b(-11, 0, 3, 10, 0.2)
    elseif kind == "ac" then   -- 机炮弹：两发
      for _, y in ipairs({ -3.5, 3.5 }) do
        b(-4, y, 13, 4.5, nil, 1)
        b(5.5, y, 7, 3.8, nil, 1.9)
      end
    elseif kind == "mg" then   -- 机枪弹：一排三发
      for _, y in ipairs({ -5, 0, 5 }) do
        b(-3, y, 11, 2.8, nil, 1)
        b(4.5, y, 5, 2.6, nil, 1.3)
      end
    elseif kind == "smoke" then   -- 烟幕弹：发射筒 + 三团烟（淡）
      b(-7, 0, 11, 9, nil, 1)
      b(-1, 0, 2, 7)
      b(5, -2, 8, 8, 0.45, true)
      b(10, 1.5, 7, 7, 0.58, true)
      b(4.5, 3.5, 6, 6, 0.66, true)
    elseif kind == "scout" or kind == "bino" then   -- 侦察、车长望远镜：望远镜（两个细线圆 + 中间连接）
      ring(-6, 1, 11)
      ring(6, 1, 11)
      b(0, -1, 4, 3)
      b(-6, -6, 5, 3, 0.3, 1)
      b(6, -6, 5, 3, 0.3, 1)
    elseif kind == "arty" then   -- 火炮支援：野战电台话筒（同写实图：弯手柄、两头朝下的听筒 / 话筒、背上的按讲键；原来画的是准星，两套图意思不一样）
      b(0, -2.5, 24, 3.4, nil, 1.7)
      b(-12, 1.5, 7, 6.5, nil, 2, -14)
      b(12, 1.5, 6, 5.5, nil, 2, 14)
      b(0, -5.5, 8, 2, 0.3, 1)
    elseif kind == "ext" then   -- 灭火器
      b(-2, 1, 16, 7, nil, 2)
      b(7.5, -2.5, 6, 2)
      b(4, -5, 4, 2)
    else   -- 维修：扳手（斜着的柄 + 开口的头）
      b(-2, 2, 22, 3, nil, 1.5, -35)
      local hd = ring(8, -6, 8, 2.2)
      hd.Rotation = -35
      dark(10.5, -8.5, 3.5, 3.5)
    end
  end
  local function newSlot(i)
    local s = {}
    s.f = frame(BAR, UD2(0, AW, 0, AH), UD2(0, 0, 1, 0), WHITE, 0, V2(0, 1))
    s.f.Name = "Slot" .. i
    s.f.ClipsDescendants = true
    K.skin(s.f, "hud", {})
    s.st = s.f:FindFirstChild("SkinS")
    s.ld = frame(s.f, UD2(0, 0, 1, 0), nil, AMBER, 0.86)   -- 装填：淡琥珀从左往右涨满
    s.ld.Name = "Load"
    s.ld.ZIndex = 1
    s.ld.Visible = false
    s.img = Instance.new("ImageLabel")
    s.img.Name = "Pic"
    s.img.BackgroundTransparency = 1
    s.img.BorderSizePixel = 0
    s.img.ZIndex = 2
    s.img.Visible = false
    s.img.Parent = s.f
    -- 药筒往左伸出格子：最左边 16 像素「先压暗、后透明」——颜色从 0.25 灰过到白（药筒伸进阴影里），
    --   透明度只在最左 4 像素里从 1 到 0（原来浅色药筒整段透明渐隐，读成一团往左淡出的白雾）；图不伸出去的（125 毫米分装弹、工具）关掉
    s.imgFade = Instance.new("UIGradient")
    do
      local e, f = 16 / 92, 4 / 92
      local g0 = Color3.new(0.25, 0.25, 0.25)
      s.imgFade.Color = ColorSequence.new({ ColorSequenceKeypoint.new(0, g0), ColorSequenceKeypoint.new(e * 0.5, g0:Lerp(WHITE, 0.62)),
        ColorSequenceKeypoint.new(e, Color3.new(1, 1, 1)), ColorSequenceKeypoint.new(1, Color3.new(1, 1, 1)) })
      s.imgFade.Transparency = NumberSequence.new({ nk(0, 1), nk(f * 0.5, 0.4), nk(f, 0), nk(1, 0) })
    end
    s.imgFade.Enabled = false
    s.imgFade.Parent = s.img
    s.ic = frame(s.f, UD2(0, 46, 0, 18), UD2(0.5, 0, 0, 20), WHITE, 1, V2(0.5, 0.5))   -- 后备：单色剪影
    s.ic.Name = "Icon"
    s.ic.ZIndex = 2
    s.cap = frame(s.f, UD2(1, 0, 0, CAP), UD2(0, 0, 1, 0), RGB(6, 7, 8), 0.5, V2(0, 1))   -- 底下那条暗带
    s.cap.Name = "Cap"
    s.cap.ZIndex = 3
    s.mask = frame(s.f, UD2(1, 0, 0, 0), UD2(0, 0, 1, 0), RGB(6, 7, 8), 0.35, V2(0, 1))   -- 冷却：暗遮罩，从上往下退
    s.mask.Name = "Cooldown"
    s.mask.ZIndex = 4
    s.mask.Visible = false
    -- 键位牌（12-04 照战雷的动作栏：键位在格子上面的一条小牌子里）。挂在 BAR 上（格子自己裁剪子零件），排格子时跟着格子摆
    s.keyBox = frame(BAR, UD2(0, AW, 0, TAB), UD2(0, 0, 1, -AH), RGB(16, 18, 19), 0.22, V2(0, 1))
    s.keyBox.Name = "KeyTab" .. i
    s.keyBox.ZIndex = 3
    s.key = label(s.keyBox, "", UD2(1, 0, 1, 0), nil, 12, MUTE, NUM_F)
    s.key.Name = "Key"
    s.key.ZIndex = 4
    s.key.TextStrokeTransparency = 1
    s.nBg = frame(s.f, UD2(0, 30, 0, CAP), UD2(1, 0, 1, 0), WHITE, 1, V2(1, 1))   -- 补给：发数后面白闪一下
    s.nBg.ZIndex = 4
    s.n = label(s.f, "", UD2(0, 46, 0, CAP), UD2(1, -5, 1, 0), 15, WHITE, NUM_F, V2(1, 1), RIGHT)
    s.n.Name = "Count"
    s.n.ZIndex = 5
    s.n.TextStrokeTransparency = 1
    s.tag = label(s.f, "", UD2(1, -10, 0, CAP), UD2(0, 5, 1, 0), 12, MUTE, COND_F, V2(0, 1), LEFT)   -- 弹种短名（每格都写，选中的白）
    s.tag.Name = "Tag"
    s.tag.ZIndex = 5
    s.tag.TextStrokeTransparency = 1
    s.tag.TextTruncate = Enum.TextTruncate.AtEnd
    s.tag.Visible = false
    s.tm = label(s.f, "", UD2(1, 0, 0, 18), UD2(0.5, 0, 0.5, 0), 15, WHITE, NUM_F, V2(0.5, 0.5))   -- 冷却秒数：格子正中
    s.tm.Name = "Secs"
    s.tm.ZIndex = 5
    s.tm.TextStrokeTransparency = 0.7
    s.line = frame(s.f, UD2(1, 0, 0, 2), UD2(0, 0, 1, 0), RGB(6, 7, 8), 0.35, V2(0, 1))   -- 底边：选中的一道琥珀线；装填 / 维修时就是进度
    s.line.Name = "Line"
    s.line.ZIndex = 6
    s.line.Visible = false
    s.fill = frame(s.line, UD2(0, 0, 1, 0), nil, AMBER, 0)
    s.fill.ZIndex = 6
    s.kind, s.pic = nil, nil
    s.selK, s.bri, s.emptyT, s.nFlashT, s.lastN = 0, 1, -9, -9, nil
    s.c = {}   -- put：每个属性上次写的值
    s.x = 0
    slots[i] = s
    return s
  end

  -- 这辆车的弹药栏：主炮每种弹一格，别的武器一格，再加烟幕弹、维修 / 灭火
  local slotDef, slotKey = {}, nil
  local loadX = 0   -- 名牌右边「装填」写到哪（武器那几组的右边）
  -- 带了哪几种弹：服务器 Wt.lua 的 AmL 把这门炮所有弹种都写上（没带的 0 发）——出车以后出现过大于 0 发的就算带了（补给多出来的也算）
  local carriedBy = setmetatable({}, { __mode = "k" })   -- [车模型] = { [弹种] = true }
  local amlSeen = setmetatable({}, { __mode = "k" })     -- [车模型] = 上次解析过的 AmL 字串（没变就不再 gmatch：每帧都要问）
  local function carriedOf(em)
    if not em then return nil end
    local L = em:GetAttribute("AmL")
    if type(L) ~= "string" or L == "" then return nil end
    local c = carriedBy[em]
    if not c then
      c = {}
      carriedBy[em] = c
    end
    if amlSeen[em] ~= L then
      amlSeen[em] = L
      for k, n in string.gmatch(L, "([%w_]+):(%d+)") do if tonumber(n) > 0 then c[k] = true end end
    end
    return c
  end
  G.wtCarried = carriedOf   -- Drive 的 ammoList（Q 换弹）也只在带了的里面转
  -- 11-27 用户：「训练场有时候显示按4是切换射流 但是实际上切换不了」「如果我没有携带 就不要显示了吧」——这门炮的弹种原来全列出来、按位置编号，
  --   可车上只能打研究过的前 ModAmmo 种、带了的那几种（Drive ammoList / 服务器 Armor.lua 只认这些），按了换不过去。
  --   现在：没研究的、没带的不显示；剩下的弹和武器从 1 往下连着编（打光了的那格还在，发数红）
  local lastBuild = {}   -- 上一帧的（车型、研究到第几种、AmL 字串）：都没变就直接用排好的格子（不每帧拼键、排序）
  local function buildSlots(d, st)
    local em = st and st.em
    local nAm = em and em:GetAttribute("ModShells")   -- 研究过的弹（「弹,弹,弹」；没有 = 不限）
    local aml = em and em:GetAttribute("AmL")
    local fnTag = tostring(G.aaFcsActive ~= nil and G.aaFcsActive() == true) .. tostring(em and em:GetAttribute("Plow") ~= nil)
      .. tostring(G.aaRadarPower ~= nil and G.aaRadarPower() ~= nil)
      .. tostring(em and em:GetAttribute("ModSmoke")) .. tostring(em and em:GetAttribute("ModEss")) .. tostring(em and em:GetAttribute("ModArty"))
    if lastBuild.d == d and lastBuild.nAm == nAm and lastBuild.aml == aml and lastBuild.em == em and lastBuild.fn == fnTag and slotKey then return slotDef end
    lastBuild.d, lastBuild.nAm, lastBuild.aml, lastBuild.em, lastBuild.fn = d, nAm, aml, em, fnTag
    local car = carriedOf(em)
    local carKeys = {}
    for k in pairs(car or {}) do table.insert(carKeys, k) end
    table.sort(carKeys)
    local fnList = G.FUNC_KEYS and G.FUNC_KEYS.tank(st) or {}
    local fnSig = {}
    for i, fk in ipairs(fnList) do fnSig[i] = fk.fn .. "=" .. fk.key end
    local key = d.id .. ":" .. table.concat(d.weapons or {}, ",") .. ":" .. tostring(nAm) .. ":" .. table.concat(carKeys, "+") .. ":" .. table.concat(fnSig, ",")
    if slotKey == key then return slotDef end
    slotKey = key
    slotDef = {}
    for wi, wid in ipairs(d.weapons or {}) do
      local w = VD.W[wid]
      local list = BAL.GUN[wid] and BAL.usable(wid, d.id, nAm)   -- 这辆车的这门炮现在能打的弹（照战雷那辆车的弹药表 + 研究了的）
      if list then
        local carHere = false   -- 带弹的账（AmL）只记主炮那一门：别的（BMPT 的「攻击-T」两种弹）不按它筛
        for _, k in ipairs(list) do if car and car[k] then carHere = true break end end
        for _, k in ipairs(list) do
          local a = BAL.AMMO[k]
          local cls = a and a.cls or "ap"
          local usable = (not carHere or car[k] == true)
          if usable then
            local _, _, tag = ammoInfo(k)
            table.insert(slotDef, { k = "am", wi = wi, wid = wid, am = k, icon = (cls == "atgm") and "sam" or cls, tag = tag })
          end
        end
      elseif w then
        local ic = (w.kind == "gun") and "mg" or ((w.kind == "sam" or w.kind == "atgm" or w.kind == "rkt") and "sam" or ((w.kind == "arty" or (w.dmg or 0) >= 300) and "he" or "ac"))
        local tg = T((w.kind == "atgm") and "ammo.s.atgm" or ((w.kind == "rkt") and "ammo.w.rkt" or ("ammo.w." .. ic)))   -- 机枪 / 机炮 / 防空导弹 / 榴弹 / 火箭弹：也按语言
        table.insert(slotDef, { k = "w", wi = wi, wid = wid, icon = ic, tag = tg })
      end
    end
    for i, sd in ipairs(slotDef) do sd.num = (i <= 9) and i or nil end   -- 1～9（BMPT 研究满了九格）
    -- 12-04 照战雷：烟幕弹、发动机烟幕、炮火支援是改装——没研究的那一格不出（服务器出车时写 ModSmoke / ModEss / ModArty = 0）
    local function modOn(attr) return not (em and em:GetAttribute(attr) == 0) end
    if modOn("ModSmoke") then table.insert(slotDef, { k = "smoke", icon = "smoke", keyTxt = "M" }) end   -- 11-25 起烟幕是 M（X 是按住透视自己的车）
    if d.ess and modOn("ModEss") then table.insert(slotDef, { k = "ess", icon = "smoke", keyTxt = "U" }) end   -- 发动机烟幕（战雷的 ESS：BMPT、T-90、T-72B3、T-80U）
    table.insert(slotDef, { k = "fix", icon = "fix", keyTxt = "Y" })
    table.insert(slotDef, { k = "bino", icon = "bino", keyTxt = "C" })   -- 车长望远镜（用户 11-27，Drive / GunSight）
    if d.cat == "apc" or d.cat == "aa" then table.insert(slotDef, { k = "scout", icon = "scout", keyTxt = "G" }) end   -- 轻型车才能侦察（战雷）
    if d.cat ~= "aa" and modOn("ModArty") then table.insert(slotDef, { k = "arty", icon = "arty", keyTxt = "K" }) end   -- 防空车不能叫火炮
    -- 12-03 用户「载具工具列表显示不全 … 包括坦克aa车」「像选择武器挂载的那样有图标」「而且要在武器的那一排」：
    --   工具格后面接着这辆车的功能格（G.FUNC_KEYS.tank），一格一个图标（FuncIcons.lua）、左上按键、左下名字；开着的那格亮框。
    --   12-03 再改（「图标太多 只把用得上留住 参考战雷」）：战雷的坦克动作栏只有弹、烟幕、维修、灭火、望远镜、火炮——功能格只留
    --   扫雷犁（装了的车）、防空车的雷达开关（有雷达的车），图标是立体图
    for _, fk in ipairs(fnList or {}) do
      table.insert(slotDef, { k = "fn", fn = fk.fn, keyTxt = fk.key, tag = fk.label })
    end
    for i = #slots + 1, #slotDef do newSlot(i) end
    -- 排：主炮弹 | 机枪 / 其他武器 | 工具，组间空开
    local x, prevG = 0, nil
    loadX = 0
    for i, s in ipairs(slots) do
      local sd = slotDef[i]
      s.f.Visible = sd ~= nil
      s.keyBox.Visible = sd ~= nil
      if sd then
        local grp = (sd.k == "am") and 1 or ((sd.k == "w") and 2 or ((sd.k == "fn") and 4 or 3))
        local wide = grp == 1 or grp == 2   -- 弹种 / 武器宽格；工具、功能窄格
        if prevG and grp ~= prevG and not (prevG == 3 and grp == 4) then x += GRP - GAP end
        prevG = grp
        s.kind, s.pic = nil, nil   -- 换车：下一帧重新装图
        s.img.Visible, s.ic.Visible = false, false
        s.c = {}                   -- put 的缓存清掉：这一格下一帧全部重写
        s.lastN = nil
        -- 机枪那格写「空格」（11-27 起按住空格打机枪；数字键照样能把它选成左键的武器）
        s.keyTxt = (sd.k == "w" and sd.icon == "mg") and T("wtt.space") or (sd.num and tostring(sd.num) or (sd.keyTxt or ""))
        s.key.Text = s.keyTxt
        s.tag.Text = sd.tag or ""
        local sw = (grp == 1) and AW or (wide and WW or TW)
        s.w = sw
        s.f.Size = UD2(0, sw, 0, AH)
        s.f.Position = UD2(0, x, 1, 0)
        s.keyBox.Size = UD2(0, sw, 0, TAB)
        s.keyBox.Position = UD2(0, x, 1, -AH)
        -- 图：弹种 / 武器横贯整格、压在暗带上面；工具格放正中
        local capOn = wide or sd.k == "fn" or sd.k == "smoke"
        s.cap.Visible = capOn
        if wide then
          s.img.Size, s.img.Position = UD2(0, sw, 0, sw * 40 / 92), UD2(0, 0, 0, IMG_Y + math.max(0, (AH - CAP - IMG_Y - sw * 40 / 92) / 2))
        else
          s.img.Size, s.img.Position = UD2(0, sw - 2, 0, (sw - 2) * 40 / 56), UD2(0, 1, 0, capOn and 4 or (AH - (sw - 2) * 40 / 56) / 2)
        end
        s.ic.Position = UD2(0.5, 0, 0, capOn and (AH - CAP) / 2 + 1 or AH / 2)
        s.x = x
        x += sw + GAP
        if grp < 3 then loadX = x - GAP end
      end
    end
    local w = math.max(0, x - GAP)
    BAR.Size = UD2(0, w, 0, AH + TAB + PLATE)
    loadTxt.Position = UD2(0, (loadX > 0) and loadX or w, 0, 0)
    return slotDef
  end

  -- 这一格还剩几发（nil = 不计数）
  local amlStr, amlN = nil, {}   -- AmL 解析好的 [弹种] = 几发（字串变了才重新解析：每帧每格都要问）
  local function countOf(sd, st)
    local vs = G.S and G.S.veh
    local em = st and st.em
    if sd.k == "am" or sd.k == "w" then
      local am = vs and vs.ammo and vs.ammo[sd.wid]
      local tot = am and (am[1] + am[2]) or nil
      if sd.k == "am" and em then   -- ④ 配弹：每种弹各剩几发（服务器 Wt.lua 写 AmL = "m829a3:20,m830:12,…"）
        local L = em:GetAttribute("AmL")
        if L ~= amlStr then
          amlStr, amlN = L, {}
          if type(L) == "string" then for k, n in string.gmatch(L, "([%w_]+):(%d+)") do amlN[k] = tonumber(n) end end
        end
        local n = amlN[sd.am]
        if n then tot = n end
      end
      return tot
    elseif sd.k == "smoke" then
      return vs and vs.smoke or 0
    end
    return nil
  end
  local capBy = setmetatable({}, { __mode = "k" })   -- [车模型] = { [弹种 / 武器] = 出车以后见过的最多发数 }（剩两成变琥珀）
  local noAmmoT = -9

  -- 数字键：照底部弹药栏一格一个数（主炮的弹种在前，战雷那样 1 穿甲 / 2 破甲……）；Drive.lua 先问这里
  local usedSt = nil   -- 这一趟开的车画过战雷界面（电脑布局）：开着瞄准镜时数字键也照这个排
  G.wtKeySlot = function(st, i)
    if not (st and st.d and st == usedSt) then return false end
    local sd, si = nil, nil
    for j, x in ipairs(buildSlots(st.d, st)) do if x.num == i then sd, si = x, j break end end
    if not sd then return false end
    if countOf(sd, st) == 0 and slots[si] then   -- 打空了的：描边红闪两下、名牌写「无弹」
      slots[si].emptyT = os.clock()
      noAmmoT = os.clock()
      if sd.k == "am" then return true end   -- 这种弹没有了：不换（原来照样换过去、白装填一遍，打出去的是服务器挑的别的弹）
    end
    st.wi = sd.wi
    if sd.k == "am" and G.driveAmmo then G.driveAmmo(sd.am) end   -- 换弹种：Drive 的 cycleAmmo（装好了的排在下一发，正在装的换成这种）
    return true
  end
  -- 扣了扳机、这件武器一发都没有了（Drive tryFire）：正用着的那格红闪两下、名牌写「无弹」；弹药栏没画着（手机布局）返回 false
  function G.wtNoAmmo(st, wid)
    if not (gui.Enabled and st == usedSt) then return false end
    local pick = nil
    for j, x in ipairs(slotDef) do
      if x.wid == wid and slots[j] and (not pick or x.am == (G.driveCurAm and G.driveCurAm())) then pick = j end
    end
    if not pick then return false end
    slots[pick].emptyT = os.clock()
    noAmmoT = os.clock()
    return true
  end

  local barShownT, lastBarT = -9, nil
  -- 写实图这一排的状态：整排一起出、一格不行整排退回剪影（11-27 美术审查第 16 条：原来一排里写实图、剪影会混着）
  --   key 这辆车的格子；k 正在显示的那一套（1 / 2 倍）；state "wait" 模块还没到 / "decoding" 排队解着 / "ok" 都解好了 / "fallback" 整排剪影；
  --   need / gray：这一排要的彩色图、去色图的名字；nextK：屏幕跨过 850、要换另一套时，后台在解的那一套（解好了才换，旧的一直显示着）；
  --   badK[k]：那一套解不出（不再试，留着旧的）
  local row = { key = nil, k = 2, state = "wait", need = nil, gray = nil, okT = -9, nextK = nil, badK = {} }
  local retried = {}  -- [格子 key] = true：用不了 EditableImage 时，换到这辆车只再试一次
  -- 这一格可能用到的图：弹种 / 武器一张，工具格一张（维修那格起火时换灭火器：两张都要）；没有图返回 nil
  local function picNames(sd)
    if sd.k == "fn" then return {} end   -- 功能格：图标是画出来的（FuncIcons），不要写实图
    if sd.k == "am" then
      local n = G.ammoPicName("ammo", sd.am)
      return n and { n } or nil
    elseif sd.k == "w" then
      local n = G.ammoPicName("w", sd.wid)
      return n and { n } or nil
    elseif sd.k == "fix" then
      local a, b = G.ammoPicName("tool", "fix"), G.ammoPicName("tool", "ext")
      return (a and b) and { a, b } or nil
    end
    local n = G.ammoPicName("tool", sd.icon)
    return n and { n } or nil
  end
  local function counted(sd) return sd.k == "am" or sd.k == "w" or sd.k == "smoke" end   -- 会打空：去色的也要
  -- 一套图（k 倍）排进解码队列：彩色的先（整排要等它们），去色的跟着（打空那一下不用现解）
  local function wantSet(k)
    for _, n in ipairs(row.need) do G.ammoPicWant(n, false, k) end
    for _, n in ipairs(row.gray) do G.ammoPicWant(n, true, k) end
  end
  -- 这一套解好了没有（withGray：去色的也算上——后台换套时等它们也好，免得打空的那格先闪一下彩色）：true 好了 / false 有一张解不出 / nil 还在解
  local function setDone(k, withGray)
    local done = true
    for pass = 1, withGray and 2 or 1 do
      for _, n in ipairs((pass == 1) and row.need or row.gray) do
        local r = G.ammoPic(n, pass == 2, k)
        if r == false then return false end
        if r == nil then done = false end
      end
    end
    return done or nil
  end
  -- wantK：按现在的屏幕该用哪一套（逻辑屏高 ≥ 850 用 2 倍、更矮的用 1 倍，见上面的说明）
  local function stepRow(def, t, wantK)
    if not G.ammoPicState then
      row.state = "fallback"
      return
    end
    if row.key ~= slotKey then   -- 换车 / 格子变了：整排重来（先空着，都解好了一起淡入）
      row.key, row.k, row.state, row.need, row.gray, row.names = slotKey, wantK, "wait", nil, nil, nil
      row.nextK, row.badK = nil, {}
      for _, s in ipairs(slots) do s.pic = nil end
      if G.ammoPicState() == "broken" and not retried[slotKey] then   -- 换车：用不了 EditableImage 的再试一次
        retried[slotKey] = true
        if G.ammoPicRetry then G.ammoPicRetry() end
      end
    elseif row.state ~= "ok" and row.k ~= wantK and row.state ~= "fallback" then
      row.k = wantK   -- 还没出图：直接改解另一套
      if row.state == "decoding" then wantSet(wantK) end
    elseif row.state == "ok" and wantK ~= row.k and row.nextK ~= wantK and not row.badK[wantK] then
      row.nextK = wantK   -- 只是屏幕跨过了 850：旧的那套先留着显示，新的一套在后台解（不清空、不重新淡入）
      wantSet(wantK)
    elseif row.nextK and wantK == row.k then
      row.nextK = nil     -- 又跨回来了
    end
    local stt = G.ammoPicState()
    if row.state == "wait" then
      if stt == "ready" then
        local color, gray, names = {}, {}, {}
        for i, sd in ipairs(def) do
          local ns = picNames(sd)
          if not ns then   -- 有一格没有图：整排用剪影
            row.state = "fallback"
            return
          end
          names[i] = ns   -- 每格的图名记下来（每帧不用再查、再建表）
          for _, n in ipairs(ns) do
            table.insert(color, n)
            if counted(sd) then table.insert(gray, n) end
          end
        end
        row.need, row.gray, row.names = color, gray, names
        wantSet(row.k)
        row.state = "decoding"
      elseif stt == "failed" or stt == "broken" then
        row.state = "fallback"
      end
    end
    if row.state == "decoding" or row.state == "ok" then
      G.ammoPicPump()   -- 每帧最多解一张
      if G.ammoPicState() == "broken" then
        row.state = "fallback"
        return
      end
      if row.state == "decoding" then
        local d = setDone(row.k)
        if d == false then
          row.state = "fallback"
          return
        elseif d then
          row.state, row.okT = "ok", t
        end
      elseif row.nextK then   -- 后台那一套：都解好了就换过去（每格的图名带着 @k，下一段逐格换图，不淡入）；解不出就留着旧的
        local d = setDone(row.nextK, true)
        if d == false then
          row.badK[row.nextK], row.nextK = true, nil
        elseif d then
          row.k, row.nextK = row.nextK, nil
        end
      end
    end
  end
  local fnOn = {}
  local function stepBar(st, I)
    local d = st.d
    local def = buildSlots(d, st)
    table.clear(fnOn)
    if G.FUNC_KEYS then   -- 功能格这一帧开着没有（瞄准镜、雷达、扫雷犁……）
      for _, fk in ipairs(G.FUNC_KEYS.tank(st)) do if fk.on then fnOn[fk.fn] = true end end
    end
    local f = st.fcs
    local em = st.em
    local fire = em and em:GetAttribute("WtF") == true
    local fix = em and (em:GetAttribute("WtFix") or em:GetAttribute("WtTrk"))   -- 整车维修 / 自己接履带
    local gunOk = not (em and em:GetAttribute("WtGun") == false)
    local t = os.clock()
    local dt = lastBarT and math.clamp(t - lastBarT, 0, 0.1) or 0
    lastBarT = t
    local caps = em and capBy[em]
    if em and not caps then
      caps = {}
      capBy[em] = caps
    end
    stepRow(def, t, (cam.ViewportSize.Y >= 850) and 2 or 1)
    local picK = row.k   -- 正在显示的那一套
    local pa = math.clamp((t - row.okT) / 0.12, 0, 1)   -- 整排写实图解好那一下淡入 120 毫秒
    local curName, curType, curLoad = "", "", nil
    local gunDmg = false   -- 主炮坏了（有主炮弹种格的车）：名牌右边写一次「主炮损坏」
    for i, sd in ipairs(def) do
      local s = slots[i]
      local c = s.c
      local sel, empty, cnt = false, false, ""
      local nxt = false   -- 排在下一发（膛里还是别的弹，打出去以后装它）
      local ic = sd.icon
      local fillK, timeTxt = nil, ""
      local reloading, cool, dmg = false, false, false
      local tot = countOf(sd, st)
      if sd.k == "am" or sd.k == "w" then
        cnt = tot and tostring(tot) or "∞"
        empty = tot == 0
        if sd.k == "am" then
          local c0 = (I and I.wid == sd.wid and I.am) or (f and f.am)
            or (BAL.GUN[sd.wid] and BAL.default(sd.wid, st and st.d and st.d.id, st and st.em and st.em:GetAttribute("ModShells")))
          sel = st.wi == sd.wi and c0 == sd.am
          nxt = not sel and st.wi == sd.wi and st.amNx ~= nil and st.amNx[sd.wid] == sd.am
          dmg = not gunOk
          gunDmg = gunDmg or dmg
          if sel then
            local nm, ty = ammoInfo(sd.am)
            curName, curType = nm, ty
            -- 穿深（用户 11-28 夜「然后各种炮弹类型都要显示穿深」）：名牌上类型后面写这一发 0 米的穿深（同服务器、准星穿深指示的 WtDamage.pen）
            local okP, pm = pcall(W.pen, { ammo = sd.am, id = sd.wid }, 0)
            if okP and type(pm) == "number" and pm > 0 then
              curType = ((curType ~= "") and (curType .. "   ") or "") .. T("wta.pen", math.floor(pm + 0.5))   -- 12-06「ai感强」：不用「·」串
            end
          end
        else
          sel = st.wi == sd.wi
          if sel then curName, curType = T("vw." .. sd.wid), "" end
        end
        if sel and I and I.ready == false then   -- 装填：秒数只写一处（格子里不写；车外准星写着的时候名牌也不写，见下面）
          reloading = true
          fillK = math.clamp(I.relK or 0, 0, 1)
          curLoad = I.left or 0
        end
      elseif sd.k == "smoke" then
        cnt, empty = tostring(tot or 0), (tot or 0) <= 0
      elseif sd.k == "arty" then   -- 火炮支援：冷却（服务器时间）；侦察助攻多给的次数写在右上
        local cd = me:GetAttribute("WtArtyCd")
        local left = cd and (cd - workspace:GetServerTimeNow()) or 0
        local bonus = me:GetAttribute("WtArtyBonus")
        if left > 0 and not bonus then
          cool = true
          fillK, timeTxt = 1 - left / 120, string.format("%ds", math.ceil(left))
        end
        cnt = bonus and ("+" .. bonus) or ""
      elseif sd.k == "ess" then   -- 发动机烟幕：冷却（服务器时间，Armor.lua 写 EssCd）
        local cd = st.em and st.em:GetAttribute("EssCd")
        local left = cd and (cd - workspace:GetServerTimeNow()) or 0
        if left > 0 then
          cool = true
          fillK, timeTxt = 1 - left / 45, string.format("%ds", math.ceil(left))
        end
        cnt = ""
      elseif sd.k == "fn" then   -- 功能格：开着的（瞄准镜、雷达开机、扫雷犁放下）亮框
        cnt = ""
        sel = fnOn[sd.fn] == true
      elseif sd.k == "scout" then
        cnt = ""
      elseif sd.k == "bino" then   -- 望远镜开着：这格选中
        cnt = ""
        sel = st.binoc == true
      else   -- 维修 / 灭火：起火时换成灭火器；修的时候底边进度
        if fire then ic = "ext" end
        if fix then fillK = fix end
        cnt = ""
      end
      -- 剩两成变琥珀：按出车以后见过的最多发数算；补给加了一发白闪一下
      local capKey = sd.am or sd.wid or sd.k
      if tot and caps then
        caps[capKey] = math.max(caps[capKey] or 0, tot)
        if s.lastN and tot > s.lastN then s.nFlashT = t end
        s.lastN = tot
      end
      local low = tot and caps and caps[capKey] and caps[capKey] > 0 and tot <= caps[capKey] * 0.2
      -- 图：写实渲染图（AmmoPics，整排解好了才出）；打空了换去色的（还没解好先用彩色的）；整排退回时单色剪影
      local showPic = row.state == "ok" and sd.k ~= "fn"
      if showPic then
        local ns = row.names and row.names[i]
        local pname = ns and ((sd.k == "fix" and fire) and ns[2] or ns[1]) or nil
        local gray = (empty and pname ~= nil and G.ammoPic(pname, true, picK)) and true or false
        local want = pname and (pname .. (gray and "#g" or "") .. "@" .. picK) or nil
        if s.pic ~= want then
          s.pic = want
          local ok = pname ~= nil and G.ammoPicOn(s.img, pname, gray, picK) == true
          if ok then
            s.imgFade.Enabled = G.ammoPicFade(pname)
            c.imgTr, c.imgCol = nil, nil   -- 换了图：亮度、透明度重写
          else
            row.state = "fallback"   -- 有一格装不上：整排退回剪影
            showPic = false
          end
        end
        if showPic and empty and pname and G.ammoPic(pname, true, picK) == false then   -- 去色的解不出：也整排退回
          row.state = "fallback"
          showPic = false
        end
      end
      local showIcon = row.state == "fallback" and sd.k ~= "fn"
      put(c, "imgV", s.img, "Visible", showPic)
      put(c, "icV", s.ic, "Visible", showIcon)
      if sd.k == "fn" then   -- 画出来的图标：换了功能才重画；开着白、平时灰
        if s.fnName ~= sd.fn then
          if s.fni then s.fni:Destroy() end
          s.fni = G.funcIcon and G.funcIcon(s.f, sd.fn, 28) or nil
          if s.fni then
            s.fni.Position = UD2(0.5, 0, 0, (AH - CAP) / 2 + 1)
            s.fni.ZIndex = 2
          end
          s.fnName = sd.fn
        end
        if s.fni then
          s.fni.Visible = true
          G.funcIconColor(s.fni, sel and TH.C.TEXT or MUTE, sel and 0 or 0.15)
        end
      elseif s.fni and s.fni.Visible then
        s.fni.Visible = false
      end
      if showIcon and s.kind ~= ic then
        s.kind = ic
        icon(s.ic, ic)
        c.icTr = nil
      end
      -- 状态 → 样子（选中 100 毫秒过渡；装填时图压暗到八成，装好 120 毫秒内回来）
      s.selK = math.clamp(s.selK + (sel and 1 or -1) * dt / 0.1, 0, 1)
      local briT = reloading and 0.8 or ((sel or nxt) and 1 or 0.86)
      if s.bri < briT then s.bri = math.min(briT, s.bri + dt / 0.12) else s.bri = math.max(briT, s.bri - dt / 0.1) end
      local unavailable = cool or (dmg and sd.k == "am")
      local imgTr = empty and 0.65 or (unavailable and 0.75 or 0)
      local bg, bgT = HUD_COL:Lerp(HUD_SEL, s.selK), 0.2 - 0.14 * s.selK
      local stCol, stTr = RGB(6, 7, 8):Lerp(WHITE, s.selK), 0.35 + 0.2 * s.selK
      if nxt then stCol, stTr = AMBER, 0.45 end
      local et = t - s.emptyT   -- 按了打空的那格：描边亮红，半秒褪掉
      if et < 0.5 then
        local u = math.floor((1 - et / 0.5) * 10 + 0.5) / 10
        stCol, stTr, bg = PEN_NO, 0.35 * (1 - u), bg:Lerp(PEN_NO, 0.35 * u)
      end
      if sd.k == "fix" and fire then stCol, stTr, bg = PEN_NO, 0, RGB(92, 34, 28) end   -- 起火：灭火那格底牌发红
      put(c, "fC", s.f, "BackgroundColor3", bg)
      put(c, "fT", s.f, "BackgroundTransparency", bgT)
      put(c, "stC", s.st, "Color", stCol)
      put(c, "stT", s.st, "Transparency", stTr)
      if showPic then
        local b = math.floor(s.bri * 100 + 0.5) / 100
        put(c, "imgCol", s.img, "ImageColor3", Color3.new(b, b, b))
        put(c, "imgTr", s.img, "ImageTransparency", 1 - (1 - imgTr) * pa)
      elseif showIcon then
        local icTr = empty and 0.78 or (unavailable and 0.8 or (sel and 0 or 0.3))
        if c.icTr ~= icTr then   -- 剪影的零件：透明度变了才挨个改
          c.icTr = icTr
          for _, q in ipairs(s.ic:GetDescendants()) do
            if q:IsA("Frame") and q.BackgroundColor3 == ICON then
              q:SetAttribute("Base", q:GetAttribute("Base") or q.BackgroundTransparency)
              q.BackgroundTransparency = 1 - (1 - q:GetAttribute("Base")) * (1 - icTr)
            elseif q:IsA("UIStroke") then
              q.Transparency = icTr
            end
          end
        end
      end
      -- 冷却：暗遮罩从上往下退（盖住还没走完的那一截）
      put(c, "maskV", s.mask, "Visible", cool)
      if cool then put(c, "maskS", s.mask, "Size", UD2(1, 0, 1 - math.floor(math.clamp(fillK or 0, 0, 1) * 200 + 0.5) / 200, 0)) end
      -- 右下：发数（白；剩两成琥珀；0 红）；主炮坏了发数照写、变暗——「主炮损坏」只在名牌右边写一次
      --   （11-27 美术审查第二轮：原来 5 个弹种格都换成红字「损坏」，加上左下损伤图、「按 Y 维修」，同一件事说了 5 遍）
      local nDim = dmg and sd.k == "am"
      put(c, "nTx", s.n, "Text", cnt)
      put(c, "nCol", s.n, "TextColor3", nDim and FAINT or (empty and PEN_NO or (low and AMBER or TH.C.TEXT)))
      put(c, "nBg", s.nBg, "BackgroundTransparency", (t - s.nFlashT < 0.08) and 0.55 or 1)
      -- 键位牌：选中的亮、排在下一发的琥珀、主炮坏了变暗
      local keyDim = dmg and sd.k == "am"
      put(c, "kTx", s.key, "Text", nxt and (s.keyTxt .. "   " .. T("wtt.next")) or s.keyTxt)
      put(c, "kCol", s.key, "TextColor3", keyDim and FAINT or (nxt and AMBER or (sel and TH.C.TEXT or MUTE)))
      put(c, "kbC", s.keyBox, "BackgroundColor3", sel and RGB(58, 63, 65) or RGB(16, 18, 19))
      -- 左下类型：每一格都写（用户 11-28「目前局内我分辨不出来弹种」）——选中那格白字，别的灰字；主炮坏了跟发数一样变暗
      local room = s.w - 7 - ((cnt ~= "") and (#cnt * 7 + 2) or 0)   -- 发数左边还剩多宽：写不下就不写（机枪四位数的那格，图已经看得出是机枪）
      local tagOn = s.tag.Text ~= "" and (sel or sd.k == "am" or sd.k == "w" or sd.k == "fn") and (sd.k ~= "w" or K.textW(s.tag) <= room - 5)
      put(c, "tagV", s.tag, "Visible", tagOn)
      if tagOn then
        put(c, "tagC", s.tag, "TextColor3", keyDim and FAINT or ((sel or nxt) and TH.C.TEXT or MUTE))
        put(c, "tagW", s.tag, "Size", UD2(0, room, 0, CAP))
      end
      put(c, "tmTx", s.tm, "Text", timeTxt)
      -- 底边：选中的那格一道琥珀线（装填时就是进度）、排在下一发的淡一点；维修格修的时候是进度。冷却只有遮罩
      local k1 = (fillK ~= nil and not cool) and math.floor(math.clamp(fillK, 0, 1) * 200 + 0.5) / 200 or nil
      if not k1 and (sel or nxt) then k1 = 1 end
      put(c, "lineV", s.line, "Visible", k1 ~= nil)
      if k1 then
        put(c, "fillS", s.fill, "Size", UD2(k1, 0, 1, 0))
        put(c, "fillT", s.fill, "BackgroundTransparency", (nxt and not sel) and 0.55 or 0)
      end
      put(c, "ldV", s.ld, "Visible", reloading)
      if reloading then put(c, "ldS", s.ld, "Size", UD2(k1 or 0, 0, 1, 0)) end
    end
    -- 名牌：型号（白 15）+ 类型、穿深（灰 13，空几格隔开：12-06 用户「ai感强」，不用「·」串）；按了打空的那格：「无弹」（红）——内容变了才重新拼字串
    local noAm = t - noAmmoT < 1.2
    local pk = noAm and "\0" or (curName .. "\1" .. curType)
    if plateC.key ~= pk then
      plateC.key = pk
      local w = 0   -- 名牌后面那条暗底的宽：窄体 15 号一个英文字母约 7.5 像素、中文约 15；类型 13 号约 6.5
      if noAm then
        ammoName.Text = T("wtt.noAmmo")
        ammoName.TextColor3 = PEN_NO
        for _, cp in utf8.codes(ammoName.Text) do w += (cp < 128) and 8 or 16 end
      else
        ammoName.TextColor3 = TH.C.TEXT
        ammoName.Text = (curType ~= "") and string.format('%s<font size="%d" color="#%s">   %s</font>', curName, SZ.small, MUTE_HEX, curType) or curName
        for _, cp in utf8.codes(curName) do w += (cp < 128) and 8 or 16 end
        if curType ~= "" then for _, cp in utf8.codes("   " .. curType) do w += (cp < 128) and 6.5 or 13 end end
      end
      plateC.nameW = w
    end
    -- 名牌右边：主炮坏了写一次红字「主炮损坏」（窄体 13 号中文用粗体）；不然装填中写「装填 x.x s」（琥珀等宽 13）——
    --   车外准星在屏幕上时不写（它自己写着秒数 + 琥珀弧：同一件事不说两遍）；开镜、望远镜里没有那个准星，照写
    if I and I.p ~= nil and AIM.root.Visible then curLoad = nil end
    local lt = (not gunDmg) and curLoad and math.floor(curLoad * 10 + 0.5) or nil   -- 装填秒数：到 0.1 秒变了才重写
    local rk = gunDmg and -1 or lt
    if plateC.lt ~= rk then
      plateC.lt = rk
      if gunDmg then
        loadTxt.Text, loadTxt.TextColor3, loadTxt.Font = T("wtt.gunDmg"), PEN_NO, BOLD
      else
        loadTxt.Text, loadTxt.TextColor3, loadTxt.Font = lt and T("wtt.load", string.format("%.1f", lt / 10)) or "", AMBER, NUM_F
      end
    end
    local bw = ((plateC.nameW or 0) > 0) and (plateC.nameW * 1.25 + 40) or 0
    if rk then bw = math.max(bw, loadTxt.Position.X.Offset + 60) end
    put(plateC, "bgW", plateBg, "Size", UD2(0, math.ceil(bw), 0, 22))
    -- 炮长镜下沿有一条黑的读数（SightArt）：弹种、装填写在那儿，这一行让位
    local inStrip = G.sightStrip ~= nil and G.sightStrip.y ~= nil
    put(plateC, "bgV", plateBg, "Visible", bw > 0 and not inStrip)
    put(plateC, "anV", ammoName, "Visible", not inStrip)
    put(plateC, "ltV", loadTxt, "Visible", not inStrip)
    G.wtLoadLine, G.wtLoadBad = rk and loadTxt.Text or nil, gunDmg and true or false
  end

  ---------------------------------------------------------------- 左下：损伤示意图
  -- 12-04（用户「弄ui」「ui也要完美还原」，照战雷官方文档里的坦克界面截图）：
  --   · 左下角一个半透明的圆盘（半径 = 屏高的 0.148，圆心离左边 0.163、离下边 0.162 屏高），里面是车的俯视图——
  --     画面朝哪个方向哪个方向就在上：车体跟着镜头转（开镜时炮管朝上），炮塔照旧相对车体转
  --   · 圆盘左下角：乘员数（两个小人 + 还活着几个）
  --   · 车速、档位、转速不在这里了：左上角一小块（档位 / 转速 / 速度 / 稳定器，下面 PR）
  --   · 提示（着火、抢修、补给、待发弹架）在圆盘右边一小列
  -- 12-27 重画：圆盘换成熏黑的仪表盘（边上一圈细刻度、正上方一个小尖角 = 镜头朝的方向）；车是这辆车自己的模型从正上方拍的剪影
  --   （原来是几个圆角方块）；车速、档位、转速、待发弹架收进圆盘右边一块小牌（原来是左上角四行描边字，还压在 Roblox 聊天框底下）；
  --   定速、稳定器关了、起火 / 抢修这些一条一块小提示牌，叠在那块牌上面
  local RB = 107   -- 圆盘半径（按屏高 720 设计，跟着屏高缩放）
  local DI = frame(gui, UD2(0, RB * 2, 0, RB * 2), UD2(0, 11, 1, -10), WHITE, 1, V2(0, 1))
  DI.Name = "WtDamageInd"
  local diScale = Instance.new("UIScale")
  diScale.Parent = DI
  do
    local sh = K.tex(DI, K.TX.dark, "Soft", 0, 0.35)   -- 盘后面一团软暗：亮沙地上边缘不发硬
    sh.AnchorPoint, sh.Size, sh.Position = V2(0.5, 0.5), UD2(1.32, 0, 1.32, 0), UD2(0.5, 0, 0.5, 0)
    local disc = round(frame(DI, UD2(1, 0, 1, 0), nil, RGB(20, 23, 25), 0.34))
    disc.Name = "Disc"
    local g = Instance.new("UIGradient")
    g.Rotation = 90
    g.Color = ColorSequence.new(Color3.new(1, 1, 1), Color3.new(0.55, 0.55, 0.55))
    g.Parent = disc
    stroke(disc, WHITE, 1, 0.78)
    local ring = round(frame(DI, UD2(1, -20, 1, -20), UD2(0.5, 0, 0.5, 0), WHITE, 1, V2(0.5, 0.5)))
    ring.Name = "Ring"
    stroke(ring, WHITE, 1, 0.92)
    for i = 0, 35 do   -- 每 10 度一道，30 度一道长的
      local a = math.rad(i * 10)
      local big = i % 3 == 0
      local len = big and 7 or 4
      local tk = frame(DI, UD2(0, 1, 0, len), UD2(0.5, math.sin(a) * (RB - 2 - len / 2), 0.5, -math.cos(a) * (RB - 2 - len / 2)), WHITE, big and 0.45 or 0.72, V2(0.5, 0.5))
      tk.Name = "Tick"
      tk.Rotation = i * 10
    end
    local tri = K.icon(DI, "chevron-large-down", 11, AMBER, true, 2)   -- 镜头朝的方向
    tri.AnchorPoint, tri.Position = V2(0.5, 0), UD2(0.5, 0, 0, 7)
    tri.Name = "View"
  end
  local SCW, SCH = 112, 150
  local sch = frame(DI, UD2(0, SCW, 0, SCH), UD2(0.5, 0, 0.5, 0), WHITE, 1, V2(0.5, 0.5))
  sch.Name = "Schematic"
  sch.ZIndex = 2
  -- 乘员数：圆盘左下角（两个小人头 + 数字）
  local diCrewBg = frame(DI, UD2(0, 52, 0, 22), UD2(0, 0, 1, 0), WHITE, 0, V2(0, 1))
  diCrewBg.Name, diCrewBg.ZIndex, diCrewBg.Visible = "CrewBox", 3, false
  K.skin(diCrewBg, "hud", { t = 0.12 })
  local diCrewIc = frame(diCrewBg, UD2(0, 22, 0, 14), UD2(0, 5, 0.5, 0), WHITE, 1, V2(0, 0.5))
  diCrewIc.Name = "CrewIcon"
  for i, x in ipairs({ 5, 14 }) do
    local hd = round(frame(diCrewIc, UD2(0, 6, 0, 6), UD2(0, x, 0, 0), WHITE, 0.05, V2(0.5, 0)))
    local bd = round(frame(diCrewIc, UD2(0, 10, 0, 7), UD2(0, x, 1, 0), WHITE, 0.05, V2(0.5, 1)), UDim.new(0, 3))
    stroke(hd, INK, 1, 0.4)
    stroke(bd, INK, 1, 0.4)
    hd.ZIndex, bd.ZIndex = 4 + i, 4 + i
  end
  local diCrewN = label(diCrewBg, "", UD2(0, 20, 1, 0), UD2(1, -4, 0, 0), 16, WHITE, NUM_F, V2(1, 0), RIGHT)
  diCrewN.Name = "CrewCount"
  diCrewN.ZIndex = 5
  diCrewN.TextStrokeTransparency = 1

  ---------------------------------------------------------------- 圆盘右边：车速 / 档位 / 转速 / 待发弹架
  local VW, VH = 140, 50   -- 有待发弹架的再高 17
  local PR = frame(gui, UD2(0, VW, 0, VH), UD2(0, 240, 1, -120), WHITE, 1, V2(0, 1))
  PR.Name = "WtParams"
  local prScale = Instance.new("UIScale")
  prScale.Parent = PR
  K.back(PR, "hud", { spread = 16, shadowT = 0.55 })
  local PRR = {}
  do
    local v = label(PR, "0", UD2(0, 52, 0, 36), UD2(0, 2, 0, 1), 34, WHITE, NUM_F, nil, RIGHT)
    v.Name = "V_spd"
    local u = label(PR, "km/h", UD2(0, 34, 0, 14), UD2(0, 59, 0, 18), 12, MUTE, COND_F, nil, LEFT)
    u.Name = "U_spd"
    local well = frame(PR, UD2(0, 28, 0, 25), UD2(1, -8, 0, 8), WHITE, 0, V2(1, 0))   -- 档位：凹下去的小窗
    well.Name = "GearBox"
    K.skin(well, "well", { line = WHITE, lineT = 0.86 })
    local gr = label(well, "N", UD2(1, 0, 1, 0), nil, 19, WHITE, NUM_F)
    gr.Name = "V_gear"
    local rpm = frame(PR, UD2(1, -16, 0, 4), UD2(0, 8, 0, 39), RGB(6, 7, 8), 0.35)   -- 转速：一条槽，最后一成二是红区
    rpm.Name = "Rpm"
    local fl = frame(rpm, UD2(0, 0, 1, 0), nil, TH.C.NEUTRAL, 0)
    fl.Name, fl.ZIndex = "Fill", 2
    local red = frame(rpm, UD2(0.12, 0, 1, 0), UD2(1, 0, 0, 0), PEN_NO, 0.45, V2(1, 0))
    red.Name = "Red"
    for _, l in ipairs({ v, u, gr }) do l.TextStrokeTransparency, l.ZIndex = 1, 2 end
    PRR.spd, PRR.gear, PRR.rpm = v, gr, fl
  end
  local rack = { f = frame(PR, UD2(1, -16, 0, 13), UD2(0, 8, 0, 48), WHITE, 1), pip = {} }   -- 待发弹架：一发一小竖条
  rack.f.Name, rack.f.Visible = "Rack", false
  rack.ic = K.icon(rack.f, "ammo", 13, MUTE, true, 2)
  rack.n = label(rack.f, "", UD2(0, 22, 1, 0), UD2(1, 0, 0, 0), 14, WHITE, NUM_F, V2(1, 0), RIGHT)
  rack.n.TextStrokeTransparency = 1
  local function setRack(n, cap)
    local on = n ~= nil and cap ~= nil and cap > 0
    rack.f.Visible = on
    PR.Size = UD2(0, VW, 0, on and VH + 17 or VH)
    if not on then return end
    local show = math.min(cap, 30)
    if rack.cap ~= show then
      rack.cap = show
      for _, p in ipairs(rack.pip) do p:Destroy() end
      table.clear(rack.pip)
      local w0 = VW - 16 - 19 - 24
      local pw = math.min(5, (w0 - (show - 1)) / show)
      for i = 1, show do
        rack.pip[i] = frame(rack.f, UD2(0, pw, 0, 9), UD2(0, 19 + (i - 1) * (pw + 1), 0.5, 0), WHITE, 0.85, V2(0, 0.5))
        rack.pip[i].Name = "Pip"
      end
    end
    local lit = math.ceil(n / cap * show - 1e-6)
    local col = (n <= 0) and PEN_NO or ((n <= cap * 0.25) and AMBER or TH.C.NEUTRAL)
    for i, p in ipairs(rack.pip) do
      p.BackgroundColor3, p.BackgroundTransparency = (i <= lit) and col or WHITE, (i <= lit) and 0.05 or 0.85
    end
    rack.n.Text, rack.n.TextColor3 = tostring(n), (n <= cap * 0.25) and col or WHITE
  end
  -- 提示牌：从下往上叠——定速、稳定器关了、起火 / 抢修 / 补给（带进度）
  local TIPS = frame(gui, UD2(0, 260, 0, 90), UD2(0, 240, 1, -190), WHITE, 1, V2(0, 1))
  TIPS.Name = "Tips"
  local tipScale = Instance.new("UIScale")
  tipScale.Parent = TIPS
  local tagCru, tagStab, tagTip = K.hudTag(TIPS, "Cruise", 22), K.hudTag(TIPS, "Stab", 22), K.hudTag(TIPS, "Tip", 26, TH.S.body)
  for _, o in ipairs({ tagCru, tagStab, tagTip }) do o.f.AnchorPoint, o.f.Visible = V2(0, 1), false end
  local function stackTips()   -- 开着的从下往上排
    local y = 0
    for _, o in ipairs({ tagCru, tagStab, tagTip }) do
      if o.f.Visible then
        o.f.Position = UD2(0, 0, 1, -y)
        y += o.f.Size.Y.Offset + 4
      end
    end
  end

  local SC = { d = nil }
  -- 一个乘员：从头顶往下看——一道肩膀、一个头。挂在车体 / 炮塔的框上，跟着一起转，不用每帧摆
  local function person(parent, z)
    local o = { f = frame(parent, UD2(0, 12, 0, 12), nil, WHITE, 1, V2(0.5, 0.5)) }
    o.f.Name, o.f.ZIndex = "Man", z
    o.body = round(frame(o.f, UD2(0, 12, 0, 6), UD2(0.5, 0, 0.5, 1), C_OK, 0.2, V2(0.5, 0.5)), UDim.new(0, 3))
    o.head = round(frame(o.f, UD2(0, 6, 0, 6), UD2(0.5, 0, 0.5, 0), C_OK, 0, V2(0.5, 0.5)))
    stroke(o.body, RGB(10, 12, 13), 1, 0.4)
    stroke(o.head, RGB(10, 12, 13), 1, 0.25)
    o.body.ZIndex, o.head.ZIndex = 1, 2
    o.x = label(o.f, "×", UD2(1, 6, 1, 6), UD2(0.5, 0, 0.5, 0), 17, PEN_NO, BOLD, V2(0.5, 0.5))
    o.x.ZIndex = 3
    o.x.Visible = false
    return o
  end
  -- 俯视剪影：拿这辆车自己的模型（导入的或零件拼的）从正上方拍一张——车体一张、炮塔连炮一张。ViewportFrame 建好以后里面不再变，
  --   转的只是界面的 Rotation，不花每帧的钱；高处亮、低处暗，看得出炮塔、舱盖、散热格栅
  local HULLG = { hull = true, wheel = true, seg = true }
  local function silhouette(d, sc, cx, cy, tg)
    if sc ~= SC or sc.d ~= d then return end   -- 等的这一下又换车了
    local ok, M = pcall(function() return require(script.Parent:WaitForChild("VehModels")).build(d, "atk") end)
    if not ok or not M then return end
    pcall(function() require(script.Parent.VehModels).pose(M, d) end)
    local tp = sc.lay.tp
    local top = math.max(d.H or 8, 6)
    local function shot(parent, x0, z0, half, z, name)
      local vp = Instance.new("ViewportFrame")
      vp.Name = name
      vp.BackgroundTransparency, vp.BorderSizePixel, vp.ZIndex = 1, 0, z
      vp.AnchorPoint = V2(0.5, 0.5)
      vp.Size = UD2(0, half * 2 * sc.k, 0, half * 2 * sc.k)
      vp.Ambient, vp.LightColor, vp.LightDirection = RGB(150, 152, 154), RGB(150, 150, 146), Vector3.new(0.5, -1, 0.55)
      vp.ImageTransparency = 0.12
      local c = Instance.new("Camera")
      c.FieldOfView = math.deg(2 * math.atan(half / 400))
      c.CFrame = CFrame.lookAt(Vector3.new(x0, 400, z0), Vector3.new(x0, 0, z0), Vector3.new(0, 0, -1))   -- 车头（−Z）朝上
      c.Parent = vp
      vp.CurrentCamera = c
      vp.Parent = parent
      return vp
    end
    local vh = shot(sch, 0, 0, math.max(d.L, d.W) / 2 + 2, 1, "HullPic")
    vh.Position = UD2(0, cx, 0, cy)
    local vt = nil
    if tg then
      vt = shot(tg, tp.X, tp.Z, sc.R / sc.k, 3, "TurretPic")
      vt.Position = UD2(0.5, 0, 0.5, 0)
    end
    for _, x in ipairs(M.parts) do
      local p, grp = x[1], x[2]
      if p:IsA("BasePart") then
        if p.Transparency > 0.9 then
          p:Destroy()
        else
          for _, q in ipairs(p:GetChildren()) do q:Destroy() end
          pcall(function() p.TextureID = "" end)
          p.Material, p.CastShadow, p.Transparency = Enum.Material.SmoothPlastic, false, 0
          local track = grp == "wheel" or grp == "seg"
          local h = math.clamp((p.CFrame.Position.Y + p.Size.Y * 0.25) / top, 0, 1)
          local v = track and 62 or math.floor((HULLG[grp] and 92 or 128) + 74 * h)
          p.Color = RGB(v, v + 3, v + 4)
          p.Parent = (vt and not HULLG[grp]) and vt or vh
        end
      end
    end
    pcall(function() M.model:Destroy() end)
    for _, f in ipairs(sc.box) do f.Visible = false end   -- 方块轮廓收起
    sc.pic = true
  end
  local function buildSch(d)
    sch:ClearAllChildren()
    SC = { d = d, mods = {}, crew = {}, box = {}, lay = W.layout(d) }
    local lay = SC.lay
    local L, Wd = d.L, d.W
    local k = math.min((SCH - 18) / L, (SCW - 34) / Wd)
    local cx, cy = SCW / 2, SCH / 2   -- 车体中心 = 框的中心（整张图跟着镜头绕它转）
    SC.k, SC.cx, SC.cy = k, cx, cy
    local function hullPx(x, z) return cx + x * k, cy + z * k end
    -- 车体轮廓（车头朝上），车头一道短横线
    local hb = round(frame(sch, UD2(0, Wd * k, 0, L * k), UD2(0, cx, 0, cy), RGB(30, 34, 36), 0.6, V2(0.5, 0.5)), UDim.new(0, 3))
    stroke(hb, WHITE, 1.2, 0.35)
    local nose = frame(sch, UD2(0, Wd * k * 0.4, 0, 2), UD2(0, cx, 0, cy - L * k / 2 - 3), WHITE, 0.35, V2(0.5, 1))
    SC.box = { hb, nose }
    -- 炮塔：一个转的框（绕座圈中心转），里面炮塔轮廓、炮管、炮闩……
    local tp = lay.tp
    local R = math.max(L, Wd) * k * 1.2
    local tg = nil
    if d.turret then
      local px, py = hullPx(tp.X, tp.Z)
      tg = frame(sch, UD2(0, R * 2, 0, R * 2), UD2(0, px, 0, py), WHITE, 1, V2(0.5, 0.5))
      tg.Name = "Turret"
      tg.ZIndex = 3
      local ts = lay.ts
      local tb = round(frame(tg, UD2(0, ts.X * k, 0, ts.Z * k), UD2(0.5, 0, 0.5, 0), RGB(36, 40, 42), 0.35, V2(0.5, 0.5)), UDim.new(0, 5))
      tb.ZIndex = 3
      stroke(tb, WHITE, 1.2, 0.25)
      table.insert(SC.box, tb)
    end
    SC.tg, SC.R = tg, R
    do
      local sc = SC
      task.delay(0.35, silhouette, d, sc, cx, cy, tg)   -- 错开上车那一下（建一遍模型要几毫秒）
    end
    for _, it in ipairs(lay.list) do
      local c = (it.lo + it.hi) / 2
      local sz = it.hi - it.lo
      if it.kind == "crew" then
        local onT = it.tur and tg ~= nil
        local o = person(onT and tg or sch, onT and 6 or 5)
        o.it = it
        if onT then
          o.f.Position = UD2(0.5, c.X * k, 0.5, c.Z * k)
        else
          local px, py = hullPx(c.X + (it.tur and tp.X or 0), c.Z + (it.tur and tp.Z or 0))
          o.f.Position = UD2(0, px, 0, py)
        end
        table.insert(SC.crew, o)
      else
        local parent = (it.tur and tg) or sch
        local f
        if it.tur and tg then
          f = frame(tg, UD2(0, math.max(2, sz.X * k), 0, math.max(2, sz.Z * k)), UD2(0.5, c.X * k, 0.5, c.Z * k), M_OK, 0.8, V2(0.5, 0.5))
        else
          local px, py = hullPx(c.X, c.Z)
          f = frame(parent, UD2(0, math.max(2, sz.X * k), 0, math.max(2, sz.Z * k)), UD2(0, px, 0, py), M_OK, 0.8, V2(0.5, 0.5))
        end
        round(f, UDim.new(0, (it.k == "barrel") and 1 or 2))
        f.ZIndex = it.tur and 4 or 2
        f.Name = it.k
        local s = stroke(f, M_OK, 1, 0.55)
        table.insert(SC.mods, { it = it, f = f, s = s, last = 2, flash = 0 })
      end
    end
    -- 起火：发动机那里一个火苗
    SC.fire = K.icon(sch, "fire", 24, RGB(255, 122, 40), true, 7)
    SC.fire.Name = "Fire"
    SC.fire.AnchorPoint, SC.fire.Position = V2(0.5, 0.5), UD2(0, cx, 0, cy)
    SC.fire.Visible = false
    for _, m in ipairs(SC.mods) do
      if m.it.k == "engine" then
        local c = (m.it.lo + m.it.hi) / 2
        SC.fire.Position = UD2(0, cx + c.X * k, 0, cy + c.Z * k)
      end
    end
  end

  local function stepDI(st)
    local d = st.d
    local em = st.em
    if not d then DI.Visible = false return end
    DI.Visible = true
    if SC.d ~= d then buildSch(d) end
    local t = os.clock()
    local yaw = st.ty or (em and em:GetAttribute("Ty")) or 0
    if SC.tg then SC.tg.Rotation = yaw end
    -- 整张图跟着镜头转：画面朝哪边哪边在上（车头相对镜头顺时针偏多少度）
    local rot = 0
    if st.root then
      local hv, cv = st.root.LookVector, cam.CFrame.LookVector
      rot = math.deg(math.atan2(hv.X, -hv.Z) - math.atan2(cv.X, -cv.Z))
      rot = math.floor(((rot + 180) % 360 - 180) + 0.5)
    end
    if SC.rot ~= rot then
      SC.rot = rot
      sch.Rotation = rot
      SC.fire.Rotation = -rot   -- 火苗不跟着歪
    end
    -- 乘员：按座位（谁坐在这个位子上、活没活；换了位子的跟着人走）
    local wc = em and em:GetAttribute("WtC") or ""
    local seat, have, alive, tot = {}, {}, 0, 0
    for tok in string.gmatch(wc, "[^,]+") do
      local s, sn = tonumber(string.sub(tok, 1, 1)) or 2, string.sub(tok, 2)
      tot += 1
      if s > 0 then alive += 1 end
      if seat[sn] == nil or s > seat[sn] then seat[sn] = s end
      have[sn] = true
    end
    for _, o in ipairs(SC.crew) do
      local s = have[o.it.role] and seat[o.it.role] or 0
      local col = (s == 2) and C_OK or ((s == 1) and C_HURT or C_DEAD)
      if o.pc ~= col then
        o.pc = col
        o.head.BackgroundColor3, o.body.BackgroundColor3 = col, col
        o.x.Visible = s == 0
      end
    end
    -- 模块
    local wm = em and em:GetAttribute("WtM") or ""
    for i, m in ipairs(SC.mods) do
      local s = tonumber(string.sub(wm, i, i)) or 2
      if s < m.last then m.flash = t + 0.9 end
      m.last = s
      -- 好的只有一圈很淡的线（车的剪影自己就看得清）；坏了才上色：琥珀 / 红；刚坏的那一下白，不到一秒褪到该有的颜色
      local col, tr = M_OK, SC.pic and 1 or 0.8
      if s == 1 then col, tr = M_HURT, 0.25 elseif s == 0 then col, tr = M_DEAD, 0.12 end
      if t < m.flash then
        local u = math.floor((m.flash - t) / 0.9 * 12 + 0.5) / 12
        col, tr = col:Lerp(WHITE, u), tr * (1 - u)
      end
      local st = (s == 2) and (SC.pic and 0.78 or 0.55) or 0
      if m.pc ~= col or m.pt ~= tr or m.ps ~= st then   -- 没变就不写（11 个模块每帧 4 个属性；界面属性写一次就要重排）
        m.pc, m.pt, m.ps = col, tr, st
        m.f.BackgroundColor3, m.f.BackgroundTransparency = col, tr
        m.s.Color, m.s.Transparency = col, st
      end
    end
    local fire = em and em:GetAttribute("WtF") == true
    SC.fire.Visible = fire
    -- 右边：车名、车速、档位、提示——字变了才写（12-02 测试员的 Script Profiler：这五行每帧无条件写 Text，27 秒 170 毫秒；
    --   车名整局不变也每帧查一遍翻译、拼一遍）
    local DC = SC.dic
    if not DC then DC = {} SC.dic = DC end
    local function put(l, txt) if DC[l] ~= txt then DC[l] = txt l.Text = txt end end
    put(PRR.spd, tostring(math.floor(math.abs(st.speed or 0) / 2.8 * 3.6 + 0.5)))
    local back = (st.speed or 0) < -0.4
    local gn = st.gearN or 0
    put(PRR.gear, st.locked and "-" or ((gn >= 1) and tostring(gn) or ((gn <= -1 or back) and ((st.gb and st.gb.nr > 1 and gn <= -1) and ("R" .. tostring(-gn)) or "R") or "N")))   -- 倒挡两档：R1 / R2
    -- 转速：变速箱那套算的（0.2 怠速 … 1 最高）：一条槽，进红区变红
    do
      local k = st.locked and 0 or math.floor(math.clamp(st.rpmP or 0.2, 0, 1) * 100 + 0.5) / 100
      if DC.rpm ~= k then
        DC.rpm = k
        PRR.rpm.Size = UD2(k, 0, 1, 0)
        PRR.rpm.BackgroundColor3 = (k > 0.88) and PEN_NO or TH.C.NEUTRAL
      end
    end
    -- 稳定器：关着才提示（有的车没有）
    local hasStab = d.gun ~= nil and d.noStab ~= true
    local stabKey = ((hasStab and st.stab == false) and "off" or "") .. tostring(G.lang)
    if DC.stabKey ~= stabKey then
      DC.stabKey = stabKey
      local on = hasStab and st.stab == false
      if on then tagStab.set("crosshairs", T("wtt.pStab") .. "  " .. T("wtt.off"), AMBER) end
      tagStab.on(on)
      stackTips()
    end
    -- 定速：1 / 2 / 最大 / 倒车
    local cruKey = st.cruise and (tostring(st.cruise) .. tostring(G.lang)) or ""
    if DC.cruKey ~= cruKey then
      DC.cruKey = cruKey
      local on = st.cruise ~= nil
      if on then
        tagCru.set("speed", T("wtt.pCru") .. "  " .. ((st.cruise < 0) and T("wtt.cruR") or ((st.cruise >= 3) and T("wtt.cruMax") or tostring(st.cruise))), TH.C.TEXT)
      end
      tagCru.on(on)
      stackTips()
    end
    local fix = em and em:GetAttribute("WtFix")
    local trk = not fix and em and em:GetAttribute("WtTrk") or nil   -- 停稳了车组自己接断了的履带（炮照打）
    local anyBad = false
    for _, m in ipairs(SC.mods) do if m.last < 2 then anyBad = true break end end
    if em and em:GetAttribute("WtMob") == false then anyBad = true end
    local afLeft = em and em:GetAttribute("WtAFLeft")   -- 弹药架起火：几秒内不灭就殉爆（服务器 Wt.lua；用户 11-28「弹药架起火如果不及时灭火修要爆炸」）
    local tipK, tipA, tipC, tipI
    if fire and type(afLeft) == "number" then tipK, tipA, tipC, tipI = "wt.tipAmmoFire", afLeft, PEN_NO, "fire"
    elseif fire then tipK, tipC, tipI = "wt.tipFire", PEN_NO, "fire"
    elseif fix and fix <= 0 and math.abs(st.speed or 0) > 1.2 then tipK, tipC, tipI = "wt.tipFixStop", AMBER, "repair"
    elseif fix then tipK, tipA, tipC, tipI = "wt.tipFixing", math.ceil((1 - fix) * (em:GetAttribute("WtFixN") or 12)), AMBER, "repair"
    elseif trk then tipK, tipA, tipC, tipI = (st.d.arch == "wheeled") and "wt.tipWhl" or "wt.tipTrk", math.ceil((1 - trk) * (em:GetAttribute("WtTrkN") or 12)), AMBER, "repair"
    elseif em and em:GetAttribute("WtRearm") == 1 then tipK, tipC, tipI = "wt.tipRearm", WHITE, "ammo"   -- 停在自己的据点里补给（服务器 Wt.lua supplyStep）
    elseif anyBad then tipK, tipC, tipI = "wt.tipFix", WHITE, "repair" end
    local tipKey = tipK and (tipK .. "|" .. tostring(tipA) .. tostring(G.lang)) or ""
    if DC.tipKey ~= tipKey then   -- 提示：原因（和读秒、百分比）变了才查翻译、写字
      DC.tipKey = tipKey
      if tipK then tagTip.set(tipI, tipA ~= nil and T(tipK, tipA) or T(tipK), tipC) end
      tagTip.on(tipK ~= nil)
      stackTips()
    end
    tagTip.prog(fix or trk)
    -- ④ 待发弹架：还剩几发（空了写红字「车体取弹」——装得慢）：车组那一行一次拼好、变了才写（原来先写车组、再读回来拼上弹架写第二次）
    local rdy, rcap = em and em:GetAttribute("Rdy"), em and em:GetAttribute("RdyCap")
    local crewKey = tostring(alive) .. "/" .. tostring(tot) .. "|" .. tostring(rdy) .. "/" .. tostring(rcap)
    if DC.crewKey ~= crewKey then
      DC.crewKey = crewKey
      -- 12-04 用户「文字太尴尬了」：乘员几个人看损伤图上的小人和左下角的数；待发弹架是一排小竖条加一个数，不写字
      setRack(rdy, rcap)
      put(diCrewN, tot > 0 and tostring(alive) or "")
      diCrewBg.Visible = tot > 0
      diCrewN.TextColor3 = (tot > 0 and alive <= 2) and PEN_NO or WHITE   -- 只剩两个人：红（再倒一个车就没了）
    end
  end

  ---------------------------------------------------------------- 每帧（VehHud.stepTank 调）
  local shownT, lastVp, lastBarW, lastMapW, lastPh = -9, nil, nil, nil, nil
  -- 12-12 用户「开坦克下面武器栏忽闪忽闪」：原来 0.15 秒没人调就整个关掉，再调到时整排重新淡入 150 毫秒——一卡（一帧超过 0.15 秒）、
  --   哪一帧 VehHud 没调到，就藏一下再淡入一次，看着就是一闪一闪。现在：连着 4 帧没人调、而且过了 0.25 秒才收；
  --   收起来不到 0.6 秒又出来的（卡了一下、漏调几帧）不重新淡入，直接亮着
  local shownF, frameNo, hiddenT = -99, 0, -9
  local barTop, lastSs = nil, nil
  G.wtBarTop = function() return gui.Enabled and barTop or nil end   -- 弹药栏（连上面一排键位）的上沿在屏幕上多高：炮长镜的读数条贴着它（SightArt）
  local function layout()
    local vp = cam.ViewportSize
    local bw = BAR.Size.X.Offset
    local mbw = G.wtMiniBox and G.wtMiniBox.w or 0   -- 右下角的小地图晚一两帧才挪过来：它来了要重排（不然弹药栏右端伸到它下面）
    local ph = PR.Size.Y.Offset
    local ss = G.sightStrip   -- 在真镜子里（SightArt）
    if vp == lastVp and bw == lastBarW and mbw == lastMapW and ph == lastPh and ss == lastSs then return end
    lastVp, lastBarW, lastMapW, lastPh, lastSs = vp, bw, mbw, ph, ss
    local ds = math.clamp(vp.Y / 720, 0.8, 2.2)   -- 圆盘半径 = 屏高的 0.148（RB 107 / 720）
    diScale.Scale = ds
    -- 弹药栏按 720p 设计：屏幕高 / 720，夹在 0.9～1.7；底边上方 14 像素、水平居中——
    --   左下角的损伤示意图、右下角的小地图（12-04 照战雷的布局）中间放不下就缩小；还放不下的偏向空的那一边
    local s = math.clamp(vp.Y / 720, 0.9, 1.7)
    local diRight = 11 + RB * 2 * ds + 8
    local mb = G.wtMiniBox   -- 右下角的小地图（TankHud：边长屏高的 0.3）
    local mapLeft = vp.X - ((mb and (mb.w + mb.m) or 0) + 12)
    if bw > 0 and bw * s > mapLeft - diRight then s = math.max(0.6, (mapLeft - diRight) / bw) end
    local half = bw * s / 2
    local cx = math.clamp(vp.X / 2, diRight + half, math.max(diRight + half, mapLeft - half))
    barScale.Scale = s
    BAR.Position = UD2(0, cx, 1, -14 * s)
    barTop = vp.Y - (14 + AH + TAB) * s
    -- 车速那块牌：圆盘和弹药栏之间放得下就贴着屏幕底；放不下就在弹药栏上面
    local ps = math.clamp(vp.Y / 720, 0.9, 1.8)
    prScale.Scale, tipScale.Scale = ps, ps
    local up = 14 * ds
    if cx - half - diRight < VW * ps + 12 then up = (14 + AH + TAB + PLATE) * s + 8 end
    PR.Position = UD2(0, diRight, 1, -up)
    TIPS.Position = UD2(0, diRight, 1, -(up + ph * ps + 6))
    PR.Visible = ss == nil   -- 镜子里不摆车速表；提示挪到圆盘旁边的黑底上
    if ss then TIPS.Position = UD2(0, diRight, 1, -14 * ds) end
  end
  -- I：{ p 炮这一刻打到的点、q 炮转到位以后会指着的点、o 炮口、relK / ready / left 装填、wid / w 选中的武器、am 弹种 }；
  --   没有炮（车上只有机枪的）I.p 是 nil：只画弹药栏、损伤图
  function G.wtTankStep(st, I)
    shownT = os.clock()
    shownF = frameNo
    usedSt = st
    if not gui.Enabled and os.clock() - hiddenT > 0.6 then barShownT = os.clock() end   -- 整排淡入 150 毫秒（真收起过一阵才淡入）
    gui.Enabled = true
    local t = os.clock()
    if I and I.p then
      -- 大圈：鼠标 / 镜头瞄的那点（第三人称鼠标锁在屏幕正中，镜头的瞄准射线就从这里出去）
      local vp = cam.ViewportSize
      local ks = math.clamp(vp.Y / 1080, 0.75, 1.5)
      -- 按住 C 自由观察：镜头在看别处，大圈画在炮还瞄着的那一点上（转到背后就看不见）
      local ax, ay, onA = vp.X / 2, vp.Y / 2, true
      if st.free and st.aimPt then
        local ap
        ap, onA = cam:WorldToViewportPoint(st.aimPt)
        ax, ay = ap.X, ap.Y
      end
      AIM.root.Visible = onA
      AIM.root.Position = UD2(0, ax, 0, ay)
      -- 不透明小圈：炮这一刻开火真打到的地方
      local sp, on = cam:WorldToViewportPoint(I.p)
      AIM.gun.Visible = on
      AIM.gun.Position = UD2(0, sp.X, 0, sp.Y)
      AIM.gunScale.Scale = ks
      -- 半透明小圈：炮转到位以后会指着的地方；和不透明小圈叠在一起（炮已经到位）时不用画
      local apart = false
      if I.q then
        local sq, onq = cam:WorldToViewportPoint(I.q)
        apart = onq and (not on or math.abs(sq.X - sp.X) + math.abs(sq.Y - sp.Y) > 1.5)
        if apart then AIM.want.Position = UD2(0, sq.X, 0, sq.Y) end
      end
      -- 防空车（12-06 夜用户「aa车为什么现在有那么多个圈乱七八糟的 给我简化」）：只留大圈；炮还没转到位（离大圈中心 10 像素以外）才画那个不透明小圈，
      --   半透明小圈不画——防空车上还有提前量圈、雷达锁定框，再叠三个圈就乱了
      if st.d and st.d.cat == "aa" then
        apart = false
        if on and math.abs(sp.X - vp.X / 2) + math.abs(sp.Y - vp.Y / 2) < 10 * ks then AIM.gun.Visible = false end
      end
      AIM.want.Visible = apart
      AIM.wantScale.Scale = ks
      -- 装填：弧走着（琥珀），装好那一下圈涨一下
      local ready = I.ready ~= false
      if ready and not wasReady then
        readyT = t
        if G.wtVoice and wasReady == false then G.wtVoice("loaded") end   -- 车组语音：装填完毕（⑬）
      end
      wasReady = ready
      local flash = ready and (t - readyT) < 0.45   -- 刚装好：整圈绿亮一下
      AIM.rel.root.Visible = (not ready) or flash
      AIM.ringS.Transparency = ready and not flash and 0.02 or 0.65   -- 装填时鼠标圈的白线压暗，进度弧盖在同一道线上
      if not ready then AIM.rel.set(I.relK or 0, relColor(I.relK)) elseif flash then AIM.rel.set(1, PEN_OK) end
      AIM.relT.TextColor3 = relColor(I.relK)
      AIM.relT.Text = ready and "" or string.format("%.1f", I.left or 0)
      local pop = math.clamp(1 - (t - readyT) / 0.25, 0, 1)
      local nud = ready and 0 or math.clamp(1 - (t - (st.nudgeT or -9)) / 0.22, 0, 1)   -- 还没装好就按了开火（Drive tryFire）：圈一缩、秒数亮白一下
      AIM.scale.Scale = ks * (1 + 0.18 * pop - 0.1 * nud)
      if nud > 0 then AIM.relT.TextColor3 = relColor(I.relK):Lerp(WHITE, nud) end
      -- 测距（用户 11-25「全部都做」⑤）：按 R 才有（只有历史模式）——有激光测距的马上准，
      --   没有的（豹 1、M60A1、BMP-1）车长估两秒、报个整 50 米的数（≈）；10 秒后作废
      do   -- 只有历史（11-27）：按 R 才测距
        local f = st.fcs
        if f and f.estimating then AIM.rng.Text = T("wtt.est")
        elseif f and f.R and (f.man or (f.laseT and t - f.laseT < 10)) then AIM.rng.Text = (f.est and "≈" or "") .. T("vh.m", f.R)
        elseif f and f.noRet and f.laseT and t - f.laseT < 3 then AIM.rng.Text = "----"
        else AIM.rng.Text = "" end   -- 没测距：什么都不写（12-04 用户「文字太尴尬了」：原来一直挂着「R 测距」）
      end
    else
      AIM.root.Visible, AIM.gun.Visible, AIM.want.Visible = false, false, false
    end
    local ok, err = pcall(stepBar, st, I)
    if not ok and G.showError then G.showError("战雷弹药栏：" .. tostring(err)) end
    layout()   -- 弹药栏排好（这辆车几格）以后再定大小、位置
    ok, err = pcall(stepDI, st)
    if not ok and G.showError then G.showError("战雷损伤图：" .. tostring(err)) end
  end
  G.wtTankShown = function() return gui.Enabled end   -- TankHud（车旁车速牌）、WtHud（旧的车组面板）看这个收起
  G.wtTankSlots = function() return slotDef end   -- 测试用

  G.frameConn("WtTank", function()
    frameNo += 1
    -- 下车、坐进车里、换触屏布局：VehHud 不调了——连着 4 帧没调、过了 0.25 秒才收（卡一下不算）
    if gui.Enabled and frameNo - shownF > 4 and os.clock() - shownT > 0.25 then
      gui.Enabled = false
      hiddenT = os.clock()
    end
  end)
end

return WtTank

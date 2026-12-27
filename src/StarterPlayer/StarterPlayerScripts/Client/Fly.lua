--!native
--!optimize 2
-- Roblox全面大战场（客户端）——飞机、直升机：样子和驾驶
--   样子（G.viewKind.air，View.lua 每帧调）：AirModels 按型号拼零件；位置平滑跟着服务器的 Root，舵面、起落架、弹舱、座舱盖、旋翼按实体属性
--     （Thr、Gear、Pit、Rol、Yaw、Bay、BayS、Rpm、Ty、Gp……）摆；自己开的用本地的；被击毁的往下掉、冒火冒黑烟，落地炸一下
--   驾驶（服务器推来的 S.veh.air）：位置在本地算，每秒 15 次报给服务器（Air.lua 查速度、查撞地）
--     固定翼（用户 11-21：改成 WASD 控制方向、不要准心控制；飞机太灵活）：键盘就是驾驶杆——S 拉杆抬头、W 推杆低头、A / D 滚转、
--       Q / E 方向舵（杆量按住 0.25～0.3 秒匀速推满、松开回中），Shift / Ctrl 油门（推满再推进加力，↑ / ↓ 同样）；松杆 1 g、保持坡度（不回正）；
--       镜头钉在机身后上方顺着机头看，机头前方的全息标记一直在屏幕正中（航炮就打那里）；按住右键拖动自由看；
--       滚转、俯仰角速度和最大过载收到真飞机的五六七成（AGIL）。无人机（平板上飞）照旧鼠标给方向、W / S 油门；
--       开着光电吊舱、飞出作战区自动掉头时也是按给的方向自动飞（教官）；
--       速度不够失速（机头往下掉）、爬升掉速、俯冲加速、拉杆转弯掉能量；跑道 / 甲板上：油门加速，速度够了按 S 抬头离地；
--       放着起落架、下沉不快、速度不快、姿态平就能落地（落在自己的机场 / 甲板上停 5 秒补弹修理）
--     直升机（11-28 起照战雷的鼠标瞄准）：鼠标准心定方向（往下往前飞、往上减速）、W 升 / S 降、A / D 侧飞、Q / E 转机头（快的时候压坡度转弯），旋翼先转起来才飞得动；机头炮塔跟着镜头瞄
--     武器：鼠标左键 机炮（直升机机头炮塔跟着鼠标瞄）；F 发导弹 / 火箭 / 炸弹（1～6 选用哪种；导弹、制导炸弹要锁定：目标在导引头视场里待够锁定时间），
--       R 换目标；X 热诱弹；G 起落架；空格 下飞机（在天上跳伞）
--     平显：速度、高度、油门、准星（机头指向）、锁定框、炸弹落点、失速 / 拉起 / 导弹来袭 / 飞出作战区警告（鼠标瞄准圈只有无人机画）
local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local UIS = game:GetService("UserInputService")

local Fly = {}

function Fly.init(G)
  local Map = require(RS:WaitForChild("Map"))
  local AD = require(RS:WaitForChild("AirDefs"))
  local AM = require(script.Parent:WaitForChild("AirModels"))
  local V = Vector3.new
  local CF = CFrame.new
  local RGB = Color3.fromRGB
  local rad, deg = math.rad, math.deg
  local me = Players.LocalPlayer
  local cam = workspace.CurrentCamera
  local GR = AD.GRAV
  G.wreckPhys = require(RS:WaitForChild("WreckPhys"))   -- 被打掉的飞机、断翼、桨叶的刚体物理（12-02）
  G.airFire = require(script.Parent:WaitForChild("AirFire")).new(G)   -- 着火的火舌、烟带（12-02；WtAir 也用）
  -- 固定翼的飞行物理（用户 11-26 晚：「每个飞机要有不同的参数」「现在飞机驾驶感觉过于灵敏」）：FlightModel.lua 的六自由度——
  --   每型按自己的重量、推力、翼面积、升力、阻力、过载 / 失速迎角、转动惯量、稳定性、阻尼飞；原来「滚转 / 俯仰角速度乘个系数」（AGIL）的手调法去掉了
  local FM = require(RS:WaitForChild("FlightModel"))
  -- 直升机的飞行物理（第七十三包，用户 12-09「直升机没有物理引擎」）：HeliPhys.lua 的刚体 + 教官——旋翼拉力、功率、转速、尾桨、涡环按公开数据算，
  --   整架按受力 / 力矩积分；下面 heliPhysics 只把按键、准心翻成「想要的姿态、升降」交给教官
  local HP = require(RS:WaitForChild("HeliPhys"))
  HP.M = AD.M
  local function T(k, ...) return G.T(k, ...) end
  local function clamp(v, a, b) return v < a and a or (v > b and b or v) end
  local function approach(a, b, s)
    if a < b then return math.min(b, a + s) end
    return math.max(b, a - s)
  end
  local function angDiff(a, b) return (b - a + math.pi) % (2 * math.pi) - math.pi end
  local function smooth(a, b, v) local t = clamp((v - a) / (b - a), 0, 1) return t * t * (3 - 2 * t) end
  local function ground(x, z) return AD.ground(Map, x, z) end
  -- 看得见的地面（用户 11-28 夜「目前飞机开一会就自动爆炸显示被ground击杀」）：雪山图的地形开服以后在后台写十几二十分钟（服务器在
  --   workspace 上挂着 TerrainBusy），没写到的地方真的山还没出来——只有垫底的一层雪、或者什么都没有；原来按地图的高度函数判撞地，
  --   一头撞进看不见的山。地形还在写时：高度函数说碰到地了，再从上往下打一条射线看那里真有没有地形 / 零件，没有就按看得见的算
  --   （服务器 Air.lua 按 World.lua 记的写没写到判，同一个意思）；海上、甲板不用看；地形写完了（烘焙过的地点文件开服就是）照旧
  local seenParams = RaycastParams.new()
  seenParams.FilterType = Enum.RaycastFilterType.Include
  local function seenGround(x, z, y, g)
    if g <= 2 or workspace:GetAttribute("TerrainBusy") ~= true or AD.onDeck(Map, x, z) then return g end
    local m = workspace:FindFirstChild("Map")
    seenParams.FilterDescendantsInstances = m and { workspace.Terrain, m } or { workspace.Terrain }
    local top, bot = math.max(g, y) + 40, y - 80
    local res = workspace:Raycast(Vector3.new(x, top, z), Vector3.new(0, bot - top, 0), seenParams)
    if res then return math.min(g, res.Position.Y) end
    return math.min(g, bot)
  end
  G.flySeenGround = seenGround   -- 测试用
  -- 镜头底下看得见的地面（坠机镜头、阵亡镜头不钻地；12-02 测试员：撞地以后「镜头往后上方退时下半屏露出天蓝色和黑色三角面」）：
  --   地形函数、远处地形画出来的那一层（HoggarFar）、往下打一条射线碰到的（体素地形、楼、甲板）取最高的；交战区四周看不见的墙顶不算
  G.camGroundAt = function(x, z, y)
    local g = ground(x, z)
    local fg = G.farGround and G.farGround(x, z)
    if fg and fg > g then g = fg end
    local m = workspace:FindFirstChild("Map")
    seenParams.FilterDescendantsInstances = m and { workspace.Terrain, m } or { workspace.Terrain }
    local top = math.max(g, y or g) + 300
    local ok, res = pcall(function() return workspace:Raycast(Vector3.new(x, top, z), Vector3.new(0, g - top - 400, 0), seenParams) end)
    if ok and res and res.Position.Y > g and not (res.Instance and res.Instance.Name == "Bound") then g = res.Position.Y end
    return g
  end

  local st = nil   -- 正在开 / 坐的飞机
  G.fly = nil
  local flStart, flStop   -- 自由视角（下面定义）
  G.AD = AD

  ---------------------------------------------------------------- 样子

  -- 挂载属性 "pl15,pl15,,kd88" → { "pl15", "pl15", false, "kd88" }
  local function parseLoad(s, d)
    local out = {}
    local i = 0
    for w in string.gmatch((s or "") .. ",", "([^,]*),") do
      i += 1
      out[i] = (w ~= "") and w or false
    end
    for k = 1, #(d.st or {}) do if out[k] == nil then out[k] = false end end
    return out
  end

  -- 转的东西（旋翼、尾桨、螺旋桨、风扇、涡轮）每帧转多少：一帧最多转过叶片间隔的四成（用户 11-26「飞机发动机有 bug」）——
  --   一帧转过半个间隔以上，眼睛看到的就是停住、倒着转（车轮效应）：原来涡轮满油门一帧转 40°（18 片叶片正好两个间隔），
  --   推满油门涡轮反而不动、往回转；A-10 的风扇一帧 54°（14 片，两个间隔多）也是；帧率低时旋翼、尾桨也会这样
  local function spinStep(cur, rate, nBlades, dt)
    return ((cur or 0) + math.min(rate * dt, 0.4 * (2 * math.pi / math.max(nBlades, 1)))) % (math.pi * 2)
  end
  local CH = { thr = "Thr", gear = "Gear", flap = "Flap", pit = "Pit", rol = "Rol", yaw = "Yaw", bay = "Bay", bayS = "BayS", rpm = "Rpm", col = "Col", can = "Can",
    hook = "Hook", brk = "Brk", ty = "Ty", gp = "Gp", fold = "Fold", chute = "DChute" }

  ---------------------------------------------------------------- 被击毁的飞机：坠落（用户 11-23：把宣传片里的动画做进游戏）
  --   照片子里阿帕奇被防空车打中的样子——直升机：尾桨没了，机身越转越快（一开始每秒 2 弧度多、往上加到 9）、机头往下栽、左右晃，
  --     尾梁上一团火、拖着一长条黑烟往下掉；固定翼：顺着速度栽下去、慢慢滚转，发动机那里拖着火和黑烟；砸到地上炸开，残骸躺在地上接着烧十几秒。
  --   原来服务器 4 秒后就把实体收了，高处打下来的掉到一半凭空没了：收了以后这里接着演完（viewKind.air.remove 留下、falling 每帧接着动）
  local falling = {}
  G.airFalling = falling   -- 测试用
  -- 烧黑：原模型的贴图去掉（贴图盖住颜色）、颜色压成焦黑；灯全灭。一架只做一次——
  --   12-02 用户「我觉得飞机不需要直接变成残骸 先着火飞一会呗」：原来一被打掉整架当场烧黑；现在空中炸开那一下、落地那一下才烧黑
  G.airChar = function(v)
    local M = v.M
    if not M or v.charred then return end
    v.charred = true
    M.dark = true
    for _, it in ipairs(M.items) do
      local p = it.p
      if p:IsA("MeshPart") then
        for _, sa in ipairs(p:GetChildren()) do if sa:IsA("SurfaceAppearance") then sa:Destroy() end end
        pcall(function() p.TextureID = "" end)
        if p.Transparency < 1 then p.Color = Color3.fromRGB(40, 38, 36) end
      elseif p:IsA("BasePart") and p.Transparency < 1 then p.Color = p.Color:Lerp(Color3.new(0.05, 0.05, 0.05), 0.6) end
    end
  end
  -- whyO：本机自己判的坠毁（撞地 crash、出界 blast）——不等服务器的 WreckWhy
  local function wreckStart(v, vel, whyO)
    local d, M = v.def, v.M
    local heli = d.kind == "heli"
    local lv = v.cf.LookVector
    v.wreck = { vel = vel, t = 0, heli = heli, spin = (math.random() - 0.5) * 3, yaw = math.atan2(-lv.X, -lv.Z),
      pitch = math.asin(clamp(lv.Y, -1, 1)) }
    local W = v.wreck
    -- 怎么没的（服务器 Air.lua onDeath 写的 WreckWhy；用户 11-28 夜「目前直升机爆炸效果也弄的跟坦克一样吧」+ 战雷 P-61 那段截图）：
    --   blast 空中炸开（WreckFx G.airBlastFx：一团团火球、碎片、断翼 / 桨叶甩飞），残骸机身一大团火、浓烟往下掉；
    --   ko 飞行员昏迷：飞机是好的，不着火、不冒烟，滑下去；wing / crash：尾梁、尾喷口着火往下掉。落地都照坦克殉爆（G.airCrashFx）
    --   burn（12-02「我觉得飞机不需要直接变成残骸 先着火飞一会呗」，同战雷）：照原样、烧着的那台发动机拖着火舌和黑烟接着飞 WreckFly 秒
    --   （服务器定，每台客户端一样），到时候按 WreckEnd 收场（G.airWreckEnd：空中炸开 / 一边机翼烧断打着转 / 一头栽下去）
    local em = v.em
    local why = whyO or (em and em:GetAttribute("WreckWhy"))
    W.why = why
    local big = why == "blast"
    local flyT = (why == "burn" and em) and tonumber(em:GetAttribute("WreckFly")) or nil
    if flyT and flyT > 0 then W.fly = { T = flyT, endK = (em and em:GetAttribute("WreckEnd")) or "dive" } end
    if big then G.airChar(v) elseif M then M.dark = true end   -- 灯：被打掉就灭；烧黑等炸开 / 落地
    -- 火、黑烟：挂在尾梁（直升机）/ 烧着的那台发动机的喷口（固定翼）/ 机身正中（空中炸开：油箱）上的一个看不见的零件
    local h = Instance.new("Part")
    h.Name = "WreckFire"
    h.Anchored, h.CanCollide, h.CanQuery, h.CanTouch, h.CastShadow = true, false, false, false, false
    h.Transparency, h.Size = 1, V(0.4, 0.4, 0.4)
    h.Parent = v.model
    W.h = h
    W.hold = heli and CF(0, d.H * 0.18, d.L * 0.36) or CF(0, 0, d.L * 0.46)   -- 尾梁 / 尾喷口（机头是 −Z）
    if not heli and not big and M and AM.nozzles then   -- 双发：活着的时候烧的是哪一台（WtaFireE），火就接着从那个喷口往后吹
      local fe = em and em:GetAttribute("WtaFireE")
      local best = nil
      for _, nz in ipairs(AM.nozzles(M)) do
        local sd = (nz.p.X < -0.1) and "L" or ((nz.p.X > 0.1) and "R" or nil)
        if best == nil or (fe ~= nil and sd == fe) then best = nz end
      end
      if best then W.hold = CF(best.p + V(0, 0, math.max(0.4, best.r or 0.6))) end
    end
    if big then W.hold = CF(0, d.H * 0.1, 0) end   -- 油箱在机身正中：一大团火、更粗的黑烟
    -- 火舌、浓黑烟带（AirFire.lua，12-02「包括着火啥的」「跟战雷做到一样」）：原来是留在原地的粒子，掉得快的残骸后面是一颗颗断开的火球、
    --   一串烟珠子；现在火舌锁在挂点上往后吹（挂点每帧转到速度的反方向：翻滚着掉也是火和烟往后拖），黑烟是一整条连续的带子、挂十几秒
    local r0 = heli and math.max(1.2, (d.H or 8) * 0.14) or math.max(0.9, ((d.fus and d.fus.w) or 4) * 0.35)
    W.r0 = r0
    local fire = G.airFire.fire(h, r0 * (big and 1.9 or 1))
    local smoke = G.airFire.trail(h, "smoke", r0 * (big and 2.6 or 1.5))
    W.fire, W.smoke, W.light = fire, smoke, fire.light
    if big then fire.light.Range = 50 end
    fire:on(why ~= "ko")
    smoke:on(why ~= "ko")
    if big then
      local g = ground(v.cf.Position.X, v.cf.Position.Z)
      if v.cf.Position.Y - g > 8 and G.airBlastFx then   -- 贴着地被打爆的不在空中炸：马上落地那一下照坦克殉爆
        local ok, err = pcall(G.airBlastFx, v, W)
        if not ok then warn("[飞机空中炸开] " .. tostring(err)) end
      end
    end
    -- 怎么掉（12-02 用户「目前飞机爆炸后不符合物理引擎」）：交给刚体物理（ReplicatedStorage/WreckPhys.lua）——
    --   接着被打掉那一刻的速度（服务器记的 WreckV；自己开的按本机的飞行速度）往前冲、1 g 往下拽、阻力按速度平方；
    --   还完整的机体有升力、被来流慢慢扶正（风标），断了一边翼的滚起来螺旋往下钻，空中炸开的带着角速度翻滚；
    --   直升机旋翼还在转的：尾桨没了反扭矩越转越快、旋翼还托着一点，桨叶全飞了的像石头一样翻着掉。
    --   翻滚方向、滚转方向按实体编号定（每台客户端一样）
    local WP = G.wreckPhys
    local rng = WP.rng(WP.seedOf(v.id or (em and em:GetAttribute("EntId")) or 1))
    local function rnd(a, b) return a + (b - a) * rng() end
    local function rndAxis() return Vector3.new(rnd(-1, 1), rnd(-1, 1), rnd(-1, 1) + 0.01).Unit end
    local gone = (M and M.wingGone) or {}
    local wa = em and em:GetAttribute("WtaWing")
    if not (gone.L or gone.R) and (wa == "L" or wa == "R") then gone = { [wa] = true } end
    local cs, inert = WP.aircraftShape(d, gone)
    local o = { corners = cs, inertia = inert, g = GR }
    local sp = vel.Magnitude
    local w0 = rndAxis() * rnd(0.05, 0.2)
    if heli then
      if why == "crash" then
        -- 自己撞地（12-06 夜用户「直升机坠毁很奇怪」）：原来同空中炸开一样随便挑个方向翻滚（每秒 0.8～1.8 弧度）——贴着地撞上去的
        --   一下子满天乱翻。现在接着撞的那一刻的速度、姿态往前冲，旋翼一碰地打碎（WreckPhys：托力、反扭矩没了），往前栽、侧翻，靠地面冲量翻过去
        o.vt, o.kw, o.kd = 190, 2e-6, 0.002
        w0 = rndAxis() * rnd(0.05, 0.25)
      elseif why == "blast" or why == "wing" or (M and M.bladesGone) then   -- 桨叶没了：没有升力，翻着往下掉
        o.vt, o.kw, o.kd = 190, 2e-6, 0.002
        w0 = rndAxis() * rnd(0.8, 1.8)
      else   -- 旋翼还在转、尾桨没了：反扭矩越转越快、旋翼还托着一点（六秒里慢慢托不住）、左右晃；一碰地旋翼打碎（WreckPhys rotor）
        --   12-06 夜：转速上限每秒 9 → 5 弧度（快一圈多 / 秒是陀螺，掉尾桨的直升机大约一两秒一圈）、角加速度 3.2 → 2
        o.vt, o.kw, o.kd = 150, 4e-6, 0.004
        o.gk, o.gkTo, o.gkT = 0.45, 0.85, 6
        o.yaw, o.yawMax, o.wob = ((rng() < 0.5) and -1 or 1) * 2, 5, 1.0
        o.rotor = true
      end
      o.mu, o.e, o.plow = 0.6, 0.08, 0.9
    else
      local cl0 = 0.9 * GR / math.max(sp, 300) ^ 2   -- 被打掉那一刻的速度上，升力差不多托得住九成
      if why == "blast" then
        o.vt, o.cl, o.kw, o.kd = 230, 0, 3e-6, 0.0015
        w0 = rndAxis() * rnd(1.2, 2.6)
      elseif gone.L or gone.R then   -- 断了一边：只剩另一边的升力，往断的那边滚（左边没了往左滚）
        o.vt, o.cl, o.kw, o.kd = 380, cl0 * 0.35, 2.4e-5, 0.005
        o.roll = (gone.L and -1 or 1) * 2.2e-5
      elseif why == "ko" then   -- 飞行员昏迷：飞机是好的，接着飘、掉速、机头慢慢往下栽
        o.vt, o.cl, o.kw, o.kd = 900, cl0, 3.6e-5, 0.007
        o.roll = (rng() - 0.5) * 2e-6
      elseif W.fly then   -- 着火接着飞：机体还完整——升力托着、风标扶着顺着飞，没推力慢慢掉速；升力一点点托不住、慢慢往下沉（wreckMove），到点收场
        o.vt, o.cl, o.kw, o.kd = 1000, cl0, 4e-5, 0.008
        o.roll = ((rng() < 0.5) and -1 or 1) * rnd(0.03, 0.1) * 2.2e-5
        W.fly.cl, W.fly.roll = cl0, o.roll
      else   -- 着火、发动机没了：往下栽，慢慢滚
        o.vt, o.cl, o.kw, o.kd = 700, cl0 * 0.55, 3e-5, 0.006
        o.roll = ((rng() < 0.5) and -1 or 1) * rnd(0.15, 0.4) * 2.2e-5
      end
      o.mu, o.e, o.plow = 0.5, 0.15, 0.6
    end
    W.body = WP.new(v.cf, vel, w0, o)
  end
  -- 残骸的地面：高度（同飞行）、法向（按高度差分）
  G.wreckEnv = { height = function(x, z) return ground(x, z) end }   -- （放 G 上：这个函数的局部变量快到上限）
  G.wreckEnv.normal = G.wreckPhys.normalFrom(G.wreckEnv.height)
  -- 着火飞完了怎么收场（服务器的 WreckEnd，每台客户端一样；碎片、断翼往哪甩按实体编号定）：
  --   blast 空中炸开——一团团火球、碎片、外翼 / 桨叶甩飞（WreckFx airBlastFx），这一下烧黑，机身一大团火翻滚着掉；
  --   wing 一边机翼烧断——那边外翼翻滚着掉（WtAir G.airWingOff），只剩另一边的升力：往断的那边滚着螺旋往下钻；
  --   dive 一头栽下去——升力没了大半、风标弱了，机头往下栽、慢慢滚着，一路烧到地上（直升机：接着打着转往下掉）
  G.airWreckEnd = function(v, W, B)
    local F = W.fly or {}
    local k = F.endK or "dive"
    local d = v.def
    local WP = G.wreckPhys
    local rng = WP.rng(WP.seedOf(v.id or 1) + 977)
    local function rnd(a, b) return a + (b - a) * rng() end
    W.vel = B.v   -- 甩出去的碎片、外翼带着这一刻的速度
    W.endK = k
    if k == "blast" then
      local p = v.cf.Position
      if p.Y - ground(p.X, p.Z) > 8 and G.airBlastFx then
        local ok, err = pcall(G.airBlastFx, v, W)
        if not ok then warn("[飞机空中炸开] " .. tostring(err)) end
      end
      G.airChar(v)
      W.why = "blast"
      -- 火换成机身正中一大团（油箱）、更粗的黑烟；原来那条烟带关掉（已经拖出去的那一截照常慢慢散）
      W.hold = CF(0, d.H * 0.1, 0)
      local f2 = G.airFire.fire(W.h, (W.r0 or 1) * 1.9)
      local s2 = G.airFire.trail(W.h, "smoke", (W.r0 or 1) * 2.6)
      if W.fire then W.fire:on(false) end
      if W.smoke then W.smoke:on(false) end
      f2.light.Range = 50
      f2:on(true)
      s2:on(true)
      W.fire, W.smoke, W.light = f2, s2, f2.light
      -- 没了气动外形：翻滚着掉
      local ax = Vector3.new(rnd(-1, 1), rnd(-1, 1), rnd(-1, 1) + 0.01).Unit
      B.w = B.w + ax * rnd(1.2, 2.6)
      B.cl, B.kw, B.kd, B.roll = 0, 3e-6, 0.0015, 0
      B.kdrag = B.g / (230 * 230)
      if W.heli then   -- 桨叶全飞了（airBlastFx 里甩的）：旋翼不再托着、不再越转越快，像石头一样翻着掉
        B.yaw, B.wob, B.gk, B.gkTo = 0, 0, 1, nil
        B.kw, B.kd = 2e-6, 0.002
        B.kdrag = B.g / (190 * 190)
      end
    elseif k == "wing" and not W.heli then
      local side = (rng() < 0.5) and "L" or "R"
      if G.airWingOff then
        local ok, err = pcall(G.airWingOff, v, side, B.v)
        if not ok then warn("[飞机断翼] " .. tostring(err)) end
      end
      B.cl = (F.cl or B.cl) * 0.35
      B.kw, B.kd = 2.4e-5, 0.005
      B.roll = ((side == "L") and -1 or 1) * 2.2e-5
      B.kdrag = B.g / (380 * 380)
    elseif not W.heli then
      B.cl = (F.cl or B.cl) * 0.15
      B.kw = 1.4e-5
      B.roll = (((F.roll or 0) >= 0) and 1 or -1) * 0.6 * 2.2e-5
      B.kdrag = B.g / (700 * 700)
    end
  end
  local function wreckMove(v, dt)
    local W, d = v.wreck, v.def
    if not W then return end
    W.t += dt
    if W.down then   -- 躺在地上烧：火慢慢小下去
      W.burn = (W.burn or 0) + dt
      if W.big and G.airBurnStep then G.airBurnStep(W.big, W.burn) end   -- 照坦克残骸的大火、烟柱（WreckFx），72 秒停、80 秒收掉
      -- 挂点上的小火舌烧十秒灭、黑烟带关掉（地上的大火、烟柱是 WreckFx 那一份）；火舌不再被风吹长
      if W.smoke then W.smoke:on(false) end
      if W.fire then
        W.fire:on(W.burn < 10)
        W.fire:speed(0, os.clock())
      end
      return
    end
    local B = W.body
    if not B then return end
    -- 着火接着飞（12-02「我觉得飞机不需要直接变成残骸 先着火飞一会呗」）：升力一点点托不住（火烧着、没推力）、滚得越来越明显；
    --   到 WreckFly 秒按 WreckEnd 收场（G.airWreckEnd）；没到点就砸到地上的照常撞毁
    local F = W.fly
    if F and not F.done and not W.crashDone then
      local u = math.min(1, W.t / math.max(F.T, 0.1))
      if not W.heli and F.cl then
        B.cl = F.cl * (1 - 0.35 * u)
        B.roll = F.roll * (1 + 2 * u)
      end
      if W.t >= F.T then
        F.done = true
        local ok, err = pcall(G.airWreckEnd, v, W, B)
        if not ok then warn("[飞机着火飞完] " .. tostring(err)) end
      end
    end
    G.wreckPhys.step(B, dt, G.wreckEnv)
    v.cf = B.cf
    -- 直升机残骸一碰地：转着的桨叶抽到地上打碎、甩出去（同空中炸开那一套 WtAir G.airBreakApart），桨盘没了、不再转
    --   （12-06 夜用户「直升机坠毁很奇怪」：原来躺在地上滑的时候旋翼还照转，WreckPhys 里旋翼也还托着、还在加反扭矩）
    if W.heli and B.everContact and not W.rotorBroke then
      W.rotorBroke = true
      W.vel = B.v
      if G.airBreakApart and v.M and not v.M.bladesGone then
        local ok, err = pcall(G.airBreakApart, v, W)
        if not ok then warn("[直升机桨叶打碎] " .. tostring(err)) end
      end
    end
    local lk = B.cf.LookVector
    W.yaw = math.atan2(-lk.X, -lk.Z)
    -- 撞毁：第一下重砸（法向速度大），或者高速擦地（肚皮贴着地滑也碎了）——照坦克殉爆炸，只炸一次；残骸接着滑、翻。
    --   W.forceHit：本机判的撞楼 / 撞障碍物（Fly crash 的 hit：地面物理不知道楼在哪）——撞的那一点马上炸
    local hit = W.forceHit or B.hit
    if not W.crashDone and (hit or (B.contact and B.v.Magnitude > 60)) then
      W.crashDone = true
      G.airChar(v)   -- 落地这一下才烧黑（着火飞的那一段照原样）
      local p = hit and hit.p or Vector3.new(B.cf.Position.X, ground(B.cf.Position.X, B.cf.Position.Z), B.cf.Position.Z)
      W.hitV = hit and hit.v or B.v
      -- 用户 11-28 夜「目前直升机爆炸效果也弄的跟坦克一样吧」：照坦克殉爆炸（WreckFx G.airCrashFx），残骸接着大火、浓烟烧一分多钟
      local Bg = nil
      if G.airCrashFx then
        local ok, res = pcall(G.airCrashFx, v, p, W)
        if ok then Bg = res else warn("[飞机坠地爆炸] " .. tostring(res)) end
        W.crashed = ok
      end
      W.big = Bg
      W.burnMax = Bg and 80 or 16
      if not W.crashed then
        if G.boom then G.boom(p, W.heli and 2.6 or 3, "wreck") end
        if G.flash then G.flash(p + V(0, 6, 0), RGB(255, 160, 70), 90, 18, 1.1) end
      end
    end
    -- 大火、浓烟柱跟着残骸走（滑出去的时候；落地那一下的火球、焦痕留在撞的地方）
    if W.big and W.big.h and W.big.h.Parent then
      local q = B.cf.Position
      W.big.h.CFrame = CFrame.lookAt(q + V(0, 1.5, 0), q + V(0, 3, 0))
    end
    -- 停稳了（或者在地上折腾了十几秒）：躺下烧
    if B.rest or (B.everContact and B.slideT > 14) then
      W.down = true
      if not W.crashDone then   -- 慢慢滑停的（没重砸过）：停下来那一下再炸
        W.crashDone = true
        G.airChar(v)
        local p = B.cf.Position
        if G.airCrashFx then
          local ok, res = pcall(G.airCrashFx, v, p, W)
          if ok then W.big = res end
          W.crashed = ok
        end
        W.burnMax = W.big and 80 or 16
      end
    end
    -- 火舌、烟带的挂点：放在着火那块，朝向速度（火和烟往速度的反方向吹；慢下来以后按机身）；火舌按速度吹长
    if W.h then
      local q = (v.cf * W.hold).Position
      local vv = B.v
      W.h.CFrame = (vv.Magnitude > 4) and CFrame.lookAt(q, q + vv) or (v.cf * W.hold)
      if W.fire and W.fire.on0 then W.fire:speed(vv.Magnitude, W.t) end
      if W.smoke and W.smoke.on0 then W.smoke:speed(vv.Magnitude) end
    end
  end
  -- 服务器收了实体以后接着演：落地烧够了再删
  G.frameConn("AirWreck", function(dt)
    if #falling == 0 then return end
    local now = os.clock()
    for i = #falling, 1, -1 do
      local v = falling[i]
      local ok = pcall(function()
        wreckMove(v, dt)
        local d = v.def
        if d.rotor and v.c and not (v.wreck and (v.wreck.down or v.wreck.rotorBroke)) then   -- 主旋翼还在转（尾桨没了；碰地以后桨叶打碎、不转）
          v.spin1 = ((v.spin1 or 0) + 0.7 * d.rotor.rpm / 60 * math.pi * 2 * 0.3 * dt) % (math.pi * 2)
          v.c.spin1 = v.spin1
        end
        if v.M then AM.pose(v.M, v.cf, v.c or {}, now) end
      end)
      local W = v.wreck
      if not ok or not W or (W.down and (W.burn or 0) > (W.burnMax or 16)) or (not W.down and W.t > 60) then
        if v.model then v.model:Destroy() end
        table.remove(falling, i)
      end
    end
  end)

  -- Fx.lua 的 boom：服务器 crash()（撞地、出界）、空中相撞发的那一下 c = "wreck"——这边的残骸自己会照坦克殉爆炸（空中炸开 / 落地：
  --   WreckFx airBlastFx / airCrashFx），不再叠一个。只认刚被打掉的（还没开始掉、掉了不到 1.5 秒）
  G.airWreckNear = function(p, r)
    for em, v in pairs(G.views or {}) do
      if v.kind == "air" and v.def and em.Parent ~= nil and (em:GetAttribute("WreckWhy") ~= nil or v.wreck ~= nil) and (not v.wreck or v.wreck.t < 1.5) then
        local q = (v.cf and v.cf.Position) or (v.root and v.root.CFrame.Position)
        if q and (q - p).Magnitude < r then return true end
      end
    end
    return false
  end

  -- 阵亡镜头跟着自己那架往下掉的残骸（DeathFx.lua，用户 11-27「飞机被干掉后不要立马爆炸 先跟随视角」）：
  --   实体还在就是 View 里那一份，服务器收走以后在上面的 falling 里接着演
  G.airWreckView = function(id)
    if id == nil then return nil end
    local v = G.viewById and G.viewById(id)
    if v and v.def then return v end
    for _, f in ipairs(falling) do if f.id == id then return f end end
    return nil
  end

  G.viewKind = G.viewKind or {}
  G.viewKind.air = {
    importReady = function(v) return v.M ~= nil and not v.M.imported and v.def ~= nil and AM.importedFor(v.def) ~= nil end,   -- 原模型后来才复制齐：View 重建
    -- 实体被服务器收走：被击毁、还在往下掉 / 躺着烧的留下来接着演（上面的 falling），别的照常删
    remove = function(v)
      if v.wreck and not (v.wreck.down and (v.wreck.burn or 0) > (v.wreck.burnMax or 16)) then
        if v.bb then v.bb:Destroy() v.bb = nil end
        table.insert(falling, v)
        return true
      end
      return false
    end,
    build = function(v, em, team)
      local d = AD.get(em:GetAttribute("Model") or "")
      if not d then return false end
      local M = AM.build(d, team, parseLoad(em:GetAttribute("Load"), d))
      v.M, v.def, v.model, v.anchor = M, d, M.model, M.anchor
      v.c = {}
      v.spin1, v.spin2, v.spinT, v.spinP = math.random() * 6, math.random() * 6, 0, 0
      v.cf = v.root.CFrame
      v.frame = 0
      return true
    end,
    step = function(v, dt, camPos)
      local em, d, M = v.em, v.def, v.M
      local own = st and st.em == em and st
      local target = v.root.CFrame
      if v.wreck or em:GetAttribute("Wreck") then   -- 被击毁：坠落（wreckStart / wreckMove 在上面）；自己撞的本机先起了残骸（crash），不等服务器
        if not v.wreck then   -- 初速度：自己开的按本机的飞行速度；别人的按服务器记下的被打掉那一刻的速度（WreckV），没有才按画面插值估的
          local sv = em:GetAttribute("WreckV")
          wreckStart(v, (own and own.vel) or ((typeof(sv) == "Vector3") and sv) or (v.fl and v.fl.vel) or V())
        end
        wreckMove(v, dt)
      elseif own then
        v.cf = own.cf
      else   -- 别人的飞机：快照插值（匀速，不一顿一顿；跳太远直接过去）
        v.cf = G.follow(v, target, 400)
      end
      -- 通道：自己开的用本地的操纵量；别人的读属性
      local c = v.c
      if own then
        for k in pairs(CH) do c[k] = own.c[k] or 0 end
      else
        for k, a in pairs(CH) do c[k] = em:GetAttribute(a) or 0 end
        if em:GetAttribute("BayS") == nil then c.bayS = c.bay end
        v.foldS = approach(v.foldS or c.fold, c.fold, dt / 4)   -- 折翼：服务器按 0.1 一档推过来，这边平滑成动画
        c.fold = v.foldS
      end
      -- 发动机打坏了（WtAir WtaEng = 0）、油烧干了（Fuel = 0）、成了残骸：喷口里不再发亮、没有尾焰（原来照着油门一直喷）
      local engK = em:GetAttribute("WtaEng")
      local engDead = (engK ~= nil and engK <= 0) or em:GetAttribute("Fuel") == 0 or em:GetAttribute("Wreck") == true
      if engDead then c.thr = 0 end
      c.can = 0   -- 座舱盖全程关着（用户 12-01「全部全程关闭」）：自己的、别人的、没人开的飞机都一样，不看服务器发来的 Can
      v.foldS = approach(v.foldS or c.fold, c.fold, dt / 4.5)   -- 折叠机翼（用户：折叠机翼没有动画）：也是 0 / 1，显示时四秒多慢慢折起、展开
      c.fold = v.foldS
      local onGround = (own and own.ground) or (not own and c.gear > 0.9 and (v.cf.Position.Y - ground(v.cf.Position.X, v.cf.Position.Z) - d.gearH) < 1.5)
      c.door, c.ramp = 0, 0   -- 直升机的滑门、后跳板也全程关着（用户 12-01「所有飞机的座舱都要全程关闭」；原来落地就打开）
      -- 看上去的动作（AirMotion.lua，12-21 接 codex 的飞机更新）：舵面 / 桨盘不一格一格跳、旋翼停车有个过程、襟翼 / 减速板 / 尾钩有收放的过程、
      --   前轮转向、喷口调节片的惯性。只改 v.c 这一份（画面用），自己开的那份操纵量（own.c）不动
      AM.Motion.step(v, dt, own or nil, onGround and true or false, engDead)
      -- 远的少摆几次（一架几百个零件）。转的东西只在真摆的那一帧往前转、按隔了多久转（原来每帧照一帧的时间转、隔几帧才摆一次：
      --   远处的直升机桨叶一跳一跳，有时看着倒转）
      v.frame += 1
      local dist = (v.cf.Position - camPos).Magnitude
      local tracked = st and st.eo and st.tgp and st.tgp.em == em
      local every = (own or tracked or dist < 1500) and 1 or ((dist < 4000) and 2 or 4)
      local draw = v.frame % every == 0
      v.spinDt = (v.spinDt or 0) + dt
      local sdt = draw and v.spinDt or 0
      if draw then v.spinDt = 0 end
      -- 旋翼、螺旋桨转（看着比真的慢，免得一格一格跳；主桨原来是真转速的三成，桨叶改成越转越虚以后提到六成四）
      local rpm = c.rpm or 0
      if d.rotor then v.spin1 = spinStep(v.spin1, rpm / 100 * d.rotor.rpm / 60 * math.pi * 2 * 0.64, d.rotor.blades or 4, sdt) end
      if d.rotor2 then v.spin2 = spinStep(v.spin2, rpm / 100 * d.rotor2.rpm / 60 * math.pi * 2 * 0.64, d.rotor2.blades or 4, sdt) end
      if d.tail then v.spinT = spinStep(v.spinT, rpm / 100 * 18, (type(d.tail) == "table" and d.tail.blades) or 4, sdt) end
      if d.prop then   -- 推进式螺旋桨（MQ-9、攻击-2）：慢车也转（原来按油门，收了油门桨就停在半空）；打坏 / 没油几秒里慢下来，只剩迎风空转
        v.rpmP = approach(v.rpmP or 32, engDead and 8 or (32 + 0.68 * math.clamp(c.thr or 0, 0, 100)), (engDead and 10 or 45) * dt)
        v.spinP = spinStep(v.spinP, v.rpmP / 100 * (AM.Motion.profile(d).prop or 34), 3, sdt)
      end
      if d.fanEng then   -- 涡扇风扇（A-10）：慢车也转；转速跟着油门有惯性（原来油门一动风扇立刻变速），发动机停了几秒里停下来
        v.rpmF = approach(v.rpmF or 25, engDead and 0 or (25 + 0.75 * math.clamp(c.thr or 0, 0, 100)), (engDead and 14 or 53) * dt)
        v.spinF = spinStep(v.spinF, v.rpmF / 100 * 11.25, 14, sdt)
      end
      -- 喷气发动机的涡轮（AirModels 的发动机后段，18 片叶片）：跟着转速，慢车也转；
      --   发动机打坏 / 没油 / 成了残骸：转速几秒里掉到只剩风车转（原来照着油门接着转）
      if d.kind == "jet" and not d.prop then
        v.rpmJ = approach(v.rpmJ or rpm, engDead and 0 or math.clamp(rpm, 0, 110), (engDead and 25 or 70) * dt)
        v.spinJ = spinStep(v.spinJ, (0.12 + v.rpmJ / 100) * 7.6, 18, sdt)
      end
      c.spin1, c.spin2, c.spinT, c.spinP, c.spinF, c.spinJ = v.spin1, v.spin2, v.spinT, v.spinP, v.spinF, v.spinJ
      c.rpmP = v.rpmP   -- 螺旋桨转速：AM.pose 按它让桨叶变虚、出桨盘
      AM.setStores(M, em:GetAttribute("Stores"))
      if draw then AM.pose(M, v.cf, c, os.clock()) end
      if G.aeroStep then G.aeroStep(v, dt, own or nil, camPos) end   -- 机翼凝结雾、翼尖涡流、蒸汽锥、音爆（Aero.lua）
      if G.airSoundStep then G.airSoundStep(v, own or nil, engDead, c) end   -- 别人的飞机的发动机声：记位置、油门（AirSound.lua，声速延迟 + 多普勒）
      -- 旋翼下洗（用户 11-20：载具照 UE5 的水平升级）：直升机贴着地 / 水面，桨盘正下方往四周吹起一圈尘土（陆地）或水雾（海面），越低越浓。
      --   12-21 接 codex 的飞机更新：按每副旋翼自己的桨毂算（原来整架只在机身正下方一圈、离地 70 格以内一律算）——
      --   · 离地不到 1.9 个桨径才有，按转速的平方、拉着总距更强（Motion.wash）；机身倾着的时候那一圈往倾的反方向偏一点
      --   · 纵列双旋翼（CH-47）前后各一圈（v.wash、v.washRear）；共轴的（卡-52）两副叠着，只算一圈
      --   · 水面上是又快又短的白水雾（半秒多就落回去），陆地上的尘土飘得久
      if d.rotor then
        local tandem = d.style == "chinook"
        for wi = 1, tandem and 2 or 1 do
          local key = (wi == 1) and "wash" or "washRear"
          local rotor = (wi == 1) and d.rotor or d.rotor2
          local W = v[key]
          local k = 0
          if dist < 2200 and not v.wreck and rpm >= 5 and rotor then
            local center = v.cf * rotor.hub
            local h = Map.height(center.X, center.Z)
            local gy = math.max(h, 0)
            local altitude = math.max(0, center.Y - gy)
            k = AM.Motion.wash(d, c, rotor.r, altitude)
            if not W and k > 0.025 then
              local part = Instance.new("Part")
              part.Name = "RotorWash"
              part.Anchored, part.CanCollide, part.CanQuery, part.CanTouch, part.CastShadow = true, false, false, false, false
              part.Transparency, part.Size = 1, V(rotor.r * 1.12, 0.2, rotor.r * 1.12)
              part.Parent = v.model
              local pe = Instance.new("ParticleEmitter")
              pe.Texture = "rbxasset://textures/particles/smoke_main.dds"
              pe.Enabled, pe.Rate = false, 0
              pe.SpreadAngle = Vector2.new(88, 88)   -- 从正上方张开到快水平：往四周吹
              pe.EmissionDirection = Enum.NormalId.Top
              pe.Drag = 2.8
              pe.Rotation = NumberRange.new(0, 360)
              pe.RotSpeed = NumberRange.new(-40, 40)
              pe.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, rotor.r * 0.17), NumberSequenceKeypoint.new(1, rotor.r * 0.78) })
              pe.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.78), NumberSequenceKeypoint.new(0.16, 0.59), NumberSequenceKeypoint.new(1, 1) })
              pe.LightInfluence = 1
              pe.Parent = part
              W = { part = part, pe = pe }
              v[key] = W
            end
            if W then
              local water = h < 0.4
              if W.water ~= water then
                W.water = water
                W.pe.Color = ColorSequence.new(water and Color3.fromRGB(222, 233, 237) or Color3.fromRGB(170, 150, 118))
                W.pe.Lifetime = water and NumberRange.new(0.35, 0.94) or NumberRange.new(0.82, 1.85)
                W.pe.Acceleration = V(0, water and -12 or 2, 0)
              end
              local drift = v.cf.RightVector * (c.rol or 0) + v.cf.LookVector * (c.pit or 0)
              W.part.CFrame = CF(center.X - drift.X * altitude * 0.09, gy + 0.56, center.Z - drift.Z * altitude * 0.09)
              local level = math.floor(k * 16 + 0.5)
              if W.level ~= level then
                W.level = level
                W.pe.Speed = NumberRange.new(12 + level * 0.69, 20 + level * 1.56)
              end
              local rate = (k > 0.025) and (6 + 85 * k) * math.clamp(G.perfK or 1, 0.4, 1) * (tandem and 0.66 or 1) or 0
              if math.abs(W.pe.Rate - rate) > 1 or (rate == 0) ~= (W.pe.Rate == 0) then W.pe.Rate = rate end
              if W.pe.Enabled ~= (rate > 0) then W.pe.Enabled = rate > 0 end
            end
          elseif W and W.pe.Enabled then
            W.pe.Enabled, W.pe.Rate = false, 0
          end
          if wi == 1 then v.washK = k else v.washRearK = k end   -- 测试用
        end
      end
    end,
  }

  ---------------------------------------------------------------- 平显

  local ui = G.ui
  local gui = Instance.new("ScreenGui")
  gui.Name = "Fly"
  gui.ResetOnSpawn = false
  gui.IgnoreGuiInset = true
  gui.DisplayOrder = 5
  gui.Parent = me:WaitForChild("PlayerGui")
  local HUD = RGB(118, 240, 140)   -- 绿色全息（用户 11-19：飞机操作界面照 MWT 改，跟开坦克的界面一套颜色，那时是青色；用户 11-21：蓝色全部改成绿色）
  local function hud(text, size, pos, ts, anchor, align)
    local l = ui.label(gui, text, size, pos, ts or 16, HUD, Enum.Font.RobotoMono, anchor, align)
    l.TextStrokeTransparency = 0.5
    l.TextStrokeColor3 = RGB(0, 24, 10)
    l.Visible = false
    return l
  end
  -- 原来的 DCS 式平显（速度 / 高度框、航向、大圈、右侧武器栏、下面的信息栏、G / α / M、速度矢量、机头十字）收进这个框：
  --   用户 11-19 要开飞机的界面照 MWT 的截图改（AirHud.lua：右上机型和全息侧影、准星两边高度 / 速度、六边形武器键……），
  --   只有遥控无人机（画面在战术平板里，四边是平板的外壳）还用原来这一套
  local dcs = ui.frame(gui, UDim2.fromScale(1, 1), nil, RGB(0, 0, 0), 1)
  dcs.Name = "DcsHud"
  dcs.Visible = false
  local panel = ui.frame(gui, UDim2.fromOffset(460, 86), UDim2.new(0.5, 0, 1, -24), RGB(12, 16, 20), 0.35, Vector2.new(0.5, 1))   -- 操作说明在屏幕最下面一行（UI.lua，st.help）
  panel.Visible = false
  local aName = ui.label(panel, "", UDim2.new(1, -20, 0, 20), UDim2.fromOffset(10, 6), 16, Color3.new(1, 1, 1), Enum.Font.Roboto, nil, Enum.TextXAlignment.Left)
  local hpBg = ui.frame(panel, UDim2.new(1, -20, 0, 8), UDim2.fromOffset(10, 30), RGB(0, 0, 0), 0.4)
  local hpBar = ui.frame(hpBg, UDim2.fromScale(1, 1), nil, RGB(90, 210, 110), 0)
  local aInfo = ui.label(panel, "", UDim2.new(1, -20, 0, 18), UDim2.fromOffset(10, 44), 14, Color3.new(1, 1, 1), Enum.Font.Roboto, nil, Enum.TextXAlignment.Left)
  local aWpn = ui.label(panel, "", UDim2.new(1, -20, 0, 18), UDim2.fromOffset(10, 62), 14, RGB(255, 220, 120), Enum.Font.Roboto, nil, Enum.TextXAlignment.Left)
  ui.flatPanel(panel, { hp = hpBg, name = aName })   -- 跟新界面一个样子（UI.lua）
  local bore = hud("+", UDim2.fromOffset(40, 40), UDim2.fromScale(0.5, 0.5), 34, Vector2.new(0.5, 0.5))   -- 机头指向
  local aimRing = hud("◯", UDim2.fromOffset(36, 36), UDim2.fromScale(0.5, 0.5), 30, Vector2.new(0.5, 0.5))   -- 鼠标想去的方向
  aimRing.TextColor3 = Color3.new(1, 1, 1)
  local lockBox = ui.frame(gui, UDim2.fromOffset(46, 46), UDim2.new(), HUD, 1, Vector2.new(0.5, 0.5))
  lockBox.Visible = false
  local lockStroke = ui.stroke(lockBox, HUD, 2, 0)
  local lockText = hud("", UDim2.fromOffset(160, 18), UDim2.new(), 14, Vector2.new(0.5, 0))
  local pipper = hud("◎", UDim2.fromOffset(30, 30), UDim2.new(), 26, Vector2.new(0.5, 0.5))   -- 炸弹落点
  pipper.TextColor3 = RGB(255, 200, 80)
  local spdText = hud("", UDim2.fromOffset(140, 26), UDim2.new(0.5, -230, 0.5, 0), 20, Vector2.new(1, 0.5), Enum.TextXAlignment.Right)
  local altText = hud("", UDim2.fromOffset(140, 26), UDim2.new(0.5, 230, 0.5, 0), 20, Vector2.new(0, 0.5), Enum.TextXAlignment.Left)
  local thrText = hud("", UDim2.fromOffset(140, 18), UDim2.new(0.5, -230, 0.5, 26), 14, Vector2.new(1, 0.5), Enum.TextXAlignment.Right)
  local vsText = hud("", UDim2.fromOffset(140, 18), UDim2.new(0.5, 230, 0.5, 26), 14, Vector2.new(0, 0.5), Enum.TextXAlignment.Left)
  local fuelText = hud("", UDim2.fromOffset(200, 18), UDim2.new(0.5, -230, 0.5, 46), 14, Vector2.new(1, 0.5), Enum.TextXAlignment.Right)   -- 油量、按现在的油门还能飞多久
  local warnText = hud("", UDim2.fromOffset(520, 34), UDim2.new(0.5, 0, 0.5, -130), 26, Vector2.new(0.5, 0.5))
  warnText.TextColor3 = RGB(255, 80, 70)
  local landMark = hud("◇", UDim2.fromOffset(34, 34), UDim2.new(), 30, Vector2.new(0.5, 0.5))   -- 降落点
  landMark.TextColor3 = RGB(120, 236, 150)

  ---------------------------------------------------------------- 平显的俯仰梯、速度矢量、过载 / 迎角 / 马赫（用户：飞机飞行参考 DCS）
  -- 固定翼才有：俯仰梯每 5° 一档（正的实线、端头往下，负的虚线、端头往上；地平线一根长的），按真实的方向投到屏幕上（跟着天地转、跟着机头偏）；
  --   速度矢量（航迹）一个带两翼一尾的小圈；左边 G 过载、α 迎角、M 马赫；过载太大眼前发灰（灰视）、负过载发红（红视）
  local ladderPool = {}
  local function ladderLine()
    local holder = ui.frame(gui, UDim2.fromOffset(10, 10), UDim2.new(), HUD, 1, Vector2.new(0.5, 0.5))
    holder.Name = "PitchLadder"
    holder.Visible = false
    local segs = {}
    for i = 1, 4 do   -- 左右各两段（负的画成虚线：每边两段中间留空；正的两段连成一段）
      segs[i] = ui.frame(holder, UDim2.fromOffset(10, 2), UDim2.new(), HUD, 0.15, Vector2.new(0.5, 0.5))
    end
    local ticks = { ui.frame(holder, UDim2.fromOffset(2, 9), UDim2.new(), HUD, 0.15, Vector2.new(0.5, 0)), ui.frame(holder, UDim2.fromOffset(2, 9), UDim2.new(), HUD, 0.15, Vector2.new(0.5, 0)) }
    local labs = { ui.label(holder, "", UDim2.fromOffset(30, 14), UDim2.new(), 12, HUD, Enum.Font.RobotoMono, Vector2.new(0.5, 0.5)), ui.label(holder, "", UDim2.fromOffset(30, 14), UDim2.new(), 12, HUD, Enum.Font.RobotoMono, Vector2.new(0.5, 0.5)) }
    for _, l in ipairs(labs) do l.TextStrokeTransparency, l.TextStrokeColor3 = 0.5, RGB(0, 24, 10) end
    return { f = holder, segs = segs, ticks = ticks, labs = labs }
  end
  for i = 1, 11 do ladderPool[i] = ladderLine() end
  local fpm = ui.frame(gui, UDim2.fromOffset(16, 16), UDim2.new(), HUD, 1, Vector2.new(0.5, 0.5))
  fpm.Name = "FlightPathMarker"
  fpm.Visible = false
  do
    ui.stroke(fpm, HUD, 1.6, 0.05)
    ui.round(fpm, 8)
    ui.frame(fpm, UDim2.fromOffset(14, 2), UDim2.new(0, -14, 0.5, 0), HUD, 0.05, Vector2.new(0, 0.5))
    ui.frame(fpm, UDim2.fromOffset(14, 2), UDim2.new(1, 0, 0.5, 0), HUD, 0.05, Vector2.new(0, 0.5))
    ui.frame(fpm, UDim2.fromOffset(2, 8), UDim2.new(0.5, 0, 0, -8), HUD, 0.05, Vector2.new(0.5, 0))
  end
  local gText = hud("", UDim2.fromOffset(120, 18), UDim2.new(0.5, -230, 0.5, 70), 15, Vector2.new(1, 0.5), Enum.TextXAlignment.Right)
  local aText = hud("", UDim2.fromOffset(120, 18), UDim2.new(0.5, -230, 0.5, 90), 15, Vector2.new(1, 0.5), Enum.TextXAlignment.Right)
  local mText = hud("", UDim2.fromOffset(120, 18), UDim2.new(0.5, -230, 0.5, 110), 15, Vector2.new(1, 0.5), Enum.TextXAlignment.Right)
  gText.Name, aText.Name, mText.Name = "GLoad", "AoA", "Mach"
  -- 灰视 / 红视：四边往里压的渐变 + 整屏一层（过载撑久了越来越重，松杆一两秒缓过来）
  local gGui = Instance.new("ScreenGui")
  gGui.Name = "GEffect"
  gGui.IgnoreGuiInset = true
  gGui.ResetOnSpawn = false
  gGui.DisplayOrder = 6   -- 盖在平显上面：灰视、红视连平显一起看不清（跟真的一样）
  gGui.Parent = me:WaitForChild("PlayerGui")
  local gVig = {}
  for _, e in ipairs({ { Vector2.new(0, 0), UDim2.new(1, 0, 0.42, 0), 90 }, { Vector2.new(0, 1), UDim2.new(1, 0, 0.42, 0), -90 },
    { Vector2.new(0, 0), UDim2.new(0.34, 0, 1, 0), 0 }, { Vector2.new(1, 0), UDim2.new(0.34, 0, 1, 0), 180 } }) do
    local f = ui.frame(gGui, e[2], UDim2.fromScale(e[1].X, e[1].Y), RGB(0, 0, 0), 0, e[1])
    local gr = Instance.new("UIGradient")
    gr.Rotation = e[3]
    gr.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0), NumberSequenceKeypoint.new(1, 1) })
    gr.Parent = f
    f.Visible = false
    table.insert(gVig, f)
  end
  local gFill = ui.frame(gGui, UDim2.fromScale(1, 1), nil, RGB(0, 0, 0), 1)
  gFill.Name = "GFill"
  local gCC = Instance.new("ColorCorrectionEffect")
  gCC.Name = "GLocCC"
  gCC.Enabled = false
  gCC.Parent = game:GetService("Lighting")
  local gStress = 0   -- 过载累积（正：灰视，负：红视）
  local landText = hud("", UDim2.fromOffset(260, 18), UDim2.new(), 14, Vector2.new(0.5, 0))
  landText.TextColor3 = RGB(120, 236, 150)
  -- 落地补给的状态（服务器的 Rest 属性）：停稳倒计时 / 维修中 / 可以起飞 / 这里不能补给
  local restText = hud("", UDim2.fromOffset(560, 26), UDim2.new(0.5, 0, 0.5, -96), 20, Vector2.new(0.5, 0.5))
  restText.Name = "RestText"
  -- 用户发的截图那样：速度、高度各在一个绿框里（左、右），顶上航向；中间一个大圈（选中武器能锁的范围：导弹导引头的离轴角、
  --   航炮 / 火箭 / 炸弹的瞄准圈），圈底下写着武器和射程
  local function box(w, h, pos, anchor)
    local f = ui.frame(gui, UDim2.fromOffset(w, h), pos, RGB(0, 22, 8), 0.72, anchor)
    ui.stroke(f, HUD, 2, 0.1)
    f.Visible = false
    return f
  end
  local spdBox = box(120, 46, UDim2.new(0.5, -300, 0.5, 0), Vector2.new(1, 0.5))
  local altBox = box(120, 46, UDim2.new(0.5, 300, 0.5, 0), Vector2.new(0, 0.5))
  local hdgBox = box(74, 30, UDim2.new(0.5, 0, 0, 104), Vector2.new(0.5, 0.5))
  spdBox.Name, altBox.Name, hdgBox.Name = "SpdBox", "AltBox", "HdgBox"
  for _, it in ipairs({ { spdText, spdBox }, { altText, altBox } }) do
    local l = it[1]
    l.Parent, l.Size, l.Position, l.AnchorPoint = it[2], UDim2.new(1, -8, 1, 0), UDim2.fromScale(0.5, 0.5), Vector2.new(0.5, 0.5)
    l.TextSize, l.TextXAlignment, l.Visible = 30, Enum.TextXAlignment.Center, true
  end
  local hdgText = ui.label(hdgBox, "", UDim2.fromScale(1, 1), nil, 18, HUD, Enum.Font.RobotoMono)
  local spdCap = hud(T("hud.spd"), UDim2.fromOffset(120, 16), UDim2.new(0.5, -420, 0.5, -34), 13, Vector2.new(0, 0.5), Enum.TextXAlignment.Left)
  local altCap = hud(T("hud.alt"), UDim2.fromOffset(120, 16), UDim2.new(0.5, 300, 0.5, -34), 13, Vector2.new(0, 0.5), Enum.TextXAlignment.Left)
  thrText.Position, vsText.Position, fuelText.Position = UDim2.new(0.5, -300, 0.5, 36), UDim2.new(0.5, 300, 0.5, 36), UDim2.new(0.5, -300, 0.5, 56)
  thrText.AnchorPoint, vsText.AnchorPoint, fuelText.AnchorPoint = Vector2.new(1, 0), Vector2.new(0, 0), Vector2.new(1, 0)
  local ring = ui.frame(gui, UDim2.fromOffset(300, 300), UDim2.fromScale(0.5, 0.5), HUD, 1, Vector2.new(0.5, 0.5))
  ring.Name = "HudRing"
  ui.round(ring, 2000)
  ui.stroke(ring, HUD, 1.5, 0.55)   -- 细、淡（用户：这个圈太小了挡视野——放大到画面边上，线也别抢眼）
  ring.Visible = false
  for _, a in ipairs({ { 0.5, 0, 2, 12 }, { 0.5, 1, 2, 12 }, { 0, 0.5, 12, 2 }, { 1, 0.5, 12, 2 } }) do   -- 上下左右四个刻度
    ui.frame(ring, UDim2.fromOffset(a[3], a[4]), UDim2.fromScale(a[1], a[2]), HUD, 0.45, Vector2.new(0.5, 0.5))
  end
  local ringText = hud("", UDim2.fromOffset(240, 18), UDim2.new(), 14, Vector2.new(0.5, 0))
  ringText.Name = "RingText"

  -- 右侧竖排武器栏（用户：导弹什么的在侧面显示，按几切换到什么导弹，带导弹的图标和剩余数量）：
  --   每行 [按键] 图标 名字 ×剩几发，选中的那行亮；打光了变灰；最下面一行热诱弹（X）
  local wList = ui.frame(gui, UDim2.fromOffset(260, 10), UDim2.new(1, -18, 0.5, 0), RGB(0, 0, 0), 1, Vector2.new(1, 0.5))
  wList.Name = "WeaponList"
  wList.Visible = false
  local wRows = {}
  -- 弹的图标：几块小方块拼的（空空弹细长带弹翼、空地弹粗、火箭巢、炸弹、航炮一排炮弹、热诱弹三颗亮点）
  local function drawIcon(ic, it)
    local kind = it.flare and "flare" or (it.w and it.w.kind) or "gun"
    local function r(x, y, sw, sh, rot, rr)
      local f = ui.frame(ic, UDim2.fromOffset(sw, sh), UDim2.fromOffset(x, y), HUD, 0, Vector2.new(0.5, 0.5))
      if rot then f.Rotation = rot end
      if rr then ui.round(f, rr) end
      return f
    end
    if kind == "aam" then
      r(30, 10, 44, 3) r(53, 10, 6, 3, nil, 2)
      r(12, 6, 8, 2, -35) r(12, 14, 8, 2, 35)
      r(31, 7, 6, 2, -30) r(31, 13, 6, 2, 30)
    elseif kind == "agm" then
      r(30, 10, 40, 6) r(51, 10, 6, 6, nil, 3)
      r(12, 5, 9, 3, -40) r(12, 15, 9, 3, 40)
    elseif kind == "rkt" then
      local pod = r(28, 10, 36, 16, nil, 5)
      pod.BackgroundTransparency = 0.55
      for k = -1, 1 do r(43, 10 + k * 4, 3, 3, nil, 2) end
    elseif kind == "bomb" then
      r(30, 10, 30, 9, nil, 5) r(13, 6, 7, 2, -30) r(13, 14, 7, 2, 30)
    elseif kind == "flare" then
      for k = 0, 2 do
        local d = r(16 + k * 14, 10 + ((k == 1) and -3 or 3), 6, 6, nil, 3)
        d.BackgroundColor3 = RGB(255, 232, 150)
      end
    else
      for k = 0, 3 do r(12 + k * 12, 10, 9, 4, nil, 2) end
    end
  end

  -- 光电吊舱的画面（P 键）。用户 11-28「吊舱ui和战雷对其」：照战雷的瞄准吊舱画面重排（原来照 F-16 多功能显示器的 TGP 页：中间 4:3 的框、
  --   四边一圈 A-G / NARO / OVRD / SWAP / HSD 之类的按键字）——
  --   · 整屏就是吊舱的画面，四边一圈渐暗（镜头的暗角）；贯穿全屏的细十字，正中留空、空口两头各一小横，正中一个小点
  --   · 跟踪：看着车、船、飞机套 POINT 方框（按它在画面里多大），没跟踪是正中一个小 AREA 框，框下面写跟踪方式
  --   · 左上：模式（CCD / WHOT / BHOT）大字，下面倍率和视场角、对地 / 对空，再下面指北箭头和视线方位（右上留给小地图）
  --   · 下面正中：目标距离（公里）、激光编码；它左边：吊舱转角框（横着是方位、竖着是俯仰，亮点是吊舱看着的方向，上沿中间的刻度是机头）
  --     和俯视的小飞机（飞机往哪飞，相对吊舱看的方向）；右下：高度（米）、弹着时间（左下留给小队名单）
  --   · 右边一栏（小地图下面）：投放方式 · 武器、TTI 大字和进度条、投放状态、一句提示、按键说明
  local MFD = RGB(232, 234, 230)
  local MFD_DIM = RGB(150, 154, 150)
  local MOB = G.mobile == true
  local eoGui = ui.frame(gui, UDim2.fromScale(1, 1), nil, RGB(0, 0, 0), 1)
  eoGui.Name = "EoView"
  eoGui.Visible = false
  eoGui.ZIndex = 10   -- 盖住平显（速度、高度框等）
  local TG = {}
  local disp = ui.frame(eoGui, UDim2.fromScale(1, 1), UDim2.fromScale(0.5, 0.5), RGB(0, 0, 0), 1, Vector2.new(0.5, 0.5))
  disp.Name = "TgpDisplay"
  disp.ZIndex = 10
  do   -- 暗角：四边一圈渐暗
    for _, e in ipairs({ { UDim2.new(1, 0, 0.16, 0), UDim2.fromScale(0, 0), 90 }, { UDim2.new(1, 0, 0.16, 0), UDim2.fromScale(0, 0.84), 270 },
      { UDim2.new(0.12, 0, 1, 0), UDim2.fromScale(0, 0), 0 }, { UDim2.new(0.12, 0, 1, 0), UDim2.fromScale(0.88, 0), 180 } }) do
      local f = ui.frame(disp, e[1], e[2], RGB(0, 0, 0), 0)
      f.Name = "Vignette"
      f.ZIndex = 10
      local g = Instance.new("UIGradient")
      g.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.25), NumberSequenceKeypoint.new(1, 1) })
      g.Rotation = e[3]
      g.Parent = f
    end
  end
  local function mfd(text, pos, anchor, size, col, align)
    local l = ui.label(disp, text, UDim2.fromOffset(170, (size or 16) + 4), pos, size or (MOB and 12 or 16), col or MFD, Enum.Font.RobotoMono, anchor or Vector2.new(0.5, 0.5), align)
    l.TextStrokeTransparency, l.TextStrokeColor3 = 0.55, RGB(0, 0, 0)
    l.ZIndex = 12
    return l
  end
  local TS = MOB and 12 or 16
  local L0, T0 = MOB and 18 or 34, MOB and 14 or 28   -- 左右、上下的边距
  local LEFT, RIGHT = Enum.TextXAlignment.Left, Enum.TextXAlignment.Right
  -- 左上：模式大字、倍率、视场角、对地 / 对空
  local eoMode = mfd("CCD", UDim2.fromOffset(L0, T0), Vector2.new(0, 0), TS + 8, nil, LEFT)
  TG.zoom = mfd("1.0x", UDim2.fromOffset(L0, T0 + TS + 14), Vector2.new(0, 0), TS + 2, nil, LEFT)
  TG.fov = mfd("", UDim2.fromOffset(L0 + (MOB and 52 or 72), T0 + TS + 16), Vector2.new(0, 0), TS - 2, MFD_DIM, LEFT)
  TG.ag = mfd("A-G", UDim2.fromOffset(L0, T0 + 2 * TS + 22), Vector2.new(0, 0), TS - 2, MFD_DIM, LEFT)
  -- 左上那一组的下面：指北箭头、视线方位
  local NY = T0 + 3 * TS + 42
  TG.northN = mfd("N", UDim2.fromOffset(L0 + 6, NY), nil, TS - 2)
  TG.north = ui.label(disp, "➤", UDim2.fromOffset(30, 30), UDim2.fromOffset(L0 + 30, NY), MOB and 18 or 22, MFD, Enum.Font.Roboto, Vector2.new(0.5, 0.5))
  TG.north.ZIndex = 12
  TG.brg = mfd("BRG 000", UDim2.fromOffset(L0 + 52, NY), Vector2.new(0, 0.5), TS - 2, MFD_DIM, LEFT)
  TG.brg.Name = "EoBearing"
  -- 细十字：横竖贯穿，中间留空；空口两头各一小横；正中一个小点
  local GAP = MOB and 22 or 34
  for _, c in ipairs({ { UDim2.new(0, 1, 0.5, -GAP), UDim2.fromScale(0.5, 0), Vector2.new(0.5, 0) }, { UDim2.new(0, 1, 0.5, -GAP), UDim2.fromScale(0.5, 1), Vector2.new(0.5, 1) },
    { UDim2.new(0.5, -GAP, 0, 1), UDim2.fromScale(0, 0.5), Vector2.new(0, 0.5) }, { UDim2.new(0.5, -GAP, 0, 1), UDim2.fromScale(1, 0.5), Vector2.new(1, 0.5) } }) do
    local l = ui.frame(disp, c[1], c[2], MFD, 0.35, c[3])
    l.Name = "Cross"
    l.ZIndex = 11
  end
  local TICK = MOB and 5 or 8
  for _, c in ipairs({ { 0, -GAP }, { 0, GAP }, { -GAP, 0 }, { GAP, 0 } }) do
    local horiz = c[1] == 0
    local f = ui.frame(disp, horiz and UDim2.fromOffset(TICK * 2, 1) or UDim2.fromOffset(1, TICK * 2), UDim2.new(0.5, c[1], 0.5, c[2]), MFD, 0.2, Vector2.new(0.5, 0.5))
    f.Name = "CrossTick"
    f.ZIndex = 11
  end
  local cdot = ui.frame(disp, UDim2.fromOffset(3, 3), UDim2.fromScale(0.5, 0.5), MFD, 0.1, Vector2.new(0.5, 0.5))
  cdot.Name = "CrossDot"
  cdot.ZIndex = 11
  -- 跟踪框（POINT）/ 区域跟踪的小框（AREA）、跟踪方式字
  TG.box = ui.frame(disp, UDim2.fromOffset(52, 52), UDim2.fromScale(0.5, 0.5), RGB(0, 0, 0), 1, Vector2.new(0.5, 0.5))
  TG.box.Name = "TrackBox"
  TG.box.ZIndex = 12
  TG.boxStroke = ui.stroke(TG.box, MFD, 1.5, 0)
  TG.track = mfd("AREA", UDim2.new(0.5, 0, 0.5, MOB and 52 or 78), nil, TS - 2, MFD_DIM)
  TG.track.Name = "TrackMode"
  -- 吊舱瞄准的警告（转不过去 GIMBAL、被挡住 MASK、太远 RANGE）：十字上面，橙色闪
  TG.warn = mfd("", UDim2.new(0.5, 0, 0.5, -(MOB and 56 or 84)), nil, TS + 2, RGB(255, 176, 64))
  TG.warn.Name = "TgpWarn"
  -- 下面正中：目标距离（公里）、激光编码
  TG.rng = mfd("D --", UDim2.new(0.5, 0, 1, -(MOB and 46 or 72)), nil, TS + 6)
  TG.laser = mfd("LSR 1688", UDim2.new(0.5, 0, 1, -(MOB and 26 or 44)), nil, TS - 2, MFD_DIM)
  -- 下面正中偏左：吊舱转角框（横着方位 −180°～180°，竖着俯仰 +20°～−90°）
  local GW, GH = MOB and 84 or 120, MOB and 44 or 62
  local EL_TOP, EL_BOT = 20, -90
  local GX = MOB and -250 or -360   -- 框的左边离屏幕中线
  do
    local gb = ui.frame(disp, UDim2.fromOffset(GW, GH), UDim2.new(0.5, GX, 1, -(MOB and 30 or 46)), RGB(0, 0, 0), 0.6, Vector2.new(0, 1))
    gb.Name = "EoGimbal"
    gb.ZIndex = 11
    ui.stroke(gb, MFD, 1, 0.35)
    local nose = ui.frame(gb, UDim2.fromOffset(1, 7), UDim2.new(0.5, 0, 0, 0), MFD, 0.15, Vector2.new(0.5, 0))
    nose.ZIndex = 12
    local hz = ui.frame(gb, UDim2.new(1, 0, 0, 1), UDim2.new(0, 0, EL_TOP / (EL_TOP - EL_BOT), 0), MFD, 0.7)
    hz.ZIndex = 12
    TG.gimDot = ui.frame(gb, UDim2.fromOffset(6, 6), UDim2.fromScale(0.5, 0.5), MFD, 0, Vector2.new(0.5, 0.5))
    TG.gimDot.Name = "Dot"
    TG.gimDot.ZIndex = 13
    TG.gimTxt = mfd("", UDim2.new(0.5, GX, 1, -(MOB and 30 or 46) - GH - 4), Vector2.new(0, 1), TS - 4, MFD_DIM, LEFT)
  end
  -- 飞机航向（用户 11-22：「那个飞机图标……用来在电子吊舱的时候知道飞机航向嘛」）：转角框右边一个俯视的小飞机，
  --   机头朝哪 = 飞机往哪飞（相对吊舱现在看的方向：朝上就是吊舱顺着机头看），下面一行写航向度数
  do
    local hb = ui.frame(disp, UDim2.fromOffset(56, 56), UDim2.new(0.5, GX + GW + 44, 1, -(MOB and 52 or 74)), RGB(0, 0, 0), 1, Vector2.new(0.5, 0.5))
    hb.Name = "EoHeading"
    hb.ZIndex = 12
    local ring = ui.frame(hb, UDim2.fromScale(1, 1), UDim2.fromScale(0.5, 0.5), RGB(0, 0, 0), 1, Vector2.new(0.5, 0.5))
    ring.ZIndex = 12
    local rc = Instance.new("UICorner")
    rc.CornerRadius = UDim.new(0.5, 0)
    rc.Parent = ring
    ui.stroke(ring, MFD, 1.5, 0.35)
    local plane = ui.frame(hb, UDim2.fromOffset(40, 40), UDim2.fromScale(0.5, 0.5), RGB(0, 0, 0), 1, Vector2.new(0.5, 0.5))
    plane.Name = "Plane"
    plane.ZIndex = 13
    local function bar(w, h, x, y)   -- 机身、机翼、平尾：几条亮线拼成俯视的飞机
      local f = ui.frame(plane, UDim2.fromOffset(w, h), UDim2.new(0.5, x, 0.5, y), MFD, 0, Vector2.new(0.5, 0.5))
      f.ZIndex = 13
      return f
    end
    bar(4, 34, 0, 0)        -- 机身
    bar(30, 4, 0, -2)       -- 机翼
    bar(14, 3, 0, 13)       -- 平尾
    bar(6, 6, 0, -16)       -- 机头
    TG.plane = plane
    TG.hdg = mfd("000", UDim2.new(0.5, GX + GW + 44, 1, -(MOB and 18 or 32)), nil, TS - 2)
  end
  -- 右下：高度（米）、弹着时间
  TG.alt = mfd("", UDim2.new(1, -L0, 1, -(MOB and 46 or 72)), Vector2.new(1, 0.5), TS + 2, nil, RIGHT)
  TG.tti = mfd("", UDim2.new(1, -L0, 1, -(MOB and 26 or 44)), Vector2.new(1, 0.5), TS + 2, nil, RIGHT)
  -- 右边一栏
  local side = ui.frame(disp, UDim2.fromOffset(MOB and 170 or 236, 300), UDim2.new(1, -L0, 0.38, 0), RGB(0, 0, 0), 1, Vector2.new(1, 0))
  side.Name = "TgpSide"
  side.ZIndex = 12
  local function sl(text, y, size, col, font)
    local l = ui.label(side, text, UDim2.new(1, 0, 0, (size or 12) + 4), UDim2.fromOffset(0, y), size or 12, col or MFD, font or Enum.Font.RobotoMono, nil, RIGHT)
    l.ZIndex = 12
    l.TextWrapped = true
    l.TextStrokeTransparency, l.TextStrokeColor3 = 0.6, RGB(0, 0, 0)
    return l
  end
  TG.rel = sl("", 0, MOB and 10 or 12, MFD_DIM)
  local ttiCap = ui.label(side, "TTI", UDim2.fromOffset(30, 14), UDim2.new(1, -(MOB and 112 or 150), 0, MOB and 36 or 52), MOB and 10 or 11, MFD_DIM, Enum.Font.RobotoMono, nil, LEFT)
  ttiCap.ZIndex = 12
  TG.ttiBig = ui.label(side, "-:--", UDim2.fromOffset(MOB and 80 or 112, 34), UDim2.new(1, 0, 0, MOB and 22 or 34), MOB and 22 or 32, MFD, Enum.Font.RobotoMono, Vector2.new(1, 0), RIGHT)
  TG.ttiBig.ZIndex = 12
  local barBg = ui.frame(side, UDim2.new(0.7, 0, 0, 3), UDim2.new(1, 0, 0, MOB and 58 or 76), RGB(70, 72, 70), 0, Vector2.new(1, 0))
  barBg.ZIndex = 12
  TG.bar = ui.frame(barBg, UDim2.fromScale(0, 1), nil, MFD, 0)
  TG.bar.ZIndex = 13
  local y0 = MOB and 68 or 94
  TG.away = sl("", y0, MOB and 10 or 11, MFD)
  TG.arm = sl("", y0 + (MOB and 15 or 20), MOB and 10 or 11, RGB(236, 200, 120))
  TG.lst = sl("", y0 + (MOB and 30 or 40), MOB and 10 or 11, MFD)
  TG.say = sl("", y0 + (MOB and 50 or 70), MOB and 12 or 15, MFD, Enum.Font.Roboto)
  TG.say.Size = UDim2.new(1, 0, 0, MOB and 40 or 56)
  local eoHint = sl("", y0 + (MOB and 96 or 140), MOB and 9 or 10, MFD_DIM)
  eoHint.Size = UDim2.new(1, 0, 0, 90)
  eoHint.TextYAlignment = Enum.TextYAlignment.Top
  local eoInfo = TG.rng
  eoMode.Name, eoInfo.Name, eoHint.Name = "EoMode", "EoInfo", "EoHint"
  -- 吊舱画面照战雷的样子（12-02 用户「吊舱在白天看东西发白 给我改成这个ui」，给了战雷吊舱画面的截图）：绿色细线——
  --   上面一条航向带（每 5° 一个数、2.5° 一个短刻度、正中一个小尖），正中大十字（外面四段长线、里面一个小十字带小方框、四个斜刻度），
  --   十字下面一行看着的那一点有多远（米），下面两个折角；左边一列节流阀、速度、高度、热焰弹、干扰箔（白字）。
  --   原来那套 MFD 的字（模式、倍率、视场、指北、转角框、小飞机、右边一栏、按键说明）、暗角收起来；跟踪框、警告照旧——只换样子，吊舱的功能不动
  -- 12-06 夜（用户「直接把吊舱一比一还原」）：几何、颜色照战雷官方的截图 / 视频量（屏高 H 的比例，以屏幕中心为原点）——
  --   F-15E 狙击手吊舱（官方开发日志「Aiming Points」视频 1920×1080）、LANTIRN（官方维基文章的 3440×1440 原图）、J-10C、卡-52 炮手镜：
  --   外十字 0.1302～0.2316 H；内十字 0.0135～0.0608 H，内端一道短横（T 形，长 0.0076 H）；没稳定时正中一个实心小方点（0.0055 H）；
  --   稳定 / 跟踪时四个 L 角（臂 0.0049 H；跟车按车在画面里多大，地面点 ±0.0134 H）；
  --   四道斜刻度（±33.7°、0.050～0.084 H）和十字下方的距离（整数米，0.0913 H 起）只在开着激光（测距）时出现：白色，
  --   自己的激光弹正照着往下飞时红色；
  --   航向带：每 5° 一个数（0 / 90 / 180 / 270 写 N / E / S / W）、2.5° 一个短刻度，刻度底对齐在离屏幕顶 0.1861 H（长 0.0194 H、短 0.0108 H），
  --   0.01472 H 一度，窗口 ±0.194 H（数字到边上截掉一半），下面一个空心「^」（顶在 0.191 H）；
  --   下面的转角框：±0.1392 H、0.2608～0.4003 H，横臂 0.0569 H、竖臂 0.0292 H，框里一个中间空着的「+」（0.0194 H，空 0.0063 H）＝吊舱视线在转角范围里的位置；
  --   左边一列：节流阀 / 表速 / 速度，空一点，挂着的武器（选着的那一行前面 >），- 热焰弹 / - 干扰箔；
  --   颜色：符号纯绿 (0, 255, 10)（战雷设置里「飞机平显颜色」的默认），参数灰白 (230, 230, 230)；线宽 0.0015 H，不描边、不发光；
  --   （12-14 起主瞄准线——大十字、小方点、稳定的 L 角、距离——改白色带半透明黑边，见下面 W.aim）
  --   字：等宽，大写字母高 0.0132 H。没有模式、倍率、视场的字（战雷画面上没有）
  do
    local GRN = RGB(0, 255, 10)
    local PARAM = RGB(230, 230, 230)
    local WHT = RGB(255, 255, 255)
    local W = { lines = {}, ticks = {}, labs = {}, th = 2, GRN = GRN, PARAM = PARAM, WHT = WHT, RED = RGB(251, 37, 4) }
    TG.wt = W
    W.layer = ui.frame(disp, UDim2.fromScale(1, 1), nil, RGB(0, 0, 0), 1)
    W.layer.Name = "WtPod"
    W.layer.ZIndex = 11
    W.ln = function(name, col)
      local f = ui.frame(W.layer, UDim2.fromOffset(2, 2), nil, col or GRN, 0, Vector2.new(0.5, 0.5))
      f.Name, f.ZIndex, f.BorderSizePixel = name, 12, 0
      return f
    end
    -- 摆一道线：中点 (x, y)、长 len、方向 rot（度）；th 粗细
    W.put = function(f, x, y, len, rot, th)
      th = th or W.th
      f.Size, f.Position, f.Rotation = UDim2.fromOffset(len, th), UDim2.fromOffset(x, y), rot or 0
    end
    W.vis = function(f, on) f.Visible = on end
    W.txt = function(name, size, col, ax, align, parent)
      local l = ui.label(parent or W.layer, "", UDim2.fromOffset(260, size + 8), nil, size, col or GRN, Enum.Font.RobotoMono, Vector2.new(ax or 0.5, 0.5), align)
      l.Name, l.ZIndex = name, 12
      l.TextStrokeTransparency = 1
      return l
    end
    -- 12-14 用户「主瞄准线就别搞成绿色了」：主瞄准线（大十字、正中的小方点、稳定的四个 L 角、十字下面的距离）改白色、
    --   描一圈半透明的黑边（白天沙地、红外白热的亮背景上也看得清）；绿色留给目标框（TG.pm）、航向带、下面的转角框
    W.aim = function(f)
      f.BackgroundColor3 = WHT
      ui.stroke(f, RGB(0, 0, 0), 1, 0.55)
      return f
    end
    for i = 1, 4 do W.lines["out" .. i] = W.aim(W.ln("PodCrossOut")) end
    for i = 1, 4 do W.lines["in" .. i] = W.aim(W.ln("PodCrossIn")) end
    for i = 1, 4 do W.lines["cap" .. i] = W.aim(W.ln("PodCrossCap")) end   -- 内十字里端的短横（T 形）
    for i = 1, 4 do W.lines["dg" .. i] = W.ln("PodDiag", WHT) end   -- 斜刻度：开激光时才有，白 / 红
    for i = 1, 8 do W.lines["br" .. i] = W.ln("PodBracket") end   -- 下面转角框的四个角
    for i = 1, 8 do W.lines["gt" .. i] = W.aim(W.ln("PodGate")) end   -- 稳定 / 跟踪的四个 L 角
    for i = 1, 4 do W.lines["los" .. i] = W.ln("PodLos") end   -- 转角框里中间空着的「+」
    for i = 1, 2 do W.lines["car" .. i] = W.ln("PodHdgCaret") end   -- 航向带下面的空心「^」
    W.sq = ui.frame(W.layer, UDim2.fromOffset(6, 6), UDim2.fromScale(0.5, 0.5), GRN, 0, Vector2.new(0.5, 0.5))   -- 没稳定时正中的实心小方点
    W.sq.Name, W.sq.ZIndex, W.sq.BorderSizePixel = "PodSquare", 12, 0
    W.aim(W.sq)
    W.rng = W.txt("PodRange", MOB and 14 or 20, WHT)
    W.rng.TextStrokeColor3, W.rng.TextStrokeTransparency = RGB(0, 0, 0), 0.55
    -- 导引头圈（选着电视 / 红外成像弹：导引头看着哪；还在找白色，咬住了红色）
    W.seek = ui.frame(W.layer, UDim2.fromOffset(44, 44), nil, RGB(0, 0, 0), 1, Vector2.new(0.5, 0.5))
    W.seek.Name, W.seek.ZIndex, W.seek.Visible = "PodSeeker", 12, false
    do
      local c0 = Instance.new("UICorner")
      c0.CornerRadius = UDim.new(0.5, 0)
      c0.Parent = W.seek
    end
    W.seekStroke = ui.stroke(W.seek, WHT, 1.5, 0)
    -- 航向带：一个截边的框（窗口 ±0.194 H），刻度和数字都放在里面——刻度不转角度（转了角度的零件不会被截）
    W.tape = ui.frame(W.layer, UDim2.fromOffset(10, 10), nil, RGB(0, 0, 0), 1)
    W.tape.Name, W.tape.ZIndex, W.tape.ClipsDescendants = "PodTape", 12, true
    for i = 1, 14 do
      local f = ui.frame(W.tape, UDim2.fromOffset(2, 10), nil, GRN, 0, Vector2.new(0.5, 1))
      f.Name, f.ZIndex, f.BorderSizePixel = "PodHdgTick", 12, 0
      W.ticks[i] = f
    end
    for i = 1, 7 do W.labs[i] = W.txt("PodHdgLabel", MOB and 12 or 20, nil, 0.5, nil, W.tape) end
    -- 文字与图标单独排版，复用已有的显示数据。
    local PodPanel = require(script.Parent:WaitForChild("PodPanel"))
    W.panel = PodPanel.new(G, W.layer, UIS.TouchEnabled)
    W.layoutStrip = PodPanel.strip(W.tape, W.labs)
    W.info, W.stat = W.panel.info, W.panel.stat
    TG.boxStroke.Color = GRN
    -- 收起原来的 MFD 那套
    for _, x in ipairs({ eoMode, TG.zoom, TG.fov, TG.ag, TG.northN, TG.north, TG.brg, TG.track, TG.rng, TG.laser, TG.alt, TG.tti, side, eoHint, TG.gimTxt, TG.hdg }) do
      if x then x.Visible = false end
    end
    for _, c in ipairs(disp:GetChildren()) do
      if c.Name == "Cross" or c.Name == "CrossTick" or c.Name == "CrossDot" or c.Name == "Vignette" or c.Name == "EoGimbal" or c.Name == "EoHeading" then c.Visible = false end
    end
    -- 按屏幕大小摆（屏幕变了才重摆）
    W.layout = function(vs)
      if W.vs == vs then return end
      W.vs = vs
      local H = vs.Y
      local cx, cy = vs.X / 2, vs.Y / 2
      W.cx, W.cy, W.H = cx, cy, H
      local th = math.max(1, H * 0.0015)
      W.th = th
      local function seg(f, x0, y0, x1, y1)
        local dx, dy = x1 - x0, y1 - y0
        W.put(f, (x0 + x1) / 2, (y0 + y1) / 2, math.sqrt(dx * dx + dy * dy), math.deg(math.atan2(dy, dx)), th)
      end
      W.seg = seg
      local L = W.lines
      local o0, o1 = 0.1302 * H, 0.2316 * H
      seg(L.out1, cx, cy - o1, cx, cy - o0)
      seg(L.out2, cx, cy + o0, cx, cy + o1)
      seg(L.out3, cx - o1, cy, cx - o0, cy)
      seg(L.out4, cx + o0, cy, cx + o1, cy)
      local i0, i1, cp = 0.0135 * H, 0.0608 * H, 0.0038 * H
      seg(L.in1, cx, cy - i1, cx, cy - i0)
      seg(L.in2, cx, cy + i0, cx, cy + i1)
      seg(L.in3, cx - i1, cy, cx - i0, cy)
      seg(L.in4, cx + i0, cy, cx + i1, cy)
      seg(L.cap1, cx - cp, cy - i0, cx + cp, cy - i0)
      seg(L.cap2, cx - cp, cy + i0, cx + cp, cy + i0)
      seg(L.cap3, cx - i0, cy - cp, cx - i0, cy + cp)
      seg(L.cap4, cx + i0, cy - cp, cx + i0, cy + cp)
      local ca, sa = math.cos(math.rad(33.7)), math.sin(math.rad(33.7))
      for k, q in ipairs({ { -1, -1 }, { 1, -1 }, { -1, 1 }, { 1, 1 } }) do
        seg(L["dg" .. k], cx + q[1] * ca * 0.05 * H, cy + q[2] * sa * 0.05 * H, cx + q[1] * ca * 0.084 * H, cy + q[2] * sa * 0.084 * H)
      end
      local s0 = math.max(3, H * 0.0055)
      W.sq.Size = UDim2.fromOffset(s0, s0)
      W.sq.Position = UDim2.fromOffset(cx, cy)
      -- 字：大写字母高 0.0132 H（RobotoMono 大写约 0.72 个字号）
      local tsz = math.max(11, math.floor(0.0132 * H / 0.72 + 0.5))
      W.ts = tsz
      W.rng.TextSize = tsz
      W.rng.Position = UDim2.fromOffset(cx, cy + 0.0913 * H + 0.0066 * H)
      -- 下面的转角框
      local bx0, by0, by1, ah, av = 0.1392 * H, cy + 0.2608 * H, cy + 0.4003 * H, 0.0569 * H, 0.0292 * H
      seg(L.br1, cx - bx0, by0, cx - bx0 + ah, by0)
      seg(L.br2, cx - bx0, by0, cx - bx0, by0 + av)
      seg(L.br3, cx + bx0 - ah, by0, cx + bx0, by0)
      seg(L.br4, cx + bx0, by0, cx + bx0, by0 + av)
      seg(L.br5, cx - bx0, by1, cx - bx0 + ah, by1)
      seg(L.br6, cx - bx0, by1 - av, cx - bx0, by1)
      seg(L.br7, cx + bx0 - ah, by1, cx + bx0, by1)
      seg(L.br8, cx + bx0, by1 - av, cx + bx0, by1)
      W.gim = { x0 = cx - bx0, x1 = cx + bx0, y0 = by0, y1 = by1 }
      W.losR0, W.losR1 = 0.00315 * H, 0.0097 * H
      W.gateArm = 0.0049 * H
      -- 航向带
      local half = 0.194 * H
      W.tapeK, W.tapeHalf = 0.01472 * H, half
      W.tapeLong, W.tapeShort = 0.0194 * H, 0.0108 * H
      W.tapeBase, W.tapeLabY = W.layoutStrip(cx, half, H, tsz, W.tapeLong)
      local cw, ch, ct = 0.00625 * H, 0.0118 * H, 0.191 * H
      seg(L.car1, cx - cw, ct + ch, cx, ct)
      seg(L.car2, cx, ct, cx + cw, ct + ch)
      -- 导引头圈：直径 0.041 H
      local sd = math.floor(0.041 * H + 0.5)
      W.seek.Size = UDim2.fromOffset(sd, sd)
      W.seekStroke.Thickness = th
      -- 左边一列：字头列在中心往左 0.4469 H，第一行大写字母顶在中心往上 0.0913 H，行距 0.0208 H，飞行那几行和武器之间多空 0.0118 H；
      --   数值列 +0.0799 H、武器名列 +0.1132 H、热焰弹 / 干扰箔前面的「-」在 −0.0139 H
    end
  end
  -- 光电的画面效果：电视（黑白、对比高一点）、热成像白热 / 黑热（所有实体高亮成白 / 黑）
  local eoCC = Instance.new("ColorCorrectionEffect")
  eoCC.Name = "EoCC"
  eoCC.Enabled = false
  eoCC.Parent = game:GetService("Lighting")
  local eoHl = Instance.new("Highlight")
  eoHl.Name = "EoHeat"
  eoHl.Enabled = false
  eoHl.FillTransparency, eoHl.OutlineTransparency = 0.08, 0.6
  eoHl.DepthMode = Enum.HighlightDepthMode.Occluded
  eoHl.Parent = cam
  -- 一进去是热成像白热（12-02 用户发的几张战雷吊舱截图都是热成像：灰的地面、白的车；「处理敌载具 路面就用灰色吧 这样看得清」）；V：白热 → 黑热 → 电视
  local EO_MODES = { "whot", "bhot", "tv" }

  local HUDS = { bore, aimRing, spdBox, altBox, hdgBox, spdCap, altCap, thrText, vsText, warnText, fuelText, ring, ringText, wList, gText, aText, mText }
  for _, l in ipairs({ panel, bore, spdBox, altBox, hdgBox, spdCap, altCap, thrText, vsText, fuelText, ring, ringText, wList, gText, aText, mText, fpm }) do l.Parent = dcs end

  -- 降落引导：自己这边能落的地方（航母拦阻索区、攻方机场岛、主岛机场——据点 D 在自己手里时），返回 接地点、着陆方向
  local function landSites()
    local out = {}
    local team = me:GetAttribute("Side")
    local function pointMine(id)
      for _, p in ipairs((G.S and G.S.points) or {}) do if p.id == id then return p.owner == team end end
      return false
    end
    local function runway(A)
      for s = -1, 1, 2 do   -- 两头都能落：接地点在跑道头往里 60 格
        local td = V(A.x + s * (A.len / 2 - 60), (A.y or 0), A.z)
        table.insert(out, { p = V(td.X, AD.ground(Map, td.X, td.Z), td.Z), dir = V(-s, 0, 0) })
      end
    end
    local HB = Map.BASES and Map.BASES[team]
    if HB and HB.airfield then   -- 沙海：只落自己主基地的跑道
      runway(HB.airfield)
      return out
    end
    if team == "atk" then
      local base = AD.carrierCF(Map)
      if base and st.d.carrier then
        local Wd = AD.WIRES
        local td = (base * CF(Wd.x, 0, (Wd.z0 + Wd.z1) / 2)).Position
        table.insert(out, { p = td, dir = base:VectorToWorldSpace(V(-math.sin(Wd.a), 0, -math.cos(Wd.a))), deck = true })
      end
      runway(Map.AFIELD2)
      if pointMine("D") then runway(Map.AIRFIELD) end
    elseif pointMine("D") then
      runway(Map.AIRFIELD)
    end
    return out
  end

  ---------------------------------------------------------------- 手机：杆、油门 / 升降、开火、换武器、热诱弹、起落架、下飞机

  -- 解除 / 恢复迎角限制（过失速机动：眼镜蛇、有推力矢量的能翻库尔比特；只在直接操纵时生效）——键盘 T、手机右下「T」
  local function toggleOvr()
    if not st or st.d.kind ~= "jet" or st.uav or not st.fmD then return end
    if st.fmD.fcs == "mech" then
      if G.toast then G.toast(T("air.ovrMech"), "info") end
      return
    end
    st.ovr = not st.ovr
    if G.toast then G.toast(T(st.ovr and (st.fmD.tvc and "air.ovrOnTvc" or "air.ovrOn") or "air.ovrOff"), st.ovr and "warn" or "info") end
  end

  local touch = nil
  local touchUI = nil
  if UIS.TouchEnabled then
    touch = { up = false, down = false, fire = false, flare = false }
    local lb = ui.frame(gui, UDim2.fromOffset(90, 170), UDim2.new(0, 20, 1, -320), RGB(0, 0, 0), 1)
    local rb = ui.frame(gui, UDim2.fromOffset(250, 230), UDim2.new(1, -260, 1, -340), RGB(0, 0, 0), 1)
    local function hold(parent, text, size, pos, key)
      local b = ui.button(parent, text, size, pos, RGB(30, 36, 42))
      b.BackgroundTransparency = 0.35
      b.InputBegan:Connect(function(io) if io.UserInputType == Enum.UserInputType.Touch then touch[key] = true end end)
      b.InputEnded:Connect(function(io) if io.UserInputType == Enum.UserInputType.Touch then touch[key] = false end end)
      return b
    end
    local function tap(parent, text, pos, f)
      local b = ui.button(parent, text, UDim2.fromOffset(60, 60), pos, RGB(30, 36, 42))
      b.BackgroundTransparency = 0.35
      b.TextSize = 14
      b.Activated:Connect(function() if st then f() end end)
      return b
    end
    hold(lb, "▲", UDim2.fromOffset(80, 80), UDim2.fromOffset(5, 0), "up")
    hold(lb, "▼", UDim2.fromOffset(80, 80), UDim2.fromOffset(5, 90), "down")
    hold(rb, "●", UDim2.fromOffset(96, 96), UDim2.fromOffset(150, 130), "fire")
    tap(rb, "1/2", UDim2.fromOffset(80, 150), function() G.flyNextWeapon() end)
    hold(rb, "X", UDim2.fromOffset(60, 60), UDim2.fromOffset(150, 60), "flare")   -- 热诱弹：按住连续放
    tap(rb, "G", UDim2.fromOffset(80, 80), function() if st.d.kind == "jet" and not st.ground then st.gearWant = (st.gearWant > 0.5) and 0 or 1 end end)
    tap(rb, "R", UDim2.fromOffset(10, 150), function() G.flyNextTarget() end)
    tap(rb, "F", UDim2.fromOffset(10, 80), function() G.R.Drive:FireServer({ op = "exit" }) end)
    tap(rb, "J", UDim2.fromOffset(80, 10), function() G.R.Drive:FireServer({ op = "jettison" }) end)
    tap(rb, "T", UDim2.fromOffset(10, 10), toggleOvr)
    touchUI = { lb, rb }
    for _, f in ipairs(touchUI) do f.Visible = false end
  end

  ---------------------------------------------------------------- 武器栏、光电吊舱

  local function buildList()
    for _, r in ipairs(wRows) do r.f:Destroy() end
    wRows = {}
    if not st then return end
    local items = {}
    for i, wid in ipairs(st.wl) do items[#items + 1] = { key = tostring(i), wid = wid, w = AD.W[wid], idx = i } end
    items[#items + 1] = { key = "X", flare = true }
    local H = 34
    wList.Size = UDim2.fromOffset(260, #items * (H + 4))
    for i, it in ipairs(items) do
      local f = ui.frame(wList, UDim2.new(1, 0, 0, H), UDim2.fromOffset(0, (i - 1) * (H + 4)), RGB(0, 16, 6), 0.6)
      f.Name = "Row_" .. (it.wid or "flare")
      local sk = ui.stroke(f, HUD, 1, 0.7)
      local kb = ui.frame(f, UDim2.fromOffset(24, 24), UDim2.new(0, 6, 0.5, 0), RGB(0, 0, 0), 0.4, Vector2.new(0, 0.5))
      ui.stroke(kb, HUD, 1, 0.2)
      local kl = ui.label(kb, it.key, UDim2.fromScale(1, 1), nil, 15, HUD, Enum.Font.RobotoMono)
      kl.Name = "Key"
      local ic = ui.frame(f, UDim2.fromOffset(60, 20), UDim2.new(0, 38, 0.5, 0), RGB(0, 0, 0), 1, Vector2.new(0, 0.5))
      ic.Name = "Icon"
      drawIcon(ic, it)
      local nm = ui.label(f, it.flare and T("air.flareName") or T("aw." .. it.wid), UDim2.new(1, -164, 1, 0), UDim2.fromOffset(104, 0), 14, HUD, Enum.Font.Roboto, nil, Enum.TextXAlignment.Left)
      nm.TextWrapped = false
      nm.Name = "Name"
      local cnt = ui.label(f, "", UDim2.fromOffset(58, H), UDim2.new(1, -6, 0, 0), 17, HUD, Enum.Font.RobotoMono, Vector2.new(1, 0), Enum.TextXAlignment.Right)
      cnt.Name = "Count"
      wRows[i] = { f = f, s = sk, cnt = cnt, nm = nm, it = it }
    end
  end

  -- 自己的飞机：看光电时藏起来（吊舱在机腹，不然一低头就是自己的机翼）；热成像高亮所有实体时也不把自己涂白
  local ownAir = Instance.new("Model")
  ownAir.Name = "OwnAir"
  ownAir.Parent = workspace
  local function ownHide(on)
    local v = st and G.views and G.views[st.em]
    if not v or not v.M then return end
    for _, p in ipairs(v.M.plist or {}) do
      if p:IsA("BasePart") then p.LocalTransparencyModifier = on and 1 or 0 end
    end
    if on and v.model and v.model.Parent == G.viewFolder then v.model.Parent = ownAir
    elseif not on and v.model and v.model.Parent == ownAir and G.viewFolder then v.model.Parent = G.viewFolder end
  end
  local function eoApply()
    local on = st ~= nil and st.eo == true
    eoGui.Visible = on
    if not on and G.sceneryFocus then G.sceneryFocus(nil) end
    if st then   -- 吊舱页面盖满屏幕：平显的速度、高度、航向框、武器栏、下面的信息栏收起来，出来再放回去
      for _, l in ipairs(HUDS) do if l ~= warnText then l.Visible = st.pilot == true and not on end end
      panel.Visible = not on
    end
    local m = on and EO_MODES[st.eoMode or 1] or nil
    eoCC.Enabled = on
    eoHl.Enabled = on and m ~= "tv"
    -- 热成像（白热 / 黑热）：DayNight 读 G.podIr，把太阳压弱、环境光换成中性灰、天光反照关掉——地面整片均匀的灰（沙丘的明暗压平），
    --   车辆的高亮（EoHeat）在灰底上跳出来；高亮留三成透明，车身的明暗还看得出形状（截图上车是亮的立体形状，不是一块白剪影）
    G.podIr = (m == "whot" or m == "bhot") and m or nil
    if on then
      if m == "tv" then
        -- 电视（黑白）：白天阿哈加尔的沙子本来就亮，原来再加亮、加对比一片发白（12-02 用户「吊舱在白天看东西发白」）——
        --   压暗两成、对比放缓，照战雷截图那种中灰的画面（车、岩石、沙纹都分得出）
        -- 12-06 夜（战雷：现代吊舱的电视通道就是正常的彩色白天画面，J-10C 吊舱截图）：彩色，压暗一点点免得白天的沙子发白
        eoCC.Saturation, eoCC.Contrast, eoCC.Brightness, eoCC.TintColor = 0, 0.06, -0.06, RGB(255, 255, 255)
      elseif m == "whot" then
        eoCC.Saturation, eoCC.Contrast, eoCC.Brightness, eoCC.TintColor = -1, 0.08, 0, RGB(255, 255, 255)
        eoHl.FillColor, eoHl.OutlineColor = Color3.new(1, 1, 1), Color3.new(1, 1, 1)
      else
        eoCC.Saturation, eoCC.Contrast, eoCC.Brightness, eoCC.TintColor = -1, 0.08, 0.04, RGB(255, 255, 255)
        eoHl.FillColor, eoHl.OutlineColor = Color3.new(0, 0, 0), Color3.new(0, 0, 0)
      end
      eoHl.FillTransparency, eoHl.OutlineTransparency = 0.3, 0.85
      eoHl.Adornee = G.viewFolder
    end
    if G.stepDayNight then pcall(G.stepDayNight, 1) end   -- 进出吊舱、换模式：光照马上换过去（不等下一个 0.1 秒）
  end
  -- 光电视角的倍率：按机型的范围（PD.zr）；一进去最小倍率，Z 在最小 / 最大之间跳，滚轮连续变
  -- P：进出光电吊舱（用户：飞机驾驶按 P 也要能切换光电视角）。鼠标只转吊舱（稳定在世界方向上），飞机自己保持平飞（固定翼按住进吊舱时的航向、
  --   航迹拉平；直升机机头不跟着转、不低头）；Z / 滚轮变焦，V 电视 / 白热 / 黑热；画面里的瞄准点就是吊舱看着的地方（对地弹、机头炮塔都朝那里）
  local function setEO(on)
    if not st then return end
    if st.uav then st.dcam = (st.dcam == "nose") and "chase" or "nose" return end   -- 无人机本来就有前视光电：P 跟 V 一样切
    on = on and st.pilot and not st.crashed
    if on == (st.eo == true) then return end
    st.eo = on
    if on then st.bsight = false end   -- 轰炸瞄准镜和吊舱只开一个（自己的飞机照旧藏着，吊舱关了再放出来）
    if on then
      local look = cam.CFrame.LookVector
      st.eoYaw = math.atan2(-look.X, -look.Z)
      st.eoPitch = clamp(math.asin(clamp(look.Y, -1, 1)) - 0.15, -1.5, 0.35)
      -- 战雷（12-06 夜 照官方更新日志）：切进瞄准光学不会自己打开瞄准具稳定——吊舱跟着机体走（相对机头的方位 / 俯仰）；
      --   有兴趣点的话镜头先对着兴趣点（「进光学时保持兴趣点 / 跟踪区域」），转角够不着就停在转角边上；吊舱还稳定着（第三人称里锁的）就接着盯它
      local aimAt = (not st.tgp) and st.poi or nil   -- （PD 在这个函数后面才定义：经 G.pod* 调）
      if aimAt then
        local to = aimAt - G.podEye()
        if to.Magnitude > 1 then look = to.Unit end
        G.podRelFrom(look)
      else
        G.podRelFrom(V(look.X, look.Y - 0.15, look.Z).Unit)
      end
      -- 第一次进来是热成像（白热）；之后玩家关掉了就一直关着（同一架飞机里记着）
      st.eoMode = st.eoMode or 1
      -- 一进去是这一型光学的最小倍率（倍率范围按机型，PD.zr）
      st.zoom = G.podZr()[1]
      if st.d.kind == "jet" then   -- 自动驾驶：按现在的航向平飞
        local v = (st.vel.Magnitude > 1) and st.vel.Unit or st.cf.LookVector
        st.aimYaw = math.atan2(-v.X, -v.Z)
        st.aimPitch = clamp(math.asin(clamp(v.Y, -1, 1)), -0.06, 0.12)
      else   -- 直升机：镜头回到略往下看，机头不跟吊舱转
        st.camPitch, st.camYaw = -0.12, st.yaw
      end
    else
      st.zoom = 1
    end
    ownHide(on)
    eoApply()
    if G.playSound then G.playSound("quiet", nil, on and 1.5 or 1.2) end
  end
  G.flyEO = setEO

  ---------------------------------------------------------------- 开始 / 结束

  local function findEnt(id)
    local f = workspace:FindFirstChild("Ents")
    if not f then return nil end
    for _, em in ipairs(f:GetChildren()) do
      if em:GetAttribute("EntId") == id then return em end
    end
    return nil
  end

  local heliCamParams = RaycastParams.new()   -- 直升机的弹簧臂别钻进山坡、房子（地形也算）
  heliCamParams.FilterType = Enum.RaycastFilterType.Include
  local mapParams = RaycastParams.new()
  mapParams.FilterType = Enum.RaycastFilterType.Include
  local aimParams = RaycastParams.new()
  aimParams.FilterType = Enum.RaycastFilterType.Exclude

  local controls = nil
  task.spawn(function()
    local ok, res = pcall(function()
      local pm = require(me:WaitForChild("PlayerScripts"):WaitForChild("PlayerModule", 10))
      return pm:GetControls()
    end)
    if ok then controls = res end
  end)

  -- 接地（用户 11-20：载具照 UE5 的水平升级）：按下沉率——镜头一震、固定翼主轮一声吱（轮胎冒一小团烟）、直升机滑橇一声闷响
  local Debris = game:GetService("Debris")
  local function touchdown(sink, wheels)
    if not st or sink < 3 then return end
    local k = math.clamp((sink - 3) / 25, 0, 1)
    if G.shake then G.shake(0.05 + 0.35 * k) end
    if G.sfx then G.sfx(wheels and "touchdown" or "skidLand", nil, { vol = 0.5 + 0.7 * k }) end
    st.tdK, st.tdN = k, (st.tdN or 0) + 1   -- 测试用
    if wheels then
      local p = st.cf.Position
      local part = Instance.new("Part")
      part.Anchored, part.CanCollide, part.CanQuery, part.CanTouch, part.Transparency = true, false, false, false, 1
      part.Size = Vector3.new(1, 1, 1)
      part.CFrame = CF(p.X, ground(p.X, p.Z) + 0.4, p.Z)
      part.Parent = workspace
      local pe = Instance.new("ParticleEmitter")
      pe.Texture = "rbxasset://textures/particles/smoke_main.dds"
      pe.Rate = 0
      pe.Lifetime = NumberRange.new(0.8, 1.6)
      pe.Speed = NumberRange.new(2, 6)
      pe.SpreadAngle = Vector2.new(60, 60)
      pe.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1.5), NumberSequenceKeypoint.new(1, 7) })
      pe.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.35), NumberSequenceKeypoint.new(1, 1) })
      pe.Color = ColorSequence.new(Color3.fromRGB(214, 214, 210))
      pe.Parent = part
      pcall(function() pe:Emit(math.floor(6 + 14 * k)) end)
      Debris:AddItem(part, 3)
    end
  end

  local function begin(vs)
    local em = findEnt(vs.id)
    if not em then return end
    local d = AD.get(vs.m)
    if not d then return end
    if G.flyLast then G.flyLast.crashT = nil end   -- 上一架撞过的记号（阵亡镜头跟残骸用）：坐上新的一架就不算了
    if G.vehLifeStart then G.vehLifeStart(vs.id, d.id, em:GetAttribute("TreeKey")) end   -- 被击毁时的小结（DeathFx）
    local cf = em.Root.CFrame
    local look = cf.LookVector
    local yaw = math.atan2(-look.X, -look.Z)
    local onGround = vs.ground == true
    local v0 = (not onGround and typeof(vs.v) == "Vector3") and vs.v or nil   -- 空中出生（战雷街机）：接着服务器给的初速飞
    st = { id = vs.id, em = em, d = d, pilot = vs.pilot == true, cf = cf, vel = v0 or V(), spd = v0 and v0.Magnitude or 0, sink = 0, pr = 0, rr = 0, yr = 0,
      thr = onGround and 0 or 85, ground = onGround, gearWant = onGround and 1 or 0, gear = onGround and 1 or 0, rpm = (d.kind == "heli" and not onGround) and 100 or 0,
      yaw = yaw, hv = v0 and V(v0.X, 0, v0.Z) or V(), vy = 0, tiltP = 0, tiltR = 0, camYaw = yaw, camPitch = -0.15, aimYaw = yaw, aimPitch = 0, c = {},
      load = vs.load or {}, wl = AD.groups(d, vs.load or {}), wi = 1, firing = false, trig = false, sendT = 0, lock = nil, lockT = 0, nextFire = 0,
      ty = 0, gp = 0, lastHv = V(), crashed = false, bay = 0, bayS = 0 }
    for i, wid in ipairs(st.wl) do   -- 默认选中第一种挂载（机炮一直在鼠标左键上）
      local w = AD.W[wid]
      if w and w.kind ~= "gun" then st.wi = i break end
    end
    if not onGround then   -- 空中出发：带着速度
      if d.kind == "jet" then st.spd = d.vMil * 0.8 else st.hv = look * d.vMax * 0.6 end
      st.vel = look * ((d.kind == "jet") and st.spd or d.vMax * 0.6)
    end
    -- 固定翼的飞行物理（FlightModel）：这一型（科技树的版本优先）的物理量；没登记的按同类借一型
    if d.kind == "jet" then
      local tk = em:GetAttribute("TreeKey")
      st.fmD = FM.get(d.id, tk) or FM.get(d.like or "") or FM.get(d.prop and "mq9" or ((d.g or 9) < 4 and "h6k" or "f16"))
      -- 极限速度（撕翼的门槛：表速 m/s、马赫数上限；说明见 FlightModel 的 FM.vneLim——12-01 用户「我召唤飞机后开一会就会死」：
      --   原来拿真空速直接跟海平面的 vne 比，高空开着加力平飞就超、机翼被撕掉）。AirDefs 里另给的 d.vne 是格 / 秒
      st.vneI, st.machLim = FM.vneLim(st.fmD, d.ab == true, d.vne and d.vne / AD.M or nil)
      st.overK = 0
      local _, _, _, r00, r01, r02, r10, r11, r12, r20, r21, r22 = cf:GetComponents()
      st.fm = FM.new(st.fmD, { r00, r01, r02, r10, r11, r12, r20, r21, r22 }, st.vel.X / AD.M, st.vel.Y / AD.M, st.vel.Z / AD.M, st.thr)
      st.fm.live = false
      -- 对空雷达（Radars.lua）：同 FM 按科技树的版本取（F-16A 是 APG-66、苏-30SM 是 N011M）；不退回 like（苏-27 借苏-35S 的模型，雷达是 N001）
      st.rd = AD.radarOf and AD.radarOf(d.id, tk) or d.radar
    end
    if G.radarReset then G.radarReset(st) end   -- 雷达每架次重置：开着、量程最大（上一架关了雷达，这一架照旧开着）
    -- 遥控无人机（服务器 vs.uav）：人在地上端着战术平板，画面是平板（Tablet.lua）；默认前视光电，右键 / V 换外部视角，Z 变焦
    st.uav = vs.uav == true and d.drone == true
    st.dcam, st.zoom, st.zoomS = st.uav and "nose" or nil, 1, 1
    G.fly, G.drive = st, st   -- G.drive：步兵的操作（Play）先停下
    -- 直升机按住 E 爬升：身边的「按 E」提示（上车、召唤位终端）先关掉，免得误触
    pcall(function() game:GetService("ProximityPromptService").Enabled = false end)
    cam.CameraType = Enum.CameraType.Scriptable
    panel.Visible = true
    -- 平板模式：面板挪进平板屏幕里（底边外壳上不放东西）
    local rect = G.tabletRect
    panel.Position = (st.uav and rect) and UDim2.new(0.5, 0, rect[4], -12) or UDim2.new(0.5, 0, 1, -24)
    if st.uav and G.tabletOpen then G.tabletOpen(st) end
    for _, l in ipairs(HUDS) do l.Visible = st.pilot end
    dcs.Visible = st.uav == true   -- 无人机：原来那一套；有人开的飞机：AirHud（每帧 G.airHudStep）
    buildList()
    if touchUI then for _, f in ipairs(touchUI) do f.Visible = st.pilot end end
    local m = workspace:FindFirstChild("Map")
    -- 训练场的机库、塔台、沙袋在 workspace.Range 里（12-02 测试员复核：试驾时飞机直接穿过去）：撞障碍物的射线一起算上
    local rg = workspace:FindFirstChild("Range")
    local inc = {}
    if m then inc[#inc + 1] = m end
    if rg then inc[#inc + 1] = rg end
    mapParams.FilterDescendantsInstances = inc
    heliCamParams.FilterDescendantsInstances = m and { workspace.Terrain, m } or { workspace.Terrain }
    -- 抖振的嗡嗡声：音量在镜头那里按抖得多厉害调（固定翼：大迎角 / 快失速；直升机：涡环）
    if d.kind == "heli" and G.makeSound then
      st.buffetSnd = G.makeSound({ id = "rbxasset://sounds/impact_explosion_03.mp3", vol = 1, s = { 0.34, 0.34 }, loop = { 0.06, 0.5 }, eq = { 10, -4, -18 } },
        game:GetService("SoundService"), {})
      if st.buffetSnd then st.buffetSnd.Volume = 0 end
    end
    if d.kind == "jet" and G.makeSound then
      st.buffetSnd = G.makeSound({ id = "rbxasset://sounds/impact_explosion_03.mp3", vol = 1, s = { 0.34, 0.34 }, loop = { 0.06, 0.5 }, eq = { 10, -4, -18 } },
        game:GetService("SoundService"), {})
      if st.buffetSnd then st.buffetSnd.Volume = 0 end
      -- 风声（用户 11-25 晚：开飞机要脆但有质量——侧边对话里说的「大过载时有轻微抖动和风声」）：一直低低的一层，越快越响，
      --   拉大过载时变响、音调往上走；收在机身外面那种持续、低沉、顺滑的呼呼声，不尖
      st.windSnd = G.makeSound({ id = "rbxasset://sounds/action_falling.ogg", vol = 1, s = { 0.6, 0.6 }, loop = { 1, 9 }, eq = { 4, -2, -14 } },
        game:GetService("SoundService"), {})
      if st.windSnd then st.windSnd.Volume = 0 end
    end
    -- 发动机声（用户 11-21：声音要真，SoundLib 的真录音；没载上就没有这一层）：固定翼喷气发动机、直升机休伊的旋翼，坐后面的也听得到
    st.engOwn = G.airOwnStart ~= nil and G.airOwnStart(d)   -- 第一百零三包：按机型分的真录音（EngineSnd.lua）；没载上先用下面这条，载好了每帧那里换过来
    if G.realLoop and not st.engOwn then st.engSnd = G.realLoop((d.kind == "jet") and "jetEngine" or "heliRotor", game:GetService("SoundService")) end
    if st.engSnd then   -- 12-03「飞机发动机太吵」：除了音量小一截，刺耳的高频也压下去（喷气的尖啸、旋翼的哗哗声）
      local eq = Instance.new("EqualizerSoundEffect")
      eq.LowGain, eq.MidGain, eq.HighGain = 0, -2, -8
      eq.Parent = st.engSnd
    end
    if G.sfx and G.mixHas and G.realSound and G.realSound("airframe") then G.sfx("mountAir") elseif G.playSound then G.playSound("capture") end
  end

  local function stop()
    pcall(function() game:GetService("ProximityPromptService").Enabled = true end)
    if st and st.trig then G.R.Drive:FireServer({ op = "trig", on = false }) end
    if G.gunLoop then G.gunLoop("me", nil, nil, false) end
    if st and (st.eo or st.bsight) then
      ownHide(false)
      st.eo, st.bsight = false, false
    end
    if G.bsOff then G.bsOff() end   -- 轰炸瞄准镜、目标点的画面
    if G.radarOff then G.radarOff() end   -- 雷达屏
    eoGui.Visible, eoCC.Enabled, eoHl.Enabled = false, false, false
    G.podIr = nil   -- 热成像的光照（DayNight）也撤掉
    gui.Enabled = true   -- 撞了收起来的（每帧那里）：下一次上飞机照常
    local old = st
    st = nil
    G.fly = nil
    G.hitMarkerAt = nil
    if G.airAudioOff then G.airAudioOff() end
    if G.drive == old then G.drive = nil end
    cam.CameraType = Enum.CameraType.Custom
    cam.FieldOfView = 70
    if UIS.MouseBehavior == Enum.MouseBehavior.LockCenter then UIS.MouseBehavior = Enum.MouseBehavior.Default end
    panel.Visible = false
    for _, l in ipairs(HUDS) do l.Visible = false end
    dcs.Visible = false
    if G.airHudOff then G.airHudOff() end
    lockBox.Visible, lockText.Visible, pipper.Visible = false, false, false
    landMark.Visible, landText.Visible, restText.Visible = false, false, false
    if touchUI then for _, f in ipairs(touchUI) do f.Visible = false end end
    panel.Position = UDim2.new(0.5, 0, 1, -24)
    if old and old.uav and G.tabletClose then G.tabletClose() end
    if old and old.buffetSnd then old.buffetSnd:Destroy() end
    if old and old.windSnd then old.windSnd:Destroy() end
    if old and old.engSnd then old.engSnd:Destroy() end
    if old and old.engOwn and G.airOwnStop then G.airOwnStop() end
    if G.vehCamReset then G.vehCamReset("heli") end
  end

  ---------------------------------------------------------------- 武器

  local function curW()
    local wid = st.wl[st.wi]
    return wid, wid and AD.W[wid]
  end
  -- 鼠标左键打的机炮（没有炮就是 nil）；F 打的挂载（选中的那种，选的是炮就用第一种挂载）——用户：F 控制导弹，鼠标控制机枪
  local function gunW()
    for _, wid in ipairs(st.wl) do
      local w = AD.W[wid]
      if w and w.kind == "gun" then return wid, w end
    end
    return nil
  end
  local function storeW()
    local wid, w = curW()
    if w and w.kind ~= "gun" then return wid, w end
    for _, wid2 in ipairs(st.wl) do
      local w2 = AD.W[wid2]
      if w2 and w2.kind ~= "gun" then return wid2, w2 end
    end
    return nil
  end
  -- 这种弹还剩几枚（S.veh.stores 是服务器的数，开火时本地先扣）
  local function left(wid)
    local w = AD.W[wid]
    if not w then return 0 end
    if w.kind == "gun" then return st.gunAmmo or 0 end
    local n = 0
    for i, s in ipairs(st.d.st or {}) do
      if st.load[i] == wid then n += (st.stores and st.stores[i]) or 0 end
    end
    return n
  end
  -- 挂着的炸弹：选中的是炸弹就用它，不然挂载里第一种还有的炸弹（CCRP 自动投、轰炸瞄准镜用；F 照旧投选中的那种）
  local function bombW()
    local wid, w = curW()
    if w and w.kind == "bomb" and left(wid) > 0 then return wid, w end
    for _, wid2 in ipairs(st.wl) do
      local w2 = AD.W[wid2]
      if w2 and w2.kind == "bomb" and left(wid2) > 0 then return wid2, w2 end
    end
    return nil
  end
  -- 炸弹现在投下去落在哪、落下要几秒：按服务器的炸弹物理往前推（Marks.lua 的 G.bombImpact）
  local function bombNow()
    local cf = st.cf
    local p0 = (cf * CF(0, -(st.d.H or 4) * 0.35 - 1.5, 0)).Position
    local v0 = (st.vel or V()) - cf.UpVector * 4
    if G.bombImpact then return G.bombImpact(p0, v0) end
    local h = p0.Y - math.max(ground(p0.X, p0.Z), 0)
    local vy = -v0.Y
    local tf = (-vy + math.sqrt(math.max(0, vy * vy + 2 * GR * math.max(h, 0)))) / GR   -- h = vy·t + ½g·t²（vy 往下为正）
    local hit = p0 + V(v0.X, 0, v0.Z) * tf * 0.97
    return V(hit.X, math.max(ground(hit.X, hit.Z), 0), hit.Z), tf
  end
  -- F7 轰炸瞄准镜（战雷的「轰炸机视角」）：镜头到机腹往下看炸弹的落点；选上炸弹；鼠标瞄准时教官改成平飞、照现在的航向飞
  local function setBS(on)
    if not st then return end
    local bw = bombW()
    on = on and st.pilot and not st.crashed and not st.ground and st.d.kind == "jet" and bw ~= nil
    if on == (st.bsight == true) then return false end
    if on and st.eo then setEO(false) end
    st.bsight = on
    if on then
      for i, wid2 in ipairs(st.wl) do
        if wid2 == bw and st.wi ~= i then
          st.wi = i
          st.lock, st.lockT = nil, 0
        end
      end
      st.bsZoom, st.bsAim = 1, nil
      local v = (st.vel.Magnitude > 1) and st.vel.Unit or st.cf.LookVector
      st.aimYaw = math.atan2(-v.X, -v.Z)
      st.aimPitch = clamp(math.asin(clamp(v.Y, -1, 1)), -0.06, 0.12)
    end
    if not on then st.bsOffT = os.clock() end
    ownHide(on)
    if G.playSound then G.playSound("quiet", nil, on and 1.5 or 1.2) end
    return true
  end
  G.flyBombsight = setBS
  -- 中键（选着炸弹 / 开着轰炸瞄准镜时，G.flyWantsPoi；原来战雷默认的 Alt + 中键）：在镜头中心对着的地面标目标点（兴趣点）；对着天上按就取消
  local function markPoi()
    if not st or not st.pilot then return end
    if st.eo and st.tgp then   -- 开着吊舱：兴趣点标在吊舱的瞄准点（战雷：吊舱定兴趣点）
      st.poi, st.ccrpArm, st.ccrpRelT, st.poiCcrp = st.tgp.p, nil, nil, true
      G.toast(T("air.poiSet"), "info")
      return
    end
    local o, dir = cam.CFrame.Position, cam.CFrame.LookVector
    local res = workspace:Raycast(o, dir * 12000, aimParams)
    local p = res and res.Position
    if not p and dir.Y < -0.02 then   -- 射线没碰到东西（地形还没加载）：按地面高度一步步找
      for i = 1, 240 do
        local q = o + dir * (i * 50)
        local g = math.max(ground(q.X, q.Z), 0)
        if q.Y <= g then p = V(q.X, g, q.Z) break end
      end
    end
    if p and (p - st.cf.Position).Magnitude > 30 then
      st.poi, st.ccrpArm, st.ccrpRelT, st.poiCcrp = p, nil, nil, true   -- poiCcrp：自己标的目标点（投弹计算按它自动投）
      -- 战雷：兴趣点就是光学稳定的那一点——十字下面是车就跟踪这辆车（第三人称里也能锁，标记上四道短线），不然稳定在地面这一点
      local hm = res and res.Instance and res.Instance:FindFirstAncestorOfClass("Model")
      local em = (hm and hm ~= st.em and hm:GetAttribute("EntId") ~= nil) and hm or nil
      st.tgp = { p = p, maskT = 0, em = em, id = em and em:GetAttribute("EntId") or nil }
      G.toast(T("air.poiSet"), "info")
    else
      st.poi, st.tgp = nil, nil   -- 对着天上按：兴趣点、吊舱瞄准点一起取消
      G.toast(T("air.poiOff"), "info")
    end
  end
  G.flyMarkPoi = markPoi
  -- 大地图上点一下标目标点（12-02 用户「按m能放大地图 标点」，WtMap.lua）：x、z 是世界坐标，高度按地面
  function G.flySetPoi(x, z)
    if not st or not st.pilot then return false end
    st.poi, st.ccrpArm, st.ccrpRelT, st.poiCcrp = V(x, math.max(ground(x, z), 0), z), nil, nil, true
    G.toast(T("air.poiSet"), "info")
    return true
  end
  -- 中键归不归标目标点（用户 11-29「不要用到alt建」：原来 Alt + 中键）：开着挂炸弹的固定翼、选着炸弹（或者开着轰炸瞄准镜）——
  --   这时中键标目标点（对着天上取消），别的时候中键照旧标记敌人给全队（WtComms.lua 看这个让开）
  function G.flyWantsPoi()
    -- 战雷默认：Alt + 中键「激活目标点」，哪个视角都行
    if st and st.pilot and (UIS:IsKeyDown(Enum.KeyCode.LeftAlt) or UIS:IsKeyDown(Enum.KeyCode.RightAlt)) then return true end
    if st and st.pilot and st.eo then return st.tgp ~= nil end   -- 吊舱里：中键把兴趣点标在吊舱的瞄准点（直升机也行）
    if not st or not st.pilot or st.d.kind ~= "jet" or st.uav or st.eo then return false end
    if st.bsight then return true end
    local wid, w = curW()
    return w ~= nil and w.kind == "bomb" and left(wid) > 0
  end
  -- F7 归不归轰炸瞄准镜（Perf.lua 的性能面板也用 F7）：开着挂炸弹的固定翼（或者瞄准镜开着）、没按 Ctrl
  function G.flyWantsF7()
    if not st or not st.pilot or st.d.kind ~= "jet" or st.uav then return false end
    if UIS:IsKeyDown(Enum.KeyCode.LeftControl) or UIS:IsKeyDown(Enum.KeyCode.RightControl) then return false end
    return st.bsight == true or os.clock() - (st.bsOffT or -9) < 0.1 or bombW() ~= nil
  end
  function G.flyNextWeapon()
    if not st or #st.wl == 0 then return end
    st.wi = st.wi % #st.wl + 1
    st.lock, st.lockT = nil, 0
  end
  -- 弹舱：选中的弹在哪个舱里，那个舱门就开着
  local function bayOf(wid)
    local main, side = false, false
    for i, s in ipairs(st.d.st or {}) do
      if st.load[i] == wid and s.bay then
        if s.bay == "main" then main = true else side = true end
      end
    end
    return main, side
  end

  -- 红外导引头多远看得见 em 这一架（格）：u 是从我到它的方向；它的机头方向、油门（Thr 属性：加力 100 以上）、是不是直升机
  --   （挂在 G 上：这个文件的主函数里局部变量已经顶到 200 个的上限，不能再加 local）
  G.flyIrRange = function(w, em, root, u)
    if em:GetAttribute("Sun") then return math.huge end   -- 太阳：多远都看得见
    local dd = AD.D[em:GetAttribute("Model") or ""]
    return AD.irRange(w, root.CFrame.LookVector:Dot(u), em:GetAttribute("Thr"), AD.irK(dd))
  end
  -- 太阳（12-05 照战雷官方「Infrared Missiles in War Thunder」：红外导引头咬任何够强的热源，「this includes friendly aircraft (RB and SB) and the sun」）：
  --   导引头看的方向离太阳不到这一型的 minAngleToSun（AirDefs.sunAngle）就咬太阳——比飞机亮得多，圈被拉过去、锁定音照响，打出去就朝太阳飞。
  --   锁定那一套（st.lock）要一个带 Root 的实体：给太阳做一个看不见的假目标，摆在太阳方向 60000 格外（跟着自己走）
  G.flySunEm = function(pos)
    local m = G.flySunModel
    if not m or not m.Parent then
      m = Instance.new("Model")
      m.Name = "SeekerSun"
      local r = Instance.new("Part")
      r.Name = "Root"
      r.Anchored, r.CanCollide, r.CanQuery, r.CanTouch, r.CastShadow = true, false, false, false, false
      r.Transparency = 1
      r.Size = V(1, 1, 1)
      r.Parent = m
      m:SetAttribute("Sun", true)
      m.Parent = workspace
      G.flySunModel = m
    end
    m.Root.CFrame = CFrame.new(pos)
    return m
  end
  -- 能锁的目标：敌方实体（空空弹打飞机，空地弹 / 炸弹打地面、海上的）；红外空空弹的导引头不分敌我——友机、太阳也在里面
  local GROUND_KINDS = { veh = true, bot = true, fort = true, lcm = true, lcac = true, ship = true }
  local function candidates(w)
    local out = {}
    local f = workspace:FindFirstChild("Ents")
    if not f or not st then return out end
    local myTeam = me:GetAttribute("Side")
    local p0 = st.cf.Position
    for _, em in ipairs(f:GetChildren()) do
      local kind = em:GetAttribute("Kind")
      local root = em:FindFirstChild("Root")
      local foe = em:GetAttribute("Team") ~= myTeam
      -- 红外空空弹：友机也咬（历史模式；打出去就是误伤）
      if root and em ~= st.em and (foe or (w.kind == "aam" and w.seeker ~= "radar" and kind == "air")) and not em:GetAttribute("Wreck") and (em:GetAttribute("Hp") or 1) > 0 then
        local ok = (w.kind == "aam") and kind == "air" or ((w.kind == "agm" or w.kind == "bomb") and GROUND_KINDS[kind])
        -- 雷达弹（战雷，用户 11-24 夜）：只能锁自己雷达看得见的（Radar.lua：扫描范围、距离、置零、地杂波）
        if ok and w.seeker == "radar" and st.rd and G.radarSees and not G.radarSees(st, em) then ok = false end
        if ok then
          local to = root.CFrame.Position - p0
          local dist = to.Magnitude
          local rng = w.range or 3200
          -- 红外空空弹（12-05 照战雷资料卡）：导引头多远看得见它，看它的方位（后半球 / 全向的截获距离）、开没开加力（AirDefs.irRange）
          if w.lockR and w.kind == "aam" and w.seeker ~= "radar" and dist > 1 then rng = G.flyIrRange(w, em, root, to / dist) end
          if dist < rng and dist > 30 then
            table.insert(out, { em = em, id = em:GetAttribute("EntId"), dir = to.Unit, dist = dist, pos = root.CFrame.Position, friend = (not foe) or nil })
          end
        end
      end
    end
    if w.kind == "aam" and w.seeker ~= "radar" and G.sunDirNow then
      local sd = G.sunDirNow()
      if sd and sd.Y > 0.03 then   -- 太阳在地平线上面；sun = 离导引头轴线多近就咬它（余弦）
        local sp = p0 + sd * 60000
        table.insert(out, { em = G.flySunEm(sp), id = "sun", dir = sd, dist = 60000, pos = sp, sun = math.cos(rad(AD.sunAngle(w))) })
      end
    end
    return out
  end
  -- 导引头视场：导弹看机头前方 cone 度；炸弹看飞机下前方（俯冲投弹也行）
  local function inCone(w, c)
    local fwd = st.cf.LookVector
    if w.kind == "bomb" then
      local down = (fwd * 0.6 + V(0, -1, 0)).Unit
      return down:Dot(c.dir) > math.cos(rad(w.cone or 60))
    end
    local cone = w.cone or 30
    if st.d.kind == "heli" and w.kind == "agm" then cone += 20 end
    return fwd:Dot(c.dir) > math.cos(rad(cone))
  end
  -- 红外空空弹的导引头（用户 11-28 夜「然后目前飞机驾驶的导弹ui不够还原战雷 我们的锁定圈貌似比战雷小 你去对照一下以及各种音效以及锁定机制」，
  --   对照战雷官方 wiki「Infrared Missiles in War Thunder」的说法和截图）：
  --   · 小圈是导引头的截获圈：目标要进了这个圈导引头才看得见、才锁得上（原来大圈里哪儿都自动挑最近的）。战雷截图里小圈约占屏幕高的
  --     8～9%（原来固定 26 像素，1080p 上只有 2.4%）：按 3.4°（默认镜头下屏幕高的 8.5%，放大镜头跟着变大）；旧式不能离轴的（w.caged）5°
  --   · 导引头指哪：雷达锁着、在万向架里——跟着雷达指（战雷「导引头随动雷达」）；有头盔瞄准具的飞机——看哪指哪；不然就是机头正前方
  --   · 锁上以后：能离轴的导引头自己跟着目标转，目标在大圈（万向架 w.cone）里就一直锁着；旧式的目标出了小圈就丢
  local SEEK_R = rad(3.4)
  local function irAam(w) return w ~= nil and w.kind == "aam" and w.seeker ~= "radar" end
  local function seekR(w) return (w and w.seekR and rad(w.seekR)) or (w and w.caged and rad(5)) or SEEK_R end
  local function hasHmd() return st.rd ~= nil and type(st.rd.acm) == "table" and table.find(st.rd.acm, "hmd") ~= nil end
  local function seekAxis(w)
    local fwd = st.cf.LookVector
    local cosG = math.cos(rad(w.cone or 30))
    local rdl = st.rdLock
    if rdl and not rdl.mem and rdl.em and not w.caged then
      local root = rdl.em:FindFirstChild("Root")
      if root then
        local to = root.CFrame.Position - st.cf.Position
        if to.Magnitude > 1 and fwd:Dot(to.Unit) > cosG then return to.Unit, "radar" end
      end
    end
    if not w.caged and hasHmd() then
      local ld = st.flDir or cam.CFrame.LookVector
      if fwd:Dot(ld) > cosG then return ld, "hmd" end
    end
    return fwd, "bore"
  end
  G.flySeekR = function(w) return seekR(w) end   -- 测试用
  -- 出了导弹的离轴角还能跟多宽（用户 11-19：脱离导弹发射角度锁定的菱形变黄——锁还留着、这时不能发射；再偏更多或者偏太久才丢）
  local function inTrack(w, c)
    local fwd = st.cf.LookVector
    if w.kind == "bomb" then
      local down = (fwd * 0.6 + V(0, -1, 0)).Unit
      return down:Dot(c.dir) > math.cos(rad(math.min((w.cone or 60) * 1.5, 89)))
    end
    local cone = w.cone or 30
    if st.d.kind == "heli" and w.kind == "agm" then cone += 20 end
    return fwd:Dot(c.dir) > math.cos(rad(math.min(cone * 2.2, 85)))
  end
  -- 机炮黏住目标（用户 11-21：机炮也能像 MWT 那样黏在载具上）：机头前方 6° 以内、炮的射程里的敌方载具（车、船、飞机、工事、登陆艇），
  --   挑离机头最近的（远的稍微吃亏）；黏住以后偏到 9° 才松开（不来回跳）。瞄准点放在提前量上：目标的位置 + 相对速度 × 炮弹飞过去的时间
  --   （炮弹带着自己飞机的速度出膛，所以用相对速度）+ 下坠；服务器的固定机炮最多偏 12° 朝这一点打（Air.lua 的 gunDir）
  local STICK_IN, STICK_OUT = math.cos(rad(6)), math.cos(rad(9))
  local STICK_KINDS = { veh = true, fort = true, lcm = true, lcac = true, ship = true, air = true }
  -- 战雷式机炮（用户 11-24 夜：「把飞机的驾驶感完全还原战争雷霆」）：固定机炮顺着机头打，不黏目标、不自动打提前量（上面 11-21 那套 MWT 的关掉）；
  --   敌机在机头前方 20° 以内、炮的射程 1.3 倍以内：算它的提前量（同下面），平显上画一个小圈（AirHud 的 LeadMark），把机头的「+」压上去打
  local WT_GUNS = true
  local LEAD_IN, LEAD_OUT, LEAD_KINDS = math.cos(rad(20)), math.cos(rad(26)), { air = true }
  local function gunStick(wt)
    local gw = nil   -- 这架飞机的炮：挂载表里的炮（固定翼），没有就看机型的 gun（歼-20 没有内置机炮，不黏）
    for _, wid in ipairs(st.wl or {}) do
      local w = AD.W[wid]
      if w and w.kind == "gun" then gw = w break end
    end
    gw = gw or AD.W[st.d.gun or ""]
    local f = workspace:FindFirstChild("Ents")
    if not gw or not f then return nil end
    local myTeam = me:GetAttribute("Side")
    local p0, fwd = st.cf.Position, st.cf.LookVector
    local keep = st.stick and st.stick.em
    -- 雷达单目标跟踪着的（Radar.lua 的 st.rdLock，跟选的什么弹无关）在圈里就先算它：雷达测的距离、速度（真机的机炮提前量就靠雷达测距）
    local rdl = (st.rdLock and not st.rdLock.mem) and st.rdLock or nil
    local best, bestS = nil, math.huge
    for _, em in ipairs(f:GetChildren()) do
      local root = em:FindFirstChild("Root")
      if root and em ~= st.em and (wt and LEAD_KINDS or STICK_KINDS)[em:GetAttribute("Kind") or ""] and em:GetAttribute("Team") ~= myTeam
        and not em:GetAttribute("Wreck") and (em:GetAttribute("Hp") or 1) > 0 then
        local p = root.CFrame.Position
        local to = p - p0
        local dist = to.Magnitude
        if dist > 40 and dist < math.min(gw.range * (wt and 1.3 or 1), gw.real and 1600 * AD.M or math.huge) then   -- 真弹道的炮：1.6 公里以外不画提前量（弹飞三四秒，打不着）
          local c = fwd:Dot(to / dist)
          if c > ((em == keep) and (wt and LEAD_OUT or STICK_OUT) or (wt and LEAD_IN or STICK_IN)) then
            local sc = (1 - c) * 1000 + dist / gw.range - ((em == keep) and 2 or 0) - ((rdl and rdl.em == em) and 1e4 or 0)
            if sc < bestS then best, bestS = { em = em, p = p, dist = dist }, sc end
          end
        end
      end
    end
    if not best then st.stickV = nil return nil end
    -- 目标的速度：只在服务器真挪了它时按两次挪之间的时间算、按时间平滑（View.lua G.velTrack；原来每帧差分 × 0.3，
    --   提前量一跳一跳、帧率不同手感也不同）；换了目标重新量。雷达单目标跟踪着的用雷达测的速度（velTrack 照样跟着量，丢了雷达锁接得上）
    local now = os.clock()
    local sv = st.stickV
    if not sv or sv.em ~= best.em then
      sv = { em = best.em }
      st.stickV = sv
    end
    local vT
    if G.velTrack then vT = G.velTrack(sv, best.p, now, 1500)
    else
      sv.p, sv.t, sv.v = best.p, now, sv.v or V()
      vT = sv.v
    end
    best.radar = rdl ~= nil and rdl.em == best.em
    if best.radar and rdl.v then vT = rdl.v end
    -- 照真弹道飞的炮（12-19 起固定翼的航炮也是，AirDefs 的 mv）：按服务器同一条弹道解算（AD.gunSolve：出膛带着自己飞机的速度、
    --   空气阻力掉速、真重力往下掉）——炮口该朝哪个方向打才落在目标将来的位置，提前量圈画在那个方向上、目标那么远处；
    --   机头的「+」压上去（炮顺着机头打）就打得中。真机的平显上那个提前量光环也是这么算的（雷达测距 + 弹道表）
    if gw.real then
      local d = st.d
      local o = d.gunPos and (st.cf * CFrame.new(d.gunPos)).Position or p0
      local dir, tof = AD.gunSolve(o, st.vel or V(), best.p, vT, gw, AD.G_REAL)
      best.tof = tof
      best.lead = o + dir * best.dist
      return best
    end
    local vr = vT - (st.vel or V())
    local t = best.dist / gw.speed
    local lead = best.p
    for _ = 1, 2 do
      lead = best.p + vr * t
      t = (lead - p0).Magnitude / gw.speed
    end
    best.lead = lead + V(0, 0.5 * workspace.Gravity * 0.08 * t * t, 0)   -- 炮弹的下坠（服务器的 gscale 0.08）
    return best
  end
  -- 战雷式鼠标瞄准（用户 11-24：「飞机锁定敌目标改成战雷一模一样的 包括投弹以及各方面操作细节和手感」）：
  --   鼠标转的是想去的方向（屏幕正中的小圈），镜头顺着它看，教官自动压坡度、拉杆把机头追过去（机头的「+」在画面里跟着走）；
  --   按着 W / S / A / D / Q / E 就是直接操纵（松开教官又追回鼠标那里）；按住 C 自由看（飞机照旧往鼠标那里飞）。
  --   M 切换：战雷鼠标瞄准 ↔ 纯键盘驾驶（用户 11-21 要的那一套：鼠标只转视角）
  -- 11-24 夜（「我不想让准心控制飞机飞行方向」）一度默认纯键盘驾驶；11-27 用户又要「目前飞机机头朝向会影响我的准心位置 这个也改一下
  --   不要影响我的视角位置 驾驶飞机时我也要有自由准心」——纯键盘时镜头钉在机身上、准心就是机头。默认改回战雷鼠标瞄准（准星自由、镜头跟着鼠标、
  --   地平线水平），设置「固定翼操纵」里能换纯键盘（存档），飞行中按 M 也能换（一并存进设置）
  -- 11-28 用户「默认飞机不要准心控制吧 就键盘控制」：默认又是纯键盘（Settings.lua 的默认值；设置还没读到时也按纯键盘）
  local mouseAim = G.airMouseAim ~= false   -- 12-06 起默认战雷鼠标瞄准（设置还没读到时也按它）
  G.flyMouseAim = function(v, fromPrefs)
    if v ~= nil then
      mouseAim = v == true
      G.airMouseAim = mouseAim
      if not fromPrefs and G.setPref then G.setPref("airAim", mouseAim and "mouse" or "kb") end
    end
    return mouseAim
  end
  -- 自由视角（用户 11-26 晚：「自由视角不要因为飞机的机动动作而影响 然后 自由视角的移动改成鼠标右键拖动」）：
  --   按住右键（战雷鼠标瞄准时 C 也行）拖动——看的是世界里的一个方向（方位、俯仰），飞机怎么滚、怎么拉都不带着它转；地平线是平的；
  --   松开 0.35 秒滑回追尾镜头。原来鼠标一动就绕着飞机转（跟着机身坐标走，飞机一滚画面也滚），2.5 秒不动才回去
  flStart = function(by)
    if not st or st.fl then return end
    local lk = cam.CFrame.LookVector
    st.fl = { by = by, yaw = math.atan2(-lk.X, -lk.Z), pitch = math.asin(clamp(lk.Y, -1, 1)) }
  end
  flStop = function()
    if not st then return end
    -- 纯键盘驾驶、在地上：右键拖到哪，松开镜头就停在哪（不滑回机头，用户 11-28）；战雷鼠标瞄准在空中照旧回到准星圈
    if st.fl and st.fl.by == "rmb" and (not mouseAim or st.ground) and st.pilot and not st.uav then
      st.kbLook = { yaw = st.fl.yaw, pitch = st.fl.pitch }
    end
    st.fl = nil
  end
  G.flyFreeLook = function(on) if on then flStart("rmb") else flStop() end end   -- 测试用
  -- 战雷的投弹（用户 11-24：「……包括投弹以及各方面操作细节和手感」）：Shift + B 投弹数量（单投 → 双投 → 齐投，整局记着）；
  --   F7 轰炸瞄准镜（战雷的「轰炸机视角」）；中键（选着炸弹时）在镜头中心对着的地面标目标点（战雷的「兴趣点」）：落点走到目标点自动投
  --   （航向偏太多这一趟不投）。画面在 Bombsight.lua，地上的红方框在 Marks.lua
  local bombSeries = 1   -- 1 单投、2 双投、0 齐投（这种炸弹全部，一枚接一枚）
  G.flyBombSeries = function(v) if v ~= nil then bombSeries = v end return bombSeries end
  local SERIES_GAP = 0.05   -- 齐投一枚接一枚的间隔（秒，跟服务器 Air.lua 的 BOMB_GAP 一样；12-03「投弹间隔太长」0.08 → 0.05）
  -- 鼠标瞄准方向（用户：准星也要能控制飞行方向，WASD 也不要动）：固定翼的鼠标想去的方向；光电吊舱、飞出作战区时自动驾驶也用它
  local function autoDir() return (CFrame.Angles(0, st.aimYaw, 0) * CFrame.Angles(st.aimPitch, 0, 0)).LookVector end
  -- 镜头跟着机身（用户 11-21：飞机的飞行方向标志动来动去，应该固定位置）：原来镜头顺着鼠标瞄准方向看（战雷那样），
  --   机头前方的全息标记跟着机头在画面里到处跑；现在镜头钉在机身后上方、顺着机头看——标记一直在屏幕正中，
  --   鼠标推的是准星圈（想去的方向），飞机转过去、圈子回到标记上。镜头的上方：地平线跟着坡度歪三成；
  --   大坡度、倒飞、快竖直时慢慢变成整个跟着机身（不然翻筋斗过顶那一下画面整个翻过来）
  local function jetCamBasis()
    local cf = st.cf
    local fwd = cf.LookVector
    local kw = st.camUpK or (1 - math.clamp(G.camRollK or 0, 0, 1))
    local upC = V(0, 1, 0) * kw + cf.UpVector * (1 - kw)
    local rt = fwd:Cross(upC)
    if rt.Magnitude < 1e-3 then rt = cf.RightVector end
    rt = rt.Unit
    return fwd, rt:Cross(fwd).Unit, rt
  end
  -- 准星圈只能在机头前方一个椭圆里（左右 32°、上下 22°，屏幕上一直看得见）：推到边上就是一直往那边满舵转，松开飞机转过去、圈子回到标记上
  local AIM_X, AIM_Y = rad(32), rad(22)
  local function clampAim(a)
    local fwd, up, rt = jetCamBasis()
    local x, y, z = a:Dot(rt), a:Dot(up), a:Dot(fwd)
    local ax, ay
    if z > 0.05 then
      ax, ay = math.atan2(x, z), math.atan2(y, z)
      local e = (ax / AIM_X) ^ 2 + (ay / AIM_Y) ^ 2
      if e <= 1 then return a end
      ax, ay = ax / math.sqrt(e), ay / math.sqrt(e)
    else   -- 跑到身后去了：落到椭圆边上同一个方向
      local ph = (math.abs(x) + math.abs(y) > 1e-4) and math.atan2(y, x) or math.pi / 2
      ax, ay = AIM_X * math.cos(ph), AIM_Y * math.sin(ph)
    end
    return (fwd + rt * math.tan(ax) + up * math.tan(ay)).Unit
  end
  local function setAim(a)
    st.aimYaw, st.aimPitch = math.atan2(-a.X, -a.Z), math.asin(clamp(a.Y, -1, 1))
  end
  -- 准星圈画在哪：鼠标给的方向（飞控让航迹对准它）往机身上方抬一个平飞迎角——平飞时机头就比航迹高这么多，
  --   圈子正好压在机头的全息标记上（不然一直在标记下面一点，看着像飞机没往标记那里飞）
  local function aimRingDir()
    local a = autoDir()
    if st.d.kind ~= "jet" or st.ground then return a end
    local trim = math.min(rad(6), (st.d.stall / math.max(st.spd, st.d.stall)) ^ 2 * rad(st.d.aoaMax or 24))
    local u = st.cf.UpVector - a * a:Dot(st.cf.UpVector)
    if u.Magnitude < 1e-3 then return a end
    return (a * math.cos(trim) + u.Unit * math.sin(trim)).Unit
  end
  G.flyAimRingDir = function() return st and aimRingDir() end   -- 测试用
  -- 瞄准 / 挑目标的方向：固定翼是鼠标瞄准方向（手机上是机头），直升机是镜头（鼠标瞄机头炮塔）
  local function aimDirNow()
    if st.d.kind == "jet" then return (G.mobile or not st.uav) and st.cf.LookVector or autoDir() end   -- 有人开的固定翼：机头（WASD 飞，没有准心）
    -- 12-06（用户「右键摁住屏幕推动视角」「直升机机炮跟着准心」）：直升机自由看（按住右键 / C）时准心停在按下那一刻——
    --   机头、炮塔、瞄准点都不跟着镜头转（原来机头停住了，炮塔还跟着镜头中心转）
    if st.freeLook then return (CFrame.Angles(0, st.freeLook[1], 0) * CFrame.Angles(st.freeLook[2], 0, 0)).LookVector end
    return cam.CFrame.LookVector
  end
  G.flyAimDir = function() return st and aimDirNow() end   -- 测试用
  -- 光电吊舱看着的方向（世界方向，鼠标转）；瞄准、挑目标用的方向：开着光电就是吊舱，不然是鼠标瞄准方向
  local function eoDir() return (CFrame.Angles(0, st.eoYaw or 0, 0) * CFrame.Angles(st.eoPitch or 0, 0, 0)).LookVector end
  local function lookDir() return st.eo and eoDir() or aimDirNow() end
  -- 吊舱瞄准（用户 12-01「把吊舱瞄准给做了」「自己查战雷数据」）——照战雷的瞄准吊舱：
  --   · 稳定在地面点（AREA）：挪鼠标时瞄准点跟着挪，松开鼠标吊舱一直盯着那个地面点（飞机飞过去它跟着转）——原来只稳定方向，地面一直往后滑
  --   · 锁车跟踪（POINT）：十字对着车 / 船 / 飞机按 Y（或右键），框套住它、跟着它走；再按一下回到 AREA；一挪鼠标也回到 AREA（按新的点）
  --   · 转角限制：固定翼机腹的吊舱看不到机翼平面往上 20° 以外（压大坡度背着目标、拉起来就被机身挡住）；直升机机头的光电球左右 ±115°、上 25°、下 75°。
  --     超了画面停在边上、写 GIMBAL；中间被山 / 房子挡住写 MASK；太远（8.5 公里外）写 RANGE——这时激光照不到；锁车跟踪丢了 2 秒退回 AREA
  --   · 激光照射（战雷：激光弹要吊舱一直照着）：选着激光制导弹、或者自己的激光弹在飞时，每 0.1 秒把照射点报给服务器（Air.lua op = "lase"）；
  --     激光弹（GBU-12、雷石-2、地狱火、AKD-10、旋风）只往照射点飞，照不到就不再修正——战雷那样转弯出了转角、被山挡住弹就飞丢
  --   · 卫星制导（JDAM、SDB、雷石-6）：投的那一刻按吊舱的瞄准点（没有就按兴趣点、准心）的坐标飞，不追着车跑；
  --     电视 / 红外成像弹（AGM-65、KD-88）和指令弹：吊舱锁着车，导引头 / 瞄准具就咬它（交接）
  --   · 没开吊舱、锁着目标（选激光弹时自动锁的那个）也照：吊舱 / 光电球自己对着它照（直升机打地狱火不开吊舱照样能用，只是同样受转角、遮挡管）
  -- 吊舱的这些都放在一张表里（Fly.new 这个大函数的局部变量快到 Luau 的 200 个上限了）
  local PD = { R = 24000,   -- 激光照射 / 吊舱跟踪最远（格，约 8.5 公里；同吊舱画面看得到的距离）
    UPJ = math.rad(20), AZH = math.rad(115), UPH = math.rad(25), DNH = math.rad(-75), ray = RaycastParams.new() }
  PD.ray.FilterType = Enum.RaycastFilterType.Exclude
  function PD.eye()   -- 吊舱 / 光电球在哪（同吊舱画面的镜头位置）
    local dd = st.d
    if dd.eoPos then return (st.cf * CFrame.new(dd.eoPos)).Position end   -- 型号表写了瞄准具位置的（OH-58D 桅顶瞄准球在旋翼上面：躲在山脊后面露个球就能看）
    if dd.kind == "jet" then return (st.cf * CFrame.new(0, -dd.H * 0.5 - 0.6, -dd.L * 0.12)).Position end
    return (st.cf * CFrame.new(0, -dd.H * 0.3, -dd.L * 0.5 - 0.8)).Position
  end
  -- 这个方向吊舱转得过去不：转得过去返回 true、原方向；转不过去返回 false、停在边上的方向（机体坐标里夹方位、俯仰）
  function PD.limit(dir)
    local l = st.cf:VectorToObjectSpace(dir)
    local el = math.asin(clamp(l.Y, -1, 1))
    local az = math.atan2(l.X, -l.Z)
    local el2, az2 = el, az
    if st.d.kind == "jet" then
      el2 = math.min(el, PD.UPJ)
    else
      el2 = clamp(el, PD.DNH, PD.UPH)
      az2 = clamp(az, -PD.AZH, PD.AZH)
    end
    if el2 == el and az2 == az then return true, dir end
    local c = math.cos(el2)
    return false, st.cf:VectorToWorldSpace(V(c * math.sin(az2), math.sin(el2), -c * math.cos(az2)))
  end
  function PD.setDir(dir)   -- 吊舱方向记成鼠标转的角度（接着从这儿挪）
    st.eoYaw = math.atan2(-dir.X, -dir.Z)
    st.eoPitch = clamp(math.asin(clamp(dir.Y, -1, 1)), -1.56, 0.35)
  end
  -- 交战区四周看不见的墙（HoggarBuild 的 Bounds：拦坦克的，碰撞开着、射线打得到）：瞄准射线、吊舱视线都穿过去
  --   （12-03 合并后吊舱测试测出来的：飞机在交战区外面往里看，十字打到 2000 多格高的墙上，吊舱瞄准点定在半空）。同 Drive.lua rayEx 的 G.boundsFolder
  function PD.bounds()
    if not (G.boundsFolder and G.boundsFolder.Parent) then
      G.boundsFolder = nil
      local m = workspace:FindFirstChild("Map")
      local sc = m and m:FindFirstChild("Scenery")
      local hg = sc and sc:FindFirstChild("Hoggar")
      G.boundsFolder = hg and hg:FindFirstChild("Bounds") or nil
    end
    return G.boundsFolder
  end
  -- 直升机机炮的火控（下面每帧那段用）：没写转动范围的炮塔按这个；跟踪着的目标离准心几度以内炮随动过去
  local GUN_TUR0 = { -110, 110, -60, 11 }
  local GUN_SLAVE_COS = math.cos(rad(3))
  -- 炮弹从炮口 o 朝 dir 打出去落在哪（照真弹道一步步积分，同服务器 Ents.lua；碰到地面 / 车 / 房子为止）：
  --   返回 落点、飞了几秒、是不是在弹的寿命里落了地（没落地：往天上打 / 超出有效射程，落点是弹飞到头那一点）
  local impParams = RaycastParams.new()
  impParams.FilterType = Enum.RaycastFilterType.Exclude
  local function shotImpact(o, v0, life, drag, g, rk)   -- rk：火箭弹的飞法（AirDefs.RKT 的一行）——给了就照 AirDefs.rocketStep 走
    local ex = { G.viewFolder, st.em }
    if me.Character then table.insert(ex, me.Character) end
    local bf = PD.bounds()
    if bf then table.insert(ex, bf) end
    impParams.FilterDescendantsInstances = ex
    local p, v = o, v0
    local DT = 1 / 30
    local t = 0
    local ray = G.rayFar or function(a, b, c) return workspace:Raycast(a, b, c) end
    local last, lastT, n = o, 0, 0   -- 上一条射线打到哪了（射线四步打一条弦：0.13 秒的弧和弦差不到 0.1 格）
    while t < life do
      local np, nv
      if rk then np, nv = AD.rocketStep(p, v, DT, rk, t) else np, nv = AD.shellStep(p, v, DT, drag, g) end
      t += DT
      n += 1
      local gy = math.max(ground(np.X, np.Z), 0)
      if np.Y - gy >= 90 then   -- 离地还高：不用打射线
        last, lastT = np, t
      elseif n % 4 == 0 or np.Y <= gy then   -- 贴着地面飞的这一段才打（车、房子、真地形）
        local seg = np - last
        local res = ray(last, seg, impParams)
        if res then
          local k = (res.Position - last).Magnitude / math.max(seg.Magnitude, 1e-3)
          return res.Position, lastT + (t - lastT) * k, true
        end
        if np.Y <= gy then return V(np.X, gy, np.Z), t, true end
        last, lastT = np, t
      end
      p, v = np, nv
    end
    return p, t, false
  end
  local function gunImpact(o, dir, w)
    return shotImpact(o, (st.vel or V()) + dir * w.speed, (w.life or (w.range / w.speed)) + 0.2, w.real and w.drag or nil,
      w.real and AD.G_REAL or (workspace.Gravity * 0.55 * 0.08))
  end
  G.flyGunImpact = function(o, dir, w) return gunImpact(o, dir, w) end   -- 测试用
  function PD.sees(eye, p, em)   -- 吊舱看得见这一点不（中间没被地形、房子挡住；车、飞机、看不见的墙不算挡）
    local ex = { G.viewFolder, st.em }
    if me.Character then table.insert(ex, me.Character) end
    if em then table.insert(ex, em) end
    local bf = PD.bounds()
    if bf then table.insert(ex, bf) end
    PD.ray.FilterDescendantsInstances = ex
    local to = p - eye
    if to.Magnitude < 1 then return true end
    local res = G.rayFar and G.rayFar(eye, to, PD.ray) or workspace:Raycast(eye, to, PD.ray)
    return res == nil or (res.Position - p).Magnitude < 14
  end
  function PD.area(tg)
    tg.p = tg.viewP or tg.p
    tg.em, tg.id, tg.viewP = nil, nil, nil
  end
  function PD.camera()
    local eye = PD.eye()
    local dir = eoDir()
    if st.tgp and not st.tgpSlew then
      local to = (st.tgp.viewP or st.tgp.p) - eye
      if to.Magnitude > 1 then dir = to.Unit end
    end
    local ok, limited = PD.limit(dir)
    st.eoGim = not ok
    if not ok then dir = limited end
    PD.setDir(dir)
    cam.CFrame = CFrame.lookAt(eye, eye + dir * 100)
  end
  -- 相对机头的方位 / 俯仰（不稳定的时候吊舱跟着机体走；机体的滚转不带进来——画面的地平线照旧是平的）
  function PD.relFrom(dir)
    local lk = st.cf.LookVector
    local ya = math.atan2(-lk.X, -lk.Z)
    local pa = math.asin(clamp(lk.Y, -1, 1))
    st.eoAz = angDiff(ya, math.atan2(-dir.X, -dir.Z))
    st.eoEl = clamp(math.asin(clamp(dir.Y, -1, 1)) - pa, -1.6, 0.6)
  end
  -- 倍率范围（战雷官方更新日志：卡-52 炮手镜 10.5～147.3 倍、虎 9.2～131.5 倍）；Roblox 镜头视场最小 1°，70° 的基准视场最多放到 70 倍；
  --   没查到的：固定翼吊舱 2～24 倍、直升机 3～40 倍（估）
  PD.ZR = { ka52 = { 10.5, 147.3 }, tiger = { 9.2, 131.5 } }
  function PD.zr()
    local r = st and st.d and (PD.ZR[st.d.id] or ((st.d.kind == "jet") and { 2, 24 } or { 3, 40 })) or { 2, 24 }
    return { r[1], math.min(r[2], 70) }
  end
  -- 十字下面（或旁边几格的地面跟踪门里）的那辆车；wide：再放宽到画面上离十字最近、看得见的那辆（已经稳定在地面点、第二下锁车时）
  function PD.pick(wide)
    local em = st.aimEnt
    -- The cursor is over the rendered vehicle, which can trail its network root.
    if G.viewRay then
      local p, visible = G.viewRay(cam.CFrame.Position, cam.CFrame.LookVector, PD.R)
      if visible and PD.sees(PD.eye(), p, visible) then em = visible end
    end
    if not (em and em.Parent) and st.aimHit and st.aimPt then em = PD.near(st.aimPt) end   -- 跟踪门：十字落在车旁几格（半截在坡后）也锁这辆
    if wide and not (em and em.Parent) then em = PD.nearScreen() end   -- 12-03「吊舱锁定不太好对准」：画面上离十字最近、看得见的那辆车（屏幕上的跟踪框）
    return (em and em.Parent) and em or nil
  end
  function PD.track(em)
    local root = em:FindFirstChild("Root")
    local view = G.views and G.views[em]
    st.tgp = { p = root and root.Position or st.aimPt, viewP = view and view.cf and view.cf.Position,
      em = em, id = em:GetAttribute("EntId"), maskT = 0 }
    if G.toast then G.toast(T("eo.point"), "info") end
  end
  -- 瞄准具稳定（战雷「Sight stabilization」，同一个键；官方：「对着车按：光学跟踪这辆车；对着地面按：十字相对地面稳定」，
  --   玩家描述的循环：按一下稳定、再按一下锁车、第三下放开）——
  --   没稳定：十字下面是车 → 跟踪这辆车；不是 → 稳定在地面这一点
  --   稳定在地面点：十字下面 / 旁边有车 → 改成跟踪这辆车；没有 → 放开
  --   跟着车：放开（吊舱接着跟着机体走，保持现在相对机头的角度）
  function PD.stab()
    if not st or not st.eo then return false end
    local tg = st.tgp
    if tg and not tg.em then
      local em = PD.pick(true)
      if em then
        PD.track(em)
        return true
      end
    end
    if tg then
      PD.relFrom(cam.CFrame.LookVector)
      st.tgp = nil
      if G.toast then G.toast(T("eo.stabOff"), "info") end
      return true
    end
    return PD.lock()
  end
  -- 锁：十字下面是车 → 点跟踪；不然稳定在地面那一点（区域）。已经跟着车再调它（直接调的老入口）：改成稳定在地面点
  function PD.lock()
    if not st or not st.eo then return false end
    local tg = st.tgp
    if tg and tg.em then
      PD.area(tg)
      if G.toast then G.toast(T("eo.area"), "info") end
      return true
    end
    local em = PD.pick(false)
    if em then
      PD.track(em)
    else
      if st.aimPt and st.aimHit then st.tgp = { p = st.aimPt, maskT = 0 } end
      if G.toast then G.toast(T("eo.noPoint"), "info") end
    end
    return true
  end
  -- 战雷「取消目标点」：兴趣点和吊舱的稳定点一起取消（开着吊舱：吊舱接着跟着机体走）
  function PD.poiOff()
    if not st or not st.pilot then return end
    if st.tgp and st.eo then PD.relFrom(cam.CFrame.LookVector) end
    st.poi, st.tgp, st.ccrpArm, st.ccrpRelT, st.poiCcrp = nil, nil, nil, nil, nil
    if G.toast then G.toast(T("air.poiOff"), "info") end
  end
  G.flyPodLock = function() return PD.stab() end   -- 有雷达的飞机 Y 归 Radar.lua，开着吊舱时它转回这里
  G.podEye, G.podRelFrom, G.podZr = PD.eye, PD.relFrom, PD.zr   -- setEO 在 PD 前面定义，经这几个调
  -- 跟踪门（同战雷吊舱的跟踪框有个大小）：瞄准点离哪辆车的判定盒最近、在门里（6 格 + 每公里 1 格），按 Y 就锁那辆
  function PD.near(p)
    local f = workspace:FindFirstChild("Ents")
    if not f then return nil end
    local best, bd = nil, 6 + (p - workspace.CurrentCamera.CFrame.Position).Magnitude * 0.001
    for _, m in ipairs(f:GetChildren()) do
      local r = m ~= st.em and m:GetAttribute("EntId") ~= nil and not m:GetAttribute("Wreck") and m:FindFirstChild("Root")
      if r and r:IsA("BasePart") then
        local lp = r.CFrame:PointToObjectSpace(p)
        local h = r.Size / 2
        local dd = (lp - Vector3.new(math.clamp(lp.X, -h.X, h.X), math.clamp(lp.Y, -h.Y, h.Y), math.clamp(lp.Z, -h.Z, h.Z))).Magnitude
        if dd < bd then best, bd = m, dd end
      end
    end
    return best
  end
  -- 屏幕上的跟踪框（12-03 用户「目前吊舱锁定不太好对准」）：五公里外一辆车在画面上就几个像素，十字很难正好压在上面——
  --   按 Y 时十字没打中车、地面跟踪门里也没有，就找画面上离十字最近、在框里（屏幕高的 6%，至少 28 像素）、吊舱看得见的那辆
  function PD.nearScreen()
    local f = workspace:FindFirstChild("Ents")
    if not f then return nil end
    local vp = cam.ViewportSize
    local c = Vector2.new(vp.X / 2, vp.Y / 2)
    local best, bd = nil, math.max(28, vp.Y * 0.06)
    local eye = PD.eye()
    for _, m in ipairs(f:GetChildren()) do
      local r = m ~= st.em and m:GetAttribute("EntId") ~= nil and not m:GetAttribute("Wreck") and m:FindFirstChild("Root")
      if r and r:IsA("BasePart") and (r.Position - eye).Magnitude < PD.R then
        local view = G.views and G.views[m]
        local p = view and view.cf and view.cf.Position or r.Position
        local sp, on = cam:WorldToViewportPoint(p)
        if on and sp.Z > 0 then
          local dpx = (Vector2.new(sp.X, sp.Y) - c).Magnitude
          if dpx < bd and PD.sees(eye, p, m) then best, bd = m, dpx end
        end
      end
    end
    return best
  end
  G.flyPodNearScreen = PD.nearScreen   -- 测试用
  function PD.laserW(w) return w ~= nil and w.guide == "laser" end
  function PD.cmdFlying()   -- 自己打出去的半自动指令弹还在飞
    for _, s2 in pairs(G.flyingShots or {}) do
      if s2.my and s2.aw and s2.aw.saclos then return true end
    end
    return false
  end
  function PD.laserFlying()   -- 自己打出去的激光弹还在飞
    for _, s2 in pairs(G.flyingShots or {}) do
      if s2.my and s2.aw and s2.aw.guide == "laser" then return true end
    end
    return false
  end
  -- 激光照射器照战雷（12-04，用户「激光制导导弹跟战雷一样哈 整套机制 从前端到后端」；规则、出处见 AirDefs.LASER）：
  --   · 照射器是个开关（战雷「切换激光照射器」键，这里默认分号 ;，设置里能改）：开着才照、才把照射点报给服务器；原来选着激光弹就自动一直照
  --   · 设置「发射激光制导武器时自动打开照射器」（战雷同名设置，默认开）：发射 / 投弹那一下自动打开，没有瞄准点的话把瞄准点定在准心对着的地方
  --     （战雷的「发射后自动稳定瞄准」）。自动打开的：自己的激光弹都没了 1.5 秒以后自动关掉、自动定的瞄准点一起取消（战雷里关不关没查到，估）
  --   · 照哪：吊舱稳定着的瞄准点 / 跟踪着的车 → 直升机按 Y 锁着的车 → 都没有就跟着准心走（战雷：没有目标点时照射器跟着视线）；
  --     要打在地面 / 目标上（对着天没有光斑），转角、遮挡、距离照旧管；驾束弹（旋风）的光束是个方向，对着天也行
  --   · 发射：激光炸弹随时能投（看见光斑之前是普通炸弹）；驾束弹发射时光束自己打开（它是制导通道，不看那个设置）；
  --     地狱火 / AKD-10：导引头看得见光斑直接跟踪发射，看不见（激光关着）按惯性飞向瞄准点——平显上倒数，快到了提醒开激光；
  --     Kh-29L 这类没有惯性段的：导引头先截获光斑才给发射（战雷里第一下只是定瞄准点、开激光，再按一下才发射）
  --   · 固定翼选着激光弹不再自动挑目标（原来自动锁最近的车、自动照；战雷没有）：自己用准心 / 吊舱对准
  function PD.hasLaser()   -- 这架飞机用得上照射器：挂着激光弹，或者自己的激光弹还在飞
    for _, wid in ipairs(st.wl or {}) do
      if PD.laserW(AD.W[wid]) and left(wid) > 0 then return true end
    end
    return PD.laserFlying()
  end
  function PD.beamNow()   -- 现在用的是驾束弹（选着，或者自己的还在飞）：光束对着天也算
    local wid = storeW()
    local LZ = wid and AD.LASER[wid]
    if LZ and LZ.mode == "beam" then return true end
    for _, s2 in pairs(G.flyingShots or {}) do
      if s2.my and s2.w and AD.LASER[s2.w] and AD.LASER[s2.w].mode == "beam" then return true end
    end
    return false
  end
  function PD.laserSet(on, auto, quiet)
    on = on == true
    if (st.laserOn == true) == on then return end
    st.laserOn, st.laserAuto, st.laserIdleT = on, on and auto == true, nil
    if not quiet and G.toast then G.toast(T(on and "air.laserOn" or "air.laserOff"), "info") end
    if G.airAudioEvent then G.airAudioEvent("switch") end
  end
  G.flyLaser = function() return st ~= nil and st.laserOn == true, st ~= nil and st.lasing == true end   -- 动作栏那一格、平显
  G.flyLaserSet = function(on) if st and st.pilot then PD.laserSet(on, false) end end                     -- 测试 / 手机按钮
  -- 把瞄准点定在准心对着的地方（不开吊舱也行）：对着车 / 车旁边几格 → 跟着那辆车；对着地面 → 地面点；对着天 → 定不上。定上了返回 true
  function PD.mark()
    local em = st.aimEnt
    if not (em and em.Parent) and st.aimHit and st.aimPt then em = PD.near(st.aimPt) end
    if em and em.Parent then
      local root = em:FindFirstChild("Root")
      local view = G.views and G.views[em]
      st.tgp = { p = root and root.Position or st.aimPt, viewP = view and view.cf and view.cf.Position,
        em = em, id = em:GetAttribute("EntId"), maskT = 0, auto = true }
      return true
    elseif st.aimHit and st.aimPt then
      st.tgp = { p = st.aimPt, maskT = 0, auto = true }
      return true
    end
    return false
  end
  -- 照射器现在照着哪（照不到返回 nil）：返回照射点、照着的车的 id
  function PD.spot(beam)
    local eye = PD.eye()
    local function ok(pt, em)
      local to = pt - eye
      return to.Magnitude < PD.R and to.Magnitude > 1 and (PD.limit(to.Unit)) and PD.sees(eye, pt, em)
    end
    local tg = st.tgp
    if tg then
      if tg.mask == nil and tg.p and ok(tg.p, tg.em) then return tg.p, tg.id end
      return nil
    end
    local _, sw = storeW()
    if st.lock and st.lock.pos and st.lock.em and st.lock.em.Parent and (st.lockT or 0) >= ((sw and sw.lockTime) or 1) then
      if ok(st.lock.pos, st.lock.em) then return st.lock.pos, st.lock.id end
      return nil
    end
    if st.aimPt and st.aimHit then
      if ok(st.aimPt, st.aimEnt) then return st.aimPt, st.aimEnt and st.aimEnt:GetAttribute("EntId") or nil end
      return nil
    end
    if beam and st.aimPt then
      local to = st.aimPt - eye
      if to.Magnitude > 1 and (PD.limit(to.Unit)) then return eye + to.Unit * math.min(to.Magnitude, PD.R * 0.98), nil end
    end
    return nil
  end
  function PD.laseSend(spot, sid)
    if spot then
      G.R.Drive:FireServer({ op = "lase", p = spot, id = sid })
      st.lasing, st.laseSpot = true, spot
    elseif st.lasing then
      G.R.Drive:FireServer({ op = "lase" })
      st.lasing = false
    end
  end
  -- 按下发射 / 投弹键时激光弹这一下怎么办。返回：发不发、惯性段飞向的点（没有 nil）
  function PD.laserFire(wid)
    local LZ = AD.LASER[wid] or AD.LASER.agm114
    local beam = LZ.mode == "beam"
    local auto = beam or not G.autoLaserOff
    local marked, turnedOn = false, false
    -- 12-06（用户「激光制导没法跟着准心飞」）：导弹不再在发射那一下把瞄准点钉死在准心当时对着的地方——没开吊舱稳定、没按 Y 锁车时，
    --   照射器一直跟着准心走（PD.spot 的最后一档：准心打到的地面 / 车），挪准心导弹跟着拐（导引头视场 ±30° 以内）。
    --   激光炸弹照旧钉住（投完要拉起、转弯，准心早就不在目标上了）
    if auto and LZ.bomb and not st.tgp and not (st.lock and st.lock.em) then marked = PD.mark() end
    if auto and not st.laserOn then
      PD.laserSet(true, true, true)
      turnedOn = true
    end
    local spot, sid = nil, nil
    if st.laserOn then spot, sid = PD.spot(beam) end
    if spot then PD.laseSend(spot, sid) end   -- 这一下就报上去：服务器收到发射的时候光斑已经在了
    if LZ.bomb then
      if not st.laserOn and G.toast then G.toast(T("eo.noLase"), "info") end
      return true
    end
    if beam then
      if not spot then G.toast(T("air.needBeam"), "info") return false end
      return true
    end
    local eye = st.cf.Position
    local sees = spot ~= nil and AD.laserSees(LZ, eye, st.cf.LookVector, spot, (spot - eye).Magnitude)
    if LZ.loal then
      if sees then return true end
      local pt = (st.tgp and st.tgp.p) or (st.lock and st.lock.pos) or (st.aimHit and st.aimPt) or nil
      if not pt then G.toast(T("air.needAim"), "info") return false end
      return true, pt   -- 没开激光：惯性发射（平显那一行写「惯性」和倒数，快到了闪「开启激光照射」）
    end
    -- 没有惯性段的（Kh-29L）：导引头先截获光斑
    if (marked or turnedOn) and spot then G.toast(T("air.laserSet"), "info") return false end   -- 战雷：第一下只是定瞄准点、开激光
    if sees then return true end
    G.toast(T(st.laserOn and "air.needLaser" or "air.needLaserOn"), "info")
    return false
  end
  G.flyTgp = function() return st and st.tgp, st and st.lasing end   -- 平显（WtFlight.lua）画吊舱瞄准点用
  -- 平显 / 吊舱页面要的激光那几样：has 用得上照射器、on 开着、lasing 真照着、key 开关键的名字；
  --   m / tti / wid：自己最先打出去、还在飞的那枚激光弹的状态（iog 惯性 / trk 跟踪 / lost 丢了）、还有几秒到、型号；
  --   alert：惯性飞着的那枚 5 秒以内就到了、激光还没照上——提醒「打开激光」（战雷：约五秒前提醒）
  PD.info = {}
  PD.KEYTXT = { Semicolon = ";", Quote = "'", Comma = ",", Period = ".", LeftBracket = "[", RightBracket = "]", Equals = "=", Minus = "-" }   -- 动作栏那一格上写的键名
  G.flyLaserInfo = function()
    local I = PD.info
    if not st then I.has = false return I end
    local kc = (G.airKeys and G.airKeys.laser) or Enum.KeyCode.Semicolon
    I.has, I.on, I.lasing, I.key = PD.hasLaser(), st.laserOn == true, st.lasing == true, PD.KEYTXT[kc.Name] or kc.Name
    I.m, I.tti, I.wid, I.alert = nil, nil, nil, false
    local first = nil
    for _, s2 in pairs(G.flyingShots or {}) do
      if s2.my and s2.aw and s2.aw.guide == "laser" and s2.lsr and (not first or (s2.t or 0) < (first.t or 0)) then first = s2 end
    end
    if first then
      local goal = (first.lsr == "iog" and first.lsrP) or (st.tgp and st.tgp.p) or st.laseSpot or first.lsrP
      I.m, I.wid = first.lsr, first.w
      if goal and first.p and first.v and first.lsr ~= "lost" then I.tti = (goal - first.p).Magnitude / math.max(first.v.Magnitude, 1) end
      I.alert = first.lsr == "iog" and not I.lasing and I.tti ~= nil and I.tti <= 5
    end
    return I
  end
  -- 红外空空弹的导引头（12-05 照战雷官方文档「Infrared Missiles in War Thunder」）：
  --   选上弹导引头是关的——按 R（手机上的 R 键）开：先冷却 AD.IR.warm 秒（圈常亮、没声音），冷却完圈一闪一闪、嗡嗡响，这时小圈压到目标上、
  --   够近、方位对，立刻锁上（实心红圈、变调）——没有「锁定进度」；再按一下关（关了再开 = 丢掉现在咬住的、重新找）；
  --   通电 AD.IR.work 秒自己关；换弹、打出去一枚以后也关（下一枚要再开）
  function PD.seekToggle(on)
    if not st then return end
    if on == nil then on = not st.seekOn end
    st.seekOn = on == true
    st.seekT = os.clock()
    st.seekW = st.wl[st.wi]
    st.lock, st.lockT = nil, 0
    if G.airAudioEvent then G.airAudioEvent("switch") end
  end
  -- 导引头现在的状态：off 关着 / warm 冷却中 / on 能用；顺手把该关的关掉（换了弹、通电太久）
  function PD.seekState(w)
    if not (st and st.seekOn) then return "off" end
    local tn = os.clock()
    -- 换了弹、通电太久、这种弹打光了（挂架上没有弹，就没有导引头可开）：关掉
    if st.seekW ~= st.wl[st.wi] or tn - (st.seekT or tn) > AD.IR.work or left(st.seekW) <= 0 then
      st.seekOn = false
      return "off"
    end
    return (tn - (st.seekT or tn) >= AD.IR.warm) and "on" or "warm"
  end
  G.flySeeker = function(on)   -- 测试 / 手机用：开（true）、关（false）、不给就是看一眼；返回现在的状态
    if not st then return "off" end
    local _, w = storeW()
    if on ~= nil and irAam(w) then PD.seekToggle(on) end
    return PD.seekState(w)
  end
  -- 被我的红外导引头咬着的那架放了热诱弹（Fx.lua 转过来；官方文档：「你会看到导引头的圈挪到诱弹上去」）：
  --   同服务器对飞着的弹那一套判断（AirDefs.flareHit）——骗走了就丢锁，瞎一会儿（追着诱弹）再重新找
  G.flyOnFlares = function(ev)
    if not (st and st.lock and st.lock.em and ev and st.lock.id == ev.id) then return end
    local wid, w = storeW()
    if not irAam(w) or typeof(ev.p) ~= "Vector3" then return end
    local root = st.lock.em:FindFirstChild("Root")
    if not root then return end
    local dd = AD.D[st.lock.em:GetAttribute("Model") or ""]
    local r = AD.flareHit(w, wid, st.cf.Position, ev.p, root.CFrame.LookVector, (typeof(ev.v) == "Vector3") and ev.v or Vector3.zero,
      st.lock.em:GetAttribute("Thr"), AD.irK(dd))
    if r then
      st.lock, st.lockT = nil, 0
      st.seekBlindT = os.clock() + ((r == "susp") and AD.FLARE.susp or 1.5)
    end
  end
  G.flySeekerSkipWarm = function(sec) if st and st.seekOn then st.seekT = os.clock() - (sec or AD.IR.warm) end end   -- 测试用：不等冷却（sec：当它已经开了这么久）
  local function pickTarget(w, skip)
    local best, bs = nil, math.huge
    if irAam(w) then   -- 红外空空弹：只截获导引头小圈里的（导引头指哪看哪；没随动雷达、没头盔的要先把机头前的小圈压到目标上）
      local ax = seekAxis(w)
      local cr = math.cos(seekR(w))
      for _, c in ipairs(candidates(w)) do
        if c.id ~= skip and (c.sun or inCone(w, c)) then
          local dd = ax:Dot(c.dir)
          if dd > (c.sun or cr) then
            local sc = c.sun and -1 or (1 - dd + c.dist / 200000)   -- 太阳比什么飞机都亮：进了它那个角度圈就被拉过去
            if sc < bs then best, bs = c, sc end
          end
        end
      end
      return best
    end
    local want = lookDir()
    for _, c in ipairs(candidates(w)) do
      if inCone(w, c) and c.id ~= skip then
        local s = 1 - want:Dot(c.dir) + c.dist / 20000
        if s < bs then best, bs = c, s end
      end
    end
    return best
  end
  -- 雷达弹照战雷手动锁（用户 11-27 定的）：不再「选了雷达弹就自动锁最近的」——雷达屏上的目标 R 选中（st.rdSel，屏上「|—|」），
  --   Y 锁定进雷达的单目标跟踪（STT：Radar.lua 的 st.rdLock）、再按一下解锁；锁着时 R 换成屏上的下一个（用户 11-29 去掉 Alt 以前是 Alt+F / Alt+T）。红外弹、空地弹、炸弹照旧自动挑
  --   **雷达锁定跟所选武器脱钩**（战雷那样）：STT 是雷达自己的，选什么弹都能锁；雷达弹的锁（st.lock）就锁雷达跟踪着的那架（或者 TWS 里指定的航迹），
  --   红外弹的导引头跟着雷达指（雷达锁着的在导引头视场里就先咬它），机炮的提前量优先算雷达锁着的（gunStick）
  --   手机还没有锁定键（第 7 步加：点亮点选、按钮锁）：R 选中就锁
  local function radarManual(w) return st ~= nil and st.rd ~= nil and w ~= nil and w.kind == "aam" and w.seeker == "radar" end
  -- 直升机不开吊舱打对地弹（12-02 晚用户「不开吊舱的直升机锁定和战雷不一样」「有时候锁定的地方导弹却去打另一个目标」，用户说「直升机你动一下」）：
  --   照战雷——准星压到车上出一个白框（st.agHover），按 Y 锁它（框跟着它走，锁上变红），再按 Y 解锁；不再自动挑离准星最近的那辆、
  --   也不会锁着锁着自己换成别的车（原来丢了一下就自动挑下一辆，激光跟着照过去、弹就拐去打别的）
  local function heliManual(w) return st ~= nil and st.d.kind == "heli" and w ~= nil and (w.kind == "agm" or (w.kind == "bomb" and w.guided == true)) end
  local function toastT(k, ...) if G.toast then G.toast(T(k, ...), "info") end end
  local function candOf(w, em)
    for _, c in ipairs(candidates(w)) do if c.em == em then return c end end
    return nil
  end
  -- 雷达锁这一架（进 STT）：要在雷达屏上、看得见、在这部雷达的锁定距离里；锁不上返回 false、原因（Lang 键）、参数。
  --   选着雷达弹的话马上接上弹的锁（射程、离轴角够不着的等飞近了下面每帧自己接上）
  local function radarLockOn(em)
    local ok, why, _, _, dist = G.radarSees(st, em)
    if why == "off" then return false, "rd.isOff" end
    if not ok or not (G.radarHas and G.radarHas(st, em)) then return false, "rd.cantSee" end
    local lockR = st.rd.lock * (G.radarRcsK and G.radarRcsK(em, st) or 1)   -- 按它的 RCS（隐身机要近得多才锁得上）
    if dist > lockR then return false, "rd.lockFar", string.format("%.1f", lockR / AD.M / 1000) end
    if not (G.radarStt and G.radarStt(st, em)) then return false, "rd.cantSee" end
    local _, w = storeW()
    if radarManual(w) then
      local c = candOf(w, em)
      if c and inTrack(w, c) then st.lock, st.lockT = c, 0 end
    end
    return true
  end
  G.flyRadarLockOn = function(em)   -- 直接锁这一架（同 Y 锁选中的；测试用）：锁上返回 true
    if not st or not st.rd then return false end
    return (radarLockOn(em))
  end
  -- R 换目标：选着雷达弹、或者雷达锁着（用户 11-29「不要用到alt建」以后没有 Alt+T 了：锁着时 R 把雷达锁换到屏上的下一个，不管选的什么弹）
  --   在雷达屏上选；别的时候按导引头挑。radarKey = true：只在雷达屏上选（测试用，原来的 Alt+T）
  function G.flyNextTarget(radarKey)
    if not st then return end
    local _, w = storeW()
    -- 选着红外空空弹：R 是开 / 关导引头（12-05 照战雷：先开导引头才锁得上，关了再开 = 重新找）；这时雷达换目标先按 Y 解锁再选
    if st.rd and (radarKey == true or radarManual(w) or (st.rdLock ~= nil and not irAam(w))) then
      local lk = st.rdLock
      local cur = (lk and lk.em) or st.rdSel
      local nx = G.radarNext and G.radarNext(st, cur)
      if not nx then
        if not lk then toastT((G.radarOn and not G.radarOn()) and "rd.isOff" or "rd.noTgt") end
        return
      end
      local ok, why, arg = true, nil, nil
      if lk then   -- 锁着：换成下一个（锁不上就留着原来的）
        if nx ~= lk.em then ok, why, arg = radarLockOn(nx) end
      else
        st.rdSel = nx
        if G.mobile then ok, why, arg = radarLockOn(nx) end
      end
      if not ok then toastT(why, arg) end
      return
    end
    if not w or w.kind == "gun" or w.kind == "rkt" then return end
    if irAam(w) then PD.seekToggle() return end
    local c = pickTarget(w, st.lock and st.lock.id)
    st.lock, st.lockT = c, 0
  end
  -- Y（Radar.lua 转过来；原来 Alt+F）：雷达锁着就解锁（还选着它），没锁就锁选中的（没选中的挑屏上离扫描中心最近的）
  function G.flyRadarLock()
    if st and st.eo then PD.stab() return end   -- 开着吊舱：Y 是吊舱的「瞄准具稳定」（战雷一样：稳定 / 锁车 / 放开）
    if not st or not st.pilot or not st.rd then return end
    local lk = st.rdLock
    if lk then
      st.rdSel = lk.em
      if G.radarUnlock then G.radarUnlock(st) end
      local _, w = storeW()
      if st.lock and st.lock.em == lk.em and radarManual(w) then st.lock, st.lockT = nil, 0 end
      toastT("rd.unlock")
      return
    end
    -- 先挑准星附近的（12-01 深夜用户「我要能清晰看见几公里外的目标 并且锁定……那个雷达跟摆设一样」，Radar.lua G.radarAcquire）：
    --   准星 5° 以内有雷达看得见的敌机——就锁它（不用等波束扫到、不用先按 R 选）；没有再照老规矩锁屏上选中的 / 离扫描中心最近的；
    --   屏上也没有：把圈放宽到 12° 再找一次。都没有：说为什么（雷达关着 / 准星附近那架出了万向架、太远、侧着飞被滤掉、贴地）
    local aimD = lookDir()
    local em, whyA = nil, nil
    if G.radarAcquire then em, whyA = G.radarAcquire(st, aimD, 5) end
    if not em and st.rdSel and G.radarHas and G.radarHas(st, st.rdSel) then em = st.rdSel end
    if not em and G.radarNext then em = G.radarNext(st, nil) end
    if not em and G.radarAcquire then
      local w2
      em, w2 = G.radarAcquire(st, aimD, 12)
      whyA = whyA or w2
    end
    if not em then
      local WHY = { off = "rd.isOff", fov = "rd.whyFov", range = "rd.whyRange", notch = "rd.whyNotch", clutter = "rd.whyClutter" }
      toastT(((G.radarOn and not G.radarOn()) and "rd.isOff") or WHY[whyA or ""] or "rd.noTgt")
      return
    end
    st.rdSel = em
    local ok, why, arg = radarLockOn(em)
    if not ok then toastT(why, arg) end
  end
  -- 平显上的目标标记（Client/AirMarks.lua）问：现在按 Y 会锁谁（准星 5° 里雷达看得见的那架；不记「扫到了」，只是看一眼）
  G.flyAimDir = function() return st and lookDir() or nil end
  -- 选中这一架（手机点雷达屏上的亮点用，第 7 步接）：要在雷达屏上
  function G.flyPickTarget(em)
    if not st or not st.rd or not (G.radarHas and G.radarHas(st, em)) then return false end
    st.rdSel = em
    return true
  end

  -- 武器能不能用：开战以后；试驾（训练场，模型的 TestDrive 属性）什么时候都能打靶——真游戏开着匹配，机库里试驾时这一局还在「匹配中」
  local function weaponsHot()
    return not G.S or G.S.phase == "battle" or (st and st.em and st.em:GetAttribute("TestDrive") == true)
  end
  local function setTrig(on)
    -- 航炮声：按住扳机就一直响（循环一小段起爆声，一圈一发），打光了就停
    local loud = on and (st.gunAmmo or 0) > 0 and weaponsHot()
    if G.gunLoop and loud ~= (st.gunSnd == true) then
      st.gunSnd = loud
      G.gunLoop("me", st.d.gun, nil, loud)
    end
    if st.trig == on then return end
    st.trig = on
    G.R.Drive:FireServer({ op = "trig", on = on, aim = st.aimPt, stk = st.stick ~= nil })
  end

  -- aimAt：CCRP 自动投弹给的目标点（制导炸弹照这个坐标飞，像杰达姆；不管锁没锁别的）；投出去了返回 true
  local function fireStore(wid, w, aimAt)
    local t = os.clock()
    if t < st.nextFire or left(wid) <= 0 then return false end
    if not weaponsHot() then G.toast(T("air.notYet"), "info") return false end
    local locked = (not aimAt) and st.lock and st.lockT >= (w.lockTime or 1)
    if locked and st.lock.out and w.kind ~= "rkt" then G.toast(T("air.outCone"), "info") return false end   -- 出了发射角度：锁着也不能打（菱形是黄的）
    -- 没锁就打（用户 11-28 夜「然后有的导弹不需要雷达锁定就能发射吧」，照战雷）：主动雷达弹（w.act）「疯狗」打出去，飞一段自己开导引头找；
    --   红外弹打出去自己盯着前方找（服务器 Air.lua searchFor）；半主动雷达弹要发射机的雷达一直照着——没有雷达锁不让打
    if w.kind == "aam" and not locked then
      if w.seeker == "radar" and not w.act then G.toast(T("air.needRadar"), "info") return false end
      if w.seeker == "radar" then G.toast(T("air.madDog"), "info") end
    end
    if st.d.sideArm and select(2, bayOf(wid)) and st.bayS < 0.75 then return false end   -- 歼-20 侧弹舱：挂架还没把弹转出舱外（选中后约一秒）
    -- 激光弹（照战雷，PD.laserFire）：自动开照射器 / 定瞄准点；导引头没截获、没有瞄准点的这一下不发
    local iogAim = nil
    if w.guide == "laser" then
      -- 自动投弹（CCRP）投的激光炸弹：没有目标点就把目标点定在投弹用的那个兴趣点上（照射器照它）
      if aimAt and not st.tgp and not G.autoLaserOff then st.tgp = { p = aimAt, maskT = 0, auto = true } end
      local okL, pt = PD.laserFire(wid)
      if not okL then
        st.nextFire = t + 0.25
        return false
      end
      iogAim = pt
    end
    -- 炸弹按投弹数量（Shift + B）：单投一枚、双投两枚一起、齐投这种全部一枚接一枚
    local n = 1
    if w.kind == "bomb" then n = (bombSeries == 0) and left(wid) or math.min(bombSeries, left(wid)) end
    local rip = w.kind == "bomb" and bombSeries == 0 and n > 1
    -- 12-03 用户「目前投弹间隔太长」：炸弹 0.4 秒 → 0.12 秒（轰炸机 0.08），按住 F 一直投（同火箭）
    local gapW = (w.kind == "rkt") and (w.rate or 0.12) or ((w.kind == "bomb") and (st.d.bomber and 0.08 or 0.12)) or 0.4
    st.nextFire = t + gapW + (rip and (n - 1) * SERIES_GAP or 0)
    -- 吊舱瞄准：卫星制导的打坐标（吊舱瞄准点 → 兴趣点 → 准心），不带锁的车；激光弹照着哪飞哪（服务器按吊舱报的照射点），没在照就提醒一句
    local aim, tid = aimAt or st.aimPt, locked and st.lock.id or nil
    if w.guide == "gps" then
      aim = aimAt or (st.tgp and st.tgp.p) or st.poi or (locked and st.lock.pos) or st.aimPt
      tid = nil
    elseif w.guide == "laser" then
      -- 服务器只在惯性发射（地狱火 / AKD-10 没看见光斑）时用这个点；别的看照射点
      aim, tid = iogAim or (st.tgp and st.tgp.p) or (st.lock and st.lock.pos) or (st.aimHit and st.aimPt) or nil, nil
    elseif w.saclos then
      -- 半自动指令弹（12-05 照战雷：陶式、HOT、突击、攻击、红箭-8）：弹跟着瞄准线走——发射这一下先把瞄准点报上去，
      --   之后自己的指令弹在飞时每 0.1 秒报一次（下面 chk 那一段）；瞄着哪：吊舱的瞄准点 / 按 Y 跟踪着的车 / 准心
      local sp, sid = PD.spot(true)
      if sp then G.R.Drive:FireServer({ op = "sight", p = sp, id = sid }) end
      aim, tid = sp or st.aimPt, nil
      st.sightUntil = t + 1.2   -- 弹还没传回本机之前也接着报
    end
    G.R.Drive:FireServer({ op = "fire", w = wid, tgt = tid, aim = aim, n = (n > 1) and n or nil, rip = rip or nil })
    if irAam(w) then st.seekOn = false end   -- 照战雷：打出去一枚，下一枚的导引头要再开
    local need = w.nuke and 0 or n   -- 本地先扣（服务器的数随后推过来）；核导弹不先扣（冷却中服务器不发，数不会推回来）
    for i in ipairs(st.d.st or {}) do
      while need > 0 and st.load[i] == wid and (st.stores[i] or 0) > 0 do
        st.stores[i] -= 1
        need -= 1
      end
    end
    -- 开火声按武器（Fx.lua 的 G.sfx）：导弹低沉的点火 + 呼啸、火箭弹「噗」一声 + 呼的一下、炸弹挂架弹开「咣」一声
    if G.sfx then G.sfx((w.kind == "rkt") and "rkt" or ((w.kind == "bomb") and "bombRel" or (G.launchKind and G.launchKind(w)) or "msl"), nil, { vol = (w.kind == "rkt") and 0.7 or 0.8 }) end
    return true
  end
  -- 弹舱里的弹（12-08）：门开到位了吗（主弹舱门 ≥ 0.9；侧弹舱：歼-20 的挂架转出去 ≥ 0.75，别的门开到 0.9）；不在弹舱里的总是 true
  PD.BAY_HOLD = 1.0   -- 放完弹门还开着几秒（连着发第二枚不用再等门）
  function PD.bayReady(wid)
    if not st then return false end
    local bm, bs = bayOf(wid)
    if bm and (st.bay or 0) < 0.9 then return false end
    if bs and (st.bayS or 0) < (st.d.sideArm and 0.75 or 0.9) then return false end
    return true
  end
  -- 发一枚（发射键、自动投弹走这里）：弹舱里的门没开先记下来、开门，门开到位（每帧那一段）再放；返回这一下放出去没有
  function PD.fireBay(wid, w, aimAt)
    if not st then return false end
    local bm, bs = bayOf(wid)
    if not (bm or bs) then return fireStore(wid, w, aimAt) end
    if PD.bayReady(wid) then
      local ok = fireStore(wid, w, aimAt)
      if ok then st.bayHoldT = os.clock() + PD.BAY_HOLD end
      return ok
    end
    if left(wid) > 0 and not st.bayReq then st.bayReq = { wid = wid, t = os.clock(), aim = aimAt } end
    return false
  end

  ---------------------------------------------------------------- 物理：固定翼

  local function key(k) return UIS:IsKeyDown(k) end
  -- why：谁判的（ground 机身碰到地面 / hit 顺着速度方向的射线撞到东西 / heli 直升机砸地），info：那一刻的数。
  --   12-01 用户「现在飞机测试驾驶开一下就会坠机」在我这边复现不出来：Studio 里把原因写在屏幕上、Output 里（截图就看得到是哪一条判的）
  --   hit：撞楼 / 障碍物那一下（射线打到的点、面的法向）
  local function crash(why, info, hit)
    if st.crashed then return end
    st.crashed = true
    st.crashWhy, st.crashInfo = why, info
    G.lastCrash = { why = why, info = info, t = os.clock() }
    G.R.Drive:FireServer({ op = "crash", hit = true, why = why })
    if G.shake then G.shake(1) end
    -- 本机马上接着演残骸（12-02 测试员：撞地那一下「飞机一下钉住，然后不见了」——原来本机停下飞行物理、定在服务器最后收到的位置上，
    --   等服务器判毁、Wreck 属性回来才起残骸，中间画面冻住一秒多；阵亡镜头又只认 1.5 秒内还在飞的，等来了就退回人物的位置（在地底下））：
    --   撞上那一刻就按本机的位置、速度起残骸（同一套刚体物理：砸地、照坦克殉爆炸、刨着滑），服务器的 Wreck 回来不再从头起；
    --   飞行镜头换成跟着残骸的追尾镜头，平显收起来（G.flyLast.crashT：阵亡镜头接着跟这一架）
    local fl = G.flyLast or {}
    fl.id, fl.crashT, fl.t = st.id, os.clock(), os.clock()
    G.flyLast = fl
    local v = G.views and G.views[st.em]
    if v and v.def and v.M and not v.wreck then
      v.cf = st.cf
      local vel = st.vel or V()
      if hit and hit.n then   -- 撞楼：顺着墙面弹开、只剩一成多的速度（地面物理不知道楼在哪），撞的那一点马上炸
        local vn = vel:Dot(hit.n)
        if vn < 0 then vel = (vel - hit.n * (vn * 1.5)) * 0.2 end
      end
      local ok, err = pcall(wreckStart, v, vel, "crash")
      if not ok then
        warn("[自己坠机的残骸] " .. tostring(err))
      elseif v.wreck then
        st.wreckV = v
        if hit and hit.p then v.wreck.forceHit = { p = hit.p, v = st.vel or V() } end
      end
    end
    local okS, studio = pcall(function() return game:GetService("RunService"):IsStudio() end)
    if okS and studio then
      local msg = "坠毁原因（调试）：" .. tostring(why) .. ((info and info ~= "") and ("——" .. tostring(info)) or "")
      print("[全面大战场] " .. msg)   -- 12-06：只打到输出窗口（原来还在屏幕上弹一条红字「坠毁原因（调试）」）
    end
  end

  -- 质量（kg）和外挂的阻力系数增量：空重 + 内油（st.fuel 几成）+ 副油箱里的油（st.fuelX，按内油的几成）+ 挂着的弹 / 副油箱（按外形估的重量）；
  --   弹舱里的不算阻力
  --   火箭巢（kind rkt）：一个挂点挂一个巢，stores 记的是巢里还剩几发（AD.count = 管数 19 / 20），FM.storeMass / storeDrag 按外形算的是一整个装满的巢——
  --   原来照「发数 × 一整个巢」算（用户 11-27「飞机试驾不了」时查到）：苏-25（四个 B-8 巢）凭空重了 27 吨、43 吨推不动，推满油门滑出跑道两三公里还离不了地；
  --   A-10（两个火箭巢）重 11 吨、滑出跑道才离地。现在一个巢：空巢壳四成 + 剩下的火箭按发数折，阻力按一个巢（打空了巢还挂着）
  --   算法挪进了 FlightModel.loadout（机库整备的性能对比、资料卡用同一套，不另编数）：这里给它现在挂的、每个挂点还剩几枚、两种油
  local function fmMass(D)
    local L = FM.loadout(st.d, st.load, st.fuel or 1, { D = D, stores = st.stores or {}, fuelX = st.fuelX or 0, AD = AD })
    return L.m, L.dCD0
  end
  G.flyMass = function() if st and st.fmD then return fmMass(st.fmD) end return nil end   -- 测试用：质量、外挂阻力增量

  local function jetPhysics(dt)
    local d = st.d
    local D = st.fmD
    local ROLL, PITCH, GMAX = D.pcmd or D.pmaxr, D.qmax, D.nzP   -- 教官用：最大滚转角速度（玩家飞的封顶 100°/s：3.6 秒一圈，FlightModel ROLL_CMD）、拉杆的俯仰角速度、过载上限（照这一型）
    -- 用户 11-21：飞机改成 WASD 控制方向、不要准心控制（原来 11-18 是鼠标给方向的纯准心控制、W / S 油门）——
    --   有人开的固定翼键盘就是驾驶杆：W 低头、S 抬头（跟摇杆一样往前推是低头）、A / D 滚转、Q / E 方向舵；油门挪到 Shift 加、Ctrl 收（↑ / ↓ 也行），
    --   地上油门收到底按住 Ctrl 倒退。键是开关量：杆量 0.3 秒推满、松开 0.2 秒回中，不会一按就猛地一转。
    --   无人机（平板上飞）照旧鼠标给方向、W / S 油门；开着光电吊舱、飞出作战区自动掉头时照旧按给的方向自动飞（下面的教官）
    local kb = not st.uav and not G.mobile
    local mAim = kb and mouseAim   -- 战雷式：鼠标给方向（教官飞），按方向键时直接操纵
    local up, dn
    -- 有雷达的飞机 ↑↓ 归雷达（天线俯仰；←→ 方位偏转，Radar.lua），不动油门——用户 11-29「不要用到alt建」：原来要按住 Alt；油门照旧 Shift / Ctrl / 滚轮
    local kUp, kDn = key(Enum.KeyCode.Up) and st.rd == nil, key(Enum.KeyCode.Down) and st.rd == nil
    if kb then
      up = key(Enum.KeyCode.LeftShift) or key(Enum.KeyCode.RightShift) or kUp or (touch and touch.up)
      dn = key(Enum.KeyCode.LeftControl) or key(Enum.KeyCode.RightControl) or kDn or (touch and touch.down)
    else
      up = key(Enum.KeyCode.W) or kUp or key(Enum.KeyCode.LeftShift) or key(Enum.KeyCode.RightShift) or (touch and touch.up)
      dn = key(Enum.KeyCode.S) or kDn or key(Enum.KeyCode.LeftControl) or key(Enum.KeyCode.RightControl) or (touch and touch.down)
    end
    st.thr = clamp(st.thr + ((up and 1 or 0) - (dn and 1 or 0)) * 55 * dt, 0, d.ab and 130 or 100)
    -- 准备阶段在跑道上等开战（用户 11-28 晚「点加入战斗就进入地图里面等着吧 等倒计时结束就开战」，WtBattle.lua G.wtHold）：油门推不上去、滑不起来
    if st.ground and G.wtHold and G.wtHold() then st.thr = 0 end
    -- 超速保护（用户 11-27「j6为什么这么容易坠机」：歼-6 低空加力平飞就快到撕翼速度，带着加力一俯冲就超、机翼被撕掉）：
    --   鼠标瞄准（教官飞）时，到了极限速度九成三先把加力关掉、九成七收到慢车，降回八成八再放开——玩家自己再推油门照样能推上去（下一帧又收）
    --   12-01：键盘操作（现在的默认）也有——原来只有鼠标瞄准有，键盘带着加力一俯冲就撕翼；按 st.overK（表速 / 马赫数占撕翼门槛的几成）算
    if not st.ground and st.vneI then
      local ok = st.overK or 0
      if ok > 0.97 then st.vneCut = 0
      elseif ok > 0.93 then st.vneCut = math.min(st.vneCut or 100, 100)
      elseif st.vneCut and ok < 0.88 then st.vneCut = nil end
      if st.vneCut then st.thr = math.min(st.thr, st.vneCut) end
    elseif st.vneCut then
      st.vneCut = nil
    end
    -- 自动收油门（真飞机拉平时自动油门收到慢车）：接地太快贴着跑道飘的时候不按 W 就自己往回收（按住 W 是复飞）
    if not up and os.clock() - (st.floatT or -9) < 0.3 then st.thr = math.max(0, st.thr - 55 * dt) end
    if st.out then st.thr = 0 end   -- 油烧干了：发动机熄火，只能滑翔
    local rev = st.ground and not st.cat and not st.trap and dn and st.thr <= 0.5   -- 地上油门收到底还按着 Ctrl（无人机：S）：倒退（推出来、调头）
    local rollIn = (key(Enum.KeyCode.D) and 1 or 0) - (key(Enum.KeyCode.A) and 1 or 0)
    local yawIn, pitchIn = 0, 0   -- 无人机：键盘不管俯仰、方向舵（鼠标给方向）；手机上摇杆当驾驶杆
    if kb then
      -- 键盘当驾驶杆（用户 11-26 晚「飞机驾驶感觉过于灵敏」；原来 0.12 秒推满杆）。11-28 用户「有时候不该灵敏的时候过于灵敏 该灵敏的时候又有点迟钝」：
      --   原来按住是往满杆指数地推（时间常数 0.28 秒，按住一秒才满），再过飞控的前置滤波、低速时跟得慢的增益——量出来 F-16 在 450 公里 / 时
      --   按住 S 半秒才 1.8 g、按住 D 半秒才 56°/s（tools/mock/kbfeel.lua）。现在按住匀速推杆、T 秒满杆（俯仰、滚转 0.25 秒，方向舵 0.3 秒）——
      --   点一下（0.08 秒）三成杆；松开 0.05 秒回中、反着按先回中再推。杆量进飞控不再过给摇杆的那道三次方（inp.lin：两道叠起来按住头 0.2 秒
      --   几乎没反应、之后猛冲上去），飞控那边：拉杆按这个速度拉得出来的过载分、迎角往要的地方靠时按平尾转得过来的时间刹住、平尾副翼转得快一倍
      --   （FlightModel；量的见 tools/test/kbfeel.luau：F-16 在 450 公里 / 时点 S 0.3 秒，机头原来自己翻上去 45°，现在 11°）
      local function ramp(cur, want, T)
        if want ~= 0 and (cur == 0 or (cur > 0) == (want > 0)) then
          return approach(cur, want, dt / T)
        end
        return approach(cur, want, dt / 0.05)
      end
      -- 用户 11-30 晚「滚筒有些灵敏 要有个开始滚的过程」「飞机抬头机动稍微有一点点灵敏」：滚转 0.25 → 0.7 秒推满（按住慢慢滚起来，一秒后到 100°/s），
      --   俯仰 0.25 → 0.35 秒。12-01「滚筒的机动稍微有那么一点点的迟钝 加一丁点的灵敏度就行」：滚转 0.7 → 0.5 秒推满
      --   （滚起来快一点；最快照旧 100°/s，3.6 秒一圈是用户 11-30 定的，FlightModel ROLL_CMD）
      st.kP = ramp(st.kP or 0, (key(Enum.KeyCode.W) and 1 or 0) - (key(Enum.KeyCode.S) and 1 or 0), 0.35)
      st.kR = ramp(st.kR or 0, rollIn, 0.5)
      st.kY = ramp(st.kY or 0, (key(Enum.KeyCode.E) and 1 or 0) - (key(Enum.KeyCode.Q) and 1 or 0), 0.3)   -- Q / E 方向舵（雷达量程、模式改到 7 / 8，不再跟 Alt+Q / Alt+E 抢）
      pitchIn, rollIn, yawIn = st.kP, st.kR, st.kY
    end
    if G.mobile and controls then   -- 手机：摇杆直接当驾驶杆（往前推是低头）
      -- pitchIn 的符号同键盘：W 推杆（低头）= +1、S 拉杆（抬头）= −1（下面 pull = −pitchIn、inp.sy = −pitchIn，地上 pitchIn < −0.3 抬机头）。
      --   Roblox 的 MoveVector 往前推（同按 W）Z = −1，所以要取反——原来 pitchIn = mv.Z：往前推成了拉杆、往回拉成了推杆，
      --   手机上往回拉想抬头起飞反倒压机头（试驾审查 8；直升机那段 fwdIn = −mv.Z 本来就是对的）
      local ok, mv = pcall(function() return controls:GetMoveVector() end)
      if ok and typeof(mv) == "Vector3" then
        if math.abs(mv.X) > 0.1 then rollIn = mv.X end
        if math.abs(mv.Z) > 0.1 then pitchIn = -mv.Z end
      end
    end
    local cf = st.cf
    local fwd, upV, right = cf.LookVector, cf.UpVector, cf.RightVector
    -- 降落辅助（用户：把降落做好）：起落架放着、离地不到 45 格、底下是跑道 / 甲板 / 能落的地方——
    --   不按 A / D 就自动摆平机翼，贴近时把下沉率收到能落的范围（真飞机的拉平），见下面天上那段
    local landAid = nil
    if st.gear and st.gear > 0.9 and not st.ground then
      local p0 = cf.Position
      local gH = ground(p0.X, p0.Z)
      local agl = p0.Y - d.gearH - gH
      -- 只在往下落（进近、接地）时：刚离地往上爬时压坡度不再被摆平（用户 11-28 夜「把飞机回正取消掉」）
      local sinking = (st.vel and st.vel.Y or 0) < 1.5 or agl < 3
      if agl < 45 and sinking and (gH > 0.4 or AD.onDeck(Map, p0.X, p0.Z) ~= nil) then landAid = math.max(agl, 0) end
    end
    st.landAid = landAid
    -- 发动机（FlightModel.engine：转速有惯性、加力要点火）：地上滑跑、天上都按它；st.thrE 给声音、尾焰（0 ~ 130）
    local F = st.fm
    local wa = G.wtaFlight and G.wtaFlight(st.em)   -- 战雷式受伤（WtAir.lua）：发动机、操纵面、平尾、断翼、飞行员昏迷
    if st.thrE and st.fmThrE and math.abs(st.thrE - st.fmThrE) > 0.5 then   -- 别处直接设了发动机状态（重生、测试摆状态）：转速照它
      F.N = clamp(st.thrE, 0, 100) / 100
      F.abf = (st.thrE > 100 and D.Ta > D.Tm) and clamp((st.thrE - 100) / 30, 0, 1) or 0
      F.abLit = F.abf > 0
    end
    FM.engine(F, D, dt, st.thr, st.out)
    st.thrE = F.N * 100 + F.abf * 30
    st.fmThrE = st.thrE
    -- 质量（空重 + 内油 + 副油箱的油 + 挂的弹）、外挂阻力；科技树改装（WtMods：散热器、压缩机、发动机）、受伤的推力
    local mass, dCD0 = fmMass(D)
    local thrK = ((st.em and st.em:GetAttribute("ModThr")) or 1) * (wa and wa.eng or 1)
    local rho = FM.atmo(cf.Position.Y / AD.M)
    local tgt = (st.thr <= 100) and d.vMil * st.thr / 100 or d.vMax   -- 地上：油门给滑行的目标速度（推力按真的算）
    if rev then tgt = -12 end   -- 倒退：慢慢往后滑（约 4 米 / 秒）
    -- 进近自动油门（真飞机的速度保护 / 迎角地板）：起落架放着在天上，速度掉到 1.3 倍（带襟翼的）失速速度以下自动加油门——
    --   油门收太多也不至于失速、掉在跑道前面的海里（收起落架就没有这个保护）
    local vsFM = math.sqrt(2 * mass * FM.G / (rho * D.S * (D.CLm + D.flapCL))) * AD.M
    local apc = st.gear > 0.9 and not st.ground and not st.out and st.spd < vsFM * 1.3
    st.apc = apc
    st.airbrake = false
    -- 减速伞（机型表的 chute：F-117A——没有襟翼、没有减速板，真机每次落地都放伞）：从天上下来（chuteArm）、主轮着地、油门收到慢车自己放；
    --   慢到 20 节上下（30 格 / 秒）抛掉，中途推油门复飞也抛；伞的阻力照真的算（环缝伞直径 5.5 米，阻力面积约 13 m²：
    --   150 节时约 4 吨的阻力，越慢越小——所以刚着地那一段主要靠它，后半段靠机轮刹车）
    if d.chute then
      if not st.ground then st.chuteArm, st.chuteOn = true, false
      elseif st.chuteOn then
        if st.spd < 30 or st.thr > 30 then st.chuteOn = false end
      elseif st.chuteArm and st.thr < 5 and st.spd > 110 then st.chuteOn, st.chuteArm = true, false end
    end
    if st.trap then   -- 挂着拦阻索：发动机推力不算，地上那段按拦阻索减速
    elseif st.ground then
      -- 地上：推力 − 气动阻力 − 机轮滚动阻力（真的推重比：战斗机开加力十来秒就到离地速度，轰炸机要跑很远）；
      --   减速：B / 空格刹车 70、油门收到底自动刹车 36（落地滑跑五六秒停住，不用一直按 B）、带着点油门滑行 22
      if tgt > st.spd then
        local V0 = math.max(st.spd, 0) / AD.M
        local T = FM.thrust(D, F.N, F.abf, V0 / 340, rho, V0) * thrK
        local Dr = 0.5 * rho * V0 * V0 * D.S * (D.CD0 + dCD0 + D.gearCD + 0.03 * (st.flapK or 0))
        local a = (T - Dr - 0.03 * mass * FM.G) / mass * AD.M
        st.spd += clamp(a, 0, math.max(tgt - st.spd, 0) / math.max(dt, 1e-3)) * dt
      else
        st.spd -= math.min(st.spd - tgt, (((key(Enum.KeyCode.B) or key(Enum.KeyCode.Space)) and 70) or (st.thr < 5 and 36) or 22) * dt)   -- 空格也是机轮刹车
        if st.chuteOn then   -- 减速伞：½ρv²·(阻力面积) / 质量
          local V0 = math.max(st.spd, 0) / AD.M
          st.spd -= math.min(math.max(st.spd - tgt, 0), 0.5 * rho * V0 * V0 * (d.chute.cda or 13) / mass * AD.M * (st.c.chute or 0) * dt)
        end
      end
      st.spd = clamp(st.spd, -12, d.vMax)
    end
    -- 教官摆坡度的增益：配飞控滚转响应的时间常数（前置滤波 + 内回路），到了就稳稳停住、不来回甩
    local tauR = D.tp + 1 / (10 * D.bw) + 0.05
    local kRoll = clamp(0.42 / (tauR * math.max(ROLL, 0.3)), 1.4, 3.2)
    -- 想怎么转（用户 11-18：方向只听鼠标准心，A / D 滚转不把准心拽回）：纯准心控制——像《战争雷霆》的教官，鼠标给想去的方向，
    --   自动压坡度让准心落到升力方向上、按偏差要过载（拉杆）转过去；按着 A / D 时滚转听键盘，俯仰照旧往准心拉
    --   飞机本身按升力物理飞（用户：操作感像玩具）：教官给的是「要几个 g」，飞控找迎角、升力带着航迹转，机头先抬、航迹慢半拍，拉得狠掉速；
    --   手机上摇杆当驾驶杆：往后拉要过载、松杆 1 g，坡度 33° 以内补一点杆保高度
    local bank = math.asin(clamp(right.Y, -1, 1))
    local upright = upV.Y > 0.3   -- 没倒飞、没在翻筋斗
    local nCmd, rc, yc
    local stickHeld = math.abs(st.kP or 0) + math.abs(st.kR or 0) + math.abs(st.kY or 0) > 0.02
    -- 鼠标瞄准时按方向键（W / S / A / D / Q / E）直接操纵，松开以后不回正（用户 11-28 夜「把飞机回正取消掉」）：原来准星圈停在按键之前的地方，
    --   一松键教官就把飞机拽回那里——滚了一圈又滚回来、压坡度转过去的又转回来（11-28 夜先改成 1.5 秒慢慢拽回，还是嫌回正）。
    --   现在按着方向键时准星圈跟着航迹走，松开以后接着按杆的样子飞（电传保持坡度、1 g）、准星圈照旧跟着航迹；
    --   鼠标再动（累计 1.5° 以上）才由教官从现在的航迹出发、照鼠标推的方向飞过去
    local MHOLD = rad(1.5)
    if mAim and kb and not st.eo and not st.ground and not st.bsight then
      if stickHeld then
        st.mHold, st.mHoldYaw, st.mHoldPitch = true, 0, 0
      elseif st.mHold then
        local yo, po = st.mHoldYaw or 0, st.mHoldPitch or 0
        if yo * yo + po * po > MHOLD * MHOLD then
          st.mHold = false
          setAim(st.vdir or fwd)
          st.aimYaw += yo
          st.aimPitch = clamp(st.aimPitch + po, -1.45, 1.45)
          st.mResume = os.clock()
        end
      end
    else
      st.mHold = false
    end
    if G.mobile or (kb and not st.eo and (not mAim or stickHeld or st.mHold)) then   -- 出作战区也照旧自己飞（不再自动掉头，服务器读秒）
      -- 驾驶杆（键盘 / 手机摇杆）：往后拉要过载、松杆 1 g，坡度 33° 以内补一点杆保高度；松开 A / D 保持坡度（不回正）
      local pull = -pitchIn   -- 往后拉为正
      nCmd = (pull >= 0) and (1 + pull * (GMAX - 1)) or (1 + pull * 3)   -- 推杆到 −2 g
      if math.abs(pitchIn) < 0.05 and upright and not st.ground then
        local phi = math.min(math.abs(bank), rad(75))
        nCmd = 1 + (1 / math.cos(phi) - 1) * (1 - Map.smooth(rad(33), rad(60), phi))
      end
      rc, yc = rollIn * ROLL, yawIn * rad(d.yaw) * 0.6   -- 贴着跑道 / 甲板也不再自动摆平机翼（用户 11-30「飞机不管在什么角度 做任何动作都不要回正」）
      if kb and (not mAim or not st.ground) then setAim((not st.ground and st.vdir) or fwd) end   -- 鼠标瞄准方向跟着航迹（开光电吊舱、自动掉头时从现在的航向接着飞；
      --   鼠标瞄准时按着方向键、松开以后鼠标没动：准星圈也跟着航迹，见上面）
      if mAim and st.ground then setAim(fwd) end   -- 地上滑跑：鼠标圈跟着机头（离地以后再交给鼠标）
    else
      local aim = autoDir()
      local l = cf:VectorToObjectSpace(aim)
      local fz = -l.Z
      local off = math.acos(clamp(fz, -1, 1))
      local w = Map.smooth(rad(2), rad(10), off)
      local toTarget = math.atan2(l.X, l.Y)   -- 让目标落到机头正上方（升力方向）要滚多少
      if fz < -0.2 and math.abs(l.X) < 0.15 then toTarget = 0 end   -- 目标在正后方偏一点点：先拉起来（筋斗），别来回滚
      local vd0 = st.vdir or cf.LookVector
      -- 准心相对航迹偏左 / 右多少（世界坐标里水平量，右为正）
      local vdH = V(vd0.X, 0, vd0.Z)
      local aimH = V(aim.X, 0, aim.Z)
      local psi = 0
      if vdH.Magnitude > 1e-3 and aimH.Magnitude > 1e-3 then
        vdH, aimH = vdH.Unit, aimH.Unit
        psi = math.atan2(aimH:Dot(V(-vdH.Z, 0, vdH.X)), aimH:Dot(vdH))
      end
      -- 摆平机翼的滚转（bank 右翼抬起为正，rc 为正往右滚）；准心只偏一点点时带一个小坡度转过去（自动驾驶的航向保持：偏 1° 压 2.5°，最多 12°）——
      --   飞行物理以后只靠方向舵修，航迹一直慢慢漂（wtfeel / bombsight：轰-6K 照航向飞 3 秒偏出去十几米，自动投弹不投）
      local level = clamp((bank + clamp(psi * 2.5, -rad(12), rad(12))) * kRoll * 0.8, -1, 1)
      -- 降落辅助：离地 30 格以内拉平——航迹最陡只到下沉 6～14 格 / 秒（越低越平），准心压得再低也不往跑道上扎
      --   （原来下面只把航迹托平、机头照样压向准心，接地时机头朝下二十度判摔）：把要去的方向抬到这个下滑角
      --   准心不在前方 45° 以内（飞过了瞄的那一点、准心落到身后）就顺着现在的航向拉平，不往回拽
      local aimL = aim
      local flare = landAid and landAid < 30 and vdH.Magnitude > 0.5
      if flare then
        local gMin = -math.asin(clamp((6 + 8 * math.min(landAid, 25) / 25) / math.max(st.spd, 30), 0, 1))
        local ahead = aimH.Magnitude > 0.5 and aimH:Dot(vdH) > 0.7
        local gA = math.asin(clamp(aim.Y, -1, 1))
        if not ahead or gA < gMin then
          local g2 = ahead and math.max(gA, gMin) or gMin
          aimL = (ahead and aimH or vdH.Unit) * math.cos(g2) + V(0, math.sin(g2), 0)
        end
      end
      -- 机体的升力方向（垂直于航迹）
      local lh = upV - vd0 * vd0:Dot(upV)
      lh = (lh.Magnitude > 1e-3) and lh.Unit or upV
      -- 准心在机头下方不远（下滑、进近、对准跑道；放着起落架时 35° 以内，平时 15° 以内）：不翻过去「把目标滚到头顶再拉」
      --   （原来准心压到机头下面十度就整架翻过来，测试里进近时坡度一下子到 79°）；也不能只按机体坐标往目标那侧滚（机身一歪，
      --   下面的目标在机体坐标里就跑到低的那侧机翼，越滚越歪）——按升力矢量算：航迹要往准心那边转多快 → 要多大的加速度，
      --   加上抵消重力那份，就是升力该有的方向和大小；滚到那个方向、拉那么多 g。往下最多 0.8 g（一直是正过载，不翻过去），
      --   放着起落架时左右最多 0.58 g（坡度 30° 以内）；准心压得更低的照旧滚过去拉（俯冲攻击）
      -- 用户 11-21（镜头改成跟着机身以后看得清清楚楚）：准心在侧面、上面 60° 以内也按升力矢量飞——原来侧面偏十几度就滚到 80° 坡度、
      --   整个升力朝侧面拉，机头往下掉、冲过头再滚回来（准星圈在标记两边来回甩）；按升力矢量算是带着抵消重力那份的协调转弯，坡度刚好够用。
      --   准心在机头下方 15° 以外（俯冲攻击）照旧滚过去拉
      local gentle = flare or (l.Y < 0 and (off < rad(15) or (st.gear > 0.9 and off < rad(35))))
        or (off < rad(60) and l.Y > -math.sin(rad(15)) and fz > 0.3)
      local nGentle, gentleW = nil, 0
      if gentle then
        toTarget = 0
        local ang = math.acos(clamp(vd0:Dot(aimL), -1, 1))
        local ev = aimL - vd0 * vd0:Dot(aimL)
        local aDes = (ev.Magnitude > 1e-4) and ev.Unit * math.min(ang * 2.1, PITCH) * math.max(st.spd, 30) or V()
        local dnP = V(0, -1, 0) - vd0 * (-vd0.Y)   -- 垂直于航迹、朝下
        if dnP.Magnitude > 1e-3 then
          dnP = dnP.Unit
          local sdP = vd0:Cross(dnP)   -- 垂直于航迹的水平方向
          local cD, cS = aDes:Dot(dnP), aDes:Dot(sdP)
          -- 左右最多：放着起落架 0.58 g（坡度 30° 以内）；平时按这一型的最大过载（满过载平转的水平分量 √(n² − 1)）——
          --   原来卡在 4 g：准心偏 60° 以内（大多数缠斗）教官最多拉 4 g 出头，满过载转不出来（wtfeel ⑤）
          local sMax = ((st.gear > 0.9) and 0.58 or math.sqrt(math.max(GMAX * GMAX - 1, 1))) * GR
          aDes = dnP * math.min(cD, 0.8 * GR) + sdP * clamp(cS, -sMax, sMax)
        end
        local aL = aDes - (V(0, -GR, 0) - vd0 * (-GR * vd0.Y))   -- 升力要给的加速度 = 想要的 − 重力（垂直于航迹那份）
        local lhat = (aL.Magnitude > 1e-3) and aL.Unit or lh
        local th = math.atan2(vd0:Dot(lh:Cross(lhat)), lh:Dot(lhat))   -- 升力方向要绕航迹转多少（正：往右滚）
        -- 偏得很少（10° 以内，平时打仗修一点点方向）跟原来一样以摆平机翼为主，不为了几度就压个大坡度；拉平时全按升力矢量
        local wg = flare and 1 or w
        rc = (wg * clamp(th * kRoll * 0.8, -1, 1) + (1 - wg) * level) * ROLL
        nGentle = math.max(aL:Dot(lh), 0) / GR
        gentleW = wg
      else
        -- 准心在侧面、后面、上面（不是往下俯冲攻击、也不是正后方要翻筋斗）：同上面按升力矢量算——想要的加速度（这一型最大过载以内）减去重力，
        --   坡度刚好让升力的竖直分量托住飞机（满过载平转：坡度 = arccos(1 / n)）。原来把准心滚到机头正上方再拉：准心在水平线上时一滚就是
        --   90° 坡度、升力全朝侧面，满过载转一圈掉几百米高、越转越快（wtfeel ⑤：米格-29 军推盘旋 5 秒反倒加速 2%）
        local ev = aimL - vd0 * vd0:Dot(aimL)
        if aimL.Y > -math.sin(rad(15)) and not (fz < -0.2 and math.abs(l.X) < 0.15) and ev.Magnitude > 1e-3 then
          local e = ev.Unit
          local gp = V(0, -GR, 0) - vd0 * (-GR * vd0.Y)   -- 重力垂直于航迹的那份
          local eg = e:Dot(gp)
          local aN = GMAX * GR
          local sMax = eg + math.sqrt(math.max(0, eg * eg - gp:Dot(gp) + aN * aN))   -- 朝准心那边最多能给多大的加速度（升力不超过最大过载）
          local ang = math.acos(clamp(vd0:Dot(aimL), -1, 1))
          local aL = e * math.min(ang * 2.1 * math.max(st.spd, 30), math.max(sMax, 0)) - gp
          if aL.Magnitude > 1e-3 then
            local lhat = aL.Unit
            local th = math.atan2(vd0:Dot(lh:Cross(lhat)), lh:Dot(lhat))
            rc = (w * clamp(th * kRoll * 0.8, -1, 1) + (1 - w) * level) * ROLL
            -- 先滚后拉：升力方向还差 40° 以上时少拉（不然一边滚一边满过载，航迹先被拽向错的那边）
            local nG = aL.Magnitude / GR
            local al = math.abs(th)
            if al > rad(40) then nG = 1 + (nG - 1) * clamp(1 - (al - rad(40)) / rad(60), 0.15, 1) end
            nGentle, gentleW = nG, 1
            toTarget = th
          else
            rc = (w * clamp(toTarget * kRoll, -1, 1) + (1 - w) * level) * ROLL
          end
        else
          rc = (w * clamp(toTarget * kRoll, -1, 1) + (1 - w) * level) * ROLL
        end
      end
      -- 贴着跑道 / 甲板：机翼自动摆平，只留几度坡度对准跑道
      if landAid and rollIn == 0 then rc = clamp((bank + clamp(psi * 1.5, -rad(8), rad(8))) * 2.5, -1, 1) * ROLL end
      -- 俯仰按航迹（速度方向）对准心：机头比航迹高一个迎角，按机头对准心的话平飞会一直往下掉
      local pz, py = aimL:Dot(vd0), aimL:Dot(lh)
      local pe = math.atan2(py, math.max(pz, 0.05))
      if pz < 0 then pe = (py >= 0) and math.pi / 2 or -math.pi / 2 end
      local pc = clamp(pe * 2.1, -1, 1) * PITCH   -- 增益再低一点（用户 11-18 两次：转弯稍微多一些迟钝感、再笨重一点）
      if math.abs(toTarget) > rad(100) and off > rad(25) then pc = math.min(pc, PITCH * 0.15) end   -- 还没滚过去别乱拉
      local nPe = 1 + pc * math.max(st.spd, 30) / GR
      nCmd = nGentle and (gentleW * nGentle + (1 - gentleW) * math.max(nPe, 0)) or nPe
      -- 偏得不多（10° 以内）、坡度不大：方向舵把机头往准心那边蹬（原来 2° 以内机翼摆平、左右那一点偏差一直修不掉，准星圈停在标记旁边）
      local bankK = clamp(1 - math.abs(bank) / rad(40), 0, 1)
      yc = clamp(psi * 2.2, -rad(d.yaw) * 0.6, rad(d.yaw) * 0.6) * (1 - Map.smooth(rad(6), rad(12), off)) * bankK
      if rollIn ~= 0 then rc = rollIn * ROLL end
    end
    -- 鼠标瞄准：方向键松开、鼠标一动，教官接手的头 0.6 秒滚转、过载从三成五放到满（不一下子猛滚）
    if mAim and kb and st.mResume and not stickHeld and not st.mHold then
      local ek = clamp((os.clock() - st.mResume) / 0.6, 0, 1)
      if ek < 1 then
        local k = 0.35 + 0.65 * ek
        rc = rc * k
        nCmd = 1 + (nCmd - 1) * k
      else
        st.mResume = nil
      end
    end
    -- 教官给的过载、滚转角速度、偏航（飞行员昏迷、断翼、平尾没了这些交给 FlightModel 按受伤算）
    st.nCmd = clamp(nCmd, -2, GMAX)
    st.yawCmd = yc
    local stickMode = G.mobile or (kb and not st.eo and (not mAim or stickHeld or st.mHold))   -- 键盘 / 手机摇杆直接操纵（不然教官飞）
    st.visualSteer = 0
    if st.ground then st.pr, st.rr, st.yr = 0, 0, 0 st.c.pit, st.c.rol, st.c.yaw = 0, 0, 0 end
    local pos = cf.Position
    if st.ground and st.cat then
      -- 航母弹射器：卡上以后原地不动，油门推满按空格（手机：推满等一秒半）沿轨道加速，冲到舰艏就离舰
      local start, dir, len = AD.cat(Map, st.cat.i)
      if st.cat.state == "hooked" then
        st.spd = 0
        st.yaw = math.atan2(-dir.X, -dir.Z)
        pos = start + V(0, d.gearH, 0)
        cf = CFrame.lookAt(pos, pos + dir)
        st.cat.full = (st.thr >= 90) and ((st.cat.full or 0) + dt) or 0
        if st.thr >= 90 and st.cat.full > 1.2 and (st.foldK or 0) < 0.02 then   -- 推满油门一会儿就弹（空格改成下飞机了）；机翼还没展开完不弹
          st.cat.state, st.cat.s, st.cat.v = "launch", 0, 0
          if G.shake then G.shake(0.4) end
          if G.playSound then G.playSound("boom", pos, 1.6) end
        end
      else
        local vEnd = d.stall * 1.8   -- 冲出舰艏的速度（原来按 1.5 倍失速速度的抬头速度再乘 1.2；抬头速度改成 1.2 倍以后弹射照旧）
        st.cat.v += vEnd * vEnd / (2 * len) * dt
        st.cat.s += st.cat.v * dt
        st.spd = st.cat.v
        if st.cat.s >= len then   -- 离舰
          st.ground, st.cat = false, nil
          st.pr = rad(5)
          pos = start + dir * len + V(0, d.gearH + 1, 0)
          cf = CFrame.lookAt(pos, pos + dir) * CFrame.Angles(rad(5), 0, 0)
        else
          pos = start + dir * st.cat.s + V(0, d.gearH, 0)
          cf = CFrame.lookAt(pos, pos + dir)
          st.steamT = (st.steamT or 0) - dt
          if st.steamT <= 0 and G.fxPart then   -- 弹射轨道上一路冒白汽
            st.steamT = 0.05
            local s2 = G.fxPart(Enum.PartType.Ball, V(3, 3, 3), CFrame.new(pos - V(0, d.gearH - 0.5, 0)), RGB(236, 236, 232), Enum.Material.SmoothPlastic, 0.35)
            if G.tween then G.tween(s2, 1.4, { Size = V(9, 9, 9), Transparency = 1 }) end
            game:GetService("Debris"):AddItem(s2, 1.5)
          end
        end
      end
      st.vel = cf.LookVector * st.spd
      st.vdir, st.accV = cf.LookVector, nil
      st.sink = 0
    elseif st.ground then
      -- 地上：机头只能左右转（前轮转向：A / D、Q / E，或者鼠标往哪边），速度够了按 S 抬头（或者鼠标往上抬）就离地
      local aimG = autoDir()
      local lg = cf:VectorToObjectSpace(aimG)
      local steer = G.mobile and 0 or clamp(math.atan2(lg.X, math.max(-lg.Z, 0.05)) * 1.5, -1, 1)
      if yawIn ~= 0 or rollIn ~= 0 or G.mobile then steer = (yawIn ~= 0) and yawIn or rollIn end
      local sk = (st.spd >= 0) and clamp(st.spd / 25, 0.15, 1) or -clamp(-st.spd / 25, 0.15, 0.5)   -- 倒退时前轮转向反过来
      st.visualSteer = steer   -- 画前轮转向用（AirMotion.lua）
      st.yaw -= steer * rad(30) * sk * dt
      -- 航母甲板：没上弹射器滑不快（起飞要靠弹射器）；挂上拦阻索的一路被拉停
      local deck = AD.onDeck(Map, pos.X, pos.Z)
      if st.trap then
        st.spd = math.max(0, st.spd - st.trapA * dt)
        if st.spd < 1 then st.trap = nil end
      elseif deck == "carrier" then
        st.spd = math.min(st.spd, AD.TAXI)
      end
      -- 滑到弹射器起点、机头对正、速度慢：卡上
      if deck == "carrier" and d.carrier and not st.trap and st.spd < 15 then
        local look0 = V(-math.sin(st.yaw), 0, -math.cos(st.yaw))
        for i = 1, #AD.CATS do
          local start, dir = AD.cat(Map, i)
          local rel = V(pos.X - start.X, 0, pos.Z - start.Z)
          local along = rel:Dot(dir)
          local lat = (rel - dir * along).Magnitude
          if math.abs(along) < 12 and lat < 7 and look0:Dot(dir) > math.cos(rad(25)) then
            st.cat = { i = i, state = "hooked" }
            if G.sfx and G.mixHas then G.sfx("skidLand", nil, { vol = 1.2 }) end
            if G.playSound and not G.mixHas then G.playSound("capture", pos) end   -- 卡上：咔一声，不出字
            break
          end
        end
      end
      local look = V(-math.sin(st.yaw), 0, -math.cos(st.yaw))
      pos += look * st.spd * dt
      local g = ground(pos.X, pos.Z)
      local wantUp = pitchIn < -0.3 or (not G.mobile and aimG.Y > math.sin(rad(3)))
      -- 抬头、离地（飞行物理，11-26 晚：原来一到抬头速度就整架抬 4° 飞起来，升力只够一半，离地马上又落回跑道）：到抬头速度拉杆，
      --   机头绕主轮往上抬（每秒 3.5°，最多到擦尾角）；按这一型的升力曲线（带着襟翼）算升力，够托住飞机了才离地——离地时迎角就是抬起的角度；
      --   松杆机头慢慢放回去；刚接地时机头还抬着，也是慢慢放下来（离地时迎角 = 抬起的角度）
      local big = (d.g or 9) < 4   -- 轰炸机、运输机：擦尾角小、抬头慢
      local rotMax = rad(big and 9 or 12)
      if st.spd >= d.vRot and wantUp then
        st.rotP = math.min((st.rotP or 0) + rad(big and 3 or 6) * dt, rotMax)   -- 战斗机一秒多抬到离地姿态（开加力抬头那几秒还在猛加速）
      else
        st.rotP = math.max((st.rotP or 0) - rad(3) * dt, 0)
      end
      local lifted = false
      if (st.rotP or 0) > rad(2) and st.spd >= d.vRot then
        local mass = fmMass(D)
        local rho = FM.atmo(pos.Y / AD.M)
        local Vm = st.spd / AD.M
        local L = 0.5 * rho * Vm * Vm * D.S * FM.CL(D, st.rotP, st.flapK or 0)
        lifted = L >= mass * FM.G * 1.02
      end
      local function pitched(p)   -- 绕主轮（重心正下方的地面）抬机头
        local gp = p - V(0, d.gearH, 0)
        return CFrame.lookAt(gp, gp + look) * CFrame.Angles(st.rotP or 0, 0, 0) * CFrame.new(0, d.gearH, 0)
      end
      if lifted then   -- 离地：高出接地判定线一点、带一点往上的速度（原来只高 0.3 格、速度是平的，下一帧正好又判成接地，一路在跑道上弹）
        st.ground = false
        st.pr = rad(2)
        pos = V(pos.X, g + d.gearH + 1.2, pos.Z)
        cf = pitched(pos)
        st.rotP = 0
        st.liftVy = 1.5 * AD.M   -- 下面算 st.vel 时加上（离地瞬间的爬升率约 1.5 米 / 秒）
      elseif pos.Y - d.gearH > g + 2.5 then   -- 冲出甲板 / 跑道尽头：掉下去
        st.ground = false
        st.rotP = 0
        cf = CFrame.lookAt(pos, pos + look)
      else
        pos = V(pos.X, g + d.gearH, pos.Z)
        cf = ((st.rotP or 0) > 1e-4) and pitched(pos) or CFrame.lookAt(pos, pos + look)
      end
      st.vel = look * st.spd
      if st.liftVy then
        st.vel = st.vel + V(0, st.liftVy, 0)
        st.liftVy = nil
      end
      st.vdir, st.accV = (st.ground and look) or cf.LookVector, nil
      st.sink = 0
    else
      -- 天上：六自由度飞行物理（FlightModel.lua，用户 11-26 晚：每型自己的重量、推力、翼面积、升力、阻力、过载上限、失速迎角、转动惯量、稳定性、阻尼）——
      --   键盘 / 手机摇杆是驾驶杆（电传：拉杆要过载、压杆要滚转角速度、松杆保持航迹和坡度；机械操纵：杆对舵面，松杆按自己的短周期回稳）；
      --   鼠标瞄准、光电吊舱、飞出作战区自动掉头是教官给过载、滚转角速度。原来那套「要几个 g 就有几个 g、滚转一阶 0.085 秒」的运动学去掉了
      -- 别处直接改了位置、姿态、速度（服务器拉回、测试摆姿态、出界拦回……）：按改过的重新起步（航炮后坐那点抖动不算）
      if F.live and st.fmCF and ((cf.Position - st.fmCF.Position).Magnitude > 0.05 or cf.LookVector:Dot(st.fmCF.LookVector) < 0.99995
        or cf.UpVector:Dot(st.fmCF.UpVector) < 0.99995 or (st.vel - st.fmVel).Magnitude > 0.05) then
        F.live = false
      end
      if not F.live then   -- 刚离地 / 弹射离舰 / 服务器拉回 / 空中出生：按现在的姿态、速度起步（发动机转速接着用）
        local _, _, _, r00, r01, r02, r10, r11, r12, r20, r21, r22 = cf:GetComponents()
        local v0 = (st.vel and st.vel.Magnitude > 1) and st.vel or cf.LookVector * st.spd
        FM.reset(F, { r00, r01, r02, r10, r11, r12, r20, r21, r22 }, v0.X / AD.M, v0.Y / AD.M, v0.Z / AD.M, st.pr or 0)
        F.flap = st.flapK or 0   -- 襟翼是放着的（地上滑跑时 FlightModel 不推演，它那份襟翼还停在 0：离地头两秒少了襟翼的升力）
        F.live = true
      end
      local p0 = cf.Position
      local gH = ground(p0.X, p0.Z)
      local inp = { thr = apc and math.max(st.thr, 92) or st.thr, gear = st.gear, flap = st.flapK or 0, brake = (not G.mobile and key(Enum.KeyCode.B)) or false }
      if stickMode then
        inp.mode, inp.sx, inp.sy, inp.sz = "stick", rollIn, -pitchIn, yawIn   -- W 推杆（低头）、S 拉杆
        inp.lin = kb and not G.mobile   -- 键盘：杆量是按住多久匀速推出来的，飞控不再过给摇杆的那道三次方（FlightModel inp.lin）
        inp.level = rollIn == 0
        -- 贴着跑道 / 甲板原来松杆机翼自动摆平（levelHard）：用户 11-30「飞机不管在什么角度 做任何动作都不要回正」——去掉（下沉率保护照旧）
        inp.ovr = st.ovr and not landAid   -- T 解除迎角限制（过失速机动）；进近着陆时照常限制
        -- 教官管着迎角（用户 11-28 夜「我急转弯的时候 飞机乱摆头」）：键盘、手机摇杆急转弯拉满杆不进失速（FlightModel inp.guard）；
        --   按 T 解除限制时照旧放开
        inp.guard = not inp.ovr
      else
        inp.mode, inp.n, inp.p, inp.r = "cmd", st.nCmd, rc, st.yawCmd
      end
      local env = { m = mass, h = p0.Y / AD.M, agl = math.max(0, (p0.Y - d.gearH - math.max(gH, 0)) / AD.M), dCD0 = dCD0, thrK = thrK, out = st.out,
        nzK = math.min(1, (D.m0 + 0.6 * D.fi + 1000) / mass),   -- 重了过载上限按重量打折
        -- 航迹跟机头 + 拉杆要俯仰角速度：往哪拉就往哪飞，拉得猛掉速（用户 11-30；FlightModel FM.sub）。起落架放着（进近、着陆、起飞）不开：
        --   降落照真的物理（不然进近时被托着飘、落点往后拉长）
        pathFollow = (st.gear or 0) < 0.5 }
      if wa then
        env.ctlK = wa.ctl
        if wa.tail then env.pitchK, env.Mext = 0.25, 0.04 * math.sin(os.clock() * 2.3) end   -- 没了平尾：俯仰不受控、上下乱晃
        if wa.wing then env.liftK, env.Lext = 0.55, (wa.wing == "L") and -0.045 or 0.045 end   -- 断翼：升力少一半、往断的那边滚
        env.ko = wa.ko   -- 飞行员昏迷：松了杆，机头慢慢掉下去
      end
      st.airbrake = inp.brake
      st.fmInp = inp   -- 测试看飞控这一帧拿到的输入
      local dx, dy, dz = FM.step(F, D, dt, inp, env)
      if st.trig and (st.gunAmmo or 0) > 0 then   -- 航炮的后坐：开火时掉一点速度（30 毫米炮的后坐力有几吨）
        -- 12-19：按这门炮的后坐力（AirDefs recoil，千牛）÷ 这架飞机的质量（空重 + 半箱油）：A-10 打 GAU-8 每秒掉 2 米 / 秒多、
        --   歼-6 三门 30 毫米一起打掉得最狠、F-15 的 M61 几乎觉不出来（原来一律 1.8 米 / 秒²）
        local gw = AD.W[st.d.gun or ""]
        local acc = (gw and gw.recoil) and (gw.recoil * 1000 / math.max(3000, (D.m0 or 12000) + 0.5 * (D.fi or 3000))) or (5 / AD.M)
        local k = math.max(0, 1 - acc * dt / math.max(F.Va, 1))
        F.vx, F.vy, F.vz = F.vx * k, F.vy * k, F.vz * k
      end
      -- 降落辅助：离地 25 格以内把下沉率收到 6～14 格 / 秒（越低越小）——真飞机接地前的拉平（加上地效）；
      --   玩家把准心压在跑道上、速度别太快就落得住（下沉过了 30 格 / 秒判摔）
      if landAid and landAid < 25 then
        local vyT = -(6 + 8 * landAid / 25) / AD.M
        if F.vy < vyT then
          local sp = math.sqrt(F.vx * F.vx + F.vy * F.vy + F.vz * F.vz)
          local vy = approach(F.vy, vyT, 1.2 * sp * dt)
          local hz = math.sqrt(F.vx * F.vx + F.vz * F.vz)
          if hz > 1e-3 then
            local k = math.sqrt(math.max(0, sp * sp - vy * vy)) / hz
            F.vx, F.vz, F.vy = F.vx * k, F.vz * k, vy
          end
        end
      end
      do   -- 速度上限（服务器只认 1.6 倍最大平飞速度以内；俯冲到这里早该撕翼了）
        local sp = math.sqrt(F.vx * F.vx + F.vy * F.vy + F.vz * F.vz)
        local cap = d.vMax * 1.45 / AD.M
        if sp > cap then
          local k = cap / sp
          F.vx, F.vy, F.vz = F.vx * k, F.vy * k, F.vz * k
        end
      end
      pos = p0 + V(dx, dy, dz) * AD.M
      cf = CFrame.new(pos.X, pos.Y, pos.Z, F.qx, F.qy, F.qz, F.qw)
      local v0 = st.vel
      st.vel = V(F.vx, F.vy, F.vz) * AD.M
      st.spd = st.vel.Magnitude
      st.vdir = (st.spd > 1e-3) and st.vel.Unit or cf.LookVector
      if v0 then   -- 加速度（镜头用：过载把镜头甩开）
        local acc = (st.vel - v0) / math.max(dt, 1e-3)
        st.accV = (st.accV or acc):Lerp(acc, math.min(1, dt * 6))
      end
      st.pr, st.rr, st.yr = F.q, F.p, F.r
      local n = F.nz
      st.gLoad = n
      st.aoaDeg = deg(F.al)
      st.stallK = F.stallK
      st.thrust = F.T
      -- 舵面、推力矢量喷口跟着真的舵偏（AirModels：c.pit 拉杆为正、c.rol 右滚为正、c.yaw 机头往右为正）
      st.c.pit = clamp(-F.de / D.der, -1, 1)
      st.c.rol = clamp(F.da / D.dar, -1, 1)
      st.c.yaw = clamp(-F.dr / D.drr, -1, 1)
      local spd = st.spd
      -- 超速 / 过载撕翼（用户 11-25「全部都做」⑪：战雷里超过极限速度、过载撕掉机翼）：超过这一型的海平面最大允许速度（FlightModel 的 vne）
      --   或过载门槛（设计过载的 1.45 倍：破坏载荷）连着 0.8 秒——报服务器（WtAir.lua G.ACT.wtaOver，一边机翼撕掉）；快到了屏幕上警告
      --   极限速度按表速、马赫数算（门槛 st.vneI / st.machLim，进飞机时定的；FM.vneLim / FM.overK）
      do
        local overK, iasM = FM.overK(st.vneI or (D.vne * 1.03), st.machLim or 2.6, spd / AD.M, pos.Y / AD.M)
        st.ias, st.overK = iasM * AD.M, overK
        local fast = overK > 1
        local gLim = d.gLim or math.max(3.5, D.nzP * 1.45)
        local over = fast or n > gLim
        if over and not st.ground then
          st.overT = (st.overT or 0) + dt
          if st.overT > (fast and 1.5 or 0.8) and not st.overSent then   -- 超速给 1.5 秒（过载照旧 0.8 秒）
            st.overSent = true
            G.R.Act:FireServer("wtaOver", fast and "speed" or "g")
          end
        else
          st.overT = math.max(0, (st.overT or 0) - dt * 2)
        end
        if (overK > 0.92 or n > gLim * 0.9) and os.clock() > (st.overWarnT or 0) and G.toast then   -- 九成二就警告（原来九成五，来不及）
          st.overWarnT = os.clock() + 2
          G.toast(T((overK > 0.92) and "wta.warnSpeed" or "wta.warnG"), "bad")
        end
      end
      st.sink = 0
      -- 撞地 / 落地
      local g = ground(pos.X, pos.Z)
      -- 阿哈加尔坦克战场外面：按远处地形画出来的那一层（HoggarFar 楔形拼的三角形，和地形函数差一点）——看得见的地面就是撞的地面
      --   （12-01「天上有空气墙会撞死飞机」）；里面（体素）、别的图照旧
      local fg = G.farGround and G.farGround(pos.X, pos.Z)
      if fg then g = fg elseif pos.Y - d.gearH <= g + 0.3 then g = seenGround(pos.X, pos.Z, pos.Y, g) end   -- 地形还没写到的山：按看得见的算
      if pos.Y - d.gearH <= g + 0.3 then
        local fw = cf.LookVector
        local bank = math.abs(deg(math.asin(clamp(cf.RightVector.Y, -1, 1))))
        local pitch = deg(math.asin(clamp(fw.Y, -1, 1)))
        local deckK = AD.onDeck(Map, pos.X, pos.Z)
        local landable = g > 0.4 or deckK ~= nil
        -- 用户：把降落做好——姿态放宽一点（下沉 30 格 / 秒、坡度 25°、俯仰 −10°～25° 以内）；
        --   姿态对、只是太快（1.5 倍着陆速度以内）：不摔，贴着跑道飘（地效托着、落不下去），提示收油门，慢到能落了就接地；
        --   航母上尾钩放着、飘过拦阻索区照样挂上（真舰载机是全推力着舰、靠拦阻索拉停）
        local attOk = st.gear > 0.9 and landable and st.vel.Y > -30 and bank < 25 and pitch > -10 and pitch < 25
        local hookOk = deckK == "carrier" and (st.c.hook or 0) > 0.5 and AD.inWires(Map, pos.X, pos.Z)
        if attOk and st.spd >= d.landMax and st.spd < d.landMax * 1.5 and not hookOk then
          pos = V(pos.X, g + d.gearH + 0.5, pos.Z)
          st.vdir = V(st.vdir.X, math.max(st.vdir.Y, 0), st.vdir.Z).Unit
          st.spd = math.max(0, st.spd - 14 * dt)   -- 地效 + 拉平的迎角：比空中多掉一点速度
          st.vel = st.vdir * st.spd
          if st.fm and st.fm.live then st.fm.vx, st.fm.vy, st.fm.vz = st.vel.X / AD.M, st.vel.Y / AD.M, st.vel.Z / AD.M end
          cf = cf - cf.Position + pos
          st.floatT = os.clock()
        elseif attOk and (st.spd < d.landMax or (hookOk and st.spd < d.landMax * 1.5)) then
          st.ground = true
          st.yaw = math.atan2(-fw.X, -fw.Z)
          st.rotP = clamp(rad(pitch), 0, rad(12))   -- 主轮先着地：机头还抬着，滑跑里慢慢放下来（地上那段每秒 3°）
          pos = V(pos.X, g + d.gearH, pos.Z)
          cf = CFrame.lookAt(pos, pos + V(fw.X, 0, fw.Z))
          st.sink, st.pr, st.rr, st.yr = 0, 0, 0, 0
          if st.fm then st.fm.live = false end   -- 下次离地按那时的姿态重新起步
          -- 接地：不按 W 就自动收到慢车（地上油门收到底就自动刹车，五六秒停住、停稳补给）；按住 W 是连续起降
          if not up and st.thr <= 100 then st.thr = 0 end
          if G.shake then G.shake(0.15) end
          touchdown(-(st.vel.Y or 0), true)
          -- 航母：尾钩放着、落在拦阻索区，被拦阻索拉停（85 格内停住）
          if AD.onDeck(Map, pos.X, pos.Z) == "carrier" and (st.c.hook or 0) > 0.5 and AD.inWires(Map, pos.X, pos.Z) then
            st.trap, st.trapA = true, math.max(20, st.spd * st.spd / (2 * 85))
            if G.shake then G.shake(0.5) end
          end
        else
          crash("ground", string.format("机身高 %.0f、地面 %.0f（%s）、速度 %.0f、下沉 %.0f、坡度 %.0f°、俯仰 %.0f°、起落架 %.1f",
            pos.Y, g, fg and "画出来的远处地形" or "地形函数", st.spd or 0, -(st.vel and st.vel.Y or 0), bank, pitch, st.gear or 0))
        end
      end
    end
    st.cf = cf
    if st.fm and st.fm.live then st.fmCF, st.fmVel = cf, st.vel end   -- 飞行物理这一帧的结果（下一帧看别处改没改过）
    -- 起落架（用户：起飞自动把起落架收了）：离地爬过 15 米、还在往上爬就自动收一次；这次起飞只收一次，之后按 G 放下就听玩家的；
    --   地上一直放着，落地重置
    --   对标战雷（用户 11-27「你看一下战雷有没有自动收起落架这些 对标」）：战雷里起落架是自己按 G 收放的（没有自动收），襟翼有自动管理——
    --   这里自动收起落架留着（用户早先要的），设置「起飞后自动收起落架」能关；襟翼照战雷自动（下面）
    if st.ground then
      st.gearWant, st.gearAuto = 1, false
    elseif G.autoGearOff then
      st.gearAuto = true   -- 关了：这一趟不再自动收
    elseif not st.gearAuto and st.gearWant > 0.5 and st.vel and st.vel.Y > 0.5 then
      local p0 = cf.Position
      if p0.Y - d.gearH - math.max(ground(p0.X, p0.Z), 0) > 15 * AD.M then
        st.gearAuto, st.gearWant = true, 0
        if G.toast then G.toast(T("coach.gearAuto"), "info") end
      end
    end
    -- 起落架放着超速（⑪）：超过 vGear（默认不开加力最大平飞的六成）1.2 秒——报服务器，起落架坏了以后放不下来（只能机腹迫降）
    if st.em and st.em:GetAttribute("WtaGear") == false then st.gearWant = 0 end
    if st.gear > 0.3 and not st.ground and st.spd > (d.vGear or (d.vMil or 300) * 0.6) and not st.gearSent then
      st.gearOverT = (st.gearOverT or 0) + dt
      if st.gearOverT > 1.2 then
        st.gearSent = true
        G.R.Act:FireServer("wtaOver", "gear")
      end
    else
      st.gearOverT = 0
    end
    st.gear = approach(st.gear, st.gearWant, dt / 2.5)
    st.c.gear = st.gear
    -- 尾焰、喷口调节片、红外特征跟着发动机真实的状态走（第七十三包：FlightModel.engine 的转速惯性、加力点火延时、加力级慢慢推上去），
    --   不跟油门杆——推油门杆到加力，先转速上来、零点几秒后加力才点着，火舌从短到长；收油门火先灭、转速慢慢掉
    st.c.thr = st.thrE or st.thr
    -- 襟翼（战雷的自动襟翼）：放着起落架、慢的时候放着陆襟翼（全放）；收着起落架、速度不快（2.2 倍失速以下）拉 2.5 g 以上放战斗襟翼（三成，
    --   多一点升力好转弯）；快了自己收（不会被吹坏）
    local wantFlap = 0
    if st.gear > 0.5 and st.spd < d.stall * 1.6 then wantFlap = 1
    elseif not st.ground and d.kind == "jet" and (st.gLoad or 1) > 2.5 and st.spd < d.stall * 2.2 then wantFlap = 0.33 end
    st.c.flap = wantFlap
    st.flapK = approach(st.flapK or 0, st.c.flap, dt / 2)   -- 襟翼放下 / 收起要两秒（升力、阻力按它）
    st.c.can = 0   -- 座舱盖全程关着（用户 12-01「然后飞机座舱盖不要打开 全部全程关闭」；原来停稳、收了油门就掀开）
    -- 折翼（用户：飞机机翼折叠没有动画）：原来直接 0 / 1 一下就折好；现在约 4 秒折起 / 展开（真机十几秒，游戏里缩短），
    --   一上来就停在甲板上的直接是折着的；推油门就开始展开，展开完才能弹射
    local foldWant = (d.fold and st.ground and st.thr < 5 and st.spd < 3 and AD.onDeck(Map, pos.X, pos.Z)) and 1 or 0
    if st.foldK == nil then st.foldK = foldWant end
    st.foldK = approach(st.foldK, foldWant, dt / 4)
    st.c.fold = st.foldK
    st.c.hook = (d.gear and d.gear.hook and st.gear > 0.9 and not st.ground) and 1 or 0
    st.c.brk = (key(Enum.KeyCode.B)) and 1 or 0
    st.c.rpm = st.thr
  end

  ---------------------------------------------------------------- 物理：直升机

  -- 直升机（用户：直升机操作感觉不太真实）：按真直升机的道理飞——旋翼拉力沿桨盘法线，桨盘往哪倾就往哪加速：
  --   W / S 前推后拉驾驶杆（低头加速、抬头减速 / 后退）；姿态有惯性（二阶弹簧），松杆自动回平；
  --   低速（悬停附近）松杆时自动往反方向带一点把飘移收住，快的时候松杆就保持平飞、靠阻力慢慢减速（要停下来得抬头拉一下）；
  --   W / S 总距（W 升、S 降；11-28 前是 E / Q）：拉力大小（同样的总距，机身一倾、竖直方向的拉力就小了，会掉高度）；不按时自动把升降速度收到 0（定高）；
  --   A / D 脚蹬：偏航角速度，有惯性；速度上来以后压坡度就会转弯（协调转弯），尾翼让机头顺着来流（风标效应）；
  --   平移升力（二十几格每秒以上旋翼效率高一点）、地效（离地一个旋翼直径以内托得更稳）；最高平飞速度、爬升率照型号表
  --   （第七十三包起受力、姿态、旋翼转速都由 HeliPhys 的刚体 + 教官算，见下面「刚体」那段；上面这些按键的意思没变）
  local function heliPhysics(dt)
    local d = st.d
    local P = HP.params(d)
    -- 用户：桨盘对着哪里往哪飞（按受力算，要有物理引擎的感觉），准心决定机头朝向——
    --   鼠标转准心（镜头），机头跟着准心转：尾桨有惯性，最快 d.yaw 度 / 秒，起转、停住都要一会儿（按住 C 自由看，机头不跟）
    --   准心往下 / 往上：桨盘前倾 / 后仰（往前飞 / 带杆刹车、倒飞），A / D 桨盘左右倾（侧飞）；W 升、S 降；空格下飞机
    --   拉力顺着桨盘法线：倾得越多水平推力越大、往上托的越少（猛一推杆先掉一点高度）；速度有惯性，松杆桨盘回平但人还往前冲，靠阻力慢慢停
    --   快速前飞时转机头，桨盘自动往那边压坡度（协调转弯），航迹跟着机头弯过去；侧面阻力大，侧飞快不起来
    -- 照战雷的鼠标瞄准（用户 11-28「直升机……反正就弄成和战雷一样就行」；战雷开发日志：鼠标定直升机要去的方向，
    --   教官管周期变距和脚蹬，总距玩家自己管）：W / S 总距（升 / 降，松开自动定高）、鼠标准心定方向（往下前倾往前飞、往上后仰减速）、
    --   A / D、Q / E 侧飞（11-29 起 Q / E 也是侧飞，原来是转机头）。原来 E / Q 升降、W / S 前推后拉
    local fwdIn = 0
    local sideIn, adIn = 0, 0
    local yawIn = 0
    -- 按键都在设置里能改（用户 11-30「设置里要能调这些」：Settings.lua 的「直升机按键」，G.heliKeys）
    local K = G.heliKeys or {}
    local function kd(kc, dflt) return key(kc or dflt) end
    local hov = st.hover == true and not G.mobile
    local upIn
    if hov then
      -- 悬停（用户 11-30「h 键改成悬停：悬停时摁 shift 往上、z 往下，ad 在保持高度的前提左右倾斜，ws 前后」）：松开升降键就定住这个高度
      local dk = K.down or Enum.KeyCode.Z
      upIn = (kd(K.up, Enum.KeyCode.LeftShift) and 1 or 0) - ((key(dk) and not (st.eo and dk == Enum.KeyCode.Z)) and 1 or 0)   -- 光电里 Z 是变焦
    else
      upIn = ((kd(K.colUp, Enum.KeyCode.W) or (touch and touch.up)) and 1 or 0)
        - ((kd(K.colDown, Enum.KeyCode.S) or (touch and touch.down)) and 1 or 0)
    end
    if not G.mobile then
      -- 用户 11-30「eq 改成机头朝右朝左倾斜」「ad 改成最多能滚 180 度，但是直升机不要引入飞机那个操作系统」（原来 11-29 起 A / D、Q / E 都是侧飞）：
      --   A / D 滚转：按住桨盘一直往那边滚，最多滚到 180°（倒过来），松开慢慢回平——还是直升机自己这套（拉力顺着桨盘，歪得越多往上托的越少，
      --     滚过 90° 拉力朝下、往下掉），不是固定翼的飞控；
      --   Q / E 脚蹬：机头在准心的方位上再往左 / 右偏，按住一直转、最多偏 90°（尾桨的转速），松开停在那儿（不回正）
      --   悬停时：A / D 桨盘往左 / 右倾（照型号的倾角，高度照样定住：往旁边平移），W / S 桨盘前倾 / 后仰（往前 / 往后飞），鼠标只管机头方位
      local lr = (kd(K.rollR, Enum.KeyCode.D) and 1 or 0) - (kd(K.rollL, Enum.KeyCode.A) and 1 or 0)
      if hov then
        sideIn = lr
        fwdIn = (kd(K.fwd, Enum.KeyCode.W) and 1 or 0) - (kd(K.back, Enum.KeyCode.S) and 1 or 0)
      else
        adIn = lr
      end
      st.qeIn = (kd(K.yawR, Enum.KeyCode.E) and 1 or 0) - (kd(K.yawL, Enum.KeyCode.Q) and 1 or 0)
    end
    if G.mobile and controls then
      local ok, mv = pcall(function() return controls:GetMoveVector() end)
      if ok and typeof(mv) == "Vector3" then
        if math.abs(mv.Z) > 0.1 then fwdIn = -mv.Z end
        if math.abs(mv.X) > 0.1 then yawIn, sideIn = mv.X, 0 end   -- 手机没有鼠标：摇杆左右转机头
      end
    end
    local GS = GR or 27.5
    local M = AD.M
    local maxT = rad(d.tilt)
    local f = V(-math.sin(st.yaw), 0, -math.cos(st.yaw))
    local r = V(math.cos(st.yaw), 0, -math.sin(st.yaw))
    local hv = st.hv
    local spd = hv.Magnitude
    local vf, vr = hv:Dot(f), hv:Dot(r)
    local g0 = ground(st.cf.Position.X, st.cf.Position.Z)
    local agl = st.cf.Position.Y - d.gearH - math.max(g0, 0)
    -- 机头：朝准心（镜头方位）转，角速度有上限、有角加速度（尾桨）；在地上转速够了才能原地慢慢转
    local maxR = rad(d.yaw)
    local yrWant
    if G.mobile then
      yrWant = -yawIn * maxR
    else
      -- Q / E 的偏角：按住往那边加（尾桨的转速），最多 90°；松开停在那儿（用户 11-30「直升机的 qe 不要有回正」：原来松开收回 0、机头转回准心）。
      --   往右（E）是方位角减小；在地上不转
      --   12-02 晚用户「直升机qe机头转向过于灵敏」：原来按住就按满尾桨转速（60～85°/秒）偏，点一下就是二三十度；
      --   现在最快三成（18～25°/秒），起转、停住各要三分之一秒——点一下只偏两三度，按住一秒偏二十度左右
      st.qeRate = approach(st.qeRate or 0, (st.ground and 0 or (st.qeIn or 0)) * maxR * 0.3, maxR * 0.9 * dt)
      if st.qeRate ~= 0 then
        st.yawOff = clamp((st.yawOff or 0) - st.qeRate * dt, -math.pi / 2, math.pi / 2)
      end
      st.yawOff = st.yawOff or 0
      yrWant = clamp(angDiff(st.yaw, (st.noseYaw or st.camYaw) + st.yawOff) * 3.2, -maxR, maxR)
    end
    if st.ground then yrWant = 0 end   -- 停在地上不能原地转（用户 11-29「在地面不应可以转身」）：离了地机头才转过去
    -- （机头真正转多快由下面的物理算：尾桨拉力、反扭矩、垂尾风标；转速上限照旧是型号表的 d.yaw）
    -- 驾驶杆 → 桨盘想要的倾角（俯仰：负的是低头 = 往前倾）；松杆桨盘回平
    --   用户 11-22：「准心决定机头对准哪里——鼠标准心往下，螺旋桨对准前面，往前飞；准心突然往上，直升机受力往后和往上」：
    --   电脑上俯仰跟着准心（镜头的俯仰）：准心比平常那个略往下看的角度（AIM0）低多少，机头、桨盘就往前倾多少（到型号的最大倾角为止），
    --   高多少就往后仰多少（W / S 是总距，不再前推后拉）；按住 C 自由看时停在按下那一刻的俯仰；手机没有鼠标照旧用摇杆前后
    local tP = -fwdIn * maxT
    local pDown, pUp = maxT, maxT   -- 机头往下 / 往上最多倾多少
    if not G.mobile then
      local AIM0 = -0.15   -- 坐进来时镜头的俯仰（略往下看）：这时桨盘是平的
      local aimP = st.nosePitch or st.camPitch or AIM0
      if hov then aimP = AIM0 end   -- 悬停：前后归 W / S，鼠标上下不管桨盘
      -- 用户 11-30「准心往下移动机头压不下去，往上机头也上不去」：原来机头 = (准心 − AIM0) × 1.15、限在型号的最大倾角（22～26°）里——
      --   准心往下压 40°，机头还是只低 26°，机炮、火箭打不到下面；往上也抬不过 26°（想抬头往上打导弹抬不起来）。
      --   现在跟手的比例照旧（准心略往下看时机头平），只是上下限放开：往下最多 60°、往上最多 45°（战雷直升机的鼠标瞄准差不多）——
      --   准心往下压 50°，机头也低 48° 左右，指着准心那一片；往上抬 30°，机头抬 44°。倾得越多水平推力越大、往上托的越少：
      --   往下压得猛就是俯冲、掉高度（按 W 拉总距顶住），往上抬是刹车、倒飞、拉平往上顶
      tP = (aimP - AIM0) * 1.15 - fwdIn * maxT
      pDown, pUp = math.max(maxT, rad(60)), math.max(maxT, rad(45))
    end
    -- A / D 滚转（见上），有惯性（用户 11-30「直升机依旧要有惯性」）：滚转角速度按 ROLLA 的角加速度慢慢起来（约半秒到 ROLLR），
    --   松手照这个角加速度慢慢收住（顺着再滚一小段）、停住以后才慢慢回平；最多 180°。机身真正滚多快由下面的刚体算（桨毂力矩、转动惯量）
    local ROLLR, ROLLA = rad(110), rad(240)
    if st.ground then
      st.rollV, st.rollT = 0, 0
    else
      st.rollV = approach(st.rollV or 0, adIn * ROLLR, ROLLA * dt)
      st.rollT = (st.rollT or 0) + st.rollV * dt
      if math.abs(st.rollT) >= math.pi then st.rollT, st.rollV = clamp(st.rollT, -math.pi, math.pi), 0 end
      if adIn == 0 and math.abs(st.rollV) < 1e-3 then st.rollT = approach(st.rollT, 0, ROLLR * 0.5 * dt) end
    end
    local tR = sideIn * maxT + st.rollT
    -- 往前飞得快时转机头：桨盘自动压坡度——要的侧向加速度 = 转弯的向心那份（速度 × 角速度）+ 消掉侧滑的那份（没按 A / D 时），
    --   tan 坡度 = 侧向加速度 / g；坡度给的侧向力把航迹拉着跟机头弯过去（压不过来的那一截就是侧滑，靠侧面阻力慢慢吃掉）
    if not st.ground and math.abs(st.rollT) < maxT then   -- 自动压坡度（协调转弯）只在没自己滚的时候
      -- 只算玩家要的那个方向的转弯（第七十三包：机身被反扭矩、气流拧着转的那份不算——大下降率里扭矩反过来，机头乱转，原来跟着压坡度左右晃）
      local yrC = (st.yr * yrWant > 0) and math.sign(st.yr) * math.min(math.abs(st.yr), math.abs(yrWant)) or 0
      local aLat = spd * -yrC - ((sideIn == 0 and adIn == 0) and vr * 0.8 or 0)
      -- 第七十三包（真的受力）：坡度给的侧向力才是让航迹拐弯的力（机身侧面的阻力没多大），坡度上限放到 45°——原来按型号表的倾角（二十几度）封顶，
      --   一百多公里每小时转 90° 机头，航迹五秒只拐过去一半，一路侧滑
      local bankMax = math.max(maxT, rad(45))
      tR += clamp(math.atan(aLat / GS), -bankMax, bankMax) * smooth(12, 40, vf) * (1 - math.abs(st.rollT) / maxT)
    end
    tP, tR = clamp(tP, -pDown, pUp), clamp(tR, -math.pi, math.pi)
    if st.ground then tP, tR = 0, 0 end
    -- 刚体（HeliPhys，第七十三包）——原来这里是手调的：桨盘姿态二阶弹簧直接追准心、拉力 = 重力 ×（1 + 总距 × 型号表的爬升率）× 平移升力 8% × 地效 10%、
    --   阻力按「桨盘倾到底正好飞到最大速度」反推、旋翼转速每秒涨 22%。现在整架当刚体：上面按键 / 准心给的还是「想要的姿态、升降、机头转速」，
    --   由教官（HP.instructor，同战雷的教官）去打周期变距、总距、脚蹬——它只能用这一型真有的：
    --   · 桨毂力矩：跷跷板式（AH-1、UH-1N）滚得慢，无铰式（虎、OH-1、AH-1Z）快；桨盘倾斜有滞后，往前飞桨盘自己往后倒（速度越快机头越要往下压）
    --   · 功率：悬停用掉几成、最大平飞、爬升率都是算出来的（挂得重、油多、海拔高爬不动）；按住 W 是用到最大扭矩，超了旋翼转速掉、拉力跟着掉
    --   · 旋翼转速：熄火（没油 / 发动机打坏）靠下降的气流带着转（自转），教官放总距保转速；快落地按 W 拿旋翼的动能拉平缓冲
    --   · 尾桨：反扭矩、尾桨打断机身被拧着转；悬停时尾桨把机身往一边推（机身歪 2° 上下）
    --   · 涡环：悬停附近垂直往下降太快（超过悬停诱导速度的三成），拉力一抖一抖地掉、机身抖——往前飞就出来了
    --   · 地效（离地一个旋翼直径以内省功率）、平移升力（往前飞省诱导功率）都在旋翼的入流里，不另乘系数
    local hb = st.hb
    if not hb or hb.d ~= d then
      hb = HP.body(P, { 0, 0, 0 }, { 1, 0, 0, 0, 1, 0, 0, 0, 1 }, { 0, 0, 0 }, "fly", clamp((st.rpm or 0) / 100, 0, 1.1))
      hb.d, hb.C, hb.out, hb.E, hb.want = d, {}, {}, {}, {}
      st.hb = hb
    end
    -- 位置、姿态、速度以 st 为准（重生、出界拉回、升限改的都是 st），物理只接着管角速度、桨盘、旋翼、总距
    local px, py, pz, r00, r01, r02, r10, r11, r12, r20, r21, r22 = st.cf:GetComponents()
    local R = hb.R
    hb.p[1], hb.p[2], hb.p[3] = px / M, py / M, pz / M
    R[1], R[2], R[3], R[4], R[5], R[6], R[7], R[8], R[9] = r00, r01, r02, r10, r11, r12, r20, r21, r22
    hb.v[1], hb.v[2], hb.v[3] = hv.X / M, (st.vy or 0) / M, hv.Z / M
    -- 发动机 / 受伤（战雷式受伤 WtAir.lua）：发动机打坏功率打折、打没了熄火；旋翼受伤拉力打折；尾桨打断没有尾桨拉力；飞行员昏迷没人管杆
    local wa = G.wtaFlight and G.wtaFlight(st.em)
    local engK = (st.out and 0) or (wa and wa.eng) or 1
    hb.S.mode = (engK > 0) and "fly" or "off"
    local E = hb.E
    E.m = HP.mass(P, st.fuel or 1, st.load, st.stores, d.gun, st.gunAmmo, d.st)
    E.h = py / M
    E.z = (py - math.max(g0, 0)) / M + P.hubY   -- 桨毂离地（地效）
    E.engK, E.rotK, E.tailOut = engK, (wa and wa.lift) or 1, (wa and wa.tail) or false
    -- 想要的：姿态（准心 / A、D）、机头转速（准心方位 / Q、E）、升降（W / S，松开定高）
    local want = hb.want
    want.pitch, want.roll, want.r = tP, tR, yrWant
    want.colMax, want.colDirect, want.vy = nil, nil, nil
    local spdM = spd / M
    if hov then   -- 悬停：没按前后 / 左右就收住飘移（不管多快）
      want.driftF, want.driftR = (fwdIn == 0) and 1 or 0, (sideIn == 0) and 1 or 0
    else          -- 平常：悬停附近（两米 / 秒以下全收、六米 / 秒以上不管：再快是在飞，松杆就接着往前飘，要刹车自己抬头）、没推杆的那个方向收住飘移
      local slow = 1 - smooth(2, 6, spdM)
      want.driftF = slow * (1 - smooth(0, rad(6), math.abs(tP)))
      want.driftR = (adIn == 0 and sideIn == 0) and slow or 0
    end
    local aglM = math.max(agl, 0) / M
    if wa and wa.ko then
      -- 飞行员昏迷：没人管杆——周期变距回中、总距掉到底往下掉
      want.pitch, want.roll, want.r, want.colDirect, want.driftF, want.driftR = 0, 0, 0, 0.15, 0, 0
    elseif st.ground and upIn <= 0 then
      want.colDirect = 0   -- 停在地上：总距放到底
    elseif hov then
      -- 悬停定高（H）：按着升 / 降每秒 4 米、记下松手时的高度；松开按高度差拉回去
      if upIn ~= 0 or not st.hoverAlt then
        st.hoverAlt = py
        want.vy = upIn * 4
      else
        want.vy = clamp((st.hoverAlt - py) / M * 0.6, -4, 4)
      end
    elseif upIn > 0 then
      want.colMax = true   -- W：总距拉到发动机给得出的最大（扭矩 100%）
    elseif upIn < 0 then
      -- S：往下降——悬停附近每秒 5 米（再快就进涡环，教官不替你挡）、往前飞着最多 11 米；离地近了慢下来（落地不摔）
      want.vy = -clamp(aglM * 0.35, 1.5, 5 + 6 * smooth(8, 30, spdM))
    else
      want.vy = 0   -- 松开：定住升降
      -- 往前飞着抬头（拉平 / 刹车）：总距不动——桨盘往后仰、迎面的气流从下往上穿过桨盘，拉力变大，速度换成高度（往上飘，同真机）；
      --   慢到十二米 / 秒以下或者机头放平了，教官再接着定高
      if tP > rad(6) and spdM > 12 and not st.ground then want.vy, want.colDirect = nil, hb.col end
    end
    -- 积分（一帧掉得多时分几小步：桨盘挥舞的滞后只有几十毫秒）
    local C, out = hb.C, hb.out
    local n = clamp(math.ceil(dt * 60 - 0.01), 1, 4)
    local h = dt / n
    for _ = 1, n do
      HP.instructor(P, hb, E, want, h, C)
      HP.bodyStep(P, hb, C, E, h, out)
    end
    hb.w[2] = clamp(hb.w[2], -3.2, 3.2)   -- 尾桨打断以后被反扭矩拧着转：最多 180°/秒出头
    -- 合速度不超过服务器认的（往下冲时重力也在加速）
    local vv = hb.v
    local vm = math.sqrt(vv[1] * vv[1] + vv[2] * vv[2] + vv[3] * vv[3])
    local cap = d.vMax * 1.3 / M
    if vm > cap then
      local k = cap / vm
      vv[1], vv[2], vv[3] = vv[1] * k, vv[2] * k, vv[3] * k
    end
    local pos = V(hb.p[1] * M, hb.p[2] * M, hb.p[3] * M)
    local g = ground(pos.X, pos.Z)
    local fg = G.farGround and G.farGround(pos.X, pos.Z)   -- 阿哈加尔坦克战场外面：按画出来的地面（同上）
    if fg then g = fg elseif pos.Y - d.gearH <= g then g = seenGround(pos.X, pos.Z, pos.Y, g) end   -- 地形还没写到的山：按看得见的算
    if pos.Y - d.gearH <= g then
      local vyS = vv[2] * M
      local overSea = g <= 0.4 and not AD.onDeck(Map, pos.X, pos.Z)
      local tilt = math.acos(clamp(R[5], -1, 1))   -- 机身上轴离竖直多少：歪 40° 以上着地 = 旋翼打地（侧翻）
      if (vyS < -30 or overSea or tilt > rad(40)) and not st.ground and not st.crashed then
        crash("heli", string.format("下沉 %.0f%s%s", -vyS, overSea and "、落在水面" or "", (tilt > rad(40)) and string.format("、歪 %.0f° 旋翼打地", deg(tilt)) or ""))
      end
      if not st.ground and not st.crashed and vyS < -5 then touchdown(-vyS, false) end
      pos = V(pos.X, g + d.gearH, pos.Z)
      if vv[2] < 0 then vv[2] = 0 end
      -- 拉力往上那份托得住重量才离地
      st.ground = (out.T or 0) * ((out.n and out.n[2]) or 1) <= E.m * 9.81 * 1.02
      if st.ground then
        -- 轮子着地：机身放平（每秒 50°）、角速度和桨盘倾斜没了、前后左右的速度被地面吃掉
        local p0, r0 = HP.attitude(hb)
        local nR = HP.Rof(math.atan2(R[3], R[9]), approach(p0, 0, rad(50) * dt), approach(r0, 0, rad(50) * dt))
        for i = 1, 9 do R[i] = nR[i] end
        hb.w[1], hb.w[2], hb.w[3], hb.af, hb.ar, hb.iVy = 0, 0, 0, 0, 0, 0
        local k = math.max(0, 1 - 5 * dt)
        vv[1], vv[3] = vv[1] * k, vv[3] * k
      end
    else
      st.ground = false
    end
    st.lastHv = hv
    st.cf = CFrame.fromMatrix(pos, V(R[1], R[4], R[7]), V(R[2], R[5], R[8]))   -- 右、上两列（后 = 右 × 上）
    local rx, ry, rz = st.cf:ToOrientation()
    st.tiltP, st.yaw, st.tiltR = rx, ry, -rz
    st.hv = V(vv[1] * M, 0, vv[3] * M)
    st.vy = vv[2] * M
    st.vel = st.hv + V(0, st.vy, 0)
    st.yr = hb.w[2]
    st.col, st.rpm, st.tq, st.vrs = hb.col, hb.S.om * 100, out.tq or 0, out.vrs or 0
    -- 动画通道：桨盘照真的挥舞倾斜（AirModels 每格 0.07 弧度：桨盘相对主轴往前 / 往右倒多少，主轴侧歪也算上）、脚蹬（尾桨）、总距
    st.c.pit = clamp(hb.af / 0.07, -3, 3)
    st.c.rol = clamp((hb.ar + (P.cant or 0)) / 0.07, -3, 3)
    st.c.yaw, st.c.col = clamp(-st.yr / maxR, -1, 1), hb.col
    st.c.rpm, st.c.thr, st.c.gear = st.rpm, st.rpm, 1
  end

  ---------------------------------------------------------------- 输入

  UIS.InputBegan:Connect(function(io, gp)
    if gp or not st then return end
    local k = io.KeyCode
    -- 用户：空格键脱离载具（在天上就跳伞）；战雷式（不当步兵）没有跳伞、下飞机——空格是机轮刹车（地上），回机库长按 H（Hud.lua）
    if k == Enum.KeyCode.Space and not (G.hangarActive and G.hangarActive()) then G.R.Drive:FireServer({ op = "exit" }) return end
    if not st.pilot then return end
    -- 雷达的键（0 开关、Y 锁定、7 量程、8 模式、9 扫描、- 回中）归 Radar.lua，这里不管（用户 11-29「不要用到alt建」：原来是 Alt 组合键）
    if io.UserInputType == Enum.UserInputType.MouseButton1 then
      if G.interiorHover and G.interiorHover() then return end   -- 座舱里对着屏幕边的按键：左键是按键，不开炮（Interior.lua）
      st.firing = true
    elseif io.UserInputType == Enum.UserInputType.MouseButton2 and (key(Enum.KeyCode.LeftAlt) or key(Enum.KeyCode.RightAlt)) then
      PD.poiOff()   -- 战雷「取消目标点」（Alt + 右键）：兴趣点和吊舱的稳定点一起取消
    elseif io.UserInputType == Enum.UserInputType.MouseButton3 and G.flyWantsPoi() then
      markPoi()   -- 战雷的标目标点（兴趣点）：选着炸弹、或者开着轰炸瞄准镜时中键标（原来 Alt + 中键；别的时候中键照旧全队标记，WtComms.lua）
    elseif k == Enum.KeyCode.F then   -- 发导弹 / 火箭 / 炸弹（选中的那种）
      st.missile = true
    elseif k == Enum.KeyCode.C and st.d.kind == "jet" and st.uav then   -- 无人机：准星圈回到正前方，按航迹（飞机照直飞）
      local lk = (not st.ground and st.vdir) or st.cf.LookVector
      st.aimYaw, st.aimPitch = math.atan2(-lk.X, -lk.Z), math.asin(clamp(lk.Y, -1, 1))
    elseif io.UserInputType == Enum.UserInputType.MouseButton2 and st.d.kind == "jet" and not st.uav and not st.eo and not st.bsight then
      flStart("rmb")   -- 自由视角：按住右键拖动
    elseif io.UserInputType == Enum.UserInputType.MouseButton2 and st.d.kind == "heli" and not st.uav and not st.eo then
      st.rmbLook = true   -- 12-06（用户「右键摁住屏幕推动视角」）：直升机按住右键自由看（同按住 C：机头、炮塔停在按下那一刻的准心上，松开回去）
    elseif k == Enum.KeyCode.C and st.d.kind == "jet" and st.pilot then
      if mouseAim and not st.ground then flStart("c") else st.fl, st.kbLook = nil, nil end   -- 战雷鼠标瞄准：按住 C 也是自由视角；纯键盘、地上：C 镜头回到身后
    elseif k == Enum.KeyCode.X then   -- 热诱弹：按住连续放（用户），每帧里按节拍发（stepFly）
      st.flareHold = true
      if os.clock() >= (st.flareNext or 0) and (st.flares or 0) > 0 then   -- 点一下也放一组（按下、松开在同一帧里的话，按住的逻辑一组都发不出去）
        st.flareNext = os.clock() + 0.3
        G.R.Drive:FireServer({ op = "flare" })
        if G.airAudioEvent then G.airAudioEvent("flare") end
      end
    elseif k == Enum.KeyCode.T and st.d.kind == "jet" then   -- 解除 / 恢复迎角限制
      toggleOvr()
    elseif k == Enum.KeyCode.K and st.d.kind == "jet" and not st.uav and not G.mobile then   -- 战雷式鼠标瞄准 ↔ 纯键盘驾驶（12-02 起 K；M 给大地图：用户「按m能放大地图 标点」）
      G.flyMouseAim(not mouseAim)   -- 一并存进设置（「固定翼操纵」）
      setAim((not st.ground and st.vdir) or st.cf.LookVector)   -- 从现在的航向接着飞，不猛地一转
      st.lookYaw, st.lookPitch = 0, 0
      if G.toast then G.toast(T(mouseAim and "air.mouseAimOn" or "air.mouseAimOff"), "info") end
    elseif k == Enum.KeyCode.B and (key(Enum.KeyCode.LeftShift) or key(Enum.KeyCode.RightShift)) and st.d.kind == "jet" then   -- 战雷：Shift + B 投弹数量
      bombSeries = (bombSeries == 1) and 2 or ((bombSeries == 2) and 0 or 1)
      G.toast(T("air.bombN" .. bombSeries), "info")
    elseif k == Enum.KeyCode.F7 and G.flyWantsF7() then   -- 战雷：F7 轰炸机视角（没挂炸弹的飞机 F7 照旧是性能面板，Ctrl + F7 一直是）
      setBS(not st.bsight)
    elseif st.bsight and k == Enum.KeyCode.Z then   -- 瞄准镜变焦 1 → 2 → 4 倍
      st.bsZoom = ((st.bsZoom or 1) == 1) and 2 or ((st.bsZoom == 2) and 4 or 1)
    elseif k == Enum.KeyCode.J then   -- 抛副油箱（进空战前）
      G.R.Drive:FireServer({ op = "jettison" })
    elseif k == Enum.KeyCode.G then
      if st.d.kind == "jet" and not st.ground then st.gearWant = (st.gearWant > 0.5) and 0 or 1 end
    elseif k == Enum.KeyCode.R then
      G.flyNextTarget()
    elseif k == Enum.KeyCode.P then   -- 光电吊舱视角
      setEO(not st.eo)
    elseif k == ((G.airKeys and G.airKeys.laser) or Enum.KeyCode.Semicolon) and PD.hasLaser() then   -- 战雷「切换激光照射器」
      PD.laserSet(not st.laserOn, false)
    elseif st.eo and ((k == Enum.KeyCode.Y and not st.rd) or io.UserInputType == Enum.UserInputType.MouseButton2) then
      PD.stab()   -- 战雷「瞄准具稳定」：按一下锁（车 → 跟踪、地面 → 稳定在那一点），再按一下放开（有雷达的飞机 Y 归 Radar.lua，那边转回 podLock）
    elseif not st.eo and k == Enum.KeyCode.Y and heliManual(AD.W[st.wl[st.wi] or ""]) then   -- 直升机不开吊舱：Y 锁准星下那辆 / 再按解锁
      if st.lock then
        st.lock, st.lockT = nil, 0
      elseif st.agHover then
        st.lock, st.lockT = st.agHover, 0
      end
    elseif st.eo and k == Enum.KeyCode.V then   -- 战雷「切换夜视模式」：热成像 ↔ 电视（热成像是白热还是黑热记着）
      if EO_MODES[st.eoMode or 1] == "tv" then st.eoMode = st.eoPal or 1 else st.eoPal, st.eoMode = st.eoMode or 1, 3 end
      eoApply()
    elseif st.eo and k == Enum.KeyCode.B and not (key(Enum.KeyCode.LeftShift) or key(Enum.KeyCode.RightShift)) then   -- 战雷「热成像配色」：白热 ↔ 黑热
      if EO_MODES[st.eoMode or 1] ~= "tv" then
        st.eoMode = (st.eoMode == 2) and 1 or 2
        st.eoPal = st.eoMode
        eoApply()
      end
    elseif st.uav and (k == Enum.KeyCode.V or io.UserInputType == Enum.UserInputType.MouseButton2) then   -- 平板：前视光电 ↔ 外部视角
      st.dcam = (st.dcam == "nose") and "chase" or "nose"
    elseif st.eo and k == Enum.KeyCode.Z then   -- 战雷：变焦键在这一型光学的最小、最大倍率之间跳（滚轮连续变；换的时候平滑过去）
      local zr = PD.zr()
      st.zoom = (st.zoom < (zr[1] + zr[2]) / 2) and zr[2] or zr[1]
    elseif st.uav and k == Enum.KeyCode.Z then   -- 平板前视光电：1× → 4× → 12× → 30× → 1×
      st.zoom = (st.zoom < 3.9) and 4 or ((st.zoom < 11.9) and 12 or ((st.zoom < 29.9) and 30 or 1))   -- 用户：光电要看得远一点（最大 30 倍）
    else
      local n = ({ [Enum.KeyCode.One] = 1, [Enum.KeyCode.Two] = 2, [Enum.KeyCode.Three] = 3, [Enum.KeyCode.Four] = 4, [Enum.KeyCode.Five] = 5, [Enum.KeyCode.Six] = 6 })[k]
      if n and G.radioOpen and G.radioOpen() then n = nil end   -- 无线电菜单开着（WtComms.lua）：数字键选无线电
      if n and st.wl[n] then
        st.wi = n
        st.lock, st.lockT = nil, 0
      end
    end
  end)
  -- 直升机悬停（用户 11-30「h 键改成悬停」，键在设置里能改）：短按（0.35 秒以内松开）开 / 关；长按照旧是回机库（Hud.lua）
  UIS.InputBegan:Connect(function(io, gp)
    if gp or not st or not st.pilot or st.d.kind ~= "heli" or G.mobile then return end
    local hk = (G.heliKeys and G.heliKeys.hover) or Enum.KeyCode.H
    if io.KeyCode == hk then st.hoverDownT = os.clock() end
  end)
  UIS.InputEnded:Connect(function(io)
    if st and st.pilot and st.d.kind == "heli" and st.hoverDownT then
      local hk = (G.heliKeys and G.heliKeys.hover) or Enum.KeyCode.H
      if io.KeyCode == hk then
        if os.clock() - st.hoverDownT < 0.35 then
          st.hover = not st.hover
          st.hoverAlt = st.cf.Position.Y
          if G.toast then G.toast(T(st.hover and "air.hoverOn" or "air.hoverOff"), "info") end
        end
        st.hoverDownT = nil
      end
    end
    if st and io.UserInputType == Enum.UserInputType.MouseButton1 then st.firing = false end
    if st and io.UserInputType == Enum.UserInputType.MouseButton2 then st.rmbLook = nil end
    if st and io.KeyCode == Enum.KeyCode.F then st.missile = false end
    if st and io.KeyCode == Enum.KeyCode.X then st.flareHold = false end
    if st and ((io.UserInputType == Enum.UserInputType.MouseButton2 and st.fl and st.fl.by == "rmb") or (io.KeyCode == Enum.KeyCode.C and st.fl and st.fl.by == "c")) then flStop() end
  end)
  UIS.InputChanged:Connect(function(io, gp)
    if gp or not st or io.UserInputType ~= Enum.UserInputType.MouseWheel then return end
    if st.uav or st.eo then   -- 平板前视光电：滚轮细调倍率（1× ~ 40×；光电吊舱 2× ~ 40×）
      local zr = st.eo and PD.zr() or { 1, 40 }
      st.zoom = clamp(st.zoom * (1 + 0.18 * io.Position.Z), zr[1], zr[2])
    elseif st.pilot and st.d.kind == "jet" then   -- 战雷：滚轮是油门（一格 5%，推过 100% 就是加力）
      st.thr = clamp(st.thr + io.Position.Z * 5, 0, st.d.ab and 130 or 100)
    end
  end)

  G.R.Drive.OnClientEvent:Connect(function(m)
    if type(m) ~= "table" or not st then return end
    if m.op == "fix" and typeof(m.cf) == "CFrame" then   -- 服务器不认：拉回去
      st.cf = m.cf
      if typeof(m.v) == "Vector3" then
        st.vel = m.v
        st.spd = m.v.Magnitude
        st.hv = V(m.v.X, 0, m.v.Z)
      end
      -- 航迹方向跟着拉回去（不然留着原来的航迹，机头和航迹差得远，一下子掉光速度失速）
      st.vdir = (typeof(m.v) == "Vector3" and m.v.Magnitude > 1) and m.v.Unit or m.cf.LookVector
      st.accV = nil
      if st.fm then st.fm.live = false end   -- 飞行物理按拉回来的姿态、速度重新起步
    elseif m.op == "rwr" then   -- 有导弹朝我来了
      if st.d and st.d.rwr == false then return end   -- 没有雷达告警器的（F-117A，AirDefs 的 rwr = false：真机靠隐身，被照、被打座舱里都不响）
      st.rwrT = os.clock() + 4
      -- 记下是哪一发（MslMarks 给它画红菱形「导弹 x.xx km」、画面外贴边指过去、顶上「规避导弹」；12-02 用户「包括敌导弹要有标识」）
      if m.id ~= nil then
        st.inMsl = st.inMsl or {}
        st.inMsl[m.id] = os.clock() + 40
      end
      if G.wtRwrEvent then G.wtRwrEvent("rwr", m) end   -- 战雷式雷达告警圆盘（WtFlight.lua）
      if G.playSound then G.playSound("capture", nil, 2.2) end
    elseif m.op == "storeFix" then   -- 服务器没让发（激光弹：导引头没截获光斑……）：本地先扣的数按服务器下一次推来的重新对
      st.storesSeen = nil
    elseif m.op == "rwrLock" then   -- 被敌机的雷达锁着（战雷的 RWR）：对方半秒报一次，停了一秒多就算丢了
      if st.d and st.d.rwr == false then return end
      st.rwrLockT = os.clock() + 1.1
      if G.wtRwrEvent then G.wtRwrEvent("rwrLock", m) end
      st.rwrLockFull = m.full == true
    end
  end)

  ---------------------------------------------------------------- 每帧

  local SENS = 0.0042
  local function project(p)
    local sp, on = cam:WorldToViewportPoint(p)
    return UDim2.fromOffset(sp.X, sp.Y), on
  end

  -- 打中了（服务器发来的命中标记）：开着飞机时镜头猛跳一下、准星变红放大（Play.lua 的 G.hitMarker 调）
  function G.onHitMarker(kind)
    if st and st.pilot then
      st.hitKick = math.min(1.3, (st.hitKick or 0) + ((kind == "kill") and 1.0 or 0.45))
      if G.airAudioEvent then G.airAudioEvent((kind == "kill") and "kill" or "hit") end   -- 战雷式命中「叮」、击落两声
    end
  end
  -- 吊舱页面每帧（用户给的 TGP 参考）：模式、视场、跟踪框、斜距、高度、指北、TTI、右栏
  -- 平显：俯仰梯、速度矢量、G / α / M（固定翼、飞行员、不在吊舱里）
  local function dcsHud(pos, kmh)
    local d = st.d
    -- 俯仰梯、速度矢量、G / α / M 只在遥控无人机（原来那一套平显）里画；有人开的飞机是 AirHud 的界面（用户 11-19：中间不要一段段线拼起来的东西）
    local on = d.kind == "jet" and st.pilot and not st.eo and not st.crashed and st.uav == true
    fpm.Visible, gText.Visible, aText.Visible, mText.Visible = false, on, on, on
    if not on then
      for _, L in ipairs(ladderPool) do L.f.Visible = false end
      return
    end
    local camP = cam.CFrame.Position
    local v = (st.vel.Magnitude > 5) and st.vel.Unit or st.cf.LookVector
    local hz = Vector3.new(v.X, 0, v.Z)
    hz = (hz.Magnitude > 1e-3) and hz.Unit or Vector3.new(0, 0, -1)
    local side = Vector3.new(-hz.Z, 0, hz.X)
    if not st.ground then
      local fp, fon = project(camP + v * 1000)
      fpm.Position, fpm.Visible = fp, fon
    end
    -- 俯仰梯：镜头看着的俯仰角上下各 25° 里每 5° 一根
    local lv = cam.CFrame.LookVector
    local camPitch = math.deg(math.asin(clamp(lv.Y, -1, 1)))
    local k0 = math.ceil((camPitch - 25) / 5)
    local used = 0
    local vh = cam.ViewportSize.Y
    for k = k0, k0 + 10 do
      local pa = k * 5
      if pa >= -90 and pa <= 90 then
        local r = rad(pa)
        local dirC = hz * math.cos(r) + Vector3.new(0, math.sin(r), 0)
        local c = camP + dirC * 1000
        local w = (pa == 0) and 260 or 130   -- 半宽（世界里一千格外的长度：地平线长一倍）
        local pl, onL = project(c - side * w)
        local pr, onR = project(c + side * w)
        if onL and onR then
          used += 1
          local L = ladderPool[used]
          if not L then break end
          local ax, ay = pl.X.Offset + pl.X.Scale * cam.ViewportSize.X, pl.Y.Offset + pl.Y.Scale * vh
          local bx, by = pr.X.Offset + pr.X.Scale * cam.ViewportSize.X, pr.Y.Offset + pr.Y.Scale * vh
          local cx, cy = (ax + bx) / 2, (ay + by) / 2
          local len = math.sqrt((bx - ax) ^ 2 + (by - ay) ^ 2)
          L.f.Position = UDim2.fromOffset(cx, cy)
          L.f.Size = UDim2.fromOffset(len, 2)
          L.f.Rotation = math.deg(math.atan2(by - ay, bx - ax))
          L.f.Visible = true
          local gap = math.min(70, len * 0.22)   -- 中间留空给速度矢量
          local half = len / 2 - gap
          local neg = pa < 0
          for i, sgm in ipairs(L.segs) do
            local left = i <= 2
            local inner = (i % 2 == 0)
            local x0 = left and 0 or (len / 2 + gap)
            if neg then   -- 虚线：每边两段
              local sl = half * 0.42
              local xs = x0 + (inner == left and (half - sl) or 0)
              if not left then xs = x0 + (inner and 0 or (half - sl)) end
              sgm.Size = UDim2.fromOffset(sl, 2)
              sgm.Position = UDim2.fromOffset(xs + sl / 2, 1)
              sgm.Visible = true
            else
              sgm.Size = UDim2.fromOffset(half, 2)
              sgm.Position = UDim2.fromOffset(x0 + half / 2, 1)
              sgm.Visible = (i == 1 or i == 3)
            end
          end
          -- 端头的小竖线：正的往下（指地平线），负的往上
          for i, tk in ipairs(L.ticks) do
            tk.Visible = pa ~= 0
            tk.Position = UDim2.fromOffset((i == 1) and 1 or (len - 1), neg and -8 or 1)
          end
          for i, lb in ipairs(L.labs) do
            lb.Text = (pa ~= 0) and tostring(math.abs(pa)) or ""
            lb.Position = UDim2.fromOffset((i == 1) and -18 or (len + 18), neg and -6 or 6)
            lb.Rotation = 0
          end
        end
      end
    end
    for i = used + 1, #ladderPool do ladderPool[i].f.Visible = false end
    -- G、α、M
    local gl = st.gLoad or 1
    gText.Text = string.format("G %.1f", gl)
    gText.TextColor3 = (gl > 7.5 or gl < -2.5) and RGB(255, 90, 80) or HUD
    aText.Text = string.format("α %.1f", st.aoaDeg or 0)
    mText.Text = string.format("M %.2f", st.vel.Magnitude / AD.M / 340)
  end
  -- 灰视 / 红视：正过载超过 6.5g 慢慢变暗、发灰（撑得越久越重，到 9g 几乎全黑），负过载超过 −2.5g 发红；松了一两秒恢复
  local function gEffect(dt)
    local gl = (st and st.d and st.d.kind == "jet" and st.pilot and not st.ground and not st.crashed) and (st.gLoad or 1) or 1
    local want = 0
    if gl > 6.5 then want = (gl - 6.5) / 2.5 elseif gl < -2.5 then want = (gl + 2.5) / 1.5 end
    want = clamp(want, -1, 1)
    local rate = (math.abs(want) > math.abs(gStress)) and 0.55 or 1.4   -- 压上去慢、缓过来快
    gStress += (want - gStress) * math.min(1, dt * rate)
    local k = math.abs(gStress)
    local red = gStress < 0
    local on = k > 0.02
    for _, f in ipairs(gVig) do
      f.Visible = on
      if on then
        f.BackgroundColor3 = red and RGB(120, 0, 0) or RGB(0, 0, 0)
        f.BackgroundTransparency = 1 - math.min(1, k * 1.3)
      end
    end
    gFill.BackgroundColor3 = red and RGB(110, 0, 0) or RGB(0, 0, 0)
    gFill.BackgroundTransparency = 1 - clamp((k - 0.5) * 1.6, 0, 0.92)
    gCC.Enabled = on
    if on then gCC.Saturation, gCC.Brightness = -k * 0.9, red and 0 or -k * 0.12 end
    G.gStress = gStress   -- 测试用
  end
  G.flyGEffect = gEffect

  local tgpStep
  local REL = { bomb = "CCRP", agm = "PRE", rkt = "RKT", aam = "SRM", gun = "GUN" }
  local function fmtT(t)
    if not t or t ~= t or t < 0 or t > 599 then return "-:--" end
    return string.format("%d:%02d", math.floor(t / 60), math.floor(t % 60))
  end
  -- 吊舱的目标框（12-14 用户「吊舱最好对于准心在目标周围好像有那种会动的绿色四角框」）：
  --   准心周围（离画面正中 0.16 H 以内，出去 0.21 H 才摘，边上不来回闪）、吊舱看得见的敌方车 / 艇 / 工事 / 飞机，套一个绿色四角框（四个 L 角）：
  --   · 刚套上：从 2 倍大往里收（0.32 秒，先快后慢）、淡进来；平时「呼吸」（±7%，每秒 1.3 下，几个框错开）；框跟着车在画面里走
  --   · 锁着的那一辆（按 Y，POINT 跟踪）：0.18 秒收紧到车身大小、不再呼吸、线粗一号——原来锁车时那四个小 L 角不另画（这个框就是）；
  --     跟丢了按惯性推、发射窗口外照旧一秒闪两下（同原来的 L 角）；稳定在地面点（AREA）还是原来正中那四个小角
  --   · 最多 3 个（锁着的那个算一个），离准心近的先；每 0.2 秒数一遍 workspace.Ents，准心附近的每个打一条视线（0.45 秒一次：
  --     地形、楼、别的车挡着不套；远处没加载的地形问 G.terrainBlocks）
  --   · 只套敌方（同 AirMarks：Team ≠ 自己的 Side）；残骸、没血的、自己这架不套。位置按渲染出来的模型（G.views，插值过的），没有才按判定盒
  --   G.podMarks()：这一帧画着的 { em, x, y, half, lock }（测试用）
  --   （Fly.init 里的局部变量已经快到 Luau 的上限 200 个：这一套全挂在 TG.pm 上，不再多开局部变量）
  TG.pm = { MAX = 3, SCAN = 0.2, LOS = 0.45, KINDS = { veh = true, fort = true, lcm = true, lcac = true, ship = true, air = true },
    boxes = {}, cand = {}, shown = {}, scanT = -1, losOf = setmetatable({}, { __mode = "k" }) }
  G.podMarks = function() return TG.pm.shown end
  function TG.pm.pos(em)   -- 画面里车在哪：按渲染出来的模型（View.lua 插值过的），没有才按判定盒
    local v = G.views and G.views[em]
    if v and v.cf then return v.cf.Position end
    local root = em:FindFirstChild("Root")
    return root and root.Position or nil
  end
  function TG.pm.size(em)
    local root = em:FindFirstChild("Root")
    return root and math.max(root.Size.X, root.Size.Y, root.Size.Z) or 10
  end
  function TG.pm.sees(em, p, camP, now)
    local pm = TG.pm
    local c = pm.losOf[em]
    if c and now - c.t < pm.LOS then return c.ok end
    local sz = pm.size(em)
    local ok = false
    for _, q in ipairs({ p, p + Vector3.new(0, sz * 0.35, 0) }) do   -- 车身中间、上沿：露出一半也算看得见
      local v = q - camP
      local res = workspace:Raycast(camP, v * 1.03, aimParams)
      if not res then
        ok = not (G.terrainBlocks and G.terrainBlocks(camP, q))
      else
        local hm = res.Instance and res.Instance:FindFirstAncestorOfClass("Model")
        ok = hm == em or res.Distance > v.Magnitude - sz * 0.6
      end
      if ok then break end
    end
    pm.losOf[em] = { t = now, ok = ok }
    return ok
  end
  function TG.pm.scan(now, camP, cx, cy, H)
    local pm = TG.pm
    pm.scanT = now
    table.clear(pm.cand)
    local f = workspace:FindFirstChild("Ents")
    if not f then return end
    local myTeam = me:GetAttribute("Side")
    local rIn, rOut = 0.16 * H, 0.21 * H
    for _, em in ipairs(f:GetChildren()) do
      if em ~= st.em and pm.KINDS[em:GetAttribute("Kind")] and em:GetAttribute("Team") ~= myTeam
        and not em:GetAttribute("Wreck") and (em:GetAttribute("Hp") or 1) > 0 then
        local p = pm.pos(em)
        if p then
          local sp, on = cam:WorldToViewportPoint(p)
          if on and sp.Z > 0 then
            local d = math.sqrt((sp.X - cx) ^ 2 + (sp.Y - cy) ^ 2)
            if d < ((pm.boxes[em] ~= nil) and rOut or rIn) and pm.sees(em, p, camP, now) then
              pm.cand[#pm.cand + 1] = { em = em, d = d }
            end
          end
        end
      end
    end
    table.sort(pm.cand, function(a, b) return a.d < b.d end)
  end
  -- Wp：吊舱战雷样子那一层；lockEm / lx, ly / lockPx：锁着的车、它的框心（同原来 L 角的位置）、车在画面里多大；lockOn：这一帧亮不亮（闪）
  function TG.pm.step(Wp, H, lockEm, lx, ly, lockPx, lockOn)
    local pm = TG.pm
    local now = os.clock()
    local dt = clamp(now - (pm.stepT or now), 0, 0.1)
    if not pm.stepT or now - pm.stepT > 0.5 then   -- 刚进吊舱 / 隔了一阵没画：从头套
      table.clear(pm.boxes)
      pm.scanT = -1
      dt = 0
    end
    pm.stepT = now
    local camP = cam.CFrame.Position
    local cx, cy = Wp.cx or (cam.ViewportSize.X / 2), Wp.cy or (H / 2)
    if now - pm.scanT >= pm.SCAN then pm.scan(now, camP, cx, cy, H) end
    if not pm.pool then
      pm.pool = {}
      for i = 1, pm.MAX do
        local L = {}
        for k = 1, 8 do
          L[k] = Wp.ln("PodMark")
          L[k].Visible = false
        end
        pm.pool[i] = L
      end
    end
    local want, seen = {}, {}
    if lockEm and lockEm.Parent then
      want[1], seen[lockEm] = lockEm, true
    end
    for _, c in ipairs(pm.cand) do
      if #want >= pm.MAX then break end
      if not seen[c.em] and c.em.Parent and not c.em:GetAttribute("Wreck") then
        want[#want + 1], seen[c.em] = c.em, true
      end
    end
    for em in pairs(pm.boxes) do if not seen[em] then pm.boxes[em] = nil end end
    table.clear(pm.shown)
    local fpx = (H / 2) / math.tan(math.rad(cam.FieldOfView / 2))
    local th0 = Wp.th or 2
    for i = 1, pm.MAX do
      local L = pm.pool[i]
      local em = want[i]
      local on = false
      if em then
        local b = pm.boxes[em]
        if not b then
          b = { t0 = now, ph = (i * 2.3 + now * 1.7) % (2 * math.pi), lk = 0 }
          pm.boxes[em] = b
        end
        local lock = em == lockEm
        local x, y, px = nil, nil, nil
        if lock then
          x, y, px = lx, ly, lockPx
        else
          local p = pm.pos(em)
          if p then
            local sp, vis = cam:WorldToViewportPoint(p)
            if vis and sp.Z > 0 then
              x, y = sp.X, sp.Y
              px = pm.size(em) / math.max(1, (p - camP).Magnitude) * fpx
            end
          end
        end
        if x and y then
          px = px or 0
          b.lk = approach(b.lk, lock and 1 or 0, dt / 0.18)
          local a = clamp((now - b.t0) / 0.32, 0, 1)
          local kIn = 1 + (1 - a) ^ 3   -- 2 → 1
          local breath = math.sin(now * 2 * math.pi * 1.3 + b.ph) * (1 - b.lk)
          -- 最小半边 0.022 H（锁着 0.016 H）：比稳定在地面点时正中那四个小角（0.0134 H）大一圈，一眼分得出哪个是目标框
          local hsFree = clamp(px * 0.62, 0.022 * H, 0.11 * H)
          local hsLock = clamp(px * 0.55, 0.016 * H, 0.1 * H)
          local base = (hsFree + (hsLock - hsFree) * b.lk) * kIn
          -- 呼吸：框的 5% 再加 0.0022 H（远处的车框只有十几个像素，光按比例只动一个像素，看不出在动）
          local hs = base + (base * 0.05 + 0.0022 * H) * breath
          local arm = clamp(hs * 0.45, 0.006 * H, 0.032 * H)
          local th = th0 * (1.15 + 0.45 * b.lk)
          local tr = (1 - clamp((now - b.t0) / 0.15, 0, 1)) * 0.9 + 0.1 * (1 - b.lk)
          on = (not lock) or lockOn
          local n = 0
          for _, q in ipairs({ { -1, -1 }, { 1, -1 }, { -1, 1 }, { 1, 1 } }) do
            local x0, y0 = x + q[1] * hs, y + q[2] * hs
            -- 两道各往外多出半个线宽：拐角是实的（不缺一个小方角）
            local hx, vy = x0 + q[1] * th / 2, y0 + q[2] * th / 2
            n += 1
            Wp.put(L[n], (hx + x0 - q[1] * arm) / 2, y0, arm + th / 2, 0, th)
            n += 1
            Wp.put(L[n], x0, (vy + y0 - q[2] * arm) / 2, arm + th / 2, 90, th)
          end
          for k = 1, 8 do
            if L[k].BackgroundTransparency ~= tr then L[k].BackgroundTransparency = tr end
          end
          pm.shown[#pm.shown + 1] = { em = em, x = x, y = y, half = hs, lock = lock }
        end
      end
      for k = 1, 8 do
        if L[k].Visible ~= on then L[k].Visible = on end
      end
    end
  end
  function tgpStep(pos, wid, w)
    local m = EO_MODES[st.eoMode or 1]
    eoMode.Text = T("eo." .. m)
    TG.fov.Text = string.format("%.1f°", cam.FieldOfView)
    TG.zoom.Text = string.format("%.1fx", st.zoomS)
    TG.ag.Text = (w and w.kind == "aam") and "A-A" or "A-G"
    -- 放大看的那一片：树按放大后的距离挑版本（Scenery.lua）；服务器那边按同步的瞄准点把那一片先送过来（Air.lua aheadStep）
    if G.sceneryFocus then G.sceneryFocus(st.aimPt, st.zoomS) end
    -- 下面的小飞机：机头朝向相对吊舱镜头转（镜头朝北、飞机朝东：小飞机机头朝右）
    do
      local acf = st and st.cf
      local al = acf and acf.LookVector
      local cl = cam.CFrame.LookVector
      if al and (al.X * al.X + al.Z * al.Z) > 1e-6 and (cl.X * cl.X + cl.Z * cl.Z) > 1e-6 then
        local ya = math.atan2(-al.X, -al.Z)
        local yc = math.atan2(-cl.X, -cl.Z)
        TG.plane.Rotation = -math.deg(ya - yc)
        TG.hdg.Text = string.format("%03d", math.floor((math.deg(-ya) % 360) + 0.5) % 360)
      end
    end
    -- 吊舱转角：横着是吊舱视线相对机头的方位，竖着是俯仰；视线方位（真方位，度）
    do
      local lv0 = cam.CFrame.LookVector
      local al = st.cf.LookVector
      if (lv0.X * lv0.X + lv0.Z * lv0.Z) > 1e-6 and (al.X * al.X + al.Z * al.Z) > 1e-6 then
        local yc = math.atan2(-lv0.X, -lv0.Z)
        local ya = math.atan2(-al.X, -al.Z)
        local az = math.deg(angDiff(yc, ya))   -- 往右为正
        local el = math.deg(math.asin(clamp(lv0.Y, -1, 1)))
        if TG.wt then TG.wt.az, TG.wt.el = az, el end   -- 战雷样子的那一层：下面框里的小十字按它摆
        TG.gimDot.Position = UDim2.fromScale(clamp(0.5 + az / 360, 0, 1), clamp((EL_TOP - el) / (EL_TOP - EL_BOT), 0, 1))
        TG.gimTxt.Text = string.format("AZ %+04d  EL %+03d", math.floor(az + 0.5), math.floor(el + 0.5))
        TG.brg.Text = string.format("BRG %03d", math.floor((math.deg(-yc) % 360) + 0.5) % 360)
      end
    end
    local camP = cam.CFrame.Position
    local vs = cam.ViewportSize
    local dispH = vs.Y   -- 整屏就是吊舱画面（11-28 照战雷；原来中间 4:3 的显示器）
    local dispW = vs.X
    -- 跟踪：吊舱正看着车、船、飞机 → POINT，框按它在画面里多大；锁着的目标不在中间就框到它那里；都没有是 AREA（中间一个小框）
    local point, bx, by, bs = false, dispW / 2, dispH / 2, MOB and 18 or 26
    local bsRaw = nil   -- 目标在画面里实际多大（像素，没夹上下限：战雷样子的方框放大时按它撑开）
    local function sizeOf(model, at)
      local root = model and model:FindFirstChild("Root")
      local sz = root and math.max(root.Size.X, root.Size.Y, root.Size.Z) or 10
      local dist = math.max(1, (at - camP).Magnitude)
      local f = (vs.Y / 2) / math.tan(math.rad(cam.FieldOfView / 2))
      bsRaw = sz / dist * f
      return clamp(sz / dist * f * 1.15, MOB and 20 or 28, MOB and 90 or 150)
    end
    -- 吊舱瞄准（podLock）：锁着车 POINT（框套住车、跟着走）；地面点 AREA（小框在瞄准点上，转角到头时不在正中）；十字下面有车、还没锁：细框
    local tgp = st.tgp
    local hover = false
    if tgp then
      local sp, on = cam:WorldToViewportPoint(tgp.viewP or tgp.p)
      local lx, ly = sp.X - (vs.X - dispW) / 2, sp.Y - (vs.Y - dispH) / 2
      if on and lx > 0 and lx < dispW and ly > 0 and ly < dispH then bx, by = lx, ly end
      if tgp.em and tgp.em.Parent then
        point = true
        bs = sizeOf(tgp.em, tgp.viewP or tgp.p)
      end
    elseif st.aimEnt and st.aimEnt.Parent then
      hover = true
      local root = st.aimEnt:FindFirstChild("Root")
      bs = sizeOf(st.aimEnt, root and root.CFrame.Position or st.aimPt)
    end
    if not point and not hover and tgp and st.aimEnt and st.aimEnt.Parent then   -- 地面点上正好有车：细框框住它（按 Y 锁）
      hover = true
      bs = sizeOf(st.aimEnt, st.aimPt)
    end
    TG.box.Position = UDim2.fromOffset(bx, by)
    TG.box.Size = UDim2.fromOffset(bs, bs)
    -- 战雷的样子：看着地面一点（AREA）就是正中那个小方框，不再套一个框；锁着车 / 十字下面有车画战雷那个方框 + 圆 + 十字（TG.wt.trk，下面）；
    --   这个细框只剩转角到头、那一点不在正中时用
    TG.box.Visible = (not TG.wt) and (point or hover)   -- 战雷那套（TG.wt）用自己的四个 L 角，不画这个框
    TG.boxStroke.Thickness = point and 2 or 1
    TG.boxStroke.Transparency = (hover and not point) and 0.45 or 0
    TG.track.Text = point and "POINT" or (tgp and "AREA" or "")
    -- 警告：转不过去 / 被挡住 / 太远（照不到），一秒闪两下
    local wk = (tgp and tgp.mask) or (st.eoGim and "gimbal") or nil
    local blinkOn = (os.clock() % 0.5) < 0.32
    TG.warn.Text = wk and T("eo.w." .. wk) or ""
    TG.warn.Visible = wk ~= nil and blinkOn and not TG.wt   -- 战雷的吊舱画面上没有 GIMBAL / MASK / RANGE 这类字
    -- 激光照射器（12-04 照战雷是个开关）：关 LSR OFF / 开着但照不到（对着天、被挡、转不过去）LSR ARM / 真照着 LASE 一闪一闪
    TG.laser.Text = st.lasing and (blinkOn and "LASE  1688" or "      1688") or (st.laserOn and "LSR ARM  1688" or "LSR OFF")
    TG.laser.TextColor3 = st.lasing and RGB(255, 120, 96) or MFD_DIM
    -- 目标距离（公里）、高度（米）、指北（照战雷用公制；原来照 F-16 写海里、英尺）
    local tgtP = (tgp and tgp.p) or st.aimPt   -- 激光测距：瞄准点有就量瞄准点
    local slant = (tgtP - camP).Magnitude / AD.M
    TG.rng.Text = string.format("D %.2f km", slant / 1000)
    TG.alt.Text = string.format("ALT %d m", math.floor(pos.Y / AD.M + 0.5))
    -- 战雷样子的那一层（TG.wt，12-02）：按屏幕摆；航向带（镜头看的真方位）、十字下面的距离（米）、左边一列
    local Wp = TG.wt
    if Wp then
      Wp.layout(vs)
      local H = Wp.H or vs.Y
      local blink = (os.clock() % 0.5) < 0.25
      -- 发射窗口外（战雷 12-06「鹰影」更新：吊舱画面里目标框和十字闪，表示现在打不了——反坦克导弹、制导炸弹的瞄准点 / 目标出了发射角度或距离）
      local noLaunch = false
      if tgp and w and st.pilot then
        local to = (tgp.p - pos)
        local dm = to.Magnitude / AD.M
        if w.kind == "agm" then
          local ang = math.deg(math.acos(clamp(st.cf.LookVector:Dot(to.Unit), -1, 1)))
          noLaunch = dm > (w.range or 3000) / AD.M or ang > (w.offAng or 45)   -- 离轴角上限没写的按 45°（估）
        elseif w.kind == "bomb" and w.guided then
          local h = math.max(pos.Y - math.max(ground(pos.X, pos.Z), 0), 0) / AD.M
          local v = (st.vel and st.vel.Magnitude or 0) / AD.M
          local reach = v * math.sqrt(2 * h / 9.81) * 1.6 + 500   -- 滑翔能多飞一截（1.6 倍、再加 500 米，估）
          local hz = Vector3.new(to.X, 0, to.Z).Magnitude / AD.M
          noLaunch = hz > reach
        end
      end
      local crossOn = not (noLaunch and not blink)
      for kk = 1, 4 do
        Wp.lines["out" .. kk].Visible = crossOn
        Wp.lines["in" .. kk].Visible = crossOn
        Wp.lines["cap" .. kk].Visible = crossOn
      end
      -- 激光开着才有斜刻度、距离（激光测距）；自己的激光弹正照着飞：斜刻度变红
      local laserOn = st.laserOn == true
      local guiding = laserOn and st.lasing == true and PD.laserFlying ~= nil and PD.laserFlying() == true
      local dgc = guiding and Wp.RED or Wp.WHT
      for kk = 1, 4 do
        local f = Wp.lines["dg" .. kk]
        f.Visible = laserOn
        if f.BackgroundColor3 ~= dgc then f.BackgroundColor3 = dgc end
      end
      Wp.rng.Visible = laserOn
      Wp.rng.Text = string.format(G.L("%d 米", "%d m"), math.floor(math.min(slant, 30000) + 0.5))
      -- 航向带（镜头看的真方位）：刻度底对齐、往上长；数字在窗口边上截掉一半
      do
        local lv2 = cam.CFrame.LookVector
        local b = math.deg(math.atan2(lv2.X, -lv2.Z)) % 360
        local k = Wp.tapeK
        local half = Wp.tapeHalf
        local win = half / k + 2.5
        local ti, li = 0, 0
        local hh = math.ceil((b - win) / 2.5) * 2.5
        while hh <= b + win and ti < #Wp.ticks do
          ti += 1
          local tk = Wp.ticks[ti]
          local x = half + (hh - b) * k
          local major = math.abs(hh / 5 - math.floor(hh / 5 + 0.5)) < 1e-6
          tk.Size = UDim2.fromOffset(Wp.th, major and Wp.tapeLong or Wp.tapeShort)
          tk.Position = UDim2.fromOffset(x, Wp.tapeBase)
          tk.Visible = true
          if major and li < #Wp.labs then
            li += 1
            local lb = Wp.labs[li]
            local hv = math.floor(hh % 360 + 0.5) % 360
            lb.Text = ({ [0] = "N", [90] = "E", [180] = "S", [270] = "W" })[hv] or tostring(hv)
            lb.Position = UDim2.fromOffset(x, Wp.tapeLabY)
            lb.Visible = true
          end
          hh += 2.5
        end
        for i = ti + 1, #Wp.ticks do Wp.ticks[i].Visible = false end
        for i = li + 1, #Wp.labs do Wp.labs[i].Visible = false end
      end
      -- 正中：没稳定（自由）是实心小方点；稳定在地面点 / 跟着车 / 跟丢了按惯性往前推都是四个 L 角——跟车按车在画面里多大，地面点 ±0.0134 H；
      --   惯性的时候四个角闪；发射窗口外也闪
      local stab = tgp ~= nil
      Wp.sq.Visible = not stab and crossOn
      local gh = nil
      if stab then
        if point and bsRaw then gh = clamp(bsRaw * 0.55, 0.008 * H, 0.06 * H)
        else gh = 0.0134 * H end
      end
      st.tgpPx = (point and bsRaw) or nil   -- 车在画面里多大（鼠标修正时挪出这一圈才改成地面点）
      local gateOn = stab and not ((tgp.inert or noLaunch) and not blink)
      if gh then
        local a = Wp.gateArm
        local n = 0
        for _, q in ipairs({ { -1, -1 }, { 1, -1 }, { -1, 1 }, { 1, 1 } }) do
          local x0, y0 = bx + q[1] * gh, by + q[2] * gh
          n += 1
          Wp.seg(Wp.lines["gt" .. n], x0, y0, x0 - q[1] * a, y0)
          n += 1
          Wp.seg(Wp.lines["gt" .. n], x0, y0, x0, y0 - q[2] * a)
        end
      end
      -- 12-14：锁着车（POINT）时这四个 L 角不画——锁着的车归下面的绿色目标框（收紧在车上，闪法同这里）；稳定在地面点（AREA）照旧
      for kk = 1, 8 do Wp.lines["gt" .. kk].Visible = gateOn and not point end
      G.try_(TG.pm.step, Wp, H, point and tgp.em or nil, bx, by, bsRaw, gateOn)
      -- 下面转角框里的「+」：吊舱视线在转角范围里的位置（机体坐标：左右按方位、上下按俯仰；固定翼机腹吊舱方位一圈、上 20° 下 90°，
      --   直升机光电球 ±115°、上 25° 下 75°——同 PD.limit）
      do
        local gm = Wp.gim
        local l = st.cf:VectorToObjectSpace(cam.CFrame.LookVector)
        local el = math.deg(math.asin(clamp(l.Y, -1, 1)))
        local az = math.deg(math.atan2(l.X, -l.Z))
        local jet = st.d.kind == "jet"
        local AZ, UP, DN = jet and 180 or math.deg(PD.AZH), jet and math.deg(PD.UPJ) or math.deg(PD.UPH), jet and -90 or math.deg(PD.DNH)
        local px = gm.x0 + clamp((az + AZ) / (2 * AZ), 0, 1) * (gm.x1 - gm.x0)
        local py = gm.y0 + clamp((UP - el) / (UP - DN), 0, 1) * (gm.y1 - gm.y0)
        local r0, r1 = Wp.losR0, Wp.losR1
        Wp.seg(Wp.lines.los1, px, py - r1, px, py - r0)
        Wp.seg(Wp.lines.los2, px, py + r0, px, py + r1)
        Wp.seg(Wp.lines.los3, px - r1, py, px - r0, py)
        Wp.seg(Wp.lines.los4, px + r0, py, px + r1, py)
      end
      -- 导引头圈：选着电视 / 红外成像弹（AGM-65、KD-88）——导引头跟着吊舱，在吊舱稳定的那一点；还在找白、咬住（吊舱稳定着、导引头接过去）红
      local seekW = w and (w.guide == "tv" or w.guide == "ir") and (w.kind == "agm" or w.kind == "bomb")
      Wp.seek.Visible = seekW == true
      if seekW then
        Wp.seek.Position = UDim2.fromOffset(bx, by)
        local sc = stab and Wp.RED or Wp.WHT
        if Wp.seekStroke.Color ~= sc then Wp.seekStroke.Color = sc end
      end
      -- 状态行（战雷 2022「无人机时代」：导引头能跟车也能跟地面点的，跟点时状态栏写出来）
      if seekW then
        Wp.stat.Text = (not stab and G.L("导引头：搜索", "Seeker: searching")) or (point and G.L("导引头：跟踪", "Seeker: tracking"))
          or G.L("导引头：跟踪点", "Seeker: point")
      elseif PD.laserW(w) then
        Wp.stat.Text = laserOn and (st.lasing and G.L("激光照射器：照射中", "Laser designator: lasing") or G.L("激光照射器：开", "Laser designator: on"))
          or G.L("激光照射器：关", "Laser designator: off")
      else
        Wp.stat.Text = ""
      end
      -- 左边一列
      local I = Wp.info
      local thr = st.thrE or st.thr or 0
      if thr > 100.5 then I.thr.val.Text, I.thr.val.TextColor3 = G.L("加力", "WEP"), RGB(255, 84, 70)
      else I.thr.val.Text, I.thr.val.TextColor3 = string.format("%d %%", math.floor(thr + 0.5)), Wp.PARAM end
      local spdK = (st.spd or 0) / AD.M * 3.6
      local altM = pos.Y / AD.M
      I.ias.val.Text = string.format("%d km/h", math.floor(spdK * math.exp(-math.max(altM, 0) / 17000) + 0.5))   -- 表速：真速 ×√(空气密度比)，密度按 8.5 公里标高（估）
      I.spd.val.Text = string.format("%d km/h", math.floor(spdK + 0.5))
      -- 挂着的武器：按种类一行（对地导弹 / 制导炸弹 / 炸弹 / 火箭弹 / 空对空），数量、型号；选着的那一行前面「>」
      do
        local KL = { agm = G.L("对地导弹", "AGM"), gbu = G.L("制导炸弹", "GBU"), bomb = G.L("炸弹", "BMB"), rkt = G.L("火箭弹", "RKT"), aam = G.L("空对空", "AAM") }
        local ORDER = { "agm", "gbu", "bomb", "rkt", "aam" }
        local seen, rows = {}, {}
        for _, wd in ipairs(st.wl or {}) do
          local ww = AD.W[wd]
          if ww then
            local kk = (ww.kind == "bomb" and ww.guided) and "gbu" or ww.kind
            if KL[kk] and not seen[kk] then
              seen[kk] = { wid = wd, n = 0 }
            end
            if seen[kk] then seen[kk].n += (left(wd) or 0) end
          end
        end
        for _, kk in ipairs(ORDER) do if seen[kk] then rows[#rows + 1] = { k = kk, r = seen[kk] } end end
        local curK = w and ((w.kind == "bomb" and w.guided) and "gbu" or w.kind) or nil
        for i = 1, 4 do
          local R0 = I["w" .. i]
          local e = rows[i]
          if e then
            local okN, nm = pcall(T, "aw." .. e.r.wid)
            R0.cap.Text = KL[e.k]
            R0.val.Text = tostring(e.r.n)
            R0.nm.Text = okN and nm or e.r.wid
            R0.pre.Text = (e.k == curK) and ">" or ""
          else
            R0.cap.Text, R0.val.Text, R0.nm.Text, R0.pre.Text = "", "", "", ""
          end
        end
      end
      I.flr.val.Text = tostring(st.flares or 0)
      I.chf.val.Text = tostring(st.chaff or st.flares or 0)
      Wp.panel.layout(vs)
    end
    local lv = cam.CFrame.LookVector
    TG.north.Rotation = -90 - math.deg(math.atan2(lv.X, -lv.Z))
    -- 投出去的弹还在飞：TTI 按它离瞄准点多远、多快；没投就按现在投下去要飞多久
    local live, tti = nil, nil
    for _, s2 in pairs(G.flyingShots or {}) do
      if s2.by ~= nil and s2.by == st.id and (s2.kind == "bomb" or s2.kind == "missile" or s2.kind == "rocket") then
        if not live or s2.t < live.t then live = s2 end
      end
    end
    if live then
      tti = (tgtP - live.p).Magnitude / math.max(live.v.Magnitude, 1)
      live.tti0 = live.tti0 or math.max(tti, 0.1)
      TG.bar.Size = UDim2.fromScale(clamp(1 - tti / live.tti0, 0, 1), 1)
    else
      TG.bar.Size = UDim2.fromScale(0, 1)
      if w and w.kind == "bomb" then
        local h = pos.Y - math.max(ground(pos.X, pos.Z), 0)
        local vy = -st.vel.Y
        tti = (-vy + math.sqrt(math.max(0, vy * vy + 2 * GR * math.max(h, 0)))) / GR
      elseif w and (w.kind == "agm" or w.kind == "rkt") then
        tti = slant * AD.M / math.max(w.speed or 300, 1)
      end
    end
    TG.tti.Text = "TTI " .. fmtT(tti)
    TG.ttiBig.Text = fmtT(tti)
    -- 右栏（直升机的瞄准镜没有激光编码、投弹方式那几行：只写武器、弹数、飞行时间）
    local heli = st.d.kind ~= "jet"
    local nm = wid and T("aw." .. wid) or "--"
    local cnt = 0
    if wid then for i, x in ipairs(st.load or {}) do if x == wid then cnt += (st.stores and st.stores[i]) or 0 end end end
    TG.rel.Text = heli and (nm .. ((wid and cnt > 0) and ("  ×" .. cnt) or "")) or ((REL[w and w.kind or "gun"] or "PRE") .. "    " .. nm)
    TG.away.Text = live and (nm .. "  AWAY") or ""
    local laser = PD.laserW(w)
    local LI = G.flyLaserInfo()
    TG.arm.Text = laser and "LASER ARM" or ((w and w.guide == "gps") and "GPS  COORD" or "")
    -- 自己那枚激光弹的状态（服务器 "shotLsr"）：IOG 惯性 / TRK 跟踪 / LOST 丢了；没有弹在飞：照射器的状态
    local lm = LI.m and (({ iog = "IOG", trk = "TRK", lost = "LOST" })[LI.m] or "") or nil
    TG.lst.Text = (lm and (lm .. (LI.tti and string.format("    %d s", math.ceil(LI.tti)) or "")))
      or (st.lasing and "LASING  ·  1688") or (st.laserOn and "LSR ARM  ·  NO SPOT") or (laser and "LSR OFF") or ""
    -- 提示一句：快到了激光还没开；弹在飞要一直照着；照不到；锁着车；地面点；还没有瞄准点
    TG.say.Text = (LI.alert and blinkOn and T("air.laserNow")) or (LI.alert and "") or (wk and T("eo.sayMask")) or (live and T("eo.sayHold"))
      or (point and T("eo.sayPoint")) or (tgp and T("eo.sayArea")) or T("eo.saySearch")
    eoHint.Text = LI.has and (T("eo.hint") .. "\n" .. T("eo.hintLsr", LI.key)) or T("eo.hint")
  end

  function G.stepFly(dt)
    G.try_(gEffect, dt)
    local S = G.S
    local vs = S and S.alive and S.veh or nil
    if vs and not vs.air then vs = nil end
    if vs and (not st or st.id ~= vs.id) then
      if st then stop() end
      begin(vs)
    elseif not vs and st then
      stop()
    end
    if not st then return end
    if not st.em.Parent then stop() return end
    local d = st.d
    st.pilot = vs.pilot == true
    local fl = G.flyLast or {}   -- 阵亡镜头（DeathFx.lua）：刚才坐的是哪一架（死的那一刻这里可能已经 stop 了）
    fl.id, fl.t, fl.kind, fl.test = st.id, os.clock(), d.kind, st.em:GetAttribute("TestDrive") == true
    G.flyLast = fl
    st.stores = st.storesLocal or {}
    -- 服务器推来的弹药数（半秒一次）：比本地扣的数少才换（本地先扣过的不回弹）
    if vs.stores then
      st.storesLocal = st.storesLocal or table.clone(vs.stores)
      for i, n in ipairs(vs.stores) do
        if st.storesSeen == nil or st.storesSeen[i] ~= n then st.storesLocal[i] = n end
      end
      st.storesSeen = table.clone(vs.stores)
      st.stores = st.storesLocal
    end
    st.gunAmmo, st.flares, st.load = vs.gun or 0, vs.flares or 0, vs.load or st.load
    -- 油量（服务器算，属性 Fuel / FuelX）：烧干了熄火；挂着的副油箱算阻力，油多算重量
    local f0, x0 = st.em:GetAttribute("Fuel"), st.em:GetAttribute("FuelX")
    st.fuel = (type(f0) == "number") and f0 or 1
    st.fuelX = (type(x0) == "number") and x0 or 0
    st.out = st.fuel <= 0 and st.fuelX <= 0
    st.heavy = AD.heavy(d, st.fuel, st.fuelX)
    st.drag, st.tanks = 0, 0
    for i, s2 in ipairs(d.st or {}) do
      local w2 = st.load and st.load[i] and AD.W[st.load[i]]
      if w2 and w2.kind == "tank" and (st.stores[i] or 0) > 0 then
        st.drag += w2.drag * st.stores[i]
        st.tanks += st.stores[i]
      end
    end
    -- 镜头转动
    if not G.mobile then UIS.MouseBehavior = Enum.MouseBehavior.LockCenter end
    local md = G.mouseDelta and G.mouseDelta(st.eo or st.uav) or UIS:GetMouseDelta()   -- 设置里的灵敏度、反转 Y（Settings.lua）
    if G.mslFollowing and G.mslFollowing() then md = Vector2.zero end   -- 导弹视角：鼠标转镜头看弹，飞机照原来的航向飞
    -- 平板前视光电变焦：倍率越大鼠标越慢（准星在画面上走得一样快）
    st.zoomS = st.zoomS + ((((st.uav and st.dcam == "nose") or st.eo) and st.zoom or 1) - st.zoomS) * math.min(1, dt * 8)
    local mdRaw = md
    if st.uav or st.eo then md = md / st.zoomS end
    if st.eo and not st.tgp then
      -- 没稳定（战雷：进光学默认不稳定）：吊舱跟着机体走——鼠标转的是相对机头的方位、俯仰，飞机一转画面跟着转
      st.eoAz = (st.eoAz or 0) - md.X * SENS
      st.eoEl = clamp((st.eoEl or 0) - md.Y * SENS, -1.6, 0.6)
      local lk = st.cf.LookVector
      st.eoYaw = math.atan2(-lk.X, -lk.Z) + st.eoAz
      st.eoPitch = clamp(math.asin(clamp(lk.Y, -1, 1)) + st.eoEl, -1.56, 0.35)
    elseif st.eo then   -- 稳定着（地面点 / 跟着车）：鼠标是修正——挪的是稳定的那一点
      -- 跟着车时手抖不放开（12-03「吊舱锁定不太好对准」）：鼠标连着挪出车在画面里的那一圈（至少 18 像素，0.3 秒里攒的）才改成稳定在地面点
      if os.clock() - (st.slewT or 0) > 0.3 then st.slewAcc = 0 end
      if (md.X ~= 0 or md.Y ~= 0) and st.tgp.em then
        st.slewAcc = (st.slewAcc or 0) + mdRaw.Magnitude
        st.slewT = os.clock()
        if st.slewAcc < math.max(18, (st.tgpPx or 0) * 0.5) then md = Vector2.zero end
      end
      if md.X ~= 0 or md.Y ~= 0 then   -- 挪稳定点：瞄准点跟着挪（下面按新的方向重新找地面点），跟着车就改成地面点
        st.tgpSlew = true
        PD.area(st.tgp)
      end
      st.eoYaw -= md.X * SENS
      st.eoPitch = clamp(st.eoPitch - md.Y * SENS, -1.56, 0.35)
    else
      local pitLook = key(Enum.KeyCode.C) and G.interiorOn and G.interiorOn()   -- 座舱里按住 C 自由看（Interior.lua 转头）：准心不动（原来按住 Alt，用户 11-29「不要用到alt建」）
      if st.bsight and d.kind == "jet" and st.pilot then
        -- 轰炸瞄准镜里（战雷）：鼠标左右只细细地修航向（教官带着转、保持平飞），上下不管；纯键盘驾驶时鼠标不管飞
        if mouseAim and not G.mobile then
          st.aimYaw -= md.X * SENS * 0.15
          st.aimPitch += (0 - st.aimPitch) * math.min(1, dt * 1.2)
        end
      elseif d.kind == "jet" and not G.mobile and not pitLook then
        if st.fl then   -- 自由视角（右键拖着）：鼠标转世界里的方向（准心、飞机照旧）
          st.fl.yaw -= md.X * SENS
          st.fl.pitch = clamp(st.fl.pitch - md.Y * SENS, -1.45, 1.45)
        elseif st.pilot and not st.uav and mouseAim and not key(Enum.KeyCode.C) and not st.ground then
          -- 战雷式鼠标瞄准：鼠标转想去的方向（世界里的方向，可以转到身后——飞机掉头追过去）
          st.aimYaw -= md.X * SENS
          st.aimPitch = clamp(st.aimPitch - md.Y * SENS, -1.45, 1.45)
          if st.mHold then   -- 按完方向键、准星圈跟着航迹的时候：鼠标推了多少记下来，过了 1.5° 教官照这个接手
            st.mHoldYaw = (st.mHoldYaw or 0) - md.X * SENS
            st.mHoldPitch = (st.mHoldPitch or 0) - md.Y * SENS
          end
        elseif st.pilot and not st.uav then
          -- 有人开的固定翼（用户 11-21：WASD 控制方向、不要准心控制）、战雷鼠标瞄准时在地上滑跑：鼠标不管方向，鼠标直接转镜头——
          --   看世界里的一个方向（方位、俯仰），转到哪停在哪，不再被拽回机头（用户 11-28「飞机驾驶不要强制让镜头跟着机头」；
          --   原来纯键盘时镜头钉在机头上，只有按住右键才能转、松开就滑回去）；按 C 回到身后
          if md.X ~= 0 or md.Y ~= 0 then
            if not st.kbLook then
              local lk = cam.CFrame.LookVector
              st.kbLook = { yaw = math.atan2(-lk.X, -lk.Z), pitch = math.asin(clamp(lk.Y, -1, 1)) }
            end
            st.kbLook.yaw -= md.X * SENS
            st.kbLook.pitch = clamp(st.kbLook.pitch - md.Y * SENS, -1.45, 1.45)
          end
        elseif st.pilot then   -- 无人机：鼠标推的是想去的方向（飞机自动转过去）
          -- 镜头跟着机身：按镜头的左右、上下转（倒飞、竖直爬升时鼠标往上照样是画面上方），再限制在机头前方的椭圆里
          --   （鼠标没动就不管：自动驾驶、降落辅助给的方向照原样）
          if md.X ~= 0 or md.Y ~= 0 then
            local _, up, rt = jetCamBasis()
            local a = autoDir()
            if md.X ~= 0 then a = CFrame.fromAxisAngle(up, -md.X * SENS):VectorToWorldSpace(a) end
            if md.Y ~= 0 then a = CFrame.fromAxisAngle(rt, -md.Y * SENS):VectorToWorldSpace(a) end
            setAim(clampAim(a))
          end
        else
          st.aimYaw -= md.X * SENS
          st.aimPitch = clamp(st.aimPitch - md.Y * SENS, -1.45, 1.45)
        end
      end
      -- 直升机：机头跟着准心转（鼠标转的就是准心）；手机没有鼠标、坐后面的人不开飞机：镜头跟着机头一起转
      if d.kind == "heli" then
        if (G.mobile or not st.pilot) and st.yawSeen then st.camYaw += angDiff(st.yawSeen, st.yaw) end
        -- 按住 C 自由看（原来按住 Alt，用户 11-29「不要用到alt建」）：机头停在按下时的准心上；松开回到原来的准心
        --   12-06：按住右键也是（「右键摁住屏幕推动视角」，同固定翼）
        local alt = st.pilot and not G.mobile and (key(Enum.KeyCode.C) or st.rmbLook == true) and not st.eo
        if alt and not st.freeLook then
          st.freeLook = { st.camYaw, st.camPitch }
          st.noseYaw, st.nosePitch = st.camYaw, st.camPitch   -- 机头的方位、俯仰都停在按下那一刻
        elseif not alt and st.freeLook then
          st.camYaw, st.camPitch = st.freeLook[1], st.freeLook[2]
          st.freeLook, st.noseYaw, st.nosePitch = nil, nil, nil
        end
      end
      st.yawSeen = st.yaw
      st.camYaw -= md.X * SENS
      st.camPitch = clamp(st.camPitch - md.Y * SENS, -1.2, 0.9)
    end
    -- 飞
    if st.pilot and not st.crashed then
      if d.kind == "jet" then jetPhysics(dt) else heliPhysics(dt) end
      -- 撞楼、撞舰岛：沿着速度方向打一条射线
      local stepV = st.vel * dt * 1.6
      if stepV.Magnitude > 0.5 and not st.ground then
        -- 坦克交战区四周看不见的墙（HoggarBuild「Bounds」里的 Bound：拦坦克的，碰撞开着、射线也打得到）飞机穿过去——
        --   12-02 测试员：试飞 7 次有 2 次出生六七秒、平飞着就被判「撞到 …Bounds.Bound」坠毁。打到墙就从墙后面接着打（墙后面的楼照样撞）
        local o, dv = st.cf.Position, stepV + stepV.Unit * d.L * 0.4
        local res = nil
        for _ = 1, 3 do
          res = workspace:Raycast(o, dv, mapParams)
          if not (res and res.Instance and res.Instance.Name == "Bound" and res.Instance.Parent and res.Instance.Parent.Name == "Bounds") then break end
          local used = (res.Position - o).Magnitude + 5
          if used >= dv.Magnitude then res = nil break end
          o = o + dv.Unit * used
          dv = dv.Unit * (dv.Magnitude - used)
          res = nil
        end
        if res and res.Normal.Y < 0.6 then
          local okN, nm = pcall(function() return res.Instance:GetFullName() end)
          crash("hit", string.format("撞到 %s（法线朝上 %.2f）", okN and nm or "?", res.Normal.Y), { p = res.Position, n = res.Normal })
        end
      end
      -- 交战区外远处的岩体（12-06，MapHoggar ROCKS ⑤：只在本机画、服务器不摆碰撞体）：插进岩体（占地八成半径以内、八成高以下）照撞石头算
      if not st.crashed and Map.rockAt then
        local p = st.cf.Position
        local q = Map.rockAt(p.X, p.Z, 0)
        if q and q.col == false and p.Y > q.y and p.Y < q.y + (q.top - q.y) * 0.8 then
          local dx, dz = p.X - q.x, p.Z - q.z
          if dx * dx + dz * dz < (q.r * 0.85) ^ 2 then
            crash("hit", string.format("撞到岩体 %s#%d", tostring(q.k), q.id), { p = p, n = Vector3.new(dx, 0, dz).Unit })
          end
        end
      end
      -- 飞出作战区（±Map.PLAY，约 5 公里）：自动掉头（喷气机掉头半径七八百格）；再往外硬拦住（服务器在 Map.PLAY + 1200 以外不认）
      local p = st.cf.Position
      -- 作战区按所在的区块算（Zones.lua：训练场在十万格外，边界、掉头的方向都按训练场中心）
      local Zn = Map.Zones
      local zn = Zn and Zn.of(p.X, p.Z) or "battle"
      local cx, cz = 0, 0
      if Zn then cx, cz = Zn.center(zn) end
      local lim = Zn and Zn.play(zn, Map) or Map.PLAY
      local rx, rz = p.X - cx, p.Z - cz
      -- 出了作战区：不再自动掉头（用户 11-27「超出战场区域开始读秒吧 读完了自动炸」，同战雷）——操纵照旧在玩家手里，
      --   服务器读秒（Air.lua oobStep，剩几秒在飞机的 Oob 属性上，平显正中写），读完判毁；再往外 12000 格服务器直接判毁，
      --   这里的硬边只是保险（别飞进别的区块）
      st.oob = math.abs(rx) > lim or math.abs(rz) > lim
      local hard = lim + 12500
      if math.abs(rx) > hard or math.abs(rz) > hard then
        st.cf = st.cf - p + V(cx + math.clamp(rx, -hard, hard), p.Y, cz + math.clamp(rz, -hard, hard))
        if d.kind == "heli" then st.hv = V() end
      end
      local ceil = Map.CEIL or 2600   -- 升限按地图（雪山的角峰四千多格，上面还要留两三千格飞：Map.CEIL 7200）
      if p.Y > ceil then
        st.cf = st.cf - V(0, p.Y - ceil, 0)
        if st.fm and st.fm.live then
          st.fm.vy = math.min(st.fm.vy, 0)
          -- 顶着升限：飞行物理接着算（只是高度、爬升率封住），不当成「别处改了姿态」每帧重新起步——原来每帧重启，飞控的回路接不上，
          --   贴着升限一拉杆机头就自己一直往上翻、越拉越大（模拟器量的：松杆 5 秒机头从 9° 翻到 45°、过载 3.8 g）
          st.vel = V(st.vel.X, math.min(st.vel.Y, 0), st.vel.Z)
          st.fmCF, st.fmVel = st.cf, st.vel
        end
      end
    elseif st.crashed and st.wreckV and st.wreckV.wreck then   -- 自己撞了：跟着本机演的残骸（不定在服务器最后收到的位置上）
      st.cf = st.wreckV.cf
      local B = st.wreckV.wreck.body
      if B then st.vel = B.v end
    else
      st.cf = st.em.Root.CFrame   -- 坐在后面：跟着服务器
    end
    -- 发动机声跟着油门（固定翼：加力更尖更响）、总距（直升机：拉得越狠越沉）
    if not st.engOwn and G.airOwnReady and (st.engOwnT or 0) < os.clock() then   -- 录音刚载好：换过去
      st.engOwnT = os.clock() + 0.5
      if G.airOwnReady(d) and G.airOwnStart(d) then
        st.engOwn = true
        if st.engSnd then st.engSnd:Destroy() st.engSnd = nil end
      end
    end
    if st.engOwn then
      local wae = G.wtaFlight and G.wtaFlight(st.em)
      local dead = st.out == true or st.crashed == true or (wae ~= nil and wae.eng <= 0)
      st.engDie = approach(st.engDie or 0, dead and 1 or 0, dt / ((st.crashed and 0.35) or (dead and 3.5) or 1.5))
      G.airOwnStep(dt, st, math.clamp((st.thrE or st.thr or 0) / 100, 0, 1.3), st.engDie, (wae and wae.eng < 1 and wae.eng > 0) and (1 - wae.eng) or 0,
        math.clamp(st.tq or math.abs((st.c and st.c.col) or 0), 0, 1.1), st.crashed and (1 - st.engDie) or math.clamp((st.rpm or 100) / 100, 0, 1.1),
        G.interiorOn ~= nil and G.interiorOn())
    end
    if st.engSnd then
      -- 发动机打坏了 / 油烧干（用户 11-25「发动机各种状态 冒烟什么的都要做出来」）：转速慢慢掉下去、声音没了，只剩风声；受伤的转得发涩（音高低一点、一抖一抖）
      local wae = G.wtaFlight and G.wtaFlight(st.em)
      local dead = st.out == true or (wae ~= nil and wae.eng <= 0)
      st.engDie = approach(st.engDie or 0, dead and 1 or 0, dt / (dead and 3.5 or 1.5))
      if d.kind == "jet" then
        local tq = math.clamp((st.thrE or st.thr or 0) / 100, 0, 1.3)
        local rough = (wae and wae.eng < 1 and wae.eng > 0) and (1 - wae.eng) or 0
        st.engSnd.PlaybackSpeed = (0.75 + 0.45 * tq) * (1 - 0.45 * st.engDie) * (1 - 0.12 * rough + 0.05 * rough * math.sin(os.clock() * 23))
        st.engSnd.Volume = (0.3 + 0.6 * tq) * (1 - st.engDie) * 0.3   -- 12-02 晚用户「飞机发动机噪音太大」× 0.55，12-03 又说「飞机发动机太吵」再降到 0.3
      else
        -- 直升机（第七十三包）：越使劲（扭矩）越沉，旋翼转速掉了音调跟着往下走
        local load = math.clamp(st.tq or math.abs((st.c and st.c.col) or 0), 0, 1.1)
        st.engSnd.PlaybackSpeed = (0.95 + 0.12 * load) * (0.6 + 0.4 * math.clamp((st.rpm or 100) / 100, 0, 1.1))
        st.engSnd.Volume = (0.7 + 0.4 * load) * 0.3 * (1 - 0.6 * st.engDie)   -- 同上；熄火了只剩旋翼的风声
      end
      if st.crashed then st.engSnd.Volume = 0 end
    end
    -- 摔了（客户端判的坠毁）3 秒服务器还没判毁（没认成坠机、或者那一包丢了）：自己回机库，不用再长按 H
    --   （用户 11-27「我坠机能不能自动返回主页」；服务器判毁的照常走阵亡画面，几秒后自动回机库）
    if st.pilot and st.crashed then
      st.crashT = st.crashT or os.clock()
      if not st.crashBack and os.clock() - st.crashT > 3 then
        st.crashBack = true
        G.R.Drive:FireServer({ op = "exit", hangar = true })
      end
    end
    -- 航炮后坐：开火时机身高频抖一点（模型跟着抖，用户：飞机机炮要有散布、后坐力和打击感）
    local gunOn = st.pilot and st.trig and (st.gunAmmo or 0) > 0 and not st.crashed
    st.recoil = approach(st.recoil or 0, gunOn and 1 or 0, dt * (gunOn and 14 or 6))
    st.hitKick = math.max(0, (st.hitKick or 0) - dt * 5)
    -- 航炮开火不再抖机身（用户 11-27「机炮开打的时候屏幕不要往前拉 就正常就行 也别搞后坐力」）：st.recoil 只留给界面用
    -- 镜头
    local pos = st.cf.Position
    -- 按 L 跟踪自己的导弹（MslCam.lua，用户 11-27「l没法看导弹视角」）：那边每帧摆镜头，这一帧飞行镜头算完照旧还给它——
    --   两边都在每帧写镜头，谁后写谁赢：原来飞行镜头在 RenderStepped 里后写，跟踪导弹的镜头一闪就被盖掉
    local mslHold = (G.mslFollowing ~= nil and G.mslFollowing()) and { cam.CFrame, cam.FieldOfView } or nil
    if st.crashed and st.wreckV and st.wreckV.wreck then
      -- 自己撞了：镜头跟着残骸（同阵亡镜头 DeathFx：在它后上方、顺着它往哪冲慢慢转），永远在地面以上；阵亡镜头接手时从这里接着
      local f = st.wreckV.cf.Position
      local vv = st.vel or V()
      local flat = V(vv.X, 0, vv.Z)
      if flat.Magnitude > 8 then st.crashHead = (st.crashHead or flat.Unit):Lerp(flat.Unit, math.min(1, dt * 1.5)) end
      if not st.crashHead then
        local lk = V(cam.CFrame.LookVector.X, 0, cam.CFrame.LookVector.Z)
        st.crashHead = (lk.Magnitude > 0.05) and lk.Unit or V(0, 0, -1)
      end
      local head = (st.crashHead.Magnitude > 1e-3) and st.crashHead.Unit or V(0, 0, -1)
      local dist = math.max(d.L, (d.W or 0) * 0.7) * 0.9 + 22
      local off = -head * dist + V(0, dist * 0.35 + 6, 0)
      st.crashOff = st.crashOff and st.crashOff:Lerp(off, math.min(1, dt * 2)) or (cam.CFrame.Position - f)
      local want = f + st.crashOff
      local gy = (G.camGroundAt and G.camGroundAt(want.X, want.Z, want.Y)) or ground(want.X, want.Z)
      if want.Y < gy + 3 then want = V(want.X, gy + 3, want.Z) end
      local fy = (G.camGroundAt and G.camGroundAt(f.X, f.Z, f.Y)) or ground(f.X, f.Z)
      local look = (f.Y < fy + 1) and V(f.X, fy + 1, f.Z) or f
      cam.CFrame = CFrame.lookAt(want, look)
    elseif st.eo then
      PD.camera()
    elseif st.uav and st.dcam == "nose" then
      -- 无人机前视光电（机头下面的光电球）：顺着鼠标想去的方向看（手机上就是机头方向），不画镜头抖动
      local eye = (st.cf * CF(0, -d.H * 0.22, -d.L * 0.5 - 0.8)).Position
      local look = G.mobile and st.cf.LookVector or aimDirNow()
      cam.CFrame = CFrame.lookAt(eye, eye + look * 100)
    elseif st.bsight and d.kind == "jet" and st.pilot then
      -- 轰炸瞄准镜（F7）：机腹下面往下看，稳定地对着炸弹现在投下去的落点（十字中心）；画面的上方是航迹方向，
      --   地面从上往下滑过十字（目标走到十字中心就投）；不画抖动
      local imp, tf = bombNow()
      st.bsImp, st.bsTf = imp, tf
      st.bsAim = st.bsAim and st.bsAim:Lerp(imp, 1 - math.exp(-dt * 12)) or imp
      local eye = (st.cf * CF(0, -d.H * 0.5 - 0.8, -d.L * 0.15)).Position
      local look = st.bsAim - eye
      look = (look.Magnitude > 1) and look.Unit or V(0, -1, 0)
      local hv = V(st.vel.X, 0, st.vel.Z)
      local lk0 = V(st.cf.LookVector.X, 0, st.cf.LookVector.Z)
      local trk = (hv.Magnitude > 1 and hv.Unit) or (lk0.Magnitude > 1e-3 and lk0.Unit) or V(0, 0, -1)
      local sK = clamp(-look.Y, 0, 1)
      cam.CFrame = CFrame.lookAt(eye, eye + look * 100, (trk * sK + V(0, 1, 0) * (1 - sK)).Unit)
      -- 视野：镜片（屏幕高的 92%）从十字到上边框住落点前方 4.5 秒的地面（目标提前几秒就看得见滑过来），
      --   慢的时候至少框住三倍杀伤半径；Z 变焦 1 → 2 → 4 倍
      local _, bww = bombW()
      local slant = math.max((st.bsAim - eye).Magnitude, 1)
      local ahead = st.bsAim + trk * (hv.Magnitude * 4.5)
      local a1 = math.acos(clamp(look:Dot((ahead - eye).Unit), -1, 1))
      local a2 = math.atan(((bww and bww.splash) or 30) * 3 / slant)
      st.bsFov = clamp(2 * deg(math.max(a1, a2)) / 0.92, 6, 75) / (st.bsZoom or 1)
    elseif d.kind == "jet" and st.pilot then
      -- 镜头钉在飞机后上方、顺着机头看（用户 11-21：飞行方向标志应该固定位置）：机头前方的全息标记一直在屏幕正中，
      --   鼠标推的准星圈在画面里走（原来镜头顺着鼠标瞄准方向看，标记跟着机头在画面里到处跑）；手机上一样
      local fwd0 = st.cf.LookVector
      local upY = st.cf.UpVector.Y
      -- 镜头跟着机身滚转几成：设置「纯键盘时镜头跟着滚转」（默认 0：地平线水平，同战雷；用户 11-27 问「视角会跟随飞机滚筒而滚动 战雷是否是这样」）
      --   用户 11-28 夜「飞机不管转弯还有滚筒 为什么都会回正呢 我觉得这回正可以有但是目前回正太明显了」：原来坡度过了七十来度、倒飞时
      --   镜头就跟着机身滚（画面里的飞机看着「回正」了），转完、滚完又滚回地平线——大坡度转弯、横滚一圈都看得见镜头来回转。
      --   现在只有翻筋斗（机头竖过 58°、从上面翻过去）时才跟着机身转，回到正飞再慢慢回地平线；平着横滚、大坡度转弯地平线一直是平的，
      --   飞机在画面里照实滚（战雷的第三人称）
      if math.abs(fwd0.Y) > 0.85 then st.camLoop = true elseif upY > 0.5 then st.camLoop = false end
      local kwT = (1 - clamp(G.camRollK or 0, 0, 1)) * clamp((0.97 - math.abs(fwd0.Y)) / 0.25, 0, 1) * (st.camLoop and clamp((upY + 0.3) / 0.6, 0, 1) or 1)
      st.camUpK = (st.camUpK or kwT) + (kwT - (st.camUpK or kwT)) * math.min(1, dt * 2.5)
      local fwd, upC = jetCamBasis()
      -- 机头标记跟着机动小幅位移（用户 11-21：像 MWT 那样视角里有个会位移的飞机小标志）：镜头朝机头「0.1 秒前」的方向——
      --   按机头现在转多快往后让一点（最多 3.5°），转慢了就跟上、停住正好对齐：压杆转弯时标记往转的那边挪两三度。
      --   用户 11-29「俯仰给我一种跷跷板的感觉」「我不要回正悄悄板」「还是会啊」：原来是一阶平滑慢半拍追机头（最多差 7°）——
      --   飞机自己停住了，镜头还在往上追，画面里的飞机、机头标记往回摆 3°～6°（离线模拟 tools/test/camsim.luau 量的），看着就是跷跷板、回正；
      --   现在机头停住以后画面里不再往回摆（0.1° 上下）。原来更早镜头死钉在机头上，标记一动不动；再原来镜头跟着鼠标瞄准方向，标记在画面里到处跑
      local function noseCam(noseF)
        local lagV = st.cf.UpVector * ((st.pr or 0) * 0.1) + st.cf.RightVector * ((st.yr or 0) * 0.1)   -- 机头往上 / 往右转多快（q、r）× 0.1 秒
        if lagV.Magnitude > rad(3.5) then lagV = lagV.Unit * rad(3.5) end
        local c = noseF - lagV
        return (c.Magnitude > 1e-3) and c.Unit or noseF
      end
      local wtCam = mouseAim and not st.uav and not G.mobile and not st.ground
      local noseK = 1   -- 镜头有几成跟着机头（下面位置的弹簧、过载甩开按这个）
      if wtCam then   -- 战雷式：镜头顺着鼠标想去的方向（飞机在画面里追过去），镜头的上方就是天上（地平线不歪）
        local a = autoDir()
        st.camA = (st.camA or st.camF or a):Lerp(a, 1 - math.exp(-dt * 14))
        st.camA = (st.camA.Magnitude > 1e-3) and st.camA.Unit or a
        -- 按着方向键、松开以后鼠标还没动（准星圈跟着航迹，mHold）：镜头 0.25 秒渐变成跟着机头（同纯键盘）——原来顺着航迹，
        --   机头停住以后航迹还在往上追、迎角退回配平那几度，画面里的飞机往回摆（同上面的跷跷板）；鼠标一动教官接手，再渐变回准星圈
        local keysOn = math.abs(st.kP or 0) + math.abs(st.kR or 0) + math.abs(st.kY or 0) > 0.02
        st.camNK = approach(st.camNK or 0, (keysOn or st.mHold) and 1 or 0, dt / 0.25)
        noseK = st.camNK * st.camNK * (3 - 2 * st.camNK)
        local dir = (noseK > 0) and st.camA:Lerp(noseCam(fwd), noseK) or st.camA
        st.camF = (dir.Magnitude > 1e-3) and dir.Unit or st.camA
        fwd, upC = st.camF, V(0, 1, 0)
        st.kbLook = nil   -- 离地以后交给鼠标瞄准（镜头顺着准星圈）
      else
        st.camA, st.camNK = nil, nil
      end
      if not wtCam and st.kbLook then   -- 鼠标转开的镜头：停在那个方向，地平线放平（不跟着机头）
        fwd = (CFrame.Angles(0, st.kbLook.yaw, 0) * CFrame.Angles(st.kbLook.pitch, 0, 0)).LookVector
        upC = V(0, 1, 0)
        st.camF = fwd
      elseif not wtCam then
        st.camF = noseCam(fwd)
        fwd = st.camF
      end
      -- 自由视角（右键拖动）：看世界里的方向（方位、俯仰），地平线放平，跟飞机的滚转、拉杆无关；松开 0.35 秒滑回追尾。
      --   两头按方位角、俯仰角插值（往身后看也不会从机身里穿过去）
      st.flK = approach(st.flK or 0, st.fl and 1 or 0, dt / (st.fl and 0.12 or 0.35))
      if st.fl then st.flLast = { yaw = st.fl.yaw, pitch = st.fl.pitch } end
      st.flDir = nil
      if st.flK > 1e-3 and st.flLast then
        local k = st.flK * st.flK * (3 - 2 * st.flK)
        local y0, p0 = math.atan2(-fwd.X, -fwd.Z), math.asin(clamp(fwd.Y, -1, 1))
        local yw = y0 + angDiff(y0, st.flLast.yaw) * k
        local pt = p0 + (st.flLast.pitch - p0) * k
        fwd = (CFrame.Angles(0, yw, 0) * CFrame.Angles(pt, 0, 0)).LookVector
        upC = upC:Lerp(V(0, 1, 0), k)
        upC = (upC.Magnitude > 1e-3) and upC.Unit or V(0, 1, 0)
        if st.fl then st.flDir = fwd end   -- 座舱里转头也看这个方向（Interior.lua）
      end
      st.lookYaw, st.lookPitch = 0, 0
      -- 用户：视角要离飞机近一点（最早一倍半机身长再往后 26 格；11-18 改成 0.85 倍 + 12 格；11-18 晚又说再近一点）：
      --   现在 0.62 倍 + 6 格（歼-20 从 60 格到 41 格），按机身长和七成翼展里大的算——B-2 这种翼展比机身长得多的，镜头转到侧面不钻进机翼
      local size = math.max(d.L, d.W * 0.7)
      local back = size * 0.62 + 6
      -- 镜头的位置带弹簧慢半拍跟上，加速度把镜头往反方向甩开一点（转弯时飞机在画面里往外偏、拉起时往下沉）；大过载、加力时轻轻抖。
      --   看的方向一直是机头前方 300 格那一点（全息标记就在那里），位置怎么甩标记都在正中
      local want = -fwd * back + upC * (d.H * 0.45 + 2.5)
      -- 位置的弹簧：跟着机头时快（原来 7：机头转得快时镜头位置落后几格，停住以后飞机在画面里再往回挪几度——也是跷跷板）
      st.camOff = st.camOff and st.camOff:Lerp(want, 1 - math.exp(-dt * (7 + 13 * noseK))) or want
      local acc = st.accV or V()
      local push = -acc * 0.014 * (1 - (st.flK or 0))   -- 自由视角：不被过载甩
      -- 跟着机头时只留前后（加速往后退一点、减速近一点），不按升力方向甩：拉杆时飞机在画面里被甩开、松手又回来，看着一上一下
      push = push:Lerp(fwd * push:Dot(fwd), noseK)
      if push.Magnitude > 5 then push = push.Unit * 5 end
      st.camPush = (st.camPush or push):Lerp(push, 1 - math.exp(-dt * 4))
      local camPos = pos + st.camOff + st.camPush
      local gl = acc.Magnitude / GR   -- 大概几个 g
      -- 大过载轻轻抖（用户 11-28 夜「飞机飞的还是不够稳」）：原来 3 g 起抖、9 g 时镜头高频晃半度多，急转弯一路都在晃；
      --   现在 5 g 起、最多 0.2°（还是「大过载时有轻微抖动」）
      local amp = math.clamp((gl - 5) * 0.0007, 0, 0.0035) + ((st.thrE or 0) > 100 and 0.0008 or 0)
      local t = os.clock()
      -- 抖振（用户 11-20：载具照 UE5 的水平升级）：迎角大（12° 以上）、快失速时机身一阵阵发抖——镜头高频抖、一层低沉的嗡嗡声
      local buf = 0
      if not st.ground then
        -- 迎角到失速迎角的八成才开始抖（原来 12° 起：电传战斗机急转弯迎角二十几度，一直在抖，看着飞机不稳）
        local aS = (st.fmD and st.fmD.aSr) and math.deg(st.fmD.aSr) or 20
        local aoaK = math.clamp((math.abs(st.aoaDeg or 0) - aS * 0.8) / (aS * 0.2), 0, 1)
        local stallK = math.clamp((d.stall * 1.3 - st.spd) / math.max(d.stall * 0.3, 1), 0, 1)
        buf = math.max(aoaK, stallK)
      end
      st.buffet = buf
      if st.windSnd then   -- 风声：速度给底（0.25 倍极速以上才有），过载 3 g 以上变响、往上走
        local sk = math.clamp((st.spd - d.vMax * 0.25) / math.max(d.vMax * 0.9, 1), 0, 1.2)
        local gk = math.clamp(((st.gLoad or 1) - 3) / 5, 0, 1)
        local want = st.ground and 0 or (0.05 + 0.22 * sk) * (1 + 1.6 * gk)
        st.windSnd.Volume += (want - st.windSnd.Volume) * math.min(1, dt * 4)
        st.windSnd.PlaybackSpeed = 0.5 + 0.25 * sk + 0.18 * gk
      end
      if st.buffetSnd then
        st.buffetSnd.Volume = buf * 1.4
        st.buffetSnd.PlaybackSpeed = 0.32 + buf * 0.12
      end
      local ab = buf * 0.004 * (0.6 + 0.4 * math.abs(math.noise(t * 3, 9.9)))
      local shake = CFrame.Angles(math.noise(t * 18, 1.3) * amp + math.noise(t * 34, 2.6) * ab, math.noise(t * 18, 7.1) * amp + math.noise(t * 31, 5.3) * ab,
        math.noise(t * 29, 3.7) * ab * 0.6)
      if (st.flK or 0) > 0.5 then shake = CFrame.new() end   -- 自由视角：画面不跟着机身抖
      cam.CFrame = CFrame.lookAt(camPos, pos + fwd * 300, upC) * shake
    elseif d.kind == "jet" then
      local camPos = (st.cf * CF(0, d.H * 0.5 + 3, math.max(d.L, d.W * 0.7) * 0.65 + 7)).Position   -- 手机 / 坐后面的：也近一点
      cam.CFrame = cam.CFrame:Lerp(CFrame.lookAt(camPos, (st.cf * CF(0, 4, -300)).Position), math.min(1, dt * 8))
    else
      -- 直升机：弹簧臂（VehCam.lua，用户 11-20：照 UE5 的水平升级）——跟随有惯性（加速、急停、拉起有推拉），跟着机身坡度歪两成，
      --   旋翼的细震（越使劲越抖）；臂碰到山坡、房子平滑缩近
      local dirCam = CFrame.Angles(0, st.camYaw, 0) * CFrame.Angles(st.camPitch, 0, 0)
      local load = math.clamp(st.tq or math.abs(st.c.col or 0), 0, 1.1)
      -- 涡环（HeliPhys：拉力一抖一抖）：机身跟着抖，再加一层低沉的嗡嗡声
      local vrs = (st.ground and 0) or (st.vrs or 0)
      if st.buffetSnd then
        st.buffetSnd.Volume = vrs * 1.1
        st.buffetSnd.PlaybackSpeed = 0.3 + vrs * 0.1
      end
      local camCF, camShake, fov = G.vehCam({ key = "heli", pivot = pos + V(0, d.H * 0.45, 0), dir = dirCam, dist = d.L * 0.62 + 7, up = 0, vel = st.vel, dt = dt,
        rough = 0.45 + 0.6 * load + 1.4 * vrs, speedK = math.clamp(0.35 + st.vel.Magnitude / math.max(d.vMax, 1) * 0.65, 0, 1.2), up3 = st.cf.UpVector, params = heliCamParams,
        fov0 = G.fov3Air or G.fov3 or 70, fovK = 3, pushK = 0.03, maxPush = 3, follow = 8, maxLag = 3 })   -- 设置：空战第三人称视野
      cam.CFrame = G.noShake and camCF or (camCF * camShake)   -- 设置里能关镜头晃动
    end
    -- 视野：固定翼越快越宽；光电吊舱 / 无人机前视按倍率收（另一会话：开火时镜头抖、视野收一点，打中时再猛跳一下）
    local fovT = (d.kind == "jet") and math.clamp(70 + st.spd / d.vMax * 10, 70, 82) or 70
    if (st.uav and st.dcam == "nose") or st.eo then fovT = 70 / st.zoomS end
    if st.bsight and st.bsFov then fovT = st.bsFov end
    st.fov = st.fov or cam.FieldOfView
    st.fov += (fovT - st.fov) * math.min(1, dt * ((st.uav and 10) or 4))
    -- 开火、打中都不再晃镜头、收视场角（用户 11-27「机炮开打的时候屏幕不要往前拉 就正常就行 也别搞后坐力」）
    cam.FieldOfView = st.fov
    if mslHold then cam.CFrame, cam.FieldOfView = mslHold[1], mslHold[2] end   -- 跟踪导弹：镜头还给 MslCam
    -- 瞄准点：镜头中间（固定翼：鼠标瞄准方向）打出去碰到的地方（穿过交战区四周看不见的墙：PD.bounds）
    local ex = { G.viewFolder }
    if me.Character then table.insert(ex, me.Character) end
    table.insert(ex, st.em)
    local bf = PD.bounds()
    if bf then table.insert(ex, bf) end
    aimParams.FilterDescendantsInstances = ex
    local adir = lookDir()
    local o = (d.kind == "jet" and not st.eo) and pos or cam.CFrame.Position
    -- 光电吊舱、前视光电看得远（八公里多）；挂着激光弹 / 自己的激光弹在飞（12-06：照射点跟着准心）也打这么远——地狱火打八公里，九千格（三公里多）外准心打不到地、照不上
    local far = (st.eo or st.uav or PD.hasLaser()) and 24000 or 9000
    local res = G.rayFar(o + adir * (d.L * 0.6), adir * far, aimParams)   -- 光电吊舱看八公里外：远处没加载的地形按高度算（Stream.lua）
    st.aimPt = res and res.Position or (o + adir * far)
    st.aimHit = res ~= nil
    if d.kind == "jet" and st.pilot and not st.uav and not st.eo and not st.crashed then
      if WT_GUNS then   -- 战雷：机炮顺着机头打，只画敌机的提前量圈（st.lead；keep 用 st.stick 那一套，这里存在 st.lead）
        local keep0 = st.stick
        st.stick = st.leadKeep
        st.lead = gunStick(true)
        st.leadKeep, st.stick = st.lead, nil
        if keep0 then st.stickV = nil end
      else   -- MWT（11-21）：机炮黏住目标，瞄准点换成目标的提前量（发给服务器）
        st.stick = gunStick()
        if st.stick then st.aimPt = st.stick.lead end
      end
    else
      st.stick, st.lead, st.leadKeep = nil, nil, nil
    end
    do   -- 瞄准点打在哪个实体上（吊舱页面的 POINT 跟踪框）
      local hm = res and res.Instance and res.Instance:FindFirstAncestorOfClass("Model")
      st.aimEnt = (hm and hm ~= st.em and hm:GetAttribute("EntId") ~= nil) and hm or nil
    end
    -- 吊舱瞄准（上面 podLock 那段的说明）：挪鼠标 / 刚开吊舱 → 瞄准点定在十字对着的地面；锁着车 → 跟着车走；
    --   每 0.1 秒查一次转角、遮挡、距离；激光（选着激光弹 / 自己的激光弹在飞）把照射点报给服务器
    -- 12-06 夜（战雷）：只有稳定着、在挪稳定点的时候才把它定到十字对着的新地面点（没稳定就没有稳定点，吊舱跟着机体走）；挪到天上去了：放开稳定
    if st.eo and st.tgp and st.tgpSlew then
      if st.aimHit then
        st.tgp.p = st.aimPt
      else
        PD.relFrom(cam.CFrame.LookVector)
        st.tgp = nil
      end
    end
    st.tgpSlew = false
    local tg = st.tgp
    if tg and tg.em then
      local root = tg.em.Parent and not tg.em:GetAttribute("Wreck") and tg.em:FindFirstChild("Root")
      if root then
        local rp = root.Position
        tg.rootP = rp
        if tg.inert then
          -- 跟丢了（被挡住 / 转不过去）：按丢之前的速度往前推（战雷：目标丢了、跟踪按惯性继续）
          tg.p = tg.inP + tg.inV * (tg.maskT or 0)
        else
          if tg.lastP and dt > 0 then
            local v1 = (rp - tg.lastP) / dt
            tg.v = tg.v and tg.v:Lerp(v1, math.min(1, dt * 4)) or v1
          end
          tg.lastP = rp
          tg.p = rp
        end
      else
        PD.area(tg)   -- 车没了：定在最后看到的位置
      end
    end
    st.tgpChk = (st.tgpChk or 0) - dt
    local chk = st.tgpChk <= 0
    if chk then st.tgpChk = 0.1 end
    if tg and chk then
      local eye = PD.eye()
      local to = tg.p - eye
      local okG = to.Magnitude > 1 and (PD.limit(to.Unit))
      local seeP = (tg.em and tg.rootP) or tg.p   -- 跟着车：看的是车本身（按惯性推的那一点看得见不算重新看到）
      tg.mask = ((to.Magnitude > PD.R) and "range") or ((not okG) and "gimbal") or ((not PD.sees(eye, seeP, tg.em)) and "los") or nil
    end
    if tg then
      if tg.mask and tg.em then
        if not tg.inert then tg.inert, tg.inP, tg.inV, tg.maskT = true, tg.p, tg.v or V(), 0 end
        tg.maskT = (tg.maskT or 0) + dt
        if tg.maskT > 3 then   -- 按惯性推了 3 秒还没重新看到（估）：跟踪丢了，稳定在推到的那一点
          PD.area(tg)
          tg.inert = nil
          if G.toast then G.toast(T("eo.lost"), "info") end
        end
      else
        tg.inert = nil   -- 又看见了：接着跟
        tg.maskT = 0
      end
      -- 战雷：吊舱稳定的那一点就是兴趣点（第三人称的兴趣点标记、投弹计算跟着它）。兴趣点被别处改了（大地图上点的、
      --   直接设的）：稳定点跟过去（地面点）；被取消了：稳定一起取消
      if st.pilot then
        if st.poiLast ~= nil and st.poi ~= st.poiLast then
          if st.poi == nil then
            st.tgp = nil
          else
            tg.p, tg.em, tg.id, tg.inert, tg.viewP = st.poi, nil, nil, nil, nil
          end
        end
        if st.tgp then st.poi = tg.p end
        st.poiLast = st.poi
      end
    else
      st.poiLast = nil
    end
    if chk then
      -- 半自动指令弹的瞄准线：自己的指令弹在飞（或者刚发射、弹还没传回来）——把瞄准点报给服务器（Air.lua sight）
      if st.pilot and not st.crashed and (os.clock() < (st.sightUntil or 0) or PD.cmdFlying()) then
        local sp2, sid2 = PD.spot(true)
        if sp2 then G.R.Drive:FireServer({ op = "sight", p = sp2, id = sid2 }) end
      end
      -- 激光照射器（PD.laserSet 上面的说明）：开着才照；照着哪见 PD.spot
      local spot, sid = nil, nil
      if st.pilot and not st.crashed and st.laserOn then spot, sid = PD.spot(PD.beamNow()) end
      PD.laseSend(spot, sid)
      if st.laserOn and st.laserAuto then   -- 发射时自动打开的：自己的激光弹都没了 1.5 秒以后关掉，自动定的瞄准点一起取消
        if PD.laserFlying() then
          st.laserIdleT, st.laserSeen = nil, true
        else
          st.laserIdleT = st.laserIdleT or (os.clock() + (st.laserSeen and 1.5 or 4))   -- 刚发射、弹还没传到本机：多等一会
          if os.clock() >= st.laserIdleT then
            PD.laserSet(false, false, true)
            st.laserSeen = nil
            if st.tgp and st.tgp.auto and not st.eo then st.tgp = nil end
          end
        end
      elseif not st.laserOn then
        st.laserSeen = nil
      end
      if st.laserOn and not PD.hasLaser() then PD.laserSet(false, false, true) end   -- 激光弹打光了：照射器用不上
    end
    -- 机头炮塔：跟着瞄准点转（鼠标瞄）
    local gid, gw = gunW()
    local wid, w = storeW()
    if d.gunPos and gw and gw.turret then
      local vw = G.views and G.views[st.em]
      local gpiv = (vw and vw.M and vw.M.gunPiv) or d.gunPos   -- 原模型拆出了机炮：按它的耳轴算
      local lim = d.gunTur or GUN_TUR0
      local o = st.cf:PointToWorldSpace(gpiv)
      -- 火控（12-03 用户「操控机枪很鸡肋」「我需要完美还原」）：炮弹照真弹道飞（初速、空气阻力、重力，AirDefs 的 mv / kd），弹道计算机替你抬炮口——
      --   准心指哪、弹落哪（战雷带「弹道计算机」的直升机也是这样；真机是火控按激光测的距离解算）。
      --   跟踪着的目标（吊舱锁着的车 / 导引头锁着的）在准心 3° 以内：炮随动到它身上，按它的速度打提前量（真机的目标状态估计）。
      --   解算每帧做（纯算术，便宜）；弹着点预测要打射线，每秒 30 次
      local tn = os.clock()
      local sol = st.gunSol
      local fresh = st.gunFc == nil or tn - (st.gunFcT or 0) >= 1 / 30
      do
        local tgtP, tgtV, slave = st.aimPt, nil, nil
        local tem = (st.tgp and st.tgp.em) or (st.lock and st.lock.em) or nil
        local troot = tem and tem.Parent and not tem:GetAttribute("Wreck") and tem:FindFirstChild("Root")
        if troot then
          local tp = troot.Position
          local to = tp - cam.CFrame.Position
          if to.Magnitude > 1 and lookDir():Dot(to.Unit) > GUN_SLAVE_COS then
            local rec = st.gunTv
            if not rec or rec.em ~= tem then
              rec = { em = tem }
              st.gunTv = rec
            end
            tgtV = G.velTrack and G.velTrack(rec, tp, tn, 1500) or nil
            tgtP, slave = tp, tem
          end
        end
        local dirW, tof
        if gw.real then dirW, tof = AD.gunSolve(o, st.vel or V(), tgtP, tgtV, gw, AD.G_REAL)
        else dirW = (tgtP - o).Magnitude > 1 and (tgtP - o).Unit or st.cf.LookVector end
        local l = st.cf:VectorToObjectSpace(dirW)
        sol = { t = tn, tyR = deg(math.atan2(l.X, -l.Z)), gpR = deg(math.atan2(l.Y, math.sqrt(l.X * l.X + l.Z * l.Z))), tof = tof, slave = slave, real = gw.real == true }
        st.gunSol = sol
      end
      local tyT, gpT = clamp(sol.tyR, lim[1], lim[2]), clamp(sol.gpR, lim[3], lim[4])
      -- 机炮随动（12-03 用户「给直升机加一个鼠标环 机枪随动」）：炮塔按自己的转速追过去，不是一下子就对上——
      --   方位 / 俯仰每秒多少度按这一型炮塔（gunTur 第 5、6 项，不写 90 / 60）；转动范围也按这一型（AH-64 左右 86°、卡-52 只有往右 9°……）；
      --   服务器按炮塔真朝着哪儿打（Air.lua gunDir 认 Ty / Gp）
      st.ty = approach(st.ty or tyT, tyT, dt * (lim[5] or gw.trav or 90))
      st.gp = approach(st.gp or gpT, gpT, dt * (lim[6] or gw.elevV or 60))
      local gdir
      do
        local ty, gp = rad(st.ty), rad(st.gp)
        gdir = st.cf:VectorToWorldSpace(Vector3.new(math.sin(ty) * math.cos(gp), math.sin(gp), -math.cos(ty) * math.cos(gp)))
      end
      st.gunDirW = gdir   -- 炮口的世界朝向：随状态报给服务器（机身在转时比「机身姿态 + 炮塔角度」准）
      if fresh then
        st.gunFcT = tn
        local imp, itof, landed = gunImpact(o, gdir, gw)
        -- lim：炮塔转到头了（准心在它够不着的地方）；ready：炮口已经对上解算出来的方向（差不到 0.6°）、目标在有效射程里
        local off = math.max(math.abs(st.ty - sol.tyR), math.abs(st.gp - sol.gpR))
        st.gunFc = { imp = imp, tof = itof, landed = landed, rng = (imp - o).Magnitude, lim = (tyT ~= sol.tyR) or (gpT ~= sol.gpR), slave = sol.slave,
          ready = off < 0.6 and (sol.tof ~= nil or not sol.real), far = sol.real and sol.tof == nil, turret = true }
      end
      st.gunAt = st.gunFc.imp
    elseif d.gunPos and gw and gw.real and not gw.door then
      -- 固定朝前的炮（MH-60L 的 M230、OH-58D 的 M296 机枪吊舱）：顺着机头打——连续计算弹着点（CCIP）：准星画在弹真落下去的地方
      local tn = os.clock()
      if not st.gunFc or tn - (st.gunFcT or 0) >= 1 / 30 then
        st.gunFcT = tn
        local o = st.cf:PointToWorldSpace(d.gunPos)
        local imp, itof, landed = gunImpact(o, st.cf.LookVector, gw)
        st.gunFc = { imp = imp, tof = itof, landed = landed, rng = (imp - o).Magnitude, ready = landed, far = not landed, turret = false }
      end
      st.gunAt = st.gunFc.imp
    else
      st.gunAt, st.gunFc, st.gunSol = nil, nil, nil
    end
    if not (d.gunPos and gw and gw.turret) then st.gunDirW = nil end
    -- 固定翼机炮的落点（12-05 晚「所有准心」）：战雷带弹道计算机的飞机，机头对着 2.6 公里内的地面时机炮准星挪到炮弹的落点上、
    --   多出一组斜杠（WtFlight 画）。一秒算 20 次
    if d.kind == "jet" and gw and st.pilot and not st.ground and not st.uav then
      local tn2 = os.clock()
      if tn2 - (st.gunCcT or 0) >= 1 / 20 then
        st.gunCcT = tn2
        local look = st.cf.LookVector
        local o = st.cf.Position + look * 4
        local imp, _, landed = gunImpact(o, look, gw)
        st.gunCc = (landed and (imp - o).Magnitude <= 2600 * AD.M) and imp or nil
      end
    else
      st.gunCc = nil
    end
    -- 火箭弹：连续计算弹着点（战雷带弹道计算机的飞机 / 直升机选着火箭弹时的命中点标记；真机 AH-64 的火箭也由火控解算）——火箭顺着机头打，
    --   照服务器的飞法（Air.lua guideRocket = AirDefs.rocketStep：发动机加速、阻力、全重力）积分到落地；平显在落点画火箭准星（工字）、写多远。
    --   12-05（用户「准心和火箭弹」）：原来只有直升机有、按匀速 + 四分之一重力算；现在固定翼也有，按新弹道算
    if st.pilot and w and w.kind == "rkt" and not st.ground then
      local tn = os.clock()
      if not st.rktFc or tn - (st.rktFcT or 0) >= 1 / 30 then
        st.rktFcT = tn
        local fwd = st.cf.LookVector
        local o = st.cf.Position + fwd * 3
        local rk = w.rk
        local imp, itof, landed
        if rk then
          imp, itof, landed = shotImpact(o, (st.vel or V()) + fwd * (rk.v0 * AD.M), rk.life, nil, AD.GRAV, rk)
        else
          imp, itof, landed = shotImpact(o, (st.vel or V()) + fwd * w.speed, w.range / w.speed + 1, nil, AD.GRAV * 0.25)
        end
        st.rktFc = { imp = imp, tof = itof, landed = landed, rng = (imp - o).Magnitude }
      end
    else
      st.rktFc = nil
    end
    st.c.ty, st.c.gp = st.ty, st.gp
    -- 弹舱门（12-08 用户「挂导弹要能影响隐身 你把rcs做的细节一点」：开着门的弹舱是个大空腔，RCS 大好几个数量级——Rcs.lua）：
    --   原来选中弹舱里的弹，门就一直开着；改成照真机：主弹舱按了发射才开门，门开到位放弹（PD.fireBay），放完 PD.BAY_HOLD 秒关上；
    --   侧弹舱（红外弹）导引头开着（要看得见目标）或者按了发射才把弹伸 / 转出去，导引头关了收回来；
    --   对地的弹（炸弹、空地弹）在攻击航路上——开着轰炸瞄准、标了自动投弹的目标点、吊舱锁着目标：主弹舱提前开着
    local bm, bs = false, false
    if wid then bm, bs = bayOf(wid) end
    do
      local tnB = os.clock()
      local rq = st.bayReq
      if rq and (rq.wid ~= wid or tnB - rq.t > 3 or not st.pilot) then st.bayReq, rq = nil, nil end   -- 换了弹 / 等太久作废
      local hold = tnB < (st.bayHoldT or 0)
      local agM = w ~= nil and (w.kind == "bomb" or w.kind == "agm")   -- 对地的：在攻击航路上（开着轰炸瞄准 / 标了投弹点 / 吊舱锁着目标）门先开着
      -- bayLate（F-117A，12-19）：真机是按了投弹许可、计算机到投放点才开门，弹一离舱门就关（门开着雷达上就是一架普通战斗机）——
      --   攻击航路上不提前开：按了投放（rq）才开；标了自动投弹点的，到点前 0.9 秒开（门 0.36 秒开到位，赶得上那一下）
      local wantM = bm and (rq ~= nil or hold or (agM and (st.bsight == true or st.poiCcrp == true or st.tgp ~= nil)
        and (not d.bayLate or (st.ccrp ~= nil and st.ccrpArm == true and st.ccrp.ttr < 0.9))))
      local wantS = bs and (rq ~= nil or hold or (irAam(w) and PD.seekState(w) ~= "off"))
      st.bay = approach(st.bay, wantM and 1 or 0, dt * 2.5)
      st.bayS = approach(st.bayS, wantS and 1 or 0, dt * (d.sideArm and 0.9 or 2.5))   -- 歼-20 侧弹舱：开门、转出、关门三段，一秒多一点
      st.c.bay, st.c.bayS = st.bay, st.bayS
      st.c.chute = approach(st.c.chute or 0, (st.chuteOn and st.ground) and 1 or 0, dt * 2.2)   -- 减速伞（下面地面滑跑那段定放不放）：半秒放出去张满
      -- 等门的那一发：门开到位就放
      if rq and PD.bayReady(rq.wid) then
        st.bayReq = nil
        local rw = AD.W[rq.wid]
        if rw and fireStore(rq.wid, rw, rq.aim) then st.bayHoldT = os.clock() + PD.BAY_HOLD end
      end
    end
    -- 开火：鼠标左键 机炮按住连发（扳机发给服务器）；F 挂的弹一下一发（火箭按住连发）。没有炮的飞机左键也发挂的弹
    --   手机：开火键按选中的那种（选的是炮就打炮）
    if st.pilot then
      local _, cw = curW()
      local touchGun = touch and touch.fire and cw and cw.kind == "gun"
      local gunOn = gid ~= nil and ((st.firing and not G.mobile) or touchGun or false)
      if gid then setTrig(gunOn) end
      local fireS = st.missile or (st.firing and not gid) or (touch and touch.fire and not touchGun)
      if w and w.nuke then   -- 核导弹（惊雷-1）：要按住 1.2 秒才发（免得手滑）；HUD 中间一条解锁进度（客户端 Nuke.lua）
        local HOLD = 1.2
        if fireS and left(wid) > 0 and not st.fireLatch then
          st.nukeHold = (st.nukeHold or 0) + dt
          if st.nukeHold >= HOLD then
            fireStore(wid, w)
            st.fireLatch, st.nukeHold = true, 0
          end
        elseif not fireS then
          st.nukeHold, st.fireLatch = 0, false
        end
        if G.nukeArmUI then G.nukeArmUI(left(wid) > 0, (st.nukeHold or 0) / HOLD) end
      elseif w and fireS then
        if G.nukeArmUI then G.nukeArmUI(false) end
        if w.kind == "rkt" or w.kind == "bomb" or not st.fireLatch then PD.fireBay(wid, w) end   -- 火箭、炸弹按住连着放；弹舱里的先开门
        st.fireLatch = true
      else
        if G.nukeArmUI then G.nukeArmUI(false) end
        st.fireLatch = false
      end
    end
    -- 战雷的 CCRP（选着炸弹按中键标的目标点）：落点顺着航迹走到目标点就自动投（按投弹数量；齐投让一串的中间落在目标上）；
    --   航向偏得多（落点从目标旁边超过七成杀伤半径走过）这一趟不投，掉头再来。在地上、瞄准镜外面也照样算（屏幕上的箭头在 Bombsight.lua）
    st.ccrp = nil
    if st.bsight and (st.ground or st.crashed or not st.pilot) then setBS(false) end
    -- 12-06 夜：兴趣点也可能只是吊舱稳定的那一点（战雷：自动投弹是单独开的）——只有自己标的目标点（中键 / Alt + 中键 / 大地图）才按它自动投
    if st.poi and st.poiCcrp and st.pilot and d.kind == "jet" and not st.ground and not st.crashed then
      local bw, bww = bombW()
      if bw then
        local imp, tf
        if st.bsight and st.bsImp then imp, tf = st.bsImp, st.bsTf else imp, tf = bombNow() end
        local hv = V(st.vel.X, 0, st.vel.Z)
        local gs = hv.Magnitude
        if gs > 10 then
          local dir = hv / gs
          local rel = V(st.poi.X - imp.X, 0, st.poi.Z - imp.Z)
          local along = rel:Dot(dir)
          local crossM = (rel - dir * along).Magnitude
          -- 要转多少度：航迹穿过目标点落点才走得到——从飞机正下方看目标点的方向和航迹差的角（正的往右转）
          local to = V(st.poi.X - pos.X, 0, st.poi.Z - pos.Z)
          local dev = 0
          if to.Magnitude > 1 then
            local tu = to.Unit
            dev = -deg(math.atan2(dir:Cross(tu).Y, dir:Dot(tu)))
          end
          local nb = (bombSeries == 0) and left(bw) or math.min(bombSeries, left(bw))
          local lead = (bombSeries == 0) and (nb - 1) * 0.5 * SERIES_GAP * gs or 0
          local ttr = (along - lead) / gs
          local ok = crossM <= math.max(14, (bww.splash or 24) * 0.7)
          if ttr > 0.3 then st.ccrpArm = true end
          if st.ccrpArm and ttr <= 0 then
            if not ok or ttr < -0.6 then
              st.ccrpArm = false   -- 偏了 / 投不出去（上一串还没投完）：这一趟算了
            elseif PD.fireBay(bw, bww, st.poi) then   -- 制导炸弹照目标点的坐标飞（像杰达姆）；弹舱里的门在航路上已经开着
              st.ccrpArm = false
              st.ccrpRelT = os.clock()
            end
          end
          st.ccrp = { ttr = ttr, dev = dev, ok = ok, cross = crossM, tf = tf, passed = ttr < 0 and not st.ccrpArm }
        end
      end
    end
    -- 锁定：选中的弹要锁的话，目标在视场里待够锁定时间
    if st.pilot and w and (w.kind == "aam" or w.kind == "agm" or (w.kind == "bomb" and w.guided)) then
      local rdl = st.rdLock   -- 雷达的单目标跟踪（Radar.lua）：跟选的什么弹无关
      -- 红外空空弹：导引头开着、冷却完了才看得见东西（PD.seekState）
      local irOn = not irAam(w) or (PD.seekState(w) == "on" and os.clock() >= (st.seekBlindT or 0))
      if not irOn then st.lock, st.lockT = nil, 0 end
      if radarManual(w) then
        -- 雷达弹锁的就是雷达跟踪着的：STT，或者 TWS 里指定的航迹（不用 STT：对方告警器不报锁定，Radar.lua 每次航迹更新报一次数据链）
        local want = (rdl and rdl.em) or (G.radarTwsSel and G.radarTwsSel(st)) or nil
        if st.lock and st.lock.em ~= want then st.lock, st.lockT = nil, 0 end
        if st.lock then st.lock.tws = rdl == nil end   -- 指定航迹上又按了 Y（进了 STT）/ STT 丢了还在航迹里：同一架，换个跟法
        if not st.lock and want then
          local c = candOf(w, want)
          if c and inTrack(w, c) then
            c.tws = rdl == nil
            st.lock, st.lockT = c, 0
          end
        end
      elseif irOn and rdl and not rdl.mem and w.kind == "aam" and w.seeker == "ir" and not w.caged and not (st.lock and st.lock.em == rdl.em) then
        -- 红外弹的导引头跟着雷达指：雷达锁着的在导引头视场里就先咬它（不按离机头最近的挑）
        local c = candOf(w, rdl.em)
        if c and inCone(w, c) then
          c.slaved = true
          st.lock, st.lockT = c, 0
        end
      end
      -- 吊舱锁着车（POINT）：空地弹、制导炸弹的锁就是它（电视 / 红外成像弹的导引头、指令弹的瞄准具从吊舱接过来）
      local ptg = st.tgp and st.tgp.em
      if ptg and w.kind ~= "aam" and not (st.lock and st.lock.em == ptg) then
        local c = candOf(w, ptg)
        if c and inCone(w, c) then st.lock, st.lockT = c, 0 end
      end
      if st.lock and (not st.lock.em.Parent or st.lock.em:GetAttribute("Wreck")) then st.lock = nil end
      if st.lock and st.lock.sun then   -- 咬着太阳：假目标跟着自己挪（太阳在无穷远）；太阳落山 / 换了不是红外的弹就没了
        local sd = irAam(w) and G.sunDirNow and G.sunDirNow() or nil
        if sd and sd.Y > 0.03 then G.flySunEm(pos + sd * 60000) else st.lock, st.lockT = nil, 0 end
      end
      if st.lock then
        local root = st.lock.em:FindFirstChild("Root")
        if root then
          local to = root.CFrame.Position - pos
          local d0 = st.lock.dist
          st.lock.dir, st.lock.dist, st.lock.pos = to.Unit, to.Magnitude, root.CFrame.Position
          if d0 and dt > 0 then   -- 接近速度（米 / 秒，近了为正）：战雷式锁定框右边写的那个，平滑一下
            local vc = (d0 - st.lock.dist) / dt / AD.M
            st.lock.vc = st.lock.vc and (st.lock.vc + (vc - st.lock.vc) * math.min(1, dt * 3)) or vc
          end
          -- 雷达弹（战雷）：雷达得一直跟着它——STT 这一帧看得见（它侧着飞把你放在 3 / 9 点置零、钻进地杂波、出了万向架时 Radar.lua 先按记忆外推，
          --   这时进度不涨、不能发射；记忆外推 RD.MEM 秒还没找回来 Radar.lua 丢锁、提示，上面 want 没了这里跟着丢）；TWS 的航迹还在（没过期）
          local rOk, rWhy = true, nil
          if radarManual(w) then
            if st.lock.tws then
              rOk = G.radarTrackOf ~= nil and G.radarTrackOf(st, st.lock.em) ~= nil
              rWhy = (not rOk) and "track" or nil
            else
              rOk = rdl ~= nil and rdl.em == st.lock.em and not rdl.mem
              rWhy = (rdl and rdl.why) or "track"
            end
          end
          st.lock.radarWhy = (not rOk) and rWhy or nil
          -- 在离轴角里：锁定进度往上走；出了离轴角、还在跟踪范围里：锁留着（菱形变黄、不能发射，进度不涨），偏出去 4 秒才丢
          local inside = inCone(w, st.lock) and rOk
          local irDrop = false
          if irAam(w) then
            local lockedNow = st.lockT >= (w.lockTime or 1)
            if w.caged then   -- 旧式：导引头不离轴，目标一直得在机头前的小圈里（太阳：在它那个角度里）
              inside = st.cf.LookVector:Dot(st.lock.dir) > (st.lock.sun or math.cos(seekR(w)))
              irDrop = not inside and lockedNow
            elseif not lockedNow then   -- 还没锁上：目标得在导引头的小圈里（导引头还没跟着它转）
              local ax = seekAxis(w)
              inside = inside and ax:Dot(st.lock.dir) > (st.lock.sun or math.cos(seekR(w)))
            end
            if not inside and not lockedNow then irDrop = true end   -- 截获的时候出了小圈：重新找（下面 pickTarget）
          end
          -- 多远还咬得住：红外空空弹按它现在的方位 / 加力（它掉头迎着你、收了加力，信号弱了就丢）
          local keepR = w.range or 3200
          if irAam(w) and w.lockR then keepR = G.flyIrRange(w, st.lock.em, root, st.lock.dir) end
          if irDrop then
            st.lock, st.lockT = nil, 0
          elseif st.lock.dist < keepR * 1.1 and (inside or inTrack(w, st.lock)) then
            st.lock.out = not inside
            if inside then
              st.lockT += dt
              st.lock.outT = 0
            else
              st.lock.outT = (st.lock.outT or 0) + dt
              if st.lock.outT > 4 then st.lock, st.lockT = nil, 0 end
            end
          else
            st.lock, st.lockT = nil, 0
          end
        else
          st.lock = nil
        end
      end
      -- 直升机不开吊舱：按 Y 锁的是大圈（导引头视场）里离准星最近的那辆（见上面 heliManual）；
      --   12-03「所有锁定 都给我改成 大的圈锁定 小的圈跟着具体目标走」：原来准星压上去（4° 以内）出白框，现在不画框，进了大圈就锁得上
      st.agHover = nil
      if heliManual(w) and not st.eo and not st.lock then st.agHover = pickTarget(w) end
      if not st.lock then
        -- 雷达弹照战雷手动锁（R 选、Y 锁），不自动挑；直升机对地弹按 Y 锁；激光弹还在飞的时候也不自动换（不然照射点跟着跳到别的车上）
        --   激光弹不自动挑目标（12-04，照战雷：照射器照哪是自己对准的——准心 / 吊舱瞄准点 / 直升机按 Y 锁的车）
        if irOn and not radarManual(w) and not heliManual(w) and not PD.laserFlying() and not PD.laserW(w) then st.lock = pickTarget(w) end
        st.lockT = 0
      end
    else
      st.lock, st.lockT = nil, 0
      st.agHover = nil
    end
    -- 报给服务器（每秒 15 次）
    -- 热诱弹：按住 X（手机按住 X 键）每 0.3 秒放一组
    if st.pilot and (st.flareHold or (touch and touch.flare)) and os.clock() >= (st.flareNext or 0) and (st.flares or 0) > 0 then
      st.flareNext = os.clock() + 0.3
      G.R.Drive:FireServer({ op = "flare" })
      if G.airAudioEvent then G.airAudioEvent("flare") end
    end
    st.sendT -= dt
    if st.sendT <= 0 and st.pilot and not st.crashed then
      st.sendT = math.max(st.sendT + 1 / 15, 0)   -- 按平均每秒 15 次（原来每次重设，帧率低时间隔拖成两三帧）
      local c = st.c
      G.R.Drive:FireServer({ op = "state", cf = st.cf, v = st.vel, gd = st.ground, aim = st.aimPt, eo = st.eo or nil, stk = st.stick ~= nil, thr = c.thr, gear = c.gear, flap = c.flap, cp = c.pit, cr = c.rol,
        cy = c.yaw, bay = c.bay, bays = c.bayS, rpm = c.rpm, col = c.col, can = c.can, hook = c.hook, brk = c.brk, ty = c.ty, gp = c.gp, fold = c.fold, gdw = st.gunDirW,
        chute = c.chute })
    end
    -- 平显
    local em = st.em
    local hp, mx = em:GetAttribute("Hp") or 1, em:GetAttribute("MaxHp") or 1
    hpBar.Size = UDim2.fromScale(clamp(hp / mx, 0, 1), 1)
    hpBar.BackgroundColor3 = ui.hpColor(hp / mx)
    local tk = em:GetAttribute("TreeKey")   -- 科技树出的飞机写科技树里的名字
    aName.Text = (tk and T("tree." .. tk) or T("veh." .. d.id)) .. (st.pilot and "" or ("   " .. T("air.passenger")))
    local kmh = math.floor(st.vel.Magnitude / AD.M * 3.6 + 0.5)
    local agl = math.floor((pos.Y - ground(pos.X, pos.Z) - d.gearH) / AD.M + 0.5)
    st.aglM, st.kmh = agl, kmh   -- 离地高度（米）、速度（km/h）：Coach.lua 看要不要提示放起落架
    aInfo.Text = T("ui.speed", kmh) .. "    " .. T("air.alt", math.max(0, agl)) .. "    " .. T("air.flares", st.flares) .. "    " .. T("air.fuelP", math.floor((st.fuel + st.fuelX) * 100 + 0.5))
      .. ((d.kind == "jet") and ("    " .. T("air.gearState." .. ((st.gearWant > 0.5) and "down" or "up"))) or "")
    if wid then
      aWpn.Text = "F  [" .. st.wi .. "/" .. #st.wl .. "] " .. T("aw." .. wid) .. "  ×" .. left(wid) .. (gid and ("    " .. T("air.mouseGun", T("aw." .. gid), left(gid))) or "")
    elseif gid then
      aWpn.Text = T("air.mouseGun", T("aw." .. gid), left(gid))
    else
      aWpn.Text = T("air.noWeapon")
    end
    st.help = st.pilot and (st.uav and "air.helpUav" or ((d.kind == "jet") and (mouseAim and "air.helpJet" or "air.helpJetKb") or "air.helpHeli")) or "air.helpPass"
    -- 开飞机的界面（AirHud.lua，照 MWT 的截图）要的数：这一帧算出来的塞进 info，最后交给 G.airHudStep
    local info = { d = d, pilot = st.pilot == true, hp = hp, mx = mx, kmh = kmh, agl = agl }
    if st.pilot then
      spdText.Text = string.format("%d", kmh)
      altText.Text = string.format("%d", math.max(0, agl))
      thrText.Text = (d.kind == "jet") and ((st.thr > 100) and T("air.ab") or (string.format("%d%%", math.floor(st.thr + 0.5)) .. (st.apc and ("  " .. T("air.apc")) or ""))) or string.format("RPM %d%%", math.floor(st.rpm))
      vsText.Text = string.format("%+d", math.floor(st.vel.Y / AD.M + 0.5))
      -- 油量：内油 %（+ 副油箱 %）、照现在的油门还能飞几分几秒；少于两成半变黄、一成变红
      local tot = st.fuel + st.fuelX
      local rate = AD.burn(d, (d.kind == "heli") and 100 or st.thr, (d.kind == "heli") and (st.tq or st.c.col or 0) or (st.c.col or 0), (d.kind == "heli") and st.rpm or st.thr,
        st.vel.Magnitude / math.max(d.vMax, 1), st.ground)   -- 直升机：耗油跟着发动机扭矩（功率）走
      local secs = (rate > 0) and tot / rate or math.huge
      local left2 = (secs < 5999) and string.format("%d:%02d", math.floor(secs / 60), math.floor(secs % 60)) or "--:--"
      fuelText.Text = T("air.fuel", math.floor(st.fuel * 100 + 0.5)) .. ((st.fuelX > 0) and string.format(" +%d", math.floor(st.fuelX * 100 + 0.5)) or "") .. "  " .. left2
      fuelText.TextColor3 = (tot < 0.1) and RGB(255, 90, 80) or ((tot < 0.25) and RGB(255, 200, 90) or HUD)
      info.fuel = T("air.fuelLeft", math.floor(tot * 100 + 0.5), left2)
      info.fuelT = left2   -- 战雷式左上参数表（WtFlight.lua）：燃油量写还能飞几分几秒
      info.fuelCol = (tot < 0.1) and RGB(255, 90, 80) or ((tot < 0.25) and RGB(255, 200, 90) or nil)
      info.thr = thrText.Text
      info.vs = T("air.vs", vsText.Text)
      info.gear = (d.kind == "jet" and st.gearWant > 0.5) and T("air.gearState.down") or nil
      if d.kind == "jet" and st.ovr then info.gear = (info.gear and (info.gear .. "    ") or "") .. T("air.ovrTag") end
      local bp, bon = project(pos + st.cf.LookVector * 400)
      bore.Position, bore.Visible = bp, bon and not st.eo and not G.wtFlightOn   -- 战雷式界面（WtFlight.lua）有自己的机头 ⊕
      G.try_(dcsHud, pos, kmh)
      -- 命中标记标在炮口指的地方（固定的航炮顺着机头打；机头炮塔跟着瞄准圈），打中时这个准星放大一下、变红（另一会话）
      G.hitMarkerAt = gw and (gw.turret and (G.mobile and UDim2.fromScale(0.5, 0.5) or aimRing.Position) or bp) or nil
      if d.kind == "heli" and st.gunFc and st.gunFc.imp then   -- 直升机：机炮准星在弹着点上（上面火控那段）
        local hp2, hon = project(st.gunFc.imp)
        if hon then G.hitMarkerAt = hp2 end
      end
      local hk = math.min(1, st.hitKick or 0)
      bore.TextSize = 34 + 14 * hk
      bore.TextColor3 = Color3.new(1, 1 - 0.7 * hk, 1 - 0.75 * hk)
      info.hk, info.cf = hk, st.cf
      -- 大圈：圈心在机头指向；大小是选中武器能锁的离轴角（导弹的导引头）/ 航炮、火箭、炸弹的瞄准圈；圈底下写武器和剩几发
      local rdeg = (not w and 3) or (w.kind == "rkt" and 5) or (w.kind == "bomb" and 9) or (w.cone or 20)
      if d.kind == "heli" and w and w.kind == "agm" then rdeg += 20 end
      local vh = cam.ViewportSize.Y
      -- 用户：圈太小、挡视野——原来按导引头离轴角画，小的只有一两百像素、正好套在飞机和前方上；现在至少框到画面高度的八成，
      --   飞机和前方留空，离轴角大的弹（近距格斗弹）再大一点；武器名写在圈里靠下
      local px = clamp(vh / math.tan(rad(cam.FieldOfView / 2)) * math.tan(rad(math.min(rdeg, 55))), vh * 0.8, vh * 0.94)
      -- 战雷式界面（WtFlight.lua）开着时不画这个绿大圈：导弹的大圈小圈按导引头真实的离轴角画（锁定前白、锁上红）
      local wtOn = G.wtFlightOn == true
      ring.Size, ring.Position, ring.Visible = UDim2.fromOffset(px, px), bp, bon and not st.eo and not st.uav and not wtOn
      ringText.Position, ringText.Visible = bp + UDim2.fromOffset(0, px / 2 - 30), bon and not st.eo and not st.uav and not wtOn
      ringText.Text = wid and (T("aw." .. wid) .. "  ×" .. left(wid)) or (gid and (T("aw." .. gid) .. "  ×" .. left(gid))) or ""
      local lk = st.cf.LookVector
      hdgText.Text = string.format("%03d", math.floor((math.deg(math.atan2(lk.X, -lk.Z)) + 360) % 360 + 0.5) % 360)
      -- 右侧武器栏：剩几发、选中的那行亮、打光了变灰
      for _, r in ipairs(wRows) do
        local n = r.it.flare and st.flares or left(r.it.wid)
        r.cnt.Text = "×" .. n
        local sel = r.it.idx == st.wi
        r.f.BackgroundColor3, r.f.BackgroundTransparency = sel and RGB(18, 78, 36) or RGB(0, 16, 6), sel and 0.3 or 0.6
        r.s.Transparency, r.s.Thickness = sel and 0 or 0.7, sel and 2 or 1
        local col = (n <= 0) and RGB(110, 124, 130) or HUD
        r.cnt.TextColor3, r.nm.TextColor3 = col, col
      end
      -- 六边形武器键（AirHud）：每种挂载一个（按键号、剩几发、选中的亮），最后一个热诱弹；准星上方写选中的那种
      local items = {}
      for i, wid2 in ipairs(st.wl) do items[i] = { key = tostring(i), wid = wid2, w = AD.W[wid2], n = left(wid2), sel = i == st.wi } end
      items[#items + 1] = { key = "X", flare = true, n = st.flares }
      info.wl = items
      local cw, cww = curW()
      info.wid, info.w, info.cnt = cw, cww, cw and left(cw) or 0
      -- 光电画面的字：模式、倍率、目标距离、吊舱相对机头的方位 / 俯仰
      -- The pod overlay is drawn after View has posed the locked vehicle.
      if st.eo or (st.uav and st.dcam == "nose") then
        aimRing.Visible = false   -- 光电 / 前视光电：镜头就是瞄准方向，画十字线
      elseif d.kind == "jet" and not G.mobile and st.uav then   -- 无人机：小十字是机头（bore），圆圈是鼠标瞄准（飞机往圆圈那边转）
        local ap, aon = project(pos + aimRingDir() * 400)
        aimRing.Position, aimRing.Visible = ap, aon
      elseif d.kind == "jet" then
        -- 机炮黏住了目标（用户 11-21：像 MWT 那样）：准星圈画在提前量那一点上、转着；没黏住不画（瞄准就是机头标记）
        if st.stick and st.stick.lead and st.pilot then
          local ap, aon = project(st.stick.lead)
          aimRing.Position, aimRing.Visible = ap, aon
        else
          aimRing.Visible = false
        end
      else
        aimRing.Position, aimRing.Visible = UDim2.fromScale(0.5, 0.5), d.kind == "heli"
        if d.kind == "heli" and st.freeLook then   -- 自由看：准心圈画在停住的那个方向上（不在画面正中）
          local fp, fon = project(cam.CFrame.Position + aimDirNow() * 400)
          aimRing.Position, aimRing.Visible = fp, fon
        end
      end
      -- 警告
      local warn = nil
      if st.rwrT and os.clock() < st.rwrT then warn = ((os.clock() * 4) % 1 < 0.6) and T("air.missile") or ""
      elseif st.rwrLockT and os.clock() < st.rwrLockT then warn = ((os.clock() * 2) % 1 < 0.7) and T(st.rwrLockFull and "air.radarLock" or "air.radarTrack") or ""
      elseif st.out and not st.ground then warn = T("air.flameout")
      elseif st.oob or st.em:GetAttribute("Oob") then   -- 出作战区：服务器读的秒（Air.lua oobStep）
        local left = st.em:GetAttribute("Oob")
        warn = left and T("air.oobT", left) or T("air.oob")
      elseif d.kind == "jet" and not st.ground and st.spd < d.stall * 1.05 then warn = T("air.stall")
      -- 直升机（第七十三包，HeliPhys）：旋翼转速掉到 90% 以下（超扭矩 / 熄火没放总距：拉力跟着转速平方掉）、涡环（垂直往下降太快：往前飞出来）
      elseif d.kind == "heli" and not st.ground and (st.rpm or 100) < 90 then warn = ((os.clock() * 3) % 1 < 0.7) and T("air.lowRpm") or ""
      elseif d.kind == "heli" and not st.ground and (st.vrs or 0) > 0.35 then warn = ((os.clock() * 3) % 1 < 0.7) and T("air.vrs") or ""
      elseif os.clock() - (st.floatT or -9) < 0.6 then warn = T("air.tooFast")   -- 接地太快、贴着跑道飘：收油门
      elseif not st.ground and agl < 60 and st.vel.Y < -25 then warn = T("air.pullup")
      elseif not st.ground and st.fuel + st.fuelX < 0.12 then warn = ((os.clock() * 2) % 1 < 0.6) and T("air.bingo") or "" end   -- 油不多了：该回去了
      warnText.Text = warn or ""
      warnText.Visible = warn ~= nil
      -- 提示音、告警音（AirAudio.lua，用户 11-24：「把开飞机的各种 ui 声音做成战雷」）：导引头声、雷达弹锁定、导弹来袭、失速、拉起、油少、熄火、起落架
      if G.airAudioStep then
        local lk = st.lock
        G.airAudioStep(dt, { on = st.pilot == true and not st.crashed and not st.uav, w = w, hasTgt = lk ~= nil, lockT = st.lockT or 0,
          seek = (w ~= nil and irAam(w)) and PD.seekState(w) or nil,
          locked = lk ~= nil and w ~= nil and (st.lockT or 0) >= (w.lockTime or 1), out = lk ~= nil and lk.out == true,
          rwr = st.rwrT ~= nil and os.clock() < st.rwrT, flameout = (st.out == true or (G.wtaFlight and (G.wtaFlight(st.em) or {}).eng == 0)) and not st.ground,   -- 发动机打坏了也报熄火
          rwrLock = st.rwrLockT ~= nil and os.clock() < st.rwrLockT, rwrFull = st.rwrLockFull == true,   -- 被敌机雷达锁着（A 加的，服务器转告）
          stall = d.kind == "jet" and not st.ground and st.spd < d.stall * 1.05,
          pullup = not st.ground and agl < 60 and st.vel.Y < -25, bingo = not st.ground and st.fuel + st.fuelX < 0.12,
          gear = (d.kind == "jet") and st.gear or nil, hp = hp / math.max(mx, 1) })
      end
      -- 落地补给（用户：降落回去可以回血、补武器）：服务器 Rest 属性——1～5 停稳倒计时、10 在自己的机场还在滑、
      --   −1 补完了正在修、−2 全好了、−3 这里不是自己的机场 / 甲板
      local rest = st.ground and em:GetAttribute("Rest") or 0
      local rtx, rcol = nil, RGB(120, 230, 140)
      if type(rest) ~= "number" or rest == 0 then rtx = nil
      elseif rest > 0 and rest <= 5 then rtx = T("air.restWait", math.floor(rest))
      elseif rest == 10 then rtx = T("air.restRoll")
      elseif rest == -1 then rtx = T("air.restFix", math.floor(clamp(tonumber(em:GetAttribute("RestK")) or (hp / mx), 0, 1) * 100))   -- 服务器的补给进度（油、弹、部件、机身血里最慢的那样）
      elseif rest == -2 then rtx = T("air.restDone")
      elseif rest == -3 and math.abs(st.spd) < 30 then rtx, rcol = T("air.restNo"), RGB(255, 200, 90) end
      restText.Text, restText.TextColor3, restText.Visible = rtx or "", rcol, rtx ~= nil
      -- 降落引导：起落架放着、在天上：最近的能落的地方画个菱形，旁边写公里数；菱形按下滑道（3.5°）变色——绿正好、黄偏高、红偏低
      local site = nil
      if d.kind == "jet" and not st.ground and st.gearWant > 0.5 then
        local bd = math.huge
        for _, s2 in ipairs(landSites()) do
          local dd = (V(s2.p.X, 0, s2.p.Z) - V(pos.X, 0, pos.Z)).Magnitude
          if dd < bd then site, bd = s2, dd end
        end
        if site then
          local lp, lon = project(site.p + V(0, 1, 0))
          landMark.Position, landMark.Visible = lp, lon
          landText.Position, landText.Visible = lp + UDim2.fromOffset(0, 22), lon
          local ideal = bd * math.tan(rad(3.5))
          local dh = (pos.Y - d.gearH - site.p.Y) - ideal
          local tol = ideal * 0.35 + 18
          local col = (dh > tol) and RGB(255, 200, 90) or ((dh < -tol) and RGB(255, 90, 80) or RGB(120, 230, 140))
          landMark.TextColor3, landText.TextColor3 = col, col
          landText.Text = string.format("%.1f", bd / AD.M / 1000)
        end
      end
      if not site then landMark.Visible, landText.Visible = false, false end
      -- 直升机：准星下的那辆、还没锁——白框（WtFlight 画）
      info.hover = nil
      if st.agHover and not st.lock and st.agHover.em and st.agHover.em.Parent then
        local hr = st.agHover.em:FindFirstChild("Root")
        if hr then
          local hp, hon = project(hr.CFrame.Position)
          if hon then info.hover = hp end
        end
      end
      -- 锁定框
      if st.lock then
        local lp, lon = project(st.lock.pos)
        local locked = st.lockT >= (w.lockTime or 1)
        lockBox.Position, lockBox.Visible = lp, lon
        lockStroke.Color = locked and RGB(255, 80, 70) or HUD
        lockBox.Size = UDim2.fromOffset(44, 44)   -- 12-03「锁定框不要给我变大变小 保持那个大小」
        lockText.Position = lp + UDim2.fromOffset(0, 30)
        lockText.Visible = lon
        -- 距离：MWT 式界面写在准星左边（AirHud），这里只写锁定的状态；无人机照旧带距离
        lockText.Text = locked and (T("air.locked") .. (st.uav and string.format("  %dm", math.floor(st.lock.dist / AD.M)) or "")) or T("air.locking", math.floor(st.lockT / (w.lockTime or 1) * 100))
        lockText.TextColor3 = locked and RGB(255, 80, 70) or HUD
        info.lockDist = (not st.lock.sun) and st.lock.dist or nil
        -- 战雷式锁定（AirHud）：目标型号写在框上面，距离、接近速度写在右边；红外弹的导引头圈从机头滑到目标上
        local mdl = st.lock.em and st.lock.em:GetAttribute("Model")
        local nm = nil
        if mdl then
          for _, pre in ipairs({ "veh.", "ship.", "fort." }) do
            local tx = T(pre .. mdl)
            if tx ~= pre .. mdl then nm = tx break end
          end
          nm = nm or string.upper(mdl)
        end
        info.lock = { p = lp, on = lon, k = st.lockT / (w.lockTime or 1), locked = locked, inCone = not st.lock.out,
          name = nm, dist = (not st.lock.sun) and st.lock.dist or nil, vc = (not st.lock.sun) and st.lock.vc or nil, seeker = w.seeker or w.guide, bore = bp,
          sun = st.lock.sun ~= nil or nil, friend = st.lock.friend }
        if not st.uav then lockBox.Visible, lockText.Visible = false, false end   -- MWT 式界面：AirHud 画菱形和四个直角
      else
        lockBox.Visible, lockText.Visible = false, false
      end
      -- 空空弹的导引头圈（WtFlight 画，用户 11-28 夜「锁定圈貌似比战雷小」）：小圈画在导引头指着的地方、大小是截获圈；
      --   红外弹锁上以后（能离轴的）跟着目标转；雷达弹雷达锁着谁小圈就在谁身上（导弹还没锁上是白的，锁上了两个圈一起变红）
      --   state：search 搜索（嗡嗡低）/ acq 截获中（目标在小圈里，嗡嗡变响变尖）/ lock 锁上（尖的长音，红）
      if w and w.kind == "aam" and (w.cone or 0) > 0 and st.pilot then
        local locked2 = st.lock ~= nil and (st.lockT or 0) >= (w.lockTime or 1)
        local ax
        if w.seeker == "radar" then
          ax = st.lock and st.lock.dir or st.cf.LookVector
        elseif locked2 and not w.caged then
          ax = st.lock.dir
        else
          ax = seekAxis(w)
        end
        local sp, son = project(pos + ax * 400)
        -- 红外弹：off 关着（不画圈）/ warm 冷却中（圈常亮）/ search 能用了在找（圈闪、嗡嗡）/ lock 锁上（实心红、变调）
        local sst = (locked2 and not st.lock.out) and "lock" or (st.lock and "acq" or "search")
        if irAam(w) then
          local ss = PD.seekState(w)
          if ss ~= "on" then sst = ss end
        end
        info.seek = { p = sp, on = son, r = deg(seekR(w)), caged = w.caged == true, state = sst }
      end
      -- 锁定音（导引头嗡嗡、雷达弹嘀声）：B 的 AirAudio.lua（上面 G.airAudioStep），A 原来在这里那套 11-24 合并时去掉了（两套一起响）
      -- 雷达锁着敌机报服务器（lockOn：数据链、对方的告警）挪到了 Radar.lua：STT 跟踪着半秒一次、TWS 指定的航迹每次更新一次——跟选的什么弹无关
      -- 炸弹落点（不制导的、或者没锁上的制导炸弹）
      -- 12-05 晚（「所有准心」）：炸弹的落点照战雷的样子（官方维基截图）——地面上一个大十字（横线两百像素、两头各一个小方块，
      --   竖线一百像素、上下各一道横档）外面一圈十二个小菱形（地上的一个圆，斜着看是扁的）；深色半透明。原来是一个琥珀色的「◎」字
      pipper.Visible = false
      do
        local bm = PD.bombRet
        if w and w.kind == "bomb" and not (st.lock and st.lockT >= (w.lockTime or 1)) then
          local ip = bombNow()   -- 按服务器的炸弹物理算（跟地上的红圈、瞄准镜十字一个点）
          local gp2, gon = project(ip)
          if not bm then
            local DK, LT = RGB(46, 42, 30), RGB(232, 228, 204)
            local function bar(w2, h2, x, y, rot)
              local f = ui.frame(PD.bombRetF, UDim2.fromOffset(w2, h2), UDim2.new(0.5, x, 0.5, y), DK, 0.25, Vector2.new(0.5, 0.5))
              f.Rotation = rot or 0
              ui.stroke(f, LT, 1, 0.72)
              return f
            end
            PD.bombRetF = ui.frame(gui, UDim2.fromOffset(220, 220), UDim2.new(), RGB(0, 0, 0), 1, Vector2.new(0.5, 0.5))
            PD.bombRetF.Name = "BombRet"
            bm = { f = PD.bombRetF, dia = {}, sc = Instance.new("UIScale") }
            bm.sc.Parent = bm.f
            bar(200, 1.6, 0, 0).Name = "H"
            bar(7, 7, -100, 0).Name = "End"
            bar(7, 7, 100, 0).Name = "End"
            bm.v = bar(1.6, 100, 0, 0)
            bm.v.Name = "V"
            bm.capT, bm.capB = bar(14, 3, 0, -50), bar(18, 3, 0, 50)
            bm.capT.Name, bm.capB.Name = "Cap", "Cap"
            for i = 1, 12 do
              bm.dia[i] = bar(6, 6, 0, 0, 45)
              bm.dia[i].Name = "Diamond"
            end
            PD.bombRet = bm
          end
          bm.sc.Scale = math.clamp(cam.ViewportSize.Y / 1080, 0.75, 1.5)
          bm.f.Position, bm.f.Visible = gp2, gon
          local to = ip - cam.CFrame.Position
          local flat = (to.Magnitude > 1) and math.clamp(math.abs(to.Unit.Y), 0.12, 1) or 0.4   -- 看过去越平，地上的圆越扁
          if bm.flat ~= flat then
            bm.flat = flat
            -- 12-06（像素级对官方截图）：整个标记是铺在地上的——竖线也跟着压扁（长 = 圆的直径 × 扁率，不是固定 100 像素）；
            --   十二个菱形在圆上每 22.5° 一个、让开横竖线的四个端点（四个端点上是方块 / 横档），不是每 30° 一个
            bm.v.Size = UDim2.fromOffset(1.6, 200 * flat)
            bm.capT.Position, bm.capB.Position = UDim2.new(0.5, 0, 0.5, -100 * flat), UDim2.new(0.5, 0, 0.5, 100 * flat)
            local sz = 4 + 3 * flat   -- 斜着看菱形也扁：这里只能整个缩小一点（Roblox 画不了压扁的菱形）
            for i, f in ipairs(bm.dia) do
              local q = math.floor((i - 1) / 3)   -- 第几个象限
              local a2 = q * math.pi / 2 + ((i - 1) % 3 + 1) * math.pi / 8
              f.Position = UDim2.new(0.5, math.cos(a2) * 100, 0.5, math.sin(a2) * 100 * flat)
              f.Size = UDim2.fromOffset(sz, sz)
            end
          end
        elseif bm then
          bm.f.Visible = false
        end
      end
      -- 火箭弹的准星（固定翼；直升机的在 WtFlight 里画）。12-05 晚（用户「所有准心」）照战雷官方维基《Ballistic Computer》的截图量了重画：
      --   · 弹道计算机算得出落点（机头对着 5.2 公里内的地面）：四道斜杠围成的 X、中间一个点，画在火箭弹真会落下去的地方
      --   · 算不出（对着天、太远）：机炮准星下面一个「梯子」——一根竖线、四道越往下越宽的横档（没有弹道计算机时的固定准星）
      --   颜色是战雷那种半透明的土黄。零件挂在 PD 上（这个函数的局部变量满了）
      do
        local rf = (d.kind ~= "heli") and st.rktFc or nil
        local rm = PD.rktMark
        if rf and not (st.eo or st.bsight) then
          if not rm then
            -- 12-06 夜（用户「目前火箭弹的那个标丑死了」）：上一版照压缩过的截图抠细节——半透明的暗土黄胶囊里塞一排 2.4 像素的亮珠、
            --   再套一圈半透明描边——放进真游戏里是一坨糊的脏点。改回干净的：实心的土黄细线（3 像素粗、圆头）+ 一圈细黑边，
            --   形状、大小还是官方图量的（X：四道斜杠离中心 22～39 像素 + 中心点；梯子：竖线 107 长，横档宽 21 / 26 / 36 / 50）
            local KH, KO = RGB(206, 196, 128), RGB(28, 26, 16)
            local function bar(parent, w, h, x, y, rot)
              local f = ui.frame(parent, UDim2.fromOffset(w, h), UDim2.new(0.5, x, 0.5, y), KH, 0.04, Vector2.new(0.5, 0.5))
              f.Rotation = rot or 0
              local rc = Instance.new("UICorner")
              rc.CornerRadius = UDim.new(0.5, 0)
              rc.Parent = f
              ui.stroke(f, KO, 1, 0.45)
              return f
            end
            rm = { x = ui.frame(gui, UDim2.fromOffset(84, 84), UDim2.new(), RGB(0, 0, 0), 1, Vector2.new(0.5, 0.5)),
              lad = ui.frame(gui, UDim2.fromOffset(52, 108), UDim2.new(), RGB(0, 0, 0), 1, Vector2.new(0.5, 0)) }
            rm.x.Name, rm.lad.Name = "RktRet", "RktLadder"
            for i = 0, 3 do
              local a2 = math.pi / 4 + i * math.pi / 2
              bar(rm.x, 17, 3, math.cos(a2) * 30.5, math.sin(a2) * 30.5, math.deg(a2)).Name = "Dash"
            end
            bar(rm.x, 6, 6, 0, 0, 0).Name = "Dot"
            bar(rm.lad, 3, 107, 0, 0).Name = "Stem"
            for _, q in ipairs({ { 21, -49.5 }, { 26, -17 }, { 36, 15 }, { 50, 50 } }) do bar(rm.lad, q[1], 3, 0, q[2]).Name = "Rung" end
            rm.sx, rm.sl = Instance.new("UIScale"), Instance.new("UIScale")
            rm.sx.Parent, rm.sl.Parent = rm.x, rm.lad
            PD.rktMark = rm
          end
          local ks = math.clamp(cam.ViewportSize.Y / 1080, 0.75, 1.5)
          rm.sx.Scale, rm.sl.Scale = ks, ks
          local ccip = rf.imp ~= nil and rf.landed == true and rf.rng <= 5200 * AD.M
          local rp2, ron = nil, false
          if ccip then rp2, ron = project(rf.imp) end
          if ccip and ron then
            rm.x.Position, rm.x.Visible, rm.lad.Visible = rp2, true, false
          else
            local bp3, bon3 = project(st.cf.Position + st.cf.LookVector * 600)
            rm.x.Visible = false
            rm.lad.Position, rm.lad.Visible = bp3 + UDim2.fromOffset(0, 200 * ks), bon3
          end
        elseif rm then
          rm.x.Visible, rm.lad.Visible = false, false
        end
      end
      if st.eo or st.bsight then   -- 吊舱 / 轰炸瞄准镜画面里：平显的落点、降落菱形、锁定框、机头标记、大圈都收起来（各自画自己的）
        pipper.Visible, landMark.Visible, landText.Visible, lockBox.Visible, lockText.Visible, restText.Visible = false, false, false, false, false, false
        bore.Visible, ring.Visible, ringText.Visible, aimRing.Visible = false, false, false, false
        if PD.bombRet then PD.bombRet.f.Visible = false end
      end
    end
    -- MWT 式的界面（AirHud.lua）：有人开 / 坐的飞机都用；遥控无人机（战术平板）、光电吊舱的画面不用
    if not st.uav then dcs.Visible = false end
    warnText.Position = UDim2.new(0.5, 0, 0.5, st.uav and -130 or -172)   -- 告警：让开准星上方的武器名牌
    -- 自己撞了：平显、雷达屏、这边的字全收（原来定在撞上那一刻一动不动，像卡死了）
    local crashedUi = st.crashed == true
    local wantUi = not crashedUi and not G.uiHidden   -- 座舱里按 U 藏界面（Interior.lua）：每帧别再打开（原来 U 以后这层马上又出来）
    if gui.Enabled ~= wantUi then gui.Enabled = wantUi end
    if not st.uav and not st.eo and not st.bsight and not crashedUi then
      if st.pilot then info.aim = aimRing.Visible and aimRing.Position or nil end   -- 准星由 AirHud 画（发光的细圈），这里的「◯」字收起来
      -- 战雷式鼠标瞄准的小圈（屏幕上鼠标想去的方向）：AirHud 画白色细圈
      info.maim, info.gunCc = nil, nil
      if st.gunCc then
        local cp2, con = project(st.gunCc)
        if con then info.gunCc = cp2 end
      end
      if st.pilot and d.kind == "jet" and mouseAim and not st.uav and not G.mobile and not st.eo and not st.ground then
        local mp, mon = project(pos + aimRingDir() * 400)
        if mon then info.maim = mp end
      end
      -- 直升机：鼠标环（镜头中间 = 鼠标想打的地方）+ 机头炮塔真朝着的那一点（炮塔随动追过去，追上了两个圈叠在一起）
      info.gunAt, info.gun = nil, nil
      if st.pilot and d.kind == "heli" and not st.eo then
        if not G.mobile then
          info.maim = UDim2.fromScale(0.5, 0.5)
          if st.freeLook then   -- 自由看（按住右键 / C）：鼠标环画在停住的准心方向上，跟着画面挪开
            local fp, fon = project(cam.CFrame.Position + aimDirNow() * 400)
            info.maim = fon and fp or nil
          end
        end
        -- 机炮的弹着点（上面火控那段算的 st.gunFc）：平显在那里画机炮准星、写多远；炮塔转到头 / 还没转到位 / 超出有效射程各有样子（WtFlight）
        info.rkt = nil
        local rf = st.rktFc
        if rf and rf.imp then
          local rp2, ron = project(rf.imp)
          if ron then info.rkt = { p = rp2, rng = rf.rng / AD.M, far = not rf.landed } end
        end
        local fc = st.gunFc
        if fc and fc.imp then
          local gp2, gon = project(fc.imp)
          if gon then
            info.gunAt = gp2
            local pm = st.em
            info.gun = { p = gp2, rng = fc.rng / AD.M, tof = fc.tof, lim = fc.lim == true, ready = fc.ready == true, far = fc.far == true or not fc.landed,
              slave = fc.slave ~= nil, turret = fc.turret == true, jam = pm and pm:GetAttribute("GunJam") or nil, hot = pm and pm:GetAttribute("GunHot") or nil }
          end
        end
      end
      -- 战雷式机炮提前量圈（AirHud 的 LeadMark）：敌机的提前量点、距离
      info.lead, info.leadDist = nil, nil
      if st.lead and st.lead.lead and st.pilot then
        -- 只给空中目标画（12-02 晚用户「不要那个黄色的小环」「准心ui太乱了」：对地面车也挂一个琥珀色小圈 + 距离，跟投弹圈、目标框挤在一起）
        local tem = st.lead.em
        local cat = tem and tem.Parent and tem:GetAttribute("Cat")
        if cat == "air" or cat == "jet" or cat == "heli" then
          local lp, lon = project(st.lead.lead)
          if lon then info.lead, info.leadDist = lp, st.lead.dist end
        end
      end
      aimRing.Visible = false
      if G.airHudStep then G.try_(G.airHudStep, st, info) end
      if G.tankHudExtra then G.try_(G.tankHudExtra, st, clamp(hp / mx, 0, 1), "air") end   -- 左上圆形雷达、「被发现!」、敌人头顶带血条的名牌（TankHud.lua）
    elseif G.airHudOff then
      G.airHudOff()
    end
    -- 战雷式机载雷达屏（Radar.lua）：搜索 / 边扫边跟 / 近战扫描、单目标跟踪（st.rdLock，跟选的什么弹无关）
    if crashedUi then
      if G.radarOff then G.radarOff() end
    elseif G.radarStep then G.try_(G.radarStep, st, dt) end
    -- 战雷的轰炸瞄准镜画面、CCRP 目标点的方框和箭头（Bombsight.lua）
    if G.bsDraw then
      local s2 = { on = st.bsight == true, poi = (st.pilot and not st.crashed) and st.poi or nil, ccrp = st.ccrp, relT = st.ccrpRelT }
      -- 兴趣点标记上的跟踪状态（战雷：四道短线 = 光学跟踪器跟着目标，按惯性推时闪；中间一点 = 光学转得过去）、激光照射点；吊舱画面里不画这个标记
      s2.eo = st.eo == true
      if s2.poi then
        local tg = st.tgp
        s2.track = tg ~= nil and tg.em ~= nil
        s2.inert = tg ~= nil and tg.inert == true
        local to = s2.poi - PD.eye()
        s2.inLim = to.Magnitude > 1 and (PD.limit(to.Unit)) == true
      end
      s2.lase = st.lasing == true and st.laserOn == true and PD.spot(PD.beamNow()) or nil
      if s2.poi and not st.ccrp then s2.noBomb = bombW() == nil end
      if s2.on and st.bsImp then
        local bw = bombW() or curW()
        local hv = V(st.vel.X, 0, st.vel.Z)
        s2.imp, s2.tf, s2.gs = st.bsImp, st.bsTf, hv.Magnitude
        s2.dir = (hv.Magnitude > 1) and hv.Unit or nil
        s2.agl = (pos.Y - st.bsImp.Y) / AD.M
        s2.kmh = hv.Magnitude / AD.M * 3.6
        s2.mode, s2.zoom = bombSeries, st.bsZoom
        s2.wname, s2.left = bw and T("aw." .. bw) or "", bw and left(bw) or 0
      end
      G.try_(G.bsDraw, s2)
    end
  end

  -- Finalize the pod after View. The camera and its frame use the same rendered
  -- pose, while tgp.p remains the current simulation point used by the server.
  function G.stepFlyView()
    if not st or not st.eo then return end
    local tg = st.tgp
    if tg and tg.em then
      if not tg.em.Parent or tg.em:GetAttribute("Wreck") then
        PD.area(tg)
      else
        local view = G.views and G.views[tg.em]
        tg.viewP = view and view.cf and view.cf.Position or tg.p
      end
      if not (G.mslFollowing and G.mslFollowing()) then PD.camera() end
    end
    local wid, w = storeW()
    tgpStep(st.cf.Position, wid, w)
  end

  -- 被击毁 / 跳伞：服务器推来 alive = false 或 veh = nil，下一帧 stop()
end

return Fly

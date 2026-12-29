--!native
--!optimize 2
-- Roblox全面大战场（客户端）——实体的样子：服务器上只有一个隐形的 Root（位置）和属性（Kind 种类、Team 队伍、Hp 血量……），
--   这里按种类拼一个本地模型，每帧平滑地跟着 Root 走（服务器 10～15 次 / 秒地挪，直接跟会一顿一顿的）；头顶血条
--   机器人步兵（摆腿走路、倒地）、登陆艇（放跳板、被打沉往下沉）、气垫艇、炸药包、地雷
--   地面载具（VehModels 拼的）：每个车轮 / 负重轮各自一个弹簧阻尼（按脚下的地面高度 + 细碎的颠簸，过坡上下抖），
--     车体跟着轮子上下、前后俯仰、左右侧倾（也带弹簧，刹车点头、起步抬头）；炮塔、炮按属性 Ty / Gp 转（自己开的车用本地的），
--     开炮后坐、车轮按走的路转、前轮转向、雷达转、扬尘、被毁冒火冒黑烟；零件一次 BulkMoveTo
--   别的模块能登记自己的样子：G.viewKind[种类] = { build(v, em, team), step(v, dt, camPos), recoil(v), remove(v) }（工事在 FortView）
local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")

local View = {}

function View.init(G)
  local Config = G.Config
  local Map = require(RS:WaitForChild("Map"))
  local Debris = game:GetService("Debris")
  local VD = require(RS:WaitForChild("VehDefs"))
  local VM = require(script.Parent:WaitForChild("VehModels"))
  local TT = require(RS:WaitForChild("TechTree"))   -- 科技树暂用车的真车涂装（TreeKey 属性）
  local SK = require(RS:WaitForChild("WtSkins"))   -- 涂装、贴花（⑯，机库里选的：属性 Camo / TacNo / Emb）
  local WD = require(RS:WaitForChild("WtDamage"))  -- 哪些车殉爆会掀炮塔（CAROUSEL）、先烧几秒（cookSecs）
  local okTL, trackLoops = pcall(function() return require(RS:WaitForChild("TrackLoops", 5)) end)   -- 履带印：履带在哪、多宽
  if not okTL or type(trackLoops) ~= "table" then trackLoops = nil end
  local V = Vector3.new
  local CF = CFrame.new
  local RGB = Color3.fromRGB
  local me = Players.LocalPlayer

  ---------------------------------------------------------------- 搜索雷达天线转到哪了（车上转的天线、防空车的雷达屏共用一份）
  -- 12-02 用户「雷达图的转速和游戏里aa车的雷达对不上 方向也对不上」：原来车上的天线固定每秒 3 弧度、逆时针（从上往下看）转，
  --   雷达屏（AaFcs.lua）的扫描线按这部雷达一圈几秒（GroundRadars 的 per）顺时针扫，两边各转各的。现在两边读同一份：
  --   ph = 转了几圈（各车从按实体编号定的一个角度起转，不一起齐刷刷地转）；连续转的：天线对着的世界方位 = ph × 2π（正北 0、顺时针——
  --   从上往下看顺时针，同真的搜索雷达、同屏上）；扇区雷达（rd.sec）：在车头左右来回扫，同屏上。
  --   转速几成（spin）：自己坐的那辆由 AaFcs 每帧推过来（开机预热最后四成慢慢转起来、关机 0.8 秒停下——屏上什么样天线就什么样）；
  --   别人的车按属性估（RadarOn = false 停着；RadarBoot 预热中：同样的最后四成转起来）
  local GR = require(RS:WaitForChild("GroundRadars"))
  local radarS = setmetatable({}, { __mode = "k" })
  local RAD_DEF = { per = 2.1 }   -- 没有雷达表的车（零件拼的老车、C-RAM 那种）：照原来差不多每秒 3 弧度
  local function radarDefOf(em)
    local id = em:GetAttribute("Model")
    return (type(id) == "string" and GR.of(id)) or RAD_DEF
  end
  local function radarAutoSpin(s, em, rd, now)
    local on = em:GetAttribute("RadarOn")
    local boot = em:GetAttribute("RadarBoot")
    if on == false and type(boot) == "number" then
      s.bootT0 = s.bootT0 or now
      s.offT0 = nil
      local u = math.clamp((now - s.bootT0) / math.max(boot, 0.1), 0, 1)
      return math.clamp((u - 0.6) / 0.4, 0, 1) ^ 2
    end
    s.bootT0 = nil
    if on == false then
      s.offT0 = s.offT0 or now
      return (1 - math.clamp((now - s.offT0) / 0.8, 0, 1)) ^ 2
    end
    s.offT0 = nil
    return 1
  end
  -- 走到这一帧：返回 ph（转了几圈）、这部雷达的表；spinIn：这一帧的转速几成（AaFcs 推的；没给就按属性估）
  local function radarPhase(em, spinIn)
    local now = os.clock()
    local s = radarS[em]
    local rd = radarDefOf(em)
    if not s then
      local id = tostring(em:GetAttribute("EntId") or em.Name)
      local h = 0
      for i = 1, #id do h = (h * 31 + string.byte(id, i)) % 100003 end
      s = { ph = (h % 997) / 997, t = now, spin = 1 }
      radarS[em] = s
    end
    if spinIn ~= nil then s.push, s.pushT = spinIn, now end
    local dt = now - s.t
    if dt > 0 then
      local spin = (s.pushT and now - s.pushT < 0.3) and s.push or radarAutoSpin(s, em, rd, now)
      s.spin = spin
      s.ph = s.ph + math.min(dt, 0.5) / math.max(rd.per or 2.1, 0.05) * spin
      s.t = now
    end
    return s.ph, rd
  end
  -- 天线波束对着的世界方位（弧度，正北 0、顺时针）；hullB：车头的方位（扇区雷达按它左右扫）
  local function radarBeam(em, hullB, spinIn)
    local ph, rd = radarPhase(em, spinIn)
    if rd.sec then
      local u = ph % 2
      local f = (u < 1) and u or (2 - u)
      return (hullB or 0) + math.rad(rd.sec) * (2 * f - 1), rd, ph
    end
    return (ph % 1) * math.pi * 2, rd, ph
  end
  G.radarBeam = radarBeam   -- AaFcs.lua：屏上的扫描线；测试用
  -- 测试用：这辆车上第一副搜索雷达天线现在的波束方位（按零件摆出来的样子算，正北 0、顺时针）
  G.radarPartBeam = function(id)
    local v = G.viewById and G.viewById(id)
    for p, nl in pairs((v and v.radarN) or {}) do
      local w = p.CFrame:VectorToWorldSpace(nl)
      return math.atan2(w.X, -w.Z), p
    end
    return nil
  end

  -- 一个 Model 装所有实体的样子：热成像时整个打一个高亮（Highlight 有数量上限）
  local VF = Instance.new("Model")
  VF.Name = "EntView"
  VF.Parent = workspace
  G.viewFolder = VF

  local function p(m, size, cf, color, mat, shape)
    local x = Instance.new("Part")
    if shape then x.Shape = shape end
    x.Size, x.CFrame, x.Color = size, cf, color
    x.Material = mat or Enum.Material.SmoothPlastic
    x.Anchored, x.CanCollide, x.CanQuery, x.CanTouch = true, false, false, false
    x.TopSurface, x.BottomSurface = Enum.SurfaceType.Smooth, Enum.SurfaceType.Smooth
    x.Parent = m
    return x
  end

  -- 每种实体：拼零件（相对 Root 的偏移记在 parts 里），每帧额外动（腿、跳板）
  local UNIFORM = { atk = { RGB(150, 128, 92), RGB(110, 96, 70) }, def = { RGB(84, 104, 70), RGB(64, 78, 54) } }
  local KINDS = {}
  -- 机器人：服务器的命中盒高 5.6 格、中心在脚底上 2.8 格
  KINDS.bot = function(m, team)
    local U = UNIFORM[team] or UNIFORM.atk
    local L = {}
    L.torso = { p(m, V(2, 2, 1), CF(), U[1]), CF(0, 0.4, 0) }
    L.vest = { p(m, V(2.15, 1.3, 1.25), CF(), U[2]), CF(0, 0.55, 0) }
    L.head = { p(m, V(1.2, 1.2, 1.2), CF(), RGB(230, 190, 150)), CF(0, 2.0, 0) }
    L.helmet = { p(m, V(1.45, 0.65, 1.45), CF(), U[2], Enum.Material.SmoothPlastic), CF(0, 2.55, 0) }
    -- 夜视仪：头盔前面的支架和双筒（机器人夜里一直戴着、翻下来）
    L.nvg = { p(m, V(0.62, 0.24, 0.3), CF(), RGB(28, 30, 32), Enum.Material.Metal), CF(0, 2.22, -0.78) }
    for sx = -1, 1, 2 do
      L["nvgTube" .. sx] = { p(m, V(0.42, 0.24, 0.24), CF(), RGB(22, 24, 26), Enum.Material.Metal, Enum.PartType.Cylinder),
        CF(sx * 0.17, 2.12, -1.0) * CFrame.Angles(0, math.pi / 2, 0) }
    end
    L.lleg = { p(m, V(0.9, 2, 0.9), CF(), U[2]), CF(-0.5, -1.6, 0), "leg", 1 }
    L.rleg = { p(m, V(0.9, 2, 0.9), CF(), U[2]), CF(0.5, -1.6, 0), "leg", -1 }
    L.larm = { p(m, V(0.8, 1.9, 0.8), CF(), U[1]), CF(-1.2, 0.5, -0.5) * CFrame.Angles(-1.2, 0.35, 0) }
    L.rarm = { p(m, V(0.8, 1.9, 0.8), CF(), U[1]), CF(1.3, 0.5, -0.4) * CFrame.Angles(-1.2, 0, 0) }
    L.gun = { p(m, V(0.35, 0.45, 3.2), CF(), RGB(45, 47, 50), Enum.Material.Metal), CF(0.35, 0.75, -1.7) }
    L.band = { p(m, V(0.85, 0.35, 0.85), CF(), Config.Teams[team or "atk"].color, Enum.Material.Neon), CF(1.3, 1.0, -0.3) }
    return L
  end
  KINDS.lcm = function(m, team)
    local L = {}
    local hull = RGB(96, 104, 98)
    L.bottom = { p(m, V(16, 2, 34), CF(), hull, Enum.Material.Metal), CF(0, -2, 0) }
    L.lwall = { p(m, V(1, 6, 34), CF(), hull, Enum.Material.Metal), CF(-7.5, 1, 0) }
    L.rwall = { p(m, V(1, 6, 34), CF(), hull, Enum.Material.Metal), CF(7.5, 1, 0) }
    L.back = { p(m, V(16, 7, 1), CF(), hull, Enum.Material.Metal), CF(0, 1.5, 16.5) }
    L.cab = { p(m, V(6, 4, 4), CF(), RGB(120, 128, 120), Enum.Material.Metal), CF(0, 5, 14) }
    L.ramp = { p(m, V(15, 6, 0.8), CF(), hull, Enum.Material.Metal), CF(0, 1, -17), "ramp" }
    return L
  end
  -- 726 型气垫艇：黑色气垫围裙、甲板、两侧上层建筑、尾部两个大风扇
  KINDS.lcac = function(m)
    local L = {}
    local grey = RGB(112, 120, 116)
    L.skirt = { p(m, V(28, 3, 48), CF(), RGB(30, 30, 32), Enum.Material.Fabric), CF(0, -1.6, 0) }
    L.deck = { p(m, V(24, 1, 44), CF(), grey, Enum.Material.DiamondPlate), CF(0, 0.2, 0) }
    for s = -1, 1, 2 do
      L["side" .. s] = { p(m, V(3, 4, 40), CF(), grey, Enum.Material.Metal), CF(s * 12.5, 2.3, 0) }
      L["fan" .. s] = { p(m, V(2, 9, 9), CF(), RGB(70, 74, 72), Enum.Material.Metal, Enum.PartType.Cylinder), CF(s * 6, 6, 20) * CFrame.Angles(0, math.pi / 2, 0) }
      L["fin" .. s] = { p(m, V(0.4, 6, 3), CF(), grey, Enum.Material.Metal), CF(s * 6, 6, 23.5) }
    end
    L.bridge = { p(m, V(4, 4, 6), CF(), grey, Enum.Material.Metal), CF(10.5, 6.2, -14) }
    return L
  end
  KINDS.c4 = function(m) return { b = { p(m, V(1.1, 0.5, 0.7), CF(), RGB(176, 156, 112)), CF() }, l = { p(m, V(0.2, 0.2, 0.2), CF(), RGB(255, 40, 40), Enum.Material.Neon), CF(0, 0.3, 0) } } end
  KINDS.mine = function(m) return { b = { p(m, V(0.4, 1.4, 1.4), CF(), RGB(86, 96, 64), Enum.Material.Metal, Enum.PartType.Cylinder), CFrame.Angles(0, 0, math.pi / 2) } } end

  -- 别人的东西（飞机、车）的速度（锁定圈、提前量、接近率用；服务器不发速度）：服务器一秒只挪 Root 十来次，
  --   原来各处每帧算两帧的位置差，算出来是「0、0、一大截、0……」，平滑系数又是按帧给的——锁定圈、提前量跟着一跳一跳，帧率不同手感也不同。
  --   现在只在位置真的变了才算（这次变和上次变之间挪了多少 / 隔了多久），再按时间常数 0.15 秒平滑（1 − e^(−Δt/0.15)）；
  --   0.6 秒没挪过就当停了（同 G.follow）。rec：调用方自己留的一张表（第一次给空表）；maxV：一次挪得比这还快当成传送、不算。返回平滑后的速度
  --   传送 / 服务器纠正位置（11-27 审查）：按「两次挪之间」的平均速度判 maxV 比原来按帧判松（15 Hz 时一拍挪 maxV / 15 以内都算真的）——
  --   · 隔了 0.6 秒以上才又挪（停了很久、刚出现）：这一下只记位置、不算速度（原来停 5 秒后一下挪 300 格，速度估成 60、0.6 秒才归零）
  --   · 估计已经稳了（连着量了 2 个时间常数以上），一拍算出来的速度跟它差得离谱（差 1.5 倍且超过 150 格 / 秒）：当成一跳、这一拍不算
  --     （行进中一拍挪 80 格原来速度跳到 430）；连着两拍都这样才认（真的换了速度：直接用新的）。服务器拍子的抖动（±三成）在这个门槛里面
  local VEL_TAU = 0.15
  function G.velTrack(rec, p, now, maxV)
    local lp = rec.p
    if not lp then
      rec.p, rec.t, rec.v, rec.age, rec.odd = p, now, Vector3.zero, 0, 0
      return rec.v
    end
    if p ~= lp then
      local g = now - rec.t
      if g > 0.6 then
        rec.v, rec.age, rec.odd = Vector3.zero, 0, 0
      elseif g > 1e-3 then
        local raw = (p - lp) / g
        local v = rec.v
        if raw.Magnitude < (maxV or 2000) then
          local dv = (raw - v).Magnitude
          if (rec.age or 0) >= 2 * VEL_TAU and dv > 150 and dv > 1.5 * v.Magnitude then
            rec.odd = (rec.odd or 0) + 1
            if rec.odd >= 2 then rec.v, rec.odd = raw, 0 end
          else
            rec.v = v:Lerp(raw, 1 - math.exp(-g / VEL_TAU))
            rec.age, rec.odd = (rec.age or 0) + g, 0
          end
        end
      end
      rec.p, rec.t = p, now
    elseif now - rec.t > 0.6 then
      rec.v, rec.age = Vector3.zero, 0
    end
    return rec.v
  end

  local views = {}   -- [entModel] = { model, parts, cf, kind, t, … }
  G.views = views
  local byId = {}    -- [实体编号] = view（开炮后坐要按编号找）
  G.viewById = function(id) return byId[id] end
  -- 弹孔、擦痕（用户 11-25「全部都做」⑨）：服务器 Wt.lua 炮弹打中车时发 fx wtHole（命中点、表面法线、来向、pen / np / ric、在不在炮塔上）——
  --   击穿：焦黑的孔 + 熏黑的一圈；没击穿：灰色的坑；跳弹：顺着来向的一道亮擦痕。零件接到这辆车的零件表后面，跟着车体 / 炮塔走；
  --   每辆最多 24 个（再多就不贴了）
  local HOLE_MAX = 24
  -- 炮管打烂了（用户 11-29「机炮和坦克炮和导弹是能打烂炮管的 打烂炮管要有单独特效 需要维修」，服务器 Wt.lua G.wtBarrelHit）：
  --   打中的那一截（BarrelHitZ：离炮耳轴多远）罩一圈焦黑撕裂的炮管套、翻起几片钢皮，冒十来秒黑烟（往下耷拉另算，见 stepView）；
  --   修好了（这个模块不是 0 了）拿掉。双联炮两根都画（VehDefs gun.barrels）
  local function partsAdd(v, p, grp, off, idx)
    p.Parent = v.M.model
    table.insert(v.M.parts, { p, grp, off, idx })
    v.plist[#v.plist + 1] = p
    v.putH = nil
  end
  local function partsDrop(v, list)
    local gone = {}
    for _, p in ipairs(list) do gone[p] = true end
    for i = #v.M.parts, 1, -1 do
      local p = v.M.parts[i][1]
      if gone[p] then
        table.remove(v.M.parts, i)
        if v.plist[i] == p then table.remove(v.plist, i) end
        p:Destroy()
      end
    end
    if v.clist then table.clear(v.clist) end
    v.putH = nil
  end
  local function barrelWreck(v, em, d)
    if not v.M or not v.plist or not v.gF then return end
    local z = tonumber(em:GetAttribute("BarrelHitZ")) or (d.gun.len or 6) * 0.6
    local r = math.max(0.16, (d.gun.cal or 0.3) * 0.8)
    local list = {}
    local function put(size, off, color, mat, cyl, idx)
      local p = Instance.new("Part")
      p.Anchored, p.CanCollide, p.CanQuery, p.CanTouch, p.CastShadow = true, false, false, false, false
      p.TopSurface, p.BottomSurface = Enum.SurfaceType.Smooth, Enum.SurfaceType.Smooth
      if cyl then p.Shape = Enum.PartType.Cylinder end
      p.Size, p.Color, p.Material = size, color, mat or Enum.Material.Slate
      p.CFrame = v.gF * off
      partsAdd(v, p, "gun", off, idx)
      list[#list + 1] = p
      return p
    end
    local B = d.gun.barrels or { Vector3.new(0, 0, 0) }
    for bi, b in ipairs(B) do
      local o = CFrame.new(b.X, b.Y, -z)
      put(Vector3.new(1.0, r * 2.7, r * 2.7), o * CFrame.Angles(0, math.pi / 2, 0), Color3.fromRGB(24, 22, 20), Enum.Material.Slate, true, d.gun.barrels and bi or nil)   -- 焦黑的一圈
      for k = 0, 3 do   -- 撕开往外翻的钢皮
        local a = k * math.pi / 2 + 0.4
        put(Vector3.new(0.05, r * 1.3, 0.55), o * CFrame.Angles(0, 0, a) * CFrame.new(r * 1.25, 0, -0.25) * CFrame.Angles(math.rad(-35), 0, 0),
          Color3.fromRGB(58, 54, 48), Enum.Material.CorrodedMetal, false, d.gun.barrels and bi or nil)
      end
    end
    -- 冒烟：挂在第一截焦黑套上（跟着炮管走），十来秒以后停
    local VLx = G.vfx
    if list[1] and VLx and VLx.TX then
      local pe = Instance.new("ParticleEmitter")
      pe.Texture = VLx.TX.SOOT or VLx.TX.SMOKE
      pe.Color = ColorSequence.new(Color3.fromRGB(255, 255, 255))
      pe.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, r * 2), NumberSequenceKeypoint.new(1, r * 9) })
      pe.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.35), NumberSequenceKeypoint.new(0.6, 0.6), NumberSequenceKeypoint.new(1, 1) })
      pe.Lifetime = NumberRange.new(2, 3.2)
      pe.Rate = 7
      pe.Speed = NumberRange.new(1.5, 3)
      pe.SpreadAngle = Vector2.new(25, 25)
      pe.Acceleration = Vector3.new(0, 3, 0)
      pe.EmissionDirection = Enum.NormalId.Top
      pe.LightInfluence = 1
      pe.Parent = list[1]
      task.delay(11, function() if pe.Parent then pe.Enabled = false end end)
    end
    v.bwreck = list
    G.barrelWrecks = (G.barrelWrecks or 0) + 1   -- 测试用
  end
  -- 弹孔贴到真模型的面上（用户 11-29「坦克实体建模和模型位置不一致导致被击中弹孔浮在空气上」）：服务器的命中点是按命中盒（方块）算的，
  --   原模型比方块小、形状也不一样（炮塔是斜的、车体前后收窄）——孔就挂在半空。这里从命中点往来向退回去一截，顺着弹道往车里打一条射线，
  --   只打这辆车自己的模型零件：打中哪儿贴哪儿（法线也用模型的面），按打中的那块在车体还是炮塔上跟着走；打不着就不贴（从方块的角上擦过去了）
  local holeRay = RaycastParams.new()
  holeRay.FilterType = Enum.RaycastFilterType.Include
  local function onModel(v, frame, P, d)
    local grpOf, list = {}, {}
    for _, it in ipairs(v.M.parts) do
      local p = it[1]
      if p and p.Parent and p.Name ~= "Hole" and p.Transparency < 0.5 then
        grpOf[p] = it[2]
        list[#list + 1] = p
      end
    end
    if #list == 0 then return nil end
    holeRay.FilterDescendantsInstances = list
    local Pw, dw = frame:PointToWorldSpace(P), frame:VectorToWorldSpace(d)
    if dw.Magnitude < 0.1 then return nil end
    dw = dw.Unit
    -- 画车的零件平时都关着 CanQuery（不挡别的射线、省开销）：关着的零件射线打不到（Roblox 规定）——打这一下前开一下、打完关回去
    for _, p in ipairs(list) do p.CanQuery = true end
    local res = workspace:Raycast(Pw - dw * 8, dw * 22, holeRay)
    for _, p in ipairs(list) do p.CanQuery = false end
    if not res then return nil end
    return res.Position, res.Normal, grpOf[res.Instance]
  end
  G.viewHoleRay = onModel   -- 测试用
  G.viewHole = function(e)
    local v = byId[e.id]
    if not v or not v.M or not v.hullF or not v.plist or type(e.lp) ~= "table" then return end
    if (v.nHoles or 0) >= HOLE_MAX then return end
    local M = v.M
    local function v3(t, dflt) return (type(t) == "table" and #t == 3) and Vector3.new(t[1], t[2], t[3]) or dflt end
    local P = v3(e.lp, Vector3.new())
    local n = v3(e.ln, Vector3.new(0, 1, 0))
    n = (n.Magnitude > 0.1) and n.Unit or Vector3.new(0, 1, 0)
    local grp = (e.z and v.tF) and "turret" or "hull"
    local frame = (grp == "turret") and v.tF or v.hullF
    do   -- 挪到真模型的面上（见上面 onModel）；没有来向就顺着法线往里打
      local d = v3(e.ld, nil)
      if not d or d.Magnitude < 0.1 then d = -n end
      local wp, wn, g2 = onModel(v, frame, P, d)
      if not wp then
        G.holesSkipped = (G.holesSkipped or 0) + 1   -- 测试用
        return
      end
      local dW = frame:VectorToWorldSpace(d)   -- 换了车体 / 炮塔的坐标系：来向跟着换
      if g2 == "turret" and v.tF then grp, frame = "turret", v.tF
      elseif g2 then grp, frame = "hull", v.hullF end
      P = frame:PointToObjectSpace(wp)
      if typeof(wn) == "Vector3" and wn.Magnitude > 0.1 then n = frame:VectorToObjectSpace(wn).Unit end
      local dL = frame:VectorToObjectSpace(dW)
      e.ld = { dL.X, dL.Y, dL.Z }
    end
    v.nHoles = (v.nHoles or 0) + 1
    local function put(size, off, color, tr, cyl)   -- off：在车体 / 炮塔坐标系里
      local p = Instance.new("Part")
      p.Anchored, p.CanCollide, p.CanQuery, p.CanTouch, p.CastShadow = true, false, false, false, false
      p.TopSurface, p.BottomSurface = Enum.SurfaceType.Smooth, Enum.SurfaceType.Smooth
      if cyl then p.Shape = Enum.PartType.Cylinder end
      p.Size, p.Color, p.Material, p.Transparency = size, color, Enum.Material.SmoothPlastic, tr or 0
      p.Name = "Hole"
      p.CFrame = frame * off
      p.Parent = M.model
      table.insert(M.parts, { p, grp, off })
      v.plist[#v.plist + 1] = p
      v.putH = nil   -- 新接了零件：这一帧一定要摆
    end
    local base = CFrame.lookAt(P + n * 0.02, P + n * 1.02) * CFrame.Angles(0, math.pi / 2, 0)   -- 圆柱的轴（X）朝外
    if e.r == "ric" then
      local d = v3(e.ld, Vector3.new(0, 0, -1))
      d = (d.Magnitude > 0.1) and d.Unit or Vector3.new(0, 0, -1)
      local tg = d - n * d:Dot(n)
      if tg.Magnitude < 0.05 then tg = n:Cross(Vector3.new(0, 1, 0)) end
      if tg.Magnitude < 0.05 then tg = Vector3.new(1, 0, 0) end
      local c0 = P + n * 0.03
      put(Vector3.new(0.2, 0.03, 1.2), CFrame.lookAt(c0, c0 + tg.Unit, n), Color3.fromRGB(176, 176, 170), 0)   -- 擦掉漆露出的钢
    elseif e.r == "np" then
      put(Vector3.new(0.04, 0.62, 0.62), base, Color3.fromRGB(96, 94, 90), 0.1, true)
      put(Vector3.new(0.05, 0.28, 0.28), base * CFrame.new(0.005, 0, 0), Color3.fromRGB(58, 56, 52), 0, true)
    else
      put(Vector3.new(0.04, 1.25, 1.25), base, Color3.fromRGB(36, 32, 28), 0.45, true)   -- 熏黑的一圈
      put(Vector3.new(0.05, 0.46, 0.46), base * CFrame.new(0.005, 0, 0), Color3.fromRGB(12, 11, 10), 0, true)   -- 孔
    end
  end
  G.R.Fx.OnClientEvent:Connect(function(list)
    if type(list) ~= "table" then return end
    for _, e in ipairs(list) do
      if type(e) == "table" and e.k == "wtHole" then G.try_(G.viewHole, e) end
    end
  end)
  local function bar(m, adornee, h)
    local bb = Instance.new("BillboardGui")
    bb.Size = UDim2.fromOffset(46, 6)
    bb.StudsOffsetWorldSpace = V(0, h or 5, 0)
    bb.MaxDistance = 260
    bb.Adornee = adornee
    bb.Parent = m
    local bg = Instance.new("Frame")
    bg.Size = UDim2.fromScale(1, 1)
    bg.BackgroundColor3 = RGB(0, 0, 0)
    bg.BackgroundTransparency = 0.4
    bg.BorderSizePixel = 0
    bg.Parent = bb
    local f = Instance.new("Frame")
    f.Size = UDim2.fromScale(1, 1)
    f.BorderSizePixel = 0
    f.Parent = bg
    return bb, f
  end

  local function add(em)
    if views[em] then return end
    local kind = em:GetAttribute("Kind")
    local root = em:FindFirstChild("Root")
    if not root then return end
    local team = em:GetAttribute("Team")
    local v = { cf = root.CFrame, root = root, kind = kind, t = 0, team = team, id = em:GetAttribute("EntId"), em = em }
    local ext = G.viewKind and G.viewKind[kind]   -- 别的模块登记的样子（工事 FortView……）：build 设好 v.model、v.anchor（血条挂点）
    if kind == "veh" then
      local d = VD.get(em:GetAttribute("Model") or "")
      if not d then return end
      -- 科技树出的车（TreeKey）：还没有原模型、用零件拼的按真车涂装上色（TechTree.paint；用户 11-25「很多车涂装纯米黄」），不按阵营刷沙色
      local tk = em:GetAttribute("TreeKey")
      local tit = (type(tk) == "string") and TT.get(tk) or nil
      -- 涂装（⑯）：机库里选了的（属性 Camo）——零件拼的车按它上色，原模型整体乘个色调
      local camo = em:GetAttribute("Camo")
      local cm = (type(camo) == "string") and SK.CAMO[camo] or nil
      if cm and not cm.base then cm = nil end
      local M = VM.build(d, team, em:GetAttribute("Mods"), cm or (tit and TT.paint(tit)) or nil)   -- 坦克改装：发射器、雷达板、加特林、补贴的爆反块（TankMods）
      -- 影子（11-27 M3 丝滑）：三边都不到 2 格的小零件（螺栓、灯座、把手、工具、天线座……）远处的车不投影子——在阴影图里只有几个像素看不出来，
      --   车多的时候阴影那一遍少画几百个小物体（太阳一挪整张阴影图重画时也少画）；机库、车库里的车（Garage、TechUI 自己 build）不动。
      --   自己开的车、离镜头 120 格以内的车照旧投（第三人称自己的车就在镜头前 15～25 格：车顶机枪、舱盖、潜望镜的影子看得见），
      --   超过 160 格才关（回差）：这里只记下是哪几块，stepVeh 按距离成批开关
      local small = {}
      for _, it in ipairs(M.parts) do
        local bp = it[1]
        if bp:IsA("BasePart") and bp.CastShadow then
          local sz = bp.Size
          if sz.X < 2 and sz.Y < 2 and sz.Z < 2 then small[#small + 1] = bp end
        end
      end
      v.smallSh, v.smallShOn = (#small > 0) and small or nil, true
      M.model.Parent = VF
      v.modsAttr = em:GetAttribute("Mods")
      v.treeKey = tk
      v.camo, v.tacNo, v.emb = camo, em:GetAttribute("TacNo"), em:GetAttribute("Emb")
      if cm and cm.tint then
        for _, it in ipairs(M.parts) do
          local sa = it[1]:FindFirstChildOfClass("SurfaceAppearance")
          if sa and not it[1]:GetAttribute("KitNat") then   -- 细节零件（KitMesh.lua）：漆面自己有一层底色，乘上去；工具、帆布不染
            local k, c = it[1]:GetAttribute("KitTint"), cm.tint
            if k then c = Color3.new(k.R * c.R, k.G * c.G, k.B * c.B) end
            pcall(function() sa.Color = c end)
          end
        end
      end
      -- 贴花（⑯）：战术号码（炮塔两侧白字）、国徽（车体两侧）——接到零件表后面，跟着炮塔 / 车体走
      local function decal(grp, off, txt, col, w, h)
        local p = Instance.new("Part")
        p.Anchored, p.CanCollide, p.CanQuery, p.CanTouch, p.CastShadow = true, false, false, false, false
        p.Transparency, p.Size = 1, V(w, h, 0.05)
        p.Parent = M.model
        local sg = Instance.new("SurfaceGui")
        sg.Face = Enum.NormalId.Front
        sg.CanvasSize = Vector2.new(w * 60, h * 60)
        sg.LightInfluence = 1
        sg.Parent = p
        local l = Instance.new("TextLabel")
        l.BackgroundTransparency = 1
        l.Size = UDim2.fromScale(1, 1)
        l.Text, l.TextScaled, l.Font = txt, true, Enum.Font.Roboto
        l.TextColor3, l.TextTransparency = col, 0.08
        l.Parent = sg
        table.insert(M.parts, { p, grp, off })
      end
      local tacNo = em:GetAttribute("TacNo")
      if type(tacNo) == "number" and d.turret then
        local ts, tp = d.turret.size, M.tpiv or d.turret.pivot
        local hb = d.gun and d.gun.hit   -- 发射箱当「炮」的车（M270、爱国者、NASAMS：VehDefs gun.hit，耳轴系的盒子）
        for side = -1, 1, 2 do   -- 正面朝外（Front 面 −Z 转到 ±X）
          local txt = string.format("%03d", math.clamp(math.floor(tacNo), 0, 999))
          if hb then   -- 12-11 第七十五包：号码贴在发射箱两侧、跟着发射箱抬（原来贴在炮塔上，发射箱竖起来号码悬在半空）
            decal("gun", CFrame.new(hb.off.X + side * (hb.size.X / 2 + 0.06), hb.off.Y, hb.off.Z) * CFrame.Angles(0, -side * math.pi / 2, 0),
              txt, Color3.fromRGB(236, 236, 230), 3.0, 1.3)
          else
            decal("turret", CFrame.new(side * (ts.X / 2 * 0.98 + 0.06), ts.Y * 0.5, 0.2) * CFrame.Angles(0, -side * math.pi / 2, 0),
              txt, Color3.fromRGB(236, 236, 230), 3.0, 1.3)
          end
        end
      end
      local emb = em:GetAttribute("Emb")
      local E = (type(emb) == "string") and SK.EMB[emb] or nil
      if E then
        local hh = d.hullH or (d.H * 0.55)
        for side = -1, 1, 2 do
          decal("hull", CFrame.new(side * (d.W / 2 + 0.06), hh * 0.62, -d.L * 0.22) * CFrame.Angles(0, -side * math.pi / 2, 0), E[1], E[2], 1.6, 1.6)
        end
      end
      v.M, v.def, v.model = M, d, M.model
      v.ty, v.gp, v.recoil = em:GetAttribute("Ty") or 0, em:GetAttribute("Gp") or 0, 0
      v.bob, v.bobV, v.pitch, v.pitchV, v.roll, v.rollV = 0, 0, 0, 0, 0, 0
      v.speed, v.steer, v.lastPos, v.lastYaw = 0, 0, root.CFrame.Position, 0
      v.plist, v.clist = {}, {}
      for i, it in ipairs(M.parts) do v.plist[i] = it[1] end
      local anchor = Instance.new("Part")   -- 血条挂的点（在车顶上）
      anchor.Size, anchor.Transparency, anchor.Anchored = V(0.2, 0.2, 0.2), 1, true
      anchor.CanCollide, anchor.CanQuery, anchor.CanTouch = false, false, false
      anchor.Parent = M.model
      v.anchor = anchor
      v.bb, v.fill = bar(M.model, anchor, 2)
      v.bb.MaxDistance = 600
    elseif ext then
      if not ext.build(v, em, team) or not v.model then return end
      v.ext = ext
      v.model.Parent = VF
      v.bb, v.fill = bar(v.model, v.anchor, 2)
      v.bb.MaxDistance = 600
    else
      local mk = KINDS[kind]
      if not mk then return end
      local m = Instance.new("Model")
      m.Name = kind
      v.parts = mk(m, team)
      v.model = m
      m.Parent = VF
      v.bb, v.fill = bar(m, v.parts[next(v.parts)][1])
    end
    v.fill.BackgroundColor3 = Config.Teams[team or "atk"].color
    views[em] = v
    if v.id then byId[v.id] = v end
  end

  -- 实体没了：被打死的步兵倒地几秒、被打沉的艇往下沉，其余直接删
  local dying = {}
  local function engSndOff(v)   -- 别人的车的发动机、履带声（stepVeh 里挂的）
    if v.sndO and G.engOtherOff then G.engOtherOff(v) end
    if v.engS then
      for _, s in pairs(v.engS) do s:Destroy() end
      v.engS = nil
    end
  end
  local function remove(em)
    local v = views[em]
    if not v then return end
    views[em] = nil
    if v.id then byId[v.id] = nil end
    engSndOff(v)
    local hp = em:GetAttribute("Hp") or 1
    if v.ext and v.ext.remove then
      local ok, keep = pcall(v.ext.remove, v)
      if not ok and G.showError then G.showError("local view: " .. tostring(keep)) end
      if ok and keep == true then return end   -- 自己收尾（机器人倒地，Soldier.lua）
    end
    if hp <= 0 and v.kind ~= "veh" and not v.ext then
      v.t0 = os.clock()
      if v.bb then v.bb:Destroy() end
      table.insert(dying, v)
    else
      v.model:Destroy()
    end
  end
  local function stepDying()
    local t = os.clock()
    for i = #dying, 1, -1 do
      local v = dying[i]
      local a = t - v.t0
      if a > ((v.kind == "bot") and 6 or 5) then
        v.model:Destroy()
        table.remove(dying, i)
      else
        local cf
        if v.kind == "bot" then   -- 绕脚底往后倒
          local k = math.clamp(a / 0.45, 0, 1)
          cf = v.cf * CF(0, -2.8, 0) * CFrame.Angles(k * k * 1.45, 0, 0) * CF(0, 2.8 - 0.4 * k, 0)
        else
          cf = v.cf * CF(0, -a * 2.2, 0) * CFrame.Angles(0, 0, a * 0.12)
        end
        for _, L in pairs(v.parts) do L[1].CFrame = cf * L[2] end
      end
    end
  end

  -- 开炮：这辆车的炮往后坐一下；坦克、自行火炮的车体还被后坐力推得一晃（炮朝前开就抬头、朝侧面开就往另一边歪，弹簧摆两下才停——战雷那样）
  -- 炮的后坐曲线（用户 11-22：「坦克开炮，第一人称的时候那个炮管会瞬间往后」——原来开炮那一帧整段后坐一下子到位，再直线滑回去）：
  --   大炮 0.08 秒往后坐到底（先快后慢），顶住一下，到 0.62 秒复进完（两头慢中间快）；机关炮短：0.02 秒坐到底、0.14 秒回来。返回 0～1
  local function recoilCurve(t, big)
    if not t or t < 0 then return 0 end
    local a, h, e = 0.08, 0.11, 0.62
    if not big then a, h, e = 0.02, 0.025, 0.14 end
    if t < a then local u = t / a return 1 - (1 - u) * (1 - u) end
    if t < h then return 1 end
    if t < e then local u = (t - h) / (e - h) return 1 - u * u * (3 - 2 * u) end
    return 0
  end
  G.recoilCurve = recoilCurve
  -- wid：打的是哪门炮（12-06 夜用户「为什么步战车开机炮后坐力那么大」）：炮管往后坐多少按这门炮真的后坐行程（VehDefs.recoilOf：
  --   120 / 125 毫米 0.34 米、机关炮 3～6 厘米），车身晃多少按后坐冲量 ÷ 车重（VehDefs.recoilRel）。没给 wid 的（老的调用）照原来两档
  function G.vehRecoil(id, g, wid)   -- g：第几门炮（舰艇有前后两门的；双联炮是哪一门）
    local v = byId[id]
    if v and v.kind == "veh" and g and v.M and v.M.nBarrels then   -- 双联炮（BMPT）：只有打的那一门往后坐（两根炮管是单独的零件组 Gun1 / Gun2）
      v.brT = v.brT or {}
      v.brT[g] = 0
      v.shots = (v.shots or 0) + 1
      v.shotRel = wid and VD.recoilRel(v.def, wid) or 0.05
      return
    end
    if v and v.kind == "veh" then
      local big = v.def.cat == "tank" or v.def.cat == "arty"
      local stroke, rel = nil, nil
      if wid and VD.W[wid] then
        local _, st0 = VD.recoilOf(wid)
        stroke, rel = st0 * 2.8, VD.recoilRel(v.def, wid)
        big = (VD.W[wid].rate or 1) >= 0.5   -- 后坐的快慢：单发的炮 0.6 秒复进完，连发的机关炮 0.14 秒
      end
      v.recoilA, v.recoilT, v.recoilBig = stroke or (big and 1.7 or 0.35), 0, big
      v.shots = (v.shots or 0) + 1   -- 开了第几炮（Interior 按这个数接着放炮闩、装填手的动作）
      v.shotRel = rel or (big and 1 or 0.05)   -- 这一发推车身多少（Interior 车里震多少按它）
      v.recoil = v.recoilA * recoilCurve(0.25 / 60, big)
      local kick = rel or (big and 1 or 0)
      if kick > 0.01 and not v.wrecked then
        local a = math.rad(v.ty or 0)
        local k = ((v.def.cat == "arty") and 0.95 or 0.8) * math.min(kick, 1.6)
        v.pitchV = (v.pitchV or 0) + k * math.cos(a)
        v.rollV = (v.rollV or 0) + k * math.sin(a)
        v.bobV = (v.bobV or 0) - 2.5 * math.min(kick, 1.6)
      end
    elseif v and v.ext and v.ext.recoil then v.ext.recoil(v, g) end
  end

  ---------------------------------------------------------------- 弹药殉爆：炮塔连炮整个掀飞（用户：坦克被打爆盖子可以飞起来，动画逼真一点）
  -- 被毁的那一下，座圈里先喷一柱火，炮塔带着炮转着往上飞一两层楼高，落地砸起土、迸火星，弹一两下歪着停住；车体接着烧、殉爆的小炸响几声。
  -- 随机数按车的编号定：每个人看到的是同一个样子
  local TOSS_G = 9.81 * 2.8 * 1.25   -- 重力（格/秒²，略重一点，落得干脆）
  local trackMark   -- 履带印（下面定义）
  local function tossFx(p, big)
    -- 一柱火（从座圈直冲上去）、往四周上方撒的火星、一团黑烟：11-27 审查 5 改走 VfxLib 的池（WreckFx.lua 的 G.wreckTossFx；
    --   原来每次新建 3 个发射器、一下喷 186 颗，跟 WreckFx 同一刻的大火球叠在一起，殉爆第一秒六七百颗）
    if G.wreckTossFx then G.try_(G.wreckTossFx, p, big) end
    -- 灯：这里不点大灯（审查 6：两盏大灯叠在一起，白天过曝）——坦克（big）的殉爆 WreckFx 同一刻点了一盏；别的车掀炮塔只在老式扣血判毁时有
    --   （下面 add 里 whyW == nil 那一支），服务器那一下总会发 c = "wreck" 的爆炸（Ents.lua / Armor.lua），Fx.lua 的 boom 画它、点它那盏大灯
    --   （11-27 复核：原来这里还给别的车点一盏 Range 70 的，跟 boom 那盏 Range 120 的同时亮）。接着几下闷响、小灯只给别的车（坦克 WreckFx 画了一发发殉爆）
    if G.playSound then
      G.playSound("boom", p, 0.5)
      if not big then
        for i = 1, 4 do   -- 车里的炮弹接着一发发殉爆：闷闷的几声
          task.delay(0.5 + i * 0.45 + math.random() * 0.3, function()
            G.playSound("mortar", p, 0.7 + math.random() * 0.3)
            if G.flash then G.flash(p + V(0, 2, 0), RGB(255, 150, 70), 30, 5, 0.25, { day = 1.5 }) end
          end)
        end
      end
    end
    if G.shake then
      local cam = workspace.CurrentCamera
      local dd = cam and (cam.CFrame.Position - p).Magnitude or 999
      if dd < 220 then G.shake(0.5 * (1 - dd / 220)) end
    end
  end
  local function landFx(p)
    -- 贴地一圈冲击波、一圈土、一把火星（审查 5：走池，WreckFx.lua 的 G.wreckLandFx；原来每次新建 3 个发射器）
    if G.wreckLandFx then G.try_(G.wreckLandFx, p) end
    if G.mixHas and G.mixHas("turretLand") and G.realSound and G.realSound("hullCrash") then G.sfx("turretLand", p, { must = true })   -- 几吨重的铁砸在地上（SfxMix.lua）
    elseif G.playSound then G.playSound("splash", p, 0.35) G.playSound("boom", p, 1.6) end
  end
  G.tossCount = 0   -- 测试用
  local function startToss(v)
    local tF = v.tF
    if not tF then return end
    local seed = tonumber(v.id) or 0
    if seed == 0 then for c in tostring(v.id):gmatch(".") do seed += string.byte(c) end end
    local rng = Random.new(seed * 7919 + 17)
    -- 照宣传片里调好的样子（用户 11-22 看片子：掀盖有点尴尬——原来往上 36～54 格 / 秒、乱转，飞七到十五米高像气球）：
    --   往上 20～27 格 / 秒（顶起三米上下）、往旁边 3～6 格 / 秒，绕一根横着的轴慢慢翻（每秒 1～1.6 弧度），落在车旁边歪着停住
    local ang = rng:NextNumber() * 2 * math.pi
    local side = V(math.cos(ang), 0, math.sin(ang))
    -- 11-25「载具爆炸效果不够猛」：冲得更猛一点（往上 27～35 格 / 秒，顶起五六米）、往旁边甩得远一点、翻得快一点——重力照旧偏重，落得干脆不飘
    local hv = side * (4 + rng:NextNumber() * 5)
    local axis = V(-side.Z, (rng:NextNumber() - 0.5) * 0.4, side.X).Unit   -- 横轴：往哪边飞就朝哪边翻下去
    -- 11-27（照战雷、真车 jack-in-the-box：转盘弹药的车炮塔能被顶到两层楼高）：往上的速度按编号分三档——
    --   六成 27～35 格 / 秒（顶起四到六米）、三成 35～42、一成 42～50（九到十三米）；大家看到的一样
    local tier = rng:NextNumber()
    local vy = (tier < 0.6 and (27 + rng:NextNumber() * 8)) or (tier < 0.9 and (35 + rng:NextNumber() * 7)) or (42 + rng:NextNumber() * 8)
    v.toss = {
      cf = tF, vel = V(hv.X, vy, hv.Z),
      w = axis * (1.5 + rng:NextNumber() * 1.0),   -- 角速度（弧度/秒，世界坐标）
      bounce = 0, rest = false,
      restTilt = CFrame.Angles((rng:NextNumber() - 0.5) * 0.5, 0, (rng:NextNumber() - 0.5) * 0.6),
    }
    G.tossCount += 1
    G.tossVy = vy   -- 测试用
    tossFx(tF.Position, v.def.cat == "tank")
    -- 炮塔身上挂着黑烟一起飞（2.5 秒；落地 1 秒后关），4 颗 / 秒，记进 VfxLib 的全局预算（粒子太多时再少喷）。
    --   12-01（用户「爆炸弹出来的零件的尾焰很出戏」）：原来还挂一团火，飞起来拖成一条火尾巴——去掉；火只在座圈冲上去那一柱（tossFx）
    if G.fxPart then
      local th = G.fxPart(nil, V(0.4, 0.4, 0.4), tF, RGB(0, 0, 0), Enum.Material.SmoothPlastic, 1)
      local kb = (G.vfx and G.vfx.rateK) and G.vfx.rateK(4, 3, 3, 2) or 1
      local ts = Instance.new("ParticleEmitter")
      ts.Texture = "rbxasset://textures/particles/explosion01_smoke_main.dds"
      ts.Rate = 4 * kb
      ts.Lifetime = NumberRange.new(1.8, 3)
      ts.Speed = NumberRange.new(1, 3)
      ts.SpreadAngle = Vector2.new(30, 30)
      ts.Drag = 0.8
      ts.Acceleration = V(0, 4, 0)
      ts.LightInfluence = 1
      pcall(function() ts.WindAffectsDrag = true end)
      ts.Rotation, ts.RotSpeed = NumberRange.new(0, 360), NumberRange.new(-20, 20)
      ts.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 2.5), NumberSequenceKeypoint.new(1, 11) })
      ts.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.1), NumberSequenceKeypoint.new(1, 1) })
      ts.Color = ColorSequence.new(RGB(255, 255, 255))
      ts.Parent = th
      v.toss.fxH = th
      task.delay(2.5, function() ts.Enabled = false end)
      Debris:AddItem(th, 7)
    end
  end
  local function stepToss(v, dt)
    local T = v.toss
    if not T or T.rest then return end
    dt = math.min(dt, 1 / 20)
    T.vel += V(0, -TOSS_G, 0) * dt
    local p = T.cf.Position + T.vel * dt
    local wm = T.w.Magnitude
    local rot = (wm > 1e-4) and CFrame.fromAxisAngle(T.w.Unit, wm * dt) or CFrame.new()
    local gy = math.max(Map.height(p.X, p.Z), -0.5)
    if p.Y < gy + 0.4 and T.vel.Y < 0 then   -- 砸到地上：弹一下（越弹越低），转得慢下来
      p = V(p.X, gy + 0.4, p.Z)
      T.bounce += 1
      landFx(p)
      if T.bounce >= 2 or math.abs(T.vel.Y) < 14 then   -- 砸下来顶多再颠一下就停住（原来弹三下）
        T.rest = true
        local fh = T.fxH
        if fh then task.delay(1, function() for _, pe in ipairs(fh:GetChildren()) do if pe:IsA("ParticleEmitter") then pe.Enabled = false end end end) end
        -- 停住：保留水平朝向，歪一点躺着（随机的倾角）
        local look = T.cf.LookVector
        local flat = V(look.X, 0, look.Z)
        flat = flat.Magnitude > 0.05 and flat.Unit or V(0, 0, -1)
        T.cf = CFrame.lookAt(p, p + flat) * T.restTilt
        return
      end
      T.vel = V(T.vel.X * 0.45, -T.vel.Y * 0.32, T.vel.Z * 0.45)
      T.w = T.w * 0.5
    end
    T.cf = CFrame.new(p) * rot * (T.cf - T.cf.Position)
    if T.fxH and T.fxH.Parent then T.fxH.CFrame = T.cf end
  end
  G.stepToss = stepToss
  -- 炮管崩飞（用户 11-28 晚「坦克被穿透关键部位要直接爆 炮塔炮管子都要崩飞」）：殉爆那一下炮（防盾 + 炮管）从炮塔上断开，自己飞——
  --   顺着炮口方向甩出去 10～18 格 / 秒、往上 18～30，绕横轴打着转（每秒 4～8 弧度，长杆子那样一头一头翻），落地平躺着、朝向随机；
  --   按编号定，大家看到的一样。炮塔照 startToss 往上顶，两样一前一后分开落地
  local function startGunToss(v)
    local gF = v.gF
    if not gF or v.gtoss then return end
    local seed = tonumber(v.id) or 0
    if seed == 0 then for c in tostring(v.id):gmatch(".") do seed += string.byte(c) end end
    local rng = Random.new(seed * 104729 + 33)
    local fwd = gF.LookVector
    local flat = V(fwd.X, 0, fwd.Z)
    flat = (flat.Magnitude > 0.05) and flat.Unit or V(0, 0, -1)
    local side = V(-flat.Z, 0, flat.X) * ((rng:NextNumber() - 0.5) * 6)
    local vel = flat * (10 + rng:NextNumber() * 8) + side + V(0, 18 + rng:NextNumber() * 12, 0)
    if v.toss then vel += V(v.toss.vel.X, 0, v.toss.vel.Z) * 0.5 end
    local axis = V(-flat.Z, 0, flat.X)   -- 横轴（跟炮管垂直）：炮口往下一头一头翻
    v.gtoss = {
      cf = gF, vel = vel,
      w = axis * (((rng:NextNumber() < 0.5) and 1 or -1) * (4 + rng:NextNumber() * 4)) + V(0, (rng:NextNumber() - 0.5) * 2, 0),
      bounce = 0, rest = false,
      restYaw = rng:NextNumber() * 2 * math.pi,
    }
    G.gunTossCount = (G.gunTossCount or 0) + 1   -- 测试用
  end
  local function stepGunToss(v, dt)
    local T = v.gtoss
    if not T or T.rest then return end
    dt = math.min(dt, 1 / 20)
    T.vel += V(0, -TOSS_G, 0) * dt
    local p = T.cf.Position + T.vel * dt
    local wm = T.w.Magnitude
    local rot = (wm > 1e-4) and CFrame.fromAxisAngle(T.w.Unit, wm * dt) or CFrame.new()
    local gy = math.max(Map.height(p.X, p.Z), -0.5)
    if p.Y < gy + 0.35 and T.vel.Y < 0 then   -- 砸到地上：弹一下、再一下就躺平
      p = V(p.X, gy + 0.35, p.Z)
      T.bounce += 1
      landFx(p)
      if T.bounce >= 2 or math.abs(T.vel.Y) < 10 then
        T.rest = true
        -- 躺平：炮管水平、朝向随机（防盾那头稍微翘一点）
        T.cf = CFrame.new(p) * CFrame.Angles(0, T.restYaw, 0) * CFrame.Angles(math.rad(4), 0, 0)
        return
      end
      T.vel = V(T.vel.X * 0.5, -T.vel.Y * 0.3, T.vel.Z * 0.5)
      T.w = T.w * 0.45
    end
    T.cf = CFrame.new(p) * rot * (T.cf - T.cf.Position)
  end
  -- 残骸烧的三段（用户 11-28「然后有浓烈的烟雾我持续冒」，见 stepVeh 里那段）：车身火、黑烟每秒几颗；超过 WRECK_THICK 处的烟柱细一档
  --   11-28 晚（用户「现在感觉有点卡」）：浓烟柱是一颗颗几十格大的半透明烟团，几处叠在一起每个像素要画几十层——同时冒浓烟的从 10 处减到 6 处
  --   （机器跟不上、自动画质降下来时 3 处），每秒的颗数、细一档的烟都少一点；烟团的大小 WreckFx heavyBurn 也收了一成多
  local WRECK_FIRE, WRECK_BLACK, WRECK_THIN, WRECK_THICK = { 26, 12, 5 }, { 7, 6, 5 }, 2, 6
  G.wreckBurnRates = { fire = WRECK_FIRE, black = WRECK_BLACK, thin = WRECK_THIN, thick = WRECK_THICK }   -- 测试用
  -- 残骸车身黑烟的 Rate：远近两个发射器（WreckFx.lua 的 G.wreckBlackRate：镜头近的喷小一号那根，另一根 0）
  local function setBlack(M, r)
    if G.wreckBlackRate then G.wreckBlackRate(M, r) elseif M.black then M.black.Rate = r end
  end

  -- 履带印（12-12 重做，用户「履带印子太假」）：
  --   · 贴地：每条履带每走 SEG 格铺一段，段的末端打一条射线找真实地面（只看地形；打不到按地图高度 + 车底的地形修正），
  --     按地面法线摆平、顺着坡——原来是 3.6 格长的平板按中点高度水平放，坡上一头埋进土里、一头悬空
  --   · 连续：每段正好 SEG 长、从上一段的末端接着铺（不按车这一帧的位置跳），拐弯是一节节连着的弧；两段稍微叠一点不露缝
  --   · 花纹：导入了 models/ui/tread.glb（N_tread__Body，tools/models/treadtex.py：一节节履带板的压痕、导向齿那道缝、两边挤起的沙棱、软边）
  --     就克隆那块薄片（一段正好一张图，首尾接得上）；没导入：纯色薄片，颜色按地面（沙地、土路、草地不一样）
  --   · 石头、水泥、沥青上、水里不留；12 秒后开始淡、30 秒没了；全部车一共最多 MAX_MARK 段，旧的先收
  --   · 淡出不再每段一个补间（原来几百个补间每帧都在算）：一个循环每帧轮着改一小批的透明度，变了 0.03 以上才写
  local SEG = 2.4
  local MAX_MARK = 600   -- 约 1400 格长的印子（原来 360 段 × 3.6 格 ≈ 1300 格）；多了透明薄片排序费显卡
  local LIFE0, LIFE1 = 12, 30
  local marks, markI = {}, 0   -- 池：{ p = 零件, t = 铺下的时刻, tr0 = 刚铺时的透明度, tr = 写进去的透明度, kind = "tex" / "plain" }
  local markFolder = Instance.new("Folder")
  markFolder.Name = "TrackMarks"
  markFolder.Parent = workspace
  local FAR_CF = CFrame.new(0, -5000, 0)
  local markRay = RaycastParams.new()
  markRay.FilterType = Enum.RaycastFilterType.Include
  markRay.FilterDescendantsInstances = { workspace.Terrain }
  markRay.IgnoreWater = false
  local function matOf(name)
    local ok, m = pcall(function() return Enum.Material[name] end)
    return ok and m or nil
  end
  local HARD = {}
  for _, n in ipairs({ "Rock", "Basalt", "Slate", "Concrete", "Asphalt", "Pavement", "Cobblestone", "Brick", "Limestone", "Glacier", "Water", "WoodPlanks" }) do   -- 木板：赤桥雪谷的木栈桥
    local m = matOf(n)
    if m then HARD[m] = true end
  end
  local MARK_COL = {}
  for n, c in pairs({ Sand = RGB(150, 126, 92), Ground = RGB(96, 78, 56), Mud = RGB(64, 50, 36), Grass = RGB(78, 66, 46), LeafyGrass = RGB(74, 62, 44),
    Salt = RGB(170, 152, 120), Sandstone = RGB(146, 118, 86), CrackedLava = RGB(70, 60, 54), Snow = RGB(170, 172, 178) }) do
    local m = matOf(n)
    if m then MARK_COL[m] = c end
  end
  -- 导入的花纹薄片：找到一次记住（没找到每 5 秒再看一次：Imported 是开局从服务器复制过来的，可能晚到）
  local treadT, treadNext, treadRot = nil, 0, false
  local function treadTemplate()
    if treadT and treadT.Parent then return treadT end
    if os.clock() < treadNext then return nil end
    treadNext = os.clock() + 5
    local imp = RS:FindFirstChild("Imported")
    local sc = imp and imp:FindFirstChild("Scenery")
    local f = sc and sc:FindFirstChild("tread")
    local mp = f and f:FindFirstChildWhichIsA("MeshPart", true)
    if mp then
      treadT = mp
      treadRot = mp.Size.X > mp.Size.Z   -- 薄片是宽 1 × 长 3：导入后长的那边跑到 X 上 = 导入器把它转了 90°，摆的时候转回来
    end
    return treadT
  end
  local function newMark(kind)
    local p
    local tpl = kind == "tex" and treadTemplate() or nil
    if tpl then
      p = tpl:Clone()
    else
      p = Instance.new("Part")
      p.Material = Enum.Material.Ground
      p.TopSurface, p.BottomSurface = Enum.SurfaceType.Smooth, Enum.SurfaceType.Smooth
      kind = "plain"
    end
    p.Name = "Mark"
    p.Anchored, p.CanCollide, p.CanQuery, p.CanTouch, p.CastShadow = true, false, false, false, false
    p.CFrame = FAR_CF
    p.Parent = markFolder
    return { p = p, t = -99, tr0 = 1, tr = 1, kind = kind }
  end
  -- a → b：这一段的两头（地面上的点）；n：地面法线；w：履带宽；mat：地面材质
  function trackMark(a, b, n, w, mat)
    local dir = b - a
    local L = dir.Magnitude
    if L < 0.2 then return end
    dir = dir / L
    local up = n - dir * n:Dot(dir)
    if up.Magnitude < 0.3 then return end
    up = up.Unit
    local want = treadTemplate() and "tex" or "plain"
    markI = markI % MAX_MARK + 1
    local m = marks[markI]
    if not m or m.kind ~= want or not m.p.Parent then
      if m and m.p then m.p:Destroy() end
      m = newMark(want)
      marks[markI] = m
    end
    local p = m.p
    local mid = (a + b) * 0.5 + up * 0.035
    local cf = CFrame.lookAt(mid, mid + dir, up)
    if m.kind == "tex" then
      if treadRot then
        p.Size = V(L + 0.12, 0.02, w)
        cf = cf * CFrame.Angles(0, math.pi / 2, 0)
      else
        p.Size = V(w, 0.02, L + 0.12)
      end
      m.tr0 = 0
    else
      p.Size = V(w * 0.86, 0.03, L + 0.1)
      p.Color = MARK_COL[mat] or RGB(92, 76, 56)
      m.tr0 = 0.5
    end
    p.CFrame = cf
    p.Transparency = m.tr0
    m.tr = m.tr0
    m.t = os.clock()
  end
  -- 淡出：每帧轮着看 120 段
  local fadeAt = 0
  G.frameConn("trackMarks", function()
    local n = #marks
    if n == 0 then return end
    local now = os.clock()
    for _ = 1, math.min(120, n) do
      fadeAt = fadeAt % n + 1
      local m = marks[fadeAt]
      if m and m.t > 0 then
        local age = now - m.t
        local k = math.clamp((age - LIFE0) / (LIFE1 - LIFE0), 0, 1)
        local tr = m.tr0 + (1 - m.tr0) * k * k
        if k >= 1 then
          m.t = -99
          m.p.CFrame = FAR_CF
          m.p.Transparency = 1
          m.tr = 1
        elseif math.abs(tr - m.tr) > 0.03 then
          m.tr = tr
          m.p.Transparency = tr
        end
      end
    end
  end)
  -- 这一点脚下的真实地面：位置、法线、材质（打不到返回 nil）
  local function markGround(x, y, z)
    -- 地表皮盖着的地方（赤桥雪谷：G.groundSkin，Map.skinTop 给皮的高度）：看得见的地面是那层带图的网格，体素沉在下面——
    --   印子摆在皮上（照体素摆就压在皮底下看不见了）；法线照地形函数的坡，材质照材质图
    if G.groundSkin and Map.skinTop then
      local top, margin = Map.skinTop(x, z)
      if top then
        if top > y + 5 or top < y - 7 then return nil end   -- 同下面那条射线够得着的范围（桥面上的车：地面在桥下老远，不留印）
        if margin < 0.75 then   -- 水边、谷边、紧挨着岩石：体素可能比皮高，高的话印子落在体素上
          local r = workspace:Raycast(V(x, y + 5, z), V(0, -12, 0), markRay)
          if r and r.Position.Y > top then return r.Position, r.Normal, r.Material end
        end
        local e = 2
        local nrm = V(Map.terrain(x - e, z) - Map.terrain(x + e, z), 2 * e, Map.terrain(x, z - e) - Map.terrain(x, z + e)).Unit
        return V(x, top + 0.04, z), nrm, Map.material(x, z, top, 0)
      end
    end
    local r = workspace:Raycast(V(x, y + 5, z), V(0, -12, 0), markRay)
    if r then return r.Position, r.Normal, r.Material end
    return nil
  end
  G.markGround = markGround
  G.trackMarkCount = function() return #marks end   -- 测试用
  G.trackMarkList = function() return marks, SEG end   -- 测试用（tools/mock/treadmarks.lua）

  ---------------------------------------------------------------- 载具：悬架

  -- 细碎的颠簸（土路、草地上轮子一跳一跳）：两层噪声，约 ±0.35 格
  local function bump(x, z)
    return 0.22 * math.noise(x / 5.3, z / 5.3, 0.37) + 0.12 * math.noise(x / 2.1, z / 2.1, 4.1)
  end
  local function angDiff(a, b) return (b - a + 180) % 360 - 180 end
  -- 两个 CFrame 差不多一样（位置差不到 0.0005 格、朝向差不到约 0.04°）；有一个是 nil 时两个都得是 nil
  local function sameCF(a, b)
    if a == nil or b == nil then return a == b end
    local dp = a.Position - b.Position
    if dp:Dot(dp) > 2.5e-7 then return false end
    return a.LookVector:Dot(b.LookVector) > 0.9999998 and a.UpVector:Dot(b.UpVector) > 0.9999998
  end

  -- 弹簧阻尼（负重轮、车体上下 / 俯仰 / 侧倾）：拆成不超过 1/120 秒的小步算（同 VehCam），一帧最多按 0.12 秒算——
  --   用户 11-25：「然后现在特别卡」「坦克一直在抽搐」：原来一帧一步 v += a·dt，负重轮（k 420、c 26）一帧超过 54 毫秒（不到 18 帧）
  --   就停不下来、在上下两个极限之间来回打，车体跟着轮子抽；车体（k 160）不到 10 帧直接算飞。游戏一卡，坦克就抽
  local function spring(x, vel, tgt, k, c, dt)
    dt = math.min(dt, 0.12)
    local n = math.max(1, math.ceil(dt * 120 - 1e-6))
    local h = dt / n
    for _ = 1, n do
      vel += ((tgt - x) * k - vel * c) * h
      x += vel * h
    end
    return x, vel
  end

  -- 镜头这一帧朝哪、放大了多少（stepView 每帧先填）：远处的车三帧一摆按「看上去多远」判（见 stepVeh 里的 farPut）
  local viewLook, viewK, viewCos = nil, 1, -1
  local camLook = Vector3.new(0, 0, -1)   -- 镜头朝哪（stepView 每帧填）：镜头背后的车少摆几次（stepVeh 的 midEvery）
  local function stepVeh(v, dt, camPos)
    local em, d, M = v.em, v.def, v.M
    -- 车灯：有人开、没被打爆才亮
    local lit = (em:GetAttribute("Driver") or 0) ~= 0 and not v.wrecked
    v.crewed = lit   -- 有人开（VehFx.lua：打着火那一口烟）
    if v.lit ~= lit and M.lamps then
      v.lit = lit
      for _, p in ipairs(M.lamps) do
        p.Transparency = lit and 0 or 0.75
        for _, L in ipairs(p:GetChildren()) do if L:IsA("Light") then L.Enabled = lit end end
      end
    end
    -- 大灯投影子很费（每盏灯每帧画一遍阴影图）：只有自己开的这辆的大灯投影子，别人的照样亮、不投影子
    local mineV = G.myVeh ~= nil and G.myVeh.em == em
    if v.lampShadow ~= mineV and M.lamps then
      v.lampShadow = mineV
      for _, p in ipairs(M.lamps) do
        for _, L in ipairs(p:GetChildren()) do if L:IsA("SpotLight") and L.Name ~= "Tail" then L.Shadows = mineV end end   -- 尾灯（Tail）不投影子
      end
    end
    local own = G.myVeh and G.myVeh.em == em and G.myVeh
    -- 翻了的车（用户「把123做掉」③：服务器的实体属性 Flip，开车的客户端 Drive.lua 判的）：Root 本来就是侧躺着的（谁的画面上都是），
    --   这里只管车轮、悬挂——不贴地了：负重轮、车轮垂到底（悬挂伸到头），车身不跟着轮子晃，不扬尘、不留履带印
    local flip = (own and own.flip ~= nil) or em:GetAttribute("Flip") ~= nil
    local target = own and own.root or v.root.CFrame
    -- 位置：自己开的直接用本地算的；别人的平滑跟
    if own then v.cf = target else v.cf = G.follow(v, target) end
    local base = v.cf * CF(0, -d.H / 2, 0)
    -- 速度、转弯（别人的车按位置变化估）
    local pos = base.Position
    if own then
      v.speed, v.steer, v.accel = own.speed, own.steer, own.accel or 0
    else
      local delta = pos - v.lastPos
      local sp = delta:Dot(base.LookVector) / math.max(dt, 1e-3)
      v.accel = (sp - v.speed) / math.max(dt, 1e-3)
      v.speed = v.speed + (sp - v.speed) * math.min(1, dt * 6)
      local _, yaw = base:ToEulerAnglesYXZ()
      local yr = angDiff(math.deg(v.lastYaw), math.deg(yaw)) / math.max(dt, 1e-3)
      v.steer = v.steer + (math.clamp(-yr / math.max(d.turn, 1), -1, 1) - v.steer) * math.min(1, dt * 6)
      v.lastYaw = yaw
    end
    v.lastPos = pos
    -- 炮塔、炮
    local ty, gp = em:GetAttribute("Ty") or 0, em:GetAttribute("Gp") or 0
    if own then ty, gp = own.ty, own.gp end
    if own then v.ty, v.gp = ty, gp else
      v.ty = v.ty + angDiff(v.ty, ty) * math.min(1, dt * 10)
      v.gp = v.gp + (gp - v.gp) * math.min(1, dt * 10)
    end
    -- 支腿（爱国者，12-11 第七十六包）：展开程度 0 收起 … 1 放下。自己开的用本地的（Drive st.legK），别人的读车模属性 Lg（服务器按 0.05 一档写的）再平滑跟
    if M.legs then
      local lk = own and (own.legK or 0) or (em:GetAttribute("Lg") or 0)
      if own or v.legK == nil or math.abs(lk - v.legK) < 0.002 then v.legK = lk
      else v.legK = v.legK + (lk - v.legK) * math.min(1, dt * 8) end
    end
    -- 火箭炮打过的管口（M270，12-11 第七十六包）：服务器车模属性 Tf = 这两个发射箱打了几个管子（按顺序），前 Tf 个管口盖黑的；变了才改
    if M.tubeCaps then
      local tf = em:GetAttribute("Tf") or 0
      if tf ~= v.tfShown then
        v.tfShown = tf
        for i, cp in ipairs(M.tubeCaps) do cp.Transparency = (i <= tf) and 0 or 1 end
      end
    end
    -- 发射架上看得见的弹（M-SHORAD，12-11 第七十七包）：服务器车模属性 Sf / Af = 毒刺发射管 / 地狱火导轨打了几个（按顺序），
    --   打掉的藏起来（毒刺的前盖掉了露出黑的管口、地狱火的导轨空了）；补给换上新弹以后服务器归零、这里复原。变了才改
    if M.ammoVis then
      for mk, list in pairs(M.ammoVis) do
        local n = em:GetAttribute((mk == "sam") and "Sf" or "Af") or 0
        local key = (mk == "sam") and "avS" or "avA"
        if v[key] ~= n then
          v[key] = n
          for i, ps in pairs(list) do
            for _, mp in ipairs(ps) do mp.Transparency = (i <= n) and 1 or 0 end
          end
        end
      end
    end
    -- 炮管打坏了（战雷式伤害 Wt.lua 的 barrel 模块，用户 11-26「炮管损毁……对应效果」）：炮管慢慢耷拉到俯角 5°（谁的车都这样画）
    local bdead = G.wtModState and d.gun and G.wtModState(em, d, "barrel") == 0
    if bdead then
      v.droop = math.min(1, (v.droop or 0) + dt * 0.8)
      v.gp = v.gp + (-5 - v.gp) * v.droop
      if not v.bwreck and not v.wrecked and v.gF then barrelWreck(v, em, d) end   -- 那一截焦黑撕裂、冒烟（上面 barrelWreck）
    else
      v.droop = nil
      if v.bwreck then partsDrop(v, v.bwreck) v.bwreck = nil end   -- 修好了
    end
    if v.recoilT then
      v.recoilT += dt
      v.recoil = (v.recoilA or 0) * recoilCurve(v.recoilT, v.recoilBig)
      if v.recoilT > 0.7 then v.recoilT, v.recoil = nil, 0 end
    else
      v.recoil = 0
    end
    if v.brT then   -- 双联炮各门的后坐（机关炮的短曲线：0.02 秒坐到底、0.14 秒回来）
      v.brR = v.brR or {}
      local any = false
      for j, t0 in pairs(v.brT) do
        local t1 = t0 + dt
        if t1 > 0.2 then v.brT[j], v.brR[j] = nil, 0 else v.brT[j], v.brR[j], any = t1, 0.3 * recoilCurve(t1, false), true end
      end
      v.brAny = any
    end
    -- 遥控武器站：自己开的用本地算的转角，别人的读属性再平滑跟（用户：机枪也要能转动）
    if M.rpiv then
      local my, mp = em:GetAttribute("My") or 0, em:GetAttribute("Mp") or 0
      if own then v.my, v.mp = own.my or 0, own.mp or 0 else
        v.my = (v.my or 0) + angDiff(v.my or 0, my) * math.min(1, dt * 10)
        v.mp = (v.mp or 0) + (mp - (v.mp or 0)) * math.min(1, dt * 10)
      end
    end
    local camD = (pos - camPos).Magnitude
    local far = camD > 420
    -- 摆零件、负重轮按「看上去多远」（11-27 审查：8 倍镜看 1 公里外时速 30 公里的车，三帧才摆一次，60 帧时每 50 毫秒跳 2～3 个点，
    --   准星是顺的、目标一顿一顿）：在视野里、开着镜放大了的车按 距离 × min(1, 视场 / 70) 算（同特效 VfxLib.lod 的口径），
    --   开镜时只多摆镜子里那几辆；视野外、没放大的照旧按距离。扬尘、排气、真地形照旧按距离（far）
    local farPut = far
    if far and viewK < 1 and viewLook and (pos - camPos):Dot(viewLook) > camD * viewCos then farPut = camD * viewK > 420 end
    local fly = G.fly
    if fly and fly.eo and fly.tgp and fly.tgp.em == em then farPut = false end
    v.farPut = farPut   -- 测试看
    -- 细节零件（KitMesh.lua：螺栓、把手、工具、背囊……）：看上去五百米开外的车，这些只剩不到一两个像素——那么远先不画，省下十几次绘制；
    --   开镜放大了按放大后的远近算，自己的车一直画
    if M.detL == nil then
      M.detL = {}
      for _, it in ipairs(M.parts) do if it[1]:GetAttribute("Det") then M.detL[#M.detL + 1] = it[1] end end
    end
    if #M.detL > 0 then
      local seen = own or camD * ((viewLook and (pos - camPos):Dot(viewLook) > camD * viewCos) and viewK or 1) < ((M.detOff and 1300) or 1450)
      if seen == (M.detOff == true) then
        M.detOff = not seen
        for _, p in ipairs(M.detL) do p.LocalTransparencyModifier = seen and 0 or 1 end
      end
    end
    -- 小零件的影子（见 add）：自己的车、120 格以内投，160 格外不投；变了才成批改
    if v.smallSh then
      local want = own and true or camD < (v.smallShOn and 160 or 120)
      if want ~= v.smallShOn then
        v.smallShOn = want
        for _, bp in ipairs(v.smallSh) do bp.CastShadow = want end
      end
    end
    -- 轮子：每个一个弹簧阻尼；远了不算（省事）
    local W = M.wheels
    local rough = 1
    local onWater = Map.height(pos.X, pos.Z) < -1.5
    -- 真地形（用户 11-22：坦克半截身子卡在地里）：别人的车（服务器按 Map.height 放的）0.2 秒左右量一次车底的真地面（Drive.lua 的 terrainLift），
    --   平滑着抬高 / 放低；自己开的车 Drive 已经算进去了。轮子、履带印也按同一个地面
    local lift = 0
    if flip then lift = 0
    elseif own then lift = own.tLift or 0
    elseif not v.wrecked then
      v.tpT = (v.tpT or 0) - dt
      if v.tpT <= 0 then
        v.tpT = 0.18 + ((tonumber(v.id) or 0) % 7) * 0.01
        local _, yawB = base:ToEulerAnglesYXZ()
        v.tLiftT = (not far and not onWater and G.terrainLift) and (G.terrainLift(d, pos, yawB) or 0) or 0
      end
      v.tLift = (v.tLift or 0) + ((v.tLiftT or 0) - (v.tLift or 0)) * math.min(1, dt * 5)
      lift = v.tLift
      if math.abs(lift) > 1e-3 then base = base + V(0, lift, 0) end
    end
    local sF, nF, sB, nB, sL, nL, sR, nR, sum = 0, 0, 0, 0, 0, 0, 0, 0, 0
    if not farPut then
      for _, w in ipairs(W) do
        local wp = (base * CF(w.x, 0, w.z)).Position
        local gy = Map.height(wp.X, wp.Z) + lift
        local tgt
        local trv = M.travel or d.travel   -- 原模型的履带车：履带是死的，负重轮只能动一点
        if flip or (gy < -0.5 and onWater) then tgt = -trv   -- 在水里、翻了：轮子垂下去
        else tgt = math.clamp(math.max(gy, -0.5) + bump(wp.X, wp.Z) * rough - wp.Y, -trv, trv) end
        local dy
        dy, w.vy = spring(w.dy, w.vy, tgt, 420, 26, dt)
        w.dy = math.clamp(dy, -trv * 1.2, trv * 1.2)
        w.spin -= v.speed * dt / (w.rad or w.r)
        sum += w.dy
        if w.z < 0 then sF += w.dy nF += 1 else sB += w.dy nB += 1 end
        if w.x < 0 then sL += w.dy nL += 1 else sR += w.dy nR += 1 end
      end
    end
    local n = math.max(1, #W)
    local wb = math.max(4, (W[#W] and math.abs(W[#W].z - W[1].z)) or d.L * 0.7)
    local trk = math.max(3, d.W * 0.8)
    -- 车体：跟着轮子上下、俯仰、侧倾（弹簧）；起步抬头、刹车点头
    local tBob = flip and 0 or sum / n * 0.55
    -- 起步抬头、刹车点头（战雷那样明显一点）
    local tPitch = ((nF > 0 and sF / nF or 0) - (nB > 0 and sB / nB or 0)) / wb * 0.7 + math.clamp((v.accel or 0) * 0.0022, -0.06, 0.06)
    local tRoll = ((nR > 0 and sR / nR or 0) - (nL > 0 and sL / nL or 0)) / trk * 0.7 + math.clamp(v.steer * v.speed * 0.0006, -0.04, 0.04)
    if flip then tPitch, tRoll = 0, 0 end
    v.bob, v.bobV = spring(v.bob, v.bobV, tBob, 160, 14, dt)
    -- 车身俯仰、侧倾：战雷那样约 1.3 赫兹、阻尼小一点（一刹车车头往下一点头、停住往回弹一下再稳住，1.5～2 秒晃完）——
    --   原来 1.7 赫兹、阻尼大，车身硬邦邦的没分量（用户 11-26「坦克驾驶感跟战雷还是有差别」）
    v.pitch, v.pitchV = spring(v.pitch, v.pitchV, tPitch, 70, 6.5, dt)
    v.roll, v.rollV = spring(v.roll, v.rollV, tRoll, 80, 7.5, dt)
    local hh = d.hullH
    local hullF = base * CF(0, v.bob, 0) * CF(0, hh / 2, 0) * CFrame.Angles(v.pitch, 0, v.roll) * CF(0, -hh / 2, 0)
    local tF = hullF * CF(M.tpiv or d.turret.pivot) * CFrame.Angles(0, -math.rad(v.ty), 0)
    if v.toss then   -- 掀飞了的炮塔自己飞（炮、机枪塔跟着它）
      stepToss(v, dt)
      tF = v.toss.cf
    end
    local gF = tF * CF(M.gpiv or d.gun.pivot) * CFrame.Angles(math.rad(v.gp), 0, 0) * CF(0, 0, v.recoil)
    if v.gtoss then   -- 炮管崩飞了：自己飞（startGunToss）
      stepGunToss(v, dt)
      gF = v.gtoss.cf
    end
    local rF = M.rpiv and (tF * CF(M.rpiv) * CFrame.Angles(0, -math.rad(v.my or 0), 0)) or nil
    local rgF = (rF and M.rgpiv) and (rF * CF(M.rgpiv) * CFrame.Angles(math.rad(v.mp or 0), 0, 0)) or nil
    v.hullF, v.tF, v.gF, v.rF, v.rgF = hullF, tF, gF, rF, rgF
    if G.tracksStep and M.imported then G.tracksStep(v, M, hullF, dt, far, base) end   -- 会转的履带（Tracks.lua，用户 11-25「坦克履带也要能动」；车速按没加晃动的 base 算）
    local steerA = math.rad(28) * math.clamp(v.steer, -1, 1)
    local now = os.clock()
    -- 爆反块被炸掉（服务器写 EraX："3,7,12"）：那一块换成焦黑的空位（VehModels.eraBlown 新加的零件接到零件表后面）
    local ex = em:GetAttribute("EraX")
    if ex ~= v.eraX then
      v.eraX = ex
      v.putH = nil   -- 新接了零件：这一帧一定要摆
      for i in string.gmatch(ex or "", "%d+") do
        for _, it in ipairs(VM.eraBlown(M, tonumber(i))) do
          table.insert(M.parts, it)
          v.plist[#v.plist + 1] = it[1]
        end
      end
    end
    -- 栅栏被打掉的那几段（服务器 Kit.lua 写 SlatX："1,3"）：那一段的钢条藏起来（掉下来的那一下 ArmorFx 的 slatOff 画）
    local sx = M.slat and em:GetAttribute("SlatX")
    if sx ~= v.slatX then
      v.slatX = sx
      for i in string.gmatch(sx or "", "%d+") do
        for _, p in ipairs(M.slat[tonumber(i)] or {}) do p.Transparency = 1 end
      end
    end
    -- 省事（用户 11-19：游戏非常卡顿）：一辆车一两百个零件，原来每帧全部重摆。停着没动的（停车场、残骸、没人开的、
    --   自己停着没转炮塔）摆好一次就不再挪；420 格外的三帧挪一次（远处看不出来）
    if v.radar == nil then
      v.radar, v.radarFace, v.radarN = {}, {}, {}
      for _, it in ipairs(M.parts) do
        local p = it[1]
        if p:GetAttribute("Radar") then
          local rax = p:GetAttribute("RadarAx")   -- 转轴不在块中心的（VehModels）
          v.radar[p] = rax or true
          -- 天线静止时波束朝哪（相对炮塔正前方的方位，顺时针弧度）：面板挂在桅杆一侧的 = 从转轴指向这一块中心；
          --   转轴在正中的 = 水平方向最薄的那一面的法向（取朝前的那一面）
          local off = it[3]
          local nl
          if typeof(rax) == "Vector3" and V(rax.X, 0, rax.Z).Magnitude > 0.3 then
            nl = -V(rax.X, 0, rax.Z).Unit
          else
            local sz = p.Size
            nl = (sz.X <= sz.Z) and V(1, 0, 0) or V(0, 0, 1)
            if off:VectorToWorldSpace(nl).Z > 0 then nl = -nl end
          end
          local n = off:VectorToWorldSpace(nl)
          v.radarN[p] = nl
          v.radarFace[p] = (V(n.X, 0, n.Z).Magnitude > 1e-3) and math.atan2(n.X, -n.Z) or 0
        end
      end
      v.hasRadar = next(v.radar) ~= nil
    end
    -- 天线这一帧对着哪（同防空车的雷达屏：radarBeam）：相对炮塔的方位
    if v.hasRadar then
      local hl, tl = hullF.LookVector, tF.LookVector
      local b = radarBeam(em, math.atan2(hl.X, -hl.Z))
      v.radarRel = b - math.atan2(tl.X, -tl.Z)
    end
    -- 扫雷犁（坦克改装，Kit.lua）：模型属性 Plow 1 放下、0.5 正在升、0 收好——放下是 0°，收好往上抬 14°（升起要 11 秒，这里按它慢慢抬）
    local plowMoving = false
    if M.plowPiv then
      local pa = em:GetAttribute("Plow")
      local want = (pa == 1) and 0 or math.rad(14)
      local cur = v.plowA or want
      local step = math.rad(14) / ((pa == 0.5) and 11 or 2.5) * dt
      if math.abs(want - cur) > 1e-4 then
        cur = cur + math.clamp(want - cur, -step, step)
        plowMoving = true
      end
      v.plowA = cur
    end
    -- 车头两具 AG-30M（BMPT，模型的 Agl1 / Agl2 组；用户 11-29「两具 AG-30M 模型上不会转」）：炮管、炮座绕各自的转轴转向要打的方向——
    --   自己开的、选着它的时候跟着准星（Drive 每帧解好写 G.aglLocal），别人的照服务器开火时写的属性（Agl1 / Agl2 = "方位,俯仰"）；每秒 90°
    local aglMoving = false
    if M.agl and d.agl and d.agl.piv then
      v.aglY = v.aglY or { 0, 0 }
      v.aglP = v.aglP or { 0, 0 }
      local loc = own and G.aglLocal
      for j = 1, #d.agl.piv do
        local ty, tp = nil, nil
        if loc and loc[j] then ty, tp = loc[j][1], loc[j][2]
        else
          local sa = em:GetAttribute("Agl" .. j)
          if sa then
            local a1, a2 = string.match(sa, "([%-%d%.]+),([%-%d%.]+)")
            ty, tp = tonumber(a1), tonumber(a2)
          end
        end
        ty, tp = ty or 0, tp or 0
        local cy, cp = v.aglY[j] or 0, v.aglP[j] or 0
        if math.abs(ty - cy) > 0.05 or math.abs(tp - cp) > 0.05 then
          local stp = 90 * dt
          v.aglY[j] = cy + math.clamp(ty - cy, -stp, stp)
          v.aglP[j] = cp + math.clamp(tp - cp, -stp, stp)
          aglMoving = true
        end
      end
    end
    -- 炮塔顶的激光压制装置（99A，LasHead.lua）：跟着乘员看的方向 / 搜索 / 被照到时对准来向
    local laF, lhF, lasMoving = nil, nil, false
    if M.laspiv and G.lasStep then laF, lhF, lasMoving = G.lasStep(v, M, tF, dt, own, farPut) end
    local still = not plowMoving and not aglMoving and not lasMoving and not v.hasRadar and not (v.toss and not v.toss.rest) and not (v.gtoss and not v.gtoss.rest) and v.recoil <= 0 and not v.brAny and math.abs(v.speed) < 0.01
      and not (v.apsAnimT and v.apsAnimT > now)   -- 主动防御发射器在转
      and math.abs(v.steer - (v.putSteer or 1e9)) < 1e-4
      and (not M.legs or math.abs((v.legK or 0) - (v.putLeg or -1)) < 1e-4)   -- 支腿在收 / 放（车停着不动也得接着摆）
      and sameCF(hullF, v.putH) and sameCF(tF, v.putT) and sameCF(gF, v.putG) and sameCF(rF, v.putR) and sameCF(rgF, v.putRG)
    -- 远处（farPut）轮子弹簧不算、w.vy 停在出 420 格那一刻：再看它就永远「还在动」、每三六帧整车重摆一次（12-02 测试员查的）——远处的不看
    if still and not farPut then
      for _, w in ipairs(W) do if math.abs(w.vy) > 0.003 then still = false break end end
    end
    v.farN = (v.farN or 0) + 1
    -- 远处的车摆零件按「看上去多远」再分一档（用户 11-28 夜「然后卡顿问题你给他想办法解决」）：420 格外三帧一摆，1500 格外（五百多米，
    --   没开镜看只有指甲盖大）六帧一摆；开镜放大了的照样按放大后的远近算（同上面 farPut）
    local farEvery = 3
    if farPut and not own then
      local de = camD * ((viewLook and (pos - camPos):Dot(viewLook) > camD * viewCos) and viewK or 1)
      if de > 1500 then farEvery = 6 end
    end
    -- 12-12 用户「有点卡」：开坦克时每帧整车重摆的零件一千多块（模拟器 perf_hoggar ground=1：BulkMoveTo 每帧 1030 块），大半是中等距离的车——
    --   别人的车「看上去」200 格外（开镜放大了按放大后的远近，同 farPut）两帧一摆；镜头背后 60 格外的三帧一摆（转过头来最多晚两帧，那么远看不出）；
    --   自己的车、近处的、吊舱盯着的照旧每帧摆
    local midEvery = 1
    if not farPut and not own and not (fly and fly.eo and fly.tgp and fly.tgp.em == em) then
      local ahead = (pos - camPos):Dot(camLook)
      if ahead < 0 and camD > 60 then
        midEvery = 3
      elseif camD * ((viewLook and ahead > camD * viewCos) and viewK or 1) > 200 then
        midEvery = 2
      end
    end
    v.midEvery = midEvery   -- 测试看
    local due = own or (farPut and v.farN % farEvery == 0) or (not farPut and (midEvery == 1 or v.farN % midEvery == 0))
    if not still and due then
      v.putH, v.putT, v.putG, v.putR, v.putRG, v.putSteer = hullF, tF, gF, rF, rgF, v.steer
      v.putLeg = v.legK
      local plist, clist = v.plist, v.clist
      -- 一个轮子（履带段）由好几块零件拼成：轮子的变换这一帧只算一次，同一个轮子的零件共用（原来每块零件各算一遍，
      --   stepView 里最热的就是这几行；乘法的先后和原来一样，摆出来的位置一模一样）
      local wcs, scs = v.wcC, v.scC
      if not wcs then wcs, scs = {}, {} v.wcC, v.scC = wcs, scs end
      table.clear(wcs)
      table.clear(scs)
      local kitF, plowF = nil, nil
      local legF = M.legs and (v.legC or {}) or nil   -- 支腿：每条腿的横梁 / 千斤顶坐标系这一帧算一次（键 = 第几条，千斤顶 + 100）
      if legF then v.legC = legF table.clear(legF) end
      for i, it in ipairs(M.parts) do
        local grp, off = it[2], it[3]
        local cf
        if grp == "hull" then cf = hullF * off
        elseif grp == "turret" then
          cf = tF * off
          local rax = v.radar[it[1]]
          if rax then   -- 搜索雷达天线：波束转到 radarRel（顺时针为正；绕竖轴转 φ 是逆时针为正）
            local phi = (v.radarFace[it[1]] or 0) - (v.radarRel or 0)
            if rax == true then cf = cf * CFrame.Angles(0, phi, 0)
            else cf = cf * CF(rax) * CFrame.Angles(0, phi, 0) * CF(-rax) end   -- 绕桅杆的轴转（12-02）
          end
        elseif grp == "gun" then
          local j = it[4]   -- 双联炮的炮管（第几门）：各自后坐
          local br = j and v.brR and v.brR[j]
          cf = (br and br ~= 0) and (gF * CF(0, 0, br) * off) or (gF * off)
        elseif grp == "rws" then cf = (rF or tF) * off
        elseif grp == "rwg" then cf = (rgF or rF or tF) * off
        elseif grp == "las" then cf = (laF or tF * CF(M.laspiv)) * off
        elseif grp == "lah" then cf = (lhF or tF * CF(M.laspiv + M.lahpiv)) * off
        elseif grp == "aps" then   -- Trophy 发射器：拦截时转向来袭弹那边（ArmorFx 写 v.apsYaw[j]）
          local j = it[4]
          local ya = v.apsYaw and v.apsYaw[j] or 0
          cf = tF * ((M.apsPiv and M.apsPiv[j]) or CF()) * ((ya ~= 0) and CFrame.Angles(0, ya, 0) or CF()) * off
        elseif grp == "agl" then   -- 车头两具 AG-30M：绕各自的转轴转（上面 aglMoving 那段算的 v.aglY / v.aglP，度）
          local j = it[4]
          cf = hullF * CF(d.agl.piv[j]) * CFrame.Angles(0, -math.rad(v.aglY[j] or 0), 0) * CFrame.Angles(math.rad(v.aglP[j] or 0), 0, 0) * off
        elseif grp == "kit" then   -- 车顶加特林：跟着炮俯仰
          if not kitF then kitF = M.kpiv and (tF * CF(M.kpiv) * CFrame.Angles(math.rad(v.gp), 0, 0)) or tF end
          cf = kitF * off
        elseif grp == "plow" then   -- 扫雷犁：绕车头下沿的转轴抬起 / 放下
          if not plowF then plowF = hullF * CF(M.plowPiv) * CFrame.Angles(v.plowA or 0, 0, 0) end
          cf = plowF * off
        elseif grp == "leg" then   -- 支腿（爱国者）：绕铰链折起 / 放下、千斤顶提起 / 落下（VehDefs.legCF；零件表第 5 项 = 放下时相对铰链）
          local j, jack = it[4], it[6]
          local key = jack and (j + 100) or j
          local lf = legF and legF[key]
          if not lf then
            local L = M.legs[j]
            lf = hullF * VD.legCF(d, L.h, L.side, v.legK or 0, jack)
            if legF then legF[key] = lf end
          end
          cf = lf * it[5]
        elseif grp == "wheel" then
          local j = it[4]
          local wcf = wcs[j]
          if not wcf then
            local w = W[j]
            wcf = base * CF(w.x, w.r + w.dy, w.z)
            if w.steer then wcf = wcf * CFrame.Angles(0, -steerA, 0) end
            wcf = wcf * CFrame.Angles(w.spin, 0, 0)
            wcs[j] = wcf
          end
          cf = wcf * off
        elseif grp == "seg" then
          local j = it[4]
          local scf = scs[j]
          if not scf then
            scf = base * CF(0, W[j].dy, 0)
            scs[j] = scf
          end
          cf = scf * off
        else cf = hullF * off end
        clist[i] = cf
      end
      workspace:BulkMoveTo(plist, clist, Enum.BulkMoveMode.FireCFrameChanged)
      v.anchor.CFrame = hullF * CF(0, d.H + 1, 0)
      G.viewPuts = (G.viewPuts or 0) + #plist   -- 测试、性能面板用：一共摆了多少个零件
    end
    -- 扬尘：在陆地上开得快才有（翻了的车履带、车轮不着地）
    local land = not onWater and not flip
    if v.fireLight and v.fireLight.Enabled then   -- 残骸的火光一闪一闪：每秒改 10 次（11-27：原来每帧都改）
      v.flT = (v.flT or 0) + dt
      if v.flT >= 0.1 then
        v.flT = 0
        v.fireLight.Brightness = 2.2 + math.random() * 1.6
      end
    end
    -- 扬尘按脚下的地面：土路、沙地最浓，草地淡一半，石头上更淡（每 0.3 秒看一次地面）
    v.dustT = (v.dustT or 0) - dt
    if v.dustT <= 0 then
      v.dustT = 0.3
      local mat = nil
      if land then
        local gh = Map.height(pos.X, pos.Z)
        mat = (Map.surface and Map.surface(pos.X, pos.Z, gh)) or Map.material(pos.X, pos.Z, gh, Map.slope(pos.X, pos.Z))   -- 桥面（赤桥雪谷）先问 Map.surface
      end
      -- 每种地面多浓、什么颜色在 VehFx.lua（G.dustOf）：雪是白的、泥地少尘、水泥路只有一点灰，跟着这张图的地面颜色走
      local D = G.dustOf and G.dustOf(mat) or nil
      local k, col = D and D.k or 0.45, D and D.col or Color3.fromRGB(150, 140, 112)
      v.dustD = D
      v.dustK = k
      if col and v.dustCol ~= col then
        v.dustCol = col
        for _, pe in ipairs(M.dust) do pe.Color = ColorSequence.new(col) end
      end
    end
    -- 粒子上限（11-27 M3 丝滑）：大团半透明的尘一层叠一层是显卡最贵的「填充」——一直开着跑的最多每秒 40 团（原来 60），
    --   按「看上去多远」（距离 × min(1, 视场 / 70)，同 VfxLib.lod 的口径；11-27 复核：原来按裸距离 420 格就砍到三成，开 8～12 倍镜看交战距离上的车只剩三成尘带）：
    --   1100 格外六成、2500 格外三成
    local rate = land and math.min(math.clamp((math.abs(v.speed) - 5) * 1.6, 0, 60) * (v.dustK or 0.5), 40) or 0
    local de = camD * viewK
    rate *= (de > 2500 and 0.35) or (de > 1100 and 0.6) or 1
    -- 侧滑、刚落地：扬尘更浓（自己开的车 Drive 给 slipA）
    if own and own.slipA then rate *= 1 + math.clamp(math.abs(math.sin(own.slipA)) * 4, 0, 2) end
    -- 急刹：履带搓着地往前顶，尘一下子浓起来
    if rate > 0 and (v.speed or 0) > 8 and (v.accel or 0) < -9 then rate *= 1 + math.clamp((-9 - v.accel) * 0.05, 0, 0.7) end
    if v.simDust then rate *= 0.3 end   -- 身后那条换成体积扬尘了（SimFx.lua trail，VehFx.lua 管）：这里只留贴着履带的一点
    for _, pe in ipairs(M.dust) do if math.abs(pe.Rate - rate) > 0.5 then pe.Rate = rate end end
    -- 排气（VehModels）：怠速淡淡一缕；往前加速（踩油门、换挡后那一下）喷浓的；远了不放
    if M.exhaust and #M.exhaust > 0 then
      local acc = math.max(0, (v.accel or 0) * ((v.speed or 0) >= 0 and 1 or -1))
      local erate = far and 0 or (2 + math.clamp(acc * 0.9, 0, 26) + math.clamp(math.abs(v.speed or 0) * 0.05, 0, 3)) * (2 / #M.exhaust)   -- 只有一个排气口的（T-72、BMP……）：烟全从那里出
      for _, pe in ipairs(M.exhaust) do if math.abs(pe.Rate - erate) > 0.4 then pe.Rate = erate end end
    end
    -- 别人的车的发动机、履带声（用户 11-24：坦克的发动机声音做成战雷那样）：3D 的，挂在车的根部件上；380 格以内、有人开、没被毁才响；
    --   车速越快越尖越响、往前加速时更响（像在踩油门），履带车还有履带的哗啦声
    if own and v.sndO then G.engOtherOff(v) end   -- 自己刚坐上这辆：别人听的那套拆掉
    if not own and G.engOther and G.engOther(v, d, (pos - camPos).Magnitude, lit, dt) then   -- 按动力分的真录音（EngineSnd.lua）
      if v.engS then
        for _, s in pairs(v.engS) do s:Destroy() end
        v.engS = nil
      end
    elseif not own then
      local dist = (pos - camPos).Magnitude
      -- 回差（A 挑的刺）：进 360 格才挂、出 400 格才拆——车在 380 格上下来回开时别每过一次线就拆了又建两个 Sound
      local running = lit and dist < (v.engS and 400 or 360) and v.root ~= nil and v.root.Parent ~= nil
      if running and not v.engS and G.realLoop then
        local tracked = d.arch == "tracked"
        local e1 = G.realLoop(tracked and "tankDrive" or "tankEngine", v.root)
        local e2 = tracked and G.realLoop("tankTracks", v.root) or nil
        for i, s in ipairs({ e1 or false, e2 or false }) do
          if s then
            s.Volume = 0
            s.RollOffMode = Enum.RollOffMode.InverseTapered
            s.RollOffMinDistance, s.RollOffMaxDistance = (i == 1) and 14 or 10, (i == 1) and 380 or 220
            pcall(function() s.TimePosition = math.random() * 2.5 end)   -- 几辆车别齐着响
          end
        end
        v.engS = { e1, e2 }
      end
      if v.engS then
        if not running then
          engSndOff(v)
        else
          local sp = math.clamp(math.abs(v.speed or 0) / math.max(d.speed or 30, 1), 0, 1)
          local acc = math.clamp(math.max(0, (v.accel or 0) * ((v.speed or 0) >= 0 and 1 or -1)) / 8, 0, 1)
          local e1, e2 = v.engS[1], v.engS[2]
          if e1 then
            e1.PlaybackSpeed = 0.72 + 0.5 * sp + 0.08 * acc
            e1.Volume = 0.35 + 0.5 * sp + 0.4 * acc
          end
          if e2 then
            e2.PlaybackSpeed = 0.55 + 0.75 * sp
            e2.Volume = math.clamp((sp - 0.02) * 4, 0, 1) * (0.25 + 0.5 * sp)
          end
        end
      end
    end
    -- 履带印（12-12 重做，见上面 trackMark）：两条履带各记着上一段铺到的地面点，车每走过 SEG 格接着往前铺一段；
    --   离镜头远（自己的车 260 格、别人的 170 格）、在水里、被毁了不铺；跳得太远（复活、传送）重新起头
    local markRange = own and 260 or 170
    if d.arch == "tracked" and land and not v.wrecked and not far and camD < markRange then
      local TLk = M.imported and trackLoops and trackLoops[M.imported]
      local trackX = TLk and (TLk.xi + TLk.xo) / 2 or ((d.rw and d.rw.x) or d.W * 0.36)
      local tw = TLk and (TLk.xo - TLk.xi) or math.max(1.2, d.W * 0.16)
      v.mk = v.mk or {}
      local rv = base.RightVector
      for sgn = -1, 1, 2 do
        local cx, cz = pos.X + rv.X * sgn * trackX, pos.Z + rv.Z * sgn * trackX
        local last = v.mk[sgn]
        if last then
          local fx, fz = cx - last.X, cz - last.Z
          local dist = math.sqrt(fx * fx + fz * fz)
          if dist > 30 then
            v.mk[sgn] = nil
          else
            local k = 0
            while dist >= SEG and k < 6 do
              local ux, uz = fx / dist, fz / dist
              local nx, nz = last.X + ux * SEG, last.Z + uz * SEG
              local gp, gn, gm = markGround(nx, math.max(last.Y, pos.Y), nz)
              if not gp then
                local gy = Map.height(nx, nz) + lift
                gp, gn, gm = V(nx, gy, nz), base.UpVector, nil
              end
              if gm == nil and Map.surface then gm = Map.surface(nx, nz, gp.Y) end   -- 桥面（赤桥雪谷：石板、柏油、木板上不留履带印）
              if not (gm and HARD[gm]) then trackMark(last, gp, gn, tw, gm or (Map.material and Map.material(nx, nz, gp.Y, 0))) end
              last = gp
              v.mk[sgn] = last
              fx, fz = cx - last.X, cz - last.Z
              dist = math.sqrt(fx * fx + fz * fz)
              k += 1
            end
            if k >= 6 then v.mk[sgn] = nil end   -- 一帧走太远：重新起头
          end
        else
          local gp = markGround(cx, pos.Y, cz)
          v.mk[sgn] = gp or V(cx, Map.height(cx, cz) + lift, cz)
        end
      end
    else
      v.mk = nil
    end
    -- 被毁：烧
    if em:GetAttribute("Wreck") and not v.wrecked then
      v.wrecked = true
      v.wreckT = os.clock()
      -- 坦克被打爆：炮塔掀飞；别的有炮塔的车四成会（按编号定，大家看到的一样）
      local whyW = em:GetAttribute("WtWhy")
      local base0 = v.cf * CF(0, -d.H / 2, 0)
      if d.turret and not v.toss then
        local seed = tonumber(v.id) or 0
        -- 战雷式伤害（服务器 Wt.lua）：只有弹放在车体底下（转盘式自动装弹机，WtDamage.CAROUSEL）的车殉爆才掀炮塔——
        --   用户 11-26「要先着火再飞」：先烧 WtCook 秒（舱口喷火、火星噼啪、黑烟往上冒），烧完一下炸开、炮塔飞起来；
        --   乘员打光、烧毁、弹在尾舱的车炮塔留着
        --   用户 11-28 晚「坦克被穿透关键部位要直接爆 炮塔炮管子都要崩飞」：哪种坦克殉爆（WtWhy == "ammo"）都是打中就炸——炮塔顶上天、
        --   炮管从炮塔上断开单独甩出去（原来只有转盘车掀炮塔、还要先烧两三秒；炮跟着炮塔一起飞）；服务器还在写 WtCook（老服务器）的照旧先烧
        if whyW ~= nil then
          local cook = (whyW == "ammo") and (em:GetAttribute("WtCook") or 0) or 0
          if whyW == "ammo" and cook > 0 then
            v.cookT = os.clock() + cook
            if G.wreckCook then G.try_(G.wreckCook, v, base0, cook) end
            task.delay(cook, function()
              if v.toss or not (v.M and v.M.model and v.M.model.Parent) then return end
              startToss(v)
              startGunToss(v)
              if G.wreckFx then G.try_(G.wreckFx, v, "ammo", base0) end
            end)
          elseif whyW == "ammo" then
            startToss(v)
            startGunToss(v)
          end
        elseif d.cat == "tank" or Random.new(seed * 31 + 7):NextNumber() < 0.4 then startToss(v) startGunToss(v) end
      end
      if G.wreckPrepBurn then G.try_(G.wreckPrepBurn, M) end   -- 火推亮、黑烟换深灰的贴图、近处那根小一号的黑烟（WreckFx.lua）
      -- 先烧再炸的（转盘车）：wreckCook 真接手了（v.cookJets）才由它定烧的那几秒（火 14、烟 6），炸开以后 heavyBurn 接着。
      --   11-27 复核：原来判的是 v.cookT——wreckCook 离镜头 4000 格外直接不管（不建舱口火柱），这里也不设，残骸 40 秒不冒黑烟、6000 格外连火也没有
      --   （沙海一两公里外开镜看自己打掉的 T-72、开飞机在高处都看不到烟柱）；远处的照别的残骸一样马上烧起来
      if not v.cookJets then
        M.fire.Rate = WRECK_FIRE[1]
        setBlack(M, WRECK_BLACK[1])
      end
      -- 殉爆的大火球、钢板碎块、接连殉爆、舱口窜火、浓黑烟柱、地面烧焦（WreckFx.lua，用户 11-25「载具爆炸效果不够猛画风不够战雷」）
      if G.wreckFx and not v.cookT then G.try_(G.wreckFx, v, whyW, base0) end   -- 先烧再炸的（转盘车殉爆）：大火球等烧完那一下再画
      if M.fire.Parent then   -- 夜里残骸的火光照亮周围（每帧闪一闪）
        local pl = Instance.new("PointLight")
        pl.Color, pl.Range, pl.Brightness, pl.Shadows = Color3.fromRGB(255, 140, 60), 40, 3, false   -- 投影子的只留最近的一处、只点最近的 3 辆（stepFireShadows）
        pl.Parent = M.fire.Parent
        v.fireLight = pl
      end
      for _, it in ipairs(M.parts) do
        local part = it[1]
        if part:IsA("MeshPart") then   -- 原模型：贴图盖住颜色，烧黑要先把贴图去掉
          for _, sa in ipairs(part:GetChildren()) do if sa:IsA("SurfaceAppearance") then sa:Destroy() end end
          pcall(function() part.TextureID = "" end)
          part.Color = Color3.fromRGB(40, 38, 36)
          -- 12-28：不是一整块平的黑——烧过的钢甲（官方的锈铁表面染黑，Surf.lua）：起皮、发白的灰、锈斑都有
          if G.surf then G.surf.dress(part, "rust", (it[2] == "hull" or it[2] == "wheel") and Color3.fromRGB(116, 102, 92) or Color3.fromRGB(98, 87, 79)) end
        elseif part:IsA("BasePart") then part.Color = part.Color:Lerp(Color3.new(0.05, 0.05, 0.05), 0.65) end
      end
      for _, pe in ipairs(M.dust) do pe.Enabled = false end
      for _, pe in ipairs(M.exhaust or {}) do pe.Enabled = false end
      -- 「窗帘-1」的红外干扰灯（T-90A，VehModels）：车没了，灯灭——灯罩剩一块暗红的玻璃
      if M.model then
        for _, x in ipairs(M.model:GetDescendants()) do
          local nm = x.Name
          if nm == "ShtoraLens" or nm == "ShtoraMid" or nm == "ShtoraCore" then
            x.Material = Enum.Material.Glass
            x.Color = Color3.fromRGB(60, 16, 12)
          elseif nm == "ShtoraHalo" or nm == "ShtoraLight" then
            x.Enabled = false
          end
        end
      end
    end
    -- 烧痕（⑨）：着火（服务器属性 WtF）超过 5 秒，车身熏黑一层（只改没贴图的零件；一辆车最多熏两次）
    if em:GetAttribute("WtF") == true and not v.wrecked then
      v.fireT0 = v.fireT0 or os.clock()
      if os.clock() - v.fireT0 > 5 and (v.scorch or 0) < 2 then
        v.scorch = (v.scorch or 0) + 1
        v.fireT0 = os.clock()
        for _, it in ipairs(M.parts) do
          local part = it[1]
          if part:IsA("BasePart") and not (part:IsA("MeshPart") and part.TextureID ~= "") and not part:FindFirstChildOfClass("SurfaceAppearance") then
            part.Color = part.Color:Lerp(Color3.new(0.06, 0.06, 0.06), 0.22)
          end
        end
      end
    else
      v.fireT0 = nil
    end
    -- 残骸整局留着（服务器 Armor.lua keepWreck）。用户 11-28（战雷截图）「然后有浓烈的烟雾我持续冒」：打爆的车一直冒浓黑的烟柱——
    --   原来烧四十秒火小下去、七十秒只剩一缕烟；改成：前 60 秒大火 + 浓烟柱（WreckFx heavyBurn 定的），60 秒火小一半、烟照样浓，
    --   150 秒以后小火苗 + 烟柱一直冒到残骸没了（火光这时灭），不再只剩一缕。
    --   几十辆车壳一起冒浓烟客户端吃不消：同时最多 WRECK_THICK 处按上面冒，再多的（最早打掉的先）细一档——还是一根看得见的烟柱（stepFireShadows 每半秒排）
    if v.wreckT then
      local age = os.clock() - v.wreckT
      local stage = (age > 150 and 2) or (age > 60 and 1) or 0
      local thin = v.smokeThin == true
      local key = stage * 2 + (thin and 1 or 0)
      if key ~= (v.burnKey or 0) then
        v.burnKey = key
        v.burnt1 = (stage >= 1) or nil
        v.burnt2 = (stage >= 2) or nil
        local fireR, blackR = WRECK_FIRE[stage + 1], WRECK_BLACK[stage + 1]
        if thin then fireR, blackR = math.min(fireR, 5), WRECK_THIN end
        if M.fire then M.fire.Rate = fireR end
        if M.black then setBlack(M, blackR) end
        if stage >= 2 and v.fireLight then v.fireLight:Destroy() v.fireLight = nil end
      end
      -- 镜头 60 格内黑烟小一号（贴脸的大烟团最费：半透明叠太多层）；半秒看一次，进 55 / 出 70 才换。
      --   11-27 审查 7：两个发射器换着喷（M.black 远、M.blackN 小一号的；WreckFx.lua 的 G.wreckBlackRate），不改 Size——
      --   Size 是整条曲线，一改连已经在飘的四十来颗一起缩放，走过那条线整根烟柱一下变小
      v.nearT = (v.nearT or 0) + dt
      if M.black and M.blackN and G.wreckBlackRate and v.nearT > 0.5 then
        v.nearT = 0
        local dd = (M.black.Parent.Position - camPos).Magnitude
        local want = v.blackNear
        if dd < 55 then want = true elseif dd > 70 then want = false end
        if want ~= v.blackNear then
          v.blackNear = want
          G.wreckBlackRate(M, nil, want == true)
        end
      end
    end
  end

  ---------------------------------------------------------------- 跟着实体文件夹

  -- 一帧里一下子来了好几个（进服时场上已有的二十几个、开局一批电脑车）：一帧最多建两个，多的排到后面几帧
  --   （12-02 卡顿排查：一辆车三百多块零件，进服那一帧模拟器里一口气建了两千多块、一起挂进场景）。
  --   自己开的照旧马上建；平时一次只来一两个，跟原来一样（进服时人还在菜单里，开局刷车多在远处，晚几帧建看不出来）
  local PER_FRAME = 2
  local pend, pendSet, builtN = {}, {}, 0
  local function addSoon(em)
    if views[em] or not em.Parent then return end
    if builtN >= PER_FRAME and em:GetAttribute("Driver") ~= me.UserId then
      if not pendSet[em] then
        pendSet[em] = true
        pend[#pend + 1] = em
      end
      return
    end
    builtN += 1
    add(em)
  end
  G.frameConn("viewAddQ", function()
    builtN = 0
    while #pend > 0 and builtN < PER_FRAME do   -- 排着的：这一帧建两个（已经没了、已经建了的跳过）
      local em = table.remove(pend, 1)
      pendSet[em] = nil
      if em.Parent and not views[em] then
        builtN += 1
        add(em)
      end
    end
  end)
  G.viewPending = function() return #pend end   -- 测试用
  local function watch(folder)
    for _, em in ipairs(folder:GetChildren()) do task.defer(addSoon, em) end
    folder.ChildAdded:Connect(function(em) task.defer(addSoon, em) end)
    folder.ChildRemoved:Connect(remove)
  end
  task.spawn(function()
    local f = workspace:WaitForChild("Ents", 60)
    if f then watch(f) end
  end)

  local cam = workspace.CurrentCamera
  -- 原模型是进服后陆续复制过来的：先用零件拼的样子建起来的，两秒看一次原模型齐了没有，齐了就重建（用户：很多飞机找不到建模）
  local function rebuild(em)
    local v = views[em]
    if not v then return end
    views[em] = nil
    if v.id then byId[v.id] = nil end
    engSndOff(v)
    if v.ext and v.ext.remove then G.try_(v.ext.remove, v) end
    if v.model then v.model:Destroy() end
    add(em)   -- 新建的 solidOn 是空的：下一帧离得近就重新挑实心零件
  end
  local impT = 0
  local function checkImports(dt)
    impT += dt
    if impT < 2 then return end
    impT = 0
    local list = {}
    for em, v in pairs(views) do
      local ok = false
      if v.kind == "veh" then
        ok = v.M ~= nil and not v.M.imported and v.def ~= nil and VM.importedFor(v.def) ~= nil
        if em:GetAttribute("Mods") ~= v.modsAttr or em:GetAttribute("TreeKey") ~= v.treeKey then ok = true end
        if em:GetAttribute("Camo") ~= v.camo or em:GetAttribute("TacNo") ~= v.tacNo or em:GetAttribute("Emb") ~= v.emb then ok = true end   -- 涂装、贴花晚到了（⑯）   -- 改装属性、科技树名字晚到了（或者换了）：按新的重建
      elseif v.ext and v.ext.importReady then ok = v.ext.importReady(v) == true end
      if ok and em.Parent then table.insert(list, em) end
    end
    for _, em in ipairs(list) do G.try_(rebuild, em) end
  end
  -- 实体对得上模型（用户：模型的实体和模型对不上）：服务器上的实体只有一个方盒（按型号表的长宽高），坦克是炮塔那么高一整块、
  --   飞机连翼尖都框不全、船连桅杆那么高——碰撞改在本机做：离自己的人近的车、飞机、船、工事、气垫艇，把看得见的零件设成实心
  --   （人的物理本来就在本机算，挡人按真正的外形；服务器的方盒只管挨打，不挡人）。很小的、几乎透明的、发光的、转的（旋翼、螺旋桨）、尾焰不算；
  --   自己正开着的那辆不算（人在里面）
  local SOLID_KIND = { veh = true, air = true, ship = true, fort = true, lcac = true }
  -- 一卡一卡（用户 11-18）：原来 280 格内的车、飞机、船全开着碰撞，这些零件每帧都在挪，物理引擎每帧都要重算——
  --   只在步行时、70 格内才开（走路撞得上的就这么近），一帧最多新开一辆（一下子来一群也不顿）
  local SOLID_IN, SOLID_OUT = 70, 95
  local solidBudget = 0
  local function solidSet(v, on)
    if (v.solidOn == true) == on then return end
    v.solidOn = on
    if on then
      local skip = {}
      local M = v.M
      if M then
        for _, key in ipairs({ "blades", "discs", "flames", "strobes", "lamps", "tvc" }) do
          for _, it in ipairs(M[key] or {}) do
            local p = (typeof(it) == "Instance") and it or (type(it) == "table" and (it.p or it[1])) or nil
            if typeof(p) == "Instance" then skip[p] = true end
          end
        end
      end
      local list = {}
      for _, p in ipairs(v.model:GetDescendants()) do
        if p:IsA("BasePart") and not skip[p] and p ~= v.anchor and p.Transparency < 0.9 and p.Material ~= Enum.Material.Neon
          and math.max(p.Size.X, p.Size.Y, p.Size.Z) >= 0.8 then
          p.CanQuery = true   -- 实心的零件 CanQuery 得开着（Roblox 的规定）
          p.CanCollide = true
          list[#list + 1] = p
        end
      end
      v.solidList = list
    else
      for _, p in ipairs(v.solidList or {}) do
        if p.Parent then
          p.CanCollide = false
          p.CanQuery = false
        end
      end
      v.solidList = nil
    end
  end
  G.viewSolid = solidSet
  local function stepSolid(v, here)
    if not SOLID_KIND[v.kind] or not v.model or not v.model.Parent then return end
    local mine = (G.drive and G.drive.em == v.em) or (G.fly and G.fly.em == v.em)
    local onFoot = not G.drive and not G.fly
    local p = (v.cf and v.cf.Position) or v.root.Position
    local d = here and (p - here).Magnitude or math.huge
    local want = onFoot and (not mine) and ((v.solidOn and d < SOLID_OUT) or (not v.solidOn and d < SOLID_IN))
    if want and not v.solidOn then
      if solidBudget <= 0 then return end   -- 这一帧已经开过一辆了：下一帧再开
      solidBudget -= 1
    end
    solidSet(v, want and true or false)
  end

  -- 残骸的火光（点光源）投影子很费（每盏灯每帧画一遍六面的阴影图）：只让离镜头最近、220 格内的那一处投影子，半秒挑一次
  local fireT = 0
  local function stepFireShadows(dt, camPos)
    fireT += dt
    if fireT < 0.5 then return end
    fireT = 0
    -- 11-27（M3 上要丝滑）：残骸的火光只点离镜头最近的 3 处（几十辆残骸一起亮着点光源吃不消），投影子的只给最近、200 格内那一处
    local list = {}
    for _, v in pairs(views) do
      local pl = v.fireLight
      if pl and pl.Parent then
        local dv = pl.Parent.Position - camPos
        list[#list + 1] = { pl = pl, d = dv:Dot(dv) }
      end
    end
    table.sort(list, function(a, b) return a.d < b.d end)
    for i, it in ipairs(list) do
      local on = i <= 3
      if it.pl.Enabled ~= on then it.pl.Enabled = on end
      local want = i == 1 and it.d < 200 * 200 and (G.perfK or 1) >= 0.8
      if it.pl.Shadows ~= want then it.pl.Shadows = want end
    end
    -- 冒浓烟的残骸最多 WRECK_THICK 处（最近打掉的优先），再早的细一档（stepVeh 按 v.smokeThin 换 Rate）
    local wr = {}
    for _, v in pairs(views) do if v.wreckT then wr[#wr + 1] = v end end
    local nThick = ((G.perfK or 1) < 0.8) and math.min(3, WRECK_THICK) or WRECK_THICK
    if #wr > nThick then table.sort(wr, function(a, b) return a.wreckT > b.wreckT end) end
    for i, v in ipairs(wr) do v.smokeThin = (i > nThick) or nil end
  end

  function G.stepView(dt)
    solidBudget = 1
    stepDying()
    G.try_(stepFireShadows, dt, cam.CFrame.Position)
    G.try_(checkImports, dt)
    local myTeam = me:GetAttribute("Side")
    local camPos = cam.CFrame.Position
    do   -- 视野（stepVeh 的 farPut）：放大倍数 min(1, 视场 / 70)；视野的锥按画面对角线的一半再放宽 15%（快进画面的也算）
      camLook = cam.CFrame.LookVector
      local fov = cam.FieldOfView
      viewK = math.min(1, fov / 70)
      if viewK < 1 then
        local vp = cam.ViewportSize
        local asp = (vp.Y > 0) and vp.X / vp.Y or 16 / 9
        viewLook = cam.CFrame.LookVector
        viewCos = math.cos(math.min(math.pi / 2, math.atan(math.tan(math.rad(fov) / 2) * math.sqrt(1 + asp * asp)) * 1.15))
      else
        viewLook = nil
      end
    end
    local ch = me.Character
    local hrp = ch and ch:FindFirstChild("HumanoidRootPart")
    local here = hrp and hrp.Position or nil
    for em, v in pairs(views) do
      if not em.Parent then
        remove(em)
      else
        local hp, mx = em:GetAttribute("Hp") or 1, em:GetAttribute("MaxHp") or 1
        if hp ~= v.hpSeen or mx ~= v.mxSeen then
          v.hpSeen, v.mxSeen = hp, mx
          v.fill.Size = UDim2.fromScale(math.clamp(hp / math.max(1, mx), 0, 1), 1)
        end
        -- 自己开的车、船不挂血条：右下的载具面板有车体血量；坐进瞄准镜（第一人称）时镜头前也不会飘着自己的血条
        local mine = (G.myVeh ~= nil and G.myVeh.em == em) or (G.sail ~= nil and G.sail.em == em)
        local bbOn = hp < mx and hp > 0 and not mine
        if v.bb.Enabled ~= bbOn then v.bb.Enabled = bbOn end
        G.try_(stepSolid, v, here)
        if v.kind == "veh" then
          G.try_(stepVeh, v, dt, camPos)
        elseif v.ext then
          G.try_(v.ext.step, v, dt, camPos)
        else
          local target = v.root.CFrame
          v.cf = G.follow(v, target)
          local moved = v.fl.vel.Magnitude * 0.1   -- 走多快（腿、跳板的动画快慢）：按快照算的速度，一个更新间隔挪多远
          if v.kind == "lcac" and G.lcacUnderMine then   -- 自己正开着的这条气垫艇：按本地算的车底摆（不等服务器，和甲板上的车贴死）
            local mine = G.lcacUnderMine(em:GetAttribute("Carry"))
            if mine then v.cf = mine end
          end
          v.t += dt * math.clamp(moved * 2, 0, 12)
          for _, L in pairs(v.parts) do
            local off = L[2]
            if L[3] == "leg" then off = off * CFrame.Angles(math.sin(v.t * 1.2) * 0.7 * L[4], 0, 0)
            elseif L[3] == "ramp" and em:GetAttribute("Ramp") then off = off * CFrame.Angles(-1.3, 0, 0) end
            L[1].CFrame = v.cf * off
          end
        end
      end
    end
  end
  -- 跟服务器位置（用户 11-18：一卡一卡的）：服务器一秒只挪十来次（飞机按驾驶的人每秒报 15 次），原来每帧往「最新收到的位置」指数逼近——
  --   目标一跳一跳，跟的速度就一阵快一阵慢（十赫兹的顿挫，别人的车、飞机、船、士兵全是）。改成快照插值：记下最近几次收到的位置和收到的时刻，
  --   画面晚一点点（约 1.3 个更新间隔，按实际收到的间隔自己调），在前后两次之间按时间匀速插；跳得太远（传送、重生）直接过去；
  --   停了很久又动：先补一个「上一刻还在原地」的快照，从静止起步，不一下窜出去。返回插好的 CFrame；fl.vel 是按快照算的速度（格 / 秒）
  local FL_N = 6
  function G.follow(v, target, jump)
    local now = os.clock()
    local f = v.fl
    if not f then
      f = { n = 1, t = { now }, c = { target }, gap = 0.1, vel = Vector3.zero }
      v.fl = f
      return target
    end
    local n = f.n
    local last = f.c[n]
    if target ~= last then
      local g = now - f.t[n]
      if (target.Position - last.Position).Magnitude > (jump or 250) then   -- 传送、重生：清空、直接过去
        f.n, f.t, f.c, f.vel = 1, { now }, { target }, Vector3.zero
        return target
      end
      if g < 0.5 then
        f.gap += (math.clamp(g, 0.03, 0.3) - f.gap) * 0.2
      else   -- 停了很久才又动：补一个刚才还在原地的快照
        if n >= FL_N then table.remove(f.t, 1) table.remove(f.c, 1) n -= 1 end
        n += 1
        f.t[n], f.c[n] = now - f.gap, last
      end
      if n >= FL_N then table.remove(f.t, 1) table.remove(f.c, 1) n -= 1 end
      n += 1
      f.t[n], f.c[n] = now, target
      f.n = n
      local dtS = f.t[n] - f.t[n - 1]
      if dtS > 1e-3 then f.vel = f.vel:Lerp((f.c[n].Position - f.c[n - 1].Position) / dtS, 0.5) end
    elseif now - f.t[n] > 0.6 then
      f.vel = Vector3.zero   -- 好一阵没动了：停了
    end
    local rt = now - math.clamp(f.gap * 1.3, 0.06, 0.3)
    if rt >= f.t[n] then return f.c[n] end
    for i = n, 2, -1 do
      local t0 = f.t[i - 1]
      if t0 <= rt then
        return f.c[i - 1]:Lerp(f.c[i], (rt - t0) / math.max(1e-3, f.t[i] - t0))
      end
    end
    return f.c[1]
  end

  -- 准星射线打在「看得见的」实体上（评估后的修改：命中判定）：画面上的小兵、车是 G.follow 插值过的，比服务器的命中盒晚一截，
  --   原来准星射线打的是隐形命中盒，瞄着跑动的小兵身体开枪，射线从命中盒后面擦过去、曳光弹穿过人打在地上；
  --   现在按画面上的位置算（小兵用随姿势变的 Hit 盒，别的用 Root 盒），服务器那边按开枪的人看到的那一刻判定（Rewind.lua）。
  --   返回最近的交点、实体模型、距离；maxLen 以内没有就返回 nil
  local function slab(p, d, h, tmin, tmax)
    if math.abs(d) < 1e-9 then
      if p < -h or p > h then return nil end
      return tmin, tmax
    end
    local t1, t2 = (-h - p) / d, (h - p) / d
    if t1 > t2 then t1, t2 = t2, t1 end
    if t1 > tmin then tmin = t1 end
    if t2 < tmax then tmax = t2 end
    if tmin > tmax then return nil end
    return tmin, tmax
  end
  function G.viewRay(o, dir, maxLen)
    local u = dir.Unit
    local best, bestEm, bestT = nil, nil, maxLen
    for em, v in pairs(views) do
      local root = v.root
      if root and root.Parent and em.Parent and em:GetAttribute("Driver") ~= me.UserId then
        local hb = em:FindFirstChild("Hit") or root
        local cf = ((v.fl and v.cf) or root.CFrame) * root.CFrame:ToObjectSpace(hb.CFrame)   -- 有快照插值的按画面上的位置
        local size = hb.Size
        local rel = cf.Position - o
        local along = rel:Dot(u)
        local r = size.Magnitude / 2
        if along > -r and along < bestT + r and (rel - u * along).Magnitude <= r then
          local lo, ld = cf:PointToObjectSpace(o), cf:VectorToObjectSpace(u)
          local a, b = slab(lo.X, ld.X, size.X / 2, 0, bestT)
          if a then a, b = slab(lo.Y, ld.Y, size.Y / 2, a, b) end
          if a then a, b = slab(lo.Z, ld.Z, size.Z / 2, a, b) end
          if a and a < bestT then best, bestEm, bestT = o + u * a, em, a end
        end
      end
    end
    if best then return best, bestEm, bestT end
    return nil
  end

  -- 一辆车出错不影响别的
  function G.try_(f, ...)
    local ok, err = pcall(f, ...)
    if not ok and G.showError then G.showError("local view: " .. tostring(err)) end
  end
end

return View

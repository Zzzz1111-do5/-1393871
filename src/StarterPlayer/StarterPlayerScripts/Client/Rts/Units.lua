--!optimize 2
-- 建国（客户端）——单位的样子：收快照（string.pack，每个单位 13 字节）、按服务器时间往回 0.12 秒插值（看着平滑）、摆模型。
--   车、直升机、战机：游戏里原有的模型（VehModels / AirModels，导入了原模型就是原模型）按 RtsDefs.K = 0.25 等比缩小——
--     先摆成静止的样子、记下每块零件相对车身 / 炮塔转轴的位置，之后每帧只按车头、炮塔转角、旋翼转角算（一次 BulkMoveTo）；
--     太小的零件（缩完不到 0.1 格）扔掉，省得几百辆车卡；同一型号先拼一辆当模板，后面的都克隆它
--   步兵、采矿车、建设车、两型火箭炮（03 式、冰雹）自己拼；步兵走路摆腿
--   车贴着地面的起伏歪（前后左右四点的高度）；直升机往前飞低头、转弯压坡度；战机落地放起落架
local Units = {}

-- 第六十七包加了一个字节：第二组状态位（老兵星数 ×1、隐蔽 4、压制 8、支援叫来的 16、诱饵弹 32、冲刺 / 急速射 64、载着人 128），同 Main/Rts/Net.lua
local REC = "<I2BBhhBBBBBB"

function Units.init(C)
  local RS = game:GetService("ReplicatedStorage")
  local D = C.D
  local V, CF, RGB = Vector3.new, CFrame.new, Color3.fromRGB
  local MAT = Enum.Material
  local max, min, sin, cos, pi, atan2 = math.max, math.min, math.sin, math.cos, math.pi, math.atan2
  local K = D.K
  local CYL, BALL = Enum.PartType.Cylinder, Enum.PartType.Ball
  local client = script.Parent.Parent
  local VD = require(RS:WaitForChild("VehDefs"))
  local AD = require(RS:WaitForChild("AirDefs"))
  local VM, AM = nil, nil
  pcall(function() VM = require(client:WaitForChild("VehModels", 10)) end)
  pcall(function() AM = require(client:WaitForChild("AirModels", 10)) end)

  local folder = Instance.new("Folder")
  folder.Name = "RtsUnits"
  folder.Parent = workspace
  -- 模板放在看不见的地方：客户端自己的 ReplicatedStorage 下面一个 WorldModel（AirModels 摆姿态要 BulkMoveTo，WorldModel 能用）
  local tplFolder = Instance.new("WorldModel")
  tplFolder.Name = "RtsUnitTemplates"
  tplFolder.Parent = RS

  local views = C.units

  ---------------------------------------------------------------- 模板：一型一份（已经缩好、记好静止位置）

  local function c3(t) return RGB(t[1], t[2], t[3]) end
  local function camoOf(nid)
    local n = C.nations[nid]
    local idx = (n and n.camo) or 1
    return D.CAMO[idx] or D.CAMO[1], idx
  end
  local TURRET_GROUPS = { turret = true, gun = true, rws = true, rwg = true, aps = true, kit = true }

  -- 一块零件缩 K 倍（MeshPart / 普通零件改 Size；FileMesh 的 SpecialMesh 另外缩 Scale；贴图的平铺也缩）
  local function shrink(p, k)
    p.Size = p.Size * k
    for _, ch in ipairs(p:GetChildren()) do
      if ch:IsA("SpecialMesh") then
        if ch.MeshType == Enum.MeshType.FileMesh then ch.Scale = ch.Scale * k end
        ch.Offset = ch.Offset * k
      elseif ch:IsA("Texture") then
        ch.StudsPerTileU *= k
        ch.StudsPerTileV *= k
      elseif ch:IsA("ParticleEmitter") or ch:IsA("Beam") or ch:IsA("Trail") or ch:IsA("Light") or ch:IsA("Smoke") or ch:IsA("Fire") or ch:IsA("Attachment") then
        ch:Destroy()
      end
    end
  end
  local function scaledCF(cf, k) return CF(cf.Position * k) * (cf - cf.Position) end

  -- 原有的地面车：VehModels 拼好摆成静止，记每块零件在车身 / 炮塔转轴里的位置
  local function tplVeh(mkey, camo)
    local d = VD.get(mkey)
    if not d or not VM then return nil end
    local M = VM.build(d, "def", nil, { base = camo.base, dark = camo.dark, light = camo.light })
    VM.pose(M, d)
    local tp = (M.tpiv or (d.turret and d.turret.pivot) or V()) * K
    local model = M.model
    local parts = {}
    for _, it in ipairs(M.parts) do
      local p, grp = it[1], it[2]
      if p and p.Parent then
        local rest = scaledCF(p.CFrame, K)
        local mx = max(p.Size.X, p.Size.Y, p.Size.Z) * K
        if mx < 0.1 then
          p:Destroy()
        else
          shrink(p, K)
          p.CastShadow = mx > 0.5
          local tur = TURRET_GROUPS[grp] == true and d.turret ~= nil
          parts[#parts + 1] = { p = p, rest = tur and (CF(tp):Inverse() * rest) or rest, tur = tur }
        end
      end
    end
    -- 模型里别的（灯、特效）
    for _, o in ipairs(model:GetDescendants()) do
      if o:IsA("ParticleEmitter") or o:IsA("Beam") or o:IsA("Trail") or o:IsA("Light") or o:IsA("Smoke") or o:IsA("Fire") then o:Destroy() end
    end
    return { model = model, parts = parts, tp = CF(tp), kind = "veh", h = (d.H or 7) * K }
  end

  -- 原有的飞机、直升机：AirModels 拼好（挂上默认那套弹）摆成静止；旋翼单独记（每帧转）；起落架记下来（飞着收起：藏掉）
  local function tplAir(mkey, camp)
    local d = AD.get(mkey)
    if not d or not AM then return nil end
    local load = nil
    pcall(function() load = AD.presetLoad(d) end)
    local M = AM.build(d, (camp == "east") and "atk" or "def", load)
    local model = M.model
    model.Parent = tplFolder
    pcall(function() AM.pose(M, CF(), { gear = 1, thr = 70, rpm = 1 }, 0, tplFolder) end)
    local parts = {}
    for _, it in ipairs(M.items) do
      local p = it.p
      if p and p.Parent and p.Transparency < 1 and it.kind ~= "ab" then
        local mx = max(p.Size.X, p.Size.Y, p.Size.Z) * K
        if mx < 0.08 then
          p:Destroy()
        else
          local e = { p = p }
          if it.kind == "r" and it.hub then
            -- 哪一副旋翼：spin1 主旋翼、spin2 第二副、spinT 尾桨
            local key = "spinT"
            local ok1, a1 = pcall(it.f, { spin1 = 1 })
            local ok2, a2 = pcall(it.f, { spin2 = 1 })
            if ok1 and a1 ~= 0 then key = "spin1" elseif ok2 and a2 ~= 0 then key = "spin2" end
            local dir = 1
            local okd, ad = pcall(it.f, { [key] = 1 })
            if okd and ad < 0 then dir = -1 end
            e.hub = scaledCF(it.hub, K)
            e.cf0 = scaledCF(it.cf0, K)
            e.spin, e.dir = key, dir
          else
            e.rest = scaledCF(p.CFrame, K)
            e.gear = it.tag == "gear"
          end
          shrink(p, K)
          p.CastShadow = mx > 0.4
          parts[#parts + 1] = e
        end
      elseif p and p.Parent then
        p:Destroy()
      end
    end
    for _, o in ipairs(model:GetDescendants()) do
      if o:IsA("ParticleEmitter") or o:IsA("Beam") or o:IsA("Trail") or o:IsA("Light") or o:IsA("Smoke") or o:IsA("Fire") then o:Destroy() end
    end
    return { model = model, parts = parts, kind = "air", heli = d.kind == "heli" }
  end

  ---------------------------------------------------------------- 自己拼的：步兵、采矿车、建设车、火箭炮

  local function mk(model, list, size, cf, color, mat, shape, grp, shadow)
    local p = Instance.new("Part")
    if shape then p.Shape = shape end
    p.Size, p.Color, p.Material = size, color, mat or MAT.SmoothPlastic
    p.Anchored, p.CanCollide, p.CanQuery, p.CanTouch = true, false, false, false
    p.TopSurface, p.BottomSurface = Enum.SurfaceType.Smooth, Enum.SurfaceType.Smooth
    p.CastShadow = shadow ~= false
    p.CFrame = cf
    p.Parent = model
    list[#list + 1] = { p = p, rest = cf, grp = grp }
    return p
  end
  local ALONG_Z = CFrame.Angles(0, pi / 2, 0)
  local SKIN = { RGB(224, 186, 150), RGB(198, 156, 118), RGB(160, 120, 88) }
  local UNIFORM = {
    west = { cloth = RGB(150, 140, 108), vest = RGB(112, 106, 80), helmet = RGB(128, 120, 92), boot = RGB(92, 76, 58) },
    east = { cloth = RGB(92, 102, 70), vest = RGB(72, 80, 56), helmet = RGB(80, 90, 62), boot = RGB(42, 40, 38) },
  }
  -- 特种兵：深色作战服、面罩
  local SF = { cloth = RGB(58, 60, 58), vest = RGB(44, 46, 44), helmet = RGB(50, 52, 50), boot = RGB(34, 32, 30) }
  local function tplInf(kind, camp, seed)
    local model = Instance.new("Model")
    model.Name = "inf_" .. kind
    local L = {}
    local u = UNIFORM[camp] or UNIFORM.west
    if kind == "sf" then u = SF end
    local skin = SKIN[(seed % #SKIN) + 1]
    if kind == "sf" then skin = RGB(40, 40, 40) end   -- 面罩
    local GUN = RGB(34, 34, 36)
    -- 腿（转轴在胯 y 0.86）
    mk(model, L, V(0.2, 0.84, 0.24), CF(-0.13, 0.44, 0), u.cloth, MAT.Fabric, nil, "legL")
    mk(model, L, V(0.2, 0.84, 0.24), CF(0.13, 0.44, 0), u.cloth, MAT.Fabric, nil, "legR")
    mk(model, L, V(0.22, 0.16, 0.3), CF(-0.13, 0.08, -0.03), u.boot, MAT.Rubber, nil, "legL")
    mk(model, L, V(0.22, 0.16, 0.3), CF(0.13, 0.08, -0.03), u.boot, MAT.Rubber, nil, "legR")
    -- 身子、背心、背包
    mk(model, L, V(0.52, 0.62, 0.3), CF(0, 1.17, 0), u.cloth, MAT.Fabric)
    mk(model, L, V(0.56, 0.42, 0.36), CF(0, 1.16, 0), u.vest, MAT.Fabric)
    mk(model, L, V(0.4, 0.44, 0.22), CF(0, 1.2, 0.27), u.vest:Lerp(RGB(0, 0, 0), 0.15), MAT.Fabric)
    -- 头、头盔
    mk(model, L, V(0.26, 0.28, 0.26), CF(0, 1.62, 0), skin, MAT.SmoothPlastic, BALL)
    mk(model, L, V(0.34, 0.2, 0.36), CF(0, 1.73, 0.01), u.helmet, MAT.Fabric, BALL)
    -- 胳膊（端着枪的姿势）
    mk(model, L, V(0.15, 0.5, 0.16), CF(-0.32, 1.2, -0.12) * CFrame.Angles(math.rad(-50), 0, math.rad(-10)), u.cloth, MAT.Fabric, nil, "arms")
    mk(model, L, V(0.15, 0.5, 0.16), CF(0.32, 1.2, -0.14) * CFrame.Angles(math.rad(-60), 0, math.rad(12)), u.cloth, MAT.Fabric, nil, "arms")
    if kind == "rifle" then
      mk(model, L, V(0.07, 0.11, 0.82), CF(0.08, 1.24, -0.42), GUN, MAT.Metal, nil, "arms")
      mk(model, L, V(0.06, 0.16, 0.1), CF(0.08, 1.14, -0.38), GUN, MAT.Metal, nil, "arms")
    elseif kind == "at" then
      mk(model, L, V(1.15, 0.2, 0.2), CF(0.22, 1.62, -0.05) * ALONG_Z, RGB(70, 78, 58), MAT.Metal, CYL, "arms")
      mk(model, L, V(0.22, 0.22, 0.3), CF(0.22, 1.62, -0.62), RGB(56, 60, 48), MAT.Metal, nil, "arms")
    elseif kind == "aa" then
      mk(model, L, V(1.0, 0.13, 0.13), CF(0.22, 1.66, -0.02) * CFrame.Angles(math.rad(14), 0, 0) * ALONG_Z, RGB(64, 70, 56), MAT.Metal, CYL, "arms")
      mk(model, L, V(0.12, 0.16, 0.2), CF(0.22, 1.6, -0.3), GUN, MAT.Metal, nil, "arms")
    elseif kind == "eng" then
      mk(model, L, V(0.34, 0.24, 0.18), CF(0.33, 0.82, -0.05), RGB(140, 126, 74), MAT.Metal)   -- 工具箱
      mk(model, L, V(0.07, 0.1, 0.6), CF(0.08, 1.2, -0.36), GUN, MAT.Metal, nil, "arms")
      mk(model, L, V(0.5, 0.12, 0.3), CF(0, 1.38, 0.28), RGB(200, 170, 70), MAT.SmoothPlastic)   -- 背上的黄条
    elseif kind == "mg" then
      -- 机枪手：长枪管、两脚架、弹链箱，背上一个弹药包
      mk(model, L, V(0.1, 0.14, 1.05), CF(0.08, 1.22, -0.52), GUN, MAT.Metal, nil, "arms")
      mk(model, L, V(0.16, 0.16, 0.22), CF(0.08, 1.12, -0.28), RGB(70, 74, 60), MAT.Metal, nil, "arms")
      mk(model, L, V(0.03, 0.26, 0.03), CF(0.0, 1.06, -0.92) * CFrame.Angles(math.rad(25), 0, 0), GUN, MAT.Metal, nil, "arms")
      mk(model, L, V(0.03, 0.26, 0.03), CF(0.16, 1.06, -0.92) * CFrame.Angles(math.rad(25), 0, 0), GUN, MAT.Metal, nil, "arms")
      mk(model, L, V(0.42, 0.34, 0.2), CF(0, 1.1, 0.3), u.vest:Lerp(RGB(0, 0, 0), 0.25), MAT.Fabric)
    elseif kind == "sniper" then
      -- 狙击手：吉利服（一层乱糟糟的草）、长枪、瞄准镜
      local g1, g2 = RGB(86, 92, 58), RGB(110, 104, 70)
      for k = 0, 5 do
        local a = k / 6 * 2 * math.pi
        mk(model, L, V(0.32, 0.5, 0.18), CF(math.cos(a) * 0.22, 1.14 + (k % 2) * 0.1, math.sin(a) * 0.16) * CFrame.Angles(0, -a, 0.3), (k % 2 == 0) and g1 or g2, MAT.LeafyGrass)
      end
      mk(model, L, V(0.4, 0.22, 0.42), CF(0, 1.78, 0.02), g2, MAT.LeafyGrass, BALL)
      mk(model, L, V(0.06, 0.09, 1.25), CF(0.08, 1.26, -0.62), RGB(52, 54, 44), MAT.Metal, nil, "arms")
      mk(model, L, V(0.08, 0.08, 0.34), CF(0.08, 1.36, -0.42) * ALONG_Z, GUN, MAT.Metal, CYL, "arms")
    elseif kind == "medic" then
      -- 卫生员：大背包（白色横条）、白臂章；手里一支短枪
      mk(model, L, V(0.46, 0.52, 0.26), CF(0, 1.18, 0.3), RGB(86, 90, 72), MAT.Fabric)
      mk(model, L, V(0.48, 0.1, 0.28), CF(0, 1.3, 0.31), RGB(222, 222, 216), MAT.Fabric)
      mk(model, L, V(0.17, 0.12, 0.18), CF(-0.32, 1.32, -0.08), RGB(222, 222, 216), MAT.Fabric, nil, "arms")
      mk(model, L, V(0.06, 0.09, 0.5), CF(0.08, 1.2, -0.32), GUN, MAT.Metal, nil, "arms")
    elseif kind == "mortar" then
      -- 迫击炮手：背着炮管（斜着）、底座板挂在包上
      mk(model, L, V(1.0, 0.16, 0.16), CF(0.05, 1.45, 0.3) * CFrame.Angles(0, 0, math.rad(62)), RGB(64, 70, 56), MAT.Metal, CYL)
      mk(model, L, V(0.42, 0.06, 0.42), CF(0, 1.0, 0.36), RGB(58, 60, 54), MAT.Metal, CYL)
      mk(model, L, V(0.06, 0.09, 0.5), CF(0.08, 1.2, -0.32), GUN, MAT.Metal, nil, "arms")
    elseif kind == "sf" then
      -- 特种兵：短枪带瞄具、夜视仪、胸挂、背上炸药包
      mk(model, L, V(0.07, 0.11, 0.62), CF(0.08, 1.24, -0.36), GUN, MAT.Metal, nil, "arms")
      mk(model, L, V(0.08, 0.09, 0.16), CF(0.08, 1.33, -0.32), RGB(20, 20, 22), MAT.Metal, nil, "arms")
      mk(model, L, V(0.18, 0.1, 0.12), CF(0, 1.8, -0.17), RGB(30, 30, 30), MAT.Metal)
      mk(model, L, V(0.06, 0.1, 0.06), CF(-0.05, 1.8, -0.25), RGB(70, 110, 80), MAT.Glass)
      mk(model, L, V(0.06, 0.1, 0.06), CF(0.05, 1.8, -0.25), RGB(70, 110, 80), MAT.Glass)
      mk(model, L, V(0.36, 0.24, 0.16), CF(0, 1.05, 0.28), RGB(96, 84, 58), MAT.Fabric)
    end
    return { model = model, parts = L, kind = "inf" }
  end

  local function wheel(model, L, x, y, z, dia, w, col)
    mk(model, L, V(w, dia, dia), CF(x, y, z), col, MAT.SmoothPlastic, CYL)
    mk(model, L, V(w + 0.02, dia * 0.5, dia * 0.5), CF(x + ((x > 0) and 0.01 or -0.01), y, z), RGB(150, 150, 146), MAT.Metal, CYL, nil, false)
  end
  local function tplHarv(camp, camo)
    local model = Instance.new("Model")
    model.Name = "harv"
    local L = {}
    local body = c3(camo.base)
    local dark = c3(camo.dark)
    local yel = RGB(206, 168, 64)
    local TIRE = RGB(30, 30, 32)
    mk(model, L, V(2.9, 0.55, 7.2), CF(0, 0.95, 0), RGB(54, 56, 58), MAT.Metal)
    for _, z in ipairs({ -2.5, 0.9, 2.6 }) do
      wheel(model, L, -1.45, 0.78, z, 1.56, 0.62, TIRE)
      wheel(model, L, 1.45, 0.78, z, 1.56, 0.62, TIRE)
    end
    mk(model, L, V(2.8, 1.0, 1.6), CF(0, 1.7, -2.6), body, MAT.Metal)   -- 发动机舱
    mk(model, L, V(1.5, 1.2, 1.4), CF(-0.62, 2.8, -2.55), body, MAT.Metal)   -- 驾驶室
    mk(model, L, V(1.52, 0.6, 1.42), CF(-0.62, 2.95, -2.55), RGB(42, 54, 62), MAT.Glass, nil, nil, false)
    mk(model, L, V(0.22, 1.1, 0.22), CF(0.9, 2.5, -2.2), RGB(60, 58, 56), MAT.Metal, CYL)   -- 排气管
    -- 车斗（黄色的边、阵营色的斗）
    mk(model, L, V(3.1, 1.5, 4.6), CF(0, 2.0, 1.05), body, MAT.Metal)
    mk(model, L, V(3.14, 0.22, 4.64), CF(0, 2.72, 1.05), yel, MAT.Metal)
    mk(model, L, V(2.7, 0.18, 4.2), CF(0, 2.6, 1.05), dark, MAT.Metal)
    -- 斗里的矿（装着才显示）
    mk(model, L, V(2.6, 0.8, 3.9), CF(0, 2.75, 1.05), RGB(206, 164, 72), MAT.Foil, BALL, "load")
    -- 前面的铲子（挖矿时上下动）
    mk(model, L, V(0.22, 0.22, 2.0), CF(-1.0, 1.6, -3.9) * CFrame.Angles(math.rad(-25), 0, 0), dark, MAT.Metal, nil, "arm")
    mk(model, L, V(0.22, 0.22, 2.0), CF(1.0, 1.6, -3.9) * CFrame.Angles(math.rad(-25), 0, 0), dark, MAT.Metal, nil, "arm")
    mk(model, L, V(2.6, 0.7, 0.9), CF(0, 1.05, -4.85), yel, MAT.Metal, nil, "arm")
    mk(model, L, V(2.6, 0.12, 0.5), CF(0, 0.72, -5.15), RGB(90, 88, 84), MAT.Metal, nil, "arm")
    return { model = model, parts = L, kind = "own", armPiv = CF(0, 1.9, -3.1) }
  end
  local function tplMcv(camp, camo)
    local model = Instance.new("Model")
    model.Name = "mcv"
    local L = {}
    local body = c3(camo.base)
    local dark = c3(camo.dark)
    local light = c3(camo.light)
    local TIRE = RGB(30, 30, 32)
    mk(model, L, V(3.4, 0.6, 10.2), CF(0, 1.05, 0), RGB(54, 56, 58), MAT.Metal)
    for _, z in ipairs({ -3.8, -2.2, 2.0, 3.6 }) do
      wheel(model, L, -1.65, 0.85, z, 1.7, 0.66, TIRE)
      wheel(model, L, 1.65, 0.85, z, 1.7, 0.66, TIRE)
    end
    mk(model, L, V(3.4, 1.6, 2.2), CF(0, 2.0, -4.0), body, MAT.Metal)   -- 驾驶室
    mk(model, L, V(3.42, 0.6, 1.0), CF(0, 2.4, -4.62), RGB(42, 54, 62), MAT.Glass, nil, nil, false)
    -- 背上折叠的「指挥中心」：两节方舱 + 收起的吊臂、天线
    mk(model, L, V(3.3, 2.0, 4.2), CF(0, 2.4, -0.6), light, MAT.Metal)
    mk(model, L, V(3.3, 1.6, 2.8), CF(0, 2.2, 3.2), body, MAT.Metal)
    mk(model, L, V(3.34, 0.16, 4.24), CF(0, 3.42, -0.6), dark, MAT.DiamondPlate)
    for _, x in ipairs({ -1.25, 1.25 }) do
      mk(model, L, V(0.3, 0.3, 6.6), CF(x, 3.7, 0.4), RGB(196, 160, 60), MAT.Metal)
    end
    mk(model, L, V(0.12, 2.4, 0.12), CF(1.3, 4.6, 3.6), RGB(70, 72, 72), MAT.Metal, nil, nil, false)
    mk(model, L, V(0.9, 0.08, 0.9), CF(-0.9, 3.55, 3.2), RGB(210, 210, 206), MAT.SmoothPlastic, CYL)
    return { model = model, parts = L, kind = "own" }
  end
  -- 火箭炮：grad（冰雹，6 × 6 卡车 + 40 管）、phl03（03 式，8 × 8 + 12 管）；发射架跟着炮塔转
  local function tplRocket(which, camo)
    local model = Instance.new("Model")
    model.Name = which
    local L = {}
    local body = c3(camo.base)
    local dark = c3(camo.dark)
    local TIRE = RGB(30, 30, 32)
    local big = which == "phl03"
    local len = big and 8.4 or 5.4
    mk(model, L, V(2.4, 0.5, len), CF(0, 0.9, 0), RGB(52, 54, 52), MAT.Metal)
    local axles = big and { -3.2, -1.9, 1.6, 2.9 } or { -1.9, 0.6, 1.8 }
    for _, z in ipairs(axles) do
      wheel(model, L, -1.15, 0.72, z, 1.36, 0.5, TIRE)
      wheel(model, L, 1.15, 0.72, z, 1.36, 0.5, TIRE)
    end
    local cz = -len / 2 + 1.0
    mk(model, L, V(2.4, 1.4, 1.9), CF(0, 1.85, cz), body, MAT.Metal)
    mk(model, L, V(2.42, 0.5, 0.8), CF(0, 2.2, cz - 0.6), RGB(42, 54, 62), MAT.Glass, nil, nil, false)
    -- 发射架：转台 + 管子（炮塔组：转轴在转台中心）
    local pz = big and 1.2 or 0.9
    mk(model, L, V(1.8, 0.4, 1.8), CF(0, 1.4, pz), dark, MAT.Metal, nil, "tur")
    local rows, cols, d = 4, 10, 0.2
    if big then rows, cols, d = 3, 4, 0.48 end
    local tubeLen = big and 5.6 or 3.0
    local elev = CFrame.Angles(math.rad(16), 0, 0)
    local base = CF(0, 2.2 + (big and 0.6 or 0.3), pz) * elev
    mk(model, L, V(cols * d + 0.2, rows * d + 0.2, tubeLen * 0.6), base * CF(0, 0, 0.1), dark, MAT.Metal, nil, "tur")
    for r = 1, rows do
      for c = 1, cols do
        local x = (c - (cols + 1) / 2) * d
        local y = (r - (rows + 1) / 2) * d
        mk(model, L, V(tubeLen, d * 0.92, d * 0.92), base * CF(x, y, 0) * ALONG_Z, (r + c) % 2 == 0 and body or body:Lerp(RGB(0, 0, 0), 0.12), MAT.Metal, CYL, "tur", false)
      end
    end
    return { model = model, parts = L, kind = "own", tp = CF(0, 0, pz) }
  end

  ---------------------------------------------------------------- 模板缓存、克隆

  local tpls = {}
  local function template(v)
    local camp = v.camp or C.campOf(v.owner)
    local camo, ci = camoOf(v.owner)
    if v.camp and not C.nations[v.owner or -1] then
      ci = D.CAMPS[camp] and D.CAMPS[camp].camo or 1
      camo = D.CAMO[ci]
    end
    -- 首都科技树的装备代际：这一国这一槽第几代就用那一代的型号
    local gen = v.gen or (C.nations[v.owner or -1] and C.nations[v.owner].gen) or nil
    local mkey, src = D.modelOf(v.key, camp, v.id, gen)
    local key
    if v.def.model:sub(1, 4) == "inf:" then
      key = "inf/" .. v.def.model .. "/" .. camp .. "/" .. (v.id % 3)
    else
      key = tostring(mkey) .. "/" .. camp .. "/" .. ci
    end
    local t = tpls[key]
    if t then return t end
    local ok, res = pcall(function()
      if src == "veh" then return tplVeh(mkey, camo)
      elseif src == "air" then return tplAir(mkey, camp)
      elseif mkey == "harv" then return tplHarv(camp, camo)
      elseif mkey == "mcv" then return tplMcv(camp, camo)
      elseif mkey == "grad" or mkey == "phl03" then return tplRocket(mkey, camo)
      elseif string.sub(mkey, 1, 4) == "inf:" then return tplInf(string.sub(mkey, 5), camp, v.id)
      end
      return nil
    end)
    if not ok then C.showError("单位模型 " .. tostring(mkey) .. "：" .. tostring(res)) res = nil end
    if not res then
      -- 兜底：一个方块
      local model = Instance.new("Model")
      local L = {}
      mk(model, L, V(2.4, 1.4, 4.2), CF(0, 0.9, 0), c3(camo.base), MAT.Metal)
      res = { model = model, parts = L, kind = "own" }
    end
    -- 给每块零件编号（克隆以后按名字找回来）
    for i, e in ipairs(res.parts) do e.p.Name = "p" .. i end
    res.model.Parent = tplFolder
    tpls[key] = res
    return res
  end

  -- 静止的样子（建造卡、选中面板的 3D 小图）：克隆模板、按记下的位置摆好
  local function restPose(t, m)
    local byName = {}
    for _, ch in ipairs(m:GetChildren()) do byName[ch.Name] = ch end
    for i, e in ipairs(t.parts) do
      local p = byName["p" .. i]
      if p then
        if t.kind == "veh" then
          p.CFrame = e.tur and (t.tp * e.rest) or e.rest
        elseif t.kind == "air" then
          if e.hub then p.CFrame = e.hub * e.cf0 else p.CFrame = e.rest end
          if e.gear then p.Transparency = 0 end
        else
          p.CFrame = e.rest
          if e.grp == "load" then p.Transparency = 1 end
        end
      end
    end
  end
  function C.unitPreview(key, camp, uid, gen)
    local def = D.U[key]
    if not def then return nil end
    local v = { id = uid or 0, key = key, def = def, owner = camp and -1 or C.you, camp = camp, gen = gen }
    if not camp then v.owner = C.you end
    local t = template(v)
    local m = t.model:Clone()
    restPose(t, m)
    return m
  end

  local function instance(v)
    local t = template(v)
    local m = t.model:Clone()
    local byName = {}
    for _, ch in ipairs(m:GetChildren()) do byName[ch.Name] = ch end
    local list = {}
    for i, e in ipairs(t.parts) do
      local p = byName["p" .. i]
      if p then list[#list + 1] = { p = p, e = e } end
    end
    m.Parent = folder
    v.model, v.parts, v.tpl = m, list, t
  end

  ---------------------------------------------------------------- 快照

  local function newView(id, ut, own)
    local key = D.U_LIST[ut]
    if not key then return nil end
    local v = { id = id, key = key, def = D.U[key], owner = own, samples = {}, hp = 1, fl = 0, born = os.clock(), anim = math.random() * 10 }
    views[id] = v
    instance(v)
    C.emit("unitNew", v)
    return v
  end
  function C.unitGone(id, fade)
    local v = views[id]
    if not v then return end
    views[id] = nil
    C.sel[id] = nil
    if v.ring then v.ring:Destroy() end
    if v.model then
      if fade then
        local m = v.model
        task.delay(0.6, function() m:Destroy() end)
        for _, it in ipairs(v.parts) do it.p.Transparency = 0.5 end
      else
        v.model:Destroy()
      end
    end
    C.emit("unitGone", v)
  end
  function C.onSnap(s)
    if type(s) ~= "string" or #s < 8 then return end
    if C.scene ~= "match" then return end   -- 在首都（看客没点观战）：不画沙盘上的单位
    local ts, n, nh, pos = string.unpack("<fI2I2", s)
    if ts >= C.srvT then
      C.srvT = ts
      C.srvClock = os.clock()
    end
    for _ = 1, n do
      local id, ut, own, x8, z8, alt2, yw, tw, hp, fl, st
      id, ut, own, x8, z8, alt2, yw, tw, hp, fl, st, pos = string.unpack(REC, s, pos)
      local v = views[id]
      if v and (v.key ~= D.U_LIST[ut] or v.owner ~= own) then
        C.unitGone(id)
        v = nil
      end
      if not v then v = newView(id, ut, own) end
      if v then
        local smp = v.samples
        local x, z = x8 / 8, z8 / 8
        local yaw = yw / 256 * 2 * pi
        local ty = tw / 256 * 2 * pi
        local last = smp[#smp]
        -- 停了一阵又动：先补一个停着的点（不然从很久以前的位置滑过来）
        if last and ts - last.t > 0.25 then
          smp[#smp + 1] = { t = ts - 0.1, x = last.x, z = last.z, alt = last.alt, yaw = last.yaw, ty = last.ty }
        end
        smp[#smp + 1] = { t = ts, x = x, z = z, alt = alt2 / 2, yaw = yaw, ty = ty }
        while #smp > 8 do table.remove(smp, 1) end
        v.hp = hp / 255
        v.fl = fl
        -- 第二组状态位
        local rank = st % 4
        if v.rank ~= nil and rank > v.rank and v.owner == C.you then C.emit("rankUp", v, rank) end
        v.rank = rank
        v.camo = (st // 4) % 2 == 1
        v.sup = (st // 8) % 2 == 1
        v.temp = (st // 16) % 2 == 1
        v.flares = (st // 32) % 2 == 1
        v.buff = (st // 64) % 2 == 1
        v.loaded = (st // 128) % 2 == 1
      end
    end
    for _ = 1, nh do
      local id
      id, pos = string.unpack("<I2", s, pos)
      C.unitGone(id, true)
    end
  end

  -- 插值：渲染时间 = 服务器现在 − 0.12 秒
  local function lerpAng(a, b, t)
    local d = (b - a + pi) % (2 * pi) - pi
    return a + d * t
  end
  local function sampleAt(v, rt)
    local smp = v.samples
    local n = #smp
    if n == 0 then return nil end
    if rt <= smp[1].t then return smp[1] end
    for i = n - 1, 1, -1 do
      local a, b = smp[i], smp[i + 1]
      if rt >= a.t then
        if rt >= b.t then return b end
        local t = (rt - a.t) / max(1e-3, b.t - a.t)
        return { x = a.x + (b.x - a.x) * t, z = a.z + (b.z - a.z) * t, alt = a.alt + (b.alt - a.alt) * t, yaw = lerpAng(a.yaw, b.yaw, t), ty = lerpAng(a.ty, b.ty, t) }
      end
    end
    return smp[n]
  end
  -- 给别的模块：单位现在画在哪（Fx 的炮口、UI 的血条）
  function C.unitPos(id)
    local v = views[id]
    if not v or not v.cur then return nil end
    return v.cur.p, v
  end

  ---------------------------------------------------------------- 每帧摆

  local plist, clist = {}, {}
  C.step("units", 30, function(dt)
    if not C.map then return end
    local map = C.map
    local rt = C.serverNow() - 0.12
    local np = 0
    for _, v in pairs(views) do
      local s = sampleAt(v, rt)
      if s then
        local def = v.def
        local gy = map.surfaceY(s.x, s.z)
        local base
        if def.air then
          local y = gy + s.alt
          -- 直升机：往前飞低头、转弯压坡度（看速度、转向的变化）
          local prev = v.cur
          local vx, vz = 0, 0
          if prev and dt > 0 then vx, vz = (s.x - prev.x) / dt, (s.z - prev.z) / dt end
          local fwd = -(vx * -sin(s.yaw) + vz * -cos(s.yaw))
          local dyaw = prev and lerpAng(0, s.yaw - (prev.yaw or s.yaw), 1) or 0
          v.bank = (v.bank or 0) + (math.clamp(-dyaw / max(dt, 1e-3) * 0.25, -0.5, 0.5) - (v.bank or 0)) * min(1, dt * 4)
          local pitchA = def.air == "heli" and math.clamp(fwd * 0.012, -0.25, 0.25) or 0
          base = CF(s.x, y, s.z) * CFrame.Angles(0, s.yaw, 0) * CFrame.Angles(pitchA, 0, v.bank)
          v.cur = { x = s.x, z = s.z, yaw = s.yaw, p = V(s.x, y, s.z) }
        else
          -- 地面：按前后左右四点的高度歪
          local fx, fz = -sin(s.yaw), -cos(s.yaw)
          local L = (def.radius or 2) * 0.8
          local hf = map.surfaceY(s.x + fx * L, s.z + fz * L)
          local hb = map.surfaceY(s.x - fx * L, s.z - fz * L)
          local hl = map.surfaceY(s.x - fz * L * 0.6, s.z + fx * L * 0.6)
          local hr = map.surfaceY(s.x + fz * L * 0.6, s.z - fx * L * 0.6)
          local pitchA = atan2(hf - hb, 2 * L)
          local rollA = atan2(hr - hl, 1.2 * L)
          local y = (hf + hb + hl + hr) / 4
          if def.armor == "inf" then
            pitchA, rollA, y = 0, 0, gy
            -- 被机枪压制：蹲下、往前趴一点
            if v.sup then y -= 0.32 pitchA = -0.28 end
          end
          base = CF(s.x, y, s.z) * CFrame.Angles(0, s.yaw, 0) * CFrame.Angles(pitchA, 0, -rollA)
          v.cur = { x = s.x, z = s.z, yaw = s.yaw, p = V(s.x, y, s.z) }
        end
        -- 隐蔽：自己这边的画成半透明（看得出在隐蔽）；被侦察到的敌人淡一点
        local camoK = v.camo and ((C.rel(v.owner) == "enemy") and 0.35 or 0.6) or 0
        if v.camoK ~= camoK then
          v.camoK = camoK
          for _, it in ipairs(v.parts) do it.p.LocalTransparencyModifier = camoK end
        end
        -- 有没有动（没动、没动画的车跳过：省 BulkMoveTo）
        local moved = (v.lastBase == nil) or (v.lastBase.Position - base.Position).Magnitude > 0.005 or v.lastTy ~= s.ty or v.lastYaw ~= s.yaw
        local animated = (v.tpl.kind == "air") or (def.armor == "inf" and (v.fl % 2) == 1) or (def.harvester)
        if moved or animated or v.forcePose then
          v.forcePose = false
          v.lastBase, v.lastTy, v.lastYaw = base, s.ty, s.yaw
          local t = v.tpl
          local relTy = lerpAng(0, s.ty - s.yaw, 1)
          if t.kind == "veh" then
            local tb = base * t.tp * CFrame.Angles(0, relTy, 0)
            for _, it in ipairs(v.parts) do
              np += 1
              plist[np] = it.p
              clist[np] = (it.e.tur and tb or base) * it.e.rest
            end
          elseif t.kind == "air" then
            v.anim += dt
            local landed = (v.fl % 32) >= 16
            local spin = v.anim * (t.heli and 24 or 0)
            for _, it in ipairs(v.parts) do
              local e = it.e
              np += 1
              plist[np] = it.p
              if e.hub then
                local a = spin * e.dir * ((e.spin == "spinT") and 2.6 or 1)
                clist[np] = base * e.hub * CFrame.Angles(0, a, 0) * e.cf0
              else
                clist[np] = base * e.rest
                if e.gear then
                  local want = landed and 0 or 1
                  if it.p.Transparency ~= want then it.p.Transparency = want end
                end
              end
            end
          elseif t.kind == "inf" then
            local moving = (v.fl % 2) == 1
            v.anim += dt * (moving and 7.5 or 0)
            local sw = moving and sin(v.anim) * 0.55 or 0
            local hip = CF(0, 0.86, 0)
            for _, it in ipairs(v.parts) do
              local e = it.e
              np += 1
              plist[np] = it.p
              local g = e.grp
              if g == "legL" then clist[np] = base * hip * CFrame.Angles(sw, 0, 0) * hip:Inverse() * e.rest
              elseif g == "legR" then clist[np] = base * hip * CFrame.Angles(-sw, 0, 0) * hip:Inverse() * e.rest
              else clist[np] = base * e.rest end
            end
          else
            -- 自己拼的车：火箭炮的发射架转；采矿车的铲子挖矿时上下、斗里的矿装着才看得见
            local tb = t.tp and (base * t.tp * CFrame.Angles(0, relTy, 0) * t.tp:Inverse()) or base
            local digging = (v.fl % 16) >= 8
            local loaded = (v.fl % 8) >= 4
            v.anim += dt
            local armA = digging and (sin(v.anim * 3.2) * 0.25 - 0.1) or 0
            for _, it in ipairs(v.parts) do
              local e = it.e
              np += 1
              plist[np] = it.p
              local g = e.grp
              if g == "tur" then clist[np] = tb * e.rest
              elseif g == "arm" and t.armPiv then clist[np] = base * t.armPiv * CFrame.Angles(armA, 0, 0) * t.armPiv:Inverse() * e.rest
              else
                clist[np] = base * e.rest
                if g == "load" then
                  local want = loaded and 0 or 1
                  if it.p.Transparency ~= want then it.p.Transparency = want end
                end
              end
            end
          end
        end
        -- 选中圈
        if v.ring then
          v.ring.CFrame = CF(s.x, gy + 0.15, s.z) * CFrame.Angles(0, 0, pi / 2)
          -- 环宽跟着镜头远近：屏幕上一直两三个像素（拉远了不断、拉近了不粗）
          local a = v.ringA
          if a then
            local w = math.clamp((C.camDist or 170) * 0.0016, 0.08, a.Radius * 0.35)
            if math.abs(w - (v.ringW or 0)) > 0.01 then v.ringW = w a.InnerRadius = a.Radius - w end
          end
        end
      end
    end
    if np > 0 then
      for i = np + 1, #plist do plist[i] = nil clist[i] = nil end
      workspace:BulkMoveTo(plist, clist, Enum.BulkMoveMode.FireCFrameChanged)
    end
  end)

  ---------------------------------------------------------------- 选中圈

  -- 细圆环（CylinderHandleAdornment 挖空 InnerRadius），挂在一块看不见的薄片上跟着单位走；
  -- 原来是一张半透明的实心圆盘，从上往下看像桌游棋子的底座。真机不认 InnerRadius 时退回老的圆盘
  function C.setRing(v, on, color)
    if on then
      if not v.ring then
        local r = Instance.new("Part")
        r.Shape = CYL
        local d = (v.def.radius or 1) * 2.4 + 0.6
        r.Size = V(0.08, d, d)
        r.Anchored, r.CanCollide, r.CanQuery, r.CanTouch, r.CastShadow = true, false, false, false, false
        r.Material = MAT.SmoothPlastic
        r.Transparency = 1
        v.ringA, v.ringW = nil, nil
        local ok = pcall(function()
          local a = Instance.new("CylinderHandleAdornment")
          a.Radius = d / 2
          local w = math.clamp((C.camDist or 170) * 0.0016, 0.08, d / 2 * 0.35)
          a.InnerRadius = d / 2 - w
          a.Height = 0.05
          a.CFrame = CFrame.Angles(0, pi / 2, 0)   -- 圆柱轴从 Z 转到薄片的 X（薄片又横着放，轴朝上）
          a.Transparency = 0.12
          a.Adornee = r
          a.Parent = r
          v.ringA, v.ringW = a, w
        end)
        if not ok then
          for _, c in ipairs(r:GetChildren()) do c:Destroy() end
          v.ringA, v.ringW = nil, nil
          r.Transparency = 0.35
        end
        r.Parent = folder
        v.ring = r
      end
      if v.ringA then v.ringA.Color3 = color or C.Theme.C.GOOD else v.ring.Color = color or C.Theme.C.GOOD end
    elseif v.ring then
      v.ring:Destroy()
      v.ring, v.ringA = nil, nil
    end
  end

  -- 被打掉：车留一个烧黑的残骸（歪一点、冒烟，十几秒后沉下去）；步兵倒下、淡掉；飞机掉下去
  function C.unitDied(e)
    local v = views[e.id]
    if not v then return end
    views[e.id] = nil
    C.sel[e.id] = nil
    if v.ring then v.ring:Destroy() v.ring, v.ringA = nil, nil end
    C.emit("unitGone", v)
    local m = v.model
    if not m then return end
    local TS = game:GetService("TweenService")
    local def = v.def
    local base = v.lastBase or CF(e.x, C.map and C.map.surfaceY(e.x, e.z) or 24, e.z)
    if def.armor == "inf" then
      local pivot = base
      local fall = pivot * CFrame.Angles(math.rad(85), 0, 0) * pivot:Inverse()
      for _, it in ipairs(v.parts) do
        local p = it.p
        pcall(function()
          TS:Create(p, TweenInfo.new(0.5, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { CFrame = fall * p.CFrame }):Play()
          TS:Create(p, TweenInfo.new(1.5, Enum.EasingStyle.Linear, Enum.EasingDirection.In, 0, false, 2.5), { Transparency = 1 }):Play()
        end)
      end
      task.delay(4.2, function() m:Destroy() end)
      return
    end
    local tilt = CFrame.Angles((math.random() - 0.5) * 0.25, 0, (math.random() - 0.5) * 0.3)
    local gy = C.map and C.map.surfaceY(e.x, e.z) or base.Position.Y
    local drop = def.air and (base.Position.Y - gy) or 0
    local rel = base * tilt * CF(0, -drop, 0) * base:Inverse()
    for _, it in ipairs(v.parts) do
      local p = it.p
      pcall(function()
        TS:Create(p, TweenInfo.new(def.air and 1.1 or 0.25, def.air and Enum.EasingStyle.Quad or Enum.EasingStyle.Linear, Enum.EasingDirection.In),
          { CFrame = rel * p.CFrame, Color = p.Color:Lerp(RGB(24, 22, 20), 0.78) }):Play()
      end)
    end
    -- 残骸冒烟
    local sp = Instance.new("Part")
    sp.Size, sp.Transparency = V(0.2, 0.2, 0.2), 1
    sp.Anchored, sp.CanCollide, sp.CanQuery, sp.CanTouch = true, false, false, false
    sp.CFrame = CF(e.x, gy + 1.5, e.z)
    sp.Parent = m
    local pe = Instance.new("ParticleEmitter")
    pe.Texture = "rbxasset://textures/particles/explosion01_smoke_main.dds"
    pe.Rate = 5
    pe.Lifetime = NumberRange.new(2.5, 4)
    pe.Speed = NumberRange.new(1.5, 3)
    pe.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.8), NumberSequenceKeypoint.new(1, 4) })
    pe.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.35), NumberSequenceKeypoint.new(1, 1) })
    pe.Color = ColorSequence.new(RGB(40, 38, 36))
    pe.Parent = sp
    local fire = Instance.new("Fire")
    fire.Size, fire.Heat = 1.6, 3
    fire.Parent = sp
    task.delay(6, function() if fire.Parent then fire.Enabled = false end end)
    task.delay(12, function() pe.Enabled = false end)
    task.delay(16, function()
      for _, it in ipairs(v.parts) do
        local p = it.p
        pcall(function() TS:Create(p, TweenInfo.new(3), { CFrame = p.CFrame * CF(0, -3, 0), Transparency = 1 }):Play() end)
      end
      task.delay(3.2, function() m:Destroy() end)
    end)
  end

  -- 新一局 / 回首都：清掉
  C.on("matchStart", function()
    for id in pairs(views) do C.unitGone(id) end
    table.clear(views)
  end)
  C.on("scene", function(s)
    if s ~= "match" then
      for id in pairs(views) do C.unitGone(id) end
      table.clear(views)
    end
  end)
end

return Units

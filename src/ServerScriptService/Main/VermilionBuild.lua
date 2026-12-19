--!native
--!optimize 2
-- 全面大战场：《赤桥雪谷》（MapVermilion.lua）开服时摆的东西，和它们怎么跟仗互相作用
--   用户 12-19：「codex 做了个 100 多 mb 的地图模型，你给我想办法一比一把这个 blender 变成我的游戏地图」
--   「整个地图各个维度的交互逻辑都给我做出来」
--   ① 建筑、桥、采石场、农庄、掩体、车场（VermilionMeta.objs，三百来件）：每件一个整栋流进流出的模型——
--      看得见的是导入的原网格（models/vermilion/vermilion_town.glb、vermilion_sites.glb → ReplicatedStorage.Imported.Bld.vpt / vps，
--      一件一两块，照元数据的中心、大小摆），不参与碰撞；挡车、挡人、挡炮弹的是看不见的碰撞体（照 codex 的 Roblox 版里参与碰撞的
--      那些零件：墙、屋顶、墩、台；窗框、栏杆这些小件不要）。没导入模型时碰撞体自己显出来（方盒房子），照样能打
--   ② 房子能炸塌（民房、教堂、钟楼、谷仓、风车、工棚，一百九十多座）：模型带 BldBase / BldSize，Battle.lua 按占地算血量——
--      掉到一半多着火、打光了塌成废墟，新一局复原；塌了的房子不再挡电脑车的视线（属性 CityIdx → Map.BLD_DOWN）
--   ③ 三座桥能炸断（Config.Battle.bridge）：主要靠炸弹。断了以后：整座桥的网格收起来，换成一堆残骸（墩、台还立着，桥面一段段
--      挂在墩上 / 掉进河里）；Map.BRIDGE_DOWN[编号] 记上——桥面不再算地面（车开不上去：下面是深水），电脑车的寻路把这一块重算
--      （Nav.lua G.navPatch），正在桥上的车跟着桥一起毁；workspace 属性 VpBridgeDown（"1,3"）、VpBridgeHp（"100,62,0"）告诉客户端
--      （Client/VermilionView.lua：本机的 Map.BRIDGE_DOWN、小地图上的桥）。新一局修好
--   ④ 大石头（VermilionFlora 的散布表里最窄处 3.5 米以上的，四千七百来块）：摆看不见的碰撞体（导入了 vermilion_flora.glb 就用
--      石头自己的网格，没导入用方块）；画面在客户端
--   ⑤ 路灯（镇上两条河边步道、钢桥四角、石灰窑，75 盏）：天黑了亮（属性 VpLamps）
--   树、灌木、电线杆不在这里：只在客户端画（VermilionView.lua），谁倒了由 Trees.lua 同步
local RS = game:GetService("ReplicatedStorage")
local SS = game:GetService("ServerStorage")
local CS = game:GetService("CollectionService")
local Map = require(RS:WaitForChild("Map"))

local VermilionBuild = {}

local V, CF, RGB, MAT = Vector3.new, CFrame.new, Color3.fromRGB, Enum.Material
local fromO = CFrame.fromOrientation
local abs, max, min, floor, sqrt = math.abs, math.max, math.min, math.floor, math.sqrt
local CYL = Enum.PartType.Cylinder

-- 没导入模型时碰撞体自己显出来的颜色（按这一件的主材质；斜着的板是屋顶）
local FB_COL = { Cobblestone = RGB(150, 141, 128), Concrete = RGB(212, 200, 178), Metal = RGB(98, 102, 106), WoodPlanks = RGB(126, 94, 64), Brick = RGB(150, 86, 64) }
local FB_ROOF = RGB(146, 70, 52)
local FKEY = { t = "vpt", s = "vps" }
local KFOLD = { bridge = "Bridges", town = "Town", works = "Works", farm = "Farm", road = "Road", cover = "Cover", depot = "Depots" }
-- 桥断了以后残骸的样子：墩台、桥面各用什么颜色材质
local BR_LOOK = {
  viaduct = { pier = RGB(151, 143, 130), pierMat = "Cobblestone", deck = RGB(132, 126, 116), deckMat = "Cobblestone" },
  truss = { pier = RGB(196, 180, 150), pierMat = "Concrete", deck = RGB(118, 112, 104), deckMat = "Concrete", beam = RGB(170, 40, 30) },
  causeway = { pier = RGB(140, 130, 116), pierMat = "Cobblestone", deck = RGB(128, 98, 66), deckMat = "WoodPlanks", pile = RGB(104, 78, 54) },
}

local function mat(name) return MAT[name] or MAT.Concrete end

function VermilionBuild.build(World, root, G)
  local META = require(RS:WaitForChild("VermilionMeta"))
  local FL = require(RS:WaitForChild("VermilionFlora"))
  local Config = G.Config or require(RS:WaitForChild("Config"))
  local TURN = CFrame.new()
  pcall(function() TURN = require(RS:WaitForChild("ImportTurn", 5)).TURN end)
  local function folder(name, parent)
    local f = Instance.new("Folder")
    f.Name = name
    f.Parent = parent
    return f
  end
  local sf = folder("Vermilion", root)
  local imp = RS:FindFirstChild("Imported")
  local impB = imp and imp:FindFirstChild("Bld")
  local impS = imp and imp:FindFirstChild("Scenery")
  local SRC = { t = impB and impB:FindFirstChild("vpt"), s = impB and impB:FindFirstChild("vps") }
  local info = { objs = 0, meshes = 0, missing = 0, colliders = 0, blds = 0, rocks = 0, rockMesh = 0, lamps = 0, linked = 0 }
  G.vpInfo = info

  -- 12-19 晚：直接沿用 codex 的 Roblox 工程（用户「codex 直接做了一个 roblox 版本的，你直接沿用那个吧」）——地点文件是拿 codex 的
  --   VermilionPass_Ready.rbxl 当底并出来的（tools/build.luau codex=…）：Workspace.VermilionPass 里是 codex 用零件拼的整张地图
  --   （缩到了游戏的比例，零件都不碰撞、不挡射线，只管看），进游戏以后他的客户端脚本再把内嵌的高精度模型换上去。
  --   这里照旧摆自己的碰撞盒、照旧管炸塌 / 断桥（碰撞盒本来就是照 codex 这些零件量的），只是：
  --   · 不摆导入的网格（没有）、碰撞盒全透明——看得见的是 codex 的零件
  --   · 每一件按名字对上 codex 的两组零件（<类> 文件夹里挡的那一组、Trim 里细的那一组）：这一件炸塌 / 这座桥断了，那两组收进
  --     ServerStorage（客户端上就没了），新一局放回去；哪几件塌着写在 workspace 属性 VpBldDown 上，客户端照它把盖着这一件的
  --     高精度模型也收掉（VermilionView.lua）
  local codexMap = workspace:FindFirstChild("VermilionPass")
  local CODEX = codexMap ~= nil and codexMap:IsA("Model")
  G.vpCodex = CODEX
  local CFOLD = { bridge = "Bridges", town = "Village", farm = "Farm", works = "Works", road = "Roadside", cover = "Cover", depot = "Spawns", flag = "Objectives" }
  local store = SS:FindFirstChild("VpStore") or Instance.new("Folder")
  store.Name = "VpStore"
  store.Parent = SS
  local linked = {}     -- [自己的模型] = { { codex 的实例, 它原来的父级 }, … }
  local function setLinked(m, down)
    local list = linked[m]
    if not list then return end
    for _, e in ipairs(list) do
      e[1].Parent = down and store or e[2]
    end
  end
  local function syncDown()
    local t = {}
    for ci in pairs(Map.BLD_DOWN or {}) do t[#t + 1] = ci end
    table.sort(t)
    for i, v in ipairs(t) do t[i] = tostring(v) end
    pcall(function() workspace:SetAttribute("VpBldDown", table.concat(t, ",")) end)
  end
  if CODEX then
    pcall(function() workspace:SetAttribute("VpCodex", true) end)
    -- 房子塌了 / 新一局立回去（Battle.lua 调）
    local prev = G.onBldDown
    G.onBldDown = function(m, down)
      if prev then prev(m, down) end
      setLinked(m, down)
      syncDown()
    end
    syncDown()
  end
  G.vpLinked = linked   -- 测试用

  ---------------------------------------------------------------- ① ② 建筑、桥、掩体
  local folders = {}
  local models = {}        -- [件的序号] = Model
  local bridgeObj = {}     -- [桥的编号] = { o 元数据, m 模型 }
  for oi, o in ipairs(META.objs) do
    local f = folders[o.k]
    if not f then
      f = folder(KFOLD[o.k] or o.k, sf)
      folders[o.k] = f
    end
    local m = Instance.new("Model")
    m.Name = "VP_" .. oi
    local p1 = o.p[1]
    -- Bld：这一件的网格在 ReplicatedStorage.Imported.Bld 的哪个文件夹里（远景替身 FarLod.lua 照它找同名的网格摆；Battle.lua 只看有没有）
    m:SetAttribute("Bld", FKEY[p1 and p1[1] or "s"])
    m:SetAttribute("VpObj", oi)
    m:SetAttribute("VpKind", o.k)
    local got = 0
    for _, p in ipairs(o.p) do
      local src = SRC[p[1]]
      local s0 = src and src:FindFirstChild("B_" .. FKEY[p[1]] .. "__" .. p[2])
      if s0 and s0:IsA("BasePart") then
        local mp = s0:Clone()
        mp.Anchored = true
        mp.CanCollide, mp.CanQuery, mp.CanTouch = false, false, false   -- 网格不参与碰撞（窗洞、门洞会卡人）：下面的碰撞体管
        mp.Size = V(p[6], p[7], p[8])
        mp.CFrame = CF(p[3], p[4], p[5]) * TURN
        mp.Material = mat(p[9])
        mp.CastShadow = true
        mp.Parent = m
        got += 1
      else
        info.missing += 1
      end
    end
    info.meshes += got
    if CODEX then   -- codex 给这一件摆的零件：按名字对
      local list = {}
      local fname = CFOLD[o.k]
      local cf0 = fname and codexMap:FindFirstChild(fname)
      local a = cf0 and cf0:FindFirstChild(o.n)
      local trim = codexMap:FindFirstChild("Trim")
      local b = (trim and fname) and trim:FindFirstChild(fname .. " | " .. o.n) or nil
      if a then list[#list + 1] = { a, a.Parent } end
      if b then list[#list + 1] = { b, b.Parent } end
      if #list > 0 then
        linked[m] = list
        info.linked += 1
      end
    end
    local shown = got == 0 and not CODEX   -- 没导入：碰撞体自己显出来（用 codex 的工程时看得见的是他的零件，碰撞体一直透明）
    local matA = mat(p1 and p1[9] or "Concrete")
    local colA = FB_COL[p1 and p1[9] or "Concrete"] or FB_COL.Concrete
    for _, c in ipairs(o.c) do
      local bx = Instance.new("Part")
      if c[1] == 1 then bx.Shape = CYL end
      bx.Name = "Collision"
      bx.Anchored = true
      bx.Size = V(c[5], c[6], c[7])
      bx.CFrame = CF(c[2], c[3], c[4]) * fromO(c[8], c[9], c[10])
      bx.Material = matA          -- 弹着点的火花、碎屑、声音按它出（HitSurf）
      bx.TopSurface, bx.BottomSurface = Enum.SurfaceType.Smooth, Enum.SurfaceType.Smooth
      bx.CanCollide, bx.CanQuery, bx.CanTouch = true, true, false
      if shown then
        local roof = c[1] == 0 and (abs(c[8]) > 0.2 or abs(c[10]) > 0.2) and o.k ~= "bridge"
        bx.Color = roof and FB_ROOF or colA
      else
        bx.Transparency = 1
        bx.CastShadow = false
      end
      bx.Parent = m
    end
    info.colliders += #o.c
    if o.b then   -- 能炸塌的（Battle.lua scanBlds）：占地的底面、宽高深；CityIdx：塌了以后 Map.BLD_DOWN[这一件] = true（视线、寻路不再算它）
      local b = o.b
      m:SetAttribute("BldBase", CF(b[1], b[2], b[3]) * CFrame.Angles(0, b[4], 0))
      m:SetAttribute("BldSize", V(b[5], b[6], b[7]))
      m:SetAttribute("CityIdx", oi)
      info.blds += 1
    end
    m:SetAttribute("Imported", got > 0 or CODEX)
    pcall(function() CS:AddTag(m, "Bld") end)   -- 客户端（Perf.lua）按离镜头的距离开关这一件的影子
    pcall(function() m.ModelStreamingMode = Enum.ModelStreamingMode.Atomic end)   -- 网格和碰撞体一起到（不会先来了看不见的墙）
    m.Parent = f
    models[oi] = m
    info.objs += 1
    if o.k == "bridge" then
      local id = string.sub(o.n, 1, 1)
      for _, D in ipairs(Map.BRIDGES or {}) do
        if D.id == id then bridgeObj[D.i] = { o = o, m = m } end
      end
    end
  end
  G.vpModels = models

  ---------------------------------------------------------------- ④ 大石头的碰撞体
  do
    local rf = folder("Rocks", sf)
    local tmpl = {}
    local function template(k)
      local t = tmpl[k]
      if t == nil then
        local f = impS and impS:FindFirstChild("vprk" .. k)
        local p = f and f:FindFirstChild("N_vprk" .. k .. "__Body")
        t = (p and p:IsA("BasePart")) and p or false
        tmpl[k] = t
      end
      return t
    end
    for _, q in ipairs(Map.bigRocks and Map.bigRocks() or {}) do
      local P = FL.rockProto[q.k]
      if P then
        -- 原型是 1 米见方左右的一块石头（包围盒 P.s 格），这一块三个方向各放大 q.sx / 2.8 倍（MapVermilion 把倍数换成了格）
        local kx, ky, kz = q.sx / 2.8, q.sy / 2.8, q.sz / 2.8
        local cf = CF(q.x, q.y, q.z) * fromO(q.rx, q.ry, q.rz) * CF(P.c[1] * kx, P.c[2] * ky, P.c[3] * kz)
        local t = template(q.k)
        local p
        if t then
          p = t:Clone()
          p.Size = V(P.s[1] * kx, P.s[2] * ky, P.s[3] * kz)
          p.CFrame = cf * TURN
          info.rockMesh += 1
        else   -- 没导入：方块（包围盒的八成：石头的角是圆的）
          p = Instance.new("Part")
          p.Size = V(P.s[1] * kx, P.s[2] * ky, P.s[3] * kz) * 0.82
          p.CFrame = cf
          p.TopSurface, p.BottomSurface = Enum.SurfaceType.Smooth, Enum.SurfaceType.Smooth
        end
        p.Name = "Rock_" .. q.id
        p.Anchored = true
        p.CanCollide, p.CanQuery, p.CanTouch = true, true, false
        p.CastShadow = false
        p.Transparency = 1          -- 画面在客户端（VermilionView.lua，按远近换粗细）
        p.Material = MAT.Slate      -- 弹着点按石头出
        p.Parent = rf
        info.rocks += 1
      end
    end
  end

  ---------------------------------------------------------------- ⑤ 路灯：天黑了亮
  do
    local lf = folder("Lamps", sf)
    local lamps = {}
    for i, L in ipairs(META.lamps or {}) do
      local p = Instance.new("Part")
      p.Name = "Lamp"
      p.Shape = Enum.PartType.Ball
      p.Size = V(1.3, 1.3, 1.3)
      p.CFrame = CF(L[1], L[2], L[3])
      p.Anchored = true
      p.CanCollide, p.CanQuery, p.CanTouch = false, false, false
      p.CastShadow = false
      p.Color = RGB(255, 200, 120)
      p.Material = MAT.SmoothPlastic
      local pl = Instance.new("PointLight")
      pl.Color, pl.Range, pl.Brightness, pl.Shadows = RGB(255, 190, 120), 44, 1.15, false
      pl.Enabled = false
      pl.Parent = p
      p.Parent = lf
      lamps[i] = { p = p, l = pl }
    end
    info.lamps = #lamps
    local lampsOn, lampT = nil, 0
    local DC = nil
    pcall(function() DC = require(RS:WaitForChild("DayClock", 5)) end)
    local function lampStep()
      local on = false
      if DC then on = DC.dayK(DC.clock()) < 0.45 end
      if on == lampsOn then return end
      lampsOn = on
      for _, e in ipairs(lamps) do
        e.l.Enabled = on
        e.p.Material = on and MAT.Neon or MAT.SmoothPlastic
      end
      pcall(function() workspace:SetAttribute("VpLamps", on) end)
    end
    G.vpLampStep = lampStep   -- 测试用
    G.try("赤桥雪谷：路灯", lampStep)
    G.onFrame(function(dt)
      lampT -= dt
      if lampT > 0 then return end
      lampT = 5
      lampStep()
    end)
  end

  ---------------------------------------------------------------- ③ 桥：能炸断
  local BC = (Config.Battle and Config.Battle.bridge) or {}
  local KB = BC.k or { nade = 0, shell = 0.15, rkt = 0.3, msl = 0.5, bomb = 1 }
  local HP = BC.hp or {}
  local bridges = {}   -- [编号] = { D 桥（Map.BRIDGES）, o 元数据, m 模型, parent, hp, hp0, down, ruin, lo, hi }
  G.vpBridges = bridges
  for _, D in ipairs(Map.BRIDGES or {}) do
    local bo = bridgeObj[D.i]
    if bo then
      local hp0 = HP[D.name] or 6000
      -- 挨炸的范围：整座桥（墩脚到桥面上面；钢桥的桁架比桥面高四十格）
      local top = (D.name == "truss") and 42 or 8
      bridges[D.i] = { D = D, o = bo.o, m = bo.m, parent = bo.m.Parent, hp = hp0, hp0 = hp0, down = false,
        lo = V(-D.hx, -6, D.z - D.hz - 4), hi = V(D.hx, D.y + top, D.z + D.hz + 4) }
    end
  end
  local function syncBridges()
    local downs, hps = {}, {}
    for i = 1, #(Map.BRIDGES or {}) do
      local b = bridges[i]
      if b and b.down then downs[#downs + 1] = tostring(i) end
      hps[i] = tostring(b and max(0, floor(b.hp / b.hp0 * 100 + 0.5)) or 100)
    end
    pcall(function()
      workspace:SetAttribute("VpBridgeDown", table.concat(downs, ","))
      workspace:SetAttribute("VpBridgeHp", table.concat(hps, ","))
    end)
  end
  local function boxDist(p, lo, hi)
    local dx = max(lo.X - p.X, 0, p.X - hi.X)
    local dy = max(lo.Y - p.Y, 0, p.Y - hi.Y)
    local dz = max(lo.Z - p.Z, 0, p.Z - hi.Z)
    return sqrt(dx * dx + dy * dy + dz * dz)
  end

  -- 残骸：墩、台照原来的位置留着（比桥面矮的大块碰撞体，显出来）；桥面按墩分成一段段——挨着墩的那一段一头还挂在墩顶、
  --   另一头栽进水里，中间的掉在河里（露出一个角）；钢桥再加几根红色的断梁，木栈桥留几根断桩
  local function makeRuin(b)
    local D, o = b.D, b.o
    local LK = BR_LOOK[D.name] or BR_LOOK.viaduct
    local rng = Random.new(7001 + D.i * 131)
    local m = Instance.new("Model")
    m.Name = "VP_BridgeRuin_" .. D.id
    m:SetAttribute("Ruin", "bridge" .. D.id)
    local function piece(size, cf, col, material, shape)
      local p = Instance.new("Part")
      if shape then p.Shape = shape end
      p.Anchored = true
      p.Size = size
      p.CFrame = cf
      p.Color = col
      p.Material = mat(material)
      p.TopSurface, p.BottomSurface = Enum.SurfaceType.Smooth, Enum.SurfaceType.Smooth
      p.CanCollide, p.CanQuery, p.CanTouch = true, true, false
      p.Parent = m
      return p
    end
    -- ① 墩、台
    local sup = {}   -- 能挂桥面的墩 / 台的 x
    for _, c in ipairs(o.c) do
      local sx, sy, sz = c[5], c[6], c[7]
      if sx <= 150 then   -- 150 格以上长的是桥面、边梁
        local tall = c[1] == 1 or sy >= 12
        if tall and sx * sy * sz > 1500 then
          piece(V(sx, sy, sz), CF(c[2], c[3], c[4]) * fromO(c[8], c[9], c[10]), LK.pier, LK.pierMat, (c[1] == 1) and CYL or nil)
          if c[1] == 0 and abs(c[9]) < 0.05 and sz > 30 then sup[#sup + 1] = c[2] end
        end
      end
    end
    sup[#sup + 1] = -D.hx
    sup[#sup + 1] = D.hx
    table.sort(sup)
    local xs = {}
    for _, x in ipairs(sup) do   -- 挨得近的（桥台和头一个墩）算一个
      if #xs == 0 or x - xs[#xs] > 24 then xs[#xs + 1] = x end
    end
    -- ② 桥面
    local W, T = D.hz * 2, 4.8
    local function hang(x, dir, len)   -- 一头挂在 x 处的墩顶，往 dir（±1）那边栽下去
      local drop = D.y + 1.5
      local th = math.asin(min(0.97, drop / len))
      piece(V(len, T, W * rng:NextNumber(0.86, 1)), CF(x, D.y - 0.4, D.z) * CFrame.Angles(0, 0, -dir * th) * CF(dir * len / 2, -T / 2, 0)
        * CFrame.Angles(rng:NextNumber(-0.05, 0.05), 0, 0), LK.deck, LK.deckMat)
    end
    local function fallen(x, len)      -- 掉在河里：大半泡在水下，歪着露出一个角
      piece(V(len, T, W * rng:NextNumber(0.8, 1)), CF(x + rng:NextNumber(-4, 4), rng:NextNumber(-3.2, -1.2), D.z + rng:NextNumber(-7, 7))
        * CFrame.Angles(rng:NextNumber(-0.16, 0.16), rng:NextNumber(-0.22, 0.22), rng:NextNumber(-0.14, 0.14)), LK.deck, LK.deckMat)
    end
    for i = 1, #xs - 1 do
      local xa, xb = xs[i], xs[i + 1]
      local L = xb - xa
      if L > 24 then
        local n = max(2, math.ceil(L / 64))   -- 这一跨分几段
        local seg = L / n
        hang(xa, 1, seg * rng:NextNumber(0.82, 0.98))
        hang(xb, -1, seg * rng:NextNumber(0.82, 0.98))
        for k = 2, n - 1 do fallen(xa + (k - 0.5) * seg, seg * rng:NextNumber(0.7, 0.95)) end
      end
    end
    -- ③ 钢桥的断梁、木栈桥的断桩
    if LK.beam then
      for _ = 1, 9 do
        local len = rng:NextNumber(40, 96)
        piece(V(len, 3.2, 3.2), CF(rng:NextNumber(-D.hx + 30, D.hx - 30), rng:NextNumber(-1.5, 9), D.z + rng:NextNumber(-D.hz, D.hz))
          * CFrame.Angles(rng:NextNumber(-0.5, 0.5), rng:NextNumber(0, 6.28), rng:NextNumber(-0.6, 0.6)), LK.beam, "Metal")
      end
    end
    if LK.pile then
      for x = -D.hx + 40, D.hx - 40, 38 do
        for _, sd in ipairs({ -1, 1 }) do
          if rng:NextNumber() < 0.8 then
            local bed = Map.voxelHeight and Map.voxelHeight(x, D.z + sd * (D.hz - 3)) or -12
            local topY = rng:NextNumber(1.5, D.y - 1.5)
            local h = max(3, topY - bed + 2)
            piece(V(h, 2.8, 2.8), CF(x + rng:NextNumber(-2, 2), topY - h / 2, D.z + sd * (D.hz - 3)) * CFrame.Angles(rng:NextNumber(-0.12, 0.12), 0, math.pi / 2 + rng:NextNumber(-0.12, 0.12)),
              LK.pile, "WoodPlanks", CYL)
          end
        end
      end
    end
    pcall(function() m.ModelStreamingMode = Enum.ModelStreamingMode.Atomic end)
    m.Parent = b.parent
    return m
  end

  -- 桥上的车跟着桥一起毁（服务器照 Map.height 验位置：桥面没了，车悬在半空哪也去不了）
  -- hover：只收悬在河面上空的（下面是水、车底离水面 6 格以上）——桥断着的时候每秒扫一遍用（见下面）。下面是陆地的一律不算：
  --   原来桥底下的岸坡上能站车，真人的车在那儿车底还会被残骸、地形修正垫高几格（按「离地 6 格」判过一版，把岸坡上的车也毁了）
  local function killOnDeck(D, src, hover)
    for _, e in ipairs(G.vehicles or {}) do
      if e.alive and e.root and e.root.Parent then
        local p = e.root.CFrame.Position
        local H = (e.def and e.def.H) or 8
        if abs(p.X) < D.hx + 4 and abs(p.Z - D.z) < D.hz + 4 and abs(p.Y - (D.y + H / 2)) < H + 8
          and (not hover or (Map.height(p.X, p.Z) < -2 and p.Y - H / 2 > 6)) then
          -- 算谁的：炸桥的人（是对面的才算）；不然是之前打过它的对面的人；都不是就不算谁的（「bridge」）。同一队的不能当凶手传进去——
          --   G.damageEnt 按队友伤害挡掉，车就留在缺口上面悬着（12-19 模拟对局里测出来的：桥上那辆电脑车上一下是被队友的炮弹蹭的）
          local by = nil
          if src and src.team ~= e.team then
            by = src
          elseif e.lastHitBy and e.lastHitBy.team ~= e.team then
            by = e.lastHitBy
          end
          local inv = e.invuln
          e.invuln = nil   -- 刚出生的保护也不管用：桥没了
          G.wtRaw = true   -- 整车直接判毁（不按零件算；同出界读秒读完）
          local ok, err = pcall(G.damageEnt, e, 1e9, by or { team = "none", name = "bridge" })
          G.wtRaw = false
          if e.alive then e.invuln = inv end
          if not ok and G.reportError then G.reportError("桥塌压毁", err) end
        end
      end
    end
  end

  -- 据点地上的圈跟着这个点现在的大小（Map.pointR：钢桥断了，B 的圈放大到两岸桥头、落到水面上）
  local function syncRings()
    for _, p in ipairs(Map.POINTS or {}) do
      local m = G.pointModels and G.pointModels[p.id]
      local ring = m and m:FindFirstChild("Ring")
      if ring then
        local r = Map.pointR and Map.pointR(p.id)
        local y = r and 1.5 or (Map.ground(p.x, p.z) + 0.2)
        r = r or Map.POINT_R
        ring.Size = V(0.3, r * 2, r * 2)
        ring.CFrame = CF(p.x, y, p.z) * CFrame.Angles(0, 0, math.pi / 2)
      end
    end
  end
  G.vpSyncRings = syncRings   -- 测试用

  local function collapse(b, src)
    if not b or b.down then return false end
    local D = b.D
    b.down, b.hp = true, 0
    Map.BRIDGE_DOWN[D.i] = true
    syncRings()
    -- 尘土、碎块、轰隆声（客户端 Warfx 的 collapse）：沿桥四处
    for k = 1, 4 do
      local x = -D.hx + (k - 0.5) * D.hx / 2
      G.fx({ k = "collapse", p = V(x, D.y, D.z), s = V(D.hx / 2, 18, D.hz * 2), cf = CF(x, max(0, D.y - 20), D.z) })
    end
    b.m.Parent = store
    setLinked(b.m, true)
    b.ruin = makeRuin(b)
    killOnDeck(D, src)
    syncBridges()
    if G.navPatch then G.navPatch(-D.hx - 56, D.z - D.hz - 56, D.hx + 56, D.z + D.hz + 56) end
    if G.msgAll then G.msgAll("center", "vp.bridgeDown", { k = "vp.bridge." .. D.name }) end
    G.vpBridgeFalls = (G.vpBridgeFalls or 0) + 1
    if G.emit then G.emit("bridgeDown", D, src) end
    return true
  end
  local function restore(b)
    if not b or not b.down then return false end
    local D = b.D
    b.down = false
    Map.BRIDGE_DOWN[D.i] = nil
    if b.ruin then b.ruin:Destroy() end
    b.ruin = nil
    b.m.Parent = b.parent
    setLinked(b.m, false)
    syncRings()
    if G.navPatch then G.navPatch(-D.hx - 56, D.z - D.hz - 56, D.hx + 56, D.z + D.hz + 56) end
    return true
  end
  G.vpBridgeCollapse = function(i, src) return collapse(bridges[i], src) end   -- 测试用
  G.vpBridgeRestore = function(i) local ok = restore(bridges[i]) if bridges[i] then bridges[i].hp = bridges[i].hp0 end syncBridges() return ok end

  local function bridgeHit(pos, w, src)
    if not w or not w.dmg then return end
    local kind = G.boomKind and G.boomKind(w)
    local km = kind and KB[kind]
    if not km or km <= 0 then return end
    local r = w.splash or 8
    local changed = false
    for _, b in pairs(bridges) do
      if not b.down then
        local d = boxDist(pos, b.lo, b.hi)
        if d < r then
          local before = floor(b.hp / b.hp0 * 20)
          b.hp -= w.dmg * km * (1 - 0.7 * d / r)
          if b.hp <= 0 then
            collapse(b, src)   -- 里面同步过了
          elseif floor(b.hp / b.hp0 * 20) ~= before then
            changed = true     -- 每掉百分之五同步一次（小地图上桥的颜色）
          end
        end
      end
    end
    if changed then syncBridges() end
  end
  G.vpBridgeHit = bridgeHit   -- 测试用
  local explode0 = G.onExplode
  G.onExplode = function(pos, w, src)
    if explode0 then explode0(pos, w, src) end
    G.try("炸桥", bridgeHit, pos, w, src)
  end
  -- 桥断着的时候每秒扫一遍：还悬在缺口上面的车（塌的那一下没收到的、后来被推 / 被摆上去的）照样毁掉——不留一辆车浮在半空
  local sweepT = 0
  G.onFrame(function(dt)
    sweepT -= dt
    if sweepT > 0 then return end
    sweepT = 1
    for _, b in pairs(bridges) do
      if b.down then G.try("赤桥雪谷：断桥上的车", killOnDeck, b.D, nil, true) end
    end
  end)
  G.on("roundStart", function()
    local any = false
    for _, b in pairs(bridges) do
      if restore(b) then any = true end
      if b.hp ~= b.hp0 then any = true end
      b.hp = b.hp0
    end
    if any then syncBridges() end
  end)
  syncBridges()

  -- 告诉客户端（VermilionView.lua）哪几样模型导入了：没导入的它不等，直接用零件拼的 / 不画
  local impT = imp and imp:FindFirstChild("Terrain")
  pcall(function()
    workspace:SetAttribute("VpMeshes", info.meshes > 0)
    workspace:SetAttribute("VpFlora", impS ~= nil and impS:FindFirstChild("vps00") ~= nil)
    workspace:SetAttribute("VpForest", impT ~= nil and impT:FindFirstChild("vpf") ~= nil)
    workspace:SetAttribute("VpFar", impT ~= nil and impT:FindFirstChild("vpm") ~= nil)
    -- VpGround：体素地形上面另铺着带地表图的网格（用 codex 的工程时他的脚本铺的）——这张图就不挖弹坑、只画焦痕（Battle.lua）
    workspace:SetAttribute("VpGround", CODEX)
  end)
  print(string.format("[赤桥雪谷] 摆了 %d 件（建筑、桥、掩体）：网格 %d 块%s、碰撞体 %d 个、能炸塌的 %d 座；大石头的碰撞体 %d 块（%s）；路灯 %d 盏",
    info.objs, info.meshes, (info.missing > 0) and ("（缺 " .. info.missing .. " 块）") or "", info.colliders, info.blds, info.rocks,
    (info.rockMesh > 0) and "导入的网格" or "方块", info.lamps))
  if CODEX then
    print(string.format("[赤桥雪谷] 用的是 codex 的地图（Workspace.VermilionPass）：%d 件按名字对上了他的零件；碰撞、炸塌、断桥照旧归这里的碰撞盒", info.linked))
  elseif info.meshes == 0 then
    warn("[赤桥雪谷] 还没导入建筑的模型：房子、桥现在是方盒。在 Studio 里「导入 3D」导入 models/vermilion/ 下的 vermilion_town.glb、vermilion_sites.glb、"
      .. "vermilion_flora.glb、vermilion_forest.glb、vermilion_far.glb、vermilion_map.glb、vermilion_ground.glb（导进 Workspace 就行），保存后再开")
  elseif info.missing > 0 then
    warn("[赤桥雪谷] 建筑的模型缺 " .. info.missing .. " 块（导入时漏了）：缺的那几件用方盒顶着，重新导入一遍 vermilion_town.glb、vermilion_sites.glb")
  end
end

return VermilionBuild

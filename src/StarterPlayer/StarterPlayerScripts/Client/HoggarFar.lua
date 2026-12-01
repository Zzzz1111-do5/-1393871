--!native
-- 全面大战场（客户端）——阿哈加尔 65 × 65 公里的远处地形：坦克战场那一块（HoggarTerrain.CORE）是服务器写的体素，外面全是这里按同一个函数拼的地形
--   用户 12-01：「在飞机交战的区域 非常大的区域内 我永远看不到地图的边界」「整个做到65kmx65km」；
--   12-01 截图（三千米高空）：远处全是一块块平的色块、块之间漏出天——原来用客户端的可改网格（EditableMesh）建远处地形，
--   你那边根本建不出来：Roblox 要在游戏设置里开「Allow Mesh / Image APIs」、要实名，开了每台机器也只给八份左右的内存预算
--   （几千块远处网格远远不够），建 MeshPart 一次还要卡二十多毫秒。
--   现在不用 EditableMesh：三角形一片片用楔形零件（WedgePart，两块拼一个任意三角形）拼——Studio、上线、哪台机器都一样，没有预算
--   · 一圈套一圈（clipmap）：镜头脚下格子 32 格，往外每圈格子翻倍（64、128……16384），近的六圈 28 × 28 格、远的四圈 24 × 24 格，
--     最外一圈到镜头 ±20 万格：飞机交战区（±88000）哪儿往外看都还有地形，看不到图的边
--   · 每圈跟着镜头挪：只拼挪进来的那两行 / 两列，挪出去的等新的拼好了再收（不出窟窿）
--   · 圈和圈的接缝：每片三角形底下是一块有厚度的板（格子越大越厚），粗细两圈高低差一点时板的侧面挡着，看不到缝
--   · 飞得高、飞得快：最细的几圈不拼（看不出来，还省零件）；一下子换了地方（出生、复活）先拼粗的、再一圈圈往细里补
--   · 坦克战场那一块是体素：整格在里面的不拼；骑在边上的（只有最粗的几圈）沉下去一点、让体素盖着
--     服务器还在写体素时（workspace 属性 TerrainBusy）里面也拼一份沉下去的，写完收掉
--   · 离镜头远的那几圈（内圈半边 ≥ VOX_D）在体素那一块里也拼一份「替身」（12-01 用户「这个目前远处地型裁剪的太狠了看起来很出戏」）：
--     Roblox 的体素地形离镜头远了按画质就不画了（画质档越低越近），远处那片原来就是个窟窿、露出天；替身的点取周围九个点里最低的、
--     再沉下去一点——体素画着时盖住替身，体素没画时替身顶上。飞着的时候从 VOX_D 起就拼，地面上（坦克）从 VOX_D_GROUND 起
--   · 一个零件最大 2048 格（Roblox 上限）：4096 格以上的三圈用 SpecialMesh 的楔形放大
--   · 高度：最细一圈按地形函数的点；粗的取周围五个点的加权平均（12-01 晚「我不想看到远处的沙漠是这样的多面体 我想看到圆润平滑」：
--     墙外全是沙丘了，没有岩尖要保——原来取五个点里最高的，顶上一个个尖、坡上一道道折）
--   · 远处的明暗：一片三角形一个亮度（Roblox 零件平面着色），远的圈按太阳方向把每一片往「平地的亮度」拉一部分，片和片之间不再一跳一跳（见 shadeK）
--   · 判撞地：坦克战场外面按这里画出来的地面（G.farGround：Fly.lua 撞地、Pebbles 摆石子）——看得见的地面就是撞的地面
--     （12-01「天上有空气墙会撞死飞机」）
--   · 颜色、材质和坦克战场的体素是同一套（12-01「战区和战区外的颜色风格也要统一」）：每片三角形用那里的地形材质（沙、砂岩、岩石、
--     玄武岩……同一种 Roblox 材质纹理）、同一张颜色表；凹的地方只淡淡暗一点；近的两圈投影子
--   不挡人、不挡射线、不碰撞。镜头在大厅时收起来（照战场中间先拼好，出生时周围已经有了）
--   训练场（Zones.RANGE）也用这一套（12-01 用户「这个目前远处地型裁剪的太狠了看起来很出戏」：训练场的体素只到 ±12288，外面原来是一圈
--     跟着镜头的平地、镜头外三万格就没了，试飞一升高十来公里外地就断了）：镜头进了训练场就换成训练场的高度函数（MapRange.FAR_T：
--     缓丘、再往外一圈山），体素那片（±12288）里不拼；回大厅、回战场再换回来
local HoggarFar = {}

function HoggarFar.init(G)
  local Map = G.Map
  local RunService = game:GetService("RunService")
  local V, CF = Vector3.new, CFrame.new
  local fromMatrix = CFrame.fromMatrix
  local floor, max, min, abs, sqrt = math.floor, math.max, math.min, math.abs, math.sqrt
  local clamp = math.clamp
  local now = os.clock
  local function smoothstep(a, b, v) local q = clamp((v - a) / (b - a), 0, 1) return q * q * (3 - 2 * q) end

  ---------------------------------------------------------------- 一圈套一圈
  local C0 = 32                  -- 最细一圈的格子
  local NL = 10                  -- 圈数：格子 32 × 2^(L-1)，到 16384
  local NHALF = { 14, 14, 14, 14, 14, 14, 12, 12, 12, 12 }   -- 每圈半边几格（偶数）
  local BIG = 4096               -- 格子到这么大：零件放不下（2048 上限），用 SpecialMesh 放大
  local SHADOW_C = 64            -- 格子不超过这个的投影子
  local BLEND_C = 128            -- 格子不小于这个的：颜色按周围五个点平均（一大片的平均色，不会一格格地闪）；细的按这一点自己的材质色
  local MACRO_K = 0.12            -- 大尺度深浅的幅度（× HoggarTerrain.macro 的 −0.6～0.6：±7% 上下）
  local AO_K = 0.2               -- 环境光遮蔽（凹处暗多少）：体素那边没有，只淡淡一点（12-01「战区和战区外的颜色风格也要统一」）
  local VOX_D, VOX_D_GROUND = 3000, 7000   -- 体素那一块里拼替身：这一圈的内圈离镜头至少多远（飞着 / 镜头贴地）
  -- 开着流式加载（12-01 用户「把流逝加载开开 然后范围调大」：最小半径 2048 格、目标 8192 格）：体素地形也是一片片送来的，
  --   最小半径外面的那一圈可能还没到——替身从更近的地方就垫上（体素到了盖住它，没到的时候不露窟窿）
  if G.streaming then VOX_D, VOX_D_GROUND = 1500, 2500 end
  -- 测试台（workspace 属性 FarMeshCfg = "圈数,半边格数"）：调小了跑得快
  do
    local cfg = workspace:GetAttribute("FarMeshCfg")
    if type(cfg) == "string" then
      local a, b = cfg:match("^(%d+),(%d+)$")
      if a then
        NL = tonumber(a)
        for L = 1, NL do NHALF[L] = tonumber(b) end
      end
    end
  end

  local lv = {}
  for L = 1, NL do
    lv[L] = { L = L, c = C0 * 2 ^ (L - 1), n = NHALF[L], ox = nil, oz = nil, cells = {}, vc = {}, nv = 0, moved = false }
  end
  local st = {
    act = NL, target = NL, targetT = 0, queue = {}, sorted = true, built = 0, nParts = 0, nDying = 0,
    lastPlan = 0, busy = false, hidden = false, lastP = nil, spd = 0, lastT = now(), errs = 0,
  }
  local folder = nil
  local HT, sample, material = nil, nil, nil
  local cur = nil   -- 现在拼的是哪一块的地形："battle"（这一局的战场：Map.HT）/ "range"（训练场：Map.Range.FAR_T）
  local CX0, CX1, CZ0, CZ1 = 0, 0, 0, 0
  local COL, MATE = {}, {}
  local P = V(0, 400, 0)

  local function say(msg)
    if st.errs > 3 then return end
    st.errs += 1
    warn("[全面大战场] 远处地形：" .. tostring(msg))
  end

  ---------------------------------------------------------------- 零件池
  local PARK = CF(0, -60000, 0)
  local poolW, poolS = {}, {}     -- 空着的楔形零件、SpecialMesh 楔形
  local moveL, moveCF = {}, {}
  local function flush()
    if #moveL > 0 then
      workspace:BulkMoveTo(moveL, moveCF, Enum.BulkMoveMode.FireCFrameChanged)
      table.clear(moveL)
      table.clear(moveCF)
    end
  end
  local function newPart(big)
    local p
    if big then
      p = Instance.new("Part")
      local m = Instance.new("SpecialMesh")
      m.MeshType = Enum.MeshType.Wedge
      m.Parent = p
    else
      p = Instance.new("WedgePart")
    end
    p.Anchored = true
    p.CanCollide, p.CanQuery, p.CanTouch = false, false, false
    p.CastShadow = false
    p.Locked = true
    p.TopSurface, p.BottomSurface = Enum.SurfaceType.Smooth, Enum.SurfaceType.Smooth
    p.Material = Enum.Material.Sand
    p.CFrame = PARK
    p.Parent = folder
    st.nParts += 1
    return p
  end
  local function take(big)
    local p = table.remove(big and poolS or poolW)
    return p or newPart(big)
  end
  local function give(p, big)
    moveL[#moveL + 1] = p
    moveCF[#moveCF + 1] = PARK
    table.insert(big and poolS or poolW, p)
  end

  ---------------------------------------------------------------- 顶点：高、颜色、材质
  local function ck(i, k) return (i + 1048576) * 2097152 + (k + 1048576) end
  local function onCoreEdge(x, z)
    if (x == CX0 or x == CX1) and z >= CZ0 and z <= CZ1 then return true end
    if (z == CZ0 or z == CZ1) and x >= CX0 and x <= CX1 then return true end
    return false
  end
  local function vtx(L, i, k)
    local lev = lv[L]
    local key = ck(i, k)
    local v = lev.vc[key]
    if v then return v end
    local c = lev.c
    local x, z = i * c, k * c
    local o = c * 0.5
    local h, kind, ex, cr, rk, reg, rh, aux = sample(x, z, c)
    local h1, k1, e1, c1, r1, g1, q1, a1 = sample(x + o, z, c)
    local h2, k2, e2, c2, r2, g2, q2, a2 = sample(x - o, z, c)
    local h3, k3, e3, c3, r3, g3, q3, a3 = sample(x, z + o, c)
    local h4, k4, e4, c4, r4, g4, q4, a4 = sample(x, z - o, c)
    local dx, dz = (h1 - h2) / c, (h3 - h4) / c
    local slope = sqrt(dx * dx + dz * dz)
    local hv = h
    -- 粗的圈取周围五个点里最高的：山尖、岩顶不会被削低；坦克战场边上的点照体素（不取最高）：和体素接得上
    if x > CX0 and x < CX1 and z > CZ0 and z < CZ1 then
      -- 体素那一块里面的点（只给替身、沉下去的格子用）：取周围九个点里最低的，替身不会冒出体素的地面
      hv = min(h, h1, h2, h3, h4, sample(x + o, z + o, c), sample(x - o, z + o, c), sample(x + o, z - o, c), sample(x - o, z - o, c))
      -- 粗的圈 sample 给的是按格子大小抹平过的高度：这一点正好在一条深沟（干河谷、弹坑）里时，抹平的九个点都比真的地面高——
      --   再按最细的那一档（就是体素的高度）取这一点和四周四个点，替身才不会把沟填平冒出来（12-01 模拟测试量到最多冒出几十格）
      if c > 32 then
        hv = min(hv, (sample(x, z, 32)), (sample(x + o, z, 32)), (sample(x - o, z, 32)), (sample(x, z + o, 32)), (sample(x, z - o, 32)))
      end
    elseif L > 1 and not onCoreEdge(x, z) then
      -- 粗的圈：周围五个点加权平均（中间一半、四周各八分之一）——比格子还细的起伏抹圆，顶不是一个个尖（12-01 晚「圆润平滑」）
      hv = 0.5 * h + 0.125 * (h1 + h2 + h3 + h4)
    end
    -- 材质、颜色和坦克战场的体素是同一套（HoggarTerrain.material、HoggarTerrain.COLORS = World.lua 的 SetMaterialColor）：
    --   近的（格子 32、64）按这一点自己的材质色；粗的按周围五个点平均（一大片的平均色，远看体素也是这样混在一起的）
    local m0 = material(x, z, h, slope, kind, ex, cr, rk, reg, rh, aux)
    local c0 = COL[m0] or COL.Sand
    local r, g, b = c0[1], c0[2], c0[3]
    local nAvg = 1
    if c >= BLEND_C then
      local m1 = material(x + o, z, h1, slope, k1, e1, c1, r1, g1, q1, a1)
      local m2 = material(x - o, z, h2, slope, k2, e2, c2, r2, g2, q2, a2)
      local m3 = material(x, z + o, h3, slope, k3, e3, c3, r3, g3, q3, a3)
      local m4 = material(x, z - o, h4, slope, k4, e4, c4, r4, g4, q4, a4)
      for _, mm in ipairs({ m1, m2, m3, m4 }) do
        local cc = COL[mm] or COL.Sand
        r += cc[1]
        g += cc[2]
        b += cc[3]
      end
      nAvg = 5
    end
    -- 环境光遮蔽：比四周低的地方（沟底、崖脚）淡淡暗一点
    local avg = (h1 + h2 + h3 + h4) * 0.25
    -- （远的圈淡一点：一个点一个暗度，大三角形上平均下来反倒一片片花，像多面体）
    local ao = 1 - AO_K * (1 - 0.7 * smoothstep(256, 2048, c)) * clamp((avg - h) / (1.2 * o + 4), 0, 1) ^ 0.8
    local s = ao / nAvg
    -- 大尺度深浅、冷暖（HoggarTerrain.macro，12-01「把远景做到以假乱真」）：一大片一大片深浅不一、顺风的沙纹，离坦克战场越远越足；
    --   幅度只有 ±7% 上下（不是一块块的斑：原来按噪声铺沙子被说过像迷彩）；冷暖只动一点红、蓝
    local mb, mw = 0, 0
    if HT.macro then mb, mw = HT.macro(x, z, c) end
    local kb = 1 + MACRO_K * mb
    v = { h = hv, r = r * s * kb * (1 + 0.035 * mw), g = g * s * kb, b = b * s * kb * (1 - 0.06 * mw), m = m0 }
    lev.vc[key] = v
    lev.nv += 1
    return v
  end
  -- 圈挪了：外面的顶点缓存收掉
  local function trimVerts(lev)
    if lev.nv < (2 * lev.n + 6) ^ 2 * 1.6 then return end
    local i0, i1 = lev.ox - lev.n - 2, lev.ox + lev.n + 2
    local k0, k1 = lev.oz - lev.n - 2, lev.oz + lev.n + 2
    local n = 0
    for key in pairs(lev.vc) do
      local i = key // 2097152 - 1048576
      local k = key % 2097152 - 1048576
      if i < i0 or i > i1 or k < k0 or k > k1 then
        lev.vc[key] = nil
      else
        n += 1
      end
    end
    lev.nv = n
  end

  ---------------------------------------------------------------- 三角形 → 两块楔形
  -- EgoMoose 的拆法：最长边为底，对面的顶点往底边作垂线，拆成两个直角三角形，各用一块楔形的侧面（三角形那一面）；
  --   楔形厚 t，往三角形下面长（上表面正好落在三角形上）
  local function tri(a, b, c, t)
    local ab, ac, bc = b - a, c - a, c - b
    local abd, acd, bcd = ab:Dot(ab), ac:Dot(ac), bc:Dot(bc)
    if abd > acd and abd > bcd then
      c, a = a, c
    elseif acd > bcd and acd > abd then
      a, b = b, a
    end
    ab, ac, bc = b - a, c - a, c - b
    local right = ac:Cross(ab)
    local rl = right.Magnitude
    local bl = bc.Magnitude
    if rl < 1e-6 or bl < 1e-6 then return nil end
    right = right / rl
    local back = bc / bl
    local up = back:Cross(right)
    local height = abs(ab:Dot(up))
    local l1, l2 = abs(ab:Dot(back)), abs(ac:Dot(back))
    local nUp = (right.Y >= 0) and right or -right
    local off = nUp * (-0.5 * t)
    return fromMatrix((a + b) * 0.5 + off, right, up, back), height, l1, fromMatrix((a + c) * 0.5 + off, -right, up, -back), l2
  end
  local function setW(p, big, cf, t, h, l)
    h, l = max(h, 0.05), max(l, 0.05)
    if big then
      local sy, sz = min(h, 2048), min(l, 2048)
      p.Size = V(min(t, 2048), sy, sz)
      local m = p:FindFirstChildOfClass("SpecialMesh")
      if m then m.Scale = V(1, h / sy, l / sz) end
    else
      p.Size = V(t, min(h, 2048), min(l, 2048))
    end
    moveL[#moveL + 1] = p
    moveCF[#moveCF + 1] = cf
  end

  ---------------------------------------------------------------- 格子
  -- cell = { L, i, k, sunk, w = { 四块 }, h = { h00, h10, h01, h11 }, d = 对角线（0：00—11，1：10—01）, built, dying, queued }
  local function cellRelease(cell)
    if cell.w then
      local big = lv[cell.L].c >= BIG
      for _, p in ipairs(cell.w) do give(p, big) end
      cell.w = nil
    end
    cell.built = false
  end
  local function triColor(va, vb, vc)
    return { (va.r + vb.r + vc.r) / 3, (va.g + vb.g + vc.g) / 3, (va.b + vb.b + vc.b) / 3 }
  end

  ---------------------------------------------------------------- 远处的明暗（12-01 晚「我不想看到远处的沙漠是这样的多面体 我想看到圆润平滑」）
  -- Roblox 的零件一片一个法线（平面着色）：远处一片三角形几百上千格大，一片一个亮度，相邻两片明暗一跳——看着就是多面体。
  --   这里按太阳的方向估一下这一片被照得多亮（环境光 + 太阳 × 入射角的余弦），远的圈把它往「平地被照的亮度」拉一部分
  --   （颜色 × 平地亮度 ÷ 这一片的亮度，拉 shadeA 成）：片和片之间的明暗跳变小了，大的起伏照样看得出来（只拉一部分）；
  --   近的两圈不拉（有影子、看得清细节，体素那边也是真的明暗）。太阳转过 1.5°（一圈 48 分钟的昼夜：二十来秒）分几帧重新上色；
  --   太阳落下去（月光）不拉
  local SH_A1, SH_C0, SH_C1 = 0.45, 96, 1024   -- 拉几成：格子 96 格以下 0 → 1024 格以上 0.45
  local SH = { L = V(0.35, 0.75, 0.55).Unit, amb = 1, sun = 0, n = 0 }
  local function shadeA(c) return SH_A1 * smoothstep(SH_C0, SH_C1, c) end
  local function shadeK(n, a)
    if a <= 0 or SH.sun <= 0 or not n then return 1 end
    local L = SH.L
    local s = SH.amb + SH.sun * max(0, L:Dot(n))
    local s0 = SH.amb + SH.sun * max(0, L.Y)
    return clamp(1 + (s0 / s - 1) * a, 0.72, 1.4)
  end
  local function shade(cc, n, a)
    local k = shadeK(n, a)
    return Color3.new(min(1, cc[1] * k), min(1, cc[2] * k), min(1, cc[3] * k))
  end
  -- 三角形朝上的单位法线
  local function upN(a, b, c)
    local n = (b - a):Cross(c - a)
    local m = n.Magnitude
    if m < 1e-9 then return nil end
    n = n / m
    if n.Y < 0 then n = -n end
    return n
  end
  local SAND = Enum.Material.Sand
  -- 一片三角形的材质：三个点里多数的那种（和体素一样的纹理：沙、砂岩、岩石、玄武岩……）
  local function triMat(va, vb, vc)
    local m = va.m
    if vb.m == vc.m then m = vb.m end
    return MATE[m] or SAND
  end
  local function park(p)
    moveL[#moveL + 1] = p
    moveCF[#moveCF + 1] = PARK
  end
  local function cellBuild(cell)
    local L = cell.L
    local c = lv[L].c
    local i, k = cell.i, cell.k
    local v00, v10, v01, v11 = vtx(L, i, k), vtx(L, i + 1, k), vtx(L, i, k + 1), vtx(L, i + 1, k + 1)
    local h00, h10, h01, h11 = v00.h, v10.h, v01.h, v11.h
    local x0, z0 = i * c, k * c
    local x1, z1 = x0 + c, z0 + c
    if cell.sunk == "far" then   -- 替身：体素那一块里面的点再沉一点（外面的点照常，不会在战场四周压出一圈沟）
      local s = 4 + c * 0.02
      local function inC(x, z) return x > CX0 and x < CX1 and z > CZ0 and z < CZ1 end
      if inC(x0, z0) then h00 -= s end
      if inC(x1, z0) then h10 -= s end
      if inC(x0, z1) then h01 -= s end
      if inC(x1, z1) then h11 -= s end
    elseif cell.sunk then
      local s = 6 + c * 0.04
      h00, h10, h01, h11 = h00 - s, h10 - s, h01 - s, h11 - s
    end
    local p00, p10, p01, p11 = V(x0, h00, z0), V(x1, h10, z0), V(x0, h01, z1), V(x1, h11, z1)
    local d = (abs(h00 - h11) <= abs(h10 - h01)) and 0 or 1
    -- 板厚（12-01 晚用户截图：远处一道道蓝的横条——两圈接缝的地方外圈比里圈高、高出的比外圈的板还厚，从缝里看到了地底下的天）：
    --   0.12 格子 → 0.35 格子（1024 格的圈板厚 360 格），两圈高低差多少都盖得住；板顺着三角形的法线往下长，坡缓于 45° 不会从下面的坡里戳出来
    local t = 1 + 0.35 * c
    local big = c >= BIG
    local w = cell.w
    if not w then
      w = { take(big), take(big), take(big), take(big) }
      cell.w = w
    end
    local A, B, Cc, D, E, F, ca, cb, ma, mb
    if d == 0 then
      A, B, Cc, D, E, F = p00, p10, p11, p00, p11, p01
      ca, cb = triColor(v00, v10, v11), triColor(v00, v11, v01)
      ma, mb = triMat(v00, v10, v11), triMat(v00, v11, v01)
    else
      A, B, Cc, D, E, F = p00, p10, p01, p10, p11, p01
      ca, cb = triColor(v00, v10, v01), triColor(v10, v11, v01)
      ma, mb = triMat(v00, v10, v01), triMat(v10, v11, v01)
    end
    local sh = (c <= SHADOW_C) and not cell.sunk
    local na, nb = upN(A, B, Cc), upN(D, E, F)
    local sa = shadeA(c)
    cell.sc = { ca, cb, na, nb, sa }   -- 太阳动了重新上色用（recolor）
    ca, cb = shade(ca, na, sa), shade(cb, nb, sa)
    local cf1, hh, l1, cf2, l2 = tri(A, B, Cc, t)
    if cf1 then
      setW(w[1], big, cf1, t, hh, l1)
      setW(w[2], big, cf2, t, hh, l2)
    else
      park(w[1])
      park(w[2])
    end
    cf1, hh, l1, cf2, l2 = tri(D, E, F, t)
    if cf1 then
      setW(w[3], big, cf1, t, hh, l1)
      setW(w[4], big, cf2, t, hh, l2)
    else
      park(w[3])
      park(w[4])
    end
    for j = 1, 4 do
      local p = w[j]
      local col, m = (j <= 2) and ca or cb, (j <= 2) and ma or mb
      if p.Color ~= col then p.Color = col end
      if p.Material ~= m then p.Material = m end
      if p.CastShadow ~= sh then p.CastShadow = sh end
    end
    cell.h = { h00, h10, h01, h11 }
    cell.d = d
    cell.built = true
  end

  ---------------------------------------------------------------- 排活
  local function enqueue(cell)
    if cell.queued then return end
    cell.queued = true
    local q = st.queue
    q[#q + 1] = cell
    st.sorted = false
  end
  local function cellDist(cell)
    local c = lv[cell.L].c
    local dx = (cell.i + 0.5) * c - P.X
    local dz = (cell.k + 0.5) * c - P.Z
    return dx * dx + dz * dz
  end
  local function kill(cell)
    if not cell.dying then
      cell.dying = now()
      st.nDying += 1
    end
  end

  -- 这一圈现在该有哪些格子：和已有的比，多的排上、少的等新的拼好了再收
  local function planLevel(L)
    local lev = lv[L]
    if not lev.ox then return end
    local n, c = lev.n, lev.c
    local cells = lev.cells
    if L < st.act then   -- 没开的圈（太细）：都收（等粗的拼好）
      for _, cell in pairs(cells) do kill(cell) end
      return
    end
    local hi0, hi1, hk0, hk1 = 1, 0, 1, 0   -- 中间让给细一圈的洞（格子号）
    if L > st.act then
      local f = lv[L - 1]
      hi0, hi1 = (f.ox - f.n) // 2, (f.ox + f.n) // 2 - 1
      hk0, hk1 = (f.oz - f.n) // 2, (f.oz + f.n) // 2 - 1
    end
    local busy = st.busy
    -- 这一圈离镜头够远（内圈半边 ≥ VOX_D：体素可能不画了）：体素那一块里也拼替身；骑在边上的也按替身拼（不整格沉下去）
    local farIn = false
    if L > st.act then
      local f = lv[L - 1]
      farIn = f.n * f.c >= (st.air and VOX_D or VOX_D_GROUND)
    end
    local want = {}
    for i = lev.ox - n, lev.ox + n - 1 do
      local x0 = i * c
      local x1 = x0 + c
      local inX = x0 >= CX0 and x1 <= CX1
      local tX = x1 > CX0 and x0 < CX1
      local holeI = i >= hi0 and i <= hi1
      for k = lev.oz - n, lev.oz + n - 1 do
        if not (holeI and k >= hk0 and k <= hk1) then
          local z0 = k * c
          local z1 = z0 + c
          if inX and z0 >= CZ0 and z1 <= CZ1 then
            if busy then want[ck(i, k)] = true   -- 体素还在写：沉下去的替身
            elseif farIn then want[ck(i, k)] = "far" end   -- 离镜头远：体素可能不画了，拼一份替身垫着
          else
            local ride = tX and z1 > CZ0 and z0 < CZ1   -- 骑在坦克战场边上的：沉下去（远的几圈按替身拼）
            want[ck(i, k)] = ride and (farIn and "far" or true) or false
          end
        end
      end
    end
    for key, cell in pairs(cells) do
      local w = want[key]
      if w == nil then
        kill(cell)
      else
        if cell.dying then
          cell.dying = nil
          st.nDying -= 1
        end
        if w ~= cell.sunk then
          cell.sunk = w
          enqueue(cell)
        end
        want[key] = nil
      end
    end
    for key, w in pairs(want) do
      local cell = { L = L, i = key // 2097152 - 1048576, k = key % 2097152 - 1048576, sunk = w, built = false }
      cells[key] = cell
      enqueue(cell)
    end
    trimVerts(lev)
  end
  local function planAll()
    for L = 1, NL do planLevel(L) end
  end
  -- 收掉要死的格子（新的都拼好了，或者等了太久）
  -- 这一格盖着的那片，别的圈拼好了没有：细一圈的 2 × 2（有的那几格都拼好了），或者粗一圈的那一格拼好了——
  --   12-01 晚用户截图（远处一道道透出天的横条）：飞得快、活多的时候，原来要收的格子等 0.8 秒就收，新的还没拼到——露窟窿。
  --   现在没盖住的不收（最多等 6 秒）
  local function fineCovers(cell)
    if cell.L <= 1 then return false end
    local fc = lv[cell.L - 1].cells
    local any = false
    for di = 0, 1 do
      for dk = 0, 1 do
        local f = fc[ck(cell.i * 2 + di, cell.k * 2 + dk)]
        if f then
          if f.dying or not f.built then return false end
          any = true
        end
      end
    end
    return any
  end
  local function coarseCovers(cell)
    if cell.L >= NL then return false end
    local cc = lv[cell.L + 1].cells[ck(cell.i // 2, cell.k // 2)]
    return cc ~= nil and cc.built == true and not cc.dying
  end
  local function reap(force)
    if st.nDying <= 0 then return end
    local t = now()
    for L = 1, NL do
      local cells = lv[L].cells
      for key, cell in pairs(cells) do
        local age = cell.dying and (t - cell.dying)
        if age and (force or age > 6 or (age > 0.8 and (cell.sunk or not cell.built or fineCovers(cell) or coarseCovers(cell)))) then
          if cell.queued then cell.dead = true end
          cellRelease(cell)
          cells[key] = nil
          st.nDying -= 1
        end
      end
    end
    flush()
  end

  ---------------------------------------------------------------- 主循环
  -- 镜头在哪、画不画、该拼哪一块：战场照镜头拼；训练场照镜头拼训练场那一套；大厅收起来、照战场中间先拼着（出生时周围已经有了）
  local function camNow()
    local c = workspace.CurrentCamera
    if not c then return V(0, 400, 0), false, "battle" end
    local p = c.CFrame.Position
    local zn = Map.Zones and Map.Zones.of(p.X, p.Z) or "battle"
    if zn == "range" then return p, true, "range" end
    if zn ~= "battle" then return V(0, 400, 0), false, "battle" end
    return p, true, "battle"
  end
  -- 飞得高、最细的几圈不拼的时候（最细生效的是第 4 圈或更粗：前面省下三圈以上的零件），把省下的给最细生效的那三圈加宽
  --   （用户 12-01「把远景做到以假乱真」）：原来三公里高往外看，五公里开外就是一两公里一个的大三角形，平面明暗一块块的；
  --   现在这三圈半边加宽，飞得越高（跳过的细圈越多、省下的越多）加得越多：跳过 3 圈 +6 / 4 / 4 格，4 圈 +8 / 6 / 6，5 圈以上 +10 / 8 / 8——
  --   中间几公里到十几公里都是细一档的格子。每一档都按圈算过：零件总数都比所有圈都拼的时候少（跳过 3 / 4 / 5 圈：少两千三、一千一、六百多块）
  local BONUS = { [3] = { 6, 4, 4 }, [4] = { 8, 6, 6 }, [5] = { 10, 8, 8 } }
  local function applyWidth()
    local bs = BONUS[math.min(st.act - 1, 5)]
    for L = 1, NL do
      local d = L - st.act + 1
      lv[L].n = NHALF[L] + ((bs and d >= 1 and d <= 3) and bs[d] or 0)
    end
  end
  G.farWidth = function() local t = {} for L = 1, NL do t[L] = lv[L].n end return t end   -- 测试用

  -- 最细拼到哪一圈：离地越高、飞得越快越粗（格子 ≥ 离地 / 12、≥ 每秒飞过的 / 11）
  --   k：把要的格子除以 k 再算（滞回用：见下面 step 里「最细一圈」）
  local function wantLevel(p, spd, k)
    local g = sample(p.X, p.Z, 512)
    local agl = max(0, p.Y - g)
    local cw = max(C0, agl / 12, spd / 11) / (k or 1)
    local L = floor(math.log(max(cw, C0) / C0, 2) + 1e-6) + 1
    return clamp(L, 1, max(1, NL - 3))
  end

  local start
  local function step()
    local p, inBattle, zone = camNow()
    if zone ~= cur then   -- 换了一块（进训练场、回大厅 / 战场）：整套换成那一块的地形，下一拍接着拼
      start(zone)
      return
    end
    local t = now()
    local dt = max(1e-3, t - st.lastT)
    st.lastT = t
    local changed = false
    if st.lastP then
      local mv = (p - st.lastP).Magnitude
      -- 一下子换了地方（出生、复活、切镜头）：先拼粗的，再一圈圈往细里补
      local fine = lv[st.act]
      -- （卡了一下、一帧挪了几百格不算：四千格以上才是换了地方）
      if fine.ox and mv > max(fine.n * fine.c * 0.8, 4000) then
        if st.act < NL - 2 then
          st.act = NL - 2
          changed = true
        end
        st.spd = 0
      else
        st.spd = st.spd + (min(mv / dt, 4000) - st.spd) * min(1, dt * 2)
      end
    end
    st.lastP = p
    P = p
    if inBattle == st.hidden then
      st.hidden = not inBattle
      if folder then folder.Parent = inBattle and workspace or nil end
    end
    local busy = cur == "battle" and workspace:GetAttribute("TerrainBusy") == true   -- 服务器在写战场的体素（训练场不看这个）
    if busy ~= st.busy then
      st.busy = busy
      changed = true
    end
    -- 飞着：替身从 VOX_D 起拼；贴地（坦克）从 VOX_D_GROUND 起（见上面 farIn）。
    --   12-01（用户「然后就是游戏现在非常的卡」）：原来一条线——离地 150 格以上算飞着。直升机正好贴着这个高度飞、地面一起一伏，
    --   「飞着 / 贴地」每零点几秒翻一次，翻一次第五圈在体素那一块里的几百格替身（两千多个零件）就全拆 / 全拼一遍，一直在卡。
    --   现在两条线：离地 220 格以上才算飞着、落回 90 格以下才算贴地，翻过一次 5 秒内不再翻
    local aglC = p.Y - sample(p.X, p.Z, 512)
    local air = st.air == true
    if not inBattle then air = false
    elseif air then air = aglC >= 90
    else air = aglC > 220 end
    if air ~= (st.air == true) and (not inBattle or t - (st.airT or -1e9) > 5) then
      st.air, st.airT = air, t
      changed = true
    elseif st.air == nil then
      st.air = false
    end
    -- 最细一圈：要细的时候等手上的活都拼完再细一圈；要粗马上粗。
    --   12-01（卡顿）：高度、速度正好压在两档的线上时一会儿粗一会儿细，每翻一次最细那一圈七百多格（三千来个零件）拆了又拼——
    --   加滞回：按现在的高度、速度该比手上这一档细才往细里走；要粗得超出这一档的线三成才往粗里走，中间那一段保持不动
    local tgFine, tgCoarse = wantLevel(p, st.spd), wantLevel(p, st.spd, 1.3)
    local tg = st.target
    if tgCoarse > tg then tg = tgCoarse elseif tgFine < tg then tg = tgFine end
    if tg ~= st.target then
      if t - st.targetT > 0.6 or abs(tg - st.target) >= 2 then
        st.target, st.targetT = tg, t
      end
    else
      st.targetT = t
    end
    if st.target > st.act then
      st.act = st.target
      changed = true
    elseif st.target < st.act and #st.queue == 0 then
      st.act -= 1
      changed = true
    end
    -- 各圈的中心（按两倍格子对齐：细一圈的边正好落在粗一圈的格线上）
    for L = 1, NL do
      local lev = lv[L]
      local c2 = lev.c * 2
      local ox, oz = 2 * floor(p.X / c2 + 0.5), 2 * floor(p.Z / c2 + 0.5)
      if ox ~= lev.ox or oz ~= lev.oz then
        lev.ox, lev.oz = ox, oz
        lev.moved = true
      end
    end
    if changed then
      applyWidth()
      planAll()
    else
      for L = 1, NL do
        local lev = lv[L]
        if lev.moved or (L > 1 and lv[L - 1].moved) then planLevel(L) end
      end
    end
    for L = 1, NL do lv[L].moved = false end
  end

  -- 每帧拼一点：近的先；在补细的、活多的时候多给一点时间
  local function work()
    local q = st.queue
    if #q == 0 then
      reap(true)
      return
    end
    if not st.sorted then
      for _, cell in ipairs(q) do cell.pri = cellDist(cell) end
      table.sort(q, function(a, b) return a.pri > b.pri end)   -- 从尾巴拿：近的在后面
      st.sorted = true
    end
    local pk = clamp(G.perfK or 1, 0.5, 1.3)
    -- 活多（飞得快：前头一直有新的格子）给的时间跟着多（2 → 6 毫秒；原来 300 格以下一律 2 毫秒，排着的越积越多）
    local budget = ((st.target < st.act) and 0.006 or (0.002 + 0.004 * min(#q, 300) / 300)) * pk
    if st.hidden then budget = 0.004 end
    local t0 = now()
    while #q > 0 and now() - t0 < budget do
      local cell = table.remove(q)
      cell.queued = false
      if not cell.dead and lv[cell.L].cells[ck(cell.i, cell.k)] == cell then
        local ok, err = pcall(cellBuild, cell)
        if ok then
          st.built += 1
        else
          say(err)
        end
      end
    end
    flush()
    reap(#q == 0)
  end

  ---------------------------------------------------------------- 太阳动了：远的圈重新上色（见上面 shadeK；分几帧，一帧最多 0.6 毫秒）
  local Lighting = game:GetService("Lighting")
  local function recolor(cell)
    local sc, w = cell.sc, cell.w
    if not (sc and w and cell.built) then return end
    local ca, cb = shade(sc[1], sc[3], sc[5]), shade(sc[2], sc[4], sc[5])
    for j = 1, 4 do
      local p = w[j]
      local col = (j <= 2) and ca or cb
      if p.Color ~= col then p.Color = col end
    end
  end
  local function sunCheck()
    local ok, d = pcall(function() return Lighting:GetSunDirection() end)
    if not ok or typeof(d) ~= "Vector3" or d.Magnitude < 0.5 then return end
    d = d.Unit
    local sun = 2.2 * smoothstep(-0.03, 0.2, d.Y)   -- 太阳落到地平线下：没有直射了（月光照的夜里不拉）
    if SH.n > 0 and d:Dot(SH.L) > 0.99966 and abs(sun - SH.sun) < 0.05 then return end   -- 转了不到 1.5°
    SH.L, SH.sun, SH.n = d, sun, SH.n + 1
    local q = {}
    for L = 1, NL do
      if shadeA(lv[L].c) > 0 then
        for _, cell in pairs(lv[L].cells) do
          if cell.built and cell.sc then q[#q + 1] = cell end
        end
      end
    end
    st.recolor, st.recolorI = q, 1
  end
  local function recolorStep()
    local q = st.recolor
    if not q then return end
    local i, t1 = st.recolorI, now()
    while i <= #q and now() - t1 < 0.0006 do
      recolor(q[i])
      i += 1
    end
    st.recolorI = i
    if i > #q then st.recolor = nil end
  end
  G.hoggarFarShade = function() return SH, shadeA, shadeK end   -- 测试用

  local running = false
  local function clearAll()
    for L = 1, NL do
      local lev = lv[L]
      for key, cell in pairs(lev.cells) do
        cellRelease(cell)
        lev.cells[key] = nil
      end
      table.clear(lev.vc)
      lev.nv = 0
      lev.ox, lev.oz = nil, nil
    end
    table.clear(st.queue)
    st.nDying = 0
    st.recolor = nil
    flush()
  end
  -- 这一块的地形（高度、材质、颜色、体素那片的范围）：战场是这一局地图的 HT（阿哈加尔），训练场是 MapRange.FAR_T
  local function provider(zone)
    if zone == "range" then return Map.Range and Map.Range.FAR_T or nil end
    return Map.HT
  end
  function start(zone)
    clearAll()
    if zone == nil then
      local _, _, zn = camNow()
      zone = zn
    end
    cur = zone
    HT = provider(zone)
    if not HT or workspace:GetAttribute("FarMeshOff") then
      if folder then folder.Parent = nil end
      running = false
      return
    end
    sample, material = HT.sample, HT.material
    CX0, CX1, CZ0, CZ1 = HT.CORE.x0, HT.CORE.x1, HT.CORE.z0, HT.CORE.z1
    table.clear(COL)
    table.clear(MATE)
    for name, c in pairs(HT.COLORS) do
      COL[name] = { c[1] / 255, c[2] / 255, c[3] / 255 }
      local okM, m = pcall(function() return Enum.Material[name] end)
      MATE[name] = okM and m or SAND
      -- 训练场：照体素地形当时的材质颜色（服务器开服 SetMaterialColor 设的那套），和体素那片接得上
      if HT.liveColors and okM and m then
        local okC, cc = pcall(function() return workspace.Terrain:GetMaterialColor(m) end)
        if okC and typeof(cc) == "Color3" then COL[name] = { cc.R, cc.G, cc.B } end
      end
    end
    -- 砾石平原：零件的 Cobblestone 纹理是一块块铺路的大卵石，换成 Pebble（一地小圆石子）
    pcall(function() MATE.Cobblestone = Enum.Material.Pebble end)
    if not folder then
      folder = Instance.new("Folder")
      folder.Name = "HoggarFar"
    end
    folder.Parent = workspace
    st.hidden = false
    st.act, st.target = max(1, NL - 2), max(1, NL - 2)
    applyWidth()
    st.lastP = nil
    running = true
  end

  local zoneT = 0
  RunService.Heartbeat:Connect(function()
    if not running then   -- 这一块没有远处地形（没有高度函数）：半秒看一次镜头换没换块（进了训练场 / 回了战场再开）
      local t = now()
      if t - zoneT > 0.5 and not workspace:GetAttribute("FarMeshOff") then
        zoneT = t
        local _, _, zone = camNow()
        if zone ~= cur then start(zone) end
      end
      return
    end
    if not folder then return end
    local t = now()
    if t - st.lastPlan >= 0.1 then
      st.lastPlan = t
      local ok, err = pcall(step)
      if not ok then say(err) end
    end
    if t - (st.sunT or -1e9) >= 0.5 then
      st.sunT = t
      sunCheck()
    end
    work()
    recolorStep()
  end)

  G.onMap(function() start() end)
  start()

  ---------------------------------------------------------------- 画出来的地面多高（坦克战场外面；判撞地、摆石子用）
  local function cellH(cell, x, z)
    local c = lv[cell.L].c
    local u = (x - cell.i * c) / c
    local v = (z - cell.k * c) / c
    local h = cell.h
    if cell.d == 0 then
      if u >= v then return h[1] + u * (h[2] - h[1]) + v * (h[4] - h[2]) end
      return h[1] + v * (h[3] - h[1]) + u * (h[4] - h[3])
    end
    if u + v <= 1 then return h[1] + u * (h[2] - h[1]) + v * (h[3] - h[1]) end
    return h[4] + (1 - u) * (h[3] - h[4]) + (1 - v) * (h[2] - h[4])
  end
  function G.farGround(x, z)
    if not running or not HT then return nil end
    if x > CX0 and x < CX1 and z > CZ0 and z < CZ1 then return nil end
    for L = 1, NL do
      local lev = lv[L]
      if lev.ox then
        local c = lev.c
        local cell = lev.cells[ck(floor(x / c), floor(z / c))]
        if cell and cell.built and not cell.sunk then return cellH(cell, x, z) end
      end
    end
    return nil
  end

  -- 测试、性能面板看
  G.hoggarFarStats = function()
    local nC, per = 0, {}
    for L = 1, NL do
      local n = 0
      for _, cell in pairs(lv[L].cells) do
        if cell.built and not cell.dying then n += 1 end
      end
      per[L] = n
      nC += n
    end
    return { cells = nC, parts = st.nParts, free = #poolW + #poolS, queue = #st.queue, built = st.built, act = st.act, target = st.target,
      dying = st.nDying, levels = per, errs = st.errs, spd = st.spd, NL = NL, zone = cur, recolor = st.recolor and (#st.recolor - st.recolorI + 1) or 0,
      sunN = SH.n }
  end
  G.hoggarFarLevel = function(L) return lv[L] end
end

return HoggarFar

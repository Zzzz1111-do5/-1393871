--!native
--!optimize 2
-- 全面大战场（客户端）——阿哈加尔 65 × 65 公里的远处地形：坦克战场那一块（HoggarTerrain.CORE）是服务器写的体素，外面全是这里按同一个函数拼的地形
--   用户 12-01：「在飞机交战的区域 非常大的区域内 我永远看不到地图的边界」「整个做到65kmx65km」；
--   12-01 截图（三千米高空）：远处全是一块块平的色块、块之间漏出天——原来用客户端的可改网格（EditableMesh）建远处地形，
--   你那边根本建不出来：Roblox 要在游戏设置里开「Allow Mesh / Image APIs」、要实名，开了每台机器也只给八份左右的内存预算
--   （几千块远处网格远远不够），建 MeshPart 一次还要卡二十多毫秒。
--   现在不用 EditableMesh：三角形一片片用楔形零件（WedgePart，两块拼一个任意三角形）拼——Studio、上线、哪台机器都一样，没有预算
--   · 一圈套一圈（clipmap）：镜头脚下格子 32 格，往外每圈格子翻倍（64、128……2048），七圈、每圈 28 × 28 格（到镜头 ±2.9 万格）；
--     再往外是「远场」：2048 格一块的斜板（一格一个普通零件，照这一格四个角的高度摆平面），飞着铺到 ±8.2 万格（29 公里）、贴地 ±4.9 万格；
--     远场最外面一段慢慢抬到镜头的高度收口（像一只很浅的碗）：从天上往外看，地一直铺到地平线，底下不露天空盒下半截的蓝
--     （12-01 用户截图「远处一片蓝」「在1600米 能够看到全部的景象」）。
--     全是普通零件（楔形、方块，每块不超过 2048 格）：原来 4096 格以上的三圈用 SpecialMesh 把楔形放大——新版 Studio 按零件自己的
--     包围盒裁剪 / 遮挡剔除，放大出来的那部分常常被整块裁掉（论坛 2024-12～2025-09 好几个帖子，官方认了是包围盒对不上）
--   · 每圈跟着镜头挪：只拼挪进来的那两行 / 两列，挪出去的等新的拼好了再收（不出窟窿）
--   · 圈和圈的接缝（12-01 重做，用户截图「地形一层层错开、露着蓝缝」）：细的那圈最外面一排格子的外沿顶点不用自己的高度，
--     直接落在粗一圈的面上（粗圈的顶点照它的高度，粗圈一条边的中点取两头的平均）——两圈在接缝上是同一条折线，没有高低差、没有缝；
--     原来靠板的厚度遮（粗圈取周围最高、细圈取这一点，沙丘 / 山地里两边常差一两百格，板厚盖不住，从天上看一层层台阶、缝里露天）
--   · 飞得高、飞得快：最细的几圈不拼（看不出来，还省零件）；一下子换了地方（出生、复活）先拼粗的、再一圈圈往细里补
--   · 坦克战场那一块是体素：整格在里面的不拼；骑在边上的（只有最粗的几圈）沉下去一点、让体素盖着
--     服务器还在写体素时（workspace 属性 TerrainBusy）里面也拼一份沉下去的，写完收掉
--   · 离镜头远的那几圈（内圈半边 ≥ VOX_D）在体素那一块里也拼一份「替身」（12-01 用户「这个目前远处地型裁剪的太狠了看起来很出戏」）：
--     Roblox 的体素地形离镜头远了按画质就不画了（画质档越低越近），远处那片原来就是个窟窿、露出天；替身的点取周围九个点里最低的、
--     再沉下去一点——体素画着时盖住替身，体素没画时替身顶上。飞着的时候从 VOX_D 起就拼，地面上（坦克）从 VOX_D_GROUND 起
--   · 高度：最细一圈按地形函数的点；粗的在「这一点」和「周围五个点里最高的」中间取一半（山尖、岩顶不至于被削平，也不把整圈抬高一截）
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
  local NL = 7                   -- 圈数：格子 32 × 2^(L-1)，到 2048（一个零件最大 2048 格）
  local NHALF = { 14, 14, 14, 14, 14, 14, 14, 14, 14, 14 }   -- 每圈半边几格（偶数）
  local BIG = math.huge          -- 不再用 SpecialMesh 放大（见上面）
  -- 远场半边几格（格子同最粗那一圈）：44 格 = 9 万格——最外沿离镜头至少 43 格（88064 格），阿哈加尔的距离雾 88000 格雾满（LightLooks），
  --   最外面那一圈「幕」（见下面 curtain）整个在雾里。12-01 夜以前飞着 40 格、贴地 32 格，最外面一截靠把板抬起来收口（见 curtain 那段的说明）
  local NF_AIR, NF_GROUND = 44, 44
  local PEAK_K = 0.5             -- 粗的圈：这一点和周围最高之间取多少（0 就这一点、1 取最高）
  -- 明暗修匀（12-01 用户截图：一片片三角面各亮各的，「低模」的样子）：零件是平面，引擎按每片自己的朝向打光，一格里两片三角形朝向差一点
  --   亮度就差一截，满地锯齿似的明暗。这里照太阳方向把每片的颜色乘一个数，让它打完光的亮度等于「光滑曲面在这一点该有的亮度」
  --   （光滑的法线：三个顶点处地形函数的坡度平均）：亮度 ∝ 环境光 + 直射 × max(0, 法线·太阳)，SHADE_A 是环境光比直射（估：照阿哈加尔白天的
  --   光照设置，背光面大约是受光面的四成多）。估得不准也只是修得不够 / 略过一点，不会比不修更花
  local SHADE_A = 0.65
  do
    local a = workspace:GetAttribute("FarShadeA")
    if type(a) == "number" then SHADE_A = a end
  end
  local SHADOW_C = 64            -- 格子不超过这个的投影子
  local BLEND_C = 128            -- 格子不小于这个的：颜色按周围五个点平均（一大片的平均色，不会一格格地闪）；细的按这一点自己的材质色
  local MACRO_K = 0.12            -- 大尺度深浅的幅度（× HoggarTerrain.macro 的 −0.6～0.6：±7% 上下）
  local AO_K = 0.2               -- 环境光遮蔽（凹处暗多少）：体素那边没有，只淡淡一点（12-01「战区和战区外的颜色风格也要统一」）
  local VOX_D, VOX_D_GROUND = 3000, 7000   -- 体素那一块里拼替身：这一圈的内圈离镜头至少多远（飞着 / 镜头贴地）
  -- 开着流式加载（12-01 用户「把流逝加载开开 然后范围调大」：最小半径 2048 格、目标 8192 格）：体素地形也是一片片送来的，
  --   最小半径外面的那一圈可能还没到——替身从更近的地方就垫上（体素到了盖住它，没到的时候不露窟窿）
  -- （12-02 起不再因为开着流式加载就提前到 1500 / 2500：没送到的块按块单独照真高度垫了（voxProbe），
  --   提前垫只会在体素底下多压一大片零件、白画一层）
  -- 测试台（workspace 属性 FarMeshCfg = "圈数,半边格数[,远场半边格数]"）：调小了跑得快
  do
    local cfg = workspace:GetAttribute("FarMeshCfg")
    if type(cfg) == "string" then
      local a, b, f = cfg:match("^(%d+),(%d+),?(%d*)$")
      if a then
        NL = math.clamp(tonumber(a), 1, 7)
        for L = 1, NL do NHALF[L] = tonumber(b) end
        if f ~= "" then NF_AIR, NF_GROUND = tonumber(f), tonumber(f) end
      end
    end
  end

  local WORK_CAP = tonumber(workspace:GetAttribute("FarWorkCap"))
  local lv = {}
  for L = 1, NL do
    lv[L] = { L = L, c = C0 * 2 ^ (L - 1), n = NHALF[L], ox = nil, oz = nil, cells = {}, vc = {}, nv = 0, moved = false }
  end
  -- 远场：记成第 NL + 1 层（格子和最粗那一圈一样大、同一套格线），一格一块斜板
  local FL = NL + 1
  lv[FL] = { L = FL, c = lv[NL].c, n = NF_GROUND, ox = nil, oz = nil, cells = {}, vc = {}, nv = 0, moved = false, far = true }
  local FAR = lv[FL]
  FAR.rimY, FAR.r1, FAR.seq = nil, 0, 0   -- 收口：幕顶多高（rimY）；r1、seq 是原来「抬板」那套留下的（seq 现在只在整个重来时加）
  local st = {
    act = NL, target = NL, targetT = 0, queue = {}, sorted = true, built = 0, nParts = 0, nDying = 0,
    lastPlan = 0, busy = false, hidden = false, lastP = nil, spd = 0, lastT = now(), errs = 0,
    sun = nil, shadeSeq = 0, sweepL = 1, sweepKey = nil, enq = {}, sorts = 0, sortN = 0, workCap = WORK_CAP,
  }
  local Lighting = game:GetService("Lighting")
  -- 现在照着地面的那盏灯（太阳；落山以后是月亮）朝哪：明暗修匀用。转过 4° 以上记一个新版本（step 里慢慢把老版本的格子重新上色）
  local function sunNow()
    local d
    local a = workspace:GetAttribute("FarSunDir")   -- 预览 / 测试：定死
    if typeof(a) == "Vector3" and a.Magnitude > 0.1 then
      d = a.Unit
    else
      local ok, s = pcall(function() return Lighting:GetSunDirection() end)
      if ok and typeof(s) == "Vector3" and s.Y > 0.04 then
        d = s
      else
        local okM, m = pcall(function() return Lighting:GetMoonDirection() end)
        if okM and typeof(m) == "Vector3" and m.Y > 0.04 then d = m end
      end
    end
    local old = st.sun
    if (d == nil) ~= (old == nil) or (d and old and d:Dot(old) < 0.9976) then
      st.sun = d
      st.shadeSeq += 1
    end
  end
  local folder = nil
  local HT, sample, material = nil, nil, nil
  local cur = nil   -- 现在拼的是哪一块的地形："battle"（这一局的战场：Map.HT）/ "range"（训练场：Map.Range.FAR_T）
  local CX0, CX1, CZ0, CZ1 = 0, 0, 0, 0
  local DUNE1 = nil   -- 这张图的沙丘地块从离中心多远起是「纯」的（HoggarTerrain.DUNE1；没有的图 nil）
  local COL, MATE = {}, {}
  local P = V(0, 400, 0)
  -- 远处的沙色和近处统一（12-02 用户「远处的沙地和近处的颜色不一样」「我想看到颜色统一」，发了截图：近处金黄、远处一片发白）：
  --   近处是体素地形，Settings.lua 的「交战区沙色」默认把体素沙子压深压黄一档（−20，用户 12-01、12-02 两回说交战区发白）；远处零件原来照原色、
  --   零件的沙子材质本来就画得比体素淡——截图上近处约 (232, 172, 82)、四五公里外约 (240, 205, 145)（其中一成多是距离雾）。
  --   远处零件的沙色按 FAR_K 压到和近处一样的金黄；「交战区沙色」调了，远处按同样的比例跟着变（默认 −20 时正好是 FAR_K）。
  --   设置改了：顶点颜色缓存清掉、整片按新颜色慢慢重上一遍（同太阳转了）
  -- 12-02 晚用户又发截图说「颜色不一样」：交战区的体素（有沙纹、碎石那片）约 (227, 185, 86)，外面零件拼的那片 (248, 206, 98)——
  --   外面还亮一成、偏白一点；照这个比例再压（0.94, 0.84, 0.63 → 0.85, 0.745, 0.545）
  local FAR_K = { 0.85, 0.745, 0.545 }
  local function toneK(sv) return 1 + sv, 1 + sv * ((sv < 0) and 1.15 or 1), 1 + sv * ((sv < 0) and 1.5 or 1) end
  local function sandS() return tonumber(G.sandToneS) or -0.2 end
  local function sandFar(c)
    local r1, g1, b1 = toneK(sandS())
    local r0, g0, b0 = toneK(-0.2)
    return { math.clamp(c[1] * FAR_K[1] * r1 / r0, 0, 1), math.clamp(c[2] * FAR_K[2] * g1 / g0, 0, 1), math.clamp(c[3] * FAR_K[3] * b1 / b0, 0, 1) }
  end
  local function say(msg)
    if st.errs > 3 then return end
    st.errs += 1
    warn("[全面大战场] 远处地形：" .. tostring(msg))
  end

  ---------------------------------------------------------------- 零件池
  local PARK = CF(0, -60000, 0)
  local poolW, poolS, poolB = {}, {}, {}     -- 空着的楔形零件、SpecialMesh 楔形（不用了）、远场的方块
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
  local function takeB()
    local p = table.remove(poolB)
    if p then return p end
    p = Instance.new("Part")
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
  local function giveB(p)
    moveL[#moveL + 1] = p
    moveCF[#moveCF + 1] = PARK
    table.insert(poolB, p)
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
    elseif DUNE1 and (abs(x) == DUNE1 or abs(z) == DUNE1) and abs(x) <= DUNE1 and abs(z) <= DUNE1 then
      -- 正好在「纯沙丘」那一片的边线上：外面可能是沙丘地块的网格（Client/DuneTiles.lua）——按不抹平的面取，和网格的边对得上
      hv = (sample(x, z, 0))
    elseif L > 1 and not onCoreEdge(x, z) then
      hv = h + (max(h, h1, h2, h3, h4) - h) * PEAK_K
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
    -- （远的圈淡一点：一个点一个暗度，大三角形上平均下来反倒一片片花，像多面体——G 12-01 晚加的）
    local ao = 1 - AO_K * (1 - 0.7 * smoothstep(256, 2048, c)) * clamp((avg - h) / (1.2 * o + 4), 0, 1) ^ 0.8
    local s = ao / nAvg
    -- 大尺度深浅、冷暖（HoggarTerrain.macro，12-01「把远景做到以假乱真」）：一大片一大片深浅不一、顺风的沙纹，离坦克战场越远越足；
    --   幅度只有 ±7% 上下（不是一块块的斑：原来按噪声铺沙子被说过像迷彩）；冷暖只动一点红、蓝
    local mb, mw = 0, 0
    if HT.macro then mb, mw = HT.macro(x, z, c) end
    local kb = 1 + MACRO_K * mb
    v = { h = hv, r = r * s * kb * (1 + 0.035 * mw), g = g * s * kb, b = b * s * kb * (1 - 0.06 * mw), m = m0, gx = dx, gz = dz }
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
    -- 大小一样就不写（12-02：重拼的格子大多几何没变，原来每块照写一遍）
    if big then
      local sy, sz = min(h, 2048), min(l, 2048)
      local size = V(min(t, 2048), sy, sz)
      if p.Size ~= size then p.Size = size end
      local m = p:FindFirstChildOfClass("SpecialMesh")
      if m then
        local sc = V(1, h / sy, l / sz)
        if m.Scale ~= sc then m.Scale = sc end
      end
    else
      local size = V(t, min(h, 2048), min(l, 2048))
      if p.Size ~= size then p.Size = size end
    end
    moveL[#moveL + 1] = p
    moveCF[#moveCF + 1] = cf
  end

  ---------------------------------------------------------------- 格子
  -- cell = { L, i, k, sunk, w = { 四块 }, h = { h00, h10, h01, h11 }, d = 对角线（0：00—11，1：10—01）, built, dying, queued }
  local function cellRelease(cell)
    if cell.w then
      if cell.L == FL then
        for _, p in ipairs(cell.w) do giveB(p) end
      else
        local big = lv[cell.L].c >= BIG
        for _, p in ipairs(cell.w) do give(p, big) end
      end
      cell.w = nil
    end
    cell.built = false
  end
  -- 这一片（法线 nf，朝上）的颜色该乘多少：光滑法线取几个顶点坡度的平均（gx、gz 的和、几个顶点）
  local function shadeK(nf, gx, gz, nv)
    local sun = st.sun
    if not sun or SHADE_A <= 0 then return 1 end
    local ns = V(-gx / nv, 1, -gz / nv).Unit
    local k = (SHADE_A + max(0, ns:Dot(sun))) / (SHADE_A + max(0, nf:Dot(sun)))
    return clamp(k, 0.55, 1.7) ^ 0.4545   -- 颜色是 sRGB 的数，亮度按线性算：开 2.2 次方
  end
  local function triColor(va, vb, vc, pa, pb, pc)
    local g = 1
    if pa and st.sun then
      local n = (pb - pa):Cross(pc - pa)
      local m = n.Magnitude
      if m > 1e-6 then
        n = (n.Y >= 0) and n / m or n / -m
        g = shadeK(n, va.gx + vb.gx + vc.gx, va.gz + vb.gz + vc.gz, 3)
      end
    end
    return Color3.new(min(1, (va.r + vb.r + vc.r) / 3 * g), min(1, (va.g + vb.g + vc.g) / 3 * g), min(1, (va.b + vb.b + vc.b) / 3 * g))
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

  ---------------------------------------------------------------- 远场：一格一块斜板（照四个角的高度摆的平面），最外面一段抬到镜头的高度收口
  local FAR_T = 420   -- 板厚：相邻两块不共面，高低差靠侧面挡着（远场离镜头至少一万格，从哪看都是擦着地面的角度）
  -- （12-01 夜以前：离远场中心 r1 以外的板往镜头的高度抬着收口。远场中心每挪一次（喷气机三四秒一次），抬着的那一大圈板——几千块——
  --   全都要按新的中心重摆；一秒拼不完几百块，队列越排越长，近处该拼的反倒排不上（用户截图：39272 块零件、排着 13371 格、13 帧）。
  --   现在板一律不抬，地平线由最外面一圈「幕」封（见下面 curtain）：远场的板摆上以后就不再动）
  -- 这一格的平面：中心高、往 +X / +Z 每格升多少（四个角的最小二乘平面）
  local function farPlane(cell)
    local pl = cell.pl
    if pl and cell.plSeq == FAR.seq then return pl[1], pl[2], pl[3] end
    local c = FAR.c
    local i, k = cell.i, cell.k
    local x0, z0 = i * c, k * c
    local h00, h10, h01, h11 = vtx(FL, i, k).h, vtx(FL, i + 1, k).h, vtx(FL, i, k + 1).h, vtx(FL, i + 1, k + 1).h
    if cell.sunk then   -- 压着坦克战场（体素）那一块的：替身，沉下去一点（离镜头这么远体素不画；万一画着，体素盖住它）
      local s = 6 + c * 0.04
      h00, h10, h01, h11 = h00 - s, h10 - s, h01 - s, h11 - s
    end
    local hc = (h00 + h10 + h01 + h11) * 0.25
    local sx = ((h10 + h11) - (h00 + h01)) / (2 * c)
    local sz = ((h01 + h11) - (h00 + h10)) / (2 * c)
    cell.pl, cell.plSeq = { hc, sx, sz }, FAR.seq
    return hc, sx, sz
  end
  -- 这一格的板在它的角 (vi, vk) 上多高
  local function farCornerH(cell, vi, vk)
    local hc, sx, sz = farPlane(cell)
    local c = FAR.c
    return hc + sx * c * ((vi - cell.i) - 0.5) + sz * c * ((vk - cell.k) - 0.5)
  end
  local function cellBuildFar(cell)
    local c = FAR.c
    local hc, sx, sz = farPlane(cell)
    local i, k = cell.i, cell.k
    local tx = sqrt(1 + sx * sx)
    local ex = V(1 / tx, sx / tx, 0)
    local nrm = V(-sx, 1, -sz).Unit
    local ez = ex:Cross(nrm)
    -- 两个方向都有坡时这一格在斜面上是个平行四边形：板（长方形）按包住它算，再按 2048 封顶（陡的地方板短一点，留一道缝——擦着地面看过去看到的是后面那块板的侧面）
    local sh = sx * sz / tx
    local lx = min(2048, c * (tx + abs(sh)) * 1.004)
    local lz = min(2048, c * sqrt(max(1e-6, 1 + sz * sz - sh * sh)) * 1.004)
    local w = cell.w
    if not w then
      w = { takeB() }
      cell.w = w
    end
    local p = w[1]
    local size = V(lx, FAR_T, lz)
    if p.Size ~= size then p.Size = size end
    moveL[#moveL + 1] = p
    moveCF[#moveCF + 1] = fromMatrix(V((i + 0.5) * c, hc, (k + 0.5) * c) - nrm * (FAR_T * 0.5), ex, nrm, ez)
    local v00, v10, v01, v11 = vtx(FL, i, k), vtx(FL, i + 1, k), vtx(FL, i, k + 1), vtx(FL, i + 1, k + 1)
    local gk = shadeK(nrm, v00.gx + v10.gx + v01.gx + v11.gx, v00.gz + v10.gz + v01.gz + v11.gz, 4)
    local col = Color3.new(min(1, (v00.r + v10.r + v01.r + v11.r) * 0.25 * gk), min(1, (v00.g + v10.g + v01.g + v11.g) * 0.25 * gk),
      min(1, (v00.b + v10.b + v01.b + v11.b) * 0.25 * gk))
    if p.Color ~= col then p.Color = col end
    local m = v00.m
    if v10.m == v01.m or v10.m == v11.m then m = v10.m elseif v01.m == v11.m then m = v01.m end
    local mat = MATE[m] or Enum.Material.Sand
    if p.Material ~= mat then p.Material = mat end
    cell.seq = FAR.seq
    cell.h = nil
    cell.shSeq = st.shadeSeq
    cell.built = true
  end
  -- 远场的板只重新上色（太阳挪了；同 cellRecolor）：板的斜面（farPlane，同一版远场记着的）没变，只按新的太阳算颜色
  local function cellRecolorFar(cell)
    local hc, sx, sz = farPlane(cell)
    local i, k = cell.i, cell.k
    local nrm = V(-sx, 1, -sz).Unit
    local v00, v10, v01, v11 = vtx(FL, i, k), vtx(FL, i + 1, k), vtx(FL, i, k + 1), vtx(FL, i + 1, k + 1)
    local gk = shadeK(nrm, v00.gx + v10.gx + v01.gx + v11.gx, v00.gz + v10.gz + v01.gz + v11.gz, 4)
    local col = Color3.new(min(1, (v00.r + v10.r + v01.r + v11.r) * 0.25 * gk), min(1, (v00.g + v10.g + v01.g + v11.g) * 0.25 * gk),
      min(1, (v00.b + v10.b + v01.b + v11.b) * 0.25 * gk))
    local p = cell.w[1]
    if p.Color ~= col then p.Color = col end
    cell.shSeq = st.shadeSeq
    st.recolors = (st.recolors or 0) + 1
    local _ = hc
  end

  ---------------------------------------------------------------- 接缝：细圈外沿上的顶点落到粗一圈的面上
  -- 粗一圈（P 层；最粗那一圈外面是远场）的格子 (ip, kp) 画出来的面，在它的顶点 (vi, vk) 多高；那一格不在计划里返回 nil
  local function parentVH(P, ip, kp, vi, vk)
    local lev = lv[P]
    local cell = lev.cells[ck(ip, kp)]
    if not cell or cell.dying then return nil end
    if P == FL then return farCornerH(cell, vi, vk) end
    local h = vtx(P, vi, vk).h
    local sk = cell.sunk
    if sk == "far" then
      local c = lev.c
      local x, z = vi * c, vk * c
      if x > CX0 and x < CX1 and z > CZ0 and z < CZ1 then h -= 4 + c * 0.02 end
    elseif sk then
      h -= 6 + lev.c * 0.04
    end
    return h
  end
  -- 第 L 圈的顶点 (iv, kv) 在这一圈的外沿上：返回粗一圈在这一点的高度（没有粗圈的格子可以接：原样）
  --   粗圈的格子是这一圈的两倍：这一点要么正好是粗圈的顶点，要么是粗圈一条边的中点（取两头的平均——粗圈那条边上就是这么高）；
  --   远场和最粗那一圈同一套格线，都是顶点
  local function snapH(L, iv, kv, hOwn, bi0, bi1, bk0, bk1)
    local P = L + 1
    if P > FL then return hOwn end
    local half = P ~= FL
    local onI = iv == bi0 or iv == bi1
    local onK = kv == bk0 or kv == bk1
    if onI then
      local pi = half and iv // 2 or iv
      local ip = (iv == bi1) and pi or pi - 1
      if half and kv % 2 ~= 0 then
        local kp = (kv - 1) // 2
        local a, b = parentVH(P, ip, kp, pi, kp), parentVH(P, ip, kp, pi, kp + 1)
        if a and b then return (a + b) * 0.5 end
      else
        local pk = half and kv // 2 or kv
        local h = parentVH(P, ip, pk, pi, pk) or parentVH(P, ip, pk - 1, pi, pk)
        if h then return h end
      end
    end
    if onK then
      local pk = half and kv // 2 or kv
      local kp = (kv == bk1) and pk or pk - 1
      if half and iv % 2 ~= 0 then
        local ip = (iv - 1) // 2
        local a, b = parentVH(P, ip, kp, ip, pk), parentVH(P, ip, kp, ip + 1, pk)
        if a and b then return (a + b) * 0.5 end
      else
        local pi = half and iv // 2 or iv
        local h = parentVH(P, pi, kp, pi, pk) or parentVH(P, pi - 1, kp, pi, pk)
        if h then return h end
      end
    end
    return hOwn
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
    -- 接缝：这一格在这一圈最外面一排（cell.mb，planLevel 记的）——在外沿上的顶点落到粗一圈的面上
    if (cell.mb or 0) ~= 0 then
      local lev = lv[L]
      local bi0, bi1, bk0, bk1 = lev.ox - lev.n, lev.ox + lev.n, lev.oz - lev.n, lev.oz + lev.n
      if i == bi0 or k == bk0 then h00 = snapH(L, i, k, h00, bi0, bi1, bk0, bk1) end
      if i + 1 == bi1 or k == bk0 then h10 = snapH(L, i + 1, k, h10, bi0, bi1, bk0, bk1) end
      if i == bi0 or k + 1 == bk1 then h01 = snapH(L, i, k + 1, h01, bi0, bi1, bk0, bk1) end
      if i + 1 == bi1 or k + 1 == bk1 then h11 = snapH(L, i + 1, k + 1, h11, bi0, bi1, bk0, bk1) end
    end
    local p00, p10, p01, p11 = V(x0, h00, z0), V(x1, h10, z0), V(x0, h01, z1), V(x1, h11, z1)
    local d = (abs(h00 - h11) <= abs(h10 - h01)) and 0 or 1
    -- 板厚（12-01 晚用户截图：远处一道道蓝的横条——两圈接缝的地方外圈比里圈高、高出的比外圈的板还厚，从缝里看到了地底下的天）：
    --   0.12 格子 → 0.35 格子（1024 格的圈板厚 360 格），两圈高低差多少都盖得住；板顺着三角形的法线往下长，坡缓于 45° 不会从下面的坡里戳出来
    local t = 1 + 0.35 * c
    -- 贴着沙丘地块网格的那一排（一条边在「纯沙丘」的边线上）：板加厚——网格的边顺着沙丘起伏、这里是一条直线，高出来的那一截底下不露空
    if DUNE1 and (abs(x0) == DUNE1 or abs(x1) == DUNE1 or abs(z0) == DUNE1 or abs(z1) == DUNE1) then t = max(t, min(2000, 300 + 0.1 * c)) end
    local big = c >= BIG
    local w = cell.w
    if not w then
      w = { take(big), take(big), take(big), take(big) }
      cell.w = w
    end
    local A, B, Cc, D, E, F, ca, cb, ma, mb
    if d == 0 then
      A, B, Cc, D, E, F = p00, p10, p11, p00, p11, p01
      ca, cb = triColor(v00, v10, v11, p00, p10, p11), triColor(v00, v11, v01, p00, p11, p01)
      ma, mb = triMat(v00, v10, v11), triMat(v00, v11, v01)
    else
      A, B, Cc, D, E, F = p00, p10, p01, p10, p11, p01
      ca, cb = triColor(v00, v10, v01, p00, p10, p01), triColor(v10, v11, v01, p10, p11, p01)
      ma, mb = triMat(v00, v10, v01), triMat(v10, v11, v01)
    end
    local sh = (c <= SHADOW_C) and not cell.sunk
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
    cell.shSeq = st.shadeSeq
    cell.built = true
  end
  -- 只重新上色（12-02 卡顿排查：太阳每转过 4° 左右——游戏里十几二十秒——两千多个格子原来整格重拼一遍：重算三角形、改尺寸、挪位置，
  --   几何一点没变）：用拼的时候记下的最终高度（沉过、对过缝的 cell.h）和对角线（cell.d）按同样的办法算两片三角形的颜色，只改颜色
  local function cellRecolor(cell)
    local L = cell.L
    local c = lv[L].c
    local i, k = cell.i, cell.k
    local v00, v10, v01, v11 = vtx(L, i, k), vtx(L, i + 1, k), vtx(L, i, k + 1), vtx(L, i + 1, k + 1)
    local hh = cell.h
    local x0, z0 = i * c, k * c
    local x1, z1 = x0 + c, z0 + c
    local p00, p10, p01, p11 = V(x0, hh[1], z0), V(x1, hh[2], z0), V(x0, hh[3], z1), V(x1, hh[4], z1)
    local ca, cb
    if cell.d == 0 then
      ca, cb = triColor(v00, v10, v11, p00, p10, p11), triColor(v00, v11, v01, p00, p11, p01)
    else
      ca, cb = triColor(v00, v10, v01, p00, p10, p01), triColor(v10, v11, v01, p10, p11, p01)
    end
    local w = cell.w
    for j = 1, 4 do
      local p = w[j]
      local col = (j <= 2) and ca or cb
      if p.Color ~= col then p.Color = col end
    end
    cell.shSeq = st.shadeSeq
    st.recolors = (st.recolors or 0) + 1   -- 测试用
  end

  ---------------------------------------------------------------- 排活
  -- recol：只要重新上色（太阳挪了，几何一点没变）——work 里走 cellRecolor，不整格重拼；别的原因排的（要整格拼）把它清掉
  local function enqueue(cell, recol)
    if not recol then cell.recol = nil end
    if cell.queued then return end
    cell.queued = true
    if recol then cell.recol = true end
    local q = st.queue
    q[#q + 1] = cell
    st.sorted = false
    st.enq[cell.L] = (st.enq[cell.L] or 0) + 1   -- 各层排过多少格（性能面板、测试看：哪一层在反复重拼）
  end
  local function cellDist(cell)
    local c = lv[cell.L].c
    local dx = (cell.i + 0.5) * c - P.X
    local dz = (cell.k + 0.5) * c - P.Z
    return dx * dx + dz * dz
  end
  -- 等着收的格子单独记一张表（12-02 卡顿排查：原来 reap 每帧把七圈加远场全部格子——六千来个——翻一遍找它们，飞着几乎一直有等着收的）
  local dyingSet = {}
  local function kill(cell)
    if not cell.dying then
      cell.dying = now()
      st.nDying += 1
      dyingSet[cell] = true
    end
  end

  -- 这一圈现在该有哪些格子：和已有的比，多的排上、少的等新的拼好了再收
  --   mb：这一格在这一圈最外面一排的哪几边（西 1、东 2、北 4、南 8；0 不在最外面一排）——外沿上的顶点要落到粗一圈的面上（cellBuild），
  --   圈挪了以后原来在最外面的不在了、新到最外面的都要重拼；force：整个重排（粗圈哪些格子沉下去可能变了），最外面一排都重拼
  -- 服务器后台写体素地形时（地点文件没烘焙：workspace 属性 TerrainBusy）哪些 256 格的块已经写好了——客户端自己读一两个体素看，不用服务器发
  --   （12-02 用户「开飞机我会看见地图区块没加载出来」）：原来写的时候整片体素区底下垫一层「沉下去」的替身，没写到的块看着就是一块块凹坑；
  --   现在没写到的块按远处地形的真高度画（和外面接成一整片），写好了的块才让给体素（只在离得远、体素可能不画时垫沉下去的替身）
  local VCH = 256
  local voxOK = {}          -- [块号] = true：这一块的体素写好了
  local voxTodo = nil       -- 还没写好的块（一轮轮探）
  local voxIdx, voxNew = 1, 0
  local voxHave, voxHaveIdx = {}, 1   -- 写好了的块（开着流式加载时一轮轮复查：内存紧了 Roblox 会把远处的卸掉）
  local inHave = {}   -- [块号] = true：在 voxHave 里（被镜头附近那一轮先查出卸了的，条目留着，轮到它时再删；又到了不重复加）
  local inTodo = {}   -- [块号] = true：在 voxTodo 里（镜头附近那一轮先认出到了的，条目留着，voxStep 轮到它时再删；卸了不重复加）
  local nearOff, nearR, nearIdx = {}, -1, 1   -- 镜头附近先查的块偏移（由近到远）、按多大的半径排的、查到第几个
  local nearCache = {}   -- [半径] = 排好的偏移表
  local function vkey(cx, cz) return (cx + 4096) * 8192 + (cz + 4096) end
  local AIR = Enum.Material.Air
  local TERR = nil
  -- 读一小条体素（pcall 直接调它：每探一块不再现建一个闭包——开着流式加载时一帧要探十几块）。
  --   从地面往下读 20 格（12-02）：原来只读地面附近几格，那里被炮弹、核弹炸出坑（坑底比地面低 5.5 / 14 格，Map.height 不知道有坑）就全是空气，
  --   会当成「这块没送到 / 被卸了」、远处地形在坑上盖一块原高度的板——原来复查两分多钟一圈不显，镜头附近每帧查（voxNear）以后就会冒出来。
  --   壳有 24 格厚（Map.SHELL）、坑挖不穿：往下读到坑底下面的壳。可是不能读到服务器后台写之前垫的那层薄底（World.lua underlay：
  --   地图最低处往下 8 格，顶在 PLAIN − 8）——低洼处读到它会把没写的块当成写好了：下沿不低于它上面那一格
  local function readAt(x, z, h)
    TERR = TERR or workspace.Terrain
    local lo = max(h - 20, (Map.PLAIN or 12) - 8 + 4.5)   -- 换图时 PLAIN 跟着变：每次现取
    if lo > h - 1 then lo = h - 1 end
    return TERR:ReadVoxels(Region3.new(V(x - 2, lo, z - 2), V(x + 2, h + 4, z + 2)):ExpandToGrid(4), 4)
  end
  -- 换成往下打一条只认地形的射线（测试员 12-02 的 Script Profiler：ReadVoxels 占客户端脚本两成多）——先两种一起跑对一对：
  --   workspace 属性 VoxRayAB = true 时每探一次两种都做，记不一致几次、各花多少（F7 面板一行），不一致是 0 再换。只是统计，判法照旧用 ReadVoxels
  local rayAB = { n = 0, diff = 0, tv = 0, tr = 0, busyDiff = 0 }
  local rpTerr = RaycastParams.new()
  rpTerr.FilterType = Enum.RaycastFilterType.Include
  rpTerr.IgnoreWater = true
  local function rayAt(x, z, h)
    TERR = TERR or workspace.Terrain
    rpTerr.FilterDescendantsInstances = { TERR }
    local lo = max(h - 20, (Map.PLAIN or 12) - 8 + 4.5)
    if lo > h - 1 then lo = h - 1 end
    local wlo = floor(lo / 4) * 4   -- ReadVoxels 按 4 格一格读：窗口下沿落在格线上；终点抬 0.25（落在垫底顶面上的不算，同 ReadVoxels）
    return workspace:Raycast(V(x, h + 24, z), V(0, (wlo + 0.25) - (h + 24), 0), rpTerr) ~= nil
  end
  local function voxProbe(cx, cz, ox, oz)
    -- 这一块最后写的那一份（后台按 16 份写：最后一份在 +X +Z 角上）的中间，地面那一层体素；ox、oz 给了就看块里那一点（镜头附近认「刚到」时再看对角）
    local x, z = cx * VCH + (ox or 224), cz * VCH + (oz or 224)
    local h = Map.height(x, z)
    if type(h) ~= "number" or h ~= h then return false end
    local ab = workspace:GetAttribute("VoxRayAB") == true
    local t0 = ab and os.clock() or 0
    local ok, mats = pcall(readAt, x, z, h)
    local res = false
    if ok and type(mats) == "table" then
      for _, a in ipairs(mats) do
        for _, b in ipairs(a) do
          for _, m in ipairs(b) do
            if m ~= AIR then res = true break end
          end
          if res then break end
        end
        if res then break end
      end
    end
    if ab then
      local t1 = os.clock()
      local okR, rr = pcall(rayAt, x, z, h)
      local t2 = os.clock()
      rayAB.n += 1
      rayAB.tv += t1 - t0
      rayAB.tr += t2 - t1
      if okR and rr ~= res then
        rayAB.diff += 1
        if workspace:GetAttribute("TerrainBusy") == true then rayAB.busyDiff += 1 end
      end
    end
    return res
  end
  G.voxRayAB = function() return rayAB end   -- 性能面板、测试看
  -- 每帧探几块（后台写着时才探）；有块变成写好了返回 true。还没写好的块每 4 秒按离镜头远近重排一次：
  --   服务器先写真人身边的，近处的先探，看得见的地方状态变得最快
  local voxSortT = -1e9
  -- 还没到的块按离镜头远近排（近的先探）：12-02 卡顿排查——原来每 4 秒把整张表重建（六千多块、每块一张新表）再整体排序；
  --   表是一直跟着改的（到了的删掉、卸掉的补回来），只用重排：按 512 格一桶分（近的桶在前），不建新表、不用比较函数
  local VB = 512
  local voxBk = {}
  local function voxOrder(list, cam)
    local nb = 0
    for _, c in ipairs(list) do
      local dx, dz = (c[1] + 0.5) * VCH - cam.X, (c[2] + 0.5) * VCH - cam.Z
      local d2 = dx * dx + dz * dz
      c[3] = d2
      local b = floor(sqrt(d2) / VB) + 1
      local bk = voxBk[b]
      if not bk then bk = {} voxBk[b] = bk end
      bk[#bk + 1] = c
      if b > nb then nb = b end
    end
    local i = 0
    for b = 1, nb do
      local bk = voxBk[b]
      if bk then
        for j = 1, #bk do
          i += 1
          list[i] = bk[j]
          bk[j] = nil
        end
      end
    end
  end
  -- fdt：这一帧多长（秒）。探多少按每秒的量摊到每一帧（12-02 卡顿排查：原来跟着 0.1 秒一拍的规划走，在同一帧里一口气探 24 块——
  --   二十几次 ReadVoxels 挤在一帧里，每 0.1 秒顿一下）：找新到的每秒 240 块（一整轮都没有新的：每秒 60 块）、复查写好了的每秒 40 块，同原来
  local function voxStep(fdt, t, cam)
    if not voxTodo then
      voxSortT = t
      local list = {}
      table.clear(inTodo)
      for cx = math.floor(CX0 / VCH), math.ceil(CX1 / VCH) - 1 do
        for cz = math.floor(CZ0 / VCH), math.ceil(CZ1 / VCH) - 1 do
          local key = vkey(cx, cz)
          if not voxOK[key] then
            list[#list + 1] = { cx, cz, 0 }
            inTodo[key] = true
          end
        end
      end
      voxOrder(list, cam)
      voxTodo = list
      voxIdx = 1
    elseif t - voxSortT > 4 then
      voxSortT = t
      voxOrder(voxTodo, cam)
      voxIdx = 1
    end
    local got = false
    -- 一整轮探下来没有新的（比如离镜头一万六千格以外、一直送不到的那几块）：降到每秒 60 块，有新的再回到每秒 240 块
    local idle = (st.voxIdle or 0) >= #voxTodo
    st.qTodo = min((st.qTodo or 0) + (idle and 60 or 240) * fdt, 48)
    local n = floor(st.qTodo)
    st.qTodo -= n
    for _ = 1, min(n, #voxTodo) do
      if voxIdx > #voxTodo then voxIdx = 1 end
      local c = voxTodo[voxIdx]
      if voxProbe(c[1], c[2]) then
        local key = vkey(c[1], c[2])
        local was = voxOK[key]   -- 镜头附近那一轮（voxNear）已经认出来了的：只把这一条删掉，不用再重排
        voxOK[key] = true
        if not inHave[key] then
          inHave[key] = true
          voxHave[#voxHave + 1] = { c[1], c[2] }
        end
        voxTodo[voxIdx] = voxTodo[#voxTodo]
        voxTodo[#voxTodo] = nil
        inTodo[key] = nil
        if not was then
          voxNew += 1
          got = true
        end
        st.voxIdle = 0
      else
        voxIdx += 1
        st.voxIdle = (st.voxIdle or 0) + 1
      end
      if #voxTodo == 0 then break end
    end
    -- 开着流式加载：写好了的也一轮轮复查（每秒 40 块；镜头附近的另外每帧查，见下面 voxNear）——内存紧的时候 Roblox 会把远处的卸掉，
    --   卸了的改回「没有」、按真高度垫上
    if G.streaming and #voxHave > 0 then
      st.qHave = min((st.qHave or 0) + 40 * fdt, 8)
      local nh = floor(st.qHave)
      st.qHave -= nh
      for _ = 1, min(nh, #voxHave) do
        if voxHaveIdx > #voxHave then voxHaveIdx = 1 end
        local c = voxHave[voxHaveIdx]
        local key = vkey(c[1], c[2])
        local was = voxOK[key]
        if was and voxProbe(c[1], c[2]) then
          voxHaveIdx += 1
        else
          voxOK[key] = nil
          inHave[key] = nil
          voxHave[voxHaveIdx] = voxHave[#voxHave]
          voxHave[#voxHave] = nil
          if was then   -- 这一次才发现卸了（镜头附近那一轮先发现的已经排进去了）
            if voxTodo and not inTodo[key] then
              voxTodo[#voxTodo + 1] = { c[1], c[2], 0 }
              inTodo[key] = true
            end
            got = true
            st.rrLost = (st.rrLost or 0) + 1   -- 性能面板：地形块被卸了几次（内存紧了 Roblox 卸的）
          end
        end
      end
    end
    return got
  end
  -- 镜头附近先查（12-02 用户「开飞机我会看见地图区块没加载出来」）：开着流式加载时，内存紧了 Roblox 会把送来的地形块卸掉；
  --   上面 voxStep 那一轮复查跟着远处地形的规划走（0.1 秒一次、一次 4 块），六千多块轮一圈要两分多钟——
  --   可镜头 VOX_D（飞着 3000 格、贴地 7000 格）以内是不垫替身的，这一圈里的块被卸了就一直露着空。
  --   这里每帧都查（不等 0.1 秒那一拍）：按离镜头由近到远的偏移，每秒接着往下查 360 块（60 帧时一帧 6 块）——飞着一秒半、贴地七八秒查完一圈；
  --   写好了的看被没被卸（卸了的改回「没有」、排回待探的队，远处地形半秒内按真高度垫上），没到的看到没到（到了马上让给体素）
  local function voxNear(cam, nmax)
    local R = (st.air and VOX_D or VOX_D_GROUND) + VCH
    if R ~= nearR then
      nearR, nearIdx = R, 1
      nearOff = nearCache[R]   -- 飞着 / 贴地两张，各排一次就留着（贴地那张三千多项，一切换就重排会顿一下）
      if not nearOff then
        nearOff = {}
        local m = math.ceil(R / VCH) + 1
        for dx = -m, m do
          for dz = -m, m do
            -- 这一块离镜头所在那一块最近的地方（偏保守：按块的边算）
            local ex, ez = max(abs(dx) - 1, 0) * VCH, max(abs(dz) - 1, 0) * VCH
            local d = sqrt(ex * ex + ez * ez)
            if d <= R then nearOff[#nearOff + 1] = { dx, dz, d } end
          end
        end
        table.sort(nearOff, function(a, b) return a[3] < b[3] end)
        nearCache[R] = nearOff
      end
    end
    local ccx, ccz = floor(cam.X / VCH), floor(cam.Z / VCH)
    local bx0, bx1 = floor(CX0 / VCH), math.ceil(CX1 / VCH) - 1
    local bz0, bz1 = floor(CZ0 / VCH), math.ceil(CZ1 / VCH) - 1
    local nOff = #nearOff
    local probed, looked = 0, 0
    local got = false
    while probed < nmax and looked < min(nOff, 256) do   -- 一帧最多翻 256 个偏移（战场外的偏移不算探）
      looked += 1
      if nearIdx > nOff then nearIdx = 1 end
      local o = nearOff[nearIdx]
      nearIdx += 1
      local cx, cz = ccx + o[1], ccz + o[2]
      if cx >= bx0 and cx <= bx1 and cz >= bz0 and cz <= bz1 then
        local key = vkey(cx, cz)
        probed += 1
        local here = voxProbe(cx, cz)
        -- 认「刚到」要对角两个点都在：流式加载送地形的单位要是比 256 格的块小，送到一半时一角先到——原来认得慢碰巧没事，现在一帧就认
        if here and not voxOK[key] then here = voxProbe(cx, cz, 32, 32) end
        if voxOK[key] then
          if not here then
            voxOK[key] = nil   -- voxHave 里那一条留着（inHave 还是 true），那一轮轮到它时删
            if voxTodo and not inTodo[key] then
              voxTodo[#voxTodo + 1] = { cx, cz, 0 }
              inTodo[key] = true
            end
            got = true
            st.nearLost = (st.nearLost or 0) + 1   -- 测试、性能面板用：镜头附近查出来卸了的块
          end
        elseif here then
          -- 刚送到 / 刚写好的（飞进新的一片时）：马上让给体素——等 voxStep 那一轮（几千块轮着找）转到它要好几秒，
          --   这几秒里远处地形照真高度画的格子和体素叠在一起（一块块插来插去的面）。voxTodo 里那一条留着，轮到它时删
          voxOK[key] = true
          if not inHave[key] then
            inHave[key] = true
            voxHave[#voxHave + 1] = { cx, cz }
          end
          got = true
          st.nearGot = (st.nearGot or 0) + 1
        end
      end
    end
    return got
  end
  -- 一个格子（x0..x1, z0..z1）里的块：0 一块都没写好、1 全写好了、2 一半一半
  local function voxState(x0, z0, x1, z1)
    local any, all = false, true
    for cx = math.floor(x0 / VCH), math.ceil(x1 / VCH) - 1 do
      for cz = math.floor(z0 / VCH), math.ceil(z1 / VCH) - 1 do
        if voxOK[vkey(cx, cz)] then any = true else all = false end
        if any and not all then return 2 end
      end
    end
    return all and 1 or 0
  end
  HoggarFar.voxDone = function() local n = 0 for _ in pairs(voxOK) do n += 1 end return n, voxTodo and #voxTodo or nil, st.nearLost or 0 end   -- 测试用
  G.hoggarFarVoxDone = HoggarFar.voxDone
  -- 测试用：块的状态全部清掉（像刚进图：一块都没认过）
  G.hoggarFarVoxReset = function()
    table.clear(voxOK)
    table.clear(inHave)
    table.clear(inTodo)
    table.clear(voxHave)
    voxTodo, voxHaveIdx = nil, 1
    st.voxIdle = 0
  end

  local function planLevel(L, force)
    local lev = lv[L]
    lev.anyCh = false   -- 这一圈有没有格子变了（新拼、收掉、沉不沉换了）：细一圈最外一排的顶点要落到这一圈的面上，变了就得重新对缝
    if not lev.ox then return end
    local n, c = lev.n, lev.c
    local cells = lev.cells
    if L < st.act then   -- 没开的圈（太细）：都收（等粗的拼好）
      for _, cell in pairs(cells) do
        if not cell.dying then lev.anyCh = true end
        kill(cell)
      end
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
    local dt = (cur == "battle") and G.duneTiles or nil   -- 沙丘地块导入了网格（Client/DuneTiles.lua）：归它画的格子这里不拼
    if dt and not dt.on then dt = nil end
    -- 最细那一圈自己：飞得高 / 快时它是第 5、6 圈（格子 512、1024，半边七千到一万四千格）——圈里离镜头远的那一大片，体素一样可能不画。
    --   12-01 夜以前最细那一圈在体素那一块里一律不垫（那时它最多是 128 格的格子、半边不到两千格，都在体素画得到的范围里）；
    --   现在按格子看：这一格离圈中心（最近的那条边）够远就垫替身（预览图里飞机前下方一道蓝缝就是这里）
    local vd = st.air and VOX_D or VOX_D_GROUND
    local own = (L == st.act) and not farIn
    local cxr, czr = lev.ox * c, lev.oz * c
    for i = lev.ox - n, lev.ox + n - 1 do
      local x0 = i * c
      local x1 = x0 + c
      local inX = x0 >= CX0 and x1 <= CX1
      local tX = x1 > CX0 and x0 < CX1
      local holeI = i >= hi0 and i <= hi1
      local dxr = own and max(x0 - cxr, cxr - x1, 0) or 0
      for k = lev.oz - n, lev.oz + n - 1 do
        if not (holeI and k >= hk0 and k <= hk1) then
          local z0 = k * c
          local z1 = z0 + c
          local fi = farIn
          if own and max(dxr, z0 - czr, czr - z1) >= vd then fi = true end
          if dt and dt.covers(x0, z0, x1, z1) then
            -- 网格画
          elseif inX and z0 >= CZ0 and z1 <= CZ1 then
            -- 体素还在写（没烘焙）/ 离镜头远（体素可能不画了）：拼一份替身垫着——里面的点取周围最低、再沉一点，战场边线上的点不动
            --   （12-01 夜：原来体素还在写时整格一起沉，战场四周一圈台阶，从天上看是一道黑线）
            --   12-02：体素还在写时按块看——这一格里的块一块都没写好：照真高度画（和外面接成一整片，不是一块块凹坑）；
            --   全写好了：同没在写（只有离得远才垫沉下去的替身）；一半一半：沉下去的替身
            if busy then
              local vs = voxState(x0, z0, x1, z1)
              if vs == 0 then want[ck(i, k)] = false
              elseif vs == 2 or fi then want[ck(i, k)] = "far" end
            elseif fi then
              want[ck(i, k)] = "far"
            end
          else
            local ride = tX and z1 > CZ0 and z0 < CZ1   -- 骑在坦克战场边上的：沉下去（远的几圈按替身拼）
            want[ck(i, k)] = ride and (fi and "far" or true) or false
          end
        end
      end
    end
    local bi0, bi1, bk0, bk1 = lev.ox - n, lev.ox + n, lev.oz - n, lev.oz + n
    local function maskOf(i, k)
      local m = 0
      if i == bi0 then m += 1 end
      if i + 1 == bi1 then m += 2 end
      if k == bk0 then m += 4 end
      if k + 1 == bk1 then m += 8 end
      return m
    end
    for key, cell in pairs(cells) do
      local w = want[key]
      if w == nil then
        if not cell.dying then lev.anyCh = true end
        kill(cell)
      else
        if cell.dying then
          cell.dying = nil
          st.nDying -= 1
          dyingSet[cell] = nil
          lev.anyCh = true
        end
        local mb = maskOf(cell.i, cell.k)
        if w ~= cell.sunk then lev.anyCh = true end
        if w ~= cell.sunk or mb ~= (cell.mb or 0) or (force and mb ~= 0) then
          cell.sunk = w
          cell.mb = mb
          enqueue(cell)
        end
        want[key] = nil
      end
    end
    for key, w in pairs(want) do
      local cell = { L = L, i = key // 2097152 - 1048576, k = key % 2097152 - 1048576, sunk = w, built = false }
      cell.mb = maskOf(cell.i, cell.k)
      cells[key] = cell
      enqueue(cell)
      lev.anyCh = true
    end
    trimVerts(lev)
  end
  -- 远场该有哪些格子：最粗那一圈外面一直到 ±FAR.n 格；压着坦克战场那一块的按替身（沉下去）。板摆上以后不再动
  local function planFar()
    local base = lv[NL]
    if not base.ox then return end
    local c = FAR.c
    FAR.ox, FAR.oz = base.ox, base.oz
    local n = FAR.n
    local hi0, hi1 = base.ox - base.n, base.ox + base.n - 1
    local hk0, hk1 = base.oz - base.n, base.oz + base.n - 1
    local cells = FAR.cells
    local want = {}
    local dt = (cur == "battle") and G.duneTiles or nil
    if dt and not dt.on then dt = nil end
    for i = FAR.ox - n, FAR.ox + n - 1 do
      local x0 = i * c
      local tX = x0 + c > CX0 and x0 < CX1
      local holeI = i >= hi0 and i <= hi1
      for k = FAR.oz - n, FAR.oz + n - 1 do
        if not (holeI and k >= hk0 and k <= hk1) then
          local z0 = k * c
          if not (dt and dt.covers(x0, z0, x0 + c, z0 + c)) then
            want[ck(i, k)] = tX and z0 + c > CZ0 and z0 < CZ1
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
          dyingSet[cell] = nil
        end
        if w ~= cell.sunk then
          cell.sunk = w
          enqueue(cell)
        end
        want[key] = nil
      end
    end
    for key, w in pairs(want) do
      local cell = { L = FL, i = key // 2097152 - 1048576, k = key % 2097152 - 1048576, sunk = w, built = false }
      cells[key] = cell
      enqueue(cell)
    end
    trimVerts(FAR)
  end
  ---------------------------------------------------------------- 地平线的收口：远场最外沿立一圈「幕」
  -- 地是平的、没有曲率：铺得再远，最外沿到地平线之间总剩一条缝（离地 4000 格、铺到 9 万格：2.5°），缝里露的是天。
  --   远场最外沿立一圈竖着的板，从地面以下立到比镜头低一丝，缝就封上了。板离镜头 ≥ 88064 格——阿哈加尔的距离雾 88000 格雾满，
  --   整圈都在雾里，看上去就是地平线那一抹霾；雾近的图（训练场）是一片平的远地。
  --   每段宽一格（2048）、高 2048，不够高就往下叠（飞到一万米叠十几层；最下面那层伸到地底下）：只挪位置、不改大小。
  --   远场中心挪了、镜头高度变了 30 格以上才重摆——几百块，BulkMoveTo 一次摆完
  local CUR = { parts = {}, key = nil, n = 0 }
  local ROT90 = CFrame.Angles(0, math.pi / 2, 0)
  local function curtainHide()
    if not CUR.key then return end
    for _, q in ipairs(CUR.parts) do
      moveL[#moveL + 1] = q
      moveCF[#moveCF + 1] = PARK
    end
    CUR.key, CUR.n = nil, 0
  end
  local function curtainUpdate()
    local rimY = FAR.rimY
    if not rimY or not FAR.ox or st.hidden or not HT then
      curtainHide()
      return
    end
    local c, n = FAR.c, FAR.n
    local yBot = (HT.PLAIN or 0) - 400
    local hgt = rimY - yBot
    if hgt < 8 then
      curtainHide()
      return
    end
    local ns = clamp(math.ceil(hgt / 2048), 1, 16)
    local key = string.format("%d,%d,%d,%d,%d", FAR.ox, FAR.oz, n, ns, floor(rimY / 30 + 0.5))
    if key == CUR.key then return end
    CUR.key = key
    local parts = CUR.parts
    local need = 8 * n * ns
    if #parts < need then
      local sc = COL.Sand or { 0.93, 0.75, 0.44 }
      local col = Color3.new(sc[1], sc[2], sc[3])
      local size = V(min(2048, c), 2048, 8)   -- 零件最大 2048 格：一段正好一格宽，相邻两段边挨边
      for _ = #parts + 1, need do
        local q = Instance.new("Part")
        q.Name = "Rim"
        q.Anchored = true
        q.CanCollide, q.CanQuery, q.CanTouch = false, false, false
        q.CastShadow = false
        q.Locked = true
        q.TopSurface, q.BottomSurface = Enum.SurfaceType.Smooth, Enum.SurfaceType.Smooth
        q.Material = Enum.Material.Sand
        q.Color = col
        q.Size = size
        q.CFrame = PARK
        q.Parent = folder
        st.nParts += 1
        parts[#parts + 1] = q
      end
    end
    local x0, z0 = (FAR.ox - n) * c, (FAR.oz - n) * c
    local x1, z1 = (FAR.ox + n) * c, (FAR.oz + n) * c
    local idx = 0
    for sI = 0, ns - 1 do
      local y = rimY - 1024 - sI * 2048
      for j = 0, 2 * n - 1 do
        local a = (j + 0.5) * c
        moveL[#moveL + 1] = parts[idx + 1]
        moveCF[#moveCF + 1] = CF(x0 + a, y, z0)
        moveL[#moveL + 1] = parts[idx + 2]
        moveCF[#moveCF + 1] = CF(x0 + a, y, z1)
        moveL[#moveL + 1] = parts[idx + 3]
        moveCF[#moveCF + 1] = CF(x0, y, z0 + a) * ROT90
        moveL[#moveL + 1] = parts[idx + 4]
        moveCF[#moveCF + 1] = CF(x1, y, z0 + a) * ROT90
        idx += 4
      end
    end
    for i = idx + 1, #parts do
      moveL[#moveL + 1] = parts[i]
      moveCF[#moveCF + 1] = PARK
    end
    CUR.n = idx
    flush()
  end

  -- 先粗后细：细的那圈最外面一排要看粗一圈现在有哪些格子、沉没沉
  local function planAll()
    planFar()
    for L = NL, 1, -1 do planLevel(L, true) end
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
  local byL = {}   -- reap 用：等着收的按圈分开，照原来的先后（细的圈先）一圈圈看——收不收要看上下两圈的格子在不在
  local function reap(force)
    if st.nDying <= 0 then return end
    local t = now()
    for L = 1, FL do
      local b = byL[L]
      if b then table.clear(b) else byL[L] = {} end
    end
    for cell in pairs(dyingSet) do
      if cell.dying then
        local b = byL[cell.L]
        b[#b + 1] = cell
      else
        dyingSet[cell] = nil
      end
    end
    -- 一帧最多收 400 格（12-02：队列一空 force 把成千上万格一帧全收了、零件一次全挪走——一下卡顿；剩下的下一帧接着收）
    local nRel = 0
    for L = 1, FL do
      local cells = lv[L].cells
      for _, cell in ipairs(byL[L]) do
        if nRel >= 400 then break end
        local age = t - cell.dying
        if force or age > 6 or (age > 0.8 and (cell.sunk or not cell.built or fineCovers(cell) or coarseCovers(cell))) then
          nRel += 1
          if cell.queued then cell.dead = true end
          cellRelease(cell)
          local key = ck(cell.i, cell.k)
          if cells[key] == cell then cells[key] = nil end
          dyingSet[cell] = nil
          st.nDying -= 1
        end
      end
    end
    flush()
  end

  ---------------------------------------------------------------- 主循环
  -- 镜头在哪、画不画、该拼哪一块：战场照镜头拼；训练场照镜头拼训练场那一套；大厅收起来、照战场中间先拼着（出生时周围已经有了）
  local camGood = V(0, 400, 0)
  local function camNow()
    local c = workspace.CurrentCamera
    if not c then return V(0, 400, 0), false, "battle" end
    local p = c.CFrame.Position
    -- 镜头的位置有一帧不是正常的数（NaN、无穷大；12-02 凌晨用户截图的红字就是非数的坐标传进了取高函数）：照上一次正常的位置
    local ps = p.X + p.Y + p.Z
    if ps - ps ~= 0 then p = camGood else camGood = p end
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
    -- 飞得快（喷气机）不加宽：圈越宽、每挪一次要重拼的越多，快的时候正是拼不过来的时候（450 格 / 秒以上不加，慢回 250 以下再加）
    if st.spd > 450 then st.fast = true elseif st.spd < 250 then st.fast = false end
    local bs = (not st.fast) and BONUS[math.min(st.act - 1, 5)] or nil
    for L = 1, NL do
      local d = L - st.act + 1
      lv[L].n = NHALF[L] + ((bs and d >= 1 and d <= 3) and bs[d] or 0)
    end
  end
  G.farWidth = function() local t = {} for L = 1, NL do t[L] = lv[L].n end return t end   -- 测试用

  -- 最细拼到哪一圈：离地越高、飞得越快越粗（格子 ≥ 离地 / 12、≥ 每秒飞过的一半）
  --   速度那一项 12-01 夜以前是 / 11：喷气机 1063 格 / 秒、离地三千多格时最细拼到第 3 圈（128 格的格子）——这一圈按 256 格对齐，
  --   一秒挪四次、每次两排连接缝重拼一百多格，光这一圈一秒就要拼三四百格，再加上粗的几圈一秒七八百格；真机一帧拼二三十格，
  --   帧率一低就拼不完、越排越多（用户截图：排着 13371 格，脚下只剩远场的大平板）。现在一圈一秒最多挪一次上下：
  --   1063 格 / 秒拼到第 5 圈（512 格），一秒两百来格，13 帧也拼得完；直升机、坦克照旧（速度那一项不起作用）
  --   k：滞回用（见下面 step 里「最细一圈」）。不给 k = 「可以细到哪一圈」，给 k = 「非粗到哪一圈不可」：
  --     离地那一项除以 k（要粗得超出三成）；速度那一项是硬门槛——该粗马上粗（不然队列马上排起来），要细回去得慢下来三成
  local function wantLevel(p, spd, k)
    local g = sample(p.X, p.Z, 512)
    local agl = max(0, p.Y - g)
    local cw = max(C0, agl / 12 / (k or 1), spd / 2 * (k and 1 or 1.3))
    local L = floor(math.log(max(cw, C0) / C0, 2) + 1e-6) + 1
    return clamp(L, 1, max(1, NL - 2))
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
    st.camP = inBattle and p or nil   -- voxNear 每帧用（镜头 0.1 秒挪不了几块）
    sunNow()
    if COL.Sand0 and st.sandS ~= sandS() then   -- 「交战区沙色」改了：远处的沙子跟着重上色（同太阳转了那样慢慢扫一遍）
      st.sandS = sandS()
      COL.Sand = sandFar(COL.Sand0)
      for L = 1, FL do table.clear(lv[L].vc) lv[L].nv = 0 end
      st.shadeSeq += 1
    end
    -- 太阳转了：手上没活的时候一点点把老版本的格子重新上色（一次看 240 格）
    if #st.queue == 0 then
      local L, key = st.sweepL, st.sweepKey
      local cells = lv[L].cells
      if key ~= nil and cells[key] == nil then key = nil end
      for _ = 1, 240 do
        local cell
        key, cell = next(cells, key)
        if key == nil then
          L = (L % FL) + 1
          cells = lv[L].cells
          break
        end
        if cell.built and not cell.dying and cell.shSeq ~= st.shadeSeq then enqueue(cell, true) end
      end
      st.sweepL, st.sweepKey = L, key
    end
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
    -- 进图前先加载（Client/TestLoad.lua：盖着加载画面、镜头先摆到出生点，12-01 深夜用户「我进地图前 先让地图预加载好再进去」）：
    --   照出来时的速度定铺多细——镜头这时不动（速度是 0），按 0 铺细了，一出来（喷气机一秒上千格）马上又得换粗一档，细的那几圈白铺
    local pre = G.preload
    if pre and (pre.spd or 0) > st.spd then st.spd = pre.spd end
    if inBattle == st.hidden then
      st.hidden = not inBattle
      if folder then folder.Parent = inBattle and workspace or nil end
    end
    -- 服务器在写战场的体素（训练场不看这个）；开着流式加载（地点文件里开着：只在内存紧时卸，见 tools/build_rbxlx.py）时也当成「有的块可能还没有」——
    --   没送到的块和没写到的一样，按真高度垫远处地形（voxStep / voxState），不露窟窿
    local busy = cur == "battle" and (workspace:GetAttribute("TerrainBusy") == true or G.streaming == true)
    if busy ~= st.busy then
      st.busy = busy
      changed = true
      if not busy then
        voxTodo = nil
        table.clear(inTodo)
      end
      st.voxIdle = 0
    end
    if busy and inBattle then   -- 哪些块写好了（voxStep / voxNear 每帧探，见下面 Heartbeat）：有新写好的、被卸了的，半秒内重排一次
      if st.voxDirty and t - (st.voxPlanT or -1e9) > 0.5 then
        st.voxDirty, st.voxPlanT = false, t
        -- 12-02 卡顿排查：原来这里当成「全换」（changed：重算圈宽、远场、各圈带 force 重排）——每半秒把七圈边上的七八百格全拆了重拼一遍，
        --   开着流式加载时一直在送新块，就一直在白拼。块到没到只改各格该怎么画（真高度 / 沉下去 / 让给体素）：各圈不带 force 重排就够，
        --   哪格的画法变了才排队重拼
        st.voxRe = true
      end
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
    if (st.spd > 450 and not st.fast) or (st.spd < 250 and st.fast) then changed = true end   -- 快慢换了档：圈的宽度跟着变（applyWidth）
    -- 拼不过来（新格子排着两千以上、已经两秒）：最细那一圈先不拼——宁可粗一档，不能露着窟窿越排越长；等队列清了再照上面的规矩细回去
    if (st.qNew or 0) > 2000 and #st.queue > 2000 then
      st.jamT = st.jamT or t
      if t - st.jamT > 2 and st.act < NL - 1 then
        st.jam = max(st.jam or 0, st.act + 1)
        st.jamT = t
      end
    else
      st.jamT = nil
      if #st.queue == 0 then st.jam = nil end
    end
    if st.jam and st.target < st.jam then st.target = st.jam end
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
    -- 远场铺到 ±FAR.n 格；最外沿立一圈「幕」封到地平线（curtain）：幕顶比镜头低一丝（约 0.03°：不到一个像素）。板不抬、摆上就不动
    local fn = (st.air and inBattle) and NF_AIR or NF_GROUND
    -- 光滑网格铺着的时候（Client/DuneTiles.lua，铺到镜头外 edge 格）：远场至少比它多出去 8 格（网格外面还有几排平板、幕在雾里）
    local dtl = G.duneTiles
    --   （等网格那边定了铺哪一片——center——再算：不然它刚认到零件、还没排的那一拍，这里会把整片远场七千多块板先排上，下一拍又收掉）
    if inBattle and dtl and dtl.on and dtl.center and (dtl.edge or 0) > 0 then fn = max(fn, math.ceil(dtl.edge / FAR.c) + 8) end
    local rimY = nil
    if inBattle then rimY = p.Y - 0.0006 * fn * FAR.c end
    local farCh = fn ~= FAR.n
    local base = lv[NL]
    -- 沙丘地块的网格（Client/DuneTiles.lua）铺的那一片挪了 / 刚摆出来 / 收了：哪些格子归它画变了，整个重排
    do
      local dt = G.duneTiles
      local key = (dt and dt.on and dt.center) and (dt.center[1] * 8192 + dt.center[2]) or -1
      if key ~= st.duneKey then
        st.duneKey = key
        changed = true
        farCh = true
      end
    end
    if farCh then FAR.n = fn end
    FAR.rimY = rimY
    st.trim = st.duneKey ~= -1   -- 网格铺着：手上没活的时候把池子里闲着的楔形零件删掉大半（work 里）
    if changed then
      applyWidth()
      planAll()
    else
      if base.moved or farCh then planFar() end
      local vr = st.voxRe
      for L = NL, 1, -1 do
        local lev = lv[L]
        if vr or lev.moved or (L > 1 and lv[L - 1].moved) then
          -- 块到没到变了（vr）：粗一圈（刚排过）有格子变了，这一圈最外一排重新对缝（force）；没变的圈不用
          local up = (L < NL) and lv[L + 1] or nil
          planLevel(L, vr and up ~= nil and up.anyCh == true)
        end
      end
    end
    for L = 1, NL do lv[L].anyCh = false end
    st.voxRe = false
    for L = 1, NL do lv[L].moved = false end
    curtainUpdate()
  end

  -- 每帧拼一点：近的先；在补细的、活多的时候多给一点时间
  local function work()
    local q = st.queue
    if #q == 0 then
      reap(true)
      -- 光滑网格用上以后一圈圈的楔形都不拼了：网格传到之前先拼的那一万多块还躺在池子里——一次删一批，留几百块备用；
      --   没用上网格：从地面飞到高空以后细的几圈收了，也是上万块闲着——留六千块（落回地面时不用现造），多的删
      local keepW = st.trim and 400 or 6000
      if st.nDying <= 0 and #poolW > keepW then
        for _ = 1, math.min(150, #poolW - keepW) do   -- 一帧删一百五十块（原来六百块：一帧删几百个零件也是一下卡顿）
          local p = table.remove(poolW)
          p:Destroy()
          st.nParts -= 1
        end
      end
      -- 远场闲着的平板也一样（网格用上以后远场从七千块变成两千多块）：留 600 块
      if st.nDying <= 0 and #poolB > 600 then
        for _ = 1, math.min(150, #poolB - 600) do
          local p = table.remove(poolB)
          p:Destroy()
          st.nParts -= 1
        end
      end
      return
    end
    -- 排序（近的先拼）：队列长的时候不每帧排——12-01 夜用户截图那一局，一万多项的队列每帧都因为新进来几格重排一遍，
    --   光排序一秒就是一百多毫秒。现在队列超过 400 项时最多 0.4 秒排一次（新进来的排在尾巴上，先拼：它们本来就是刚挪进视野的）
    local t0 = now()
    if not st.sorted and (#q <= 400 or t0 - (st.sortT or -1e9) >= 0.4) then
      local nNew = 0
      local mx = 0
      for _, cell in ipairs(q) do
        local dd = cellDist(cell)
        cell.pri = dd
        if dd > mx then mx = dd end
        if not cell.built then nNew += 1 end
      end
      if #q <= 400 then
        table.sort(q, function(a, b) return a.pri > b.pri end)   -- 从尾巴拿：近的在后面
      else
        -- 长队列（一万多项）不整个排：按远近分 64 桶一遍过（不调比较函数；12-02 测试员的性能面板：远处地形一帧时不时 14～19 毫秒）——
        --   桶按距离的平方根分（近处的桶窄、远处的宽），桶里不排；远的桶在前、近的在后（照旧从尾巴拿）
        local NB = 64
        local B = st.sortB
        if not B then
          B = {}
          for b = 1, NB do B[b] = {} end
          st.sortB = B
        end
        for b = 1, NB do table.clear(B[b]) end
        local inv = 1 / math.max(mx, 1e-6)
        for _, cell in ipairs(q) do
          local b = math.floor(math.sqrt(max(cell.pri, 0) * inv) * (NB - 1e-6)) + 1
          local bk = B[b]
          bk[#bk + 1] = cell
        end
        local n = 0
        for b = NB, 1, -1 do
          for _, cell in ipairs(B[b]) do
            n += 1
            q[n] = cell
          end
        end
      end
      st.sorted = true
      st.sortT = t0
      st.qNew = nNew
      st.sorts += 1
      st.sortN += #q
    end
    local pk = clamp(G.perfK or 1, 0.5, 1.3)
    -- 还没拼出来的格子多（窟窿）：多给时间；排着的只是重摆（接缝那一排）：按排着的多少给（2 → 6 毫秒，飞得快前头一直有新格子）。
    --   帧率低的时候一帧多拼一点（每秒拼的不能跟着帧率掉：13 帧时还按一帧 2 毫秒，一秒只拼得出三百格）：按这一帧多长放大，最多两倍
    local fk = clamp((st.frameDt or 0.0167) / 0.0167, 1, 2)
    -- 一帧最多 6 毫秒（12-02：原来再乘帧长、画质两个倍数，最多 15.6 毫秒——本来就慢的那一帧再多拼一大截，正好是测试员面板上
    --   远处地形时不时一帧 14～19 毫秒的那一下；拼出来的一样，只是匀到后面几帧）
    local budget = min(0.006, ((st.target < st.act or (st.qNew or 0) > 300) and 0.006 or (0.002 + 0.004 * min(#q, 300) / 300)) * pk * fk)
    if st.hidden then budget = 0.004 end
    if G.preload then budget = max(budget, 0.012) end   -- 进图前先加载（盖着加载画面）：这几秒只管快铺完，每帧给 12 毫秒
    -- 测试台（workspace 属性 FarWorkCap = 2 毫秒拼得出几格）：模拟器的时钟不走，按时间的预算拦不住——照真机器的速度数格子，量队列排多长
    local cap, done = st.workCap and (st.workCap * budget / 0.002) or nil, 0
    while #q > 0 and now() - t0 < budget and (not cap or done < cap) do
      local cell = table.remove(q)
      cell.queued = false
      if not cell.dead and lv[cell.L].cells[ck(cell.i, cell.k)] == cell then
        done += 1
        if not cell.built then st.qNew = (st.qNew or 1) - 1 end
        local fn
        if cell.L == FL then
          fn = (cell.recol and cell.built and cell.w and cell.seq == FAR.seq) and cellRecolorFar or cellBuildFar
        else
          fn = (cell.recol and cell.built and cell.w and cell.h) and cellRecolor or cellBuild
        end
        cell.recol = nil
        local ok, err = pcall(fn, cell)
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

  local running = false
  local function clearAll()
    FAR.rimY, FAR.r1, FAR.n = nil, 0, NF_GROUND
    FAR.seq += 1
    curtainHide()
    for L = 1, FL do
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
    table.clear(dyingSet)
    flush()
  end
  -- 远处地形这会儿在画（战场 / 训练场、有高度函数）：Scenery.lua 的远海 / 远处平地那一圈就不摆了（整个压在这里底下，看不见）
  G.hoggarFarCovers = function() return running == true and not st.hidden end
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
    DUNE1 = (zone ~= "range") and HT.DUNE1 or nil
    if DUNE1 and DUNE1 <= 0 then DUNE1 = nil end   -- 第三版：整张图都是沙丘地块，没有那条边线
    table.clear(COL)
    table.clear(MATE)
    for name, c in pairs(HT.COLORS) do
      COL[name] = { c[1] / 255, c[2] / 255, c[3] / 255 }
      local okM, m = pcall(function() return Enum.Material[name] end)
      MATE[name] = okM and m or SAND
      -- 训练场：照体素地形当时的材质颜色（服务器开服 SetMaterialColor 设的那套），和体素那片接得上
      if HT.liveColors and okM and m then
        local okC, cc = pcall(function() return workspace.Terrain:GetMaterialColor(m) end)
        -- 沙色本机调过（Settings.lua 的「交战区沙色」：只为体素压深，零件这边要的是服务器设的原色）：沙子用调之前的
        if name == "Sand" and G.sandBase then okC, cc = true, G.sandBase end
        if okC and typeof(cc) == "Color3" then COL[name] = { cc.R, cc.G, cc.B } end
      end
    end
    COL.Sand0 = COL.Sand   -- 调之前的（设置改了按它重算）
    COL.Sand = sandFar(COL.Sand)
    st.sandS = sandS()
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
  RunService.Heartbeat:Connect((G.perfWrap or function(_, f) return f end)("farTerrain", function(hdt)
    if type(hdt) == "number" then st.frameDt = (st.frameDt or hdt) + (hdt - (st.frameDt or hdt)) * 0.2 end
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
    -- 地形在写 / 开着流式加载、在战场：哪些块到了（voxStep：按每秒的量摊到每帧）、镜头附近写好了的块被没被卸掉（voxNear，开着流式加载时）——
    --   查出来变了的，下一拍规划时重排
    if st.busy and st.camP and cur == "battle" then
      local fdt = (type(hdt) == "number" and hdt > 0) and min(hdt, 0.1) or 1 / 60
      local okS, gotS = pcall(voxStep, fdt, t, st.camP)
      if not okS then say(gotS) elseif gotS then st.voxDirty = true end
      if G.streaming then   -- 每秒 360 块（60 帧时一帧 6 块）
        st.qNear = min((st.qNear or 0) + 360 * fdt, 24)
        local nn = floor(st.qNear)
        st.qNear -= nn
        if nn > 0 then
          local okN, gotN = pcall(voxNear, st.camP, nn)
          if okN and gotN then st.voxDirty = true end
        end
      end
    end
    work()
  end))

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
    -- 再往外是远场的平板：照那一格的平面
    local F = lv[FL]
    if F.ox then
      local c = F.c
      local cell = F.cells[ck(floor(x / c), floor(z / c))]
      if cell and cell.built and not cell.sunk then
        local hc, sx, sz = farPlane(cell)
        return hc + sx * (x - (cell.i + 0.5) * c) + sz * (z - (cell.k + 0.5) * c)
      end
    end
    return nil
  end

  -- 进图前先加载（Client/TestLoad.lua）问：p 这一带铺好了没有——照这个位置排过了、还没拼出来的格子清了、最细那一圈到位了。
  --   返回 好了没有、还剩多少格（圈还没细到位的每圈按 600 格算）。只是重摆 / 重新上色的（已经拼出来的）不算：太阳一转就会排一批
  G.hoggarFarReady = function(p)
    if not running or not folder or not HT then return true, 0 end
    if st.hidden then return false, 600 end   -- 镜头刚进这一块、还没轮到排
    local lp = st.lastP
    if p and (not lp or abs(lp.X - p.X) + abs(lp.Z - p.Z) > 64) then return false, 600 end
    local left = max(0, st.act - st.target) * 600
    for _, cell in ipairs(st.queue) do
      if not cell.built and not cell.dead then left += 1 end
    end
    return left == 0, left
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
    local nF = 0
    for _, cell in pairs(FAR.cells) do
      if cell.built and not cell.dying then nF += 1 end
    end
    return { cells = nC, parts = st.nParts, free = #poolW + #poolS + #poolB, queue = #st.queue, built = st.built, act = st.act, target = st.target,
      dying = st.nDying, levels = per, errs = st.errs, spd = st.spd, NL = NL, zone = cur, far = nF, farN = FAR.n, rimY = FAR.rimY, r1 = FAR.r1,
      enq = st.enq, sorts = st.sorts, sortN = st.sortN, FL = FL, rim = CUR.n, recolors = st.recolors or 0,
      lost = (st.nearLost or 0) + (st.rrLost or 0) }
  end
  -- 测试用：把拼好的格子都排成整格重拼（对照「只重新上色」和整格拼出来的颜色一样不一样）
  G.hoggarFarRebuildAll = function()
    for L = 1, FL do
      for _, cell in pairs(lv[L].cells) do
        if cell.built and not cell.dying then enqueue(cell) end
      end
    end
  end
  G.hoggarFarLevel = function(L) return lv[L] end
end

return HoggarFar

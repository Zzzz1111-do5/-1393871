--!native
--!optimize 2
-- 全面大战场（客户端）——《赤桥雪谷》（MapVermilion.lua）本机画的那一部分：树林、灌木、电线杆、岩石、远景的林子、四周的雪山
--   用户 12-19：「codex 做了个 100 多 mb 的地图模型，你给我想办法一比一把这个 blender 变成我的游戏地图」「整个地图各个维度的交互逻辑都给我做出来」
--   codex 的 Blender 文件里树、灌木、岩石是照散布表「实例化」出来的（五万九千棵树 / 灌木 / 电线杆、两万两千块岩石，一棵不差地搬过来了：
--   VermilionFlora.lua）；这么多东西服务器摆不了（每个人都得收九万个零件），全在本机按离镜头的远近画：
--   ① 谷地切成 20 × 20 块（一块 560 格 = 200 米）。镜头近处的块（TILE.inR 格以内）里的东西一棵棵画；远处的块整块换成一张合并好的
--      网格（models/vermilion/vermilion_forest.glb：树一棵十来个三角形、大石头一块八个）——整个谷的林子一直都在，开飞机看下去也不秃
--   ② 一棵棵画的那些再按 64 格一格的远近分三档：近处是细的原型（一千三百个三角形）、中等的四百到八百多、再远是 codex 给视口用的
--      轮廓（三十多个三角形）；灌木、小石头只在近处画。同一种、同一档的零件放进对象池反复用，每棵照散布表里自己的宽、高缩放
--   ③ 树、灌木、电线杆撞得倒、炸得倒、打得断（服务器 Trees.lua 记谁倒了）：这里画倒下去的那一下（往那边倒、越倒越快、落地弹一下；
--      灌木是压扁），自己的车撞上先在本机倒、再告诉服务器；新一局立回去
--   ④ 谷外山坡上的林子（只有远景块，一直摆着）、四周的雪山（models/vermilion/vermilion_far.glb：照地形函数切的光滑网格，铺到 ±18432 格；
--      再往外由 HoggarFar.lua 照同一个函数用零件拼）：进图时一次摆好。雪山归这里画的那一圈，HoggarFar 不再拼（G.farTiles）
--   ⑤ 桥被炸断（workspace 属性 VpBridgeDown，服务器 VermilionBuild）：本机的 Map.BRIDGE_DOWN 跟着换——桥面不再算地面
--   ⑥ 河水声：镜头离河近了有一点流水声（跟着离镜头最近的那一处水面走）
--   ⑦ 12-19 晚：直接沿用 codex 的 Roblox 工程（用户「codex 直接做了一个 roblox 版本的，你直接沿用那个吧」）。地点文件是拿 codex 的工程当底并出来的
--      （workspace 属性 VpCodex）：树、石头、房子、桥、雪山都是 codex 用零件拼好放在 Workspace.VermilionPass 里的，进游戏以后他的
--      客户端脚本（VermilionDetail）再把内嵌的高精度模型换上去（workspace.VermilionPass_ClientArt）。这时候上面 ①②④ 都不做
--      （不画自己的树、林块、雪山；HoggarFar 也不拼），只管把游戏里的事接到 codex 的东西上——见下面「codex 的地图」那一段：
--      树倒了把他那棵树的零件 / 高精度模型放倒；房子塌了、桥断了把盖着它的高精度模型收掉；他的地表铺上了没有（G.groundSkin：
--      履带印、焦痕、弹着点落在它上面）；照帧率告诉他的脚本树的高精度模型画多远
--   没导入模型（workspace 属性 VpFlora = false）：树画成一根圆柱 / 一团球、石头画成方块，只画近处（能玩，不好看）
--   别的图上这个模块什么也不做（数据模块也不载）
local RS = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TURN = require(RS:WaitForChild("ImportTurn")).TURN

local VermilionView = {}

function VermilionView.init(G)
  local V, CF, RGB = Vector3.new, CFrame.new, Color3.fromRGB
  local Angles, fromO = CFrame.Angles, CFrame.fromOrientation
  local floor, max, min, sqrt, sin, cos, abs = math.floor, math.max, math.min, math.sqrt, math.sin, math.cos, math.abs
  local clock = os.clock
  local HIDE = CF(0, -9000, 0)
  local UPV = V(0, 1, 0)
  local IDENT = CF()
  local CYL_UP = Angles(0, 0, math.pi / 2)   -- 圆柱的轴（X）立起来
  local cam = workspace.CurrentCamera

  -- 距离（格；乘画质系数）：tree 近 / 中两档的界（再远到这一块换成远景块为止都是轮廓）、灌木三档、小石头画多远、
  --   块什么时候换成一棵棵画（inR 以内换进来、outR 以外换回远景块）
  --   （一棵 20 米高的树在 620 格 = 220 米外屏幕上还有八十来个像素高：再近就得是中等那一档，三十几个三角形的轮廓看得出来）
  local D0 = { near = 200, mid = 620, bushNear = 130, bushMid = 280, bushFar = 520, rock = 560, inR = 980, outR = 1120, richIn = 2800, richOut = 3100 }
  local D = {}
  local BUDGET = 220          -- 一帧最多摆 / 收多少件
  local FALL_T, LIE = 1.3, math.rad(84)

  local st = { on = false, mode = nil, trees = 0, rocks = 0, tiles = 0, far = 0, mount = 0, ground = 0, scorch = 0, queue = 0, made = 0, cells = 0, falls = 0 }
  G.vpView = st

  local Map = G.Map
  local FL = nil              -- VermilionFlora（进了这张图才载）
  local folder = nil
  local cells = {}            -- [格键] = { cx, cz, x, y, z, trees, rocks, lvl, rl, straddle, epoch, wl, wr, pri, seen }
  local queue = {}            -- 要重摆的格（近的在后面：从尾巴拿）
  local queued = {}           -- [格] = true
  local tiles = {}            -- [列 + 20 × 行] = { c, r, x0, z0, x1, z1, y, near, parts = { { src, cf, size, p }… }, shown, flipT }
  local tileEpoch = 0
  local planGen = 0
  local down = {}             -- [编号] = { yaw, t0 }
  local falling = {}          -- [编号] = 树（正在倒：每帧挪）
  local pools = {}            -- [键] = { 空着的零件… }
  local tmpl = {}             -- [键] = { part, c, s, rel, cyl, shadow, col } / false
  local keys = {}             -- [种的序号] = { 近, 中, 远 }（原型的键）
  local moveP, moveC = {}, {}
  local lastPlanP, lastPlanT = nil, 0
  local resolveT, startT = 0, 0
  local floraReady, forestReady, farReady = false, false, false
  local CX = { on = false }   -- codex 的地图（见下面那一段）：on = 这个地点文件用的是 codex 的工程
  local focus = nil           -- 放大看的那一点：{ p, zoom }（瞄准镜、光电吊舱）
  local podFocus = nil

  local function quality() return math.clamp(G.perfK or 1, 0.55, 1.2) end
  local function applyK()
    local k = quality()
    for n, v in pairs(D0) do D[n] = v * k end
    D.k = k
  end
  applyK()

  ---------------------------------------------------------------- 原型：导入的网格，或者零件拼的
  local function impFolder(kind)
    local imp = RS:FindFirstChild("Imported")
    return imp and imp:FindFirstChild(kind)
  end
  local function protoPart(key)
    local sc = impFolder("Scenery")
    local f = sc and sc:FindFirstChild(key)
    local p = f and f:FindFirstChild("N_" .. key .. "__Body")
    return (p and p:IsA("BasePart")) and p or nil
  end
  local function prim(shape, col, material)
    local p = Instance.new("Part")
    if shape then p.Shape = shape end
    p.Color = col
    p.Material = material or Enum.Material.Grass
    p.TopSurface, p.BottomSurface = Enum.SurfaceType.Smooth, Enum.SurfaceType.Smooth
    return p
  end
  -- 这一种原型怎么摆：part 模板、c 包围盒中心（相对根）、s 标准大小、rel 摆的时候最后乘的（导入的补半圈）、cyl 圆柱（大小换轴）
  local function makeTmpl(key, P, col, fam, level)
    local src = (st.mode == "mesh") and protoPart(key) or nil
    if src then
      return { part = src, c = P.c, s = P.s, rel = TURN, mesh = true, col = col, leafy = fam ~= "pole" and fam ~= "rock",
        shadow = (level == 1 and fam ~= "bush") or fam == "rock" }
    end
    local c3 = RGB(col[1], col[2], col[3])
    if fam == "rock" then
      return { part = prim(nil, c3, Enum.Material.Slate), c = P.c, s = { P.s[1] * 0.82, P.s[2] * 0.82, P.s[3] * 0.82 }, rel = IDENT, shadow = true, col = col }
    elseif fam == "pole" then
      return { part = prim(nil, RGB(96, 74, 54), Enum.Material.Wood), c = P.c, s = { 0.9, P.s[2], 0.9 }, rel = IDENT, col = col }
    elseif fam == "bush" then
      return { part = prim(Enum.PartType.Ball, c3), c = { 0, P.s[2] * 0.4, 0 }, s = { P.s[2], P.s[2], P.s[2] }, rel = IDENT, ball = true, col = col }
    end
    -- 树：一根立着的圆柱（针叶的细一点）
    local dia = max(P.s[1], P.s[3]) * ((fam == "conifer" or fam == "poplar") and 0.5 or 0.72)
    return { part = prim(Enum.PartType.Cylinder, c3), c = { 0, P.s[2] * 0.5, 0 }, s = { dia, P.s[2], dia }, rel = CYL_UP, cyl = true, col = col, shadow = level == 1 }
  end
  local function buildTmpls()
    table.clear(tmpl)
    table.clear(keys)
    for i = 0, #FL.species do
      local sp = FL.species[i]
      if sp then
        local kn, km, kf = sp.key, sp.key .. "_m", sp.key .. "_p"
        if sp.fam == "pole" then km, kf = kn, kn end
        keys[i] = { kn, km, kf }
        tmpl[kn] = makeTmpl(kn, sp.near, sp.col, sp.fam, 1)
        if km ~= kn then tmpl[km] = makeTmpl(km, sp.mid, sp.col, sp.fam, 2) end
        if kf ~= kn then tmpl[kf] = makeTmpl(kf, sp.far, sp.col, sp.fam, 3) end
      end
    end
    for i = 0, 7 do
      local P = FL.rockProto[i]
      if P then tmpl[P.key] = makeTmpl(P.key, P, P.col or { 116, 104, 84 }, "rock", 1) end
    end
  end

  ---------------------------------------------------------------- 对象池
  local function take(key)
    local T = tmpl[key]
    if not T then return nil end
    local pool = pools[key]
    local p = pool and table.remove(pool)
    if not p then
      p = T.part:Clone()
      p.Name = key
      p.Anchored = true
      p.CanCollide, p.CanQuery, p.CanTouch = false, false, false
      p.CastShadow = T.shadow == true and D.k >= 0.8
      if T.mesh then
        -- 贴图没出来（导入时没传上去、还在审核）时露出来的是零件自己的颜色：先换成这一种的叶色 / 石头色，不是一片白
        p.Color = RGB(T.col[1], T.col[2], T.col[3])
        if T.leafy then pcall(function() p.DoubleSided = true end) end   -- 叶片是单层的面片：两面都画
      end
      pcall(function() p.Locked = true end)
      p.CFrame = HIDE
      p.Parent = folder
      st.made += 1
    end
    return p, T
  end
  local function give(key, p)
    local pool = pools[key]
    if not pool then
      pool = {}
      pools[key] = pool
    end
    pool[#pool + 1] = p
    moveP[#moveP + 1] = p
    moveC[#moveC + 1] = HIDE
  end
  local function flush()
    if #moveP > 0 then
      workspace:BulkMoveTo(moveP, moveC, Enum.BulkMoveMode.FireCFrameChanged)
      table.clear(moveP)
      table.clear(moveC)
    end
  end

  ---------------------------------------------------------------- 一棵树 / 一块石头摆在哪、多大
  local function fallAngle(dn)
    local u = (clock() - dn.t0) / FALL_T
    if u >= 1 then
      local b = u - 1   -- 落地弹一下
      if b < 0.35 then return LIE - sin(b / 0.35 * math.pi) * math.rad(5) end
      return LIE
    end
    return LIE * u * u   -- 越倒越快
  end
  -- 树：宽、高按散布表里这一棵自己的倍数；倒了的绕树根往那边转过去（灌木不倒：压扁）
  local function treePose(it, T)
    local fx, fy = it.fx, it.fy
    local dn = down[it.id]
    local base
    if dn and it.fam ~= "bush" then
      local dir = V(sin(dn.yaw), 0, cos(dn.yaw))
      base = CF(it.x, it.y, it.z) * CFrame.fromAxisAngle(UPV:Cross(dir), fallAngle(dn)) * Angles(0, it.yaw, 0)
    else
      base = CF(it.x, it.y, it.z) * Angles(0, it.yaw, 0)
      if dn then fy *= 0.22 end
    end
    local c, s = T.c, T.s
    if T.ball then
      local d = s[1] * (fx + fy) * 0.5
      return base * CF(0, c[2] * fy, 0), V(d, d * ((dn and 0.3) or 1), d)
    elseif T.cyl then
      return base * CF(0, c[2] * fy, 0) * T.rel, V(s[2] * fy, s[1] * fx, s[3] * fx)
    end
    return base * CF(c[1] * fx, c[2] * fy, c[3] * fx) * T.rel, V(s[1] * fx, s[2] * fy, s[3] * fx)
  end
  -- 岩石：原型是一米见方左右的一块，三个方向各放大 q.sx / 2.8 倍（MapVermilion 把倍数换成了格），朝向三个角都有
  local function rockPose(q, T)
    local kx, ky, kz = q.sx / 2.8, q.sy / 2.8, q.sz / 2.8
    local c, s = T.c, T.s
    return CF(q.x, q.y, q.z) * fromO(q.rx, q.ry, q.rz) * CF(c[1] * kx, c[2] * ky, c[3] * kz) * T.rel, V(s[1] * kx, s[2] * ky, s[3] * kz)
  end
  local function setItem(it, want, isRock)
    if want == it.vk then return 0 end
    if it.vp then
      give(it.vk, it.vp)
      it.vp, it.vk = nil, nil
      if isRock then st.rocks -= 1 else st.trees -= 1 end
    end
    if want then
      local p, T = take(want)
      if p then
        local cf, size
        if isRock then cf, size = rockPose(it, T) else cf, size = treePose(it, T) end
        if p.Size ~= size then p.Size = size end
        moveP[#moveP + 1] = p
        moveC[#moveC + 1] = cf
        it.vp, it.vk = p, want
        if isRock then st.rocks += 1 else st.trees += 1 end
      end
    end
    return 1
  end
  local function replace(it)   -- 这一棵已经画着：照现在的样子（倒了 / 立着）重摆
    local p = it.vp
    if not p then return end
    local T = tmpl[it.vk]
    if not T then return end
    local cf, size = treePose(it, T)
    if p.Size ~= size then p.Size = size end
    moveP[#moveP + 1] = p
    moveC[#moveC + 1] = cf
  end

  ---------------------------------------------------------------- 格子（64 格一格）：照这一格离镜头多远定画哪一档
  local CELL = 64
  local function cellKey(cx, cz) return (cx + 512) * 1024 + (cz + 512) end
  -- 这一格的东西照 lvl（树：0 不画 1 近 2 中 3 轮廓）、rl（石头：0 不画 1 全画 2 只画大的）摆；dist 这一格离镜头多远（灌木自己分档）
  local function applyCell(c)
    local lvl, rl, dist = c.wl, c.wr, c.pri
    local n = 0
    local trees = c.trees
    if trees == nil then
      trees = Map.treesInCell(c.cx, c.cz)
      c.trees = trees
    end
    for i = 1, #trees do
      local it = trees[i]
      local want = nil
      if lvl > 0 and tiles[it.tile] and tiles[it.tile].near then
        local kk = keys[it.sp]
        if kk then
          if it.fam == "bush" then
            if dist < D.bushNear then want = kk[1] elseif dist < D.bushMid then want = kk[2] elseif dist < D.bushFar then want = kk[3] end
          else
            want = kk[lvl]
          end
        end
      end
      n += setItem(it, want, false)
    end
    local rocks = c.rocks
    if rocks == nil then
      rocks = Map.rocksInCell(c.cx, c.cz) or false
      c.rocks = rocks
    end
    if rocks then
      for i = 1, #rocks do
        local q = rocks[i]
        local want = nil
        if rl > 0 and (rl == 1 or q.big) and tiles[q.tile] and tiles[q.tile].near then want = q.key end
        n += setItem(q, want, true)
      end
    end
    c.lvl, c.rl, c.epoch = lvl, rl, tileEpoch
    if lvl == 0 and rl == 0 then
      cells[cellKey(c.cx, c.cz)] = nil
      st.cells -= 1
    end
    return n
  end
  local function push(c)
    if not queued[c] then
      queued[c] = true
      queue[#queue + 1] = c
    end
  end

  ---------------------------------------------------------------- 远景块（谷里 20 × 20 块）
  local function tileDist(t, px, py, pz)
    local dx = max(t.x0 - px, 0, px - t.x1)
    local dz = max(t.z0 - pz, 0, pz - t.z1)
    local dy = max(0, py - t.top)
    return sqrt(dx * dx + dz * dz + dy * dy)
  end
  -- 一块的远景网格有两档（12-19）：细的（parts：一棵二三十片的树冠外壳，镜头 2800 格以内）、粗的（lparts：一棵五到十五片，更远）。
  --   mode：false / 0 收起来、1 细的、2 粗的、true 照这一块现在离得远近（t.rich）自己挑；老的模型文件只有一档（都在 parts 里）就一直用它
  local function showParts(list, on)
    for _, e in ipairs(list) do
      if on then
        if not e.p then
          local p = e.src:Clone()
          p.Name = "Forest"
          p.Anchored = true
          p.CanCollide, p.CanQuery, p.CanTouch = false, false, false
          p.CastShadow = false
          p.Size = e.size
          pcall(function() p.Locked = true end)
          pcall(function() p.DoubleSided = true end)
          p.CFrame = e.cf
          p.Parent = folder
          e.p = p
          st.tiles += 1
        elseif not e.on then
          moveP[#moveP + 1] = e.p
          moveC[#moveC + 1] = e.cf
        end
      elseif e.p and e.on then
        moveP[#moveP + 1] = e.p
        moveC[#moveC + 1] = HIDE
      end
      e.on = on
    end
  end
  local function showTile(t, mode)
    if mode == true then
      mode = ((t.rich or #t.lparts == 0) and #t.parts > 0) and 1 or 2
    elseif not mode then
      mode = 0
    end
    if t.mode == mode then return end
    t.mode = mode
    t.shown = mode ~= 0
    showParts(t.parts, mode == 1)
    showParts(t.lparts, mode == 2)
  end

  -- 放大看的那一点（瞄准镜 / 吊舱变焦）：视野窄了就沿镜头的方向找落点，那一带也按近处画（放大 8 倍看一公里外的树林不是一片小三角）
  local function findFocus()
    if podFocus then return podFocus end
    local fov = cam.FieldOfView
    if fov >= 36 then return nil end
    local o, look = cam.CFrame.Position, cam.CFrame.LookVector
    local ok, p = pcall(Map.rayGround, o, look * 9000, 40)
    if ok and typeof(p) == "Vector3" then return { p = p, zoom = math.clamp(70 / fov, 1.5, 8) } end
    return nil
  end

  -- 一次规划：哪些块换成一棵棵画、每一格画哪一档；变了的格排进队里
  local function plan(cp)
    planGen += 1
    local gen = planGen
    local px, py, pz = cp.X, cp.Y, cp.Z
    focus = findFocus()
    local fx, fz, fr = nil, nil, 0
    if focus then fx, fz, fr = focus.p.X, focus.p.Z, D.inR * 0.55 end
    local flipped = false
    local now = clock()
    for _, t in pairs(tiles) do
      local d = tileDist(t, px, py, pz)
      if fx then   -- 放大看的那一带：算近的
        local dx = max(t.x0 - fx, 0, fx - t.x1)
        local dz = max(t.z0 - fz, 0, fz - t.z1)
        if dx * dx + dz * dz < fr * fr then d = min(d, D.inR * 0.5) end
      end
      local near = t.near
      if near then
        if d > D.outR then near = false end
      elseif d < D.inR then
        near = true
      end
      -- 远景网格用细的还是粗的（留一成的余量，镜头在界上来回晃不反复换）
      local rich = t.rich
      if rich then
        if d > D.richOut then rich = false end
      elseif d < D.richIn then
        rich = true
      end
      if rich ~= t.rich then
        t.rich = rich
        if forestReady and t.shown then showTile(t, true) end
      end
      -- 没有远景块的网格（没导入 / 还没到）：远处就是空着，近处照样一棵棵画
      if near ~= t.near then
        t.near = near
        t.flipT = now
        flipped = true
        if not near then showTile(t, forestReady) end   -- 换回远景块：先摆上，再慢慢收一棵棵的
      end
      t.d = d
    end
    if flipped then tileEpoch += 1 end
    -- 近的块盖着的格
    for _, t in pairs(tiles) do
      if t.near then
        for cz = t.k0, t.k1 do
          for cx = t.i0, t.i1 do
            local key = cellKey(cx, cz)
            local c = cells[key]
            if not c then
              local x, z = (cx + 0.5) * CELL, (cz + 0.5) * CELL
              local x0, z0 = cx * CELL, cz * CELL
              c = { cx = cx, cz = cz, x = x, y = Map.height(x, z), z = z, lvl = 0, rl = 0, epoch = -1,
                straddle = floor(x0 / 560) ~= floor((x0 + CELL - 0.01) / 560) or floor(z0 / 560) ~= floor((z0 + CELL - 0.01) / 560) }
              cells[key] = c
              st.cells += 1
            end
            if c.seen ~= gen then
              c.seen = gen
              local dx, dy, dz = c.x - px, c.y - py, c.z - pz
              local d = sqrt(dx * dx + dy * dy + dz * dz)
              if fx and (c.x - fx) ^ 2 + (c.z - fz) ^ 2 < fr * fr then d = min(d, d / focus.zoom) end
              -- 换档留一点余量（一成）：镜头在界上来回晃不反复换
              local lvl = c.lvl
              local nearR, midR = D.near, D.mid
              if lvl == 1 then nearR *= 1.1 end
              if lvl == 1 or lvl == 2 then midR *= 1.1 end
              local wl = (d < nearR) and 1 or ((d < midR) and 2 or 3)
              local wr = (d < D.rock * ((c.rl == 1) and 1.1 or 1)) and 1 or 2
              local bz = (d < D.bushNear) and 1 or ((d < D.bushMid) and 2 or ((d < D.bushFar) and 3 or 4))
              if wl ~= lvl or wr ~= c.rl or bz ~= c.bz or (c.straddle and c.epoch ~= tileEpoch) or c.lvl == 0 then
                c.wl, c.wr, c.bz, c.pri = wl, wr, bz, d
                push(c)
              end
            end
          end
        end
      end
    end
    -- 不在近的块里了的格：收掉
    for _, c in pairs(cells) do
      if c.seen ~= gen and (c.lvl ~= 0 or c.rl ~= 0) then
        c.wl, c.wr, c.bz, c.pri = 0, 0, 4, 1e9
        push(c)
      end
    end
    if #queue > 1 then table.sort(queue, function(a, b) return a.pri > b.pri end) end   -- 从尾巴拿：近的在后面
  end

  local function work()
    local n = 0
    local cap = G.preload and BUDGET * 5 or BUDGET   -- 进图前先加载（盖着加载画面）：这几秒只管快摆完
    while #queue > 0 and n < cap do
      local c = table.remove(queue)
      queued[c] = nil
      n += applyCell(c)
    end
    st.queue = #queue
    -- 近的块：一棵棵的摆齐了（队清了）、或者换过来超过一秒半，才把那一块的远景网格收起来（中间不露秃地）
    if forestReady then
      local now = clock()
      local idle = #queue == 0
      for _, t in pairs(tiles) do
        if t.near and t.shown and (idle or now - (t.flipT or 0) > 1.5) then showTile(t, false) end
      end
    end
    flush()
  end

  ---------------------------------------------------------------- 倒下的树（服务器 Trees.lua 记谁倒了；同 Scenery.lua 那一套，这张图的树归这里画）
  local function fall(id, yaw, animate)
    local t = Map.TREES and Map.TREES[id]
    if not t or down[id] then return end
    down[id] = { yaw = yaw, t0 = animate and clock() or (clock() - 10) }
    st.falls += 1
    if CX.on then
      CX.fall(id, t, animate)
      if animate and t.fam ~= "bush" and G.sfx then pcall(G.sfx, "treeFall", V(t.x, t.y + 4, t.z), { rmax = 700 }) end
      return
    end
    if not t.vp then return end
    if animate and t.fam ~= "bush" then
      falling[id] = t
      if G.sfx then pcall(G.sfx, "treeFall", V(t.x, t.y + 4, t.z), { rmax = 700 }) end
    else
      replace(t)
      flush()
    end
  end
  local function stepFalls()
    if CX.on then CX.step() return end
    if next(falling) == nil then return end
    for id, t in pairs(falling) do
      local dn = down[id]
      if not dn then
        falling[id] = nil
      else
        replace(t)
        if clock() - dn.t0 > FALL_T + 0.5 then falling[id] = nil end
      end
    end
    flush()
  end
  local function resetFalls()
    if CX.on then CX.reset() end
    table.clear(falling)
    local ids = {}
    for id in pairs(down) do ids[#ids + 1] = id end
    table.clear(down)
    for _, id in ipairs(ids) do
      local t = Map.TREES and Map.TREES[id]
      if t and t.vp then replace(t) end
    end
    flush()
  end
  local function syncAttr()
    if not st.on then return end
    local str = workspace:GetAttribute("TreesDown")
    if type(str) ~= "string" then return end
    for item in string.gmatch(str, "[^,]+") do
      local id, deg = string.match(item, "^(%d+):(%-?%d+)")
      local n = tonumber(id)
      if n and not down[n] then fall(n, math.rad(tonumber(deg) or 0), false) end
    end
  end
  -- 属性和 fx 是同一帧写的：属性变了等 1.5 秒再补（fx 先播倒下去的那一下），进图时那一次马上摆
  local syncQueued = false
  workspace:GetAttributeChangedSignal("TreesDown"):Connect(function()
    if syncQueued or not st.on then return end
    syncQueued = true
    task.delay(1.5, function()
      syncQueued = false
      pcall(syncAttr)
    end)
  end)
  -- 接过 Scenery.lua 登记的那几个口子（Drive.lua 撞树、Fx.lua 收到倒树的特效都走这里）：在这张图上归这里，别的图照旧给 Scenery
  local base = { knock = G.treeKnock, fx = G.onTreeFx, state = G.plantState, isDown = G.treeIsDown, focus = G.sceneryFocus }
  function G.treeKnock(t, dir, why, crush)
    if not st.on then
      if base.knock then return base.knock(t, dir, why, crush) end
      return
    end
    if not t or down[t.id] or crush then return end
    fall(t.id, math.atan2(dir.X, dir.Z), true)
    pcall(function() G.R.Act:FireServer("treeHit", t.id, dir.X, dir.Z, false) end)
  end
  function G.onTreeFx(e)
    if not st.on then
      if base.fx then return base.fx(e) end
      return
    end
    if e.k == "treeReset" then
      resetFalls()
    elseif type(e.id) == "number" and type(e.d) == "number" then
      fall(e.id, e.d, true)
    end
  end
  function G.plantState(id)
    if not st.on then
      if base.state then return base.state(id) end
      return nil
    end
    local dn = down[id]
    if not dn then return nil end
    return "down", clock() - dn.t0, dn.yaw
  end
  function G.treeIsDown(id)
    if not st.on then return base.isDown ~= nil and base.isDown(id) end
    return down[id] ~= nil
  end
  function G.sceneryFocus(p, zoom)
    if base.focus then base.focus(p, zoom) end
    if typeof(p) == "Vector3" and (zoom or 1) >= 1.5 then podFocus = { p = p, zoom = zoom } else podFocus = nil end
  end
  G.vpDown = function() return down end   -- 测试用

  ---------------------------------------------------------------- 一次摆好的：谷外山坡上的林子、四周的雪山
  local function folderReady(kind, key)
    local f = impFolder(kind)
    local d = f and f:FindFirstChild(key)
    if not d then return nil end
    local nWant = d:GetAttribute("N")
    if type(nWant) == "number" and #d:GetChildren() < nWant then return nil end
    return d
  end
  local function staticPart(src, cx, cy, cz, sx, sy, sz, name)
    local p = src:Clone()
    p.Name = name
    p.Anchored = true
    p.CanCollide, p.CanQuery, p.CanTouch = false, false, false
    p.CastShadow = false
    p.Size = V(sx, sy, sz)
    pcall(function() p.Locked = true end)
    p.CFrame = CF(cx, cy, cz) * TURN
    p.Parent = folder
    return p
  end
  local function setupForest()
    local d = folderReady("Terrain", "vpf")
    if not d then return false end
    local n = 0
    for _, m in ipairs(FL.tiles) do
      local src = d:FindFirstChild("P_vpf__" .. m[1])
      if src and src:IsA("BasePart") then
        if m[2] == 0 or m[2] == 2 then   -- 谷里的：归 20 × 20 块管（近了收起来）；0 细的那档、2 粗的那档
          local t = tiles[m[3] + 20 * m[4]]
          if t then
            table.insert((m[2] == 0) and t.parts or t.lparts, { src = src, cf = CF(m[5], m[6], m[7]) * TURN, size = V(m[8], m[9], m[10]) })
            t.top = max(t.top, m[6] + m[9] / 2)
          end
        else                -- 谷外山坡上的：一直摆着
          local p = staticPart(src, m[5], m[6], m[7], m[8], m[9], m[10], "ForestFar")
          pcall(function() p.DoubleSided = true end)
          st.far += 1
        end
        n += 1
      end
    end
    if n == 0 then return false end
    forestReady = true
    for _, t in pairs(tiles) do
      if not t.near then showTile(t, true) end
    end
    flush()
    return true
  end
  local function setupFar()
    local d = folderReady("Terrain", "vpm")
    if not d then return false end
    local okF, FM = pcall(function() return require(RS:WaitForChild("VermilionFar", 10)) end)
    if not okF or type(FM) ~= "table" then return false end
    local n = 0
    for _, m in ipairs(FM.tiles) do
      local src = d:FindFirstChild("P_vpm__" .. m[1])
      if src and src:IsA("BasePart") then
        staticPart(src, m[2], m[3], m[4], m[5], m[6], m[7], "Mountain")
        n += 1
      end
    end
    if n < #FM.tiles then
      warn("[赤桥雪谷] 雪山的网格缺 " .. (#FM.tiles - n) .. " 块（导入时漏了）：缺的地方露着，重新导入一遍 models/vermilion/vermilion_far.glb")
    end
    if n == 0 then return false end
    st.mount = n
    farReady = true
    -- 这一圈（体素那一块外面到 ±OUT）归网格画：HoggarFar 不再拼（整格在里面的）；更远的照旧由它拼
    local OUT = FM.OUT or 18432
    local C = (Map.HT and Map.HT.CORE) or { x0 = -6144, x1 = 6144, z0 = -6144, z1 = 6144 }
    G.farTiles = { on = true, covers = function(x0, z0, x1, z1)
      if x0 < -OUT or x1 > OUT or z0 < -OUT or z1 > OUT then return false end
      return not (x0 >= C.x0 and x1 <= C.x1 and z0 >= C.z0 and z1 <= C.z1)
    end }
    if G.hoggarFarRestart then pcall(G.hoggarFarRestart) end
    return true
  end

  ---------------------------------------------------------------- 铺在体素地形上面的地表（用 codex 的工程时他的脚本铺的；G.groundSkin）
  -- 打在体素地面上的点（弹着点、往下探的射线落点）挪到皮上：皮盖着的地方体素沉在皮下面一格，特效、落地的碎片照体素的点摆就埋在皮底下。
  --   du（可以不给）：来的方向——沿着它退回到皮的高度（斜着打下来的弹着点不只是高了一格，还得往回退一点）；没给就直着往上挪。
  --   离皮 2.5 格以上的（桥下、坑道里）不动。Fx.lua 的 impact / groundUnder 用
  G.skinLift = function(p, du)
    if not (G.groundSkin and Map.skinTop) then return p end
    local top = Map.skinTop(p.X, p.Z)
    if not top or top <= p.Y or top - p.Y > 2.5 then return p end
    if du and du.Y < -0.05 then
      local t = (top - p.Y) / -du.Y
      if t < 12 then
        local q = p - du * t
        local top2 = Map.skinTop(q.X, q.Z)
        if top2 and math.abs(top2 - top) < 2 then return V(q.X, top2, q.Z) end
      end
    end
    return V(p.X, top, p.Z)
  end

  ---------------------------------------------------------------- 弹坑的焦痕
  -- 皮盖着的地方体素沉在下面，挖了也看不见：服务器（Battle.lua）在那儿不挖坑，只把「哪儿炸过、多大」写在 workspace 属性 VpScorch 上
  --   （「第几局:一共几个:x,z,r;x,z,r;…」，只留最近六十个），这里照着在皮上画焦痕：两片叠着的深色圆片（外圈淡、里圈深），顺着坡贴在地上。
  --   新一局（局号变了）全收掉
  local scorch = { gen = nil, seen = 0, parts = {} }
  local SCORCH_MAX = 90
  local function scorchDisc(x, z, r, tr, col)
    local h = Map.skinTop(x, z) or Map.height(x, z)
    local e = 3
    local nrm = V(Map.height(x - e, z) - Map.height(x + e, z), 2 * e, Map.height(x, z - e) - Map.height(x, z + e)).Unit
    local p = Instance.new("Part")
    p.Name = "Scorch"
    p.Shape = Enum.PartType.Cylinder
    p.Anchored = true
    p.CanCollide, p.CanQuery, p.CanTouch, p.CastShadow = false, false, false, false
    p.Material = Enum.Material.Slate
    p.Color = col
    p.Transparency = tr
    p.Size = V(0.12, r * 2, r * 2)
    p.TopSurface, p.BottomSurface = Enum.SurfaceType.Smooth, Enum.SurfaceType.Smooth
    -- 圆柱的轴是 X：让它顺着地面的法线
    local up = nrm
    local side = (math.abs(up.Y) > 0.99) and V(1, 0, 0) or up:Cross(V(0, 1, 0)).Unit
    p.CFrame = CFrame.fromMatrix(V(x, h, z) + up * 0.1, up, side)
    p.Parent = folder
    return p
  end
  local function scorchAdd(x, z, r)
    local a = scorchDisc(x, z, r * 1.15, 0.55, RGB(52, 44, 34))
    local b = scorchDisc(x, z, r * 0.62, 0.3, RGB(30, 26, 22))
    table.insert(scorch.parts, a)
    table.insert(scorch.parts, b)
    while #scorch.parts > SCORCH_MAX * 2 do
      local old = table.remove(scorch.parts, 1)
      old:Destroy()
    end
    st.scorch = #scorch.parts // 2
  end
  local function scorchClear()
    for _, p in ipairs(scorch.parts) do p:Destroy() end
    table.clear(scorch.parts)
    scorch.seen = 0
    st.scorch = 0
  end
  local function syncScorch()
    if not (st.on and folder) then return end
    local sv = workspace:GetAttribute("VpScorch")
    if type(sv) ~= "string" or sv == "" then
      if scorch.gen ~= nil then scorchClear() scorch.gen = nil end
      return
    end
    local gen, total, body = string.match(sv, "^(%d+):(%d+):(.*)$")
    gen, total = tonumber(gen), tonumber(total)
    if not gen then return end
    if gen ~= scorch.gen then
      scorchClear()
      scorch.gen = gen
    end
    -- body 里是最近的几个，最后一个是第 total 个
    local items = {}
    for item in string.gmatch(body, "[^;]+") do items[#items + 1] = item end
    local first = total - #items + 1
    for i, item in ipairs(items) do
      local idx = first + i - 1
      if idx > scorch.seen then
        local x, z, r = string.match(item, "^(%-?[%d%.]+),(%-?[%d%.]+),([%d%.]+)$")
        x, z, r = tonumber(x), tonumber(z), tonumber(r)
        if x and z and r then scorchAdd(x, z, r) end
      end
    end
    scorch.seen = math.max(scorch.seen, total)
  end
  workspace:GetAttributeChangedSignal("VpScorch"):Connect(function() pcall(syncScorch) end)

  ---------------------------------------------------------------- 桥被炸断：本机的 Map.BRIDGE_DOWN 跟着服务器
  local function syncBridges()
    local M = G.Map
    if not (M and M.VERMILION and M.BRIDGE_DOWN) then return end
    local s = workspace:GetAttribute("VpBridgeDown")
    local now = {}
    if type(s) == "string" then
      for n in string.gmatch(s, "%d+") do now[tonumber(n)] = true end
    end
    for i = 1, #(M.BRIDGES or {}) do M.BRIDGE_DOWN[i] = now[i] or nil end
  end
  workspace:GetAttributeChangedSignal("VpBridgeDown"):Connect(syncBridges)

  ---------------------------------------------------------------- 河水声
  -- 镜头离河近了有一点流水声：一个看不见的零件摆在离镜头最近的那一处水面上，挂两层循环的噪声（Roblox 自带的风声采样截一段、削掉低音——
  --   没有真的流水录音；两层的循环长度、快慢不一样，接缝互相盖住）。离水面两百六十格以外听不见，飞在天上听不见；
  --   嫌吵 / 不像：RIVER.vol 改小，改成 0 就没有了
  local RIVER = { r = 260, vol = 0.6, part = nil, a = nil, b = nil, t = 0, k = 0, want = 0, pos = nil }
  st.river = RIVER
  local function riverLayer(parent, id, lo, hi, speed, eq)
    local s = Instance.new("Sound")
    s.Name = "River"
    s.SoundId = id
    s.Looped = true
    s.Volume = 0
    s.PlaybackSpeed = speed
    s.RollOffMode = Enum.RollOffMode.InverseTapered
    s.RollOffMinDistance, s.RollOffMaxDistance = 70, RIVER.r * 1.6
    pcall(function()
      s.PlaybackRegionsEnabled = true
      s.LoopRegion = NumberRange.new(lo, hi)
    end)
    local e = Instance.new("EqualizerSoundEffect")
    e.LowGain, e.MidGain, e.HighGain = eq[1], eq[2], eq[3]
    e.Parent = s
    if G.sndOutside then pcall(G.sndOutside, s) end   -- 车外的声音那一组（坐在车里闷一点；音量设置跟着走）
    s.Parent = parent
    return s
  end
  local function riverStep(cp, now, dt)
    local ids = G.sndIds
    if not (ids and ids.WIND) or RIVER.vol <= 0 then return end
    if now - RIVER.t > 0.4 then
      RIVER.t = now
      -- 离镜头最近的水面：脚下就是的话就是脚下，不然周围三圈各 12 个方向找（河床在水面以下半格多的才算水）
      local bx, bz, bd = nil, nil, 1e9
      if Map.terrain(cp.X, cp.Z) < -0.6 then
        bx, bz, bd = cp.X, cp.Z, 0
      else
        for ring = 1, 3 do
          local r = ring * RIVER.r / 3
          for k = 0, 11 do
            local a = k * math.pi / 6 + ring * 0.26
            local x, z = cp.X + sin(a) * r, cp.Z + cos(a) * r
            if not bx and Map.terrain(x, z) < -0.6 then bx, bz, bd = x, z, r end
          end
          if bx then break end
        end
      end
      if bx then
        local up = max(cp.Y, 0)
        local d = sqrt(bd * bd + up * up)
        RIVER.want = math.clamp(1 - (d - 50) / (RIVER.r - 50), 0, 1)
        RIVER.pos = V(bx, 1, bz)
      else
        RIVER.want = 0
      end
    end
    RIVER.k += (RIVER.want - RIVER.k) * min(1, dt * 1.5)
    if RIVER.k < 0.01 and RIVER.want == 0 then
      RIVER.k = 0
      if RIVER.part and RIVER.a.IsPlaying then
        RIVER.a:Stop()
        RIVER.b:Stop()
      end
      return
    end
    if not RIVER.part then
      local p = Instance.new("Part")
      p.Name = "RiverSound"
      p.Anchored, p.Transparency = true, 1
      p.CanCollide, p.CanQuery, p.CanTouch = false, false, false
      p.Size = V(1, 1, 1)
      p.CFrame = CF(RIVER.pos or cp)
      p.Parent = folder
      RIVER.part = p
      RIVER.a = riverLayer(p, ids.WIND, 2.0, 5.2, 1.35, { -20, -3, 3 })     -- 亮的一层：哗哗的
      RIVER.b = riverLayer(p, ids.WIND, 2.6, 4.9, 0.8, { -12, 0, -6 })      -- 低的一层：闷一点的底
    end
    if RIVER.pos then RIVER.part.CFrame = CF(RIVER.pos) end
    RIVER.a.Volume = RIVER.k * RIVER.vol
    RIVER.b.Volume = RIVER.k * RIVER.vol * 0.75
    if not RIVER.a.IsPlaying then
      RIVER.a:Play()
      RIVER.b:Play()
    end
  end

  ---------------------------------------------------------------- codex 的地图（12-19 晚：地点文件拿 codex 的 Roblox 工程当底）
  --   Workspace.VermilionPass：codex 用零件拼的整张图（服务器上的，流式加载身边一片）。Forest 下面按 350 格一格分了两千多个模型
  --   （名字「列_行」：列 = floor(x / 350)、行 = floor(−z / 350)），一格里的树的零件都直接挂在那个模型下面。
  --   workspace.VermilionPass_ClientArt：codex 的脚本在本机造的高精度模型——Bridges（三座桥）、Settlements（房子，一片街区一块）、
  --   Woodland（镜头附近的格，一棵树一个零件，按格分组）、Landscape（地表）、Alps（雪山）。
  --   · 树倒了：那一棵的零件（那一格里离这棵树最近的那些）绕树根放倒；高精度的那一棵（Woodland 里位置对得上的）一样放倒。
  --     那一格重新流进来 / 高精度的重新种了一遍：隔一会儿把还倒着的补上。新一局立回去
  --   · 房子塌了（workspace 属性 VpBldDown：哪几件塌着）：盖着它的那一块街区的高精度模型收起来、这一块里别的房子露出零件拼的；
  --     新一局换回去。桥断了（VpBridgeDown）：那座桥的高精度模型收起来
  --   · G.groundSkin：Landscape 里有东西 = 地表铺上了
  --   · workspace 属性 VpDetailK（只在本机）：照帧率（G.perfK）告诉 codex 的脚本树的高精度模型画多远
  do
    local CELLW = 350
    local SINKY = 0.22            -- 灌木压扁到原来的多少
    local recs = {}               -- [树的编号] = { t 树, parts = { { 零件, 原来的 CFrame, 原来的大小 }… }, src = 那一格的模型, art = 高精度那一组 }
    local byCell = {}             -- [格名] = { 编号… }
    local dirty = {}              -- [格名] = 什么时候再补一遍
    local conns = {}
    local pollT, sweepT = 0, 0
    local nativeChunk = {}        -- [街区的高精度零件] = true：收起来了、露着零件拼的
    local buf = {}
    local META = nil
    local function codexMap() return workspace:FindFirstChild("VermilionPass") end
    local function clientArt() return workspace:FindFirstChild("VermilionPass_ClientArt") end
    local function cellName(x, z) return floor(x / CELLW) .. "_" .. floor(-z / CELLW) end
    -- 这一棵树的零件：那一格里、离树根不远、而且离它最近的树就是这一棵的
    local function nearestIs(t, px, pz)
      local list = Map.treesNear(px, pz, 18, buf)
      local best, bd = nil, 1e9
      for i = 1, #list do
        local o = list[i]
        local dx, dz = o.x - px, o.z - pz
        local d = dx * dx + dz * dz
        if d < bd then best, bd = o, d end
      end
      return best ~= nil and best.id == t.id
    end
    local function collect(rec)
      local t = rec.t
      rec.parts = {}
      local cm = codexMap()
      local woods = cm and cm:FindFirstChild("Forest")
      local cell = woods and woods:FindFirstChild(cellName(t.x, t.z))
      rec.src = cell
      local R = max(6, (t.r or 2) * 6)
      if cell then
        for _, p in ipairs(cell:GetChildren()) do
          if p:IsA("BasePart") then
            local pos = p.Position
            if abs(pos.X - t.x) < R and abs(pos.Z - t.z) < R and nearestIs(t, pos.X, pos.Z) then
              rec.parts[#rec.parts + 1] = { p, p.CFrame, p.Size }
            end
          end
        end
      end
      local art = clientArt()
      local layer = art and art:FindFirstChild("Woodland")
      local grp = layer and layer:FindFirstChild(cellName(t.x, t.z))
      rec.art = grp
      if grp then
        local best, bd = nil, 9
        for _, p in ipairs(grp:GetChildren()) do
          if p:IsA("BasePart") then
            local pos = p.Position
            local dx, dz = pos.X - t.x, pos.Z - t.z
            local d = dx * dx + dz * dz
            if d < bd then best, bd = p, d end
          end
        end
        if best then rec.parts[#rec.parts + 1] = { best, best.CFrame, best.Size } end
      end
    end
    local function pose(rec, dn)
      local t = rec.t
      if t.fam == "bush" then
        for _, e in ipairs(rec.parts) do
          local p = e[1]
          if p.Parent then
            p.Size = V(e[3].X, e[3].Y * SINKY, e[3].Z)
            p.CFrame = e[2] - V(0, e[3].Y * (1 - SINKY) * 0.5, 0)
          end
        end
        return
      end
      local B = V(t.x, Map.height(t.x, t.z), t.z)
      local dir = V(sin(dn.yaw), 0, cos(dn.yaw))
      local rot = CF(B) * CFrame.fromAxisAngle(UPV:Cross(dir), fallAngle(dn)) * CF(-B)
      for _, e in ipairs(rec.parts) do
        if e[1].Parent then e[1].CFrame = rot * e[2] end
      end
    end
    local function unpose(rec)
      for _, e in ipairs(rec.parts) do
        local p = e[1]
        if p.Parent then
          p.Size = e[3]
          p.CFrame = e[2]
        end
      end
    end
    function CX.fall(id, t, animate)
      local rec = { t = t }
      recs[id] = rec
      local cn = cellName(t.x, t.z)
      byCell[cn] = byCell[cn] or {}
      table.insert(byCell[cn], id)
      collect(rec)
      if animate and t.fam ~= "bush" then falling[id] = t else pose(rec, down[id]) end
    end
    function CX.step()
      for id in pairs(falling) do
        local dn, rec = down[id], recs[id]
        if not dn or not rec then
          falling[id] = nil
        else
          pose(rec, dn)
          if clock() - dn.t0 > FALL_T + 0.5 then falling[id] = nil end
        end
      end
    end
    function CX.reset()
      for _, rec in pairs(recs) do unpose(rec) end
      table.clear(recs)
      table.clear(byCell)
      table.clear(dirty)
    end
    -- 一格重新流进来 / 高精度的重新种了：这一格里还倒着的树重新找零件、直接摆成倒着的
    local function redo(cn)
      for _, id in ipairs(byCell[cn] or {}) do
        local rec, dn = recs[id], down[id]
        if rec and dn and not falling[id] then
          local stale = rec.src == nil or rec.src.Parent == nil or (rec.art ~= nil and rec.art.Parent == nil)
          local art = clientArt()
          local layer = art and art:FindFirstChild("Woodland")
          local grp = layer and layer:FindFirstChild(cn)
          if stale or grp ~= rec.art or #rec.parts == 0 then
            unpose(rec)
            collect(rec)
            pose(rec, dn)
          end
        end
      end
    end
    -- 街区的高精度模型：这一点在不在这一块里
    local function inside(p, x, z)
      local c, sz = p.Position, p.Size
      return abs(x - c.X) <= sz.X / 2 + 2 and abs(z - c.Z) <= sz.Z / 2 + 2
    end
    local CATS = { "Village", "Farm", "Works", "Cover", "Roadside", "Spawns", "Objectives", "Trim" }
    local function showNative(chunk, show)
      local cm = codexMap()
      if not cm then return end
      for _, cat in ipairs(CATS) do
        local f = cm:FindFirstChild(cat)
        if f then
          for _, m in ipairs(f:GetChildren()) do
            if cat ~= "Trim" or string.sub(m.Name, 1, 10) ~= "Bridges | " then
              local probe = m:IsA("Model") and m:FindFirstChildWhichIsA("BasePart") or nil
              if probe and inside(chunk, probe.Position.X, probe.Position.Z) then
                for _, p in ipairs(m:GetChildren()) do
                  if p:IsA("BasePart") and p.Transparency < 1 then p.LocalTransparencyModifier = show and 0 or 1 end
                end
              end
            end
          end
        end
      end
    end
    local function syncBlds()
      local art = clientArt()
      local sett = art and art:FindFirstChild("Settlements")
      if not sett then return end
      META = META or require(RS:WaitForChild("VermilionMeta"))
      local want = {}
      local str = workspace:GetAttribute("VpBldDown")
      if type(str) == "string" then
        for item in string.gmatch(str, "%d+") do
          local o = META.objs[tonumber(item)]
          local b = o and o.b
          if b then
            for _, ch in ipairs(sett:GetChildren()) do
              if ch:IsA("BasePart") and inside(ch, b[1], b[3]) then want[ch] = true end
            end
          end
        end
      end
      for ch in pairs(nativeChunk) do
        if not want[ch] then
          nativeChunk[ch] = nil
          if ch.Parent then
            ch.LocalTransparencyModifier = 0
            showNative(ch, false)
          end
        end
      end
      for ch in pairs(want) do
        if not nativeChunk[ch] then
          nativeChunk[ch] = true
          ch.LocalTransparencyModifier = 1
        end
        showNative(ch, true)   -- 每次都补一遍：codex 的脚本会把新流进来的零件又藏起来
      end
    end
    local function syncBridgeArt()
      local art = clientArt()
      local f = art and art:FindFirstChild("Bridges")
      if not f then return end
      for _, D in ipairs(Map.BRIDGES or {}) do
        local dn = Map.BRIDGE_DOWN ~= nil and Map.BRIDGE_DOWN[D.i] == true
        for _, p in ipairs(f:GetChildren()) do
          if p:IsA("BasePart") and abs(p.Position.Z - D.z) < 90 and abs(p.Position.X) < 420 then
            p.LocalTransparencyModifier = dn and 1 or 0
          end
        end
      end
    end
    CX.syncBlds, CX.syncBridgeArt = syncBlds, syncBridgeArt   -- 测试用
    function CX.poll(now)
      if now - pollT < 1 then return end
      pollT = now
      local art = clientArt()
      local land = art and art:FindFirstChild("Landscape")
      G.groundSkin = (land ~= nil and #land:GetChildren() > 0) or nil
      st.ground = land and #land:GetChildren() or 0
      pcall(function() workspace:SetAttribute("VpDetailK", math.clamp(G.perfK or 1, 0.35, 1.2)) end)
      for cn, at in pairs(dirty) do
        if now >= at then
          dirty[cn] = nil
          pcall(redo, cn)
        end
      end
      if now - sweepT > 3 then
        sweepT = now
        pcall(syncBlds)
        pcall(syncBridgeArt)
      end
    end
    local function mark(o)
      if byCell[o.Name] then dirty[o.Name] = clock() + 2 end
    end
    function CX.start()
      CX.stop()
      CX.on = workspace:GetAttribute("VpCodex") == true or codexMap() ~= nil
      if not CX.on then return end
      -- 雪山、谷外都是 codex 的：HoggarFar 一格也不拼（体素那一块里的替身照旧）
      local C = (Map.HT and Map.HT.CORE) or { x0 = -6144, x1 = 6144, z0 = -6144, z1 = 6144 }
      G.farTiles = { on = true, covers = function(x0, z0, x1, z1)
        return not (x0 >= C.x0 and x1 <= C.x1 and z0 >= C.z0 and z1 <= C.z1)
      end }
      if G.hoggarFarRestart then pcall(G.hoggarFarRestart) end
      task.spawn(function()
        local cm = workspace:WaitForChild("VermilionPass", 60)
        local woods = cm and cm:WaitForChild("Forest", 30)
        if woods and CX.on then conns[#conns + 1] = woods.ChildAdded:Connect(mark) end
        local art = workspace:WaitForChild("VermilionPass_ClientArt", 120)
        local layer = art and art:WaitForChild("Woodland", 120)
        if layer and CX.on then conns[#conns + 1] = layer.ChildAdded:Connect(mark) end
      end)
      conns[#conns + 1] = workspace:GetAttributeChangedSignal("VpBldDown"):Connect(function() task.defer(function() pcall(syncBlds) end) end)
      conns[#conns + 1] = workspace:GetAttributeChangedSignal("VpBridgeDown"):Connect(function() task.defer(function() pcall(syncBridgeArt) end) end)
    end
    function CX.stop()
      for _, c in ipairs(conns) do pcall(function() c:Disconnect() end) end
      table.clear(conns)
      if CX.on then CX.reset() end
      table.clear(nativeChunk)
      CX.on = false
      pollT, sweepT = 0, 0
    end
  end

  ---------------------------------------------------------------- 开、关（换图）
  local function stop()
    if not st.on then return end
    st.on = false
    if folder then folder:Destroy() end
    folder = nil
    table.clear(cells)
    table.clear(queue)
    table.clear(queued)
    table.clear(tiles)
    table.clear(pools)
    table.clear(tmpl)
    table.clear(down)
    table.clear(falling)
    table.clear(moveP)
    table.clear(moveC)
    floraReady, forestReady, farReady = false, false, false
    CX.stop()
    RIVER.part, RIVER.a, RIVER.b, RIVER.k, RIVER.want, RIVER.pos = nil, nil, nil, 0, 0, nil   -- 零件在 folder 里，跟着一起没了
    table.clear(scorch.parts)
    scorch.gen, scorch.seen = nil, 0
    G.groundSkin = nil
    st.mode, st.trees, st.rocks, st.tiles, st.far, st.mount, st.ground, st.scorch, st.queue, st.cells = nil, 0, 0, 0, 0, 0, 0, 0, 0, 0
    if G.farTiles then
      G.farTiles = nil
      if G.hoggarFarRestart then pcall(G.hoggarFarRestart) end
    end
  end
  local function start()
    stop()
    Map = G.Map
    if not (Map and Map.VERMILION) then return end
    FL = Map.FLORA or require(RS:WaitForChild("VermilionFlora"))
    folder = Instance.new("Folder")
    folder.Name = "VermilionView"
    folder.Parent = workspace
    for r = 0, 19 do
      for c = 0, 19 do
        local x0, z0 = (c - 10) * 560, (r - 10) * 560
        tiles[c + 20 * r] = { c = c, r = r, x0 = x0, z0 = z0, x1 = x0 + 560, z1 = z0 + 560, top = Map.height(x0 + 280, z0 + 280) + 80,
          i0 = floor(x0 / CELL), i1 = floor((x0 + 559.99) / CELL), k0 = floor(z0 / CELL), k1 = floor((z0 + 559.99) / CELL),
          near = false, rich = false, shown = false, mode = 0, parts = {}, lparts = {} }
      end
    end
    st.on = true
    startT, resolveT = clock(), 0
    lastPlanP = nil
    CX.start()
    syncBridges()
    task.defer(function() pcall(syncScorch) end)
  end
  -- 导入的模型到了没有：树 / 石头的原型（七十五种齐了才用网格）、远景块、雪山——进服时是陆续传到的，隔一秒看一次
  local function resolve()
    if CX.on then   -- codex 的地图：树、林子、雪山都是他的，这里什么都不摆
      if not floraReady then
        st.mode = "codex"
        floraReady, forestReady, farReady = true, true, true
        task.defer(function() pcall(syncAttr) end)
      end
      return
    end
    if not floraReady then
      local flag = workspace:GetAttribute("VpFlora")
      local all = impFolder("Scenery") ~= nil
      if all then
        for i = 0, #FL.species do
          local sp = FL.species[i]
          if sp and not (protoPart(sp.key) and (sp.fam == "pole" or (protoPart(sp.key .. "_m") and protoPart(sp.key .. "_p")))) then all = false break end
        end
        for i = 0, 7 do
          if all and not protoPart("vprk" .. i) then all = false end
        end
      end
      if all then
        st.mode = "mesh"
      elseif flag == false or clock() - startT > 45 then   -- 服务器说没导入 / 等了四十五秒还没齐：零件拼的
        st.mode = "prim"
        D0.inR, D0.outR = 420, 520   -- 零件拼的只画近处
        applyK()
        if flag ~= false then warn("[赤桥雪谷] 树和岩石的原型没到齐：先用圆柱、方块代替。重新导入一遍 models/vermilion/vermilion_flora.glb") end
      end
      if st.mode then
        buildTmpls()
        floraReady = true
        lastPlanP = nil
        task.defer(function() pcall(syncAttr) end)
      end
    end
    if not forestReady and workspace:GetAttribute("VpForest") ~= false then pcall(setupForest) end
    if not farReady and workspace:GetAttribute("VpFar") ~= false then pcall(setupFar) end
  end

  RunService.Heartbeat:Connect((G.perfWrap or function(_, f) return f end)("vermilion", function(dt)
    if not st.on then return end
    local cp = st.camAt or cam.CFrame.Position   -- st.camAt：测试用（镜头被菜单 / 机库占着时定一个位置）
    local s = cp.X + cp.Y + cp.Z
    if s - s ~= 0 then return end   -- 镜头的位置不是正常的数：这一帧不动
    local now = clock()
    if not (floraReady and forestReady and farReady) and now - resolveT > 1 then
      resolveT = now
      resolve()
    end
    pcall(riverStep, cp, now, (type(dt) == "number" and dt > 0) and min(dt, 0.1) or 1 / 60)
    if not floraReady then return end
    stepFalls()
    if CX.on then   -- codex 的地图：不规划、不摆自己的树
      CX.poll(now)
      return
    end
    if abs(quality() - (D.k or 1)) > 0.01 then
      applyK()
      lastPlanP = nil
    end
    -- 镜头挪了 16 格以上、或者过了半秒（放大看的方向变了）重新规划一次
    if not lastPlanP or (cp - lastPlanP).Magnitude > 16 or now - lastPlanT > 0.5 then
      -- 大厅、训练场不在这张图上：什么都不画（那边的坐标在十万格外，本来也没有块是近的）
      lastPlanP, lastPlanT = cp, now
      plan(cp)
    end
    work()
  end))
  if G.onMap then G.onMap(function() start() end) end
  start()
  -- 测试用
  G.vpViewPlan = function(p) if st.on and floraReady and not CX.on then plan(p) work() end end
  G.vpCodexView = CX
  G.vpViewResolve = function() if st.on then resolve() end end
  G.vpViewTiles = function() return tiles end
  G.vpViewCells = function() return cells end
end

return VermilionView

--!native
-- 全面大战场（客户端）——阿哈加尔 65 × 65 公里的地形网格：坦克战场那一块（HoggarTerrain.CORE）是服务器写的体素，外面全是这里按同一个函数生成的网格
--   用户 12-01：「在飞机交战的区域 非常大的区域内 我永远看不到地图的边界 且完全不影响我对地图内容的识别的判断
--   不会出现雪山图那样 非常烂的streaming 我从远到近看居然会看出来区别」「整个做到65kmx65km 我需要你做到每一平方米都是你自己雕刻出来的」
--   · 形状、材质都照 ReplicatedStorage.HoggarTerrain（服务器写体素、飞机判撞地、炮弹落点用的同一个函数）：远看近看是同一座山、同一片沙丘
--   · 2048 格一块（Roblox 一个 MeshPart 最大 2048 × 2048 × 2048 格），离镜头越远格点越稀（8 → 512 格）：一块 2048 的网格最多 64 × 64 格，
--     近了拆成四块 1024（格点 16）、再近拆成十六块 512（格点 8）；新的一份在后台算好以后一帧里换上——旧的一直摆着，不出窟窿、不会一块块冒出来
--   · 块边挂一圈往下的裙边：相邻两块疏密不一样时接缝那条缝看不到
--   · 近处（格点 8、16）按材质分开（沙、砂岩、岩石、玄武岩……用 Roblox 自带材质的纹理），远处一块一种材质、颜色在顶点色里；
--     远处的点按周围五个点平均（高度、颜色）：小石头不会变成一根根闪的尖刺
--   · 高的地形（台地、火山高原、火山颈）画得比平地远（最远三万格），再往外是 Scenery 那圈平地 + 大气的雾
--   · EditableMesh：先在可改的网格里填好、复制成固定大小的（Roblox 客户端可改的网格只给八份左右的内存，固定的按实际大小算），再删掉可改的那份；
--     内存不够就把格点放稀、半径收小再来
--   · 坦克战场那一块：服务器后台还在写体素时（workspace 属性 TerrainBusy）画一份稀的、沉下去的（体素出来以后盖在它上面），写完收掉
--   不挡人、不挡射线、不碰撞；近处的投影子。镜头在大厅、训练场时收起来（照战场中间先算好，出生时周围已经有了）
local HoggarFar = {}

function HoggarFar.init(G)
  local Map = G.Map
  local AS = game:GetService("AssetService")
  local RunService = game:GetService("RunService")
  local V, CF, C3, V2 = Vector3.new, CFrame.new, Color3.new, Vector2.new
  local floor, max, min, abs, sqrt = math.floor, math.max, math.min, math.abs, math.sqrt
  local noise = math.noise
  local now = os.clock

  local TILE, NQ = 2048, 64        -- 一块 2048 格；一份网格最多 64 × 64 格
  local HMAX = 131072              -- 最远画到 ±HMAX（图是 ±91000）
  local RMAX = 49152               -- 高的地形（台地、火山高原、火山颈）的网格画到离镜头多远
  local RFAR = 61440               -- 再往外（和没画网格的块）：一块块平的色块（这一片的平均高度、平均颜色），飞得高时整张 65 公里的图都看得到
  local st = {
    gen = 0, tiles = {}, queue = {}, ok = nil, warned = false, busyJob = false,
    K = 64, R0 = 20480, budget = 0.004, nParts = 0, nTris = 0, built = 0, fails = 0, budgetHit = 0,
    coreOn = false, hidden = false, lastPlan = 0,
  }
  -- 测试台（workspace 属性 FarMeshCfg = "K,R0,RMAX"）：调小了跑得快
  do
    local cfg = workspace:GetAttribute("FarMeshCfg")
    if type(cfg) == "string" then
      local k, r0, rm = cfg:match("^(%d+),(%d+),(%d+)$")
      if k then
        st.K, st.R0, RMAX = tonumber(k), tonumber(r0), tonumber(rm)
        RFAR = RMAX + 6144
      end
    end
  end
  local folder = nil
  local HT, PLAIN, CORE = nil, 12, nil
  local COL, MATE = {}, {}

  local function say(msg)
    if st.warned then return end
    st.warned = true
    warn("[全面大战场] 远处地形网格：" .. tostring(msg))
  end

  ---------------------------------------------------------------- 生成一份网格
  -- 三个后台协程一起做（建网格时 Roblox 的两个异步调用要等好几帧，那时不占 CPU）：每个协程每帧最多花 1/3 的预算
  local NW = 3
  local cur = { t = now() }   -- 正在跑的那个协程的计时（每个协程一张表；让帧醒过来以后把自己设回当前）
  local function tick()
    local w = cur
    if now() - w.t > st.budget / NW then
      task.wait()
      cur = w
      w.t = now()
    end
  end
  -- 可改的网格 → 固定大小的（省内存预算）→ MeshPart
  local MP_OPT = nil
  pcall(function() MP_OPT = { CollisionFidelity = Enum.CollisionFidelity.Box, RenderFidelity = Enum.RenderFidelity.Precise } end)
  local function finish(em)
    local w = cur   -- 下面两个异步调用会让出几帧：回来以后把自己设回当前
    local fixed = nil
    pcall(function() fixed = AS:CreateEditableMeshAsync(Content.fromObject(em)) end)
    if fixed then
      em:Destroy()
      em = fixed
    end
    local ok, mp = pcall(function() return AS:CreateMeshPartAsync(Content.fromObject(em), MP_OPT) end)
    if not ok or not mp then
      ok, mp = pcall(function() return AS:CreateMeshPartAsync(Content.fromObject(em)) end)
    end
    cur = w
    if not ok or not mp then
      em:Destroy()
      error(tostring(mp))
    end
    return mp, em
  end
  local function newEm()
    local ok, em = pcall(function() return AS:CreateEditableMesh() end)
    if not ok or not em then error("budget " .. tostring(em)) end
    return em
  end

  -- x0, z0：西北角；size：边长；s：格点间距；sink：往下沉多少（坦克战场那一块的替身，nil = 不沉）
  -- 返回 { parts = {...}, ems = {...}, lo, hi, tris }
  local UVN, UVF = 12, 48
  local function buildMesh(x0, z0, size, s, sink)
    local n = size // s
    local W = n + 3                 -- 多一圈：法线、坡度、凹凸用到外面的点
    local NI = n + 1
    local sample, material = HT.sample, HT.material
    local far = s >= 256
    local o = s / 3
    local hs = table.create(W * W, 0)
    local KD, EX, CR, RK, RG, RH, AX = table.create(NI * NI), table.create(NI * NI), table.create(NI * NI), table.create(NI * NI), table.create(NI * NI), table.create(NI * NI), table.create(NI * NI)
    local colR, colG, colB = table.create(NI * NI, 1), table.create(NI * NI, 1), table.create(NI * NI, 1)
    local MATN = table.create(NI * NI)
    for k = 0, n + 2 do
      local z = z0 + (k - 1) * s
      for i = 0, n + 2 do
        local x = x0 + (i - 1) * s
        local inner = i >= 1 and i <= n + 1 and k >= 1 and k <= n + 1
        local h, kind, ex, cr, rk, reg, rh, aux = sample(x, z, s)
        if far then   -- 稀的网格：周围四个点一起平均（小东西不变成尖刺）
          local h1 = sample(x + o, z, s)
          local h2 = sample(x - o, z, s)
          local h3 = sample(x, z + o, s)
          local h4 = sample(x, z - o, s)
          h = 0.4 * h + 0.15 * (h1 + h2 + h3 + h4)
        end
        hs[k * W + i + 1] = h
        if inner then
          local id = (k - 1) * NI + i
          KD[id], EX[id], CR[id], RK[id], RG[id], RH[id], AX[id] = kind, ex, cr, rk, reg, rh, aux
        end
      end
      tick()
    end
    -- 每个点：法线、材质、颜色
    local PX, PY, PZ = table.create(NI * NI), table.create(NI * NI), table.create(NI * NI)
    local NX, NY, NZ = table.create(NI * NI), table.create(NI * NI), table.create(NI * NI)
    local cx, cz = x0 + size / 2, z0 + size / 2
    for k = 1, n + 1 do
      local z = z0 + (k - 1) * s
      for i = 1, n + 1 do
        local x = x0 + (i - 1) * s
        local id = (k - 1) * NI + i
        local c = k * W + i + 1
        local h = hs[c]
        local hl, hr, hu, hd = hs[c - 1], hs[c + 1], hs[c - W], hs[c + W]
        local dx, dz = (hr - hl) / (2 * s), (hd - hu) / (2 * s)
        local slope = sqrt(dx * dx + dz * dz)
        local nl = sqrt(dx * dx + 1 + dz * dz)
        NX[id], NY[id], NZ[id] = -dx / nl, 1 / nl, -dz / nl
        local y = h
        if sink then y = min(h, hl, hr, hu, hd) - sink end
        -- 最外一圈点往里收 0.01 格：一份网格最宽 2047.98 格（Roblox 上限 2048，正好卡在线上的话可能建不出来）；缝隙比一个像素小得多，裙边也盖着
        local px, pz = x - cx, z - cz
        if i == 1 then px += 0.01 elseif i == n + 1 then px -= 0.01 end
        if k == 1 then pz += 0.01 elseif k == n + 1 then pz -= 0.01 end
        PX[id], PY[id], PZ[id] = px, y, pz
        local name = material(x, z, h, slope, KD[id], EX[id], CR[id], RK[id], RG[id], RH[id], AX[id])
        MATN[id] = name
        local col = COL[name] or COL.Sand
        local r, g, b = col[1], col[2], col[3]
        if far then   -- 稀的：颜色按周围四个点的材质平均（深色砾石、沙带不会一格一格地闪）
          for q = 1, 4 do
            local xx = x + ((q == 1) and o or ((q == 2) and -o or 0))
            local zz = z + ((q == 3) and o or ((q == 4) and -o or 0))
            local hh, kk, e2, c2, r2, g2, rh2, a2 = sample(xx, zz, s)
            local nm = material(xx, zz, hh, slope, kk, e2, c2, r2, g2, rh2, a2)
            local cc = COL[nm] or COL.Sand
            r += cc[1]
            g += cc[2]
            b += cc[3]
          end
          r, g, b = r / 5, g / 5, b / 5
        end
        -- 颜色和坦克那一块的体素一样（同一套材质、同一张颜色表，不加随机的斑驳：不然交界一眼看得出，12-01「地图有接缝」）；
        --   只加环境光遮蔽：比四周低的地方（岩缝、岩脚、沟底）暗一点——有体积，不像一层塑料（12-01「现在有点塑料感」）
        local avg = (hl + hr + hu + hd + hs[c - W - 1] + hs[c - W + 1] + hs[c + W - 1] + hs[c + W + 1]) / 8
        local ao = 1 - 0.42 * math.clamp((avg - h) / (1.2 * s + 4), 0, 1) ^ 0.8
        if s <= 128 then   -- 近、中景：颜色在 MeshPart.Color（按材质分开），顶点色只带遮蔽
          colR[id], colG[id], colB[id] = ao, ao, ao
        else
          colR[id], colG[id], colB[id] = r * ao, g * ao, b * ao
        end
      end
      if k % 8 == 0 then tick() end
    end
    -- 三角形分组：近处按材质（多数），远处一组；整份高差超过 1950 格（Roblox 上限 2048）再按四个象限分
    local lo, hi = 1e9, -1e9
    for id = 1, NI * NI do
      local y = PY[id]
      if y < lo then lo = y end
      if y > hi then hi = y end
    end
    -- 裙边：四条边各往下挂一圈，深 = 8 + 0.75 × 格点 + 边上起伏的 1.2 倍（按四格一段拉直比）
    local function edgeDev(ids)
      local dev = 0
      for j = 1, #ids do
        local a = floor((j - 1) / 4) * 4 + 1
        local b = min(a + 4, #ids)
        if b > a then
          local t = (j - a) / (b - a)
          local yl = PY[ids[a]] + (PY[ids[b]] - PY[ids[a]]) * t
          dev = max(dev, abs(PY[ids[j]] - yl))
        end
      end
      return dev
    end
    local EDGES = {}
    do
      local north, south, west, east = {}, {}, {}, {}
      for i = 1, NI do
        north[i] = i
        south[i] = n * NI + i
        west[i] = (i - 1) * NI + 1
        east[i] = (i - 1) * NI + NI
      end
      EDGES = { { north, "N" }, { south, "S" }, { west, "W" }, { east, "E" } }
      for _, E in ipairs(EDGES) do
        E[3] = min(300, 8 + 0.75 * s + 1.2 * edgeDev(E[1]))
        for _, id in ipairs(E[1]) do lo = min(lo, PY[id] - E[3]) end
      end
    end
    -- 高差太大（火山颈、断崖：Roblox 一个 MeshPart 最高 2048 格）就切成 2 × 2、4 × 4、8 × 8 份，每份各自量高差
    local split = 1
    if (hi - lo) > 1900 then
      for _, sp in ipairs({ 2, 4, 8 }) do
        split = sp
        local ok = true
        local w = n / sp
        for qx = 0, sp - 1 do
          for qz = 0, sp - 1 do
            local l2, h2 = 1e9, -1e9
            for k = floor(qz * w) + 1, min(NI, floor((qz + 1) * w) + 1) do
              for i = floor(qx * w) + 1, min(NI, floor((qx + 1) * w) + 1) do
                local y = PY[(k - 1) * NI + i]
                if y < l2 then l2 = y end
                if y > h2 then h2 = y end
              end
            end
            if h2 - l2 + 320 > 1950 then ok = false end
          end
        end
        if ok then break end
      end
    end
    local nearMat = s <= 128
    local groups, order = {}, {}
    local function grp(key, mat)
      local g = groups[key]
      if not g then
        g = { mat = mat, t = {} }
        groups[key] = g
        table.insert(order, key)
      end
      return g.t
    end
    local function keyOf(id, i, k)
      local m = nearMat and MATN[id] or "Sand"
      local q = 0
      if split > 1 then
        local w = n / split
        q = min(split - 1, floor((i - 1) / w)) + split * min(split - 1, floor((k - 1) / w))
      end
      return m .. "#" .. q, m
    end
    for k = 1, n do
      for i = 1, n do
        local a, b, c, d = (k - 1) * NI + i, k * NI + i, (k - 1) * NI + i + 1, k * NI + i + 1
        -- 朝上：(i, k) → (i, k+1) → (i+1, k)、(i+1, k) → (i, k+1) → (i+1, k+1)；材质取三个点里多数的
        local ma, mb, mc, md = MATN[a], MATN[b], MATN[c], MATN[d]
        local m1 = (ma == mb or ma == mc) and a or ((mb == mc) and b or a)
        local m2 = (mc == mb or mc == md) and c or ((mb == md) and b or c)
        local k1, mm1 = keyOf(m1, i, k)
        local t1 = grp(k1, mm1)
        t1[#t1 + 1] = a
        t1[#t1 + 1] = b
        t1[#t1 + 1] = c
        local k2, mm2 = keyOf(m2, i, k)
        local t2 = grp(k2, mm2)
        t2[#t2 + 1] = c
        t2[#t2 + 1] = b
        t2[#t2 + 1] = d
      end
    end
    -- 裙边的底下那排点：编号接在后面（负数编号 = 底下那个点，对应 -id）
    for _, E in ipairs(EDGES) do
      local ids, side, dep = E[1], E[2], E[3]
      for j = 1, #ids - 1 do
        local a, b = ids[j], ids[j + 1]
        local ii = (a - 1) % NI + 1
        local kk = (a - 1) // NI + 1
        local key, m = keyOf(a, ii, kk)
        local t = grp(key, m)
        local A2, B2 = -(a * 8 + 0), -(b * 8 + 0)
        if side == "N" or side == "E" then
          t[#t + 1] = a; t[#t + 1] = b; t[#t + 1] = A2
          t[#t + 1] = b; t[#t + 1] = B2; t[#t + 1] = A2
        else
          t[#t + 1] = a; t[#t + 1] = A2; t[#t + 1] = b
          t[#t + 1] = b; t[#t + 1] = A2; t[#t + 1] = B2
        end
      end
      E.dep = dep
    end
    -- 底下的点按哪条边的深度：一个角两条边都有，取深的
    local skirtDep = {}
    for _, E in ipairs(EDGES) do
      for _, id in ipairs(E[1]) do skirtDep[id] = max(skirtDep[id] or 0, E[3]) end
    end
    tick()
    -- 一组一份网格：可改的填好 → 复制成固定的 → MeshPart（同一时间只有一份可改的）
    local out = { parts = {}, ems = {}, lo = lo + 0, hi = hi, tris = 0 }
    for _, key in ipairs(order) do
      local g = groups[key]
      local tl = g.t
      if #tl > 0 then
        local em = newEm()
        local vid, nid, uid, cid = {}, {}, {}, {}
        local uidX, uidZ = {}, {}   -- 陡面的贴图坐标：按侧面投影（原来一律按 x、z 铺，陡的崖面上纹理拉成一道道竖条）
        local VX, VY, VZ = {}, {}, {}
        local lx, ly, lz, hx, hy, hz = 1e9, 1e9, 1e9, -1e9, -1e9, -1e9
        local uvs = nearMat and UVN or UVF
        local function vert(gid)
          local v = vid[gid]
          if v then return v end
          local id, down = gid, 0
          if gid < 0 then
            id = (-gid) // 8
            down = skirtDep[id] or 8
          end
          local px, py, pz = PX[id], PY[id] - down, PZ[id]
          if px < lx then lx = px end
          if py < ly then ly = py end
          if pz < lz then lz = pz end
          if px > hx then hx = px end
          if py > hy then hy = py end
          if pz > hz then hz = pz end
          v = em:AddVertex(V(px, py, pz))
          vid[gid] = v
          VX[gid], VY[gid], VZ[gid] = px, py, pz
          nid[gid] = em:AddNormal(V(NX[id], NY[id], NZ[id]))
          uid[gid] = em:AddUV(V2((px + cx) / uvs, (pz + cz) / uvs))
          local sh = (down > 0) and 0.9 or 1
          cid[gid] = em:AddColor(C3(colR[id] * sh, colG[id] * sh, colB[id] * sh), 1)
          return v
        end
        local function uvSide(gid, ax)
          local tbl = (ax == 1) and uidX or uidZ
          local u = tbl[gid]
          if u then return u end
          if ax == 1 then
            u = em:AddUV(V2((VZ[gid] + cz) / uvs, -VY[gid] / uvs))
          else
            u = em:AddUV(V2((VX[gid] + cx) / uvs, -VY[gid] / uvs))
          end
          tbl[gid] = u
          return u
        end
        for j = 1, #tl, 3 do
          local a, b, c = tl[j], tl[j + 1], tl[j + 2]
          local va, vb, vc = vert(a), vert(b), vert(c)
          local f = em:AddTriangle(va, vb, vc)
          em:SetFaceNormals(f, { nid[a], nid[b], nid[c] })
          -- 面朝哪：平的按 x、z 铺纹理，陡的按侧面（朝东西的按 z、y，朝南北的按 x、y）
          local e1x, e1y, e1z = VX[b] - VX[a], VY[b] - VY[a], VZ[b] - VZ[a]
          local e2x, e2y, e2z = VX[c] - VX[a], VY[c] - VY[a], VZ[c] - VZ[a]
          local fx, fy, fz = e1y * e2z - e1z * e2y, e1z * e2x - e1x * e2z, e1x * e2y - e1y * e2x
          local fl = sqrt(fx * fx + fy * fy + fz * fz)
          if nearMat and fl > 0 and abs(fy) / fl < 0.62 then
            local ax = (abs(fx) > abs(fz)) and 1 or 3
            em:SetFaceUVs(f, { uvSide(a, ax), uvSide(b, ax), uvSide(c, ax) })
          else
            em:SetFaceUVs(f, { uid[a], uid[b], uid[c] })
          end
          em:SetFaceColors(f, { cid[a], cid[b], cid[c] })
          if j % 1500 == 1 then tick() end
        end
        local mp, fem = finish(em)
        mp.Name = "Far_" .. g.mat
        mp.Anchored = true
        mp.CanCollide, mp.CanQuery, mp.CanTouch = false, false, false
        mp.CastShadow = s <= 16
        if nearMat then
          mp.Material = MATE[g.mat] or Enum.Material.Sand
          local c = COL[g.mat] or COL.Sand
          mp.Color = C3(c[1], c[2], c[3])
        else
          mp.Material = Enum.Material.Sand
          mp.Color = C3(1, 1, 1)
        end
        mp.CFrame = CF(cx + (lx + hx) / 2, (ly + hy) / 2, cz + (lz + hz) / 2)
        table.insert(out.parts, mp)
        table.insert(out.ems, fem)
        out.tris += #tl // 3
        tick()
      end
    end
    return out
  end

  ---------------------------------------------------------------- 块、四叉树
  local function tkey(ix, iz) return (ix + 1024) * 4096 + (iz + 1024) end
  local function isCore(ix, iz)
    if not CORE then return false end
    local x0, z0 = ix * TILE, iz * TILE
    return x0 >= CORE.x0 and x0 + TILE <= CORE.x1 and z0 >= CORE.z0 and z0 + TILE <= CORE.z1
  end
  local function freeMesh(m)
    if not m then return end
    for _, p in ipairs(m.parts) do p:Destroy() end
    for _, e in ipairs(m.ems) do pcall(function() e:Destroy() end) end
    if m.shown then
      st.nParts -= #m.parts
      st.nTris -= m.tris
      m.shown = false
    end
  end
  local function freeNode(nd)
    if nd.mesh then freeMesh(nd.mesh) nd.mesh = nil end
    if nd.kids then
      for _, c in ipairs(nd.kids) do freeNode(c) end
      nd.kids = nil
    end
  end
  local function show(m)
    for _, p in ipairs(m.parts) do p.Parent = folder end
    m.shown = true
    st.nParts += #m.parts
    st.nTris += m.tris
  end
  local function dropTile(T)
    if T.root then freeNode(T.root) T.root = nil end
  end
  -- 远处的色块：一块 2048 见方、顶面在这一片的平均高度、颜色是这一片材质的平均色，往下一直伸到外圈平地底下（高低不同的两块之间没有缝）
  st.nBlk = 0
  local function blockOf(T, on)
    if on and T.stats and not T.core then
      if not T.blk then
        local p = Instance.new("Part")
        p.Name = "FarBlock"
        p.Anchored = true
        p.CanCollide, p.CanQuery, p.CanTouch = false, false, false
        p.CastShadow = false
        p.Material = MATE[T.mat or "Sand"] or Enum.Material.Sand
        p.TopSurface, p.BottomSurface = Enum.SurfaceType.Smooth, Enum.SurfaceType.Smooth
        local top = T.mean or PLAIN
        local bot = min(PLAIN - 20, T.lo - 10)
        local hgt = math.clamp(top - bot, 4, 2040)
        p.Size = V(TILE - 0.02, hgt, TILE - 0.02)
        p.CFrame = CF(T.x0 + TILE / 2, top - hgt / 2, T.z0 + TILE / 2)
        p.Color = C3(T.cr or 0.9, T.cg or 0.75, T.cb or 0.45)
        p.Parent = folder
        T.blk = p
        st.nBlk += 1
      end
    elseif T.blk then
      T.blk:Destroy()
      T.blk = nil
      st.nBlk -= 1
    end
  end
  local function dropAll()
    for _, T in pairs(st.tiles) do
      dropTile(T)
      blockOf(T, false)
    end
    table.clear(st.tiles)
    table.clear(st.queue)
  end

  -- 格点间距：离镜头 d 格（已经按放大倍数折过）→ 8、16……512；cur：现在的（迟滞：过了线 15% 才换，来回晃不重算）
  local function sFor(d)
    local s = 8
    while s < 512 and d >= s * st.K do s *= 2 end
    return s
  end
  local function wantS(d, cur)
    local s = sFor(d)
    if cur and s ~= cur then
      if s > cur then
        if d < cur * st.K * 1.15 then s = cur end
      elseif d > cur * st.K * 0.5 * 0.85 then
        s = cur
      end
    end
    return s
  end

  local cam = workspace.CurrentCamera
  local P, LOOK, ZF, COSV = V(0, 300, 0), V(0, 0, -1), 1, -1
  local function dist(x0, z0, S, lo, hi)
    local x1, z1 = x0 + S, z0 + S
    local dx = max(x0 - P.X, 0, P.X - x1)
    local dz = max(z0 - P.Z, 0, P.Z - z1)
    local dy = max(lo - P.Y, 0, P.Y - hi)
    local d = sqrt(dx * dx + dy * dy + dz * dz)
    -- 在视野里的：按放大倍数折（瞄准镜、望远镜看远处要细）
    if ZF > 1.05 then
      local mx, my, mz = x0 + S / 2 - P.X, (lo + hi) / 2 - P.Y, z0 + S / 2 - P.Z
      local L = sqrt(mx * mx + my * my + mz * mz)
      if L > 1 then
        local c = (mx * LOOK.X + my * LOOK.Y + mz * LOOK.Z) / L
        local rad = S * 0.75 / L
        if c > COSV - rad then d /= ZF end
      end
    end
    return d
  end

  -- 一块该是什么样：叶子（格点 s）还是拆成四块
  local function want(nd, T)
    local lo, hi = nd.lo or T.lo, nd.hi or T.hi
    local d = dist(nd.x0, nd.z0, nd.S, lo, hi)
    local minS = nd.S // NQ
    local cur = nd.kids and (minS / 2) or nd.s
    local s = wantS(d, cur)
    if T.core then return "leaf", max(64, s), d end
    if s < minS and nd.S > 512 then return "split", s, d end
    return "leaf", max(s, minS), d
  end

  local function child(nd, q, s)
    local h = nd.S / 2
    return { x0 = nd.x0 + (q % 2) * h, z0 = nd.z0 + (q // 2) * h, S = h, s = s }
  end

  ---------------------------------------------------------------- 排活：每 0.25 秒看一遍，后台按先后一件件做
  local function addJob(list, job) list[#list + 1] = job end
  local function reconcile(T, nd, list)
    if nd.busy then return end
    local kind, s, d = want(nd, T)
    if nd.kids then
      if kind == "leaf" then
        addJob(list, { k = "merge", T = T, nd = nd, s = s, pri = d + 20000 })
      else
        for _, c in ipairs(nd.kids) do reconcile(T, c, list) end
      end
    else
      if kind == "split" then
        addJob(list, { k = "split", T = T, nd = nd, pri = d })
      elseif s ~= nd.s then
        addJob(list, { k = "relod", T = T, nd = nd, s = s, pri = (s < nd.s) and d or (d + 20000) })
      end
    end
  end

  local function plan()
    local list = {}
    local pY = P.Y
    local R0 = st.R0 + max(0, pY - PLAIN) * 0.8
    local cix, ciz = floor(P.X / TILE), floor(P.Z / TILE)
    local reach = math.ceil(RFAR / TILE) + 1
    local busyCore = st.coreOn
    local hole = false
    for ix = cix - reach, cix + reach do
      for iz = ciz - reach, ciz + reach do
        local x0, z0 = ix * TILE, iz * TILE
        if abs(x0 + TILE / 2) <= HMAX and abs(z0 + TILE / 2) <= HMAX then
          local dx = max(x0 - P.X, 0, P.X - (x0 + TILE))
          local dz = max(z0 - P.Z, 0, P.Z - (z0 + TILE))
          local d2 = sqrt(dx * dx + dz * dz)
          local key = tkey(ix, iz)
          local T = st.tiles[key]
          if d2 > RFAR + 4096 then
            if T and T.blk then blockOf(T, false) end
          else
            local core = isCore(ix, iz)
            if core and not busyCore then
              if T and T.root and not T.busy then dropTile(T) end
            elseif not T or not T.stats then
              if d2 < RFAR then
                if not T then
                  T = { ix = ix, iz = iz, x0 = x0, z0 = z0, lo = PLAIN, hi = PLAIN + 100, core = core, stats = false }
                  st.tiles[key] = T
                end
                if not T.busy then addJob(list, { k = "stats", T = T, pri = (d2 < RMAX) and (d2 * 0.5) or (d2 + 40000) }) end
              end
            else
              local R = min(RMAX, R0 + 14 * max(0, T.hi - PLAIN - 40))
              local nearCore = core and d2 < 1600   -- 坦克战场的替身：离得近的不画（体素已经在了或者马上就写）
              if T.root then
                if (d2 > R + 3000 or nearCore) and not T.busy then
                  dropTile(T)
                elseif not T.busy then
                  reconcile(T, T.root, list)
                end
              elseif d2 < R and not nearCore and not T.busy then
                local s = max(32, sFor(dist(x0, z0, TILE, T.lo, T.hi)))
                if core then s = max(64, s) end
                addJob(list, { k = "create", T = T, s = s, pri = d2 - 1e6 })
                if d2 < 16384 then hole = true end
              end
              -- 没有网格的块（远处的、网格还没算好的）摆色块；有了网格就收掉
              blockOf(T, (not T.root) and d2 < RFAR)
            end
          end
        end
      end
    end
    table.sort(list, function(a, b) return a.pri < b.pri end)
    st.queue = list
    local pk = math.clamp(G.perfK or 1, 0.5, 1.3)
    st.budget = (hole and 0.010 or 0.004) * pk
  end

  ---------------------------------------------------------------- 做一件
  local function tileStats(T)
    local lo, hi = 1e9, -1e9
    local r, g, b, nc = 0, 0, 0, 0
    local sumH, mcount = 0, {}
    for i = 0, 8 do
      for k = 0, 8 do
        local x, z = T.x0 + i * 256, T.z0 + k * 256
        local h, kind, ex, cr, rk, reg, rh, aux = HT.sample(x, z, 512)
        if h < lo then lo = h end
        if h > hi then hi = h end
        sumH += h
        if i % 2 == 0 and k % 2 == 0 then
          local nm = HT.material(x, z, h, 0, kind, ex, cr, rk, reg, rh, aux)
          local c = COL[nm] or COL.Sand
          r, g, b, nc = r + c[1], g + c[2], b + c[3], nc + 1
          mcount[nm] = (mcount[nm] or 0) + 1
        end
      end
    end
    T.lo, T.hi = lo - 20, hi + 60   -- 九点量不到的尖顶：留点余量
    T.mean = sumH / 81
    T.cr, T.cg, T.cb = r / nc, g / nc, b / nc
    local best, bn = "Sand", -1
    for nm, c in pairs(mcount) do if c > bn then best, bn = nm, c end end
    T.mat = best
    T.stats = true
  end
  local function runJob(job)
    local T = job.T
    local gen = st.gen
    T.busy = true
    local ok, err = pcall(function()
      if job.k == "stats" then
        tileStats(T)
        return
      end
      local sink = T.core and 6 or nil
      local function mk(x0, z0, S, s)
        local sk = sink
        if sk then sk = 6 + max(0, (dist(x0, z0, S, T.lo, T.hi)) / 250) end
        return buildMesh(x0, z0, S, s, sk)
      end
      if job.k == "create" then
        local nd = { x0 = T.x0, z0 = T.z0, S = TILE, s = job.s }
        nd.mesh = mk(nd.x0, nd.z0, TILE, job.s)
        if gen ~= st.gen or st.tiles[tkey(T.ix, T.iz)] ~= T then freeMesh(nd.mesh) return end
        nd.lo, nd.hi = nd.mesh.lo, nd.mesh.hi
        show(nd.mesh)
        T.root = nd
        blockOf(T, false)
      elseif job.k == "relod" then
        local nd = job.nd
        local m = mk(nd.x0, nd.z0, nd.S, job.s)
        if gen ~= st.gen or not T.root then freeMesh(m) return end
        show(m)
        if nd.mesh then freeMesh(nd.mesh) end
        nd.mesh, nd.s, nd.lo, nd.hi = m, job.s, m.lo, m.hi
      elseif job.k == "split" then
        local nd = job.nd
        local kids = {}
        for q = 0, 3 do
          local c = child(nd, q, nil)
          local kind, s = want(c, T)
          c.s = max(s, c.S // NQ)
          c.mesh = mk(c.x0, c.z0, c.S, c.s)
          c.lo, c.hi = c.mesh.lo, c.mesh.hi
          kids[q + 1] = c
        end
        if gen ~= st.gen or not T.root then
          for _, c in ipairs(kids) do freeMesh(c.mesh) end
          return
        end
        for _, c in ipairs(kids) do show(c.mesh) end
        if nd.mesh then freeMesh(nd.mesh) nd.mesh = nil end
        nd.kids = kids
        nd.s = nil
      elseif job.k == "merge" then
        local nd = job.nd
        local m = mk(nd.x0, nd.z0, nd.S, job.s)
        if gen ~= st.gen or not T.root then freeMesh(m) return end
        show(m)
        for _, c in ipairs(nd.kids or {}) do freeNode(c) end
        nd.kids = nil
        nd.mesh, nd.s, nd.lo, nd.hi = m, job.s, m.lo, m.hi
      end
    end)
    T.busy = false
    if ok then
      st.built += 1
      st.ok = true
      return
    end
    st.fails += 1
    local msg = tostring(err)
    if msg:find("budget", 1, true) or msg:find("memory", 1, true) then
      -- 内存预算到顶：格点放稀、半径收小（已经生成的照旧摆着，慢慢按新的标准换）
      st.budgetHit += 1
      st.K = max(24, st.K * 0.75)
      st.R0 = max(12288, st.R0 * 0.85)
      RMAX = max(24576, RMAX * 0.85)
      RFAR = max(RMAX + 8192, RFAR * 0.9)
      say("内存预算不够（" .. msg .. "），格点放稀、画近一点")
    elseif st.fails >= 6 and not st.ok then
      st.ok = false
      say("EditableMesh 用不了（" .. msg .. "）——上线的游戏要在 Game Settings → Security 打开「Allow Mesh / Image APIs」；远处只剩平地")
    end
  end

  ---------------------------------------------------------------- 主循环
  local function camNow()
    local c = workspace.CurrentCamera or cam
    local cf = c.CFrame
    local p = cf.Position
    local zn = Map.Zones and Map.Zones.of(p.X, p.Z) or "battle"
    if zn ~= "battle" then
      -- 大厅、训练场：网格收起来；照战场中间（两边基地之间）先算着，出生时周围已经有了
      return V(0, 400, 0), V(0, -0.3, -1).Unit, 1, false
    end
    local fov = c.FieldOfView or 70
    return p, cf.LookVector, math.clamp(70 / fov, 1, 3), true
  end

  local running = false
  local function start()
    st.gen += 1
    dropAll()
    if folder then folder:Destroy() folder = nil end
    HT = Map.HT
    if not HT or workspace:GetAttribute("FarMeshOff") then return end
    PLAIN, CORE = Map.PLAIN or 12, HT.CORE
    for name, c in pairs(HT.COLORS) do
      COL[name] = { c[1] / 255, c[2] / 255, c[3] / 255 }
      local okM, m = pcall(function() return Enum.Material[name] end)
      MATE[name] = okM and m or Enum.Material.Sand
    end
    -- 砾石平原：零件的 Cobblestone 纹理是一块块铺路的大卵石（贴着地看像石板路），换成零件的 Pebble（一地小圆石子）
    pcall(function() MATE.Cobblestone = Enum.Material.Pebble end)
    folder = Instance.new("Folder")
    folder.Name = "HoggarFar"
    folder.Parent = workspace
    if running then return end
    running = true
    -- 后台：三个协程从排好的活里一件件拿（同一块地同时只有一个在改）
    st.busyN = 0
    for _ = 1, NW do
      task.spawn(function()
        while running do
          local job = table.remove(st.queue, 1)
          if job and HT and st.ok ~= false and not job.T.busy then
            cur = { t = now() }
            st.busyN += 1
            runJob(job)
            st.busyN -= 1
          else
            task.wait(0.1)
          end
        end
      end)
    end
  end

  RunService.Heartbeat:Connect(function()
    if not running or not HT or not folder then return end
    local t = now()
    if t - st.lastPlan < 0.25 then return end
    st.lastPlan = t
    local p, look, zf, inBattle = camNow()
    P, LOOK, ZF = p, look, zf
    local fov = (workspace.CurrentCamera and workspace.CurrentCamera.FieldOfView) or 70
    COSV = math.cos(math.rad(math.min(fov * 0.9, 80)))
    st.coreOn = workspace:GetAttribute("TerrainBusy") == true
    if inBattle == st.hidden then
      st.hidden = not inBattle
      folder.Parent = inBattle and workspace or nil
    end
    plan()
  end)

  G.onMap(function() start() end)
  start()
  -- 测试、性能面板看
  G.hoggarFarStats = function()
    local nT, nNodes = 0, 0
    local function cnt(nd)
      if nd.mesh then nNodes += 1 end
      for _, c in ipairs(nd.kids or {}) do cnt(c) end
    end
    for _, T in pairs(st.tiles) do
      if T.root then
        nT += 1
        cnt(T.root)
      end
    end
    return { tiles = nT, nodes = nNodes, parts = st.nParts, tris = st.nTris, queue = #st.queue + (st.busyN or 0), built = st.built, fails = st.fails,
      budgetHit = st.budgetHit, K = st.K, R0 = st.R0, ok = st.ok, blocks = st.nBlk }
  end
  G.hoggarFarPlan = function() plan() return st.queue end
end

return HoggarFar

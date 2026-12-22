--!native
--!optimize 2
-- 全面大战场（客户端）——阿哈加尔地上的碎石（只在本机画、跟着镜头）
--   12-01 盲评（拿战雷截图当标准）：「参考图沙地上撒着成千上万颗深色的小石子，疏密一片片不一样——这才看得出尺度；我们的近处一片光溜溜」
--   · 镜头周围 160 格里按 7 格的格子撒：每格有没有、几颗、多大、朝哪按格子号查随机数（同一个地方每次都一样，来回飞不会变）
--   · 疏密按地面：砾石平原、火山高原最密，石头城附近（落下来的碎块）密，开阔的沙地稀，沙海里几乎没有；路、基地、盐沼、菜园里没有
--   · 大多是深褐发黑的（太阳晒黑的沙漆），一成多是砂岩色的；方块、楔形、角锥混着摆，半埋在沙里
--   · 镜头离地超过 400 格、在大厅 / 训练场时收起来；不碰撞、不挡射线，桌面只给较大的碎石投影
--   12-01 晚 用户「碎石子可以做流体优化」——照流式加载那一套做（同一天另一个对话给房子、本机摆的石头做了「平滑的 streaming」）：
--   · 镜头走一两格只补走进圈的那几条、收走出圈的那几条（原来每过一格把三千来格整个重扫一遍、重排队）；一下子换了地方才整圈重扫
--   · 新摆出来的那一格淡入（Client/Stream.lua 的 G.fadeIn），不一颗颗蹦出来；进场时身边那一圈一次摆满，不淡
--   · 石子落在真画出来的地面上：体素那一块里按射线打地形（坑、车辙、炸塌的地方都贴着，原来按地形函数，体素四格一格、坡上会悬空或埋掉），
--     外面按远处地形画出来的那一层
--   · 交战区外是沙海（12-01 晚「交战区外都弄成这种崎岖的沙地」）：不撒，一格只看一眼在不在交战区里（不再取地形、材质）
--   · 机器跟不上（自动画质 G.perfK 低）：半径缩到六成（160 → 96 格），每帧给的时间也少
local Pebbles = {}

function Pebbles.init(G)
  local Map = G.Map
  local RunService = game:GetService("RunService")
  local V, CF, RGB = Vector3.new, CFrame.new, Color3.fromRGB
  local floor, sqrt = math.floor, math.sqrt
  local now = os.clock

  local CELL, RAD, POOL = 7, 160, 2600
  local rad = RAD          -- 现在的半径（格；按 G.perfK 缩）
  local fadeOn = false     -- 头一遍（身边那一圈一次摆满）不淡，之后新摆出来的淡入
  local nFull, nInc, nFaded, nOut = 0, 0, 0, 0   -- 整圈重扫几次、只补边上几次、淡入了几颗、交战区外跳过几格（测试、性能面板看）
  local PARK = CF(0, -60000, 0)
  local folder = nil
  local pool, free = {}, {}
  local cells = {}       -- [键] = { 零件… }（空格子 = false）
  local nCells, nShown = 0, 0
  local on = false
  local MAT = Enum.Material

  -- 格子号 → 0～1 的随机数（不用 math.random：同一个格子每次都一样）
  local function rnd(i, k, s)
    local n = math.sin(i * 12.9898 + k * 78.233 + s * 37.719) * 43758.5453
    return n - floor(n)
  end
  local function key(i, k) return (i + 65536) * 131072 + (k + 65536) end

  local SHAPES = { "Part", "WedgePart", "CornerWedgePart" }
  local DARK = { RGB(62, 48, 38), RGB(74, 58, 44), RGB(54, 44, 38), RGB(86, 66, 48), RGB(66, 56, 50) }
  local LIGHT = { RGB(176, 132, 90), RGB(160, 118, 80) }
  local function newPart(kind)
    local p = Instance.new(kind)
    p.Anchored = true
    p.CanCollide, p.CanQuery, p.CanTouch = false, false, false
    p.CastShadow = false
    p.Locked = true
    p.TopSurface, p.BottomSurface = Enum.SurfaceType.Smooth, Enum.SurfaceType.Smooth
    p.CFrame = PARK
    p.Parent = folder
    return p
  end
  local function take(kind)
    local list = free[kind]
    local p = list and table.remove(list)
    if p then return p end
    if #pool >= POOL then return nil end
    p = newPart(kind)
    table.insert(pool, p)
    return p
  end
  local moveL, moveCF = {}, {}
  local function park(p)
    moveL[#moveL + 1] = p
    moveCF[#moveCF + 1] = PARK
    local kind = p.ClassName
    free[kind] = free[kind] or {}
    table.insert(free[kind], p)
  end
  local function flush()
    if #moveL > 0 then
      workspace:BulkMoveTo(moveL, moveCF, Enum.BulkMoveMode.FireCFrameChanged)
      table.clear(moveL)
      table.clear(moveCF)
    end
  end

  -- 这一点有多密（每格有一颗的机会）
  local function density(x, z, m)
    local HT = Map.HT
    if m == MAT.Cobblestone then return 0.95 end
    if m == MAT.Slate or m == MAT.Basalt then return 0.6 end
    if m == MAT.Sandstone or m == MAT.Rock then return 0.14 end
    if m == MAT.Sand then
      -- 纯沙丘地图没有砾石分区。沿主风向拉长噪声，形成疏密不同的砾石带，平均密度仍在 7% 左右。
      if Map.NAME == "hoggar" and HT and not HT.cluster then
        local patch = math.noise((x - z * 0.55) / 115, (z + x * 0.55) / 38, 0.43)
        return math.clamp(0.07 + patch * 0.15, 0.012, 0.19)
      end
      local c = (HT and HT.cluster) and HT.cluster(x, z) or 0
      local erg = (HT and HT.ergMask) and HT.ergMask(x, z) or 0
      return (0.07 + 0.55 * c ^ 1.2) * (1 - 0.92 * erg)
    end
    if m == MAT.Ground then return 0.03 end
    return 0
  end

  -- 地面多高：体素那一块里按射线打真地形（打不着——还没写到、没流进来——按地形函数）；外面按远处地形画出来的那一层
  --   （HoggarFar 的 G.farGround：楔形拼的三角形，和地形函数差一点）——石子不会悬空、埋掉
  local rayP = RaycastParams.new()
  rayP.FilterType = Enum.RaycastFilterType.Include
  rayP.FilterDescendantsInstances = { workspace.Terrain }
  local function inCore(x, z)
    local C = Map.HT and Map.HT.CORE
    return C ~= nil and x > C.x0 and x < C.x1 and z > C.z0 and z < C.z1
  end
  local function gh(x, z, hint)
    if inCore(x, z) then
      local y0 = (hint or Map.height(x, z)) + 40
      local r = workspace:Raycast(V(x, y0, z), V(0, -120, 0), rayP)
      if r then return r.Position.Y end
      return Map.height(x, z)
    end
    local f = G.farGround and G.farGround(x, z)
    return f or Map.height(x, z)
  end
  -- 交战区外（沙海）：不撒。阿哈加尔第三版（整张图纯沙丘）：原来交战区（±Map.ZONE）外一刀切不撒；
  --   12-06（交战区 8 × 8 公里、边上没有墙）：照仙人掌、枯树的疏密（Map.edgeW）越过界线慢慢变稀，到界外 2400 格（Map.TEXT）没有——
  --   开到边上看出去，地上的碎石不是在一条直线上断掉。第二版的地形有 HT.outK（交战区里 0 ～ 墙外 1 的过渡）就按它
  local function outside(x, z)
    local HT = Map.HT
    if HT ~= nil and HT.outK ~= nil then return HT.outK(x, z) > 0.6 end
    local Z = Map.ZONE or (HT and HT.ZONE)
    if Z == nil then return false end
    if Map.edgeW then
      local ax, az = math.abs(x), math.abs(z)
      if ax < Z - 700 and az < Z - 700 then return false end
      local w = Map.edgeW(x, z, Z - 600, Map.TEXT or (Z + 2400))
      return w <= 0 or rnd(math.floor(x / 37), math.floor(z / 37), 7) > w
    end
    return math.abs(x) > Z + 64 or math.abs(z) > Z + 64
  end
  local function fill(i, k, fade)
    local list = false
    local x0, z0 = i * CELL, k * CELL
    local cx, cz = x0 + CELL * (0.15 + 0.7 * rnd(i, k, 3)), z0 + CELL * (0.15 + 0.7 * rnd(i, k, 4))
    local out = outside(cx, cz)
    if out then nOut += 1 end
    -- 阿哈加尔全是沙地，先挑出有石子的格子再查高度，空格子不打射线。
    local sandOnly = Map.NAME == "hoggar" and Map.HT and Map.HT.DUNE ~= nil
    local h = (not out and not sandOnly) and gh(cx, cz) or nil
    local m = (not out) and (sandOnly and MAT.Sand or Map.material(cx, cz, h, 0)) or nil
    local d = m and density(cx, cz, m) or 0
    if d > 0.005 then
      for q = 0, 2 do
        if rnd(i, k, 10 + q) < d * (1 / (1 + q * 1.4)) then
          -- 第一颗也在自己的坐标取高。其他两颗靠在它周围，坡上分别贴地。
          local x = (q == 0) and cx or (cx + (rnd(i, k, 20 + q) - 0.5) * 5.2)
          local z = (q == 0) and cz or (cz + (rnd(i, k, 30 + q) - 0.5) * 5.2)
          local y = (q == 0 and h) or gh(x, z, h)
          local u = rnd(i, k, 40 + q)
          local s = 0.45 + 1.7 * u ^ 2.2
          if m ~= MAT.Sand and rnd(i, k, 45 + q) < 0.12 then s *= 1.8 end
          local kind = SHAPES[1 + floor(rnd(i, k, 50 + q) * 3) % 3]
          local p = take(kind)
          if not p then break end
          local sx, sy, sz = s * (0.8 + 0.5 * rnd(i, k, 60 + q)), s * (0.42 + 0.35 * rnd(i, k, 70 + q)), s * (0.8 + 0.5 * rnd(i, k, 80 + q))
          p.Size = V(sx, sy, sz)
          p.CastShadow = not G.mobile and s >= 1.55
          local light = rnd(i, k, 90 + q) < 0.14
          local pal = light and LIGHT or DARK
          p.Color = pal[1 + floor(rnd(i, k, 95 + q) * #pal) % #pal]
          p.Material = light and MAT.Sandstone or MAT.Slate
          local cf = CF(x, y - sy * 0.18, z) * CFrame.Angles((rnd(i, k, 100 + q) - 0.5) * 0.5, rnd(i, k, 110 + q) * 6.283, (rnd(i, k, 120 + q) - 0.5) * 0.5)
          moveL[#moveL + 1] = p
          moveCF[#moveCF + 1] = cf
          list = list or {}
          table.insert(list, p)
        end
      end
    end
    cells[key(i, k)] = list
    nCells += 1
    if list then
      nShown += #list
      if fade and G.fadeIn then
        G.fadeIn(list)
        nFaded += #list
      end
    end
  end
  local function release(kk)
    local list = cells[kk]
    if list then
      for _, p in ipairs(list) do park(p) end
      nShown -= #list
    end
    cells[kk] = nil
    nCells -= 1
  end
  local function clearAll()
    for kk in pairs(cells) do release(kk) end
    flush()
  end

  -- 一行（格子号 k）落在圆（中心 c0i、c0k，半径平方 r2）里的 i 区间（不在：nil）
  local function rowSpan(k, c0i, c0k, r2)
    local dk = k - c0k
    local s = r2 - dk * dk
    if s < 0 then return nil end
    local w = floor(sqrt(s))
    return c0i - w, c0i + w
  end
  local lastScan, ci0, ck0, R0 = 0, nil, nil, nil
  local queue = {}   -- { i, k, 淡不淡 }：从尾巴上拿（近的在后面）
  local function sortQueue(ci, ck)
    for _, c in ipairs(queue) do c[4] = (c[1] - ci) ^ 2 + (c[2] - ck) ^ 2 end
    table.sort(queue, function(a, b) return a[4] > b[4] end)
  end
  local function scan(p)
    local ci, ck = floor(p.X / CELL), floor(p.Z / CELL)
    local R = math.ceil(rad / CELL)
    if ci == ci0 and ck == ck0 and R == R0 then return end
    local R2, RK2 = (R + 0.5) ^ 2, (R + 2.5) ^ 2   -- 摆的圈、收的圈（多留两格：在边上来回晃不反复收了又摆）
    if ci0 and R == R0 and math.abs(ci - ci0) <= 2 and math.abs(ck - ck0) <= 2 then
      -- 走了一两格：只看两个圆不重合的那几条
      nInc += 1
      local RK = R + 3
      -- 一行里 [a, b] 去掉 [c, d] 剩下的（最多两段）逐个格子交给 f
      local function minus(a, b, c, d, k, f)
        if not c then
          for i = a, b do f(i, k) end
          return
        end
        for i = a, math.min(b, c - 1) do f(i, k) end
        for i = math.max(a, d + 1), b do f(i, k) end
      end
      local function drop(i, k)
        local kk = key(i, k)
        if cells[kk] ~= nil then release(kk) end
      end
      local function add(i, k)
        if cells[key(i, k)] == nil then queue[#queue + 1] = { i, k, fadeOn, 0 } end
      end
      for k = ck0 - RK, ck0 + RK do   -- 收：旧的收圈里、新的收圈外
        local a0, b0 = rowSpan(k, ci0, ck0, RK2)
        if a0 then
          local a1, b1 = rowSpan(k, ci, ck, RK2)
          minus(a0, b0, a1, b1, k, drop)
        end
      end
      for k = ck - R - 1, ck + R + 1 do   -- 摆：新的摆圈里、旧的摆圈外（旧圈里没摆完的还在队里）
        local a1, b1 = rowSpan(k, ci, ck, R2)
        if a1 then
          local a0, b0 = rowSpan(k, ci0, ck0, R2)
          minus(a1, b1, a0, b0, k, add)
        end
      end
    else
      -- 一下子换了地方、半径变了：整圈重扫
      nFull += 1
      for kk, _ in pairs(cells) do
        local i = kk // 131072 - 65536
        local k = kk % 131072 - 65536
        if (i - ci) ^ 2 + (k - ck) ^ 2 > RK2 then release(kk) end
      end
      table.clear(queue)
      for di = -R, R do
        for dk = -R, R do
          if di * di + dk * dk <= R2 and cells[key(ci + di, ck + dk)] == nil then
            queue[#queue + 1] = { ci + di, ck + dk, fadeOn, 0 }
          end
        end
      end
    end
    ci0, ck0, R0 = ci, ck, R
    sortQueue(ci, ck)
  end

  local function start()
    clearAll()
    table.clear(queue)
    ci0, ck0, R0 = nil, nil, nil
    fadeOn = false
    on = (Map.HT ~= nil) and not Map.NO_PEBBLES and not workspace:GetAttribute("FarMeshOff")   -- 赤桥雪谷不撒（石头都在散布表里）
    if on and not folder then
      folder = Instance.new("Folder")
      folder.Name = "Pebbles"
      folder.Parent = workspace
    end
    if folder then folder.Parent = on and workspace or nil end
  end

  -- 计时、出错都走 G.perfWrap（init.client.lua）：性能面板上有「pebbles」这一行，出了错红条上写明是这里、别的回调照常
  --   （原来直接连：12-02 凌晨用户截图的红字「DuneTile:80 …」就可能是这里——镜头的位置有一帧不是正常的数，取地形高度报错，没人接）
  RunService.Heartbeat:Connect((G.perfWrap or function(_, f) return f end)("pebbles", function()
    if not on or not folder then return end
    local cam = workspace.CurrentCamera
    if not cam then return end
    local p = cam.CFrame.Position
    local psum = p.X + p.Y + p.Z
    if psum - psum ~= 0 then return end   -- 镜头的位置不是正常的数（NaN、无穷大）：这一帧不动
    local zn = Map.Zones and Map.Zones.of(p.X, p.Z) or "battle"
    local t = now()
    if t - lastScan > 0.2 then
      lastScan = t
      local g = (zn == "battle") and Map.height(p.X, p.Z) or nil
      local want = g ~= nil and (p.Y - g) < 400
      if (folder.Parent ~= nil) ~= want then folder.Parent = want and workspace or nil end
      if not want then return end
      -- 机器跟不上：半径按自动画质缩（六成到原样，按一成一档，免得来回整圈重扫）
      local k = math.floor(math.clamp(G.perfK or 1, 0.6, 1) * 10 + 0.5) / 10
      rad = RAD * k
      scan(p)
    end
    if folder.Parent == nil then return end
    -- 每帧最多 1.5 毫秒（画质低的时候少一点）
    local budget = 0.0015 * math.clamp(G.perfK or 1, 0.5, 1.2)
    if G.preload then budget = 0.006 end   -- 进图前先加载（盖着加载画面，TestLoad.lua）：这几秒只管快摆完
    local t0 = now()
    local R2 = ((R0 or 0) + 0.5) ^ 2
    while #queue > 0 and now() - t0 < budget do
      local c = table.remove(queue)
      -- 排着的时候镜头已经走开了（不在圈里了）：不摆
      if cells[key(c[1], c[2])] == nil and ci0 and (c[1] - ci0) ^ 2 + (c[2] - ck0) ^ 2 <= R2 then fill(c[1], c[2], c[3]) end
    end
    if #queue == 0 then fadeOn = true end   -- 身边那一圈摆满了：之后新摆的淡入
    flush()
  end))

  G.onMap(function() start() end)
  start()
  G.pebbleStats = function()
    return { cells = nCells, shown = nShown, pool = #pool, queue = #queue, full = nFull, inc = nInc, faded = nFaded, out = nOut, rad = rad }
  end
end

return Pebbles

--!native
--!optimize 2
-- 全面大战场（客户端）——阿哈加尔地上的碎石（只在本机画、跟着镜头）
--   12-01 盲评（拿战雷截图当标准）：「参考图沙地上撒着成千上万颗深色的小石子，疏密一片片不一样——这才看得出尺度；我们的近处一片光溜溜」
--   12-27 重做（用户 12-19 的真机截图：石头是一片片平贴在沙上的黑薄片、一百六十格里只有一两百颗）——分两层：
--   · 石头：镜头周围 160 格，一处一颗大的带几颗小的，歪着半埋在沙里，高和宽差不多；沙岩的褐色为主、发黑的（沙漆）只有一成多
--   · 细石：镜头周围 56 格，巴掌大的一颗颗（只有贴着地看才摆），沿着风吹出来的一条条带子
--   · 疏密按地形：风把沙吹走、石头留在沙丘之间的洼地里——低的地方密，丘顶、陡坡上几乎没有（28 格一块查一次坡度和高低）
--   · 每格有没有、几颗、多大、朝哪按格子号查随机数（同一个地方每次都一样，来回飞不会变）；路、基地、盐沼、菜园里没有
--   · 镜头离地超过 400 格、在大厅 / 训练场时收起来；不碰撞、不挡射线，只给较大的投影
--   12-28（用户「导入模型他整体画质观感也不够好 和3a差距很大」）：导入过 models/rocks/rocks.glb 的，大一点的那些（零点八格以上）换成真石头的网格——
--     「圆石头」「大块的石头」自带的最远那一档（一百来个三角形）缩小了摆，表面用官方的砂岩（Surf.lua）；小的照旧零件。没导入照旧全用零件
--   12-01 晚 用户「碎石子可以做流体优化」——照流式加载那一套做（同一天另一个对话给房子、本机摆的石头做了「平滑的 streaming」）：
--   · 镜头走一两格只补走进圈的那几条、收走出圈的那几条（原来每过一格把三千来格整个重扫一遍、重排队）；一下子换了地方才整圈重扫
--   · 新摆出来的那一格淡入（Client/Stream.lua 的 G.fadeIn），不一颗颗蹦出来；进场时身边那一圈一次摆满，不淡
--   · 石子落在真画出来的地面上：体素那一块里按射线打地形（坑、车辙、炸塌的地方都贴着，原来按地形函数，体素四格一格、坡上会悬空或埋掉），
--     外面按远处地形画出来的那一层
--   · 交战区外是沙海（12-01 晚「交战区外都弄成这种崎岖的沙地」）：不撒，一格只看一眼在不在交战区里（不再取地形、材质）
--   · 机器跟不上（自动画质 G.perfK 低）：半径缩到六成，每帧给的时间也少
local Pebbles = {}

function Pebbles.init(G)
  local Map = G.Map
  local RunService = game:GetService("RunService")
  local V, CF, RGB = Vector3.new, CFrame.new, Color3.fromRGB
  local floor, sqrt = math.floor, math.sqrt
  local now = os.clock

  local POOL = 2600
  local PARK = CF(0, -60000, 0)
  local folder = nil
  local pool, free = {}, {}
  local on = false
  local MAT = Enum.Material

  -- 格子号 → 0～1 的随机数（不用 math.random：同一个格子每次都一样）
  local function rnd(i, k, s)
    local n = math.sin(i * 12.9898 + k * 78.233 + s * 37.719) * 43758.5453
    return n - floor(n)
  end
  local function key(i, k) return (i + 65536) * 131072 + (k + 65536) end

  -- 颜色、材质：多数和沙子一个色相、暗两三档的沙岩；一成多是晒黑的（沙漆）
  --   12-28：跟着沙色一起压暗一档
  local TONE = { RGB(138, 109, 80), RGB(125, 99, 74), RGB(148, 119, 88), RGB(114, 91, 70), RGB(132, 106, 81), RGB(104, 85, 67) }
  local VARN = { RGB(80, 67, 57), RGB(90, 74, 61), RGB(73, 63, 55) }
  -- 真石头的网格（Imports.lua 收进 ReplicatedStorage.Imported.Rocks）：陆续传到，没齐之前先用零件
  local RS = game:GetService("ReplicatedStorage")
  local Surf = require(script.Parent:WaitForChild("Surf"))
  local MESH = { { "rkround", "round" }, { "rkboulder", "boulder" } }
  local meshes, meshTry = nil, -1e9
  local function meshSet()
    if meshes then return meshes end
    if now() - meshTry < 3 then return nil end
    meshTry = now()
    local okM, RM = pcall(function() return require(RS:FindFirstChild("RockMeta")) end)
    local f = RS:FindFirstChild("Imported")
    f = f and f:FindFirstChild("Rocks")
    if not okM or not f then return nil end
    local out = {}
    for _, m in ipairs(MESH) do
      local kf = f:FindFirstChild(m[1])
      local p = kf and kf:FindFirstChild("P_" .. m[1] .. "__L")
      local L = RM[m[2]] and RM[m[2]].lods.L
      if p and L and p:IsA("BasePart") then
        local s0 = V(L.s[1], L.s[2], L.s[3])
        out[#out + 1] = { part = p, size = s0 / math.max(s0.X, s0.Y, s0.Z) }
      end
    end
    if #out == 0 then return nil end
    Surf.warm("sandstone")
    meshes = out
    return out
  end
  local kindOf = setmetatable({}, { __mode = "k" })
  local function newPart(kind)
    local p
    if type(kind) == "number" then
      p = meshes[kind].part:Clone()
      p.Name = "Stone"
      p.Material = MAT.Sandstone
    else p = Instance.new(kind) end
    kindOf[p] = kind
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
    local kind = kindOf[p] or p.ClassName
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

  -- 28 格一块：这块地有多陡、比四周低多少 → 疏密乘几（洼地 1.9 倍，丘顶一成，坡度过半格没有）。存着，走开很远才清
  local BLOCK = 28
  local blk, nBlk = {}, 0
  local function lay(x, z)
    local i, k = floor(x / BLOCK), floor(z / BLOCK)
    local kk = key(i, k)
    local v = blk[kk]
    if v then return v end
    if nBlk > 4000 then table.clear(blk) nBlk = 0 end
    local cx, cz = (i + 0.5) * BLOCK, (k + 0.5) * BLOCK
    local h = Map.height(cx, cz)
    local a, b = Map.height(cx - BLOCK, cz), Map.height(cx + BLOCK, cz)
    local c, d = Map.height(cx, cz - BLOCK), Map.height(cx, cz + BLOCK)
    local sl = sqrt((b - a) ^ 2 + (d - c) ^ 2) / (2 * BLOCK)
    local low = math.clamp(((a + b + c + d) / 4 - h) / 2.2, -1, 1)
    v = (1 + 0.9 * low) * math.clamp(1.35 - sl * 2.7, 0, 1)
    blk[kk] = v
    nBlk += 1
    return v
  end
  -- 纯沙丘地图的疏密：沿主风向拉长的一条条，带子里密、带子外稀，再乘上地形那一项
  local function band(x, z, w)
    local n = math.noise((x - z * 0.55) / 115, (z + x * 0.55) / 38, 0.43)
    return math.clamp(0.42 + n * 1.25, 0.04, 1) * w
  end

  -- 这一点有多密（每格有一处的机会）
  local function density(x, z, m)
    local HT = Map.HT
    if m == MAT.Cobblestone then return 0.95 end
    if m == MAT.Slate or m == MAT.Basalt then return 0.6 end
    if m == MAT.Sandstone or m == MAT.Rock then return 0.14 end
    if m == MAT.Sand then
      if Map.NAME == "hoggar" and HT and not HT.cluster then
        local w = band(x, z, 0.26)
        if w < 0.03 then return 0 end   -- 带子外面：不用再查坡度
        return math.min(w * lay(x, z), 0.42)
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
    if G.groundSkin and Map.skinTop then return (Map.skinTop(x, z)) end   -- 平滑沙丘盖着体素（DuneTiles.lua 现场烤的）：石子摆在网格面上，不用打射线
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

  local nFull, nInc, nFaded, nOut = 0, 0, 0, 0   -- 整圈重扫几次、只补边上几次、淡入了几颗、交战区外跳过几格（测试、性能面板看）
  local small = nil   -- 细石那一层（下面建）
  -- 摆一颗：x、z 在哪，s 多大，r1～r6 随机数。三种块混着用、三个方向都歪一点，看不出是方块；埋进去三成
  local function stone(list, x, z, y, s, i, k, q)
    local u = rnd(i, k, 50 + q)
    local kind = (u < 0.42) and "CornerWedgePart" or ((u < 0.74) and "WedgePart" or "Part")
    if s > 0.7 then kind = (u < 0.7) and "Part" or "WedgePart" end   -- 大的不用角锥：单独一个尖角立着，看着像插在地里的黑三角
    local ms = s > 0.8 and meshSet() or nil
    if ms then kind = 1 + floor(rnd(i, k, 55 + q) * #ms) % #ms end
    local p = take(kind)
    if not p then return list end
    local sx, sy, sz = s * (0.82 + 0.45 * rnd(i, k, 60 + q)), s * (0.58 + 0.4 * rnd(i, k, 70 + q)), s * (0.78 + 0.45 * rnd(i, k, 80 + q))
    if ms then   -- 真石头：照模型自己的长宽高，三个方向再各差一点；比零件的大三成（零件是实心方块，网格四角是空的）
      local z = ms[kind].size * (s * 1.3)
      sx, sy, sz = z.X * (0.85 + 0.35 * rnd(i, k, 60 + q)), z.Y * (0.75 + 0.35 * rnd(i, k, 70 + q)), z.Z * (0.85 + 0.35 * rnd(i, k, 80 + q))
    end
    p.Size = V(sx, sy, sz)
    p.CastShadow = not G.mobile and s >= (ms and 0.8 or 1.0)
    local dark = rnd(i, k, 90 + q) < 0.14
    local pal = dark and VARN or TONE
    local col = pal[1 + floor(rnd(i, k, 95 + q) * #pal) % #pal]
    if ms then Surf.dress(p, "sandstone", col:Lerp(RGB(190, 160, 126), 0.35))
    else
      p.Color = col
      p.Material = (dark or rnd(i, k, 97 + q) < 0.45) and MAT.Slate or MAT.Sandstone
    end
    moveL[#moveL + 1] = p
    moveCF[#moveCF + 1] = CF(x, y - sy * (ms and -0.06 or 0.12), z)
      * CFrame.Angles((rnd(i, k, 100 + q) - 0.5) * 0.9, rnd(i, k, 110 + q) * 6.283, (rnd(i, k, 120 + q) - 0.5) * 0.9)
    list = list or {}
    list[#list + 1] = p
    return list
  end
  local function sandOnly() return Map.NAME == "hoggar" and Map.HT and Map.HT.DUNE ~= nil end

  -- 一处石头：一颗大的，旁边一米来远落着几颗小的
  local function putRock(i, k, cell)
    local cx, cz = (i + 0.15 + 0.7 * rnd(i, k, 3)) * cell, (k + 0.15 + 0.7 * rnd(i, k, 4)) * cell
    if outside(cx, cz) then nOut += 1 return false end
    local h, m
    if sandOnly() then m = MAT.Sand   -- 阿哈加尔全是沙地：先挑出有石头的格子再查高度，空格子不打射线
    else h = gh(cx, cz) m = Map.material(cx, cz, h, 0) end
    local d = density(cx, cz, m)
    if d <= 0.005 or rnd(i, k, 10) >= d then return false end
    h = h or gh(cx, cz)
    local u = rnd(i, k, 40)
    local s = 0.62 + 1.75 * u ^ 2.4
    if m ~= MAT.Sand and rnd(i, k, 45) < 0.12 then s *= 1.8 end
    local list = stone(false, cx, cz, h, s, i, k, 0)
    if s > 0.85 then   -- 大一点的：两三块错开、各自歪着，咬在一起——轮廓不是一个方块
      for q = 5, (s > 1.3) and 7 or 6 do
        local a = rnd(i, k, 25 + q) * 6.283
        local x, z = cx + math.cos(a) * s * 0.34, cz + math.sin(a) * s * 0.34
        list = stone(list, x, z, gh(x, z, h), s * (0.56 + 0.28 * rnd(i, k, 35 + q)), i, k, q)
      end
    end
    for q = 1, 4 do   -- 大的旁边才有碎下来的
      if rnd(i, k, 20 + q) < 0.18 + 0.3 * u + 0.25 * d then
        local a, r = rnd(i, k, 25 + q) * 6.283, s * (0.75 + 1.7 * rnd(i, k, 30 + q))
        local x, z = cx + math.cos(a) * r, cz + math.sin(a) * r
        list = stone(list, x, z, gh(x, z, h), math.max(0.26, s * (0.2 + 0.3 * rnd(i, k, 35 + q))), i, k, q)
      end
    end
    return list
  end
  -- 细石：巴掌大，一格一两颗
  local function putGravel(i, k, cell)
    local x, z = (i + rnd(i, k, 203)) * cell, (k + rnd(i, k, 204)) * cell
    if outside(x, z) then return false end
    local d
    if sandOnly() then
      local w = band(x, z, 0.95)
      if w < 0.06 or rnd(i, k, 210) >= w * 1.9 then return false end
      d = w * lay(x, z)
    else
      local h = gh(x, z)
      d = math.min(density(x, z, Map.material(x, z, h, 0)) * 2.2, 0.8)
    end
    if rnd(i, k, 210) >= d then return false end
    local list = stone(false, x, z, gh(x, z), 0.17 + 0.3 * rnd(i, k, 240) ^ 1.8, i, k, 200)
    if rnd(i, k, 211) < d * 0.7 then
      local a, r = rnd(i, k, 212) * 6.283, 0.5 + 1.3 * rnd(i, k, 213)
      local x2, z2 = x + math.cos(a) * r, z + math.sin(a) * r
      list = stone(list, x2, z2, gh(x2, z2), 0.14 + 0.2 * rnd(i, k, 241) ^ 1.6, i, k, 201)
    end
    return list
  end

  ---------------------------------------------------------------- 一层：格子多大、半径多少、一格怎么摆
  -- 一行（格子号 k）落在圆（中心 c0i、c0k，半径平方 r2）里的 i 区间（不在：nil）
  local function rowSpan(k, c0i, c0k, r2)
    local dk = k - c0k
    local s = r2 - dk * dk
    if s < 0 then return nil end
    local w = floor(sqrt(s))
    return c0i - w, c0i + w
  end
  local function layer(CELL, RAD, place)
    local L = { rad = RAD, RAD = RAD, nCells = 0, nShown = 0, queue = {}, fade = false }
    local cells = {}       -- [键] = { 零件… }（空格子 = false）
    local ci0, ck0, R0 = nil, nil, nil
    local queue = L.queue   -- { i, k, 淡不淡 }：从尾巴上拿（近的在后面）
    local function fill(i, k, fade)
      local list = place(i, k, CELL)
      cells[key(i, k)] = list
      L.nCells += 1
      if list then
        L.nShown += #list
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
        L.nShown -= #list
      end
      cells[kk] = nil
      L.nCells -= 1
    end
    function L.clear()
      for kk in pairs(cells) do release(kk) end
      flush()
      table.clear(queue)
      ci0, ck0, R0 = nil, nil, nil
      L.fade = false
    end
    local function sortQueue(ci, ck)
      for _, c in ipairs(queue) do c[4] = (c[1] - ci) ^ 2 + (c[2] - ck) ^ 2 end
      table.sort(queue, function(a, b) return a[4] > b[4] end)
    end
    function L.scan(p)
      local ci, ck = floor(p.X / CELL), floor(p.Z / CELL)
      local R = math.ceil(L.rad / CELL)
      if ci == ci0 and ck == ck0 and R == R0 then return end
      local R2, RK2 = (R + 0.5) ^ 2, (R + 2.5) ^ 2   -- 摆的圈、收的圈（多留两格：在边上来回晃不反复收了又摆）
      local far = math.max(2, R // 4)
      if ci0 and R == R0 and math.abs(ci - ci0) <= far and math.abs(ck - ck0) <= far then
        -- 走了几格（两个圆大半重合）：只看不重合的那几条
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
          if cells[key(i, k)] == nil then queue[#queue + 1] = { i, k, L.fade, 0 } end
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
              queue[#queue + 1] = { ci + di, ck + dk, L.fade, 0 }
            end
          end
        end
      end
      ci0, ck0, R0 = ci, ck, R
      sortQueue(ci, ck)
    end
    function L.run(t0, budget)
      local R2 = ((R0 or 0) + 0.5) ^ 2
      while #queue > 0 and now() - t0 < budget do
        local c = table.remove(queue)
        -- 排着的时候镜头已经走开了（不在圈里了）：不摆
        if cells[key(c[1], c[2])] == nil and ci0 and (c[1] - ci0) ^ 2 + (c[2] - ck0) ^ 2 <= R2 then fill(c[1], c[2], c[3]) end
      end
      if #queue == 0 then L.fade = true end   -- 身边那一圈摆满了：之后新摆的淡入
    end
    return L
  end
  local big = layer(7, 160, putRock)
  small = layer(3.5, 56, putGravel)
  local smallOn = false

  local function start()
    big.clear()
    small.clear()
    table.clear(blk)
    nBlk, smallOn = 0, false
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
  local lastScan, skinWas = 0, false
  RunService.Heartbeat:Connect((G.perfWrap or function(_, f) return f end)("pebbles", function()
    if not on or not folder then return end
    if (G.groundSkin == true) ~= skinWas then   -- 地面换成网格了（或者换回来）：按新的高重撒
      skinWas = G.groundSkin == true
      big.clear()
      small.clear()
    end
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
      big.rad = big.RAD * k
      big.scan(p)
      -- 细石：镜头贴着地（四十格以内，收的时候放宽到五十五）才摆得出意思；飞着、手机上不摆
      local hi = p.Y - g
      local s = hi < (smallOn and 55 or 40) and not G.fly and not G.mobile
      if s ~= smallOn then
        smallOn = s
        if not s then small.clear() end
      end
      if smallOn then
        small.rad = small.RAD * k
        small.scan(p)
      end
    end
    if folder.Parent == nil then return end
    -- 每帧最多 1.5 毫秒（画质低的时候少一点）
    local budget = 0.0015 * math.clamp(G.perfK or 1, 0.5, 1.2)
    if G.preload then budget = 0.006 end   -- 进图前先加载（盖着加载画面，TestLoad.lua）：这几秒只管快摆完
    local t0 = now()
    big.run(t0, budget)
    if smallOn then small.run(t0, budget) end
    flush()
  end))

  G.onMap(function() start() end)
  start()
  G.pebbleStats = function()
    return { cells = big.nCells, shown = big.nShown + small.nShown, pool = #pool, queue = #big.queue + #small.queue, full = nFull, inc = nInc,
      faded = nFaded, out = nOut, rad = big.rad, big = big.nShown, fine = small.nShown, fineCells = small.nCells, blocks = nBlk }
  end
end

return Pebbles

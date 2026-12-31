--!native
--!optimize 2
-- 全面大战场（客户端）——阿哈加尔交战区里的大石头：画面（碰撞在服务器：HoggarBuild.lua 摆的看不见的碰撞体）
--   用户 12-01 夜：「像战雷那样你从sketch找一些大石头放上去 让坦克交战打起来有意思」「我想驾驶坦克的时候 能够渲染出整个战区的石头」
--   流式加载只把身边约三公里的零件送到本机，交战区边到边六公里、对角八公里半——石头要是只靠服务器摆的零件，远处的就看不见、
--   开过去才一块块冒出来。所以画面在这里另画：Map.ROCKS 里的八百来块一进战场就全摆上，按离镜头多远换三档网格
--   （H 近处七百格以内、M 到两千六百格、L 再远：models/rocks/rocks.glb 里每种石头自带的三档，Imported.Rocks），
--   同一种网格重复摆，引擎合并着画；全用远档时一共十八万片三角形。只有近处那一档投影子
--   · 不挡人、不挡射线、不碰撞（挡的是服务器那份碰撞体：中档的网格，全透明）
--   · 没导入或只导入一部分 rocks.glb 时，缺少的种类在近处由 RockFaces 画棱面
--   · 镜头在大厅 / 训练场：收起来
--   · 12-06（用户「交战区有点小 衔接有点不自然」）：石头越过交战区慢慢变稀、整张图零星散着岩体（Map.ROCKS 七千来块）——
--     交战区和界外 2600 格以内的（q.col）照旧一直画着；再远的按大小定多远以内画（占地半径 × 450 格：碎石四五千格、
--     放大的方山两万五到四万二千格，远到在屏幕上不到四五个像素才收起来；收 / 摆有一成滞回）
--   · 12-28（用户「导入模型他整体画质观感也不够好 和3a差距很大」）：七种石头各自的贴图深浅、颜色对不上，扫描来的那块明暗还烘死在贴图里
--     （近看一块白一块黑）。都换成同一套官方的砂岩表面（颜色 + 法线 + 粗糙度，Surf.lua），颜色随编号差一点；建不成就照旧用原贴图
local BigRocks = {}

function BigRocks.init(G)
  local RS = game:GetService("ReplicatedStorage")
  local RunService = game:GetService("RunService")
  local Map = G.Map
  local V, CF = Vector3.new, CFrame.new
  -- （12-06 起石头按距离收起来，不再按交战区的方框：math.max / abs 不用了）
  local RM = require(RS:WaitForChild("RockMeta"))
  local stepFaces = require(script.Parent:WaitForChild("RockFaces")).init(G)
  local TURN = require(RS:WaitForChild("ImportTurn")).TURN
  local Surf = require(script.Parent:WaitForChild("Surf"))
  -- 砂岩的几种深浅：晒得发褐的、发灰的、底下埋着的浅一点
  local TONES = { Color3.fromRGB(186, 146, 108), Color3.fromRGB(172, 134, 101), Color3.fromRGB(194, 156, 118), Color3.fromRGB(164, 132, 104) }
  local D_H, D_M = 700, 2600       -- 近档 / 中档画到多远（格）；换档有一成多的滞回
  local HYST = 1.14
  local PER_FRAME = 50
  local CULL_K, CULL_MIN, CULL_MAX = 450, 2400, 42000   -- 交战区外远处的石头：占地半径 × CULL_K 格以外不画（屏幕上不到四五个像素）
  local function cullOf(q) return math.clamp(q.r * CULL_K, CULL_MIN, CULL_MAX) end

  local state = { on = false, n = 0, why = "没导入", lods = { H = 0, M = 0, L = 0 }, queue = 0 }
  G.bigRocks = state
  local rocks = {}     -- [编号] = { q, tag 现在哪一档, part, cull 远处的按大小多远收起 }
  function state.has(id) local r = rocks[id] return r ~= nil and r.part ~= nil end   -- 测试用：这一块现在画着没有

  local tmpl = nil   -- [键][档] = { part, lod }
  local function scan()
    if workspace:GetAttribute("HoggarRocks") ~= "mesh" then return nil, "采用简化岩石" end
    local imp = RS:FindFirstChild("Imported")
    local f = imp and imp:FindFirstChild("Rocks")
    if not f then return nil, "没导入" end
    local missing, t = {}, {}
    for k in string.gmatch(workspace:GetAttribute("HoggarMissingRocks") or "", "[^,]+") do missing[k] = true end
    for k, m in pairs(RM) do
      if not missing[k] then
        local kf = f:FindFirstChild(m.key)
        if not kf then return nil, "少了 " .. m.key end
        local nWant = kf:GetAttribute("N")
        if type(nWant) == "number" and #kf:GetChildren() < nWant then return nil, "还在传" end
        t[k] = {}
        for _, tag in ipairs({ "H", "M", "L" }) do
          local p = kf:FindFirstChild("P_" .. m.key .. "__" .. tag)
          if p and p:IsA("BasePart") then t[k][tag] = { part = p, lod = m.lods[tag], pool = {} } end
        end
        -- 少一档的拿旁边那一档顶
        t[k].M = t[k].M or t[k].H or t[k].L
        t[k].H = t[k].H or t[k].M
        t[k].L = t[k].L or t[k].M
        if not t[k].M then return nil, "少了 " .. m.key .. " 的网格" end
      end
    end
    return t
  end

  local folder = nil
  local queue = {}
  local hidden = true
  local function usable() return Map.NAME == "hoggar" and Map.ROCKS ~= nil end
  local function hide(r)
    if not r.part then return end
    table.insert(tmpl[r.q.k][r.tag].pool, r.part)
    r.part.Parent = nil
    state.lods[r.tag] -= 1
    state.n -= 1
    r.part, r.tag = nil, nil
  end
  local function place(r, tag)
    local q = r.q
    if tag == false then hide(r) return end
    local rec = tmpl[q.k] and tmpl[q.k][tag]
    if not rec then return end
    local p = table.remove(rec.pool)
    if not p then
      p = rec.part:Clone()
      p.Name = "Rock"
      p.Anchored = true
      p.CanCollide, p.CanQuery, p.CanTouch = false, false, false
      pcall(function() p.Locked = true end)
      pcall(function() p.DoubleSided = true end)   -- 减过面的石头、削掉的底面：从哪边看都不透
      p.Material = Enum.Material.Sandstone
    end
    local tone = 1 + (q.id * 7) % #TONES
    if p:GetAttribute("Tone") ~= tone then   -- 池子里拿的：换一块石头深浅跟着换
      p:SetAttribute("Tone", tone)
      Surf.dress(p, "sandstone", TONES[tone])
    end
    local L = rec.lod
    local size = V(L.s[1], L.s[2], L.s[3]) * q.s
    if p.Size ~= size then p.Size = size end
    local sh = tag == "H"
    if p.CastShadow ~= sh then p.CastShadow = sh end
    p.CFrame = CF(q.x, q.y, q.z) * CFrame.Angles(0, q.yaw, 0) * CF(L.c[1] * q.s, L.c[2] * q.s, L.c[3] * q.s) * TURN
    p.Parent = folder
    local old, oldTag = r.part, r.tag
    r.part, r.tag = p, tag
    state.lods[tag] += 1
    if old then
      state.lods[oldTag] -= 1
      table.insert(tmpl[q.k][oldTag].pool, old)
      old.Parent = nil
    else
      state.n += 1
    end
  end
  local function clear()
    for _, r in pairs(rocks) do
      if r.part then
        table.insert(tmpl[r.q.k][r.tag].pool, r.part)
        r.part.Parent = nil
        state.lods[r.tag] -= 1
        r.part, r.tag = nil, nil
        state.n -= 1
      end
      r.want = nil
    end
    table.clear(queue)
  end
  -- 屏幕高、岩体大的场合让细网格保留得久一点。远处整体收起的边界仍按真实距离。
  local function detail(cam)
    local k = G.perfK or 1
    if G.mobile and (not G.gfx or G.gfx == "auto") then k = math.min(0.85, k) end
    local pixels = cam.ViewportSize and cam.ViewportSize.Y or 900
    local scale = (pixels > 0) and math.clamp(math.sqrt(pixels / 900), 0.9, 1.2) or 1
    return math.clamp(k * scale, 0.62, 1.4)
  end
  local function wantOf(r, d, scale)
    local cur = r.tag
    local cd = r.cull
    if cd and d > (cur and cd * 1.1 or cd) then return false end   -- 远处的小石头：在屏幕上只剩几个像素，不画
    d /= scale * r.sizeK
    if cur == "H" then
      if d < D_H * HYST then return "H" end
      return (d < D_M) and "M" or "L"
    elseif cur == "M" then
      if d < D_H then return "H" end
      return (d < D_M * HYST) and "M" or "L"
    end
    if d < D_H then return "H" end
    return (d < D_M) and "M" or "L"
  end

  local acc, scanT, scanN = 0, 2, 0   -- 一进来就先看一次
  RunService.Heartbeat:Connect((G.perfWrap or function(_, f) return f end)("bigRocks", function(dt)
    stepFaces(dt)
    if not tmpl then
      scanT += dt
      if scanT < ((scanN < 30) and 2 or 15) then return end
      scanT = 0
      scanN += 1
      if not usable() then return end
      local t, why = scan()
      state.why = why or "好了"
      if not t then return end
      tmpl = t
      folder = Instance.new("Folder")
      folder.Name = "BigRocks"
      for _, q in ipairs(Map.ROCKS) do
        if tmpl[q.k] then
          local sizeK = math.clamp(math.sqrt(math.max(q.r, q.h * 0.5) / 18), 0.9, 1.45)
          rocks[q.id] = { q = q, cull = (q.col == false) and cullOf(q) or nil, sizeK = sizeK }
        end
      end
      Surf.warm("sandstone")
      state.on = true
      print("[全面大战场] 已启用岩石模型，按岩体大小、分辨率和画质切换近 / 中 / 远三档")
      return
    end
    local cam = workspace.CurrentCamera
    if not cam then return end
    acc += dt
    if acc >= 0.25 then
      acc = 0
      local p = cam.CFrame.Position
      local ps = p.X + p.Y + p.Z
      if ps - ps ~= 0 then return end   -- 镜头的位置不是正常的数（NaN、无穷大）：这一拍不动
      local zn = Map.Zones and Map.Zones.of(p.X, p.Z) or "battle"
      local show = zn == "battle" and usable()
      if show ~= not hidden then
        hidden = not show
        folder.Parent = show and workspace or nil
        if not show then clear() end
      end
      if show then
        local scale = detail(cam)
        state.detail = scale
        -- 一遍看完所有石头该用哪一档，要换的排上，近的先
        table.clear(queue)
        for _, r in pairs(rocks) do
          local q = r.q
          local dx, dy, dz = q.x - p.X, q.gy - p.Y, q.z - p.Z
          local d = math.sqrt(dx * dx + dy * dy + dz * dz) - q.r
          local w = wantOf(r, d, scale)
          if w ~= (r.tag or false) then
            r.want, r.d = w, d
            queue[#queue + 1] = r
          end
        end
        if #queue > 1 then table.sort(queue, function(a, b) return a.d > b.d end) end   -- 从尾巴拿：近的在后面
      end
    end
    local n = 0
    local per = G.preload and PER_FRAME * 6 or PER_FRAME   -- 进图前先加载（盖着加载画面，TestLoad.lua）：这几秒只管快摆完
    while #queue > 0 and n < per do
      local r = table.remove(queue)
      if r.want ~= nil and r.want ~= (r.tag or false) then place(r, r.want) end
      r.want = nil
      n += 1
    end
    state.queue = #queue
  end))
  if G.onMap then G.onMap(function() if tmpl then clear() hidden = true if folder then folder.Parent = nil end end end) end
end

return BigRocks

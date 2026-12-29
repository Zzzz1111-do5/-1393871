--!native
--!optimize 2
-- 全面大战场：阿哈加尔（MapHoggar.lua）开服时摆的东西——第三版（12-01 夜）：纯沙丘，只有大石头的碰撞体
--   用户：「两边交战的地图我觉得也是从简…像战雷那样你从sketch找一些大石头放上去 让坦克交战打起来有意思」
--   「我想驾驶坦克的时候 能够渲染出整个战区的石头」。原来谷里的村子、清真寺、大坝、老堡、沙袋、废车都不盖了
--   · 大石头（Map.ROCKS）：这里摆的是碰撞体——坦克开不上去、炮弹子弹打不穿。12-06 起石头越过交战区慢慢变稀、整张图零星有岩体（七千来块），
--     碰撞体只摆交战区和界外 2600 格以内的（q.col，一千七百来块：出了界读 30 秒，车开不远；再远的只在客户端画）。
--     导入过 models/rocks/rocks.glb（Sketchfab 上 CC BY 的石头，RockMeta.lua）：用中档的网格当碰撞体，看不见（全透明），
--     画面在客户端按远近换粗细（Client/BigRocks.lua：近 / 中 / 远三档，整个战区一直画着——流式加载只送身边约三公里的零件，
--     远处的石头得在本机另画）。没导入时交战区里的石头直接写进体素地形（Map.rockVoxOn：World.lua writeChunk 照 RockRelief.lua 的高度图写），
--     这里的圆球只当碰撞体、看不见；体素那一块外面的还是半埋的圆石，客户端 RockFaces 给近处的换上砂岩棱面。
--   · 仙人掌、枯树、枯灌木（Map.TREES）不在这里：只在客户端画（Scenery.lua），谁倒了由 Trees.lua 同步
--   · 交战区四周原来有一道看不见的墙（±8400 格的方框，只挡人和车）——12-06 拆了：照战雷，边上没有墙，出了界读 30 秒（Armor.lua）
local RS = game:GetService("ReplicatedStorage")
local Map = require(RS:WaitForChild("Map"))

local HoggarBuild = {}

local V, CF, RGB, MAT = Vector3.new, CFrame.new, Color3.fromRGB, Enum.Material

function HoggarBuild.build(World, root, G)
  local part = World.part
  local function folder(name, parent)
    local f = Instance.new("Folder")
    f.Name = name
    f.Parent = parent
    return f
  end
  local sf = folder("Hoggar", root)

  ---------------------------------------------------------------- 大石头
  local RM = require(RS:WaitForChild("RockMeta"))
  local TURN = CFrame.new()
  pcall(function() TURN = require(RS:WaitForChild("ImportTurn", 5)).TURN end)
  local rf = folder("Rocks", sf)
  local imp = RS:FindFirstChild("Imported")
  local impRocks = imp and imp:FindFirstChild("Rocks")
  local bakedT = Map.rockBaked and require(RS:WaitForChild("RockBake")).tmpl or nil   -- 没导入、现场烤的（World.probeArt）
  -- 这一种导入了没有：碰撞用中档（M），没有中档用近档
  local tmpl = {}
  local function template(k)
    local t = tmpl[k]
    if t == nil then
      t = false
      local m = RM[k]
      local f = m and impRocks and impRocks:FindFirstChild(m.key)
      if f then
        for _, tag in ipairs({ "M", "H", "L" }) do
          local p = f:FindFirstChild("P_" .. m.key .. "__" .. tag)
          if p and p:IsA("BasePart") then
            t = { p = p, lod = m.lods[tag] }
            break
          end
        end
      end
      tmpl[k] = t or (bakedT and bakedT[k]) or false
      t = tmpl[k]
    end
    return t
  end
  -- 近景的岩面与远处的简化形状共用同一底色，按编号固定，不影响地图随机数。
  --   12-28：整套压暗一档（太阳压低以后石头的侧面正对着太阳，原来那套晒得发白）
  local tones = { RGB(150, 111, 80), RGB(160, 124, 89), RGB(142, 108, 83), RGB(133, 101, 77), RGB(155, 119, 91) }
  local nMesh, nBall = 0, 0
  for _, q in ipairs(Map.ROCKS or {}) do
    local m = RM[q.k]
    local t = template(q.k)
    if q.col == false then
      -- 交战区外远处的岩体：不摆碰撞（坦克开不到），只在客户端画（BigRocks.lua）
    elseif t then
      local L = t.lod
      local p = t.p:Clone()
      p.Name = "Rock_" .. q.id
      p.Anchored = true
      p.CanCollide, p.CanQuery, p.CanTouch = true, true, false
      p.CastShadow = false
      p.Transparency = 1          -- 碰撞体：画面在客户端（BigRocks.lua）
      p.Material = MAT.Slate      -- 弹着点按石头出（HitSurf）
      p.Size = V(L.s[1], L.s[2], L.s[3]) * q.s
      p.CFrame = CF(q.x, q.y, q.z) * CFrame.Angles(0, q.yaw, 0) * CF(L.c[1] * q.s, L.c[2] * q.s, L.c[3] * q.s) * TURN
      p:SetAttribute("RockK", q.k)
      p.Parent = rf
      nMesh += 1
    elseif m then
      local tone = tones[1 + (q.id * 13) % #tones]
      -- 没导入模型：圆球（球冠：占地半径 r、露出地面 h）；高的（石柱）上面再叠一个小的
      local r, h = math.max(4, q.r), math.max(3, q.h)
      local hh = math.min(h, r * 1.3)
      local Rb = math.min(1000, (r * r + hh * hh) / (2 * hh))
      local b = part(rf, V(Rb * 2, Rb * 2, Rb * 2), CF(q.x, q.gy + hh - Rb, q.z), tone, MAT.Sandstone, Enum.PartType.Ball, true)
      b.Name = "Rock_" .. q.id
      b:SetAttribute("RockIndex", q.id)
      b.CastShadow = true
      b:SetAttribute("RockK", q.k)
      local hid = Map.rockVoxOn and Map.rockInVox(q)
      if hid then b.Transparency, b.CastShadow = 1, false end
      if h > hh + 2 then
        local r2 = math.max(3, r * 0.55)
        local b2 = part(rf, V(r2 * 2, r2 * 2, r2 * 2), CF(q.x + r * 0.12, q.gy + (hh + h) / 2, q.z - r * 0.1), tone, MAT.Sandstone, Enum.PartType.Ball, true)
        b2.Name = "Rock_" .. q.id .. "b"
        b2.Size = V(r2 * 2, r2 * 2, r2 * 2)
        local st = Instance.new("SpecialMesh")
        st.MeshType = Enum.MeshType.Sphere
        st.Scale = V(1, math.max(1, (h - hh) / r2), 1)
        st.Parent = b2
        if hid then b2.Transparency, b2.CastShadow = 1, false end
      end
      nBall += 1
    end
  end
  -- 只导入了部分种类时也逐种处理，不能让缺少的一种挡住所有已导入的网格。
  local missing = {}
  for k in pairs(RM) do
    if not template(k) then table.insert(missing, k) end
  end
  table.sort(missing)
  workspace:SetAttribute("HoggarMissingRocks", table.concat(missing, ","))
  workspace:SetAttribute("HoggarRocks", (nMesh > 0) and "mesh" or "ball")
  G.hoggarRocks = function() return { n = #(Map.ROCKS or {}), mesh = nMesh, ball = nBall } end   -- 测试用
  if nMesh == 0 and #(Map.ROCKS or {}) > 0 then
    warn("[阿哈加尔] 未导入 rocks.glb，使用简化岩石。可在 Studio 里「导入 3D」导入 models/rocks/rocks.glb（21 块，2.5 MB），保存后再开")
  end

  ---------------------------------------------------------------- 烧毁的坦克（Map.HULKS，12-28）：看不见的碰撞体——车身一块、炮塔一块，按钢甲挡炮弹；画面在客户端（Scars.lua）
  local hf = folder("Hulks", sf)
  for _, q in ipairs(Map.HULKS or {}) do
    local base = Map.hulkCF(q)
    for i, b in ipairs({ { V(9.6, 4.6, 19), CF(0, 2.6, 0) }, q.off and { V(6.4, 1.2, 6.4), CF(0, 5.2, -1) } or { V(6.6, 2.6, 8), CF(0, 6.1, -1) } }) do
      local p = part(hf, b[1], base * b[2], RGB(60, 52, 46), MAT.Metal, nil, true)
      p.Name = "Hulk_" .. q.id .. "_" .. i
      p.Transparency = 1
      p.CastShadow = false
    end
  end

  local n = 0
  for _, d in ipairs(sf:GetDescendants()) do if d:IsA("BasePart") then n += 1 end end
  print(string.format("[阿哈加尔] 大石头 %d 块（摆碰撞的 %d 块，%s）；零件 %d 块", #(Map.ROCKS or {}), nMesh + nBall, (nMesh > 0) and "导入的模型当碰撞体" or "圆球", n))
end

return HoggarBuild

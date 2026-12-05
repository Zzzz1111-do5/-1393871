--!native
--!optimize 2
-- 全面大战场：阿哈加尔（MapHoggar.lua）开服时摆的东西——第三版（12-01 夜）：纯沙丘，只有大石头和交战区四周看不见的墙
--   用户：「两边交战的地图我觉得也是从简…像战雷那样你从sketch找一些大石头放上去 让坦克交战打起来有意思」
--   「我想驾驶坦克的时候 能够渲染出整个战区的石头」。原来谷里的村子、清真寺、大坝、老堡、沙袋、废车都不盖了
--   · 大石头（Map.ROCKS，八百来块，只在 6 × 6 公里的交战区里）：这里摆的是碰撞体——坦克开不上去、炮弹子弹打不穿。
--     导入过 models/rocks/rocks.glb（Sketchfab 上 CC BY 的石头，RockMeta.lua）：用中档的网格当碰撞体，看不见（全透明），
--     画面在客户端按远近换粗细（Client/BigRocks.lua：近 / 中 / 远三档，整个战区一直画着——流式加载只送身边约三公里的零件，
--     远处的石头得在本机另画）。没导入：用圆球（半埋在沙里的圆石头，球是光滑的）代替，看得见、也挡车
--   · 仙人掌、枯树、枯灌木（Map.TREES）不在这里：只在客户端画（Scenery.lua），谁倒了由 Trees.lua 同步
--   · 交战区四周看不见的墙（±8400 格的方框）：只挡人和车；飞机是锚住的、子弹炮弹是射线，都过得去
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
      tmpl[k] = t
    end
    return t
  end
  local ROCKC = RGB(188, 142, 96)
  local nMesh, nBall = 0, 0
  for _, q in ipairs(Map.ROCKS or {}) do
    local m = RM[q.k]
    local t = template(q.k)
    if t then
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
      -- 没导入模型：圆球（球冠：占地半径 r、露出地面 h）；高的（石柱）上面再叠一个小的
      local r, h = math.max(4, q.r), math.max(3, q.h)
      local hh = math.min(h, r * 1.3)
      local Rb = math.min(1000, (r * r + hh * hh) / (2 * hh))
      local b = part(rf, V(Rb * 2, Rb * 2, Rb * 2), CF(q.x, q.gy + hh - Rb, q.z), ROCKC, MAT.Sandstone, Enum.PartType.Ball, true)
      b.Name = "Rock_" .. q.id
      b.CastShadow = true
      b:SetAttribute("RockK", q.k)
      if h > hh + 2 then
        local r2 = math.max(3, r * 0.55)
        local b2 = part(rf, V(r2 * 2, r2 * 2, r2 * 2), CF(q.x + r * 0.12, q.gy + (hh + h) / 2, q.z - r * 0.1), ROCKC, MAT.Sandstone, Enum.PartType.Ball, true)
        b2.Name = "Rock_" .. q.id .. "b"
        b2.Size = V(r2 * 2, r2 * 2, r2 * 2)
        local st = Instance.new("SpecialMesh")
        st.MeshType = Enum.MeshType.Sphere
        st.Scale = V(1, math.max(1, (h - hh) / r2), 1)
        st.Parent = b2
      end
      nBall += 1
    end
  end
  -- 客户端看这个知道服务器摆的是哪一种（网格的碰撞体看不见，要客户端画；圆球自己看得见，客户端不用再画）
  workspace:SetAttribute("HoggarRocks", (nMesh > 0) and "mesh" or "ball")
  G.hoggarRocks = function() return { n = #(Map.ROCKS or {}), mesh = nMesh, ball = nBall } end   -- 测试用
  if nMesh == 0 and #(Map.ROCKS or {}) > 0 then
    warn("[阿哈加尔] 大石头的模型还没导入：现在用圆球代替。在 Studio 里「导入 3D」导入 models/rocks/rocks.glb（21 块，2.5 MB），保存后再开")
  end

  ---------------------------------------------------------------- 交战区四周看不见的墙
  --   6 × 6 公里的方框（±Map.ZONE）；从地底下立到 2340 格高（里面最高的丘顶八百多格）——再往上什么都没有
  --   （12-01「天上有空气墙会撞死飞机」：飞机本来就穿得过，跳伞的人也不会挂在半空的墙上）
  local wf = folder("Bounds", sf)
  do
    local Z = Map.ZONE or 8400
    local function wallSeg(a, b2)
      local mid = (a + b2) / 2
      local L = (b2 - a).Magnitude
      for y0 = -60, 1200, 1200 do
        local p = part(wf, V(4, 1200, L + 4), CFrame.lookAt(V(mid.X, y0 + 600, mid.Z), V(b2.X, y0 + 600, b2.Z)), RGB(255, 255, 255), MAT.SmoothPlastic, nil, true)
        p.Transparency = 1
        p.CanQuery, p.CanTouch, p.CastShadow = false, false, false
        p.Name = "Bound"
      end
    end
    local n = math.ceil(2 * Z / 1680)
    local step = 2 * Z / n
    for i = 0, n - 1 do
      local a, b = -Z + i * step, -Z + (i + 1) * step
      wallSeg(V(a, 0, -Z), V(b, 0, -Z))
      wallSeg(V(a, 0, Z), V(b, 0, Z))
      wallSeg(V(-Z, 0, a), V(-Z, 0, b))
      wallSeg(V(Z, 0, a), V(Z, 0, b))
    end
  end

  local n = 0
  for _, d in ipairs(sf:GetDescendants()) do if d:IsA("BasePart") then n += 1 end end
  print(string.format("[阿哈加尔] 大石头 %d 块（%s）；零件 %d 块", #(Map.ROCKS or {}), (nMesh > 0) and "导入的模型当碰撞体" or "圆球", n))
end

return HoggarBuild

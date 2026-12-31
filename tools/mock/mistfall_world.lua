-- 《雾冠河谷》的测试用：在模拟器里摆一份「假装是 codex 的地点文件」的东西（真的那份三万多个零件在地点文件里，测试台没有）。
--   local fake = dofile(MOCK_DIR .. "/mistfall_world.lua")
--   T.preBoot = function() fake(R, { sites = { … }, trees = "all" | { 编号, … } | nil }) end
--   · Workspace.Rainforest：Understorey / Coconut palms 两类各一格，里面是 T<编号> 模型（树干 + 两团树冠；位置照 MistfallMeta.trees）；
--     Falls 里一处瀑布（Foam 零件带 ParticleEmitter「Vapour」、Veil 零件带 Beam「Foam ribbon」）；Cloud forest 里一团花粉
--   · ReplicatedStorage.MistfallKit：Plants（12 种，各一个 Pivot 主件 + 一片叶子）、Sites（照 opts.sites 编码：{ 种 1～12, x, y（游戏的高）, z, 朝向度, 大小档 2～9 }）
--   · Workspace 属性 MfCodex = true、Terrain 属性 Baked = "mistfall|<版本>"；射线打地形用这张图的高度函数（地点文件里的地形核对得过）
--   返回 { world, kit, meta, ver }
local ALPHA = "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz+-"
local PLANT = { "Fern", "Pandan", "Ginger", "Orchid", "Taro", "Banana", "Reeds", "Lily", "Litter", "Ficus", "Liana", "Fronds" }

return function(R, opts)
  opts = opts or {}
  local RS, WS = R.services.ReplicatedStorage, R.workspace
  local I, V3, CF = R.Instance.new, R.Vector3.new, R.CFrame.new
  local Enum = R.Enum
  local META = R.require(RS:FindFirstChild("MistfallMeta"))
  local MT = R.require(RS:FindFirstChild("MistfallTerrain"))
  local ver
  do
    local f = assert(io.open(SRC_DIR .. "/ReplicatedStorage/MapMistfall.lua"))
    ver = f:read("a"):match('Map%.TERRAIN_VER = "([^"]+)"')
    f:close()
  end
  local function node(cls, name, parent)
    local o = I(cls)
    o.Name = name
    o.Parent = parent
    return o
  end
  local function part(name, size, cf, parent)
    local p = I("Part")
    p.Name = name
    p.Size = size
    p.CFrame = cf
    p.Anchored = true
    p.CanCollide, p.CanQuery, p.CanTouch = false, false, false
    p.Parent = parent
    return p
  end
  local world = I("Folder")
  world.Name = "Rainforest"
  -- 树
  local cells = { [3] = node("Model", "00.00", node("Folder", "Understorey", world)), [4] = node("Model", "00.00", node("Folder", "Coconut palms", world)) }
  local want = nil
  if type(opts.trees) == "table" then
    want = {}
    for _, id in ipairs(opts.trees) do want[id] = true end
  end
  local nTree = 0
  if opts.trees then
    for id, t in ipairs(META.trees) do
      if not want or want[id] then
        local m = node("Model", "T" .. id, cells[t[1]])
        local h = t[6]
        local trunk = part(t[1] == 4 and "Palm bole" or "Sapling", V3(h * 0.7, 1.2, 1.2), CF(t[2], t[3] + h * 0.35, t[4]) * R.CFrame.Angles(0, 0, math.pi / 2), m)
        trunk.Shape = Enum.PartType.Cylinder
        part("Leeward", V3(8, 6, 8), CF(t[2] + 2, t[3] + h * 0.8, t[4]), m)
        part("Spray", V3(8, 6, 8), CF(t[2], t[3] + h, t[4] + 1), m)
        nTree = nTree + 1
      end
    end
  end
  -- 瀑布、花粉
  local falls = node("Folder", "Falls", world)
  local casc = node("Model", "Cascade 01", falls)
  local f1 = META.falls[1]
  local foam = part("Foam", V3(5, 1, 6), CF(f1[1], f1[2], f1[3]), casc)
  local pe = node("ParticleEmitter", "Vapour", foam)
  pe.Rate = 8.4
  local veil = part("Veil", V3(0.25, 0.25, 0.25), CF(f1[1], f1[2] + 150, f1[3] - 30), casc)
  local a0, a1 = node("Attachment", "A0", veil), node("Attachment", "A1", foam)
  local beam = node("Beam", "Foam ribbon", veil)
  beam.Attachment0, beam.Attachment1 = a0, a1
  beam.Width0, beam.Width1 = 2.3, 9.3
  local cloud = node("Folder", "Cloud forest", world)
  local cm = node("Model", "01.01", cloud)
  local pollen = part("Pollen", V3(27, 11, 26), CF(opts.pollenAt or V3(-880, 40, 0)), cm)
  local pe2 = node("ParticleEmitter", "Vapour", pollen)
  pe2.Rate = 1
  world.Parent = WS
  WS:SetAttribute("MfCodex", true)
  -- 小植物
  local kit = I("Folder")
  kit.Name = "MistfallKit"
  local plants = node("Folder", "Plants", kit)
  for _, name in ipairs(PLANT) do
    local m = node("Model", name, plants)
    local pv = part("Pivot", V3(0.2, 0.2, 0.2), CF(0, 0, 0), m)
    m.PrimaryPart = pv
    part("Leaf", V3(2, 0.2, 1), CF(0, 1, 0), m)
  end
  local function enc(v)
    v = math.floor(v + 0.5)
    assert(v >= 0 and v < 4096, "摆放表的数出界：" .. tostring(v))
    local a, b = v // 64, v % 64
    return ALPHA:sub(a + 1, a + 1) .. ALPHA:sub(b + 1, b + 1)
  end
  local buf = {}
  for _, s in ipairs(opts.sites or {}) do
    buf[#buf + 1] = ALPHA:sub(s[1], s[1]) .. enc(s[2] + 1664) .. enc((s[3] + 20) * 8) .. enc(s[4] + 1408) .. enc((s[5] or 0) * 10) .. enc((s[6] or 4) * 24)
  end
  local sv = node("StringValue", "Sites", kit)
  sv.Value = table.concat(buf)
  kit.Parent = RS
  -- 地形：标记烘好了；射线照这张图的高度函数（开服核对用）
  if opts.baked ~= false then R.workspace.Terrain:SetAttribute("Baked", "mistfall|" .. tostring(ver)) end
  R.terrainHeight = opts.terrain or function(x, z) return MT.height(x, z) end
  return { world = world, kit = kit, meta = META, ver = ver, trees = nTree, foam = foam, vapour = pe, beam = beam, pollen = pe2 }
end

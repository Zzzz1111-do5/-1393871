-- python3 tools/mock/run.py tools/mock/rockfaces.lua
-- 小场景覆盖近景复用、流入流出、半套导入模型与画质切换。无需外部资产。
local T = dofile(MOCK_DIR .. "/common.lua")
local R, check, ws = T.R, T.check, T.R.workspace
local V, CF = T.V3, T.CF
local RS = R.services.ReplicatedStorage
dofile(MOCK_DIR .. "/load.lua")(R, SRC_DIR)
local function make(parent, name, kind)
  local o = R.Instance.new(kind or "Folder")
  o.Name, o.Parent = name, parent
  return o
end
local folder = make(make(make(make(ws, "Map"), "Scenery"), "Hoggar"), "Rocks")
local rocks, parts = {}, {}
local function add(i, x, z, h)
  local q = { id = i, x = x, y = 10, gy = 10, z = z, h = h, k = "pillar", r = 9, s = 1, yaw = i, col = true }
  rocks[i] = q
  local b = make(folder, "Rock_" .. i, "Part")
  b:SetAttribute("RockIndex", i)
  b.Anchored, b.CanCollide, b.CanQuery = true, true, true
  b.Color = R.Color3.fromRGB(188, 142, 96)
  b.CFrame = CF(x, 10, z)
  parts[i] = b
end
for i = 1, 18 do add(i, i * 21, 0, i == 1 and 25 or 10) end
local tip = make(folder, "Rock_1b", "Part")
local cam = ws.CurrentCamera
cam.CFrame = CF(0, 22, 0)
local missing = {}
local RM = R.require(RS.RockMeta)
for k in pairs(RM) do if k ~= "butte" then missing[#missing+1] = k end end
local mesh = make(make(make(RS, "Imported"), "Rocks"), RM.butte.key)
for _, tag in ipairs({"L","M","H"}) do make(mesh, "P_" .. RM.butte.key .. "__" .. tag, "MeshPart") end
rocks[19] = { id = 19, x = 870, y = 10, gy = 10, z = 0, h = 70, k = "butte", r = 42, s = 1, yaw = 0, col = true }
ws:SetAttribute("HoggarRocks", "mesh")
ws:SetAttribute("HoggarMissingRocks", table.concat(missing, ","))
local map = { NAME = "hoggar", ROCKS = rocks, Zones = { of = function(x) return x < -1000 and "lobby" or "battle" end } }
local C = { Map = map, perfK = 1, gfx = "high" }
R.as("client", function()
  R.require(R.services.StarterPlayer.StarterPlayerScripts.Client.BigRocks).init(C)
end)
local function tick() R.run(1, 1/30) end
tick()
local st = C.rockFaces
if not st or not C.bigRocks then check(false, "画面模块启动"); T.summary(); return end
check(C.bigRocks.on and C.bigRocks.n == 1 and C.bigRocks.has(19), "只导入方山也能显示原网格，简化岩石不重复绘制")
check(st.limit == 10 and st.n == 10 and st.pool == 10, "高档只精绘最近的 10 块")
check(parts[1].LocalTransparencyModifier == 1 and tip.LocalTransparencyModifier == 1, "整块岩柱外观一次切换")
local function inspect()
  local folder1 = ws:FindFirstChild("RockFaces_1")
  local signature, total, bad, tones = {}, 0, 0, {}
  for _, p in ipairs(folder1 and folder1:GetChildren() or {}) do
    total = total + 1
    if not p.Anchored or p.CanCollide or p.CanTouch or p.CanQuery or p.Material ~= R.Enum.Material.Sandstone or
       p.Size.Magnitude >= 100 or not ((p.CFrame.Position - V(21,10,0)).Magnitude < 32) then bad = bad + 1 end
    tones[math.floor(p.Color.R * 255)] = true
    signature[total] = tostring(p.CFrame.Position) .. tostring(p.Size)
  end
  local colors = 0
  for _ in pairs(tones) do colors = colors + 1 end
  check(total == 70 and bad == 0 and colors >= 3, "棱面尺寸有限、颜色有层次，不参与物理和查询")
  return table.concat(signature)
end
local first = inspect()
C.gfx, C.perfK = "low", 0.55
tick()
check(C.bigRocks.lods.M == 1 and st.n == 0 and not ws:FindFirstChild("RockFaces_1"), "低档撤回细节并降低导入网格的档位")
check(parts[1].LocalTransparencyModifier == 0 and tip.LocalTransparencyModifier == 0 and parts[1].CanCollide and parts[1].CanQuery, "原始外观和属性保留")
C.mobile, C.gfx, C.perfK = true, "auto", 1
tick()
check(st.n == 3 and st.pool == 10, "手机自动档限制到 3 块并复用之前的部件")
C.mobile, C.gfx, C.perfK = false, "ultra", 1.2
tick()
check(C.bigRocks.lods.H == 1 and st.n == 14 and st.pool == 14, "极高档细节和网格升级，最多 980 个楔形")
check(first == inspect(), "重建后原位置的轮廓稳定")
parts[1].Parent, tip.Parent = nil, nil
tick()
check(not ws:FindFirstChild("RockFaces_1") and parts[1].LocalTransparencyModifier == 0 and st.pool == 14, "流出时回收且不扩容")
parts[1].LocalTransparencyModifier = 0.5
parts[1].Parent, tip.Parent = folder, folder
tick()
check(not ws:FindFirstChild("RockFaces_1") and parts[1].LocalTransparencyModifier == 0.5, "流式淡入时不会抢先覆盖原物体")
parts[1].LocalTransparencyModifier = 0
tick()
check(first == inspect() and st.pool == 14, "流入后重用同一批部件")
cam.CFrame = CF(-200000, 900, 0)
tick()
check(st.n == 0 and C.bigRocks.n == 0 and tip.LocalTransparencyModifier == 0, "回机库释放所有岩面")
check(#R.errors == 0, "没有客户端错误")
T.summary()

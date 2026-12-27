-- 《雾冠河谷》的客户端（模拟器）：python3 tools/mock/run.py tools/mock/mistfallview.lua
--   摆一份假装是 codex 地点文件的东西（tools/mock/mistfall_world.lua），开服、进一个带客户端的玩家：
--   ① MistfallView 在这张图上开着；Scenery 一层都不摆；光照用这张图的那一套、雾不比 0.1 浓
--   ② 小植物：镜头周围的摆出来（位置、朝向、大小照摆放表），落叶只摆脚边的，总量不过限额；走远了收回去；关掉就清空
--   ③ 水雾：瀑布的水雾两千格外关掉、近了开着；花粉两百格以内才有；泡沫带的宽窄在晃
--   ④ 雨燕：镜头在瀑布一带时有六只在飞
--   ⑤ 倒树：服务器说哪棵倒了本机把那棵的零件绕树根放倒；自己的车撞上先在本机倒；后进来的人照属性直接摆成倒着的；
--      走远了卸掉又送回来的照样倒着；新一局立回原位
--   ⑥ 河水声、瀑布声：近了在放、远了停
--   ⑦ 地形核对（World.bakeCheck）：对的地形过、没写进去的不过、没往下挪 20 格的不过
--   ⑧ 没有报错
--   （直升机在河面上悬停的下洗：另见 mistfallwash.lua——要人出了机库、镜头在跟前才画）
local T = dofile(MOCK_DIR .. "/common.lua")
pcall(function() io.stdout:setvbuf("line") end)
local R = T.R
local check = T.check
local V3, CF = R.Vector3.new, R.CFrame.new
local fake = dofile(MOCK_DIR .. "/mistfall_world.lua")

-- 镜头的位置：B 点（河心的沙洲）西边一点的岸上
local CX, CZ = -150, 40
local SITES = {}
do
  -- 近处一圈 30 处（各种都有），落叶两处（一处脚边、一处 80 格外），远处（400 格外）10 处
  local n = 0
  for ring = 1, 3 do
    for k = 0, 9 do
      n = n + 1
      local a = k * math.pi / 5 + ring * 0.3
      local kind = (n - 1) % 12 + 1
      if kind == 9 then kind = 1 end
      SITES[#SITES + 1] = { kind, math.floor(CX + math.sin(a) * ring * 18 + 0.5), 12.5, math.floor(CZ + math.cos(a) * ring * 18 + 0.5), (n * 37) % 360, 2 + n % 8 }
    end
  end
  SITES[#SITES + 1] = { 9, CX + 20, 12.5, CZ + 10, 0, 4 }
  SITES[#SITES + 1] = { 9, CX + 80, 12.5, CZ, 0, 4 }
  for k = 1, 10 do SITES[#SITES + 1] = { 1 + k % 8, CX + 400 + k * 9, 12.5, CZ + 300, 0, 5 } end
end

T.wtMode = true
T.mapName = "mistfall"
local FW
T.preBoot = function() FW = fake(R, { sites = SITES, trees = "all", pollenAt = V3(CX + 60, 30, CZ) }) end
local G = T.boot()
G.fortsHold = true
G.navyNoAI = true
G.aiVehOff = true
G.Config.Bots.minPerTeam = 0
T.runUntil(function() return G.worldReady end, 900)
local RS = R.services.ReplicatedStorage
local me = T.join("P1", 9981, true)
T.runUntil(function() return G.round ~= nil and G.P[me] ~= nil end, 30)
local C = T.C
local Map = C.Map
local st = C.mfView
local cam = R.workspace.CurrentCamera
local Lighting = R.services.Lighting

local function setCam(x, z, up, look)
  local y = math.max(Map.height(x, z), 0) + (up or 8)
  local cf = R.CFrame.lookAt(V3(x, y, z), V3(x, y, z) + (look or V3(1, 0, 0)))
  R.as("client", function() cam.CFrame = cf end)
  st.camCF = cf
  return cf.Position
end

print("① 用上了")
check(st ~= nil, "MistfallView 登记了")
if not st then T.summary() return end
setCam(CX, CZ, 8)
R.run(3)
check(st.on == true and Map.id == "mistfall" and Map.MISTFALL == true, "在这张图上开着")
check(G.mfInfo and G.mfInfo.codex == true and G.terrainBaked == true, "服务器认出了 codex 的零件、地形核对过了不再写")
do
  local ss = C.sceneryStats
  check(ss ~= nil and (ss.live or 0) == 0, "Scenery.lua 在这张图上一层都不摆（树、石头是 codex 的零件）")
  -- 人还在机库里（镜头每帧被放回去，画面上是机库自己的光）：按镜头到了地图上该用哪一套来查
  local LL = R.require(R.services.ReplicatedStorage.LightLooks)
  local key = LL.keyFor(Map, V3(CX, 40, CZ))
  check(key == "mistfall", "光照用的是这张图的那一套（" .. tostring(key) .. "）")
  local dmax = 0
  for _, w in pairs(LL.LOOK.mistfall) do if type(w) == "table" and w.dens then dmax = math.max(dmax, w.dens) end end
  check(dmax > 0 and dmax <= 0.1 + 1e-6, "雾不比 0.1 浓（" .. tostring(dmax) .. "）")
end

print("② 小植物")
do
  T.runUntil(function() return st.plants.n >= 20 end, 10, 0.1)
  R.run(1.5)
  local S = st.plants
  check(S.sites == #SITES, "摆放表解出 " .. tostring(S.sites) .. " 处")
  local layer = R.workspace:FindFirstChild("MistfallView") and R.workspace.MistfallView:FindFirstChild("Plants")
  local kids = layer and layer:GetChildren() or {}
  check(S.n == #kids and S.n == 31, string.format("镜头周围的 30 处 + 脚边那片落叶都摆出来了（记着 %d、场景里 %d）", S.n, #kids))
  -- 每一棵的位置、朝向、大小都照表
  local bad, byPos = 0, {}
  for _, s in ipairs(SITES) do byPos[s[2] .. "," .. s[4]] = s end
  local farShown, litterFar = 0, 0
  for _, m in ipairs(kids) do
    local pv = m.PrimaryPart
    local p = pv.CFrame.Position
    local s = byPos[math.floor(p.X + 0.5) .. "," .. math.floor(p.Z + 0.5)]
    if not s then
      bad = bad + 1
    else
      local names = { "Fern", "Pandan", "Ginger", "Orchid", "Taro", "Banana", "Reeds", "Lily", "Litter", "Ficus", "Liana", "Fronds" }
      local yaw = math.atan2(-pv.CFrame.LookVector.X, -pv.CFrame.LookVector.Z)
      local want = math.rad(s[5])
      local dy = math.abs((yaw - want + math.pi) % (2 * math.pi) - math.pi)
      if m.Name ~= names[s[1]] or math.abs(p.Y - s[3]) > 0.01 or dy > 0.01 or math.abs(m:GetScale() - s[6] * 0.24) > 1e-6 then bad = bad + 1 end
      if s[2] > CX + 300 then farShown = farShown + 1 end
      if s[1] == 9 and s[2] == CX + 80 then litterFar = litterFar + 1 end
    end
  end
  check(bad == 0, "种类、位置、朝向、大小都照摆放表（不对的 " .. bad .. "）")
  check(farShown == 0 and litterFar == 0, "四百格外的没摆、八十格外的落叶没摆")
  check(S.slots <= 3280, "总量在限额以内（" .. S.slots .. " 份）")
  -- 画质低：范围小、限额小
  C.gfxK, C.perfK = 0.55, 0.55
  R.run(1.2)
  local nLow = S.n
  check(nLow < 31 and S.slots <= 385, string.format("画质调到最低：只摆近的（%d 棵、%d 份，限额 385）", nLow, S.slots))
  C.gfxK, C.perfK = 1.2, 1.2
  R.run(1.5)
  check(S.n == 31, "画质调回最高：都摆回来（" .. S.n .. "）")
  -- 走远：这一片收掉，远处那 10 处摆出来
  setCam(CX + 440, CZ + 300, 8)
  R.run(2)
  check(S.n == 10, "镜头挪到四百格外：这边的收了、那边的 10 处摆出来（" .. S.n .. "）")
  check(S.cache <= 490, "收回去的留一点在池子里（" .. S.cache .. " 份，不过 490）")
  -- 关掉
  S.off = true
  R.run(0.5)
  check(S.n == 0 and S.cache == 0 and #layer:GetChildren() == 0, "G.mfView.plants.off = true：清空")
  S.off = false
  setCam(CX, CZ, 8)
  R.run(2)
  check(S.n == 31, "开回来、镜头挪回来：又摆上了（" .. S.n .. "）")
end

print("③ 水雾、泡沫带")
do
  local f1 = FW.meta.falls[1]
  check(st.mist.n == 2 and st.mist.beams == 1, string.format("认出了发射器 %d 个、泡沫带 %d 条", st.mist.n, st.mist.beams))
  -- 现在镜头离花粉 60 格、离瀑布几百格
  R.run(1)
  local dFall = (FW.foam.CFrame.Position - st.camCF.Position).Magnitude
  check(FW.pollen.Enabled == true, "花粉在 200 格以内：开着")
  check(FW.vapour.Enabled == (dFall < 2200), string.format("瀑布的水雾离 %.0f 格：%s", dFall, FW.vapour.Enabled and "开着" or "关着"))
  check(math.abs(FW.vapour.Rate - 8.4 * 1.14 * ((dFall > 420) and 0.45 or 1)) < 0.02, string.format("水雾的量照画质、远近调（%.2f）", FW.vapour.Rate))
  setCam(f1[1] + 60, f1[3] + 60, 12)
  R.run(1)
  check(FW.vapour.Enabled == true and math.abs(FW.vapour.Rate - 8.4 * 1.14) < 0.02, string.format("镜头到瀑布跟前：水雾开着、足量（%.2f）", FW.vapour.Rate))
  check(FW.pollen.Enabled == false, "花粉离远了：关掉")
  local w0, lo, hi = FW.beam.Width1, 1e9, -1e9
  for _ = 1, 40 do
    R.run(0.05)
    lo, hi = math.min(lo, FW.beam.Width1), math.max(hi, FW.beam.Width1)
  end
  check(hi - lo > 0.5 and lo > 9.3 * 0.85 and hi < 9.3 * 1.15, string.format("泡沫带的宽窄在晃（%.2f ~ %.2f，原来 9.3）", lo, hi))
  local _ = w0
  setCam(1100, 700, 8)
  R.run(1)
  check(FW.vapour.Enabled == ((FW.foam.CFrame.Position - st.camCF.Position).Magnitude < 2200), "镜头到河谷另一头：照距离定开关")
  setCam(4000, 3000, 300)
  R.run(1)
  check(FW.vapour.Enabled == false and st.mist.on == 0, "飞到海上四五千格外：都关了")
end

print("④ 雨燕")
do
  setCam(-10, -229, 40)
  R.run(1)
  local n, far = 0, 0
  local folder = R.workspace:FindFirstChild("MistfallView")
  for _, p in ipairs(folder:GetChildren()) do
    if p.Name == "Swift" then
      n = n + 1
      local q = p.CFrame.Position
      if math.abs(q.X + 10) > 230 or math.abs(q.Z + 229) > 360 or q.Y < 80 or q.Y > 140 then far = far + 1 end
    end
  end
  check(n == 6 and st.birds.n == 6 and far == 0, string.format("六只在瀑布上空盘旋（%d 只，飞出圈的 %d）", n, far))
  local s0 = nil
  for _, p in ipairs(folder:GetChildren()) do if p.Name == "Swift" then s0 = p break end end
  local p0 = s0.CFrame.Position
  R.run(1)
  check((s0.CFrame.Position - p0).Magnitude > 5, string.format("在飞（一秒挪了 %.0f 格）", (s0.CFrame.Position - p0).Magnitude))
end

print("⑤ 倒树")
do
  local TR = Map.TREES
  check(#TR == 710 and FW.trees == 710, "710 棵，假的场景里每棵一个 T<编号> 模型")
  -- 找一棵小树、一棵椰树（离镜头不远）
  setCam(CX, CZ, 8)
  R.run(2.5)
  local function pick(kind, skip)
    local best, bd = nil, 1e9
    for _, t in ipairs(TR) do
      if t.k == kind and not (skip and skip[t.id]) then
        local d = (t.x - CX) ^ 2 + (t.z - CZ) ^ 2
        if d < bd then best, bd = t, d end
      end
    end
    return best
  end
  local function model(id)
    for _, d in ipairs(FW.world:GetDescendants()) do if d.Name == "T" .. id then return d end end
  end
  local function snap(m)
    local t = {}
    for _, p in ipairs(m:GetChildren()) do t[p] = p.CFrame end
    return t
  end
  local t1 = pick("sapling")
  local m1 = model(t1.id)
  local orig1 = snap(m1)
  -- 服务器：车往东撞倒它
  G.treeFell(G.Map.TREES[t1.id], 1, 0, "veh")
  R.run(0.3)
  check(C.treeIsDown(t1.id) == true, "服务器说倒了：本机记着")
  local state, age, yaw = C.plantState(t1.id)
  check(state == "down" and age < 1 and math.abs(yaw - math.pi / 2) < 0.01, string.format("G.plantState：倒着、往东（方位 %.2f）", yaw or -9))
  -- 倒到一半：零件已经动了、还没到底
  R.run(0.5)
  local crown
  for _, p in ipairs(m1:GetChildren()) do if p.Name == "Spray" then crown = p end end
  local midY = crown.CFrame.Position.Y
  R.run(1.6)
  local endP = crown.CFrame.Position
  local top0 = orig1[crown].Position
  check(midY < top0.Y - 0.5 and midY > endP.Y + 1, string.format("慢慢倒下去（树梢原来高 %.1f、倒到一半 %.1f、倒完 %.1f）", top0.Y, midY, endP.Y))
  check(endP.X - t1.x > t1.h * 0.7 and math.abs(endP.Z - t1.z) < 3 and endP.Y - t1.y < t1.h * 0.4, string.format("整棵往东躺在地上（树梢在树根东边 %.1f 格、离地 %.1f 格；树高 %.1f）", endP.X - t1.x, endP.Y - Map.height(endP.X, endP.Z), t1.h))
  -- 每个零件离树根的距离不变（是绕树根转的，没散架）
  local worst = 0
  for p, cf0 in pairs(orig1) do
    local b = V3(t1.x, t1.y, t1.z)
    worst = math.max(worst, math.abs((p.CFrame.Position - b).Magnitude - (cf0.Position - b).Magnitude))
  end
  check(worst < 0.01, string.format("零件离树根的距离没变（最多差 %.4f 格）", worst))
  check(st.trees.down == 1, "记着倒了 1 棵")
  -- 自己的车撞上：本机先倒，再告诉服务器
  local t2 = pick("palm")
  local m2 = model(t2.id)
  local orig2 = snap(m2)
  R.as("client", function() C.treeKnock(Map.TREES[t2.id], V3(0, 0, -1), "veh") end)
  R.run(2.5)
  check(C.treeIsDown(t2.id) == true, "自己撞的椰树：本机马上记倒")
  local stem
  for _, p in ipairs(m2:GetChildren()) do if p.Name == "Spray" then stem = p end end
  check(t2.z - stem.CFrame.Position.Z > t2.h * 0.6, string.format("往北倒下去了（树梢在树根北边 %.1f 格）", t2.z - stem.CFrame.Position.Z))
  -- 走远了卸掉又送回来（换了一个新的模型，立着的）：半秒内照样摆成倒着的
  local cell = m1.Parent
  m1:Destroy()
  R.run(0.2)
  local m1b = R.Instance.new("Model")
  m1b.Name = "T" .. t1.id
  local parts = {}
  for p, cf0 in pairs(orig1) do
    local q = R.Instance.new("Part")
    q.Name = p.Name
    q.Size = V3(2, 2, 2)
    q.CFrame = cf0
    q.Anchored = true
    q.Parent = m1b
    parts[q] = cf0
  end
  m1b.Parent = cell
  R.run(1.2)
  local moved = 0
  for q, cf0 in pairs(parts) do if (q.CFrame.Position - cf0.Position).Magnitude > 1 then moved = moved + 1 end end
  check(moved >= 2, "树的模型重新送到（立着的）：本机又摆成倒着的（挪了 " .. moved .. " 个零件）")
  -- 后进来的人：照属性 TreesDown 直接摆（不播倒下去那一下）
  local t3 = pick("sapling", { [t1.id] = true })
  local m3 = model(t3.id)
  local orig3 = snap(m3)
  G.treeFell(G.Map.TREES[t3.id], 0, 1, "veh")
  R.run(1.3)   -- 等服务器把属性写上
  local attr = R.workspace:GetAttribute("TreesDown")
  check(type(attr) == "string" and attr:find(tostring(t3.id) .. ":", 1, true) ~= nil, "属性 TreesDown 里有它（" .. tostring(attr) .. "）")
  -- 本机假装刚进服：把记着的清掉，照属性补
  R.as("client", function() C.onTreeFx({ k = "treeReset" }) end)
  R.run(0.2)
  check(C.treeIsDown(t3.id) == false and st.trees.down == 0, "本机清掉了（假装刚进服）")
  local back = 0
  for p, cf0 in pairs(orig3) do if (p.CFrame.Position - cf0.Position).Magnitude < 1e-3 then back = back + 1 end end
  check(back == 3, "清掉的时候零件立回了原位")
  R.workspace:SetAttribute("TreesDown", attr .. ",")   -- 动一下属性：触发本机照它补
  R.run(2.2)
  check(C.treeIsDown(t3.id) == true and C.treeIsDown(t1.id) == true and C.treeIsDown(t2.id) == false, "照属性补上了（服务器记着的两棵；自己撞的那棵服务器没认——人不在车里）")
  local sp3
  for _, p in ipairs(m3:GetChildren()) do if p.Name == "Spray" then sp3 = p end end
  check(sp3.CFrame.Position.Z - t3.z > t3.h * 0.7, "直接摆成倒着的（往南）")
  -- 新一局：服务器发 treeReset，全部立回去
  G.emit("roundStart")
  R.run(1.5)
  check(st.trees.down == 0 and C.treeIsDown(t3.id) == false, "新一局：本机都立回去了")
  local off = 0
  for p, cf0 in pairs(orig3) do if (p.CFrame.Position - cf0.Position).Magnitude > 1e-3 then off = off + 1 end end
  for p, cf0 in pairs(orig2) do if (p.CFrame.Position - cf0.Position).Magnitude > 1e-3 then off = off + 1 end end
  check(off == 0, "零件回到原位（一格不差）")
end

print("⑥ 河水声、瀑布声")
do
  local f1 = FW.meta.falls[1]
  -- 河边
  local wx, wz
  for x = -400, 400, 8 do
    if Map.terrain(x, 100) < -1 then wx, wz = x, 100 break end
  end
  check(wx ~= nil, "找得到一段河")
  setCam(wx - 20, wz, 6)
  R.run(4)
  local RV, FA = st.river, st.falls
  check(RV.a ~= nil and RV.a.IsPlaying and RV.a.Volume > 0.2, string.format("河边：水声在放（音量 %.2f）", RV.a and RV.a.Volume or 0))
  setCam(f1[1] + 30, f1[3] + 40, 10)
  R.run(4)
  check(FA.a ~= nil and FA.a.IsPlaying and FA.a.Volume > 0.3, string.format("瀑布跟前：轰响在放（音量 %.2f）", FA.a and FA.a.Volume or 0))
  setCam(4000, 3000, 600)
  R.run(5)
  check(not RV.a.IsPlaying and not FA.a.IsPlaying, "飞到远处：都停了")
end

print("⑦ 地形核对")
do
  local World = G.World
  local MT = R.require(RS:FindFirstChild("MistfallTerrain"))
  local hit, n = World.bakeCheck(function(x, z) return MT.height(x, z) end)
  check(n >= 10 and hit == n, string.format("地形是对的：%d 处全对上", n))
  local h2, n2 = World.bakeCheck(function() return nil end)
  check(h2 == 0 and n2 == n, "地形没写进去（射线打不到）：一处都对不上")
  local h3 = World.bakeCheck(function(x, z) return MT.height(x, z) + 20 end)
  check(h3 == 0, "地形没往下挪（还是 codex 原来的高度，差 20 格）：对不上")
  local h4 = World.bakeCheck(function(x, z) return MT.height(x, z) + 2 end)
  check(h4 == n, "体素比高度函数高低差两三格（引擎自己的平滑）：照样算对")
  local k = 0
  local h5 = World.bakeCheck(function(x, z)
    k = k + 1
    if k % 2 == 0 then error("射线出错") end
    return MT.height(x, z)
  end)
  check(h5 < math.ceil(n * 0.7), string.format("一半的射线出错：%d / %d，不够七成，按没烘好办", h5, n))
end

print("⑧ 没有报错")
check(st.err == nil, "MistfallView 每帧没有出过错（" .. tostring(st.err) .. "）")
T.summary()

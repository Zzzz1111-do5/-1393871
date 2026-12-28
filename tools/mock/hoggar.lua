-- 阿哈加尔第三版（纯沙丘 + 摆上去的大石头、仙人掌、枯树；12-01 夜）开服：python3 tools/mock/run.py tools/mock/hoggar.lua [rocks=1 假装导入过 rocks.glb]
--   ① 开服定阿哈加尔：两边什么都不盖、没有房子；交战区（8 × 8 公里）边上没有墙（12-06 照战雷拆了：出了界读秒，Armor.lua）
--   ② 大石头：交战区和界外 2600 格以内的（q.col）都有碰撞体（没导入模型是圆球、看得见；导入了是中档的网格、全透明），挡车、挡射线；
--      再远的岩体（整张图零星的）不摆碰撞（只在客户端画）
--   ③ 仙人掌、枯树撞得倒（Trees.lua）；④ 体素只写交战区那一块、写成一层壳、和地形函数同一张面；⑤ 没有报错
--   地图数据本身（出生点 / 据点的坡度、石头 / 树的分布）在 tools/mock/hoggarmap.lua（不开服，几秒）
local T = dofile(MOCK_DIR .. "/common.lua")
pcall(function() io.stdout:setvbuf("line") end)
local R = T.R
local check = T.check
local V3 = R.Vector3.new
local ROCKS = TEST_ARGS:match("rocks=1") ~= nil

T.wtMode = true
T.mapName = "hoggar"
R.voxelLog = {}
if ROCKS then
  -- 假装导入过 models/rocks/rocks.glb：零件放在 Workspace（开服时 Imports.lua 收进 ReplicatedStorage.Imported.Rocks.<键>）
  local RSx = R.services.ReplicatedStorage
  T.preBoot = function()
    local RM = R.require(RSx:FindFirstChild("RockMeta"))
    local m = R.Instance.new("Model")
    m.Name = "rocks"
    for _, d in pairs(RM) do
      for tag, L in pairs(d.lods) do
        local p = R.Instance.new("MeshPart")
        p.Name = "P_" .. d.key .. "__" .. tag
        p.Size = V3(L.s[1], L.s[2], L.s[3]) * 0.28
        p.Parent = m
      end
    end
    m.Parent = R.workspace
  end
end
local G = T.boot()
G.fortsHold = true
G.navyNoAI = true
G.aiVehOff = true
G.Config.Bots.minPerTeam = 0
T.runUntil(function() return G.worldReady end, 900)
local Map = G.Map
print("① 开服")
check(G.mapId == "hoggar" and Map.HOGGAR == true and Map.SIMPLE == true, "开的是阿哈加尔（" .. tostring(G.mapId) .. "）")
check(G.fobParts and (G.fobParts.atk or 0) == 0 and (G.fobParts.def or 0) == 0, "两边不盖基地、跑道")
local sc = R.workspace:FindFirstChild("Map") and R.workspace.Map:FindFirstChild("Scenery")
local sf = sc and sc:FindFirstChild("Hoggar")
check(sf ~= nil, "阿哈加尔的东西都在 Map.Scenery.Hoggar 里")
check(#Map.BLD == 0 and (sf == nil or sf:FindFirstChild("Buildings") == nil), "没有房子")
local wf = sf and sf:FindFirstChild("Bounds")
check(wf == nil or #wf:GetChildren() == 0, "交战区边上没有墙（照战雷：出了界读秒）")
check(Map.ZONE == 11200, "交战区 8 × 8 公里（界在 ±" .. tostring(Map.ZONE) .. "）")

print("② 大石头")
local rf = sf and sf:FindFirstChild("Rocks")
local st = G.hoggarRocks and G.hoggarRocks() or {}
local nP, solid, vis = 0, 0, 0
local byId = {}
for _, p in ipairs(rf and rf:GetChildren() or {}) do
  nP = nP + 1
  if p.CanCollide and p.Anchored then solid = solid + 1 end
  if p.Transparency < 0.5 then vis = vis + 1 end
  local id = tonumber(p.Name:match("^Rock_(%d+)$"))
  if id then byId[id] = p end
end
local have, nCol, farHave = 0, 0, 0
for _, q in ipairs(Map.ROCKS) do
  if q.col then
    nCol = nCol + 1
    if byId[q.id] then have = have + 1 end
  elseif byId[q.id] then farHave = farHave + 1 end
end
check(have == nCol and farHave == 0 and solid == nP, string.format("交战区和界外一圈的石头都有碰撞体（%d / %d，零件 %d 块都挡车），远处的岩体没有（%d，一共 %d 块石头）", have, nCol, nP, farHave, #Map.ROCKS))
if ROCKS then
  check(st.mesh == nCol and st.ball == 0 and vis == 0, string.format("导入了模型：碰撞体是网格、全透明（网格 %s、圆球 %s、看得见的 %d）", tostring(st.mesh), tostring(st.ball), vis))
  check(R.workspace:GetAttribute("HoggarRocks") == "mesh", "告诉客户端：石头要它画（HoggarRocks = mesh）")
  -- 大小、位置照 RockMeta：包围盒中心 = 石头的位置 + 转过以后的偏移
  local RM = R.require(R.services.ReplicatedStorage:FindFirstChild("RockMeta"))
  local bad = 0
  for _, q in ipairs(Map.ROCKS) do
    local p = byId[q.id]
    if p then
      local L = RM[q.k].lods.M
      local want = (R.CFrame.new(q.x, q.y, q.z) * R.CFrame.Angles(0, q.yaw, 0)):PointToWorldSpace(V3(L.c[1], L.c[2], L.c[3]) * q.s)
      if (p.CFrame.Position - want).Magnitude > 0.05 or math.abs(p.Size.X - L.s[1] * q.s) > 0.05 or math.abs(p.Size.Y - L.s[2] * q.s) > 0.05 then bad = bad + 1 end
    end
  end
  check(bad == 0, "碰撞体的位置、大小照 RockMeta（不对的 " .. bad .. " 块）")
else
  -- 12-28：体素那一块里的石头长在地形里（照扫描的高度图写体素），圆球只当碰撞体、看不见；外面的还是看得见的圆球
  local inVox = 0
  for _, q in ipairs(Map.ROCKS) do if q.col ~= false and Map.rockInVox(q) then inVox = inVox + 1 end end
  check(st.ball == nCol and st.mesh == 0 and Map.rockVoxOn == true and vis >= nCol - inVox and vis < nCol, string.format("没导入模型：圆球当碰撞体 %s 个（长在地形里的 %d 个看不见、外面的看得见 %d 个）", tostring(st.ball), inVox, vis))
  check(R.workspace:GetAttribute("HoggarRocks") == "ball", "告诉客户端：不用它画（HoggarRocks = ball）")
end
do
  -- 一块大的：从旁边水平打一条射线过去，被挡住
  local big = nil
  for _, q in ipairs(Map.ROCKS) do if q.k == "butte" and q.s > 1.2 and q.col then big = q break end end
  if big then
    local o = V3(big.x - big.r - 200, big.gy + math.min(12, big.h * 0.4), big.z)
    local hit = R.castRay and R.castRay(o, V3(big.r * 2 + 400, 0, 0))
    check(hit ~= nil and hit.Instance ~= nil and tostring(hit.Instance.Name):match("^Rock_") ~= nil, "射线打得到石头（" .. tostring(hit and hit.Instance and hit.Instance.Name) .. "）")
  end
end

print("③ 仙人掌、枯树")
check(#Map.TREES > 500, "有 " .. #Map.TREES .. " 棵")
do
  local t1 = Map.TREES[1]
  check(G.treeFell ~= nil and G.treeFell(t1, 1, 0, "test") == true and G.treeIsDown(t1.id), "撞得倒（G.treeFell → treeIsDown）")
end

print("④ 体素")
check(Map.chunkKind(30000, 30000) == "none" and Map.chunkKind(-1024, 2048) == "relief", "只写交战区那一块（±10240）")
do
  local n, lo, hi = 0, 1e9, -1e9
  for _, v in ipairs(R.voxelLog or {}) do
    n = n + 1
    if v.y0 then lo, hi = math.min(lo, v.y0), math.max(hi, v.y1 or v.y0) end
  end
  print(string.format("   开服前写了 %d 次体素", n))
  local bad = 0
  for i = 1, 200 do
    local x, z = (i * 7919 % 16000) - 8000, (i * 104729 % 16000) - 8000
    if math.abs(Map.voxelHeight(x, z) - Map.HT.natural(x, z, 0)) > 1e-6 then bad = bad + 1 end
  end
  check(bad == 0, "体素的高度就是地形函数（沙丘地块）")
end
for _, p in ipairs(Map.POINTS) do
  check(type(p.y) == "number" and math.abs(p.y - Map.height(p.x, p.z)) < 1e-6, string.format("据点 %s 地面高 %.1f", p.id, p.y or -1))
end

print("⑤ 报错")
local errs = R.errors or {}
check(#errs == 0, "没有报错（" .. #errs .. "）" .. (errs[1] and ("：" .. tostring(errs[1]):sub(1, 500)) or ""))
if T.fails > 0 then TEST_CODE = 1 end
print(T.fails == 0 and "全部通过" or ("不对 " .. T.fails .. " 条"))

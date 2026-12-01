-- 阿哈加尔（MapHoggar.lua，用户 12-01「根据阿哈加尔山做一个坦克战的地图」）：python3 tools/mock/run.py tools/mock/hoggar.lua
--   ① 开服定阿哈加尔：两边主基地、房子（编号齐）、交战区四周的墙；② 树、岩柱、据点高度；③ 高度：谷外岩柱有高、谷里没有；④ 没有报错
local T = dofile(MOCK_DIR .. "/common.lua")
local R = T.R
local check = T.check

T.wtMode = true
T.mapName = "hoggar"
R.voxelLog = {}
local G = T.boot()
G.fortsHold = true
G.navyNoAI = true
G.aiVehOff = true
G.Config.Bots.minPerTeam = 0
T.runUntil(function() return G.worldReady end, 900)
local Map = G.Map
print("① 开服")
check(G.mapId == "hoggar" and Map.HOGGAR == true, "开的是阿哈加尔（" .. tostring(G.mapId) .. "）")
check(G.fobParts and G.fobParts.atk ~= nil and G.fobParts.def ~= nil, "两边主基地（带跑道）都建了")
local sc = R.workspace:FindFirstChild("Map") and R.workspace.Map:FindFirstChild("Scenery")
local sf = sc and sc:FindFirstChild("Hoggar")
check(sf ~= nil, "阿哈加尔的东西都在 Map.Scenery.Hoggar 里")
local nb = 0
if sf and sf:FindFirstChild("Buildings") then
  for _, m in ipairs(sf.Buildings:GetChildren()) do
    if m:GetAttribute("CityIdx") then nb = nb + 1 end
  end
end
local kinds = {}
for _, b in ipairs(Map.BLD) do kinds[b.k] = (kinds[b.k] or 0) + 1 end
local ks = {}
for k, n in pairs(kinds) do table.insert(ks, k .. " " .. n) end
table.sort(ks)
print("   房子：" .. table.concat(ks, "、"))
check(#Map.BLD > 80 and nb == #Map.BLD, string.format("房子都盖了、都带编号（%d / %d 座）", nb, #Map.BLD))
check((kinds.mosque or 0) == 1 and (kinds.minaret or 0) == 1 and (kinds.wall or 0) == 5 and (kinds.tower or 0) == 4, "清真寺、宣礼塔、老堡的墙和堡楼都在")
print("② 树、岩柱、据点")
local tk = {}
for _, t in ipairs(Map.TREES) do tk[t.k] = (tk[t.k] or 0) + 1 end
print(string.format("   树 %d 棵（椰枣 %d、金合欢 %d、枯树 %d、灌木 %d）", #Map.TREES, tk.palm or 0, tk.oak or 0, tk.deadfir or 0, (tk.dshrub or 0) + (tk.cshrub or 0)))
check(#Map.TREES > 700 and #Map.TREES < 2500 and (tk.palm or 0) > 150, "树一千来棵、椰枣树成林")
check(Map.HT ~= nil and Map.HT.MAXH > 600, "65 公里雕刻地形（HoggarTerrain）在，最高 " .. tostring(Map.HT and Map.HT.MAXH))
for _, p in ipairs(Map.POINTS) do
  check(type(p.y) == "number" and p.y > 0 and p.y < 300, string.format("据点 %s（%s）地面高 %.1f", p.id, p.name, p.y or -1))
end
print("③ 高度")
check(Map.MAXH >= Map.HT.MAXH, "最高地形（MAXH " .. Map.MAXH .. "）")
local inValley = Map.height(0, 0)
check(inValley > 0 and inValley < 120, string.format("土堡村地面 %.1f", inValley))
-- 外面（客户端网格那一片）有起伏：沙丘、台地、火山高原……不是一片平地
local s, s2, n, lo, hi = 0, 0, 0, 1e9, -1e9
for i = 0, 29 do
  for k = 0, 29 do
    local x, z = -87000 + i * 6000 + 1234, -87000 + k * 6000 + 777
    local h = Map.height(x, z)
    s, s2, n = s + h, s2 + h * h, n + 1
    lo, hi = math.min(lo, h), math.max(hi, h)
  end
end
local sd = math.sqrt(math.max(0, s2 / n - (s / n) ^ 2))
check(sd > 40 and lo > -30 and hi < Map.MAXH, string.format("全图 900 个点：高 %.0f～%.0f，起伏（标准差）%.0f 格", lo, hi, sd))
check(Map.chunkKind(30000, 30000) == "none", "体素那一块外面的块不写（客户端网格）")
check(Map.chunkKind(-1024, 2048) ~= "none", "坦克战场里的块写体素")
check(Map.inCore(0, 0) and not Map.inCore(7000, 0) and not Map.inCore(0, 15000), "体素那一块：x ±6144、z ±14336")
print("④ 材质")
local m1 = Map.material(0, 300, Map.height(0, 300), 0)
print("   河床那一点的材质：" .. tostring(m1))
local ok = T.summary and T.summary() or nil

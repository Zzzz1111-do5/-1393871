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
-- 12-01「不要搞军事基地了」「算了不要机场了」：两边什么都不盖
check(G.fobParts and (G.fobParts.atk or 0) == 0 and (G.fobParts.def or 0) == 0, "两边不盖基地、跑道（零件 " .. tostring(G.fobParts and G.fobParts.atk) .. " / " .. tostring(G.fobParts and G.fobParts.def) .. "）")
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
check(Map.inCore(0, 0) and Map.inCore(9000, -9000) and not Map.inCore(11000, 0) and not Map.inCore(0, 11000), "体素那一块：±10240")
-- 12-01「坦克交战区做到6km x6km」：墙围成 6 × 6 公里（±8400 上下）；出生点、据点、路都在墙里
print("③b 交战区 6 × 6 公里")
local bx0, bx1, bz0, bz1 = 1e9, -1e9, 1e9, -1e9
local wf = sf and sf:FindFirstChild("Bounds")
local nW = 0
for _, w in ipairs(wf and wf:GetChildren() or {}) do
  local p = w.CFrame.Position
  nW = nW + 1
  bx0, bx1, bz0, bz1 = math.min(bx0, p.X), math.max(bx1, p.X), math.min(bz0, p.Z), math.max(bz1, p.Z)
end
print(string.format("   墙 %d 段：x %.0f～%.0f、z %.0f～%.0f（%.1f × %.1f 公里）", nW, bx0, bx1, bz0, bz1, (bx1 - bx0) / 2800, (bz1 - bz0) / 2800))
check(nW > 40 and bx1 - bx0 > 16000 and bx1 - bx0 < 17600 and bz1 - bz0 > 16000 and bz1 - bz0 < 17600, "四周的墙围成 6 × 6 公里上下")
local topY = -1e9
for _, w in ipairs(wf and wf:GetChildren() or {}) do topY = math.max(topY, w.CFrame.Position.Y + w.Size.Y / 2) end
check(topY < 1300, string.format("墙只到离地一千来格（顶 %.0f）：天上没有墙", topY))
local function inZone(x, z) return Map.valleyD(x, z) < 0.95 end
local allIn = true
for _, B in pairs(Map.BASES) do
  for _, q in ipairs({ B.spawn, B.motor, B.heli, B.airSpawn }) do
    if not inZone(q.x, q.z) then allIn = false print("   墙外：基地 " .. B.side .. string.format(" (%.0f, %.0f)", q.x, q.z)) end
  end
end
for _, pt in ipairs(Map.POINTS) do if not inZone(pt.x, pt.z) then allIn = false print("   墙外：据点 " .. pt.id) end end
for _, sg in ipairs(Map.SEGS) do
  if not inZone(sg[1], sg[2]) or not inZone(sg[3], sg[4]) then allIn = false print(string.format("   墙外：路 (%.0f, %.0f)", sg[1], sg[2])) end
end
check(allIn, "出生点、据点、路都在墙里")
local spanX, spanZ = 0, 0
for _, a in ipairs(Map.POINTS) do
  for _, b in ipairs(Map.POINTS) do
    spanX, spanZ = math.max(spanX, math.abs(a.x - b.x)), math.max(spanZ, math.abs(a.z - b.z))
  end
end
check(spanX > 7000 and spanZ > 6000, string.format("据点摊开了（东西 %.0f、南北 %.0f 格）", spanX, spanZ))
check(math.abs(Map.BASES.atk.z - Map.BASES.def.z) > 14000, "两边出生点相距五公里以上（" .. math.abs(Map.BASES.atk.z - Map.BASES.def.z) .. " 格）")
-- 交战区里不是一张平桌子：矮梁、缓起伏（每 200 格一个点，高差的标准差、最高最低）
local zs, zs2, zn, zlo, zhi = 0, 0, 0, 1e9, -1e9
for x = -7000, 7000, 200 do
  for z = -6000, 6000, 200 do
    local h = Map.height(x, z)
    zs, zs2, zn = zs + h, zs2 + h * h, zn + 1
    zlo, zhi = math.min(zlo, h), math.max(zhi, h)
  end
end
local zsd = math.sqrt(math.max(0, zs2 / zn - (zs / zn) ^ 2))
print(string.format("   交战区里：高 %.0f～%.0f，起伏（标准差）%.1f 格", zlo, zhi, zsd))
check(zsd > 8 and zhi - zlo > 60, "交战区里有起伏（矮梁、缓坡、山包）")
print("④ 材质")
local m1 = Map.material(0, 300, Map.height(0, 300), 0)
print("   河床那一点的材质：" .. tostring(m1))
local ok = T.summary and T.summary() or nil

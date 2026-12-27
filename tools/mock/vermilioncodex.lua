-- 《赤桥雪谷》用 codex 的 Roblox 工程时（模拟器）：python3 tools/mock/run.py tools/mock/vermilioncodex.lua
--   12-19 晚用户「codex 直接做了一个 roblox 版本的，你直接沿用那个吧」：地点文件拿 codex 的 VermilionPass_Ready.rbxl 当底并出来
--   （tools/build.luau codex=…）。这里照那个文件的样子搭一份假的（Workspace.VermilionPass：每一件一个模型 + Trim 里一份细件，
--   名字同 VermilionMeta；林子按 350 格一格分模型；workspace 属性 VpCodex），再搭一份 codex 的客户端脚本造出来的东西
--   （workspace.VermilionPass_ClientArt：Settlements 里一座房子一块 VPB<第几件>、Bridges 三块、Woodland 一格一组、Landscape）：
--   ① 地图模块：体素只写到 ±5632（谷外是 codex 的雪山）、地形版本另算；铺着的那层地表（Map.skinTop）
--   ② 服务器：每一件按名字对上 codex 的两组零件；不摆导入的网格、碰撞体透明；不报「没导入」
--   ③ 房子炸塌：codex 那两组零件收进 ServerStorage、VpBldDown 写上；新一局放回去
--   ④ 桥炸断：同上（VpBridgeDown）；修好放回去
--   ⑤ 弹坑：谷里不挖体素、只记焦痕
--   ⑥ 客户端：不画自己的树 / 林块 / 雪山（HoggarFar 只管体素那一块里的替身）；地表铺上了（G.groundSkin）、车落在它上面、
--      履带印 / 弹着点 / 焦痕落在它上面；告诉 codex 的脚本树画多远（VpDetailK）；VpLandLift 能调
--   ⑦ 倒树：零件拼的那一棵、高精度的那一棵都绕树根倒；灌木压扁；电线杆同树；那一格重新送来 / 重新种了补上；新一局立回去
--   ⑧ 房子塌了 / 桥断了：那一座的高精度模型从场景里拿掉，复原放回去
--   ⑧b 小地图：没导入 vermilion_map.glb 时，Studio 里用内嵌的那张地表图（VP_Source.Minimap）；live=1（当成上线的游戏）不用
--   ⑨ 没有报错
local T = dofile(MOCK_DIR .. "/common.lua")
pcall(function() io.stdout:setvbuf("line") end)
local R = T.R
local check = T.check
local V3, CF = R.Vector3.new, R.CFrame.new
local VER = "vp100f-c"
local LIVE = TEST_ARGS:match("live=1") ~= nil
if LIVE then R.notStudio = true end
local function b64(s)
  local abc = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
  local out = {}
  for i = 1, #s, 3 do
    local a, b, c = string.byte(s, i, i + 2)
    local v = a * 65536 + (b or 0) * 256 + (c or 0)
    out[#out + 1] = string.sub(abc, (v >> 18) + 1, (v >> 18) + 1) .. string.sub(abc, ((v >> 12) & 63) + 1, ((v >> 12) & 63) + 1)
      .. (b and string.sub(abc, ((v >> 6) & 63) + 1, ((v >> 6) & 63) + 1) or "=") .. (c and string.sub(abc, (v & 63) + 1, (v & 63) + 1) or "=")
  end
  return table.concat(out)
end

T.wtMode = true
T.mapName = "vermilion"
R.workspace:SetAttribute("VpCodex", true)
R.workspace.Terrain:SetAttribute("Baked", "vermilion|" .. VER)
local CFOLD = { bridge = "Bridges", town = "Village", farm = "Farm", works = "Works", road = "Roadside", cover = "Cover", depot = "Spawns", flag = "Objectives" }
local CELLW = 350
local function cellName(x, z) return math.floor(x / CELLW) .. "_" .. math.floor(-z / CELLW) end
local fake = { cells = {}, nObj = 0, nTrim = 0 }
local function part(parent, name, x, y, z, sx, sy, sz)
  local p = R.Instance.new("Part")
  p.Name = name
  p.Anchored = true
  p.CanCollide, p.CanQuery, p.CanTouch = false, false, false
  p.Size = V3(sx, sy, sz)
  p.CFrame = CF(x, y, z)
  p.Parent = parent
  return p
end
-- 一格林子：这一格里每棵树两个零件（树干、树冠；灌木一个）、电线杆五个（杆、横担、三个瓷瓶），都直接挂在格的模型下面
local function fakeCell(Map, woods, cx, cj)
  local name = cx .. "_" .. cj
  if woods:FindFirstChild(name) then return woods:FindFirstChild(name) end
  local m = R.Instance.new("Model")
  m.Name = name
  local fv = R.Instance.new("StringValue")
  fv.Name = "Field"
  fv.Value = "x"
  fv.Parent = m
  local x0, z1 = cx * CELLW, -cj * CELLW
  local n = 0
  for _, t in ipairs(Map.treesNear(x0 + CELLW / 2, z1 - CELLW / 2, CELLW)) do
    if cellName(t.x, t.z) == name then
      n = n + 1
      if t.fam == "bush" then
        part(m, "leaf", t.x, t.y + t.h / 2, t.z, t.h, t.h, t.h)
      elseif t.fam == "pole" then
        part(m, "timber", t.x, t.y + 15, t.z, 0.9, 30, 0.9)
        part(m, "oak", t.x, t.y + 28, t.z, 11.8, 0.8, 0.7)
        for _, o in ipairs({ -3.6, 0, 3.6 }) do part(m, "glass", t.x + o * math.cos(t.yaw), t.y + 29, t.z - o * math.sin(t.yaw), 0.5, 1, 0.5) end
      else
        part(m, "trunk", t.x, t.y + t.h * 0.25, t.z, 1.2, t.h * 0.5, 1.2)
        part(m, "crown", t.x + 0.6, t.y + t.h * 0.7, t.z - 0.4, t.h * 0.3, t.h * 0.6, t.h * 0.3)
      end
    end
  end
  m.Parent = woods
  fake.cells[name] = n
  return m
end
T.preBoot = function()
  local RSx = R.services.ReplicatedStorage
  local META = R.require(RSx:FindFirstChild("VermilionMeta"))
  local vp = R.Instance.new("Model")
  vp.Name = "VermilionPass"
  local folders = {}
  local function fold(name)
    if not folders[name] then
      local f = R.Instance.new("Folder")
      f.Name = name
      f.Parent = vp
      folders[name] = f
    end
    return folders[name]
  end
  fold("Trim") fold("Forest") fold("Alpine skyline")
  for oi, o in ipairs(META.objs) do
    -- codex 的零件版里「Wires and milestones」只有 5 件有同名模型（细件有 13 件）：这里也照样只给前 5 件
    local skip = o.k == "road" and not (string.sub(o.n, 1, 2) == "00" or string.sub(o.n, 1, 2) == "01" or string.sub(o.n, 1, 2) == "02")
    if not skip then
      local m = R.Instance.new("Model")
      m.Name = o.n
      local c = o.c[1]
      part(m, "wall", c and c[2] or 0, c and c[3] or 0, c and c[4] or 0, 6, 6, 6)
      m.Parent = fold(CFOLD[o.k])
      fake.nObj = fake.nObj + 1
      local tm = R.Instance.new("Model")
      tm.Name = CFOLD[o.k] .. " | " .. o.n
      part(tm, "frame", c and c[2] or 0, (c and c[3] or 0) + 4, c and c[4] or 0, 1, 1, 1)
      tm.Parent = folders.Trim
      fake.nTrim = fake.nTrim + 1
    end
  end
  vp.Parent = R.workspace
  -- 内嵌的小地图（真的是 4 × 4 张 256²；这里 2² 一张，没压过——模拟器解不了 Zstd），分两段存（同 codex 存长串的办法）
  local src = R.Instance.new("Folder")
  src.Name = "VP_Source"
  local raw = "VPMM" .. string.pack("<HH", 4, 2) .. string.rep("\200\150\100\255", 16 * 4)
  local enc = b64(raw)
  local mm = R.Instance.new("Folder")
  mm.Name = "Minimap"
  for i, seg in ipairs({ string.sub(enc, 1, 100), string.sub(enc, 101) }) do
    local v = R.Instance.new("StringValue")
    v.Name = tostring(i)
    v.Value = seg
    v.Parent = mm
  end
  mm.Parent = src
  src.Parent = RSx
end
local G = T.boot()
G.fortsHold = true
G.navyNoAI = true
G.aiVehOff = true
G.Config.Bots.minPerTeam = 0
T.runUntil(function() return G.worldReady end, 900)
local RS = R.services.ReplicatedStorage
local SS = R.services.ServerStorage
local Map = G.Map
local META = R.require(RS:FindFirstChild("VermilionMeta"))
local vp = R.workspace:FindFirstChild("VermilionPass")

print("① 地图模块")
check(Map.CODEX == true and Map.TERRAIN_VER == VER, "认出用的是 codex 的工程（Map.CODEX）；地形版本另算（" .. tostring(Map.TERRAIN_VER) .. "）")
check(G.terrainBaked == true, "地点文件里烘好了这一版的地形：开服不写")
check(Map.chunkKind(0, 0) == "relief" and Map.chunkKind(5376, 5376) == "relief" and Map.chunkKind(-5632, 0) == "relief" and Map.chunkKind(5632, 0) == "none" and Map.chunkKind(-5888, 0) == "none",
  "体素只写谷地那一块（±5632），再往外是 codex 的雪山，不写")
do
  local lb = Map.landBoxes()[1]
  check(lb[1] == -5632 and lb[4] == 5632 and Map.HT.CORE.x1 == 5632 and Map.COLL.z0 == -5632 and Map.farTol(5700, 0) == 60 and Map.farTol(5000, 0) == 0, "Map.landBoxes / COLL / 远处地形的那一块都是 ±5632")
  local top, margin = Map.skinTop(300, 900)
  check(top ~= nil and math.abs(top - (Map.terrain(300, 900) + 0.14)) < 1e-9 and margin == 0.14 and Map.skinTop(5700, 0) == nil and Map.skinCovers(300, 900), "铺着的那层地表：谷里比地形高 0.14 格，谷外没有")
end

print("② 服务器接到 codex 的零件上")
local info = G.vpInfo
check(G.vpCodex == true and R.workspace:GetAttribute("VpGround") == true, "服务器认出 Workspace.VermilionPass（G.vpCodex；VpGround = true）")
check(info ~= nil and info.objs == #META.objs and info.linked == fake.nObj, string.format("%d 件里 %d 件按名字对上了 codex 的零件（假的那份摆了 %d 件）", info and info.objs or -1, info and info.linked or -1, fake.nObj))
do
  local linked = G.vpLinked
  local two, bad, vis, mesh = 0, 0, 0, 0
  local st = R.workspace:FindFirstChild("VermilionStatic") or R.workspace
  for m, list in pairs(linked) do
    if #list == 2 then two = two + 1 end
    for _, e in ipairs(list) do
      if not e[1]:IsDescendantOf(vp) or e[2] == nil then bad = bad + 1 end
    end
    for _, c in ipairs(m:GetChildren()) do
      if c.Name == "Collision" then
        if c.Transparency ~= 1 or not c.CanCollide then vis = vis + 1 end
      elseif c.ClassName == "MeshPart" then mesh = mesh + 1 end
    end
    if m:GetAttribute("Imported") ~= true then bad = bad + 1 end
  end
  check(two == fake.nObj and bad == 0, string.format("每一件对上两组：<类> 文件夹里那一组 + Trim 里细的那一组（%d 件两组都有）", two))
  check(vis == 0 and mesh == 0 and info.meshes == 0, "自己的碰撞体都透明、照旧挡车挡弹；不摆导入的网格")
  local warned = false
  for _, w in ipairs(R.warnings or {}) do if string.find(w, "还没导入建筑的模型", 1, true) then warned = true end end
  check(not warned, "不报「还没导入建筑的模型」")
end

print("③ 房子炸塌")
R.run(1.5)
local blds = G.buildings or {}
do
  local b = nil
  for _, x in ipairs(blds) do
    local oi = x.m:GetAttribute("CityIdx")
    if oi and META.objs[oi].k == "town" and string.sub(META.objs[oi].n, 1, 4) == "home" and x.hp0 >= 700 then b = x break end
  end
  check(#blds == 193 and b ~= nil, string.format("Battle.lua 认出 %d 座能炸塌的；挑一座民房", #blds))
  if b then
    local oi = b.m:GetAttribute("CityIdx")
    local o = META.objs[oi]
    local a = vp.Village:FindFirstChild(o.n)
    local tr = vp.Trim:FindFirstChild("Village | " .. o.n)
    check(a ~= nil and tr ~= nil, "codex 那边这一座的两组零件都在（" .. o.n .. "）")
    local n = 0
    while not b.down and n < 12 do
      G.onExplode(b.center, { kind = "bomb", dmg = 1100, splash = 30 }, nil)
      n = n + 1
    end
    R.run(0.3)
    check(b.down and Map.BLD_DOWN[oi] == true, "塌了")
    check(a:IsDescendantOf(SS) and tr:IsDescendantOf(SS) and vp.Village:FindFirstChild(o.n) == nil, "codex 的两组零件收进了 ServerStorage（客户端上就没了）")
    check(R.workspace:GetAttribute("VpBldDown") == tostring(oi), "VpBldDown = " .. tostring(R.workspace:GetAttribute("VpBldDown")))
    fake.downOi = oi
    G.emit("roundStart")
    R.run(0.5)
    check(not b.down and a.Parent == vp.Village and tr.Parent == vp.Trim and (R.workspace:GetAttribute("VpBldDown") or "") == "", "新一局：放回去、VpBldDown 清空")
  end
end

print("④ 桥炸断")
local BR = G.vpBridges or {}
do
  local b = BR[2]
  local name = nil
  for _, o in ipairs(META.objs) do if o.k == "bridge" and string.sub(o.n, 1, 1) == "B" then name = o.n end end
  local a, tr = vp.Bridges:FindFirstChild(name), vp.Trim:FindFirstChild("Bridges | " .. name)
  check(b ~= nil and a ~= nil and tr ~= nil, "钢桥：codex 的两组零件都在（" .. tostring(name) .. "）")
  if b and a then
    check(G.vpBridgeCollapse(2, { team = "def", name = "测试" }) ~= false and b.down, "炸断")
    R.run(0.3)
    check(a:IsDescendantOf(SS) and tr:IsDescendantOf(SS) and R.workspace:GetAttribute("VpBridgeDown") == "2", "codex 的桥收进了 ServerStorage；VpBridgeDown = 2")
    G.vpBridgeRestore(2)
    R.run(0.3)
    check(not b.down and a.Parent == vp.Bridges and tr.Parent == vp.Trim and R.workspace:GetAttribute("VpBridgeDown") == "", "修好：放回去")
  end
end

print("⑤ 弹坑")
local spot
do
  local FD = R.require(RS:FindFirstChild("FortDefs"))
  local SRC = { team = "atk", name = "test" }
  for gx = -3000, 3000, 131 do
    for gz = -3000, 3000, 117 do
      local h = Map.height(gx, gz)
      if not spot and h > 8 and Map.slope(gx, gz) < 0.1 and not Map.bldAt(gx, gz, 40) and #Map.treesNear(gx, gz, 40) == 0 and not Map.onRoad(gx, gz) then spot = V3(gx, h, gz) end
    end
  end
  check(spot ~= nil, "找到一块开阔的草场")
  if spot then
    local c0, f0 = #G.craters, #R.terrainFills
    local _, n0 = G.scorchList()
    G.explode(spot + V3(0, 0.5, 0), FD.W.how155, SRC)
    R.run(1.2)
    local list, n1 = G.scorchList()
    local attr = R.workspace:GetAttribute("VpScorch")
    check(#G.craters == c0 and #R.terrainFills == f0, string.format("谷里炸一发 155：体素没挖（坑 %d → %d）", c0, #G.craters))
    check(n1 == n0 + 1 and #list >= 1 and math.abs(list[#list].x - spot.X) < 0.01 and type(attr) == "string" and string.match(attr, "^%d+:%d+:") ~= nil, "记了一笔焦痕（VpScorch = " .. tostring(attr) .. "）")
    G.emit("roundStart")
    R.run(0.3)
    local list3, n3 = G.scorchList()
    check(#list3 == 0 and n3 == 0 and (R.workspace:GetAttribute("VpScorch") or "") == "", "新一局：焦痕清掉")
  end
end

print("⑥ 客户端")
local me = T.join("P1", 9941, true)
T.runUntil(function() return G.round ~= nil and G.P[me] ~= nil end, 30)
local C = T.C
local CM = C.Map
local st = C.vpView
local CX = C.vpCodexView
local cam = R.workspace.CurrentCamera
local function setCam(x, z, up)
  local y = CM.height(x, z) + (up or 12)
  R.as("client", function() cam.CFrame = CF(x, y, z) end)
  st.camAt = V3(x, y, z)
  return V3(x, y, z)
end
-- 找一格（350 格的格）树多的、又有灌木的；再找一根电线杆所在的格
local woods = vp.Forest
local bestC, bestN = nil, 0
for cj = -6, 6 do
  for ci = -12, -4 do
    local list = CM.treesNear((ci + 0.5) * CELLW, -(cj + 0.5) * CELLW, 120)
    local nb, nt = 0, 0
    for _, t in ipairs(list) do if t.fam == "bush" then nb = nb + 1 elseif t.fam ~= "pole" then nt = nt + 1 end end
    if nb >= 2 and nt > bestN then bestC, bestN = { ci, cj }, nt end
  end
end
local cell = fakeCell(Map, woods, bestC[1], bestC[2])
local cp = setCam((bestC[1] + 0.5) * CELLW, -(bestC[2] + 0.5) * CELLW, 10)
print(string.format("   镜头在 (%.0f, %.0f, %.0f)：格 %s 里 %d 棵", cp.X, cp.Y, cp.Z, cell.Name, fake.cells[cell.Name]))
R.run(3)
check(st ~= nil and st.on == true and CX ~= nil and CX.on == true, "VermilionView 开着、认出是 codex 的地图")
T.runUntil(function() return st.mode ~= nil end, 30, 0.1)
check(st.mode == "codex", "画法是 codex 那一档（" .. tostring(st.mode) .. "）")
R.run(3)
do
  local f = R.workspace:FindFirstChild("VermilionView")
  local own = 0
  for _, p in ipairs(f and f:GetChildren() or {}) do
    if p.ClassName == "MeshPart" or p.Name == "Tree" or p.Name == "Rock" or p.Name == "Tile" or p.Name == "Mount" then own = own + 1 end
  end
  check(st.trees == 0 and st.rocks == 0 and st.tiles == 0 and st.far == 0 and st.mount == 0 and st.cells == 0 and own == 0, "自己的树、石头、远景林块、雪山一样都不画")
  local ft = C.farTiles
  check(ft ~= nil and ft.on == true, "告诉 HoggarFar：谷外不拼（G.farTiles）")
  if ft then
    check(ft.covers(8192, 0, 10240, 2048) == true and ft.covers(-30720, -30720, -28672, -28672) == true and ft.covers(5632, 0, 6144, 512) == true, "整格在体素那一块（±5632）外面的：不拼（codex 的雪山）")
    check(ft.covers(0, 0, 2048, 2048) == false and ft.covers(4096, 4096, 6144, 6144) == false and ft.covers(5120, 0, 6144, 1024) == false, "在那一块里面的、骑在边上的：照旧归 HoggarFar（体素没送到时垫替身）")
  end
  check(C.groundSkin == nil and st.ground == 0, "codex 的脚本还没把地表铺上：G.groundSkin 没有")
end
-- codex 的脚本造出来的东西（这里搭假的）
local art = R.Instance.new("Folder")
art.Name = "VermilionPass_ClientArt"
local function afold(name)
  local f = R.Instance.new("Folder")
  f.Name = name
  f.Parent = art
  return f
end
local aBr, aSet, aWood, aLand = afold("Bridges"), afold("Settlements"), afold("Woodland"), afold("Landscape")
afold("Alps")
R.as("client", function()
  for _, D in ipairs(CM.BRIDGES) do part(aBr, "VPX000" .. D.i, 0, D.y, D.z, 400, 60, 70) end
  for oi, o in ipairs(META.objs) do
    if o.b then part(aSet, string.format("VPB%04d", oi), o.b[1], o.b[2] + o.b[6] / 2, o.b[3], o.b[5], o.b[6], o.b[7]) end
  end
  part(aSet, "VPX0004", 0, 20, 0, 500, 40, 500)
  part(aLand, "VPH0001", cp.X, cp.Y - 10, cp.Z, 560, 80, 280)
  art.Parent = R.workspace
end)
R.run(2.5)
do
  check(C.groundSkin == true and st.ground == 1, "地表铺上了（Landscape 里有东西）：G.groundSkin")
  local k = R.workspace:GetAttribute("VpDetailK")
  check(type(k) == "number" and k >= 0.35 and k <= 1.2, "告诉 codex 的脚本树的高精度模型画多远（VpDetailK = " .. tostring(k) .. "）")
  -- 车落在地表上：体素照地形原样（不沉），地表高 0.14——取高的
  local sx, sz = spot.X, spot.Z
  local d = { L = 24, W = 12 }
  local L = C.terrainLift(d, V3(sx, CM.height(sx, sz), sz), 0)
  check(L ~= nil and L > 0.05 and L < 0.6, string.format("车落在铺着的地表上（比算的地面高 %.3f 格）", L or -9))
  local gp, gn = C.markGround(sx, CM.height(sx, sz), sz)
  local top = CM.skinTop(sx, sz)
  check(gp ~= nil and gp.Y >= top + 0.04 - 1e-6 and gp.Y < top + 0.6 and gn.Y > 0.9, string.format("履带印不埋在地表下面（高出 %.2f 格）", gp and gp.Y - top or -9))
  local a = C.skinLift(V3(sx, top - 0.1, sz))
  check(math.abs(a.Y - top) < 1e-6 and C.skinLift(V3(sx, top - 6, sz)).Y == top - 6 and C.skinLift(V3(sx, top + 3, sz)).Y == top + 3, "打在体素上的弹着点挪到地表上；离得远的、上面的不动")
  -- 高出多少能调
  R.as("server", function() R.workspace:SetAttribute("VpLandLift", 0.5) end)
  R.run(1.5)
  local top2 = CM.skinTop(sx, sz)
  check(math.abs(top2 - (CM.terrain(sx, sz) + 0.5)) < 1e-9, "workspace 属性 VpLandLift = 0.5：客户端的 Map.SKIN.lift 跟着变")
  R.as("server", function() R.workspace:SetAttribute("VpLandLift", nil) end)
  R.run(1.5)
  check(math.abs(CM.skinTop(sx, sz) - (CM.terrain(sx, sz) + 0.14)) < 1e-9, "属性清掉：回到 0.14")
  -- 焦痕：服务器写 VpScorch，这边画在地表上
  local f = R.workspace:FindFirstChild("VermilionView")
  R.as("server", function() R.workspace:SetAttribute("VpScorch", string.format("3:2:%d,%d,9.4;%d,%d,6.0", sx, sz, sx + 60, sz)) end)
  R.run(0.3)
  local ns, low = 0, 0
  for _, p in ipairs(f:GetChildren()) do
    if p.Name == "Scorch" then
      ns = ns + 1
      if p.Position.Y < CM.skinTop(p.Position.X, p.Position.Z) then low = low + 1 end
    end
  end
  check(st.scorch == 2 and ns == 4 and low == 0, string.format("两处焦痕画上了（%d 片），都在地表上面", ns))
  R.as("server", function() R.workspace:SetAttribute("VpScorch", "") end)
  R.run(0.3)
  check(st.scorch == 0, "新一局：焦痕收掉")
end

print("⑦ 倒树")
do
  local trees = {}
  for _, t in ipairs(CM.treesNear(cp.X, cp.Z, 260)) do
    if cellName(t.x, t.z) == cell.Name then trees[#trees + 1] = t end
  end
  -- 这一格的高精度那一组：一棵一个零件（中心在树根上面半个树高）
  local grp = R.Instance.new("Folder")
  grp.Name = cell.Name
  local cloneOf = {}
  R.as("client", function()
    for _, t in ipairs(trees) do cloneOf[t.id] = part(grp, "VPN", t.x + 0.3, t.y + t.h / 2, t.z + 0.2, t.h * 0.4, t.h, t.h * 0.4) end
    grp.Parent = aWood
  end)
  local tree, bush
  for _, t in ipairs(trees) do
    if t.fam == "conifer" or t.fam == "broad" then
      -- 挑一棵周围 6 格内没有别的树的（零件按「离哪棵树最近」认）
      if not tree and #CM.treesNear(t.x, t.z, 5) == 1 then tree = t end
    elseif t.fam == "bush" and not bush and #CM.treesNear(t.x, t.z, 4) == 1 then bush = t end
  end
  check(tree ~= nil and bush ~= nil, string.format("这一格里挑一棵树（%s）、一丛灌木", tostring(tree and tree.k)))
  if tree then
    local nat = {}
    for _, p in ipairs(cell:GetChildren()) do
      if (p.Name == "trunk" or p.Name == "crown") and math.abs(p.CFrame.Position.X - tree.x) < 1 and math.abs(p.CFrame.Position.Z - tree.z) < 1 then nat[#nat + 1] = p end
    end
    local clone = cloneOf[tree.id]
    check(#nat == 2 and clone ~= nil, "这棵树：零件拼的两个零件、高精度的一个零件")
    local up0 = clone.CFrame.UpVector.Y
    R.as("client", function() C.onTreeFx({ k = "tree", id = tree.id, d = 0.6 }) end)
    R.run(0.5)
    local mid = clone.CFrame.UpVector.Y
    R.run(2.5)
    local up1 = clone.CFrame.UpVector.Y
    check(C.plantState(tree.id) == "down" and C.treeIsDown(tree.id), "服务器说它倒了：本机记上了")
    check(up0 > 0.99 and mid < up0 and mid > up1 and up1 < 0.2, string.format("高精度的那一棵从立着一点点倒下去（%.2f → %.2f → %.2f）", up0, mid, up1))
    local okN = true
    for _, p in ipairs(nat) do if p.CFrame.UpVector.Y > 0.2 then okN = false end end
    check(okN, "零件拼的那两个零件也倒了")
    -- 绕树根倒：树干的下端还在树根附近
    local base = V3(tree.x, CM.height(tree.x, tree.z), tree.z)
    local q = clone.CFrame * V3(0, -tree.h / 2, 0)
    check((V3(q.X, q.Y, q.Z) - base).Magnitude < 3, string.format("绕着树根倒（树干下端离树根 %.1f 格）", (V3(q.X, q.Y, q.Z) - base).Magnitude))
    -- 别的树没动
    local moved = 0
    for id, p in pairs(cloneOf) do
      if id ~= tree.id and p.CFrame.UpVector.Y < 0.99 then moved = moved + 1 end
    end
    check(moved == 0, "别的树没跟着倒")
    -- 高精度的那一组重新种了一遍（走远了又回来）：倒着的补上
    local grp2 = R.Instance.new("Folder")
    grp2.Name = cell.Name
    local clone2
    R.as("client", function()
      grp:Destroy()
      for _, t in ipairs(trees) do
        local p = part(grp2, "VPN", t.x + 0.3, t.y + t.h / 2, t.z + 0.2, t.h * 0.4, t.h, t.h * 0.4)
        if t.id == tree.id then clone2 = p end
        cloneOf[t.id] = p
      end
      grp2.Parent = aWood
    end)
    R.run(1.5)
    check(clone2.CFrame.UpVector.Y < 0.2, "高精度的那一组重新种了：倒着的那一棵补成倒着的")
    grp = grp2
    -- 那一格的零件重新送来（流式加载卸了又到）：也补上
    local cell2
    R.as("server", function()
      cell:Destroy()
      fake.cells[cell.Name] = nil
      cell2 = fakeCell(Map, woods, bestC[1], bestC[2])
    end)
    R.run(1.5)
    local laid = 0
    for _, p in ipairs(cell2:GetChildren()) do
      if p.ClassName == "Part" and p.CFrame.UpVector.Y < 0.2 then laid = laid + 1 end
    end
    check(laid == 2, string.format("那一格重新送来：倒着的那棵的两个零件补成倒着的（%d 个）", laid))
    cell = cell2
  end
  if bush then
    local leaf
    for _, p in ipairs(cell:GetChildren()) do
      if p.Name == "leaf" and math.abs(p.CFrame.Position.X - bush.x) < 0.5 and math.abs(p.CFrame.Position.Z - bush.z) < 0.5 then leaf = p end
    end
    local h0 = leaf and leaf.Size.Y or 0
    R.as("client", function() C.onTreeFx({ k = "tree", id = bush.id, d = 1.2 }) end)
    R.run(0.3)
    check(leaf ~= nil and leaf.Size.Y < h0 * 0.3 and leaf.CFrame.UpVector.Y > 0.99, string.format("灌木不倒：压扁（高 %.1f → %.1f）", h0, leaf and leaf.Size.Y or -1))
  end
  -- 自己的车撞上：本机先倒
  local t2
  for _, t in ipairs(trees) do
    if t.fam ~= "bush" and t.fam ~= "pole" and not C.treeIsDown(t.id) and not t2 then t2 = t end
  end
  if t2 then
    R.as("client", function() C.treeKnock(t2, V3(1, 0, 0), "veh") end)
    check(C.treeIsDown(t2.id), "自己的车撞上：本机先倒（不等服务器）")
  end
  -- 新一局：都立回去
  R.as("client", function() C.onTreeFx({ k = "treeReset" }) end)
  R.run(0.3)
  local up, flat = 0, 0
  for _, p in ipairs(cell:GetChildren()) do
    if p.ClassName == "Part" then
      if p.CFrame.UpVector.Y > 0.99 then up = up + 1 end
      if p.Name == "leaf" and bush and math.abs(p.CFrame.Position.X - bush.x) < 0.5 and math.abs(p.CFrame.Position.Z - bush.z) < 0.5 and p.Size.Y < bush.h * 0.9 then flat = flat + 1 end
    end
  end
  local upA = 0
  for _, p in pairs(cloneOf) do if p.CFrame.UpVector.Y > 0.99 then upA = upA + 1 end end
  check(tree and not C.treeIsDown(tree.id) and up == #cell:GetChildren() - 1 and flat == 0 and upA == #trees, "新一局：零件拼的、高精度的都立回去，灌木恢复原来的高")
  -- 后进来的人：照 workspace 属性补
  if tree then
    R.workspace:SetAttribute("TreesDown", tostring(tree.id) .. ":35")
    R.run(2.5)
    check(C.treeIsDown(tree.id) and cloneOf[tree.id].CFrame.UpVector.Y < 0.2, "属性 TreesDown 里有的：摆成倒着的")
    R.workspace:SetAttribute("TreesDown", "")
    R.as("client", function() C.onTreeFx({ k = "treeReset" }) end)
    R.run(0.3)
  end
end
do
  -- 电线杆：打包时挪进了林子的格，同树一样放倒
  local pole
  for id = CM.TREE_N, 1, -1 do
    local t = CM.TREES[id]
    if t.fam == "pole" then pole = t break end
    if id < CM.TREE_N - 3000 then break end
  end
  if not pole then
    for cz = -88, 87 do
      for cx = -88, 87 do
        if not pole then
          for _, t in ipairs(CM.treesInCell(cx, cz)) do if t.fam == "pole" then pole = t break end end
        end
      end
    end
  end
  check(pole ~= nil, "找到一根电线杆")
  if pole then
    local ci, cj = math.floor(pole.x / CELLW), math.floor(-pole.z / CELLW)
    local pc
    R.as("server", function() pc = fakeCell(Map, woods, ci, cj) end)
    setCam(pole.x + 30, pole.z + 30, 10)
    R.run(1)
    local mine = {}
    for _, p in ipairs(pc:GetChildren()) do
      if (p.Name == "timber" or p.Name == "oak" or p.Name == "glass") and math.abs(p.CFrame.Position.X - pole.x) < 5 and math.abs(p.CFrame.Position.Z - pole.z) < 5 then mine[#mine + 1] = p end
    end
    R.as("client", function() C.onTreeFx({ k = "tree", id = pole.id, d = 2.0 }) end)
    R.run(3)
    local laid = 0
    for _, p in ipairs(mine) do if p.CFrame.UpVector.Y < 0.2 then laid = laid + 1 end end
    check(#mine == 5 and laid == 5, string.format("电线杆倒了：杆、横担、三个瓷瓶一起绕杆根倒（%d / %d）", laid, #mine))
    R.as("client", function() C.onTreeFx({ k = "treeReset" }) end)
    R.run(0.3)
    local up = 0
    for _, p in ipairs(mine) do if p.CFrame.UpVector.Y > 0.99 then up = up + 1 end end
    check(up == 5, "新一局：立回去")
  end
end

print("⑧ 房子塌了 / 桥断了：高精度的那一份")
do
  local oi = fake.downOi
  local p = aSet:FindFirstChild(string.format("VPB%04d", oi))
  check(p ~= nil and p.Parent == aSet, "这座房子的高精度模型在（VPB" .. tostring(oi) .. "）")
  local nAll = #aSet:GetChildren()
  R.as("server", function() R.workspace:SetAttribute("VpBldDown", tostring(oi)) end)
  R.run(0.5)
  check(p.Parent == nil and #aSet:GetChildren() == nAll - 1, "塌了：只把这一座的从场景里拿掉（别的都在）")
  R.as("server", function() R.workspace:SetAttribute("VpBldDown", "") end)
  R.run(0.5)
  check(p.Parent == aSet and #aSet:GetChildren() == nAll, "新一局：放回去")
  -- 后造出来的（房子先塌、codex 的脚本后把模型造好）：隔几秒扫一遍补上
  local late = nil
  R.as("client", function() p.Parent = nil end)
  R.as("server", function() R.workspace:SetAttribute("VpBldDown", tostring(oi)) end)
  R.run(0.5)
  R.as("client", function() p.Parent = aSet end)
  R.run(4.5)
  check(p.Parent == nil, "模型后造出来的：几秒内补着收掉")
  R.as("server", function() R.workspace:SetAttribute("VpBldDown", "") end)
  R.run(0.5)
  check(p.Parent == aSet, "放回去")
  -- 桥
  local bp = aBr:FindFirstChild("VPX0002")
  R.as("server", function() G.vpBridgeCollapse(2, { team = "def", name = "测试" }) end)
  R.run(0.6)
  check(CM.BRIDGE_DOWN[2] == true and bp.Parent == nil and #aBr:GetChildren() == 2, "钢桥断了：它的高精度模型拿掉（另两座还在）")
  R.as("server", function() G.vpBridgeRestore(2) end)
  R.run(0.6)
  check(CM.BRIDGE_DOWN[2] == nil and bp.Parent == aBr, "修好：放回去")
end

print("⑧b 小地图")
do
  R.run(6)
  local n = 0
  for _, d in ipairs(me.PlayerGui:GetDescendants()) do
    if d.Name == "SatBaked" then n = n + 1 end
  end
  if LIVE then
    check(C.mapSatEmbedded() == false and n == 0, "当成上线的游戏：不用内嵌的那张图（EditableImage 在那边画不出来），等导入的")
  else
    check(C.mapSatBaked() == true and C.mapSatEmbedded() == true and n == 16, string.format("没导入 vermilion_map.glb：Studio 里用内嵌的那张地表图铺小地图（%d 张）", n))
  end
end

print("⑨ 没有报错")
T.summary()

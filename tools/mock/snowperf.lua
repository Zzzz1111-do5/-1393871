-- 雪山图优化（用户 11-29「目前游戏地图不是很精细反而特别卡」「训练场天上有一堆乱七八糟的建模」，照战雷 / 3A 的做法）：
--   python3 tools/mock/run.py tools/mock/snowperf.lua
--   ① 山体一律不投影子（27 座将近两百万个三角形，原来内圈全投）
--   ② 冬季树远近分档：近处整棵（几层叶片卡片），远处只画一层轮廓片（Planes，一块零件）；零件数比原来整棵画到底少一大截
--   ③ 叶片镂空：导入的叶片 AlphaMode 不是 Transparency 的改成 Transparency（模拟器里改得动）
--   ④ 叶片贴图加载失败（Tint 报的）：摆出去的导入树全换成零件拼的（不再是一团实心的深色卡片）
--   ⑤ 体积云少一半（最多 80 团）；⑥ 导入去重：同名的块导了两次，用后导入的那份；⑦ 没有报错
local T = dofile(MOCK_DIR .. "/common.lua")
pcall(function() io.stdout:setvbuf("line") end)
local R, V3, CF = T.R, T.V3, T.CF
local check = T.check

T.wtMode = true
T.mapName = "snow"
-- 开服前假装导入：m1a1i 的一块零件导了两次（Workspace 里两份，第二份是后导入的），外加一个名字对不上的老模型
local dupA, dupB
for i = 1, 2 do
  local m = R.Instance.new("Model")
  m.Name = "m1a1i"
  local b = R.Instance.new("MeshPart")
  b.Name = "V_m1a1i__Body_1"
  b.Size = V3(i, i, i)
  b.Parent = m
  m.Parent = R.workspace
  if i == 1 then dupA = b else dupB = b end
end
do
  local m = R.Instance.new("Model")
  m.Name = "all_units"
  local b = R.Instance.new("MeshPart")
  b.Name = "Tank_Hull"
  b.Size = V3(4, 2, 8)
  b.CFrame = CF(0, 900, 0)
  b.Parent = m
  m.Parent = R.workspace
end

local G = T.boot()
G.fortsHold = true
G.navyNoAI = true
G.aiVehOff = true
G.Config.Bots.minPerTeam = 0
T.runUntil(function() return G.worldReady end, 900)
local e0 = #R.errors
-- 开服后假装导入（客户端用的时候才去找）：一座山（icy）、云、冬季树包里全部的树和灌木（叶片带 SurfaceAppearance，AlphaMode 是导入时的 Overlay）
local RS = R.services.ReplicatedStorage
local imp = RS:FindFirstChild("Imported")
local PM = R.require(RS:FindFirstChild("SnowPeaksMeta"))
local pf = imp:FindFirstChild("Peaks") or R.Instance.new("Folder")
pf.Name = "Peaks"
pf.Parent = imp
local kf = R.Instance.new("Folder")
kf.Name = "icy"
for _, ch in ipairs(PM.icy.chunks) do
  local b = R.Instance.new("MeshPart")
  b.Name = "P_icy__" .. ch[1]
  b.Size = V3(ch[5], ch[6], ch[7])
  b.Parent = kf
end
kf.Parent = pf
local sc = imp:FindFirstChild("Scenery") or R.Instance.new("Folder")
sc.Name = "Scenery"
sc.Parent = imp
do
  local f = R.Instance.new("Folder")
  f.Name = "cloud"
  for _, k in ipairs({ "X", "Y", "Z" }) do
    local b = R.Instance.new("MeshPart")
    b.Name = "N_cloud__" .. k
    b.Size = V3(1, 1, 1)
    b.Parent = f
  end
  f.Parent = sc
end
local WM = R.require(RS:FindFirstChild("WinterMeta"))
local srcSA = {}
for key, m in pairs(WM) do
  if m.kind == "winter" or m.kind == "bush" then
    local f = R.Instance.new("Folder")
    f.Name = key
    for _, pm in ipairs(m.parts) do
      local b = R.Instance.new("MeshPart")
      b.Name = "N_" .. key .. "__" .. pm.name
      b.Size = V3(pm.s[1], pm.s[2], pm.s[3])
      local sa = R.Instance.new("SurfaceAppearance")
      sa.ColorMap = "rbxassetid://9001"
      sa.Parent = b
      table.insert(srcSA, sa)
      b.Parent = f
    end
    f.Parent = sc
  end
end

print("⑥ 导入去重、不认识的导入模型")
local vf = imp and imp:FindFirstChild("Veh") and imp.Veh:FindFirstChild("m1a1i")
local n1 = 0
for _, c in ipairs(vf and vf:GetChildren() or {}) do if c.Name == "V_m1a1i__Body_1" then n1 = n1 + 1 end end
check(n1 == 1 and dupB.Parent == vf and dupA.Parent == nil, string.format("同名的块导了两次：只留一份（%d 份），用的是后导入的那份", n1))
local left = R.services.ServerStorage:FindFirstChild("ImportLeftovers")
check(left ~= nil and left:FindFirstChild("all_units") ~= nil and R.workspace:FindFirstChild("all_units") == nil, "名字对不上的导入模型（all_units）收进了 ServerStorage，不在天上画")

local me = T.join("P1", 9931, true)
T.runUntil(function() return G.round and (G.round.phase == "prep" or G.round.phase == "battle") end, 60)
T.leaveMenu()
T.runUntil(function() return G.round.phase == "battle" end, 200, 1 / 10)
R.run(1)
local C = T.C
check(C.Map and C.Map.id == "snow", "客户端是雪山")

print("① 山体不投影子")
T.runUntil(function() local s = C.snowPeaksStats and C.snowPeaksStats() return s and s.queued == 0 end, 120, 1 / 10)
local fol = R.workspace:FindFirstChild("SnowPeaks")
local nP, nSh = 0, 0
for _, p in ipairs(fol and fol:GetChildren() or {}) do
  nP = nP + 1
  if p.CastShadow then nSh = nSh + 1 end
end
check(nP > 0 and nSh == 0, string.format("摆了 %d 块山体，投影子的 %d 块", nP, nSh))

print("①b 远处的房子、废车不投影子")
R.run(2.5)
local sl = C.shadowLodStats and C.shadowLodStats()
check(sl and sl.models > 50 and sl.on < sl.models, string.format("建筑 %s 座，投影子的 %s 座（远的不投）", tostring(sl and sl.models), tostring(sl and sl.on)))

print("② 冬季树远近分档 ③ 叶片镂空")
-- 镜头放到树多的地方（谷边林子：随便挑一棵树站过去）
local Map = C.Map
local pick = nil
for _, t in ipairs(Map.TREES or {}) do
  local n = 0
  for _, u in ipairs(Map.TREES) do
    if math.abs(u.x - t.x) < 300 and math.abs(u.z - t.z) < 300 then n = n + 1 end
    if n > 40 then break end
  end
  if n > 40 then pick = t break end
end
check(pick ~= nil, "找到一片林子")
local cam = R.workspace.CurrentCamera
local function settle()
  for _ = 1, 40 do
    C.sceneryUpdate(50)
  end
end
if pick then
  cam.CFrame = CF(pick.x + 30, pick.y + 8, pick.z + 30)
  settle()
  local st = C.sceneryStats
  local full, lod, nParts = 0, 0, 0
  for k, n in pairs(st.byKey or {}) do
    if string.match(k, "^wt%d+_p$") then lod = lod + n elseif string.match(k, "^wt%d+$") then full = full + n end
  end
  local fs = R.workspace:FindFirstChild("Scenery")
  for _, p in ipairs(fs and fs:GetChildren() or {}) do
    if p.CFrame.Position.Y > -3000 then nParts = nParts + 1 end
  end
  -- 原来整棵画到底：每棵冬季树的零件数
  local old = 0
  for k, n in pairs(st.byKey or {}) do
    local base = string.match(k, "^(wt%d+)_p$") or k
    local m = WM[base]
    old = old + n * ((m and #m.parts) or 1)
  end
  print(string.format("    近处整棵 %d 棵、远处轮廓片 %d 棵；摆出来的零件 %d 块（整棵画到底要 %d 块）", full, lod, nParts, old))
  check(full > 0 and lod > full, "近处整棵、远处只画轮廓片（远的多）")
  check(nParts < old * 0.75, string.format("零件比原来少四分之一以上（%d / %d）", nParts, old))
  local bad = 0
  for _, sa in ipairs(srcSA) do if sa.AlphaMode ~= R.Enum.AlphaMode.Transparency then bad = bad + 1 end end
  check(bad < #srcSA, "用到的叶片 AlphaMode 改成了 Transparency（" .. (#srcSA - bad) .. " / " .. #srcSA .. " 块）")
  check(not (C.sceneryFoliageBad and C.sceneryFoliageBad()), "叶片能镂空：用的是导入的树")

  print("④ 叶片贴图加载失败：换零件拼的树")
  R.as("client", function()
    local Tint = R.require(R.services.StarterPlayer:FindFirstChild("StarterPlayerScripts"):FindFirstChild("Client"):FindFirstChild("Tint"))
    Tint.testBad("N_wt3__Branches")
  end)
  settle()
  local imported = 0
  for _, p in ipairs(fs and fs:GetChildren() or {}) do
    if p.CFrame.Position.Y > -3000 and string.match(p.Name, "^N_w[ts]") then imported = imported + 1 end
  end
  check(C.sceneryFoliageBad and C.sceneryFoliageBad(), "记下叶片坏了")
  check(imported == 0, "摆着的树里没有导入的叶片卡片了（" .. imported .. " 块）")
  local st2 = C.sceneryStats
  local any = 0
  for k, n in pairs(st2.byKey or {}) do if string.match(k, "^wt%d+") then any = any + n end end
  check(any > 0, "树照样摆着（零件拼的，" .. any .. " 棵）")
end

print("⑤ 云：不再摆模型拼的体积云（11-29：天上一块块的切片、透明的叠着画最费显卡），只留地形的那层")
do
  local f = R.workspace:FindFirstChild("SnowClouds")
  local tc = R.workspace.Terrain:FindFirstChildOfClass("Clouds")
  check(f == nil and tc ~= nil and tc.Enabled, "没有 SnowClouds 文件夹、地形的云开着")
end

R.run(1)
check(#R.errors == e0, "没有报错：" .. table.concat(R.errors, " | ", e0 + 1):sub(1, 900))
T.summary()

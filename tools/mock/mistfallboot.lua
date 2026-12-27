-- 《雾冠河谷》开服时地形的三条路（模拟器，只跑服务器）：python3 tools/mock/run.py tools/mock/mistfallboot.lua [mode=wrong|none|ok]
--   地点文件里的地形是离线写的，引擎认不认离线验证不了——开服用射线核对（World.bakeCheck），对不上就照老办法现写。这里把三种情况都走一遍：
--   mode=ok（默认）：标记烘好了、射线对得上 → 不写
--   mode=wrong    ：标记烘好了、可是地形是空的（射线打不到：引擎没认那份体素）→ 报一行警告、清掉、现写
--   mode=none     ：没有标记（主地点硬开这张图）→ 现写
--   现写的两种：写完了、世界照样建得起来（碰撞体、据点、出车位）、没有报错
local T = dofile(MOCK_DIR .. "/common.lua")
pcall(function() io.stdout:setvbuf("line") end)
local R = T.R
local check = T.check
local MODE = TEST_ARGS:match("mode=(%w+)") or "ok"
local fake = dofile(MOCK_DIR .. "/mistfall_world.lua")
T.wtMode = true
T.mapName = "mistfall"
T.preBoot = function()
  if MODE == "wrong" then
    fake(R, { terrain = function() return -5000 end })   -- 标记在，地形是空的
  elseif MODE == "none" then
    fake(R, { baked = false })
  else
    fake(R, {})
  end
end
local t0 = os.clock()
local G = T.boot()
T.runUntil(function() return G.worldReady end, 1800)
print(string.format("   开服用了 %.1f 秒（模拟器的 CPU 时间）", os.clock() - t0))
local Map = G.Map
check(G.worldReady == true and Map.id == "mistfall", "开的是雾冠河谷，世界建好了")
local warned = false
for _, w in ipairs(R.warns or {}) do
  if tostring(w):find("对不上", 1, true) and tostring(w):find("现写", 1, true) then warned = true end
end
if MODE == "ok" then
  check(G.terrainBaked == true, "地形核对过了：不写")
  check(not warned, "没有「对不上」的警告")
else
  check(G.terrainBaked ~= true, "这次是现写的（没当成烘好的）")
  check((G.terrainChunks or 0) > 0 and (G.terrainVoxels or 0) > 100000, string.format("写了 %s 块、%s 个体素", tostring(G.terrainChunks), tostring(G.terrainVoxels)))
  if MODE == "wrong" then
    check(warned, "Output 里有一行警告：地点文件里记着烘焙好了，可是地形和这张图对不上……清掉，开服现写")
    check(R.workspace.Terrain:GetAttribute("Baked") == nil, "Terrain 上的 Baked 标记去掉了")
  else
    check(not warned, "没有标记：不报「对不上」（本来就没烘）")
  end
end
check(G.mfInfo ~= nil and G.mfInfo.solid == 2125, "碰撞体照样摆了 2125 个")
check(#Map.POINTS == 3 and G.pointModels ~= nil, "据点建了")
local nPad = 0
for _, p in ipairs(G.pads or {}) do if p.kind == "veh" then nPad = nPad + 1 end end
T.runUntil(function()
  nPad = 0
  for _, p in ipairs(G.pads or {}) do if p.kind == "veh" then nPad = nPad + 1 end end
  return nPad >= 12
end, 30)
check(nPad >= 12, "出车位有了（" .. nPad .. " 个地面车位）")
T.summary()

-- python3 tools/mock/run.py tools/mock/dunebake.lua
-- 现场烘焙的平滑沙丘（12-28 第一百一十包）：只跑客户端 DuneTiles + DuneBake，假装这台机器能烤
--   ① 烤齐三种粗细、摆满镜头周围；② 每一块网格的顶点落到世界里，正好在 Map.height 上（格子对格子、没有转错半圈）；③ 镜头跟前三乘三块换成细的；
--   ④ 看得见的地面归网格管（G.groundSkin、Map.skinTop）；⑤ 可改的网格同时不超过八份；⑥ 接口用不了时老老实实退回去、不报错
local T = dofile(MOCK_DIR .. "/common.lua")
local R, ws, check, CF = T.R, T.R.workspace, T.check, T.CF
local RS = R.services.ReplicatedStorage
dofile(MOCK_DIR .. "/load.lua")(R, SRC_DIR)
local client = R.services.StarterPlayer.StarterPlayerScripts.Client
R.bakeOk = true
local Map = R.require(RS.Map)
local Bake = R.require(RS.Bake)
local ok, why = Bake.test()
check(ok == true, "这台机器能烤（" .. tostring(why) .. "）")
ws:SetAttribute("DuneDrop", 0.8)
ws:SetAttribute("BakeArt", true)
ws:SetAttribute("DuneTilesCfg", "2,4,6")
Map.setDrop(0.8)
check(math.abs(Map.height(100, 200) - Map.voxelHeight(100, 200) - 0.8) < 1e-6, "体素沉下去 0.8 格，Map.height 不动")
local G = { Map = Map, onMap = function() end, perfK = 1 }
local cam = ws.CurrentCamera
cam.CFrame = CF(700, Map.height(700, -300) + 40, -300)
local live = 0
R.as("client", function() R.require(client.DuneTiles).init(G) end)
local DB = R.as and R.require(client.DuneBake) or R.require(client.DuneBake)
local t = 0
while t < 60 and not (G.duneTiles.on and G.duneTiles.queue == 0 and G.duneTiles.n >= 169) do
  R.run(0.5)
  t = t + 0.5
  live = math.max(live, R.editLive or 0)
end
R.run(3)
check(G.duneTiles.on, "用上了（" .. tostring(G.duneTiles.why) .. "，" .. t .. " 秒）")
check(G.duneTiles.n == 169, "十三乘十三块都摆上了：" .. G.duneTiles.n)
check(G.groundSkin == true, "看得见的地面归网格管")
local top, margin = Map.skinTop(500, 500)
check(math.abs(top - Map.height(500, 500) - 0.02) < 0.65 and margin > 0.75, string.format("Map.skinTop：贴着地形函数（差 %.2f），比体素高 %.2f 格", top - Map.height(500, 500), margin))
-- 印子、车、石子落在看得见的那张三角面上：拿跟前一块的三角形重心对
do
  local w, m = 0, 0
  for _, c in pairs(G.duneTiles.cells) do
    if c.part and c.set == "FI" then
      local mesh, cf = R.bakedOf[c.rec.part], c.part.CFrame
      for i = 3, 90, 11 do
        for k = 5, 88, 13 do
          local a, b, d = cf * mesh.pos[i * 97 + k + 1], cf * mesh.pos[i * 97 + k + 2], cf * mesh.pos[(i + 1) * 97 + k + 1]
          local x, y, z = (a.X + b.X + d.X) / 3, (a.Y + b.Y + d.Y) / 3, (a.Z + b.Z + d.Z) / 3
          w, m = math.max(w, math.abs(Map.skinTop(x, z) - y)), m + 1
        end
      end
    end
  end
  check(m > 300 and w < 0.005, string.format("Map.skinTop 就是看得见的那张三角面（%d 处，最多差 %.4f 格）", m, w))
end
local bad, worst, n, fi = 0, 0, 0, 0
for _, c in pairs(G.duneTiles.cells) do
  if c.part then
    if c.set == "FI" then fi = fi + 1 end
    local mesh = R.bakedOf[c.rec.part]
    local cf = c.part.CFrame
    local m = (c.set == "FI") and 97 * 97 or ((c.set == "HI") and 65 * 65 or ((c.set == "LO") and 21 * 21 or 81))
    for q = 1, m, math.max(1, m // 40) do
      local w = cf * mesh.pos[q]
      local d = math.abs(w.Y - Map.height(w.X, w.Z) - 0.02)
      n = n + 1
      if d > worst then worst = d end
      if d > 0.021 then bad = bad + 1 end   -- 交战区外不抬那 0.02 格
    end
  end
end
check(bad == 0, string.format("抽查 %d 个顶点都在地形函数上（最多差 %.4f 格）", n, worst))
check(fi == 9, "镜头跟前三乘三块换成细的：" .. fi)
check(live <= 5, "可改的网格最多同时 " .. live .. " 份")
-- 走到隔壁：还是对的
cam.CFrame = CF(700 + 2048 * 2, Map.height(700 + 4096, -300) + 40, -300)
R.run(4)
fi = 0
for _, c in pairs(G.duneTiles.cells) do if c.part and c.set == "FI" then fi = fi + 1 end end
check(fi == 9 and G.duneTiles.n == 169, "挪过去两块：细的跟过来（" .. fi .. "），一共还是 " .. G.duneTiles.n .. " 块")
print(T.fails == 0 and "全部通过" or (T.fails .. " 项不对"))
TEST_CODE = T.fails == 0 and 0 or 1

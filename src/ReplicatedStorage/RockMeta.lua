--!optimize 2
-- 交战区里的大石头（models/rocks/rocks.glb）：tools/models/rocks.py 生成，别手改
--   [键] = { key 导入以后的文件夹（Imported.Rocks.<key>，零件 P_<key>__H / __M / __L 三档）, r 挡得住车的半径（格，缩放 1）, rmax 最宽处的半径,
--     h 地面以上多高, sink 默认埋进沙里多深, lods[档] = { c 包围盒中心（相对占地中心、地面）, s 包围盒大小, tris }, name 中文名, credit 署名 }
return {
  pile = { key = "rkpile", r = 37.79, rmax = 41.99, h = 23.03, sink = 0.69, name = "一堆风化的圆石头（实物扫描）",
    lods = { H = { c = { 0.33, 8.64, 11.33 }, s = { 106.15, 28.77, 108.17 }, tris = 5439 }, M = { c = { 0.35, 8.68, 11.31 }, s = { 106.15, 28.66, 108.13 }, tris = 1399 }, L = { c = { -0.01, 8.44, 11.1 }, s = { 105.69, 28.78, 107.98 }, tris = 420 } },
    credit = "Rocks 3D scan，作者 hermes3（https://sketchfab.com/3d-models/b9220720cec942fd870fd9c8af9c1494），CC BY 4.0；改动：缩放、摆正、减面成三档、贴图调成砂岩色" },
  butte = { key = "rkbutte", r = 49.94, rmax = 55.48, h = 69.95, sink = 1.4, name = "方山一样的大岩体",
    lods = { H = { c = { -6.4, 24.45, -2.98 }, s = { 150.01, 91, 146.96 }, tris = 6000 }, M = { c = { -6.31, 24.39, -3.08 }, s = { 149.97, 91.34, 146.74 }, tris = 1499 }, L = { c = { -6.37, 24.34, -2.64 }, s = { 150.3, 91.59, 145.85 }, tris = 280 } },
    credit = "Desert Cliff 6，作者 WireframeArt（https://sketchfab.com/3d-models/ed2e9c7e976e4768868481e4a5c63f6f），CC BY 4.0；改动：缩放、摆正、减面成三档、贴图调成砂岩色" },
  boulder = { key = "rkboulder", r = 10.79, rmax = 11.98, h = 12.32, sink = 0.62, name = "大块的石头（内盖夫沙漠实物扫描）",
    lods = { H = { c = { 0.01, 5.02, -0.04 }, s = { 23.89, 14.62, 23.89 }, tris = 2200 }, M = { c = { -0.04, 5.02, 0.05 }, s = { 23.8, 14.65, 23.73 }, tris = 600 }, L = { c = { -0.01, 5.34, -0.3 }, s = { 23.68, 13.84, 23.2 }, tris = 120 } },
    credit = "PhotoCatch Rock Scan, Ramon Crater, Israel，作者 doron_altaratz（https://sketchfab.com/3d-models/58bdff69a49645d7a7acbff716aafaa3），CC BY 4.0；改动：缩放、摆正、减面成三档、贴图调成砂岩色" },
  pillar = { key = "rkpillar", r = 17.76, rmax = 20.1, h = 50, sink = 1, name = "高的砂岩柱",
    lods = { H = { c = { 1.83, 17.48, -0.74 }, s = { 44.36, 65.04, 45.21 }, tris = 2999 }, M = { c = { 1.87, 17.55, -0.63 }, s = { 44.18, 65.29, 45.05 }, tris = 800 }, L = { c = { 1.93, 17.37, -1 }, s = { 44.18, 65.07, 44.73 }, tris = 159 } },
    credit = "Desert High Cliff，作者 div.andromeda（https://sketchfab.com/3d-models/f50a8315c11c488c8ccaddee814501b0），CC BY 4.0；改动：缩放、摆正、减面成三档、贴图调成砂岩色" },
  slab = { key = "rkslab", r = 27.04, rmax = 30.05, h = 24.46, sink = 0.73, name = "一道砂岩矮崖",
    lods = { H = { c = { -1.12, 11.5, 0.09 }, s = { 62.33, 25.92, 53.83 }, tris = 4000 }, M = { c = { -2.18, 10.7, 0.08 }, s = { 60.2, 23.69, 53.81 }, tris = 1646 }, L = { c = { -2.18, 10.7, 0.08 }, s = { 60.2, 23.69, 53.81 }, tris = 1646 } },
    credit = "Sandstone Cliff Rock | Game Ready | PBR，作者 vishalpandey2311（https://sketchfab.com/3d-models/951aa56853df436e91da66a8720073df），CC BY 4.0；改动：缩放、摆正、减面成三档、贴图调成砂岩色" },
  column = { key = "rkcolumn", r = 4.2, rmax = 6.48, h = 34, sink = 0.68, name = "细的石柱",
    lods = { H = { c = { 0.04, 16.62, 0.32 }, s = { 15.43, 34.75, 13.05 }, tris = 1600 }, M = { c = { 0.05, 16.61, 0.32 }, s = { 15.43, 34.88, 13.05 }, tris = 500 }, L = { c = { 0.16, 16.52, 0.42 }, s = { 15.48, 35.01, 12.93 }, tris = 120 } },
    credit = "Desert Rock Column - Game-Ready，作者 matmadnessart（https://sketchfab.com/3d-models/c8e433bf47b4439595f7ed80db55629b），CC BY 4.0；改动：缩放、摆正、减面成三档、贴图调成砂岩色" },
  round = { key = "rkround", r = 5.86, rmax = 6.51, h = 10.68, sink = 0.43, name = "圆石头",
    lods = { H = { c = { -0.01, 3.84, 0.01 }, s = { 11.9, 13.69, 13 }, tris = 1200 }, M = { c = { -0.02, 3.82, 0.05 }, s = { 11.89, 13.68, 12.98 }, tris = 400 }, L = { c = { -0.08, 3.68, 0.07 }, s = { 11.98, 13.73, 12.85 }, tris = 100 } },
    credit = "Boulder，作者 Chaddodino（https://sketchfab.com/3d-models/3f691c5683024aa08224742b16466177），CC BY 4.0；改动：缩放、摆正、减面成三档、贴图调成砂岩色" },
}

-- 小地图细节块按屏幕上多大画多细（12-02 卡顿排查）：python3 tools/mock/run.py tools/mock/minitiles.lua
--   ① 开喷气机（小地图半边 9000 格）：一块 800 格在 216 像素的小地图上十来个像素——画 32 × 32
--   ② 直升机（4000 格）、开坦克（900 格）：照旧 128 × 128；原来画粗了的那几块按细的重画、换上（块数不变，旧图扔掉）
--   ③ 换回飞机：已经画细的不变粗（不重画）
--   ④ 上飞机 / 下飞机（地图范围在交战区和整张大图之间换）：底图按范围留着，换回来不重画
local T = dofile(MOCK_DIR .. "/common.lua")
local R = T.R
local check = T.check
T.mapName = "hoggar"
local G = T.boot()
G.fortsHold = true
G.aiVehOff = true
G.navyNoAI = true
local me = T.join("P1", 8702, true)
local C = T.C
T.runUntil(function() local _, ready = C.mapSatState() return ready == true end, 60)
local imgOK, ready = C.mapSatState()
check(ready == true and imgOK == true, "底图画好了（Studio 现画）")
-- 小地图每帧按人在哪调 G.mapFocus：换成这里自己调（人站在出生点，测的这一片离得远）
local real = C.mapFocus
C.mapFocus = function() end
local X, Z = 1200, 1500
local function focus(radius, secs)
  for _ = 1, math.floor(secs * 30) do
    real(X, Z, radius, 216)
    R.step(1 / 30)
  end
end
local n0 = R.editStats.images
focus(9000, 4)
local px = C.mapTilePx(X, Z)
check(px == 32, "① 开喷气机：细节块画 32 × 32（" .. tostring(px) .. "）")
local _, _, nA = C.mapSatState()
local imgsA = R.editStats.images - n0
check(nA > 0 and imgsA == nA, "① 画了 " .. nA .. " 块（建了 " .. imgsA .. " 张图）")
focus(4000, 6)
px = C.mapTilePx(X, Z)
check(px == 128, "② 直升机：画粗了的那块重画成 128 × 128（" .. tostring(px) .. "）")
local _, _, nB = C.mapSatState()
check(nB >= nA, "② 块数没少（" .. nA .. " → " .. nB .. "）")
-- 旧图都扔掉了：land 里一块一张 Sat 图
local sat = 0
for _, d in ipairs(C.mapRoot:GetDescendants()) do
  if d.ClassName == "ImageLabel" and d.Name == "Sat" then sat = sat + 1 end
end
check(sat == nB + 1, "② 每块只留一张图（Sat 图 " .. sat .. "，块 " .. nB .. " + 底图 1）")
focus(900, 2)
check(C.mapTilePx(X, Z) == 128, "② 开坦克：128 × 128")
local n1 = R.editStats.images
focus(9000, 3)
check(C.mapTilePx(X, Z) == 128, "③ 换回飞机：已经画细的不变粗")
check(R.editStats.images == n1, "③ 没有重画（新建图 " .. (R.editStats.images - n1) .. "）")
-- ④ 上飞机 / 下飞机（地图范围在交战区和整张大图之间换）：画好的底图按范围留着，换回来不重画
local nI = R.editStats.images
C.mapAirTest = true
R.run(3)
check(C.mapAirView() == true, "④ 上了飞机：地图换成整张大图")
local nI2 = R.editStats.images
check(nI2 - nI == 1, "④ 整张大图的底图画了一张（新建图 " .. (nI2 - nI) .. "）")
local _, readyA = C.mapSatState()
check(readyA == true, "④ 大图的底图画好了")
C.mapAirTest = false
R.run(3)
check(C.mapAirView() == false, "④ 下了飞机：换回交战区")
check(R.editStats.images == nI2, "④ 交战区的底图拿留着的用（新建图 " .. (R.editStats.images - nI2) .. "）")
local _, readyB = C.mapSatState()
check(readyB == true, "④ 卫星图马上就绪")
C.mapAirTest = true
R.run(3)
check(R.editStats.images == nI2, "④ 再上飞机：大图也拿留着的（新建图 " .. (R.editStats.images - nI2) .. "）")
local shown, hiddenN = 0, 0
for _, d in ipairs(C.mapRoot:GetDescendants()) do
  if d.ClassName == "ImageLabel" and d.Name == "Sat" and d.Size.X.Scale > 0.99 then
    if d.Visible then shown = shown + 1 else hiddenN = hiddenN + 1 end
  end
end
check(shown == 1 and hiddenN == 1, "④ 底图一张显示着、一张藏着（" .. shown .. " / " .. hiddenN .. "）")
C.mapAirTest = nil
R.run(1)
local errs = R.errors or {}
check(#errs == 0, "没有报错（" .. #errs .. "）" .. (errs[1] and ("：" .. tostring(errs[1]):sub(1, 300)) or ""))
if T.fails > 0 then TEST_CODE = 1 end
T.summary()

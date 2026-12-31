-- 小地图、大地图的底图（Client/MapUI.lua + ReplicatedStorage/MapRelief.lua）：python3 tools/mock/run.py tools/mock/minimap.lua [live]
--   12-27 起是照地形高度算明暗的浮雕，用带渐变的色条拼——上线的游戏不能建 EditableImage（用户 11-29「进游戏小地图就会变成紫色黑色的色块」），
--   现在 Studio 和上线的游戏是同一张；live：当成上线的游戏跑
--   ① 开局几秒内铺好，颜色有明有暗（看得出沙丘），不建 EditableImage
--   ② 大地图叠一层过渡，换回小地图收起来
--   ③ 上飞机换成整张大图、下飞机换回交战区：算过的留着，换回来马上就有
local T = dofile(MOCK_DIR .. "/common.lua")
local R = T.R
local check = T.check
local live = TEST_ARGS:match("live") ~= nil
if live then R.notStudio = true end
T.mapName = "hoggar"
local G = T.boot()
G.fortsHold = true
G.aiVehOff = true
G.navyNoAI = true
local me = T.join("P1", 8701, true)
local C = T.C
T.runUntil(function() return C.mapReliefState ~= nil and C.mapReliefState() == true end, 30)
print("① 开局" .. (live and "（上线的游戏）" or "（Studio）"))
local ready, nBase = C.mapReliefState()
check(ready == true and nBase >= 250, "底图铺好了（" .. tostring(nBase) .. " 条）")
local function strips(name)
  local on, lo, hi, img = 0, 9, 0, 0
  for _, d in ipairs(C.mapRoot:GetDescendants()) do
    if d.Name == name and d.Visible then
      on = on + 1
      local g = d:FindFirstChildOfClass("UIGradient")
      for _, k in ipairs(g and g.Color.Keypoints or {}) do
        local v = k.Value.R * 0.3 + k.Value.G * 0.59 + k.Value.B * 0.11
        lo, hi = math.min(lo, v), math.max(hi, v)
      end
    end
    if d.ClassName == "ImageLabel" and (d.Name == "Sat" or d.Name == "SatBaked") then img = img + 1 end
  end
  return on, lo, hi, img
end
local on, lo, hi, img = strips("Strip")
check(on == nBase, "每一条都显示着（" .. on .. "）")
check(hi - lo > 0.12, string.format("有明有暗，看得出沙丘的背光面（%.2f～%.2f）", lo, hi))
check(img == 0, "没有现画的图片块（上线的游戏里那种就是紫黑块）")

print("② 大地图 / 小地图")
C.mapTheme("map")
R.run(0.3)
local _, _, nBlend = C.mapReliefState()
check(nBlend == nBase and strips("Blend") == nBlend, "大地图：行和行之间叠了一层过渡（" .. nBlend .. "）")
C.mapTheme("mini")
check(strips("Blend") == 0 and strips("Strip") == nBase, "小地图：过渡层收起来")

print("③ 上飞机、下飞机")
C.mapAirTest = true
T.runUntil(function() return C.mapAirView() == true and C.mapReliefState() == true end, 30)
check(C.mapAirView() == true and C.mapReliefState() == true, "上了飞机：换成整张大图")
C.mapAirTest = false
T.runUntil(function() return C.mapAirView() == false end, 10)
R.run(0.1)
check(C.mapAirView() == false and C.mapReliefState() == true, "下了飞机：交战区那一张马上就有（留着的）")
local errs = R.errors or {}
check(#errs == 0, "没有报错：" .. table.concat(errs, " | ", 1, math.min(#errs, 3)))
T.summary()

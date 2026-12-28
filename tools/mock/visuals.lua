-- 阿哈加尔的开场、后期、云层和训练场往返。python3 tools/mock/run.py tools/mock/visuals.lua [touch]
local T = dofile(MOCK_DIR .. "/common.lua")
local R, check, CF = T.R, T.check, T.CF
local touch = TEST_ARGS:match("touch") ~= nil
if touch then R.touch, R.vpW, R.vpH = true, 844, 390 end
T.mapName, T.wtMode, T.matchMode = "hoggar", true, true
local G = T.boot()
G.fortsHold, G.aiVehOff, G.navyNoAI = true, true, true
G.Config.Bots.minPerTeam = 0
local L, RS = R.services.Lighting, R.services.ReplicatedStorage
local LL, DC = R.require(RS.LightLooks), R.require(RS.DayClock)
local day = LL.LOOK.hoggar.day
local function near(a, b) return a and math.abs(a - b) < 0.002 end
local function atm() return L:FindFirstChildOfClass("Atmosphere") end
T.runUntil(function() return L:FindFirstChild("NightGrade") ~= nil end, 60)
check(near(L.ClockTime, R.require(R.services.ReplicatedStorage:FindFirstChild("Config")).DayNight.lockDay) and near(L.Brightness, day.bright) and near(L.ExposureCompensation, day.exp), "开服即这张图的白天钟点（12-27：上午八点半前后，太阳三十四度高）的亮度与曝光")
check(atm() and near(atm().Density, day.dens) and near(atm().Haze, day.haze) and near(atm().Color.B, day.acol.B), "第一帧就是阿哈加尔的尘霾")
check(L:FindFirstChildOfClass("Sky").SkyboxBk == LL.SKY.hoggar.Bk, "天空盒是官方那套渐变天")
check(day.oamb.B > day.oamb.R and day.top.R > day.top.B and day.ccTint.B > 0.96 and day.spec <= 0.35, "冷色天光、暖色日照，保持哑光砂岩")
local smooth, last = true, nil
for minute = 0, 1440 do
  local v = LL.at("hoggar", LL.weights((minute / 60) % 24, DC))
  if not (v.bloomI >= 0 and v.bloomI < 0.5 and v.bloomT > 1 and v.rays >= 0 and v.fogs < v.foge and v.foge <= 60000 and v.fogeA == 88000)
    or (last and (math.abs(v.bright - last.bright) > 0.07 or math.abs(v.ccTint.B - last.ccTint.B) > 0.012)) then
    smooth = false
  end
  last = v
end
check(smooth, "全天逐分钟检查曝光过渡、光晕范围和雾距")
T.join("Preview", 9104, true)
local C = T.C
local flyUi = R.localPlayer.PlayerGui:FindFirstChild("Fly")
local display = flyUi and flyUi:FindFirstChild("EoView")
local side = display and display:FindFirstChild("PodPanel", true)
check(side and side:FindFirstChild("PodInfoCap") and not display.Visible, "光电侧栏随客户端创建，机库中保持隐藏")
-- 镜头放在战场上空（12-27 起大厅那三处各用自己的一套光，不再跟战场的走：rangeday.lua 查那一套）
local cam, pose = R.workspace.CurrentCamera, CF(-200000, 900, 0)
R.as("client", function() R.RenderStepped:Connect(function() cam.CFrame = pose end) end)
local function step(p)
  if p then pose = p end
  R.run(1.25, 1/20)
end
local function quality(k)
  R.as("client", function() C.setPref("gfx", k) end)
  R.run(0.4, 1/20)
end
step(CF(0, 900, 0))
local bloom, grade, rays = L:FindFirstChild("NightBloom"), L:FindFirstChild("NightGrade"), L:FindFirstChild("SunShafts")
check(C.lightKey == "hoggar" and not C.fogLegacy and atm() and near(atm().Density, day.dens) and near(C.nightClouds.Cover, day.cloudCover), "阿哈加尔晴天使用疏云和尘霾")
check(near(bloom.Intensity, day.bloomI) and near(bloom.Threshold, day.bloomT) and near(grade.Contrast, day.ccC), "开场与客户端调色一致")
check(bloom.Enabled == (not touch) and C.farBlur.Enabled == (not touch), "自动画质按设备选择泛光和景深")
quality("low")
check(not L.GlobalShadows and not bloom.Enabled and not rays.Enabled and not C.farBlur.Enabled, "低档关闭阴影、泛光、光束和景深")
quality("mid")
check(L.GlobalShadows and bloom.Enabled and C.farBlur.Enabled and near(C.farBlur.FarIntensity, 0.026), "中档恢复细节并减轻远处模糊")
quality("ultra")
check(C.gfx == "ultra" and rays.Enabled == (not touch) and near(L.ShadowSoftness, day.shadow), "极高档恢复阴影，手机仍关闭太阳光束")
local zone = C.Map.Zones.RANGE
step(CF(zone.x, 100, zone.z))
local first = atm()
check(C.lightKey == "range" and first and not C.fogLegacy and near(first.Density, LL.LOOK.range.day.dens), "训练场按需创建大气")
check(near(C.nightClouds.Cover, 0.64) and near(C.farBlur.FarIntensity, 0.06), "训练场保留原云量和景深")
step(CF(0, 900, 0))
check(not C.fogLegacy and near(atm().Density, day.dens) and near(C.nightClouds.Cover, day.cloudCover), "返回后恢复沙漠，天气无残留")
step(CF(zone.x, 100, zone.z))
check(first and first == atm(), "再次进入训练场复用大气")
quality("auto")
check(bloom.Enabled == (not touch) and C.farBlur.Enabled == (not touch), "切回自动档按设备恢复后期")
step(CF(-200000, 900, 0))
check(C.lightKey == "hangar", "机库里用机库自己的光（" .. tostring(C.lightKey) .. "）")
check(#R.errors == 0, "没有运行错误")
T.summary()

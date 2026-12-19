-- 核爆画面放大（模拟器，只测客户端）：python3 tools/mock/run.py tools/mock/nukefx.lua
--   用户 11-28 夜「核弹爆炸要有更大的效果哈」：落地爆炸放大以后（2000 磅炸弹整团半径 135 格），核爆整个放大一倍（Config.Nuke.vis = 2）——
--   ① 爆后不久火球半径五百格以上（原来三百）
--   ② 一分钟：蘑菇云头半径一千二以上、升到离地三千格以上（原来七百、一千八），底浪推到两千格以上（原来一千二）；
--      云头比零件上限 2048 格还大：球形网格放大；烟柱超过 2048 格接第二段
--   ③ 两分多钟后全收掉、零件删干净；全程没有报错
--   （tools/mock/nuke.lua 整条流程的准备还用老地图的出生点 camp / fleet，现在只有雪山图，人生不出来——那个测试早就跑不通，这里单测画面）
local T = dofile(MOCK_DIR .. "/common.lua")
pcall(function() io.stdout:setvbuf("line") end)
local R, V3 = T.R, T.V3
local check = T.check

local G = T.boot()
G.fortsHold = true
G.Config.Bots.minPerTeam = 0
G.aiVehOff = true
T.runUntil(function() return G.worldReady end, 900)
local me = T.join("P1", 9961, true)
T.runUntil(function() return G.round ~= nil and G.P[me] ~= nil end, 30)
T.leaveMenu()
R.run(1)
local C = T.C
check(G.Config.Nuke.vis == 2, "Config.Nuke.vis = 2")
local Map = G.Map
local tp = Map.POINTS[1]
local gy = math.max(Map.ground(tp.x, tp.z), 0)
local p = V3(tp.x, gy + 120, tp.z)
R.workspace.CurrentCamera.CFrame = R.CFrame.lookAt(p + V3(0, 600, 9000), p)
local e0 = #R.errors
R.as("client", function() C.nukeEvent({ k = "nuke", p = p, gy = gy, team = "def", r = 950, r2 = 2000 }) end)
R.run(1.2)
local fx = R.workspace:FindFirstChild("NukeFx")
check(C.nukeActive() == 1 and fx and #fx:GetChildren() > 60, string.format("核爆在画（%d 个零件）", fx and #fx:GetChildren() or 0))
local d1 = C.nukeDbg()
print(string.format("   爆后 1 秒：火球半径 %.0f 格", d1 and d1.fb or -1))
check(d1 and d1.fb >= 500, "火球半径五百格以上（原来三百）")
R.run(59)
local d2 = C.nukeDbg()
print(string.format("   一分钟：云头半径 %.0f 格、离地 %.0f 格，烟柱 %.0f 格，底浪推到 %.0f 格", d2 and d2.Rc or -1, d2 and d2.hc or -1, d2 and d2.stem or -1, d2 and d2.base or -1))
check(d2 and d2.Rc >= 1200 and d2.hc >= 3000 and d2.base >= 2000, "云头半径一千二以上、升到三千格以上，底浪两千格以上（原来七百、一千八、一千二）")
local meshBig, stemTwo = false, 0
for _, x in ipairs(fx:GetChildren()) do
  local m = x:FindFirstChildOfClass("SpecialMesh")
  if m and m.Scale.X > 1.01 then meshBig = true end
  if x:IsA("BasePart") and x.Shape == R.Enum.PartType.Cylinder and x.Transparency < 0.95 and x.Size.X > 300 then stemTwo = stemTwo + 1 end
end
check(meshBig, "云头比零件上限 2048 格还大：球形网格放大")
check(stemTwo >= 2, "烟柱超过 2048 格：接了第二段（" .. stemTwo .. " 段）")
R.run(75)
check(C.nukeActive() == 0, "两分多钟后收掉了")
check(fx and #fx:GetChildren() == 0, "零件都删了（剩 " .. tostring(fx and #fx:GetChildren()) .. " 个）")
check(#R.errors == e0, "没有报错：" .. table.concat(R.errors, " | ", e0 + 1):sub(1, 600))
T.summary()

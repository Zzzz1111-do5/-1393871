-- 战雷式对局（机库出击）里开防空车：雷达屏、雷达开机 / 关机（模拟器）：python3 tools/mock/run.py tools/mock/wtaa.lua [veh=ru_pantsir]
--   用户 12-02「aa车没有雷达画面 没有雷达开机关机这个机制」——aaradar.lua / aafcs.lua 是老的据点模式（步兵走过去上车）测的；
--   这里照用户实际玩的那一路：阵容里放一辆防空车、匹配、出击、坐在车里
--   ① 开战后左边一块圆的雷达屏（AaRadar）、上面一行雷达状态（AaRadarIcon），写着按什么键
--   ② 按 0 关雷达：状态写「雷达关」、屏上扫描线停、服务器那边车上 RadarOn = false；再按 0 开回来
--   ③ 开机不是一下就好：关了再开要自检、预热几秒（屏中间 BIT 和进度，前六成扫描线不转、后四成慢慢转起来），预热完才发现目标
local T = dofile(MOCK_DIR .. "/common.lua")
pcall(function() io.stdout:setvbuf("line") end)
local R = T.R
local check = T.check

local VEH = (TEST_ARGS and TEST_ARGS:match("veh=(%S+)")) or "ru_pantsir"
T.wtMode = true
T.matchMode = true
local G = T.boot()
G.fortsHold = true
G.navyNoAI = true
G.Config.Bots.minPerTeam = 0
G.Config.Match.wait = 4
T.runUntil(function() return G.worldReady end, 900)
local me = T.join("P1", 9711, true)
T.runUntil(function() return G.round ~= nil end, 30)
local P = G.P[me]
local C = T.C
T.leaveMenu()
R.run(1)
-- 阵容里只放这一辆防空车（研究完、买下）
local t = G.treeOf(P)
local nat = VEH:match("^(%a+)_")
t.nat = nat
t.res[VEH], t.own[VEH] = true, true
t.lineup[nat] = { VEH }
R.run(0.5)
T.act("matchJoin", VEH)
T.runUntil(function() return G.round.phase == "prep" end, 15)
R.run(1)
T.runUntil(function() return P.vehicle ~= nil or T.findNamed("SpawnGo") ~= nil end, 10)
if not P.vehicle and T.findNamed("SpawnGo") then T.press(T.findNamed("SpawnGo")) end
T.runUntil(function() return P.vehicle ~= nil end, 10)
check(P.vehicle ~= nil and P.vehicle.def and P.vehicle.def.cat == "aa", "坐进了防空车（" .. tostring(P.vehicle and P.vehicle.def and P.vehicle.def.id) .. "）")
if not P.vehicle then T.summary() return end
T.runUntil(function() return G.round.phase == "battle" end, 60, 1 / 10)
R.run(1.5)

local pg = R.localPlayer.PlayerGui
local function find(name)
  for _, d in ipairs(pg:GetDescendants()) do if d.Name == name then return d end end
end
local function shown(d)
  while d and d ~= pg do
    if d:IsA("ScreenGui") then return d.Enabled end
    if d:IsA("GuiObject") and not d.Visible then return false end
    d = d.Parent
  end
  return d ~= nil
end
print("① 雷达屏（坐进来先开机：自检、预热完才搜索）")
T.runUntil(function() return C.aaRadarPower and C.aaRadarPower() == "on" end, 10, 0.1)
check(C.aaFcsActive and C.aaFcsActive(), "防空火控开着（G.aaFcsActive）")
local ppi, icon = find("AaRadar"), find("AaRadarIcon")
check(ppi ~= nil and shown(ppi), "左边一块圆的雷达屏（AaRadar）看得见")
check(icon ~= nil and shown(icon) and icon.Text ~= "", "雷达状态一行：" .. tostring(icon and icon.Text))
local sweep = find("AaSweep")
local r0 = sweep and sweep.Rotation
R.run(0.4)
check(sweep and sweep.Rotation ~= r0, string.format("扫描线在转（%.0f° → %.0f°）", r0 or -1, sweep and sweep.Rotation or -1))

local shotDir = TEST_ARGS and TEST_ARGS:match("shot=(%S+)")
if shotDir then
  local dump = dofile(MOCK_DIR .. "/uidump.lua")
  dump(T, me, shotDir .. "/wtaa.json", true)
end

print("② 按 0 关机：扫描线减速停下、屏中间 OFF")
local em = P.vehicle.model
check(em ~= nil and em:GetAttribute("RadarOn") == true, "出击时先开了机、预热完了（车上 RadarOn = true）")
local function shot(name)
  if shotDir then
    local dump = dofile(MOCK_DIR .. "/uidump.lua")
    dump(T, me, shotDir .. "/" .. name .. ".json", true)
  end
end
T.key(R.Enum.KeyCode.Zero, true)
R.run(0.05)
T.key(R.Enum.KeyCode.Zero, false)
R.run(0.3)
check(em:GetAttribute("RadarOn") == false, "按 0：服务器那边雷达关了（RadarOn = false）")
check(icon.Text:find("关") ~= nil or icon.Text:find("OFF") ~= nil, "状态写着关机：" .. icon.Text)
local off = find("AaRadarOff")
check(off ~= nil and shown(off) and off.Text == "OFF", "屏中间 OFF：" .. tostring(off and off.Text))
R.run(1)
local r1 = sweep.Rotation
R.run(0.5)
check(not shown(sweep) or sweep.Rotation == r1, "关机以后扫描线停了")
shot("wtaa_off")

print("③ 再按 0 开机：先自检、预热（这几秒不发射、看不到目标），预热完才开始搜索")
local rd = R.require(R.services.ReplicatedStorage:FindFirstChild("GroundRadars")).of(P.vehicle.def.id)
local bootT = rd and rd.boot or 3
T.key(R.Enum.KeyCode.Zero, true)
R.run(0.05)
T.key(R.Enum.KeyCode.Zero, false)
R.run(0.4)
local pw, k = C.aaRadarPower()
check(pw == "boot" and em:GetAttribute("RadarOn") == false and type(em:GetAttribute("RadarBoot")) == "number",
  string.format("开机中：自检（%s %.0f%%），还没发射（RadarOn = %s）", tostring(pw), (k or 0) * 100, tostring(em:GetAttribute("RadarOn"))))
check(off.Text:find("BIT") ~= nil and shown(off), "屏中间 BIT 和进度：" .. off.Text)
check(icon.Text:find("自检") ~= nil or icon.Text:find("BIT") ~= nil, "状态写着自检：" .. icon.Text)
R.run(bootT * 0.45)
shot("wtaa_boot1")
check(not shown(sweep), "前六成：扫描线还没转起来")
R.run(bootT * 0.3)
local ra = sweep.Rotation
R.run(0.1)
check(shown(sweep) and sweep.Rotation ~= ra, "后四成：天线起转，扫描线慢慢转起来")
shot("wtaa_boot2")
T.runUntil(function() return em:GetAttribute("RadarOn") == true end, bootT + 2, 0.1)
R.run(0.2)
check(em:GetAttribute("RadarOn") == true and C.aaRadarPower() == "on", string.format("预热完（%.0f 秒）：开着、在搜索", bootT))
check(icon.Text:find("搜索") ~= nil or icon.Text:find("SEARCH") ~= nil, "状态写着搜索：" .. icon.Text)
check(not shown(off), "屏中间的字收起来了")
check(#R.errors == 0, "没有报错：" .. table.concat(R.errors, " | "))
T.summary()

-- 吊舱画面的界面拍一张（模拟器）：python3 tools/mock/run.py tools/mock/podshot.lua shot=<目录>
--   12-02 用户「吊舱在白天看东西发白 给我改成这个ui」（战雷吊舱截图）：绿色航向带、大十字（外四段长线 + 里面小十字、小方框、四个斜刻度）、
--   十字下面距离（米）、下面两个折角、左边一列节流阀 / 速度 / 高度 / 热焰弹 / 干扰箔；原来那套 MFD 的字收起来。只看界面，吊舱的功能不动
--   ① 进吊舱：新的那几样都显示着、原来的模式字 / 倍率 / 指北 / 右边一栏都收了
--   ② 距离写米、航向带按镜头方位排、左边一列有数
--   shot=：界面写成 JSON（tools/mock/hud_render.py 画图）
local T = dofile(MOCK_DIR .. "/common.lua")
local R, V3, CF = T.R, T.V3, T.CF
local check = T.check

local G = T.boot()
T.runUntil(function() return G.worldReady end, 120)
G.fortsHold = true
G.Config.Bots.minPerTeam = 0
local me = T.join("P1", 7611, true)
T.runUntil(function() return G.round and G.round.phase == "battle" end, 200)
local P = G.P[me]
P.team = "atk"
me.Team = G.TEAM.atk
me.Neutral = false
me:SetAttribute("Side", "atk")
G.pushOne(P)
R.run(1)
local C = T.C
T.act("deploy", "rifle", G.Map.LANDONLY and "baseAir" or "af2")
R.run(2)
local p0 = me.Character.HumanoidRootPart.Position
local x, z = p0.X, p0.Z
local cf = CF(x, math.max(G.Map.ground(x, z), 0) + 160, z)
local e = G.spawnAircraft("atk", "ah64e", cf, nil, P)   -- 挂地狱火（激光弹）：激光照射器用得上
me.Character:PivotTo(cf * CF(4, 0, 0))
T.act("enterVeh", e.id)
R.run(0.3)
local st = C.fly
check(st ~= nil and st.pilot, "坐进直升机")
if st then st.ground, st.rpm, st.hover, st.hv, st.vel = false, 100, true, V3(0, 0, 0), V3(0, 0, 0) end
R.run(1.5)
T.tap(R.Enum.KeyCode.P)
R.run(1)
st = C.fly
check(st and st.eo == true, "进了吊舱")
local gui = me.PlayerGui:FindFirstChild("Fly")
local function find(name)
  for _, d in ipairs(gui:GetDescendants()) do if d.Name == name then return d end end
  return nil
end
local function vis(o)
  while o and o ~= gui do
    if o:IsA("GuiObject") and not o.Visible then return false end
    o = o.Parent
  end
  return o == gui
end
print("① 新的那几样（12-06 夜照战雷：进吊舱默认不稳定——正中实心小方点、没有跟踪的四个角；斜刻度和距离只在开着激光时有）")
for _, n in ipairs({ "WtPod", "PodCrossOut", "PodCrossIn", "PodCrossCap", "PodBracket", "PodLos", "PodSquare", "PodHdgTick", "PodHdgLabel", "PodHdgCaret", "PodInfoCap", "PodInfoVal" }) do
  local o = find(n)
  check(o ~= nil and vis(o), n .. " 显示着")
end
for _, n in ipairs({ "PodGate", "PodDiag", "PodRange" }) do
  local o = find(n)
  check(o ~= nil and not vis(o), n .. " 没稳定 / 没开激光时不画")
end
-- 颜色：主瞄准线白色带半透明黑边（12-14 用户「主瞄准线就别搞成绿色了」；绿色留给目标框）；航向带、转角框还是战雷平显默认的纯绿
do
  local o = find("PodCrossOut")
  local c = o and o.BackgroundColor3
  local sk = o and o:FindFirstChildOfClass("UIStroke")
  check(c and c.R > 0.95 and c.G > 0.95 and c.B > 0.95 and sk ~= nil and sk.Color.R < 0.1 and sk.Transparency < 0.8,
    string.format("十字白色、描黑边（%.0f, %.0f, %.0f）", c and c.R * 255 or -1, c and c.G * 255 or -1, c and c.B * 255 or -1))
  local sq = find("PodSquare")
  local cs = sq and sq.BackgroundColor3
  check(cs and cs.R > 0.95 and cs.G > 0.95 and cs.B > 0.95, "正中的小方点也是白的")
  local b = find("PodBracket")
  local cb = b and b.BackgroundColor3
  check(cb and cb.R < 0.05 and cb.G > 0.95, "下面的转角框还是绿的")
end
-- 几何（屏高的比例，战雷官方截图量的）：外十字 0.1302～0.2316 H、内十字 0.0135～0.0608 H
do
  local vs = R.workspace.CurrentCamera.ViewportSize
  local H = vs.Y
  local cy = vs.Y / 2
  local outs, ins = {}, {}
  for _, d in ipairs(gui:GetDescendants()) do
    if d.Name == "PodCrossOut" and math.abs(d.Rotation % 180 - 90) < 1 then table.insert(outs, d) end
    if d.Name == "PodCrossIn" and math.abs(d.Rotation % 180 - 90) < 1 then table.insert(ins, d) end
  end
  local function span(f)
    local y = f.Position.Y.Offset
    local L = f.Size.X.Offset
    return math.abs(y - cy) - L / 2, math.abs(y - cy) + L / 2
  end
  local okO, okI = #outs == 2, #ins == 2
  for _, f in ipairs(outs) do
    local a, b = span(f)
    if math.abs(a / H - 0.1302) > 0.002 or math.abs(b / H - 0.2316) > 0.002 then okO = false end
  end
  for _, f in ipairs(ins) do
    local a, b = span(f)
    if math.abs(a / H - 0.0135) > 0.002 or math.abs(b / H - 0.0608) > 0.002 then okI = false end
  end
  check(okO, "外十字 0.1302～0.2316 H")
  check(okI, "内十字 0.0135～0.0608 H")
end
for _, n in ipairs({ "EoMode", "EoBearing", "TgpSide", "EoGimbal", "EoHeading", "EoHint", "Cross", "Vignette" }) do
  local o = find(n)
  check(o == nil or not vis(o), n .. " 收起来了")
end
print("② 内容")
local labs = {}
for _, d in ipairs(gui:GetDescendants()) do if d.Name == "PodHdgLabel" and vis(d) then table.insert(labs, d.Text) end end
check(#labs >= 4, "航向带上有几个数：" .. table.concat(labs, " "))
local caps = {}
for _, d in ipairs(gui:GetDescendants()) do if d.Name == "PodInfoCap" and vis(d) and d.Text ~= "" then table.insert(caps, d.Text) end end
local vals = {}
for _, d in ipairs(gui:GetDescendants()) do if d.Name == "PodInfoVal" and vis(d) and d.Text ~= "" then table.insert(vals, d.Text) end end
-- 战雷：节流阀 / 表速 / 速度（没有高度），挂着的武器，- 热焰弹 / - 干扰箔
local capS = table.concat(caps, " ")
check(capS:find("节流阀", 1, true) and capS:find("表速", 1, true) and capS:find("热焰弹", 1, true) and not capS:find("高度", 1, true) and #vals >= 5,
  "左边一列：" .. capS .. " ｜ " .. table.concat(vals, " / "))
local cc = R.services.Lighting:FindFirstChild("EoCC")
-- 一进去热成像白热（12-02）：地面压成均匀的灰（DayNight：太阳弱、环境光中性灰、天光反照 0），车辆高亮留三成透明
local Lt = R.services.Lighting
local hl = R.services.Workspace.CurrentCamera:FindFirstChild("EoHeat")
check(cc and cc.Enabled and cc.Saturation <= -1 and Lt.Brightness <= 0.5 and Lt.EnvironmentDiffuseScale == 0 and hl and hl.Enabled and hl.FillTransparency > 0.2,
  string.format("热成像：黑白、地面压平成灰（太阳 %.2f、环境光 %.0f）、车辆高亮", Lt.Brightness, Lt.OutdoorAmbient.R * 255))
-- B：白热 ↔ 黑热（战雷「热成像配色」）
T.tap(R.Enum.KeyCode.B)
R.run(0.2)
check(hl and hl.Enabled and hl.FillColor.R < 0.1, "B：换成黑热（车辆高亮变黑）")
T.tap(R.Enum.KeyCode.B)
R.run(0.2)
check(hl and hl.FillColor.R > 0.9, "再按 B：回到白热")
-- V：热成像 ↔ 电视（战雷「切换夜视模式」；现代吊舱的电视通道是彩色的白天画面）
T.tap(R.Enum.KeyCode.V)
R.run(0.2)
check(cc.Enabled and cc.Saturation >= 0 and Lt.Brightness > 0.5 and not (hl and hl.Enabled), string.format("V 一下到电视：彩色（饱和度 %.2f）、光照回到白天（太阳 %.2f）", cc.Saturation, Lt.Brightness))
T.tap(R.Enum.KeyCode.V)
R.run(0.2)
check(hl and hl.Enabled and hl.FillColor.R > 0.9, "再按 V：回到热成像（记着是白热）")
-- 开激光：斜刻度（白）和距离出来
T.tap(R.Enum.KeyCode.Semicolon)
R.run(0.2)
check(st.laserOn == true and vis(find("PodDiag")) and vis(find("PodRange")), "按 ; 开激光：斜刻度、距离出来")
local rng = find("PodRange")
check(rng and (rng.Text:match("^%d+ 米$") or rng.Text:match("^%d+ m$")), "距离写整数米：" .. tostring(rng and rng.Text))
T.tap(R.Enum.KeyCode.Semicolon)
R.run(0.2)
check(st.laserOn ~= true and not vis(find("PodDiag")), "再按 ; 关激光：斜刻度收起")
-- Y：瞄准具稳定 → 正中的小方点换成四个 L 角
T.tap(R.Enum.KeyCode.Y)
R.run(0.3)
check(st.tgp ~= nil and vis(find("PodGate")) and not vis(find("PodSquare")), "按 Y 稳定：四个 L 角、小方点收起")
T.tap(R.Enum.KeyCode.Y)
R.run(0.3)
if st.tgp and st.tgp.em then T.tap(R.Enum.KeyCode.Y) R.run(0.3) end   -- 十字下面正好有车：第二下锁了车，第三下才放开
check(st.tgp == nil and vis(find("PodSquare")), "再按 Y 放开：回到小方点")
local shotDir = TEST_ARGS and TEST_ARGS:match("shot=(%S+)")
if shotDir then
  local dump = dofile(MOCK_DIR .. "/uidump.lua")
  dump(T, me, shotDir .. "/pod.json", true)
end
check(#R.errors == 0, "没有报错：" .. table.concat(R.errors, " | "):sub(1, 400))
T.summary()

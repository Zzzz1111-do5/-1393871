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
local e = G.spawnAircraft("atk", "z20", cf, nil, P)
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
print("① 新的那几样")
for _, n in ipairs({ "WtPod", "PodCrossOut", "PodCrossIn", "PodDiag", "PodBracket", "PodSquare", "PodRange", "PodHdgTick", "PodHdgLabel", "PodInfoCap", "PodInfoVal" }) do
  local o = find(n)
  check(o ~= nil and vis(o), n .. " 显示着")
end
for _, n in ipairs({ "EoMode", "EoBearing", "TgpSide", "EoGimbal", "EoHeading", "EoHint", "Cross", "Vignette" }) do
  local o = find(n)
  check(o == nil or not vis(o), n .. " 收起来了")
end
print("② 内容")
local rng = find("PodRange")
check(rng and (rng.Text:match("^%d+ 米$") or rng.Text:match("^%d+ m$")), "距离写米：" .. tostring(rng and rng.Text))
local labs = {}
for _, d in ipairs(gui:GetDescendants()) do if d.Name == "PodHdgLabel" and vis(d) then table.insert(labs, d.Text) end end
check(#labs >= 4, "航向带上有几个数：" .. table.concat(labs, " "))
local vals = {}
for _, d in ipairs(gui:GetDescendants()) do if d.Name == "PodInfoVal" and vis(d) then table.insert(vals, d.Text) end end
local filled = 0
for _, s in ipairs(vals) do if s ~= "" then filled = filled + 1 end end
-- 六行：节流阀 / 速度 / 高度 / 选着的弹（选着机炮时空着）/ 热焰弹 / 干扰箔
check(#vals == 6 and filled >= 5 and vals[1] ~= "", "左边一列：" .. table.concat(vals, " / "))
local cc = R.services.Lighting:FindFirstChild("EoCC")
-- 一进去热成像白热（12-02）：地面压成均匀的灰（DayNight：太阳弱、环境光中性灰、天光反照 0），车辆高亮留三成透明
local Lt = R.services.Lighting
local hl = R.services.Workspace.CurrentCamera:FindFirstChild("EoHeat")
check(cc and cc.Enabled and cc.Saturation <= -1 and Lt.Brightness <= 0.5 and Lt.EnvironmentDiffuseScale == 0 and hl and hl.Enabled and hl.FillTransparency > 0.2,
  string.format("热成像：黑白、地面压平成灰（太阳 %.2f、环境光 %.0f）、车辆高亮", Lt.Brightness, Lt.OutdoorAmbient.R * 255))
T.tap(R.Enum.KeyCode.V)
R.run(0.2)
T.tap(R.Enum.KeyCode.V)
R.run(0.2)
check(cc.Enabled and cc.Brightness < 0 and Lt.Brightness > 0.5, string.format("V 两下到电视：压暗了（亮度 %.2f）、光照回到白天（太阳 %.2f）", cc.Brightness, Lt.Brightness))
T.tap(R.Enum.KeyCode.V)
R.run(0.2)
local shotDir = TEST_ARGS and TEST_ARGS:match("shot=(%S+)")
if shotDir then
  local dump = dofile(MOCK_DIR .. "/uidump.lua")
  dump(T, me, shotDir .. "/pod.json", true)
end
check(#R.errors == 0, "没有报错：" .. table.concat(R.errors, " | "):sub(1, 400))
T.summary()

-- 坦克炮长瞄准镜（Client/GunSight.lua + ReplicatedStorage/SightDefs.lua）、车长望远镜——用户 11-27：「坦克的开镜你直接去按照战雷的做」+ 截图「这个样子」、
--   「然后再做一个望远镜」；11-26：「照真镜子重画」（白天黑色细线、上方各弹种表尺 + 指示线、两边每格 4 密位、左下 2.7 米测距曲线、按密位随倍率缩放）
--   python3 tools/mock/run.py tools/mock/gunsight.lua [shot=<目录>]（shot：各画面的界面写成 JSON，tools/mock/hud_render.py 画图）
--   12-27 起每辆车一套真镜子（Client/SightArt.lua、SightDefs.S.REAL）：
--   ① 59 式白天开镜：苏式老镜子——正中尖角、两边每 8 密位一个小尖角、上面一根横线和各弹种的距离表、下沿待发灯 + 滚轮读数
--   ② 分划按密位随倍率缩放：3.5 → 7 倍，横线上的小尖角跟着放大（按 tan 算）
--   ③ PageUp / PageDown：装定每次 100 米，滚轮读数走到那个数，距离表整块往下滑这一发弹的抬高量
--   ④ 镜头一下转过去、炮塔追不上：镜里不画鼠标的圈，画面中心一直是炮指的方向；车外转着视角方位刻度才浮出来
--   ⑤ 弹药栏、左下损伤图在镜里也画；烟幕那格写 M、望远镜那格写 C
--   ⑥ 望远镜：C 打开（8 倍、两个圆、密位刻度）、R 车长估距（打到前面 500 米那辆车）、C 收起；望远镜里 Shift 直接进炮长瞄准镜
--   ⑦ 别的镜子各一辆：视频镜（T-90M，激光测距的数写在底下）、距离盘（T-72B）、数码管（M1A2、T-80B）、距离环（虎式）、热像的屏幕
local T = dofile(MOCK_DIR .. "/common.lua")
local R, V3, CF, Enum = T.R, T.V3, T.CF, T.Enum
local check = T.check
local SHOT = TEST_ARGS:match("shot=(%S+)")

local G = T.boot()
R.services.Workspace:SetAttribute("DayFix", 12.5)   -- 正午（钟点）：白天的光学通道（黑线分划）
G.fortsHold = true
G.navyNoAI = true
G.aiVehOff = true
G.Config.Bots.minPerTeam = 0
G.allowInfantry = true
T.runUntil(function() return G.worldReady end, 900)
if G.botsClear then G.botsClear() end
local me = T.join("P1", 8311, true)
T.runUntil(function() return G.round and (G.round.phase == "prep" or G.round.phase == "battle") end, 30)
R.services.Workspace:SetAttribute("DayFix", 12.5)
R.run(0.5)
local P = G.P[me]
P.team = "def"
me.Team = G.TEAM.def
me.Neutral = false
me:SetAttribute("Side", "def")
G.pushOne(P)
R.run(1)
local C = T.C
if C.menuShown and C.menuShown() then C.menuEnter() end
T.actAs(me, "deploy", "rifle", "base")
T.runUntil(function() return P.alive and P.char ~= nil end, 15)
R.run(1)
check(P.alive, "出生了")
local RS = R.services.ReplicatedStorage
local VD = R.require(RS:FindFirstChild("VehDefs"))
local SD = R.require(RS:FindFirstChild("SightDefs"))
local BAL = R.require(RS:FindFirstChild("Ballistics"))
local Map = G.Map
local cam = R.services.Workspace.CurrentCamera

local function find(name, root)
  for _, d in ipairs((root or me.PlayerGui):GetDescendants()) do
    if d.Name == name then return d end
  end
end
local function shown(f) return f ~= nil and T.visible(f) end
local function visibleKids(root, name)
  local n = 0
  if root then for _, f in ipairs(root:GetChildren()) do if f.Name == name and f.Visible then n = n + 1 end end end
  return n
end
-- 分划画布里写着 text 的字（ax：0 左对齐 / 0.5 居中 / 1 右对齐）
local function retText(text, ax)
  local rc = find("Reticle")
  for _, t in ipairs(rc and rc:GetChildren() or {}) do
    if t.Name == "T" and t.Visible and t.Text == text and (ax == nil or math.abs(t.AnchorPoint.X - ax) < 0.01) then return t end
  end
end

-- 车放在离人不远的平地上，前方 500 米再放一辆靶车（望远镜估距打它）
local hrp = me.Character and me.Character:FindFirstChild("HumanoidRootPart")
local home = hrp and hrp.Position or V3(0, 0, 0)
local function flatAt(x, z) return Map.isLand(x, z) and Map.height(x, z) > 2 and Map.slope(x, z) < 0.25 end
local spot
for _, rr in ipairs({ 30, 60, 120, 240, 400 }) do
  for k = 0, 23 do
    local a = k / 24 * math.pi * 2
    local x, z = home.X + math.cos(a) * rr, home.Z + math.sin(a) * rr
    if flatAt(x, z) and flatAt(x + 12, z) then spot = { x = x, z = z } break end
  end
  if spot then break end
end
check(spot ~= nil, "找到放车的平地")
if not spot then T.summary() return end

local function mount(vid)
  local def = VD.get(vid)
  local e = G.newVehicle("def", vid, G.vehBaseAt(def, spot.x, spot.z, V3(0, 0, -1)))
  R.run(0.5)
  local h2 = me.Character and me.Character:FindFirstChild("HumanoidRootPart")
  if h2 then h2.CFrame = CF(spot.x + 10, Map.height(spot.x + 10, spot.z) + 3, spot.z) end
  R.run(0.3)
  T.act("enterVeh", e.id)
  R.run(1)
  return e
end
local function dismount(e)
  T.remoteAs(me, "Drive", { op = "exit" })
  R.run(1)
  if e.model then G.removeEnt(e) end
  R.run(0.3)
end
local function settle(t) R.run(t or 1.2) end

print("① 59 式白天开镜（苏式老镜子 ТШ2）")
local e = mount("type59")
local st = C.drive
check(P.vehicle == e and st ~= nil, "坐上了 59 式")
if not st then T.summary() return end
R.as("client", function() C.driveSetSight(true) end)
settle()
local gs = C.gunSight
local function S0() return gs.art.state() end
local function lines(L) local n = 0 for i = 1, L.nf do if L.F[i].Visible then n = n + 1 end end return n end
local function word(L, str) for i = 1, L.nt do if L.T[i].Visible and L.T[i].Text == str then return L.T[i] end end end
local function midX(t) return t.Position.X.Offset + (t.Size.X.Offset - 1) / 2 - math.floor(cam.ViewportSize.X / 2) end
-- 横向的尖角：离中心最近的那一对在多少像素（8 密位）；正中那个大的不算
local function chev8(L)
  local b = nil
  for i = 1, L.nt do
    local t = L.T[i]
    if t.Visible and t.Text == "Λ" then
      local x = midX(t)
      if x > 3 and (b == nil or x < b) then b = x end
    end
  end
  return b
end
-- 滚轮读数上现在的数（四个转筒，露在窗口里的那个字）
local function drumText()
  local d = find("Drum", S0().box)
  local t = ""
  for _, c in ipairs(d and d:GetChildren() or {}) do
    if c.Name == "Cell" then
      for _, k in ipairs(c:GetChildren()) do if k.Name == "D" and math.abs(k.Position.Y.Offset) <= 1 then t = t .. k.Text break end end
    end
  end
  return t
end
local function geomNow() return gs.geom(cam.FieldOfView, 6000) end
local a0 = S0()
check(C.gunSightFamily == "tsh" and a0.on and a0.art.Visible, "59 式是苏式老镜子（" .. tostring(C.gunSightFamily) .. "）")
-- 倍率 → 视场照战雷（水平 73° ÷ 倍率）：59 式最低 3.5 倍，竖直视场 11.8°
check(math.abs(cam.FieldOfView - SD.fovOf(3.5)) < 0.3 and math.abs(SD.fovOf(3.5) - 11.82) < 0.05, string.format("3.5 倍的视场 %.2f°（照战雷 11.82°）", cam.FieldOfView))
check(lines(a0.FX) >= 12 and lines(a0.SC) >= 20, string.format("分划画出来了（固定的 %d 根线、距离表 %d 根）", lines(a0.FX), lines(a0.SC)))
check(a0.FX.F[1].BackgroundColor3.R < 0.1 and a0.FX.F[1].BackgroundColor3.G < 0.1, "白天：刻的线是黑的")
check(word(a0.FX, "БР") ~= nil and word(a0.FX, "П") ~= nil and #a0.cls >= 3, string.format("上面一排距离表：%d 种弹加并列机枪，写着弹种代号", #a0.cls - 1))
local eyeF = find("Eyepiece")
check(not shown(eyeF), "全屏开镜：没有圆形目镜")
local am = BAL.AMMO[st.fcs.am]
check(am ~= nil and st.fcs.R == nil and a0.scale == 0 and drumText() == "0000", "不装定就是 0：滚轮写 0000（" .. drumText() .. "），距离表的「0」压在横线上")
check(a0.strip ~= nil and find("Bulb", a0.box) ~= nil and find("Bulb", a0.box).BackgroundColor3.G > 0.6, "下沿那条黑的上面：待发灯亮着绿的")
check(not shown(find("Tape")), "真镜子里没有方位刻度")
check(word(a0.FX, "8") ~= nil and word(a0.FX, "32") ~= nil, "横向刻度写数：8 16 24 32")
-- 光学感（用户 11-27「没有3a游戏的感觉」）：四边渐黑的暗角、进镜对焦的模糊放完撤掉
-- 12-03 用户（发了第五十六包那一版的截图）「坦克开镜你先给我恢复这个 aa车不用」：坦克镜退回四边各一块黑底 + 透明度渐变（外沿纯黑、往里变透明），
--   没有圆框（圆框、圆环只给防空镜）
do
  local sv = me.PlayerGui:FindFirstChild("SightVig")
  local gs = sv and sv:FindFirstChild("Vig")
  gs = gs and gs:FindFirstChild("Mask")   -- 遮罩单独一层（开火一震时整个挪一点）   -- 12-04：暗角单独一层、垫在所有界面下面（战雷：镜里比分条、弹药栏、损伤图、小地图照样亮）
  check(sv ~= nil and sv.Enabled and sv.DisplayOrder < 0, "暗角垫在界面下面（DisplayOrder " .. tostring(sv and sv.DisplayOrder) .. "）")
  local vp = cam.ViewportSize
  -- 12-27：圆框 = Roblox 自带的一张软边圆洞（rbxasset ui/VR/edgeBlur.png）叠一到三张 + 四条黑边；图上离圆心多少像素、多黑（逐像素量的）
  local EA = { { 80, 0.014 }, { 90, 0.049 }, { 100, 0.118 }, { 110, 0.233 }, { 120, 0.39 }, { 130, 0.568 }, { 140, 0.729 }, { 150, 0.854 }, { 160, 0.934 }, { 170, 0.973 }, { 180, 0.992 }, { 190, 1 } }
  local function edgeA(px)
    if px <= 70 then return 0 end
    if px <= 80 then return 0.014 * (px - 70) / 10 end
    for q = 2, #EA do if px <= EA[q][1] then return EA[q - 1][2] + (EA[q][2] - EA[q - 1][2]) * (px - EA[q - 1][1]) / 10 end end
    return 1
  end
  local function opAt(imgs, r)
    local t = 1
    for _, m in ipairs(imgs) do t = t * (1 - edgeA(r / (m.Size.X.Offset / 512))) end
    return 1 - t
  end
  local imgs, old = {}, 0
  for _, f in ipairs(gs and gs:GetChildren() or {}) do
    if f.Name == "VigEdge" and f.Visible then table.insert(imgs, f) end
    if (f.Name == "VigP" or f.Name == "VigG" or f.Name == "VigR" or f.Name == "VigOut") and f.Visible then old = old + 1 end
  end
  check(#imgs == 1 and old == 0 and imgs[1].Image == "rbxasset://textures/ui/VR/edgeBlur.png", string.format("坦克镜：软边圆洞的贴图一张（%d 张），没有渐变块、方框、圆环（%d）", #imgs, old))
  local SDx = R.require(R.services.ReplicatedStorage:FindFirstChild("SightDefs"))
  local vs = C.gunSightVig and C.gunSightVig() or nil
  local thermal = C.gunSightKit ~= nil and string.sub(C.gunSightKit.nv or "", 1, 2) == "th"
  local rs = math.floor(math.min(vp.Y, vp.X / 1.6) * SDx.REAL.tsh.stop + 0.5)   -- 光阑的半径
  local mk, unit = { 0.6, 1.31 }, rs
  local sf = find("Stop", sv)
  check(sf ~= nil and sf.Visible and sf.Size.X.Offset == rs * 2, "镜筒里一圈清楚的光阑（直径 " .. tostring(sf and sf.Size.X.Offset) .. " 像素），圈外全黑")
  local rIn, rOut = vs and vs.r and vs.r[1] or -1, vs and vs.r and vs.r[2] or -1
  print(string.format("  圆框：%.0f 像素以内清楚、%.0f 像素以外全黑（屏幕高 %.0f；该是 %.0f / %.0f）", rIn, rOut, vp.Y, unit * mk[1], unit * mk[2]))
  check(math.abs(rIn - unit * mk[1]) <= 2 and math.abs(rOut - unit * mk[2]) <= 2, "渐暗从光阑半径的六成开始")
  check(rs < vp.X / 2 or thermal, "老式光学镜子：屏幕左右两边在圆外面（全黑）")
  -- 里面清楚、外面全黑、中间一路变黑不回头
  do
    local last, mono = -1, true
    for q = 0, 60 do
      local v = opAt(imgs, rIn * 0.6 + (rOut * 1.4 - rIn * 0.6) * q / 60)
      if v < last - 1e-6 or v - math.max(last, 0) > 0.12 then mono = false end
      last = v
    end
    local a, b, c = opAt(imgs, rIn * 0.85), opAt(imgs, (rIn + rOut) / 2), opAt(imgs, rOut * 1.12)
    check(mono and a < 0.05 and math.abs(b - 0.5) < 0.04 and c > 0.97, string.format("从里到外平滑变黑（里 %.2f、中 %.2f、外 %.2f）", a, b, c))
    local half = imgs[1] and imgs[1].Size.X.Offset / 2 or 0
    local far = 0.5 * math.sqrt(vp.X * vp.X + vp.Y * vp.Y)
    check(half >= math.min(vp.X, vp.Y) / 2 and (half > far or (gs:FindFirstChild("VigSide") and gs.VigSide.Visible)), "圆框外面盖到屏幕四角，不露缝")
  end
  local vf = find("VigFade", sv)
  check(vf ~= nil and vf.BackgroundTransparency > 0.99, "进镜的淡入放完了（黑幕全透明）")
end
-- 用户 11-28「坦克不要有视野拉近自动开镜了」：瞄准镜里最低倍再往后滚，不退回第三人称（同战雷：进 / 出只用 Shift / 右键）
local UISv = R.services.UserInputService
local function wheel(z) R.as("client", function() UISv.InputChanged:Fire({ UserInputType = Enum.UserInputType.MouseWheel, Position = V3(0, 0, z) }, false) end) end
for _ = 1, 6 do wheel(-1) end
settle(0.3)
check(st.sight == true and st.zoom == 1, "瞄准镜里滚到最低倍再往后滚：还在瞄准镜里（倍率档 " .. tostring(st.zoom) .. "）")
local focusB = R.services.Lighting:FindFirstChild("SightFocus")
check(focusB ~= nil and (not focusB.Enabled or focusB.Size < 0.1), "进镜对焦放完：模糊撤掉（" .. tostring(focusB and focusB.Size) .. "）")
if SHOT then dofile(MOCK_DIR .. "/uidump.lua")(T, me, SHOT .. "/gunsight_type59.json", true) end

print("② 分划按密位随倍率缩放")
R.as("client", function() C.driveZoomStep(1) end)
settle(1.5)
local fov1, x1 = cam.FieldOfView, chev8(S0().FX)
R.as("client", function() C.driveZoomStep(2) end)
settle(1.5)
local fov2, x2 = cam.FieldOfView, chev8(S0().FX)
local want = (x1 or 0) * math.tan(math.rad(fov1) / 2) / math.tan(math.rad(fov2) / 2)
check(x1 ~= nil and x2 ~= nil and fov2 < fov1 and math.abs(x2 - want) <= 2 and math.abs(x2 - geomNow().m(8)) <= 1.5 and S0().zoom == 1,
  string.format("换倍率（视场 %.1f° → %.1f°）8 密位那个尖角从 %s 挪到 %s 像素（按 tan 算 %.1f）", fov1, fov2, tostring(x1), tostring(x2), want))

print("③ PageUp / PageDown 装定表尺")
local before = st.fcs.R or 0
T.tap(Enum.KeyCode.PageUp)
settle(1.2)
check(st.fcs.R == math.floor(before / 100 + 0.5) * 100 + 100 and st.fcs.man == true and drumText() == string.format("%04d", st.fcs.R),
  string.format("PageUp：装定 %s → %s 米（手动），滚轮写着 %s", tostring(before), tostring(st.fcs.R), drumText()))
for _ = 1, 50 do T.tap(Enum.KeyCode.PageDown) end
settle(1.2)
check(st.fcs.R == 0 and S0().scale == 0 and drumText() == "0000", "一直按 PageDown：拨到 0 米，距离表回到原位")
for _ = 1, 12 do R.as("client", function() C.driveSightRange(1) end) end
settle(1.5)
do
  local th = SD.elev(BAL, am, nil, 6000)
  local px = geomNow().m(th(1200))
  check(st.fcs.R == 1200 and drumText() == "1200" and math.abs(S0().scale - px) <= 1.5,
    string.format("拨到 1200 米：滚轮 %s，距离表往下滑 %s 像素（这一发弹打 1200 米的抬高量 %.1f）", drumText(), tostring(S0().scale), px))
  -- 滑到横线底下的刻度收起来，不留半截
  local yL, low = S0().SC.root.AbsolutePosition.Y, 0
  local line = nil
  for i = 1, S0().FX.nf do local f = S0().FX.F[i] if f.Size.X.Offset >= cam.ViewportSize.X - 4 and f.Size.Y.Offset <= 2 then line = f end end
  for i = 1, S0().SC.nf do
    local f = S0().SC.F[i]
    if f.Visible and line and f.Position.Y.Offset + S0().scale > line.Position.Y.Offset + 2 then low = low + 1 end
  end
  check(line ~= nil and low == 0, "滑到横线底下的刻度收起来了")
end
if SHOT then dofile(MOCK_DIR .. "/uidump.lua")(T, me, SHOT .. "/gunsight_type59_r1200.json", true) end

print("④ 甩镜头：镜里只看得见炮指的地方")
local dyn = find("Dyn")
R.as("client", function() st.camYaw, st.camPitch = st.camYaw + 0.5, -0.01 end)   -- 平着看（59 式炮只能压低 5°，往下看太多炮管够不着）
R.run(0.15)
-- 12-04 照战雷：画面跟着炮走，鼠标指的地方是一个小圆圈；炮塔按自己的转速追它，追上了圈回到中心、收起
local ring = find("AaMouse")
local function ringOff() return ring and math.sqrt(ring.Position.X.Offset ^ 2 + ring.Position.Y.Offset ^ 2) or -1 end
-- 12-06 夜用户「开镜那个白圈去掉吧」：镜里不画鼠标的圈（甩过去、炮塔还没跟上也不画）
check(ring ~= nil and not ring.Visible and visibleKids(dyn, "L") == 0, "鼠标甩过去、炮塔还没跟上：镜里不画鼠标的白圈")
do   -- 画面中心是炮指的地方（去掉超高角），不是鼠标
  local base = st.root * CF(0, -st.d.H / 2, 0)
  local gcf = VD.gunCF(st.d, base, st.ty, st.gp)
  local glos = (gcf * R.CFrame.Angles(-(st.fcsSE or 0), 0, 0)).LookVector
  local off = math.deg(math.acos(math.min(1, cam.CFrame.LookVector:Dot(glos))))
  check(off < 2, string.format("画面中心 = 炮指的方向（差 %.2f°：炮塔这一帧又转了一点，模拟器一帧 0.1 秒）", off))
  local vp = cam.ViewportSize
end
settle(6)
check(ring ~= nil and not ring.Visible, "炮塔转过来以后：镜里也不画鼠标的白圈")

print("⑤ 镜里的弹药栏、损伤图")
local wt = me.PlayerGui:FindFirstChild("WtTank")
check(wt ~= nil and wt.Enabled, "开着镜也画战雷式弹药栏、损伤图（WtTank）")
local keys = {}
for _, d in ipairs(wt and wt:GetDescendants() or {}) do
  if d.ClassName == "TextLabel" and T.visible(d) then keys[d.Text] = true end
end
check(keys.M == true, "烟幕那格写 M（11-25 起烟幕是 M、X 是透视）")
check(keys.C == true, "弹药栏里有望远镜那格（C）")
check(shown(find("WtDamageInd")), "左下损伤图（档位、车速）在镜里也画")

print("⑥ 车长望远镜")
R.as("client", function() C.driveSetSight(false) end)
settle(0.5)
-- 靶车：500 米外、中间没东西挡着的方向（主基地里房子多：先打射线挑一个看得见的方向）
local tdef = VD.get("t72b3")
local gh0 = C.driveGunHit and C.driveGunHit()
local o0 = (gh0 and gh0.o) or cam.CFrame.Position   -- 从炮口看得见（炮比车长的眼睛低，按炮挑方向）
-- 地面有起伏：贴地 4 格高的射线 1400 格远常被小坡挡住——几个距离（360～610 米）× 72 个方向挨个试，估距按实际距离比
local tp, tdist = nil, nil
local nTry = 0
-- 射线不算自己这辆车、自己的人（炮口点在炮管里，镜头在车后上方：不排除的话每一条都先打在自己车上）
local rpOwn = R.RaycastParams.new()
rpOwn.FilterDescendantsInstances = { e.model, me.Character }
local why = {}
-- 从车头正前方（-Z，车是朝 -Z 摆的）开始，左右交替往两边找：炮塔不用转半圈（59 式转一圈要二十多秒）
for _, rr in ipairs({ 1400, 1260, 1540, 1120, 1700 }) do
  for k = 0, 71 do
    local a = math.pi + (k % 2 == 0 and 1 or -1) * math.floor((k + 1) / 2) * (math.pi / 36)
    local x, z = spot.x + math.sin(a) * rr, spot.z + math.cos(a) * rr
    if Map.isLand(x, z) and Map.slope(x, z) < 0.3 then
      nTry = nTry + 1
      local p = V3(x, Map.height(x, z) + 3, z)
      local hit = R.services.Workspace:Raycast(o0, (p - o0) * 0.98, rpOwn)
      local hitC = R.services.Workspace:Raycast(cam.CFrame.Position, (p - cam.CFrame.Position) * 0.98, rpOwn)
      if not hit and not hitC then tp, tdist = p, rr / 2.8 break end
      local h = hit or hitC
      local nm = h and h.Instance and h.Instance:GetFullName() or "?"
      why[nm] = (why[nm] or 0) + 1
    end
  end
  if tp then break end
end
check(tp ~= nil, string.format("找到 360～610 米外看得见的地方放靶车（试了 %d 处平地）", nTry))
if not tp then
  local top = {}
  for k, v in pairs(why) do top[#top + 1] = { k, v } end
  table.sort(top, function(a, b) return a[2] > b[2] end)
  for i = 1, math.min(6, #top) do print(string.format("    挡住：%s × %d", top[i][1], top[i][2])) end
end
if not tp then T.summary() return end
local tgt = G.newVehicle("atk", "t72b3", G.vehBaseAt(tdef, tp.X, tp.Z, (V3(spot.x, 0, spot.z) - V3(tp.X, 0, tp.Z)).Unit))
tgt.noScore = true
R.run(0.5)
T.tap(Enum.KeyCode.C)
settle(1.5)
check(st.binoc == true and shown(find("Binoculars")), "C：打开车长望远镜")
check(math.abs(cam.FieldOfView - 70 / SD.BINOC.mag) < 0.3, string.format("望远镜 %d 倍（视场 %.2f°）", SD.BINOC.mag, cam.FieldOfView))
check(visibleKids(find("BinoRet"), "L") >= 20, "望远镜的密位刻度（" .. visibleKids(find("BinoRet"), "L") .. " 根线）")
-- 「望远镜没有渐变啊」：每只镜筒的边缘是同炮长镜那张软边圆洞（12-27；原来 24 圈描边在真机上是一道道台阶）
do
  local ok, n = true, 0
  for _, side in ipairs({ "ClipL", "ClipR" }) do
    local c = find(side)
    local m = 0
    for _, f in ipairs(c and c:GetChildren() or {}) do
      if f.Name == "VigEdge" and f.Visible then m, n = m + 1, n + 1 end
      if f.Name == "Soft" or f.Name == "FringeW" or f.Name == "Glare" then ok = false end
    end
    if m ~= 3 then ok = false end
  end
  check(ok, "两只镜筒的边缘各是一圈平滑的渐暗（" .. n .. " 张软边图），没有描边圈、彩边、白反光")
  local sky = R.services.Lighting:FindFirstChildOfClass("Sky")
  check(sky == nil or sky.SunAngularSize < 2.2, "望远镜里太阳按视场缩小（" .. tostring(sky and sky.SunAngularSize) .. "°）")
end
local bb = R.services.Lighting:FindFirstChild("BinoBlur")
-- 对焦放完、没在转：模糊几乎是 0 就关掉（11-27 M3 丝滑：Size 0 也开着是白画一遍全屏后期）；转得快才再开
check(bb ~= nil and bb.Size < 1 and not bb.Enabled, "举起来的对焦放完了：模糊关掉（大小 " .. tostring(bb and bb.Size) .. "）")
check(not st.sight, "望远镜不是炮长瞄准镜")
-- 对准靶车：镜头从车长的位置看靶车中心
R.as("client", function()
  local dv = (tgt.root.CFrame.Position + V3(0, 1, 0)) - cam.CFrame.Position
  st.camYaw = math.atan(-dv.X, -dv.Z)
  st.camPitch = math.atan(dv.Y, math.sqrt(dv.X * dv.X + dv.Z * dv.Z))
end)
settle(0.5)
do   -- 镜头到靶车之间挡着什么（调试）
  local o = cam.CFrame.Position
  local dv = (tgt.root.CFrame.Position + V3(0, 1, 0)) - o
  local hit = R.services.Workspace:Raycast(o, dv * 1.05)
  print(string.format("    镜头到靶车 %.0f 米；射线打到 %s（%.0f 米）；aimPt %.0f 米", dv.Magnitude / 2.8, hit and hit.Instance and hit.Instance:GetFullName() or "nil",
    hit and (hit.Position - o).Magnitude / 2.8 or -1, st.aimPt and (st.aimPt - o).Magnitude / 2.8 or -1))
end
-- 望远镜 8 倍看 500 米外的靶车（11-27 审查）：放大了、在视野里的车按「看上去多远」（距离 × 视场 / 70）每帧摆零件，不三帧一跳；
--   小零件的影子：靶车远（不投），自己的车照旧投
do
  local tv = C.viewById and C.viewById(tgt.id)
  local ov = C.viewById and C.viewById(e.id)
  check(tv ~= nil and tv.farPut == false, "望远镜里的靶车（" .. string.format("%.0f", tdist) .. " 米）按看上去的远近每帧摆（farPut = " .. tostring(tv and tv.farPut) .. "）")
  local sOff, sOn = true, true
  for _, p in ipairs(tv and tv.smallSh or {}) do if p.CastShadow then sOff = false end end
  for _, p in ipairs(ov and ov.smallSh or {}) do if not p.CastShadow then sOn = false end end
  check(tv and tv.smallSh and sOff and ov and ov.smallSh and sOn,
    string.format("小零件的影子：靶车的 %d 块不投、自己车的 %d 块照旧投", tv and tv.smallSh and #tv.smallSh or -1, ov and ov.smallSh and #ov.smallSh or -1))
end
st.fcs.R = nil
T.tap(Enum.KeyCode.R)
R.run(0.3)
check(st.fcs.estimating == true, "R：车长估距中")
settle(2.5)
check(st.fcs.R ~= nil and math.abs(st.fcs.R - tdist) <= tdist * 0.12, string.format("估出来 %s 米（靶车 %.0f 米，差 12%% 以内）", tostring(st.fcs.R), tdist))
local bi = find("BinoInfo")
check(bi ~= nil and bi.Text:find("≈", 1, true) ~= nil, "望远镜下面写着估的距离：" .. tostring(bi and bi.Text))
-- 用户 11-28「望远镜要能缩放」：滚轮换倍率（视场缓过去、分划按新视场重画、读数写 ×N）；滚到头还在望远镜里，不跳进炮长瞄准镜
wheel(1)
settle(0.8)
check(st.binoc == true and math.abs(cam.FieldOfView - 7) < 0.3 and bi.Text:find("×10", 1, true) ~= nil,
  string.format("往前滚一格：10 倍（视场 %.2f°，%s）", cam.FieldOfView, bi.Text))
for _ = 1, 8 do wheel(-1) end
settle(1)
check(st.binoc == true and not st.sight and math.abs(cam.FieldOfView - 35) < 0.6 and bi.Text:find("×2", 1, true) ~= nil,
  string.format("往后滚到底：2 倍、还在望远镜里（视场 %.2f°）", cam.FieldOfView))
check(visibleKids(find("BinoRet"), "L") >= 10, "2 倍下分划照样画（" .. visibleKids(find("BinoRet"), "L") .. " 根线）")
for _ = 1, 3 do wheel(1) end
settle(1)
check(math.abs(cam.FieldOfView - 70 / 8) < 0.3, string.format("滚回 8 倍（视场 %.2f°）", cam.FieldOfView))
if SHOT then dofile(MOCK_DIR .. "/uidump.lua")(T, me, SHOT .. "/gunsight_binoc.json", true) end
T.tap(Enum.KeyCode.C)
local fsB = C.sceneFadeState and C.sceneFadeState()
check(fsB and fsB.on and math.abs(fsB.tr - 0.5) < 0.01, "收望远镜：从半黑很快淡开（不硬切，也不闪全黑）")
settle(0.5)
check(st.binoc ~= true and not shown(find("Binoculars")), "再按 C：收起望远镜")
check(not (bb and bb.Enabled), "收起望远镜：模糊、镀膜调色撤掉")
check(not C.sceneFadeState().on, "淡开完了收起黑场")
do
  local tv = C.viewById and C.viewById(tgt.id)
  check(tv ~= nil and tv.farPut == true, "收起望远镜（不放大）：远处的靶车照旧三帧一摆")
end
T.tap(Enum.KeyCode.C)
settle(0.5)
R.as("client", function() C.driveSetSight(true) end)
settle(0.5)
check(st.sight == true and st.binoc ~= true and not shown(find("Binoculars")), "望远镜里进炮长瞄准镜：望远镜收起")
R.as("client", function() C.driveSetSight(false) end)
settle(0.3)

print("⑧ 第三人称：炮管标记在真落点、炮口被挡时小圈落在挡着的东西上、半透明小圈先到")
-- 用户 11-28「坦克不要有视野拉近自动开镜了」：第三人称拉到最近再往前滚，不进瞄准镜（原来坦克世界那样滚进去）
check(not st.sight, "现在是第三人称")
for _ = 1, 12 do wheel(1) end
settle(0.3)
check(not st.sight and (C.tpZoom or 1) <= 0.001, "拉到最近再往前滚：还是第三人称，不自动开镜（镜头臂 " .. tostring(C.tpZoom) .. "）")
for _ = 1, 2 do wheel(-1) end
settle(0.3)
-- 车外瞄着 500 米外的靶车：炮塔转过去以后，这一发的落点（Drive gunImpact）打在靶车上（原来顺着带超高角的炮管直线放，远处比车顶还高）
local function aimAt(p)
  R.as("client", function()
    local o = cam.CFrame.Position
    local dv = p - o
    st.camYaw = math.atan(-dv.X, -dv.Z)
    st.camPitch = math.atan(dv.Y, math.sqrt(dv.X * dv.X + dv.Z * dv.Z))
  end)
end
-- 等炮塔转过来（最多 20 秒）：标记打到靶车上就停
local function underTgt(inst)
  local q = inst
  while q and q ~= R.services.Workspace do if q == tgt.model then return true end q = q.Parent end
  return false
end
for _ = 1, 200 do
  aimAt(tgt.root.CFrame.Position + V3(0, 1, 0))
  R.run(0.1)
  local g = C.driveGunHit and C.driveGunHit()
  if g and g.inst and underTgt(g.inst) then break end
end
R.run(0.3)
local gh = C.driveGunHit and C.driveGunHit()
if C.driveGunErr then print("    gunImpact 出错：" .. tostring(C.driveGunErr)) end
local onTgt = gh ~= nil and gh.inst ~= nil and underTgt(gh.inst)
check(gh ~= nil and onTgt, string.format("炮管标记打在靶车上（落点 %s 米、打到 %s）", gh and string.format("%.0f", gh.R) or "-", gh and gh.inst and gh.inst:GetFullName() or "nil"))
check(gh ~= nil and gh.blocked == false, "没有被挡")
-- 炮口前面一道矮墙，还瞄着靶车：炮口被挡
-- 一道矮墙（真「炮口被挡」的样子：车后上方的镜头越过墙看得见靶车，低处的炮管打在墙上）：中心在炮口前 40 格、高 8 格
local wall = R.Instance.new("Part")
wall.Anchored = true
wall.Size = V3(40, 8, 40)
o0 = gh and gh.o or cam.CFrame.Position
local fl = V3((tgt.root.CFrame.Position - o0).X, 0, (tgt.root.CFrame.Position - o0).Z).Unit
local wp = o0 + fl * 40
wall.CFrame = CF(V3(wp.X, Map.height(wp.X, wp.Z) + 4, wp.Z))
wall.Parent = R.services.Workspace
for _ = 1, 10 do aimAt(tgt.root.CFrame.Position + V3(0, 1, 0)) R.run(0.1) end
gh = C.driveGunHit and C.driveGunHit()
check(gh ~= nil and gh.blocked == true, string.format("墙挡着炮口：落点在墙上（%s 米）", gh and string.format("%.1f", gh.R) or "-"))
-- 12-06 照战雷（官方新闻 3781 的三个标记）：不画红叉——不透明小圈落在挡着的东西上，离开大圈（镜头瞄的靶车）
do
  local vp = cam.ViewportSize
  local mk = find("WtGunMark")
  local dx = mk and (mk.Position.X.Offset - vp.X / 2) or 0
  local dy = mk and (mk.Position.Y.Offset - vp.Y / 2) or 0
  local off = math.sqrt(dx * dx + dy * dy)
  check(shown(mk) and off > 12, string.format("小圈落在墙上：离大圈中心 %.0f 像素", off))
  check(find("WtGunBlocked") == nil, "不画红叉了")
  local gw = C.driveGunWant and C.driveGunWant()
  check(gw ~= nil and gh ~= nil and (gw.p - gh.p).Magnitude < 1, "炮已经到位：半透明小圈和不透明小圈在同一点（" .. (gw and gh and string.format("%.2f", (gw.p - gh.p).Magnitude) or "-") .. " 格）")
  check(not shown(find("WtGunWant")), "两个小圈叠着：半透明那个不另画")
end
wall:Destroy()
R.run(0.5)
-- 半透明小圈：镜头一下子甩到旁边 40°，炮塔还在转——它先到镜头瞄的地方（大圈里），不透明小圈还在后面跟
do
  local vp = cam.ViewportSize
  local o1 = cam.CFrame.Position
  local dv = tgt.root.CFrame.Position - o1
  local yaw = math.atan(-dv.X, -dv.Z) + math.rad(40)
  local far = o1 + V3(-math.sin(yaw), 0, -math.cos(yaw)) * 1500
  far = V3(far.X, Map.height(far.X, far.Z) + 2, far.Z)
  aimAt(far)
  R.run(0.25)
  aimAt(far)
  R.run(0.1)
  local mk, wn = find("WtGunMark"), find("WtGunWant")
  local function offOf(f) return f and math.sqrt((f.Position.X.Offset - vp.X / 2) ^ 2 + (f.Position.Y.Offset - vp.Y / 2) ^ 2) or -1 end
  local gh2, gw2 = C.driveGunHit(), C.driveGunWant()
  print(string.format("  甩镜头 0.35 秒后：半透明小圈离大圈中心 %.0f 像素（%s），不透明小圈 %s",
    offOf(wn), shown(wn) and "画着" or "没画", shown(mk) and string.format("%.0f 像素", offOf(mk)) or "在屏幕外"))
  check(gw2 ~= nil and gh2 ~= nil and (gw2.p - gh2.p).Magnitude > 20, "炮塔还在转：两个小圈不在一处")
  check(shown(wn) and offOf(wn) < 40, "半透明小圈已经在镜头瞄的地方（大圈里）")
  check((not shown(mk)) or offOf(mk) > offOf(wn) + 30, "不透明小圈还没跟上")
  for _ = 1, 150 do
    aimAt(far)
    R.run(0.1)
    local a, b = C.driveGunHit(), C.driveGunWant()
    if a and b and (a.p - b.p).Magnitude < 0.5 then break end
  end
  R.run(0.3)
  check(shown(mk) and offOf(mk) < 40 and not shown(wn), string.format("炮塔转到位：不透明小圈进大圈（%.0f 像素），半透明小圈收起", offOf(mk)))
end
G.removeEnt(tgt)
dismount(e)

print("⑦ 别的镜子")
-- 开镜 → 量 → 收镜、下车
local function each(vid, fam, fn)
  local def = VD.get(vid)
  if not def then return check(false, "有 " .. vid .. " 这一型") end
  local v = mount(vid)
  st = C.drive
  check(st ~= nil and P.vehicle == v, "坐上了 " .. vid)
  if not st then return end
  R.as("client", function() C.driveSetSight(true) end)
  settle()
  local s1 = S0()
  check(C.gunSightFamily == fam and s1.on and lines(s1.FX) + lines(s1.DL) + s1.FX.nt >= 6,
    string.format("%s：%s 那种镜子（%s），画了 %d 根线、%d 个字", vid, fam, tostring(C.gunSightFamily), lines(s1.FX) + lines(s1.SC) + lines(s1.BC) + lines(s1.DL), s1.FX.nt + s1.SC.nt + s1.BC.nt + s1.DL.nt))
  fn(s1)
  R.as("client", function() C.driveSetSight(false) end)
  settle(0.3)
  check(not S0().on and not S0().art.Visible and not S0().panel.Visible, "收镜：分划、读数一起收起")
  dismount(v)
end
each("t90m", "sosna", function()
  local r = find("Range", S0().box)
  check(r ~= nil and r.Text:find("0000", 1, true) ~= nil, "没测距：写 0000（" .. tostring(r and r.Text) .. "）")
  R.as("client", function() C.driveLase() end)   -- 激光测距：打前面的沙丘 / 靶车
  settle(1)
  local fR = st.fcs.R
  check(fR ~= nil and r.Text:find(string.format("%04d", math.floor(fR + 0.5)), 1, true) ~= nil, "测距的结果写在底下：" .. tostring(r.Text) .. "（装定 " .. tostring(fR) .. "）")
  if SHOT then dofile(MOCK_DIR .. "/uidump.lua")(T, me, SHOT .. "/gunsight_t90m.json", true) end
end)
local function dialTest(vid, fam)
  each(vid, fam, function()
    local d0 = S0().dial
    for _ = 1, 10 do R.as("client", function() C.driveSightRange(1) end) end
    settle(1.5)
    check(st.fcs.R == 1000 and math.abs(S0().dial - d0) > 5 and drumText() == "1000", string.format("装定 1000 米：盘转了 %.0f°，滚轮 %s", S0().dial - d0, drumText()))
  end)
end
dialTest("t72b", "tpd")
dialTest("tiger1", "tzf")
each("m1a2", "gps", function(s1)
  check(s1.strip == nil and s1.FX.F[1].BackgroundColor3.R > 0.9 and s1.FX.F[1].BackgroundColor3.G < 0.6, "M1 的分划是射进来的淡红线，下沿没有黑条")
end)
each("t80b", "g42", function(s1)
  check(word(s1.FX, "Б") ~= nil and word(s1.FX, "2,7") ~= nil, "1Г42：穿甲弹的表斜着排（Б）、右边 2.7 米目标的测距曲线")
  -- 热像通道：画面变成一块四边软的屏幕，圆筒收起
  st.mode = 3
  R.as("client", function() if C.driveSightMode then C.driveSightMode(3) else gs.mode("whot", st.kit, st) end end)
  settle(0.5)
  if C.gunSight and S0().screen.Visible then check(not S0().mask.Visible, "热像：四边是一块屏幕，不是圆筒") else print("  （热像通道在 optics.lua 里查）") end
end)
T.summary()

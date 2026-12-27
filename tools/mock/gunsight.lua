-- 坦克炮长瞄准镜（Client/GunSight.lua + ReplicatedStorage/SightDefs.lua）、车长望远镜——用户 11-27：「坦克的开镜你直接去按照战雷的做」+ 截图「这个样子」、
--   「然后再做一个望远镜」；11-26：「照真镜子重画」（白天黑色细线、上方各弹种表尺 + 指示线、两边每格 4 密位、左下 2.7 米测距曲线、按密位随倍率缩放）
--   python3 tools/mock/run.py tools/mock/gunsight.lua [shot=<目录>]（shot：各画面的界面写成 JSON，tools/mock/hud_render.py 画图）
--   ① 59 式白天开镜：战雷的默认网格瞄准镜（12-04：所有坦克一套——全屏黑线十字、横线上每 4 密位一格、竖线左边这一发弹的距离刻度、方位带）
--   ② 分划按密位随倍率缩放：3.5 → 7 倍，横线上「16」的位置跟着放大（按 tan 算）
--   ③ PageUp / PageDown：装定每次 100 米，表尺跟着挪（「12」在中心）；拨到 0 全在中心下面（截图那样），左边写「表尺 … 米」
--   ④ 镜头一下转过去、炮塔追不上：炮管指向的小十字偏在一边，炮塔转过来以后回到中心
--   ⑤ 弹药栏、左下损伤图在镜里也画；烟幕那格写 M、望远镜那格写 C
--   ⑥ 望远镜：C 打开（8 倍、两个圆、密位刻度）、R 车长估距（打到前面 500 米那辆车）、C 收起；望远镜里 Shift 直接进炮长瞄准镜
--   ⑦ T-90M：同一套默认网格瞄准镜；激光测距的结果写在中心线右上（一个数），装定的距离写在中心左下
--   12-27 起坦克默认换成微电影里的炮长镜（SightDefs.style = "film"，Client/FilmSight.lua）：①～⑦ 测的是留着的战雷网格镜（style 拨回 "wt"），⑧ 测新的：
--   圆形目镜、荧光绿分划、两边的真读数、打激光跳数 + 亮「激光」+ 框住目标、装填倒数、换倍率一下到位、出镜以后比分条的暗底还回去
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
check(SD.style == "film", "坦克的镜子默认是微电影炮长镜（" .. tostring(SD.style) .. "）")
SD.style = "wt"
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

print("① 59 式白天开镜（战雷的默认网格瞄准镜）")
local e = mount("type59")
local st = C.drive
check(P.vehicle == e and st ~= nil, "坐上了 59 式")
if not st then T.summary() return end
R.as("client", function() C.driveSetSight(true) end)
settle()
check(C.gunSightFamily == "wt", "59 式是默认网格瞄准镜（" .. tostring(C.gunSightFamily) .. "）")
-- 倍率 → 视场照战雷（水平 73° ÷ 倍率）：59 式最低 3.5 倍，竖直视场 11.8°
check(math.abs(cam.FieldOfView - SD.fovOf(3.5)) < 0.3 and math.abs(SD.fovOf(3.5) - 11.82) < 0.05, string.format("3.5 倍的视场 %.2f°（照战雷 11.82°）", cam.FieldOfView))
local rc = find("Reticle")
check(visibleKids(rc, "L") >= 40, string.format("分划画出来了（%d 根线）", visibleKids(rc, "L")))
local ln = nil
for _, f in ipairs(rc and rc:GetChildren() or {}) do if f.Name == "L" and f.Visible then ln = f break end end
check(ln ~= nil and ln.BackgroundColor3.R < 0.1 and ln.BackgroundColor3.G < 0.1, "白天：分划是黑线")
local eyeF = find("Eyepiece")
check(not shown(eyeF), "全屏开镜：没有圆形目镜")
local gs = C.gunSight
local am = BAL.AMMO[st.fcs.am]
check(am ~= nil and gs.lastLadder ~= nil and #gs.lastLadder >= 10, string.format("表尺按这一发弹（%s）画了 %d 格", tostring(st.fcs.am), gs.lastLadder and #gs.lastLadder or 0))
check(gs.lastTop == nil, "没有上方各弹种表尺（那是照真镜子画的那一套）")
check(st.fcs.R == nil and (gs.lastLadder[1] and gs.lastLadder[1].y > 0), "不装定就是 0：没有战斗瞄准距离，刻度全在横线下面")
-- 横线、竖线从中心穿过铺满全屏；横线上的刻度上下都出头（写数的 3 密位、不写数的 2 密位）
local function geomNow() return gs.geom(cam.FieldOfView, 6000) end
do
  local vp = cam.ViewportSize
  local hl, vl, t8, t4 = nil, nil, nil, nil
  local g = geomNow()
  for _, f in ipairs(rc and rc:GetChildren() or {}) do
    if f.Name == "L" and f.Visible then
      if f.Size.X.Offset >= vp.X and math.abs(f.Position.Y.Offset) <= 1 then hl = f end
      if f.Size.Y.Offset >= vp.Y and math.abs(f.Position.X.Offset) <= 1 then vl = f end
      if math.abs(f.Position.X.Offset - g.m(8)) <= 1 and math.abs(f.Position.Y.Offset) <= 1 and f.Size.Y.Offset > 4 then t8 = f end
      if math.abs(f.Position.X.Offset - g.m(4)) <= 1 and math.abs(f.Position.Y.Offset) <= 1 and f.Size.Y.Offset > 3 then t4 = f end
    end
  end
  check(hl ~= nil and vl ~= nil, "横线、竖线从中心穿过、铺满全屏")
  check(t8 ~= nil and math.abs(t8.Size.Y.Offset - 2 * g.m(3)) <= 2 and t4 ~= nil and math.abs(t4.Size.Y.Offset - 2 * g.m(2)) <= 2,
    string.format("横线上的刻度上下出头：8 密位那根 %s 像素（3 密位 × 2 = %.1f）、4 密位那根 %s（2 密位 × 2 = %.1f）",
      t8 and tostring(t8.Size.Y.Offset) or "-", 2 * g.m(3), t4 and tostring(t4.Size.Y.Offset) or "-", 2 * g.m(2)))
  check(retText("8", 0.5) ~= nil and retText("16", 0.5) ~= nil and retText("24", 0.5) ~= nil and retText("32", 0.5) ~= nil, "每 8 密位写数：8 16 24 32")
  -- 距离刻度：竖线左边一列，位置按屏幕高度的比例（不随倍率变）
  local lab = nil
  for _, t in ipairs(rc:GetChildren()) do
    if t.Name == "T" and t.Visible and math.abs(t.AnchorPoint.X - 1) < 0.01 then lab = t break end
  end
  check(lab ~= nil and math.abs(lab.Position.X.Offset - SD.WT.ladLab * vp.Y) <= 1.5,
    string.format("距离刻度的数字右边缘在中心左边 %.0f 像素（屏高的 %.4f）", lab and -lab.Position.X.Offset or -1, -SD.WT.ladLab))
end
-- 表尺上「16」的位置：按真弹道（比装定的距离多抬几密位）换成像素
local R0 = st.fcs.R or 0
local function ladderY(r)
  for _, it in ipairs(SD.ladder(BAL, am, R0, 6000, SD.WT.rmax)) do if it.r == r then return it.y end end
end
-- 12-04：首发弹换成了这辆车最好的穿甲弹（59 式是脱壳穿甲弹，弹道很平，刻度挤，只隔几格写一个数）——挑一个写着数的格子量
local t16, y16, lab16 = nil, nil, nil
for _, r in ipairs({ 1600, 2000, 2400, 1200, 3200, 800, 2800, 400 }) do
  local t = retText(tostring(r // 100), 1)
  if t then t16, y16, lab16 = t, ladderY(r), tostring(r // 100) break end
end
check(t16 ~= nil and y16 ~= nil and math.abs(t16.Position.Y.Offset - geomNow().m(y16)) <= 1.5,
  string.format("表尺「%s」在按弹道算的位置（%s 像素，算的 %.1f）", tostring(lab16), t16 and tostring(t16.Position.Y.Offset) or "-", y16 and geomNow().m(y16) or -1))
check(shown(find("Tape")) and visibleKids(find("Tape"), "L") >= 8 and visibleKids(find("Tape"), "T") >= 1, "顶上有方位刻度")
-- 光学感（用户 11-27「没有3a游戏的感觉」）：四边渐黑的暗角、进镜对焦的模糊放完撤掉
-- 12-03 用户（发了第五十六包那一版的截图）「坦克开镜你先给我恢复这个 aa车不用」：坦克镜退回四边各一块黑底 + 透明度渐变（外沿纯黑、往里变透明），
--   没有圆框（圆框、圆环只给防空镜）
do
  local sv = me.PlayerGui:FindFirstChild("SightVig")
  local gs = sv and sv:FindFirstChild("Vig")   -- 12-04：暗角单独一层、垫在所有界面下面（战雷：镜里比分条、弹药栏、损伤图、小地图照样亮）
  check(sv ~= nil and sv.Enabled and sv.DisplayOrder < 0, "暗角垫在界面下面（DisplayOrder " .. tostring(sv and sv.DisplayOrder) .. "）")
  local vp = cam.ViewportSize
  -- 12-06 夜（用户「开镜没有渐变 太生硬了」）：圆框 = 十六块转了角度的长方形，每块一条从里往外由透明变黑的 UIGradient（引擎逐像素插值，
  --   不是一圈圈描边）；四条边那套、圆环那套都没有了。老式光学镜子（这辆 59 式没有热像）：半径 0.5185 屏高以内清楚、0.7037 屏高以外全黑
  local parts, old = {}, 0
  for _, f in ipairs(gs and gs:GetChildren() or {}) do
    if f.Name == "VigP" and f.Visible then table.insert(parts, f) end
    if (f.Name == "VigG" or f.Name == "VigR" or f.Name == "VigOut") and f.Visible then old = old + 1 end
  end
  check(#parts == 16 and old == 0, string.format("坦克镜：十六块渐变拼的圆框（%d 块），没有方框 / 圆环（%d）", #parts, old))
  local okG, rots = #parts == 16, {}
  for _, f in ipairs(parts) do
    local g = f:FindFirstChildOfClass("UIGradient")
    local ks = g and g.Transparency.Keypoints
    if not ks or #ks < 8 or ks[1].Value < 0.99 or ks[#ks].Value > 0.01 or f.BackgroundTransparency > 0.01 then okG = false end
    if ks then for q = 2, #ks do if ks[q].Value > ks[q - 1].Value + 1e-6 then okG = false end end end   -- 一路变黑、不回头
    rots[math.floor(f.Rotation + 0.5) % 360] = true
  end
  local nRot = 0
  for _ in pairs(rots) do nRot = nRot + 1 end
  check(okG and nRot == 16, "每块从里往外由全透明平滑变成全黑，十六个方向各一块")
  local SDx = R.require(R.services.ReplicatedStorage:FindFirstChild("SightDefs"))
  local vs = C.gunSightVig and C.gunSightVig() or nil
  local thermal = C.gunSightKit ~= nil and string.sub(C.gunSightKit.nv or "", 1, 2) == "th"
  local mk = SDx.WT.mask[thermal and "mod" or "old"]
  local unit = thermal and (0.5 * math.sqrt(vp.X * vp.X + vp.Y * vp.Y)) or vp.Y
  local rIn, rOut = vs and vs.r and vs.r[1] or -1, vs and vs.r and vs.r[2] or -1
  print(string.format("  圆框：%.0f 像素以内清楚、%.0f 像素以外全黑（屏幕高 %.0f；该是 %.0f / %.0f）", rIn, rOut, vp.Y, unit * mk[1], unit * mk[2]))
  check(math.abs(rIn - unit * mk[1]) <= 2 and math.abs(rOut - unit * mk[2]) <= 2, "圆框的大小是官方截图量的那个")
  check(rOut < vp.X / 2 or thermal, "老式光学镜子：屏幕左右两边在圆框外面（全黑）")
  -- 叠出来是不是圆的、是不是平滑：按每块的渐变算几个方向上的不透明度，和目标的 S 形曲线比
  do
    local function opAt(px, py)
      local t = 1
      for _, f in ipairs(parts) do
        local th = math.rad(f.Rotation)
        local cxp, cyp = f.Position.X.Offset, f.Position.Y.Offset
        local lx = (px - cxp) * math.cos(th) + (py - cyp) * math.sin(th)   -- 这块自己的横坐标（中心为 0）
        local u = lx / f.Size.X.Offset + 0.5
        if u > 0 then
          u = math.min(u, 1)
          local ks = f:FindFirstChildOfClass("UIGradient").Transparency.Keypoints
          local tr = ks[#ks].Value
          for q = 2, #ks do
            if u <= ks[q].Time then
              local a0, b0 = ks[q - 1], ks[q]
              tr = a0.Value + (b0.Value - a0.Value) * ((u - a0.Time) / math.max(b0.Time - a0.Time, 1e-9))
              break
            end
          end
          t = t * tr
        end
      end
      return 1 - t
    end
    local worst = 0
    for _, deg in ipairs({ 0, 11.25, 22.5, 45, 101.25, 200 }) do
      for q = 0, 10 do
        local rr = rIn * 0.9 + (rOut * 1.1 - rIn * 0.9) * q / 10
        local uu = math.max(0, math.min(1, (rr - rIn) / (rOut - rIn)))
        local want = uu * uu * (3 - 2 * uu)
        local got = opAt(rr * math.cos(math.rad(deg)), rr * math.sin(math.rad(deg)))
        worst = math.max(worst, math.abs(got - want))
      end
    end
    check(worst < 0.05, string.format("各个方向叠出来都是同一条平滑的曲线（和目标最多差 %.3f）：是圆的、没有台阶", worst))
  end
  local vf = gs and gs:FindFirstChild("VigFade")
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
local function lat16()
  local rc2 = find("Reticle")
  for _, t in ipairs(rc2 and rc2:GetChildren() or {}) do
    if t.Name == "T" and t.Visible and t.Text == "16" and math.abs(t.AnchorPoint.X - 0.5) < 0.01 and t.Position.X.Offset > 0 then return t.Position.X.Offset end
  end
end
R.as("client", function() C.driveZoomStep(1) end)
settle(1.5)
local fov1, x1 = cam.FieldOfView, lat16()
R.as("client", function() C.driveZoomStep(2) end)
settle(1.5)
local fov2, x2 = cam.FieldOfView, lat16()
local want = (x1 or 0) * math.tan(math.rad(fov1) / 2) / math.tan(math.rad(fov2) / 2)
check(x1 ~= nil and x2 ~= nil and fov2 < fov1 and math.abs(x2 - want) <= 2,
  string.format("换倍率（视场 %.1f° → %.1f°）横线上「16」从 %s 挪到 %s 像素（按 tan 算 %.1f）", fov1, fov2, tostring(x1), tostring(x2), want))

print("③ PageUp / PageDown 装定表尺")
local before = st.fcs.R or 0
T.tap(Enum.KeyCode.PageUp)
settle(0.3)
check(st.fcs.R == math.floor(before / 100 + 0.5) * 100 + 100 and st.fcs.man == true, string.format("PageUp：装定 %s → %s 米（手动）", tostring(before), tostring(st.fcs.R)))
check(#T.texts(C.T("gs.sightSet", st.fcs.R)) > 0, "左边写着「" .. C.T("gs.sightSet", st.fcs.R) .. "」")
for _ = 1, 50 do T.tap(Enum.KeyCode.PageDown) end
settle(0.3)
check(st.fcs.R == 0, "一直按 PageDown：拨到 0 米")
local allBelow = true
for _, it in ipairs(gs.lastLadder or {}) do if it.y <= 0 then allBelow = false end end
check(allBelow and #(gs.lastLadder or {}) > 0, "装定 0：表尺刻度全在中心下面（截图那样）")
if SHOT then dofile(MOCK_DIR .. "/uidump.lua")(T, me, SHOT .. "/gunsight_type59_r0.json", true) end
R.as("client", function() C.driveSightRange(1) end)
for _ = 1, 11 do R.as("client", function() C.driveSightRange(1) end) end
settle(0.3)
check(st.fcs.R == 1200, "拨到 1200 米")
local c12 = nil
for _, it in ipairs(gs.lastLadder or {}) do if it.r == 1200 then c12 = it.y end end
check(c12 ~= nil and math.abs(c12) < 0.05, string.format("装定 1200：「12」在中心（%.3f 密位）", c12 or 99))
if SHOT then dofile(MOCK_DIR .. "/uidump.lua")(T, me, SHOT .. "/gunsight_type59_r1200.json", true) end

print("④ 炮管指向的小十字")
local dyn = find("Dyn")
-- 方位刻度是一条长带（11-27 M3 丝滑）：转一点只挪带子、不重画；转出半个窗口才按新的朝向重画
local tp0 = gs.tapeState and gs.tapeState()
R.as("client", function() st.camYaw = st.camYaw + math.rad(1) end)
R.run(0.1)
local tp1 = gs.tapeState and gs.tapeState()
check(tp0 and tp1 and tp1.base == tp0.base and tp1.xo ~= tp0.xo and tp1.clip.ClipsDescendants,
  string.format("镜头转 1°：方位刻度只挪带子（%s → %s 像素），没重画", tostring(tp0 and tp0.xo), tostring(tp1 and tp1.xo)))
R.as("client", function() st.camYaw, st.camPitch = st.camYaw + 0.5, -0.01 end)   -- 平着看（59 式炮只能压低 5°，往下看太多炮管够不着，小十字本来就该偏着）
R.run(0.15)
local tp2 = gs.tapeState and gs.tapeState()
check(tp2 and tp2.base ~= tp1.base and visibleKids(find("Tape"), "L") >= 5, "镜头转 28°：转出了带子的范围，按新的朝向重画（" .. visibleKids(find("Tape"), "L") .. " 根刻度）")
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
-- 「望远镜没有渐变啊」：每只镜筒的边缘是十六块透明度渐变绕成的一圈（12-27：同炮长镜；原来 24 圈描边在真机上是一道道台阶）
do
  local ok, n = true, 0
  for _, side in ipairs({ "ClipL", "ClipR" }) do
    local c = find(side)
    local rots, m = {}, 0
    for _, f in ipairs(c and c:GetChildren() or {}) do
      if f.Name == "VigP" and f.Visible then
        m, n = m + 1, n + 1
        local ks = f:FindFirstChildOfClass("UIGradient").Transparency.Keypoints
        if #ks < 8 or ks[1].Value < 0.99 or ks[#ks].Value > 0.01 then ok = false end
        for q = 2, #ks do if ks[q].Value > ks[q - 1].Value + 1e-6 then ok = false end end
        rots[math.floor(f.Rotation + 0.5) % 360] = true
      end
      if f.Name == "Soft" or f.Name == "FringeW" or f.Name == "Glare" then ok = false end
    end
    local k = 0
    for _ in pairs(rots) do k = k + 1 end
    if m ~= 16 or k ~= 16 then ok = false end
  end
  check(ok, "两只镜筒的边缘各是一圈平滑的渐暗（" .. n .. " 块渐变），没有描边圈、彩边、白反光")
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

print("⑦ T-90M：同一套默认网格瞄准镜；测距的读数、装定的距离")
local e2 = mount("t90m")
st = C.drive
check(st ~= nil and P.vehicle == e2, "坐上了 T-90M")
if st then
  R.as("client", function() C.driveSetSight(true) end)
  settle()
  check(C.gunSightFamily == "wt", "T-90M 也是默认网格瞄准镜（" .. tostring(C.gunSightFamily) .. "）")
  local rg = find("GsRange")
  check(not shown(rg) and not shown(find("GsAmmo")) and not shown(find("GsStatus")), "没测距：镜里没有读数（弹种、待发看弹药栏）")
  check(gs.lastLadder ~= nil and #gs.lastLadder >= 10, "有距离刻度（" .. tostring(gs.lastLadder and #gs.lastLadder) .. " 格）")
  -- 激光测距：打前面那辆靶车，结果写在中心线右上（一个数），距离自动装定、左下写着
  R.as("client", function() C.driveLase() end)
  settle(0.6)
  local vp = cam.ViewportSize
  local fR = st.fcs.R
  check(fR ~= nil and shown(rg) and rg.Text == tostring(math.floor(fR + 0.5)), "测距的结果：" .. tostring(rg and rg.Text) .. " 米（装定 " .. tostring(fR) .. "）")
  check(rg and math.abs(rg.Position.X.Offset - vp.Y * SD.WT.rf.x) <= 1.5 and math.abs(rg.Position.Y.Offset - vp.Y * SD.WT.rf.y) <= 1.5 and rg.AnchorPoint.X == 0,
    string.format("读数在中心线右边、上方（%s, %s；屏高 %d）", rg and tostring(rg.Position.X.Offset) or "-", rg and tostring(rg.Position.Y.Offset) or "-", vp.Y))
  local stx = find("GsSet")
  check(fR ~= nil and shown(stx) and stx.Text == C.T("gs.sightSet", math.floor(fR + 0.5)) and math.abs(stx.Position.X.Offset - vp.Y * SD.WT.corr.x) <= 1.5
    and math.abs(stx.Position.Y.Offset - vp.Y * SD.WT.corr.y) <= 1.5, "装定的距离写在中心左下：" .. tostring(stx and stx.Text))
  if SHOT then dofile(MOCK_DIR .. "/uidump.lua")(T, me, SHOT .. "/gunsight_t90m.json", true) end
  R.as("client", function() C.driveSetSight(false) end)
  settle(0.3)

  print("⑧ 微电影炮长镜（默认）：T-90M")
  SD.style = "film"
  st.fcs.R, st.fcs.laseT, st.fcs.box = nil, nil, nil
  R.as("client", function() C.driveSetSight(true) end)
  settle()
  local W = SD.FILM
  local fs = gs.film
  local vp2 = cam.ViewportSize
  local eye2, read = find("FilmEye"), find("FilmRead")
  check(C.gunSightFamily == "film" and shown(eye2) and shown(read), "开镜：圆形目镜 + 两边的读数（" .. tostring(C.gunSightFamily) .. "）")
  local rad = math.min(vp2.Y * W.R.h, vp2.X * W.R.w)
  check(math.abs(fs.R - rad) < 1 and rad * 2 < vp2.X * 0.7, string.format("目镜半径 %.0f（画面 %d × %d）", fs.R, vp2.X, vp2.Y))
  local rc2 = find("Reticle")
  local g0, nl = nil, 0
  for _, f in ipairs(rc2:GetChildren()) do
    if f.Name == "L" and f.Visible then
      nl = nl + 1
      if f.BackgroundColor3.G > 0.9 and f.BackgroundColor3.R < 0.8 then g0 = f end
    end
  end
  check(nl >= 40 and g0 ~= nil, string.format("荧光绿的分划（%d 根线）", nl))
  -- 密位尺：第一个写数的刻度真在那么多密位上
  local g = gs.geom(cam.FieldOfView, 6000)
  local n1 = fs.nums and fs.nums[1]
  local tx = n1 and retText(string.format("%g", n1), 0.5)
  check(n1 ~= nil and tx ~= nil and math.abs(math.abs(tx.Position.X.Offset) - g.m(n1)) <= 1.5, string.format("密位尺写着 %s，离中心 %.0f 像素", tostring(n1), tx and math.abs(tx.Position.X.Offset) or -1))
  local lv = cam.CFrame.LookVector
  check(fs.row[1].val.t.Text == string.format("%05.1f°", SD.heading(math.atan(-lv.X, -lv.Z)) % 360), "方位是真的：" .. fs.row[1].val.t.Text)
  check(math.abs((tonumber((fs.row[2].val.t.Text:gsub("°", ""))) or 99) - math.deg(math.asin(lv.Y))) < 0.02, "俯仰是真的：" .. fs.row[2].val.t.Text)
  check(fs.rng.val.t.Text == "----" and shown(fs.rdy.val.t) and not shown(fs.laser.t) and not shown(fs.ring), "没测距：---- ，待发：" .. fs.rdy.val.t.Text)
  check(not shown(find("GsRange")) and not shown(find("GsAmmo")) and not shown(find("GsSet")), "旧镜子的读数都收着")
  check(C.scoreBar == nil or C.scoreBar.BackgroundTransparency == 1, "比分条的暗底收起")
  -- 换倍率：0.15 秒里就到
  local z0, f0 = st.zoom, cam.FieldOfView
  st.zoom = (z0 == 1) and 2 or 1
  R.run(0.05)
  local bl = 0
  for _, b in ipairs(cam:GetDescendants()) do if b.Name == "SightFocus" and b.Enabled then bl = math.max(bl, b.Size) end end
  for _, b in ipairs(R.services.Lighting:GetDescendants()) do if b.Name == "SightFocus" and b.Enabled then bl = math.max(bl, b.Size) end end
  R.run(0.15)
  local f1 = cam.FieldOfView
  settle(0.6)
  local f2 = cam.FieldOfView
  check(math.abs(f2 - f0) > 1 and math.abs(f1 - f2) < math.abs(f0 - f2) * 0.03, string.format("换倍率一下就到：%.2f° → 0.2 秒 %.2f° → %.2f°", f0, f1, f2))
  check(bl > 1, string.format("换的那一下画面糊一下（%.1f）", bl))
  check(math.abs((tonumber((fs.row[3].val.t.Text:gsub("×", ""))) or 0) - SD.magOf(f2)) < 0.11, "倍率是真的：" .. fs.row[3].val.t.Text)
  st.zoom = z0
  settle(0.6)
  -- 打激光：前面放一辆车
  local lv2 = cam.CFrame.LookVector
  local tp = cam.CFrame.Position + V3(lv2.X, 0, lv2.Z).Unit * 420
  local tg = G.newVehicle("atk", "t72a", G.vehBaseAt(VD.get("t72a"), tp.X, tp.Z, V3(1, 0, 0)))
  R.run(0.5)
  local hit = tg.root.CFrame.Position
  for _ = 1, 60 do   -- 镜里画面跟着炮走：等炮塔、炮管转到车上
    aimAt(hit)
    R.run(0.1)
    local dv = (hit - cam.CFrame.Position).Unit
    if dv:Dot(cam.CFrame.LookVector) > 0.99995 then break end
  end
  settle(0.5)
  R.as("client", function() C.driveLase() end)
  local sawL, sawRun = false, false
  for _ = 1, 40 do
    R.run(0.03)
    if shown(fs.laser.t) and shown(fs.ring) then sawL = true end
    if st.fcs.laseT then sawRun = true break end
  end
  R.run(0.35)
  check(sawL and sawRun, "打激光：右边亮「激光」、中心一个圈")
  check(st.fcs.R ~= nil and fs.rng.val.t.Text == string.format("%04d", st.fcs.R) and not shown(fs.laser.t), "测出来的距离写在右边：" .. fs.rng.val.t.Text .. "（" .. tostring(st.fcs.R) .. "）")
  if st.fcs.box or st.fcs.trk then
    check(fs.boxed ~= nil and fs.boxed.w > 5, string.format("打在车上：框住它（半宽 %.0f、半高 %.0f 像素）", fs.boxed and fs.boxed.w or -1, fs.boxed and fs.boxed.h or -1))
    R.run(3)
    check(st.fcs.trk ~= nil or fs.boxed == nil, "两秒多以后框自己收掉")
  else
    check(false, "激光没打在前面那辆车上")
  end
  if SHOT then dofile(MOCK_DIR .. "/uidump.lua")(T, me, SHOT .. "/gunsight_film.json", true) end
  R.as("client", function() C.driveSetSight(false) end)
  settle(0.3)
  check(C.scoreBar == nil or C.scoreBar.BackgroundTransparency < 1, "出镜：比分条的暗底还回去")
  G.removeEnt(tg)
  dismount(e2)
end
T.summary()

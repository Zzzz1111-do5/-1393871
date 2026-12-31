-- 战雷式坦克（模拟器）：python3 tools/mock/run.py tools/mock/wttank.lua [veh=m1a2]
--   用户 11-24 夜「把整个游戏做成战雷」：①② 车辆伤害模型 + 坦克界面
--   ① 坐上车：战雷界面开着（准星、底部弹药栏、左下损伤图），MWT 那套收起；弹药栏格数 = 主炮弹种 + 别的武器 + 烟幕 + 维修 + 望远镜
--   ② 数字键：2 选第二种弹（M830）、1 回到 M829A3，5 选同轴机枪
--   ③ 正前方放一辆敌方 T-90M：准星对着它不是白的（穿深指示）；M829A3 打车体正面、榴弹打正面颜色不一样；
--      12-01 真外形：穿深指示按的那块板和服务器（G.wtShapeRay）同一条弹道打着的是同一块，板厚、等效厚度、跳弹机会一样
--   ④ 开一炮：服务器走战雷伤害（G.wtHits 加一），客户端命中提示出来；损伤图里那辆车的状态跟着变
--   弹药栏每格一张写实弹种图（AmmoPics，用户 11-27「完全按照战雷的风格……更拟真」）；[noedit=1]：当成用不了 EditableImage，每格退回单色剪影；
--   屏幕从 1280 × 720 切到 1920 × 1080（1 倍那套 → 2 倍那套）时图一直显示着、新的一套解好了一起换
local T = dofile(MOCK_DIR .. "/common.lua")
local R, V3, CF, Enum = T.R, T.V3, T.CF, T.Enum
local check = T.check
local VEH = TEST_ARGS:match("veh=(%w+)") or "m1a2"
local NOEDIT = TEST_ARGS:find("noedit=1", 1, true) ~= nil
if NOEDIT then R.noEditable = true end

local G = T.boot()
G.fortsHold = true
G.navyNoAI = true
G.aiVehOff = true
G.Config.Bots.minPerTeam = 0
T.runUntil(function() return G.worldReady end, 900)
if G.botsClear then G.botsClear() end   -- 电脑步兵（Bots.lua）12-01 删了
local me = T.join("P1", 8301, true)
T.runUntil(function() return G.round and (G.round.phase == "prep" or G.round.phase == "battle") end, 30)
local P = G.P[me]
P.team = "def"
me.Team = G.TEAM.def
me.Neutral = false
me:SetAttribute("Side", "def")
G.pushOne(P)
R.run(1)
local C = T.C
if C.menuShown and C.menuShown() then C.menuEnter() end
T.actAs(me, "deploy", "rifle", "base")   -- 11-24 B：只在自己主基地出生（base / baseAir）
R.run(1.5)
local VD = R.require(R.services.ReplicatedStorage:FindFirstChild("VehDefs"))
local Map = G.Map
local function find(name)
  for _, d in ipairs(me.PlayerGui:GetDescendants()) do
    if d.Name == name then return d end
  end
end

print("① 坐上 " .. VEH)
local def = VD.get(VEH)
local hrp = me.Character and me.Character:FindFirstChild("HumanoidRootPart")
local hp = hrp and hrp.Position or V3(Map.CAMP.x, 0, Map.CAMP.z)
-- 前面 300 格都是平地的一块（要放敌车、打一炮）
local best, bx, bz = math.huge, hp.X + 16, hp.Z
for k = 0, 47 do
  local a = k / 48 * math.pi * 2
  for _, rr in ipairs({ 20, 40, 70 }) do
    local x, z = hp.X + math.cos(a) * rr, hp.Z + math.sin(a) * rr
    if Map.isLand(x, z) and Map.isLand(x, z - 240) and Map.height(x, z) > 2 then
      local s = 0
      for j = 0, 8 do s = s + Map.slope(x, z - j * 30) end
      s = s + math.abs(Map.height(x, z) - Map.height(x, z - 240)) * 0.05
      if s < best then best, bx, bz = s, x, z end
    end
  end
end
local e = G.newVehicle("def", VEH, G.vehBaseAt(def, bx, bz, V3(0, 0, -1)))
if hrp then me.Character:PivotTo(CF(bx + def.W / 2 + 4, Map.height(bx, bz) + 3, bz)) end
R.run(0.5)
T.act("enterVeh", e.id)
R.run(1)
local st = C.drive
check(P.vehicle == e and st ~= nil, "坐上了 " .. VEH)
if not st then T.summary() return end
T.runUntil(function() return G.round.phase == "battle" end, 60)
R.run(0.6)
check(e.wt ~= nil and e.model:GetAttribute("WtC") ~= nil, "服务器给这辆车建了乘员 / 模块（WtC " .. tostring(e.model:GetAttribute("WtC")) .. "）")
local gui = me.PlayerGui:FindFirstChild("WtTank")
check(gui ~= nil and gui.Enabled, "战雷界面开着")
local mwt = find("MWT")
check(mwt == nil or not T.visible(mwt), "MWT 那套收起")
local aim = find("WtGunAim")
check(aim ~= nil and T.visible(aim), "准星画出来了")
local slots = C.wtTankSlots and C.wtTankSlots() or {}
local list = {}
for _, sd in ipairs(slots) do table.insert(list, (sd.am or sd.wid or sd.k) .. (sd.num and ("[" .. sd.num .. "]") or "")) end
print("  弹药栏：" .. table.concat(list, " "))
local nGun = #(R.require(R.services.ReplicatedStorage:FindFirstChild("Ballistics")).gunList(def.weapons[1], VEH) or { 1 })   -- 这辆车的弹药表（12-04 照战雷那辆车）
local extra = ((def.cat == "apc" or def.cat == "aa") and 1 or 0) + ((def.cat ~= "aa") and 1 or 0)   -- 侦察（轻型车）、火炮支援（不是防空车）
check(#slots == nGun + (#def.weapons - 1) + 3 + extra, "弹药栏格数 = 主炮 " .. nGun .. " 种弹 + 别的武器 + 烟幕 + 维修 + 望远镜 + 侦察 / 火炮（" .. #slots .. "）")   -- 11-27 加了望远镜（C）
-- 弹药栏的图：每格一张写实弹种图（AmmoPic）；用不了 EditableImage 时每格是单色剪影（Icon 里有零件），不报错
local bar = find("WtAmmoBar")
local nSlot, nPic, nIcon = 0, 0, 0
for i = 1, #slots do
  local sf = bar and bar:FindFirstChild("Slot" .. i)
  if sf and T.visible(sf) then
    nSlot = nSlot + 1
    local pic, ic = sf:FindFirstChild("Pic"), sf:FindFirstChild("Icon")
    if pic and T.visible(pic) and pic:GetAttribute("AmmoPic") then nPic = nPic + 1 end
    if ic and T.visible(ic) and #ic:GetChildren() > 0 then nIcon = nIcon + 1 end
  end
end
if NOEDIT then
  check(nSlot == #slots and nPic == 0 and nIcon == nSlot, "用不了 EditableImage：每格退回单色剪影（" .. nIcon .. " / " .. nSlot .. "）")
else
  check(nSlot == #slots and nPic == nSlot, "每格一张写实弹种图（" .. nPic .. " / " .. nSlot .. "）")
  -- 换分辨率（11-27 美术审查第二轮：窗口跨过逻辑高 850 时整排先清掉、约 18 帧后才淡入回来）：720p 用的是 1 倍那套，
  --   切到 1920 × 1080 以后旧图一直显示着，新的一套（2 倍）在后台解好了一起换上；再切回 1280 × 720
  local function picState()
    local vis, k2 = 0, 0
    for i = 1, #slots do
      local sf = bar and bar:FindFirstChild("Slot" .. i)
      local pic = sf and sf:FindFirstChild("Pic")
      if pic and T.visible(pic) and pic:GetAttribute("AmmoPic") then
        vis = vis + 1
        if pic:GetAttribute("AmmoPicK") == 2 then k2 = k2 + 1 end
      end
    end
    return vis, k2
  end
  local _, k2a = picState()
  R.vpW, R.vpH = 1920, 1080
  local minVis, steps, k2 = #slots, 0, 0
  for _ = 1, 150 do
    R.run(1 / 30)
    steps = steps + 1
    local v
    v, k2 = picState()
    minVis = math.min(minVis, v)
    if k2 == #slots then break end
  end
  check(k2a == 0 and minVis == #slots and k2 == #slots, "切到 1920 × 1080：图一直显示着（最少 " .. minVis .. " / " .. #slots
    .. " 格），" .. string.format("%.1f", steps / 30) .. " 秒后整排换成 2 倍那套（" .. k2 .. " 格）")
  R.vpW, R.vpH = nil, nil
  R.run(0.5)
end
local an = find("AmmoName")
print("  名牌：" .. tostring(an and an.Text))
check(an ~= nil and T.visible(an) and an.Text ~= "", "弹药栏上方名牌写着这一发的全称")
local di = find("WtDamageInd")
local sch = find("Schematic")
local nSch = sch and #sch:GetDescendants() or 0
check(di ~= nil and T.visible(di) and nSch > 20, "左下损伤图（" .. nSch .. " 个零件）")
local old = find("WtCrew")
check(old == nil or not T.visible(old), "原来的车组图标面板收起")

print("② 数字键选弹种")
local BAL = R.require(R.services.ReplicatedStorage:FindFirstChild("Ballistics"))
local gl = BAL.gunList(def.weapons[1], VEH)
-- 12-04：弹药照战雷那辆车的弹药表（第一种常是破甲弹）——穿甲弹挑穿得最深的那种，另一种挑表里头一种不是它的
local kAP = BAL.aiAmmo(def.weapons[1], VEH, true)
local kHE = gl and ((gl[1] ~= kAP) and gl[1] or gl[#gl])
if gl and #gl >= 2 then
  T.tap(Enum.KeyCode.Two)
  R.run(0.2)
  -- 12-27 照战雷：装好了的那发退不出来，选别的弹只是排在下一发（C.driveNextAm），打完膛里这发才装它
  local cur = st.fcs.am
  local function sel() return C.driveNextAm(def.weapons[1]) or st.fcs.am end
  check(st.wi == 1 and sel() == gl[2] and st.fcs.am == cur, "按 2：下一发 " .. tostring(sel()) .. "，膛里还是 " .. tostring(st.fcs.am))
  T.tap(Enum.KeyCode.One)
  R.run(0.2)
  check(st.wi == 1 and sel() == gl[1], "按 1：下一发 " .. tostring(sel()))
  local mgN = #gl + 1
  if def.weapons[2] and mgN <= 6 then
    T.tap(({ Enum.KeyCode.One, Enum.KeyCode.Two, Enum.KeyCode.Three, Enum.KeyCode.Four, Enum.KeyCode.Five, Enum.KeyCode.Six })[mgN])
    R.run(0.2)
    check(st.wi == 2, "按 " .. mgN .. "：换到 " .. tostring(def.weapons[st.wi]))
    T.tap(Enum.KeyCode.One)
    R.run(0.2)
  end
end

print("③ 正前方一辆敌方 T-90M：穿深的算法（12-06 起准星不变色——战雷历史模式没有穿深指示，只有街机有）")
local d2 = VD.get("t90m")
local e2 = G.newVehicle("atk", "t90m", G.vehBaseAt(d2, bx, bz - 180, V3(0, 0, 1)))
check(e2 ~= nil, "放了敌车")
R.run(1.5)
-- 准星照战雷的三个标记（官方新闻 3781）：大圈 WtGunAim.Ring（镜头瞄的地方）、不透明小圈 WtGunMark（炮这一刻打到的地方）、
--   半透明小圈 WtGunWant（炮转到位以后会指着的地方）；原来按穿深变色的小十字（CrossH / CrossV）、被挡的红叉（WtGunBlocked）没有了
local mark = find("WtGunMark")
local function strokeOf(f)
  local r = f and f:FindFirstChild("Ring")
  for _, c in ipairs(r and r:GetChildren() or {}) do if c.ClassName == "UIStroke" then return c, r end end
  return nil, r
end
local function rgb(c) return c and string.format("%d,%d,%d", math.floor(c.R * 255 + 0.5), math.floor(c.G * 255 + 0.5), math.floor(c.B * 255 + 0.5)) or "?" end
local function ringColor()
  local sk = strokeOf(mark)
  return sk and sk.Color
end
do
  local bigS, bigR = strokeOf(aim)
  local smS, smR = strokeOf(mark)
  local want = find("WtGunWant")
  local wS, wR = strokeOf(want)
  check(bigS ~= nil and smS ~= nil and wS ~= nil, "准星：一个大圈、两个小圈（WtGunAim.Ring / WtGunMark / WtGunWant）")
  if bigS and smS and wS then
    local D = bigR.Size.X.Offset + bigS.Thickness   -- 描边画在框外面：中线直径 = 框 + 线宽
    local dS = smR.Size.X.Offset + smS.Thickness
    print(string.format("  大圈中线直径 %.0f 像素、线宽 %.1f；小圈 %.0f 像素、线宽 %.1f（比 %.3f；官方截图量的 0.445）；半透明小圈透明度 %.2f",
      D, bigS.Thickness, dS, smS.Thickness, dS / D, wS.Transparency))
    check(math.abs(D - 46) <= 1 and math.abs(dS / D - 0.445) < 0.03, "大圈 46 像素、小圈是它的 0.445（官方截图量的）")
    check(smS.Transparency < 0.1 and wS.Transparency >= 0.5 and wS.Transparency <= 0.7 and wR.Size.X.Offset == smR.Size.X.Offset, "一个小圈不透明、一个半透明，一样大")
  end
  check(find("WtGunBlocked") == nil and (mark == nil or mark:FindFirstChild("CrossH", true) == nil), "小十字、红叉没有了")
end
-- 直接按炮口 → 敌车车体正面中间算一次（镜头在模拟器里不一定对着它）
local base = st.root * CF(0, -def.H / 2, 0)
local gcf = VD.gunCF(def, base, st.ty or 0, st.gp or 0)
local tgt = e2.root.Position + V3(0, -0.5, d2.L / 2 - 1)
local markCols = {}
local function colFor(am)
  local I = { p = tgt, o = gcf.Position, relK = 1, ready = true, left = 0, wid = def.weapons[1], w = VD.W[def.weapons[1]], am = am }
  C.wtTankStep(st, I)
  markCols[rgb(ringColor())] = true   -- 画出来的小圈：不管打不打得穿都是白的
  return rgb(C.wtPenColor(st, I))   -- 穿深的算法（不画了，照样和服务器对）
end
-- 车体正面从下往上几个高度挨个试，取头一处两种弹颜色不一样的（12-01 夜：阿哈加尔第三版整张图是沙丘，敌车停在坡上会仰 / 俯，
--   原来固定往车体中间下 0.5 格瞄，在坡上瞄到了首下——两种弹都打得穿，颜色一样）
local cAP, cHE, pc
for _, dy in ipairs({ -0.5, 0.3, 1.0, -1.0, 1.6 }) do
  tgt = e2.root.Position + V3(0, dy, d2.L / 2 - 1)
  C.wtPenLast = nil
  cAP = colFor(kAP)
  -- 12-01 真外形：客户端穿深指示按的那块板（hitPlate 的结果表每帧复用，马上抄下来）
  local hC = C.wtPenLast
  pc = hC and { label = hC.label, eff = hC.eff, rp = hC.rp, mm = hC.mm, ang = hC.ang } or nil
  cHE = colFor(kHE)
  if cAP ~= cHE then break end
end
print("  " .. tostring(kAP) .. "：" .. cAP .. "   " .. tostring(kHE) .. "：" .. cHE)
check(cAP ~= rgb((strokeOf(aim)).Color) and cAP ~= "?", "穿甲弹对着敌车：算得出打不打得穿")
check(cAP ~= cHE, "穿甲弹、" .. tostring(kHE) .. " 结果不一样")
do
  local n, only = 0, nil
  for k in pairs(markCols) do n = n + 1 only = k end
  check(n == 1 and only == rgb((strokeOf(aim)).Color), "历史模式没有穿深指示：小圈一直是白的，同大圈一个颜色（" .. tostring(only) .. (n > 1 and " 等 " .. n .. " 种颜色" or "") .. "）")
end
-- 同一条弹道，服务器（G.wtShapeRay：炮弹真打过去时 Ents.lua / Wt.lua 走的那一套）打在同一块板上，板厚、入射角、等效厚度、跳弹机会都一样
do
  local wid = def.weapons[1]
  local wA = G.tankWeaponOf(wid, VD.W[wid], kAP)
  local o = gcf.Position
  local dv = tgt - o
  local Hs = G.wtShapeRay(e2, o, dv.Unit * (dv.Magnitude + 6), wA)
  print(string.format("  客户端：%s %s 毫米 %s° 等效 %s 跳弹 %s   服务器：%s %s 毫米 %s° 等效 %s 跳弹 %s",
    tostring(pc and pc.label), tostring(pc and pc.mm), tostring(pc and pc.ang and math.floor(pc.ang + 0.5)), tostring(pc and pc.eff and math.floor(pc.eff + 0.5)), tostring(pc and pc.rp),
    tostring(Hs and Hs.label), tostring(Hs and Hs.mm), tostring(Hs and Hs.ang and math.floor(Hs.ang + 0.5)), tostring(Hs and Hs.eff and math.floor(Hs.eff + 0.5)), tostring(Hs and Hs.rp)))
  check(pc ~= nil and Hs ~= nil and pc.label == Hs.label and pc.mm == Hs.mm and math.abs(pc.eff - Hs.eff) < 0.5 and math.abs(pc.rp - Hs.rp) < 1e-6,
    "客户端穿深指示和服务器打在同一块板上（" .. tostring(pc and pc.label) .. "）")
end

print("④ 开一炮：服务器走战雷伤害、客户端命中提示")
-- am=jet：先按数字键选金属射流弹（用户 11-24 夜「再做一个金属射流弹」）
local wantJet = TEST_ARGS:match("am=jet") ~= nil
if wantJet then
  local jk = nil
  for i, sd in ipairs(slots) do if sd.am and string.sub(sd.am, 1, 3) == "jet" then jk = i end end
  if jk then
    T.tap(({ Enum.KeyCode.One, Enum.KeyCode.Two, Enum.KeyCode.Three, Enum.KeyCode.Four, Enum.KeyCode.Five, Enum.KeyCode.Six })[jk])
    R.run(0.3)
  end
  local jn = C.driveNextAm(def.weapons[1]) or st.fcs.am
  check(jn and string.sub(jn, 1, 3) == "jet", "选了金属射流弹（" .. tostring(jn) .. "）")
  R.run(7)   -- 换弹种要重新装一发
end
local h0 = G.wtHits or 0
-- 镜头（瞄准线）对着敌车车身，等炮塔、炮转过去（同 tankfcs.lua）
local cam = R.workspace.CurrentCamera
local function aimAt(p)
  local eye = cam.CFrame.Position
  local dd = (p - eye).Unit
  st.camYaw = math.atan2(-dd.X, -dd.Z)
  st.camPitch = math.asin(dd.Y)
end
local tc = e2.root.CFrame.Position + V3(0, 0.6, 0)
for _ = 1, 12 do aimAt(tc) R.run(0.4) end
local c2 = ringColor()
print("  对着敌车时游戏里的准星小圈：" .. rgb(c2))
check(c2 ~= nil and rgb(c2) == rgb((strokeOf(aim)).Color) and c2.R > 0.78 and c2.G > 0.78 and c2.B > 0.78, "对着敌车：小圈还是白的")
-- 换了弹种要装完这一发才打得出去：一直扣扳机直到真打出去（T-80U 的炮 6.5 秒一发，原来扣一下正好卡在装填完之前）
local f0 = st.fireT
for _ = 1, 300 do
  R.as("client", function() C.driveTryFire() end)
  if st.fireT ~= f0 then break end
  R.run(1 / 30)
end
check(st.fireT ~= f0, "开了炮")
for _ = 1, 240 do
  R.run(1 / 60)
  if (G.wtHits or 0) > h0 then break end
end
R.run(1.5)
local h1 = G.wtHits or 0
local L = G.wtLast
print("  wtHits " .. h0 .. " → " .. h1 .. (L and ("，结果 " .. tostring(L.r) .. " 穿深 " .. tostring(L.pen and math.floor(L.pen)) .. " 等效 " .. tostring(L.eff and math.floor(L.eff)) .. " 毫米") or ""))
check(h1 > h0, "炮弹打中敌车走了战雷伤害")
if wantJet and L then
  check(L.r ~= "pen" or (L.xr and L.xr.jet == true), "射流弹打穿：X 光数据标了射流（xr.jet）")
end
local ht = find("WtHitText")
check(ht ~= nil, "命中提示框在")
print("  敌车 WtC " .. tostring(e2.model:GetAttribute("WtC")) .. " WtM " .. tostring(e2.model:GetAttribute("WtM")))

T.summary()

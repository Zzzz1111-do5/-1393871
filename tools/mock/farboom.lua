-- 远处的爆炸看得见（模拟器）：python3 tools/mock/run.py tools/mock/farboom.lua
--   用户 12-03「……要能在光电吊舱清晰看清」「你这个爆炸过于卡通 我要和现实一模一样的」「我记得roblox自带烟啊 你不需要用贴图 也不需要自己建模」
--   Roblox 的粒子离镜头远了引擎不画——VfxLib 把离镜头 900 格以外喷的缩小了摆在镜头跟前同一条视线上（同一套自带的粒子，近处什么样远处就什么样）
--   ① 什么时候算远处：900 格以外、一万六千格以内
--   ② 远处的榴弹（吊舱 16 倍、6000 格外）：每一层都喷在缩小的那一处——离镜头两百格上下、正好在镜头到真位置的连线上、粒子锁在零件上，
--      大小 / 速度 / 加速度都乘同一个比例；照样先火星后火
--   ③ 镜头动了（飞机在飞）、换了倍率：缩小的那一团跟着挪，还压在真位置上
--   ④ 小火星撑到看得见（16 倍 ≥ 2.2 像素；4 倍撑到头）
--   ⑤ 近处的照旧（不缩）
--   ⑥ 中间挡住了藏起来；到寿命收回
--   ⑦ 坦克殉爆（远处）：同近处那一套粒子；车的替身先收起来一秒多再出来；带火的碎块画在 3D 世界里（亮点按深度被挡、像素够大、颜色按模式，
--      12-06 起不在 FarSee 那层界面里）；残骸接着烧到收走
--   ⑧ 上限
local T = dofile(MOCK_DIR .. "/common.lua")
local R, V3, CF = T.R, T.V3, T.CF
local check = T.check

local G = T.boot()
G.Config.Wt = G.Config.Wt or {}
G.Config.Wt.wreckKeep = 600
G.fortsHold, G.navyNoAI, G.aiVehOff = true, true, true
G.Config.Bots.minPerTeam = 0
T.runUntil(function() return G.worldReady end, 900)
if G.botsClear then G.botsClear() end
local me = T.join("P1", 8501, true)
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
T.actAs(me, "deploy", "rifle", "base")
R.run(1.5)
local Map = G.Map
local VL, FB, SH, FS = C.vfx, C.farFx, C.shards, C.farSee
check(VL ~= nil and VL.farAt ~= nil and FB ~= nil and SH ~= nil and FS ~= nil and FS.world ~= nil, "特效库（远处缩小画）、带火的碎块、FarSee 的视口都起来了")
local cam = R.workspace.CurrentCamera
local hp = me.Character.HumanoidRootPart.Position
local tx, tz = hp.X + 90, hp.Z
for k = 0, 35 do
  local a = k / 36 * math.pi * 2
  local x, z = hp.X + math.cos(a) * 90, hp.Z + math.sin(a) * 90
  if Map.isLand(x, z) and Map.slope(x, z) < 0.15 then tx, tz = x, z break end
end
local target = V3(tx, Map.ground(tx, tz) + 0.5, tz)
-- 吊舱的镜头：离目标 dist 格、zoom 倍。步兵的镜头脚本每帧把视场改回去——每帧最后再摆一次（游戏里 Fly.lua 也是每帧这么写）
local eye, zoom = target + V3(0, 1500, 5800), 16
local function aim()
  cam.CFrame = R.CFrame.lookAt(eye, target)
  cam.FieldOfView = 70 / zoom
end
local function pod(dist, z, alt)
  alt = alt or math.min(1500, dist * 0.25)
  eye = target + V3(0, alt, math.sqrt(math.max(1, dist * dist - alt * alt)))
  zoom = z
  aim()
end
R.as("client", function() R.services.RunService.RenderStepped:Connect(function() aim() end) end)
C.farSeeMode = "white"
local function he() R.as("client", function() C.boom(target, 0.96, "shell", "n", V3(0.3, -1, 0), "he", 9.6) end) end
local function names(list)
  local t, o = {}, {}
  for _, x in ipairs(list) do t[x.name] = (t[x.name] or 0) + 1 end
  for k in pairs(t) do o[#o + 1] = k end
  table.sort(o)
  return t, table.concat(o, ",")
end
local function logged(f, secs)
  VL.logOn = true
  VL.log = {}
  if f then f() end
  if secs and secs > 0 then R.run(secs) end
  local L = VL.log
  VL.log = {}
  return L
end
local function pxOf(studs, at)   -- 这么大的东西在 at 那里看上去几个像素
  local d = (at - cam.CFrame.Position).Magnitude
  return studs / (d * 2 * math.tan(math.rad(cam.FieldOfView / 2)) / cam.ViewportSize.Y)
end
local function clearAll()
  SH.clear()
  FB.clear()
  R.run(45)   -- 等缩小的那几处到寿命收回去
end

print("① 什么时候算远处")
pod(6000, 16)
R.run(0.1)
check(VL.farAt(target) == true, "6000 格外：算远处")
pod(1200, 1)
check(VL.farAt(target) == true, "1200 格、没放大：也算（引擎按距离不画粒子，跟放没放大没关系）")
pod(700, 8)
check(VL.farAt(target) == false, "700 格：不算（真的粒子看得见）")
pod(17000, 30, 3000)
check(VL.farAt(target) == false, "一万七千格：不画")

-- 12-06 夜（用户「爆炸的火花是一个动图 非常诡异」）：火星那种小亮点（prio 3、顺着速度拉长）不再缩小摆到镜头跟前，照真位置喷
local function isSpark(x)
  for _, e in pairs(VL.pools) do
    if e.name == x.name then return e.o ~= nil and e.o.prio == 3 and e.o.vp == true end
  end
  return false
end
print("② 远处的榴弹（吊舱 16 倍、6000 格外）：缩小了摆在镜头跟前")
pod(6000, 16)
R.run(0.1)
local L0 = logged(he)
local n0, s0 = names(L0)
local allMini0, sparkReal0 = true, true
for _, x in ipairs(L0) do
  if isSpark(x) then if x.mini then sparkReal0 = false end
  elseif not x.mini then allMini0 = false end
end
check(n0.eFlash and n0.eFrag and not n0.eBurst and allMini0 and sparkReal0, "第一拍：白闪喷在缩小的那一处，先迸出去的火星照真位置喷（" .. s0 .. "）")
local L1 = logged(nil, 0.1)
local n1, s1 = names(L1)
local allMini, bad = true, 0
local camP = cam.CFrame.Position
local dMin, dMax, errMax, locked = 1e9, 0, 0, 0
local nL1 = 0
for _, x in ipairs(L1) do
  if not x.mini and not isSpark(x) then allMini = false end
  if x.mini then nL1 = nL1 + 1 end
  local ms = x.mini
  if ms then
    local d = (ms.h.CFrame.Position - camP).Magnitude
    dMin, dMax = math.min(dMin, d), math.max(dMax, d)
    local want = camP + (ms.real - camP) * ms.sq
    errMax = math.max(errMax, (ms.h.CFrame.Position - want).Magnitude)
    if ms.pe.LockedToPart then locked = locked + 1 end
  end
end
check(n1.eCore and n1.eBurst and n1.eCol and n1.eSoot and n1.eBillow and n1.eRing and n1.eCloud and allMini,
  "第二拍：白热的芯、火、土柱、黑烟、烟团、扬尘圈、尘云——同近处那一套，全喷在缩小的那几处（" .. s1 .. "）")
check(dMin > 150 and dMax < 270, string.format("缩小的那几处离镜头两百格上下（%.0f～%.0f 格；真位置 6000 格）", dMin, dMax))
check(errMax < 0.01, string.format("正好在镜头到真位置的连线上（最大偏 %.4f 格）", errMax))
check(locked == nL1, "粒子锁在零件上（" .. locked .. " / " .. nL1 .. " 处）")
-- 大小、速度、加速度乘同一个比例：拿火（eBurst）那一处对一下原来那一层
do
  local ms, real = nil, nil
  for _, x in ipairs(L1) do if x.name == "eBurst" then ms = x.mini end end
  for key, e in pairs(VL.pools) do if ms and key == ms.key:match("^(.-)@") then real = e end end
  local ok = ms ~= nil and real ~= nil
  if ok then
    local kS = ms.pe.Size.Keypoints[1].Value / real.o.size.Keypoints[1].Value
    local kV = ms.pe.Speed.Max / real.o.spd[2]
    local kA = ms.pe.Acceleration.Y / real.o.acc.Y
    check(math.abs(kS - ms.sq) < 1e-6 and math.abs(kV - ms.sq) < 1e-6 and math.abs(kA - ms.sq) < 1e-6,
      string.format("火那一层：大小、速度、加速度都是原来的 %.4f 倍（%.4f / %.4f / %.4f）", ms.sq, kS, kV, kA))
    check(ms.pe.Texture == real.o.tex and ms.pe.Lifetime.Max == real.o.life[2], "贴图、寿命照旧（同一套自带的火）")
  else
    check(false, "找到火那一层缩小的和原来的")
  end
end
check(SH.count() >= 2 and SH.stat.far >= 2, string.format("带火的碎块：%d 块，远处的画在 3D 世界里（%d 块）", SH.count(), SH.stat.far))

print("③ 镜头动了、换了倍率：跟着挪")
do
  local list = VL.miniList()
  eye = eye + V3(400, 120, -300)   -- 飞机飞出去几百格
  zoom = 8
  R.run(1 / 60)
  R.run(1 / 60)
  local c = cam.CFrame.Position
  local e2 = 0
  for _, s in ipairs(list) do
    if s.vis ~= false then e2 = math.max(e2, (s.h.CFrame.Position - (c + (s.real - c) * s.sq)).Magnitude) end
  end
  check(#list >= 15 and e2 < 0.01, string.format("%d 处都还压在真位置的视线上（最大偏 %.4f 格）", #list, e2))
end

print("④ 远处的火星不缩、不撑大（照真位置喷：几百米外真的火星本来就只是几个亮点）")
clearAll()
pod(6000, 16)
R.run(0.1)
do
  local L = logged(he)
  local fr, frMini = false, false
  for _, x in ipairs(L) do if x.name == "eFrag" then fr = true if x.mini then frMini = true end end end
  check(fr and not frMini, "16 倍、6000 格外：火星（eFrag）照真位置喷，不摆到镜头跟前")
end
clearAll()

print("⑤ 近处的照旧")
pod(300, 1)
R.run(0.1)
local Ln = logged(he, 0.1)
local nearMini = 0
for _, x in ipairs(Ln) do if x.mini then nearMini = nearMini + 1 end end
check(#Ln > 10 and nearMini == 0, string.format("300 格：%d 层都喷在真位置（缩小的 %d 处）", #Ln, nearMini))

print("⑥ 挡住了藏起来；到寿命收回")
clearAll()
pod(6000, 16)
R.run(0.1)
local wall = R.Instance.new("Part")
wall.Name = "TestWall"
wall.Anchored = true
wall.Size = V3(600, 600, 20)
wall.CFrame = CF(target:Lerp(eye, 0.1))
wall.Parent = R.workspace
he()
R.run(0.5)
local hid, tot = 0, 0
for _, s in ipairs(VL.miniList()) do
  tot = tot + 1
  if s.h.CFrame.Position.Y < -1000 then hid = hid + 1 end
end
check(tot > 10 and hid == tot, string.format("中间有墙：%d 处都藏着（%d）", tot, hid))
wall:Destroy()
R.run(0.6)
hid = 0
for _, s in ipairs(VL.miniList()) do if s.h.CFrame.Position.Y < -1000 then hid = hid + 1 end end
check(hid == 0, "墙没了：都摆回来（还藏着 " .. hid .. " 处）")
R.run(45)
local live, made = VL.miniCount()
check(live == 0 and made > 10, string.format("到寿命收回池里（在用 %d 处、池里 %d 处）", live, made))

print("⑦ 坦克殉爆（远处）")
do
  local VD = R.require(R.services.ReplicatedStorage:FindFirstChild("VehDefs"))
  local def = VD.get("t90m")
  local ent = G.newVehicle("atk", "t90m", G.vehBaseAt(def, tx, tz, V3(1, 0, 0)))
  pod(6000, 16)
  R.run(2)
  local stS = C.farSeeStats()
  check(stS.n >= 1 and stS.shown >= 1, string.format("打之前：这辆车在 FarSee 里画着替身（%d 辆、显示 %d）", stS.n, stS.shown))
  -- 炮弹打在这辆车上（没打爆）：白闪 + 火星画在「远处的车」那一层上面（替身盖着粒子：不这样打在车身上的火花看不见）
  SH.clear()
  FB.clear()
  local hitP = ent.root.CFrame.Position + V3(0, 3, 6)
  R.as("client", function() C.onFx({ { k = "spark", p = hitP, n = V3(0, 0.3, 1).Unit, h = "a", s = 2.1 } }) end)
  R.run(1 / 60)
  local nFl, nSp, wMin, lMin = 0, 0, 1e9, 1e9
  for _, q in ipairs(FB.dump()) do
    if q.kind == "flash" then nFl = nFl + 1
    elseif q.kind == "spark" then
      nSp = nSp + 1
      wMin, lMin = math.min(wMin, pxOf(q.size.X, q.p)), math.min(lMin, pxOf(q.size.Z, q.p))
    end
  end
  check(nFl == 0 and nSp == 0, string.format("打在车上：界面层不再画白闪和扁平的亮条（%d / %d；12-06 夜用户「火花是一个动图」）", nFl, nSp))
  R.run(0.1)
  check(SH.stat.far >= 2, "再崩出带火的小碎块（" .. SH.stat.far .. " 块，远处画亮点）")
  R.run(2)
  local _, _, lv0 = FB.counts()
  check(lv0 == 0, "白闪、火星两秒内收干净（" .. lv0 .. "）")
  SH.clear()
  FB.clear()
  local st = C.wreckStat
  local big0, bits0, burn0 = st.big, SH.stat.far, st.farBurn or 0
  C.wreckStyleOverride = "A"
  ent.model:SetAttribute("WtWhy", "ammo")
  ent.wtWhy = "ammo"
  G.wtRaw = true
  G.damageEnt(ent, 1e9, nil)
  G.wtRaw = false
  VL.logOn = true
  VL.log = {}
  local first = nil
  for _ = 1, 40 do
    R.run(1 / 60)
    if st.big > big0 then
      first = VL.log
      break
    end
    VL.log = {}
  end
  VL.log = {}
  local nf, sf = names(first or {})
  local fm = first ~= nil
  for _, x in ipairs(first or {}) do if not x.mini and not isSpark(x) then fm = false end end
  check(first ~= nil and nf.wFlash and nf.wSpark and not nf.wCore and fm, "炸的那一帧：白闪 + 火星先出（白闪缩小了摆在跟前，火星照真位置喷；" .. sf .. "）")
  R.run(0.03)
  local stV = C.farSeeStats()
  check(stV.n >= 1 and stV.shown == 0, string.format("刚炸：车的替身先收起来（让火球盖住它；%d 辆、显示 %d）", stV.n, stV.shown))
  local L2 = logged(nil, 0.3)
  local n2, s2 = names(L2)
  local m2 = true
  for _, x in ipairs(L2) do if not x.mini and not isSpark(x) then m2 = false end end   -- 火星（wEmber）照真位置喷
  check(n2.wCore and n2.wFire and n2.wHeart and n2.wSoot and m2, "之后：大火球、翻滚的火、黑烟——同近处殉爆那一套粒子（" .. s2 .. "）")
  check(SH.stat.far - bits0 >= 10 and (st.farBurn or 0) == burn0 + 1, string.format("带火的碎块 %d 块（远处多给几块）；残骸接着烧登记了", SH.stat.far - bits0))
  -- 碎块（12-06，用户「远处看那个爆炸的带着火光的零件有bug」）：远处的画在 3D 世界里——每块一个看不见的小零件，身上一个亮点
  --   （BillboardGui，AlwaysOnTop 关着：按深度被山、楼、车挡住，烟盖在它前面）、飞着的一道火光、一半拖黑烟；
  --   不再画在 FarSee 那层界面里（那一层压在整个画面最上面：盖在火球、黑烟前面）
  local farOn, dotMin, glowOn, smokeN, onTop = 0, 1e9, 0, 0, 0
  for _, r in ipairs(SH.farRigs()) do
    if r.busy then
      farOn = farOn + 1
      if r.bb.Enabled then dotMin = math.min(dotMin, r.bb.Size.X.Offset) end
      if r.bb.AlwaysOnTop then onTop = onTop + 1 end
      if r.glow.Enabled then glowOn = glowOn + 1 end
      if r.smokeLive then smokeN = smokeN + 1 end
    end
  end
  local inFS = 0
  for _, d in ipairs(FS.world:GetDescendants()) do if d.Name == "FarBall" or d.Name == "FarBlock" then inFS = inFS + 1 end end
  check(farOn >= 8 and dotMin >= 3 and glowOn >= 4 and smokeN >= 3 and onTop == 0 and inFS == 0,
    string.format("碎块画在 3D 世界里：%d 块（亮点最小 %d 像素、%d 道火光、%d 道黑烟；压在最上面的 %d 个、界面层里 %d 个）", farOn, dotMin, glowOn, smokeN, onTop, inFS))
  local function tone()
    local lo, hi, warm = 1, 0, 0
    for _, r in ipairs(SH.farRigs()) do
      if r.busy and r.bb.Enabled then
        local c = r.outer.BackgroundColor3
        lo, hi = math.min(lo, c.R), math.max(hi, c.R)
        if c.R > c.B + 0.1 then warm = warm + 1 end
      end
    end
    return lo, hi, warm
  end
  local wl = tone()
  C.farSeeMode = "black"
  R.run(0.05)
  local _, bh = tone()
  C.farSeeMode = "color"
  R.run(0.05)
  local _, _, warm = tone()
  C.farSeeMode = "white"
  check(wl >= 0.58 and bh <= 0.26 and warm > 0, string.format("碎块的颜色：白热发白（%.2f）、黑热发黑（%.2f）、平时是火的颜色（%d 块）", wl, bh, warm))
  R.run(1.6)
  local stW = C.farSeeStats()
  check(stW.n >= 1 and stW.shown >= 1, string.format("一秒多以后残骸的替身又画出来（%d 辆、显示 %d）——原来一成残骸整辆从吊舱里消失", stW.n, stW.shown))
  -- 12-18（用户「远处坦克不是纯白色而是白色轮廓」）：热像里替身另拷一份——去掉贴图、不反光，视口满环境光、不打方向光：整辆一个颜色
  local function proxyLook()
    local nP, bad = 0, 0
    for _, m in ipairs(FS.world:GetChildren()) do
      if m.Name == "Far" then
        for _, d in ipairs(m:GetDescendants()) do
          if d:IsA("BasePart") then
            nP = nP + 1
            local tex = d:IsA("MeshPart") and d.TextureID or ""
            if d.Material ~= T.Enum.Material.SmoothPlastic or (tex ~= nil and tex ~= "") or d:FindFirstChildOfClass("SurfaceAppearance") then bad = bad + 1 end
          end
        end
      end
    end
    return nP, bad
  end
  local nP, badP = proxyLook()
  local amb, lc = FS.vpf.Ambient, FS.vpf.LightColor
  check(nP > 0 and badP == 0 and amb.R > 0.99 and amb.G > 0.99 and lc.R < 0.01,
    string.format("白热：远处的车整辆纯白（替身 %d 块，带贴图 / 不是哑光的 %d 块；视口环境光 %.2f、方向光 %.2f）", nP, badP, amb.R, lc.R))
  C.farSeeMode = "color"
  R.run(1)
  local amb2 = FS.vpf.Ambient
  check(amb2.R < 0.7 and FS.vpf.LightColor.R > 0.5, string.format("切回彩色：视口照太阳打光（环境光 %.2f）", amb2.R))
  C.farSeeMode = "white"
  R.run(1)
  local L3 = logged(nil, 5)
  local n3 = names(L3)
  check((n3.wPopFlash or 0) >= 2 and (n3.wfFire or 0) >= 8 and (n3.wfSmoke or 0) >= 4,
    string.format("接着：一发发殉爆（%d 下）、残骸烧着（火 %d 下、黑烟 %d 团）", n3.wPopFlash or 0, n3.wfFire or 0, n3.wfSmoke or 0))
  G.removeEnt(ent)
  R.run(1)
  local L4 = logged(nil, 3)
  local n4 = names(L4)
  check((n4.wfFire or 0) == 0, "残骸收走：不再烧（" .. tostring(n4.wfFire or 0) .. "）")
  check(st.big == big0 + 1, "只炸了一次")
end

print("⑧ 上限")
clearAll()
pod(6000, 16)
R.run(0.1)
local cut0 = VL.stat.miniCut
for i = 1, 30 do
  local q = target + V3((i % 6) * 60, 0, math.floor(i / 6) * 60)
  R.as("client", function() C.boom(q, 2.5, "bomb", "n", V3(0, -1, 0), nil, 30) end)
end
R.run(0.3)
local lv, md = VL.miniCount()
check(lv <= VL.mini.max and md <= VL.mini.max and VL.stat.miniCut > cut0,
  string.format("一下 30 颗炸弹：缩小的 %d 处（上限 %d），放不下的 %d 层没喷", lv, VL.mini.max, VL.stat.miniCut - cut0))
R.run(40)
check(#R.errors == 0, "没有报错：" .. table.concat(R.errors, " | "):sub(1, 700))
T.summary()

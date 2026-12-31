-- 激光制导照战雷（模拟器）：python3 tools/mock/run.py tools/mock/laserwt.lua
--   用户 12-03「激光制导导弹跟战雷一样哈 整套机制 从前端到后端」。规则、出处见 AirDefs.LASER 上面的说明
--   ① 数据：截获距离随照射器远近变（3657 米照射 → 3657 米；10 公里照射 → 一公里多；再远保底 610 米）、视场
--   ② 地狱火（服务器）：没激光、没瞄准点不给发；没激光、有瞄准点——惯性飞向瞄准点（带漂移），照上以后转跟踪；
--      跟踪以后丢了光斑不再找（再照也没用）；一直照着打中
--   ③ 烟幕：照射器到目标中间有烟——光斑打不上去，半主动的看不见、对方的激光告警不响
--   ④ 没有惯性段的（Kh-29L）：导引头先截获光斑才给发
--   ⑤ 驾束（旋风）：光束开着才给发；目标那头有烟照样跟；光束断了又接上——弹还在光束里才接得回来
--   ⑥ 激光炸弹：导引头只看速度方向 ±15°；照射器远了截获得晚
--   ⑦ 客户端：照射器是个开关（U），选着激光弹不自动照；动作栏那一格；发射时自动打开、弹没了自动关；
--      关掉自动：惯性发射，平显倒数，五秒以内提醒「打开激光」，打开以后转跟踪
local T = dofile(MOCK_DIR .. "/common.lua")
pcall(function() io.stdout:setvbuf("line") end)
local R, V3, CF, Enum = T.R, T.V3, T.CF, T.Enum
local check = T.check
local G = T.boot()
G.fortsHold = true
G.navyNoAI = true
G.aiVehOff = true
G.Config.Bots.minPerTeam = 0
T.runUntil(function() return G.worldReady end, 900)
local me = T.join("P1", 6612, true)
T.runUntil(function() return G.round and (G.round.phase == "prep" or G.round.phase == "battle") end, 60)
local P = G.P[me]
P.team = "def"
me.Team = G.TEAM.def
me.Neutral = false
me:SetAttribute("Side", "def")
G.pushOne(P)
R.run(1)
local C = T.C
G.allowInfantry = true
if C.menuShown and C.menuShown() then C.menuEnter() end
T.runUntil(function() return G.round.phase == "battle" end, 120)
T.actAs(me, "deploy", "rifle", "base")
R.run(2)
local AD = R.require(R.services.ReplicatedStorage:FindFirstChild("AirDefs"))
local VD = R.require(R.services.ReplicatedStorage:FindFirstChild("VehDefs"))
local M = AD.M
local function deg(a, b) return math.deg(math.acos(math.max(-1, math.min(1, a.Unit:Dot(b.Unit))))) end

print("① 数据：导引头看得见光斑的距离、视场")
do
  local LZ = AD.LASER
  check(LZ.agm114.mode == "salh" and LZ.agm114.loal == true and LZ.akd10.loal == true, "地狱火、AKD-10：半主动激光，能发射后截获（有惯性段）")
  check(LZ.kh29.mode == "salh" and not LZ.kh29.loal, "Kh-29L：半主动激光，要先截获（没有惯性段）")
  check(LZ.vikhr.mode == "beam", "旋风：驾束")
  check(LZ.gbu12.bomb and LZ.gbu12.rng == 3657 and LZ.gbu12.min == 610 and LZ.lt2.rng == 6000, "GBU-12 最远 3657 米、保底 610 米；雷石-2 最远 6 公里")
  local a1 = AD.laserAcq(LZ.gbu12, 3657 * M) / M
  local a2 = AD.laserAcq(LZ.gbu12, 10000 * M) / M
  local a3 = AD.laserAcq(LZ.gbu12, 40000 * M) / M
  local a0 = AD.laserAcq(LZ.gbu12, 1500 * M) / M
  check(math.abs(a1 - 3657) < 1 and math.abs(a0 - 3657) < 1, string.format("3657 米以内照射：%.0f 米就看得见（封顶）", a1))
  check(a2 > 1000 and a2 < 1500, string.format("10 公里外照射：%.0f 米才看得见（战雷实测约 1 公里）", a2))
  check(math.abs(a3 - 610) < 1, string.format("再远：保底 %.0f 米（2000 英尺）", a3))
  local o = V3(0, 1000, 0)
  local function at(angDeg, dist) return o + V3(math.sin(math.rad(angDeg)) * dist, 0, -math.cos(math.rad(angDeg)) * dist) end
  check(AD.laserSees(LZ.gbu12, o, V3(0, 0, -1), at(14, 3000), 3000) == true and AD.laserSees(LZ.gbu12, o, V3(0, 0, -1), at(16, 3000), 3000) == false,
    "激光炸弹的导引头：偏 14° 看得见、16° 看不见（±15°）")
  check(AD.laserSees(LZ.agm114, o, V3(0, 0, -1), at(29, 3000), 3000) == true and AD.laserSees(LZ.agm114, o, V3(0, 0, -1), at(31, 3000), 3000) == false,
    "地狱火的导引头：偏 29° 看得见、31° 看不见（±30°，估）")
end

-- 直升机悬在天上、机头对着北边 3000 格（一公里多）的靶车（T-72B3：没有激光告警、没有主动防护，打它量制导）；旁边 200 格一辆带激光告警的 T-90A（量告警）
--   往下看十六七度：再近再陡（原来 1500 格、三十度）已经在地狱火的最小射程边上，弹刚离轨飞得慢、转不过来，从车顶上飞过去
local TZ = -3000
local gy = math.max(G.Map.ground(0, 0), 0)
local p0 = V3(0, gy + 900, 0)
local noseAt = V3(0, math.max(G.Map.ground(0, TZ), 0) + 4, TZ)
local heli = G.spawnAircraft("def", "ah64e", CF(p0.X, p0.Y, p0.Z), nil, P)
P.char:PivotTo(CF(p0.X + 4, p0.Y, p0.Z))
T.act("enterVeh", heli.id)
R.run(0.3)
local st = C.fly
check(st ~= nil and st.pilot, "坐进 AH-64E")
if not st then T.summary() return end
st.ground = false
local hold = R.Heartbeat:Connect(function()
  if C.fly then
    C.fly.cf = R.CFrame.lookAt(p0, noseAt)
    C.fly.vel, C.fly.hv, C.fly.vy = V3(0, 0, 0), V3(0, 0, 0), 0
  end
end)
R.run(0.5)
local tgtV = G.newVehicle("atk", "t72b3", G.vehBaseAt(VD.get("t72b3"), 0, TZ, V3(0, 0, 1)))
local t90 = G.newVehicle("atk", "t90a", G.vehBaseAt(VD.get("t90a"), 200, TZ, V3(0, 0, 1)))
R.run(0.5)
check(tgtV ~= nil and tgtV.root ~= nil and t90 ~= nil and t90.root ~= nil, "放了一辆 T-72B3（靶车）、一辆 T-90A（带激光告警）")
if not (tgtV and t90) then T.summary() return end
local function tpos() return tgtV.root.CFrame.Position end
noseAt = tpos()
R.run(0.3)

-- 服务器打出来的弹、炸点
local launched, booms = {}, {}
local launch0, explode0 = G.launch, G.explode
G.launch = function(s)
  if s.kind == "bomb" or s.kind == "missile" then table.insert(launched, s) end
  return launch0(s)
end
G.explode = function(pos, w, src, sc)
  table.insert(booms, { p = pos, w = w })
  return explode0(pos, w, src, sc)
end
local function laseAt(p, id) R.as("server", function() G.airLase(heli, p, id) end) end
local function fireS(wid, aim) T.remoteAs(me, "Drive", { op = "fire", w = wid, aim = aim }) end
local function storesOf(wid)
  local n = 0
  for i in ipairs(heli.def.st) do if heli.load[i] == wid then n = n + heli.stores[i] end end
  return n
end
-- 跑 sec 秒，每帧先调 f（照着 / 不照）
local function run(sec, f)
  local n = math.floor(sec * 30 + 0.5)
  for _ = 1, n do
    if f then f() end
    R.run(1 / 30, 1 / 30)
  end
end
local function kill(s) if s then s.life = 0 end R.run(0.3) end

print("② 地狱火：惯性段、截获、丢了不再找")
do
  heli.lase, heli.nextStore = nil, 0
  local n0, r0, L0 = storesOf("agm114"), G.laserRefused or 0, #launched
  fireS("agm114", nil)
  R.run(0.2)
  check(#launched == L0 and (G.laserRefused or 0) == r0 + 1 and storesOf("agm114") == n0, "没激光、没瞄准点：不给发，弹没少")
  -- 没激光、有瞄准点：惯性发射
  heli.nextStore = 0
  local aim = tpos()
  fireS("agm114", aim)
  R.run(0.1)
  local s = launched[L0 + 1]
  check(s ~= nil and s.lsr == "iog" and s.iogPt ~= nil, "没激光、有瞄准点：发出去了，惯性（IOG）")
  if s then
    local dist = (aim - heli.root.CFrame.Position).Magnitude
    local off = (s.iogPt - aim).Magnitude
    check(off >= dist * 0.0099 and off <= dist * 0.0201, string.format("惯性落点偏 %.0f 格（发射距离 %.0f 格的 %.1f%%：战雷不开激光偏五十到一百米）", off, dist, off / dist * 100))
    R.run(0.5)
    check(s.aimPt ~= nil and (s.aimPt - s.iogPt).Magnitude < 0.01 and s.tgt == nil, "惯性段：朝发射时记下的那一点飞")
    local fs = C.flyingShots and C.flyingShots[s.id]
    check(fs ~= nil and fs.lsr == "iog" and fs.lsrP ~= nil and (fs.lsrP - s.iogPt).Magnitude < 0.01, "客户端知道这枚弹在惯性飞、飞向哪")
    -- 照上：转跟踪
    run(0.5, function() laseAt(tpos(), tgtV.id) end)
    check(s.lsr == "trk" and s.tgt == tgtV, "飞行中照上：导引头截获，转跟踪（TRK），追那辆车")
    check(fs ~= nil and fs.lsr == "trk", "客户端：这枚弹转成跟踪")
    -- 不照了：0.6 秒以后丢
    run(0.4)
    check(s.lsr == "trk", "断了 0.4 秒：还按上一个点飞")
    run(0.8)
    check(s.lsr == "lost" and s.tgt == nil and s.aimPt == nil, "断了 1.2 秒：丢了，不再修正（按弹道掉）")
    run(1.0, function() laseAt(tpos(), tgtV.id) end)
    check(s.lsr == "lost" and s.tgt == nil and s.aimPt == nil, "再照一秒：不会再找（战雷：地狱火截获过以后丢了就丢了）")
    kill(s)
  end
  -- 发射前就照着：直接跟踪，一直照着打中
  heli.nextStore = 0
  local L1, b1 = #launched, #booms
  laseAt(tpos(), tgtV.id)
  fireS("agm114", nil)
  R.run(0.05)
  local s2 = launched[L1 + 1]
  check(s2 ~= nil and s2.lsr == "trk" and s2.iogPt == nil, "发射前导引头就看得见光斑：直接跟踪发射")
  if s2 then
    local hit = nil
    for _ = 1, 30 * 20 do
      laseAt(tpos(), tgtV.id)
      R.run(1 / 30, 1 / 30)
      for i = b1 + 1, #booms do if booms[i].w == AD.W.agm114 then hit = booms[i].p end end
      if hit then break end
    end
    check(hit ~= nil and (hit - tpos()).Magnitude < 14, string.format("一直照着：打中（炸点离车 %.1f 格）", hit and (hit - tpos()).Magnitude or -1))
  end
  R.run(0.5)
end

print("③ 烟幕挡激光")
do
  local function p90() return t90.root.CFrame.Position end
  heli.lase, heli.nextStore, heli.lasePingT, t90.lwsPingT = nil, 0, 0, 0
  check(G.kitLwsOf(t90) ~= nil, "T-90A 带激光告警")
  local n0 = G.lwsPings or 0
  laseAt(p90(), t90.id)
  R.run(0.1)
  check((G.lwsPings or 0) == n0 + 1 and heli.lase ~= nil and heli.lase.smoked == false, "没有烟：照上了，对方告警")
  -- 直升机到车的连线中间放一团烟
  local sm = { p = heli.root.CFrame.Position:Lerp(p90(), 0.6), r = 60, t0 = R.clock() - 5, t1 = R.clock() + 60 }
  table.insert(G.smokes, sm)
  heli.lasePingT, t90.lwsPingT = 0, 0
  local n1 = G.lwsPings or 0
  laseAt(p90(), t90.id)
  R.run(0.1)
  local _, _, _, _, smoked = G.airLaseOf({ byEnt = heli.id })
  check(heli.lase ~= nil and heli.lase.smoked == true and smoked == true, "中间有烟：光束被挡在半路（光斑没打上去）")
  check((G.lwsPings or 0) == n1, "被烟挡住：对方的激光告警不响")
  local L0 = #launched
  laseAt(p90(), t90.id)
  fireS("agm114", p90())
  R.run(0.05)
  local s = launched[L0 + 1]
  check(s ~= nil and s.lsr == "iog", "被烟挡住时发射地狱火：导引头没有光斑可看，只能惯性")
  if s then
    run(0.8, function() laseAt(p90(), t90.id) end)
    check(s.lsr == "iog", "一直隔着烟照：还是惯性")
    kill(s)
  end
  for i = #G.smokes, 1, -1 do if G.smokes[i] == sm then table.remove(G.smokes, i) end end
  heli.lase = nil
end

-- 借 AH-64 的一个挂点挂别的弹（服务器那边直接换，只测服务器的规则）
local slot = nil
for i in ipairs(heli.def.st) do if heli.load[i] == "agm114" then slot = i break end end
local function carry(wid, n) heli.load[slot], heli.stores[slot] = wid, n or 4 end

print("④ Kh-29L：先截获才给发")
do
  carry("kh29", 2)
  heli.lase, heli.nextStore = nil, 0
  local L0, r0 = #launched, G.laserRefused or 0
  fireS("kh29", tpos())
  R.run(0.2)
  check(#launched == L0 and (G.laserRefused or 0) == r0 + 1 and heli.stores[slot] == 2, "没照：不给发（有瞄准点也不行，它没有惯性段）")
  heli.nextStore = 0
  laseAt(tpos(), tgtV.id)
  fireS("kh29", nil)
  R.run(0.05)
  local s = launched[L0 + 1]
  check(s ~= nil and s.lsr == "trk" and heli.stores[slot] == 1, "照着、导引头看得见：跟踪发射")
  if s then
    run(1.3)
    check(s.lsr == "lost" and s.aimPt == nil, "不照了：丢了、按弹道掉")
    kill(s)
  end
  -- 光斑在导引头视场外面（机头正后方）：不给发
  heli.nextStore = 0
  local L1, r1 = #launched, G.laserRefused or 0
  local behind = heli.root.CFrame.Position + V3(0, -200, 3000)
  laseAt(behind, nil)
  fireS("kh29", nil)
  R.run(0.2)
  check(#launched == L1 and (G.laserRefused or 0) == r1 + 1, "光斑在机头后面（导引头视场外）：不给发")
end

print("⑤ 旋风：驾束")
do
  carry("vikhr", 4)
  heli.lase, heli.nextStore = nil, 0
  local eye = heli.root.CFrame.Position
  local bp = eye + V3(0, 0, -12000)   -- 光束指着正北、和直升机一样高的一点（天上：驾束弹的光束是个方向；放远一点，这几项量完弹还在飞）
  local L0, r0 = #launched, G.laserRefused or 0
  fireS("vikhr", bp)
  R.run(0.2)
  check(#launched == L0 and (G.laserRefused or 0) == r0 + 1, "光束没开：不给发")
  heli.nextStore = 0
  laseAt(bp, nil)
  fireS("vikhr", nil)
  R.run(0.05)
  local s = launched[L0 + 1]
  check(s ~= nil and s.lsr == "trk", "光束开着：发出去了，跟着光束")
  if s then
    -- 光束那一头（离直升机 11000 格）放一团烟：光斑打不过去，但驾束弹照样跟（弹尾的接收器看的是发射机）
    local sm = { p = eye + V3(0, 0, -11000), r = 40, t0 = R.clock() - 5, t1 = R.clock() + 60 }
    table.insert(G.smokes, sm)
    run(0.6, function() laseAt(bp, nil) end)
    check(heli.lase ~= nil and heli.lase.smoked == true and s.lsr == "trk" and s.aimPt ~= nil, "光束那一头有烟：光斑打不过去，驾束弹照样跟着光束")
    for i = #G.smokes, 1, -1 do if G.smokes[i] == sm then table.remove(G.smokes, i) end end
    -- 光束断 1 秒：丢；再接上：弹还在光束里（3° 以内）接得回来
    run(2.4, function() laseAt(bp, nil) end)   -- 先让它飞进光束里（12-05：旋风照战雷的卡从悬停起步、六秒才烧到 600 米 / 秒，头两秒还慢，多给一点时间）
    run(1.0)
    check(s.lsr == "lost", "光束断了 1 秒：丢了")
    local offDeg = deg(bp - eye, s.pos - eye)
    run(0.3, function() laseAt(bp, nil) end)
    check(offDeg < 3 and s.lsr == "trk", string.format("光束接上、弹还在光束里（偏 %.1f°）：接回来了", offDeg))
    -- 再断，光束挪到 25° 以外：弹不在光束里，接不回来
    run(1.1)   -- 上一次报告 0.35 秒以内还算数、再过 0.6 秒才算丢
    check(s.lsr == "lost", "光束又断了一秒多：丢了")
    local away = eye + V3(math.sin(math.rad(25)) * 12000, 0, -math.cos(math.rad(25)) * 12000)
    run(0.3, function() laseAt(away, nil) end)
    check(s.lsr == "lost", "光束挪到 25° 以外：弹不在光束里，接不回来")
    kill(s)
  end
  carry("agm114", 4)
  heli.lase = nil
end

print("⑥ 激光炸弹：视场、照射距离")
do
  local function bomb(pos, vel)
    return G.launch({ kind = "bomb", pos = pos, vel = vel, w = AD.W.gbu12, wid = "gbu12", src = { P = P, team = "def", name = "P1" }, ignore = { heli.model },
      life = 30, step = G.airBombStep, age = 0, byEnt = heli.id })
  end
  local eye = heli.root.CFrame.Position
  -- 光斑放在天上（和直升机一样高：中间没有地形）；炸弹从光斑南边往北飞
  local spot = eye + V3(0, 0, -9000)          -- 照射器离光斑 9000 格（3.2 公里）：截获距离封顶 3657 米 = 10240 格
  local function rel(angDeg, dist) return spot + V3(math.sin(math.rad(angDeg)) * dist, 0, math.cos(math.rad(angDeg)) * dist) end
  local s1 = bomb(rel(10, 5000), V3(0, 0, -600))    -- 速度方向和光斑差 10°
  local s2 = bomb(rel(25, 5000), V3(0, 0, -600))    -- 差 25°
  run(0.5, function() laseAt(spot, nil) end)
  check(s1.lsr == "trk" and s1.aimPt ~= nil, "光斑偏速度方向 10°：截获（TRK）")
  check(s2.lsr == nil and s2.aimPt == nil, "偏 25°：看不见，当普通炸弹掉")
  kill(s1)
  s2.life = 0
  -- 照射器离得远：截获得晚
  local far = eye + V3(0, 0, -22000)          -- 22000 格（7.9 公里）：截获距离 10240² / 22000 = 4766 格（1.7 公里）
  local acq = AD.laserAcq(AD.LASER.gbu12, 22000)
  local function relF(dist) return far + V3(0, 0, dist) end
  local s3 = bomb(relF(acq + 500), V3(0, 0, -900))
  local s4 = bomb(relF(acq - 600), V3(0, 0, -900))
  run(0.4, function() laseAt(far, nil) end)
  check(heli.lase ~= nil, "7.9 公里外照得到")
  check(s4.lsr == "trk", string.format("照射器 7.9 公里：弹离光斑 %.0f 米——截获", (s4.pos - far).Magnitude / M))
  check(s3.lsr == nil, string.format("同样照着，弹离光斑 %.0f 米（截获距离 %.0f 米以外）：还看不见", (s3.pos - far).Magnitude / M, acq / M))
  -- 再飞一会儿进了截获距离
  run(0.7, function() laseAt(far, nil) end)
  check(s3.lsr == "trk", string.format("飞近到 %.0f 米：截获", (s3.pos - far).Magnitude / M))
  -- 截获以后丢了、光斑回到视场里：炸弹能再截获（估：宝石路的导引头不记状态）
  run(1.0)
  check(s3.lsr == "lost" and s3.aimPt == nil, "不照了：按抛物线掉")
  run(0.3, function() laseAt(far, nil) end)
  check(s3.lsr == "trk", "又照上：再截获")
  s3.life, s4.life = 0, 0
  R.run(0.3)
  heli.lase = nil
end

print("⑥b 地面的激光：测距、驾束导弹的光束也触发激光告警")
do
  local BAL = R.require(R.services.ReplicatedStorage:FindFirstChild("Ballistics"))
  check(VD.W.kornet.beam == true and BAL.AMMO.refleks.beam == true and BAL.AMMO.m120.beam == true and BAL.AMMO.m120f.beam == true,
    "驾束的：短号、炮射「反射」、9M120-1 / 9M120-1F")
  check(VD.W.tow2.beam == nil and VD.W.konkurs.beam == nil and VD.W.milan.beam == nil and VD.W.malyutka.beam == nil, "有线 / 无线电指令的（陶式、竞技、米兰、婴儿）不算")
  local o = heli.root.CFrame.Position
  local p90 = t90.root.CFrame.Position
  local ld = (p90 - o).Unit
  -- 第 ③ 项照过这辆 T-90A：它的「窗帘」一报警就自动打了一组烟幕弹（烟要三十秒才散）——先把场上的烟清掉再量
  for i = #G.smokes, 1, -1 do table.remove(G.smokes, i) end
  t90.lwsPingT = 0
  local n0 = G.lwsPings or 0
  local got = 0
  R.as("server", function() got = G.laserLine(o, ld, 30000, "def") end)
  check(got == 1 and (G.lwsPings or 0) == n0 + 1, string.format("激光顺着这条线打过去：线上的 T-90A 告警（报了 %s 辆、告警次数 %d → %d；车还在 %s、带告警 %s、隔着烟 %s、在车表里 %s）",
    tostring(got), n0, G.lwsPings or 0, tostring(t90.alive), tostring(G.kitLwsOf(t90) ~= nil), tostring(G.smokeBlocks(o, p90)),
    tostring((function() for _, v in ipairs(G.vehicles or {}) do if v == t90 then return true end end return false end)())))
  t90.lwsPingT = 0
  R.as("server", function() got = G.laserLine(o, ld, 30000, "atk") end)
  check(got == 0, "自己人的激光不报")
  R.as("server", function() got = G.laserLine(o, (CF(0, 0, 0) * R.CFrame.Angles(0, math.rad(3), 0)):VectorToWorldSpace(ld), 30000, "def") end)
  check(got == 0, "偏开 3°（线离车一百多格）：不报")
  local sm = { p = o:Lerp(p90, 0.5), r = 60, t0 = R.clock() - 5, t1 = R.clock() + 60 }
  table.insert(G.smokes, sm)
  R.as("server", function() got = G.laserLine(o, ld, 30000, "def") end)
  check(got == 0, "中间隔着烟：照不到，不报")
  for i = #G.smokes, 1, -1 do if G.smokes[i] == sm then table.remove(G.smokes, i) end end
end

print("⑦ 客户端：照射器开关、自动打开、提醒")
do
  -- 前面那辆靶车被打掉了：旁边 200 格再放一辆
  local tgt2 = G.newVehicle("atk", "t72b3", G.vehBaseAt(VD.get("t72b3"), -200, TZ, V3(0, 0, 1)))
  R.run(1.0)
  check(tgt2 ~= nil and tgt2.alive, "再放一辆靶车")
  local function p2() return tgt2.root.CFrame.Position end
  local function selW(id)
    for i, w in ipairs(st.wl) do if w == id then st.wi = i return true end end
    return false
  end
  check(selW("agm114"), "选上地狱火")
  st.tgp, st.lock = nil, nil
  R.run(0.6)
  local LI = C.flyLaserInfo()
  check(LI.has == true and LI.on == false and st.lasing ~= true and G.airLaseOf({ byEnt = heli.id }) == nil, "选着激光弹、照射器没开：不照")
  local function cell()
    for _, f in ipairs(C.FUNC_KEYS.air(st)) do if f.fn == "laser" then return f end end
    return nil
  end
  local c0 = cell()
  check(c0 ~= nil and c0.key == ";" and c0.on == false, "动作栏有「激光照射」那一格（;），关着")
  -- 瞄准点定在车上，按 U
  st.tgp = { p = p2(), em = tgt2.model, id = tgt2.id, maskT = 0 }
  T.tap(Enum.KeyCode.Semicolon)
  R.run(0.4)
  LI = C.flyLaserInfo()
  check(st.laserOn == true and LI.on == true and st.lasing == true, "按 ;：照射器打开，照着瞄准点")
  check(heli.lase ~= nil and heli.lase.tgt == tgt2, "服务器记着照射点（照的是那辆车）")
  check(cell() ~= nil and cell().on == true, "动作栏那一格亮了")
  local W = C.wtFlight
  check(W ~= nil and W.laserTxt ~= nil and W.laserTxt.Visible == true and W.laserTxt.Text:find(C.T("air.lsrOn"), 1, true) ~= nil,
    "平显下面写着「激光 开」（" .. tostring(W and W.laserTxt and W.laserTxt.Text) .. "）")
  T.tap(Enum.KeyCode.Semicolon)
  R.run(0.6)
  check(st.laserOn ~= true and st.lasing ~= true and G.airLaseOf({ byEnt = heli.id }) == nil, "再按 ;：关了，服务器那边照射点过期")

  -- 发射时自动打开（默认）
  check(C.autoLaserOff ~= true, "默认：发射激光制导武器时自动打开照射器")
  heli.nextStore, st.nextFire = 0, 0
  local L0, b0 = #launched, #booms
  local n0 = storesOf("agm114")
  st.missile = true
  R.run(0.1)
  st.missile = false
  local s = launched[L0 + 1]
  check(st.laserOn == true and st.laserAuto == true, "按发射：照射器自己打开了")
  check(s ~= nil and s.lsr == "trk" and storesOf("agm114") == n0 - 1, "这一下就跟踪发射（照射点和发射一起报上去）")
  R.run(0.5)
  LI = C.flyLaserInfo()
  check(LI.m == "trk" and LI.tti ~= nil and LI.tti > 0 and LI.alert == false, string.format("平显：跟踪，还有 %.1f 秒到", LI.tti or -1))
  check(W.laserTxt.Text:find(C.T("air.lsr.trk"), 1, true) ~= nil, "平显那一行写着跟踪（" .. W.laserTxt.Text .. "）")
  local hit = nil
  T.runUntil(function()
    for i = b0 + 1, #booms do if booms[i].w == AD.W.agm114 then hit = booms[i].p end end
    return hit ~= nil
  end, 20)
  check(hit ~= nil and (hit - p2()).Magnitude < 14, string.format("客户端一直照着：打中（炸点离车 %.1f 格）", hit and (hit - p2()).Magnitude or -1))
  R.run(2.5)
  check(st.laserOn ~= true, "自动打开的：弹没了以后自己关掉")

  -- 关掉「自动打开」：惯性发射、倒数、提醒、打开以后转跟踪
  C.autoLaserOff = true
  st.tgp = { p = p2() + V3(0, 3, 0), maskT = 0 }   -- 地面点（那辆车刚被打掉）
  heli.nextStore, st.nextFire = 0, 0
  local L1 = #launched
  R.run(0.3)
  st.missile = true
  R.run(0.1)
  st.missile = false
  local s2 = launched[L1 + 1]
  check(st.laserOn ~= true and s2 ~= nil and s2.lsr == "iog", "关掉自动：照射器没开，地狱火惯性发射")
  if s2 then
    R.run(0.4)
    LI = C.flyLaserInfo()
    check(LI.m == "iog" and LI.tti ~= nil, string.format("平显：惯性，还有 %.1f 秒到", LI.tti or -1))
    local alerted, ttiAt = false, nil
    T.runUntil(function()
      local I = C.flyLaserInfo()
      if I.alert then alerted, ttiAt = true, I.tti end
      return alerted or s2.gone or s2.killed or not s2.pos
    end, 12)
    check(alerted and ttiAt ~= nil and ttiAt <= 5, string.format("还有 %.1f 秒到、激光没开：提醒「打开激光」", ttiAt or -1))
    local seen = false
    for _ = 1, 12 do
      R.run(1 / 30, 1 / 30)
      if W.laserAlert.Visible then seen = true end
    end
    check(seen and W.laserAlert.Text == C.T("air.laserNow") and not W.laserAlert.Text:find("%", 1, true), "平显顶上闪「" .. tostring(W.laserAlert.Text) .. "」")
    T.tap(Enum.KeyCode.Semicolon)
    R.run(0.4)
    check(st.laserOn == true and s2.lsr == "trk", "按 ; 打开：导引头截获，转跟踪（" .. tostring(s2.lsr) .. "）")
    LI = C.flyLaserInfo()
    check(LI.alert == false, "提醒没了")
    kill(s2)
  end
  -- 自己手动打开的不会自动关
  R.run(3)
  check(st.laserOn == true, "手动打开的：弹没了也不自动关")
  T.tap(Enum.KeyCode.Semicolon)
  R.run(0.3)
  -- 服务器不让发的（没激光、没瞄准点）：客户端本地先扣过的数按服务器的重新对
  local si = nil
  for i, x in ipairs(st.load or {}) do if x == "agm114" and (heli.stores[i] or 0) > 0 then si = i break end end
  check(si ~= nil and st.storesLocal ~= nil, "客户端记着各挂点的弹数")
  if si and st.storesLocal then
    R.run(0.8)
    st.storesLocal[si] = heli.stores[si] - 1   -- 当作本地先扣了一枚
    heli.lase, heli.nextStore = nil, 0
    local rr = G.laserRefused or 0
    fireS("agm114", nil)
    R.run(1.5)
    check((G.laserRefused or 0) == rr + 1 and st.stores[si] == heli.stores[si], string.format("服务器没让发：本地的数对回服务器的（%s / %s）", tostring(st.stores[si]), tostring(heli.stores[si])))
  end
  C.autoLaserOff = false
end

hold:Disconnect()
check(#R.errors == 0, "没有报错：" .. table.concat(R.errors, " | "))
T.summary()

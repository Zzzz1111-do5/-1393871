-- 导弹视角、导弹画法（模拟器）：python3 tools/mock/run.py tools/mock/mslcam.lua
--   用户 11-27：「l没法看导弹视角目前」「导弹转弯貌似是一个个直角这样转弯的」「激光制导导弹是顺时针旋转着这样打过去的」
--   ① 开着飞机打出去一枚弹，按 L：镜头跟到弹后面（飞行镜头不再把它盖掉）；再按 L 回来
--   ② 弹急转弯：客户端画的弹一帧一帧的方向变化都不大（不再每 0.3 秒一下拐个角），总共转过去一大截
--   ③ 驾束 / 指令制导的反坦克弹（旋风、突击）绕弹轴顺时针转；12-03 用户「目前导弹飞起来应该要能顺时针旋转吧」：别的导弹（空空弹）也转、慢一点；
--      车载反坦克导弹（短号，VehDefs 的武器）也按型号的模型画（借旋风的外形）、顺时针转；模型零件真的绕弹轴转了（从后面看顺时针）
--   12-11 B 第七十八包（用户「……以及导弹视角」，老账「切到导弹视角更顺滑」）：
--   ④ 按 L 镜头是飞过去的（0.45 秒，一帧挪不多，头几帧慢）；再按 L 飞回去（0.6 秒）；视场跟着变
--   ⑤ 跟着的时候底下那一行是「弹名 · 马赫数 · 公里每时」（原来每帧被旧小窗的「几公里 T-几秒」盖掉）；越快视场越宽
--   ⑥ 弹往地上扎：镜头一直在地面以上、不钻地；打中以后停在落点、往后上方退，停够了再飞回来
--   ⑦ 跟着的时候烟绳照常画、只把离弹最近的一截藏起来；不跟了整条恢复（原来跟的时候整条关掉，天上那条烟缺一大截）
--   ⑧ 服务器校正一下跳过去：旧烟绳停在原地关掉、新的从跳到的地方起（不拉直线）；烟团也不沿着跳的那截撒
--   ⑨ 跟着的时候阵亡了：马上让给阵亡镜头（不飞回去）
local T = dofile(MOCK_DIR .. "/common.lua")
pcall(function() io.stdout:setvbuf("line") end)
local R, V3, CF, Enum = T.R, T.V3, T.CF, T.Enum
local check = T.check

local G = T.boot()
G.fortsHold = true
G.navyNoAI = true
G.Config.Bots.minPerTeam = 0
T.runUntil(function() return G.worldReady end, 900)
local me = T.join("P1", 6511, true)
T.runUntil(function() return G.round and (G.round.phase == "prep" or G.round.phase == "battle") end, 60)
local P = G.P[me]
P.team = "atk"
me.Team = G.TEAM.atk
me.Neutral = false
me:SetAttribute("Side", "atk")
G.pushOne(P)
R.run(1)
local C = T.C
T.actAs(me, "deploy", "rifle", "base")
R.run(2)
T.runUntil(function() return G.round.phase == "battle" end, 120)
local AD = R.require(R.services.ReplicatedStorage:FindFirstChild("AirDefs"))
local gy = math.max(G.Map.ground(0, 0), 0)
local p0 = V3(0, gy + 1500, 0)
local jet = G.spawnAircraft("atk", "j20", CF(p0.X, p0.Y, p0.Z), nil, P)
P.char:PivotTo(CF(p0.X + 4, p0.Y, p0.Z))
T.act("enterVeh", jet.id)
R.run(0.3)
local st = C.fly
check(st ~= nil and st.pilot, "坐进歼-20")
if not st then T.summary() return end
st.ground, st.gear, st.gearWant = false, 0, 0
local hold = R.Heartbeat:Connect(function()
  if C.fly then
    C.fly.cf = R.CFrame.lookAt(p0, p0 + V3(0, 0, -1))
    C.fly.vel, C.fly.spd, C.fly.vdir = V3(0, 0, -300), 300, V3(0, 0, -1)
  end
end)
R.run(0.5)
local cam = R.services.Workspace.CurrentCamera

local function fire(wid, aimPt)
  local w = AD.W[wid]
  return G.launch({ kind = "missile", pos = p0 + V3(0, -6, -30), vel = V3(0, 0, -900), w = w, src = { P = P, team = "atk", name = "P1" }, ignore = { jet.model },
    life = 30, step = G.airGuideMissile, age = 0, byEnt = jet.id, aimPt = aimPt })
end

print("① 按 L 跟踪自己的导弹")
local s1 = fire("pl10", p0 + V3(0, 0, -30000))
R.run(0.4)
local fs = C.flyingShots and C.flyingShots[s1.id]
check(fs ~= nil and C.mslCamState() ~= nil, "客户端认出这是自己打的弹（可以按 L 跟踪）")
T.tap(Enum.KeyCode.L)
R.run(0.6)
check(C.mslFollowing() == true, "按 L：进跟踪")
fs = C.flyingShots[s1.id]
local d1 = fs and (cam.CFrame.Position - fs.p).Magnitude or math.huge
local d0 = (cam.CFrame.Position - st.cf.Position).Magnitude
check(fs ~= nil and d1 < 80 and d0 > 150, string.format("镜头在弹后面（离弹 %.0f 格、离自己的飞机 %.0f 格）", d1, d0))
T.tap(Enum.KeyCode.L)
R.run(0.8)   -- 12-11：飞回去要 0.6 秒
check(C.mslFollowing() == false and (cam.CFrame.Position - st.cf.Position).Magnitude < 150, "再按 L：回到自己的飞机")
s1.life = 0
R.run(0.3)

print("② 急转弯画得顺")
local s2 = fire("pl10", p0 + V3(20000, 0, -20000))   -- 目标点在右前 45°（导引头看得见）：满过载转过去
R.run(0.1)
local prev, maxStep, first, last = nil, 0, nil, nil
for _ = 1, 75 do
  R.run(1 / 30, 1 / 30)
  local f = C.flyingShots[s2.id]
  if not f or f.v.Magnitude < 1 then break end
  local d = f.v.Unit
  first = first or d
  if prev then maxStep = math.max(maxStep, math.deg(math.acos(math.max(-1, math.min(1, prev:Dot(d)))))) end
  prev, last = d, d
end
local total = (first and last) and math.deg(math.acos(math.max(-1, math.min(1, first:Dot(last))))) or 0
check(total > 30, string.format("2.5 秒里一共转过去 %.0f°", total))
check(maxStep < 6, string.format("一帧最多转 %.1f°（原来每 0.3 秒一下拐个角）", maxStep))
s2.life = 0
R.run(0.3)

print("③ 驾束 / 指令制导的反坦克弹顺时针自转")
local s3 = fire("vikhr", p0 + V3(0, -1400, -9000))
local s4 = fire("pl10", p0 + V3(0, 0, -30000))
R.run(0.2)
local f3, f4 = C.flyingShots[s3.id], C.flyingShots[s4.id]
if f3 then f3.helix = nil end   -- 12-03 起旋风还绕着瞄准线打螺旋（整枚弹在挪）：下面量「绕弹轴转的方向」先把螺旋关掉
local r0 = f3 and f3.roll or 0
R.run(0.3)
check(f3 ~= nil and f3.spin ~= nil and f3.spin > 0 and f3.roll ~= r0, string.format("旋风在转（每秒 %.1f 圈）", f3 and (f3.spin or 0) / (2 * math.pi) or 0))
-- 12-03 起自转按真弹（AirDefs.FLIGHT，用户「我需要完美还原」）：霹雳-10 这类空空弹滚转稳定、不转（原来 12-03 上午一律让它慢慢转）
check(f4 ~= nil and f4.spin == nil, "空空弹（霹雳-10）滚转稳定：不转")
-- 顺时针（从后面看）：弹体上一块偏离弹轴的零件，在「从弹尾往前看」的画面里转的方向
if f3 and f3.wm then
  local k = nil   -- 盯着同一块零件（离弹轴最远的那块：四片翼对称，每帧重挑会挑到别的翼）
  local function ang()
    local cf = R.CFrame.lookAt(f3.p, f3.p + f3.v)
    if not k then
      local best = 0
      for i, pt in ipairs(f3.wm.parts) do
        local lp = cf:PointToObjectSpace(pt.Position)
        local r = math.sqrt(lp.X * lp.X + lp.Y * lp.Y)
        if r > best then best, k = r, i end
      end
    end
    local lp = cf:PointToObjectSpace(f3.wm.parts[k].Position)
    return math.atan2(lp.Y, lp.X)
  end
  local a1 = ang()
  R.run(1 / 60)
  local a2 = ang()
  local da = a1 and a2 and ((a2 - a1 + math.pi) % (2 * math.pi) - math.pi) or 0
  check(da < -0.05, string.format("从后面看顺时针（离弹轴最远那块一帧转 %.1f°，负的是顺时针）", math.deg(da)))
end
s3.life, s4.life = 0, 0
-- 车载反坦克导弹：短号（VehDefs.W.kornet，没有 id）
local VD = R.require(R.services.ReplicatedStorage:FindFirstChild("VehDefs"))
local s5 = G.launch({ kind = "missile", pos = p0 + V3(30, -1300, 0), vel = V3(0, 0, -300), w = VD.W.kornet, src = { P = P, name = "P1", team = "atk" },
  life = 6, age = 0 })
R.run(0.3)
local f5 = C.flyingShots[s5.id]
check(f5 ~= nil and f5.wm ~= nil and f5.w == "kornet", "短号：客户端认得出是短号（" .. tostring(f5 and f5.w) .. "），按型号的模型画（" .. tostring(f5 and f5.wm and #f5.wm.parts) .. " 块）")
check(f5 ~= nil and (f5.spin or 0) > 0, "短号顺时针转着飞")
s5.life = 0
R.run(0.3)

print("④ 切进去、切回来是飞过去的")
local function camTrack(sec, f)   -- 每帧记镜头位置 / 视场（f 每帧多算一样东西）
  local out = {}
  local n = math.floor(sec * 60 + 0.5)
  for i = 1, n do
    R.run(1 / 60, 1 / 60)
    out[i] = { p = cam.CFrame.Position, fov = cam.FieldOfView, x = f and f() }
  end
  return out
end
do
  local s6 = fire("pl10", p0 + V3(0, 0, -40000))
  R.run(0.5)
  local start = cam.CFrame.Position
  local fov0 = cam.FieldOfView
  T.tap(Enum.KeyCode.L)
  local f6 = C.flyingShots[s6.id]
  local sn0 = f6 and f6.snapN
  local tr = camTrack(0.7, function() local f = C.flyingShots[s6.id] return f and { p = f.p, sn = f.snapN } end)
  local fin = tr[#tr]
  local total = (fin.p - start).Magnitude
  local first = (tr[1].p - start).Magnitude
  local maxStep, iMax, snapI, snapStep, snapD = 0, 0, nil, 0, 0
  for i = 2, #tr do
    local d = (tr[i].p - tr[i - 1].p).Magnitude
    local x0, x1 = tr[i - 1].x, tr[i].x
    if not snapI and x0 and x1 and x1.sn ~= sn0 then snapI, snapD = i, (x1.p - x0.p).Magnitude end
    if snapI then snapStep = math.max(snapStep, d) elseif d > maxStep then maxStep, iMax = d, i end
  end
  if snapI then   -- 跟着的时候服务器校正一下把弹挪过去了：镜头不跟着瞬移
    check(snapStep < snapD * 0.3 + 120, string.format("第 %d 帧弹被校正挪了 %.0f 格：镜头一帧最多挪 %.0f 格（不跟着瞬移，几帧追上去）", snapI, snapD, snapStep))
  end
  local mp = tr[#tr].x and tr[#tr].x.p
  check(C.mslFollowing() and mp and (fin.p - mp).Magnitude < 60, string.format("0.7 秒后到了弹后面（离弹 %.0f 格）", mp and (fin.p - mp).Magnitude or -1))
  check(first < total * 0.04, string.format("第一帧只挪了一点（%.0f 格，全程 %.0f 格）：不是一下跳过去", first, total))
  -- 跟着的时候服务器校正可能一下把弹挪过去几百格（客户端预测的和服务器差太远）：镜头不跟着瞬移，几帧追上去——算最大一帧时把那几帧去掉看「飞过去」本身
  -- 弹自己一秒飞几百格：镜头一帧挪的 = 跟着弹走的 + 飞过去的那份（最快在中间，smoothstep 斜率 1.5）
  local s6f = C.flyingShots[s6.id]
  local vstep = s6f and s6f.v.Magnitude / 60 or 0
  check(maxStep < total / 27 * 1.5 + vstep * 1.6 + 5, string.format("一帧最多挪 %.0f 格（第 %d 帧；匀着飞要 %.0f 格）", maxStep, iMax, total / 27))
  check(math.abs(tr[4].fov - fov0) > 0.01 and math.abs(fin.fov - 55) < 9.5, string.format("视场跟着变（%.0f° → %.1f°）", fov0, fin.fov))
  -- 飞回去
  local camF = cam.CFrame.Position
  T.tap(Enum.KeyCode.L)
  local back = camTrack(0.8)
  local plane = st.cf.Position
  local first2 = (back[1].p - camF).Magnitude
  local tot2 = (camF - plane).Magnitude
  check(C.mslFollowing() == false and first2 < tot2 * 0.05, string.format("再按 L：不是一下跳回来（第一帧挪 %.0f 格，要回去 %.0f 格）", first2, tot2))
  check((back[#back].p - plane).Magnitude < 150, string.format("0.8 秒后回到自己的飞机（离 %.0f 格）", (back[#back].p - plane).Magnitude))
  local mid = back[18]   -- 0.3 秒：正飞在半路
  check((mid.p - plane).Magnitude > 150 and (mid.p - camF).Magnitude > 40, "半路上：既不在弹那儿、也还没到飞机")
  s6.life = 0
  R.run(0.3)
end

print("⑤ 底下那一行：弹名 · 马赫数 · 公里每时；越快视场越宽")
do
  local s7 = fire("pl10", p0 + V3(0, 0, -40000))
  R.run(0.3)
  T.tap(Enum.KeyCode.L)
  R.run(1.2)
  local txt = nil
  for _, t in ipairs(T.texts("km/h")) do if string.find(t, "M %d") then txt = t end end   -- 飞机平显上也有「km/h」：找带马赫数的那一行
  check(txt ~= nil, "底下那一行写着马赫数、公里每时：" .. tostring(txt))
  local wrong = false
  for _, t in ipairs(T.texts("T%-")) do if string.find(t, "km", 1, true) then wrong = true end end
  check(not wrong, "没有被旧小窗的「几公里 T-几秒」盖掉")
  local f7 = C.flyingShots[s7.id]
  local mach = f7 and f7.v.Magnitude / 2.8 / 340 or 0
  check(cam.FieldOfView > 55.5 or mach < 0.9, string.format("马赫 %.1f：视场 %.1f°（55° 起，越快越宽）", mach, cam.FieldOfView))
  T.tap(Enum.KeyCode.L)
  s7.life = 0
  R.run(0.8)
end

print("⑥ 往地上扎：镜头不钻地；打中以后停在落点、往后上方退，再飞回来")
do
  local s8 = G.launch({ kind = "missile", pos = p0 + V3(0, -6, -30), vel = V3(0, -700, -400).Unit * 900, w = AD.W.pl10, src = { P = P, team = "atk", name = "P1" },
    ignore = { jet.model }, life = 30, age = 0, byEnt = jet.id })
  R.run(0.2)
  T.tap(Enum.KeyCode.L)
  local minClear, hitAt, endT = 1e9, nil, nil
  local holdD, holdOff = {}, {}
  for i = 1, 60 * 8 do
    R.run(1 / 60, 1 / 60)
    local cp = cam.CFrame.Position
    local gyc = C.camGroundAt and C.camGroundAt(cp.X, cp.Z, cp.Y) or G.Map.ground(cp.X, cp.Z)
    if C.mslFollowing() then minClear = math.min(minClear, cp.Y - gyc) end
    local f8 = C.flyingShots[s8.id]
    -- 弹离镜头认的地面（G.camGroundAt：地形、远处地形、地上的东西取最高）70 格以内就让服务器那一枚炸掉
    --   （模拟器里这种不制导的弹撞地判得晚，会先钻进地里几百格；这一带地上还有个高东西，按地形算的话镜头被它垫高、看不出往后退）
    if f8 and not endT and f8.p.Y - (C.camGroundAt and C.camGroundAt(f8.p.X, f8.p.Z, f8.p.Y) or G.Map.ground(f8.p.X, f8.p.Z)) < 70 then s8.life = 0 end
    if not f8 and not endT then endT = i end
    local fol = C.mslCamFollowState()
    if endT and fol and fol.last then
      holdD[#holdD + 1] = (cp - fol.last).Magnitude
      holdOff[#holdOff + 1] = fol.off and fol.off.Magnitude or 0
    end
    if endT and not C.mslFollowing() then hitAt = hitAt or i end
    if hitAt and i > hitAt + 50 then break end
  end
  check(endT ~= nil, "弹在地面上空炸了")
  check(minClear >= 2.3, string.format("跟着的时候镜头离地最少 %.1f 格（不钻地）", minClear))
  check(#holdD > 60 and #holdD < 120, string.format("打中以后在落点停了 %.2f 秒", #holdD / 60))
  -- 这一带地上有个高东西（镜头认的地面比落点高几十格）：镜头被垫高、离落点的实际距离变不了多少——量镜头架子想退到的距离（地面车那份 mslcam2 量实际距离）
  check(#holdOff > 2 and holdOff[#holdOff] > holdOff[1] * 1.5,
    string.format("停的时候镜头架子往后上方退（%.0f → %.0f 格；实际离落点 %.0f → %.0f 格）", holdOff[1] or -1, holdOff[#holdOff] or -1, holdD[1] or -1, holdD[#holdD] or -1))
  check(hitAt ~= nil and (cam.CFrame.Position - st.cf.Position).Magnitude < 150, "停够了飞回自己的飞机")
end

print("⑦ 跟着的时候烟绳照常画、只藏离弹最近的一截；不跟了恢复")
do
  local s9 = fire("pl12", p0 + V3(0, 0, -40000))   -- 霹雳-12：一般的烟（pl10 是无烟发动机）
  R.run(0.5)
  local f9 = C.flyingShots[s9.id]
  local rope = f9 and f9.far and f9.far.rope
  check(rope ~= nil and rope.on == true, "飞着拖着烟绳")
  local t0v = rope and rope.trails[1].Transparency.Keypoints[1].Value
  T.tap(Enum.KeyCode.L)
  R.run(0.6)
  rope = f9 and f9.far and f9.far.rope
  local k1 = rope and rope.trails[1].Transparency.Keypoints
  check(rope ~= nil and rope.on == true and rope.follow == true, "跟着的时候烟绳照常画（原来整条关掉）")
  check(k1 ~= nil and k1[1].Value == 1 and k1[2].Value == 1 and k1[2].Time > 0 and k1[2].Time < 0.2,
    string.format("离弹最近的一截透明（前 %.3f 的寿命）", k1 and k1[2].Time or -1))
  T.tap(Enum.KeyCode.L)
  R.run(0.2)
  rope = f9 and f9.far and f9.far.rope
  check(rope ~= nil and rope.follow == false and math.abs(rope.trails[1].Transparency.Keypoints[1].Value - (t0v or -1)) < 1e-6, "不跟了：整条恢复原样")
  s9.life = 0
  R.run(0.8)
end

print("⑧ 服务器校正一下跳过去：烟绳断开重起，不拉直线；烟团不沿着跳的那截撒")
do
  local s10 = fire("pl12", p0 + V3(0, 0, -60000))
  R.run(0.5)
  local f10 = C.flyingShots[s10.id]
  local oldR = f10 and f10.far and f10.far.rope
  local sn0 = f10 and f10.snapN
  s10.pos = s10.pos + V3(0, 0, -2500)   -- 服务器那一枚一下挪出去 2500 格（下一次校正发过来，客户端差太远就一下跳过去）
  local jumped, prevP = false, f10 and f10.p
  for _ = 1, 60 do
    R.run(1 / 60, 1 / 60)
    if f10.snapN ~= sn0 then jumped = true break end
    prevP = f10.p
  end
  check(jumped, "服务器的下一次校正到了、客户端一下跳过去（snapN 变了）")
  if jumped then
    R.run(1 / 60, 1 / 60)   -- 校正是在这一帧摆完烟绳以后才到的：下一帧摆烟绳时才换
    local newR = f10.far and f10.far.rope
    check(newR ~= nil and newR ~= oldR, "跳过去以后换了一条新的烟绳")
    check(oldR ~= nil and oldR.on == false and (oldR.h.Position - prevP).Magnitude < 40,
      string.format("旧的停在跳之前的地方关掉（离跳之前的弹 %.0f 格）", oldR and (oldR.h.Position - prevP).Magnitude or -1))
    check(newR ~= nil and (newR.h.Position - f10.p).Magnitude < 30, string.format("新的从跳到的地方起（离弹 %.0f 格）", newR and (newR.h.Position - f10.p).Magnitude or -1))
    local E = f10.sm and f10.sm.E
    check(not E or E.h.Size.Z < 200, string.format("烟团的发射段没沿着跳的那截拉长（%.0f 格）", E and E.h.Size.Z or 0))
  end
  s10.life = 0
  R.run(0.5)
end

print("⑧' 换档（霹雳-12 两段推力：2.5 秒助推完换续航）：旧烟绳多画一帧接到换档那一点，新的从那一点起")
do
  local s12 = fire("pl12", p0 + V3(0, 0, -60000))
  R.run(0.3)
  local f12 = C.flyingShots[s12.id]
  local r0 = f12 and f12.far and f12.far.rope
  local swR, swP, nextOk = nil, nil, nil
  for _ = 1, 60 * 3 do
    R.run(1 / 60, 1 / 60)
    local F = f12 and f12.far
    if not F then break end
    if swR then   -- 换了以后的下一帧：旧的关了、停在换档那一点
      nextOk = swR.on == false and (swR.h.Position - swP).Magnitude < 0.5
      break
    end
    if F.rope and F.rope ~= r0 then
      swR, swP = r0, f12.glow and f12.glow.Position or f12.p
      check(F.ropeOld == r0 and r0.on == true and (r0.h.Position - swP).Magnitude < 0.5, "换档那一帧：旧的还开着、挪到了换档那一点")
      check((F.rope.h.Position - swP).Magnitude < 0.5 and F.rope.thin == true, "新的（细一点的续航段）从同一点起")
    end
  end
  check(swR ~= nil, "2.5 秒以后换成续航段的烟绳")
  check(nextOk == true, "下一帧旧的关了、留在原地：两条接上，中间不空一截")
  s12.life = 0
  R.run(0.5)
end

print("⑨ 跟着的时候阵亡了：马上让给阵亡镜头")
do
  local s11 = fire("pl10", p0 + V3(0, 0, -40000))
  R.run(0.3)
  T.tap(Enum.KeyCode.L)
  R.run(0.6)
  check(C.mslFollowing() == true, "跟着")
  local dOn = C.deathFxOn
  C.deathFxOn = function() return true end
  R.run(1 / 60, 1 / 60)
  local fol, ret = C.mslCamFollowState()
  check(C.mslFollowing() == false and fol == nil and ret == nil, "阵亡镜头一开：马上不跟了、也不飞回去（让给它）")
  C.deathFxOn = dOn
  s11.life = 0
  R.run(0.3)
end

hold:Disconnect()
check(#R.errors == 0, "没有报错：" .. table.concat(R.errors, " | "))
T.summary()

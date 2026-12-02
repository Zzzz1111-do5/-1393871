-- 撞车、翻车、摔落（模拟器，开服：要十几分钟）：python3 tools/mock/run.py tools/mock/vehcrash.lua
--   用户「把123做掉」③（坦克互相穿过去、穿过残骸，没有撞击伤害、不会翻车、没有摔落伤害）：
--   ① 慢慢开向残骸：停在刚好碰着的地方、一直没叠进去、不报撞车（太慢）；刚出来就叠在残骸里：自己慢慢挪出来
--   ② 斜着蹭上一辆停着的敌车的侧面：顺着它滑过去（没停住、没叠进去、蹭得慢不报撞车）
--   ③ 四十多公里 / 时撞上一辆停着的敌车：客户端报一次撞车、服务器认了一次，两辆车都伤了（同吨位按质量各分一半速度变化）
--   ④ 电脑开的车前面挡着一辆残骸：绕过去，一直没叠进去、没卡住
--   ⑤ 正常的路、一般的侧坡上开：不翻
--   ⑥ 从 10 米多高摔下来：服务器认了（按这几秒到过多高验）、履带 / 传动 / 乘员伤了、没摔毁；瞎报一个很大的落地速度：按高度验，不伤
--   ⑦ 别人的车翻了（服务器写 Flip、Root 侧躺）：画面上侧躺着、车轮垂着
--   ⑧ 开到很陡的横坡上：翻了——服务器记了 Flip、Root 侧躺着；开不了、炮塔不转、打不了；画面上写着「车翻了」和怎么办
--   没有报错
local T = dofile(MOCK_DIR .. "/common.lua")
pcall(function() io.stdout:setvbuf("line") end)
local R, V3, CF = T.R, T.V3, T.CF
local check = T.check
local Enum = R.Enum
local t00 = os.clock()

local G = T.boot()
G.fortsHold = true
G.navyNoAI = true
G.aiVehOff = true
G.Config.Bots.minPerTeam = 0
G.Config.Round.prep = 4
T.runUntil(function() return G.worldReady end, 900)
if G.botsClear then G.botsClear() end
print(string.format("（开服 %.0f 秒）", os.clock() - t00))
local me = T.join("P1", 8731, true)
T.runUntil(function() return G.round and (G.round.phase == "prep" or G.round.phase == "battle") end, 60)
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
T.runUntil(function() return G.round.phase == "battle" end, 200, 1 / 10)
R.run(1)
local RS = R.services.ReplicatedStorage
local VD = R.require(RS:FindFirstChild("VehDefs"))
local VC = R.require(RS:FindFirstChild("VehCollide"))
local Map = G.Map
local KEY = "t72b3"
local def = VD.get(KEY)
local e0 = #R.errors

-- 一块平地：东西 ±80、南北 −180～+60 都平（坡 < 0.08），不在房子、干河边上
local function slopeAt(x, z)
  local h = 6
  local gx = (Map.height(x + h, z) - Map.height(x - h, z)) / (2 * h)
  local gz = (Map.height(x, z + h) - Map.height(x, z - h)) / (2 * h)
  return math.sqrt(gx * gx + gz * gz)
end
local fx, fz
for x = -2400, 2400, 53 do
  for z = -5000, 5000, 47 do
    if Map.isLand(x, z) and not Map.bldAt(x, z, 120) and (not Map.riverDist or Map.riverDist(x, z) > 260) then
      local ok = true
      for _, o in ipairs({ { 0, 0 }, { -80, 0 }, { 80, 0 }, { 0, -180 }, { -80, -180 }, { 80, -180 }, { 0, 60 }, { 80, 60 }, { -80, 60 }, { 0, -90 }, { 60, -90 }, { -60, -90 } }) do
        if slopeAt(x + o[1], z + o[2]) > 0.08 then ok = false break end
      end
      if ok then fx, fz = x, z break end
    end
  end
  if fx then break end
end
check(fx ~= nil, "找到一块平地" .. (fx and string.format("（%d, %d）", fx, fz) or ""))
if not fx then T.summary() return end

local foe = "atk"
local function newVeh(team, x, z, yaw)
  return G.newVehicle(team, KEY, G.vehBaseAt(def, x, z, V3(-math.sin(yaw), 0, -math.cos(yaw))))
end
local function wreckAt(x, z, yaw)
  local w = newVeh(foe, x, z, yaw)
  G.wtRaw = true
  G.damageEnt(w, 1e9, nil)
  G.wtRaw = false
  return w
end
-- 自己的车：出在平地上，人走过去坐进去
local e = newVeh("def", fx, fz, 0)
R.run(0.5)
me.Character:PivotTo(CF(fx + def.W / 2 + 4, Map.height(fx, fz) + 3, fz))
R.run(0.3)
T.act("enterVeh", e.id)
R.run(1.2)
local st = C.drive
check(P.vehicle == e and st ~= nil and e.wt ~= nil, "坐进了 T-72B3")
if not st then T.summary() return end
e.wtFx = nil

-- 瞬移自己的车（客户端的状态、服务器的实体一起挪）
local function place(x, z, yaw)
  local base = G.vehBaseAt(def, x, z, V3(-math.sin(yaw), 0, -math.cos(yaw)))
  st.pos = base.Position
  st.yaw, st.travel = yaw, yaw
  st.speed, st.slL, st.yr, st.accel = 0, 0, 0, 0
  st.airS, st.sus, st.gY0, st.gVy, st.dropT = nil, nil, nil, 0, nil
  st.surf, st.surfT, st.tipT, st.tipAcc = nil, 0, 0, 0
  st.root = base * CF(0, def.H / 2, 0)
  G.moveEnt(e, st.root)
  e.syncBudget = nil
end
-- 模拟器一帧要将近一秒（客户端整个跑着）：按 20 帧 / 秒跑（开车的物理照样按帧算，碰撞照样一帧一帧挡），整个测试控制在二十分钟以内
local FPS = 20
local function frames(sec) R.run(sec, 1 / FPS) end
local tPh = os.clock()
local function took(what)
  print(string.format("    （%s：%.0f 秒）", what, os.clock() - tPh))
  tPh = os.clock()
end
local function myBox() return VC.boxYaw(st.pos.X, st.pos.Y, st.pos.Z, st.yaw, def) end
local function depthTo(box, ent)
  local b = VC.box(ent.root.CFrame, ent.root.Size)
  if VC.yOver(box, b) <= VC.Y_TOL then return -99 end
  return (VC.sat(box, b))
end
local function heal(ent)
  for _, c in ipairs(ent.wt.mods) do c.hp = c.max end
  for _, c in ipairs(ent.wt.crew) do c.hp = c.max end
  G.wtPush(ent)
end
local function hurtAny(ent)
  for _, c in ipairs(ent.wt.mods) do if c.hp < c.max - 1e-6 then return true end end
  for _, c in ipairs(ent.wt.crew) do if c.hp < c.max - 1e-6 then return true end end
  return false
end
local function drive(sec, watch)
  T.key(Enum.KeyCode.W, true)
  local mx = -99
  for _ = 1, math.floor(sec * FPS + 0.5) do
    R.run(1 / FPS, 1 / FPS)
    for _, ent in ipairs(watch or {}) do mx = math.max(mx, depthTo(myBox(), ent)) end
  end
  T.key(Enum.KeyCode.W, false)
  return mx
end

print("① 慢慢开向残骸：停住、不叠进去")
local W1 = wreckAt(fx, fz - (def.L + 2.5), 0)   -- 车头离它的车尾 2.5 格
R.run(0.5)
check(W1.wreck == true and W1.model:GetAttribute("Wreck") == true, "残骸摆好了")
place(fx, fz, 0)
frames(0.5)
local ram0 = st.ramN or 0
local mx1 = drive(3.5, { W1 })
local gap1 = -depthTo(myBox(), W1)
print(string.format("    开了 3.5 秒：最深 %.3f 格，停下时离残骸 %.2f 格，车速 %.2f", mx1, gap1, st.speed))
check(mx1 <= 0.05, "一直没叠进残骸里")
check(gap1 < 0.5 and math.abs(st.speed) < 2, "顶住停在刚好碰着的地方")
check(st.vehHitT ~= nil, "碰上了（震一下、响一声）")
check((st.ramN or 0) == ram0, "慢慢碰上去不报撞车")
-- 刚出来就叠在残骸里（车头插进去 3 格）：不卡死，自己往外挪
place(fx, fz - 5.5, 0)
frames(0.1)
local d0 = depthTo(myBox(), W1)
frames(1)
local d1 = depthTo(myBox(), W1)
print(string.format("    叠 %.2f 格 → 1 秒后 %.3f", d0, d1))
check(d0 > 2 and d1 <= 0.05, "叠在残骸里：自己慢慢挪出来了")
T.key(Enum.KeyCode.S, true)
frames(1)
T.key(Enum.KeyCode.S, false)
check(depthTo(myBox(), W1) < -1, "倒车开得走（往外随便走）")
heal(e)
took("①")

print("② 斜着蹭上敌车的侧面：顺着滑过去")
local E1 = newVeh(foe, fx + 40, fz - 60, 0)
R.run(0.5)
place(fx + 22, fz - 40, math.rad(-20))   -- 车头往右偏 20°，朝 E1 的左侧
frames(0.5)
local ram1 = st.ramN or 0
local mx2 = drive(5, { E1 })
print(string.format("    5 秒后在 (%.1f, %.1f)，车速 %.1f，最深 %.3f", st.pos.X - fx, st.pos.Z - fz, st.speed, mx2))
check(mx2 <= 0.05, "一直没叠进它里面")
check(st.pos.Z - fz < -80 and st.pos.X - fx < 40, "顺着它的侧面滑过去了（开到它车头前面）")
check(math.abs(st.speed) > 5, string.format("没被它钉住（车速 %.1f）", st.speed))
check((st.ramN or 0) == ram1, "斜着蹭得慢：不报撞车")
heal(e)
heal(E1)
took("②")

print("③ 四十多公里 / 时撞上停着的敌车：两辆都伤")
local E2 = newVeh(foe, fx - 40, fz - 150, math.rad(90))   -- 横在路上
R.run(0.5)
place(fx - 40, fz - 60, 0)
frames(0.3)
local ram2, rams0, bad0 = st.ramN or 0, G.vehRams or 0, G.vehRamBad or 0
st.speed = 36
drive(3, {})
frames(1.5)
local rl = G.vehRamLast or {}
print(string.format("    客户端报了 %d 次（接近 %.1f 格 / 秒）；服务器算了 %d 次：Δv 自己 %.2f、对面 %.2f 米 / 秒", (st.ramN or 0) - ram2,
  (st.ramLast and st.ramLast.v) or -1, (G.vehRams or 0) - rams0, rl.dvA or -1, rl.dvB or -1))
check((st.ramN or 0) - ram2 == 1, "客户端报了一次撞车")
check((G.vehRams or 0) - rams0 == 1 and (G.vehRamBad or 0) == bad0, "服务器认了一次（验过位置、速度）")
check(rl.a == e.id and rl.b == E2.id and (rl.dvA or 0) > 5 and math.abs((rl.dvA or 0) - (rl.dvB or 0)) < 0.5, "同吨位：两边的速度变化一样大")
check(hurtAny(e) and hurtAny(E2), "两辆车都伤了（履带、传动、乘员）")
check(e.alive and E2.alive, "都还活着（同吨位四十多公里 / 时撞不死）")
heal(e)
took("③")

print("④ 电脑车前面挡着残骸：绕过去")
local W2 = wreckAt(fx + 60, fz - 30, 0)
local ai = G.newVehicle("def", KEY, G.vehBaseAt(def, fx + 60, fz + 40, V3(0, 0, -1)))
local home = V3(fx + 60, 0, fz - 330)
ai.ai = { state = "retreat", goal = nil, land = nil, home = home, hold = nil, tgt = nil, seekT = math.huge, aimT = 0, stuckT = 0, lastP = ai.root.CFrame.Position,
  sideT = 0, holdT = os.clock() + 1e6, crew = { name = "AI" }, v = 0, shotN = 0, lastShot = -9, scootT = 0 }
ai.model:SetAttribute("AI", true)
R.run(0.3)
local mxA, minZ = -99, math.huge
for _ = 1, 170 do
  if not ai.alive or not ai.ai then break end
  G.aiVehThink(ai, 0.1)
  R.run(0.1, 0.1)
  local b = VC.box(ai.root.CFrame, ai.root.Size)
  for _, x in ipairs({ W2, E1, E2, W1, e }) do
    local bx = VC.box(x.root.CFrame, x.root.Size)
    if VC.yOver(b, bx) > VC.Y_TOL then mxA = math.max(mxA, (VC.sat(b, bx))) end
  end
  minZ = math.min(minZ, ai.root.CFrame.Position.Z - fz)
end
print(string.format("    17 秒：最远开到 z = %.0f（残骸在 −30），最深 %.3f，倒车绕 %d 次", minZ, mxA, (ai.ai and ai.ai.unjamN) or 0))
check(mxA <= 0.1, "一直没叠进残骸和别的车里")
check(minZ < -80, "绕过残骸接着开（没卡死）")
if ai.alive then G.removeEnt(ai) end
took("④")

print("⑤ 正常的路、一般的侧坡上开：不翻")
do
  local seg = Map.SEGS and Map.SEGS[1]
  local mid, yaw
  if seg then
    mid = { (seg[1] + seg[3]) / 2, (seg[2] + seg[4]) / 2 }
    yaw = math.atan2(-(seg[3] - seg[1]), -(seg[4] - seg[2]))
  else   -- 阿哈加尔第三版整张图是沙丘、没有路：在出生点边上的沙地上顺着开
    mid, yaw = { fx, fz }, 0
  end
  place(mid[1], mid[2], yaw)
  frames(0.5)
  drive(3, {})
  check(st.flip == nil, string.format("沿%s开 3 秒：没翻（侧倾 %.1f°）", seg and "主路" or "沙地", st.tilt or -1))
  -- 一般的侧坡：横坡 20～32°（车头顺着等高线）
  local spot
  math.randomseed(5)
  for _ = 1, 4000 do
    local x, z = fx + (math.random() - 0.5) * 6000, fz + (math.random() - 0.5) * 6000
    local s = slopeAt(x, z)
    if s > 0.36 and s < 0.62 and Map.isLand(x, z) and not Map.bldAt(x, z, 30) then
      local e4 = 4
      local gx = (Map.ground(x + e4, z) - Map.ground(x - e4, z)) / (2 * e4)
      local gz = (Map.ground(x, z + e4) - Map.ground(x, z - e4)) / (2 * e4)
      local yw = math.atan2(gz, -gx)
      local tl = VC.tiltAt(Map, def, x, z, yw)
      local fx2, fz2 = -math.sin(yw), -math.cos(yw)
      local calm = true   -- 顺着等高线往前开那三秒（六十格）都是一般的坡，不会开到悬崖边上去
      for k = 1, 6 do
        if slopeAt(x + fx2 * 10 * k, z + fz2 * 10 * k) > 0.75 then calm = false break end
      end
      if calm and tl > 20 and tl < 32 then spot = { x = x, z = z, yaw = yw, t = tl } break end
    end
  end
  check(spot ~= nil, "找到一块 20～32° 的侧坡")
  if spot then
    place(spot.x, spot.z, spot.yaw)
    frames(0.5)
    drive(3, {})
    frames(0.5)
    check(st.flip == nil and e.model:GetAttribute("Flip") == nil, string.format("横在 %.0f° 的坡上开 3 秒：没翻（稳定角 %.1f°）", spot.t, VC.tipDeg(def)))
  end
end

took("⑤")
print("⑥ 摔落")
place(fx, fz + 30, 0)
frames(1)
heal(e)
local falls0 = G.vehFalls or 0
-- 服务器那边：这辆车 0.5 秒前还在 30 格高（同从坡顶开出去：sync 记过那时候 Root 的高度）
G.vehNote(e, 0, e.root.CFrame.Position.Y + 30)
st.airS = { y = st.pos.Y + 30, vy = 0, t = 0, p0 = 0, r0 = 0 }
frames(2.5)
print(string.format("    客户端：落地顺着地面法线 %.1f 米 / 秒；服务器认的 %.1f 米 / 秒", st.lastImp or -1, e.fallV or -1))
check((st.lastImp or 0) > 13, "从 30 格（10.7 米）掉下来：落地 13 米 / 秒以上")
check((G.vehFalls or 0) - falls0 == 1 and (e.fallV or 0) > 12, "服务器认了（这几秒到过那么高）")
local W = R.require(RS:FindFirstChild("WtDamage"))
local trk = math.min(W.modState(e.model, def, "trackL"), W.modState(e.model, def, "trackR"))
local crewHurt = false
for _, c in ipairs(e.wt.crew) do if c.hp < c.max then crewHurt = true end end
check(trk < 2 and crewHurt and e.alive, string.format("履带 / 悬挂伤了（状态 %d）、乘员震伤了，没摔毁", trk))
heal(e)
R.run(7.5, 0.25)   -- 过了服务器记高度的那 7 秒
local fv0 = G.vehFalls or 0
T.act("vehFall", 200)   -- 瞎报：落地 200 格 / 秒（71 米 / 秒），其实一直在平地上
frames(0.5)
check((G.vehFalls or 0) - fv0 == 1 and (e.fallV or 99) < 5 and not hurtAny(e), string.format("瞎报的落地速度按这几秒的高度算到 %.1f 米 / 秒：不伤", e.fallV or -1))

took("⑥")
print("⑦ 别人的车翻了：画面上侧躺着")
do
  local base = G.vehBaseOf(E1)
  E1.flip = 1
  E1.model:SetAttribute("Flip", 1)
  G.moveEnt(E1, VC.flipCF(base, def, 1, math.pi / 2) * CF(0, def.H / 2, 0))
  frames(1.5)
  local v = C.views and C.views[E1.model]
  check(v ~= nil and v.hullF ~= nil and math.abs(v.hullF.UpVector.Y) < 0.3, "别人的画面上车身侧躺着")
  local hang = v and v.M and v.M.wheels and #v.M.wheels > 0
  if hang then
    for _, w in ipairs(v.M.wheels) do if w.dy > -(v.M.travel or def.travel) * 0.5 then hang = false end end
  end
  check(hang == true, "车轮垂着（悬挂伸到头，不贴地）")
end

print("⑧ 开到很陡的横坡上：翻了")
local spot
math.randomseed(17)
for _ = 1, 20000 do
  local x, z = (math.random() * 2 - 1) * 7000, (math.random() * 2 - 1) * 7000
  local s = slopeAt(x, z)
  if s > 1.8 and s < 6 then
    local e4 = 4
    local gx = (Map.ground(x + e4, z) - Map.ground(x - e4, z)) / (2 * e4)
    local gz = (Map.ground(x, z + e4) - Map.ground(x, z - e4)) / (2 * e4)
    local yw = math.atan2(gz, -gx)
    local ok = true
    for k = -2, 2 do   -- 前后几格都这么陡（不是一个尖）
      local fxk, fzk = -math.sin(yw) * k * 3, -math.cos(yw) * k * 3
      if VC.tiltAt(Map, def, x + fxk, z + fzk, yw) < VC.tipDeg(def) + 6 then ok = false break end
    end
    if ok then spot = { x = x, z = z, yaw = yw } break end
  end
end
-- 阿哈加尔第三版（12-01 夜）整张图是平滑的沙丘（最陡三十来度），翻得了车的六十度横坡根本没有：没有就跳过这一项（不算不对），照旧打印出来
if spot then
  check(true, "找到一块很陡的横坡" .. string.format("（%.0f, %.0f）", spot.x, spot.z))
else
  print("  跳过：这张图上没有翻得了车的陡横坡（阿哈加尔第三版是平滑沙丘）——翻车那几条换有山的图再验")
end
if spot then
  local main = def.weapons[1]
  heal(e)
  place(spot.x, spot.z, spot.yaw)
  frames(2.5)
  check(st.flip ~= nil, string.format("翻了（量到歪 %.1f°，稳定角 %.1f°）", st.tilt or -1, VC.tipDeg(def)))
  check(e.flip ~= nil and e.model:GetAttribute("Flip") == e.flip, "服务器记了翻车（实体属性 Flip = " .. tostring(e.model:GetAttribute("Flip")) .. "）")
  check(VC.tiltDeg(e.root.CFrame) > 70, string.format("服务器那边 Root 侧躺着（歪 %.0f°）：别人看到的、炮弹打的都是侧躺的车", VC.tiltDeg(e.root.CFrame)))
  local p1 = st.pos
  T.key(Enum.KeyCode.W, true)
  T.key(Enum.KeyCode.D, true)
  frames(1.5)
  T.key(Enum.KeyCode.W, false)
  T.key(Enum.KeyCode.D, false)
  check((st.pos - p1).Magnitude < 0.05, "按 W、D 开不了")
  local ty1 = st.ty
  st.camYaw = st.camYaw + 1.5
  frames(1)
  check(math.abs((st.ty or 0) - (ty1 or 0)) < 1e-6, "炮塔不转")
  local mag0 = e.wst[main].mag + e.wst[main].reserve
  st.next = {}
  R.as("client", function() C.driveTryFire() end)
  T.remoteAs(me, "Drive", { op = "fire", w = main, dir = V3(0, 0, -1), ty = st.ty, gp = st.gp })   -- 绕过客户端直接发：服务器也不认
  frames(0.5)
  check(e.wst[main].mag + e.wst[main].reserve == mag0, "打不了（客户端不发、服务器也不认）")
  -- 「车翻了！」有两处：上方的弹出提示（只有这一句）和挂着的那一块（这一句 + 怎么办：按 F 下车 / 有机库时按住 H 回机库）——找挂着的那块
  local note = T.texts(C.T("veh.flipped"))
  local how = nil
  for _, s in ipairs(note) do
    if string.find(s, C.T("veh.flipExit"), 1, true) or string.find(s, C.T("veh.flipHangar"), 1, true) then how = s end
  end
  check(how ~= nil, "画面上写着「车翻了」和怎么办：" .. tostring(how or note[1]))
end

R.run(1)
check(#R.errors == e0, "没有报错" .. ((#R.errors > e0) and ("：" .. table.concat(R.errors, " | ", e0 + 1):sub(1, 900)) or ""))
print(string.format("（一共 %.0f 秒）", os.clock() - t00))
T.summary()

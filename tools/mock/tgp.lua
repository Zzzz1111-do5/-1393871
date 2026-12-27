-- 吊舱瞄准（模拟器）：python3 tools/mock/run.py tools/mock/tgp.lua
--   用户 12-01「看最新提交 然后把吊舱瞄准给做了」「自己查战雷数据」——照战雷的瞄准吊舱（Fly.lua podLock / st.tgp，Air.lua lase / laseOf）：
--   ① 开吊舱（P）：瞄准点定在十字对着的地面（AREA）；飞 3 秒吊舱还盯着那一点（原来只稳定方向，地面一直往后滑）
--   ② 出了吊舱：平显上标着吊舱瞄准点（小菱形 + 距离）；再开吊舱还对着它
--   ③ 十字对着车按 Y：锁车跟踪（POINT），车挪了吊舱跟着；挪鼠标回到 AREA（照新的点）
--   ④ 选着激光弹（雷石-2）：照射器是个开关（12-04 照战雷）——没开不照，按 U 打开以后每 0.1 秒报照射点，服务器记着（带车的 id）；
--      在弹道投弹点投（导引头只看正前方 ±15°，投歪了看不见光斑），截获以后修到车上
--   ⑤ 卫星制导（雷石-6）：按投的那一刻吊舱瞄准点的坐标飞，不带车
--   ⑥ 瞄准点转不过去（机翼平面往上）：GIMBAL、不照了，服务器那边照射点过期；太远：RANGE
local T = dofile(MOCK_DIR .. "/common.lua")
local R, V3, CF, Enum = T.R, T.V3, T.CF, T.Enum
local check = T.check

local G = T.boot()
G.fortsHold = true
G.aiVehOff = true   -- 靶车别让电脑开走（测试里直接挪它的判定盒）
G.Config.Bots.minPerTeam = 0
T.runUntil(function() return G.worldReady end, 120)
local me = T.join("P1", 6302, true)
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
check(P.alive, "出生了")
local Map = G.Map
local VD = R.require(R.services.ReplicatedStorage:FindFirstChild("VehDefs"))
local AD = R.require(R.services.ReplicatedStorage:FindFirstChild("AirDefs"))
local cam = R.services.Workspace.CurrentCamera

-- 找一块平地放靶车（周围开阔，从南边 2.4 公里外的天上看得见）
local spot = nil
for _, pp in ipairs(Map.POINTS) do
  local x, z = pp.x or (pp.pos and pp.pos.X), pp.z or (pp.pos and pp.pos.Z)
  if x and z then
    for k = 0, 23 do
      local a = k / 24 * math.pi * 2
      local sx, sz = x + math.cos(a) * 300, z + math.sin(a) * 300
      -- （12-01 夜并进第三版地图：据点四周摆了一圈大石头——靶车旁边、往东挪 60 格的地方、南边镜头看过来的线上都不能有石头，
      --   不然十字对着车打到的是石头）
      local rockNear = false
      if Map.rockAt then
        for _, o in ipairs({ { 0, 0 }, { 60, 0 }, { 0, 150 }, { 60, 150 }, { 0, 300 }, { 30, -150 } }) do
          if Map.rockAt(sx + o[1], sz + o[2], 110) then rockNear = true end
        end
      end
      -- 南边 7000 格、高 2200 格的飞机看得见这里（第三版的沙丘有三百米高：中间别隔着丘顶）
      local seen = true
      do
        local h0 = Map.height(sx, sz)
        for i = 1, 40 do
          local t = i / 40
          if Map.height(sx, sz + 7000 * t) > h0 + 3 + 2200 * t - 12 then seen = false end
        end
      end
      if Map.isLand(sx, sz) and Map.slope(sx, sz) < 0.15 and Map.slope(sx + 60, sz) < 0.2 and not rockNear and seen and not (Map.bldAt and Map.bldAt(sx, sz, 40)) then
        spot = { x = sx, z = sz }
        break
      end
    end
  end
  if spot then break end
end
check(spot ~= nil, "找到放靶车的平地")
if not spot then T.summary() return end
local TGT = "t72b"
local tank = G.newVehicle("def", TGT, G.vehBaseAt(VD.get(TGT), spot.x, spot.z, V3(0, 0, 1)))
check(tank ~= nil and tank.root ~= nil, "放了一辆靶车 " .. TGT)
-- 模拟器的地形按 Map.height 打射线，摆车按地面探测：差几格时车半截埋在「地」里，吊舱的线先打到车前的地——把车摆到模拟器地形上面
--   （挪车也一样：往东挪 60 格那里地高几格，车又埋半截，十字对着车打到的是车前的地，按 Y 锁不上——第 8 遍「又锁上车」就是这么没过的）
local function seat(dx, dz)   -- 直接挪判定盒（同服务器 G.moveEnt；模拟器的 Model:GetPivot 给的是原点），车底贴着地形高半格
  local rp = tank.root.CFrame.Position + V3(dx or 0, 0, dz or 0)
  local want = Map.height(rp.X, rp.Z) + 0.5 + tank.root.Size.Y / 2
  tank.root.CFrame = tank.root.CFrame + V3(dx or 0, want - rp.Y, dz or 0)
end
seat()
local tp0 = tank.root.CFrame.Position

-- 服务器投出来的弹、炸点
local launched, booms = {}, {}
local launch0, explode0 = G.launch, G.explode
G.launch = function(s)
  if s.kind == "bomb" or s.kind == "missile" then table.insert(launched, s) end
  return launch0(s)
end
G.explode = function(pos, w, src, sc)
  if w and (w.id == "lt2" or w.id == "ls6") then table.insert(booms, { p = pos, w = w.id }) end
  return explode0(pos, w, src, sc)
end

-- 歼-35：一边机翼内侧挂雷石-2（激光），另一边雷石-6（卫星）；从靶车南边离地 320 米往北飞
local d = AD.get("j35")
local load, nI = {}, 0
for i, s in ipairs(d.st) do
  if s.name == "wingI" then
    nI = nI + 1
    load[i] = (nI == 1) and "lt2" or "ls6"
  else
    load[i] = false
  end
end
-- 起点在靶车南边 7000 格：前面几项飞六七秒，自动驾驶还会加速，投弹时还在车前面两三千格（激光弹的导引头只看得见前下方，飞过头了就照不到）
local gy = math.max(Map.ground(spot.x, spot.z + 7000), 0)
-- 高度离车 2200 格（约 780 米）：七千格外往下看 17° 以上——只高 900 格时斜着看 10° 不到，车前面一点小坡就把车挡住了（吊舱照样看不见，这是对的）
local acf = R.CFrame.lookAt(V3(spot.x, math.max(gy, tp0.Y) + 2200, spot.z + 7000), V3(spot.x, math.max(gy, tp0.Y) + 2200, spot.z - 10000))
local jet = G.spawnAircraft("atk", "j35", acf, load, P)
me.Character:PivotTo(acf * CF(4, 0, 0))
T.act("enterVeh", jet.id)
R.run(0.2)
local js = C.fly
check(js ~= nil and js.pilot and js.d.id == "j35", "空中坐进歼-35（挂着雷石-2、雷石-6）")
if not js then T.summary() return end
C.flyMouseAim(true)
js.ground = false
js.spd = js.d.vMil * 0.7
js.vel = js.cf.LookVector * js.spd
js.vdir = js.cf.LookVector
js.thr, js.gearWant, js.gear = 30, 0, 0   -- 油门小一点：开着吊舱的自动驾驶会一直加速（80% 油门飞到七百格 / 秒），投弹前来不及对准车
local f0 = js.cf.LookVector
js.aimYaw, js.aimPitch = math.atan2(-f0.X, -f0.Z), 0
R.run(0.5)
local function selW(id)
  for i, w in ipairs(js.wl) do if w == id then js.wi = i return true end end
  return false
end
local function angDeg(a, b) return math.deg(math.acos(math.max(-1, math.min(1, a.Unit:Dot(b.Unit))))) end
local function lookSlew(p)   -- 同挪鼠标：吊舱转到对着这一点（按这一刻的镜头算方向）；稳定着：稳定点挪到十字打到的地方
  local dir = (p - cam.CFrame.Position).Unit
  js.eoYaw, js.eoPitch = math.atan2(-dir.X, -dir.Z), math.asin(dir.Y)
  if js.tgp then js.tgpSlew = true else C.podRelFrom(dir) end   -- 没稳定（12-06 夜照战雷）：吊舱跟着机体走，转的是相对机头的角度
end
-- 对着车：直接把瞄准点给到车上那一点（同挪鼠标挪到车上松手）。不按上一帧镜头的位置算方向——飞机一帧走十几格，
--   方向差这么一点，线就从车顶上擦过去打到车后面的地上了（测试自己的时差，游戏里鼠标一直是当下的）
local function lookAt(p)
  js.tgp = { p = p, maskT = 0 }
  js.tgpSlew = false
end

print("① 开吊舱（战雷：默认不稳定）→ 按 Y 稳定在地面上（AREA），飞过去吊舱一直盯着它")
C.flyEO(true)
R.run(0.1)
check(js.tgp == nil, "开吊舱：没自己稳定（吊舱跟着机体走）")
local gp = V3(tp0.X + 120, math.max(Map.height(tp0.X + 120, tp0.Z), 0), tp0.Z)   -- 车旁边 120 格的一块地（按模拟器地形用的 Map.height：差几格、斜着看过去会放大好几倍）
lookSlew(gp)
R.run(0.05)
T.tap(Enum.KeyCode.Y)
R.run(0.15)
local tg = js.tgp
check(tg ~= nil and tg.em == nil and (tg.p - gp).Magnitude < 60, string.format("按 Y：稳定在十字对着的地面（离那块地 %.0f 格）", tg and (tg.p - gp).Magnitude or -1))
local p1 = tg and tg.p
R.run(3)
local lk = cam.CFrame.LookVector
check(js.tgp ~= nil and p1 ~= nil and (js.tgp.p - p1).Magnitude < 1 and angDeg(lk, js.tgp.p - cam.CFrame.Position) < 1,
  string.format("飞了 3 秒：瞄准点没动、吊舱还盯着它（偏 %.2f°）", js.tgp and angDeg(lk, js.tgp.p - cam.CFrame.Position) or -1))

print("② 出了吊舱：平显上标着吊舱瞄准点；再开吊舱还对着它")
C.flyEO(false)
R.run(0.3)
local mk = me.PlayerGui:FindFirstChild("PoiBox", true)   -- 12-06 夜：吊舱稳定的点就是兴趣点，第三人称照战雷画兴趣点标记（红四角 + 距离）
-- 第三人称镜头不一定看得见那一点（在机头下面老远）：临时挪到镜头正前方查画不画，再放回去
local keepP = js.tgp and js.tgp.p
if js.tgp then js.tgp.p = cam.CFrame.Position + cam.CFrame.LookVector * 900 end
R.run(0.2)
check(mk ~= nil and mk.Visible and js.poi ~= nil, "第三人称：兴趣点标记（红四角）标着吊舱稳定的点")
if js.tgp and keepP then js.tgp.p = keepP end
R.run(0.1)
C.flyEO(true)
R.run(0.2)
check(js.tgp ~= nil and p1 ~= nil and (js.tgp.p - p1).Magnitude < 1 and angDeg(cam.CFrame.LookVector, p1 - cam.CFrame.Position) < 1.5, "再开吊舱：还对着原来的瞄准点")

print("③ 十字对着车按 Y：锁车跟踪（POINT），车挪了吊舱跟着；挪鼠标回到 AREA")
-- 对着车的上半截（模拟器的地形高度和摆车的高度差几格，对着车中心的线会先擦到车前的地）
local function tankTop() return tank.root.CFrame.Position + V3(0, tank.root.Size.Y * 0.35, 0) end
lookAt(tankTop())
R.run(0.2)
if js.aimEnt ~= tank.model then
  local tp = tank.root.CFrame.Position
  print(string.format("   （十字打在 %s，离车 %.1f 格；打中的点比车心 高 %.1f；车底离模拟器地形 %.1f 格；车 CanQuery %s）",
    tostring(js.aimEnt and js.aimEnt.Name or (js.aimHit and "地面" or "天上")), (js.aimPt - tp).Magnitude, js.aimPt.Y - tp.Y,
    tp.Y - tank.root.Size.Y / 2 - Map.height(tp.X, tp.Z), tostring(tank.root.CanQuery)))
  -- 测试自己从镜头往车顶打一条线：看是测试的几何问题还是吊舱的代码
  local rp = R.RaycastParams.new()
  rp.FilterType = R.Enum.RaycastFilterType.Exclude
  rp.FilterDescendantsInstances = { jet.model }
  local o = cam.CFrame.Position
  local res = R.services.Workspace:Raycast(o, (tankTop() - o).Unit * 30000, rp)
  print(string.format("   （测试自己打：%s，离车 %.1f 格；镜头离车 %.0f 格）", res and (res.Instance.Name .. "@" .. tostring(res.Instance.Parent and res.Instance.Parent.Name)) or "没打中",
    res and (res.Position - tp).Magnitude or -1, (o - tp).Magnitude))
end
check(js.aimEnt == tank.model, "十字对着靶车")
T.tap(Enum.KeyCode.Y)
R.run(0.1)
check(js.tgp ~= nil and js.tgp.em == tank.model, "按 Y：锁车跟踪（POINT）")
seat(60, 0)
local tmov = tank.root.CFrame.Position
R.run(0.3)
check(js.tgp ~= nil and js.tgp.em == tank.model and (js.tgp.p - tank.root.CFrame.Position).Magnitude < 2 and (js.tgp.p - tmov).Magnitude < 6,
  "车往东挪了 60 格：瞄准点跟着车走")
-- 12-06 夜照战雷：跟着车再按「瞄准具稳定」= 放开（吊舱接着跟着机体走）；十字还对着车，再按一下又锁上
T.tap(Enum.KeyCode.Y)
R.run(0.1)
check(js.tgp == nil, "再按 Y：放开（不稳定）")
lookAt(tankTop())
js.tgp = nil   -- 只把镜头对过去（lookAt 会顺手稳定在那一点：这里要的是没稳定、十字对着车）
R.run(0.05)
if js.aimEnt ~= tank.model then lookAt(tankTop()) R.run(0.05) js.tgp = nil end
T.tap(Enum.KeyCode.Y)
R.run(0.1)
check(js.tgp ~= nil and js.tgp.em == tank.model, "又锁上车（十字对着车按 Y）")
R.mouseDelta = R.Vector2.new(4, 0)   -- 手抖一下（12-03「吊舱锁定不太好对准」：小抖动不放开锁）
R.run(1 / 30)
R.mouseDelta = R.Vector2.new(0, 0)
R.run(0.1)
check(js.tgp ~= nil and js.tgp.em == tank.model, "手抖一下（4 像素）：还锁着车")
R.mouseDelta = R.Vector2.new(30, 0)   -- 真挪鼠标（走 Fly.lua 鼠标那段：挪吊舱 + 放开锁的车）
R.run(1 / 30)
R.mouseDelta = R.Vector2.new(0, 0)
R.run(0.1)
check(js.tgp ~= nil and js.tgp.em == nil, "挪一下鼠标（30 像素）：放开车，瞄准点照新的地方（AREA）")
lookAt(tankTop())
R.run(0.2)
T.tap(Enum.KeyCode.Y)
R.run(0.1)
check(js.tgp ~= nil and js.tgp.em == tank.model, "重新锁上车")
-- 跟踪门：十字落在车侧面外 4 格的地上（没打中车），按 Y 也锁上这辆车
T.tap(Enum.KeyCode.Y)
R.run(0.1)
do
  local rc = tank.root.CFrame
  local side = rc.Position + rc.RightVector * (tank.root.Size.X / 2 + 4)
  lookAt(V3(side.X, Map.height(side.X, side.Z), side.Z))
end
R.run(0.2)
local onGround = js.aimEnt == nil and js.aimHit
T.tap(Enum.KeyCode.Y)
R.run(0.1)
check(onGround and js.tgp ~= nil and js.tgp.em == tank.model, string.format("十字落在车旁 4 格的地上（打中%s）：按 Y 也锁上这辆车（跟踪门）",
  onGround and "地面" or tostring(js.aimEnt and js.aimEnt.Name or "天上")))

-- 屏幕上的跟踪框：十字落在车旁 12 格（地面跟踪门外）也锁上（画面上离十字最近、看得见的那辆）
T.tap(Enum.KeyCode.Y)
R.run(0.1)
do
  local rc = tank.root.CFrame
  local side = rc.Position + rc.RightVector * (tank.root.Size.X / 2 + 12)
  lookAt(V3(side.X, Map.height(side.X, side.Z), side.Z))
end
R.run(0.2)
T.tap(Enum.KeyCode.Y)
R.run(0.1)
check(js.tgp ~= nil and js.tgp.em == tank.model, "十字落在车旁 12 格（地面跟踪门外）：屏幕上的跟踪框也锁上这辆车")

print("④ 激光弹：打开照射器、吊舱一直照着，服务器按照射点修正")
check(selW("lt2"), "选上雷石-2")
R.run(0.4)
check(js.lasing ~= true and jet.lase == nil, "选着激光弹、照射器没开：不照（12-04 照战雷，照射器是个开关）")
-- 不自己挑目标：没锁，或者锁的就是吊舱自己跟着的那辆（Fly.lua「吊舱锁着车：空地弹、制导炸弹的锁就是它」）。
--   12-06：原来这一处碰巧有块石头挡着车（candOf 看不见）才是 nil；石头摆法一变就看得见了
check(js.lock == nil or (js.tgp ~= nil and js.lock.em == js.tgp.em), "选着激光弹不自动挑目标（锁的只能是吊舱跟着的那辆；照射器照哪是自己对准的）")
T.tap(Enum.KeyCode.Semicolon)
R.run(0.4)
check(js.laserOn == true and js.lasing == true, "按 ; 打开照射器：吊舱在照（LASE）")
local L = jet.lase
-- 时间按模拟器的钟（R.clock，同游戏里的 os.clock）：测试脚本自己的 os.clock 是真的 CPU 时间，原来拿它比，这一项一直不对
check(L ~= nil and L.tgt == tank and R.clock() - L.t < 0.35, string.format("服务器记着照射点、照的是那辆车（%s）",
  L and string.format("照射点离车 %.0f 格、%.2f 秒前", (L.p - tank.root.CFrame.Position).Magnitude, R.clock() - L.t) or "没记着"))
-- 投弹起点：前面几项飞了六七秒（六百多格 / 秒），飞机已经到车跟前了——这时候投，炸弹要往前飞六七千格才落地，导引一秒最多改 26 格 / 秒的
--   水平速度，减不下来，从车头顶上飞过去（第 7、8 遍落在车旁 1351、6463 格）。真打的时候按投弹提示在几公里外投；
--   这里把飞机放回车南边、比投弹距离再远 3.5 秒的地方（离车高 3200 格，往下看 17° 以上，车前的小坡挡不住），对着车飞过去再投
local function hd() local a, b = jet.root.CFrame.Position, tank.root.CFrame.Position return (V3(a.X, 0, a.Z) - V3(b.X, 0, b.Z)).Magnitude end
-- 对着车飞（开着吊舱是自动驾驶按 aimYaw 平飞：前面几项飞下来航迹可能偏到车旁边去，炸弹横着修不了那么远）
local function steer()
  local a, b = jet.root.CFrame.Position, tank.root.CFrame.Position
  local dd = V3(b.X - a.X, 0, b.Z - a.Z)
  if dd.Magnitude > 1 then js.aimYaw = math.atan2(-dd.X, -dd.Z) end
end
-- 投弹点按速度、高度算（同 CCRP 的意思）：照服务器炸弹的掉法（重力 + 每秒 2% 阻力）一步步算出不制导时落多远，就在那么远投。
--   12-04 起激光炸弹照战雷：导引头不扫描、只看速度方向 ±15°——原来离车 0.8 × 速度 × 落地时间就投（落点偏远六七百格），
--   光斑一直在视场外面，弹不制导、落在车后 682 格。照弹道投弹点投：投下约两秒光斑进视场、截获，再修到车上
local function relDist()
  local h = jet.root.CFrame.Position.Y - tank.root.CFrame.Position.Y
  local v = js.vel and V3(js.vel.X, 0, js.vel.Z).Magnitude or 300
  local x, y, vx, vy, dt = 0, math.max(h, 100), v, -4, 1 / 30
  while y > 0 do
    vy = vy - AD.GRAV * dt
    vx, vy = vx * (1 - 0.02 * dt), vy * (1 - 0.02 * dt)
    x, y = x + vx * dt, y + vy * dt
  end
  return x
end
do
  local tpos = tank.root.CFrame.Position
  local alt = math.min(tpos.Y + 3200, (Map.CEIL or 2600) - 150)
  local v = math.max(js.vel and js.vel.Magnitude or 600, 400)
  local t = math.sqrt(2 * (alt - tpos.Y) / 27.5)
  local back = v * t + v * 3.5
  local start = V3(tpos.X, alt, tpos.Z + back)
  js.cf = R.CFrame.lookAt(start, V3(tpos.X, alt, tpos.Z - 10000))
  js.vel = js.cf.LookVector * v
  js.vdir = js.cf.LookVector
  -- 服务器那边一起挪（同 aircam.lua）：只挪客户端的话，服务器当成瞬移、把飞机拉回原处（第 9 遍投弹时飞机还在车跟前、高度也没变）
  G.moveEnt(jet, js.cf)
  jet.vel = js.vel
  jet.syncT, jet.syncSlack = R.clock(), 160
  js.aimYaw, js.aimPitch = math.atan2(-js.cf.LookVector.X, -js.cf.LookVector.Z), 0
  R.run(0.5)
  local jp = jet.root.CFrame.Position
  print(string.format("   飞机放到车南边 %.0f 格、高 %.0f 格（速度 %.0f；服务器那边离车 %.0f 格、高 %.0f）；吊舱还锁着车 %s、照着 %s", back, alt - tpos.Y, v,
    (V3(jp.X, 0, jp.Z) - V3(tpos.X, 0, tpos.Z)).Magnitude, jp.Y - tpos.Y, tostring(js.tgp ~= nil and js.tgp.em == tank.model), tostring(js.lasing)))
end
local tSteer = 0
T.runUntil(function()
  steer()
  tSteer = tSteer + 1 / 30
  return tSteer > 3 and hd() <= relDist()
end, 30)
do
  local a, b = jet.root.CFrame.Position, tank.root.CFrame.Position
  local v = js.vel and V3(js.vel.X, 0, js.vel.Z) or V3(0, 0, -1)
  local rel = V3(b.X - a.X, 0, b.Z - a.Z)
  local side = (v.Magnitude > 1) and (rel - v.Unit * rel:Dot(v.Unit)).Magnitude or -1
  print(string.format("   投弹前：离车 %.0f 格，航迹离车横向 %.0f 格，速度 %.0f 格 / 秒", hd(), side, v.Magnitude))
end
local nL = #launched
js.missile = true
R.run(0.1)
js.missile = false
local shot = launched[nL + 1]
check(shot ~= nil and shot.w.id == "lt2" and shot.tgt == nil, "投出雷石-2（不带锁的车，按激光照射点飞）")
local b0 = #booms
if shot then
  local tpos = tank.root.CFrame.Position
  print(string.format("   投弹时：飞机离车 %.0f 格（高 %.0f）、照射点离车 %.0f 格", (V3(jet.root.CFrame.Position.X, 0, jet.root.CFrame.Position.Z) - V3(tpos.X, 0, tpos.Z)).Magnitude,
    jet.root.CFrame.Position.Y - tpos.Y, jet.lase and (jet.lase.p - tpos).Magnitude or -1))
end
local tk = 0
T.runUntil(function()
  tk = tk + 1
  if shot and tk % 20 == 0 then
    local sp = G.airLaseOf(shot)
    print(string.format("   弹 %.0f 格高、离车 %.0f 格；照射点 %s；弹的瞄准点 %s；客户端在照 %s", shot.pos.Y - tank.root.CFrame.Position.Y,
      (V3(shot.pos.X, 0, shot.pos.Z) - V3(tank.root.CFrame.Position.X, 0, tank.root.CFrame.Position.Z)).Magnitude,
      sp and string.format("离车 %.0f", (sp - tank.root.CFrame.Position).Magnitude) or "没有", shot.aimPt and "有" or "没有", tostring(js.lasing)))
  end
  return #booms > b0
end, 25)
local bm = booms[b0 + 1]
local miss = bm and (V3(bm.p.X, 0, bm.p.Z) - V3(tank.root.CFrame.Position.X, 0, tank.root.CFrame.Position.Z)).Magnitude or -1
check(bm ~= nil and miss < 25, string.format("激光弹落在车旁 %.0f 格（一直照着）", miss))

print("⑤ 卫星制导：按投的那一刻吊舱瞄准点的坐标飞")
check(selW("ls6"), "选上雷石-6")
R.run(0.2)
local nL2 = #launched
local want = js.tgp and js.tgp.p
js.missile = true
R.run(0.1)
js.missile = false
local s2 = launched[nL2 + 1]
check(s2 ~= nil and s2.w.id == "ls6" and s2.tgt == nil and s2.aimPt ~= nil and want ~= nil and (s2.aimPt - want).Magnitude < 12,
  "雷石-6 打坐标：瞄准点是投的那一刻吊舱的瞄准点、不追车")

print("⑥ 转不过去 / 太远：不照了")
check(selW("lt2"), "换回雷石-2")
R.run(0.3)
js.tgp = { p = js.cf.Position + V3(0, 3000, 0) + js.cf.LookVector * 500, maskT = 0 }   -- 机翼平面上面：机腹的吊舱看不到
R.run(0.4)
check(js.tgp ~= nil and js.tgp.mask == "gimbal", "瞄准点在机翼平面上面：GIMBAL（" .. tostring(js.tgp and js.tgp.mask) .. "）")
check(js.lasing ~= true, "转不过去：不照了")
R.run(0.4)
check(G.airLaseOf({ byEnt = jet.id }) == nil, "服务器那边照射点过期了")
local far = js.cf.Position + js.cf.LookVector * 40000
js.tgp = { p = V3(far.X, math.max(Map.ground(far.X, far.Z), 0), far.Z), maskT = 0 }
R.run(0.3)
check(js.tgp ~= nil and js.tgp.mask == "range", "瞄准点 14 公里外：RANGE（" .. tostring(js.tgp and js.tgp.mask) .. "）")
C.flyEO(false)

T.summary()

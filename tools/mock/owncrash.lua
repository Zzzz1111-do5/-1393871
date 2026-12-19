-- 自己开飞机撞地（模拟器）：python3 tools/mock/run.py tools/mock/owncrash.lua
--   12-02 测试员在 Studio 里试驾撞地：「从玩家角度看，就是飞机一下钉住，然后不见了」——画面定住一秒多、镜头钻到地底下、没看到残骸也没看到炸；
--   DeathFx 说好的「镜头先跟着自己那架往下掉的残骸看」实际没跟上
--   ① 一撞上：本机马上接着演残骸（不等服务器回 Wreck）——飞机不定住，接着往前冲、翻滚、滑
--   ② 残骸只起一次（服务器的 Wreck 属性回来不再从头起一遍），撞地那一下照坦克殉爆只炸一次
--   ③ 阵亡镜头跟着自己的残骸；镜头一直在地面以上（不钻地）
--   ④ 服务器收了实体以后残骸接着烧；3 秒左右回机库
--   ⑤ 服务器慢（Studio 里撞上以后一秒多才判死）：这一段飞机也不定住、镜头跟着残骸、不钻地，阵亡镜头接着跟（不退回人物的位置）
--   ⑥ 交战区四周看不见的墙（HoggarBuild 的 Bounds/Bound，碰撞开着）：飞机平飞穿过去，不判撞
local T = dofile(MOCK_DIR .. "/common.lua")
pcall(function() io.stdout:setvbuf("line") end)
local R, V3 = T.R, T.V3
local check = T.check

T.mapName = "city"
T.wtMode = true
T.rangeTerrain = true
local G = T.boot()
G.fortsHold = true
G.navyNoAI = true
G.aiVehOff = true
G.Config.Bots.minPerTeam = 0
T.runUntil(function() return G.worldReady end, 900)
local RM = R.require(R.services.ReplicatedStorage:FindFirstChild("MapRange"))
local me = T.join("P1", 9833, true)
T.runUntil(function() return G.round ~= nil end, 30)
local P = G.P[me]
local C = T.C
T.leaveMenu()
T.runUntil(function() return G.rangeReady == true and T.findNamed("HangarGo") ~= nil end, 600, 1 / 10)
R.run(1)
local cam = R.services.Workspace.CurrentCamera
-- 模拟器里体素地形不真写（TerrainBusy 一直挂着，客户端按射线找「看得见的地面」找不到）：当它写完了（同 Studio 开服一分多钟以后）
T.runUntil(function() return not R.workspace:GetAttribute("TerrainBusy") end, 120)
if R.workspace:GetAttribute("TerrainBusy") then R.workspace:SetAttribute("TerrainBusy", nil) end

local function hangarShown()
  local b = T.findNamed("HangarTest")
  if not b then return false end
  local o = b
  while o and o.Parent do
    if o:IsA("GuiObject") and not o.Visible then return false end
    if o:IsA("ScreenGui") then return o.Enabled ~= false end
    o = o.Parent
  end
  return true
end

-- 客户端的地面高度（同飞行、残骸用的那一份）
local function gnd(p) return C.wreckEnv and C.wreckEnv.height(p.X, p.Z) or RM.PLAIN end

-- 摆到训练场上空 dz 格、俯冲 dive° 以 sp 格 / 秒冲向地面
local function flyDive(h, dive, sp)
  T.act("testDrive", "cn_j6")
  T.runUntil(function() return P.alive and P.vehicle ~= nil and P.vehicle.air and C.fly ~= nil end, 30)
  R.run(1)
  local e, st = P.vehicle, C.fly
  if not (e and st) then return nil end
  local p0 = V3(RM.X, 0, RM.Z - 2000)
  local p = V3(p0.X, gnd(p0) + h, p0.Z)
  local dir = V3(0, -math.sin(math.rad(dive)), -math.cos(math.rad(dive)))
  st.ground = false
  st.cf = R.CFrame.lookAt(p, p + dir)
  st.vdir, st.spd, st.vel = dir, sp, dir * sp
  st.gearWant, st.gear = 0, 0
  G.moveEnt(e, st.cf)
  e.vel = st.vel
  e.syncT, e.syncSlack = os.clock(), 160
  return e, st
end

-- 数坠地爆炸（WreckFx airCrashFx）几次
local crashN = {}
local cf0 = C.airCrashFx
C.airCrashFx = function(v, p, W)
  crashN[v.id or -1] = (crashN[v.id or -1] or 0) + 1
  return cf0(v, p, W)
end
-- 数残骸起了几次（wreckStart：v.wreck 换了一份新的）
local function wreckOf(id)
  local v = C.airWreckView and C.airWreckView(id)
  return v, v and v.wreck
end

print("① 试驾俯冲撞地：一撞上残骸马上接着演，不定住")
local e, st = flyDive(160, 35, 230)
check(e ~= nil, "坐进了试驾的歼-6，离地 160 格、35° 俯冲、230 格 / 秒")
if e then
  local id = e.id
  -- 一帧一帧走到撞上
  local t0 = R.clock()
  local nf = 0
  while not st.crashed and R.clock() - t0 < 6 do
    R.run(1 / 60)
    nf = nf + 1
    if nf % 6 == 0 and TEST_ARGS:match("dbg") then
      local q = st.cf.Position
      print(string.format("  t=%.2f y=%.0f g=%.0f spd=%.0f crashed=%s alive=%s eAlive=%s wreck=%s pilot=%s", R.clock() - t0, q.Y, gnd(q), st.spd or -1,
        tostring(st.crashed), tostring(P.alive), tostring(e.alive), tostring(e.model and e.model:GetAttribute("Wreck")), tostring(st.pilot)))
    end
  end
  check(st.crashed == true, "撞上了（" .. tostring(st.crashWhy) .. "：" .. tostring(st.crashInfo) .. "）")
  local v, W = wreckOf(id)
  check(W ~= nil, "撞上的同一帧本机就起了残骸（不等服务器回 Wreck）")
  local W1 = W
  -- 定住没有：撞上以后 0.3 秒里残骸在动（原来定在服务器最后收到的位置上一秒多）
  local p1 = v and v.cf.Position
  local moved, maxStep, jumpBack = 0, 0, false
  local last = p1
  for _ = 1, 18 do
    R.run(1 / 60)
    local w = C.airWreckView and C.airWreckView(id)
    if w and last then
      local s = (w.cf.Position - last).Magnitude
      maxStep = math.max(maxStep, s)
      moved = moved + s
      last = w.cf.Position
    end
  end
  check(moved > 8, string.format("撞上以后 0.3 秒里残骸接着动了 %.0f 格（不定住）", moved))
  check(maxStep < 30, string.format("没有一下跳回去（一帧最多挪 %.1f 格）", maxStep))
  R.run(0.6)
  local _, W2 = wreckOf(id)
  check(W2 ~= nil and W2 == W1, "服务器的 Wreck 回来以后还是同一份残骸（没从头再起一次）")
  -- ③ 镜头
  local DS = C.deathFxState and C.deathFxState()
  check(DS and DS.on and DS.air ~= nil and DS.air.id == id, "阵亡镜头在跟自己这一架（S.air）")
  local under, maxD, frames = 0, 0, 0
  for _ = 1, 14 do
    R.run(0.1)
    local w = C.airWreckView and C.airWreckView(id)
    local cp = cam.CFrame.Position
    if DS and DS.on then
      frames = frames + 1
      if cp.Y < gnd(cp) + 1 then under = under + 1 end
      if w then maxD = math.max(maxD, (cp - w.cf.Position).Magnitude) end
    end
  end
  check(frames > 0 and under == 0, string.format("镜头一直在地面以上（%d / %d 帧钻地）", under, frames))
  check(maxD > 0 and maxD < 160, string.format("镜头跟着残骸（最远 %.0f 格）", maxD))
  check((crashN[id] or 0) == 1, "撞地那一下照坦克殉爆炸了一次（" .. tostring(crashN[id] or 0) .. "）")
  -- ④ 实体收了以后残骸接着烧、回机库
  T.runUntil(function() return hangarShown() end, 8, 1 / 10)
  check(hangarShown(), "回机库了")
  R.run(4)
  local w = C.airWreckView and C.airWreckView(id)
  check(w ~= nil and w.wreck ~= nil, "服务器收了实体以后残骸还在地上烧")
  check((crashN[id] or 0) == 1, "前后只炸了一次（" .. tostring(crashN[id] or 0) .. "）")
end

print("⑤ 服务器慢（撞上以后 1.5 秒才判死，同 Studio 里看到的）：不定住、镜头跟残骸、不钻地")
do
  -- 服务器那边收到「撞了」晚 1.5 秒才处理
  local di0 = G.driveInput
  G.driveInput = function(P2, d)
    if type(d) == "table" and d.op == "crash" then
      R.task.delay(1.5, function() di0(P2, d) end)
      return
    end
    return di0(P2, d)
  end
  R.run(1)
  local e2, st2 = flyDive(160, 40, 300)
  check(e2 ~= nil, "又坐进一架，40° 俯冲、300 格 / 秒")
  if e2 then
    local id = e2.id
    local t0 = R.clock()
    while not st2.crashed and R.clock() - t0 < 6 do R.run(1 / 60) end
    check(st2.crashed == true, "撞上了（" .. tostring(st2.crashWhy) .. "）")
    local _, W = wreckOf(id)
    check(W ~= nil, "本机马上起了残骸")
    -- 服务器还没判（1.5 秒）：这段时间飞机在动、镜头跟着残骸、平显收了、镜头不钻地
    local last, moved, under, far, frames = nil, 0, 0, 0, 0
    local tC = R.clock()
    while R.clock() - tC < 1.3 do
      R.run(1 / 30)
      local w = C.airWreckView and C.airWreckView(id)
      local cp = cam.CFrame.Position
      frames = frames + 1
      if w then
        if last then moved = moved + (w.cf.Position - last).Magnitude end
        last = w.cf.Position
        far = math.max(far, (cp - w.cf.Position).Magnitude)
      end
      if cp.Y < gnd(cp) + 1 then under = under + 1 end
    end
    check(e2.alive, "服务器这时候还没判死（模拟晚到）")
    check(moved > 15, string.format("这 1.3 秒里残骸接着动了 %.0f 格（原来定住一秒多）", moved))
    check(far > 0 and far < 160, string.format("镜头跟着残骸（最远 %.0f 格）", far))
    check(under == 0, string.format("镜头一直在地面以上（%d / %d 帧钻地）", under, frames))
    local hud = me.PlayerGui:FindFirstChild("AirHud")
    local fly = me.PlayerGui:FindFirstChild("Fly")
    check((hud == nil or not hud.Enabled) and (fly == nil or not fly.Enabled), "平显收起来了（原来定在撞上那一刻）")
    check((crashN[id] or 0) == 1, "撞地那一下炸了（" .. tostring(crashN[id] or 0) .. "）")
    -- 服务器判死以后：阵亡镜头接着跟这一架（不退回人物的位置）
    T.runUntil(function() return not e2.alive end, 3, 1 / 30)
    R.run(0.3)
    local DS = C.deathFxState and C.deathFxState()
    if TEST_ARGS:match("dbg") then
      local fl = C.flyLast or {}
      print(string.format("   [dbg] DS.on=%s air=%s n=%s menu=%s alive=%s fl.id=%s crashT=%.2f t=%.2f now=%.2f", tostring(DS and DS.on), tostring(DS and DS.air and DS.air.id),
        tostring(DS and DS.n), tostring(C.menuShown and C.menuShown()), tostring(P.alive), tostring(fl.id), (fl.crashT or -1), (fl.t or -1), os.clock()))
    end
    check(DS and DS.on and DS.air ~= nil and DS.air.id == id, "服务器判死以后阵亡镜头接着跟这一架")
    local under2, frames2 = 0, 0
    for _ = 1, 12 do
      R.run(0.1)
      local cp = cam.CFrame.Position
      if DS and DS.on then
        frames2 = frames2 + 1
        if cp.Y < gnd(cp) + 1 then under2 = under2 + 1 end
      end
    end
    check(frames2 > 0 and under2 == 0, string.format("阵亡镜头也不钻地（%d / %d 帧）", under2, frames2))
    check((crashN[id] or 0) == 1, "前后只炸了一次（" .. tostring(crashN[id] or 0) .. "）")
    T.runUntil(function() return hangarShown() end, 8, 1 / 10)
    check(hangarShown(), "回机库了")
  end
  G.driveInput = di0
end

print("⑥ 交战区四周看不见的墙（Bounds/Bound，碰撞开着）：平飞穿过去，不判撞")
do
  R.run(1)
  local e3, st3 = flyDive(400, 0, 260)
  check(e3 ~= nil, "坐进一架，离地 400 格平飞、260 格 / 秒")
  if e3 then
    local map = R.workspace:FindFirstChild("Map")
    local bf = R.Instance.new("Folder")
    bf.Name = "Bounds"
    bf.Parent = map
    local p = st3.cf.Position + st3.cf.LookVector * 600
    local wall = R.Instance.new("Part")
    wall.Name = "Bound"
    wall.Size = V3(2000, 3000, 4)
    wall.CFrame = R.CFrame.lookAt(p, p + st3.cf.LookVector)
    wall.Anchored, wall.Transparency = true, 1
    wall.CanCollide, wall.CanQuery, wall.CanTouch = true, false, false   -- 同 HoggarBuild：CanQuery 关了也没用（碰撞开着）
    wall.Parent = bf
    -- 墙后面 300 格再立一栋楼：照样要撞
    local t0 = R.clock()
    local z0 = st3.cf.Position
    while R.clock() - t0 < 4 and not st3.crashed do R.run(1 / 60) end
    local went = (st3.cf.Position - z0).Magnitude
    check(not st3.crashed, "穿墙没判撞（" .. tostring(st3.crashInfo) .. "）")
    check(went > 700, string.format("飞过了墙（飞出 %.0f 格）", went))
    if not st3.crashed then
      local q = st3.cf.Position + st3.cf.LookVector * 260
      local bld = R.Instance.new("Part")
      bld.Name = "TestTower"
      bld.Size = V3(300, 3000, 60)
      bld.CFrame = R.CFrame.lookAt(q, q + st3.cf.LookVector)
      bld.Anchored = true
      bld.Parent = map
      local wall2 = wall:Clone()
      wall2.CFrame = R.CFrame.lookAt(q - st3.cf.LookVector * 120, q)
      wall2.Parent = bf
      local t1 = R.clock()
      while R.clock() - t1 < 3 and not st3.crashed do R.run(1 / 60) end
      check(st3.crashed == true and tostring(st3.crashInfo):find("TestTower") ~= nil, "墙后面的楼照样撞（" .. tostring(st3.crashInfo) .. "）")
      bld:Destroy()
    end
    bf:Destroy()
  end
end
check(#R.errors == 0, "没有报错：" .. table.concat(R.errors, " | "))
T.summary()

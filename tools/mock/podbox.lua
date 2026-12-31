-- 吊舱的绿色目标框（模拟器）：python3 tools/mock/run.py tools/mock/podbox.lua [shot=<目录>]
--   用户 12-14「吊舱最好对于准心在目标周围好像有那种会动的绿色四角框」（Fly.lua podMarks / G.podMarks）：
--   ① 开吊舱、十字对着离靶车 1500 格的地：没有框
--   ② 十字挪到车旁边：车上套一个绿色四角框（8 道线），框心对着车；刚套上大、半秒后收到车的大小（往里收）
--   ③ 平时在呼吸：一秒里框的大小来回变
--   ④ 车往东挪 60 格：框跟着车走
--   ⑤ 车改成友军：不套；改回来又套上
--   ⑥ 车前面立一堵墙（吊舱看不见它）：不套；墙拆了又套上
--   ⑦ 按 Y 锁车（POINT）：还是这一个框、标着锁着、收紧（比没锁时小）、不再呼吸；原来锁车时那四个小 L 角不画
--   ⑧ 关吊舱：框跟着整个吊舱画面收起
--   shot=：拍 ② 和 ⑦ 两张界面 JSON（tools/mock/hud_render.py 画图）
local T = dofile(MOCK_DIR .. "/common.lua")
local R, V3, CF, Enum = T.R, T.V3, T.CF, T.Enum
local check = T.check
local shotDir = TEST_ARGS:match("shot=(%S+)")
local dump = shotDir and dofile(MOCK_DIR .. "/uidump.lua") or nil

local G = T.boot()
G.fortsHold = true
G.aiVehOff = true   -- 靶车别让电脑开走
G.Config.Bots.minPerTeam = 0
T.runUntil(function() return G.worldReady end, 120)
local me = T.join("P1", 6402, true)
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
local cam = R.services.Workspace.CurrentCamera

-- 找一块平地放靶车：南边 3000 格、高 700 格的直升机看得见（同 tgp.lua 的挑法，距离近一些）
local SOUTH, UP = 3000, 700
local spot = nil
for _, pp in ipairs(Map.POINTS) do
  local x, z = pp.x or (pp.pos and pp.pos.X), pp.z or (pp.pos and pp.pos.Z)
  if x and z then
    for k = 0, 23 do
      local a = k / 24 * math.pi * 2
      local sx, sz = x + math.cos(a) * 300, z + math.sin(a) * 300
      local rockNear = false
      if Map.rockAt then
        for _, o in ipairs({ { 0, 0 }, { 60, 0 }, { 0, 150 }, { 60, 150 }, { 0, 300 }, { 30, -150 } }) do
          if Map.rockAt(sx + o[1], sz + o[2], 110) then rockNear = true end
        end
      end
      local seen = true
      do
        local h0 = Map.height(sx, sz)
        for i = 1, 40 do
          local t = i / 40
          if Map.height(sx, sz + SOUTH * t) > h0 + 3 + UP * t - 12 then seen = false end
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
check(tank ~= nil and tank.root ~= nil, "放了一辆敌方靶车 " .. TGT)
if not (tank and tank.root) then T.summary() return end
local function seat(dx, dz)   -- 直接挪判定盒（同 tgp.lua），车底贴着模拟器地形高半格
  local rp = tank.root.CFrame.Position + V3(dx or 0, 0, dz or 0)
  local want = Map.height(rp.X, rp.Z) + 0.5 + tank.root.Size.Y / 2
  tank.root.CFrame = tank.root.CFrame + V3(dx or 0, want - rp.Y, dz or 0)
end
seat()
local tp0 = tank.root.CFrame.Position

-- 武装直升机悬停在车的南边，机头朝北
local gy = math.max(Map.ground(spot.x, spot.z + SOUTH), 0)
local hp = V3(spot.x, math.max(gy, tp0.Y) + UP, spot.z + SOUTH)
local hcf = R.CFrame.lookAt(hp, hp + V3(0, 0, -1))
local heli = G.spawnAircraft("atk", "ah64e", hcf, nil, P)
me.Character:PivotTo(hcf * CF(4, 0, 0))
T.act("enterVeh", heli.id)
R.run(0.3)
local js = C.fly
check(js ~= nil and js.pilot, "坐进直升机")
if not js then T.summary() return end
local function hover()
  js.ground, js.rpm, js.hover, js.hv, js.vel = false, 100, true, V3(0, 0, 0), V3(0, 0, 0)
end
hover()
R.run(1)
C.flyEO(true)
R.run(0.2)
js.zoom, js.zoomS = 4, 4
hover()

local function lookAt(p)   -- 同 tgp.lua：瞄准点直接给到这一点（稳定在那里，镜头对着它）
  js.tgp = { p = p, maskT = 0 }
  js.tgpSlew = false
end
local function gnd(x, z) return V3(x, math.max(Map.height(x, z), 0), z) end
local function marks() return C.podMarks and C.podMarks() or {} end
local function first() return marks()[1] end
local function lit(name)   -- 这一帧画出来的（自己和上面每一层都显示着）
  local n, col = 0, nil
  for _, d in ipairs(me.PlayerGui:GetDescendants()) do
    if d.Name == name and d.Visible then
      local ok, p = true, d.Parent
      while p and p ~= me.PlayerGui do
        if (p:IsA("GuiObject") and p.Visible == false) or (p:IsA("ScreenGui") and p.Enabled == false) then ok = false break end
        p = p.Parent
      end
      if ok then
        n = n + 1
        col = d.BackgroundColor3
      end
    end
  end
  return n, col
end
local function screenOf(p)
  local sp = cam:WorldToViewportPoint(p)
  return sp.X, sp.Y
end
local function shot(name)
  if dump then dump(T, me, shotDir .. "/" .. name .. ".json", true) end
end

print("① 十字对着离车 1500 格的地：没有框")
lookAt(gnd(tp0.X + 1500, tp0.Z))
R.run(0.6)
hover()
check(#marks() == 0 and lit("PodMark") == 0, "离车远：没套框（" .. #marks() .. "）")

print("② 十字挪到车旁边：套上绿色四角框，从大往里收")
lookAt(gnd(tp0.X + 25, tp0.Z))
local h0 = nil
for _ = 1, 40 do
  R.run(1 / 60)
  if first() then h0 = first().half break end
end
local m1 = first()
check(m1 ~= nil and m1.em == tank.model and m1.lock == false, "车上套了框（没锁）")
R.run(0.6)
hover()
local m2 = first()
local n, col = lit("PodMark")
check(n == 8 and col ~= nil and col.G > 0.9 and col.R < 0.2 and col.B < 0.2, string.format("框是 8 道绿线（%d 道）", n))
check(h0 ~= nil and m2 ~= nil and h0 > m2.half * 1.5, string.format("刚套上大、半秒后往里收（%.1f → %.1f 像素）", h0 or -1, m2 and m2.half or -1))
if m2 then
  local sx, sy = screenOf(tank.root.CFrame.Position)
  local off = math.sqrt((m2.x - sx) ^ 2 + (m2.y - sy) ^ 2)
  check(off < math.max(4, m2.half * 0.5), string.format("框心对着车（差 %.1f 像素，半边 %.1f）", off, m2.half))
end
shot("podbox_1_free")

print("③ 平时在呼吸")
local lo, hi, sum, cnt = 1e9, 0, 0, 0
for _ = 1, 30 do
  R.run(1 / 30)
  local m = first()
  if m then
    lo, hi = math.min(lo, m.half), math.max(hi, m.half)
    sum, cnt = sum + m.half, cnt + 1
  end
end
local freeHalf = cnt > 0 and sum / cnt or 0
check(cnt == 30 and hi > lo * 1.08, string.format("一秒里框的大小来回变（%.1f ～ %.1f）", lo, hi))

print("④ 车往东挪 60 格：框跟着走")
seat(60, 0)
R.run(0.4)
hover()
local m3 = first()
if m3 then
  local sx, sy = screenOf(tank.root.CFrame.Position)
  local off = math.sqrt((m3.x - sx) ^ 2 + (m3.y - sy) ^ 2)
  local sx0 = m2 and m2.x or sx
  check(m3.em == tank.model and off < math.max(4, m3.half * 0.5) and math.abs(m3.x - sx0) > 2,
    string.format("框跟着车挪了 %.1f 像素、还对着车（差 %.1f）", m3.x - sx0, off))
else
  check(false, "车挪了以后框还在")
end

print("⑤ 车改成友军：不套；改回来又套上")
tank.model:SetAttribute("Team", "atk")
R.run(0.5)
check(#marks() == 0, "友军的车：不套框")
tank.model:SetAttribute("Team", "def")
R.run(0.5)
check(first() ~= nil and first().em == tank.model, "改回敌方：又套上")

print("⑥ 车前面立一堵墙：看不见的不套")
local tp = tank.root.CFrame.Position
local cp = cam.CFrame.Position
local wp = tp + (cp - tp).Unit * 120
local wall = R.Instance.new("Part")
wall.Name = "TestWall"
wall.Anchored, wall.CanCollide, wall.CanQuery = true, true, true
wall.Size = V3(160, 160, 4)
wall.CFrame = R.CFrame.lookAt(wp, cp)
wall.Parent = R.services.Workspace
R.run(1.0)
hover()
check(#marks() == 0, "墙挡着：不套框（" .. #marks() .. "）")
wall:Destroy()
R.run(1.0)
hover()
check(first() ~= nil and first().em == tank.model, "墙拆了：又套上")

print("⑦ 按 Y 锁车：框收紧、不呼吸，原来的小 L 角不画")
local function tankTop() return tank.root.CFrame.Position + V3(0, tank.root.Size.Y * 0.35, 0) end
lookAt(tankTop())
R.run(0.2)
if js.aimEnt ~= tank.model then lookAt(tankTop()) R.run(0.1) end
T.tap(Enum.KeyCode.Y)
R.run(0.4)
hover()
check(js.tgp ~= nil and js.tgp.em == tank.model, "按 Y：锁车跟踪（POINT）")
local lo2, hi2, sum2, cnt2, allLock = 1e9, 0, 0, 0, true
for _ = 1, 30 do
  R.run(1 / 30)
  local m = first()
  if m and m.em == tank.model then
    lo2, hi2 = math.min(lo2, m.half), math.max(hi2, m.half)
    sum2, cnt2 = sum2 + m.half, cnt2 + 1
    if not m.lock then allLock = false end
  end
end
local lockHalf = cnt2 > 0 and sum2 / cnt2 or 0
check(cnt2 == 30 and allLock, "锁着的车：还是这一个框、标着锁着")
check(lockHalf > 0 and lockHalf < freeHalf * 0.92, string.format("锁上收紧（%.1f → %.1f 像素）", freeHalf, lockHalf))
check(cnt2 == 30 and hi2 < lo2 * 1.03, string.format("锁着不呼吸（%.2f ～ %.2f）", lo2, hi2))
check(lit("PodGate") == 0 and lit("PodMark") == 8, "原来锁车的四个小 L 角不画（就是这个框）")
shot("podbox_2_lock")

print("⑧ 关吊舱：框跟着收起")
C.flyEO(false)
R.run(0.3)
check(lit("PodMark") == 0, "关了吊舱：画面上没有框")
check(#R.errors == 0, "没有报错：" .. table.concat(R.errors, " | "):sub(1, 800))
T.summary()

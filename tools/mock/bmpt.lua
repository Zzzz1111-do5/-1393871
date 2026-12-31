-- BMPT「终结者」坦克支援战车（模拟器）：python3 tools/mock/run.py tools/mock/bmpt.lua
--   用户 11-29「做完这些再做个bmpt」，又指定了模型「bmpt用这个」（rran81 为 WARNO 模组做的，T-90 底盘的原版终结者）：
--   ① 数据齐：VehDefs、模型元数据（ImportedMeta bmpt）、科技树（俄系「步兵战车」一列、六级、接在 BMP-2M 后面）、名字、装甲、
--      武器名（双联 30 毫米、攻击-T）、弹药栏的图、科技树的写实车图、驾驶界面的剪影
--   ② 布局：五人车组（驾驶员、左右两名榴弹手、模块下面的炮长和车长）、30 毫米弹在炮塔篮里
--   ③ 试驾：坐进去；两门 30 毫米炮一秒打出十几发（两门一起打，约 1100 发 / 分）；换攻击-T 打出一枚导弹；模块能抬到 40° 以上
--   ④ 被打穿几发能打掉（同 pen10：随机方向一发发打穿）：八辆平均 6 发以内、十发还活着的最多一辆
--   没有报错
local T = dofile(MOCK_DIR .. "/common.lua")
pcall(function() io.stdout:setvbuf("line") end)
local R, V3, CF = T.R, T.V3, T.CF
local check = T.check

T.wtMode = true
local G = T.boot()
G.fortsHold = true
G.navyNoAI = true
G.aiVehOff = true
G.Config.Bots.minPerTeam = 0
T.runUntil(function() return G.worldReady end, 900)
if G.botsClear then G.botsClear() end   -- 电脑步兵（Bots.lua）12-01 删了
local me = T.join("P1", 8431, true)
T.runUntil(function() return G.round ~= nil end, 30)
local P = G.P[me]
local C = T.C
T.leaveMenu()
T.runUntil(function() return G.round.phase == "battle" end, 200, 1 / 10)
R.run(1)
local RS = R.services.ReplicatedStorage
local VD = R.require(RS:FindFirstChild("VehDefs"))
local IM = R.require(RS:FindFirstChild("ImportedMeta"))
local TT = R.require(RS:FindFirstChild("TechTree"))
local W = R.require(RS:FindFirstChild("WtDamage"))
local VP = R.require(RS:FindFirstChild("VehPics"))
local HI = R.require(RS:FindFirstChild("HudIcons"))
local AP = R.require(RS:FindFirstChild("AmmoPics"))

print("① 数据齐")
local d = VD.get("bmpt")
local it = TT.get("ru_bmpt")
local mk = IM.alias and IM.alias.bmpt
check(d ~= nil and it ~= nil and it.veh == "bmpt", "VehDefs、科技树都有")
check(it and it.rank == TT.WW + 7 and it.col == 4 and it.prev == "ru_bmp2m", string.format("科技树：%s 级、第 %s 列、前置 %s", tostring(it and it.rank), tostring(it and it.col), tostring(it and it.prev)))
check(mk == "bmpt" and IM.m and IM.m.bmpt ~= nil and IM.m.bmpt.tur ~= nil and IM.m.bmpt.gun ~= nil, "模型元数据（炮塔转轴、炮耳轴）")
check(W.PROF.bmpt ~= nil and W.PROF.bmpt.lay == "bmpt", "装甲表、布局")
check(C.T("veh.bmpt") ~= "veh.bmpt", "有名字：" .. C.T("veh.bmpt"))
check(VP.veh and VP.veh.bmpt ~= nil and VP.pics[VP.veh.bmpt] ~= nil, "科技树的写实车图")
check(HI.veh_bmpt ~= nil, "驾驶界面的剪影")
for _, w in ipairs(d and d.weapons or {}) do
  if w ~= "coax" then
    check(VD.W[w] ~= nil and C.T("vw." .. w) ~= "vw." .. w, string.format("武器 %s：%s", w, C.T("vw." .. w)))
    check(AP.w and AP.w[w] ~= nil and AP.pics[AP.w[w]] ~= nil, string.format("%s：弹药栏有图（%s）", w, tostring(AP.w and AP.w[w])))
    local a = W.ammoOf(VD.W[w])
    if VD.W[w].kind == "gun" or VD.W[w].agl then   -- 同轴机枪、AG-30M 榴弹发射器：穿深本来就小，有伤害表就行
      check(a ~= nil and a.p0 > 0, string.format("%s：伤害表有（穿深 %d 毫米）", w, a and a.p0 or 0))
    else
      check(a ~= nil and a ~= W.KIND.gun and a.p0 >= 60, string.format("%s：穿深 %d 毫米", w, a and a.p0 or 0))
    end
  end
end

print("② 布局：五人车组、30 毫米弹在无人模块里")
local lay = W.layout(d)
local roles, ammo = {}, nil
for _, x in ipairs(lay.list) do
  if x.kind == "crew" then roles[#roles + 1] = x.role end
  if x.k == "ammo" then ammo = x end
end
table.sort(roles)
print("   乘员：" .. table.concat(roles, "、"))
check(#roles == 5 and lay.nCrew == 5, "五人车组（" .. #roles .. "）")
check(ammo ~= nil and ammo.tur and ammo.blow, "30 毫米弹在无人模块里、跟乘员舱隔开（炸了往外泄）")
for _, r in ipairs(roles) do check(C.T("wt.r." .. r) ~= "wt.r." .. r, "乘员名：" .. r .. " → " .. C.T("wt.r." .. r)) end

print("③ 试驾：两门 30 毫米炮、攻击-T、模块俯仰")
local shots = {}
local launch0 = G.launch
G.launch = function(s)
  table.insert(shots, s)
  return launch0(s)
end
T.act("testDrive", "ru_bmpt")
T.runUntil(function() return P.alive and P.vehicle ~= nil end, 20)
R.run(1.5)
T.runUntil(function() return C.drive ~= nil end, 8)
local e = P.vehicle
local st = C.drive
check(e ~= nil and e.def and e.def.id == "bmpt" and st ~= nil, "试驾坐进了 BMPT")
if e and st then
  shots = {}
  for _ = 1, 30 do
    R.as("client", function() C.driveTryFire() end)
    R.run(1 / 30)
  end
  R.run(0.3)
  local n30 = 0
  for _, s in ipairs(shots) do if s.w == VD.W.ac30x2 or (s.w and s.w.cal == 0.2 and s.kind == "shell") then n30 = n30 + 1 end end
  print(string.format("   一秒打出 %d 发 30 毫米", n30))
  check(n30 >= 12, "两门 30 毫米炮一起打（一秒 " .. n30 .. " 发）")
  R.as("client", function() C.driveWeapon(2) end)
  R.run(0.5)
  shots = {}
  for _ = 1, 6 do
    R.as("client", function() C.driveTryFire() end)
    R.run(1 / 30)
  end
  R.run(0.5)
  local nm = 0
  for _, s in ipairs(shots) do if s.kind == "atgm" or (s.w and s.w.kind == "atgm") then nm = nm + 1 end end
  check(nm >= 1, "换攻击-T 打出了导弹（" .. nm .. " 枚）")
  -- 模块俯仰：镜头往上抬 50°，等模块跟上
  st.camPitch = math.rad(50)
  R.run(3)
  local gp = st.gp or 0   -- st.gp 是度
  print(string.format("   模块俯仰 %.0f°（上限 %d°）", gp, d.turret.elev[2]))
  check(gp >= 40, string.format("模块能抬到 40° 以上（%.0f°）", gp))
end
T.remoteAs(me, "Drive", { op = "exit", hangar = true })
R.run(2)

print("④ 被打穿几发能打掉")
W.AMMO.test_big = { p0 = 2000, fall = 0, t = "ke", spall = 16, n = 16, core = 3.2 }
local Map = G.Map
local tp = Map.POINTS and Map.POINTS[1] or { x = 0, z = 0 }
local bx, bz = tp.x + 80, tp.z + 80
local seed = 4242
local function rng()
  seed = (seed * 1103515245 + 12345) % 2147483648
  return seed / 2147483648
end
local function shotFor(rd)
  local hH = rd.hullH or rd.H * 0.55
  local tur = rng() < 0.5 and rd.turret
  local front = rng() < 0.6
  local az = front and math.rad((rng() * 2 - 1) * 50) or (math.rad(90) * ((rng() < 0.5) and 1 or -1) + math.rad((rng() * 2 - 1) * 25))
  local dirL = V3(math.sin(az), -0.03, math.cos(az))
  local aim
  if tur then
    local tpv, ts = rd.turret.pivot, rd.turret.size
    aim = V3(tpv.X + (rng() - 0.5) * ts.X * 0.6, tpv.Y + ts.Y * (0.25 + rng() * 0.4), tpv.Z + (rng() - 0.5) * ts.Z * 0.5)
  else
    aim = V3((rng() - 0.5) * rd.W * 0.6, (rd.clear or 1.2) + (hH - (rd.clear or 1.2)) * (0.35 + rng() * 0.5), (rng() - 0.5) * rd.L * 0.6)
  end
  local lo = V3(-rd.W / 2, 0, -rd.L / 2)
  local hi = V3(rd.W / 2, (tur and (rd.turret.pivot.Y + rd.turret.size.Y)) or hH, rd.L / 2)
  local p = aim
  for _ = 1, 400 do
    local q = p - dirL * 0.25
    if q.X < lo.X or q.X > hi.X or q.Y < lo.Y or q.Y > hi.Y or q.Z < lo.Z or q.Z > hi.Z then break end
    p = q
  end
  return p, dirL
end
local sum, tail, cnt = 0, 0, 0
local whys = {}
for _ = 1, 8 do
  local ve = G.newVehicle("atk", "bmpt", G.vehBaseAt(d, bx, bz, V3(0, 0, -1)))
  R.run(0.05)
  if ve and ve.wt then
    local n = 0
    while ve.alive and n < 15 do
      n = n + 1
      local base = ve.root.CFrame * CF(0, -d.H / 2, 0)
      local pL, dirL = shotFor(d)
      local pos, dir = base:PointToWorldSpace(pL), base:VectorToWorldSpace(dirL)
      local s = { w = { ammo = "test_big", kind = "shell" }, vel = dir * 1500, p0 = pos - dir * 1000, kind = "shell", src = { P = P, name = "P1" } }
      G.wtShellHit(ve, s, { Position = pos, Normal = -dir, Instance = ve.root })
    end
    cnt = cnt + 1
    sum = sum + n
    if ve.alive or n >= 10 then tail = tail + 1 end
    local k = ve.alive and "活着" or tostring(ve.wtWhy)
    whys[k] = (whys[k] or 0) + 1
    if ve.alive then G.removeEnt(ve) end
    R.run(0.05)
  end
end
local wl = {}
for k, v in pairs(whys) do wl[#wl + 1] = k .. " " .. v end
table.sort(wl)
print(string.format("   平均 %.1f 发打掉，十发以上 %d / %d（%s）", cnt > 0 and sum / cnt or 0, tail, cnt, table.concat(wl, "、")))
check(cnt == 8 and sum / cnt <= 6 and tail <= 1, "八辆平均 6 发以内打掉、十发还活着的最多一辆")
check(#R.errors == 0, "没有报错：" .. table.concat(R.errors, " | "):sub(1, 800))
T.summary()

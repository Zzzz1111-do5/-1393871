-- 08 式轮式步兵战车（改）（模拟器）：python3 tools/mock/run.py tools/mock/zbl08g.lua
--   用户 11-29「做完这些再做个bmpt和中系步战车」：EXcalibur117 的 ZBL-08AG（车体照真的 08 式 8×8，炮塔是作者原创的改型方案）：
--   ① 数据齐：VehDefs、模型元数据、科技树（中国「步兵战车」一列、六级、接在 86 式后面）、名字、装甲、武器名（ZPT-99、红箭-73C）、
--      弹药栏的图、科技树的写实车图、驾驶界面的剪影
--   ② 布局：三人车组（驾驶员、炮长、车长）
--   ③ 试驾：坐进去；30 毫米炮一秒打出五发上下（约 330 发 / 分）；换红箭-73C 打出一枚导弹；炮塔能抬到 45° 以上；八个轮子
--   ④ 被打穿几发能打掉：八辆平均 6 发以内、十发还活着的最多一辆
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
local d = VD.get("zbl08g")
local it = TT.get("cn_zbl08g")
local mk = IM.alias and IM.alias.zbl08g
check(d ~= nil and it ~= nil and it.veh == "zbl08g", "VehDefs、科技树都有")
check(it and it.rank == TT.WW + 6 and it.col == 4 and it.prev == "cn_86", string.format("科技树：%s 级、第 %s 列、前置 %s", tostring(it and it.rank), tostring(it and it.col), tostring(it and it.prev)))
check(mk == "zbl08g" and IM.m and IM.m.zbl08g ~= nil and IM.m.zbl08g.tur ~= nil and IM.m.zbl08g.gun ~= nil, "模型元数据（炮塔转轴、炮耳轴）")
check(W.PROF.zbl08g ~= nil and W.PROF.zbl08g.lay == "ifv", "装甲表、布局")
check(C.T("veh.zbl08g") ~= "veh.zbl08g", "有名字：" .. C.T("veh.zbl08g"))
check(VP.veh and VP.veh.zbl08g ~= nil and VP.pics[VP.veh.zbl08g] ~= nil, "科技树的写实车图")
check(HI.veh_zbl08g ~= nil, "驾驶界面的剪影")
for _, w in ipairs(d and d.weapons or {}) do
  if w ~= "coax" then
    check(VD.W[w] ~= nil and C.T("vw." .. w) ~= "vw." .. w, string.format("武器 %s：%s", w, C.T("vw." .. w)))
    check(AP.w and AP.w[w] ~= nil and AP.pics[AP.w[w]] ~= nil, string.format("%s：弹药栏有图（%s）", w, tostring(AP.w and AP.w[w])))
    local a = W.ammoOf(VD.W[w])
    check(a ~= nil and a ~= W.KIND.gun and a.p0 >= 60, string.format("%s：穿深 %d 毫米", w, a and a.p0 or 0))
  end
end

print("② 布局：三人车组")
local lay = W.layout(d)
local roles, ammo = {}, nil
for _, x in ipairs(lay.list) do
  if x.kind == "crew" then roles[#roles + 1] = x.role end
  if x.k == "ammo" then ammo = x end
end
table.sort(roles)
print("   乘员：" .. table.concat(roles, "、"))
check(#roles >= 3 and lay.nCrew == 3, "三人车组（" .. #roles .. "）")
check(ammo ~= nil, "有弹药架")
for _, r in ipairs(roles) do check(C.T("wt.r." .. r) ~= "wt.r." .. r, "乘员名：" .. r .. " → " .. C.T("wt.r." .. r)) end

print("③ 试驾：30 毫米炮、红箭-73C、炮塔俯仰")
local shots = {}
local launch0 = G.launch
G.launch = function(s)
  table.insert(shots, s)
  return launch0(s)
end
T.act("testDrive", "cn_zbl08g")
T.runUntil(function() return P.alive and P.vehicle ~= nil end, 20)
R.run(1.5)
T.runUntil(function() return C.drive ~= nil end, 8)
local e = P.vehicle
local st = C.drive
check(e ~= nil and e.def and e.def.id == "zbl08g" and st ~= nil, "试驾坐进了 08 式改")
if e and st then
  shots = {}
  for _ = 1, 30 do
    R.as("client", function() C.driveTryFire() end)
    R.run(1 / 30)
  end
  R.run(0.3)
  local n30 = 0
  for _, s in ipairs(shots) do if s.w == VD.W.zpt99 or (s.w and s.w.cal == 0.2 and s.kind == "shell") then n30 = n30 + 1 end end
  print(string.format("   一秒打出 %d 发 30 毫米", n30))
  check(n30 >= 4 and n30 <= 7, "30 毫米炮约 330 发 / 分（一秒 " .. n30 .. " 发）")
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
  check(nm >= 1, "换红箭-73C 打出了导弹（" .. nm .. " 枚）")
  -- 模块俯仰：镜头往上抬 50°，等模块跟上
  st.camPitch = math.rad(50)
  R.run(3)
  local gp = st.gp or 0   -- st.gp 是度
  print(string.format("   炮塔俯仰 %.0f°（上限 %d°）", gp, d.turret.elev[2]))
  check(gp >= 45, string.format("炮塔能抬到 45° 以上（%.0f°）", gp))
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
  local ve = G.newVehicle("atk", "zbl08g", G.vehBaseAt(d, bx, bz, V3(0, 0, -1)))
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

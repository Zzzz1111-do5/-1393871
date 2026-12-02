-- 打穿几发才打得掉（模拟器）：python3 tools/mock/run.py tools/mock/pen10.lua [veh=leo2a7v] [n=8]
--   用户 11-28 夜「会有一个坦克打穿10炮都打不死的情况」「部分车型弹药架位置放错了」「坦克该爆炸爆炸 成员全部死光的话不额外加爆炸
--   就保持原样但是判断为已击毁就行」：每辆主战坦克 n 辆新车，每辆从随机方向（正面 ±50° 六成、侧面四成；车体、炮塔各半）
--   一发一发打穿得透的长杆弹（穿深 2000 毫米：只看打穿以后），数打掉要几发——
--   ① 每型平均 6 发以内、十发还打不掉的不超过一成（八辆里最多一辆）
--   ② 打掉的原因：殉爆 / 乘员打光都有（殉爆那几发在弹药架上：弹药架摆的地方打得着）
local T = dofile(MOCK_DIR .. "/common.lua")
pcall(function() io.stdout:setvbuf("line") end)
local R, V3, CF = T.R, T.V3, T.CF
local check = T.check
local ONLY = TEST_ARGS:match("veh=(%w+)")
local N = tonumber(TEST_ARGS:match("n=(%d+)") or "") or 8

local G = T.boot()
G.fortsHold = true
G.navyNoAI = true
G.aiVehOff = true
G.Config.Bots.minPerTeam = 0
T.runUntil(function() return G.worldReady end, 900)
if G.botsClear then G.botsClear() end   -- 电脑步兵（Bots.lua）12-01 删了
local me = T.join("P1", 8303, true)
T.runUntil(function() return G.round and (G.round.phase == "prep" or G.round.phase == "battle") end, 30)
R.run(1)
local VD = R.require(R.services.ReplicatedStorage:FindFirstChild("VehDefs"))
local W = R.require(R.services.ReplicatedStorage:FindFirstChild("WtDamage"))
local P = G.P[me]
local Map = G.Map
local bx, bz = 0, 0
do
  local tp = Map.POINTS and Map.POINTS[1]
  if tp then bx, bz = tp.x + 80, tp.z + 80 end
end
W.AMMO.test_big = { p0 = 2000, fall = 0, t = "ke", spall = 16, n = 16, core = 3.2 }

-- 随机一发：车体系（底面中心、−z 朝前）里挑一个瞄准点、一个来向，求打进车体 / 炮塔盒子的入口
local function shotFor(d, rng)
  local hH = d.hullH or d.H * 0.55
  local tur = rng() < 0.5 and d.turret
  local front = rng() < 0.6
  local az = front and math.rad((rng() * 2 - 1) * 50) or (math.rad(90) * ((rng() < 0.5) and 1 or -1) + math.rad((rng() * 2 - 1) * 25))
  local dirL = V3(math.sin(az), -0.03, math.cos(az))   -- 从 −z（前）往 +z：正面来弹 az = 0
  local aim
  if tur then
    local tp, ts = d.turret.pivot, d.turret.size or V3(d.W * 0.6, 2, d.L * 0.4)
    aim = V3(tp.X + (rng() - 0.5) * ts.X * 0.6, tp.Y + ts.Y * (0.25 + rng() * 0.4), tp.Z + (rng() - 0.5) * ts.Z * 0.5)
  else
    aim = V3((rng() - 0.5) * d.W * 0.6, (d.clear or 1.2) + (hH - (d.clear or 1.2)) * (0.35 + rng() * 0.5), (rng() - 0.5) * d.L * 0.6)
  end
  -- 入口：从瞄准点往回退，退出车的外形盒子（车体盒子 + 炮塔盒子取大）为止
  local lo = V3(-d.W / 2, 0, -d.L / 2)
  local hi = V3(d.W / 2, (tur and (d.turret.pivot.Y + (d.turret.size and d.turret.size.Y or 2))) or hH, d.L / 2)
  local p = aim
  for _ = 1, 400 do
    local q = p - dirL * 0.25
    if q.X < lo.X or q.X > hi.X or q.Y < lo.Y or q.Y > hi.Y or q.Z < lo.Z or q.Z > hi.Z then break end
    p = q
  end
  return p, dirL
end

local function trial(id, rng)
  local d = VD.get(id)
  local e = G.newVehicle("atk", id, G.vehBaseAt(d, bx, bz, V3(0, 0, -1)))
  R.run(0.05)
  if not (e and e.wt) then
    if e then G.removeEnt(e) end
    return nil
  end
  local n, why = 0, nil
  while e.alive and n < 15 do
    n = n + 1
    local base = e.root.CFrame * CF(0, -d.H / 2, 0)
    local pL, dirL = shotFor(d, rng)
    local pos, dir = base:PointToWorldSpace(pL), base:VectorToWorldSpace(dirL)
    local s = { w = { ammo = "test_big", kind = "shell" }, vel = dir * 1500, p0 = pos - dir * 1000, kind = "shell", src = { P = P, name = "P1" } }
    local res = { Position = pos, Normal = -dir, Instance = e.root }
    G.wtShellHit(e, s, res)
    if not e.alive then why = e.wtWhy end
  end
  if e.alive then G.removeEnt(e) end
  R.run(0.05)
  return n, why, e.alive
end

local ids = {}
for id, d in pairs(VD.D) do
  if d.cat == "tank" and (not ONLY or id == ONLY) then table.insert(ids, id) end
end
table.sort(ids)
local seed = 12345
local function rng()
  seed = (seed * 1103515245 + 12345) % 2147483648
  return seed / 2147483648
end
local badAvg, badTail = {}, {}
for _, id in ipairs(ids) do
  local sum, alive10, cnt = 0, 0, 0
  local whys = {}
  for _ = 1, N do
    local n, why, stillAlive = trial(id, rng)
    if n then
      cnt = cnt + 1
      sum = sum + n
      if n >= 10 or stillAlive then alive10 = alive10 + 1 end
      local k = stillAlive and "活着" or tostring(why)
      whys[k] = (whys[k] or 0) + 1
    end
  end
  if cnt > 0 then
    local avg = sum / cnt
    local wl = {}
    for k, v in pairs(whys) do table.insert(wl, k .. " " .. v) end
    table.sort(wl)
    print(string.format("   %-10s 平均 %.1f 发打掉，十发以上 %d / %d（%s）", id, avg, alive10, cnt, table.concat(wl, "、")))
    if avg > 6 then table.insert(badAvg, string.format("%s %.1f", id, avg)) end
    if alive10 > math.max(1, cnt * 0.1) then table.insert(badTail, string.format("%s %d/%d", id, alive10, cnt)) end   -- 八辆里最多一辆（M1 的尾舱泄压板照战雷挡得住）
  end
end
check(#badAvg == 0, "每型平均 6 发以内打掉" .. (#badAvg > 0 and ("：超了的 " .. table.concat(badAvg, "、")) or ""))
check(#badTail == 0, "十发还打不掉的不超过一成" .. (#badTail > 0 and ("：超了的 " .. table.concat(badTail, "、")) or ""))
check(#R.errors == 0, "没有报错：" .. table.concat(R.errors, " | "):sub(1, 600))
T.summary()

-- 坦克走到一些地方会跳起来（用户 11-29「坦克走到一些位置会跳起来」）：python3 tools/mock/run.py tools/mock/nojump.lua
--   原因：车底高度里有后补的量（真地形修正 terrainLift、车底凸起抬车）一变，腾空判断把它当成「刚才往上冲的速度」，平地上车也弹起来。
--   现在腾空只认真的冲坡：起飞往上的速度不超过最近爬坡的速度（车速 × 坡度）+ 1.5 格 / 秒
--   ① 平地上开着，车底高度突然往上跳（往上的速度 18 格 / 秒，不是冲坡）：不飞起来
--   ② 刚冲上坡（爬坡速度 18 格 / 秒）、下一帧地面接不住：照样飞起来（冲出坡顶的腾空还在）
--   ③ 雪山上开 40 秒（不挑路）：数一数飞起来几次、离地最高多少
--   没有报错
local T = dofile(MOCK_DIR .. "/common.lua")
pcall(function() io.stdout:setvbuf("line") end)
local R, V3, CF = T.R, T.V3, T.CF
local check = T.check

T.wtMode = true
T.mapName = "hoggar"
local G = T.boot()
G.fortsHold = true
G.navyNoAI = true
G.aiVehOff = true
G.Config.Bots.minPerTeam = 0
T.runUntil(function() return G.worldReady end, 900)
local Map = G.Map
local me = T.join("P1", 9911, true)
T.runUntil(function() return G.round and (G.round.phase == "prep" or G.round.phase == "battle") end, 60)
local P = G.P[me]
T.leaveMenu()
T.runUntil(function() return G.round.phase == "battle" end, 200, 1 / 10)
R.run(1)
local C = T.C
T.act("testDrive", "de_leo2a6")
T.runUntil(function() return P.vehicle ~= nil and P.vehicle.testDrive end, 15)
R.run(2)
local st = C.drive
check(st ~= nil, "坐在车里")
if not st then T.summary() return end
local e = P.vehicle
local e0 = #R.errors
local Enum = R.Enum

local function slopeAt(x, z)
  local h = 6
  local gx = (Map.height(x + h, z) - Map.height(x - h, z)) / (2 * h)
  local gz = (Map.height(x, z + h) - Map.height(x, z - h)) / (2 * h)
  return math.sqrt(gx * gx + gz * gz)
end
local function place(x, z, yaw)
  local y = Map.ground(x, z)
  st.pos = V3(x, y, z)
  st.yaw, st.travel = yaw, yaw
  st.speed, st.slL, st.yr = 0, 0, 0
  st.airS, st.sus, st.gY0, st.gVy, st.dropT = nil, nil, nil, 0, nil
  st.surf, st.surfT = nil, 0
  G.moveEnt(e, CF(x, y + e.def.H / 2, z) * R.CFrame.Angles(0, yaw, 0))
end
-- 一块平地：往 −Z 开 120 格都平
local fx, fz
for x = -2400, 2400, 37 do
  for z = -4000, 4000, 41 do
    if Map.isLand(x, z) and not Map.bldAt(x, z, 30) and Map.riverDist(x, z) > 120 then
      local ok = true
      for k = 0, 6 do
        if slopeAt(x, z - k * 20) > 0.06 then ok = false break end
      end
      if ok then fx, fz = x, z break end
    end
  end
  if fx then break end
end
check(fx ~= nil, "找到一块平地" .. (fx and string.format("（%d, %d）", fx, fz) or ""))
if not fx then T.summary() return end
local function frames(n) for _ = 1, n do R.run(1 / 30) end end

print("① 平地上车底高度往上一跳（不是冲坡）")
place(fx, fz, 0)
frames(10)
T.key(Enum.KeyCode.W, true)
frames(60)
local air0 = st.airN or 0
st.gVy = 18
st.gvS = 0
st.gY0 = st.root.Position.Y - st.d.H / 2 - 0.02
frames(2)
check((st.airN or 0) == air0 and st.airS == nil, string.format("车速 %.1f 格 / 秒，车底高度一跳：没飞起来（腾空 %d 次）", st.speed or 0, (st.airN or 0) - air0))
frames(15)

print("② 冲出坡顶")
local air1 = st.airN or 0
st.gVy = 18
st.gvS = 18
st.gY0 = st.root.Position.Y - st.d.H / 2 - 0.02
frames(2)
check((st.airN or 0) > air1 or st.airS ~= nil, "刚冲上坡、地面接不住：飞起来了")
frames(60)
T.key(Enum.KeyCode.W, false)
frames(30)

print("③ 雪山上随便开 40 秒")
place(fx, fz, 0)
frames(10)
local air2 = st.airN or 0
local hiMax = 0
T.key(Enum.KeyCode.W, true)
for i = 1, 40 * 30 do
  if i % 150 == 0 then   -- 每 5 秒换个方向（左右打一下）
    local k = (math.floor(i / 150) % 2 == 0) and Enum.KeyCode.A or Enum.KeyCode.D
    T.key(k, true)
    frames(20)
    T.key(k, false)
  end
  R.run(1 / 30)
  if st.airS then
    local g = Map.ground(st.pos.X, st.pos.Z)
    hiMax = math.max(hiMax, (st.airS.y or g) - g)
  end
end
T.key(Enum.KeyCode.W, false)
print(string.format("    开了 40 秒：飞起来 %d 次，离地最高 %.2f 格", (st.airN or 0) - air2, hiMax))
check(hiMax < 2.5, "随便开没有弹得老高（离地最高 " .. string.format("%.2f", hiMax) .. " 格）")

R.run(1)
check(#R.errors == e0, "没有报错：" .. table.concat(R.errors, " | ", e0 + 1):sub(1, 900))
T.summary()

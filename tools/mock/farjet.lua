-- 没导入光滑网格时喷气机高速飞（用户 12-01 夜截图：1453 米、1366 公里 / 时，13 帧，「far terrain 39272 parts (queue 13371, finest ring 3)」，
--   脚下只剩远场的大平板）：python3 tools/mock/run.py tools/mock/farjet.lua [fps=13] [cap=25] [secs=14] [spd=1063] [y=4068]
--   镜头照 1063 格 / 秒往前飞，帧率压到 13 帧，一帧拼的格子按真机器的速度封顶（FarWorkCap：2 毫秒拼 25 格，预算放大时跟着放大）：
--   ① 最细那一圈跟着速度变粗（一圈一秒最多挪一次上下），队列不越排越长、随拼随清
--   ② 脚下、前面几公里一直有地面（没有窟窿）
--   ③ 远场的板摆上就不动（不再因为收口重排）；地平线由最外面一圈「幕」封着，幕顶比镜头低一点
--   ④ 排序不每帧排；零件总数有数
local T = dofile(MOCK_DIR .. "/common.lua")
pcall(function() io.stdout:setvbuf("line") end)
local R, V3 = T.R, T.V3
local FPS = tonumber(TEST_ARGS:match("fps=(%d+)")) or 13
local CAP = tonumber(TEST_ARGS:match("cap=(%d+)")) or 25
local SECS = tonumber(TEST_ARGS:match("secs=(%d+)")) or 14
local SPD = tonumber(TEST_ARGS:match("spd=(%d+)")) or 1063
local Y = tonumber(TEST_ARGS:match("y=(%d+)")) or 4068
T.wtMode = true
T.mapName = "hoggar"
T.farMesh = true
R.workspace:SetAttribute("FarWorkCap", CAP)
local G = T.boot()
G.fortsHold, G.navyNoAI, G.aiVehOff = true, true, true
G.Config.Bots.minPerTeam = 0
T.runUntil(function() return G.worldReady end, 900)
local me = T.join("P1", 9101, true)
local C = T.C
local cam = R.workspace.CurrentCamera
local camAt = nil
R.as("client", function()
  R.RenderStepped:Connect(function() if camAt then cam.CFrame = camAt end end)
end)
local pos = V3(600, Y, 30000)
camAt = R.CFrame.lookAt(pos, pos + V3(0, -0.2, -1))
-- 先在起点等拼完（出生时周围已经有了）
local t0 = os.clock()
for _ = 1, 600 do
  R.run(0.5, 1 / 30)
  local s = C.hoggarFarStats()
  if s.queue == 0 and s.act <= s.target then break end
end
local s0 = C.hoggarFarStats()
print(string.format("起点拼完：零件 %d、最细第 %d 圈、各圈 %s、远场 %d 格（半边 %d）；用了 %.0f 秒（真）", s0.parts, s0.act, table.concat(s0.levels, "/"), s0.far, s0.farN, os.clock() - t0))
local function snap(s) local e = {} for L = 1, s.FL do e[L] = s.enq[L] or 0 end return e, s.sorts, s.sortN end
local e0, so0, sn0 = snap(s0)
local maxQ, holes, checks = 0, 0, 0
local dt = 1 / FPS
local farEnq, lateQ, sortMax, actMin, partsMax = 0, 0, 0, 99, 0
for sec = 1, SECS do
  for _ = 1, FPS do
    pos = pos + V3(0, 0, -SPD * dt)
    camAt = R.CFrame.lookAt(pos, pos + V3(0, -0.2, -1))
    R.run(dt, dt)
  end
  local s = C.hoggarFarStats()
  maxQ = math.max(maxQ, s.queue)
  -- 镜头下面、前面 3 公里、6 公里：画出来的地面有没有（窟窿）
  for _, ahead in ipairs({ 0, 3000, 8000, 16000 }) do
    checks = checks + 1
    local x, z = pos.X, pos.Z - ahead
    local core = C.Map.HT.CORE
    local inCore = x > core.x0 and x < core.x1 and z > core.z0 and z < core.z1
    if not inCore and C.farGround(x, z) == nil then holes = holes + 1 end
  end
  local e, so, sn = snap(s)
  local d = {}
  for L = 1, s.FL do d[L] = e[L] - e0[L] end
  print(string.format("%2d 秒 z=%6.0f：排着 %5d、零件 %5d（空着 %5d、要收 %4d）、最细第 %d 圈（要 %d）；这一秒各层排了 %s；排序 %d 次共 %d 项",
    sec, pos.Z, s.queue, s.parts, s.free, s.dying, s.act, s.target, table.concat(d, "/"), so - so0, sn - sn0))
  if sec >= 4 then
    farEnq = math.max(farEnq, d[s.FL])
    lateQ = math.max(lateQ, s.queue)
    sortMax = math.max(sortMax, so - so0)
    actMin = math.min(actMin, s.act)
    partsMax = math.max(partsMax, s.parts)
  end
  e0, so0, sn0 = e, so, sn
end
local check = T.check
local sEnd = C.hoggarFarStats()
check(actMin >= 5, "① 1063 格 / 秒：最细拼到第 " .. actMin .. " 圈（512 格以上的格子）")
check(lateQ < 1200, "① 队列不越排越长：第 4 秒以后最长 " .. lateQ .. " 格（修之前 16 秒排到一万）")
check(holes == 0, string.format("② 脚下、前面 3 / 8 / 16 公里都有地面：%d 处里 %d 处没有", checks, holes))
check(farEnq <= 400, "③ 远场一秒最多重排 " .. farEnq .. " 格（只有新挪进来的那两排；修之前收口一动就是两三千）")
check((sEnd.rim or 0) >= 300 and sEnd.rimY ~= nil and sEnd.rimY < pos.Y and sEnd.rimY > pos.Y - 120,
  string.format("③ 地平线的幕：%d 块，顶在 %.0f（镜头 %.0f）", sEnd.rim or 0, sEnd.rimY or -1, pos.Y))
check(sortMax <= 4, "④ 排序一秒最多 " .. sortMax .. " 次")
check(sEnd.parts < 26000 and partsMax < 37000, string.format("④ 零件：飞稳以后 %d 块（中间最多 %d：起飞前悬在高处时加宽的那几圈，闲下来的慢慢删）", sEnd.parts, partsMax))
check(#R.errors == 0, "没有报错：" .. table.concat(R.errors, " | ", 1, math.min(#R.errors, 3)))
print(string.format("最长排到 %d 格；查了 %d 处地面，%d 处没有（窟窿）", maxQ, checks, holes))
T.summary()

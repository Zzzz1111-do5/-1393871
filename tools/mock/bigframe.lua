-- 一帧卡好几秒以后还稳不稳（模拟器）：python3 tools/mock/run.py tools/mock/bigframe.lua [nat=us id=us_f35a] [keys=1 长帧里按着杆、开着雷达]
--   用户 12-02 凌晨截图（没导入沙丘网格 / 石头 / 飞机模型的新地点，阿哈加尔开 F-35）：帧率 0、一帧 6087 毫秒，红字
--   「DuneTile:80: attempt to perform arithmetic (mul) on nil and number」。两件事：
--   · 越卡越挪、越挪越卡：飞行物理把一帧的时间整段算进去（6 秒 = 731 小步），卡一下飞机一帧挪出去四五公里，远处地形、流式加载、
--     景物每帧整片重来，下一帧还是好几秒。现在逐帧的活拿到的 dt 封顶 0.1 秒（init.client.lua 的 G.MAX_DT）
--   · 取地形高度的函数收到了非数（NaN / 无穷大）的坐标就报错。现在按平均高度答、记下是谁传的（DuneTile.lua 的 D.bad，性能面板上看）
--   这里开着喷气机飞，中间塞几帧很长的（6 秒、3 秒、1 秒），看
--   ① 长帧里飞机只往前走 0.1 秒的路（不再一步几公里）；G.longFrames 数着
--   ② 飞机、镜头的位置一直是正常的数；没有报错；取高函数没收到过非数坐标
--   ③ 非数的坐标：Map.height / Map.rayGround 不报错，D.bad 记着次数和调用的人；镜头有几帧是非数：跟着镜头的模块都不报错
local T = dofile(MOCK_DIR .. "/common.lua")
pcall(function() io.stdout:setvbuf("line") end)
local R, V3 = T.R, T.V3
local check = T.check
local WANT = TEST_ARGS:match("id=([%w_]+)")
local NAT = TEST_ARGS:match("nat=(%a+)")
local KEYS = TEST_ARGS:match("keys=1") ~= nil
T.mapName = "hoggar"
T.wtMode = true
T.farMesh = true
local bad = {}   -- 取高函数收到非数坐标：记下是谁（DuneTile.lua 的 D.onBad）
local function onBad(x, z)
  if #bad < 12 then bad[#bad + 1] = string.format("x=%s z=%s\n%s", tostring(x), tostring(z), debug.traceback("", 2)) end
end
local G = T.boot()
if G.Map.HT and G.Map.HT.DT then G.Map.HT.DT.onBad = onBad end
G.Config.Bots.minPerTeam = 4
T.runUntil(function() return G.worldReady end, 900)
local RS = R.services.ReplicatedStorage
local TT = R.require(RS:FindFirstChild("TechTree"))
local me = T.join("P1", 9242, true)
T.runUntil(function() return G.round and (G.round.phase == "prep" or G.round.phase == "battle") end, 60)
local P = G.P[me]
P.team = "atk"
me.Team = G.TEAM.atk
me.Neutral = false
me:SetAttribute("Side", "atk")
G.pushOne(P)
T.leaveMenu()
T.runUntil(function() return G.round.phase == "battle" end, 200, 1 / 10)
R.run(1)
local C = T.C
if C.Map.HT and C.Map.HT.DT then C.Map.HT.DT.onBad = onBad end
if NAT then
  T.act("treeNat", NAT)
  R.run(0.3)
end
local t = G.treeOf(P)
local L2 = {}
for _, k in ipairs(G.treeLineup(P)) do table.insert(L2, k) end
local it = nil
if WANT then
  for _, x in ipairs(TT.list[t.nat].air or {}) do if (x.veh or x.key) == WANT or x.key == WANT then it = x end end
end
it = it or TT.pickStarter(TT.list[t.nat].air, "air")
if it and not t.own[it.key] then
  t.res[it.key], t.own[it.key] = true, true
  table.insert(L2, it.key)
end
G.ACT.treeLineup(P, t.nat, L2)
G.treePublish(P)
R.run(1)
local s = G.wtState(P)
s.ground, s.sp = true, 99999
G.treeBrCap = function() return 99 end
T.act("deployVeh", it.key)
T.runUntil(function() return P.alive and P.vehicle ~= nil end, 30)
local e = P.vehicle
check(e ~= nil and e.air, "出来了一架固定翼（" .. tostring(e and e.def and e.def.id) .. "）")
if not (e and e.air) then T.summary() return end
R.run(3)
local st = C.fly
check(st ~= nil and st.pilot, "客户端接管了")
local cam = R.workspace.CurrentCamera
local function fin(v) return v == v and v ~= math.huge and v ~= -math.huge end
local function finV(p) return fin(p.X) and fin(p.Y) and fin(p.Z) end
local function state(tag)
  local okE, pe = pcall(function() return e.root.CFrame.Position end)
  local pc = cam.CFrame.Position
  local fs = C.hoggarFarStats and C.hoggarFarStats() or {}
  print(string.format("  %s：飞机 %s、镜头 (%.0f, %.0f, %.0f)、速度 %s、远处地形排着 %d（最细第 %s 圈、零件 %s）、报错 %d",
    tag, okE and string.format("(%.0f, %.0f, %.0f)", pe.X, pe.Y, pe.Z) or "?", pc.X, pc.Y, pc.Z, tostring(st and st.spd and math.floor(st.spd)), fs.queue or -1,
    tostring(fs.act), tostring(fs.parts), #(R.errors or {})))
  return okE and finV(pe) and finV(pc)
end
local allFin = true
if C.fly then C.fly.thr = 100 end
local KC = R.Enum.KeyCode
if KEYS then
  T.tap(KC.Zero)   -- 雷达开
  R.run(0.3, 1 / 30)
end
R.run(2, 1 / 30)
allFin = state("正常飞 2 秒") and allFin
-- 长帧：6 秒一帧 ×2、3 秒一帧 ×2、1 秒一帧 ×3，中间夹正常帧
local long0 = C.longFrames or 0
local BIG = { 6, 6, 3, 3, 1, 1, 1, 0.5, 0.5 }
local worst, worstBig = 0, 0
for i, big in ipairs(BIG) do
  local p0 = st.cf and st.cf.Position or e.root.CFrame.Position
  local v0 = st.spd or 0
  if KEYS then   -- 长帧里按着杆：拉杆、压坡度、蹬舵轮着来
    local k = ({ KC.S, KC.A, KC.D, KC.W, KC.Q, KC.E })[(i - 1) % 6 + 1]
    T.key(k, true)
    R.run(big, big)
    T.key(k, false)
  else
    R.run(big, big)
  end
  local p1 = st.cf and st.cf.Position or e.root.CFrame.Position
  local moved = (p1 - p0).Magnitude
  local k = moved / math.max(v0, 1)   -- 这一帧里游戏往前走了几秒
  if k > worst then worst, worstBig = k, big end
  allFin = state(string.format("一帧 %.1f 秒（挪了 %.0f 格 = %.2f 秒的路）", big, moved, k)) and allFin
  R.run(0.2, 1 / 30)
end
check(worst <= 0.13, string.format("① 长帧里飞机最多只往前走 0.1 秒的路（最多的一帧 %.1f 秒，走了 %.2f 秒的路；修之前 6 秒一帧挪 4650 格）", worstBig, worst))
check((C.longFrames or 0) - long0 >= #BIG, "① G.longFrames 数着长帧（多了 " .. tostring((C.longFrames or 0) - long0) .. "，塞了 " .. #BIG .. " 帧）")
R.run(3, 1 / 30)
allFin = state("之后正常飞 3 秒") and allFin
check(allFin, "② 飞机、镜头的位置一直是正常的数")
check(#bad == 0, "② 取高函数没收到过非数坐标（" .. #bad .. " 次）" .. (bad[1] and ("：\n" .. bad[1]) or ""))
for i = 2, math.min(#bad, 6) do print("  另一处：" .. bad[i]) end
do
  local errs = R.errors or {}
  check(#errs == 0 and (C.perfErr or 0) == 0, "② 没有报错（" .. #errs .. "，逐帧回调里 " .. tostring(C.perfErr or 0) .. "）" .. (errs[1] and ("：" .. tostring(errs[1]):sub(1, 600)) or ""))
  for i = 2, math.min(#errs, 5) do print("  报错 " .. i .. "：" .. tostring(errs[i]):sub(1, 400)) end
end

-- ③ 非数的坐标
local nan, inf = 0 / 0, math.huge
local Mp = C.Map
local HT = Mp.HT
local n0 = HT.bad.n
for i = #bad, 1, -1 do bad[i] = nil end
local okAll, vals = true, {}
R.as("client", function()
  for _, xz in ipairs({ { nan, 5 }, { 5, nan }, { inf, 0 }, { 0, -inf }, { nan, nan } }) do
    local ok, h = pcall(Mp.height, xz[1], xz[2])
    okAll = okAll and ok and type(h) == "number" and fin(h)
    vals[#vals + 1] = ok and string.format("%.1f", h) or ("报错 " .. tostring(h))
    local ok2, gx, gz = pcall(HT.grad, xz[1], xz[2])
    okAll = okAll and ok2 and gx == 0 and gz == 0
  end
end)
check(okAll, "③ 非数的坐标取高、取坡度都不报错，给的是正常的数（" .. table.concat(vals, " / ") .. "；平均高 " .. string.format("%.1f", HT.DT.MEAN) .. " + 底）")
-- 头一次是这个测试传的：调用栈里有直接调取高函数的那一层（HoggarTerrain；12-02 起 Map.height 少走一层，直接从 MapHoggar 调）、
--   有这个测试脚本，没有 DuneTile 自己
do
  local first = tostring(HT.bad.first)
  check(HT.bad.n - n0 == 10 and (first:find("HoggarTerrain", 1, true) ~= nil or first:find("MapHoggar", 1, true) ~= nil) and first:find("bigframe", 1, true) ~= nil
    and first:find("DuneTile%.lua") == nil and first:find("x=", 1, true) == 1,
    "③ D.bad 记着：多了 " .. tostring(HT.bad.n - n0) .. " 次，头一次是谁传的：" .. first:gsub("/home/user/%-1393871/", ""):sub(1, 420))
end
do
  local r = {}
  R.as("client", function()
    local o = V3(0, 5000, 0)
    for _, c in ipairs({ { o, V3(nan, -1000, 0) }, { o, V3(0, 0, 0) }, { o, V3(inf, -1000, 0) }, { V3(nan, 5000, 0), V3(0, -9000, 0) }, { V3(0, inf, 0), V3(0, -9000, 0) } }) do
      local ok, p = pcall(Mp.rayGround, c[1], c[2])
      r[#r + 1] = ok and (p == nil and "nil" or "有") or ("报错 " .. tostring(p):sub(1, 60))
    end
    local ok, p, d = pcall(Mp.rayGround, o, V3(0, -9000, 0))
    r[#r + 1] = (ok and p ~= nil and fin(d)) and "正常的打得到" or "正常的打不到"
  end)
  check(table.concat(r, "/") == "nil/nil/nil/nil/nil/正常的打得到", "③ Map.rayGround：方向 / 起点不是正常的数、长度是 0 都不查，正常的照旧（" .. table.concat(r, " / ") .. "）")
end
-- 镜头有几帧不是正常的数：跟着镜头的模块（远处地形、沙丘网格、石头、碎石、景物）都不报错，过后照常
do
  for i = #bad, 1, -1 do bad[i] = nil end
  local e0, pe0, bn0 = #(R.errors or {}), C.perfErr or 0, HT.bad.n
  local nanCam, sawNan = false, 0
  R.as("client", function()
    R.RenderStepped:Connect(function() if nanCam then cam.CFrame = R.CFrame.new(nan, nan, nan) end end)
    R.Heartbeat:Connect(function()
      local p = cam.CFrame.Position
      if nanCam and p.X ~= p.X then sawNan = sawNan + 1 end
    end)
  end)
  nanCam = true
  R.run(0.5, 1 / 30)
  nanCam = false
  R.run(1, 1 / 30)
  local errs = R.errors or {}
  check(sawNan >= 10 and #errs == e0 and (C.perfErr or 0) == pe0,
    string.format("③ 镜头 %d 帧是非数：没有报错（多了 %d 条，逐帧回调里多了 %d 条）%s", sawNan, #errs - e0, (C.perfErr or 0) - pe0,
      errs[e0 + 1] and ("：" .. tostring(errs[e0 + 1]):sub(1, 500)) or ""))
  if HT.bad.n > bn0 then print("  这几帧里还有人拿非数的坐标取高（" .. (HT.bad.n - bn0) .. " 次；不报错了，记一下是谁）：" .. tostring(bad[1]):sub(1, 700)) end
  check(state("镜头恢复以后"), "③ 过后飞机、镜头的位置照常")
end
if T.fails > 0 then TEST_CODE = 1 end
print(T.fails == 0 and "全部通过" or ("不对 " .. T.fails .. " 条"))

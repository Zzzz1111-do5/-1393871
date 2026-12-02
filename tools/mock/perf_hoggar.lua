-- 阿哈加尔开飞机的卡顿排查（模拟器）：python3 tools/mock/run.py tools/mock/perf_hoggar.lua "[测多少秒，默认 6] [id=<机型>] [far=0 不开远处地形] [ai=0 不要电脑车] [heli=1 直升机贴地飞] [lines 再按行采样] [pure 只数游戏代码自己]"
--   用户 12-01「然后就是游戏现在非常的卡」：照真游戏——战雷式对局、电脑车和据点照常、远处地形（HoggarFar）开着、整套圈数——
--   从空中出生点带加力朝战场飞，量客户端每个每帧回调 / 服务器每一步的开销、每帧建 / 删 / 改属性多少次（哪一行最多）、场景里有多少东西
local T = dofile(MOCK_DIR .. "/common.lua")
pcall(function() io.stdout:setvbuf("line") end)
local R, V3 = T.R, T.V3
local check = T.check
local K = dofile(MOCK_DIR .. "/perfkit.lua")(T)
local secs = tonumber(TEST_ARGS:match("^%s*(%d+)")) or 6
local WANT = TEST_ARGS:match("id=(%w+)")
local AI = TEST_ARGS:match("ai=0") == nil
local HELI = TEST_ARGS:match("heli=1") ~= nil
local GROUND = TEST_ARGS:match("ground=1") ~= nil   -- 开坦克（同 spikes.lua）
if not TEST_ARGS:match("far=0") then T.farMesh = true end

T.mapName = "hoggar"
T.wtMode = true
local G = T.boot()
if not AI then
  G.fortsHold = true
  G.navyNoAI = true
  G.aiVehOff = true
  G.Config.Bots.minPerTeam = 0
end
local c0 = os.clock()
T.runUntil(function() return G.worldReady end, 900)
print(string.format("地图生成好了（模拟器 CPU %.1f 秒）；后台还在写地形：%s", os.clock() - c0, tostring(R.workspace:GetAttribute("TerrainBusy"))))
local RS = R.services.ReplicatedStorage
local TT = R.require(RS:FindFirstChild("TechTree"))
local me = T.join("P1", 9241, true)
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

local t = G.treeOf(P)
local L2 = {}
for _, k in ipairs(G.treeLineup(P)) do table.insert(L2, k) end
local kind = GROUND and "ground" or (HELI and "heli" or "air")
local it = nil
if WANT then
  for _, x in ipairs(TT.list[t.nat][kind] or {}) do if (x.veh or x.key) == WANT or x.key == WANT then it = x end end
end
it = it or TT.pickStarter(TT.list[t.nat][kind], kind)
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
T.runUntil(function() return P.alive and P.vehicle ~= nil end, 20)
local e = P.vehicle
check(e ~= nil and (GROUND or e.air), "出来了" .. (GROUND and "一辆坦克" or (HELI and "一架直升机" or "一架固定翼")) .. "（" .. tostring(e and e.def and e.def.id) .. "）")
if not (e and (GROUND or e.air)) then
  T.summary()
  return
end
R.run(3)
local st = GROUND and C.drive or C.fly
check(st ~= nil and (GROUND or st.pilot), "客户端接管了")
local nEnt, nAir = 0, 0
for _, x in ipairs(G.ents or {}) do if x.alive then nEnt = nEnt + 1 if x.air then nAir = nAir + 1 end end end
print(string.format("  场上实体 %d 个（飞机 %d）；后台还在写地形：%s", nEnt, nAir, tostring(R.workspace:GetAttribute("TerrainBusy"))))
if C.hoggarFarStats then
  local fs = C.hoggarFarStats()
  print(string.format("  远处地形：格子 %d、零件 %d（空着 %d）、排着 %d、最细第 %d 圈", fs.cells, fs.parts, fs.free, fs.queue, fs.act))
end
K.inventory("阿哈加尔开飞机", me)
-- rayfar：数一数 G.rayFar（Stream.lua：打空了按地形高度一步步找落点）每帧谁在调、几次落到按地形算
local rfBy = nil
if TEST_ARGS:find("rayfar", 1, true) and C.rayFar then
  rfBy = {}
  local real = C.rayFar
  C.rayFar = function(o, v, params, any)
    local info = debug.getinfo(2, "Sl")
    local k = ((info and info.source or "?"):match("([^/]+)$") or "?") .. ":" .. tostring(info and info.currentline)
    local b = rfBy[k] or { n = 0, miss = 0 }
    rfBy[k] = b
    b.n = b.n + 1
    local res = real(o, v, params, any)
    if res and res.far then b.miss = b.miss + 1 end
    return res
  end
end
-- same：写属性时分开「真改了」（set）和「写的跟原来一样」（same）
if TEST_ARGS:find("same", 1, true) then R.opsSame = true end
local timed = { t = {}, n = {} }
K.wrap(C, "^step", "客户端 G.", timed)
K.wrap(G, "Step$", "服务器 G.", timed)
K.measure("阿哈加尔带加力朝战场飞", secs, timed, function()
  if C.fly and not HELI then C.fly.thr = 130 end
  if GROUND and C.drive then C.drive.thr = 1 end
end)
if C.hoggarFarStats then
  local fs = C.hoggarFarStats()
  print(string.format("  远处地形：格子 %d、零件 %d（空着 %d）、排着 %d、最细第 %d 圈、一共拼过 %d 格", fs.cells, fs.parts, fs.free, fs.queue, fs.act, fs.built))
end
if rfBy then
  print("G.rayFar 谁在调（每帧几次、其中按地形算出落点的几次）：")
  local rows = {}
  for k, b in pairs(rfBy) do rows[#rows + 1] = { k = k, b = b } end
  table.sort(rows, function(a, b) return a.b.n > b.b.n end)
  for _, r in ipairs(rows) do print(string.format("    %6.2f /帧  %6.2f /帧  %s", r.b.n / (secs * 30), r.b.miss / (secs * 30), r.k)) end
end
-- 加 lines 参数：再按行采样一遍（只看相对大小），哪几行游戏代码最热
if TEST_ARGS:find("lines", 1, true) then
  print("按行采样：最热的游戏代码行")
  local hits = {}
  -- pure：只数正在跑游戏代码本身的那一刻（最里面一层就是 /src/ 的）——模拟器的射线、属性读写（元表）比真 Roblox 慢几百 / 几倍，算进去就全是它们
  local PURE = TEST_ARGS:find("pure", 1, true) ~= nil
  -- callers：落在查地形高度 / 区域的那几个模块里的，记到调它们的那一行（谁在一帧里查这么多次）
  local CALLERS = TEST_ARGS:find("callers", 1, true) ~= nil
  local LEAF = { ["DuneTile.lua"] = true, ["Map.lua"] = true, ["MapHoggar.lua"] = true, ["HoggarTerrain.lua"] = true, ["Zones.lua"] = true }
  -- side=server / side=client：只数这一边的线程（Studio 里两边在同一台电脑上，分开看）
  local SIDE = TEST_ARGS:match("side=(%a+)")
  R.sampler = function()
    if SIDE and R.side() ~= SIDE then return end
    for lv = 2, 14 do
      local info = debug.getinfo(lv, "Sl")
      if not info then break end
      local src = info.source or ""
      if src:find("/src/", 1, true) then
        local f = src:match("([^/]+)$") or src
        if CALLERS and LEAF[f] then
          for lv2 = lv + 1, lv + 12 do
            local i2 = debug.getinfo(lv2, "Sl")
            if not i2 then break end
            local s2 = i2.source or ""
            local f2 = s2:match("([^/]+)$") or s2
            if s2:find("/src/", 1, true) and not LEAF[f2] then
              local k = f .. " ← " .. f2 .. ":" .. tostring(i2.currentline)
              hits[k] = (hits[k] or 0) + 1
              return
            end
          end
        end
        local k = f .. ":" .. tostring(info.currentline)
        hits[k] = (hits[k] or 0) + 1
        return
      end
      if PURE and info.what ~= "C" then return end
    end
  end
  for _ = 1, math.floor(secs * 10) do
    if C.fly and not HELI then C.fly.thr = 130 end
    if GROUND and C.drive then C.drive.thr = 1 end
    R.step(1 / 30)
  end
  R.sampler = nil
  local rows, tot = {}, 0
  for k, v in pairs(hits) do rows[#rows + 1] = { k = k, v = v } tot = tot + v end
  table.sort(rows, function(a, b) return a.v > b.v end)
  local TOPN = tonumber(TEST_ARGS:match("top=(%d+)")) or 30
  for i = 1, math.min(TOPN, #rows) do print(string.format("    %5.1f%%  %s", rows[i].v / math.max(tot, 1) * 100, rows[i].k)) end
end
local errs = R.errors or {}
check(#errs == 0, "没有报错（" .. #errs .. "）" .. (errs[1] and ("：" .. tostring(errs[1]):sub(1, 400)) or ""))
if T.fails > 0 then TEST_CODE = 1 end
print(T.fails == 0 and "全部通过" or ("不对 " .. T.fails .. " 条"))

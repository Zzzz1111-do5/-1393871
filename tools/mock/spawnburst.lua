-- 出生那几帧一帧里干了多少活（模拟器）：python3 tools/mock/run.py tools/mock/spawnburst.lua [nat=us id=us_f35a]
--   12-02：一帧卡了几秒以后才有「越卡越挪」（见 bigframe.lua）——出生那一下客户端一帧里新建 / 挪 / 改多少个实例？哪几个模块、哪几行最多？
--   （模拟器量不出毫秒，数操作：真机上新建一个零件、挂上去大约几微秒到几十微秒，一帧上万次就是一两百毫秒的一顿）
local T = dofile(MOCK_DIR .. "/common.lua")
pcall(function() io.stdout:setvbuf("line") end)
local R, V3 = T.R, T.V3
local check = T.check
local WANT = TEST_ARGS:match("id=([%w_]+)")
local NAT = TEST_ARGS:match("nat=(%a+)")
T.mapName = "hoggar"
T.wtMode = true
T.farMesh = true
R.workspace:SetAttribute("FarWorkCap", 25)
local G = T.boot()
G.Config.Bots.minPerTeam = 4
T.runUntil(function() return G.worldReady end, 900)
local RS = R.services.ReplicatedStorage
local TT = R.require(RS:FindFirstChild("TechTree"))
local me = T.join("P1", 9243, true)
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
-- 一帧一帧数
local frames = {}
local function oneFrame(tag)
  R.ops = {}
  R.run(1 / 30, 1 / 30)
  local ops = R.ops
  R.ops = nil
  local tot, cl, sv, byMod, lines = 0, 0, 0, {}, {}
  for key, cnt in pairs(ops) do
    local side, what, where = key:match("^([^\t]*)\t([^\t]*)\t(.*)$")
    what = what or key
    if not what:match("bytes") and not what:match("remote") and not what:match("Get") and not what:match("ray") then
      tot = tot + cnt
      if side == "client" then cl = cl + cnt else sv = sv + cnt end
      local mod = (side == "client" and "" or "服:") .. (where and where:match("^([%w_]+)") or "?")
      byMod[mod] = (byMod[mod] or 0) + cnt
      lines[#lines + 1] = { side .. " " .. what .. " @" .. tostring(where), cnt }
    end
  end
  frames[#frames + 1] = { tag = tag, n = #frames + 1, tot = tot, cl = cl, sv = sv, byMod = byMod, lines = lines }
end
for _ = 1, 15 do oneFrame("出击前") end
T.act("deployVeh", it.key)
local got = false
for i = 1, 600 do
  oneFrame((P.alive and P.vehicle) and (C.fly and "飞着" or "车出来了") or "等出车")
  if C.fly and C.fly.pilot and not got then got = i end
  if got and i > got + 90 then break end
end
check(got ~= false, "坐进了飞机（" .. tostring(P.vehicle and P.vehicle.def and P.vehicle.def.id) .. "，出击后第 " .. tostring(got) .. " 帧）")
local order = {}
for _, f in ipairs(frames) do order[#order + 1] = f end
table.sort(order, function(a, b) return a.tot > b.tot end)
print("操作最多的 6 帧（客户端 + 服务器；一共 " .. #frames .. " 帧）：")
for i = 1, math.min(6, #order) do
  local f = order[i]
  local mods = {}
  for m, c in pairs(f.byMod) do mods[#mods + 1] = { m, c } end
  table.sort(mods, function(a, b) return a[2] > b[2] end)
  local parts = {}
  for j = 1, math.min(7, #mods) do parts[#parts + 1] = mods[j][1] .. " " .. mods[j][2] end
  print(string.format("  第 %d 帧（%s）：%d 次（客户端 %d、服务器 %d）——%s", f.n, f.tag, f.tot, f.cl, f.sv, table.concat(parts, "、")))
  table.sort(f.lines, function(a, b) return a[2] > b[2] end)
  for j = 1, math.min(5, #f.lines) do print(string.format("        %6d  %s", f.lines[j][2], f.lines[j][1])) end
end
local sum = 0
for _, f in ipairs(frames) do sum = sum + f.tot end
print(string.format("平均一帧 %d 次", sum // #frames))
local errs = R.errors or {}
check(#errs == 0, "没有报错（" .. #errs .. "）" .. (errs[1] and ("：" .. tostring(errs[1]):sub(1, 400)) or ""))
if T.fails > 0 then TEST_CODE = 1 end
print(T.fails == 0 and "全部通过" or ("不对 " .. T.fails .. " 条"))

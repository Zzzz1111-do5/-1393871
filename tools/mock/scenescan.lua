-- 场景普查（卡顿排查用，模拟器）：python3 tools/mock/run.py tools/mock/scenescan.lua "[id=<机型>] [heli=1] [ground=1 坦克]"
--   照真游戏开一局阿哈加尔（战雷式对局、电脑车照常、远处地形开着），出一架飞机（或坦克）跑几秒，列出客户端场景里：
--   粒子发射器（一共几个、开着几个、每秒发多少——按名字分）、光源（几个、开着几个、投影子的）、拖尾 / 光束、半透明零件（按顶层文件夹）、
--   投影子的零件（按顶层文件夹）——看哪些东西开着在白跑
local T = dofile(MOCK_DIR .. "/common.lua")
pcall(function() io.stdout:setvbuf("line") end)
local R, V3 = T.R, T.V3
local check = T.check
local WANT = TEST_ARGS:match("id=(%w+)")
local HELI = TEST_ARGS:match("heli=1") ~= nil
local GROUND = TEST_ARGS:match("ground=1") ~= nil
T.farMesh = true
T.mapName = "hoggar"
T.wtMode = true
local G = T.boot()
T.runUntil(function() return G.worldReady end, 900)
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
check(e ~= nil, "出来了（" .. tostring(e and e.def and e.def.id) .. "）")
R.run(4)

local function top(x)
  local p = x
  while p and p.Parent and p.Parent ~= R.workspace do p = p.Parent end
  return (p and p.Parent == R.workspace) and p.Name or "?"
end
local pe = { n = 0, on = 0, rate = 0, by = {} }
local lights = { n = 0, on = 0, sh = 0, by = {} }
local beams, trails = { n = 0, on = 0 }, { n = 0, on = 0 }
local transp, shadow = {}, {}
for _, x in ipairs(R.workspace:GetDescendants()) do
  local cls = x.ClassName
  if cls == "ParticleEmitter" then
    pe.n = pe.n + 1
    local key = x.Name .. " @ " .. top(x)
    local b = pe.by[key] or { n = 0, on = 0, rate = 0 }
    pe.by[key] = b
    b.n = b.n + 1
    if x.Enabled then
      pe.on = pe.on + 1
      b.on = b.on + 1
      local r = tonumber(x.Rate) or 0
      pe.rate = pe.rate + r
      b.rate = b.rate + r
    end
  elseif cls == "PointLight" or cls == "SpotLight" or cls == "SurfaceLight" then
    lights.n = lights.n + 1
    local key = cls .. " " .. x.Name .. " @ " .. top(x)
    local b = lights.by[key] or { n = 0, on = 0, sh = 0 }
    lights.by[key] = b
    b.n = b.n + 1
    if x.Enabled then
      lights.on = lights.on + 1
      b.on = b.on + 1
      if x.Shadows then lights.sh = lights.sh + 1 b.sh = b.sh + 1 end
    end
  elseif cls == "Beam" then
    beams.n = beams.n + 1
    if x.Enabled then beams.on = beams.on + 1 end
  elseif cls == "Trail" then
    trails.n = trails.n + 1
    if x.Enabled then trails.on = trails.on + 1 end
  elseif x:IsA("BasePart") then
    local tp = top(x)
    local y = x.CFrame.Position.Y
    if y > -50000 then
      if x.Transparency > 0.02 and x.Transparency < 0.99 then transp[tp] = (transp[tp] or 0) + 1 end
      if x.CastShadow and x.Transparency < 0.99 then shadow[tp] = (shadow[tp] or 0) + 1 end
    end
  end
end
local function sorted(t, f)
  local a = {}
  for k, v in pairs(t) do a[#a + 1] = { k, v } end
  table.sort(a, function(p, q) return f(p[2]) > f(q[2]) end)
  return a
end
print(string.format("粒子发射器 %d 个，开着 %d 个，开着的每秒一共发 %.0f 颗", pe.n, pe.on, pe.rate))
for i, r in ipairs(sorted(pe.by, function(b) return b.on * 1000 + b.n end)) do
  if i > 25 then break end
  print(string.format("   %-48s %4d 个，开着 %3d，每秒 %6.0f", r[1], r[2].n, r[2].on, r[2].rate))
end
print(string.format("光源 %d 个，开着 %d 个，投影子 %d 个", lights.n, lights.on, lights.sh))
for i, r in ipairs(sorted(lights.by, function(b) return b.on * 1000 + b.n end)) do
  if i > 15 then break end
  print(string.format("   %-48s %4d 个，开着 %3d，投影子 %d", r[1], r[2].n, r[2].on, r[2].sh))
end
print(string.format("光束 %d（开着 %d）、拖尾 %d（开着 %d）", beams.n, beams.on, trails.n, trails.on))
print("半透明零件（摆在场上的，按顶层）：")
for _, r in ipairs(sorted(transp, function(v) return v end)) do print(string.format("   %-24s %d", r[1], r[2])) end
print("投影子的零件（摆在场上的，按顶层）：")
for _, r in ipairs(sorted(shadow, function(v) return v end)) do print(string.format("   %-24s %d", r[1], r[2])) end
do   -- 地图（服务器摆的）里都是什么：按类、名字
  local by = {}
  local m = R.workspace:FindFirstChild("Map")
  for _, x in ipairs(m and m:GetDescendants() or {}) do
    if x:IsA("BasePart") then
      local k = x.ClassName .. " " .. x.Name .. (x.CastShadow and " 影" or "") .. ((x.Transparency >= 0.99) and " 透明" or "")
      by[k] = (by[k] or 0) + 1
    end
  end
  print("地图里的零件（按类、名字）：")
  for i, r in ipairs(sorted(by, function(v) return v end)) do
    if i > 20 then break end
    print(string.format("   %-48s %d", r[1], r[2]))
  end
end
if T.fails > 0 then TEST_CODE = 1 end

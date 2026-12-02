-- 镜头一下跳出去几公里（出生、阵亡后的击杀镜头、导弹视角）那一帧各模块干了多少活（模拟器）：
--   python3 tools/mock/run.py tools/mock/farjump.lua [jump=5000] [imp=1 假装导入了网格]
--   12-02 凌晨用户截图（没导入网格）：一帧里 scenery 1253.7 毫秒、farTerrain 989.8 毫秒——那一局飞机每帧挪四五公里。
--   这里镜头从空中一下挪 jump 格，量跳完头一帧、之后 30 帧里：每个模块动了多少个零件（挪 / 改尺寸 / 上色 / 新建 / 删），哪一行最多
local T = dofile(MOCK_DIR .. "/common.lua")
pcall(function() io.stdout:setvbuf("line") end)
local R, V3 = T.R, T.V3
local check = T.check
local JUMP = tonumber(TEST_ARGS:match("jump=(%d+)")) or 5000
T.wtMode = true
T.mapName = "hoggar"
T.farMesh = true
R.workspace:SetAttribute("FarWorkCap", 25)
local G = T.boot()
G.fortsHold, G.navyNoAI, G.aiVehOff = true, true, true
G.Config.Bots.minPerTeam = 0
T.runUntil(function() return G.worldReady end, 900)
local me = T.join("P1", 9103, true)
local C = T.C
local cam = R.workspace.CurrentCamera
local camAt = nil
R.as("client", function()
  R.RenderStepped:Connect(function() if camAt then cam.CFrame = camAt end end)
end)
local pos = V3(600, 4068, 30000)
local function put() camAt = R.CFrame.lookAt(pos, pos + V3(0, -0.2, -1)) end
put()
for _ = 1, 600 do
  R.run(0.5, 1 / 30)
  local s = C.hoggarFarStats()
  if s.queue == 0 and s.act <= s.target then break end
end
local s0 = C.hoggarFarStats()
print(string.format("起点拼完：零件 %d、最细第 %d 圈、各圈 %s、远场 %d 格", s0.parts, s0.act, table.concat(s0.levels, "/"), s0.far))
-- 一帧里的操作数（按 模块:行）
local function frame(tag, n)
  R.ops = {}
  local c0 = os.clock()
  R.run(n / 30, 1 / 30)
  local wall = os.clock() - c0
  local ops = R.ops
  R.ops = nil
  local byMod, byLine, tot = {}, {}, 0
  for key, cnt in pairs(ops) do
    -- 键：哪一边 \t 操作 \t 文件:行
    local side, what, where = key:match("^([^\t]*)\t([^\t]*)\t(.*)$")
    what = what or key
    if side == "client" and not what:match("bytes") and not what:match("remote") and not what:match("Get") and not what:match("ray") then
      local mod = where and where:match("^([%w_]+)") or "?"
      byMod[mod] = (byMod[mod] or 0) + cnt
      byLine[#byLine + 1] = { what .. "  @" .. tostring(where), cnt }
      tot = tot + cnt
    end
  end
  local mods = {}
  for m, c in pairs(byMod) do mods[#mods + 1] = { m, c } end
  table.sort(mods, function(a, b) return a[2] > b[2] end)
  table.sort(byLine, function(a, b) return a[2] > b[2] end)
  local parts = {}
  for i = 1, math.min(6, #mods) do parts[#parts + 1] = mods[i][1] .. " " .. mods[i][2] end
  print(string.format("  %s（%d 帧，模拟器 CPU %.2f 秒）：客户端动了 %d 次——%s", tag, n, wall, tot, table.concat(parts, "、")))
  for i = 1, math.min(6, #byLine) do print(string.format("      %6d  %s", byLine[i][2], byLine[i][1])) end
  return tot, byMod
end
-- 景物那一步自己花了多少（模拟器的 CPU，比真机慢一个量级：只看倍数）、算了多少格
local scT, scN, scMax = 0, 0, 0
do
  local f0 = C.stepScenery
  C.stepScenery = function(dt)
    local c0 = os.clock()
    f0(dt)
    local d = os.clock() - c0
    scT, scN = scT + d, scN + 1
    if d > scMax then scMax = d end
  end
end
local function scSay(tag)
  local st = C.sceneryStats or {}
  print(string.format("    景物（%s）：%d 次共 %.1f 毫秒、单次最长 %.1f 毫秒；格子 %s、算格子累计 %.1f 毫秒、摆着 %s 件",
    tag, scN, scT * 1000, scMax * 1000, tostring(st.cells), st.genMs or 0, tostring(st.live)))
  scT, scN, scMax = 0, 0, 0
end
frame("不动的时候", 10)
scSay("不动")
pos = pos + V3(0, 0, -JUMP)
put()
local t1, m1 = frame(string.format("跳 %d 格的那一帧", JUMP), 1)
scSay("跳的那一帧")
local t2 = frame("之后 30 帧", 30)
scSay("之后 30 帧")
-- 贴着地跳（离地 60 格：景物、碎石的圈都在）
pos = V3(600, (C.Map.height(600, 2000)) + 60, 2000)
put()
frame("挪到交战区里离地 60 格", 1)
scSay("落到地面那一帧")
frame("之后 60 帧", 60)
scSay("之后 60 帧")
pos = pos + V3(JUMP, 0, 0)
pos = V3(pos.X, (C.Map.height(pos.X, pos.Z)) + 60, pos.Z)
put()
frame(string.format("贴地横着跳 %d 格的那一帧", JUMP), 1)
scSay("贴地跳的那一帧")
frame("之后 60 帧", 60)
scSay("之后 60 帧")
local s1 = C.hoggarFarStats()
print(string.format("  跳完 31 帧：远处地形排着 %d、零件 %d、最细第 %d 圈", s1.queue, s1.parts, s1.act))
local errs = R.errors or {}
check(#errs == 0, "没有报错（" .. #errs .. "）" .. (errs[1] and ("：" .. tostring(errs[1]):sub(1, 400)) or ""))
if T.fails > 0 then TEST_CODE = 1 end
print(T.fails == 0 and "全部通过" or ("不对 " .. T.fails .. " 条"))

-- 视距（用户 11-29「我能不能把视距调整到能看到远方的细节但是不卡」）：python3 tools/mock/run.py tools/mock/viewdist.lua
--   雪山谷里往远处看，设置里的「视距」：
--   ① 默认「远」（G.viewDist = 4500）：远景层（Scenery.lua）把 D.far 以外、4500 格以内的冬季树摆成轮廓片（_p）
--   ② 远景摆的跟近处格子系统摆的不重复（D.far 以内的归近处；远景只摆 D.far 以外的）；都在视距以内
--   ③「很远」摆得更多、更远；「标准」一棵都不摆（跟以前一样）
--   ④ 不卡：镜头一直挪（每次更新都要重算），远景开着时一次 stepScenery 多花多少（模拟器比真 Luau 慢几倍，看相对的）
--   ⑤ 镜头飞到别处再回来：对象池复用，零件不越造越多
local T = dofile(MOCK_DIR .. "/common.lua")
local R, V3, CF = T.R, T.V3, T.CF
local check = T.check

local G = T.boot()
G.fortsHold = true
G.aiVehOff = true
T.runUntil(function() return G.worldReady end, 900)
local me = T.join("P1", 8703, true)
local C = T.C
local Map = G.Map
local cam = R.workspace.CurrentCamera
check(Map.TREES ~= nil and #Map.TREES > 1000, "这张图有树：" .. tostring(Map.TREES and #Map.TREES))
-- 远景层只摆冬季树的轮廓片（Scenery.lua farIndex：kind == "winter"）。12-01 雪山图删了，阿哈加尔的仙人掌 / 枯树没有这一层
--   （D.far 以外不画；开镜放大看的那一片照旧由近处的格子系统画）：这张图没有冬季树时，下面只查「一棵都不摆、不报错、不多花时间」
local SM = R.require(R.services.ReplicatedStorage:FindFirstChild("SceneryMeta"))
local nWinter = 0
for _, t in pairs(Map.TREES) do
  local m = type(t) == "table" and t.k and SM[t.k]
  if m and m.kind == "winter" then nWinter = nWinter + 1 end
end
local HAS_FAR = nWinter > 0
if not HAS_FAR then print("  （这张图没有冬季树：远景层不摆东西）") end
check(C.viewDist == 4500, "设置里视距默认「远」：" .. tostring(C.viewDist))

local P0 = V3(0, 0, 0)
local function camAt(x, z)
  local h = Map.height(x, z)
  return CF(x, h + 40, z)
end
-- 跑到远景摆满（一次最多摆 500 棵）
local function settle(cf)
  local n0 = -1
  for _ = 1, 40 do
    R.as("client", function()
      cam.CFrame = cf
      C.stepScenery(0.6)
    end)
    local n = C.sceneryFar()
    if n == n0 then break end
    n0 = n
  end
  return (C.sceneryFar())
end
local function farTrees()
  local list = {}
  for _, t in pairs(Map.TREES) do if t.finst then list[#list + 1] = t end end
  return list
end

print("① 默认「远」")
local cf0 = camAt(P0.X, P0.Z)
local nFar = settle(cf0)
local D = C.sceneryDist
print(string.format("  近处画到 %.0f 格；远景摆了 %d 棵", D.far, nFar))
if HAS_FAR then check(nFar > 200, "远景摆上了：" .. nFar .. " 棵") else check(nFar == 0, "没有冬季树：远景一棵不摆（" .. nFar .. "）") end

print("② 不重复、都在视距以内")
local dup, tooNear, tooFar = 0, 0, 0
local cp = cf0.Position
local R0 = C.viewDist
for _, t in ipairs(farTrees()) do
  if t.inst then dup = dup + 1 end
  local dx, dz, dy = t.x - cp.X, t.z - cp.Z, (t.y - cp.Y) * 0.5
  local d = math.sqrt(dx * dx + dz * dz + dy * dy)
  if d < D.far - 1 then tooNear = tooNear + 1 end
  if math.sqrt(dx * dx + dz * dz) > R0 + 512 * 1.5 then tooFar = tooFar + 1 end
end
check(dup == 0, "远景跟近处的不重复（同一棵两份：" .. dup .. "）")
check(tooNear == 0, "远景只摆 D.far 以外的（近了的：" .. tooNear .. "）")
check(tooFar == 0, "都在视距以内（远了的：" .. tooFar .. "）")

print("③ 很远 / 标准")
C.viewDist = 9000
local nMax = settle(cf0)
if HAS_FAR then check(nMax > nFar, string.format("「很远」摆得更多：%d 棵（远 %d）", nMax, nFar)) else check(nMax == 0, "「很远」也不摆（" .. nMax .. "）") end
C.viewDist = 0
local nStd = settle(cf0)
check(nStd == 0, "「标准」不摆远景：" .. nStd .. " 棵")

print("④ 不卡：镜头一直挪，一次 stepScenery 多久")
local function timeMoving(view)
  C.viewDist = view
  settle(cf0)
  local t0, n = os.clock(), 0
  for i = 1, 30 do
    local cf = camAt(P0.X + i * 60, P0.Z)   -- 每次挪 60 格：近处、远景都要重算
    R.as("client", function()
      cam.CFrame = cf
      C.stepScenery(0.6)
    end)
    n = n + 1
  end
  return (os.clock() - t0) / n * 1000
end
local msStd = timeMoving(0)
local msFar = timeMoving(4500)
local msMax = timeMoving(9000)
print(string.format("  模拟器里一次：标准 %.1f 毫秒、远 %.1f 毫秒、很远 %.1f 毫秒（每 0.3～0.5 秒或者挪了几十格才一次）", msStd, msFar, msMax))
check(msFar < msStd + 25, string.format("「远」多花的不多：%.1f 毫秒（模拟器）", msFar - msStd))

print("⑤ 飞走再回来：零件不越造越多")
C.viewDist = 4500
settle(cf0)
local made0 = C.sceneryStats.made
settle(camAt(P0.X + 3000, P0.Z + 6000))
settle(cf0)
settle(camAt(P0.X + 3000, P0.Z + 6000))
settle(cf0)
local made1 = C.sceneryStats.made
if HAS_FAR then
  check(made1 - made0 < nFar * 0.5, string.format("对象池复用：来回两趟多造了 %d 组零件（远景 %d 棵）", made1 - made0, nFar))
else
  -- 没有远景层：只看近处的格子系统来回两趟以后不再多造（第三趟、第四趟和前两趟摆的是同样的树）
  settle(camAt(P0.X + 3000, P0.Z + 6000))
  settle(cf0)
  local made2 = C.sceneryStats.made
  check(made2 - made1 <= 4, string.format("对象池复用：前两趟造了 %d 组，再来一趟只多造 %d 组", made1 - made0, made2 - made1))
end
check(#R.errors == 0, "没有报错：" .. table.concat(R.errors, " | ", 1, math.min(#R.errors, 3)))
T.summary()

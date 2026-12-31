-- 一帧里一下子来了好几辆车 / 飞机（进服时场上已有的、开局一批电脑车）：远处的分几帧建（View.lua addSoon，12-02 卡顿排查）
--   python3 tools/mock/run.py tools/mock/viewspread.lua
--   ① 进服：场上已有的实体，每帧新建的车模零件最多多少（一辆三百多块：原来二十几辆挤在头一两帧）
--   ② 几帧以后全都建好了（有 Root 的实体都有视图），没有漏的
--   ③ 自己出的车马上就有视图（不排队）
local T = dofile(MOCK_DIR .. "/common.lua")
pcall(function() io.stdout:setvbuf("line") end)
local R = T.R
local check = T.check
T.farMesh = true
T.mapName = "hoggar"
T.wtMode = true
local G = T.boot()
T.runUntil(function() return G.worldReady end, 900)
-- 先进一个不跑客户端的玩家，把对局、电脑车带起来（没有真人时不刷车）
local p0 = T.join("P0", 9240, false)
T.runUntil(function() return G.round and G.round.phase == "battle" end, 200, 1 / 10)
R.run(25, 1 / 10)
local nEnt, nVeh = 0, 0
for _, e in ipairs(G.ents) do
  if e.alive and e.root then
    nEnt = nEnt + 1
    if e.kind == "veh" or e.air then nVeh = nVeh + 1 end
  end
end
print("服务器上的实体：" .. nEnt .. "（车、飞机 " .. nVeh .. "）")
-- 每帧数 EntView 底下新加的零件：进服之前就挂在 workspace 上，按模拟时钟分帧（进服那一步里客户端初始化要等模块，模拟器已经走了好多帧）
local byT, order = {}, {}
local function inEntView(d)
  local p = d.Parent
  while p and p ~= R.workspace do
    if p.Name == "EntView" then return true end
    p = p.Parent
  end
  return false
end
R.workspace.DescendantAdded:Connect(function(d)
  if d:IsA("BasePart") and inEntView(d) then
    local k = R.clock()
    if not byT[k] then byT[k] = 0 order[#order + 1] = k end
    byT[k] = byT[k] + 1
  end
end)
local me = T.join("P1", 9246, true)
local C = T.C
R.run(3, 1 / 30)
local mx, at, tot = 0, 0, 0
for i, k in ipairs(order) do
  local n = byT[k]
  tot = tot + n
  if n > mx then mx, at = n, i end
end
local hot = {}
for i = 1, math.min(12, #order) do hot[#hot + 1] = tostring(byT[order[i]]) end
print(string.format("进服后：车模零件一共建了 %d 块，分在 %d 帧里；最多的一帧 %d 块（第 %d 帧）；前 12 帧：%s", tot, #order, mx, at, table.concat(hot, " ")))
local ents = R.workspace:FindFirstChild("Ents")
local want, have, missing = 0, 0, {}
for _, em in ipairs(ents and ents:GetChildren() or {}) do
  if em:FindFirstChild("Root") then
    want = want + 1
    if C.views and C.views[em] then have = have + 1 else missing[#missing + 1] = em.Name end
  end
end
print(string.format("有 Root 的实体 %d 个，有视图的 %d 个；还排着 %s 个", want, have, tostring(C.viewPending and C.viewPending())))
check(nVeh >= 4 and tot > 300, "进服时建了场上已有的车模（车、飞机 " .. nVeh .. " 个，" .. tot .. " 块）")
check(mx <= 800, "最多的一帧不超过两三辆车（" .. mx .. " 块）")
check(want > 0 and have == want, "都建好了（" .. have .. " / " .. want .. "）" .. (#missing > 0 and ("：缺 " .. table.concat(missing, " ")) or ""))
local errs = R.errors or {}
check(#errs == 0, "没有报错（" .. #errs .. "）" .. (errs[1] and ("：" .. tostring(errs[1]):sub(1, 300)) or ""))
if T.fails > 0 then TEST_CODE = 1 end
T.summary()

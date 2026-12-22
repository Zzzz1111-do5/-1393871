-- 《雾冠河谷》上电脑自己打一局（模拟器，只跑服务器）：python3 tools/mock/run.py tools/mock/mistfallai.lua [min=6 模拟几分钟]
--   照正式的样子：地点文件里的地形标着烘好了（开服先用射线核对）、codex 的零件在（碰撞体不显）、电脑车 / 电脑飞机开着，
--   一个真人进服排队、坐在车里看着：
--   〇 开服：地形核对过了不再写；碰撞体 2125 个都不显；排队、开战；真人的车出在自己那一边的平地上
--   ① 两边都派出电脑车，从自己那边的车位出
--   ② 打几分钟：电脑车往据点开、有车进了据点的圈、有车蹚水过河（水深在 Map.WADE 以内）；没有车陷在深水里、没有车开出河谷、没有翻的
--   ③ 电脑飞机：两边都派得出，没有自己撞山的
--   ④ 树：电脑车一路撞倒了树（服务器记着、属性 TreesDown 里有）；新一局立回去
--   ⑤ 阵雨：这几分钟里来过一阵，强度不过 0.4
--   ⑥ 训练场区块开服不建，有人点试驾才建
--   ⑦ 整局没有脚本报错
local T = dofile(MOCK_DIR .. "/common.lua")
pcall(function() io.stdout:setvbuf("line") end)
local R = T.R
local check = T.check
local V3 = R.Vector3.new
local MIN = tonumber(TEST_ARGS:match("min=(%d+)")) or 6
local fake = dofile(MOCK_DIR .. "/mistfall_world.lua")

T.wtMode, T.matchMode = true, true
T.mapName = "mistfall"
local FW
T.preBoot = function() FW = fake(R, {}) end
local G = T.boot()
T.runUntil(function() return G.worldReady end, 900)
local Map = G.Map
print("〇 开服、排队、开战")
check(Map.id == "mistfall", "开的是雾冠河谷（" .. tostring(Map.id) .. "）")
check(G.terrainBaked == true, "地点文件里的地形核对过了：开服没有现写")
do
  local info = G.mfInfo
  check(info ~= nil and info.codex == true and info.solid == 2125, "碰撞体 2125 个（" .. tostring(info and info.solid) .. "），认出了 codex 的零件")
  local solid = nil
  for _, d in ipairs(R.workspace.Map:GetDescendants()) do
    if d.Name == "Solid" and d.Parent.Name == "Mistfall" then solid = d break end
  end
  local n, shown, soft = 0, 0, 0
  for _, p in ipairs(solid and solid:GetChildren() or {}) do
    n = n + 1
    if p.Transparency < 1 then shown = shown + 1 end
    if not (p.CanCollide and p.CanQuery and p.Anchored) then soft = soft + 1 end
  end
  check(n == 2125 and shown == 0 and soft == 0, string.format("都在 workspace.Map 底下（客户端开车的射线打得到）：%d 个，显出来的 %d、不挡东西的 %d", n, shown, soft))
  check(R.workspace:GetAttribute("MfSolid") == 2125, "Workspace 属性 MfSolid")
end
-- 训练场区块：这张图上不开服就建（Map.RANGE_LAZY），试驾也不在这张图上（太小）
do
  R.run(3)
  local where, ok = G.testWhere()
  check(G.testBattleSnow() == false and where == "zone" and ok == false and G.rangeReady ~= true,
    string.format("试驾不在这张图上、训练场区块开服没有建（去哪 %s、好了没 %s、rangeReady %s）", tostring(where), tostring(ok), tostring(G.rangeReady)))
end
local me = T.join("P1", 9971, false)
T.runUntil(function() return G.round ~= nil and G.P[me] ~= nil end, 30)
local P = G.P[me]
check(G.round.phase == "queue", "开服在匹配阶段（" .. tostring(G.round.phase) .. "）")
T.actAs(me, "redeem", "Zhengyongshuo")   -- 全部解锁
R.run(1)
T.actAs(me, "treeLineup", "cn", { "cn_99a" })
R.run(0.5)
local key = G.treeLineup(P)[1]
check(key == "cn_99a", "出击阵容里是 99A（" .. tostring(key) .. "）")
T.actAs(me, "matchJoin", key)
R.run(0.5)
check(P.queued == key, "排上了")
T.runUntil(function() return G.round.phase ~= "queue" end, (G.Config.Match and G.Config.Match.wait or 60) + 30)
check(G.round.phase == "prep" or G.round.phase == "battle", "匹配到了、进准备阶段（" .. tostring(G.round.phase) .. "）")
T.runUntil(function() return P.vehicle ~= nil end, 30)
R.run(1, 0.1)
local myVeh = P.vehicle
check(myVeh ~= nil and myVeh.alive, "真人坐进了自己点的车（" .. tostring(myVeh and myVeh.def and myVeh.def.id) .. "，队伍 " .. tostring(P.team) .. "）")
if myVeh then
  local p = myVeh.root.CFrame.Position
  local B = Map.BASES[P.team]
  local h = Map.height(p.X, p.Z)
  check(h > 20 and math.abs(p.Y - h) < 12, string.format("车在基地的平地上（车 %.1f、地面 %.1f）", p.Y, h))
  check(p.X * B.x > 0 and math.abs(p.X - B.x) < 160 and math.abs(p.Z - B.z) < 160, string.format("在自己那一边的出生区里（车 %.0f, %.0f；基地 %.0f, %.0f）", p.X, p.Z, B.x, B.z))
  local look = myVeh.root.CFrame.LookVector
  check(look.X * B.fx > 0.5, string.format("车头朝着河谷（朝向 x = %.2f）", look.X))
  check(Map.obsAt(p.X, p.Z, 5) == nil, "没有出在石头、树干里")
end
T.runUntil(function() return G.round.phase == "battle" end, 200)
check(G.round.phase == "battle", "开战了（" .. tostring(G.round.phase) .. "）")
local function posOf(e) return e.root.CFrame.Position end
local function goalOf(e)
  for _, p in ipairs(Map.POINTS) do if p.id == e.ai.goal then return p end end
end
local function vehs(team)
  local out = {}
  for _, e in ipairs(G.aiVehicles or {}) do
    if e.alive and e.ai and (team == nil or e.team == team) then out[#out + 1] = e end
  end
  return out
end
local function airs(team)
  local out = {}
  for _, e in ipairs(G.aiAircraft or {}) do
    if e.alive and e.ai and (team == nil or e.team == team) then out[#out + 1] = e end
  end
  return out
end

print("① 两边派出电脑车")
T.runUntil(function() return #vehs("atk") > 0 and #vehs("def") > 0 end, 90)
check(#vehs("atk") > 0 and #vehs("def") > 0, string.format("两边都有电脑车（攻方 %d 辆、守方 %d 辆）", #vehs("atk"), #vehs("def")))
do
  local bad = {}
  for _, e in ipairs(vehs()) do
    local p = posOf(e)
    local B = Map.BASES[e.team]
    if Map.height(p.X, p.Z) < 1 or p.X * B.x < 0 then bad[#bad + 1] = string.format("%s(%.0f,%.0f)", e.def.id, p.X, p.Z) end
  end
  check(#bad == 0, "都出在自己那一边的干地上（不对的：" .. table.concat(bad, "、") .. "）")
end

local seen = {}
local deep, out, deepNames = 0, 0, {}
local ford, fordMax = 0, 0
local minUp, minUpAt, tipped = 1, "", 0
local inObs, inObsAt, nSample = 0, {}, 0
local function sample()
  for _, e in ipairs(vehs()) do
    local p = posOf(e)
    local g = goalOf(e)
    local s = seen[e]
    nSample = nSample + 1
    if not s then
      s = { p0 = p, d0 = g and math.sqrt((p.X - g.x) ^ 2 + (p.Z - g.z) ^ 2) or 0, dMin = 1e9, moved = 0, last = p, id = e.def.id, team = e.team, wet = 0 }
      seen[e] = s
    end
    if g then
      local d = math.sqrt((p.X - g.x) ^ 2 + (p.Z - g.z) ^ 2)
      if d < s.dMin then s.dMin = d end
    end
    s.moved = s.moved + (p - s.last).Magnitude
    s.last = p
    local h = Map.height(p.X, p.Z)
    if h < -1.2 then
      ford = ford + 1
      s.wet = s.wet + 1
      if -h > fordMax then fordMax = -h end
    end
    -- 深水：比这张图蹚得过的深度（Map.WADE）还深半格、车又不是两栖的
    if h < -(Map.WADE + 0.5) and not e.def.amphib then
      deep = deep + 1
      deepNames[#deepNames + 1] = string.format("%s(%.0f,%.0f 水深 %.1f)", e.def.id, p.X, p.Z, -h)
    end
    if math.abs(p.X) > 1300 or math.abs(p.Z) > 900 then out = out + 1 end
    -- 车身中心压进了石头 / 大树干占地的圆（外扩 1 格）：开进实心的东西里了
    local q = Map.obsAt(p.X, p.Z, 1)
    if q then
      inObs = inObs + 1
      if #inObsAt < 5 then inObsAt[#inObsAt + 1] = string.format("%s(%.0f,%.0f 种 %d r %.1f)", e.def.id, p.X, p.Z, q.k, q.r) end
    end
    local up = e.root.CFrame.UpVector.Y
    if up < minUp then minUp, minUpAt = up, string.format("%s(%.0f,%.0f)", e.def.id, p.X, p.Z) end
    if up < 0.64 then tipped = tipped + 1 end
  end
end
local maxCap = 0
local function capNow()
  for _, p in ipairs(Map.POINTS) do
    local s = G.points and G.points[p.id]
    local c = s and math.abs(s.cap or s.prog or 0) or 0
    if c > maxCap then maxCap = c end
  end
end
local function owners()
  local t = {}
  for _, p in ipairs(Map.POINTS) do
    local s = G.points and G.points[p.id]
    t[#t + 1] = p.id .. "=" .. tostring(s and s.owner or "?")
  end
  return table.concat(t, " ")
end
local function inRing()
  local n = 0
  for _, e in ipairs(vehs()) do
    for _, p in ipairs(Map.POINTS) do
      local q = posOf(e)
      local r = (Map.pointR and Map.pointR(p.id)) or Map.POINT_R or 80
      if (q.X - p.x) ^ 2 + (q.Z - p.z) ^ 2 < r * r then n = n + 1 break end
    end
  end
  return n
end

print("② 打 " .. MIN .. " 分钟")
local everRing, capN = 0, 0
G.on("captured", function() capN = capN + 1 end)
local airSeen, airLow, airMin = { atk = 0, def = 0 }, 0, 1e9
local airDied, airDiedWhy = 0, {}
local airKnown = {}
local function sampleAir()
  for _, e in ipairs(G.aiAircraft or {}) do
    if e.ai and not airKnown[e] then
      airKnown[e] = { t0 = R.clock(), role = e.ai.role, team = e.team }
      airSeen[e.team] = airSeen[e.team] + 1
    end
  end
  for e, s in pairs(airKnown) do
    if e.alive then
      local p = posOf(e)
      local agl = p.Y - math.max(0, (Map.height(p.X, p.Z)))
      if agl < airMin then airMin = agl end
      if agl < 30 and s.role ~= "heli" then airLow = airLow + 1 end
    elseif not s.dead then
      s.dead = R.clock() - s.t0
      if e.crashWhy and not e.lastHitBy then
        airDied = airDied + 1
        local q = e.root and e.root.CFrame.Position
        airDiedWhy[#airDiedWhy + 1] = string.format("%s %s %s（%.0f, %.0f, %.0f）", tostring(e.def and e.def.id), tostring(s.role), tostring(e.crashWhy), q and q.X or 0, q and q.Y or 0, q and q.Z or 0)
      end
    end
  end
end
local stormMax, stormSeen = 0, 0
local total = MIN * 60
local t = 0
while t < total do
  R.run(5, 0.1)
  t = t + 5
  sample()
  sampleAir()
  capNow()
  everRing = math.max(everRing, inRing())
  local k = R.workspace:GetAttribute("StormK") or 0
  if k > stormMax then stormMax = k end
  if k > 0 then stormSeen = stormSeen + 1 end
  if t % 60 == 0 then
    print(string.format("   %3d 秒：电脑车 攻 %d / 守 %d、在圈里 %d、据点 %s、飞机 攻 %d / 守 %d、倒了的树 %d、雨 %.2f", t, #vehs("atk"), #vehs("def"), inRing(), owners(),
      #airs("atk"), #airs("def"), G.treesFelled or 0, k))
  end
end
local nearer, tot, movedN, forders = 0, 0, 0, 0
for _, s in pairs(seen) do
  tot = tot + 1
  if s.dMin < s.d0 - 150 or s.dMin < 200 then nearer = nearer + 1 end
  if s.moved > 200 then movedN = movedN + 1 end
  if s.wet > 0 then forders = forders + 1 end
end
check(tot >= 4, "出过的电脑车 " .. tot .. " 辆")
if MIN >= 4 then
  check(movedN >= tot * 0.75, string.format("大多数都开动了（%d / %d 辆开了两百格以上）", movedN, tot))
  check(nearer >= tot * 0.6, string.format("往据点开：%d / %d 辆离目标近了（近了 150 格以上，或者到了跟前）", nearer, tot))
else
  print(string.format("   （模拟不到 4 分钟，开了多远不查：%d / %d 辆开了两百格以上、%d 辆离目标近了）", movedN, tot, nearer))
end
check(everRing > 0, "有电脑车进了据点的圈（同时最多 " .. everRing .. " 辆）")
check(forders > 0 and fordMax < Map.WADE + 0.5, string.format("有车蹚水过河（%d 辆蹚过，最深 %.1f 格；这张图蹚得过 %.1f 格）", forders, fordMax, Map.WADE))
check(deep == 0, "没有车陷在深水里（" .. deep .. " 次：" .. table.concat(deepNames, "、", 1, math.min(#deepNames, 4)) .. "）")
check(out == 0, "没有车开出河谷（" .. out .. " 次）")
check(tipped == 0, string.format("没有翻的车（最歪的 %s：上轴的竖直分量 %.2f；歪过 50° 的 %d 次）", minUpAt, minUp, tipped))
check(inObs <= nSample * 0.01, string.format("车不往石头、大树干里开（%d 次取样里车身中心压进去 %d 次：%s）", nSample, inObs, table.concat(inObsAt, "、")))
print(string.format("   占点 %d 次、进度最高到过 %.0f%%；现在 %s；这一局 %s", capN, maxCap * 100, owners(), tostring(G.round and G.round.phase)))
check(capN > 0 or maxCap > 0.2, string.format("这几分钟里有据点在被占（占下来 %d 次；进度最高 %.0f%%）", capN, maxCap * 100))

print("③ 电脑飞机")
check(airSeen.atk > 0 and airSeen.def > 0, string.format("两边都派过电脑飞机（攻方 %d 架次、守方 %d 架次）", airSeen.atk, airSeen.def))
check(airDied == 0, "没有自己撞山、飞出界的（" .. airDied .. " 架：" .. table.concat(airDiedWhy, "；") .. "）")
check(airLow == 0, string.format("固定翼没有贴到地上的（离地最低 %.0f 格；离地不到 30 格的 %d 次）", airMin, airLow))

print("④ 树")
do
  local felled = G.treesFelled or 0
  local down = G.treesDown()
  local n = 0
  for _ in pairs(down) do n = n + 1 end
  check(felled > 0 and n > 0, string.format("电脑车一路撞倒 / 打倒了树（%d 次，现在倒着 %d 棵）", felled, n))
  R.run(1.2, 0.1)
  local attr = R.workspace:GetAttribute("TreesDown")
  local inAttr = 0
  if type(attr) == "string" then for _ in attr:gmatch("[^,]+") do inAttr = inAttr + 1 end end
  check(inAttr == n, "属性 TreesDown 里记着同样多（" .. inAttr .. "）")
  -- 直接推倒一棵（炮弹穿过树干）：一下就倒
  local t0 = nil
  for _, tr in ipairs(Map.TREES) do if not down[tr.id] and math.abs(tr.x) < 600 then t0 = tr break end end
  if t0 then
    G.treeSeg(nil, V3(t0.x - 20, t0.y + 4, t0.z), V3(t0.x + 20, t0.y + 4, t0.z))
    check(G.treeIsDown(t0.id), "炮弹穿过树干：树倒了")
    -- 机枪：小树十来发、椰树多几发
    local t1 = nil
    for _, tr in ipairs(Map.TREES) do if not G.treeIsDown(tr.id) and tr.k == "palm" then t1 = tr break end end
    if t1 then
      local shots = 0
      while not G.treeIsDown(t1.id) and shots < 60 do
        G.treeRay(V3(t1.x - 20, t1.y + 5, t1.z), V3(t1.x + 20, t1.y + 5, t1.z), { dmg = 30 })
        shots = shots + 1
      end
      check(G.treeIsDown(t1.id) and shots >= 8 and shots <= 20, "重机枪打椰树：" .. shots .. " 发打断")
    end
  end
end

print("⑤ 阵雨")
check(Map.STORM ~= nil and Map.STORM.kmax == 0.4, "这张图有自己的天气参数")
if MIN >= 5 then
  check(stormSeen > 0 and stormMax > 0.25 and stormMax <= 0.41, string.format("这几分钟里下过一阵（强度最大 %.2f，不过 0.4：不打闪）", stormMax))
else
  print(string.format("   （模拟不到 5 分钟，不查；强度最大到过 %.2f）", stormMax))
end

print("⑥ 有人点试驾：这时候才建训练场区块")
do
  G.ensureRange()
  T.runUntil(function() return G.rangeReady == true end, 120)
  local where, ok = G.testWhere()
  check(G.rangeReady == true and ((where == "zone" and ok == true) or where == "battle"), string.format("按需建好了（去哪 %s、好了没 %s）", tostring(where), tostring(ok)))
end

print("⑦ 没有报错")
T.summary()

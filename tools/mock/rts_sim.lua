-- 建国（模拟器）：电脑对电脑打一局（服务器推演，不开客户端）：python3 tools/mock/run.py tools/mock/rts_sim.lua [a=rush b=tech la=normal lb=normal seed=1 max=1500]
--   看：开局展开、造建筑、采矿运回、造兵、三分钟内交火、两边有伤亡、最后有一边赢（或到时间两边都还在）；没有脚本报错
local T = dofile(MOCK_DIR .. "/common.lua")
pcall(function() io.stdout:setvbuf("line") end)
local R = T.R
local check = T.check
T.rts = true
local G = T.boot()
local S = T.S
check(S ~= nil and S.newMatch ~= nil, "建国的服务器起来了")
if not S then T.summary() return end
S.noLoop = true
local A = TEST_ARGS:match("%f[%w]a=(%a+)") or "rush"
local B = TEST_ARGS:match("%f[%w]b=(%a+)") or "tech"
local LA = TEST_ARGS:match("%f[%w]la=(%a+)") or "normal"
local LB = TEST_ARGS:match("%f[%w]lb=(%a+)") or "normal"
local MAXT = tonumber(TEST_ARGS:match("max=(%d+)")) or 1500
local seed = tonumber(TEST_ARGS:match("seed=(%d+)")) or 1
local t0 = os.clock()
S.newMatch({ seed = seed, nations = {
  { name = "甲", camp = "west", ai = { persona = A, level = LA }, start = 1 },
  { name = "乙", camp = "east", ai = { persona = B, level = LB }, start = 2 },
} })
print(string.format("开局：%.2f 秒（模拟器）", os.clock() - t0))
check(S.phase == "play", "开局了")
local D = S.D
local firstFire, firstKill = nil, nil
local deployed = {}
local maxUnits = { 0, 0 }
local bldKinds = { {}, {} }
local stepT = 0
local lastLog = 0
local errs0 = #R.errors
while S.t < MAXT and S.phase == "play" do
  local c0 = os.clock()
  S.step(D.TICK)
  stepT = math.max(stepT, os.clock() - c0)
  for _, e in ipairs(S.events or {}) do end
  -- 第一次两国之间开火 / 打死
  if not firstFire then
    for _, s in ipairs(S.shots) do
      if s.t and s.t.owner and s.t.owner ~= 0 and s.by ~= s.t.owner then firstFire = S.t break end
    end
  end
  for nid = 1, 2 do
    local n = S.nations[nid]
    if not firstKill and n.stats.killed > 0 then firstKill = S.t end
    local cnt = 0
    for _, u in pairs(S.units) do if u.owner == nid then cnt = cnt + 1 end end
    if cnt > maxUnits[nid] then maxUnits[nid] = cnt end
    for _, b in pairs(S.blds) do
      if b.owner == nid then bldKinds[nid][b.key] = true end
      if b.owner == nid and b.key == "hq" then deployed[nid] = deployed[nid] or S.t end
    end
  end
  if S.t - lastLog >= 60 then
    lastLog = S.t
    local line = {}
    for nid = 1, 2 do
      local n = S.nations[nid]
      local nu, nb = 0, 0
      for _, u in pairs(S.units) do if u.owner == nid then nu = nu + 1 end end
      for _, b in pairs(S.blds) do if b.owner == nid then nb = nb + 1 end end
      line[#line + 1] = string.format("%s 钱 %d 电 %d/%d 人口 %d/%d 兵 %d 建筑 %d 采 %d 油 %d 杀 %d/%d 失 %d/%d", n.name, math.floor(n.credits), n.powUse, n.powProd, n.popUse, n.popCap,
        nu, nb, math.floor(n.stats.harvested), math.floor(n.stats.oil), n.stats.killed, n.stats.killedB, n.stats.lost, n.stats.lostB)
    end
    print(string.format("  %4.0f 秒  %s  |  %s", S.t, line[1], line[2]))
  end
end
print(string.format("打了 %.0f 秒（模拟器 %.1f 秒，最慢一步 %.1f 毫秒）；第一次交火 %s 秒、第一次打死 %s 秒", S.t, os.clock() - t0, stepT * 1000,
  tostring(firstFire and math.floor(firstFire) or "无"), tostring(firstKill and math.floor(firstKill) or "无")))
for nid = 1, 2 do
  local ks = {}
  for k in pairs(bldKinds[nid]) do ks[#ks + 1] = k end
  table.sort(ks)
  print(string.format("  %s：建过 %s；最多 %d 个单位", S.nations[nid].name, table.concat(ks, " "), maxUnits[nid]))
end
check(deployed[1] and deployed[2] and deployed[1] < 10 and deployed[2] < 10, "两边开局就展开了建设车")
check(S.nations[1].stats.harvested > 0 and S.nations[2].stats.harvested > 0, "两边都采到了矿（运回精炼厂换成钱）")
check(bldKinds[1].factory and bldKinds[2].factory and bldKinds[1].barracks and bldKinds[2].barracks, "两边都造了兵营、车辆厂")
check(firstFire and firstFire < 240, "四分钟内交火（" .. tostring(firstFire and math.floor(firstFire)) .. " 秒）")
check(S.nations[1].stats.killed + S.nations[2].stats.killed > 5, "两边都有伤亡")
check(S.phase == "over" or S.t >= MAXT, "打完了（" .. (S.phase == "over" and ("赢的是 " .. tostring(S.winner)) or "到时间") .. "）")
check(#R.errors == errs0, "没有脚本报错" .. ((#R.errors > errs0) and ("：" .. tostring(R.errors[errs0 + 1])) or ""))
T.summary()

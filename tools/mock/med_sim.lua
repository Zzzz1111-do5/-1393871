-- 铁冠（模拟器）：电脑对电脑打一场（只跑服务器推演）：python3 tools/mock/run.py tools/mock/med_sim.lua [seed=1 size=2 max=900]
--   看：两边布好阵、开打、弓手放箭有人中箭、近战有攻击 / 命中 / 格挡 / 死亡、冲锋撞倒、有兵团溃逃、最后分出胜负；快照编码长度对；没有脚本报错
local T = dofile(MOCK_DIR .. "/common.lua")
pcall(function() io.stdout:setvbuf("line") end)
local R = T.R
local check = T.check
T.med = true
local G = T.boot()
local S = T.S
check(S ~= nil and S.newBattle ~= nil, "铁冠的服务器起来了")
if not S then T.summary() return end
S.noLoop = true
local seed = tonumber(TEST_ARGS:match("seed=(%d+)")) or 1
local size = tonumber(TEST_ARGS:match("size=(%d+)")) or 2
local MAXT = tonumber(TEST_ARGS:match("max=(%d+)")) or 900
local D = S.D
S.lobby.size = size
S.lobby.seed = seed
S.lobby.side = 1
S.startBattle()
check(S.phase == "deploy", "进了布阵")
local n1, n2 = 0, 0
for _, u in ipairs(S.units) do if u.side == 1 then n1 = n1 + u.n0 else n2 = n2 + u.n0 end end
print(string.format("兵力：一方 %d 人、二方 %d 人，兵团 %d 个，士兵 %d 个", n1, n2, #S.units, #S.soldiers))
check(#S.units == #D.ARMY * 2, "两边各 " .. #D.ARMY .. " 个兵团")
-- 两边都是电脑：布阵阶段直接点开战
S.ready[1], S.ready[2] = true, true
S.step(D.TICK)
check(S.phase == "battle", "开打了")
local counts = {}
local first = {}
local worst = 0
local lastLog = 0
local errs0 = #R.errors
local t0 = os.clock()
while S.phase == "battle" and S.t < MAXT do
  local c0 = os.clock()
  S.step(D.TICK)
  local dt = os.clock() - c0
  if dt > worst then worst = dt end
  if math.floor(S.t * 10 + 0.5) % 10 == 0 then
    S.aiStep(1, 2)
    S.aiStep(2, 2)
  end
  for _, e in ipairs(S.ev) do
    counts[e.k] = (counts[e.k] or 0) + 1
    if not first[e.k] then first[e.k] = S.t end
  end
  S.ev = {}
  if S.t - lastLog >= 60 then
    lastLog = S.t
    local line = {}
    for side = 1, 2 do
      local alive, rout = 0, 0
      for _, u in ipairs(S.units) do
        if u.side == side then
          alive = alive + u.alive
          if u.state == "rout" then rout = rout + 1 end
        end
      end
      line[#line + 1] = string.format("%d 方活 %d 溃 %d", side, alive, rout)
    end
    print(string.format("  t=%4d 秒  %s  事件 atk %d hit %d blk %d die %d arr %d", math.floor(S.t), table.concat(line, "  "),
      counts.atk or 0, counts.hit or 0, counts.blk or 0, counts.die or 0, counts.arr or 0))
  end
end
print(string.format("模拟用了 %.1f 秒（CPU），一步最慢 %.1f 毫秒", os.clock() - t0, worst * 1000))
for k, v in pairs(first) do print(string.format("  第一次 %s：%.1f 秒（共 %d）", k, v, counts[k])) end
check((counts.arr or 0) > 50, "弓手放了箭（" .. tostring(counts.arr) .. "）")
check((counts.ahit or 0) > 5, "有人中箭（" .. tostring(counts.ahit) .. "）")
check((counts.atk or 0) > 100, "近战出手（" .. tostring(counts.atk) .. "）")
check((counts.blk or 0) > 20 and (counts.hit or 0) > 20, "有挡住的、有砍中的")
check((counts.die or 0) > 50, "有人战死（" .. tostring(counts.die) .. "）")
check((counts.rout or 0) >= 1, "有兵团溃逃（" .. tostring(counts.rout) .. "）")
check(S.phase == "over" and S.winner ~= nil, "分出胜负（" .. tostring(S.winner) .. "，" .. math.floor(S.t) .. " 秒）")
check(worst < 0.25, "一步推演不超过 250 毫秒（模拟器，Lua 5.4 比 Roblox 慢）")
local sol, uni = S.snapshot()
local dots = select(2, sol:gsub("%.", ""))
local livePart = #sol - dots
check(livePart % 9 == 0, "快照：活人每个 9 个字符（" .. #sol .. " 字符，死的 " .. dots .. "）")
check(#uni == #S.units * 7, "快照：兵团每个 7 个字符")
check(#R.errors == errs0, "没有脚本报错" .. ((#R.errors > errs0) and ("：" .. tostring(R.errors[errs0 + 1])) or ""))
T.summary()

-- 沙盘建国（模拟器）：电脑会不会打穿——第八十三包（电脑对电脑原来二十五分钟一座建筑都拆不掉）：
--   python3 tools/mock/run.py tools/mock/rts_ai.lua [a=tech b=rush la=hard lb=easy seed=5 max=1500]
--   （默认困难的科技型对简单的猛攻型：该一边倒、十五分钟左右打完；推演里有随机数，每回打法不完全一样——
--    势均力敌的两家（两个普通）二十五分钟里拆几座到二十几座都有，不拿来卡测试）
--   最后单独摆一幕「炮兵拔塔」：一队带两门迫击炮，前面一座敌人的机枪堡（侦察车看得见），迫击炮要站在机枪堡够不着的地方点名打它
--   看：① 队伍的目标从来不是「不再是敌人的」东西（敌人的油井打光了血变回中立，原来整队守在那儿不走）
--       ② 卡住的队伍会换目标（不会一个地方站几分钟）③ 打掉对面的建筑（至少五座）④ 后一波去跟前一波会合 ⑤ 炮兵点名打防御塔 ⑥ 没有脚本报错
local T = dofile(MOCK_DIR .. "/common.lua")
pcall(function() io.stdout:setvbuf("line") end)
local R = T.R
local check = T.check
T.rts = true
local G = T.boot()
local S = T.S
check(S ~= nil and S.newMatch ~= nil, "沙盘建国的服务器起来了")
if not S then T.summary() return end
S.noLoop = true
local A = TEST_ARGS:match("%f[%w]a=(%a+)") or "tech"
local B = TEST_ARGS:match("%f[%w]b=(%a+)") or "rush"
local LA = TEST_ARGS:match("%f[%w]la=(%a+)") or "hard"
local LB = TEST_ARGS:match("%f[%w]lb=(%a+)") or "easy"
local MAXT = tonumber(TEST_ARGS:match("max=(%d+)")) or 1500
local seed = tonumber(TEST_ARGS:match("seed=(%d+)")) or 5
S.newMatch({ seed = seed, nations = {
  { name = "甲", camp = "west", ai = { persona = A, level = LA }, start = 1 },
  { name = "乙", camp = "east", ai = { persona = B, level = LB }, start = 2 },
} })
local D = S.D
local errs0 = #R.errors
local badTgt, badT = 0, nil
local stuckMax = 0
local stuckWho = nil
local merged, sieged = 0, 0
local bldsLost = { 0, 0 }
local lastB = { {}, {} }
local seenN = {}   -- 队伍 → 上次看到的人数（变多 = 有新一波并进来）
local still = {}   -- 队伍 → { x, z, t }：多久没挪地方
while S.t < MAXT and S.phase == "play" do
  S.step(D.TICK)
  for nid = 1, 2 do
    local n = S.nations[nid]
    local st = n.aist
    if st then
      for _, g in ipairs(st.groups) do
        local t = g.tgt
        if t and not t.dead and not S.enemy(nid, t.owner) then
          -- 换目标的检查一秒左右一回（电脑一秒多想一次）：同一个目标连着三秒都还不是敌人的才算错
          g._badSince = g._badSince or S.t
          if S.t - g._badSince > 3 then badTgt = badTgt + 1 badT = badT or S.t end
        else
          g._badSince = nil
        end
        local c, cx, cz = 0, 0, 0
        for _, u in ipairs(g.units) do if not u.dead then c = c + 1 cx = cx + u.x cz = cz + u.z end end
        if (seenN[g] or c) < c then merged = merged + 1 end
        seenN[g] = c
        if c > 0 and g.state == "attack" then
          cx, cz = cx / c, cz / c
          local s0 = still[g]
          if not s0 or (cx - s0[1]) ^ 2 + (cz - s0[2]) ^ 2 > 30 * 30 then
            still[g] = { cx, cz, S.t }
          else
            -- 原地不动、也没人开火的时长
            local fired = false
            for _, u in ipairs(g.units) do if not u.dead and S.t - (u.fireT or -99) < 8 then fired = true break end end
            if fired then s0[3] = S.t end
            if S.t - s0[3] > stuckMax then
              stuckMax = S.t - s0[3]
              local ks = {}
              for _, u in ipairs(g.units) do if not u.dead then ks[#ks + 1] = u.key end end
              stuckWho = string.format("%s 的一队 %s，在 (%d, %d)，目标 %s", S.nations[nid].name, table.concat(ks, " "), math.floor(cx), math.floor(cz),
                g.tgt and tostring(g.tgt.key) or "无")
            end
          end
        end
        for _, u in ipairs(g.units) do
          local o = u.order
          if not u.dead and o and o.k == "attack" and o.t and o.t.def and o.t.def.w and (o.t.def.weapons or o.t.def.garrison) then
            for _, wk in ipairs(u.def.weapons or {}) do
              local w = D.W[wk]
              if w and w.arc and w.ground then sieged = sieged + 1 break end
            end
          end
        end
      end
    end
    local now = {}
    for _, b in ipairs(S.blist) do if b.owner == nid and not b.dead then now[b] = true end end
    for b in pairs(lastB[nid]) do if not now[b] and b.dead then bldsLost[nid] = bldsLost[nid] + 1 end end
    lastB[nid] = now
  end
end
print(string.format("打了 %.0f 秒（%s）；拆掉的建筑：甲 %d、乙 %d；有新一波并进去 %d 次；炮兵点名打塔 %d 次（单位·步）；队伍原地不动、没人开火最长 %.0f 秒",
  S.t, S.phase == "over" and ("赢的是 " .. tostring(S.winner)) or "到时间", bldsLost[1], bldsLost[2], merged, sieged, stuckMax))
check(badTgt == 0, "队伍的目标从来不是「不再是敌人的」东西" .. (badT and string.format("（%.0f 秒起有 %d 次）", badT, badTgt) or ""))
check(stuckMax < 150, string.format("卡住的队伍会换目标（原地不动、没人开火最长 %.0f 秒%s）", stuckMax, stuckWho and ("：" .. stuckWho) or ""))
check(bldsLost[1] + bldsLost[2] >= 5, "打掉了对面的建筑（" .. (bldsLost[1] + bldsLost[2]) .. " 座）")
check(merged > 0, "后一波去跟前一波会合（" .. merged .. " 次）")
if LA == "hard" and LB == "easy" then
  check(S.phase == "over" and S.winner == S.nations[1].team, "困难的电脑打赢了简单的电脑（" .. (S.phase == "over" and string.format("%.0f 秒", S.t) or "到时间还没打完") .. "）")
end

---------------------------------------------------------------- 炮兵拔塔（固定的一幕）

S.newMatch({ seed = 3, nations = {
  { name = "甲", camp = "west", ai = { persona = "tech", level = "normal" }, start = 1 },
  { name = "乙", camp = "east", ai = { persona = "rush", level = "normal" }, start = 2 },
} })
for _ = 1, 20 do S.step(D.TICK) end   -- 电脑想过一回（aist 建好了）
local n1 = S.nations[1]
local st1 = n1.aist
local dir = S.map.starts[n1.start].dirs[1]
local gx, gz = n1.sx + dir[1] * 230, n1.sz + dir[2] * 230
local ci0, cj0 = D.toCell(gx + dir[1] * 150, gz + dir[2] * 150)
local ti, tj = S.nearestFree(ci0, cj0, nil, 20)
local tower = ti and S.addBuilding(2, "mg", ti, tj, { instant = true })
check(tower ~= nil and st1 ~= nil, "摆好了：敌人的机枪堡")
if tower and st1 then
  local units = {}
  for k = 1, 2 do units[#units + 1] = S.spawnUnit(1, "mortar", gx + k * 3, gz + 2) end
  for k = 1, 2 do units[#units + 1] = S.spawnUnit(1, "rifle", gx - k * 3, gz - 2) end
  local eye = S.spawnUnit(1, "recon", tower.x - dir[1] * 80, tower.z - dir[2] * 80)
  for _, u in ipairs(units) do st1.assigned[u.id] = true end
  st1.assigned[eye.id] = true   -- 侦察车：只管看着，别的事不派给它
  st1.groups[#st1.groups + 1] = { units = units, state = "attack", t0 = S.t, raid = false, v0 = 1200, tgt = tower }
  local tRange = D.W[tower.def.weapons[1]].range
  local ordered, firedOut, minD = false, false, 1e9
  local t0 = S.t
  while S.t < t0 + 40 and not tower.dead do
    S.step(D.TICK)
    for k = 1, 2 do
      local m = units[k]
      if not m.dead then
        local o = m.order
        if o and o.k == "attack" and o.t == tower then ordered = true end
        local d = S.distTo(m.x, m.z, tower)
        if d < minD then minD = d end
        if S.t - (m.fireT or -99) < D.TICK * 1.5 and m.target == tower and d > tRange then firedOut = true end
      end
    end
  end
  print(string.format("  机枪堡射程 %d；迫击炮离它最近 %.0f 格；%s", tRange, minD, tower.dead and "机枪堡拆了" or string.format("机枪堡还剩 %.0f 血", tower.hp)))
  check(ordered, "迫击炮点名打敌人的机枪堡")
  check(firedOut, "迫击炮站在机枪堡够不着的地方开炮")
end
check(#R.errors == errs0, "没有脚本报错" .. ((#R.errors > errs0) and ("：" .. tostring(R.errors[errs0 + 1])) or ""))
T.summary()

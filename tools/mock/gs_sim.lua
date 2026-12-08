-- 大战略（模拟器）：服务器推演——python3 tools/mock/run.py tools/mock/gs_sim.lua [seed=7 days=400 player=1]
--   player=1：先测玩家的命令（研究、国策、建设、生产线、法令、编制、训练、调兵、战争理由、宣战、速度），再接着让电脑打
--   然后电脑对电脑打 days 天：开局（12 国、两个阵营、部队、生产线）、经济（建设、生产、效率）、研究、国策、训练、紧张度、
--   宣战、战斗、占领、补给、投降；没有脚本报错、每天的推演不慢
local T = dofile(MOCK_DIR .. "/common.lua")
pcall(function() io.stdout:setvbuf("line") end)
local R = T.R
local check = T.check
T.rts = true
T.boot()
local S = T.S
local X = S and S.gs
check(X ~= nil and X.start ~= nil, "大战略的服务器起来了")
if not X then T.summary() return end
S.noLoop = true
local G = X.G
local seed = tonumber(TEST_ARGS:match("seed=(%d+)")) or 7
local DAYS = tonumber(TEST_ARGS:match("days=(%d+)")) or 400
local withPlayer = TEST_ARGS:match("player=1") ~= nil
local errs0 = #R.errors

local function count(t)
  local c = 0
  for _ in pairs(t) do c = c + 1 end
  return c
end
local function hours(h)
  for _ = 1, h do X.tickHour() end
end

---------------------------------------------------------------- 开局

local t0 = os.clock()
local pl, pn = nil, nil
if withPlayer then
  pl = T.join("P1", 9101, false)
  T.runUntil(function() return S.capP and S.capP[pl] and S.capP[pl].cap ~= nil end, 10, 0.1)
  X.nextSeed = seed
  R.as("server", function() X.R.GsCmd.OnServerEvent:Fire(pl, "begin") end)
  R.run(0.2)
  pn = X.player and X.N[X.player]
  check(X.on and pn and pn.player == pl, "首都里点「大战略」：开了一局，玩家有自己的国家（" .. tostring(pn and pn.name) .. "）")
  if not pn then T.summary() return end
  X.paused = true
else
  X.start({ seed = seed })
end
print(string.format("开局：%.2f 秒（模拟器）", os.clock() - t0))
local m = X.map
check(count(X.N) == G.NATIONS, "12 个国家（" .. count(X.N) .. "）")
local camps = { west = 0, east = 0, neutral = 0 }
for _, n in pairs(X.N) do camps[n.camp] = camps[n.camp] + 1 end
check(camps.west >= 3 and camps.east >= 3 and camps.neutral >= 3, string.format("阵营：北约 %d、华约 %d、中立 %d", camps.west, camps.east, camps.neutral))
local allOk, minDiv, maxDiv = true, 999, 0
for _, n in pairs(X.N) do
  local nd = 0
  for _, d in pairs(X.divs) do if d.nat == n.id then nd = nd + 1 end end
  minDiv, maxDiv = math.min(minDiv, nd), math.max(maxDiv, nd)
  local fac = 0
  for _, ln in ipairs(n.lines) do fac = fac + ln.fac end
  if nd < 4 or count(n.tpls) < 3 or fac ~= n.mil or n.civ < 1 or n.manCap <= 0 then
    allOk = false
    print(string.format("  %s：师 %d 编制 %d 线上工厂 %d / 军工 %d 民用 %d 人力上限 %d", n.name, nd, count(n.tpls), fac, n.mil, n.civ, n.manCap))
  end
end
check(allOk, string.format("每国都有部队（%d～%d 个师）、预设编制、军用工厂全排上生产线、民用工厂、人力", minDiv, maxDiv))
do
  local okCtrl = true
  for p in ipairs(m.P) do if not X.N[X.provCtrl[p]] then okCtrl = false end end
  check(okCtrl, "每个省都有控制者（" .. #m.P .. " 个省）")
end
-- 编制的数值：步兵师 / 装甲师
do
  local inf = G.divStats(G.TEMPLATES[1], {})
  local arm = G.divStats(G.TEMPLATES[3], {})
  print(string.format("  步兵师：兵力 %.0f 组织 %.1f 软攻 %.0f 硬攻 %.1f 防御 %.0f 突破 %.0f 装甲 %.0f 穿深 %.0f 宽度 %d 速度 %.1f 人力 %d",
    inf.hp, inf.org, inf.soft, inf.hard, inf.def, inf.brk, inf.armor, inf.pierce, inf.width, inf.speed, inf.man))
  print(string.format("  装甲师：兵力 %.0f 组织 %.1f 软攻 %.0f 硬攻 %.1f 防御 %.0f 突破 %.0f 装甲 %.0f 穿深 %.0f 宽度 %d 速度 %.1f 人力 %d 硬度 %.2f",
    arm.hp, arm.org, arm.soft, arm.hard, arm.def, arm.brk, arm.armor, arm.pierce, arm.width, arm.speed, arm.man, arm.hardness))
  check(arm.armor > inf.pierce and arm.speed > inf.speed and arm.brk > inf.brk * 2 and inf.def > arm.def, "装甲师：装甲比步兵师的穿深厚、快、突破高；步兵师防御高")
  local g2 = G.divStats(G.TEMPLATES[1], { inf = 2, art = 2 })
  local g15 = G.divStats(G.TEMPLATES[1], { inf = 1.5, art = 1.5 })
  check(g2.soft > inf.soft * 1.1 and g15.soft > inf.soft and g15.soft < g2.soft, "装备新一代数值高；新旧混着的（1.5 代）在中间")
end
-- 一个师的同步记录
do
  local d = nil
  for _, x in pairs(X.divs) do if not d or x.id < d.id then d = x end end
  local rec = X.divRec(d)
  local id, nat, prov, nxt, frac, org, hp, kind, fl = string.unpack(X.DIV_REC, rec)
  check(#rec == 14 and id == d.id and nat == d.nat and prov == d.prov and nxt == 0 and org == 255 and hp >= 250 and kind >= 1 and kind <= 8 and fl == 0,
    "师的同步记录 14 字节，解得回来（编号 " .. id .. "、省 " .. prov .. "、组织 " .. org .. "、兵力 " .. hp .. "）")
end

---------------------------------------------------------------- 玩家的命令

local function cmd(op, ...)
  local a = table.pack(...)
  R.as("server", function() X.R.GsCmd.OnServerEvent:Fire(pl, op, table.unpack(a, 1, a.n)) end)
end
if pn then
  cmd("research", 1, "inf1")
  cmd("research", 2, "mech2")       -- 前置齐了（mech1 开局有）
  cmd("research", 3, "mech3")       -- 前置没研究：不行
  check(pn.slots[1] and pn.slots[1].key == "inf1" and pn.slots[2] and pn.slots[2].key == "mech2" and not pn.slots[3], "研究：能研究的开始了、前置没研究的不行")
  cmd("focus", "plan")
  cmd("focus", "heavy")             -- 已经有一个在做
  check(pn.focus and pn.focus.key == "plan", "国策：开始「国家发展纲要」，同时只能一个")
  -- 建设：自己控制、有空位的地区
  local sid = nil
  for _, st in ipairs(m.S) do
    if X.stl[st.id].owner == pn.id and X.freeSlots(st.id) > 0 and not sid then sid = st.id end
  end
  local nc = #pn.cons
  cmd("build", "civ", sid)
  local other = nil
  for _, st in ipairs(m.S) do if X.stl[st.id].owner ~= pn.id then other = st.id end end
  cmd("build", "civ", other)        -- 别国的地区：不行
  check(#pn.cons == nc + 1 and pn.cons[#pn.cons].sid == sid, "建设：自己的地区能盖民用工厂、别国的不行")
  -- 法令
  pn.pp = 200
  cmd("law", "eco", 2)
  cmd("law", "cons", 4)             -- 全民动员要打仗：不行
  check(pn.lawE == 2 and pn.lawC == 2 and pn.pp == 80, "法令：部分动员（花 120 政治点数）；全民动员和平时不行")
  -- 生产线
  local nl = #pn.lines
  cmd("addLine", "uav")             -- 没研究
  cmd("addLine", "at")
  cmd("setLine", #pn.lines, 99)
  local used = 0
  for _, ln in ipairs(pn.lines) do used = used + ln.fac end
  check(#pn.lines == nl + 1 and pn.lines[#pn.lines].eq == "at" and used <= pn.mil, "生产线：没研究的造不了；新开一条反坦克导弹线，工厂数不超过军用工厂（" .. used .. "/" .. pn.mil .. "）")
  -- 编制
  local nt = count(pn.tpls)
  cmd("tplSave", 0, "轻步兵师", { { "inf", "inf" }, { "inf", "at" } }, { "eng", "eng", "med" })
  cmd("tplSave", 0, "坏编制", { { "inf", "spg" } }, {})     -- 自行火炮没研究
  local tid = nil
  for k, tp in pairs(pn.tpls) do if tp.name == "轻步兵师" then tid = k end end
  check(count(pn.tpls) == nt + 1 and tid and #pn.tpls[tid].sup == 2, "编制：存一个新编制（重复的支援连去掉）、有没研究的营的不让存")
  -- 训练
  local man0 = pn.man
  cmd("train", tid, 2)
  check(#pn.training == 2 and pn.man < man0, "训练：两个师开训，扣了人力（" .. math.floor(man0 - pn.man) .. "）")
  -- 调兵：一个师走到相邻的自己的省
  local d = nil
  for _, x in pairs(X.divs) do if x.nat == pn.id and (not d or x.id < d.id) then d = x end end
  local to = nil
  for _, q in ipairs(m.P[d.prov].nbl) do if X.provCtrl[q] == pn.id and not to then to = q end end
  if not to then
    for p in ipairs(m.P) do if X.provCtrl[p] == pn.id and p ~= d.prov and not to then to = p end end
  end
  cmd("move", { d.id }, to)
  check(#d.path >= 1 and d.path[#d.path] == to, "调兵：师有了去 " .. to .. " 号省的路（" .. #d.path .. " 步）")
  local arrived = false
  for _ = 1, 24 * 12 do
    X.tickHour()
    if d.prov == to then arrived = true break end
  end
  check(arrived, "师走到了（" .. string.format("%.1f", X.hour / 24) .. " 天）")
  -- 不能走进中立国（没开战）
  local neutralP = nil
  for p in ipairs(m.P) do
    local c = X.provCtrl[p]
    if c ~= pn.id and not X.allied(c, pn.id) and not neutralP then neutralP = p end
  end
  cmd("move", { d.id }, neutralP)
  check(#d.path == 0, "没开战的国家进不去")
  -- 战争理由、宣战：挑一个接壤的、不是盟友的国家
  local tgt = nil
  for p in ipairs(m.P) do
    if X.provCtrl[p] == pn.id then
      for _, q in ipairs(m.P[p].nbl) do
        local c = X.provCtrl[q]
        if c ~= pn.id and not X.allied(c, pn.id) and not tgt then tgt = c end
      end
    end
  end
  -- 四周都是盟友：挑一个不接壤的（战争理由不要求接壤）
  if not tgt then
    for nid in pairs(X.N) do if nid ~= pn.id and not X.allied(nid, pn.id) and (not tgt or nid < tgt) then tgt = nid end end
  end
  pn.pp = 100
  cmd("declare", tgt)
  check(not X.atWar(pn.id, tgt), "没有战争理由不能宣战")
  cmd("justify", tgt)
  check(pn.justify and pn.justify.t == tgt and pn.pp == 40, "准备对 " .. X.N[tgt].name .. " 的战争理由（花 60 政治点数）")
  hours(24 * (G.JUSTIFY_DAYS + 1))
  check(pn.justify and pn.justify.prog >= G.JUSTIFY_DAYS, "20 天：战争理由准备好了")
  cmd("declare", tgt)
  check(X.atWar(pn.id, tgt) and pn.war and X.N[tgt].war, "宣战：开战了")
  local sides = 0
  for _, w in ipairs(X.wars) do
    for nid in pairs(w.a) do if X.allied(nid, pn.id) then sides = sides + 1 end end
  end
  print(string.format("  战争：%d 场；玩家这边 %d 国", #X.wars, sides))
  -- 打进去：玩家的师往敌国走
  local myDivs = {}
  for _, x in pairs(X.divs) do if x.nat == pn.id then myDivs[#myDivs + 1] = x.id end end
  local ep = nil
  for p in ipairs(m.P) do
    if X.provCtrl[p] == tgt and not ep then
      for _, q in ipairs(m.P[p].nbl) do if X.provCtrl[q] == pn.id then ep = p end end
    end
  end
  if ep then
    cmd("move", myDivs, ep)
    local okN = 0
    for _, id in ipairs(myDivs) do if X.divs[id] and #X.divs[id].path > 0 then okN = okN + 1 end end
    check(okN > 0, "全军往敌国的 " .. ep .. " 号省进攻（" .. okN .. " 个师有路）")
  else
    print("  （敌国不接壤：不测进攻）")
  end
  cmd("speed", 3)
  check(X.speed == 3 and not X.paused, "速度 3 档、开始走")
  cmd("pause")
  check(X.paused, "空格暂停")
  -- 第二个玩家也点「大战略」：不重开这一局，接管一个电脑国家
  local p2 = T.join("P2", 9102, false)
  T.runUntil(function() return S.capP and S.capP[p2] and S.capP[p2].cap ~= nil end, 10, 0.1)
  local host0, seed0 = X.player, X.seed
  R.as("server", function() X.R.GsCmd.OnServerEvent:Fire(p2, "begin", "new") end)
  R.run(0.2)
  local n2 = nil
  for _, o in pairs(X.N) do if o.player == p2 then n2 = o end end
  check(X.player == host0 and X.seed == seed0 and n2 ~= nil and n2.ai == nil and n2.id ~= host0 and not n2.leader,
    "第二个玩家点「大战略」：这一局没重开，接管了一个电脑国家（" .. tostring(n2 and n2.name) .. "）")
  R.as("server", function() X.R.GsCmd.OnServerEvent:Fire(p2, "leave") end)
  check(X.viewers[p2] == nil and X.viewers[pl] == true, "第二个玩家回首都：不再给他发，第一个照旧")
  -- 发给客户端的东西能序列化（模拟器的远程事件会检查）
  local sent0 = #R.sent
  R.as("server", function() X.publish() X.pushInit(pl) R.Gs.server = R.Gs.server end)
  R.as("server", function() X.R.Gs:FireClient(pl, X.meMsg(pn)) end)
  cmd("divInfo", myDivs[1])
  local kinds = {}
  for i = sent0 + 1, #R.sent do
    local s = R.sent[i]
    if s.name == "Gs" and type(s.args[1]) == "table" then kinds[s.args[1].k] = true end
  end
  check(kinds.upd and kinds.init and kinds.me and kinds.div, "发给客户端：部队和省的更新、整份、自己国家的细节、师的细节都发得出去")
end

---------------------------------------------------------------- 电脑对电脑（玩家的国家不动）

local start = {}
for nid, n in pairs(X.N) do
  local techs = count(n.techs)
  start[nid] = { civ = n.civ, mil = n.mil, techs = techs, divs = n.divCount or 0 }
end
local evc = {}
local firstWar, firstCap, firstBattle = nil, nil, nil
local maxDay, slowDay = 0, 0
local maxBattles = 0
local d0 = math.floor(X.hour / 24)
for day = 1, DAYS do
  local c0 = os.clock()
  hours(24)
  local dt = os.clock() - c0
  if dt > maxDay then maxDay, slowDay = dt, d0 + day end
  for _, e in ipairs(X.events) do evc[e.k] = (evc[e.k] or 0) + 1 end
  if (evc.war or 0) > 0 and not firstWar then firstWar = d0 + day end
  if (evc.captured or 0) > 0 and not firstCap then firstCap = d0 + day end
  if (evc.battle or 0) > 0 and not firstBattle then firstBattle = d0 + day end
  maxBattles = math.max(maxBattles, count(X.battles))
  -- 发一次（清掉事件；测同步不出错）
  R.as("server", function() X.publish() end)
  if day % 50 == 0 or day == DAYS then
    local y, mo, dd = G.dateOf(X.hour)
    print(string.format("  %d-%02d-%02d（第 %d 天）紧张度 %.0f 战争 %d 战斗 %d 师 %d", y, mo, dd, d0 + day, X.tension or 0, #X.wars, count(X.battles), count(X.divs)))
    local ids = {}
    for nid in pairs(X.N) do ids[#ids + 1] = nid end
    table.sort(ids)
    for _, nid in ipairs(ids) do
      local n = X.N[nid]
      local made = 0
      for _, ln in ipairs(n.lines) do made = made + (ln.made or 0) end
      local effS, effN = 0, 0
      for _, ln in ipairs(n.lines) do if ln.fac > 0 then effS = effS + ln.eff effN = effN + 1 end end
      print(string.format("    %-14s %s%s 民 %2d 军 %2d 师 %2d 训 %d 人力 %6d/%7d 政 %4d 科 %2d 国策 %2d 效率 %.2f 造 %5d 胜利点 %3d/%3d 法 %d/%d%s%s",
        n.name, n.camp, n.player and "(玩家)" or "", n.civ, n.mil, n.divCount or 0, #n.training, math.floor(n.man), n.manCap, math.floor(n.pp), count(n.techs),
        count(n.focusDone), effN > 0 and effS / effN or 0, made, n.vpNow or 0, n.vp0 or 0, n.lawC, n.lawE, n.war and " 战" or "", n.dead and " 亡" or ""))
    end
  end
  if X.over and not withPlayer then break end
end
local simT = os.clock() - t0
print(string.format("推演 %d 天：模拟器 %.1f 秒（最慢的一天 %.0f 毫秒，第 %d 天）；最多同时 %d 场战斗", DAYS, simT, maxDay * 1000, slowDay, maxBattles))
local ek = {}
for k, c in pairs(evc) do ek[#ek + 1] = k .. " " .. c end
table.sort(ek)
print("  事件：" .. table.concat(ek, "、"))

local built, researched, focused, trained = true, true, true, true
for nid, n in pairs(X.N) do
  if not n.dead and n.ai then
    if n.civ + n.mil <= start[nid].civ + start[nid].mil then built = false print("  没盖出工厂：" .. n.name) end
    if count(n.techs) < start[nid].techs + 3 then researched = false print("  研究太少：" .. n.name .. " " .. count(n.techs)) end
    if count(n.focusDone) < 4 then focused = false print("  国策太少：" .. n.name .. " " .. count(n.focusDone)) end
  end
end
check(built, "电脑都盖了新工厂")
check(researched, "电脑都研究了三项以上")
check(focused, "电脑都做完了四个以上国策")
check((evc.deployed or 0) >= 6, "新练的师出营（" .. (evc.deployed or 0) .. " 个）")
check((evc.built or 0) >= 12, "建设完工（" .. (evc.built or 0) .. " 项）")
check((evc.tech or 0) >= 30, "研究完成（" .. (evc.tech or 0) .. " 项）")
check(firstWar and firstWar <= 320, "第 " .. tostring(firstWar) .. " 天第一次宣战（紧张度到了、准备好战争理由）")
check(firstBattle ~= nil and (evc.battle or 0) >= 10, "打起来了：" .. (evc.battle or 0) .. " 场战斗")
check((evc.captured or 0) >= 10, "占领了 " .. (evc.captured or 0) .. " 个省")
check((evc.retreat or 0) + (evc.divLost or 0) >= 3, "有师打崩撤退 / 覆没（撤退 " .. (evc.retreat or 0) .. "、覆没 " .. (evc.divLost or 0) .. "）")
check(maxDay < 1.5, string.format("推演最慢的一天 %.0f 毫秒（模拟器）", maxDay * 1000))
-- 不变量：控制者都是活着的国家、没有师站在跟自己打仗的国家控制的省里（撤退中的除外）、索引对得上
do
  local okI = true
  for p in ipairs(m.P) do
    local c = X.provCtrl[p]
    if not X.N[c] or X.N[c].dead then okI = false print("  省 " .. p .. " 的控制者不对：" .. tostring(c)) end
  end
  local idx = 0
  for p, l in pairs(X.byProv) do
    for _, d in ipairs(l) do
      idx = idx + 1
      if d.prov ~= p or X.divs[d.id] ~= d then okI = false print("  索引对不上：师 " .. d.id) end
    end
  end
  if idx ~= count(X.divs) then okI = false print("  索引里 " .. idx .. " 个、实际 " .. count(X.divs) .. " 个") end
  for _, d in pairs(X.divs) do
    if not d.retreat and X.atWar(d.nat, X.provCtrl[d.prov]) then okI = false print("  师 " .. d.id .. " 站在敌占省 " .. d.prov) end
    if X.N[d.nat].dead then okI = false print("  亡国的师还在：" .. d.id) end
  end
  check(okI, "不变量：控制者都还活着、师的索引对得上、没有师站在敌占省里")
end
local newErr = #R.errors - errs0
check(newErr == 0, "没有脚本报错（" .. newErr .. "）")
for i = errs0 + 1, math.min(#R.errors, errs0 + 5) do print("    " .. tostring(R.errors[i])) end
T.summary()

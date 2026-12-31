-- 建国（模拟器）：第六十七包的兵种体系一项项测（服务器推演，不开客户端，不开电脑）：
--   python3 tools/mock/run.py tools/mock/rts_units.lua
--   研究前置 · 步战车 / 运输直升机上下车 · 碉堡进驻开火、被打掉人跳出来 · 技能（冲刺、烟幕、诱饵弹、布雷、爆破、无人机、急速射）·
--   老兵升星 · 隐蔽和侦察 · 机枪压制 · 对地面开炮 · 近防炮拦截 · 电子干扰 · 医护兵 · 支援技能（机降、轰炸、无人机侦察、电子干扰）·
--   战斗机自动起飞拦截 · 无人机盘旋 · 研究「实战训练」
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
local D = S.D
local errs0 = #R.errors
S.newMatch({ seed = 3, nations = {
  { name = "甲", camp = "west", start = 1 },
  { name = "乙", camp = "east", start = 2 },
} })
check(S.phase == "play", "开局了（两国都不是电脑：测试自己下命令）")
local n1, n2 = S.nations[1], S.nations[2]
local team1, team2 = n1.team, n2.team

local function run(sec) S.fastForward(sec) end
local function free(x, z)
  local i, j = D.toCell(x, z)
  local ni, nj = S.nearestFree(i, j, nil, 30)
  if not ni then return x, z end
  return D.cellCenter(ni, nj)
end
local made = {}
-- 测试脚本是普通 Lua（没有 table.clear）
local function clearT(t) for k in pairs(t) do t[k] = nil end end
local function spawn(nid, key, x, z)
  local fx, fz = free(x, z)
  local u = S.spawnUnit(nid, key, fx, fz, 0)
  made[#made + 1] = u
  return u
end
local function placeB(nid, key, x, z)
  local i0, j0 = D.toCell(x, z)
  for r = 0, 12 do
    for dj = -r, r do
      for di = -r, r do
        if math.abs(di) == r or math.abs(dj) == r then
          if S.canPlace(nid, key, i0 + di, j0 + dj, { free = true }) then
            local b = S.addBuilding(nid, key, i0 + di, j0 + dj, { instant = true })
            made[#made + 1] = b
            return b
          end
        end
      end
    end
  end
  return nil
end
-- 一项测完：这一项造的都收走（悄悄的），省得影响下一项
local function cleanup()
  for _, o in ipairs(made) do
    if not o.dead then
      if o.def.w then S.removeBuilding(o, nil, true) else S.removeUnit(o, nil, true) end
    end
  end
  clearT(made)
  -- 被炸出来的、机降的（不在 made 里）也收掉：只留开局的
  for _, u in pairs(S.units) do
    if u.born > 0.5 and not u.dead then S.removeUnit(u, nil, true) end
  end
  clearT(S.shots)
  clearT(S.mines)
  clearT(S.smokes)
  clearT(S.reveals)
  clearT(S.jams)
  clearT(S.charges)
  run(0.2)
end
-- 记事件（S.ev 每一步发完就清：这里另外记一份）
local evLog = {}
local ev0 = S.ev
S.ev = function(e)
  evLog[#evLog + 1] = e
  return ev0(e)
end
local function countEv(k, f)
  local c = 0
  for _, e in ipairs(evLog) do if e.k == k and (not f or f(e)) then c = c + 1 end end
  return c
end

-- 测试场地：地图四条边的中间（离四个角的基地都远）
local SITE = { { -500, 0 }, { 500, 0 }, { 0, -500 }, { 0, 500 }, { -330, -330 }, { 330, 330 } }

---------------------------------------------------------------- 研究前置

do
  local lab = placeB(1, "lab", n1.sx, n1.sz)
  check(lab ~= nil, "研究所摆上了")
  local ok, need = S.unlocked(1, "era")
  check(not ok and need == "armor", "反应装甲要先研究复合装甲（缺 " .. tostring(need) .. "）")
  n1.upg.armor = true
  check(S.unlocked(1, "era") == true, "研究完复合装甲，反应装甲能研究了")
  check(S.unlocked(1, "bomber") == false, "轰炸机造不了（只能用支援技能叫）")
  n1.upg.armor = nil
  cleanup()
end

---------------------------------------------------------------- 步战车上下车

do
  local x, z = SITE[1][1], SITE[1][2]
  local ifv = spawn(1, "ifv", x, z)
  local rif = {}
  for k = 1, 4 do rif[k] = spawn(1, "rifle", x + 10 + k * 2, z + 8) end
  for _, r in ipairs(rif) do S.setOrder(r, { k = "board", t = ifv }) end
  run(8)
  check(#ifv.cargo == 4, "四个步枪兵上了步战车（" .. #ifv.cargo .. "）")
  local inList = false
  for _, u in ipairs(S.ulist) do if u.inside then inList = true end end
  check(not inList and rif[1].inside == ifv, "车里的人不在场上")
  check(countEv("board") >= 4, "发了上车的事件（客户端收掉模型）")
  S.unloadAll(ifv)
  run(0.3)
  local near = 0
  for _, r in ipairs(rif) do
    if not r.inside and (r.x - ifv.x) ^ 2 + (r.z - ifv.z) ^ 2 < 12 ^ 2 then near = near + 1 end
  end
  check(#ifv.cargo == 0 and near == 4, "全部下车，站在车边上（" .. near .. "）")
  -- 车被打掉：人跳出来（半血）
  S.setOrder(rif[1], { k = "board", t = ifv })
  S.setOrder(rif[2], { k = "board", t = ifv })
  run(4)
  local hp0 = rif[1].hp
  check(#ifv.cargo == 2, "又上去两个")
  S.hurt(ifv, 99999, "ap", 2)
  run(0.3)
  check(ifv.dead and not rif[1].dead and not rif[1].inside and rif[1].hp < hp0, "车被打掉，人跳出来（血 " .. math.floor(hp0) .. " → " .. math.floor(rif[1].hp) .. "）")
  cleanup()
end

---------------------------------------------------------------- 碉堡进驻

do
  local x, z = SITE[2][1], SITE[2][2]
  local bk = placeB(1, "bunker", x, z)
  check(bk ~= nil, "碉堡摆上了")
  local a = spawn(1, "rifle", bk.x + 12, bk.z)
  local b = spawn(1, "rifle", bk.x + 14, bk.z + 2)
  S.setOrder(a, { k = "board", t = bk })
  S.setOrder(b, { k = "board", t = bk })
  run(6)
  check(#bk.cargo == 2, "两个步枪兵进驻碉堡（" .. #bk.cargo .. "）")
  -- 敌人站在 29 格（步枪 26 格，碉堡里 +20% = 31）
  local e = spawn(2, "rifle", bk.x - 29, bk.z)
  e.x, e.z = bk.x - 29, bk.z   -- 不对齐格子：正好 29 格
  e.order = { k = "guard", x = e.x, z = e.z }
  local ehp0 = e.hp
  run(6)
  check(e.dead or e.hp < ehp0, "碉堡里的步枪兵打得着 29 格外的敌人（射程 +20%）")
  check(a.hp == a.mhp and b.hp == b.mhp, "躲在碉堡里的不挨打")
  S.hurt(bk, 99999, "he", 2)
  run(0.3)
  check(bk.dead and not a.dead and not a.inside, "碉堡被炸了，里面的人跳出来")
  cleanup()
end

---------------------------------------------------------------- 运输直升机：落地上人、飞、空中卸载（先落地）

do
  local x, z = SITE[3][1], SITE[3][2]
  local h = spawn(1, "theli", x, z)
  local rif = {}
  for k = 1, 3 do rif[k] = spawn(1, "rifle", x + 14, z + k * 3) end
  for _, r in ipairs(rif) do S.setOrder(r, { k = "board", t = h }) end
  local lx, lz = S.landSpot(h)
  S.setOrder(h, { k = "land", x = lx, z = lz })
  run(12)
  check(h.parked and (h.alt or 0) < 1, "直升机落地了（高 " .. string.format("%.1f", h.alt or -1) .. "）")
  check(#h.cargo == 3, "三个人上了直升机（" .. #h.cargo .. "）")
  local x0, z0 = h.x, h.z
  S.orderMove({ h }, x0 + 80, z0)
  run(8)
  check((h.alt or 0) > 10 and (h.x - x0) > 40, "装着人飞起来走了")
  local lx2, lz2 = S.landSpot(h)
  S.setOrder(h, { k = "land", x = lx2, z = lz2, unload = true })
  run(10)
  local out = 0
  for _, r in ipairs(rif) do if not r.inside and not r.dead then out = out + 1 end end
  check(#h.cargo == 0 and out == 3, "空中按卸载：先落地再放人（" .. out .. "）")
  cleanup()
end

---------------------------------------------------------------- 技能

do
  local x, z = SITE[4][1], SITE[4][2]
  -- 冲刺：冷却里不能再用
  local r = spawn(1, "rifle", x, z)
  check(S.useAbility(r) == true and (r.sprintUntil or 0) > S.t, "步枪兵冲刺")
  check(S.useAbility(r) == false, "冷却里不能再用")
  -- 急速射
  local m = spawn(1, "mortar", x + 6, z)
  check(S.useAbility(m) == true and (m.rapidUntil or 0) > S.t, "迫击炮急速射")
  cleanup()
  -- 烟幕：坦克放了烟，外面的敌方坦克打不着它；它从烟里往外打照打
  local t1 = spawn(1, "mbt", x, z)
  local t2 = spawn(2, "mbt", x + 40, z)
  check(S.useAbility(t1) == true and #S.smokes == 1, "坦克放烟幕")
  local hp1, hp2 = t1.hp, t2.hp
  run(4)
  check(t1.hp == hp1, "烟里的坦克没挨打（" .. math.floor(t1.hp) .. " / " .. math.floor(hp1) .. "）")
  check(t2.hp < hp2 or t2.dead, "从烟里往外打照打")
  cleanup()
  -- 诱饵弹：防空导弹打不着
  local hl = spawn(1, "heli", x, z)
  local mp = spawn(2, "manpads", x + 40, z)
  check(S.useAbility(hl) == true, "直升机放诱饵弹")
  local hh = hl.hp
  run(3.5)
  check(hl.hp == hh, "诱饵弹的 4 秒里导弹打不着（" .. math.floor(hl.hp) .. "）")
  check(countEv("decoy") >= 1 or countEv("f", function(e) return e.w == D.W_IDX.manpads end) == 0, "导弹被骗走了（或者没打）")
  cleanup()
end

do
  local x, z = SITE[5][1], SITE[5][2]
  -- 布雷：敌人的坦克压上去炸
  local eng = spawn(1, "engineer", x, z)
  check(S.useAbility(eng) == true and #S.mines == 1, "工程兵埋了一颗雷")
  local mx, mz = S.mines[1].x, S.mines[1].z
  S.removeUnit(eng, nil, true)
  local tk = spawn(2, "mbt", mx + 36, mz)
  local thp = tk.hp
  S.moveUnit(tk, mx - 20, mz)
  local t0 = S.t
  while #S.mines > 0 and S.t - t0 < 30 do run(0.5) end
  check(#S.mines == 0 and (tk.dead or tk.hp < thp - 150), "敌人的坦克触雷（血 " .. math.floor(thp) .. " → " .. math.floor(tk.hp) .. "）")
  check(countEv("mineBoom") >= 1, "发了地雷爆炸的事件")
  cleanup()
  -- 爆破：特种兵跑过去放炸药，5 秒后炸
  local pw = placeB(2, "power", x, z)
  local sf = spawn(1, "sf", x + 30, z + 10)
  check(pw ~= nil and S.useAbility(sf, nil, nil, pw) == true, "特种兵去爆破敌人的发电厂")
  local t1 = S.t
  while not pw.dead and S.t - t1 < 30 do run(0.5) end
  check(pw.dead, "发电厂被炸掉了（" .. string.format("%.0f", S.t - t1) .. " 秒）")
  check(countEv("c4") >= 1 and countEv("c4boom") >= 1, "放炸药、爆炸都发了事件")
  cleanup()
end

do
  local x, z = SITE[6][1], SITE[6][2]
  -- 无人机（侦察车的技能）：一片地方看得见
  local rc = spawn(1, "recon", x, z)
  local px, pz = x + 150, z
  check(not S.visibleTo(team1, px, pz), "那一片原来看不见")
  check(S.useAbility(rc, px, pz) == true and #S.reveals == 1, "侦察车放无人机")
  run(0.6)
  check(S.visibleTo(team1, px, pz), "放了以后看得见")
  cleanup()
end

---------------------------------------------------------------- 老兵

do
  local x, z = SITE[1][1], SITE[1][2]
  local tk = spawn(1, "mbt", x, z)
  local mhp0 = tk.mhp
  for k = 1, 2 do
    local e = spawn(2, "ifv", x + 30, z + (k - 1.5) * 8)
    e.hp = 5
  end
  run(8)
  check((tk.xp or 0) > 0, "打掉东西攒经验（" .. tostring(tk.xp) .. "）")
  check((tk.rank or 0) >= 1 and tk.mhp > mhp0, "升星：一星老兵，血上限 +10%（" .. math.floor(mhp0) .. " → " .. math.floor(tk.mhp) .. "）")
  check(countEv("rank") >= 1, "发了晋升的事件")
  local w = D.W.gun125
  check(S.dmgMul(1, w, tk) > S.dmgMul(1, w, { def = tk.def, rank = 0, owner = 1 }), "老兵伤害更高")
  cleanup()
end

---------------------------------------------------------------- 隐蔽和侦察

do
  local x, z = SITE[2][1], SITE[2][2]
  local sn = spawn(1, "sniper", x, z)
  local e = spawn(2, "rifle", x + 40, z)
  sn.fireT = S.t - 10
  S.rebuildIndex()
  S.visionStep()
  check(sn.camo == true, "狙击手不开火：隐蔽")
  check(S.seeUnit(team2, sn) == false and S.visibleTo(team2, sn.x, sn.z), "40 格外的敌人看得见那块地，看不见狙击手")
  local rc = spawn(2, "recon", x + 50, z + 10)
  S.rebuildIndex()
  S.visionStep()
  check(S.seeUnit(team2, sn) == true, "敌方侦察车（视野 100 × 0.7）看得见隐蔽的狙击手")
  S.removeUnit(rc, nil, true)
  S.rebuildIndex()
  S.visionStep()
  check(S.seeUnit(team2, sn) == false, "侦察车走了又看不见了")
  n2.upg.thermal = true
  local e2 = spawn(2, "rifle", x + 24, z)
  S.rebuildIndex()
  S.visionStep()
  check(S.seeUnit(team2, sn) == true, "研究「热成像」：24 格就看得见（原来 14）")
  n2.upg.thermal = nil
  cleanup()
end

---------------------------------------------------------------- 机枪压制、对地面开炮、近防炮拦截

do
  local x, z = SITE[3][1], SITE[3][2]
  local r = spawn(2, "rifle", x, z)
  S.hurt(r, 1, "bullet", 1, nil, D.W.lmg.sup)
  check((r.supUntil or 0) > S.t, "机枪打中步兵：压制")
  cleanup()
  local m = spawn(1, "mortar", x, z)
  local n0 = countEv("f", function(e) return e.w == D.W_IDX.mortar end)
  S.setOrder(m, { k = "fireAt", x = x + 80, z = z })
  run(6)
  local n1f = countEv("f", function(e) return e.w == D.W_IDX.mortar end) - n0
  check(n1f >= 1, "迫击炮对地面开炮（" .. n1f .. " 发）")
  cleanup()
  -- 近防炮车：敌人的迫击炮砸它旁边，打下来几发
  local cr = spawn(1, "cram", x, z)
  local em = spawn(2, "mortar", x + 90, z)
  S.setOrder(em, { k = "fireAt", x = cr.x - 20, z = cr.z })
  local i0 = countEv("icpt", function(e) return e.ok end)
  run(30)
  local got = countEv("icpt", function(e) return e.ok end) - i0
  check(got >= 1, "近防炮车拦下了迫击炮弹（" .. got .. " 发）")
  cleanup()
end

---------------------------------------------------------------- 电子干扰、医护兵

do
  local x, z = SITE[4][1], SITE[4][2]
  local tw = placeB(2, "mg", x, z)
  local r = spawn(1, "rifle", tw.x + 30, tw.z)
  r.order = { k = "guard", x = r.x, z = r.z }
  r.hp, r.mhp = 9999, 9999   -- 别被打死（只看挨没挨打）
  S.jams[#S.jams + 1] = { owner = 1, x = tw.x, z = tw.z, r = 60, untilT = S.t + 6 }
  run(5)
  check(r.hp == 9999, "被电子干扰的机枪堡不打")
  run(6)
  check(r.hp < 9999, "干扰过了又打")
  cleanup()
  local wounded = spawn(1, "rifle", x + 40, z + 40)
  wounded.hp = 30
  local md = spawn(1, "medic", x + 44, z + 40)
  run(3)
  check(wounded.hp > 30, "医护兵给附近的步兵回血（30 → " .. math.floor(wounded.hp) .. "）")
  cleanup()
end

---------------------------------------------------------------- 支援技能：机降、地毯轰炸、无人机侦察、电子干扰

do
  local pad = placeB(1, "helipad", n1.sx, n1.sz)
  local af = placeB(1, "airfield", n1.sx, n1.sz)
  local rd = placeB(1, "radar", n1.sx, n1.sz)
  local ew = placeB(1, "ew", n1.sx, n1.sz)
  check(pad and af and rd and ew, "直升机坪、机场、雷达站、电子战中心摆上了")
  run(1)
  for _, k in ipairs({ "paradrop", "bomber", "drone", "jam" }) do n1.support[k] = S.t end
  local tx, tz = free(SITE[5][1], SITE[5][2])
  check(S.useSupport(1, "paradrop", tx, tz) == true, "机降突击")
  local heli = nil
  for _, u in pairs(S.units) do if u.key == "theli" and u.temp then heli = u end end
  check(heli ~= nil and #heli.cargo == 6, "运输直升机载着 6 个人出发")
  local t0 = S.t
  while heli and not heli.dead and #heli.cargo > 0 and S.t - t0 < 90 do run(1) end
  local landed = 0
  for _, u in pairs(S.units) do
    if u.owner == 1 and u.def.armor == "inf" and not u.inside and (u.x - tx) ^ 2 + (u.z - tz) ^ 2 < 40 ^ 2 then landed = landed + 1 end
  end
  check(landed >= 6, "6 个人在目标那里落地（" .. landed .. "，" .. string.format("%.0f", S.t - t0) .. " 秒）")
  local t1 = S.t
  while heli and not heli.dead and S.t - t1 < 90 do run(1) end
  check(heli == nil or heli.dead, "放完人直升机飞回去收走")
  check(countEv("gone", function(e) return heli and e.id == heli.id end) >= 1, "收走是悄悄的（不炸）")
  -- 地毯轰炸：敌人的建筑挨炸
  local tgt = placeB(2, "power", SITE[6][1], SITE[6][2])
  local hp0 = tgt.hp
  check(S.useSupport(1, "bomber", tgt.x, tgt.z) == true, "地毯轰炸")
  local bomber = nil
  for _, u in pairs(S.units) do if u.key == "bomber" then bomber = u end end
  check(bomber ~= nil and bomber.temp ~= nil, "轰炸机飞进来")
  local b0 = countEv("f", function(e) return e.w == D.W_IDX.bomb end)
  local t2 = S.t
  while bomber and not bomber.dead and S.t - t2 < 80 do run(1) end
  local bombs = countEv("f", function(e) return e.w == D.W_IDX.bomb end) - b0
  check(bombs == 12, "丢了 12 枚炸弹（" .. bombs .. "）")
  check(tgt.dead or tgt.hp < hp0, "目标挨炸了")
  check(bomber.dead, "轰炸机飞出地图收走")
  -- 无人机侦察、电子干扰
  check(S.useSupport(1, "drone", SITE[2][1], SITE[2][2]) == true and #S.reveals >= 1, "无人机侦察")
  check(S.useSupport(1, "jam", SITE[3][1], SITE[3][2]) == true and #S.jams >= 1, "电子干扰")
  cleanup()
end

---------------------------------------------------------------- 战斗机自动起飞拦截、无人机盘旋、研究「实战训练」

do
  local af = placeB(1, "airfield", n1.sx, n1.sz)
  run(0.5)
  local jet = S.spawnFromBuilding(af, "jet")
  made[#made + 1] = jet
  check(jet ~= nil and jet.jet and jet.jet.state == "landed", "战斗机停在机场")
  check(jet.ammo and jet.ammo[1] == 0 and jet.ammo[2] == 4, "战斗机挂 4 发空空导弹")
  local hx, hz = af.x + 30, af.z + 20
  local eh = spawn(2, "heli", hx, hz)
  eh.order = { k = "guard", x = eh.x, z = eh.z }
  run(3)
  check(jet.order and jet.order.k == "sortie" and jet.order.t == eh, "敌机飞到机场边上：战斗机自己起飞去拦")
  cleanup()
  local uav = spawn(1, "uav", SITE[1][1], SITE[1][2])
  S.orderMove({ uav }, SITE[1][1] + 120, SITE[1][2])
  run(20)
  local dmax = 0
  for _ = 1, 20 do
    run(0.5)
    dmax = math.max(dmax, math.sqrt((uav.x - SITE[1][1] - 120) ^ 2 + (uav.z - SITE[1][2]) ^ 2))
  end
  check(dmax < 40 and uav.alt == D.U.uav.alt, "无人机飞到那里绕着盘旋（离中心最远 " .. math.floor(dmax) .. " 格）")
  cleanup()
  n1.upg.vet = true
  local v = spawn(1, "rifle", SITE[2][1], SITE[2][2])
  check(v.rank == 1, "研究「实战训练」：新造的就是一星老兵")
  n1.upg.vet = nil
  cleanup()
end

check(#R.errors == errs0, "没有脚本报错" .. ((#R.errors > errs0) and ("：" .. tostring(R.errors[errs0 + 1])) or ""))
T.summary()

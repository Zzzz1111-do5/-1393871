-- 建国（模拟器）：首都（第②步）——服务器这边：新档、盖 / 升 / 拆 / 研究的校验、产出、在线进账、存档写进去、退出再进、
--   离线补、读档失败不覆盖、出征加成（开局资金、多给的兵、装备代际）、打完带回首都（资金、科技点、战绩）
--   python3 tools/mock/run.py tools/mock/rts_cap.lua
local T = dofile(MOCK_DIR .. "/common.lua")
pcall(function() io.stdout:setvbuf("line") end)
local R = T.R
local check = T.check
T.rts = true
T.boot()
local S = T.S
local CD = S and S.CD
local D = S and S.D
check(CD ~= nil and S.capP ~= nil and S.capCMD ~= nil, "首都模块起来了")
if not CD then T.summary() return end
local KEY = CD.STORE .. "/u"

local function capOp(pl, op, ...)
  local a = table.pack(...)
  R.as("server", function() S.R.Cap.OnServerEvent:Fire(pl, op, table.unpack(a, 1, a.n)) end)
  R.run(0.2)
end
local function find(cap, key)
  for _, b in ipairs(cap.blds) do if b.k == key then return b end end
end
local function near(a, b, tol) return math.abs(a - b) <= tol end

---------------------------------------------------------------- 新档

local p1 = T.join("P1", 9101, false)
T.runUntil(function() return S.capP[p1] and S.capP[p1].cap ~= nil end, 10, 0.1)
local P = S.capP[p1]
check(P and P.cap, "新档读好了")
local cap = P.cap
check(#cap.blds == 1 + #CD.STARTER and near(cap.funds, CD.START_FUNDS, 30) and near(cap.tp, CD.START_TP, 0.01), "新国家：国家大厦 + 四座起步建筑、3000 资金、3 科技点（" .. #cap.blds .. " 座、" .. math.floor(cap.funds) .. "）")
local r0 = CD.rates(cap)
print(string.format("  起步：人口 %d 岗位 %d 就业 %.2f 电 %d/%d 收入 %.1f/分", r0.pop, r0.jobs, r0.emp, r0.powU, r0.powP, r0.income))
check(r0.income > 50 and r0.emp > 0.99 and r0.pw > 0.99, "起步的产出：每分钟 " .. string.format("%.0f", r0.income))
for _, b in ipairs(cap.blds) do
  if b.k ~= "palace" then check(CD.canPlace({ blds = {}, tech = {} }, b.k, b.i, b.j), "起步的 " .. b.k .. " 摆的地方合规") end
end

---------------------------------------------------------------- 盖：校验

local f0 = cap.funds
local n0 = #cap.blds
capOp(p1, "build", "house", 17, 9)          -- 压在大道上
capOp(p1, "build", "house", 1, 1)           -- 外圈（还没研究城区扩建）
capOp(p1, "build", "tower", 8, 8)           -- 还没研究城市规划
capOp(p1, "build", "house", 14, 11)         -- 压在起步的平房上
capOp(p1, "build", "palace", 8, 8)          -- 国家大厦不能再盖
check(#cap.blds == n0, "压路、外圈、没解锁、重叠、再盖一座国家大厦都不让盖")
capOp(p1, "build", "house", 8, 8)
local h = cap.blds[#cap.blds]
check(#cap.blds == n0 + 1 and h.k == "house" and h.i == 8 and h.j == 8, "平房盖在 (8, 8)")
check(near(cap.funds, f0 - 400, 20), "花了 400（" .. math.floor(f0 - cap.funds) .. "）")
check(P.rates.pop > r0.pop, "人口涨了（" .. r0.pop .. " → " .. P.rates.pop .. "）")

---------------------------------------------------------------- 升级、拆

capOp(p1, "upgrade", h.id)
check(h.lv == 1, "别的建筑不能超过国家大厦的等级")
cap.funds = 60000
local palace = find(cap, "palace")
capOp(p1, "upgrade", palace.id)
check(palace.lv == 2 and near(cap.funds, 60000 - CD.upCost("palace", 1), 20), "国家大厦升到 2 级（" .. CD.upCost("palace", 1) .. "）")
capOp(p1, "upgrade", h.id)
check(h.lv == 2, "平房升到 2 级")
local fb = cap.funds
capOp(p1, "demolish", h.id)
check(find(cap, "house") ~= h and near(cap.funds, fb + CD.refund("house", 2), 20), "拆掉退回 " .. CD.refund("house", 2))
capOp(p1, "demolish", palace.id)
check(find(cap, "palace") == palace, "国家大厦拆不掉")

---------------------------------------------------------------- 研究

capOp(p1, "research", "mbt3")
check(not cap.tech.mbt3, "三代坦克要先研究二代")
capOp(p1, "research", "fund1")
check(cap.tech.fund1 and near(cap.tp, 0, 0.05), "研究战备资金 Ⅰ（花了 3 科技点）")
capOp(p1, "research", "mbt2")
check(not cap.tech.mbt2, "科技点不够不能研究")
cap.tp = 40
capOp(p1, "research", "mbt2")
capOp(p1, "research", "urban")
check(cap.tech.mbt2 and cap.tech.urban, "研究二代坦克、城市规划")
capOp(p1, "build", "tower", 8, 8)
check(find(cap, "tower") ~= nil, "城市规划以后能盖高层住宅")
check(CD.gensOf(cap).mbt == 2 and D.modelOf("mbt", "west", 0, CD.gensOf(cap)) == "m1a1" and D.modelOf("mbt", "east", 1, CD.gensOf(cap)) == "ztz96a",
  "二代坦克：北约 M1A1、华约 96A")

---------------------------------------------------------------- 缺电、在线进账

for k = 0, 2 do capOp(p1, "build", "factory", 8 + (k % 2) * 4, 22 + math.floor(k / 2) * 3) end
local rB = P.rates
print(string.format("  三座重工业以后：电 %d/%d（%.2f）就业 %.2f 收入 %.1f/分", rB.powU, rB.powP, rB.pw, rB.emp, rB.income))
check(find(cap, "factory") ~= nil, "盖了重工业厂")
-- 缺电、缺人手：国家大厦 + 三座重工业、没有住宅、没有电厂
local poor = { blds = { { id = 1, k = "palace", i = 16, j = 16, lv = 1 }, { id = 2, k = "factory", i = 8, j = 8, lv = 1 },
  { id = 3, k = "factory", i = 8, j = 11, lv = 1 }, { id = 4, k = "factory", i = 12, j = 8, lv = 1 } }, tech = {} }
local rp = CD.rates(poor)
local full = 40 + 70 * 3
print(string.format("  缺电缺人：电 %d/%d（%.2f）就业 %.2f 收入 %.1f/分（满额 %d）", rp.powU, rp.powP, rp.pw, rp.emp, rp.income, full))
check(rp.pw < 1 and rp.emp < 1 and math.abs(rp.income - 40) < 0.01, "电不够、人手不够：工厂不出活，只剩国家大厦的拨款")
local fA = cap.funds
R.run(30)
local got = cap.funds - fA
check(near(got, rB.income / 2, rB.income * 0.2 + 5), string.format("在线 30 秒进账 %.0f（产出 %.0f / 分）", got, rB.income))

---------------------------------------------------------------- 存档

T.runUntil(function() return R.store[KEY .. "9101"] ~= nil end, 30, 0.25)
local saved = R.store[KEY .. "9101"]
check(saved ~= nil and saved.tech and saved.tech.mbt2 == true, "存档写进去了")
-- 改国名（过滤）
capOp(p1, "nation", { name = "测试共和国", camp = "east", camo = 2, color = 4 })
check(cap.name == "测试共和国" and cap.camp == "east" and cap.camo == 2 and cap.color == 4, "改国名、阵营、迷彩、国色")
local nB = #cap.blds
-- 退出（写最后一次）再进：一样
R.leave(p1)
R.run(3)
local saved2 = R.store[KEY .. "9101"]
check(saved2 and #saved2.blds == nB and saved2.name == "测试共和国", "退出时写了最后一次（" .. tostring(saved2 and #saved2.blds) .. " 座）")
local p1b = T.join("P1", 9101, false)
T.runUntil(function() return S.capP[p1b] and S.capP[p1b].cap ~= nil end, 10, 0.1)
local P1b = S.capP[p1b]
check(P1b and #P1b.cap.blds == nB and P1b.cap.tech.mbt2 and P1b.cap.name == "测试共和国", "再进来首都还在")

---------------------------------------------------------------- 离线补

local old = CD.fresh(os.time() - 7200)
old.name = "离线国"
R.store[KEY .. "9102"] = old
local p2 = T.join("P2", 9102, false)
T.runUntil(function() return S.capP[p2] and S.capP[p2].cap ~= nil end, 10, 0.1)
local c2 = S.capP[p2].cap
local rr = CD.rates(c2)
local want = rr.income * 120 * CD.OFFLINE_RATE
check(near(c2.funds - CD.START_FUNDS, want, want * 0.05 + 10), string.format("离线两小时补了 %.0f（一成：%.0f）", c2.funds - CD.START_FUNDS, want))
local old8 = CD.fresh(os.time() - 30 * 3600)
R.store[KEY .. "9104"] = old8
local p4 = T.join("P4", 9104, false)
T.runUntil(function() return S.capP[p4] and S.capP[p4].cap ~= nil end, 10, 0.1)
local c4 = S.capP[p4].cap
local want8 = CD.rates(c4).income * 480 * CD.OFFLINE_RATE
check(near(c4.funds - CD.START_FUNDS, want8, want8 * 0.05 + 10), "离线三十小时也只补八小时")

---------------------------------------------------------------- 读档失败：不存（不拿新档盖旧档）

R.store[KEY .. "9103"] = CD.fresh(os.time())
R.store[KEY .. "9103"].name = "旧档"
R.dsFail = true
local p3 = T.join("P3", 9103, false)
T.runUntil(function() return S.capP[p3] and S.capP[p3].cap ~= nil end, 15, 0.1)
local P3 = S.capP[p3]
check(P3 and P3.canSave == false, "读档失败：这一次不存档")
R.dsFail = false
local s0 = R.saves or 0
capOp(p3, "build", "house", 8, 8)
R.run(12)
check((R.saves or 0) == s0 and R.store[KEY .. "9103"].name == "旧档", "读档失败的那一次怎么改都不写回去")

---------------------------------------------------------------- 出征：加成、代际

local capB = P1b.cap
capB.tech.vanguard = true
capB.blds[#capB.blds + 1] = { id = capB.nid, k = "barracks", i = 23, j = 8, lv = 1 }
capB.nid = capB.nid + 1
P1b.rates = CD.rates(capB)
R.as("server", function() S.R.Cmd.OnServerEvent:Fire(p1b, "start", { enemies = { { persona = "rush", level = "normal" } }, allies = {}, clock = 15 }) end)
R.run(1)
check(S.phase == "play", "出征开打")
local me = S.nations[1]
check(me and me.human == p1b and me.camp == "east" and me.name == "测试共和国", "用首都的国名、阵营")
check(me.gen and me.gen.mbt == 2 and me.gen.ifv == 1, "装备代际：坦克二代、步战车一代")
local cnt = {}
for _, u in ipairs(S.ulist) do
  if u.owner == 1 then cnt[u.key] = (cnt[u.key] or 0) + 1 end
end
check((cnt.rifle or 0) == 4 and (cnt.ifv or 0) == 2 and (cnt.at or 0) == 1, string.format("开局多给：军营一个步枪兵、先遣部队一辆步战车一个反坦克兵（步枪 %d 步战车 %d 反坦克 %d）", cnt.rifle or 0, cnt.ifv or 0, cnt.at or 0))
check(me.credits > D.START_CREDITS + 900, "开局资金 + 战备资金（" .. math.floor(me.credits) .. "）")
local ai = S.nations[2]
check(ai and ai.gen and ai.gen.mbt == 1, "普通电脑用一代")
local ifv
for _, u in ipairs(S.ulist) do if u.owner == 1 and u.key == "ifv" then ifv = u end end
check(ifv and near(ifv.mhp, D.U.ifv.hp * D.GEN_HP[1], 0.5), "一代步战车血 × 0.88（" .. (ifv and ifv.mhp or 0) .. "）")
local m2 = S.spawnUnit(1, "mbt", me.sx, me.sz, 0)
check(m2 and near(m2.mhp, D.U.mbt.hp * D.GEN_HP[2], 0.5), "二代坦克血 × 1.0")
check(math.abs(S.dmgMul(1, D.W.ac30, ifv) - D.GEN_DMG[1]) < 1e-6 and math.abs(S.dmgMul(1, D.W.gun125, m2) - 1) < 1e-6, "伤害按代际")

---------------------------------------------------------------- 打完：带回首都

local fundsBefore, tpBefore, gamesBefore = capB.funds, capB.tp, capB.st.games
local function copy(t) local o = {} for i, v in ipairs(t) do o[i] = v end return o end
for _, b in ipairs(copy(S.blist)) do if b.owner == 2 then S.removeBuilding(b, 1) end end
for _, u in ipairs(copy(S.ulist)) do if u.owner == 2 then S.removeUnit(u, 1) end end
T.runUntil(function() return S.phase == "over" end, 10, 0.1)
check(S.phase == "over" and S.winner == me.team, "赢了")
local np = S.pinfo(p1b)
local rw = np and np.reward
check(rw and rw.won and rw.funds >= 2500 and rw.tp == 4, "奖励：资金 " .. tostring(rw and rw.funds) .. "、科技点 " .. tostring(rw and rw.tp))
check(capB.funds >= fundsBefore + 2500 and near(capB.tp, tpBefore + 4, 0.2) and capB.st.games == gamesBefore + 1 and capB.st.wins >= 1, "记进首都（战绩一局一胜）")
local info = S.matchInfo(np)
check(info.reward and info.reward.funds == rw.funds, "结算页的数随一局的设置发给客户端")
-- 奖励的公式：输了、不够五分钟的没有；两个困难的对手
local fL, tL = CD.reward({ "normal" }, false, {}, 120, 0)
local fL2, tL2 = CD.reward({ "normal" }, false, {}, 600, 0)
local fH, tH = CD.reward({ "hard", "hard" }, true, { killed = 20, killedB = 5 }, 900, 0)
check(fL == 0 and tL == 0 and fL2 == 625 and tL2 == 1 and fH == 8000 + 360 and tH == 14, string.format("奖励公式（输 2 分钟 %d、输 10 分钟 %d/%d、赢两个困难 %d/%d）", fL, fL2, tL2, fH, tH))

check(#R.errors == 0, "没有脚本报错" .. ((#R.errors > 0) and ("：" .. tostring(R.errors[1])) or ""))
T.summary()

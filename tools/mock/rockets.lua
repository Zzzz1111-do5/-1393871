-- 航空火箭弹照真弹道飞 + 落点准星（模拟器）：python3 tools/mock/run.py tools/mock/rockets.lua
--   用户 12-05「这个游戏还是不够还原」「准心和火箭弹」：原来火箭弹出巢就 250 来米 / 秒匀速、四分之一重力、飞六百多米就没；
--   落点准星只有直升机有。现在照真弹：发动机烧一秒上下加速到六七百米 / 秒，之后被空气拖慢、全重力下坠（AirDefs.RKT / rocketStep），
--   服务器、客户端画的弹、落点准星用同一套；固定翼也画落点准星
--   ① 弹道（纯算）：Hydra 平射——烧完多快、两公里飞几秒、掉多少；四型都登记了
--   ② 游戏里打一发（固定翼）：服务器那发弹先加速后减速、往下掉、飞得到两公里外；客户端的落点准星跟服务器真的落点对得上
--   ③ 准星（12-05 晚照战雷官方截图重画）：固定翼有落点解是 X + 点（RktRet）、没解是梯子（RktLadder）；直升机是双竖线的工字（HeliRktRet）
--   ④ 客户端画的那发弹跟服务器的走同一条弹道；发动机烧着的时候拖细烟绳，烧完不拖
local T = dofile(MOCK_DIR .. "/common.lua")
local R, V3, CF = T.R, T.V3, T.CF
local check = T.check

local G = T.boot()
G.fortsHold = true
G.navyNoAI = true
G.aiVehOff = true
G.Config.Bots.minPerTeam = 0
T.runUntil(function() return G.worldReady end, 900)
local me = T.join("P1", 6611, true)
T.runUntil(function() return G.round and (G.round.phase == "prep" or G.round.phase == "battle") end, 60)
local P = G.P[me]
P.team = "def"
me.Team = G.TEAM.def
me.Neutral = false
me:SetAttribute("Side", "def")
G.pushOne(P)
R.run(1)
local C = T.C
local CFr = R.CFrame
-- 12-06 起固定翼默认战雷鼠标瞄准：这里每帧把机身摆成固定姿态量准星——鼠标瞄准时教官会把机头拉回准星圈，照原来的纯键盘跑
if C.flyMouseAim then C.flyMouseAim(false) end
T.actAs(me, "deploy", "rifle", "base")
R.run(2)
T.runUntil(function() return G.round.phase == "battle" end, 120)
local AD = R.require(R.services.ReplicatedStorage:FindFirstChild("AirDefs"))
local M = AD.M
local DBG = TEST_ARGS:find("dbg", 1, true) ~= nil

print("① 弹道（纯算）")
do
  for _, id in ipairs({ "hydra", "hydra7", "s8", "ffar", "fl90" }) do
    check(AD.W[id] and AD.W[id].rk ~= nil and AD.W[id].rk == AD.RKT[id], id .. " 登记了飞法")
  end
  local r = AD.RKT.hydra
  local p, v, t = V3(0, 3000, 0), V3(0, 0, -r.v0 * M), 0
  local vBurn, t2k, y1k, y2k, vAt2k = nil, nil, nil, nil, nil
  local dt = 1 / 60
  while t < r.life do
    p, v = AD.rocketStep(p, v, dt, r, t)
    t = t + dt
    if not vBurn and t >= r.burn then vBurn = v.Magnitude / M end
    local x = -p.Z / M
    if not y1k and x >= 1000 then y1k = (3000 - p.Y) / M end
    if not t2k and x >= 2000 then t2k, y2k, vAt2k = t, (3000 - p.Y) / M, v.Magnitude / M end
  end
  print(string.format("    Hydra 平射：烧完 %.0f 米 / 秒；一公里掉 %.1f 米；两公里 %.1f 秒、掉 %.0f 米、还剩 %.0f 米 / 秒",
    vBurn or -1, y1k or -1, t2k or -1, y2k or -1, vAt2k or -1))
  check(vBurn and vBurn > 600 and vBurn < 745, "发动机烧完六七百米 / 秒（真弹 739，路上被空气拖掉一点）")
  check(t2k and t2k > 3.2 and t2k < 5.2, "两公里飞三四秒（原来两公里外根本到不了：六百多米就没）")
  -- 悬停着打（载机速度 0）：出管才 45 米 / 秒，头零点几秒慢、掉得多——一公里掉四十来米、两公里一百多米；载机飞得快掉得少
  check(y1k and y1k > 10 and y1k < 60 and y2k and y2k > 50 and y2k < 170, "全重力：悬停平射一公里掉几十米、两公里掉一百多米（原来四分之一重力）")
  check(vAt2k and vAt2k < vBurn * 0.75, "烧完以后被空气拖慢")
end

-- 找一架能挂某种火箭弹的飞机（kind：jet / heli）
local function pick(kind, rk)
  for id, d in pairs(AD.D) do
    if d.kind == kind and d.st then
      local load, n = {}, 0
      for i, s in ipairs(d.st) do
        for _, o in ipairs(s.opts or {}) do
          if o == rk then
            load[i] = rk
            n = n + 1
          end
        end
      end
      if n > 0 then return id, load end
    end
  end
end
local gy = math.max(G.Map.ground(0, 0), 0)
local holdP, holdDir = V3(0, gy + 1400, 0), V3(0, -0.17, -1).Unit   -- 五百米高、往下压十度
local hold = R.Heartbeat:Connect(function()
  if C.fly then
    C.fly.cf = CFr.lookAt(holdP, holdP + holdDir)
    C.fly.vdir, C.fly.spd, C.fly.vel = holdDir, 0, V3()
    C.fly.ground, C.fly.gear, C.fly.gearWant = false, 0, 0
  end
end)
local nBoard = 0
local function board(id, load)
  if C.fly and P.vehicle then
    T.tap(R.Enum.KeyCode.Space)
    R.run(1)
  end
  if not P.alive then T.actAs(me, "deploy", "rifle", "base") R.run(2) end
  holdP = V3(nBoard * 400, gy + 1400, 0)
  nBoard = nBoard + 1
  local e = G.spawnAircraft("def", id, CF(holdP.X, holdP.Y, holdP.Z), load, P)
  P.char:PivotTo(CF(holdP.X + 4, holdP.Y, holdP.Z))
  R.run(0.2)
  if e then T.act("enterVeh", e.id) end
  R.run(0.5)
  return C.fly, e
end
local function selRkt(st)
  for i, w in ipairs(st.wl or {}) do
    if AD.W[w] and AD.W[w].kind == "rkt" then
      st.wi = i
      return w
    end
  end
end
local function ui(name)
  for _, d in ipairs(me.PlayerGui:GetDescendants()) do if d.Name == name then return d end end
end

print("② 固定翼打一发：服务器的弹、客户端的落点准星")
local jid, jload = pick("jet", "hydra")
if not jid then jid, jload = pick("jet", "s8") end
if not jid then jid, jload = pick("jet", "fl90") end
check(jid ~= nil, "有能挂火箭弹的固定翼（" .. tostring(jid) .. "）")
local st, je = board(jid, jload)
check(st ~= nil and st.pilot, "坐进去了")
local wid = st and selRkt(st)
check(wid ~= nil, "选上火箭弹（" .. tostring(wid) .. "）")
if st and wid then
  local w = AD.W[wid]
  local d0 = w.rk.disp
  w.rk.disp = 0   -- 这一发不要散布（比落点）
  R.run(0.3)
  local fc = st.rktFc
  check(fc ~= nil and fc.imp ~= nil and fc.landed == true, "落点准星算出来了（" .. (fc and string.format("%.0f 米外", fc.rng / M) or "没有") .. "）")
  -- 12-05 晚（「所有准心」）：固定翼的火箭准星照战雷——有落点解是四道斜杠的 X + 中心点，没解（对着天）是机炮准星下面的「梯子」
  local mark = ui("RktRet")
  check(mark ~= nil and mark.Visible == true, "平显上有火箭准星（X）")
  if mark then
    local cam = R.workspace.CurrentCamera
    local v = fc and cam:WorldToViewportPoint(fc.imp)
    check(v and math.abs(mark.Position.X.Offset - v.X) < 3 and math.abs(mark.Position.Y.Offset - v.Y) < 3, "X 画在落点上")
    local nd, dot = 0, false
    for _, c in ipairs(mark:GetChildren()) do
      if c.Name == "Dash" then nd = nd + 1 end
      if c.Name == "Dot" then dot = true end
    end
    check(nd == 4 and dot, "四道斜杠 + 中间一个点")
    local lad = ui("RktLadder")
    check(lad ~= nil and lad.Visible == false, "有落点解的时候梯子收着")
    -- 12-06：X 的每道斜杠里一排四颗亮珠（官方截图逐像素看到的）；机炮准星（WtBore）这时也挪到炮弹的落点上、四道斜杠亮着
    do
      local nb, solid = 0, true
      for _, c in ipairs(mark:GetChildren()) do
        if c.Name == "Bead" then nb = nb + 1 end
        if (c.Name == "Dash" or c.Name == "Dot") and c.BackgroundTransparency > 0.1 then solid = false end
      end
      check(nb == 0 and solid, "X 是干净的实线（没有半透明的底和一排小亮珠——12-06 夜用户「丑死了」）")
      local bore = ui("WtBore")
      local gc = st.gunCc
      local nDiag, nStem, nDash = 0, 0, 0
      for _, c in ipairs(bore and bore:GetChildren() or {}) do
        if c.Name == "Diag" and c.Visible then nDiag = nDiag + 1 end
        if c.Name == "Stem" then nStem = nStem + 1 end
        if c.Name == "Dash" then nDash = nDash + 1 end
      end
      check(nStem == 4 and nDash == 4, "机炮准星：四道黑线 + 四道白芯短杠")
      check(gc == nil and nDiag == 0, "压十度、五百米高：地面在三公里外（超出 2.6 公里），机炮准星不挪、斜杠不亮")
      -- 机炮的落点只在炮弹飞得到的距离里有（我们的机炮射程比战雷短：这架的炮弹飞 860 米就没了）——压到六十度，地面 580 米
      holdDir = V3(0, -1.7, -1).Unit
      R.run(0.4)
      gc = st.gunCc
      nDiag = 0
      for _, c in ipairs(bore and bore:GetChildren() or {}) do if c.Name == "Diag" and c.Visible then nDiag = nDiag + 1 end end
      check(gc ~= nil, "压到六十度：机炮的落点算出来了（" .. (gc and string.format("%.0f 米外", (gc - st.cf.Position).Magnitude / M) or "没有") .. "）")
      if gc and bore then
        local gv = cam:WorldToViewportPoint(gc)
        check(bore.Visible and math.abs(bore.Position.X.Offset - gv.X) < 3 and math.abs(bore.Position.Y.Offset - gv.Y) < 3 and nDiag == 4,
          "机炮准星挪到落点上、四道斜杠亮着（" .. nDiag .. "）")
      end
      holdDir = V3(0, -0.17, -1).Unit
      R.run(0.4)
    end
    holdDir = V3(0, 0.3, -1).Unit   -- 机头抬起来对着天：没有落点
    R.run(0.4)
    local nr = 0
    for _, c in ipairs(lad and lad:GetChildren() or {}) do if c.Name == "Rung" then nr = nr + 1 end end
    check(mark.Visible == false and lad ~= nil and lad.Visible == true and nr == 4, "对着天：X 收起、换成四道横档的梯子")
    do
      local bore = ui("WtBore")
      local nDiag = 0
      for _, c in ipairs(bore and bore:GetChildren() or {}) do if c.Name == "Diag" and c.Visible then nDiag = nDiag + 1 end end
      check(st.gunCc == nil and nDiag == 0, "对着天：机炮准星回到机头方向、斜杠收起")
    end
    holdDir = V3(0, -0.17, -1).Unit
    R.run(0.4)
    fc = st.rktFc
  end
  local n0 = #G.shots
  local Fk = R.Enum.KeyCode.F
  T.key(Fk, true) R.run(0.05) T.key(Fk, false)
  R.run(0.05)
  local sh = nil
  for i = n0 + 1, #G.shots do if G.shots[i].kind == "rocket" then sh = G.shots[i] break end end
  check(sh ~= nil, "打出去一发")
  if sh then
    local imp0 = fc and fc.imp
    local v0 = sh.vel.Magnitude / M
    local vMax, tMax, vEnd, lastP, yMin = v0, 0, v0, sh.pos, sh.pos.Y
    local cliErr, sawRope, ropeOffAfter = 0, false, true
    local hist = { sh.pos }   -- 服务器这发弹走过的点：客户端那发晚零点几秒（事件在路上），比的是离这条线多远，不是同一刻差多远
    local t = 0
    while t < 12 do
      R.run(1 / 30, 1 / 30)
      t = t + 1 / 30
      local alive = false
      for _, x in ipairs(G.shots) do if x == sh then alive = true break end end
      if not alive then break end
      local sp = sh.vel.Magnitude / M
      if sp > vMax then vMax, tMax = sp, t end
      vEnd, lastP = sp, sh.pos
      local f = C.flyingShots and C.flyingShots[sh.id]
      hist[#hist + 1] = sh.pos
      if DBG and f and (t < 0.3 or (t > 1.0 and t < 1.2) or (t > 3 and t < 3.1)) then
        print(string.format("      t=%.3f 服务器 (%.1f, %.1f, %.1f) |v|=%.0f 年龄 %.3f ｜ 客户端 (%.1f, %.1f, %.1f) |v|=%.0f 年龄 %.3f", t, sh.pos.X - holdP.X, sh.pos.Y - holdP.Y, sh.pos.Z - holdP.Z,
          (sh.rv or sh.vel).Magnitude, sh.age, f.p.X - holdP.X, f.p.Y - holdP.Y, f.p.Z - holdP.Z, f.v.Magnitude, f.t))
      end
      if f then
        local best = math.huge
        for i = math.max(1, #hist - 12), #hist - 1 do
          local a, b = hist[i], hist[i + 1]
          local ab = b - a
          local k = math.max(0, math.min(1, (f.p - a):Dot(ab) / math.max(ab:Dot(ab), 1e-6)))
          best = math.min(best, (f.p - (a + ab * k)).Magnitude)
        end
        cliErr = math.max(cliErr, best)
        if f.rope and f.rope.on then sawRope = true end
        if f.rope and f.rope.on and t > w.rk.burn + 0.3 then ropeOffAfter = false end
      end
    end
    print(string.format("    出管 %.0f 米 / 秒 → 最快 %.0f（第 %.2f 秒）→ 落地前 %.0f；飞了 %.1f 秒、%.0f 米", v0, vMax, tMax, vEnd, t, (lastP - holdP).Magnitude / M))
    check(v0 < 120, "出管只比载机快几十米 / 秒（从慢往上加）")
    check(vMax > 560 and tMax > w.rk.burn * 0.7 and tMax < w.rk.burn + 0.3, "发动机烧完那一刻最快（六七百米 / 秒）")
    check(vEnd < vMax * 0.85, "之后越飞越慢")
    check((lastP - holdP).Magnitude / M > 1500, "飞得到一公里半以外")
    if imp0 then
      local err = (lastP - imp0).Magnitude
      local rng = (imp0 - holdP).Magnitude
      print(string.format("    准星预测的落点离真落点 %.0f 格（射程 %.0f 格的 %.1f%%）", err, rng, 100 * err / rng))
      check(err < rng * 0.03 + 30, "落点准星跟服务器真的落点对得上（差 3% 以内）")
    end
    check(cliErr < 25, string.format("客户端画的弹跟服务器的走同一条弹道（离服务器那条线最多 %.0f 格）", cliErr))
    check(sawRope and ropeOffAfter, "发动机烧着的时候拖细烟，烧完不拖")
  end
  w.rk.disp = d0
end

print("③ 直升机的工字")
local hid, hload = pick("heli", "hydra")
if not hid then hid, hload = pick("heli", "s8") end
check(hid ~= nil, "有能挂火箭弹的直升机（" .. tostring(hid) .. "）")
if hid then
  holdDir = V3(0, -0.12, -1).Unit
  local sh2 = board(hid, hload)
  local w2 = sh2 and selRkt(sh2)
  check(sh2 ~= nil and w2 ~= nil, "坐进去、选上火箭弹（" .. tostring(w2) .. "）")
  R.run(0.5)
  local hm = ui("HeliRktRet")
  check(hm ~= nil and hm.Visible == true, "平显上有工字")
  check(hm and hm.Size.Y.Offset >= hm.Size.X.Offset * 2 and hm:FindFirstChild("StemL") ~= nil and hm:FindFirstChild("StemR") ~= nil,
    hm and string.format("双竖线的工字（%d × %d）", hm.Size.X.Offset, hm.Size.Y.Offset) or "没有")
  local fc2 = sh2 and sh2.rktFc
  check(fc2 and fc2.landed and fc2.rng / M > 1200, fc2 and string.format("落点在 %.0f 米外（原来最多六百多米）", fc2.rng / M) or "没算出来")
end
hold:Disconnect()
T.summary()

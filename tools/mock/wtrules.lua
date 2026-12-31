-- 战雷式的对局规则（模拟器，开服：要十几分钟）：python3 tools/mock/run.py tools/mock/wtrules.lua
--   用户 12-01 晚「坦克对战机制不够还原 你来做一下」：
--   ① 误伤（战雷有）：真人的炮弹打穿自己人的车——乘员、模块照样伤，打到车组不够就判毁（原来伤了也判不了毁：车组死光的车还在跑）；
--      打的人收到「误伤友军」、打掉了扣 SP（Config.Wt.ffSp）、不记击毁；电脑车的炮弹打到自己人：停在车上、不伤
--   ② 弹跳陷阱：穿甲弹跳开以后接着飞、还能再打中（s.trapOk），穿深按剩下的速度降（s.penK）；破甲弹太斜引信不发火、停住不伤
--   ③ 据点补给（11-25 起服务器 Wt.lua supplyStep；12-01 夜加了车上属性 WtRearm）：车停在自己队占着的据点里——弹一发发补回来（每 4 秒一发），
--      车上属性 WtRearm = 1（客户端一直写「补给中」）；开动了不补、据点丢了不补，提示收掉
local T = dofile(MOCK_DIR .. "/common.lua")
pcall(function() io.stdout:setvbuf("line") end)
local R, V3, CF = T.R, T.V3, T.CF
local check = T.check

local G = T.boot()
G.fortsHold = true
G.navyNoAI = true
G.aiVehOff = true
G.Config.Bots.minPerTeam = 0
T.runUntil(function() return G.worldReady end, 900)
if G.botsClear then G.botsClear() end
local KEY = "t72b3"
T.fakeImport(KEY)
local me = T.join("P1", 8721, true)
T.runUntil(function() return G.round and (G.round.phase == "prep" or G.round.phase == "battle") end, 30)
local P = G.P[me]
P.team = "def"
me.Team = G.TEAM.def
me.Neutral = false
me:SetAttribute("Side", "def")
G.pushOne(P)
R.run(1)
local C = T.C
if C.menuShown and C.menuShown() then C.menuEnter() end
T.actAs(me, "deploy", "rifle", "base")
R.run(1.5)
local RS = R.services.ReplicatedStorage
local VD = R.require(RS:FindFirstChild("VehDefs"))
local W = R.require(RS:FindFirstChild("WtDamage"))
local Map = G.Map
local def = VD.get(KEY)
local hrp = me.Character and me.Character:FindFirstChild("HumanoidRootPart")
local hp = hrp and hrp.Position or V3(0, 0, 0)
local bx, bz = hp.X + 60, hp.Z + 40

local msgs = {}
G.R.Msg.OnClientEvent:Connect(function(kind, key) msgs[#msgs + 1] = key end)
local lastHit = nil
G.R.Drive.OnClientEvent:Connect(function(m) if type(m) == "table" and m.op == "wtHit" then lastHit = m end end)
local function saw(key)
  for _, k in ipairs(msgs) do if k == key then return true end end
  return false
end
local function newTank(team, x, z)
  local e = G.newVehicle(team, KEY, G.vehBaseAt(def, x, z, V3(0, 0, -1)))
  R.run(0.05)
  return e
end
-- 从车的右侧（+X）正对车体打一发（同 wtsub.lua 的打法）；src 谁打的
local function shoot(e, am, src, opt)
  opt = opt or {}
  local base = e.root.CFrame * CF(0, -def.H / 2, 0)
  local hy = (def.hullH or def.H * 0.55) * (opt.y or 0.8)
  local pL = V3(def.W / 2, hy, opt.z or 0)
  local pos = base:PointToWorldSpace(pL)
  local dir = base:VectorToWorldSpace(V3(-1, 0, 0))
  local s = { w = { ammo = am, kind = "shell" }, vel = dir * 1500, p0 = pos - dir * 1000, kind = "shell", src = src, penK = opt.penK }
  lastHit = nil
  local r = G.wtShellHit(e, s, { Position = pos, Normal = base:VectorToWorldSpace(V3(1, 0, 0)), Instance = e.root })
  R.run(0.05)
  return r
end
local function crewHurt(e)
  local n = 0
  for _, c in ipairs(e.wt and e.wt.crew or {}) do if c.hp < 100 then n = n + 1 end end
  return n
end

print("① 误伤")
do
  G.wtCost(P, KEY, "tank")   -- 建这一局的 SP 账
  P.wtm.sp = 1000
  local ally = newTank("def", bx, bz)
  local mine = { P = P, team = "def", name = "P1" }
  local r = shoot(ally, "bm60", mine)
  check(r == true and crewHurt(ally) > 0, "真人的炮弹打穿自己人的车：乘员照样伤（" .. crewHurt(ally) .. " 个）")
  check(saw("wt.ffHit"), "打的人收到「误伤友军」")
  local n = 0
  while ally.alive and n < 14 do
    n = n + 1
    shoot(ally, "bm60", mine, { z = def.L * (((n % 5) - 2) * 0.12), y = (n % 2 == 0) and 0.6 or 0.85 })
  end
  check(not ally.alive, "车组打到不够了：判毁（" .. n .. " 发；原来判不了毁，车组死光的车还在跑）")
  check(P.wtm.sp == 1000 - (G.Config.Wt.ffSp or 200), "打掉自己人：扣 " .. (G.Config.Wt.ffSp or 200) .. " SP（现在 " .. tostring(P.wtm.sp) .. "）")
  check(saw("wt.ffKill"), "打的人收到「你击毁了友军」")
  check((P.wtm.vk or 0) == 0, "不记击毁")
  -- 电脑车打的：停在车上、不伤
  local ally2 = newTank("def", bx + 40, bz)
  local r2 = shoot(ally2, "bm60", { team = "def", name = "AI", bot = {} })
  check(r2 == true and crewHurt(ally2) == 0 and ally2.alive, "电脑车的炮弹打到自己人：停在车上、不伤")
  if ally2.alive then G.removeEnt(ally2) end
  -- 误伤关着：真人打的也不伤
  G.Config.Wt.ff = false
  local ally3 = newTank("def", bx + 80, bz)
  shoot(ally3, "bm60", mine)
  check(crewHurt(ally3) == 0, "误伤关着（Config.Wt.ff = false）：真人打的也不伤")
  G.Config.Wt.ff = true
  if ally3.alive then G.removeEnt(ally3) end
end

print("② 弹跳陷阱")
do
  -- 穿深按剩下的速度降：同一处、同一发，跳开过的（penK 0.37）报的穿深只有三成七
  local e1 = newTank("atk", bx, bz + 60)
  shoot(e1, "bm60", { P = P, team = "def", name = "P1" })
  local p1 = lastHit and lastHit.pen
  if e1.alive then G.removeEnt(e1) end
  local e2 = newTank("atk", bx, bz + 60)
  shoot(e2, "bm60", { P = P, team = "def", name = "P1" }, { penK = 0.37 })
  local p2 = lastHit and lastHit.pen
  if e2.alive then G.removeEnt(e2) end
  print(string.format("   穿深：原样 %s、跳开过的 %s", tostring(p1), tostring(p2)))
  check(p1 and p2 and math.abs(p2 / p1 - 0.37) < 0.03, "跳开过的穿甲弹：穿深按剩下的速度降（× 0.37）")
  -- 真的打一发擦着炮塔侧面过去（入射角大到一定跳开）：跳开以后 trapOk、penK；破甲弹跳开不再伤
  local tgt = newTank("atk", bx, bz + 120)
  local found = nil
  local c0 = tgt.root.CFrame.Position
  -- 四面八方、高低几个角度往车上打：找一条打在板上一定跳开的（跳弹机会 1，不是履带）。射线用服务器炮弹每一步走的那一套 G.castThrough
  --   （先碰到车的命中盒、再按真外形找板；原来只按 G.wtShapeRay 找，板子伸出命中盒外面的那条线，真打的时候碰不到车，一直不跳）
  local cp = R.RaycastParams.new()
  cp.FilterType = R.Enum.RaycastFilterType.Exclude
  cp.FilterDescendantsInstances = {}
  for _, el in ipairs({ 0, 10, 20, 30, -10 }) do
    for az = 0, 350, 10 do
      for _, off in ipairs({ V3(0, 0, 0), V3(0, 1.5, 0), V3(0, 3, 0), V3(2, 1, 0), V3(-2, 1, 0), V3(0, 1, 4), V3(0, 1, -4) }) do
        local d = V3(math.cos(math.rad(el)) * math.sin(math.rad(az)), math.sin(math.rad(el)), math.cos(math.rad(el)) * math.cos(math.rad(az)))
        local o = c0 + off - d * 80
        local res = G.castThrough(o, d * 160, cp, {}, { ammo = "bm60", kind = "shell" }, {})
        local H = res and res.plate
        if H and G.entOf(res.Instance) == tgt and H.zone ~= "trk" and not H.trk and (H.rp or 0) >= 0.999 then found = { o = o, d = d, lb = H.label } break end
      end
      if found then break end
    end
    if found then break end
  end
  check(found ~= nil, "找到一条一定跳开的擦边弹道（打在 " .. tostring(found and found.lb) .. "）")
  if found then
    local function fireTrap(am)
      local s = G.launch({ kind = "shell", pos = found.o, vel = found.d * 1500, grav = false, w = { ammo = am, kind = "shell", dmg = 600, cal = 0.3 },
        src = { P = P, team = "def", name = "P1" }, ignore = {}, life = 3 })
      local function flying() for _, x in ipairs(G.shots or {}) do if x == s then return true end end return false end
      T.runUntil(function() return s.ricocheted or not flying() end, 2, 1 / 120)
      s.gone = not flying()
      return s
    end
    local s1 = fireTrap("bm60")
    print(string.format("   穿甲弹：跳开 %s、还能再打中 %s、穿深剩 %.2f、跳了 %s 次", tostring(s1.ricocheted), tostring(s1.trapOk), s1.penK or -1, tostring(s1.ricN)))
    check(s1.ricocheted and s1.trapOk == true and s1.penK and math.abs(s1.penK - 0.5 ^ 1.43) < 0.01 and s1.ricN == 1, "穿甲弹跳开以后接着飞、还能再打中（穿深 × 0.37）")
    local s2 = fireTrap("heat125")
    check(s2.gone and not s2.ricocheted and not s2.trapOk, "破甲弹打在这么斜的板上：引信不发火、停在那里（不跳开接着飞、不再伤）")
  end
  if tgt.alive then G.removeEnt(tgt) end
end

print("③ 据点补弹")
do
  local pt = nil
  for _, s in pairs(G.points or {}) do if not s.off then pt = s break end end
  check(pt ~= nil, "有据点")
  if pt then
    pt.owner = "def"
    local e = newTank("def", pt.x, pt.z)
    if me.Character then me.Character:PivotTo(CF(pt.x + def.W / 2 + 4, Map.height(pt.x, pt.z) + 3, pt.z)) end
    R.run(0.3)
    T.act("enterVeh", e.id)
    R.run(1)
    check(e.driver == P, "坐进了据点里的车")
    T.runUntil(function() return G.round and G.round.phase == "battle" end, 180)   -- 补弹只在开战以后（对局自己走到开战，别硬改阶段：状态机会改回去）
    check(G.round.phase == "battle", "开战了")
    local wid = def.weapons[1]
    local st = e.wst[wid]
    local full = VD.W[wid].mag + (VD.W[wid].reserve or 0)
    st.mag, st.reserve = 0, 3
    local n0 = st.mag + st.reserve
    R.run(11)
    local n1 = st.mag + st.reserve
    print(string.format("   主炮：%d → %d 发（满 %d）、属性 WtRearm %s", n0, n1, full, tostring(e.model:GetAttribute("WtRearm"))))
    check(n1 >= n0 + 2 and n1 <= n0 + 3, "停在自己的据点里：主炮四秒左右补一发（只有一套补给在补：原来两套叠着、11 秒补了 4 发）")
    check(e.model:GetAttribute("WtRearm") == 1, "车上写着正在补给（WtRearm）")
    -- 开动了不补：另放一辆没人开的（没有客户端同步来回拽位置），服务器上每秒挪 6 格（补给按一秒挪不到 3 格算停着）
    local e2 = newTank("def", pt.x - 12, pt.z + 8)
    local st2 = e2.wst[wid]
    st2.mag, st2.reserve = 0, 2
    for _ = 1, 6 do
      G.moveEnt(e2, e2.root.CFrame * CF(6, 0, 0))
      R.run(1)
    end
    check(st2.mag + st2.reserve == 2 and e2.model:GetAttribute("WtRearm") == nil, "开动了：不补，补给提示收掉")
    R.run(6)
    check(st2.mag + st2.reserve >= 3 and e2.model:GetAttribute("WtRearm") == 1, "停下来几秒：接着补")
    if e2.alive then G.removeEnt(e2) end
    local n2 = st.mag + st.reserve
    -- 据点丢了：不补
    pt.owner = "atk"
    R.run(6)
    check(st.mag + st.reserve == n2 and e.model:GetAttribute("WtRearm") == nil, "据点不是自己队的：不补，补给提示收掉")
  end
end

T.summary()

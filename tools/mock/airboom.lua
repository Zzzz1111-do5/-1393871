-- 直升机、飞机被打掉照战雷炸（模拟器）：python3 tools/mock/run.py tools/mock/airboom.lua
--   用户 11-28 夜「目前直升机爆炸效果也弄的跟坦克一样吧」，又发了战雷 P-61 那段的截图（被机炮打中一团团火球连着炸开、机翼断开、
--   碎片拖着黑烟四散往下掉）：
--   （12-02 用户「我觉得飞机不需要直接变成残骸 先着火飞一会呗」：被打掉的都先着火接着飞——WreckWhy = burn，服务器定 WreckFly 秒、
--     WreckEnd 怎么收场；一大下打中的只飞一两秒就空中炸开。⑦ 专门看着火接着飞的那一段和三种收场）
--   ① 阿帕奇在天上被一大下打爆：先着火打着转飞一两秒（不当场烧黑），再空中一团团火球（3～5 团，坦克殉爆那几层）、碎片、桨叶全甩飞；
--      残骸往下掉，砸到地上照坦克殉爆（火球半径 ≥ 20 格、贴地尘云和烟团、碎块），残骸接着大火、浓烟柱烧，30 秒还在冒、80 秒收掉
--   ② 苏-27 在天上被一大下打中：先着火飞一两秒，再空中炸开、一边外翼断开甩出去
--   ⑦ 着火接着飞（机枪一点点磨死的）：照原样（不烧黑）、火舌和黑烟带开着、顺着飞（掉高度、掉速度都慢）；到 WreckFly 秒按 WreckEnd
--      收场——blast 空中炸开、烧黑、翻滚；wing 一边外翼烧断甩出去、往那边滚；dive 升力没了大半、机头往下栽；落地才烧黑
--   ③ 歼-10 没人开往下掉、撞地（服务器 crash）：WreckWhy = crash，空中不炸；服务器那一下 c = "wreck" 不另画（不叠两个），落地照坦克殉爆
--   ④ 飞行员被打昏（ko）：空中不炸、不着火
--   ⑥ 着火：火舌锁在着火的地方往后吹、一整条黑烟带（挂十秒以上）、漏油白雾；残骸的火和烟往速度反方向拖
--   ⑤ 物理（12-02）：残骸接着被打掉那一刻的速度往前冲（服务器记 WreckV）、擦地以后滑一段才停；空中碎块受着和速度反向的空气阻力
--   没有报错
local T = dofile(MOCK_DIR .. "/common.lua")
pcall(function() io.stdout:setvbuf("line") end)
local R, V3 = T.R, T.V3
local check = T.check

local G = T.boot()
G.fortsHold = true
G.navyNoAI = true
G.aiVehOff = true
G.Config.Bots.minPerTeam = 0
T.runUntil(function() return G.worldReady end, 900)
if G.botsClear then G.botsClear() end   -- 电脑步兵（Bots.lua）12-01 删了
local me = T.join("P1", 8412, true)
T.runUntil(function() return G.round ~= nil and G.P[me] ~= nil end, 30)
local C = T.C
T.leaveMenu()
R.run(1)
local cam = R.services.Workspace.CurrentCamera
local Map = G.Map
local stat = C.wreckStat or {}
local e0 = #R.errors

-- 镜头前方 dist 格、离地 up 格的一点
local function spot(dist, up)
  local c = cam.CFrame
  local f = c.LookVector
  f = V3(f.X, 0, f.Z)
  f = (f.Magnitude > 0.1) and f.Unit or V3(0, 0, -1)
  local p = c.Position + f * dist
  local gy = math.max(Map.ground(p.X, p.Z), 0)
  return V3(p.X, gy + up, p.Z), f
end
local function viewOf(e)
  return C.viewById and C.viewById(e.id)
end
local function spawnAt(id, dist, up, spd)
  local p, f = spot(dist, up)
  local e = G.spawnAircraftAir("def", id, R.CFrame.lookAt(p, p + f), nil, nil, nil, spd or 0)
  T.runUntil(function() local v = e and viewOf(e) return v ~= nil and v.M ~= nil end, 10, 1 / 30)
  return e, e and viewOf(e)
end
local function logged(name)
  local n = 0
  for _, x in ipairs(C.vfx.log or {}) do if x.name == name then n = n + 1 end end
  return n
end
local function waitDown(id, secs)
  T.runUntil(function()
    local w = C.airWreckView and C.airWreckView(id)
    return w ~= nil and w.wreck ~= nil and w.wreck.down == true
  end, secs or 30, 1 / 30)
  return C.airWreckView and C.airWreckView(id)
end

print("① 阿帕奇在天上被一大下打爆：空中炸开、桨叶甩飞，落地照坦克殉爆，残骸烧一分多钟")
do
  local e, v = spawnAt("ah64e", 260, 160)
  check(e ~= nil and v ~= nil, "天上摆了一架阿帕奇（客户端有它的样子）")
  if e and v then
    local id = e.id
    local nBl = #(v.M.blades or {})
    local ab0, ac0, ch0, db0 = stat.airBlast or 0, stat.airCrash or 0, stat.chunks or 0, C.wtaDebris and C.wtaDebris() or 0
    C.vfx.logOn = true
    C.vfx.log = {}
    G.damageEnt(e, 1e9, { team = "atk", name = "测试" })
    local fly = e.model:GetAttribute("WreckFly")
    check(e.model:GetAttribute("WreckWhy") == "burn" and e.model:GetAttribute("WreckEnd") == "blast" and fly and fly <= 2.5,
      string.format("服务器：一大下打中——先着火飞 %.1f 秒再空中炸开（WreckWhy %s、WreckEnd %s）", fly or -1, tostring(e.model:GetAttribute("WreckWhy")), tostring(e.model:GetAttribute("WreckEnd"))))
    R.run(0.5, 1 / 30)
    check((stat.airBlast or 0) == ab0 and v.wreck ~= nil and v.wreck.fire.on0 and not v.charred and #(v.M.blades or {}) == nBl,
      "头一两秒：着火打着转飞，还没炸、没烧黑、桨叶还在")
    R.run((fly or 2) - 0.5 + 0.7, 1 / 30)
    local nCore = logged("wCore")
    print(string.format("   空中：火球 %d 团（每团一层火球芯）、碎片 %d 块、甩飞的桨叶 %d / %d 片", nCore, (stat.chunks or 0) - ch0, (C.wtaDebris and C.wtaDebris() or 0) - db0, nBl))
    check((stat.airBlast or 0) == ab0 + 1 and nCore >= 3, "空中一团团火球连着炸开（" .. nCore .. " 团）")
    check(logged("wSoot") >= 3 and logged("wHeart") >= 3, "每团都有白热的芯、裹着的黑烟（同坦克殉爆）")
    check((stat.chunks or 0) > ch0, "碎片甩出去")
    check(v.M.bladesGone == true and nBl > 0 and (C.wtaDebris and C.wtaDebris() or 0) >= db0 + nBl, "主旋翼、尾桨的桨叶全甩飞")
    check(v.charred == true, "炸开这一下烧黑")
    C.vfx.log = {}
    local w = waitDown(id, 30)
    check(w ~= nil, "残骸掉到地上了")
    if w then
      local W = w.wreck
      print(string.format("   落地：火球半径 %.0f 格（样子 %s）、尘云 %d 团、立体烟团 %d 团", stat.lastAirCrashR or 0, tostring(stat.last), logged("eCloud"), logged("eBillow")))
      check((stat.airCrash or 0) == ac0 + 1 and (stat.lastAirCrashR or 0) >= 20, "砸到地上照坦克殉爆炸（火球 ≥ 20 格）")
      check(logged("wCore") >= 1 and logged("eCloud") >= 3 and logged("eBillow") >= 3, "火球、四周尘云、立体烟团都有")
      check(W.big ~= nil and W.big.f.Rate > 0 and W.big.b.Rate > 0, "残骸烧起来：大火、浓烟柱")
      R.run(30, 1 / 10)
      w = C.airWreckView and C.airWreckView(id)
      check(w ~= nil and w.wreck.big ~= nil and w.wreck.big.b.Rate > 0 and w.wreck.big.h.Parent ~= nil, "30 秒还在冒浓烟")
      R.run(52, 1 / 10)
      w = C.airWreckView and C.airWreckView(id)
      check(w == nil, "80 秒以后收掉")
    end
    C.vfx.logOn = false
  end
end

print("② 苏-27 在天上被打爆：空中炸开、一边外翼断开甩出去")
do
  local e, v = spawnAt("su27", 300, 200, 120)
  check(e ~= nil and v ~= nil, "天上摆了一架苏-27")
  if e and v then
    local ab0, db0 = stat.airBlast or 0, C.wtaDebris and C.wtaDebris() or 0
    G.damageEnt(e, 1e9, { team = "atk", name = "测试" })
    local fly = e.model:GetAttribute("WreckFly")
    check(e.model:GetAttribute("WreckWhy") == "burn" and e.model:GetAttribute("WreckEnd") == "blast" and fly and fly <= 2.5,
      string.format("服务器：一大下打中——先着火飞 %.1f 秒再空中炸开", fly or -1))
    R.run((fly or 2) + 0.7, 1 / 30)
    local gone = v.M.wingGone or {}
    check((stat.airBlast or 0) == ab0 + 1, "空中炸开")
    check((gone.L or gone.R) and (C.wtaDebris and C.wtaDebris() or 0) > db0, "一边外翼断开甩出去（" .. (gone.L and "左" or (gone.R and "右" or "没断")) .. "）")
  end
end

print("③ 歼-10 没人开往下掉、撞地：空中不炸，服务器那一下不另画，落地照坦克殉爆")
do
  local e, v = spawnAt("j10", 240, 60, 60)
  check(e ~= nil and v ~= nil, "低空摆了一架没人开的歼-10")
  if e and v then
    local id = e.id
    local ab0, ac0 = stat.airBlast or 0, stat.airCrash or 0
    C.vfx.logOn = true
    C.vfx.log = {}
    T.runUntil(function() return not e.alive end, 20, 1 / 30)
    check(not e.alive and e.model:GetAttribute("WreckWhy") == "crash", "服务器判撞地 WreckWhy = crash（" .. tostring(e.model:GetAttribute("WreckWhy")) .. "）")
    local w = waitDown(id, 15)
    R.run(0.5, 1 / 30)
    local eBall = logged("eBall")
    local mine = 0
    for i = ac0 + 1, #(stat.crashIds or {}) do if stat.crashIds[i] == tostring(id) then mine = mine + 1 end end
    print(string.format("   空中炸开 %d 次、坠地爆炸 %d 次（这一架 %d 次；%s）、服务器那一下的普通火球 %d 层", (stat.airBlast or 0) - ab0, (stat.airCrash or 0) - ac0, mine,
      table.concat(stat.crashIds or {}, ",", ac0 + 1), eBall))
    check((stat.airBlast or 0) == ab0, "撞地的空中不炸")
    check(w ~= nil and mine == 1, "落地照坦克殉爆炸（这一架只炸一次；别的那几架是前面打下来、这时候才落地的）")
    check(eBall == 0, "服务器撞地那一下（c = wreck）没再叠一个普通爆炸")
    C.vfx.logOn = false
  end
end

print("④ 飞行员被打昏（ko）：空中不炸、不着火")
do
  local e, v = spawnAt("su27", 300, 220, 120)
  if e and v then
    local ab0 = stat.airBlast or 0
    e.wta.koT = os.clock()
    e.wta.lastT = nil
    e.onDeath(e, { team = "atk", name = "测试" })
    R.run(0.5, 1 / 30)
    local W = v.wreck
    check(e.model:GetAttribute("WreckWhy") == "ko", "服务器 WreckWhy = ko（" .. tostring(e.model:GetAttribute("WreckWhy")) .. "）")
    check((stat.airBlast or 0) == ab0 and W ~= nil and W.fire ~= nil and W.fire.on0 == false and W.smoke.on0 == false, "空中不炸、不着火、不冒烟")
  else
    check(false, "天上摆了一架苏-27")
  end
end

print("⑤ 物理（12-02「飞机爆炸后不符合物理引擎」）：接着被打掉那一刻的速度往前冲、落地后滑一段；空中碎块受按速度平方的阻力")
do
  local e, v = spawnAt("j10", 900, 140, 300)
  check(e ~= nil and v ~= nil, "天上摆了一架歼-10（每秒 300 格往前飞）")
  if e and v then
    local id = e.id
    e.wta.koT = os.clock()   -- 飞行员昏迷：机体是好的，滑翔着掉
    e.wta.lastT = nil
    local p0 = v.cf.Position
    e.onDeath(e, { team = "atk", name = "测试" })
    local wv = e.model:GetAttribute("WreckV")
    check(R.typeof(wv) == "Vector3" and (wv - (e.vel or V3(0, 0, 0))).Magnitude < 1e-3 and wv.Magnitude > 250,
      string.format("服务器记下被打掉那一刻的速度（WreckV %.0f 格 / 秒）", R.typeof(wv) == "Vector3" and wv.Magnitude or -1))
    R.run(0.5, 1 / 30)
    local W = v.wreck
    local q = v.cf.Position
    local hd = V3(q.X - p0.X, 0, q.Z - p0.Z).Magnitude
    check(W ~= nil and W.body ~= nil and hd > 300 * 0.5 * 0.8, string.format("半秒里残骸接着往前冲了 %.0f 格（原来别人的飞机常常一下停在半空、竖着掉）", hd))
    local hitP, restP = nil, nil
    T.runUntil(function()
      local w = C.airWreckView and C.airWreckView(id)
      local B = w and w.wreck and w.wreck.body
      if B and B.everContact and not hitP then hitP = B.cf.Position end
      return w ~= nil and w.wreck ~= nil and w.wreck.down == true
    end, 60, 1 / 30)
    local w = C.airWreckView and C.airWreckView(id)
    if w and w.wreck and w.wreck.body then restP = w.wreck.body.cf.Position end
    local slid = (hitP and restP) and V3(restP.X - hitP.X, 0, restP.Z - hitP.Z).Magnitude or 0
    check(hitP ~= nil and restP ~= nil and slid > 60, string.format("擦地以后接着滑了 %.0f 格才停（原来砸到地上那一帧就钉住）", slid))
    check(w ~= nil and w.wreck.crashed == true, "落地照坦克殉爆炸")
  end
end
do
  R.run(17, 1 / 10)   -- 前面几下大爆炸占着「同时最多三个」的名额（16 秒后放出来）：等放完再炸，才有碎块
  local e, v = spawnAt("su27", 600, 260, 200)
  if e and v then
    local list = C.wreckChunkList and C.wreckChunkList() or {}
    local n0 = #list
    G.damageEnt(e, 1e9, { team = "atk", name = "测试" })
    R.run((e.model:GetAttribute("WreckFly") or 0) + 0.35, 1 / 30)   -- 先着火飞一两秒，再空中炸开
    list = C.wreckChunkList and C.wreckChunkList() or {}
    local nAir, nDrag = 0, 0
    for i = n0 + 1, #list do
      local c = list[i]
      if c.air then
        nAir = nAir + 1
        local vel = c.p.AssemblyLinearVelocity
        local f = c.vf and c.vf.Force
        if f and vel.Magnitude > 1 and V3(f.X, 0, f.Z):Dot(V3(vel.X, 0, vel.Z)) < 0 then nDrag = nDrag + 1 end
      end
    end
    check(nAir > 0 and nDrag == nAir, string.format("空中炸开的碎块 %d 块都受着和速度反向的空气阻力（%d 块）", nAir, nDrag))
  end
end

print("⑥ 着火（12-02「包括着火啥的」「跟战雷做到一样」）：火舌锁在着火的地方往后吹、后面一整条黑烟带；漏油一条白雾；着火掉下去的残骸火和烟往速度反方向拖")
do
  local e, v = spawnAt("j10", 500, 200, 300)
  check(e ~= nil and v ~= nil, "天上摆了一架歼-10")
  if e and v then
    e.model:SetAttribute("WtaFire", true)
    e.model:SetAttribute("WtaLeak", "L")
    R.run(0.5, 1 / 30)
    local beams, locked, trails, longT, leakT = 0, 0, 0, 0, 0
    for _, x in ipairs(v.M.model:GetDescendants()) do
      if x:IsA("Beam") and x.Enabled and x.Texture ~= "" then beams = beams + 1 end
      if x:IsA("ParticleEmitter") and x.Enabled and x.LockedToPart then locked = locked + 1 end
      if x:IsA("Trail") and x.Enabled then
        trails = trails + 1
        if x.Lifetime >= 10 then longT = longT + 1 end
        if x.Lifetime <= 4 then leakT = leakT + 1 end
      end
    end
    print(string.format("   火舌：柔光芯 %d 道、锁在挂点上的火 %d 层；烟带 %d 条（挂十秒以上的黑烟 %d、油雾 %d）", beams, locked, trails, longT, leakT))
    check(beams >= 1 and locked >= 2, "火舌：一道柔光芯 + 锁在挂点上往后吹的火（不是留在原地的一颗颗火球）")
    check(longT >= 1, "后面一整条黑烟带，在空中挂十秒以上")
    check(leakT >= 1, "漏油：机翼上一条白色油雾")
    e.model:SetAttribute("WtaLeak", nil)
    e.onDeath(e, { team = "atk", name = "测试" })   -- 着着火被打掉：burn，先接着飞几秒
    R.run(0.6, 1 / 30)
    local W = v.wreck
    local h = W and W.h
    local vv = W and W.body and W.body.v
    check(W ~= nil and W.fire ~= nil and W.fire.on0 and W.smoke.on0, "残骸：火舌、黑烟带开着")
    check(h ~= nil and vv ~= nil and vv.Magnitude > 10 and h.CFrame.LookVector:Dot(vv.Unit) > 0.95, "挂点朝着速度：火和烟往速度反方向拖")
  end
end

print("⑦ 着火接着飞（12-02「我觉得飞机不需要直接变成残骸 先着火飞一会呗」）：照原样、拖着火和黑烟顺着飞，到点三种收场")
do
  local ok0 = true
  for _, endK in ipairs({ "blast", "wing", "dive" }) do
    R.run(1, 1 / 10)
    local e, v = spawnAt("su27", 700, 600, 260)
    check(e ~= nil and v ~= nil, "天上摆了一架苏-27（离地 600 格、每秒 260 格）——这一架收场：" .. endK)
    if e and v then
      local ab0 = stat.airBlast or 0
      -- 机枪一点点磨死的（最后一下不大）：服务器定 burn、飞三秒半到八秒；收场这里指定一种
      G.wtRaw = true
      G.damageEnt(e, 1e9, { team = "atk", name = "测试" })
      G.wtRaw = nil
      local fly = e.model:GetAttribute("WreckFly")
      check(e.model:GetAttribute("WreckWhy") == "burn" and fly and fly >= 3.5 and fly <= 8 and e.model:GetAttribute("WreckEnd") ~= nil,
        string.format("服务器：WreckWhy %s、着火飞 %.1f 秒、收场 %s", tostring(e.model:GetAttribute("WreckWhy")), fly or -1, tostring(e.model:GetAttribute("WreckEnd"))))
      e.model:SetAttribute("WreckEnd", endK)
      e.model:SetAttribute("WreckFly", 3.5)
      local col0 = {}
      for _, it in ipairs(v.M.items) do if it.p:IsA("BasePart") and it.p.Transparency < 1 then col0[it.p] = it.p.Color end end
      R.run(0.1, 1 / 30)
      local W = v.wreck
      local B = W and W.body
      local p0, sp0 = B and B.cf.Position, B and B.v.Magnitude
      R.run(2.4, 1 / 30)
      local same = 0
      local total = 0
      for p, c in pairs(col0) do
        total = total + 1
        if p.Color == c then same = same + 1 end
      end
      local drop = (p0 and B) and (p0.Y - B.cf.Position.Y) or -1
      local sp1 = B and B.v.Magnitude or 0
      print(string.format("   着火飞 2.4 秒：掉了 %.0f 格高度、速度 %.0f → %.0f 格 / 秒、颜色没变的零件 %d / %d", drop, sp0 or -1, sp1, same, total))
      check(W ~= nil and W.fly ~= nil and not W.fly.done and not v.charred and same == total, "这一段照原样（没烧黑）")
      check(W ~= nil and W.fire.on0 and W.smoke.on0, "火舌、黑烟带开着")
      check((stat.airBlast or 0) == ab0 and not W.crashDone, "还没炸、没落地")
      check(drop > -20 and drop < 120 and sp1 > (sp0 or 0) * 0.6, "顺着飞：掉高度、掉速度都慢（不是一被打掉就栽下去）")
      local lk = B and B.cf.LookVector
      check(lk ~= nil and B.v.Magnitude > 1 and lk:Dot(B.v.Unit) > 0.9, "机头顺着飞的方向（不翻滚）")
      R.run(1.4, 1 / 30)
      check(W.fly.done and W.endK == endK, "到点收场：" .. tostring(W.endK))
      if endK == "blast" then
        check((stat.airBlast or 0) == ab0 + 1 and v.charred == true, "空中炸开、这一下烧黑")
        check(B.cl == 0 and B.w.Magnitude > 0.8, string.format("没了气动外形，翻滚着掉（角速度 %.1f）", B.w.Magnitude))
      elseif endK == "wing" then
        local gone = v.M.wingGone or {}
        check(gone.L or gone.R, "一边外翼烧断甩出去（" .. (gone.L and "左" or (gone.R and "右" or "没断")) .. "）")
        check(B.roll ~= 0 and ((gone.L and B.roll < 0) or (gone.R and B.roll > 0)), "往断的那边滚")
        check(not v.charred, "空中还没烧黑（落地才烧黑）")
      else
        check(B.cl < (W.fly.cl or 1) * 0.2 and not v.charred, "升力没了大半、机头往下栽；还没烧黑")
      end
      local id = e.id
      local w = waitDown(id, 40)
      check(w ~= nil and w.wreck.crashed == true and v.charred == true, "落地照坦克殉爆炸、烧黑")
    else
      ok0 = false
    end
  end
end

R.run(1)
check(#R.errors == e0, "没有报错：" .. table.concat(R.errors, " | ", e0 + 1):sub(1, 800))
T.summary()

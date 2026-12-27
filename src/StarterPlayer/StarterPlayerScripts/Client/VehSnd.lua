--!optimize 2
-- 全面大战场（客户端）——载具上那些零碎的声音（第一百零三包；用户 12-27「全面把这个游戏的特效和音效做到极致」）
--   原来开坦克只有发动机和履带，下面这些全是哑的：
--   · 炮塔方向机：转得越快电机声越高，停下来马上收；炮管俯仰是另一台小电机；老坦克的机构慢半拍、沉一点
--   · 履带车急转、原地转向：销子干磨的吱一声；急刹车：制动器低沉的一声哼；轮式车刹停：气刹「嗤」一下放气
--   · 着火的车、残骸：大火呼呼地烧、里面噼啪响（最近的四处；火小了声音跟着小）；自己的车着火车里听得到
--   · 修车：棘轮扳手、风炮、锤子敲履带销，零点九到一秒六一下，修好那一声在 SfxMix.lua
--   · 开飞机：起落架、襟翼、弹舱门的电机声，到位「咔」一下锁住；过载大了飞行员憋气、用力吐气（战雷也有），机身嘎吱响
--   · 别人的导弹从旁边飞过去：呼地一下（Fx.lua 每帧问 G.mslFlyby）
--   全是量过响度的真录音（SoundLib.lua）；录音没载上就不响，不用别的顶
local VehSnd = {}

function VehSnd.init(G)
  local clamp, abs = math.clamp, math.abs
  local lv = G.engLv or function(db) return 10 ^ ((db + 20) / 20) end
  local function smooth(a, b, x)
    local k = clamp((x - a) / (b - a), 0, 1)
    return k * k * (3 - 2 * k)
  end
  local stat = { squeal = 0, groan = 0, brake = 0, fix = 0, breath = 0, creak = 0, flyby = 0, lock = 0 }

  -- 一条常驻的循环（2D）：要响才建，静了三秒就拆
  local live = {}
  local function hold(name, key, mult, speed, group, dt, up, down)
    local h = live[name]
    if not h then
      if mult < 0.002 or not (G.engLoop and G.ownSndGroups) then return end
      local g = G.ownSndGroups()
      local l = G.engLoop(key, nil, (group == "out") and g.out or g.cab, math.random() * 0.6)
      if not l then return end
      h = { l = l, k = 0, idle = 0 }
      live[name] = h
    end
    local rate = (mult > h.k) and (up or 18) or (down or 9)
    h.k += (mult - h.k) * math.min(1, dt * rate)
    if h.k < 0.003 and mult < 0.003 then
      h.idle += dt
      h.l.set(0, nil)
      if h.idle > 3 then h.l.kill() live[name] = nil end
      return
    end
    h.idle = 0
    h.sp = (h.sp or speed) + (speed - (h.sp or speed)) * math.min(1, dt * 14)
    h.l.set(h.k, h.sp)
  end
  local function drop(name)
    local h = live[name]
    if h then h.l.kill() live[name] = nil end
  end
  local function one(key, vol, sp, group, delay)
    if not (G.ownOnce and G.ownSndGroups) then return nil end
    local g = G.ownSndGroups()
    return G.ownOnce(key, sp or 1, vol, (group == "out") and g.out or g.cab, delay)
  end
  local function angD(a, b) return (a - b + 180) % 360 - 180 end

  ---------------------------------------------------------------- 开着的地面车
  local D = nil   -- { em, ty, gp, v, acc }
  local function stepDriveSnd(dt)
    local st = G.drive
    if not (st and st.d and st.em and not G.fly) or (st.em:GetAttribute("Hp") or 1) <= 0 then
      if D then
        D = nil
        for _, n in ipairs({ "turret", "elev", "burn" }) do drop(n) end
      end
      return
    end
    local now = os.clock()
    if not D or D.em ~= st.em then D = { em = st.em, ty = st.ty or 0, gp = st.gp or 0, v = abs(st.speed or 0), acc = 0, r1 = 0, r2 = 0, vPk = 0 } end
    local d = st.d
    local inside = (st.sight and true) or (G.interiorOn and G.interiorOn()) or false
    -- 炮塔、炮管
    local ty, gp = st.ty or 0, st.gp or 0
    if dt > 0 then
      local a, b = abs(angD(ty, D.ty)) / dt, abs(gp - D.gp) / dt
      if a > 400 then a = 0 end   -- 换炮塔、重置：不是转过去的
      if b > 200 then b = 0 end
      D.r1 += (a - D.r1) * math.min(1, dt * 20)
      D.r2 += (b - D.r2) * math.min(1, dt * 16)
    end
    D.ty, D.gp = ty, gp
    local tr = d.turret and d.turret.trav or 30
    local k1 = clamp(D.r1 / math.max(tr, 6), 0, 1)
    local slow = (tr < 20) and 0.84 or 1
    hold("turret", "turretMot", (D.r1 > 0.6) and lv((inside and -30 or -34) + 6 * k1 ^ 0.6) or 0, slow * (0.7 + 0.5 * k1), nil, dt, 26, 14)
    local k2 = clamp(D.r2 / 20, 0, 1)
    hold("elev", "servo", (D.r2 > 1.2) and lv((inside and -38 or -43) + 7 * k2) or 0, 0.9 + 0.35 * k2, nil, dt, 20, 10)
    -- 履带、刹车
    local v = abs(st.speed or 0)
    if dt > 0 then D.acc += ((v - D.v) / dt - D.acc) * math.min(1, dt * 7) end
    D.v = v
    D.vPk = math.max(v, D.vPk - dt * 9)
    local air = st.airS ~= nil
    if d.arch ~= "wheeled" and not air then
      local turn = G.engOwnTurn and G.engOwnTurn() or 0
      if turn > 0.55 and v < 17 and now > (D.sqT or 0) then
        D.sqT = now + 0.45 + math.random() * 1.3
        if math.random() < 0.75 then
          stat.squeal += 1
          one("squeal", (0.35 + 0.5 * turn) * (inside and 0.55 or 1), 0.92 + math.random() * 0.2, "out")
        end
      end
    end
    if D.acc < -9 and v > 5 and not air and now > (D.grT or 0) then
      D.grT = now + 2.4
      stat.groan += 1
      one("groan", clamp(0.4 + (-D.acc - 9) / 26, 0.4, 1), (d.mass or 40) < 26 and 1.15 or 0.95, "out")
    end
    if d.arch == "wheeled" and (d.mass or 0) > 9 and v < 0.8 and D.vPk > 5 and now > (D.abT or 0) then
      D.abT, D.vPk = now + 4, 0
      stat.brake += 1
      one("airBrake", 1, 1, "out", 0.12)
    end
    -- 自己的车着火：车里噼啪响
    hold("burn", "fireCrk", (st.em:GetAttribute("WtF") == true) and lv(-25) or 0, 0.96, nil, dt, 2.5, 1.5)
    -- 修车
    if (st.em:GetAttribute("WtFix") ~= nil or st.em:GetAttribute("WtTrk") ~= nil) and v < 1.5 then
      if now > (D.fxT or 0) then
        local r = math.random()
        local key = (r < 0.42 and "fixRatchet") or (r < 0.68 and "fixImpact") or "fixHammer"
        if key == D.fxK then key = (key == "fixRatchet") and "fixHammer" or "fixRatchet" end   -- 别连着两下一样的
        D.fxK, D.fxT = key, now + ((key == "fixRatchet") and 1.5 or 0.95) + math.random() * 0.55
        stat.fix += 1
        one(key, inside and 0.7 or 1, 1, "out")
      end
    else D.fxT = now + 0.25 end
  end

  ---------------------------------------------------------------- 开着的飞机
  local A = nil
  local function stepFlySnd(dt)
    local st = G.fly
    if not (st and st.d and st.em) or st.crashed or st.uav then
      if A then
        A = nil
        for _, n in ipairs({ "gear", "flap", "bay" }) do drop(n) end
      end
      return
    end
    local now = os.clock()
    if not A or A.em ~= st.em then A = { em = st.em, gear = st.gear or 0, flap = st.flapK or 0, bay = st.bay or 0, bayS = st.bayS or 0, g = 1, mv = {} } end
    local function moving(name, key, x, db, sp, clunk)
      local x0 = A[key]
      A[key] = x
      local m = dt > 0 and abs(x - x0) / dt > 0.02
      hold(name, "servo", m and lv(db) or 0, sp, nil, dt, 14, 8)
      if A.mv[key] and not m and clunk > 0 then   -- 到位：锁上「咔」一下
        stat.lock += 1
        one("rackClunk", clunk, 0.95 + math.random() * 0.1)
      end
      A.mv[key] = m
    end
    moving("gear", "gear", st.gear or 0, -31, 0.82, 0.6)
    moving("flap", "flap", st.flapK or 0, -35, 1.16, 0)
    local bay = math.max(st.bay or 0, 0) + math.max(st.bayS or 0, 0)
    moving("bay", "bay", bay, -33, 0.98, 0.45)
    -- 过载
    if st.d.kind == "jet" and st.pilot then
      A.g += ((st.gLoad or 1) - A.g) * math.min(1, dt * 5)
      local g = abs(A.g)
      if g > 5.2 then
        A.strain = math.min(1.5, (A.strain or 0) + dt * 0.8)
        if now > (A.brT or 0) then
          A.brIn = not A.brIn
          local k = clamp((g - 5) / 3.5, 0.35, 1.1)
          stat.breath += 1
          one(A.brIn and "breathIn" or "breathOut", k, 1.02)
          A.brT = now + (A.brIn and 1.5 or 1.15) - 0.25 * k
        end
      elseif (A.strain or 0) > 0.8 and g < 4 then   -- 松杆：长出一口气
        A.strain, A.brIn, A.brT = 0, false, now + 0.8
        stat.breath += 1
        one("breathOut", 0.8, 0.94)
      else
        A.strain = math.max(0, (A.strain or 0) - dt)
      end
      if g > 6.3 and now > (A.crT or 0) then
        A.crT = now + 1.4 + math.random() * 2.4
        stat.creak += 1
        one("airframe", 0.16 + 0.1 * clamp((g - 6) / 3, 0, 1), 0.7 + math.random() * 0.25)
      end
    end
  end

  ---------------------------------------------------------------- 火
  local fires, fireT = {}, 0
  local FMAX, FR = 4, 430
  local function dropFire(v)
    local f = fires[v]
    if not f then return end
    f.a.kill()
    if f.b then f.b.kill() end
    fires[v] = nil
  end
  local function stepFires(dt)
    local cam = workspace.CurrentCamera
    if not (cam and G.views and G.engLoop) then return end
    local cp = cam.CFrame.Position
    fireT -= dt
    if fireT <= 0 then
      fireT = 0.4
      local L = {}
      for em, v in pairs(G.views) do
        local M = v.M
        local fp = M and M.fire and M.fire.Parent
        if fp and fp.Parent then
          local lvl = nil
          if v.wreckT then
            local age = os.clock() - v.wreckT
            lvl = (age > 150 and 0.3) or (age > 60 and 0.6) or 1
          elseif typeof(em) == "Instance" and em:GetAttribute("WtF") == true then lvl = 0.7 end
          if lvl then
            local at = fp:IsA("Attachment") and fp.WorldPosition or fp.Position
            local dd = (at - cp).Magnitude
            if dd < (fires[v] and FR + 40 or FR) then L[#L + 1] = { v = v, p = fp, d = dd, k = lvl } end
          end
        end
      end
      table.sort(L, function(a, b) return a.d < b.d end)
      local keep = {}
      for i = 1, math.min(FMAX, #L) do
        local x = L[i]
        keep[x.v] = true
        local f = fires[x.v]
        if f and f.p ~= x.p then dropFire(x.v) f = nil end
        if not f then
          local a = G.engLoop("fireBig", x.p, nil, math.random() * 0.8)
          if a then
            local b = G.engLoop("fireCrk", x.p, nil, math.random() * 0.8)
            for _, l in ipairs({ a, b }) do
              l.s.RollOffMode = Enum.RollOffMode.InverseTapered
              l.s.RollOffMinDistance, l.s.RollOffMaxDistance = 18, FR + 30
            end
            f = { a = a, b = b, k = 0, p = x.p }
            fires[x.v] = f
          end
        end
        if f then f.want = x.k end
      end
      for v, f in pairs(fires) do if not keep[v] then f.want = 0 end end
    end
    for v, f in pairs(fires) do
      f.k += ((f.want or 0) - f.k) * math.min(1, dt * 1.6)
      if (f.want or 0) <= 0 and f.k < 0.02 or not (f.p and f.p.Parent) then dropFire(v)
      else
        f.a.set(lv(-21) * f.k, 0.92 + 0.1 * f.k)
        if f.b then f.b.set(lv(-23) * f.k, 1) end
      end
    end
  end

  ---------------------------------------------------------------- 导弹从旁边飞过去（Fx.lua stepShots 每帧对每枚导弹、火箭弹调一次）
  local flyT = 0
  function G.mslFlyby(s, camP)
    local d = (s.p - camP).Magnitude
    local d0 = s.fbD
    s.fbD = d
    if not d0 or d <= d0 + 0.02 then return end   -- 还在靠近
    s.fbDone = true
    if s.my or d0 > 130 or (s.t or 0) < 0.6 or not s.v or s.v.Magnitude < 150 then return end
    local now = os.clock()
    if now - flyT < 0.12 then return end
    flyT = now
    stat.flyby += 1
    local k = 1 - d0 / 130
    G.sfx("mslPass", s.p, { vol = 0.35 + 0.75 * k, speed = 1.05 + 0.15 * math.random(), must = true })
    if k > 0.45 and G.shake then G.shake(0.12 * k) end
  end

  -- 炸弹往下掉的呼啸：离镜头 900 格以内、已经往下栽了才响，越近越响；跟着弹走，炸开就没了（同时最多三枚：一串炸弹不糊成一片）
  local whis, whisT = 0, 0
  function G.bombFall(s, camP)
    if not s.v or s.v.Y > -55 or not s.body then return end
    local d = (s.p - camP).Magnitude
    if d > 900 or G.fly then return end
    s.bwDone = true
    local now = os.clock()
    if whis >= 3 or now - whisT < 0.18 then return end
    local L = G.realCut and G.realCut("bombWhistle", 1 + 0.08 * (math.random() - 0.5), 2.6)
    if not L then return end
    whisT = now
    whis += 1
    local snd = G.makeSound(L, s.body, { rmin = 60, rmax = 1100 })
    snd.Destroying:Once(function() whis -= 1 end)
  end

  function G.stepVehSnd(dt)
    stepDriveSnd(dt)
    stepFlySnd(dt)
    stepFires(dt)
  end
  function G.vehSndState()   -- 测试用
    local nf = 0
    for _ in pairs(fires) do nf += 1 end
    local L = {}
    for n, h in pairs(live) do L[n] = { k = h.k, vol = h.l.s.Volume, speed = h.l.s.PlaybackSpeed } end
    return stat, L, nf
  end
end

return VehSnd

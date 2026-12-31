--!native
--!optimize 2
-- Roblox全面大战场（服务器）——战雷式飞机受伤（用户 11-24 夜「把整个游戏做成战雷」④：飞机补齐）
--   飞机除了原来的机身血（e.hp，打光就炸），再分部件：左翼、右翼（直升机是主旋翼）、尾翼（直升机是尾桨）、发动机、油箱、飞行员、操纵面，各 100 血；
--   打在哪按命中点落在机身哪一段：翼展外侧是机翼、后三成是尾翼、中后段发动机、中段油箱、机头座舱（直升机：机身上方是旋翼）；
--   爆炸（近炸引信的导弹、高炮弹）按炸点落在哪一段分，连带旁边一块
--   · 机翼打断：断翼——往断的那边滚、升力少一大半（客户端 Fly.lua 按 WtaWing），12 秒还没摔就算被打下来
--     直升机主旋翼打断：没有升力，直接掉
--   · 尾翼打断：俯仰不受控、上下乱晃，舵效只剩三成（WtaTail）；直升机尾桨打断：机身打转；操纵面受损：舵效按血打折（WtaCtl）
--   · 发动机：受损推力按血打折，打坏没推力只能滑翔（WtaEng）；打中有机会起火
--   · 油箱：漏油（WtaLeak：每秒多烧内油的几成，Air.lua burnFuel），打中有机会起火
--   · 起火（WtaFire）：烧 14～26 秒，每秒掉 3% 机身血、着火的那块也掉；烧完自己灭
--   · 飞行员：0 血昏迷（WtaKO）——松杆失控，4 秒后算被打下来（记给打的人）
--   打的人 { op = "wtaHit" }、挨打的 { op = "wtaHurt" }（WtHud 写字）；部件状态写属性 WtaP（每块一位 0～9）
local WtAir = {}

function WtAir.init(G)
  local now = os.clock
  local JET = { "wingL", "wingR", "tail", "eng", "fuel", "pilot", "ctrl" }
  local HELI = { "rotor", "tail", "eng", "fuel", "pilot", "ctrl" }
  -- 双发（用户 12-01 晚「飞机……各种机制都跟战雷区别很大 去找信息一比一还原」：战雷里两台发动机各挨各的——打坏一台还剩一半推力，
  --   起火也是那一台起火）：左右两台各一块血，推力系数取两台的平均；喷口的烟、火按那一边的发动机（客户端 WtAir.lua）
  local JET2 = { "wingL", "wingR", "tail", "engL", "engR", "fuel", "pilot", "ctrl" }
  -- 双发：AirDefs 的喷口左右都有（F-15、苏-27、米格-29、F-14、F/A-18……）
  local function twin(d)
    local l, r = false, false
    for _, n in ipairs(d and d.eng or {}) do
      if (n.x or 0) < -0.2 then l = true elseif (n.x or 0) > 0.2 then r = true end
    end
    return l and r
  end
  local K = 2.4   -- 这一下占机身满血的几成 × 100 × K = 部件掉的血：打掉四成机身血的一发能把那块打断
  local FIRE_DPS = 0.03
  local planes = {}

  local function partsOf(e)
    if e.def and e.def.kind == "heli" then return HELI end
    return twin(e.def) and JET2 or JET
  end
  -- 发动机那块的血 → 推力系数（70 以上满推力，打坏 0）
  local function engK(v) return (v <= 0) and 0 or ((v >= 70) and 1 or (0.3 + 0.7 * v / 70)) end
  -- 打在发动机那一段：双发按打在左边还是右边（u 是横向位置，负的在左）
  local function engKey(e, u)
    if e.wta and e.wta.p.engL then return ((u or (math.random() - 0.5)) < 0) and "engL" or "engR" end
    return "eng"
  end

  local function push(e)
    local S = e.wta
    if not S or not e.model then return end
    local m = e.model
    local ds = {}
    for _, k in ipairs(S.list) do table.insert(ds, tostring(math.clamp(math.ceil(S.p[k] / 11), 0, 9))) end
    m:SetAttribute("WtaP", table.concat(ds))
    if S.p.engL then
      m:SetAttribute("WtaEng", (engK(S.p.engL) + engK(S.p.engR)) / 2)   -- 一台打坏：一半推力
    else
      m:SetAttribute("WtaEng", engK(S.p.eng))
    end
    m:SetAttribute("WtaFireE", S.fireT and S.fireE or nil)   -- 双发：哪一台在烧（L / R；客户端只在那一边的喷口画火）
    m:SetAttribute("WtaCtl", math.clamp(0.4 + 0.6 * S.p.ctrl / 100, 0.4, 1))
    m:SetAttribute("WtaWing", S.wing)
    m:SetAttribute("WtaTail", S.p.tail <= 0)
    m:SetAttribute("WtaLift", (S.p.rotor or 100) <= 0 and 0 or 1)
    m:SetAttribute("WtaFire", S.fireT ~= nil)
    m:SetAttribute("WtaLeak", (S.leak > 0) and S.leak or nil)
    m:SetAttribute("WtaKO", S.koT ~= nil)
  end

  function G.wtaSetup(e)
    local list = partsOf(e)
    local p = {}
    for _, k in ipairs(list) do p[k] = 100 end
    e.wta = { list = list, p = p, leak = 0, maxHp = e.hp, fireT = nil, wing = nil, wingT = nil, koT = nil, src = nil, msgT = {} }
    planes[e] = true
    push(e)
  end

  -- 打在哪几块：{ { 部件, 权重 } … }
  local function partAt(e, pos)
    local d = e.def
    local heli = d.kind == "heli"
    if not pos then   -- 不知道打在哪（地面火力的溅射……）：按面积随便挑一块
      local r = math.random()
      if heli then
        if r < 0.25 then return { { "rotor", 1 } } elseif r < 0.45 then return { { "eng", 1 } } elseif r < 0.65 then return { { "fuel", 1 } }
        elseif r < 0.8 then return { { "tail", 1 } } elseif r < 0.9 then return { { "ctrl", 1 } } else return { { "pilot", 1 } } end
      end
      if r < 0.3 then return { { (r < 0.15) and "wingL" or "wingR", 1 } } elseif r < 0.55 then return { { "fuel", 1 } }
      elseif r < 0.75 then return { { engKey(e), 1 } } elseif r < 0.88 then return { { "tail", 1 } } elseif r < 0.95 then return { { "ctrl", 1 } } end
      return { { "pilot", 1 } }
    end
    local l = e.root.CFrame:PointToObjectSpace(pos)
    local u = l.X / math.max(1, (d.W or 10) / 2)
    local v = l.Z / math.max(1, (d.L or 20) / 2)   -- −1 机头、+1 机尾
    if heli then
      if l.Y > (d.H or 10) * 0.25 then return { { "rotor", 1 }, { "ctrl", 0.3 } } end
      if v > 0.45 then return { { "tail", 1 } } end
      if v < -0.45 then return { { "pilot", 1.6 }, { "ctrl", 0.3 } } end   -- 人比铝皮脆：座舱挨一发炮弹基本就昏了
      return { { "eng", 0.8 }, { "fuel", 0.6 } }
    end
    if math.abs(u) > 0.3 then return { { (u < 0) and "wingL" or "wingR", 1 }, { "ctrl", 0.3 }, { "fuel", 0.15 } } end
    if v > 0.55 then return { { "tail", 1 }, { "ctrl", 0.4 } } end
    if v < -0.5 then return { { "pilot", 1.6 }, { "ctrl", 0.3 } } end   -- 人比铝皮脆：座舱挨一发炮弹基本就昏了
    if v > 0.1 then return { { engKey(e, u), 1 }, { "fuel", 0.3 } } end
    return { { "fuel", 1 }, { engKey(e, u), 0.25 } }
  end

  local function destroy(e, src)
    if not e.alive then return end
    G.wtRaw = true
    local ok, err = pcall(G.damageEnt, e, 1e9, src)
    G.wtRaw = nil
    if not ok then G.reportError("战雷飞机", err) end
  end

  local function ignite(e, src)
    local S = e.wta
    if S.fireT then return false end
    S.fireT, S.fireEnd, S.fireSrc = now(), now() + 14 + math.random() * 12, src
    return true
  end

  -- 一块掉血：越过门槛的事记进 out（打的人、挨打的人看的字）
  local function hurtPart(e, k, dmg, src, out)
    local S = e.wta
    local v0 = S.p[k]
    if not v0 or v0 <= 0 or dmg <= 0 then return end
    local v1 = math.max(0, v0 - dmg)
    S.p[k] = v1
    table.insert(out.parts, k)
    if v1 <= 0 then
      table.insert(out.ev, k .. "Off")
      if k == "wingL" or k == "wingR" then
        S.wing = S.wing or ((k == "wingL") and "L" or "R")
        S.wingT = S.wingT or now()
      elseif k == "pilot" then
        S.koT = S.koT or now()
      elseif k == "rotor" then
        S.wingT = S.wingT or now()   -- 旋翼没了：掉下去，4 秒还没摔就算打下来（同断翼）
      end
    end
    -- 起火、漏油
    if (k == "eng" or k == "engL" or k == "engR") and math.random() < 0.35 * math.clamp(dmg / 20, 0.3, 1) and ignite(e, src) then
      S.fireE = (k == "engL") and "L" or ((k == "engR") and "R" or nil)
      table.insert(out.ev, "fire")
    end
    if k == "fuel" then
      local was = S.leak
      S.leak = math.min(0.02, S.leak + 0.002 + dmg / 100 * 0.01)
      if was <= 0 then table.insert(out.ev, "leak") end
      if math.random() < 0.25 * math.clamp(dmg / 20, 0.3, 1) and ignite(e, src) then
        S.fireE = nil
        table.insert(out.ev, "fire")
      end
    end
  end

  local function sendMsg(e, src, out)
    if #out.parts == 0 and #out.ev == 0 then return end
    local S = e.wta
    local t = now()
    -- 打的人：同一个目标 0.4 秒内的并成一条（机枪一串打过来不刷屏）
    local P = src and src.P
    if P and P.pl and G.P[P.pl] == P then
      local last = S.msgT[P] or 0
      if t - last > 0.4 or #out.ev > 0 then
        S.msgT[P] = t
        G.R.Drive:FireClient(P.pl, { op = "wtaHit", veh = e.def.id, parts = out.parts, ev = out.ev })
      end
    end
    local D = e.driver
    if D and D.pl and (#out.ev > 0 or t - (S.hurtT or 0) > 0.8) then
      S.hurtT = t
      G.R.Drive:FireClient(D.pl, { op = "wtaHurt", parts = out.parts, ev = out.ev })
    end
  end

  -- Ents.damageEnt 交过来的每一下（机身血照扣）：pos 打中 / 炸点（G.wtPos）
  function G.wtaHit(e, amt, src, pos)
    local S = e.wta
    if not S or not e.alive or amt <= 0 then return end
    local frac = amt / math.max(1, S.maxHp)
    if frac < 0.004 then return end
    if src then S.src = src end
    S.lastFrac, S.lastT = frac, now()   -- 最后一下多大（Air.lua onDeath 定 WreckWhy：一大下打爆的在空中炸开）
    local out = { parts = {}, ev = {} }
    for _, pw in ipairs(partAt(e, pos)) do hurtPart(e, pw[1], frac * 100 * K * pw[2], src, out) end
    push(e)
    sendMsg(e, src, out)
  end

  -- 超速 / 过载撕翼（用户 11-25「全部都做」⑪）：客户端 Fly.lua 超过极限速度 / 过载门槛 0.8 秒报来——一边机翼撕掉、另一边伤一截；
  --   起落架放着超速——起落架坏了（属性 WtaGear = false，客户端放不下来）
  function G.ACT.wtaOver(P, kind)
    local e = P.vehicle
    if not e or not e.alive or not e.wta or e.driver ~= P then return end
    local S = e.wta
    local t = now()
    if t < (S.overT or 0) then return end
    S.overT = t + 2
    local out = { parts = {}, ev = {} }
    if (kind == "speed" or kind == "g") and S.p.wingL and S.p.wingR then
      local k = (math.random() < 0.5) and "wingL" or "wingR"
      hurtPart(e, k, 9999, nil, out)
      hurtPart(e, (k == "wingL") and "wingR" or "wingL", 45, nil, out)
      table.insert(out.ev, 1, (kind == "speed") and "overspeed" or "overG")
    elseif kind == "gear" and not S.gearBroken then
      S.gearBroken = true
      e.model:SetAttribute("WtaGear", false)
      table.insert(out.ev, "gearOff")
    else
      return
    end
    push(e)
    sendMsg(e, nil, out)
  end

  -- 落地补给的维修（Air.lua：停在自己的机场 / 甲板上）：灭火、堵漏、修起落架，部件每秒修 FIX 点；断了的机翼修回来就不再按断翼算。
  --   返回 true = 部件全好了
  local FIX = 100 / 12
  function G.wtaRepair(e, dt)
    local S = e.wta
    if not S then return true end
    local dirty, all = false, true
    if S.fireT then S.fireT = nil dirty = true end
    if S.leak > 0 then S.leak = 0 dirty = true end
    if S.gearBroken then
      S.gearBroken = nil
      e.model:SetAttribute("WtaGear", nil)
      dirty = true
    end
    for _, k in ipairs(S.list) do
      local v = S.p[k]
      if v < 100 then
        S.p[k] = math.min(100, v + FIX * dt)
        dirty = true
        if S.p[k] < 100 then all = false end
      end
    end
    if S.wing and S.p.wingL > 0 and S.p.wingR > 0 then S.wing, S.wingT = nil, nil dirty = true end
    if S.wingT and (S.p.rotor or 100) > 0 and not S.wing then S.wingT = nil end
    if S.koT and S.p.pilot > 0 then S.koT = nil end
    if dirty then push(e) end
    return all
  end
  -- 部件修到几成（最差的那一块，0～1）：平显的补给进度
  function G.wtaFixK(e)
    local S = e.wta
    if not S then return 1 end
    local m = 100
    for _, k in ipairs(S.list) do m = math.min(m, S.p[k]) end
    return m / 100
  end

  -- 漏油（Air.lua burnFuel 每秒多烧这么多内油）
  function G.wtaLeak(e) return (e.wta and e.wta.leak) or 0 end

  -- 每 0.25 秒：起火掉血、烧完灭火、断翼 / 昏迷到时间算打下来
  local acc = 0
  game:GetService("RunService").Heartbeat:Connect(function(dt)
    acc += dt
    if acc < 0.25 then return end
    local step = acc
    acc = 0
    local t = now()
    for e in pairs(planes) do
      local S = e.wta
      if not e.alive or not S then
        planes[e] = nil
      else
        local dirty = false
        if S.fireT then
          if t >= S.fireEnd then
            S.fireT = nil
            dirty = true
            if e.driver and e.driver.pl then G.R.Drive:FireClient(e.driver.pl, { op = "wtaHurt", parts = {}, ev = { "fireOut" } }) end
          else
            -- 烧的那一块：双发烧的是起火的那一台（WtaFireE）；单发发动机伤着就烧发动机，不然烧油箱
            local burn
            if S.p.engL then
              burn = (S.fireE == "L") and "engL" or ((S.fireE == "R") and "engR" or "fuel")
            else
              burn = (S.p.eng > 0 and S.p.eng < 100) and "eng" or "fuel"
            end
            S.p[burn] = math.max(0, S.p[burn] - 2 * step)
            G.wtRaw = true
            local ok, err = pcall(G.damageEnt, e, S.maxHp * FIRE_DPS * step, S.fireSrc or S.src)
            G.wtRaw = nil
            if not ok then G.reportError("飞机起火", err) end
            dirty = true
          end
        end
        if e.alive and S.koT and t - S.koT > 4 then destroy(e, S.src) end
        -- 断翼 / 旋翼没了：4 秒还没摔就算打下来（原来 12 秒——从高处掉下来要看十几秒才回机库；用户 11-27「我坠机能不能自动返回主页」）
        if e.alive and S.wingT and t - S.wingT > 4 then destroy(e, S.src) end
        if dirty and e.alive then push(e) end
      end
    end
  end)
end

return WtAir

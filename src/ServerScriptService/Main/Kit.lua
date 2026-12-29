--!optimize 2
-- Roblox全面大战场——坦克加装件（TankMods 的 slat / belly / eng / ew / cam，用户 11-22 晚：「要能有一整套的坦克改装体系」「用现实中的标准」）
--   栅栏装甲：火箭弹（单装药破甲：步兵火箭筒、直升机火箭弹）从车尾、侧后打来，打在栅栏上约五成被卡坏引信（维基百科 Slat armor：约 50%），
--     不炸、不伤车（Ents.lua 问 G.kitRocket）；导弹、炮弹照打
--   11-29（用户「很多坦克带的栏栅可以被打掉的 这玩意在战雷是啥效果你也去查看一下」）：战雷里栅栏、侧裙这类按「屏蔽」算——
--     破甲弹、导弹、火箭弹打在上面提前起爆，射流隔着半米空气掉一大截穿深，对穿甲弹几乎没用（查不到战雷能把栅栏打掉的更新）。
--     这里照现实：栅栏分几段（TankMods.slatSecs：车尾、两侧后段、炮塔尾），每段有「耐打」——炮弹、火箭弹、导弹打穿那一段、
--     榴弹 / 炸弹在旁边炸、机枪机关炮扫久了都能打掉（SlatX 属性、slatOff 特效：钢条掉下来）；还在的那几段照旧让火箭弹五成哑火，
--     没哑火的和破甲弹、导弹提前起爆：穿深按 SLAT_CE 打折（串联的少打一点）；打掉了的那段什么都不挡
--   车底防雷板：雷、炸药在车底炸，这辆车挨的减半（Forts.lua 炸雷时问 G.kitMineK）
--   扫雷犁：放下（客户端 Drive 的 op = "plow"，按键 N）以后车速不超过 15 公里 / 时，车头前面 4.2 米宽的通路里的雷被翻到两边（不炸车），
--     升起要 11 秒（Pearson 全宽扫雷犁的数）
--   激光告警（+ JD-3 激光压制）：激光制导的导弹冲着这辆车来时（Air.lua guideMissile 问 G.kitLaser）报警、报方向，自动打一组烟幕弹；
--     烟幕挡住激光，导弹丢了目标；JD-3 还有一定概率直接把照射干扰掉
--   多光谱伪装网：机器人、AI 车发现你的距离按 0.7 算（G.sigK）
local RS = game:GetService("ReplicatedStorage")

local Kit = {}

function Kit.init(G)
  local TM = require(RS:WaitForChild("TankMods"))
  local BAL = require(RS:WaitForChild("Ballistics"))   -- 炮弹是不是聚能装药（破甲类挨栅栏提前起爆）
  local WD = require(RS:WaitForChild("WtDamage"))      -- 导弹是不是串联装药
  local V, CF = Vector3.new, CFrame.new
  local now = os.clock

  local function kitOf(e) return e and e.def and e.def.kit end

  -- 隐身系数：这辆车被发现的距离乘几（伪装网 0.7）
  function G.sigK(e)
    local k = kitOf(e)
    return (k and k.mcs) and TM.KIT.mcs.spot or 1
  end

  ---------------------------------------------------------------- 栅栏一段一段（11-29）

  local SLAT_CE = { single = 0.35, tandem = 0.8 }   -- 破甲射流提前起爆、隔着半米空气：单装药剩三成五，串联（前级先炸栅栏）剩八成
  local function slatOf(e)
    if e.slat ~= nil then return e.slat or nil end
    local k = kitOf(e)
    if not k or not k.slat then e.slat = false return nil end
    local secs = TM.slatSecs(e.def, TM.eraOf(e.def.id))
    e.slat = { secs = secs, hp = {}, dead = {}, list = {} }
    for i in ipairs(secs) do e.slat.hp[i] = TM.SLAT_HP end
    return e.slat
  end
  local function baseOf(e) return e.root.CFrame * CF(0, -e.def.H / 2, 0) end
  -- 射线 o + t·d（t 在 0～maxT）穿过哪一段还在的栅栏：返回段号、t、那一段的 CFrame
  local function slatRay(e, o, d, maxT)
    local SL = slatOf(e)
    if not SL then return nil end
    local base = baseOf(e)
    local best, bt, bcf = nil, maxT, nil
    for i, sec in ipairs(SL.secs) do
      if not SL.dead[i] then
        local cf = TM.slatCF(sec, base, e.ty or 0)
        local lo, ld = cf:PointToObjectSpace(o), cf:VectorToObjectSpace(d)
        local half = V(sec.w / 2 + 0.2, sec.h / 2 + 0.2, 0.45)
        local t0, t1, ok = 0, bt, true
        for _, ax in ipairs({ "X", "Y", "Z" }) do
          local p, q, hh = lo[ax], ld[ax], half[ax]
          if math.abs(q) < 1e-6 then
            if math.abs(p) > hh then ok = false break end
          else
            local a, c = (-hh - p) / q, (hh - p) / q
            if a > c then a, c = c, a end
            t0, t1 = math.max(t0, a), math.min(t1, c)
            if t0 > t1 then ok = false break end
          end
        end
        if ok and t0 < bt then best, bt, bcf = i, t0, cf end
      end
    end
    return best, bt, bcf
  end
  -- 打掉一段：属性 SlatX、特效 slatOff（钢条掉下来）
  local function slatOff(e, i, cf)
    local SL = slatOf(e)
    if not SL or SL.dead[i] then return end
    SL.dead[i] = true
    table.insert(SL.list, i)
    e.model:SetAttribute("SlatX", table.concat(SL.list, ","))
    local sec = SL.secs[i]
    G.fx({ k = "slatOff", id = e.id, i = i, p = cf.Position, n = cf.ZVector, u = cf.XVector, w = sec.w, h = sec.h })
    G.slatOffN = (G.slatOffN or 0) + 1   -- 测试用
  end
  local function slatHurt(e, i, cf, amt)
    local SL = slatOf(e)
    if not SL or SL.dead[i] then return end
    SL.hp[i] = (SL.hp[i] or TM.SLAT_HP) - amt
    if SL.hp[i] <= 0 then slatOff(e, i, cf) end
  end
  G.kitSlatOf = slatOf   -- 测试用
  -- 炮弹、导弹、火箭弹直接打在车上（Wt.lua G.wtShellHit 问）：来的路上穿过哪一段栅栏——那一段挨打（坦克炮弹、导弹、火箭弹打穿就掉；
  --   机关炮弹扣「耐打」）；返回穿深倍数（破甲类提前起爆，见 SLAT_CE），没穿过栅栏 nil
  function G.kitSlatShell(e, s, res)
    if not slatOf(e) or not res or typeof(res.Position) ~= "Vector3" then return nil end
    local dv = (s.vel and s.vel.Magnitude > 1e-3) and s.vel.Unit or (e.root.CFrame.Position - res.Position).Unit
    local i, _, cf = slatRay(e, res.Position - dv * 6, dv, 7)
    if not i then return nil end
    local w = s.w or {}
    local big = s.kind == "rocket" or s.kind == "missile" or w.fx == "tank" or w.kind == "atgm"
    if big then slatOff(e, i, cf) else slatHurt(e, i, cf, (w.dmg or 30) * 1.5) end
    local am = w.ammo and BAL and BAL.AMMO[w.ammo]
    local ce = s.kind == "rocket" or s.kind == "missile" or w.kind == "atgm" or (am and am.ce)
    if not ce then return nil end
    local tandem = WD and WD.singleCharge and not WD.singleCharge(w) and (s.kind == "missile" or w.kind == "atgm")
    return tandem and SLAT_CE.tandem or SLAT_CE.single
  end
  -- 机枪弹打在栅栏上（Ents.lua hitThing / Rewind）：扣一点「耐打」（7.62 毫米四五十发、12.7 毫米二十来发打掉一段）
  function G.kitSlatChip(e, p, w, dmg, d)
    if not slatOf(e) or typeof(p) ~= "Vector3" then return end
    d = (typeof(d) == "Vector3" and d.Magnitude > 1e-3) and d.Unit or (e.root.CFrame.Position - p).Unit
    local i, _, cf = slatRay(e, p - d * 6, d, 7)
    if i then slatHurt(e, i, cf, (dmg or 10) * 0.25) end
  end
  -- 爆炸（Ents.lua G.explode）：半径里的栅栏段按离炸点多近挨（榴弹落在车尾、炸弹旁边炸都能掀掉）
  function G.kitSlatBlast(pos, r, dmg)
    for _, e in ipairs(G.vehicles or {}) do
      local SL = e.alive ~= nil and slatOf(e)
      if SL and (e.root.CFrame.Position - pos).Magnitude < r + math.max(e.def.L, e.def.W) then
        local base = baseOf(e)
        for i, sec in ipairs(SL.secs) do
          if not SL.dead[i] then
            local cf = TM.slatCF(sec, base, e.ty or 0)
            local dd = (cf.Position - pos).Magnitude - math.max(sec.w, sec.h) * 0.4
            if dd < r then slatHurt(e, i, cf, (dmg or 100) * 3 * (1 - math.max(dd, 0) / r)) end
          end
        end
      end
    end
  end

  ---------------------------------------------------------------- 炮塔顶的笼子（「帽子」，12-03 用户「有个带帽子的坦克应该能防攻顶吧」）
  --   原模型自带的（TankMods.COPE：T-72 一家）：从上面砸下来的（来向往下超过 12°）穿过炮塔顶那一层笼子——同栅栏：火箭弹五成卡坏引信不炸，
  --   破甲弹、导弹在笼子上提前起爆、隔着一米多空气打炮塔顶，穿深按 SLAT_CE 打折（单装药剩三成五、串联剩八成）；穿甲弹、榴弹照打。
  --   笼子焊在原模型上（网格拆不下来），不算「打掉」：一直有用
  local function copeOf(e)
    if not e or not e.def then return nil end
    if e.cope ~= nil then return e.cope or nil end
    local c = TM.copeOf(e.def.id)
    if not c then e.cope = false return nil end
    local _, _, _, tp = TM.boxOf(e.def, TM.eraOf(e.def.id))
    e.cope = { c = c, tp = tp or V() }
    return e.cope
  end
  -- 来路（打中的点 p 往回 14 格，方向 dv 往下）穿过笼子那一层的点（世界坐标）；没穿过 nil
  local function copeCross(e, p, dv)
    local C = copeOf(e)
    if not C or not e.root or dv.Y > -0.2 then return nil end
    local tcf = baseOf(e) * CF(C.tp) * CFrame.Angles(0, -math.rad(e.ty or 0), 0) * CF(-C.tp)
    local o = p - dv * 14
    local lo, ld = tcf:PointToObjectSpace(o), tcf:VectorToObjectSpace(dv)
    if ld.Y > -0.05 then return nil end
    local t = (C.c.y - lo.Y) / ld.Y
    if t < 0 or t > 14.5 then return nil end
    local q = lo + ld * t
    if q.X < C.c.x0 or q.X > C.c.x1 or q.Z < C.c.z0 or q.Z > C.c.z1 then return nil end
    return tcf:PointToWorldSpace(q)
  end
  G.kitCopeOf = copeOf   -- 测试用
  -- 炮弹、导弹打在车上（Wt.lua G.wtShellHit 问，同 kitSlatShell）：从笼子上面来的破甲类返回穿深倍数，别的 nil
  function G.kitCopeShell(e, s, res)
    if not res or typeof(res.Position) ~= "Vector3" or not copeOf(e) then return nil end
    local dv = (s.vel and s.vel.Magnitude > 1e-3) and s.vel.Unit or nil
    if not dv then return nil end
    local q = copeCross(e, res.Position, dv)
    if not q then return nil end
    local w = s.w or {}
    local am = w.ammo and BAL and BAL.AMMO[w.ammo]
    local ce = s.kind == "rocket" or s.kind == "missile" or w.kind == "atgm" or (am and am.ce)
    G.fx({ k = "slat", p = q, n = Vector3.yAxis })
    G.copeHits = (G.copeHits or 0) + 1   -- 测试用
    if not ce then return nil end
    local tandem = WD and WD.singleCharge and not WD.singleCharge(w) and (s.kind == "missile" or w.kind == "atgm")
    return tandem and SLAT_CE.tandem or SLAT_CE.single
  end
  local function dudMsg(s, e, key, keyD)
    local P = s.src and s.src.P
    if P and P.pl then G.msg(P.pl, "bad", key) end
    local D = e.driver
    if D and D.pl then G.msg(D.pl, "good", keyD) end
  end

  -- 火箭弹打到东西（res：Raycast 结果）：打在还在的那段栅栏上（火箭弹的来路穿过它），一半被卡坏引信——返回 true 就是哑火（不炸）；
  --   从上面砸在炮塔顶的笼子上（「帽子」）也一样
  function G.kitRocket(s, res)
    if not res or not res.Instance then return false end
    local e = G.entOf and G.entOf(res.Instance)
    if e and e.alive and copeOf(e) then
      local dv = (s.vel and s.vel.Magnitude > 1e-3) and s.vel.Unit or nil
      local q = dv and copeCross(e, res.Position, dv)
      if q and math.random() < TM.KIT.slat.p then
        G.fx({ k = "slat", p = q, n = Vector3.yAxis })
        G.copeDuds = (G.copeDuds or 0) + 1   -- 测试用
        dudMsg(s, e, "kit.copeDud", "kit.copeSaved")
        return true
      end
    end
    local k = kitOf(e)
    if not k or not k.slat or not e.alive then return false end
    local dv = (s.vel and s.vel.Magnitude > 1e-3) and s.vel.Unit or (e.root.CFrame.Position - res.Position).Unit
    local i, _, cf = slatRay(e, res.Position - dv * 6, dv, 7)
    if not i then return false end   -- 没从栅栏那边来（正面、侧面前段没有栅栏；打掉了的那段也挡不住）
    if math.random() >= TM.KIT.slat.p then return false end
    slatHurt(e, i, cf, TM.SLAT_HP * 0.45)   -- 卡住的那一下钢条也弯了、崩了几根
    G.fx({ k = "slat", p = res.Position, n = res.Normal })
    G.slatHits = (G.slatHits or 0) + 1   -- 测试用
    local P = s.src and s.src.P
    if P and P.pl then G.msg(P.pl, "bad", "kit.slatDud") end
    local D = e.driver
    if D and D.pl then G.msg(D.pl, "good", "kit.slatSaved") end
    return true
  end

  -- 地雷、炸药在 pos 炸：车底就在附近的带防雷板的车，伤害乘几（{ [车] = 倍数 }，没有 nil）
  function G.kitMineK(pos)
    local out = nil
    for _, e in ipairs(G.vehicles or {}) do
      local k = kitOf(e)
      if k and k.belly and e.alive then
        local lp = e.root.CFrame:PointToObjectSpace(pos)
        if math.abs(lp.X) < e.def.W * 0.6 and math.abs(lp.Z) < e.def.L * 0.6 and lp.Y < 2 then
          out = out or {}
          out[e] = TM.KIT.belly.k
        end
      end
    end
    return out
  end

  ---------------------------------------------------------------- 扫雷犁

  local PL = TM.KIT.plow
  -- 放下 / 升起（开车的人按 N）：升起要 11 秒（这期间算放着）
  function G.kitPlow(P, e, down)
    local k = kitOf(e)
    if not k or not k.plow or e.driver ~= P then return end
    local t = now()
    if down then
      e.plowDown, e.plowUpAt = true, nil
    elseif e.plowDown and not e.plowUpAt then
      e.plowUpAt = t + PL.raise
    end
    e.model:SetAttribute("Plow", down and 1 or 0.5)   -- 1 放下、0.5 正在升、0 收好
  end
  -- 车速上限（格 / 秒）：犁放着不超过 15 公里 / 时（换算成这型车的游戏车速：按真车公路速度的比例）
  function G.kitSpeedCap(e)
    if not e.plowDown then return nil end
    local sp = e.def.stats and TM.SPEC[e.def.id]
    local vmax = sp and sp.vmax or 65
    return e.def.speed * PL.vcap / vmax
  end
  G.onFrame(function()
    local t = now()
    for _, e in ipairs(G.vehicles or {}) do
      if e.plowDown and e.alive then
        if e.plowUpAt and t >= e.plowUpAt then
          e.plowDown, e.plowUpAt = false, nil
          e.model:SetAttribute("Plow", 0)
        elseif G.minesNear then
          -- 犁刃在车头前 1.5 格、宽 lane：这一条里的雷翻到两边（不炸）
          local hull = e.root.CFrame
          local front = hull * CF(0, -e.def.H / 2, -e.def.L / 2 - 1.5)
          for _, m in ipairs(G.minesNear(front.Position.X, front.Position.Z, PL.lane)) do
            local lp = hull:PointToObjectSpace(V(m.x, m.y, m.z))
            if math.abs(lp.X) < PL.lane / 2 and lp.Z < -e.def.L / 2 + 1 and lp.Z > -e.def.L / 2 - 4 then
              G.mineClear(m, "plow")
              G.plowCleared = (G.plowCleared or 0) + 1   -- 测试用
            end
          end
        end
      end
    end
  end)

  ---------------------------------------------------------------- 激光告警、自动烟幕

  -- 激光制导的弹 s 冲着车 t 来（Air.lua guideMissile 每步问）：返回 true 就是导弹丢了目标
  --   指令制导的反坦克弹（陶式、HOT、攻击……）也问：只有「窗帘-1」（TM.EW.shtora，irJam）的红外干扰灯管用——
  --   发射架上的测角仪跟着弹尾的红外灯修正，干扰灯一晃就跟丢（这一发进到告警距离时掷一次）；激光告警看不到它（没有激光照射）
  -- 这辆车的激光告警：改装件（TM.EW）或者型号自带的（VehDefs 的 lws，照战雷资料卡；只告警、不自动打烟幕）
  local LWS0 = { auto = false, dazzle = 0 }
  local function lwsOf(t)
    local k = kitOf(t)
    local W = k and k.ew and TM.EW[k.ew] or nil
    if W then return W end
    if t and t.def and t.def.lws and not t.lwsOff then return LWS0 end   -- lwsOff：这辆车的激光告警是改装（LWS/LR），还没研究（Tech.lua applyFx）
    return nil
  end
  G.kitLwsOf = lwsOf   -- 测试用
  -- 被激光照到（12-03 用户「激光制导导弹跟战雷一样 整套机制」；战雷：激光测距、照射、驾束制导一照上告警器就响、报方向）：
  --   t 被照的车、from 激光从哪来（世界坐标）。同一辆车 2.5 秒报一次；带自动烟幕的改装件 20 秒打一组
  function G.lwsPing(t, from)
    if not (t and t.alive and t.root and t.def) then return false end
    local W = lwsOf(t)
    if not W then return false end
    local tn = now()
    if tn < (t.lwsPingT or 0) then return true end
    t.lwsPingT = tn + 2.5
    G.fx({ k = "lased", id = t.id, p = from })   -- 激光压制装置转过去对准（客户端 LasHead.lua）
    local az = TM.bearing(t.root.CFrame * CF(0, -t.def.H / 2, 0), 0, from)
    local D = t.driver
    if D and D.pl then
      local oc = math.floor((az + 360) % 360 / 30 + 0.5) % 12
      G.msg(D.pl, "bad", "kit.lwsWarn", oc == 0 and 12 or oc)
      G.R.Drive:FireClient(D.pl, { op = "lws", az = az })
    end
    if W.auto and G.vehSmoke and tn >= (t.lwsSmokeT or 0) then
      t.lwsSmokeT = tn + 20
      G.vehSmoke(t)
    end
    G.lwsPings = (G.lwsPings or 0) + 1   -- 测试用
    return true
  end
  function G.kitLaser(s, t, dt)
    if not t.alive or not t.root then return false end
    local W = lwsOf(t)
    if not W then return false end
    local tp = t.root.CFrame.Position
    if s.w and s.w.guide == "cmd" then
      if not W.irJam then return false end
      if s.irJam == nil then
        if (tp - s.pos).Magnitude > 2400 then return false end
        s.irJam = math.random() < W.irJam
        if s.irJam then
          G.fx({ k = "dazzle", id = t.id })
          local D = t.driver
          if D and D.pl then G.msg(D.pl, "good", "kit.irJam") end
          G.irJams = (G.irJams or 0) + 1   -- 测试用
        end
      end
      return s.irJam == true
    end
    if not s.lws then
      local d = (tp - s.pos).Magnitude
      if d > 2400 then return false end   -- 告警器看得到的距离（激光照射一开始就报，这里按导弹进到约 850 米）
      s.lws = true
      G.fx({ k = "lased", id = t.id, p = s.pos })
      local az = TM.bearing(t.root.CFrame * CF(0, -t.def.H / 2, 0), 0, s.pos)
      local D = t.driver
      if D and D.pl then
        G.msg(D.pl, "bad", "kit.lwsWarn", math.floor((az + 360) % 360 / 30 + 0.5) % 12 == 0 and 12 or math.floor((az + 360) % 360 / 30 + 0.5) % 12)
        G.R.Drive:FireClient(D.pl, { op = "lws", az = az })
      end
      if W.auto and G.vehSmoke then G.vehSmoke(t) end
      G.lwsWarns = (G.lwsWarns or 0) + 1   -- 测试用
      if W.dazzle > 0 and math.random() < W.dazzle then
        G.fx({ k = "dazzle", id = t.id })
        return true
      end
    end
    -- 烟幕挡在中间：激光照射点看不到了
    if G.smokeBlocks and G.smokeBlocks(s.pos, tp + V(0, 2, 0)) then
      G.lwsBroken = (G.lwsBroken or 0) + 1   -- 测试用
      return true
    end
    return false
  end
end

return Kit

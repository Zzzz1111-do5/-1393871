--!optimize 2
-- Roblox全面大战场——爆炸反应装甲（用户 11-19：给坦克实现爆反；这些坦克都自带爆反，99A 炮塔正面原模型没有、补贴一片）
--   每型的块在 EraMeta.lua（tools/models/eralayout.py 在原模型表面量的：车体首上、炮塔正面 / 侧面、侧裙板），出车时 G.eraSetup 记下来
--   用户 11-22 晚：「坦克要能自己选位置贴爆反」——贴了哪几格按改装（TankMods.cellsOn：改装界面里一格格点的 + 原车自带的），爆反型号也按改装选的
--   挨打（Ents.lua 问这里）：
--     破甲类（火箭弹、导弹：boomKind 是 rkt / msl）——从炸点顺着来向往车里找第一块还在的块（命中盒是个大方块，真的块在里面一两格），
--       找到就炸掉它，这一下对这辆车的伤害（直接命中 + 爆炸）只剩 TankMods.ERA[型号].k 成（火箭弹，单装药）/ kt 成（导弹，串联装药：前级先把爆反引爆）；
--       11-27：导弹按自己的装药分（WtDamage.singleCharge：W.WPN / W.AMMO 的 tandem）——陶式 1、红箭-73、「婴儿」、「竞技」是单装药，照火箭弹按 k；
--       车上的反坦克导弹（VehDefs.W 的 kind = "atgm"）、炮射导弹（弹种 cls = "atgm"：「反射」）boomKind 认不出来，原来整个绕过了爆反——这里也按导弹；
--     坦克炮弹——11-29 用户「如果坦克不管什么弹种打上去 或者机枪扫射久了也能打掉爆反 但是爆反爆炸效果必须能看得出来」：
--       不管什么弹种，打中一块就引爆它；挡不挡这一发照型号（破甲 / 多用途按 k，穿甲只有重型爆反按 ke 削掉一些，轻型的白炸）；
--     机关炮弹、机枪弹——打在同一块上攒够了（CHIP）也打掉，一样炸开；不挡这一发
--   炸掉的块号写进模型属性 EraX（"3,7,12"），客户端（VehModels / View）把那块藏起来、换成焦黑的空位；特效 { k = "era" }（ArmorFx.lua）
--   块自己爆开也会伤到贴着车的步兵（不多）
local RS = game:GetService("ReplicatedStorage")

local Era = {}

function Era.init(G)
  local TM = require(RS:WaitForChild("TankMods"))
  local BAL = require(RS:WaitForChild("Ballistics"))   -- 坦克炮的弹种（破甲弹按聚能装药挡）
  local WD = require(RS:WaitForChild("WtDamage"))      -- 导弹是不是单装药（W.WPN / W.AMMO 的 tandem）
  local V, CF = Vector3.new, CFrame.new
  local function baseOf(e) return e.root.CFrame * CF(0, -e.def.H / 2, 0) end   -- 同 Armor.lua 的 baseOf：车底中心

  function G.eraSetup(e)
    local L = e.def and TM.eraOf(e.def.id)
    if not L or not L.b or #L.b == 0 then return end
    -- 只有贴了的格起作用（改装界面一格格选的 e.def.mods.ep + 原车自带的；没选按出厂）
    local m = e.def.mods
    local on = TM.cellsOn(e.def.id, m)
    local off, n = {}, 0
    for i in ipairs(L.b) do
      if on[i] then n += 1 else off[i] = true end
    end
    if n == 0 then return end
    local kind = TM.ERA[m and m.era or ""] or TM.ERA[L.kind] or TM.ERA.fy2
    e.era = { L = L, dead = {}, off = off, n = n, left = n, kind = kind, list = {} }
    e.model:SetAttribute("Era", n)
    e.model:SetAttribute("EraX", "")
  end

  -- 射线（块自己的坐标里：起点 lo、方向 ld）和半边长 half 的盒子求交（slab 法）：打中返回进盒子的 t，不然 nil
  local AXES = { "X", "Y", "Z" }
  local function slab(lo, ld, half, maxT)
    local t0, t1 = 0, maxT
    for _, ax in ipairs(AXES) do
      local p, q, hh = lo[ax], ld[ax], half[ax]
      if math.abs(q) < 1e-6 then
        if math.abs(p) > hh then return nil end
      else
        local a, c = (-hh - p) / q, (hh - p) / q
        if a > c then a, c = c, a end
        t0, t1 = math.max(t0, a), math.min(t1, c)
        if t0 > t1 then return nil end
      end
    end
    return t0
  end
  -- 射线 o + t·d（t 在 0~maxT）打第一块还在的块：返回块号、t、块的 CFrame（Z 朝外）
  --   12-04：自带的块换成从模型里逐块切出来的以后（首上的砖只有 0.4 格宽、一排排像瓦片那样叠着），先按块本身的大小找——弹道真穿过哪一块就是哪一块；
  --   一块都没穿过（打在块和块的缝里、命中盒比真的块靠外一两格对不准）才按放大的盒子（四周 0.35 格、厚度 0.6 格）找最先碰到的
  local function rayBlock(e, o, d, maxT)
    local E = e.era
    local base = baseOf(e)
    local best, bt, bcf = nil, maxT, nil
    local exact, et, ecf = nil, maxT, nil
    for i, b in ipairs(E.L.b) do
      if not E.dead[i] and not (E.off and E.off[i]) then
        local cf, w, h, t = TM.blockCF(E.L, b, base, e.ty or 0, TM.own(E.L, b) and 1 or E.kind.th)
        -- 要从外面打进来（来向和块朝外的面相对），背面打穿过去的不算
        if d:Dot(cf.ZVector) < 0.25 then
          local lo = cf:PointToObjectSpace(o)
          local ld = cf:VectorToObjectSpace(d)
          local tx = slab(lo, ld, V(w / 2 + 0.04, h / 2 + 0.04, t / 2 + 0.1), et)
          if tx and tx < et then exact, et, ecf = i, tx, cf end
          if not exact then
            local t0 = slab(lo, ld, V(w / 2 + 0.35, h / 2 + 0.35, t / 2 + 0.6), bt)
            if t0 and t0 < bt then best, bt, bcf = i, t0, cf end
          end
        end
      end
    end
    if exact then return exact, et, ecf end
    return best, bt, bcf
  end

  local function detonate(e, i, cf)
    local E = e.era
    if E.dead[i] then return end
    E.dead[i] = true
    E.left -= 1
    table.insert(E.list, i)
    e.model:SetAttribute("EraX", table.concat(E.list, ","))
    local p = cf.Position
    local b = E.L.b[i]
    G.fx({ k = "era", id = e.id, i = i, p = p, n = cf.ZVector, u = cf.XVector, w = b and b[11] or 1.2, h = b and b[12] or 0.8 })   -- 盖板多大（客户端画它翻着飞出去）
    -- 块的爆片：贴着车的步兵挨一点（自己人也挨——爆反就是这样）
    for _, P in pairs(G.P) do
      local hrp = P.char and P.char:FindFirstChild("HumanoidRootPart")
      if hrp and P.alive and not G.inVeh(P) then
        local dd = (hrp.Position - p).Magnitude
        if dd < 7 then G.hurtChar(P.char, 28 * (1 - dd / 7), e.lastHitBy) end
      end
    end
    G.eraHits = (G.eraHits or 0) + 1   -- 测试用
  end
  G.eraDetonate = detonate

  -- 机枪弹、机关炮弹攒着打（11-29）：每块「耐打」CHIP；机枪弹按伤害扣（7.62 毫米十几发、12.7 毫米七八发），20 毫米以上的炮弹 × 2.5（两三发）
  local CHIP = 300
  local function chipAmt(w, dmg)
    local a = dmg or (w and w.dmg) or 10
    if w and w.kind == "shell" and (w.cal or 0) >= 0.18 then a *= 2.5 end
    return a
  end
  G.ERA_CHIP = CHIP   -- 测试用
  -- 点 p 落在哪一块还在的块上（块四周放大半格）：射线没找到时用（命中盒是个大方块，打中的点不一定在块的正前方）
  local function blockAt(e, p)
    local E = e.era
    local base = baseOf(e)
    local best, bcf, bd = nil, nil, 1e9   -- 12-04：块小了、挨得密，几块的放大盒子会叠着——取面上离得最近的那块
    for i, b in ipairs(E.L.b) do
      if not E.dead[i] and not (E.off and E.off[i]) then
        local cf, w, h, t = TM.blockCF(E.L, b, base, e.ty or 0, TM.own(E.L, b) and 1 or E.kind.th)
        local lp = cf:PointToObjectSpace(p)
        if math.abs(lp.X) <= w / 2 + 0.5 and math.abs(lp.Y) <= h / 2 + 0.5 and math.abs(lp.Z) <= t / 2 + 1.2 then
          local dd = math.max(math.abs(lp.X) - w / 2, 0) + math.max(math.abs(lp.Y) - h / 2, 0) + math.abs(lp.Z) * 0.25
          if dd < bd then best, bcf, bd = i, cf, dd end
        end
      end
    end
    return best, bcf
  end
  -- 机枪弹、机关炮弹直接打在车上（Ents.lua hitThing、下面 G.eraShell）：p 打中的点、d 弹道方向（没有就朝车中心）；打掉了返回 true
  function G.eraChip(e, p, w, dmg, d)
    local E = e and e.era
    if not E or not e.alive or E.left <= 0 or typeof(p) ~= "Vector3" then return false end
    d = (typeof(d) == "Vector3" and d.Magnitude > 1e-3) and d.Unit or (e.root.CFrame.Position - p).Unit
    local i, _, cf = rayBlock(e, p - d * 1.5, d, 6)
    if not i then i, cf = blockAt(e, p) end
    if not i then return false end
    E.hp = E.hp or {}
    local left = (E.hp[i] or CHIP) - chipAmt(w, dmg)
    E.hp[i] = left
    if left > 0 then return false end
    detonate(e, i, cf)
    return true
  end

  -- 炮弹直接打在车上：坦克炮弹不管什么弹种都引爆打中的那块（返回伤害倍数，没挡 nil）；机关炮弹攒着打（不挡这一发）
  function G.eraShell(e, s, pos)
    local E = e and e.era
    if not E or not e.alive or E.left <= 0 or not s.w then return nil end
    local d = s.vel.Magnitude > 1e-3 and s.vel.Unit or (e.root.CFrame.Position - pos).Unit
    if s.w.fx ~= "tank" then
      G.eraChip(e, pos, s.w, s.w.dmg, d)
      return nil
    end
    local i, _, cf = rayBlock(e, pos - d * 1.5, d, 14)
    if not i then return nil end
    detonate(e, i, cf)
    -- 坦克炮的破甲弹、多用途弹（Ballistics 的 ce：聚能装药）：爆反照挡破甲弹那样挡（k）；穿甲弹、榴弹只有重型爆反削得动（ke）
    local am = s.w.ammo and BAL.AMMO[s.w.ammo]
    local mult = (am and am.ce) and (E.kind.k or 1) or (E.kind.ke or 1)
    if mult >= 1 then return nil end
    return mult
  end

  -- 这一发按哪一类挡：rkt 火箭弹 / msl 导弹 / nil 不管（炮弹、枪弹、炸弹……）；车上的反坦克导弹、炮射导弹 boomKind 不认，这里补上
  local function eraClass(w)
    if not w then return nil end
    local am = w.ammo and BAL.AMMO[w.ammo]
    if w.kind == "atgm" or (am and am.cls == "atgm") then return "msl" end
    return G.boomKind and G.boomKind(w)
  end
  G.eraClass = eraClass   -- 测试用

  -- 榴弹、炸弹在旁边炸（Ents.lua G.explode，用户 11-29「旁边落榴弹、炸弹不会炸掉附近的爆反块」）：离炸点够近的块被冲击波、破片引爆——
  --   范围按爆炸半径的三成五（125 毫米榴弹约三四格、炸弹十几格），一下最多炸几块（炮弹 3 块、炸弹 8 块），离得最近的先炸；不挡伤害
  function G.eraSplash(pos, w, r)
    if not w or (w.dmg or 0) < 120 then return end   -- 机枪、机关炮的小榴弹不够
    local R = math.clamp((r or w.splash or 8) * 0.35, 1.5, 14)
    local maxN = ((w.dmg or 0) >= 900) and 8 or 3
    for _, e in ipairs(G.vehicles or {}) do
      local E = e.era
      if E and e.alive and E.left > 0 and e ~= G.wtSkip and (e.root.CFrame.Position - pos).Magnitude < R + math.max(e.def.L, e.def.W) then
        local base = baseOf(e)
        local near = {}
        for i, b in ipairs(E.L.b) do
          if not E.dead[i] and not (E.off and E.off[i]) then
            local cf = TM.blockCF(E.L, b, base, e.ty or 0, TM.own(E.L, b) and 1 or E.kind.th)
            local dd = (cf.Position - pos).Magnitude
            if dd < R then near[#near + 1] = { i = i, cf = cf, d = dd } end
          end
        end
        table.sort(near, function(a, b) return a.d < b.d end)
        for k = 1, math.min(#near, maxN) do detonate(e, near[k].i, near[k].cf) end
      end
    end
  end

  -- 破甲类的爆炸（火箭弹、导弹）：炸点附近带爆反的车，顺着来向（没有就朝车中心）找块；返回 { [车] = 伤害倍数 }，没有 nil
  function G.eraBlast(pos, w, dir)
    local bk = eraClass(w)
    if bk ~= "rkt" and bk ~= "msl" then return nil end
    local single = (bk == "msl") and WD.singleCharge(w)   -- 单装药的导弹（陶式 1、红箭-73……）：照火箭弹按 k
    local out = nil
    for _, e in ipairs(G.vehicles or {}) do
      local E = e.era
      -- G.wtSkip：战雷伤害（Wt.lua G.wtShellHit）已经按这一发直接命中算过、也已经在这里炸过一块的那辆车——同一发的溅射（G.explode）不再炸它第二块
      if E and e.alive and E.left > 0 and e ~= G.wtSkip then
        local c = e.root.CFrame.Position
        local reach = math.max(e.def.L, e.def.W) * 0.5 + 6
        if (c - pos).Magnitude < reach then
          local d = (dir and dir.Magnitude > 1e-3) and dir.Unit or (c - pos).Unit
          local i, _, cf = rayBlock(e, pos - d * 2, d, 16)
          if i then
            detonate(e, i, cf)
            out = out or {}
            out[e] = (bk == "msl" and not single) and (E.kind.kt or E.kind.k) or E.kind.k   -- 串联装药：前级先引爆爆反，主装药照样往里钻
          end
        end
      end
    end
    return out
  end
end

return Era

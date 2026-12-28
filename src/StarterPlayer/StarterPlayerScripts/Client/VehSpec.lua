--!optimize 2
-- 一辆车的主要数据（用户 12-27「现在整套ui缺了那种硬核拟真坦克类游戏的感觉」）：机库左边的数据页、科技树的详情、局内选车的左栏共用这一份，
--   一处算、处处一样。数都是游戏里真在用的（VehDefs / WtDamage / Ballistics / AirDefs / FlightModel），只有发动机功率是给人看的（VehDefs.POWER）
--   G.vehSpec(it) → { { id, title, note, rows = { { 名字, 值, 整行 } … } } … }；整行 = true 的那条自己占一行（长名字），别的两条并排
local RS = game:GetService("ReplicatedStorage")
local VehSpec = {}

function VehSpec.init(G)
  local function req(n) return require(RS:WaitForChild(n)) end
  local VD, AD, WD, BAL, TM, WO = req("VehDefs"), req("AirDefs"), req("WtDamage"), req("Ballistics"), req("TankMods"), req("WtOptics")
  local okF, FM = pcall(req, "FlightModel")
  if not okF then FM = nil end
  local okH, HP = pcall(req, "HeliPhys")
  if not okH then HP = nil end
  local function L(a, b) return G.L(a, b) end
  local function T(k)
    local t = G.T and G.T(k)
    return (t and t ~= k) and t or nil
  end
  local M = AD.M or 2.8
  local MINUS = "−"

  -- 12345 → 12,345
  local function num(v)
    local s = tostring(math.floor(v + 0.5))
    local out = string.reverse(s):gsub("(%d%d%d)", "%1,"):reverse()
    return (out:gsub("^,", ""))
  end
  local function kmh(v) return math.floor(v / M * 3.6 + 0.5) .. " km/h" end
  local function dec(v, n)
    local s = string.format("%." .. (n or 1) .. "f", v)
    return (s:gsub("%.0$", ""))
  end

  local function ground(it, d)
    local mob, fire, prot = {}, {}, {}
    local sp = TM.SPEC and TM.SPEC[d.id]
    local hp = (sp and sp.hp) or (VD.POWER and VD.POWER[d.id])
    if d.mass then mob[#mob + 1] = { L("全重", "Weight"), dec(d.mass) .. " t" } end
    if hp then mob[#mob + 1] = { L("功率", "Power"), num(hp) .. " hp" } end
    if hp and d.mass then mob[#mob + 1] = { L("单位功率", "Power / weight"), dec(hp / d.mass) .. " hp/t" } end
    mob[#mob + 1] = { L("极速", "Top speed"), kmh(d.speed or 0) }
    if d.rev then mob[#mob + 1] = { L("倒车", "Reverse"), kmh(d.rev) } end
    local prof = WD.prof(d)
    local crew = 0   -- 车里真有几个人（WtDamage 摆进去的）
    local okC, lay = pcall(WD.layout, d)
    if okC and lay then crew = lay.nCrew or 0 end
    if crew > 0 then mob[#mob + 1] = { L("乘员", "Crew"), tostring(crew) } end

    local wid = d.weapons and d.weapons[1]
    local w = wid and VD.W[wid]
    if w then
      fire[#fire + 1] = { L("主武器", "Main weapon"), T("vw." .. wid) or w.name or wid, true }
      fire[#fire + 1] = { L("备弹", "Rounds"), num((w.mag or 1) + (w.reserve or 0)) }
      if w.kind == "shell" and w.rate then
        if w.rate >= 0.5 then fire[#fire + 1] = { L("装填", "Reload"), string.format("%.1f s", w.rate) }
        else fire[#fire + 1] = { L("射速", "Rate of fire"), num(60 / w.rate) .. L(" 发/分", " rpm") } end
      elseif (w.reload or 0) > 0 then fire[#fire + 1] = { L("装填", "Reload"), dec(w.reload) .. " s" } end
      local best = 0
      for _, k in ipairs(BAL.gunList(wid, d.id) or {}) do
        local pa = WD.AMMO[k]
        if pa and pa.p0 and pa.p0 > best then best = pa.p0 end
      end
      if best > 0 then fire[#fire + 1] = { L("穿深", "Penetration"), num(best) .. " mm" } end
    end
    if d.turret then
      local arc, el = d.turret.arc, d.turret.elev
      if arc then fire[#fire + 1] = { L("方向射界", "Gun arc"), MINUS .. -arc[1] .. "° +" .. arc[2] .. "°" }
      elseif d.turret.trav then fire[#fire + 1] = { L("炮塔转速", "Traverse"), dec(d.turret.trav) .. " °/s" } end
      if el then fire[#fire + 1] = { L("俯仰", "Elevation"), MINUS .. math.abs(el[1]) .. "° +" .. el[2] .. "°" } end
    end

    for _, f in ipairs({ { "tur", "f", L("炮塔正面", "Turret front") }, { "hull", "f", L("车体正面", "Hull front") }, { "tur", "s", L("炮塔侧面", "Turret side") }, { "hull", "s", L("车体侧面", "Hull side") } }) do
      local z = prof and prof[f[1]]
      local a = z and z[f[2]]
      if a then prot[#prot + 1] = { f[3], tostring(a[1]) .. " / " .. tostring(a[2]) } end
    end
    local okK, kit = pcall(WO.kit, it.key, d.id, nil, it.year, it.nat)
    local nv = okK and kit and WO.NV[kit.nv]
    local sight = nv and nv.short and L(nv.short[1], nv.en) or L("无", "None")
    fire[#fire + 1] = { L("夜视", "Night sight"), sight }
    return {
      { id = "mob", title = L("机动", "Mobility"), rows = mob },
      { id = "fire", title = L("火力", "Firepower"), rows = fire },
      { id = "prot", title = L("防护", "Protection"), note = L("动能 / 破甲  mm", "KE / HEAT  mm"), rows = prot },
    }
  end

  local function air(it, a)
    local fly, rad, arm = {}, {}, {}
    if a.vMax then fly[#fly + 1] = { L("最大速度", "Max speed"), num(a.vMax / M * 3.6) .. " km/h" } end
    if a.vMil then fly[#fly + 1] = { L("军推速度", "Military thrust"), num(a.vMil / M * 3.6) .. " km/h" } end
    if a.kind == "jet" and a.stall then fly[#fly + 1] = { L("失速速度", "Stall speed"), kmh(a.stall) } end
    if a.kind ~= "jet" and HP then   -- 直升机：重量、爬升、升限、旋翼（HeliPhys 按公开数据算出来的，飞起来就是这些）
      local okP, P = pcall(HP.params, a)
      if okP and P then
        local okQ, q = pcall(HP.perf, P)
        table.insert(fly, 1, { L("起飞重量", "Take-off weight"), num(P.mN) .. " kg" })
        table.insert(fly, 2, { L("功率", "Power"), num(P.pEng / 735.5) .. " hp" })
        if okQ and q.roc then fly[#fly + 1] = { L("爬升率", "Climb rate"), dec(q.roc) .. " m/s" } end
        fly[#fly + 1] = { L("最大重量", "Max weight"), num(P.mMax) .. " kg" }
        fly[#fly + 1] = { L("旋翼直径", "Rotor diameter"), dec(P.R * 2) .. " m" }
        fly[#fly + 1] = { L("机内油", "Internal fuel"), num(P.fuel) .. " kg" }
      end
    end
    local D = FM and a.kind == "jet" and (FM.get(a.id, it.key) or FM.get(a.like or ""))
    if D then
      local okC, c = pcall(FM.card, D)
      if okC and c then
        local dg = 180 / math.pi
        fly[#fly + 1] = { L("推重比", "Thrust / weight"), string.format("%.2f", c.tw) }
        fly[#fly + 1] = { L("持续转弯", "Sustained turn"), string.format("%.1f °/s", c.str * dg) }
        fly[#fly + 1] = { L("瞬时转弯", "Instant turn"), string.format("%.1f °/s", c.itr * dg) }
      end
      fly[#fly + 1] = { L("最大过载", "Max G"), "+" .. dec(D.nzP) .. " g" }
      fly[#fly + 1] = { L("滚转", "Roll rate"), D.pmax .. " °/s" }
    end
    local okR, r = pcall(AD.radarOf, a.id, it.key)
    if okR and r then
      local function km(g) return string.format("%.0f km", g / AD.Radars.M / 1000) end
      local rn = G.isZh() and r.name or (r.en or r.name)
      rad[#rad + 1] = { L("型号", "Type"), (rn:gsub("（[^）]*）", ""):gsub(" ?%([^%)]*%)", "")), true }
      rad[#rad + 1] = { L("搜索距离", "Search range"), km(r.range) }
      rad[#rad + 1] = { L("锁定距离", "Lock range"), km(r.lock) }
      rad[#rad + 1] = { L("扫描方位", "Azimuth"), "±" .. r.az .. "°" }
      if (r.tws or 0) > 0 then rad[#rad + 1] = { L("同时跟踪", "Tracks"), tostring(r.tws) } end
    end
    if a.st and #a.st > 0 then
      arm[#arm + 1] = { L("挂点", "Pylons"), tostring(#a.st) }
      local load, pk, fuel = nil, nil, nil
      if G.treeAirLoad then load, pk, fuel = G.treeAirLoad(it) end
      if fuel and a.kind == "jet" then arm[#arm + 1] = { L("内油", "Internal fuel"), math.floor(fuel * 100 + 0.5) .. "%" } end
      if FM and FM.loadout and load then
        local okL, Lo = pcall(FM.loadout, a, load, fuel or 1, { key = it.key, AD = AD })
        if okL and Lo and Lo.ext then arm[#arm + 1] = { L("外挂重量", "Stores weight"), num(Lo.ext) .. " kg" } end
      end
      local pn = pk and T("preset." .. pk)
      if pn then arm[#arm + 1] = { L("当前挂载", "Loadout"), pn, true } end
    end
    local out = { { id = "fly", title = L("飞行性能", "Flight performance"), rows = fly } }
    if #rad > 0 then out[#out + 1] = { id = "radar", title = L("雷达", "Radar"), rows = rad } end
    if #arm > 0 then out[#out + 1] = { id = "arm", title = L("外挂", "Stores"), rows = arm } end
    return out
  end

  G.vehSpec = function(it)
    if not it then return {} end
    local d = VD.get(it.play)
    if d then return ground(it, d) end
    local a = AD.get(it.play, it.key)
    return a and air(it, a) or {}
  end
  -- 外形尺寸（米）：长（带炮管）、宽、高；轮廓图上的尺寸线用
  G.vehDims = function(it)
    local d = VD.get(it.play)
    if d then return (d.L or 20) / M, (d.W or 9) / M, (d.H or 7) / M end
    local a = AD.get(it.play, it.key)
    if a then return (a.L or 45) / M, (a.W or 30) / M, (a.H or 13) / M end
    return 0, 0, 0
  end
end

return VehSpec

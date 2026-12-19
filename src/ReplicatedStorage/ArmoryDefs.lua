--!optimize 2
-- 全面大战场（共用）——武器测试场（用户 12-01「然后我需要一个训练场测试 我可以用我的准心发射所有可发射物 然后所有坦克 飞机 直升机排成三排
--   来测试不同角度的效果」）：游戏里能打出去的东西一张表、三排靶子各摆哪几型
--   · 武器表（AR.list）：服务器 Main/Armory.lua 按 how 照真游戏那套发射（同一套 G.launch / G.shell / G.botShot / 导引函数，伤害、穿深、超压、特效跟对局里一样），
--     客户端 Client/Armory.lua 按 grp 分组列选单。不写死型号：照 VehDefs.W、Ballistics.GUN、AirDefs.W、Config.Weapons、FortDefs.W、Config.TacPad 现算——
--     以后加了新炮、新弹、新导弹自动出现在选单里
--   · 靶子（AR.rows）：一排地面车、一排固定翼、一排直升机——科技树里每一型（同一型号只摆一辆：借同一个型号的几项写在一起），
--     再加上不在科技树里、但游戏里能生成的型号（VehDefs / AirDefs 里有的）
--   键：v:<车载武器>[:<弹种>]、a:<机载武器>、i:<步兵武器>、f:<工事武器>、t:<平板呼叫>、s:binoc（望远镜呼叫炮火）、s:wtarty（坦克呼叫火炮）
local RS = game:GetService("ReplicatedStorage")

local AR = {}

AR.GROUPS = { "tank", "ac", "atgm", "rkt", "aam", "agm", "bomb", "sam", "arty", "strike", "inf", "nuke" }
-- 测试场的范围（格）：镜头离靶场中心最远多少（水平）、离地最高多少；服务器按它查开火的位置（再多放一点）
AR.R = 4500
AR.UP = 2600
AR.RESPAWN = 10   -- 打掉的靶子几秒后原处再来一个（12-02 用户「训练场被打掉的载具尸体就消失吧 然后刷新一个新的」：残骸 10 秒收走，同时补一辆；R 键马上全部重摆）
AR.AUTO_MIN = 1 / 40   -- 按住连发最快一秒 40 发（M61 这种一秒八十多发的照这个封顶：服务器、客户端都不至于被弹丸淹了）
AR.ONE_MIN = 0.3       -- 单发的两发最少隔多久（不按装填时间：测试场要的是快）

local cache = nil

local function req(name)
  local ok, m = pcall(function() return require(RS:WaitForChild(name, 10)) end)
  return ok and m or nil
end

-- 坦克炮按口径排（gun125 → 125）；不是 gunNNN 的排在后面
local function calOf(id)
  return tonumber(string.match(id, "^gun(%d+)")) or 0
end
local function sortedKeys(t, cmp)
  local out = {}
  for k in pairs(t or {}) do out[#out + 1] = k end
  table.sort(out, cmp)
  return out
end

-- 武器表：{ entries = { 项… }（按组、组里按顺序）, byKey = { 键 = 项 }, byGrp = { 组 = { 项… } } }
--   项：key、grp 组、how 怎么打（服务器 Armory.lua 的 FIRE[how]）、src 表（vd / ad / inf / fort / tac / strike）、wid 武器键、am 弹种、
--     auto 按住连发、rate 两发最少隔几秒、guide（line 顺着准星线 / home 追准星下的靶子或那一点 / pursuit 追准星下的靶子）、nuke 核武器
function AR.list()
  if cache then return cache end
  local Config = req("Config") or {}
  local VD = req("VehDefs")
  local AD = req("AirDefs")
  local BAL = req("Ballistics")
  local FD = req("FortDefs")
  local out, byKey, byGrp = {}, {}, {}
  for _, g in ipairs(AR.GROUPS) do byGrp[g] = {} end
  local function add(e)
    if byKey[e.key] then return end
    -- 按住连发的照武器自己的射速（封顶一秒 40 发）；单发的不等装填（slow：呼叫炮火、核导弹这种一下好多发的，隔久一点）
    e.rate = e.auto and math.max(AR.AUTO_MIN, e.rate or AR.AUTO_MIN) or (e.slow or AR.ONE_MIN)
    byKey[e.key] = e
    table.insert(byGrp[e.grp], e)
  end
  -- 车载武器（VehDefs.W）
  if VD and VD.W then
    local W = VD.W
    -- 坦克炮、双联机关炮（Ballistics 认得的炮：每种弹一项）——口径大的在前
    local guns = sortedKeys(BAL and BAL.GUN, function(a, b)
      local ca, cb = calOf(a), calOf(b)
      if ca ~= cb then return ca > cb end
      return a < b
    end)
    for _, wid in ipairs(guns) do
      local w = W[wid]
      if w then
        local grp = (w.kind == "atgm") and "atgm" or ((w.fx == "tank") and "tank" or "ac")
        for i, am in ipairs(BAL.GUN[wid]) do
          local a = BAL.AMMO[am]
          if a then
            local how = (w.kind == "atgm") and "vatgm" or "bal"
            local auto = w.kind == "shell" and (w.rate or 1) < 0.5
            add({ key = "v:" .. wid .. ":" .. am, grp = grp, how = how, src = "vd", wid = wid, am = am, auto = auto, rate = w.rate,
              guide = (how == "vatgm" or a.cls == "atgm") and "line" or nil, ord = i })
          end
        end
      end
    end
    for _, wid in ipairs(sortedKeys(W)) do
      local w = W[wid]
      if not (BAL and BAL.GUN and BAL.GUN[wid]) then
        if w.kind == "shell" and w.agl then
          add({ key = "v:" .. wid, grp = "ac", how = "agl", src = "vd", wid = wid, auto = true, rate = w.rate })
        elseif w.kind == "shell" then
          local auto = (w.rate or 1) < 0.5
          add({ key = "v:" .. wid, grp = (w.fx == "tank") and "tank" or "ac", how = "vshell", src = "vd", wid = wid, auto = auto, rate = w.rate })
        elseif w.kind == "gun" then
          add({ key = "v:" .. wid, grp = "ac", how = "vgun", src = "vd", wid = wid, auto = true, rate = w.rate })
        elseif w.kind == "atgm" then
          add({ key = "v:" .. wid, grp = "atgm", how = "vatgm", src = "vd", wid = wid, rate = w.rate, guide = "line" })
        elseif w.kind == "rkt" then
          add({ key = "v:" .. wid, grp = "rkt", how = "vrkt", src = "vd", wid = wid, auto = true, rate = w.rate })
        elseif w.kind == "sam" and AD and AD.W and AD.W[wid] then
          add({ key = "v:" .. wid, grp = "sam", how = "vsam", src = "vd", wid = wid, rate = w.rate, guide = "home" })
        elseif w.kind == "arty" then
          add({ key = "v:" .. wid, grp = "arty", how = "varty", src = "vd", wid = wid, rate = w.rate })
        end
      end
    end
  end
  -- 机载武器（AirDefs.W）：航炮、空空、空地、炸弹、火箭弹；副油箱不是弹；核导弹另外一组（选单里默认藏着）
  if AD and AD.W then
    local KIND = { gun = { "ac", "agun" }, aam = { "aam", "aam" }, agm = { "agm", "agm" }, bomb = { "bomb", "bomb" }, rkt = { "rkt", "arkt" } }
    for _, wid in ipairs(sortedKeys(AD.W)) do
      local w = AD.W[wid]
      local k = KIND[w.kind]
      if w.nuke then
        add({ key = "a:" .. wid, grp = "nuke", how = "nuke", src = "ad", wid = wid, nuke = true, slow = 3 })
      elseif k then
        local guide = (w.kind == "aam" or w.kind == "agm" or (w.kind == "bomb" and w.guided)) and "home" or nil
        add({ key = "a:" .. wid, grp = k[1], how = k[2], src = "ad", wid = wid, auto = (w.kind == "gun" or w.kind == "rkt"), rate = w.rate, guide = guide })
      end
    end
  end
  -- 步兵武器（Config.Weapons）：火箭筒、便携防空导弹、迫击炮、手雷、望远镜呼叫炮火；枪（各兵种的步枪、机枪、狙击枪……）
  local CW = Config.Weapons or {}
  local IK = { proj = { "rkt", "proj" }, lock = { "sam", "lock" }, mortar = { "arty", "mortar" }, throw = { "inf", "throw" } }
  for _, wid in ipairs(sortedKeys(CW)) do
    local w = CW[wid]
    local k = IK[w.kind]
    if k then
      add({ key = "i:" .. wid, grp = k[1], how = k[2], src = "inf", wid = wid, rate = w.rate, guide = (w.kind == "lock") and "pursuit" or nil })
    elseif w.kind == "gun" then
      add({ key = "i:" .. wid, grp = "inf", how = "igun", src = "inf", wid = wid, auto = w.auto == true, rate = w.rate })
    elseif w.kind == "spot" and w.strike then
      add({ key = "s:binoc", grp = "arty", how = "binoc", src = "strike", wid = wid, slow = 1 })
    end
  end
  -- 坦克呼叫的火炮支援（WtMatch.lua 的 wtArty：准星下那块地延迟几秒落一轮）
  add({ key = "s:wtarty", grp = "arty", how = "wtarty", src = "strike", wid = "wtarty", slow = 1 })
  -- 地图工事的炮（FortDefs.W）：机枪、岸防炮、高炮、榴弹炮
  if FD and FD.W then
    local FK = { gun = { "ac", "fgun", true }, shell = { "arty", "fshell", false }, flak = { "ac", "flak", true }, arty = { "arty", "farty", false } }
    for _, wid in ipairs(sortedKeys(FD.W)) do
      local w = FD.W[wid]
      local k = FK[w.kind]
      if k then add({ key = "f:" .. wid, grp = k[1], how = k[2], src = "fort", wid = wid, auto = k[3], rate = w.rate }) end
    end
  end
  -- 战术平板的空中打击（Config.TacPad：精确打击、机炮扫射、集束轰炸）
  local TP = Config.TacPad
  for _, id in ipairs((TP and TP.order) or {}) do
    local it = TP.items and TP.items[id]
    if it and it.w then add({ key = "t:" .. id, grp = "strike", how = "tac", src = "tac", wid = id, slow = 1 }) end
  end
  for i, g in ipairs(AR.GROUPS) do
    for j, e in ipairs(byGrp[g]) do
      e.gi, e.ord2 = i, j
      table.insert(out, e)
    end
  end
  cache = { entries = out, byKey = byKey, byGrp = byGrp }
  return cache
end

-- 这把武器的武器表（伤害、射程……）
function AR.weapon(e)
  if not e then return nil end
  if e.src == "vd" then local VD = req("VehDefs") return VD and VD.W[e.wid] end
  if e.src == "ad" then local AD = req("AirDefs") return AD and AD.W[e.wid] end
  if e.src == "inf" then local C = req("Config") return C and C.Weapons and C.Weapons[e.wid] end
  if e.src == "fort" then local FD = req("FortDefs") return FD and FD.W[e.wid] end
  if e.src == "tac" then local C = req("Config") return C and C.TacPad and C.TacPad.items[e.wid] end
  return nil
end

-- 哪一辆 / 哪一架带着这把武器（选单上写「120 毫米炮（M256） · M1A2」）：科技树里头一个用它的（按系、按树的顺序），返回科技树的键或型号
local carry = nil
function AR.carrier(e)
  if not e or (e.src ~= "vd" and e.src ~= "ad") then return nil end
  if not carry then
    carry = { vd = {}, ad = {} }
    local TT, VD, AD = req("TechTree"), req("VehDefs"), req("AirDefs")
    local function note(src, wid, k)
      if wid and carry[src][wid] == nil then carry[src][wid] = k end
    end
    local function scan(id, k)
      local d = VD and VD.get(id)
      if d then for _, wid in ipairs(d.weapons or {}) do note("vd", wid, k) end end
      local a = AD and AD.get(id)
      if a then
        note("ad", a.gun, k)
        for _, s in ipairs(a.st or {}) do
          for _, wid in ipairs(s.opts or {}) do note("ad", wid, k) end
        end
      end
    end
    for _, nat in ipairs((TT and TT.NATIONS) or {}) do
      for _, br in ipairs(TT.BRANCHES) do
        for _, it in ipairs(TT.list[nat][br]) do scan(it.play, "tree." .. it.key) end
      end
    end
    for id in pairs((VD and VD.D) or {}) do scan(id, "veh." .. id) end
    for id in pairs((AD and AD.D) or {}) do scan(id, "veh." .. id) end
  end
  return carry[e.src][e.wid]
end

-- 三排靶子：{ ground = { 项… }, air = { … }, heli = { … } }；项 { id 型号, key 科技树的键（第一项）, keys 用这个型号的科技树各项, nat 系, extra 不在科技树里 }
--   科技树按系（TechTree.NATIONS）、树里的顺序排；同一型号只摆一辆（借同一个型号的几项写在一起）；科技树外能生成的型号排在每排最后
local rowsCache = nil
function AR.rows()
  if rowsCache then return rowsCache end
  local TT, VD, AD = req("TechTree"), req("VehDefs"), req("AirDefs")
  local rows = { ground = {}, air = {}, heli = {} }
  local seen = {}
  for _, nat in ipairs((TT and TT.NATIONS) or {}) do
    for _, br in ipairs(TT.BRANCHES) do
      for _, it in ipairs(TT.list[nat][br]) do
        local id = it.play
        local ok = (br == "ground") and VD and VD.get(id) or ((br ~= "ground") and AD and AD.get(id))
        if ok then
          local r = seen[id]
          if r then
            table.insert(r.keys, it.key)
          else
            r = { id = id, key = it.key, keys = { it.key }, nat = nat, br = it.br }
            seen[id] = r
            table.insert(rows[br], r)
          end
        end
      end
    end
  end
  for _, id in ipairs(sortedKeys(VD and VD.D)) do
    if not seen[id] then
      seen[id] = true
      table.insert(rows.ground, { id = id, keys = {}, extra = true })
    end
  end
  for _, id in ipairs(sortedKeys(AD and AD.D)) do
    if not seen[id] then
      seen[id] = true
      local d = AD.get(id)
      table.insert((d and d.kind == "heli") and rows.heli or rows.air, { id = id, keys = {}, extra = true })
    end
  end
  rowsCache = rows
  return rows
end

return AR

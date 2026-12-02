-- 地面载具平衡对照表（模拟器，只打印、不判对错）：python3 tools/mock/run.py tools/mock/gbal.lua
--   用户 12-02「根据最新的提交给地面载具做一个平衡性调整」：科技树里每一辆地面车按战斗等级排开，并排列出：
--   出厂弹 / 研究满（前三种弹里最强的）在 1000 米的穿深、炮塔 / 车体正面装甲（动能 / 破甲等效毫米）、装填间隔、
--   公路速度、炮塔转速、炮的俯角、夜视（none / ir 主动红外 / ii 微光 / th1 一代热像 / th2 二代热像）、稳定器、导弹穿深
local T = dofile(MOCK_DIR .. "/common.lua")
local R = T.R
T.scripts = dofile(MOCK_DIR .. "/load.lua")(R, SRC_DIR)   -- 只把源码树装进来（不开服：这里只读数据表）
local RS = R.services.ReplicatedStorage
local VD = R.require(RS:FindFirstChild("VehDefs"))
local B = R.require(RS:FindFirstChild("Ballistics"))
local WD = R.require(RS:FindFirstChild("WtDamage"))
local TT = R.require(RS:FindFirstChild("TechTree"))
local O = R.require(RS:FindFirstChild("WtOptics"))

local COLN = { "MBT", "MBT2", "LT/TD", "IFV", "SPAA" }
local rows = {}
for _, nat in ipairs(TT.NATIONS) do
  for _, it in ipairs(TT.list[nat].ground or {}) do
    local id = it.play or it.veh
    local d = VD.get(id)
    if d then
      local wl = d.weapons or {}
      local gid = wl[1]
      local w = gid and VD.W[gid]
      local ammo = gid and B.GUN[gid]
      local stockP, maxP, stockT = 0, 0, "-"
      if ammo then
        for i = 1, math.min(3, #ammo) do
          local p, a = WD.pen({ ammo = ammo[i] }, 1000)
          if a then
            if i == 1 then stockP, stockT = p, a.t end
            if p > maxP then maxP = p end
          end
        end
      elseif w then
        local p, a = WD.pen({ id = gid, kind = w.kind }, 1000)
        stockP, maxP, stockT = p or 0, p or 0, a and a.t or "-"
      end
      local atgm = 0
      for _, wid in ipairs(wl) do
        local ww = VD.W[wid]
        if ww and (ww.kind == "atgm" or ww.atgm) then
          local p = WD.pen({ id = wid, kind = ww.kind }, 1000)
          if p and p > atgm then atgm = p end
        end
      end
      if ammo then
        for i = 1, math.min(3, #ammo) do   -- 只算研究得到的前三种（第四种起研究不到：苏系的 9M119「反射」排第四，游戏里没有）
          local a = ammo[i]
          local bb = B.AMMO[a]
          if bb and bb.cls == "atgm" then
            local p = WD.pen({ ammo = a }, 1000)
            if p and p > atgm then atgm = p end
          end
        end
      end
      local P = WD.prof(d) or {}
      local tf = P.tur and P.tur.f or { 0, 0 }
      local hf = P.hull and P.hull.f or { 0, 0 }
      local ts = P.tur and P.tur.s or { 0, 0 }
      table.insert(rows, { key = it.key, nat = nat, col = it.col, br = it.br, id = id, year = it.year,
        gun = gid or "-", rate = w and w.rate or 0, stock = stockP, stockT = stockT, max = maxP, atgm = atgm,
        tfk = tf[1], tfc = tf[2], hfk = hf[1], hfc = hf[2], tsk = ts[1],
        spd = (d.speed or 0) / 2.8 * 3.6, acc = d.accel or 0, trav = d.turret and d.turret.trav or 0,
        dep = d.turret and d.turret.elev and d.turret.elev[1] or 0, nv = O.kit(it.key, id, nil, it.year, nat).nv or "?",
        stab = not d.noStab, hp = d.hp or 0, cat = d.cat or "?" })
    end
  end
end
table.sort(rows, function(a, b) if a.col ~= b.col then return a.col < b.col end return a.br < b.br end)
print(string.format("%-14s %-3s %-5s %4s %-11s %4s %5s %5s %5s %-3s %4s %4s %4s %4s %4s %3s %3s %4s %-4s %s",
  "key", "nat", "col", "BR", "gun", "rel", "stock", "max", "atgm", "t", "TFk", "TFc", "HFk", "HFc", "TSk", "kmh", "trv", "dep", "nv", "stab"))
for _, r in ipairs(rows) do
  print(string.format("%-14s %-3s %-5s %4.1f %-11s %4.1f %5d %5d %5d %-3s %4d %4d %4d %4d %4d %3d %3d %4d %-4s %s",
    r.key, r.nat, COLN[r.col] or "?", r.br, tostring(r.gun):sub(1, 11), r.rate, math.floor(r.stock), math.floor(r.max), math.floor(r.atgm), tostring(r.stockT),
    r.tfk, r.tfc, r.hfk, r.hfc, r.tsk, math.floor(r.spd + 0.5), r.trav, r.dep, tostring(r.nv), r.stab and "y" or "n"))
end

-- 12-02 平衡调整后要一直守住的几条（改弹、改战斗等级的时候别又打回去）
local check = T.check
local byKey = {}
for _, r in ipairs(rows) do byKey[r.key] = r end
print("── 平衡检查")
-- ① 射流弹：比同口径最好的常规破甲弹高不过 15%（原来 105 / 120 / 125 是 760 / 900 / 950，战斗等级 7.0 的 M60、豹 1 研究满正面打穿高两三档的车）
for jet, heats in pairs({ jet105 = { "m456", "dm12h" }, jet120 = { "m830", "m830a1", "dm12" }, jet125 = { "bk31", "bk18m", "heat125" } }) do
  local pj = WD.pen({ ammo = jet }, 1000)
  local best = 0
  for _, h in ipairs(heats) do
    local p = WD.pen({ ammo = h }, 1000)
    if p and p > best then best = p end
  end
  check(pj and best > 0 and pj <= best * 1.15, string.format("%s 1 公里穿深 %d，同口径最好的破甲弹 %d（不超 15%%）", jet, math.floor(pj or 0), math.floor(best)))
end
-- ② 战斗等级 9.0 以下的主战坦克研究满也打不穿 560 毫米（9.7 以上车的正面）
for _, r in ipairs(rows) do
  if r.col <= 2 and r.br < 9.0 then
    check(r.max <= 560, string.format("%s（%.1f）研究满穿深 %d ≤ 560", r.key, r.br, math.floor(r.max)))
  end
end
-- ③ 10 式、豹 2A5 出厂弹 ≥ 550（原来借豹 2A4 的 DM33：490，离了射流弹 10.7 / 11.3 打不动同档的车）；
--   10.7 以上的主战坦克研究满 ≥ 550（苏系 T-80U、T-90A 出厂 3BM42 才 530，靠装甲、破甲弹——同战雷，不算错）
for _, k in ipairs({ "de_leo2a5", "jp_type10" }) do
  local r = byKey[k]
  check(r ~= nil and r.stock >= 550, string.format("%s（%.1f）出厂弹穿深 %d ≥ 550", k, r and r.br or 0, math.floor(r and r.stock or 0)))
end
for _, r in ipairs(rows) do
  if r.col <= 2 and r.br >= 10.7 then
    check(r.max >= 550, string.format("%s（%.1f）研究满穿深 %d ≥ 550", r.key, r.br, math.floor(r.max)))
  end
end
-- ④ 同一门炮、同样装甲档次的车放在一起：74 式改 = 豹 1A5（同一门 105 炮、同 DM33）；豹 2A0 不低于同代 M1；BMPT 不超 11.0（30 毫米炮打不动 12.0 正面）
local function br(k) return byKey[k] and byKey[k].br or -1 end
check(br("jp_type74g") == br("de_leo1a5"), string.format("74 式改 %.1f = 豹 1A5 %.1f", br("jp_type74g"), br("de_leo1a5")))
check(br("de_leo2a0") >= br("us_m1"), string.format("豹 2A0 %.1f ≥ M1 %.1f", br("de_leo2a0"), br("us_m1")))
check(br("ru_bmpt") <= 11.0, string.format("BMPT %.1f ≤ 11.0", br("ru_bmpt")))
check(br("cn_96") <= br("ru_t72b"), string.format("96 式 %.1f ≤ T-72B %.1f（96 式装甲、炮都比 T-72B 弱）", br("cn_96"), br("ru_t72b")))
-- ⑤ 新弹都有名字、图片、弹道
local AP = R.require(RS:FindFirstChild("AmmoPics"))
local TK = nil   -- 坦克平显弹名表（WtTank.lua 的 AMMO_INFO：本地表，按源码文本查）
do
  local f = io.open(SRC_DIR .. "/StarterPlayer/StarterPlayerScripts/Client/WtTank.lua")
  if f then
    local src = f:read("*a")
    f:close()
    TK = {}
    for k, nm in src:gmatch("(%w+) = { \"([^\"]+)\", \"[^\"]*\", \"[^\"]*\" }") do TK[k] = { nm } end
  end
end
for _, a in ipairs({ "dm43", "t10ap" }) do
  check(B.AMMO[a] ~= nil and WD.AMMO[a] ~= nil, a .. "：弹道表、穿深表里都有")
  local pic = AP.ammo and (AP.ammo[a] or a)
  check(pic ~= nil and AP.pics[pic] ~= nil and AP.pics1[pic] ~= nil, a .. "：有弹种图片（借 " .. tostring(pic) .. "）")
  check(TK and TK[a] ~= nil, a .. "：平显上有弹名（" .. tostring(TK and TK[a] and TK[a][1]) .. "）")
end
for _, g in ipairs({ "gun120l44a5", "gun120t10" }) do
  check(VD.W[g] ~= nil and B.GUN[g] ~= nil, g .. "：型号表、弹种表里都有")
end
T.summary()

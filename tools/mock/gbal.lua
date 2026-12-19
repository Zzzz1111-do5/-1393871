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
      -- 12-04：这辆车的弹药表照战雷那辆车（Ballistics.gunList）；出厂弹 = 不用研究的那几种里穿得最深的，研究满 = 整张表里穿得最深的（不算导弹）
      local ammo = gid and B.GUN[gid] and B.gunList(gid, id)
      local stockP, maxP, stockT = 0, 0, "-"
      if ammo then
        for _, k in ipairs(ammo) do
          local bb = B.AMMO[k]
          local p, a = WD.pen({ ammo = k }, 1000)
          if a and bb and bb.cls ~= "atgm" and not bb.smoke then
            if not B.needMod(id, k) and p > stockP then stockP, stockT = p, a.t end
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
        for _, a in ipairs(ammo) do   -- 炮射导弹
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
-- ①②③（12-04 改）：弹的穿深不再是我们自己调的数——每辆车的弹药表、每种弹的穿深照战雷那辆车的资料卡（WtShells，测试 wtshells.lua）。
--   原来守的那几条（射流弹不超同口径破甲弹 15%、9.0 以下研究满 ≤ 560、10 式 / 豹 2A5 出厂弹 ≥ 550）是我们自己定的平衡线，
--   射流弹战雷里没有、已经从各车的弹药表里去掉；这里只留一条：每辆有炮的主战坦克出厂弹、研究满都查得到穿深，研究满不比出厂弹差
for _, r in ipairs(rows) do
  if r.col <= 2 and B.GUN[r.gun] then
    check(r.stock > 0 and r.max >= r.stock, string.format("%s（%.1f）出厂弹 %d、研究满 %d 毫米（1000 米）", r.key, r.br, math.floor(r.stock), math.floor(r.max)))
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

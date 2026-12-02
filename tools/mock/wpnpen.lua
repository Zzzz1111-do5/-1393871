-- 车载武器的穿深都有着落（模拟器）：python3 tools/mock/run.py tools/mock/wpnpen.lua
--   用户 11-29「步战车是否平衡」查出来的：黄鼠狼 1A3 的米兰导弹、Rh 202 机关炮在 WtDamage 里没有自己的表项，按武器种类落到通用那一行——
--   导弹（atgm）那时连通用行都没有，落到机枪弹的 8 毫米；Rh 202 当成 40 毫米榴弹。这里挨个查：
--   · 导弹（atgm）：每一样都要有自己的表项（单装药 / 串联写清楚），兜底的 KIND.atgm 不能是机枪那一行
--   · 炮弹（shell）：坦克炮在 Ballistics.GUN 里有弹种表，机关炮、榴弹发射器要有 WtDamage.WPN 的表项（防空炮 ac25g / ac30aa / ac35 / vulcan / gau8 之类打飞机为主，只报不算错）
--   · 步战车一列：每一辆的主炮、导弹的穿深打印出来（平衡对照）
local T = dofile(MOCK_DIR .. "/common.lua")
local R = T.R
T.scripts = dofile(MOCK_DIR .. "/load.lua")(R, SRC_DIR)
local check = T.check
local RS = R.services.ReplicatedStorage
local VD = R.require(RS:FindFirstChild("VehDefs"))
local WD = R.require(RS:FindFirstChild("WtDamage"))
local BAL = R.require(RS:FindFirstChild("Ballistics"))
local TT = R.require(RS:FindFirstChild("TechTree"))
local users = {}
for id, d in pairs(VD.D) do for _, w in ipairs(d.weapons or {}) do users[w] = users[w] or {} table.insert(users[w], id) end end
local AA = { ac25g = true, ac30aa = true, ac35 = true, vulcan = true, gau8 = true, ac30 = true }   -- 防空、坦克改装件（打飞机为主）
local ks = {}
for k in pairs(VD.W) do if users[k] then table.insert(ks, k) end end
table.sort(ks)
local badM, badS, soft = {}, {}, {}
for _, k in ipairs(ks) do
  local w = VD.W[k]
  local own = WD.WPN[k] ~= nil
  if w.kind == "atgm" and not own then table.insert(badM, k) end
  if w.kind == "shell" and not own and not BAL.GUN[k] then
    if AA[k] then table.insert(soft, k) else table.insert(badS, k) end
  end
end
check(WD.KIND.atgm ~= nil and WD.KIND.atgm.p0 >= 300 and WD.KIND.atgm.t == "ce", "没写表项的导弹兜底按破甲算（不是机枪的 8 毫米）")
check(#badM == 0, "每一样导弹都有自己的穿深表项" .. (#badM > 0 and ("：缺 " .. table.concat(badM, "、")) or ""))
check(#badS == 0, "机关炮、榴弹发射器都有自己的穿深表项" .. (#badS > 0 and ("：缺 " .. table.concat(badS, "、")) or ""))
if #soft > 0 then print("   （防空炮按通用炮弹算，没算错：" .. table.concat(soft, "、") .. "）") end
local mp = WD.pen(VD.W.milan, 0)
check(mp >= 450, "米兰 2 破甲 " .. math.floor(mp) .. " 毫米")
local rp0, rp1 = WD.pen(VD.W.rh202, 0), WD.pen(VD.W.rh202, 1000)
check(rp0 > rp1 and select(2, WD.pen(VD.W.rh202, 0)).t == "ke", string.format("Rh 202 是穿甲弹、随距离掉（%d → %d 毫米）", rp0, rp1))
check(VD.W.ac2a42 and VD.W.ac2a42.speed >= 2500, "BMP-2 的 2A42 初速按真炮（" .. tostring(VD.W.ac2a42 and math.floor(VD.W.ac2a42.speed / 2.8)) .. " 米 / 秒）")
-- 步战车一列：主炮、导弹对照
print("   步战车（战斗等级、主炮 0 / 1000 米穿深、射速、导弹破甲 / 速度 / 待发）：")
local rows = {}
for _, nat in ipairs(TT.NATIONS) do
  for _, it in ipairs((TT.list[nat] or {}).ground or {}) do
    local d = VD.get(it.play)
    if d and it.col == 4 then table.insert(rows, { it = it, d = d }) end
  end
end
table.sort(rows, function(a, b) return a.it.br < b.it.br end)
for _, r in ipairs(rows) do
  local main, atgm = nil, nil
  for _, wid in ipairs(r.d.weapons) do
    local w = VD.W[wid]
    if w and w.kind == "shell" and not main then main = wid end
    if w and w.kind == "atgm" and not atgm then atgm = wid end
  end
  local w, a = main and VD.W[main], atgm and VD.W[atgm]
  print(string.format("     %-14s %4.1f  %-9s %4d/%-4d %4d 发/分  %-9s %5s %4s %s", r.it.key, r.it.br, main or "-", w and WD.pen(w, 0) or 0, w and WD.pen(w, 1000) or 0,
    w and math.floor(60 / w.rate + 0.5) or 0, atgm or "-", a and tostring(math.floor(WD.pen(a, 0))) or "-", a and tostring(math.floor(a.speed / 2.8)) or "-", a and tostring(a.mag) or "-"))
end
check(#R.errors == 0, "没有报错：" .. table.concat(R.errors, " | "):sub(1, 600))
T.summary()

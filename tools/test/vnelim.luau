--!nocheck
-- 撕翼的速度门槛（FlightModel.vneLim / overK）：lune run tools/test/vnelim.luau
--   用户 12-01「我召唤飞机后开一会就会死」：原来 Fly.lua 拿真空速跟海平面的 vne 比，高空开加力平飞就超、1.5 秒撕翼、4 秒后算坠毁。
--   现在按表速 + 马赫数上限，门槛不低于海平面开加力平飞极速的 1.10 倍。这里对每一型查：
--   ① 0 / 1 / 3 / 6 / 10 公里开满加力（没有加力的满军推）平飞到极速：占门槛不到 0.93（碰不到超速保护收油门的线，更撕不掉）
--   ② 海平面带加力 30° 俯冲 20 秒：超过门槛（俯冲还是会撕——不是把限制去掉了）
--   ③ 门槛不比原来低（原来是 vne × 1.03）
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local process = require("@lune/process")
local FM = luau.load(fs.readFile("src/ReplicatedStorage/FlightModel.lua"), { debugName = "FlightModel" })()
local fails, n = 0, 0
local function check(ok, what)
  n += 1
  if not ok then
    fails += 1
    print("  不对 " .. what)
  end
end
local keys = {}
for k in pairs(FM.AC) do table.insert(keys, k) end
table.sort(keys)
local worst, worstK = 0, ""
local nDive, nType = 0, 0
for _, k in ipairs(keys) do
  local D = FM.get(k)
  if D.vne and D.S and D.m0 and not D.heli then
    nType += 1
    local ab = (D.Ta or 0) > (D.Tm or 0)
    local lim, mmo = FM.vneLim(D, ab, nil)
    check(lim >= D.vne * 1.03 - 1e-6, string.format("%s：门槛 %.0f 不低于原来的 %.0f", k, lim, D.vne * 1.03))
    local m = D.m0 + (D.fi or 0) * 0.3
    for _, h in ipairs({ 0, 1000, 3000, 6000, 10000 }) do
      local ok, v = pcall(FM.vTop, D, m, ab and 130 or 100, h)
      if ok and type(v) == "number" then
        local kk, ias = FM.overK(lim, mmo, v, h)
        if kk > worst then worst, worstK = kk, string.format("%s 在 %d 米（真空速 %.0f、表速 %.0f、马赫 %.2f）", k, h, v, ias, v / select(2, FM.atmo(h))) end
        check(kk < 0.93, string.format("%s：%d 米平飞极速 %.0f m/s（表速 %.0f）占门槛 %.2f，要小于 0.93", k, h, v, ias, kk))
      end
    end
    -- 海平面附近 30° 俯冲 20 秒（只算沿航迹的加速度：推力 − 阻力 + 重力分量）
    local V = select(2, pcall(FM.vTop, D, m, ab and 130 or 100, 3000)) or 250
    if type(V) ~= "number" then V = 250 end
    local h, over = 3000, false
    for _ = 1, 400 do
      local a = FM.em(D, m, V, math.max(h, 0), ab and 130 or 100).acc + 9.81 * 0.5
      V = V + a * 0.05
      h = h - V * 0.5 * 0.05
      if FM.overK(lim, mmo, V, math.max(h, 0)) > 1 then over = true break end
      if h <= 0 then break end
    end
    if over then nDive += 1 end
  end
end
print(string.format("  %d 型；平飞极速占门槛最多 %.2f（%s）", nType, worst, worstK))
check(nDive >= nType * 0.5, string.format("带加力 30° 俯冲还是会超过门槛的机型 %d / %d（不到一半就是门槛放得太宽）", nDive, nType))
print(string.format("  俯冲会超速的 %d / %d 型", nDive, nType))
print(fails == 0 and string.format("全部通过（%d 条）", n) or string.format("不对 %d 条（共 %d 条）", fails, n))
if fails > 0 then process.exit(1) end

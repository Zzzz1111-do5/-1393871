-- 挂载照战雷（模拟器，只读数据、不开服）：python3 tools/mock/run.py tools/mock/wtload.lua
--   用户 12-01「包括部分飞机的挂载导弹是否超时代了 我需要完全按照战雷的规则来」——AirDefs.VER（同一型号的不同版本各挂各的）
--   ① 版本表没写错（AirDefs.VER_BAD 空）；科技树里每一架飞机 / 直升机按自己的键取到那一版：每个挂点能挂的弹都有、有名字、有写实小图，
--      每一套预设都挂得上（presetLoad 和预设表一样）、多联挂架的枚数和型号的挂点表是同一张
--   ② 超时代 / 不是这一版的弹没了（照战雷 2.61 那一版能挂什么：F-16A 没有 AIM-120 / AIM-9X、F-14A 没有 AIM-120、歼-10A 没有霹雳-15、
--      米格-29（9.12）没有 R-73、苏-25 / 苏-27 不挂中国的 250-2……），该有的有（米格-29G 的 R-73、苏-27SM 的 R-77、F-15E 的保形挂点……）
--   ③ 服务器出生（AirDefs.get 不带键）按所有版本的并集放行：每一版每一套预设都过得了；带键那一版严格查：别的版本的弹清掉
--   ④ 写实小图（StorePics）：挂在飞机上的每一种弹都有图、每张图解出来正好 size × size、图集位置在 1024 × 512 里
local T = dofile(MOCK_DIR .. "/common.lua")
local R = T.R
local check = T.check
T.scripts = dofile(MOCK_DIR .. "/load.lua")(R, SRC_DIR)
local RS = R.services.ReplicatedStorage
local AD = R.require(RS:FindFirstChild("AirDefs"))
local TT = R.require(RS:FindFirstChild("TechTree"))
local Lang = R.require(RS:FindFirstChild("Lang"))
local SP = R.require(RS:FindFirstChild("StorePics"))
local function tfind(t, v) for i, x in ipairs(t or {}) do if x == v then return i end end return nil end

print("① 版本表、每一架的挂点和预设")
check(#AD.VER_BAD == 0, "VER 没写错" .. ((#AD.VER_BAD > 0) and ("：" .. table.concat(AD.VER_BAD, " | ")) or ""))
local nAir, bad = 0, {}
local verOf = {}
for _, nat in ipairs(TT.NATIONS) do
  for _, br in ipairs({ "air", "heli" }) do
    for _, it in ipairs(TT.list[nat][br]) do
      local d = AD.get(it.play, it.key)
      local base = AD.get(it.play)
      verOf[it.key] = d
      nAir = nAir + 1
      if not d then table.insert(bad, it.key .. " 没有型号")
      else
        if #(d.st or {}) ~= #(base.st or {}) then table.insert(bad, it.key .. " 挂点个数和型号不一样") end
        for i, s in ipairs(d.st or {}) do
          if s.i ~= i or s.pos ~= base.st[i].pos or s.name ~= base.st[i].name then table.insert(bad, it.key .. " 挂点 " .. i .. " 位置 / 名字变了") end
          if s.n ~= base.st[i].n then table.insert(bad, it.key .. " 挂点 " .. s.name .. " 的枚数表不是型号那一张") end
          for _, w in ipairs(s.opts or {}) do
            local W = AD.W[w]
            if not W then table.insert(bad, it.key .. " " .. s.name .. " 没有 " .. w)
            else
              if not (Lang.zh["aw." .. w] and Lang.zh["aws." .. w]) then table.insert(bad, "aw / aws." .. w .. " 没名字") end
              if not (SP.w and SP.w[w] and SP.pics[SP.w[w]]) then table.insert(bad, w .. " 没有写实小图") end
            end
          end
        end
        for _, p in ipairs(d.presets or {}) do
          if not Lang.zh["preset." .. p.key] then table.insert(bad, "preset." .. p.key .. " 没名字") end
          local l = AD.presetLoad(d, p.key)
          for i, s in ipairs(d.st or {}) do
            local want = p.map[s.name] or false
            if l[i] ~= want then table.insert(bad, it.key .. " 预设 " .. p.key .. " " .. s.name .. " 挂不上 " .. tostring(want)) end
          end
        end
        if #(d.presets or {}) == 0 then table.insert(bad, it.key .. " 没有预设") end
      end
    end
  end
end
check(#bad == 0 and nAir >= 40, "科技树 " .. nAir .. " 架飞机 / 直升机：挂点、弹、名字、小图、预设都对" .. ((#bad > 0) and ("：" .. table.concat(bad, " | ", 1, math.min(#bad, 14))) or ""))

print("② 超时代的、不是这一版的弹没了；该有的有")
local function all(key)
  local d = verOf[key]
  local out = {}
  for _, s in ipairs((d and d.st) or {}) do for _, w in ipairs(s.opts) do out[w] = true end end
  return out
end
local function none(key, list)
  local a = all(key)
  local hit = {}
  for _, w in ipairs(list) do if a[w] then hit[#hit + 1] = w end end
  return #hit == 0, table.concat(hit, ",")
end
local function has(key, list)
  local a = all(key)
  local miss = {}
  for _, w in ipairs(list) do if not a[w] then miss[#miss + 1] = w end end
  return #miss == 0, table.concat(miss, ",")
end
local RULES = {
  -- { 键, 不该有, 该有, 说明 }
  { "us_f16a", { "aim120", "aim9x", "aim9m", "aim7m", "agm88", "gbu12", "gbu31", "gbu38", "gbu39", "hydra" }, { "aim9l", "agm65", "ffar", "mk82", "mk84", "tk370" }, "F-16A：只有 AIM-9L、小牛、FFAR、铁炸弹" },
  { "us_f16c", { "aim9x" }, { "aim9m", "aim120", "aim7m", "agm88", "gbu31", "gbu39" }, "F-16C（战雷 F-16CM）：没有 AIM-9X" },
  { "jp_f2a", { "aim120", "aim9x", "agm88" }, { "aim9l", "aim7m", "gbu31" }, "F-2A：AIM-9L / M、AIM-7M（AAM-3 / 4 表里没有）" },
  { "us_f14a", { "aim120", "aim9x", "gbu12", "aim7m" }, { "aim54", "aim7f", "aim9l", "mk84" }, "F-14A：AIM-54A、AIM-7F、AIM-9L" },
  { "us_f15a", { "aim120", "aim9x", "gbu31", "gbu12" }, { "aim7m", "aim9l", "mk84" }, "F-15A：没有 AIM-120" },
  { "us_f15c", { "aim9x", "gbu12" }, { "aim120", "aim7m", "aim9m", "gbu31" }, "F-15C：没有 AIM-9X" },
  { "us_f15e", { "aim9x", "aim9l" }, { "aim120", "gbu12", "gbu31", "agm65", "gbu39" }, "F-15E" },
  { "jp_f15j", { "aim120", "aim9x" }, { "aim7m", "aim9m" }, "F-15J：没有 AIM-120" },
  { "jp_f15jm", { "aim9x" }, { "aim120", "aim7m" }, "F-15J（M）：有 AIM-120" },
  { "us_a10a", { "aim9x", "aim9m", "gbu12", "gbu31", "gbu38", "gbu39", "tk370" }, { "aim9l", "agm65", "mk84" }, "A-10A：没有制导炸弹" },
  { "us_a10c", { "aim9x", "gbu32" }, { "aim9m", "gbu12", "gbu31", "gbu38", "gbu39", "agm65" }, "A-10C：没有 AIM-9X、GBU-32" },
  { "us_f35a", { "agm88", "gbu38", "tk370" }, { "aim120", "aim9x", "gbu31", "gbu39" }, "F-35A（Block 3F）：没有哈姆、副油箱" },
  { "us_f22a", { "gbu31", "aim9x" }, { "aim120", "aim9m", "gbu32", "gbu39" }, "F-22A：GBU-31 装不进、AIM-9X 是后来的" },
  { "cn_j10a", { "pl15", "pl10", "kd88", "yj91", "b250" }, { "pl8", "pl5", "pl12", "ls6", "b2503" }, "歼-10A：霹雳-8B / 5B / 12" },
  { "cn_j10c", { "pl15", "pl10", "b250" }, { "pl8", "pl12", "kd88", "yj91" }, "歼-10C（战雷）：霹雳-8B / 12，没有霹雳-10 / 15" },
  { "cn_j11", { "pl8", "pl12", "pl15", "pl10", "b250", "b2503" }, { "r73", "r27r", "r27er", "fab500" }, "歼-11：俄式弹" },
  { "cn_j11b", { "pl15", "pl10", "kd88", "b250", "r73" }, { "pl8", "pl12", "yj91" }, "歼-11B（战雷）" },
  { "cn_j16", { "pl15", "pl10", "tk800", "b250" }, { "pl8", "pl12", "kd88", "yj83k", "yj91" }, "歼-16（战雷）：没有霹雳-10 / 15、副油箱" },
  { "cn_j15t", { "pl15", "pl10", "tk800", "lt2", "b250" }, { "pl8", "pl12", "kd88", "yj83k" }, "歼-15T（战雷）" },
  { "cn_j8ii", { "pl10", "pl12", "pl15", "b250" }, { "pl5", "aspide", "fl90", "b2503" }, "歼-8II（战雷的歼-8B）：霹雳-5B、阿斯派德" },
  { "cn_j6", { "fl90" }, { "pl2", "b250", "tk800" }, "歼-6：没有 90 毫米火箭" },
  { "ru_mig29", { "r73", "b250" }, { "r60", "r27r", "r27er", "fab500", "s8" }, "米格-29（9.12）：战雷里没有 R-73" },
  { "de_mig29g", { "r60", "b250" }, { "r73", "r27er" }, "米格-29G：R-73E" },
  { "ru_su27", { "r77", "kh29", "b250" }, { "r73", "r27er", "fab500" }, "苏-27：没有 R-77" },
  { "ru_su27sm", { "b250" }, { "r77", "kh29", "r27er" }, "苏-27SM：R-77、Kh-29" },
  { "ru_su30sm", { "pl8", "pl12", "kd88", "b2503", "b250" }, { "r73", "r77", "r27er", "kh29", "fab500" }, "苏-30SM：俄式弹（借歼-16 的模型）" },
  { "ru_su35s", { "r74", "b250" }, { "r73", "r77", "fab500" }, "苏-35S：R-74M2 是后来的、不挂 250-2" },
  { "ru_t50", { "k77m", "r74" }, { "r77", "r73" }, "T-50 原型机：R-77 / R-73" },
  { "ru_su25", { "b250" }, { "r60", "kh29", "fab500", "s8" }, "苏-25：FAB-500（不挂 250-2）" },
  { "ru_mi24", { "ataka" }, { "shturm", "r60", "s8" }, "米-24V：突击（没有攻击）、R-60" },
  { "ru_mi28", {}, { "ataka", "igla", "s8" }, "米-28N" },
  { "us_ah1w", { "aim9x", "aim92", "hydra" }, { "aim9l", "agm114", "tow", "ffar" }, "AH-1W：AIM-9L、FFAR" },
  { "jp_ah1s", { "hydra", "agm114" }, { "tow", "ffar" }, "AH-1S：陶式、FFAR" },
  { "de_tiger", { "hydra" }, { "hot3", "aim92", "ffar" }, "虎式：HOT 3、毒刺、FFAR" },
  { "us_uh1n", { "hydra" }, { "ffar" }, "UH-1N（1971）：FFAR" },
  { "jp_uh60ja", { "hydra", "agm114" }, { "tk230" }, "UH-60JA：陆自的不挂武器、只挂油箱" },
  { "cn_z9w", {}, { "hj8", "ty90", "fl90" }, "直-9W：红箭-8、天燕-90" },
  { "cn_z10", { "fl90" }, { "akd10", "ty90" }, "直-10：战雷里不挂 90-1 火箭" },
}
for _, r in ipairs(RULES) do
  local ok1, h = none(r[1], r[2])
  local ok2, m = has(r[1], r[3])
  check(verOf[r[1]] ~= nil and ok1 and ok2, r[4] .. ((h ~= "") and ("；还有 " .. h) or "") .. ((m ~= "") and ("；没有 " .. m) or ""))
end
do   -- 多联挂架：F-15E 借机身挂点当保形挂点（Mk 82 三联）、A-10C 小牛三联、米-28N 针每边 4 枚、歼-10C 机腹霹雳-12 双联
  local f15e = verOf.us_f15e
  local fusF = nil
  for _, s in ipairs(f15e.st) do if s.name == "fusF" then fusF = s end end
  local a10 = verOf.us_a10c
  local mid = nil
  for _, s in ipairs(a10.st) do if s.name == "mid" then mid = s end end
  local j10 = verOf.cn_j10c
  local ctr = nil
  for _, s in ipairs(j10.st) do if s.name == "ctr" then ctr = s end end
  check(fusF and AD.count(fusF, "mk82") == 3 and AD.count(fusF, "aim120") == 1 and mid and AD.count(mid, "agm65") == 3 and ctr and AD.count(ctr, "pl12") == 2,
    "多联挂架：F-15E 保形挂点 Mk 82 ×3、AIM-120 ×1；A-10C 小牛 ×3；歼-10C 机腹霹雳-12 ×2")
end

print("③ 服务器出生按所有版本放行、存挂载按这一版严格查")
local okAny, badAny = true, {}
for key, d in pairs(verOf) do
  local it = TT.byKey[key]
  local base = AD.get(it.play)
  for _, p in ipairs(d.presets or {}) do
    local l = AD.presetLoad(d, p.key)
    local c = AD.cleanLoad(base, l)
    for i = 1, #(d.st or {}) do
      if (c[i] or false) ~= (l[i] or false) then okAny = false badAny[#badAny + 1] = key .. "/" .. p.key end
    end
  end
end
check(okAny, "每一版每一套预设，出生时（型号的并集）都放行" .. ((#badAny > 0) and ("：" .. table.concat(badAny, " ", 1, math.min(#badAny, 8))) or ""))
do
  local f16a, f16c = verOf.us_f16a, verOf.us_f16c
  local cl = AD.presetLoad(f16c, "aa")   -- F-16C 的空战方案（AIM-120）拿到 F-16A 上
  local c = AD.cleanLoad(f16a, cl)
  local left, onlyTank = {}, true
  for i = 1, #cl do
    if c[i] then
      left[#left + 1] = c[i]
      if c[i] ~= "tk370" then onlyTank = false end
    end
  end
  local tipAny = AD.get("f16").stAny and AD.get("f16").stAny[1]
  check(#left == 2 and onlyTank and tipAny and tfind(tipAny, "aim120") and tfind(tipAny, "aim9l"),
    "F-16C 的空战方案拿到 F-16A：AIM-120 / AIM-9M 都清掉、只剩副油箱（" .. table.concat(left, ",") .. "）；型号的并集里两种都有")
  check(AD.get("f16", "us_f16c") ~= AD.get("f16") and AD.get("f16", "us_f16c").stAny == nil and AD.get("f16", "us_f16c").presets == AD.get("f16").presets,
    "型号本身那一版（F-16C）带键取：一份不带并集的副本（存挂载时严格查）、预设同型号")
  check(AD.get("j20", "cn_j20") == AD.get("j20"), "只有一版的型号（歼-20）带键取就是型号本身")
end

print("④ 写实小图")
local function b64(s)
  local A = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
  local map = {}
  for i = 1, #A do map[A:sub(i, i)] = i - 1 end
  local out, bits, n = {}, 0, 0
  for ch in s:gmatch("[%w%+/]") do
    bits = bits * 64 + map[ch]
    n = n + 6
    if n >= 8 then
      n = n - 8
      local v = math.floor(bits / 2 ^ n) % 256
      out[#out + 1] = string.char(v)
      bits = bits % (2 ^ n)
    end
  end
  return table.concat(out)
end
local S = SP.size
local nPic, badPic = 0, {}
for name, t in pairs(SP.pics) do
  nPic = nPic + 1
  local raw = b64(t.d)
  local pal = b64(t.p)
  local o, i, maxIdx = 0, 1, 0
  while i <= #raw do
    local b = raw:byte(i)
    if b == 0 then o = o + raw:byte(i + 1) i = i + 2
    elseif b == 255 then o = o + raw:byte(i + 1) i = i + 2
    else o = o + 1 maxIdx = math.max(maxIdx, b) i = i + 1 end
  end
  if o ~= S * S then badPic[#badPic + 1] = name .. " " .. o .. " 像素" end
  if maxIdx * 4 > #pal then badPic[#badPic + 1] = name .. " 色号超出调色板" end
  local at = SP.atlas[name]
  if not at or at[1] < 0 or at[2] < 0 or at[1] + S > 1024 or at[2] + S > 512 then badPic[#badPic + 1] = name .. " 图集位置不对" end
end
local nW, missW = 0, {}
for wid, w in pairs(AD.W) do
  if w.kind == "aam" or w.kind == "agm" or w.kind == "bomb" or w.kind == "rkt" or w.kind == "tank" then
    nW = nW + 1
    if not (SP.w[wid] and SP.pics[SP.w[wid]]) then missW[#missW + 1] = wid end
  end
end
check(#badPic == 0 and nPic >= 40, "每张图解出来 " .. S .. " × " .. S .. "、图集位置在 1024 × 512 里（" .. nPic .. " 张）" .. ((#badPic > 0) and ("：" .. table.concat(badPic, " | ")) or ""))
check(#missW == 0, "挂在飞机上的每一种弹都有图（" .. nW .. " 种）" .. ((#missW > 0) and ("：还缺 " .. table.concat(missW, ",")) or ""))
check(#R.errors == 0, "没有报错：" .. table.concat(R.errors, " | ", 1, math.min(#R.errors, 3)))
T.summary()

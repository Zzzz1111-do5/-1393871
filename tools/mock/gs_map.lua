-- 大战略（模拟器）：地图生成查一遍——python3 tools/mock/run.py tools/mock/gs_map.lua [seed=7] [dump=文件.json]
--   省份数、每格都有主、省连成一片、相邻是双向的、地区 / 国家连成一片、每国有首都、胜利点、资源；dump= 时写出格子给 tools/mock/gs_map_png.py 画图
local T = dofile(MOCK_DIR .. "/common.lua")
pcall(function() io.stdout:setvbuf("line") end)
local R = T.R
local check = T.check
T.boot()
local RS = R.game:GetService("ReplicatedStorage")
local GM = R.require(RS:FindFirstChild("GsMap"))
local seeds = {}
local one = TEST_ARGS:match("seed=(%d+)")
if one then seeds = { tonumber(one) } else seeds = { 7, 1234, 42 } end
local dumpPath = TEST_ARGS:match("dump=(%S+)")

for _, seed in ipairs(seeds) do
  local t0 = os.clock()
  local m = GM.new(seed)
  local dt = os.clock() - t0
  local W, H = m.W, m.H
  local nLand = 0
  for k = 1, W * H do if m.land[k] then nLand = nLand + 1 end end
  print(string.format("种子 %d：%.2f 秒（模拟器）· 陆地 %d 格（%.0f%%）· 省 %d · 地区 %d · 国家 %d", seed, dt, nLand, nLand / (W * H) * 100, #m.P, #m.S, #m.NS))
  check(#m.P >= 200 and #m.P <= 420, "省份数合适（" .. #m.P .. "）")
  check(#m.S >= 45 and #m.S <= 110, "地区数合适（" .. #m.S .. "）")
  check(#m.NS == 12, "十二个国家")
  -- 每块陆地都有省
  local orphan = 0
  for k = 1, W * H do if m.land[k] and not m.prov[k] then orphan = orphan + 1 end end
  check(orphan == 0, "每格陆地都分到了省（没分到 " .. orphan .. "）")
  -- 省连成一片
  local broken = 0
  for _, pr in ipairs(m.P) do
    local set = {}
    for _, k in ipairs(pr.cells) do set[k] = true end
    local seen, stack, n = { [pr.cells[1]] = true }, { pr.cells[1] }, 0
    while #stack > 0 do
      local c = table.remove(stack)
      n = n + 1
      local i, j = m.ij(c)
      for _, d in ipairs({ { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 }, { 1, 1 }, { -1, 1 }, { 1, -1 }, { -1, -1 } }) do
        local nk = m.idx(i + d[1], j + d[2])
        if set[nk] and not seen[nk] then seen[nk] = true stack[#stack + 1] = nk end
      end
    end
    if n ~= #pr.cells then broken = broken + 1 end
  end
  check(broken == 0, "每个省连成一片（断开的 " .. broken .. "）")
  -- 相邻是双向的
  local asym = 0
  for _, pr in ipairs(m.P) do
    for _, q in ipairs(pr.nbl) do
      if not m.P[q].nb[pr.id] then asym = asym + 1 end
    end
  end
  check(asym == 0, "相邻关系是双向的")
  -- 地区、国家连成一片（省的相邻图上）
  local function connected(provs)
    local set = {}
    for _, p in ipairs(provs) do set[p] = true end
    local seen, stack, n = { [provs[1]] = true }, { provs[1] }, 0
    while #stack > 0 do
      local c = table.remove(stack)
      n = n + 1
      for _, q in ipairs(m.P[c].nbl) do
        if set[q] and not seen[q] then seen[q] = true stack[#stack + 1] = q end
      end
    end
    return n == #provs
  end
  local badS = 0
  for _, st in ipairs(m.S) do if not connected(st.provs) then badS = badS + 1 end end
  check(badS == 0, "每个地区连成一片（断开的 " .. badS .. "）")
  local badN, sizes = 0, {}
  for _, ns in ipairs(m.NS) do
    local provs = {}
    for _, s in ipairs(ns.states) do for _, p in ipairs(m.S[s].provs) do provs[#provs + 1] = p end end
    if not connected(provs) then badN = badN + 1 end
    sizes[#sizes + 1] = #ns.states .. "/" .. #provs
  end
  check(badN == 0, "每个国家连成一片（断开的 " .. badN .. "）")
  print("  各国地区 / 省：" .. table.concat(sizes, " "))
  -- 首都、胜利点、资源、工厂
  local caps, vp, res, civ, mil = 0, 0, { oil = 0, steel = 0, alu = 0, rare = 0 }, 0, 0
  for _, pr in ipairs(m.P) do
    if pr.capital then caps = caps + 1 end
    vp = vp + (pr.vp or 0)
  end
  for _, st in ipairs(m.S) do
    for k, v in pairs(st.res) do res[k] = res[k] + v end
    civ = civ + st.civ
    mil = mil + st.mil
    check(st.civ + st.mil <= st.slots, st.name .. " 工厂没超过建筑位")
  end
  check(caps == 12, "每国一个首都（" .. caps .. "）")
  print(string.format("  胜利点 %d · 资源 石油 %d 钢 %d 铝 %d 稀土 %d · 民用工厂 %d 军用工厂 %d", vp, res.oil, res.steel, res.alu, res.rare, civ, mil))
  check(res.oil > 0 and res.steel > 0 and res.alu > 0 and res.rare > 0, "四种资源都有")
  -- 地形
  local tc = {}
  for _, pr in ipairs(m.P) do tc[pr.terrain] = (tc[pr.terrain] or 0) + 1 end
  local tl = {}
  for k, v in pairs(tc) do tl[#tl + 1] = k .. " " .. v end
  table.sort(tl)
  print("  省的地形：" .. table.concat(tl, " · "))
  -- 河：都在陆地上、顺着往下游走到得了海（或者汇进别的河再到海）、没有转圈
  local nRiver, nCell, badR = #m.rivers, 0, 0
  for _, rv in ipairs(m.rivers) do
    for _, k in ipairs(rv.cells) do
      nCell = nCell + 1
      if not m.land[k] then badR = badR + 1 end
    end
    local k, guard, sea = rv.cells[1], 0, false
    while guard < 5000 do
      guard = guard + 1
      if not m.land[k] then sea = true break end
      local nx = m.riverNext[k]
      if not nx or nx == 0 then break end
      k = nx
    end
    if not sea then badR = badR + 1 end
  end
  local nCross = 0
  for p, t in pairs(m.riverCross) do for q in pairs(t) do nCross = nCross + 1 end end
  print(string.format("  河 %d 条、%d 格；过河的相邻省 %d 对", nRiver, nCell, nCross))
  check(nRiver >= 5 and badR == 0 and nCross > 0, "河：五条以上、都在陆地上、最后都流进海")
  -- 铁路：所有地区首府连成一张网
  local adj = {}
  for _, e in ipairs(m.rails) do
    adj[e[1]] = adj[e[1]] or {}
    adj[e[2]] = adj[e[2]] or {}
    table.insert(adj[e[1]], e[2])
    table.insert(adj[e[2]], e[1])
  end
  local start = m.S[1].capProv
  local seen, q = { [start] = true }, { start }
  local qi = 1
  while qi <= #q do
    local c = q[qi]
    qi = qi + 1
    for _, o in ipairs(adj[c] or {}) do
      if not seen[o] then seen[o] = true q[#q + 1] = o end
    end
  end
  local reach = 0
  for _, st in ipairs(m.S) do if seen[st.capProv] then reach = reach + 1 end end
  print(string.format("  铁路 %d 段，连着 %d / %d 个地区首府", #m.rails, reach, #m.S))
  check(reach == #m.S, "铁路把所有地区首府连起来了")
  -- 名字（第七十包）：每国一种语言、国名 / 地区名 / 城市名不重复、城市不再一律「××城」；换语言（玩家国东方式）两边算的一样
  local seenN, dupN, chengN, cultures = {}, 0, 0, {}
  for _, ns in ipairs(m.NS) do
    cultures[ns.culture] = (cultures[ns.culture] or 0) + 1
    if seenN[ns.name] then dupN = dupN + 1 end
    seenN[ns.name] = true
  end
  for _, st in ipairs(m.S) do
    local cn = m.P[st.capProv].cityName
    if seenN[st.name] or seenN[cn] then dupN = dupN + 1 end
    seenN[st.name], seenN[cn] = true, true
    if cn:sub(-3) == "城" then chengN = chengN + 1 end
  end
  local nCul = 0
  for _ in pairs(cultures) do nCul = nCul + 1 end
  check(dupN == 0, "国名、地区名、城市名都不重复（重了 " .. dupN .. "）")
  check(nCul >= 6, "国家之间语言不一样（" .. nCul .. " 种）")
  check(chengN <= 2, "城市不再一律叫「××城」（" .. chengN .. " 个）")
  if seed == seeds[1] then
    for i = 1, math.min(4, #m.NS) do
      local ns = m.NS[i]
      local st = m.S[ns.states[1]]
      local st2 = m.S[ns.states[2] or ns.states[1]]
      print(string.format("  %s（%s）：%s · %s；%s · %s", ns.name, ns.culture, st.name, m.P[st.capProv].cityName, st2.name, m.P[st2.capProv].cityName))
    end
  end
  local mA, mB = GM.new(seed), GM.new(seed)
  local okA = mA.setCulture(3, (mA.NS[3].culture == "east") and "ger" or "east")
  mB.setCulture(3, (mB.NS[3].culture == "east") and "ger" or "east")
  local sameN = okA and mA.NS[3].name == mB.NS[3].name
  for _, sid in ipairs(mA.NS[3].states) do
    if mA.S[sid].name ~= mB.S[sid].name or mA.P[mA.S[sid].capProv].cityName ~= mB.P[mB.S[sid].capProv].cityName then sameN = false end
  end
  check(sameN and mA.S[mA.NS[3].states[1]].name ~= m.S[m.NS[3].states[1]].name, "换一个国家的语言：地名跟着换、两边算的一样（" ..
    mA.S[mA.NS[3].states[1]].name .. " · " .. mA.P[mA.S[mA.NS[3].states[1]].capProv].cityName .. "）")
  -- 同一个种子算两遍一样
  local m2 = GM.new(seed)
  local same = #m2.P == #m.P and #m2.S == #m.S
  for k = 1, W * H, 97 do if m2.prov[k] ~= m.prov[k] then same = false break end end
  for _, st in ipairs(m.S) do if m2.S[st.id].name ~= st.name then same = false end end
  check(same, "同一个种子算两遍一模一样")
  if dumpPath and seed == seeds[1] then
    local f = assert(io.open(dumpPath, "w"))
    local rows = {}
    for j = 0, H - 1 do
      local row = {}
      for i = 0, W - 1 do
        local k = m.idx(i, j)
        local p = m.prov[k]
        local nat = p and m.S[m.P[p].state].nation or 0
        local st = p and m.P[p].state or 0
        row[#row + 1] = string.format("[%d,%d,%d,%.1f,%q]", p or 0, st, nat, m.h[k], m.cls[k])
      end
      rows[#rows + 1] = "[" .. table.concat(row, ",") .. "]"
    end
    local caps2 = {}
    for _, pr in ipairs(m.P) do
      if pr.vp and pr.vp >= 5 then caps2[#caps2 + 1] = string.format("[%d,%d,%d]", pr.ci, pr.cj, pr.vp) end
    end
    f:write('{"W":' .. W .. ',"H":' .. H .. ',"cells":[' .. table.concat(rows, ",") .. '],"cities":[' .. table.concat(caps2, ",") .. ']}')
    f:close()
    print("  写到 " .. dumpPath)
  end
end
T.summary()

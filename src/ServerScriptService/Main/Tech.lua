--!optimize 2
-- 全面大战场（服务器）——科技树：研究、购买、出击阵容、出击（用户 11-25：「从1960到现代的战机和坦克 科技树」「再去做一个中 德 美 日 俄系」
--   「不要让玩家拿枪之类的了 就跟战雷完全一样 不要让玩家作为个体活动」）
--   存档 P.data.tree：res 研究完的、own 买下的、rp[key] 攒着的研究点、cur[系:树] 正在研究的、lineup[系] 出击阵容（最多 5 辆）、nat 现在用哪个系、
--     free[系] 没处放的研究点（研究完多出来的、没选研究目标时挣的）；P.data.codes[码的编号] 兑换过的码（不写给客户端）
--   白送的只有每系每棵树一辆起步车（TechTree TT.starter，用户 11-26「每个系从只给一辆最基础的坦克开始」），别的研究完再拿金币买
--   整备（用户 11-27「整个给载具配置武器的系统 做的很粗糙」）：load[键] 飞机 / 直升机的挂载 { p 照哪套预设改的, l 每个挂点挂什么, f 内油几成 }
--     （出击、试驾都按它挂；没存过的按第一套预设、满内油）、ammo[键] 地面车配弹 { 弹种 = 几发 }、skin[键] 涂装 { c 涂装, n 战术号码, e 国徽 }
--     ——ammo / skin 这一步只存着、读档时校验（整备的弹药、涂装页以后用）
--   给客户端：玩家属性 Tree（JSON，变了才写）；动作（客户端 Act）：treeResearch / treeBuy / treeLineup / treeNat / treeLoad / deployVeh
--   挣研究点：一局结束按得分（G.treeAward，Round.lua 结算时调）；出车时记下这一局用过哪棵树，研究点分给用过的树正在研究的那辆
--   出击（deployVeh）：从出击阵容里挑一辆，人直接坐进车里 / 飞机里出现在自己基地（不步行：Config.Wt.noInfantry）；车没了回出击界面
local RS = game:GetService("ReplicatedStorage")
local Http = game:GetService("HttpService")

local Tech = {}

function Tech.init(G)
  local Config = G.Config
  local now = os.clock
  local TT = require(RS:WaitForChild("TechTree"))
  local VD = require(RS:WaitForChild("VehDefs"))
  local AD = require(RS:WaitForChild("AirDefs"))
  local WM = require(RS:WaitForChild("WtMods"))   -- 每辆车的改装（研究点逐项研究，效果真的生效）
  local BALt = require(RS:WaitForChild("Ballistics"))
  local WC = require(RS:WaitForChild("WtCrew"))   -- 乘员（阵容每个位置一组，攒经验、点技能）
  local BAL = require(RS:WaitForChild("Ballistics"))   -- 弹种（存档里的配弹只认认得的弹）
  local SKS = require(RS:WaitForChild("WtSkins"))      -- 涂装（存档里的涂装只认认得的）
  local W = Config.Wt or {}
  local LINEUP = W.lineup or 5
  -- 用户 11-25「5 个槽位限制只能带两个飞行单位」「最多两个飞行单位」：阵容里飞机 + 直升机加起来最多 AIR_MAX 个
  local AIR_MAX = W.lineupAir or 2
  local function isAir(k) local it = TT.byKey[k] return it ~= nil and (it.branch == "air" or it.branch == "heli") end
  local function airIn(L) local n = 0 for _, k in ipairs(L) do if isAir(k) then n += 1 end end return n end
  G.treeAirMax = AIR_MAX

  local function save(P) if G.saveData then task.spawn(G.saveData, P) end end
  -- mods[车] = { done = { 改装 = true }, cur = 正在研究的改装, rp = 攒在它上面的研究点 }
  --   crew[系]["位置"] = { xp = 乘员经验, sk = { 技能 = 级 } }（位置写成字符串：JSON 不认有空洞的数组）
  --   load[车] = { p = 预设, l = { 每个挂点的武器或 false }, f = 内油 }、ammo[车] = { 弹种 = 几发 }、skin[车] = { c, n, e }（见文件头「整备」）
  --   sets[车] = { ["1"～"3"] = { l, f } }：整备挂载页的三个「我的方案」（键写成字符串：JSON 不认有空洞的数组）
  --   fav[车] = { [预设键 或 "c1"～"c3"] = true }：挂载表里加了收藏标记的方案（12-01，战雷挂载窗口的「添加收藏标记」；出击页的挂载方案收藏的排前面）
  --   ww：12-16 起的档（科技树前面有二战两级）——新建的档一开始就记上，读档时没有它又研究过 / 买过东西的才当老档补起步车（见 econFromSave）
  local function blank() return { res = {}, own = {}, rp = {}, cur = {}, lineup = {}, nat = "cn", free = {}, mods = {}, crew = {}, load = {}, ammo = {}, skin = {}, sets = {}, fav = {}, ww = true } end
  local function T(P)
    local d = P.data
    if not d then return nil end
    d.tree = d.tree or blank()
    return d.tree
  end
  G.treeOf = T
  -- 第一次玩（阵容空着）：白送的起步车放进阵容（每棵树一辆：坦克、飞机、直升机；TechTree TT.starter）；
  --   留一个空位：第一辆买下的车自动放进去（不然直升机树也白送一架以后阵容一开始就满了）。按树、按树里的顺序排（坦克在前）
  local function defaultLineup(t, nat)
    local pick, n, cap, na = {}, 0, LINEUP - 1, 0
    for pass = 1, 2 do
      for bi, br in ipairs(TT.BRANCHES) do
        for i, it in ipairs(TT.list[nat][br]) do
          local air = br == "air" or br == "heli"
          if it.free and not pick[it.key] and n < cap and not (air and na >= AIR_MAX) then
            if air then na += 1 end
            pick[it.key], n = bi * 1000 + i, n + 1
            if pass == 1 then break end
          end
        end
      end
    end
    local out = {}
    for k in pairs(pick) do table.insert(out, k) end
    table.sort(out, function(a, b) return pick[a] < pick[b] end)
    t.lineup[nat] = out
    return out
  end
  local function publish(P)
    local t = T(P)
    if not t or not P.pl then return end
    local ok, s = pcall(function() return Http:JSONEncode(t) end)
    if ok then P.pl:SetAttribute("Tree", s) end
  end
  G.treePublish = publish

  ---------------------------------------------------------------- 整备存档（挂载、配弹、涂装）：客户端发来的、读档读到的都过一遍这里
  -- 挂载：只收科技树里的飞机 / 直升机、有挂点的；每个挂点只能挂它能挂的（AD.cleanLoad，不对的清成空），内油 0.25～1（AD.cleanFuel）；
  --   p 是照哪套预设改的（认得的预设才记；改过几个挂点照样记着，界面写「（已改）」）。没给 l 只给了 p：按那套预设展开
  local function cleanTreeLoad(it, v)
    local d = it and (it.branch == "air" or it.branch == "heli") and AD.get(it.play, it.key)   -- 12-01：按科技树的版本查（F-16A 挂不了 AIM-120）
    if not d or not d.st or #d.st == 0 or type(v) ~= "table" then return nil end
    local p = nil
    if type(v.p) == "string" then
      for _, x in ipairs(d.presets or {}) do if x.key == v.p then p = v.p end end
    end
    local l = (type(v.l) == "table") and AD.cleanLoad(d, v.l) or AD.presetLoad(d, p)
    -- 12-01 挂载照战雷以后，旧存档里这一版挂不了的弹（F-16A 的 AIM-120、歼-16 的霹雳-15……）清掉了：照它记的那套预设把那个挂点补上
    --   （原来就空着的挂点不动；没记预设的就空着）
    if type(v.l) == "table" and p then
      local pl = AD.presetLoad(d, p)
      for i in ipairs(l) do
        if l[i] == false and type(v.l[i]) == "string" then l[i] = pl[i] end
      end
    end
    return { p = p, l = l, f = AD.cleanFuel(v.f) }
  end
  -- 配弹：认得的弹种、0～200 发、最多 8 种（同 Wt.lua wtAmmoSet）
  local function cleanTreeAmmo(it, v)
    if not it or it.branch ~= "ground" or type(v) ~= "table" then return nil end
    local c, n = {}, 0
    for k, x in pairs(v) do
      if type(k) == "string" and BAL.AMMO[k] and type(x) == "number" and n < 8 then
        c[k] = math.clamp(math.floor(x), 0, 200)
        n += 1
      end
    end
    return (n > 0) and c or nil
  end
  -- 涂装：认得的涂装（标准涂装不记）、战术号码 0～999、贴不贴国徽（同 WtMatch.lua wtSkinSet）
  local function cleanTreeSkin(it, v)
    if not it or type(v) ~= "table" then return nil end
    local c = (type(v.c) == "string" and SKS.CAMO[v.c] and v.c ~= "std") and v.c or nil
    local n = tonumber(v.n)
    if n then n = math.clamp(math.floor(n), 0, 999) end
    return { c = c, n = n, e = v.e == true }
  end
  -- 我的方案（整备挂载页左栏的三个）：每个照挂载那样清（AD.cleanLoad / cleanFuel），只认 "1"～"3"；一个都没有返回 nil
  local function cleanTreeSets(it, v)
    if type(v) ~= "table" then return nil end
    local out, n = {}, 0
    for i = 1, 3 do
      local x = v[tostring(i)] or v[i]
      local o = (type(x) == "table") and cleanTreeLoad(it, { l = x.l, f = x.f }) or nil
      if o and type(x.l) == "table" then
        out[tostring(i)] = { l = o.l, f = o.f }
        n += 1
      end
    end
    return (n > 0) and out or nil
  end
  -- 收藏标记（12-01，挂载表的「添加收藏标记」）：只认这一架（科技树那一版）的预设键、"c1"～"c3"（三个「我的方案」），最多 FAV_MAX 个；一个都没有返回 nil
  local FAV_MAX = 12
  local function favKeyOk(it, k)
    if type(k) ~= "string" then return false end
    if k == "c1" or k == "c2" or k == "c3" then return true end
    local d = it and (it.branch == "air" or it.branch == "heli") and AD.get(it.play, it.key)
    for _, p in ipairs((d and d.presets) or {}) do if p.key == k then return true end end
    return false
  end
  local function cleanTreeFav(it, v)
    if type(v) ~= "table" then return nil end
    local out, n = {}, 0
    for k, on in pairs(v) do
      if on == true and n < FAV_MAX and favKeyOk(it, k) then
        out[k] = true
        n += 1
      end
    end
    return (n > 0) and out or nil
  end
  -- 这一辆存的挂载（出击、试驾用）：挂载表、内油；没存过（或者不是飞机）返回 nil（Air.lua 按第一套预设、满内油）
  local function treeLoadOf(P, key)
    local t = T(P)
    local it = type(key) == "string" and TT.byKey[key] or nil
    local v = t and t.load and it and t.load[key]
    local o = v and cleanTreeLoad(it, v)
    if not o then return nil, nil end
    return o.l, o.f
  end
  G.treeLoadOf = treeLoadOf
  -- 存挂载（整备的挂载页 / 挂载编辑器 Hangar.lua 的「保存」）：key 科技树的键，load 每个挂点的武器（false 是空），preset 照哪套预设改的，fuel 内油几成；
  --   quiet：整备的挂载页改一下存一下（即时存），不弹「挂载已保存」。没买的也能存（科技树里随便哪一架都能试驾）；不是飞机、没有挂点的不理
  G.ACT.treeLoad = function(P, key, load, preset, fuel, quiet)
    local t = T(P)
    local it = type(key) == "string" and TT.byKey[key] or nil
    if not t or not it then return end
    local o = cleanTreeLoad(it, { l = load, p = preset, f = fuel })
    if not o then return end
    t.load = t.load or {}
    t.load[key] = o
    if P.pl and quiet ~= true then G.msg(P.pl, "info", "tree.loadSaved", { k = "tree." .. key }) end
    publish(P)
    save(P)
  end
  -- 我的方案：slot 1～3；load 是 false 清掉这一格
  G.ACT.treeLoadSet = function(P, key, slot, load, fuel)
    local t = T(P)
    local it = type(key) == "string" and TT.byKey[key] or nil
    slot = tonumber(slot)
    if not t or not it or not slot or slot ~= math.floor(slot) or slot < 1 or slot > 3 then return end
    t.sets = t.sets or {}
    local cur = t.sets[key] or {}
    if load == false then
      cur[tostring(slot)] = nil
    else
      if type(load) ~= "table" then return end
      local o = cleanTreeLoad(it, { l = load, f = fuel })
      if not o then return end
      cur[tostring(slot)] = { l = o.l, f = o.f }
    end
    t.sets[key] = next(cur) and cur or nil
    publish(P)
    save(P)
  end
  -- 收藏标记：pk 预设键或 "c1"～"c3"，on 加 / 去
  G.ACT.treeLoadFav = function(P, key, pk, on)
    local t = T(P)
    local it = type(key) == "string" and TT.byKey[key] or nil
    if not t or not it or not favKeyOk(it, pk) then return end
    t.fav = t.fav or {}
    local cur = t.fav[key] or {}
    if on == true then
      local n = 0
      for _ in pairs(cur) do n += 1 end
      if n >= FAV_MAX and not cur[pk] then return end
      cur[pk] = true
    else
      cur[pk] = nil
    end
    t.fav[key] = next(cur) and cur or nil
    publish(P)
    save(P)
  end

  ---------------------------------------------------------------- 兑换码（用户 11-25「设置一个兑换码 在设置里」「兑换码 Zhengyongshuo 直接解锁所有载具」）
  --   码只放在服务器脚本里（客户端看不到）；存档里记的是编号 id（P.data.codes[id] = 兑换的时间，不进写给客户端的 Tree 属性）；
  --   all：科技树每一辆都记成研究完 + 买下——读档时也补一遍，以后加的新车兑过的人自动有（用户 11-26：兑换的结果要存进档）
  local CODES = { zhengyongshuo = { id = "all", all = true } }
  local CODE_BY_ID = {}
  for _, R in pairs(CODES) do CODE_BY_ID[R.id] = R end
  -- 「全部解锁」：返回这次新解锁了几辆
  local function unlockAll(t)
    local n = 0
    for key in pairs(TT.byKey) do
      if not (t.res[key] == true and t.own[key] == true) then n += 1 end
      t.res[key] = true
      t.own[key] = true
    end
    return n
  end
  local function unlockByCodes(t, codes)
    for id in pairs(codes or {}) do
      local R = CODE_BY_ID[id]
      if R and R.all then unlockAll(t) end
    end
  end

  -- 读档（用户 11-26「账号的载具解锁要能保留」）：研究完 / 买下的照收——科技树暂时删掉的车（认不得的 key）也原样留着，
  --   以后加回来还算；兑换过的码补一遍；阵容、乘员按下面「阵容」那段整理
  local ef = G.econFromSave
  G.econFromSave = function(P, d)
    if ef then ef(P, d) end
    local src = (type(d) == "table" and type(d.tree) == "table") and d.tree or {}
    local t = blank()
    t.nat = TT.NAT[src.nat] and src.nat or "cn"
    for _, f in ipairs({ "res", "own" }) do
      local n = 0
      for k, v in pairs(type(src[f]) == "table" and src[f] or {}) do
        if type(k) == "string" and #k <= 40 and v == true and n < 500 then
          t[f][k] = true
          n += 1
        end
      end
    end
    -- 12-16 科技树前面加了二战两级（用户「你把坦克从2战开始吧 每个系」）：白送的起步车换成了各系一级的二战坦克。
    --   白送的车档里不记（TT.owned 按 it.free 算）——老档里原来白送的那辆（TT.OLD_START：59 式、豹 1、M60、74 式、BMP-1）
    --   补记成研究完、买下，不然在阵容里的那辆车没了；新档（res / own / lineup 都空）不补。补过记 ww = true，只补一次
    if src.ww ~= true then
      local function any(x) return type(x) == "table" and next(x) ~= nil end
      if any(src.res) or any(src.own) or any(src.lineup) then
        t.wwOld = true   -- 老档：原来的一级（现在的 III 级）照旧直接开着（TT.rankOpen）
        for _, k in ipairs(TT.OLD_START or {}) do
          if TT.byKey[k] then
            t.res[k] = true
            t.own[k] = true
          end
        end
      end
    end
    t.ww = true
    if src.wwOld == true then t.wwOld = true end
    local codes = {}
    for id, v in pairs(type(d) == "table" and type(d.codes) == "table" and d.codes or {}) do
      if type(id) == "string" and #id <= 32 and (v == true or type(v) == "number") then codes[id] = v end
    end
    P.data.codes = codes
    unlockByCodes(t, codes)
    for k, v in pairs(type(src.rp) == "table" and src.rp or {}) do
      if TT.byKey[k] and type(v) == "number" and v > 0 then t.rp[k] = math.floor(v) end
    end
    for k, v in pairs(type(src.cur) == "table" and src.cur or {}) do
      if type(k) == "string" and TT.byKey[v] then t.cur[k] = v end
    end
    -- 乘员：先按原来的位置读出来（只留认得的技能、级数在范围里；点数超了（改过规则）就清零重点），阵容挪了位置乘员跟着车走
    local crewOld = {}
    for _, nat in ipairs(TT.NATIONS) do
      local cs = type(src.crew) == "table" and type(src.crew[nat]) == "table" and src.crew[nat] or {}
      local out = {}
      for i = 1, LINEUP do
        local c = cs[tostring(i)]
        if type(c) == "table" then
          local o = { xp = (type(c.xp) == "number" and c.xp > 0) and math.floor(c.xp) or 0, sk = {} }
          for _, s in ipairs(WC.SKILLS) do
            local v = type(c.sk) == "table" and tonumber(c.sk[s.key]) or nil
            if v and v >= 1 then o.sk[s.key] = math.min(WC.MAXLV, math.floor(v)) end
          end
          if WC.free(o) < 0 then o.sk = {} end
          out[i] = o
        end
      end
      crewOld[nat] = out
    end
    -- 阵容：认得的、这个系的、买下的才留（飞行单位最多 AIR_MAX 个）；11-26 以前白送、档里没记的车（每棵树第一级各列打头的都白送过：
    --   M551、BMP-1、T-72 乌拉尔……）现在不算买下了——在阵容里的换成这棵树的起步车（只换一次，起步车已经在阵容里就去掉）；
    --   阵容里一辆地面车都没有（第一辆必须是地面车，出不了击）就补上起步坦克；全空了按默认阵容
    for _, nat in ipairs(TT.NATIONS) do
      local f = type(src.free) == "table" and tonumber(src.free[nat]) or nil
      if f and f > 0 then t.free[nat] = math.floor(f) end
      local L = type(src.lineup) == "table" and src.lineup[nat]
      local map = nil   -- 新位置 → 原来的位置（乘员跟着车）
      if type(L) == "table" then
        local out, seen, swapped = {}, {}, {}
        map = {}
        for _, k in ipairs(L) do
          local it = type(k) == "string" and TT.byKey[k]
          if it and it.nat == nat then seen[k] = true end
        end
        for i, k in ipairs(L) do
          local it = type(k) == "string" and TT.byKey[k] or nil
          if it and it.nat == nat and not TT.owned(t, k) and not swapped[it.branch] then
            local st = TT.starter(nat, it.branch)
            if st and not seen[st.key] then
              it, k = st, st.key
              seen[k] = true
            end
            swapped[it.branch] = true
          end
          if it and it.nat == nat and TT.owned(t, k) and not table.find(out, k) and #out < LINEUP and not (isAir(k) and airIn(out) >= AIR_MAX) then
            table.insert(out, k)
            map[#out] = i
          end
        end
        local st = TT.starter(nat, "ground")
        local hasGround = false
        for _, k in ipairs(out) do if TT.byKey[k].branch == "ground" then hasGround = true end end
        if #out > 0 and st and not hasGround then
          if #out >= LINEUP then
            map[#out] = nil
            table.remove(out)
          end
          table.insert(out, st.key)
        end
        t.lineup[nat] = #out > 0 and out or nil   -- 阵容里的车都删了（11-25 没有原模型的删掉）：按默认阵容重新排
        if #out == 0 then map = nil end
      end
      -- 乘员挪到车的新位置；跟着的车去掉了的放到空着的位置上（不丢经验、技能）
      local outC, used, frees = {}, {}, {}
      if map then
        for ni, oi in pairs(map) do
          if crewOld[nat][oi] then
            outC[tostring(ni)] = crewOld[nat][oi]
            used[oi] = true
          end
        end
      end
      for i = 1, LINEUP do if not outC[tostring(i)] and not (map and map[i] ~= nil) then table.insert(frees, i) end end
      for oi = 1, LINEUP do
        local c = crewOld[nat][oi]
        if c and not used[oi] then
          local slot = map and table.remove(frees, 1) or oi
          if slot then outC[tostring(slot)] = c end
        end
      end
      t.crew[nat] = outC
    end
    for k, m in pairs(type(src.mods) == "table" and src.mods or {}) do   -- 改装：只留认得的车、认得的改装
      local it = TT.byKey[k]
      if it and type(m) == "table" then
        local o = { done = {}, res = {}, rp = 0 }
        -- 12-04：地面车的改装换成照战雷每辆车各自的一棵树——老存档里那套通用的十几项对到现在这辆车的对应项（WtMods.migrate），对不上的不要
        local old = WM.migrate(it, type(m.done) == "table" and m.done or {})
        for mk, v in pairs(old) do if v == true and WM.get(it, mk) then o.done[mk] = true end end
        for mk, v in pairs(type(m.res) == "table" and m.res or {}) do if v == true and WM.get(it, mk) and not o.done[mk] then o.res[mk] = true end end
        if type(m.cur) == "string" and WM.canResearch(it, o.done, m.cur, o.res) then o.cur = m.cur end
        if type(m.rp) == "number" and m.rp > 0 then o.rp = math.floor(m.rp) end
        t.mods[k] = o
      end
    end
    -- 整备：挂载、配弹、涂装——只留认得的车，内容按上面 cleanTree* 再过一遍（改过挂点、弹种、涂装表以后，旧档里不对的清掉）
    for f, clean in pairs({ load = cleanTreeLoad, ammo = cleanTreeAmmo, skin = cleanTreeSkin, sets = cleanTreeSets, fav = cleanTreeFav }) do
      for k, v in pairs(type(src[f]) == "table" and src[f] or {}) do
        local it = type(k) == "string" and TT.byKey[k] or nil
        local o = it and clean(it, v)
        if o then t[f][k] = o end
      end
    end
    P.data.tree = t
    publish(P)
  end
  -- 存档合并了别的服务器写的解锁（Store.lua writeOnce）：兑换过的码再补一遍，写给客户端
  G.treeReload = function(P)
    local t = T(P)
    if not t then return end
    unlockByCodes(t, P.data.codes)
    publish(P)
  end

  -- 研究点记到一辆上；够了就研究完，多出来的进这个系的 free
  local function addRp(P, key, n)
    local t = T(P)
    local it = TT.byKey[key]
    if not t or not it or n <= 0 then return end
    if TT.researched(t, key) then
      t.free[it.nat] = (t.free[it.nat] or 0) + n
      return
    end
    t.rp[key] = (t.rp[key] or 0) + math.floor(n)
    if t.rp[key] >= it.rp then
      local over = t.rp[key] - it.rp
      t.rp[key] = nil
      t.res[key] = true
      t.cur[it.nat .. ":" .. it.branch] = nil
      if over > 0 then t.free[it.nat] = (t.free[it.nat] or 0) + over end
      if P.pl then G.msg(P.pl, "good", "tree.done", it.name) end
    end
  end
  G.treeAddRp = addRp   -- 测试用

  -- 改装（WtMods）：研究点记到这辆车正在研究的那项上（没选就自动挑下一项）；够了就装上、多出来的接着给下一项
  local function modsOf(t, key)
    t.mods = t.mods or {}
    local m = t.mods[key]
    if not m then
      m = { done = {}, res = {}, rp = 0 }
      t.mods[key] = m
    end
    m.res = m.res or {}
    return m
  end
  local function addModRp(P, key, n)
    local t = T(P)
    local it = TT.byKey[key]
    if not t or not it or n <= 0 then return 0 end
    local m = modsOf(t, key)
    local used = 0
    for _ = 1, 20 do
      if not (m.cur and WM.canResearch(it, m.done, m.cur, m.res)) then m.cur = WM.nextKey(it, m.done, m.res) m.rp = 0 end
      if not m.cur or n <= 0 then break end
      local need = WM.cost(it, WM.get(it, m.cur)) - (m.rp or 0)
      if n < need then
        m.rp = (m.rp or 0) + math.floor(n)
        used += n
        n = 0
      else
        n -= need
        used += need
        local mm = WM.get(it, m.cur)
        -- 战雷：研究完还要用银狮买下才装上（地面车照战雷那辆车的改装表：WtMods.price > 0）；不要钱的（飞机那套通用改装）直接装上
        if mm and WM.price(it, mm) > 0 then
          m.res[m.cur] = true
          if P.pl then G.msg(P.pl, "good", "tree.modRes", it.name, mm.zh) end
        else
          m.done[m.cur] = true
          if P.pl and mm then G.msg(P.pl, "good", "tree.modDone", it.name, mm.zh) end
        end
        P.treeModFin = P.treeModFin or {}   -- 结算页（t.last）写这一局研究完了哪几项
        P.treeModFin[key] = P.treeModFin[key] or {}
        table.insert(P.treeModFin[key], m.cur)
        m.cur, m.rp = nil, 0
      end
    end
    return math.floor(used)
  end
  G.treeAddModRp = addModRp
  G.ACT.treeMod = function(P, key, mk)
    local t = T(P)
    local it = type(key) == "string" and TT.byKey[key]
    if not t or not it or type(mk) ~= "string" or not TT.owned(t, key) then return end
    local m = modsOf(t, key)
    if not WM.canResearch(it, m.done, mk, m.res) then G.msg(P.pl, "bad", "tree.modLocked") return end
    if m.cur ~= mk then m.cur, m.rp = mk, 0 end
    publish(P)
    save(P)
  end
  -- 买下研究完了的改装（战雷：研究完用银狮买）：金币够就装上
  G.ACT.treeModBuy = function(P, key, mk)
    local t = T(P)
    local it = type(key) == "string" and TT.byKey[key]
    if not t or not it or type(mk) ~= "string" or not TT.owned(t, key) then return end
    local m = modsOf(t, key)
    local mm = WM.get(it, mk)
    if not mm or m.done[mk] or not m.res[mk] then return end
    local price = WM.price(it, mm)
    local E = Config.Economy or {}
    if price > 0 and not E.infinite then
      local d = P.data
      if (d.coins or 0) < price then G.msg(P.pl, "bad", "eco.poor", price - (d.coins or 0)) return end
      if G.addCoins then G.addCoins(P, -price) else d.coins -= price end
    end
    m.res[mk] = nil
    m.done[mk] = true
    G.msg(P.pl, "good", "tree.modDone", it.name, mm.zh)
    publish(P)
    save(P)
  end
  G.treeModsOf = modsOf   -- 测试用
  -- 乘员：这辆车在阵容第几位，用那一位的乘员
  local function crewOf(t, nat, slot)
    t.crew = t.crew or {}
    t.crew[nat] = t.crew[nat] or {}
    local k = tostring(slot)
    local c = t.crew[nat][k]
    if not c then
      c = { xp = 0, sk = {} }
      t.crew[nat][k] = c
    end
    return c
  end
  local function slotOf(t, it)
    local L = t.lineup[it.nat] or {}
    return table.find(L, it.key)
  end
  G.treeCrewOf = function(P, key)
    local t = T(P)
    local it = TT.byKey[key]
    local slot = t and it and slotOf(t, it)
    return slot and crewOf(t, it.nat, slot) or nil
  end
  G.ACT.crewUp = function(P, nat, slot, skill)
    local t = T(P)
    slot = tonumber(slot)
    if not t or not TT.NAT[nat] or not slot or slot < 1 or slot > LINEUP or type(skill) ~= "string" then return end
    local ok = false
    for _, s in ipairs(WC.SKILLS) do if s.key == skill then ok = true end end
    if not ok then return end
    local c = crewOf(t, nat, math.floor(slot))
    local lv = c.sk[skill] or 0
    if lv >= WC.MAXLV then return end
    if WC.free(c) < WC.stepCost(lv + 1) then G.msg(P.pl, "bad", "tree.crewNoPts") return end
    c.sk[skill] = lv + 1
    publish(P)
    save(P)
  end

  -- 这辆车装了的改装合起来的效果（出车时写到车上）
  function G.treeFx(P, key)
    local t = T(P)
    local it = TT.byKey[key]
    if not t or not it then return nil end
    return WM.fx(it, (t.mods and t.mods[key] and t.mods[key].done) or {})
  end

  -- 选研究目标：能研究的才行；这个系攒着的 free 先灌进去
  G.ACT.treeResearch = function(P, key)
    local t = T(P)
    local it = type(key) == "string" and TT.byKey[key]
    if not t or not it then return end
    local ok, why = TT.canResearch(t, key)
    if not ok then
      G.msg(P.pl, "bad", "tree.cant." .. tostring(why))
      return
    end
    t.cur[it.nat .. ":" .. it.branch] = key
    local f = t.free[it.nat] or 0
    if f > 0 then
      t.free[it.nat] = nil
      addRp(P, key, f)
    end
    publish(P)
    save(P)
  end
  -- 买：研究完了才能买，金币够才买得起（扣金币；用户 11-26「金币不要设置成无限」，Config.Economy.infinite 关着）
  G.ACT.treeBuy = function(P, key)
    local t = T(P)
    local it = type(key) == "string" and TT.byKey[key]
    if not t or not it or TT.owned(t, key) then return end
    if not TT.researched(t, key) then G.msg(P.pl, "bad", "tree.needRes") return end
    local E = Config.Economy or {}
    if not E.infinite then
      local d = P.data
      if (d.coins or 0) < it.cost then G.msg(P.pl, "bad", "eco.poor", it.cost - (d.coins or 0)) return end
      if G.addCoins then G.addCoins(P, -it.cost) else d.coins -= it.cost end
    end
    t.own[key] = true
    -- 阵容没满：顺手放进去（战雷里买了车也是顺手放进空的乘员组）
    local L = t.lineup[it.nat] or defaultLineup(t, it.nat)
    local inL = false
    for _, k in ipairs(L) do if k == key then inL = true end end
    if not inL and #L < LINEUP and not (isAir(key) and airIn(L) >= AIR_MAX) then table.insert(L, key) end   -- 飞行单位满两个了不顺手放
    G.msg(P.pl, "good", "tree.bought", it.name, it.cost)
    publish(P)
    save(P)
  end
  -- 出击阵容：一个系最多 LINEUP 辆，买下的才行；至少留一辆地面车（第一辆只能出地面车，同下面读档时补起步坦克那条）
  --   12-18 用户「已经装了的载具没法卸下」：机库阵容卡加了移出键、科技树能换下选中的那一位（TechUI.lua）。
  --   乘员按位置记（crew[系]["1"～"5"]）——原来移出一辆，后面的车往前挪一位、换成了前一位的乘员；现在乘员跟着车走，
  --   被移出的车的乘员挪到空着的位置上（经验、技能不丢：以后放进那一位的车用它；同读档时那段）
  local function crewFollow(t, nat, old, new)
    local cs = t.crew and t.crew[nat]
    if type(cs) ~= "table" then return end
    local out, used, frees = {}, {}, {}
    for ni, k in ipairs(new) do
      local oi = table.find(old, k)
      if oi and cs[tostring(oi)] then
        out[tostring(ni)] = cs[tostring(oi)]
        used[oi] = true
      end
    end
    -- 剩下的乘员（被移出的车的、原来空位上的）按原来的顺序排进：新放进来的车的位置、空位（从前往后；换下一辆时新车接原来那组乘员，同战雷）
    for i = 1, LINEUP do
      local stayed = new[i] ~= nil and table.find(old, new[i]) ~= nil
      if not out[tostring(i)] and not stayed then table.insert(frees, i) end
    end
    for oi = 1, LINEUP do
      local c = cs[tostring(oi)]
      if c and not used[oi] then
        local slot = table.remove(frees, 1)
        if slot then out[tostring(slot)] = c end
      end
    end
    t.crew[nat] = out
  end
  G.treeCrewFollow = crewFollow   -- 测试用
  G.ACT.treeLineup = function(P, nat, keys)
    local t = T(P)
    if not t or not TT.NAT[nat] or type(keys) ~= "table" then return end
    local out, seen = {}, {}
    for _, k in ipairs(keys) do
      local it = type(k) == "string" and TT.byKey[k]
      if it and it.nat == nat and TT.owned(t, k) and not seen[k] and #out < LINEUP then
        if isAir(k) and airIn(out) >= AIR_MAX then
          G.msg(P.pl, "bad", "tree.airMax", AIR_MAX)
        else
          seen[k] = true
          table.insert(out, k)
        end
      end
    end
    local hasGround = false
    for _, k in ipairs(out) do if TT.byKey[k].branch == "ground" then hasGround = true end end
    if not hasGround then
      G.msg(P.pl, "bad", "tree.needGround")
      publish(P)   -- 客户端先改了自己那份（移出键点了马上没）：发回原样
      return
    end
    local old = t.lineup[nat] or {}
    crewFollow(t, nat, old, out)
    t.lineup[nat] = out
    publish(P)
    save(P)
  end
  G.ACT.treeNat = function(P, nat)
    local t = T(P)
    if not t or not TT.NAT[nat] then return end
    t.nat = nat
    if not t.lineup[nat] then defaultLineup(t, nat) end
    publish(P)
    save(P)
  end
  ---------------------------------------------------------------- 兑换码（码的表在上面 CODES）：不分大小写、去掉首尾空格；
  --   兑了就把科技树每一辆都记成研究完 + 买下，码的编号记进 P.data.codes（读档时再补一遍：以后加的新车也有）；
  --   结果写在玩家属性 Redeem（「状态|数目|序号」）给设置界面显示，另外弹一条提示；试得太快（2 秒内）不理
  local redeemAt, redeemN = {}, 0
  G.ACT.redeem = function(P, code)
    if type(code) ~= "string" or #code > 64 or not P.pl then return end
    local t = T(P)
    local tNow = now()
    local function reply(st, n)
      redeemN += 1
      pcall(function() P.pl:SetAttribute("Redeem", st .. "|" .. tostring(n or 0) .. "|" .. redeemN) end)
    end
    if not t then reply("wait") return end
    if (redeemAt[P] or -99) > tNow - 2 then reply("wait") return end
    redeemAt[P] = tNow
    local c = string.lower((string.gsub(string.gsub(code, "^%s+", ""), "%s+$", "")))
    local R = CODES[c]
    if not R then
      G.msg(P.pl, "bad", "redeem.bad")
      reply("bad")
      return
    end
    local n = 0
    if R.all then n = unlockAll(t) end
    P.data.codes = P.data.codes or {}
    if P.data.codes[R.id] == nil then P.data.codes[R.id] = os.time() end   -- 存进档（用户 11-26：兑换码解锁的要保留）
    if n > 0 then G.msg(P.pl, "good", "redeem.ok", n) else G.msg(P.pl, "info", "redeem.none") end
    reply(n > 0 and "ok" or "none", n)
    publish(P)
    save(P)
  end
  G.on("left", function(P) redeemAt[P] = nil end)

  -- 现在的阵容（没有或者被清空了就给默认的：客户端 TechUI lineupOf 也这么显示，免得机库上有车、出击说「不在阵容里」）
  function G.treeLineup(P)
    local t = T(P)
    if not t then return {} end
    local L = t.lineup[t.nat]
    if not L or #L == 0 then L = defaultLineup(t, t.nat) end
    return L
  end

  -- 这一局按得分算的研究点（击毁、占点都在得分里），赢了多三成、按模式乘；Economy.lua 结算金币也按它（金币 = 研究点 × treeK）
  local function roundRp(P, won)
    local base = math.floor((P.score or 0) * 8 + (P.kills or 0) * 250 + 300 + (P.wtKillRp or 0) / (((W.modeK or {})[G.wtModeNow and G.wtModeNow() or "rb"]) or 1))   -- wtKillRp：击毁加成（WtMatch.lua）
    local mk = ((W.modeK or {})[G.wtModeNow and G.wtModeNow() or "rb"]) or 1   -- 历史 ×1.3（战雷：越真实奖励越多）
    return math.floor(base * (won and 1.3 or 1) * mk), mk
  end
  G.treeRoundRp = roundRp

  -- 一局结束发研究点：分给这一局用过的树正在研究的那辆，没选的进 free
  function G.treeAward(P, won)
    local t = T(P)
    if not t then return 0 end
    local rp, mk = roundRp(P, won)
    P.treeModeK = mk
    local used = P.treeUsed or {}
    local brs = {}
    for _, br in ipairs(TT.BRANCHES) do if used[br] then table.insert(brs, br) end end
    if #brs == 0 then brs = { "ground" } end
    local each = math.floor(rp / #brs)
    for _, br in ipairs(brs) do
      local key = t.cur[t.nat .. ":" .. br]
      if key then addRp(P, key, each) else t.free[t.nat] = (t.free[t.nat] or 0) + each end
    end
    -- 改装：这一局开过的每辆车平分（战雷：车自己的改装和下一辆车的研究同时拿研究点）
    local keys = {}
    for k in pairs(P.treeUsedKeys or {}) do table.insert(keys, k) end
    P.treeModGain = {}
    if #keys > 0 then
      local per = math.floor(rp / #keys)
      for _, k in ipairs(keys) do P.treeModGain[k] = addModRp(P, k, per) end
    end
    -- 乘员：开过的车所在的那一位攒经验（每位只算一次）
    P.treeCrewGain = {}
    local cxp = math.floor(WC.award(P.score, P.kills, won) * mk)
    local seen = {}
    for _, k in ipairs(keys) do
      local it = TT.byKey[k]
      local slot = it and slotOf(t, it)
      if slot and not seen[it.nat .. slot] then
        seen[it.nat .. slot] = true
        local c = crewOf(t, it.nat, slot)
        local lv0 = WC.level(c.xp)
        c.xp += cxp
        P.treeCrewGain[k] = cxp
        if WC.level(c.xp) > lv0 and P.pl then G.msg(P.pl, "good", "tree.crewLv", slot, WC.level(c.xp)) end
      end
    end
    -- 结算页的明细（客户端 TechUI G.treeResultText，WtBattle 结算页那一行）：研究点、倍率、记在哪辆上、改装、乘员经验
    local last = { n = (G.round and G.round.n) or 0, rp = rp, mk = mk, won = won == true, cur = {}, mods = {}, crew = {}, coins = P.roundCoins }   -- coins：Economy.lua 刚发的金币
    for _, br in ipairs(brs) do
      local ck = t.cur[t.nat .. ":" .. br]
      local cit = ck and TT.byKey[ck]
      if cit then table.insert(last.cur, { k = ck, rp = t.rp[ck] or 0, need = cit.rp }) end
    end
    for k, g in pairs(P.treeModGain or {}) do last.mods[k] = { g = g, fin = (P.treeModFin or {})[k] or {} } end
    for k, x in pairs(P.treeCrewGain or {}) do last.crew[k] = x end
    t.last = last
    P.treeModFin = {}
    P.treeUsed, P.treeUsedKeys = {}, {}
    P.roundCoins = nil
    if rp > 0 and P.pl then G.msg(P.pl, "good", "tree.rp", rp) end
    publish(P)
    return rp
  end

  ---------------------------------------------------------------- 战斗等级配对（用户 11-25「都要做」：按战斗等级配对）

  -- 这一局的战斗等级：准备阶段在线真人出击阵容里最高的那辆（战雷一场仗按最高的配对）；开战以后定住（中途进来的人不改）；没人按 W.br0
  --   写给客户端：workspace 属性 WtBr（机库显示「本局战斗等级」、超出的车标灰）
  --   准备阶段（和开战前）一直按在线的人重算；开战以后第一次有真人阵容时锁住——服务器上一个真人都没有时不锁，
  --   免得第一个进来的人被开局那一下的默认值卡住
  local roundBr, lockN = nil, -1
  function G.treeRoundBr()
    local R = G.round
    local n = R and R.n or 0
    if roundBr and lockN == n then return roundBr end
    -- 用户 11-26「两边的人机的车辆要符合我匹配时带的最高权重的载具」：匹配中按排着的人、开打以后按匹配进来 / 加入了的人（P.match）的阵容算，
    --   没有这样的人才看在线的所有人
    local best, anyIn = 0, false
    for _, P in pairs(G.P) do
      if P.pl and P.data and (P.queued or (R and P.match == n)) then
        anyIn = true
        local br = TT.lineupBr(G.treeLineup(P))
        if br > best then best = br end
      end
    end
    if not anyIn then
      for _, P in pairs(G.P) do
        if P.pl and P.data then
          local br = TT.lineupBr(G.treeLineup(P))
          if br > best then best = br end
        end
      end
    end
    local v = (best > 0) and best or (W.br0 or 4.0)
    if v ~= roundBr then pcall(function() workspace:SetAttribute("WtBr", v) end) end
    roundBr = v
    if R and R.phase == "battle" and best > 0 then lockN = n end
    return v
  end
  -- 只有历史一种模式（用户 11-27「把全真模式去掉」「历史和街机就保留一个吧」）：不再投票，workspace 属性 WtMode 一直是 rb
  --   （客户端很多地方按它判断；老客户端还会发 wtModeVote，收了不理）
  function G.wtModeNow()
    if workspace:GetAttribute("WtMode") ~= "rb" then pcall(function() workspace:SetAttribute("WtMode", "rb") end) end
    return "rb"
  end
  G.ACT.wtModeVote = function() end
  G.wtModeNow()
  G.on("roundStart", function() G.wtModeNow() end)

  -- 这一局能出的最高战斗等级（战雷：最多碰到比自己高 brUp 的）
  function G.treeBrCap() return G.treeRoundBr() + (W.brUp or 1.0) end
  G.on("roundStart", function() roundBr, lockN = nil, -1 G.treeRoundBr() end)
  task.spawn(function()   -- 准备阶段有人进出、换阵容：机库上的「本局战斗等级」跟着变
    while true do
      task.wait(2)
      pcall(G.treeRoundBr)
      pcall(G.wtModeNow)
    end
  end)

  -- 电脑开的地面车（AIVeh.lua）：从科技树里挑这一局战斗等级 [BR − brUp, BR] 的；系优先挑队里真人用的那几个，
  --   没有真人按阵营（攻方中、俄，守方美、德、日）；cat：tank / apc（AIVeh 按三成二坦克掷的）；ok(型号)：AI 开得了（坦克 / 步战车、有武器）
  local TEAM_NAT = { atk = { "cn", "ru" }, def = { "us", "de", "jp" } }
  -- alt：另一类（这一类在窄窗口里没有车，先拿另一类窄窗口里的，不先放宽——用户 11-26「人机的车辆要符合我匹配时带的最高权重的载具」）
  function G.treePickAi(team, cat, ok, alt)
    local br = G.treeRoundBr()
    local nats, seen = {}, {}
    for _, P in pairs(G.P) do
      local t = P.team == team and P.data and P.data.tree
      if t and t.nat and not seen[t.nat] then seen[t.nat] = true table.insert(nats, t.nat) end
    end
    if #nats == 0 then nats = TEAM_NAT[team] or TEAM_NAT.atk end
    -- 先挑跟本局战斗等级差不多的（BR − 0.4 ～ BR，用户 11-26「人机的车辆要符合我匹配时带的最高权重的载具」），没有再放宽到 brUp、2、不限
    local function within(list)
      for _, span in ipairs({ 0.4, W.brUp or 1.0, 2.0, 99 }) do
        for _, c in ipairs(alt and { cat, alt } or { cat }) do
          local cand = {}
          for _, nat in ipairs(list) do
            for _, it in ipairs(TT.list[nat].ground) do
              local d = VD.get(it.play)
              if d and d.cat == c and (not ok or ok(it.play)) and it.br <= br + 0.05 and it.br >= br - span - 0.05 then table.insert(cand, it) end
            end
          end
          if #cand > 0 then return cand[math.random(#cand)] end
        end
      end
      return nil
    end
    -- 12-16 科技树前面加了二战两级：本局 BR 可以低到这几个系一辆都没有（T-26 是 1.0，美、德、日最低的在 1.3 以上）——
    --   原来这里返回 nil，AIVeh 退回 Config.Vehicles 的现代车（T-26 对上 M1A1）。先在别的系里挑不超过本局 BR 的（战斗等级比系要紧），
    --   哪个系都没有才挑 BR 最接近的那几辆（同样接近的先挑这一类）
    local pick = within(nats) or within(TT.NATIONS)
    if pick then return pick end
    local bestD, near = math.huge, {}
    for ci, c in ipairs(alt and { cat, alt } or { cat }) do
      for _, nat in ipairs(TT.NATIONS) do
        for _, it in ipairs(TT.list[nat].ground) do
          local d = VD.get(it.play)
          if d and d.cat == c and (not ok or ok(it.play)) then
            local dd = math.abs(it.br - br) + (ci - 1) * 0.01   -- 一样接近：这一类优先
            if dd < bestD - 0.05 then bestD, near = dd, { it }
            elseif dd <= bestD + 0.05 then table.insert(near, it) end
          end
        end
      end
    end
    if #near > 0 then return near[math.random(#near)] end
    return nil
  end

  ---------------------------------------------------------------- 出击：直接坐进车里 / 飞机里

  -- 本队这一类（地面 / 固定翼 / 直升机）的出车位：在自己基地里、开着的、空着的先（直升机停直升机坪，用户 11-25「直升机也做一下各个国家的」）
  -- zone：赤桥雪谷一边两处车场，出击页上选的是第几处（1 北 2 南）——先在那一处里挑；那一处的位都占着再照老办法全队里挑
  local function padFor(team, air, heli, zone)
    local best, free
    if zone then
      for _, p in ipairs(G.pads or {}) do
        local okKind = (heli and p.kind == "air" and p.heli) or (air and not heli and p.kind == "air" and not p.heli) or (not air and p.kind == "veh")
        if okKind and p.team == team and p.zone == zone and (not G.padOpen or G.padOpen(p, team)) and not (G.padBusy and G.padBusy(p)) then return p end
      end
    end
    for _, p in ipairs(G.pads or {}) do
      local okKind = (heli and p.kind == "air" and p.heli) or (air and not heli and p.kind == "air" and not p.heli) or (not air and p.kind == "veh")
      if okKind and p.team == team and (not G.padOpen or G.padOpen(p, team)) then
        local busy = G.padBusy and G.padBusy(p)   -- 上面停着刚出来的车（电脑车也从这里出）：先挑空着的
        if not busy and p.summon then return p end
        if not busy then free = free or p end
        best = best or p
      end
    end
    return free or best
  end
  G.treePadFor = padFor

  -- 「下车」= 回机库（战雷：离开载具就是这辆没了）；PvE、测试里的步兵（G.allowInfantry）照旧能下车。
  --   用户 11-25「在车上按空格也不要自动阵亡了」：只认长按 H 的「回机库」（hangar = true），别的下车请求吞掉（返回 true，不让下车）；
  --   回机库：车收走、人回机库，不放阵亡（同 Round.lua 的 redeploy）；10 秒内挨过打的照老办法判毁（打的人拿分，不能拿来躲击杀）
  function G.treeLeave(P, hangar)
    if not (W.noInfantry and not G.allowInfantry) then return false end
    local e = P.vehicle
    if not e or not e.alive or e.driver ~= P then return not hangar and e ~= nil end
    if not hangar then return true end
    if e.testDrive or not e.lastHitT or now() - e.lastHitT > 10 then
      local char = P.char
      P.char, P.alive, P.vehicle = nil, false, nil   -- 先断开：角色的 Died 不再算阵亡（Round.lua onDied 只认 P.char）
      P.canDeployAt = now()
      P.dmgLog = {}
      if e.testDrive and G.testClean then pcall(G.testClean, P) end
      pcall(G.removeEnt, e)
      if char and char.Parent then char:Destroy() end
      pcall(function() P.pl.Character = nil end)
      G.msg(P.pl, "info", "tree.backHangar")
      if G.pushOne then G.pushOne(P) end
      return true
    end
    local hum = P.char and P.char:FindFirstChildOfClass("Humanoid")
    -- 直接判毁（G.wtRaw：不走战雷的乘员 / 模块伤害，Ents.damageEnt 照老办法扣血；车被毁，里面的人跟着阵亡）
    G.wtRaw = true
    pcall(G.damageEnt, e, (e.hp or 0) + 1e6, nil)
    G.wtRaw = nil
    if hum and hum.Health > 0 then hum.Health = 0 end
    return true
  end

  -- 改装（WtMods）、乘员（WtCrew）的效果写到车上——机动、炮塔按倍率（客户端 Drive / Fly 乘）；修车 / 灭火给 Wt.lua 查；
  --   飞机：推力、血量按倍率，热焰弹没研究就没有。
  --   地面车（12-04 照战雷那辆车的改装表，WtMods.fx）：原厂的功率 / 炮塔转速 / 俯仰速度比资料卡低，装满回到 1；
  --     烟幕弹、发动机烟幕、夜视 / 热像、激光测距、激光告警、炮火支援、乘员补充——在这辆车的改装表里的，研究了才有；
  --     弹：研究了哪几种（ModShells「弹,弹」，客户端 Drive / WtTank 按它列能换的弹；服务器 Armor.lua 按 e.wtFx.shells 认）；
  --     防护套件：装甲加在这辆车自己的那份装甲表上（e.wtArmor，WtDamage.armor 认）；装填、乘员血量按乘员技能
  local function applyFx(e, air, fx, cf)
    if not fx then return end
    cf = cf or WC.fx({})
    fx.repK *= cf.repK
    e.wtFx = fx
    local m = e.model
    if air then
      m:SetAttribute("ModThr", fx.thr)
      if fx.hp ~= 1 and e.hp then
        e.maxHp = math.floor((e.maxHp or e.hp) * fx.hp)
        e.hp = math.floor(e.hp * fx.hp)
        m:SetAttribute("MaxHp", e.maxHp)
        m:SetAttribute("Hp", e.hp)
      end
      if not fx.flares and e.flares then
        e.flares = 0
        m:SetAttribute("Flares", 0)
      end
    else
      m:SetAttribute("ModSpd", fx.speed)
      m:SetAttribute("ModAcc", fx.accel * cf.drive)
      m:SetAttribute("ModTurn", fx.turn * cf.drive)
      m:SetAttribute("ModTrav", fx.trav * cf.trav)
      m:SetAttribute("ModElev", fx.elev)
      m:SetAttribute("ModBrake", fx.brake)
      m:SetAttribute("ModDisp", fx.disp)
      m:SetAttribute("ModSusp", fx.susp and 1 or 0)
      m:SetAttribute("ModNvd", fx.nvd)
      m:SetAttribute("ModLrf", fx.lrf and 1 or 0)
      m:SetAttribute("ModArty", fx.arty and 1 or 0)
      m:SetAttribute("ModEss", fx.ess and 1 or 0)
      m:SetAttribute("ModSmoke", fx.smoke and 1 or 0)
      m:SetAttribute("ExtN", fx.extN)
      if fx.shells then   -- 研究了的弹（没有这张表的：飞机那套 / 没有改装表的车，不写 = 不限）
        local ks = {}
        for k in pairs(fx.shells) do table.insert(ks, k) end
        table.sort(ks)
        m:SetAttribute("ModShells", table.concat(ks, ","))
      end
      if fx.shells and e.def and e.def.weapons then   -- 地空导弹换了型（FB-10A、FIM-92K）：射程是原厂那型的几倍（客户端防空火控的射程圈按它）
        for _, wid in ipairs(e.def.weapons) do
          local sv = BALt.samVar(wid, e.def.id, fx.shells)
          if sv then m:SetAttribute("SamRk", sv.rng) end
        end
      end
      m:SetAttribute("FcsGen", fx.gen)   -- 火控（WtMods.FCS）：是哪一代——客户端 Drive.lua 开镜瞄准按它（没研究激光测距的按光学算）
      m:SetAttribute("ModFcs", fx.gen and fx.fcs or nil)
      m:SetAttribute("CrewRel", cf.rel)   -- 装填（服务器 Armor.lua、客户端 Drive.lua 都乘）
      e.crewRel = cf.rel
      if not fx.smoke then e.smokeLeft = 0 end
      if not fx.ess then e.essOff = true end
      if fx.lws == false and e.def and e.def.lws then   -- 激光告警要研究（LWS/LR）：没研究的不响
        e.lwsOff = true
        m:SetAttribute("LwsOff", true)
      end
      e.extLeft = fx.extN   -- 灭火器几次（Wt.lua wtExt）
      if G.wtKitArmor then G.wtKitArmor(e, fx.kits) end   -- 防护套件（Wt.lua）
      if e.wt and cf.vital ~= 1 then   -- 耐力：车里每个乘员的血（Wt.lua）
        for _, c in ipairs(e.wt.crew or {}) do
          c.max = c.max * cf.vital
          c.hp = c.max
        end
        if G.wtPush then G.wtPush(e) end
      end
    end
  end

  ---------------------------------------------------------------- 试驾（用户 11-25「都要做」；又「试驾的时候 飞机就从地面机场开始 然后做几个机器人飞机 我可以去打他们
  --   不会还手 也做几个地面的 然后开坦克 和防空车的时候试驾场也多一点坦克和天上的飞机」）：
  --   · 用户 11-26 晚「把训练场单独做一张地图吧」：试驾全在训练场（自己一块区块 Zones.RANGE、自己的图 MapRange，Range.lua 建），不在战场里
  --   · 坦克、步战车、防空车：每人一条靶道（射击线上的水泥坪），车头前 300～2000 米七辆靶车（两辆横着来回开），
  --     天上三架靶机绕圈（两架固定翼、一架直升机）
  --   · 飞机：停在训练场跑道东头，自己滑跑起飞；直升机：停在直升机坪；空中靶区三架靶机绕圈、地上一排靶车
  --   靶车、靶机都是对面那一队的（界面按队伍上色），没人开、不还手（电脑车也不把它们当目标：testDummy），不给分、不记击毁；
  --     打掉 10 秒后原处再来一个；靶机借无人机断链后的自动盘旋（Air.lua loiterStep）绕圈飞
  --   科技树里随便哪一辆都能试（没研究、没买的也行），改装全装上；不花 SP、不进阵容、阵亡不扣兵力；下车回机库
  local tests = {}   -- [P] = { veh, dummies = { [i] = 实体 }, drones = { [i] = 实体 }, base, dir, foe, air }
  local DUMMY = { "t90m", "m1a2", "ztz96", "m1a1", "leo2a6", "t72b3", "bmp2", "type10" }
  local DRONE_JET = { "f16", "j10", "f15", "a10c", "j8" }
  local DRONE_HELI = { "ah64e", "ka52", "mi28", "mi24" }   -- 直-10 11-27 删了（原模型是扒的），换成卡-52
  -- 地面试驾的靶车：射击方向多少米、往右多少米、横着来回开的半程（米，没有就不动）
  --   训练场（11-26 晚）：每人一条靶道（960 格 ≈ 340 米宽），横着偏的、来回开的都收在自己的靶道里（最多偏 150 米）
  local RANGE = { { 300, -40 }, { 500, 60 }, { 700, -70, 70 }, { 1000, 30 }, { 1300, 60, 90 }, { 1600, -110 }, { 2000, 50 } }
  -- 靶机：绕哪儿转（射击方向多少米、往右多少米）、半径（米）、离地多高（米）、速度（米 / 秒）、直升机
  local SKY = { { 1300, -400, 900, 420, 170 }, { 1800, 500, 1300, 650, 210 }, { 900, 250, 450, 70, 32, true } }
  -- 飞机试驾的地面靶：离靶机中心多少米（往前、往右）
  local AIRGROUND = { { 0, -150 }, { 40, -50 }, { -30, 60 }, { 60, 160 }, { 500, 0 }, { 520, 120 } }
  -- 飞机试驾在空中出生（跑道上滑不起来的大飞机、摆不到跑道上的兜底）：固定翼退到离靶区中心几秒航程的地方、朝北进场（最多退 12000 格，还在训练场的地形里）——
  --   炸弹从 1200 格高平飞投下去往前飞 9.7 秒：轰-6K / B-2 出来九秒多才到投弹点，有时间开轰炸瞄准镜对准；MQ-9 慢，按秒算只退 4900 格
  local RUNIN = 18
  local M = 2.8   -- 一米多少格
  local function flatOk(x, z)
    local Map = G.Map
    return Map.height(x, z) > 2 and (not Map.slope or Map.slope(x, z) < 0.3)
  end
  -- 训练场（MapRange）：第几个在试驾的人用第几条靶道
  local RangeMap = G.Map.Range or require(RS:WaitForChild("MapRange"))
  -- 在哪试驾（一次试驾定一处，记在 s.rm / s.where）：
  --   · 训练场服务器（Places.lua，用户 11-28「训练场 还有各种地图单独做成一个服务器」）：开的就是雪山图，在这张图上试
  --     （G.testRange，SnowRange.lua：同 MapRange 的几个函数，外加按地形挑好的靶车位置）
  --   · 别的服务器、战场就是雪山图（用户 11-28「试驾你就让我在雪山地图试驾吧搞点靶车」，晚上又问「为什么训练场现在还是没有雪山地图」——
  --     原来只有单独发布的训练场地点才在雪山上试，Studio、只发布了一个地点的照旧去绿草的训练场区块）：这张图上没在打一局（匹配中、结算）
  --     就在战场这张雪山图上试（G.battleRange，init.server.lua 建图以后算：同样每人一条靶道、靶车、靶机）；正在打一局的时候
  --     （两头基地出电脑车，靶道就在基地边上）才退回训练场区块（那时候才建）；一局要开打了，在这张图上试驾的人回机库（下面 matchFound）
  --   · 战场不是雪山：训练场区块（MapRange）
  local function snowMapFree()
    local R0 = G.round
    return not (R0 and (R0.phase == "prep" or R0.phase == "battle"))
  end
  -- 战场这张图上能不能直接试驾（开服时图还没定：只剩一张就算是——马上就定成它）。
  --   原来只认 Config.RangeMap 那一张（那时候只有雪山图有靶道的算法）。12-19 训练场服务器的图换成赤桥雪谷（Config.RangeMap = "vermilion"）
  --   以后，照原来的写法主地点（阿哈加尔）就不算了：开服改去建老的训练场区块（11-28 嫌卡才不建的）、试驾落到那块平地上——
  --   阿哈加尔、赤桥雪谷都有基地和按地形挑靶道的算法（SnowRange.lua），两张都算；Config.RangeMap 只管训练场服务器开哪张
  local ON_MAP = { hoggar = true, vermilion = true }
  local function battleSnow()
    if G.placeRole == "range" then return false end
    local id = G.mapId
    if not id and G.Map.ids and #G.Map.ids == 1 then id = G.Map.ids[1] end
    return id ~= nil and (ON_MAP[id] == true or id == (Config.RangeMap or "hoggar"))
  end
  G.testBattleSnow = battleSnow
  local function chooseRM()   -- 靶场、哪一种（"range" 训练场服务器 / "battle" 战场的雪山图 / "zone" 训练场区块）、好了没有
    if G.placeRole == "range" then return G.testRange or RangeMap, "range", G.testRange ~= nil and G.rangeReady == true end
    if battleSnow() and snowMapFree() then return G.battleRange or RangeMap, "battle", G.battleRange ~= nil and G.worldReady == true end
    return RangeMap, "zone", G.rangeReady == true
  end
  G.testWhere = function() local _, w, ok = chooseRM() return w, ok end   -- 测试用
  G.testRM = chooseRM   -- 武器测试场（Armory.lua，用户 12-01）在哪摆靶子：跟试驾同一套挑法
  local function RM(s) return (s and s.rm) or G.testRange or RangeMap end
  -- 两个人几乎同时点试驾（用户 11-28「如果这个游戏里有两个人同时选择开始试驾怎么办」）：靶道号原来在点的那一刻算、人生出来（零点几秒，
  --   远处还要等流式加载几秒）以后才登记进 tests——这中间第二个人点，两个人分到同一条靶道，两辆车生在一起。现在点的那一刻先占着（reserved），
  --   登记进 tests 就放开；没生出来（出生失败、掉线）的 30 秒后不算
  local reserved = {}   -- [P] = { i = 靶道号, t = 什么时候占的 }
  local function testIndex(P)
    local used = {}
    for q, s in pairs(tests) do if q ~= P and s.idx then used[s.idx] = true end end
    local t = now()
    for q, r in pairs(reserved) do
      if q ~= P and t - r.t < 30 and q.pl and q.pl.Parent then used[r.i] = true elseif t - r.t >= 30 or not (q.pl and q.pl.Parent) then reserved[q] = nil end
    end
    for i = 0, 63 do if not used[i] then return i end end
    return 0
  end
  G.testReserved = function() return reserved end   -- 测试用
  -- 第 idx 个在试驾的人的车位：靶道够分就一人一条；比靶道还多（同一个服务器里八个以上同时开坦克试驾）的，在同一条靶道里往旁边挪开
  --   （雪山训练场 SnowRange 有 16 条：两头基地各一排）
  local function testSpot(rm, idx)
    local n = rm.LANES
    local p, d = rm.lane(idx % n + 1)
    local row = (idx // n) % 3
    if row > 0 and rm.LANE_W then
      local right = Vector3.new(-d.Z, 0, d.X)
      local q = p + right * (((row == 1) and 0.3 or -0.3) * rm.LANE_W)
      p = Vector3.new(q.X, G.Map.height(q.X, q.Z), q.Z)
    end
    return p, d
  end
  local function pick(list, i, get)
    for k = 0, #list - 1 do
      local id = list[((i - 1 + k) % #list) + 1]
      if get(id) then return id end
    end
    return nil
  end
  local function testClean(P)
    local s = tests[P]
    if not s then return end
    tests[P] = nil
    P.inTest = nil
    pcall(function() P.pl:SetAttribute("TestDriveAt", nil) end)   -- 试驾完了：客户端回到这一局的钟点（DayNight 的 testDay）
    for _, d in pairs(s.dummies) do if d.alive then pcall(G.removeEnt, d) end end
    for _, d in pairs(s.drones) do if d.alive then pcall(G.removeEnt, d) end end
    if s.veh and s.veh.alive and s.veh.driver ~= P then pcall(G.removeEnt, s.veh) end
  end
  G.testClean = testClean
  local function markDummy(d)
    d.noScore, d.testDummy = true, true   -- 不给分、不记击毁（Ents.lua / WtMatch.lua 跳过）；电脑车不打它（AIVeh.lua）
    d.emptyAt = nil   -- 没人开的车 / 飞机 90 秒收走（Armor.lua、Air.lua）：靶子不收（原来三辆靶车一分半以后就没了）
    d.model:SetAttribute("Driver", -1)
    d.model:SetAttribute("TestDummy", true)
  end
  local function onDeathAgain(s, d, respawn)
    local od = d.onDeath
    d.onDeath = function(self, src)
      if od then od(self, src) end
      task.delay(10, function() if tests[s.P] == s then respawn() end end)   -- 打掉 10 秒后再来一个
    end
  end
  -- 地上的靶车：第 i 辆摆在 pos、车头朝 face；swing 有值就横着来回开
  local function dummyAt(s, i, pos, face, swing)
    local id = pick(DUMMY, i, VD.get) or "m1a1"
    local ok, d = pcall(G.spawnGroundVeh, s.foe, id, CFrame.lookAt(pos, pos + face), false, nil, nil)
    if not ok or not d then return end
    markDummy(d)
    s.dummies[i] = d
    if swing then d.testSwing = { c = pos, amp = swing * M, v = 5 * M, t0 = now(), sg = (i % 2 == 0) and 1 or -1 } end   -- 5 米 / 秒来回：从摆的地方起步（不瞬移），两辆往两边开
    onDeathAgain(s, d, function() dummyAt(s, i, pos, face, swing) end)
  end
  -- 天上的靶机：绕 c 转（半径 r 米、离地 h 米、速度 v 米 / 秒）
  local function droneAt(s, i, c, r, h, v, heli)
    local id = pick(heli and DRONE_HELI or DRONE_JET, i, AD.get)
    if not id or not G.spawnAircraftAir then return end
    -- 雪山上的训练场（SnowRange）：圈收进河谷里（半径最多 SKY_R 米、圈心挪到河谷中线），飞得比圈上最高的地形高——两边七八百米的雪山
    local rm = RM(s)
    if rm.SKY_R then
      r = math.min(r, rm.SKY_R)
      if rm.skyCenter then c = rm.skyCenter(c) end
    end
    local R = r * M
    local hY = h * M
    if rm.skyAlt then hY = rm.skyAlt(c, R, hY) end
    local a = (i * 2.1) % (2 * math.pi)
    local p = Vector3.new(c.X + math.cos(a) * R, G.Map.height(c.X, c.Z) + hY, c.Z + math.sin(a) * R)
    local tang = Vector3.new(-math.sin(a), 0, math.cos(a))
    local ok, e = pcall(G.spawnAircraftAir, s.foe, id, CFrame.lookAt(p, p + tang), nil, nil, nil, v * M)
    if not ok or not e then return end
    markDummy(e)
    e.emptyAt = nil   -- 没人开的飞机 90 秒收走：靶机不收
    e.fuel = 1
    e.loit = { c = Vector3.new(c.X, 0, c.Z), r = R, a = a, v = v * M, y = p.Y, T = math.huge }   -- 借无人机断链后的自动盘旋（Air.lua loiterStep）
    pcall(function()
      e.model:SetAttribute("Thr", 85)
      e.model:SetAttribute("Gear", 0)
      if heli then e.model:SetAttribute("Rpm", 100) e.model:SetAttribute("Col", 0.6) end
    end)
    s.drones[i] = e
    onDeathAgain(s, e, function() droneAt(s, i, c, r, h, v, heli) end)
  end
  -- 横着来回开的靶车、靶机加油（每 0.1 秒）
  task.spawn(function()
    while true do
      task.wait(0.1)
      local t = now()
      for _, s in pairs(tests) do
        local right = Vector3.new(-s.dir.Z, 0, s.dir.X)
        for _, d in pairs(s.dummies) do   -- 来回开的那两辆
          local W = d.alive and d.testSwing
          if W then
            -- 匀速往返（正弦那样两头慢吞吞的时间太长，看起来像停着）：开到头前 15% 那段减速到停、再倒回来；车头不掉头（靶车前进、倒车）
            local u = ((t - W.t0) * W.v / W.amp) % 4
            local k = (u < 1) and u or ((u < 3) and (2 - u) or (u - 4))
            local a = math.abs(k)
            if a > 0.85 then
              local x = (a - 0.85) / 0.15
              k = math.sign(k) * (0.85 + 0.15 * (x - 0.5 * x * x))
            end
            local p = W.c + right * (W.amp * k * W.sg)
            local ok, err = pcall(function() G.moveEnt(d, G.vehBaseAt(d.def, p.X, p.Z, right)) end)
            if not ok then G.testSwingErr = tostring(err) end
          end
        end
        for _, e in pairs(s.drones) do if e.alive then e.fuel = 1 end end
      end
    end
  end)
  -- 靶场还没好（开服头一会儿雪山图还在生成、训练场区块还在后台建）：记下来，好了自动接着试（不用再点一次；一个人只等一辆，再点换成新点的）
  local testWait = {}   -- [P] = 要试的那一辆
  local function testLater(P, key)
    local first = testWait[P] == nil
    testWait[P] = key
    if not first then return end
    task.spawn(function()
      local t0 = now()
      while now() - t0 < 180 do
        task.wait(0.5)
        if G.P[P.pl] ~= P or not testWait[P] then break end
        local _, w, ok = chooseRM()
        if ok then break end
        if w == "zone" and G.ensureRange then G.ensureRange() end   -- 等雪山图的时候这张图开打了：退回训练场区块（这时候才建）
      end
      local k = testWait[P]
      testWait[P] = nil
      if k and G.P[P.pl] == P and not P.alive and not (G.inMatch and G.inMatch(P)) then
        local _, _, ok = chooseRM()
        if ok then G.ACT.testDrive(P, k) end
      end
    end)
  end
  G.testWaiting = function(P) return testWait[P] end   -- 测试用
  -- 战场这张雪山图要开打一局了（匹配到了）：在这张图上试驾的人回机库——靶道就在两头基地边上，电脑车、出击的人都从那儿出来
  --   （同长按 H 回机库：车、靶车、靶机收走，不算阵亡，马上能再点试驾——那时候这张图在打，退回训练场区块）
  local function testEndBack(P)
    local s = tests[P]
    if not s then return end
    local e, char = s.veh, P.char
    P.char, P.alive, P.vehicle = nil, false, nil   -- 先断开：角色的 Died 不算阵亡（Round.lua onDied 只认 P.char）
    if e and P.remote == e then P.remote = nil end
    P.canDeployAt = now()
    P.dmgLog = {}
    testClean(P)
    if e and e.alive then pcall(G.removeEnt, e) end
    if char and char.Parent then char:Destroy() end
    pcall(function() P.pl.Character = nil end)
    G.msg(P.pl, "info", "tree.testMatch")
    if G.pushOne then G.pushOne(P) end
  end
  G.on("matchFound", function()
    for Q, s in pairs(tests) do
      if s.where == "battle" then G.try("试驾让出雪山图", testEndBack, Q) end
    end
  end)
  G.on("left", function(P) testWait[P] = nil end)
  -- 出车前先把训练场那一片加载好（用户 11-28 夜「然后我能不能提前把训练场的地图加载好再进入啊」「因为我在图内 你不给我加载好 看起来太别扭了」）：
  --   原来点了试驾马上把人放进去——雪山图没烘焙时地形开服以后在后台一块块写（十几二十分钟），客户端也还没收到那一片：人已经在图里了，
  --   周围是一块块垫底的平地，山、坡一块块长出来。现在客户端盖上加载画面（TestLoad.lua「正在加载训练场 N%」），服务器：
  --   ① 要看的那几片（坦克：出生点一圈 1500 格、每辆靶车一小圈；飞机：跑道 / 直升机坪 / 空中出生那一圈、空中靶区一小圈）
  --      排在后台写地形的最前面（World.lua G.terrainWant），写完了再往下走——最多等 PREP_MAX 秒（还没写完的进去以后接着按离人近的先写）
  --   ② 请 Roblox 把出生那一片送到客户端（流式加载）
  --   ③ 出人、出车（go 里坐进车以后发「到了」，客户端看脚下的地形到了再掀开加载画面）
  --   烘焙过的地形（World.bake）开服就全了：①一下就过
  --   12-01 深夜（用户「你改成 我进地图前 先让地图预加载好再进去」）：上面只等了服务器这边的体素。客户端那边远处的地形、石头、石子
  --   是照镜头铺的，镜头还在机库，人进去以后才开始铺——掀开加载画面时身边还是一块块往外长（没导入光滑网格 / 没烘焙时更明显）。现在：
  --   ④ 第一条消息就带上出生的地方（info：cf 镜头摆哪、spd 出来时多快、tok 这一趟的编号、where 试驾 test / 局内出击 battle）——
  --      客户端盖上加载画面、镜头先挪到那里，照镜头铺的东西都铺起来（Client/TestLoad.lua）；这边同时在写体素，两边不互相等
  --   ⑤ 开了 streaming：出生点放一个看不见的小零件当这个人的加载中心（G.streamFocus）——光 RequestStreamAroundAsync 送过去的那一片，
  --      离人（还没出生）太远、StreamOutBehavior 是 Opportunistic，转头就可能被卸掉；出车以后 PREP_FOCUS 秒收掉（那时人已经在那儿了）
  --   ⑥ 写完、送完以后发 "client"、等客户端回 preReady（G.ACT.preReady：它那边都铺好了）再往下走：最多等 CLIENT_MAX 秒；
  --      客户端压根没应声（没开始铺：HELLO_MAX 秒内没回 "start"）就不等。局内出击（下面 deployVeh）也走这一套
  -- 12-03「增加进入地图和测试场的时间 等他加载」：写地形最多 40 秒（原来 25）、等客户端铺好最多 60 秒（原来 30，客户端那边最多等 50 秒）、
  --   加载中心出车以后再留 20 秒（原来 12）；请 Roblox 送那一片最多等 15 秒（原来 8）
  local PREP_MAX, CLIENT_MAX, HELLO_MAX, PREP_FOCUS = 40, 60, 5, 20
  G.ACT.preReady = function(P, tok, what)
    if type(tok) ~= "number" or tok ~= P.prepTok then return end
    if what == "start" then P.preSeen = tok else P.preSeen, P.preReady = tok, tok end
  end
  local function prepArea(P, at, pts, key, opt)
    local pl = P.pl
    opt = opt or {}
    P.prepTok = (P.prepTok or 0) + 1
    local tok = P.prepTok
    P.preSeen, P.preReady = nil, nil
    local info = { tok = tok, cf = (typeof(opt.cf) == "CFrame") and opt.cf or CFrame.new(at), spd = tonumber(opt.spd) or 0, where = opt.where or "test" }
    local function say(k, stage) pcall(G.msg, pl, "testLoad", k, stage, key, info) end
    local function gone()
      return G.P[pl] ~= P or P.alive or (opt.round and (P.match ~= opt.round or G.round.n ~= opt.round
        or (G.round.phase ~= "prep" and G.round.phase ~= "battle")))
    end
    local function hold()
      -- 进局也复用预加载，只有试驾才需要续期。普通出击不能留下试驾中的标记。
      if P.testBusy then P.testBusy = now() end
      if reserved[P] then reserved[P].t = now() end   -- 靶道先占着（30 秒不出车就放开）
      if opt.hold then opt.hold() end
    end
    -- ⑤ 加载中心
    local focus = nil
    if G.streaming and G.streamFocus then
      pcall(function()
        focus = Instance.new("Part")
        focus.Name = "PrepFocus"
        focus.Anchored, focus.CanCollide, focus.CanQuery, focus.CanTouch = true, false, false, false
        focus.Transparency = 1
        focus.Size = Vector3.new(1, 1, 1)
        focus.CFrame = CFrame.new(at)
        focus.Parent = workspace
        G.streamFocus(pl, focus, true)
      end)
    end
    local function unfocus(after)
      local f = focus
      focus = nil
      if not f then return end
      task.delay(after or 0, function()
        pcall(function() G.streamFocus(pl, f, false) end)
        pcall(function() f:Destroy() end)
      end)
    end
    say(0, "terrain")
    local t0 = now()
    if G.terrainWant and G.terrainAreaLeft and pts and #pts > 0 then
      local okW, tok2 = pcall(G.terrainWant, pts, at, PREP_MAX + 5)
      local left = G.terrainAreaLeft(pts)
      local left0 = math.max(1, left)
      while left > 0 and now() - t0 < PREP_MAX do
        say(0.8 * (1 - left / left0), "terrain")
        task.wait(0.25)
        if gone() then break end
        hold()
        left = G.terrainAreaLeft(pts)
      end
      if okW then pcall(G.terrainUnwant, tok2) end
      G.testPrepLeft = left   -- 测试用：进去时还剩几块没写
    end
    if gone() then unfocus() return false end
    say(0.82, "stream")
    if G.streamAround then G.streamAround(pl, at, 15) end
    if gone() then unfocus() return false end
    -- ⑥ 等客户端把出生点一带铺好
    local t1, lastSay = now(), -1
    G.testPrepClient = nil
    while P.preReady ~= tok do
      local w = now() - t1
      if w > CLIENT_MAX or (P.preSeen ~= tok and w > HELLO_MAX) then break end
      if w - lastSay >= 1 then   -- 一秒说一次（客户端刚好没收到上一条、或者 45 秒没消息自己收了加载画面）
        lastSay = w
        say(0.86, "client")
      end
      task.wait(0.1)
      if gone() then unfocus() return false end
      hold()
    end
    G.testPrepClient = (P.preReady == tok) and (now() - t1) or -1   -- 测试用：客户端铺了多久才说好（-1：没等到）
    say(0.94, "spawn")
    G.testPrepT = now() - t0   -- 测试用：等了多久
    unfocus(PREP_FOCUS)
    return true
  end
  G.testPrep = prepArea   -- 武器测试场（Armory.lua）进场前也先把那一片写好、送过来（同一个加载画面）
  -- 进图前客户端的镜头先摆哪（prepArea 的 info.cf）：空中出生的就在出生点、朝机头；地面车 / 直升机在出车的地方后上方、朝车头
  --   （差不多就是坐进去以后追着车的那个镜头：到时候镜头只挪几十格，照镜头铺好的东西不用重铺）
  local function viewCF(pos, dir, aloft)
    dir = (typeof(dir) == "Vector3" and dir.Magnitude > 1e-3) and dir.Unit or Vector3.new(0, 0, -1)
    if aloft then return CFrame.lookAt(pos, pos + dir) end
    local flat = Vector3.new(dir.X, 0, dir.Z)
    flat = (flat.Magnitude > 1e-3) and flat.Unit or Vector3.new(0, 0, -1)
    return CFrame.lookAt(pos - flat * 36 + Vector3.new(0, 14, 0), pos + flat * 80 + Vector3.new(0, 4, 0))
  end
  local function testDriveNow(P, key)
    if P.queued then return end   -- 包括训练场加载完的延迟回调，不能和匹配出击重叠
    local it = type(key) == "string" and TT.byKey[key]
    if not it or P.alive or not G.ACT.deploy then return end
    -- 局内（这一局算他的、准备 / 战斗阶段：机库是局内选车页，Round.lua G.inMatch）不能试驾，同战雷的出击页：TechUI 在局内选车页藏了「试驾」、
    --   科技树也不开，服务器这里也拦——原来只藏了按钮，客户端直接发 testDrive 照样能半路去训练场（试驾不看兵力、出生点：Round.lua deploy 的 P.testDeploy）
    if G.inMatch and G.inMatch(P) then return end
    if now() < (P.canDeployAt or 0) then G.msg(P.pl, "info", "tree.waitDeploy", math.ceil((P.canDeployAt or 0) - now())) return end
    local air = it.branch == "air" or it.branch == "heli"
    local heli = it.branch == "heli"
    local tl, tf = treeLoadOf(P, key)   -- 试驾也按机库里存的挂载、内油（整备；没存过是 nil：第一套预设、满内油）
    -- 有训练场服务器（Places.lua）：传送过去试（带着这一辆，到了自动坐进去）；传不过去就在本服务器试（下面 chooseRM 挑在哪）
    if G.teleport and G.placeFor and G.placeFor("range") then
      local function here()   -- 传送没成功：本服务器的靶场好了就接着试（不用再点一次）
        G.placeTpOffFor = G.placeTpOffFor or {}
        G.placeTpOffFor[P.pl] = true
        G.msg(P.pl, "info", "place.rangeHere")
        local _, where0, ok0 = chooseRM()
        if ok0 then
          if G.P[P.pl] == P and not P.alive then testDriveNow(P, key) end
        else
          if where0 == "zone" and G.ensureRange then G.ensureRange() end
          testLater(P, key)
        end
      end
      if not (G.placeTpOffFor and G.placeTpOffFor[P.pl]) and G.teleport(P, "range", { td = key }, here) then return end
    end
    local rm, where, ready = chooseRM()
    if not ready then   -- 开服头一会儿：雪山图还在生成 / 训练场区块还在后台建——好了自动接着试
      if where == "zone" and G.ensureRange then G.ensureRange() end   -- 战场这张雪山图上正在打一局：这时候才建训练场区块
      G.msg(P.pl, "info", (where == "zone") and "tree.rangeBusy" or "tree.snowBusy")
      testLater(P, key)
      return
    end
    testWait[P] = nil
    if where == "zone" and battleSnow() then G.msg(P.pl, "info", "tree.rangeMatch") end   -- 雪山图上正在打一局：这次在训练场区块试
    local idx = testIndex(P)
    reserved[P] = { i = idx, t = now() }   -- 先占着（见 testIndex）
    -- 出车的地方：车在第 idx 条靶道的射击线上、直升机在直升机坪；固定翼在空中（下面 skyAt），这里的跑道东头只是人先生出来的地方
    --   （无人机的操作员站在旁边跑道南边的地上遥控）
    local spawnAt, spawnDir
    if heli then spawnAt, spawnDir = rm.heliPad(idx)
    elseif air then spawnAt, spawnDir = rm.runwayStart(idx)
    else spawnAt, spawnDir = testSpot(rm, idx) end
    local all = {}   -- 试驾：改装全装上（下面 applyFx）
    for _, m in ipairs(WM.list(it)) do all[m.key] = true end
    local fx = WM.fx(it, all)
    -- 固定翼一律在空中出生（12-01 用户「飞机不是从天上召唤来的 还是在地面上走」；同战场上的空中出生、同战雷的试飞）：
    --   原来摆在训练场跑道东头、自己推油门滑跑起飞，只有估出来满油满弹滑不起来的（轰-6K、B-2）才在空中出来。
    --   现在都在靶区南边朝北进场（下面 skyAt），直升机照旧停在直升机坪上
    local sky = air and not heli
    local d = air and AD.get(it.play)
    local airBase, skyAt, skyV   -- 飞机：空中靶区中心；空中出生的位置、速度
    if air then
      -- 飞机、直升机：靶区在挡弹墙北面（空中靶区，MapRange.AIRTGT），朝北摆靶
      airBase = rm.airTarget()
      -- 空中出生（上面估的跑道上滑不起来 sky、下面摆不到跑道 / 直升机坪上的兜底）：朝北、带 0.8 倍军推最大速度（客户端 Fly.lua 空中出发也按这个）；
      --   固定翼往南退到离靶区中心 RUNIN 秒航程的地方、朝北进场——原来在靶区中心正上方出来：地面靶在正前方 0～1460 格，1200 格高、
      --   600 格 / 秒平飞投炸弹要提前 5000 多格松手，一出来就已经飞过了靶子，轰炸机掉头半径又有好几公里；现在轰-6K 出来九秒多才到投弹点。
      --   直升机照旧在靶区上方 140 格悬停出来
      skyV = heli and 0 or (((d and d.vMil) or 200) * 0.8)
      -- 12-01 夜：出生高度改成海拔 1600 米（4480 格）以后炸弹要落六七秒、往前带出去四五千格——原来的 RUNIN 秒航程只剩不到两秒就到投弹点；
      --   再多退「炸弹落地这段时间飞过的距离」（按出生海拔减靶区地面估），最多退 20000 格
      local fallT = 0
      do
        local AS1 = (not heli) and G.Map.AIR_START or nil
        local drop = AS1 and AS1.alt and (AS1.alt - G.Map.height(airBase.X, airBase.Z)) or 0
        if drop > 1200 then fallT = math.sqrt(2 * drop / math.max(workspace.Gravity, 1)) - math.sqrt(2 * 1200 / math.max(workspace.Gravity, 1)) end
      end
      local b0 = airBase - Vector3.new(0, 0, -1) * math.min(skyV * (RUNIN + fallT), 20000)
      -- 高度：离脚下地面 airSpawnH 格；这张图给了出生海拔的（阿哈加尔 AIR_START.alt：1600 米，12-01 夜用户「在1600米 能够看到全部的景象」）
      --   固定翼按那个海拔出来——四周的沙丘、山都在脚下，一出来整片地形都看得见，也不会平飞着撞上前面的山
      local gy0 = G.Map.height(b0.X, b0.Z)
      local AS0 = (not heli) and G.Map.AIR_START or nil
      skyAt = Vector3.new(b0.X, heli and (gy0 + 140) or math.max(gy0 + (W.airSpawnH or 1200), (AS0 and AS0.alt) or 0), b0.Z)
    end
    -- 先把要看的那几片加载好（见上面 prepArea）：坦克看出生点一圈、每辆靶车那儿；飞机看跑道 / 直升机坪（空中出生的看出生那一圈）、空中靶区
    local view = sky and skyAt or spawnAt
    local pts = { { p = view, rad = 6 } }
    if air then
      table.insert(pts, { p = airBase, rad = 3 })
    else
      local tg = rm.targets and (idx < rm.LANES) and rm.targets(idx % rm.LANES + 1, RANGE)   -- 雪山训练场按地形挑的靶车位置（go 里摆靶车用同一份）
      for _, t in ipairs(tg or {}) do table.insert(pts, { p = t.pos, rad = 2 }) end
    end
    if not prepArea(P, view, pts, key, { cf = viewCF(view, sky and Vector3.new(0, 0, -1) or spawnDir, sky), spd = sky and skyV or 0, where = "test" }) then
      reserved[P] = nil
      if G.P[P.pl] == P and not P.alive then pcall(G.msg, P.pl, "testLoad", 1, "fail") end
      return
    end
    if G.inMatch and G.inMatch(P) then   -- 等的这几秒里排进了一局：不出车
      reserved[P] = nil
      pcall(G.msg, P.pl, "testLoad", 1, "fail")
      return
    end
    local went = false
    local function go()
      went = true
      if not P.alive or not P.char then pcall(G.msg, P.pl, "testLoad", 1, "fail") return end
      testClean(P)
      local s = { P = P, idx = idx, dummies = {}, drones = {}, foe = (P.team == "atk") and "def" or "atk", air = air, rm = rm, where = where }
      if air then s.base, s.dir = airBase, Vector3.new(0, 0, -1) end
      -- 流式加载：先请服务器把出生那一片送过去（人在战场那边出生的，十万格外的地形、零件这时还没到客户端）——空中出生的送空中那一片
      --   （原来一直送跑道东头，离空中出生的地方一万多格）；无人机也一样：画面是无人机那边，操作员被钉在原地（Air.lua seat），不会掉下去
      if G.streamAround then G.streamAround(P.pl, sky and skyAt or spawnAt, 8) end
      if not P.alive or not P.char then pcall(G.msg, P.pl, "testLoad", 1, "fail") return end
      local e
      local aloft = false   -- 在空中出生的（sky、兜底）
      if air then
        local pos = Vector3.new(spawnAt.X, G.Map.height(spawnAt.X, spawnAt.Z) + ((d and d.gearH) or 5), spawnAt.Z)
        if G.spawnAircraft and not sky then
          local okS, ee = pcall(G.spawnAircraft, P.team, it.play, CFrame.lookAt(pos, pos + spawnDir), tl, P, tf)
          if okS then e = ee end
        end
        if not e and G.spawnAircraftAir then   -- 跑道上滑不起来（sky）、摆不到跑道 / 直升机坪上：在空中出来
          e = G.spawnAircraftAir(P.team, it.play, CFrame.lookAt(skyAt, skyAt + s.dir), tl, P, tf, skyV)
          aloft = e ~= nil
        end
      else
        s.base, s.dir = spawnAt, spawnDir
        e = G.spawnGroundVeh(P.team, it.play, CFrame.lookAt(s.base, s.base + s.dir), false, P, nil)
      end
      if not e then reserved[P] = nil pcall(G.msg, P.pl, "testLoad", 1, "fail") return end
      tests[P] = s
      reserved[P] = nil   -- 登记进 tests 了：不用再占
      P.inTest = true
      s.veh = e
      e.testDrive, e.noScore, e.treeKey = true, true, key
      e.model:SetAttribute("TreeKey", key)
      e.model:SetAttribute("TestDrive", true)
      applyFx(e, air, fx, nil)   -- 试驾：改装全装上（all、fx 在上面）
      if G.wtAmmoInit then pcall(G.wtAmmoInit, e, P) end   -- 配弹照他在机库里配的（同战雷的试驾；11-29：BMPT「攻击-T」配的 2 串联 + 2 温压）
      local right = Vector3.new(-s.dir.Z, 0, s.dir.X)
      local function at(fwd, side) return s.base + s.dir * (fwd * M) + right * (side * M) end
      if air then
        local c = s.base
        -- 两架喷气靶机飞在出生高度上下（12-02 测试员：米格-29G 试飞一分多钟雷达一个目标都没有——12-01 起固定翼在 1600 米出生，
        --   靶机还在 450 / 800 米：在机头下面十几度，出了雷达的俯仰范围、又在地杂波里）；直升机靶机照旧贴地（打地面的练手）
        local hS = 0
        if skyAt and not heli then hS = (skyAt.Y - G.Map.height(c.X, c.Z)) / M end
        droneAt(s, 1, c, 1100, math.max(450, hS - 150), 180)
        droneAt(s, 2, c, 1600, math.max(800, hS + 100), 220)
        droneAt(s, 3, at(300, 200), 500, 90, 35, true)
        for i, g in ipairs(AIRGROUND) do
          local p = at(g[1], g[2])
          dummyAt(s, i, Vector3.new(p.X, G.Map.height(p.X, p.Z), p.Z), s.dir, nil)
        end
      else
        -- 雪山训练场：按地形挑好、看得见的位置（同一条靶道挤了两个人的，往旁边挪开的那个照原来的偏移摆，不跟第一个人的靶车摆在一处）
        local tg = rm.targets and (idx < rm.LANES) and rm.targets(idx % rm.LANES + 1, RANGE)
        if tg then
          for _, t in ipairs(tg) do dummyAt(s, t.k, t.pos, -s.dir, t.swing) end
        else
          for i, r in ipairs(RANGE) do
            local p = at(r[1], r[2])
            dummyAt(s, i, Vector3.new(p.X, G.Map.height(p.X, p.Z), p.Z), -s.dir, r[3])
          end
        end
        for i, k in ipairs(SKY) do droneAt(s, i, at(k[1], k[2]), k[3], k[4], k[5], k[6]) end
      end
      P.char:PivotTo(e.root.CFrame * CFrame.new(0, 2, 0))
      if G.ACT.enterVeh then G.ACT.enterVeh(P, e.id) end
      -- 无人机：人拿着平板站着遥控（Air.lua seat 不挪人、把人钉住）——操作员挪到起飞位旁边、跑道南边的草地上（MapRange.runwaySide），面朝跑道：
      --   空中出生的别留在天上（收起平板就掉下来）；在跑道上出生的也别站在起飞位上（上面 PivotTo 到了机身上：飞机滑走以后人还钉在跑道上，
      --   前面几个起飞位的飞机滑跑正好从他身上穿过去）
      if e.def and e.def.drone and P.remote == e and P.char then
        local op = rm.runwaySide(idx) + Vector3.new(0, 3, 0)
        P.char:PivotTo(CFrame.lookAt(op, op + Vector3.new(0, 0, -1)))
      end
      -- 提示在哪出来：固定翼都在空中出发（testOnAir：靶区南边朝北飞）；直升机停在直升机坪上（testOnPad），
      --   直升机坪上摆不下的兜底在空中出来（testInAir）
      local msg = (where ~= "zone") and "tree.testOnSnow" or "tree.testOn"   -- 雪山图上：靶车按地形摆，多在几百米内（SnowRange）
      if air and not heli then msg = "tree.testOnAir"
      elseif aloft then msg = "tree.testInAir"
      elseif heli then msg = "tree.testOnPad" end
      G.msg(P.pl, "info", msg, it.name)
      pcall(G.msg, P.pl, "testLoad", 1, "in")   -- 坐进车了：客户端看脚下的地形到了就掀开加载画面（TestLoad.lua）
    end
    P.testDeploy = true   -- Round.lua deploy：试驾不受出生点 / 准备阶段 / 兵力限制（用户 11-26「训练场目前没发试驾飞机了」）
    -- 人直接生在训练场出车的地方（11-28：训练场开服就建，战场的图还没定、没有出生点时主界面也能试驾；原来先生在战场的基地、再挪过来）
    P.testSpawnCF = CFrame.new(spawnAt + Vector3.new(0, 4, 0))
    -- 客户端 DayNight：试驾一直是白天（用户 11-28 夜「然后训练场改成持续百天吧」）——人先生出来、车后到，这一下也按白天算
    --   （不然夜里出生自动打开夜视仪，坐进车又「天亮了」收起来）；收车时（testClean）去掉，没出成车的 15 秒后不算
    pcall(function() P.pl:SetAttribute("TestDriveAt", workspace:GetServerTimeNow()) end)
    G.ACT.deploy(P, "crew", air and "baseAir" or "base", go)
    P.testDeploy, P.testSpawnCF = nil, nil
    -- 出人没成（deploy 拦下了、掉线）：加载画面别一直盖着
    task.delay(12, function()
      if not went and G.P[P.pl] == P then pcall(G.msg, P.pl, "testLoad", 1, "fail") end
    end)
  end
  -- 同一个人一次只走一趟：雪山图上的靶道第一次用到要按地形现算（SnowRange，会等几帧）、出车 LoadCharacter 也要等——
  --   这中间又点了一下、或者靶场好了自动接着试（testLater）撞上，都不理（不然出两次车、占两条靶道）
  G.ACT.testDrive = function(P, key)
    if P.testBusy and now() - P.testBusy < 10 then return end
    P.testBusy = now()
    local ok, err = pcall(testDriveNow, P, key)
    P.testBusy = nil
    if not ok then error(err, 0) end
  end
  -- 试驾下车 / 在试驾场被打掉：回机库不算阵亡，不用等重生倒计时（战雷：试驾完马上能再试驾、能出击）——
  --   Round 在阵亡时记的 canDeployAt 晚一帧清掉（同一帧里 Round 的阵亡处理可能排在后面）
  G.on("died", function(P)
    if not tests[P] then return end
    task.defer(function()
      testClean(P)
      P.canDeployAt = math.min(P.canDeployAt or 0, now())
    end)
  end)
  G.on("left", function(P) testClean(P) end)

  -- 出击：key 是阵容里的一辆；人还没出生就先按出击把人生出来，生出来以后（Round.lua 的 P.after）摆车、坐进去
  -- 匹配中排队前查（WtMatch.lua ACT.matchJoin）：买下了、在出击阵容里（战斗等级按排着的人定，不在这里拦）
  function G.treeCanQueue(P, key)
    local t = T(P)
    local it = type(key) == "string" and TT.byKey[key]
    if not t or not it then return false end
    if not TT.owned(t, key) then G.msg(P.pl, "bad", "tree.notOwned") return false end
    for _, k in ipairs(G.treeLineup(P)) do if k == key then return true end end
    G.msg(P.pl, "bad", "tree.notInLineup")
    return false
  end
  G.ACT.deployVeh = function(P, key, zone)
    if zone ~= 1 and zone ~= 2 then zone = P.spawnZone end   -- 出击页上选的车场（客户端发来的只认 1 / 2；没发就照上回选的）
    if zone ~= 1 and zone ~= 2 then zone = nil end
    P.spawnZone = zone
    local R0 = G.round
    if not R0 or R0.phase == "end" then return end
    if R0 and R0.phase == "queue" and G.matchOn and G.matchOn() and not P.testDeploy then   -- 还在匹配：先排上（用户 11-26「点开战先匹配」）
      if G.ACT.matchJoin then G.ACT.matchJoin(P, key) end
      return
    end
    local t = T(P)
    local it = type(key) == "string" and TT.byKey[key]
    if not t or not it then return end
    if not TT.owned(t, key) then G.msg(P.pl, "bad", "tree.notOwned") return end
    local inL = false
    for _, k in ipairs(G.treeLineup(P)) do if k == key then inL = true end end
    if not inL then G.msg(P.pl, "bad", "tree.notInLineup") return end
    local air = it.branch == "air" or it.branch == "heli"
    local heli = it.branch == "heli"
    -- 战斗等级：这一局最高能出 BR + brUp（战雷：最多碰到比自己高 1.0 的）
    if it.br > G.treeBrCap() + 0.05 then
      G.msg(P.pl, "bad", "tree.brHigh", TT.brText(it.br), TT.brText(G.treeRoundBr()), TT.brText(G.treeBrCap()))
      return
    end
    local p = padFor(P.team, air, heli, zone)
    if not p then G.msg(P.pl, "bad", "ui.padLocked") return end
    local vid = it.play
    local kind = air and "air" or "veh"
    P.wtKey = key   -- WtMatch 按科技树的键记阵容（借同一型号的两辆算两种）
    local okSp = not G.wtSpawnOk or G.wtSpawnOk(P, vid, kind)
    P.wtKey = nil
    if not okSp then return end
    if R0.phase ~= "prep" and R0.phase ~= "battle" then return end
    local roundId = R0.n
    P.match = roundId
    -- 进图前先加载好（12-01 深夜用户「你改成 我进地图前 先让地图预加载好再进去」）：人还在机库 / 局内选车页（没出生）的时候点了出击——
    --   先走一遍试驾那套 prepArea（上面）：客户端盖上加载画面、镜头先到出车的地方把那一带铺好，这边把那一片的体素写出来、送过去，
    --   客户端说好了才出人出车（下面 covered = 盖着加载画面：出没出成都要告诉客户端一声，不然一直盖着）
    local covered, went = false, false
    local function sayFail()
      if covered and G.P[P.pl] == P then pcall(G.msg, P.pl, "testLoad", 1, "fail") end
    end
    -- 12-13：出车没成、人是这一趟刚生出来的——收回去、回出击页重新点（不算阵亡）。原来人留在基地里、没车，
    --   出击页又只在「没活着」的时候开：卡死在那里（开局自动出击撞上电脑车正占着召唤台就是这样）
    local function backToPick()
      local char = P.char
      P.char, P.alive = nil, false
      P.canDeployAt = now()
      if char and char.Parent then char:Destroy() end
      pcall(function() P.pl.Character = nil end)
      if G.pushOne then G.pushOne(P) end
    end
    local function go(fresh)
      went = true
      if not P.alive or not P.char or P.vehicle then sayFail() return end
      -- 12-13：台是点出击那一下挑的，等加载画面那几秒电脑车从这个台出来了（召唤台上停着车 = 占着）：换一个空着的台；
      --   都占着：等一会儿（电脑车开走），每半秒再挑一次，最多四秒
      if G.padBusy and G.padBusy(p) then
        local tries = 0
        repeat
          local p2 = padFor(P.team, air, heli, zone)
          if p2 and not G.padBusy(p2) then p = p2 break end
          tries += 1
          task.wait(0.5)
          if not P.alive or not P.char or P.vehicle or G.P[P.pl] ~= P then sayFail() return end
        until tries >= 8 or not G.padBusy(p)
      end
      -- 人挪到召唤台边上（召唤台按「人在终端旁边」查），再按召唤台生成、坐进去
      local hrp = P.char:FindFirstChild("HumanoidRootPart")
      if hrp then P.char:PivotTo(CFrame.new(p.term + Vector3.new(0, 3, 0))) end
      P.padT = 0
      P.treeSpawn, P.wtKey = true, key
      local okS, e
      -- 飞机（用户 11-25「召唤飞机就从机场跑道开始 然后自己起飞 包括回跑道降落补给也做出来」）：不再空中出生（原来街机在机场上空、
      --   历史 / 全真退后 1500 格再高一半，C 11-25 ⑫）——停在自己机场的跑道上（Depots.lua runwayPads：顺着跑道、机头朝起飞方向），
      --   起落架放着、发动机慢车，自己推油门滑跑起飞；落回自己的跑道停稳就加油、补弹、维修（Air.lua 落地补给）
      --   挂载、内油按机库里存的（整备；没存过是 nil：Air.lua 按第一套预设、满内油）
      local tl, tf = treeLoadOf(P, key)
      okS, e = pcall(function() return G.padSpawnAt and G.padSpawnAt(P, p, tl, vid, tf) end)
      P.treeSpawn, P.wtKey = nil, nil
      if not okS then warn("[科技树] 出击出错：" .. tostring(e)) e = nil end
      if not e then
        sayFail()
        if fresh then backToPick() end
        return
      end
      -- 挂着核弹出击（用户 11-28 夜「部署要全场响警报」）：全场响警报——对面红色「敌方核轰炸机升空」、自己队琥珀色「我方核轰炸机出动」
      --   （客户端 Nuke.lua nukeBomber）；试驾不算
      if air and AD.loadNuke(tl or AD.presetLoad(AD.get(it.play, key), nil)) then
        e.nukeBomber = true
        G.fx({ k = "nukeBomber", team = P.team, key = key, id = e.id })
        G.nukeBomberN = (G.nukeBomberN or 0) + 1   -- 测试用
      end
      e.treeKey = key
      e.model:SetAttribute("TreeKey", key)   -- 客户端名牌、击杀提示按科技树的名字写（借来的型号也写自己的名字）
      P.treeUsed = P.treeUsed or {}
      P.treeUsed[it.branch] = true
      P.treeUsedKeys = P.treeUsedKeys or {}
      P.treeUsedKeys[key] = true   -- 一局结束这辆车的改装拿研究点
      P.treeCur = key   -- 击杀栏（Round.lua creditDeath）写这一辆的名字
      local tcur = T(P)
      local slot = tcur and slotOf(tcur, it)
      applyFx(e, air, G.treeFx(P, key), WC.fx(slot and crewOf(tcur, it.nat, slot).sk or {}))
      P.char:PivotTo(e.root.CFrame * CFrame.new(0, 2, 0))
      if G.ACT.enterVeh then G.ACT.enterVeh(P, e.id) end
      if P.vehicle ~= e then   -- 没坐上（召唤位上有东西挡着之类）：车留着，人在旁边
        G.msg(P.pl, "info", "tree.walkIn")
      end
      if covered then pcall(G.msg, P.pl, "testLoad", 1, "in") end   -- 坐进车了：客户端掀开加载画面（TestLoad.lua）
    end
    if P.alive and P.char then
      go()
    elseif G.ACT.deploy then
      -- 刚阵亡（车没了）：复活倒计时没到——告诉玩家还要几秒，到点自动出这一辆（原来点了没反应）
      local wait = (P.canDeployAt or 0) - os.clock()
      if wait > 0.05 then
        G.msg(P.pl, "info", "tree.waitDeploy", math.ceil(wait))
        local pending = { round = roundId }
        P.treeQueued = pending
        task.delay(wait + 0.05, function()
          if P.treeQueued ~= pending then return end
          P.treeQueued = nil
          local R = G.round
          if not R or R.n ~= pending.round or (R.phase ~= "prep" and R.phase ~= "battle") then return end
          if P.match == pending.round and not P.alive and G.P[P.pl] == P then G.ACT.deployVeh(P, key, zone) end
        end)
        return
      end
      P.treeQueued = nil
      if P.prepBusy and now() - P.prepBusy < 5 then return end   -- 正盖着加载画面等（又点了一下 / 开局自动出击撞上）：不走第二趟
      if G.padSpawnView and not G.noEnterPrep then
        local okV, pos, dir, spd, aloft = pcall(G.padSpawnView, P, p, vid)
        if okV and typeof(pos) == "Vector3" then
          P.prepBusy = now()
          covered = true
          -- 空中出生的（固定翼：自己一侧后方四万格、海拔一千六百米）脚下没有体素：不等服务器写地形，只等客户端铺远处的
          local pts = aloft and {} or { { p = pos, rad = 6 } }
          local okP, res = pcall(prepArea, P, pos, pts, key, { cf = viewCF(pos, dir, aloft), spd = spd, where = "battle", round = roundId,
            hold = function() P.prepBusy = now() end })
          P.prepBusy = nil
          if not okP then warn("[科技树] 进图前加载出错：" .. tostring(res)) end
          if not (okP and res) then sayFail() return end
        end
      end
      if P.match ~= roundId or G.round.n ~= roundId or G.round.phase == "end" then sayFail() return end
      local function goFresh() return go(true) end
      G.ACT.deploy(P, "crew", air and "baseAir" or "base", goFresh)
      -- 出人没成（阶段过了、出生点关了、兵力打光……Round.lua deploy 拦下了）：加载画面别一直盖着
      if covered and not went and P.after ~= goFresh then sayFail() end
      if covered then
        task.delay(12, function()
          if not went and G.P[P.pl] == P then sayFail() end
        end)
      end
    end
  end
end

return Tech

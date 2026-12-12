--!optimize 2
-- 建国（服务器）——首都（第②步：「长线（存档）首都一直保存；住宅提供人口，工厂、电厂撑经济，离线有少量产出；科技树解锁新装备；
--   赢了带回资金和科技点给首都」）。数和规则在 ReplicatedStorage/CapDefs.lua，这里管：
--   读档 / 存档（DataStore，照 Main/Store.lua 那几条教训：读失败不拿新档盖旧档、一个人同一时间只有一个写在跑、两次写至少隔 7 秒、
--     离开 / 关服马上写最后一次、关服等写完；这台服务器上退出再进用内存里那份）；
--   在线时每秒按产出进账（国库、科技点、银行利息），离线回来按一成补（最多八小时）；
--   客户端的命令（盖、升级、拆、研究、改国名阵营）都在这里验一遍；
--   出征：开局用首都的国名、阵营、装备代际、出征加成（S.capFor）；打完按难度和战绩把资金、科技点记回首都（S.capAfterMatch）
local Capital = {}

function Capital.init(S)
  local D = S.D
  local RS = game:GetService("ReplicatedStorage")
  local Players = game:GetService("Players")
  local DSS = game:GetService("DataStoreService")
  local Http = game:GetService("HttpService")
  local RunService = game:GetService("RunService")
  local CD = require(RS:WaitForChild("CapDefs"))
  S.CD = CD
  local floor, max, min = math.floor, math.max, math.min
  local GAP, AUTO, CLOSE_WAIT = 7, 60, 25

  local folder = RS:WaitForChild("RtsRemotes")
  local R = folder:FindFirstChild("Cap")
  if not R then
    R = Instance.new("RemoteEvent")
    R.Name = "Cap"
    R.Parent = folder
  end
  S.R.Cap = R

  local store, storeErr = nil, nil
  do
    local ok, err = pcall(function() store = DSS:GetDataStore(CD.STORE) end)
    if not ok then store, storeErr = nil, tostring(err) end
  end
  local studio = false
  pcall(function() studio = RunService:IsStudio() end)

  local P = {}      -- [Player] = { cap 首都、canSave 能不能存、rates 产出、rev 存档版本、offline 离线补的（推一次就清）、tokens 限流、leaving }
  S.capP = P
  local memo = {}   -- [UserId] = { cap, ok, rev }：这台服务器上刚退出的那份（最后一次写可能还在路上）
  local W = {}      -- [Player] = { busy, dirty, final, last, js }：写手
  local function now() return os.time() end
  local function keyOf(pl) return "u" .. pl.UserId end
  local warned = false
  local function warnOff(why)
    if warned then return end
    warned = true
    warn("[首都] 读不到存档，这一次存不了档：" .. tostring(why))
    warn("[首都] 这一次的首都只留在内存里（这台服务器上退出再进还在）；DataStore 里原来的档不动（不会被新档盖掉）")
    if studio then
      warn("[首都] Studio 里要存档：先「文件 → 发布到 Roblox」，再「主页 → 游戏设置 → 安全」打开「允许 Studio 访问 API 服务」，然后重新开始测试")
    end
  end

  ---------------------------------------------------------------- 档的整理

  -- JSON 来回一趟：存进去的一定是能存的（没有函数、NaN），也顺便深拷贝
  local function snap(c)
    local ok, js = pcall(function() return Http:JSONEncode(c) end)
    if not ok then return nil, nil end
    local ok2, t = pcall(function() return Http:JSONDecode(js) end)
    if not ok2 then return nil, nil end
    return t, js
  end
  local function num(v, dflt)
    v = tonumber(v)
    if not v or v ~= v or v == math.huge or v == -math.huge then return dflt end
    return v
  end
  -- 读来的档：只留认得的、范围对的；建筑一座座验（在地块里、不重叠、国家大厦只有一座）；认不得的字段原样留着
  -- 第八十七包：设置（总音量、移轴景深、阴影、屏幕边缘平移、界面大小）存在首都存档里，换设备、换服务器都在
  local UI_SIZES = { 0.85, 1, 1.15 }
  local function cleanPrefs(t)
    t = (type(t) == "table") and t or {}
    local ui = num(t.ui, 1)
    local best, bd = 1, 9
    for _, v in ipairs(UI_SIZES) do
      if math.abs(v - ui) < bd then best, bd = v, math.abs(v - ui) end
    end
    return {
      vol = math.clamp(floor(num(t.vol, 1) * 20 + 0.5) / 20, 0, 1),
      dof = t.dof ~= false, shadow = t.shadow ~= false, edge = t.edge ~= false, ui = best,
    }
  end
  S.capCleanPrefs = cleanPrefs
  local function clean(d)
    if type(d) ~= "table" then return nil end
    local c = CD.fresh(now())
    c.blds, c.nid = {}, 1
    c.name = (type(d.name) == "string") and string.sub(d.name, 1, 80) or ""
    c.camp = (d.camp == "east") and "east" or "west"
    c.camo = math.clamp(floor(num(d.camo, 1)), 1, #D.CAMO)
    c.color = math.clamp(floor(num(d.color, 1)), 1, #D.NATION_COLORS)
    c.funds = max(0, num(d.funds, CD.START_FUNDS))
    c.tp = max(0, num(d.tp, 0))
    c.t = num(d.t, now())
    c.made = num(d.made, now())
    c.prefs = cleanPrefs(d.prefs)
    local st = (type(d.st) == "table") and d.st or {}
    c.st = { games = max(0, floor(num(st.games, 0))), wins = max(0, floor(num(st.wins, 0))) }
    c.tech = {}
    if type(d.tech) == "table" then
      for k, v in pairs(d.tech) do
        if type(k) == "string" and CD.T[k] and v == true then c.tech[k] = true end
      end
    end
    local occ, maxId, palace = {}, 0, false
    if type(d.blds) == "table" then
      for _, b in ipairs(d.blds) do
        local def = type(b) == "table" and CD.B[b.k]
        if def then
          local i, j, id = floor(num(b.i, -99)), floor(num(b.j, -99)), floor(num(b.id, 0))
          local ok = id > 0 and CD.inPlot(i, j) and CD.inPlot(i + def.w - 1, j + def.d - 1) and not (b.k == "palace" and palace)
          if ok then
            for jj = j, j + def.d - 1 do
              for ii = i, i + def.w - 1 do
                if occ[jj * CD.N + ii + 1] then ok = false end
              end
            end
          end
          if ok then
            for jj = j, j + def.d - 1 do
              for ii = i, i + def.w - 1 do occ[jj * CD.N + ii + 1] = true end
            end
            c.blds[#c.blds + 1] = { id = id, k = b.k, i = i, j = j, lv = math.clamp(floor(num(b.lv, 1)), 1, CD.LV_MAX) }
            maxId = max(maxId, id)
            if b.k == "palace" then palace = true end
          end
        end
      end
    end
    c.nid = max(maxId + 1, floor(num(d.nid, 1)))
    if not palace then
      table.insert(c.blds, 1, { id = c.nid, k = "palace", i = CD.PALACE_IJ[1], j = CD.PALACE_IJ[2], lv = 1 })
      c.nid += 1
    end
    for k, v in pairs(d) do
      if type(k) == "string" and k ~= "rev" and c[k] == nil then c[k] = v end
    end
    return c
  end
  S.capClean = clean   -- 测试用

  ---------------------------------------------------------------- 写

  local function writeOnce(pl, p, data)
    local ok, err = pcall(function()
      store:UpdateAsync(keyOf(pl), function(old)
        local orev = (type(old) == "table" and tonumber(old.rev)) or 0
        if orev > (p.rev or 0) then
          warn("[首都] " .. tostring(pl.Name) .. "：存档在别的服务器上后来又写过，这里的为准")
        end
        data.rev = max(orev, p.rev or 0) + 1
        return data
      end)
    end)
    if ok then p.rev = data.rev end
    return ok, err
  end
  local function writer(pl, p)
    local s = W[pl]
    if not s or s.busy then return end
    s.busy = true
    local fails = 0
    while s.dirty and p.cap and p.canSave and store do
      while not s.final and os.clock() - s.last < GAP do task.wait(0.25) end
      s.dirty = false
      local data, js = snap(p.cap)
      if not data then
        warn("[首都] " .. tostring(pl.Name) .. " 的首都转不成 JSON，这次没写")
        break
      end
      if js ~= s.js then
        s.last = os.clock()
        local ok, err = writeOnce(pl, p, data)
        if ok then
          s.js, fails = js, 0
          if s.final and memo[pl.UserId] then memo[pl.UserId].rev = p.rev end
        else
          fails += 1
          s.dirty = true
          if fails == 1 then warn("[首都] " .. tostring(pl.Name) .. " 的首都没存进去（" .. tostring(err) .. "），过一会儿再试") end
          if fails >= 3 then break end
          if s.final then task.wait(1) end
        end
      end
    end
    s.busy = false
    if p.leaving and not s.dirty then W[pl] = nil end
  end
  -- 要存（改了东西都调；马上返回）；final = 离开 / 关服：不等间隔，并在内存里留一份
  local function save(pl, final)
    local p = P[pl]
    if not p or not p.cap then return end
    if final then
      local c = snap(p.cap)
      if c then memo[pl.UserId] = { cap = c, ok = p.canSave == true, rev = p.rev or 0 } end
    end
    if not (store and p.canSave) then return end
    local s = W[pl]
    if not s then
      s = { last = -1e9 }
      W[pl] = s
    end
    s.dirty = true
    if final then s.final = true end
    if not s.busy then task.spawn(writer, pl, p) end
  end
  S.capSave = save

  ---------------------------------------------------------------- 推给客户端

  local function stateOf(p)
    local c = p.cap
    return {
      name = c.name, camp = c.camp, camo = c.camo, color = c.color, funds = floor(c.funds), tp = c.tp, blds = c.blds, tech = c.tech, st = c.st,
      rates = p.rates, perks = CD.perksOf(c), gen = CD.gensOf(c), save = p.canSave == true, offline = p.offline,
      prefs = c.prefs or cleanPrefs(nil),
    }
  end
  local function push(pl, light)
    local p = P[pl]
    if not p or not p.cap then return end
    if light then
      R:FireClient(pl, { light = true, funds = floor(p.cap.funds), tp = p.cap.tp, rates = p.rates })
    else
      R:FireClient(pl, stateOf(p))
      p.offline = nil   -- 离线补的只说一次
    end
  end
  S.capPush = push
  local function changed(pl, p)
    p.rates = CD.rates(p.cap)
    push(pl)
    save(pl)
  end

  ---------------------------------------------------------------- 读

  local function load(pl)
    local p = { tokens = 12, tokT = os.clock(), loading = true }
    P[pl] = p
    local raw, ok, err = nil, false, storeErr or "拿不到 DataStore"
    if store then
      for i = 1, 3 do
        local okA, r = pcall(function() return store:GetAsync(keyOf(pl)) end)
        if okA then
          ok, raw = true, r
          break
        end
        err = tostring(r)
        if i < 3 then task.wait(i) end
      end
    end
    if P[pl] ~= p then return end   -- 读的时候人走了
    if ok and raw ~= nil and type(raw) ~= "table" then ok, err = false, "存档格式不对（" .. typeof(raw) .. "）" end
    local m = memo[pl.UserId]
    local cap
    if ok then
      cap = (raw and clean(raw)) or CD.fresh(now())
      p.rev = (raw and tonumber(raw.rev)) or 0
      if m and m.ok and (m.rev or 0) >= p.rev then
        cap, p.rev = clean(m.cap) or cap, m.rev or 0   -- 这台服务器上刚退出的那份更新
      end
    else
      cap = (m and clean(m.cap)) or CD.fresh(now())
      p.rev = (m and m.rev) or 0
      warnOff(err)
    end
    -- 离线产出：按离开前的产出的一成补，最多八小时
    local away = now() - num(cap.t, now())
    if away > 60 then
      local sec = min(away, CD.OFFLINE_CAP)
      local r = CD.rates(cap)
      local f = r.income / 60 * sec * CD.OFFLINE_RATE
      local tp = r.tpH / 3600 * sec * CD.OFFLINE_RATE
      cap.funds += f
      cap.tp += tp
      p.offline = { sec = away, funds = floor(f), tp = floor(tp * 10) / 10 }
    end
    cap.t = now()
    p.cap = cap
    p.canSave = ok and store ~= nil
    p.rates = CD.rates(cap)
    p.loading = false
    push(pl)
    save(pl)
  end
  S.capLoad = load   -- 测试用
  S.capRaw = function(pl) return P[pl] and P[pl].cap or nil end   -- 测试用（第八十七包：看设置存没存）

  ---------------------------------------------------------------- 命令

  local function find(c, id)
    id = tonumber(id)
    for idx, b in ipairs(c.blds) do
      if b.id == id then return b, idx end
    end
    return nil
  end
  local function palaceLv(c)
    for _, b in ipairs(c.blds) do
      if b.k == "palace" then return b.lv or 1 end
    end
    return 1
  end
  -- 每个命令返回：不行的原因（字符串，客户端显示）, 改了没有
  local CMD = {}
  CMD.build = function(pl, p, key, i, j)
    local c = p.cap
    key = tostring(key)
    i, j = floor(num(i, -1)), floor(num(j, -1))
    local def = CD.B[key]
    if not def or def.fixed then return "bad" end
    if not CD.bldUnlocked(c, key) then return "locked" end
    if #c.blds >= CD.MAX_BLDS then return "full" end
    local ok, why = CD.canPlace(c, key, i, j)
    if not ok then return why end
    if c.funds < def.cost then return "funds" end
    c.funds -= def.cost
    c.blds[#c.blds + 1] = { id = c.nid, k = key, i = i, j = j, lv = 1 }
    c.nid += 1
    return nil, true
  end
  CMD.upgrade = function(pl, p, id)
    local c = p.cap
    local b = find(c, id)
    if not b then return "bad" end
    if (b.lv or 1) >= CD.LV_MAX then return "max" end
    if b.k ~= "palace" and (b.lv or 1) >= palaceLv(c) then return "palace" end
    local cost = CD.upCost(b.k, b.lv or 1)
    if not cost then return "max" end
    if c.funds < cost then return "funds" end
    c.funds -= cost
    b.lv = (b.lv or 1) + 1
    return nil, true
  end
  CMD.demolish = function(pl, p, id)
    local c = p.cap
    local b, idx = find(c, id)
    if not b or CD.B[b.k].fixed then return "bad" end
    c.funds += CD.refund(b.k, b.lv or 1)
    table.remove(c.blds, idx)
    return nil, true
  end
  CMD.research = function(pl, p, tk)
    local c = p.cap
    tk = tostring(tk)
    local ok, why = CD.techOk(c, tk)
    if not ok then return why end
    local t = CD.T[tk]
    c.tp -= t.tp
    c.funds -= t.cost
    c.tech[tk] = true
    return nil, true
  end
  CMD.nation = function(pl, p, cfg)
    if type(cfg) ~= "table" then return "bad" end
    local c = p.cap
    c.camp = (cfg.camp == "east") and "east" or "west"
    c.camo = math.clamp(floor(num(cfg.camo, c.camo)), 1, #D.CAMO)
    c.color = math.clamp(floor(num(cfg.color, c.color)), 1, #D.NATION_COLORS)
    local name = S.filterName and S.filterName(pl, cfg.name) or nil
    if name then
      c.name = name
    elseif c.name == "" then
      c.name = (c.camp == "west") and "西岭共和国" or "东原联邦"
    end
    return nil, true
  end
  -- 第八十七包：设置——客户端自己已经用上了，这里只记下来存档（不再整份推回去，首都不用重拼）
  CMD.prefs = function(pl, p, t)
    p.cap.prefs = cleanPrefs(t)
    save(pl)
    return nil, false
  end
  S.capCMD = CMD

  R.OnServerEvent:Connect(function(pl, op, a, b, c)
    local p = P[pl]
    if type(op) ~= "string" or not p or not p.cap then return end
    local t = os.clock()
    p.tokens = min(12, p.tokens + (t - p.tokT) * 8)
    p.tokT = t
    if p.tokens < 1 then return end
    p.tokens -= 1
    local f = CMD[op]
    if not f then return end
    local ok, why, did = pcall(f, pl, p, a, b, c)
    if not ok then
      if S.report then S.report("首都命令 " .. op, why) end
      return
    end
    if did then changed(pl, p) end
    if why then R:FireClient(pl, { msg = why, op = op }) end
  end)

  ---------------------------------------------------------------- 出征、打完

  -- 开一局时：这个人的首都给的东西（没读完档就是 nil：照大厅里填的开，没有加成）
  function S.capFor(pl)
    local p = pl and P[pl]
    if not p or not p.cap then return nil end
    local c = p.cap
    return { name = c.name, camp = c.camp, camo = c.camo, color = c.color, gen = CD.gensOf(c), perks = CD.perksOf(c) }
  end
  -- 打完：每个打的人按对手的难度、赢没赢、战绩记奖励，存档，结算页上写
  function S.capAfterMatch()
    for _, n in pairs(S.nations or {}) do
      local pl = n.human
      local p = pl and P[pl]
      if p and p.cap and not n.rewarded then
        n.rewarded = true
        local won = S.winner ~= nil and S.winner == n.team
        local levels, allies = {}, 0
        for _, o in pairs(S.nations) do
          if o.ai then
            if o.team ~= n.team then levels[#levels + 1] = o.ai.level or "normal" else allies += 1 end
          elseif o.human and o.team ~= n.team then
            levels[#levels + 1] = "hard"   -- 第八十四包：打真人按困难的电脑给
          end
        end
        local f, tp = CD.reward(levels, won, n.stats, S.t, allies)
        local c = p.cap
        c.funds += f
        c.tp += tp
        c.st.games += 1
        if won then c.st.wins += 1 end
        local np = S.pinfo and S.pinfo(pl)
        if np then np.reward = { won = won, funds = f, tp = tp } end
        changed(pl, p)
      end
    end
  end
  local prevOver = S.onMatchOver
  S.onMatchOver = function(w)
    local ok, err = pcall(S.capAfterMatch)
    if not ok and S.report then S.report("首都奖励", err) end
    if prevOver then prevOver(w) end
  end

  ---------------------------------------------------------------- 每秒进账、定时存、进出

  task.spawn(function()
    local last = os.clock()
    local acc, saveAcc = 0, 0
    while true do
      task.wait(1)
      local t = os.clock()
      local dt = math.clamp(t - last, 0, 10)
      last = t
      acc += dt
      saveAcc += dt
      for _, p in pairs(P) do
        local c = p.cap
        if c and p.rates then
          local r = p.rates
          local bank = min(r.bankCap / 3600 * dt, c.funds * r.bankR / 3600 * dt)
          c.funds += r.income / 60 * dt + bank
          c.tp += r.tpH / 3600 * dt
          c.t = now()
        end
      end
      if acc >= 2 then
        acc = 0
        for pl, p in pairs(P) do
          if p.cap and not p.leaving then push(pl, true) end
        end
      end
      if saveAcc >= AUTO then
        saveAcc = 0
        for pl, p in pairs(P) do
          if p.cap and not p.leaving then save(pl) end
        end
      end
    end
  end)

  Players.PlayerAdded:Connect(function(pl) task.spawn(load, pl) end)
  for _, pl in ipairs(Players:GetPlayers()) do
    if not P[pl] then task.spawn(load, pl) end
  end
  Players.PlayerRemoving:Connect(function(pl)
    local p = P[pl]
    if not p then return end
    p.leaving = true
    save(pl, true)
    P[pl] = nil
  end)
  -- 关服：每个人马上写最后一次，等写完（最多 25 秒）
  pcall(function()
    game:BindToClose(function()
      for pl, p in pairs(P) do
        p.leaving = true
        save(pl, true)
      end
      local t0 = os.clock()
      while os.clock() - t0 < CLOSE_WAIT do
        local busy = false
        for _, s in pairs(W) do
          if s.busy then busy = true break end
        end
        if not busy then break end
        task.wait(0.2)
      end
    end)
  end)
end

return Capital

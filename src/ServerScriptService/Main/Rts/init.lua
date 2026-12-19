--!optimize 2
-- 建国（沙盘指挥，用户 12-07「直接给我改成红警那样的……全部都是建造自己的国家的一个游戏」）——服务器入口。设计见 docs/rts_design.md
--   Main/init.server.lua 开头看到 Config.Mode == "rts"（Workspace 属性 GameMode 可以改）就交到这里，原来的载具对战模块不加载。
--   子模块都往同一个上下文 S 上挂函数：Sim 一局的状态 · Path 寻路 · Unit 单位行为 · Combat 开火伤害 · Econ 经济生产 · AI 电脑 · Net 同步 ·
--   Capital 每个玩家的首都（存档、产出、科技树、出征加成、战后奖励，第②步）
local Rts = {}

function Rts.init(G)
  local RS = game:GetService("ReplicatedStorage")
  local RunService = game:GetService("RunService")
  local Players = game:GetService("Players")
  local D = require(RS:WaitForChild("RtsDefs"))
  local RM = require(RS:WaitForChild("RtsMap"))
  local S = { G = G, D = D, RM = RM }
  G.rts = S
  Players.CharacterAutoLoads = false   -- 没有小人：只有指挥的镜头
  -- 地点文件里原来载具对战的沙漠地形（烘焙过的）清掉：沙盘的地形是每个客户端自己按种子写的，服务器这边留着只会白白下发给每个进来的人
  pcall(function() workspace.Terrain:Clear() end)
  -- 出错：输出窗口一条、客户端屏幕上方一行红字（同一个错只报一次）
  local seen, nErr = {}, 0
  function S.report(where, err)
    local first = string.match(tostring(err), "^[^\n]*") or tostring(err)
    local key = tostring(where) .. first
    if seen[key] then return end
    seen[key] = true
    nErr += 1
    warn("[建国] " .. tostring(where) .. "：" .. tostring(err))
    if S.R and S.R.Fx and nErr <= 8 then
      pcall(function() S.R.Fx:FireAllClients({ { k = "err", m = string.sub(tostring(where) .. "：" .. first, 1, 240) } }) end)
    end
  end
  G.reportError = G.reportError or S.report

  -- 用户在 Studio 里导入的原模型（车、飞机……放在 Workspace 里的 V_ / A_ 开头的网格）：照旧收进 ReplicatedStorage.Imported（Main/Imports.lua）——
  --   客户端拼车、飞机时有原模型就用原模型；不收的话它们就那样堆在 Workspace 里、出现在沙盘上
  do
    local ok, err = pcall(function() require(script.Parent:WaitForChild("Imports")).init(G) end)
    if not ok then warn("[建国] 收导入的模型出错：" .. tostring(err)) end
  end

  -- 原来那张图上放在 Workspace 里的东西（烘焙的远景替身、基地的零件……）也收掉：沙盘上不该出现
  for _, ch in ipairs(workspace:GetChildren()) do
    if not ch:IsA("Terrain") and not ch:IsA("Camera") and ch.Name ~= "RtsWorld" then
      local keep = ch:IsA("Script") or ch:IsA("LocalScript") or ch:IsA("ModuleScript")
      if not keep and (ch:IsA("Model") or ch:IsA("Folder") or ch:IsA("BasePart")) and not ch:FindFirstChildWhichIsA("Script", true) then
        -- 导入的原模型（V_ / A_ …开头的网格）Imports 已经收走了；剩下的是旧地图的东西
        pcall(function() ch.Parent = game:GetService("ServerStorage") end)
      end
    end
  end

  for _, name in ipairs({ "Sim", "Path", "Unit", "Combat", "Econ", "AI", "Net", "Capital" }) do
    local ok, err = pcall(function() require(script:WaitForChild(name)).init(S) end)
    if not ok then warn("[建国] 模块 " .. name .. " 初始化出错：" .. tostring(err)) end
  end

  ---------------------------------------------------------------- 建国开战（大厅里点「开战」）

  local function filtered(pl, text)
    text = tostring(text or "")
    text = string.gsub(text, "[%c]", "")
    if utf8.len(text) == nil then return nil end
    if utf8.len(text) > 12 then
      local cut = utf8.offset(text, 13)
      text = string.sub(text, 1, cut - 1)
    end
    if text == "" then return nil end
    -- 玩家自己打的字给别人看之前要过 Roblox 的文字过滤；过滤不了（服务挂了）就不用它（没有这个服务的环境——模拟器——照原样）
    local okS, TS = pcall(function() return game:GetService("TextService") end)
    if okS and TS and pl then
      local ok, res = pcall(function()
        return TS:FilterStringAsync(text, pl.UserId):GetNonChatStringForBroadcastAsync()
      end)
      if ok and type(res) == "string" then return res end
      return nil
    end
    return text
  end
  S.filterName = filtered

  ---------------------------------------------------------------- 组队（第八十四包：同一个服务器里的人一起打）
  -- 原来一个服务器同时一局、只有点「开战」的那一个人在打，别人在首都观战。现在：
  --   房主（在首都点「出征」、开着出征窗的人）开一个房间；别人在首都顶上看见「某某在组一局」，点「加入盟友 / 加入对手」进来，
  --   房主在出征窗里能换他们的边、请出去；开战时房间里的人都进这一局（各用自己首都的国名、阵营、迷彩、国色、装备代际、出征加成）。
  --   一局最多四国（真人优先：放不下先去掉电脑对手、再去掉电脑盟友，对面至少留一国）；
  --   房主关了出征窗、走了、五分钟没开战，房间散；队员走了从名单上去掉；打到一半有人掉线，他的国家交给电脑（Net.lua）
  local ROOM_MAX, ROOM_TTL = 4, 300
  S.room = nil
  local function plName(pl)
    local ok, n = pcall(function() return pl.DisplayName end)
    if ok and type(n) == "string" and n ~= "" then return n end
    return pl and tostring(pl.Name) or "?"
  end
  local function roomAlive()
    local r = S.room
    if not r then return nil end
    if not r.host or not r.host.Parent or os.clock() - r.t > ROOM_TTL or S.phase == "play" then
      S.room = nil
      return nil
    end
    return r
  end
  local function memberOf(r, pl)
    for i, m in ipairs(r.members) do
      if m.pl == pl then return i, m end
    end
    return nil, nil
  end
  -- 发给客户端的房间（放在 Match 里）：房主、队员（名字、国名、哪边）
  function S.roomInfo()
    local r = roomAlive()
    if not r then return nil end
    local hc = S.capFor and S.capFor(r.host) or nil
    local list = {}
    for _, m in ipairs(r.members) do
      local mc = S.capFor and S.capFor(m.pl) or nil
      list[#list + 1] = { uid = m.pl.UserId, name = plName(m.pl), nation = mc and mc.name or "", side = m.side }
    end
    return { host = r.host.UserId, hostName = plName(r.host), hostNation = hc and hc.name or "", members = list, max = ROOM_MAX }
  end
  function S.roomDrop(pl)
    local r = S.room
    if not r then return end
    if r.host == pl then
      S.room = nil
      S.pushMatch()
      return
    end
    local i = memberOf(r, pl)
    if i then
      table.remove(r.members, i)
      S.pushMatch()
    end
  end
  local CMD = S.CMD or {}
  for _, op in ipairs({ "roomOpen", "roomClose", "roomJoin", "roomLeave", "roomSide" }) do
    if S.LOBBY_OPS then S.LOBBY_OPS[op] = true end
  end
  -- 房主开（打开出征窗）；已经开着就续上五分钟
  CMD.roomOpen = function(_, _, _, _, _, pl)
    if S.phase == "play" then return end
    local r = roomAlive()
    if r and r.host ~= pl then return end   -- 别人在组：只能加入
    if r then
      r.t = os.clock()
    else
      -- 自己在别人的房间里（那个房间已经散了才走得到这里）：不用管
      S.room = { host = pl, members = {}, t = os.clock() }
    end
    S.pushMatch()
  end
  CMD.roomClose = function(_, _, _, _, _, pl)
    local r = S.room
    if r and r.host == pl then
      S.room = nil
      S.pushMatch()
    end
  end
  -- 加入：side = "ally"（房主那边）/ "enemy"（对面）；已经在里面就换边
  CMD.roomJoin = function(_, side, _, _, _, pl)
    local r = roomAlive()
    if not r or r.host == pl or S.phase == "play" then return end
    side = (side == "enemy") and "enemy" or "ally"
    local _, m = memberOf(r, pl)
    if m then
      m.side = side
    else
      if 1 + #r.members >= ROOM_MAX then return end
      r.members[#r.members + 1] = { pl = pl, side = side }
    end
    S.pushMatch()
  end
  CMD.roomLeave = function(_, _, _, _, _, pl)
    local r = S.room
    if not r then return end
    local i = memberOf(r, pl)
    if i then
      table.remove(r.members, i)
      S.pushMatch()
    end
  end
  -- 房主管队员：side = "ally" / "enemy" 换边，"kick" 请出去
  CMD.roomSide = function(_, uid, side, _, _, pl)
    local r = roomAlive()
    if not r or r.host ~= pl then return end
    uid = tonumber(uid)
    for i, m in ipairs(r.members) do
      if m.pl.UserId == uid then
        if side == "kick" then table.remove(r.members, i) else m.side = (side == "enemy") and "enemy" or "ally" end
        break
      end
    end
    S.pushMatch()
  end

  -- cfg = { camp = "west" / "east", name, camo, color, enemies = { { persona, level } ... }（1～3 个）, allies = { ... }（0～2 个）, clock, seed }
  --   开的人（房主）和房间里的人：首都读完了的话国名、阵营、迷彩、国色用首都的（大厅里填的不算），再加首都的装备代际和出征加成。
  --   两边：A = 房主、加入盟友的人、电脑盟友；B = 加入对手的人、电脑对手（team 用 "A" / "B"，阵营只管装备和建筑的样子）
  function S.startFromLobby(pl, cfg)
    local r = roomAlive()
    if r and r.host ~= pl then return end   -- 别人在组队：等他开战（或者加入）
    local members = r and r.members or {}
    S.room = nil
    local cap = S.capFor and S.capFor(pl) or nil
    if cap then
      cfg.camp, cfg.camo, cfg.color = cap.camp, cap.camo, cap.color
    end
    local camp = (cfg.camp == "east") and "east" or "west"
    local other = D.otherCamp(camp)
    local function pickIdx(v, n, dflt)
      v = tonumber(v)
      if v and v >= 1 and v <= n then return math.floor(v) end
      return dflt
    end
    local rng = Random.new(os.time() % 100000)
    -- 真人：A 边房主 + 加入盟友的，B 边加入对手的（掉线的不算）
    local humansA, humansB = { pl }, {}
    for _, m in ipairs(members) do
      if m.pl and m.pl.Parent and m.pl ~= pl then
        if m.side == "enemy" then humansB[#humansB + 1] = m.pl else humansA[#humansA + 1] = m.pl end
      end
    end
    -- 电脑：大厅里配的（对手 1～3、盟友 0～2）
    local enemies = (type(cfg.enemies) == "table") and table.clone(cfg.enemies) or { { persona = "rush", level = "normal" } }
    local allies = (type(cfg.allies) == "table") and table.clone(cfg.allies) or {}
    while #enemies > 3 do table.remove(enemies) end
    while #allies > 2 do table.remove(allies) end
    -- 一局最多四国、每边最多三国：真人优先，先去掉电脑对手（对面没有真人时至少留一个）、再去掉电脑盟友
    local function total() return #humansA + #allies + #humansB + #enemies end
    while total() > ROOM_MAX or #humansB + #enemies > 3 do
      if #enemies > ((#humansB == 0) and 1 or 0) then table.remove(enemies)
      elseif #allies > 0 then table.remove(allies)
      else break end
    end
    while #humansA + #allies > 3 and #allies > 0 do table.remove(allies) end
    if #humansB + #enemies == 0 then enemies = { { persona = "rush", level = "normal" } } end
    -- 出生点：A 边 1（西北）、4（西南）、再不够用 3；B 边 2（东南）、3（东北）、4
    local used = {}
    local function takeStart(order)
      for _, s0 in ipairs(order) do
        if not used[s0] then used[s0] = true return s0 end
      end
      return 1
    end
    local names = table.clone(D.AI_NAMES)
    local function takeName()
      if #names == 0 then return "?" end
      return table.remove(names, rng:NextInteger(1, #names))
    end
    local usedColor = {}
    local function takeColor(want)
      want = pickIdx(want, #D.NATION_COLORS, nil)
      if want and not usedColor[want] then usedColor[want] = true return want end
      for c = 1, #D.NATION_COLORS do
        if not usedColor[c] then usedColor[c] = true return c end
      end
      return 1
    end
    local function aiCfg(a)
      local persona = (type(a) == "table" and D.PERSONA[a.persona or ""]) and a.persona or D.PERSONA_ORDER[rng:NextInteger(1, #D.PERSONA_ORDER)]
      local level = (type(a) == "table" and D.LEVEL[a.level or ""]) and a.level or "normal"
      return { persona = persona, level = level }
    end
    -- 电脑的装备代际按难度（简单、普通一代，困难二代，残酷三代）
    local function aiGen(ai)
      local g = (D.LEVEL[ai.level] and D.LEVEL[ai.level].gen) or 1
      return { mbt = g, ifv = g, spaa = g, heli = g, jet = g }
    end
    local nations, humanNid = {}, {}
    local function addHuman(who, team, dfltCamp)
      local c = S.capFor and S.capFor(who) or nil
      local hc = (c and (c.camp == "east" or c.camp == "west")) and c.camp or dfltCamp
      local nm = (c and c.name ~= "" and c.name) or ((who == pl) and filtered(pl, cfg.name)) or nil
      nations[#nations + 1] = {
        name = nm or ((hc == "west") and "西岭共和国" or "东原联邦"), camp = hc,
        camo = pickIdx(c and c.camo or ((who == pl) and cfg.camo or nil), #D.CAMO, D.CAMPS[hc].camo),
        color = takeColor(c and c.color or ((who == pl) and cfg.color or nil)),
        human = who, pname = plName(who), team = team, gen = c and c.gen or nil, perks = c and c.perks or nil,
        start = takeStart((team == "A") and { 1, 4, 3 } or { 2, 3, 4 }),
      }
      humanNid[who] = #nations
    end
    for _, who in ipairs(humansA) do addHuman(who, "A", camp) end
    for i = 1, #allies do
      local ai = aiCfg(allies[i])
      nations[#nations + 1] = { name = takeName(), camp = camp, camo = (pickIdx(cfg.camo, #D.CAMO, D.CAMPS[camp].camo) % #D.CAMO) + 1, color = takeColor(nil),
        ai = ai, gen = aiGen(ai), team = "A", start = takeStart({ 4, 1, 3 }) }
    end
    for _, who in ipairs(humansB) do addHuman(who, "B", other) end
    for i = 1, #enemies do
      local ai = aiCfg(enemies[i])
      nations[#nations + 1] = { name = takeName(), camp = other, camo = D.CAMPS[other].camo + (i - 1), color = takeColor(nil),
        ai = ai, gen = aiGen(ai), team = "B", start = takeStart({ 2, 3, 4 }) }
    end
    S.newMatch({ seed = tonumber(cfg.seed) or rng:NextInteger(1, 9000), nations = nations, clock = math.clamp(tonumber(cfg.clock) or 15, 0, 24) })
    for pl2, p in pairs(S.P) do
      p.nid = humanNid[pl2] or 0
      p.sent = {}
      p.bldSent = false
      p.reward = nil
    end
    S.pushMatch()
  end

  ---------------------------------------------------------------- 推演循环（10 赫兹固定步长）

  local acc = 0
  RunService.Heartbeat:Connect(function(dt)
    if S.noLoop then return end   -- 模拟测试自己一步步推
    acc += math.min(dt, 0.25)
    local n = 0
    while acc >= D.TICK and n < 3 do
      acc -= D.TICK
      n += 1
      local ok, err = xpcall(S.step, debug.traceback, D.TICK)
      if not ok then S.report("推演", err) end
    end
    if acc > D.TICK * 3 then acc = 0 end
  end)
  -- 构建标记（tools/build.luau 换成「月-日 时:分 提交号」）：一看就知道新脚本换没换上；标题页右下角也写着
  print("[沙盘建国] 服务器起来了（构建 " .. tostring(G.Config and G.Config.Build or "?") .. "；等玩家在首都点出征）")
end

return Rts

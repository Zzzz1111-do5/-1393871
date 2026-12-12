--!optimize 2
-- 建国（服务器）——跟客户端说话：
--   收：建国开战、下命令（移动、攻击移动、攻击、停、驻守、展开、占领、排队、撤、摆、卖、修、主厂、集结点、支援技能、投降、再来一局）
--   发：一局的设置（Match）、单位快照（Snap，每 0.1 秒，string.pack 打包，每个单位 13 字节，只发变了的；敌方的只发看得见的）、
--       建筑（Bld，有变化才发）、自己国家的资金电力人口队列（Me，每 0.25 秒）、开火命中死亡提示（Fx）、矿（Ore）
local Net = {}

-- id、类型、国家、x×8、z×8、离地高×2、车头、炮塔、血、状态位、第二组状态位（第六十七包：老兵星数 ×1、隐蔽 4、压制 8、支援叫来的 16、诱饵弹 32、
--   冲刺 / 急速射 64、载着人 128）
local REC = "<I2BBhhBBBBBB"

function Net.init(S)
  local D = S.D
  local Players = game:GetService("Players")
  local RS = game:GetService("ReplicatedStorage")
  local floor, max, min, pi = math.floor, math.max, math.min, math.pi

  local folder = RS:FindFirstChild("RtsRemotes")
  if not folder then
    folder = Instance.new("Folder")
    folder.Name = "RtsRemotes"
    folder.Parent = RS
  end
  local R = {}
  for _, name in ipairs({ "Cmd", "Match", "Snap", "Bld", "Me", "Fx", "Ore" }) do
    local r = folder:FindFirstChild(name)
    if not r then
      r = Instance.new("RemoteEvent")
      r.Name = name
      r.Parent = folder
    end
    R[name] = r
  end
  S.R = R
  S.P = {}   -- [Player] = { nid（打的哪个国家，0 = 看客）、sent = { [单位 id] = 上次发的那条 }、令牌桶 }

  local function pinfo(pl)
    local p = S.P[pl]
    if not p then
      p = { nid = 0, sent = {}, tokens = 30, tokT = os.clock(), bldSent = false }
      S.P[pl] = p
    end
    return p
  end
  S.pinfo = pinfo

  local function teamOf(p)
    local n = S.nations[p.nid]
    return n and n.team or nil
  end

  ---------------------------------------------------------------- 一局的设置

  local function matchInfo(p)
    local list = {}
    for nid, n in pairs(S.nations) do
      list[#list + 1] = { id = nid, name = n.name, camp = n.camp, team = n.team, camo = n.camo, color = n.color, start = n.start,
        human = n.human and n.human.UserId or 0, persona = n.ai and n.ai.persona or nil, level = n.ai and n.ai.level or nil, defeated = n.defeated,
        st = (S.phase == "over") and n.stats or nil, gen = n.gen, pname = n.pname, aiTook = n.aiTook or nil }
    end
    table.sort(list, function(a, b) return a.id < b.id end)
    return { phase = S.phase, seed = S.seed, nations = list, you = p and p.nid or 0, clock0 = S.clock0, t = S.t, winner = S.winner,
      reward = (S.phase == "over" and p) and p.reward or nil, room = S.roomInfo and S.roomInfo() or nil }
  end
  S.matchInfo = matchInfo
  function S.pushMatch(pl)
    if pl then
      R.Match:FireClient(pl, matchInfo(pinfo(pl)))
    else
      for _, p2 in ipairs(Players:GetPlayers()) do R.Match:FireClient(p2, matchInfo(pinfo(p2))) end
    end
  end

  ---------------------------------------------------------------- 建筑

  local function bldRec(b)
    return { id = b.id, b = D.B_IDX[b.key], n = b.owner, i = b.i0, j = b.j0, w = b.w or b.def.w, d = b.d or b.def.d, hp = b.hp / b.def.hp,
      r = (b.rise > 0) and b.rise or nil, rp = b.repairing or nil, pr = b.primary or nil, rx = b.rally and b.rally.x or nil, rz = b.rally and b.rally.z or nil,
      ty = b.tyaw, civ = b.civ and b.civ.kind or nil, fl = b.civ and b.civ.floors or nil, rot = b.civ and b.civ.rot or nil }
  end
  local function sendAllBlds(pl)
    local list = {}
    for _, b in ipairs(S.blist) do list[#list + 1] = bldRec(b) end
    R.Bld:FireClient(pl, { full = true, list = list })
  end

  ---------------------------------------------------------------- 每一步

  local meAcc, oreAcc = 0, 0
  local recs = {}
  function S.netStep(dt)
    -- 这一步所有单位的记录（每个单位打包一次）
    table.clear(recs)
    for _, u in ipairs(S.ulist) do
      if not u.dead and not u.inside then
        local fl = 0
        if u.moving then fl += 1 end
        if u.fireT and S.t - u.fireT < 0.3 then fl += 2 end
        if u.harv and u.harv.load > 0 then fl += 4 end
        if u.digging then fl += 8 end
        if (u.jet and u.jet.state == "landed") or u.parked then fl += 16 end
        local st = math.clamp(u.rank or 0, 0, 3)
        if u.camo then st += 4 end
        if (u.supUntil or 0) > S.t then st += 8 end
        if u.temp then st += 16 end
        if (u.flareUntil or 0) > S.t then st += 32 end
        if (u.sprintUntil or 0) > S.t or (u.rapidUntil or 0) > S.t then st += 64 end
        if u.cargo and #u.cargo > 0 then st += 128 end
        local hp = math.clamp(math.ceil(u.hp / (u.mhp or u.def.hp) * 255), 1, 255)
        local yaw = floor(((u.yaw % (2 * pi)) / (2 * pi)) * 256 + 0.5) % 256
        local ty = floor((((u.tyaw or u.yaw) % (2 * pi)) / (2 * pi)) * 256 + 0.5) % 256
        local alt = math.clamp(floor((u.alt or 0) * 2 + 0.5), 0, 255)
        recs[u.id] = string.pack(REC, u.id, D.U_IDX[u.key], u.owner, math.clamp(floor(u.x * 8 + 0.5), -32000, 32000),
          math.clamp(floor(u.z * 8 + 0.5), -32000, 32000), alt, yaw, ty, hp, fl, st)
      end
    end
    -- 建筑的变化（发给所有人）
    local changed, gone = {}, {}
    for _, b in ipairs(S.blist) do
      if b.dirty or b.lastHp ~= floor(b.hp) or (b.rise > 0) or (b.def.weapons and b.target) then
        b.dirty = false
        b.lastHp = floor(b.hp)
        changed[#changed + 1] = bldRec(b)
      end
    end
    for _, e in ipairs(S.events) do
      if e.k == "bdie" then gone[#gone + 1] = e.id end
    end
    local bldMsg = (#changed > 0 or #gone > 0) and { list = changed, gone = gone } or nil
    meAcc += dt
    oreAcc += dt
    local sendMe = meAcc >= 0.25
    if sendMe then meAcc = 0 end
    local oreMsg = nil
    if oreAcc >= 1 then
      oreAcc = 0
      local list = {}
      local m = S.map
      for k in pairs(S.oreDirty) do
        list[#list + 1] = k
        list[#list + 1] = (m.oreMax[k] > 0) and floor(m.ore[k] / m.oreMax[k] * 4 + 0.999) or 0
      end
      table.clear(S.oreDirty)
      if #list > 0 then oreMsg = list end
    end
    for _, pl in ipairs(Players:GetPlayers()) do
      local p = pinfo(pl)
      if S.phase == "play" or S.phase == "over" then
        if not p.bldSent then
          p.bldSent = true
          sendAllBlds(pl)
        elseif bldMsg then
          R.Bld:FireClient(pl, bldMsg)
        end
        local team = teamOf(p)
        local spectate = (team == nil)
        -- 单位
        local parts = {}
        local nrec = 0
        for _, u in ipairs(S.ulist) do
          local rec = recs[u.id]
          if rec then
            local n = S.nations[u.owner]
            local see = spectate or (n and n.team == team) or S.seeUnit(team, u)   -- 隐蔽着没被侦察到的不发
            if see then
              if p.sent[u.id] ~= rec then
                p.sent[u.id] = rec
                nrec += 1
                parts[nrec] = rec
              end
            elseif p.sent[u.id] then
              p.sent[u.id] = nil
              p.hide = p.hide or {}
              p.hide[#p.hide + 1] = u.id
            end
          end
        end
        -- 死掉的单位（客户端从死亡事件里收掉）
        for id in pairs(p.sent) do
          if not recs[id] then p.sent[id] = nil end
        end
        local hide = p.hide
        p.hide = nil
        if nrec > 0 or hide then
          local hs = ""
          if hide then
            local hp = {}
            for i, id in ipairs(hide) do hp[i] = string.pack("<I2", id) end
            hs = table.concat(hp)
          end
          R.Snap:FireClient(pl, string.pack("<fI2I2", S.t, nrec, hide and #hide or 0) .. table.concat(parts) .. hs)
        end
        -- 事件（开火、死亡……看得见的才发）
        local ev = {}
        for _, e in ipairs(S.events) do
          local k = e.k
          local ok
          if k == "alert" or k == "cash" or k == "trained" then
            ok = (e.n == p.nid)
          elseif k == "f" then
            ok = spectate or e.n == p.nid or S.visibleTo(team, e.x, e.z) or (e.sx and S.visibleTo(team, e.sx, e.sz))
          elseif k == "die" or k == "bdie" or k == "deploy" or k == "repaired" or k == "gone" or k == "smoke" or k == "c4" or k == "c4boom"
            or k == "icpt" or k == "aps" or k == "decoy" or k == "flares" or k == "rank" then
            ok = spectate or S.visibleTo(team, e.x, e.z) or (e.n ~= nil and e.n == p.nid)
          elseif k == "board" or k == "unload" then
            -- 上车 / 下车：看得见的、自己这一边的
            local en = e.n and S.nations[e.n]
            ok = spectate or (en and en.team == team) or S.visibleTo(team, e.x, e.z)
          elseif k == "mine" or k == "mineGone" or k == "reveal" then
            -- 地雷、无人机侦察：只有自己这一边知道
            ok = spectate or e.team == team
          elseif k == "mineBoom" then
            ok = spectate or e.team == team or S.visibleTo(team, e.x, e.z)
          else
            ok = true
          end
          if ok then ev[#ev + 1] = e end
        end
        if #ev > 0 then R.Fx:FireClient(pl, ev) end
        if oreMsg then R.Ore:FireClient(pl, oreMsg) end
        if sendMe then
          local n = S.nations[p.nid]
          if n then R.Me:FireClient(pl, S.meState(n)) end
        end
      end
    end
  end

  -- 自己国家的状态：资金、电力、人口、队列、解锁了什么、支援技能还要等多久
  function S.meState(n)
    local q = {}
    for cat, list in pairs(n.queues) do
      local out = {}
      for i, it in ipairs(list) do
        out[i] = { k = it.key, p = floor(it.prog * 1000) / 1000, r = it.ready or nil }
      end
      q[cat] = out
    end
    local unl, need = {}, {}
    for key in pairs(D.U) do
      local ok, nd = S.unlocked(n.id, key)
      if ok then unl[key] = true elseif nd then need[key] = nd end
    end
    for key, b in pairs(D.B) do
      if not b.noBuild then
        local ok, nd = S.unlocked(n.id, key)
        if ok then unl[key] = true elseif nd then need[key] = nd end
      end
    end
    for key in pairs(D.R) do
      local ok, nd = S.unlocked(n.id, key)
      if ok then unl[key] = true elseif nd then need[key] = nd end
    end
    local sp = {}
    for k in pairs(D.SUPPORT) do
      local has = S.has(n.id, D.SUPPORT[k].from)
      sp[k] = { left = (n.support[k] and max(0, n.support[k] - S.t)) or D.SUPPORT[k].first, ok = has }
    end
    local upg = {}
    for k in pairs(n.upg) do upg[k] = true end
    -- 第六十七包：自己单位的技能还要等几秒（在冷却的才写）、车 / 直升机 / 碉堡里载着几个人、老兵经验
    local ab, cg, xp = {}, {}, {}
    for _, u in pairs(S.units) do
      if u.owner == n.id and not u.inside then
        if u.def.ability and (u.abT or 0) > S.t then ab[tostring(u.id)] = math.ceil(u.abT - S.t) end
        if u.cargo and #u.cargo > 0 then cg[tostring(u.id)] = #u.cargo end
        if (u.xp or 0) > 0 and (u.rank or 0) < 3 then xp[tostring(u.id)] = floor(u.xp / D.rankNeed(u.def, (u.rank or 0) + 1) * 100) end
      end
    end
    for _, b in ipairs(S.blist) do
      if b.owner == n.id and b.cargo and #b.cargo > 0 then cg[tostring(-b.id)] = #b.cargo end
    end
    local mines = 0
    for _, m in ipairs(S.mines or {}) do if m.owner == n.id then mines += 1 end end
    return { cr = floor(n.credits), pp = n.powProd, pu = n.powUse, cap = n.popCap, use = n.popUse, q = q, unl = unl, need = need, sp = sp, t = S.t,
      defeated = n.defeated or nil, st = n.stats, upg = upg, day = n.day, sat = (S.satUntil[n.team] or 0) > S.t or nil,
      ab = ab, cg = cg, xp = xp, mines = mines }
  end

  ---------------------------------------------------------------- 收命令

  -- 只认自己的单位 / 建筑
  local function myUnits(p, ids)
    local out = {}
    if type(ids) ~= "table" then return out end
    for i, id in ipairs(ids) do
      if i > 200 then break end
      local u = S.units[tonumber(id) or -1]
      -- 坐在车里的、支援技能叫来的（轰炸机、机降的直升机）不听命令
      if u and u.owner == p.nid and not u.inside and not u.temp then out[#out + 1] = u end
    end
    return out
  end
  local function myBld(p, id)
    local b = S.blds[tonumber(id) or -1]
    if b and b.owner == p.nid then return b end
    return nil
  end
  local function num(v, lo, hi)
    v = tonumber(v)
    if not v or v ~= v then return nil end
    return math.clamp(v, lo, hi)
  end
  local function entity(id)
    id = tonumber(id)
    if not id then return nil end
    if id > 0 then return S.units[id] end
    if id < 0 then return S.blds[-id] end
    return nil
  end

  local CMD = {}
  S.CMD = CMD   -- 第八十四包：别的模块（init.lua 的组队）往里加命令
  -- 不在打的时候（大厅、首都里）也收的命令；组队那几条在 init.lua 里加进来
  S.LOBBY_OPS = { start = true, lobby = true, resync = true }
  S.CMD = CMD
  CMD.move = function(p, ids, x, z, am)
    x, z = num(x, -D.HALF, D.HALF), num(z, -D.HALF, D.HALF)
    if not x or not z then return end
    local us = myUnits(p, ids)
    if #us > 0 then S.orderMove(us, x, z, am == true) end
  end
  CMD.attack = function(p, ids, tid)
    local t = entity(tid)
    if not t or t.dead then return end
    local us = myUnits(p, ids)
    -- 自己的东西：工程兵修 / 普通单位当成移动过去
    if t.owner == p.nid or t.owner == 0 or not S.enemy(p.nid, t.owner) then
      local eng, rest = {}, {}
      for _, u in ipairs(us) do
        if u.def.engineer and t.def.w then eng[#eng + 1] = u else rest[#rest + 1] = u end
      end
      for _, u in ipairs(eng) do S.orderCapture(u, t) end
      if #rest > 0 then S.orderMove(rest, t.x, t.z, false) end
      return
    end
    local eng, rest = {}, {}
    for _, u in ipairs(us) do
      if u.def.engineer and t.def.w then eng[#eng + 1] = u else rest[#rest + 1] = u end
    end
    for _, u in ipairs(eng) do S.orderCapture(u, t) end
    if #rest > 0 then S.orderAttack(rest, t) end
  end
  CMD.stop = function(p, ids) S.orderStop(myUnits(p, ids)) end
  CMD.guard = function(p, ids) S.orderGuard(myUnits(p, ids)) end
  CMD.deploy = function(p, ids)
    for _, u in ipairs(myUnits(p, ids)) do
      if u.def.deploys then S.orderDeploy(u) end
    end
  end
  CMD.harvest = function(p, ids, x, z)
    x, z = num(x, -D.HALF, D.HALF), num(z, -D.HALF, D.HALF)
    if not x then return end
    for _, u in ipairs(myUnits(p, ids)) do
      if u.harv then
        S.setOrder(u, nil)
        u.harv.manual = false
        u.harv.prefX, u.harv.prefZ = x, z
        u.harv.state = "find"
      end
    end
  end
  CMD.queue = function(p, key, count)
    if type(key) ~= "string" then return end
    S.enqueue(p.nid, key, num(count, 1, 10) or 1)
  end
  CMD.dequeue = function(p, key)
    if type(key) ~= "string" then return end
    S.dequeue(p.nid, key)
  end
  CMD.place = function(p, key, i0, j0)
    if type(key) ~= "string" or not D.B[key] then return end
    i0, j0 = num(i0, 0, D.N), num(j0, 0, D.N)
    if not i0 then return end
    local ok, why = S.place(p.nid, key, floor(i0), floor(j0))
    if not ok then S.alert(p.nid, "cantPlace") end
    return ok, why
  end
  CMD.sell = function(p, bid) S.sell(p.nid, myBld(p, bid)) end
  CMD.repair = function(p, bid) S.setRepair(p.nid, myBld(p, bid)) end
  CMD.primary = function(p, bid) S.setPrimary(p.nid, myBld(p, bid)) end
  CMD.rally = function(p, bid, x, z)
    x, z = num(x, -D.HALF, D.HALF), num(z, -D.HALF, D.HALF)
    if x then S.setRally(p.nid, myBld(p, bid), x, z) end
  end
  CMD.support = function(p, which, x, z)
    x, z = num(x, -D.HALF, D.HALF), num(z, -D.HALF, D.HALF)
    if type(which) == "string" and x then S.useSupport(p.nid, which, x, z) end
  end
  -- 第六十七包：技能（Q）——自己放的直接放；点地面的给 x, z；点建筑的给 tid（负数 = 建筑）
  CMD.ability = function(p, ids, x, z, tid)
    x, z = num(x, -D.HALF, D.HALF), num(z, -D.HALF, D.HALF)
    local t = entity(tid)
    for _, u in ipairs(myUnits(p, ids)) do
      S.useAbility(u, x, z, t)
    end
  end
  -- 上车 / 进驻：tid = 自己的运兵车、运输直升机（正）或碉堡（负）
  CMD.board = function(p, ids, tid)
    local t = entity(tid)
    if not t or t.dead or t.owner ~= p.nid or not t.cargo then return end
    local room = (t.def.cargo or 0) - #t.cargo
    local any = false
    for _, u in ipairs(myUnits(p, ids)) do
      if room <= 0 then break end
      if u.def.armor == "inf" and u ~= t then
        S.setOrder(u, { k = "board", t = t })
        room -= 1
        any = true
      end
    end
    -- 直升机：落下来等人上
    if any and not t.def.w and t.def.air and (t.alt or 0) >= 1 then
      local lx, lz = S.landSpot(t)
      S.setOrder(t, { k = "land", x = lx, z = lz })
    end
  end
  -- 卸载（E）：车、碉堡马上下；直升机先落地再下
  CMD.unload = function(p, ids)
    for _, u in ipairs(myUnits(p, ids)) do
      if u.cargo and #u.cargo > 0 then
        if u.def.air and (u.alt or 0) >= 1 then
          local lx, lz = S.landSpot(u)
          S.setOrder(u, { k = "land", x = lx, z = lz, unload = true })
        else
          S.unloadAll(u)
        end
      end
    end
  end
  CMD.unloadB = function(p, bid)
    local b = myBld(p, bid)
    if b and b.cargo then S.unloadAll(b) end
  end
  -- 对地面开炮（T）：迫击炮、自行火炮、火箭炮打那一点，直到停
  CMD.fireAt = function(p, ids, x, z)
    x, z = num(x, -D.HALF, D.HALF), num(z, -D.HALF, D.HALF)
    if not x then return end
    for _, u in ipairs(myUnits(p, ids)) do
      if S.arcRange(u) > 0 then S.setOrder(u, { k = "fireAt", x = x, z = z }) end
    end
  end
  CMD.surrender = function(p)
    local n = S.nations[p.nid]
    if not n or n.defeated or S.phase ~= "play" then return end
    for _, b in ipairs(S.blist) do
      if b.owner == p.nid then S.removeBuilding(b, nil) end
    end
    for _, u in ipairs(S.ulist) do
      if u.owner == p.nid and u.def.deploys then S.removeUnit(u, nil) end
    end
  end
  -- 建国开战（大厅里）：cfg = { camp, name, camo, color, enemies = { { persona, level } ... }, allies = { ... }, clock }
  CMD.start = function(p, cfg, _, _, _, pl)
    if S.phase == "play" then return end
    if type(cfg) ~= "table" then return end
    S.startFromLobby(pl, cfg)
  end
  -- 看客（在首都里点了「观战」）：从头把单位、建筑再发一遍
  CMD.resync = function(p)
    p.sent = {}
    p.bldSent = false
  end
  CMD.lobby = function(p)
    -- 打完了回大厅（「再来一局」）
    if S.phase == "over" then
      S.phase = "lobby"
      S.pushMatch()
    end
  end

  R.Cmd.OnServerEvent:Connect(function(pl, op, a, b, c, d)
    local p = pinfo(pl)
    if type(op) ~= "string" then return end
    -- 限流：每秒 25 条
    local now = os.clock()
    p.tokens = min(30, p.tokens + (now - p.tokT) * 25)
    p.tokT = now
    if p.tokens < 1 then return end
    p.tokens -= 1
    local f = CMD[op]
    if not f then return end
    if not S.LOBBY_OPS[op] and (S.phase ~= "play" or p.nid == 0) then return end
    local ok, err = pcall(f, p, a, b, c, d, pl)
    if not ok and S.G and S.G.reportError then S.G.reportError("建国命令 " .. op, err) elseif not ok then warn("[建国] 命令 " .. op .. "：" .. tostring(err)) end
  end)

  -- 打完了：把结果（各国的数）发给所有人；有国家输了也发一下（客户端名单上划掉）
  S.onMatchOver = function() S.pushMatch() end

  Players.PlayerAdded:Connect(function(pl)
    pinfo(pl)
    task.defer(function() S.pushMatch(pl) end)
  end)
  Players.PlayerRemoving:Connect(function(pl)
    local p = S.P[pl]
    S.P[pl] = nil
    if S.roomDrop then pcall(S.roomDrop, pl) end   -- 组队里的人走了：房主走了房间散、队员走了名单上去掉
    if p and p.nid ~= 0 and S.phase == "play" then
      local anyHuman = false
      for pl2, p2 in pairs(S.P) do
        if pl2 ~= pl and p2.nid ~= 0 then anyHuman = true end
      end
      if not anyHuman then
        -- 一个人的局：人走了就结束
        S.phase = "lobby"
        S.pushMatch()
      else
        -- 第八十四包：几个人一起打的局，有人掉线——他的国家交给电脑接着打（普通难度、科技型），名单上写「电脑接管」
        local n = S.nations[p.nid]
        if n and not n.defeated then
          n.human = nil
          n.ai = { persona = "tech", level = "normal" }
          n.aiTook = true
          S.pushMatch()
        end
      end
    end
  end)
  for _, pl in ipairs(Players:GetPlayers()) do pinfo(pl) end
end

return Net

--!optimize 2
-- 「铁冠」（中世纪即时战斗，第八十八包起）——服务器入口。设计见 docs/med_design.md
--   Main/init.server.lua 开头看到 Workspace 属性 GameMode == "med" 就交到这里（地点文件 IronCrown.rbxlx 带着这个属性，tools/build.luau --med）。
--   子模块挂在同一个上下文 S 上：Sim 一场仗的推演 · AI 电脑将领。同步（快照、事件、命令）在这个文件里。
--   流程：大厅（房主选阵营、难度、兵团规模）→ 布阵（拖动兵团，双方点「开战」或 90 秒到）→ 开打 → 结算 → 回大厅。
--   一个服务器一场仗：后进来的人跟房主同一边（一起指挥），对面是电脑。
local Med = {}

function Med.init(G)
  local RS = game:GetService("ReplicatedStorage")
  local RunService = game:GetService("RunService")
  local Players = game:GetService("Players")
  local D = require(RS:WaitForChild("MedDefs"))
  local MM = require(RS:WaitForChild("MedMap"))
  local okA, AN = pcall(function() return require(RS:WaitForChild("MedAnim")) end)
  local S = { G = G, D = D, MM = MM, anim = okA and AN or nil }
  G.med = S
  Players.CharacterAutoLoads = false
  pcall(function() workspace.Terrain:Clear() end)

  local seen, nErr = {}, 0
  function S.report(where, err)
    local first = string.match(tostring(err), "^[^\n]*") or tostring(err)
    local key = tostring(where) .. first
    if seen[key] then return end
    seen[key] = true
    nErr += 1
    warn("[铁冠] " .. tostring(where) .. "：" .. tostring(err))
    if S.R and S.R.Ev and nErr <= 8 then
      pcall(function() S.R.Ev:FireAllClients(S.t or 0, { { 99, 0, 0, 0, 0, 0, 0, string.sub(tostring(where) .. "：" .. first, 1, 200) } }) end)
    end
  end

  ---------------------------------------------------------------- 收导入的模型
  -- 用户在 Studio 里「导入 3D」导入 models/med/*.glb：每个文件导进来是一个 Model，里面一块 MeshPart（K_<兵种> / H_horse）+ 一副骨头（Bone）。
  --   不管放在哪（Workspace / ReplicatedStorage / ServerStorage，或者存成 rbxm 由 build 放进 ServerStorage.ImportedModels），开服都收进
  --   ReplicatedStorage.Imported.Med.<名>（士兵 levy_a……、马 horse）；同名导了好几次的用最后那份（Workspace 里新导的顶替旧的）
  local function collect()
    local imported = RS:FindFirstChild("Imported") or Instance.new("Folder")
    imported.Name = "Imported"
    imported.Parent = RS
    local dest = imported:FindFirstChild("Med") or Instance.new("Folder")
    dest.Name = "Med"
    dest.Parent = imported
    local n = 0
    for _, root in ipairs({ game:GetService("ServerStorage"), RS, workspace }) do
      for _, d in ipairs(root:GetDescendants()) do
        if d:IsA("MeshPart") and not d:IsDescendantOf(dest) then
          local key = string.match(d.Name, "^K_([%w_]+)$") or ((d.Name == "H_horse") and "horse") or nil
          if key then
            -- 往上找这个导入物件的 Model（导入的最外层）
            local top = d
            while top.Parent and top.Parent ~= root and not top.Parent:IsA("Folder") and top.Parent ~= workspace do
              top = top.Parent
            end
            if not top:IsA("Model") then
              local m = Instance.new("Model")
              m.Name = key
              top.Parent = m
              top = m
            end
            local old = dest:FindFirstChild(key)
            if old and old ~= top then old:Destroy() end
            top.Name = key
            for _, p in ipairs(top:GetDescendants()) do
              if p:IsA("BasePart") then
                p.Anchored = true
                p.CanCollide = false
                p.CanTouch = false
                p.CanQuery = false
              end
            end
            top.Parent = dest
            n += 1
          end
        end
      end
    end
    if n > 0 then print(string.format("[铁冠] 收好了 %d 个导入的模型（士兵 / 战马）", n)) end
    return n
  end
  local okC, errC = pcall(collect)
  if not okC then warn("[铁冠] 收导入的模型出错：" .. tostring(errC)) end
  -- 别的游戏留在地点里的东西收掉（只留脚本、地形、相机）
  for _, ch in ipairs(workspace:GetChildren()) do
    if not ch:IsA("Terrain") and not ch:IsA("Camera") and (ch:IsA("Model") or ch:IsA("Folder") or ch:IsA("BasePart")) then
      if not ch:FindFirstChildWhichIsA("Script", true) then
        pcall(function() ch.Parent = game:GetService("ServerStorage") end)
      end
    end
  end

  for _, name in ipairs({ "Sim", "AI" }) do
    local ok, err = pcall(function() require(script:WaitForChild(name)).init(S) end)
    if not ok then warn("[铁冠] 模块 " .. name .. " 初始化出错：" .. tostring(err)) end
  end

  ---------------------------------------------------------------- 远程事件
  local folder = Instance.new("Folder")
  folder.Name = "MedRemotes"
  S.R = {}
  for _, name in ipairs({ "Cmd", "State", "Snap", "Ev" }) do
    local r = Instance.new("RemoteEvent")
    r.Name = name
    r.Parent = folder
    S.R[name] = r
  end
  folder.Parent = RS

  ---------------------------------------------------------------- 大厅
  S.lobby = { host = nil, side = 1, level = 2, size = 2, seed = math.random(1, 99999), preset = 1 }
  S.lobby.army = D.presetFor(1, 1)
  S.humanSide = 1
  S.paused = false

  local B64 = D.B64
  local function e1(v) v = math.clamp(math.floor(v), 0, 63) return string.sub(B64, v + 1, v + 1) end
  local function e2(v) v = math.clamp(math.floor(v), 0, 4095) return string.sub(B64, (v // 64) + 1, (v // 64) + 1) .. string.sub(B64, (v % 64) + 1, (v % 64) + 1) end
  local function e3(v)
    v = math.clamp(math.floor(v), 0, 262143)
    local a, b, c = v // 4096, (v // 64) % 64, v % 64
    return string.sub(B64, a + 1, a + 1) .. string.sub(B64, b + 1, b + 1) .. string.sub(B64, c + 1, c + 1)
  end
  S.enc = { e1 = e1, e2 = e2, e3 = e3 }

  local function unitList()
    local out = {}
    for _, u in ipairs(S.units) do
      out[#out + 1] = { id = u.id, side = u.side, key = u.key, n = u.n0, first = u.first }
    end
    return out
  end

  local function results()
    local out = { winner = S.winner, t = S.t, stats = S.stats, units = {} }
    for _, u in ipairs(S.units) do
      out.units[#out.units + 1] = { id = u.id, side = u.side, key = u.key, n0 = u.n0, alive = u.alive, kills = u.kills, losses = u.losses, shattered = u.shattered or false }
    end
    return out
  end

  function S.stateFor(pl)
    local st = {
      phase = S.phase, lobby = { side = S.lobby.side, level = S.lobby.level, size = S.lobby.size, host = S.lobby.host and S.lobby.host.Name or nil,
        army = S.lobby.army, preset = S.lobby.preset, budget = D.BUDGET },
      host = (S.lobby.host == pl), humanSide = S.humanSide, t = S.t, paused = S.paused, solo = #Players:GetPlayers() <= 1,
    }
    if S.phase ~= "lobby" and S.cfg then
      st.seed = S.cfg.seed
      st.size = S.cfg.sizeK
      st.units = unitList()
      st.nSold = #S.soldiers
      st.deployLeft = (S.phase == "deploy") and math.max(0, D.DEPLOY_TIME - (S.deployT or 0)) or 0
      st.ready = S.ready and S.ready[S.humanSide] or false
    end
    if S.phase == "over" then st.res = results() end
    return st
  end

  local function pushState(pl)
    if pl then
      S.R.State:FireClient(pl, S.stateFor(pl))
    else
      for _, p in ipairs(Players:GetPlayers()) do S.R.State:FireClient(p, S.stateFor(p)) end
    end
  end
  S.pushState = pushState

  ---------------------------------------------------------------- 快照、事件
  -- 快照：每个士兵 9 个字符（x 3、z 3、朝向 2、状态 1）；死了 / 跑出地图的只写一个「.」（客户端停在最后的位置）
  --   兵团：每个 8 个字符（士气 1、人数 2、状态 1、箭 2、疲劳 1、开关 1：游击开、被自己人挡住、正在后撤）
  local HALF = D.HALF
  local SCALE = 262143 / (HALF * 2 + 200)
  local STATE = { idle = 0, move = 1, melee = 2, shoot = 3, rout = 4, gone = 5 }
  local function snapshot()
    local parts = {}
    for i, s in ipairs(S.soldiers) do
      if not s.alive then
        parts[i] = "."
      else
        local d = (s.dir % (2 * math.pi)) / (2 * math.pi) * 4096
        parts[i] = e3((s.x + HALF + 100) * SCALE) .. e3((s.z + HALF + 100) * SCALE) .. e2(d) .. e1(s.st)
      end
    end
    local us = {}
    for i, u in ipairs(S.units) do
      local st = STATE[u.state] or 0
      if u.brace then st += 8 end
      if u.running then st += 16 end
      if u.fire == false then st += 32 end
      local f2 = (u.skirm and 1 or 0) + (u.blocked and 2 or 0) + ((u.order and u.order.evade) and 4 or 0)
      us[i] = e1((u.morale + 2) / 2) .. e2(u.alive) .. e1(st) .. e2(u.ammo) .. e1(u.fatigue * 63) .. e1(f2)
    end
    return table.concat(parts), table.concat(us)
  end
  S.snapshot = snapshot

  local KIND = { atk = 1, hit = 2, blk = 3, die = 4, knock = 5, up = 6, shoot = 7, arr = 8, ahit = 9, rout = 10, rally = 11, gen = 12, charge = 13, brace = 14, start = 15, ["end"] = 16, gone = 17, evade = 18 }
  S.KIND = KIND
  local function flushEv()
    if #S.ev == 0 then return end
    local out = {}
    for i, e in ipairs(S.ev) do
      out[i] = { KIND[e.k] or 0, e.a or 0, e.b or 0, e.c or 0, e.x and math.floor(e.x * 10) / 10 or 0, e.z and math.floor(e.z * 10) / 10 or 0, math.floor(e.t * 100) / 100 }
    end
    S.ev = {}
    S.R.Ev:FireAllClients(S.t, out)
  end

  ---------------------------------------------------------------- 命令
  local function isHost(pl) return S.lobby.host == pl end
  local function startBattle()
    local lv = D.LEVELS[S.lobby.level] or D.LEVELS[2]
    local sz = D.SIZES[S.lobby.size] or D.SIZES[2]
    S.humanSide = S.lobby.side
    S.aiSide = (S.humanSide == 1) and 2 or 1
    -- 两边的军队：玩家在大厅编的（不合规的去掉；空的用现成编制）；电脑按难度的军费编
    local mine = D.validArmy(S.humanSide, S.lobby.army)
    if #mine == 0 then mine = D.presetFor(S.humanSide, S.lobby.preset or 1) end
    local theirs, style = S.aiArmy(S.aiSide, lv.k, S.lobby.seed)
    S.aiStyle = style
    local armies = { [S.humanSide] = mine, [S.aiSide] = theirs }
    for sd = 1, 2 do table.insert(armies[sd], 1, "guard") end
    S.newBattle({ seed = S.lobby.seed, sizeK = sz.k, level = S.lobby.level, levelK = lv.k, armies = armies })
    -- 难度：电脑那边的兵士气、攻防按难度加减
    for _, u in ipairs(S.units) do
      if u.side == S.aiSide then
        u.morale = u.morale * lv.k
        u.base = u.base * lv.k
      end
    end
    S.aiReadyT = 3
    S.paused = false
    pushState()
  end
  S.startBattle = startBattle

  S.R.Cmd.OnServerEvent:Connect(function(pl, op, a, b)
    local ok, err = pcall(function()
      if type(op) ~= "string" then return end
      if op == "setup" and isHost(pl) and S.phase == "lobby" and type(a) == "table" then
        if (a.side == 1 or a.side == 2) and a.side ~= S.lobby.side then
          S.lobby.side = a.side
          S.lobby.army = D.presetFor(a.side, S.lobby.preset or 1)   -- 换了国家：兵种不一样，编制按现成的重来
        end
        if type(a.level) == "number" and D.LEVELS[a.level] then S.lobby.level = a.level end
        if type(a.size) == "number" and D.SIZES[a.size] then S.lobby.size = a.size end
        if type(a.preset) == "number" and D.PRESETS[a.preset] then
          S.lobby.preset = a.preset
          S.lobby.army = D.presetFor(S.lobby.side, a.preset)
        end
        if type(a.army) == "table" then S.lobby.army = D.validArmy(S.lobby.side, a.army) end
        pushState()
      elseif op == "begin" and isHost(pl) and S.phase == "lobby" then
        S.lobby.seed = math.random(1, 99999)
        startBattle()
      elseif op == "ready" and S.phase == "deploy" then
        S.ready[S.humanSide] = true
        pushState()
      elseif op == "order" and (S.phase == "deploy" or S.phase == "battle") and type(a) == "table" and type(b) == "table" then
        local ids = {}
        for i, id in ipairs(a) do
          if i > 40 then break end
          if type(id) == "number" then ids[#ids + 1] = id end
        end
        S.order(S.humanSide, ids, b)
      elseif op == "pause" and S.phase == "battle" then
        if #Players:GetPlayers() <= 1 then
          S.paused = not S.paused
          pushState()
        end
      elseif op == "again" and S.phase == "over" then
        S.phase = "lobby"
        S.units, S.soldiers = {}, {}
        pushState()
      elseif op == "hello" then
        pushState(pl)
      end
    end)
    if not ok then S.report("命令 " .. tostring(op), err) end
  end)

  Players.PlayerAdded:Connect(function(pl)
    if not S.lobby.host or not S.lobby.host.Parent then S.lobby.host = pl end
    task.defer(function() pushState(pl) end)
  end)
  Players.PlayerRemoving:Connect(function(pl)
    if S.lobby.host == pl then
      S.lobby.host = nil
      for _, p in ipairs(Players:GetPlayers()) do
        if p ~= pl then S.lobby.host = p break end
      end
      pushState()
    end
  end)
  for _, pl in ipairs(Players:GetPlayers()) do
    if not S.lobby.host then S.lobby.host = pl end
  end

  S.onEnd = function(w)
    task.defer(function() pushState() end)
  end
  S.onStart = function() task.defer(function() pushState() end) end

  ---------------------------------------------------------------- 主循环
  local acc, snapAcc, aiAcc, stateAcc = 0, 0, 0, 0
  function S.loop(dt)
    if S.phase == "lobby" then return end
    if S.paused then return end
    acc += dt
    local n = 0
    while acc >= D.TICK and n < 4 do
      acc -= D.TICK
      n += 1
      local ok, err = pcall(S.step, D.TICK)
      if not ok then S.report("推演", err) end
      if S.phase == "deploy" and S.aiSide then
        S.aiReadyT = (S.aiReadyT or 0) - D.TICK
        if S.aiReadyT <= 0 then S.ready[S.aiSide] = true end
      end
      aiAcc += D.TICK
      if aiAcc >= 1 and S.phase == "battle" then
        aiAcc = 0
        local okA2, errA = pcall(S.aiStep, S.aiSide, S.lobby.level)
        if not okA2 then S.report("电脑将领", errA) end
      end
      local okF, errF = pcall(flushEv)
      if not okF then S.report("事件", errF) end
    end
    if acc > D.TICK * 4 then acc = 0 end
    snapAcc += dt
    if snapAcc >= D.SNAP and (S.phase == "deploy" or S.phase == "battle" or S.phase == "over") then
      snapAcc = 0
      local okS, sol, uni = pcall(snapshot)
      if okS then S.R.Snap:FireAllClients(S.t, S.phase, sol, uni) else S.report("快照", sol) end
    end
    stateAcc += dt
    if stateAcc >= 2 then
      stateAcc = 0
      if S.phase == "deploy" then pushState() end
    end
  end
  RunService.Heartbeat:Connect(function(dt)
    if S.noLoop then return end   -- 测试自己一步步推
    local ok, err = pcall(S.loop, dt)
    if not ok then S.report("主循环", err) end
  end)
  print("[铁冠] 服务器起来了（" .. D.GAME.zh .. "）")
end

return Med

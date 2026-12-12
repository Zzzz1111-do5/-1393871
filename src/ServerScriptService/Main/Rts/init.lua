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

  -- cfg = { camp = "west" / "east", name, camo, color, enemies = { { persona, level } ... }（1～3 个）, allies = { ... }（0～1 个）, clock, seed }
  --   首都读完了的话：国名、阵营、迷彩、国色用首都的（大厅里填的不算），再加首都的装备代际和出征加成
  function S.startFromLobby(pl, cfg)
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
    local nations = {}
    nations[1] = {
      name = (cap and cap.name ~= "" and cap.name) or filtered(pl, cfg.name) or ((camp == "west") and "西岭共和国" or "东原联邦"),
      camp = camp, camo = pickIdx(cfg.camo, #D.CAMO, D.CAMPS[camp].camo), color = pickIdx(cfg.color, #D.NATION_COLORS, 1),
      human = pl, start = 1, gen = cap and cap.gen or nil, perks = cap and cap.perks or nil,
    }
    local enemies = (type(cfg.enemies) == "table") and cfg.enemies or { { persona = "rush", level = "normal" } }
    local allies = (type(cfg.allies) == "table") and cfg.allies or {}
    local nE = math.clamp(#enemies, 1, 3)
    local nA = math.clamp(#allies, 0, 1)
    if nE + nA > 3 then nE = 3 - nA end
    -- 出生点：自己西北；盟友西南（同在河西）；敌人东南、东北，剩下的西南
    local startsE = (nA > 0) and { 2, 3 } or { 2, 3, 4 }
    local names = table.clone(D.AI_NAMES)
    local rng = Random.new(os.time() % 100000)
    local function takeName()
      local i = rng:NextInteger(1, #names)
      return table.remove(names, i)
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
    for i = 1, nA do
      local ai = aiCfg(allies[i])
      nations[#nations + 1] = { name = takeName(), camp = camp, camo = ((nations[1].camo) % #D.CAMO) + 1, color = 3, ai = ai, gen = aiGen(ai), start = 4 }
    end
    for i = 1, nE do
      local ai = aiCfg(enemies[i])
      nations[#nations + 1] = { name = takeName(), camp = other, camo = D.CAMPS[other].camo + (i - 1), color = 1 + i, ai = ai, gen = aiGen(ai), start = startsE[i] }
    end
    S.newMatch({ seed = tonumber(cfg.seed) or rng:NextInteger(1, 9000), nations = nations, clock = math.clamp(tonumber(cfg.clock) or 15, 0, 24) })
    for pl2, p in pairs(S.P) do
      p.nid = (pl2 == pl) and 1 or 0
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

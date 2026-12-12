--!optimize 2
-- 建国（沙盘指挥）——客户端入口。init.client.lua 开头看到 Config.Mode == "rts" 就交到这里（原来的载具对战模块不加载）。设计见 docs/rts_design.md
--   子模块共用一个上下文 C：World 地形和景物 · Look 光照、昼夜、移轴景深 · Cam 指挥镜头 · Units 单位的样子 · Blds 建筑的样子 ·
--   Fx 弹道、爆炸 · Input 选中和下命令 · UI 指挥台界面 · Mini 小地图 · Lobby 建国 / 出征弹窗、结算 · Capital 首都（第②步）·
--   Title 进游戏的标题页（第八十三包：建国独立成一个游戏「沙盘建国」）· Guide 第一局的新手引导（第八十五包）· Touch 手机操作（第八十六包）· Prefs 设置（第八十七包）
--   两个场景（C.scene）：capital 首都（进服、打完回来）· match 沙盘上的一局（自己在打，或在首都点了「观战」）
local Rts = {}

function Rts.init(G)
  local RS = game:GetService("ReplicatedStorage")
  local Players = game:GetService("Players")
  local RunService = game:GetService("RunService")
  local D = require(RS:WaitForChild("RtsDefs"))
  local RM = require(RS:WaitForChild("RtsMap"))
  local C = { G = G, D = D, RM = RM, Theme = G.Theme, me = Players.LocalPlayer }
  G.rtsC = C

  -- 事件：模块之间互相通知（开局、选中变了、有新单位……）
  local hooks = {}
  function C.on(ev, f)
    hooks[ev] = hooks[ev] or {}
    table.insert(hooks[ev], f)
  end
  function C.emit(ev, ...)
    for _, f in ipairs(hooks[ev] or {}) do
      local ok, err = pcall(f, ...)
      if not ok then C.showError(ev .. "：" .. tostring(err)) end
    end
  end
  local errN = 0
  function C.showError(msg)
    errN += 1
    warn("[建国] " .. tostring(msg))
    if C.uiError and errN <= 12 then pcall(C.uiError, tostring(msg)) end
  end
  G.showError = G.showError or function(m) C.showError(m) end

  C.phase = "lobby"
  C.scene = "capital"
  -- 换场景：先发 scene 事件（World 清掉 / 铺地形，Capital 盖 / 收首都，各模块自己开关）
  function C.setScene(s)
    if C.scene == s then return end
    C.scene = s
    C.emit("scene", s)
  end
  C.units, C.blds, C.sel = {}, {}, {}
  C.nations = {}
  C.srvT, C.srvClock = 0, os.clock()
  -- 服务器现在大概几点（快照里带着服务器的时间）
  function C.serverNow() return C.srvT + (os.clock() - C.srvClock) end
  -- 自己 / 盟友 / 敌人
  function C.rel(nid)
    if nid == 0 then return "neutral" end
    if nid == C.you then return "self" end
    local a, b = C.nations[nid], C.nations[C.you]
    if a and b and a.team == b.team then return "ally" end
    if not b then return "other" end
    return "enemy"
  end
  function C.campOf(nid)
    local n = C.nations[nid]
    return n and n.camp or "west"
  end

  -- 远程事件（服务器 Main/Rts/Net.lua 建的）
  local folder = RS:WaitForChild("RtsRemotes", 60)
  C.R = {}
  if folder then
    for _, name in ipairs({ "Cmd", "Match", "Snap", "Bld", "Me", "Fx", "Ore" }) do C.R[name] = folder:WaitForChild(name, 30) end
  end
  function C.cmd(op, ...)
    if C.R.Cmd then C.R.Cmd:FireServer(op, ...) end
  end

  -- 每帧：按顺序调各模块登记的步骤
  local steps = {}
  function C.step(name, order, f)
    steps[#steps + 1] = { name = name, order = order, f = f }
    table.sort(steps, function(a, b) return a.order < b.order end)
  end

  -- Title（第八十三包）放最前：标题页先盖住整屏，后面的模块慢慢起、首都慢慢铺
  for _, name in ipairs({ "Title", "World", "Look", "Cam", "Units", "BldArt", "Blds", "Fx", "Input", "Mini", "UI", "Guide", "Touch", "Prefs", "Lobby", "Capital" }) do
    local mod = script:WaitForChild(name, 10)
    if not mod then
      C.showError("缺少模块 " .. name)
    else
      local ok, err = pcall(function() require(mod).init(C) end)
      if not ok then C.showError(name .. " 初始化出错：" .. tostring(err)) end
    end
  end

  ---------------------------------------------------------------- 服务器来的

  local function safe(f)
    return function(...)
      local ok, err = pcall(f, ...)
      if not ok then C.showError(tostring(err)) end
    end
  end
  -- 一局的设置：大厅 / 开打 / 打完
  if C.R.Match then
    C.R.Match.OnClientEvent:Connect(safe(function(info)
      if type(info) ~= "table" then return end
      C.match = info
      C.you = info.you or 0
      C.nations = {}
      for _, n in ipairs(info.nations or {}) do C.nations[n.id] = n end
      local myN = C.nations[C.you]
      C.team = myN and myN.team or nil
      C.camp = myN and myN.camp or "west"
      local was = C.phase
      C.phase = info.phase
      if info.phase == "play" and (was ~= "play" or C.seed ~= info.seed) then
        C.seed = info.seed
        C.map = RM.new(info.seed)
        C.clock0 = info.clock0 or 15
        C.matchStart = os.clock() - (info.t or 0)
        C.emit("matchStart", info)
      elseif info.phase == "over" then
        C.emit("matchOver", info)
      elseif info.phase == "lobby" then
        C.emit("lobby", info)
      end
      C.emit("match", info)
    end))
  end
  if C.R.Snap then C.R.Snap.OnClientEvent:Connect(safe(function(s) if C.onSnap then C.onSnap(s) end end)) end
  if C.R.Bld then C.R.Bld.OnClientEvent:Connect(safe(function(m) if C.onBld then C.onBld(m) end end)) end
  if C.R.Me then
    C.R.Me.OnClientEvent:Connect(safe(function(m)
      if type(m) ~= "table" then return end
      C.meState = m
      C.emit("me", m)
    end))
  end
  if C.R.Fx then
    C.R.Fx.OnClientEvent:Connect(safe(function(list)
      if type(list) ~= "table" then return end
      for _, e in ipairs(list) do
        if e.k == "err" then C.showError("服务器 " .. tostring(e.m)) end
      end
      if C.onFx then C.onFx(list) end
      C.emit("fx", list)
    end))
  end
  if C.R.Ore then C.R.Ore.OnClientEvent:Connect(safe(function(list) if C.onOre then C.onOre(list) end end)) end

  ---------------------------------------------------------------- 每帧

  C.perfT = {}
  RunService.RenderStepped:Connect(function(dt)
    if dt > 0.1 then dt = 0.1 end
    for _, s in ipairs(steps) do
      local t0 = os.clock()
      local ok, err = pcall(s.f, dt)
      C.perfT[s.name] = (C.perfT[s.name] or 0) * 0.95 + (os.clock() - t0) * 0.05
      if not ok then C.showError(s.name .. "：" .. tostring(err)) end
    end
  end)
end

return Rts

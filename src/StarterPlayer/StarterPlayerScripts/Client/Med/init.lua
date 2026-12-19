--!optimize 2
-- 「铁冠」客户端入口（init.client.lua 开头看到 Workspace 属性 GameMode == "med" 就交到这里）。设计见 docs/med_design.md
--   子模块共用上下文 C：World 地形景物光照 · Anim 骨骼动作 · Troops 每个人和马 · Fx 箭、火花、尘土、声音 · Cam 指挥镜头 · Input 选中下命令 · UI 界面（大厅、布阵、兵团卡、结算）
local Med = {}

function Med.init(G)
  local RS = game:GetService("ReplicatedStorage")
  local Players = game:GetService("Players")
  local RunService = game:GetService("RunService")
  local D = require(RS:WaitForChild("MedDefs"))
  local MM = require(RS:WaitForChild("MedMap"))
  local C = { G = G, D = D, MM = MM, me = Players.LocalPlayer, phase = "lobby" }
  G.medC = C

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
    warn("[铁冠] " .. tostring(msg))
    if C.uiError and errN <= 12 then pcall(C.uiError, tostring(msg)) end
  end
  G.showError = G.showError or function(m) C.showError(m) end

  local steps = {}
  function C.step(name, order, f)
    steps[#steps + 1] = { name = name, order = order, f = f }
    table.sort(steps, function(a, b) return a.order < b.order end)
  end

  local folder = RS:WaitForChild("MedRemotes", 60)
  C.R = {}
  if folder then
    for _, name in ipairs({ "Cmd", "State", "Snap", "Ev" }) do C.R[name] = folder:WaitForChild(name, 30) end
  end
  function C.cmd(op, ...)
    if C.R.Cmd then C.R.Cmd:FireServer(op, ...) end
  end

  for _, name in ipairs({ "World", "Anim", "Troops", "Fx", "Cam", "Input", "UI" }) do
    local mod = script:WaitForChild(name, 10)
    if not mod then
      C.showError("缺少模块 " .. name)
    else
      local ok, err = pcall(function()
        local m = require(mod)
        if name == "Anim" then C.Anim = m end
        m.init(C)
      end)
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
  if C.R.State then
    C.R.State.OnClientEvent:Connect(safe(function(st)
      if type(st) ~= "table" then return end
      local was = C.phase
      C.state = st
      C.phase = st.phase
      C.humanSide = st.humanSide
      C.isHost = st.host
      if st.phase ~= "lobby" and st.units and (C.seed ~= st.seed or not C.units or was == "lobby" or was == "over" and st.phase == "deploy") then
        if C.seed ~= st.seed or was == "lobby" or was == "over" then
          C.seed = st.seed
          C.map = MM.new(st.seed)
          C.lastSnapT = nil
          C.emit("battle", st)
          if C.buildTroops then C.buildTroops(st.units) end
        end
      end
      C.emit("state", st, was)
    end))
  end
  if C.R.Snap then
    C.R.Snap.OnClientEvent:Connect(safe(function(t, phase, sol, uni)
      if C.onSnap then C.onSnap(t, phase, sol, uni) end
    end))
  end
  if C.R.Ev then
    C.R.Ev.OnClientEvent:Connect(safe(function(t, list)
      if C.onEv and type(list) == "table" then C.onEv(t, list) end
    end))
  end
  C.cmd("hello")

  RunService.RenderStepped:Connect(function(dt)
    for _, s in ipairs(steps) do
      local ok, err = pcall(s.f, dt)
      if not ok then C.showError(s.name .. "：" .. tostring(err)) end
    end
  end)
end

return Med

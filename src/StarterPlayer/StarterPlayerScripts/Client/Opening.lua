--!optimize 2
-- 开场镜头（12-28 第一百零八包，用户「要那种震撼3a拟真坦克对战的感觉」）
--   加载画面一收，不直接贴在车屁股后面：镜头先在后上方几十米——前面整片战场、地平线上的烟柱和炮火都在画面里，自己的车在下三分之一，
--   六秒里慢慢落下来，正好落进平时的跟车镜头，接着准备倒计时。上下两道黑边，界面收起来，落地时黑边退开、界面回来。
--   · 只在准备阶段（G.wtHold：车还开不动）、剩的时间够、坐的是地面车时放，一局一次；按任意键 / 点一下就快进到跟车镜头
--   · 系统设置「减少动态效果」：不放
--   · 终点就是每一帧跟车镜头算出来的位置（Drive.lua 先摆，这里接着混），不会跳
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UIS = game:GetService("UserInputService")
local GuiService = game:GetService("GuiService")

local Opening = {}

function Opening.init(G)
  local me = Players.LocalPlayer
  local V, CF = Vector3.new, CFrame.new
  local DUR, OUT = 6.2, 1.1       -- 整段多长、最后多久黑边退开（秒）
  local BAR = 0.115               -- 黑边各占屏高几成
  local op, armed = nil, true
  local stat = { played = 0, skipped = 0 }
  G.openingState = function() return op, stat, armed end   -- 测试用
  local reduced = false
  pcall(function() reduced = GuiService.ReducedMotionEnabled == true end)

  local gui = Instance.new("ScreenGui")
  gui.Name = "Opening"
  gui.ResetOnSpawn, gui.IgnoreGuiInset, gui.DisplayOrder, gui.Enabled = false, true, 60, false
  gui:SetAttribute("Fx", true)
  local bars = {}
  for i = 1, 2 do
    local f = Instance.new("Frame")
    f.Name = "Bar" .. i
    f.BackgroundColor3, f.BorderSizePixel = Color3.new(0, 0, 0), 0
    f.AnchorPoint, f.Position, f.Size = Vector2.new(0, i - 1), UDim2.fromScale(0, i - 1), UDim2.fromScale(1, BAR)
    f.Parent = gui
    bars[i] = f
  end
  gui.Parent = me:WaitForChild("PlayerGui")

  -- 界面收起来 / 放回来（同 Interior.lua 拍片那一套；带 Fx 属性的光学层照画）
  local hidden = {}
  local function hideUi(on)
    G.uiHidden = on or nil
    local pg = me:FindFirstChild("PlayerGui")
    if on and pg then
      for _, g in ipairs(pg:GetChildren()) do
        -- 加载画面正在自己淡出（TestLoad）：不碰它——记下来的话落地时会把它又打开
        if g:IsA("ScreenGui") and g.Enabled and not g:GetAttribute("Fx") and g.Name ~= "TestLoad" then
          hidden[g] = true
          g.Enabled = false
        end
      end
    else
      for g in pairs(hidden) do if g.Parent then g.Enabled = true end end
      table.clear(hidden)
    end
  end
  local function smooth(x)
    x = math.clamp(x, 0, 1)
    return x * x * x * (x * (x * 6 - 15) + 10)
  end
  local function finish()
    if not op then return end
    op = nil
    gui.Enabled = false
    hideUi(false)
  end
  local function start(cam, dr)
    local M = G.Map
    local want = cam.CFrame
    local L = want.LookVector
    local f = V(L.X, 0, L.Z)
    if f.Magnitude < 0.1 then return end
    f = f.Unit
    local r = V(-f.Z, 0, f.X)
    local at = dr.root.Position
    local p0 = at - f * 235 + r * 64 + V(0, 88, 0)
    local function ground(p) return M and M.height and M.height(p.X, p.Z) or 0 end
    p0 = V(p0.X, math.max(p0.Y, ground(p0) + 34), p0.Z)
    for _ = 1, 7 do   -- 后面有沙丘挡着：抬高到看得见自己的车
      if not (M and M.lineClear) or M.lineClear(p0, at + V(0, 8, 0), 16) then break end
      p0 += V(0, 28, 0)
    end
    local mid = at - f * 105 + r * 30 + V(0, 34, 0)
    mid = V(mid.X, math.max(mid.Y, ground(mid) + 14), mid.Z)
    op = { t0 = os.clock(), p0 = p0, mid = mid, look = CFrame.lookAt(p0, at + f * 420 + V(0, 26, 0)), fov = 44, last = nil }
    stat.played += 1
    hideUi(true)
    gui.Enabled = true
    for _, b in ipairs(bars) do b.Size = UDim2.fromScale(1, BAR) end
    if G.rumbleNow then pcall(G.rumbleNow) end   -- 地平线上正好闪几下（Warfx / Scars）
  end
  local function skip()
    if op and not op.fast then
      op.fast = true
      stat.skipped += 1
      local u = math.clamp((os.clock() - op.t0) / DUR, 0, 1)
      op.fu, op.ft = u, os.clock()
    end
  end
  UIS.InputBegan:Connect(function(io)
    if not op or os.clock() - op.t0 < 0.7 then return end
    local k = io.UserInputType
    if k == Enum.UserInputType.Keyboard or k == Enum.UserInputType.MouseButton1 or k == Enum.UserInputType.MouseButton2 or k == Enum.UserInputType.Touch then skip() end
  end)

  local function holding()
    if not (G.wtHold and G.wtHold()) then return false end
    local dr = G.drive
    return dr ~= nil and dr.root ~= nil and not G.preload and not (G.deathFxOn and G.deathFxOn())
  end
  local function apply(cam)
    local want, fov = cam.CFrame, op.wantFov or cam.FieldOfView
    local now = os.clock()
    local u = (now - op.t0) / DUR
    if op.fast then u = op.fu + (1 - op.fu) * math.clamp((now - op.ft) / 0.45, 0, 1) end
    if u >= 1 then
      finish()
      return
    end
    local e = smooth(u)
    local a, b, c = op.p0, op.mid, want.Position
    local pos = a * ((1 - e) * (1 - e)) + b * (2 * e * (1 - e)) + c * (e * e)
    local rot = (op.look - op.look.Position):Lerp(want - want.Position, smooth(math.clamp(u * 1.05, 0, 1)))
    local out = CF(pos) * rot
    cam.CFrame = out
    op.last = cam.CFrame
    cam.FieldOfView = op.fov + (fov - op.fov) * e
    local k = math.clamp((1 - u) * DUR / OUT, 0, 1)
    k = k * k * (3 - 2 * k)
    for _, f in ipairs(bars) do f.Size = UDim2.fromScale(1, BAR * k) end
  end

  -- 主循环里跟车镜头摆好以后叫一次（init.client.lua），渲染前最后再补一次（有别的又动过镜头的话）
  local loadedAt = 0
  function G.stepOpening()
    local S = G.S
    if not S or S.phase ~= "prep" then armed = true end
    local cam = workspace.CurrentCamera
    if not cam then return end
    if op then
      if not holding() and not op.fast then skip() end
      if op then
        op.wantFov = cam.FieldOfView
        apply(cam)
      end
      return
    end
    local TL = G.testLoadState
    if TL and TL.on then loadedAt = os.clock() return end
    if armed and not reduced and holding() and G.drive.sight ~= true and (tonumber(S.left) or 0) > DUR + 3 and os.clock() - loadedAt > 0.05 then
      armed = false
      start(cam, G.drive)
      if op then op.wantFov = cam.FieldOfView apply(cam) end
    end
  end
  pcall(function()
    RunService:BindToRenderStep("IAOpening", Enum.RenderPriority.Last.Value + 6, function()
      -- 主循环以后又有别的模块把镜头摆回了车后面：再混一遍（震屏只抖一点点，不算）
      local cam = workspace.CurrentCamera
      if op and op.last and cam and (cam.CFrame.Position - op.last.Position).Magnitude > 4 then apply(cam) end
    end)
  end)
end

return Opening

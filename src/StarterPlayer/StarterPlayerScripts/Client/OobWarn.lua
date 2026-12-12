--!optimize 2
-- 全面大战场（客户端）——开出交战区的警告（12-06，用户「交战区有点小 衔接有点不自然」，照战雷）
--   战雷：交战区边上没有墙，界线只画在小地图上；车开出界，屏幕上方正中一行大红字「返回战场！」，下面读秒（30 秒），
--   最后 10 秒字一闪一闪；读完车判毁。开回界里就消失。
--   读秒在服务器（Armor.lua oobStep）：剩几秒写在车的 Oob 属性上（整数秒），这里照着画。飞机的出界在平显上写（Fly.lua / WtFlight），不归这里
local OobWarn = {}

function OobWarn.init(G)
  local Players = game:GetService("Players")
  local RunService = game:GetService("RunService")
  local RS = game:GetService("ReplicatedStorage")
  local TH = require(RS:WaitForChild("Theme"))
  local player = Players.LocalPlayer
  local RED = Color3.fromRGB(236, 58, 44)

  local gui = Instance.new("ScreenGui")
  gui.Name = "OobWarn"
  gui.ResetOnSpawn = false
  gui.IgnoreGuiInset = true
  gui.DisplayOrder = 8
  gui.Enabled = false
  gui.Parent = player:WaitForChild("PlayerGui")
  local box = Instance.new("Frame")
  box.Name = "Box"
  box.BackgroundTransparency = 1
  box.AnchorPoint = Vector2.new(0.5, 0)
  box.Position = UDim2.new(0.5, 0, 0.2, 0)
  box.Size = UDim2.fromOffset(640, 96)
  box.Parent = gui
  local function label(name, y, h, size, font)
    local l = Instance.new("TextLabel")
    l.Name = name
    l.BackgroundTransparency = 1
    l.Position = UDim2.fromOffset(0, y)
    l.Size = UDim2.new(1, 0, 0, h)
    l.Font = font
    l.TextSize = size
    l.TextColor3 = RED
    l.TextStrokeColor3 = Color3.new(0, 0, 0)
    l.TextStrokeTransparency = 0.35
    l.Text = ""
    l.Parent = box
    return l
  end
  local title = label("Title", 0, 44, TH.S.huge or 42, TH.F.title or Enum.Font.Roboto)
  local count = label("Count", 48, 34, TH.S.big or 29, TH.F.bold or Enum.Font.Roboto)

  local function T(k, ...) return G.T and G.T(k, ...) or k end
  -- 现在开着的地面车的 Oob（服务器写的整数秒；没出界是 nil）
  local function secsLeft()
    local st = G.drive
    local em = st and st.em
    if not em or not em.Parent then return nil end
    local v = em:GetAttribute("Oob")
    return type(v) == "number" and v or nil
  end
  G.oobWarnLeft = secsLeft   -- 测试用

  local shown = nil
  RunService.RenderStepped:Connect(function()
    local left = secsLeft()
    if left == nil then
      if shown ~= nil then
        shown = nil
        gui.Enabled = false
      end
      return
    end
    if shown ~= left then
      shown = left
      title.Text = T("ui.oobBig")
      count.Text = string.format("%d:%02d", math.floor(left / 60), left % 60)
    end
    gui.Enabled = true
    -- 最后 10 秒一闪一闪（一秒亮暗各半）
    local blink = left <= 10 and (os.clock() % 0.5) > 0.25
    local tr = blink and 1 or 0
    title.TextTransparency, title.TextStrokeTransparency = tr, blink and 1 or 0.35
    count.TextTransparency, count.TextStrokeTransparency = tr, blink and 1 or 0.35
  end)
end

return OobWarn

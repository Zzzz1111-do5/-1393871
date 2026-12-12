--!optimize 2
-- 沙盘建国（客户端）——进游戏的标题页（第八十三包：建国独立成一个游戏，用户 12-12「把那个完善好作为一个新的游戏」）。
--   一进来先盖一整屏不透明的深底（规范：盖住画面的页面不透明）：正中游戏名（中文界面只写中文、英文界面只写英文——规范不要「中文底下挂一行小英文」），
--   一道细线，下面一行「铺首都」和一根 2 像素的进度条（琥珀 = 进行中），右下角构建标记（看新脚本换没换上）。
--   首都的地形、楼都铺好（Capital.lua 发 capReady）再淡出——原来进服先看见首都的地形一块一块冒出来。最少停 1.6 秒，不一闪而过。
--   只在进服第一次进首都时出现；打完一局回首都不再出（结算页「回首都」那一下就切过去）
local Title = {}

function Title.init(C)
  local Players = game:GetService("Players")
  local D, Th = C.D, C.Theme
  local T, F, S = Th.C, Th.F, Th.S
  local L = C.G.L or function(zh) return zh end
  local U2 = UDim2.new
  local pg = Players.LocalPlayer:WaitForChild("PlayerGui")
  local name = D.GAME or { zh = "沙盘建国", en = "Sandtable Nations" }
  C.gameName = L(name.zh, name.en)

  local gui = Instance.new("ScreenGui")
  gui.Name = "RtsTitle"
  gui.ResetOnSpawn = false
  gui.IgnoreGuiInset = true
  gui.DisplayOrder = 30   -- 盖住首都界面（6）、弹窗（10）
  gui.Parent = pg

  local function frame(parent, size, pos, col, tr)
    local f = Instance.new("Frame")
    f.BorderSizePixel = 0
    f.Size, f.Position = size, pos
    f.BackgroundColor3 = col
    f.BackgroundTransparency = tr or 0
    f.Parent = parent
    return f
  end
  local function text(parent, str, size, font, col, xa, pos, sz)
    local t = Instance.new("TextLabel")
    t.BackgroundTransparency = 1
    t.Text = str
    t.TextSize = size
    t.Font = font
    t.TextColor3 = col
    t.TextXAlignment = xa or Enum.TextXAlignment.Center
    t.Position, t.Size = pos, sz
    t.Parent = parent
    return t
  end

  local bg = frame(gui, U2(1, 0, 1, 0), U2(), T.BG, 0)
  bg.Active = true   -- 挡住下面的点击
  local box = frame(bg, U2(0, 420, 0, 150), U2(0.5, 0, 0.5, -20), T.BG, 1)
  box.AnchorPoint = Vector2.new(0.5, 0.5)
  local titleT = text(box, C.gameName, S.huge, F.title, T.TEXT, nil, U2(0, 0, 0, 0), U2(1, 0, 0, 52))
  local rule = frame(box, U2(0, 280, 0, 1), U2(0.5, -140, 0, 70), T.LINE, Th.A.line)
  local status = text(box, L("铺首都", "Building the capital"), S.small, F.cond, T.MUTE, nil, U2(0, 0, 0, 88), U2(1, 0, 0, 18))
  local track = frame(box, U2(0, 280, 0, 2), U2(0.5, -140, 0, 114), T.LINE, 0.88)
  local fill = frame(track, U2(0, 0, 1, 0), U2(), T.WARN, 0)
  local stamp = text(bg, tostring(C.G.Config and C.G.Config.Build or ""), S.tiny, F.mono, T.FAINT, Enum.TextXAlignment.Right,
    U2(1, -320, 1, -28), U2(0, 300, 0, 16))
  C.titleGui = gui

  local shownAt = os.clock()
  local shown = 0
  local done = false
  local function setProgress(f)
    f = math.clamp(f, 0, 1)
    if f < shown then return end   -- 只往前走
    shown = f
    Th.tween(fill, { Size = U2(f, 0, 1, 0) }, Th.T and Th.T.num or 0.22)
  end
  C.on("capLoading", function(f) if not done then setProgress(f * 0.9) end end)

  local function finish()
    if done then return end
    done = true
    setProgress(1)
    task.delay(math.max(0, 1.6 - (os.clock() - shownAt)), function()
      local dur = 0.6
      Th.tween(bg, { BackgroundTransparency = 1 }, dur)
      for _, o in ipairs({ titleT, status, stamp }) do Th.tween(o, { TextTransparency = 1 }, dur) end
      for _, o in ipairs({ rule, track, fill }) do Th.tween(o, { BackgroundTransparency = 1 }, dur) end
      task.delay(dur + 0.05, function()
        bg.Active = false
        gui.Enabled = false
        C.emit("titleDone")
      end)
    end)
  end
  C.on("capReady", finish)
  -- 首都铺不起来（出错）也别一直挡着：最多 25 秒
  task.delay(25, finish)
  -- 一进来就是别人在打的一局（观战）也一样淡出
  C.on("matchStart", function() if (C.you or 0) ~= 0 then finish() end end)
  function C.titleShowing() return not done end
end

return Title

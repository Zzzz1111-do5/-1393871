--!optimize 2
-- Roblox全面大战场（客户端）——机库里选涂装、贴花（用户 11-25「全部都做」⑯）
--   配弹窗口的「涂装」/ 整备的「涂装」（调 G.openSkin(科技树的键)）：六种涂装（色块，左边的车图跟着变色）、战术号码（三位数，留空就不贴）、国徽开关；
--   选了就发服务器（WtMatch.lua G.ACT.wtSkinSet），这一局里出这辆车按它；画法在 View.lua（零件拼的车直接上色，原模型乘色调）
--   12-27：窗口框、钢板、图标换成 UiKit（G.Kit）那一套
local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")

local WtSkin = {}

function WtSkin.init(G)
  local SK = require(RS:WaitForChild("WtSkins"))
  local TT = require(RS:WaitForChild("TechTree"))
  local me = Players.LocalPlayer
  local RGB, UD2, V2 = Color3.fromRGB, UDim2.new, Vector2.new
  local function T(k, ...) return G.T and G.T(k, ...) or k end
  local TH, K = G.Theme, G.Kit
  local C, S = TH.C, TH.S

  local gui = Instance.new("ScreenGui")
  gui.Name = "WtSkin"
  gui.ResetOnSpawn = false
  gui.IgnoreGuiInset = true
  gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
  gui.DisplayOrder = 14
  gui.Enabled = false
  gui.Parent = me:WaitForChild("PlayerGui")

  local saved = {}   -- 键 → { c, n, e }
  local layer = nil
  local function close()
    if layer then layer:Destroy() layer = nil end
    gui.Enabled = false
  end
  -- 迷彩色块：底色上几块圆角斑（不能转角度：转了的零件不受裁剪）
  local BLOB = { { 0.02, 0.08, 0.4, 0.34, 1 }, { 0.52, -0.1, 0.36, 0.4, 2 }, { 0.3, 0.36, 0.42, 0.3, 2 }, { 0.72, 0.42, 0.4, 0.36, 1 }, { -0.1, 0.6, 0.34, 0.44, 2 }, { 0.3, 0.74, 0.36, 0.34, 1 } }
  function G.openSkin(key)
    close()
    local it = TT.get and TT.get(key)
    local cur = saved[key] or { c = "std", n = nil, e = true }
    gui.Enabled = true
    local W, H = 640, 356
    local panel
    layer, panel = K.dialog(gui, "SkinPanel", W, H)
    K.fit(panel, W, H)
    K.frameUp(panel, { icon = "skin", title = T("wsk.title"), sub = it and T("tree." .. key) or key, close = close, closeName = "CloseX" })
    -- 左边：车图（跟着涂装变色调）
    local bay = K.mk("Frame", panel, "Bay", 1)
    bay.Size, bay.Position, bay.ClipsDescendants = UD2(0, 232, 0, 178), UD2(0, 16, 0, 60), true
    K.skin(bay, "well", { hi = false, line = Color3.new(1, 1, 1), lineT = 0.88 })
    K.pool(bay, UD2(1.1, 0, 1.3, 0), UD2(0.5, 0, 0.54, 0), RGB(255, 236, 206), 0.62, 0)
    local pic = K.mk("ImageLabel", bay, "Pic", 2)
    pic.BackgroundTransparency, pic.ScaleType, pic.AnchorPoint = 1, Enum.ScaleType.Fit, V2(0.5, 0.5)
    pic.Size, pic.Position = UD2(1.06, 0, 1, 0), UD2(0.5, 0, 0.5, 0)
    if it and G.techPicOn then pcall(G.techPicOn, pic, it) end
    -- 右边：六种涂装，三个一行
    local sw = {}
    local function redraw()
      for k, b in pairs(sw) do
        local on = cur.c == k
        local st = b:FindFirstChild("SkinS")
        if st then st.Color, st.Transparency = on and C.WARN or RGB(6, 7, 8), on and 0 or 0.3 end
        b.Pick.Visible = on
        b.Nm.TextColor3 = on and C.TEXT or C.MUTE
      end
      local tint = SK.CAMO[cur.c] and SK.CAMO[cur.c].tint
      TH.tween(pic, { ImageColor3 = tint or Color3.new(1, 1, 1) }, "ui", "out")
    end
    local function send()
      saved[key] = { c = cur.c, n = cur.n, e = cur.e }
      G.R.Act:FireServer("wtSkinSet", key, cur.c, cur.n or false, cur.e == true)   -- 没号码传 false（服务器 tonumber 认成没有）
      redraw()
    end
    local TW, TH2 = 114, 85
    for i, k in ipairs(SK.ORDER) do
      local M = SK.CAMO[k]
      local b = K.mk("TextButton", panel, "Camo_" .. k, 1)
      b.Text, b.AutoButtonColor = "", false
      b.Size, b.Position = UD2(0, TW, 0, TH2), UD2(0, 264 + ((i - 1) % 3) * (TW + 9), 0, 60 + math.floor((i - 1) / 3) * (TH2 + 8))
      K.skin(b, "card")
      local sm = K.mk("Frame", b, "Swatch", 1)
      sm.Size, sm.Position, sm.ClipsDescendants = UD2(1, -10, 1, -31), UD2(0, 5, 0, 5), true
      sm.BackgroundColor3 = M.base or RGB(74, 80, 66)
      if M.dark then
        for _, q in ipairs(BLOB) do
          local f = K.mk("Frame", sm, "Blob", 1)
          f.Position, f.Size = UDim2.fromScale(q[1], q[2]), UDim2.fromScale(q[3], q[4])
          f.BackgroundColor3 = (q[5] == 1) and M.dark or M.light
          TH.corner(f, 9)
        end
      end
      local shade = K.mk("Frame", sm, "Shade", 2)   -- 上亮下暗：像喷在钢板上，不像色卡
      shade.Size, shade.BackgroundColor3 = UDim2.fromScale(1, 1), Color3.new(0, 0, 0)
      local g = Instance.new("UIGradient")
      g.Rotation, g.Transparency = 90, NumberSequence.new(1, 0.5)
      g.Parent = shade
      local l = K.text(b, G.L(M.zh, M.en), S.small, C.MUTE, UD2(1, -10, 0, 22), UD2(0, 5, 1, -25), Enum.TextXAlignment.Center)
      l.Name = "Nm"
      local pk = K.mk("Frame", b, "Pick", 3)
      pk.Size, pk.Position, pk.BackgroundColor3, pk.Visible = UD2(1, 0, 0, 2), UD2(0, 0, 1, -2), C.WARN, false
      b.MouseEnter:Connect(function() if cur.c ~= k then TH.tween(l, { TextColor3 = C.TEXT }, "hover", "hover") end end)
      b.MouseLeave:Connect(function() if cur.c ~= k then TH.tween(l, { TextColor3 = C.MUTE }, "hover", "hover") end end)
      b.MouseButton1Click:Connect(function() cur.c = k send() end)
      sw[k] = b
    end
    -- 战术号码
    local y = 254
    K.text(panel, T("wsk.no"), S.small, C.MUTE, UD2(0, 130, 0, 34), UD2(0, 16, 0, y))
    local box = K.mk("Frame", panel, "NoBox", 1)
    box.Size, box.Position = UD2(0, 88, 0, 34), UD2(0, 160, 0, y)
    K.skin(box, "well", { hi = false, line = Color3.new(1, 1, 1), lineT = 0.8 })
    local tb = Instance.new("TextBox")
    tb.Name = "TacNo"
    tb.Size, tb.BackgroundTransparency, tb.BorderSizePixel = UDim2.fromScale(1, 1), 1, 0
    tb.Text, tb.PlaceholderText = cur.n and string.format("%03d", cur.n) or "", "213"
    tb.TextSize, tb.Font, tb.TextColor3, tb.PlaceholderColor3 = S.title, TH.F.num, C.TEXT, C.FAINT
    tb.ClearTextOnFocus = false
    tb.ZIndex = 2
    tb.Parent = box
    tb.FocusLost:Connect(function()
      local n = tonumber(string.match(tb.Text or "", "%d+") or "")
      cur.n = n and math.clamp(n, 0, 999) or nil
      tb.Text = cur.n and string.format("%03d", cur.n) or ""
      send()
    end)
    -- 国徽
    local eb, ep
    eb, ep = K.button(panel, { name = "Emblem", icon = "fav", iconSize = 16, text = T(cur.e and "wsk.embOn" or "wsk.embOff"), size = UD2(0, 180, 0, 34), pos = UD2(0, 264, 0, y), onClick = function()
      cur.e = not cur.e
      ep.label.Text = T(cur.e and "wsk.embOn" or "wsk.embOff")
      ep.set(cur.e)
      send()
    end })
    ep.set(cur.e)
    K.button(panel, { name = "Close", icon = "ok", iconSize = 16, text = T("wta2.close"), kind = "main", align = "center", size = UD2(0, 150, 0, 34), pos = UD2(1, -166, 1, -46), onClick = close })
    layer.Visible = true
    redraw()
    if not saved[key] then send() end
  end
  G.closeSkin = close
  G.frameConn("WtSkin", function()
    if layer and G.S and G.S.alive then close() end
  end)
end

return WtSkin

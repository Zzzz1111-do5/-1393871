--!optimize 2
-- 机库主页的版面（用户 12-27：「你现在开始优化这个游戏的整套ui 增强代入感」「目前这套ui做的太不像真正的游戏了」）
--   TechUI.lua 管数据和规矩（阵容、研究、出击），这里只管长什么样，部件从 UiKit.lua（G.Kit）取：
--   · 顶上一整条钢板：左边军衔牌、名字、经验条、主菜单 / 观战；正中「加入战斗」挂在钢板下沿；右边金币、帮助、设置。Roblox 自己的按钮也落在这条钢板上
--   · 「加入战斗」下面一块小牌：这一局的地图（点了投下一局的图）、阶段和时间、战斗等级
--   · 左边选中这一辆的档案：国旗、等级、战斗等级、名字、车种，几行性能（图标 + 名字 + 数值 + 一条细槽，换车时条子滑到新的值）
--   · 右边一列能做的事（图标 + 名字 + 右头的现状：改装 5/12、乘员 3 级）
--   · 底下一条：科技树把手、各国页签、飞行单位数；再下面五张车卡
--   版面按 ui 那一层的画布排（1280 宽；矮而宽的窗口按 580 高排，字比原来大），H.layout() 跟着窗口走
local Players = game:GetService("Players")
local HangarUi = {}

function HangarUi.build(G, H, A)
  local K, TH = G.Kit, G.Theme
  local C, S = TH.C, TH.S
  local L, mobile, ui, hangar, mid, M0 = A.L, A.mobile, A.ui, A.hangar, A.mid, A.M0
  local RGB = Color3.fromRGB
  local CENTER, RIGHT = Enum.TextXAlignment.Center, Enum.TextXAlignment.Right
  local mk = K.mk
  local HEAD = RGB(232, 235, 236)   -- 标题、车名：比正文再亮一点

  ---------------------------------------------------------------- 尺寸
  local BH = mobile and 46 or 62                      -- 顶栏钢板的高（Roblox 自己的顶栏更高时跟着高：layoutTop）
  local JW, JH = mobile and 172 or 252, mobile and 50 or 66   -- 「加入战斗」：比顶栏高一截，下沿挂出来
  local SG, SH, BM, DH = mobile and 6 or 8, mobile and 88 or 116, mobile and 8 or 14, mobile and 28 or 36
  local PY = BH + (mobile and 14 or 30)               -- 左右两块面板的上沿
  H.barH, H.TY, H.TH = BH, 0, BH + (mobile and 6 or 10)   -- TY + TH：顶栏连同挂出来的主按钮到哪（科技树窗口的上沿从它算起）
  H.SG, H.SH = SG, SH
  H.SW = mobile and 152 or 238
  H.dockTop = BM + SH + 8 + DH                       -- 底下那一整块的高（科技树窗口下沿停在它上面）
  H.winBottom = H.dockTop + 8

  -- 四角压暗：视线收到中间的车上
  K.tex(ui, K.TX.vign, "Vignette", 0, 0.42)

  ---------------------------------------------------------------- 顶栏
  local top = mk("Frame", ui, "TopRow", 2)
  top.Size, top.BackgroundTransparency = UDim2.fromScale(1, 1), 1
  H.top = top
  local topScale = Instance.new("UIScale")
  topScale.Parent = top
  local bar = mk("Frame", top, "Bar", 0)
  bar.Size = UDim2.new(1, 0, 0, BH)
  K.shadow(bar, 34, 0.45)
  local barP = mk("Frame", bar, "Plate", 0)
  barP.Size = UDim2.new(1, 8, 1, 4)
  barP.Position = UDim2.fromOffset(-4, -4)
  K.skin(barP, "bar", { hi = false, r = 0 })
  K.line(bar, UDim2.new(1, 0, 0, 1), UDim2.new(0, 0, 1, -1), 0.8, Color3.new(1, 1, 1), 1, true)   -- 下沿一线反光
  local function barItem(o)   -- 放在顶栏里、竖着居中
    o.AnchorPoint = Vector2.new(o.AnchorPoint.X, 0.5)
    o.Position = UDim2.new(o.Position.X.Scale, o.Position.X.Offset, 0.5, 0)
    o.Parent = bar
    return o
  end
  -- 左：军衔牌 + 名字 + 经验条
  local RK = mobile and 34 or 44
  local lv = mk("Frame", bar, "Level", 2)
  lv.Size = UDim2.fromOffset(RK, RK)
  K.skin(lv, "well", { hi = false, line = Color3.new(1, 1, 1), lineT = 0.72, t = 0.02 })
  barItem(lv)
  local lvT = K.text(lv, "1", mobile and 18 or 23, C.WARN, UDim2.fromScale(1, 1), nil, CENTER, "num")
  H.lvT = lvT
  local NMW = mobile and 104 or 158
  local who = mk("Frame", bar, "Who", 2)
  who.Size, who.BackgroundTransparency = UDim2.fromOffset(NMW, RK), 1
  barItem(who)
  local nmL = K.text(who, "", mobile and S.small or S.body, HEAD, UDim2.new(1, 0, 0, mobile and 16 or 19), UDim2.fromOffset(0, mobile and 0 or 2))
  nmL.Name = "PlayerName"
  pcall(function() nmL.Text = Players.LocalPlayer.DisplayName end)
  local xpBg, setXp = K.bar(who, UDim2.new(1, 0, 0, 4), UDim2.fromOffset(0, mobile and 18 or 24), C.WARN, 2)
  xpBg.Name = "Xp"
  H.setXp = setXp
  H.xpT = K.text(who, "", S.tiny, C.MUTE, UDim2.new(1, 0, 0, 14), UDim2.fromOffset(0, mobile and 22 or 30), nil, "num")
  H.xpT.Name = "XpT"
  -- 主菜单、观战
  local navs = {}
  local NW = mobile and 92 or 112
  for i, n in ipairs({
    { "NavMenu", "menu", L("主菜单", "Main menu"), function() if G.showMenu then G.showMenu() end end },
    { "NavSpec", "spectate", L("观战", "Spectate"), function() if G.wtSpecStart then G.wtSpecStart() end end },
  }) do
    local b, p = K.button(bar, { name = n[1], icon = n[2], text = n[3], kind = "tab", size = UDim2.fromOffset(NW, mobile and 32 or 40), z = 2, onClick = n[4] })
    barItem(b)
    navs[i] = { b = b, p = p }
  end
  G.hangarHasSpec = true   -- WtCam.lua：机库顶上已经有「观战」，它自己那个按钮不画

  -- 正中：「加入战斗」（全屏唯一的主按钮：橙色烤漆钢板，比顶栏高一截、挂在下沿）
  local go = Instance.new("TextButton")
  go.Name = "HangarGo"
  go.Text, go.AutoButtonColor, go.ZIndex = "", false, 4
  go.AnchorPoint = Vector2.new(0.5, 0)
  go.Size, go.Position = UDim2.fromOffset(JW, JH), UDim2.new(0.5, 0, 0, BH + (mobile and 6 or 10) - JH)
  K.skin(go, "go", { r = 3, line = RGB(14, 15, 16), lineT = 0 })
  pcall(function() go.SkinS.Thickness = mobile and 3 or 4 end)   -- 深色的边框：像嵌在顶栏里的一块
  local goT = K.text(go, L("加入战斗", "TO BATTLE"), mobile and 19 or 25, RGB(255, 249, 240), UDim2.new(1, 0, 0, JH - (mobile and 18 or 24)), UDim2.fromOffset(0, mobile and 3 or 5), CENTER)
  goT.Name = "GoT"
  goT.TextStrokeColor3, goT.TextStrokeTransparency = RGB(66, 26, 0), 0.5
  local goSub = K.text(go, "", mobile and S.tiny or S.small, RGB(255, 226, 194), UDim2.new(1, -16, 0, 16), UDim2.new(0, 8, 1, mobile and -18 or -23), CENTER)
  goSub.Name = "GoSub"
  goSub.TextStrokeColor3, goSub.TextStrokeTransparency = RGB(66, 26, 0), 0.65
  go.Parent = top
  H.goBtn, H.goT, H.goSub = go, goT, goSub
  H.go0 = { parent = top, size = go.Size, pos = go.Position, anchor = go.AnchorPoint, tSize = goT.Size, tPos = goT.Position, tTs = goT.TextSize, sPos = goSub.Position, sTs = goSub.TextSize }
  K.sweep(go)
  local look, over, down = nil, false, false
  local function paintGo(t)
    local p = K.PL[(look == "on") and "go" or "btn"]
    local k = (over and 0.12 or 0) - (down and 0.18 or 0)
    local col = (look == "off") and p.col:Lerp(Color3.new(0, 0, 0), 0.25) or ((k >= 0) and p.col:Lerp(Color3.new(1, 1, 1), k) or p.col:Lerp(Color3.new(0, 0, 0), -k))
    TH.tween(go, { BackgroundColor3 = col }, t or "hover", "hover")
  end
  -- on 能按（橙）/ cancel 排队中、再按取消（深灰）/ off 不能按（更暗、字灰）
  H.goLook = function(l)
    if look == l then return end
    look = l
    K.skin(go, (l == "on") and "go" or "btn", { r = 3, line = RGB(14, 15, 16), lineT = 0 })
    goT.TextColor3 = (l == "off") and C.MUTE or RGB(255, 249, 240)
    goT.TextStrokeTransparency = (l == "on") and 0.5 or 1
    goSub.TextColor3 = (l == "on") and RGB(255, 226, 194) or C.MUTE
    goSub.TextStrokeTransparency = (l == "on") and 0.65 or 1
    go:SetAttribute("Look", l)
    paintGo(0)
  end
  H.goLook("on")
  go.MouseEnter:Connect(function() over = true paintGo() end)
  go.MouseLeave:Connect(function() over, down = false, false paintGo() end)
  go.MouseButton1Down:Connect(function() down = true paintGo(0.05) end)
  go.MouseButton1Up:Connect(function() down = false paintGo() end)
  go.Activated:Connect(A.onGo)

  -- 这一局：地图、阶段和时间、战斗等级（点了投下一局的图）
  local MW, MH = mobile and 250 or 336, mobile and 40 or 48
  local MY = BH + (mobile and 12 or 20)
  local card = mk("Frame", top, "Match", 3)
  card.AnchorPoint = Vector2.new(0.5, 0)
  card.Size, card.Position = UDim2.fromOffset(MW, MH), UDim2.new(0.5, 0, 0, MY)
  K.back(card, "panel", { t = 0.12, spread = 20 })
  H.match = card
  local pin = K.icon(card, "map", mobile and 17 or 20, C.MUTE, true)
  pin.AnchorPoint, pin.Position = Vector2.new(0, 0.5), UDim2.new(0, 12, 0.5, 0)
  local mx = mobile and 38 or 44
  H.mapT = K.text(card, "", S.body, HEAD, UDim2.new(1, -mx - 34, 0, 20), UDim2.fromOffset(mx, mobile and 2 or 5))
  H.mapT.Name = "MapT"
  H.phaseT = K.text(card, "", S.small, C.MUTE, UDim2.new(1, -mx - 34, 0, 17), UDim2.fromOffset(mx, mobile and 20 or 25), nil, "num")
  H.phaseT.Name = "Phase"
  H.brT = K.text(card, "", S.small, C.TEXT, UDim2.fromOffset(120, 17), UDim2.new(1, -154, 0, mobile and 20 or 25), RIGHT, "num")
  H.brT.Name = "MatchBr"
  local chev = K.icon(card, "down", 15, C.MUTE, true)
  chev.AnchorPoint, chev.Position = Vector2.new(1, 0.5), UDim2.new(1, -11, 0.5, 0)
  H.mapChev = chev
  local mapB = Instance.new("TextButton")
  mapB.Name = "MapVote"
  mapB.AutoButtonColor, mapB.BackgroundTransparency, mapB.Text, mapB.ZIndex = false, 1, "", 5
  mapB.Size = UDim2.fromScale(1, 1)
  mapB.Parent = card
  H.mapB = mapB
  local qt, _, qf = K.bar(card, UDim2.new(1, -4, 0, 3), UDim2.new(0, 2, 1, -5), C.WARN, 3)
  qt.Name, qt.Visible = "QueueProgress", false
  H.queueTrack, H.queueFill = qt, qf
  H.terrain = K.text(card, "", S.small, C.MUTE, UDim2.new(1, 0, 0, 18), UDim2.new(0, 0, 1, 4), CENTER)
  H.terrain.Name = "TerrainStatus"
  H.terrain.TextStrokeTransparency = 0.5
  local list = mk("Frame", top, "MapList", 30)
  list.AnchorPoint = Vector2.new(0.5, 0)
  list.Size, list.Position = UDim2.fromOffset(MW, 10), UDim2.new(0.5, 0, 0, MY + MH + 6)
  list.Visible, list.Active = false, true
  K.back(list, "panel", { t = 0.02 })
  local inner = mk("Frame", list, "Rows", 2)
  inner.Size, inner.BackgroundTransparency = UDim2.fromScale(1, 1), 1
  H.mapList = list
  local function setList(on)
    if list.Visible == on then return end
    list.Visible = on
    TH.tween(chev, { Rotation = on and 180 or 0 }, "ui", "out")
  end
  H.closeMapList = function() setList(false) end
  mapB.MouseEnter:Connect(function() if mapB.Active then TH.tween(H.mapT, { TextColor3 = C.WARN }, "hover", "hover") end end)
  mapB.MouseLeave:Connect(function() TH.tween(H.mapT, { TextColor3 = HEAD }, "hover", "hover") end)
  mapB.MouseButton1Click:Connect(function()
    if not A.canVote() then setList(false) return end
    if not list.Visible then
      for _, c in ipairs(inner:GetChildren()) do c:Destroy() end
      local rows = A.mapRows()
      for i, r in ipairs(rows) do   -- { id, 名字, 右头的字, 高亮 }
        local b, p = K.button(inner, { name = "Map_" .. r.id, icon = "map", iconSize = 16, text = r.name, value = r.tag, valueW = 96, kind = "tab",
          size = UDim2.new(1, -8, 0, 34), pos = UDim2.fromOffset(4, 4 + (i - 1) * 36), onClick = function()
            A.pickMap(r.id)
            setList(false)
          end })
        b.ZIndex = 31
        if r.cur then p.set(true) end
      end
      list.Size = UDim2.fromOffset(MW, 6 + #rows * 36)
    end
    setList(not list.Visible)
  end)
  -- 局内选车时才出来：「退出战斗」
  local lb = K.button(top, { name = "LeaveMatch", icon = "leave", text = L("退出战斗", "Leave battle"), size = UDim2.fromOffset(mobile and 124 or 148, mobile and 28 or 32),
    pos = UDim2.new(0.5, 0, 0, MY + MH + 26), anchor = Vector2.new(0.5, 0), ts = S.small, onClick = A.leave })
  lb.Visible = false
  H.leaveBtn = lb

  -- 右：金币 + 「+」、帮助、设置
  local IB = mobile and 34 or 40
  local setB = K.button(bar, { name = "SettingsBtn", icon = "settings", iconSize = mobile and 19 or 22, kind = "tab", size = UDim2.fromOffset(IB, IB), z = 2, onClick = function() if G.openSettings then G.openSettings() end end })
  local helpB = K.button(bar, { name = "HelpBtn", icon = "help", iconSize = mobile and 19 or 22, kind = "tab", size = UDim2.fromOffset(IB, IB), z = 2, onClick = function() A.help() end })
  setB.AnchorPoint, helpB.AnchorPoint = Vector2.new(1, 0), Vector2.new(1, 0)
  setB.Position, helpB.Position = UDim2.new(1, -M0 + 6, 0, 0), UDim2.new(1, -M0 + 6 - IB - 2, 0, 0)
  barItem(setB)
  barItem(helpB)
  for _, t in ipairs({ { setB, L("设置", "Settings") }, { helpB, L("帮助", "Help") } }) do   -- 只有图标的键：放上去底下出一行字
    local tip = K.text(t[1], t[2], S.small, C.TEXT, UDim2.fromOffset(120, 18), UDim2.new(0.5, -60, 1, 14), CENTER)
    tip.Name, tip.Visible, tip.TextStrokeTransparency = "Tip", false, 0.4
    t[1].MouseEnter:Connect(function() tip.Visible = true end)
    t[1].MouseLeave:Connect(function() tip.Visible = false end)
  end
  local CWd = mobile and 122 or 150
  local coin = mk("Frame", bar, "Coins", 2)
  coin.AnchorPoint = Vector2.new(1, 0)
  coin.Size, coin.Position = UDim2.fromOffset(CWd, mobile and 28 or 34), UDim2.new(1, -M0 + 6 - 2 * IB - 14, 0, 0)
  K.skin(coin, "well", { hi = false, line = Color3.new(1, 1, 1), lineT = 0.84 })
  barItem(coin)
  local disc = K.icon(coin, "circle-dashed", mobile and 17 or 19, C.WARN, true)
  disc.AnchorPoint, disc.Position = Vector2.new(0, 0.5), UDim2.new(0, 9, 0.5, 0)
  H.coinT = K.text(coin, "", S.sub - 1, HEAD, UDim2.new(1, -70, 1, 0), UDim2.fromOffset(mobile and 32 or 36, 0), nil, "num")
  local plus = K.button(coin, { name = "CoinShopBtn", icon = "add", iconSize = 16, size = UDim2.new(0, mobile and 26 or 30, 1, -4), pos = UDim2.new(1, -2, 0, 2), anchor = Vector2.new(1, 0),
    onClick = function() if G.openCoinShop then G.openCoinShop() end end })
  plus.ZIndex = 3
  H.spT = K.text(bar, "", S.body, C.TEXT, UDim2.fromOffset(104, 22), UDim2.new(1, -M0 + 6 - 2 * IB - 14 - CWd - 14, 0, 0), RIGHT, "num")
  H.spT.Name, H.spT.ZIndex = "SpChip", 2
  H.spT.AnchorPoint = Vector2.new(1, 0)
  barItem(H.spT)

  -- 顶栏排版：左边那组从 Roblox 自己的按钮右边开始（TopbarInset）；窄了先把导航收成只有图标，再窄整条等比缩小
  local function layoutTop()
    local W = 0
    pcall(function() W = ui.AbsoluteSize.X end)
    if not (W and W > 0) then W = 1280 * (H.uiS or 1) end
    local px = H.uiS or 1   -- ui 这一层 1 个单位是几个屏幕像素
    local inset, insetH = 0, 0
    pcall(function()
      local r = game:GetService("GuiService").TopbarInset
      if r then inset, insetH = r.Min.X, r.Max.Y end
    end)
    local rightW = 2 * IB + CWd + 26 + M0 + 12
    local sc, lx, icons = 1, M0, false
    for _ = 1, 3 do
      lx = math.max(M0, inset / (px * sc) + 10)
      local full = lx + RK + 12 + NMW + 16 + 2 * NW + 4 + 16 + JW / 2
      local slim = full - 2 * (NW - IB)
      icons = full * sc > W / 2 / px
      sc = math.min(1, (W / 2 / px) / math.max(icons and slim or full, rightW + 12 + JW / 2))
    end
    topScale.Scale = sc
    top.Size = UDim2.fromScale(1 / sc, 1 / sc)
    local x = lx
    lv.Position = UDim2.new(0, x, 0.5, 0)
    x += RK + 12
    who.Position = UDim2.new(0, x, 0.5, 0)
    x += NMW + 16
    for _, n in ipairs(navs) do
      n.p.label.Visible = not icons
      n.b.Size = UDim2.fromOffset(icons and IB or NW, n.b.Size.Y.Offset)
      n.b.Position = UDim2.new(0, x, 0.5, 0)
      x += (icons and IB or NW) + 4
    end
    -- Roblox 的顶栏比这条钢板高：钢板跟着加高（它的按钮落在钢板上，不悬在 3D 画面里）
    local bh = BH
    if insetH > 0 then bh = math.clamp(math.ceil(insetH / (px * sc)) + 2, BH, BH + 26) end
    bar.Size = UDim2.new(1, 0, 0, bh)
    local dy = bh - BH
    if not H.goBR then go.Position = UDim2.new(0.5, 0, 0, bh + (mobile and 6 or 10) - JH) end
    H.go0.pos = UDim2.new(0.5, 0, 0, bh + (mobile and 6 or 10) - JH)
    card.Position = UDim2.new(0.5, 0, 0, MY + dy)
    list.Position = UDim2.new(0.5, 0, 0, MY + dy + MH + 6)
    lb.Position = UDim2.new(0.5, 0, 0, MY + dy + MH + 26)
    H.topScale, H.barH, H.TH = sc, bh * sc, (bh + (mobile and 6 or 10)) * sc
  end
  H.layoutTop = layoutTop

  ---------------------------------------------------------------- 左：选中这一辆的档案
  local BW = mobile and 262 or 332
  local box = mk("Frame", mid, "Selected", 2)
  box.Size, box.Position = UDim2.fromOffset(BW, 280), UDim2.fromOffset(M0, PY)
  box.Active = true
  K.back(box, "panel", { t = 0.1 })
  H.selBox = box
  local PX = mobile and 12 or 18
  local flag = mk("Frame", box, "SelFlag", 2)
  flag.Size, flag.Position = UDim2.fromOffset(mobile and 27 or 33, mobile and 18 or 22), UDim2.fromOffset(PX, mobile and 12 or 17)
  flag.BackgroundColor3 = C.BG
  TH.corner(flag, 1)
  local natT = K.text(box, "", S.small, C.MUTE, UDim2.fromOffset(120, 22), UDim2.fromOffset(PX + (mobile and 35 or 43), mobile and 10 or 17))
  natT.Name = "SelSub"
  H.selSub = natT
  local brF, brT = K.chip(box, "", UDim2.fromOffset(mobile and 48 or 56, mobile and 20 or 24), UDim2.new(1, -PX, 0, mobile and 11 or 16), HEAD, Vector2.new(1, 0))
  brT.TextSize = S.body
  brF.Name = "SelBr"
  local rkF, rkT = K.chip(box, "", UDim2.fromOffset(mobile and 34 or 40, mobile and 20 or 24), UDim2.new(1, -PX - (mobile and 52 or 61), 0, mobile and 11 or 16), HEAD, Vector2.new(1, 0))
  rkF.Name = "SelRank"
  H.selName = K.text(box, "", mobile and S.sub or 25, HEAD, UDim2.new(1, -2 * PX, 0, mobile and 24 or 32), UDim2.fromOffset(PX, mobile and 34 or 46))
  H.selName.Name = "SelName"
  local clsBox = mk("Frame", box, "ClsBox", 2)
  clsBox.Size, clsBox.Position, clsBox.BackgroundTransparency = UDim2.fromOffset(20, 16), UDim2.fromOffset(PX, mobile and 60 or 82), 1
  local clsT = K.text(box, "", S.small, C.MUTE, UDim2.new(1, -2 * PX - 26, 0, 18), UDim2.fromOffset(PX + 26, mobile and 58 or 80))
  clsT.Name = "SelClass"
  K.line(box, UDim2.new(1, -2 * PX, 0, 1), UDim2.fromOffset(PX, mobile and 82 or 106), 0.8)
  local ROW0, ROWH = mobile and 90 or 116, mobile and 28 or 34
  local stats = {}
  for i = 1, 6 do
    local r, set, v, lbl = K.stat(box, "speed", "", ROW0 + (i - 1) * ROWH, -2 * PX)
    r.Position = UDim2.fromOffset(PX, ROW0 + (i - 1) * ROWH)
    r.Visible = false
    stats[i] = { r = r, set = set, v = v, lb = lbl, ic = r:FindFirstChild("Ico") }
  end
  local lastKey = nil
  -- d = { key, name, nat, natName, rank, roman, br, cls 兵种图标, clsName, rows = { { 图标, 名字, 数值, 0～1 | nil }… } }；nil = 阵容是空的
  H.showSel = function(d)
    if not d then
      H.selName.Text, natT.Text, clsT.Text = L("出击阵容是空的", "Lineup is empty"), "", L("打开科技树，把买下的载具放进来", "Open the tech tree and add owned vehicles")
      clsT.Position = UDim2.fromOffset(PX, mobile and 58 or 80)
      brF.Visible, rkF.Visible, flag.Visible, clsBox.Visible = false, false, false, false
      for _, s in ipairs(stats) do s.r.Visible = false end
      box.Size = UDim2.fromOffset(BW, ROW0)
      lastKey = nil
      return
    end
    local new = lastKey ~= d.key
    lastKey = d.key
    brF.Visible, rkF.Visible, flag.Visible, clsBox.Visible = true, true, true, true
    clsT.Position = UDim2.fromOffset(PX + 26, mobile and 58 or 80)
    if flag:GetAttribute("Nat") ~= d.nat then
      for _, c in ipairs(flag:GetChildren()) do if not c:IsA("UICorner") then c:Destroy() end end
      A.drawFlag(flag, d.nat)
      flag:SetAttribute("Nat", d.nat)
    end
    natT.Text = d.natName
    H.selName.Text = d.name
    rkT.Text, brT.Text = d.roman, d.br
    clsT.Text = d.clsName
    if clsBox:GetAttribute("Cls") ~= d.cls then
      for _, c in ipairs(clsBox:GetChildren()) do c:Destroy() end
      if G.unitGlyph then
        local gl = G.unitGlyph(clsBox, d.cls, 15, C.MUTE, "ClassGlyph")
        gl.AnchorPoint, gl.Position = Vector2.new(0, 0.5), UDim2.fromScale(0, 0.5)
      end
      clsBox:SetAttribute("Cls", d.cls)
    end
    for i, s in ipairs(stats) do
      local r = d.rows[i]
      s.r.Visible = r ~= nil
      if r then
        if s.ic then K.setIcon(s.ic, r[1]) end
        s.lb.Text = r[2]
        s.set(r[3], r[4])
      end
    end
    box.Size = UDim2.fromOffset(BW, ROW0 + math.max(1, #d.rows) * ROWH + (mobile and 4 or 10))
    if new and hangar.Visible and not (K.still and K.still()) then   -- 换了一辆：名字滑进来
      local p = UDim2.fromOffset(PX, mobile and 34 or 46)
      H.selName.Position, H.selName.TextTransparency = p + UDim2.fromOffset(-14, 0), 0.7
      TH.tween(H.selName, { Position = p, TextTransparency = 0 }, "ui", "out")
    end
  end

  ---------------------------------------------------------------- 右：这一辆能做的事
  local LW, LH = mobile and 176 or 226, mobile and 30 or 38
  local menu = mk("Frame", mid, "VehMenu", 2)
  menu.AnchorPoint = Vector2.new(1, 0)
  menu.Size, menu.Position = UDim2.fromOffset(LW, 300), UDim2.new(1, -M0, 0, PY)
  menu.Active = true
  K.back(menu, "panel", { t = 0.1 })
  H.menu = menu
  local rows = mk("Frame", menu, "Rows", 1)
  rows.Size, rows.Position, rows.BackgroundTransparency = UDim2.new(1, -8, 1, -8), UDim2.fromOffset(4, 4), 1
  local ll = Instance.new("UIListLayout")
  ll.Padding, ll.SortOrder = UDim.new(0, 1), Enum.SortOrder.LayoutOrder
  ll.Parent = rows
  local items = {}
  local function item(name, icon, label, order, fn, value, col)
    local b, p = K.button(rows, { name = name, icon = icon, text = label, value = value, kind = "tab", order = order, ts = S.body, iconSize = mobile and 16 or 19, size = UDim2.new(1, 0, 0, LH), onClick = fn })
    p.label.TextColor3, p.icon.TextColor3 = col or C.TEXT, col or C.MUTE
    p.labelCol, p.iconCol = col or C.TEXT, col
    items[#items + 1] = b
    return b, p
  end
  local seps = {}
  local function sep(order)
    local f = mk("Frame", rows, "Sep", 1)
    f.LayoutOrder, f.BackgroundTransparency, f.Size = order, 1, UDim2.new(1, 0, 0, 9)
    K.line(f, UDim2.new(1, -16, 0, 1), UDim2.new(0, 8, 0, 4), 0.82)
    seps[#seps + 1] = f
  end
  H.loadBtn = item("LoadoutBtn", "ammo", L("挂载", "Loadout"), 1, A.loadout, nil, C.WARN)
  H.ammoBtn = item("AmmoBtn", "cube", L("整备", "Weapon bay"), 2, A.ammo)
  H.menuAmmo = item("MenuAmmo", "ammo", L("弹药", "Ammo"), 2, A.ammo)
  local modB, modP = item("MenuMods", "mods", L("改装", "Modifications"), 3, A.mods, "")
  modP.value.Name = "ModCount"
  local crewB, crewP = item("CrewBtn", "crew", L("乘员", "Crew"), 4, A.crew, "")
  crewP.value.Name = "CrewT"
  item("MenuInfo", "info", L("资料卡", "Stats card"), 5, A.info)
  sep(6)
  H.testBtn = item("HangarTest", "drive", L("试驾", "Test drive"), 7, A.test)
  H.armBtn = item("HangarArmory", "range", A.armLabel, 8, A.armory)
  H.viewBtn = item("ViewBtn", "hide", L("只看车", "Hide UI"), 9, function() H.hideUi(true) end)
  local _ = { modB, crewB }
  -- 右头的现状：改装几项、乘员几级（有技能点没用：琥珀）
  H.showMenu = function(d)
    if not d then
      modP.value.Text, crewP.value.Text = "", ""
      return
    end
    modP.value.Text = d.modDone .. " / " .. d.modAll
    modP.value.TextColor3 = (d.modDone >= d.modAll) and C.GOOD or C.MUTE
    crewP.value.Text = L("等级 ", "Lv ") .. d.crewLv
    crewP.value.TextColor3 = (d.crewFree > 0) and C.WARN or C.MUTE
  end
  -- 一列的高跟着看得见的几行走；窗口矮的时候行矮一点
  H.layoutMenu = function()
    local n, sp = 0, 0
    for _, b in ipairs(items) do if b.Visible then n += 1 end end
    for _, f in ipairs(seps) do if f.Visible then sp += 1 end end
    local room = (H.uvh or 720) - PY - H.dockTop - 16
    local h = math.clamp(math.floor((room - 8 - sp * 10) / math.max(n, 1)) - 1, mobile and 24 or 28, LH)
    for _, b in ipairs(items) do b.Size = UDim2.new(1, 0, 0, h) end
    menu.Size = UDim2.fromOffset(LW, 8 + n * (h + 1) + sp * 10)
  end
  -- 只看车：整套界面收起，右上角留一个键叫回来
  local back = K.button(hangar, { name = "ShowUI", icon = "show", text = L("显示界面", "Show UI"), size = UDim2.fromOffset(140, 36), pos = UDim2.new(1, -M0, 0, 14), anchor = Vector2.new(1, 0),
    onClick = function() H.hideUi(false) end })
  back.Visible = false
  H.hideUi = function(on)
    ui.Visible = not on
    back.Visible = on
    if not on then H.enter() end
  end

  ---------------------------------------------------------------- 底下：科技树、各国、车卡
  local console = mk("Frame", ui, "Console", 0)
  console.Size, console.Position = UDim2.new(1, 0, 0, H.dockTop - DH), UDim2.new(0, 0, 1, -(H.dockTop - DH))
  console.BackgroundColor3, console.BackgroundTransparency = RGB(16, 18, 19), 0.28
  H.console = console
  local dock = mk("Frame", ui, "Dock", 1)
  dock.Size, dock.Position = UDim2.new(1, 0, 0, DH), UDim2.new(0, 0, 1, -H.dockTop)
  dock.BackgroundTransparency = 1
  K.shadow(dock, 24, 0.55)
  local dp = mk("Frame", dock, "Plate", 0)
  dp.Size = UDim2.fromScale(1, 1)
  K.skin(dp, "bar", { r = 0 })
  H.dock = dock
  local handle, hp = K.button(dock, { name = "TreeHandle", icon = "tree", text = L("科技树", "Tech tree"), ts = S.body, kind = "btn", size = UDim2.new(0, mobile and 138 or 176, 1, -6), pos = UDim2.new(0, M0, 0, 3), onClick = A.tree })
  local hc = K.icon(handle, "up", 14, C.MUTE, true)
  hc.AnchorPoint, hc.Position = Vector2.new(1, 0.5), UDim2.new(1, -11, 0.5, 0)
  H.navTree = handle
  H.treeLit = function(on)   -- 科技树开着：把手亮着、箭头朝下
    if handle:GetAttribute("Lit") == (on or nil) then return end
    handle:SetAttribute("Lit", on or nil)
    hp.set(on)
    TH.tween(hc, { Rotation = on and 180 or 0 }, "ui", "out")
  end
  local nats = mk("Frame", dock, "Nations", 1)
  nats.Size, nats.Position, nats.BackgroundTransparency = UDim2.new(1, -(M0 + (mobile and 150 or 192)) - 170, 1, 0), UDim2.fromOffset(M0 + (mobile and 150 or 192), 0), 1
  local nl = Instance.new("UIListLayout")
  nl.FillDirection, nl.SortOrder, nl.Padding = Enum.FillDirection.Horizontal, Enum.SortOrder.LayoutOrder, UDim.new(0, 2)
  nl.Parent = nats
  H.nats = nats
  local natB = {}
  local natW = mobile and 82 or 112
  -- 各国页签：小旗 + 国名，选中的字亮、下面一道琥珀线滑过去
  local natLine = mk("Frame", dock, "NatLine", 3)
  natLine.Size, natLine.AnchorPoint = UDim2.fromOffset(natW - 12, 2), Vector2.new(0, 1)
  natLine.BackgroundColor3 = C.WARN
  H.dockNations = function(cur, onPick)
    for i, n in ipairs(A.nations) do
      local e = natB[n.id]
      if not e then
        local b = Instance.new("TextButton")
        b.Name, b.LayoutOrder = "Nat_" .. n.id, i
        b.Text, b.AutoButtonColor, b.BorderSizePixel = "", false, 0
        b.BackgroundColor3, b.BackgroundTransparency = Color3.new(1, 1, 1), 1
        b.Size = UDim2.new(0, natW, 1, 0)
        b.Parent = nats
        local fl = mk("Frame", b, "Flag", 1)
        fl.Size, fl.AnchorPoint, fl.Position = UDim2.fromOffset(mobile and 22 or 27, mobile and 15 or 18), Vector2.new(0, 0.5), UDim2.new(0, 9, 0.5, 0)
        fl.BackgroundColor3 = C.BG
        A.drawFlag(fl, n.id)
        local dim = mk("Frame", fl, "Dim", 5)
        dim.Size, dim.BackgroundColor3 = UDim2.fromScale(1, 1), RGB(16, 18, 19)
        local t = K.text(b, n.name, mobile and S.small or S.body, C.MUTE, UDim2.new(1, -(mobile and 38 or 44), 1, 0), UDim2.fromOffset(mobile and 37 or 44, 0))
        e = { b = b, dim = dim, t = t, i = i }
        natB[n.id] = e
        b.MouseEnter:Connect(function() if not e.on then TH.tween(t, { TextColor3 = C.TEXT }, "hover", "hover") TH.tween(b, { BackgroundTransparency = 0.94 }, "hover", "hover") end end)
        b.MouseLeave:Connect(function() if not e.on then TH.tween(t, { TextColor3 = C.MUTE }, "hover", "hover") TH.tween(b, { BackgroundTransparency = 1 }, "hover", "hover") end end)
        b.MouseButton1Click:Connect(function() if e.pick then e.pick(n.id) end end)
      end
      e.pick = onPick
      e.on = n.id == cur
      e.dim.BackgroundTransparency = e.on and 1 or 0.45
      e.t.TextColor3 = e.on and HEAD or C.MUTE
      e.b.BackgroundTransparency = e.on and 0.9 or 1
      if e.on then
        local p = UDim2.new(0, nats.Position.X.Offset + (i - 1) * (natW + 2) + 6, 1, 0)
        if natLine:GetAttribute("At") == nil then natLine.Position = p else TH.tween(natLine, { Position = p }, "ui", "out") end
        natLine:SetAttribute("At", n.id)
      end
    end
  end
  H.airT = K.text(dock, "", S.small, C.MUTE, UDim2.new(0, 150, 1, 0), UDim2.new(1, -M0, 0, 0), RIGHT)
  H.airT.AnchorPoint = Vector2.new(1, 0)
  H.airT.Name = "AirCount"

  local row = mk("Frame", ui, "Lineup", 1)
  row.BackgroundTransparency = 1
  H.row = row

  -- 一张车卡。o = { key, it, name, br, on 选中, over 超出战斗等级, lock 禁选, canOut 能移出, sp, spC 右下的状态字, nuke, load 有挂载, lv 乘员等级,
  --                 onPick, onOut, onLoad, rankOn 画等级底色 }；o = nil：空位
  local FOOT, HEADH = mobile and 18 or 22, mobile and 20 or 25
  H.card = function(i, o)
    local SW = H.SW
    local card2 = Instance.new("TextButton")
    card2.Name = o and ("Line_" .. o.key) or ("Empty_" .. i)
    card2.AutoButtonColor, card2.Text = false, ""
    card2.Size, card2.Position = UDim2.new(0, SW, 1, 0), UDim2.fromOffset((i - 1) * (SW + SG), 0)
    if not o then   -- 空位：凹下去的一格，一个加号
      K.skin(card2, "well", { hi = false, t = 0.35, line = Color3.new(1, 1, 1), lineT = 0.9 })
      local ic = K.icon(card2, "add", mobile and 20 or 24, C.FAINT)
      ic.AnchorPoint, ic.Position = Vector2.new(0.5, 0.5), UDim2.new(0.5, 0, 0.5, -10)
      local t = K.text(card2, L("选择载具", "Add a vehicle"), S.small, C.FAINT, UDim2.new(1, -12, 0, 18), UDim2.new(0, 6, 0.5, 10), CENTER)
      card2.MouseEnter:Connect(function() TH.tween(ic, { TextColor3 = C.WARN }, "hover", "hover") TH.tween(t, { TextColor3 = C.TEXT }, "hover", "hover") end)
      card2.MouseLeave:Connect(function() TH.tween(ic, { TextColor3 = C.FAINT }, "hover", "hover") TH.tween(t, { TextColor3 = C.FAINT }, "hover", "hover") end)
      card2.MouseButton1Click:Connect(A.tree)
      card2.Parent = row
      return card2
    end
    local on, it = o.on, o.it
    K.skin(card2, "card", { t = o.lock and 0.35 or 0.02, line = on and C.WARN or RGB(8, 9, 10), lineT = on and 0.1 or 0.3 })
    if o.lock then card2:SetAttribute("Locked", true) end
    -- 等级底色：只在科技树开着、局内选车时画
    local bay = mk("Frame", card2, "Bay", 0)
    bay.Size, bay.BackgroundColor3, bay.BackgroundTransparency = UDim2.fromScale(1, 1), Color3.new(1, 1, 1), o.lock and 0.82 or 0.35
    TH.corner(bay, TH.R)
    TH.rankGrad(bay, it.rank)
    bay.Visible = o.rankOn == true
    table.insert(H.bays, bay)
    -- 车后面一团灯光，车像停在灯下
    local pool = K.pool(card2, UDim2.new(0.98, 0, 1.15, 0), UDim2.new(0.5, 0, 0.5, 2), on and RGB(255, 226, 186) or RGB(196, 206, 210), on and 0.72 or 0.86, 0)
    local clip = mk("Frame", card2, "PicBox", 1)
    clip.Size, clip.Position, clip.BackgroundTransparency, clip.ClipsDescendants = UDim2.new(1, -4, 1, -HEADH - FOOT), UDim2.fromOffset(2, HEADH), 1, true
    local img = Instance.new("ImageLabel")
    img.Name = "Pic"
    img.BackgroundTransparency, img.ScaleType = 1, Enum.ScaleType.Fit
    img.AnchorPoint = Vector2.new(0.5, 0.5)
    local PS = UDim2.new(1.16, 0, 1.36, 0)   -- 照片四周留了边：放大一点，边裁掉
    img.Size, img.Position = PS, UDim2.fromScale(0.5, 0.48)
    img.ImageColor3 = on and C.TEXT or C.MUTE
    img.ImageTransparency = o.over and 0.55 or 0.1
    img.Parent = clip
    A.picOn(img, it)
    if img:GetAttribute("Photo") then
      img.ImageTransparency = o.over and 0.5 or 0
      img.ImageColor3 = on and Color3.new(1, 1, 1) or RGB(206, 206, 206)
    end
    if o.lock then img.ImageTransparency, img.ImageColor3, pool.Visible = 0.72, RGB(120, 124, 128), false end
    -- 上：兵种 + 名字
    local gx = 9
    if G.unitGlyph then
      local gl = G.unitGlyph(card2, o.cls, mobile and 12 or 14, on and C.TEXT or C.MUTE, "ClassGlyph")
      gl.AnchorPoint, gl.Position = Vector2.new(0, 0.5), UDim2.fromOffset(gx, HEADH / 2 + 1)
      gx += (mobile and 19 or 23)
    end
    local n1 = K.text(card2, o.name, mobile and S.small or S.body, (o.over or o.lock) and C.FAINT or HEAD, UDim2.new(1, -gx - (o.canOut and 26 or 8), 0, HEADH), UDim2.fromOffset(gx, 1))
    n1.Name, n1.ZIndex, n1.TextStrokeTransparency = "VehName", 3, 0.6
    -- 下：战斗等级（左）、状态（右）
    local foot = mk("Frame", card2, "Foot", 2)
    foot.Size, foot.Position = UDim2.new(1, 0, 0, FOOT), UDim2.new(0, 0, 1, -FOOT)
    foot.BackgroundColor3, foot.BackgroundTransparency = RGB(8, 9, 10), 0.55
    local br = K.text(card2, o.br, S.small, o.over and C.BAD or (on and HEAD or C.MUTE), UDim2.fromOffset(40, FOOT), UDim2.new(0, 9, 1, -FOOT), nil, "num")
    br.Name, br.ZIndex = "Br", 3
    local cr = K.icon(card2, "crew", mobile and 11 or 13, C.FAINT, true)
    cr.Position, cr.ZIndex = UDim2.new(0, 48, 1, -FOOT / 2 - (mobile and 5 or 6)), 3
    local cl = K.text(card2, tostring(o.lv or 0), S.small, C.MUTE, UDim2.fromOffset(30, FOOT), UDim2.new(0, mobile and 62 or 65, 1, -FOOT), nil, "num")
    cl.Name, cl.ZIndex = "CrewLv", 3
    local st = K.text(card2, o.sp or "", S.small, o.spC or C.MUTE, UDim2.new(1, -100, 0, FOOT), UDim2.new(0, 92, 1, -FOOT), RIGHT, "num")
    st.Name, st.ZIndex = "Sp", 3
    if on then
      local ln = mk("Frame", card2, "SelLine", 4)
      ln.AnchorPoint, ln.Position, ln.BackgroundColor3 = Vector2.new(0.5, 1), UDim2.fromScale(0.5, 1), C.WARN
      ln.Size = UDim2.new(H.selWas == o.key and 1 or 0.2, 0, 0, 2)
      TH.tween(ln, { Size = UDim2.new(1, 0, 0, 2) }, "ui", "out")
      H.selWas = o.key
    end
    if o.nuke then G.nukeBadge(card2, UDim2.fromOffset(6, HEADH + 1)) end
    -- 挂载：卡片右侧一个键，整张卡右键也行（用户 12-02「我也不知道飞机在哪设置挂载」）
    if o.load then
      local lbc = K.button(card2, { name = "LoadoutChip", text = L("挂载", "Loadout"), ts = S.small, align = "center", kind = "btn", size = UDim2.fromOffset(mobile and 44 or 54, mobile and 18 or 22),
        pos = UDim2.new(1, -7, 0, HEADH + 3), anchor = Vector2.new(1, 0), z = 5, onClick = o.onLoad })
      local lt = lbc:FindFirstChild("Label")
      if lt then lt.TextColor3 = C.WARN end
      card2.MouseButton2Click:Connect(o.onLoad)
    end
    -- 移出阵容：右上角的 ×（选中的一直在，别的放上去才出来）
    if o.canOut then
      local xb = K.closeBtn(card2, o.onOut, "RemoveChip", UDim2.new(1, -3, 0, HEADH / 2 + 1))
      xb.Size, xb.ZIndex, xb.Visible = UDim2.fromOffset(20, 20), 6, on
      local xi = xb:FindFirstChild("Ico")
      if xi then xi.Size, xi.TextSize = UDim2.fromOffset(13, 13), 13 end
      card2.MouseEnter:Connect(function() xb.Visible = true end)
      card2.MouseLeave:Connect(function() xb.Visible = on end)
    end
    local base = K.PL.card.col
    card2.MouseEnter:Connect(function()
      if o.lock then return end
      TH.tween(card2, { BackgroundColor3 = base:Lerp(Color3.new(1, 1, 1), 0.12) }, "hover", "hover")
      TH.tween(pool, { ImageTransparency = 0.7 }, "hover", "hover")
      TH.tween(img, { Size = UDim2.new(1.22, 0, 1.43, 0) }, "ui", "out")
    end)
    card2.MouseLeave:Connect(function()
      if o.lock then return end
      TH.tween(card2, { BackgroundColor3 = base }, "hover", "hover")
      TH.tween(pool, { ImageTransparency = on and 0.72 or 0.86 }, "hover", "hover")
      TH.tween(img, { Size = PS }, "ui", "out")
    end)
    card2.MouseButton1Click:Connect(function() if not o.lock then o.onPick() end end)
    card2.Parent = row
    return card2
  end

  ---------------------------------------------------------------- 排版、进场
  H.layout = function()
    local vw = H.uvw or 1280
    H.SW = math.floor(math.clamp((vw - 2 * M0 - 4 * SG) / 5, mobile and 140 or 172, mobile and 176 or 264))
    row.Size = UDim2.fromOffset(5 * H.SW + 4 * SG, SH)
    local rp = UDim2.new(0.5, -math.floor((5 * H.SW + 4 * SG) / 2), 1, -BM - SH)
    local dpos = UDim2.new(0, 0, 1, -H.dockTop)
    H.wsBase = { row = rp, dock = dpos }
    if not H.wsOn then
      K.rebase(row, rp)
      K.rebase(dock, dpos)
    end
    layoutTop()
    H.layoutMenu()
  end
  H.enter = function()
    K.enter(top, "up", 1, 40)
    K.enter(box, "left", 2, 46)
    K.enter(menu, "right", 2, 46)
    if not H.wsOn then
      K.enter(dock, "down", 2, 40)
      K.enter(row, "down", 4, 60)
    end
  end
  pcall(function() game:GetService("GuiService"):GetPropertyChangedSignal("TopbarInset"):Connect(layoutTop) end)
  H.layout()
end

return HangarUi

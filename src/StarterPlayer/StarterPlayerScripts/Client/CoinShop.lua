--!optimize 2
-- 全面大战场（客户端）——金币充值（R 币买金币；用户 11-28「你做个金币充值界面好了收robux」，服务器 Shop.lua）
--   一个窗口：标题「金币充值」、现有多少金币；一排五档（Config.CoinPacks）：到账多少、「赠送 +N」、价钱（R$，优先显示 Roblox 查到的真价钱）；
--   点价钱：服务器弹 Roblox 的购买框（buyCoins），付完钱 Roblox 调服务器的 ProcessReceipt，金币到账、弹「已到账」
--   还没在创作者后台上架的那一档（Config id = 0）：写「未上架」、点不了
--   打开：G.openCoinShop()——机库右上金币旁边的「+」、科技树里「金币不够」那个键；Esc / ✕ 关
local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local UIS = game:GetService("UserInputService")

local CoinShop = {}

function CoinShop.init(G)
  local TH = require(RS:WaitForChild("Theme"))
  local Config = require(RS:WaitForChild("Config"))
  local okM, MPS = pcall(function() return game:GetService("MarketplaceService") end)
  if not okM then MPS = nil end
  local me = Players.LocalPlayer
  local RGB, U2, V2 = Color3.fromRGB, UDim2, Vector2.new
  local function L(zh, en) return G.L(zh, en) end   -- 多语言（11-28）
  local TEXT, MUTE, FAINT, AMBER = TH.C.TEXT, TH.C.MUTE, TH.C.FAINT, TH.C.WARN
  local packs = Config.CoinPacks or {}

  local function fmt(n)
    local s = tostring(math.floor(n or 0))
    local out = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
    if out:sub(1, 1) == "," then out = out:sub(2) end
    return out
  end

  local gui = Instance.new("ScreenGui")
  gui.Name = "CoinShop"
  gui.ResetOnSpawn = false
  gui.IgnoreGuiInset = true
  gui.DisplayOrder = 24   -- 机库（12）、出击页（13）、挂载表（22）上面，设置（30）下面
  gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
  gui.Enabled = false
  gui.Parent = me:WaitForChild("PlayerGui")
  G.coinShopGui = gui   -- 测试用

  -- 12-27：窗口框、钢板、图标换成 UiKit（G.Kit）那一套
  local K = G.Kit
  local W, H = 960, 396
  local function closeShop() gui.Enabled = false end
  local layer, win = K.dialog(gui, "Dim", W, H)
  layer.Visible = true
  local fu = K.frameUp(win, { icon = "wallet", title = L("金币充值", "Buy coins"), close = closeShop })
  fu.title.Name = "Title"
  -- 现有多少：标题栏右边一个凹槽
  local balBox = K.mk("Frame", fu.head, "BalBox", 2)
  balBox.AnchorPoint, balBox.Size, balBox.Position = V2(1, 0.5), U2.fromOffset(150, 30), U2.new(1, -58, 0.5, 0)
  K.skin(balBox, "well", { hi = false, line = Color3.new(1, 1, 1), lineT = 0.86 })
  local balI = K.icon(balBox, "coin", 17, AMBER, true, 2)
  balI.AnchorPoint, balI.Position = V2(0, 0.5), U2.new(0, 10, 0.5, 0)
  local bal = K.text(balBox, "", TH.S.body, TEXT, U2.new(1, -46, 1, 0), U2.fromOffset(36, 0), nil, "num")
  bal.Name = "Balance"
  local note = K.text(win, L("用 Robux 支付，付款后金币马上到账", "Paid with Robux, coins arrive right after the purchase"), TH.S.small, FAINT, U2.new(1, -36, 0, 20), U2.new(0, 18, 1, -34))
  note.Name = "Note"

  -- 每一档的图：真的摞起来的金币（3D 小窗，只摆一次不动）。第 1 档一摞，越贵摞越多，最贵的一档是一只装满金币的弹药箱
  local COIN_D, COIN_H = 2, 0.24
  local function coinView(parent, lv)
    local v = Instance.new("ViewportFrame")
    v.Name = "Coins"
    v.Size, v.BackgroundTransparency, v.BorderSizePixel, v.ZIndex = U2.fromScale(1, 1), 1, 0, 2
    v.Ambient, v.LightColor, v.LightDirection = RGB(112, 111, 108), RGB(176, 173, 166), Vector3.new(-0.5, -1, -0.55)
    local up = CFrame.Angles(0, 0, math.pi / 2)   -- 圆柱的轴竖起来
    local rng = Random.new(40 + lv)
    local function part(sz, cf, col, sh)
      local p = Instance.new((sh == "W") and "WedgePart" or "Part")
      p.Anchored, p.CanCollide, p.CastShadow = true, false, false
      if sh ~= "W" then p.Shape = sh or Enum.PartType.Block end
      p.Size, p.CFrame, p.Color, p.Material = sz, cf, col, Enum.Material.SmoothPlastic
      p.Parent = v
      return p
    end
    local function coin(cf, k, face)
      part(Vector3.new(COIN_H * 0.86, COIN_D, COIN_D), cf * up, RGB(198 * k, 158 * k, 78 * k), Enum.PartType.Cylinder)
      part(Vector3.new(COIN_H, COIN_D * 0.95, COIN_D * 0.95), cf * up, RGB(150 * k, 114 * k, 50 * k), Enum.PartType.Cylinder)   -- 边上一道暗缝：一枚一枚分得开
      if face then   -- 最上面那枚：凸起的边圈里一颗五角星
        part(Vector3.new(COIN_H * 1.02, COIN_D * 0.76, COIN_D * 0.76), cf * up, RGB(184 * k, 143 * k, 66 * k), Enum.PartType.Cylinder)
        -- 五角星：每个角两块直角楔 + 中间一片圆
        local R, col, th = COIN_D * 0.335, RGB(224 * k, 188 * k, 108 * k), COIN_H * 1.1
        local r0, hb = R * 0.309, R * 0.2245
        part(Vector3.new(th, R * 0.66, R * 0.66), cf * up, col, Enum.PartType.Cylinder)
        for i = 0, 4 do
          local a = i * math.pi * 2 / 5
          local dir = Vector3.new(math.sin(a), 0, -math.cos(a))
          for s1 = -1, 1, 2 do
            local x = Vector3.new(0, s1, 0)
            local z = x:Cross(dir)
            part(Vector3.new(th, R - r0, hb), cf * CFrame.fromMatrix(dir * (r0 + (R - r0) / 2) - z * (hb / 2), x, dir, z), col, "W")
          end
        end
      end
    end
    local function stack(x, z, n, y0)
      for i = 1, n do
        coin(CFrame.new(x + rng:NextNumber(-0.05, 0.05), (y0 or 0) + (i - 0.5) * COIN_H, z + rng:NextNumber(-0.05, 0.05)) * CFrame.Angles(0, rng:NextNumber(0, 6.28), 0),
          0.94 + rng:NextNumber(0, 0.1), i == n)
      end
    end
    local SETS = {
      { { 0, 0, 5 } },
      { { -1.1, 0.1, 8 }, { 1.1, 0.4, 5 } },
      { { -1.9, 0.2, 9 }, { 0.2, -0.5, 13 }, { 1.7, 1, 6 } },
      { { -2.7, 0.4, 9 }, { -0.8, -0.9, 14 }, { 1.4, -0.6, 17 }, { 0.2, 1.3, 7 }, { 2.7, 1, 10 } },
    }
    local tall, wide = 1.6, 4
    if lv <= #SETS then
      for _, q in ipairs(SETS[lv]) do
        stack(q[1], q[2], q[3])
        tall = math.max(tall, q[3] * COIN_H)
        wide = math.max(wide, math.abs(q[1]) * 2 + 2.6)
      end
      coin(CFrame.new(-wide / 2 + 1.35, 0.7, 1.75) * CFrame.Angles(math.rad(58), 0.35, 0), 0.98, true)   -- 一枚靠着
    else   -- 弹药箱：军绿铁皮，盖子掀到后面，里面冒尖的一箱
      local G1, G2 = RGB(74, 82, 58), RGB(58, 65, 47)
      local bw, bh, bd, t = 6.6, 3, 4, 0.18
      part(Vector3.new(bw, t, bd), CFrame.new(0, t / 2, 0), G2)
      part(Vector3.new(bw, bh, t), CFrame.new(0, bh / 2, bd / 2), G1)
      part(Vector3.new(bw, bh, t), CFrame.new(0, bh / 2, -bd / 2), G2)
      for sx = -1, 1, 2 do
        part(Vector3.new(t, bh, bd), CFrame.new(sx * bw / 2, bh / 2, 0), G1)
        part(Vector3.new(0.3, 0.24, 1.5), CFrame.new(sx * (bw / 2 + 0.2), bh * 0.66, 0), G2)   -- 提手
      end
      part(Vector3.new(bw + 0.1, 0.22, 0.26), CFrame.new(0, bh - 0.3, bd / 2 + 0.1), G2)   -- 口沿的加强筋
      part(Vector3.new(0.7, 0.9, 0.16), CFrame.new(0, bh - 0.55, bd / 2 + 0.18), RGB(96, 100, 92))   -- 搭扣
      part(Vector3.new(bw, 0.2, bd * 0.96), CFrame.new(0, bh + 0.95, -bd / 2 - 1.62) * CFrame.Angles(math.rad(30), 0, 0), G1)   -- 掀开的盖，往后倒着
      part(Vector3.new(bw - 0.3, 0.2, bd - 0.3), CFrame.new(0, bh - 0.62, 0), RGB(150, 110, 46))
      for i = 1, 46 do   -- 冒尖的一堆
        local a, r = rng:NextNumber(0, 6.28), math.sqrt(rng:NextNumber(0, 1))
        local x, z = math.cos(a) * r * (bw / 2 - 1.15), math.sin(a) * r * (bd / 2 - 1.1)
        coin(CFrame.new(x, bh - 0.4 + (1 - r * r) * 1.25 + rng:NextNumber(-0.1, 0.12), z)
          * CFrame.Angles(rng:NextNumber(-0.5, 0.5), rng:NextNumber(0, 6.28), rng:NextNumber(-0.5, 0.5)), 0.88 + rng:NextNumber(0, 0.18), i % 3 == 0)
      end
      stack(-2.3, bd / 2 + 1.5, 4)
      coin(CFrame.new(2.2, 0.14, bd / 2 + 1.6), 1, true)
      coin(CFrame.new(3.1, 0.5, bd / 2 + 0.75) * CFrame.Angles(math.rad(62), -0.4, 0), 0.97, true)
      tall, wide = bh + 1.6, bw + 0.6
    end
    local cam = Instance.new("Camera")
    cam.FieldOfView = 22
    local at = Vector3.new(0, tall * 0.42, 0)
    local dist = math.max(wide * 0.72, tall * 1.25) / math.tan(math.rad(11)) * 0.86
    cam.CFrame = CFrame.lookAt(at + Vector3.new(0.12, 0.5, 1).Unit * dist, at)
    cam.Parent = v
    v.CurrentCamera = cam
    v.Parent = parent
    return v
  end

  local cards = {}
  local prices = {}   -- [产品编号] = Roblox 查到的价钱
  local function priceText(p)
    local r = (p.id or 0) ~= 0 and prices[p.id] or nil
    return "R$ " .. fmt(r or p.robux or 0)
  end
  local function act(...)
    local args = table.pack(...)
    pcall(function() G.R.Act:FireServer(table.unpack(args, 1, args.n)) end)
  end

  local CW, GAP, CH = 176, 11, 280
  local x0 = (W - (#packs * CW + (#packs - 1) * GAP)) / 2
  for i, p in ipairs(packs) do
    local c = K.mk("Frame", win, "Pack_" .. p.key, 1)
    c.Size, c.Position = U2.fromOffset(CW, CH), U2.fromOffset(x0 + (i - 1) * (CW + GAP), 62)
    K.skin(c, "card")
    local clip = K.mk("Frame", c, "Bay", 1)
    clip.Size, clip.Position, clip.BackgroundTransparency, clip.ClipsDescendants = U2.new(1, -2, 0, 128), U2.fromOffset(1, 1), 1, true
    local pool = K.pool(clip, U2.fromOffset(230, 230), U2.fromScale(0.5, 0.56), RGB(255, 214, 140), 0.78, 0)
    local cv = coinView(clip, i)
    cv.Size, cv.Position = U2.new(1, 0, 1, -((p.bonus or 0) > 0 and 22 or 0)), U2.fromOffset(0, (p.bonus or 0) > 0 and 22 or 0)
    -- 赠送多少
    if (p.bonus or 0) > 0 then
      local rib = K.mk("Frame", c, "Bonus", 3)
      rib.Size, rib.Position = U2.new(1, 0, 0, 22), U2.new()
      rib.BackgroundColor3, rib.BackgroundTransparency = RGB(56, 92, 52), 0.15
      K.text(rib, L("赠送 +", "Bonus +") .. fmt(p.bonus), TH.S.small, RGB(206, 232, 198), U2.fromScale(1, 1), nil, Enum.TextXAlignment.Center, "num")
    end
    K.line(c, U2.new(1, -24, 0, 1), U2.fromOffset(12, 134), 0.86)
    K.text(c, fmt(p.coins), TH.S.big, TEXT, U2.new(1, 0, 0, 36), U2.fromOffset(0, 146), Enum.TextXAlignment.Center, "num").Name = "Amount"
    K.text(c, L("金币", "coins"), TH.S.small, MUTE, U2.new(1, 0, 0, 18), U2.fromOffset(0, 182), Enum.TextXAlignment.Center)
    local function listed() return (p.id or 0) ~= 0 end   -- 现查（改了 Config 的编号马上算数）
    local b, bp
    b, bp = K.button(c, { name = "Buy", text = "", kind = "main", align = "center", mark = false, size = U2.new(1, -20, 0, 40), pos = U2.new(0, 10, 1, -50), z = 2, onClick = function()
      if not listed() then
        if G.toast then G.toast(L("暂未上架", "Not available yet"), "info") end
        return
      end
      act("buyCoins", p.key)
    end })
    local function paint()
      bp.label.Text = listed() and priceText(p) or L("未上架", "Not on sale")
      bp.off(not listed())
    end
    paint()
    c.MouseEnter:Connect(function() TH.tween(pool, { ImageTransparency = 0.6 }, "hover", "hover") end)
    c.MouseLeave:Connect(function() TH.tween(pool, { ImageTransparency = 0.78 }, "hover", "hover") end)
    cards[#cards + 1] = { p = p, paint = paint }
  end

  local function refresh()
    local c = me:GetAttribute("Coins")
    bal.Text = (type(c) == "number") and fmt(c) or "—"
    for _, cd in ipairs(cards) do cd.paint() end
  end
  me:GetAttributeChangedSignal("Coins"):Connect(function() if gui.Enabled then refresh() end end)

  -- 真价钱：开着的时候问一次 Roblox（后台改了价钱这里跟着变；问不到就用 Config 的数）
  local asked = false
  local function askPrices()
    if asked or not MPS then return end
    asked = true
    for _, p in ipairs(packs) do
      if (p.id or 0) ~= 0 then
        task.spawn(function()
          local ok, info = pcall(function() return MPS:GetProductInfo(p.id, Enum.InfoType.Product) end)
          if ok and type(info) == "table" and type(info.PriceInRobux) == "number" then
            prices[p.id] = info.PriceInRobux
            if gui.Enabled then refresh() end
          end
        end)
      end
    end
  end

  local fitScale = K.fit(win, W, H)
  function G.openCoinShop()
    fitScale()
    refresh()
    gui.Enabled = true
    K.enter(win, "down", 1, 18)
    askPrices()
    if G.sfx then pcall(G.sfx, "uiClick") end
    return true
  end
  G.closeCoinShop = closeShop
  G.coinShopOpen = function() return gui.Enabled end
  UIS.InputBegan:Connect(function(io)
    if gui.Enabled and io.KeyCode == Enum.KeyCode.Escape then closeShop() end
  end)
  -- 付完款：服务器发「已到账」（G.msg good shop.thanks）——窗口开着就把余额刷一下（Coins 属性会变，上面已经接着）
end

return CoinShop

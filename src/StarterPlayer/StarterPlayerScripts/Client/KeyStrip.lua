--!optimize 2
-- 动作栏上面那一排「按键 + 功能」小格（12-03 用户「载具工具列表显示不全 飞机要能显示所有按键的功能 包括坦克aa车」）：
--   动作栏原来只有武器、热诱弹和几样工具（烟幕、维修、望远镜、侦察、炮击）；别的按键（瞄准镜、光电、测距、起落架、减速板、雷达、
--   吊舱、悬停……）只在 F1 面板里。现在每辆车按它真有的功能列一排小格：左边键位框、右边功能名；开着的（起落架放下、悬停、雷达开机、
--   吊舱、夜视……）描边变亮、字变白。放不下一行就换行（不会被屏幕边截掉）。WtTank（坦克、防空车）、AirHud（飞机、直升机）各挂一条
--   G.newKeyStrip(父) → strip；strip.set(项, 最宽像素)：项 = { { key, label, on }, ... }；strip.frame 是外框（父里自己摆）
local TextService = game:GetService("TextService")

local KeyStrip = {}

function KeyStrip.init(G)
  local RGB = Color3.fromRGB
  local KEY_F, LAB_F = Enum.Font.RobotoMono, Enum.Font.BuilderSansMedium
  local KEY_S, LAB_S = 12, 13
  local H, PADX, GAPX, GAPY = 22, 6, 4, 4
  local BG, BG_ON = RGB(16, 20, 24), RGB(26, 52, 34)
  local TXT, TXT_DIM = RGB(236, 240, 236), RGB(176, 184, 178)
  local EDGE, EDGE_ON = RGB(255, 255, 255), RGB(120, 236, 140)
  local widthCache = {}
  local function textW(s, size, font)
    local k = s .. "|" .. size .. "|" .. font.Name
    local w = widthCache[k]
    if not w then
      local ok, v = pcall(function() return TextService:GetTextSize(s, size, font, Vector2.new(1000, 100)).X end)
      w = (ok and type(v) == "number" and v > 0) and v or (#s * size * 0.6)
      widthCache[k] = w
    end
    return w
  end

  function G.newKeyStrip(parent)
    local S = { chips = {}, sig = nil }
    local box = Instance.new("Frame")
    box.Name = "KeyStrip"
    box.BackgroundTransparency = 1
    box.AnchorPoint = Vector2.new(0.5, 1)
    box.Size = UDim2.fromOffset(10, H)
    box.Visible = false
    box.Parent = parent
    S.frame = box
    local function chip(i)
      local c = S.chips[i]
      if c then return c end
      c = {}
      c.f = Instance.new("Frame")
      c.f.Name = "Key" .. i
      c.f.BackgroundColor3, c.f.BackgroundTransparency, c.f.BorderSizePixel = BG, 0.35, 0
      c.f.Size = UDim2.fromOffset(40, H)
      c.f.Parent = box
      local cr = Instance.new("UICorner")
      cr.CornerRadius = UDim.new(0, 3)
      cr.Parent = c.f
      c.st = Instance.new("UIStroke")
      c.st.Color, c.st.Thickness, c.st.Transparency = EDGE, 1, 0.8
      c.st.Parent = c.f
      c.kb = Instance.new("Frame")
      c.kb.Name = "KeyBox"
      c.kb.BackgroundTransparency = 1
      c.kb.Position = UDim2.fromOffset(4, 4)
      c.kb.Size = UDim2.fromOffset(14, H - 8)
      c.kb.Parent = c.f
      local ks = Instance.new("UIStroke")
      ks.Color, ks.Thickness, ks.Transparency = TXT_DIM, 1, 0.2
      ks.Parent = c.kb
      c.k = Instance.new("TextLabel")
      c.k.Name = "Key"
      c.k.BackgroundTransparency = 1
      c.k.Size = UDim2.fromScale(1, 1)
      c.k.Font, c.k.TextSize, c.k.TextColor3 = KEY_F, KEY_S, TXT
      c.k.Parent = c.kb
      c.l = Instance.new("TextLabel")
      c.l.Name = "Label"
      c.l.BackgroundTransparency = 1
      c.l.Font, c.l.TextSize, c.l.TextColor3 = LAB_F, LAB_S, TXT_DIM
      c.l.TextXAlignment = Enum.TextXAlignment.Left
      c.l.TextStrokeTransparency, c.l.TextStrokeColor3 = 0.7, RGB(0, 0, 0)
      c.l.Parent = c.f
      S.chips[i] = c
      return c
    end
    -- items：{ { key, label, on }, ... }；maxW：一行最宽（像素，按父的缩放以前的）
    function S.set(items, maxW)
      local n = #items
      if n == 0 then box.Visible = false return end
      box.Visible = true
      local parts = {}
      for i, it in ipairs(items) do parts[i] = it[1] .. "=" .. it[2] end
      local sig = table.concat(parts, ";") .. "@" .. math.floor(maxW or 0)
      if sig ~= S.sig then   -- 换车 / 换了功能 / 窗口宽了窄了：重排
        S.sig = sig
        local rows, row, x = {}, {}, 0
        local lim = math.max(200, maxW or 900)
        for i, it in ipairs(items) do
          local c = chip(i)
          local kw = math.max(14, math.ceil(textW(it[1], KEY_S, KEY_F)) + 6)
          local lw = math.ceil(textW(it[2], LAB_S, LAB_F))
          local w = 4 + kw + 5 + lw + PADX
          c.k.Text, c.l.Text = it[1], it[2]
          c.kb.Size = UDim2.fromOffset(kw, H - 8)
          c.l.Position, c.l.Size = UDim2.fromOffset(4 + kw + 5, 0), UDim2.fromOffset(lw + 2, H)
          c.f.Size = UDim2.fromOffset(w, H)
          c.w = w
          if x > 0 and x + w > lim then
            table.insert(rows, row)
            row, x = {}, 0
          end
          table.insert(row, c)
          x += w + GAPX
        end
        table.insert(rows, row)
        -- 每行居中；最后一行贴着下沿（离动作栏最近）
        local nR = #rows
        local wMax = 0
        for _, r in ipairs(rows) do
          local rw = -GAPX
          for _, c in ipairs(r) do rw += c.w + GAPX end
          r.w = rw
          if rw > wMax then wMax = rw end
        end
        box.Size = UDim2.fromOffset(wMax, nR * H + (nR - 1) * GAPY)
        for ri, r in ipairs(rows) do
          local xx = (wMax - r.w) / 2
          local y = (ri - 1) * (H + GAPY)
          for _, c in ipairs(r) do
            c.f.Position = UDim2.fromOffset(xx, y)
            xx += c.w + GAPX
          end
        end
        for i = 1, #S.chips do S.chips[i].f.Visible = i <= n end
      end
      for i, it in ipairs(items) do   -- 开着的那几样：描边、底子、字亮起来（变了才写）
        local c = S.chips[i]
        local on = it[3] == true
        if c.on ~= on then
          c.on = on
          c.st.Color, c.st.Transparency = on and EDGE_ON or EDGE, on and 0.1 or 0.8
          c.f.BackgroundColor3 = on and BG_ON or BG
          c.l.TextColor3 = on and TXT or TXT_DIM
        end
      end
    end
    return S
  end
end

return KeyStrip

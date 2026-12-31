--!optimize 2
-- 光电画面侧栏。外部只写已有的 Text 和颜色，本模块负责字体、图标和布局。
local PodPanel = {}
local RGB, off, scale = Color3.fromRGB, UDim2.fromOffset, UDim2.fromScale
local round, min, max = math.round, math.min, math.max
local WHITE, MUTED, JADE = RGB(244, 249, 248), RGB(191, 207, 213), RGB(114, 238, 192)
local INK, LINE = RGB(12, 23, 29), RGB(172, 197, 203)
local KEYS = { "thr", "ias", "spd", "w1", "w2", "w3", "w4", "flr", "chf" }

local function box(parent, name, color, alpha)
  local f = Instance.new("Frame")
  f.Name, f.BorderSizePixel = name, 0
  f.BackgroundColor3, f.BackgroundTransparency = color, alpha
  f.ZIndex, f.Parent = 12, parent
  return f
end

local function outline(f, color, alpha, radius)
  local c = Instance.new("UICorner")
  c.CornerRadius, c.Parent = radius, f
  local s = Instance.new("UIStroke")
  s.Color, s.Thickness, s.Transparency = color, 1, alpha
  s.Parent = f
end

local function label(parent, name, font, color, align)
  local t = Instance.new("TextLabel")
  t.Name, t.BackgroundTransparency, t.BorderSizePixel = name, 1, 0
  t.Text, t.Font, t.TextColor3 = "", font, color
  t.TextXAlignment = align or Enum.TextXAlignment.Left
  t.TextWrapped, t.TextTruncate = false, Enum.TextTruncate.AtEnd
  t.ZIndex, t.Parent = 14, parent
  return t
end

local function rect(o, x, y, w, h)
  o.Position, o.Size = off(x, y), off(w, h)
end

-- 顶部文字带与侧栏共用底色。保留下沿，在矮屏上向上留出一整行数字高度。
function PodPanel.strip(tape, labels)
  tape.BackgroundColor3, tape.BackgroundTransparency = INK, 0.30
  for _, t in ipairs(labels) do
    t.TextColor3, t.TextWrapped = JADE, false
  end
  return function(midX, half, h, font, tick)
    local baseline = h * 0.1861
    local textH = max(font + 3, h * 0.0267)
    local height = textH + tick
    rect(tape, midX - half, baseline - height, half * 2, height + 1)
    for _, t in ipairs(labels) do t.TextSize = font end
    return height, textH / 2
  end
end

-- 用相对坐标画线条与圆环，适配不同 DPI，不依赖图集或特殊字符。
local function glyph(parent, kind, color)
  local root = box(parent, "PodIcon_" .. kind, INK, 1)
  root.ZIndex = 14
  local function shape(x, y, w, h, rot, radius)
    local p = box(root, "Ink", color, radius and 1 or 0)
    p.AnchorPoint, p.Position, p.Size = Vector2.new(0.5, 0.5), scale(x, y), scale(w, h)
    p.Rotation, p.ZIndex = rot or 0, 14
    if radius then outline(p, color, 0, UDim.new(radius, 0)) end
  end
  if kind == "Camera" then
    shape(0.5, 0.55, 0.9, 0.64, 0, 0.16)
    shape(0.5, 0.55, 0.34, 0.34, 0, 0.5)
    shape(0.33, 0.15, 0.3, 0.12)
    shape(0.82, 0.38, 0.09, 0.09)
  elseif kind == "Dial" then
    shape(0.5, 0.5, 0.82, 0.82, 0, 0.5)
    shape(0.56, 0.45, 0.43, 0.11, -50)
  elseif kind == "Wind" then
    for i = 0, 2 do shape(0.56 - i * 0.08, 0.24 + i * 0.26, 0.8 - i * 0.16, 0.105) end
  elseif kind == "Speed" or kind == "Chevron" then
    for i = 1, (kind == "Speed") and 2 or 1 do
      local x = kind == "Speed" and (0.3 + (i - 1) * 0.39) or 0.5
      shape(x, 0.35, 0.45, 0.12, 47)
      shape(x, 0.65, 0.45, 0.12, -47)
    end
  elseif kind == "Info" then
    shape(0.5, 0.5, 0.9, 0.9, 0, 0.5)
    shape(0.5, 0.32, 0.11, 0.11)
    shape(0.5, 0.63, 0.11, 0.32)
  else
    shape(0.5, 0.5, 0.42, 0.42, kind == "Diamond" and 45 or 0, 0.08)
  end
  return root
end

function PodPanel.new(G, parent, touchEnabled)
  local panel = box(parent, "PodPanel", INK, 0.19)
  outline(panel, LINE, 0.66, UDim.new(0, 6))
  local icon = glyph(panel, "Camera", JADE)
  local title = label(panel, "PodTitle", Enum.Font.GothamBold, WHITE)
  local trim = box(panel, "TitleTrim", JADE, 0)
  local rule = box(panel, "TitleRule", LINE, 0.68)
  local split = box(panel, "ListRule", LINE, 0.76)
  local bottom = box(panel, "LowerRule", LINE, 0.76)
  local footer = box(panel, "PodFooter", JADE, 0.91)
  local note = glyph(footer, "Info", JADE)
  local stat = label(footer, "PodStatus", Enum.Font.Roboto, WHITE)
  stat.TextWrapped = true
  local info, rows = {}, {}
  local symbols = { "Dial", "Wind", "Speed", "Chevron", "Chevron", "Chevron", "Chevron", "Diamond", "Square" }
  for i, key in ipairs(KEYS) do
    local item = i >= 4 and i <= 7
    local group = box(panel, "PodLine_" .. key, JADE, 1)
    local row = {
      group = group, icon = glyph(group, symbols[i], (i < 4 or item) and JADE or MUTED),
      cap = label(group, "PodInfoCap", Enum.Font.Roboto, MUTED),
      val = label(group, "PodInfoVal", Enum.Font.RobotoMono, WHITE, Enum.TextXAlignment.Right),
    }
    if item then
      row.nm = label(group, "PodInfoName", Enum.Font.Roboto, WHITE)
      -- 沿用现有前缀作为显示状态，用矢量图标替代字符，避免不同语言字体的基线偏差。
      row.pre = label(group, "PodInfoPre", Enum.Font.RobotoMono, JADE)
      row.pre.Visible = false
    end
    rows[i], info[key] = row, row
  end

  local lastSize, lastLang, lastMask, lastMark, lastNote, lastTouch
  local function layout(vs)
    local mask, count, mark = 0, 0, 0
    for i = 4, 7 do
      local r = rows[i]
      if r.cap.Text ~= "" or r.nm.Text ~= "" or r.val.Text ~= "" then
        mask, count = mask + 2 ^ (i - 4), count + 1
        if r.pre.Text == ">" then mark = i end
      end
    end
    local hasNote = stat.Text ~= ""
    -- 带键盘的平板也会显示两侧的触控区。
    local touch = touchEnabled or G.mobile
    if lastSize == vs and lastMask == mask and lastNote == hasNote and lastLang == G.lang and lastMark == mark and lastTouch == touch then return end
    lastSize, lastMask, lastNote, lastLang, lastMark = vs, mask, hasNote, G.lang, mark
    lastTouch = touch
    title.Text = G.T("eo.title")
    info.thr.cap.Text, info.ias.cap.Text, info.spd.cap.Text = G.L("节流阀", "THR"), G.L("表速", "IAS"), G.L("速度", "SPD")
    info.flr.cap.Text, info.chf.cap.Text = G.L("热焰弹", "FLR"), G.L("干扰箔", "CHFF")

    local w, h = vs.X, vs.Y
    local left = touch and 116 or math.clamp(round(w * 0.042), 16, 96)
    local room = math.floor(w * 0.5 - h * 0.232) - left - 12
    local compact = room < 166 or h < 310
    local small = compact or h < 540
    local u = math.clamp(min(h / 810, w / 1370), 0.9, 1.75)
    local font = compact and 11 or (small and 12 or round(16 * u))
    local line = compact and 15 or (small and 18 or round(25 * u))
    local pad = compact and 6 or (small and 9 or round(14 * u))
    local head = compact and 22 or (small and 30 or round(42 * u))
    local gap = compact and 4 or (small and 7 or round(11 * u))
    local width = min(room, small and 196 or round(274 * u))
    if compact then
      -- 横屏下方留在左侧触控区下沿和屏幕中部之间，竖屏改用上方的横栏。
      left = 10
      width = min(312, (w >= h) and math.floor(w / 2 - h * 0.14) - left - 5 or w - 20)
      width = min(w - 20, max(204, width))
    end
    local columns = compact and count > 0
    local inline = w < h and h < 620
    local bodyH = (columns and 5 or (5 + count)) * line + gap * ((columns or count == 0) and 1 or 2)
    local footH = inline and 0 or (font * 2 + pad)
    local top = head + math.floor(pad / 2)
    -- 定位时预留状态行，收起时只缩下沿，避免状态切换导致整栏文字上下跳。
    local fullH = top + bodyH + math.floor(pad / 2) + footH
    local height = hasNote and fullH or (fullH - footH)
    local y = round((h - fullH) / 2)
    if compact then
      if w >= h then y = h - fullH - 7
      else
        left = (w >= 2 * width + 40) and 10 or math.floor((w - width) / 2)
        y = max(4, min(round(h * 0.22), h - fullH - 342))
      end
    end
    rect(panel, left, y, width, height)
    local inner, ic = width - 2 * pad, round(head * 0.52)
    rect(icon, pad, round((head - ic) / 2), ic, ic)
    local noteW = inline and hasNote and math.floor(inner * 0.49) or 0
    rect(title, pad + ic + 8, 0, inner - ic - 8 - noteW, head)
    title.TextSize = font + 2
    rect(rule, pad, head - 1, inner, 1)
    rect(trim, pad, head - 2, ic + 3, 2)
    local colW = columns and math.floor((inner - 12) / 2) or inner
    local mid = pad + colW + 6
    split.Visible = count > 0
    if columns then rect(split, mid, top, 1, bodyH)
    else rect(split, pad, top + line * 3 + math.floor(gap / 2), inner, 1) end
    local lower = top + line * 3 + (columns and 0 or count * line + (count > 0 and gap or 0))
    rect(bottom, pad, lower + math.floor(gap / 2), colW, 1)
    local nextItem = 0
    for i, r in ipairs(rows) do
      local item = r.nm ~= nil
      local show = not item or r.cap.Text ~= "" or r.nm.Text ~= "" or r.val.Text ~= ""
      r.group.Visible = show
      if show then
        local x, rowY, span = pad, top + (i - 1) * line, colW
        if item then
          if columns then x, span = mid + 6, width - pad - mid - 6 end
          rowY = top + (columns and 0 or line * 3 + gap) + nextItem * line
          nextItem += 1
        elseif i >= 8 then rowY = lower + gap + (i - 8) * line end
        rect(r.group, x, rowY, span, line)
        local active = i == mark
        r.group.BackgroundTransparency = active and 0.84 or 1
        local size = round(line * 0.61)
        local hasIcon = span >= 130 or item
        r.icon.Visible = hasIcon and (not item or active)
        rect(r.icon, 0, round((line - size) / 2), size, size)
        local lead = hasIcon and (size + (columns and 2 or 5)) or 0
        local speed = i == 2 or i == 3
        local valW = item and round(font * 1.95) or round(font * (speed and 5.55 or 3.8))
        local capW = span - lead - valW - 3
        if item then
          capW = math.floor(capW * (columns and 0.35 or 0.4))
          rect(r.nm, lead + capW + 2, 0, span - lead - capW - valW - 5, line)
          r.nm.TextSize, r.nm.TextColor3 = font, active and JADE or WHITE
        end
        rect(r.cap, lead, 0, capW, line)
        rect(r.val, span - valW, 0, valW, line)
        r.cap.TextSize, r.val.TextSize = font, font
      end
    end
    footer.Visible = hasNote
    if inline and hasNote then
      rect(footer, width - pad - noteW, 0, noteW, head - 1)
      rect(note, 3, math.floor((head - 1 - font) / 2), font, font)
      rect(stat, font + 7, 0, noteW - font - 10, head - 1)
      stat.TextSize, stat.TextWrapped = font, false
    elseif hasNote then
      rect(footer, 1, height - footH - 1, width - 2, footH)
      rect(note, pad, math.floor((footH - font) / 2), font, font)
      rect(stat, pad + font + 6, 0, inner - font - 8, footH)
      stat.TextSize, stat.TextWrapped = font, true
    end
  end
  return { info = info, stat = stat, layout = layout }
end

return PodPanel

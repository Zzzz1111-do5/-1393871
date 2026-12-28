--!optimize 2
-- 光电画面上的字：顶上航向带的数字、左边一列（油门 / 速度、挂着的武器、热焰弹）。外部只写 Text，本模块管字体和位置。
--   12-28 第一百零九包（用户实拍「pod做的也不真实」）：原来左边是一张青色的圆角卡片——相机图标、标题、分隔线、底栏，像网页。
--   机上的光电画面是符号直接叠在视频上：没有底板、没有图标，一种颜色的等宽字，描一圈细黑边压得住亮的沙地。
--   位置照战雷官方截图量的比例（H = 屏高，以画面中心为原点）：字头列往左 0.4469 H，第一行往上 0.0913 H，行距 0.0208 H，
--   数值列再往右 0.0799 H，武器名列 0.1132 H，选着的那一行前面一个 >
local PodPanel = {}
local RGB, off = Color3.fromRGB, UDim2.fromOffset
local floor, max = math.floor, math.max
local INK = RGB(230, 230, 230)
local FLIGHT, STORES, DECOYS = { "thr", "ias", "spd" }, { "w1", "w2", "w3", "w4" }, { "flr", "chf" }

local function label(parent, name)
  local t = Instance.new("TextLabel")
  t.Name, t.BackgroundTransparency, t.BorderSizePixel = name, 1, 0
  t.Text, t.Font, t.TextColor3 = "", Enum.Font.RobotoMono, INK
  t.TextStrokeColor3, t.TextStrokeTransparency = RGB(0, 0, 0), 0.5
  t.TextXAlignment, t.TextYAlignment = Enum.TextXAlignment.Left, Enum.TextYAlignment.Center
  t.TextWrapped, t.ZIndex, t.Parent = false, 14, parent
  return t
end

-- 顶上的航向带：只有刻度和数字，没有底色。返回 layout(正中 x, 半宽, 屏高, 字号, 长刻度) → 带子多高, 数字的中线
function PodPanel.strip(tape, labels)
  tape.BackgroundTransparency = 1
  for _, t in ipairs(labels) do
    t.TextWrapped = false
    t.TextStrokeColor3, t.TextStrokeTransparency = RGB(0, 0, 0), 0.55
  end
  return function(midX, half, h, font, tick)
    local textH = max(font + 3, h * 0.0267)
    local height = textH + tick
    tape.Position, tape.Size = off(midX - half, h * 0.1861 - height), off(half * 2, height + 1)
    for _, t in ipairs(labels) do t.TextSize = font end
    return height, textH / 2
  end
end

function PodPanel.new(G, parent, touchEnabled)
  local root = Instance.new("Frame")
  root.Name, root.BackgroundTransparency, root.BorderSizePixel = "PodPanel", 1, 0
  root.ZIndex, root.Parent = 12, parent
  local info = {}
  local function row(key, store)
    local r = { cap = label(root, "PodInfoCap"), val = label(root, "PodInfoVal") }
    if store then r.nm, r.pre = label(root, "PodInfoName"), label(root, "PodInfoPre") end
    info[key] = r
  end
  for _, k in ipairs(FLIGHT) do row(k) end
  for _, k in ipairs(STORES) do row(k, true) end
  for _, k in ipairs(DECOYS) do row(k) end
  local stat = label(root, "PodStatus")

  local last = nil
  local function layout(vs)
    local n = 0
    for _, k in ipairs(STORES) do if info[k].cap.Text ~= "" then n += 1 end end
    local touch = touchEnabled or G.mobile
    local key = string.format("%d %d %d %s %s", vs.X, vs.Y, n, tostring(G.lang), tostring(touch))
    if key == last then return end
    last = key
    info.thr.cap.Text, info.ias.cap.Text, info.spd.cap.Text = G.L("节流阀", "THR"), G.L("表速", "IAS"), G.L("速度", "SPD")
    info.flr.cap.Text, info.chf.cap.Text = G.L("热焰弹", "FLR"), G.L("干扰箔", "CHFF")
    local H = vs.Y
    local font = max(11, floor(0.0132 * H / 0.72 + 0.5))
    local line = max(font + 3, 0.0208 * H)
    local colV = max(0.0799 * H, font * 4)          -- 数值列：中文字头三个字也放得下
    local colN = colV + max(0.0333 * H, font * 2)   -- 武器名列
    local x = max(floor(vs.X / 2 - 0.4469 * H), touch and 128 or 22)
    root.Position, root.Size = off(x, floor(H / 2 - 0.0913 * H)), off(floor(max(colN + font * 9, 0.3 * H)), 1)
    local y = 0
    local function put(t, px, w, size)
      t.Position, t.Size, t.TextSize = off(floor(px), floor(y)), off(floor(w), floor(line)), size or font
    end
    for _, k in ipairs(FLIGHT) do
      put(info[k].cap, 0, colV) put(info[k].val, colV, font * 7)
      y += line
    end
    y += 0.0118 * H
    for _, k in ipairs(STORES) do
      local r = info[k]
      put(r.pre, -font * 0.85, font) put(r.cap, 0, colV) put(r.val, colV, colN - colV) put(r.nm, colN, font * 9)
      if r.cap.Text ~= "" then y += line end
    end
    y += (n > 0) and 0.0118 * H or 0
    for _, k in ipairs(DECOYS) do
      put(info[k].cap, 0, colV) put(info[k].val, colV, font * 4)
      y += line
    end
    y += 0.0118 * H
    put(stat, 0, colN + font * 14)
  end
  return { info = info, stat = stat, layout = layout }
end

return PodPanel

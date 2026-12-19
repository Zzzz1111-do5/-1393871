-- python3 tools/mock/run.py tools/mock/podpanel.lua [shot=目录]
-- 单独挂载真实侧栏，用固定的示例文本检查排版。无需进入对局。
local T = dofile(MOCK_DIR .. "/common.lua")
local R, check = T.R, T.check
local scripts = dofile(MOCK_DIR .. "/load.lua")(R, SRC_DIR)
local path = TEST_ARGS:match("shot=(%S+)")
local dump = dofile(MOCK_DIR .. "/uidump.lua")
local me = R.addPlayer("Layout", 9348)
R.localPlayer = me
local Lang = R.require(R.services.ReplicatedStorage.Lang)
local C = { mobile = false, lang = "zh" }
function C.T(k) return Lang.t(C.lang, k) end
function C.L(zh, en) return Lang.pair(C.lang, zh, en) end
local gui = R.Instance.new("ScreenGui")
gui.Name, gui.IgnoreGuiInset, gui.Parent = "Fly", true, me.PlayerGui
local PodPanel = R.require(scripts.client[1].PodPanel)
local panel = PodPanel.new(C, gui)
local root = gui.PodPanel
local tape, labels = R.Instance.new("Frame"), {}
tape.Name, tape.BorderSizePixel, tape.Parent = "PodTape", 0, gui
for i=1,5 do
  local label = R.Instance.new("TextLabel")
  label.Name, label.Text = "PodHdgLabel", tostring(90+i*10)
  label.Font, label.BackgroundTransparency = R.Enum.Font.RobotoMono, 1
  label.AnchorPoint, label.Parent = R.Vector2.new(0.5,0.5), tape
  labels[i] = label
end
local sizeStrip = PodPanel.strip(tape, labels)
local I = panel.info
local function fill(n, status)
  I.thr.val.Text, I.ias.val.Text, I.spd.val.Text = "83 %", "1280 km/h", "360 km/h"
  I.flr.val.Text, I.chf.val.Text = "24", "114"
  for i = 1, 4 do
    local line = I["w"..i]
    line.cap.Text = i <= n and ("CH" .. i) or ""
    line.nm.Text = i <= n and (i == 4 and "Long sample name for clipping" or "CAM-0"..i) or ""
    line.val.Text = i <= n and tostring(i * 8) or ""
    line.pre.Text = (i == 2 and i <= n) and ">" or ""
  end
  panel.stat.Text = status or ""
end
local function rect(p)
  return {x=p.Position.X.Offset, y=p.Position.Y.Offset, w=p.Size.X.Offset, h=p.Size.Y.Offset}
end
local function overlap(a,b)
  return a.x < b.x+b.w and b.x < a.x+a.w and a.y < b.y+b.h and b.y < a.y+a.h
end
local function fits(a,w,h)
  return a.x >= 0 and a.y >= 0 and a.w > 0 and a.h > 0 and a.x+a.w <= w and a.y+a.h <= h
end
local function sample(w,h,mobile,n,lang,save)
  C.lang, C.mobile, R.viewSize = lang, mobile, R.Vector2.new(w,h)
  fill(n, n > 0 and C.L("画面已连接", "Camera connected") or "")
  panel.layout(R.viewSize)
  local bounds = rect(root)
  assert(fits(bounds,w,h), "卡片越界")
  local font, tick = math.max(11,math.floor(h*0.0132/0.72+0.5)), h*0.0194
  local base, y = sizeStrip(w/2, h*0.194, h, font, tick)
  local band = rect(tape)
  assert(not overlap(bounds,band) and fits(band,w,h), "侧栏或文字带相互遮挡")
  assert(y >= font/2 and y + font/2 < base-tick, "数字不应接触刻度")
  assert(math.abs(band.y + base - h*0.1861)<0.001, "下边缘仍在原位置")
  assert(not overlap(bounds,{x=w/2-10,y=h/2-10,w=20,h=20}), "画面中心应留空")
  if w >= h then
    assert(bounds.x + bounds.w < w/2, "侧栏跨过屏幕中心")
  end
  if mobile then
    assert(not overlap(bounds,{x=20,y=h-320,w=90,h=170}), "遮住左侧触控区")
    assert(not overlap(bounds,{x=w-260,y=h-340,w=250,h=230}), "遮住右侧触控区")
  end
  local visible = {}
  for _,row in pairs(I) do
    if row.group.Visible then
      local area = rect(row.group)
      assert(fits(area,bounds.w,bounds.h), "数据行越界")
      for _,other in ipairs(visible) do assert(not overlap(area,other), "行重叠") end
      visible[#visible+1] = area
      local cols = {}
      for _,name in ipairs({"cap","val","nm"}) do
        local t = row[name]
        if t then
          local box = rect(t)
          assert(fits(box,area.w,area.h), "文字越界")
          assert(t.TextSize >= 11 and t.TextSize+3 <= area.h and not t.TextWrapped, "字号或换行不符")
          assert(t.TextTruncate == R.Enum.TextTruncate.AtEnd, "长文本应当截断")
          for _,other in ipairs(cols) do assert(not overlap(box,other), "文字列重叠") end
          cols[#cols+1] = box
        end
      end
    end
  end
  assert(#visible == n + 5, "空行没有折叠")
  assert(root.PodTitle.Text == C.T("eo.title") and I.thr.cap.Text == C.L("节流阀","THR"), "语言未刷新")
  assert(root.PodFooter.Visible == (n > 0), "空状态栏不应占位")
  if n > 0 then
    local footer = rect(root.PodFooter)
    assert(fits(footer,bounds.w,bounds.h) and fits(rect(panel.stat),footer.w,footer.h), "状态栏越界")
    assert(not overlap(footer,rect(root.PodTitle)), "状态栏遮挡标题")
    for _,row in ipairs(visible) do assert(not overlap(footer,row), "状态栏遮挡正文") end
  end
  if lang == "zh" then
    for _,key in ipairs({"thr","flr","chf"}) do
      local t = I[key].cap
      assert(t.Size.X.Offset >= 3*t.TextSize, "常用三字标签不应截断")
    end
  end
  assert(I.w2.icon.Visible == (n >= 2) or not I.w2.group.Visible, "行标记错误")
  assert(I.spd.val.Font == R.Enum.Font.RobotoMono, "数字应使用等宽字体")
  if path and save then
    local pixel = R.UDim2.fromOffset
    for i, text in ipairs(labels) do
      text.Size = pixel(band.w/5, font+2)
      text.Position = pixel(band.w*(i-0.5)/5,y)
    end
    dump(T, me, path.."/"..w.."x"..h.."-"..lang..".json", true)
  end
end
local count0 = #root:GetDescendants()
for _,vp in ipairs({{3840,2160,false},{1920,1080,false},{1280,720,false},{1024,768,false},{960,540,false},
                    {1024,768,true},{844,390,true},{740,360,true},{640,360,true},{568,320,true},{390,844,true},{320,568,true}}) do
  local w, h, mobile = table.unpack(vp)
  local ok, err = pcall(function()
    for _,locale in ipairs(Lang.LIST) do
      for _,n in ipairs({0,2,4}) do
        sample(w,h,mobile,n,locale.code,n==4 and (locale.code=="zh" or locale.code=="de" or locale.code=="en"))
      end
    end
  end)
  check(ok, w.." × "..h.." 切换语言、折叠和满行布局"..(err and tostring(err) or ""))
end
sample(1280,720,false,4,"zh")
local row1 = I.w1.group
local anchor, oldH = rect(root).y, rect(root).h
panel.stat.Text = ""
panel.layout(R.viewSize)
check(rect(root).y == anchor and rect(root).h < oldH and not root.PodFooter.Visible, "收起状态行不会使标题和数据跳动")
I.w1.pre.Text, I.w2.pre.Text = ">", ""
panel.layout(R.viewSize)
check(I.w1.icon.Visible and not I.w2.icon.Visible, "行首图标随已有标记更新")
for i=1,120 do I.spd.val.Text = tostring(i).." km/h"; panel.layout(R.viewSize) end
check(row1 == I.w1.group and count0 == #root:GetDescendants(), "连续刷新复用组件")
check(#R.errors == 0, "没有脚本错误")
T.summary()

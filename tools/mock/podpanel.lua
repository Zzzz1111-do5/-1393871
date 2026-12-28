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
  local O = rect(root)
  local font, tick = math.max(11,math.floor(h*0.0132/0.72+0.5)), h*0.0194
  local base, y = sizeStrip(w/2, h*0.194, h, font, tick)
  local band = rect(tape)
  assert(y >= font/2 and y + font/2 < base-tick, "数字不应接触刻度")
  assert(math.abs(band.y + base - h*0.1861)<0.001, "下边缘仍在原位置")
  local seen, rows = {}, 0
  for key,row in pairs(I) do
    if row.cap.Text ~= "" then
      rows = rows + 1
      for _,name in ipairs({"cap","val","nm"}) do
        local t = row[name]
        if t and t.Text ~= "" then
          local b = rect(t)
          b.x, b.y = b.x + O.x, b.y + O.y
          b.w = math.min(b.w, #t.Text * t.TextSize * 0.62)   -- 字实际占多宽（等宽字；中文一个字三个字节，正好一个字号）
          assert(b.x >= 0 and b.y >= 0 and b.y + b.h <= h, "字出了屏幕")
          assert(t.TextSize >= 11 and t.TextSize + 3 <= b.h, "字号或行高不符")
          assert(not overlap(b,{x=w/2-10,y=h/2-10,w=20,h=20}), "画面中心应留空")
          assert(not overlap(b,band), "和航向带重叠")
          for _,o in ipairs(seen) do assert(not overlap(b,o), key .. "." .. name .. " 和别的字重叠") end
          seen[#seen+1] = b
        end
      end
    end
  end
  assert(rows == n + 5, "空行没有折叠")
  assert(I.thr.cap.Text == C.L("节流阀","THR"), "语言未刷新")
  assert(I.spd.val.Font == R.Enum.Font.RobotoMono, "数字应使用等宽字体")
  if path and save then dump(T, me, path.."/"..w.."x"..h.."-"..lang..".json", true) end
end
local plates = 0
for _,d in ipairs(gui:GetDescendants()) do if d:IsA("GuiObject") and d.BackgroundTransparency < 1 then plates = plates + 1 end end
check(plates == 0, "画面上只有字，没有底板、图标")
local count0 = #root:GetDescendants()
for _,vp in ipairs({{3840,2160,false},{1920,1080,false},{1280,720,false},{1024,768,false},{960,540,false},{1024,768,true},{844,390,true}}) do
  local w, h, mobile = table.unpack(vp)
  local ok, err = pcall(function()
    for _,locale in ipairs(Lang.LIST) do
      for _,n in ipairs({0,2,4}) do sample(w,h,mobile,n,locale.code,n==4 and (locale.code=="zh" or locale.code=="en")) end
    end
  end)
  check(ok, w.." × "..h.." 切换语言、折叠和满行布局"..(err and tostring(err) or ""))
end
for i=1,120 do I.spd.val.Text = tostring(i).." km/h"; panel.layout(R.viewSize) end
check(count0 == #root:GetDescendants(), "连续刷新复用组件")
check(#R.errors == 0, "没有脚本错误")
T.summary()

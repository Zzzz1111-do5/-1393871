-- 动作栏功能格（模拟器）：python3 tools/mock/run.py tools/mock/funcbar.lua
--   用户 12-03「把另一个ai做的图标给3d化 其次 目前下面那一堆图标太多 只把这个ai用得上留住 参考战雷」：
--   ① 功能格照战雷只留这辆车有、用得上的：战斗机只挂空空弹——只有雷达；挂对地弹、副油箱——再加吊舱、抛油箱；直升机——悬停 + 吊舱；
--      没雷达的不给雷达格；坦克只有装了扫雷犁才有那一格；起落架、减速板、地图、下车这些按键都不占格子了
--   ② 图标是立体图：导入了图集（models/ui/actpics.glb → Imported.Scenery.uiact0）就截图集（ImageRectSize = 一格），去色那张截 <名字>_g
local T = dofile(MOCK_DIR .. "/common.lua")
local R = T.R
local check = T.check

local G = T.boot()
G.fortsHold = true
G.aiVehOff = true
G.Config.Bots.minPerTeam = 0
T.runUntil(function() return G.worldReady end, 900)
local me = T.join("P1", 8811, true)
R.run(1)
local C = T.C
local RS = R.services.ReplicatedStorage
local AD = R.require(RS:FindFirstChild("AirDefs"))
local AP = R.require(RS:FindFirstChild("ActionPics"))

-- 假装导入了图集：Imported.Scenery.uiact0 里一块带贴图的网格
local imp = RS:FindFirstChild("Imported") or R.Instance.new("Folder")
imp.Name = "Imported"
imp.Parent = RS
local sc = imp:FindFirstChild("Scenery") or R.Instance.new("Folder")
sc.Name = "Scenery"
sc.Parent = imp
local f = R.Instance.new("Model")
f.Name = "uiact0"
local p = R.Instance.new("MeshPart")
p.Name = "N_uiact0__Body"
p.TextureID = "rbxassetid://7712345"
p.Parent = f
f.Parent = sc

local function fns(list)
  local t = {}
  for _, it in ipairs(list) do t[#t + 1] = it.fn end
  return table.concat(t, ",")
end
local function wlOf(d, pick)
  local wl = {}
  for _, s in ipairs(d.st or {}) do
    for _, w in ipairs(s.opts or {}) do
      local ww = AD.W[w]
      if ww and pick(ww) then table.insert(wl, w) break end
    end
  end
  return wl
end

print("① 每种车留哪几格")
local jetId, jetRd
for _, id in ipairs({ "f16c", "f15c", "j10c", "su27", "j11b" }) do
  local d = AD.get(id)
  if d and d.kind == "jet" then jetId, jetRd = id, d break end
end
check(jetRd ~= nil, "找到一架战斗机（" .. tostring(jetId) .. "）")
if jetRd then
  local aam = wlOf(jetRd, function(w) return w.kind == "aam" end)
  local ag = wlOf(jetRd, function(w) return w.kind == "agm" or w.kind == "bomb" end)
  local st = { d = jetRd, wl = aam, rd = { id = "x" }, tanks = 0 }
  local a = fns(C.FUNC_KEYS.air(st))
  check(a == "radar", "战斗机只挂空空弹：只有雷达格（" .. a .. "）")
  st = { d = jetRd, wl = ag, rd = nil, tanks = 2 }
  a = fns(C.FUNC_KEYS.air(st))
  check(#ag == 0 or a == "pod,droptank", "没雷达、挂对地弹和副油箱：吊舱、抛油箱，没有雷达格（" .. a .. "）")
  for _, it in ipairs(C.FUNC_KEYS.air({ d = jetRd, wl = ag, rd = { id = "x" }, tanks = 1 })) do
    check(it.fn ~= "gear" and it.fn ~= "map" and it.fn ~= "airbrake" and it.fn ~= "bail", "不占格子的按键（起落架、减速板、地图、跳伞）没有：" .. it.fn)
  end
end
local heli = AD.get("ah64e")
check(heli ~= nil, "AH-64E 在")
if heli then
  local ag = wlOf(heli, function(w) return w.kind == "agm" end)
  local a = fns(C.FUNC_KEYS.air({ d = heli, wl = ag, hover = true }))
  check(a == "hover,pod", "直升机挂地狱火：悬停 + 吊舱（" .. a .. "）")
  local h = C.FUNC_KEYS.air({ d = heli, wl = ag, hover = true })[1]
  check(h and h.on == true and h.key == "H", "悬停开着那格亮（" .. tostring(h and h.on) .. "）")
end
local em = R.Instance.new("Model")
check(fns(C.FUNC_KEYS.tank({ em = em })) == "", "坦克没装扫雷犁：一格功能都没有（瞄准镜、地图、下车这些不占格子）")
em:SetAttribute("Plow", false)
local tk = C.FUNC_KEYS.tank({ em = em })
check(fns(tk) == "plow" and tk[1].on == false, "装了扫雷犁：只有扫雷犁那一格（" .. fns(tk) .. "）")

print("② 立体图标（截图集）")
for _, nm in ipairs({ "radar", "pod", "droptank", "follow", "hover", "plow" }) do
  local gui = R.Instance.new("Frame")
  local ic = C.funcIcon(gui, nm, 30)
  local pic = ic and ic:GetAttribute("Pic3D")
  check(ic ~= nil and ic:IsA("ImageLabel") and pic ~= nil and AP.atlas[pic] ~= nil, nm .. "：立体图 " .. tostring(pic))
  if ic and ic:IsA("ImageLabel") then
    local at = AP.atlas[pic]
    check(ic.Image == "rbxassetid://7712345" and ic.ImageRectSize.X == AP.size and ic.ImageRectOffset.X == at[1] and ic.ImageRectOffset.Y == at[2],
      string.format("%s：截的是图集里那一格（%s @ %d,%d）", nm, tostring(ic.Image), ic.ImageRectOffset.X, ic.ImageRectOffset.Y))
    C.funcIconColor(ic, R.Color3.new(0.5, 0.5, 0.5), 0.1)
    check(ic.ImageColor3.R > 0.7 and math.abs(ic.ImageTransparency - 0.1) < 1e-6, nm .. "：关着的暗一点，不染成单色")
  end
end
local lab = R.Instance.new("ImageLabel")
check(C.actionPicOn(lab, "wBomb", true) and lab.ImageRectOffset.X == AP.atlas.wBomb_g[1] and lab.ImageRectOffset.Y == AP.atlas.wBomb_g[2],
  "打光了的弹截去色那张（wBomb_g）")

T.summary()

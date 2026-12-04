-- 每辆车的武器栏都凑得齐立体图（模拟器）：python3 tools/mock/run.py tools/mock/barpics.lua
--   用户 12-04「部分载具再游戏里的武器选项栏图标是2d的」：坦克 / 装甲车 / 防空车的动作栏（WtTank.lua）是「整排一起出、一格没有图整排退回 2D 剪影」——
--   哪辆车有一种弹、一件武器在 AmmoPics（Blender 渲的写实弹种图）里没有对应的图，那辆车整排就是 2D 的。
--   这里照 WtTank.buildSlots 的排法把每辆车的每一格过一遍：主炮 / 机炮的每种弹（Ballistics.GUN）要在 AmmoPics.ammo 里有图，
--   别的武器（机枪、导弹、火箭……）要在 AmmoPics.w 里有图，工具格（烟幕、维修、灭火、望远镜、侦察、火炮）要在 AmmoPics.tool 里有图，
--   而且指到的那张图在 pics（2 倍）里真的有。缺的一辆一辆列出来。
local T = dofile(MOCK_DIR .. "/common.lua")
local R = T.R
local check = T.check

T.mapName = "city"   -- 只读数据表：用建得快的图
local G = T.boot()
G.fortsHold = true
G.navyNoAI = true
G.aiVehOff = true
G.Config.Bots.minPerTeam = 0
local RS = R.services.ReplicatedStorage
local VD = R.require(RS:FindFirstChild("VehDefs"))
local BAL = R.require(RS:FindFirstChild("Ballistics"))
local AP = R.require(RS:FindFirstChild("AmmoPics"))

local ids = {}
for id, d in pairs(VD.D or VD.defs or {}) do
  if type(d) == "table" and d.weapons then ids[#ids + 1] = id end
end
if #ids == 0 and VD.list then
  for _, id in ipairs(VD.list()) do ids[#ids + 1] = id end
end
table.sort(ids)
check(#ids > 20, string.format("VehDefs 里有 %d 辆带武器的车", #ids))

local function has(name) return name ~= nil and AP.pics[name] ~= nil end
local missAmmo, missW, cars = {}, {}, {}
local nSlot = 0
for _, id in ipairs(ids) do
  local d = VD.get(id)
  local bad = {}
  for _, wid in ipairs(d.weapons or {}) do
    local list = BAL.GUN[wid]
    if list then
      for _, k in ipairs(list) do
        nSlot = nSlot + 1
        if not has(AP.ammo[k]) then
          bad[#bad + 1] = "弹 " .. k
          missAmmo[k] = (missAmmo[k] or 0) + 1
        end
      end
    elseif VD.W[wid] then
      nSlot = nSlot + 1
      if not has(AP.w[wid]) then
        bad[#bad + 1] = "武器 " .. wid
        missW[wid] = (missW[wid] or 0) + 1
      end
    end
  end
  if #bad > 0 then cars[#cars + 1] = id .. "（" .. table.concat(bad, "、") .. "）" end
end
local function keys(t)
  local o = {}
  for k, n in pairs(t) do o[#o + 1] = k .. "×" .. n end
  table.sort(o)
  return o
end
print(string.format("   一共 %d 辆车、%d 格武器 / 弹种", #ids, nSlot))
if #cars > 0 then
  print("   缺图的车：")
  for _, c in ipairs(cars) do print("     " .. c) end
  print("   缺图的弹：" .. table.concat(keys(missAmmo), "、"))
  print("   缺图的武器：" .. table.concat(keys(missW), "、"))
end
check(#cars == 0, string.format("每辆车的每一格都有立体图（缺图的车 %d 辆）", #cars))
for _, t in ipairs({ "arty", "bino", "ext", "fix", "scout", "smoke" }) do
  check(has(AP.tool[t]), "工具格有图：" .. t)
end
check(#R.errors == 0, "没有报错：" .. table.concat(R.errors, " | "))
T.summary()

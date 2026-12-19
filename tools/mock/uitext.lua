-- 界面文字不出戏（模拟器）：python3 tools/mock/run.py tools/mock/uitext.lua
--   用户 12-04「不要有任何的出戏文字表达 机制还原是基础 ui还原是最重要的」。玩家看得到的字（Lang.lua 的中 / 英文）：
--   ① 不提别的游戏、不写「估」、不写出处（维基百科、官方说法、公开资料）、不写开发口吻（游戏里按、刚开服、导入的模型、输出窗口、创作者后台）
--   ② 战斗里弹出来的提示（空战、开车、吊舱、改装件、战斗规则、核打击、雷达这几组）只写状态：中文不超过 30 个字
--      （按键说明、帮助、教程那几条是成排的键位，不算）
--   ③ 占位符是 {1} {2}，没有 %s / %d（Lang.t 不认）
local T = dofile(MOCK_DIR .. "/common.lua")
local R = T.R
local check = T.check

T.mapName = "city"   -- 只读文字表：用建得快的图
local G = T.boot()
G.fortsHold = true
G.navyNoAI = true
G.aiVehOff = true
G.Config.Bots.minPerTeam = 0
local Lang = R.require(R.services.ReplicatedStorage:FindFirstChild("Lang"))

local function ulen(s)   -- 按字数（UTF-8）
  local n = 0
  for _ in s:gmatch("[%z\1-\127\194-\244][\128-\191]*") do n = n + 1 end
  return n
end

-- ① 出戏的词
local BAD = { "战雷", "War Thunder", "（估", "估）", "维基百科", "官方说法", "公开资料", "游戏里按", "刚开服", "导入的原模型", "输出窗口", "创作者后台", "模拟器" }
-- 只给开发的人看的（Studio 里才出现）：不算
local DEV = { ["map.switchStudio"] = true, ["gm.allOpen"] = true }
local hit = {}
local nAll = 0
for k, zh in pairs(Lang.zh) do
  nAll = nAll + 1
  if not DEV[k] then
    local en = Lang.en[k] or ""
    for _, w in ipairs(BAD) do
      if zh:find(w, 1, true) or en:find(w, 1, true) then hit[#hit + 1] = k .. "（" .. w .. "）" break end
    end
    if zh:find("Studio", 1, true) then hit[#hit + 1] = k .. "（Studio）" end
  end
end
table.sort(hit)
check(nAll > 1500, string.format("Lang.lua 里 %d 条", nAll))
check(#hit == 0, string.format("没有出戏的词（%d 条：%s）", #hit, table.concat(hit, "、", 1, math.min(#hit, 40))))

-- ② 战斗里的提示只写状态
local GROUPS = { air = true, veh = true, drv = true, eo = true, kit = true, wt = true, wta = true, nuke = true, aa = true, aps = true, rd = true, nvg = true }
-- 成排的键位、帮助、教程、带数据的说明：不按这条卡
local function exempt(k)
  return k:find("help", 1, true) or k:find("hint", 1, true) or k:find("Hint", 1, true) or k:find("%.tip") or k:find("keys", 1, true)
    or k:find("^wt%.xr") or k:find("^air%.bs") or k:find("^wt%.spec") or k:find("^wt%.pl") or k:find("^rd%.scanT") or k:find("^wt%.rewards")
    or k:find("Sub$") or k:find("^nuke%.") and k:find("Sub", 1, true)
end
local long = {}
local nToast = 0
for k, zh in pairs(Lang.zh) do
  local g = k:match("^(%w+)%.")
  if g and GROUPS[g] and not exempt(k) then
    nToast = nToast + 1
    if ulen(zh) > 30 then long[#long + 1] = string.format("%s（%d 字）", k, ulen(zh)) end
  end
end
table.sort(long)
check(nToast > 200, string.format("战斗里的提示 %d 条", nToast))
check(#long == 0, string.format("都不超过 30 个字（超的 %d 条：%s）", #long, table.concat(long, "、", 1, math.min(#long, 60))))

-- ③ 占位符
local pct = {}
for k, zh in pairs(Lang.zh) do
  local en = Lang.en[k] or ""
  if zh:find("%%[sd]") or en:find("%%[sd]") then pct[#pct + 1] = k end
end
table.sort(pct)
check(#pct == 0, string.format("没有 %%s / %%d 占位符（%d 条：%s）", #pct, table.concat(pct, "、", 1, math.min(#pct, 12))))

check(#R.errors == 0, "没有报错：" .. table.concat(R.errors, " | "))
T.summary()

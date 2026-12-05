-- 把我们科技树里每辆地面车的武器、弹种打成 JSON，给 tools/wt/modtrees.py 跟战雷的武器、弹名对照用：
--   python3 tools/mock/run.py tools/wt/dump_ours.lua tools/wt/ours.json
-- （借模拟器把游戏的数据模块跑起来读；改了 VehDefs / TechTree / Ballistics 的车、武器以后重跑一遍）
local T = dofile(MOCK_DIR .. "/common.lua")
local R = T.R
T.mapName = "city"
local G = T.boot()
local _ = G
local RS = R.services.ReplicatedStorage
local VD = R.require(RS:FindFirstChild("VehDefs"))
local BAL = R.require(RS:FindFirstChild("Ballistics"))
local TT = R.require(RS:FindFirstChild("TechTree"))
local WD = R.require(RS:FindFirstChild("WtDamage"))
local out = {}
local function n(x) return (type(x) == "number") and string.format("%.4g", x) or "null" end
local function q(s) return '"' .. tostring(s):gsub('\\', '\\\\'):gsub('"', '\\"') .. '"' end
local items = {}
for _, it in pairs(TT.byKey) do items[#items + 1] = it end
table.sort(items, function(a, b) return a.key < b.key end)
for _, it in ipairs(items) do
  if it.branch == "ground" then
    local d = VD.get(it.play or "")
    local ws = {}
    for _, wid in ipairs(d and d.weapons or {}) do
      local list = BAL.GUN0 and BAL.GUN0[wid] or BAL.GUN[wid]   -- GUN0：手写的那张表（生成的每车弹药表盖上去以前的）
      local am = {}
      for _, k in ipairs(list or {}) do
        local a = BAL.AMMO[k]
        am[#am + 1] = "{" .. q("k") .. ":" .. q(k) .. "," .. q("name") .. ":" .. q(a and a.name or "") .. "," .. q("cls") .. ":" .. q(a and a.cls or "") .. "}"
      end
      local w = VD.W[wid]
      ws[#ws + 1] = "{" .. q("wid") .. ":" .. q(wid) .. "," .. q("kind") .. ":" .. q(w and w.kind or "") .. "," .. q("cal") .. ":" .. tostring(w and w.cal or 0)
        .. "," .. q("mag") .. ":" .. tostring(w and w.mag or 0) .. "," .. q("reserve") .. ":" .. tostring(w and w.reserve or 0)
        .. "," .. q("rate") .. ":" .. tostring(w and w.rate or 0) .. "," .. q("reload") .. ":" .. tostring(w and w.reload or 0)
        .. "," .. q("ammo") .. ":[" .. table.concat(am, ",") .. "]}"
    end
    out[#out + 1] = q(it.key) .. ":{" .. q("play") .. ":" .. q(it.play or "") .. "," .. q("rank") .. ":" .. tostring(it.rank or 0) .. "," .. q("year") .. ":" .. tostring(it.year or 0)
      .. "," .. q("nat") .. ":" .. q(it.nat or "") .. "," .. q("name") .. ":" .. q(it.name or "") .. "," .. q("br") .. ":" .. tostring(it.br or 0)
      .. "," .. q("ess") .. ":" .. tostring(d and d.ess == true) .. "," .. q("lrf") .. ":" .. tostring(not (d and d.lrf == false)) .. "," .. q("lws") .. ":" .. tostring(d and d.lws == true)
      .. "," .. q("smoke") .. ":" .. tostring(d and d.smoke ~= nil) .. "," .. q("wheeled") .. ":" .. tostring(d and d.arch == "wheeled")
      .. "," .. q("cat") .. ":" .. q(d and d.cat or "")
      -- 12-04（第四十一包：每辆车的数对到战雷资料卡）：机动、炮塔、重量、乘员布置——跟资料卡并排比用
      .. "," .. q("kmh") .. ":" .. n(d and d.speed and d.speed / 2.8 * 3.6) .. "," .. q("revKmh") .. ":" .. n(d and d.rev and d.rev / 2.8 * 3.6)
      .. "," .. q("accel") .. ":" .. n(d and d.accel) .. "," .. q("turn") .. ":" .. n(d and d.turn)
      .. "," .. q("trav") .. ":" .. n(d and d.turret and d.turret.trav)
      .. "," .. q("elevLo") .. ":" .. n(d and d.turret and d.turret.elev and d.turret.elev[1]) .. "," .. q("elevHi") .. ":" .. n(d and d.turret and d.turret.elev and d.turret.elev[2])
      .. "," .. q("mass") .. ":" .. n(d and d.mass) .. "," .. q("rdyN") .. ":" .. n(d and d.rdyN)
      .. "," .. q("lay") .. ":" .. q(d and WD.prof(d) and WD.prof(d).lay or "")
      .. "," .. q("weapons") .. ":[" .. table.concat(ws, ",") .. "]}"
  end
end
local f = io.open(TEST_ARGS, "w")
f:write("{" .. table.concat(out, ",\n") .. "}\n")
f:close()
print("写了 " .. #out .. " 辆")

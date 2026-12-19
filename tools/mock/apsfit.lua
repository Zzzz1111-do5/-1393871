-- 主动防御照真车选装、拦截动画（模拟器）：python3 tools/mock/run.py tools/mock/apsfit.lua
--   用户 11-28 夜「部分有主动防御系统的坦克 可以选装 然后 要给aps加一个动画」「跟现实一样 但是也不能破坏平衡」：
--   ① 哪些车能选哪一套：Trophy——M1A2 SEPv2（m1a2）、SEPv3、陆战队 M1A1（老模式 m1a1）、豹 2A7V（2A7A1）；GL5——99A；竞技场-M——T-90M；
--      M1A2 / SEP、科技树的 M1A1 / HC、T-90A、96 系都没有（原来 T-90 挂的是中国的 GL5、96 也给了）；每套 4～8 发、60 秒补一发
--   ② 豹 2A7V 装 Trophy：一发反坦克火箭打过来被拦——那一侧的发射器转向来袭弹（View 摆的 v.apsYaw）、拦截动画出来、一两秒后转回去；
--      车模上两侧发射器画出来了（没有爆反布局的车按炮塔尺寸摆）
--   ③ T-90M 装竞技场-M：正前方来的拦得住，正后方来的拦不了（只管前方 270°）
--   没有报错
local T = dofile(MOCK_DIR .. "/common.lua")
pcall(function() io.stdout:setvbuf("line") end)
local R, V3, CF = T.R, T.V3, T.CF
local check = T.check

local G = T.boot()
G.fortsHold = true
G.navyNoAI = true
G.aiVehOff = true
G.Config.Bots.minPerTeam = 0
T.runUntil(function() return G.worldReady end, 900)
if G.botsClear then G.botsClear() end   -- 电脑步兵（Bots.lua）12-01 删了
local me = T.join("P1", 8304, true)
T.runUntil(function() return G.round and (G.round.phase == "prep" or G.round.phase == "battle") end, 30)
R.run(1)
local C = T.C
local RS = R.services.ReplicatedStorage
local TM = R.require(RS:FindFirstChild("TankMods"))
local VD = R.require(RS:FindFirstChild("VehDefs"))
local Map = G.Map

print("① 哪些车能选哪一套")
local function opts(id)
  local F = TM.FOR[id]
  return F and table.concat(F.aps or {}, ",") or "（没有改装页）"
end
local want = {
  m1a2 = "none,trophy", m1a2sep3 = "none,trophy", m1a1 = "none,trophy", leo2a7v = "none,trophy",
  ztz99a = "none,gl5", t90m = "none,arenam",
  m1a2base = "none", m1a2sep = "none", m1a1base = "none", m1a1hc = "none", t90a = "none", ztz96 = "none", ztz96a = "none",
}
local bad = {}
for id, w in pairs(want) do
  local got = opts(id)
  -- 没有改装页（真车没有爆反那些块的同族变型：M1A2 / SEP、科技树的 M1A1 / HC）也就选不了主动防御，同「只能选无」
  if got ~= w and not (w == "none" and got == "（没有改装页）") then table.insert(bad, id .. "=" .. got .. "（该是 " .. w .. "）") end
end
check(#bad == 0, "主动防御照真车配" .. (#bad > 0 and ("：不对的 " .. table.concat(bad, "；")) or ""))
local tot = {}
for k, A in pairs(TM.APS) do
  local n = 0
  for _, l in ipairs(A.launchers) do n = n + l.n end
  tot[k] = n
  check(n >= 4 and n <= 8 and A.regen >= 60, string.format("%s：%d 发、%d 秒补一发（平衡：4～8 发、不快于 60 秒）", k, n, A.regen))
end

local tp = Map.POINTS and Map.POINTS[1] or { x = 0, z = 0 }
local bx, bz = tp.x + 60, tp.z + 60
local RPG = G.Config.Weapons.rpg
local function rocketAt(target, from, team)
  G.launch({ kind = "rocket", pos = from, vel = (target - from).Unit * RPG.speed, w = RPG, src = { team = team or "atk", name = "测试" }, ignore = {}, life = 4 })
end

print("② 豹 2A7V 装 Trophy：拦截时发射器转过去")
local d7 = VD.get("leo2a7v")
local e = G.newVehicle("def", "leo2a7v", G.vehBaseAt(d7, bx, bz, V3(0, 0, -1)), nil, { aps = "trophy" })
R.run(1.0)
check(e and e.aps and e.aps.n == 4, "Trophy 装上了（" .. tostring(e and e.aps and e.aps.n) .. " 发）")
local v = C.viewById and C.viewById(e.id)
local M = v and v.M
local nAps = 0
for _, it in ipairs(M and M.parts or {}) do if it[2] == "aps" then nAps = nAps + 1 end end
check(nAps >= 6 and M.apsPiv and M.apsPiv[1] and M.apsPiv[2], "车模两侧画了能转的发射器（" .. nAps .. " 块）")
local fx0, hit0 = C.apsFxCount or 0, G.apsHits or 0
local c0 = e.root.CFrame.Position
-- 从车的右前方 45° 打过来
local from = c0 + (e.root.CFrame.LookVector + e.root.CFrame.RightVector).Unit * 90 + V3(0, 2, 0)
rocketAt(c0, from)
local maxYaw = 0
for _ = 1, 40 do
  R.run(1 / 30)
  for _, y in pairs(v.apsYaw or {}) do maxYaw = math.max(maxYaw, math.abs(y)) end
end
check((G.apsHits or 0) == hit0 + 1, "拦下来了（服务器拦截 " .. ((G.apsHits or 0) - hit0) .. " 次）")
check((C.apsFxCount or 0) == fx0 + 1, "客户端放了拦截动画")
local last = C.apsFxLast or {}
print(string.format("   用的第 %s 个发射器（%s），转了 %.0f°", tostring(last.li), tostring(last.sys), math.deg(maxYaw)))
check(last.sys == "trophy" and last.li ~= nil and maxYaw > math.rad(10), "那一侧的发射器转向来袭弹（转了 " .. string.format("%.0f", math.deg(maxYaw)) .. "°）")
R.run(2.5)
local back = 0
for _, y in pairs(v.apsYaw or {}) do back = math.max(back, math.abs(y)) end
check(back < 1e-3, "两秒多以后转回去了")
G.removeEnt(e)
R.run(0.3)

print("③ T-90M 装竞技场-M：前方拦得住，正后方拦不了")
local d9 = VD.get("t90m")
local e9 = G.newVehicle("def", "t90m", G.vehBaseAt(d9, bx, bz + 80, V3(0, 0, -1)), nil, { aps = "arenam" })
R.run(1.0)
check(e9 and e9.aps and e9.aps.n == 8, "竞技场-M 装上了（" .. tostring(e9 and e9.aps and e9.aps.n) .. " 发）")
local c9 = e9.root.CFrame.Position
hit0 = G.apsHits or 0
rocketAt(c9, c9 + e9.root.CFrame.LookVector * 90 + V3(0, 2, 0))
R.run(1.3)
check((G.apsHits or 0) == hit0 + 1, "正前方来的拦住了")
hit0 = G.apsHits or 0
rocketAt(c9, c9 - e9.root.CFrame.LookVector * 90 + V3(0, 2, 0))
R.run(1.3)
check((G.apsHits or 0) == hit0, "正后方来的拦不了（" .. ((G.apsHits or 0) - hit0) .. " 次）")
check(#R.errors == 0, "没有报错：" .. table.concat(R.errors, " | "):sub(1, 800))
T.summary()

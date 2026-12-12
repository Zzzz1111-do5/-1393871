-- 挂载窗口的 RCS（雷达反射截面）截图（12-08 用户「挂导弹要能影响隐身 你把rcs做的细节一点」）：python3 tools/mock/run.py tools/mock/rcsshot.lua dir=<输出目录（先建好）>
--   打开歼-20 的挂载表、选「野兽」（翼下挂两枚 KD-88）；再打开 F-16C 选对空那套——左上角的 RCS 方位图（灰线不挂、琥珀色这一套）、
--   右边「性能参数变化」最后两行（迎头 RCS、被雷达发现的距离）各截一张：每张写成 JSON（tools/mock/uidump.lua），
--   tools/mock/hud_render.py 画成图：for f in <目录>/*.json; do SS=2 BIG=1 python3 -I tools/mock/hud_render.py $f ${f%.json}.png; done
local T = dofile(MOCK_DIR .. "/common.lua")
local R = T.R
local check = T.check
local dump = dofile(MOCK_DIR .. "/uidump.lua")
local dir = (TEST_ARGS or ""):match("dir=(%S+)") or "."

T.wtMode = true
T.matchMode = true
local G = T.boot()
G.fortsHold = true
G.navyNoAI = true
G.aiVehOff = true
G.Config.Bots.minPerTeam = 0
G.Config.Match.wait = 600
T.runUntil(function() return G.worldReady end, 900)
local RS = R.services.ReplicatedStorage
local AD = R.require(RS:FindFirstChild("AirDefs"))
local me = T.join("P1", 9573, true)
T.runUntil(function() return G.round ~= nil end, 30)
local C = T.C
T.leaveMenu()
T.runUntil(function() return G.rangeReady == true and T.findNamed("HangarGo") ~= nil end, 120, 1 / 10)
R.run(1)
T.act("redeem", "Zhengyongshuo")   -- 全部解锁
R.run(1)
local gui = C.loadoutGui
local function named(name, root)
  for _, x in ipairs((root or gui):GetDescendants()) do if x.Name == name then return x end end
  return nil
end
local function shot(key, preset, tag, same)   -- same：这一套全在弹舱里（RCS 不变）
  local ok = false
  R.as("client", function() ok = C.openLoadout(key) end)
  R.run(1)
  local row = named("Preset_" .. preset)
  check(ok and row ~= nil, key .. "：开了挂载表、有「" .. preset .. "」那一行")
  if row then T.press(row) R.run(1) end
  local box = named("RcsPlot")
  local f0, f1, s1 = box and box:GetAttribute("Front0"), box and box:GetAttribute("Front1"), box and box:GetAttribute("Side1")
  local okF = f0 and f1 and ((same and math.abs(f1 - f0) < 1e-9) or (not same and f1 > f0 * 1.5))
  check(box ~= nil and T.visible(box) and okF, string.format("%s「%s」：方位图在、迎头 %s → %s m²（侧面 %s）%s", key, preset, tostring(f0), tostring(f1), tostring(s1), same and "——全在弹舱里，不变" or ""))
  local rr, rk = named("PerfRow_r"), named("PerfRow_k")
  local vr, vk = rr and named("Val", rr), rk and named("Val", rk)
  local okV = vr and vk and ((same and vr.Text:sub(1, 1) ~= "+") or (not same and vr.Text:sub(1, 1) == "+" and vk.Text:find("%%") ~= nil))
  check(okV, "性能参数变化：迎头 RCS " .. tostring(vr and vr.Text) .. "、被发现距离 " .. tostring(vk and vk.Text))
  dump(T, me, dir .. "/rcs_" .. tag .. ".json", true)
  T.press(named("Back"))
  R.run(0.8)
end
shot("cn_j20", "beast", "j20_beast")
shot("cn_j20", "aa", "j20_aa", true)
shot("us_f16c", "aa", "f16c_aa")
check(#R.errors == 0, "没有报错：" .. table.concat(R.errors, " | ", 1, math.min(#R.errors, 3)))
T.summary()

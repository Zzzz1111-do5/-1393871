-- 《赤桥雪谷》的出击页：每边两处出生区（Map.PADS）的图多一行「出生区」。python3 tools/mock/run.py tools/mock/vermilionspawn.lua
--   ① 地面车：有「北」「南」两个键，没选过哪个都不亮（服务器挑）；点了「南」再出击，请求里带着 2
--   ② 固定翼（空中出生）：没有这一行；③ 没有 Map.PADS 的图（阿哈加尔）：没有这一行，请求照旧
local T = dofile(MOCK_DIR .. "/common.lua")
local R = T.R
local scripts = dofile(MOCK_DIR .. "/load.lua")(R, SRC_DIR)
R.viewSize = R.Vector2.new(1280, 720)
R.localPlayer = R.addPlayer("P1", 9174)
local function slot(key, branch)
  return { key = key, name = key, it = { key = key, branch = branch, rank = 1 }, can = true, sp = "SP 100 / 200" }
end
local list = { slot("Tank", "ground"), slot("Heli", "heli"), slot("Jet", "air") }
local selected = 1
local requests = {}
local C = {
  lang = "zh",
  Map = { POINTS = { { id = "A", x = -341, z = -3332 }, { id = "B", x = 0, z = 0 }, { id = "C", x = 341, z = 3276 } },
    PADS = { atk = { veh = {}, heli = {} }, def = { veh = {}, heli = {} } } },
  hangarActive = function() return true end,
  mapGridRef = function() return "E5" end,
  techLineup = function() return list, selected end,
  techSelectSlot = function(i) selected = i end,
  R = { Act = { FireServer = function(_, op, key, zone) table.insert(requests, { op, key, zone }) end } },
}
C.Theme = R.require(R.services.ReplicatedStorage:FindFirstChild("Theme"))
function C.L(zh, en) return C.lang == "zh" and zh or en end
local function state()
  C.S = { pick = true, phase = "battle", map = "vermilion", mission = "dom", left = 600, team = "atk", tickets = 800, ticketsDef = 800, ticketsMax = 800,
    wt = { sp = 400 }, points = { { id = "A", owner = "none", cap = 0 }, { id = "B", owner = "none", cap = 0 }, { id = "C", owner = "none", cap = 0 } } }
  R.run(0.2)
end
R.as("client", function() R.require(scripts.client[1]:FindFirstChild("WtSpawn")).init(C) end)
state()
local function get(name) return C.wtSpawnGui:FindFirstChild(name, true) end
print("① 地面车")
T.check(get("SelName").Text == "Tank", "选中的是坦克")
local n, s = get("SpawnZone_1"), get("SpawnZone_2")
T.check(n ~= nil and s ~= nil, "有「北」「南」两个出生区的键")
T.check(n and n.Text:find("北") and n.Text:find("A") and s.Text:find("南") and s.Text:find("C"), "写着离哪个据点近（" .. tostring(n and n.Text) .. " / " .. tostring(s and s.Text) .. "）")
T.check(C.wtSpawnZone() == nil, "没选过：让服务器挑")
T.press(get("SpawnGo"))
T.check(#requests == 1 and requests[1][1] == "deployVeh" and requests[1][2] == "Tank" and requests[1][3] == nil, "没选出生区就出击：请求里不带")
R.run(3.5)
T.press(get("SpawnZone_2"))
R.run(0.1)
T.check(C.wtSpawnZone() == 2, "点了「南」")
T.press(get("SpawnGo"))
T.check(#requests == 2 and requests[2][2] == "Tank" and requests[2][3] == 2, "再出击：请求里带着 2（南边的车场）")
R.run(3.5)
print("② 直升机、固定翼")
T.press(get("Spawn_Heli"))
R.run(0.2)
T.check(get("SelName").Text == "Heli" and get("SpawnZone_1") ~= nil, "直升机也能选出生区")
T.press(get("Spawn_Jet"))
R.run(0.2)
T.check(get("SelName").Text == "Jet" and get("SpawnZone_1") == nil, "固定翼在空中出生：没有这一行")
print("③ 没有两处出生区的图")
C.Map.PADS = nil
T.press(get("Spawn_Tank"))
R.run(0.2)
T.check(get("SelName").Text == "Tank" and get("SpawnZone_1") == nil, "阿哈加尔这样的图：没有这一行")
T.summary()

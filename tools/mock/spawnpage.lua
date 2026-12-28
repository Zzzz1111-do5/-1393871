-- 局内再出击页。直接接入不同战况快照，覆盖手机布局与跨帧操作。
-- python3 tools/mock/run.py tools/mock/spawnpage.lua [mobile]
local T = dofile(MOCK_DIR .. "/common.lua")
local R = T.R
local scripts = dofile(MOCK_DIR .. "/load.lua")(R, SRC_DIR)
local mobile = TEST_ARGS:match("mobile") ~= nil
R.touch = mobile
R.viewSize = mobile and R.Vector2.new(568, 320) or R.Vector2.new(1280, 720)
R.localPlayer = R.addPlayer("P1", 9173)
local function slot(key, can)
  return { key = key, name = key, it = { key = key, branch = "ground", rank = 1 }, can = can, sp = can and "SP 100 / 200" or "Used up" }
end
local list = { slot("First", false), slot("Second", true), slot("Third", true) }
local selected = 1
local requests = {}
local C = {
  lang = "zh", Map = { POINTS = { { id = "A", x = 20, z = 10 } } },
  hangarActive = function() return true end,
  mapGridRef = function() return "D3" end,
  techLineup = function() return list, selected end,
  techSelectSlot = function(i) selected = i end,
  R = { Act = { FireServer = function(_, op, key) table.insert(requests, { op, key }) end } },
}
C.Theme = R.require(R.services.ReplicatedStorage:FindFirstChild("Theme"))
function C.L(zh, en) return C.lang == "zh" and zh or en end
local function state(owner, contested)
  C.S = {
    pick = true, phase = "battle", map = "hoggar", left = 45, team = "def",
    tickets = 750, ticketsDef = 625, ticketsMax = 800, wt = { sp = 200, ln = { First = 2 } },
    points = { { id = "A", owner = owner, atk = 2, def = contested and 2 or 0, cap = 0.42 } },
  }
  R.run(0.2)
end
R.as("client", function() R.require(scripts.client[1]:FindFirstChild("WtSpawn")).init(C) end)
state("def")
local function get(name) return C.wtSpawnGui:FindFirstChild(name, true) end
local root = get("Root")
local scale = root:FindFirstChildOfClass("UIScale").Scale
T.check(root.Size.X.Offset * scale <= R.viewSize.X + 0.1 and root.Size.Y.Offset * scale <= R.viewSize.Y + 0.1, "画布没有被屏幕裁切")
T.check(get("SpawnGo").Size.Y.Offset * scale >= 28, "小屏仍有足够的出击按钮高度")
T.check(get("SelName").Text == "Second", "选中的车已用完，优先显示能出的车")
T.check(get("Tickets1").Text == "625" and get("Tickets2").Text == "750", "我方兵力在前，按自己的队伍排")
T.check(get("Control").Text == "我方" and get("GridRef").Text:find("D3"), "据点的队属与地图格子")
local card, zone = get("Spawn_Second"), get("Zone1")
state("atk", true)
T.check(get("Control").Text == "争夺中" and get("Progress").Size.X.Scale == 0.42, "战况刷新且占领进度正确")
T.check(get("Spawn_Second") == card and get("Zone1") == zone, "战况变化复用卡片和据点行")
C.S = { pick = true, phase = "battle", mode = "assault", left = 30, team = "def", tickets = 400, ticketsMax = 500,
  wt = { sp = 200 }, points = { { id = "A", owner = "def", prog = 0.65, act = true }, { id = "B", owner = "def", act = false } } }
R.run(0.2)
T.check(get("Tickets1").Text == "2" and get("Tickets2").Text == "400", "突破防守方按剩余据点计分")
T.check(get("Control").Text == "防守" and get("Progress").Size.X.Scale == 0.65, "突破显示单向占领进度")
C.lang = "en"
state("atk")
T.check(get("Control").Text == "Enemy" and T.say(get("SpawnLeave")) == "Leave battle", "中途切换语言，战况与底栏都刷新")
C.loadoutOpen = function() return true end
T.tap(R.Enum.KeyCode.Return)
T.check(#requests == 0, "弹窗后的回车不会出击")
C.loadoutOpen = nil
T.press(get("Spawn_Third"))
T.tap(R.Enum.KeyCode.Return)
T.press(get("SpawnGo"))
T.check(#requests == 1 and requests[1][1] == "deployVeh" and requests[1][2] == "Third", "刚选车就回车再连点，只请求一次正确的车")
R.run(3.5)
T.press(get("Spawn_Second"))
T.press(get("Spawn_Second"))
T.check(#requests == 2 and requests[2][2] == "Second", "超时后可以重新双击出击")
C.S = { alive = true }
R.run(0.2)
T.check(not C.wtSpawnOn(), "坐进车，收起出击页")
T.summary()

-- 沙盘建国（模拟器）：多人组队（第八十四包）——python3 tools/mock/run.py tools/mock/rts_room.lua
--   P1（本机客户端）开出征窗 = 开房间；P2、P3（只有服务器这边，命令直接打给服务器）在首都点「加入对手」「加入盟友」；
--   房主请出、再加入；不是房主的点开战不算；房主开战：四国（P1、P3 一边，P2 + 电脑一边），各自的国家、出生点、命令只管自己的；
--   P2 掉线 → 他的国家电脑接管、这一局接着打；P3 也走 → 还剩房主，接着打；打赢：房主的首都拿到奖励；结算表写着玩家名
local T = dofile(MOCK_DIR .. "/common.lua")
pcall(function() io.stdout:setvbuf("line") end)
local R = T.R
local check = T.check
T.rts = true
local G = T.boot()
local S = T.S
check(S ~= nil and S.startFromLobby ~= nil, "沙盘建国的服务器起来了")
if not S then T.summary() return end
local p1 = T.join("P1", 7001, true)
local p2 = T.join("P2", 7002, false)
local p3 = T.join("P3", 7003, false)
R.run(1)
local C = T.C and (T.C.rtsC or T.C)
check(C ~= nil and C.cmd ~= nil, "房主的客户端起来了")
if not C or not C.cmd then T.summary() return end
T.runUntil(function() return C.cap ~= nil and C.capReady end, 200, 0.1)
check(C.capReady, "房主在首都")
-- 只在服务器这边的玩家发命令（模拟器里他们没有客户端）
local function as2(pl, op, ...)
  local a = table.pack(...)
  R.as("server", function() S.R.Cmd.OnServerEvent:Fire(pl, op, table.unpack(a, 1, a.n)) end)
  R.run(0.3)
end
local shotDir = TEST_ARGS:match("shot=(%S+)")
local dump = shotDir and dofile(MOCK_DIR .. "/uidump.lua")

---------------------------------------------------------------- 别人组队：首都顶上那条

as2(p3, "roomOpen")
check(S.room ~= nil and S.room.host == p3, "P3 开了一个房间")
R.run(0.3)
local stripT = nil
for _, t in ipairs(T.texts("在组一局")) do stripT = t end
check(stripT ~= nil, "本机首都顶上一条「某某在组一局」")
if dump then dump(T, p1, shotDir .. "/room_strip.json", true) end
local joinB = T.findButton("^加入对手$")
check(joinB ~= nil, "有「加入对手」")
if joinB then T.press(joinB) end
R.run(0.5)
local _, mm = nil, nil
for _, m in ipairs(S.room and S.room.members or {}) do if m.pl == p1 then mm = m end end
check(mm ~= nil and mm.side == "enemy", "点了就加入了（对手一边）")
local inT = false
for _, t in ipairs(T.texts("已加入")) do inT = true end
check(inT, "那一条变成「已加入……等开战」")
if dump then dump(T, p1, shotDir .. "/room_joined.json", true) end
-- 别人在组：本机点「出征」也开不了自己的房间，出征窗写着「某某在组一局」
R.as("client", function() C.openSortie() end)
R.run(0.4)
check(S.room.host == p3, "别人在组的时候开不了自己的房间")
local busyOk = false
for _, t in ipairs(T.texts("在组一局：在首都顶上点")) do busyOk = true end
check(busyOk, "出征窗写着别人在组、去顶上加入")
local cancelB = T.findButton("^取消$")
if cancelB then T.press(cancelB) end
local leaveB = T.findButton("^退出$")
check(leaveB ~= nil, "有「退出」")
if leaveB then T.press(leaveB) end
R.run(0.5)
check(#S.room.members == 0, "退出了")
as2(p3, "roomClose")
check(S.room == nil, "P3 关了出征窗：房间散了")
R.run(0.3)
local gone = true
for _, t in ipairs(T.texts("在组一局")) do gone = false end
check(gone, "顶上那条收起来了")

---------------------------------------------------------------- 开房间、加入

R.as("client", function() C.openSortie() end)
R.run(0.5)
check(S.room ~= nil and S.room.host == p1, "房主打开出征窗：开了一个房间")
check(C.match and C.match.room and C.match.room.host == 7001, "房主那边收到了房间")
local info2 = S.matchInfo(S.pinfo(p2))
check(info2.room ~= nil and info2.room.host == 7001 and info2.room.hostName ~= nil, "别人那边也收到了（顶上那条「某某在组一局」）")
as2(p2, "roomJoin", "enemy")
as2(p3, "roomJoin", "ally")
local ri = S.roomInfo()
check(ri and #ri.members == 2, "两个人加入了（" .. (ri and #ri.members or 0) .. "）")
local sides = {}
for _, m in ipairs(ri and ri.members or {}) do sides[m.uid] = m.side end
check(sides[7002] == "enemy" and sides[7003] == "ally", "一个当对手、一个当盟友")
-- 房主请出 P3，P3 再加入
R.as("client", function() C.cmd("roomSide", 7003, "kick") end)
R.run(0.5)
check(#S.room.members == 1, "房主能请出去")
as2(p3, "roomJoin", "ally")
check(#S.room.members == 2, "请出去的人还能再加入")
-- 出征窗里列着两个真人
R.run(0.3)
local seen = 0
local lob = R.localPlayer.PlayerGui:FindFirstChild("RtsLobby")
for _, d in ipairs(lob and lob:GetDescendants() or {}) do
  if d.ClassName == "TextLabel" and (string.find(d.Text, "P2", 1, true) or string.find(d.Text, "P3", 1, true)) then seen = seen + 1 end
end
check(seen >= 2, "出征窗里列着加入的两个人（" .. seen .. "）")
if dump then dump(T, p1, shotDir .. "/room_sortie.json", true) end
-- 不是房主的点开战：不算
as2(p2, "start", { enemies = { { persona = "rush", level = "easy" } }, allies = {}, clock = 15 })
check(S.phase ~= "play", "不是房主点开战不算")

---------------------------------------------------------------- 开战

local startB = T.findButton("^开战$")
check(startB ~= nil, "出征窗有「开战」")
if startB then T.press(startB) end
T.runUntil(function() return S.phase == "play" end, 10, 0.1)
check(S.phase == "play", "房主开战了")
local nid1, nid2, nid3 = S.P[p1] and S.P[p1].nid, S.P[p2] and S.P[p2].nid, S.P[p3] and S.P[p3].nid
local nN = 0
for _ in pairs(S.nations) do nN = nN + 1 end
check(nN == 4, "一局四国（" .. nN .. "）")
check(nid1 and nid1 > 0 and nid2 and nid2 > 0 and nid3 and nid3 > 0 and nid1 ~= nid2 and nid2 ~= nid3, "三个真人各管一国")
local n1, n2, n3 = S.nations[nid1 or 0], S.nations[nid2 or 0], S.nations[nid3 or 0]
check(n1 and n3 and n2 and n1.team == n3.team and n1.team ~= n2.team, "房主和盟友一边、对手另一边")
local aiB = nil
for _, n in pairs(S.nations) do if n.ai then aiB = n end end
check(aiB ~= nil and n2 and aiB.team == n2.team, "电脑对手跟加入对手的人一边")
local starts = {}
local dupStart = false
for _, n in pairs(S.nations) do
  if starts[n.start] then dupStart = true end
  starts[n.start] = true
end
check(not dupStart, "四国四个出生点")
check(n2 and n2.human == p2 and n2.pname == "P2", "对手那国是 P2 的（写着玩家名）")
check(S.room == nil, "开战以后房间收了")
-- 各自的命令只管自己的单位：P2 让自己的步枪兵走、也试着让房主的兵走
local mine2, theirs = nil, nil
for _, u in ipairs(S.ulist) do
  if u.owner == nid2 and u.key == "rifle" then mine2 = mine2 or u end
  if u.owner == nid1 and u.key == "rifle" then theirs = theirs or u end
end
local tx0, tz0 = theirs and theirs.x, theirs and theirs.z
if mine2 then as2(p2, "move", { mine2.id }, mine2.x + 30, mine2.z) end
if theirs then as2(p2, "move", { theirs.id }, theirs.x + 30, theirs.z) end
R.run(2)
check(mine2 and mine2.order ~= nil, "P2 的命令管得了自己的兵")
check(theirs and (theirs.order == nil or theirs.order.k ~= "move" or math.abs(theirs.order.x - (tx0 + 30)) > 1), "P2 的命令管不了别人的兵")
-- 房主客户端：自己是哪一国、谁是敌人
check(C.you == nid1, "房主的客户端知道自己是哪一国")
check(C.rel(nid2) == "enemy" and C.rel(nid3) == "ally", "房主那边：P2 是敌人、P3 是盟友")

---------------------------------------------------------------- 掉线：电脑接管

R.as("server", function() R.services.Players.PlayerRemoving:Fire(p2) end)
R.run(0.5)
check(S.phase == "play", "对手掉线了，这一局接着打")
check(n2 and n2.ai ~= nil and n2.human == nil and n2.aiTook, "掉线那一国电脑接管了")
for _ = 1, 40 do S.step(S.D.TICK) end
check(n2 and n2.aist ~= nil, "电脑真的在管那一国了")
R.as("server", function() R.services.Players.PlayerRemoving:Fire(p3) end)
R.run(0.5)
check(S.phase == "play", "盟友也走了，还剩房主：接着打")

---------------------------------------------------------------- 打赢

local funds0 = C.cap and C.cap.funds or 0
R.as("server", function()
  for _, b in ipairs(S.blist) do
    if b.owner ~= 0 and S.enemy(nid1, b.owner) then S.removeBuilding(b, nid1) end
  end
  for _, u in ipairs(S.ulist) do
    if S.enemy(nid1, u.owner) and u.def.deploys then S.removeUnit(u, nid1) end
  end
end)
T.runUntil(function() return S.phase == "over" end, 15, 0.1)
check(S.phase == "over" and S.winner == n1.team, "房主这边打赢了")
T.runUntil(function() return C.cap and C.cap.funds > funds0 end, 10, 0.1)
check(C.cap and C.cap.funds > funds0, string.format("奖励进了房主的国库（%d → %d）", funds0, C.cap and C.cap.funds or 0))
local nameShown = false
for _, t in ipairs(T.texts("P2")) do nameShown = true end
check(nameShown, "结算表写着对手的玩家名")
local aiShown = false
for _, t in ipairs(T.texts("电脑接管")) do aiShown = true end
check(aiShown, "结算表写着「电脑接管」")
check(#R.errors == 0, "没有脚本报错" .. ((#R.errors > 0) and ("：" .. tostring(R.errors[1])) or ""))
T.summary()

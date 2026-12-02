--!optimize 2
-- Roblox全面大战场（服务器）——地面防空车的雷达（用户 11-28 夜「然后 部分地面载具开雷达要会暴露自身位置」「然后地面载具也要有雷达探测能力和雷达图标哈」）
--   ① 开关（客户端 AaFcs.lua：Alt+R）：车模属性 RadarOn（没写 = 开着，出车默认开）——开着的时候在发射：敌方飞行员的告警器（WtFlight.lua）
--      在雷达作用距离里、视线没被山挡着就看得到它（方位、代号），关了就看不到（自己的火控也没了雷达：不标框、不算提前量、锁不了）
--   ② 雷达锁定（客户端 Q 锁着一架飞机，半秒报一次）：服务器看一眼（开着雷达、敌方的飞机、跟踪距离里）转告那架的飞行员（rwrLock，同敌机雷达锁定）：
--      告警器上这辆车的代号变虚线、嘀嘀响
local RS = game:GetService("ReplicatedStorage")

local GroundRadar = {}

function GroundRadar.init(G)
  local GR = require(RS:WaitForChild("GroundRadars"))
  local now = os.clock

  local function myRadarVeh(P)
    local e = P and P.vehicle
    if not e or not e.alive or e.air or not e.model then return nil end
    local rd = GR.of(e.def and e.def.id)
    if not rd then return nil end
    return e, rd
  end

  G.ACT.gRadar = function(P, on)
    local e = myRadarVeh(P)
    if not e then return end
    on = on == true
    e.radarOn = on
    e.model:SetAttribute("RadarOn", on)
    G.msg(P.pl, "info", on and "grad.on" or "grad.off")
  end

  G.ACT.gRadarLock = function(P, tid)
    local e, rd = myRadarVeh(P)
    if not e or not GR.on(e.model) then return end
    local tg = (type(tid) == "string") and G.entById and G.entById[tid] or nil
    if not tg or not tg.alive or not tg.air or tg.team == e.team or not tg.root or not e.root then return end
    local t = now()
    if t < (e.gLockPingT or 0) then return end
    e.gLockPingT = t + 0.35
    if (tg.root.CFrame.Position - e.root.CFrame.Position).Magnitude > rd.track * 1.1 then return end
    e.gLockId, e.gLockT = tg.id, t
    G.gRadarPings = (G.gRadarPings or 0) + 1   -- 测试用
    if tg.driver and tg.driver.pl then G.R.Drive:FireClient(tg.driver.pl, { op = "rwrLock", by = e.id, full = true }) end
  end
end

return GroundRadar

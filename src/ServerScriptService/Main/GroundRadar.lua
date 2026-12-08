--!optimize 2
-- Roblox全面大战场（服务器）——地面防空车的雷达（用户 11-28 夜「然后 部分地面载具开雷达要会暴露自身位置」「然后地面载具也要有雷达探测能力和雷达图标哈」）
--   ① 开关（客户端 AaFcs.lua：0；12-02 起开机要预热，见 gRadar）：车模属性 RadarOn（没写 = 开着，出车默认开）——开着的时候在发射：敌方飞行员的告警器（WtFlight.lua）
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

  -- 开机 / 关机（12-02 用户「没有雷达开机关机这个机制」）：开机先自检、发射机预热 rd.boot 秒——这几秒 RadarOn = false（不发射、敌方告警器看不到、
  --   自己也看不到目标），车模属性 RadarBoot = 要预热几秒（客户端雷达屏从按下开机那一刻计时、画自检进度）；预热完写 RadarOn = true。
  --   关机马上停（预热到一半关掉也作废）。出车时 RadarOn 没写（= 开着）：客户端第一次坐进来先要一次开机，屏上走一遍自检
  --   （原来开关只改属性、弹一句很长的提示；提示不要了，雷达屏自己画状态）
  G.ACT.gRadar = function(P, on)
    local e, rd = myRadarVeh(P)
    if not e then return end
    on = on == true
    local m = e.model
    e.radarTok = (e.radarTok or 0) + 1
    local tok = e.radarTok
    if not on then
      e.radarOn = false
      m:SetAttribute("RadarOn", false)
      m:SetAttribute("RadarBoot", nil)
      return
    end
    if m:GetAttribute("RadarOn") == true then return end   -- 已经开着
    local boot = rd.boot or 3
    e.radarOn = false
    m:SetAttribute("RadarBoot", boot)   -- 先写「正在预热、要几秒」，再写关（客户端不会先看到一下「关」）；进度客户端自己计时
    m:SetAttribute("RadarOn", false)
    task.delay(boot, function()
      if e.radarTok ~= tok or not e.alive or not m.Parent then return end
      e.radarOn = true
      m:SetAttribute("RadarOn", true)
      m:SetAttribute("RadarBoot", nil)
    end)
  end

  -- 防空火控正跟踪着这一架（雷达或光电；客户端 AaFcs.lua 每 0.3 秒报一次）：指令 / 驾束制导的地空弹按它算「跟踪线还在不在」（Air.lua sarhStep）
  G.ACT.samTrack = function(P, tid)
    local e = P and P.vehicle
    if not e or not e.alive or e.air then return end
    if type(tid) ~= "string" then return end
    e.samTrkId, e.samTrkT = tid, workspace:GetServerTimeNow()
  end
  G.ACT.gRadarLock = function(P, tid)
    local e, rd = myRadarVeh(P)
    if not e or not GR.on(e.model) then return end
    local tg = (type(tid) == "string") and G.entById and G.entById[tid] or nil
    if not tg or not tg.alive or not tg.air or tg.team == e.team or not tg.root or not e.root then return end
    local t = now()
    if t < (e.gLockPingT or 0) then return end
    e.gLockPingT = t + 0.35
    -- 跟踪距离按目标这一刻的 RCS（12-08，Rcs.lua：跟踪雷达的波段；客户端 AaFcs 同一套，这里多放一成半——两边位置差一两帧、细纹在跳）
    local rk = G.rcsK and G.rcsK(tg, e.root.CFrame.Position, rd.tband) or 1
    if (tg.root.CFrame.Position - e.root.CFrame.Position).Magnitude > rd.track * rk * 1.15 then return end
    e.gLockId, e.gLockT = tg.id, t
    G.gRadarPings = (G.gRadarPings or 0) + 1   -- 测试用
    if tg.driver and tg.driver.pl then G.R.Drive:FireClient(tg.driver.pl, { op = "rwrLock", by = e.id, full = true }) end
  end
end

return GroundRadar

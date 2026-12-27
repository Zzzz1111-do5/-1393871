-- 出击页、大地图共用服务器的据点状态。突破为单向进度，统治和征服为带方向的控制值。
local ObjectiveView = {}

function ObjectiveView.point(G, S, p)
  local C = G.Theme.C
  local mine = S.team
  local control = S.mode == "assault" and (p.prog or 0) or (p.cap or 0)
  local amount = math.clamp(math.abs(control), 0, 1)
  local progressColor = G.Theme.side(control < 0 and "def" or "atk", mine)
  local status, color
  if p.locked then
    status, color = G.L("已占领", "Secured"), G.Theme.side(p.owner, mine)
  elseif p.act == false then
    status, color = G.L("未开放", "Locked"), C.MUTE
  elseif (p.atk or 0) > 0 and (p.def or 0) > 0 then
    status, color = G.L("争夺中", "Contested"), C.WARN
  elseif S.mode == "assault" then
    status, color = mine == "def" and G.L("防守", "Defend") or G.L("占领", "Capture"), C.TEXT
  elseif p.owner == "atk" or p.owner == "def" then
    status = p.owner == mine and G.L("我方", "Ours") or G.L("敌方", "Enemy")
    color = G.Theme.side(p.owner, mine)
  else
    status, color = G.L("中立", "Neutral"), C.NEUTRAL
  end
  local ref = ""
  if G.mapGridRef then
    for _, q in ipairs(G.Map.POINTS) do
      if q.id == p.id then ref = G.mapGridRef(q.x, q.z) break end
    end
  end
  return status, color, amount, progressColor, ref
end

return ObjectiveView

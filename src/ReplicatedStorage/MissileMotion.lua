-- Projectile motion for the Roblox game, in studs and seconds.
local Motion = {}
local DOWN = Vector3.new(0, -27.5, 0)
local FORWARD = Vector3.new(0, 0, -1)

Motion.stepSize = 1 / 60

function Motion.direction(velocity, fallback)
  if velocity.Magnitude > 1e-4 then return velocity.Unit end
  return fallback or FORWARD
end

-- Thrust is along the current travel direction. Divide by the drag term
-- so a slow frame cannot make resistance reverse the projectile.
function Motion.velocity(velocity, direction, thrust, drag, dt, limit, gravityScale)
  local nextVelocity = velocity + (direction * thrust + DOWN * (gravityScale or 1)) * dt
  local speed = nextVelocity.Magnitude
  local nextSpeed = speed / (1 + drag * speed * dt)
  if limit then nextSpeed = math.min(limit, nextSpeed) end
  if speed < 1e-4 then return nextVelocity end
  return nextVelocity * (nextSpeed / speed)
end

function Motion.eject(velocity, dt)
  return (velocity + DOWN * dt) / (1 + 0.04 * dt)
end

function Motion.displacement(previous, velocity, dt)
  return (previous + velocity) * (0.5 * dt)
end

return Motion

--!native
--!optimize 2
-- 远处沙丘与近景岩面共用。t = 0 时厚度沿三角形两侧均分，适合近乎竖直的岩壁。
local fromMatrix, abs = CFrame.fromMatrix, math.abs
-- EgoMoose 的拆法：最长边为底，对面的顶点往底边作垂线，拆成两个直角三角形，各用一块楔形的侧面（三角形那一面）；
--   楔形厚 t，往三角形下面长（上表面正好落在三角形上）
local function tri(a, b, c, t)
  local ab, ac, bc = b - a, c - a, c - b
  local abd, acd, bcd = ab:Dot(ab), ac:Dot(ac), bc:Dot(bc)
  if abd > acd and abd > bcd then
    c, a = a, c
  elseif acd > bcd and acd > abd then
    a, b = b, a
  end
  ab, ac, bc = b - a, c - a, c - b
  local right = ac:Cross(ab)
  local rl = right.Magnitude
  local bl = bc.Magnitude
  if rl < 1e-6 or bl < 1e-6 then return nil end
  right = right / rl
  local back = bc / bl
  local up = back:Cross(right)
  local height = abs(ab:Dot(up))
  local l1, l2 = abs(ab:Dot(back)), abs(ac:Dot(back))
  local nUp = (right.Y >= 0) and right or -right
  local off = nUp * (-0.5 * t)
  return fromMatrix((a + b) * 0.5 + off, right, up, back), height, l1, fromMatrix((a + c) * 0.5 + off, -right, up, -back), l2
end

return tri

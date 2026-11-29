-- Loadout coordinates shared by the 3D model, hangar and server.
local Mount = {}
local V = Vector3.new
local complete = setmetatable({}, { __mode = "k" })

function Mount.usable(info, f, key)
  if not (info and f) then return false end
  if complete[f] then return true end
  local n = f:GetAttribute("N")   -- 服务器记的块数（Imports.lua）
  if n and #f:GetChildren() < n then return false end
  local miss, missV, totV, total = {}, 0, 0, 0
  for name, p in pairs(info.parts) do
    local v = (p.s and p.s[1] * p.s[2] * p.s[3]) or 1
    totV += v
    total += 1
    if not f:FindFirstChild("A_" .. key .. "__" .. name) then
      table.insert(miss, name)
      missV += v
    end
  end
  if #miss > 0 then
    if not n then return false end   -- 不知道服务器那边有几块：可能还在复制，等等再看
    if #miss > total * 0.25 or missV > totV * 0.03 then return false end
  end
  complete[f] = true
  return true, miss
end

function Mount.imported(d, index, air)
  if not (index and index.m and air) then return nil end
  local keys = {}
  for _, id in ipairs({ d.id, d.like }) do
    if index.alias and index.alias[id] then table.insert(keys, index.alias[id]) end
    local old = index.old and index.old[id]
    if type(old) == "string" then
      table.insert(keys, old)
    elseif type(old) == "table" then
      for _, key in ipairs(old) do table.insert(keys, key) end
    end
  end
  for _, k in ipairs(keys) do
    local plain = string.sub(k, -1) == "~"
    local key = plain and string.sub(k, 1, -2) or k
    local info, folder = index.m[key], air:FindFirstChild(key)
    local usable, missing = Mount.usable(info, folder, key)
    if usable then
      return { key = key, info = info, folder = folder, plain = plain }, missing
    end
  end
end

function Mount.adjustments(d, info)
  return info and info.pyl and (info.pyl[d.id] or (d.like and info.pyl[d.like]))
end

function Mount.anchor(station, adjustment, modelY)
  if not adjustment then return station.pos end
  return V(adjustment[3], adjustment[1] + modelY, adjustment[2])
end

function Mount.attachment(d, station, anchor, adjusted, shape)
  if not adjusted then return anchor end
  local size = shape.d
  local height = (d.kind == "heli") and math.clamp(0.2 + size * 0.25, 0.25, 0.6) or math.clamp(0.35 + size * 0.55, 0.6, 1.3)
  if station.own then height = size * 0.5 + 0.08 end
  return anchor - V(0, height, 0)
end

-- Slot centers relative to the bottom of the mounting rail.
function Mount.offset(n, k, S, compact)
  local L, dd = S.L, S.d
  if n == 1 then return V(0, -dd / 2, 0) end
  if n == 2 then return V(((k == 1) and -1 or 1) * dd * 0.68, -dd / 2 - 0.15, 0) end
  if n == 3 then
    if k == 3 then return V(0, -dd * 1.45, 0) end
    return V(((k == 1) and -1 or 1) * dd * 0.62, -dd / 2 - 0.1, 0)
  end
  if n == 4 then
    local col, row = (k - 1) % 2, math.floor((k - 1) / 2)
    return V((col - 0.5) * dd * 1.3, -dd / 2 - row * dd * 1.15, 0)
  end
  if compact and (n == 6 or n == 8) then
    local columns = n / 2
    local col, row = (k - 1) % columns, math.floor((k - 1) / columns)
    return V((col - (columns - 1) / 2) * dd * 1.25, -dd / 2 - row * dd * 1.15, 0)
  end
  if n == 8 then   -- 旋转发射架：一圈 8 枚
    local a = (k - 1) / 8 * math.pi * 2
    return V(math.cos(a) * dd * 1.25, -dd * 1.4 + math.sin(a) * dd * 1.25, 0)
  end
  if n == 16 then   -- 前后两圈
    local ring = math.floor((k - 1) / 8)
    local a = ((k - 1) % 8) / 8 * math.pi * 2
    return V(math.cos(a) * dd * 1.25, -dd * 1.4 + math.sin(a) * dd * 1.25, (ring - 0.5) * L * 1.05)
  end
  -- 12 枚：弹舱里 3 排 × 2 列 × 2 层
  local i = k - 1
  local col, row, layer = i % 2, math.floor(i / 2) % 3, math.floor(i / 6)
  return V((col - 0.5) * dd * 1.6, -dd / 2 - layer * dd * 1.2, (row - 1) * L * 1.1)
end

return Mount

-- 飞机不撞没导入的山（模拟器）：python3 tools/mock/run.py tools/mock/airghost.lua
--   用户 11-29「然后现在飞机还是会撞空气坠毁」：雪山图谷外（COLL 外）的山只有客户端摆的山体模型，体素只铺了一层平地——
--   哪种山体模型没导入，客户端就不摆，原来服务器、客户端照样按山体高度图判撞地，飞机在空中凭空炸掉。现在（MapSnow.groundAir，AirDefs.ground 走它）：
--   ① 没导入：谷外那几座山不算（飞机判撞地的地面 = 平地），地图本身的高度（炮弹、AI 用的 Map.ground）照旧
--   ② 导入了六成以上的块：照旧撞山；只导入了一小半：不算
--   ③ 谷里（COLL 里，谷边山脚有体素壳）照旧按 Map.ground
local T = dofile(MOCK_DIR .. "/common.lua")
local R = T.R
T.scripts = dofile(MOCK_DIR .. "/load.lua")(R, SRC_DIR)
local check = T.check
local RS = R.services.ReplicatedStorage
local Map = R.require(RS:FindFirstChild("MapSnow"))
local AD = R.require(RS:FindFirstChild("AirDefs"))
local META = R.require(RS:FindFirstChild("SnowPeaksMeta"))
local C = Map.COLL
local PLAIN = Map.PLAIN
local function inColl(x, z) return x > C.x0 and x < C.x1 and z > C.z0 and z < C.z1 end
-- 谷外各种山上最高的一点
local best = {}
for x = -Map.PLAY, Map.PLAY, 128 do
  for z = -Map.PLAY, Map.PLAY, 128 do
    if not inColl(x, z) then
      local p = Map.peakH(x, z)
      if p and p > PLAIN + 200 then
        for _, I in ipairs(Map.PEAKS) do
          local dx, dz = x - I.x, z - I.z
          if dx * dx + dz * dz < I.r2 then
            local h = Map.peakH(x, z, I)
            if h and h > PLAIN + 200 and (not best[I.key] or h > best[I.key].h) then best[I.key] = { x = x, z = z, h = h } end
          end
        end
      end
    end
  end
end
local keys = {}
for k in pairs(best) do table.insert(keys, k) end
table.sort(keys)
check(#keys >= 2, "谷外作战区里有几种山体（" .. table.concat(keys, "、") .. "）")
print("① 都没导入")
R.run(3.5)
for _, k in ipairs(keys) do
  local b = best[k]
  local ga, g = Map.groundAir(b.x, b.z), Map.ground(b.x, b.z)
  check(ga < PLAIN + 1 and g > PLAIN + 200, string.format("%s 那座（%d, %d）：飞机判撞地 %.0f 格（平地），地图高度 %.0f 格", k, b.x, b.z, ga, g))
  check(math.abs(AD.ground(Map, b.x, b.z) - ga) < 0.01, "AirDefs.ground 走它")
end
print("② 导入了")
local imp = R.Instance.new("Folder")
imp.Name = "Imported"
imp.Parent = RS
local pk = R.Instance.new("Folder")
pk.Name = "Peaks"
pk.Parent = imp
local function addKey(k, frac)
  local f = R.Instance.new("Model")
  f.Name = k
  f.Parent = pk
  local chs = META[k].chunks
  for i = 1, math.floor(#chs * frac + 0.5) do
    local p = R.Instance.new("Part")
    p.Name = "P_" .. k .. "__" .. chs[i][1]
    p.Parent = f
  end
end
local k1, k2 = keys[1], keys[2]
addKey(k1, 1)
addKey(k2, 0.3)
R.run(3.5)
local b1, b2 = best[k1], best[k2]
check(math.abs(Map.groundAir(b1.x, b1.z) - Map.ground(b1.x, b1.z)) < 0.01, string.format("%s 全导入了：照旧撞山（%.0f 格）", k1, Map.groundAir(b1.x, b1.z)))
-- 那一点上可能还压着别的、导入了的山的山脚（照算）：只看这座自己的峰不算了
check(Map.groundAir(b2.x, b2.z) < b2.h - 100, string.format("%s 只导入了三成的块：它的峰（%.0f 格）不算（%.0f 格）", k2, b2.h, Map.groundAir(b2.x, b2.z)))
print("③ 谷里")
local nIn, same = 0, 0
for x = C.x0 + 200, C.x1 - 200, 700 do
  for z = C.z0 + 300, C.z1 - 300, 900 do
    nIn = nIn + 1
    if math.abs(Map.groundAir(x, z) - Map.ground(x, z)) < 0.01 then same = same + 1 end
  end
end
check(nIn > 50 and same == nIn, string.format("谷里 %d 个点都同 Map.ground（%d 个一样）", nIn, same))
check(#R.errors == 0, "没有报错：" .. table.concat(R.errors, " | "):sub(1, 600))
T.summary()

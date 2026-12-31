-- 雪山小地图的卫星图烘焙（模拟器里跑 MapPaint，跟游戏里 EditableImage 现画的是同一套算法）：
--   python3 tools/mock/run.py tools/snow/minimap_bake.lua row=<0..3> out=<目录> [n=4] [px=1024]
--   用户 11-29「Studio 可以运行小地图，但是进游戏小地图就会变成紫色黑色的色块」：上线的游戏里 EditableImage 要实名 + 游戏设置里开
--   「允许网格 / 图像 API」，客户端还有内存上限（Studio 都没有），画不出来就是紫黑的错误贴图——改成提前烘好、「导入 3D」时上传成普通贴图。
--   小地图那张正方形（MapUI：左上角 Map.UIBOX 的 x0、z0，边长 = UIBOX 长边）切成 n × n 块，每块 px × px；这一个进程烘第 row 行的 n 块，
--   每块写一个 <out>/sat_<行><列>.rgb（RGB 原始字节，一行一行从北往南），tools/snow/minimap.py 再拼成 models/snow/minimap.glb
local T = dofile(MOCK_DIR .. "/common.lua")
local R = T.R
local ROW = tonumber(TEST_ARGS:match("row=(%d+)") or "0")
local OUT = TEST_ARGS:match("out=(%S+)") or "/tmp"
local N = tonumber(TEST_ARGS:match("n=(%d+)") or "4")
local PX = tonumber(TEST_ARGS:match("px=(%d+)") or "1024")

T.scripts = dofile(MOCK_DIR .. "/load.lua")(R, SRC_DIR)
local RS = R.services.ReplicatedStorage
local Map = R.require(RS:FindFirstChild("Map"))
local Paint = R.require(RS:FindFirstChild("MapPaint"))
assert(Map.id == "snow" and Map.UIBOX, "要雪山（Map.id = " .. tostring(Map.id) .. "）")
local B = Map.UIBOX
local X0, Z0 = B.x0, B.z0
local SPAN = math.max(B.x1 - B.x0, B.z1 - B.z0)
local TS = SPAN / N
print(string.format("范围 x %.0f～%.0f、z %.0f～%.0f，%d × %d 块，每块 %.0f 格 %d 像素（每像素 %.2f 格）", X0, X0 + SPAN, Z0, Z0 + SPAN, N, N, TS, PX, TS / PX))

local CH = 8   -- 一次算几行
local buf = R.buffer.create(PX * CH * 4)
for col = 0, N - 1 do
  local t0 = os.clock()
  local path = string.format("%s/sat_%d%d.rgb", OUT, ROW, col)
  local f = assert(io.open(path, "wb"))
  local P = { x0 = X0 + col * TS, z0 = Z0 + ROW * TS, step = TS / PX, w = PX, h = PX, detail = true, exag = 1.8 }
  for r0 = 0, PX - 1, CH do
    local r1 = math.min(PX, r0 + CH)
    Paint.paint(Map, P, r0, r1, buf)
    local d = buf.d
    local parts = {}
    for k = 0, (r1 - r0) * PX - 1 do
      local o = k * 4
      parts[#parts + 1] = string.char(d[o] or 0, d[o + 1] or 0, d[o + 2] or 0)
    end
    f:write(table.concat(parts))
  end
  f:close()
  print(string.format("  第 %d 行第 %d 列：%.0f 秒 → %s", ROW, col, os.clock() - t0, path))
end

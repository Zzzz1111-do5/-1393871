# 赤桥雪谷 · Vermilion Pass

一张为 Roblox 坦克对战设计的原创山谷地图。三座桥和两处浅滩连接东西两岸。北侧是采石场和石拱桥，中部是钢桥与钟楼街区，南侧是风车和木材场。

**4 × 4 公里**　·　12,800 × 12,800 studs　·　3 个据点　·　4 个出生区

## 下载新版 Roblox 地图

[下载 VermilionPass_Download.html](VermilionPass_Download.html?raw=1) 到电脑，用浏览器打开后点 **下载地图**。如果浏览器显示网页源码，请用 GitHub 文件页右上角的 **Download raw file** 保存为 `.html`。

下载页从本公开仓库读取 12 个分卷，逐个校验，在本地生成 **`VermilionPass_Ready.rbxl`**（82,366,352 字节）。在 Roblox Studio 中用“文件 → 打开”打开这个文件。地图已包含地形、建筑、植被和碰撞，无需导入 GLB 或粘贴命令。

点击“播放”后，内置客户端脚本会尝试从工程中加载建筑、植被、岩石、地表和远山的高精度模型。若设备内存或网格功能受限，会保留原生场景。已完成离线文件校验和脚本模拟，尚未在 Studio 实机测试。地图不含坦克和计分逻辑。

### 六处场景预览

以下图片用新版工程内的模型与贴图在 Blender 中离线渲染。实际光照、水面及可见细节取决于 Studio 和设备设置。点击图片可查看原图。

[![赤桥与钟楼](Previews/VP_Start.png)](Previews/VP_Start.png)

| 桥面视角 | 河谷鸟瞰 |
| --- | --- |
| [![驶入赤桥](Previews/VP_Arch.png)](Previews/VP_Arch.png) | [![中心河谷](Previews/VP_Hills.png)](Previews/VP_Hills.png) |
| **西岸钟楼** | **北部工业区** |
| [![钟楼街区](Previews/VP_Tower.png)](Previews/VP_Tower.png) | [![石拱桥和工业区](Previews/VP_Depot.png)](Previews/VP_Depot.png) |

[![南部风车农场](Previews/VP_Mill.png)](Previews/VP_Mill.png)

<a name="download"></a>

### 其他下载方式

- **Python 3.9 或更新版本**　下载 [get_map.py](get_map.py?raw=1)，在文件所在目录运行 `python get_map.py ready`。输出为 `Recovered/VermilionPass_Ready.rbxl`。已有全部分卷时可加 `--offline`。
- **7-Zip**　在 [Roblox 目录](Roblox/) 下载 `VermilionPass_Ready.rbxl.zip.001` 到 `.012` 的全部 12 个文件，放到同一个目录，用 7-Zip 打开第一卷并解压。
- 完整工程的 SHA-256 为 `b2a0c663f197f401d7467c0a136914f01d724fccccedc369e108c2e024841c83`。

## 地图布局

![赤桥雪谷战术图。上方为北，每格 500 米。](VermilionPass_Map.jpg)

## 原版场景、模型和 Blender 源文件

下载 [get_map.py](get_map.py?raw=1) 并保存为同名文件。打开所在目录的终端，使用 Python 3.9 或更新版本运行下表中的一条命令。Windows 也可以把 `python` 换成 `py`。

| 用途 | 命令 | 输出到 Recovered 目录 |
| --- | --- | --- |
| 用 Roblox Studio 打开完整地图 | `python get_map.py place` | `VermilionPass.rbxlx` |
| 把地图作为模型插入其他项目 | `python get_map.py model` | `VermilionPass.rbxmx` |
| 在 Blender 编辑美术场景或查看碰撞布局 | `python get_map.py blender` | `VermilionPass_Studio.blend` |
| 还原新版与上述三个文件 | `python get_map.py all` | 四份文件 |

脚本只使用 Python 标准库。它会优先读取同目录下的分卷，从本公开仓库下载缺少的分卷，核对 SHA-256 后再写入文件。已有的同名文件会保留。完整检出仓库后可用 `python get_map.py all --offline` 离线还原。

### 手动解压

没有 Python 时，把同一行的全部分卷下载到同一目录，保留原文件名，用 7-Zip 打开第一卷 `.001` 并解压。各行是独立的压缩包。

| 文件 | 按序下载全部分卷 |
| --- | --- |
| Roblox 场景 | [001](Roblox/VermilionPass.rbxlx.zip.001?raw=1) · [002](Roblox/VermilionPass.rbxlx.zip.002?raw=1) · [003](Roblox/VermilionPass.rbxlx.zip.003?raw=1) · [004](Roblox/VermilionPass.rbxlx.zip.004?raw=1) |
| Roblox 模型 | [001](Roblox/VermilionPass.rbxmx.zip.001?raw=1) · [002](Roblox/VermilionPass.rbxmx.zip.002?raw=1) |
| Blender 源文件 | [Blender 目录中的 001 至 023](Blender/) |

## 在 Roblox Studio 中使用原版场景和模型

**单独查看地图**　直接打开还原出的 `VermilionPass.rbxlx`。场景内已有 Terrain、建筑、桥梁和环境光照，无需运行安装命令。

**加入现有项目**　先保存项目副本。在编辑模式下将 `VermilionPass.rbxmx` 插入 Workspace，确认模型名为 `VermilionPass`。模型导入后需要生成地形。请留出空白区域，检查底板、建筑和开局生成地形的脚本是否会与地图重叠。

在命令栏执行

```lua
require(workspace.VermilionPass.Install)()
```

默认中心在世界原点。如果目标区域已有 Terrain，安装器会停止写入。可将地图中心移到空白区域，三个坐标均应是 4 的整数倍。例如向东平移 14,400 studs，可改用下方命令。

```lua
require(workspace.VermilionPass.Install)(Vector3.new(14400, 0, 0))
```

等 Output 显示 100% 和安装完成信息后保存。确认安装成功后可以删除模型下的 Install 模块及其中的分卷数据。保留 Origin 和 Check 便于复查。

**检查地面与桥梁**　原版 .rbxlx 和 .rbxmx 支持在 Studio 编辑模式的命令栏中运行以下检查，结果显示在 Output。新版 .rbxl 无需运行这条命令。

```lua
require(workspace.VermilionPass.Check)()
```

地图提供静态环境、四个中立出生点与 A、B、C 区域标记。载具、分队、计分和占领规则由游戏实现。本目录独立于仓库根目录中的海岛项目，未改变其开局地图或游戏逻辑。

## Blender 源文件

使用 Blender 4.3.2 制作。右上角场景列表可切换 `01 | Alpine art` 和 `02 | Roblox layout`。第二个场景按照 Roblox 零件的位置、尺寸和颜色生成，关闭 RB 02 集合可隐藏无碰撞装饰件。Blender 的 +Y 朝北，世界坐标换算为 Roblox 的 (3.2x, 3.2z, -3.2y)。编辑后的内容不会自动同步到 Studio。

![赤桥雪谷美术场景的 Blender 渲染](VermilionPass_Blender.png)

上图由 Blender 渲染。原版 Roblox 场景采用简化植被、原生零件和 Terrain，实际光照与材质请在 Studio 中查看。

已离线验证地形编码、零件位置、分卷还原和安装脚本的模拟执行。尚未在 Roblox Studio 中实测驾驶、帧率与多人运行。分卷和预览图的校验值见 [SHA256SUMS](SHA256SUMS)。

# 全面大战场 · 飞机动画与尾焰

基于 `Zzzz1111-do5/-1393871` 的 `d949d751`。本版更新 44 个机型的客户端画面。飞行参数、服务器判定、武器和网络消息保持原样。

## 在 Studio 里看效果

| 想做什么 | 打开哪个文件 | 操作 |
|---|---|---|
| 快速看全部机型 | [FlightReview.rbxlx](FlightReview.rbxlx?raw=1) | 用 Roblox Studio 打开，编辑视图预放歼-20 的加力画面。按 F5 或「开始游戏」进入动态试飞。 |
| 直接玩完整游戏 | [RobloxTotalBattlefield.zip](RobloxTotalBattlefield.zip?raw=1) | 解压，打开里面的 RobloxTotalBattlefield.rbxlx，按 F5。构建标识为 FleetMotion-44。 |
| 保留自己在 Studio 导入的外观和地图 | [AircraftUpdate.rbxmx](AircraftUpdate.rbxmx?raw=1) | 在自己的工程副本里只替换下方五个模块。 |

试飞场景用游戏的 AirModels、Afterburner、AirMotion 和 AirFx 绘制，使用编排的航线和操纵输入。按左右方向键换机，P 切换动力，V 换镜头，L 换光照，G 收放起落架，H 隐藏或显示控制栏。等循环演示进入满推，可看到升转、加力、转弯、收油。斜后方看焰芯和亮节，喷口镜头看余红，俯视看翼尖与后掠。旋翼下洗需在完整游戏中贴近地面或水面观察。

## 将补丁装入已有工程

1. 停止 Play，先把地点另存一份。把 AircraftUpdate.rbxmx 插入临时文件夹，展开其中的 AircraftUpdate。
2. 找到 `StarterPlayer → StarterPlayerScripts → Client`。把其中原有的 Afterburner、AirModels、AirFx 和 Fly 移到工程外的备份中。若已有自改版本，先比较源码再合并。
3. 把补丁内的 AirMotion、Afterburner、AirModels、AirFx、Fly 五个 ModuleScript 一起放到 Client 下面。每个名字只保留一份，五个模块彼此平级。不要把整个 AircraftUpdate 文件夹放在 Client 下。
4. 让 Imported 和 UnitModels 文件夹留在原处。启动 Play，在飞机外部镜头检查喷口方向和舵面。若要撤回，用之前另存的副本还原。

## 观察重点

- **19 款加力喷气机**。机型分别调节色温、射流长度、波节间距和舵面响应。实际加力接通后才出现亮节，外焰受侧滑与迎角影响，焰芯沿喷口轴线。近景有局部反光，切远景降低开销。断油和损坏时停止喷流。
- **5 款无加力喷气机**。按出口尺寸、转速与距离显示很淡的排气。飞翼的扁平出口隐藏亮芯。A-10C 进气风扇在零件版中有升降速惯性。
- **2 款推进桨无人机**。慢车仍能分辨桨叶，转速升高后逐步淡入桨盘。沿用导入模型的桨轴位置。
- **18 款直升机**。连续桨盘模糊，零件桨叶随转速和总距改变锥角。CH-47 两组下洗分别跟随前后桨毂，卡-52 两副桨反向旋转。近海水雾与地表扬尘的运动和寿命不同。
- **机体动画**。滑行前轮转向，舱盖、襟翼、减速板、尾钩、折翼和可动舱门分段过渡。F-14 零件版的变后掠翼带动翼灯和翼尖尾迹。F-22 二元喷口上下唇、亮芯和尾焰随动。苏-35、苏-57 与 T-50 在零件版上也能看到喷口偏转。
- **机动水汽**。翼尖白线随法向过载变浓，断翼侧停止发射。音障附近的水汽从环形截面向后扩张。重新进入视野时不会给已经超音速的飞机重放音爆。

## 适用范围和验证

完整游戏和独立试飞默认使用工程自带的零件模型。自己另行导入的详细机模仍保存在自己的 Studio 地点。动画依赖网格是否拆分，例如当前 F-14 导入模型的机翼与机身合为一体，只能在零件版上做独立后掠。所有调校值均用于视觉表现，未按真实发动机逐一测量。

项目模拟器检查了 44 个零件版和 43 个有独立或借用模型的导入路径。导入测试以 ImportedAir 中的分组、轴心和尺寸生成占位网格，无法验证真实贴图、网格遮挡、渲染亮度和设备帧率。七组专项测试共 359 项通过。Studio 画面仍需实机确认。

编辑视图用的静态首帧保存在 `tools/air/OpeningShot.rbxlx`，含歼-20 零件模型和 68 条光带。开始试飞时，客户端移除这组静态物件并用项目里的模块生成动画。

仓库根目录执行以下命令可重建文件并复测。需要 Python 3 和 Lua 5.4 动态库。

```sh
python3 tools/air/build.py
python3 tools/mock/run.py tools/mock/airfleet.lua
python3 tools/mock/run.py tools/mock/airrotors.lua
python3 tools/mock/run.py tools/mock/airpreview.lua
python3 tools/mock/run.py tools/mock/abdia.lua
python3 tools/mock/run.py tools/mock/afterburner.lua
python3 tools/mock/run.py tools/mock/airnoz.lua
python3 tools/mock/run.py tools/mock/jeteng.lua
```

全库还有可在原始提交复现的检查问题。MapSnow 和 World 的全局变量检查报六处错误，旧版 heli、uav 测试在步兵出生前置步骤停止。本次没有改动地图或出生系统。

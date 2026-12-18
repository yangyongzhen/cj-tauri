# 双轴划片机 3D 模拟（examples/dicing-simulator）

一个用 **cj-tauri** 写的工业设备 3D 模拟器：把一台**双主轴划片机**建进 three.js，
六个轴各自可点动，**实时看运动与干涉**——机械实物还没造出来时，先把「各轴怎么动、
工件怎么走、会不会撞」这件事跑通、看明白。后端是**仓颉**（静态编译），前端是**系统
WebView**（HTML/CSS/JS），3D 场景由 **three.js**（r160 UMD）画出来。

> 面向的痛点：新机器设备还没出来，几个轴各自怎么移动、有没有遮挡或干涉、工件怎么移动，
> 光看图纸不直观。这个示例给你一台**能动的参数化模型** + 一套**控制各轴运动的接口**。

## 目录

- [1. 轴系：六个轴各管什么](#1-轴系六个轴各管什么)
- [2. 5 分钟跑起来](#2-5-分钟跑起来)
- [3. 控制面板：怎么动轴](#3-控制面板怎么动轴)
- [4. 干涉检测：实时高亮怎么来的](#4-干涉检测实时高亮怎么来的)
- [5. 命令 ↔ 页面：控制各轴运动的接口](#5-命令--页面控制各轴运动的接口)
- [6. 实机验收](#6-实机验收)
- [7. 文件](#7-文件)

## 1. 轴系：六个轴各管什么

「双轴」指**左右两个面对式独立切割头**（面向切割区**右侧是 Y1、左侧是 Y2**），各带自己的 Y 定位与 Z 切深；
X 是共享的工作盘进给，T 是装在工作盘上的晶圆旋转分度台。

**面向切割区**（操作者在上料区正对舱内看）：
- 右侧是 **Y1**（右主轴），左侧是 **Y2**（左主轴），两轴各自从外侧 `0` 向中央增大；
- **X 增大方向**就是工作盘由前端进料区滑入远端切割龙门的方向（画面里由近向远）。

| 轴 | 管什么 | 方向（画面里） | 范围 | 回零位 |
|---|---|---|---|---|
| **X** | 工作盘进给（T 吸盘与晶圆随盘移动） | 进料区 `0` → 远端切割龙门 `≈600` → `700`（向里） | 0…700 mm | 0（进料区） |
| **Y1** | 右侧主轴定位 | 面向切割区最右为 0，向中央增大 | 0…560 mm | 0（最右停放） |
| **Z1** | 右侧主轴切深 | 上下（向下为正） | 0…30 mm | 0（退刀高位） |
| **Y2** | 左侧主轴定位 | 面向切割区最左为 0，向中央增大 | 0…560 mm | 0（最左停放） |
| **Z2** | 左侧主轴切深 | 上下（向下为正） | 0…30 mm | 0（退刀高位） |
| **T** | 吸盘回转台（晶圆绕竖直轴转，随 X 工作盘移动） | 绕竖直轴 | 0…360° | 0 |

> 回零位：X=0 停在前端进料区，两个切割头分别停在左右外侧（Y1=0 / Y2=0），Z=0 为退刀高位。
> 工作盘前进到 X≈600、工件到达远端切割龙门后，Z 增大到约 **22 mm** 刀刃才接触晶圆顶面并切入，
> 触发 `blade ↔ wafer` 干涉告警（这是模拟切割的预期干涉；Z=0 刀刃在晶圆顶面上方 22 mm）；回零位姿必须无干涉。

工件（晶圆）默认 **12 英寸（Φ300，半径 150 mm）**、厚 2 mm；真空吸盘半径 170 mm（`chuckHalfX/Z`），
鞍座 400×360 mm，进料口 460 mm，可在面板上装卸与调参（半径 / 厚度 / X 偏置，可放回 6 英寸等小片）。

## 2. 5 分钟跑起来

**Linux**（本机验证用的就是这条）：

```bash
cd examples/dicing-simulator
./run.sh              # 正常游玩：开窗、点动各轴、看干涉
./run.sh selfcheck   # 无人值守自检：页面把各轴点动一轮、回投每条断言到 stderr 后退出
```

**Windows**：`run.bat`（与 typing-poem 同一套启动器约定；需先 `native\build_win.bat`）。

启动器负责把工作目录切到本示例目录——`capabilities/` 与 `ui/index.html` 都按项目根
相对路径读。SDK / stdx 路径可用 `CANGJIE_HOME` / `CANGJIE_STDX` 覆盖。

## 3. 控制面板：怎么动轴

界面分两块：左侧是**划片机 3D 数字孪生视图**（浅灰封闭机柜、深色观察窗、黄色安全色、
进料区、X 导轨、远端龙门与面对式双主轴、T 真空吸盘与带方向标记的晶圆、3D 操作台）；
右侧是**独立 HMI 轴控面板**，按「进给与回转 / 左侧主轴 / 右侧主轴」分组，每个轴一张卡：

- **− / + 点动按钮**：按该轴步长步进（X/Y 步长 10 mm，Z 步长 5 mm，T 步长 5°），连点连续走；
- **滑块**：拖动即时预览，停手/松开发送绝对运动命令（短延迟 + 逐轴串行队列，避免抢占）；
- 每轴右上角实时显示**当前位置**与单位，下方标出软限位与步长。

视图交互：鼠标拖拽旋转、滚轮缩放、双击复位；视图右上角可切 **斜视 / 正视 / 俯视 / 侧视**，
并可开关 **3D 轴标**（X FEED / T ROTARY / Y1·Z1 RIGHT / Y2·Z2 LEFT）。

面板底部动作：**⌂ 全轴回零** / **⚠ 干涉检测**（权威判定 + 结果提示）/ **✕ 退出**。
顶部徽标实时显示「系统就绪 · 无干涉」或「干涉报警 · 冲突部件对」；干涉时同时触发
**部件整体变红 + 红色线框包围盒 + 视口红色警示边 + 顶部报警/信号灯塔变色**。

## 4. 干涉检测：实时高亮怎么来的

运动部件（两个刀片、两个滑座、工件）各算一个**世界空间 AABB（轴对齐包围盒）**，
两两求交——相交即判干涉，冲突部件**立刻变红**并画出半透明红框，顶部徽标同步报警。

- **实时高亮在页面侧算**（逐帧、不等命令往返），图的是「拖滑块时即时看到撞没撞」；
- **权威判定在仓颉侧**（`machine:checkCollision` 命令），编程接口与脚本取数以它为准。
  两边用**同一份几何常量**（`machine:config` 下发），不会漂移。

> 这是 **AABB 近似**，不是精确扫掠体——够「实时看干涉」用，性能也好。要升级到
> 「整段路径的扫掠包络 / 精确网格」检测，扩 `src/machine.cj` 的 `collisionBoxes()`
> 即可，命令面不变（留作后续接口）。
>
> 注意一个**预期内**的「干涉」：Z 切深增大到约 **22 mm**（默认 2 mm 厚晶圆）时刀刃接触并切进工件
> （`blade ↔ wafer`）——这是「切割」该发生的，不是 bug；Z=0 是退刀安全高位（间隙 22 mm）。
> 回零位姿（各轴在 home）才是必须无干涉的安全基准。

## 5. 命令 ↔ 页面：控制各轴运动的接口

轴位置与干涉判定都在**仓颉侧**（`DicingMachine` 唯一真相源），页面只经 `invoke` 调：

| 命令 | 入参 | 回投 | 用途 |
|---|---|---|---|
| `machine:config` | — | `{ geometry, state, selfCheck }` | 页面启动一次性拉全（建场景 + 控制面板） |
| `machine:getState` | — | `{ axes, workpiece, collisions }` | 拉一次当前全状态 |
| `axis:move` | `{ axis, target }` | `{ name, position, blocked, collisions }` | **绝对运动**（限位校验在仓颉侧，`blocked` 告知是否被拦） |
| `axis:jog` | `{ axis, delta }` | `{ name, position, blocked, collisions }` | **点动**（在当前位置上加 delta） |
| `machine:home` | — | `{ state, collisions }` | 全轴回零 |
| `machine:setWorkpiece` | `{ radius?, thickness?, loaded?, xOffset? }` | `{ workpiece, collisions }` | 装卸 / 调整工件 |
| `machine:checkCollision` | — | `{ collisions, boxes }` | **编程式干涉判定**（脚本 / 后续接硬件调用） |
| `report` | `{ line }` | `true` | 页面把验证结果回投 stderr（端到端取证） |
| `dicing:quit` | — | `true` | 退出 |

> 这套命令面就是你要的「**控制各个轴运动的接口**」：将来要接真实硬件 / MCU / 脚本，
> 把 `axis:move` / `axis:jog` 转发给下位机即可，限位与干涉校验仍由仓颉侧兜底。
> 命令都跑在框架的 worker 线程上（异步分发，AGENTS §2），慢命令不冻窗口。

## 6. 实机验收

`./run.sh selfcheck` 会驱动页面把六轴各点动一轮、调一次干涉检测、再回零，每条断言
经 `report` 回投 stderr。判据（桥 stderr 日志）：

```
[dicing] main start
[dicing] three.js 已注册为预执行脚本（… 字节，r160 UMD）
[dicing] machine:config -> 六轴 + 工件（window=main）
[dicing] axis:jog X +50 … -> 50 …（限位拦截=false …）      ← 六轴各一行
[dicing] machine:checkCollision -> N 对冲突 …
[dicing] machine:home 全轴回零 …
[frontend] PASS selfcheck: home clean                     ← 回零后无干涉（关键判据）
```

**回零后必须 `PASS selfcheck: home clean`**——这是几何默认值正确的判据（两个头错开、
刀片不碰滑座、刀尖在工件顶面之上）。点动过程中出现的 `blade ↔ wafer` 是切割预期，不算 FAIL。

## 7. 文件

```
examples/dicing-simulator/
├── cjpm.toml              # 包定义（链接选项与仓内其他示例同口径）
├── run.sh / run.bat     # Linux / Windows 启动器
├── capabilities/default.json   # 能力清单（声明全部命令）
├── src/
│   ├── main.cj            # 装配：注册命令 + three.js 经 addInitScript() 注入
│   ├── machine.cj        # 运动学模型：轴限位 / 几何常量 / 工件 / AABB 干涉判定（唯一真相源）
│   ├── commands.cj        # 命令层：machine:* / axis:* / report / quit
│   ├── packed_assets.cj  # 单文件打包存根（仓库内为空串，打包器覆盖）
│   └── packed_resources.cj   # base64 解码与「内嵌优先、否则读盘」
└── ui/
    ├── index.html        # 前端：three.js 场景 + 轴控制面板 + 实时干涉高亮（零 Node、无构建）
    └── vendor/three.min.js   # three.js r160 UMD（许可证见 three.LICENSE.txt，MIT）
```

three.js 经 `addInitScript()` 在 document-start 注入（页面是 `NavigateToString` 内联
来源、无真实 origin，相对 `<script src>` 与 ES module 都不成立——理由与 typing-poem 同，
见 `src/main.cj` 注释）。选 r160 因为它是最后一个带 UMD 构建的版本。

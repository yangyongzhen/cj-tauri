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

「双轴」指**两个独立切割头**，各带自己的 Y 定位与 Z 切深；X 是共享的工作台进给，
T 是工件旋转分度台。坐标系与画面直觉一致：

| 轴 | 管什么 | 方向（画面里） | 范围 | 回零位 |
|---|---|---|---|---|
| **X** | 工作台进给（工件随台移动） | 左右 | ±150 mm | 0 |
| **Y1** | 1 号切割头定位 | 前后 | ±150 mm | **-60**（与 2 号错开停放） |
| **Z1** | 1 号切割头切深 | 上下（向下为正） | 0…30 mm | 0（安全高位） |
| **Y2** | 2 号切割头定位 | 前后 | ±150 mm | **+60** |
| **Z2** | 2 号切割头切深 | 上下（向下为正） | 0…30 mm | 0 |
| **T** | 工件旋转分度台（晶圆绕竖直轴转） | 绕竖直轴 | 0…360° | 0 |

> 回零位特意把两个头**错开**（Y1=-60 / Y2=+60）：真实双头机不会让两个切割头停在同一
> 位置。这样「全轴回零」是一个**无干涉**的安全位姿——干涉检测以此为基准。

工件（晶圆）默认半径 75 mm、厚 2 mm，可在面板上装卸与调参（半径 / 厚度 / X 偏置）。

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

右侧面板**每个轴一组**，三种动法：

- **◀ / ▶ 点动按钮**：按该轴步长步进（X/Y 步长 10 mm，Z/T 步长 5°），连点连续走；
- **滑块**：拖到任意目标位（松手即下发绝对运动命令）；
- 每轴右上角实时显示**当前位置**，下方标出软限位与步长。

底部工具栏：**⌂ 全轴回零** / **⚠ 干涉检测**（弹一次权威判定报告）/ **✕ 退出**。
顶部徽标实时显示「✓ 无干涉」或「⚠ 干涉：部件名」。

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
> 注意一个**预期内**的「干涉」：Z 切深增大时刀片切进工件（`blade ↔ wafer`）——这是
> 「切割」该发生的，不是 bug。回零位姿（各轴在 home）才是必须无干涉的安全基准。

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

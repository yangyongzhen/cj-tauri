<div align="center">

# cj-tauri · 仓颉版 Tauri

**简体中文** · [**English**](./README.md)

**用仓颉语言实现的桌面应用混合开发框架 —— 仓颉静态编译后端 + 系统 WebView 前端。**
页面用 Web 写，逻辑用仓颉写：一条 IPC 桥连接两侧，命令 / 事件 / 路径 / 出网四道白名单闸门收口，
外加 14 个官方插件与几十个可运行示例。

<p>
  <a href="https://atomgit.com/qq8864/cj-tauri"><img alt="AtomGit Stars" src="https://atomgit.com/qq8864/cj-tauri/star/badge.svg" height="24"></a>
  <a href="https://yangyongzhen.github.io/cj-tauri/"><img alt="官网" src="https://img.shields.io/badge/%E5%9C%A8%E7%BA%BF%E5%AE%98%E7%BD%91-%E5%AE%9E%E6%9C%BA%E6%88%AA%E5%9B%BE-blue" height="24"></a>
  <img alt="QQ 群" src="https://img.shields.io/badge/QQ%E7%BE%A4-92381027-eb1923" height="24">
</p>

[![Platform](https://img.shields.io/badge/%E5%B9%B3%E5%8F%B0-Windows%20%7C%20Linux%20%7C%20%E9%B8%BF%E8%92%99%20PC-blue)](#示例)
[![Cangjie](https://img.shields.io/badge/%E4%BB%93%E9%A2%89-SDK%201.2.1%2B-ff69b4)](https://cangjie-lang.cn)
[![License](https://img.shields.io/badge/%E8%AE%B8%E5%8F%AF%E8%AF%81-MIT-green)](./LICENSE)

[环境准备](#环境准备) · [快速开始](#快速开始) · [案例展示](#案例展示) ·
[为什么是 cj-tauri](#为什么是-cj-tauri) · [示例](#示例) · [文档](#文档)

</div>

## 环境准备

首次使用先读 **[使用文档 §2 环境准备](docs/使用文档.md#2-环境准备)**：下载链接、安装布局、平台依赖、验证命令和症状对照表都在这一章。

- 仓颉 SDK 要求 **1.2.1 及以上**，并与 stdx **1.2.1.1** 配套（混配会编译通过、启动即崩；1.2.0 打包的 exe 到其他系统会崩溃）。
- Windows：mingw-w64 gcc + WebView2 Runtime（Win11 自带）；Linux：`gcc`、`pkg-config`、`libwebkit2gtk-4.1-dev`、`libgtk-3-dev`；鸿蒙 PC：DevEco Studio 6.1（仓颉插件 + 签名）与 `hdc`，并按使用文档导出 `CANGJIE_STDX_OHOS`。
- Node.js >= 18（运行 `npx cj-tauri`）。

装完先跑自检（缺项会给出可复制修复命令和使用文档链接）：

```bash
npx cj-tauri doctor --fix
```

## 快速开始

真正上手只有两条（下面「案例展示」里的单文件 exe 是示例产物，不是上手方式）。

### 1. npx / npm：创建并运行你的应用（推荐）

```bash
npx cj-tauri create myapp
cd myapp && npx cj-tauri dev
```

`npx cj-tauri` 无需全局安装（也可选 `npm i -g cj-tauri`）。模板：默认 `app`（内联 HTML）、`--template vue|react`（Vite）、`--template ohos`（鸿蒙 PC 统一工程）。命令：`create / sync / dev / build / run / check / info / doctor`。

鸿蒙 PC 与桌面共用同一份业务代码：`sync ohos` 派生 `targets/ohos`，构建入口是其中自带的 `build-hap.sh`（不在工程根）：

```bash
npx cj-tauri create myohos --template ohos --bundle com.example.myohos --label "我的应用"
cd myohos && npx cj-tauri sync ohos
export CANGJIE_STDX_OHOS=<鸿蒙版 stdx>/linux_ohos_aarch64_cjnative/dynamic/stdx
cd targets/ohos && npx cj-tauri run
```

### 2. 源码构建（参与框架开发 / 贡献）

```bash
git clone https://atomgit.com/qq8864/cj-tauri.git && cd cj-tauri
native/build_win.bat               # Linux：native/build_linux.sh
cli\cj-tauri.bat create myapp      # Linux / Git Bash：cli/cj-tauri.sh
cd myapp && ..\cli\cj-tauri.bat dev
```

源码仓的 `cjpm.toml` 通过 `${CANGJIE_STDX}` 引用 stdx —— 构建前把它指向与链接形态匹配的 stdx 库目录（`static/stdx` 或 `dynamic/stdx`，见[环境准备](docs/使用文档.md#2-环境准备)）。

![cj-tauri hello 示例运行效果](docs/images/cj_tauri.png)

*hello 示例：深色卡片 UI，点击触发 invoke，底部实时显示仓颉后端推送的事件。*

## 案例展示

下面十份随版本分发的单文件 Windows exe 是**案例展示/示例产物**，不是上手方式；要写自己的应用请看上面的快速开始。体积与依赖均为实测（4.7–32.8 MB，不捆绑第三方运行时，双击即用），复核见 [docs/分发形态实测.md](docs/分发形态实测.md)（`bash scripts/dist-report.sh`）。

**已上架华为应用市场**：基于 cj-tauri 开发的应用——**形近字辨析**、**识字乐园**、**小学生英语打字练习**、**小学生古诗词打字练习**等——已成功上架华为应用市场。

| 示例 | 说明 |
|---|---|
| [ai-chat.exe](examples/ai-chat/dist-single/ai-chat.exe)（25.3 MB） | AI 对话客户端：多服务商流式 Markdown + 本机 Agent 模式；主窗内嵌九家模型网页版 |
| [cj-link.exe](examples/cj-link/dist-single/cj-link.exe)（5.6 MB） | 串口 + TCP/UDP 二合一调试助手 |
| [modbus-poll.exe](examples/modbus-poll/dist-single/modbus-poll.exe)（5.7 MB） | Modbus TCP/RTU 调试工具 |
| [serial-waveform.exe](examples/serial-waveform/dist-single/serial-waveform.exe)（4.7 MB） | 串口实时波形示波器 |
| [markdown-notes.exe](examples/markdown-notes/dist-single/markdown-notes.exe)（5.0 MB） | Markdown 笔记：文件树 / 编辑 / 实时预览 |
| [leetcode-gui.exe](examples/leetcode-gui/dist-single/leetcode-gui.exe)（9.9 MB） | 桌面算法练习；判题器就是 `cjc` 本身 |
| [music.exe](examples/music/dist-single/music.exe)（9.7 MB） | 音乐播放器：榜单 / 歌单 / 收藏 + 同步歌词 |
| [movie.exe](examples/movie/dist-single/movie.exe)（9.6 MB） | 观影应用（数据来自第三方公开接口，仅供学习研究） |
| [typing-poem.exe](examples/typing-poem/dist-single/typing-poem.exe)（5.7 MB） | 古诗词打字练习（three.js 3D 卡面） |
| [cjnote.exe](examples/cjnote/dist-single/cjnote.exe)（32.8 MB） | AI 原生 Markdown 笔记，内嵌 `cjh` AI 后端 |

## 为什么是 cj-tauri

**仓颉原生、鸿蒙优先**：后端核心（窗口管理、系统调用、IPC、命令分发）全部用仓颉实现并静态编译——不经过 Rust，也不需要 NAPI 桥接层；鸿蒙 PC 的 ArkWeb 宿主同样写在仓颉侧（详见 [与 Tauri 的差异](docs/与Tauri的差异.md)）。

- **三端宿主实机跑通**：Windows（WebView2）、Linux（WebKitGTK）、鸿蒙 PC（ArkWeb，2in1）共用 IPC、能力模型与异步命令分发；平台差异只在 `@When` 与 `native/platforms/*`。
- **能力安全模型**：命令 / 事件默认拒绝、命名权限集、路径 scope（先 deny 后 allow，折叠 `..` 并解析软链接）、宿主出网白名单，运行期白名单只收具体值。
- **14 个官方插件**：`fs`、`dialog`、`shell`、`serial`、`store`、`clipboard`、`notification`、`menu`、`mqtt`、`redis`、`log`、`http`、`ws`、`sqlite`。
- **实用 CLI 与打包**：清单驱动统一工程、`sync`/`check` 骨架漂移检测、预编译 CLI、`--manifest` 单文件打包、GCC-LTO 静态库转换与 PE `.pdata` 后处理。
- **全链路可验证**：桥 stderr 即时取证、页面自检经桥回投、静态门禁与真机 E2E。

## 安全模型：可被外部审视的证据

每条断言都对应 `src/tests/` 里的真实用例 —— `bash scripts/test.sh` 可复跑（**357 条全绿**）；完整设计见 [安全模型](docs/安全模型.md)。

| 威胁 | 防线 | 断言 |
|---|---|---|
| 未授权 / 未注册命令 | 能力清单默认拒绝；实现 + 注册 + 放行三处齐全 | `testHubRejectsCommandNotAllowed`、`testHubRejectsUnregisteredCommand` |
| 未声明事件 / 空挂权限集 | 同一份白名单；集声明 ≠ 放行 | `testEmitRequiresDeclaredEvent`、`testPermissionSetWithoutProviderIsInert` |
| 路径穿越 / 越界读写 | `scope.cj`：先 deny 后 allow，词法折叠 + 规范化 | `scope_test.cj` |
| 页面可控出网（SSRF） | http/ws 主机白名单；没声明 = 全拒 | `plugin_http_test.cj` |
| 慢命令 / 异常静默 | 异步 worker 分发；拒绝与异常回投 + stderr 留痕 | `testDispatchReturnsBeforeSlowCommandFinishes`、`testHubReportsUnexpectedException` |
| 运行期加白滥用通配 | 注册中心只收具体值 | `testRuntimeAllowExtendsManifestScope` |

## 示例

[`examples/`](examples) 下有 30+ 个可运行示例（Windows / Linux），`examples/ohos*` 另有 4 个鸿蒙 PC 工程，`cli/templates/` 有 3 个脚手架模板（`app`、`app-vue`、`app-react`）。每个示例目录都自带 README、自检与取证说明；完整实机截图见[官网](https://yangyongzhen.github.io/cj-tauri/)。

- **工具与应用**：[ai-chat](examples/ai-chat)、[cjnote](examples/cjnote)、[markdown-notes](examples/markdown-notes)、[music](examples/music)、[movie](examples/movie)、[http-client](examples/http-client)、[sqlite-browser](examples/sqlite-browser)、[leetcode-gui](examples/leetcode-gui)、[dicing-simulator](examples/dicing-simulator)、[typing-poem](examples/typing-poem)、[typing-english](examples/typing-english)、[modbus-poll](examples/modbus-poll)、[mqtt-client](examples/mqtt-client)、[redis-client](examples/redis-client)、[cj-link](examples/cj-link)、[serial-assistant](examples/serial-assistant)、[serial-waveform](examples/serial-waveform)、[clipboard-history](examples/clipboard-history)、[ionic-components](examples/ionic-components)、[cookie-export](examples/cookie-export)
- **框架与插件演示**：[hello](examples/hello)、[hello-world](examples/hello-world)、[todo_check](examples/todo_check)、[vue_todo](examples/vue_todo)、[plugin-fs](examples/plugin-fs)、[plugin-dialog](examples/plugin-dialog)、[plugin-shell](examples/plugin-shell)、[plugin-serial](examples/plugin-serial)、[menu](examples/menu)、[ipc-bench](examples/ipc-bench)、[ipc-coalesce](examples/ipc-coalesce)、[multi-window](examples/multi-window)
- **鸿蒙 PC**：[ohos-music](examples/ohos/ohos-music)、[ohos-movie](examples/ohos/ohos-movie)、[ohos-capabilities](examples/ohos/ohos-capabilities)
- **生态项目**：[cjnote](https://atomgit.com/qq8864/cjnote)、[cjh](https://atomgit.com/qq8864/cjh)

## 架构

![cj-tauri 架构图](docs/images/architecture-multiplatform.png)

- **一份业务代码、多端骨架**：`cj-tauri.toml` 清单 + 仓颉 static 业务包（`src/`）+ `assets/`；`cj-tauri sync` 派生 `targets/desktop` 与 `targets/ohos`，业务包以 path 依赖接入，从不复制。
- **分层桥接**：注入的前端桥（`window.__CJ_TAURI__.invoke/listen/emit`）→ `IpcHub`（异步分发、label 路由）→ 能力模型 → 内置 / 插件命令 → 宿主实现（WebKitGTK / WebView2 / 仓颉侧 ArkWeb）→ 共享 C 桥核心。
- **清单字段**：`[app] icon`、`[app] versionCode`（默认由 `version` 派生，也可显式覆盖）、`[ohos] permissions`、`[links]`；`sync ohos` 保留已存在的 `build-profile.json5` 签名配置。
- **改内部前先读**：[源码结构](docs/源码结构.md) 与 [设计决策记录](docs/设计决策记录.md)。

## 文档

| 分类 | 文档 |
|---|---|
| 上手 | [使用文档](docs/使用文档.md) · [前端入门教程](docs/前端入门教程.md) · [hello-world 入门教程](docs/hello-world-入门教程.md) · [插件体系教程](docs/插件体系教程.md) · [插件开发实战：电量插件](docs/实战-自定义插件读取设备电量.md) |
| 设计与安全 | [安全模型](docs/安全模型.md) · [与 Tauri 的差异](docs/与Tauri的差异.md) · [平台能力矩阵](docs/平台能力矩阵.md) · [需求追踪](docs/需求追踪.md) · [IPC 通信机制](docs/IPC-通信机制.md) |
| 打包与内部 | [分发形态实测](docs/分发形态实测.md) · [源码结构](docs/源码结构.md) · [设计决策记录](docs/设计决策记录.md) |
| 项目 | [CHANGELOG](CHANGELOG.md) · [AGENTS](AGENTS.md) · [CONTRIBUTING](CONTRIBUTING.md) · [README.OpenSource](README.OpenSource) · [skills](skills/README.md) |

## 用 AtomCode AI 助手开发（skills）

五个 skill 沉淀了工作流与实机踩坑速查：`cj-tauri-env`、`cj-tauri-app-dev`、`cj-tauri-verify`、`cj-tauri-troubleshoot`、`cj-tauri-contribute`。详见 [skills/README.md](skills/README.md)。

```bash
atomcode plugin marketplace add https://atomgit.com/qq8864/cj-tauri.git
atomcode plugin install cj-tauri-skills@cj-tauri-skills
```

## 现状与路线

- ✅ 三端宿主实机跑通：Windows（WebView2）、Linux（WebKitGTK）、鸿蒙 PC（ArkWeb，2in1）。
- ✅ 工程化：**357 个单元测试 + 26 个 CLI 测试**、免 SDK 静态门禁、Release 附件/校验和自动化、Windows 单文件 exe 实机冒烟、示例无人值守自检。
- ✅ 鸿蒙 PC：统一清单工程、多窗口 label 路由、菜单与应用侧对话框 overlay 已真机验证；宿主能力位仍有限并如实上报（仅菜单位启用、串口降级、剪贴板读受权限限制）。
- ✅ 预编译 CLI 与 Windows 单文件打包通过 npm 与 GitHub Releases 发布。
- 🔜 更多鸿蒙宿主能力位、macOS WebView、更多官方插件。

## 仓库与许可

同一份代码双托管：

```bash
git clone https://atomgit.com/qq8864/cj-tauri.git          # AtomGit（国内直连推荐）
git clone https://github.com/yangyongzhen/cj-tauri.git     # GitHub
```

[MIT](LICENSE) © 2026 yangyongzhen

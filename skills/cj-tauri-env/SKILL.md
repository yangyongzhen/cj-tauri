---
name: cj-tauri-env
description: cj-tauri 开发环境检测与安装指引：仓颉 SDK 1.2.1+ / stdx 1.2.1.1 / Linux gcc+WebKitGTK / Windows llvm-mingw+WebView2；开发鸿蒙 PC 应用另需 DevEco Studio 6.1（仓颉插件+SDK）、hdc、签名与鸿蒙版 stdx（CANGJIE_STDX_OHOS）。当环境缺失（cjc、cjpm、gcc、clang 找不到）、要装或升级仓颉工具链、新机器初始化、或问"环境怎么搭"时使用。
---

## 何时使用

- 「检测一下环境」「这台机器能不能跑」「缺什么装什么」
- `cjc` / `cjpm` / `gcc` / `clang` 找不到、原生进程退出码 127 且无输出、
  `cjpm build` 报 `dependency info is missing`
- 新机器初始化 cj-tauri 开发环境；给 AI 助手装仓颉语言技能包（CangjieSkills）

## 步骤

### 1. 一键检测（先跑这个，别猜）

Linux / Git Bash（两条实测坑：① 判存在别用 `命令 | head || echo`——管道退出码取的是 `head` 的、
恒 0；② **判「跑得起来」必须以命令自身退出码为准**——cjc / cjpm 本身是仓颉程序，二进制在 PATH 里
但没设 `LD_LIBRARY_PATH` 时照样加载不了运行时，stdout 空、exit=127，`command -v` 查不出来）：

```bash
cjc  -v >/dev/null 2>&1 && echo "cjc  : $(cjc -v  2>/dev/null | head -1)" || echo "缺 cjc 或运行时不可用（SDK bin + LD_LIBRARY_PATH，见下）"
cjpm -v >/dev/null 2>&1 && echo "cjpm : $(cjpm -v 2>/dev/null | head -1)" || echo "缺 cjpm 或运行时不可用（SDK tools/bin + LD_LIBRARY_PATH，见下）"
echo "CANGJIE_HOME=${CANGJIE_HOME:-未设}  CANGJIE_STDX=${CANGJIE_STDX:-未设}"
gcc --version >/dev/null 2>&1 && gcc --version | head -1 || echo "缺 gcc（C 桥构建）"
pkg-config --modversion webkit2gtk-4.1 2>/dev/null || echo "缺 libwebkit2gtk-4.1-dev"
pkg-config --modversion gtk+-3.0 2>/dev/null || echo "缺 libgtk-3-dev"
```

Windows（cmd / PowerShell）：

```bat
cjc -v          REM 仓颉 SDK 1.2.1+
cjpm -v         REM SDK tools/bin
gcc --version   REM llvm-mingw 的 bin 已进 PATH 就有输出
clang --version
cli\cj-tauri.bat doctor --fix   REM 逐项自检 + 汇总修复命令 + 使用文档环境准备链接
```

**判据**：`cj-tauri doctor --fix` 无 FAIL（只缺 `runtime/lib/<平台>` 的 libcangjie 运行时库记 warn）
即桌面环境齐了；`cj-tauri info` 可查看框架/项目/SDK/stdx/桥解析结果。
完整环境清单（2.0.A 桌面 / 2.0.B 鸿蒙 PC 额外准备）、下载入口与各平台依赖见仓库
[使用文档 §2 环境准备](https://atomgit.com/qq8864/cj-tauri/blob/main/docs/使用文档.md#2-环境准备)；
缺环境或 `--fix` 时 `doctor` 末尾也会输出该链接。上面的裸命令是**没有 CLI** 时的替代（`npx cj-tauri doctor --fix` 亦可）。

### 2. 缺什么装什么

**仓颉 SDK（含 cjc / cjpm，要求 1.2.1 及以上；1.2.0 打包的 exe 到其他系统会崩溃，已不再支持）**

- 官网与下载：https://cangjie-lang.cn/ ；环境搭建教程：https://cangjie-lang.cn/安装仓颉工具链.html
- **不用登录**：下载页匿名可开（`https://cangjie-lang.cn/download/<版本>`，如 `/download/1.2.1`），
  制品直链也匿名可下。直链形如
  `/v1/files/auth/downLoad?nsId=142267&fileName=<包名>&objectKey=<键>`——路径里的 `auth` 只是接口名、
  **不校验登录态**（2026-11-12 无 cookie 实测：`cangjie-sdk-linux-x64-1.2.1.tar.gz` 192MB 全量下完、
  `tar tzf` 559 条目）。真正「写不死」的是 `objectKey`——它随版本变，脚本化下载就从下载页 JS bundle
  （`https://csdnimg.cn/release/devpress-cangjie/public/js/chunk/organization/download/version.*.js`）
  里 grep 出目标版本那一条；
- 装完把 `bin`、`tools/bin` 加进 PATH，并把 `runtime/lib/<平台>` 设进 **`LD_LIBRARY_PATH`**
  （Linux 运行时 .so 不查 PATH：只设 PATH 的表现是退出码 127 且无输出）。

**stdx（扩展标准库；本仓 cjpm.toml 依赖它，验证版本 1.2.1.1，与 SDK 1.2.1 配套）**

- 中心仓：https://pkg.cangjie-lang.cn/index ；API 查询：https://cangjie-lang.cn/api.html
- `CANGJIE_STDX` 指哪一层**按链接形态选**（都不是包根）：
  - **常规静态产物（cjpm 默认 build）指 `<stdx包>/<三元组>/static/stdx`**——Windows 编本机可执行文件时
    cjpm 的 `bin-dependencies` 吃 `.a` 静态库（2026-11-13 实测）；
  - **要走 stdx 动态链接（`--dynamic-std`）才指 `dynamic/stdx`**；不确定时按使用文档 §2.2 核对，脚本里先 `export` 再构建。
  指错层或指到包根的表现很隐蔽：`create` 成功、要到 `cjpm build` 链接期才报
  `imports package 'stdx.encoding.json' ... not added as a dependency`（与「变量为空」同一报错）。
- **机器上同时有 ohos stdx 包别把它当宿主 stdx**：给鸿蒙交叉编译装的
  `cangjie-stdx-ohos-aarch64-*` 里没有宿主目标的库，`CANGJIE_STDX` 指到它的表现是
  `lld: error: unable to find library -lstdx.encoding.json`——cjpm.toml 里路径全对，
  只有链接器报缺库（2026-11-12 Windows 实测；npm 启动器的自动探测已按平台过滤）。
- **stdx 同样是匿名直链**：AtomGit 的 `Cangjie/cangjie_stdx` releases
  `https://atomgit.com/Cangjie/cangjie_stdx/releases/download/v<版本>/cangjie-stdx-<平台>-<版本>.zip`
  （与 SDK 走官方站不同源，但两边都不需要登录）。
  zip 里**没有顶层目录**（`windows_x86_64_cjnative/` 直接落在解压点），自行归位到
  `cangjie-stdx-<平台>-<版本>/` 再指 `CANGJIE_STDX`；交叉打 Windows 包还要 windows 版的 **static** 包
  （见 `cj-tauri-verify` 的 winbuild 一节）。
- **stdx 版本必须与 cjc 配套**：验证组合是 **SDK 1.2.1 ↔ stdx 1.2.1.1**；跨代混配能编译链接、真机启动即崩
  （GUI 子系统双击时 stderr 无效 ⇒ 表象是「双击没反应」，一行凭证都没有）。SDK 1.2.0 打包的 exe 到其他系统会崩，不再使用。

**Linux：C 桥构建链 + WebKitGTK**

```bash
sudo apt install gcc pkg-config libwebkit2gtk-4.1-dev libgtk-3-dev
# 无人值守实机验证再加：sudo apt install xvfb xdotool
```

**Windows：推荐 llvm-mingw（不要上 MSVC / Visual Studio）**

Windows 的 C/C++ 工具链长期两分天下：MSVC 深度绑定 Visual Studio、体积庞大；
GCC MinGW（mingw-w64）轻但偏老。**推荐 llvm-mingw**（Martin Storsjö 维护，clang 驱动 +
mingw-w64 运行时）：免安装、一套目录就够，且本项目 `native\build_win.bat` 实测兼容。

1. 下载 `llvm-mingw-<日期>-ucrt-x86_64.zip`（**只要 ucrt 版**），两个入口：
   - 官方 Releases：https://github.com/mstorsjo/llvm-mingw/releases
   - **国内镜像（GitHub 慢/连不上用这个，快很多）**：清华 TUNA 的 Qt 预编译 mingw 目录
     https://mirrors.tuna.tsinghua.edu.cn/qt/development_releases/prebuilt/mingw_64/
     ——直链如 `…/mingw_64/llvm-mingw-20260602-ucrt-x86_64.zip`（2026-11-12 实测 200 / 187 MB）。
     **镜像版本会滞后**（镜像 `20260602`、官方已 `20261104`），按目录里实际文件名取，别照本篇日期硬套；
2. 解压到**无空格路径**（如 `C:\llvm-mingw`）；
3. 把 `C:\llvm-mingw\bin` 加入 PATH；
4. 新开终端 `gcc --version` / `clang --version` 有输出即成。

另需 **WebView2 Runtime**（Win11 自带；仅运行需要）与 **WebView2 SDK**（仅编译桥时，
`native\build_win.bat` 管理；**SDK 版本不得高于本机 Runtime**，否则加载失败）。

**鸿蒙 PC（仅开发鸿蒙应用时额外准备；`doctor` 不检查这一组）**

- **DevEco Studio 6.1**（华为开发者官网下载安装）+ **仓颉插件** + HarmonyOS SDK：提供 hvigor / 所需 Node / `hdc` 与真机调试；非标准安装位置可设 `DEVECO_WIN` / `DEVECO_SDK_HOME`。验证：DevEco 内可 Build，终端 `hdc -v` 有输出。
- **鸿蒙版 stdx 1.2.1.1**（与桌面 stdx 分开，同一 stdx release 的鸿蒙/arm64 产物）：解压根下取 `<...>/linux_ohos_aarch64_cjnative/dynamic/stdx`，设环境变量 `CANGJIE_STDX_OHOS`（bash `export` / cmd `set` / PowerShell `$env:CANGJIE_STDX_OHOS="..."`）；验证：`ls "$CANGJIE_STDX_OHOS" | grep stdx.encoding.json`。
- **真机（鸿蒙 PC / 2in1）+ hdc**：设备开启开发者模式与 USB 调试，数据线连接；`hdc list targets` 能列出设备、`hdc shell` 可进。
- **签名**：未签名 hap 装不上；在 DevEco `File > Project Structure > Signing Configs` 配自动签名（华为账号）或自有 p12/profile p7b，材料写入 `targets/ohos/build-profile.json5` 的 `signingConfigs`。`sync ohos` 从 2.4.10 起保留已存在的 `build-profile.json5`（仅缺失写模板默认）。
- **工程约束与入口**：`entry/src/main/module.json5` 的 `deviceTypes` 含 `2in1`，`entry/build-profile.json5` 的 `cangjieOptions.checkDeviceTypes=false`（`create --template ohos` 已生成）；顺序：`npx cj-tauri create myohos --template ohos ...` → `npx cj-tauri sync ohos` → `cd targets/ohos && bash build-hap.sh --install`（工程根没有 `build-hap.sh`）。
- 完整清单/验证命令见[使用文档 §2 环境准备](https://atomgit.com/qq8864/cj-tauri/blob/main/docs/使用文档.md#2-环境准备) 的 2.0.B；鸿蒙真机回归按 `docs/ohos-device-regression.md`。

**仓颉语言技能包（给 AI 助手装，可选但推荐）**

- **CangjieSkills**：https://atomgit.com/Cangjie-SIG/CangjieSkills —— 仓颉语言知识库技能包
  （语言特性 / 标准库 / 工具链 / 示例），让助手掌握仓颉本身而不只是本框架。
  安装走 atomcode 的 plugin 通道（plugin 名与 marketplace 名以该仓 README 为准，不要凭空猜）：

```bash
atomcode plugin marketplace add https://atomgit.com/Cangjie-SIG/CangjieSkills.git
atomcode plugin install <plugin名>@<marketplace名>   # 名字看该仓 README
```

### 3. 仓颉资料入口（速查）

| 资料 | 地址 |
|---|---|
| 仓颉编程语言官网 | https://cangjie-lang.cn/ |
| 环境搭建教程（安装仓颉工具链） | https://cangjie-lang.cn/安装仓颉工具链.html |
| 官网 API 查询 | https://cangjie-lang.cn/api.html |
| 仓颉中心仓（三方包索引） | https://pkg.cangjie-lang.cn/index |
| Cangjie 主库组织地址 | https://atomgit.com/Cangjie |
| Cangjie-SIG 组织地址 | https://atomgit.com/Cangjie-SIG |
| Cangjie 三方库组织地址 | https://atomgit.com/Cangjie-TPC |
| 仓颉社区优质开源项目 | https://atomgit.com/Cangjie/仓颉社区优质开源项目.md |
| 仓颉官方示例代码 | https://atomgit.com/Cangjie/Cangjie-Examples |
| CangjieSkills（语言技能包） | https://atomgit.com/Cangjie-SIG/CangjieSkills |

## 规则

- 环境问题不要猜：先跑 §1 检测（有 CLI 用 `cj-tauri doctor --fix`），按输出对号入座，缺哪样补哪样；
- 版本：**Cangjie SDK 1.2.1 及以上 ↔ stdx 1.2.1.1** 为验证配套（1.2.0 打包的 exe 到其他系统会崩；`cjpm.toml` 的 `cjc-version` 写最低要求 1.0.5，高版本兼容）；
- Windows 工具链一律装**无空格路径**；WebView2 SDK 不得高于本机 Runtime；
- 装完用 `cj-tauri doctor --fix`（或 `cj-tauri info`）复检（`doctor` 无 FAIL 才算桌面环境齐；只缺 `runtime/lib` 为 warn，不误报环境损坏）；缺环境/告警时按末尾给出的使用文档链接查下载与步骤；
- 鸿蒙应用另按上方「鸿蒙 PC」清单逐项验证（DevEco 6.1 + 仓颉插件、`CANGJIE_STDX_OHOS`、`hdc list targets`、签名、`targets/ohos/build-hap.sh`），`doctor` 不覆盖这些项；
- 检测输出与安装结果都贴给用户看，装了什么、还缺什么，一目了然。

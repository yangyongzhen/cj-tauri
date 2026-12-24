---
name: cj-tauri-verify
description: cj-tauri 应用的实机验证与取证：构建、运行、按桥 stderr 日志判成败、无显示环境用 Xvfb、没有真设备用 pty 虚拟对端、截图归档。当需要验证 cj-tauri 应用跑通、自动化验收、或「跑起来看看」时使用。
---

## 何时使用

- 「跑一下」「验证这个功能」「取证据」「自动化验收」「截图」
- 改动交付前的门禁（构建 + 实机 + 断言）

## 判据铁律（先记住再动手）

- **窗口起来 ≠ 成功**。证据是桥的 stderr 日志：窗口创建、`set window:` 行、
  `js -> native` 与实际调用次数吻合、`ExecuteScript -> hr=0x00000000`；
- **「日志里没有错误行」≠「命令成功了」**——页面没接 `catch` 时失败只在页面上可见；
  命令 handler 必须把 reject 也回投（`report`）；
- 「设了但没生效」的宿主调用：**检查 API 返回值 + 事后查询复核**打进同一行日志
  （只打「我调过了」等于没有凭证）；
- 诊断一律走 stderr：仓颉 `println` 的 stdout 有缓冲，进程被强杀时日志会丢；
- **退出码 0 什么都不证明**（Windows/MSYS 有「假成功」形状），判真假看副作用
  （日志 mtime / 行数 / 断言计数）。

## 步骤

### 1. 构建

```bash
cjpm build                    # 框架根；涉及 CLI 再 cd cli && cjpm build；涉及示例各跑各的
bash scripts/test.sh          # 框架 357 项
(cd cli && cjpm test)         # CLI 26 项（改 CLI 时）
bash scripts/check-static.sh  # 静态门禁（含 check-docs.sh、桥自检、Windows 脚本 ASCII、官网/E2E 证据）
```

发版前另跑 `bash scripts/check-version.sh`；Windows 单文件 exe 冒烟由 `scripts/windows-smoke.ps1`
（`.github/workflows/windows-smoke.yml`，`windows-latest`）运行；鸿蒙真机发布前按
`docs/ohos-device-regression.md` 的 P0 清单执行（`scripts/e2e/test-ohos-capabilities.sh`），
真机项不能以 Linux/Xvfb E2E 代替，未验项如实标注。

本机环境（Linux 参考形，换机器按实际 SDK 路径调）：

```bash
export PATH=/opt/cangjie/cangjie/bin:/opt/cangjie/cangjie/tools/bin:$PATH
export LD_LIBRARY_PATH=<框架>/native:<stdx>/dynamic/stdx:\
$CANGJIE_HOME/runtime/lib/linux_x86_64_cjnative:$CANGJIE_HOME/third_party/llvm/lib
```

只设 PATH 不设 `LD_LIBRARY_PATH` → 退出码 127 且无输出（运行时 .so 不查 PATH）。

**手头没有 Windows 机器也能出 Windows 交付物**（交叉编，2026-11-06 起是主力路径之一）：

```bash
bash scripts/winbuild.sh --manifest <统一工程根> [输出目录]   # 新形态/统一清单工程（typing-* 等）
bash scripts/winbuild.sh examples/<旧形态示例>               # 旧形态示例仍支持位置参数
```

产物落输出目录 / `examples/<示例>/dist-single/<名>.exe`，与 Windows 本机的 `scripts/pack-win-single.sh` 可直接互换。
前置三样都齐了才编得动：`gcc-mingw-w64-x86-64`（或 Windows llvm-mingw）；WebView2 SDK
（`$WEBVIEW2_SDK_ROOT`，`native/webview2/` 里要那份 Loader.dll）；stdx 的 **windows static 1.2.1.1** 包
（`$WINDOWS_STDX`，**与 cjc 1.2.1+ 配套**——跨代混配能编能链、真机启动即崩）。
**交叉编出来的只有构造证据**（GUI 子系统 / 导入表只有系统 DLL / `.rsrc` 节嵌了 loader），
「真机跑通」必须在 Windows 上另验并如实标注，别把 build success 与「产物存在」当运行通过。

### 2. 跑

工作目录 = 项目根（`assets/` 与 `cj-tauri.toml` 按相对路径读；旧形态工程则是 `capabilities/`、`ui/`）。
改过 C 桥导出先重建桥（`bash native/build_linux.sh`）再构建/测试，否则链接期一串 `undefined reference to cj_bridge_*`。

### 3. 无显示环境

- 首选 `xvfb-run -a -s "-screen 0 1280x800x24" bash <脚本>`（手工 `Xvfb :99` 常起不来）；
- SSH 转发的 `DISPLAY` 可能失效：先 `xdotool getdisplaygeometry` 探测可用性，别只看设没设；
- 跑通类脚本（如 `examples/*/run.sh`）自带 Xvfb 回落与断言，优先用它们。

### 4. 自动化断言

- **优先用仓内 E2E 基建**（`scripts/e2e/`，改动交付前跑 `bash scripts/e2e/run-all.sh`）：
  入口脚本声明目标平台，宿主不匹配是 **FAIL 不是跳过**（CI 用 `CJ_TAURI_E2E_REQUIRE=linux` 声明
  「本机必须跑」）；断言按整行前缀登记，收口自动落 `dist/e2e-evidence/*.json`。
  加新入口就照 `test-linux-bridge.sh` 抄：`source lib.sh` → `e2e_require_platform` →
  `e2e_ensure_display`（会**真探测** DISPLAY，连不上就回落 Xvfb）→ `e2e_begin/assert/finalize`。
  探针页面放 `scripts/e2e/fixture-app/ui/index.html`（从磁盘读，改页面不用重编译），
  宿主侧要看的那行结论用 `probe:echo` 打 stderr——桥的 `js -> native (N bytes)` 只证明页面说了话，
  证明不了报文被解析、命令被路由、结果回了页面；
- 一次性探针才另写脚本；**写完的断言不要只留在 `/tmp`**——它随 /tmp 消失后就无法重跑；
- 断言**只看日志里的效果**（桥/应用自己打的 stderr 行），不靠「我点过了 / 我调过了」；
- `grep -aF` 按整行前缀取证据（如 `[cj-bridge]`），别用会在正文里撞词的中缀——
  过滤词本身也会骗人；needle 别夹会变动的字段（耗时、端口、临时路径）——
  `-> 200 4B 1ms truncated=false` 整段当 needle 必然假红，截到稳定边界（`-> 200 4B`）为止；
- **断言名有两个禁区**（证据层按 `name:needle` 拆分）：名字不能含 `:`（会被劈成两半，
  明细在日志里也判未命中）、不能含反引号（会被 shell 当命令替换，报 `command not found` 且名字被替换成空）；
- 页面自检经 `report` 回投时**行序不保证**（命令按 worker 并发分发，聚合行落盘后还可能来明细）——
  判据只能取**计数一致**（聚合行的 `passed` == PASS 明细条数且 `failed` == 0），
  「最后一条必须是 DONE」会假红，「只看有没有 FAIL 行」会假绿；
- 对端 mock 的日志别同时写 stdout 与 stderr 再 `>f 2>&1` 收——同一行出现两次，
  计数类断言（「对端看见几次接入」）凭空翻倍；取证通道本身要先去重；
- `xvfb-run -a …` 会把子进程 stderr 并进 stdout（收尾是 `"$@" 2>&1`）——外面写 `cmd 2> app.log`
  什么都收不到，stdout 反而装满 stderr；要单独留 stderr 就把重定向**放进里层**：
  `xvfb-run -a … bash -c '<app> 2> app.log'`；
- 等窗口/等就绪用有界轮询（`xdotool search --name`），别用固定 `sleep`。

### 5. 没有真设备时造虚拟设备

- 串口：python3 `pty` 造一对（`examples/plugin-serial/serial-peer.py` 是现成样板，
  从端 `/dev/pts/N` 落在插件白名单的 `/dev/pts/` 前缀里；本机没有 socat 也不用装）；
- **写方向的证据要在应用进程之外**（对端日志 / 落盘文件），不是应用自报「我写了」。

### 6. 截图归档

- Linux/X11：`import -window root <路径>`；抓屏会冻住 X 客户端几秒，**别在命令进行中抓**；
- **改过布局必须抓图人眼验**——断言管不了配色与排版（自检全绿照样可能折叠/白底浅字）；
- 截图统一放固定目录并配 INDEX（记录「每张图证明哪条结论」），别散在 `/tmp` 根下。

## 规则

- 一次只验证一件事；每条结论要有日志行或截图对应；
- 失败先读桥 stderr，再读页面 `catch`；同一个失败不要盲试第二遍；
- 跑不起来就如实说明（含哪些平台未验证），禁止把未验证说成通过。

# cj-tauri 项目开发规范（AGENTS.md）

> 本文件是**精简开发契约**（每次会话自动注入，保持短小）。详细踩坑与历史按需查：
> `skills/cj-tauri-troubleshoot/SKILL.md`（速查表）、`docs/使用文档.md`、`docs/鸿蒙ArkWeb接入踩坑.md`、
> `docs/设计决策记录.md`、`docs/进度记录.md`、`docs/会话交接.md`；旧版逐条坑见 git 历史。
> 当前版本 **2.4.10**；改代码前先读 §1、§2，行为变更同步 `CHANGELOG.md`。

## 0. 项目定位

**仓颉语言的 Tauri 2**：华为仓颉 SDK（**1.2.1 及以上**）+ 系统 WebView 的混合开发框架 —— 仓颉静态编译后端
+ WebView 前端（HTML/CSS/JS）。三件套：WebView 宿主（窗管理/系统调用，对应 tao/wry）、双向 IPC 桥
（invoke/resolve/event）、能力安全模型（capability 白名单）。

- **统一工程形态**：`cj-tauri.toml` 清单 + 仓颉 static 业务包（`src/`）+ `assets/`（页面与能力清单）；
  `cj-tauri sync` 派生 `targets/desktop` 与 `targets/ohos`，业务包以 path 依赖接入、不复制。
  模板：`app`（内联 HTML，缺省）、`app-vue`、`app-react`、`ohos`（统一工程）。
- **CLI**：`create / sync / dev / build / run / check / info [--json] / doctor [--fix] / sign / help`；
  旧形态工程（工程根无 `cj-tauri.toml`）命令双轨兼容。
- **平台状态**：Windows（WebView2）、Linux（WebKitGTK）实机跑通；HarmonyOS PC（ArkWeb，2in1）宿主写在
  仓颉侧、不走 C 桥，真机闭环已验证页面/IPC、多窗口 label 路由、菜单能力位；鸿蒙宿主能力位目前只菜单置 1，
  对话框与应用侧声明式 overlay、剪贴板/串口等限制见 `docs/鸿蒙ArkWeb接入踩坑.md`；macOS 未支持。
- **发布**：npm 包内带 Linux/Windows 预编译 CLI；GitHub Release 自动带 tgz、双平台 CLI、`SHA256SUMS.txt`；
  AtomGit Release 镜像由 `ATOMGIT_TOKEN` 控制（缺省跳过）。根 README 保持短小并置顶「环境准备」链接。

## 1. 交付门禁

1. **构建**：根 `cjpm build`；改 CLI 跑 `cd cli && cjpm build`；改示例按需 `cd examples/<name> && cjpm build`。
   **编译零警告**（禁止 `-Woff` 压警告）。
2. **测试**：`bash scripts/test.sh`（框架 357 项）；CLI `cd cli && cjpm test`（26 项）；C 桥公共核心
   `bash scripts/test-bridge-core.sh`（263 项断言）。测试放 `src/tests/`（`package cjTauri.tests`），
   CLI 测试放 `cli/src/*_test.cj`；新增纯函数/解析器 **优先补单测**。
3. **静态/文档门禁**：`bash scripts/check-static.sh` 全绿（含 markdown 围栏、Windows 脚本 ASCII、桥自检、
   官网自检、E2E 证据校验与 `scripts/check-docs.sh`）；`bash scripts/check-version.sh` 全绿。
   **`scripts/check-docs.sh` 校验公开文档**：npm README 当前版本、SDK 1.2.1+/stdx 1.2.1.1 前置口径、
   实际 `@Test` 计数（框架/CLI）、14 官方插件数与入口文档引用；改版本/测试/前置必须同步。
4. **实机证据**：Windows 用 `run_win.bat` 或 `cli\cj-tauri.bat run`；交付凭证是**桥 stderr**
   （窗口创建、`set window:`、`js -> native` 次数、`ExecuteScript -> hr=0x00000000`）。行为变更必须附可观测
   证据；跑不起来如实说明（含哪些平台未验证），禁止把未验证说成通过。实机结论用 `scripts/e2e-evidence.sh`
   落 `dist/e2e-evidence/<平台>-<名字>.json`（`check-static.sh` 校验结构）。
5. **自动化实机入口**：`.github/workflows/windows-smoke.yml` 在 `windows-latest` 用
   `scripts/windows-smoke.ps1`（纯 ASCII）跑入库单文件 exe 自检；`.github/workflows/npm-publish.yml`
   在 tag 推 npm（trusted publishing OIDC）；`.github/workflows/release.yml` 发 GitHub Release 附件
   （按 tag 重建 tgz/CLI、`SHA256SUMS.txt`、CHANGELOG notes）；AtomGit 镜像需 secret `ATOMGIT_TOKEN`
   （release 写权限；脚本 `scripts/atomgit-release.sh`，未配置会 notice 跳过、上传失败非 2xx 则失败）。
6. **鸿蒙真机必跑**：发布前按 `docs/ohos-device-regression.md` 执行 P0 清单（真机项不可用 Linux/静态门禁
   代替，未验项如实记录）；既有设备 E2E `scripts/e2e/test-ohos-capabilities.sh`（需 Windows 宿主+hdc+真机）。
7. **文档/README**：根 `README.md` 与 `README.zh-CN.md` 保持精简且同步；环境准备置顶并链接
   `docs/使用文档.md#2-环境准备`；预编译单文件 exe 是「案例展示」不是上手方式；npm 包页正文来自
   `npm/README.md`，发版必须随包更新。

## 2. 架构契约（改哪里、怎么改）

### 2.1 平台边界与宿主

- **平台差异只允许出现在两处**：仓颉侧 `@When` 条件编译、C 桥 `native/platforms/*/bridge_*.c`。
  IPC、能力校验、命令分发必须跨平台共用，禁止上层散落运行期平台分支。
- **新增宿主能力**：先扩 `WebViewHost` 接口（`src/host.cj`），再改各平台实现，最后在 C 桥加**同名同签名**
  导出（`cj_bridge_*`）；两平台导出名一致。`native/core/` 是跨平台共享层（`bridge_core.c/.h`、`bridge_js.h`），
  `native/platforms/windows|linux|harmonyos/` 一平台一目录，产物落 `native/` 根（Windows 另同步 `webview2/`）。
- **预置类宿主能力**（窗口菜单、拖放、托盘、快捷键等必须首页加载前定稿的）：在 `start()`/`startUrl()`
  之前设；默认窗用 `app.hostOf(DEFAULT_WINDOW_LABEL)`（`run()` 前也可拿到）；运行期菜单改动走应用层
  `setMenu(To)` / `setMenuItemState*`（按 id，找不到忽略）。
- **宿主级回调按句柄路由**：仓颉侧 `HostGlobals.hostRoutes` + `registerHostRoute`/`hostRouteOf` +
  `cj_bridge_host_eq`；C 侧回调首参带 `struct cj_host *`，禁止静态单槽（多窗口串台）。按句柄认领：
  shell 事件、窗口销毁、对话框结果；**唯一例外是消息回调**（报文自带 window label，框架装同一派发器）。
  宿主层 `setShellHandler` 是单槽（框架装一次分发）；应用侧用可叠加的 `app.onShellEvent((json,label)=>…)`，
  自动回投前端事件 `menu:click` / `tray:click` / `dragdrop:files`（需在能力清单 `events` 声明；应用层
  如需留存模型由应用补齐）。
- **宿主能力位**：`CJ_CAP_*` 在 C 桥与 `src/host.cj` 两侧逐位一致；当前六位为 menu/tray/dragdrop/
  notification/hotkey/subtitle，对话框与剪贴板是插件命令不占位；鸿蒙目前仅 menu=1，其余如实 0。
  `minimizeToTray` / `setWindowVisible` 是宿主基元（不占能力位；托盘未装时如实降级普通最小化）。
- **同步子系统**：`setWindowVisible` / `setMinimizeToTray` / Tray 事件见 `docs/使用文档.md`。

### 2.2 命令、插件与能力安全

- **新增命令三处联动**：① 实现 `CommandHandler`；② `TauriApp.register("cmd", Handler())`；③ 能力清单
  `commands` 声明。缺 ② → `command not registered`，缺 ③ → `command not allowed`。
- **异步分发**：`IpcHub.handleInvoke` 只在调用线程做校验（未授权/未注册同步拒绝），通过后 `spawn` 到
  worker 执行 `runCommand`，结果经 `jsSink` 回投。不要把 handler 挪回调用线程（慢命令冻 UI）；worker 里
  只能经 `jsSink`，不要直接调 GTK/WebKit（JSC 栈边界 abort）。并发命令不保证顺序。
- **新增插件三处联动**：① 实现 `Plugin`（`src/plugin.cj`）——必写 `name()` + `commands()`，要事件/前端 shim
  再写 `events()` / `jsShim()`；② `TauriApp().plugin(XxxPlugin())`（自动加 `"<插件名>:<短名>"` 前缀）；
  ③ 能力清单声明 `"<插件名>:<短名>"`。**`commands()` 的键必须写短名**（再写前缀会成
  `redis:redis:connect` → `command not registered`）。插件只声明提供什么，不自动放行。
- **插件文件/依赖**：一插件一子包 `src/plugins/<名>/`（`package cjTauri.plugins.<名>`），FFI 声明随插件放
  （核心宿主消费的例外：`clipboard_bridge.cj`/`cookies_bridge.cj`，判据「谁调用谁包内」）。**插件间不得
  互相引用**；共享工具进核心（如 `src/hexutil.cj`）；核心 import 插件禁止；`src/plugins/plugins.cj` 是扫描
  锚点不可删。`Plugin.permissions()` 命名权限集声明不自动放行，清单 `permissions` 引用后与明文同权；
  `scopeAware()` 插件在 handler 里对页面可控路径调 `IpcContext.resolveScopedPath`（共享判定只在
  `src/scope.cj`；先 deny 后 allow、`..` 折叠/软链接规范化；路径变量 `$HOME/$TEMP/$CWD/...`）。
  运行期加白走 `TauriApp.allowScopePattern(plugin, value)`（只在取得用户确认后调；通配符不收；重启即空，
  持久化归应用）。
- **插件 JS 注入**：`Plugin.jsShim()` 收成段经宿主 `addInitScript()` 在 document-start 注入（排在桥之后）；
  **不要往 HTML 拼 `<script>`**（`runUrl()` 永远拿不到）。必须在 `start()/startUrl()` 前注册。
- **资产/存档口子（issue #13）**：`app.dataDir()`（私有可写目录；launch 前空串、handler 中可用；
  `build().dataDir(path)` 可覆盖，鸿蒙不改页面沙箱目录）、`app.readAsset(name)`、`app.readAssetBytes(name)`；
  新增 `AssetResolver` 实现必须同步实现 `readBytes`。内置命令统一 `system:` 前缀（`src/api_system.cj`）。
- **能力清单加载**：`run()` 自动扫描工作目录 `capabilities/*.json`；显式 `loadCapabilities/addCapabilityJson`
  优先且调用后不再自动扫描。
- **CLI 清单探针**：`CJ_TAURI_MANIFEST`（json/text）由 `run()/runUrl()` 在 `prepare()` 后打印并直接返回不开窗；
  CLI 先校验「框架源码含变量名 + 应用产物不比框架源码旧」，否则旧产物会真开窗卡住 `info`。
- **统一清单字段与 sync**：`[app]` 支持 `id/name/version/package/icon/versionCode`（别名 `version_code`，
  1..2147483647；缺省由 `version` 派生 `major*1000000+minor*10000+patch*100`，1.0.1→1000100）、
  `[ohos] permissions`（显式声明才派生 module.json5；`[]` 省略字段；缺键沿用模板默认）、`[links]`。
  `icon` 目录需 background/foreground/startIcon 三图，`sync ohos` 按字节铺进 `media`。
  **`sync ohos` 必须保留已存在的 `targets/ohos/build-profile.json5`**（本机签名配置，仅缺失写模板默认）。
  后端输出、flow、类型名等以对应实现为准。

### 2.3 并发、进程与工具链

- **后台静默子进程**：GUI 产物起控制台程序（cjh/ffmpeg 等）必须走 `launchHidden()`（`src/process_hidden.cj`；
  C 桥 core 导出 `cj_bridge_spawn_hidden/kill_pid/pid_alive`；Linux `posix_spawn` 新会话 + `/dev/null`，
  Windows `CreateProcessW` + `DETACHED_PROCESS` + 标准句柄指 NUL；不要 `CREATE_NO_WINDOW`）；代价是拿不到
  stdout/stderr，需要输出另走管道。
- **依赖方向单向**：`app.cj` → `host.cj`/`ipc_hub.cj` → `capability.cj`；禁止反向/循环依赖（跨层用回调注入）。
  按单一职责拆文件；新增第三方依赖/资源必须登记来源与许可证（§5）。
- **C 桥链接**：框架根 `cjpm.toml` 的 `link-option` 按平台配置（Linux WebKitGTK/GTK/SQLite；Windows
  `-lcjtbridge -lsqlite3` 等）；C 桥改动后先重建 `native/build_linux.sh` / `native/build_win.bat`。
- **桌面宿主线程**：GTK/WebKit 调用只能在 C 桥创建的原生 pthread；Linux 宿主销毁留在 `gtk_main` 之外；
  退出时不要 `pthread_join` 等宿主线程（有界轮询 + detach；`cj_bridge_destroy` 返回状态并支持重试）。
- **doctor**：`cj-tauri doctor [--fix]` 严格校验 SDK ≥1.2.1 / stdx ≥1.2.1.1 同代配套与 `libstdx.*`；
  `--fix` 只给可复制修复命令、不改父 shell/系统包，并附仓库使用文档环境准备链接；缺 `runtime/lib/<平台>`
  （libcangjie 运行时库）只记 WARN，不误报环境损坏。

## 3. 编码规范

- 工具链：仓颉 SDK **1.2.1 及以上**（1.2.0 打包的 exe 到其他系统会崩）+ 配套 stdx **1.2.1.1**；
  `cjc-version` 写最低要求 `1.0.5`；C 桥用 mingw-w64 gcc 构建。
- 命名：函数/变量 `camelCase`、类型/接口 `PascalCase`、常量/全局 `UPPER_SNAKE_CASE`；标识符英文，
  **注释中文**；公开 API 用 `/** */` 写契约与调用时机；注释写「为什么/坑」不逐行复述。
- JSON 统一 `stdx.encoding.json`（`import stdx.encoding.json.*`；JSON 类型/值按 SDK API）；前端只经
  `window.__CJ_TAURI__` 的 `invoke/listen/emit`，业务代码不要自己 `postMessage`。
- 文件重写克制：长文件用定点替换；大改前确认 git 有可回退副本；跨平台文件不要按单平台 warning 清 import
  （注释说明另一平台使用）。
- 新坑/新工作流优先沉淀回 `skills/`（`skills/cj-tauri-troubleshoot/SKILL.md` 速查）与对应 docs；
  本文件只保留必须每次加载的红线。

## 4. 已踩坑红线（详表见 skills/docs）

> 完整症状/排查过程按需查：`skills/cj-tauri-troubleshoot/SKILL.md`、`docs/鸿蒙ArkWeb接入踩坑.md`、
> `docs/使用文档.md`、`docs/设计决策记录.md`、`CHANGELOG.md`。

### 仓颉语言与构建
- 块注释里的 `/*` 会嵌套注释（文档写 MIME 通配换写法）；`#` 不是注释，行注释只用 `//`。
- 三引号字符串会处理反斜杠转义并吞首个换行；内联 JS 避免反斜杠/`${}`（或用 `String.fromCharCode(10)` / `indexOf`）；`${标识符}` 会插值。
- 遍历 `String` 得字节（UTF-8 首字节判码点），`String.size` 是字节数；`const` 不收数组（全局不可变集合用 `let`）；`@When` 平台值首字母大写，不发明未验证平台；`@When[env == "ohos"]` 才是鸿蒙判据（`os` 也是 Linux，`arch` 不区分；跨平台文件别按单平台 warning 清 import）。
- `Int64.parse` 需 `import std.convert.*`；`private let` 构造后只读；lambda 不能捕获可变局部变量（用容器）；`Option<JsonValue>` 先 match 再取 kind/值；`@Expect` 直接比较 enum 有泛型推断问题（显式 match/布尔）；局部变量名 `main` 会撞插值；跨包子包不能直调 `foreign func`（框架包内包一层 wrapper）。
- 零警告交付（禁止 `-Woff`）；废弃 API 按提示迁移；未用参数 `let _ =`，未用 import 删除（跨平台分支 import 加 `@When` 或注释说明）。
- `stdx.net.http` 默认无 TLS：`ClientBuilder().tlsConfig(TlsClientConfig())`（`stdx.net.tls` 单独 import）；响应头用 `resp.headers.getFirst`（无 `get`）；`HttpHeaders.add` 收元组变量不收 `(k,v)` 实参；响应体按块读到 EOF（`readToEnd` 的泛型约束不满足）。
- `cjpm build success` 不等于产物在/最新：看 `target/release/bin/`；中断/陈旧时删 `target/release/incremental-cache.json`；新 import 插件后先 `cjpm clean` 再判缺 `-l`；C 桥导出变更先重建 `native/` 库；改编译 flags 必须进产物缓存键。
- 交付二进制：`cjc` 动态链接产物换机 ABI 不兼容，交付判题器/独立工具用 `--static --static-std --strip-all`（strip 可压回 ~2.7 MB）；Windows 单文件 GUI 必须 `--subsystem=windows`（`ld.lld` 拒 `-mwindows`/`gui`，console 会弹黑窗）；PE 导入表只留系统 DLL；WebView2Loader 内嵌释放、OpenSSL DLL 随包、链接 `-lcrypt32`；资源 `.rsrc` 的 `.o` 必须当链接输入（塞进 `.a` 不被提取）；GCC-LTO `.a` 先 `gcc -O2 -r -nostdlib --whole-archive` 转机器码对象再给 ld.lld；按名字 `LoadLibrary` 的 DLL 不在导入表（打包别漏）。
- 第三方库/资源登记见 §5；新第三方包先登记。

### 宿主与平台
- **Linux**：GTK/WebKit 调用只能在 C 桥原生 pthread；JSC 抢 SIGUSR1（初始化前保存处理器、`webkit_web_view_new` 后恢复并打日志）；宿主销毁留在 `gtk_main` 之外；退出别 `pthread_join` 等宿主线（detach + 有界等待；`cj_bridge_destroy` 返回状态可重试）；应用运行期把 native/stdx/仓颉运行时加入 `LD_LIBRARY_PATH`。
- **Windows**：COM 回调对象真引用计数并显式 AddRef；WebView2 完成回调参数是借用，不要 Release；菜单栏用 `CreateMenu()`（popup 只作子菜单，`SetMenu` 不接受 popup）；串口读预算逐次 `SetCommTimeouts`；控制台子进程走 `launchHidden()`（`CreateProcessW` + `DETACHED_PROCESS` + NUL，别 `CREATE_NO_WINDOW`）；原生对话框在 UI 线程直接弹，别投递后自锁；宿主设后查询复核并打同一行日志；WebView2 Runtime 不得低于 SDK 版本，`native/webview2/` 同步 Loader。
- **鸿蒙 PC**：框架包不得引用 ArkUI（`@Component`/`Web`/`javaScriptProxy` 留应用侧，否则启动 SIGSEGV）；`javaScriptProxy` 返回值传不回页面，回投靠心跳 + `runJavaScript`；页面与能力清单是 hap 的 `rawfile` 真文件，IDE 直编不跑 `build-hap.sh` 的 assets 同步；`eprintln` 不进 hilog，框架诊断统一 `logd`（tag `cj-tauri`，超长按 UTF-8 切条）；https 走 `ohos.net.http`（设备无 OpenSSL 3），`http:postStream` 鸿蒙如实拒绝；模块链接开关必须写进生成的 `entry/cjpm.toml`（`renderOhosEntryToml`）；高敏权限（`SYSTEM_BASIC`/user_grant 缺 ACL 理由）不写默认骨架，未授权能力如实 `None`；纯仓颉进程无 ArkTS VM，不能建 `JSRuntime`/`requireArkModule`，串口等需 ArkTS 宿主；外部文件 URI 用 `FileIo.open` 读不了（等官方绑定）；`deviceTypes` 含 `2in1` + `cangjieOptions.checkDeviceTypes=false` 才按桌面窗开；默认别 resize/moveWindowTo，`resize` 收 px 不是 vp、`densityPixels` 是 Float32；细节见 `docs/鸿蒙ArkWeb接入踩坑.md`。
- **宿主能力与回调**：预置菜单/拖放/托盘/快捷键必须在 `start()/startUrl()` 前定稿；宿主级回调一律按句柄路由（`HostGlobals.hostRoutes`，C 回调首参 `cj_host*`），不要静态单槽；消息回调按 label 可单槽；宿主层 shell handler 单槽，应用侧用叠加 `app.onShellEvent`；能力位在 C 头与仓颉侧逐位一致。
- **路径/脚本**：工作目录=项目根；`.bat`/`.ps1` 纯 ASCII（PowerShell 5.1）；`.sh` LF、`.bat` CRLF；脚本别依赖 python/node 做小事；Git Bash 的 `hdc` 远端路径加 `MSYS_NO_PATHCONV=1`，`hdc file recv` 先 `cd` 到目标目录只传文件名；`CANGJIE_HOME`/`CANGJIE_STDX` 的盘符路径进 PATH/LD 前 `cygpath -u`，从 HOME 拼原生路径需规范、`CANGJIE_STDX` 指 `<stdx>/<triple>/static/stdx` 或 `dynamic/stdx`（不是包根）。
- **E2E/取证**：`scripts/e2e` 新入口必须 `source lib.sh` + `e2e_require_platform`；证据断言名不含 `:` / 反引号，needle 取稳定边界（不带耗时/端口/临时路径），`report` 异步回投行序不保证要按计数对账；`xvfb-run` 会把 stderr 并进 stdout，重定向放里层；`DISPLAY` 非空≠可用要真连；`pgrep -P` 看不见 Windows 原生 WebView2 子进程（`ps -W` 映射 + `taskkill //F //T`），每轮用独立 `WEBVIEW2_USER_DATA_FOLDER`；`scripts/windows-smoke.ps1` 纯 ASCII；未验证绝不写成通过。

## 5. 文档与提交

- 行为/API/平台/清单/发布/文档变更同步 `CHANGELOG.md` 的 `[Unreleased]` 与受影响的 `README.md`、`README.zh-CN.md`、`npm/README.md`、`docs/使用文档.md`（中英 README 口径保持一致；根 README 精简且「环境准备」置顶链接使用文档）。
- **npm 包页正文来自 `npm/README.md`**：发版必须随包更新（否则页面停在旧版本）；`scripts/check-docs.sh` 校验其当前版本、SDK 1.2.1+/stdx 1.2.1.1 前置、实际 `@Test` 计数（框架/CLI）、14 官方插件与入口文档引用；改版本/测试/前置必须同步，否则门禁红。
- `docs/使用文档.md` 的环境准备必须区分两种场景：**只开发桌面应用**（Windows/Linux）与**还要开发鸿蒙 PC 应用**（额外 DevEco Studio 6.1 + 仓颉插件、其自带 hvigor/Node、鸿蒙版 stdx 与 `CANGJIE_STDX_OHOS`、设备开发者模式/hdc、DevEco 自动签名或证书/profile、entry `deviceTypes: 2in1` + `cangjieOptions.checkDeviceTypes=false`、`targets/ohos/build-hap.sh`）；桌面项以 `doctor --fix` 全绿为准，鸿蒙项给出可执行验证命令。
- 提交信息用 Conventional Commits（`feat:`/`fix:`/`docs:`/`refactor:`/`test:`/`ci:`/`chore:`），主题英文、正文可中英混排、一次提交一件事；提交前 `git status` 自查并用**显式路径** `git add`。
- 双仓双推：`origin` 挂 AtomGit + GitHub 两条 pushurl，`git push origin main` 同步两仓（单推 `git push github main`；tag 同理）。文档/注释引用托管地址一律用 AtomGit（功能必需例外：`.github/workflows/` 的 GitHub Actions、`npm/package.json` 的 `repository.url`）。
- 不提交：`target/`、`dist-win/`、`**/dist-single/work/`、`**/dist-single/*.WebView2/`、`*.dll`、`*.log`、`cjpm.lock`、`.atomcode/`。例外：各示例 `dist-single/` 随仓库分发的已打好 exe；`examples/*/vendor/cjh/bin/**` 中按名字 `LoadLibrary` 的 cjh 依赖 DLL（白名单与检查口径见 `scripts/check-static.sh`，不放宽到任意 `.dll`）。
- `docs/promotion/` 收纳对外发表/推广稿（博客稿、介绍与使用指南、渠道素材）；工程文档（RFC、使用文档、进度记录、会话交接）留 `docs/` 根。发表用文稿更新先另存或确认，不要直接覆盖。
- 仓库根保持 5 个标准文件：`README.md`（必须含运行截图；保持精简，环境准备链接使用文档，预编译单文件 exe 归入「案例展示」而非上手方式）/`LICENSE`/`README.OpenSource`/`CHANGELOG.md`/`CONTRIBUTING.md`；平台或依赖变化同步 `README.OpenSource`。
- **第三方代码/资源登记（引入即在此更新，来源与许可证随文件）**：three.js r160 UMD（`examples/typing-poem/ui/vendor/three.min.js`，MIT，`three.LICENSE.txt`）；marked v12.0.2 + Highlight.js v11.9.0（`examples/markdown-notes/ui/vendor/`，MIT/BSD-3-Clause，`LICENSE.txt`；`ai-chat`/`cjnote` 复用 hljs 逐字节拷贝）；CodeMirror 5.65.16（`examples/leetcode-gui/ui/vendor/`，MIT，`codemirror.LICENSE.txt`；`cjnote` 复用拷贝）；系统 SQLite 经 FFI 直连（本仓不随包分发 sqlite3 二进制，若分发 Windows `sqlite3.dll` 须同轮登记来源/版本/许可证，SQLite public domain）；官网截图来源（`website/assets/screenshots/dds-inspector-*.png` 取自 dds-inspector，Apache-2.0 裁黑边；`hanzi-game-*.jpg` 取自同作者生态项目，来源记在 `website/README.md`）。
- **`skills/`（5 个 AtomCode skills，marketplace 化）**：`cj-tauri-env` / `cj-tauri-app-dev` / `cj-tauri-verify` / `cj-tauri-troubleshoot` / `cj-tauri-contribute`（`.atomcode-plugin/marketplace.json`、`skills/plugin.json`）；新坑/工作流优先沉淀回 skills/docs，不把长历史堆回本文件；skill 名限 `[a-z0-9_-]`；本机 `bash scripts/install-skills.sh` 后可验证。
- 门禁脚本文档：`scripts/check-docs.sh`、`scripts/check-version.sh`、`scripts/check-static.sh`、`scripts/test.sh`、`scripts/test-bridge-core.sh`；改 `AGENTS.md` 时保持 §0–§7 章节号与门禁引用字符串（`scripts/check-docs.sh` 会查本文件包含 `scripts/check-docs.sh`、`ATOMGIT_TOKEN`、`docs/ohos-device-regression.md`）。

## 6. 版本与发版

- 语义化版本：1.0.0 起对外 API 稳定承诺——不兼容变更进主版本、新能力进次版本、修复进末位；当前 **2.4.10**。
- 必须同步的**六个位置**（`bash scripts/check-version.sh` 校验，权威目标为 `CHANGELOG.md` 顶部已发版段）：
  1. `cjpm.toml` 的 `version`
  2. `cli/cjpm.toml` 的 `version` 与 `cli/src/project.cj` 的 `cliVersion()`
  3. `src/version.cj` 的 `CJ_TAURI_VERSION`
  4. `CHANGELOG.md` 顶部已发版段
  5. `npm/package.json` 的 `version`
  6. `website/index.html` 的 `brand__ver`（同页首屏徽标与 JSON-LD `softwareVersion` 一起改）
- 发版步骤：`CHANGELOG.md` 的 `[Unreleased]` 改为 `[x.y.z] - YYYY-MM-DD` → 同步六处与 `website/README.md`、`npm/README.md` 当前版本/发版说明 → 跑 `check-version.sh`、`check-docs.sh`、构建、单测、`check-static.sh` → 提交 `chore(release): bump version to x.y.z` → 建 tag `vX.Y.Z` 并双推 `main` + tag；不改写已有 tag。
- **发布工作流（GitHub Actions）**：
  - `ci.yml`：`static` 作业每次 push/PR；`sdk` 作业需 secrets `CANGJIE_SDK_URL` / `CANGJIE_STDX_URL`（官方直链匿名可下，objectKey 随版本变；未配置则 notice 跳过，配置后要确保直链可用）。
  - `npm-publish.yml`：tag `v*` 触发，tag 必须等于 `npm/package.json` 版本；npm trusted publishing（OIDC，Node ≥24 满足 ≥22.14，无需 token；secrets 配齐时构建双平台静态 CLI 一并进包）。
  - `release.yml`：tag / 本 workflow 或发布脚本变更（含 main push 补发当前 tag）/ `workflow_dispatch`，从对应 tag 源码重建 tgz、提取 `prebuilt/linux-x64` 与 `win32-x64/cj-tauri.exe`、生成 `SHA256SUMS.txt` 与 CHANGELOG 同版本段 notes → `gh release create/upload --clobber`。AtomGit 镜像由 `scripts/atomgit-release.sh` 完成，需 secret **`ATOMGIT_TOKEN`**（release 写权限；未配置打 notice 明确跳过，`GITHUB_TOKEN` 不能替代）；`ATOMGIT_REPOSITORY` 默认 `qq8864/cj-tauri`。
  - `windows-smoke.yml`：`windows-latest` 跑入库单文件 exe 自检（`scripts/windows-smoke.ps1`）；`pages.yml`：官网发布到 `gh-pages`。
  - 平台限制：GitHub 账号邮箱未验证会导致全部 workflow `startup_failure`（平台级）；`static checks` sdk 作业安装在 secrets 提供的 SDK/stdx 步骤失败属 secrets 下载问题，修复 secrets 直链即可。
- 预编译策略：npm 包内 `prebuilt/linux-x64/cj-tauri` 与 `prebuilt/win32-x64/cj-tauri.exe` 必须用 **SDK 1.2.1 + stdx 1.2.1.1** 重建；`scripts/ci-build-cli.sh` 负责（Linux 原生 + Windows 交叉，`--static --static-std`，strip）；未配置 SDK secrets 时发不含 prebuilt 的包并打 notice（用户首次回落源码构建）。交付/Release 产物从构建输出或 tag 源码重建，不把工作区陈旧产物带进包。

## 7. 交付检查清单与 CI

- [ ] `cjpm build` 通过（根；改 CLI 跑 `cd cli && cjpm build`；改示例按需）；CLI 零警告；结构行为变更补对应单测（`src/tests/`；CLI 测试 `cli/src/*_test.cj`）。
- [ ] `bash scripts/test.sh`（框架 357 项）与 `cd cli && cjpm test`（26 项）通过；改 C 桥跑 `bash scripts/test-bridge-core.sh`（263 项）。
- [ ] `bash scripts/check-static.sh` 全绿（含 `scripts/check-docs.sh`、Markdown 围栏、Windows 脚本 ASCII、桥自检、官网自检、E2E 证据结构、能力位对齐）。
- [ ] `bash scripts/check-version.sh` 全 `ok`；版本六处、CHANGELOG `[Unreleased]`、npm README/官网 README 当前版本已同步。
- [ ] `git status` 无构建产物/无关文件；显式路径 `git add`；双仓 `main` 与 tag 已推送并核对 refs。
- [ ] 行为变更给出可观测实机证据（桥 stderr / `system:version` / 日志行 / `dist/e2e-evidence/*.json`）；未验证平台如实说明，不写成通过。
- [ ] 新增实机入口放 `scripts/e2e/test-<平台>-*.sh`：`source lib.sh` + `e2e_require_platform`，驱动 fixture-app；证据断言遵守 §4。
- [ ] 新命令/新插件按 §2 三处联动齐全；能力清单、权限集、路径 scope、清单字段/派生（`versionCode`/`icon`/`permissions`、保留 `build-profile.json5`）按需更新。
- [ ] 涉及 README/使用文档/官网/技能/发布/宿主/API 的改动已同步对应文档与 `CHANGELOG.md`；鸿蒙真机改动按 `docs/ohos-device-regression.md` 必跑并记录。
- [ ] 第三方依赖/资源与许可证已按 §5 登记，`README.OpenSource` 已同步（平台/依赖变化时）。

### CI 上的完整门禁（可选）
- `.github/workflows/ci.yml`：`static` 作业不需要 SDK；`sdk` 作业跑 `cjpm build` + `scripts/test.sh`，依赖仓库 secrets `CANGJIE_SDK_URL` / `CANGJIE_STDX_URL`（官方直链，匿名可下但 objectKey 随版本变；未配置时只打 notice 跳过）。配置后应实推确认变绿。
- 本地/CI 环境基线：Cangjie SDK **1.2.1+** 与配套 stdx **1.2.1.1**（混配会编译通过、启动即崩）；Node >= 18（CLI wrapper / npm pack；trusted publishing 用 Node ≥ 22.14）；Linux C 桥依赖 `gcc pkg-config libwebkit2gtk-4.1-dev libgtk-3-dev`；Windows 需 mingw-w64 gcc + WebView2 Runtime；macOS 暂不支持。

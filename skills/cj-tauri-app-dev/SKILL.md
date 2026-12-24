---
name: cj-tauri-app-dev
description: 用 cj-tauri（仓颉语言的 Tauri 框架）开发应用：起工程、加命令/插件（三处联动）、写前端、过验证门禁。当用户要用 cj-tauri 创建应用、加命令、加插件、写前端页面，或问「这个功能怎么接」时使用。
---

## 何时使用

- 「用 cj-tauri 起一个应用」「新建工程」「脚手架」
- 「加一个命令 / 加一个插件」「前端调用不通」「command not allowed」
- 任何在 cj-tauri 工程里写仓颉后端或 WebView 前端的任务

## 前置认识（一句话架构）

仓颉后端（静态编译）+ 系统 WebView 前端（HTML/CSS/JS），中间是 IPC 双向桥（invoke / event）。
能力安全模型：**capabilities 白名单是唯一闸门**——代码注册了、清单没声明，一样是拒绝。

## 步骤

### 0. 环境先过关（没有环境，后面全是空谈）

先跑 `cj-tauri-env` skill 的检测或 `npx cj-tauri doctor --fix`：`cjc` / `cjpm` / `CANGJIE_HOME` / `CANGJIE_STDX` /
gcc（Linux）或 llvm-mingw（Windows）/ WebKitGTK / WebView2（缺 `runtime/lib` 只记 warn）。缺哪样补哪样——
完整环境准备、下载入口与鸿蒙 PC 额外清单（DevEco Studio 6.1、鸿蒙版 stdx+`CANGJIE_STDX_OHOS`、hdc、签名）
见仓库[使用文档 §2 环境准备](https://atomgit.com/qq8864/cj-tauri/blob/main/docs/使用文档.md#2-环境准备)。
环境没齐就先装环境，**不要**在缺失的环境里试编译；鸿蒙工程构建入口是 `targets/ohos/build-hap.sh --install`。

### 1. 起工程（v2.0 新形态：一份清单 + sync 派生）

```bash
cj-tauri create <名> --template app    # app=零 Node 内联页；也可 vue / react / ohos
# 框架仓内没有可执行 CLI 时：bash cli/cj-tauri.sh create <名> --template app
```

生成的工程根是三样东西：

- **`cj-tauri.toml`** —— 工程清单（id / 前端入口 / 目标端），**单一真相**；
- `src/` —— 业务仓颉代码（`build()` 装配就在 `src/main.cj`）；
- `assets/` —— `assets/ui/` 前端页面与 `assets/capabilities/` 能力清单。
- 清单字段（issue #14/#18/#19）：`[app] version = "1.0.1"` 默认派生 `versionCode=1000100`
  （`major*1000000 + minor*10000 + patch*100`）；`[app] versionCode = 1000150`（别名 `version_code`，
  1..2147483647）显式覆盖并校验越界/非整数，`sync`/`check` 共用同一结果，不会重置手工值或误判漂移。
  `[app] icon = "assets/branding"`（目录放 `background.png` / `foreground.png` / `startIcon.png`，
  `sync ohos` 铺进两处 media、`check` 校验）；`[ohos] permissions = [...]`（显式才生成 module.json5
  requestPermissions，`[]` 省略字段、不写沿用默认）。`sync ohos` 保留已存在的
  `targets/ohos/build-profile.json5`（本机签名 `signingConfigs` 不被模板 `[]` 覆盖，仅缺失时写默认）。

各端骨架（`targets/desktop`、`targets/ohos`）**不入库、不手写**：`cj-tauri sync [desktop|ohos]`
从清单派生，业务代码以 path 依赖进入骨架。改了清单/模板后重跑 `sync` 即可。
（旧形态工程 = 根目录没有 `cj-tauri.toml`，CLI 命令双轨兼容，但新工程一律走新形态。）

- 生成的 `cjpm.toml` 里 `cjTauri` 与 stdx 是**本机绝对路径**，换机器要改（框架依赖可改 `../..` 相对路径）；
- 工作目录 = 项目根：`assets/` 与 `cj-tauri.toml` 都按相对路径读，启动器必须切到项目根再启动。

### 2. 加命令（三处联动，漏一处就用不了）

1. 实现 `CommandHandler`：`handle(cmd: String, args: JsonObject, ipc: IpcContext): JsonValue`；
2. `TauriApp().register("cmd", Handler())`；
3. `assets/capabilities/*.json` 的 `commands` 里声明（旧形态工程则是根目录 `capabilities/`）。

只做 1+3 → `command not registered`；只做 1+2 → `command not allowed`。

命令处理器里**落存档 / 读二进制资产**（命令跑在 worker 线程，正是落盘的地方）：

- `app.dataDir()`——应用私有可写目录（桌面 XDG/AppData 按应用 id；鸿蒙 = Ability 的
  `filesDir` 沙箱，重启仍在）。**别用 `LOCALAPPDATA` / `$HOME` 环境变量推**：鸿蒙进程里
  两个都不存在，路径解析为空、后端不落盘（踩坑实录见 `cj-tauri-troubleshoot`「存档丢失」条）。
- `app.readAsset(name)` 读资产**文本**；`app.readAssetBytes(name)` 读 mp3 / 图片这类
  **二进制**（文本口子经 UTF-8 装二进制会当场损坏）。未登记 / 读不到都回 `None`，按降级处理。
- `wire` 装配点里 `dataDir()` 还拿不到（launchWith 在 assemble 之后才注入）——在 handler 里取。
  详见 `docs/使用文档.md` §6.3.2。

### 3. 加插件（同样三处联动）

1. 实现 `Plugin`（必写 `name()` + `commands()`；要推事件 / 前端 shim / 权限集 / scope 再写
   `events()` / `jsShim()` / `permissions()` / `scopeAware()`），实现文件放**插件子包**
   `src/plugins/<名字>/plugin_<名字>.cj`（文件头 `package cjTauri.plugins.<名字>`，如
   `src/plugins/fs/plugin_fs.cj`；FFI 声明也随插件放同目录）——**一个插件一个子包**：
   链接粒度是「包 = 静态库」，挤同一个包会导致用谁都整包连坐；
2. `TauriApp().plugin(XxxPlugin())`——命令自动注册成 `"<插件名>:<短名>"`；
   **`commands()` 返回的 map 键必须写「短名」**，键里再写前缀就得到 `redis:redis:connect`
   （所有命令以未注册告终）；
3. capabilities 里声明 `"<插件名>:<短名>"`，或引用插件 `permissions()` 声明的**命名权限集**
   （`"permissions": ["fs:readonly"]`，成员展开后与明文名同权，单层展开不递归）。

铁律：**插件只声明「我提供什么」，不自动放行**；清单不引用就不生效。
插件间**不得互相引用**（会重新引入连坐）；共用工具进核心共享层。
官方插件样板：`src/plugins/` 下 14 个子包——fs（文件）、dialog（对话框）、shell（子进程）、
serial（串口）、store（持久化 KV）、clipboard（剪贴板）、notification（系统通知）、menu（菜单）、
http（出网白名单）、ws（WebSocket）、mqtt、redis（协议纯仓颉）、log（轮转落盘）、sqlite（FFI 直连系统库）；
插件向示例照 `examples/plugin-fs/`。

**插件要上鸿蒙时的分层范式（照 `src/plugins/http/` 抄）**：命令面与全部判定（白名单 / 入参 /
返回值形状）留在 `plugin_<名>.cj`；「怎么发出去」抽成 `http_backend.cj` 契约（形状 + 取头 + 解析），
平台实现各一份——`http_desktop.cj`（`@When[env != "ohos"]`）与 `http_ohos.cj`
（`@When[env == "ohos"]`，鸿蒙装不了 OpenSSL，网络走系统栈 `ohos.net.http`）。
**平台实现里不重判**；鸿蒙侧调不通时只改那一支，不动命令面。serial 的 `serial_ohos.cj` 是同款范式。

**带路径参数的插件还有第三层闸门（路径 scope，RFC-003 第 4 期）**：命令放行 ≠ 路径放行。
清单可加 `"scopes": { "fs": { "allow": ["$HOME/notes/**"], "deny": ["**/id_rsa"] } }`；
插件侧用 `Plugin.scopeAware()` 声明「我懂 scope」，再对页面可控的路径参数调
`IpcContext.resolveScopedPath("<插件名>", path)` 取规范化后的真实路径（判定只有共享层一份，
别在插件里另写）。语义：**先 deny 后 allow**、allow 必须显式命中（空 allow = 全拒）、
`*` / `**` / `?` 与 `$HOME` / `$TEMP` / `$CWD`。没写 `scopes` 的清单行为不变（全量放行 + 启动提示）。

### 4. 写前端

- 页面超过一屏就独立成 `assets/ui/index.html`（新形态）由 `run()` 读入——**不要内联进仓颉三引号字符串**
  （反斜杠转义与 `${}` 插值两个坑，见 `cj-tauri-troubleshoot`）；
- 页面脚本**等桥出现再调**（模板里的 `waitForBridge`）；插件 shim 由宿主在 document-start 注入，
  页面第一行就能读 `window.__CJ_TAURI__.<插件名>`；
- 只经 `window.__CJ_TAURI__` 的 `invoke` / `listen` / `emit`，不要自己 `postMessage`；
- 命令跑在 worker 线程：**读类操作超时/空结果不是错误**（如 `serial:read` 返回 `count=0`），
  前端按返回值判断，别把 rejected 当「空」。

### 5. 验证

走 `cj-tauri-verify` skill：构建 → 实机跑 → 桥 stderr 日志取证 → 断言/截图。

## 规则（红线）

- JSON 统一用 `stdx.encoding.json`（标准库没有 `std.json`）；
- 命名：函数 `camelCase` / 类型 `PascalCase` / 常量 `UPPER_SNAKE_CASE`；**注释用中文**；
- 依赖方向单向：`app.cj → host.cj / ipc_hub.cj → capability.cj`，禁止反向与循环（跨层协作用回调注入）；
- 平台差异只允许出现在 `@When` 条件编译与 C 桥（`native/platforms/*/bridge_*.c`）——上层禁止运行期平台分支；
- **写仓颉代码只用已验证的 API，不猜签名**：拿不准先 grep `examples/` 与 `src/` 的同形用法；
- 写代码前先看同形样板：`examples/` 下 30+ 个可跑应用示例（hello / hello-world / plugin-* / http-client /
  mqtt-client / redis-client / music / serial-assistant / modbus-poll / markdown-notes / ai-chat /
  typing-english / typing-poem / cjnote / leetcode-gui / cookie-export / sqlite-browser / multi-window /
  ipc-bench…；`typing-poem` / `typing-english` 已迁统一清单形态），业务向的照 `serial-assistant`、插件向的照
  `plugin-fs`；要接鸿蒙再看 `examples/ohos/` 三个（`ohos-music` / `ohos-movie` / `ohos-capabilities`）。
  写得最全的「桌面 + 鸿蒙双端」范本是 `examples/ohos/ohos-capabilities`（能力位探针 + 菜单 + 对话框 + 剪贴板降级都在里面）。

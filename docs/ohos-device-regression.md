# 鸿蒙 PC 真机必要回归清单（发布前必跑）

> 适用：任何涉及宿主、ArkWeb 桥、能力清单、`sync ohos` / `build-hap.sh`、插件或页面壳的改动。
> 静态门禁、Linux 单测与桌面 E2E **不能替代**这里的真机判据——设备侧能力位、ArkTS 互操作限制与
> 系统签名权限只有在真机上才能证实。详细踩坑过程见 [鸿蒙ArkWeb接入踩坑.md](鸿蒙ArkWeb接入踩坑.md)。

## 0. 前置检查（缺一即停）

- DevEco Studio 6.1 + 仓颉插件、自动签名已配置；`hdc list targets` 非空且屏幕解锁。
- 仓颉 SDK **1.2.1 及以上**（1.2.0 打包的 exe 到其他系统会崩），配套 stdx **1.2.1.1**；
  鸿蒙版 stdx 通过 `CANGJIE_STDX_OHOS=<...>/linux_ohos_aarch64_cjnative/dynamic/stdx` 导入。
- 先流式起 hilog 再拉起应用（hilog 缓冲会滚掉启动瞬间的行）：
  ```bash
  hdc shell hilog > ohos-hilog.log &
  ```
- 工程统一形态：`cj-tauri create ... --template ohos` → `npx cj-tauri sync ohos` → `bash build-hap.sh --install`；
  生成的 `targets/ohos` 是派生物，改页面/清单后必须重跑 `sync ohos`。

## 1. 必跑回归项与通过判据

| # | 场景 | 操作 | 通过判据（日志/页面证据） |
|---|---|---|---|
| 1 | 冷启动闭环 | 安装并 `aa start -a EntryAbility -b <bundle>` | hilog：`host registered after`、`host pageUrl label=main`、`page begin label=main`；页面 `system:version` 往返拿到版本（`platform=ohos`） |
| 2 | 多窗口 label 路由 | 同一应用开两扇窗，各自上报一条自带 `me`（页面读到的 label）的命令 | 原生 hilog 打印的 `window=` 与页面 `me=` **逐条恒等**；定向发给对面窗口的消息落到对面而不是自己 |
| 3 | 宿主能力位如实 | 页面调用 `system:host` 并回投 | 能力位只有菜单位置 1，其余显示为 0/false，不能把「没实现」报成 true；不得出现 `SIGSEGV` |
| 4 | 菜单点击回投 | 点应用侧渲染的菜单项 | 页面收到 `menu:click` 事件（`MenuModel` 被框架翻成扁平菜单，点击经宿主回投） |
| 5 | 对话框只走声明式 overlay | 触发 `dialog` 插件弹窗并确认 | hilog：`dialog take` → `dialog present` → `declarative dialog answer`；页面回执 `confirmed=true`；**不得**在 proxy 回调同步栈直接调 `showAlertDialog`/`showDialog`（会被静默丢弃） |
| 6 | 剪贴板权限边界 | 写一次、读一次 | 写入成功（`PASS clipboard write ...`）；读取被系统权限挡时页面收到如实的不可用/降级结果（`denied-by-platform`），不能假成功 |
| 7 | 清单字段派生 | 修改 `[app] icon`（3 个文件）与 `[ohos] permissions` 后 `sync ohos` + `check` + 重装 | `check` 检出不漂移/缺文件；`icon` 字节一致地进入 hap 资源；`permissions=[]` 时 `module.json5` **不出现** `requestPermissions`，显式列表按顺序渲染；未列权限不能访问 |
| 8 | 串口降级不崩 | 打开串口插件相关页面 | 设备缺 USB-serial 驱动/NAPI 时如实降级为不可用，应用不启动崩溃；不得卡死或伪造数据 |
| 9 | 全插件探针（自动化） | 在 Windows 宿主连接真机后跑 `bash scripts/e2e/test-ohos-capabilities.sh` | 生成 `dist/e2e-evidence/windows-ohos-capabilities.json`；断言计数与证据逐条命中；`CjProbe: FAIL` 必须为 0；包含 `PASS store persist survived-restart` 跨重启持久化 |
| 10 | 性能/热路径回归（可选） | 重复打开页面/发命令 100 次 | 无 hilog 溢出导致的永久 pending；无 `CjRuntime`/`ArkWeb` abort；进程可正常 `aa force-stop` |

> 第 9 项脚本本身会做流式 hilog、装机、两轮启动、mock rport、断言计数与证据落盘，
> 但它要求 **Windows 宿主 + hdc + 真机签名**，在 Linux/CPU 机器上不能代替；本清单的其余项用于
> 脚本未覆盖的交互（多窗口、声明式对话框、权限边界）。

## 2. 发布前收口

- [ ] 上述 1–8 项按轮次记录到发布 PR/进度记录；至少贴出关键 hilog 行（脱敏）。
- [ ] 第 9 项有最新 `dist/e2e-evidence/windows-ohos-capabilities.json`，并在总结里写清「真机已跑」。
- [ ] `docs/鸿蒙ArkWeb接入踩坑.md` 如有新坑，同轮补条目；`AGENTS.md` §4 同步速查。
- [ ] 若某项因设备/权限不可验，**如实写未验与原因**，不得写成通过。

## 3. 已知不可用/限制（回归时不要误判成 bug）

- 鸿蒙纯仓颉进程没有 ArkTS VM，不能直接建 `JSRuntime` 调 `@ohos.usbManager.serial` 等 NAPI 模块；
  串口目前如实降级，要系统能力需混合工程/ArkTS 宿主。
- `Clipboard` 读取受系统权限限制（`SYSTEM_BASIC`/`user_grant` 签权问题见踩坑文档 §10.16）；写可用。
- 纯仓颉 hap 不能读取「别人授权的文件」（`FileIo.open(uri)` 报 13900012），等待官方绑定；
  不要为绕过它声明系统权限，否则工程可能装不上。
- 窗口尺寸默认随系统（2in1 桌面形态），不要为了「看起来固定」在 `onWindowStageCreate` 强行
  `resize/moveWindowTo`；需要固定尺寸时才显式改。

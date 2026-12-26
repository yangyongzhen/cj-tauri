<div align="center">

# cj-tauri · Tauri, in Cangjie

**English** · [**简体中文**](./README.zh-CN.md)

**A hybrid desktop-app framework in the Cangjie language — statically compiled Cangjie backend + system WebView frontend.**
Write pages in Web, logic in Cangjie: one IPC bridge joins both sides behind four whitelist gates
(commands / events / paths / egress), with 14 official plugins and dozens of runnable examples.

<p>
  <a href="https://atomgit.com/qq8864/cj-tauri"><img alt="AtomGit Stars" src="https://atomgit.com/qq8864/cj-tauri/star/badge.svg" height="24"></a>
  <a href="https://yangyongzhen.github.io/cj-tauri/"><img alt="Website" src="https://img.shields.io/badge/website-on-device%20screenshots-blue" height="24"></a>
  <img alt="QQ group" src="https://img.shields.io/badge/QQ_group-92381027-eb1923" height="24">
</p>

[![Platform](https://img.shields.io/badge/platform-Windows%20%7C%20Linux%20%7C%20HarmonyOS%20PC-blue)](#examples)
[![Cangjie](https://img.shields.io/badge/SDK-1.2.1%2B-ff69b4)](https://cangjie-lang.cn)
[![License](https://img.shields.io/badge/license-MIT-green)](./LICENSE)

[Environment setup](#environment-setup) · [Quick start](#quick-start) · [Showcase](#showcase) ·
[Why cj-tauri](#why-cj-tauri) · [Examples](#examples) · [Docs](#documentation)

</div>

## Environment setup

Read **[使用文档 §2 环境准备](docs/使用文档.md#2-环境准备)** first — it has download links, install layout, platform packages, verification commands and a symptom table.

- Cangjie SDK **1.2.1 or later** with matching stdx **1.2.1.1** (mixing toolchain generations compiles and then crashes on startup; SDK 1.2.0-built artifacts can crash on other systems).
- Windows: mingw-w64 gcc + WebView2 Runtime (bundled with Win11). Linux: `gcc`, `pkg-config`, `libwebkit2gtk-4.1-dev`, `libgtk-3-dev`. HarmonyOS PC: DevEco Studio 6.1 (Cangjie plugin + signing) and `hdc`, plus `CANGJIE_STDX_OHOS` per the guide.
- Node.js >= 18 for `npx cj-tauri`.

After installing, run the self-check (it reports missing pieces, copy-paste fixes and a link back to the setup guide):

```bash
npx cj-tauri doctor --fix
```

## Quick start

Two real onboarding paths (the ready-made executables in [Showcase](#showcase) are example artifacts, not a setup option).

### 1. npx / npm — create and run your app (recommended)

```bash
npx cj-tauri create myapp
cd myapp && npx cj-tauri dev
```

`npx cj-tauri` works without a global install (`npm i -g cj-tauri` is optional). Templates: default `app` (inline HTML), `--template vue|react` (Vite), `--template ohos` (HarmonyOS PC unified project). Commands: `create / sync / dev / build / run / check / info / doctor`.

HarmonyOS PC shares the same business code; `sync ohos` derives `targets/ohos`, and the build entry is its `build-hap.sh` (not in the project root):

```bash
npx cj-tauri create myohos --template ohos --bundle com.example.myohos --label "My App"
cd myohos && npx cj-tauri sync ohos
export CANGJIE_STDX_OHOS=<HarmonyOS stdx>/linux_ohos_aarch64_cjnative/dynamic/stdx
cd targets/ohos && npx cj-tauri run
```

### 2. Build from source (framework work / contributions)

```bash
git clone https://atomgit.com/qq8864/cj-tauri.git && cd cj-tauri
native/build_win.bat              # Linux: native/build_linux.sh
cli\cj-tauri.bat create myapp     # Linux / Git Bash: cli/cj-tauri.sh
cd myapp && ..\cli\cj-tauri.bat dev
```

Source builds read `${CANGJIE_STDX}` from `cjpm.toml` — point it at the matching stdx layer (`static/stdx` or `dynamic/stdx` per link mode; see the [setup guide](docs/使用文档.md#2-环境准备)).

![cj-tauri hello example](docs/images/cj_tauri.png)

*The hello example: dark card UI, invoke on click, live events pushed from the Cangjie backend.*

## Showcase

Ten ready-made single-file Windows executables ship with releases — this is a **showcase of example apps**, not a getting-started option. Sizes are measured (4.7–32.8 MB; no bundled runtime, double-click to run); verification details in [docs/分发形态实测.md](docs/分发形态实测.md) (`bash scripts/dist-report.sh`).

**Live on Huawei AppGallery**: apps built with cj-tauri — 形近字辨析 (visually similar character discrimination), 识字乐园 (literacy learning), 小学生英语打字练习 (primary-school English typing practice), 小学生古诗词打字练习 (primary-school classical-poetry typing practice) and more — are already published on Huawei AppGallery.

| Example | What it is |
|---|---|
| [ai-chat.exe](examples/ai-chat/dist-single/ai-chat.exe) (25.3 MB) | AI chat client: multi-provider streaming Markdown + local Agent mode; nine model web versions embedded in one window |
| [cj-link.exe](examples/cj-link/dist-single/cj-link.exe) (5.6 MB) | Serial + TCP/UDP combined debug assistant |
| [modbus-poll.exe](examples/modbus-poll/dist-single/modbus-poll.exe) (5.7 MB) | Modbus TCP/RTU debugging tool |
| [serial-waveform.exe](examples/serial-waveform/dist-single/serial-waveform.exe) (4.7 MB) | Real-time serial waveform scope |
| [markdown-notes.exe](examples/markdown-notes/dist-single/markdown-notes.exe) (5.0 MB) | Markdown notes: file tree / editor / live preview |
| [leetcode-gui.exe](examples/leetcode-gui/dist-single/leetcode-gui.exe) (9.9 MB) | Desktop practice tool; the judge is `cjc` itself |
| [music.exe](examples/music/dist-single/music.exe) (9.7 MB) | Music player: charts / playlists / favorites + synced lyrics |
| [movie.exe](examples/movie/dist-single/movie.exe) (9.6 MB) | Movie browsing (third-party public APIs; study/research only) |
| [typing-poem.exe](examples/typing-poem/dist-single/typing-poem.exe) (5.7 MB) | Chinese-poem typing practice for kids (three.js 3D cards) |
| [cjnote.exe](examples/cjnote/dist-single/cjnote.exe) (32.8 MB) | AI-native Markdown notes with an embedded `cjh` AI backend |

## Why cj-tauri

**Cangjie-native, HarmonyOS-first**: the backend core (window management, system calls, IPC, command dispatch) is written in Cangjie and statically compiled — no Rust core, no NAPI bridge layer; the HarmonyOS PC ArkWeb host also lives in Cangjie ([与Tauri的差异](docs/与Tauri的差异.md)).

- **Three hosts on real hardware**: Windows (WebView2), Linux (WebKitGTK), HarmonyOS PC (ArkWeb, 2in1) share IPC, capability model and async command dispatch; platform differences stay in `@When` and `native/platforms/*`.
- **Capability security**: default-deny commands/events, named permission sets, path scopes (`deny` first; `..` and symlinks resolved), host egress allow-lists, and a runtime allow-list that accepts concrete values only.
- **14 official plugins**: `fs`, `dialog`, `shell`, `serial`, `store`, `clipboard`, `notification`, `menu`, `mqtt`, `redis`, `log`, `http`, `ws`, `sqlite`.
- **Practical CLI and packaging**: manifest-driven unified projects, `sync`/`check` drift detection, prebuilt CLI executables, `--manifest` single-file packaging, GCC-LTO static-archive handling and PE `.pdata` post-fix.
- **Verifiable end to end**: stderr evidence, page self-checks reporting back through the bridge, static gates and real-device E2E.

## Security model: claims you can check

Every row maps to a test case under `src/tests/` — rerun with `bash scripts/test.sh` (**357 tests, all green**); design details in [安全模型](docs/安全模型.md).

| Threat | Defence | Assertions |
|---|---|---|
| Unauthorized / unregistered command | capability manifest default-deny; implemented + registered + allowed | `testHubRejectsCommandNotAllowed`, `testHubRejectsUnregisteredCommand` |
| Undeclared events / inert permission sets | same whitelist; declaring a set is not granting it | `testEmitRequiresDeclaredEvent`, `testPermissionSetWithoutProviderIsInert` |
| Path traversal / out-of-scope I/O | `scope.cj`: deny before allow, lexical fold + canonicalization | `scope_test.cj` |
| Page-controlled egress (SSRF) | http/ws host allow-list; nothing declared = deny all | `plugin_http_test.cj` |
| Slow command / silent failures | async worker dispatch; rejections and exceptions return + stderr line | `testDispatchReturnsBeforeSlowCommandFinishes`, `testHubReportsUnexpectedException` |
| Runtime allow-list wildcard abuse | registry accepts concrete values only | `testRuntimeAllowExtendsManifestScope` |

## Examples

30+ runnable examples live under [`examples/`](examples) (Windows / Linux), with 4 HarmonyOS PC projects under `examples/ohos*` and 3 templates (`app`, `app-vue`, `app-react`). Each example has its own README, self-check and evidence; screenshots are on the [website](https://yangyongzhen.github.io/cj-tauri/).

- **Tools & apps**: [ai-chat](examples/ai-chat), [cjnote](examples/cjnote), [markdown-notes](examples/markdown-notes), [music](examples/music), [movie](examples/movie), [http-client](examples/http-client), [sqlite-browser](examples/sqlite-browser), [leetcode-gui](examples/leetcode-gui), [dicing-simulator](examples/dicing-simulator), [typing-poem](examples/typing-poem), [typing-english](examples/typing-english), [modbus-poll](examples/modbus-poll), [mqtt-client](examples/mqtt-client), [redis-client](examples/redis-client), [cj-link](examples/cj-link), [serial-assistant](examples/serial-assistant), [serial-waveform](examples/serial-waveform), [clipboard-history](examples/clipboard-history), [ionic-components](examples/ionic-components), [cookie-export](examples/cookie-export)
- **Framework & plugin demos**: [hello](examples/hello), [hello-world](examples/hello-world), [todo_check](examples/todo_check), [vue_todo](examples/vue_todo), [plugin-fs](examples/plugin-fs), [plugin-dialog](examples/plugin-dialog), [plugin-shell](examples/plugin-shell), [plugin-serial](examples/plugin-serial), [menu](examples/menu), [ipc-bench](examples/ipc-bench), [ipc-coalesce](examples/ipc-coalesce), [multi-window](examples/multi-window)
- **HarmonyOS PC**: [ohos-music](examples/ohos/ohos-music), [ohos-movie](examples/ohos/ohos-movie), [ohos-capabilities](examples/ohos/ohos-capabilities)
- **Ecosystem**: [cjnote](https://atomgit.com/qq8864/cjnote), [cjh](https://atomgit.com/qq8864/cjh)

## Architecture

![cj-tauri architecture](docs/images/architecture-multiplatform.png)

- **One business codebase, per-platform skeletons**: a `cj-tauri.toml` manifest + static Cangjie business package (`src/`) + `assets/`; `cj-tauri sync` derives `targets/desktop` and `targets/ohos`; the business package is wired by path, never copied.
- **Layered bridge**: injected front-end bridge (`window.__CJ_TAURI__.invoke/listen/emit`) → `IpcHub` (async dispatch, label routing) → capability model → built-in/plugin commands → host implementations (WebKitGTK / WebView2 / ArkWeb in Cangjie) → shared C bridge core.
- **Manifest fields**: `[app] icon`, `[app] versionCode` (derived from `version` by default, or explicit), `[ohos] permissions`, `[links]`; `sync ohos` preserves an existing `build-profile.json5` signing config.
- **Read before changing internals**: [源码结构](docs/源码结构.md) and [设计决策记录](docs/设计决策记录.md).

## Documentation

| Area | Docs |
|---|---|
| Getting started | [使用文档](docs/使用文档.md) · [前端入门教程](docs/前端入门教程.md) · [hello-world 入门教程](docs/hello-world-入门教程.md) · [插件体系教程](docs/插件体系教程.md) · [插件开发实战：电量插件](docs/实战-自定义插件读取设备电量.md) |
| Design & security | [安全模型](docs/安全模型.md) · [与 Tauri 的差异](docs/与Tauri的差异.md) · [平台能力矩阵](docs/平台能力矩阵.md) · [需求追踪](docs/需求追踪.md) · [IPC 通信机制](docs/IPC-通信机制.md) |
| Packaging & internals | [分发形态实测](docs/分发形态实测.md) · [源码结构](docs/源码结构.md) · [设计决策记录](docs/设计决策记录.md) |
| Project | [CHANGELOG](CHANGELOG.md) · [AGENTS](AGENTS.md) · [CONTRIBUTING](CONTRIBUTING.md) · [README.OpenSource](README.OpenSource) · [skills](skills/README.md) |

## AI-assisted development (AtomCode skills)

Five skills package the workflows and field-tested pitfalls: `cj-tauri-env`, `cj-tauri-app-dev`, `cj-tauri-verify`, `cj-tauri-troubleshoot`, `cj-tauri-contribute`. See [skills/README.md](skills/README.md).

```bash
atomcode plugin marketplace add https://atomgit.com/qq8864/cj-tauri.git
atomcode plugin install cj-tauri-skills@cj-tauri-skills
```

## Status & roadmap

- ✅ Three hosts verified on real hardware: Windows (WebView2), Linux (WebKitGTK), HarmonyOS PC (ArkWeb, 2in1).
- ✅ Engineering: **357 unit tests + 26 CLI tests**, SDK-free static gates, automated release assets/checksums, Windows single-file exe smoke test, unattended example self-checks.
- ✅ HarmonyOS PC: unified manifest projects, multi-window label routing, menu and app-side dialog overlay verified; host capabilities remain limited and are reported honestly (only menu bit enabled; serial degraded; clipboard read permission-blocked).
- ✅ Prebuilt CLI executables and single-file Windows packaging are published via npm and GitHub Releases.
- 🔜 More HarmonyOS host capabilities, macOS WebView, additional official plugins.

## Repos & license

Same source is hosted on AtomGit and GitHub:

```bash
git clone https://atomgit.com/qq8864/cj-tauri.git          # AtomGit (direct in CN)
git clone https://github.com/yangyongzhen/cj-tauri.git     # GitHub
```

[MIT](LICENSE) © 2026 yangyongzhen

# cj-tauri

**Tauri, in Cangjie** — build hybrid desktop apps with a statically compiled
[Cangjie language](https://cangjie-lang.cn) backend and a system WebView frontend (HTML/CSS/JS).
No Rust core, no bundled Chromium: Windows uses WebView2, Linux uses WebKitGTK, and HarmonyOS PC
uses ArkWeb. The same Cangjie business code, command layer and capability checks run on all three.

- Repository / source / issues: <https://atomgit.com/qq8864/cj-tauri>
- Documentation: [usage guide](https://atomgit.com/qq8864/cj-tauri/blob/main/docs/使用文档.md) ·
  [changelog](https://atomgit.com/qq8864/cj-tauri/blob/main/CHANGELOG.md) ·
  [website](https://yangyongzhen.github.io/cj-tauri/)
- Current package version: **2.4.11**
- Verified on real hardware: **Windows (WebView2)**, **Linux (WebKitGTK)** and
  **HarmonyOS PC (ArkWeb, 2in1 desktop)**. Host feature coverage on HarmonyOS is still narrower
  than on desktop — see [Platform status](#platform-status).

## What this package is

`cj-tauri` is the scaffold CLI plus the framework sources, native bridge, official plugins,
project templates and prebuilt CLI binaries. The **Cangjie SDK 1.2.1 or later is required to
compile your app's backend** — SDK 1.2.0 has a toolchain bug that makes packaged exes crash on other
systems; the CLI itself runs from a bundled prebuilt executable when one is present.

- **One unified project**: a `cj-tauri.toml` manifest, one Cangjie business package (`src/`), and
  `assets/` (page + capability manifests). `cj-tauri sync` derives target skeletons under
  `targets/desktop` and `targets/ohos`; the business code is never copied.
- **Bidirectional IPC bridge**: `invoke` / `resolve` / emitted events between WebView and Cangjie.
- **Capability security model**: default-deny command/event allowlists, named permission sets,
  path scopes (`deny` before `allow`, `..` and symlinks resolved), host egress allowlists, and a
  runtime allow-list that accepts concrete values only. Commands dispatch asynchronously onto
  worker threads; slow commands do not block the UI.
- **14 official plugins**: `fs`, `dialog`, `shell`, `serial`, `store`, `clipboard`, `notification`,
  `menu`, `mqtt`, `redis`, `log`, `http`, `ws`, `sqlite`.
- **30 runnable example projects** in the repository (plus 4 HarmonyOS PC projects under
  `examples/ohos*` and 3 scaffold templates). Each example ships an unattended self-check; the
  repository includes ten ready-made Windows single-file example `.exe`s.
- **Current test suite**: 357 framework unit tests, 26 CLI tests, 263 native C bridge self-check
  assertions, plus scenario/E2E checks. See `scripts/test.sh` and `scripts/check-static.sh`.

## Requirements

| Component | Requirement |
|---|---|
| Node.js | >= 18 (runs the `cj-tauri` npm wrapper) |
| Cangjie SDK | **1.2.1 or later is required** (verified with 1.2.1; packages built with SDK 1.2.0 crash on other systems). Set `CANGJIE_HOME` (or install in a probed default location). |
| stdx | Use the stdx release matching your SDK generation — verified pair: **SDK 1.2.1 + stdx 1.2.1.1**. A mismatched pair can build and then crash at startup. |
| Windows build | MinGW-w64 `gcc` (for the C bridge) and the WebView2 Runtime (included with Windows 11). |
| Linux build | `gcc`, `pkg-config`, `libwebkit2gtk-4.1-dev`, `libgtk-3-dev` (Debian/Ubuntu packages). |
| HarmonyOS build | DevEco Studio 6.1 with the Cangjie plugin, signing configured, and `hdc` device access. |

The npm package bundles **prebuilt static CLI executables** for `linux-x64` and `win32-x64`
(`prebuilt/<platform>/cj-tauri[.exe]`, built with Cangjie SDK 1.2.1 + stdx 1.2.1.1). They let you
run the CLI itself without an SDK; compiling your own app still needs the SDK. If a prebuilt binary
is unavailable, the launcher falls back to a cached one-time source build.

### Environment variables

| Variable | Purpose |
|---|---|
| `CANGJIE_HOME` | Cangjie SDK root. Auto-probed in common locations when unset. |
| `CANGJIE_STDX` | stdx directory used by framework/project `cjpm.toml` files. Use the static layer for regular builds; the default static build needs the `static/stdx` directory. |
| `CJ_TAURI_ROOT` | Framework repository root when the CLI cannot locate it (e.g. running outside a project or from a source checkout). |
| `CANGJIE_STDX_OHOS` | HarmonyOS build of stdx dynamic libraries (used by `build-hap.sh`). |
| `CJ_TAURI_VERBOSE=1` | Print which prebuilt/cached CLI the npm wrapper selected. |

Run the self-check first: `npx cj-tauri doctor --fix` (validates SDK 1.2.1+/paired stdx 1.2.1.1 and prints copy-paste fixes).

## Quick start

```bash
npx cj-tauri --version          # works without the SDK (uses bundled prebuilt CLI)
npx cj-tauri doctor --fix       # checks SDK 1.2.1+ / stdx 1.2.1.1 / cjpm / C bridge, prints fixes

npx cj-tauri create myapp --template app     # inline HTML, zero Node; default template
cd myapp
npx cj-tauri sync                            # derive targets/ skeletons from cj-tauri.toml
npx cj-tauri dev                             # build C bridge + cjpm build + open the window
```

Other templates:

```bash
npx cj-tauri create myapp-vue --template vue       # Vue 3 + Vite (assets/ui/)
npx cj-tauri create myapp-react --template react   # React 18 + Vite
npx cj-tauri create myohos --template ohos         # HarmonyOS PC (same business code + targets/ohos)
cd myohos
npx cj-tauri sync ohos
cd targets/ohos && bash build-hap.sh --install      # build hap + install + launch (hdc)
```

Install globally if you prefer a persistent command: `npm i -g cj-tauri`.

## CLI commands

| Command | What it does |
|---|---|
| `create <name> [--template app\|vue\|react\|ohos]` | Generate the unified project (manifest + `src/` + `assets/`). `--bundle` / `--label` apply to `ohos`; others derive from the name. |
| `sync [desktop\|ohos]` | Derive `targets/` skeletons from `cj-tauri.toml` (idempotent; both ends by default). |
| `dev` | Build the C bridge + `cjpm build` + open the window; Vue/React templates take over their Vite dev server. |
| `build` | Build the C bridge + `cjpm build`; HarmonyOS uses `bash build-hap.sh` under `targets/ohos`. |
| `run` | Run the built artifact; on HarmonyOS, `bash build-hap.sh --install`. |
| `check` | Validate the manifest and assets, detect skeleton drift, run the three-way plugin/capability check. |
| `info [--json]` | Environment + plugin inventory; `--json` prints the machine-readable manifest. |
| `doctor [--fix]` | Per-line environment diagnosis (SDK 1.2.1+ / paired stdx 1.2.1.1 / toolchains); `--fix` lists copy-paste fixes and locates a usable stdx candidate. |
| `help` | Usage. |

## Unified project layout

```
myapp/
├── cj-tauri.toml            # manifest — single source of truth
├── cjpm.toml                # business package (static library; skeletons reference it by path)
├── src/main.cj              # business assembly point build(): AppSpec
├── assets/
│   ├── ui/index.html        # frontend page
│   └── capabilities/        # capability allowlist JSON
└── targets/                 # generated by `cj-tauri sync` (don't hand-edit; `check` reports drift)
    ├── desktop/             # desktop executable
    └── ohos/                # HarmonyOS hap project (DevEco + build-hap.sh)
```

Manifest fields include `[app]` (`id`, `name`, `version`, `package`, optional `icon`, and optional
`versionCode` / alias `version_code` for the HarmonyOS `AppScope/app.json5`), `[[windows]]`,
`[assets]` (`root`, `page`), `[capabilities]` (`dir`), `[links]` (`desktop-linux`,
`desktop-windows`, `ohos` link options), and `[ohos] permissions` (`[]` = no permission declared;
omitted = template default). `[app] versionCode` overrides the default derived from `version` as
`major*1000000 + minor*10000 + patch*100` (1.0.0 → 1000000, 1.0.1 → 1000100), so `sync` and
`check` share the same value instead of resetting manual increments. `[app] icon` points to a
directory with `background.png`, `foreground.png` and `startIcon.png`, copied into the HarmonyOS
skeleton by `sync ohos`; `sync ohos` also preserves an existing `targets/ohos/build-profile.json5`
(signing configs are machine-local and never overwritten by the template).

## Single-file Windows packaging

For unified projects, use the manifest mode of either packer:

```bash
# On Windows (Git Bash/MSYS):
bash scripts/pack-win-single.sh --manifest <project-root> [output-dir]

# On Linux (cross-compile Windows exe; needs mingw-w64 + Windows stdx static layer):
bash scripts/winbuild.sh --manifest <project-root> [output-dir]
```

`--manifest` reads `cj-tauri.toml` and generates a thin launcher package that depends on the
business package by `path`; it does not copy/rename business source and does not require
`src/packed_assets.cj` stubs. Pages and capability manifests are embedded as base64. Existing
old-form examples still use the positional mode and their `src/packed_assets.cj` stubs.

`[links] desktop-windows` or `CJ_SINGLE_LINK_OPTION` may reference GCC-LTO static `.a` archives
(containing `__gnu_lto_slim`). The packers automatically convert them to machine-code objects via
`gcc -O2 -r -nostdlib --whole-archive`, then run the PE `.pdata`/directory post-fix
(`scripts/lib/fix_pe_pdata.c`) after linking. Plain `.a` archives are left untouched.

## Platform status

- **Windows (WebView2)** and **Linux (WebKitGTK)**: real-hardware verified; host capabilities
  include native menus, tray, file drop, global hotkeys, dialogs and clipboard plugins.
- **HarmonyOS PC (ArkWeb, 2in1)**: host implemented on the Cangjie side (no C bridge), verified on
  a device for page load, IPC round-trips, multi-window label routing, menu capability and
  app-side declarative dialogs. HarmonyOS host capability coverage is intentionally reported bit
  by bit: only the menu bit is enabled; dialogs/clipboard are plugin commands, not host bits.
  Clipboard write is verified; read is blocked by system permission requirements. Serial on
  HarmonyOS is currently a degraded backend (no usable USB-serial driver path on the tested
  device; ArkTS/Napi interop is not available in pure Cangjie processes). See the documentation
  for the per-feature matrix.
- **macOS**: not supported/tested in this release.

## Current release notes (2.4.11)

- **2.4.11** — docs/UX polish: slimmer root READMEs with a top-level environment setup link and
  desktop / HarmonyOS PC split setup checklist in the usage guide; compact AGENTS contract and
  refreshed skills; `doctor --fix` points to the setup guide and treats a missing runtime library
  as WARN; Huawei AppGallery published apps noted; HarmonyOS skeleton closes the Ability via
  `terminateSelf()` after `quit()`.
- **2.4.10** — issue #18/#19 fixes: `[app] versionCode` / `version_code` explicit override plus
  default derived from `version` (`major*1000000 + minor*10000 + patch*100`; 1.0.1 → 1000100), and
  `sync ohos` now preserves an existing `targets/ohos/build-profile.json5` signing config; adds
  `cj-tauri doctor --fix` strict SDK 1.2.1+ / paired stdx 1.2.1.1 validation; automated release
  assets/checksums and Windows single-file smoke; `typing-poem` / `typing-english` moved to the
  unified manifest form.
- **2.4.9** — refreshed this npm README (package page) to the 2.4.x feature set, current
  requirements and platform status. No runtime API changes in this patch.
- **2.4.8** — manifest `[app] icon` and `[ohos] permissions`; `--manifest` single-file packaging
  for unified projects; automatic GCC-LTO `.a` conversion + PE `.pdata` post-fix in the packers;
  new dual-spindle 12-inch dicing simulator example (`examples/dicing-simulator`, Y1 right / Y2
  left, Z ≈ 22 mm touch height) and its fixes; website carousel expanded with `dds-inspector` and
  `hanzi-game` ecosystem case screenshots.
- **2.4.7** — prebuilt CLI rebuilt with Cangjie SDK 1.2.1 and stdx 1.2.1.1 (2.4.0-era binaries
  could crash on some Windows systems).
- **2.4.4–2.4.6** — prebuilt `linux-x64` + `win32-x64` static CLI binaries in the npm package;
  runner pinned to Ubuntu 22.04 for broader glibc compatibility; PE strip fallback fixed.
- **2.4.0–2.4.3** — `app.dataDir()`, `app.readAssetBytes()` / `AssetResolver.readBytes` for
  binary assets on desktop and HarmonyOS; CLI diagnostics (`info` WebView2Loader check, stdx
  path resolution, `create --help` no longer creates a directory); `sign --login/--auto` fixes and
  OpenSSL DLL distribution; prebuilt CLI packaging added.

For full history see the [CHANGELOG](https://atomgit.com/qq8864/cj-tauri/blob/main/CHANGELOG.md).

## License

[MIT](https://atomgit.com/qq8864/cj-tauri/blob/main/LICENSE) © 2026 yangyongzhen

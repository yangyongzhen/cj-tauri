/**
 * cj-tauri CLI：环境自检（doctor）
 *
 * 为什么要有它：`info` 打印的是「解析结果」（路径是什么），能用但看不出「这条到底算不算过」——
 * 每条都只是一行文本，人得自己对照 skill 里的判据。doctor 反过来：**每条检查自带结论**，
 * 失败的给出下一步该干什么，让用户拿到包第一件事不用读文档。
 *
 * 判据与坑（与 skills/cj-tauri-env 同口径，两处必须一起改）：
 *   - 判「命令可用」一律以**命令自身退出码**为准，不能用 `command -v`：
 *     cjc / cjpm 本身是仓颉程序，二进制在 PATH 里但没设 LD_LIBRARY_PATH 时
 *     照样加载不了运行时——stdout 空、exit=127，而路径查得到。
 *   - Linux 上仓颉运行时 .so **不查 PATH**，只设 PATH 的表现是「找不到 libcangjie-runtime.so」。
 *   - **Cangjie SDK 必须 1.2.1 及以上**：1.2.0 打包的 exe 到其他系统会崩溃（2.4.7 换 1.2.1 重打）。
 *   - stdx 需与 SDK 同代配套（已验证 1.2.1 ↔ 1.2.1.1），`CANGJIE_STDX` 必须指
 *     `<stdx>/<三元组>/static/stdx` 或 `dynamic/stdx`（按链接形态：常规静态产物 static/stdx，
 *     `--dynamic-std` / 需要动态库时 dynamic/stdx）；指到包根也能过 create，要到新工程里
 *     cjpm build 才报 dependency info is missing。
 */
package cli

import std.fs.*
import std.process.*
import std.time.*
import std.collection.*

/** 一条检查的结论：ok / warn / fail（只有 fail 影响退出码） */
enum CheckLevel {
    | Ok
    | Warn
    | Fail
}

/** doctor 的自检结果统计 */
class DoctorReport {
    var okCount = 0
    var warnCount = 0
    var failCount = 0
    let fixes = ArrayList<String>()

    func addFix(cmd: String): Unit {
        if (cmd.size == 0) {
            return
        }
        for (x in this.fixes) {
            if (x == cmd) {
                return
            }
        }
        this.fixes.add(cmd)
    }

    func record(level: CheckLevel): Unit {
        match (level) {
            case Ok => this.okCount++
            case Warn => this.warnCount++
            case Fail => this.failCount++
        }
    }
}

/**
 * 打印一行检查结论并计入统计：`  ok    项目名 : 说明`；失败时另起一行给「怎么办」。
 * 计数与打印绑在一起，避免「打了 ok 却没记账」这类统计与输出不一致的假象
 * （第一版就是各调用点手写 record，结果 ok 行全没计数，汇总报成 0 项通过）。
 */
func doctorLine(rep: DoctorReport, level: CheckLevel, label: String, detail: String, hint: String): Unit {
    rep.record(level)
    let tag = match (level) {
        case Ok => "ok  "
        case Warn => "warn"
        case Fail => "FAIL"
    }
    println("  ${tag}  ${label} : ${detail}")
    if (hint.size > 0) {
        println("          → ${hint}")
    }
}

/** 跑一条命令取 (退出码, 首行非空 stdout)，命令不存在时返回 (-1, "") */
func doctorProbe(exe: String, argv: Array<String>): (Int64, String) {
    try {
        // executeWithOutput 的 stdout 是 Array<UInt8>，按 UTF-8 解回字符串再按行取首行
        let (code, rawOut, _) = executeWithOutput(exe, argv)
        for (line in String.fromUtf8(rawOut).split("\n")) {
            let t = trimAscii(line)
            if (t.size > 0) {
                return (code, t)
            }
        }
        return (code, "")
    } catch (e: Exception) {
        let _ = e
        return (-1, "")
    }
}

/**
 * 环境自检逐行输出。返回 0 = 必需项全过（warn 不算失败）；1 = 有必需项失败。
 *
 * 必需项：cjc、cjpm、stdx、框架根、C 桥；其余是 warn（如项目不在、产物未构建、
 * Windows 的 WebView2 提示）——那些是「还没到那一步」，不是环境坏。
 */
func cmdDoctor(fixMode: Bool): Int64 {
    let rep = DoctorReport()
    println("cj-tauri doctor — 环境自检（CLI ${cliVersion()}）")
    if (fixMode) {
        println("（--fix：只定位本机可用项并汇总可复制的修复命令，不擅自修改 shell / 系统包）")
    }
    println("")

    // ---- 基本环境 ----
    doctorLine(rep, CheckLevel.Ok, "宿主平台", "${hostOsName()} (${hostTriple()})", "")
    doctorLine(rep, CheckLevel.Ok, "工作目录", currentDir(), "")

    // ---- 仓颉 SDK ----
    let home = resolveCangjieHome()
    match (home) {
        case Some(h) =>
            doctorLine(rep, CheckLevel.Ok, "CANGJIE_HOME", h, "")
        case None =>
            doctorLine(rep, CheckLevel.Fail, "CANGJIE_HOME", "未找到",
                "设置 CANGJIE_HOME，或把 SDK 的 bin 加进 PATH（doctor 从 cjc 反推）；要求 Cangjie SDK " +
                "${minSdkVersionText()} 及以上 + stdx ${minStdxVersionText()}（配套）；下载：${sdkDownloadHint()}")
    }

    let (cjcCode, cjcVer) = doctorProbe("cjc", ["-v"])
    let cjcParts = firstVersionParts(cjcVer)
    if (cjcCode == 0) {
        if (sdkVersionSupported(cjcVer)) {
            doctorLine(rep, CheckLevel.Ok, "cjc", cjcVer, "")
        } else {
            let shown = if (cjcParts.size > 0) { versionText(cjcParts) } else { "无法解析版本" }
            let hint = "本项目要求 Cangjie SDK ${minSdkVersionText()} 及以上；1.2.0 打包的 exe 到其他系统会崩溃。" +
                "请升级 SDK 并把新版本 bin 加进 PATH；下载：${sdkDownloadHint()}"
            rep.addFix("升级 Cangjie SDK 到 ${minSdkVersionText()} 及以上（当前 ${shown}）；下载：${sdkDownloadHint()}")
            doctorLine(rep, CheckLevel.Fail, "cjc", "${cjcVer} [版本 ${shown} 低于 ${minSdkVersionText()}]", hint)
        }
    } else {
        // 退出码 127 = 二进制在 PATH 里但运行时加载不了（Linux 上就是 LD_LIBRARY_PATH 没设）
        let why = if (cjcCode == 127) {
            "在 PATH 里但运行不了（exit=127，通常是 LD_LIBRARY_PATH 缺仓颉运行时）"
        } else {
            "不可用（exit=${cjcCode}）"
        }
        doctorLine(rep, CheckLevel.Fail, "cjc", why,
            "把 SDK 的 bin 加进 PATH；Linux 另需把 runtime/lib/<平台> 加进 LD_LIBRARY_PATH；" +
            "要求 Cangjie SDK ${minSdkVersionText()} 及以上（下载：${sdkDownloadHint()}）")
    }

    let (cjpmCode, cjpmVer) = doctorProbe("cjpm", ["-v"])
    if (cjpmCode == 0) {
        doctorLine(rep, CheckLevel.Ok, "cjpm", cjpmVer, "")
    } else {
        doctorLine(rep, CheckLevel.Fail, "cjpm", "不可用（exit=${cjpmCode}）",
            "把 SDK 的 tools/bin 加进 PATH（cjpm 还需要 tools/lib 与运行时）")
    }

    match (home) {
        case Some(h) =>
            match (findRuntimeLibDir(h)) {
                case Some(rt) =>
                    // Linux 上「目录存在」不等于「已设进环境」——见文件头判据
                    if (hostIsWindows()) {
                        doctorLine(rep, CheckLevel.Ok, "仓颉运行时", rt, "")
                    } else {
                        let ld = envOr("LD_LIBRARY_PATH", "")
                        if (ld.contains(rt)) {
                            doctorLine(rep, CheckLevel.Ok, "仓颉运行时", "${rt} [已进 LD_LIBRARY_PATH]", "")
                        } else {
                                        doctorLine(rep, CheckLevel.Warn, "仓颉运行时",
                                "${rt} [不在 LD_LIBRARY_PATH]",
                                "export LD_LIBRARY_PATH=\"${rt}:${'$'}LD_LIBRARY_PATH\"（CLI 自身会把子进程补上，手敲 cjc 才需要）")
                        }
                    }
                case None =>
                    doctorLine(rep, missingRuntimeCheckLevel(), "仓颉运行时",
                        "在 SDK 下未找到 runtime/lib/<平台>（libcangjie 运行时库/libcangjie*.dll 缺失）",
                        "检查 SDK 是否解压完整（runtime/lib/linux_x86_64_cjnative 等）；仅缺运行时库按 warn 提示，" +
                        "不阻塞其它自检；环境准备与下载指南：${envSetupDocLink()}")
            }
        case None => ()
    }

    // ---- 框架根 / stdx / C 桥 ----
    var fwRoot = ""
    match (resolveFrameworkRoot()) {
        case Some(fw) =>
            fwRoot = fw
            doctorLine(rep, CheckLevel.Ok, "框架根目录", fw, "")
        case None =>
            doctorLine(rep, CheckLevel.Fail, "框架根目录", "未找到",
                "在框架仓库内运行，或设置 CJ_TAURI_ROOT 指向框架根")
    }

    let projRoot = findProjectRoot()
    // 显式标注：if 两分支各自返回 Option<String> / None，不标注会让类型推断拿不到实参
    let stdx: Option<String> = if (fwRoot.size > 0) {
        resolveStdx(fwRoot, projRoot)
    } else {
        None
    }
    match (stdx) {
        case Some(s) =>
            // 指到包根 / 错层 / 错平台时目录本身也存在，但 cjpm build 会报 dependency info is missing；
            // 这里按「形态 + 版本/配套 + 真的存在 libstdx.encoding.json.*」判一次，把坑提前暴露
            let problem = stdxPathProblem(s, cjcParts)
            if (problem.size == 0) {
                let v = firstVersionParts(s)
                if (v.size > 0) {
                    doctorLine(rep, CheckLevel.Ok, "stdx", "${s} [stdx ${versionText(v)}]", "")
                } else {
                    var hint = "路径未带版本号，无法确认 ≥ stdx ${minStdxVersionText()} 且与 SDK ${minSdkVersionText()}+ 同代配套；请核对包版本"
                    let cand = findSupportedStdx(cjcParts)
                    match (cand) {
                        case Some(c) =>
                            hint += "；已定位带版本号且配套的候选：${stdxExportHint(c)}"
                            rep.addFix(stdxExportHint(c))
                        case None => ()
                    }
                    doctorLine(rep, CheckLevel.Warn, "stdx", "${s} [路径无版本号]", hint)
                }
            } else {
                var hint = "stdx 需 ${minStdxVersionText()} 且与 SDK ${minSdkVersionText()}+ 同代配套；下载：${stdxDownloadHint()}"
                let cand = findSupportedStdx(cjcParts)
                match (cand) {
                    case Some(c) =>
                        hint += "；已定位可用 stdx：${stdxExportHint(c)}"
                        rep.addFix(stdxExportHint(c))
                    case None => ()
                }
                doctorLine(rep, CheckLevel.Fail, "stdx", "${s} [${problem}]", hint)
            }
        case None =>
            var hint = "设置 CANGJIE_STDX 指向 <stdx>/<三元组>/static/stdx 或 dynamic/stdx（不是包根）；" +
                "要求 stdx ${minStdxVersionText()} 且与 SDK ${minSdkVersionText()}+ 配套；下载：${stdxDownloadHint()}"
            let cand = findSupportedStdx(cjcParts)
            match (cand) {
                case Some(c) =>
                    hint += "；已定位可用 stdx：${stdxExportHint(c)}"
                    rep.addFix(stdxExportHint(c))
                case None => ()
            }
            doctorLine(rep, CheckLevel.Fail, "stdx", "未找到", hint)
    }

    if (fwRoot.size > 0) {
        let nativeDir = joinPath(fwRoot, "native")
        let lib = joinPath(nativeDir, bridgeLibName())
        if (exists(lib)) {
            // 桥是本地产物、不入库：源码新过产物说明改了 C 桥没重建，链接期会 undefined reference
            let newestSrc = newestBridgeSource(nativeDir)
            if (newestSrc.size > 0 && FileInfo(lib).lastModificationTime < FileInfo(newestSrc).lastModificationTime) {
                doctorLine(rep, CheckLevel.Warn, "C 桥", "${lib} [比源码旧]",
                    "改了 C 桥要重建：Linux `bash native/build_linux.sh`、Windows `native\\build_win.bat`")
            } else {
                doctorLine(rep, CheckLevel.Ok, "C 桥", "${lib} [已构建]", "")
            }
        } else {
            var buildCmd = "bash native/build_linux.sh"
            if (hostIsWindows()) {
                buildCmd = "native\\build_win.bat"
            }
            rep.addFix(buildCmd)
            doctorLine(rep, CheckLevel.Fail, "C 桥", "${lib} 不存在",
                "`cj-tauri build` / `dev` 会自动构建；手敲则跑 ${buildCmd}")
        }
    }

    // ---- 项目（可选：不在项目里不算环境问题） ----
    match (projRoot) {
        case Some(proj) =>
            doctorLine(rep, CheckLevel.Ok, "项目根目录", proj, "")
            let newForm = exists(joinPath(proj, "cj-tauri.toml"))
            match (findAppBinary(proj, newForm)) {
                case Some(bin) =>
                    if (fwRoot.size > 0 && !appBinaryIsFresh(bin, fwRoot)) {
                                doctorLine(rep, CheckLevel.Warn, "可执行产物", "${bin} [比框架源码旧]",
                            "改了框架要重建应用：`cj-tauri build`（旧产物认不出新环境变量，会让 info 卡住）")
                    } else {
                        doctorLine(rep, CheckLevel.Ok, "可执行产物", bin, "")
                    }
                case None =>
                        doctorLine(rep, CheckLevel.Warn, "可执行产物", "未构建",
                            if (newForm) { "`cj-tauri sync` + `cj-tauri build`" } else { "`cj-tauri build`" })
            }
        case None =>
            doctorLine(rep, CheckLevel.Warn, "项目根目录", "当前不在 cj-tauri 项目内",
                "cd 到项目根（有 cjpm.toml 的那层）再跑 build / dev")
    }

    // ---- 图形/编译工具链（Linux WebKitGTK + gcc；Windows mingw gcc + WebView2 Runtime） ----
    if (hostIsWindows()) {
        doctorCheckWindowsGraphics(rep)
    } else {
        doctorCheckLinuxGraphics(rep)
    }

    // ---- --fix 汇总（只给可复制的安全修复命令；不擅自改 shell / 安装系统包） ----
    if (fixMode) {
        println("")
        if (rep.fixes.size == 0) {
            println("--fix：没有可自动汇总的本地修复命令；若有 FAIL，按上方 → 提示处理。")
        } else {
            println("--fix：可复制执行的修复命令（doctor 不会改父 shell / 系统包；执行后重开终端再跑 doctor）：")
            for (cmd in rep.fixes) {
                println("  ${cmd}")
            }
        }
    }

    // ---- 环境准备与下载指南（缺环境 / --fix 时给出使用文档链接） ----
    if (fixMode || rep.failCount > 0 || rep.warnCount > 0) {
        println("")
        println("环境准备与下载指南（仓库使用文档）：${envSetupDocLink()}")
    }

    // ---- 汇总 ----
    println("")
    println("检查完毕：${rep.okCount} 项通过，${rep.warnCount} 项告警，${rep.failCount} 项失败")
    if (rep.failCount > 0) {
        println("按上面每条 FAIL 的 → 提示逐条补齐；只到 warn 说明环境够跑，只是还没到那一步。")
        return 1
    }
    println("环境齐了（warn 项按需处理）。")
    return 0
}

/**
 * Linux 图形栈检查：C 桥的链接与运行都依赖 WebKitGTK / GTK3，缺 pkg-config 或开发包
 * 会在链接期（找不到 -lwebkit2gtk-4.1）或运行期（找不到 .so）炸，提前在这里暴露。
 */
func doctorCheckLinuxGraphics(rep: DoctorReport): Unit {
    let failBefore = rep.failCount
    let (pkgCode, _) = doctorProbe("pkg-config", ["--version"])
    if (pkgCode != 0) {
        doctorLine(rep, CheckLevel.Fail, "pkg-config", "不可用",
            "sudo apt-get install -y pkg-config gcc libwebkit2gtk-4.1-dev libgtk-3-dev")
    } else {
        let (wCode, wVer) = doctorProbe("pkg-config", ["--modversion", "webkit2gtk-4.1"])
        if (wCode == 0 && wVer.size > 0) {
            doctorLine(rep, CheckLevel.Ok, "webkit2gtk-4.1", wVer, "")
        } else {
            doctorLine(rep, CheckLevel.Fail, "webkit2gtk-4.1", "未找到",
                "sudo apt-get install -y libwebkit2gtk-4.1-dev（C 桥链接它）")
        }
        let (gCode, gVer) = doctorProbe("pkg-config", ["--modversion", "gtk+-3.0"])
        if (gCode == 0 && gVer.size > 0) {
            doctorLine(rep, CheckLevel.Ok, "gtk+-3.0", gVer, "")
        } else {
            doctorLine(rep, CheckLevel.Fail, "gtk+-3.0", "未找到",
                "sudo apt-get install -y libgtk-3-dev（C 桥链接它）")
        }
        let (cCode, cVer) = doctorProbe("gcc", ["--version"])
        if (cCode == 0) {
            doctorLine(rep, CheckLevel.Ok, "gcc", cVer, "")
        } else {
            doctorLine(rep, CheckLevel.Fail, "gcc", "不可用",
                "sudo apt-get install -y gcc（构建 C 桥）")
        }
    }
    if (rep.failCount > failBefore) {
        rep.addFix(linuxDepsInstallHint())
    }
}

/** Windows：构建 C 桥要 mingw-w64 gcc；运行应用要 WebView2 Runtime（Win11 自带，老系统可单独装） */
func doctorCheckWindowsGraphics(rep: DoctorReport): Unit {
    let (gccCode, gccVer) = doctorProbe("gcc", ["--version"])
    if (gccCode == 0) {
        doctorLine(rep, CheckLevel.Ok, "gcc", gccVer, "")
    } else {
        rep.addFix("安装 mingw-w64 gcc（MSYS2 或 llvm-mingw）并把 bin 加进 PATH")
        doctorLine(rep, CheckLevel.Fail, "gcc", "不可用（exit=${gccCode}）",
            "Windows 构建 C 桥需要 mingw-w64 gcc（MSYS2 或 llvm-mingw）；把 bin 加进 PATH 后重跑 doctor")
    }
    let keyPath = "HKLM\\SOFTWARE\\WOW6432Node\\Microsoft\\EdgeUpdate\\Clients\\{F3017226-FE2A-4295-8BDF-00C3A9A7E4C5}"
    let (regCode, _) = doctorProbe("reg", ["query", keyPath, "/v", "pv"])
    if (regCode == 0) {
        doctorLine(rep, CheckLevel.Ok, "WebView2", "已检测到 WebView2 Runtime", "")
    } else {
        doctorLine(rep, CheckLevel.Warn, "WebView2", "未检测到 WebView2 Runtime（或 reg 查询不可用）",
            "安装 WebView2 Evergreen Runtime：https://developer.microsoft.com/microsoft-edge/webview2/（Win11 通常自带）")
    }
}

/**
 * 框架 native/ 下最新的 C 源文件（含 core/ 与 platforms/），用于判桥产物新不新。
 * 找不到任何源文件时返回空串（调用方跳过新旧比较）。
 */
func newestBridgeSource(nativeDir: String): String {
    var newest = ""
    // FileInfo.lastModificationTime 是 DateTime（不是 epoch 整数），比较用 Option 装上一个值；
    // 带泛型实参的 None 必须写全，裸 None 推不出 Option<T> 的实参
    var newestTime: Option<DateTime> = Option<DateTime>.None
    let dirs = [joinPath(nativeDir, "core"), joinPath(joinPath(nativeDir, "platforms"), hostOsName())]
    for (d in dirs) {
        if (!exists(d)) {
            continue
        }
        for (f in Directory.readFrom(d)) {
            let name = f.name
            if (!(name.endsWith(".c") || name.endsWith(".h"))) {
                continue
            }
            let full = joinPath(d, name)
            let t = FileInfo(full).lastModificationTime
            match (newestTime) {
                case None =>
                    newestTime = Some(t)
                    newest = full
                case Some(prev) =>
                    if (t > prev) {
                        newestTime = Some(t)
                        newest = full
                    }
            }
        }
    }
    return newest
}

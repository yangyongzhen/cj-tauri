/**
 * cj-tauri doctor 的版本/路径判定与 --fix 修复命令生成（与 doctor.cj 同包）
 *
 * 口径（与 docs/使用文档.md §2、npm/README.md 同源）：
 *   - Cangjie SDK 必须 **1.2.1 及以上**：1.2.0 打包出来的 exe 到其他系统上会崩溃；
 *   - stdx 与 SDK 必须同一代配套（已验证 1.2.1 ↔ 1.2.1.1）；
 *   - CANGJIE_STDX 必须指到 `<包>/<三元组>/static/stdx` 或 `dynamic/stdx`，
 *     指到包根 / 错平台 / 缺 `libstdx.encoding.json.*` 都会在 cjpm 里报成
 *     「imports package 'stdx.encoding.json' ... not added as a dependency」（看不出真因）。
 *
 * 这里只做纯判定与命令文本生成，不直接改用户的 shell/系统环境；doctor --fix 只把
 * 可安全复制的 export/setx/安装命令汇总出来，避免擅自写 rc 文件或执行 sudo。
 */
package cli

import std.collection.*
import std.fs.*

func minSdkVersionParts(): Array<Int64> {
    return [1, 2, 1]
}

func minStdxVersionParts(): Array<Int64> {
    return [1, 2, 1, 1]
}

func minSdkVersionText(): String {
    return "1.2.1"
}

func minStdxVersionText(): String {
    return "1.2.1.1"
}

/** 从任意文本里取第一个「至少两段」的版本号（如 1.2.1 / 1.2.1.1）；找不到返回空数组 */
func firstVersionParts(text: String): Array<Int64> {
    let bytes = text.toArray()
    var i = 0
    while (i < bytes.size) {
        let b = bytes[i]
        if (b >= 0x30 && b <= 0x39) {
            let parts = ArrayList<Int64>()
            var cur: Int64 = 0
            var haveDigit = false
            var dots = 0
            while (i < bytes.size) {
                let c = bytes[i]
                if (c >= 0x30 && c <= 0x39) {
                    cur = cur * 10 + Int64(c - 0x30)
                    haveDigit = true
                    i++
                } else if (c == 0x2E && haveDigit) {
                    parts.add(cur)
                    cur = 0
                    haveDigit = false
                    dots++
                    i++
                } else {
                    break
                }
            }
            if (haveDigit) {
                parts.add(cur)
            }
            if (dots >= 1 && parts.size >= 2) {
                return parts.toArray()
            }
            continue
        }
        i++
    }
    return ArrayList<Int64>().toArray()
}

func versionText(parts: Array<Int64>): String {
    if (parts.size == 0) {
        return "?"
    }
    var s = ""
    var i = 0
    while (i < parts.size) {
        if (i > 0) {
            s += "."
        }
        s += "${parts[i]}"
        i++
    }
    return s
}

/** parts >= min（逐段数值比较，较短的一侧缺位补 0） */
func versionAtLeast(parts: Array<Int64>, min: Array<Int64>): Bool {
    if (parts.size == 0) {
        return false
    }
    var n = parts.size
    if (min.size > n) {
        n = min.size
    }
    var i = 0
    while (i < n) {
        let a = if (i < parts.size) { parts[i] } else { 0 }
        let b = if (i < min.size) { min[i] } else { 0 }
        if (a > b) {
            return true
        }
        if (a < b) {
            return false
        }
        i++
    }
    return true
}

/** SDK 版本行（cjc -v 首行）是否满足最低 1.2.1 */
func sdkVersionSupported(versionLine: String): Bool {
    return versionAtLeast(firstVersionParts(versionLine), minSdkVersionParts())
}

/** 路径形态 + 路径中可解析版本的纯判定（不碰文件系统；找不到版本号时只校验形态） */
func stdxPathShapeProblem(path: String, sdkParts: Array<Int64>): String {
    if (path.size == 0) {
        return "CANGJIE_STDX 为空"
    }
    if (baseName(path) != "stdx") {
        return "必须指向 <包>/<三元组>/static/stdx 或 dynamic/stdx（不是包根）"
    }
    match (parentDir(path)) {
        case Some(parent) =>
            let layer = baseName(parent)
            if (layer != "static" && layer != "dynamic") {
                return "上层目录必须是 static 或 dynamic（当前为 ${layer}）"
            }
        case None =>
            return "无法解析路径父目录"
    }
    let v = firstVersionParts(path)
    if (v.size > 0) {
        if (!versionAtLeast(v, minStdxVersionParts())) {
            return "路径版本 ${versionText(v)} 低于最低 ${minStdxVersionText()}"
        }
        if (sdkParts.size >= 2 && v.size >= 2) {
            if (sdkParts[0] != v[0] || sdkParts[1] != v[1]) {
                return "stdx ${versionText(v)} 与 Cangjie SDK ${versionText(sdkParts)} 不配套（需 1.2.1 ↔ stdx 1.2.1.1 同代）"
            }
        }
    }
    return ""
}

func stdxHasEncodingJsonLib(path: String): Bool {
    try {
        for (info in listDir(path)) {
            if (!info.isDirectory() && info.name.startsWith("libstdx.encoding.json.")) {
                return true
            }
        }
    } catch (e: Exception) {
        return false
    }
    return false
}

/** 完整校验：形态/版本 + 目录存在 + 真正有 libstdx.encoding.json.* 库文件 */
func stdxPathProblem(path: String, sdkParts: Array<Int64>): String {
    let shape = stdxPathShapeProblem(path, sdkParts)
    if (shape.size > 0) {
        return shape
    }
    if (!exists(path)) {
        return "目录不存在: ${path}"
    }
    if (!stdxHasEncodingJsonLib(path)) {
        return "目录里没有 libstdx.encoding.json.* 库文件（多半指到了包根/错平台包/错层）"
    }
    return ""
}

func stdxLayerOf(path: String): String {
    match (parentDir(path)) {
        case Some(p) => return baseName(p)
        case None => return ""
    }
}

func stdxPreferredLayer(): String {
    // 与 npm wrapper 的应用构建口径一致：Linux 用 dynamic、Windows 用 static
    if (hostIsWindows()) {
        return "static"
    }
    return "dynamic"
}

func stdxTripleDirName(): String {
    if (hostIsWindows()) {
        return "windows_x86_64_cjnative"
    }
    return "linux_x86_64_cjnative"
}

func hostStdxPackageName(name: String): Bool {
    let plat = if (hostIsWindows()) { "windows" } else { "linux" }
    return name.contains(plat) && !name.contains("ohos")
}

func addStdxPackageCandidates(pkgPath: String, out: ArrayList<String>): Unit {
    let triple = stdxTripleDirName()
    let l1 = stdxPreferredLayer()
    let l2 = if (hostIsWindows()) { "dynamic" } else { "static" }
    out.add(joinPath(joinPath(pkgPath, l1), "stdx"))
    out.add(joinPath(joinPath(joinPath(pkgPath, triple), l1), "stdx"))
    out.add(joinPath(joinPath(pkgPath, l2), "stdx"))
    out.add(joinPath(joinPath(joinPath(pkgPath, triple), l2), "stdx"))
}

func scanStdxPackageRoot(dir: String, prefix: String, out: ArrayList<String>): Unit {
    if (dir.size == 0 || !exists(dir)) {
        return
    }
    try {
        for (info in listDir(dir)) {
            if (!info.isDirectory()) {
                continue
            }
            let nm = baseName(info.path.toString())
            if (prefix.size > 0 && !nm.startsWith(prefix)) {
                continue
            }
            if (!hostStdxPackageName(nm)) {
                continue
            }
            addStdxPackageCandidates(info.path.toString(), out)
        }
    } catch (e: Exception) {
        let _ = e
    }
}

/** 在常见落位里找一份「确实可用且版本满足 1.2.1.1 + 与 SDK 同代」的 stdx */
func findSupportedStdx(sdkParts: Array<Int64>): Option<String> {
    let out = ArrayList<String>()
    let home = envOr("HOME", envOr("USERPROFILE", ""))
    if (home.size > 0) {
        scanStdxPackageRoot(joinPath(joinPath(home, ".cangjie"), "stdx"), "", out)
        scanStdxPackageRoot(home, "cangjie-stdx-", out)
    }
    if (let Some(sdkHome) <- resolveCangjieHome()) {
        if (let Some(parent) <- parentDir(sdkHome)) {
            scanStdxPackageRoot(parent, "cangjie-stdx-", out)
        }
    }
    scanStdxPackageRoot("/opt", "cangjie-stdx", out)
    scanStdxPackageRoot("/opt", "stdx", out)

    var best = ""
    var bestPref = false
    var bestVersioned = false
    var bestParts = ArrayList<Int64>().toArray()
    for (p in out) {
        if (stdxPathProblem(p, sdkParts).size > 0) {
            continue
        }
        let v = firstVersionParts(p)
        let versioned = v.size > 0
        let pref = stdxLayerOf(p) == stdxPreferredLayer()
        var take = best.size == 0
        if (!take && versioned && !bestVersioned) {
            take = true
        } else if (!take && versioned == bestVersioned && pref && !bestPref) {
            take = true
        } else if (!take && versioned && bestVersioned && versionAtLeast(v, bestParts) && versionText(v) != versionText(bestParts)) {
            take = true
        }
        if (take) {
            best = p
            bestPref = pref
            bestVersioned = versioned
            bestParts = v
        }
    }
    if (best.size == 0) {
        return None
    }
    return Some(best)
}

func stdxExportHint(path: String): String {
    if (hostIsWindows()) {
        return "setx CANGJIE_STDX \"${path}\""
    }
    return "export CANGJIE_STDX=\"${path}\""
}

func linuxDepsInstallHint(): String {
    return "sudo apt-get update && sudo apt-get install -y gcc pkg-config libwebkit2gtk-4.1-dev libgtk-3-dev"
}

func sdkDownloadHint(): String {
    return "https://cangjie-lang.cn/download（匿名可下）"
}

func stdxDownloadHint(): String {
    return "https://atomgit.com/Cangjie/cangjie_stdx/releases（选与 SDK 配套的 stdx 1.2.1.1 包）"
}

/** 仓库使用文档的环境准备入口：doctor 缺少环境 / --fix 时给出的下载与安装指引 */
func envSetupDocLink(): String {
    return "https://atomgit.com/qq8864/cj-tauri/blob/main/docs/使用文档.md#2-环境准备"
}

/** 缺 runtime/lib/<平台>（libcangjie 运行时库，如 libcangjie*.dll）只记 warn：不把尚未就绪误报成环境损坏 */
func missingRuntimeCheckLevel(): CheckLevel {
    return CheckLevel.Warn
}

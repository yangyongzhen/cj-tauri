/**
 * 批次 2（RFC-002 §7.2）：cj-tauri check / sync
 *
 * check：清单静态校验 + 文件系统检查（entry/资产根/page）+ 骨架漂移检测（desktop/ohos）；
 * sync：按清单派生 targets/desktop + targets/ohos 骨架（幂等：重跑只覆盖生成物）。
 * 清单不设 [plugins] 段——插件真相是业务 build() 装配（RFC §4.6.7），插件依赖生成随批次 3。
 */
package cli

import std.collection.*
import std.env.*
import std.fs.*
import std.process.*
import stdx.encoding.json.*

/** 读清单并校验；失败打印原因并返回 None */
func loadValidatedManifest(): Option<Manifest> {
    let source = "cj-tauri.toml"
    var text = ""
    try {
        text = readText(source)
    } catch (e: Exception) {
        eprintln("[cj-tauri] 当前目录没有 ${source}（cwd=${currentDir()}）")
        return None
    }
    var mOpt: Option<Manifest> = None
    try {
        mOpt = Some(Manifest.fromToml(text, source))
    } catch (e: Exception) {
        eprintln("[cj-tauri] 清单解析失败：${e.message}")
        return None
    }
    let m = mOpt.getOrThrow()
    var failed = false
    for (err in m.validate()) {
        eprintln("[cj-tauri] 清单错误：${err}")
        failed = true
    }
    if (failed) {
        return None
    }
    return Some(m)
}

/** 文件系统层检查（entry / 资产根 / page / capabilities）；返回是否失败 */
func checkManifestOnDisk(m: Manifest): Bool {
    var failed = false
    if (!exists(m.entry)) {
        eprintln("[cj-tauri] 清单错误：entry 不存在：${m.entry}")
        failed = true
    }
    if (!exists(m.assetsRoot)) {
        eprintln("[cj-tauri] 清单错误：[assets] root 不存在：${m.assetsRoot}")
        failed = true
    } else {
        let pagePath = m.assetsRoot + "/" + m.page
        if (!exists(pagePath)) {
            eprintln("[cj-tauri] 清单错误：[assets] page 不存在：${pagePath}")
            failed = true
        }
    }
    if (!exists(m.capabilitiesDir)) {
        eprintln("[cj-tauri] 提示：capabilities 目录不存在（${m.capabilitiesDir}）——没有命令权限声明")
    }
    if (m.icon.size > 0) {
        // 清单 [app] icon：鸿蒙图标三件套必须齐全（sync 会原样铺进 AppScope/entry 的 media 目录）
        let need = ["background.png", "foreground.png", "startIcon.png"]
        for (f in need) {
            let p = m.icon + "/" + f
            if (!exists(p)) {
                eprintln("[cj-tauri] 清单错误：[app] icon 缺文件：${p}（需要 background.png / foreground.png / startIcon.png）")
                failed = true
            }
        }
    }
    return failed
}

/** 骨架漂移：缺骨架=提示（引导 sync），内容不一致=失败 */
func checkDesktopDrift(m: Manifest, fwRoot: String): Bool {
    let tomlPath = "targets/desktop/cjpm.toml"
    let mainPath = "targets/desktop/src/main.cj"
    let expectToml = m.renderDesktopToml(fwRoot, cliVersion())
    let expectMain = m.renderDesktopMain(cliVersion())
    var failed = false
    if (!exists(tomlPath)) {
        eprintln("[cj-tauri] 提示：骨架尚未生成（${tomlPath}）——运行 cj-tauri sync desktop")
    } else if (sameGeneratedToml(tomlPath, expectToml, "运行 cj-tauri sync desktop 重新生成")) {
        failed = true
    }
    if (exists(mainPath) && readText(mainPath) != expectMain) {
        eprintln("[cj-tauri] 骨架漂移：${mainPath} 与生成器输出不一致（运行 cj-tauri sync desktop 重新生成）")
        failed = true
    }
    return failed
}

/**
 * 取框架根的**唯一入口**（issue #10）：业务包声明优先，取不到再自动定位。
 *
 * 为什么必须只有一个入口：`sync` 用业务包 `cjpm.toml` 里的 cjTauri 声明渲染骨架，
 * 而 `check` 早先自己调 `resolveFrameworkRoot()` 重新渲染再比字符串——两条来源给出的
 * 字符串形式不同（例如一个是 `E:/a`、另一个是 `/e/a`），于是**「刚 sync 完就报骨架漂移」**
 * 稳定复现，用户按提示重跑 sync 也治不好。渲染/比对骨架的地方一律走这里。
 *
 * verbose：sync 打「框架路径取自业务包声明」这一行（用户要知道用的是哪份），check 不必。
 */
func resolveSkeletonFrameworkRoot(verbose: Bool): Option<String> {
    match (readBizFrameworkPath()) {
        case Some(p) =>
            if (verbose) {
                eprintln("[cj-tauri] 框架路径取自业务包声明：${p}")
            }
            return Some(p)
        case None => return resolveFrameworkRoot()
    }
}

func cmdCheck(): Int64 {
    let mOpt = loadValidatedManifest()
    if (let None <- mOpt) {
        return 1
    }
    let m = mOpt.getOrThrow()
    var failed = checkManifestOnDisk(m)
    // 与 sync 同一个取根入口：否则「刚 sync 完」也会判漂移（issue #10）
    match (resolveSkeletonFrameworkRoot(false)) {
        case Some(fw) =>
            let drift = checkDesktopDrift(m, fw)
            failed = drift || failed
            failed = checkOhosDrift(m, fw) || failed
        case None =>
            eprintln("[cj-tauri] 提示：未定位到框架根（CJ_TAURI_ROOT），跳过骨架漂移检查")
    }
    // 三方比对（RFC §4.6.7）：骨架未构建时提示跳过，不阻塞
    failed = checkThreeWay(m) || failed
    if (failed) {
        eprintln("[cj-tauri] check 未通过：${m.appId}@${m.version}")
        return 1
    }
    println("[cj-tauri] check 通过：${m.appId}@${m.version}（${m.name}）")
    return 0
}

/**
 * 三方比对（批次 3，RFC §4.6.7）：① 能力声明 × ② 插件 describe() 自描述 × ③ 无头导出（实际装配真相）。
 * ②③ 由 CJ_TAURI_MANIFEST=json 无头导出一起带出（插件数组，与启动日志同款形态）。
 *
 * 规则：
 *   - 已注册的插件命令未在 capabilities 声明 → 失败（「漏声明编不过」的运行时兜底）；
 *     capabilities 的 permissions 命名权限集按插件自描述单层展开后与明文 commands 同权（对齐运行时）
 *   - requiredCapability 不在 capabilities 目录 → 失败
 *   - supportedHosts 不含当前宿主 → 提示（P-2：该端应以桩如实失败「端不支持」）
 *   - 骨架未构建 → 提示跳过（不阻塞，构建后重跑即生效）
 *
 * 边界如实说：应用自身命令（SystemCommands / wire 注册）不在无头导出里（该通道只带插件），
 * 它们的漏声明照旧由运行时能力门禁拒绝；导出形态将来再扩展。
 */
func checkThreeWay(m: Manifest): Bool {
    // cjpm 可执行工程的二进制恒名 main（music / CLI 同口径），与模块名无关；
    // 但 Windows 产物带 `.exe`（cjc 不补后缀，cmd 也不认无后缀名），裸名判定会让
    // 三方比对在 Windows 上恒被跳过——后缀与构建侧同源取（AGENTS §4「三处同源」）
    let binPath = "targets/desktop/target/release/bin/main" + exeSuffix()
    if (!exists(binPath)) {
        eprintln("[cj-tauri] 提示：跳过三方比对（桌面骨架未构建：${binPath}；cd targets/desktop && cjpm build 后重跑）")
        return false
    }
    // ① 能力声明：commands 全名集合 + identifier 集合 + permissions 引用的集名
    let declared = ArrayList<String>()
    let identifiers = ArrayList<String>()
    let permSetNames = ArrayList<String>()
    if (exists(m.capabilitiesDir)) {
        var entries: Array<FileInfo>
        try {
            entries = Directory.readFrom(m.capabilitiesDir)
        } catch (e: Exception) {
            eprintln("[cj-tauri] 三方比对：读 capabilities 目录失败 ${m.capabilitiesDir}: ${e.message}")
            return true
        }
        for (info in entries) {
            if (info.isDirectory()) {
                continue
            }
            let path = info.path.toString()
            if (!path.endsWith(".json")) {
                continue
            }
            var text = ""
            try {
                text = String.fromUtf8(File.readFrom(path))
            } catch (e: Exception) {
                eprintln("[cj-tauri] 三方比对：读 ${path} 失败: ${e.message}")
                return true
            }
            var obj: JsonObject
            try {
                obj = JsonValue.fromStr(text).asObject()
            } catch (e: Exception) {
                eprintln("[cj-tauri] 三方比对：${path} 不是合法 JSON: ${e.message}")
                return true
            }
            if (let Some(idVal) <- obj.get("identifier")) {
                let id = jsonStringOf(idVal)
                if (id.size > 0) {
                    identifiers.add(id)
                }
            }
            for (c in jsonStrArray(obj.get("commands"))) {
                declared.add(c)
            }
            for (s in jsonStrArray(obj.get("permissions"))) {
                permSetNames.add(s)
            }
        }
    }
    // ②③ 无头导出（子进程继承环境；json 模式只打印插件数组后退出）
    setVariable("CJ_TAURI_MANIFEST", "json")
    var outText = ""
    try {
        let (code, raw, errRaw) = executeWithOutput(binPath, [])
        outText = String.fromUtf8(raw)
        if (code != 0) {
            // 子进程的 stderr 以前被丢掉了：缺 libcjtbridge.dll / stdx 动态库时退出码是
            // 0xC0000135（十进制 3221225781），而真正的「缺哪个库」只写在 stderr 里。
            // 接住它拼进诊断——否则这条错误看起来就像骨架漂移。
            let errText = String.fromUtf8(errRaw).trimAscii()
            var detail = errText
            if (detail == "") {
                detail = "（子进程没有 stderr 输出；先查 libcjtbridge.dll 与 stdx 的 dynamic/stdx 是否在 PATH / LD_LIBRARY_PATH）"
            }
            eprintln("[cj-tauri] 三方比对：无头导出退出异常（code=${code}）：${detail}")
            return true
        }
    } catch (e: Exception) {
        eprintln("[cj-tauri] 三方比对：运行 ${binPath} 失败：${e.message}")
        return true
    }
    var pluginsArr: JsonArray
    try {
        pluginsArr = JsonValue.fromStr(outText).asArray()
    } catch (e: Exception) {
        eprintln("[cj-tauri] 三方比对：无头导出输出解析失败：${e.message}")
        return true
    }
    let hostKind = localHostKind()
    // 权限集单层展开（与运行时 CapabilityRegistry 同语义，见 src/capability.cj「单层展开」注释）：
    // 清单引用的每个集名，到插件自描述的 permissions（集全名 → 成员全名）里按名取成员并入 declared。
    // 成员若又是集名不再展开（避免环）。
    for (setName in permSetNames) {
        for (i in 0..pluginsArr.size()) {
            var pobj: JsonObject
            try {
                pobj = pluginsArr.get(i).getOrThrow().asObject()
            } catch (e: Exception) {
                continue
            }
            if (let Some(permVal) <- pobj.get("permissions")) {
                let permObj = permVal.asObject()
                if (let Some(membersVal) <- permObj.get(setName)) {
                    for (mm in jsonStrArray(membersVal)) {
                        if (!declared.contains(mm)) {
                            declared.add(mm)
                        }
                    }
                }
            }
        }
    }
    var failed = false
    for (i in 0..pluginsArr.size()) {
        var obj: JsonObject
        try {
            obj = pluginsArr.get(i).getOrThrow().asObject()
        } catch (e: Exception) {
            continue
        }
        if (let Some(nameVal) <- obj.get("name")) {
            let pname = jsonStringOf(nameVal)
            if (pname.size > 0) {
                for (c in jsonStrArray(obj.get("commands"))) {
                    if (!declared.contains(c)) {
                        eprintln("[cj-tauri] 三方比对：已注册命令 ${c} 未在 capabilities 声明（补进 ${m.capabilitiesDir}/*.json 的 commands）")
                        failed = true
                    }
                }
                for (r in jsonStrArray(obj.get("requiredCapabilities"))) {
                    if (!identifiers.contains(r)) {
                        eprintln("[cj-tauri] 三方比对：插件 ${pname} 要求的能力 ${r} 不在 ${m.capabilitiesDir} 中")
                        failed = true
                    }
                }
                let hosts = jsonStrArray(obj.get("supportedHosts"))
                if (hosts.size > 0 && !hosts.contains(hostKind)) {
                    eprintln("[cj-tauri] 提示：插件 ${pname} 声明不支持当前宿主（${hostKind}，声明 ${joinComma(hosts)}）——该端应以桩如实失败「端不支持」（P-2）")
                }
                // ohos 端可用性汇总（P-2，批次 3-PR3）：check 跑在桌面，但要为「sync ohos 之后
                // 这些插件会变成桩」提前给一句可照做的提示——编译能过，运行期调用报「端不支持」
                if (hosts.size > 0 && !hosts.contains("arkweb")) {
                    eprintln("[cj-tauri] 提示：插件 ${pname} 无 ohos 端实现（声明 ${joinComma(hosts)}）——sync ohos 后为 P-1 桩，运行期调用将报「端不支持」")
                }
            }
        }
    }
    return failed
}

/** JsonValue → 字符串（非字符串形态返回空串；用法与 cspub 先例一致：先过 kind 再转换） */
func jsonStringOf(v: JsonValue): String {
    match (v.kind()) {
        case JsonKind.JsString => return v.asString().getValue()
        case _ => return ""
    }
}

/** Option<JsonValue> → 字符串数组（缺失或非数组形态返回空） */
func jsonStrArray(v: Option<JsonValue>): ArrayList<String> {
    let out = ArrayList<String>()
    if (let Some(val) <- v) {
        try {
            let arr = val.asArray()
            for (i in 0..arr.size()) {
                if (let Some(item) <- arr.get(i)) {
                    let s = jsonStringOf(item)
                    if (s.size > 0) {
                        out.add(s)
                    }
                }
            }
        } catch (e: Exception) {
            // 非数组形态按空处理：上层消息会指出具体字段
        }
    }
    return out
}

/** 开发机 hostKind（CLI 只跑在桌面，映射与框架 discover 一致）：linux→webkitgtk、windows→webview2 */
func localHostKind(): String {
    if (let Some(v) <- getVariable("OS")) {
        if (v.contains("Windows")) {
            return "webview2"
        }
    }
    return "webkitgtk"
}

/** "a,b" 拼接，供提示消息 */
func joinComma(items: ArrayList<String>): String {
    var s = ""
    for (x in items) {
        if (s.size > 0) {
            s += ","
        }
        s += x
    }
    return s
}

func cmdSync(args: Array<String>): Int64 {
    var target = ""
    var fwOverride: Option<String> = None
    var i: Int64 = 1
    while (i < args.size) {
        let a = args[i]
        if (a == "--framework") {
            if (i + 1 >= args.size) {
                eprintln("用法: cj-tauri sync [desktop|ohos] [--framework <框架根路径>]")
                return 1
            }
            i += 1
            fwOverride = Some(args[i])
        } else {
            target = a
        }
        i += 1
    }
    if (target != "" && target != "desktop" && target != "ohos") {
        eprintln("用法: cj-tauri sync [desktop|ohos] [--framework <框架根路径>]")
        return 1
    }
    let mOpt = loadValidatedManifest()
    if (let None <- mOpt) {
        return 1
    }
    let m = mOpt.getOrThrow()
    var fwRoot = ""
    match (fwOverride) {
        case Some(f) => fwRoot = f
        case None =>
            // 业务包 cjpm.toml 里若已声明 cjTauri 路径（create 写入、用户可能手改），launcher
            // 必须用**同一份**——否则两个依赖指向两个框架副本，cjpm 报模块冲突（issue #6-①）。
            // 入口与 check 共用（issue #10）：两处各写一套时，渲染出的字符串形式不同就永远判漂移。
            match (resolveSkeletonFrameworkRoot(true)) {
                case Some(f) => fwRoot = f
                case None =>
                    // 提示跟着宿主 shell 走：PowerShell 里给 export 命令是误导（报「无法将 export 项识别为 cmdlet」）
                    if (hostIsWindows()) {
                        eprintln("[cj-tauri] 未定位到框架根：请 `$env:CJ_TAURI_ROOT = \"<框架仓库根>\"`（或 setx 持久化），或 --framework <路径>")
                    } else {
                        eprintln("[cj-tauri] 未定位到框架根：请 export CJ_TAURI_ROOT=<框架仓库根>，或 --framework <路径>")
                    }
                    return 1
            }
    }
    var code = 0
    if (target == "" || target == "desktop") {
        ensureDir("targets/desktop/src")
        writeText("targets/desktop/cjpm.toml", m.renderDesktopToml(fwRoot, cliVersion()))
        writeText("targets/desktop/src/main.cj", m.renderDesktopMain(cliVersion()))
        println("[cj-tauri] 已生成 targets/desktop/cjpm.toml 与 targets/desktop/src/main.cj（launcher 调 ${m.pkg}.build()）")
        if (hostIsWindows()) {
            println("[cj-tauri] 下一步：cd targets\\desktop && cjpm build（常规构建需 CANGJIE_STDX 指向 static\\stdx；动态构建才是 dynamic\\stdx）")
            println("[cj-tauri] 运行产物需 PATH 含 ${toTomlPath(fwRoot)}\\native（libcjtbridge.dll 所在），或改用 cj-tauri run / dev")
        } else {
            println("[cj-tauri] 下一步：cd targets/desktop && cjpm build（需 CANGJIE_STDX 指向 stdx dynamic/stdx）")
            // issue #6-③：直接跑产物找不到 libcjtbridge.so 时，这是唯一能指路的提示
            println("[cj-tauri] 运行产物需 LD_LIBRARY_PATH 含 ${toTomlPath(fwRoot)}/native（libcjtbridge.so 所在），或改用 cj-tauri run / dev")
        }
    }
    if (target == "" || target == "ohos") {
        code = syncOhos(m, fwRoot)
    }
    return code
}

/** 读业务包 cjpm.toml 里业务自己声明的 cjTauri 框架路径（issue #6-①）。
 * create 把框架路径写进业务包；sync 生成 launcher 必须用**同一份**，否则两个依赖指向
 * 两个框架副本，cjpm 报模块冲突（实测：launcher 用 resolveFrameworkRoot() 的结果、
 * 业务包被改成仓库相对路径后，两者不再一致）。
 * 相对路径以当前目录（业务包根）绝对化——launcher 的相对基准是 targets/desktop，不能直接抄。
 * 读不到（无声明 / 解析失败）回 None：回落 resolveFrameworkRoot()，行为与旧版一致。
 * 解析只用已验证的最小 API（readText + 字节迭代 + String.fromUtf8）——本仓没验证过
 * String.substring / split / startsWith，不猜。 */
func readBizFrameworkPath(): Option<String> {
    var raw = ""
    try {
        raw = readText("cjpm.toml")
    } catch (e: Exception) {
        return None
    }
    var line = ArrayList<Byte>()
    for (b in raw) {
        if (b == 10) {                       // '\n'：行结束，处理这一行
            let hit = pathFromCjTauriLine(line)
            if (let Some(p) <- hit) {
                return bizFrameworkPathOf(p)
            }
            line.clear()
        } else if (b != 13) {                // 跳过 '\r'
            line.add(b)
        }
    }
    // 文件无结尾换行时的最后一行
    let last = pathFromCjTauriLine(line)
    if (let Some(p) <- last) {
        return bizFrameworkPathOf(p)
    }
    return None
}

/**
 * 业务包声明的框架路径 → 可用框架根（issue #7）。
 * lingqu 0.13.1+ 起 `cjpm.toml` 依赖写 `path = "${CJ_TAURI_ROOT}"`——cjpm 对
 * dependencies.path 与 link-option 都会展开环境变量，但 sync 这里先前拿到的是
 * **字面量**（`${CJ_TAURI_ROOT}` 拼进 cwd 变成不存在的目录），导致 sync 必挂而
 * 构建正常。修法：
 *   ① `${VAR}` 形式 → 用 std.env.getVariable 展开（未定义的变量保留原样）；
 *   ② 绝对化后路径不存在 → 回退 resolveFrameworkRoot()（CJ_TAURI_ROOT / 仓内定位），
 *      与「读不到声明回 None」的旧行为一致——字面量不是声明，别拿它继续走。
 */
func bizFrameworkPathOf(p: String): Option<String> {
    let expanded = expandVarPlaceholders(p)
    let abs = absolutizeBizPath(expanded)
    if (exists(Path(abs))) {
        return Some(abs)
    }
    return resolveFrameworkRoot()
}

/**
 * 把字符串里的 `${VAR}` 逐个展开为环境变量值；未定义的变量保留原样（可诊断）。
 *
 * **只认 `${VAR}`，不认 `$VAR`——这是有意与 cjpm 对齐**：实测 cjpm 对
 * `path = "$CJ_TAURI_ROOT"` 直接报 `the path '$CJ_TAURI_ROOT' … does not exist`，
 * 若 sync 单独支持无花括号形式，反而会造成「sync 过了、`cjpm build` 挂」的分裂。
 *
 * 全程按**字节**收集、最后一次 `fromUtf8`：把每个字节单独 `String.fromUtf8([b])` 会在
 * 多字节 UTF-8 上炸（实测 `path = "/tmp/框架本体"` → `IllegalArgumentException: Invalid
 * utf8 byte sequence`，中文路径的 workspace 直接跑不了 sync）——汉字是 3 字节，逐字节
 * 转字符串每段都不是合法序列。展开值同理按其字节拼回。
 */
func expandVarPlaceholders(p: String): String {
    let bytes = p.toArray()
    let n = bytes.size
    let out = ArrayList<Byte>()
    var i = 0
    while (i < n) {
        // '${'（0x24 0x7B）开头 → 读到 '}'（0x7D）
        if (bytes[i] == 36 && i + 1 < n && bytes[i + 1] == 123) {
            var j = i + 2
            let name = ArrayList<Byte>()
            var closed = false
            while (j < n) {
                if (bytes[j] == 125) {       // '}'
                    closed = true
                    break
                }
                name.add(bytes[j])
                j += 1
            }
            if (closed && name.size > 0) {
                let varName = String.fromUtf8(name.toArray())
                // 未定义时保留的原文形如 ${VAR}——"$" 与 "{" 分开拼，避免字面量
                // "${" 被当成插值起始符（没有配对 "}" 就报 unterminated）
                let orig = "$" + "{" + varName + "}"
                for (b in valueOfVar(varName, orig)) {
                    out.add(b)
                }
                i = j + 1
            } else {
                out.add(bytes[i])
                i += 1
            }
        } else {
            out.add(bytes[i])
            i += 1
        }
    }
    return String.fromUtf8(out.toArray())
}

/** 行里含 "cjTauri" 时，取首个引号对之间的内容（模板生成的行即 `  cjTauri = { path = "..." }`，
    第一个引号就是路径值的开头）；不含或内容为空回 None */
func pathFromCjTauriLine(line: ArrayList<Byte>): Option<String> {
    let key: Array<Byte> = "cjTauri".toArray()
    if (bytesFind(line, key, 0) < 0) {
        return None
    }
    var first = -1
    for (i in 0..line.size) {
        if (line.get(i).getOrThrow() == 34) {    // '"'
            if (first < 0) {
                first = i
            } else {
                if (i <= first + 1) {
                    return None                  // 空引号对：当没解析到
                }
                var out = ArrayList<Byte>()
                var k = first + 1
                while (k < i) {
                    let c = line.get(k).getOrThrow()
                    // TOML 基本串的转义要还原：`E:\\test\\a` 必须读成 `E:\test\a`。
                    // 不还原时 `toTomlPath` 只会把 `\` 换成 `/`，于是渲染出 `E://test//a`
                    // ——骨架里出现重复分隔符，check 重算时必然判漂移（issue #10）。
                    if (c == 92 && k + 1 < i) {
                        let nx = line.get(k + 1).getOrThrow()
                        if (nx == 92 || nx == 34) {      // 只认 `\\` 与 `\"`，其余 `\x` 原样留着
                            out.add(nx)
                            k += 2
                            continue
                        }
                    }
                    out.add(c)
                    k += 1
                }
                let s = String.fromUtf8(out.toArray())
                if (s.size > 0) {
                    return Some(s)
                }
                return None
            }
        }
    }
    return None
}

/** 朴素子串搜索（字节级）；找不到回 -1 */
func bytesFind(data: ArrayList<Byte>, pat: Array<Byte>, from: Int64): Int64 {
    if (pat.size == 0 || data.size < pat.size) {
        return -1
    }
    var i = from
    while (i <= data.size - pat.size) {
        var ok = true
        for (k in 0..pat.size) {
            if (data.get(i + k).getOrThrow() != pat[k]) {
                ok = false
                break
            }
        }
        if (ok) {
            return i
        }
        i += 1
    }
    return -1
}

/** 业务包 toml 里的相对路径以业务包根（= sync 的 cwd）为基准绝对化；
    launcher 在 targets/desktop 下，相对基准不同，不能直接抄。

    绝对路径的三种写法都要认——只判 `/` 开头会把 Windows 盘符当相对路径拼成
    `<cwd>/D:/…`，于是 `create` 产物声明的框架（`toTomlPath` 写出的正是 `D:/…`）
    永远被判不存在、只能靠 `resolveFrameworkRoot()` 回退；回退捡到另一份框架副本
    就是 issue #6 那个「两份副本 → cjpm 模块冲突」：
      ① `/` 开头（POSIX）；
      ② `X:/` 或 `X:\`（Windows 盘符，大小写都算）；
      ③ `//` 或两个反斜杠开头（UNC 共享路径）。 */
func absolutizeBizPath(p: String): String {
    let b = p.toArray()
    let n = b.size
    if (n > 0 && b[0] == 47) {               // '/'
        return p
    }
    // 'X:' + 分隔符 —— 盘符绝对路径
    if (n >= 3 && isAsciiLetter(b[0]) && b[1] == 58 && (b[2] == 47 || b[2] == 92)) {
        return p
    }
    // 两个相同分隔符开头 —— UNC（Linux 上 '//x' 也是绝对路径，判成绝对同样正确）
    if (n >= 2 && (b[0] == 47 || b[0] == 92) && b[0] == b[1]) {
        return p
    }
    return currentDir() + "/" + p
}

/** ASCII 字母——盘符只可能是 A-Z / a-z，别用字符字面量（本仓只用字节常量） */
func isAsciiLetter(c: UInt8): Bool {
    return (c >= 65 && c <= 90) || (c >= 97 && c <= 122)
}

/** 环境变量取值，未定义回原样（保留 ${VAR} 原文，好诊断）——case 块里只放 return */
func valueOfVar(name: String, orig: String): String {
    match (getVariable(name)) {
        case Some(v) => return v
        case None => return orig
    }
}

// ---------- ohos 骨架（批次 3-PR3，RFC §7.3） ----------

/** 能力清单文件名单：[capabilities] 目录下 .json 的 basename（sync 生成与 check 漂移共用） */
func listCapsFiles(dir: String): ArrayList<String> {
    let out = ArrayList<String>()
    if (!exists(dir)) {
        return out
    }
    var entries: Array<FileInfo>
    try {
        entries = Directory.readFrom(dir)
    } catch (e: Exception) {
        return out
    }
    for (info in entries) {
        if (info.isDirectory()) {
            continue
        }
        let path = info.path.toString()
        if (path.endsWith(".json")) {
            out.add(baseName(path))
        }
    }
    return out
}

/** 资产递归拷贝：资产根目录整体拷入 rawfile 目录（字节级、二进制安全——RFC §7.3 的 rawfile 资产注入口）
 *
 *  **node_modules 必须跳过**：Vite 工程的依赖树上万文件，拷进 hap 是无意义的体积（实测
 *  一万多文件），而且 `cj-tauri build` 桌面链路读的是 `assets/ui/dist`，依赖目录没有任何消费方。
 */
func copyAssetsToRawfile(srcRoot: String, dstRoot: String): Int64 {
    if (!exists(srcRoot)) {
        eprintln("[cj-tauri] 错误：资产根不存在：${srcRoot}")
        return 0
    }
    ensureDir(dstRoot)
    var count = 0
    for (info in listDir(srcRoot)) {
        let nm = baseName(info.path.toString())
        if (nm.size == 0) {
            continue
        }
        if (info.isDirectory() && nm == "node_modules") {
            continue
        }
        let s = joinPath(srcRoot, nm)
        let d = joinPath(dstRoot, nm)
        if (info.isDirectory()) {
            count = count + copyAssetsToRawfile(s, d)
        } else {
            writeBytes(d, File.readFrom(s))
            count = count + 1
        }
    }
    return count
}

/** 拷贝清单 [app] icon 目录里的单个图标到多个目标资源路径（字节级；缺源返回 false） */
func copyOhosIconFile(iconDir: String, fileName: String, dests: Array<String>): Bool {
    let src = iconDir + "/" + fileName
    if (!exists(src)) {
        eprintln("[cj-tauri] 错误：清单 [app] icon 缺文件：${src}（需要 background.png / foreground.png / startIcon.png）")
        return false
    }
    let data = File.readFrom(src)
    for (dst in dests) {
        writeBytes(dst, data)
    }
    return true
}

/** 图标漂移检测：源与每个目标字节一致；返回更新后的 failed */
func checkOhosIconFile(iconDir: String, fileName: String, dests: Array<String>, failed: Bool): Bool {
    let src = iconDir + "/" + fileName
    if (!exists(src)) {
        eprintln("[cj-tauri] 骨架漂移：清单 [app] icon 缺 ${fileName}：${src}（补齐后重跑 cj-tauri sync ohos）")
        return true
    }
    let want = File.readFrom(src)
    var bad = failed
    for (dst in dests) {
        if (!exists(dst)) {
            eprintln("[cj-tauri] 骨架漂移：缺 ${dst}（重跑 cj-tauri sync ohos）")
            bad = true
        } else if (!bytesEqual(File.readFrom(dst), want)) {
            eprintln("[cj-tauri] 骨架漂移：${dst} 与清单 icon 源 ${src} 不一致（重跑 cj-tauri sync ohos）")
            bad = true
        }
    }
    return bad
}

/**
 * 拷贝 ohos 骨架模板并保留已存在的 build-profile.json5（issue #19）。
 *
 * 模板里的 build-profile.json5 是 `signingConfigs: []`；若每次 sync 都整体 copyTree，
 * 用户已经配好的本机签名会瞬间清空，产物变 unsigned 且重签会换证书。该文件属于本机配置
 * 而非清单派生内容：仅当目标不存在时写入模板，已存在则逐字节保留。
 */
func copyOhosSkeleton(tplDir: String, dst: String, v: TemplateVars): Int64 {
    ensureDir(dst)
    let profilePath = joinPath(dst, "build-profile.json5")
    let hadProfile = exists(profilePath)
    var savedProfile = ""
    if (hadProfile) {
        savedProfile = readText(profilePath)
    }
    let count = copyTree(tplDir, dst, v)
    if (hadProfile) {
        writeText(profilePath, savedProfile)
    }
    return count
}

/**
 * ohos 骨架派生：ohos-skeleton 模板整体拷渲染（静态物 + 默认图标）+ 清单派生文件覆盖 + 图标/rawfile 资产注入。
 * 幂等对齐 desktop：重跑覆盖生成物，rawfile 每次从 assets/ 全量重建。
 */
func syncOhos(m: Manifest, fwRoot: String): Int64 {
    let tplDirOpt = resolveTemplateDir(fwRoot, "ohos-skeleton")
    match (tplDirOpt) {
        case None =>
            eprintln("[cj-tauri] 未找到 ohos 骨架模板：${fwRoot}/cli/templates/ohos-skeleton（框架根定位有误？）")
            return 1
        case Some(tplDir) =>
            // 模板占位符取清单值：bundle=id、label=name；stdx 不参与（build-hap.sh 用 CANGJIE_STDX_OHOS）
            let v = TemplateVars(m.name, m.pkg, fwRoot, "", m.appId, m.name)
            let count = copyOhosSkeleton(tplDir, "targets/ohos", v)
            // 4 个清单派生文件覆盖模板（check 的漂移检测复用同一批渲染器，二者必然一致）
            writeText("targets/ohos/AppScope/app.json5", m.renderOhosAppJson(cliVersion()))
            writeText("targets/ohos/entry/cjpm.toml", m.renderOhosEntryToml(fwRoot, cliVersion()))
            let capsFiles = listCapsFiles(m.capabilitiesDir)
            writeText("targets/ohos/entry/src/main/cangjie/app_host.cj", m.renderOhosAppHost(cliVersion(), capsFiles))
            writeText("targets/ohos/entry/src/main/cangjie/main_ability.cj", m.renderOhosMainAbility(cliVersion()))
            var derived = 4
            if (m.ohosPermissionsDeclared) {
                // 只有清单显式写了 [ohos] permissions 才覆盖模板 module.json5（未写沿用模板默认）
                writeText("targets/ohos/entry/src/main/module.json5", m.renderOhosModuleJson(cliVersion()))
                derived += 1
            }
            if (m.icon.size > 0) {
                // [app] icon 三件套：background/foreground 落 AppScope 与 entry 两处 media，startIcon 落 entry
                let okBg = copyOhosIconFile(m.icon, "background.png", [
                    "targets/ohos/AppScope/resources/base/media/background.png",
                    "targets/ohos/entry/src/main/resources/base/media/background.png"
                ])
                let okFg = copyOhosIconFile(m.icon, "foreground.png", [
                    "targets/ohos/AppScope/resources/base/media/foreground.png",
                    "targets/ohos/entry/src/main/resources/base/media/foreground.png"
                ])
                let okIcon = copyOhosIconFile(m.icon, "startIcon.png", [
                    "targets/ohos/entry/src/main/resources/base/media/startIcon.png"
                ])
                if (!(okBg && okFg && okIcon)) {
                    return 1
                }
            }
            // rawfile 资产注入口：清掉模板自带的演示资产，按 assets/ 原样拷入（字节级）
            let rawfileDir = "targets/ohos/entry/src/main/resources/rawfile"
            if (exists(rawfileDir + "/index.html")) {
                remove(rawfileDir + "/index.html")
            }
            if (exists(rawfileDir + "/capabilities.json")) {
                remove(rawfileDir + "/capabilities.json")
            }
            let copied = copyAssetsToRawfile(m.assetsRoot, rawfileDir)
            println("[cj-tauri] 已生成 targets/ohos：模板 ${count} 文件 + 清单派生 ${derived} 文件 + rawfile ${copied} 资产")
            if (hostIsWindows()) {
                println("[cj-tauri] 下一步：`$env:CANGJIE_STDX_OHOS = \"<鸿蒙版 stdx>\\linux_ohos_aarch64_cjnative\\dynamic\\stdx\"`（PowerShell）")
                println("          cd targets\\ohos && npx cj-tauri build（走 build-hap.bat；装设备加 --install 走 run）")
            } else {
                println("[cj-tauri] 下一步：export CANGJIE_STDX_OHOS=<鸿蒙版 stdx>/linux_ohos_aarch64_cjnative/dynamic/stdx")
                println("          cd targets/ohos && bash build-hap.sh")
            }
            return 0
    }
}

/** ohos 骨架漂移：targets/ohos 存在才查（opt-in，不阻塞纯桌面应用）；4 派生文件 + rawfile 资产一致性 */
func checkOhosDrift(m: Manifest, fwRoot: String): Bool {
    if (!exists("targets/ohos/entry/cjpm.toml")) {
        eprintln("[cj-tauri] 提示：ohos 骨架未生成（应用要接鸿蒙端时运行 cj-tauri sync ohos）")
        return false
    }
    let ver = cliVersion()
    let capsFiles = listCapsFiles(m.capabilitiesDir)
    var failed = false
    failed = sameGeneratedFile("targets/ohos/AppScope/app.json5", m.renderOhosAppJson(ver), failed)
    failed = sameGeneratedToml("targets/ohos/entry/cjpm.toml", m.renderOhosEntryToml(fwRoot, ver), "重跑 cj-tauri sync ohos") || failed
    failed = sameGeneratedFile("targets/ohos/entry/src/main/cangjie/app_host.cj", m.renderOhosAppHost(ver, capsFiles), failed)
    failed = sameGeneratedFile("targets/ohos/entry/src/main/cangjie/main_ability.cj", m.renderOhosMainAbility(ver), failed)
    if (m.ohosPermissionsDeclared) {
        failed = sameGeneratedFile("targets/ohos/entry/src/main/module.json5", m.renderOhosModuleJson(ver), failed)
    }
    if (m.icon.size > 0) {
        failed = checkOhosIconFile(m.icon, "background.png", [
            "targets/ohos/AppScope/resources/base/media/background.png",
            "targets/ohos/entry/src/main/resources/base/media/background.png"
        ], failed)
        failed = checkOhosIconFile(m.icon, "foreground.png", [
            "targets/ohos/AppScope/resources/base/media/foreground.png",
            "targets/ohos/entry/src/main/resources/base/media/foreground.png"
        ], failed)
        failed = checkOhosIconFile(m.icon, "startIcon.png", [
            "targets/ohos/entry/src/main/resources/base/media/startIcon.png"
        ], failed)
    }
    // rawfile 资产：page 必须与资产根字节一致；能力文件名单必须与清单目录一致
    let rawfileDir = "targets/ohos/entry/src/main/resources/rawfile"
    let pageSrc = m.assetsRoot + "/" + m.page
    let pageDst = rawfileDir + "/" + m.page
    if (exists(pageSrc)) {
        if (!exists(pageDst) || !bytesEqual(File.readFrom(pageSrc), File.readFrom(pageDst))) {
            eprintln("[cj-tauri] 骨架漂移：${pageDst} 与 ${pageSrc} 不一致（重跑 cj-tauri sync ohos）")
            failed = true
        }
    }
    let capsDstDir = rawfileDir + "/capabilities"
    for (f in capsFiles) {
        if (!exists(capsDstDir + "/" + f)) {
            eprintln("[cj-tauri] 骨架漂移：缺 ${capsDstDir}/${f}（重跑 cj-tauri sync ohos）")
            failed = true
        }
    }
    if (exists(capsDstDir)) {
        for (info in listDir(capsDstDir)) {
            if (info.isDirectory()) {
                continue
            }
            let nm = baseName(info.path.toString())
            if (!capsFiles.contains(nm)) {
                eprintln("[cj-tauri] 骨架漂移：rawfile/capabilities 有残留文件 ${nm}（重跑 cj-tauri sync ohos）")
                failed = true
            }
        }
    }
    return failed
}

/** 生成物比对：缺失 = 漂移，内容不一致 = 漂移 */
/**
 * 生成物比对（**TOML 专用**）：两侧都过一遍 `toTomlPath` 再比。
 *
 * 只归一化路径分隔符，不放宽内容比对。为什么两侧都要过：旧版 `sync` 会把业务包里的
 * `E:\\test\\…` 原样渲染成 `E://test//…` 写进用户的 targets/（issue #10）；只归一化期望值
 * 的话，这些老工程仍被判漂移，用户按提示重跑 sync 也会觉得「明明照做了还是红的」。
 * `.cj` 生成物不走这个函数——它们的注释里有 `//`，不该参与路径归一化。
 */
func sameGeneratedToml(path: String, expect: String, hint: String): Bool {
    if (!exists(path)) {
        eprintln("[cj-tauri] 骨架漂移：缺生成文件 ${path}（${hint}）")
        return true
    }
    if (toTomlPath(readText(path)) != toTomlPath(expect)) {
        eprintln("[cj-tauri] 骨架漂移：${path} 与生成器输出不一致（${hint}）")
        return true
    }
    return false
}

func sameGeneratedFile(path: String, expect: String, failed: Bool): Bool {
    if (!exists(path)) {
        eprintln("[cj-tauri] 骨架漂移：缺生成文件 ${path}（重跑 cj-tauri sync ohos）")
        return true
    }
    if (readText(path) != expect) {
        eprintln("[cj-tauri] 骨架漂移：${path} 与生成器输出不一致（重跑 cj-tauri sync ohos）")
        return true
    }
    return failed
}

func bytesEqual(a: Array<UInt8>, b: Array<UInt8>): Bool {
    if (a.size != b.size) {
        return false
    }
    for (i in 0..a.size) {
        if (a[i] != b[i]) {
            return false
        }
    }
    return true
}

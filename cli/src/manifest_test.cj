package cli

import std.collection.*

/**
 * 清单 `[links]` 段（各目标端追加链接选项）的解析 / 渲染 / 校验用例
 *
 * 放在**根包内**而不是 `src/tests/` 子包：本工程 `output-type = "executable"`，
 * 子包 import 根包会被 cjpm 当场拒绝（`root package is not compiled as a lib`），
 * 实测 2026-10-24。这也是本仓框架包（lib）与 CLI 包（exe）测试落点的差异。
 *
 * 这组用例守三条不变量：
 * ① **未写时零影响**——老工程升级 CLI 后生成物不变，`cj-tauri check` 不该判漂移；
 * ② **写了则追加**——用户库拼在框架默认值之后，而不是把它顶掉；
 * ③ **三端互相独立**——写一个目标端不影响另外两个。
 */

// 最小可校验清单：validate 要求 id/name/version/package 齐全，缺了会引入噪声错误
private let LINKS_APP_BASE = "[app]\n" +
    "  id = \"com.example.links\"\n" +
    "  name = \"links\"\n" +
    "  version = \"1.0.0\"\n" +
    "  package = \"links\"\n"

private func linksHasErr(errs: ArrayList<String>, needle: String): Bool {
    for (e in errs) {
        if (e.contains(needle)) {
            return true
        }
    }
    return false
}

/** ③ [ohos] permissions 与 [app] icon：显式清单字段的解析/校验/渲染（issue #14） */
@Test
func ohosPermissionsEmptyOmitsRequestPermissions(): Unit {
    let m = Manifest.fromToml(LINKS_APP_BASE +
        "[ohos]\n" +
        "  permissions = []\n", "test")
    @Expect(m.ohosPermissionsDeclared)
    @Expect(m.ohosPermissions.size == 0)
    @Expect(m.validate().size == 0)
    let module = m.renderOhosModuleJson("2.4.7")
    @Expect(module.contains("deliveryWithInstall"))
    @Expect(!module.contains("requestPermissions"))
}

@Test
func ohosPermissionsListRendersInOrder(): Unit {
    let m = Manifest.fromToml(LINKS_APP_BASE +
        "[ohos]\n" +
        "  permissions = [\"ohos.permission.INTERNET\", \"ohos.permission.CAMERA\"]\n", "test")
    @Expect(m.ohosPermissionsDeclared)
    @Expect(m.ohosPermissions.size == 2)
    @Expect(m.validate().size == 0)
    let module = m.renderOhosModuleJson("2.4.7")
    @Expect(module.contains("\"requestPermissions\": ["))
    @Expect(module.contains("\"name\": \"ohos.permission.INTERNET\""))
    @Expect(module.contains("\"name\": \"ohos.permission.CAMERA\""))
    // 顺序按清单：INTERNET 在 CAMERA 之前
    let netIdx = module.indexOf("ohos.permission.INTERNET").getOrThrow()
    let camIdx = module.indexOf("ohos.permission.CAMERA").getOrThrow()
    @Expect(netIdx < camIdx)
}

@Test
func ohosPermissionsRejectBadInput(): Unit {
    let dup = Manifest.fromToml(LINKS_APP_BASE +
        "[ohos]\n" +
        "  permissions = [\"ohos.permission.INTERNET\", \"ohos.permission.INTERNET\"]\n", "test")
    @Expect(linksHasErr(dup.validate(), "[ohos] permissions 重复"))
    let empty = Manifest.fromToml(LINKS_APP_BASE +
        "[ohos]\n" +
        "  permissions = [\"\"]\n", "test")
    @Expect(linksHasErr(empty.validate(), "[ohos] permissions 项不能为空"))
    var malformed = false
    try {
        Manifest.fromToml(LINKS_APP_BASE +
            "[ohos]\n" +
            "  permissions = \"ohos.permission.INTERNET\"\n", "test")
    } catch (e: Exception) {
        malformed = true
    }
    @Expect(malformed)
    var unknown = false
    try {
        Manifest.fromToml(LINKS_APP_BASE +
            "[ohos]\n" +
            "  foo = []\n", "test")
    } catch (e: Exception) {
        unknown = true
    }
    @Expect(unknown)
}

@Test
func appIconParsedAndValidate(): Unit {
    let m = Manifest.fromToml("[app]\n" +
        "  id = \"com.example.icon\"\n" +
        "  name = \"icon\"\n" +
        "  version = \"1.0.0\"\n" +
        "  package = \"icon\"\n" +
        "  icon = \"assets/branding\"\n", "test")
    @Expect(m.icon == "assets/branding")
    @Expect(m.validate().size == 0)
    // 未写 [ohos] permissions：不声明 = 沿用模板，不参与生成
    @Expect(!m.ohosPermissionsDeclared)
}

/** ① 未写 [links]：字段全空，渲染物与加入本能力之前一致（不含用户库） */
@Test
func linksAbsentKeepsFrameworkDefault(): Unit {
    let m = Manifest.fromToml(LINKS_APP_BASE, "test")
    @Expect(m.linkOhos == "")
    @Expect(m.linkDesktopLinux == "")
    @Expect(m.linkDesktopWindows == "")
    let toml = m.renderOhosEntryToml("/fw", "2.0.0")
    // 框架默认值原样收尾，没有多出空格或空项（ohos 段含 https / hilog 两个平台库）
    @Expect(toml.contains("-lpasteboard -ludmf -lohos.net.http -lhilog_ndk.z\""))
    @Expect(!toml.contains("lohbattery"))
}

/** ② 写了 [links]：用户库追加在框架默认值之后 */
@Test
func linksAppendedAfterDefault(): Unit {
    let m = Manifest.fromToml(LINKS_APP_BASE + "[links]\n  ohos = \"-lohbattery_info\"\n", "test")
    @Expect(m.linkOhos == "-lohbattery_info")
    let toml = m.renderOhosEntryToml("/fw", "2.0.0")
    @Expect(toml.contains("-lpasteboard -ludmf -lohos.net.http -lhilog_ndk.z -lohbattery_info\""))
    @Expect(m.validate().size == 0)
}

/** ③ 桌面两端各自独立：只写 linux 时 windows 段保持默认 */
@Test
func linksAreScopedPerTarget(): Unit {
    let m = Manifest.fromToml(LINKS_APP_BASE + "[links]\n  desktop-linux = \"-lcamera\"\n", "test")
    @Expect(m.linkDesktopWindows == "")
    let toml = m.renderDesktopToml("/fw", "2.0.0")
    // linux 段带上用户库，windows 段仍是默认收尾（含 crypt32：https 应用的证书库符号，issue #15）
    @Expect(toml.contains("-lcamera\""))
    @Expect(toml.contains("-lcjtbridge --subsystem=windows -lcrypt32\""))
}

/** 非法值（双引号）必须被 validate 拦下：拼进生成 toml 会造出坏文件 */
@Test
func linksRejectsDoubleQuote(): Unit {
    let m = Manifest.fromToml(LINKS_APP_BASE + "[links]\n  ohos = -lfoo\"bar\n", "test")
    let errs = m.validate()
    @Expect(errs.size > 0)
    @Expect(linksHasErr(errs, "不能含双引号"))
}

/** 未知键要报错：清单由本 CLI 生态生成与消费，拼错键应在 check 期暴露 */
@Test
func linksRejectsUnknownKey(): Unit {
    var thrown = false
    try {
        let _ = Manifest.fromToml(LINKS_APP_BASE + "[links]\n  ohosx = \"-lfoo\"\n", "test")
    } catch (e: Exception) {
        thrown = true
    }
    @Expect(thrown)
}

private func vcApp(version: String, extra: String): String {
    return "[app]\n" +
        "  id = \"com.example.vc\"\n" +
        "  name = \"vc\"\n" +
        "  version = \"" + version + "\"\n" +
        "  package = \"vc\"\n" + extra
}

/** issue #18：versionCode 可由 version 派生，并可由 [app] versionCode / version_code 显式覆盖 */
@Test
func versionCodeDerivedFromVersionAndExplicitOverride(): Unit {
    let m100 = Manifest.fromToml(vcApp("1.0.0", ""), "test")
    @Expect(m100.validate().size == 0)
    @Expect(m100.effectiveVersionCode() == 1000000)
    @Expect(m100.renderOhosAppJson("2.4.9").contains("\"versionCode\": 1000000,"))

    let m101 = Manifest.fromToml(vcApp("1.0.1", ""), "test")
    @Expect(m101.validate().size == 0)
    @Expect(m101.effectiveVersionCode() == 1000100)
    @Expect(m101.renderOhosAppJson("2.4.9").contains("\"versionCode\": 1000100,"))

    let explicit = Manifest.fromToml(vcApp("1.0.0", "  versionCode = 1000150\n"), "test")
    @Expect(explicit.appVersionCodeExplicit)
    @Expect(explicit.validate().size == 0)
    @Expect(explicit.effectiveVersionCode() == 1000150)
    @Expect(explicit.renderOhosAppJson("2.4.9").contains("\"versionCode\": 1000150,"))

    // 兼容别名 version_code 与 canonical 等价
    let alias = Manifest.fromToml(vcApp("1.0.0", "  version_code = 1000200\n"), "test")
    @Expect(alias.appVersionCodeExplicit)
    @Expect(alias.validate().size == 0)
    @Expect(alias.effectiveVersionCode() == 1000200)
    @Expect(alias.renderOhosAppJson("2.4.9").contains("\"versionCode\": 1000200,"))
    @Expect(versionCodeFromVersion("1.2.3") == 1020300)
}

/** issue #18：显式 versionCode 越界/非整数与 version 派生越界必须在 validate 拦下 */
@Test
func versionCodeRejectsOutOfRangeOrMalformed(): Unit {
    let zero = Manifest.fromToml(vcApp("1.0.0", "  versionCode = 0\n"), "test")
    @Expect(linksHasErr(zero.validate(), "versionCode"))
    let neg = Manifest.fromToml(vcApp("1.0.0", "  versionCode = -5\n"), "test")
    @Expect(linksHasErr(neg.validate(), "versionCode"))
    let big = Manifest.fromToml(vcApp("1.0.0", "  versionCode = 2147483648\n"), "test")
    @Expect(linksHasErr(big.validate(), "versionCode"))
    let hugeVersion = Manifest.fromToml(vcApp("9999.0.0", ""), "test")
    @Expect(linksHasErr(hugeVersion.validate(), "versionCode"))
    var malformed = false
    try {
        let _ = Manifest.fromToml(vcApp("1.0.0", "  versionCode = \"1000100\"\n"), "test")
    } catch (e: Exception) {
        malformed = true
    }
    @Expect(malformed)
}

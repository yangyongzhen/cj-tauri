package cli

import std.collection.*

/**
 * doctor 的 SDK/stdx 版本门禁与 --fix 提示文本用例
 *
 * 关键口径：SDK 必须 1.2.1+（1.2.0 打包 exe 到其他系统会崩），stdx 1.2.1.1 且与 SDK 同代；
 * CANGJIE_STDX 必须指 static/stdx 或 dynamic/stdx，不能是包根。这些判断必须能在不读真实
 * 环境的情况下单测，否则 doctor 的「绿」只是本机碰巧装对了。
 */
@Test
func doctorParsesCjcVersionAndEnforcesMin121(): Unit {
    let v = firstVersionParts("Cangjie Compiler: 1.2.1 (cjnative)")
    @Expect(v.size == 3)
    @Expect(v[0] == 1 && v[1] == 2 && v[2] == 1)
    @Expect(versionAtLeast(v, minSdkVersionParts()))
    @Expect(sdkVersionSupported("Cangjie Compiler: 1.2.1 (cjnative)"))
    @Expect(sdkVersionSupported("Cangjie Compiler: 1.2.2 (cjnative)"))
    @Expect(!sdkVersionSupported("Cangjie Compiler: 1.2.0 (cjnative)"))
    @Expect(!sdkVersionSupported("Cangjie Compiler: 1.1.9 (cjnative)"))
    // 1.2.0.1 仍低于 1.2.1（第四段不能把第三段抬上来）
    @Expect(!sdkVersionSupported("Cangjie Compiler: 1.2.0.1 (cjnative)"))
}

@Test
func doctorParsesVersionFromPathAndComparesNumeric(): Unit {
    let parts = firstVersionParts("/root/.cangjie/stdx/cangjie-stdx-linux-x64-1.2.1.1/linux_x86_64_cjnative/dynamic/stdx")
    @Expect(parts.size == 4)
    @Expect(parts[0] == 1 && parts[1] == 2 && parts[2] == 1 && parts[3] == 1)
    @Expect(versionAtLeast(parts, minStdxVersionParts()))
    @Expect(!versionAtLeast(firstVersionParts("cangjie-stdx-linux-x64-1.2.0.9"), minStdxVersionParts()))
    // 三段的 1.2.1 低于四段的 1.2.1.1（缺位按 0 比，不能算通过）
    @Expect(!versionAtLeast(firstVersionParts("1.2.1"), minStdxVersionParts()))
    @Expect(versionText(parts) == "1.2.1.1")
}

@Test
func doctorRejectsWrongStdxShapeAndVersion(): Unit {
    let sdk = firstVersionParts("Cangjie Compiler: 1.2.1")
    // 正确形态（路径没带版本号只校验形态，完整校验再查目录/库）
    @Expect(stdxPathShapeProblem(
        "/opt/cangjie-stdx/linux_x86_64_cjnative/dynamic/stdx", sdk).size == 0)
    // 包根、dynamic 本身而不是下面的 stdx 都拒绝
    @Expect(stdxPathShapeProblem("/opt/cangjie-stdx", sdk).size > 0)
    @Expect(stdxPathShapeProblem("/opt/cangjie-stdx/linux_x86_64_cjnative/dynamic", sdk).size > 0)
    // 旧版本拒绝
    let old = stdxPathShapeProblem(
        "/opt/cangjie-stdx-linux-x64-1.2.0.1/linux_x86_64_cjnative/static/stdx", sdk)
    @Expect(old.size > 0)
    @Expect(old.contains("低于最低"))
    // 跨代拒绝：SDK 1.3.x 与 1.2.1.1 不配套
    let mismatch = stdxPathShapeProblem(
        "/opt/cangjie-stdx-linux-x64-1.2.1.1/linux_x86_64_cjnative/dynamic/stdx",
        firstVersionParts("Cangjie Compiler: 1.3.0"))
    @Expect(mismatch.size > 0)
    @Expect(mismatch.contains("不配套"))
}

@Test
func doctorFixHintsMentionExactEnvCommands(): Unit {
    let sd = stdxExportHint("/tmp/stdx")
    @Expect(sd.contains("CANGJIE_STDX"))
    @Expect(sd.contains("/tmp/stdx"))
    @Expect(linuxDepsInstallHint().contains("libwebkit2gtk-4.1-dev"))
    @Expect(sdkDownloadHint().contains("1.2.1") || sdkDownloadHint().contains("cangjie-lang.cn"))
    @Expect(stdxDownloadHint().contains("1.2.1.1"))
    // 环境缺失 / --fix 时给仓库使用文档环境准备链接（下载与安装指引）
    @Expect(envSetupDocLink().contains("docs/使用文档.md"))
    @Expect(envSetupDocLink().contains("环境准备"))
    // 缺 libcangjie 运行时库只算 warn，不能误报成环境损坏
    var runtimeIsWarn = false
    match (missingRuntimeCheckLevel()) {
        case Warn => runtimeIsWarn = true
        case _ => ()
    }
    @Expect(runtimeIsWarn)
}

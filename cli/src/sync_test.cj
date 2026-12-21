package cli

/**
 * issue #19 回归：sync ohos 拷贝模板时不得覆盖已存在的 targets/ohos/build-profile.json5
 * （用户已配置的 signingConfigs 必须逐字节保留；只有缺失时才落模板默认）。
 */
@Test
func ohosSyncPreservesExistingBuildProfile(): Unit {
    let base = "target/test-ohos-sync-preserve"
    let tpl = joinPath(base, "tpl")
    let dst = joinPath(base, "out-with-profile")
    let dstNew = joinPath(base, "out-fresh")

    ensureDir(joinPath(tpl, "AppScope"))
    writeText(joinPath(joinPath(tpl, "AppScope"), "app.json5"), "template-app\n")
    writeText(joinPath(tpl, "build-profile.json5"), "{\n  \"signingConfigs\": []\n}\n")
    ensureDir(dst)
    let signed = "{\n  \"signingConfigs\": [{ \"certpath\": \"C:/cert.cer\", \"storeFile\": \"x.p12\" }]\n}\n"
    writeText(joinPath(dst, "build-profile.json5"), signed)

    let v = TemplateVars("vc", "vc", joinPath(base, "fw"), "", "com.example.vc", "vc")
    let count = copyOhosSkeleton(tpl, dst, v)
    @Expect(count == 2)
    @Expect(readText(joinPath(dst, "build-profile.json5")) == signed)
    @Expect(readText(joinPath(joinPath(dst, "AppScope"), "app.json5")) == "template-app\n")

    // 首次派生（目标没有 build-profile.json5）仍写入模板默认
    let countNew = copyOhosSkeleton(tpl, dstNew, v)
    @Expect(countNew == 2)
    @Expect(readText(joinPath(dstNew, "build-profile.json5")).contains("\"signingConfigs\": []"))
}

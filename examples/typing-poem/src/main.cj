package typing_poem

import std.fs.*
import cjTauri.*

/**
 * 古诗词打字练习 —— 业务装配点（RFC-002 §4.1 统一形态）
 *
 * 页面（assets/ui/index.html）、窗口尺寸、能力目录与图标都由清单 cj-tauri.toml 决定，
 * 由 `cj-tauri sync` 派生的骨架 launcher 落实；本文件只放业务：
 *   · 注册命令（诗库 / 成绩 / 自检开关 / 退出 / 取证回投）；
 *   · 把 three.js 经「预执行脚本」通道注入（document-start，排在桥 JS 之后）。
 *
 * three.js 为什么还要注入：页面由宿主以内联字符串载入（桌面 WebView2 NavigateToString、
 * 鸿蒙 ArkWeb start(html)），文档没有真实来源，`<script src="vendor/three.min.js">` 与
 * ES module 都取不到；addInitScript 注入后 `window.THREE` 直接可用，且离线可跑。
 * 资产文本走 `app.readAsset("ui/vendor/three.min.js")`（桌面读 assets/、鸿蒙读 hap rawfile）。
 */

let THREE_ASSET = "ui/vendor/three.min.js"

/** 从磁盘读文本（packed_resources.cj 的 textOrFile 回落路径用） */
func readTextFile(path: String, what: String): String {
    var bytes: Array<Byte> = []
    try {
        bytes = File.readFrom(path)
    } catch (e: Exception) {
        throw Exception("读不到${what} ${path}（${e}）——请在 examples/typing-poem 目录下启动："
            + "assets/ 按项目根相对路径读")
    }
    return String.fromUtf8(bytes)
}

/** 取 three.js：资产解析器优先（桌面 assets/ 读盘、鸿蒙 rawfile），读不到回落内嵌/磁盘 */
func loadThree(app: TauriApp): String {
    match (app.readAsset(THREE_ASSET)) {
        case Some(t) => return t
        case None => return textOrFile(PACKED_THREE_B64, "assets/" + THREE_ASSET, "three.js")
    }
}

public func build(): AppSpec {
    eprintln("[typing] build start（业务包 typing_poem）")

    // 素材自检：汉字数与拼音音节数逐行对齐（写错就在启动日志里喊，别等小朋友打到那一个字）
    let bad = checkPoemData()
    if (bad > 0) {
        eprintln("[typing] 素材有 ${bad} 处对不上：游戏里会在那些字上卡住，请先修 src/poems.cj")
    }

    let spec = AppSpec()
        .window(WindowConfig("古诗词打字练习", 1180, 780))
        .wire({ app =>
            let store = ScoreStore(app)
            app.register("poem:list", PoemListCommand())
            app.register("score:save", ScoreSaveCommand(store))
            app.register("score:list", ScoreListCommand(store))
            app.register("typing:config", TypingConfigCommand(app))
            app.register("report", ReportCommand())
            app.register("typing:quit", QuitCommand(app))

            // three.js 经预执行脚本通道注入（document-start，早于页面脚本）
            let three = loadThree(app)
            match (app.hostOf("main")) {
                case Some(host) =>
                    host.addInitScript(three)
                    eprintln("[typing] three.js 已注册为预执行脚本（${three.size} 字节，r160 UMD）")
                case None =>
                    eprintln("[typing] 默认窗口未登记，three.js 注入跳过")
            }
        })
    spec.name = "古诗词打字练习"
    return spec
}

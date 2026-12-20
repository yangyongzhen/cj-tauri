package typing_english

import std.fs.*
import cjTauri.*

/**
 * 小学英语打字练习 —— 业务装配点（RFC-002 §4.1 统一形态）
 *
 * 页面（assets/ui/index.html）、窗口尺寸、能力目录与图标都由清单 cj-tauri.toml 决定，
 * 由 `cj-tauri sync` 派生的骨架 launcher 落实；本文件只放业务：
 *   · 素材自检（词形 / 音标 / 中文 / 去重）；
 *   · 注册命令（词库 / 成绩 / 自检开关 / 退出 / 取证回投）。
 *
 * 本示例不引第三方前端库（纯 2D DOM，释义浮窗用 CSS 动画），所以不需要 initScript 注入。
 */

/** 从磁盘读文本（packed_resources.cj 的 textOrFile 回落路径用） */
func readTextFile(path: String, what: String): String {
    var bytes: Array<Byte> = []
    try {
        bytes = File.readFrom(path)
    } catch (e: Exception) {
        let msg = "读不到${what} ${path}（${e}）——请在 examples/typing-english 目录下启动：assets/ 按项目根相对路径读"
        throw Exception(msg)
    }
    return String.fromUtf8(bytes)
}

public func build(): AppSpec {
    eprintln("[english] build start（业务包 typing_english）")

    // 素材自检：单词只含小写字母、中文与音标不为空、全局不重复（写错就在启动日志里喊，
    // 别等小朋友打到那个词才发现它永远打不完）
    let bad = checkWordData()
    if (bad > 0) {
        eprintln("[english] 素材有 ${bad} 处问题：游戏里会在那些词上卡住，请先修 src/words.cj")
    }

    let spec = AppSpec()
        .window(WindowConfig("小学英语打字练习", 1200, 800))
        .wire({ app =>
            let store = ScoreStore(app)
            app.register("word:list", WordListCommand())
            app.register("score:save", ScoreSaveCommand(store))
            app.register("score:list", ScoreListCommand(store))
            app.register("typing:config", TypingConfigCommand(app))
            app.register("report", ReportCommand())
            app.register("typing:quit", QuitCommand(app))
            eprintln("[english] 词库 ${lessons().size} 课 / ${totalWords()} 个词")
        })
    spec.name = "小学英语打字练习"
    return spec
}

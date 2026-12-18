package dicing_simulator

import std.fs.*
import stdx.encoding.json.*
import cjTauri.*

/**
 * 双轴划片机 3D 模拟（cj-tauri 示例）
 *
 * 解决什么：新机器还没造出来，六个轴（X / Y1 / Y2 / Z1 / Z2 / T）怎么动、工件怎么走、
 * 会不会互相干涉，光看图纸不直观。这个示例用 three.js 建一台参数化双主轴划片机的 3D 模型，
 * 页面上点动每个轴、实时看运动与干涉高亮——**机械实物出来之前先把运动逻辑跑通**。
 *
 * 三件套各管一段（与其他示例同一套分工）：
 *   · 仓颉侧：运动学模型 `src/machine.cj`（轴限位 / 几何 / 工件 / 干涉判定）+ 命令层 `src/commands.cj`；
 *   · 前端：`ui/index.html`，一个文件里包含样式、three.js 场景、轴控制面板与实时干涉高亮（零 Node、无构建）；
 *   · three.js：`ui/vendor/three.min.js`，经 `addInitScript()` 注入（理由见下，与 typing-poem 同）。
 *
 * 为什么页面与 three.js 都按**相对路径从项目根读**：`capabilities/` 是同一套约定，
 * 启动器（`run.sh` / `run.bat`）负责把工作目录切到本示例目录，应用只按相对路径取。
 *
 * 唯一的例外是**单文件打包产物**：页面 / three.js / 能力清单由打包脚本以 base64 内嵌
 * （见 `src/packed_assets.cj` 与 `src/packed_resources.cj`），产物只有一个 exe。
 * 两条路的差别只在「字节从哪来」，玩法与命令一行不改。
 *
 * three.js 经「预执行脚本」通道注入（document-start，排在桥 JS 之后）——页面是 run(html)
 * 的内联来源，Windows 下由 `NavigateToString` 载入，**没有真实来源**（origin 是 opaque），
 * 相对 `<script src>` 与 ES module 都不成立；`addInitScript()` 是现成的 document-start 通道，
 * 整份 UMD 注入后页面里 `window.THREE` 直接可用，两平台语义一致且离线可跑。
 * 这也是选 r160 的原因：它是最后一个带 UMD 构建的版本。
 */

let UI_PATH = "ui/index.html"
let THREE_PATH = "ui/vendor/three.min.js"

/** 从磁盘读文本：读不到就把「请在哪个目录启动」写进异常里（工作目录是这类问题的第一嫌疑） */
func readTextFile(path: String, what: String): String {
    var bytes: Array<Byte> = []
    try {
        bytes = File.readFrom(path)
    } catch (e: Exception) {
        throw Exception("读不到${what} ${path}（${e}）——请在 examples/dicing-simulator 目录下启动：capabilities/、ui/ 都按项目根相对路径读")
    }
    return String.fromUtf8(bytes)
}

main(): Int64 {
    eprintln("[dicing] main start")

    // 字节从哪来有两条路，玩法一行不改：
    //   · 仓库内构建：`src/packed_assets.cj` 的三个常量为空 ⇒ 按相对路径从 ui/ 读盘；
    //   · 单文件打包：打包脚本把三个常量替换成 base64 ⇒ 页面与 three.js 都在二进制里。
    let html = textOrFile(PACKED_UI_B64, UI_PATH, "前端页面")
    let three = textOrFile(PACKED_THREE_B64, THREE_PATH, "three.js")

    var app = TauriApp().window(WindowConfig("双轴划片机 3D 模拟 · cj-tauri", 1280, 820))

    // 运动学模型：仓颉侧唯一真相源，所有命令共享同一个实例（命令跑在 worker 线程，
    // 框架保证同命令串行由 registerSerial 决定——这里各轴命令天然无共享写竞争需求，
    // 用普通 register 即可；将来要「多轴协同插补」再换 registerSerial）。
    let machine = DicingMachine()
    app.register("machine:config", MachineConfigCommand(machine))
    app.register("machine:getState", MachineGetStateCommand(machine))
    app.register("axis:move", AxisMoveCommand(machine))
    app.register("axis:jog", AxisJogCommand(machine))
    app.register("machine:home", MachineHomeCommand(machine))
    app.register("machine:setWorkpiece", MachineSetWorkpieceCommand(machine))
    app.register("machine:checkCollision", MachineCheckCollisionCommand(machine))
    app.register("report", ReportCommand())
    app.register("dicing:quit", DicingQuitCommand(app))

    // 能力清单：内嵌优先（打包产物没有随行的 capabilities/），否则交给 run() 自动扫描目录。
    // 框架契约是「显式挂载即不自动扫描」，所以两条路互斥、不会叠加或打架。
    if (PACKED_CAPS_B64.size > 0) {
        // 打包器把每个 capabilities/*.json 各自 base64、再用 "," 拼起来；逐个挂载。
        var n: Int64 = 0
        for (part in splitBy(PACKED_CAPS_B64, 44u8)) {
            app.addCapabilityJson(JsonValue.fromStr(decodeBase64(part)))
            n += 1
        }
        eprintln("[dicing] 能力清单来自内嵌资源（${n} 份，共 ${PACKED_CAPS_B64.size} 字节 base64）")
    }

    app.webviewHost().addInitScript(three)
    eprintln("[dicing] three.js 已注册为预执行脚本（${three.size} 字节，r160 UMD）")
    eprintln("[dicing] 前端页面已载入：${UI_PATH}（${html.size} 字节）")

    app.run(html)
    eprintln("[dicing] after run")
    return 0
}

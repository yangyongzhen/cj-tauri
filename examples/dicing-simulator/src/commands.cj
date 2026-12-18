package dicing_simulator

import std.env.*
import std.collection.*
import stdx.encoding.json.*
import cjTauri.*

/**
 * 双轴划片机模拟的命令层
 *
 * 分工刻意——**轴位置与干涉判定都在仓颉侧（DicingMachine 持有）**，页面只经 invoke 调：
 *   · `machine:config`        几何常量 + 轴定义 + 当前状态，页面据此建 3D 场景与控制面板；
 *   · `machine:getState`     拉一次全状态（页面启动 / 刷新用）；
 *   · `axis:move` / `axis:jog`  权威运动接口：限位校验在这里做，页面按钮/滑块调它；
 *   · `machine:home`         全轴回零；
 *   · `machine:setWorkpiece` 装卸/调整工件；
 *   · `machine:checkCollision` 编程式干涉判定（页面逐帧高亮用本地 AABB，这里是权威复核）；
 *   · `report` / `dicing:quit` 端到端取证通道与退出，与仓内其他示例同一套。
 *
 * 命令跑在 worker 线程（框架异步分发，AGENTS §2），所以这里**只改 DicingMachine 的内存状态**、
 * 不碰宿主 UI；状态回投由框架经 promise 完成，页面拿到新状态再驱动 three.js 动画。
 */

// ---------------------------------------------------------------- 参数读取
// （与 typing-poem 同一套容错：页面可控的 args 什么都可能传进来）

func argString(args: JsonObject, key: String, fallback: String): String {
    match (args.get(key)) {
        case Some(v) =>
            match (v.kind()) {
                case JsonKind.JsString => return v.asString().getValue()
                case _ => return fallback
            }
        case None => return fallback
    }
}

func argFloat(args: JsonObject, key: String, fallback: Float64): Float64 {
    match (args.get(key)) {
        case Some(v) =>
            match (v.kind()) {
                case JsonKind.JsFloat => return v.asFloat().getValue()
                case JsonKind.JsInt => return Float64(v.asInt().getValue())
                case _ => return fallback
            }
        case None => return fallback
    }
}

func argBool(args: JsonObject, key: String, fallback: Bool): Bool {
    match (args.get(key)) {
        case Some(v) =>
            match (v.kind()) {
                case JsonKind.JsBool => return v.asBool().getValue()
                case _ => return fallback
            }
        case None => return fallback
    }
}

/** 校验轴名合法：非法直接抛（命令层捕获成业务错误回前端） */
func requireAxis(m: DicingMachine, name: String): Unit {
    match (m.axes.get(name)) {
        case Some(_) => ()
        case None => throw Exception("未知轴：${name}（合法：X/Y1/Z1/Y2/Z2/T）")
    }
}

// ---------------------------------------------------------------- 命令

/** `machine:config`：几何 + 轴定义 + 当前状态 + 自检开关，页面一次性拉全 */
public class MachineConfigCommand <: CommandHandler {
    private let machine: DicingMachine

    public init(machine: DicingMachine) {
        this.machine = machine
    }

    public func handle(cmd: String, args: JsonObject, ipc: IpcContext): JsonValue {
        let _ = cmd
        let _ = args
        let o = JsonObject()
        o.put("geometry", DicingMachine.geometryJson())
        o.put("state", this.machine.stateJson())
        o.put("selfCheck", JsonBool(selfCheckEnabled()))
        o.put("three", JsonString("r160"))
        eprintln("[dicing] machine:config -> 六轴 + 工件（window=${ipc.window}）")
        return o
    }
}

/** `machine:getState`：当前全状态（轴位置 + 工件 + 实时干涉对） */
public class MachineGetStateCommand <: CommandHandler {
    private let machine: DicingMachine

    public init(machine: DicingMachine) {
        this.machine = machine
    }

    public func handle(cmd: String, args: JsonObject, ipc: IpcContext): JsonValue {
        let _ = cmd
        let _ = args
        let o = this.machine.stateJson()
        o.put("collisions", collisionPairsJson(this.machine))
        eprintln("[dicing] machine:getState（window=${ipc.window}）")
        return o
    }
}

/** `axis:move`：绝对运动 { axis, target } -> { name, position, blocked, collisions } */
public class AxisMoveCommand <: CommandHandler {
    private let machine: DicingMachine

    public init(machine: DicingMachine) {
        this.machine = machine
    }

    public func handle(cmd: String, args: JsonObject, ipc: IpcContext): JsonValue {
        let _ = cmd
        let name = argString(args, "axis", "")
        requireAxis(this.machine, name)
        let target = argFloat(args, "target", 0.0)
        let (pos, blocked) = this.machine.moveTo(name, target)
        eprintln("[dicing] axis:move ${name} -> ${pos}（目标 ${target}，限位拦截=${blocked}，window=${ipc.window}）")
        let o = JsonObject()
        o.put("name", JsonString(name))
        o.put("position", JsonFloat(pos))
        o.put("blocked", JsonBool(blocked))
        o.put("collisions", collisionPairsJson(this.machine))
        return o
    }
}

/** `axis:jog`：点动 { axis, delta } -> { name, position, blocked, collisions } */
public class AxisJogCommand <: CommandHandler {
    private let machine: DicingMachine

    public init(machine: DicingMachine) {
        this.machine = machine
    }

    public func handle(cmd: String, args: JsonObject, ipc: IpcContext): JsonValue {
        let _ = cmd
        let name = argString(args, "axis", "")
        requireAxis(this.machine, name)
        let delta = argFloat(args, "delta", 0.0)
        let (pos, blocked) = this.machine.jog(name, delta)
        let sign = if (delta >= 0.0) { "+" } else { "" }
        eprintln("[dicing] axis:jog ${name} ${sign}${delta} -> ${pos}（限位拦截=${blocked}，window=${ipc.window}）")
        let o = JsonObject()
        o.put("name", JsonString(name))
        o.put("position", JsonFloat(pos))
        o.put("blocked", JsonBool(blocked))
        o.put("collisions", collisionPairsJson(this.machine))
        return o
    }
}

/** `machine:home`：全轴回零 -> { state, collisions } */
public class MachineHomeCommand <: CommandHandler {
    private let machine: DicingMachine

    public init(machine: DicingMachine) {
        this.machine = machine
    }

    public func handle(cmd: String, args: JsonObject, ipc: IpcContext): JsonValue {
        let _ = cmd
        let _ = args
        this.machine.homeAll()
        eprintln("[dicing] machine:home 全轴回零（window=${ipc.window}）")
        let o = JsonObject()
        o.put("state", this.machine.stateJson())
        o.put("collisions", collisionPairsJson(this.machine))
        return o
    }
}

/** `machine:setWorkpiece`：装卸/调整工件 { radius?, thickness?, loaded?, xOffset? } */
public class MachineSetWorkpieceCommand <: CommandHandler {
    private let machine: DicingMachine

    public init(machine: DicingMachine) {
        this.machine = machine
    }

    public func handle(cmd: String, args: JsonObject, ipc: IpcContext): JsonValue {
        let _ = cmd
        let cur = this.machine.workpiece
        let radius = argFloat(args, "radius", cur.radius)
        let thickness = argFloat(args, "thickness", cur.thickness)
        let loaded = argBool(args, "loaded", cur.loaded)
        let xOffset = argFloat(args, "xOffset", cur.xOffset)
        if (radius <= 0.0) { throw Exception("工件半径必须为正") }
        if (thickness <= 0.0) { throw Exception("工件厚度必须为正") }
        this.machine.setWorkpiece(radius, thickness, loaded, xOffset)
        eprintln("[dicing] machine:setWorkpiece 半径=${radius} 厚=${thickness} 装载=${loaded} 偏置=${xOffset}（window=${ipc.window}）")
        let o = JsonObject()
        o.put("workpiece", this.machine.workpiece.toJson())
        o.put("collisions", collisionPairsJson(this.machine))
        return o
    }
}

/** `machine:checkCollision`：编程式干涉判定 -> { collisions: [[a,b],...], boxes: [...] } */
public class MachineCheckCollisionCommand <: CommandHandler {
    private let machine: DicingMachine

    public init(machine: DicingMachine) {
        this.machine = machine
    }

    public func handle(cmd: String, args: JsonObject, ipc: IpcContext): JsonValue {
        let _ = cmd
        let _ = args
        let hits = this.machine.checkCollision()
        eprintln("[dicing] machine:checkCollision -> ${hits.size} 对冲突（window=${ipc.window}）")
        let o = JsonObject()
        o.put("collisions", collisionPairsJson(this.machine))
        let boxArr = ArrayList<JsonValue>()
        for (b in this.machine.collisionBoxes()) { boxArr.add(b.toJson()) }
        o.put("boxes", JsonArray(boxArr))
        return o
    }
}

/** `report`：页面把验证结果回传，仓颉侧打 stderr（端到端验证闭环） */
public class ReportCommand <: CommandHandler {
    public init() {}

    public func handle(cmd: String, args: JsonObject, ipc: IpcContext): JsonValue {
        let _ = cmd
        let _ = ipc
        let line = argString(args, "line", "")
        eprintln("[frontend] " + line)
        return JsonBool(true)
    }
}

/** `dicing:quit`：页面退出按钮 / 自检跑完收尾——走应用级 quit（收全部窗口） */
public class DicingQuitCommand <: CommandHandler {
    private let app: TauriApp

    public init(app: TauriApp) {
        this.app = app
    }

    public func handle(cmd: String, args: JsonObject, ipc: IpcContext): JsonValue {
        let _ = cmd
        let _ = args
        eprintln("[dicing] 页面请求退出（window=${ipc.window}）")
        this.app.quit()
        return JsonBool(true)
    }
}

// ---------------------------------------------------------------- 辅助

/** 自检模式：run.sh selfcheck 时设 CJ_DICING_SELFCHECK=1，页面自己把各轴点动一轮 */
func selfCheckEnabled(): Bool {
    match (getVariable("CJ_DICING_SELFCHECK")) {
        case Some(v) => return v == "1"
        case None => return false
    }
}

/** 把当前干涉对序列化成 [[ownerA, ownerB], ...]（命令回投与 getState 共用） */
func collisionPairsJson(m: DicingMachine): JsonValue {
    let arr = ArrayList<JsonValue>()
    for ((a, b) in m.checkCollision()) {
        let pair = ArrayList<JsonValue>()
        pair.add(JsonString(a))
        pair.add(JsonString(b))
        arr.add(JsonArray(pair))
    }
    return JsonArray(arr)
}

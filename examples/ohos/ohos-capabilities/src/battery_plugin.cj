package ohosCapabilities

import cjTauri.*
import std.collection.*
import stdx.encoding.json.*

/*
 * 自定义插件：读取设备电量（battery:level / battery:plugged）
 *
 * 为什么落在应用侧而不是框架内置插件：电量是纯数据能力，不碰宿主句柄也不要求 UI 线程，
 * 按 docs/实战-自定义插件读取设备电量.md 的落点判据写成应用侧插件即可。
 *
 * 为什么走 FFI 直连系统 .so：仓颉 SDK 6.1 没有 battery 绑定（api/lib 下没有 ohos.batteryinfo），
 * 设备上能用的只有 BasicServicesKit 的原生 C API（ohbattery_info.h，@since 13）：
 *   int32_t OH_BatteryInfo_GetCapacity();                 // 0..100
 *   BatteryInfo_BatteryPluggedType OH_BatteryInfo_GetPluggedType();
 * 符号要进最终链接（targets/ohos/entry 的模块 .so），所以清单 [links] ohos 必须带
 * -lohbattery_info——漏了编译期一行错都不报，启动即因未解析符号 SIGSEGV。
 */

/* ---------- 原生声明：只有鸿蒙的构建会包含它们 ---------- */
@When[env == "ohos"]
@C
foreign func OH_BatteryInfo_GetCapacity(): Int32

@When[env == "ohos"]
@C
foreign func OH_BatteryInfo_GetPluggedType(): Int32

/* ---------- 取数：两端各一份 ----------
 * 注意 @When 只能标在声明上，不能标在语句块上，所以按平台写两份同名函数。
 * 桌面分支如实拒绝（CommandException），不回 0——否则前端拿到 0% 电量看起来像设备没电了。 */

@When[env == "ohos"]
func batteryLevel(): JsonValue {
    // 仓颉编译器要求原生函数调用在 unsafe 上下文（SDK 6.1 / cjc 1.1.3 实测）
    return JsonInt(Int64(unsafe { OH_BatteryInfo_GetCapacity() }))
}

@When[env != "ohos"]
func batteryLevel(): JsonValue {
    throw CommandException("battery: reads the device battery; HarmonyOS only")
}

@When[env == "ohos"]
func batteryPlugged(): JsonValue {
    // 0 = 未插电, 1 = AC, 2 = USB, 3 = 无线, 4 = 未知（对应 ohbattery_info.h 里的枚举顺序）
    return JsonInt(Int64(unsafe { OH_BatteryInfo_GetPluggedType() }))
}

@When[env != "ohos"]
func batteryPlugged(): JsonValue {
    throw CommandException("battery: reads the device battery; HarmonyOS only")
}

/* ---------- 命令处理器 ---------- */
public class BatteryCommands <: CommandHandler {
    public init() {}

    public func handle(cmd: String, args: JsonObject, ipc: IpcContext): JsonValue {
        let _ = args
        let _ = ipc
        // 注意：handler 收到的 cmd 是**全名**（框架补过前缀），不是 commands() 里的短名
        match (cmd) {
            case "battery:level" => return batteryLevel()
            case "battery:plugged" => return batteryPlugged()
            case _ => throw CommandException("battery: unknown command " + cmd)
        }
    }
}

/* ---------- 插件本体 ---------- */
public class BatteryPlugin <: Plugin {
    public init() {}

    public func name(): String {
        return "battery"
    }

    public func commands(): HashMap<String, CommandHandler> {
        let m = HashMap<String, CommandHandler>()
        m.add("level", BatteryCommands())
        m.add("plugged", BatteryCommands())
        return m
    }
}

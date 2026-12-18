package dicing_simulator

import std.collection.*
import stdx.encoding.json.*

/**
 * 双轴划片机的运动学模型（仓颉侧持有，前端只经 invoke 取用）
 *
 * 为什么模型在仓颉侧而不是页面里算：用户要的「控制各轴运动的接口」是一套**权威命令面**——
 * 限位校验、干涉判定、状态查询都该有一个唯一真相源，前端（three.js）只负责把它画出来。
 * 页面自己再存一份轴位置就会和宿漂移（和 typing-poem 把诗库放仓颉侧同一个理由）。
 *
 * 轴系布局（与用户确认的「双切割头独立 Y+Z」；站在上料区面向切割区时，右侧是 Y1、左侧是 Y2）：
 *   · X   —— 工件工作台的进给轴（工件/晶圆随台在 X 向移动；X=0 进料区，X≈600 远端切割区）；
 *   · Y1 / Z1 —— 右侧切割头：Y1 是滑座沿 Y 向定位，Z1 是主轴切深（向下为正）；
 *   · Y2 / Z2 —— 左侧切割头，与右侧独立；
 *   · T   —— 吸盘回转台（12 英寸晶圆绕竖直轴旋转，装在 X 工作盘上）。
 *
 * 坐标系约定（与前端 three.js 场景一致，画面里直觉可读）：
 *   · 面向切割区：世界 +X 是画面右侧，世界 +Z 朝向操作者（上料端）；
 *   · 机器 X → 世界 -Z（进料端 X=0 在近端 +Z，X=600 到达远端切割区 Z=0）；
 *   · 机器 Y → 世界 X（右侧 Y1=0 在最右侧 +280，向中央增大；左侧 Y2=0 在最左侧 -280，向中央增大）；
 *   · 机器 Z（切深，向下为正）→ 世界 -Y（竖直向下）；
 *   · 机器 T（绕竖直轴）→ 随 X 工作盘绕世界 Y 轴旋转。
 * 单位一律 mm，角度一律度（deg）。
 *
 * 干涉判定用 **AABB（轴对齐包围盒）近似**：每个运动部件在「当前轴位姿」下算一个世界空间
 * 包围盒，两两求交。这是实时高亮够用的精度（用户选的「实时运动高亮」），不是精确扫掠体——
 * 精确包络检测留作后续接口（见 checkCollision 的注释）。
 */

// ---------------------------------------------------------------- 几何常量（mm）
//
// 这些是「一台典型双主轴划片机」的合理默认尺寸，做成常量集中放，将来要适配具体机型
// 只改这一处。前端 machine:config 会拿到同一份，两边不会漂移。

/** 工作台（X 进给）总行程：X=0 是前端进料位，正向进入远端切割区 */
let X_STROKE: Float64 = 700.0

/** 切割区在 X 轴上的位置：从进料端前进约 600 mm 到达远端龙门 */
let X_CUT_ZONE: Float64 = 600.0

/** 每个 Y 轴的总行程；面向切割区时右侧 Y1 与左侧 Y2 各自从外侧 0 向中央定位 */
let Y_STROKE: Float64 = 560.0
let Y_HALF_STROKE: Float64 = 280.0

/** 主轴切深（Z）行程：0（最高/退刀）到 Z_STROKE（最深/切到工件） */
let Z_STROKE: Float64 = 30.0

/** T 轴（工件旋转）范围：0 到 T_RANGE 度（分度台通常单向往返或连续，这里给 0..360） */
let T_RANGE: Float64 = 360.0

/** 工件（晶圆）默认 12 英寸（Φ300，半径 150mm）与厚度（示意 2mm） */
let WAFER_RADIUS_DEFAULT: Float64 = 150.0
let WAFER_THICKNESS_DEFAULT: Float64 = 2.0

/** 刀片（切割盘）半径与厚度 */
let BLADE_RADIUS: Float64 = 25.0
let BLADE_THICKNESS: Float64 = 1.2

/** 切割头滑座（carriage）包围盒半尺寸，用于干涉判定 */
let CARRIAGE_HALF: Float64 = 30.0

/** 滑座竖直半高（收窄到 30：45 会让滑座 AABB 向下伸进刀片、回零即「自身干涉」） */
let CARRIAGE_HALF_H: Float64 = 30.0

/**
 * Z=0（退刀/安全高位）时的刀片中心世界 Y。
 * 刀片中心 = SPINDLE_BASE_Y - Z（Z 是切深，向下为正）；刀片半径 25、默认晶圆顶面 y=20，
 * 故 Z=0 时刀底在工件顶面上方 22mm，Z 降到 ≈22mm 刀刃才接触晶圆顶面并触发干涉。
 */
let SPINDLE_BASE_Y: Float64 = 67.0

/** 滑座中心 = 刀片中心 + CARRIAGE_RISE（滑座挂在刀片正上方，底面贴刀片顶不重叠） */
let CARRIAGE_RISE: Float64 = 60.0

/** 真空吸盘（chuck）半径 170mm：可承托 12 英寸（Φ300，半径 150mm）晶圆；盘厚 18mm */
let CHUCK_HALF_X: Float64 = 170.0
let CHUCK_HALF_Z: Float64 = 170.0
let CHUCK_THICKNESS: Float64 = 18.0

/** 机架底座的台面高度（工件底面所在的世界 Y）：工作台进给在它之上 */
let TABLE_TOP_Y: Float64 = 0.0

// ---------------------------------------------------------------- 轴定义

/**
 * 一根轴：当前位置、软限位、回零位置、点动步长
 *
 * public 是必须的——它作为命令构造参数 / 状态序列化出现在跨包可见的 API 上
 * （子包单测要直接构造，AGENTS §2）。
 */
public class Axis {
    public let name: String          // "X" / "Y1" / "Z1" / ...
    public let label: String         // 中文名（UI 显示）
    public let min: Float64          // 软下限（mm 或 deg）
    public let max: Float64          // 软上限
    public let home: Float64         // 回零位置
    public let jogStep: Float64     // 单次点动步长
    public var position: Float64     // 当前位置（受限位约束）

    init(name: String, label: String, min: Float64, max: Float64, home: Float64, jogStep: Float64) {
        this.name = name
        this.label = label
        this.min = min
        this.max = max
        this.home = home
        this.jogStep = jogStep
        this.position = home
    }

    /** 把位置夹进软限位：越界不抛异常，夹到边界（命令层据此判断「是否被限位拦住」） */
    func clamp(v: Float64): Float64 {
        if (v < this.min) { return this.min }
        if (v > this.max) { return this.max }
        return v
    }

    /** 序列化给前端：{ name, label, min, max, home, jogStep, position } */
    func toJson(): JsonObject {
        let o = JsonObject()
        o.put("name", JsonString(this.name))
        o.put("label", JsonString(this.label))
        o.put("min", JsonFloat(this.min))
        o.put("max", JsonFloat(this.max))
        o.put("home", JsonFloat(this.home))
        o.put("jogStep", JsonFloat(this.jogStep))
        o.put("position", JsonFloat(this.position))
        return o
    }
}

// ---------------------------------------------------------------- 工件

/**
 * 工件（晶圆）：半径、厚度、是否装载、在工作盘纵向上的 X 偏置
 *
 * 工件坐在 X 工作台上，所以工件的世界 Z = 工作盘纵向位置 + 工件偏置；
 * 工件绕竖直轴的旋转 = T 轴位置。
 */
public class Workpiece {
    public var radius: Float64
    public var thickness: Float64
    public var loaded: Bool          // 台上有没有装工件
    public var xOffset: Float64     // 工件相对工作盘中心的纵向 X 偏置（mm）

    init(radius: Float64, thickness: Float64, loaded: Bool, xOffset: Float64) {
        this.radius = radius
        this.thickness = thickness
        this.loaded = loaded
        this.xOffset = xOffset
    }

    func toJson(): JsonObject {
        let o = JsonObject()
        o.put("radius", JsonFloat(this.radius))
        o.put("thickness", JsonFloat(this.thickness))
        o.put("loaded", JsonBool(this.loaded))
        o.put("xOffset", JsonFloat(this.xOffset))
        return o
    }
}

// ---------------------------------------------------------------- 干涉对（AABB 近似）

/**
 * 一个参与干涉检测的运动部件，在给定轴位姿下的世界空间 AABB
 *
 * 只建「会动、且可能互相碰 / 碰工件」的部件——机架、导轨这类静态结构第一版不参与
 * （它们永远不碰运动件），留接口后续可加。每个部件给一个中心点 + 半尺寸。
 */
public class CollisionBox {
    public let owner: String        // 属于哪个轴/部件，如 "blade1" / "carriage1" / "wafer"
    public var cx: Float64          // 世界中心 X
    public var cy: Float64          // 世界中心 Y（竖直，向上为正）
    public var cz: Float64          // 世界中心 Z
    public var hx: Float64          // X 半尺寸
    public var hy: Float64          // Y 半尺寸
    public var hz: Float64          // Z 半尺寸

    init(owner: String, cx: Float64, cy: Float64, cz: Float64, hx: Float64, hy: Float64, hz: Float64) {
        this.owner = owner
        this.cx = cx
        this.cy = cy
        this.cz = cz
        this.hx = hx
        this.hy = hy
        this.hz = hz
    }

    /** 与另一个 AABB 是否相交（轴对齐：三轴区间都重叠才算撞） */
    func intersects(other: CollisionBox): Bool {
        if (abs(this.cx - other.cx) > this.hx + other.hx) { return false }
        if (abs(this.cy - other.cy) > this.hy + other.hy) { return false }
        if (abs(this.cz - other.cz) > this.hz + other.hz) { return false }
        return true
    }

    func toJson(): JsonObject {
        let o = JsonObject()
        o.put("owner", JsonString(this.owner))
        o.put("cx", JsonFloat(this.cx))
        o.put("cy", JsonFloat(this.cy))
        o.put("cz", JsonFloat(this.cz))
        o.put("hx", JsonFloat(this.hx))
        o.put("hy", JsonFloat(this.hy))
        o.put("hz", JsonFloat(this.hz))
        return o
    }
}

/** 取浮点绝对值：std 没有顶层 abs(Float64) 时自己包一个（避免依赖猜错） */
func abs(x: Float64): Float64 {
    if (x < 0.0) { return -x }
    return x
}

// ---------------------------------------------------------------- 机器模型

/**
 * 双轴划片机：持有六根轴 + 工件，提供运动、回零、干涉判定
 *
 * 这是仓颉侧的**唯一真相源**。前端每次动轴都经命令调到这里，这里校验限位、更新位置、
 * 回投新状态；干涉也由这里按当前位姿算（前端另有一份实时 AABB 用于逐帧高亮，
 * 但「权威判定」以这里为准——machine:checkCollision 是编程接口）。
 */
public class DicingMachine {
    public let axes: HashMap<String, Axis>
    public var workpiece: Workpiece
    private let order: ArrayList<String>   // 轴的显示/遍历顺序

    init() {
        this.axes = HashMap<String, Axis>()
        this.order = ArrayList<String>()
        this.workpiece = Workpiece(WAFER_RADIUS_DEFAULT, WAFER_THICKNESS_DEFAULT, true, 0.0)
        // X：工作盘从前端进料位 X=0 向远端切割区 X=600 进给，700 为最大行程
        this.addAxis(Axis("X", "工作盘进给 X", 0.0, X_STROKE, 0.0, 10.0))
        // Y1 / Z1：面向切割区右侧主轴，Y1=0 在最右侧，正向向中央移动
        this.addAxis(Axis("Y1", "右侧主轴定位 Y1", 0.0, Y_STROKE, 0.0, 10.0))
        this.addAxis(Axis("Z1", "右侧主轴切深 Z1", 0.0, Z_STROKE, 0.0, 5.0))
        // Y2 / Z2：面向切割区左侧主轴，Y2=0 在最左侧，正向向中央移动
        this.addAxis(Axis("Y2", "左侧主轴定位 Y2", 0.0, Y_STROKE, 0.0, 10.0))
        this.addAxis(Axis("Z2", "左侧主轴切深 Z2", 0.0, Z_STROKE, 0.0, 5.0))
        // T：工件旋转分度台，0..T_RANGE
        this.addAxis(Axis("T", "工件旋转 T", 0.0, T_RANGE, 0.0, 5.0))
    }

    private func addAxis(a: Axis): Unit {
        this.axes.add(a.name, a)
        this.order.add(a.name)
    }

    /** 取某根轴的当前位置；轴名不存在抛异常（命令层会捕获成业务错误） */
    func positionOf(name: String): Float64 {
        match (this.axes.get(name)) {
            case Some(a) => return a.position
            case None => throw Exception("未知轴：${name}")
        }
    }

    /**
     * 绝对运动：把某轴移到 target（夹进软限位）
     *
     * 返回 (实际落位, 是否被限位拦截)。命令层据此回投「到点了没有」。
     */
    func moveTo(name: String, target: Float64): (Float64, Bool) {
        match (this.axes.get(name)) {
            case Some(a) =>
                let clamped = a.clamp(target)
                let blocked = (clamped != target)
                a.position = clamped
                return (clamped, blocked)
            case None => throw Exception("未知轴：${name}")
        }
    }

    /** 点动：在当前位置上加 delta（同样夹限位） */
    func jog(name: String, delta: Float64): (Float64, Bool) {
        match (this.axes.get(name)) {
            case Some(a) => return this.moveTo(name, a.position + delta)
            case None => throw Exception("未知轴：${name}")
        }
    }

    /** 全部回零：所有轴回到各自 home */
    func homeAll(): Unit {
        for (name in this.order) {
            match (this.axes.get(name)) {
                case Some(a) => a.position = a.home
                case None => ()
            }
        }
    }

    /** 设置工件（半径/厚度/装载/偏置）；参数缺省沿用现值由命令层补 */
    func setWorkpiece(radius: Float64, thickness: Float64, loaded: Bool, xOffset: Float64): Unit {
        this.workpiece = Workpiece(radius, thickness, loaded, xOffset)
    }

    // ------------------------------------------------ 位姿 → 世界 AABB

    /**
     * 按当前轴位姿算每个运动部件的世界空间 AABB
     *
     * 部件清单（第一版，只含会动且可能互碰的）：
     *   · blade1 / blade2     —— 两个切割刀片（最易碰工件、互碰）
     *   · carriage1 / 2     —— 两个切割头滑座（大块，可能碰工件/对面头）
     *   · wafer             —— 工件（被刀片切、被滑座碰）
     *
     * 世界坐标映射：机器X→世界-Z（进料端在 +Z，切割区 Z=0），机器Y→世界X（左右定位），
     * 机器Z(切深向下)→世界-Y，T→绕世界Y旋转。工件坐在随 X 进给的工作盘上。
     */
    func collisionBoxes(): ArrayList<CollisionBox> {
        let out = ArrayList<CollisionBox>()
        let x = this.positionOf("X")
        let y1 = this.positionOf("Y1")
        let z1 = this.positionOf("Z1")
        let y2 = this.positionOf("Y2")
        let z2 = this.positionOf("Z2")

        // 工件顶面世界 Y（刀片切到它就是干涉）：台面顶 + 工件厚
        let waferTopY = TABLE_TOP_Y + CHUCK_THICKNESS + this.workpiece.thickness
        // 刀片中心世界 Y = SPINDLE_BASE_Y - Z（Z 是切深，向下为正）。
        //   Z=0 时刀刃在晶圆顶面上方 22mm；Z 增至 ≈22mm 才接触顶面（默认厚 2mm，顶面 y=20）。
        // 滑座中心 = 刀片中心 + CARRIAGE_RISE（挂在刀片正上方，底面贴刀片顶不重叠）。

        // 工件（若装载）：X=0 在进料端（世界 +Z），进入 X_CUT_ZONE 后位于世界 Z=0 的龙门下。
        //   用 radius 作 X/Z 半尺寸是圆片的外接近似；T 旋转不改变外接 AABB，故忽略。
        if (this.workpiece.loaded) {
            let wcz = X_CUT_ZONE - (x + this.workpiece.xOffset)
            let wcy = waferTopY - this.workpiece.thickness / 2.0
            let r = this.workpiece.radius
            out.add(CollisionBox("wafer", 0.0, wcy, wcz, r, this.workpiece.thickness / 2.0, r))
        }

        // 面向切割区：右侧是 Y1（Y1=0 在最右，向中央增大），左侧是 Y2（Y2=0 在最左，向中央增大）。
        let y1World = Y_HALF_STROKE - y1
        let y2World = -Y_HALF_STROKE + y2
        // 两个切割头固定在世界 Z=0 的远端龙门，Z 轴负责向下切深。
        // 刀片是竖直圆盘：主轴轴线沿世界 X，盘面为 YZ 平面，因此厚度沿 X、半径覆盖 Y 和 Z。
        out.add(CollisionBox("carriage1", y1World, SPINDLE_BASE_Y - z1 + CARRIAGE_RISE, 0.0,
            CARRIAGE_HALF, CARRIAGE_HALF_H, CARRIAGE_HALF))
        out.add(CollisionBox("blade1", y1World, SPINDLE_BASE_Y - z1, 0.0,
            BLADE_THICKNESS / 2.0, BLADE_RADIUS, BLADE_RADIUS))
        out.add(CollisionBox("carriage2", y2World, SPINDLE_BASE_Y - z2 + CARRIAGE_RISE, 0.0,
            CARRIAGE_HALF, CARRIAGE_HALF_H, CARRIAGE_HALF))
        out.add(CollisionBox("blade2", y2World, SPINDLE_BASE_Y - z2, 0.0,
            BLADE_THICKNESS / 2.0, BLADE_RADIUS, BLADE_RADIUS))

        return out
    }

    /**
     * 干涉判定：当前位姿下两两求交，返回冲突的部件名对
     *
     * 这是**权威判定**（machine:checkCollision 命令调它）。前端另有逐帧实时 AABB 高亮，
     * 但编程接口以这里为准。后续要升级为「扫掠包络 / 精确网格」检测，扩这里即可，命令面不变。
     *
     * 返回 ArrayList<(String,String)>：每对是冲突的两个 owner。
     */
    func checkCollision(): ArrayList<(String, String)> {
        let boxes = this.collisionBoxes()
        let hits = ArrayList<(String, String)>()
        var i: Int64 = 0
        while (i < boxes.size) {
            var j: Int64 = i + 1
            while (j < boxes.size) {
                if (boxes[i].intersects(boxes[j])) {
                    hits.add((boxes[i].owner, boxes[j].owner))
                }
                j += 1
            }
            i += 1
        }
        return hits
    }

    // ------------------------------------------------ 状态序列化

    /** 全状态给前端：{ axes: {name: {...}}, order: [...], workpiece: {...} } */
    func stateJson(): JsonObject {
        let axesObj = JsonObject()
        for (name in this.order) {
            match (this.axes.get(name)) {
                case Some(a) => axesObj.put(name, a.toJson())
                case None => ()
            }
        }
        let orderArr = ArrayList<JsonValue>()
        for (name in this.order) { orderArr.add(JsonString(name)) }
        let o = JsonObject()
        o.put("axes", axesObj)
        o.put("order", JsonArray(orderArr))
        o.put("workpiece", this.workpiece.toJson())
        return o
    }

    /** 几何常量给前端（建场景用）：行程、刀片/台面尺寸等 */
    static func geometryJson(): JsonObject {
        let o = JsonObject()
        o.put("xStroke", JsonFloat(X_STROKE))
        o.put("xCutZone", JsonFloat(X_CUT_ZONE))
        o.put("yStroke", JsonFloat(Y_STROKE))
        o.put("zStroke", JsonFloat(Z_STROKE))
        o.put("tRange", JsonFloat(T_RANGE))
        o.put("bladeRadius", JsonFloat(BLADE_RADIUS))
        o.put("bladeThickness", JsonFloat(BLADE_THICKNESS))
        o.put("carriageHalf", JsonFloat(CARRIAGE_HALF))
        o.put("carriageHalfH", JsonFloat(CARRIAGE_HALF_H))
        o.put("spindleBaseY", JsonFloat(SPINDLE_BASE_Y))
        o.put("carriageRise", JsonFloat(CARRIAGE_RISE))
        o.put("chuckHalfX", JsonFloat(CHUCK_HALF_X))
        o.put("chuckHalfZ", JsonFloat(CHUCK_HALF_Z))
        o.put("chuckThickness", JsonFloat(CHUCK_THICKNESS))
        o.put("tableTopY", JsonFloat(TABLE_TOP_Y))
        o.put("waferRadiusDefault", JsonFloat(WAFER_RADIUS_DEFAULT))
        o.put("waferThicknessDefault", JsonFloat(WAFER_THICKNESS_DEFAULT))
        return o
    }
}

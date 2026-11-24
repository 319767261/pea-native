import Foundation

// MARK: - 账号与车辆

struct OldAuth: Codable {
    var token: String
    var refreshToken: String
    var accountId: String
    var phone: String
}

struct NewAuth: Codable {
    var accessToken: String
    var refreshToken: String
    var accountId: String
    var r2: String
    var r3: String
    /// accessToken 过期时间戳（毫秒），0 表示未知
    var expiresAt: Double
}

struct Vehicle: Codable, Identifiable, Equatable {
    var vin: String
    var carType: String
    var name: String
    var plate: String
    var isOwner: Bool
    var isRangeExtender: Bool

    var id: String { vin }

    /// 「C11 增程」这种展示名
    var displayName: String {
        if !name.isEmpty { return name }
        if !plate.isEmpty { return plate }
        return carType.isEmpty ? "我的零跑" : carType
    }
}

struct RouteInfo: Codable {
    var appRegion: String
    var appCenter: String
}

// MARK: - 车况

struct VehicleState {
    var soc: Int?
    var preciseSoc: Double?
    var electricRange: Int?
    var fuelSoc: Int?
    var fuelRange: Int?

    var totalMileage: Double?
    var speed: Double?
    var gear: String?

    var locked: Bool?
    var anyDoorOpen: Bool?
    var anyWindowOpen: Bool?
    var trunkOpen: Bool?
    var sunshadePercent: Int?

    var acOn: Bool?
    var acTemp: Double?
    var interiorTemp: Double?
    var fanLevel: Int?

    var chargeState: Int?
    var chargeRemainMinutes: Int?
    var batteryVoltage: Double?
    var batteryCurrent: Double?

    var tires: [Double?] = [nil, nil, nil, nil]
    var tireAlarms: [Int?] = [nil, nil, nil, nil]

    var latitude: Double?
    var longitude: Double?

    var updatedAt: Date = .now
    var raw: [String: String] = [:]

    var isCharging: Bool { chargeState == 1 }
    var chargeText: String {
        switch chargeState {
        case 1: return "充电中"
        case 2: return "已充满"
        case 3: return "充电故障"
        default: return "未充电"
        }
    }

    var doorText: String {
        if locked == nil && anyDoorOpen == nil { return "未知" }
        if anyDoorOpen == true { return "有车门未关" }
        return locked == true ? "已上锁" : "已解锁"
    }
}

// MARK: - 控车指令

/// cmdid 与 state 直接照搬 Android 版 `Commands.build`，不要自行改写字段名。
struct ControlCommand {
    let cmdid: String
    let stateJSON: String
    let title: String

    static func lock() -> ControlCommand { .init(cmdid: "110", stateJSON: #"{"value":"lock"}"#, title: "已上锁") }
    static func unlock() -> ControlCommand { .init(cmdid: "110", stateJSON: #"{"value":"unlock"}"#, title: "已解锁") }

    static func trunk(open: Bool) -> ControlCommand {
        .init(cmdid: "130", stateJSON: open ? #"{"value":"true"}"# : #"{"value":"false"}"#, title: open ? "后备箱已打开" : "后备箱已关闭")
    }

    static func frunk(open: Bool) -> ControlCommand {
        .init(cmdid: "131", stateJSON: open ? #"{"value":"100"}"# : #"{"value":"0"}"#, title: open ? "前备箱已打开" : "前备箱已关闭")
    }

    static func horn() -> ControlCommand { .init(cmdid: "120", stateJSON: #"{"value":"true"}"#, title: "已鸣笛") }

    static func window(_ mode: WindowMode) -> ControlCommand {
        .init(cmdid: "230", stateJSON: #"{"value":"\#(mode.rawValue)"}"#, title: mode.title)
    }

    static func sunshade(open: Bool) -> ControlCommand {
        .init(cmdid: "240", stateJSON: open ? #"{"value":"10"}"# : #"{"value":"0"}"#, title: open ? "遮阳帘已打开" : "遮阳帘已关闭")
    }

    static func ac(on: Bool, temperature: Int = 24, windLevel: Int = 3) -> ControlCommand {
        let state = """
        {"operate":"\(on ? "manual" : "off")","temperature":"\(temperature)","windlevel":"\(windLevel)","mode":"\(on ? "cold" : "nohotcold")","circle":"in","wshld":"1","position":"all"}
        """
        return .init(cmdid: "170", stateJSON: state, title: on ? "空调已开到 \(temperature)°C" : "空调已关闭")
    }

    static func quickCool() -> ControlCommand {
        .init(cmdid: "170",
              stateJSON: #"{"operate":"manual","temperature":"18","windlevel":"7","mode":"cold","circle":"in","wshld":"1","position":"all"}"#,
              title: "极速降温已开启")
    }

    static func quickHeat() -> ControlCommand {
        .init(cmdid: "170",
              stateJSON: #"{"operate":"manual","temperature":"32","windlevel":"7","mode":"hot","circle":"in","wshld":"1","position":"all"}"#,
              title: "极速升温已开启")
    }

    static func charge(start: Bool) -> ControlCommand {
        .init(cmdid: "193", stateJSON: start ? #"{"value":"start"}"# : #"{"value":"finish"}"#, title: start ? "已开始充电" : "已停止充电")
    }

    static func unlockCharger() -> ControlCommand {
        .init(cmdid: "192", stateJSON: #"{"operation":"unlock"}"#, title: "充电枪已解锁")
    }
}

enum WindowMode: String {
    case vent = "2"
    case half = "5"
    case close = "0"

    var title: String {
        switch self {
        case .vent: return "车窗已通风"
        case .half: return "车窗已半开"
        case .close: return "车窗已全关"
        }
    }
}

// MARK: - 登录鉴权方式

enum LoginPhase: Equatable {
    case checking
    case loggedOut
    case loggedIn
}

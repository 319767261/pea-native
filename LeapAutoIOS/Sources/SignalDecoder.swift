import Foundation

/// signalMap 数字信号 → 可读字段。
/// 映射关系来自仓库里的 `API/API.md` 第五节，改之前先对一遍那张表。
enum SignalDecoder {

    static func decode(_ map: [String: String]) -> VehicleState {
        var state = VehicleState()
        state.raw = map
        state.updatedAt = .now

        state.soc = int(map, "1204")
        state.preciseSoc = double(map, "100003")
        state.electricRange = int(map, "3257")
        state.fuelSoc = int(map, "3235")
        state.fuelRange = int(map, "3256")

        state.totalMileage = double(map, "1318")
        state.speed = double(map, "1319")
        state.gear = map["1010"]

        state.locked = bool(map, "1298")
        state.anyDoorOpen = ["1277", "1278", "1279", "1280", "1281"]
            .compactMap { bool(map, $0) }
            .contains(true)
        state.trunkOpen = bool(map, "1281")
        state.anyWindowOpen = ["1693", "1694", "1695", "1696"]
            .compactMap { bool(map, $0) }
            .contains(true)
        state.sunshadePercent = int(map, "1724")

        state.acOn = bool(map, "1938")
        state.acTemp = double(map, "2183")
        state.interiorTemp = double(map, "1349")
        state.fanLevel = int(map, "1941")

        state.chargeState = int(map, "1149")
        state.chargeRemainMinutes = int(map, "1200")
        state.batteryVoltage = double(map, "1177")
        state.batteryCurrent = double(map, "1178")

        state.tires = [
            double(map, "2646"),
            double(map, "2653"),
            double(map, "2660"),
            double(map, "2667")
        ]
        state.tireAlarms = [
            int(map, "2641"),
            int(map, "2648"),
            int(map, "2662"),
            int(map, "2655")
        ]

        state.longitude = double(map, "3724") ?? double(map, "2")
        state.latitude = double(map, "3725") ?? double(map, "3")

        return state
    }

    // MARK: - 取值

    static func int(_ map: [String: String], _ key: String) -> Int? {
        guard let raw = map[key]?.trimmingCharacters(in: .whitespaces), !raw.isEmpty else { return nil }
        if let value = Int(raw) { return value }
        if let value = Double(raw) { return Int(value) }
        return nil
    }

    static func double(_ map: [String: String], _ key: String) -> Double? {
        guard let raw = map[key]?.trimmingCharacters(in: .whitespaces), !raw.isEmpty else { return nil }
        return Double(raw)
    }

    /// `"1"` / `"true"` 都算真；车门、车窗、车锁都用这个口径
    static func bool(_ map: [String: String], _ key: String) -> Bool? {
        guard let raw = map[key]?.trimmingCharacters(in: .whitespaces).lowercased(), !raw.isEmpty else { return nil }
        if raw == "true" { return true }
        if raw == "false" { return false }
        guard let value = Int(raw) else { return nil }
        return value != 0
    }
}

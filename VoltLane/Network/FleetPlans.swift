import CoreFoundation
import Foundation

// The classic undocumented "scheduled departure" fields in charge_state are
// intentionally not treated as Tesla's multi-schedule API. Missing, truncated,
// duplicate or malformed data never means "no car schedules".
enum FleetPlans {
    static func sections(_ row: Fields, at received: Date = Date()) -> ScheduleBook {
        var result = ScheduleBook(received: received)
        for kind in RoutineKind.allCases {
            let departure = kind == .departure
            let containers =
                departure
                ? ["preconditioning_schedule_data", "preconditioning_schedule_state", "precondition_schedule_data"]
                : ["charge_schedule_data", "charge_schedule_state"]
            let arrays = departure ? ["precondition_schedules", "preconditioning_schedules"] : ["charge_schedules"]
            let limits =
                departure
                ? ["max_num_precondition_schedules", "max_num_preconditioning_schedules"]
                : ["max_num_charge_schedules"]
            guard let raw = pick(row, containers) else { continue }
            let details = raw as? Fields ?? [:]
            guard let list = (raw as? [Fields]) ?? pick(details, arrays) as? [Fields], list.count <= 64 else {
                continue
            }
            if let date = details["timestamp"] {
                guard let stamp = number(date), stamp > 0, stamp < 4.2e12 else { continue }
                let time = Date(timeIntervalSince1970: stamp > 1e11 ? stamp / 1000 : stamp)
                guard (-20..<90).contains(received.timeIntervalSince(time)) else { continue }
            }
            if let rawLimit = pick(details, limits) {
                guard let limit = integer(rawLimit, 1...64), limit >= list.count else { continue }
                result.capacity[kind] = limit
            }
            let decoded = list.compactMap { decode($0, of: kind) }
            guard list.count == decoded.count, Set(decoded.map(\.token)).count == decoded.count else { continue }
            result.available.insert(kind)
            result.items += decoded
        }
        return result
    }
    private static func pick(_ dict: Fields, _ keys: [String]) -> Any? {
        for key in keys { if let value = dict[key] { return value } }
        return nil
    }
    private static func integer(_ raw: Any?, _ bounds: ClosedRange<Int>) -> Int? {
        guard let n = number(raw), let result = Int(exactly: n), bounds.contains(result) else { return nil }
        return result
    }
    private static func bit(_ value: Any?) -> Bool? {
        if let n = value as? NSNumber, CFGetTypeID(n) == CFBooleanGetTypeID() { return n.boolValue }
        if let n = integer(value, 0...1) { return n == 1 }
        return nil
    }
    static func mask(_ value: Any?) -> Int? {
        if let v = integer(value, 1...127) { return v }
        let names = [
            "SUN": 1, "SUNDAY": 1, "MON": 2, "MONDAY": 2, "TUE": 4, "TUES": 4, "TUESDAY": 4,
            "WED": 8, "WEDNESDAY": 8, "THU": 16, "THURS": 16, "THURSDAY": 16, "FRI": 32, "FRIDAY": 32,
            "SAT": 64, "SATURDAY": 64,
        ]
        var days = value as? [String] ?? []
        if let str = value as? String { days = str.components(separatedBy: ",") }
        guard !days.isEmpty, days.count <= 7 else { return nil }
        var result = 0
        for day in days {
            guard let b = names[day.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()], result & b == 0
            else { return nil }
            result |= b
        }
        return result
    }
    static func decode(_ source: Fields, of kind: RoutineKind) -> VehicleRoutine? {
        guard let id = integer(source["id"], 1...9_007_199_254_740_991), let days = mask(source["days_of_week"]),
            let lat = number(pick(source, ["latitude", "lat"])),
            let lon = number(pick(source, ["longitude", "lon"])),
            let enabled = bit(source["enabled"]), let once = bit(source["one_time"] ?? false),
            source["name"] == nil || source["name"] is String || source["name"] is NSNull
        else { return nil }
        var first: Int?
        var last: Int?
        if kind == .departure {
            guard let ready = integer(source["precondition_time"], 0...1439) else { return nil }
            first = ready
        } else {
            guard let begin = bit(source["start_enabled"]), let end = bit(source["end_enabled"]) else { return nil }
            if begin {
                guard let minute = integer(source["start_time"], 0...1439) else { return nil }
                first = minute
            }
            if end {
                guard let minute = integer(source["end_time"], 0...1439) else { return nil }
                last = minute
            }
        }
        let timing = Routine(kind: kind, days: days, first: first, last: last, once: once, enabled: enabled)
        let result = VehicleRoutine(
            token: UInt64(id), timing: timing, place: PlanPlace(lat: lat, lon: lon),
            name: source["name"] as? String ?? "")
        return result.valid ? result : nil
    }
}

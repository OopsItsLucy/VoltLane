import CoreFoundation
import Foundation

typealias Fields = [String: Any]
var displayZone: TimeZone { .autoupdatingCurrent }
var localCalendar: Calendar {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = displayZone
    return cal
}
func dayID(_ date: Date) -> String {
    let c = localCalendar.dateComponents([.year, .month, .day], from: date)
    return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
}
func calendarDate(_ text: String) -> Date? {
    guard text.count == 10 else { return nil }
    let parts = text.split(separator: "-").compactMap { Int($0) }
    guard parts.count == 3, (2000...2099).contains(parts[0]),
        let value = localCalendar.date(
            from: DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: 12)),
        dayID(value) == text
    else { return nil }
    return value
}
func timestamp(_ s: String?) -> Date? {
    guard let s, s.count < 50 else { return nil }
    let f = ISO8601DateFormatter()
    if let d = f.date(from: s) { return d }
    f.formatOptions.insert(.withFractionalSeconds)
    return f.date(from: s)
}
func number(_ value: Any?) -> Double? {
    if let n = value as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID(), n.doubleValue.isFinite {
        return n.doubleValue
    }
    if let s = value as? String, s.count < 24, let n = Double(s.replacingOccurrences(of: ",", with: ".")), n.isFinite
    {
        return n
    }
    return nil
}
func digits(_ value: Double?, _ precision: Int = 0) -> String {
    guard let value, value.isFinite else { return "–" }
    return value.formatted(.number.locale(Strings.shared.active.locale).precision(.fractionLength(0...precision)))
}
func amount(_ value: Double?, _ unit: String, _ precision: Int = 0) -> String {
    guard value != nil else { return "–" }
    return digits(value, precision) + " " + unit
}
func timeLabel(_ date: Date?, includeDate: Bool = false) -> String {
    guard let date else { return "–" }
    let f = DateFormatter()
    f.locale = Strings.shared.active.locale
    f.timeZone = displayZone
    f.setLocalizedDateFormatFromTemplate(includeDate || dayID(date) != dayID(Date()) ? "MMMdjmm" : "jmm")
    return f.string(from: date)
}
func shortDate(_ iso: String) -> String {
    guard let date = calendarDate(iso) else { return "–" }
    let f = DateFormatter()
    f.locale = Strings.shared.active.locale
    f.timeZone = displayZone
    f.setLocalizedDateFormatFromTemplate("dMMMyyyy")
    return f.string(from: date)
}
func versionString(_ value: Any?, firmware: Bool = false) -> String? {
    guard var text = value as? String, !text.isEmpty, text.count < 42 else { return nil }
    if text.hasPrefix("v") { text.removeFirst() }
    let pattern = firmware ? #"^20\d\d(?:\.\d{1,4}){2,4}$"# : #"^\d{1,3}(?:\.\d{1,4}){1,5}(?: Lite| Supervised)?$"#
    return text.range(of: pattern, options: .regularExpression) == nil ? nil : text
}
struct DailyDistance: Codable, Hashable, Identifiable {
    var date: String
    var km: Double
    var id: String { date }
}
struct Install: Codable, Hashable, Identifiable {
    var date: String
    var firmware: String
    var fsd: String
    var id: String { firmware }
}
struct DriveReport: Codable, Equatable {
    var date: String
    var odometer, yearKm, forecast: Double
    var daily: [DailyDistance]
    var firmware, fsd: String
    var releases: [Install]
    static func parse(_ raw: Any?, today: String = dayID(Date())) -> DriveReport? {
        guard let raw, JSONSerialization.isValidJSONObject(raw),
            let data = try? JSONSerialization.data(withJSONObject: raw),
            data.count < 32000, var report = try? JSONDecoder().decode(Self.self, from: data),
            calendarDate(report.date) != nil, report.date <= today,
            (1...9_999_999).contains(report.odometer),
            (0...report.odometer).contains(report.yearKm),
            (0...1_000_000).contains(report.forecast),
            versionString(report.firmware, firmware: true) != nil
        else { return nil }
        var dates = Set<String>()
        var versions = Set<String>()
        report.daily = report.daily.filter {
            $0.date <= report.date && calendarDate($0.date) != nil && (0...5000).contains($0.km)
                && dates.insert($0.date).inserted
        }.sorted { $0.date > $1.date }.prefix(366).map { $0 }
        report.releases = report.releases.compactMap { row -> Install? in
            guard calendarDate(row.date) != nil, row.date <= today,
                let version = versionString(row.firmware, firmware: true), versions.insert(version).inserted
            else { return nil }
            return Install(date: row.date, firmware: version, fsd: versionString(row.fsd) ?? "")
        }.sorted { $0.date > $1.date }.prefix(10).map { $0 }
        report.fsd = versionString(report.fsd) ?? ""
        if let match = report.releases.first(where: { $0.firmware == report.firmware }), match.fsd != report.fsd {
            report.fsd = ""
        }
        return report
    }
}
enum Provider: String, Codable { case demo, tesla, reportOnly }
struct Reading {
    var state: String
    var attributes: Fields = [:]
    var changed = Date()
    var updated = Date()
    var valid: Bool { !["", "none", "unknown", "unavailable"].contains(state.lowercased()) }
    var value: Double? { number(state) }
    var unit: String { (attributes["unit_of_measurement"] as? String ?? "").lowercased() }
    var isOn: Bool? {
        switch state.lowercased() {
        case "on", "true", "opened", "open", "locked", "charging", "heat_cool", "heat", "auto", "cool", "fan_only",
            "dry":
            return true
        case "off", "false", "closed", "unlocked", "stopped", "complete", "not_charging", "no_power", "disconnected",
            "starting":
            return false
        default: return nil
        }
    }
}
struct Telemetry {
    var values: [Entity: Reading] = [:]
    var deviceIDs: [Entity: String] = [:]
    var admin = false
    var owner = ""
    var source: Provider = .demo
    var lastContact: Date?
    var connected = false
    var bodyEvidence: BodyEvidence?
    var winterReading: WinterReading?
    var carID = ""
    var carName = ""
    var snapshotOnly = false
    var storedAt: Date? = nil
    var localReport: DriveReport?
    var reportChecked: Date?
    var report: DriveReport? { localReport }
    var reportTime: Date? { reportChecked }
    var signedControl = false
    var capturedAt: Date?
    var afterSubmission = false
    var parkedAt: Date?
    var driving = false
    var driveSample: DriveSample?
    var motionEvidence: MotionEvidence?
    var preconditioning: Bool?
    var plans: ScheduleBook?
    var demoCharge: DemoChargeClock?
    var isFresh: Bool {
        if isDemo { return true }
        guard !afterSubmission, connected, !snapshotOnly, source == .tesla, let capturedAt else { return false }
        return (-20..<90).contains(Date().timeIntervalSince(capturedAt))
    }
    var isDemo: Bool { source == .demo }
    subscript(_ key: Entity) -> Reading? {
        get { values[key] }
        set {
            values[key] = newValue

        }
    }
    func flag(_ key: Entity) -> Bool? { self[key]?.isOn }
    func val(_ key: Entity) -> Double? { self[key]?.value }
    func text(_ key: Entity) -> String? {
        guard let r = self[key], r.valid else { return nil }
        return r.state
    }
    func km(_ key: Entity) -> Double? {
        guard let r = self[key], let v = r.value, v >= 0, v < 1e7 else { return nil }
        switch r.unit {
        case "mi", "miles", "mph", "mi/h": return v * 1.609344
        case "m": return v / 1000
        case "km", "km/h", "kmh", "kph", "": return v
        default: return nil
        }
    }
    func degrees(_ key: Entity) -> Double? {
        guard let r = self[key], let v = r.value else { return nil }
        return ["°f", "f"].contains(r.unit) ? (v - 32) * 5 / 9 : v
    }
    var battery: Double? {
        guard let n = val(.battery), (0...100).contains(n) else { return nil }
        return n
    }
    var isAsleep: Bool { flag(.online) == false }
    var recentSleep: Bool {
        guard source == .tesla, connected, !snapshotOnly, !afterSubmission, isAsleep, self[.wake] != nil,
            let lastContact
        else { return false }
        return (0..<90).contains(Date().timeIntervalSince(lastContact))
    }
    var available: Bool {
        isDemo
            || connected && !isAsleep && source != .reportOnly && isFresh
    }
    var chargeConflict: Bool { flag(.plugged) == false && flag(.charging) == true }
    var charging: Bool { !snapshotOnly && available && flag(.charging) == true && !chargeConflict }
    var plugged: Bool { flag(.plugged) ?? (flag(.charging) == true) }
    var power: Double? {
        guard let n = val(.power) else { return nil }
        return self[.power]?.unit == "w" ? n / 1000 : n
    }
    var chargeLabel: String {
        if source == .reportOnly { return L("Fahrbericht") }
        if !isDemo && !connected { return L("Letzter Stand") }
        if snapshotOnly { return L("Tesla-Speicher") }
        if afterSubmission { return L("Status offen") }
        if recentSleep { return L("Ruhemodus") }
        if !available { return L("Letzter Stand") }
        if chargeConflict { return L("Ladestatus unklar") }
        if charging { return L("Lädt") }
        if plugged, let n = battery, let l = val(.limit), n >= l { return L("Ladeziel erreicht") }
        if isDemo, plugged, let start = demoCharge?.nextStart { return L("Ladebeginn") + " · " + timeLabel(start) }
        return plugged ? L("Angeschlossen") : flag(.plugged) == false ? L("Kabel getrennt") : L("Batterie")
    }
    var firmware: String? {
        versionString(self[.software]?.attributes["installed_version"], firmware: true) ?? report?.firmware
    }
    var fsd: String? {
        guard let r = report, r.firmware == firmware else { return nil }
        return versionString(r.fsd)
    }
    var updateLabel: String {
        guard let s = self[.software], s.valid, available, !snapshotOnly else { return L("Status offen") }
        if s.attributes["in_progress"] as? Bool == true { return L("Installation läuft") }
        return s.state == "on"
            ? L("Update verfügbar") : s.state == "off" ? L("Kein Update angeboten") : L("Status offen")
    }
    var odometer: Double? { km(.odometer) ?? report?.odometer }
    var currentYear: DriveReport? {
        guard let r = report, r.date.prefix(4) == dayID(Date()).prefix(4) else { return nil }
        return r
    }
    var yearDistance: Double? {
        guard let r = currentYear else { return nil }
        let difference = (odometer ?? r.odometer) - r.odometer
        let delta = difference <= 3000 ? max(0, difference) : 0
        return r.yearKm + floor(delta)
    }
    func dayDistance(_ date: Date) -> Double? {
        let d = dayID(date)
        guard let r = report, let n = r.daily.first(where: { $0.date == d })?.km else { return nil }
        if r.date == d && d == dayID(Date()) {
            let delta = max(0, (odometer ?? r.odometer) - r.odometer)
            return n + (delta <= 3000 ? floor(delta) : 0)
        }
        return n
    }
}

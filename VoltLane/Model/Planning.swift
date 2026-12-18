import Foundation

// A plan is always a wall-clock time at the parked car. Absolute timestamps
// are used only for the local preview and for the ID required by the SDK.
enum RoutineKind: String, Codable, Hashable, CaseIterable {
    case departure, charging
    var title: String { self == .departure ? L("Abfahrt") : L("Laden") }
    var action: String { self == .departure ? L("Vorklimatisieren") : L("Ladezeit") }
    var icon: String { self == .departure ? "fan.fill" : "bolt.fill" }
}

/// Use the same locale and clock cycle as live readings. A parked
/// vehicle's hour is a wall time, so formatting must not apply a local
/// time-zone offset or skip an hour on a daylight-saving transition.
struct PlanClock {
    private let formatter: DateFormatter
    let twelveHour: Bool
    init(_ locale: Locale) {
        let f = DateFormatter()
        f.locale = locale
        f.calendar = Calendar(identifier: .gregorian)
        f.timeZone = TimeZone(secondsFromGMT: 0)
        f.setLocalizedDateFormatFromTemplate("jmm")
        twelveHour = f.dateFormat.contains("a")
        formatter = f
    }
    private static let clocks = Dictionary(
        uniqueKeysWithValues:
            AppLanguage.allCases.filter { $0 != .system }.map { ($0, PlanClock($0.locale)) })
    static var current: PlanClock {
        clocks[Strings.shared.active] ?? PlanClock(Strings.shared.active.locale)
    }
    func label(_ minute: Int) -> String {
        formatter.string(from: Date(timeIntervalSinceReferenceDate: Double(minute) * 60))
    }
    func hour(_ value: Int) -> String {
        if twelveHour { return String(value % 12 == 0 ? 12 : value % 12) }
        return String(format: "%02d", value)
    }
    func period(_ minutes: Int) -> String {
        minutes < 720 ? formatter.amSymbol : formatter.pmSymbol
    }
    func replacingHour(_ h: Int, in minutes: Int) -> Int {
        let offset = twelveHour && minutes >= 720 ? 12 : 0
        return (h + offset) * 60 + minutes % 60
    }
}

struct Routine: Codable, Equatable, Hashable {
    var kind: RoutineKind
    var days: Int  // Sunday is bit zero, Monday is bit one.
    var first: Int?  // either ready-by, or start of a charge window
    var last: Int?  // optional charge end
    var once: Bool
    var enabled = true
    static let weekdays = 62, weekend = 65, everyDay = 127
    static let order = [2, 4, 8, 16, 32, 64, 1]
    static var short: [String] { [L("Mo"), L("Di"), L("Mi"), L("Do"), L("Fr"), L("Sa"), L("So")] }
    static var long: [String] {
        [L("Montag"), L("Dienstag"), L("Mittwoch"), L("Donnerstag"), L("Freitag"), L("Samstag"), L("Sonntag")]
    }
    static let morning = Routine(kind: .departure, days: weekdays, first: 450, last: nil, once: false)
    static let night = Routine(kind: .charging, days: everyDay, first: 1320, last: 360, once: false)
    static func dayBit(_ date: Date, calendar: Calendar = .autoupdatingCurrent) -> Int {
        1 << (calendar.component(.weekday, from: date) - 1)
    }
    static func wall(_ minute: Int?) -> String {
        guard let minute, (0..<1440).contains(minute) else { return "–" }
        return PlanClock.current.label(minute)
    }
    var clock: Int { first ?? last ?? 0 }
    var overnight: Bool {
        guard let first, let last else { return false }
        return last < first
    }
    var validation: String? {
        guard (1...127).contains(days) else { return L("Wähle mindestens einen Tag.") }
        if once && days.nonzeroBitCount != 1 { return L("Für einen einzelnen Termin bitte genau einen Tag wählen.") }
        if [first, last].compactMap({ $0 }).contains(where: { !(0..<1440).contains($0) }) {
            return L("Die Uhrzeit liegt außerhalb des Tages.")
        }
        if kind == .departure {
            if first == nil || last != nil { return L("Wähle die Uhrzeit, zu der du losfahren willst.") }
        } else {
            if first == nil && last == nil { return L("Wähle mindestens einen Ladebeginn oder ein Ladeende.") }
            if first == last { return L("Beginn und Ende müssen verschieden sein.") }
        }
        return nil
    }
    var times: String {
        if kind == .departure { return Self.wall(first) }
        if first == nil { return L("Bis ") + Self.wall(last) }
        if last == nil { return L("Ab ") + Self.wall(first) }
        return Self.wall(first) + " – " + Self.wall(last)
    }
    var dayNames: String {
        if days == Self.everyDay { return L("Täglich") }
        if days == Self.weekdays { return L("Mo – Fr") }
        if days == Self.weekend { return L("Sa & So") }
        let labels = Self.order.enumerated().compactMap { i, bit -> String? in
            guard days & bit != 0 else { return nil }
            return days.nonzeroBitCount == 1 ? Self.long[i] : Self.short[i]
        }.joined(separator: ", ")
        return once ? L("Einmal · ") + labels : labels
    }
    var summary: String {
        actionText + " · " + dayNames + (overnight ? L(" · Ende am Folgetag") : "")
    }
    var actionText: String {
        if kind == .departure { return L("Fahrbereit um ") + times }
        if first == nil { return L("Laden ") + L("Bis ").lowercased() + Self.wall(last) }
        if last == nil { return L("Laden ") + L("Ab ").lowercased() + Self.wall(first) }
        return L("Laden ") + times
    }
    // Never advance by 86,400 seconds. Strict matching skips a non-existent
    // wall time during a spring DST change. A repeated hour is counted once.
    func next(after now: Date, calendar: Calendar = .autoupdatingCurrent) -> Date? {
        guard enabled, validation == nil else { return nil }
        let start = calendar.startOfDay(for: now)
        for offset in 0...7 {
            guard let day = calendar.date(byAdding: .day, value: offset, to: start),
                days & Self.dayBit(day, calendar: calendar) != 0
            else { continue }
            let at = calendar.date(
                bySettingHour: clock / 60, minute: clock % 60, second: 0, of: day,
                matchingPolicy: .strict, repeatedTimePolicy: .first, direction: .forward)
            guard let at, calendar.isDate(day, inSameDayAs: at) else {
                if once && offset > 0 { return nil }
                continue
            }
            if at > now { return at }
        }
        return nil
    }
    func nextText(after now: Date, calendar: Calendar = .autoupdatingCurrent) -> String {
        guard enabled else { return L("Pausiert") }
        guard let at = next(after: now, calendar: calendar) else { return L("Uhrzeit prüfen") }
        if calendar.isDate(now, inSameDayAs: at) { return L("Heute") }
        if let day = calendar.date(byAdding: .day, value: 1, to: now), calendar.isDate(day, inSameDayAs: at) {
            return L("Morgen")
        }
        let bit = Self.dayBit(at, calendar: calendar)
        return Self.long[Self.order.firstIndex(of: bit) ?? 0]
    }
    // Used to call attention to an overlapping time, including midnight and
    // Sunday -> Monday. A single cut-off is not an invented charge interval.
    func intersects(_ other: Routine) -> Bool {
        guard kind == other.kind, enabled, other.enabled, validation == nil, other.validation == nil else {
            return false
        }
        func spans(_ plan: Routine) -> [Range<Int>] {
            let duration =
                plan.first != nil && plan.last != nil
                ? ((plan.last ?? 0) - (plan.first ?? 0) + 1440) % 1440 : 1
            return (0...6).compactMap { index in
                guard plan.days & (1 << index) != 0 else { return nil }
                let start = index * 1440 + plan.clock
                return start..<(start + duration)
            }
        }
        for left in spans(self) {
            for right in spans(other) {
                for shift in [-10080, 0, 10080] {
                    if left.overlaps((right.lowerBound + shift)..<(right.upperBound + shift)) { return true }
                }
            }
        }
        return false
    }
}

// Saved on this device only. A template can never turn into a command by itself.
struct LocalRoutine: Codable, Identifiable, Equatable {
    let id: UUID
    var timing: Routine
    var remind = false
    var lead = 0
    var expires: Date?
    // A preference for the next manual edit, never an executable command.
    var preferredCelsius: Double?
    var suggestedCelsius: Double? {
        guard timing.kind == .departure, let v = preferredCelsius, (15...28).contains(v),
              v * 2 == (v * 2).rounded() else { return nil }
        return v
    }
    static let key = "sf.time.templates.v1"
    static let limit = 14
    static func load(_ defaults: UserDefaults) -> [LocalRoutine] {
        guard let data = defaults.data(forKey: key), data.count <= 32000,
            let stored = try? JSONDecoder().decode([Self].self, from: data)
        else { return [] }
        var seen = Set<UUID>()
        return Array(
            stored.filter {
                $0.timing.validation == nil && ReminderMoment.leads.contains($0.lead) && seen.insert($0.id).inserted
            }.prefix(limit))
    }
    func hasReminder(at now: Date) -> Bool {
        remind && timing.enabled && (!timing.once || (expires ?? .distantPast) > now)
    }
}

// Vehicle plans (including their coordinates) deliberately do not conform to
// Codable. They live only in the current Telemetry and transient confirmation.
struct PlanPlace: Equatable {
    let lat: Double
    let lon: Double
    var valid: Bool {
        lat.isFinite && lon.isFinite && abs(lat) <= 90 && abs(lon) <= 180 && (lat != 0 || lon != 0)
    }
    func nearby(_ other: Self) -> Bool {
        let y = (other.lat - lat) * 111_200
        let x = (other.lon - lon) * 111_200 * cos(lat * .pi / 180)
        return hypot(x, y) < 110
    }
    var display: String { String(format: "%.4f° · %.4f°", lat, lon) }
}
struct VehicleRoutine: Equatable, Identifiable {
    let token: UInt64
    var timing: Routine
    let place: PlanPlace
    var name: String = ""
    var id: String { timing.kind.rawValue + "-" + String(token) }
    var valid: Bool {
        token > 0 && token <= 9_007_199_254_740_991 && timing.validation == nil && place.valid
            && name.utf8.count <= 120
            && !name.unicodeScalars.contains(where: {
                CharacterSet.controlCharacters.contains($0) || CharacterSet.illegalCharacters.contains($0)
            })
    }
}
enum PlanChange: Equatable {
    case create(VehicleRoutine)
    case revise(VehicleRoutine, VehicleRoutine)
    case remove(VehicleRoutine)
    var row: VehicleRoutine {
        switch self {
        case .create(let p), .revise(_, let p), .remove(let p): return p
        }
    }
    var removes: Bool {
        if case .remove = self { return true }
        return false
    }
    var service: String {
        switch (row.timing.kind, removes) {
        case (.departure, false): return "addPrecondition"
        case (.departure, true): return "removePrecondition"
        case (.charging, false): return "addChargePlan"
        case (.charging, true): return "removeChargePlan"
        }
    }
    var label: String {
        let label = row.timing.kind == .departure ? L("Abfahrtsplan") : L("Ladeplan")
        switch self {
        case .create: return L("{0} anlegen", label)
        case .revise(let before, let after):
            if before.timing.enabled == after.timing.enabled { return L("{0} ändern", label) }
            return after.timing.enabled ? L("{0} aktivieren", label) : L("{0} pausieren", label)
        case .remove: return L("{0} entfernen", label)
        }
    }
}
struct ScheduleBook {
    var items: [VehicleRoutine] = []
    var capacity: [RoutineKind: Int] = [:]
    var available: Set<RoutineKind> = []
    var received: Date = Date()
    var next: VehicleRoutine? { next(after: Date()) }
    func next(after date: Date, near place: PlanPlace? = nil, kind: RoutineKind? = nil) -> VehicleRoutine? {
        items.compactMap { plan -> (VehicleRoutine, Date)? in
            guard kind == nil || kind == plan.timing.kind,
                place.map({ plan.place.nearby($0) }) ?? true,
                let when = plan.timing.next(after: date)
            else { return nil }
            return (plan, when)
        }.min(by: { $0.1 < $1.1 })?.0
    }
    static let demoPlace = PlanPlace(lat: 52.52, lon: 13.405)
    static var demo: ScheduleBook {
        ScheduleBook(
            items: [VehicleRoutine(token: 1_700_000_000, timing: .morning, place: demoPlace)],
            capacity: [.departure: 10, .charging: 10], available: [.departure, .charging])
    }
    mutating func apply(_ change: PlanChange) {
        items.removeAll { $0.id == change.row.id }
        if !change.removes { items.append(change.row) }
    }
    // Suggest another free slot for a new departure. Never shift a chosen
    // time, an imported plan or a local template.
    func suggestion(_ timing: Routine, at place: PlanPlace?) -> Routine {
        guard timing.kind == .departure, timing.validation == nil, let place else { return timing }
        for i in 0..<48 {
            var candidate = timing
            candidate.first = (timing.clock + i * 30) % 1440
            if !overlaps(VehicleRoutine(token: 0, timing: candidate, place: place)) { return candidate }
        }
        return timing
    }
    func overlaps(_ item: VehicleRoutine) -> Bool {
        items.contains { $0.id != item.id && $0.place.nearby(item.place) && $0.timing.intersects(item.timing) }
    }
}
extension Telemetry {
    var vehiclePlace: PlanPlace? {
        if isDemo { return ScheduleBook.demoPlace }
        guard let point = coordinate(.map), deviceIDs[.map] == carID else { return nil }
        return PlanPlace(lat: point.latitude, lon: point.longitude)
    }
    func nextNearbyPlan(_ kind: RoutineKind?, at date: Date) -> VehicleRoutine? {
        guard let plans, let place = vehiclePlace, place.valid,
            isDemo
                || (isFresh && !afterSubmission && connected
                    && (-20..<90).contains(date.timeIntervalSince(self[.map]?.updated ?? .distantPast))
                    && (-20..<90).contains(date.timeIntervalSince(plans.received)))
        else { return nil }
        return plans.next(after: date, near: place, kind: kind)
    }
    mutating func installPlans(_ book: ScheduleBook) {
        plans = book
        deviceIDs[.plans] = isDemo ? "sample-car" : carID
        self[.plans] = Reading(state: UUID().uuidString, changed: book.received, updated: book.received)
    }
    func newPlan(_ timing: Routine, now: Date = Date()) throws -> VehicleRoutine {
        guard let place = vehiclePlace, place.valid, let plans else {
            throw SnowError(L("Rufe erst Zeitpläne und Standort vom geparkten Fahrzeug ab."))
        }
        var token = UInt64(max(1, now.timeIntervalSince1970.rounded(.down)))
        while plans.items.contains(where: { $0.token == token }) { token += 1 }
        return VehicleRoutine(token: token, timing: timing, place: place)
    }
}
extension SessionGuard {
    func checkPlan(_ change: PlanChange) throws -> String {
        let item = change.row
        let kind = item.timing.kind
        guard item.valid, let list = vehicle.plans, list.available.contains(kind),
            vehicle.isDemo || (0..<90).contains(now.timeIntervalSince(list.received))
        else {
            throw SnowError(L("Für diesen Plan fehlen aktuelle Daten. Bitte Zeitpläne live laden."))
        }
        switch change {
        case .create:
            guard item.name.isEmpty, item.timing.enabled, vehicle.vehiclePlace == item.place,
                vehicle.isDemo
                    || (vehicle.deviceIDs[.map] == vehicle.carID
                        && (-20..<90).contains(now.timeIntervalSince(vehicle[.map]?.updated ?? .distantPast)))
            else {
                throw SnowError(L("Für neue Pläne ist der aktuelle Standort des geparkten Autos nötig."))
            }
            guard !list.items.contains(where: { $0.token == item.token }),
                list.items.filter({ $0.timing.kind == kind }).count < (list.capacity[kind] ?? 64)
            else {
                throw SnowError(L("Kein freier Platz für diesen Plan. Aktualisiere die Übersicht."))
            }
        case .revise(let old, let new):
            guard list.items.contains(old), old.id == new.id, old.place == new.place,
                old.name == new.name, old.timing != new.timing
            else {
                throw SnowError(L("Der Plan hat sich geändert oder ist schon so eingestellt."))
            }
        case .remove(let old):
            guard list.items.contains(old) else { throw SnowError(L("Dieser Plan liegt nicht mehr vor.")) }
        }
        guard change.removes || !list.overlaps(item) else {
            throw SnowError(L("Für diesen Ort gibt es schon einen Plan zur gleichen Zeit."))
        }
        let place = vehicle.isDemo ? L("Beispielstandort") : L("Ortszeit am gespeicherten Standort")
        let extra: String
        switch change {
        case .remove: extra = L("Nur diesen Termin aus dem Fahrzeug entfernen.")
        case .revise(let old, let new):
            extra =
                L("Bisher ") + old.timing.summary + ". "
                + (new.timing.enabled ? L("Am bisherigen Ort aktiv.") : L("Der Plan wird pausiert."))
        case .create:
            extra =
                kind == .departure
                ? L("Das Fahrzeug wählt den Start der Vorklimatisierung selbst. Das kostet Energie.")
                : L("Das Auto berücksichtigt die Zeit am Ladeort und das eingestellte Ladelimit.")
        }
        return item.timing.summary + "\n" + place + "\n" + extra
    }
}

import SwiftUI

enum Module: String, Codable, Hashable, Identifiable, CaseIterable {
    case overview, control, climate, energy, journeys, safety, media, software, personalize, connections, planner
    var id: String { rawValue }
    var title: String {
        switch self {
        case .overview: return L("Übersicht")
        case .control: return L("Türen & Zugang")
        case .climate: return L("Klima")
        case .energy: return L("Laden")
        case .journeys: return L("Fahrten")
        case .safety: return L("Sicherheit")
        case .media: return L("Standort & Medien")
        case .software: return L("Software")
        case .personalize: return L("Mein Studio")
        case .connections: return L("Verbindungen")
        case .planner: return L("Zeitpläne")
        }
    }
    var needsCar: Bool {
        [.control, .climate, .energy, .safety, .media].contains(self)
    }
    var explanation: String {
        switch self {
        case .overview: return L("Fahrzeug und Schnellzugriffe")
        case .control: return L("Schlösser, Fenster und Kofferräume")
        case .climate: return L("Temperatur, Enteisen und Sitzheizung")
        case .energy: return L("Ladestand, Ladelimit und Stromstärke")
        case .journeys: return L("Strecken, Wochenbilanz und Jahresprognose")
        case .safety: return L("Wächter, Öffnungen und Reifendruck")
        case .media: return L("Karte, Ziel und Wiedergabe")
        case .software: return L("Firmware, FSD und Updates")
        case .personalize: return L("Lack, Ansichten und Schnellzugriffe")
        case .connections: return L("Tesla und Not a Tesla App")
        case .planner: return L("Vorklimatisieren und Laden")
        }
    }
    var icon: String {
        switch self {
        case .overview: return "car.side.fill"
        case .control: return "car.side.lock"
        case .climate: return "fan"
        case .energy: return "bolt.fill"
        case .journeys: return "chart.bar.xaxis"
        case .safety: return "shield.lefthalf.filled"
        case .media: return "map"
        case .software: return "cpu"
        case .personalize: return "paintpalette"
        case .connections: return "link"
        case .planner: return "calendar.badge.clock"
        }
    }
}
enum Shot: String, CaseIterable, Identifiable, Codable {
    case studio, side, rear, port, top, front, climate, left, right, tires, plate, rim
    var id: String { rawValue }
    var title: String {
        switch self {
        case .studio: return "Studio"
        case .rear: return L("Heck")
        case .plate: return L("Kennzeichen")
        case .rim: return L("Felgen")
        case .side: return L("Profil")
        case .port: return L("Anschluss")
        case .tires: return L("Reifendruck")
        case .front: return L("Front")
        case .top: return L("Oben")
        case .climate: return L("Innenraum")
        case .left: return L("Links")
        case .right: return L("Rechts")
        }
    }
    static let views: [Shot] = [.studio, .front, .side, .rear, .top, .port]
}
/// Dashboard-only fallback when a later Tesla response omits a section.
/// Keep just the display fields, in memory, scoped to this car and account.
/// This object is never passed to SessionGuard, the renderer or the widgets.
struct ShortcutMemory {
    private(set) var snapshot: Telemetry?
    mutating func record(_ car: Telemetry, now: Date = Date()) {
        guard car.source == .tesla, !car.owner.isEmpty, !car.carID.isEmpty else {
            snapshot = nil
            return
        }
        if snapshot?.carID != car.carID || snapshot?.owner != car.owner {
            snapshot = Telemetry(source: .tesla)
            snapshot?.carID = car.carID
            snapshot?.owner = car.owner
            snapshot?.snapshotOnly = true
        }
        guard !car.afterSubmission else { return }
        // Keep dependent fields in one observation. In particular a newer
        // HVAC state cannot inherit an old Dog/Keep flag.
        for group: [Entity] in [[.locked],[.sentry],[.trunk],[.frunk],[.windows],[.defrost],
                               [.climate,.keeper],[.charging,.plugged,.battery,.limit]] {
            let keys = group.prefix(group.first == .charging || group.first == .climate ? 2 : 1)
            func usable(_ key: Entity) -> Bool {
                car.deviceIDs[key] == car.carID && car[key]?.valid == true &&
                    (car[key]?.updated ?? .distantFuture).timeIntervalSince(now) <= 20
            }
            guard let stamp = keys.filter(usable).compactMap({ car[$0]?.updated }).max(),
                  stamp >= (keys.compactMap({ snapshot?[$0]?.updated }).max() ?? .distantPast) else { continue }
            for key in group {
                if usable(key), let item = car[key] {
                    snapshot?[key] = Reading(state:item.state, changed:item.changed, updated:item.updated)
                    snapshot?.deviceIDs[key] = car.carID
                } else {
                    snapshot?[key] = nil
                    snapshot?.deviceIDs[key] = nil
                }
            }
        }
    }
}

enum Quick: String, Codable, Hashable, Identifiable, CaseIterable {
    case lock, climate, charge, trunk, frunk, sentry, flash, defrost, windows, media, planner, tires, journeys
    var id: String { rawValue }
    var label: String {
        switch self {
        case .lock: return L("Schloss")
        case .climate: return L("Klima")
        case .charge: return L("Laden")
        case .trunk: return L("Heck")
        case .frunk: return L("Frunk")
        case .sentry: return L("Wächter")
        case .flash: return L("Licht")
        case .defrost: return L("Enteisen")
        case .windows: return L("Fenster")
        case .media: return L("Musik")
        case .planner: return L("Planen")
        case .tires: return L("Reifen")
        case .journeys: return L("Fahrten")
        }
    }
    var key: Entity? {
        switch self {
        case .lock: return .locked
        case .climate: return .climate
        case .charge: return .charging
        case .trunk: return .trunk
        case .frunk: return .frunk
        case .sentry: return .sentry
        case .flash: return .flash
        case .defrost: return .defrost
        case .windows: return .windows
        case .media: return .media
        case .planner: return .plans
        case .tires, .journeys: return nil
        }
    }
    // A quick control describes a measurement. Its action belongs in the hint.
    struct Status {
        let value: Bool?
        let caption: String?
        let hint: String
        var savedAt: Date?
        var spokenValue: String {
            guard let caption else { return "" }
            guard let savedAt else { return caption }
            return caption + " · " + L("Letzter Stand") + (savedAt == .distantPast ? "" : " · " + timeLabel(savedAt))
        }
    }
    func status(_ car: Telemetry, backup: Telemetry? = nil, now: Date = Date()) -> Status {
        var result = display(car, now: now)
        guard !car.isDemo, let key, result.caption != nil else { return result }
        func measurement(_ c: Telemetry) -> Entity {
            if self == .climate, let mode = c.text(.keeper), ["on","dog","camp"].contains(mode),
               c.deviceIDs[.keeper] == c.carID, let stamp = c[.keeper]?.updated, stamp.timeIntervalSince(now) <= 20 {
                return .keeper
            }
            if self == .charge, c.flag(.plugged) == false { return .plugged }
            return key
        }
        let measured = measurement(car)
        if let backup, car.source == .tesla, backup.source == .tesla,
           backup.carID == car.carID, !car.owner.isEmpty, backup.owner == car.owner,
           !(self == .charge && car.chargeConflict) {
            let stamp = backup[measurement(backup)]?.updated ?? .distantPast
            if result.value == nil || (car.snapshotOnly && stamp > (car[measured]?.updated ?? .distantPast)) {
                var old = display(backup, now: now)
                if old.value != nil {
                    old.savedAt = stamp
                    return old
                }
            }
        }
        if result.value != nil && (!car.available || !car.hasCurrentReading(measured, now: now) || car.storedAt != nil) {
            result.savedAt = car[measured]?.updated ?? .distantPast
        }
        return result
    }
    private func display(_ car: Telemetry, now: Date) -> Status {
        func known(_ key: Entity) -> Bool {
            guard !car.isDemo else { return true }
            guard car.source == .tesla, !car.carID.isEmpty, car.deviceIDs[key] == car.carID,
                  let item = car[key], item.valid else { return false }
            return item.updated.timeIntervalSince(now) <= 20
        }
        let unknown = Status(value: nil, caption: L("Unbekannt"), hint: L("Status prüfen"))
        let value = key.flatMap { known($0) ? car.flag($0) : nil }
        switch self {
        case .flash, .planner, .media, .tires, .journeys:
            return Status(value: nil, caption: nil, hint: self == .flash ? L("Lichthupe") : L("{0} öffnen", label))
        case .charge:
            let plugged = known(.plugged) ? car.flag(.plugged) : nil
            let hint = L("Ladeansicht öffnen")
            if car.chargeConflict { return Status(value: nil, caption: unknown.caption, hint: hint) }
            if plugged == false { return Status(value: false, caption: L("Getrennt"), hint: hint) }
            guard let value else { return Status(value: nil, caption: unknown.caption, hint: hint) }
            let atLimit = !value && plugged == true && known(.battery) && known(.limit)
                && (car.battery ?? -1) >= (car.val(.limit) ?? 101)
            return Status(value: value, caption: value ? L("Aktiv") : atLimit ? L("Ziel erreicht") : L("Inaktiv"), hint: hint)
        case .climate:
            if known(.keeper), let mode = car.text(.keeper), mode != "off", let name = ClimateChoice.keeper.label(mode) {
                return Status(value: true, caption: name, hint: L("Klima im Stand"))
            }
            guard let value else { return unknown }
            return Status(value: value, caption: value ? L("Aktiv") : L("Inaktiv"),
                          hint: value ? L("Klima ausschalten") : L("Klima einschalten"))
        case .lock:
            guard let value else { return Status(value: nil, caption: unknown.caption, hint: L("Schloss prüfen")) }
            return Status(value: value, caption: value ? L("Verriegelt") : L("Entriegelt"),
                          hint: value ? L("Türen entriegeln") : L("Fahrzeug verriegeln"))
        case .sentry, .defrost:
            guard let value else { return unknown }
            return Status(value: value, caption: value ? L("Aktiv") : L("Inaktiv"),
                          hint: value ? L("{0} ausschalten", label) : L("{0} einschalten", label))
        case .trunk, .frunk, .windows:
            guard let value else { return unknown }
            let part = self == .trunk ? L("Kofferraum") : label
            let canClose = self != .frunk && (self != .trunk || ((key.flatMap { car[$0] }?.attributes["supported_features"] as? Int ?? 0) & 2) != 0)
            let hint = value ? (canClose ? L("{0} schließen", part) : L("Türen & Zugang"))
                : self == .windows ? L("Fenster lüften") : L("{0} öffnen", part)
            return Status(value: value, caption: value ? L("Offen") : L("Zu"), hint: hint)
        }
    }
    func icon(_ open: Bool? = nil) -> String {
        switch self {
        case .lock: return open == false ? "lock.open.fill" : "lock.fill"
        case .climate: return "fan.fill"
        case .charge: return "bolt.fill"
        case .trunk: return "car.side.rear.open"
        case .frunk: return "car.side.front.open"
        case .sentry: return "shield.lefthalf.filled"
        case .flash: return "headlight.high.beam.fill"
        case .defrost: return "windshield.front.and.heat.waves"
        case .windows: return "car.window.right"
        case .planner: return "calendar.badge.clock"
        case .tires: return "tirepressure"
        case .journeys: return "chart.xyaxis.line"
        case .media: return "music.note"
        }
    }
}
enum Studio: String, Codable, CaseIterable, Identifiable {
    case ice, graphite, dusk, midnight, aurora
    var id: String { rawValue }
    var label: String {
        switch self {
        case .ice: return L("Polarlicht")
        case .graphite: return L("Graphit")
        case .dusk: return L("Abendrot")
        case .midnight: return L("Mitternacht")
        case .aurora: return L("Aurora")
        }
    }
    var glow: String {
        switch self {
        case .ice: return "7297AC"
        case .graphite: return "858993"
        case .dusk: return "BD7F71"
        case .midnight: return "304A77"
        case .aurora: return "6277AD"
        }
    }
    var secondary: String {
        switch self {
        case .ice: return "2D4958"
        case .graphite: return "353A42"
        case .dusk: return "684567"
        case .midnight: return "272C4C"
        case .aurora: return "326A6B"
        }
    }
}
enum Deck: String, Codable, Hashable, Identifiable, CaseIterable {
    case charge, planner, climate, journeys, software, links
    var id: String { rawValue }
    var title: String {
        switch self {
        case .charge: return L("Ladezustand")
        case .planner: return L("Nächster Zeitplan")
        case .climate: return L("Innenraum")
        case .journeys: return L("Wochenbilanz")
        case .software: return L("Software")
        case .links: return L("Weitere Funktionen")
        }
    }
}
struct Look: Codable, Equatable {
    var name = ""
    var nicknames: [String: String]? = nil
    var environment: Studio = .ice
    var paint = "F3F6FC"
    var wheels = "A3ABB3"
    // A missing value follows the brake package, even as the vehicle changes.
    var calipers: String?
    var brakeFinish: String { calipers.map { "#" + $0 } ?? "" }
    private var wheelStorage: WheelDesign?
    var wheelModel: WheelDesign {
        get { wheelStorage ?? WheelDesign() }
        set { if newValue.valid {wheelStorage = newValue.style == .standard ? nil : newValue} }
    }
    var seats = "C0C0B9"
    var accent = "78E7CD"
    static let standardPlate = "VOLTLANE"
    var plate = Self.standardPlate
    // nil only in designs saved by releases through 1.2.
    var vehiclePlates: [String: String]? = [:]
    mutating func migratePlate(activeProfile: String?) {
        guard vehiclePlates == nil else { return }
        vehiclePlates = [:]
        if let id = activeProfile, plate != Self.standardPlate {
            vehiclePlates?[id] = Self.plateText(plate)
        }
    }
    var visualPreset: Self {
        // The three local style slots do not need to retain any identity.
        DesignFile(self).applying(to: Self(), controls: false)
    }
    static func plateText(_ input: String) -> String {
        let letters = input.precomposedStringWithCanonicalMapping.uppercased().unicodeScalars.filter {
            switch $0.value {
            case 32, 45, 48...57, 65...90, 0xC0...0xD6, 0xD8...0xDE, 0x100...0x17F: return true
            default: return false
            }
        }
        return String(String.UnicodeScalarView(letters.prefix(10)))
    }
    var vehicleBody: [String: CoachworkChoice]? = [:]
    var recognizedBody: [String: BodyEvidence]?
    var plateArtwork: [String: PlateArt]?
    var runningLights = true
    var effects = true
    var satin = false
    var spoiler = true
    var trim = false
    var tinted = false
    var reduce = false
    var showMarkers = false
    var darkAtNight = false
    var camera: Shot = .studio
    var shortcuts: [Quick] = [.lock, .climate, .charge, .trunk]
    var dashboard = Deck.allCases
    var layoutVersion: Int? = 2
    var price = 0.32
    var kilometreGoal = 16000.0
    var mileageFirst = false
    // Older Look payloads carry no material preference. Use the same
    // default as a new install without discarding any saved car settings.
    static let defaultGlass = 65
    static func clampGlass(_ value: Int) -> Int { min(100, max(0, value)) }
    private var glassIntensity: Int?
    var glass: Int {
        get { Self.clampGlass(glassIntensity ?? Self.defaultGlass) }
        set { glassIntensity = Self.clampGlass(newValue) }
    }
    var hideLocation = true
    var tapFeedback = true
    static let key = "snowflake.personal.v1"
    static var paints: [(String, String)] {
        [
            (L("Perlweiß"), "F3F6FC"), (L("Graphit"), "414752"), (L("Obsidianschwarz"), "111419"),
            (L("Tiefblau"), "123368"),
            (L("Rubin"), "990D27"), (L("Gletscher"), "78A8BE"), (L("Flieder"), "9C84C8"),
            (L("Kirschblüte"), "E5A7BE"),
        ]
    }
    static var rims: [(String, String)] {
        [(L("Silber"), "A3ABB3"), (L("Titan"), "59636F"), (L("Anthrazit"), "292A30"), (L("Bronze"), "906B49")]
    }
    static var colors: [(String, String)] {
        [
            (L("Minze"), "78E7CD"), (L("Blau"), "7CB8FF"), (L("Violett"), "C5A3FF"), (L("Rosé"), "FF9EBB"),
            (L("Bernstein"), "FFC075"),
            (L("Weiß"), "F1F4FA"),
        ]
    }
    static func restore() -> Look {
        guard let data = UserDefaults.standard.data(forKey: key),
            let p = try? JSONDecoder().decode(Self.self, from: data),
            DesignFile(p).valid, p.name.count <= 30, p.plate.count <= 10, (0...2).contains(p.price),
            (1000...120000).contains(p.kilometreGoal), Self.colors.contains(where: { $0.1 == p.accent })
        else { return Look() }
        return p.updatedLayout()
    }
    func updatedLayout() -> Self {
        guard layoutVersion == nil else { return self }
        var copy = self
        // Only update the exact former factory order. A personalized layout
        // and any subsequently hidden sections remain intact.
        if copy.dashboard == [.charge, .climate, .journeys, .software, .links] {
            copy.dashboard = Deck.allCases
        }
        copy.layoutVersion = 2
        return copy
    }
    func store() {
        if let data = try? JSONEncoder().encode(self) { UserDefaults.standard.set(data, forKey: Self.key) }
    }
    var palette: Color { Color(hex: accent) }
    var light: Studio {
        let hour = Calendar.current.component(.hour, from: Date())
        return darkAtNight && (hour < 7 || hour >= 20) ? .midnight : environment
    }
    mutating func assign(_ action: Quick, slot: Int) {
        guard shortcuts.indices.contains(slot) else { return }
        if let n = shortcuts.firstIndex(of: action) { shortcuts.swapAt(slot, n) } else { shortcuts[slot] = action }
    }
}
extension Color {
    init(hex: String) {
        let v = UInt64(hex, radix: 16) ?? 0x78E7CD
        self.init(
            .sRGB, red: Double((v >> 16) & 255) / 255, green: Double((v >> 8) & 255) / 255,
            blue: Double(v & 255) / 255, opacity: 1)
    }
    static let ink = Color(hex: "090D12")
    static let panelBase = Color(hex: "0D1218")
    static let textSoft = Color(hex: "ADB6C0")
    static let hint = Color(hex: "909BA8")
    static let mintLight = Color(hex: "78E7CD")
}

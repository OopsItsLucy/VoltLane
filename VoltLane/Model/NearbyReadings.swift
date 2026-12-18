import Foundation
import CryptoKit

enum NearbyPhase: Equatable {
    case off, permission, disabled, unavailable, credentials, scanning, connecting, checking
    case resting, unavailableKey, streaming, stale, interrupted
    case notFound, systemCandidate, authorizing, reading
    case denied, unpaired, inactiveKey, verifying, awaitingCard, checkingKey

    var title: String {
        switch self {
        case .off: return L("Aus")
        case .permission: return L("Bluetooth-Zugriff erlauben")
        case .disabled: return L("Bluetooth ist ausgeschaltet")
        case .unavailable: return L("Bluetooth nicht verfügbar")
        case .credentials: return L("iPhone entsperren und VoltLane öffnen")
        case .scanning: return L("Suche nach deinem Tesla …")
        case .notFound: return L("Noch kein passendes Signal")
        case .systemCandidate: return L("iPhone-Verbindung prüfen")
        case .connecting: return L("Bluetooth wird verbunden …")
        case .checking: return L("Prüfe, ob dein Tesla wach ist …")
        case .authorizing: return L("Fahrzeugschlüssel wird geprüft …")
        case .reading: return L("Warte auf aktuelle Messwerte …")
        case .denied: return L("Tesla verweigert den Lesezugriff")
        case .unpaired: return L("Schlüssel im Tesla nicht erkannt")
        case .inactiveKey: return L("Schlüssel im Tesla deaktiviert")
        case .verifying: return L("Prüfe das ausgewählte Fahrzeug …")
        case .awaitingCard: return L("Im Tesla bestätigen")
        case .checkingKey: return L("Fahrzeugschlüssel wird geprüft …")
        case .resting: return L("Tesla schläft")
        case .unavailableKey: return L("Fahrzeugschlüssel konnte nicht bestätigt werden")
        case .streaming: return L("Über Bluetooth verbunden")
        case .stale: return L("Keine aktuellen Daten")
        case .interrupted: return L("Bluetooth unterbrochen")
        }
    }

    var canRetry: Bool {
        switch self {
        case .notFound, .scanning, .systemCandidate, .unavailableKey, .interrupted, .stale, .credentials, .resting,
             .denied, .unpaired, .inactiveKey: return true
        default: return false
        }
    }
}

/// Matches the fixed, read-only category list of LaneReaderBegin.
enum NearbyKind: Int, CaseIterable {
    case body, drive, climate, charge, doors, tires, appearance, proof, media, software

    var group: String {
        switch self {
        case .drive: return "drive_state"
        case .climate: return "climate_state"
        case .charge: return "charge_state"
        case .doors, .tires, .media, .software: return "vehicle_state"
        case .appearance: return "vehicle_config"
        case .body, .proof: return ""
        }
    }
    var lifetime: TimeInterval {
        switch self {
        case .body, .drive: return 8
        case .climate, .charge, .doors, .media: return 18
        case .appearance, .proof: return 0
        case .tires: return 100
        case .software: return 3600
        }
    }
    func interval(driving: Bool, active: Bool) -> TimeInterval {
        switch self {
        case .body: return 7
        case .drive: return active ? (driving ? 1 : 2) : 3
        case .climate: return active ? 3 : 6
        case .charge: return active ? 5 : 10
        case .doors: return active ? 2 : 7
        case .media: return active ? 3 : .infinity
        case .appearance, .proof: return .infinity
        case .tires: return 60
        case .software: return 900
        }
    }
}

struct NearbySchedule {
    private var last = [NearbyKind: Date]()
    private var blockedUntil = [NearbyKind: Date]()
    private var priority: NearbyKind?
    private var chargeRetry: Date?
    private var retriedCharge = false
    mutating func expedite(_ kind: NearbyKind) {
        guard [.climate, .charge, .drive, .doors, .media].contains(kind) else { return }
        blockedUntil.removeValue(forKey: kind)
        priority = kind
    }
    mutating func refreshLocal() {
        // Keep the low-power probe, action readback and category backoffs.
        // Repeated taps coalesce instead of accumulating work.
        for kind in [NearbyKind.drive, .doors, .climate, .charge, .media] {
            last.removeValue(forKey: kind)
        }
    }
    func next(at now: Date, driving: Bool, active: Bool, requestStyle: Bool = false, media: Bool = false, software: Bool = false) -> NearbyKind? {
        // The Go reader independently enforces this wake-state gate.
        guard let probe = last[.body], (0..<7).contains(now.timeIntervalSince(probe)) else { return .body }
        if active, let priority { return priority }
        if requestStyle && active {return .appearance}
        if active, !driving, let retry = chargeRetry, now >= retry { return .charge }
        // A slow first climate/charge request must not push speed behind
        // every optional reading during a drive.
        if driving, active, (blockedUntil[.drive] ?? .distantPast) <= now,
           let previous = last[.drive], now.timeIntervalSince(previous) >= NearbyKind.drive.interval(driving:true,active:true) {
            return .drive
        }
        var result: NearbyKind?
        var delay = -Double.infinity
        for kind in [NearbyKind.drive, .climate, .charge, .doors, .tires, .media] {
            if kind == .media && (!active || !media) { continue }
            if (blockedUntil[kind] ?? .distantPast) > now { continue }
            guard let date = last[kind] else { return kind }
            let overdue = now.timeIntervalSince(date) - kind.interval(driving: driving, active: active)
            if overdue >= 0 && overdue > delay { result = kind; delay = overdue }
        }
        // Optional housekeeping only in an idle slot of an existing
        // foreground session, after essential channels and the sleep probe.
        if result == nil && active && !driving && software && last[.charge] != nil,
           now.timeIntervalSince(last[.software] ?? .distantPast) >= NearbyKind.software.interval(driving:false,active:true) {
            return .software
        }
        return result
    }
    // A terminal timeout belongs only to that read. Do not fast-forward a
    // timestamp, invalidate other categories or skip a failed sleep probe.
    mutating func delayed(_ kind: NearbyKind, at now: Date) {
        if priority == kind { priority = nil }
        if kind == .body { last.removeValue(forKey: .body); return }
        guard kind != .appearance && kind != .proof else { return }
        last[kind] = now
        if kind == .charge {
            chargeRetry = retriedCharge ? nil : now.addingTimeInterval(1.6)
            retriedCharge = true
        }
        let cooldown: Double = kind == .drive ? 0.6 : kind == .tires ? 75 : 6
        blockedUntil[kind] = now.addingTimeInterval(cooldown)
        if kind == .drive { last.removeValue(forKey: kind) }
    }
    mutating func record(_ kind: NearbyKind, at now: Date, available: Bool) {
        if priority == kind { priority = nil }
        last[kind] = now
        if kind == .charge {
            if available { retriedCharge = false; chargeRetry = nil }
            else {
                chargeRetry = retriedCharge ? nil : now.addingTimeInterval(1.6)
                retriedCharge = true
            }
        }
        blockedUntil[kind] = available ? nil : now.addingTimeInterval(kind == .tires ? 300 : 15)
    }
}

/// Tesla documents the truncated SHA-1 as its advertisement *name*.
/// It is not a trusted identity; that requires the SDK session handshake.
enum NearbyDiscovery {
    static func name(_ vin: String) -> String? {
        guard Fleet.validVIN(vin), Fleet.supportsKey(vin) else { return nil }
        let bytes = Insecure.SHA1.hash(data: Data(vin.utf8)).prefix(8)
        return "S" + bytes.map { String(format:"%02x", $0) }.joined() + "C"
    }

    /// Only a complete advertisement for this VIN can select a new radio
    /// from a scan. A system alias, missing RSSI or duplicate advertisement
    /// is not an identity. A mismatched Tesla name vetoes an old identifier.
    static func match(expected: String, local: String? = nil, cached: String?, verified: Bool) -> Bool {
        guard isBeacon(expected) else { return false }
        for value in [local, cached].compactMap({$0}) where isBeacon(value) {
            return value.caseInsensitiveCompare(expected) == .orderedSame
        }
        return verified
    }
    static func isBeacon(_ value: String) -> Bool {
        let b = Array(value.utf8)
        return b.count == 18 && (b[0] == 83 || b[0] == 115)
            && ((65...90).contains(b[17]) || (97...122).contains(b[17]))
            && b[1...16].allSatisfy { (48...57).contains($0) || (65...70).contains($0) || (97...102).contains($0) }
    }
    struct Peer: Equatable {
        let id: UUID
        let name: String?
    }
    enum Selection: Equatable {
        case known(UUID), keyAlias(UUID), ask(UUID), none
    }
    /// This list comes ONLY from the Tesla GATT service already connected
    /// to iOS. Never infer identity from proximity, a substring or order.
    static func choose(_ peers: [Peer], expected: String, verified: UUID?, vehicleName: String?) -> Selection {
        guard isBeacon(expected) else { return .none }
        let known = peers.filter { match(expected: expected, cached: $0.name, verified: $0.id == verified) }
        if let verified, known.contains(where: { $0.id == verified }) { return .known(verified) }
        if known.count == 1 { return .known(known[0].id) }
        guard known.isEmpty, peers.count == 1, let candidate = peers.first,
              !isBeacon(candidate.name ?? "") else { return .none }
        let label = (vehicleName ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let alias = (candidate.name ?? "").replacingOccurrences(of: "\u{FE0F}", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if !label.isEmpty, alias == "🔑 " + label || alias == "🔑" + label { return .keyAlias(candidate.id) }
        if alias.hasPrefix("🔑"), !label.isEmpty { return .none }
        return .ask(candidate.id)
    }
}

/// One local record for the current vehicle. No VIN, friendly name, radio
/// traffic, coordinates or measurements. Never sent to widgets or Mac sync.
struct NearbyIncident: Codable, Equatable {
    enum Reason: String, Codable {
        case radio, timeout, lostWrite, response, data, service, waiting, paired, recovered, connected, session, noData, asleep
        var title: String {
            switch self {
            case .radio: return L("Funkverbindung getrennt")
            case .timeout: return L("Antwort ausgeblieben")
            case .lostWrite: return L("Übertragung fehlgeschlagen")
            case .response: return L("Kein Empfang von Bluetooth-Daten")
            case .data: return L("Ungültiges Datenpaket")
            case .service: return L("Bluetooth-Dienst neu gestartet")
            case .waiting: return L("Im Tesla bestätigen")
            case .paired: return L("Schlüssel bestätigt")
            case .recovered: return L("Empfang wiederhergestellt")
            case .connected: return L("Über Bluetooth verbunden")
            case .session: return L("Fahrzeugschlüssel konnte nicht bestätigt werden")
            case .noData: return L("Keine aktuellen Daten")
            case .asleep: return L("Tesla schläft")
            }
        }
    }
    let time: Date
    let reason: Reason
    let group: Int?
    var label: String {
        let name: String
        switch group.flatMap(NearbyKind.init(rawValue:)) {
        case .body: name = L("Fahrzeugstatus")
        case .drive: name = L("Geschwindigkeit & Gang")
        case .doors: name = L("Türen & Zugang")
        case .charge: name = L("Laden")
        case .climate: name = L("Klima")
        case .tires: name = L("Reifendruck")
        case .appearance: name = L("Mein Studio")
        case .media: name = L("Wiedergabe")
        case .software: name = L("Software")
        case .proof: name = L("Schlüsselprüfung")
        case nil: return reason.title
        }
        return name + " · " + reason.title
    }
}

struct NearbyHistory: Codable, Equatable {
    let session: UUID
    var peer: UUID?
    var lastRead: Date?
    var lastIssue: String?
    var issueAt: Date?
    // No measurements, keys, messages, addresses or vehicle identifiers.
    // Optional for upgrading an already authenticated iPhone in place.
    var incidents: [NearbyIncident]?
    mutating func note(_ reason: NearbyIncident.Reason, kind: NearbyKind? = nil, at date: Date) {
        var items = incidents ?? []
        if let prior = items.last, prior.reason == reason && prior.group == kind?.rawValue,
           (0..<30).contains(date.timeIntervalSince(prior.time)) { return }
        items.append(NearbyIncident(time: date, reason: reason, group: kind?.rawValue))
        incidents = Array(items.suffix(12))
    }
    static let key = "voltlane.ble.last-link"
    static func restore(_ bytes: Data?, session: UUID) -> Self {
        guard let bytes, let item = try? PropertyListDecoder().decode(Self.self, from: bytes),
              item.session == session else { return Self(session: session) }
        return item
    }
    var issue: NearbyPhase? {
        switch lastIssue {
        case "key": return .unavailableKey
        case "missing": return .stale
        case "link": return .interrupted
        case "service": return .unavailable
        case "denied": return .denied
        case "unpaired": return .unpaired
        case "inactive": return .inactiveKey
        default: return nil
        }
    }
    mutating func record(_ phase: NearbyPhase, at date: Date) {
        switch phase {
        case .unavailableKey: lastIssue = "key"
        case .stale: lastIssue = "missing"
        case .interrupted: lastIssue = "link"
        case .unavailable: lastIssue = "service"
        case .denied: lastIssue = "denied"
        case .unpaired: lastIssue = "unpaired"
        case .inactiveKey: lastIssue = "inactive"
        default: return
        }
        issueAt = date
    }
    mutating func authenticated(_ id: UUID, at date: Date) {
        peer = id
        lastRead = date
        lastIssue = nil
        issueAt = nil
    }
}

struct NearbyScanPlan {
    private(set) var rounds = 0
    mutating func window() -> (search: TimeInterval, rest: TimeInterval) {
        rounds = min(rounds + 1, 3)
        switch rounds {
        case 1: return (12, 3)
        case 2: return (9, 8)
        default: return (6, 18)
        }
    }
}

struct NearbyFraming {
    static let maximum = 16_384
    enum Invalid: Error { case length, malformed }
    private var buffer = Data()
    private var last: Date?
    static func chunks(_ packet: Data, mtu: Int) throws -> [Data] {
        guard (1...maximum).contains(packet.count), mtu > 2 else { throw Invalid.length }
        let size = min(mtu, 512)
        let data = Data([UInt8(packet.count >> 8), UInt8(packet.count & 255)]) + packet
        return stride(from:0, to:data.count, by:size).map {
            data.subdata(in:$0..<min(data.count, $0 + size))
        }
    }
    mutating func accept(_ fragment: Data, at now: Date) throws -> [Data] {
        if let last, now.timeIntervalSince(last) > 1 { buffer.removeAll() }
        last = now
        guard !fragment.isEmpty, fragment.count <= Self.maximum + 2,
              buffer.count + fragment.count <= 2 * (Self.maximum + 2) else {
            buffer.removeAll()
            throw Invalid.length
        }
        buffer.append(fragment)
        var messages = [Data]()
        while buffer.count >= 2 {
            let start = buffer.startIndex
            let length = Int(buffer[start]) << 8 | Int(buffer[start+1])
            guard (1...Self.maximum).contains(length) else {
                buffer.removeAll()
                throw Invalid.malformed
            }
            guard buffer.count >= length + 2 else { break }
            messages.append(Data(buffer[(start+2)..<(start+2+length)]))
            buffer.removeFirst(length + 2)
        }
        return messages
    }
}

/// One authenticated reply. Only projection.go can produce these payloads.
/// An arrival time never replaces a missing measurement timestamp.
struct NearbySample {
    let kind: NearbyKind
    let time: Date
    fileprivate(set) var car: Telemetry
    let explicitPark: Bool

    init?(kind: NearbyKind, data: Data, token: SessionToken, now: Date) {
        guard kind != .body, kind != .appearance, kind != .proof, data.count <= NearbyFraming.maximum,
              token.provider == .tesla, let owner = token.identity, !owner.isEmpty,
              let json = try? JSONSerialization.jsonObject(with: data) as? Fields,
              json.count == 1, let section = json[kind.group] as? Fields,
              let stamp = number(section["timestamp"]), stamp.isFinite,
              (1.0e11...4.2e12).contains(stamp) else { return nil }
        let date = Date(timeIntervalSince1970: stamp / 1000)
        guard (-3..<kind.lifetime).contains(now.timeIntervalSince(date)) else { return nil }
        var row: Fields = ["vin": token.vin, "state": "online", "timestamp": stamp, kind.group: section]
        if kind == .drive {
            var body: Fields = ["timestamp":stamp]
            body["odometer"] = section["odometer"]
            row["vehicle_state"] = body
        }
        guard var reading = try? Fleet.decode(row, expected: token.vin, cached: false, location: false) else { return nil }
        if kind == .software {
            guard let update = reading[.software] else { return nil }
            reading.values = [.software:update]
            reading.deviceIDs = [.software:token.vin]
        }
        if kind == .drive {
            guard let motion = reading.motionEvidence else { return nil }
            reading.driveSample = DriveSample(drive: section, at: date, lifetime: kind.lifetime)
            reading.driving = motion.moving
        } else {
            guard reading.values.keys.contains(where: { $0 != .online && !$0.isButton }) else { return nil }
        }
        // A single display sample cannot grant any command permission.
        // The driver gate checks separate per-field freshness and explicit P.
        reading.owner = owner
        reading.signedControl = false
        reading.parkedAt = nil
        reading.admin = false
        reading.capturedAt = date
        reading.lastContact = now
        self.kind = kind
        explicitPark = kind == .drive && section["shift_state"] as? String == "P"
            && (section["speed"] == nil || number(section["speed"]) == 0) && !reading.driving
        self.time = date
        self.car = reading
    }
}

/// Presentation data stays separate from Garage.vehicle and both command
/// paths. Neither Fleet nor the driver guard can authorize from a merged UI.
struct NearbyReadings {
    private(set) var samples: [NearbyKind:NearbySample] = [:]
    private(set) var latest: Date?
    mutating func drop(_ kind: NearbyKind) {
        samples.removeValue(forKey: kind)
        latest = samples.filter { $0.key != .tires }.map(\.value.time).max()
    }
    mutating func accept(_ value: NearbySample, for token: SessionToken) -> Bool {
        guard value.kind != .software, value.car.carID == token.vin, value.car.owner == token.identity,
              value.time > (samples[value.kind]?.time ?? .distantPast) else { return false }
        if let previous = samples.first?.value,
           previous.car.owner != token.identity || previous.car.carID != token.vin { return false }
        // Polling a constant value must not invalidate an open Face ID or
        // trunk confirmation. A changed value, even A → B → A, still does.
        var merged = value
        if let prior = samples[value.kind], value.time.timeIntervalSince(prior.time) < value.kind.lifetime {
            for (key, reading) in value.car.values {
                guard let old = prior.car[key], old.state == reading.state,
                      NSDictionary(dictionary: old.attributes).isEqual(to: reading.attributes) else { continue }
                merged.car[key]?.changed = old.changed
            }
        }
        samples[value.kind] = merged
        if value.kind != .tires { latest = max(value.time, latest ?? .distantPast) }
        return true
    }
    func active(for car: Telemetry, at now: Date) -> Bool {
        guard let first = samples.first?.value, let latest else { return false }
        return car.source == .tesla && first.car.owner == car.owner && first.car.carID == car.carID
            && (-3..<12).contains(now.timeIntervalSince(latest))
    }
    func display(on base: Telemetry, at now: Date) -> Telemetry {
        guard active(for: base, at: now), let latest else { return base }
        var result = base
        // Do not put an earlier cloud lock, plug or climate state under a
        // green Bluetooth heading. Keep only independent account details.
        for (key,value) in base.values where !(-5..<90).contains(now.timeIntervalSince(value.updated))
            || key.radioGroup != nil || Self.localFields.contains(key) {
            result[key] = nil
            result.deviceIDs[key] = nil
        }
        result.driving = false
        result.preconditioning = nil
        result.driveSample = nil
        result.motionEvidence = nil
        for (kind,sample) in samples where (-3..<kind.lifetime).contains(now.timeIntervalSince(sample.time)) {
            for (key,value) in sample.car.values {
                if value.updated >= (result[key]?.updated ?? .distantPast) {
                    result[key] = value
                    result.deviceIDs[key] = base.carID
                }
            }
            if kind == .drive {
                result.driving = sample.car.driving
                result.driveSample = sample.car.driveSample
                result.motionEvidence = sample.car.motionEvidence
            } else if kind == .climate {
                result.preconditioning = sample.car.preconditioning
            }
        }
        result.connected = true
        result.snapshotOnly = false
        result.capturedAt = latest
        result.lastContact = latest
        result.parkedAt = nil
        result.signedControl = false
        result.admin = false
        result.storedAt = nil
        return result
    }
    private static let localFields: Set<Entity> = [
        .doorFL,.doorFR,.doorRL,.doorRR,.winFL,.winFR,.winRL,.winRR,.presence,
        .battery,.charging,.plugged,.range,.volts,.current,.rate,.eta,.energy,.power,
        .inside,.outside,.autoSteering,.pressureFL,.pressureFR,.pressureRL,.pressureRR,
        .wake,.online
    ]
}

@MainActor extension Garage {
    var nearLive: Bool { nearbyPhase == .streaming && nearbyReadings.active(for: vehicle, at: Date()) }
    var visibleCar: Telemetry {
        let now = Date()
        if nearLive { return nearbyReadings.display(on: vehicle, at: now) }
        // Never replay an older cloud speed after a stop, a tunnel or a
        // change of connection. This timestamp has no effect on control.
        if let old = vehicle.driveSample, let last = lastRadioMotion,
           last.owner == vehicle.owner, last.car == vehicle.carID, old.time <= last.at {
            var fallback = vehicle
            fallback.driveSample = nil
            return fallback
        }
        return vehicle
    }
    var nearDriving: Bool { nearLive && visibleCar.driving }
    var requiresFleetCheck: Bool {
        guard nearLive else { return false }
        if vehicle.recentSleep || reportedOffline || vehicle.flag(.online) != true { return true }
        let current = visibleCar
        for key in [Entity.locked, .climate, .defrost, .chargePort, .sentry, .windows,
                    .start, .plugged, .charging, .trunk, .frunk, .cableLock, .keeper] {
            if let value = current[key], value.valid, let old = vehicle[key], old.valid,
               value.updated >= old.updated && value.state != old.state { return true }
        }
        return false
    }
}

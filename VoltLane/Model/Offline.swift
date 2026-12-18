import Foundation

// Deliberate allowlist. No coordinates, raw service attributes, driver or car identity,
// routes, lock and door states, trip history or pending commands are serialised.
struct OfflineStand: Codable, Equatable {
    let source: Provider
    let time: Date
    let percent: Double
    let range: Double?
    let km: Double?
    let inside: Double?
    let outside: Double?
    let firmware: String?
    static let maxAge: TimeInterval = 7 * 24 * 3600

    init?(_ v: Telemetry, session: SessionToken, now: Date = Date()) {
        guard session.retainStand == true, v.connected, v.source == session.provider,
            v.source == .tesla, !v.carID.isEmpty,
            let n = v.battery, let t = v[.battery]?.updated, (0..<Self.maxAge).contains(now.timeIntervalSince(t))
        else { return nil }
        guard !session.vin.isEmpty, session.vin == v.carID, v.deviceIDs[.battery] == v.carID else { return nil }
        func canCopy(_ key: Entity) -> Bool {
            guard let item = v[key], item.valid, (0..<Self.maxAge).contains(now.timeIntervalSince(item.updated))
            else { return false }
            return v.deviceIDs[key] == v.carID
        }
        func temp(_ key: Entity) -> Double? {
            guard canCopy(key), let value = v.degrees(key), (-90...100).contains(value) else { return nil }
            return value
        }
        source = v.source
        time = t
        percent = n
        range = canCopy(.range) ? v.km(.range).flatMap { (0...2000).contains($0) ? $0 : nil } : nil
        km = canCopy(.odometer) ? v.km(.odometer) : nil
        inside = temp(.inside)
        outside = temp(.outside)
        firmware =
            canCopy(.software) ? versionString(v[.software]?.attributes["installed_version"], firmware: true) : nil
    }

    func display(for provider: Provider, now: Date = Date()) -> Telemetry? {
        guard source == provider, source == .tesla,
            (0..<Self.maxAge).contains(now.timeIntervalSince(time)), (0...100).contains(percent)
        else { return nil }
        var v = Telemetry(source: source)
        v.snapshotOnly = true
        v.storedAt = time
        func put(_ key: Entity, _ n: Double?, _ unit: String) {
            guard let n, n.isFinite else { return }
            v[key] = Reading(
                state: String(n), attributes: ["unit_of_measurement": unit], changed: time, updated: time)
        }
        put(.battery, percent, "%")
        put(.range, range, "km")
        put(.odometer, km, "km")
        put(.inside, inside, "°C")
        put(.outside, outside, "°C")
        if let version = versionString(firmware, firmware: true) {
            v[.software] = Reading(
                state: "unknown", attributes: ["installed_version": version], changed: time, updated: time)
        }
        return v
    }
}
extension SessionToken {
    func lastDisplay(now: Date = Date()) -> Telemetry? {
        guard retainStand == true else { return nil }
        return stand?.display(for: provider, now: now)
    }
    mutating func select(_ newVIN: String) {
        if newVIN != vin {
            stand = nil
            retainStand = nil
            autoCache = nil
        }
        vin = newVIN
    }
}
@MainActor extension Garage {
    var keepsStand: Bool { credentials[vehicle.source.rawValue]?.retainStand == true }
    func retainLast(_ enabled: Bool) {
        let p = vehicle.source
        guard isFleet, !connecting, !waiting, var session = credentials[p.rawValue] else { return }
        session.retainStand = enabled
        session.stand = enabled ? OfflineStand(vehicle, session: session) : nil
        do {
            try Vault.put(session, account: keyFor(p))
            credentials[p.rawValue] = session
            defaults.set(true, forKey: keyFor(p))
            if !enabled && vehicle.storedAt != nil {
                vehicle = Telemetry(source: p)
                setSelectionInfo()
                addDirectReport()
            }
            announce(
                enabled
                    ? (session.stand == nil
                        ? L("Sobald passende Werte eintreffen, merkt sich die App den Stand.")
                        : L("Letzten Stand auf diesem Gerät gesichert.")) : L("Offline-Stand gelöscht."), "checkmark")
        } catch { announce(L("Diese Änderung konnte im Schlüsselbund nicht gespeichert werden.")) }
    }
    func rememberVehicle() {
        let p = vehicle.source
        guard keepsStand, var session = credentials[p.rawValue],
            let next = OfflineStand(vehicle, session: session), session.stand != next
        else { return }
        // With frequent state changes, keep at most one update per minute.
        if let old = session.stand {
            guard old.time <= next.time else { return }
            if old.percent == next.percent && old.km == next.km && old.firmware == next.firmware
                && next.time.timeIntervalSince(old.time) < 60
            {
                return
            }
        }
        session.stand = next
        do {
            try Vault.put(session, account: keyFor(p))
            credentials[p.rawValue] = session
        } catch {
            session.stand = nil
            session.retainStand = false
            credentials[p.rawValue] = session
            announce(L("Offline-Speichern pausiert. Bitte prüfe den Schlüsselbund."))
        }
    }
    func cachedVehicle(_ p: Provider) -> Telemetry {
        guard var session = credentials[p.rawValue], session.provider == p else { return Telemetry(source: p) }
        if let old = session.lastDisplay() { return old }
        if session.stand != nil {
            session.stand = nil
            save(session)
        }
        return Telemetry(source: p)
    }
}

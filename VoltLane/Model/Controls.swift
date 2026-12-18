import Foundation

struct SnowError: LocalizedError, Equatable {
    let message: String
    let status: Int?
    init(_ message: String, status: Int? = nil) {
        self.message = message
        self.status = status
    }
    var errorDescription: String? { message }
}
enum Request: Equatable {
    case change(Entity)
    case adjust(Entity, Double)
    case setLevel(Entity, String)
    case previous, next, play
    case plan(PlanChange)
    case installFirmware(String)
    case temperatures(Double, Double)

    var target: Entity {
        switch self {
        case .change(let k), .adjust(let k, _), .setLevel(let k, _): return k
        case .previous, .next, .play: return .media
        case .plan: return .plans
        case .installFirmware: return .software
        case .temperatures: return .climate
        }
    }
}
struct Ticket: Identifiable {
    let id = UUID()
    let request: Request
    let service: String
    let title: String
    let explanation: String
    let args: Fields
    let checkWord: String?
    let authenticate: Bool
    let subject: String
    let car: String
    let state: String
    let changed: Date
    let nonce: UUID
    let prepared: Date
    var radioLink: UUID? = nil
    // Not part of Tesla's schedule payload. This exists only for the
    // original foreground interaction and can never be replayed by a timer.
    var departureTarget: DepartureTarget? = nil
    var target: Entity { request.target }

    // Local authentication is independent of the app's review sheet.
    // Never ask again for a reversible switch the driver just selected.
    var needsReview: Bool {
        if checkWord != nil { return true }
        switch request {
        case .plan(let change): return change.removes
        case .installFirmware: return true
        case .change(let key):
            switch key {
            case .trunk, .frunk: return service == "open_cover"
            case .flash, .honk, .boombox, .cableLock, .keyless, .homeLink, .wake: return true
            default: return false
            }
        default: return false
        }
    }
}
struct Knob {
    var value: Double
    var bounds: ClosedRange<Double>
    var step: Double
    var unit: String
    func accepts(_ value: Double) -> Bool {
        guard value.isFinite, bounds.contains(value), step > 0 else { return false }
        let n = (value - bounds.lowerBound) / step
        return abs(n - n.rounded()) < 0.0001
    }
}
extension Telemetry {
    func adjuster(_ key: Entity) -> Knob? {
        guard let item = self[key], item.valid else { return nil }
        let a = item.attributes
        var current: Double?
        var low = 0.0
        var high = 100.0
        var step = 1.0
        var unit = "%"
        switch key {
        case .media:
            if let volume = number(a["volume_level"]) { current = (volume * 100).rounded() }
        case .climate:
            current = number(a["temperature"])
            low = number(a["min_temp"]) ?? 15
            high = number(a["max_temp"]) ?? 28
            step = number(a["target_temp_step"]) ?? 0.5
            unit = high > 56 ? "°F" : "°C"
        case .limit, .amps:
            current = item.value
            low = number(a["min"]) ?? (key == .limit ? 50 : 0)
            high = number(a["max"]) ?? (key == .limit ? 100 : 16)
            step = number(a["step"]) ?? 1
            if key == .amps { unit = "A" }
        default: return nil
        }
        guard let current, low < high, step > 0, step <= high - low, (low...high).contains(current), low >= 0,
            high <= 1000
        else { return nil }
        return Knob(value: current, bounds: low...high, step: step, unit: unit)
    }
}
struct SessionGuard {
    var vehicle: Telemetry
    var generation: UUID
    var canControl: Bool
    var now: Date = Date()
    // BLE frames have independent timestamps and an authenticated vehicle
    // identity. Climate and doors must not depend on a charge response.
    var directLink: UUID? = nil
    var allowed: Bool {
        let age = now.timeIntervalSince(vehicle.lastContact ?? .distantPast)
        return canControl && vehicle.connected && !vehicle.snapshotOnly
            && (vehicle.isDemo
                || (vehicle.source == .tesla && (0..<90).contains(age) && !vehicle.owner.isEmpty
                    && vehicle.signedControl && !vehicle.afterSubmission && Fleet.supportsKey(vehicle.carID)))
    }
    func prepare(_ request: Request) throws -> Ticket {
        let v = vehicle
        let k = request.target
        let unready = SnowError(L("Diese Funktion ist gerade nicht verfügbar."))
        guard allowed else { throw SnowError(L("Die Steuerung ist gesperrt oder die Verbindung ist unterbrochen.")) }
        guard directLink == nil || k.radioGroup != nil,
            let ref = v.deviceIDs[k == .wake || directLink != nil ? .online : .battery], !ref.isEmpty, let device = v.deviceIDs[k],
            device == ref,
            let st = v[k], st.valid || (k.isButton && st.state == "unknown")
        else { throw unready }
        if !v.isDemo {
            guard ref == v.carID, v.deviceIDs[.online] == ref, (-20..<90).contains(now.timeIntervalSince(st.updated))
            else { throw unready }
            if k == .wake {
                guard v.flag(.online) == false else { throw unready }
            } else if v.flag(.online) != true || !v.isFresh {

                throw SnowError(L("Warte, bis das Fahrzeug online ist."))
            }
            if k.requiresPark {
                guard let parked = v.parkedAt, (-20..<90).contains(now.timeIntervalSince(parked)) else {
                    throw SnowError(L("Das Auto muss nachweislich in P stehen. Bitte live aktualisieren."))
                }
            }
            if k == .homeLink {
                guard let gps = v[.map], v.deviceIDs[.map] == ref,
                    (-20..<90).contains(now.timeIntervalSince(gps.updated)), v.coordinate(.map) != nil
                else { throw unready }
            }
        }
        let a = st.attributes
        let features = (a["supported_features"] as? NSNumber)?.intValue
        func has(_ n: Int) -> Bool { features.map { $0 & n != 0 } ?? true }
        var service = ""
        var title = ""
        var why = ""
        var word: String?
        var secure = false
        var args: Fields = [:]
        let active = st.isOn
        switch request {
        case .change:
            switch k {
            case .locked:
                guard ["locked", "unlocked"].contains(st.state) else { throw unready }
                let closed = st.state == "locked"
                service = closed ? "unlock" : "lock"
                title = closed ? L("Türen entriegeln") : L("Fahrzeug verriegeln")
                secure = closed
                if closed { why = L("Der Zugang zum Fahrzeug wird freigegeben.") }
            case .frunk, .trunk, .windows, .chargePort:
                guard ["closed", "open"].contains(st.state) else { throw unready }
                let opening = st.state == "closed"
                guard features != nil || v.isDemo, has(opening ? 1 : 2), k != .frunk || opening else { throw unready }
                if k == .chargePort && !opening {
                    guard v.flag(.plugged) == false, v.flag(.charging) != true else {
                        throw SnowError(L("Zieh erst das Ladekabel ab."))
                    }
                }
                let item: [Entity: String] = [
                    .frunk: L("Frunk"), .trunk: L("Kofferraum"), .windows: L("Fenster"), .chargePort: L("Ladeklappe"),
                ]
                service = opening ? "open_cover" : "close_cover"
                let part = item[k] ?? ""
                title =
                    opening ? (k == .windows ? L("Fenster lüften") : L("{0} öffnen", part)) : L("{0} schließen", part)
                why =
                    k == .frunk
                    ? L("Prüfe den Bereich vor der Haube. Schließe sie anschließend am Fahrzeug.")
                    : L("Prüfe vor der Bewegung, ob der Bereich am Fahrzeug frei ist.")
                if k == .trunk && opening && !has(2) {
                    why = L("Prüfe den Platz hinter dem Auto. Den Kofferraum musst du am Fahrzeug schließen.")
                }
                if k == .trunk && !opening {
                    why = L("Nur bei elektrischer Heckklappe. Der Schwenkbereich muss frei sein.")
                }
                secure = k != .chargePort
            case .cableLock:
                guard v.isDemo, v.available, st.state == "locked", v.flag(.plugged) == true,
                    ["stopped", "complete", "not_charging", "no_power"].contains(v.text(.charging) ?? ""),
                    v.flag(.start) != true
                else { throw SnowError(L("Das Kabel kann erst nach bestätigtem Ladestopp entriegelt werden.")) }
                service = "unlock"
                title = L("Ladekabel entriegeln")
                secure = true
            case .climate, .start, .defrost, .sentry, .autoLeft, .autoRight, .autoSteering:
                guard let active else { throw unready }
                if [.climate, .defrost].contains(k), let setting = v.text(.keeper), setting != "off" {
                    throw SnowError(L("Prüfe zuerst den aktiven Klimamodus."))
                }
                let items: [Entity: String] = [
                    .climate: L("Klimaanlage"), .start: L("Laden"), .defrost: L("Enteisen"),
                    .sentry: L("Wächtermodus"),
                    .autoLeft: L("Sitzautomatik links"), .autoRight: L("Sitzautomatik rechts"),
                    .autoSteering: L("Lenkradautomatik"),
                ]
                if k == .start {
                    guard v.flag(.plugged) == true, !v.chargeConflict,
                        active || v.flag(.charging) == false && v.text(.charging) != "starting"
                    else { throw unready }
                    title = active ? L("Laden stoppen") : L("Laden starten")
                } else {
                    title = active ? L("{0} ausschalten", items[k] ?? "") : L("{0} einschalten", items[k] ?? "")
                }
                service = active ? "turn_off" : "turn_on"
                secure = k == .sentry && active
            case .wake, .flash, .honk, .boombox, .keyless, .homeLink:
                let buttons: [Entity: String] = [
                    .wake: L("Fahrzeug aufwecken"), .flash: L("Lichthupe auslösen"), .honk: L("Hupen"),
                    .boombox: L("Furzgeräusch abspielen"), .keyless: L("Schlüsselloses Fahren freigeben"),
                    .homeLink: L("HomeLink betätigen"),
                ]
                service = "press"
                title = buttons[k] ?? ""
                if k == .wake && v.flag(.online) == true { throw unready }
                if k == .honk || k == .boombox { why = L("Das Signal kann draußen zu hören sein.") }
                if k == .homeLink || k == .keyless {
                    guard v.admin else { throw unready }
                    secure = true
                    word = k == .keyless ? L("FAHREN") : L("TOR")
                    why =
                        k == .keyless
                        ? L(
                            "Eine Person im Auto kann ohne eigenen Schlüssel losfahren. Gib das nur frei, wenn du selbst am Auto bist und die Fahrt beabsichtigst."
                        )
                        : L(
                            "Ein gekoppeltes Tor kann sich öffnen oder schließen. Nur auslösen, wenn du es siehst und sein Bewegungsbereich frei ist."
                        )
                }
            default: throw unready
            }
        case .installFirmware(let version):
            guard directLink == nil, !v.isDemo else { throw unready }
            try v.verifyInstallOffer(version, at:now)
            title = L("Version {0} in 2 Minuten installieren", version)
            why = L("Nur im sicher geparkten, leeren Auto bestätigen. Während der Installation kannst du nicht fahren. Das Laden pausiert. Türen, Fenster und Sicherheitsfunktionen können eingeschränkt sein. Plane mindestens 30 Minuten ein.")
            service = "scheduleFirmware"
            secure = true
        case .plan(let change):
            why = try checkPlan(change)
            title = change.label
            service = change.service
            secure = true
        case .temperatures(let left, let right):
            guard let bounds = v.adjuster(.climate), let previous = number(a["passenger_temperature"]),
                bounds.unit == "°C", bounds.accepts(previous), bounds.accepts(left), bounds.accepts(right),
                left != bounds.value || right != previous
            else { throw unready }
            title = L("Temperaturen einstellen")
            why =
                L("Links ") + amount(left, "°C", 1) + L(" · Rechts ") + amount(right, "°C", 1)
                + "\n" + L("Bisher ") + amount(bounds.value, "°C", 1) + L(" und ") + amount(previous, "°C", 1)
            service = "dualTemp"
            args = ["driver": left, "passenger": right]
        case .adjust(_, let n):
            guard let control = v.adjuster(k), control.accepts(n), abs(control.value - n) > 0.001 else {
                throw unready
            }
            let names: [Entity: String] = [
                .limit: L("Ladelimit"), .amps: L("Ladestrom"), .climate: L("Zieltemperatur"), .media: L("Lautstärke"),
            ]
            title = L("{0} auf {1} setzen", names[k] ?? "", amount(n, control.unit, 1))
            why =
                L("Bisher ") + amount(control.value, control.unit, 1)
                + (k == .climate ? L(". Die Zieltemperatur gilt für beide vorderen Plätze.") : "")
            switch k {
            case .media:
                guard features != nil, has(4) else { throw unready }
                service = "volume_set"
                args = ["volume_level": n / 100]
            case .climate:
                service = "set_temperature"
                args = ["temperature": n]
            case .limit, .amps:
                service = "set_value"
                args = ["value": n]
            default: throw unready
            }
        case .setLevel(_, let level):
            let options = (a["options"] as? [String]) ?? []
            if let mode = ClimateChoice(key: k) {
                guard options.contains(level), mode.modes.contains(level), mode.modes.contains(st.state),
                    level != st.state, let label = mode.label(level), let previous = mode.label(st.state)
                else { throw unready }
                title = mode.title + " · " + label
                why =
                    L("Bisher ") + previous + ". "
                    + (mode == .keeper
                        ? L(
                            "Prüfe die tatsächliche Temperatur am Fahrzeug. Verlasse dich bei Personen oder Tieren im Auto nie allein auf eine App."
                        )
                        : L(
                            "Der Schutz kann Energie verbrauchen und ist kein Ersatz für die Kontrolle des Innenraums."
                        ))
                service = "select_option"
                secure = true
                args = ["option": level]
                break
            }
            let labels = ["off": L("Aus"), "low": L("Niedrig"), "medium": L("Mittel"), "high": L("Hoch")]
            guard [.steering, .leftSeat, .rightSeat, .rearLeft, .rearCenter, .rearRight].contains(k),
                st.state != level, let label = labels[level],
                options.contains(level)
            else { throw unready }
            let name = k.seatName ?? L("Lenkrad")
            title = name + " · " + label
            service = "select_option"
            args = ["option": level]
        case .play:
            let playing = st.state == "playing"
            guard features != nil, ["playing", "paused", "idle"].contains(st.state), has(playing ? 1 : 16384) else {
                throw unready
            }
            title = playing ? L("Wiedergabe pausieren") : L("Wiedergabe starten")
            service = playing ? "media_pause" : "media_play"
        case .previous, .next:
            let back = request == .previous
            guard features != nil, has(back ? 16 : 32) else { throw unready }
            title = back ? L("Vorheriger Titel") : L("Nächster Titel")
            service = back ? "media_previous_track" : "media_next_track"
        }
        guard !service.isEmpty, !title.isEmpty else { throw unready }
        return Ticket(
            request: request, service: service, title: title, explanation: why, args: args, checkWord: word,
            authenticate: secure, subject: v.owner, car: device, state: st.state, changed: st.changed,
            nonce: generation, prepared: now, radioLink: directLink)
    }
    func validate(_ prior: Ticket, word: String) throws -> Ticket {
        let current = try prepare(prior.request)
        let elapsed = now.timeIntervalSince(prior.prepared)
        guard elapsed >= 0 && elapsed < 60, prior.nonce == generation, prior.car == current.car,
            prior.subject == current.subject,
            prior.state == current.state, prior.service == current.service, prior.title == current.title,
            prior.explanation == current.explanation, prior.changed == current.changed,
            prior.authenticate == current.authenticate, prior.checkWord == current.checkWord
        else {
            throw SnowError(L("Status oder Verbindung geändert. Bitte nochmals prüfen."))
        }
        if let required = current.checkWord,
            word.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() != required
        {
            throw SnowError(L("Das Bestätigungswort fehlt."))
        }
        guard directLink == prior.radioLink else {
            throw SnowError(L("Status oder Verbindung geändert. Bitte nochmals prüfen."))
        }
        if let target = prior.departureTarget {
            try target.authorize(prior.request, in: self)
        }
        return prior
    }
}

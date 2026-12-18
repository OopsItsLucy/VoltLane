import Foundation

// Narrow whitelist. Nothing from a form can select an SDK method or URL.
struct TeslaJob: Equatable {
    let name: String
    var value: Double = 0
    var latitude: Double = 0
    var longitude: Double = 0
    var plan: PlanChange?
    var passenger: Double?
    static func make(_ ticket: Ticket, vehicle: Telemetry) throws -> Self {
        let error = SnowError(L("Diese Funktion wird für dieses Fahrzeug nicht unterstützt."))
        guard !vehicle.isDemo, vehicle.source == .tesla, ticket.car == vehicle.carID else { throw error }
        switch ticket.request {
        case .installFirmware(let version):
            guard ticket.needsReview, ticket.authenticate, ticket.radioLink == nil,
                  ticket.service == "scheduleFirmware", ticket.subject == vehicle.owner,
                  vehicle.signedControl, ticket.changed == vehicle[.software]?.changed else { throw error }
            try vehicle.verifyInstallOffer(version, at:Date())
            return Self(name:"scheduleFirmware",value:120)
        case .change(let k):
            let on = ticket.service == "turn_on"
            let open = ticket.service == "open_cover"
            switch k {
            case .locked: return Self(name: ticket.service == "unlock" ? "unlock" : "lock")
            case .frunk:
                guard open else { throw error }
                return Self(name: "frunk")
            case .trunk:
                guard open else { throw error }
                return Self(name: "trunk")
            case .windows: return Self(name: open ? "vent" : "windows")
            case .chargePort: return Self(name: open ? "chargeOpen" : "chargeClose")
            case .start: return Self(name: on ? "start" : "stop")
            case .climate: return Self(name: on ? "heat" : "off")
            case .flash: return Self(name: "flash")
            case .honk: return Self(name: "horn")
            case .sentry: return Self(name: "sentry", value: on ? 1 : 0)
            case .defrost: return Self(name: "defrost", value: on ? 1 : 0)
            case .autoLeft: return Self(name: "autoLeft", value: on ? 1 : 0)
            case .autoRight: return Self(name: "autoRight", value: on ? 1 : 0)
            case .keyless:
                guard ticket.authenticate, ticket.checkWord == L("FAHREN") else { throw error }
                return Self(name: "drive")
            case .homeLink:
                guard ticket.authenticate, ticket.checkWord == L("TOR"), let pt = vehicle.coordinate(.map) else {
                    throw error
                }
                return Self(name: "garage", latitude: pt.latitude, longitude: pt.longitude)
            default: throw error
            }
        case .plan(let action):
            guard ticket.authenticate, ticket.service == action.service, action.row.valid else { throw error }
            return Self(name: action.service, plan: action)
        case .temperatures(let left, let right):
            guard ticket.service == "dualTemp" else { throw error }
            return Self(name: "dualTemp", value: left, passenger: right)
        case .adjust(let k, let n):
            switch k {
            case .limit: return Self(name: "limit", value: n)
            case .amps: return Self(name: "amps", value: n)
            case .climate: return Self(name: "temp", value: n)
            case .media: return Self(name: "volume", value: n)
            default: throw error
            }
        case .setLevel(let k, let level):
            if let mode = ClimateChoice(key: k), let n = mode.modes.firstIndex(of: level) {
                guard ticket.authenticate else { throw error }
                return Self(name: mode.rawValue, value: Double(n))
            }
            guard let index = ["off", "low", "medium", "high"].firstIndex(of: level) else { throw error }
            if k == .steering {
                guard index == 0 || index == 3 else { throw error }
                return Self(name: "wheel", value: index == 0 ? 0 : 1)
            }
            let ops: [Entity: String] = [
                .leftSeat: "seatLeft", .rightSeat: "seatRight",
                .rearLeft: "rearLeft", .rearCenter: "rearCenter", .rearRight: "rearRight",
            ]
            guard let op = ops[k] else { throw error }
            return Self(name: op, value: Double(index))
        case .play: return Self(name: "play")
        case .next: return Self(name: "next")
        case .previous: return Self(name: "previous")
        }
    }
}

enum SignedCommand {
    static func begin(vin: String, job: TeslaJob, identity: CommandIdentity) throws -> UInt {
        let handle = identity.raw.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) -> UInt in
            let ptr = bytes.bindMemory(to: UInt8.self).baseAddress
            if let action = job.plan {
                let row = action.row
                guard action.service == job.name, row.valid, job.passenger == nil else { return 0 }
                let s = row.timing
                let drop = action.removes
                return SnowStartPlan(
                    vin, job.name, row.token, drop ? 0 : Int32(s.days),
                    drop ? -1 : Int32(s.first ?? -1), drop ? -1 : Int32(s.last ?? -1),
                    !drop && s.once ? 1 : 0, !drop && s.enabled ? 1 : 0,
                    drop ? 0 : row.place.lat, drop ? 0 : row.place.lon,
                    drop ? "" : row.name, ptr, Int32(bytes.count))
            }
            if let right = job.passenger {
                guard job.name == "dualTemp" else { return 0 }
                return SnowStartPair(vin, job.value, right, ptr, Int32(bytes.count))
            }
            return SnowStart(
                vin, job.name, job.value, job.latitude, job.longitude, ptr,
                Int32(bytes.count))
        }
        guard handle != 0 else { throw SnowError(L("Die Aktion konnte nicht signiert werden.")) }
        return handle
    }
    static func next(_ id: UInt, reply: Data) async throws -> Data? {
        guard id != 0, reply.count <= 100_000 else { throw SnowError(L("Ungültige Fahrzeugantwort.")) }
        try Task.checkCancellation()
        return try await Task.detached(priority: .userInitiated) {
            var buffer = [UInt8](repeating: 0, count: 100_000)
            reply.copyBytes(to: &buffer, count: reply.count)
            let n = SnowNext(id, &buffer, Int32(reply.count), 100_000)
            switch n {
            case 1...100_000: return Data(buffer.prefix(Int(n)))
            case 0: return nil
            case -2: throw SnowError(L("Schlüssel nicht bestätigt. Bitte Kopplung in der Tesla-App prüfen."))
            case -3: throw SnowError(L("Das Fahrzeug hat die Aktion abgelehnt."), status: -3)
            default:
                throw SnowError(
                    L("Keine eindeutige Rückmeldung vom Fahrzeug. Aktualisiere vor einer weiteren Aktion."))
            }
        }.value
    }
    static func send(_ bytes: Data, session: SessionToken) async throws -> Data {
        try Fleet.validate(session)
        guard session.scopeCommands == true, Fleet.supportsKey(session.vin), !bytes.isEmpty, bytes.count <= 100_000
        else { throw SnowError(L("Die Befehlsfreigabe fehlt.")) }
        let result = try await Transport.json(
            session.region + "/api/1/vehicles/" + session.vin + "/signed_command", token: session.access,
            body: ["routable_message": bytes.base64EncodedString()])
        guard let encoded = result["response"] as? String, encoded.count <= 133_336,
            let data = Data(base64Encoded: encoded), !data.isEmpty, data.count <= 100_000
        else { throw SnowError(L("Die Fahrzeugantwort ist unvollständig.")) }
        return data
    }
    // A successful POST may describe a car that is still starting up.
    // The caller can poll status, but never repeats the wake request.
    enum WakeResult { case online, starting }
    static func wake(_ token: SessionToken) async throws -> WakeResult {
        try Fleet.validate(token)
        guard token.scopeCommands == true, Fleet.supportsKey(token.vin) else {
            throw SnowError(L("Für dieses Fahrzeug fehlt die Freigabe."))
        }
        let payload = try await Transport.json(
            token.region + "/api/1/vehicles/" + token.vin + "/wake_up", token: token.access, body: [:])
        guard let car = payload["response"] as? Fields, car["vin"] as? String == token.vin,
            let state = car["state"] as? String, ["online", "asleep", "waking", "offline"].contains(state)
        else { throw SnowError(L("Das Fahrzeug ist noch nicht bestätigt online. Bitte später den Status prüfen.")) }
        return state == "online" ? .online : .starting
    }
}

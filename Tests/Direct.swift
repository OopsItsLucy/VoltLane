import CryptoKit
import Foundation

extension Check {
    static let sampleVIN = "5YJ3E1EA0LF000001"
    static func sampleData() -> Fields {
        let now = Date().timeIntervalSince1970 * 1000
        return [
            "vin": sampleVIN, "display_name": "VoltLane", "state": "online",
            "charge_state": [
                "timestamp": now, "battery_level": 62, "battery_range": 190.0, "charge_limit_soc_min": 50,
                "charge_limit_soc_max": 100,
                "charge_limit_soc": 82, "charging_state": "Charging", "charge_current_request": 9,
                "charge_current_request_max": 13, "charge_port_door_open": true, "charger_power": 7,
            ],
            "drive_state": [
                "timestamp": now, "shift_state": NSNull(), "speed": NSNull(), "latitude": 1, "longitude": 1,
            ],
            "climate_state": [
                "timestamp": now, "is_climate_on": true, "driver_temp_setting": 20.5, "defrost_mode": 0,
                "climate_keeper_mode": "off", "cabin_overheat_protection": "On",
                "supports_fan_only_cabin_overheat_protection": true,
                "seat_heater_left": 2, "seat_heater_right": 0, "steering_wheel_heater": false,
                "auto_seat_climate_left": true, "auto_seat_climate_right": false,
            ],
            "vehicle_state": [
                "timestamp": now, "locked": true, "ft": 0, "rt": 0, "fd_window": 0, "fp_window": 0, "rd_window": 0,
                "rp_window": 0,
                "tpms_pressure_fl": 2.8, "tpms_pressure_fr": 2.7, "tpms_pressure_rl": 2.9, "tpms_pressure_rr": 2.75,
                "tpms_last_seen_pressure_time_fl": now / 1000 - 75, "tpms_last_seen_pressure_time_fr": now - 2000,
                "tpms_last_seen_pressure_time_rl": now / 1000, "tpms_last_seen_pressure_time_rr": now - 1400,
                "tpms_soft_warning_fr": true, "tpms_hard_warning_fl": false,
                "sentry_mode": false, "homelink_nearby": true, "remote_start_enabled": true,
                "car_version": "2026.40.2 test",
                "media_info": [
                    "audio_playback_status": "Playing", "audio_volume": 2.5, "audio_volume_max": 10,
                    "now_playing_title": "Soundcheck",
                ],
            ],
        ]
    }
    static func testCommands() async throws {
        let raw = sampleData()
        var v = try Fleet.decode(raw, expected: sampleVIN, cached: false, location: true)
        let generation = UUID()
        func gate(_ enabled: Bool = true) -> SessionGuard {
            .init(vehicle: v, generation: generation, canControl: enabled)
        }
        check(v.isFresh && v.charging && v.parkedAt != nil && v.chargeLabel == "Lädt", "live timestamps")
        check(!gate().allowed, "no default command scope")
        v.signedControl = true
        v.owner = "user-a"
        check(gate().allowed, "valid signed state")
        denied("advanced disabled") { _ = try gate().prepare(.change(.keyless)) }
        v.admin = true
        check(v.hasPressure && v.val(.pressureRL) == 2.9 && v.pressureWarning, "four wheels and soft warning")
        check(
            (74...88).contains(Date().timeIntervalSince(v.pressureTime ?? .distantPast)),
            "TPMS oldest timestamp in seconds")
        check(v.text(.keeper) == "off" && v.text(.overheat) == "on", "decoded cabin options")
        check(
            ClimateChoice.keeper.normalize("DogMode") == "dog" && ClimateChoice.keeper.normalize("party") == "camp",
            "real cabin aliases")
        check(
            ClimateChoice.overheat.normalize("no_ac") == "fan" && ClimateChoice.overheat.normalize("dog") == nil,
            "overheat aliases")
        denied("climate mode mismatch") { _ = try gate().prepare(.setLevel(.overheat, "dog")) }
        denied("climate mode no-op") { _ = try gate().prepare(.setLevel(.keeper, "off")) }
        v[.keeper]?.state = "dog"
        denied("cannot turn off occupied mode indirectly") { _ = try gate().prepare(.change(.climate)) }
        denied("cannot defrost over occupied mode") { _ = try gate().prepare(.change(.defrost)) }
        v[.keeper]?.state = "off"
        var limited = raw
        limited["climate_state"] = [
            "timestamp": Date().timeIntervalSince1970 * 1000, "cabin_overheat_protection": "on",
            "climate_keeper_mode": "unknown",
        ]
        limited["vehicle_state"] = [
            "tpms_pressure_rr": 24, "tpms_pressure_fr": 2.85,
            "tpms_last_seen_pressure_time_fr": Date().timeIntervalSince1970 + 3600, "tpms_hard_warning_fr": true,
        ]
        let cut = try Fleet.decode(limited, expected: sampleVIN, cached: false, location: false)
        check(
            cut[.keeper] == nil && cut[.overheat]?.attributes["options"] as? [String] == ["off", "on"],
            "vehicle-specific fan-only capability")
        check(
            cut[.pressureRR] == nil && cut.pressureTime == nil && cut.pressureWarning,
            "reject invalid pressure and future time")
        let examples: [(Request, String, Double)] = [
            (.setLevel(.keeper, "on"), "keeper", 1), (.setLevel(.keeper, "dog"), "keeper", 2),
            (.setLevel(.keeper, "camp"), "keeper", 3),
            (.setLevel(.overheat, "fan"), "overheat", 2), (.setLevel(.overheat, "off"), "overheat", 0),
            (.change(.locked), "unlock", 0), (.change(.frunk), "frunk", 0), (.change(.trunk), "trunk", 0),
            (.change(.windows), "vent", 0),
            (.change(.start), "stop", 0), (.change(.climate), "off", 0), (.change(.flash), "flash", 0),
            (.change(.honk), "horn", 0),
            (.change(.sentry), "sentry", 1), (.change(.defrost), "defrost", 1), (.change(.autoLeft), "autoLeft", 0),
            (.change(.autoRight), "autoRight", 1),
            (.change(.keyless), "drive", 0), (.change(.homeLink), "garage", 0),
            (.setLevel(.leftSeat, "high"), "seatLeft", 3), (.setLevel(.rightSeat, "low"), "seatRight", 1),
            (.setLevel(.steering, "high"), "wheel", 1),
            (.adjust(.climate, 19.5), "temp", 19.5), (.adjust(.amps, 12), "amps", 12),
            (.adjust(.limit, 75), "limit", 75), (.adjust(.media, 35), "volume", 35),
            (.previous, "previous", 0), (.next, "next", 0), (.play, "play", 0),
        ]
        let identity = CommandIdentity()
        for (request, op, n) in examples {
            let ticket = try gate().prepare(request)
            let current = try gate().validate(ticket, word: ticket.checkWord ?? "")
            let job = try TeslaJob.make(current, vehicle: v)
            check(ticket.id == current.id && job.name == op && n == job.value, "request " + op)
            let handle = try SignedCommand.begin(vin: sampleVIN, job: job, identity: identity)
            defer { SnowClose(handle) }
            let hello = try await SignedCommand.next(handle, reply: Data())
            check(hello?.count ?? 0 > 0 && hello?.range(of: identity.raw) == nil, "SDK pairing packet " + op)
        }
        let unlock = try gate().prepare(.change(.locked))
        denied("hardware charge limit") { _ = try gate().prepare(.adjust(.amps, 14)) }
        denied("invalid SDK interval") { _ = try gate().prepare(.adjust(.climate, 20.1)) }
        denied("no AC manual release") { _ = try gate().prepare(.change(.cableLock)) }
        denied("no override while plugged") { _ = try gate().prepare(.change(.chargePort)) }
        denied("no artificial wake") { _ = try gate().prepare(.change(.wake)) }
        denied("no simulated sound") { _ = try gate().prepare(.change(.boombox)) }
        denied("binary steering") { _ = try gate().prepare(.setLevel(.steering, "medium")) }
        v.parkedAt = nil
        denied("missing park") { _ = try gate().validate(unlock, word: "") }
        v.parkedAt = Date()
        v.owner = "user-b"
        denied("account switch") { _ = try gate().validate(unlock, word: "") }
        v.owner = "user-a"
        v.deviceIDs[.locked] = "5YJ3E1EA0LF000002"
        denied("mixed identities") { _ = try gate().validate(unlock, word: "") }
        v.deviceIDs[.locked] = sampleVIN
        v[.locked]?.updated = Date().addingTimeInterval(-93)
        denied("stale subsystem") { _ = try gate().validate(unlock, word: "") }
        v[.locked]?.updated = Date()
        v.afterSubmission = true
        denied("no second operation") { _ = try gate().validate(unlock, word: "") }
        v.afterSubmission = false
        v.snapshotOnly = true
        denied("cached is not live") { _ = try gate().validate(unlock, word: "") }
        var data = sampleData()
        data["vin"] = nil
        check(
            try !Fleet.decode(data, expected: sampleVIN, cached: false, location: true).isFresh,
            "no command if VIN is missing")
        data["vin"] = sampleVIN
        data["drive_state"] = ["timestamp": Date().timeIntervalSince1970, "speed": 15, "shift_state": "D"]
        check(
            try Fleet.decode(data, expected: sampleVIN, cached: false, location: false).parkedAt == nil,
            "driving blocks access controls")
        check(
            try Fleet.decode(data, expected: sampleVIN, cached: false, location: false)[.homeLink] == nil,
            "no location, no gate controls")
        let manager = Garage(fixture: ())
        var token = SessionToken(
            provider: .tesla, access: "synthetic", refresh: "not-valid", expires: .distantFuture, clientID: "fixture",
            region: Transport.europe, vin: sampleVIN)
        token.identity = "synthetic"
        token.scopeCommands = true
        token.keyFingerprint = identity.fingerprint
        manager.credentials[Provider.tesla.rawValue] = token
        manager.vehicle = Telemetry(source: .tesla)
        manager.signingID = identity.fingerprint
        manager.setSelectionInfo()
        manager.showSleeping(token)
        check(manager.validDevice && !manager.can(.change(.wake)), "no default wake")
        manager.controlEnabled = true
        check(manager.can(.change(.wake)) && !manager.can(.change(.locked)), "only wake possible")
        check(
            manager.canArmControl && manager.vehicle.dataLabel.hasPrefix("Ruhemodus"), "recent sleep explicitly shown"
        )
        manager.extraControls = true
        manager.vehicle.lastContact = Date().addingTimeInterval(-92)
        check(!manager.canArmControl && !manager.can(.change(.wake)), "expired sleep is never actionable")
        manager.expireControlsIfNeeded()
        check(
            !manager.controlEnabled && !manager.extraControls && !manager.validDevice,
            "expired access closes both switches")
        manager.showSleeping(token)
        manager.controlEnabled = true
        manager.life(.background)
        check(
            !manager.can(.change(.wake)) && !manager.controlEnabled && !manager.validDevice,
            "app switch locks controls")
        manager.signingID = "unrelated"
        check(!manager.readyForSigning, "unpaired device")
        denied("missing capability") {
            _ = try SignedCommand.begin(vin: sampleVIN, job: TeslaJob(name: "bad"), identity: identity)
        }
    }
    static func keyChecks() throws {
        let a = CommandIdentity()
        let b = CommandIdentity()
        check(a.raw.count == 32 && a.fingerprint != b.fingerprint, "device identity")
        let now = Date()
        let receiver = PersonalSetup(fingerprint: a.fingerprint, now: now)!
        let second = PersonalSetup(fingerprint: a.fingerprint, now: now)!
        check(receiver.request != second.request, "unique setup recipient")
        check(PersonalSetup(fingerprint: "wrong") == nil, "malformed expected identity")
        func encrypt(_ identity: CommandIdentity, route: String = PersonalSetup.nativeReturn,
                     region: String = "eu", age: TimeInterval = 0, secret: String = "fake-secret-for-testing") throws -> Data {
            let sender = P256.KeyAgreement.PrivateKey()
            let recipient = try P256.KeyAgreement.PublicKey(x963Representation: receiver.request)
            let header = PersonalSetup.marker + sender.publicKey.x963Representation
            let key = try sender.sharedSecretFromKeyAgreement(with: recipient)
                .hkdfDerivedSymmetricKey(using: SHA256.self, salt: receiver.request, sharedInfo: header, outputByteCount: 32)
            let clear = try JSONSerialization.data(withJSONObject: [
                "key": identity.raw.base64EncodedString(), "client": "example-client", "secret": secret,
                "issued": Int(now.addingTimeInterval(-age).timeIntervalSince1970), "region": region, "redirect": route
            ])
            let sealed = try AES.GCM.seal(clear, using: key, authenticating: header + receiver.request)
            return header + sealed.combined!
        }
        let parcel = try encrypt(a)
        let result = try receiver.open(parcel, now: now)
        check(result.key == a.raw && result.client == "example-client" && result.region == "eu", "device-bound setup")
        check(parcel.range(of: a.raw) == nil && parcel.range(of: Data("fake-secret".utf8)) == nil, "sealed credentials")
        denied("other recipient") { _ = try second.open(parcel, now: now) }
        denied("other registered identity") { _ = try receiver.open(encrypt(b), now: now) }
        denied("expired recipient") { _ = try receiver.open(parcel, now: now.addingTimeInterval(1801)) }
        denied("expired sender") { _ = try receiver.open(encrypt(a, age: 1900), now: now) }
        denied("misdated sender") { _ = try receiver.open(encrypt(a, age: -999), now: now) }
        denied("unauthorized redirect") { _ = try receiver.open(encrypt(a, route: "https://example.org/cb"), now: now) }
        denied("wrong region") { _ = try receiver.open(encrypt(a, region: "unknown"), now: now) }
        denied("malformed secret") { _ = try receiver.open(encrypt(a, secret: "abc"), now: now) }
        denied("truncated packet") { _ = try receiver.open(parcel.prefix(72), now: now) }
        denied("oversized packet") { _ = try receiver.open(parcel + Data(count: 5000), now: now) }
        for pos in [2, 22, 111, parcel.count - 1] {
            var changed = parcel
            changed[pos] ^= 0x40
            denied("modified registration") { _ = try receiver.open(changed, now: now) }
        }
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: tmp) }
        let pending = SetupInbox(directory: tmp, setup: receiver)
        try receiver.request.write(to: pending.requestURL)
        try parcel.write(to: pending.replyURL)
        let accepted = try pending.takeReply()
        let again = try pending.takeReply()
        check(accepted == parcel && again == nil && !FileManager.default.fileExists(atPath: pending.requestURL.path),
              "both staging files removed after verified import")
        try FileManager.default.createSymbolicLink(at: pending.replyURL, withDestinationURL: pending.requestURL)
        try parcel.write(to: pending.requestURL)
        denied("symlinked reply") { _ = try pending.takeReply() }
        try FleetEnrollment.verifyKey(a.publicPEM, expected: a.fingerprint)
        denied("wrong key") { try FleetEnrollment.verifyKey(b.publicPEM, expected: a.fingerprint) }
        denied("wrong key format") { try FleetEnrollment.verifyKey(Data([0]), expected: a.fingerprint) }
        let transfer = try DeviceTransfer.seal(a, client: "test-client", domain: "abc.example.org", us: true)
        let exported = transfer.sealed
        check(
            exported.range(of: a.raw) == nil && exported.range(of: Data("abc.example.org".utf8)) == nil,
            "encrypted transfer")
        let restored = try DeviceTransfer.open(exported, passcode: transfer.passcode.lowercased())
        check(
            restored.0.fingerprint == a.fingerprint && restored.1 == "test-client" && restored.2 == "abc.example.org"
                && restored.3, "restored device")
        check(restored.4 == nil, "legacy sfkey has no custom return")
        let direct = try DeviceTransfer.seal(a, client: "sample-id", domain: "", us: false,
                                             personalReturn: PersonalSetup.nativeReturn)
        let imported = try DeviceTransfer.open(direct.sealed, passcode: direct.passcode)
        check(imported.0.fingerprint == a.fingerprint && imported.4 == PersonalSetup.nativeReturn, "signed-in device setup route")
        denied("untrusted return in export") {
            _ = try DeviceTransfer.seal(a, client: "sample-id", domain: "", us: false, personalReturn:"other://login")
        }
        check(PersonalSetup.allowsReturn(PersonalSetup.nativeReturn), "personal native callback")
        for value in ["https://example.org/cb", "other://tesla/voltlane", "org.example.voltlane://other/voltlane",
                      PersonalSetup.nativeReturn+"?params=true",PersonalSetup.nativeReturn+"#fragment"] {
            check(!PersonalSetup.allowsReturn(value), "no alternate return URL in personal transfers")
        }
        denied("wrong transfer code") {
            _ = try DeviceTransfer.open(exported, passcode: "0000-0000-0000-0000-0000-0000-0000-0000")
        }
        var bad = exported
        bad[bad.count - 1] ^= 0x80
        denied("tampered transfer") { _ = try DeviceTransfer.open(bad, passcode: transfer.passcode) }
        denied("excessive transfer") {
            _ = try DeviceTransfer.open(exported + Data(count: 4096), passcode: transfer.passcode)
        }
        let page = try Data(contentsOf: URL(fileURLWithPath: "Support/Web/snowflake/return.html"))
        let archive = try PublicSite.make(publicKey: a.publicPEM, page: page)
        check(
            archive.range(of: a.raw) == nil && archive.range(of: a.publicPEM) != nil
                && archive.range(of: page) != nil, "public website only")
        denied("no raw key export") { _ = try PublicSite.make(publicKey: a.raw, page: page) }
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".zip")
        try archive.write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
        process.arguments = ["-tqq", file.path]
        try process.run()
        process.waitUntilExit()
        check(process.terminationStatus == 0, "ZIP directory and CRC")
        check(
            FleetEnrollment.userScopes(location: false, commands: false)
                == "openid offline_access vehicle_device_data", "default data scope")
        check(
            !FleetEnrollment.userScopes(location: false, commands: true).contains("location")
                && FleetEnrollment.userScopes(location: true, commands: true).contains("vehicle_charging_cmds"),
            "consent scoped")
        check(
            FleetEnrollment.pairingURL(domain: "ABC.example.org", vin: sampleVIN)?.absoluteString
                == "https://tesla.com/_ak/abc.example.org?vin=" + sampleVIN, "pairing URL")
        check(
            FleetEnrollment.pairingURL(domain: "bad.example.org/path", vin: sampleVIN) == nil,
            "pairing injection blocked")
    }
}

extension Check {
    @MainActor static func testStorageRefresh() async throws {
        let now = Date()
        let otherCar = "5YJ3E1EA0LF000002"
        var token = SessionToken(
            provider: .tesla, access: "memory-only-test", refresh: "not-a-session", expires: now.addingTimeInterval(3600),
            clientID: "test", region: Transport.europe, vin: sampleVIN, location: true, selectionName: "Aurora", identity: "fixture-a")
        let g = Garage(fixture: ())
        g.welcome = false
        g.sceneActive = true
        g.vehicle = Telemetry(source: .tesla)
        g.credentials[Provider.tesla.rawValue] = token
        g.setSelectionInfo()
        g.cachePlan = CachedRefresh.restore(token, from: nil)
        check(!g.checkIsDue(at: now), "no opt-in by default")
        check(g.vehicleTitle == "Aurora" && g.vehicleDetail == "Model 3", "no VIN or dots in hero")
        check(!g.vehicleDetail.contains(String(sampleVIN.suffix(4))), "no suffix in overview")
        check(Fleet.shortVIN(sampleVIN).hasSuffix("0001") && !Fleet.shortVIN(sampleVIN).contains("5YJ"), "labelled short VIN")
        check(Fleet.shortVIN("bad") == "–", "do not show unidentified suffix")
        token.autoCache = true
        g.cachePlan = CachedRefresh.restore(token, from: nil)
        check(g.checkIsDue(at: now), "existing opt-in migrates")
        g.cachePlan.lastAttempt = now
        let data = try PropertyListEncoder().encode(g.cachePlan)
        for word in [sampleVIN, token.identity!, token.access, token.refresh, token.selectionName!] {
            check(data.range(of: Data(word.utf8)) == nil, "no identity or login values in refresh preferences")
        }
        token.autoCache = nil
        g.cachePlan = CachedRefresh.restore(token, from: data, now: now)
        check(g.cachePlan.enabled, "preference persists across app launches")
        check(!g.checkIsDue(at: now.addingTimeInterval(299.9)), "no duplicate after immediate reopen")
        let due = now.addingTimeInterval(300)
        check(g.checkIsDue(at: due), "exact five minute interval")
        check(g.heartbeatInterval(at: now.addingTimeInterval(296)) == 4, "sub-heartbeat precision")
        g.life(.inactive)
        check(!g.checkIsDue(at: due), "inactive app never polls")
        g.life(.background)
        check(!g.checkIsDue(at: due), "background never polls")
        g.life(.active)
        check(g.checkIsDue(at: due), "overdue foreground allowed")
        g.controlEnabled = true
        check(!g.checkIsDue(at: due), "manual control protected")
        g.controlEnabled = false
        g.overlay = .manual
        check(!g.checkIsDue(at: due), "modal protected")
        g.overlay = nil
        g.page = .planner
        check(!g.checkIsDue(at: due), "planning protected")
        g.page = .overview
        g.vehicle.afterSubmission = true
        check(!g.checkIsDue(at: due), "no override of unresolved command")
        g.vehicle.afterSubmission = false
        g.waiting = true
        check(!g.checkIsDue(at: due), "login protected")
        g.waiting = false
        var other = token
        other.select(otherCar)
        check(!CachedRefresh.restore(other, from: data).enabled, "per-car consent")
        other = token
        other.identity = "fixture-b"
        check(!CachedRefresh.restore(other, from: data).enabled, "per-account consent")
        g.setSelectionInfo()
        var hits = [URLRequest]()
        var failure: Int?
        Transport.fixtureResponse = { request in
            hits.append(request)
            if let failure { throw SnowError("fixture", status: failure) }
            return ["response": sampleData()]
        }
        defer { Transport.fixtureResponse = nil }
        g.cachePlan.lastAttempt = now.addingTimeInterval(-3600)
        g.vehicle[.online] = Reading(state: "off", changed: now, updated: now)
        check(g.vehicle.isAsleep, "asleep fixture")
        g.maybeReadCache()
        g.maybeReadCache()
        await g.connectionWork?.value
        check(hits.count == 1, "one overdue poll, no catch-up")
        check(hits.first?.url?.absoluteString == token.region + "/api/1/vehicles/" + sampleVIN + "/vehicle_data_cached",
              "only the Tesla storage endpoint even for a sleeping car")
        check(hits.first?.httpMethod == "GET" && hits.first?.httpBody == nil, "read-only request")
        check(g.cachePlan.lastSuccess != nil && g.vehicle.battery == 62, "cache success is separate from measurement")
        check(g.vehicle.snapshotOnly && !g.vehicle.isFresh && !g.canArmControl && !g.vehicle.signedControl, "cache cannot arm control")
        check(g.vehicle[.destination] == nil && g.vehicle.plans == nil, "storage cannot supply location or plans")
        let prior = g.vehicle
        var late = prior
        late[.battery] = Reading(state: "10", changed: now, updated: now.addingTimeInterval(-300))
        late.keepNewerBattery(from: prior)
        check(late.battery == 62, "older remote reading cannot downgrade battery")
        late[.battery] = nil
        late.owner = "elsewhere"
        late.keepNewerBattery(from: prior)
        check(late.battery == nil, "no mixing accounts")
        g.maybeReadCache()
        await g.connectionWork?.value
        check(hits.count == 1, "no charge for a second tick")
        for code in [404, 429, 503, 412, 403, 401] {
            failure = code
            g.cachePlan.enabled = true
            g.cachePlan.retryAfter = nil
            g.cachePlan.lastAttempt = now.addingTimeInterval(-3000)
            g.nextAllowedFetch = .distantPast
            let count = hits.count
            g.maybeReadCache()
            await g.connectionWork?.value
            check(hits.count == count + 1, "no automatic live fallback after \(code)")
            check(g.cachePlan.enabled == ![412,403,401].contains(code), "retry policy \(code)")
            if code == 429 { check(g.cachePlan.nextCheck >= now.addingTimeInterval(900), "back off 15 minutes") }
            check(g.vehicle.battery == 62, "do not clear last available values after \(code)")
        }
        check(hits.allSatisfy { $0.url?.lastPathComponent == "vehicle_data_cached" && $0.httpMethod == "GET" },
              "automation never calls wake, live data, controls or even the status endpoint")
    }
}

extension Check {
    // All requests below are intercepted in LOCAL_VERIFICATION. No command
    // ticket is ever approved and the fake car is confined to this process.
    static func completeControlData() -> Fields {
        var data = sampleData()
        var body = data["vehicle_state"] as! Fields
        for field in ["df", "dr", "pf", "pr"] { body[field] = 0 }
        data["vehicle_state"] = body
        return data
    }

    @MainActor static func preparationGarage(_ page: Module = .control) -> Garage {
        let g = Garage(fixture: ())
        let token = SessionToken(
            provider: .tesla, access: "memory-only-test", refresh: "not-a-session", expires: .distantFuture,
            clientID: "test", region: Transport.europe, vin: sampleVIN, location: true, scopeCommands: true,
            keyFingerprint: "fixture-key", selectionName: "Aurora", identity: "fixture-a")
        g.welcome = false
        g.sceneActive = true
        g.vehicle = Telemetry(source: .tesla)
        g.credentials[Provider.tesla.rawValue] = token
        g.fleetSaved = true
        g.signingID = token.keyFingerprint
        g.setSelectionInfo()
        g.page = page
        g.cachePlan = CachedRefresh.restore(token, from: nil)
        g.simulatedWakeDelay = { _ in }
        return g
    }

    @MainActor static func testPreparation() async throws {
        var requests: [URLRequest] = []
        var states = ["asleep", "asleep", "online"]
        var result = completeControlData()
        var wakeVIN = sampleVIN
        var wakeState = "asleep"
        var responseError: Int?
        var pauses: [Int] = []
        var posts: [URLRequest] { requests.filter { $0.httpMethod == "POST" } }
        var paths: [String] { requests.compactMap { $0.url?.lastPathComponent } }
        Transport.fixtureResponse = { req in
            requests.append(req)
            if let code = responseError { throw SnowError("fixture", status: code) }
            switch req.url?.lastPathComponent {
            case sampleVIN:
                let status = states.isEmpty ? "online" : states.removeFirst()
                return ["response": ["vin": sampleVIN, "state": status]]
            case "wake_up": return ["response": ["vin": wakeVIN, "state": wakeState]]
            case "vehicle_data": return ["response": result]
            default: throw SnowError("Unexpected request")
            }
        }
        defer { Transport.fixtureResponse = nil }
        func advance(_ g: Garage) async {
            guard let job = g.preparation else { check(false, "Missing control preparation"); return }
            g.advancePreparation(job.id)
            g.advancePreparation(job.id)
            await g.preparationWork?.value
        }
        func ticket(_ g: Garage) -> Ticket? {
            guard case .command(let ref) = g.overlay else { return nil }
            return ref.value
        }
        func incomplete(_ g: Garage) -> Bool {
            if case .incomplete = g.preparation?.step { return true }
            return false
        }
        func failed(_ g: Garage) -> Bool {
            if case .failed = g.preparation?.step { return true }
            return false
        }
        let g = preparationGarage()
        g.simulatedWakeDelay = { seconds in pauses.append(seconds) }
        g.performShortcut(.lock)
        check(g.page == .control && g.preparation?.requested == .locked, "lock shortcut enters controls")
        check(requests.isEmpty && g.preparation?.step == .checking, "foreground status check starts on tap")
        await advance(g)
        check(g.preparation?.step == .asleep && g.vehicle.recentSleep, "sleep requires new confirmation")
        check(paths == [sampleVIN] && posts.isEmpty, "status is the only pre-confirmation call")
        await advance(g)
        check(posts.count == 1 && paths == [sampleVIN,"wake_up",sampleVIN,sampleVIN,"vehicle_data"], "exactly one wake and no action")
        check(pauses == [5,10], "bounded status wait until online")
        check(!g.networkBusy && g.controlEnabled && g.vehicle.parkConfirmed, "ready after wake and fresh live data")
        check(ticket(g) == nil && g.overlay == nil, "an unknown lock state never implies unlock")
        let query = requests.last?.url?.absoluteString ?? ""
        check(query.contains("charge_state%3Bclimate_state%3Bvehicle_state%3Bdrive_state")
              && !query.contains("location_data") && !query.contains(";"), "one encoded control query with no location")
        check(g.vehicle[.map] == nil, "control flow does not retain coordinates")
        g.overlay = nil
        g.controlEnabled = false
        var auths = 0
        g.simulatedAuthentication = { _ in auths += 1; return false }
        let total = requests.count
        g.useControl(.locked)
        await g.commandWork?.value
        check(g.preparation == nil && !g.approvalBusy && g.overlay == nil, "no switch or unlock review")
        check(auths == 1 && requests.count == total, "owner authentication cancelled, no transmission")

        requests = []
        let hvac = preparationGarage(.overview)
        hvac.performShortcut(.climate)
        check(hvac.page == .climate && hvac.preparation?.requested == .climate, "shortcut opens actual climate")
        await advance(hvac)
        check(paths == [sampleVIN,"vehicle_data"] && posts.isEmpty, "awake Tesla never receives wake")
        check(hvac.canUsePanel && hvac.vehicle.adjuster(.climate)?.value == 20.5, "real temperature controls available")
        check(ticket(hvac) == nil && hvac.commandWork == nil, "unknown climate not inverted by a neutral shortcut")
        hvac.overlay = nil

        requests = []
        let partial = preparationGarage()
        result = ["state":"online","vin":sampleVIN,"charge_state":sampleData()["charge_state"]!]
        partial.beginPreparation()
        await advance(partial)
        check(incomplete(partial) && !partial.controlEnabled && !partial.canUsePanel, "charge-only screenshot cannot arm doors")
        check(partial.vehicle.partialLive && partial.vehicle.flag(.locked) == nil, "partial live not a lock state")
        check(!partial.vehicle.hasControlInputs(.chargePort), "charge flap still needs confirmed parking")
        partial.page = .overview
        check(!partial.canUsePanel, "no generic controls switch for charge data only")
        partial.page = .control
        check(paths == [sampleVIN,"vehicle_data"] && requests.last?.url?.query != nil, "no hidden default retry")
        result = completeControlData()
        await advance(partial)
        check(paths == [sampleVIN,"vehicle_data",sampleVIN,"vehicle_data"] && requests.last?.url?.query == nil,
              "explicit default read only on second choice")
        check(partial.overlay == nil && partial.canUsePanel && partial.controlEnabled && posts.isEmpty,
              "default read recovers full control safely")
        requests = []
        let missing = preparationGarage(.climate)
        result["climate_state"] = nil
        missing.beginPreparation()
        await advance(missing)
        check(incomplete(missing) && !missing.controlEnabled, "missing climate data stays actionable")
        await advance(missing)
        check(incomplete(missing) && missing.preparation?.defaultFields == true, "one fallback only")
        await advance(missing)
        check(requests.count == 4 && posts.isEmpty, "no extra fallback or side effect")
        result = completeControlData()
        requests = []
        let moving = preparationGarage()
        result["drive_state"] = ["timestamp":Date().timeIntervalSince1970*1000,"shift_state":"D","speed":1]
        moving.useControl(.locked)
        await advance(moving)
        check(!moving.vehicle.parkConfirmed && incomplete(moving) && ticket(moving) == nil, "moving car remains protected")
        requests = []
        result = completeControlData()
        let changed = preparationGarage()
        changed.vehicle[.locked] = Reading(state:"unlocked")
        changed.useControl(.locked)
        await advance(changed)
        check(changed.canUsePanel && changed.overlay == nil && posts.isEmpty, "state change cannot invert user intent")

        requests = []
        let offline = preparationGarage()
        states = ["offline"]
        offline.beginPreparation()
        await advance(offline)
        check(offline.preparation?.step == .offline && !offline.vehicle.recentSleep &&
              paths == [sampleVIN] && posts.isEmpty, "offline is distinct and never itself authorizes waking")
        requests = []
        let leave = preparationGarage()
        states = ["asleep"]
        leave.useControl(.locked)
        await advance(leave)
        if let id = leave.preparation?.id {
            leave.life(.background)
            leave.advancePreparation(id)
        }
        check(leave.preparation == nil && paths == [sampleVIN] && !leave.controlEnabled, "background cancels wake")
        requests = []
        let cancel = preparationGarage()
        cancel.showSleeping(cancel.fleetToken!)
        cancel.useControl(.wake)
        check(cancel.preparation?.step == .asleep && requests.isEmpty, "recent verified sleep goes straight to question")
        cancel.go(.climate)
        check(cancel.preparation == nil && cancel.overlay == nil && requests.isEmpty, "changing tabs cancels wake")
        let expired = preparationGarage()
        expired.showSleeping(expired.fleetToken!)
        expired.beginPreparation()
        expired.vehicle.lastContact = Date().addingTimeInterval(-120)
        await advance(expired)
        check(failed(expired) && requests.isEmpty, "expired wake consent cannot post")
        let wrongKey = preparationGarage()
        wrongKey.signingID = "mismatch"
        wrongKey.useControl(.locked)
        check(wrongKey.preparation == nil && wrongKey.page == .connections && requests.isEmpty, "missing key directs to setup")
        let changedOwner = preparationGarage()
        changedOwner.showSleeping(changedOwner.fleetToken!)
        changedOwner.beginPreparation()
        changedOwner.credentials[Provider.tesla.rawValue]?.identity = "new-owner"
        await advance(changedOwner)
        check(changedOwner.preparation == nil && requests.isEmpty, "consent tied to the same account")
        let stale = preparationGarage()
        stale.showSleeping(stale.fleetToken!)
        stale.beginPreparation()
        states = Array(repeating:"asleep",count:5)
        await advance(stale)
        check(failed(stale) && posts.count == 1 && requests.count == 6 && !paths.contains("vehicle_data"),
              "no wake loop or live request on timeout")
        requests = []
        let mismatch = preparationGarage()
        mismatch.showSleeping(mismatch.fleetToken!)
        mismatch.beginPreparation()
        wakeVIN = "5YJ3E1EA0LF000002"
        await advance(mismatch)
        check(failed(mismatch) && paths == ["wake_up"] && !mismatch.controlEnabled, "reject wrong wake response")
        wakeVIN = sampleVIN
        requests = []
        let immediate = preparationGarage(.climate)
        immediate.showSleeping(immediate.fleetToken!)
        immediate.beginPreparation()
        wakeState = "online"
        await advance(immediate)
        check(paths == ["wake_up","vehicle_data"] && posts.count == 1 && immediate.overlay == nil,
              "immediate wake reads once with no action")
        requests = []
        let tooMany = preparationGarage()
        responseError = 429
        tooMany.beginPreparation()
        await advance(tooMany)
        check(failed(tooMany) && tooMany.nextAllowedFetch.timeIntervalSinceNow > 800, "control fetch respects rate limit")
        if let id = tooMany.preparation?.id { tooMany.cancelPreparation(id) }
        tooMany.beginPreparation()
        await advance(tooMany)
        check(failed(tooMany) && requests.count == 1 && posts.isEmpty, "rate limit blocks repeat taps")
        responseError = nil
        requests = []
        _ = try await Fleet.data(g.fleetToken!, cached: false, schedules: true)
        check(requests.first?.url?.absoluteString.contains("%3Blocation_data%3Bpreconditioning_schedule_data%3Bcharge_schedule_data") == true,
              "schedule read encodes complete endpoint list")
    }
}

import AppKit
import Foundation
import SwiftUI

// Local fixtures only. Does not read saved app sessions or call a real server.
@main @MainActor
enum Check {
    static var count = 0
    static var errors = [String]()
    static func check(_ condition: Bool, _ name: String) {
        count += 1
        if !condition { errors.append(name) }
    }
    static func denied(_ name: String, _ block: () throws -> Void) {
        do {
            try block()
            check(false, name)
        } catch { check(true, name) }
    }
    static func main() async {
        do {
            #if os(macOS)
            macVault()
            #endif
            let yearFixture = "0003" + String(repeating: "0", count: 5)
            check(BodyFit.modelYear(yearFixture + "K0000000") == 2019, "Legacy console year")
            check(BodyFit.modelYear(yearFixture + "M0000000") == 2021, "Refresh console year")
            check(BodyFit.modelYear("invalid") == nil, "Ignore invalid console year")
            let previousChoice = try JSONDecoder().decode(CoachworkChoice.self, from: Data("{}".utf8))
            check(previousChoice.earlyConsole == nil, "Previous preferences keep automatic console")
            let explicitChoice = CoachworkChoice(earlyConsole: false)
            let restoredChoice = try JSONDecoder().decode(CoachworkChoice.self, from: JSONEncoder().encode(explicitChoice))
            check(restoredChoice == explicitChoice, "Manual console preference round-trip")
            try formatting()
            try profiles()
            try actions()
            try direct()
            try report()
            try weeklyMileage()
            try offline()
            try designs()
            try await wheels()
            try visual()
            try await authentication()
            try await testStorageRefresh()
            try await testPreparation()
            try await testLiveSession()
            try await testVehiclePulse()
            try await testInstallOffer()
            try await testLocalDriver()
            try testPanels()
            try await pairedSettings()
            try await testOfflineWake()
            try await testCommands()
            try await testPlans()
            try await testAutomaticDeparture()
            try keyChecks()
        } catch { errors.append("Unexpected failure: " + String(describing: error)) }
        for e in errors { print("FAIL " + e) }
        print("Swift checks: \(count) / Failures: \(errors.count)")
        if !errors.isEmpty { exit(1) }
    }
    static func formatting() throws {
        check(number("12,5") == 12.5, "decimal comma")
        check(number(true) == nil && number(false) == nil, "boolean is not a measurement")
        check(number("nan") == nil && number("inf") == nil && number(NSNull()) == nil, "invalid numbers")
        check(digits(12345.6, 1) == "12.345,6", "local format")
        check(calendarDate("2026-02-29") == nil && calendarDate("2024-02-29") != nil, "leap year")
        check(calendarDate("2023-02-31") == nil, "unreal date")
        check(versionString("v2026.40.4", firmware: true) == "2026.40.4", "vehicle version")
        check(versionString("2026.4.3 other", firmware: true) == nil, "firmware validation")
        check(versionString("14.3 Lite") == "14.3 Lite", "fsd suffix")
        check(versionString(".14_3<script>") == nil, "reject injection")
        var v = Telemetry.sample()
        v[.inside] = Reading(state: "68", attributes: ["unit_of_measurement": "°F"])
        check(v.degrees(.inside) == 20, "degree conversion")
        v[.range] = Reading(state: "100", attributes: ["unit_of_measurement": "mi"])
        check(abs((v.km(.range) ?? 0) - 160.9344) < 0.001, "miles conversion")
        v[.power] = Reading(state: "11000", attributes: ["unit_of_measurement": "W"])
        check(v.power == 11, "watts conversion")
        v[.battery] = Reading(state: "109")
        check(v.battery == nil, "battery percent bounds")
        v[.map] = Reading(state: "unknown", attributes: ["latitude": 10, "longitude": 15])
        check(v.coordinate(.map) == nil, "invalid tracker")
        v[.map] = Reading(state: "not_home", attributes: ["latitude": 120, "longitude": 300])
        check(v.coordinate(.map) == nil, "invalid coordinates")
        v[.map] = Reading(state: "known", attributes: ["latitude": 1, "longitude": 1])
        check(v.coordinate(.map)?.latitude == 1, "valid coordinates")
    }
    static func actions() throws {
        var v = Telemetry.sample()
        let marker = UUID()
        func gate(_ enabled: Bool = true) -> SessionGuard {
            SessionGuard(vehicle: v, generation: marker, canControl: enabled)
        }
        let unlock = try gate().prepare(.change(.locked))
        check(unlock.authenticate && unlock.service == "unlock", "unlock needs owner")
        let current = try gate().validate(unlock, word: "")
        check(current.target == .locked && current.car == "sample-car", "revalidation")
        denied("stale confirmation") {
            _ = try SessionGuard(vehicle: v, generation: marker, canControl: true, now: Date().addingTimeInterval(61))
                .validate(unlock, word: "")
        }
        denied("new session") {
            _ = try SessionGuard(vehicle: v, generation: UUID(), canControl: true).validate(unlock, word: "")
        }
        denied("read-only switch") { _ = try gate(false).prepare(.change(.locked)) }
        v.simulate(unlock)
        check(v.flag(.locked) == false, "simulate unlock")
        denied("state changed") { _ = try gate().validate(unlock, word: "") }
        v = Telemetry.sample()
        v.deviceIDs[.locked] = "second"
        denied("wrong vehicle") { _ = try gate().prepare(.change(.locked)) }
        v = Telemetry.sample()
        v.owner = "other"
        denied("changed user") { _ = try gate().validate(unlock, word: "") }
        v = Telemetry.sample()
        v.admin = false
        denied("keyless admin") { _ = try gate().prepare(.change(.keyless)) }
        v.admin = true
        for (key, word) in [(Entity.homeLink, "TOR"), (.keyless, "FAHREN")] {
            let item = try gate().prepare(.change(key))
            check(item.authenticate && item.checkWord == word, "sensitive challenge")
            denied("missing challenge") { _ = try gate().validate(item, word: "") }
            _ = try gate().validate(item, word: word)
        }
        for request in [
            Request.change(.software), .change(.range), .change(.map), .change(.doorFL), .change(.battery),
            .adjust(.limit, 101), .adjust(.limit, 42), .adjust(.limit, .nan), .adjust(.amps, 1.65),
            .setLevel(.leftSeat, "invalid"), .adjust(.climate, 16.9),
        ] {
            denied("reject \(request)") { _ = try gate().prepare(request) }
        }
        for (r, service) in [
            (Request.change(.trunk), "open_cover"), (.change(.frunk), "open_cover"),
            (.change(.windows), "open_cover"), (.change(.climate), "turn_on"), (.change(.defrost), "turn_on"),
            (.change(.sentry), "turn_on"), (.change(.autoRight), "turn_on"), (.change(.flash), "press"),
            (.change(.boombox), "press"), (.change(.honk), "press"), (.adjust(.climate, 20.5), "set_temperature"),
            (.adjust(.amps, 12), "set_value"), (.adjust(.limit, 85), "set_value"),
            (.setLevel(.rightSeat, "low"), "select_option"), (.setLevel(.leftSeat, "medium"), "select_option"),
            (.setLevel(.steering, "high"), "select_option"), (.previous, "media_previous_track"),
            (.next, "media_next_track"), (.play, "media_play"), (.adjust(.media, 36), "volume_set"),
        ] {
            let item = try gate().prepare(r)
            check(item.service == service, "service \(r)")
            check(JSONSerialization.isValidJSONObject(item.args), "JSON arguments")
            check(item.target == r.target && item.car == "sample-car", "ticket for selected vehicle")
            var simulated = v
            simulated.simulate(item)
        }
        let temp = try gate().prepare(.adjust(.climate, 20))
        v[.climate]?.attributes["temperature"] = 19.5
        denied("attribute drift") { _ = try gate().validate(temp, word: "") }
        v = Telemetry.sample()
        denied("no cable release while charging") { _ = try gate().prepare(.change(.cableLock)) }
        denied("no flap close while plugged") { _ = try gate().prepare(.change(.chargePort)) }
        let halt = try gate().prepare(.change(.start))
        check(halt.service == "turn_off", "stop is explicit")
        v.simulate(halt)
        check(!v.charging && v.plugged, "stop keeps cable")
        let eject = try gate().prepare(.change(.cableLock))
        check(eject.service == "unlock", "cable can unlock after stop")
        v[.charging]?.state = "starting"
        denied("cable still starting") { _ = try gate().prepare(.change(.cableLock)) }
        v = Telemetry.sample()
        v.simulatePlug()
        check(!v.charging && !v.plugged, "demo detach")
        denied("no charging start without cable") { _ = try gate().prepare(.change(.start)) }
        v.simulatePlug()
        check(v.charging && v.plugged, "demo attach")
        v = Telemetry.sample()
        v[.plugged]?.state = "off"
        check(!v.charging && v.chargeConflict, "conflicting cable state")
        v = Telemetry.sample()
        v[.media]?.attributes["supported_features"] = 0
        denied("unsupported media") { _ = try gate().prepare(.play) }
        v = Telemetry.sample()
        v.source = .tesla
        denied("fleet read only") { _ = try gate().prepare(.change(.locked)) }
        v.carID = "5YJ3E1EA0LF000001"
        v.owner = "synthetic"
        for k in v.values.keys { v.deviceIDs[k] = v.carID }
        v.signedControl = true
        v.parkedAt = Date()
        v.capturedAt = Date()
        v.connected = false
        denied("disconnected") { _ = try gate().prepare(.change(.locked)) }
        v.connected = true
        v.lastContact = Date().addingTimeInterval(-90)
        denied("stale response") { _ = try gate().prepare(.change(.locked)) }
        v.lastContact = Date()
        v[.online]?.state = "off"
        denied("sleeping car") { _ = try gate().prepare(.change(.locked)) }
        check(try gate().prepare(.change(.wake)).service == "press", "manual wake only")
        v[.online]?.state = "on"
        v[.trunk]?.attributes["supported_features"] = 1
        v[.trunk]?.state = "open"
        denied("no unsupported closing") { _ = try gate().prepare(.change(.trunk)) }
        check(try gate().prepare(.change(.locked)).authenticate, "authorized direct control")
        v.simulate(unlock)
        check(v.flag(.locked) == true, "real data cannot be mutated by demo")
    }
    static func direct() throws {
        let id = "5YJ3E1EA7KF000000"
        let row: Fields = [
            "vin": id, "display_name": "VoltLane", "state": "online",
            "charge_state": [
                "battery_level": 61, "battery_range": 220, "charging_state": "Charging", "charge_limit_soc": 82,
                "charger_power": 7, "charge_current_request": 15, "minutes_to_full_charge": 50,
                "timestamp": 1_700_000_000_000,
            ],
            "climate_state": [
                "inside_temp": 19.0, "outside_temp": -2.0, "is_climate_on": true, "driver_temp_setting": 22.5,
            ],
            "vehicle_state": [
                "odometer": 39000, "car_version": "2026.40.4 example", "locked": true, "ft": 0, "rt": 0, "df": 0,
                "pf": 0, "dr": 1, "pr": 0, "software_update": ["version": "2026.42.1", "status": "available"],
            ],
            "drive_state": ["longitude": 7, "latitude": 47],
        ]
        let v = try Fleet.decode(row, expected: id, cached: false, location: false)
        check(
            v.battery == 61 && !v.charging && !v.isFresh && v.power == 7 && v.val(.limit) == 82, "Tesla charge fields"
        )
        check(v.flag(.doorRL) == true && v.flag(.trunk) == false && v.flag(.locked) == true, "Tesla body flags")
        check(v.km(.odometer) == 39000 * 1.609344 && v.km(.range) == 220 * 1.609344, "Tesla distances")
        check(v.firmware == "2026.40.4" && v.flag(.software) == true, "Tesla update")
        check(v.coordinate(.map) == nil, "no location unless opted in")
        let allowed = try Fleet.decode(row, expected: id, cached: false, location: true)
        check(allowed.coordinate(.map)?.longitude == 7, "optional location")
        let stored = try Fleet.decode(row, expected: id, cached: true, location: true)
        check(!stored.charging && stored.snapshotOnly && stored.coordinate(.map) == nil, "cached state is never live")
        check(stored[.battery]?.updated.timeIntervalSince1970 == 1_700_000_000, "original timestamp")
        denied("other vin") {
            _ = try Fleet.decode(row, expected: "5YJ3E1EA7KF000001", cached: false, location: true)
        }
        check(!Fleet.validVIN("../api/1") && !Fleet.validVIN("5YJ3E1EA7KF00000I"), "invalid vin")
        denied("reject untrusted hostname") {
            try Fleet.validate(
                SessionToken(
                    provider: .tesla, access: "sample", refresh: "", expires: Date(), clientID: "example",
                    region: "https://invalid.invalid"))
        }
    }
    static func report() throws {
        let v = Telemetry.sample()
        let current = v.report!
        let now = Date()
        let data = try JSONEncoder().encode(current)
        var dict = try JSONSerialization.jsonObject(with: data) as! Fields
        check(DriveReport.parse(dict) == current, "report round trip")
        var real = Telemetry(source: .tesla)
        real.localReport = DriveReport.parse(dict)
        real.reportChecked = now
        check(real.localReport == current && real.reportTime != nil, "local report decoding")
        real[.odometer] = Reading(state: String(current.odometer + 0.9), attributes: ["unit_of_measurement": "km"])
        check(real.yearDistance == current.yearKm, "no phantom km")
        real[.odometer]?.state = String(current.odometer + 17.6)
        check(
            real.yearDistance == current.yearKm + 17 && real.dayDistance(now) == current.daily[0].km + 17,
            "difference since report")
        real[.odometer]?.state = String(current.odometer + 5200)
        check(real.yearDistance == current.yearKm, "implausible delta ignored")
        real.localReport = nil
        check(real.report == nil, "report removed")
        let past = current.releases[1]
        dict["fsd"] = past.fsd
        check(DriveReport.parse(dict)?.fsd == "", "mismatched FSD not carried forward")
        real.localReport = current
        real.localReport?.fsd = "14.3"
        real[.software] = Reading(state: "off", attributes: ["installed_version": "2026.99.1"])
        check(real.fsd == nil, "wrong firmware suppresses FSD")
        real.localReport?.date = "2020-01-01"
        check(real.yearDistance == nil, "wrong year ignored")
        dict["date"] = "2099-12-31"
        check(DriveReport.parse(dict) == nil, "future measurements rejected")
        dict["date"] = dayID(Date())
        dict["yearKm"] = 12_000_000
        check(DriveReport.parse(dict) == nil, "reject impossible year distance")
        check(v.lastDays(7).count == 7 && v.lastDays(30).last?.id == dayID(now), "calendar aligned")
        let bytes = MileageCSV(current).data
        let text = String(data: bytes, encoding: .utf8)!
        check(
            !text.contains("VoltLane") && !text.contains("2026.40.4") && text.contains("Datum;Kilometer"),
            "private CSV")
    }
    static func offline() throws {
        var car = Telemetry.sample()
        car.carID = "sample-car"
        var token = SessionToken(
            provider: .tesla, access: "invalid", refresh: "", expires: .distantFuture, clientID: "")
        let now = Date().addingTimeInterval(1)
        check(OfflineStand(car, session: token, now: now) == nil, "demo never saved")
        car.source = .tesla
        token.vin = car.carID
        check(OfflineStand(car, session: token, now: now) == nil, "opt in required")
        token.retainStand = true
        car[.map]?.attributes["latitude"] = 52.520008
        car[.battery]?.attributes["hidden"] = "never included"
        car[.inside]?.attributes["unit_of_measurement"] = "°F"
        car[.inside]?.state = "68"
        car[.range]?.attributes["unit_of_measurement"] = "mi"
        car[.odometer]?.attributes["unit_of_measurement"] = "mi"
        guard let stand = OfflineStand(car, session: token, now: now) else {
            throw SnowError("offline stand missing")
        }
        let representation = try JSONEncoder().encode(stand)
        let json = String(decoding: representation, as: UTF8.self)
        check(
            !["52.520008", "latitude", "never included", "sample-car", "example", "locked", "invalid", "home"]
                .contains(where: { json.contains($0) }), "strict snapshot scope")
        let decoded = try JSONDecoder().decode(OfflineStand.self, from: representation)
        check(decoded == stand, "snapshot roundtrip")
        token.stand = decoded
        guard let copy = token.lastDisplay(now: now) else { throw SnowError("offline copy missing") }
        check(copy.storedAt == stand.time && copy.lastContact == nil && !copy.connected, "offline timestamp")
        check(copy.battery == car.battery && copy.km(.range) == car.km(.range), "distance conversion on snapshot")
        check(copy.odometer == car.odometer && copy.degrees(.inside) == 20, "temperature normalization on snapshot")
        check(
            copy.coordinate(.map) == nil && copy.flag(.locked) == nil && !copy.charging && copy.report == nil,
            "no inferred stale state")
        check(copy.firmware == car.firmware && copy.updateLabel == "Status offen", "no cached availability claims")
        let gate = SessionGuard(vehicle: copy, generation: UUID(), canControl: true, now: now)
        check(!gate.allowed && copy.snapshotOnly, "cached commands fail closed")
        denied("no local wake") { _ = try gate.prepare(.change(.wake)) }
        check(stand.display(for: .reportOnly, now: now) == nil, "cannot cross providers")
        check(
            stand.display(for: .tesla, now: stand.time.addingTimeInterval(-1)) == nil,
            "future offline stand rejected")
        check(stand.display(for: .tesla, now: stand.time.addingTimeInterval(604800)) == nil, "expired copy hidden")
        token.retainStand = false
        check(token.lastDisplay(now: now) == nil, "opt out checked on read")
        token.retainStand = true
        car.deviceIDs[.range] = "another"
        car[.inside]?.updated = .distantPast
        let reduced = OfflineStand(car, session: token, now: now)
        check(
            reduced?.range == nil && reduced?.inside == nil && reduced?.percent == 76,
            "cross-car and expired readings removed")
        car.deviceIDs[.battery] = "another"
        check(OfflineStand(car, session: token, now: now) == nil, "battery identity required")
        car.deviceIDs[.battery] = car.carID
        token.vin = ""
        check(OfflineStand(car, session: token, now: now) == nil, "assigned car required")
        token.vin = car.carID
        token.stand = OfflineStand(car, session: token, now: now)
        check(token.lastDisplay(now: now)?.battery == 76, "fleet stand")
        token.select("other-fixture")
        check(token.stand == nil && token.retainStand == nil, "switching vehicle removes prior snapshot")
        token.retainStand = true
        token.vin = car.carID
        car.connected = false
        check(OfflineStand(car, session: token, now: now) == nil, "offline cannot overwrite")
        car.connected = true
        car[.battery]?.updated = .distantPast
        check(OfflineStand(car, session: token, now: now) == nil, "unknown battery date rejected")
    }
    static func designs() throws {
        let colors =
            Look.paints.map { $0.1 } + Look.colors.map { $0.1 } + [
                "000000", "FFFFFF", "808080", "0000FF", "00FF00", "FF00FF", "FF0000", "C0FFEE", "00FFFF", "FFFF01",
            ]
        for hex in colors { check(Pigment(hex).hex == hex, "sRGB roundtrip " + hex) }
        var sample = Pigment("000000")
        sample.hue = 0.5
        sample.saturation = 1
        sample.brightness = 1
        check(sample.hex == "00FFFF", "cyan from black")
        let presets = try FileManager.default.contentsOfDirectory(
            at: URL(fileURLWithPath: "Designs", isDirectory: true), includingPropertiesForKeys: nil
        ).filter { $0.pathExtension == "json" }
        check(presets.count == 4, "presets shipped")
        for url in presets {
            let item = try DesignFile.read(url)
            check(
                item.valid && DesignFile(item.applying(to: Look())) == item, "import preset " + url.lastPathComponent)
        }
        var original = Look()
        original.plate = "SENSITIVE"
        original.name = "Private Test"
        original.kilometreGoal = 77500
        original.hideLocation = false
        original.price = 1.75
        original.camera = .rear
        original.environment = .aurora
        let previous: [Deck] = [.charge, .climate, .journeys, .software, .links]
        var prior = Look()
        prior.dashboard = previous
        prior.layoutVersion = nil
        prior.name = "Beispiel"
        let oldBytes = try JSONEncoder().encode(prior)
        let updated = try JSONDecoder().decode(Look.self, from: oldBytes).updatedLayout()
        check(
            updated.name == prior.name && updated.dashboard == Deck.allCases,
            "1.1 uses new default layout, keeps name")
        prior.dashboard = [.software, .charge]
        check(prior.updatedLayout().dashboard == prior.dashboard, "preserve custom list from 1.1")
        prior.layoutVersion = 2
        prior.dashboard = previous
        check(prior.updatedLayout().dashboard == previous, "respect hidden plan after update")
        original.shortcuts = [.defrost, .flash, .windows, .lock]
        original.dashboard = [.climate, .links]
        original.paint = "66FF99"
        original.seats = "C125AD"
        original.wheels = "B01D42"
        original.runningLights = false
        original.satin = true
        original.spoiler = false
        let exported = DesignFile(original)
        let encoded = try exported.encoded()
        let text = String(decoding: encoded, as: UTF8.self)
        check(
            ![
                "Private Test", "SENSITIVE", "77500", "1.75", "Location", "name", "plate", "price", "report", "vin",
                "credential",
            ].contains(where: { text.contains($0) }), "shared design is anonymous")
        let incoming = try DesignFile.decode(encoded)
        check(incoming == exported, "design roundtrip")
        let copied = incoming.applying(to: Look())
        check(
            copied.name.isEmpty && copied.plate == "VOLTLANE" && copied.hideLocation && copied.price == 0.32,
            "local settings preserved")
        check(DesignFile(copied) == exported, "all visual attributes preserved")
        let appearanceOnly = incoming.applying(to: Look(), controls: false)
        check(
            appearanceOnly.shortcuts == Look().shortcuts && appearanceOnly.dashboard == Deck.allCases
                && appearanceOnly.paint == "66FF99", "preserve shortcut order")
        var broken = incoming
        for wrong in [
            "ZZZZZZ", "🐈", "abcdefg", "FFDDE ", "@import", "00112233", "", String(repeating: "0", count: 800),
        ] {
            broken.paint = wrong
            denied("invalid RGB value") { _ = try broken.encoded() }
        }
        broken = incoming
        broken.shortcuts = [.lock, .lock, .sentry, .media]
        denied("duplicate shortcut") { _ = try DesignFile.decode(JSONEncoder().encode(broken)) }
        broken = incoming
        broken.overview = [.charge, .charge]
        denied("duplicate section") { _ = try broken.encoded() }
        broken = incoming
        broken.camera = .right
        denied("action is not a camera") { _ = try broken.encoded() }
        denied("wrong format") {
            _ = try DesignFile.decode(Data(text.replacingOccurrences(of: "design.v1", with: "design.v0").utf8))
        }
        denied("too long design") { _ = try DesignFile.decode(Data(repeating: 32, count: 8193) + encoded) }
        denied("no remote URL imports") { _ = try DesignFile.read(URL(string: "https://example.invalid/item.json")!) }
        let file = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent().appendingPathComponent(
            "test-" + UUID().uuidString + ".json")
        try encoded.write(to: file, options: .withoutOverwriting)
        defer { try? FileManager.default.removeItem(at: file) }
        let fromDisk = try DesignFile.read(file)
        check(fromDisk == exported, "actual file handoff")
    }
    static func visual() throws {
        for (w,h) in [(320,220),(402,304),(390,187),(265,140),(280,165),(420,240),(357,319),(393,347),(760,697),(981,528)] {
            let size=CGSize(width:w,height:h)
            for configuration in 0..<8 {
                let area=CabinProjection(size:size,enlarged:configuration&1 != 0,
                                         truck:configuration&2 != 0,rightHand:configuration&4 != 0)
                let buttons=(0...6).map(area.target)+[CGPoint(x:w-31,y:h-30)]
                let valid=buttons.indices.allSatisfy { i in
                    let a=buttons[i]
                    return a.x >= 22 && a.y >= 22 && a.x <= size.width-22 && a.y <= size.height-22 &&
                      buttons.dropFirst(i+1).allSatisfy { b in max(abs(a.x-b.x),abs(a.y-b.y)) >= 43.99 }
                }
                check(valid, "climate targets separated \(w)x\(h) \(configuration)")
                check((area.anchor(5).x > size.width/2) == area.rightHand,"steering side")
            }
        }
        var settings = Look()
        settings.assign(.charge, slot: 0)
        check(settings.shortcuts == [.charge, .climate, .lock, .trunk], "swap shortcuts")
        settings.assign(.flash, slot: 3)
        settings.assign(.flash, slot: 22)
        check(Set(settings.shortcuts).count == 4 && settings.shortcuts[3] == .flash, "unique shortcuts")
        settings.name = "   "
        check(Look().name.isEmpty, "no personal alias by default")
        let encoded = try JSONEncoder().encode(settings)
        let text = String(data: encoded, encoding: .utf8)!
        check(
            !text.lowercased().contains("token") && !text.contains("login") && !text.lowercased().contains("vin\""),
            "appearance file contains no credentials")
        let icons =
            Module.allCases.map(\.icon) + Quick.allCases.map { $0.icon() } + [
                "car.top.door.front.left.open", "headlight.high.beam.fill", "ev.plug.dc.ccs2", "viewfinder.circle",
                "carseat.right.and.heat.waves", "carseat.left.and.heat.waves", "windshield.front.and.heat.waves",
                "hand.draw", "lock.shield", "key.horizontal", "arrow.up.left.and.arrow.down.right",
                "car.window.right", "car.rear", "car.side", "shield.lefthalf.filled", "clock.arrow.circlepath",
                "flask", "chart.xyaxis.line", "key.fill", "lock.doc", "arrow.down.doc", "key", "person.crop.circle",
                "checkmark.shield", "globe", "power", "calendar.badge.checkmark", "square.stack.3d.up", "road.lanes",
                "eye.slash", "link.badge.plus", "heat.waves", "calendar.badge.exclamationmark",
                "calendar.badge.clock", "clock.badge.checkmark", "key.fill", "doc.badge.plus", "chart.xyaxis.line",
            ]
        for icon in icons {
            check(NSImage(systemSymbolName: icon, accessibilityDescription: nil) != nil, "symbol " + icon)
        }
    }
    static func authentication() async throws {
        let base = "https://auto.example.org/"
        for raw in [
            "auto.Example.org", "AUTO.Example.org/", "  " + base + "  ", base + PublicSite.path,
            base + PublicSite.callback,
        ] {
            check(SetupProgress.domain(raw) == "auto.example.org", "canonical setup address")
        }
        for raw in [
            "", "localhost", "//a.org", "http://auto.example.org", "https://u@auto.example.org", "https://a.org:8443",
            base + "login", base + "?code=no", base + "#fragment", base + PublicSite.callback + "?auth=x",
        ] {
            check(SetupProgress.domain(raw) == nil, "reject unexpected address")
        }
        let name = "setup-tests-" + UUID().uuidString
        let store = UserDefaults(suiteName: name)!
        defer { store.removePersistentDomain(forName: name) }
        func route(_ key: String?, _ us: Bool = false, _ chosen: Bool = false) -> Int {
            SetupProgress.stage(store, domain: base, client: "test-client", key: key, us: us, signedIn: chosen)
        }
        check(route(nil) == 0 && route("key") == 1, "typing a client ID is not a registration")
        store.set(SetupProgress.site(base, key: "key"), forKey: SetupProgress.siteKey)
        check(route("key") == 2 && route("new") == 1, "site verification bound to public key")
        store.set(
            SetupProgress.partner(base, client: "test-client", key: "key", us: false),
            forKey: SetupProgress.partnerKey)
        check(
            route("key") == 3 && route("key", true) == 2 && route(nil, false, true) == 3,
            "registration bound to region, allow signed-in phone")
        check(
            SetupProgress.clientID(" user@example.org ") == nil
                && SetupProgress.clientID(" test-client ") == "test-client", "Fleet client ID is not an e-mail")
        for path in ["/vehicles", "/vehicles/1", "/vehicles/1/drives", "/vehicles/1/software-update-history"] {
            check(
                ReportReader.profileLanding(URL(string: ReportReader.base + path)),
                "recognize vehicle section after report login")
        }
        for url in [
            ReportReader.base + "/login", ReportReader.base + "/vehicles/2", ReportReader.base + "/vehicles/1/other",
            "https://other.invalid/vehicles/1", "http://www.notateslaapp.com/vehicles/1",
        ] {
            check(!ReportReader.profileLanding(URL(string: url)), "ignore unrelated navigations in login")
        }
        let login = URL(string: ReportReader.base + "/login")!
        let home = URL(string: ReportReader.base + "/")!
        for destination in ["/", "/dashboard", "/vehicles", "/vehicles/7/drives", "/vehicles/2", "/my-account"] {
            var gate = ReportLoginGate()
            gate.page(login, slot: 7, finished: true)
            check(!gate.pending, "unauthenticated form cannot link a report")
            gate.submitted(login)
            gate.page(URL(string: ReportReader.base + "/two-factor-challenge"), slot: 7, finished: true)
            check(!gate.pending, "keep second-factor challenge")
            let url = URL(string: ReportReader.base + destination)!
            gate.page(url, slot: 7, finished: false)
            check(gate.pending && !gate.quiet, "route leads to a check, never to automatic trust")
            gate.consume()
            gate.page(url, slot: 7, finished: true)
            check(!gate.pending, "no double check from location plus navigation")
            gate.page(login, slot: 7, finished: true)
            gate.page(url, slot: 7, finished: true)
            check(gate.pending, "login can retry")
        }
        var gate = ReportLoginGate()
        gate.page(home, slot: 1, finished: true)
        check(!gate.pending, "unrelated news page before login")
        gate.page(login, slot: 1, finished: true)
        gate.page(URL(string: "https://other.invalid/account"), slot: 1, finished: true)
        check(!gate.pending, "ignore offsite redirects")
        let t = Date(timeIntervalSinceReferenceDate: 700_000_000)
        gate.sessionChanged(login, now: t)
        check(gate.pending && gate.quiet, "in-place login without a redirect")
        check(abs(gate.verificationDelay(now: t) - 1.3) < 0.001, "debounce the first change")
        gate.consume(now: t.addingTimeInterval(2))
        gate.sessionChanged(login, now: t.addingTimeInterval(3))
        check(
            gate.pending && gate.quiet && gate.verificationDelay(now: t.addingTimeInterval(3)) == 5,
            "keep the sign-in signal while throttling anonymous checks")
        gate.sessionChanged(login, now: t.addingTimeInterval(7.5))
        check(
            gate.verificationDelay(now: t.addingTimeInterval(7.5)) == 0.5,
            "further signals must not postpone the check")
        check(gate.verificationDelay(now: t.addingTimeInterval(20)) == 0, "resume an overdue login check")
        var bounded = gate
        bounded.consume(now: t.addingTimeInterval(8))
        bounded.sessionChanged(login, now: t.addingTimeInterval(9))
        check(bounded.pending && bounded.quiet, "third verification is still allowed")
        bounded.consume(now: t.addingTimeInterval(14))
        bounded.sessionChanged(login, now: t.addingTimeInterval(15))
        check(!bounded.pending, "stop after three speculative checks")
        bounded.page(home, slot: 1, finished: true)
        check(bounded.pending && !bounded.quiet, "dashboard remains eligible after speculative checks")
        gate.page(URL(string: ReportReader.base + "/vehicles/1/drives?welcome=1"), slot: 1, finished: true)
        check(gate.pending && !gate.quiet, "successful page takes precedence over a quiet check")
        let approved: Fields = ["response": ["domain": "auto.example.org", "account_id": "test"]]
        check(FleetEnrollment.registrationConfirmed(approved, host: "auto.example.org"), "registration reply")
        let failures: [Fields] = [
            ["response": false], ["response": NSNull()], ["response": ["result": false]],
            ["response": ["domain": "other.test"]], ["response": true, "error": "denied"],
        ]
        for failed in failures {
            check(
                !FleetEnrollment.registrationConfirmed(failed, host: "auto.example.org"), "negative enrollment reply")
        }
        let state = try Transport.random()
        let second = try Transport.random()
        check(state.count == 43 && second.count == 43 && state != second, "secure states")
        check(
            Transport.challenge("dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk")
                == "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM", "RFC 7636 PKCE test vector")
        let reply = URL(string: Transport.scheme + "://tesla?code=test&state=" + state)!
        check(SignIn.checkDestination(reply, host: "tesla"), "Tesla destination")
        let direct = URL(string: PersonalSetup.nativeReturn + "?code=test&state=" + state)!
        check(SignIn.checkDestination(direct, host: "tesla", native: true), "native Tesla callback")
        check(SignIn.matchesReturn(direct, state: state), "active browser return")
        check(!SignIn.matchesReturn(direct, state: nil), "no pending browser sign-in")
        check(!SignIn.matchesReturn(direct, state: ""), "no blank state")
        check(!SignIn.matchesReturn(direct, state: second), "another browser flow")
        check(!SignIn.matchesReturn(reply, state: state), "not a direct browser return")
        for extra in ["&state=x", "&state=" + state, "&code=x", "&error=x", "#disallowed"] {
            check(!SignIn.matchesReturn(URL(string: direct.absoluteString + extra)!, state: state), "ambiguous return")
        }
        let rejected = URL(string: PersonalSetup.nativeReturn + "?error=access_denied&state=" + state)!
        check(SignIn.matchesReturn(rejected, state: state), "user denial belongs to this flow")
        denied("provider denial cannot issue code") { _ = try Transport.callback(rejected, state: state) }
        let missing = URL(string: PersonalSetup.nativeReturn + "?state=" + state)!
        let browser = SignIn()
        browser.receive(direct)
        let valid = try await browser.simulatedReturn(state: state, events: [reply, missing, direct, rejected])
        check(valid == direct, "only the first matching valid URL completes a flow")
        let current = URL(string: PersonalSetup.nativeReturn + "?code=second&state=" + second)!
        let nextReturn = try await browser.simulatedReturn(state: second, events: [direct, current, direct])
        check(nextReturn == current, "stale URL cannot end a newer sign-in")
        do {
            _ = try await browser.simulatedReturn(state: state, lifetime: .milliseconds(20), events: [reply, current])
            check(false, "deadline enforced")
        } catch let problem as SnowError {
            check(problem.message == L("Die Anmeldung ist nach 10 Minuten abgelaufen. Bitte starte sie erneut."), "timeout text")
        }
        browser.receive(direct)
        let cancelled = Task { try await browser.simulatedReturn(state: state, events: []) }
        try await Task.sleep(for: .milliseconds(20))
        browser.cancel()
        browser.receive(direct)
        do {
            _ = try await cancelled.value
            check(false, "cancel before callback")
        } catch let problem as SnowError {
            check(problem.message == L("Das Anmeldefenster wurde geschlossen."), "cancel is distinct from timeout")
        }
        for step in [SignIn.Step.device, .opening, .browser, .webSession, .exchange, .vehicles] {
            check(SetupInbox.Phase(rawValue: step.rawValue) != nil, "preparation progress")
            check(SetupInbox.Phase(rawValue: step.rawValue + "Retry") != nil, "preparation failure stage")
        }
        check(!SignIn.checkDestination(direct, host: "tesla"), "no cross-flow return")
        for bad in ["tesla","tesla/","tesla/voltlane/","evil/voltlane","user@tesla/voltlane",
                    "tesla:443/voltlane","tesla/volt%6cane","tesla/voltlane#fragment"] {
            let other = URL(string: Transport.scheme + "://" + bad)!
            check(!SignIn.checkDestination(other, host: "tesla", native: true), "strict native return")
        }
        check(
            !SignIn.checkDestination(URL(string: "https://tesla?code=test&state=" + state)!, host: "tesla"),
            "wrong scheme")
        check(try Transport.callback(reply, state: state) == "test", "OAuth code")
        denied("wrong state") { _ = try Transport.callback(reply, state: second) }
        denied("duplicate state") {
            _ = try Transport.callback(URL(string: reply.absoluteString + "&state=" + state)!, state: state)
        }
        denied("duplicate code") {
            _ = try Transport.callback(URL(string: reply.absoluteString + "&code=two")!, state: state)
        }
        denied("OAuth error") {
            _ = try Transport.callback(URL(string: reply.absoluteString + "&error=denied")!, state: state)
        }
        check(
            try SignIn.partnerRedirect("APP.Example.org") == "https://app.example.org/snowflake/return.html",
            "partner return")
        for host in [
            "localhost", "evil.test/routes", "id@host.net", "https://example.net", "a.example.net:890", "127.0.0.1",
            "host..net",
        ] { denied("invalid hostname") { _ = try SignIn.partnerRedirect(host) } }
        check(
            Transport.form(["redirect": "test://a/?x=b+c", "p": "%&# "])
                == "p=%25%26%23%20&redirect=test%3A%2F%2Fa%2F%3Fx%3Db%2Bc", "form escaping")
        let first = SessionToken(
            provider: .tesla, access: "old", refresh: "one", expires: .distantPast, clientID: "example")
        let rotated = try Transport.applyTokens(
            ["access_token": "new", "refresh_token": "two", "expires_in": 900], previous: first)
        check(rotated.refresh == "two" && rotated.access == "new" && rotated.expires > Date(), "rotating refresh")
        let next = try Transport.applyTokens(["access_token": "new", "expires_in": 900], previous: first)
        check(next.refresh == "one", "existing refresh token retained")
        denied("invalid expiry") {
            _ = try Transport.applyTokens(["access_token": "new", "expires_in": -2], previous: first)
        }
        check(ReportReader.allowed(URL(string: "https://www.notateslaapp.com/login")), "report TLS origin")
        for uri in [
            "https://www.notateslaapp.com.evil.example/login", "https://notateslaapp.com@other.example/",
            "http://www.notateslaapp.com/", "javascript:void(0)",
        ] {
            check(!ReportReader.allowed(URL(string: uri)), "invalid report origin")
        }
    }
}

extension Check {
    static func weeklyMileage() throws {
        let v = Telemetry.sample()
        let current = MileageWeeks(v,now:Date())
        check((5...6).contains(current.weeks.count),"31 demo days make 5 or 6 weeks")
        check(current.weeks.last?.isCurrent == true && current.latest == current.weeks.last?.id,"open current week")
        check(current.adjacent(nil,by:1) == nil,"no future page")
        check(current.adjacent(current.weeks.first?.id,by:-1) == nil,"no invented older weeks")
        check(current.adjacent(nil,by:-1) == current.weeks.dropLast().last?.id,"one swipe advances one week")
        check(current.weeks.allSatisfy{ $0.days.count == 7 },"every page has seven days")
        check(current.weeks.flatMap(\.days).compactMap(\.km).count == 31, "real zeros retained without counting blanks")
        check(Set(current.weeks.flatMap(\.days).map(\.id)).count == current.weeks.count * 7, "seven local dates per page")
        var blank = Telemetry(source:.tesla)
        let now = calendarDate("2025-01-01")!
        let empty = MileageWeeks(blank,now:now)
        check(empty.weeks.count == 1 && empty.latest == "2024-12-30" && empty.weeks[0].number == 1, "ISO year boundary")
        check(empty.weeks[0].total == nil && empty.weeks[0].mean == nil && empty.weeks[0].maximum == nil,"empty is not zero")
        check(empty.weeks[0].elapsed == 3 && empty.weeks[0].selected(nil)?.id == "2025-01-01", "future slots not counted")
        var report = v.report!
        report.date = "2025-01-01"
        report.daily = [.init(date:"2024-12-30",km:0),.init(date:"2025-01-01",km:15.5),
                        .init(date:"2024-12-30",km:888),.init(date:"2025-01-02",km:777),
                        .init(date:"2024-02-29",km:55),.init(date:"2024-02-30",km:555),
                        .init(date:"2024-03-31",km:10),.init(date:"2024-10-27",km:5)]
        blank.localReport=report
        let actual = MileageWeeks(blank,now:now)
        check(actual.weeks.map(\.id) == ["2024-02-26","2024-03-25","2024-10-21","2024-12-30"],"only reported weeks and current week")
        let page=actual.weeks.last!
        check(page.days.map(\.km) == [0,nil,15.5,nil,nil,nil,nil], "mixed zero, missing, duplicate and future rows")
        check(page.total == 15.5 && page.mean == 7.75 && page.maximum == 15.5,"weekly summary only uses recorded days")
        check(page.selected("2024-12-31")?.km == nil && page.selected("2024-12-30")?.km == 0,"day selection")
        check(page.selected("2025-01-04")?.id == "2025-01-01","future excluded")
        check(actual.index("2032-12-29") == actual.weeks.count-1,"lost page resets to current")
        for (i,sunday) in [(0,"2024-03-03"),(1,"2024-03-31"),(2,"2024-10-27")] {
            let ids=actual.weeks[i].days.map(\.id)
            check(ids.last == sunday && Set(ids).count == 7,"leap day and seasonal offset \(i)")
        }
        for locale in ["de_DE","en_US","fr_FR","es_ES","it_IT","nl_NL","pt_PT"] {
            let label=page.rangeLabel(Locale(identifier:locale))
            check(label.contains("2024") && label.contains("2025"),"range across years \(locale)")
        }
        report.daily = (0..<375).map { offset in
            let day = MileageWeeks.calendar.date(byAdding:.day,value: -offset,to:now)!
            return DailyDistance(date:dayID(day),km:Double(offset%61))
        }
        let fields = try JSONSerialization.jsonObject(with:JSONEncoder().encode(report))
        let large = DriveReport.parse(fields,today:"2025-01-01")
        check(large?.daily.count == 366,"bounded latest report")
        blank.localReport=large
        for span in [7,14,30] {
            let rolling = MileageWeeks(blank,now:now,days:span)
            let all = rolling.weeks.flatMap(\.days)
            let labels = all.map(\.id)
            let measured = all.compactMap(\.km)
            check(rolling.rollingDays == span && rolling.weeks.count == (366+span-1)/span,"complete periods \(span)")
            check(Set(labels).count == labels.count && measured.count == 366 &&
                  measured.reduce(0,+) == large?.daily.reduce(0,{$0+$1.km}),"no duplicated data \(span)")
            check(labels.last == "2025-01-01" && rolling.weeks.last?.elapsed == span,"range ends today \(span)")
            check(rolling.adjacent(nil,by:1) == nil && rolling.adjacent(rolling.weeks.first?.id,by:-1) == nil,"range bounds \(span)")
            check(rolling.weeks.allSatisfy{$0.days.count == span && $0.total != nil},"fixed width \(span)")
            check(zip(all,all.dropFirst()).allSatisfy{ MileageWeeks.calendar.date(byAdding:.day,value:1,to:$0.date) == $1.date },
                  "civil dates contiguous through leap day, DST, new year \(span)")
            let none = MileageWeeks(Telemetry(source:.tesla),now:now,days:span)
            check(none.weeks.count == 1 && none.weeks.first?.total == nil,"empty history for \(span) stays blank")
            check(rolling.adjacent(rolling.latest,by:-1) == rolling.weeks.dropLast().last?.id,"one range per navigation action \(span)")
        }
        let long = MileageWeeks(blank,now:now)
        check(long.weeks.count == 53 && long.weeks.compactMap(\.total).reduce(0,+) == large?.daily.reduce(0,{$0+$1.km}),
              "a year of signed-in entries represented once")
    }
}

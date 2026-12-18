import Foundation
import SwiftUI

extension Check {
    @MainActor static func profiles() throws {
        for (locale, target) in [
            ("fr-CA", "fr"), ("de_AT", "de"), ("pt-BR", "pt"), ("NL-NL", "nl"), ("it-CH", "it"),
            ("es-MX", "es"), ("en-GB", "en"), ("sv-SE", "en"), ("ja", "en"), ("", "en"),
        ] { check(AppLanguage.match(locale).rawValue == target, "locale: " + locale) }

        let symbols: [(String, String)] = [
            ("3", "Model 3"), ("Y", "Model Y"), ("S", "Model S"), ("X", "Model X"), ("C", "Cybertruck"),
        ]
        let ids = symbols.map { "5YJ" + $0.0 + "E1EA0RF000001" }
        let rows: [Fields] = ids.map { ["vin": $0, "state": "online"] }
        let choices = try Fleet.choices(rows + [rows[0], ["vin": "5YJDE1EA0RF000001"], ["state": "online"]])
        check(choices.map(\.name) == symbols.map(\.1), "model names, duplicates and invalid fleet rows")
        for (index, id) in ids.enumerated() {
            check(Fleet.validVIN(id) && Fleet.model(id) == symbols[index].1, "model class")
            check(
                Fleet.supportsKey(id) && FleetEnrollment.pairingURL(domain: "tesla.example.org", vin: id) != nil,
                "pairing class")
        }
        for id in ["5YJSE1EA0LF000001", "5YJXE1EA0KF000001"] {
            check(Fleet.validVIN(id) && !Fleet.supportsKey(id), "older models are read-only")
            check(FleetEnrollment.pairingURL(domain: "app.example.org", vin: id) == nil, "no pairing legacy")
        }
        for id in ["", "/", "5YJDE1EA0RF000001", "5YJYE1EA0RF0000🍀", "5YJYE1EA0RF00000I"] {
            check(!Fleet.validVIN(id) && !Fleet.supportsKey(id), "reject malformed vehicle")
        }
        let profile = ReportProfile(name: "  CAFE\u{301}  Azul ", number: 3)!
        check(
            profile.name == "CAFÉ Azul" && profile.matches("Café azul") && !profile.matches("Cafe Azul"),
            "unicode vehicle names")
        check(
            ReportProfile(name: " \u{200B} \n ", number: 1) == nil
                && ReportProfile(name: String(repeating: "A", count: 81), number: 1) == nil, "empty and oversize")
        check(
            ReportProfile(name: "Ok", number: 0) == nil && ReportProfile(name: "Ok", number: 10_000) == nil,
            "profile boundaries")
        let page = URL(string: ReportReader.base + "/vehicles/3/drives")!
        check(
            ReportReader.profileLanding(page, slot: 3) && !ReportReader.profileLanding(page, slot: 2),
            "scope login page")
        var session = SessionToken(
            provider: .tesla, access: "demo", refresh: "", expires: Date(), clientID: "example",
            region: Transport.europe, vin: ids[1], selectionName: "Café Azul", identity: "alpha")
        let g = Garage(fixture: ())
        let sample = g.vehicle.report!
        g.look = Look()
        check(Look.plateText("SãO-mu\u{0308} 27") == "SÃO-MÜ 27", "composed European plate text")
        check(Look.plateText("WWWWWWWWWWW") == "WWWWWWWWWW", "limit ten")
        check(Look.plateText("<lu.na!>😎") == "LUNA" && Look.plateText("") == "", "valid or blank")
        check(g.vehicleTitle == "Model 3" && g.alias.isEmpty && g.look.plate == "VOLTLANE", "fresh demo")
        var legacy = Look()
        legacy.plate = "COMET"
        legacy.vehiclePlates = nil
        let legacyData = try JSONEncoder().encode(legacy)
        var upgraded = try JSONDecoder().decode(Look.self, from: legacyData)
        upgraded.migratePlate(activeProfile: "first")
        upgraded.migratePlate(activeProfile: "second")
        check(
            upgraded.vehiclePlates == ["first": "COMET"] && upgraded.plate == "COMET", "migrate only the current car")
        g.camera(.plate)
        g.pin("manual")
        check(g.shot == .rear, "manual orbit leaves plate detail")
        g.camera(.plate)
        g.pin("reset-view")
        check(g.shot == .studio, "double tap resets camera label")
        let savedLook = g.look.camera
        g.look.camera = .side
        g.go(.overview)
        g.camera(.right)
        let turn = g.serial
        g.pin("idle-view:\(turn-1)")
        check(g.shot == .right && g.serial == turn, "old idle event discarded")
        g.pin("idle-view:\(turn)")
        check(g.shot == .side && g.returningHome, "home uses the preferred view")
        g.go(.energy)
        g.camera(.left)
        g.pin("idle-view:\(g.serial)")
        check(g.shot == .port && !g.replay, "idle returns to charge view without replay")
        g.go(.control)
        g.camera(.right)
        g.pin("idle-view:\(g.serial)")
        check(g.shot == .top, "idle restores control overview")
        g.camera(.studio)
        g.tour = true
        g.pin("idle-view:\(g.serial)")
        check(g.tour && g.shot == .studio && !g.returningHome, "idle never ends a tour")
        g.look.camera = savedLook
        g.go(.overview)
        g.alias = "Mango"
        g.plateTitle = "Demo"
        check(g.plateTitle == "DEMO", "demo plate")
        g.nataEnabled = true
        g.privateReport = StoredReport(data: sample, checked: Date(), profile: profile)
        g.vehicle = Telemetry(source: .tesla)
        func select(_ id: String) {
            session.select(id)
            g.credentials[Provider.tesla.rawValue] = session
            g.setSelectionInfo()
            g.addDirectReport()
        }
        select(ids[1])
        check(
            g.vehicleTitle == "Café Azul" && g.alias.isEmpty && g.vehicleDetail.contains("Model Y"),
            "fleet name preferred")
        check(g.vehicle.localReport == nil && g.canLinkReport, "no implicit merge")
        check(g.plateTitle == Look.standardPlate, "demo text is private")
        g.plateTitle = "ÉCLAIR"
        g.alias = "Aurora"
        check(g.plateTitle == "ÉCLAIR", "named first plate")
        let visual = g.look.visualPreset
        check(
            visual.plate == Look.standardPlate && visual.vehiclePlates?.isEmpty == true && visual.nicknames == nil
                && visual.name.isEmpty, "visual slots exclude all car identities")
        let target = g.reportTarget
        g.privateReport?.link = target
        g.addDirectReport()
        check(g.vehicleTitle == "Aurora" && g.vehicle.localReport == sample, "explicit link")
        select(ids[0])
        check(g.vehicleTitle == "Café Azul" && g.vehicle.localReport == nil, "no crossover even if names match")
        check(g.plateTitle == Look.standardPlate, "different car different plate")
        g.plateTitle = ""
        g.alias = "Luna"
        check(g.plateTitle.isEmpty, "blank plate stays blank")
        select(ids[1])
        check(g.vehicleTitle == "Aurora" && g.vehicle.localReport == sample, "return to first car")
        check(g.plateTitle == "ÉCLAIR" && g.look.plate == "DEMO", "recover correct plate")
        session.identity = "beta"
        select(ids[1])
        check(g.vehicle.localReport == nil, "no cross-owner merge")
        session.identity = "alpha"
        session.selectionName = "El Sol"
        select(ids[1])
        check(g.vehicle.localReport == nil && !g.canLinkReport, "new name needs verification")
        session.selectionName = "Café Azul"
        g.vehicle.snapshotOnly = false
        g.vehicle[.odometer] = Reading(
            state: String(sample.odometer + 4000), attributes: ["unit_of_measurement": "km"])
        select(ids[1])
        check(g.vehicle.localReport == nil && !g.canLinkReport, "no odometer mismatch")
        let bytes = try DesignFile(g.look).encoded()
        let raw = String(decoding: bytes, as: UTF8.self)
        check(
            !raw.contains("ÉCLAIR") && !raw.contains("Aurora") && !raw.contains("Luna") && !raw.contains(ids[1]),
            "no aliases or VIN in designs")
        let previous = raw.replacingOccurrences(of: "voltlane.design.v1", with: "snowflake.design.v1")
        let old = try DesignFile.decode(Data(previous.utf8))
        check(old.valid && old.paint == g.look.paint, "legacy design import")
    }
}

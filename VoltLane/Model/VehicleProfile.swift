import CryptoKit
import Foundation

/// A report is read only after both pages have confirmed this exact profile.
/// Neither the report site nor the local nickname can select a Tesla for commands.
struct ReportProfile: Equatable, Codable {
    let name: String
    let number: Int

    static func clean(_ name: String) -> String {
        name.replacingOccurrences(of: "\u{200B}", with: "").split(whereSeparator: \.isWhitespace)
            .joined(separator: " ").precomposedStringWithCanonicalMapping
    }

    init?(name: String, number: Int) {
        let value = Self.clean(name)
        guard (1...9999).contains(number), !value.isEmpty, value.utf16.count <= 80,
            value.rangeOfCharacter(from: .controlCharacters) == nil
        else { return nil }
        self.name = value
        self.number = number
    }

    var valid: Bool { Self(name: name, number: number) == self }
    var path: String { "/vehicles/" + String(number) }

    func matches(_ fleetName: String) -> Bool {
        valid && Self.clean(fleetName).lowercased() == name.lowercased()
    }
}

@MainActor extension Garage {
    private func digest(_ text: String) -> String {
        Data(SHA256.hash(data: Data(text.utf8))).base64EncodedString()
    }

    var carLabel: String {
        if isDemo { return shownBody.series.family }
        if reportMode { return privateReport?.profile?.name ?? "Tesla" }
        for item in [vehicle.carName, fleetToken?.selectionName ?? ""] {
            let name = ReportProfile.clean(item)
            if !name.isEmpty && !Fleet.validVIN(name.uppercased()) { return name }
        }
        return Fleet.model(fleetToken?.vin ?? vehicle.carID)
    }

    var aliasID: String? {
        if isFleet, let token = fleetToken, Fleet.validVIN(token.vin) {
            return digest("tesla/" + token.vin)
        }
        if reportMode, let profile = privateReport?.profile, profile.valid {
            return digest("report" + profile.path + "/" + profile.name)
        }
        return nil
    }

    var alias: String {
        get {
            if let aliasID { return look.nicknames?[aliasID] ?? "" }
            return isDemo ? look.name : ""
        }
        set {
            let value = String(newValue.prefix(24))
            if let aliasID {
                var entries = look.nicknames ?? [:]
                entries[aliasID] = value.isEmpty ? nil : value
                look.nicknames = entries
            } else if isDemo {
                look.name = value
            }
        }
    }

    func restorePlateIfNeeded() {
        guard look.vehiclePlates == nil || look.vehicleBody == nil else { return }
        var migrated = look
        if migrated.vehicleBody == nil {
            migrated.vehicleBody = [:]
            if inferredBody?.series == .classic3, let id = aliasID {
                // Older releases stored a Model 3 accessory globally.
                migrated.setShell(.init(lip:look.spoiler,blackTrim:look.trim),for:id)
            }
        }
        migrated.migratePlate(activeProfile: aliasID)
        look = migrated
    }

    var plateTitle: String {
        get {
            if let aliasID { return look.vehiclePlates?[aliasID] ?? Look.standardPlate }
            return isDemo ? look.plate : Look.standardPlate
        }
        set {
            let text = Look.plateText(newValue)
            guard text != plateTitle else { return }
            if let aliasID {
                var entries = look.vehiclePlates ?? [:]
                entries[aliasID] = text == Look.standardPlate ? nil : text
                look.vehiclePlates = entries
            } else if isDemo {
                look.plate = text
            }
        }
    }

    var vehicleTitle: String {
        let value = alias.trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? carLabel : String(value.prefix(24))
    }
    var vehicleDetail: String {
        if isDemo {
            let model = shownBody
            let detail = vehicleTitle == model.series.family
                ? (model.edition == .base ? "" : model.edition.name)
                : model.series.family
            return detail.isEmpty ? L("Demomodus") : detail + " · " + L("Demomodus")
        }
        if reportMode { return "Not a Tesla App" }
        let model = Fleet.model(fleetToken?.vin ?? vehicle.carID)
        let badge = inferredBody?.edition ?? .base
        return [model == vehicleTitle ? "" : model, badge == .base ? "" : badge.name]
            .filter { !$0.isEmpty }.joined(separator:" · ")
    }

    var reportTarget: String? {
        guard isFleet, let token = fleetToken, let session = token.identity, !session.isEmpty,
            Fleet.validVIN(token.vin), vehicle.carID == token.vin, vehicle.owner == session,
            let report = privateReport, report.profile?.matches(vehicle.carName) == true
        else { return nil }
        if let km = vehicle.km(.odometer), !vehicle.snapshotOnly, abs(km - report.data.odometer) > 3000 {
            return nil
        }
        return digest(session + "/" + token.vin)
    }
    var canLinkReport: Bool {
        guard let target = reportTarget, let item = privateReport else { return false }
        return item.link != target && !readBusy && !networkBusy
    }
    func linkReport(_ shouldLink: Bool) {
        guard !readBusy, !networkBusy, var item = privateReport else { return }
        if shouldLink {
            guard let target = reportTarget else { return }
            item.link = target
        } else {
            item.link = nil
        }
        do {
            try Vault.put(item, account: "last.Report")
            privateReport = item
            addDirectReport()
        } catch {
            announce(L("Die Verknüpfung konnte nicht gespeichert werden."))
        }
    }
}

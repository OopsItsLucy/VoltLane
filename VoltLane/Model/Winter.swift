import Foundation

enum WinterMode: String, Codable, Equatable, CaseIterable {
    case vehicle, preview, off
    var title: String {
        switch self {
        case .vehicle: return L("Automatisch")
        case .preview: return L("Vorschau")
        case .off: return L("Aus")
        }
    }
}

/// Optional evidence from a normal vehicle_state response. This is purely
/// visual. It cannot grant local authority, change a plan or start a poll.
struct WinterReading: Equatable {
    let active: Bool
    let measured: Date

    init?(_ fields: Fields, at now: Date = Date()) {
        guard let value = fields["santa_mode"] as? NSNumber, value.doubleValue == 0 || value.doubleValue == 1,
              let time = number(fields["timestamp"]), time.isFinite, time > 0 else { return nil }
        let stamp = Date(timeIntervalSince1970: time > 1e11 ? time / 1e3 : time)
        guard (-20...600).contains(now.timeIntervalSince(stamp)) else { return nil }
        active = value.boolValue
        measured = stamp
    }

    func current(at now: Date) -> Bool? {
        (-20...600).contains(now.timeIntervalSince(measured)) ? active : nil
    }
}

@MainActor extension Garage {
    var winterPreference: WinterMode {
        get { studioShell.winter ?? .vehicle }
        set {
            var next = studioShell
            next.winter = newValue == .vehicle ? nil : newValue
            studioShell = next
            if newValue == .preview { camera(.studio) }
        }
    }

    func rememberWinter(_ source: Telemetry) {
        guard let value = source.winterReading, isFleet, let token = fleetToken,
              let id = aliasID, token.vin == source.carID, source.owner == token.identity else { return }
        if winterReceipt?.vehicle != id || (winterReceipt?.reading.measured ?? .distantPast) <= value.measured {
            winterReceipt = (id, value)
        }
    }

    var observedWinter: Bool? {
        guard isFleet, let id = aliasID, winterReceipt?.vehicle == id else { return nil }
        return winterReceipt?.reading.current(at: lastClock)
    }

    var showWinter: Bool {
        guard !welcome, !studioWorkbench, (page == .overview || (page == .personalize && studioTab == 0)),
              ![.plate, .rim, .port, .tires, .climate].contains(shot) else { return false }
        switch winterPreference {
        case .vehicle: return observedWinter == true
        case .preview: return true
        case .off: return false
        }
    }
}

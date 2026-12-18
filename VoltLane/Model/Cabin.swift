import Foundation

enum ClimateChoice: String, CaseIterable {
    case keeper, overheat
    var key: Entity { self == .keeper ? .keeper : .overheat }
    var title: String { self == .keeper ? L("Klima im Stand") : L("Überhitzungsschutz") }
    var modes: [String] { self == .keeper ? ["off", "on", "dog", "camp"] : ["off", "on", "fan"] }
    init?(key: Entity) {
        switch key {
        case .keeper: self = .keeper
        case .overheat: self = .overheat
        default: return nil
        }
    }
    func label(_ mode: String) -> String? {
        switch mode {
        case "off": return L("Aus")
        case "on": return self == .keeper ? L("Halten") : L("An")
        case "dog": return L("Hund")
        case "camp": return L("Camp")
        case "fan": return L("Nur Lüfter")
        default: return nil
        }
    }
    func normalize(_ value: String) -> String? {
        let token = value.lowercased().filter { $0.isLetter }
        let aliases = [
            "dogmode": "dog", "campmode": "camp", "party": "camp", "fanonly": "fan", "noac": "fan", "keep": "on",
        ]
        let mode = aliases[token] ?? token
        return modes.contains(mode) ? mode : nil
    }
}
enum Wheel: String, CaseIterable, Identifiable {
    case fl, fr, rl, rr
    var id: String { rawValue }
    var key: Entity {
        switch self {
        case .fl: return .pressureFL
        case .fr: return .pressureFR
        case .rl: return .pressureRL
        case .rr: return .pressureRR
        }
    }
    var name: String {
        switch self {
        case .fl: return L("Vorne links")
        case .fr: return L("Vorne rechts")
        case .rl: return L("Hinten links")
        case .rr: return L("Hinten rechts")
        }
    }
}
extension Telemetry {
    var hasPressure: Bool { Wheel.allCases.contains { self[$0.key]?.valid == true } }
    var pressureWarning: Bool { Wheel.allCases.contains { self[$0.key]?.attributes["warning"] as? Bool == true } }
    var pressureTime: Date? {
        let values = Wheel.allCases.compactMap { self[$0.key] }.map { $0.updated }
        guard let minimum = values.min(), minimum != .distantPast else { return nil }
        return minimum
    }
}

extension Entity {
    static let seatControls: [Entity] = [.leftSeat, .rightSeat, .rearLeft, .rearCenter, .rearRight]
    var seatName: String? {
        switch self {
        case .leftSeat: return L("Sitz links")
        case .rightSeat: return L("Sitz rechts")
        case .rearLeft: return L("Hinten links")
        case .rearCenter: return L("Hinten Mitte")
        case .rearRight: return L("Hinten rechts")
        default: return nil
        }
    }
}

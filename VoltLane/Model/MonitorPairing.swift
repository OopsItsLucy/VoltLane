import Foundation

enum NearbyKeyStatus {
    case fleet, local, verified
}

enum NearbyRole: String, Identifiable {
    case monitor, driver
    var id: String { rawValue }
    var title: String { self == .driver ? L("Bluetooth-Steuerung") : L("Bluetooth-Leseschlüssel") }
}

enum NearbyProblem: String {
    case empty, oversize, noTime, expired

    var title: String {
        switch self {
        case .empty: return L("Tesla liefert gerade keine nutzbaren Messwerte.")
        case .oversize: return L("Die Bluetooth-Antwort ist zu groß. Andere Messwerte bleiben verfügbar.")
        case .noTime: return L("Tesla hat keine gültige Messzeit geliefert.")
        case .expired: return L("Messzeit oder Daten sind ungültig. Prüfe die automatische Uhrzeit des iPhones.")
        }
    }
}

enum MonitorPairing: Equatable {
    case idle, locating, sending, confirming, complete
    case stopped, full, declined, timedOut, storage, notParked, phone, wrongVehicle, noSignal

    var inProgress: Bool { self == .locating || self == .sending || self == .confirming }
    func description(for role: NearbyRole) -> String? {
        if role == .driver {
            switch self {
            case .sending: return L("Der öffentliche Fahrerschlüssel wird angeboten …")
            case .confirming: return L("Lege die Schlüsselkarte auf den Kartenleser. Bestätige nur deine eigene Anfrage für Fahrerrechte. Lehne Besitzerrechte ab.")
            case .complete: return L("Fahrerschlüssel bestätigt. VoltLane liest und steuert bevorzugt über Bluetooth.")
            case .storage: return L("Der Fahrerschlüssel konnte auf diesem iPhone nicht gesichert werden.")
            default: break
            }
        }
        return message
    }
    var message: String? {
        switch self {
        case .idle: return nil
        case .locating: return L("Lass VoltLane geöffnet. Das iPhone prüft die Verbindung zum ausgewählten Tesla.")
        case .sending: return L("Der öffentliche Leseschlüssel wird angeboten …")
        case .confirming: return L("Lege deine Schlüsselkarte auf den Kartenleser. Prüfe die Anfrage im Tesla und bestätige nur den Lesezugriff.")
        case .complete: return L("Leseschlüssel bestätigt. Aktuelle Messwerte kommen per Bluetooth an.")
        case .stopped: return L("Kopplung unterbrochen. VoltLane sendet keine neue Anfrage von selbst.")
        case .full: return L("Der Schlüsselspeicher im Tesla ist voll. Prüfe die Schlüssel im Fahrzeug.")
        case .declined: return L("Tesla hat die Anfrage abgelehnt. Prüfe die Meldung im Fahrzeug.")
        case .timedOut: return L("Noch keine Messwerte. Prüfe zuerst die Verbindung, bevor du die Anfrage wiederholst.")
        case .storage: return L("Der Leseschlüssel konnte auf diesem iPhone nicht gesichert werden.")
        case .notParked: return L("Für die Kopplung muss der Tesla wach sein und in P stehen.")
        case .phone: return L("Gerätebestätigung fehlt. Es wurde nichts gesendet.")
        case .wrongVehicle: return L("Fahrzeug nicht bestätigt. Prüfe die Fahrzeugauswahl und die Tesla-Anmeldung.")
        case .noSignal: return L("Keine Verbindung. Bleib beim wachen Tesla und prüfe Bluetooth.")
        }
    }
}

/// One explicit gesture, one foreground session, one proof, one offer.
/// Never put this intent into UserDefaults or resume it on the next launch.
struct MonitorIntent {
    let role: NearbyRole
    let session: UUID
    let owner: String
    let vin: String
    let fingerprint: String
    let issued: Date
    let expires: Date

    init?(session: UUID, token: SessionToken, now: Date, role: NearbyRole = .monitor) {
        guard token.provider == .tesla, Fleet.supportsKey(token.vin),
              let owner = token.identity, !owner.isEmpty,
              let fingerprint = token.keyFingerprint, !fingerprint.isEmpty else { return nil }
        self.role = role
        self.session = session
        self.owner = owner
        self.vin = token.vin
        self.fingerprint = fingerprint
        issued = now
        expires = now.addingTimeInterval(22)
    }

    func matches(session: UUID?, token: SessionToken?, now: Date) -> Bool {
        session == self.session && token?.provider == .tesla && owner == token?.identity &&
        vin == token?.vin && fingerprint == token?.keyFingerprint && now >= issued && now < expires
    }
}

@MainActor extension Garage {
    func parkedForMonitor(at now: Date) -> Bool {
        guard readyForSigning, !isDemo, !nearDriving, !vehicle.driving, !vehicle.snapshotOnly,
              vehicle.owner == fleetToken?.identity, vehicle.carID == fleetToken?.vin,
              vehicle.parkConfirmed, vehicle.flag(.online) == true, let park = vehicle.parkedAt,
              (-3..<60).contains(now.timeIntervalSince(park)) else { return false }
        if let motion = lastRadioMotion, motion.car == vehicle.carID, motion.owner == vehicle.owner,
           motion.at > park {
            // A monitor can keep reporting P every two seconds, even after
            // the one-time park check. Only a newer explicit P agrees.
            guard lastRadioPark == motion.at, (-3..<60).contains(now.timeIntervalSince(motion.at)) else { return false }
        }
        return true
    }
}

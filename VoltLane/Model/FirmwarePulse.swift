import Foundation
import CryptoKit
import UserNotifications

/// A dated observation from this vehicle. Public fleet rollouts and the
/// optional driving report cannot trigger an update alert.
struct FirmwareReading: Equatable {
    enum Phase: String, Equatable {
        case available, downloading, wifi = "downloading_wifi_wait", scheduled, installing
        case installed, clear, unknown
        var offer: Bool {
            switch self {
            case .available, .wifi, .downloading, .scheduled, .installing: return true
            default: return false
            }
        }
        var title: String {
            switch self {
            case .available: return L("Update verfügbar")
            case .downloading: return L("Update wird geladen")
            case .wifi: return L("Update wartet auf WLAN")
            case .scheduled: return L("Installation geplant")
            case .installing: return L("Installation läuft")
            case .installed: return L("Update installiert")
            case .clear: return L("Kein Update angeboten")
            case .unknown: return L("Status offen")
            }
        }
    }
    var phase: Phase
    let time: Date
    let cached: Bool
    var installed: String?
    var offered: String?
    var percent: Int?
    var version: String? { phase == .installed ? installed : offered }
    var visible: Bool { phase.offer || phase == .installed }
    static func parseVersion(_ value: Any?) -> String? {
        guard let raw = value as? String, raw.utf8.count <= 120 else { return nil }
        return versionString(String(raw.prefix(while: { $0 != " " })),firmware:true)
    }
    static func fields(_ body: Fields) -> (state: String, attributes: Fields)? {
        let sw = body["software_update"] as? Fields ?? [:]
        let raw = (sw["status"] as? String)?.lowercased()
        let phase: Phase
        switch raw {
        case "", "none", "up_to_date": phase = .clear
        case "downloading_wifi_wait", "waiting_for_wifi": phase = .wifi
        case "available", "downloading", "scheduled", "installing": phase = Phase(rawValue:raw ?? "") ?? .unknown
        default: phase = .unknown
        }
        var attrs:Fields = ["in_progress":phase == .installing,"release_phase":phase.rawValue]
        if let fw = parseVersion(body["car_version"]) { attrs["installed_version"] = fw }
        guard attrs["installed_version"] != nil || phase != .unknown else { return nil }
        if phase.offer, let release = parseVersion(sw["version"]) { attrs["latest_version"] = release }
        if phase == .downloading || phase == .installing,
           let pct = number(sw[phase == .installing ? "install_perc" : "download_perc"]),
           pct.isFinite, (0...100).contains(pct) { attrs["release_percent"] = Int(pct.rounded(.down)) }
        return (phase.offer ? "on" : phase == .clear ? "off" : "unknown",attrs)
    }
    init?(_ car:Telemetry, now:Date) {
        guard car.source == .tesla, car.connected, !car.afterSubmission, let reading = car[.software],
              car.deviceIDs[.software] == car.carID, !car.carID.isEmpty,
              (-10..<86400).contains(now.timeIntervalSince(reading.updated)) else { return nil }
        time = reading.updated
        cached = car.snapshotOnly
        phase = Phase(rawValue:reading.attributes["release_phase"] as? String ?? "") ?? .unknown
        installed = versionString(reading.attributes["installed_version"],firmware:true)
        offered = versionString(reading.attributes["latest_version"],firmware:true)
        percent = reading.attributes["release_percent"] as? Int
        if let offered, installed == offered { phase = .clear; self.offered = nil; percent = nil }
    }
}

/// Persist only a per-account change detector and delivery receipts, not
/// raw software history, vehicle telemetry, VINs, addresses, or credentials.
struct FirmwarePulse: Equatable {
    static let key = "vl.firmwareReceipt.v1"
    struct Receipt: Codable, Equatable {
        var binding: String
        var last: Date = .distantPast
        var baseline: String?
        var installedSince: Date?
        var announced: [String] = []
        var readyAlerts: [String] = []
        var unnamed = false
        var openOffer: String?
        var enabled = false
        var dismissed: String?
    }
    var receipt = Receipt(binding:"")
    var latest: FirmwareReading?
    var pending: FirmwareReading?
    static func digest(_ value: String, _ binding:String) -> String {
        Data(SHA256.hash(data:Data((binding + "|" + value).utf8))).base64EncodedString()
    }
    static func restore(binding:String, token:SessionToken, data:Data?, now:Date) -> Self {
        var pulse = Self(receipt:.init(binding:binding))
        if let data, let r = try? PropertyListDecoder().decode(Receipt.self,from:data),
              !binding.isEmpty, r.binding == binding, r.last <= now.addingTimeInterval(10), r.announced.count <= 12,
              r.readyAlerts.count <= 12 {
            pulse.receipt = r
        } else if token.retainStand == true, let stand = token.stand,
                  (0..<OfflineStand.maxAge).contains(now.timeIntervalSince(stand.time)),
                  let fw = versionString(stand.firmware,firmware:true) {
            pulse.receipt.baseline = digest(fw,binding)
        }
        return pulse
    }
    func identifier(_ r: FirmwareReading) -> String {
        Self.digest(r.version ?? "offer",receipt.binding)
    }
    func bannerID(_ r:FirmwareReading) -> String {
        identifier(r) + (r.installOffer == nil ? "" : ".ready")
    }
    func shouldAnnounce(_ r:FirmwareReading, at now:Date) -> Bool {
        guard receipt.enabled, r.visible, (-10..<3600).contains(now.timeIntervalSince(r.time)) else { return false }
        let key = identifier(r)
        if r.installOffer != nil { return !receipt.readyAlerts.contains(key) }
        return !receipt.unnamed && !receipt.announced.contains(key)
            && !(r.version == nil && receipt.openOffer.map(receipt.announced.contains) == true)
    }
    func banner(at now: Date) -> FirmwareReading? {
        guard let latest, latest.visible, (-10..<86400).contains(now.timeIntervalSince(latest.time)),
              receipt.dismissed != bannerID(latest) else { return nil }
        return latest
    }
    mutating func markDelivered(_ r:FirmwareReading) {
        if let version = r.version {
            let hash = Self.digest(version,receipt.binding)
            if !receipt.announced.contains(hash) { receipt.announced = Array((receipt.announced + [hash]).suffix(12)) }
            if r.installOffer != nil, !receipt.readyAlerts.contains(hash) {
                receipt.readyAlerts = Array((receipt.readyAlerts + [hash]).suffix(12))
            }
            receipt.unnamed = false
        } else { receipt.unnamed = true }
        pending = nil
    }
    /// Vehicle data can advance while iOS is accepting the first notification.
    /// Preserve a newly received installation offer even for the same version.
    mutating func completeDelivery(_ sent:FirmwareReading, now:Date) {
        let next = pending
        markDelivered(sent)
        guard let next, next != sent else { return }
        if sent.version == nil, next.version != nil, next.installOffer == nil {
            markDelivered(next)
        } else if shouldAnnounce(next,at:now) {
            pending = next
        }
    }
    mutating func absorb(_ car:Telemetry, now:Date) {
        guard var r = FirmwareReading(car,now:now), r.time >= receipt.last else { return }
        if let old = latest, old.time == r.time, r.cached && !old.cached { return }
        let previous = receipt.baseline
        var changed = false
        if let current = r.installed {
            let hash = Self.digest(current,receipt.binding)
            changed = previous != nil && previous != hash
            if changed { receipt.installedSince = r.time }
            receipt.baseline = hash
        }
        if r.phase == .unknown, !changed, let old = latest, old.phase.offer,
           now.timeIntervalSince(old.time) < 86400 {
            // A partial vehicle_state without software_update is not a retraction.
            return
        }
        receipt.last = r.time
        if !r.phase.offer, r.installed != nil, let date = receipt.installedSince,
           (0..<86400).contains(now.timeIntervalSince(date)) || changed {
            r.phase = .installed
            r.percent = nil
        }
        if let version = r.offered, Self.digest(version,receipt.binding) == receipt.baseline {
            r.phase = .clear; r.offered = nil; r.percent = nil
        }
        if r.installed == nil { r.installed = latest?.installed }
        latest = r
        pending = nil
        guard r.visible else {
            if r.phase == .clear { receipt.unnamed = false; receipt.openOffer = nil }
            return
        }
        if r.phase.offer, r.offered != nil {
            receipt.openOffer = identifier(r)
        }
        if receipt.unnamed && r.installOffer == nil {
            if r.version != nil { markDelivered(r) }
            return
        }
        // A fresh cache snapshot may notify, but an hours-old one only
        // belongs on the dated software page. A current refresh can confirm it.
        guard shouldAnnounce(r,at:now) else { return }
        pending = r
    }
}

enum UpdatePermission: Equatable { case unchecked, ask, allowed, denied }

@MainActor enum FirmwareAlerts {
    nonisolated static let identifier = "vl.vehicleSoftware"
    nonisolated static let readyIdentifier = "vl.vehicleSoftware.ready"
    nonisolated static let identifiers = [identifier,readyIdentifier]
    static func permission(request:Bool = false) async -> UpdatePermission {
        #if LOCAL_VERIFICATION || (VOLTLANE_UI_TEST && targetEnvironment(simulator))
        return .ask
        #else
        let center = UNUserNotificationCenter.current()
        if request { _ = try? await center.requestAuthorization(options:[.alert,.sound]) }
        switch await center.notificationSettings().authorizationStatus {
        case .notDetermined: return .ask
        case .denied: return .denied
        case .authorized, .provisional: return .allowed
        default: return .denied
        }
        #endif
    }
    static func send(_ r:FirmwareReading) async -> Bool {
        #if LOCAL_VERIFICATION || (VOLTLANE_UI_TEST && targetEnvironment(simulator))
        return false
        #else
        let note = UNMutableNotificationContent()
        note.title = r.phase == .installed ? L("Update installiert") : L("Fahrzeugupdate")
        note.body = r.headline + (r.version.map { " · " + $0 } ?? "") + " · " + timeLabel(r.time)
        note.sound = .default
        note.threadIdentifier = identifier
        do {
            let id = r.installOffer == nil ? identifier : readyIdentifier
            try await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier:id, content:note, trigger:nil))
            return true
        } catch { return false }
        #endif
    }
    static func absorbBackground(_ car:Telemetry, token:SessionToken, binding:String) async {
        guard car.owner == token.identity, car.carID == token.vin, !binding.isEmpty,
              CachedRefresh.restore(token,from:nil).binding == binding else { return }
        let defaults = UserDefaults.standard
        let data = defaults.data(forKey:FirmwarePulse.key)
        var pulse = FirmwarePulse.restore(binding:binding,token:token,data:data,now:Date())
        pulse.absorb(car,now:Date())
        if let r = pulse.pending, await permission() == .allowed,
           defaults.data(forKey:FirmwarePulse.key) == data, await send(r) { pulse.markDelivered(r) }
        guard defaults.data(forKey:FirmwarePulse.key) == data else { return }
        defaults.set(try? PropertyListEncoder().encode(pulse.receipt),forKey:FirmwarePulse.key)
    }
}

@MainActor extension Garage {
    func restorePulses(_ token:SessionToken) {
        let binding = cachePlan.binding
        guard !binding.isEmpty, cachePlan.matches(token), energyPulse.binding != binding else { return }
        energyPulse = EnergyPulse(binding:binding)
        var marker: Data?, receipt: Data?
        #if !LOCAL_VERIFICATION && !(VOLTLANE_UI_TEST && targetEnvironment(simulator))
        marker = defaults.data(forKey:EnergyPulse.key)
        receipt = defaults.data(forKey:FirmwarePulse.key)
        #endif
        if let marker, let saved = try? PropertyListDecoder().decode(EnergyPulse.Marker.self,from:marker),
           saved.binding == binding, (0..<43200).contains(Date().timeIntervalSince(saved.played)) {
            energyPulse.marker = saved
        }
        firmwarePulse = FirmwarePulse.restore(binding:binding,token:token,data:receipt,now:Date())
    }
    func clearPulses() {
        chargeReturn?.cancel()
        chargeReturn = nil
        installAttempt = nil
        energyPulse = EnergyPulse()
        firmwarePulse = FirmwarePulse()
        firmwareTask?.cancel()
        firmwareTask = nil
        #if !LOCAL_VERIFICATION && !(VOLTLANE_UI_TEST && targetEnvironment(simulator))
        defaults.removeObject(forKey:EnergyPulse.key)
        defaults.removeObject(forKey:FirmwarePulse.key)
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers:FirmwareAlerts.identifiers)
        center.removeDeliveredNotifications(withIdentifiers:FirmwareAlerts.identifiers)
        #endif
    }
    func observeVehicle(_ car:Telemetry, token:SessionToken, now:Date = Date()) {
        guard car[.software] != nil || car[.charging] != nil || car.driving else { return }
        guard isFleet, car.source == .tesla, car.connected, !car.afterSubmission, car.carID == token.vin,
              car.owner == token.identity, cachePlan.matches(token), cachePlan.matches(fleetToken) else { return }
        restorePulses(token)
        if car[.charging] != nil || car.driving {
            var next = energyPulse
            next.absorb(car,now:now)
            if next != energyPulse {
                let save = next.marker != energyPulse.marker
                energyPulse = next
                if save { saveCableMarker() }
            }
        }
        guard car[.software] != nil else { return }
        var copy = firmwarePulse
        copy.absorb(car,now:now)
        if let attempt = installAttempt, let status = copy.latest, status.time > attempt.date,
           status.installed == attempt.version || (status.offered == attempt.version && [.installing,.scheduled].contains(status.phase)) {
            installAttempt = nil
        }
        if copy != firmwarePulse {
            let save = copy.receipt != firmwarePulse.receipt
            firmwarePulse = copy
            if save { saveReceipt() }
        }
        if firmwarePulse.pending != nil && (updatePermission == .allowed || updatePermission == .unchecked) { presentUpdate() }
    }
    func saveReceipt() {
        #if !LOCAL_VERIFICATION && !(VOLTLANE_UI_TEST && targetEnvironment(simulator))
        guard currentPulse, firmwarePulse.receipt.binding == cachePlan.binding else { return }
        defaults.set(try? PropertyListEncoder().encode(firmwarePulse.receipt), forKey:FirmwarePulse.key)
        #endif
    }
    func updateAlerts(_ on:Bool) {
        guard currentPulse else { return }
        firmwarePulse.receipt.enabled = on
        saveReceipt()
        if on {
            if let r = firmwarePulse.latest, firmwarePulse.shouldAnnounce(r,at:Date()) {
                firmwarePulse.pending = r
            }
            presentUpdate(request:true)
        } else {
            firmwareTask?.cancel()
            firmwareTask = nil
            firmwarePulse.pending = nil
        }
    }
    func prepareUpdateAlerts() {
        guard currentPulse, sceneActive, !welcome else { return }
        #if VOLTLANE_FIRMWARE_UPDATE && !LOCAL_VERIFICATION && !targetEnvironment(simulator)
        // This is an explicit choice on the paired personal installs only.
        // Never inferred from a URL, a notification, or another account.
        let key = "vl.personal.updates23"
        if !defaults.bool(forKey:key), CommandLine.arguments.contains("--voltlane-firmware23"),
           defaults.bool(forKey:"sf.fleet.localLive.build12") {
            defaults.set(true,forKey:key)
            updateAlerts(true)
            return
        }
        #endif
        if firmwarePulse.receipt.enabled { presentUpdate() }
    }
    func presentUpdate(request:Bool = false) {
        guard currentPulse else { return }
        if request { firmwareTask?.cancel(); firmwareTask = nil }
        guard firmwareTask == nil else { return }
        let binding = cachePlan.binding
        firmwareTask = Task { @MainActor [weak self] in
            let access = await FirmwareAlerts.permission(request:request)
            guard !Task.isCancelled, let self else { return }
            defer { self.firmwareTask = nil }
            guard self.currentPulse, self.cachePlan.binding == binding else { return }
            if self.updatePermission != access { self.updatePermission = access }
            #if VOLTLANE_FIRMWARE_UPDATE && !LOCAL_VERIFICATION && !targetEnvironment(simulator)
            if self.defaults.bool(forKey:"vl.personal.updates23") {
                self.defaults.set(access == .allowed,forKey:"vl.personal.updatePermission23")
            }
            #endif
            while access == .allowed, let r = self.firmwarePulse.pending,
                  self.firmwarePulse.shouldAnnounce(r,at:Date()) {
                guard await FirmwareAlerts.send(r), !Task.isCancelled,
                      self.currentPulse, self.cachePlan.binding == binding else { return }
                self.firmwarePulse.completeDelivery(r,now:Date())
                self.saveReceipt()
            }
        }
    }
    var releaseBanner: FirmwareReading? {
        currentPulse ? firmwarePulse.banner(at:Date()) : nil
    }
    func dismissRelease() {
        guard let r = releaseBanner else { return }
        firmwarePulse.receipt.dismissed = firmwarePulse.bannerID(r)
        saveReceipt()
    }
}

/// Show the same single local alert while VoltLane is in the foreground.
/// Only the dedicated identifier can navigate, and only to a read-only page.
final class UpdateNotificationRouter: NSObject, UNUserNotificationCenterDelegate {
    static let shared = UpdateNotificationRouter()
    @MainActor weak var garage: Garage?
    @MainActor var pending = false
    @MainActor func follow() {
        guard pending, let garage, garage.isFleet, !garage.welcome, garage.overlay == nil,
              garage.sceneActive, !garage.networkBusy else { return }
        pending = false
        garage.go(.software)
    }
    func userNotificationCenter(_ center:UNUserNotificationCenter, willPresent notification:UNNotification,
                               withCompletionHandler completionHandler:@escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler(FirmwareAlerts.identifiers.contains(notification.request.identifier) ? [.banner,.list,.sound] : [])
    }
    func userNotificationCenter(_ center:UNUserNotificationCenter, didReceive response:UNNotificationResponse,
                               withCompletionHandler completionHandler:@escaping () -> Void) {
        if FirmwareAlerts.identifiers.contains(response.notification.request.identifier),
           response.actionIdentifier == UNNotificationDefaultActionIdentifier {
            Task { @MainActor in
                self.pending = true
                self.follow()
            }
        }
        completionHandler()
    }
}

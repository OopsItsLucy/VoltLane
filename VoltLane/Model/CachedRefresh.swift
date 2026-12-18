import CryptoKit
import Foundation

// Local preference for one account and one car. Never persist credentials, a VIN,
// a location or any actual vehicle values in this schedule.
struct CachedRefresh: Codable, Equatable {
    static let preference = "sf.fleet.cachedRefresh.v1"
    static let interval: TimeInterval = 300
    private(set) var binding = ""
    var enabled = false
    // Optional for compatibility with the first two versions of the preference.
    var live: LiveCadence?
    var liveAttempt: Date?
    var liveSuccess: Date?
    var cadence: LiveCadence { live ?? .manual }
    var lastAttempt: Date?
    var lastSuccess: Date?
    var retryAfter: Date?
    var failure: Failure?
    enum Failure: String, Codable {
        case noData, unsupported, denied, throttle, connection
        var hint: String {
            switch self {
            case .noData: return L("Bei Tesla liegt noch kein Fahrzeugstand vor.")
            case .unsupported: return L("Für dieses Fahrzeug ist der Tesla-Speicher nicht verfügbar.")
            case .denied: return L("Anmeldung nicht bestätigt. Bitte neu verbinden.")
            case .throttle: return L("Tesla bittet um eine Pause. Bitte später erneut versuchen.")
            case .connection: return L("Letzte Speicherabfrage fehlgeschlagen.")
            }
        }
    }

    private static func key(_ token: SessionToken) -> String? {
        guard token.provider == .tesla, Fleet.validVIN(token.vin), let identity = token.identity,
              !identity.isEmpty else { return nil }
        return Data(SHA256.hash(data: Data((identity + "/" + token.vin).utf8))).base64EncodedString()
    }

    func matches(_ token: SessionToken?) -> Bool {
        guard let token, !binding.isEmpty else { return false }
        return binding == Self.key(token)
    }

    static func restore(_ token: SessionToken, from data: Data?, now: Date = Date()) -> Self {
        guard let key = key(token) else { return Self() }
        var plan = Self(binding: key, enabled: token.autoCache == true)
        if let data, let stored = try? PropertyListDecoder().decode(Self.self, from: data), stored.matches(token) {
            plan = stored
        }
        // A wall-clock correction must not cause bursts or an indefinite wait.
        if let last = plan.lastAttempt, last > now { plan.lastAttempt = now }
        if let live = plan.liveAttempt, live > now { plan.liveAttempt = now }
        if let last = plan.liveSuccess, last > now { plan.liveSuccess = nil }
        if let next = plan.retryAfter, next.timeIntervalSince(now) > 900 { plan.retryAfter = now.addingTimeInterval(900) }
        if let success = plan.lastSuccess, success > now { plan.lastSuccess = nil }
        return plan
    }

    var nextCheck: Date {
        max((lastAttempt ?? .distantPast).addingTimeInterval(Self.interval), retryAfter ?? .distantPast)
    }

    mutating func recordFailure(_ code: Int?, now: Date) {
        switch code {
        case 400, 401, 403: failure = .denied; enabled = false; live = .manual
        case 412: failure = .unsupported; enabled = false
        case 404: failure = .noData
        case 429: failure = .throttle; retryAfter = now.addingTimeInterval(900)
        default: failure = .connection
        }
    }

    mutating func success(at time: Date) {
        lastSuccess = time
        retryAfter = nil
        failure = nil
    }
}

@MainActor extension Garage {
    func restoreRefresh(_ token: SessionToken) {
        let data = defaults.data(forKey: CachedRefresh.preference)
        cachePlan = CachedRefresh.restore(token, from: data)
        restorePulses(token)
        attachPreferences()
        #if os(iOS) && !LOCAL_VERIFICATION
        DisplayPublisher.shared.attach(self)
        #endif
    }
    func saveRefresh() {
        guard cachePlan.matches(fleetToken), let data = try? PropertyListEncoder().encode(cachePlan) else { return }
        #if !LOCAL_VERIFICATION
        defaults.set(data, forKey: CachedRefresh.preference)
        #endif
    }
    func resetRefresh() {
        styleProposal = nil
        styleMessage = ""
        readingRadioStyle = false
        lastRadioMotion = nil
        lastRadioPark = nil
        radioFirstUntil = .distantPast
        stopPreferences()
        trust = nil
        #if os(iOS) && !LOCAL_VERIFICATION
        DisplayPublisher.shared.clear()
        #endif
        resetLiveSession()
        clearPulses()
        cachePlan = CachedRefresh()
        #if !LOCAL_VERIFICATION
        defaults.removeObject(forKey: CachedRefresh.preference)
        #endif
    }

    func toggleCache(_ on: Bool) {
        guard isFleet, !networkBusy, cachePlan.matches(fleetToken) else { return }
        cachePlan.enabled = on
        cachePlan.failure = nil
        lastClock = Date()
        saveRefresh()
        if on { refreshIfDue() }
    }

    // Only the two explicitly opted-in, personally signed deployments include
    // this local launch action. Neither links nor an ordinary relaunch enable it.
    #if VOLTLANE_PERSONAL_UPDATE
    func applyLocalRefreshChoice() {
        let marker = "sf.fleet.localChoice.build10"
        guard CommandLine.arguments.contains("--voltlane-enable-storage5"),
            !defaults.bool(forKey: marker), isFleet, cachePlan.matches(fleetToken) else { return }
        cachePlan.enabled = true
        cachePlan.failure = nil
        saveRefresh()
        defaults.set(true, forKey: marker)
    }
    #endif

    var canCheckCache: Bool {
        !nearLive && !pairingSheetOpen && isFleet && foreground && sceneActive && !welcome && !controlEnabled
            && page != .planner && overlay == nil && !planSaving && !vehicle.afterSubmission
            && cachePlan.enabled && cachePlan.matches(fleetToken) && vehicle.carID == fleetToken?.vin
    }

    func checkIsDue(at time: Date) -> Bool {
        canCheckCache && !networkBusy && time >= nextAllowedFetch && time >= cachePlan.nextCheck
    }
    func maybeReadCache() {
        if checkIsDue(at: Date()) { fetch(.scheduledCache) }
    }

    // Keep the 12 s UI heartbeat, but wake on the exact next eligible check
    // when it is closer. No catch-up loop after a background interval.
    func heartbeatInterval(at now: Date) -> TimeInterval {
        guard !networkBusy else { return 12 }
        if needsReadback && canRefresh { return 0.4 }
        if nearLive { return 2 }
        if preferNearby(at: now) { return max(0.1, min(1.0, radioFirstUntil.timeIntervalSince(now))) }
        var due = Date.distantFuture
        if let sample = vehicle.driveReading(at: now) { due = min(due, sample.expires) }
        if canCheckCache { due = min(due, max(nextAllowedFetch, cachePlan.nextCheck)) }
        if liveWindow(at: now) {
            due = min(due, nextLiveDue, liveWindowStart.addingTimeInterval(Self.quietAfter))
        }
        let remaining = due.timeIntervalSince(now)
        return remaining > 0 ? min(12, max(0.1, remaining)) : 12
    }
}

extension Telemetry {
    // A cached response can be older than a manual reading. Carry forward
    // display values only, never location, locks or permission to send actions.
    mutating func keepNewerBattery(from previous: Telemetry, now: Date = Date()) {
        guard snapshotOnly, source == .tesla, previous.source == source,
              Fleet.validVIN(carID), carID == previous.carID, !owner.isEmpty, owner == previous.owner,
              let old = previous[.battery], previous.battery != nil, previous.deviceIDs[.battery] == carID,
              (-20..<OfflineStand.maxAge).contains(now.timeIntervalSince(old.updated)),
              battery == nil || old.updated > (self[.battery]?.updated ?? .distantPast) else { return }
        self[.battery] = old
        deviceIDs[.battery] = carID
        if let priorRange = previous[.range], previous.deviceIDs[.range] == carID,
           priorRange.updated == old.updated {
            self[.range] = priorRange
            deviceIDs[.range] = carID
        } else {
            self[.range] = nil
            deviceIDs.removeValue(forKey: .range)
        }
    }
}

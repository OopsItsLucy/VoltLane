import Foundation

// The entire schema available to the extension. No account data, vehicle
// identifier, driving history, location, plate or key material belongs here.
struct LaneBoard: Codable, Hashable {
    enum Focus: String, Codable { case energy, climate, safety, overview }
    struct Battery: Codable, Hashable {
        var date: Date
        var level: Int?
        var range: Int?
        var limit: Int?
        var charging: Bool?
        var kilowatts: Double?
    }
    struct Air: Codable, Hashable {
        var date: Date
        var running: Bool?
        var inside: Double?
        var target: Double?
        var mode: String?
    }
    struct Guard: Codable, Hashable {
        var date: Date
        var armed: Bool
    }
    var language: String
    var accent: String
    var battery: Battery?
    var air: Air?
    var sentry: Guard?
    var sample = false

    static let fresh: TimeInterval = 5 * 60
    static let activityLimit: TimeInterval = 60 * 60
    // A background app may not run at the advertised time. The system
    // switches to the stale presentation independently of our own timer.
    static let cabinLifetime: TimeInterval = 75
    static let liveLifetime: TimeInterval = 90
    static let updateMinimum: TimeInterval = 15 * 60
    static let widgetLimit: TimeInterval = 24 * 60 * 60
    static let kind = "VoltLaneDashboard"
    static let scheme = "org.example.voltlane"

    static func route(_ focus: Focus) -> URL {
        URL(string: scheme + "://widget/" + focus.rawValue)!
    }
    static func destination(_ link: URL) -> Focus? {
        // Only four constant, read-only destinations. A URL can never carry
        // a vehicle, action, callback, nested link or query string.
        for item: Focus in [.overview, .climate, .energy, .safety] where link.absoluteString == route(item).absoluteString {
            return item
        }
        return nil
    }
    var dates: [Date] { [battery?.date, air?.date, sentry?.date].compactMap { $0 } }
    var hasValues: Bool { !dates.isEmpty }
    var activeTimes: [Date] {
        [battery?.charging == true ? battery?.date : nil, air?.running == true ? air?.date : nil,
         sentry?.armed == true ? sentry?.date : nil].compactMap { $0 }
    }
    var active: Bool { !activeTimes.isEmpty }
    var focus: Focus {
        if battery?.charging == true { return .energy }
        if air?.running == true { return .climate }
        return sentry?.armed == true ? .safety : .overview
    }
    /// Compare just the displayed values. Timestamp-only radio replies are
    /// coalesced, while a changed value goes to ActivityKit immediately.
    var measurements: LaneBoard {
        var comparable = self
        comparable.battery?.date = .distantPast
        comparable.air?.date = .distantPast
        comparable.sentry?.date = .distantPast
        return comparable
    }
    var liveDeadline: Date? {
        var deadlines: [Date] = []
        if let air, air.running == true {
            let transient = !["on","dog","camp"].contains(air.mode ?? "")
            deadlines.append(air.date.addingTimeInterval(transient ? Self.cabinLifetime : Self.liveLifetime))
        }
        if let battery, battery.charging == true { deadlines.append(battery.date.addingTimeInterval(Self.liveLifetime)) }
        if let sentry, sentry.armed { deadlines.append(sentry.date.addingTimeInterval(Self.liveLifetime)) }
        return deadlines.min()
    }
    func outdated(at now: Date) -> Bool { liveDeadline.map { $0 <= now } ?? true }

    var staleAt: Date? { (activeTimes + dates).min()?.addingTimeInterval(Self.fresh) }
    func isStale(at now: Date) -> Bool { staleAt.map { now >= $0 } ?? true }

    func bounded(at now: Date, limit: TimeInterval = widgetLimit) -> LaneBoard {
        var result = self
        func usable(_ date: Date?) -> Bool {
            guard let date else { return false }
            return (-20..<limit).contains(now.timeIntervalSince(date))
        }
        if !usable(battery?.date) { result.battery = nil }
        if !usable(air?.date) { result.air = nil }
        if !usable(sentry?.date) { result.sentry = nil }
        return result
    }
    /// Home/Lock Screen widgets have a separate timeline from ActivityKit.
    /// Keep a dated temperature, never a stale "warming to" assertion.
    func bulletin(at now: Date) -> LaneBoard {
        var card = bounded(at: now)
        if let air = card.air, air.running == true {
            let transient = !["on","dog","camp"].contains(air.mode ?? "")
            if now.timeIntervalSince(air.date) >= (transient ? Self.cabinLifetime : Self.liveLifetime) {
                card.air?.running = nil
                card.air?.mode = nil
                card.air?.target = nil
            }
        }
        if let date = card.battery?.date, now.timeIntervalSince(date) >= Self.liveLifetime {
            card.battery?.charging = nil
            card.battery?.kilowatts = nil
        }
        if let date = card.sentry?.date, now.timeIntervalSince(date) >= Self.liveLifetime { card.sentry = nil }
        return card
    }
    func nextExpiry(at now: Date) -> Date? {
        var dates = self.dates.flatMap { [$0.addingTimeInterval(Self.fresh), $0.addingTimeInterval(Self.widgetLimit)] }
        dates.append(contentsOf: activeTimes.map { $0.addingTimeInterval(Self.liveLifetime) })
        if let air, air.running == true { dates.append(air.date.addingTimeInterval(Self.cabinLifetime)) }
        return dates.filter { $0 > now }.min()
    }
    static func example(_ date: Date, language: String = "de") -> Self {
        Self(language: language, accent: "78E7CD",
             battery: .init(date: date, level: 71, range: 290, limit: 90, charging: true, kilowatts: 11),
             air: .init(date: date, running: true, inside: 20.5, target: 21, mode: "on"),
             sentry: .init(date: date, armed: true), sample: true)
    }
}

#if os(iOS)
import ActivityKit
import Security
struct LaneActivity: ActivityAttributes {
    typealias ContentState = LaneBoard
    // A rotating opaque session ID prevents a stale activity after a car change.
    var session: UUID
}

/// The extension receives display values and a separate, plate-free portrait.
/// Host credentials remain in the host's default, device-only access group.
enum DashboardStore {
    private static var query: [String: Any]? {
        guard let group = Bundle.main.infoDictionary?["VLStatusGroup"] as? String,
              group.hasSuffix(".status"), !group.contains("$") else { return nil }
        return [kSecClass as String: kSecClassGenericPassword, kSecAttrAccessGroup as String: group,
                kSecAttrService as String: "VoltLane.WidgetSnapshot.v1", kSecAttrAccount as String: "display",
                kSecAttrSynchronizable as String: false]
    }
    private static var artworkQuery: [String: Any]? {
        guard var q = query else { return nil }
        q[kSecAttrAccount as String] = "studio-portrait-v1"
        return q
    }
    static func portrait() -> Data? {
        guard var q = artworkQuery else { return nil }
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        q[kSecReturnData as String] = true
        var item: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data, validPortrait(data) else { return nil }
        return data
    }
    static func validPortrait(_ data: Data) -> Bool {
        (1000...196608).contains(data.count) && data.starts(with: [137,80,78,71,13,10,26,10])
            && data[12..<24].elementsEqual([73,72,68,82,0,0,1,192,0,0,0,240])
    }
    #if !VOLTLANE_WIDGET
    @discardableResult static func storePortrait(_ data: Data?) -> Bool {
        guard let q = artworkQuery else { return false }
        guard let data else {
            let code = SecItemDelete(q as CFDictionary)
            return code == errSecSuccess || code == errSecItemNotFound
        }
        guard validPortrait(data) else { return false }
        let fields: [String: Any] = [kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]
        let code = SecItemUpdate(q as CFDictionary, fields as CFDictionary)
        if code == errSecItemNotFound {
            return SecItemAdd(q.merging(fields) { _, rhs in rhs } as CFDictionary, nil) == errSecSuccess
        }
        return code == errSecSuccess
    }
    #endif
    static func load() -> LaneBoard? {
        guard var q = query else { return nil }
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        q[kSecReturnData as String] = true
        var item: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data, data.count < 4096,
              let board = try? JSONDecoder().decode(LaneBoard.self, from: data) else { return nil }
        return board.bounded(at: Date())
    }
    #if !VOLTLANE_WIDGET
    @discardableResult static func store(_ board: LaneBoard?) -> Bool {
        guard let q = query else { return false }
        guard let board, board.hasValues else {
            let code = SecItemDelete(q as CFDictionary)
            return code == errSecSuccess || code == errSecItemNotFound
        }
        guard !board.sample, let data = try? JSONEncoder().encode(board), data.count < 4096 else { return false }
        let fields: [String: Any] = [kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]
        let code = SecItemUpdate(q as CFDictionary, fields as CFDictionary)
        if code == errSecItemNotFound {
            return SecItemAdd(q.merging(fields) { _, rhs in rhs } as CFDictionary, nil) == errSecSuccess
        }
        return code == errSecSuccess
    }
    #endif
}
#endif

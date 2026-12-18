import Foundation

struct StatusOptions: Codable, Equatable {
    static let key = "voltlane.status.v1"
    let owner: String
    let session: UUID
    var widgets = false
    var activities = false
    var charging = true
    var air = true
    var guardMode = true
    var background = false
    var lastBackground: Date?
    var lastObserved: Date?
    var retryDate: Date?
    var cycle: CabinCycle?
    var nearby: Bool?
    // Local to this iPhone. A driver key reads and controls by itself.
    // A monitor key can never be promoted by changing these preferences.
    var driverKey: Bool?
    var driverCommands: Bool?

    mutating func observe(_ board: LaneBoard, vehicle car: Telemetry, token: SessionToken, now: Date) {
        guard !board.sample, car.source == .tesla, token.provider == .tesla,
              !car.owner.isEmpty, car.carID == token.vin, car.owner == token.identity,
              Fleet.validVIN(car.carID), car.storedAt == nil, !car.afterSubmission else { return }
        var state = cycle ?? CabinCycle()
        let updated = car[.climate]?.updated == board.air?.date && car.deviceIDs[.climate] == token.vin
        state.observe(air: board.air, preheat: updated ? car.preconditioning : nil, drive: car.motionEvidence, at: now)
        cycle = state
    }
    init(_ binding: String = "") {
        self.owner = binding
        session = UUID()
    }
    static func restore(binding: String, data: Data?) -> Self {
        guard !binding.isEmpty, let data, let stored = try? PropertyListDecoder().decode(Self.self, from: data),
              stored.owner == binding else { return Self(binding) }
        return stored
    }
    var anyActivity: Bool { activities && (charging || air || guardMode) }
    var canSchedule: Bool { !owner.isEmpty && anyActivity && background }
    func earliest(at now: Date) -> Date {
        let dates = [lastBackground, lastObserved].compactMap { $0 }
        let last = min(now, dates.max() ?? .distantPast)
        return max(last.addingTimeInterval(LaneBoard.updateMinimum), retryDate ?? .distantPast)
    }
    func ready(at now: Date, visibleActivity: Bool, activeScene: Bool) -> Bool {
        canSchedule && visibleActivity && !activeScene && now >= earliest(at: now)
    }

    /// The lock screen receives only categories the owner actually enabled.
    /// Old samples cannot create new activities or restart a dismissed one.
    func activity(_ board: LaneBoard, at now: Date, running: Bool) -> LaneBoard? {
        guard anyActivity, !board.sample else { return nil }
        var card = board.bounded(at: now, limit: running ? LaneBoard.activityLimit : LaneBoard.fresh)
        if !charging || card.battery?.charging != true { card.battery = nil }
        if !air || card.air?.running != true { card.air = nil }
        if let cabin = card.air, !cabin.holding {
            if cabin.reached || cycle?.done == true || now.timeIntervalSince(cabin.date) >= LaneBoard.cabinLifetime {
                card.air = nil
            }
        }
        if !guardMode || card.sentry?.armed != true { card.sentry = nil }
        if !running || !card.bounded(at: now, limit: LaneBoard.liveLifetime).activeTimes.isEmpty {
            // A stale section must not resurrect an activity or hide a
            // different, just-started one.
            card = card.bounded(at: now, limit: LaneBoard.liveLifetime)
        }
        return card.active ? card : nil
    }
    func widget(_ board: LaneBoard) -> LaneBoard? {
        guard widgets, !board.sample else { return nil }
        var copy = board
        if !air { copy.air = nil }
        if let cabin = copy.air, !cabin.holding && (cycle?.done == true || cabin.reached) {
            copy.air?.running = nil
            copy.air?.target = nil
            copy.air?.mode = nil
        }
        if !guardMode { copy.sentry = nil }
        if !charging {
            copy.battery?.charging = nil
            copy.battery?.kilowatts = nil
        }
        return copy.hasValues ? copy : nil
    }
}

extension LaneBoard {
    /// Build each section from one Tesla measurement. A delayed or partial
    /// cache response can never re-date or erase another section's reading.
    mutating func absorb(_ car: Telemetry, session: SessionToken, now: Date) {
        guard !sample, car.source == .tesla, session.provider == .tesla, !car.owner.isEmpty,
              car.owner == session.identity, car.carID == session.vin, Fleet.validVIN(car.carID),
              car.storedAt == nil, !car.afterSubmission else { return }
        func time(_ key: Entity) -> Date? {
            guard car.deviceIDs[key] == car.carID, let r = car[key], r.valid,
                  (-20..<Self.widgetLimit).contains(now.timeIntervalSince(r.updated)) else { return nil }
            return r.updated
        }
        func safe(_ n: Double?, _ range: ClosedRange<Double>) -> Double? {
            guard let n, n.isFinite, range.contains(n) else { return nil }
            return n
        }
        func whole(_ n: Double?, _ range: ClosedRange<Double>) -> Int? {
            safe(n, range).map { Int($0.rounded()) }
        }
        if let date = [time(.charging), time(.battery)].compactMap({$0}).max(),
           date >= (battery?.date ?? .distantPast) {
            let percent = time(.battery) == date ? whole(car.battery, 0...100) : nil
            let charging = time(.charging) == date && !car.chargeConflict ? car.flag(.charging) : nil
            if percent != nil || charging != nil {
                battery = Battery(date: date, level: percent,
                    range: time(.range) == date ? whole(car.km(.range), 0...3000) : nil,
                    limit: time(.limit) == date ? whole(car.val(.limit), 0...100) : nil,
                    charging: charging,
                    kilowatts: charging == true && time(.power) == date ? safe(car.val(.power), 0...1000) : nil)
            }
        }
        if let date = [time(.climate), time(.keeper)].compactMap({$0}).max(),
           date >= (air?.date ?? .distantPast) {
            let mode = time(.keeper) == date ? ClimateChoice.keeper.normalize(car[.keeper]?.state ?? "") : nil
            let keep = ["on", "dog", "camp"].contains(mode ?? "")
            let active = time(.climate) == date ? car.flag(.climate) : nil
            if keep || active != nil || (mode == "off" && air?.holding == true) {
                air = Air(date: date, running: keep || active == true,
                    inside: time(.inside) == date ? safe(car.degrees(.inside), -60...100) : nil,
                    target: time(.climate) == date ? safe(number(car[.climate]?.attributes["temperature"]), 10...35) : nil,
                    mode: mode)
            }
        }
        if let date = time(.sentry), date >= (sentry?.date ?? .distantPast), let on = car.flag(.sentry) {
            sentry = Guard(date: date, armed: on)
        }
        self = bounded(at: now)
    }
}

@MainActor extension Garage {
    func openDisplay(_ url: URL) {
        guard let route = LaneBoard.destination(url) else {
            if url.host != "widget" { signIn.receive(url) }
            return
        }
        guard !welcome, overlay == nil, !approvalBusy, !inFlight, !waiting else { return }
        guard isFleet else { go(.connections); return }
        switch route {
        case .energy: go(.energy)
        case .safety: go(.safety)
        case .climate: go(.climate)
        case .overview: go(.overview)
        }
    }

    func shareDisplay(_ car: Telemetry, for token: SessionToken) {
        observeVehicle(car, token:token)
        #if os(iOS) && !LOCAL_VERIFICATION
        guard isFleet, cachePlan.matches(token), cachePlan.matches(fleetToken), statusOptions.owner == cachePlan.binding,
              statusOptions.widgets || statusOptions.anyActivity else { return }
        DisplayPublisher.shared.publish(car, token: token, from: self)
        #endif
    }
}

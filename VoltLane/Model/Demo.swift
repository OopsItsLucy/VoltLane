import Foundation

extension Telemetry {
    // A door tap is a local demonstration only. Opening it also releases
    // the simulated lock. Closing a door doesn't relock the vehicle.
    mutating func toggleDemoDoor(_ door: Entity) {
        guard isDemo, [.doorFL, .doorFR, .doorRL, .doorRR].contains(door),
            let open = flag(door)
        else { return }
        if !open { self[.locked]?.state = "unlocked" }
        self[door]?.state = open ? "off" : "on"
    }
    static func sample() -> Telemetry {
        var v = Telemetry()
        v.source = .demo
        v.admin = true
        v.owner = "example"
        v.connected = true
        v.lastContact = Date()
        let date = Date()
        func set(_ key: Entity, _ state: String, _ attributes: Fields = [:]) {
            v[key] = Reading(state: state, attributes: attributes)
            v.deviceIDs[key] = "sample-car"
        }
        let statuses: [Entity: String] = [
            .online: "on", .charging: "charging", .plugged: "on", .start: "on", .chargePort: "open",
            .cableLock: "locked", .climate: "off", .locked: "locked", .sentry: "off", .frunk: "closed",
            .trunk: "closed", .windows: "closed", .media: "paused", .presence: "off", .arrival: "unknown",
            .tripDistance: "unknown", .map: "home", .destination: "unknown",
        ]
        for (k, s) in statuses { set(k, s) }
        for e in [
            Entity.winFL, .winFR, .winRL, .winRR, .doorFL, .doorFR, .doorRL, .doorRR, .autoLeft, .autoRight,
            .autoSteering, .defrost,
        ] { set(e, "off") }
        for e in [Entity.flash, .honk, .homeLink, .keyless, .wake, .boombox] { set(e, "unknown") }
        for e in Entity.seatControls + [.steering] {
            set(e, "off", ["options": ["off", "low", "medium", "high"]])
        }
        set(.keeper, "off", ["options": ClimateChoice.keeper.modes])
        set(.overheat, "on", ["options": ClimateChoice.overheat.modes])
        for (i, wheel) in Wheel.allCases.enumerated() {
            set(wheel.key, ["2.88", "2.85", "2.91", "2.89"][i], ["unit_of_measurement": "bar"])
        }
        let measurements: [(Entity, Double, String)] = [
            (.battery, 76, "%"), (.range, 315, "km"), (.inside, 19.5, "°C"), (.outside, 8, "°C"), (.power, 11, "kW"),
            (.volts, 232, "V"), (.current, 16, "A"), (.energy, 19.6, "kWh"), (.rate, 64, "km/h"),
            (.odometer, 126480.2, "km"),
        ]
        for (k, n, u) in measurements { set(k, String(n), ["unit_of_measurement": u]) }
        set(.eta, ISO8601DateFormatter().string(from: date.addingTimeInterval(3600 + 720)))
        set(
            .climate, "off",
            [
                "temperature": 21.0, "passenger_temperature": 21.0, "min_temp": 15.0, "max_temp": 28.0,
                "target_temp_step": 0.5,
            ])
        set(.limit, "90", ["min": 50, "max": 100, "step": 1])
        set(.amps, "16", ["min": 0, "max": 16, "step": 1])
        set(
            .media, "paused",
            [
                "media_title": "Afterglow", "media_artist": "VoltLane · Demo", "volume_level": 0.28,
                "supported_features": 16437,
            ])
        set(.software, "off", ["installed_version": "2026.40.4", "latest_version": "2026.40.4"])
        let stamps = (0...30).compactMap { localCalendar.date(byAdding: .day, value: (-$0), to: date) }.map(dayID)
        let distances: [Double] = [
            38, 18, 0, 124, 83, 0, 41, 90, 35, 0, 14, 55, 26, 78, 26, 0, 12, 100, 188, 23, 11, 45, 0, 62, 47, 19, 0,
            48, 98, 42, 37,
        ]
        let daily = zip(stamps, distances).map { DailyDistance(date: $0, km: $1) }
        v.localReport = DriveReport(
            date: dayID(date), odometer: 126480, yearKm: 14280, forecast: 15700, daily: daily, firmware: "2026.40.4",
            fsd: "",
            releases: [
                Install(date: stamps[4], firmware: "2026.40.4", fsd: ""),
                Install(date: stamps[12], firmware: "2026.38.1", fsd: "13.4"),
                Install(date: stamps[27], firmware: "2026.32.3", fsd: "13.2"),
            ])
        v.installPlans(.demo)
        v.reportChecked = date
        return v
    }

    mutating func simulate(_ t: Ticket, now: Date = Date(), calendar: Calendar = localCalendar) {
        guard isDemo else { return }
        advanceDemo(to: now, calendar: calendar)
        let key = t.target
        let service = t.service
        func change(_ value: String, _ st: Reading?) -> Reading {
            Reading(state: value, attributes: st?.attributes ?? [:])
        }
        switch t.request {
        case .installFirmware: return
        case .change:
            switch key {
            case .wake: self[.online] = change("on", self[.online])
            case .flash, .honk, .homeLink, .keyless, .boombox: break
            case .cableLock, .locked: self[key] = change(service == "unlock" ? "unlocked" : "locked", self[key])
            case .trunk, .frunk, .windows, .chargePort:
                self[key] = change(service == "open_cover" ? "open" : "closed", self[key])
                if key == .windows {
                    for win in [Entity.winFL, .winFR, .winRL, .winRR] {
                        self[win] = change(service == "open_cover" ? "on" : "off", self[win])
                    }
                }
            default:
                let on = service == "turn_on"
                self[key] = change(on ? (key == .climate ? "heat_cool" : "on") : "off", self[key])
                if key == .start {
                    if demoCharge == nil { demoCharge = DemoChargeClock(at: now) }
                    demoFlow(on, at: now)
                }
            }
        case .adjust(_, let n):
            if key == .media {
                self[key]?.attributes["volume_level"] = n / 100
            } else if key == .climate {
                self[key]?.attributes["temperature"] = n
                self[key]?.attributes["passenger_temperature"] = n
            } else {
                self[key] = change(String(n), self[key])
                if key == .limit || key == .amps { adjustDemoPower(at: now, calendar: calendar) }
            }
        case .plan(let action):
            if var book = plans {
                book.apply(action)
                book.received = now
                installPlans(book)
                applyDemoCharge(action, now: now, calendar: calendar)
            }
        case .temperatures(let left, let right):
            self[.climate]?.attributes["temperature"] = left
            self[.climate]?.attributes["passenger_temperature"] = right
        case .setLevel(_, let option):
            self[key] = change(option, self[key])
            if key == .keeper { self[.climate] = change(option == "off" ? "off" : "heat_cool", self[.climate]) }
        case .play: self[.media] = change(service == "media_play" ? "playing" : "paused", self[.media])
        case .previous, .next:
            let oldTitle = self[.media]?.attributes["media_title"] as? String
            self[.media]?.attributes["media_title"] = oldTitle == "Afterglow" ? L("Nachtfahrt") : "Afterglow"
        }
    }
    mutating func simulatePlug(now: Date = Date(), calendar: Calendar = localCalendar) {
        guard isDemo else { return }
        advanceDemo(to: now, calendar: calendar)
        let on = !plugged
        self[.plugged]?.state = on ? "on" : "off"
        self[.chargePort]?.state = on ? "open" : "closed"
        self[.cableLock]?.state = on ? "locked" : "unlocked"
        let clock = demoCharge ?? DemoChargeClock(at: now)
        demoCharge = clock
        demoFlow(on && (clock.slots.isEmpty || clock.slots.values.contains { $0.active(now) }), at: now)
    }
}

// Local to a single demo session. Neither a notification nor a wake request
// can reach a real vehicle from this clock. An edge triggers a transition once,
// so a manual stop within a window is respected on subsequent ticks.
struct DemoChargeClock {
    struct Slot {
        let start: Date
        let end: Date?
        func active(_ at: Date) -> Bool { start <= at && (end ?? .distantFuture) > at }
        func edge(_ at: Date) -> Date? { start > at ? start : end }
    }
    var at: Date
    var slots: [String: Slot] = [:]
    var nextStart: Date? { slots.values.map(\.start).filter { $0 > at }.min() }
    var nextEdge: Date? { slots.values.compactMap { $0.edge(at) }.min() }
}

extension Telemetry {
    // Match the Android sample. 80 kWh usable, 85% effective charge, 415 km range.
    private var demoPower: Double { min(16, max(0, val(.amps) ?? 16)) * 0.69 }
    private var demoRemaining: Double { max(0, (val(.limit) ?? 90) - (battery ?? 76)) }
    private var demoDuration: TimeInterval { demoRemaining * 0.8 * 3600 / (max(demoPower, 0.69) * 0.85) }
    var nextDemoTick: Date? {
        guard isDemo, let clock = demoCharge else { return nil }
        guard charging else { return clock.nextEdge }
        return min(clock.nextEdge ?? .distantFuture, clock.at.addingTimeInterval(min(15, max(0.1, demoDuration))))
    }

    private func demoSlot(_ p: Routine, _ now: Date, _ calendar: Calendar, initial: Bool) -> DemoChargeClock.Slot? {
        guard p.kind == .charging, p.enabled, p.validation == nil else { return nil }
        let base = calendar.startOfDay(for: now)
        func time(_ date: Date, _ minute: Int) -> Date? {
            guard let t = calendar.date(bySettingHour: minute / 60, minute: minute % 60, second: 0, of: date,
                    matchingPolicy: .strict, repeatedTimePolicy: .first, direction: .forward),
                  calendar.isDate(t, inSameDayAs: date) else { return nil }
            return t
        }
        // A window can have started yesterday. Use calendar days, never 86400 seconds.
        for n in (initial ? -1 : 0)...14 {
            guard let day = calendar.date(byAdding: .day, value: n, to: base),
                  p.days & Routine.dayBit(day, calendar: calendar) != 0 else { continue }
            var end: Date?
            if let last = p.last {
                guard let finishDay = calendar.date(byAdding: .day, value: p.overnight ? 1 : 0, to: day),
                      let stop = time(finishDay, last), stop > now else { continue }
                end = stop
            }
            let start: Date
            if let first = p.first {
                guard let t = time(day, first) else { continue }
                if t <= now && (!initial || (end == nil && now.timeIntervalSince(t) >= 60)) { continue }
                start = t
            } else if let end {
                start = end.addingTimeInterval(-max(60, demoDuration))
            } else { continue }
            if let end, start >= end { continue }
            return .init(start: max(start, now), end: end)
        }
        return nil
    }

    private mutating func demoFlow(_ requested: Bool, at now: Date) {
        let full = demoRemaining < 0.000001
        let on = requested && plugged && !driving && demoPower > 0 && !full
        let state = !plugged ? "disconnected" : full ? "complete" : on ? "charging" : "stopped"
        let readings: [Entity:String] = [
            .charging: state, .start: on ? "on" : "off",
            .power: String(on ? demoPower : 0), .current: String(on ? (val(.amps) ?? 16) : 0),
            .rate: String(on ? demoPower * 0.85 / 0.8 * 315 / 76 : 0),
            .eta: on ? ISO8601DateFormatter().string(from: now.addingTimeInterval(demoDuration)) : "unknown"
        ]
        for (key,value) in readings {
            self[key]?.state = value
            self[key]?.updated = now
        }
        if on { self[.cableLock]?.state = "locked" }
    }
    private mutating func integrateDemo(_ from: Date, _ to: Date) {
        guard charging, to > from else { return }
        guard plugged && !driving else { demoFlow(false, at: to); return }
        let delta = min(demoRemaining, demoPower * 0.85 * to.timeIntervalSince(from) / 3600 / 0.8)
        let level = (battery ?? 76) + delta
        let distance = (val(.range) ?? 315) + delta * 315 / 76
        let energy = (val(.energy) ?? 0) + delta * 0.8
        self[.battery]?.state = String(level)
        self[.range]?.state = String(distance)
        self[.energy]?.state = String(energy)
        for key in [Entity.battery, .range, .energy] { self[key]?.updated = to }
        demoFlow(true, at: to)
    }

    private mutating func finishDemo(_ id: String, at now: Date, _ calendar: Calendar, _ clock: inout DemoChargeClock) {
        clock.slots.removeValue(forKey: id)
        guard var book = plans, let i = book.items.firstIndex(where: { $0.id == id }) else { return }
        let p = book.items[i].timing
        if p.once {
            book.items[i].timing.enabled = false
            book.received = now
            installPlans(book)
        } else {
            clock.slots[id] = demoSlot(p, now, calendar, initial: false)
        }
    }

    mutating func advanceDemo(to now: Date, calendar: Calendar = localCalendar) {
        guard isDemo, var clock = demoCharge, now > clock.at else { return }
        while clock.at < now {
            let edge = clock.nextEdge
            let at = min(now, edge ?? now)
            integrateDemo(clock.at, at)
            clock.at = at
            if edge != at { break }
            let starts = clock.slots.values.contains { $0.start == at }
            for (id, slot) in clock.slots where slot.end == at || (slot.start == at && slot.end == nil) {
                finishDemo(id, at: at, calendar, &clock)
            }
            if starts || !clock.slots.values.contains(where: { $0.active(at) }) { demoFlow(starts, at: at) }
        }
        demoCharge = clock
    }
    mutating func applyDemoCharge(_ action: PlanChange, now: Date, calendar: Calendar) {
        guard isDemo, action.row.timing.kind == .charging else { return }
        var clock = demoCharge ?? DemoChargeClock(at: now)
        let id = action.row.id
        let old = clock.slots.removeValue(forKey: id)
        let next = action.removes ? nil : demoSlot(action.row.timing, now, calendar, initial: true)
        clock.slots[id] = next
        if next != nil || old?.active(now) == true {
            demoFlow(clock.slots.values.contains { $0.active(now) }, at: now)
        }
        if let next, next.start <= now, next.end == nil { finishDemo(id, at: now, calendar, &clock) }
        demoCharge = clock
    }
    private mutating func adjustDemoPower(at now: Date, calendar: Calendar) {
        var clock = demoCharge ?? DemoChargeClock(at: now)
        var run = charging
        for row in plans?.items ?? [] where row.timing.first == nil && clock.slots[row.id]?.active(now) == false {
            let slot = demoSlot(row.timing, now, calendar, initial: true)
            clock.slots[row.id] = slot
            run = run || slot?.active(now) == true
        }
        demoCharge = clock
        demoFlow(run, at: now)
    }
}

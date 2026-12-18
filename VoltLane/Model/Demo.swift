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

    mutating func simulate(_ t: Ticket) {
        guard isDemo else { return }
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
                    self[.charging] = change(on ? "charging" : "stopped", self[.charging])
                    self[.power] = change(on ? "11" : "0", self[.power])
                    self[.current] = change(on ? "16" : "0", self[.current])
                    if on { self[.cableLock] = change("locked", self[.cableLock]) }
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
            }
        case .plan(let action):
            if var book = plans {
                book.apply(action)
                book.received = Date()
                installPlans(book)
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
    mutating func simulatePlug() {
        guard isDemo else { return }
        let on = !plugged
        self[.plugged]?.state = on ? "on" : "off"
        self[.start]?.state = on ? "on" : "off"
        self[.charging]?.state = on ? "charging" : "disconnected"
        self[.chargePort]?.state = on ? "open" : "closed"
        self[.power]?.state = on ? "11" : "0"
        self[.current]?.state = on ? "16" : "0"
        self[.cableLock]?.state = on ? "locked" : "unlocked"
    }
}

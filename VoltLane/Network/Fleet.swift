import Foundation

struct CarChoice: Identifiable, Equatable {
    let vin: String
    var name: String
    var status: String
    var checked = Date()
    var id: String { vin }
    var subtitle: String {
        let label =
            ["online": L("Online"), "asleep": L("Im Ruhemodus"), "offline": L("Offline")][status] ?? L("Status offen")
        return Fleet.model(vin) + " · " + Fleet.shortVIN(vin) + " · " + label
    }
}
enum Fleet {
    static func validate(_ token: SessionToken) throws {
        guard token.provider == .tesla, [Transport.europe, Transport.usa].contains(token.region),
            !token.access.isEmpty
        else { throw SnowError(L("Ungültige Tesla-Sitzung.")) }
    }
    static let models: [Character: String] = [
        "3": "Model 3", "Y": "Model Y", "S": "Model S", "X": "Model X", "C": "Cybertruck",
    ]
    static func model(_ vin: String) -> String {
        guard validVIN(vin), let code = vin.dropFirst(3).first else { return "Tesla" }
        return models[code] ?? "Tesla"
    }
    static func shortVIN(_ vin: String) -> String {
        guard validVIN(vin) else { return "–" }
        return L("FIN endet auf {0}", String(vin.suffix(4)))
    }
    static func validVIN(_ s: String) -> Bool {
        s.count == 17 && s.utf8.count == 17 && s.dropFirst(3).first.map { models[$0] != nil } == true
            && s.range(of: #"^[A-HJ-NPR-Z0-9]{17}$"#, options: .regularExpression) != nil
    }
    // Pre-2021 S/X do not support the virtual-key protocol. Do not
    // fall back to unsigned commands. Fleet grants and device pairing
    // are still required for every eligible vehicle.
    static func supportsKey(_ vin: String) -> Bool {
        guard validVIN(vin), let code = vin.dropFirst(3).first, let year = vin.dropFirst(9).first else {
            return false
        }
        return !"SX".contains(code) || "MNPRSTVWXY".contains(year)
    }
    static func vehicles(_ session: SessionToken) async throws -> [CarChoice] {
        try validate(session)
        let reply = try await Transport.json(session.region + "/api/1/vehicles", token: session.access)
        return try choices(reply["response"] as? [Fields] ?? [])
    }
    static func choices(_ rows: [Fields]) throws -> [CarChoice] {
        var seen = Set<String>()
        let cars = rows.compactMap { row -> CarChoice? in
            guard let vin = row["vin"] as? String, validVIN(vin), seen.insert(vin).inserted else { return nil }
            let raw = (row["display_name"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let name = raw.isEmpty ? model(vin) : String(raw.prefix(40))
            return CarChoice(vin: vin, name: name, status: row["state"] as? String ?? "")
        }
        guard !cars.isEmpty else {
            throw SnowError(L("Im Konto dieser Region ist kein freigegebener Tesla verfügbar."))
        }
        return cars
    }
    static func status(_ session: SessionToken) async throws -> CarChoice {
        try validate(session)
        guard validVIN(session.vin) else { throw SnowError(L("Wähle zuerst ein Fahrzeug.")) }
        let payload = try await Transport.json(
            session.region + "/api/1/vehicles/" + session.vin, token: session.access)
        guard let car = payload["response"] as? Fields, car["vin"] as? String == session.vin,
            let status = car["state"] as? String, ["asleep", "online", "offline"].contains(status)
        else {
            throw SnowError(L("Keine bestätigte Rückmeldung für dein Fahrzeug."))
        }
        return CarChoice(vin: session.vin, name: session.selectionName ?? model(session.vin), status: status)
    }
    static func data(
        _ session: SessionToken, cached: Bool, schedules: Bool = false, forControl: Bool = false,
        defaultFields: Bool = false
    ) async throws -> Telemetry {
        try validate(session)
        guard validVIN(session.vin) else { throw SnowError(L("Bitte zuerst einen Tesla auswählen.")) }
        guard !schedules || (session.location && !cached) else {
            throw SnowError(L("Die Zeitpläne brauchen einen Live-Abruf mit Standortfreigabe."))
        }
        // The entire list must be sent as ONE query value. A literal
        // semicolon can be treated as a second query parameter by a server.
        let location = session.location && !cached && !forControl
        let endpoints = "charge_state;climate_state;vehicle_state;drive_state"
            + (forControl || schedules ? "" : ";vehicle_config")
            + (location ? ";location_data" : "")
            + (schedules ? ";preconditioning_schedule_data;charge_schedule_data" : "")
        let path: String
        if cached {
            path = "vehicle_data_cached"
        } else if defaultFields && forControl && !schedules {
            path = "vehicle_data"
        } else {
            path = "vehicle_data?" + Transport.form(["endpoints": endpoints])
        }
        do {
            let reply = try await Transport.json(
                session.region + "/api/1/vehicles/" + session.vin + "/" + path, token: session.access)
            guard let row = reply["response"] as? Fields else {
                throw SnowError(L("Tesla hat keine Fahrzeugdaten geliefert."))
            }
            return try decode(
                row, expected: session.vin, cached: cached, location: location, schedules: schedules)
        } catch let error as SnowError where cached && (error.status == 412 || error.status == 404) {
            throw SnowError(error.status == 412 ? CachedRefresh.Failure.unsupported.hint
                            : CachedRefresh.Failure.noData.hint, status: error.status)
        }
    }
    static func decode(_ row: Fields, expected: String, cached: Bool, location: Bool, schedules: Bool = false) throws
        -> Telemetry
    {
        guard validVIN(expected), (row["vin"] as? String ?? expected) == expected,
            row["charge_state"] is Fields || row["vehicle_state"] is Fields || row["climate_state"] is Fields
        else { throw SnowError(L("Keine passenden Daten für das ausgewählte Auto.")) }
        var car = Telemetry(source: .tesla)
        car.snapshotOnly = cached
        car.carID = expected
        if !cached { car.bodyEvidence = BodyEvidence(expected,row["vehicle_config"] as? Fields) }
        car.carName = String((row["display_name"] as? String ?? "").prefix(40))
        car.connected = true
        car.lastContact = Date()
        let charge = row["charge_state"] as? Fields ?? [:]
        let hvac = row["climate_state"] as? Fields ?? [:]
        let body = row["vehicle_state"] as? Fields ?? [:]
        let drive = row["drive_state"] as? Fields ?? [:]
        car.winterReading = WinterReading(body)
        car.motionEvidence = MotionEvidence(drive)
        car.preconditioning = hvac["is_preconditioning"] as? Bool
        func add(_ key: Entity, _ value: String?, _ source: Fields, _ attrs: Fields = [:]) {
            guard let value, !value.isEmpty else { return }
            var time = Date.distantPast
            if let stamp = number(source["timestamp"]), stamp > 0, stamp < 4.2e12 {
                time = Date(timeIntervalSince1970: stamp > 1.0e11 ? stamp / 1000 : stamp)
            }
            car.deviceIDs[key] = expected
            car[key] = Reading(state: value, attributes: attrs, changed: time, updated: time)
        }
        func measure(_ key: Entity, _ source: Fields, _ field: String, _ unit: String, _ factor: Double = 1) {
            guard let n = number(source[field]) else { return }
            add(key, String(n * factor), source, ["unit_of_measurement": unit])
        }
        func flag(_ key: Entity, _ source: Fields, _ field: String, _ yes: String = "on", _ no: String = "off") {
            guard let enabled = source[field] as? Bool ?? number(source[field]).map({ $0 > 0 }) else { return }
            add(key, enabled ? yes : no, source)
        }
        if let status = row["state"] as? String, ["online", "asleep", "offline"].contains(status) {
            add(.online, status == "online" ? "on" : "off", row)
        }
        measure(.battery, charge, "battery_level", "%")
        measure(.range, charge, "battery_range", "mi")
        measure(.limit, charge, "charge_limit_soc", "%")
        measure(.power, charge, "charger_power", "kW")
        measure(.volts, charge, "charger_voltage", "V")
        measure(.current, charge, "charger_actual_current", "A")
        measure(.amps, charge, "charge_current_request", "A")
        measure(.rate, charge, "charge_rate", "mph")
        measure(.energy, charge, "charge_energy_added", "kWh")
        measure(.inside, hvac, "inside_temp", "°C")
        measure(.outside, hvac, "outside_temp", "°C")
        measure(.odometer, body, "odometer", "mi")
        let chargeStates = [
            "Charging": "charging", "Starting": "starting", "Stopped": "stopped", "Disconnected": "disconnected",
            "Complete": "complete", "NoPower": "no_power",
        ]
        if let raw = charge["charging_state"] as? String, let state = chargeStates[raw] {
            add(.charging, state, charge)
            if ["charging", "complete", "stopped", "no_power", "disconnected"].contains(state) {
                add(.start, state == "charging" ? "on" : "off", charge)
            }
            add(.plugged, state == "disconnected" ? "off" : "on", charge)
            if !cached, state == "charging", let minutes = number(charge["minutes_to_full_charge"]),
                (1...10080).contains(minutes)
            {
                add(.eta, ISO8601DateFormatter().string(from: Date().addingTimeInterval(minutes * 60)), charge)
            }
        }
        flag(.chargePort, charge, "charge_port_door_open", "open", "closed")
        if let latch = charge["charge_port_latch"] as? String, ["Engaged", "Disengaged"].contains(latch) {
            add(.cableLock, latch == "Engaged" ? "locked" : "unlocked", charge)
        }
        var temp: Fields = [:]
        if let n = number(hvac["driver_temp_setting"]) {
            temp["temperature"] = n
            if let other = number(hvac["passenger_temp_setting"]), (15...28).contains(other) {
                temp["passenger_temperature"] = other
            }
            temp["min_temp"] = max(15, number(hvac["min_avail_temp"]) ?? 15)
            temp["max_temp"] = min(28, number(hvac["max_avail_temp"]) ?? 28)
            temp["target_temp_step"] = 0.5
        }
        if let active = hvac["is_climate_on"] as? Bool { add(.climate, active ? "heat_cool" : "off", hvac, temp) }
        if let source = hvac["climate_keeper_mode"] as? String, let mode = ClimateChoice.keeper.normalize(source) {
            add(.keeper, mode, hvac, ["options": ClimateChoice.keeper.modes])
        }
        if let raw = hvac["cabin_overheat_protection"] as? String, let mode = ClimateChoice.overheat.normalize(raw) {
            let modes =
                (hvac["supports_fan_only_cabin_overheat_protection"] as? Bool == true || mode == "fan")
                ? ClimateChoice.overheat.modes : ["off", "on"]
            add(.overheat, mode, hvac, ["options": modes])
        }
        for wheel in Wheel.allCases {
            let tag = wheel.rawValue
            guard let pressure = number(body["tpms_pressure_" + tag]), (0...10).contains(pressure) else { continue }
            let urgent = body["tpms_hard_warning_" + tag] as? Bool == true
            let warning = urgent || body["tpms_soft_warning_" + tag] as? Bool == true
            let time = number(body["tpms_last_seen_pressure_time_" + tag]) ?? 0
            let stamp = Date(timeIntervalSince1970: time > 1.0e11 ? time / 1000 : time)
            let measured = time > 0 && stamp <= Date().addingTimeInterval(30) ? stamp : Date.distantPast
            add(wheel.key, String(pressure), body, ["unit_of_measurement": "bar", "warning": warning])
            car[wheel.key]?.updated = measured
        }
        flag(.defrost, hvac, "defrost_mode")
        for (k, name) in [
            (Entity.leftSeat, "seat_heater_left"), (.rightSeat, "seat_heater_right"),
            (.rearLeft, "seat_heater_rear_left"), (.rearCenter, "seat_heater_rear_center"),
            (.rearRight, "seat_heater_rear_right"),
            (.steering, "steering_wheel_heat_level"),
        ] {
            if let n = number(hvac[name]), (0...3).contains(n), n.rounded() == n {
                let options = ["off", "low", "medium", "high"]
                add(k, options[Int(n)], hvac, ["options": k == .steering ? ["off", "high"] : options])
            }
        }
        if car[.steering] == nil, let on = hvac["steering_wheel_heater"] as? Bool {
            add(.steering, on ? "high" : "off", hvac, ["options": ["off", "high"]])
        }
        flag(.autoLeft, hvac, "auto_seat_climate_left")
        flag(.autoRight, hvac, "auto_seat_climate_right")
        flag(.locked, body, "locked", "locked", "unlocked")
        flag(.sentry, body, "sentry_mode")
        flag(.presence, body, "is_user_present")
        flag(.frunk, body, "ft", "open", "closed")
        flag(.trunk, body, "rt", "open", "closed")
        for (k, name) in [
            (Entity.doorFL, "df"), (.doorFR, "pf"), (.doorRL, "dr"), (.doorRR, "pr"), (.winFL, "fd_window"),
            (.winFR, "fp_window"), (.winRL, "rd_window"), (.winRR, "rp_window"),
        ] { flag(k, body, name) }
        let windowReadings = [Entity.winFL, .winFR, .winRL, .winRR].compactMap { car.flag($0) }
        if windowReadings.count == 4 { add(.windows, windowReadings.contains(true) ? "open" : "closed", body) }
        for e: Entity in [.frunk, .trunk, .windows, .chargePort] {
            car[e]?.attributes["supported_features"] = (e == .frunk || e == .trunk) ? 1 : 3
        }
        car[.limit]?.attributes["min"] = max(50, number(charge["charge_limit_soc_min"]) ?? 50)
        car[.limit]?.attributes["max"] = min(100, number(charge["charge_limit_soc_max"]) ?? 100)
        car[.amps]?.attributes["min"] = 1
        car[.amps]?.attributes["max"] = min(48, number(charge["charge_current_request_max"]) ?? 0)
        // A vehicle can return an update without car_version (especially over
        // Bluetooth). Keep its measurement time and never infer an offer from
        // a public rollout or a version string alone.
        if let info = FirmwareReading.fields(body) {
            add(.software, info.state, body, info.attributes)
        }
        if let media = body["media_info"] as? Fields {
            var attrs: Fields = [:]
            if let track = media["now_playing_title"] as? String { attrs["media_title"] = String(track.prefix(120)) }
            if let artist = media["now_playing_artist"] as? String {
                attrs["media_artist"] = String(artist.prefix(120))
            }
            var features = 1 | 16 | 32 | 16384
            if let level = number(media["audio_volume"]), let highest = number(media["audio_volume_max"]),
                highest > 0, (0...highest).contains(level)
            {
                attrs["volume_level"] = level / highest
                features |= 4
            }
            attrs["supported_features"] = features
            let status = (media["audio_playback_status"] as? String ?? "").lowercased()
            if !status.isEmpty { add(.media, status, body, attrs) }
        }
        if location && !cached {
            let gps = row["location_data"] as? Fields ?? drive
            if let lat = number(gps["latitude"]), let lng = number(gps["longitude"]), abs(lat) <= 90, abs(lng) <= 180
            {
                add(.map, "known", gps, ["latitude": lat, "longitude": lng])
            }
            if let lat = number(drive["active_route_latitude"]), let lon = number(drive["active_route_longitude"]),
                abs(lat) <= 90, abs(lon) <= 180
            {
                add(.destination, "known", drive, ["latitude": lat, "longitude": lon])
            }
            measure(.tripDistance, drive, "active_route_miles_to_arrival", "mi")
            measure(.arrival, drive, "active_route_minutes_to_arrival", "min")
        }
        if !cached, row["vin"] as? String == expected, row["state"] as? String == "online",
            let time = car[.battery]?.updated, time != .distantPast, car.battery != nil
        {
            car.capturedAt = time
            if schedules && location {
                let book = FleetPlans.sections(row)
                if !book.available.isEmpty { car.installPlans(book) }
            }
            car[.online]?.updated = time
            add(.flash, "unknown", body)
            add(.honk, "unknown", body)
            if let stamp = number(drive["timestamp"]), stamp > 0, stamp < 4.2e12 {
                let measurement = Date(timeIntervalSince1970: stamp > 1.0e11 ? stamp / 1000 : stamp)
                car.driveSample = DriveSample(drive: drive, at: measurement)
                let shift = drive["shift_state"]
                car.driving = ["D", "R"].contains(shift as? String ?? "") || (number(drive["speed"]) ?? 0) > 0
                let parked = shift is NSNull || shift as? String == "P"
                let speedIsZero = drive["speed"] == nil || drive["speed"] is NSNull || number(drive["speed"]) == 0
                if parked && speedIsZero {
                    car.parkedAt = Date(timeIntervalSince1970: stamp > 1.0e11 ? stamp / 1000 : stamp)
                }
            }
            if body["remote_start_enabled"] as? Bool == true { add(.keyless, "unknown", body) }
            if location, body["homelink_nearby"] as? Bool == true, car[.map] != nil {
                add(.homeLink, "unknown", body)
            }
        }
        guard !car.values.isEmpty else { throw SnowError(L("Keine verwendbaren Fahrzeugdaten.")) }
        return car
    }
}
extension String {
    var nonBlank: String? { trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : self }
}

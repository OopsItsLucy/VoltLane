import Foundation

// Cloud tokens and the BLE monitor remain separate authorities. Only
// fresh fields from one authenticated driver link can form a local ticket.
extension Entity {
    var radioGroup: NearbyKind? {
        switch self {
        case .locked, .frunk, .trunk, .windows, .sentry, .honk, .flash: return .doors
        case .climate, .defrost, .keeper, .overheat, .leftSeat, .rightSeat, .rearLeft,
             .rearCenter, .rearRight, .steering, .autoLeft, .autoRight: return .climate
        case .limit, .amps, .chargePort, .start: return .charge
        case .media: return .media
        default: return nil
        }
    }
}

extension NearbyReadings {
    func commandSnapshot(for token: SessionToken, at now: Date) -> Telemetry? {
        func recent(_ kind: NearbyKind, within seconds: Double) -> NearbySample? {
            guard let s = samples[kind], s.car.carID == token.vin, s.car.owner == token.identity,
                  (-2..<seconds).contains(now.timeIntervalSince(s.time)) else { return nil }
            return s
        }
        guard let owner = token.identity, !owner.isEmpty, let latest,
              (-2..<7).contains(now.timeIntervalSince(latest)),
              samples.values.contains(where: {
                  $0.time == latest && $0.car.carID == token.vin && $0.car.owner == owner && $0.kind != .tires
              }) else { return nil }
        var result = Telemetry(source: .tesla)
        result.carID = token.vin
        result.owner = owner
        result.signedControl = true
        result.connected = true
        result.lastContact = min(now, latest)
        result.capturedAt = latest
        result[.online] = Reading(state:"on",changed:latest,updated:latest)
        result.deviceIDs[.online] = token.vin
        // No locations, cloud capabilities, administrative controls,
        // schedules or previously cached fields enter the action gate.
        for group in [NearbyKind.charge, .doors, .climate, .media] {
            guard let s = recent(group, within: group == .charge ? 11 : 8) else { continue }
            for (key, value) in s.car.values where !key.isButton && key != .online {
                guard s.car.deviceIDs[key] == token.vin, value.updated == s.time else { continue }
                result[key] = value
                result.deviceIDs[key] = token.vin
            }
            if group == .doors, let lock = s.car[.locked], lock.valid {
                for key in [Entity.flash, .honk] {
                    result[key] = Reading(state:"unknown",changed:lock.changed,updated:s.time)
                    result.deviceIDs[key] = token.vin
                }
            }
        }
        if let drive = recent(.drive, within: 5) {
            result.driving = drive.car.driving
            result.parkedAt = drive.explicitPark ? drive.time : nil
        }
        return result.values.keys.contains { $0.radioGroup != nil } ? result : nil
    }
}

enum RadioOutcome: Equatable {
    // Only this first case permits another transport. All other outcomes
    // are terminal, including a lost reply after the first command byte.
    case unavailable, cancelled, accepted, rejected, unknown
}

@MainActor extension Garage {
    var usingDriver: Bool {
        driverLink != nil && statusOptions.nearby == true && statusOptions.driverKey == true &&
        statusOptions.driverCommands == true && nearbyKey == .verified && nearLive &&
        !monitorPairing.inProgress && isFleet && readyForSigning && cachePlan.matches(fleetToken) &&
        statusOptions.owner == cachePlan.binding && fleetToken?.identity == vehicle.owner
    }
    var localGuard: SessionGuard? {
        guard usingDriver, foreground, let link = driverLink, let token = fleetToken,
              !connecting, !waiting, !setupRunning, !vehicle.afterSubmission,
              let fresh = nearbyReadings.commandSnapshot(for: token, at: Date()) else { return nil }
        return SessionGuard(vehicle: fresh, generation: epoch, canControl: true, directLink: link)
    }
    func hasLocalInput(_ key: Entity) -> Bool {
        key.radioGroup != nil && localGuard?.vehicle.hasControlInputs(key) == true
    }
    func canAdjust(_ key: Entity) -> Bool {
        guard !inFlight && !approvalBusy else { return false }
        if hasLocalInput(key) { return true }
        return actionsAvailable && (isDemo || vehicle.flag(.online) == true)
            && vehicle.deviceIDs[key] == vehicle.deviceIDs[.battery]
    }
    func preparePreferred(_ request: Request) throws -> Ticket {
        if request.target.radioGroup != nil, let gate = localGuard,
           gate.vehicle.hasCurrentReading(request.target) {
            // A fresh local safety refusal cannot be bypassed via Fleet.
            return try gate.prepare(request)
        }
        return try guardState.prepare(request)
    }
    func revalidate(_ t: Ticket, word: String) throws -> Ticket {
        try reviewStillValid(t)
        guard let link = t.radioLink else { return try guardState.validate(t, word: word) }
        guard link == driverLink, t.target.radioGroup != nil, let gate = localGuard else {
            throw SnowError(L("Status oder Verbindung geändert. Bitte nochmals prüfen."))
        }
        return try gate.validate(t, word: word)
    }

    func submitLocal(_ t: Ticket, word: String) async throws {
        guard !inFlight, sceneActive, foreground, let token = fleetToken, let gate = localGuard,
              t.radioLink != nil, t.target.radioGroup != nil else { throw CancellationError() }
        _ = try revalidate(t, word: word)
        let job = try TeslaJob.make(t, vehicle: gate.vehicle)
        let measurement = gate.vehicle[t.target]?.updated ?? .distantPast
        let originalPage = page
        inFlight = true
        defer { if epoch == t.nonce { inFlight = false } }
        let outcome: RadioOutcome
        #if LOCAL_VERIFICATION || (VOLTLANE_UI_TEST && targetEnvironment(simulator))
        guard let simulatedRadio else { throw CancellationError() }
        outcome = await simulatedRadio(t, job)
        #elseif os(iOS)
        outcome = await nearby.submit(t, word: word, job: job)
        #else
        throw CancellationError()
        #endif
        guard epoch == t.nonce, fleetToken?.vin == t.car, fleetToken?.identity == t.subject,
              foreground, !Task.isCancelled else { throw CancellationError() }
        if outcome == .accepted || outcome == .unknown || outcome == .rejected {
            // The last Fleet snapshot now predates a potential state change.
            // A radio disconnect must never revive its old toggle authority.
            controlEnabled = false
            validDevice = false
            vehicle.signedControl = false
        }
        switch outcome {
        case .unavailable:
            // A link may drop before a single command byte has left. Verify
            // the *same* intent against Tesla again; never flip a new state.
            guard sceneActive, originalPage == page else { throw CancellationError() }
            let fresh = try await freshFleetIntent(t, token:token, page:originalPage, word:word)
            inFlight = false
            try await submitToFleet(fresh, word:word)
            return
        case .cancelled: throw SnowError(L("Status oder Verbindung geändert. Bitte nochmals prüfen."))
        case .rejected:
            status = L("Das Auto hat die Aktion abgelehnt.")
            lastOutcome = status
            record(t.title + " · Bluetooth" + L(" · Abgelehnt"))
            throw SnowError(status)
        case .unknown:
            // A readback is fine, replaying over either transport is not.
            status = L("Ergebnis offen. Vor einer weiteren Aktion den Zustand am Auto oder live prüfen.")
            lastOutcome = status
            record(t.title + " · Bluetooth" + L(" · Ergebnis offen"))
            vehicle.afterSubmission = true
            throw SnowError(status)
        case .accepted:
            if t.target == .flash { flash &+= 1 }
            if t.target == .locked { lockFeedback &+= 1 }
            record(t.title + " · Bluetooth" + L(" · Bestätigt"))
        }
        // The radio scheduler has just moved this group to the front.
        // Hold the toggle only until a newer observation arrives.
        var observed = !t.measurable
        if t.measurable {
            for _ in 0..<18 {
                if let fresh = localGuard?.vehicle,
                   (fresh[t.target]?.updated ?? .distantPast) > measurement,
                   t.observed(in: fresh) { observed = true; break }
                guard t.radioLink == driverLink, epoch == t.nonce, foreground else { break }
                try await Task.sleep(for: .milliseconds(130))
            }
        }
        guard epoch == t.nonce, !Task.isCancelled else { return }
        status = observed ? t.title + " · Bluetooth" + L(" · Bestätigt") :
            L("Befehl bestätigt. Prüfe Fahrzeugstand …")
        lastOutcome = status
        if !observed && !nearLive { vehicle.afterSubmission = true }
    }

    private func freshFleetIntent(_ prior: Ticket, token: SessionToken, page originalPage: Module,
                                  word: String) async throws -> Ticket {
        func checkContext() throws {
            guard !Task.isCancelled, epoch == prior.nonce, page == originalPage,
                  (0..<60).contains(Date().timeIntervalSince(prior.prepared)), sceneActive, foreground, inFlight,
                  readyForSigning, !monitorPairing.inProgress, token.vin == fleetToken?.vin,
                  token.identity == fleetToken?.identity, token.keyFingerprint == fleetToken?.keyFingerprint
            else { throw CancellationError() }
        }
        try checkContext()
        let current = try await activeToken(token, epoch:prior.nonce)
        try checkContext()
        let choice = try await Fleet.status(current)
        try checkContext()
        guard choice.status == "online" else {
            if choice.status == "asleep" { showSleeping(current,checked:choice.checked) }
            else if choice.status == "offline" { setOffline(choice,token:current) }
            throw SnowError(L("Keine bestätigte Rückmeldung für dein Fahrzeug."))
        }
        var car = try await Fleet.data(current,cached:false,forControl:true)
        try checkContext()
        guard car.carID == prior.car, car.isFresh, car.flag(.online) == true else {
            throw SnowError(L("Keine bestätigte Rückmeldung für dein Fahrzeug."))
        }
        car.carName = car.carName.isEmpty ? (token.selectionName ?? Fleet.model(token.vin)) : car.carName
        car.owner = prior.subject
        car.signedControl = true
        car.admin = false
        vehicle = car
        noteLiveReading()
        shareDisplay(car, for:current)
        validDevice = true
        controlEnabled = true
        let fresh = try guardState.prepare(prior.request)
        guard prior.car == fresh.car && prior.subject == fresh.subject && fresh.state == prior.state &&
                fresh.service == prior.service && fresh.typeMatches(prior) &&
                NSDictionary(dictionary: prior.args).isEqual(to: fresh.args) else {
            throw SnowError(L("Status oder Verbindung geändert. Bitte nochmals prüfen."))
        }
        return try guardState.validate(fresh, word:word)
    }
}

private extension Ticket {
    func typeMatches(_ original: Ticket) -> Bool {
        target == original.target && title == original.title && explanation == original.explanation &&
            checkWord == original.checkWord && authenticate == original.authenticate &&
            needsReview == original.needsReview
    }
}

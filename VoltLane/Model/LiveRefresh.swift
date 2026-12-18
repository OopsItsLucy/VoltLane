import Foundation

enum LiveCadence: String, Codable, CaseIterable {
    case manual, minute, half
    var seconds: TimeInterval? {
        switch self { case .manual: nil; case .minute: 60; case .half: 30 }
    }
    var label: String {
        switch self { case .manual: L("Aus"); case .minute: L("Einmal"); case .half: "30 s" }
    }
}

// Compare new data to the explicit intent, not just to the timestamp of a
// response or a positive command ACK. An absent value is never a success.
extension Ticket {
    var measurable: Bool {
        switch request {
        case .change(let key): !key.isButton
        case .previous, .next: false
        default: true
        }
    }
    func observed(in car: Telemetry) -> Bool {
        guard car.carID == self.car, car.owner == subject, car.hasCurrentReading(target),
              let stateNow = car[target], stateNow.updated >= changed else { return false }
        func close(_ a: Double?, _ b: Double) -> Bool {
            guard let a else { return false }
            return abs(a - b) < 0.01
        }
        switch request {
        case .change:
            switch service {
            case "turn_on", "lock", "open_cover": return car.flag(target) == true
            case "turn_off", "unlock", "close_cover": return car.flag(target) == false
            default: return false
            }
        case .setLevel(_, let value): return stateNow.state == value
        case .adjust(_, let value): return close(car.adjuster(target)?.value, value)
        case .installFirmware(let version):
            guard let update = FirmwareReading(car,now:Date()), !update.cached, update.time > changed else { return false }
            return update.installed == version ||
                (update.offered == version && [.scheduled,.installing].contains(update.phase))
        case .temperatures(let l, let r):
            return close(car.adjuster(.climate)?.value, l)
                && close(number(stateNow.attributes["passenger_temperature"]), r)
        case .play: return stateNow.state == (service == "media_play" ? "playing" : "paused")
        case .plan(let change):
            guard let plans = car.plans, plans.available.contains(change.row.timing.kind) else { return false }
            let item = plans.items.first { $0.id == change.row.id }
            return change.removes ? item == nil : change.row.matchesReadback(item)
        case .previous, .next: return false
        }
    }
}

@MainActor extension Garage {
    static let quietAfter: TimeInterval = 60
    var cadenceText: String {
        if liveWindow(at: lastClock) && nextPresenceCheck <= lastClock { return cachePlan.cadence.label }
        return L("Bereit")
    }

    // Available only on the two opted-in personal installs. Never enabled by
    // opening a link, re-signing in or selecting a different vehicle.
    #if VOLTLANE_PERSONAL_UPDATE
    func applyLocalLiveChoice() {
        let marker = "sf.fleet.localLive.build12"
        guard CommandLine.arguments.contains("--voltlane-live30"), !defaults.bool(forKey: marker),
              isFleet, cachePlan.matches(fleetToken) else { return }
        cachePlan.live = .half
        saveRefresh()
        defaults.set(true, forKey: marker)
    }
    #endif

    func selectLive(_ cadence: LiveCadence) {
        guard isFleet, cachePlan.matches(fleetToken), !networkBusy else { return }
        stopAutomaticRead()
        cachePlan.live = cadence
        saveRefresh()
        if cadence != .manual { beginLiveMinute() }
        refreshIfDue()
    }

    // Only the start of a session, an explicit request to resume live data,
    // a wake or a dispatched command can open this window. UI activity,
    // lifecycle changes, readbacks and incoming readings never extend it.
    func beginLiveMinute(now: Date = Date()) {
        liveWindowStart = now
        lastClock = now
    }

    func resumeLive() {
        guard canRefresh, !networkBusy, cachePlan.cadence != .manual else { return }
        beginLiveMinute()
        refreshIfDue()
    }

    func resetLiveSession() {
        stopAutomaticRead()
        liveWindowStart = Date()
        offlineObservation = nil
        nextPresenceCheck = .distantPast
        lastOutcome = ""
        needsReadback = false
        readbackTicket = nil
        checkingResult = false
        useStandardData = false
    }

    func stopAutomaticRead() {
        guard automaticRead || automaticCache else { return }
        if automaticCache { connecting = false }
        automaticCache = false
        connectionWork?.cancel()
        connectionWork = nil
        automaticRead = false
        epoch = UUID()
    }

    // On relaunch give an already paired radio one short head start. This
    // never applies to a manual refresh, an explicit action or its readback.
    func preferNearbyOnActivation(at now: Date = Date()) {
        radioFirstUntil = .distantPast
        guard statusOptions.nearby == true, !nearLive,
              statusOptions.owner == cachePlan.binding, cachePlan.matches(fleetToken),
              nearbyHistory?.lastRead != nil || statusOptions.driverKey != nil else { return }
        radioFirstUntil = now.addingTimeInterval(6)
    }
    func preferNearby(at now: Date) -> Bool {
        guard statusOptions.nearby == true, (0...6).contains(radioFirstUntil.timeIntervalSince(now)) else { return false }
        switch nearbyPhase {
        case .scanning, .connecting, .checking, .authorizing, .reading, .off: return now < radioFirstUntil
        default: return false
        }
    }

    func restingForSleep(at now: Date) -> Bool {
        let age = now.timeIntervalSince(liveWindowStart)
        return age < 0 || age >= Self.quietAfter
    }

    var canRefresh: Bool {
        foreground && sceneActive && isFleet && !welcome && !planSaving && !pairingSheetOpen && overlay == nil &&
            fleetToken?.vin == vehicle.carID && fleetToken?.identity == vehicle.owner && cachePlan.matches(fleetToken)
    }

    func liveWindow(at now: Date) -> Bool {
        !nearLive && canRefresh && page != .planner && cachePlan.cadence != .manual
            && !restingForSleep(at: now)
    }

    var nextLiveDue: Date {
        guard let interval = cachePlan.cadence.seconds else { return .distantFuture }
        return max(nextPresenceCheck, nextAllowedFetch, cachePlan.retryAfter ?? .distantPast,
                   (cachePlan.liveAttempt ?? .distantPast).addingTimeInterval(interval))
    }

    func refreshIfDue(at now: Date = Date()) {
        guard !networkBusy, !automaticRead, !monitorPairing.inProgress, canRefresh,
              needsReadback || (!nearLive && !preferNearby(at: now)) else { return }
        if needsReadback && restingForSleep(at: now) {
            // A suspended app may come back hours after a command. Never
            // turn that into a delayed live call when the car has gone idle.
            needsReadback = false
            readbackTicket = nil
            vehicle.afterSubmission = false
        }
        if needsReadback {
            guard now >= (cachePlan.retryAfter ?? .distantPast) else { return }
            startReading(afterAction: true)
        } else if liveWindow(at: now), now >= nextLiveDue {
            startReading(afterAction: false)
        } else { maybeReadCache() }
    }

    func noteLiveReading(at now: Date = Date()) {
        offlineObservation = nil
        nextPresenceCheck = .distantPast
        guard cachePlan.matches(fleetToken) else { return }
        cachePlan.liveAttempt = now
        if vehicle.isFresh { cachePlan.liveSuccess = now }
        if cachePlan.failure == .throttle { cachePlan.failure = nil }
        if cachePlan.cadence != .manual || cachePlan.enabled { saveRefresh() }
    }

    func setOffline(_ server: CarChoice, token: SessionToken) {
        guard token.vin == vehicle.carID, token.identity == vehicle.owner,
              let observation = OfflineObservation(server, token: token),
              observation.matches(fleetToken, within: 90) else { return }
        setOffline()
        offlineObservation = observation
    }

    // Transport errors revoke controls but can never grant a wake attempt.
    func setOffline() {
        offlineObservation = nil
        controlEnabled = false
        validDevice = false
        vehicle.signedControl = false
        vehicle.connected = false
        vehicle[.online] = nil
        vehicle[.wake] = nil
        nextPresenceCheck = Date().addingTimeInterval(CachedRefresh.interval)
        status = L("Fahrzeug offline. Letzte Daten im Tesla-Speicher prüfen.")
    }

    func liveFailure(_ code: Int?) {
        guard cachePlan.matches(fleetToken) else { return }
        switch code {
        case 400, 401, 403, 429:
            cachePlan.recordFailure(code, now: Date())
            if code == 429 { nextAllowedFetch = cachePlan.retryAfter ?? .distantPast }
        case 408, 404, 412:
            nextPresenceCheck = Date().addingTimeInterval(CachedRefresh.interval)
        default:
            nextPresenceCheck = Date().addingTimeInterval(60)
        }
        saveRefresh()
    }

    func readBack(_ ticket: Ticket?) {
        guard isFleet else { return }
        needsReadback = true
        readbackTicket = ticket
        refreshIfDue()
    }

    private func startReading(afterAction: Bool) {
        guard let original = fleetToken, !networkBusy, !automaticRead, canRefresh else { return }
        let ticket = afterAction ? readbackTicket : nil
        if let ticket, ticket.car != original.vin || ticket.subject != original.identity {
            resetLiveSession()
            return
        }
        let id = UUID()
        epoch = id
        cachePlan.liveAttempt = Date()
        saveRefresh()
        if afterAction {
            checkingResult = true
            needsReadback = false
            connecting = true
            status = L("Prüfe Fahrzeugstand …")
        } else {
            // Periodic reads can be preempted by a tap, without redrawing
            // the entire panel as a spinner every thirty seconds.
            automaticRead = true
        }
        connectionWork = Task { [weak self] in
            guard let self else { return }
            defer {
                if self.epoch == id {
                    self.connectionWork = nil
                    self.automaticRead = false
                    self.connecting = false
                    self.checkingResult = false
                    if afterAction && !self.needsReadback { self.readbackTicket = nil }
                }
            }
            do {
                let token = try await self.activeToken(original, epoch: id)
                for attempt in 0...1 {
                    try self.validateRead(id: id, afterAction: afterAction)
                    let state = try await Fleet.status(token)
                    try self.validateRead(id: id, afterAction: afterAction)
                    guard state.status == "online" else {
                        if state.status == "asleep" { self.showSleeping(token, checked: state.checked) }
                        else { self.setOffline(state, token: token) }
                        if ticket != nil { self.unconfirmed() }
                        if !afterAction { self.fetchCacheAfterSleep(id: id) }
                        return
                    }
                    self.offlineObservation = nil
                    let plans = afterAction && ticket?.target == .plans && token.location
                    self.cachePlan.lastAttempt = Date()
                    self.saveRefresh()
                    let car = try await Fleet.data(token, cached: false, schedules: plans,
                                                   forControl: !plans, defaultFields: self.useStandardData && !plans)
                    try self.validateRead(id: id, afterAction: afterAction)
                    guard car.carID == token.vin, !car.snapshotOnly else { throw CancellationError() }
                    self.installReading(car, token: token)
                    guard let ticket else { return }
                    if !ticket.measurable || ticket.observed(in: self.vehicle) {
                        self.lastOutcome = ticket.title + L(" · Bestätigt")
                        self.announce(self.lastOutcome, "checkmark.circle")
                        return
                    }
                    // One bounded, GET-only follow-up when the car has not
                    // caught up with its ACK. Never repeat the original POST.
                    if attempt == 1 { self.unconfirmed(); return }
                    self.status = L("Warte auf den neuen Fahrzeugstand …")
                    #if !LOCAL_VERIFICATION
                    try await Task.sleep(for: .seconds(2))
                    #endif
                }
            } catch is CancellationError {
                if self.epoch == id && afterAction { self.needsReadback = true }
            } catch {
                guard self.epoch == id, !Task.isCancelled else { return }
                self.offlineObservation = nil
                self.liveFailure((error as? SnowError)?.status)
                self.status = self.message(error)
                if afterAction {
                    self.controlEnabled = false
                    self.validDevice = false
                    self.vehicle.signedControl = false
                    if ticket != nil { self.unconfirmed() }
                } else if [400, 401, 403, 408, 429].contains((error as? SnowError)?.status ?? 0) {
                    self.setOffline()
                    self.status = self.message(error)
                }
            }
        }
    }

    private func validateRead(id: UUID, afterAction: Bool) throws {
        guard !Task.isCancelled, epoch == id, canRefresh,
              afterAction ? checkingResult && !restingForSleep(at: Date()) : automaticRead && liveWindow(at: Date()) else {
            throw CancellationError()
        }
    }

    private func fetchCacheAfterSleep(id: UUID) {
        // A sleeping vehicle is not contacted. Check the cloud at the existing
        // five-minute cadence, also when the first server status was offline.
        guard epoch == id, cachePlan.enabled, checkIsDue(at: Date()) else { return }
        automaticRead = false
        fetch(.scheduledCache)
    }

    private func unconfirmed() {
        lastOutcome = L("Befehl bestätigt. Der neue Zustand ist noch offen.")
        announce(lastOutcome, "clock")
    }

    func installReading(_ response: Telemetry, token: SessionToken) {
        var car = response
        car.owner = token.identity ?? ""
        if car.carName.isEmpty { car.carName = token.selectionName ?? Fleet.model(token.vin) }
        let valid = readyForSigning && car.isFresh && car.flag(.online) == true
        car.signedControl = valid
        car.admin = valid && (car[.keyless] != nil || car[.homeLink] != nil)
        vehicle = car
        shareDisplay(car, for: token)
        validDevice = valid
        controlEnabled = valid
        if !car.admin { extraControls = false }
        addDirectReport()
        rememberVehicle()
        noteLiveReading()
        if !car.isFresh { status = L("Tesla meldet keinen frischen Fahrzeugstand. Die Steuerung bleibt gesperrt.") }
        else if car.partialLive { status = L("Tesla hat nur einen Teil der Live-Daten geliefert.") }
        else { status = L("Live · ") + timeLabel(car.capturedAt) }
    }
}

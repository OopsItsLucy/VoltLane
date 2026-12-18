import Foundation

// A server-reported offline car may have no reception. Never equate it
// with confirmed sleep or infer it from a timeout, cache or network error.
// This short-lived record grants no access to locks, climate or other commands.
struct OfflineObservation: Equatable {
    let checked: Date
    let car: String
    let owner: String
    let key: String?

    init?(_ choice: CarChoice, token: SessionToken) {
        guard choice.status == "offline", token.provider == .tesla,
              choice.vin == token.vin, Fleet.validVIN(token.vin),
              let owner = token.identity, !owner.isEmpty else { return nil }
        checked = choice.checked
        car = choice.vin
        self.owner = owner
        key = token.keyFingerprint
    }

    func matches(_ token: SessionToken?, within interval: TimeInterval, at now: Date = Date()) -> Bool {
        guard let token, token.provider == .tesla, token.vin == car, token.identity == owner,
              token.keyFingerprint == key else { return false }
        return (0..<interval).contains(now.timeIntervalSince(checked))
    }
}

// Read-only connection and switch intent are distinct. A wake is possible
// only after a human tap on one of two explicitly named sleep/offline prompts.
struct ControlPreparation: Identifiable {
    enum Step: Equatable {
        case checking, asleep, offline, waking, waiting, live
        case failed(String)
        case incomplete(String)
    }
    let id: UUID
    let car: String
    let owner: String
    let key: String
    let page: Module
    let requested: Entity?
    let previous: Bool?
    var step: Step
    var offlineProof: OfflineObservation?
    var wakeRequested = false
    var defaultFields = false
    var started = Date()
    // Keep the draft in its sheet while checking the car. A schedule read
    // does not authorise a write and is never a generic toggle.
    var editor: UUID?
    var installOffer: String?
    var readsPlans: Bool { requested == .plans }
    func presented(in overlay: Overlay?) -> Bool {
        if let editor {
            guard readsPlans, case .plan(let sheet) = overlay else { return false }
            return sheet.id == editor && sheet.source == .tesla
        }
        return overlay == .connectCar(id)
    }

    var pendingAction: String? {
        guard let requested, let previous else { return nil }
        switch requested {
        case .locked: return previous ? L("Türen entriegeln") : L("Fahrzeug verriegeln")
        case .climate: return previous ? L("Klima ausschalten") : L("Klima einschalten")
        case .start: return previous ? L("Laden stoppen") : L("Laden starten")
        case .chargePort: return previous ? L("{0} schließen", L("Ladeklappe")) : L("{0} öffnen", L("Ladeklappe"))
        case .windows: return previous ? L("{0} schließen", L("Fenster")) : L("Fenster lüften")
        case .sentry: return previous ? L("{0} ausschalten", L("Wächtermodus")) : L("{0} einschalten", L("Wächtermodus"))
        case .defrost: return previous ? L("{0} ausschalten", L("Enteisen")) : L("{0} einschalten", L("Enteisen"))
        default: return nil
        }
    }
}

extension Telemetry {
    var partialLive: Bool {
        isFresh && !isDemo && (flag(.locked) == nil || flag(.climate) == nil || flag(.doorFL) == nil)
    }

    func hasCurrentReading(_ key: Entity, now: Date = Date()) -> Bool {
        guard isFresh, let reading = self[key], deviceIDs[key] == carID,
              reading.valid || (key.isButton && reading.state == "unknown") else { return false }
        return (-20..<90).contains(now.timeIntervalSince(reading.updated))
    }
    func hasControlInputs(_ key: Entity) -> Bool {
        hasCurrentReading(key) && (!key.requiresPark || parkConfirmed)
    }
    var parkConfirmed: Bool {
        guard isFresh, let parkedAt else { return false }
        return (-20..<90).contains(Date().timeIntervalSince(parkedAt))
    }
}

@MainActor extension Garage {
    var reportedOffline: Bool {
        isFleet && offlineObservation?.matches(fleetToken, within: CachedRefresh.interval) == true
    }
    var recentOffline: Bool {
        isFleet && offlineObservation?.matches(fleetToken, within: 90) == true
    }
    var wakeLabel: String {
        reportedOffline ? L("Weckversuch") : L("Aufwecken")
    }

    private func mayRequestWake(_ job: ControlPreparation) -> Bool {
        guard !job.wakeRequested, readyForSigning, sceneActive, foreground, epoch == job.id,
              preparation?.id == job.id, preparation?.wakeRequested == false else { return false }
        switch job.step {
        case .asleep:
            return vehicle.recentSleep && canArmControl
        case .offline:
            guard let proof = job.offlineProof, offlineObservation == proof,
                  preparation?.offlineProof == proof, proof.matches(fleetToken, within: 90),
                  proof.key == job.key, proof.car == job.car, proof.owner == job.owner,
                  !vehicle.isFresh, !vehicle.recentSleep else { return false }
            return true
        default: return false
        }
    }

    var canUsePanel: Bool {
        guard !isDemo else { return true }
        guard canArmControl, vehicle.isFresh, !vehicle.recentSleep else { return false }
        switch page {
        case .control: return vehicle.hasControlInputs(.locked)
        case .climate: return vehicle.hasControlInputs(.climate)
        case .energy: return vehicle.hasCurrentReading(.limit) || vehicle.hasCurrentReading(.start)
        case .media: return vehicle.hasCurrentReading(.media)
        case .safety: return vehicle.hasControlInputs(.sentry)
        default: return !vehicle.partialLive
        }
    }

    func useControl(_ key: Entity, desired: Bool? = nil) {
        if let desired, (hasLocalInput(key) && localGuard?.vehicle.flag(key) == desired) ||
            (!hasLocalInput(key) && !requiresFleetCheck && vehicle.hasCurrentReading(key) && vehicle.flag(key) == desired) {
            announce(L("Der gewünschte Zustand ist bereits erreicht."), "checkmark.circle")
            return
        }
        let request = Request.change(key)
        if can(request) || isDemo { self.request(request); return }
        guard isFleet else { go(.connections); return }
        if key == .wake { beginPreparation(); return }
        // A current, known obstacle (cable plugged in, unsafe mode, etc.)
        // cannot be fixed by retrying a network request.
        if (key.radioGroup != nil && localGuard?.vehicle.hasCurrentReading(key) == true)
            || (controlEnabled && canArmControl && vehicle.hasControlInputs(key)) {
            self.request(request)
            return
        }
        beginPreparation(for: key, desired: desired)
    }

    func beginPreparation(for requested: Entity? = nil, desired: Bool? = nil, editor: UUID? = nil) {
        guard !networkBusy, foreground, sceneActive, !planSaving, isFleet else { return }
        if let editor {
            guard requested == .plans, case .plan(let sheet) = overlay, sheet.id == editor,
                  sheet.source == .tesla else { return }
        } else if overlay != nil { return }
        guard requested != .plans || (fleetToken?.location == true && page == .planner) else { return }
        stopAutomaticRead()
        guard readyForSigning, let token = fleetToken, let key = token.keyFingerprint, let owner = token.identity,
              vehicle.owner == owner, vehicle.carID == token.vin else {
            go(.connections)
            announce(L("Die Steuerung braucht deine Tesla-Freigabe und den passenden Fahrzeugschlüssel."), "key")
            return
        }
        let id = UUID()
        epoch = id
        let sleep = !nearLive && vehicle.recentSleep && validDevice && vehicle.signedControl
        let offline = !nearLive && recentOffline && !sleep
        let target = requested == .wake ? nil : requested
        let current = target != .plans && target != .software && canUsePanel && !vehicle.afterSubmission
            && (target.map { vehicle.hasControlInputs($0) } ?? true)
        let offer = target == .software ? installCandidate : nil
        if target == .software && (page != .software || offer == nil) { return }
        let job = ControlPreparation(
            id: id, car: token.vin, owner: owner, key: key, page: page, requested: target,
            previous: desired.map { !$0 } ?? target.flatMap { visibleCar.flag($0) }, step: sleep ? .asleep : offline ? .offline : .checking,
            offlineProof: offline ? offlineObservation : nil, defaultFields: target == .plans || useStandardData,
            editor: editor, installOffer:offer)
        preparation = job
        if editor == nil { overlay = .connectCar(id) }
        if current {
            acceptControlReading(vehicle, token: token, job: job)
        } else if !sleep && !offline { advancePreparation(id) }
    }

    func cancelPreparation(_ id: UUID) {
        guard let job = preparation, job.id == id else { return }
        preparationWork?.cancel()
        preparationWork = nil
        preparation = nil
        if overlay == .connectCar(id) { overlay = nil }
        if epoch == id { epoch = UUID() }
        if job.wakeRequested {
            vehicle.afterSubmission = true
            controlEnabled = false
            validDevice = false
            vehicle.signedControl = false
            status = L("Aufwecken angefragt. Bitte prüfe den Fahrzeugstatus.")
        }
    }

    private func sameConnection(_ job: ControlPreparation) throws {
        guard !Task.isCancelled, foreground, sceneActive, isFleet, !inFlight, !connecting, !approvalBusy, !waiting,
            page == job.page, epoch == job.id, preparation?.id == job.id, job.presented(in: overlay),
            !job.readsPlans || fleetToken?.location == true,
            readyForSigning, let token = fleetToken, token.vin == job.car, token.identity == job.owner,
            token.keyFingerprint == job.key, vehicle.carID == job.car, vehicle.owner == job.owner
        else { throw CancellationError() }
    }

    func advancePreparation(_ id: UUID) {
        guard let job = preparation, job.id == id, job.presented(in: overlay),
              preparationWork == nil, let original = fleetToken else { return }
        switch job.step {
        case .checking, .asleep, .offline: break
        case .incomplete where !job.defaultFields: preparation?.defaultFields = true
        default: return
        }
        guard (try? sameConnection(job)) != nil else { cancelPreparation(id); return }
        let manualLimit = nextAllowedFetch.timeIntervalSinceNow > 10 ? nextAllowedFetch : .distantPast
        let blockedUntil = max(manualLimit, cachePlan.retryAfter ?? .distantPast)
        if blockedUntil > Date() {
            preparation?.step = .failed(L("Nächster Abruf in {0} s.", max(1, Int(ceil(blockedUntil.timeIntervalSinceNow)))))
            return
        }
        let wake = job.step == .asleep || job.step == .offline
        guard job.started.timeIntervalSinceNow > -120 else {
            preparation?.step = .failed(L("Status oder Verbindung geändert. Bitte nochmals prüfen."))
            return
        }
        // Confirmations expire. Do not silently use an expired wake approval
        // or treat "offline" and a cached state as a confirmed sleeping car.
        guard !wake || mayRequestWake(job) else {
            preparation?.step = .failed(L("Status oder Verbindung geändert. Bitte nochmals prüfen."))
            return
        }
        preparation?.step = wake ? .waking : .checking
        preparationWork = Task { [weak self] in
            guard let self else { return }
            defer { if self.preparation?.id == id { self.preparationWork = nil } }
            do {
                try self.sameConnection(job)
                let token = try await self.activeToken(original, epoch: id)
                try self.sameConnection(job)
                if wake {
                    try await self.wakeOnce(job, token: token)
                } else {
                    let result = try await Fleet.status(token)
                    try self.sameConnection(job)
                    switch result.status {
                    case "asleep":
                        guard !job.wakeRequested else {
                            throw SnowError(L("Das Fahrzeug ist noch nicht bestätigt online. Bitte später den Status prüfen."))
                        }
                        self.controlEnabled = false
                        self.showSleeping(token, checked: result.checked)
                        guard self.vehicle.recentSleep else { throw SnowError(L("Keine bestätigte Rückmeldung für dein Fahrzeug.")) }
                        self.preparation?.step = .asleep
                        return
                    case "offline":
                        self.setOffline(result, token: token)
                        guard !job.wakeRequested, self.recentOffline, let proof = self.offlineObservation else {
                            throw SnowError(L("Keine Verbindung nach dem Weckversuch. Es wurde keine weitere Aktion gesendet."))
                        }
                        self.preparation?.offlineProof = proof
                        self.preparation?.step = .offline
                        return
                    case "online": self.offlineObservation = nil
                    default: throw SnowError(L("Keine bestätigte Rückmeldung für dein Fahrzeug."))
                    }
                }
                try self.sameConnection(job)
                self.preparation?.step = .live
                self.cachePlan.lastAttempt = Date()
                if self.cachePlan.enabled { self.saveRefresh() }
                let car = try await Fleet.data(
                    token, cached: false, schedules: job.readsPlans, forControl: !job.readsPlans,
                    defaultFields: !job.readsPlans && self.preparation?.defaultFields == true)
                try self.sameConnection(job)
                self.acceptControlReading(car, token: token, job: job)
            } catch is CancellationError {
                self.cancelPreparation(id)
            } catch {
                guard self.preparation?.id == id, self.epoch == id else { return }
                self.controlEnabled = false
                self.validDevice = false
                self.vehicle.signedControl = false
                self.liveFailure((error as? SnowError)?.status)
                if self.preparation?.wakeRequested == true {
                    self.nextPresenceCheck = max(self.nextPresenceCheck, Date().addingTimeInterval(CachedRefresh.interval))
                }
                let detail = self.message(error)
                self.status = detail
                self.preparation?.step = .failed(detail)
            }
        }
    }

    private func wakeOnce(_ job: ControlPreparation, token: SessionToken) async throws {
        try sameConnection(job)
        guard preparation?.step == .waking, mayRequestWake(job) else { throw CancellationError() }
        if job.step == .asleep {
            // Revalidate the sleep ticket both before and after renewal.
            controlEnabled = true
            defer { controlEnabled = false }
            let confirmation = try guardState.prepare(.change(.wake))
            let verified = try guardState.validate(confirmation, word: "")
            guard verified.car == job.car, verified.subject == job.owner, verified.target == .wake else {
                throw CancellationError()
            }
        } else {
            // Offline has its own short-lived, verified proof. No synthetic
            // sleep reading, command ticket or generic control permission.
            guard job.step == .offline, let proof = job.offlineProof, proof.matches(token, within: 90),
                  token.scopeCommands == true, token.keyFingerprint == signingID else {
                throw CancellationError()
            }
        }
        controlEnabled = false
        offlineObservation = nil
        preparation?.wakeRequested = true
        beginLiveMinute()
        let answer = try await SignedCommand.wake(token)
        try sameConnection(job)
        if answer == .online { return }
        preparation?.step = .waiting
        let until = ContinuousClock.now.advanced(by: .seconds(75))
        for seconds in [5, 10, 15, 15, 15] {
            #if LOCAL_VERIFICATION
            if let simulatedWakeDelay { try await simulatedWakeDelay(seconds) }
            else { throw CancellationError() }
            #else
            try await Task.sleep(for: .seconds(seconds))
            #endif
            try sameConnection(job)
            guard ContinuousClock.now < until else { break }
            let check = try await Fleet.status(token)
            try sameConnection(job)
            if check.status == "online" { return }
        }
        throw SnowError(L("Keine Verbindung nach dem Weckversuch. Es wurde keine weitere Aktion gesendet."))
    }

    private func acceptControlReading(_ reading: Telemetry, token: SessionToken, job: ControlPreparation) {
        guard reading.carID == job.car, !reading.snapshotOnly else { cancelPreparation(job.id); return }
        var car = reading
        if car.carName.isEmpty { car.carName = token.selectionName ?? Fleet.model(token.vin) }
        car.owner = job.owner
        vehicle = car
        shareDisplay(car, for: token)
        noteLiveReading()
        controlEnabled = false
        extraControls = false
        validDevice = readyForSigning && vehicle.isFresh && vehicle.flag(.online) == true
        vehicle.signedControl = validDevice
        vehicle.admin = validDevice && (vehicle[.keyless] != nil || vehicle[.homeLink] != nil)
        addDirectReport()
        rememberVehicle()
        let panelInputs: [Module: Entity] = [.climate: .climate, .control: .locked, .safety: .sentry, .media: .media]
        let key = job.requested ?? panelInputs[job.page]
        let problem: String?
        if !validDevice {
            problem = L("Tesla meldet keinen frischen Fahrzeugstand. Die Steuerung bleibt gesperrt.")
        } else if let key, !vehicle.hasCurrentReading(key) {
            switch key {
            case .plans: problem = L("Keine lesbaren Zeitpläne erhalten. Die Auto-Pläne bleiben gesperrt.")
            case .software: problem = L("Tesla hat kein aktuelles Installationsangebot bestätigt.")
            case .climate: problem = L("Tesla hat keine aktuellen Klimadaten geliefert.")
            case .locked: problem = L("Tesla hat keinen aktuellen Schlossstatus geliefert.")
            default: problem = L("Tesla hat nur einen Teil der Live-Daten geliefert.")
            }
        } else if let key, key.requiresPark, !vehicle.parkConfirmed {
            problem = L("Das Auto muss nachweislich in P stehen. Bitte live aktualisieren.")
        } else if key == nil && !canUsePanel {
            problem = L("Tesla hat nur einen Teil der Live-Daten geliefert.")
        } else { problem = nil }
        if let problem {
            status = problem
            preparation?.step = .incomplete(problem)
            return
        }
        if !job.readsPlans && preparation?.defaultFields == true { useStandardData = true }
        preparation = nil
        preparationWork = nil
        if job.editor == nil { overlay = nil }
        controlEnabled = true
        if job.readsPlans {
            planResult = nil
            lastClock = Date()
            status = L("Zeitpläne geladen · ") + timeLabel(lastClock)
            return
        }
        status = L("Live · ") + timeLabel(vehicle.capturedAt)
        // Never invert a stale toggle. If no direction was visible on the
        // original control, only fetch its state. Opening a trunk or sounding
        // a signal will always go to review, even when its state was unknown.
        guard let key = job.requested, key != .wake, sceneActive,
              job.started.timeIntervalSinceNow > -120 else { return }
        if key == .software {
            guard let offer = job.installOffer, page == .software, !nearDriving else { return }
            // Only a new foreground tap can get here. This opens a review
            // sheet and never approves the job or schedules a background task.
            request(.installFirmware(offer))
            return
        }
        if let old = job.previous {
            guard vehicle.flag(key) == old else {
                if vehicle.flag(key) == !old {
                    announce(L("Der gewünschte Zustand ist bereits erreicht."), "checkmark.circle")
                } else { announce(L("Der Zustand hat sich geändert. Bitte wähle die Aktion erneut.")) }
                return
            }
        } else if ![Entity.trunk, .frunk, .flash, .honk, .boombox].contains(key) { return }
        request(.change(key))
    }
}

import Foundation

@MainActor extension Garage {
    var fleetToken: SessionToken? { credentials[Provider.tesla.rawValue] }
    var readyForSigning: Bool {
        guard let token = fleetToken, let key = signingID, token.scopeCommands == true, key == token.keyFingerprint,
            let owner = token.identity, !owner.isEmpty, Fleet.supportsKey(token.vin), token.vin == vehicle.carID,
            token.provider == .tesla, isFleet
        else { return false }
        return true
    }
    var canArmControl: Bool {
        !requiresFleetCheck && validDevice && readyForSigning && foreground && vehicle.signedControl
            && (vehicle.isFresh || vehicle.recentSleep)
    }
    func expireControlsIfNeeded() {
        guard isFleet, !inFlight, !connecting, !canArmControl, controlEnabled || validDevice else { return }
        controlEnabled = false
        validDevice = false
        vehicle.signedControl = false
        if !vehicle.afterSubmission {
            status = L("Beim Bedienen wird der Fahrzeugstatus geprüft.")
        }
    }
    var networkBusy: Bool { inFlight || approvalBusy || connecting || setupRunning || waiting || preparation != nil }
    func rememberClient(_ client: String, _ domain: String, _ us: Bool) {
        storedClient = String(client.trimmingCharacters(in: .whitespacesAndNewlines).prefix(256))
        storedDomain = String(domain.lowercased().trimmingCharacters(in: .whitespacesAndNewlines).prefix(240))
        regionUS = us
        defaults.set(storedClient, forKey: "sf.client")
        defaults.set(storedDomain, forKey: "sf.domain")
        defaults.set(us, forKey: "sf.us")
    }
    func setSelectionInfo() {
        guard let token = fleetToken, isFleet else { return }
        vehicle.carID = token.vin
        if let name = token.selectionName { vehicle.carName = name }
        vehicle.owner = token.identity ?? ""
    }
    func pauseFleet() {
        cancelCabinInput()
        styleMessage = ""
        readingRadioStyle = false
        readingFleetStyle = nil
        offlineObservation = nil
        if checkingResult || inFlight { needsReadback = true }
        automaticRead = false
        automaticCache = false
        checkingResult = false
        if let job = preparation { cancelPreparation(job.id) }
        epoch = UUID()
        connectionWork?.cancel()
        connectionWork = nil
        validDevice = false
        extraControls = false
        controlEnabled = false
        vehicle.signedControl = false
        connecting = false
        if inFlight {
            vehicle.afterSubmission = true
            inFlight = false
        }
        authContext?.invalidate()
    }
    func activeToken(_ original: SessionToken, epoch id: UUID) async throws -> SessionToken {
        let token = try await Transport.renewed(original)
        guard isFleet, fleetToken == original, epoch == id, !Task.isCancelled, foreground else {
            throw CancellationError()
        }
        if token != original { save(token) }
        return token
    }
    func showSleeping(_ token: SessionToken, checked: Date = Date()) {
        guard isFleet, token.vin == fleetToken?.vin, (0..<90).contains(Date().timeIntervalSince(checked)) else {
            return
        }
        offlineObservation = nil
        let previous = vehicle
        vehicle = Telemetry(source: .tesla)
        setSelectionInfo()
        // Keep only previously known display values. This does not turn a
        // sleeping vehicle into a live one or authorise it to receive commands.
        if previous.carID == token.vin && previous.owner == token.identity {
            for field: Entity in [.battery,.range,.locked,.climate,.keeper,.inside,.outside,.limit,.start,.charging,.plugged,.chargePort,.sentry,.trunk,.frunk,.windows,.defrost] {
                if let value = previous[field], previous.deviceIDs[field] == token.vin {
                    vehicle[field] = value
                    vehicle.deviceIDs[field] = token.vin
                }
            }
        }
        nextPresenceCheck = checked.addingTimeInterval(CachedRefresh.interval)
        controlEnabled = false
        vehicle.connected = true
        vehicle.lastContact = checked
        for key: Entity in [.online, .wake] {
            vehicle[key] = Reading(state: key == .wake ? "unknown" : "off", changed: checked, updated: checked)
            vehicle.deviceIDs[key] = token.vin
        }
        validDevice = readyForSigning
        vehicle.signedControl = validDevice
        addDirectReport()
        status = L("Dein Tesla schläft. Du kannst den letzten Stand abrufen oder das Auto bewusst wecken.")
    }
    enum SourceRequest {
        // A manual park check may query an online vehicle exactly once.
        // Never start command preparation, a wake prompt, or a live minute.
        case live, cached, status, schedules, scheduledCache, pairingCheck
        var isCache: Bool { self == .cached || self == .scheduledCache }
    }
    func fetch(_ mode: SourceRequest) {
        let automatic = mode == .scheduledCache
        if automatic && (automaticRead || !checkIsDue(at: Date())) { return }
        if !automatic { stopAutomaticRead() }
        if mode == .live && (vehicle.recentSleep || recentOffline) && readyForSigning {
            beginPreparation()
            return
        }
        guard isFleet, foreground, !networkBusy, let original = fleetToken, Fleet.validVIN(original.vin) else {
            return
        }
        if Date() < nextAllowedFetch {
            if !automatic {
                announce(
                    L("Nächster Abruf in {0} s.", max(1, Int(ceil(nextAllowedFetch.timeIntervalSinceNow)))))
            }
            return
        }
        let now = Date()
        // Reserving the interval before the request prevents duplicate calls
        // from the heartbeat, a rapid focus change or an immediate relaunch.
        if cachePlan.matches(original) {
            cachePlan.lastAttempt = now
            if cachePlan.enabled { saveRefresh() }
        }
        if !automatic { nextAllowedFetch = now.addingTimeInterval(10) }
        if mode == .live { beginLiveMinute(now: now) }
        automaticCache = automatic
        connecting = true
        validDevice = false
        vehicle.signedControl = false
        extraControls = false
        if mode != .live && mode != .pairingCheck { controlEnabled = false }
        epoch = UUID()
        let id = epoch
        status =
            mode == .status
            ? L("Prüfe den Fahrzeugstatus …")
            : mode.isCache ? L("Lade den Stand bei Tesla …") : L("Frage das Fahrzeug ab …")
        connectionWork = Task {
            defer {
                if id == epoch {
                    connecting = false
                    automaticCache = false
                    connectionWork = nil
                }
            }
            do {
                guard !automatic || canCheckCache else { return }
                let token = try await activeToken(original, epoch: id)
                guard !automatic || canCheckCache else { return }
                if mode == .status {
                    let choice = try await Fleet.status(token)
                    guard id == epoch, !Task.isCancelled else { return }
                    if choice.status == "asleep" {
                        showSleeping(token, checked: choice.checked)
                    } else if choice.status == "offline" {
                        setOffline(choice, token: token)
                    } else {
                        offlineObservation = nil
                        nextPresenceCheck = .distantPast
                        vehicle.connected = false
                        vehicle[.online] = nil
                        vehicle[.wake] = nil
                        status = L("Das Fahrzeug ist online. Du kannst Live-Daten abrufen.")
                    }
                } else {
                    if !mode.isCache {
                        let choice = try await Fleet.status(token)
                        guard id == epoch, foreground, !Task.isCancelled else { return }
                        guard choice.status == "online" else {
                            if choice.status == "asleep" { showSleeping(token, checked: choice.checked) }
                            else { setOffline(choice, token: token) }
                            return
                        }
                        offlineObservation = nil
                    }
                    var car = try await Fleet.data(token, cached: mode.isCache, schedules: mode == .schedules,
                                                   forControl: mode == .pairingCheck)
                    guard id == epoch, !Task.isCancelled, token.vin == car.carID else { return }
                    if car.carName.isEmpty { car.carName = token.selectionName ?? Fleet.model(token.vin) }
                    car.owner = token.identity ?? ""
                    if mode.isCache {
                        // A cloud snapshot is never evidence of a current lock
                        // state, an active session with the car, or command authority.
                        car.keepNewerBattery(from: vehicle)
                        if cachePlan.matches(token) {
                            cachePlan.success(at: Date())
                            if cachePlan.enabled { saveRefresh() }
                        }
                    } else {
                        #if !LOCAL_VERIFICATION && !(VOLTLANE_UI_TEST && targetEnvironment(simulator))
                        signingID = CommandIdentity.localFingerprint()
                        #endif
                    }
                    vehicle = car
                    shareDisplay(car, for: token)
                    validDevice = !mode.isCache && readyForSigning && vehicle.isFresh && vehicle.flag(.online) == true
                    vehicle.signedControl = validDevice
                    vehicle.admin = validDevice && (vehicle[.keyless] != nil || vehicle[.homeLink] != nil)
                    controlEnabled = validDevice && (mode != .pairingCheck || controlEnabled)
                    if !mode.isCache { noteLiveReading() }
                    addDirectReport()
                    rememberVehicle()
                    if mode.isCache {
                        status = L("Tesla-Speicher · Daten können älter sein. Das Auto wurde dafür nicht geweckt.")
                    } else if vehicle.partialLive && mode != .schedules {
                        status = L("Tesla hat nur einen Teil der Live-Daten geliefert.")
                    } else if !vehicle.isFresh {
                        status = L("Tesla meldet keinen frischen Fahrzeugstand. Die Steuerung bleibt gesperrt.")
                    } else if mode == .schedules {
                        status =
                            vehicle.plans == nil
                            ? L("Keine lesbaren Zeitpläne erhalten. Die Auto-Pläne bleiben gesperrt.")
                            : L("Zeitpläne geladen · ") + timeLabel(now)
                    } else {
                        status = L("Live · ") + timeLabel(vehicle.capturedAt ?? now)
                    }
                }
            } catch {
                guard id == epoch, !Task.isCancelled else { return }
                if !mode.isCache { offlineObservation = nil }
                controlEnabled = false
                vehicle.connected = false
                let code = (error as? SnowError)?.status
                if code == 429 { nextAllowedFetch = Date().addingTimeInterval(900) }
                status =
                    code == 408
                    ? L("Keine Live-Antwort. Prüfe den Fahrzeugstatus, bevor du das Auto aufweckst.") : message(error)
                if mode.isCache && cachePlan.matches(original) && cachePlan.enabled {
                    cachePlan.recordFailure(code, now: Date())
                    saveRefresh()
                    if !cachePlan.enabled { status += L(" Automatik pausiert.") }
                }
            }
        }
    }
    // A ticket remains bound to its original account, VIN, value, timestamp
    // and screen epoch, including across token refresh and SDK negotiation.
    func submitToFleet(_ ticket: Ticket, word: String) async throws {
        try reviewStillValid(ticket)
        guard ticket.target != .wake, !inFlight, !connecting, readyForSigning, let original = fleetToken,
            let printID = original.keyFingerprint,
            original.vin == ticket.car, original.identity == ticket.subject
        else { throw SnowError(L("Die Fahrzeugfreigabe passt nicht mehr.")) }
        _ = try guardState.validate(ticket, word: word)
        let id = epoch
        inFlight = true
        var sent = false
        defer {
            if epoch == id {
                inFlight = false
                if sent {
                    vehicle.afterSubmission = true
                    validDevice = false
                    vehicle.signedControl = false
                    controlEnabled = false
                }
            }
        }
        func ensure() throws {
            guard readyForSigning, epoch == id, foreground, inFlight, !Task.isCancelled else {
                throw CancellationError()
            }
            try reviewStillValid(ticket)
            _ = try guardState.validate(ticket, word: word)
        }
        do {
            let token = try await activeToken(original, epoch: id)
            try ensure()
            #if LOCAL_VERIFICATION || (VOLTLANE_UI_TEST && targetEnvironment(simulator))
            // A test target cannot reach the keychain, vehicle SDK or signed POST.
            guard let simulatedAction else { throw CancellationError() }
            recordInstallSubmission(ticket)
            sent = true
            beginLiveMinute()
            try simulatedAction(ticket)
            #else
            let key = try CommandIdentity.load(expected: printID)
            let job = try TeslaJob.make(ticket, vehicle: vehicle)
            let handle = try SignedCommand.begin(vin: token.vin, job: job, identity: key)
            defer { SnowClose(handle) }
            guard let hello = try await SignedCommand.next(handle, reply: Data()) else {
                throw SnowError(L("Der Schlüsselaustausch ist fehlgeschlagen."))
            }
            try ensure()
            let challenge = try await SignedCommand.send(hello, session: token)
            guard let command = try await SignedCommand.next(handle, reply: challenge) else {
                throw SnowError(L("Der Schlüssel wurde nicht bestätigt."))
            }
            try ensure()
            recordInstallSubmission(ticket)
            sent = true
            beginLiveMinute()
            let ack = try await SignedCommand.send(command, session: token)
            guard try await SignedCommand.next(handle, reply: ack) == nil else {
                throw SnowError(L("Unerwartete Antwort."))
            }
            #endif
            guard epoch == id else { return }
            if ticket.target == .software { installAttempt?.uncertain = false }
            record(ticket.title + L(" · Bestätigt"))
            if ticket.target == .flash { flash &+= 1 }
            if ticket.target == .locked { lockSignal(ticket) }
            status = L("Befehl bestätigt. Prüfe Fahrzeugstand …")
            lastOutcome = status
        } catch {
            if epoch == id && (error as? SnowError)?.status == 429 {
                liveFailure(429)
            }
            if epoch == id, sent {
                let rejected = (error as? SnowError)?.status == -3
                if rejected && ticket.target == .software { installAttempt = nil }
                status =
                    rejected
                    ? L("Das Auto hat die Aktion abgelehnt.")
                    : L("Ergebnis offen. Vor einer weiteren Aktion den Zustand am Auto oder live prüfen.")
                lastOutcome = status
                record(ticket.title + (rejected ? L(" · Abgelehnt") : L(" · Ergebnis offen")))
                throw SnowError(status)
            }
            throw error
        }
    }
}

#if os(iOS) && !LOCAL_VERIFICATION
@preconcurrency import CoreBluetooth
import UIKit

/// Core Bluetooth is the only radio transport. A VIN-derived name selects
/// advertisements, the Tesla GATT service is required after connecting.
/// A separate path checks connections already held by iOS. The normal
/// reader never enrols keys. A foreground, single-use intent is required
/// to offer the public part of a card-confirmed monitor or driver key.
@MainActor final class NearbyMonitor: NSObject {
    private static let service = CBUUID(string: "00000211-b2d1-43f0-9b88-960cebf8b91e")
    private static let transmit = CBUUID(string: "00000212-b2d1-43f0-9b88-960cebf8b91e")
    private static let receive = CBUUID(string: "00000213-b2d1-43f0-9b88-960cebf8b91e")

    private weak var app: Garage?
    private var session: UUID?
    private var advertised: String?
    private var radio: CBCentralManager?
    private var peer: CBPeripheral?
    private var restored: [CBPeripheral] = []
    private var verifiedPeer: UUID?
    private var offeredPeer: UUID?
    private var searchPlan = NearbyScanPlan()
    private var foregroundSearch = false
    private var searchID = UUID()
    private var reconnectingKnownPeer = false
    private var lastKnownAttempt = Date.distantPast
    private var tx: CBCharacteristic?
    private var rx: CBCharacteristic?
    private var writeAt: Date?
    private var writer = [Data]() {
        didSet { writeAt = writer.isEmpty ? nil : Date() }
    }
    private var unanswered = 0
    private var missingProbe = false
    private var reconnects = 0
    private var awaitingRecovery = false
    private var reader: NearbyReader?
    private var schedule = NearbySchedule()
    private var revision = UUID()
    private var work: Task<Void, Never>?
    private var until = Date.distantPast
    private var waitedSince: Date?
    private var started = false
    private var styleRequestUntil: Date?
    // Closing a sheet cannot cancel an in-flight packet on the shared
    // reader. A reply is only for the tap that started that particular read.
    private var styleTicket = UUID()
    private var sentStyleTicket: UUID?
    private var offerIntent: MonitorIntent?
    // A user-selected nameless peer may be reacquired during this one
    // foreground check. This hint is never persisted as a verified ID.
    private var offerPeer: UUID?
    private var pairingDeadline: Task<Void, Never>?
    private var pairingID = UUID()
    private var resumeReading = Date.distantPast
    private var usingMonitor = false
    private var driverFingerprint: String?
    private struct PendingAction {
        let ticket: Ticket
        let page: Module
        let word: String
        let job: TeslaJob
        let completion: CheckedContinuation<RadioOutcome, Never>
        var channel: RadioAction?
    }
    private var pendingAction: PendingAction?
    private var actionDeadline: Task<Void, Never>?
    private var awakeCheck = Date.distantPast
    private var pendingProblem: NearbyProblem?

    func submit(_ ticket: Ticket, word: String, job: TeslaJob) async -> RadioOutcome {
        guard let app, eligible, foreground, app.foreground, app.inFlight, !Task.isCancelled,
              pendingAction == nil, !app.monitorPairing.inProgress else { return .cancelled }
        guard app.usingDriver, ticket.radioLink == revision, driverFingerprint != nil,
              radio?.state == .poweredOn, peer?.state == .connected, started, reader != nil,
              tx != nil, rx?.isNotifying == true else { return .unavailable }
        return await withTaskCancellationHandler(operation: {
            await withCheckedContinuation { completion in
                guard !Task.isCancelled else { completion.resume(returning: .cancelled); return }
                pendingAction = PendingAction(ticket: ticket, page: app.page, word: word,
                                              job: job, completion: completion)
                actionDeadline = Task { [weak self] in
                    do { try await Task.sleep(for: .seconds(10)) } catch { return }
                    guard let self, self.pendingAction?.ticket.id == ticket.id else { return }
                    self.pause(.interrupted, seconds: 3)
                }
            }
        }, onCancel: { [weak self] in
            Task { @MainActor in
                guard let self, self.pendingAction?.ticket.id == ticket.id else { return }
                self.abortAction()
            }
        })
    }

    private func readyToSend(_ request: PendingAction) -> Bool {
        guard let app, eligible, foreground, app.foreground, app.inFlight,
              app.usingDriver, request.page == app.page, request.ticket.radioLink == revision,
              app.commandWork?.isCancelled != true, UIApplication.shared.isProtectedDataAvailable,
              (0..<7).contains(Date().timeIntervalSince(awakeCheck)),
              let _ = try? app.revalidate(request.ticket, word: request.word) else { return false }
        return true
    }

    private func finishAction(_ outcome: RadioOutcome) {
        guard let action = pendingAction else { return }
        actionDeadline?.cancel()
        actionDeadline = nil
        pendingAction = nil
        let result = action.channel?.submitted == true && (outcome == .unavailable || outcome == .cancelled)
            ? RadioOutcome.unknown : outcome
        if let group = action.ticket.target.radioGroup, result != .unavailable && result != .cancelled {
            schedule.expedite(group)
        }
        action.completion.resume(returning: result)
    }

    private func abortAction() {
        guard pendingAction != nil else { return }
        let dirty = pendingAction?.channel != nil
        finishAction(.cancelled)
        if dirty { pause(.interrupted, seconds: 2) }
    }

    /// Only run between reader operations. There is one owner of the GATT
    /// stream at a time, including on slow, fragmented writes.
    private func advanceAction(_ peer: CBPeripheral, tx: CBCharacteristic) {
        guard let app, let request = pendingAction, writer.isEmpty else { return }
        if request.channel == nil {
            guard readyToSend(request), let token = app.fleetToken,
                  let key = try? MonitorIdentity.load(for: token, role: .driver),
                  key.fingerprint == driverFingerprint else { finishAction(.cancelled); return }
            pendingAction?.channel = key.transaction(vin: token.vin, job: request.job)
        }
        guard let channel = pendingAction?.channel else { finishAction(.unavailable); return }
        switch channel.poll(mtu: peer.maximumWriteValueLength(for: .withResponse)) {
        case .waiting: return
        case .finish(let result):
            finishAction(result)
            if result == .unknown || result == .unavailable { pause(.interrupted, seconds: 2) }
        case .write(let chunks, let command):
            guard let first = chunks.first, readyToSend(request) else { abortAction(); return }
            guard !command || channel.markSubmitted() else { abortAction(); return }
            writer = chunks
            peer.writeValue(first, for: tx, type: .withResponse)
        }
    }

    /// Only the foreground pairing sheet calls this after device approval.
    func beginPairing(_ intent: MonitorIntent) {
        guard let app, !app.monitorPairing.inProgress else { return }
        guard mayOffer(intent, at: Date()), radio?.state == .poweredOn else {
            app.monitorPairing = app.parkedForMonitor(at: Date()) ? .noSignal : .notParked
            return
        }
        let reconnect = peer != nil
        let chosen = peer?.identifier
        clearLink()
        reader = nil
        offerIntent = intent
        offerPeer = chosen
        app.monitorPairing = .locating
        app.nearbyProblem = nil
        phase(.verifying)
        watchPairing(seconds: max(1, intent.expires.timeIntervalSinceNow), failure: .noSignal)
        let id = pairingID
        until = .distantPast
        lastKnownAttempt = .distantPast
        // Let iOS retire the old link and all its callbacks.
        if reconnect {
            until = Date().addingTimeInterval(0.5)
            work = Task { [weak self] in
                do { try await Task.sleep(for: .milliseconds(650)) } catch { return }
                guard let self, self.pairingID == id else { return }
                self.search(reset: true)
            }
        } else { search(reset: true) }
    }

    private func mayOffer(_ intent: MonitorIntent, at now: Date) -> Bool {
        guard let app, eligible, foreground, app.foreground, !app.networkBusy,
              !app.nearLive || (intent.role == .driver && app.statusOptions.driverKey != true),
              UIApplication.shared.isProtectedDataAvailable,
              intent.matches(session: session, token: app.fleetToken, now: now),
              app.parkedForMonitor(at: now) else { return false }
        return true
    }

    private func watchPairing(seconds: Double, failure: MonitorPairing) {
        pairingDeadline?.cancel()
        pairingID = UUID()
        let id = pairingID
        pairingDeadline = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(seconds)) } catch { return }
            guard let self, id == self.pairingID else { return }
            self.cancelPairing(failure)
        }
    }

    private func finishPairing(_ result: MonitorPairing) {
        offerIntent = nil
        offerPeer = nil
        pairingDeadline?.cancel()
        pairingDeadline = nil
        pairingID = UUID()
        resumeReading = .distantPast
        if app?.monitorPairing.inProgress == true { app?.monitorPairing = result }
    }

    func cancelPairing(_ result: MonitorPairing = .stopped) {
        guard app?.monitorPairing.inProgress == true || offerIntent != nil else { return }
        finishPairing(result)
        // Close before discarding a partial write. Never replay a packet.
        reader = nil
        pause(.interrupted, seconds: 12)
    }

    private func offerAfterProof() {
        guard let app, let intent = offerIntent, !usingMonitor, app.monitorPairing == .locating,
              let token = app.fleetToken, let peer, let tx, writer.isEmpty,
              mayOffer(intent, at: Date()) else { cancelPairing(.notParked); return }
        guard let key = try? MonitorIdentity.prepare(for: token, role: intent.role),
              let local = key.reader(vin: token.vin), let publicOffer = key.offer(),
              let chunks = try? NearbyFraming.chunks(publicOffer, mtu: peer.maximumWriteValueLength(for: .withResponse)),
              let first = chunks.first else { cancelPairing(.storage); return }
        guard mayOffer(intent, at: Date()) else { cancelPairing(.notParked); return }
        offerIntent = nil // consumed before the first byte can leave
        offerPeer = nil
        reader = local
        usingMonitor = true
        driverFingerprint = key.role == .driver ? key.fingerprint : nil
        app.nearbyKey = .local
        schedule = NearbySchedule()
        waitedSince = nil
        app.monitorPairing = .sending
        var options = app.statusOptions
        options.driverKey = key.role == .driver
        options.driverCommands = options.driverKey
        DisplayPublisher.shared.change(options, app: app)
        watchPairing(seconds: 6, failure: .stopped)
        writer = chunks
        peer.writeValue(first, for: tx, type: .withResponse)
    }

    private func awaitCard() {
        guard let app, app.monitorPairing == .sending else { return }
        app.monitorPairing = .confirming
        phase(.awaitingCard)
        note(.waiting)
        resumeReading = Date().addingTimeInterval(1.0)
        watchPairing(seconds: 90, failure: .timedOut)
    }

    /// Only advance an already authorized *read*. Never issue another key offer.
    func checkCardNow() {
        guard let app, foreground, app.foreground, app.monitorPairing == .confirming,
              offerIntent == nil, usingMonitor, writer.isEmpty, reader?.pending == nil else { return }
        resumeReading = .distantPast
        if peer == nil && radio?.state == .poweredOn {
            until = .distantPast
            search(reset: true)
        }
    }

    private func note(_ reason: NearbyIncident.Reason, _ kind: NearbyKind? = nil) {
        guard var item = app?.nearbyHistory, item.session == session else { return }
        item.note(reason, kind: kind, at: Date())
        remember(item)
    }

    func cancelStyle() {
        styleRequestUntil = nil
        styleTicket = UUID()
    }
    func refreshLocal() {
        guard let app, eligible, foreground, app.nearLive, !app.networkBusy,
              !app.monitorPairing.inProgress, pendingAction == nil else { return }
        schedule.refreshLocal()
    }

    func requestStyle() {
        guard eligible, let app, app.sceneActive, app.foreground, app.nearLive,
              !app.readingRadioStyle, !app.networkBusy, reader != nil else {return}
        app.styleProposal = nil
        app.styleMessage = ""
        app.readingRadioStyle = true
        styleTicket = UUID()
        styleRequestUntil = Date().addingTimeInterval(12)
    }

    private func settleStyle(_ bytes: Data? = nil) {
        let current = styleRequestUntil.map { Date() <= $0 } == true
        cancelStyle()
        sentStyleTicket = nil
        guard let app, app.readingRadioStyle else {return}
        app.readingRadioStyle = false
        guard eligible, app.sceneActive, app.foreground, let token = app.fleetToken else {return}
        let style = current ? bytes.flatMap{ VehicleStyle.radio($0,model3:Fleet.model(token.vin) == "Model 3",family:Fleet.model(token.vin)) } : nil
        app.receivedStyle(style,from:.radio,for:token)
    }

    private var eligible: Bool {
        guard let app, let token = app.fleetToken, app.isFleet, app.readyForSigning,
              app.statusOptions.nearby == true, app.statusOptions.session == session,
              app.statusOptions.owner == app.cachePlan.binding, app.cachePlan.matches(token),
              token.identity == app.vehicle.owner else { return false }
        return true
    }

    private func phase(_ value: NearbyPhase) {
        guard let app, value != app.nearbyPhase else { return }
        app.nearbyPhase = value
        if var saved = app.nearbyHistory, saved.session == session {
            saved.record(value, at: Date())
            remember(saved)
        }
        #if VOLTLANE_NEARBY_UPDATE && !targetEnvironment(simulator)
        // Only a coarse setup result, without identity, measurements, or time.
        UserDefaults.standard.set(String(describing:value), forKey:"voltlane.nearby.install-state")
        #endif
    }

    private func remember(_ item: NearbyHistory) {
        guard let app, app.nearbyHistory != item, item.session == session else { return }
        app.nearbyHistory = item
        if let bytes = try? PropertyListEncoder().encode(item) {
            app.defaults.set(bytes, forKey: NearbyHistory.key)
        }
    }

    private func authenticated(_ id: UUID, at date: Date, force: Bool = false) {
        guard var saved = app?.nearbyHistory, saved.session == session else { return }
        verifiedPeer = id
        guard force || saved.peer != id || saved.issue != nil ||
                date.timeIntervalSince(saved.lastRead ?? .distantPast) >= 30 else { return }
        saved.authenticated(id, at: date)
        remember(saved)
    }

    func configure(_ owner: Garage) {
        if app !== owner || session != owner.statusOptions.session {
            stop()
            app = owner
            session = owner.statusOptions.session
        }
        guard owner.statusOptions.nearby == true else {
            stop()
            owner.defaults.removeObject(forKey: NearbyHistory.key)
            owner.nearbyHistory = nil
            return
        }
        #if targetEnvironment(simulator)
        #if VOLTLANE_UI_TEST
        // A scene activation must not overwrite a simulated radio event.
        if owner.nearbyPhase == .off { phase(.scanning) }
        #else
        phase(.unavailable)
        #endif
        #else
        guard eligible, let token = owner.fleetToken,
              let name = NearbyDiscovery.name(token.vin) else {
            stop(.credentials)
            return
        }
        advertised = name
        if owner.nearbyHistory?.session != session {
            let saved = NearbyHistory.restore(owner.defaults.data(forKey: NearbyHistory.key), session: owner.statusOptions.session)
            owner.nearbyHistory = saved
            verifiedPeer = saved.peer
        }
        if let radio {
            if radio.state == .poweredOn {
                if peer == nil { search(reset: !foregroundSearch && owner.sceneActive) }
                else if reconnectingKnownPeer && owner.sceneActive {
                    // Bound a pending background connection without racing
                    // a cancellation and reconnection to the same peripheral.
                    reconnectingKnownPeer = false
                    limitSetup(revision)
                }
                else if owner.nearbyPhase == .streaming && !owner.nearLive {
                    pause(.stale, seconds: 1)
                }
            } else { centralManagerDidUpdateState(radio) }
            return
        }
        // An install argument never bypasses the system's Bluetooth prompt.
        guard UIApplication.shared.applicationState == .active else { phase(.permission); return }
        phase(.permission)
        radio = CBCentralManager(delegate: self, queue: .main, options: [
            CBCentralManagerOptionShowPowerAlertKey: false,
            CBCentralManagerOptionRestoreIdentifierKey: LaneBoard.scheme + ".car-reader"
        ])
        #endif
    }

    func stop(_ message: NearbyPhase = .off) {
        clearLink()
        app?.nearbyKey = .fleet
        app?.monitorPairing = .idle
        app?.nearbyProblem = nil
        app?.nearbyHistory = nil
        reader = nil
        awaitingRecovery = false
        reconnects = 0
        verifiedPeer = nil
        lastKnownAttempt = .distantPast
        advertised = nil
        restored = []
        session = nil
        until = .distantPast
        radio?.delegate = nil
        radio = nil
        phase(message)
        app = nil
    }

    private func clearLink(keepingCardCheck: Bool = false) {
        unanswered = 0
        missingProbe = false
        if pendingAction != nil { finishAction(.unavailable) }
        awakeCheck = .distantPast
        if app?.driverLink != nil { app?.driverLink = nil }
        if app?.monitorPairing.inProgress == true && !keepingCardCheck {
            finishPairing(.stopped)
            reader = nil
        }
        pendingProblem = nil
        if let peer, peer.identifier == verifiedPeer, let latest = app?.nearbyReadings.latest {
            authenticated(peer.identifier, at: latest, force: true)
        }
        settleStyle()
        offeredPeer = nil
        foregroundSearch = false
        searchID = UUID()
        reconnectingKnownPeer = false
        searchPlan = NearbyScanPlan()
        revision = UUID()
        work?.cancel()
        work = nil
        if radio?.state == .poweredOn && radio?.isScanning == true { radio?.stopScan() }
        let oldPeer = peer
        peer = nil
        oldPeer?.delegate = nil
        if let oldPeer, radio?.state == .poweredOn { radio?.cancelPeripheralConnection(oldPeer) }
        tx = nil
        rx = nil
        writer.removeAll()
        schedule = NearbySchedule()
        waitedSince = nil
        started = false
        if let app, !app.nearbyReadings.samples.isEmpty { app.nearbyReadings = NearbyReadings() }
    }

    /// Keep a reader ready while the phone is unlocked. Never relax the
    /// existing WhenUnlocked keychain rule for a cold, locked app launch.
    private func prepare() -> Bool {
        if reader != nil { return true }
        guard eligible, let token = app?.fleetToken, let fingerprint = token.keyFingerprint,
              UIApplication.shared.isProtectedDataAvailable else { phase(.credentials); return false }
        // Always verify a proposed pairing against the existing registration
        // on a fresh handshake. An alias or a VCSEC beacon alone is insufficient.
        if offerIntent == nil {
            do {
                let role: NearbyRole = app?.statusOptions.driverKey == true ? .driver : .monitor
                if let key = try MonitorIdentity.load(for: token, role: role) {
                    guard let fresh = key.reader(vin: token.vin) else { phase(.credentials); return false }
                    reader = fresh
                    usingMonitor = true
                    driverFingerprint = key.role == .driver ? key.fingerprint : nil
                    if app?.nearbyKey == .fleet { app?.nearbyKey = .local }
                    return true
                }
            } catch { phase(.credentials); return false }
        }
        guard let key = try? CommandIdentity.load(expected: fingerprint),
              let fresh = NearbyReader(vin: token.vin, identity: key) else {
            phase(.credentials)
            return false
        }
        usingMonitor = false
        driverFingerprint = nil
        if offerIntent == nil && app?.nearbyKey != .fleet { app?.nearbyKey = .fleet }
        reader = fresh
        return true
    }

    private func pause(_ value: NearbyPhase, seconds: TimeInterval) {
        // A reboot of the vehicle's BLE service during card approval is
        // recoverable. The one-shot offer must already have been consumed.
        let checking = value == .interrupted && app?.monitorPairing == .confirming &&
            foreground && usingMonitor && offerIntent == nil && writer.isEmpty
        let retry = value == .interrupted && foreground && (checking || verifiedPeer == peer?.identifier && peer != nil)
        let seconds = retry ? min(seconds, [1.0, 2.5, 6.0, 12.0][min(reconnects,3)]) : seconds
        if retry { reconnects = min(3, reconnects + 1) }
        if value == .interrupted { awaitingRecovery = true }
        if value == .resting { note(.asleep); awaitingRecovery = false }
        if value == .stale { note(.noData) }
        if [.unpaired, .unavailableKey, .inactiveKey, .denied].contains(value) { note(.session) }
        clearLink(keepingCardCheck: checking)
        if usingMonitor && [.unpaired, .denied, .inactiveKey, .unavailableKey].contains(value) {
            app?.nearbyKey = .local
        }
        if reader?.reset() == false { reader = nil }
        phase(checking ? .checkingKey : value)
        until = Date().addingTimeInterval(seconds)
        let id = revision
        work = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(seconds)) } catch { return }
            guard let self, self.revision == id else { return }
            self.until = .distantPast
            self.search(reset: true)
        }
        // Register for discovery now as well. If the process is suspended,
        // a later advertisement can resume the app after the quiet period.
        if eligible, radio?.state == .poweredOn {
            radio?.scanForPeripherals(withServices: [Self.service], options: nil)
        }
    }

    private func matches(_ peripheral: CBPeripheral, name: String? = nil) -> Bool {
        guard let advertised else { return false }
        return NearbyDiscovery.match(expected: advertised, local: name, cached: peripheral.name,
                                     verified: verifiedPeer == peripheral.identifier)
    }

    private var foreground: Bool {
        app?.sceneActive == true && UIApplication.shared.applicationState == .active
    }

    func leaveForeground() {
        if pendingAction != nil { abortAction() }
        if app?.monitorPairing.inProgress == true { cancelPairing(); return }
        guard eligible, peer == nil, radio?.state == .poweredOn, foregroundSearch, Date() >= until else { return }
        search(background: true)
    }

    func retry(_ owner: Garage) {
        guard owner.sceneActive, owner.statusOptions.nearby == true, owner.nearbyPhase.canRetry, !owner.monitorPairing.inProgress,
              peer == nil else { return }
        guard eligible, foreground, app === owner else { configure(owner); return }
        until = .distantPast
        lastKnownAttempt = .distantPast
        if radio?.state == .poweredOn { search(reset: true) }
        else { configure(owner) }
    }

    /// A nameless connection cannot be picked automatically. Recheck that
    /// the identical, single system connection is still present on tap.
    func checkConnected() {
        guard eligible, foreground, peer == nil, let offeredPeer,
              app?.nearbyPhase == .systemCandidate, Date() >= until, prepare() else { return }
        if !useSystemConnection(allow: offeredPeer) { search(reset: true) }
    }

    private func useSystemConnection(allow: UUID? = nil) -> Bool {
        guard let radio, let advertised, radio.state == .poweredOn, peer == nil else { return false }
        let connected = radio.retrieveConnectedPeripherals(withServices: [Self.service])
        let selection = NearbyDiscovery.choose(
            connected.map { .init(id: $0.identifier, name: $0.name) },
            expected: advertised, verified: verifiedPeer,
            vehicleName: app?.fleetToken?.selectionName ?? app?.vehicle.carName)
        offeredPeer = nil
        let id: UUID
        switch selection {
        case .known(let value), .keyAlias(let value): id = value
        case .ask(let value):
            guard allow == value else { offeredPeer = value; return false }
            id = value
        case .none: return false
        }
        guard let target = connected.first(where: { $0.identifier == id }) else { return false }
        connect(target)
        return peer != nil
    }

    private func search(reset: Bool = false, background: Bool = false) {
        guard eligible else { stop(); return }
        guard let radio, radio.state == .poweredOn, peer == nil, Date() >= until, prepare() else { return }
        if foregroundSearch && !reset && !background && foreground && radio.isScanning { return }
        work?.cancel()
        work = nil
        searchID = UUID()
        if radio.isScanning { radio.stopScan() }
        if reset { searchPlan = NearbyScanPlan() }
        let peers = restored
        restored = []
        if let candidate = peers.first(where: { matches($0) }) {
            connect(candidate, restoredLink: true)
            return
        }
        if useSystemConnection(allow: offerIntent != nil && foreground ? offerPeer : nil) { return }
        foregroundSearch = foreground && !background
        phase(offeredPeer != nil ? .systemCandidate : searchPlan.rounds == 0 ? .scanning : .notFound)
        if !foregroundSearch {
            // iOS requires a service filter while suspended. A previously
            // authenticated peripheral can also reconnect without advertising
            // this service or a local name. Never use an unverified identifier.
            if let verifiedPeer,
               let saved = radio.retrievePeripherals(withIdentifiers: [verifiedPeer]).first,
               matches(saved) {
                connect(saved, waitInBackground: true)
            } else {
                radio.scanForPeripherals(withServices: [Self.service], options: nil)
            }
            return
        }
        let window = searchPlan.window()
        let ticket = searchID
        // A Tesla may advertise the name only in a scan response and expose
        // 0x0211 only after connecting. Discard all unrelated discoveries.
        radio.scanForPeripherals(withServices: nil, options: [CBCentralManagerScanOptionAllowDuplicatesKey: true])
        work = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(window.search)) } catch { return }
            guard self?.finishWindow(ticket) == true else { return }
            do { try await Task.sleep(for: .seconds(window.rest)) } catch { return }
            guard let self, self.searchID == ticket, self.peer == nil else { return }
            self.foregroundSearch = false
            self.search()
        }
    }

    private func finishWindow(_ ticket: UUID) -> Bool {
        guard ticket == searchID, eligible, peer == nil, let radio, radio.state == .poweredOn else { return false }
        if radio.isScanning { radio.stopScan() }
        if useSystemConnection() { return false }
        if searchPlan.rounds == 1, Date().timeIntervalSince(lastKnownAttempt) > 90, let verifiedPeer,
           let saved = radio.retrievePeripherals(withIdentifiers: [verifiedPeer]).first, matches(saved) {
            lastKnownAttempt = Date()
            connect(saved)
            return false
        }
        phase(offeredPeer == nil ? .notFound : .systemCandidate)
        radio.scanForPeripherals(withServices: [Self.service], options: nil)
        return true
    }

    private func connect(_ device: CBPeripheral, waitInBackground: Bool = false, restoredLink: Bool = false) {
        guard eligible, peer == nil, Date() >= until,
              let radio, radio.state == .poweredOn, prepare() else { return }
        if radio.isScanning { radio.stopScan() }
        work?.cancel()
        offeredPeer = nil
        foregroundSearch = false
        searchID = UUID()
        reconnectingKnownPeer = waitInBackground
        phase(waitInBackground ? .scanning : .connecting)
        peer = device
        device.delegate = self
        let id = UUID()
        revision = id
        if restoredLink && device.state == .connected {
            device.discoverServices([Self.service])
        } else {
            // A system connection is not a connection to this app. Always
            // call connect for retrieved devices, even when iOS has a link.
            radio.connect(device, options: nil)
            if waitInBackground { lastKnownAttempt = Date(); return }
        }
        limitSetup(id)
    }

    private func limitSetup(_ id: UUID) {
        work?.cancel()
        work = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(14)) } catch { return }
            guard let self, self.revision == id, !self.started else { return }
            self.pause(.interrupted, seconds: 15)
        }
    }

    private func listen() {
        guard !started else { return }
        started = true
        phase(.checking)
        work?.cancel()
        waitedSince = Date()
        let id = revision
        work = Task { [weak self] in
            while !Task.isCancelled {
                guard let delay = self?.step(id) else { return }
                do { try await Task.sleep(for: .seconds(delay)) } catch { return }
            }
        }
    }

    private func step(_ id: UUID) -> TimeInterval? {
        guard revision == id, let app, let peer, let tx, let reader else { return nil }
        guard eligible, let token = app.fleetToken else { stop(); return nil }
        let now = Date()
        if let sent = writeAt, now.timeIntervalSince(sent) >= 7 {
            note(.lostWrite, reader.pending)
            pause(.interrupted, seconds: 6)
            return nil
        }
        if app.monitorPairing.inProgress {
            guard foreground, app.foreground else { cancelPairing(); return nil }
            if let intent = offerIntent, !mayOffer(intent, at: now) {
                cancelPairing(.notParked)
                return nil
            }
            if app.monitorPairing == .sending || now < resumeReading { return 0.1 }
        }
        if app.nearbyPhase == .streaming && !app.nearLive { phase(.stale) }
        if !app.monitorPairing.inProgress, let waitedSince, now.timeIntervalSince(waitedSince) > 30 {
            if app.nearbyProblem != pendingProblem { app.nearbyProblem = pendingProblem }
            pause(.stale, seconds: 30)
            return nil
        }
        if reader.pending == nil {
            if !writer.isEmpty { return 0.04 }
            if let action = pendingAction, action.channel != nil || (0..<6).contains(now.timeIntervalSince(awakeCheck)) {
                advanceAction(peer, tx: tx)
                return 0.015
            }
            if let deadline = styleRequestUntil, now >= deadline || !app.readingRadioStyle || !app.sceneActive || !app.nearLive {
                settleStyle()
            }
            let next = pendingAction == nil
                ? schedule.next(at: now, driving: app.nearDriving, active: app.sceneActive,
                                requestStyle: styleRequestUntil != nil, media: app.page == .media,
                                software: app.nearLive && (app.lastRadioPark.map { (0..<7).contains(now.timeIntervalSince($0)) } == true))
                : NearbyKind.body
            guard let kind = next else {
                return app.sceneActive ? 0.15 : 0.4
            }
            let proof = offerIntent != nil || app.monitorPairing == .confirming
            let request: NearbyKind = proof && kind != .body ? .proof : kind
            if request == .proof && app.monitorPairing == .confirming { phase(.checkingKey) }
            guard reader.start(request, at: now) else { pause(.interrupted, seconds: 10); return nil }
            if request == .appearance { sentStyleTicket = styleTicket }
        }
        // A notification can beat Core Bluetooth's write callback. Do not
        // consume a proof or switch transports while its last ACK is pending.
        if !writer.isEmpty { return 0.02 }
        let requested = reader.pending
        switch reader.poll(at: now, mtu: peer.maximumWriteValueLength(for: .withResponse)) {
        case .idle, .waiting: return 0.03
        case .write(let chunks):
            let free = writer.isEmpty
            writer.append(contentsOf: chunks)
            if free, let first = writer.first { peer.writeValue(first, for: tx, type: .withResponse) }
        case .timeout(let kind):
            note(.timeout, kind)
            if kind == .software {
                schedule.record(kind,at:now,available:false)
                return 0.1
            }
            // This branch is only reachable for a completed SDK read, never
            // an action or key offer. No write can be replayed from here.
            if pendingAction != nil || offerIntent != nil {
                pause(.interrupted, seconds: 6)
                return nil
            }
            if app.monitorPairing == .confirming && usingMonitor {
                guard reader.reset() else { cancelPairing(); return nil }
                schedule = NearbySchedule()
                resumeReading = now.addingTimeInterval(1.25)
                phase(.awaitingCard)
                return 0.15
            }
            if kind == .appearance { settleStyle() }
            if kind == .body {
                awakeCheck = .distantPast
                if missingProbe { pause(.interrupted, seconds: 6); return nil }
                missingProbe = true
            } else {
                unanswered += 1
                if unanswered >= 3 { pause(.interrupted, seconds: 6); return nil }
            }
            awaitingRecovery = true
            schedule.delayed(kind, at: now)
            return kind == .body ? 0.3 : 0.07
        case .awake:
            missingProbe = false
            awakeCheck = now
            schedule.record(.body, at: now, available: true)
            if offerIntent != nil { phase(.verifying) }
            else if app.monitorPairing == .confirming { phase(.checkingKey) }
            else if app.nearbyPhase == .checking { phase(.authorizing) }
        case .verified:
            if app.monitorPairing == .confirming, usingMonitor, offerIntent == nil {
                // A fresh authenticated challenge proves acceptance before
                // optional telemetry is available. It grants no control rights.
                note(.paired)
                app.nearbyKey = .verified
                finishPairing(.complete)
                phase(.reading)
                waitedSince = now
            } else if offerIntent != nil && app.monitorPairing == .locating {
                offerAfterProof()
            } else {
                pause(.unavailableKey, seconds: 60)
                return nil
            }
        case .missing(.appearance, _):
            if sentStyleTicket == styleTicket { settleStyle() }
        case .sample(.appearance,let data):
            if sentStyleTicket == styleTicket { settleStyle(data) }
        case .missing(.software, _):
            schedule.record(.software,at:now,available:false)
        case .sample(.software,let data):
            // Informational only. This probe cannot extend liveness, grant
            // permissions or publish an incomplete widget snapshot.
            let sample = NearbySample(kind:.software,data:data,token:token,now:now)
            schedule.record(.software,at:now,available:sample != nil)
            if let sample { app.observeVehicle(sample.car,token:token,now:now) }
        case .missing(let kind, let reason):
            if app.nearbyPhase == .authorizing { phase(.reading) }
            if kind == .drive || pendingProblem == nil { pendingProblem = reason }
            if kind == .drive && app.nearbyProblem != reason { app.nearbyProblem = reason }
            schedule.record(kind, at: now, available: false)
        case .sample(let kind, let data):
            if app.nearbyPhase == .authorizing { phase(.reading) }
            guard let sample = NearbySample(kind: kind, data: data, token: token, now: now) else {
                if kind == .drive || pendingProblem == nil { pendingProblem = .expired }
                if kind == .drive && app.nearbyProblem != .expired { app.nearbyProblem = .expired }
                schedule.record(kind, at: now, available: false)
                return 0.05
            }
            schedule.record(kind, at: now, available: true)
            if app.nearbyReadings.accept(sample, for: token) {
                if kind == .drive {
                    app.lastRadioMotion = (sample.car.owner, sample.car.carID, sample.time)
                    app.lastRadioPark = sample.explicitPark ? sample.time : nil
                    pendingProblem = nil
                    if app.nearbyProblem != nil { app.nearbyProblem = nil }
                }
                authenticated(peer.identifier, at: sample.time)
                if kind != .tires {
                    unanswered = 0
                    reconnects = 0
                    if awaitingRecovery { note(.recovered); awaitingRecovery = false }
                    else if app.nearbyPhase != .streaming { note(.connected) }
                    if app.nearbyPhase != .streaming {
                        app.stopAutomaticRead()
                        app.radioFirstUntil = .distantPast
                    }
                    if usingMonitor {
                        if app.nearbyKey != .verified { app.nearbyKey = .verified }
                        if driverFingerprint != nil && app.statusOptions.driverKey == true && app.driverLink != revision {
                            app.driverLink = revision
                        }
                        if app.monitorPairing == .confirming { finishPairing(.complete) }
                    }
                    waitedSince = now
                    phase(.streaming)
                    app.lastClock = now
                }
                app.shareDisplay(sample.car, for: token)
            }
        case .stop(let state):
            if state == .interrupted { note(.response, requested) }
            // Some software versions withhold individual categories. Keep
            // unrelated authenticated readings alive, back off this field
            // and never use a denied category as command confirmation.
            if state == .denied, let requested, app.nearLive,
               requested != .body, requested != .proof,
               app.nearbyReadings.samples.contains(where: {
                   $0.key != requested && $0.key != .tires && now.timeIntervalSince($0.value.time) < 12
               }) {
                if requested == .appearance { settleStyle() }
                else {
                    schedule.record(requested, at: now, available: false)
                    app.nearbyReadings.drop(requested)
                }
                return 0.05
            }
            if pendingAction != nil && state != .interrupted { finishAction(.cancelled) }
            if app.monitorPairing == .confirming, usingMonitor,
               [.unpaired, .unavailableKey, .interrupted, .denied].contains(state) {
                // The card/UI decision and propagation to infotainment are
                // asynchronous. Repeat only the read handshake, never the offer.
                guard writer.isEmpty, reader.reset() else { cancelPairing(); return nil }
                schedule = NearbySchedule()
                resumeReading = now.addingTimeInterval(1.75)
                phase(.awaitingCard)
                return 0.2
            }
            if app.monitorPairing.inProgress {
                finishPairing(state == .resting ? .notParked : .wrongVehicle)
                self.reader = nil
            }
            switch state {
            case .unavailableKey, .denied, .unpaired, .inactiveKey: pause(state, seconds: 300)
            case .resting: pause(state, seconds: 60)
            case .stale: pause(state, seconds: 45)
            default: pause(state, seconds: 12)
            }
            return nil
        }
        return 0.025
    }
}

extension NearbyMonitor: @preconcurrency CBCentralManagerDelegate {
    func centralManager(_ central: CBCentralManager, willRestoreState dict: [String:Any]) {
        guard central === radio else { return }
        let peers = dict[CBCentralManagerRestoredStatePeripheralsKey] as? [CBPeripheral] ?? []
        restored = peers.filter { matches($0) }
        for item in peers where !matches(item) { central.cancelPeripheralConnection(item) }
    }

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        guard central === radio else { return }
        if central.state == .poweredOn {
            central.registerForConnectionEvents(options: [.serviceUUIDs: [Self.service]])
            search(reset: true)
            return
        }
        clearLink()
        reader = nil
        until = .distantPast
        switch central.state {
        case .unauthorized:
            verifiedPeer = nil
            app?.nearbyHistory = nil
            app?.defaults.removeObject(forKey: NearbyHistory.key)
            phase(.permission)
        case .poweredOff: phase(.disabled)
        case .unsupported: phase(.unavailable)
        default: phase(.interrupted)
        }
    }

    func centralManager(_ central: CBCentralManager, connectionEventDidOccur event: CBConnectionEvent,
                        for peripheral: CBPeripheral) {
        guard central === radio, eligible, central.state == .poweredOn, event == .peerConnected,
              peer == nil, Date() >= until, prepare() else { return }
        if matches(peripheral) { connect(peripheral) }
        else if !useSystemConnection(), offeredPeer != nil { phase(.systemCandidate) }
    }

    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                        advertisementData: [String:Any], rssi RSSI: NSNumber) {
        guard central === radio, peer == nil, Date() >= until,
              (advertisementData[CBAdvertisementDataIsConnectable] as? NSNumber)?.boolValue != false,
              matches(peripheral, name: advertisementData[CBAdvertisementDataLocalNameKey] as? String) else { return }
        connect(peripheral)
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        guard central === radio, peripheral === peer, !started else { return }
        reconnectingKnownPeer = false
        phase(.connecting)
        limitSetup(revision)
        peripheral.discoverServices([Self.service])
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        guard central === radio, peripheral === peer else { return }
        note(.radio)
        pause(.interrupted, seconds: 12)
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        guard central === radio, peripheral === peer else { return }
        note(.radio)
        pause(.interrupted, seconds: 6)
    }
}

extension NearbyMonitor: @preconcurrency CBPeripheralDelegate {
    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard peripheral === peer else { return }
        guard error == nil, let service = peripheral.services?.first(where: { $0.uuid == Self.service }) else {
            pause(.unavailable, seconds: 60); return
        }
        peripheral.discoverCharacteristics([Self.transmit, Self.receive], for: service)
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        guard peripheral === peer, service.uuid == Self.service else { return }
        guard error == nil,
              let tx = service.characteristics?.first(where: { $0.uuid == Self.transmit }),
              let rx = service.characteristics?.first(where: { $0.uuid == Self.receive }),
              tx.properties.contains(.write),
              rx.properties.contains(.notify) || rx.properties.contains(.indicate) else {
            pause(.unavailable, seconds: 60); return
        }
        self.tx = tx
        self.rx = rx
        peripheral.setNotifyValue(true, for: rx)
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic, error: Error?) {
        guard peripheral === peer, characteristic === rx else { return }
        guard error == nil, characteristic.isNotifying else { pause(.interrupted, seconds: 15); return }
        listen()
    }

    func peripheral(_ peripheral: CBPeripheral, didWriteValueFor characteristic: CBCharacteristic, error: Error?) {
        guard peripheral === peer, characteristic === tx else { return }
        guard eligible, error == nil, !writer.isEmpty else {
            note(.lostWrite, reader?.pending)
            pause(.interrupted, seconds: 15)
            return
        }
        if app?.monitorPairing == .sending {
            guard let app, foreground, app.parkedForMonitor(at: Date()), UIApplication.shared.isProtectedDataAvailable else {
                cancelPairing()
                return
            }
        }
        writer.removeFirst()
        if !writer.isEmpty, let request = pendingAction, request.channel != nil,
           !readyToSend(request) { abortAction(); return }
        if let next = writer.first { peripheral.writeValue(next, for: characteristic, type: .withResponse) }
        else if app?.monitorPairing == .sending { awaitCard() }
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard peripheral === peer, characteristic === rx else { return }
        if let channel = pendingAction?.channel {
            guard eligible, error == nil, let value = characteristic.value, channel.receive(value, at: Date()) else {
                pause(.interrupted, seconds: 3); return
            }
            return
        }
        let pairing = app?.monitorPairing == .sending || app?.monitorPairing == .confirming
        guard eligible, error == nil, let value = characteristic.value, let reader,
              reader.receive(value, at: Date(), pairing: pairing) else {
            note(error == nil ? .data : .response, self.reader?.pending)
            pause(.interrupted, seconds: 12); return
        }
        if pairing, let issue = reader.issue { cancelPairing(issue) }
    }

    func peripheral(_ peripheral: CBPeripheral, didModifyServices invalidatedServices: [CBService]) {
        guard peripheral === peer, invalidatedServices.contains(where: { $0.uuid == Self.service }) else { return }
        note(.service)
        pause(.interrupted, seconds: 5)
    }
}
#endif

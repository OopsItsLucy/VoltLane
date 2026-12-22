import LocalAuthentication
import SwiftUI

enum Overlay: Identifiable, Equatable {
    case direct, nata, cars, keys, licenses, manual, wheelEditor, designEditor
    case command(TicketReference)
    case connectCar(UUID)
    case plan(PlanSheetSpec)
    case forget(Provider)
    case reset
    var id: String {
        switch self {
        case .direct: return "direct"
        case .nata: return "nata"
        case .cars: return "cars"
        case .keys: return "keys"
        case .licenses: return "licenses"
        case .manual: return "manual"
        case .wheelEditor: return "wheelEditor"
        case .designEditor: return "designEditor"
        case .command(let ref): return ref.id.uuidString
        case .connectCar(let id): return "car-" + id.uuidString
        case .plan(let item): return item.id.uuidString
        case .forget(let p): return "forget-" + p.rawValue
        case .reset: return "reset"
        }
    }
}
struct TicketReference: Equatable {
    let value: Ticket
    var id: UUID { value.id }
    static func == (lhs: Self, rhs: Self) -> Bool { lhs.id == rhs.id }
}
struct StoredReport: Codable {
    let data: DriveReport
    let checked: Date
    var profile: ReportProfile? = nil
    var link: String? = nil
}
struct Notice: Identifiable {
    let id = UUID()
    let text: String
    let symbol: String
}

@MainActor final class Garage: ObservableObject {
    @Published var language = AppLanguage.saved {
        didSet {
            let store = Strings.shared
            let previous = store.active
            store.active = language
            #if !LOCAL_VERIFICATION
            defaults.set(language.rawValue, forKey: AppLanguage.key)
            changedPreferences()
            #endif
            if store.active != previous {
                status = store.translatedNotice(status, from: previous)
                reportsHint = store.translatedNotice(reportsHint, from: previous)
                loginHint = store.translatedNotice(loginHint, from: previous)
                setupState = store.translatedNotice(setupState, from: previous)
                authError = store.translatedNotice(authError, from: previous)
                notice = nil
            }
        }
    }
    @Published var look = Look.restore() { didSet { look.store(); changedPreferences() } }
    var winterReceipt: (vehicle: String, reading: WinterReading)?
    private(set) var shortcutMemory = ShortcutMemory()
    @Published var vehicle = Telemetry.sample() {
        didSet {
            if oldValue.lastContact != vehicle.lastContact || oldValue.carID != vehicle.carID ||
                oldValue.source != vehicle.source || oldValue.owner != vehicle.owner {
                shortcutMemory.record(vehicle)
            }
            if vehicle.bodyEvidence != nil { learnBody(vehicle) }
            if vehicle.winterReading != nil { rememberWinter(vehicle) }
        }
    }
    var backPath = [GarageDestination]()
    @Published var cabinInput = CabinInput()
    var cabinWork: Task<Void, Never>?
    var cabinRun: UUID?
    @Published var page: Module = .overview {
        didSet { if oldValue == .climate && page != .climate { cancelCabinInput() } }
    }
    @Published var studioTab = 0
    @Published var localPlans: [LocalRoutine] = []
    @Published var planSaving = false
    @Published var planResult: PlanResult?
    @Published var shot: Shot = .studio
    @Published var serial = 0
    private(set) var returningHome = false
    @Published var flash = 0
    @Published var lockFeedback = 0
    private(set) var unlocking = false
    func lockSignal(_ ticket: Ticket) {
        unlocking = ticket.service == "unlock"
        lockFeedback &+= 1
    }
    @Published var replay = false
    @Published var energyPulse = EnergyPulse()
    @Published var firmwarePulse = FirmwarePulse()
    @Published var installAttempt: InstallationAttempt?
    @Published var updatePermission = UpdatePermission.unchecked
    var chargeReturn: Task<Void, Never>?
    var firmwareTask: Task<Void, Never>?
    @Published var tour = false
    @Published var immersive = false { didSet { if !immersive { tour = false } } }
    @Published var menuOpen = false
    @Published var choosingCamera = false
    @Published var overlay: Overlay?
    @Published var welcome = true
    @Published var notice: Notice?
    @Published var status = ""
    @Published var reportsHint = ""
    @Published var loginHint = ""
    @Published var pendingProfile: ReportProfile?
    @Published var authError = ""
    @Published var waiting = false
    @Published var signInStep: SignIn.Step = .device
    @Published var inFlight = false
    @Published var approvalBusy = false
    @Published var approvalMessage = ""
    @Published var controlEnabled = false {
        didSet { if !controlEnabled { extraControls = false } }
    }
    @Published var readBusy = false
    @Published var connecting = false
    @Published var cars: [CarChoice] = []
    @Published var signingID: String?
    @Published var setupState = ""
    @Published var personalReturn = ""
    @Published var setupInbox: SetupInbox?
    @Published var setupArrived = false
    var setupPacket: Data?
    var setupWatcher: Task<Void, Never>?
    var shareMatchingReport = false
    @Published var storedClient = ""
    @Published var storedDomain = ""
    @Published var regionUS = false
    @Published var setupRunning = false
    @Published var fleetSaved = false
    @Published var nataEnabled = false
    @Published var foreground = true
    @Published var lastClock = Date()
    @Published var validDevice = false
    @Published var showMap = false
    @Published var activity = [String]()
    var guardState: SessionGuard {
        var checked = vehicle
        if !isDemo { checked.admin = extraControls && vehicle.admin }
        // Nearby data can veto a stale Fleet command, never authorise one.
        if nearDriving { checked.parkedAt = nil; checked.driving = true }
        if requiresFleetCheck { checked.signedControl = false }
        return SessionGuard(
            vehicle: checked, generation: epoch,
            canControl: foreground
                && (vehicle.isDemo || (controlEnabled && validDevice && !connecting && !waiting && !setupRunning)))
    }
    var color: Color { look.palette }
    var highlight: Color { look.accent.uppercased() == "F1F4FA" ? .mintLight : color }
    var isDemo: Bool { vehicle.isDemo }
    var reportMode: Bool { vehicle.source == .reportOnly }
    var isFleet: Bool { vehicle.source == .tesla }
    var actionsAvailable: Bool { guardState.allowed && !inFlight && !approvalBusy }
    var linkTitle: String {
        if isDemo { return L("Demo") }
        if nearLive { return "Bluetooth" }
        if connecting { return L("Verbinde …") }
        if vehicle.source == .reportOnly { return L("Fahrbericht") }
        if !vehicle.connected || reportedOffline { return L("Offline") }
        if isFleet && vehicle.recentSleep { return L("Ruhemodus") }
        if isFleet && vehicle.partialLive { return L("Teilweise live") }
        if isFleet && !vehicle.isFresh && !vehicle.snapshotOnly { return L("Letzter Stand") }
        return vehicle.snapshotOnly ? L("Gespeichert") : "Tesla"
    }
    let defaults = UserDefaults.standard
    let reports = ReportReader()
    let signIn = SignIn()
    var epoch = UUID()
    var loginGeneration = UUID()
    @Published var credentials: [String: SessionToken] = [:]
    @Published var privateReport: StoredReport?
    var connectionWork: Task<Void, Never>?
    @Published var offlineObservation: OfflineObservation?
    @Published var preparation: ControlPreparation?
    var preparationWork: Task<Void, Never>?
    #if LOCAL_VERIFICATION
    var simulatedWakeDelay: (@MainActor (Int) async throws -> Void)?
    #endif
    #if LOCAL_VERIFICATION || (VOLTLANE_UI_TEST && targetEnvironment(simulator))
    var simulatedAction: (@MainActor (Ticket) throws -> Void)?
    var simulatedRadio: (@MainActor (Ticket, TeslaJob) async -> RadioOutcome)?
    var simulatedAuthentication: (@MainActor (Ticket) async -> Bool)?
    #endif
    var commandWork: Task<Void, Never>?
    var authWork: Task<Void, Never>?
    var pendingFleet: SessionToken?
    var cleaningReport = false
    var notificationTask: Task<Void, Never>?
    var authContext: LAContext?
    let settingsLink = SettingsLink()
    var trust: PreferencePair?
    var syncProfile: String?
    var syncKey: String?
    var versions = PreferenceVersions()
    var syncWork: Task<Void,Never>?
    var applyingPreferences = false
    @Published var linkPhase = SettingsLink.Phase.idle
    @Published var pairEnabled = false
    @Published var hasPair = false
    @Published var syncDate: Date?
    @Published var presetRevision = 0
    @Published var statusOptions = StatusOptions()
    var lastRadioMotion: (owner: String, car: String, at: Date)?
    var lastRadioPark: Date?
    var radioFirstUntil = Date.distantPast
    var automaticCache = false
    var studioWorkbench: Bool { overlay == .wheelEditor || overlay == .designEditor }
    var readingFleetStyle: UUID?
    @Published var styleProposal: StyleProposal?
    @Published var styleMessage = ""
    @Published var readingRadioStyle = false
    @Published var nearbyPhase = NearbyPhase.off
    @Published var nearbyProblem: NearbyProblem?
    @Published var nearbyKey = NearbyKeyStatus.fleet
    @Published var driverLink: UUID?
    @Published var monitorPairing = MonitorPairing.idle
    var pairingSheetOpen = false
    @Published var nearbyHistory: NearbyHistory?
    @Published var nearbyReadings = NearbyReadings()
    #if os(iOS) && !LOCAL_VERIFICATION
    let nearby = NearbyMonitor()
    #endif
    @Published var allowsActivities = true
    @Published var allowsRefresh = true
    @Published var activityFailed = false
    @Published var activityRunning = false
    @Published var scheduleFailed = false
    @Published var widgetWriteFailed = false
    @Published var cachePlan = CachedRefresh()
    @Published var sceneActive = false
    var nextAllowedFetch = Date.distantPast
    var liveWindowStart = Date()
    var nextPresenceCheck = Date.distantPast
    var needsReadback = false
    @Published var automaticRead = false
    @Published var checkingResult = false
    @Published var lastOutcome = ""
    var readbackTicket: Ticket?
    var useStandardData = false
    @Published var extraControls = false
    var lastReadTrigger = Date.distantPast
    var ready = false
    private var deferredRestore = false
    var loginsActive: Bool { fleetSaved || nataEnabled }
    let firstRun = "sf.didStart.v1"
    let primary = "sf.source.v1"

    #if LOCAL_VERIFICATION
    // Exercise the real SwiftUI view tree in a separate bundle without ever
    // restoring a signed-in session or initiating an external request.
    init(fixture: Void) {
        welcome = true
        configureReportReader()
    }
    #endif

    init() {
        shot = look.camera
        localPlans = LocalRoutine.load(defaults)
        welcome = !defaults.bool(forKey: firstRun)
        configureReportReader()
        #if VOLTLANE_UI_TEST && targetEnvironment(simulator)
        if installSimulatedFleet() { return }
        #endif
        #if os(iOS) && !LOCAL_VERIFICATION
        // A system refresh must not initialize a foreground session, load the
        // other account or mistake protected keychain data for a sign-out.
        if UIApplication.shared.applicationState == .background || !UIApplication.shared.isProtectedDataAvailable {
            deferredRestore = true
            foreground = false
            return
        }
        #endif
        #if !os(macOS)
        restoreLocalAccounts()
        #endif
    }
    #if os(macOS)
    // Mount SessionView (including foreground refresh and pairing) only
    // after the keychain is ready. A locked Mac is not a sign-out.
    @Published private(set) var accessState: MacVault.State?
    @Published private(set) var openingAccounts = false
    func openAccounts(allowing request: MacVault.State? = nil) async {
        guard !openingAccounts, accessState != .ready, request == nil || request == accessState else { return }
        openingAccounts = true
        defer { openingAccounts = false }
        let result = await Task.detached(priority: .userInitiated) { Vault.mac.open(allowing: request) }.value
        if result == .ready { restoreLocalAccounts() }
        accessState = result
    }
    #endif
    private func restoreLocalAccounts() {
        deferredRestore = false
        for p in [Provider.tesla] {
            let key = keyFor(p)
            if defaults.bool(forKey: key), let token = Vault.load(SessionToken.self, account: key),
                token.provider == p, !token.access.isEmpty
            {
                credentials[p.rawValue] = token
            }
        }
        signingID = CommandIdentity.localFingerprint()
        personalReturn = defaults.string(forKey: "sf.fleet.personalReturn.v1") ?? ""
        storedClient = defaults.string(forKey: "sf.client") ?? ""
        storedDomain = defaults.string(forKey: "sf.domain") ?? ""
        regionUS = defaults.bool(forKey: "sf.us")
        fleetSaved = credentials[Provider.tesla.rawValue] != nil
        nataEnabled = defaults.bool(forKey: "sf.nata")
        if nataEnabled {
            privateReport = Vault.load(StoredReport.self, account: "last.Report")
            // Releases through 1.2 verified one fixed heading and slot.
            // Retain that verified report privately, without linking it to any Tesla session.
            if privateReport != nil, privateReport?.profile == nil {
                privateReport?.profile = ReportProfile(name: "Snowflake", number: 1)
            }
        } else if defaults.bool(forKey: "sf.reportLoginPending") {
            clearReportCookies()
        }
        defer { restorePlateIfNeeded() }
        let previous = Provider(rawValue: defaults.string(forKey: primary) ?? "demo") ?? .demo
        if previous == .demo { return }
        if credentials[previous.rawValue] != nil || (previous == .reportOnly && nataEnabled) {
            vehicle = cachedVehicle(previous)
            addDirectReport()
        } else {
            vehicle = Telemetry(source: .reportOnly)
            status = L("Die Anmeldung ist nicht mehr verfügbar. Bitte erneut verbinden.")
            page = .connections
        }
    }

    func run() async {
        if !ready {
            if deferredRestore { restoreLocalAccounts() }
            ready = true
            #if !LOCAL_VERIFICATION
            preparePersonalLogin()
            #endif

            if isFleet {
                beginLiveMinute()
                setSelectionInfo()
                if let token = fleetToken { restoreRefresh(token) }
                #if VOLTLANE_PERSONAL_UPDATE && !LOCAL_VERIFICATION
                applyLocalRefreshChoice()
                applyLocalLiveChoice()
                #endif
                status = L("Wähle einen Abruf für dein Fahrzeug.")
                preferNearbyOnActivation()
                refreshIfDue()
            }
            if nataEnabled && !isDemo { readPrivate() }
        }
        while !Task.isCancelled {
            do { try await Task.sleep(for: .seconds(heartbeatInterval(at: Date()))) } catch { return }
            guard foreground else { continue }
            lastClock = Date()
            expireControlsIfNeeded()
            if !isDemo && nataEnabled && lastClock.timeIntervalSince(lastReadTrigger) >= 300 { readPrivate() }
            refreshIfDue()
        }
    }
    func life(_ phase: ScenePhase) {
        let returning = !foreground
        sceneActive = phase == .active
        #if os(iOS) && !LOCAL_VERIFICATION
        if !sceneActive { nearby.leaveForeground() }
        #endif
        if !sceneActive {
            cancelCabinInput()
            stopAutomaticRead()
            if readingRadioStyle || readingFleetStyle != nil { cancelStyleRead() }
        }
        if phase == .background {
            stopPreferences()
            foreground = false
            reports.loginVisibility(active: false)
            showMap = false
            authContext?.invalidate()
            if case .command = overlay { overlay = nil }
            if reports.busy && overlay != .nata {
                reports.stop()
                readBusy = false
                lastReadTrigger = .distantPast
            }
            if isFleet {
                pauseFleet()
                controlEnabled = false
                if !vehicle.snapshotOnly {
                    vehicle.connected = false
                    status = L("Beim Bedienen wird der Fahrzeugstatus geprüft.")
                }
            }
        } else if phase == .active {
            foreground = true
            if deferredRestore { restoreLocalAccounts() }
            if ready { resumePreferences() }
            #if os(iOS) && !LOCAL_VERIFICATION
            if ready { DisplayPublisher.shared.active(self) }
            #endif
            reports.loginVisibility(active: true)
            lastClock = Date()
            expireControlsIfNeeded()
            if returning && ready { preferNearbyOnActivation() }
            if ready { refreshIfDue() }
            if ready && !isDemo && nataEnabled && lastClock.timeIntervalSince(lastReadTrigger) >= 300 {
                readPrivate()
            }
        }
    }
    func enter(_ source: Provider, page next: Module = .overview) {
        guard source == .demo || source == .reportOnly || credentials[source.rawValue] != nil else { return }
        stopPreferences()
        pauseFleet()
        resetLiveSession()
        cancelAuthentication()
        epoch = UUID()
        controlEnabled = false
        showMap = false
        validDevice = false
        activity = []
        overlay = nil
        menuOpen = false
        immersive = false
        inFlight = false
        approvalBusy = false
        notice = nil
        #if os(iOS) && !LOCAL_VERIFICATION
        if source != .tesla && !statusOptions.owner.isEmpty { DisplayPublisher.shared.clear(retainChoice: true) }
        #endif
        vehicle = source == .demo ? .sample() : cachedVehicle(source)
        if source != .demo { addDirectReport() }
        status = ""
        authError = ""
        welcome = false
        backPath.removeAll()
        page = next
        defaults.set(true, forKey: firstRun)
        defaults.set(source.rawValue, forKey: primary)
        camera(look.camera)
        if source == .tesla {
            setSelectionInfo()
            if let token = fleetToken { restoreRefresh(token) }
            addDirectReport()
            status = L("Wähle einen Abruf. Tesla kann dafür Gebühren berechnen.")
        }
        if nataEnabled && source != .demo && Date().timeIntervalSince(lastReadTrigger) >= 300 { readPrivate() }
    }
    func currentCamera(for module: Module) -> Shot {
        switch module {
        case .control: return .top
        case .energy: return .port
        case .climate: return .climate
        case .safety: return .rear
        default: return look.camera
        }
    }
    func showPage(_ module: Module, inspector: Int) {
        if module == .personalize { studioTab = (0...3).contains(inspector) ? inspector : 0 }
        if let job = preparation, page != module { cancelPreparation(job.id) }
        menuOpen = false
        immersive = false
        lastClock = Date()
        page = module
        if module != .media { showMap = false }
        camera(currentCamera(for: module))
    }
    func camera(_ target: Shot, returning: Bool = false) {
        chargeReturn?.cancel()
        chargeReturn = nil
        returningHome = returning
        tour = false
        replay = false
        shot = target
        serial &+= 1
    }
    func performShortcut(_ action: Quick) {
        switch action {
        case .charge: go(.energy)
        case .planner: go(.planner)
        case .tires:
            go(.safety)
            camera(.tires)
        case .journeys: go(.journeys)
        case .media: go(.media)
        case .climate:
            if can(.change(.climate)) { request(.change(.climate)) }
            else {
                go(.climate)
                if isFleet { useControl(.climate, desired: visibleCar.flag(.climate) != true) }
            }
        default:
            if let key = action.key, can(.change(key)) {
                request(.change(key))
            } else {
                go(action == .sentry ? .safety : action == .defrost ? .climate : .control)
                if isFleet, let key = action.key {
                    useControl(key, desired: key == .defrost ? visibleCar.flag(key) != true : nil)
                }
            }
        }
    }
    func pin(_ action: String) {
        if action.hasPrefix("idle-view:") {
            guard Int(action.dropFirst(10)) == serial, !tour else { return }
            camera(immersive ? look.camera : currentCamera(for: page), returning: true)
            return
        }
        switch action {
        case "reset-view":
            camera(immersive ? look.camera : currentCamera(for: page), returning: true)
        case "manual":
            chargeReturn?.cancel()
            chargeReturn = nil
            replay = false
            tour = false
            if shot == .tires { shot = .top }
            if shot == .plate { shot = .rear }
            if shot == .rim { shot = .side }
        case "pin-trunk":
            go(.control)
            camera(.rear)
        case "pin-frunk":
            go(.control)
            camera(.front)
        case "pin-climate": go(.climate)
        case "pin-guard": go(.control)
        case "pin-charge": go(.energy)
        default: break
        }
    }
    func announce(_ text: String, _ symbol: String = "info.circle") {
        let item = Notice(text: text, symbol: symbol)
        notificationTask?.cancel()
        notice = item
        notificationTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 5_500_000_000)
            if !Task.isCancelled, self?.notice?.id == item.id { self?.notice = nil }
        }
    }
    func record(_ message: String) {
        activity.insert(timeLabel(Date()) + "  ·  " + message, at: 0)
        if activity.count > 6 { activity.removeLast() }
    }
    func can(_ request: Request) -> Bool {
        guard !inFlight && !approvalBusy else { return false }
        // Avoid constructing localized errors for every disabled row.
        guard (driverLink != nil && request.target.radioGroup != nil) || guardState.allowed else { return false }
        return (try? preparePreferred(request)) != nil
    }
    func request(_ req: Request) {
        guard overlay == nil, !networkBusy, isDemo || sceneActive else { return }
        stopAutomaticRead()
        if isFleet && req == .change(.wake) { beginPreparation(); return }
        do { submitIntent(try preparePreferred(req)) }
        catch { announce(message(error)) }
    }
    func submitIntent(_ ticket: Ticket) {
        guard overlay == nil, !networkBusy, ticket.target != .wake else { return }
        stopAutomaticRead()
        approvalMessage = ""
        if ticket.needsReview { overlay = .command(.init(value: ticket)) }
        else { execute(ticket, word: "", reviewed: false) }
    }
    func message(_ error: Error) -> String {
        (error as? SnowError)?.message ?? L("Vorgang unterbrochen. Bitte erneut versuchen.")
    }
    func approve(_ t: Ticket, word: String) {
        guard case .command(let ref) = overlay, ref.id == t.id else { return }
        execute(ref.value, word: word, reviewed: true)
    }
    private func accepts(_ t: Ticket, reviewed: Bool) -> Bool {
        guard t.nonce == epoch, foreground, t.needsReview == reviewed else { return false }
        if reviewed { return overlay?.id == t.id.uuidString }
        return overlay == nil
    }
    private func authenticate(_ t: Ticket) async throws {
        #if LOCAL_VERIFICATION || (VOLTLANE_UI_TEST && targetEnvironment(simulator))
        guard await simulatedAuthentication?(t) == true else {
            throw SnowError(L("Gerätebestätigung fehlt. Es wurde nichts gesendet."))
        }
        #else
        let context = LAContext()
        authContext = context
        context.localizedCancelTitle = L("Abbrechen")
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: nil) else {
            throw SnowError(L("Richte zuerst eine Geräteentsperrung ein."))
        }
        do {
            guard try await context.evaluatePolicy(
                .deviceOwnerAuthentication, localizedReason: t.title + " · VoltLane")
            else { throw SnowError(L("Nicht bestätigt.")) }
        } catch { throw SnowError(L("Gerätebestätigung fehlt. Es wurde nichts gesendet.")) }
        #endif
    }
    private func execute(_ t: Ticket, word: String, reviewed: Bool) {
        guard !networkBusy, accepts(t, reviewed: reviewed) else { return }
        approvalBusy = true
        approvalMessage = ""
        let originalPage = page
        commandWork = Task { [weak self] in
            guard let self else { return }
            var accepted = false
            var handledPlan = false
            defer {
                self.approvalBusy = false
                self.authContext = nil
                self.commandWork = nil
                if !self.isDemo && !handledPlan && self.epoch == t.nonce && self.vehicle.afterSubmission {
                    self.readBack(accepted ? t : nil)
                }
            }
            do {
                _ = try self.revalidate(t, word: word)
                guard self.accepts(t, reviewed: reviewed), self.page == originalPage else { return }
                if t.authenticate && !self.isDemo { try await self.authenticate(t) }
                guard self.accepts(t, reviewed: reviewed), self.page == originalPage, !self.inFlight,
                      !Task.isCancelled else { return }
                let ticket = try self.revalidate(t, word: word)
                self.overlay = nil
                self.approvalMessage = ""
                if self.isDemo {
                    self.vehicle.simulate(ticket)
                    if self.cabinInput.issued == t.id { self.cabinInput.accepted = t.id }
                    if let target = ticket.departureTarget, ticket.target == .plans {
                        self.vehicle[.climate]?.attributes["temperature"] = target.value
                        self.vehicle[.climate]?.attributes["passenger_temperature"] = target.value
                    }
                    self.record(L("Demo · ") + ticket.title)
                    if ticket.target == .flash { self.flash &+= 1 }
                    if ticket.target == .locked { self.lockSignal(ticket) }
                    if ticket.target == .trunk { self.camera(.rear) }
                    if ticket.target == .frunk { self.camera(.studio) }
                    self.announce(L("Demo · ") + ticket.title, "checkmark.circle")
                    return
                }
                if ticket.target == .plans || ticket.departureTarget != nil {
                    handledPlan = true
                    try await self.sendAndVerifyPlan(ticket)
                    return
                }
                if ticket.radioLink != nil { try await self.submitLocal(ticket, word: word) }
                else { try await self.submitToFleet(ticket, word: word) }
                if self.cabinInput.issued == t.id { self.cabinInput.accepted = t.id }
                accepted = true
            } catch {
                if self.epoch == t.nonce {
                    self.inFlight = false
                    if self.overlay != nil {
                        self.approvalMessage = self.message(error)
                    } else {
                        self.announce(self.message(error))
                    }
                }
            }
        }
    }
    func cancelTicket() {
        authContext?.invalidate()
        approvalMessage = ""
        overlay = nil
    }
    var canReplayDemoCable: Bool {
        isDemo && !look.reduce && (vehicle.plugged || vehicle.flag(.chargePort) == true)
    }
    func replayDemoCable() {
        guard canReplayDemoCable else { return }
        camera(.port)
        replay = true
    }
    func tryCable() {
        guard isDemo else { return }
        vehicle.simulatePlug()
        camera(vehicle.plugged ? .port : .rear)
        replay = vehicle.plugged && !look.reduce
    }
}

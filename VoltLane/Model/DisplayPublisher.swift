#if os(iOS) && !LOCAL_VERIFICATION
import ActivityKit
import BackgroundTasks
import UIKit
import WidgetKit

/// ActivityKit runs in the app. The extension has no network code and cannot
/// see Tesla credentials. A background refresh is a single cache-only GET.
@MainActor final class DisplayPublisher {
    static let shared = DisplayPublisher()
    static var refreshID: String { (Bundle.main.bundleIdentifier ?? LaneBoard.scheme) + ".status-refresh" }
    typealias Card = Activity<LaneActivity>

    private var current: LaneBoard?
    private var activeID: UUID?
    private var pendingUpdate: Task<Void, Never>?
    private var generation = UUID()
    private var scheduled: Date?
    private var expiry: Task<Void, Never>?
    private var expiresAt: Date?
    private let defaults = UserDefaults.standard
    private weak var client: Garage?
    private let dismissedKey = "voltlane.dismissed.status"
    private var lastWidget: LaneBoard?
    private var lastActivity: LaneBoard?
    private var lastReload = Date.distantPast
    private var currentOptions: StatusOptions?

    private var cards: [Card] {
        Card.activities.filter { $0.activityState == .active || $0.activityState == .stale }
    }

    private func persist(_ options: StatusOptions) {
        currentOptions = options
        if let d = try? PropertyListEncoder().encode(options) { defaults.set(d, forKey: StatusOptions.key) }
        if let client, client.statusOptions != options { client.statusOptions = options }
    }

    func attach(_ app: Garage) {
        guard app.isFleet, app.cachePlan.matches(app.fleetToken) else { return }
        let binding = app.cachePlan.binding
        let saved = defaults.data(forKey: StatusOptions.key)
        var options = StatusOptions.restore(binding: binding, data: saved)
        #if VOLTLANE_PERSONAL_UPDATE && !targetEnvironment(simulator)
        let once = "voltlane.personal.status14"
        if !defaults.bool(forKey: once), CommandLine.arguments.contains("--voltlane-status14") {
            options.widgets = true
            options.activities = true
            options.charging = true
            options.air = true
            options.guardMode = true
            options.background = true
            defaults.set(true, forKey: once)
        }
        #endif
        #if VOLTLANE_NEARBY_UPDATE && !targetEnvironment(simulator)
        let installMarker = "voltlane.personal.near16"
        if !defaults.bool(forKey: installMarker), CommandLine.arguments.contains("--voltlane-near16") {
            if options.nearby == nil { options.nearby = true }
            defaults.set(true, forKey: installMarker)
        }
        #endif
        if let old = saved.flatMap({ try? PropertyListDecoder().decode(StatusOptions.self, from: $0) }),
           old.owner != binding { clear() }
        client = app
        activeID = options.session
        persist(options)
        app.nearby.configure(app)
        let existing = cards.first { $0.attributes.session == options.session }
        let stored = options.widgets && saved != nil ? DashboardStore.load() : nil
        var board = stored ?? existing?.content.state ?? LaneBoard(language: app.language.language.rawValue, accent: app.look.accent)
        if let card = existing?.content.state {
            // A newer off measurement must win over the pre-update card.
            if let battery = card.battery, battery.date > (board.battery?.date ?? .distantPast) { board.battery = battery }
            if let air = card.air, air.date > (board.air?.date ?? .distantPast) { board.air = air }
            if let sentry = card.sentry, sentry.date > (board.sentry?.date ?? .distantPast) { board.sentry = sentry }
        }
        current = board
        app.allowsActivities = ActivityAuthorizationInfo().areActivitiesEnabled
        app.allowsRefresh = UIApplication.shared.backgroundRefreshStatus == .available
        refreshStyle(app, force: true)
    }

    func clear(retainChoice: Bool = false) {
        expiry?.cancel()
        expiresAt = nil
        client?.nearby.stop()
        defaults.removeObject(forKey: NearbyHistory.key)
        client?.statusOptions = StatusOptions()
        client = nil
        cancelSchedule()
        generation = UUID()
        pendingUpdate?.cancel()
        let old = cards
        pendingUpdate = Task {
            for card in old { await card.end(nil, dismissalPolicy: .immediate) }
        }
        current = nil
        activeID = nil
        currentOptions = nil
        lastActivity = nil
        lastWidget = nil
        if !retainChoice { defaults.removeObject(forKey: StatusOptions.key) }
        defaults.removeObject(forKey: dismissedKey)
        StudioPortrait.clear()
        DashboardStore.store(nil)
        WidgetCenter.shared.reloadTimelines(ofKind: LaneBoard.kind)
    }

    func active(_ app: Garage) {
        guard client === app, app.statusOptions.session == activeID else { return }
        app.allowsActivities = ActivityAuthorizationInfo().areActivitiesEnabled
        app.allowsRefresh = UIApplication.shared.backgroundRefreshStatus == .available
        app.nearby.configure(app)
        syncToSystem(allowStart: true)
    }

    func refreshStyle(_ app: Garage, force: Bool = false) {
        guard client === app, var board = current else { return }
        board.accent = app.look.accent
        board.language = app.language.language.rawValue
        if force || board != current {
            current = board
            syncToSystem(allowStart: app.sceneActive, force: true)
        }
    }

    func change(_ options: StatusOptions, app: Garage) {
        guard client === app, activeID == options.session, options.owner == app.cachePlan.binding else { return }
        let old = currentOptions
        if !options.widgets && old?.widgets == true { StudioPortrait.clear() }
        if options.activities && old?.activities == false { defaults.removeObject(forKey: dismissedKey) }
        persist(options)
        if options.nearby != old?.nearby { app.nearby.configure(app) }
        if let token = app.fleetToken {
            current?.absorb(app.vehicle, session: token, now: Date())
        }
        syncToSystem(allowStart: app.sceneActive, force: true)
    }

    func publish(_ car: Telemetry, token: SessionToken, from app: Garage) {
        guard client === app, activeID == app.statusOptions.session, var opts = currentOptions,
              token.vin == car.carID, token.identity == car.owner else { return }
        let now = Date()
        var board = current ?? LaneBoard(language: app.language.language.rawValue, accent: app.look.accent)
        board.absorb(car, session: token, now: now)
        opts.observe(board, vehicle: car, token: token, now: now)
        // Do not publish a charge reading again for each speed sample.
        let changed = board.measurements != current?.measurements
            || opts.cycle?.done != currentOptions?.cycle?.done
            || (board != current && current?.outdated(at: now) == true && !board.outdated(at: now))
        let tick = now.timeIntervalSince(opts.lastObserved ?? .distantPast) >= 15
        current = board
        if changed || tick {
            opts.lastObserved = now
            persist(opts)
            syncToSystem(allowStart: app.sceneActive)
        } else {
            // Keep the most recent driving evidence in the host process.
            currentOptions = opts
        }
    }

    private func writeWidget(_ options: StatusOptions, _ board: LaneBoard, force: Bool) {
        let widget = options.widget(board)
        guard force || widget != lastWidget else { return }
        let changed = widget?.battery?.charging != lastWidget?.battery?.charging
            || widget?.air?.running != lastWidget?.air?.running
            || widget?.sentry?.armed != lastWidget?.sentry?.armed
            || widget?.battery?.level != lastWidget?.battery?.level
            || widget?.battery?.limit != lastWidget?.battery?.limit
            || widget?.air?.target != lastWidget?.air?.target
            || widget?.air?.mode != lastWidget?.air?.mode
            || widget?.air?.inside?.rounded() != lastWidget?.air?.inside?.rounded()
        let age = Date().timeIntervalSince(lastReload)
        guard force || changed || age >= (widget?.active == true ? 50 : 300) else { return }
        guard DashboardStore.store(widget) else {
            if options.widgets { client?.widgetWriteFailed = true }
            return
        }
        client?.widgetWriteFailed = false
        lastWidget = widget
        lastReload = Date()
        WidgetCenter.shared.reloadTimelines(ofKind: LaneBoard.kind)
    }

    private func syncToSystem(allowStart: Bool, force: Bool = false) {
        guard let options = currentOptions, let board = current?.bounded(at: Date()) else { return }
        writeWidget(options, board, force: force)
        let revision = UUID()
        generation = revision
        let previous = pendingUpdate
        pendingUpdate = Task { [weak self] in
            await previous?.value
            guard let self, self.generation == revision, !Task.isCancelled else { return }
            await self.syncActivity(board, options: options, revision: revision, allowStart: allowStart)
        }
    }

    private func syncActivity(_ board: LaneBoard, options: StatusOptions, revision: UUID, allowStart: Bool) async {
        let existing = cards.first { $0.attributes.session == options.session }
        for other in cards where other.id != existing?.id {
            await other.end(nil, dismissalPolicy: .immediate)
        }
        guard generation == revision else { return }
        let now = Date()
        guard ActivityAuthorizationInfo().areActivitiesEnabled,
              let state = options.activity(board, at: now, running: existing != nil) else {
            planExpiry(nil)
            if let existing { await existing.end(nil, dismissalPolicy: .immediate) }
            guard generation == revision else { return }
            cancelSchedule()
            lastActivity = nil
            defaults.removeObject(forKey: dismissedKey)
            client?.activityRunning = false
            return
        }
        let content = ActivityContent(state: state, staleDate: state.liveDeadline, relevanceScore: 80)
        if let existing {
            if lastActivity != state || existing.content.state != state { await existing.update(content) }
        } else {
            // Dismissing from the Lock Screen opts out of this uninterrupted
            // session. Wait until it ends, or the owner explicitly re-enables it.
            guard allowStart, UIApplication.shared.applicationState == .active,
                  defaults.string(forKey: dismissedKey) != options.session.uuidString else {
                planExpiry(nil)
                cancelSchedule()
                client?.activityRunning = false
                return
            }
            do {
                _ = try Card.request(attributes: LaneActivity(session: options.session), content: content, pushType: nil)
            } catch {
                client?.activityFailed = true
                return
            }
        }
        guard generation == revision else { return }
        defaults.set(options.session.uuidString, forKey: dismissedKey)
        lastActivity = state
        client?.activityFailed = false
        client?.activityRunning = true
        // This timer is an optimisation while the app can run. ActivityKit's
        // staleDate also protects the presentation when iOS suspends the host.
        // The oldest category expiring must not hide another, fresher one.
        if let due = state.liveDeadline, due > now {
            planExpiry(due)
        } else {
            planExpiry(state.activeTimes.map { $0.addingTimeInterval(LaneBoard.activityLimit) }.filter { $0 > now }.min())
        }
        schedule(options)
    }

    private func planExpiry(_ date: Date?) {
        guard date != expiresAt else { return }
        expiresAt = date
        expiry?.cancel()
        expiry = nil
        guard let date else { return }
        expiry = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(max(0.05, date.timeIntervalSinceNow + 0.02))) }
            catch { return }
            guard !Task.isCancelled, self?.expiresAt == date else { return }
            self?.expiresAt = nil
            self?.syncToSystem(allowStart: false)
        }
    }

    private func cancelSchedule() {
        scheduled = nil
        BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: Self.refreshID)
    }

    private func schedule(_ options: StatusOptions) {
        guard options.canSchedule else { cancelSchedule(); return }
        let now = Date()
        let date = max(options.earliest(at: now), now.addingTimeInterval(60))
        if let scheduled, abs(scheduled.timeIntervalSince(date)) < 45 { return }
        let request = BGAppRefreshTaskRequest(identifier: Self.refreshID)
        request.earliestBeginDate = date
        do {
            try BGTaskScheduler.shared.submit(request)
            scheduled = date
            client?.scheduleFailed = false
        } catch {
            scheduled = nil
            client?.scheduleFailed = true
        }
    }

    func refreshInBackground() async {
        scheduled = nil
        guard UIApplication.shared.applicationState != .active, !Task.isCancelled,
              let data = defaults.data(forKey: StatusOptions.key),
              var options = try? PropertyListDecoder().decode(StatusOptions.self, from: data),
              options.canSchedule, let card = cards.first(where: { $0.attributes.session == options.session }) else { return }
        let now = Date()
        guard options.activity(card.content.state, at: now, running: true) != nil else {
            await card.end(nil, dismissalPolicy: .immediate)
            defaults.removeObject(forKey: dismissedKey)
            client?.activityRunning = false
            return
        }
        guard client?.nearLive != true, options.ready(at: now, visibleActivity: true, activeScene: client?.sceneActive ?? false) else {
            schedule(options)
            return
        }
        // Never change WhenUnlocked keychain protection. Never refresh a
        // credential or wake a car from here. A locked cold launch may skip.
        let token = client?.fleetToken ?? Vault.load(SessionToken.self, account: "store.tesla")
        guard let token, token.expires.timeIntervalSinceNow > 40,
              CachedRefresh.restore(token, from: nil).binding == options.owner,
              defaults.string(forKey: "sf.source.v1") == Provider.tesla.rawValue,
              Date() >= (client?.cachePlan.retryAfter ?? .distantPast) else {
            options.retryDate = now.addingTimeInterval(LaneBoard.updateMinimum)
            persist(options)
            schedule(options)
            return
        }
        options.lastBackground = now
        options.retryDate = nil
        persist(options)
        schedule(options)
        do {
            var car = try await Fleet.data(token, cached: true)
            guard !Task.isCancelled, options == currentOptions, card.activityState == .active || card.activityState == .stale,
                  client?.sceneActive != true, car.carID == token.vin, car.snapshotOnly else { return }
            car.owner = token.identity ?? ""
            activeID = options.session
            if let client {
                client.observeVehicle(car, token:token)
                if client.updatePermission == .allowed { await client.firmwareTask?.value }
            } else {
                await FirmwareAlerts.absorbBackground(car, token:token, binding:options.owner)
            }
            var board = current ?? (options.widgets ? DashboardStore.load() : nil) ?? card.content.state
            let observed = Date()
            board.absorb(car, session: token, now: observed)
            options.observe(board, vehicle: car, token: token, now: observed)
            persist(options)
            current = board
            syncToSystem(allowStart: false, force: true)
            await pendingUpdate?.value
        } catch {
            guard !Task.isCancelled, options == currentOptions else { return }
            if (error as? SnowError)?.status == 429 {
                options.retryDate = Date().addingTimeInterval(LaneBoard.updateMinimum)
                persist(options)
                schedule(options)
            }
        }
    }
}

@MainActor extension Garage {
    func changeStatus(_ key: WritableKeyPath<StatusOptions, Bool>, to value: Bool) {
        var next = statusOptions
        next[keyPath: key] = value
        DisplayPublisher.shared.change(next, app: self)
    }
}
#endif

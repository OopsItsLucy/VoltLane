import AppKit
import SwiftUI
import WebKit

extension RenderCheck {
    @MainActor static func nativeChecks() async throws {
        func expect(_ success: Bool, _ what: String) throws {
            if !success { throw SnowError("UI fixture: " + what) }
        }
        let expected: [(AppLanguage, String, String, String)] = [
            (.de, "Übersicht", "FAHREN", "TOR"), (.en, "Overview", "DRIVE", "GATE"),
            (.fr, "Aperçu", "CONDUIRE", "PORTAIL"), (.es, "Resumen", "CONDUCIR", "PORTÓN"),
            (.it, "Panoramica", "GUIDA", "CANCELLO"), (.nl, "Overzicht", "RIJDEN", "POORT"),
            (.pt, "Resumo", "CONDUZIR", "PORTÃO"),
        ]
        let preview = Telemetry.sample()
        var model = preview
        for door in [Entity.doorFL, .doorFR, .doorRL, .doorRR] {
            model.toggleDemoDoor(door)
            try expect(model.flag(door) == true && model.flag(.locked) == false, "local door and lock")
            model.toggleDemoDoor(door)
            try expect(model.flag(door) == false && model.flag(.locked) == false, "no automatic relocking")
        }
        model = preview
        model.toggleDemoDoor(.locked)
        try expect(model.flag(.locked) == true, "ignore non-door target")
        model.source = .tesla
        model.toggleDemoDoor(.doorFL)
        try expect(model.flag(.doorFL) == false && model.flag(.locked) == true, "real door is read-only")

        let gate = SessionGuard(vehicle: preview, generation: UUID(), canControl: true)
        let languageTest = Garage(fixture: ())
        var guideTitles = Set<String>()
        for (locale, title, drive, gateWord) in expected {
            languageTest.language = locale
            let manual = ManualSection.all
            try expect(
                manual.count == 15 && manual.allSatisfy { !$0.rows.isEmpty }, "complete guide " + locale.rawValue)
            let clock = PlanClock.current
            let reference = DateFormatter()
            reference.locale = locale.locale
            reference.timeZone = TimeZone(secondsFromGMT: 0)
            reference.setLocalizedDateFormatFromTemplate("jmm")
            for minute in [0, 5, 450, 719, 720, 725, 780, 1320, 1439] {
                let shown = Routine.wall(minute)
                let expectedTime = reference.string(from: Date(timeIntervalSinceReferenceDate: Double(minute) * 60))
                try expect(shown == expectedTime, "matching time for " + locale.rawValue)
                let cycle = clock.twelveHour ? 12 : 24
                try expect(clock.replacingHour((minute / 60) % cycle, in: minute) == minute, "24h value preserved")
                if clock.twelveHour {
                    try expect(shown.contains(clock.period(minute)) && clock.hour(0) == "12", "AM/PM")
                }
            }
            try expect(guideTitles.insert(manual[0].title).inserted, "distinct guide " + locale.rawValue)
            try expect(manual.contains { $0.matches("vehicle_device_data") }, "Fleet scope in help")
            try expect(Module.overview.title == title, "language \(locale.rawValue) got \(Module.overview.title)")
            try expect(L("Platz {0} · {1}", "{1}", "test").hasSuffix("{1} · test"), "literal placeholders")
            try expect(digits(123.4, 1).contains(locale.locale.decimalSeparator ?? "."), "number formatting")
            for (target, answer) in [(Entity.homeLink, gateWord), (.keyless, drive)] {
                let ticket = try gate.prepare(.change(target))
                try expect(ticket.authenticate && ticket.checkWord == answer, "local confirmation")
                try expect((try? gate.validate(ticket, word: "x")) == nil, "invalid response")
                try expect((try? gate.validate(ticket, word: answer.lowercased())) != nil, "local word")
                if locale != .de {
                    try expect(
                        (try? gate.validate(ticket, word: target == .keyless ? "FAHREN" : "TOR")) == nil,
                        "foreign word")
                }
            }
        }
        languageTest.language = .de
        print("7 languages · offline guides, menu, numbers, placeholders and 14 confirmation prompts checked.")
        try expect(ManualSection.all.count >= 10, "embedded manual")
        try expect(ManualSection.all.contains { $0.matches("Entwicklermodus") }, "help search")
        try expect(!ManualSection.all.contains { $0.matches("zz004_notfound") }, "empty results")
        let g = Garage(fixture: ())
        try expect(g.isDemo && g.welcome && !g.loginsActive && !g.controlEnabled, "initial state")
        g.welcome = false
        let liveID = g.epoch
        let newCharge = g.vehicle.charging
        g.tryCable()
        try expect(g.shot == .rear && !g.vehicle.charging && !g.vehicle.plugged && newCharge, "remove cable")
        g.tryCable()
        try expect(g.shot == .port && g.vehicle.plugged && g.vehicle.charging, "connect cable")
        g.pin("pin-guard")
        try expect(g.page == .control && g.shot == .top && g.overlay == nil, "access pin opens the door tab")
        g.pin("pin-trunk")
        try expect(g.overlay == nil && g.page == .control, "no direct actuation")
        g.go(.personalize, inspector: 2)
        try expect(g.studioTab == 2, "cost and mileage deep link")
        g.go(.personalize)
        try expect(g.studioTab == 0, "default design page")
        g.request(.change(.frunk))
        guard case .command(let ref) = g.overlay else { throw SnowError("frunk review missing") }
        try expect(g.vehicle.flag(.frunk) == false, "frunk not opened before approval")
        g.cancelTicket()
        g.approve(ref.value, word: "")
        try expect(g.vehicle.flag(.frunk) == false && !g.approvalBusy, "cancelled access")
        g.request(.change(.locked))
        try expect(g.overlay == nil, "no redundant switch sheet")
        for _ in 0..<20 where g.approvalBusy { try await Task.sleep(nanoseconds: 5_000_000) }
        try expect(
            g.vehicle.flag(.locked) == false && g.activity.count == 1 && g.overlay == nil, "isolated demo acceptance")
        g.request(.change(.trunk))
        g.life(.background)
        try expect(g.overlay == nil && !g.actionsAvailable && !g.foreground, "background revocation")
        g.life(.active)
        try expect(
            g.actionsAvailable && g.epoch == liveID && g.connectionWork == nil && g.credentials.isEmpty,
            "no connection in demo")
        // A preview never writes anything until the explicit confirmation.
        g.go(.planner)
        g.editPlan(.morning)
        guard case .plan(let draft) = g.overlay else { throw SnowError("plan editor missing") }
        try expect(draft.timing.first == 480, "free suggestion")
        let proposed = try g.vehicle.newPlan(draft.timing)
        try g.confirmPlan(.create(proposed), spec: draft)
        try expect(g.overlay == nil, "plan save is an explicit action")
        for _ in 0..<40 where g.approvalBusy { try await Task.sleep(nanoseconds: 5_000_000) }
        try expect(g.vehicle.plans?.items.last == proposed && g.overlay == nil, "plan created in demo only")
        g.editPlan(proposed.timing, existing: proposed)
        guard case .plan(let edit) = g.overlay else { throw SnowError("missing edit") }
        var paused = proposed
        paused.timing.enabled = false
        try g.confirmPlan(.revise(proposed, paused), spec: edit)
        try expect(g.overlay == nil, "reversible plan revision saves directly")
        for _ in 0..<40 where g.approvalBusy { try await Task.sleep(nanoseconds: 5_000_000) }
        try expect(g.vehicle.plans?.items.last == paused, "plan paused")
        g.editPlan(paused.timing, existing: paused)
        guard case .plan(let removal) = g.overlay else { throw SnowError("missing removal") }
        try g.confirmPlan(.remove(paused), spec: removal)
        guard case .command(let remove) = g.overlay else { throw SnowError("missing removal confirmation") }
        g.approve(remove.value, word: "")
        for _ in 0..<40 where g.approvalBusy { try await Task.sleep(nanoseconds: 5_000_000) }
        try expect(g.vehicle.plans?.items.count == 1 && g.credentials.isEmpty, "single plan removal")
        let saved = LocalRoutine(id: UUID(), timing: .night, remind: false)
        try await g.storeTemplate(saved, previous: nil)
        try expect(
            LocalRoutine.load(g.defaults).first == saved && g.vehicle.plans?.items.count == 1, "local template")
        await g.removeTemplate(saved)
        try expect(LocalRoutine.load(g.defaults).isEmpty, "local template removal")
        let inbox = ShortcutInbox()
        inbox.request(.climate)
        inbox.consume(in: g)
        try expect(
            g.page == .climate && g.overlay == nil && g.vehicle.flag(.climate) == false, "shortcut is navigation only"
        )
        inbox.request(.departure(450))
        inbox.consume(in: g)
        guard case .plan(let byTime) = g.overlay else { throw SnowError("shortcut plan missing") }
        try expect(byTime.timing.once && byTime.timing.clock == 450, "preserve the requested time")
        inbox.request(.charging)
        inbox.consume(in: g)
        try expect(g.overlay?.id == byTime.id.uuidString && inbox.pending == nil, "never replace a pending edit")
        g.overlay = nil
        g.life(.background)
        inbox.request(.charging)
        inbox.consume(in: g)
        try expect(g.overlay == nil && inbox.pending != nil, "wait for foreground")
        g.life(.active)
        inbox.consume(in: g)
        guard case .plan(let night) = g.overlay else { throw SnowError("shortcut charging draft missing") }
        try expect(night.timing.kind == .charging && g.vehicle.plans?.items.count == 1, "charging time draft only")
        g.overlay = nil
        inbox.request(.journeys)
        inbox.consume(in: g)
        try expect(g.page == .journeys && !g.networkBusy && !g.readBusy && g.credentials.isEmpty, "journeys shortcut")
        g.beginSetup()
        try expect(g.overlay == .direct && !g.waiting && !g.setupRunning, "open wizard without network")
        g.overlay = nil
        g.pendingFleet = SessionToken(
            provider: .tesla, access: "invalid", refresh: "", expires: .distantPast, clientID: "fixture")
        g.cancelFleetSelection()
        try expect(g.pendingFleet == nil && !g.fleetSaved && g.credentials.isEmpty, "unselected car removed")
        g.vehicle = Telemetry.sample()
        g.welcome = true
        g.go(.overview)
        g.notice = nil
        let engine = StudioEngine()
        // The test window is deliberately never ordered onto the user's
        // desktop. Give its isolated scene an active lifecycle explicitly.
        let root = SessionView().environmentObject(g).environmentObject(engine)
            .environment(\.scenePhase, .active)
        let host = NSHostingView(rootView: root)
        host.sizingOptions = []
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1260, height: 795), styleMask: .borderless, backing: .buffered,
            defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        defer {
            window.contentView = nil
            window.close()
        }
        var screens = 0
        func layout(_ width: Int, _ height: Int) async throws {
            let size = NSSize(width: width, height: height)
            window.setContentSize(size)
            host.setFrameSize(size)
            host.layoutSubtreeIfNeeded()
            try await Task.sleep(nanoseconds: 115_000_000)
            host.layoutSubtreeIfNeeded()
            try expect(host.bounds.size == size, "container size")
            if g.page == .overview || g.welcome || g.page == .energy || g.page == .personalize || g.immersive {
                try expect(engine.ui.isDescendant(of: host), "renderer attached in \(g.page) at \(size)")
                let actual = engine.ui.convert(engine.ui.bounds, to: host)
                try expect(
                    actual.width > 100 && actual.height > 55 && actual.intersects(host.bounds),
                    "visible viewport \(actual) in \(size)")
            }
            screens += 1
        }
        try await layout(1260, 795)
        let began = ContinuousClock.now
        for _ in 0..<350 where engine.phase.waiting { try await Task.sleep(nanoseconds: 60_000_000) }
        print("Isolated WebKit startup:", engine.phase, began.duration(to: .now), "foreground:", g.foreground)
        if engine.phase != .live {
            let state = try? await engine.ui.evaluateJavaScript(
                "[document.readyState,document.hidden,typeof window.snowUpdate,document.querySelectorAll('canvas').length].join(',')")
            print("Isolated viewport:",engine.ui.bounds, "page:", state as? String ?? "failed")
        }
        try expect(g.foreground && g.sceneActive && engine.phase == .live, "native renderer initialized")
        g.welcome = false
        for (locale, _, _, _) in expected {
            g.language = locale
            for screen in [Module.overview, .planner, .personalize, .connections] {
                g.go(screen)
                try await layout(345, 657)
                if screen == .personalize {
                    g.studioTab = 3
                    try await layout(345, 657)
                }
            }
        }
        g.language = .de
        for (w, h) in [(1260, 795), (944, 625), (396, 810), (345, 657), (798, 375)] {
            for m in Module.allCases {
                g.go(m)
                try await layout(w, h)
                if m == .personalize {
                    for i in [1, 2, 3] {
                        g.studioTab = i
                        try await layout(w, h)
                    }
                }
            }
            g.go(.overview)
            g.immersive = true
            try await layout(w, h)
            g.immersive = false
        }
        try expect(engine.phase == .live && g.isDemo && !g.loginsActive, "renderer survived switching screens")
        // A linked local fixture exercises the cloud check controls in
        // narrow and wide layouts. No private accounts or network requests.
        let token = SessionToken(
            provider: .tesla, access: "memory-only", refresh: "", expires: .distantFuture, clientID: "fixture",
            region: Transport.europe, vin: "5YJ3E1EA0LF000001", selectionName: "Aurora", identity: "test-vehicle")
        g.credentials[Provider.tesla.rawValue] = token
        g.credentials[Provider.tesla.rawValue]?.scopeCommands = true
        g.credentials[Provider.tesla.rawValue]?.keyFingerprint = "fixture-test-key"
        g.signingID = "fixture-test-key"
        g.fleetSaved = true
        g.vehicle = try Fleet.decode(
            ["charge_state": ["battery_level": 63, "timestamp": Date().addingTimeInterval(-3600).timeIntervalSince1970]],
            expected: token.vin, cached: true, location: false)
        g.setSelectionInfo()
        g.cachePlan = CachedRefresh.restore(token, from: nil)
        g.cachePlan.enabled = true
        g.cachePlan.lastAttempt = Date()
        g.cachePlan.success(at: Date())
        for (locale, _, _, _) in expected {
            g.language = locale
            try expect(g.vehicleTitle == "Aurora" && g.vehicleDetail == "Model 3", "no VIN in title")
            try expect(Fleet.shortVIN(token.vin).hasSuffix("0001"), "VIN ending in account details")
            g.go(.connections)
            try await layout(345, 657)
            try await layout(1260, 795)
            for screen: Module in [.control, .climate, .energy] {
                g.go(screen)
                try await layout(345, 657)
                try await layout(1260, 795)
                try expect(!g.canUsePanel && g.readyForSigning, "cache-only page offers a new status check")
                g.beginPreparation()
                guard let job = g.preparation, job.step == .checking else {
                    throw SnowError("Missing connection sheet for cached data")
                }
                g.cancelPreparation(job.id)
            }
        }
        try expect(!g.networkBusy && !g.canArmControl, "a stored snapshot never enables control")
        g.language = .de
        print(
            "Native SwiftUI layout passes: \(screens). Demo, confirmations, routing, scene lifecycle and WebKit attachment passed."
        )
    }
}

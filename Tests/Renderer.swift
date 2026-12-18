import AppKit
import Combine
import Foundation
import WebKit

// Resource-loading test for exactly the shipped HTML, JavaScript and native
// bridge. No remote sites, logins, real user data or vehicle services.
@MainActor @main
struct RenderCheck {
    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        Task { @MainActor in
            do {
                try await run()
                print("WebKit resource, model, privacy and scene bridge checks passed.")
                try await nativeChecks()
                try await checkLogin()
                exit(0)
            } catch {
                print("FAIL \(error)")
                exit(1)
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 115) {
            print("FAIL renderer timeout")
            exit(1)
        }
        app.run()
    }
    // Use real WebKit and the packaged scene. A very short deadline forces the
    // retry affordance before the page signals ready, without delaying a user.
    static func checkDelayedStart(_ params: Fields) async throws {
        let late = StudioEngine(startupInterval: 1_000_000)
        var seen: [StudioEngine.Phase] = []
        let token = late.$phase.sink { seen.append($0) }
        defer { token.cancel() }
        // Capture every configuration received by this isolated test page.
        let record = WKUserScript(
            source: """
                window.seenPlates=[];
                let original;
                Object.defineProperty(window,'snowUpdate',{
                  configurable:true,
                  set(fn){original=fn},
                  get(){return d=>{window.seenPlates.push(d.plate);original(d)}}
                });
                """, injectionTime: .atDocumentStart, forMainFrameOnly: true)
        late.ui.configuration.userContentController.addUserScript(record)
        var next = params
        next["plate"] = "FIRST"
        late.update(next)
        var routed: [String] = []
        late.start { routed.append($0) }
        for _ in 0..<120 {
            if late.phase == .slow { break }
            try await Task.sleep(nanoseconds: 2_000_000)
        }
        guard late.phase == .slow, late.phase.canRetry else { throw SnowError("Missing soft deadline") }
        next["plate"] = "LAST"
        late.update(next)
        for _ in 0..<550 {
            if !late.phase.waiting { break }
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        let captions = try await late.ui.evaluateJavaScript("window.seenPlates") as? [String]
        guard seen.contains(.slow), !seen.contains(.poster), late.phase == .live, captions == ["LAST"]
        else { throw SnowError("Late start did not recover with the latest label") }

        // A genuine failure must stay recoverable by the user. Stray messages
        // from the failing document must not make it live or route a control.
        _ = try await late.ui.evaluateJavaScript(
            """
            for(const event of ['error','ready','present','pin-charge']){
              window.webkit.messageHandlers.studio.postMessage(event)
            }
            true;
            """)
        try await Task.sleep(nanoseconds: 100_000_000)
        guard late.phase == .poster, late.phase.canRetry, routed.isEmpty else {
            throw SnowError("Error state did not hold")
        }
        next["paused"] = true
        next["plate"] = "PAUSED"
        late.update(next)
        late.reload()
        try await Task.sleep(nanoseconds: 320_000_000)
        guard late.phase == .loading else { throw SnowError("A paused view should not time out") }
        next["plate"] = "RETURN"
        next["paused"] = false
        late.update(next)
        for _ in 0..<550 {
            if !late.phase.waiting { break }
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        let again = try await late.ui.evaluateJavaScript("window.seenPlates") as? [String]
        guard late.phase == .live, again?.last == "RETURN" else {
            throw SnowError("Reload or resume failed")
        }
        print("Late 3D load, last plate, error, manual reload, background and resume passed.")
    }
    static func checkViewport(_ engine: StudioEngine) async throws {
        // Hold WebKit's next RAF while the keyboard changes the viewport.
        // Resizing the drawing buffer in the observer would clear the car.
        _ = try await engine.ui.evaluateJavaScript(
            """
            (() => {
              const stage = document.querySelector('#stage'), canvas = document.querySelector('canvas');
              const test = window.viewportCheck = {
                raf: window.requestAnimationFrame, original: canvas.height, changes: 0,
                height: stage.clientHeight, style: stage.style.height
              };
              window.requestAnimationFrame = () => 3;
              window.snowRedraw();
              test.observer = new ResizeObserver(() => {
                if (stage.clientHeight < test.height) test.changes++;
              });
              test.observer.observe(stage);
              stage.style.height = (test.height - 70) + 'px';
              return true;
            })()
            """)
        for _ in 0..<40 {
            let ready = try await engine.ui.evaluateJavaScript("window.viewportCheck.changes > 0")
            if ready as? Bool == true { break }
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        let ok = try await engine.ui.evaluateJavaScript(
            """
            (() => {
              const stage = document.querySelector('#stage'), canvas = document.querySelector('canvas');
              const test = window.viewportCheck;
              test.observer.disconnect();
              const held = canvas.height === test.original;
              window.requestAnimationFrame = test.raf;
              window.snowRedraw();
              const shrunk = canvas.height < test.original;
              stage.style.height = test.style;
              window.snowRedraw();
              delete window.viewportCheck;
              return [test.changes > 0, held, shrunk, canvas.height === test.original];
            })()
            """)
        guard ok as? [Bool] == [true, true, true, true] else {
            throw SnowError("Viewport resize lost or mis-sized the displayed frame \(String(describing: ok))")
        }
        print("Keyboard resize kept the previous WebGL frame until the replacement was drawn.")
    }

    static func checkPaintRecovery(_ engine: StudioEngine, _ params: Fields) async throws {
        // Simulate a lost RAF during a keyboard resize. Getting through
        // callAsyncJavaScript is intentionally insufficient for this test.
        _ = try await engine.ui.evaluateJavaScript(
            """
            window.oldRAF = window.requestAnimationFrame;
            window.requestAnimationFrame = () => 1;
            window.repaintCount = 0;
            const redraw = window.snowRedraw;
            window.snowRedraw = () => { window.repaintCount++; redraw() };
            const original = window.snowUpdate;
            window.snowUpdate = (d) => {
              window.newModel = d;
              original(d);
              // A single lost receipt cannot block future studio changes.
              if (d.plate === 'EDIT') return new Promise(resolve => { window.delayedReply = resolve });
            };
            true
            """)
        var state = params
        state["plate"] = "EDIT"
        state["angle"] = "plate"
        state["shot"] = 20
        state["paused"] = true
        engine.update(state)
        try await Task.sleep(nanoseconds: 110_000_000)
        let delayed = try await engine.ui.evaluateJavaScript("typeof window.delayedReply === 'function'")
        guard delayed as? Bool == true else { throw SnowError("Failed to delay the WebKit receipt") }
        for i in 0..<150 {
            state["paused"] = false
            state["plate"] = "EDIT-\(i)"
            state["paint"] = i == 149 ? "#7F00FF" : "#ABCDEF"
            state["angle"] = i == 149 ? "studio" : "plate"
            state["shot"] = i + 21
            engine.update(state)
        }
        for _ in 0..<80 {
            if engine.drawnCurrent { break }
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        let correct = try await engine.ui.evaluateJavaScript(
            """
            window.delayedReply();
            window.newModel?.plate === 'EDIT-149' && window.newModel?.angle === 'studio'
              && window.newModel?.paint === '#7F00FF'
            """)
        guard engine.drawnCurrent, correct as? Bool == true, engine.phase == .live else {
            throw SnowError("A late WebKit completion blocked the most recent design")
        }
        // Force a camera-only change with RAF still unavailable. It must
        // recover via the draw acknowledgement watchdog independently.
        _ = try await engine.ui.evaluateJavaScript("window.repaintCount=0")
        state["angle"] = "rear"
        state["shot"] = 211
        engine.update(state)
        for _ in 0..<80 {
            if engine.drawnCurrent { break }
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        let countAfter = try await engine.ui.evaluateJavaScript(
            "window.requestAnimationFrame = window.oldRAF; window.repaintCount")
        guard engine.drawnCurrent, countAfter as? Int == 1, engine.phase == .live else {
            throw SnowError("Lost-frame recovery did not paint the camera")
        }
        state["paused"] = true
        engine.update(state)
        try await Task.sleep(nanoseconds: 1_300_000_000)
        let count = try await engine.ui.evaluateJavaScript("window.repaintCount")
        guard count as? Int == 1, engine.phase == .live else { throw SnowError("A covered car was awakened") }
        state["paused"] = false
        state["plate"] = "WAKE"
        engine.update(state)
        for _ in 0..<80 {
            if engine.drawnCurrent { break }
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        guard engine.drawnCurrent else { throw SnowError("Car stayed asleep") }
    }

    static func checkLogin() async throws {
        let local = Garage(fixture: ())
        let profile = ReportProfile(name: "Aurora", number: 7)!
        let reader = local.reports
        var pages = [String]()
        reader.localReport = { url in
            pages.append(url.path)
            let driving = """
                2025 Highlights Distance Traveled 13,641 km Annual Projection 30,213 km
                <table><tr><td>Mar 26, 2025</td><td>43 km</td><td>121,690 km</td></tr></table>
                """
            let software = """
                <table><tr><td>March 2025</td></tr>
                <tr><td>2025.4.10</td><td>FSD v13.4</td><td>Mar 20</td></tr></table>
                """
            return "<!doctype html><meta charset=utf-8><h1>Aurora</h1>"
                + (url.path.hasSuffix("/drives") ? driving : software)
        }
        local.startReportLogin()
        local.openReportProfile(profile)
        let login = reader.page
        for _ in 0..<120 {
            if !login.isLoading && login.url?.path == "/login" { break }
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        guard !local.nataEnabled, login.url?.path == "/login", pages.isEmpty else {
            throw SnowError("Login form was not kept separate")
        }
        // While suspended a single-page app changes only its history entry.
        // On return there must be exactly one verification of the chosen car.
        local.life(.background)
        _ = try await login.evaluateJavaScript("history.replaceState(null,'','/dashboard');true")
        try await Task.sleep(nanoseconds: 560_000_000)
        guard pages.isEmpty, local.overlay == .nata else { throw SnowError("Read while suspended") }
        local.life(.active)
        for _ in 0..<200 {
            if local.nataEnabled || !local.reportsHint.isEmpty { break }
            try await Task.sleep(nanoseconds: 35_000_000)
        }
        guard local.nataEnabled, local.overlay == nil, !local.readBusy, !local.welcome,
            local.pendingProfile == nil, local.page == .journeys, local.reportMode,
            local.vehicle.localReport?.firmware == "2025.4.10", local.notice != nil,
            pages == ["/vehicles/7/drives", "/vehicles/7/software-update-history"]
        else { throw SnowError("Login did not return to drives: \(pages.count) \(local.reportsHint)") }
        local.readPrivate()
        guard pages.count == 2, !reader.busy else { throw SnowError("Duplicate report request") }
        print("WebKit sign-in, history change, resume, both local reports and automatic close passed.")

        // The store is an in-memory WebKit fixture. This only triggers its
        // change notification with a synthetic value for an unrelated test host.
        for lostFirstProbe in [false, true] {
            let item = Garage(fixture: ())
            let notifier = item.reports
            var authenticated = !lostFirstProbe
            var total = 0
            notifier.localReport = { url in
                total += 1
                return authenticated ? reader.localReport?(url) ?? "" : "<input type=password>"
            }
            item.startReportLogin()
            item.openReportProfile(profile)
            let form = notifier.page
            for _ in 0..<120 {
                if !form.isLoading && form.url?.path == "/login" { break }
                try await Task.sleep(nanoseconds: 20_000_000)
            }
            guard !form.configuration.websiteDataStore.isPersistent,
                form.url?.path == "/login", !item.nataEnabled
            else {
                throw SnowError("Only a self-contained login fixture is permitted")
            }
            try await Task.sleep(nanoseconds: 150_000_000)
            let store = form.configuration.websiteDataStore.httpCookieStore
            func notify(_ name: String) async {
                let signal = HTTPCookie(properties: [
                    .domain: "voltlane.invalid", .name: name, .path: "/", .value: "test",
                ])!
                await store.setCookie(signal)
            }
            if lostFirstProbe {
                await notify("test-preparation")
                for _ in 0..<120 {
                    if total == 1 && !notifier.busy && !item.readBusy { break }
                    try await Task.sleep(nanoseconds: 35_000_000)
                }
                guard total == 1, !item.nataEnabled, item.overlay == .nata, form === notifier.page else {
                    throw SnowError("Initial anonymous request test failed")
                }
                authenticated = true
            }
            await notify("test-page-change")
            for _ in 0..<260 {
                if item.nataEnabled || !item.reportsHint.isEmpty { break }
                try await Task.sleep(nanoseconds: 40_000_000)
            }
            print(
                "Notification after anonymous request", lostFirstProbe, "Connected", item.nataEnabled, "Requests", total
            )
            guard item.nataEnabled, total == (lostFirstProbe ? 3 : 2), !item.readBusy,
                item.overlay == nil, item.page == .journeys, item.pendingProfile == nil
            else {
                throw SnowError("The page kept its URL and the session notification was missed")
            }
            print("Automatic close on a genuine WebKit store callback, URL unchanged, passed.")
        }

        // A session notification on an unchanged page is only a reason
        // to try, never authorization. Test typed errors, retry and cancel.
        let retry = Garage(fixture: ())
        let beforeLogin = retry.vehicle.localReport
        let second = retry.reports
        var signedIn = false
        var requests = 0
        second.localReport = { url in
            requests += 1
            if !signedIn { return "<body><input type=password></body>" }
            return reader.localReport?(url) ?? ""
        }
        retry.startReportLogin()
        retry.openReportProfile(profile)
        let site = second.page
        for _ in 0..<120 {
            if !site.isLoading && site.url?.path == "/login" { break }
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        try await Task.sleep(nanoseconds: 120_000_000)
        second.cookiesDidChange(in: site.configuration.websiteDataStore.httpCookieStore)
        for _ in 0..<140 {
            if requests > 0 && !retry.readBusy { break }
            try await Task.sleep(nanoseconds: 30_000_000)
        }
        guard !retry.nataEnabled, retry.overlay == .nata, site === second.page, !second.busy,
            retry.reportsHint.isEmpty, requests == 1, retry.isDemo, retry.vehicle.localReport == beforeLogin,
            retry.privateReport == nil
        else {
            throw SnowError("An unverified cookie signal interrupted login (\(requests))")
        }
        signedIn = true
        _ = try await site.evaluateJavaScript("history.pushState(null,'','/');true")
        for _ in 0..<170 {
            if retry.nataEnabled || !retry.reportsHint.isEmpty { break }
            try await Task.sleep(nanoseconds: 35_000_000)
        }
        guard retry.nataEnabled, retry.page == .journeys, requests == 3 else {
            throw SnowError("Failed login did not rearm")
        }

        // Tapping the explicit check must replace a pending quiet check and
        // display a useful error if the site is still requesting sign-in.
        let manual = Garage(fixture: ())
        let checker = manual.reports
        var checks = 0
        checker.localReport = { _ in
            checks += 1
            return "<body><input type=password></body>"
        }
        manual.startReportLogin()
        manual.openReportProfile(profile)
        let form = checker.page
        for _ in 0..<120 {
            if !form.isLoading && form.url?.path == "/login" { break }
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        try await Task.sleep(nanoseconds: 120_000_000)
        checker.cookiesDidChange(in: form.configuration.websiteDataStore.httpCookieStore)
        manual.readPrivate(login: true, manual: true)
        for _ in 0..<140 {
            if checks > 0 && !manual.readBusy { break }
            try await Task.sleep(nanoseconds: 30_000_000)
        }
        try await Task.sleep(nanoseconds: 1_500_000_000)
        guard !manual.nataEnabled, manual.overlay == .nata, form === checker.page,
            !manual.reportsHint.isEmpty, !manual.readBusy, !checker.busy, checks == 1
        else { throw SnowError("Manual verification needs a visible result without a duplicate read") }
        manual.overlay = nil
        manual.endReportLogin()
        print("Manual verification overtook the scheduled check and showed the expected login prompt.")

        let mismatch = Garage(fixture: ())
        mismatch.reports.localReport = { url in
            let html = reader.localReport?(url) ?? ""
            return url.path.hasSuffix("history") ? html.replacingOccurrences(of: "Aurora", with: "Other") : html
        }
        mismatch.startReportLogin()
        mismatch.openReportProfile(profile)
        mismatch.readPrivate(login: true)
        for _ in 0..<170 {
            if !mismatch.readBusy { break }
            try await Task.sleep(nanoseconds: 30_000_000)
        }
        guard !mismatch.nataEnabled, mismatch.overlay == .nata, mismatch.privateReport == nil,
            mismatch.reportsHint.contains(
                L("Name und Profil stimmen nicht überein. Prüfe Fahrzeugname, Profilnummer und Konto."))
        else {
            throw SnowError("Wrong-car report was not rejected")
        }
        mismatch.readPrivate(login: true)
        mismatch.overlay = nil
        mismatch.endReportLogin()
        try await Task.sleep(nanoseconds: 410_000_000)
        guard !mismatch.nataEnabled, mismatch.pendingProfile == nil, !mismatch.readBusy,
            !mismatch.reports.busy, mismatch.privateReport == nil
        else {
            throw SnowError("A cancelled sign-in changed the active car")
        }
        print("Unchanged page, invalid session, retry, mismatched car and cancellation passed.")
    }

    static func run() async throws {
        let engine = StudioEngine()
        var received: [String] = []
        engine.start { received.append($0) }
        let params: Fields = [
            "paint": "#f3f6fc", "seats": "#c0c0b9", "rims": "#a3abb3", "studio": "ice", "trim": false,
            "satin": false,
            "spoiler": true, "plate": "VOLTLANE", "effects": true, "runningLights": true, "tinted": false,
            "angle": "studio", "shot": 0, "reduce": false, "markers": false, "tour": false,
            "charging": false,
            "plugged": false, "chargePort": false, "locked": true,
        ]
        engine.update(params)
        for _ in 0..<550 {
            if !engine.phase.waiting { break }
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        guard engine.phase == .live, engine.ui.url?.isFileURL == true,
            !engine.ui.configuration.websiteDataStore.isPersistent
        else { throw SnowError("Local-only renderer unavailable") }
        let state = try await engine.ui.callAsyncJavaScript(
            "return document.querySelectorAll('canvas').length===1 && typeof window.snowUpdate==='function'",
            arguments: [:], in: nil, contentWorld: .page)
        guard state as? Bool == true else { throw SnowError("Model not ready") }
        var sample = params
        for (n, angle) in ["rear", "side", "port", "climate", "top", "plate", "plate", "studio"]
            .enumerated()
        {
            sample["angle"] = angle
            sample["shot"] = n + 1
            sample["charging"] = n == 2
            sample["plugged"] = n == 2
            sample["climate"] = n == 3
            sample["trunk"] = n == 6
            sample["plate"] = n == 5 ? "SÃO-MÜ 27" : "VOLTLANE"
            engine.update(sample)
            try await Task.sleep(nanoseconds: 35_000_000)
        }
        _ = try await engine.ui.callAsyncJavaScript(
            "window.webkit.messageHandlers.studio.postMessage('unknown');window.webkit.messageHandlers.studio.postMessage('pin-charge');return true",
            arguments: [:], in: nil, contentWorld: .page)
        try await Task.sleep(nanoseconds: 100_000_000)
        guard engine.phase == .live, received == ["pin-charge"] else {
            throw SnowError("Bridge message filtering")
        }
        guard Resources.url("Lizenzen", "txt") != nil, Resources.url("Poster", "png") != nil,
            Resources.url("Report", "js") != nil
        else { throw SnowError("Missing local assets") }
        try await checkViewport(engine)
        try await checkPaintRecovery(engine, params)
        try await checkDelayedStart(params)
    }
}

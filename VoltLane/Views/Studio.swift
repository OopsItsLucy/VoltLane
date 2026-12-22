import SwiftUI
import WebKit

private final class WeakBridge: NSObject, WKScriptMessageHandler {
    weak var owner: StudioEngine?
    init(_ owner: StudioEngine) { self.owner = owner }
    @MainActor func userContentController(
        _ userContentController: WKUserContentController, didReceive message: WKScriptMessage
    ) {
        owner?.accept(message)
    }
}
@MainActor final class StudioEngine: NSObject, ObservableObject, WKNavigationDelegate {
    // A slow WebGL start is still in progress. Only a genuine WebKit/scene
    // failure stops updates. In particular a late ready must receive the latest
    // model, including preferences changed while the poster was visible.
    enum Phase {
        case loading, slow, live, poster
        var waiting: Bool { self == .loading || self == .slow }
        var canRetry: Bool { self == .slow || self == .poster }
    }
    private let startupInterval: UInt64
    init(startupInterval: UInt64 = 18_000_000_000) {
        self.startupInterval = startupInterval
        super.init()
    }
    @Published private(set) var phase: Phase = .loading
    private var scriptReady = false
    private var generation: UUID?
    private var pending: Fields = [:]
    private var sent: NSDictionary?
    // Bound delivery by a display tick, not by a WebKit completion. During
    // iOS suspension/reparenting a completion can be late or go missing.
    private var delivery: Task<Void, Never>?
    private var drawID = 0
    private var paintedID = 0
    private var paintDeadline: Task<Void, Never>?
    private var recoveringFrame = false
    #if LOCAL_VERIFICATION
    var drawnCurrent: Bool {
        drawID != 0 && paintedID == drawID && sent?.isEqual(to: pending) == true
    }
    #endif
    private var deadline: Task<Void, Never>?
    private var recovering = false
    var onPin: ((String) -> Void)?
    var source: URL? { Resources.url("Studio", "html") }
    lazy var ui: WKWebView = {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = WKWebsiteDataStore.nonPersistent()
        config.preferences.javaScriptCanOpenWindowsAutomatically = false
        config.userContentController.add(WeakBridge(self), name: "studio")
        let view = WKWebView(frame: CGRect(x: 0, y: 0, width: 600, height: 350), configuration: config)
        #if os(macOS)
        view.setValue(false, forKey: "drawsBackground")
        #else
        view.isOpaque = false
        view.backgroundColor = .clear
        view.scrollView.backgroundColor = .clear
        view.scrollView.isScrollEnabled = false
        view.scrollView.bounces = false
        view.scrollView.contentInsetAdjustmentBehavior = .never
        #endif
        view.underPageBackgroundColor = .clear
        view.navigationDelegate = self
        view.allowsBackForwardNavigationGestures = false
        view.allowsLinkPreview = false
        return view
    }()
    func start(onPin: @escaping (String) -> Void) {
        self.onPin = onPin
        if generation == nil && phase == .loading { reload() }
    }
    func reload() {
        deadline?.cancel()
        paintDeadline?.cancel()
        paintDeadline = nil
        if phase != .loading { phase = .loading }
        guard let source else {
            phase = .poster
            return
        }
        generation = UUID()
        delivery?.cancel()
        delivery = nil
        scriptReady = false
        sent = nil
        ui.loadFileURL(source, allowingReadAccessTo: source.deletingLastPathComponent())
        watchProgress()
    }
    private func watchProgress() {
        deadline?.cancel()
        guard phase.waiting, pending["paused"] as? Bool != true else { return }
        let event = generation
        let interval = startupInterval
        deadline = Task { [weak self] in
            do { try await Task.sleep(nanoseconds: interval) } catch { return }
            guard let self, !Task.isCancelled, self.generation == event, self.phase == .loading else {
                return
            }
            self.phase = .slow
        }
    }
    private func failed() {
        deadline?.cancel()
        paintDeadline?.cancel()
        paintDeadline = nil
        delivery?.cancel()
        delivery = nil
        scriptReady = false
        phase = .poster
    }
    // On iOS a temporarily hidden view can keep a stale animation-frame
    // handle. Request a fresh draw before considering a single scene reload.
    // A covered or background view must be allowed to sleep indefinitely.
    private var shouldDraw: Bool {
        guard pending["paused"] as? Bool != true, phase == .live,
            ui.bounds.width > 0, ui.bounds.height > 0
        else { return false }
        #if LOCAL_VERIFICATION
        return true
        #else
        return ui.window != nil
        #endif
    }
    private func forceDraw() {
        ui.evaluateJavaScript("window.snowRedraw?.()") { _, _ in }
    }
    private func watchDraw() {
        guard paintDeadline == nil, phase == .live, paintedID != drawID else { return }
        let current = generation
        paintDeadline = Task { [weak self] in
            do { try await Task.sleep(nanoseconds: 1_100_000_000) } catch { return }
            guard let self, self.generation == current else { return }
            guard self.shouldDraw, self.paintedID != self.drawID else {
                self.paintDeadline = nil
                return
            }
            self.forceDraw()
            do { try await Task.sleep(nanoseconds: 3_900_000_000) } catch { return }
            guard self.generation == current else { return }
            self.paintDeadline = nil
            guard self.shouldDraw, self.paintedID != self.drawID else { return }
            if self.recoveringFrame {
                self.failed()
            } else {
                self.recoveringFrame = true
                self.reload()
            }
        }
    }
    func update(_ data: Fields) {
        let wasPaused = pending["paused"] as? Bool == true
        pending = data
        let paused = data["paused"] as? Bool == true
        if paused {
            paintDeadline?.cancel()
            paintDeadline = nil
        }
        if wasPaused != paused, phase.waiting, generation != nil {
            watchProgress()
        }
        guard scriptReady, phase != .poster, delivery == nil, sent?.isEqual(to: data) != true else { return }
        transmit()
    }
    private func transmit() {
        let data = pending
        guard scriptReady, !data.isEmpty, phase != .poster, sent?.isEqual(to: data) != true else { return }
        sent = data as NSDictionary
        drawID &+= 1
        let event = generation
        let revision = drawID
        if data["paused"] as? Bool != true { watchDraw() }
        // Coalesce bursts (typing, sliders, rapid colour changes). There is
        // at most one scheduled flush, including when a page has stalled.
        delivery = Task { [weak self] in
            do { try await Task.sleep(nanoseconds: 16_666_667) } catch { return }
            guard let self, self.generation == event else { return }
            self.delivery = nil
            self.transmit()
        }
        ui.callAsyncJavaScript(
            "return window.snowUpdate({...data, drawID: rev})",
            arguments: ["data": data, "rev": revision], in: nil, in: .page
        ) { [weak self] result in
            guard let self, self.generation == event, self.drawID == revision else { return }
            if case .failure = result, self.paintedID < revision { self.failed() }
        }
    }
    // A replacement SwiftUI host can contain the very same WKWebView. A
    // cached receipt from an old host is not proof this host has drawn it.
    func reattach(_ data: Fields) {
        if scriptReady { ui.evaluateJavaScript("window.snowDetach?.()") { _, _ in } }
        sent = nil
        update(data)
    }
    func accept(_ message: WKScriptMessage) {
        guard message.frameInfo.isMainFrame, message.webView === ui,
            ui.url?.isFileURL == true, ui.url?.path == source?.path,
            let name = message.body as? String
        else { return }
        if name.hasPrefix("painted:") {
            guard scriptReady, phase == .live, let frame = Int(name.dropFirst(8)),
                frame > paintedID, frame <= drawID
            else { return }
            paintedID = frame
            recoveringFrame = false
            paintDeadline?.cancel()
            paintDeadline = nil
            if paintedID != drawID { watchDraw() }
            return
        }
        if name.hasPrefix("idle-view:") {
            if phase == .live, let id = Int(name.dropFirst(10)), id == (pending["shot"] as? Int) { onPin?(name) }
            return
        }
        switch name {
        case "present":
            guard scriptReady, phase.waiting else { return }
            deadline?.cancel()
            recovering = false
            phase = .live
            watchDraw()
        case "ready":
            guard phase.waiting, !scriptReady else { return }
            scriptReady = true
            sent = nil
            // The first frame compiles the shaders. Give that work its own
            // interval, independent of file loading and mesh decoding.
            if phase == .slow { phase = .loading }
            watchProgress()
            if !pending.isEmpty { update(pending) }
        case "error":
            failed()
        case "manual", "reset-view", "pin-trunk", "pin-frunk", "pin-charge", "pin-guard", "pin-climate":
            if phase == .live { onPin?(name) }
        default: break
        }
    }
    func webView(
        _ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
        decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
    ) {
        guard let url = action.request.url, url.isFileURL, url.path == source?.path,
            action.targetFrame?.isMainFrame == true
        else {
            decisionHandler(.cancel)
            return
        }
        decisionHandler(.allow)
    }
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        if recovering || phase == .poster {
            failed()
        } else {
            recovering = true
            reload()
        }
    }
    func webView(
        _ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!,
        withError error: Error
    ) {
        if (error as NSError).code != NSURLErrorCancelled { failed() }
    }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        if (error as NSError).code != NSURLErrorCancelled { failed() }
    }
}
#if os(iOS)
/// The first contact decides who owns the whole gesture. Let WebKit
/// orbit in both axes; a drag at either margin still scrolls the drawer.
final class StudioHost: UIView, UIGestureRecognizerDelegate {
    private weak var outer: UIScrollView?
    private lazy var orbit = UIPanGestureRecognizer(target: self, action: #selector(holdOrbit))
    var inDrawer = false {
        didSet { if inDrawer != oldValue { install() } }
    }
    override func didMoveToWindow() {
        super.didMoveToWindow()
        install()
    }
    override func didMoveToSuperview() {
        super.didMoveToSuperview()
        install()
    }
    private func install() {
        guard inDrawer, window != nil else {
            if orbit.view != nil { removeGestureRecognizer(orbit) }
            outer = nil
            return
        }
        var parent = superview
        while let view = parent, !(view is UIScrollView) { parent = view.superview }
        guard let scroll = parent as? UIScrollView, outer !== scroll else { return }
        outer = scroll
        // Only this stage's scroll view, never forms or horizontal pagers.
        scroll.bounces = false
        orbit.delegate = self
        orbit.cancelsTouchesInView = false
        orbit.delaysTouchesBegan = false
        orbit.delaysTouchesEnded = false
        addGestureRecognizer(orbit)
        scroll.panGestureRecognizer.require(toFail: orbit)
    }
    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        if inDrawer && (point.x < 26 || point.x > bounds.width - 26) { return false }
        return super.point(inside: point, with: event)
    }
    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
    ) -> Bool {
        other !== outer?.panGestureRecognizer
    }
    // WebKit handles all pointer positions and multi-touch. This recognizer
    // exists only for UIKit's scroll-view failure dependency.
    @objc private func holdOrbit() {}
}
struct RendererView: UIViewRepresentable {
    let engine: StudioEngine
    let params: Fields
    // Give each SwiftUI branch its own host. When switching tabs or
    // rotating the device a previous branch can be dismantled *after*
    // the new one appears. Its cleanup must not remove the live scene.
    func makeUIView(context: Context) -> StudioHost {
        let host = StudioHost()
        host.inDrawer = params["inDrawer"] as? Bool == true
        let scene = engine.ui
        scene.removeFromSuperview()
        scene.frame = host.bounds
        scene.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        host.addSubview(scene)
        engine.reattach(params)
        return host
    }
    func updateUIView(_ host: StudioHost, context: Context) {
        host.inDrawer = params["inDrawer"] as? Bool == true
        if engine.ui.superview === host {
            // Hide only the canvas during startup. The orbit recognizer on
            // the enclosing host must already own the finger at touch-down.
            engine.ui.alpha = engine.phase == .live ? 1 : 0
            engine.update(params)
        }
    }
    static func dismantleUIView(_ host: StudioHost, coordinator: ()) {
        host.inDrawer = false
        for scene in host.subviews { scene.removeFromSuperview() }
    }
}
#else
struct RendererView: NSViewRepresentable {
    let engine: StudioEngine
    let params: Fields
    func makeNSView(context: Context) -> WKWebView {
        engine.reattach(params)
        return engine.ui
    }
    func updateNSView(_ nsView: WKWebView, context: Context) { engine.update(params) }
}
#endif

private struct StudioIgnition: View {
    let tint: Color
    let moving: Bool
    @State private var pulse = false
    var body: some View {
        ZStack {
            Circle().fill(RadialGradient(colors: [tint.opacity(0.22), tint.opacity(0)],
                                          center: .center, startRadius: 0, endRadius: 65))
                .scaleEffect(pulse ? 1 : 0.77)
                .animation(moving ? .easeInOut(duration: 0.86).repeatForever(autoreverses: true) : nil, value: pulse)
            Circle().stroke(tint.opacity(0.14), lineWidth: 1).padding(20)
            Circle().trim(from: 0.12, to: 0.95)
                .stroke(AngularGradient(colors: [tint.opacity(0), tint.opacity(0.12), tint, .white],
                                        center: .center, startAngle: .degrees(44), endAngle: .degrees(343)),
                        style: StrokeStyle(lineWidth: 2, lineCap: .round))
                .padding(20).rotationEffect(.degrees(pulse ? 360 : 0))
                .animation(moving ? .linear(duration: 1.32).repeatForever(autoreverses: false) : nil, value: pulse)
            LaneMark(size: 48)
        }.frame(width: 132, height: 132)
            .onAppear { pulse = moving }
            .onChange(of: moving) { _, flag in pulse = flag }
            .allowsHitTesting(false)
    }
}
struct StudioSurface: View {
    var covered = false
    var inDrawer = false
    var cabinMap = false
    @State private var cabinZoom = false
    @EnvironmentObject var g: Garage
    @EnvironmentObject var engine: StudioEngine
    @Environment(\.accessibilityReduceMotion) var motion
    var welcomeCable: Bool {
        !cabinMap && !motion && !covered && engine.phase == .live && g.cableWelcome
    }
    var params: Fields {
        let v = g.visibleCar
        let l = g.look
        let now = Date()
        let observed = g.lastCharge.flatMap { reading -> ChargeObservation? in
            guard !v.driving, !v.chargeConflict, !v.recentSleep, reading.current(at:now),
                  reading.time >= (v[.charging]?.updated ?? .distantPast) else { return nil }
            return reading
        }
        // Never put moving current on a suspended link. A recent, explicitly
        // dated cache reading can stage the cable on first opening.
        let current = observed.map { $0.charging && (v.charging || (v.connected && $0.cached && v.snapshotOnly)) }
        let heat =
            v.degrees(.inside).map { current in
                guard let knob = v.adjuster(.climate) else { return false }
                return (knob.unit == "°F" ? (knob.value - 32) * 5 / 9 : knob.value) > current
            } ?? false
        var data: Fields = [
            "paint": "#" + l.paint, "rims": "#" + g.shownRimTint, "calipers": l.brakeFinish, "seats": "#" + l.seats,
            "studio": l.light.rawValue,
            "wheel": g.shownWheels.sceneValue,
            "series": g.shownBody.series.rawValue, "edition": g.shownBody.edition.rawValue,
            "earlyConsole": g.earlyConsole,
            "satin": l.satin, "trim": g.shownTrim, "spoiler": g.shownLip, "tinted": l.tinted,
            "reduce": l.reduce || motion,
            "paused": !g.foreground || covered || g.studioWorkbench, "inDrawer": inDrawer && !cabinMap,
            "cabinMap": cabinMap, "cabinZoom": cabinMap && cabinZoom, "rightHand": g.bodyEvidence?.rightHandDrive == true,
            "accent": "#" + l.accent,
            "flash": g.flash, "lockEvent": g.lockFeedback, "unlocking": g.unlocking, "markers": l.showMarkers && !g.welcome && !covered && g.page != .control,
            "shot": g.serial, "angle": g.shot.rawValue, "replay": g.replay,
            "plugged": g.welcome ? false : (observed?.plugged ?? (v.plugged && !v.driving)),
            "charging": g.welcome ? false : (current ?? (v.charging && !v.driving)),
            "chargePort": !g.welcome && v.flag(.chargePort) == true,
            "trunk": v.flag(.trunk) == true, "frunk": v.flag(.frunk) == true,
            "doorFL": v.flag(.doorFL) == true, "doorFR": v.flag(.doorFR) == true,
            "doorRL": v.flag(.doorRL) == true, "doorRR": v.flag(.doorRR) == true,
        ]
        if let movement = v.driveReading(at: g.lastClock), g.sceneActive, !g.welcome,
           g.page == .overview || g.immersive {
            data["metres"] = movement.signedMetresPerSecond
            data["until"] = movement.expires.timeIntervalSince1970 * 1000
        }
        data["returningHome"] = g.returningHome
        data["language"] = g.language.language.rawValue
        data["decimal"] = g.language.locale.decimalSeparator ?? "."
        data["wheelNames"] = [L("VL"), L("VR"), L("HL"), L("HR")]
        data["pinLabels"] = [
            "pin-frunk": L("Frunk"), "pin-charge": L("Laden"), "pin-trunk": L("Kofferraum"),
            "pin-guard": L("Türen"), "pin-climate": L("Klimatisierung"),
        ]
        data["winFL"] = v.flag(.winFL) == true
        data["winFR"] = v.flag(.winFR) == true
        data["winRL"] = v.flag(.winRL) == true
        data["winRR"] = v.flag(.winRR) == true
        data["locked"] = v.flag(.locked)
        data["inGear"] = v.driving
        data["winter"] = g.showWinter
        data["plate"] = g.plateTitle
        data["plateArt"] = g.plateArt.sceneData
        data["effects"] = l.effects
        data["runningLights"] = l.runningLights
        data["tour"] = g.tour && g.immersive && !motion && !l.reduce
        data["climate"] = v.available && !v.snapshotOnly && v.flag(.climate) == true
        data["heating"] = heat
        data["pressure"] =
            g.shot == .tires && !g.welcome
            ? Wheel.allCases.map { wheel in
                [
                    "bar": v.val(wheel.key) ?? -1,
                    "warn": v[wheel.key]?.attributes["warning"] as? Bool == true,
                ]
                    as Fields
            } : []
        data["defrost"] = v.available && v.flag(.defrost) == true
        let seats = Entity.seatControls.map {
            ["off", "low", "medium", "high"].firstIndex(of: g.cabinInput.level($0, fallback: v.text($0) ?? "off")) ?? 0
        }
        data["heatLevels"] = v.available ? seats : [0, 0, 0, 0, 0]
        return data
    }
    var body: some View {
        ZStack {
            RendererView(engine: engine, params: params)
                #if os(macOS)
                .opacity(engine.phase == .live ? 1 : 0)
                .allowsHitTesting(engine.phase == .live)
                #else
                .allowsHitTesting(engine.phase == .live || inDrawer)
                #endif
                .accessibilityLabel(L("3D-Modell von ") + g.vehicleTitle)
                .accessibilityAction(named: L("Kennzeichen")) { g.camera(.plate) }
                .accessibilityAction(named: L("Von hinten")) { g.camera(.rear) }
                .accessibilityAction(named: L("Ladeanschluss")) { g.camera(.port) }
                .accessibilityAction(named: L("Standardansicht")) { g.camera(.studio) }
                .allowsHitTesting(!cabinMap)
                .accessibilityHidden(cabinMap)
            if cabinMap && engine.phase == .live {
                CabinMap(covered: covered, zoomed: $cabinZoom)
            }
            if engine.phase != .live {
                StudioIgnition(tint: g.color, moving: engine.phase.waiting && !covered && g.foreground && !motion && !g.look.reduce)
                    .allowsHitTesting(false)
                    .scaleEffect(g.page == .overview ? 0.86 : 0.69)
                    .offset(y: engine.phase.canRetry ? -18 : -7)
                    .transition(.opacity)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(engine.phase == .poster ? L("Ersatzansicht") : L("3D-Modell wird geladen"))
                VStack {
                    Spacer()
                    if engine.phase.canRetry {
                        Button {
                            engine.reload()
                        } label: {
                            HStack(spacing: 8) {
                                if engine.phase == .slow {
                                    ProgressView().controlSize(.small).tint(.white).accessibilityHidden(true)
                                } else {
                                    Image(systemName: "arrow.clockwise")
                                }
                                Text(L("3D erneut laden"))
                            }.padding(.horizontal, 14).frame(minHeight: 44)
                        }.background(.black.opacity(0.7), in: Capsule())
                    }
                }
                .padding(.bottom, g.page == .overview && !g.welcome ? 29 : 8)
                .allowsHitTesting(engine.phase.canRetry)
            }
        }
        .onAppear { engine.start { [weak model = g] name in model?.pin(name) } }
        .onChange(of: cabinMap) { _, shown in if !shown { cabinZoom = false } }
        .task(id: welcomeCable) {
            guard welcomeCable else { return }
            let shot = g.serial
            try? await Task.sleep(nanoseconds:350_000_000)
            guard !Task.isCancelled, welcomeCable, shot == g.serial else { return }
            g.playCableWelcome()
        }
        #if os(iOS) && !LOCAL_VERIFICATION
        .task(id: engine.phase == .live && !g.studioWorkbench ? StudioPortrait.Key(g) : nil) {
            guard engine.phase == .live, !g.studioWorkbench else { return }
            await StudioPortrait.shared.capture(StudioPortrait.Key(g), app: g, engine: engine)
        }
        #endif
        // The native editor can stay alive across keyboard and scroll layout
        // changes even when SwiftUI reuses its platform view unchanged.
        .onChange(of: [g.look.paint, g.look.wheels, g.look.brakeFinish, g.look.seats, g.plateTitle]) { _, _ in
            if !covered && g.foreground { engine.update(params) }
        }
        .onChange(of: g.look.wheelModel) { _, _ in
            if !covered && g.foreground { engine.update(params) }
        }
        .animation(g.look.reduce || motion ? nil : .easeInOut(duration: 0.32), value: engine.phase)
    }
}

struct Backdrop: View {
    @Environment(\.windowFinish) private var finish
    let light: Studio
    var bias: CGFloat = 0.46
    var railWidth: CGFloat = 0
    var body: some View {
        GeometryReader { geo in
            let sz = geo.size
            let centre = 0.56 + 0.44 * min(1, railWidth / max(1, sz.width))
            let night = light == .midnight
            let glow = Color(hex: light.glow)
            let edge = Color(hex: light.secondary)
            ZStack {
                Color.ink
                LinearGradient(
                    stops: [
                        .init(color: edge.opacity(0.21), location: 0),
                        .init(color: edge.opacity(0.34), location: max(0, bias - 0.18)),
                        .init(color: glow.opacity(night ? 0.17 : 0.22), location: bias),
                        .init(color: edge.opacity(0.12), location: bias + 0.12),
                        .init(color: .clear, location: min(1, bias + 0.41)),
                    ], startPoint: .top, endPoint: .bottom)
                RadialGradient(
                    colors: [glow.opacity(night ? 0.32 : 0.46), glow.opacity(0.13), .clear],
                    center: UnitPoint(x: centre, y: bias), startRadius: 0,
                    endRadius: max(sz.width * 0.68, sz.height * 0.38))
                LinearGradient(
                    colors: [Color.ink.opacity(0.36), .clear, Color.ink.opacity(0.24)], startPoint: .leading,
                    endPoint: .trailing)
                LinearGradient(
                    colors: [Color.ink.opacity(0.74), .clear, .clear, .ink], startPoint: .top,
                    endPoint: .bottom)
                if finish.hasGlass {
                    RadialGradient(
                        colors: [finish.tint.opacity(0.21 * finish.light), .clear],
                        center: UnitPoint(x: -0.04, y: bias - 0.09), startRadius: 0,
                        endRadius: max(sz.width * 0.77, sz.height * 0.41))
                    RadialGradient(
                        colors: [glow.opacity(0.28 * finish.light), .clear],
                        center: UnitPoint(x: 1.0, y: bias + 0.09), startRadius: 0,
                        endRadius: max(sz.width * 0.65, sz.height * 0.34))
                }
            }.frame(width: sz.width, height: sz.height)
        }.allowsHitTesting(false)
    }
}

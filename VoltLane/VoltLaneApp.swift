import SwiftUI
import UserNotifications

#if !LOCAL_VERIFICATION
@main @MainActor
struct VoltLaneApp: App {
    init() {
        #if !(VOLTLANE_UI_TEST && targetEnvironment(simulator))
        UNUserNotificationCenter.current().delegate = UpdateNotificationRouter.shared
        #endif
    }
    @StateObject private var garage = Garage()
    @StateObject private var engine = StudioEngine()
    var body: some Scene {
        #if os(macOS)
        Window("VoltLane", id: "studio") {
            SessionView()
                .environmentObject(garage).environmentObject(engine)
                .frame(minWidth: 940, minHeight: 625)
        }
        .defaultSize(width: 1260, height: 795)
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentMinSize)
        .commands {
            CommandGroup(replacing: .newItem) {}
            CommandMenu("VoltLane") {
                Button(L("Zurück")) { garage.goBack() }
                    .keyboardShortcut("[", modifiers: .command).disabled(!garage.canGoBack)
                Button(L("Hilfe & Anleitung")) { garage.overlay = .manual }
                    .disabled(garage.overlay != nil || garage.networkBusy)
                if !garage.welcome {
                    Divider()
                    ForEach(Array(Module.allCases.prefix(10).enumerated()), id: \.element) { n, item in
                        Button(item.title) { garage.go(item) }.keyboardShortcut(
                            KeyEquivalent(Character(String((n + 1) % 10))), modifiers: .command)
                    }
                    Divider()
                    Button(L("Zeitpläne")) { garage.go(.planner) }.keyboardShortcut(
                        "p", modifiers: [.command, .shift])
                    Button(garage.immersive ? L("Zum Cockpit") : L("3D-Ansicht vergrößern")) {
                        garage.immersive.toggle()
                    }
                    .keyboardShortcut("f", modifiers: [.command, .shift])
                    Button(L("Kamera zurücksetzen")) { garage.camera(garage.look.camera) }.keyboardShortcut(
                        "r", modifiers: .command)
                }
            }
        }
        #else
        WindowGroup {
            #if VOLTLANE_UI_TEST && targetEnvironment(simulator)
            if CommandLine.arguments.contains("--live-gallery") {
                ActivitySamplesView().preferredColorScheme(.dark)
            } else if CommandLine.arguments.contains("--commute-check") {
                ActivityCheckView().environmentObject(garage).preferredColorScheme(.dark)
            } else if CommandLine.arguments.contains("--panel-gallery") {
                PanelGallery().environmentObject(garage).preferredColorScheme(.dark)
            } else {
                SessionView().environmentObject(garage).environmentObject(engine)
            }
            #else
            SessionView().environmentObject(garage).environmentObject(engine)
            #endif
        }
        .backgroundTask(.appRefresh(DisplayPublisher.refreshID)) {
            await DisplayPublisher.shared.refreshInBackground()
        }
        #endif
    }
}
#endif
struct SessionView: View {
    @EnvironmentObject var g: Garage
    @ObservedObject private var shortcuts = ShortcutInbox.shared
    @Environment(\.scenePhase) var scene
    @Environment(\.accessibilityReduceMotion) var motion
    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            ZStack(alignment: .bottom) {
                Color.ink.ignoresSafeArea()
                if size.width >= 935 && size.height >= 555 {
                    Desktop(width: size.width)
                } else {
                    Compact(size: size)
                }
                if let toast = g.notice {
                    Button {
                        g.notice = nil
                    } label: {
                        HStack(spacing: 11) {
                            Image(systemName: toast.symbol).font(.sf(18)).foregroundStyle(g.color)
                            Text(toast.text).multilineTextAlignment(.leading).font(.sf(14, .medium)).fixedSize(
                                horizontal: false, vertical: true)
                            Image(systemName: "xmark").font(.sf(11, .medium)).foregroundStyle(Color.textSoft)
                        }.padding(.horizontal, 18).padding(.vertical, 14)
                            .laneGlass(.sheet, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                            .shadow(color: .black.opacity(0.24), radius: 12, y: 4)
                    }.buttonStyle(SpringPress()).frame(maxWidth: 510)
                        .padding(.horizontal, 18).padding(.bottom, size.width >= 935 || g.welcome ? 21 : 83)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                        .accessibilityLabel(toast.text + L(" · Schließen"))
                }
                #if os(iOS)
                if scene == .background {
                    ZStack {
                        Color.ink.ignoresSafeArea()
                        LaneMark(size: 70)
                    }
                }
                #endif
            }
            #if os(iOS)
            .modifier(AppleEdgeReturn(size: size))
            #endif
            .animation(motion || g.look.reduce ? nil : .snappy(duration: 0.29), value: g.notice?.id)
            .animation(motion || g.look.reduce ? nil : .snappy(duration: 0.29), value: g.menuOpen)
        }
        .environment(\.locale, g.language.locale)
        .preferredColorScheme(.dark)
        .tint(g.color)
        .foregroundStyle(.white)
        .buttonStyle(SpringPress())
        .sheet(item: $g.overlay) { item in
            OverlayView(item: item)
                .environmentObject(g)
                .environment(\.locale, g.language.locale)
                .preferredColorScheme(.dark)
                .tint(g.color)
                .foregroundStyle(.white)
                .buttonStyle(SpringPress())
        }
        .modifier(GlassTheme())
        .onOpenURL { url in g.openDisplay(url) }
        #if os(iOS) && !LOCAL_VERIFICATION
        .onChange(of: g.look.accent) { _,_ in DisplayPublisher.shared.refreshStyle(g) }
        .onChange(of: g.language) { _,_ in DisplayPublisher.shared.refreshStyle(g) }
        #endif
        .task(id: scene == .active ? g.vehicle.nextDemoTick : nil) {
            guard scene == .active, let due = g.vehicle.nextDemoTick else { return }
            // Sleep only until the next simulated edge or a visible progress change.
            // Switching vehicles, editing a plan or backgrounding cancels this task.
            if due > Date() {
                do { try await Task.sleep(for: .seconds(due.timeIntervalSinceNow)) } catch { return }
            }
            guard !Task.isCancelled, g.isDemo, g.vehicle.nextDemoTick == due else { return }
            g.vehicle.advanceDemo(to: Date())
        }
        .task(id: scene == .active) {
            guard scene == .active else { return }
            await g.run()
        }
        .onChange(of: shortcuts.pending, initial: true) { _, _ in
            if scene == .active { shortcuts.consume(in: g) }
        }
        .onChange(of: scene, initial: true) { _, phase in
            g.life(phase)
            if phase == .active {
                shortcuts.consume(in: g)
                UpdateNotificationRouter.shared.garage = g
                UpdateNotificationRouter.shared.follow()
            }
        }
        .task(id:scene == .active && g.currentPulse && !g.welcome) {
            if scene == .active && g.currentPulse {
                g.prepareUpdateAlerts()
                UpdateNotificationRouter.shared.follow()
            }
        }
        .onChange(of:g.networkBusy) { _, busy in
            if !busy { UpdateNotificationRouter.shared.follow() }
        }
        #if os(iOS)
        .sensoryFeedback(.selection, trigger: g.page) { _, _ in g.look.tapFeedback }
        .sensoryFeedback(.impact(weight: .light), trigger: g.serial) { _, _ in g.look.tapFeedback && !g.look.reduce && !g.returningHome }
        #endif
    }
}
struct Desktop: View {
    let width: CGFloat
    @EnvironmentObject var g: Garage
    var body: some View {
        let sidebar = width >= 1170
        HStack(spacing: 0) {
            HStack(spacing: 0) {
                if !g.welcome && !g.immersive { NavigationRail(labels: sidebar) }
                MainStage(inset: width > 1200 ? 34 : 25)
            }
            .background {
                // Both panes share a single light field. Keep the centre of
                // the reflection over the car when the sidebar changes width.
                Backdrop(light:g.showWinter ? .midnight : g.look.light, bias: g.welcome ? 0.53 : 0.46,
                         railWidth: g.welcome || g.immersive ? 0 : (sidebar ? 207 : 76))
                    .ignoresSafeArea()
            }
            if !g.immersive {
                Rectangle().fill(.white.opacity(0.075)).frame(width: 1)
                ZStack {
                    Color.panelBase.overlay(alignment: .top) { PanelLight() }.ignoresSafeArea()
                    if g.welcome {
                        ScrollView {
                            WelcomeActions().padding(.horizontal, 33).padding(.vertical, 36)
                        }.scrollBounceBehavior(.basedOnSize).defaultScrollAnchor(.center)
                    } else {
                        RightPanel()
                    }
                }.frame(width: g.welcome ? max(390, min(465, width * 0.37)) : max(352, min(458, width * 0.335)))
            }
        }
    }
}
struct NavigationRail: View {
    let labels: Bool
    @EnvironmentObject var g: Garage
    @Namespace var selection
    @Environment(\.accessibilityReduceMotion) var motion
    private var pages: [Module] {
        g.reportMode
            ? [.overview, .control, .journeys, .software, .planner]
            : [.overview, .control, .climate, .energy, .planner, .journeys, .safety, .media, .software]
    }
    var body: some View {
        VStack(spacing: 3) {
            HStack(spacing: 9) {
                LaneMark(size: 32)
                if labels {
                    Text("VoltLane").font(.sf(18, .semibold)).tracking(-0.55)
                    Spacer(minLength: 0)
                }
            }.padding(.horizontal, labels ? 11 : 0).padding(.bottom, 11)
            ForEach(pages) { item in
                if item == .journeys && !g.reportMode { Hairline().padding(.horizontal,9).padding(.vertical,4) }
                button(item)
            }
            Spacer(minLength: 6)
            Hairline().padding(.horizontal, 9).padding(.bottom, 9)
            button(.personalize)
            button(.connections)
        }.padding(.horizontal, labels ? 8 : 6).padding(.top, 22).padding(.bottom, 10)
            .frame(width: labels ? 193 : 64)
            .laneGlass(.navigation, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
            .padding(.horizontal, labels ? 7 : 6).padding(.vertical, 7)
            .animation(g.look.reduce || motion ? nil : .snappy(duration: 0.26), value: g.page)
    }
    func button(_ item: Module) -> some View {
        let selected = item == g.page
        return Button {
            g.go(item)
        } label: {
            HStack(spacing: 8) {
                Image(systemName: item.icon).font(.sf(labels ? 17 : 19, selected ? .semibold : .regular)).frame(width: 23)
                if labels {
                    Text(item.title).font(.sf(14, selected ? .semibold : .medium)).lineLimit(1).minimumScaleFactor(
                        0.78)
                    Spacer(minLength: 0)
                }
                if item == .software && g.releaseBanner != nil {
                    Circle().fill(g.color).frame(width: 5, height: 5)
                }
            }
            .foregroundStyle(selected ? g.highlight : Color.textSoft)
            .padding(.horizontal, labels ? 9 : 4).frame(maxWidth: .infinity, minHeight: 37)
            .background {
                if selected {
                    SelectionLight(shape: RoundedRectangle(cornerRadius: 13, style: .continuous))
                        .matchedGeometryEffect(id: "page", in: selection)
                }
            }.contentShape(Rectangle())
        }.help(item.title).accessibilityLabel(item.title).accessibilityAddTraits(selected ? .isSelected : [])
    }
}
struct RightPanel: View {
    @EnvironmentObject var g: Garage
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center) {
                Text(g.page.title).font(.sf(26, .semibold)).tracking(-0.8).lineLimit(1).minimumScaleFactor(0.72)
                Spacer(minLength: 6)
                if g.page == .overview {
                    CircleTool("link", L("Verbindungen"), size: 36) { g.go(.connections) }
                } else {
                    CircleTool("xmark", L("Zurück zur Übersicht"), size: 35) { g.go(.overview) }
                }
            }.padding(.top, 30).padding(.horizontal, 24).padding(.bottom, 17)
            ScrollView {
                Details(compact: false).padding(.horizontal, 24).padding(.top, 14).padding(.bottom, 32)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }.scrollBounceBehavior(.basedOnSize).id(g.page)
        }
    }
}

struct Compact: View {
    @ViewState private var plateFocused = false
    var size: CGSize
    @EnvironmentObject var g: Garage
    var hasStage: Bool {
        guard !g.reportMode || !g.page.needsCar else { return false }
        return [.overview, .control, .climate, .energy, .personalize, .safety].contains(g.page)
    }
    var body: some View {
        let inset: CGFloat = size.width < 370 ? 16 : 22
        let center = max(295, min(620, size.width))
        let tiny = size.height < 480
        let pinned = g.page == .personalize && !g.welcome
        let smallPlateView = pinned && plateFocused && !g.menuOpen && size.height < 550
        let high = g.page == .overview || g.welcome
        let previewHeight =
            high
            ? max(218, min(center * 0.813, size.height * 0.367)) : max(178, min(center * 0.55, size.height * 0.295))
        ZStack(alignment: .bottom) {
            if g.immersive {
                ZStack(alignment: .bottom) {
                    Backdrop(light: g.look.light).ignoresSafeArea()
                    StudioSurface().padding(.bottom, 46)
                    CameraStrip(compact: true).padding(.horizontal, 12).padding(.bottom, 8)
                }
            } else if size.width >= 644 && size.width > size.height * 1.24 {
                WideCompact(size: size)
            } else {
                VStack(spacing: 0) {
                    if hasStage && !pinned && !g.welcome {
                        let controlHeight = max(144, min(210, previewHeight * 0.87))
                        // Keep the climate power button above the bottom bar.
                        let cabinHeight = max(220, min(342, size.height * 0.364))
                        StageScroll(
                            inset: inset, center: center,
                            height: g.page == .control ? controlHeight : g.page == .climate ? cabinHeight : previewHeight
                        )
                    } else {
                        if pinned {
                            VStack(alignment: .leading, spacing: 0) {
                                CompactHeader(
                                    inset: inset, hasStage: hasStage, previewHeight: previewHeight,
                                    minimize: size.height < 550)
                            }.centeredWidth(center)
                                .padding(.bottom, 10)
                                .background { Backdrop(light: g.showWinter ? .midnight : g.look.light, bias: 0.54).ignoresSafeArea(edges: .top) }
                            Hairline()
                        }
                        ScrollViewReader { reader in
                            ScrollView {
                                VStack(alignment: .leading, spacing: 0) {
                                    Color.clear.frame(height: 1).id("top")
                                    if !pinned {
                                        CompactHeader(inset: inset, hasStage: hasStage, previewHeight: previewHeight)
                                    }
                                    if g.welcome {
                                        WelcomeActions(compact: true).padding(.horizontal, inset).padding(.bottom, 28)
                                    } else {
                                        Details(compact: true).padding(.horizontal, inset).padding(
                                            .top, hasStage ? 17 : 0
                                        ).padding(.bottom, 26)
                                    }
                                }.centeredWidth(center)
                                    .background(alignment: .top) {
                                        if !pinned && (hasStage || g.welcome) {
                                            Backdrop(
                                                light: g.look.light,
                                                bias: g.page == .overview && !g.welcome ? 0.53 : 0.47
                                            )
                                            .frame(height: previewHeight + (high ? 285 : 195)).padding(.top, -42)
                                        }
                                    }
                            }
                            .overlay(alignment: .bottom) {
                                if !g.welcome && !smallPlateView {
                                    LinearGradient(colors: [Color.ink.opacity(0), Color.ink],
                                                   startPoint: .top, endPoint: .bottom)
                                        .frame(height: 32).allowsHitTesting(false).accessibilityHidden(true)
                                }
                            }
                            .padding(.bottom, g.welcome || smallPlateView ? 0 : 68)
                            .background(alignment: .top) {
                                if pinned { PanelLight() }
                            }
                            .scrollIndicators(.hidden)
                            .scrollBounceBehavior(.basedOnSize)
                            .scrollDismissesKeyboard(.interactively)
                            .onChange(of: g.page) { _, _ in reader.scrollTo("top", anchor: .top) }
                            .onChange(of: g.welcome) { _, _ in reader.scrollTo("top", anchor: .top) }
                            .onChange(of: g.serial) { _, _ in
                                if !pinned && hasStage && (g.page == .energy || g.page == .control) {
                                    reader.scrollTo("top", anchor: .top)
                                }
                            }
                        }
                    }
                }
                .onPreferenceChange(PlateFocusKey.self) { plateFocused = $0 }
                .accessibilityHidden(g.menuOpen).allowsHitTesting(!g.menuOpen)
                if !g.welcome && !smallPlateView {
                    LinearGradient(stops:[
                        .init(color:Color.ink.opacity(0),location:0),
                        .init(color:Color.ink.opacity(0.94),location:0.23),
                        .init(color:Color.ink,location:0.50)
                    ],startPoint:.top,endPoint:.bottom)
                    .frame(height:145).offset(y:58).allowsHitTesting(false).accessibilityHidden(true)
                    if g.menuOpen { MenuSheet().transition(.move(edge: .bottom).combined(with: .opacity)) }
                    BottomRail().padding(.horizontal, tiny ? 18 : 12).padding(.bottom, 5)
                }
            }
        }
    }
}

// A landscape iPhone keeps the vehicle in view next to the active inspector.
struct WideCompact: View {
    let size: CGSize
    @EnvironmentObject var g: Garage
    var body: some View {
        let panel = max(312, min(468, size.width * 0.453))
        let low = size.height < 335
        HStack(spacing: 0) {
            ZStack(alignment: .bottom) {
                VStack(spacing: 0) {
                    if size.height > 180 {
                        if g.welcome {
                            HStack(spacing: 9) {
                                LaneMark(size: 30)
                                Text("VoltLane").font(.sf(21, .semibold)).tracking(-0.7)
                                Spacer()
                                LanguageMenu()
                            }.padding(.horizontal, 16).padding(.top, 13)
                        } else {
                            HStack(spacing: 6) {
                                if low {
                                    CircleTool(
                                        "arrow.up.left.and.arrow.down.right", L("3D in voller Größe"), size: 31
                                    ) {
                                        g.immersive = true
                                    }
                                }
                                Text(g.vehicleTitle).font(.sf(22, .semibold)).lineLimit(1).minimumScaleFactor(
                                    0.65)
                                Spacer(minLength: 1)
                                SourceLink()
                            }.padding(.horizontal, 15).padding(.top, 9)
                            if !low { BatteryHeading(compact: true).padding(.horizontal, 15).padding(.top, 2) }
                        }
                    }
                    let showCabin = g.page == .climate && !g.welcome && !g.immersive && !g.reportMode
                    Group {
                        if showCabin { CabinMap() }
                        else { StudioSurface() }
                    }.frame(maxWidth: .infinity, maxHeight: .infinity).clipped()
                    if !g.welcome && !low && !showCabin { CameraStrip(compact: true).padding(.horizontal, 8).padding(.bottom, 5) }
                }
                .padding(.bottom, g.welcome ? 0 : 69)
                .accessibilityHidden(g.menuOpen).allowsHitTesting(!g.menuOpen)
                if !g.welcome {
                    if g.menuOpen { MenuSheet().transition(.move(edge: .bottom).combined(with: .opacity)) }
                    BottomRail().padding(.horizontal, 7).padding(.bottom, 3)
                }
            }
            .clipped()
            .background {
                // Clip only the interactive column. Let the gradient extend
                // underneath the camera cutout and the home indicator.
                Backdrop(light: g.look.light, bias: 0.51)
                    .ignoresSafeArea(.container, edges: [.leading, .top, .bottom])
            }
            Rectangle().fill(.white.opacity(0.09)).frame(width: 1)
            VStack(alignment: .leading, spacing: 0) {
                if !g.welcome {
                    HStack(spacing: 9) {
                        Text(g.page.title).font(.sf(20, .semibold)).lineLimit(1).minimumScaleFactor(0.75)
                        Spacer(minLength: 2)
                        if g.page == .overview {
                            CircleTool("slider.horizontal.3", L("Studio anpassen"), size: 34) { g.go(.personalize) }
                        } else {
                            CircleTool("chevron.left", L("Zurück"), size: 34) { g.goBack() }.accessibilityIdentifier("nav.back")
                        }
                    }.padding(.horizontal, 15).padding(.vertical, 9)
                    Hairline()
                }
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        if g.welcome {
                            WelcomeActions(compact: true)
                        } else {
                            if g.page == .overview {
                                if low { BatteryHeading(compact: true) }
                                ShortcutBar(compact: true)
                            }
                            Details(compact: true)
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 15)
                        .padding(.top, g.welcome ? 20 : 13).padding(.bottom, 24)
                }.scrollBounceBehavior(.basedOnSize).scrollDismissesKeyboard(.interactively).id(g.page)
            }.frame(width: panel).background(
                Color.panelBase.overlay(alignment: .top) { PanelLight() }.ignoresSafeArea())
        }
    }
}

// Keep the interactive preview above the personalization inspector. When the
// keyboard uses most of the available height the inspector keeps its identity.
struct CompactHeader: View {
    @EnvironmentObject var g: Garage
    let inset: CGFloat
    let hasStage: Bool
    let previewHeight: CGFloat
    var minimize = false
    var titleOnly = false
    var body: some View {
        if g.welcome {
            HStack {
                HStack(spacing: 9) {
                    LaneMark(size: 34)
                    Text("VoltLane").font(.sf(22, .semibold)).tracking(-0.7)
                }
                Spacer()
                LanguageMenu()
            }.padding(.horizontal, inset).padding(.top, 13)
        } else if g.page == .overview {
            VStack(spacing: 2) {
                HeaderName(compact: true)
                BatteryHeading(compact: true)
            }.padding(.horizontal, inset).padding(.top, 12)
        } else {
            HStack(spacing: 12) {
                CircleTool("chevron.left", L("Zurück"), size: 37) { g.goBack() }.accessibilityIdentifier("nav.back")
                Text(g.page.title).font(.sf(24, .semibold)).tracking(-0.7).minimumScaleFactor(0.7).lineLimit(1)
                Spacer(minLength: 0)
                if g.page != .connections {
                    SourceLink()
                }
            }.padding(.horizontal, inset).padding(.top, 12).padding(.bottom, hasStage ? 0 : 20)
        }
        // Keep the curved plate visible above the software keyboard. Reuse
        // the existing WebKit surface when the keyboard animates in or out.
        if !titleOnly && (hasStage || g.welcome) {
            StudioSurface()
                .frame(height: minimize ? min(118, previewHeight * 0.56) : previewHeight)
                .clipped()
            if !g.welcome && !minimize {
                CameraStrip(compact: true).frame(maxWidth: .infinity).padding(.horizontal, inset).padding(
                    .top, g.page == .overview ? -21 : -4)
                if g.page == .overview {
                    ShortcutBar(compact: true).frame(maxWidth: .infinity).padding(.horizontal, inset).padding(
                        .top, 15)
                }
            }
        }
    }
}

struct BottomRail: View {
    @GestureState private var hovered: Int?
    @Environment(\.layoutDirection) private var layout
    @State private var railWidth = CGFloat.zero

    // A slide previews the destination. Commit it only when the finger
    // lifts in the bar. No vehicle action can be triggered by this gesture.
    private func tab(at point:CGPoint)->Int? {
        guard railWidth > 40, point.x >= 0, point.x <= railWidth,
              (-8...70).contains(point.y) else { return nil }
        let x = layout == .rightToLeft ? railWidth - point.x : point.x
        return min(5,max(0,Int((x-6) * 6 / (railWidth-12))))
    }
    private var slide: some Gesture {
        DragGesture(minimumDistance:16,coordinateSpace:.local)
            .updating($hovered) { value,highlight,_ in
                guard abs(value.translation.width)>abs(value.translation.height) else { highlight=nil;return }
                highlight=tab(at:value.location)
            }
            .onEnded { value in
                guard abs(value.translation.width)>abs(value.translation.height),
                      let index=tab(at:value.location) else {return}
                if index == 5 {g.menuOpen=true}
                else if pages.indices.contains(index) {g.go(pages[index])}
            }
    }
    @EnvironmentObject var g: Garage
    @Environment(\.accessibilityReduceMotion) var motion
    @Namespace var current
    var pages: [Module] {
        g.reportMode
            ? [.overview, .control, .journeys, .software, .planner]
            : [.overview, .control, .climate, .energy, .planner]
    }
    var body: some View {
        HStack(spacing: 1) {
            chip(.overview, L("Auto"))
            chip(.control, L("Türen"))
            chip(pages[2], pages[2].title)
            chip(pages[3], pages[3].title)
            chip(.planner, L("Planen"))
            chip(nil, L("Mehr"))
        }.padding(.horizontal,6).padding(.vertical,5).frame(maxWidth: 520)
            .laneGlass(.navigation, in: Capsule())
            .shadow(color: .black.opacity(0.3), radius: 17, y: 6)
            .onGeometryChange(for:CGFloat.self) { $0.size.width } action: { railWidth=$0 }
            .simultaneousGesture(slide)
            .animation(motion || g.look.reduce ? nil : .snappy(duration: 0.19),value:hovered)
    }
    func chip(_ module: Module?, _ title: String) -> some View {
        let more = !pages.contains(g.page)
        let selected = module == nil ? g.menuOpen || more : g.page == module && !g.menuOpen
        let index = module.flatMap { pages.firstIndex(of:$0) } ?? 5
        let active = hovered.map { $0 == index } ?? selected
        return Button {
            if let module { g.go(module) } else { g.menuOpen.toggle() }
        } label: {
            VStack(spacing: 4) {
                Image(systemName: module?.icon ?? (g.menuOpen ? "xmark" : "ellipsis")).font(.sf(18.5, active ? .semibold : .regular)).frame(
                    height: 21)
                    .overlay(alignment:.topTrailing) {
                        if module == nil && g.releaseBanner != nil {
                            Circle().fill(Color.mintLight).frame(width:6,height:6).offset(x:5,y:-1)
                        }
                    }
                Text(title).font(.sf(10.5, active ? .semibold : .medium)).lineLimit(1).minimumScaleFactor(0.73)
            }.frame(maxWidth: .infinity, minHeight: 52)
                .foregroundStyle(active ? g.highlight : Color.textSoft)
                .background {
                    if active {
                        SelectionLight(shape: RoundedRectangle(cornerRadius:22,style:.continuous)).matchedGeometryEffect(id: "tab", in: current)
                    }
                }
                .animation(motion || g.look.reduce ? nil : .snappy(duration: 0.28), value: g.page)
                .contentShape(Rectangle())
        }.accessibilityAddTraits(selected ? .isSelected : [])
            .accessibilityIdentifier("tab." + (module?.rawValue ?? "more"))
    }
}
struct MenuSheet: View {
    @EnvironmentObject var g: Garage
    @ViewState private var contentHeight: CGFloat = 495
    var pages: [Module] {
        g.reportMode
            ? [.connections, .personalize]
            : [.journeys, .safety, .media, .software, .personalize, .connections]
    }
    var body: some View {
        ZStack(alignment: .bottom) {
            Color.black.opacity(0.53).ignoresSafeArea().onTapGesture { g.menuOpen = false }.accessibilityHidden(true)
            ScrollView {
                VStack(spacing: 1) {
                    HStack {
                        Text(L("Mehr")).font(.sf(22, .semibold)).tracking(-0.65)
                        Spacer()
                        LanguageMenu()
                        Button {
                            g.menuOpen = false
                            g.overlay = .manual
                        } label: {
                            Label(L("Hilfe"), systemImage: "questionmark.circle")
                                .font(.sf(14, .medium)).foregroundStyle(g.color).frame(minHeight: 41)
                        }
                    }.padding(.bottom, 4)
                    ForEach(pages) { item in
                        if item == .personalize && !g.reportMode { Hairline().padding(.vertical,6) }
                        LineItem(item.icon, item.title, item == .software ? g.releaseBanner?.headline ?? "" : "",
                                 accent:item == g.page || (item == .software && g.releaseBanner != nil)) {
                            g.go(item)
                        }.accessibilityHint(item.explanation)
                    }
                    if g.reportMode {
                        Hairline().padding(.vertical, 6)
                        if g.fleetSaved {
                            LineItem("car.side", L("Zum verbundenen Tesla"), accent: true) { g.enter(.tesla) }
                        } else {
                            LineItem(
                                "car.side", g.setupButton, detail: L("Für Klima, Laden und Live-Daten"), accent: true
                            ) {
                                g.menuOpen = false
                                g.beginSetup()
                            }
                        }
                    }
                }.padding(.horizontal, 22).padding(.top, 11).padding(.bottom, 14)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = ceil($0) }
            }.scrollBounceBehavior(.basedOnSize)
                .frame(maxWidth: 510, maxHeight: min(contentHeight, g.reportMode ? 282 : 522))
                .laneGlass(.sheet, in: RoundedRectangle(cornerRadius: 30, style: .continuous))
                .accessibilityAction(.escape) { g.menuOpen = false }
                .padding(.horizontal, 15).padding(.bottom, 78)
        }
    }
}

import SwiftUI

struct LaneMark: View {
    var size: CGFloat = 32
    @EnvironmentObject var g: Garage
    var body: some View {
        Canvas { context, dim in
            let side = dim.width
            let color = g.color
            context.scaleBy(x: side / 840, y: side / 840)
            context.translateBy(x: -92, y: -92)
            context.fill(
                Path(LaneGlyph.approach),
                with: .linearGradient(
                    Gradient(colors: [.white, color, color.opacity(0.55)]),
                    startPoint: CGPoint(x: 213, y: 226), endPoint: CGPoint(x: 442, y: 707)))
            context.fill(
                Path(LaneGlyph.express),
                with: .linearGradient(
                    Gradient(colors: [.white, color, color]),
                    startPoint: CGPoint(x: 828, y: 240), endPoint: CGPoint(x: 515, y: 800)))

            context.blendMode = .destinationOut
            context.fill(Path(LaneGlyph.glint),with:.color(.white))
        }.frame(width: size, height: size).accessibilityHidden(true)
    }
}
struct HeaderName: View {
    var compact = false
    var minimal = false
    @EnvironmentObject var g: Garage
    var body: some View {
        HStack(alignment: .center, spacing: 9) {
            VStack(alignment: .leading, spacing: 3) {
                Text(g.vehicleTitle).font(.sf(compact ? 33 : 42, .semibold)).tracking(compact ? -1.32 : -1.56)
                    .lineLimit(1).minimumScaleFactor(0.62)
                if !g.vehicleDetail.isEmpty {
                    Text(g.vehicleDetail)
                        .font(.sf(compact ? 12 : 14, .medium)).foregroundStyle(Color.textSoft)
                        .lineLimit(1).minimumScaleFactor(0.8)
                }
            }.layoutPriority(1)
            Spacer(minLength: 0)
            if !g.welcome {
                SourceLink(setup:true).layoutPriority(2)
                if !minimal {
                    CircleTool(
                        "paintpalette", L("Studio anpassen"), selected: g.page == .personalize,
                        size: compact ? 39 : 42
                    ) { g.go(.personalize) }
                }
            } else {
                LaneMark(size: 42)
            }
        }
    }
}

struct BatteryHeading: View {
    var compact = false
    @EnvironmentObject var g: Garage
    var body: some View {
        let v = g.visibleCar
        let l = g.look
        if g.reportMode {
            HStack(spacing: 8) {
                Image(systemName: "road.lanes").foregroundStyle(g.color)
                Text(amount(v.odometer, "km", 1)).font(.numerals(compact ? 17 : 19, .medium))
                Spacer(minLength: 5)
                Button {
                    g.go(.journeys)
                } label: {
                    Label(L("Meine Fahrten"), systemImage: "chart.bar.xaxis")
                        .foregroundStyle(g.color).font(.sf(13, .medium)).frame(minHeight: 33)
                }
            }.lineLimit(1).minimumScaleFactor(0.7)
        } else {
            let summary = EnergyReadout(g)
            let percent = amount(summary.level, "%")
            let distance = amount(summary.range, "km")
            HStack(spacing: 10) {
                Button {
                    withAnimation(.snappy(duration: 0.22)) { g.look.mileageFirst.toggle() }
                } label: {
                    HStack(spacing: 8) {
                        TinyBattery(level: summary.level, active: summary.active)
                        Text(l.mileageFirst ? distance : percent).font(.numerals(compact ? 18 : 20, .semibold))
                            .contentTransition(.numericText())
                        Text(l.mileageFirst ? percent : distance).font(.sf(compact ? 14 : 15, .medium))
                            .foregroundStyle(
                                Color.textSoft)
                    }.lineLimit(1).minimumScaleFactor(0.72).frame(minHeight: 33)
                }.buttonStyle(SpringPress()).help(L("Prozent und Reichweite tauschen"))
                Spacer(minLength: 0)
                if let drive = v.driveReading(at: g.lastClock), g.sceneActive {
                    HStack(spacing: 7) {
                        Text(drive.direction.rawValue).font(.sf(13,.semibold)).foregroundStyle(g.color)
                            .frame(width: 26, height: 26).background(g.color.opacity(0.13), in: Circle())
                        VStack(alignment: .trailing, spacing: 1) {
                            Text(String(drive.kmh) + " km/h").font(.numerals(compact ? 16 : 19,.semibold))
                            Text(drive.time.formatted(.dateTime.locale(g.language.locale).hour().minute().second()))
                                .font(.sf(10,.medium)).foregroundStyle(Color.textSoft)
                        }
                    }.lineLimit(1).minimumScaleFactor(0.7).monospacedDigit()
                        .accessibilityElement(children: .combine).accessibilityIdentifier("motion.sample")
                } else if !v.isDemo && summary.last, let stamp = summary.stamp, stamp != .distantPast {
                    Label(L("Stand") + " " + timeLabel(stamp), systemImage: "clock").font(.sf(compact ? 11 : 13, .medium))
                        .foregroundStyle(
                            Color.textSoft
                        ).lineLimit(1).minimumScaleFactor(0.7)
                } else if let locked = v.flag(.locked), v.available && !v.snapshotOnly {
                    Button {
                        g.go(.safety)
                    } label: {
                        Label(
                            locked ? L("Verriegelt") : L("Entriegelt"),
                            systemImage: locked ? "lock.fill" : "lock.open.fill"
                        )
                        .font(.sf(compact ? 12 : 13, .medium)).labelStyle(.titleAndIcon)
                        .foregroundStyle(locked ? Color.white.opacity(0.78) : .orange)
                        .lineLimit(1).minimumScaleFactor(0.8)
                    }.buttonStyle(SpringPress())
                }
            }
        }
    }
}
/// The car stays visible above a compact lens tray on a portrait phone.
/// The same controls are an anchored popover on wider screens.
struct CameraStrip: View {
    @EnvironmentObject private var engine: StudioEngine
    @Environment(\.accessibilityReduceMotion) var motion
    @EnvironmentObject var g: Garage
    @ViewState private var choosing = false
    @ViewState private var detail = false
    @ViewState private var swipedAt = Date.distantPast
    #if os(iOS)
    @Environment(\.verticalSizeClass) private var vertical
    @Environment(\.horizontalSizeClass) private var horizontal
    #endif
    var compact = false
    private var moving: Bool { !(motion || g.look.reduce) }
    private var viewName: String {
        if g.tour { return "360°" }
        if g.shot == .left || g.shot == .right { return "3D" }
        return g.shot.title
    }
    private let outside: [Shot] = [.studio,.front,.side,.rear,.top]
    private let closeups: [Shot] = [.port,.climate,.tires,.plate]
    private func cycle(_ step:Int) {
        guard !choosing, !g.tour else { return }
        let all = outside + closeups
        let index = all.firstIndex(of:g.shot) ?? 0
        let shot = all[(index + step + all.count) % all.count]
        g.camera(shot)
    }
    var body: some View {
        HStack(spacing: compact ? 4 : 7) {
            if !compact || g.immersive {
                CircleTool("chevron.left", L("Nach links drehen"), size:44) { g.camera(.left) }
            }
            HStack(spacing:0) {
                tool(g.immersive ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right",
                     g.immersive ? L("Vollbild beenden") : L("3D in voller Größe")) {
                    if g.immersive { g.goBack() } else { g.immersive = true }
                }
                split
                picker
                split
                if g.immersive && moving {
                    tool(g.tour ? "pause.fill" : "play.fill",g.tour ? L("Rundfahrt anhalten") : L("360°-Ansicht"),
                         on:g.tour) { toggleTour() }
                } else {
                    tool("viewfinder", L("Markierungen am Fahrzeug"),on:g.look.showMarkers) {
                        g.look.showMarkers.toggle()
                    }
                }
            }.padding(.horizontal,4).laneGlass(.tool,in:Capsule())
            if !compact || g.immersive {
                CircleTool("chevron.right", L("Nach rechts drehen"), size:44) { g.camera(.right) }
            }
        }.frame(maxWidth:compact ? 356:446)
            .onChange(of:g.page) { _,_ in choosing = false }
            .onChange(of:choosing) { _,shown in g.choosingCamera = shown }
            .onDisappear { if choosing { g.choosingCamera = false } }
    }
    private var split: some View {
        Spacer().frame(width: 1).accessibilityHidden(true)
    }
    private func tool(_ symbol:String,_ title:String,on:Bool = false,action:@escaping () -> Void) -> some View {
        Button(action:action) {
            Image(systemName:symbol).font(.sf(16,.medium))
                .foregroundStyle(on ? g.highlight : Color.white.opacity(0.82))
                .frame(width:44,height:44).contentShape(Rectangle())
        }.buttonStyle(SpringPress()).help(title).accessibilityLabel(title)
            .accessibilityAddTraits(on ? .isSelected : [])
    }
    private var trigger: some View {
        Button {
            guard Date().timeIntervalSince(swipedAt) > 0.30 else { return }
            detail = closeups.contains(g.shot)
            choosing.toggle()
        } label: {
            HStack(spacing:7) {
                Image(systemName:g.showWinter ? "snowflake" : g.tour ? "rotate.3d" : icon(g.shot)).font(.sf(15,.medium))
                    .foregroundStyle(g.highlight)
                Text(viewName).font(.sf(13,.semibold)).lineLimit(1).minimumScaleFactor(0.7)
                Image(systemName:"chevron.down").font(.sf(10,.semibold)).foregroundStyle(Color.textSoft)
            }.padding(.horizontal,13).frame(height:34)
                .background(.white.opacity(0.068),in:Capsule())
                .frame(minHeight:44).contentShape(Rectangle())
        }.buttonStyle(SpringPress()).accessibilityLabel(L("Perspektive wählen")).accessibilityValue(viewName)
            .help(L("Perspektive wechseln, Rundfahrt starten oder Markierungen anzeigen"))
            .simultaneousGesture(DragGesture(minimumDistance:16)
                .onChanged { v in
                    if abs(v.translation.width) > 24 && Date().timeIntervalSince(swipedAt) > 0.22 { swipedAt = Date() }
                }.onEnded { v in
                    let dx = v.translation.width
                    if abs(dx) >= 38 && abs(dx) > 2 * abs(v.translation.height) {
                        swipedAt = Date()
                        cycle(dx < 0 ? 1 : -1)
                    }
                })
            .accessibilityAction(named:L("Nach links drehen")) { cycle(1) }
            .accessibilityAction(named:L("Nach rechts drehen")) { cycle(-1) }
            .accessibilityAction(named:L("Ansicht zurücksetzen")) { g.camera(.studio) }
    }
    @ViewBuilder private var picker: some View {
        #if os(iOS)
        if horizontal == .compact && vertical != .compact {
            trigger.sheet(isPresented:$choosing) {
                tray.padding(.top,10)
                    .presentationDetents([.height(228)])
                    .presentationDragIndicator(.visible)
                    .presentationCornerRadius(31)
                    .presentationBackground(Color.ink)
                    .preferredColorScheme(.dark)
            }
        } else {
            trigger.popover(isPresented:$choosing) {
                tray.frame(width:360).presentationCompactAdaptation(.popover).preferredColorScheme(.dark)
            }
        }
        #else
        trigger.popover(isPresented:$choosing,arrowEdge:.bottom) {
            tray.frame(width:394).preferredColorScheme(.dark)
        }
        #endif
    }
    private var tray: some View {
        VStack(spacing:12) {
            HStack(spacing:8) {
                Choices(labels:[L("Fahrzeug"),L("Details")],selected:detail ? 1:0) { showGroup($0 == 1) }
                tool("xmark",L("Schließen")) { choosing = false }
            }
            HStack(alignment:.top,spacing:2) {
                ForEach(detail ? closeups:outside) { view in
                    let active = !g.tour && g.shot == view
                    Button {
                        choosing = false
                        g.camera(view)
                    } label: {
                        VStack(spacing:7) {
                            Image(systemName:icon(view)).font(.sf(21,.medium)).frame(height:30)
                            Text(view.title).font(.sf(12,active ? .semibold:.medium))
                                .lineLimit(1).minimumScaleFactor(0.7)
                        }.frame(maxWidth:.infinity,minHeight:72)
                            .foregroundStyle(active ? g.highlight : .white)
                            .background(active ? g.highlight.opacity(0.12) : .clear,in:RoundedRectangle(cornerRadius:18))
                            .contentShape(Rectangle())
                    }.buttonStyle(SpringPress()).accessibilityLabel(view.title)
                        .accessibilityAddTraits(active ? .isSelected : [])
                        .accessibilityIdentifier("lens." + view.rawValue)
                }
            }.simultaneousGesture(DragGesture(minimumDistance:24).onEnded { v in
                if abs(v.translation.width) > abs(v.translation.height)*1.5 { showGroup(v.translation.width < 0) }
            })
            Hairline()
            HStack(spacing:0) {
                if moving {
                    Button { choosing = false; toggleTour() } label: {
                        Label(g.tour ? L("Rundfahrt anhalten") : L("360° im Vollbild"),
                              systemImage:g.tour ? "pause.fill":"rotate.3d")
                            .font(.sf(14,.medium)).lineLimit(1).minimumScaleFactor(0.75)
                            .frame(minHeight:44).contentShape(Rectangle())
                    }.buttonStyle(SpringPress())
                }
                Spacer(minLength:0)
                tool("viewfinder", L("Markierungen"),on:g.look.showMarkers) { g.look.showMarkers.toggle() }
                tool("arrow.counterclockwise",L("Ansicht zurücksetzen")) { choosing = false; g.camera(.studio) }
                tool("arrow.clockwise",L("3D erneut laden")) { choosing = false; engine.reload() }
                    .accessibilityIdentifier("studio.reload")
            }.foregroundStyle(Color.textSoft)
        }.padding(.horizontal,16).padding(.vertical,10)
    }
    private func showGroup(_ next:Bool) {
        withAnimation(moving ? .snappy(duration:0.22):nil) { detail = next }
    }
    private func toggleTour() {
        if g.tour { g.tour = false }
        else { g.immersive = true; g.camera(.studio); g.tour = true }
    }
    private func icon(_ shot:Shot) -> String {
        switch shot {
        case .front: return "car"
        case .rear: return "car.rear"
        case .plate: return "textformat.abc"
        case .rim: return "circle.hexagongrid"
        case .port: return "ev.plug.dc.ccs2"
        case .side: return "car.side"
        case .top: return "car.top.door.front.left.open"
        case .climate: return "fan"
        case .tires: return "tirepressure"
        default: return "cube"
        }
    }
}
struct ShortcutBar: View {
    var compact = false
    @EnvironmentObject var g: Garage
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        if g.reportMode {
            HStack(spacing: 10) {
                if g.reports.needsLogin || !g.nataEnabled {
                    Primary(L("Bericht verbinden"), "chart.xyaxis.line", working: g.readBusy) { g.startReportLogin() }
                } else {
                    Primary(L("Bericht aktualisieren"), "arrow.clockwise", quiet: true, working: g.readBusy) {
                        g.readPrivate(manual: true)
                    }
                }
                CircleTool("link", L("Verbindungen"), size: 49) { g.go(.connections) }
            }.frame(maxWidth: 510)
        } else {
            let car = g.visibleCar
            HStack(alignment: .top, spacing: 0) {
                ForEach(g.look.shortcuts.indices, id: \.self) { i in
                    let choice = g.look.shortcuts[i]
                    let status = choice.status(car, backup: g.shortcutMemory.snapshot ?? g.vehicle)
                    let saved = status.savedAt != nil
                    let active = !saved && status.value == true && choice != .lock
                    let alert = choice == .lock && status.value == false
                    let tint = alert ? Color.orange : active ? g.highlight : Color.textSoft
                    Button {
                        g.performShortcut(choice)
                    } label: {
                        VStack(spacing: 0) {
                            Image(systemName: choice == .lock && status.value == nil ? "questionmark.circle" : choice.icon(status.value))
                                .font(.sf(compact ? 21 : 23, .medium))
                                .symbolRenderingMode(.hierarchical)
                                .foregroundStyle(active || alert ? tint : Color.white.opacity(0.94))
                                .frame(width:compact ? 50:56, height:compact ? 50:56)
                                .background {
                                    if active {
                                        SelectionLight(shape:Circle())
                                    }
                                }
                                .laneGlass(.tool,in:Circle(),interactive:true)
                                .symbolEffect(.bounce,options:.nonRepeating,value:reduceMotion || g.look.reduce ? nil : status.value)
                            Text(choice.label)
                                .font(.sf(compact ? 12 : 13, .semibold))
                                .foregroundStyle(Color.white.opacity(0.94))
                                .padding(.top, compact ? 4 : 6)
                            if let text = status.caption {
                                HStack(spacing: 3) {
                                    if saved {
                                        Image(systemName: "clock").font(.sf(compact ? 9 : 10, .medium))
                                    }
                                    Text(text).font(.sf(compact ? 11 : 12, .medium))
                                }
                                .foregroundStyle(tint)
                                .padding(.top, 1)
                            }
                        }
                        .lineLimit(1).minimumScaleFactor(0.74)
                        .padding(.horizontal, 2)
                        .frame(maxWidth: .infinity, minHeight: compact ? 83 : 94, alignment: .top)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(SpringPress())
                    .accessibilityLabel(choice.label)
                    .accessibilityValue(status.spokenValue)
                    .accessibilityIdentifier("quick." + choice.rawValue)
                    .help((saved ? status.spokenValue + "\n" : "") + status.hint + L(" · zum Ändern Rechtsklick oder lange drücken"))
                    .accessibilityHint(status.hint + ". " + L("Lange drücken, um den Schnellzugriff zu ändern."))
                    .contextMenu {
                        ForEach(Quick.allCases) { q in
                            Button {
                                g.look.assign(q, slot: i)
                            } label: {
                                Label(q.label, systemImage: q == choice ? "checkmark" : q.icon())
                            }
                        }
                    }
                }
            }
            .padding(.vertical,compact ? 1:5)
            .frame(maxWidth:520)

        }
    }
}

struct MainStage: View {
    @EnvironmentObject var g: Garage
    var inset: CGFloat = 32
    var body: some View {
        GeometryReader { geo in
            let narrow = geo.size.width < 530
            let low = geo.size.height < 690
            VStack(alignment: .center, spacing: 0) {
                if g.welcome {
                    HStack(spacing: 12) {
                        LaneMark(size: 36)
                        Text("VoltLane").font(.sf(23, .semibold)).tracking(-0.65)
                        Spacer()
                        LanguageMenu()
                    }
                    .padding(.horizontal, inset)
                } else {
                    VStack(spacing: 9) {
                        HeaderName(compact: narrow, minimal: g.immersive)
                        BatteryHeading(compact: narrow)
                    }.padding(.horizontal, inset)
                }
                let showCabin = g.page == .climate && !g.welcome && !g.immersive && !g.reportMode
                StudioSurface(cabinMap: showCabin).frame(maxWidth: .infinity, maxHeight: .infinity).clipped()
                if g.welcome {
                    HStack(spacing: 7) {
                        Image(systemName: "hand.draw")
                        Text(L("Ziehen zum Drehen  ·  Scrollen zum Zoomen"))
                    }.font(.sf(13, .medium)).foregroundStyle(Color.textSoft).padding(.bottom, 19)
                } else if !showCabin {
                    CameraStrip(compact: narrow).padding(.horizontal, min(inset, 20))
                    if !g.immersive {
                        ShortcutBar(compact: narrow || low).padding(.top, low ? 16 : 26).padding(.horizontal, inset)
                        if !low {
                            HStack(alignment: .center, spacing: 10) {
                                if g.isDemo {
                                    Image(systemName: "flask").foregroundStyle(g.color)
                                    Text(L("Vorschau mit Beispieldaten"))
                                } else if g.inFlight {
                                    ProgressView().controlSize(.small)
                                    Text(L("Warte auf Bestätigung …"))
                                } else {
                                    Image(systemName: "clock")
                                    Text(g.visibleCar.dataLabel)
                                }
                                Spacer()
                                Button {
                                    g.go(g.isDemo ? .connections : .personalize)
                                } label: {
                                    Text(g.isDemo ? L("Verbinden") : L("Anpassen")).foregroundStyle(g.color)
                                        .fontWeight(
                                            .semibold)
                                }.buttonStyle(SpringPress())
                            }.font(.sf(12.5)).foregroundStyle(Color.textSoft).lineLimit(1).minimumScaleFactor(0.76)
                                .frame(maxWidth: 550).padding(.horizontal, inset + 5).padding(.top, 17)
                        }
                    }
                }
            }
            .padding(.top, low ? 26 : 42).padding(.bottom, low ? 22 : 30)
            .frame(width: geo.size.width, height: geo.size.height)
        }
    }
}
extension Telemetry {
    var dataLabel: String {
        if isDemo { return L("Beispieldaten") }
        if source == .reportOnly { return L("Bericht · ") + timeLabel(reportTime) }
        if recentSleep { return L("Ruhemodus · ") + timeLabel(lastContact) }
        if afterSubmission { return L("Status offen") }
        if let t = storedAt { return L("Lokale Kopie · ") + timeLabel(t, includeDate: true) }
        if !connected && lastContact == nil { return L("Keine Verbindung") }
        var date = self[.battery]?.updated ?? lastContact
        if let d = date, d == .distantPast { date = nil }
        return (connected && snapshotOnly ? L("Gespeichert") : isFresh ? L("Batteriestand") : L("Letzter Stand"))
            + " · "
            + timeLabel(date)
    }
}

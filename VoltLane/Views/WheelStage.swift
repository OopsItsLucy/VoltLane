import SwiftUI

/// The gallery and the WebGL renderer share the same radial sections.
struct WheelGlyph: View, Equatable {
    let design: WheelDesign
    let tint: String
    var body: some View {
        let form = design.form
        Canvas { ctx, size in
            let radius = min(size.width, size.height) * 0.493
            guard radius > 0 else { return }
            ctx.translateBy(x: size.width / 2, y: size.height / 2)
            ctx.scaleBy(x: radius, y: radius)
            let tone = Color(hex: tint)
            func ring(_ r: CGFloat, _ colors: [Color]) {
                let box = CGRect(x: -r, y: -r, width: r * 2, height: r * 2)
                ctx.fill(
                    Path(ellipseIn: box),
                    with: .linearGradient(
                        Gradient(colors: colors), startPoint: CGPoint(x: -0.36, y: -r), endPoint: CGPoint(x: 0.29, y: r)
                    ))
            }
            ring(1, [Color(hex: "4F535D"), .black, Color(hex: "171A20")])
            ring(0.96, [Color(hex: "16191F"), Color(hex: "07090E")])
            let lip = CGFloat(design.diameter) * 0.032 + 0.218
            ctx.scaleBy(x: lip, y: lip)
            ring(1, [.white.opacity(0.88), tone, .gray.opacity(0.42), tone])
            ring(0.954, [.black, Color(hex: "191C25")])
            ring(0.71, [.white.opacity(0.10), .white.opacity(0.29), .white.opacity(0.08)])
            ring(0.66, [.black.opacity(0.5), Color(hex: "1B1F25"), .black.opacity(0.75)])
            let order = form.bands.sorted { $0.z < $1.z }
            for band in order {
                let fill = band.finish == 1 ? Color(hex: "353B46") : tone
                for index in 0..<band.n {
                    let offset = Double(index) * 2 * Double.pi / Double(band.n)
                    var points = [CGPoint]()
                    for sign in [-1, 1] {
                        for i in band.rows.indices {
                            let s = band.rows[sign < 0 ? i : band.rows.count - 1 - i]
                            let a = offset + Double(s[1] + sign * s[2]) / 1000
                            let r = Double(s[0]) / 1000
                            points.append(CGPoint(x: r * sin(a), y: -r * cos(a)))
                        }
                    }
                    var path = Path()
                    path.addLines(points)
                    path.closeSubpath()
                    ctx.fill(path, with: .color(fill))
                    let y = points.count / 2 - 1
                    ctx.fill(
                        path,
                        with: .linearGradient(
                            Gradient(colors: [.white.opacity(0.44), .white.opacity(0.06), .black.opacity(0.27)]),
                            startPoint: points[y], endPoint: points[y + 1]))
                }
            }
            ring(form.covered ? 0.21 : 0.265, [tone, .black])
            if !form.covered {
                for j in 0..<5 {
                    let a = Double(j) * 2 * Double.pi / 5
                    ctx.fill(
                        Path(
                            ellipseIn: CGRect(
                                x: sin(a) * 0.186 - 0.037, y: cos(a) * 0.186 - 0.037, width: 0.074, height: 0.074)),
                        with: .color(.black))
                }
            }
            ring(0.137, [.white.opacity(0.74), tone])
            ring(0.11, [Color(hex: "3A414D"), .black])
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityHidden(true)
    }
}

/// A temporary renderer isolates drafts from the live car. It receives
/// local styling only, no registration, names, live telemetry or actions.
struct WheelStage: View {
    @EnvironmentObject private var g: Garage
    @Environment(\.accessibilityReduceMotion) private var reduce
    @StateObject private var engine = StudioEngine()
    let look: Look
    @Binding var closeUp: Bool
    @ViewState private var shot = 1

    private var data: Fields {
        [
            "paint": "#" + look.paint, "seats": "#" + look.seats, "rims": "#" + look.wheels, "calipers": look.brakeFinish,
            "wheel": look.wheelModel.sceneValue, "studio": look.light.rawValue, "satin": look.satin,
            "series": g.shownBody.series.rawValue, "edition": g.shownBody.edition.rawValue,
            "trim": g.shownTrim, "tinted": look.tinted, "spoiler": g.shownLip, "runningLights": look.runningLights,
            "markers": false, "paused": !g.sceneActive, "reduce": reduce || look.reduce,
            "angle": closeUp ? "rim" : "studio", "shot": shot, "plate": Look.standardPlate, "inDrawer": true,
        ]
    }
    var body: some View {
        ZStack {
            RadialGradient(
                colors: [Color(hex: "273346"), Color(hex: "101823"), Color.ink], center: .center, startRadius: 3,
                endRadius: 322)
            if engine.phase != .live {
                WheelGlyph(design: look.wheelModel, tint: look.wheels).equatable().padding(.vertical, 24)
                if engine.phase.canRetry {
                    Button {
                        engine.reload()
                    } label: {
                        Image(systemName: "arrow.clockwise").padding().laneGlass(.tool, in: Circle())
                    }
                    .buttonStyle(.plain).accessibilityLabel(L("Erneut versuchen"))
                }
            }
            RendererView(engine: engine, params: data)
                .opacity(engine.phase == .live ? 1 : 0)
                .allowsHitTesting(engine.phase == .live)
                .accessibilityLabel(look.wheelModel.title)
                .accessibilityIdentifier("wheel.stage")
        }
        .overlay(alignment: .bottomTrailing) {
            Button {
                closeUp.toggle()
            } label: {
                Label(closeUp ? L("Auto ansehen") : L("Felgendetail"), systemImage: closeUp ? "car.side" : "viewfinder")
                    .font(.sf(12, .semibold)).padding(.horizontal, 13).frame(minHeight: 38)
                    .laneGlass(.tool, in: Capsule())
            }.buttonStyle(SpringPress()).padding(10).accessibilityIdentifier("wheel.zoom")
        }
        .clipped()
        .onAppear {
            engine.start { [focus = $closeUp, id = $shot] name in
                if name == "manual" { focus.wrappedValue = false }
                if name.hasPrefix("idle-view:") || name == "reset-view" { id.wrappedValue &+= 1 }
            }
        }
        .onChange(of: closeUp) { _, _ in shot &+= 1 }
    }
}

struct WorkshopLayout<Content: View>: View {
    @EnvironmentObject private var g: Garage
    @Environment(\.dismiss) private var dismiss
    var title: String
    let look: Look
    @Binding var closeUp: Bool
    let canSave: Bool
    let action: () -> Void
    @ViewBuilder let content: () -> Content

    var body: some View {
        GeometryReader { area in
            let wide = area.size.width > area.size.height * 1.25
            VStack(spacing: 0) {
                HStack(spacing: 12) {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark").font(.sf(15, .semibold)).frame(width: 42, height: 42).laneGlass(
                            .tool, in: Circle())
                    }.buttonStyle(.plain).accessibilityLabel(L("Abbrechen")).accessibilityIdentifier("wheel.cancel")
                    Text(title).font(.sf(20, .semibold)).minimumScaleFactor(0.75).lineLimit(1)
                    Spacer(minLength: 0)
                    Button {
                        action()
                        dismiss()
                    } label: {
                        Image(systemName: "checkmark").font(.sf(17, .bold)).foregroundStyle(Color.ink).frame(
                            width: 44, height: 44
                        )
                        .background(g.color, in: Circle()).opacity(canSave ? 1 : 0.35)
                    }.buttonStyle(.plain).accessibilityLabel(L("Übernehmen")).accessibilityIdentifier("wheel.apply")
                        .disabled(!canSave)
                }
                .padding(.horizontal, 18).padding(.vertical, 11)
                let layout = wide ? AnyLayout(HStackLayout(spacing: 0)) : AnyLayout(VStackLayout(spacing: 0))
                layout {
                    WheelStage(look: look, closeUp: $closeUp)
                        .frame(
                            width: wide ? area.size.width * 0.49 : nil,
                            height: wide ? nil : min(310, max(157, area.size.height * 0.305)))
                    ScrollView {
                        VStack(alignment: .leading, spacing: 17) { content() }
                            .padding(.horizontal, 20).padding(.top, 16).padding(.bottom, 38)
                            .frame(maxWidth: 720, alignment: .leading)
                    }.frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
        .background(Color.ink.ignoresSafeArea())
        .foregroundStyle(.white).tint(g.color)
        .preferredColorScheme(.dark)
        #if os(macOS)
            .frame(minWidth: 555, idealWidth: 650, maxWidth: 1024, minHeight: 550, idealHeight: 760, maxHeight: 1000)
        #else
            .presentationDetents([.large])
            .presentationDragIndicator(.hidden)
        #endif
    }
}

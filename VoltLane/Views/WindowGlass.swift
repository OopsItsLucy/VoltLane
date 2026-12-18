import SwiftUI

/// The setting applies to VoltLane's own controls. System sheets and the
/// car's tinted windows have their own, independent appearance.
struct WindowFinish {
    let percent: Int
    let tint: Color
    let reducedTransparency: Bool
    let highContrast: Bool
    let reducedMotion: Bool

    var strength: Double {
        reducedTransparency ? 0 : Double(Look.clampGlass(percent)) / 100
    }

    var hasGlass: Bool { strength > 0 }
    var reactsToTouch: Bool { hasGlass && !reducedMotion }
    var light: Double { strength * (highContrast ? 0.45 : 1) }

    static let standard = WindowFinish(
        percent: Look.defaultGlass, tint: .mintLight, reducedTransparency: false,
        highContrast: false, reducedMotion: false)
}
private struct FinishKey: EnvironmentKey {
    static let defaultValue = WindowFinish.standard
}
private struct GlassPreviewKey: EnvironmentKey {
    static let defaultValue: Binding<Int?> = .constant(nil)
}
extension EnvironmentValues {
    var windowFinish: WindowFinish {
        get { self[FinishKey.self] }
        set { self[FinishKey.self] = newValue }
    }
    fileprivate var glassPreview: Binding<Int?> {
        get { self[GlassPreviewKey.self] }
        set { self[GlassPreviewKey.self] = newValue }
    }
}

struct GlassTheme: ViewModifier {
    @EnvironmentObject private var g: Garage
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @Environment(\.accessibilityReduceMotion) private var still
    @Environment(\.colorSchemeContrast) private var contrast
    // Preview changes belong to this window. Only a committed change gets
    // to Garage, persistence, the renderer and the paired device.
    @State private var draft: Int?
    func body(content: Content) -> some View {
        let finish = WindowFinish(
            percent: draft ?? g.look.glass, tint: g.highlight, reducedTransparency: opaque,
            highContrast: contrast == .increased, reducedMotion: still || g.look.reduce)
        content
            .environment(\.windowFinish, finish)
            .environment(\.glassPreview, $draft)
    }
}

enum SurfaceRole {
    case navigation, action, tool, sheet, preview
    var attenuation: Double {
        switch self {
        case .navigation: return 0.545
        case .action: return 0.75
        case .tool: return 0.423
        case .sheet: return 0.64
        case .preview: return 0.55
        }
    }
    var base: Color {
        switch self {
        case .navigation: return Color(hex: "0B1017")
        case .action: return Color(hex: "10171E")
        case .tool: return Color(hex: "141B22")
        case .sheet: return Color(hex: "12171D")
        case .preview: return Color(hex: "0B1221")
        }
    }
}

/// Keep content at full opacity. Vary the backing behind the labels and
/// the reflected light along the contour, leaving refraction to SwiftUI.
private struct WindowSurface<S: InsettableShape>: View {
    @Environment(\.windowFinish) private var finish
    let shape: S
    let role: SurfaceRole
    let interactive: Bool

    @ViewBuilder private var material: some View {
        if finish.hasGlass {
            if #available(iOS 26, macOS 26, *) {
                let glass: Glass = role == .sheet ? .regular : .clear
                Color.clear
                    .glassEffect(
                        glass.tint(finish.tint.opacity(0.048 * finish.light))
                            .interactive(interactive && finish.reactsToTouch),
                        in: shape)
                    .opacity(min(1, finish.strength * 2))
            } else {
                shape.fill(.ultraThinMaterial)
            }
        }
    }

    var body: some View {
        let f = finish.light
        let strength = finish.strength
        let edge = finish.highContrast ? 0.35 : 0.068
        ZStack {
            material
            shape.fill(role.base.opacity(1 - f * role.attenuation))
            if finish.hasGlass {
                shape.fill(LinearGradient(
                    stops: [
                        .init(color: .white.opacity(0.15 * f), location: 0),
                        .init(color: finish.tint.opacity(0.05 * f), location: 0.42),
                        .init(color: .clear, location: 0.66),
                        .init(color: Color(hex: "A6BFFF").opacity(0.085 * f), location: 1)
                    ], startPoint: .topLeading, endPoint: .bottomTrailing))
            }
            shape.strokeBorder(
                LinearGradient(
                    stops: [
                        .init(color: .white.opacity(edge + 0.36 * strength), location: 0),
                        .init(color: .white.opacity(edge + 0.02 * strength), location: 0.38),
                        .init(color: .white.opacity(edge), location: 0.72),
                        .init(color: .white.opacity(edge + 0.17 * strength), location: 1)
                    ], startPoint: .topLeading, endPoint: .bottomTrailing),
                lineWidth: finish.highContrast ? 1.35 : 0.8)
        }
        .accessibilityHidden(true)
    }
}

extension View {
    func laneGlass<S: InsettableShape>(
        _ role: SurfaceRole, in shape: S, interactive: Bool = false
    ) -> some View {
        background {
            WindowSurface(shape: shape, role: role, interactive: interactive)
                .allowsHitTesting(false)
        }
    }
}

/// One shared material for the bar. Its moving selection sits inside
/// that material, so it never has to sample another glass effect.
struct SelectionLight<S: InsettableShape>: View {
    @Environment(\.windowFinish) private var finish
    let shape: S
    var body: some View {
        let f = finish.light
        shape.fill(finish.tint.opacity(finish.highContrast ? 0.15 : 0.121 + 0.058 * f))
            .overlay {
                shape.fill(LinearGradient(
                    colors: [.white.opacity(f * 0.07), .clear, finish.tint.opacity(f * 0.045)],
                    startPoint: .top, endPoint: .bottom))
                shape.strokeBorder(
                    LinearGradient(colors: [.white.opacity(0.34), finish.tint.opacity(0.10)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing),
                    lineWidth: finish.highContrast ? 1.6 : f * 0.9)
            }
            .allowsHitTesting(false)
    }
}

/// Edge lighting on an opaque reading surface. No second blur behind
/// the scrolling rows and no vehicle or status labels bleeding through.
struct PanelLight: View {
    @Environment(\.windowFinish) private var finish
    var body: some View {
        LinearGradient(
            colors: [finish.tint.opacity(0.085 * finish.light),
                     Color(hex: "8BAFFF").opacity(0.045 * finish.light), .clear],
            startPoint: .topLeading, endPoint: UnitPoint(x: 0.22, y: 1))
            .frame(maxWidth: .infinity, maxHeight: 295)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

private struct GlassSample: View {
    @Environment(\.windowFinish) private var finish
    var body: some View {
        ZStack {
            // A stationary ribbon makes small changes in translucency easy to judge.
            // It is decorative; there are no mock car controls to mistake for buttons.
            LinearGradient(colors: [Color(hex: "131B3B"), Color(hex: "233C6A"), Color(hex: "0A1830")],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            Canvas { context, size in
                let w = size.width, h = size.height
                var ribbon = Path()
                ribbon.move(to: CGPoint(x: -0.07 * w, y: 1.04 * h))
                ribbon.addCurve(
                    to: CGPoint(x: w * 0.99, y: -0.24 * h),
                    control1: CGPoint(x: w * 0.30, y: -1.05 * h),
                    control2: CGPoint(x: w * 0.68, y: 1.55 * h))
                context.stroke(ribbon, with: .linearGradient(
                    Gradient(colors: [finish.tint, Color(hex: "3D98F4"), Color(hex: "9D8AFF")]),
                    startPoint: .zero, endPoint: CGPoint(x: w, y: 0)), lineWidth: h * 0.83)
                var arc = Path()
                arc.move(to: CGPoint(x: w * 0.02, y: 1.38 * h))
                arc.addCurve(
                    to: CGPoint(x: w * 1.06, y: 0.53 * h),
                    control1: CGPoint(x: w * 0.45, y: 0.91 * h),
                    control2: CGPoint(x: w * 0.60, y: -0.81 * h))
                context.stroke(arc, with: .linearGradient(
                    Gradient(colors: [Color(hex: "212881"), Color(hex: "80BBFF"), finish.tint]),
                    startPoint: CGPoint(x: w * 0.24, y: h), endPoint: CGPoint(x: w * 0.93, y: 0)),
                    lineWidth: h * 0.37)
            }
            HStack(spacing: 9) {
                Image(systemName: "drop.fill").font(.sf(17, .medium))
                Text(verbatim: "Liquid Glass").font(.sf(17, .semibold)).tracking(-0.4)
                    .lineLimit(1).minimumScaleFactor(0.75)
                Spacer(minLength: 4)
                Text(Double(finish.percent) / 100, format: .percent.precision(.fractionLength(0)))
                    .font(.numerals(18, .semibold))
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 18)
            .frame(height: 52)
            .laneGlass(.preview, in: Capsule())
            .shadow(color: .black.opacity(0.20), radius: 11, y: 4)
            .padding(.horizontal, 19)
        }
        .frame(height: 104)
        .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

struct GlassTuningPanel: View {
    @EnvironmentObject private var g: Garage
    @Environment(\.glassPreview) private var preview
    @Environment(\.windowFinish) private var finish
    @Environment(\.scenePhase) private var scene
    @State private var tracking = false

    private var position: Binding<Double> {
        Binding(
            get: { Double(preview.wrappedValue ?? g.look.glass) },
            set: { value in
                let next = Look.clampGlass(Int(value.rounded()))
                if tracking { preview.wrappedValue = next }
                else { commit(next) }
            })
    }

    private func commit(_ value: Int? = nil) {
        let next = value ?? preview.wrappedValue
        if let next, next != g.look.glass { g.look.glass = next }
        preview.wrappedValue = nil
        tracking = false
    }

    private func preset(_ title: String, _ percent: Int, id: String) -> some View {
        let selected = finish.percent == percent
        return Button {
            commit(percent)
        } label: {
            Text(title)
                .font(.sf(14, selected ? .semibold : .medium))
                .lineLimit(1).minimumScaleFactor(0.8)
                .foregroundStyle(selected ? g.color : Color.textSoft)
                .frame(maxWidth: .infinity, minHeight: 40)
                .background {
                    if selected { SelectionLight(shape: Capsule()) }
                }
                .contentShape(Capsule())
        }
        .accessibilityValue(Text(Double(percent) / 100, format: .percent))
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("glass." + id)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            GlassSample()
            Slider(value: position, in: 0...100) { editing in
                if editing { tracking = true }
                else { commit() }
            }
            .tint(g.color)
            .frame(minHeight: 38)
            .padding(.horizontal, 4)
            .accessibilityLabel(L("Glasstärke"))
            .accessibilityValue(Text(Double(finish.percent) / 100, format: .percent))
            .accessibilityIdentifier("glass.intensity")
            HStack(spacing: 2) {
                preset(L("Aus"), 0, id: "off")
                preset(L("Standard"), Look.defaultGlass, id: "default")
                preset(L("Intensiv"), 100, id: "full")
            }
            .padding(3)
            .background(Color.white.opacity(0.055), in: Capsule())
            if finish.reducedTransparency {
                Hint(L("„Transparenz reduzieren“ ist aktiv. Deine Glasstärke bleibt gespeichert, die Flächen bleiben deckend."))
            } else {
                Hint(L("Für Leisten, Menüs und Tasten."))
            }
        }
        .onDisappear { commit() }
        .onChange(of: scene) { _, phase in if phase != .active { commit() } }
    }
}

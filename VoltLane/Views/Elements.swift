import SwiftUI

extension Font {
    static func sf(_ size: CGFloat, _ weight: Weight = .regular) -> Font { .system(size: size, weight: weight) }
    static func numerals(_ size: CGFloat, _ weight: Weight = .medium) -> Font {
        .system(size: size, weight: weight).monospacedDigit()
    }
}
struct SpringPress: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) var motion
    @Environment(\.isEnabled) var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(enabled ? (configuration.isPressed ? 0.72 : 1) : 0.44)
            .animation(motion ? nil : .easeOut(duration: 0.11), value: configuration.isPressed)
            .contentShape(Rectangle())
    }
}
extension View {
    func connector() -> some View {
        self.padding(.horizontal, 15).frame(minHeight: 48)
            .background(.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(
                    .white.opacity(0.10), lineWidth: 0.7))
    }
    func entryStyle() -> some View {
        #if os(iOS)
        self.textFieldStyle(.plain).autocorrectionDisabled().textInputAutocapitalization(.never).font(.sf(16))
            .connector()
        #else
        self.textFieldStyle(.plain).autocorrectionDisabled().font(.sf(15)).connector()
        #endif
    }
    func centeredWidth(_ size: CGFloat) -> some View {
        self.frame(maxWidth: size).frame(maxWidth: .infinity)
    }
}
struct CircleTool: View {
    let icon: String
    let label: String
    var selected = false
    var size: CGFloat = 42
    var action: () -> Void
    @EnvironmentObject var g: Garage
    init(_ icon: String, _ label: String, selected: Bool = false, size: CGFloat = 42, action: @escaping () -> Void) {
        self.icon = icon
        self.label = label
        self.selected = selected
        self.size = size
        self.action = action
    }
    var body: some View {
        Button(action: action) {
            Image(systemName: icon).font(.sf(size * 0.40, .medium))
                .foregroundStyle(selected ? g.color : Color.white.opacity(0.88))
                .frame(width: size, height: size)
                .background { if selected { SelectionLight(shape: Circle()) } }
                .laneGlass(.tool, in: Circle(), interactive: true)
                .contentShape(Circle())
        }
        .buttonStyle(SpringPress()).help(label).accessibilityLabel(label)
    }
}
struct Primary: View {
    var label: String
    var symbol: String
    var quiet: Bool
    var working: Bool
    var action: () -> Void
    @EnvironmentObject var g: Garage
    init(
        _ text: String, _ icon: String = "", quiet: Bool = false, working: Bool = false, action: @escaping () -> Void
    ) {
        label = text
        symbol = icon
        self.quiet = quiet
        self.working = working
        self.action = action
    }
    var body: some View {
        Button(action: action) {
            HStack(spacing: 9) {
                if working {
                    ProgressView().controlSize(.small).tint(quiet ? .white : .ink)
                } else if !symbol.isEmpty {
                    Image(systemName: symbol).font(.sf(16, .semibold))
                }
                Text(label).font(.sf(15, .semibold)).multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(
                    0.84)
            }
            .padding(.horizontal, 15).frame(maxWidth: .infinity, minHeight: 50)
            .foregroundStyle(quiet ? Color.white : Color.ink)
            .background(
                quiet ? Color.white.opacity(0.075) : g.color,
                in: Capsule()
            )
            .overlay(Capsule().strokeBorder(.white.opacity(0.08),lineWidth:0.6))
        }.buttonStyle(SpringPress()).disabled(working)
    }
}
struct Eyebrow: View {
    var text: String
    var tint: Color
    init(_ value: String, _ color: Color = .textSoft) {
        text = value
        tint = color
    }
    var body: some View {
        Text(text).font(.sf(13, .semibold)).tracking(0.1)
            .foregroundStyle(tint).fixedSize(horizontal: false, vertical: true)
    }
}
struct Subhead: View {
    let title: String
    var value: String = ""
    init(_ title: String, _ value: String = "") {
        self.title = title
        self.value = value
    }
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 9) {
            Text(title).font(.sf(18, .semibold)).tracking(-0.35)
            Spacer(minLength: 0)
            if !value.isEmpty {
                Text(value).font(.sf(12, .medium)).foregroundStyle(.secondary).multilineTextAlignment(.trailing)
            }
        }.padding(.top, 6)
    }
}
struct Hint: View {
    let text: String
    var icon: String
    var tint: Color
    init(_ text: String, _ icon: String = "", _ tint: Color = .textSoft) {
        self.text = text
        self.icon = icon
        self.tint = tint
    }
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 7) {
            if !icon.isEmpty { Image(systemName: icon) }
            Text(text).fixedSize(horizontal: false, vertical: true).lineSpacing(3)
        }.font(.sf(13)).foregroundStyle(tint)
    }
}
struct Hairline: View {
    var inset: CGFloat = 0
    @Environment(\.displayScale) private var scale
    var body: some View {
        Rectangle().fill(.white.opacity(0.092)).frame(height:1 / max(1,scale)).padding(.leading,inset).accessibilityHidden(true)
    }
}
struct LineItem: View {
    var icon: String
    var name: String
    var value: String
    var detail: String
    var tint: Color
    var accent: Bool
    var action: (() -> Void)?
    var arrow: Bool
    @EnvironmentObject var g: Garage
    init(
        _ icon: String, _ name: String, _ value: String = "", detail: String = "", tint: Color = .textSoft,
        accent: Bool = false, arrow: Bool = true, action: (() -> Void)? = nil
    ) {
        self.icon = icon
        self.name = name
        self.value = value
        self.detail = detail
        self.tint = tint
        self.accent = accent
        self.arrow = arrow
        self.action = action
    }
    var contents: some View {
        HStack(spacing: 12) {
            if !icon.isEmpty {
                Image(systemName: icon).font(.sf(18, .medium)).symbolRenderingMode(.hierarchical)
                    .foregroundStyle(accent ? g.highlight : Color.white.opacity(0.74)).frame(width: 26)
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(name).font(.sf(16, .medium)).tracking(-0.15).lineLimit(2).minimumScaleFactor(0.85)
                if !detail.isEmpty {
                    Text(detail).font(.sf(12)).foregroundStyle(Color.textSoft).lineLimit(3).fixedSize(
                        horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 0)
            if !value.isEmpty {
                Text(value).font(.sf(14, .medium)).foregroundStyle(accent ? g.highlight : tint).lineLimit(2)
                    .multilineTextAlignment(.trailing).minimumScaleFactor(0.82).monospacedDigit()
            }
            if action != nil && arrow {
                Image(systemName: "chevron.right").font(.sf(11, .semibold)).foregroundStyle(Color.hint)
            }
        }.padding(.vertical, 7).frame(maxWidth: .infinity, minHeight: detail.isEmpty ? 49 : 62, alignment: .leading)
            .contentShape(Rectangle())
    }
    @ViewBuilder var body: some View {
        if let action {
            Button(action: action) { contents }.buttonStyle(SpringPress())
        } else {
            contents.accessibilityElement(children: .combine)
        }
    }
}
struct SwitchLine: View {
    let label: String
    let help: String
    var value: Binding<Bool>
    @EnvironmentObject var g: Garage
    init(_ label: String, _ value: Binding<Bool>, _ help: String = "") {
        self.label = label
        self.help = help
        self.value = value
    }
    var body: some View {
        Toggle(isOn: value) {
            VStack(alignment: .leading, spacing: 4) {
                Text(label).font(.sf(15, .medium)).fixedSize(horizontal: false, vertical: true)
                if !help.isEmpty { Hint(help) }
            }.frame(maxWidth: .infinity, alignment: .leading)
        }.toggleStyle(SnowSwitch(light: g.color)).tint(g.color).padding(.vertical, 5).frame(minHeight: 45)
    }
}
struct Figures: View {
    let pairs: [(String, String)]
    var large: Bool
    init(_ pairs: [(String, String)], large: Bool = false) {
        self.pairs = pairs
        self.large = large
    }
    var body: some View {
        HStack(alignment: .top, spacing: 7) {
            ForEach(pairs.indices, id: \.self) { i in
                VStack(alignment: .leading, spacing: 6) {
                    Text(pairs[i].1).font(.numerals(large ? 25 : 20, .medium)).tracking(-0.6)
                        .lineLimit(1).minimumScaleFactor(0.62).contentTransition(.numericText())
                    Text(pairs[i].0).font(.sf(12, .regular)).foregroundStyle(Color.textSoft).lineLimit(2)
                }.frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine)
            }
        }
    }
}
struct StatusChip: View {
    var name: String
    var color: Color
    var icon: String?
    var body: some View {
        HStack(spacing: 6) {
            if let icon {
                Image(systemName: icon).font(.sf(12, .medium))
            } else {
                Circle().fill(color).frame(width: 6, height: 6)
            }
            Text(name).font(.sf(12, .semibold)).lineLimit(1).minimumScaleFactor(0.8)
        }.foregroundStyle(color).padding(.horizontal, 8).frame(height:30)
            .background(color.opacity(0.062),in:Capsule())
    }
}
struct Track: View {
    let current: Double
    var limit: Double? = nil
    var size: CGFloat = 7
    @EnvironmentObject var g: Garage
    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let stop = max(0, min(1, current))
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.105))
                Capsule().fill(
                    LinearGradient(
                        colors: [g.color.opacity(0.55), g.color], startPoint: .leading, endPoint: .trailing)
                )
                .frame(width: w * stop)
                if let limit {
                    Capsule().fill(.white).frame(width: 2, height: size + 5).offset(
                        x: max(0, min(w - 2, w * limit - 1)))
                }
            }.frame(height: size)
        }.frame(height: size).accessibilityHidden(true)
    }
}
struct TinyBattery: View {
    var level: Double?
    var active: Bool
    @EnvironmentObject var g: Garage
    var body: some View {
        HStack(spacing: 1) {
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 4, style: .continuous).strokeBorder(
                    Color.white.opacity(0.52), lineWidth: 1.3
                ).frame(width: 28, height: 14)
                RoundedRectangle(cornerRadius: 2, style: .continuous).fill(
                    (level ?? 50) < 15 ? Color.orange : active ? g.highlight : g.color
                )
                .frame(width: 24 * max(0, min(1, (level ?? 0) / 100)), height: 10).padding(.leading, 2)
            }
            Capsule().fill(.white.opacity(0.55)).frame(width: 2, height: 5)
            if active {
                Image(systemName: "bolt.fill").font(.sf(12, .semibold)).foregroundStyle(g.highlight).padding(.leading, 2)
            }
        }.accessibilityHidden(true)
    }
}
struct StripeButton: View {
    var text: String
    var action: () -> Void
    @EnvironmentObject var g: Garage
    init(_ label: String, action: @escaping () -> Void) {
        text = label
        self.action = action
    }
    var body: some View {
        Button(action: action) {
            Text(text).font(.sf(14, .semibold)).foregroundStyle(g.color).frame(minHeight: 38).contentShape(
                Rectangle())
        }.buttonStyle(SpringPress())
    }
}

// Keep using the property wrapper on machines that have only the macOS
// command-line Swift toolchain (it does not ship the SwiftUI macro plug-in).
typealias ViewState<Value> = SwiftUI.State<Value>
struct Choices: View {
    let labels: [String]
    let selected: Int
    var action: (Int) -> Void
    @EnvironmentObject var g: Garage
    @Namespace private var focus
    @Environment(\.accessibilityReduceMotion) private var motion
    var body: some View {
        HStack(spacing: 2) {
            ForEach(labels.indices, id: \.self) { i in
                Button {
                    action(i)
                } label: {
                    Text(labels[i]).font(.sf(13, selected == i ? .semibold:.medium)).lineLimit(1).minimumScaleFactor(0.72)
                        .foregroundStyle(selected == i ? g.color : Color.textSoft)
                        .frame(maxWidth: .infinity, minHeight: 38)
                        .background { if selected == i {
                            SelectionLight(shape: Capsule()).matchedGeometryEffect(id:"focus",in:focus)
                        } }
                        .contentShape(Rectangle())
                }.buttonStyle(SpringPress()).accessibilityAddTraits(selected == i ? .isSelected : [])
            }
        }.padding(3).laneGlass(.action, in: Capsule())
            .animation(motion || g.look.reduce ? nil : .snappy(duration:0.23),value:selected)
    }
}
struct SnowSwitch: ToggleStyle {
    let light: Color
    @Environment(\.accessibilityReduceMotion) var motion
    func makeBody(configuration: Configuration) -> some View {
        Button {
            configuration.isOn.toggle()
        } label: {
            HStack(spacing: 12) {
                configuration.label
                Spacer(minLength: 0)
                Capsule()
                    .fill(configuration.isOn ? light : Color.white.opacity(0.17))
                    .frame(width: 47, height: 28)
                    .overlay(alignment: configuration.isOn ? .trailing : .leading) {
                        Circle().fill(configuration.isOn ? Color.ink : Color.white)
                            .frame(width: 22, height: 22).padding(3)
                            .shadow(color: .black.opacity(0.22), radius: 2, y: 1)
                    }
                    .animation(motion ? nil : .snappy(duration: 0.22), value: configuration.isOn)
                    .accessibilityHidden(true)
            }.frame(maxWidth: .infinity, minHeight: 42).contentShape(Rectangle())
        }.buttonStyle(.plain)
            .accessibilityAddTraits(.isToggle).accessibilityValue(configuration.isOn ? L("Ein") : L("Aus"))
    }
}
struct SnowSlider: View {
    @Binding var value: Double
    let range: ClosedRange<Double>
    let step: Double
    @EnvironmentObject var g: Garage
    @Environment(\.isEnabled) var enabled
    @GestureState private var active = false
    private let editing: (Bool) -> Void
    init(value: Binding<Double>, in range: ClosedRange<Double>, step: Double, editing: @escaping (Bool) -> Void = { _ in }) {
        self.editing = editing
        self._value = value
        self.range = range
        self.step = step
    }
    var fraction: Double { max(0, min(1, (value - range.lowerBound) / (range.upperBound - range.lowerBound))) }
    func assign(_ target: Double) {
        guard enabled, step > 0, range.upperBound > range.lowerBound else { return }
        let n = range.lowerBound + step * ((target - range.lowerBound) / step).rounded()
        let next = max(range.lowerBound, min(n, range.upperBound))
        if abs(next - value) > 0.00001 { value = next }
    }
    var body: some View {
        GeometryReader { geo in
            let length = max(1, geo.size.width - 22)
            ZStack(alignment: .leading) {
                Track(current: fraction, size: 6).padding(.horizontal, 9)
                Circle().fill(.white).frame(width: 22, height: 22)
                    .overlay(Circle().strokeBorder(.black.opacity(0.13), lineWidth: 1))
                    .shadow(color: .black.opacity(0.3), radius: 6, y: 1)
                    .scaleEffect(active ? 1.15 : 1).offset(x: length * fraction)
            }.frame(width: geo.size.width, height: geo.size.height)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .updating($active) { _, s, _ in s = true }
                        .onChanged { event in
                            let x = max(0, min(length, event.location.x - 11))
                            assign(range.lowerBound + (range.upperBound - range.lowerBound) * x / length)
                        })
        }.frame(height: 42).opacity(enabled ? 1 : 0.52)
        .onChange(of: active) { _, dragging in editing(dragging) }
        .onDisappear { if active { editing(false) } }
            .accessibilityElement(children: .ignore).accessibilityValue(digits(value, 2))
            .accessibilityAdjustableAction { d in assign(value + (d == .increment ? step : -step)) }
    }
}

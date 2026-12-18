import SwiftUI

struct WheelCropEditor: View {
    @EnvironmentObject private var g: Garage
    let sample: WheelImage
    @Binding var analysis: WheelCrop
    let initial: WheelCrop
    @Binding var opened: Bool
    @ViewState private var anchor: WheelFit?
    @ViewState private var advanced = false
    var body: some View {
        VStack(spacing: 13) {
            Button {
                opened.toggle()
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "crop.rotate").foregroundStyle(g.color)
                    Text(L("Ausschnitt anpassen")).font(.sf(15, .semibold))
                    Spacer()
                    Image(systemName: opened ? "chevron.up" : "chevron.down").font(.sf(13))
                }.contentShape(Rectangle()).frame(minHeight: 40)
            }.buttonStyle(.plain).accessibilityIdentifier("wheel.crop")
            if opened {
                Text(L("Ziehe die Markierung auf den Metallrand. Der kleine Punkt gehört in die Nabe."))
                    .font(.sf(13)).foregroundStyle(Color.textSoft).frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
                guide
                HStack {
                    Spacer()
                    StripeButton(L("Zurücksetzen")) { analysis = initial }
                }
                line(L("Radius"), $analysis.fit.radius, 0.06...0.56, 100)
                line(L("Breite"), $analysis.fit.ratio, 0.30...1.09, 100)
                line(L("Neigung"), $analysis.fit.tilt, -0.87...0.87, 180 / Double.pi, "°")
                DisclosureGroup(L("Nabe & Position"), isExpanded: $advanced) {
                    VStack(spacing: 13) {
                        line(L("Position") + " X", $analysis.fit.x, 0...1, 100)
                        line(L("Position") + " Y", $analysis.fit.y, 0...1, 100)
                        line(L("Nabe") + " X", $analysis.fit.hubX, -0.28...0.28, 100)
                        line(L("Nabe") + " Y", $analysis.fit.hubY, -0.28...0.28, 100)
                    }.padding(.top, 13)
                }.font(.sf(15, .medium))
            }
            Stepper(value: $analysis.count, in: 3...24) {
                Text(L("Wiederholungen") + "  ·  " + String(analysis.count)).font(.sf(15, .medium)).monospacedDigit()
            }.accessibilityIdentifier("wheel.count")
        }
    }

    private func line(
        _ label: String, _ binding: Binding<Double>, _ range: ClosedRange<Double>, _ factor: Double,
        _ suffix: String = "%"
    ) -> some View {
        VStack(spacing: 4) {
            HStack {
                Text(label)
                Spacer()
                Text(String(Int((binding.wrappedValue * factor).rounded())) + suffix).monospacedDigit().foregroundStyle(
                    Color.textSoft)
            }.font(.sf(13, .medium))
            Slider(value: binding, in: range).accessibilityLabel(label)
        }
    }
    private var guide: some View {
        GeometryReader { geo in
            let fit = analysis.fit
            let w = geo.size.width
            let h = geo.size.height
            let unit = min(w, h)
            let dot = fit.point(angle: 0, scale: 0, width: w, height: h)
            let ellipse = Path(
                ellipseIn: CGRect(
                    x: -unit * fit.radius * fit.ratio, y: -unit * fit.radius,
                    width: unit * 2 * fit.radius * fit.ratio, height: unit * 2 * fit.radius)
            )
            .applying(CGAffineTransform(translationX: w * fit.x, y: h * fit.y).rotated(by: fit.tilt))
            ZStack {
                Image(decorative: sample.picture, scale: 1).resizable().frame(width: w, height: h)
                Path { p in
                    p.addRect(CGRect(origin: .zero, size: geo.size))
                    p.addPath(ellipse)
                }
                .fill(.black.opacity(0.52), style: FillStyle(eoFill: true))
                ellipse.stroke(.black.opacity(0.72), lineWidth: 4)
                ellipse.stroke(g.color, lineWidth: 2)
                Circle().fill(g.color).overlay(Circle().strokeBorder(.black, lineWidth: 1)).frame(width: 12, height: 12)
                    .position(dot)
            }
            .clipShape(RoundedRectangle(cornerRadius: 16))
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        let old = anchor ?? fit
                        anchor = old
                        analysis.fit.x = min(1, max(0, old.x + value.translation.width / max(1, w)))
                        analysis.fit.y = min(1, max(0, old.y + value.translation.height / max(1, h)))
                    }.onEnded { _ in anchor = nil })
        }
        .aspectRatio(CGFloat(sample.width) / CGFloat(sample.height), contentMode: .fit)
        .frame(maxWidth: .infinity, maxHeight: 295)
        .accessibilityLabel(L("Ausschnitt anpassen"))
    }
}

struct WheelAdjustments: View {
    @EnvironmentObject private var g: Garage
    @Binding var model: WheelDesign
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let shape = model.shape {
                let segments = model.isStraight ? 1 : shape.tracks(inverted: model.invert, threshold: model.threshold).count
                let label = segments > 1 ? "\(shape.count) × \(segments)" : String(shape.count)
                Subhead(L("Speichen"), segments > 0 ? label : "–")
                Choices(labels: [L("Auto-Erkennung"), L("Gerade"), L("Fotokontur")],
                        selected: model.straight.map { $0 ? 1 : 2 } ?? 0) { choice in
                    model.straight = choice == 0 ? nil : choice == 1
                }.accessibilityIdentifier("wheel.contour")
                if model.straight == nil && shape.walls != nil {
                    Hint(L("Gerade Speichen erkannt"))
                }
            }
            Choices(labels: ["18″", "19″", "20″"], selected: model.diameter - 18) { model.diameter = $0 + 18 }
                .accessibilityIdentifier("wheel.diameter")
            slider(L("Tiefe"), $model.depth, 0...100)
            slider(
                L("Speichenbreite"), Binding(get: { 16 - model.threshold }, set: { model.threshold = 16 - $0 }), 4...12)
            if !model.isStraight { SwitchLine(L("Hell und dunkel tauschen"), $model.invert) }
            SwitchLine(L("Spiegeln"), $model.mirror)
            SwitchLine(L("Silberne Bremssättel"), Binding(get: { model.hasSilverBrake }, set: { model.silverBrake = $0 }))
        }
    }
    private func slider(_ label: String, _ value: Binding<Int>, _ range: ClosedRange<Int>) -> some View {
        VStack(spacing: 6) {
            HStack {
                Text(label)
                Spacer()
                Text(
                    String((value.wrappedValue - range.lowerBound) * 100 / (range.upperBound - range.lowerBound)) + " %"
                )
                .foregroundStyle(Color.textSoft).monospacedDigit()
            }.font(.sf(14, .medium))
            Slider(
                value: Binding(get: { Double(value.wrappedValue) }, set: { value.wrappedValue = Int($0.rounded()) }),
                in: Double(range.lowerBound)...Double(range.upperBound), step: 1
            )
            .accessibilityLabel(label)
        }
    }
}

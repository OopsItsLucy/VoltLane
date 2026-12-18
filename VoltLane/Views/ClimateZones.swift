import SwiftUI

/// The two-zone control is only offered for pairs of credible, supported
/// target temperatures. No command is sent by editing or linking the dials.
struct CabinSetpoints: Equatable {
    var left: Double
    var right: Double
    var together: Bool
    var passenger = false

    init?(_ vehicle: Telemetry) {
        guard let knob = vehicle.adjuster(.climate), knob.unit == "°C",
            let other = number(vehicle[.climate]?.attributes["passenger_temperature"]),
            knob.accepts(knob.value), knob.accepts(other)
        else { return nil }
        left = knob.value
        right = other
        together = left == right
    }
    var selected: Double { passenger ? right : left }
    mutating func select(_ side: Bool) { passenger = side }
    mutating func link() {
        together.toggle()
        if together {
            let source = selected
            left = source
            right = source
        }
    }
    mutating func move(_ raw: Double, knob: Knob) {
        guard raw.isFinite else { return }
        let b = knob.bounds
        let n = b.lowerBound + ((raw - b.lowerBound) / knob.step).rounded() * knob.step
        let value = min(b.upperBound, max(n, b.lowerBound))
        guard knob.accepts(value) else { return }
        if together || !passenger { left = value }
        if together || passenger { right = value }
    }
}

struct ClimateZones: View {
    var knob: Knob
    var baseline: CabinSetpoints
    @EnvironmentObject var g: Garage
    @ViewState private var draft: CabinSetpoints?
    @Environment(\.accessibilityReduceMotion) var motion
    private var current: CabinSetpoints { draft ?? baseline }
    private var edited: Bool { current.left != baseline.left || current.right != baseline.right }
    private var canEdit: Bool {
        g.canAdjust(.climate)
    }
    private var change: Request { .temperatures(current.left, current.right) }
    private var title: String {
        if current.together { return L("Beide Seiten") }
        return current.passenger ? L("Rechts") : L("Links")
    }
    private func modify(_ body: (inout CabinSetpoints) -> Void) {
        var next = current
        body(&next)
        draft = next
    }
    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 11) {
                side(false)
                CircleTool(
                    current.together ? "link" : "link.badge.plus",
                    current.together ? L("Temperaturen trennen") : L("Temperaturen mit {0} abgleichen", title),
                    selected: current.together, size: 42
                ) {
                    modify { $0.link() }
                }.disabled(!canEdit)
                side(true)
            }
            Thermostat(
                knob: knob, value: current.selected,
                onChange: { raw in
                    modify { $0.move(raw, knob: knob) }
                }, enabled: canEdit, zone: title)
            if edited {
                HStack(spacing: 10) {
                    CircleTool("arrow.uturn.backward", L("Änderung zurücksetzen")) { draft = nil }
                    Primary(L("Temperaturen übernehmen"), "checkmark") { g.request(change) }
                        .disabled(!g.can(change))
                }

            }
        }
        .onChange(of: baseline) { _, _ in draft = nil }
        .onChange(of: canEdit) { _, _ in draft = nil }
        .onChange(of: g.vehicle.carID) { _, _ in draft = nil }
        .animation(motion || g.look.reduce ? nil : .snappy(duration: 0.23), value: current.together)
    }
    private func side(_ passenger: Bool) -> some View {
        let focused = current.together || current.passenger == passenger
        let value = passenger ? current.right : current.left
        let name = passenger ? L("Rechts") : L("Links")
        return Button {
            modify { next in
                next.select(passenger)
                if next.together { next.link() }
            }
        } label: {
            HStack(spacing: 7) {
                Text(name).foregroundStyle(Color.textSoft).font(.sf(13, .medium))
                Text(digits(value, 1) + "°").font(.numerals(18, .semibold))
                    .foregroundStyle(focused ? g.color : .white).contentTransition(.numericText())
            }.lineLimit(1).minimumScaleFactor(0.75)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background { if focused { SelectionLight(shape: Capsule()) } }
                .laneGlass(.tool, in: Capsule(), interactive: true)
        }
        .accessibilityLabel(L("Temperatur ") + name).accessibilityValue(amount(value, knob.unit, 1))
        .accessibilityAddTraits(focused ? .isSelected : [])
        .accessibilityHint(L("Diese Seite getrennt einstellen"))
        .disabled(!canEdit)
    }
}

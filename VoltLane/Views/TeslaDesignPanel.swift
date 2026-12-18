import SwiftUI

struct TeslaDesignPanel: View {
    @EnvironmentObject private var g: Garage
    @ViewState private var selected = Set<VehicleStyle.Field>()
    @ViewState private var closeUp = false

    private var preview: Look {
        g.currentProposal?.style.applying(selected, to: g.look) ?? g.look
    }
    var body: some View {
        WorkshopLayout(
            title: L("Von Tesla übernehmen"), look: preview, closeUp: $closeUp,
            canSave: g.currentProposal != nil && !selected.isEmpty && !g.readingRadioStyle && !g.connecting,
            action: apply
        ) {
            if let proposal = g.currentProposal {
                HStack {
                    Eyebrow(proposal.source == .radio ? "Bluetooth" : "Tesla Fleet", g.color)
                    Spacer()
                    Text(proposal.received, style: .time).font(.sf(13)).foregroundStyle(Color.textSoft)
                }
                Text(L("Wähle die Angaben für dein 3D-Modell.")).font(.sf(16, .semibold))
                VStack(spacing: 0) {
                    ForEach(proposal.style.fields) { field in
                        Button {
                            if !selected.insert(field).inserted { selected.remove(field) }
                        } label: {
                            HStack(spacing: 11) {
                                Image(systemName: selected.contains(field) ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(selected.contains(field) ? g.color : Color.textSoft)
                                Text(field.title).font(.sf(14, .medium))
                                Spacer(minLength: 0)
                                if field == .paint, let color = proposal.style.paint {
                                    Circle().fill(Color(hex: color)).frame(width: 17, height: 17)
                                        .overlay(Circle().strokeBorder(.white.opacity(0.23)))
                                }
                                Text(proposal.style.label(field) ?? "").font(.sf(13)).foregroundStyle(Color.textSoft)
                                    .multilineTextAlignment(.trailing)
                            }.frame(minHeight: 49).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(selected.contains(field) ? .isSelected : [])
                        .accessibilityIdentifier("design.field." + field.rawValue)
                    }
                }
                .padding(.horizontal, 15).padding(.vertical, 4)
                .laneGlass(.action, in: RoundedRectangle(cornerRadius: 22))
                Text(L("Nachgerüstete Felgen und Folien können von der Fahrzeugkonfiguration abweichen."))
                    .font(.sf(13)).foregroundStyle(Color.textSoft).fixedSize(horizontal: false, vertical: true)
                Hairline()
            } else {
                Text(
                    L(
                        "Lies die Fahrzeugkonfiguration aus und entscheide dann, was VoltLane verwenden soll. Das Auto bleibt unverändert."
                    )
                )
                .font(.sf(15)).foregroundStyle(Color.textSoft).fixedSize(horizontal: false, vertical: true)
            }
            if !g.styleMessage.isEmpty {
                Text(g.styleMessage).font(.sf(14, .medium)).foregroundStyle(g.color).fixedSize(
                    horizontal: false, vertical: true
                )
                .accessibilityIdentifier("design.message")
            }
            #if os(iOS) && !LOCAL_VERIFICATION
                if g.nearLive || g.readingRadioStyle {
                    Primary(
                        L("Über Bluetooth lesen"), "antenna.radiowaves.left.and.right", working: g.readingRadioStyle
                    ) { g.nearby.requestStyle() }
                    .accessibilityIdentifier("design.radio")
                    .disabled(!g.nearLive || g.networkBusy || g.readingRadioStyle)
                } else {
                    Label(L("Über Bluetooth lesen"), systemImage: "antenna.radiowaves.left.and.right")
                        .font(.sf(15, .semibold)).foregroundStyle(Color.textSoft)
                        .frame(maxWidth: .infinity, minHeight: 50)
                        .laneGlass(.action, in: RoundedRectangle(cornerRadius: 16))
                        .accessibilityIdentifier("design.radio.unavailable")
                    Text(L("Dafür muss dein iPhone mit dem wachen Auto verbunden sein."))
                        .font(.sf(13)).foregroundStyle(Color.textSoft).fixedSize(horizontal: false, vertical: true)
                }
            #endif
            Primary(L("Über Tesla Fleet lesen"), "icloud.and.arrow.down", quiet: true, working: g.connecting) {
                g.requestFleetStyle()
            }
            .accessibilityIdentifier("design.fleet").disabled(g.networkBusy || g.readingRadioStyle)
            Text(
                L(
                    "Fleet prüft den Status und fragt ein waches Fahrzeug einmal ab. Tesla kann dafür Gebühren berechnen."
                )
            )
            .font(.sf(13)).foregroundStyle(Color.textSoft).fixedSize(horizontal: false, vertical: true)
        }
        .onChange(of: g.currentProposal?.id, initial: true) { _, _ in
            var proposed = Set(g.currentProposal?.style.fields ?? [])
            if g.look.wheelModel.style == .photo { proposed.remove(.wheels) }
            selected = proposed
        }
        .onDisappear {
            g.cancelStyleRead()
            g.styleProposal = nil
        }
    }

    private func apply() {
        guard let proposal = g.currentProposal else { return }
        g.useStyle(proposal, fields: selected)
    }
}

import SwiftUI

struct ControlPreparationView: View {
    let id: UUID
    @EnvironmentObject private var g: Garage

    var body: some View {
        if let job = g.preparation, job.id == id {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 13) {
                    Image(systemName: icon(job))
                        .font(.sf(23, .medium)).foregroundStyle(g.color)
                        .frame(width: 48, height: 48)
                        .background(g.color.opacity(0.10), in: Circle())
                    VStack(alignment: .leading, spacing: 3) {
                        Text(g.vehicleTitle).font(.sf(17, .semibold)).lineLimit(1)
                        Text(Fleet.shortVIN(job.car)).font(.sf(12, .medium))
                            .foregroundStyle(Color.textSoft).monospacedDigit()
                    }
                }
                switch job.step {
                case .asleep, .offline:
                    let offline = job.step == .offline
                    title(offline ? L("Tesla ist offline") : L("Tesla aufwecken?"))
                    if offline {
                        Hint(L("Das Auto kann schlafen oder keinen Empfang haben. Ein Weckversuch braucht Energie. Ohne Verbindung endet die Anfrage nach etwa einer Minute."), "antenna.radiowaves.left.and.right.slash")
                    } else {
                        Hint(L("Dein Auto schläft. Aufwecken verbraucht Energie. VoltLane wartet danach auf die Verbindung und lädt aktuelle Daten."), "moon.zzz")
                    }
                    if let action = job.pendingAction {
                        Label(L("Danach · {0}", action), systemImage: "arrow.turn.down.right")
                            .font(.sf(16, .semibold)).foregroundStyle(g.color)
                    }
                    Hint(L("Tesla kann Gebühren berechnen."), "hand.raised")
                    Primary(offline ? L("Einmal wecken") : L("Aufwecken und verbinden"), "power") {
                        g.advancePreparation(id)
                    }.accessibilityIdentifier(offline ? "prepare.offline" : "prepare.wake")
                case .checking: busy(L("Prüfe den Fahrzeugstatus …"))
                case .waking: busy(job.offlineProof != nil ? L("Versuche, den Tesla zu erreichen …") : L("Dein Tesla wird aufgeweckt …"))
                case .waiting:
                    busy(L("Warte, bis dein Tesla online ist …"))
                    Hint(L("Das kann etwa eine Minute dauern. Es wird kein zweites Aufwecksignal gesendet."))
                case .live: busy(L("Lade aktuelle Fahrzeugdaten …"))
                case .incomplete(let reason):
                    title(L("Live-Daten unvollständig"))
                    Hint(reason, "exclamationmark.triangle", .orange)
                    if !job.defaultFields {
                        Hint(L("Du kannst Teslas Standardabfrage versuchen. Auch dafür können Gebühren anfallen."))
                        Primary(L("Standarddaten abrufen"), "arrow.clockwise") {
                            g.advancePreparation(id)
                        }.accessibilityIdentifier("prepare.retry")
                    }
                case .failed(let reason):
                    title(L("Keine Verbindung"))
                    Hint(reason, "exclamationmark.triangle", .orange)
                    if job.wakeRequested && job.offlineProof == nil { Hint(L("Aufwecken angefragt. Bitte prüfe den Fahrzeugstatus.")) }
                }
                StripeButton(job.wakeRequested ? L("Schließen") : L("Abbrechen")) {
                    g.cancelPreparation(id)
                }.accessibilityIdentifier("prepare.cancel")
            }
        }
    }

    private func title(_ text: String) -> some View {
        Text(text).font(.sf(24, .semibold)).tracking(-0.45).fixedSize(horizontal: false, vertical: true)
    }
    private func busy(_ text: String) -> some View {
        HStack(spacing: 14) {
            ProgressView().controlSize(.small).tint(g.color)
            Text(text).font(.sf(17, .medium)).fixedSize(horizontal: false, vertical: true)
        }.padding(.vertical, 16)
    }
    private func icon(_ job: ControlPreparation) -> String {
        switch job.step {
        case .offline: return "antenna.radiowaves.left.and.right.slash"
        case .asleep, .waking, .waiting: return "moon.zzz.fill"
        case .failed, .incomplete: return "exclamationmark.triangle"
        default: return job.page == .climate ? "fan.fill" : "car.side"
        }
    }
}

// The climate entry remains present even when Tesla returns charge data only.
// This is one preparation button, never a slider with an invented set point.
struct ClimateStandby: View {
    @EnvironmentObject private var g: Garage

    var body: some View {
        let target = g.visibleCar.adjuster(.climate)
        let running = g.visibleCar.flag(.climate) == true
        let label = running ? L("Klima ausschalten") : L("Klima einschalten")
        Button { g.useControl(.climate, desired: !running) } label: {
            HStack(spacing: 12) {
                Image(systemName: "power").font(.sf(19, .semibold))
                Text(label).font(.sf(16, .semibold)).lineLimit(1).minimumScaleFactor(0.76)
                Spacer(minLength: 0)
                if let target {
                    Text(digits(target.value, 1) + "°").font(.numerals(22, .semibold))
                }
            }.foregroundStyle(Color.black).padding(.horizontal, 22)
                .frame(maxWidth: .infinity, minHeight: 54).background(g.color, in: Capsule())
                .contentShape(Capsule())
        }.buttonStyle(SpringPress()).disabled(g.networkBusy)
            .accessibilityLabel(label)
            .accessibilityValue(target.map { amount($0.value, $0.unit, 1) } ?? "")
            .accessibilityIdentifier("climate.prepare")
    }
}

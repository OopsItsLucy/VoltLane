import SwiftUI

struct WelcomeActions: View {
    var compact = false
    @EnvironmentObject var g: Garage
    @Environment(\.accessibilityReduceMotion) var motion
    @ViewState private var entrance = false
    var body: some View {
        VStack(alignment: .leading, spacing: compact ? 14 : 20) {
            VStack(alignment: .leading, spacing: 9) {
                Eyebrow("VoltLane · Tesla", g.color)
                Text(L("Deine Garage.")).font(.sf(compact ? 35 : 40, .semibold)).tracking(-1.3)
                Text(L("Verbinde deinen Tesla oder probiere VoltLane mit dem Demoauto aus."))
                    .font(.sf(15)).lineSpacing(3).foregroundStyle(Color.textSoft)
                    .fixedSize(horizontal: false, vertical: true)
            }
            VStack(alignment: .leading, spacing: 7) {
                Primary(g.setupButton, "person.crop.circle", working: g.waiting) { g.beginSetup() }
                    .accessibilityIdentifier("setup.tesla")
                Text(L("Live-Daten, Klima und Laden. Die Alpha führt dich durch die einmalige Einrichtung."))
                    .font(.sf(13)).lineSpacing(2).foregroundStyle(Color.textSoft)
                    .fixedSize(horizontal: false, vertical: true)
            }
            StartReport(quiet: true)
            if g.waiting {
                StripeButton(L("Anmeldung abbrechen")) { g.cancelAuthentication() }
            } else {
                HStack(spacing: 16) {
                    action("play.fill", L("Demo starten")) { g.enter(.demo) }
                    Spacer(minLength: 0)
                    action("book", L("Anleitung")) { g.overlay = .manual }
                }
            }
            if !g.authError.isEmpty { Hint(g.authError, "exclamationmark.triangle", .orange) }
        }.opacity(entrance ? 1 : 0).offset(y: entrance || motion || g.look.reduce ? 0 : 11)
            .onAppear { withAnimation(motion || g.look.reduce ? nil : .easeOut(duration: 0.36)) { entrance = true } }
    }
    private func action(_ icon: String, _ label: String, go: @escaping () -> Void) -> some View {
        Button(action: go) {
            Label(label, systemImage: icon).font(.sf(14, .semibold)).frame(minHeight: 44)
                .foregroundStyle(g.color).contentShape(Rectangle())
        }.buttonStyle(SpringPress())
    }
}

/// Also shown in Settings for people who tried the demo first.
struct StartReport: View {
    @EnvironmentObject var g: Garage
    var quiet = false
    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Primary(L("Not a Tesla App verbinden"), "chart.xyaxis.line", quiet: quiet, working: g.readBusy) {
                g.startReportLogin()
            }.disabled(g.networkBusy)
            Text(L("Fahrten, Jahresprognose und Software mit deinem vorhandenen Konto. Keine Fleet-App nötig."))
                .font(.sf(13)).lineSpacing(2).foregroundStyle(Color.textSoft)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

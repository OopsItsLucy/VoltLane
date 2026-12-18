#if os(iOS) && !LOCAL_VERIFICATION
import SwiftUI
import LocalAuthentication

/// Card pairing is available only in this foreground sheet. A deep link,
/// a widget and the automatic Bluetooth search cannot confirm a request.
struct MonitorSetupView: View {
    let role: NearbyRole
    @EnvironmentObject private var g: Garage
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scene
    @ViewState private var context: LAContext?
    @ViewState private var challenge: UUID?
    @ViewState private var cardStarted: Date?
    @ViewState private var checked = false
    @ViewState private var presented = false
    @ViewState private var binding: UUID?
    private var state: MonitorPairing { g.monitorPairing }
    private var driver: Bool { role == .driver }
    private var sameRole: Bool { driver == (g.statusOptions.driverKey == true) }
    private var complete: Bool { state == .complete || (sameRole && g.nearLive && g.nearbyKey == .verified) }
    private var offerTitle: String { driver ? L("Fahrerschlüssel anbieten") : L("Leseschlüssel anbieten") }
    private var busy: Bool { state.inProgress || challenge != nil }
    private var parked: Bool { g.parkedForMonitor(at: Date()) }
    private var card: Bool { state == .confirming }
    private var carName: String {
        let name = g.vehicle.carName.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? "Tesla" : name
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Image(systemName: "key.horizontal.fill").foregroundStyle(g.color)
                Text(role.title).font(.sf(18, .semibold)).tracking(-0.3)
                Spacer()
                Button { close() } label: {
                    Image(systemName: "xmark").font(.sf(15, .medium)).frame(width: 40,height: 40)
                        .background(.white.opacity(0.08), in: Circle())
                }.accessibilityLabel(L("Schließen")).accessibilityIdentifier("monitor.close")
            }.padding(.horizontal, 22).padding(.top, 22).padding(.bottom, 8)
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    header
                    if !complete {
                        VStack(alignment: .leading, spacing: 17) {
                            step(1, L("Parkposition prüfen"), "parkingsign.circle.fill",
                                 L("Stelle deinen Tesla in P und halte deine Schlüsselkarte bereit."), done: parked || state.inProgress)
                            Hairline(inset: 42)
                            step(2, offerTitle, "iphone",
                                 driver ? L("Ein Fahrerschlüssel genügt zum Lesen und Bedienen. Er bleibt auf diesem iPhone und kann auch entriegeln und Fahren freigeben.") :
                                 L("Der Schlüssel bleibt auf diesem iPhone. Er kann Daten lesen, aber weder entriegeln noch fahren."), done: card)
                            Hairline(inset: 42)
                            step(3, L("Im Tesla bestätigen"), "creditcard.fill",
                                 card ? MonitorPairing.confirming.description(for: role) ?? "" :
                                    driver ? L("Prüfe die Fahrerrechte im Tesla und bestätige mit deiner Karte. Keine Besitzerrechte erteilen.") :
                                    L("Bestätige die Anfrage mit deiner Karte. Lehne Fahrer- oder Besitzerrechte ab."), done: false)
                        }.padding(17).background(.white.opacity(0.053), in: RoundedRectangle(cornerRadius: 23, style: .continuous))
                    }
                    if complete && !g.nearLive {
                        note(L("Schlüssel bestätigt. VoltLane wartet auf die ersten Messwerte."))
                    } else if let message = (complete ? MonitorPairing.complete : state).description(for: role), !card {
                        note(message)
                    }
                    if !busy && !complete {
                        if checked && !parked && !g.connecting && !g.status.isEmpty {
                            Hint(g.status, "info.circle", .orange)
                        }
                        if driver {
                            Hint(L("Kein automatisches Entriegeln. Für Befehle außerhalb der Reichweite bleibt die Fleet API aktiv."), "antenna.radiowaves.left.and.right")
                        }
                        Hint(L("Der Schlüssel kann Standortdaten lesen. VoltLane fragt sie per Bluetooth nicht ab. Du kannst den Schlüssel im Tesla entfernen."), "lock.shield")
                        if !parked { Hint(L("Einmaliger Live-Abruf bei Tesla. Eventuell kostenpflichtig. Kein Weckbefehl."), "arrow.clockwise") }
                    }
                }.padding(.horizontal, 22).padding(.top, 8).padding(.bottom, 14)
            }
            VStack(spacing: 10) { actions }.padding(.horizontal, 22).padding(.vertical, 12)
        }
        .foregroundStyle(.white).background(Color.ink.ignoresSafeArea())
        .buttonStyle(SpringPress())
        .onAppear {
            presented = true
            binding = g.statusOptions.session
            g.pairingSheetOpen = true
            g.stopAutomaticRead()
        }
        .onChange(of: card, initial: true) { _, value in cardStarted = value ? Date() : nil }
        .sensoryFeedback(.success, trigger: complete) { _, success in success && g.look.tapFeedback }
        .onDisappear { invalidate() }
        .onChange(of: g.statusOptions.session) { _, value in if let binding, value != binding { close() } }
        .onChange(of: g.statusOptions.nearby) { _, value in if value != true { close() } }
        .onChange(of: scene) { _, phase in if phase == .background { close() } }
    }

    private var header: some View {
        HStack(spacing: 15) {
            ZStack {
                Circle().fill(g.color.opacity(0.10))
                Image(systemName: complete ? "checkmark.shield.fill" : card ? "creditcard.fill" : "car.side.fill")
                    .font(.system(size: 27)).foregroundStyle(complete ? Color.green : g.color)
            }.frame(width: 60, height: 60)
            VStack(alignment: .leading, spacing: 5) {
                Text(carName).font(.sf(24, .semibold)).lineLimit(1).minimumScaleFactor(0.8)
                Text(complete ? L("Schlüssel bestätigt") : g.nearbyPhase.title).font(.sf(14, .medium))
                    .foregroundStyle(complete ? Color.green : Color.textSoft).fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("monitor.status")
            }
            Spacer(minLength: 0)
        }.padding(.vertical, 8)
    }

    private func step(_ index: Int, _ title: String, _ symbol: String, _ description: String, done: Bool) -> some View {
        HStack(alignment: .top, spacing: 11) {
            Image(systemName: done ? "checkmark.circle.fill" : symbol)
                .font(.system(size: 21, weight: .medium))
                .foregroundStyle(done ? Color.green : g.color).frame(width: 31, height: 25)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 5) {
                Text("\(index) · " + title).font(.sf(16, .semibold)).fixedSize(horizontal: false, vertical: true)
                Hint(description)
            }
        }
    }

    private func note(_ text: String) -> some View {
        Hint(text, complete ? "checkmark.circle.fill" : "info.circle",
             complete ? .green : busy ? .textSoft : .orange)
            .accessibilityIdentifier("monitor.note")
    }

    @ViewBuilder private var actions: some View {
        if complete {
            Primary(L("Fertig"), "checkmark") { close() }.accessibilityIdentifier("monitor.done")
        } else if g.nearbyPhase == .systemCandidate && state == .locating {
            Primary(L("iPhone-Verbindung prüfen"), "antenna.radiowaves.left.and.right") { g.nearby.checkConnected() }
            StripeButton(L("Abbrechen")) { close() }
        } else if card {
            HStack(spacing: 10) {
                ProgressView().tint(g.color)
                Text(g.nearbyPhase == .awaitingCard ? L("Warte auf die Bestätigung …") :
                     L("Fahrzeugschlüssel wird geprüft …"))
                    .font(.sf(14, .medium)).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                if let start = cardStarted {
                    Text(timerInterval: start...start.addingTimeInterval(90), countsDown: true)
                        .font(.sf(15, .medium)).monospacedDigit().frame(width: 56)
                }
            }.accessibilityIdentifier("monitor.pending")
            Primary(L("Schon bestätigt? Jetzt prüfen"), "checkmark.shield") {
                #if VOLTLANE_UI_TEST && targetEnvironment(simulator)
                g.monitorPairing = .complete
                #else
                g.nearby.checkCardNow()
                #endif
            }.accessibilityIdentifier("monitor.verify")
            StripeButton(L("Abbrechen")) { close() }.accessibilityIdentifier("monitor.cancel")
        } else if busy {
            HStack(spacing: 9) {
                ProgressView().tint(g.color)
                Text(L("Verbindung wird geprüft …")).font(.sf(14, .medium))
            }.accessibilityIdentifier("monitor.pending")
            Primary(L("Abbrechen"), quiet: true) { close() }.accessibilityIdentifier("monitor.cancel")
        } else if g.nearbyPhase == .systemCandidate {
            Primary(L("iPhone-Verbindung prüfen"), "antenna.radiowaves.left.and.right") { g.nearby.checkConnected() }
        } else if !parked {
            Primary(L("Parkposition prüfen"), "parkingsign.circle.fill", working: g.connecting) {
                checked = true
                g.monitorPairing = .idle
                g.fetch(.pairingCheck)
            }.disabled(g.networkBusy).accessibilityIdentifier("monitor.checkPark")
        } else {
            if g.nearbyKey != .fleet && g.nearbyPhase.canRetry {
                StripeButton(L("Erneut suchen")) { g.nearby.retry(g) }.accessibilityIdentifier("monitor.retry")
            }
            Primary(offerTitle, "key.horizontal.fill") { authorize() }
                .disabled(g.networkBusy || (g.nearLive && sameRole)).accessibilityIdentifier("monitor.offer")
        }
    }

    private func invalidate() {
        presented = false
        g.pairingSheetOpen = false
        challenge = nil
        context?.invalidate()
        context = nil
        g.nearby.cancelPairing()
    }
    private func close() { invalidate(); dismiss() }

    private func authorize() {
        guard presented, binding == g.statusOptions.session, scene == .active, g.sceneActive, !busy,
              !g.networkBusy, parked, (!g.nearLive || !sameRole), g.statusOptions.nearby == true, let token = g.fleetToken,
              let intent = MonitorIntent(session: g.statusOptions.session, token: token, now: Date(), role:role) else { return }
        #if VOLTLANE_UI_TEST && targetEnvironment(simulator)
        // The UI fixture never owns a reader or accesses a real keychain.
        g.monitorPairing = .confirming
        g.nearbyPhase = .awaitingCard
        #else
        let approval = LAContext()
        let id = UUID()
        challenge = id
        context = approval
        g.monitorPairing = .idle
        approval.localizedCancelTitle = L("Abbrechen")
        Task { @MainActor in
            let accepted = (try? await approval.evaluatePolicy(.deviceOwnerAuthentication,
                localizedReason: driver ? L("Fahrerschlüssel für {0} anbieten", carName) : L("Leseschlüssel für {0} anbieten", carName))) == true
            // Face ID may temporarily move the scene into the inactive state.
            if accepted {
                for _ in 0..<20 where !g.sceneActive && challenge == id {
                    try? await Task.sleep(for: .milliseconds(100))
                }
            }
            guard challenge == id, presented, binding == g.statusOptions.session else { return }
            challenge = nil
            context = nil
            guard accepted, g.sceneActive, g.foreground, !Task.isCancelled,
                  intent.matches(session: binding, token: g.fleetToken, now: Date()) else {
                g.monitorPairing = .phone
                return
            }
            g.nearby.beginPairing(intent)
        }
        #endif
    }
}
#endif

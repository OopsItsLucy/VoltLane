import SwiftUI

struct PersonalSignIn: View {
    @EnvironmentObject private var g: Garage
    @Environment(\.scenePhase) private var phase
    @ViewState private var secret = ""
    @ViewState private var commands = true
    @ViewState private var location = false
    @ViewState private var linkReport = true
    @ViewState private var showFees = false
    @ViewState private var useBrowser = true
    @ViewState private var useManual = false
    private var prepared: Bool { g.setupInbox != nil }
    private var ready: Bool {
        prepared ? g.setupArrived : (6...512).contains(secret.trimmingCharacters(in: .whitespacesAndNewlines).utf8.count)
    }

    var body: some View {
        if useManual && !prepared {
            DirectForm()
        } else {
            VStack(alignment: .leading, spacing: 15) {
                HStack(spacing: 13) {
                    Image(systemName: prepared ? "lock.shield.fill" : "person.crop.circle")
                        .font(.sf(25, .medium)).foregroundStyle(g.color)
                        .frame(width: 50, height: 50).background(g.color.opacity(0.10), in: Circle())
                    VStack(alignment: .leading, spacing: 3) {
                        Eyebrow("VoltLane", g.color)
                        Text(L("Bei Tesla anmelden")).font(.sf(24, .semibold)).tracking(-0.65)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                if g.waiting {
                    HStack(spacing: 12) { ProgressView().controlSize(.small); Hint(g.signInStep.hint) }
                    StripeButton(L("Anmeldung abbrechen")) { g.cancelAuthentication() }
                } else if let inbox = g.setupInbox {
                    if g.setupArrived {
                        Hint(L("Noch nicht angemeldet. Verbinde jetzt dein Tesla-Konto."),
                             "person.crop.circle.badge.clock", g.color)
                        Text(L("Fahrzeugschlüssel") + "  ·  " + String(inbox.setup.expected.prefix(8)) + " · " + String(inbox.setup.expected.suffix(8)))
                            .font(.system(size: 12, weight: .medium, design: .monospaced))
                            .foregroundStyle(Color.textSoft).privacySensitive()
                    } else {
                        HStack(spacing: 12) {
                            ProgressView().controlSize(.small)
                            Hint(L("Warte auf die verschlüsselte Übertragung. Lass die App geöffnet."))
                        }
                    }
                } else {
                    SecureField(L("Client-Secret der Fleet-App"), text: $secret).entryStyle().privacySensitive()
                    Hint(L("Das Secret aus dem Entwicklerkonto geht nur an Tesla. VoltLane speichert es nicht. Beim Verlassen der App wird das Feld geleert."), "lock.shield")
                }
                if !g.waiting && (!prepared || g.setupArrived) {
                    Hairline()
                    if prepared || g.signingID != nil {
                        SwitchLine(L("Fahrzeug steuern"), $commands,
                                   L("Verwendet deinen vorhandenen Schlüssel. Jede Aktion braucht deine Bestätigung."))
                    }
                    SwitchLine(L("Standort für Karte & Zeitpläne"), $location,
                               L("Beim Live-Abruf im Auto sichtbar. Für Zeitpläne am Standort nötig."))
                    if g.nataEnabled && g.privateReport?.link == nil {
                        SwitchLine(L("Fahrbericht zuordnen"), $linkReport,
                                   L("Nur wenn Fahrzeugname und Profil übereinstimmen."))
                    }
                    Hairline()
                    Hint(L("Tesla kann für die Fahrzeugliste, Datenabrufe und Befehle Gebühren berechnen."), "info.circle")
                    Link(L("Preise und Limits bei Tesla"),
                         destination: URL(string: "https://developer.tesla.com/docs/fleet-api/billing-and-limits")!)
                        .font(.sf(13, .medium)).foregroundStyle(g.color)
                }
                if !g.authError.isEmpty {
                    Hint(g.authError, "exclamationmark.triangle", .orange)
                }
                if !g.waiting && (!prepared || g.setupArrived) {
                    Primary(L("Im Browser anmelden"), "arrow.up.right") {
                        useBrowser = true
                        showFees = true
                    }.disabled(!ready || g.networkBusy)
                        .accessibilityIdentifier("setup.personal")
                    StripeButton(L("Privates Anmeldefenster")) {
                        useBrowser = false
                        showFees = true
                    }.disabled(!ready || g.networkBusy)
                        .accessibilityIdentifier("setup.private")
                    if !prepared {
                        StripeButton(L("Zugang neu einrichten")) { secret = ""; useManual = true }
                    }
                }
            }
            .alert(L("Bei Tesla anmelden"), isPresented: $showFees) {
                Button(L("Abbrechen"), role: .cancel) {}
                Button(L("Weiter zu Tesla")) {
                    guard ready, !g.networkBusy else { return }
                    let value = secret
                    secret = ""
                    g.beginPersonalLogin(secret: value, commands: commands && (prepared || g.signingID != nil),
                                         location: location, link: g.nataEnabled && linkReport, useBrowser: useBrowser)
                }.accessibilityIdentifier("setup.billing")
            } message: {
                Text(L("Tesla kann für die Fahrzeugliste, Datenabrufe und Befehle Gebühren berechnen."))
            }
            .onOpenURL { url in g.signIn.receive(url) }
            .onAppear {
                if let t = g.fleetToken {
                    commands = t.scopeCommands == true
                    location = t.location
                }
            }
            .onChange(of: phase) { _, value in if value == .background { secret = "" } }
            .onDisappear { secret = "" }
        }
    }
}

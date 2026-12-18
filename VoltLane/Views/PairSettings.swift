import SwiftUI

struct PairSettings: View {
    @EnvironmentObject private var g: Garage
    @State private var expanded = false

    private var summary: String {
        guard g.pairEnabled else { return L("Aus") }
        switch g.linkPhase {
        case .connected: return L("Verschlüsselt verbunden")
        case .denied: return L("Lokales Netzwerk erlauben")
        case .unavailable: return L("Verbindung prüfen")
        case .idle, .searching: return L("Wartet auf das zweite Gerät")
        }
    }

    var body: some View {
        VStack(alignment:.leading,spacing:15) {
            Button {
                withAnimation(.easeOut(duration: g.look.reduce ? 0 : 0.22)) { expanded.toggle() }
            } label: {
                HStack(spacing:13) {
                    Image(systemName:"laptopcomputer.and.iphone").font(.sf(21,.medium)).foregroundStyle(g.color)
                    VStack(alignment:.leading,spacing:5) {
                        Text(L("iPhone & Mac abgleichen")).font(.sf(16,.semibold))
                        Text(summary).font(.sf(13)).foregroundStyle(g.linkPhase == .connected ? g.color : Color.textSoft)
                    }
                    Spacer()
                    Image(systemName: expanded ? "chevron.up" : "chevron.down")
                        .font(.sf(12,.medium)).foregroundStyle(Color.textSoft)
                }.contentShape(Rectangle()).frame(minHeight:50)
            }.accessibilityIdentifier("sync.settings")
            if expanded {
                SwitchLine(L("Automatisch im WLAN"), Binding(get:{g.pairEnabled},set:{g.enablePreferences($0)}),
                    L("Öffne VoltLane auf beiden Geräten im selben WLAN und wähle dasselbe Auto."))
                if let date = g.syncDate {
                    Hint(L("Letzter Abgleich · {0}",timeLabel(date,includeDate:true)), "checkmark.circle")
                }
                if g.pairEnabled && g.linkPhase != .connected {
                    Hint(L("Erlaube VoltLane auf beiden Geräten unter „Datenschutz & Sicherheit“ den Zugriff auf das lokale Netzwerk."), "wifi")
                    StripeButton(L("Erneut verbinden")) { g.enablePreferences(true) }
                }
                Hint(L("Designs, Name, Kennzeichen, Sprache, Favoriten, Übersicht, Strompreis und Jahresziel. Bei widersprüchlichen Änderungen hat beim ersten Abgleich dein iPhone Vorrang."),"arrow.triangle.2.circlepath")
                Hint(L("Anmeldungen, Standort, Zeitpläne, Abrufe und Sperrbildschirm bleiben auf diesem Gerät."), "lock")
            }
        }
    }
}

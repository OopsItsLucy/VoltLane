#if os(macOS)
import SwiftUI

struct MacSessionHost: View {
    @EnvironmentObject private var g: Garage
    @Environment(\.scenePhase) private var phase

    var body: some View {
        Group {
            if g.accessState == .ready {
                SessionView()
            } else {
                recovery
            }
        }
        .task {
            if g.accessState == nil { await g.openAccounts() }
        }
        .onChange(of: phase) { _, value in
            guard value == .active, !g.openingAccounts,
                  g.accessState == .locked || g.accessState == .unavailable else { return }
            Task { await g.openAccounts() }
        }
    }

    private var recovery: some View {
        ZStack {
            Color.ink.ignoresSafeArea()
            RadialGradient(colors: [g.color.opacity(0.13), .clear], center: .top, startRadius: 0, endRadius: 620)
                .ignoresSafeArea()
            VStack(spacing: 20) {
                HStack(spacing: 10) {
                    LaneMark(size: 38)
                    Text(verbatim: "VoltLane").font(.sf(25, .bold))
                }.padding(.bottom, 12)
                if let state = g.accessState {
                    let info = copy(state)
                    Text(info.title).font(.sf(23, .semibold))
                    Text(info.detail).foregroundStyle(Color.textSoft).font(.sf(15))
                        .lineSpacing(4).fixedSize(horizontal: false, vertical: true)
                    if g.openingAccounts {
                        ProgressView().controlSize(.small).frame(height: 40)
                    } else {
                        HStack(spacing: 14) {
                            Button(L("Schließen")) { NSApp.keyWindow?.close() }
                                .keyboardShortcut(.cancelAction)
                            Button(info.action) {
                                Task { await g.openAccounts(allowing: state) }
                            }.buttonStyle(.borderedProminent).tint(g.color)
                                .foregroundStyle(Color.ink)
                        }.controlSize(.large).padding(.top, 6)
                    }
                } else {
                    ProgressView().controlSize(.small)
                }
            }.multilineTextAlignment(.center).frame(maxWidth: 450).padding(36)
        }.preferredColorScheme(.dark)
    }

    private func copy(_ state: MacVault.State) -> (title: String, detail: String, action: String) {
        switch state {
        case .needsImport(let count), .paused(let count):
            return (
                state == .paused(count) ? L("Übernahme pausiert") : L("Zugänge einmalig übernehmen"),
                L("Bisherige Einträge: {0}. macOS fragt für jeden noch einmal nach. Mit „Erlauben“ übernimmt VoltLane sie in einen gemeinsamen Eintrag auf diesem Mac. Die Originale bleiben erhalten.", count),
                state == .paused(count) ? L("Weiter") : L("Einmal übernehmen"))
        case .locked:
            return (
                L("Zugänge gesperrt"),
                L("Wenn du dieser Version vertraust, wähle für „VoltLane · Zugänge“ im nächsten macOS-Fenster „Immer erlauben“. Das gilt nur für diesen Eintrag."),
                L("Zugriff prüfen"))
        default:
            return (
                L("Schlüsselbund nicht verfügbar"),
                L("VoltLane konnte deine Zugänge nicht sicher lesen. Entsperre bei Bedarf deinen Anmeldeschlüsselbund und versuche es erneut."),
                L("Erneut versuchen"))
        }
    }
}
#endif

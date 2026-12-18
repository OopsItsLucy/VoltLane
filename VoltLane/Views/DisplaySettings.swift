#if os(iOS) && !LOCAL_VERIFICATION
import SwiftUI
import WidgetKit

struct NearbySettings: View {
    @EnvironmentObject private var g: Garage
    @Environment(\.openURL) private var openURL
    @ViewState private var pairingSheet: NearbyRole?
    @ViewState private var measurementsOpen = false
    @ViewState private var logOpen = false
    private var driver: Bool { g.statusOptions.driverKey == true }
    private func showPairing(_ role: NearbyRole) {
        guard !g.monitorPairing.inProgress else { return }
        g.monitorPairing = .idle
        pairingSheet = role
    }
    private var enabled: Bool { g.statusOptions.nearby == true }
    private var phase: NearbyPhase { g.nearbyPhase == .streaming && !g.nearLive ? .stale : g.nearbyPhase }
    private func localTime(_ stamp: Date) -> String {
        stamp.formatted(.dateTime.locale(g.language.locale).day().month(.abbreviated).hour().minute().second())
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            SwitchLine(L("Bluetooth in der Nähe"), Binding(get: { enabled }, set: { on in
                var choice = g.statusOptions
                choice.nearby = on
                DisplayPublisher.shared.change(choice, app: g)
            })).accessibilityIdentifier("nearby.enabled")
            if enabled {
                HStack(spacing: 9) {
                    Image(systemName: g.nearLive ? "antenna.radiowaves.left.and.right" : "wave.3.right.circle")
                        .foregroundStyle(g.nearLive ? Color.green : g.color)
                    Text(phase.title).font(.sf(14, .semibold)).fixedSize(horizontal:false, vertical:true)
                    Spacer(minLength: 0)
                    if g.nearLive, let date = g.nearbyReadings.latest {
                        Text(date.formatted(.dateTime.locale(g.language.locale).hour().minute().second())).font(.sf(13)).monospacedDigit().foregroundStyle(Color.textSoft)
                    }
                }
                .padding(12)
                .background(g.color.opacity(0.08), in: RoundedRectangle(cornerRadius: 16, style:.continuous))
                .accessibilityElement(children: .combine).accessibilityIdentifier("nearby.status")
                if g.nearLive {
                    DisclosureGroup(isExpanded: $measurementsOpen) {
                        VStack(spacing: 10) {
                            radioRow(.drive, L("Geschwindigkeit & Gang"), "speedometer")
                            radioRow(.doors, L("Türen & Zugang"), "car.side.lock.fill")
                            radioRow(.climate, L("Klima"), "fan.fill")
                            radioRow(.charge, L("Laden"), "bolt.fill")
                            radioRow(.tires, L("Reifendruck"), "tirepressure")
                            if g.nearbyReadings.samples[.media] != nil {
                                radioRow(.media, L("Wiedergabe"), "music.note")
                            }
                            Hint(L("Die Uhrzeit kommt vom Auto. Ein Strich bedeutet, dass für diesen Bereich noch kein aktueller Wert vorliegt."))
                        }.padding(.vertical, 8)
                    } label: {
                        Label(L("Lokale Messwerte"), systemImage: "waveform.path.ecg")
                            .font(.sf(15,.semibold)).frame(minHeight: 40)
                    }.tint(g.color)
                }
                if g.nearbyKey != .verified, let selected = g.statusOptions.driverKey {
                    Hint(L("Gewählter Schlüssel") + " · " + (selected ? L("Fahrerschlüssel") : L("Nur lesen")),
                         "key.horizontal.fill")
                }
                if g.nearbyKey == .verified {
                    Hint(driver ? L("Fahrerschlüssel auf diesem iPhone bestätigt") :
                         L("Leseschlüssel auf diesem iPhone bestätigt"), "checkmark.shield", .green)
                }
                if driver && g.nearbyKey == .verified {
                    SwitchLine(L("Bluetooth fürs Bedienen bevorzugen"), Binding(
                        get: { g.statusOptions.driverCommands == true },
                        set: { enabled in
                            var options = g.statusOptions
                            options.driverCommands = enabled
                            DisplayPublisher.shared.change(options, app:g)
                        })).disabled(g.networkBusy).accessibilityIdentifier("nearby.driverEnabled")
                    Hint(L("Bei fehlender Funkverbindung oder nicht unterstützten Funktionen übernimmt die Fleet API. Der Schlüssel bleibt im Tesla gekoppelt."))
                }
                if let problem = g.nearbyProblem, g.nearLive || phase == .stale || phase == .reading {
                    Hint(problem.title, "clock.badge.exclamationmark", .orange)
                }
                if phase != .permission && phase != .disabled && phase != .unavailable && (!driver || g.nearbyKey != .verified) {
                    if g.nearbyKey == .fleet && (phase == .denied || g.nearbyHistory?.issue == .denied) {
                        Hint(L("Der Fleet-Schlüssel reicht für Bluetooth oft nicht aus. Dein Handyschlüssel bleibt unverändert."))
                    }
                    Primary(driver ? L("Fahrerschlüssel prüfen") : L("Bluetooth-Steuerung"),
                            "key.horizontal.fill", quiet: g.nearbyKey == .verified) {
                        showPairing(.driver)
                    }.accessibilityIdentifier("nearby.driver")
                    if !driver && !g.nearLive {
                        StripeButton(g.nearbyKey == .fleet ? L("Nur lesen") : L("Leseschlüssel prüfen")) {
                            showPairing(.monitor)
                        }.accessibilityIdentifier("nearby.setup")
                    }
                }
                if phase == .systemCandidate {
                    Hint(L("iOS ist mit einem Tesla verbunden. Prüfe die Verbindung nur, wenn es dein Fahrzeug ist. Erst nach der Schlüsselprüfung werden Messwerte übernommen."))
                    StripeButton(L("iPhone-Verbindung prüfen")) { g.nearby.checkConnected() }
                        .accessibilityIdentifier("nearby.check")
                } else if phase == .notFound || phase == .scanning {
                    Hint(L("Audio und Handyschlüssel sind eigene Verbindungen. Öffne VoltLane beim ersten Mal im wachen, geparkten Auto. Die Suche läuft automatisch weiter."))
                }
                if !g.nearLive, let history = g.nearbyHistory, history.session == g.statusOptions.session {
                    if let issue = history.issue, let date = history.issueAt, issue != phase {
                        Hint(issue.title + " · " + localTime(date), "exclamationmark.circle", .orange)
                    }
                    if let last = history.lastRead {
                        Hint(L("Letzter Bluetooth-Messwert") + " · " + localTime(last), "clock")
                    }
                }
                if let history = g.nearbyHistory, history.session == g.statusOptions.session,
                   let items = history.incidents, !items.isEmpty {
                    DisclosureGroup(isExpanded: $logOpen) {
                        VStack(alignment: .leading, spacing: 12) {
                            ForEach(items.indices.reversed(), id: \.self) { i in
                                let event = items[i]
                                HStack(alignment: .firstTextBaseline, spacing: 12) {
                                    Text(event.time.formatted(.dateTime.locale(g.language.locale).hour().minute().second()))
                                        .monospacedDigit().foregroundStyle(Color.textSoft)
                                    Text(event.label).fixedSize(horizontal: false, vertical: true)
                                    Spacer(minLength: 0)
                                }.font(.sf(13, .medium))
                            }
                            Hint(L("Nur auf diesem iPhone. Die letzten zwölf Ereignisse enthalten keine Fahrzeugdaten."))
                        }.padding(.vertical, 9)
                    } label: {
                        Label(L("Bluetooth-Verlauf"), systemImage: "list.bullet.rectangle")
                            .font(.sf(15, .semibold)).frame(minHeight: 40)
                    }.tint(g.color).accessibilityIdentifier("nearby.history")
                }
                if phase.canRetry && phase != .systemCandidate && phase != .scanning {
                    StripeButton(L("Erneut suchen")) { g.nearby.retry(g) }
                        .accessibilityIdentifier("nearby.retry")
                }
            }
            Hint(L("Liest vom wachen Tesla, solange iOS es erlaubt. Kein Weckbefehl. Bluetooth kann das Einschlafen verzögern."))
            if enabled && phase == .permission {
                StripeButton(L("iPhone-Einstellungen öffnen")) {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                }
            }
            if enabled && (phase == .unavailableKey || phase == .credentials) {
                Hint(L("Prüfe die Tesla-Anmeldung und den Fahrzeugschlüssel. Die Steuerung läuft weiter über Tesla."))
            }
        }.onChange(of: g.nearLive) { _, live in
            if !live { measurementsOpen = false }
        }.sheet(item: $pairingSheet) { role in
            MonitorSetupView(role: role).environmentObject(g)
                .environment(\.locale, g.language.locale)
                .preferredColorScheme(.dark)
                .presentationDragIndicator(.visible)
        }
    }

    private func radioRow(_ kind: NearbyKind, _ title: String, _ symbol: String) -> some View {
        let sample = g.nearbyReadings.samples[kind]
        let now = Date()
        return HStack(spacing: 9) {
            Image(systemName: symbol).frame(width: 20).foregroundStyle(Color.textSoft)
            Text(title).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 2)
            if let sample, (-3..<kind.lifetime).contains(now.timeIntervalSince(sample.time)) {
                if kind == .drive {
                    if let motion = sample.car.driveSample, motion.current(at: now) {
                        Text(motion.direction.rawValue + " · \(motion.kmh) km/h").font(.sf(13, .semibold))
                    } else if sample.explicitPark { Text("P").font(.sf(13,.semibold)) }
                }
                Text(sample.time.formatted(.dateTime.locale(g.language.locale).hour().minute().second()))
                    .foregroundStyle(Color.green).monospacedDigit().layoutPriority(1)
            } else {
                Text("–").foregroundStyle(Color.textSoft)
            }
        }.font(.sf(14)).accessibilityElement(children: .combine)
            .accessibilityIdentifier("nearby.category.\(kind.rawValue)")
    }
}

struct DisplaySettings: View {
    @EnvironmentObject private var g: Garage
    @Environment(\.openURL) private var openURL
    @State private var expanded = false
    private var options: StatusOptions { g.statusOptions }
    private func binding(_ key: WritableKeyPath<StatusOptions, Bool>) -> Binding<Bool> {
        Binding(get: { g.statusOptions[keyPath: key] }, set: { g.changeStatus(key, to: $0) })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button {
                expanded.toggle()
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: "rectangle.inset.filled.on.rectangle")
                        .foregroundStyle(g.color).font(.sf(21,.medium))
                    VStack(alignment: .leading, spacing: 5) {
                        Text(L("Widgets & Live-Aktivitäten")).font(.sf(16, .semibold))
                        Text(g.activityRunning ? L("Live-Aktivität läuft") : L("Home- und Sperrbildschirm"))
                            .font(.sf(13)).foregroundStyle(Color.textSoft)
                    }
                    Spacer()
                    Image(systemName: expanded ? "chevron.up" : "chevron.down")
                        .font(.sf(12,.medium)).foregroundStyle(Color.textSoft)
                }.contentShape(Rectangle()).frame(minHeight: 50)
            }.accessibilityIdentifier("display.settings")
            if expanded {
                StatusPreview().padding(.vertical,4)
                SwitchLine(L("Widgets"), binding(\.widgets),
                           L("Halte den Home-Bildschirm gedrückt und füge VoltLane über „Bearbeiten“ hinzu."))
                SwitchLine(L("Live-Aktivitäten"), binding(\.activities),
                           L("Zeigt aktive Funktionen auf dem Sperrbildschirm und in der Dynamic Island."))
                    .accessibilityIdentifier("display.activities")
                if options.activities || options.widgets {
                    SwitchLine(L("Laden"), binding(\.charging))
                    SwitchLine(L("Klima & Temperatur"), binding(\.air))
                    SwitchLine(L("Wächtermodus"), binding(\.guardMode))
                    Hint(L("Sichtbar, auch wenn dein iPhone gesperrt ist. Ohne Fahrzeugname, Standort, Kennzeichen und Türen."), "lock.iphone")
                    if g.widgetWriteFailed && options.widgets {
                        Hint(L("Widget-Daten konnten nicht gespeichert werden."), "exclamationmark.triangle", .orange)
                    }
                }
                if options.anyActivity {
                    SwitchLine(L("Im Hintergrund aktualisieren"), binding(\.background),
                        L("Nur während einer Live-Aktivität. Frühestens alle 15 Minuten aus dem Tesla-Speicher. iOS entscheidet, wann. Abrufe können kostenpflichtig sein."))
                    Hint(L("Vorwärmen endet in der Anzeige am Temperaturziel oder beim Losfahren. Klima halten, Hund und Camp bleiben sichtbar."))
                    Hint(L("Ohne neue Messung blendet VoltLane die Live-Werte aus. iOS entscheidet, wann die Karte verschwindet."))
                    if !g.allowsActivities || g.activityFailed || (options.background && (!g.allowsRefresh || g.scheduleFailed)) {
                        Hint(!g.allowsActivities || g.activityFailed ? L("Live-Aktivitäten sind derzeit nicht verfügbar.") : L("Hintergrundaktualisierung ist derzeit nicht verfügbar."), "info.circle")
                        StripeButton(L("iPhone-Einstellungen öffnen")) {
                            if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                        }
                    }
                }
            }
        }
    }
}

struct StatusPreview: View {
    @ObservedObject private var studio = StudioPortrait.shared
    @EnvironmentObject private var g: Garage
    @State private var size = 1
    @State private var time = Date()
    private var family: WidgetFamily { size == 0 ? .systemSmall : size == 1 ? .systemMedium : .systemLarge }
    var body: some View {
        var board = LaneBoard.example(time, language:g.language.language.rawValue)
        board.accent = g.look.accent
        return VStack(spacing: 12) {
            HStack(spacing: 8) {
                ForEach(0..<4) { i in
                    let labels = [L("Klein"), L("Mittel"), L("Groß"), L("Live-Aktivitäten")]
                    let symbols = ["square", "rectangle", "square.grid.2x2", "capsule.inset.filled"]
                    Button { size = i } label: {
                        Image(systemName: symbols[i]).font(.sf(16,.medium))
                            .frame(maxWidth:.infinity, minHeight:41).contentShape(Rectangle())
                            .background(size == i ? g.color.opacity(0.16) : .white.opacity(0.052),in:Capsule())
                            .foregroundStyle(size == i ? g.color : Color.textSoft)
                    }.accessibilityLabel(labels[i]).accessibilityIdentifier("preview." + String(i))
                     .accessibilityAddTraits(size == i ? .isSelected : [])
                }
            }
            Group {
                if size == 3 {
                    LiveCardView(board:board,stale:false).background(PanelGlow(board:board))
                } else {
                    BoardWidgetView(board:board,family:family,stale:false,portrait:studio.image)
                        .padding(15)
                        .frame(maxWidth: size == 0 ? 164 : 360)
                        .frame(height: size == 2 ? 337 : 164)
                        .background(PanelGlow(board:board))
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 24,style:.continuous))
            .overlay(RoundedRectangle(cornerRadius:24,style:.continuous).strokeBorder(.white.opacity(0.10)))
            .allowsHitTesting(false)
            .accessibilityLabel(L("Vorschau mit Beispieldaten"))
            Text(L("Vorschau mit Beispieldaten")).font(.sf(12,.medium)).foregroundStyle(Color.textSoft)
        }
    }
}
#endif

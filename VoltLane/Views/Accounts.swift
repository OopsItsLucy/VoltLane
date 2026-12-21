import SwiftUI

struct ConnectionPanel: View {
    @EnvironmentObject var g: Garage
    var body: some View {
        let v = g.vehicle
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Eyebrow(L("Datenquelle"), g.color)
                Spacer()
                StatusChip(name: g.linkTitle, color: g.nearLive ? .green : g.isDemo ? .orange : g.color)
            }
            Text(g.isDemo ? L("Dein Auto verbinden") : sourceName).font(.sf(23, .semibold)).tracking(-0.5)
            if g.isDemo {
                Hint(L("Die Demo zeigt Beispieldaten. Du kannst beide Konten unabhängig verbinden."))
            } else if g.isFleet {
                FetchLine()
                if !g.nearLive && v.connected && !g.status.isEmpty && !v.afterSubmission { Hint(g.status) }
            } else if !g.status.isEmpty { Hint(g.status)
            }
            if !g.authError.isEmpty { Hint(g.authError, "exclamationmark.triangle", .orange) }
            if g.waiting { StripeButton(L("Anmeldung abbrechen")) { g.cancelAuthentication() } }
            if !g.isDemo && !g.waiting {
                StripeButton(L("Zur Demo wechseln")) { g.enter(.demo) }.disabled(g.networkBusy)
            }
        }
        Hairline()
        #if os(iOS) && !LOCAL_VERIFICATION
        if g.isFleet && !g.statusOptions.owner.isEmpty {
            NearbySettings()
            Hairline()
            DisplaySettings()
            Hairline()
        }
        #endif
        TeslaConnection()
        Hairline()
        if g.isFleet && g.hasPair {
            PairSettings()
            Hairline()
        }
        if !g.nataEnabled {
            StartReport(quiet: true)
            Hairline()
        }
        if g.nataEnabled {
            VStack(alignment: .leading, spacing: 12) {
                Subhead(
                    "Not a Tesla App",
                    g.nataEnabled && !g.reports.needsLogin ? L("Verbunden") : L("Anmelden"))
                if let time = v.reportTime, !g.isDemo {
                    Hint(v.reportOrigin + " · " + timeLabel(time, includeDate: true), "clock")
                }
                if !g.reportsHint.isEmpty { Hint(g.reportsHint, "exclamationmark.triangle", .orange) }
                if g.nataEnabled {
                    Hint(
                        L(
                            "Dein Gerät prüft die beiden Fahrzeugseiten bei geöffneter App etwa alle fünf Minuten. Bei einer abgelaufenen Sitzung ist eine erneute Anmeldung nötig."
                        )
                    )
                    if let time = g.privateReport?.checked {
                        Hint(L("Direkter Abruf · ") + timeLabel(time, includeDate: true))
                    }
                    if g.isDemo || (g.isFleet && v.localReport == nil) {
                        Primary(L("Nur Fahrbericht anzeigen"), "chart.bar.xaxis") {
                            g.enter(.reportOnly, page: .journeys)
                        }
                    }
                    if let profile = g.privateReport?.profile {
                        Label(profile.name + " · #" + String(profile.number), systemImage: "car.side")
                            .font(.sf(15, .medium)).lineLimit(2)
                    }
                    if g.isFleet {
                        if v.localReport != nil {
                            StripeButton(L("Fahrbericht vom Auto trennen")) { g.linkReport(false) }
                                .disabled(g.readBusy || g.networkBusy)
                        } else if g.canLinkReport, let vin = g.fleetToken?.vin {
                            Hint(
                                L(
                                    "Vergleiche die Namen und die Endziffern. Verknüpfe den Bericht nur, wenn beide Konten dasselbe Auto zeigen."
                                ))
                            Primary(
                                L("Verknüpfen mit ") + g.carLabel + " · " + Fleet.shortVIN(vin), "link",
                                quiet: true
                            ) {
                                g.linkReport(true)
                            }
                        } else {
                            Hint(
                                L(
                                    "Der Bericht bleibt getrennt. Prüfe Fahrzeugname, ausgewähltes Auto und Kilometerstand."
                                ), "exclamationmark.triangle", .orange)
                        }
                    }
                    StripeButton(L("Fahrbericht aktualisieren")) { g.readPrivate(manual: true) }.disabled(
                        g.readBusy || g.reports.needsLogin || g.isDemo)
                    StripeButton(L("Lokale Berichtssitzung entfernen")) { g.overlay = .forget(.reportOnly) }
                }
                Primary(
                    L("Erneut anmelden"), "chart.xyaxis.line", quiet: true,
                    working: g.readBusy
                ) { g.startReportLogin() }.disabled(g.networkBusy)
            }
            Hairline()
        }
        if g.isFleet {
            VStack(alignment: .leading, spacing: 9) {
                Subhead(L("Auf diesem Gerät"))
                SwitchLine(
                    L("Letzten Stand merken"), Binding(get: { g.keepsStand }, set: { g.retainLast($0) }),
                    L(
                        "Akku, Reichweite, Kilometerstand, Temperaturen und Firmware im Schlüsselbund dieser Anmeldung."
                    )
                ).disabled(g.connecting || g.waiting)
                Hint(
                    L(
                        "Bei fehlender Verbindung zeigt die App bis zu sieben Tage alte Werte mit Zeitstempel an. Es werden weder Standorte noch Schlosszustände übernommen. Ausschalten löscht diese Kopie."
                    ),
                    "lock.shield")
            }
            Hairline()
        }
        LineItem("book", L("Hilfe & Anleitung"), detail: L("Erste Schritte, Tesla, Profile und Apple-Signatur")) {
            g.overlay = .manual
        }
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String
        LineItem("info.circle", L("Über VoltLane"), [version, build.map { "(\($0))" }].compactMap { $0 }.joined(separator: " ")) {
            g.overlay = .licenses
        }
    }
    var sourceName: String {
        switch g.vehicle.source {
        case .demo: return L("Lokale Vorschau")
        case .reportOnly: return "Not a Tesla App"
        case .tesla: return g.nearLive ? g.vehicleTitle : "Tesla Fleet API"
        }
    }
}

struct OverlayView: View {
    let item: Overlay
    @EnvironmentObject var g: Garage
    @Environment(\.dismiss) var dismiss
    var wide: Bool { item == .nata }
    var tall: Bool {
        if case .plan = item { return true }
        return item == .direct || item == .licenses || item == .keys || item == .manual
    }
    // Keep an unfinished wheel crop alive when rotation replaces the
    // compact studio with the split layout, or the Mac window is resized.
    @ViewBuilder var body: some View {
        switch item {
        case .wheelEditor: WheelWorkshop(original:g.wheelPreview).privacySensitive()
        case .designEditor: TeslaDesignPanel().privacySensitive()
        default: form
        }
    }
    private var form: some View {
        VStack(spacing: 0) {
            HStack {
                LaneMark(size: 26)
                Text(title).font(.sf(18, .semibold)).tracking(-0.4)
                Spacer()
                CircleTool("xmark", L("Schließen"), size: 36) { close() }.disabled(
                    g.approvalBusy || g.setupRunning || g.planSaving)
            }.padding(.horizontal, 21).padding(.vertical, 16)
            Hairline()
            if wide {
                LoginReport()
            } else {
                ScrollViewReader { reader in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 16) {
                            switch item {
                            case .command(let ref): CommandPrompt(ticket: ref.value)
                            case .connectCar(let id): ControlPreparationView(id: id)
                            case .direct:
                                if g.hasPersonalLogin { PersonalSignIn() } else { DirectForm() }
                            case .keys: DeviceKeys()
                            case .forget(let p): ConfirmDisconnect(provider: p)
                            case .cars: CarSheet()
                            case .licenses: AttributionPanel()
                            case .manual: ManualView()
                            case .plan(let spec): PlanEditor(spec: spec)
                            case .reset:
                                Text(L("Studio zurücksetzen?")).font(.sf(23, .semibold))
                                Hint(
                                    L(
                                        "Das aktive Design, die Spitznamen, die Schnellzugriffe, die Anzeige und die Preis- und Zieleinstellungen werden zurückgesetzt. Gespeicherte Looks und Anmeldungen bleiben erhalten."
                                    )
                                )
                                Primary(L("Standardeinstellungen verwenden"), "arrow.counterclockwise") {
                                    g.look = Look()
                                    g.camera(.studio)
                                    g.overlay = nil
                                }
                                Primary(L("Abbrechen"), quiet: true) { close() }
                            case .nata, .wheelEditor, .designEditor: EmptyView()
                            }
                        }.frame(maxWidth: .infinity, alignment: .leading).padding(24)
                            .id("form-start")
                    }.scrollBounceBehavior(.basedOnSize).scrollDismissesKeyboard(.interactively)
                        .onChange(of: g.setupState) { _, _ in reader.scrollTo("form-start", anchor: .top) }
                }
            }
        }.background(Color.panelBase.ignoresSafeArea())
            #if os(macOS)
        .frame(width: wide ? 830 : tall ? 515 : 465, height: wide ? 680 : tall ? 615 : height)
            #else
        .presentationDetents(wide || tall ? [.large] : [.fraction(0.66), .large])
        .presentationDragIndicator(.visible)
            #endif
            .interactiveDismissDisabled(g.waiting || g.approvalBusy || g.readBusy || g.setupRunning || g.planSaving)
            .privacySensitive()
            .onDisappear {
                if item == .nata { g.endReportLogin() }
                if item == .cars { g.cancelFleetSelection() }
                if case .command = item { g.authContext?.invalidate() }
                if case .connectCar(let id) = item { g.cancelPreparation(id) }
                if case .plan(let spec) = item, let job = g.preparation, job.editor == spec.id {
                    g.cancelPreparation(job.id)
                }
            }
    }
    var height: CGFloat {
        switch item {
        case .command(let ref): return ref.value.target == .plans ? 480 : ref.value.checkWord == nil ? 391 : 515
        case .cars: return 420
        case .connectCar: return 490
        default: return 366
        }
    }
    var title: String {
        switch item {
        case .command: return g.isDemo ? L("Demo · Simulation") : L("Fahrzeugaktion")
        case .direct: return L("Tesla direkt")
        case .connectCar: return L("Bedienen")
        case .keys: return L("Fahrzeugschlüssel")
        case .forget: return L("Abmelden")
        case .cars: return L("Fahrzeug auswählen")
        case .nata: return "Not a Tesla App"
        case .licenses: return L("Über VoltLane")
        case .manual: return L("Hilfe & Anleitung")
        case .wheelEditor: return L("Felgenstudio")
        case .designEditor: return L("Von Tesla übernehmen")
        case .plan(let spec):
            return spec.existing != nil
                ? L("Zeitplan bearbeiten") : spec.local != nil ? L("Vorlage bearbeiten") : L("Neuer Zeitplan")
        case .reset: return L("Mein Studio")
        }
    }
    func close() {
        if case .connectCar(let id) = item { g.cancelPreparation(id); return }
        if case .plan(let spec) = item, let job = g.preparation, job.editor == spec.id {
            g.cancelPreparation(job.id)
        }
        if case .command = item { g.cancelTicket() }
        if g.waiting { g.cancelAuthentication() }
        if item == .nata && g.readBusy {
            g.reports.stop()
            g.readBusy = false
        }
        if item == .cars { g.cancelFleetSelection() }
        g.overlay = nil
    }
}
struct CommandPrompt: View {
    let ticket: Ticket
    @EnvironmentObject var g: Garage
    @ViewState private var word = ""
    var body: some View {
        let confirmed =
            ticket.checkWord.map { word.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() == $0 } ?? true
        Eyebrow(
            g.isDemo ? L("Keine Verbindung zum Fahrzeug") : "Tesla · " + Fleet.shortVIN(ticket.car),
            g.isDemo ? Color.orange : g.color)
        Text(ticket.title + "?").font(.sf(25, .semibold)).tracking(-0.55).fixedSize(horizontal: false, vertical: true)
        if ticket.target == .software {
            Hint(ticket.explanation, "exclamationmark.triangle.fill", .orange)
        } else if !ticket.explanation.isEmpty { Hint(ticket.explanation) }
        if case .plan(let change) = ticket.request, !g.isDemo {
            PlanLocation(place: change.row.place)
        }
        if !g.isDemo && ticket.authenticate {
            Hint(L("Im nächsten Schritt bestätigst du die Aktion mit deiner Geräteentsperrung."), "lock.shield")
        }
        if let required = ticket.checkWord {
            Hint(L("Gib zur Bestätigung „{0}“ ein.", required), "hand.raised", .orange)
            TextField(L("Bestätigungswort"), text: $word).entryStyle()
        }
        if !g.approvalMessage.isEmpty { Hint(g.approvalMessage, "exclamationmark.triangle", .orange) }
        Primary(
            g.isDemo ? L("In der Demo ausführen") : ticket.target == .software ? L("Installation bestätigen") : L("Jetzt bestätigen"),
            g.isDemo ? "play.fill" : "checkmark.shield",
            working: g.approvalBusy
        ) {
            g.approve(ticket, word: word)
        }.disabled(!confirmed || g.inFlight)
        Primary(L("Abbrechen"), quiet: true) { g.cancelTicket() }.disabled(g.approvalBusy)
    }
}
struct LoginReport: View {
    @EnvironmentObject var g: Garage
    @ViewState private var name = ""
    @ViewState private var number = "1"
    @ViewState private var loaded = false

    var input: ReportProfile? { ReportProfile(name: name, number: Int(number) ?? 0) }
    var body: some View {
        if let pending = g.pendingProfile {
            ReportSignIn(profile: pending)
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 17) {
                    Image(systemName: "car.side").font(.sf(30, .medium)).foregroundStyle(g.color)
                    Text(L("Welches Auto ist deins?")).font(.sf(25, .semibold)).tracking(-0.65)
                    Hint(
                        L(
                            "Gib den Fahrzeugnamen genau so ein, wie er bei Not a Tesla App steht. Wir prüfen ihn auf beiden Berichtsseiten."
                        ))
                    Text(L("Fahrzeugname")).font(.sf(14, .semibold))
                    TextField(L("Name bei Not a Tesla App"), text: $name)
                        .autocorrectionDisabled().entryStyle().accessibilityIdentifier("report.name")
                    Text(L("Profilnummer")).font(.sf(14, .semibold))
                    TextField("1", text: $number)
                        #if os(iOS)
                    .keyboardType(.numberPad)
                        #endif
                        .onChange(of: number) { _, v in
                            number = String(v.filter { $0.isASCII && $0.isNumber }.prefix(4))
                        }
                        .entryStyle().accessibilityIdentifier("report.slot")
                    Hint(
                        L(
                            "Bei einem Auto ist es meist 1. Bei mehreren findest du die Nummer in der Webadresse direkt nach /vehicles/."
                        ))
                    Primary(L("Weiter zur Anmeldung"), "arrow.right") {
                        if let input { g.openReportProfile(input) }
                    }.disabled(input == nil || g.readBusy)
                    Hint(
                        L(
                            "Der inoffizielle Abruf prüft Fahrten und Software etwa alle fünf Minuten bei geöffneter App. Die Sitzung bleibt auf diesem Gerät."
                        ), "lock.shield")
                }.frame(maxWidth: 480, alignment: .leading).padding(24).frame(maxWidth: .infinity)
            }.scrollDismissesKeyboard(.interactively)
                .onAppear {
                    guard !loaded else { return }
                    loaded = true
                    name = g.privateReport?.profile?.name ?? (g.isFleet ? g.carLabel : "")
                    number = String(g.privateReport?.profile?.number ?? 1)
                }
        }
    }
}

struct ReportSignIn: View {
    let profile: ReportProfile
    @EnvironmentObject var g: Garage
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 9) {
                Image(systemName: "lock.fill").foregroundStyle(g.color)
                Text("www.notateslaapp.com").font(.sf(14, .medium))
                Spacer()
                Button {
                    g.openReportProfile(profile)
                } label: {
                    Image(systemName: "arrow.clockwise").frame(width: 38, height: 38)
                }.accessibilityLabel(L("Anmeldeseite neu öffnen")).disabled(g.readBusy)
            }.padding(.horizontal, 18)
            HStack {
                Text(profile.name + " · #" + String(profile.number)).font(.sf(14, .medium)).lineLimit(1)
                Spacer()
                Button(L("Profil ändern")) {
                    g.reports.endLogin()
                    g.pendingProfile = nil
                }.disabled(g.readBusy)
                    .font(.sf(14, .semibold)).foregroundStyle(g.color)
            }.padding(.horizontal, 18).padding(.bottom, 10)
            ReportBrowser(reader: g.reports).frame(maxWidth: .infinity, maxHeight: .infinity)
                .allowsHitTesting(!g.readBusy || g.reports.checkingInPlace)
            VStack(alignment: .leading, spacing: 9) {
                Hint(
                    g.loginHint, g.reportsHint.isEmpty ? "info.circle" : "exclamationmark.triangle",
                    g.reportsHint.isEmpty ? .textSoft : .orange)
                if g.readBusy {
                    ProgressView().progressViewStyle(.linear).tint(g.color)
                } else {
                    StripeButton(L("Bereits angemeldet? Jetzt prüfen")) { g.readPrivate(login: true, manual: true) }
                        .accessibilityIdentifier("report.verify")
                }
            }.frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 20).padding(.vertical, 12)
        }
    }
}

struct CarSheet: View {
    @EnvironmentObject var g: Garage
    var body: some View {
        Hint(
            L("Prüfe Modell und Endziffern der Fahrzeugnummer. Du bestimmst, wann die ersten Daten abgerufen werden.")
        )
        ForEach(g.cars) { car in
            LineItem("car.side", car.name, detail: car.subtitle) { g.chooseFleet(car) }
        }
    }
}
struct ConfirmDisconnect: View {
    var provider: Provider
    @EnvironmentObject var g: Garage
    var body: some View {
        Text(prompt).font(.sf(23, .semibold))
        Hint(detail)
        Primary(L("Abmelden"), "rectangle.portrait.and.arrow.right") { g.forget(provider) }
        Primary(L("Abbrechen"), quiet: true) { g.overlay = nil }
    }
    var prompt: String {
        switch provider {
        case .tesla: return L("Tesla lokal trennen?")
        default: return L("Lokale Berichtssitzung entfernen?")
        }
    }
    var detail: String {
        switch provider {
        case .tesla:
            return
                L(
                    "Die App löscht die lokale Anmeldung und den gespeicherten Fahrzeugstand. Den Fahrzeugschlüssel und die Freigabe bei Tesla verwaltest du getrennt."
                )
        default:
            return
                L(
                    "Die App entfernt die lokale Websitzung und die gespeicherte Zusammenfassung. Dein Konto beim Anbieter bleibt bestehen."
                )
        }
    }
}
struct AttributionPanel: View {
    @EnvironmentObject var g: Garage
    @ViewState private var showTerms = false
    var body: some View {
        HStack(spacing: 14) {
            LaneMark(size: 53)
            VStack(alignment: .leading, spacing: 4) {
                Text("VoltLane").font(.sf(25, .semibold))
                Hint(L("Version 1.9 · Alpha"))
            }
        }
        Hint(
            L(
                "Unabhängige private App für iPhone, iPad und Mac. Keine offizielle Tesla-App. Tesla und Not a Tesla App sind eigenständige Dienste."
            )
        )
        Subhead(L("Deine Daten"))
        Hint(
            L(
                "Fahrzeugdaten werden im Arbeitsspeicher verarbeitet. Der Schlüsselbund hält gewählte Anmeldungen, die letzte direkt geladene Zusammenfassung und auf Wunsch einen Offline-Stand. Die Website-Sitzung von Not a Tesla App liegt getrennt in WebKit. Zeitvorlagen und Erinnerungen bleiben auf dem jeweiligen Gerät. Der Standort eines Fahrzeugplans wird nur für die aktuelle Ansicht und die Bestätigung genutzt. Die App hat keine eigene Nutzungsanalyse."
            )
        )
        Hint(
            L(
                "Die App ruft ausschließlich die gewählten Dienste ab. Die Karte lädt beim Anzeigen Apple-Kartendaten. Das lokale Modell erhält nur Darstellungsparameter und Öffnungszustände."
            )
        )
        Subhead(L("Quellen & Lizenzen"))
        Link(
            L("Tesla Vehicle Command SDK · v0.4.1"),
            destination: URL(string: "https://github.com/teslamotors/vehicle-command")!
        ).foregroundStyle(g.color)
        StripeButton(showTerms ? L("Lizenzen ausblenden") : L("Lizenzen der Fahrzeugsteuerung")) {
            showTerms.toggle()
        }
        if showTerms, let url = Resources.url("SDK-Lizenzen", "txt"),
            let text = try? String(contentsOf: url, encoding: .utf8)
        {
            Text(text).font(.sf(12)).foregroundStyle(Color.textSoft).textSelection(.enabled).fixedSize(
                horizontal: false, vertical: true)
        }

        if let url = Resources.url("Lizenzen", "txt"), let license = try? String(contentsOf: url, encoding: .utf8) {
            Text(license).font(.sf(12)).lineSpacing(3).foregroundStyle(Color.textSoft).textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
/// A local copy of the bundled guide, read without a web view or network calls.
struct ManualSection: Identifiable {
    let id: Int
    let icon: String
    let title: String
    var rows: [String]
    static var all: [ManualSection] {
        guides[Strings.shared.active] ?? guides[.en] ?? guides[.de] ?? []
    }
    private static let guides: [AppLanguage: [ManualSection]] = {
        var result: [AppLanguage: [ManualSection]] = [:]
        for lang in AppLanguage.allCases where lang != .system {
            let sections = load(lang == .de ? "Anleitung" : "Guide-" + lang.rawValue)
            if !sections.isEmpty { result[lang] = sections }
        }
        return result
    }()
    private static func load(_ guide: String) -> [ManualSection] {
        guard let file = Resources.url(guide, "md"),
            let source = try? String(contentsOf: file, encoding: .utf8)
        else { return [] }
        var result = [ManualSection]()
        let icons = [
            "play.circle", "paintpalette", "chart.bar", "calendar.badge.clock", "calendar.badge.checkmark",
            "fan", "square.stack.3d.up", "car.side", "key", "globe", "person.crop.circle", "steeringwheel",
            "iphone.and.arrow.forward", "signature", "questionmark.circle",
        ]
        for line in source.split(whereSeparator: \.isNewline) {
            let text = String(line).trimmingCharacters(in: .whitespaces)
            if text.hasPrefix("## ") || text.hasPrefix("### ") {
                let title = String(text.drop(while: { $0 == "#" || $0 == " " }))
                let index = result.count
                result.append(
                    ManualSection(
                        id: index, icon: index < icons.count ? icons[index] : "book", title: title, rows: []))
            } else if !text.isEmpty && !text.hasPrefix("| ---") && !result.isEmpty {
                result[result.count - 1].rows.append(text)
            }
        }
        return result
    }
    func matches(_ query: String) -> Bool {
        query.isEmpty || title.localizedStandardContains(query)
            || rows.contains { $0.localizedStandardContains(query) }
    }
}

private struct ManualView: View {
    @EnvironmentObject var g: Garage
    @ViewState private var chosen: Int?
    @ViewState private var search = ""
    var query: String { search.trimmingCharacters(in: .whitespacesAndNewlines) }
    var body: some View {
        let sections = ManualSection.all.filter { $0.matches(query) }
        VStack(alignment: .leading, spacing: 15) {
            Eyebrow(L("VoltLane · Offline verfügbar"), g.color)
            Text(L("Was möchtest du wissen?")).font(.sf(23, .semibold)).tracking(-0.45)
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass").foregroundStyle(Color.textSoft)
                TextField(L("z. B. Abfahrt, Domain, FSD"), text: $search)
                    .textFieldStyle(.plain).font(.sf(15)).disableAutocorrection(true)
                    .onChange(of: search) { _, _ in chosen = nil }
                if !search.isEmpty {
                    Button {
                        search = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(Color.textSoft)
                    }
                    .buttonStyle(.plain).accessibilityLabel(L("Suche löschen"))
                }
            }.padding(.horizontal, 13).frame(minHeight: 46).background(
                Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 14))
            if sections.isEmpty {
                Hint(
                    L("Dazu habe ich keinen Abschnitt gefunden. Probiere einen kürzeren Suchbegriff."),
                    "magnifyingglass"
                )
            }
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(sections) { section in
                    let expanded = chosen == section.id
                    Button {
                        chosen = expanded ? nil : section.id
                    } label: {
                        HStack(spacing: 13) {
                            Image(systemName: section.icon).font(.sf(16, .medium)).frame(width: 22).foregroundStyle(
                                g.color)
                            Text(section.title).font(.sf(15, .semibold)).multilineTextAlignment(.leading)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 0)
                            Image(systemName: expanded ? "chevron.up" : "chevron.down").font(.sf(12, .medium))
                                .foregroundStyle(Color.textSoft)
                        }.padding(.vertical, 15).frame(minHeight: 52).contentShape(Rectangle())
                    }.buttonStyle(SpringPress()).accessibilityValue(expanded ? L("Geöffnet") : L("Geschlossen"))
                    if expanded {
                        VStack(alignment: .leading, spacing: 13) {
                            ForEach(section.rows.indices, id: \.self) { idx in
                                manualRow(section.rows[idx])
                            }
                        }.padding(.bottom, 19)
                    }
                    Hairline()
                }
            }
        }
    }
    private func inline(_ text: String) -> Text {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        let line = (try? AttributedString(markdown: text, options: options)) ?? AttributedString(text)
        return Text(line)
    }
    @ViewBuilder private func manualRow(_ row: String) -> some View {
        if row.hasPrefix("|") {
            let parts = row.split(separator: "|").map { String($0).trimmingCharacters(in: .whitespaces) }
            if parts.count == 2 {
                VStack(alignment: .leading, spacing: 5) {
                    inline(parts[0]).font(.sf(14, .semibold)).foregroundStyle(g.color)
                    inline(parts[1]).font(.sf(14)).foregroundStyle(Color.white.opacity(0.85)).lineSpacing(3)
                }.fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
            }
        } else {
            let line = row.hasPrefix("* ") ? "• " + String(row.dropFirst(2)) : row
            inline(line).font(.sf(14)).foregroundStyle(Color.white.opacity(0.86)).lineSpacing(4)
                .fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
        }
    }
}

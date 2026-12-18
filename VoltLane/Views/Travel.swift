import SwiftUI
import UniformTypeIdentifiers

extension Telemetry {
    func lastDays(_ n: Int, from now: Date = Date()) -> [PlotDay] {
        (0..<n).reversed().compactMap { delta in
            guard let date = localCalendar.date(byAdding: .day, value: (-delta), to: now) else { return nil }
            return PlotDay(date: date, km: dayDistance(date))
        }
    }
}
struct DistanceBars: View {
    let entries: [PlotDay]
    @Binding var selection: String?
    var mini = false
    @EnvironmentObject var g: Garage
    @Environment(\.accessibilityReduceMotion) var motion
    var ceiling: Double { max(1, entries.compactMap(\.km).max() ?? 1) }
    var body: some View {
        let capped = ceiling
        let number = entries.count
        GeometryReader { geo in
            let height = max(1, geo.size.height - (mini ? 0 : 27))
            let width = geo.size.width / CGFloat(max(1, number))
            ZStack(alignment: .topLeading) {
                if !mini {
                    ForEach(0..<4, id: \.self) { i in
                        Rectangle().fill(.white.opacity(i == 3 ? 0.13 : 0.065)).frame(height: 1)
                            .offset(y: height * CGFloat(i) / 3)
                    }
                }
                HStack(alignment: .top, spacing: 0) {
                    ForEach(entries.indices, id: \.self) { i in
                        let day = entries[i]
                        let chosen = selection == nil ? i == number - 1 : selection == day.id
                        let scale = (day.km ?? 0) / capped
                        let ink =
                            day.km == nil ? Color.hint.opacity(0.42) : g.color.opacity(chosen ? 1 : mini ? 0.46 : 0.4)
                        VStack(spacing: 8) {
                            RoundedRectangle(cornerRadius: max(1, min(6, width * 0.28)), style: .continuous)
                                .fill(
                                    LinearGradient(
                                        colors: [ink, ink.opacity(chosen ? 0.56 : 0.63)], startPoint: .top,
                                        endPoint: .bottom)
                                )
                                .frame(
                                    width: max(2, min(25, width * (mini ? 0.56 : 0.65))),
                                    height: max(day.km == nil ? 1 : 3, scale * height)
                                )
                                .frame(height: height, alignment: .bottom)
                            if !mini {
                                Text(
                                    number == 7
                                        ? day.label
                                        : ((number < 20 && i % 2 == 0 && i < number-2)
                                            || (number > 20 && i % 5 == 1 && i < number-4)
                                            || i == number - 1 ? day.day : "")
                                )
                                .font(.sf(11, .medium)).foregroundStyle(chosen ? g.color : .textSoft)
                                .lineLimit(1).fixedSize().frame(width: width)
                            }
                        }.frame(width: width)
                            .accessibilityElement(children: .ignore).accessibilityLabel(shortDate(day.id))
                            .accessibilityValue(day.km == nil ? L("Keine Daten") : amount(day.km, "km", 1))
                            .accessibilityAddTraits(chosen ? .isSelected : [])
                            .accessibilityIdentifier("range.day." + day.id)
                            .accessibilityAction { selection = day.id }
                    }
                }.animation(motion || g.look.reduce ? nil : .snappy(duration: 0.26), value: entries)
            }.frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
                .contentShape(Rectangle())
                .gesture(
                    SpatialTapGesture().onEnded { event in
                        guard !mini, width > 0, number > 0 else { return }
                        let i = Int(floor(event.location.x / width))
                        selection = entries[max(0, min(i, number - 1))].id
                    }, including: mini ? .none : .all)
        }.allowsHitTesting(!mini).accessibilityHidden(mini)
    }
}
struct MileageCSV: FileDocument {
    static var readableContentTypes: [UTType] { [.commaSeparatedText] }
    var data: Data
    init(_ report: DriveReport?) {
        let rows = (report?.daily ?? []).sorted { $0.date < $1.date }.map {
            $0.date + ";" + String(format: "%.1f", $0.km).replacingOccurrences(of: ".", with: ",")
        }
        data = Data(("\u{FEFF}" + L("Datum;Kilometer") + "\r\n" + rows.joined(separator: "\r\n") + "\r\n").utf8)
    }
    init(configuration: ReadConfiguration) throws { data = configuration.file.regularFileContents ?? Data() }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}
struct JourneysPanel: View {
    @EnvironmentObject var g: Garage
    @ViewState private var count = 0
    @ViewState private var visibleIDs = [Int:String]()
    private func visible(for span: Int) -> Binding<String?> {
        Binding(get: { visibleIDs[span] }, set: { visibleIDs[span] = $0 })
    }
    @ViewState private var export = false
    var body: some View {
        let v = g.visibleCar
        let year = String(dayID(g.lastClock).prefix(4))
        VStack(alignment: .leading, spacing: 9) {
            Eyebrow(L("Kilometerstand"), g.color)
            Text(amount(v.odometer, "km", 1)).font(.numerals(37, .medium)).tracking(-1).lineLimit(1)
                .minimumScaleFactor(0.74)
            if let t = v[.odometer]?.updated, t != .distantPast && !v.isDemo {
                Hint(L("Fahrzeug · ") + timeLabel(t, includeDate: true))
            }
        }
        if let report = v.report {
            Hairline()
            VStack(alignment: .leading, spacing: 15) {
                Subhead(L("Tagesstrecken"))
                Choices(
                    labels: [L("Woche"), L("7 T"), L("14 T"), L("30 T")],
                    selected: [0, 7, 14, 30].firstIndex(of: count) ?? 0
                ) { i in
                    count = [0, 7, 14, 30][i]
                }.accessibilityElement(children: .contain).accessibilityLabel(L("Zeitraum in Tagen"))
                WeekBrowser(history: MileageWeeks(v, now: g.lastClock, days: count), visible: visible(for:count))
                    .id(count)
            }
            Hairline()
            VStack(alignment: .leading, spacing: 14) {
                Subhead(L("Dein Jahr"), year)
                Figures(
                    [
                        (L("Gefahren"), amount(v.yearDistance, "km", 1)),
                        (L("Prognose"), amount(v.currentYear?.forecast, "km")),
                    ], large: true)
                if let km = v.yearDistance {
                    let goal = g.look.kilometreGoal
                    let percent = 100 * km / goal
                    Track(current: km / goal, limit: v.currentYear.map { $0.forecast / goal }, size: 8)
                    HStack {
                        Text(L("Jahresziel ") + amount(goal, "km")).foregroundStyle(Color.textSoft)
                        Spacer()
                        Text(amount(percent, "%")).foregroundStyle(g.color)
                    }.font(.sf(14, .medium))
                    if let estimate = v.currentYear?.forecast {
                        let diff = estimate - goal
                        Hint(
                            diff == 0
                                ? L("Die Prognose liegt genau auf deinem Ziel.")
                                : (diff > 0
                                    ? L("Prognose liegt {0} über deinem Ziel.", amount(abs(diff), "km"))
                                    : L("Prognose liegt {0} unter deinem Ziel.", amount(abs(diff), "km"))))
                    }
                } else {
                    Hint(L("Für dieses Kalenderjahr fehlt der Bericht."))
                }
                if let odo = v.km(.odometer), (1...3000).contains(odo - report.odometer), v.yearDistance != nil {
                    Hint(
                        L(
                            "Zum Jahreswert wurden seit dem letzten Bericht {0} addiert. Die Prognose stammt direkt aus dem Bericht.",
                            amount(floor(odo - report.odometer), "km")))
                }
                StripeButton(L("Jahresziel anpassen")) { g.go(.personalize, inspector: 2) }
            }
            Hairline()
            ReportFoot()
            Primary(L("Tagesstrecken exportieren"), "square.and.arrow.up", quiet: true) { export = true }
                .fileExporter(
                    isPresented: $export, document: MileageCSV(report), contentType: .commaSeparatedText,
                    defaultFilename: (v.isDemo ? "Demo-" : "") + "VoltLane-" + report.date + ".csv"
                ) { result in
                    switch result {
                    case .success: g.announce(L("CSV gespeichert."), "checkmark")
                    case .failure: g.announce(L("Export abgebrochen oder nicht möglich."))
                    }
                }
            Hint(L("Die CSV enthält nur Datum und Kilometer aus dem Fahrbericht."))
        } else {
            NoReport()
        }
    }
}
struct ReportFoot: View {
    @EnvironmentObject var g: Garage
    var body: some View {
        let v = g.visibleCar
        VStack(alignment: .leading, spacing: 7) {
            Hint(v.reportOrigin, "chart.xyaxis.line")
            if !v.isDemo {
                Hint(L("Letzter Abruf · ") + timeLabel(v.reportTime, includeDate: true))
                if let warning = v.reportWarning { Hint(warning, "clock.badge.exclamationmark", .orange) }
                if !g.reportsHint.isEmpty && g.nataEnabled {
                    Hint(g.reportsHint, "exclamationmark.triangle", .orange)
                }
            }
        }
    }
}
struct NoReport: View {
    @EnvironmentObject var g: Garage
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Subhead(L("Fahrbericht fehlt"))
            Hint(
                L("Verbinde Not a Tesla App für Tagesstrecken, Jahresprognose und die Versionshistorie.")
            )
            if !g.reportsHint.isEmpty { Hint(g.reportsHint, "exclamationmark.triangle", .orange) }
            Primary(L("Verbindungen öffnen"), "link", quiet: true) { g.go(.connections) }
        }
    }
}
struct SoftwarePanel: View {
    @EnvironmentObject var g: Garage
    var body: some View {
        let v = g.visibleCar
        let observed = g.currentPulse ? g.firmwarePulse.latest.flatMap { Date().timeIntervalSince($0.time) < 86400 ? $0 : nil } : nil
        let current = observed?.installed ?? v.firmware ?? "–"
        let offered = versionString(v[.software]?.attributes["latest_version"], firmware: true)
        VStack(alignment: .leading, spacing: 9) {
            if let observed, observed.visible {
                HStack(spacing:16) {
                    VStack(alignment:.leading,spacing:6) {
                        Text(observed.headline).font(.sf(16,.semibold)).foregroundStyle(g.color)
                            .accessibilityIdentifier("release.status")
                        if let version = observed.version {
                            Text(version).font(.numerals(33,.medium)).tracking(-0.9)
                                .minimumScaleFactor(0.6).lineLimit(1)
                        }
                        Text(observed.datedSource).font(.sf(13,.medium)).monospacedDigit().foregroundStyle(Color.textSoft)
                    }
                    Spacer(minLength:0)
                    ReleaseGauge(reading:observed,expanded:true).padding(4)
                }
                if current != observed.version && current != "–" {
                    HStack(spacing:8) {
                        Text(L("Installierte Software"))
                        Spacer(minLength:2)
                        Text(current).monospacedDigit()
                    }.font(.sf(14,.medium)).foregroundStyle(Color.textSoft).padding(.top,7)
                }
            } else {
                Eyebrow(L("Installierte Software"), g.color)
                Text(current).font(.numerals(34, .medium)).tracking(-0.9).minimumScaleFactor(0.7).lineLimit(1)
                if let observed {
                    Text(observed.headline).font(.sf(16,.semibold)).foregroundStyle(Color.textSoft)
                        .accessibilityIdentifier("release.status")
                    Text(observed.datedSource).font(.sf(13,.medium)).monospacedDigit().foregroundStyle(Color.textSoft)
                } else {
                    Hint(v.updateLabel, v.flag(.software) == true ? "arrow.down.circle.fill" : "clock",
                         v.flag(.software) == true ? g.color : .textSoft)
                    if let new = offered, new != current, v.flag(.software) == true, v.available && !v.snapshotOnly {
                        LineItem("arrow.down.circle", L("Für dein Auto"), new, accent: true)
                        Hint(L("Starte die Installation direkt im Fahrzeug oder in der Tesla-App."))
                    }
                }
            }
        }
        if g.isFleet {
            InstallationActions(observed:observed)
            Hairline()
            ReleaseSettings()
        }
        Hairline()
        VStack(alignment: .leading, spacing: 5) {
            Subhead(L("Fahrassistenz"))
            LineItem("steeringwheel", "FSD", v.fsd ?? L("Nicht gemeldet"))
            if v.fsd == nil {
                Hint(
                    L(
                        "Für diese Firmware ist keine FSD-Version bestätigt. Eine frühere Version gehört zum damaligen Softwarestand."
                    )
                )
            } else {
                Hint(L("Der Eintrag stammt aus der Versionshistorie. Er belegt keine Freischaltung im Fahrzeug."))
            }
        }
        Hairline()
        if let report = v.report {
            VStack(alignment: .leading, spacing: 12) {
                Subhead(L("Installationsverlauf"))
                ForEach(report.releases) { release in
                    HStack(alignment: .center, spacing: 13) {
                        Circle().fill(release.firmware == current ? g.color : Color.hint.opacity(0.6)).frame(
                            width: 8, height: 8)
                        VStack(alignment: .leading, spacing: 5) {
                            Text(release.firmware).font(.numerals(16, .medium))
                            Text(shortDate(release.date)).font(.sf(12)).foregroundStyle(Color.textSoft)
                        }
                        Spacer(minLength: 0)
                        if !release.fsd.isEmpty {
                            Text("FSD " + release.fsd).font(.sf(13, .medium)).foregroundStyle(Color.textSoft)
                        }
                    }.padding(.vertical, 4)
                }
                if report.firmware != current {
                    Hint(
                        L(
                            "Der Bericht enthält einen anderen Stand als das Fahrzeug. Oben steht die Fahrzeugmeldung."
                        ),
                        "info.circle")
                }
            }
            ReportFoot()
        } else {
            NoReport()
        }
        Link(destination: URL(string: "https://www.notateslaapp.com/software-updates/history/")!) {
            Label(L("Öffentliche Versionshinweise"), systemImage: "arrow.up.right.square").font(.sf(14, .semibold))
                .foregroundStyle(g.color).frame(minHeight: 38)
        }
        Hint(
            L(
                "Eine öffentliche Veröffentlichung sagt noch nichts darüber aus, ob dein Auto das Update bereits bekommt."
            )
        )
    }
}

import SwiftUI

struct Details: View {
    let compact: Bool
    @EnvironmentObject var g: Garage
    @Environment(\.accessibilityReduceMotion) var motion
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            if g.reportMode && g.page.needsCar {
                ReportAccess()
            } else {
                if g.page == .overview, let release = g.releaseBanner {
                    ReleaseRibbon(reading:release)
                }
                if g.inlineConnection && g.page != .climate {
                    FetchLine()
                }
                switch g.page {
                case .overview: Overview(compact: compact)
                case .control: ControlPanel()
                case .climate: ClimatePanel()
                case .energy: EnergyPanel()
                case .journeys: JourneysPanel()
                case .safety: SafetyPanel()
                case .media: MediaPanel()
                case .software: SoftwarePanel()
                case .personalize: PersonalPanel()
                case .connections: ConnectionPanel()
                case .planner: PlannerPanel()
                }
            }
        }.frame(maxWidth: .infinity, alignment: .leading).id(g.page)
    }
}
extension Telemetry {
    func binary(_ k: Entity, _ yes: String = L("An"), _ no: String = L("Aus")) -> String {
        guard let enabled = flag(k) else { return "–" }
        return enabled ? yes : no
    }
    var readiness: String {
        if isDemo { return L("Demomodus") }
        guard connected else { return L("Offline") }
        if snapshotOnly || (!isFresh && !recentSleep) { return L("Letzter Stand") }
        return binary(.online, L("Online"), L("Ruhemodus"))
    }
    var chargeFinish: String? {
        guard charging, let eta = timestamp(text(.eta)), eta.timeIntervalSinceNow > 0 else { return nil }
        return timeLabel(eta)
    }
    var estimatedCostEnergy: Double? {
        guard let n = val(.energy), n >= 0 else { return nil }
        return self[.energy]?.unit == "wh" ? n / 1000 : n
    }
    var climateTarget: String {
        if let n = adjuster(.climate) { return amount(n.value, n.unit, 1) }
        return "–"
    }
    var openCount: Int? {
        let keys: [Entity] = [.doorFL, .doorFR, .doorRL, .doorRR, .winFL, .winFR, .winRL, .winRR, .trunk, .frunk]
        let n = keys.filter { flag($0) == true }.count
        return n > 0 || keys.allSatisfy { flag($0) != nil } ? n : nil
    }
    var accessLabel: String {
        guard let n = openCount else { return binary(.locked, L("Verriegelt"), L("Entriegelt")) }
        if n > 0 { return L("{0} offen", n) }
        return L("Alles geschlossen")
    }
    var reportOrigin: String {
        if isDemo { return L("Demo · Beispieldaten") }
        return L("Not a Tesla App · Direkt")
    }
    var reportWarning: String? {
        if isDemo || report == nil { return nil }
        if let time = reportTime, Date().timeIntervalSince(time) > 720 {
            return L("Der Bericht ist älter als zwölf Minuten.")
        }
        return nil
    }
}
struct Overview: View {
    let compact: Bool
    @EnvironmentObject var g: Garage
    var items: [Deck] { g.vehicle.source == .reportOnly ? [.journeys, .software, .links] : g.look.dashboard }
    var body: some View {
        let v = g.visibleCar
        VStack(alignment: .leading, spacing: 19) {
            if !items.contains(.charge), g.lastCharge?.charging == true {
                ChargeSummary(big:false)
            }
            if v.pressureWarning {
                LineItem("exclamationmark.triangle", L("Reifendruck prüfen"), tint: .orange) {
                    g.go(.safety)
                    g.camera(.tires)
                }
            }
            if let count = v.openCount, count > 0 {
                LineItem("exclamationmark.circle", L("Türen, Fenster & Hauben"), v.accessLabel, tint: .orange) {
                    g.go(.control)
                }
            }
            ForEach(items) { element in
                if items.first != element { Hairline() }
                switch element {
                case .planner: PlanLink(kind: nil)
                case .charge:
                    ChargeSummary(big:false)
                case .climate:
                    Button {
                        g.go(.climate)
                    } label: {
                        HStack(spacing: 16) {
                            Image(systemName: "fan").font(.sf(27, .regular)).frame(width: 44, height: 44)
                                .foregroundStyle(v.flag(.climate) == true ? g.color : .textSoft)
                                .background(.white.opacity(0.055), in: Circle())
                            VStack(alignment: .leading, spacing: 5) {
                                Text(L("Innenraum")).font(.sf(16, .semibold))
                                Text(L("Außen ") + amount(v.degrees(.outside), "°C", 1)).font(.sf(13))
                                    .foregroundStyle(
                                        Color.textSoft)
                            }
                            Spacer(minLength: 2)
                            Text(amount(v.degrees(.inside), "°C", 1)).font(.numerals(21, .medium)).minimumScaleFactor(
                                0.76
                            ).lineLimit(1)
                            Image(systemName: "chevron.right").font(.sf(11, .semibold)).foregroundStyle(Color.hint)
                        }.contentShape(Rectangle())
                    }
                case .journeys:
                    Button {
                        g.go(.journeys)
                    } label: {
                        VStack(alignment: .leading, spacing: 13) {
                            HStack {
                                VStack(alignment: .leading, spacing: 7) {
                                    Eyebrow(L("Heute gefahren"))
                                    Text(amount(v.dayDistance(Date()), "km", 1)).font(.numerals(28, .medium))
                                        .tracking(-0.9)
                                }
                                Spacer()
                                if v.report != nil {
                                    DistanceBars(entries: v.lastDays(7), selection: .constant(nil), mini: true).frame(
                                        width: 114, height: 49)
                                }
                                Image(systemName: "chevron.right").font(.sf(11, .semibold)).foregroundStyle(
                                    Color.hint
                                ).padding(.leading, 4)
                            }
                            if let yearly = v.yearDistance {
                                HStack {
                                    Text(L("Dieses Jahr")).font(.sf(13)).foregroundStyle(Color.textSoft)
                                    Spacer()
                                    Text(amount(yearly, "km", 1)).font(.numerals(15, .medium))
                                }
                                Track(current: yearly / g.look.kilometreGoal, size: 4)
                            } else {
                                Hint(L("Fahrbericht verbinden"))
                            }
                        }.contentShape(Rectangle())
                    }
                case .software:
                    LineItem(
                        "cpu", L("Software"), g.releaseBanner?.installed ?? v.firmware ?? "–", detail: g.releaseBanner?.headline ?? v.updateLabel,
                        accent: v.flag(.software) == true
                    ) { g.go(.software) }
                case .links:
                    VStack(spacing: 0) {
                        if v.source == .reportOnly {
                            PlanLink(kind: nil)
                            LineItem("link", L("Fahrzeug verbinden")) { g.go(.connections) }
                        } else {
                            LineItem(Module.control.icon, Module.control.title, v.accessLabel) { g.go(.control) }
                            LineItem(
                                "shield.lefthalf.filled", L("Sicherheit"),
                                v.binary(.sentry, L("Wächter an"), L("Wächter aus"))
                            ) { g.go(.safety) }
                            LineItem("map", L("Standort & Medien")) { g.go(.media) }
                        }
                        if compact { LineItem("paintpalette", L("Mein Studio")) { g.go(.personalize) } }
                    }
                }
            }
            HStack {
                Hint(L("Kilometerstand"))
                Spacer()
                Text(amount(v.odometer, "km", 1)).font(.numerals(14)).foregroundStyle(Color.textSoft)
            }
            if compact {
                if g.isDemo {
                    Primary(L("Mit deinem Auto verbinden"), "link", quiet: true) { g.go(.connections) }
                } else {
                    Hint(v.dataLabel, "clock")
                }
            }
        }
    }
}
struct ReportAccess: View {
    @EnvironmentObject var g: Garage
    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            Eyebrow(L("Tesla-Zugang"), g.color)
            Text(g.page.explanation).font(.sf(23, .semibold)).tracking(-0.65)
            Hint(
                L(
                    "Dein Fahrbericht enthält Strecken und Software. Für diese Ansicht benötigt VoltLane eine direkte Verbindung zum Fahrzeug."
                )
            )
            if g.fleetSaved {
                Primary(L("Zum verbundenen Tesla"), "car.side") { g.enter(.tesla, page: g.page) }
            } else {
                Primary(g.setupButton, "link") { g.beginSetup() }
            }
            if g.page == .energy || g.page == .climate {
                PlanLink(kind: g.page == .energy ? .charging : .departure)
            }
            StripeButton(L("Zurück zu den Fahrten")) { g.go(.journeys) }
        }.disabled(g.networkBusy)
    }
}

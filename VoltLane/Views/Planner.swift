import SwiftUI

// A small illustration, not a local weather or sunrise forecast.
struct Daylight: View {
    var minute: Int
    var accent: Color
    var body: some View {
        let night = minute < 360 || minute >= 1180
        let warm = !night && (minute < 540 || minute > 1000)
        let tint = night ? Color(hex: "ACBAFF") : warm ? Color(hex: "FFC590") : accent
        Canvas { context, size in
            let w = size.width
            let h = size.height
            let x = w * 0.79
            let y = h * 0.42
            let sky = night ? Color(hex: "152043") : warm ? Color(hex: "413448") : Color(hex: "143744")
            let bounds = CGRect(origin: .zero, size: size)
            context.fill(
                Path(bounds),
                with: .linearGradient(
                    Gradient(colors: [Color(hex: "101826"), sky]), startPoint: .zero, endPoint: CGPoint(x: w, y: h)))
            context.fill(
                Path(bounds),
                with: .radialGradient(
                    Gradient(colors: [tint.opacity(0.65), tint.opacity(0.15), .clear]), center: CGPoint(x: x, y: y),
                    startRadius: 2, endRadius: h * 0.83))
            let r = min(23, h * 0.15)
            for i in [51.0, 66.0, 82.0] {
                context.stroke(
                    Path(ellipseIn: CGRect(x: x - i, y: y - i, width: i * 2, height: i * 2)),
                    with: .color(tint.opacity(0.12)), lineWidth: 0.8)
            }
            context.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)), with: .color(tint))
            if night {
                context.fill(
                    Path(ellipseIn: CGRect(x: x - r + 10, y: y - r - 7, width: r * 1.78, height: r * 1.78)),
                    with: .color(Color(hex: "354366")))
                for i in 1...23 {
                    let px = w * 0.58 + CGFloat((i * 37) % 109) / 110 * w * 0.42
                    let py = 8 + CGFloat((i * 61) % 103) / 182 * h
                    if hypot(px - x, py - y) > r + 6 {
                        context.fill(
                            Path(ellipseIn: CGRect(x: px, y: py, width: 1.55, height: 1.55)),
                            with: .color(.white.opacity(0.65)))
                    }
                }
            }
            for i in 0...2 {
                var hill = Path()
                hill.move(to: CGPoint(x: 0, y: h))
                let row = CGFloat(i)
                for j in 0...78 {
                    let f = CGFloat(j) / 78
                    let a = sin(f * 10 + row * 3) * 0.064 + cos(f * 26 + row) * 0.033 + sin(f * 53) * 0.009
                    hill.addLine(to: CGPoint(x: w * f, y: h * (0.596 + row * 0.129 + a - 0.09 * f)))
                }
                hill.addLine(to: CGPoint(x: w, y: h))
                hill.closeSubpath()
                let base = [Color(hex: "354055"), Color(hex: "1B2C40"), Color(hex: "101D2C")][i]
                context.fill(hill, with: .color(base.opacity(i == 0 ? 0.64 : 0.9)))
            }
            context.fill(
                Path(bounds),
                with: .linearGradient(
                    Gradient(colors: [Color(hex: "101925").opacity(0.98), Color(hex: "101925").opacity(0.74), .clear]
                    ),
                    startPoint: CGPoint(x: w * 0.02, y: 0), endPoint: CGPoint(x: w * 0.78, y: 0)))
        }.allowsHitTesting(false).accessibilityHidden(true)
    }
}

struct PlanBanner: View {
    @EnvironmentObject var g: Garage
    let plan: Routine
    var label: String
    var subtitle: String
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 7) {
                Image(systemName: plan.kind.icon).font(.sf(13, .semibold))
                Text(label).font(.sf(13, .semibold))
            }.foregroundStyle(g.color)
            Text(Routine.wall(plan.clock)).font(.numerals(46, .medium)).lineLimit(1).minimumScaleFactor(0.65)
                .tracking(-1.3).contentTransition(
                    .numericText())
            Text(subtitle).font(.sf(14, .medium)).foregroundStyle(Color(hex: "E3EDF8")).lineLimit(2)
                .minimumScaleFactor(0.83)
        }.padding(.horizontal, 20).padding(.vertical, 19).frame(maxWidth: .infinity, alignment: .leading)
            .background { Daylight(minute: plan.clock, accent: g.color) }
            .clipShape(RoundedRectangle(cornerRadius: 23, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 23, style: .continuous).strokeBorder(.white.opacity(0.095)))
            .accessibilityElement(children: .combine)
    }
}

struct PlanLink: View {
    let kind: RoutineKind?
    @EnvironmentObject var g: Garage
    var body: some View {
        let choice = nextItem
        let description =
            choice.map { value -> String in
                let when = value.nextText(after: g.lastClock)
                return (g.isDemo ? L("Demo · ") : "") + when + " · " + value.times
            } ?? (kind == .charging ? L("Ladefenster einrichten") : L("Vorklimatisierung planen"))
        Button {
            g.go(.planner)
        } label: {
            HStack(spacing: 13) {
                Image(systemName: choice?.kind.icon ?? "calendar.badge.clock").font(.sf(20, .medium))
                    .foregroundStyle(g.color).frame(width: 42, height: 42).background(
                        g.color.opacity(0.11), in: Circle())
                VStack(alignment: .leading, spacing: 4) {
                    Text(
                        choice?.kind == .charging
                            ? L("Geplantes Laden") : choice != nil ? L("Nächste Abfahrt") : L("Zeitpläne")
                    )
                    .font(.sf(16, .semibold))
                    Text(description).font(.sf(13, .medium)).foregroundStyle(Color.textSoft)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.sf(12, .medium)).foregroundStyle(Color.hint)
            }.frame(minHeight: 49).contentShape(Rectangle())
        }.buttonStyle(SpringPress())
    }
    private var nextItem: Routine? { g.vehicle.nextNearbyPlan(kind, at: g.lastClock)?.timing }
}

struct PlanLocation: View {
    let place: PlanPlace
    @EnvironmentObject var g: Garage
    @Environment(\.scenePhase) private var phase
    @ViewState private var reveal = false
    var body: some View {
        let visible = !g.look.hideLocation || reveal
        let label =
            g.vehicle.vehiclePlace?.nearby(place) == true ? L("Am Standort des Autos") : L("Gespeicherter Standort")
        HStack(spacing: 8) {
            Image(systemName: "mappin.circle").font(.sf(18)).foregroundStyle(g.color)
            VStack(alignment: .leading, spacing: 4) {
                Text(label).font(.sf(14, .medium))
                Text(visible ? place.display : L("Koordinaten verdeckt"))
                    .font(.sf(13)).foregroundStyle(Color.textSoft).privacySensitive()
            }
            Spacer(minLength: 0)
            if g.look.hideLocation {
                CircleTool(
                    reveal ? "eye.slash" : "eye", reveal ? L("Standort verdecken") : L("Koordinaten anzeigen"),
                    size: 39
                ) { reveal.toggle() }
            }
        }
        .onChange(of: phase) { _, value in if value != .active { reveal = false } }
    }
}

struct PlannerPanel: View {
    @EnvironmentObject var g: Garage
    private var live: Bool { g.isDemo || g.isFleet && g.vehicle.isFresh && !g.vehicle.afterSubmission }
    var body: some View {
        let book = g.vehicle.plans
        VStack(alignment: .leading, spacing: 19) {
            if live, let next = g.vehicle.nextNearbyPlan(nil, at: g.lastClock) {
                let t = next.timing
                Button {
                    g.editPlan(t, existing: next)
                } label: {
                    PlanBanner(
                        plan: t,
                        label: (g.isDemo ? L("Demo · ") : "")
                            + (t.kind == .departure
                                ? L("Nächste Abfahrt") : t.first == nil ? L("Ladeende") : L("Ladebeginn")),
                        subtitle: t.nextText(after: g.lastClock) + " · " + t.dayNames)
                }.buttonStyle(SpringPress())
            } else {
                Text(book?.items.isEmpty == false ? L("Deine Zeitpläne") : L("Wann willst du los?")).font(
                    .sf(28, .semibold)
                ).tracking(-0.9)
                Hint(
                    L(
                        "Lege deine Abfahrtszeit fest. Das Auto entscheidet selbst, wann es mit dem Vorheizen oder Kühlen beginnt."
                    )
                )
            }
            HStack(spacing: 9) {
                add(.morning, L("Abfahrt"))
                add(.night, L("Ladezeit"))
            }
            if let result = g.planResult, result.applies(to: g.vehicle) {
                VStack(alignment: .leading, spacing: 7) {
                    let state = result.verified ? L("Im Tesla bestätigt") :
                        (g.approvalBusy ? L("Prüfe Fahrzeugstand …") : L("Plan nicht bestätigt"))
                    Label(state, systemImage: result.verified ? "checkmark.circle.fill" : "clock")
                        .font(.sf(16, .semibold)).foregroundStyle(result.verified ? g.color : .orange)
                    Text(result.change + " · " + result.timing.times + " · " + result.timing.dayNames)
                        .font(.sf(14, .medium))
                    if let detail = result.climate {
                        Text(detail).font(.sf(14)).foregroundStyle(result.warning ? .orange : Color.textSoft)
                    }
                    if let date = result.checked {
                        Text(date, format: .dateTime.day().month().hour().minute())
                            .font(.sf(12)).foregroundStyle(Color.textSoft)
                    }
                }.frame(maxWidth: .infinity, alignment: .leading).padding(15)
                    .background(g.color.opacity(0.06), in: RoundedRectangle(cornerRadius: 18))
                    .privacySensitive()
            }
            if g.isDemo {
                Hint(
                    L(
                        "Du probierst Pläne im Modell aus. Vorlagen und optionale Erinnerungen bleiben auf diesem Gerät."
                    ),
                    "play.circle")
            } else if !g.isFleet {
                LineItem(
                    "car.side", L("Tesla verbinden"), detail: L("Für die automatische Ausführung durch dein Auto."),
                    accent: true
                ) {
                    g.go(.connections)
                }
            } else {
                vehicleAccess
            }
            if let book, !book.items.isEmpty {
                Hairline()
                Subhead(g.isDemo ? L("Im Demoauto") : L("Im Auto"), live ? L("Ortszeit am Auto") : L("Letzter Abruf"))
                ForEach(book.items.sorted { $0.timing.clock < $1.timing.clock }) { row in
                    rowView(
                        row.timing, subtitle: row.timing.enabled ? row.timing.dayNames : L("Pausiert"),
                        hint: placeLabel(row)
                    ) { g.editPlan(row.timing, existing: row) }
                }
            } else if live, book != nil {
                Hint(L("Für die geladenen Kategorien sind keine Pläne hinterlegt."), "calendar")
            }
            Hairline()
            Subhead(L("Meine Vorlagen"), L("Lokal"))
            if !g.localPlans.isEmpty {
                Hint(L("Eine Vorlage startet weder Klima noch Laden."), "doc")
            }
            if g.localPlans.isEmpty {
                Hint(
                    L(
                        "Über „Abfahrt“ oder „Ladezeit“ kannst du dir eine Vorlage speichern. Dafür brauchst du keine Anmeldung."
                    )
                )
            }
            ForEach(g.localPlans) { item in
                let bell = item.hasReminder(at: g.lastClock)
                rowView(
                    item.timing, subtitle: item.timing.dayNames,
                    hint: bell
                        ? L("Erinnerung · ") + (item.lead == 0 ? L("pünktlich") : L("{0} Min. vorher", item.lead))
                        : (item.remind ? L("Erinnerung abgelaufen") : L("Nur Vorlage")), bell: bell
                ) {
                    g.editPlan(item.timing, local: item)
                }
            }
        }
        .disabled(g.planSaving)
    }
    private func placeLabel(_ row: VehicleRoutine) -> String {
        if g.isDemo { return L("Beispielstandort") }
        if let place = g.vehicle.vehiclePlace, place.nearby(row.place) { return L("Am Standort des Autos") }
        return g.look.hideLocation ? L("Gespeicherter Ort") : row.place.display
    }
    private func add(_ timing: Routine, _ label: String) -> some View {
        Button {
            g.editPlan(timing)
        } label: {
            HStack(spacing: 7) {
                Image(systemName: "plus").font(.sf(14, .semibold))
                Text(label).font(.sf(15, .semibold)).minimumScaleFactor(0.8).lineLimit(1)
            }.foregroundStyle(g.color).frame(maxWidth: .infinity, minHeight: 47)
                .background(g.color.opacity(0.105), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }.disabled(g.networkBusy)
    }
    private func rowView(
        _ timing: Routine, subtitle: String, hint: String, bell: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 13) {
                Image(systemName: timing.kind.icon).font(.sf(20)).foregroundStyle(
                    timing.enabled ? g.color : .textSoft
                )
                .frame(width: 30)
                VStack(alignment: .leading, spacing: 5) {
                    Text(timing.actionText).font(.sf(17, .semibold)).lineLimit(2).minimumScaleFactor(0.82)
                    Text(subtitle).font(.sf(13, .medium)).foregroundStyle(Color.textSoft)
                    Label(hint, systemImage: bell ? "bell" : hint == L("Nur Vorlage") ? "doc" : "clock")
                        .font(.sf(12)).foregroundStyle(Color.textSoft)
                }
                Spacer(minLength: 4)
                Image(systemName: "chevron.right").font(.sf(12, .medium)).foregroundStyle(Color.hint)
            }.frame(minHeight: 55).contentShape(Rectangle()).multilineTextAlignment(.leading)
        }.disabled(g.networkBusy).privacySensitive()
    }
    @ViewBuilder private var vehicleAccess: some View {
        if g.fleetToken?.location != true {
            LineItem(
                "location.slash", L("Standort fehlt"),
                detail: L("Melde dich für ortsgebundene Pläne mit Standortfreigabe an."), accent: true
            ) { g.overlay = .direct }
        } else {
            VStack(alignment: .leading, spacing: 12) {
                Primary(L("Zeitpläne live laden"), "arrow.clockwise", quiet: true, working: g.connecting) {
                    if g.readyForSigning { g.beginPreparation(for: .plans) }
                    else { g.fetch(.schedules) }
                }.disabled(g.networkBusy)
                if !g.status.isEmpty { Hint(g.status, "info.circle") }
                if g.vehicle.plans != nil && live {
                    if !g.canArmControl {
                        StripeButton(L("Fahrzeugschlüssel prüfen")) { g.go(.connections) }
                    }
                    if g.vehicle.vehiclePlace == nil {
                        Hint(L("Für neue Pläne fehlt der aktuelle Standort des Fahrzeugs."), "location.slash")
                    }
                    if g.vehicle.parkedAt == nil {
                        Hint(L("Für Änderungen muss das Fahrzeug in P stehen."), "parkingsign.circle")
                    }
                    if g.vehicle.plans?.available.count == 1 {
                        Hint(
                            g.vehicle.plans?.available.contains(.charging) == true
                                ? L("Das Auto hat keine lesbaren Abfahrtspläne geliefert.")
                                : L("Das Auto hat keine lesbaren Ladepläne geliefert."))
                    }
                } else {
                    Hint(L("Der Live-Abruf enthält den Fahrzeugstandort und kann Kosten verursachen."))
                }
            }
        }
    }
}

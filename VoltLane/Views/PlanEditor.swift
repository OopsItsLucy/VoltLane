import SwiftUI

struct PlanEditor: View {
    let spec: PlanSheetSpec
    @EnvironmentObject var g: Garage
    @ViewState private var timing: Routine
    @ViewState private var remind: Bool
    @ViewState private var lead: Int
    @ViewState private var error = ""
    @ViewState private var localError = false
    @ViewState private var deleteLocal = false
    @ViewState private var selectedCelsius: Double?
    @ViewState private var showTemplate = false
    init(spec: PlanSheetSpec) {
        self.spec = spec
        _timing = ViewState(initialValue: spec.timing)
        _remind = ViewState(initialValue: spec.local?.hasReminder(at: Date()) == true)
        _lead = ViewState(initialValue: spec.local?.lead ?? 15)
        _selectedCelsius = ViewState(initialValue: spec.local?.suggestedCelsius)
        _showTemplate = ViewState(initialValue: spec.local != nil)
    }
    private var departure: Bool { timing.kind == .departure }
    private var isNew: Bool { spec.existing == nil }
    private var available: Bool {
        g.canPlanInCar && g.vehicle.plans?.available.contains(timing.kind) == true && !g.networkBusy &&
            (g.isDemo || (g.vehicle.hasControlInputs(.plans) && !g.nearDriving &&
                (!isNew || (g.vehicle.hasCurrentReading(.map) && g.vehicle.vehiclePlace != nil))))
    }
    private var temperature: Double? { departure && timing.enabled ? selectedCelsius : nil }
    private var changeTemperature: Bool {
        guard let temperature else { return false }
        return CabinTargets(g.vehicle)?.matches(temperature) != true
    }
    private var overlaps: Bool {
        guard available, let place = spec.existing?.place ?? g.vehicle.vehiclePlace else { return false }
        let row = VehicleRoutine(token: spec.existing?.token ?? 0, timing: timing, place: place)
        return g.vehicle.plans?.overlaps(row) == true
    }
    var body: some View {
        if let job = g.preparation, job.editor == spec.id {
            ControlPreparationView(id: job.id)
        } else {
            fields
        }
    }
    private var fields: some View {
        VStack(alignment: .leading, spacing: 18) {
            if isNew && spec.local == nil {
                Choices(labels: [L("Vorklimatisieren"), L("Laden")], selected: departure ? 0 : 1) { n in
                    guard n != (departure ? 0 : 1) else { return }
                    let old = timing
                    timing = n == 0 ? .morning : .night
                    timing.days = old.days
                    timing.once = old.once
                    timing = g.suggestPlan(timing)
                }
            } else {
                Eyebrow(timing.kind.action, g.color)
            }
            if spec.existing != nil {
                SwitchLine(L("Plan aktiv"), $timing.enabled)
            }
            if departure {
                ClockField(label: L("Abfahrt"), minutes: time(\.first, 450))
                if timing.enabled {
                    DepartureTemperature(selected: $selectedCelsius, live: available)
                }
            } else {
                chargeTimes
            }
            Hairline()
            Choices(labels: [L("Wöchentlich"), L("Einmal")], selected: timing.once ? 1 : 0) { n in
                guard (n == 1) != timing.once else { return }
                if n == 1 {
                    let when = timing.next(after: Date()) ?? Date()
                    timing.days = Routine.dayBit(when)
                }
                timing.once = n == 1
            }
            days
            if !timing.once {
                HStack(spacing: 4) {
                    weekdayPreset(L("Mo – Fr"), Routine.weekdays)
                    weekdayPreset(L("Sa & So"), Routine.weekend)
                    weekdayPreset(L("Täglich"), Routine.everyDay)
                }
            }
            if let message = timing.validation {
                Hint(message, "exclamationmark.circle", .orange)
            } else {
                let tag = timing.nextText(after: g.lastClock)
                let detail = timing.enabled ? tag + " · " + timing.actionText : L("Plan pausiert")
                Hint(detail, "calendar.badge.clock", g.color)
            }
            if overlaps {
                Hint(
                    isNew
                        ? L(
                            "Am selben Ort gibt es schon einen Plan zu dieser Zeit. Ändere die Uhrzeit oder speichere eine lokale Vorlage."
                        )
                        : L("Ein anderer Plan an diesem Ort überschneidet sich. Prüfe Tage und Uhrzeit."),
                    "calendar.badge.exclamationmark", .orange)
            }
            if available {
                carActions
            } else if g.isFleet {
                prepareCar
            } else if !g.isDemo {
                Primary(L("Tesla verbinden"), "car.side") { g.overlay = nil; g.go(.connections) }
            }
            if isNew {
                Hairline()
                if g.isFleet {
                    DisclosureGroup(isExpanded: $showTemplate) {
                        VStack(alignment: .leading, spacing: 14) {
                            Hint(L("Eine Vorlage startet weder Klima noch Laden."), "doc")
                            localActions
                        }.padding(.top, 12)
                    } label: {
                        Text(L("Nur als Vorlage auf diesem Gerät")).font(.sf(14, .medium))
                            .foregroundStyle(Color.textSoft)
                    }
                } else { localActions }
            }
            if !error.isEmpty && localError { Hint(error, "exclamationmark.triangle", .orange) }
        }.disabled(g.planSaving)
            .onChange(of: timing) { _, _ in error = "" }
            .onChange(of: selectedCelsius) { _, _ in error = "" }
            .alert(L("Diese Vorlage entfernen?"), isPresented: $deleteLocal) {
                Button(L("Entfernen"), role: .destructive) {
                    if let original = spec.local { Task { await g.removeTemplate(original) } }
                }
                Button(L("Abbrechen"), role: .cancel) {}
            } message: {
                Text(L("Die lokale Erinnerung wird mit entfernt. Pläne im Auto bleiben erhalten."))
            }
    }
    func time(_ key: WritableKeyPath<Routine, Int?>, _ fallback: Int) -> Binding<Int> {
        Binding(get: { timing[keyPath: key] ?? fallback }, set: { timing[keyPath: key] = $0 })
    }
    private var chargeTimes: some View {
        VStack(spacing: 13) {
            Choices(
                labels: [L("Ab"), L("Bis"), L("Zeitfenster")],
                selected: timing.first == nil ? 1 : timing.last == nil ? 0 : 2
            ) { i in
                timing.first = i == 1 ? nil : timing.first ?? 1320
                timing.last = i == 0 ? nil : timing.last ?? 360
            }
            if timing.first != nil { ClockField(label: L("Beginn"), minutes: time(\.first, 1320)) }
            if timing.last != nil { ClockField(label: L("Ende"), minutes: time(\.last, 360)) }
            if timing.overnight {
                Hint(L("Das Fenster endet am Folgetag. Wähle unten den Tag, an dem das Laden beginnt."), "moon.stars")
            } else {
                Hint(
                    timing.first == nil
                        ? L("Wähle die Tage, an denen das Laden fertig sein soll.")
                        : L("Das Ladelimit des Autos bleibt unverändert."), "bolt")
            }
        }
    }
    private var days: some View {
        HStack(spacing: 3) {
            ForEach(Routine.order.indices, id: \.self) { i in
                let bit = Routine.order[i]
                let selected = timing.days & bit != 0
                Button {
                    if timing.once { timing.days = bit } else { timing.days ^= bit }
                } label: {
                    Text(Routine.short[i]).font(.sf(13, .semibold)).foregroundStyle(selected ? .ink : Color.textSoft)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background { Circle().fill(selected ? g.color : Color.white.opacity(0.06)) }
                        .contentShape(Rectangle())
                }.accessibilityLabel(Routine.long[i]).accessibilityAddTraits(selected ? .isSelected : [])
                    .help(Routine.long[i])
            }
        }
    }
    private func weekdayPreset(_ title: String, _ pattern: Int) -> some View {
        Button {
            timing.days = pattern
        } label: {
            Text(title).font(.sf(13, .medium)).foregroundStyle(timing.days == pattern ? g.color : .textSoft)
                .frame(maxWidth: .infinity, minHeight: 35).background(.white.opacity(0.045), in: Capsule())
        }
    }
    @ViewBuilder private var prepareCar: some View {
        if g.fleetToken?.location != true {
            Hint(L("Melde dich für ortsgebundene Pläne mit Standortfreigabe an."), "location.slash")
            Primary(L("Tesla verbinden"), "location") { g.overlay = .direct }
        } else if !g.readyForSigning {
            Hint(L("Die Steuerung braucht deine Tesla-Freigabe und den passenden Fahrzeugschlüssel."), "key")
            Primary(L("Fahrzeugschlüssel prüfen"), "key") { g.overlay = nil; g.go(.connections) }
        } else {
            if g.nearDriving || (g.vehicle.isFresh && g.vehicle.plans != nil && !g.vehicle.parkConfirmed) {
                Hint(L("Für Änderungen muss das Fahrzeug in P stehen."), "parkingsign.circle", .orange)
            } else if g.canPlanInCar, g.vehicle.hasCurrentReading(.plans) {
                if g.vehicle.plans?.available.contains(timing.kind) != true {
                    Hint(departure ? L("Das Auto hat keine lesbaren Abfahrtspläne geliefert.")
                        : L("Das Auto hat keine lesbaren Ladepläne geliefert."), "exclamationmark.triangle", .orange)
                } else if isNew && !g.vehicle.hasCurrentReading(.map) {
                    Hint(L("Für neue Pläne fehlt der aktuelle Standort des Fahrzeugs."), "location.slash")
                }
            }
            Primary(L("Standort und Pläne prüfen"), "location.circle", working: g.connecting) {
                error = ""
                g.beginPreparation(for: .plans, editor: spec.id)
            }.disabled(g.networkBusy || g.nearDriving || timing.validation != nil)
                .accessibilityIdentifier("plan.prepare")
            Hint(L("Der Live-Abruf enthält den Fahrzeugstandort und kann Kosten verursachen."), "info.circle")
        }
    }
    @ViewBuilder private var carActions: some View {
        let hasChange = spec.existing?.timing != timing
        if let place = spec.existing?.place ?? g.vehicle.vehiclePlace, !g.isDemo {
            PlanLocation(place: place)
        }
        if let old = spec.existing, g.vehicle.plans?.items.contains(old) != true {
            Hint(L("Dieser Plan hat sich geändert."), "exclamationmark.triangle", .orange)
        }
        if !error.isEmpty && !localError { Hint(error, "exclamationmark.triangle", .orange) }
        if isNew || hasChange || changeTemperature {
            Primary(
                g.isDemo
                    ? (isNew ? L("Im Demoauto ausprobieren") : L("Demo aktualisieren"))
                    : saveLabel, "car.side"
            ) {
                publish()
            }.disabled(!available || overlaps || timing.validation != nil)
                .accessibilityIdentifier("plan.save")
        }
        if let original = spec.existing {
            Button(role: .destructive) {
                localError = false
                do { try g.confirmPlan(.remove(original), spec: spec) } catch { self.error = g.message(error) }
            } label: {
                Label(g.isDemo ? L("Demoplan entfernen") : L("Diesen Plan im Auto entfernen"), systemImage: "trash")
                    .font(.sf(14, .medium)).foregroundStyle(.red).frame(minHeight: 40)
            }.disabled(!available)
        }
    }
    private var saveLabel: String {
        if let temperature, changeTemperature {
            let value = amount(temperature, "°C", 1)
            return spec.existing?.timing == timing
                ? L("Klimaziel auf {0} setzen", value) : L("Plan speichern und {0} einstellen", value)
        }
        return isNew ? L("Im Tesla aktivieren") : L("Änderung im Auto speichern")
    }
    @ViewBuilder private var localActions: some View {
        SwitchLine(
            L("Auf diesem Gerät erinnern"), $remind,
            L("Eine Mitteilung in deiner Ortszeit. Sie steuert das Auto nicht."))
        if remind {
            Choices(
                labels: [L("Pünktlich"), L("−15 Min."), L("−30 Min."), L("−45 Min.")],
                selected: ReminderMoment.leads.firstIndex(of: lead) ?? 0
            ) { i in lead = ReminderMoment.leads[i] }
        }
        Primary(
            spec.local == nil ? L("Als Vorlage speichern") : L("Vorlage aktualisieren"),
            remind ? "bell" : "doc.badge.plus", quiet: g.isFleet || available, working: g.planSaving
        ) {
            localError = true
            let item = LocalRoutine(id: spec.local?.id ?? UUID(), timing: timing, remind: remind, lead: lead,
                                    preferredCelsius: temperature)
            Task {
                do { try await g.storeTemplate(item, previous: spec.local) } catch { self.error = g.message(error) }
            }
        }.disabled(timing.validation != nil)
        if spec.local != nil {
            StripeButton(L("Vorlage entfernen")) { deleteLocal = true }
        }
    }
    private func publish() {
        localError = false
        do {
            if spec.existing?.timing == timing, let temperature {
                try g.setPlanTemperature(temperature, spec: spec)
            } else if var changed = spec.existing, let original = spec.existing {
                changed.timing = timing
                try g.confirmPlan(.revise(original, changed), spec: spec, temperature: temperature)
            } else {
                try g.confirmPlan(.create(g.vehicle.newPlan(timing)), spec: spec, temperature: temperature)
            }
        } catch { self.error = g.message(error) }
    }
}

private struct ClockField: View {
    var label: String
    @Binding var minutes: Int
    var clock: PlanClock { PlanClock.current }
    @EnvironmentObject var g: Garage
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label).font(.sf(13, .semibold)).foregroundStyle(Color.textSoft)
            HStack(spacing: 5) {
                CircleTool("minus", L("Fünf Minuten früher"), size: 44) { adjust(-5) }
                Spacer(minLength: 0)
                units(true)
                Text(":").font(.numerals(38, .medium)).foregroundStyle(g.color)
                units(false)
                if clock.twelveHour {
                    Button {
                        adjust(720)
                    } label: {
                        Text(clock.period(minutes)).font(.sf(16, .semibold)).foregroundStyle(g.color)
                            .lineLimit(1).minimumScaleFactor(0.7)
                            .frame(minWidth: 42, maxWidth: 57, minHeight: 53)
                            .background(g.color.opacity(0.1), in: RoundedRectangle(cornerRadius: 15))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(label + " · " + clock.period(minutes))
                    .accessibilityValue(clock.label(minutes))
                }
                Spacer(minLength: 0)
                CircleTool("plus", L("Fünf Minuten später"), size: 44) { adjust(5) }
            }
        }
    }
    private func adjust(_ amount: Int) { minutes = (minutes + amount + 1440) % 1440 }
    private func units(_ hours: Bool) -> some View {
        let cycle = clock.twelveHour ? 12 : 24
        let value = hours ? (minutes / 60) % cycle : minutes % 60
        let render: (Int) -> String = { hours ? clock.hour($0) : String(format: "%02d", $0) }
        return Menu {
            ForEach(0..<(hours ? cycle : 60), id: \.self) { n in
                Button {
                    minutes = hours ? clock.replacingHour(n, in: minutes) : minutes / 60 * 60 + n
                } label: {
                    let title = render(n)
                    if n == value { Label(title, systemImage: "checkmark") } else { Text(title) }
                }
            }
        } label: {
            Text(render(value)).font(.numerals(clock.twelveHour ? 32 : 37, .medium)).contentTransition(.numericText())
                .frame(minWidth: clock.twelveHour ? 49 : 61, minHeight: 53).foregroundStyle(Color.white)
                .background(.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 15, style: .continuous))
        }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            .accessibilityLabel(label + (hours ? L(" · Stunde") : L(" · Minute"))).accessibilityValue(render(value))
    }
}

private struct DepartureTemperature: View {
    @Binding var selected: Double?
    let live: Bool
    @EnvironmentObject private var g: Garage

    var body: some View {
        let actual = live ? CabinTargets(g.vehicle) : nil
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label(L("Klimaziel"), systemImage: "thermometer.medium").font(.sf(16, .semibold))
                Spacer(minLength: 3)
                if let actual {
                    Text(actual.display).font(.sf(14, .medium)).foregroundStyle(Color.textSoft)
                }
            }
            Choices(labels: [L("Wie im Auto"), L("Temperatur wählen")], selected: selected == nil ? 0 : 1) { n in
                selected = n == 0 ? nil : (selected ?? 20)
            }
            if let value = selected {
                HStack {
                    CircleTool("minus", L("Kühler"), size: 44) { selected = max(15, value - 0.5) }
                        .disabled(value <= 15).accessibilityIdentifier("plan.colder")
                    Spacer()
                    Text(amount(value, "°C", 1)).font(.sf(31, .medium)).monospacedDigit()
                        .contentTransition(.numericText()).accessibilityIdentifier("plan.temperature")
                    Spacer()
                    CircleTool("plus", L("Wärmer"), size: 44) { selected = min(28, value + 0.5) }
                        .disabled(value >= 28).accessibilityIdentifier("plan.warmer")
                }
                Hint(L("Gilt sofort für beide Seiten im Auto. Spätere Änderungen gelten auch für die Abfahrt."),
                     "thermometer.medium")
            } else {
                Hint(L("Das Auto plant den Start für Innenraum und Akku. Wähle die Zeit, zu der du losfahren willst."),
                     "clock")
            }
        }.padding(15)
            .background(g.color.opacity(0.055), in: RoundedRectangle(cornerRadius: 19, style: .continuous))
    }
}

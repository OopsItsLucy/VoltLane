import SwiftUI

struct Act: View {
    @EnvironmentObject var g: Garage
    let key: Entity
    let label: String
    let icon: String
    var names: (String, String)
    var detail: String
    init(
        _ key: Entity, _ label: String, _ icon: String, _ names: (String, String) = (L("An"), L("Aus")),
        detail: String = ""
    ) {
        self.key = key
        self.label = label
        self.icon = icon
        self.names = names
        self.detail = detail
    }
    var body: some View {
        let v = g.visibleCar
        let enabled = g.can(.change(key))
        let status = key.isButton ? "" : v.binary(key, names.0, names.1)
        let active = v.flag(key) == true
        let color: Color =
            active && ([Entity.frunk, .trunk, .windows, .chargePort].contains(key))
            ? .orange : active ? g.color : .textSoft
        let standard = [Entity.frunk, .trunk, .windows, .chargePort, .climate, .defrost, .flash, .honk].contains(key)
        let needLive = g.isFleet && !g.hasLocalInput(key) && (!g.controlEnabled || !g.canArmControl || !v.hasControlInputs(key))
        if v[key] != nil || g.isDemo || (standard && needLive) {
            if enabled || (needLive && key != .keyless && key != .homeLink) {
                let shown = v[key] == nil || status == "–" ? "" : status
                LineItem(icon, label, shown, detail: detail, tint: color) {
                    g.useControl(key, desired: key == .defrost ? !active : nil)
                }
                    .disabled(g.networkBusy)
            } else {
                LineItem(icon, label, status.isEmpty ? "–" : status, detail: detail, tint: color, arrow: false)
                    .opacity(v[key] == nil || v[key]?.valid != true ? 0.60 : 0.87)
            }
        }
    }
}
struct LockHead: View {
    @EnvironmentObject var g: Garage
    var compact = false
    var body: some View {
        let v = g.visibleCar
        let open = v.flag(.locked) == false
        let can = g.can(.change(.locked))
        let known = v.flag(.locked) != nil
        let canPrepare = g.isFleet && !can
        HStack(spacing: 16) {
            ZStack {
                Circle().fill((open ? .orange : g.color).opacity(0.10)).frame(
                    width: compact ? 44 : 58, height: compact ? 44 : 58)
                Image(systemName: !known ? "questionmark.circle" : open ? "lock.open.fill" : "lock.fill").font(.sf(compact ? 18 : 24, .medium))
                    .foregroundStyle(
                        open ? .orange : g.color
                    )
                    .contentTransition(.symbolEffect(.replace))
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(known ? v.binary(.locked, L("Verriegelt"), L("Entriegelt")) : L("Schloss")).font(.sf(compact ? 19 : 23, .semibold))
                    .tracking(-0.65)
                if !known || v.snapshotOnly || !v.available || v.openCount != nil {
                    Text(!known ? L("Keine Daten") : v.snapshotOnly ? L("Tesla-Speicher") : !v.available ? L("Letzter Stand") : v.accessLabel)
                        .font(.sf(13)).foregroundStyle(Color.textSoft)
                }
            }
            Spacer(minLength: 0)
            if (can || canPrepare) && compact {
                Button(known ? (open ? L("Verriegeln") : L("Entriegeln")) : L("Schloss prüfen")) {
                    g.useControl(.locked, desired: known ? open : nil)
                }.disabled(g.networkBusy)
                    .font(.sf(14, .semibold)).foregroundStyle(g.color)
                    .padding(.horizontal, 13).frame(minHeight: 44)
                    .background(g.color.opacity(0.12), in: Capsule())
                    .buttonStyle(.plain).accessibilityIdentifier("access.lock")
            }
        }
        if (can || canPrepare) && !compact {
            Primary(known ? (open ? L("Verriegeln") : L("Entriegeln")) : L("Schloss prüfen"),
                    open ? "lock" : "lock.open", quiet: !open) {
                g.useControl(.locked, desired: known ? open : nil)
            }.disabled(g.networkBusy)
        }
    }
}
struct ControlPanel: View {
    @EnvironmentObject var g: Garage
    var body: some View {
        let v = g.visibleCar
        VStack(alignment: .leading, spacing: 12) {
            LockHead(compact: true)
            if g.isFleet && [Entity.doorFL, .doorFR, .doorRL, .doorRR].allSatisfy({ v.flag($0) == nil }) {
                Hint(L("Für die Türzustände fehlen aktuelle Daten."), "car.side")
            } else { DoorStates() }
        }
        VStack(alignment: .leading, spacing: 2) {
            Subhead(L("Öffnungen"))
            if g.isDemo && v.flag(.frunk) == true {
                LineItem(
                    "car.side.front.open", L("Frunk"), L("Offen"), detail: L("Frunk in der Demo schließen"),
                    tint: .orange
                ) {
                    guard g.isDemo else { return }
                    g.vehicle[.frunk]?.state = "closed"
                }
            } else {
                Act(
                    .frunk, L("Frunk"), "car.side.front.open", (L("Offen"), L("Zu")),
                    detail: v.flag(.frunk) == true ? L("Am Auto schließen") : "")
            }
            Hairline(inset: 39)
            Act(
                .trunk, L("Kofferraum"), "car.side.rear.open", (L("Offen"), L("Zu")),
                detail: v.flag(.trunk) == true && !g.can(.change(.trunk)) ? L("Am Auto schließen") : "")
            Hairline(inset: 39)
            Act(.windows, L("Fenster"), "car.window.right", (L("Gelüftet"), L("Zu")))
            Hairline(inset: 39)
            Act(
                .chargePort, L("Ladeklappe"), "ev.plug.dc.ccs2", (L("Offen"), L("Zu")),
                detail: v.plugged ? L("Kabel verbunden") : "")
        }
        if g.isDemo || g.isFleet || v[.flash] != nil || v[.honk] != nil || v[.wake] != nil {
            VStack(alignment: .leading, spacing: 1) {
                Subhead(L("Signale"))
                Act(.flash, L("Lichthupe"), "headlight.high.beam.fill")
                Act(.honk, L("Hupen"), "speaker.wave.3")
                Act(.boombox, L("Furzgeräusch"), "wind")
                if v.recentSleep || g.reportedOffline || (g.isDemo && v.flag(.online) != true) {
                    if g.reportedOffline {
                        LineItem("power", g.wakeLabel) { g.beginPreparation() }.disabled(g.networkBusy)
                    } else { Act(.wake, L("Aufwecken"), "power") }
                }
            }
        }
        LineItem(
            "shield.lefthalf.filled", L("Sicherheit & Zugang"), v.binary(.sentry, L("Wächter an"), L("Wächter aus"))
        ) {
            g.go(.safety)
        }
    }
}

private struct DoorStates: View {
    @EnvironmentObject private var g: Garage
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                entry(.doorFL, L("Vorne links"), "car.top.door.front.left.open")
                entry(.doorFR, L("Vorne rechts"), "car.top.door.front.right.open")
            }
            Hairline().padding(.horizontal, 14)
            HStack(spacing: 0) {
                entry(.doorRL, L("Hinten links"), "car.top.door.rear.left.open")
                entry(.doorRR, L("Hinten rechts"), "car.top.door.rear.right.open")
            }
        }
        .background(.white.opacity(0.048), in: RoundedRectangle(cornerRadius: 19, style: .continuous))
        .overlay {
            Rectangle().fill(.white.opacity(0.075)).frame(width: 1).padding(.vertical, 12).allowsHitTesting(false)
        }
        if g.isDemo { Hint(L("Tippe auf eine Tür, um sie am Modell zu öffnen oder zu schließen.")) }
    }

    @ViewBuilder private func entry(_ door: Entity, _ label: String, _ symbol: String) -> some View {
        let open = g.visibleCar.flag(door) == true
        let state = g.visibleCar.flag(door) == nil ? L("Keine Daten") : g.visibleCar.binary(door, L("Offen"), L("Zu"))
        let item = HStack(spacing: 10) {
            Image(systemName: symbol).font(.sf(23, .regular)).frame(width: 29)
                .foregroundStyle(open ? Color.orange : g.isDemo ? g.color : Color.textSoft)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(label).font(.sf(15, .medium)).minimumScaleFactor(0.88)
                Text(state).font(.sf(12, .medium)).foregroundStyle(open ? Color.orange : Color.textSoft)
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 10)
        .frame(maxWidth: .infinity, minHeight: 65, alignment: .leading)
        .contentShape(Rectangle())
        if g.isDemo {
            Button {
                guard g.isDemo else { return }
                g.vehicle.toggleDemoDoor(door)
                if g.shot != .top { g.camera(.top) }
            } label: {
                item
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("access." + door.rawValue)
            .accessibilityLabel(label)
            .accessibilityValue(state)
            .accessibilityAddTraits(open ? .isSelected : [])
        } else {
            item.accessibilityElement(children: .combine)
                .accessibilityIdentifier("access." + door.rawValue)
                .accessibilityLabel(label)
                .accessibilityValue(state)
        }
    }
}

struct SafetyPanel: View {
    @EnvironmentObject var g: Garage
    var body: some View {
        let v = g.visibleCar
        LockHead()
        VStack(alignment: .leading, spacing: 1) {
            Act(.sentry, L("Wächtermodus"), "shield.lefthalf.filled")
            LineItem("person", L("Person im Auto"), v.binary(.presence, L("Ja"), L("Nein")))
            LineItem("antenna.radiowaves.left.and.right", L("Fahrzeugstatus"), v.readiness)
        }
        Hairline()
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Subhead(L("Türen & Fenster"))
                Spacer(minLength: 4)
                Button {
                    g.camera(.top)
                } label: {
                    Image(systemName: "viewfinder").font(.sf(18)).foregroundStyle(g.color).frame(
                        width: 40, height: 38)
                }
                .accessibilityLabel(L("Auto von oben ansehen"))
            }
            opening(L("Vorne links"), .doorFL, .winFL)
            opening(L("Vorne rechts"), .doorFR, .winFR)
            opening(L("Hinten links"), .doorRL, .winRL)
            opening(L("Hinten rechts"), .doorRR, .winRR)
            HStack {
                Text(L("Hauben")).font(.sf(14, .medium))
                Spacer()
                reading(L("Frunk"), .frunk)
                reading(L("Heck"), .trunk)
            }
        }
        Pressures()
        if v.admin && (g.isDemo || g.extraControls) && (v[.homeLink] != nil || v[.keyless] != nil) {
            Hairline()
            VStack(alignment: .leading, spacing: 4) {
                Subhead(L("Zugang"))
                Hint(
                    L(
                        "Nur nutzen, wenn du selbst vor Ort bist. Die Freigabe erfordert einen zusätzlichen Bestätigungsschritt."
                    )
                )
                Act(.homeLink, "HomeLink", "door.garage.closed")
                Act(.keyless, L("Schlüsselloses Fahren"), "key.horizontal")
            }
        }
        if !g.activity.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Subhead(L("In dieser Sitzung"))
                ForEach(g.activity.indices, id: \.self) { index in Hint(g.activity[index]) }
            }
        }
    }
    func opening(_ title: String, _ door: Entity, _ window: Entity) -> some View {
        HStack {
            Text(title).font(.sf(14, .medium)).lineLimit(1).minimumScaleFactor(0.75)
            Spacer(minLength: 2)
            reading(L("Tür"), door)
            reading(L("Fenster"), window)
        }.padding(.vertical, 4)
    }
    func reading(_ name: String, _ key: Entity) -> some View {
        let open = g.visibleCar.flag(key)
        return Text(name + " " + g.visibleCar.binary(key, L("offen"), L("zu"))).font(.sf(12, .medium)).lineLimit(1)
            .minimumScaleFactor(0.67)
            .foregroundStyle(open == true ? .orange : open == false ? Color.textSoft : .hint)
            .frame(width: name == L("Fenster") || name == L("Heck") ? 92 : 74, alignment: .trailing)
    }
}

struct Adjust: View {
    let key: Entity
    let name: String
    let knob: Knob
    @EnvironmentObject var g: Garage
    @ViewState private var draft: Double?
    var value: Double { draft ?? knob.value }
    var canEdit: Bool {
        g.canAdjust(key)
    }
    var hasChange: Bool { abs(value - knob.value) > 0.001 }
    private func move(_ raw: Double) {
        let b = knob.bounds
        let unit = knob.step
        let snapped = b.lowerBound + ((raw - b.lowerBound) / unit).rounded() * unit
        draft = max(b.lowerBound, min(snapped, b.upperBound))
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if key == .climate {
                Thermostat(knob: knob, value: g.cabinInput.temperature(knob.value),
                           onChange: { g.setCabin(.adjust(.climate, $0)) }, enabled: g.allowCabinChanges)
            } else {
                HStack {
                    Text(name).font(.sf(15, .semibold))
                    Spacer()
                    Text(amount(value, knob.unit, 1)).font(.numerals(18, .medium))
                        .foregroundStyle(hasChange ? g.color : .white)
                }
                HStack(spacing: 8) {
                    CircleTool("minus", L("{0} senken", name), size: 36) { move(value - knob.step) }.disabled(
                        value <= knob.bounds.lowerBound)
                    SnowSlider(value: Binding(get: { value }, set: move), in: knob.bounds, step: knob.step).tint(
                        g.color
                    )
                    .accessibilityLabel(name)
                    CircleTool("plus", L("{0} erhöhen", name), size: 36) { move(value + knob.step) }.disabled(
                        value >= knob.bounds.upperBound)
                }.disabled(!canEdit)
            }
            if hasChange {
                HStack(spacing: 10) {
                    CircleTool("arrow.uturn.backward", L("Änderung zurücksetzen")) { draft = nil }
                    Primary(L("{0} übernehmen", amount(value, knob.unit, 1)), "checkmark") {
                        g.request(.adjust(key, value))
                    }
                    .disabled(!g.can(.adjust(key, value)))
                }
            }
        }
        .onChange(of: knob.value) { _, _ in draft = nil }
        .onChange(of: canEdit) { _, edit in if !edit { draft = nil } }
    }
}
struct Thermostat: View {
    let knob: Knob
    let value: Double
    var onChange: (Double) -> Void
    var enabled: Bool
    var zone = L("Soll")
    @EnvironmentObject var g: Garage
    var body: some View {
        let running = g.visibleCar.flag(.climate) == true
        VStack(spacing: 10) {
            HStack(spacing: 11) {
                CircleTool("power", L("Klima ein oder aus"), selected: running, size: 49) {
                    g.request(.change(.climate))
                }
                .disabled(!g.can(.change(.climate)))
                .accessibilityValue(g.visibleCar.binary(.climate, L("Klima aktiv"), L("Klima aus")))
                Rectangle().fill(.primary.opacity(0.13)).frame(width: 1, height: 28)
                    .padding(.horizontal, 4)
                CircleTool("minus", L("Kühler"), size: 45) {
                    onChange(max(knob.bounds.lowerBound, value - knob.step))
                }.disabled(!enabled || value <= knob.bounds.lowerBound)
                VStack(spacing: 2) {
                    Text(digits(value, 1) + "°").font(.numerals(38, .medium)).tracking(-1.3)
                        .contentTransition(.numericText(value: value))
                    Text(zone).font(.sf(12, .medium)).foregroundStyle(Color.textSoft)
                }.frame(maxWidth: .infinity).lineLimit(1).minimumScaleFactor(0.65)
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel(L("Zieltemperatur") + " · " + zone)
                    .accessibilityValue(amount(value, knob.unit, 1))
                CircleTool("plus", L("Wärmer"), size: 45) {
                    onChange(min(knob.bounds.upperBound, value + knob.step))
                }.disabled(!enabled || value >= knob.bounds.upperBound)
            }
            SnowSlider(value: Binding(get: { value }, set: onChange), in: knob.bounds, step: knob.step,
                       editing: { g.cabinInput.holdingSlider = $0 })
                .tint(value <= 19 ? Color(hex: "64C7F8") : value >= 23 ? Color(hex: "FFAC78") : g.color)
                .controlSize(.small).padding(.horizontal, 4).disabled(!enabled)
                .accessibilityLabel(L("Zieltemperatur") + " · " + zone)
                .accessibilityValue(amount(value, knob.unit, 1))
        }.frame(maxWidth: .infinity)
    }
}
struct HeatLevel: View {
    let key: Entity
    let title: String
    let icon: String
    @EnvironmentObject var g: Garage
    let levels = [("off", L("Aus")), ("low", "1"), ("medium", "2"), ("high", "3")]
    var body: some View {
        if let item = g.visibleCar[key], item.valid {
            let options = item.attributes["options"] as? [String] ?? [item.state]
            let shown = g.cabinInput.level(key, fallback: item.state)
            HStack(spacing: 6) {
                Image(systemName: icon).font(.sf(19)).frame(width: 24).foregroundStyle(
                    shown == "off" ? Color.textSoft : .orange)
                Text(title).font(.sf(14, .medium)).lineLimit(1).minimumScaleFactor(0.74)
                Spacer(minLength: 3)
                HStack(spacing: 1) {
                    ForEach(levels.indices, id: \.self) { i in
                        let level = levels[i]
                        let selected = shown == level.0
                        if options.contains(level.0) {
                            Button {
                                g.setCabin(.setLevel(key, level.0))
                            } label: {
                                Text(level.1).font(.sf(13, .medium)).foregroundStyle(
                                    selected ? .white : Color.textSoft
                                )
                                .frame(width: 37, height: 36).background(
                                    selected
                                        ? (i == 0 ? Color.white.opacity(0.15) : Color.orange.opacity(0.38))
                                        : Color.clear, in: Capsule())
                            }.disabled(!selected && !g.canChooseHeat(.setLevel(key, level.0))).allowsHitTesting(!selected)
                                .accessibilityLabel(title + " · " + level.1)
                        }
                    }
                }.padding(3).background(Color.white.opacity(0.048), in: Capsule())
            }.padding(.vertical, 3)
        }
    }
}
struct ClimatePanel: View {
    @EnvironmentObject var g: Garage
    var body: some View {
        let v = g.visibleCar
        HStack(spacing: 8) {
            Image(systemName: "thermometer.medium").foregroundStyle(g.color)
            Text(L("Innen")).foregroundStyle(Color.textSoft)
            Text(amount(v.degrees(.inside), "°C", 1)).font(.numerals(18, .semibold))
            Spacer(minLength: 3)
            if g.cabinInput.pending {
                Label(L("Ausstehend"), systemImage: "clock")
                    .font(.sf(11, .medium)).foregroundStyle(.orange).lineLimit(1).minimumScaleFactor(0.7)
                    .accessibilityIdentifier("cabin.pending")
            }
            Spacer(minLength: 5)
            Text(L("Außen")).foregroundStyle(Color.textSoft)
            Text(amount(v.degrees(.outside), "°C", 1)).font(.numerals(18, .semibold))
        }.font(.sf(14, .medium)).lineLimit(1).minimumScaleFactor(0.75)
        if g.isFleet && !g.hasLocalInput(.climate) && (!g.canUsePanel || !g.controlEnabled) && !g.checkingResult && !g.cabinInput.pending {
            ClimateStandby()
        } else if let knob = v.adjuster(.climate) {
            if let targets = CabinSetpoints(v) {
                ClimateZones(knob: knob, baseline: targets)
            } else {
                Adjust(key: .climate, name: L("Zieltemperatur"), knob: knob)
            }
        } else {
            Act(.climate, L("Klima"), "fan.fill")
        }
        if g.inlineConnection { FetchLine() }
        Hairline()
        Act(.defrost, L("Enteisen"), "windshield.front.and.heat.waves")
        if v[.windows]?.valid == true {
            Act(.windows, L("Fenster"), "car.window.right", (L("Gelüftet"), L("Zu")))
        }
        CabinModes()
        if (Entity.seatControls + [.autoLeft, .autoRight, .steering, .autoSteering]).contains(where: {
            v[$0]?.valid == true
        }) {
            Hairline()
            DisclosureGroup {
                VStack(alignment: .leading, spacing: 8) {
                    HeatLevel(key: .leftSeat, title: L("Vorne links"), icon: "carseat.left.and.heat.waves")
                    HeatLevel(key: .rightSeat, title: L("Vorne rechts"), icon: "carseat.right.and.heat.waves")
                    HeatLevel(key: .rearLeft, title: L("Hinten links"), icon: "carseat.left.and.heat.waves")
                    HeatLevel(key: .rearCenter, title: L("Hinten Mitte"), icon: "heat.waves")
                    HeatLevel(key: .rearRight, title: L("Hinten rechts"), icon: "carseat.right.and.heat.waves")
                    HeatLevel(key: .steering, title: L("Lenkrad"), icon: "steeringwheel")
                    if v[.autoLeft]?.valid == true { Act(.autoLeft, L("Sitzautomatik links"), "fan") }
                    if v[.autoRight]?.valid == true { Act(.autoRight, L("Sitzautomatik rechts"), "fan") }
                    if v[.autoSteering]?.valid == true { Act(.autoSteering, L("Lenkradautomatik"), "steeringwheel") }
                }.padding(.top, 10)
            } label: {
                Label(L("Sitze & Lenkrad"), systemImage: "carseat.left.and.heat.waves")
                    .font(.sf(16, .medium)).frame(minHeight: 40)
            }
        }
        Hairline()
        PlanLink(kind: .departure)
    }
}
struct EnergyPanel: View {
    @EnvironmentObject var g: Garage
    var body: some View {
        let v = g.visibleCar
        ChargeSummary(big: true)
        if g.can(.change(.start)) {
            Primary(
                v.flag(.start) == true ? L("Laden stoppen") : L("Laden starten"),
                v.flag(.start) == true ? "stop.fill" : "bolt.fill", quiet: v.flag(.start) == true
            ) { g.request(.change(.start)) }
        } else if g.isFleet && !g.hasLocalInput(.start) && (!g.canUsePanel || !g.controlEnabled) {
            let running = v.flag(.start) == true
            Primary(running ? L("Laden stoppen") : L("Laden starten"), "bolt.fill") {
                g.useControl(.start, desired: !running)
            }.disabled(g.networkBusy)
        }
        if v.chargeConflict {
            Hint(L("Widersprüchliche Ladedaten. Prüfe den Anschluss am Auto."), "exclamationmark.triangle", .orange)
        }
        if g.isDemo {
            HStack(spacing: 8) {
                if g.canReplayDemoCable {
                    Button {
                        g.replayDemoCable()
                    } label: {
                        Label(L("Animation"), systemImage: "play.circle")
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .background(g.color.opacity(0.083), in: Capsule())
                    }.accessibilityLabel(L("Anschlussanimation wiederholen"))
                        .accessibilityIdentifier("demo.replayCable")
                }
                Button {
                    g.tryCable()
                } label: {
                    Label(v.plugged ? L("Kabel abziehen") : L("Kabel einstecken"), systemImage: "ev.plug.dc.ccs2")
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(g.color.opacity(0.083), in: Capsule())
                }
            }.font(.sf(14, .medium)).foregroundStyle(g.color).lineLimit(1).minimumScaleFactor(0.78)
                .buttonStyle(SpringPress())
        }
        PlanLink(kind: .charging)
        Hairline()
        if let limit = v.adjuster(.limit) { Adjust(key: .limit, name: L("Ladelimit"), knob: limit) }
        if let amps = v.adjuster(.amps) { Adjust(key: .amps, name: L("Ladestrom"), knob: amps) }
        VStack(alignment: .leading, spacing: 1) {
            Subhead(L("Ladeanschluss"))
            Act(.chargePort, L("Ladeklappe"), "ev.plug.dc.ccs2", (L("Offen"), L("Zu")))
            Act(.cableLock, L("Ladekabel"), "lock", (L("Verriegelt"), L("Entriegelt")))
            if v.charging {
                Hint(
                    g.isDemo
                        ? L("Zum Entriegeln zuerst den Ladevorgang stoppen.")
                        : L("Die Kabelsperre wird hier nur angezeigt."))
            }
        }
        Hairline()
        VStack(alignment: .leading, spacing: 5) {
            Subhead(L("Ladedetails"))
            LineItem("bolt", L("Leistung"), amount(v.power, "kW", 1))
            LineItem("waveform.path", L("Spannung"), amount(v.val(.volts), "V"))
            LineItem("bolt.horizontal", L("Stromstärke"), amount(v.val(.current), "A", 1))
            LineItem("speedometer", L("Laderate"), amount(v.km(.rate), "km/h", 1))
            LineItem("battery.75", L("Hinzugefügt"), amount(v.estimatedCostEnergy, "kWh", 1))
            if let energy = v.estimatedCostEnergy {
                LineItem(
                    "eurosign.circle", L("Kostenschätzung"), amount(g.look.price * energy, "€", 2),
                    detail: amount(g.look.price, "€/kWh", 3) + L(" · ohne Ladeverluste")
                ) { g.go(.personalize, inspector: 2) }
            }
        }
    }
}

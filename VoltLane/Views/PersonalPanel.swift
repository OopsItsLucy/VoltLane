import SwiftUI
import UniformTypeIdentifiers

struct PersonalPanel: View {
    @EnvironmentObject var g: Garage
    var body: some View {
        VStack(alignment: .leading, spacing: 17) {
            Choices(labels: [L("Design"), L("Bedienung"), L("Werte"), L("Glas")], selected: g.studioTab) { g.studioTab = $0 }
            if g.studioTab == 0 {
                DesignOptions()
                Hairline()
                DesignTransfer()
            } else if g.studioTab == 1 {
                DeckOptions()
            } else if g.studioTab == 3 {
                GlassTuningPanel()
            } else {
                OtherOptions()
            }
            Hairline()
            LanguageMenu(compact: false)
            HStack {
                StripeButton(L("Zurücksetzen")) { g.overlay = .reset }
                Spacer()
                StripeButton(L("Über die App")) { g.overlay = .licenses }
            }
        }
    }
}

struct Swatches: View {
    let title: String
    let list: [(String, String)]
    @ViewState private var custom = false
    var canCustomize = true
    var followsFactory: Bool?
    var reset: (() -> Void)?
    @Binding var choice: String
    @EnvironmentObject var g: Garage
    var body: some View {
        VStack(spacing: 11) {
            HStack(spacing: 8) {
                Text(title).font(.sf(15, .semibold))
                Spacer()
                Text(followsFactory == true ? L("Serie") : (list.first { $0.1 == choice }?.0 ?? "#" + choice)).font(.sf(13)).foregroundStyle(Color.textSoft)
                if canCustomize {
                    Button {
                        if g.shot == .plate { g.camera(.studio) }
                        custom.toggle()
                    } label: {
                        Circle().strokeBorder(
                            AngularGradient(colors: ColorMixer.rainbow, center: .center), lineWidth: 3
                        )
                        .overlay(Image(systemName: custom ? "chevron.up" : "plus").font(.sf(10, .semibold)))
                        .frame(width: 25, height: 25).frame(width: 44, height: 44).contentShape(Rectangle())
                    }.accessibilityLabel(L("Farbe für {0} anpassen", title)).help(L("Farbe frei wählen"))
                }
            }
            HStack(spacing: 6) {
                if let reset {
                    Button { custom = false; reset() } label: {
                        Image(systemName: "arrow.counterclockwise")
                            .font(.sf(16, .semibold)).frame(maxWidth: 42, minHeight: 42)
                            .background(Circle().fill(Color.primary.opacity(0.075)))
                            .overlay(Circle().strokeBorder(followsFactory == true ? g.color : .clear, lineWidth: 2))
                    }.buttonStyle(SpringPress()).help(L("Serie"))
                        .accessibilityLabel(title + " · " + L("Serie"))
                        .accessibilityIdentifier("calipers.factory")
                        .accessibilityAddTraits(followsFactory == true ? .isSelected : [])
                }
                ForEach(list.indices, id: \.self) { i in
                    let name = list[i].0
                    let hex = list[i].1
                    let picked = choice == hex && followsFactory != true
                    Button {
                        if g.shot == .plate { g.camera(.studio) }
                        if choice != hex || followsFactory == true { choice = hex }
                    } label: {
                        ZStack {
                            Circle().fill(Color(hex: hex))
                                .overlay(
                                    Circle().fill(
                                        LinearGradient(
                                            stops: [
                                                .init(color: .white.opacity(0.35), location: 0),
                                                .init(color: .clear, location: 0.38),
                                                .init(color: .black.opacity(0.18), location: 1),
                                            ], startPoint: .topLeading, endPoint: .bottomTrailing))
                                )
                                .overlay(Circle().strokeBorder(.white.opacity(0.20), lineWidth: 1)).padding(4)
                            Circle().strokeBorder(picked ? g.color : Color.clear, lineWidth: 2)
                        }.aspectRatio(1, contentMode: .fit).frame(maxWidth: 42)
                            .frame(minHeight: 42).contentShape(Rectangle())
                    }.buttonStyle(SpringPress()).help(name).accessibilityLabel(title + " · " + name)
                        .accessibilityAddTraits(picked ? .isSelected : [])
                }
                if list.count < 7 { Spacer(minLength: 0) }
            }
            if custom && canCustomize { ColorMixer(choice: $choice) }
        }.onChange(of: choice) { _, _ in
            if g.shot == .plate { g.camera(.studio) }
        }
    }
}

struct PlateFocusKey: PreferenceKey {
    static let defaultValue = false
    static func reduce(value: inout Bool, nextValue: () -> Bool) {
        let focused = nextValue()
        value = value || focused
    }
}

private struct ModelPlateEditor: View {
    @EnvironmentObject var g: Garage
    @FocusState private var editing: Bool
    @ViewState private var draft = ""
    // Every keyboard edit writes the model immediately. Do not feed a
    // transformed prefix back through SwiftUI mid-burst: it can interrupt
    // dictation, paste and fast multi-key input on iOS.
    private var plateInput: Binding<String> {
        Binding(
            get: { draft },
            set: { value in
                draft = value
                g.plateTitle = value
            })
    }
    private func setPlate(_ value: String) {
        let clean = Look.plateText(value)
        if draft != clean { draft = clean }
        if g.plateTitle != clean { g.plateTitle = clean }
    }
    private func done() {
        setPlate(draft)
        editing = false
        if g.shot == .plate { g.camera(.studio) }
    }
    var body: some View {
        let canEdit = g.isDemo || g.aliasID != nil
        let suggested = Look.plateText(g.vehicleTitle).trimmingCharacters(in: .whitespaces)
        VStack(alignment: .leading, spacing: 9) {
            Subhead(L("Schild am Modell"))
            HStack(spacing: 8) {
                TextField(L("Bis zu 10 Zeichen"), text: plateInput)
                    .accessibilityIdentifier("modelPlate")
                    .accessibilityLabel(L("Kennzeichen"))
                    .textFieldStyle(.plain)
                    .font(.sf(16, .semibold))
                    .autocorrectionDisabled()
                    .focused($editing)
                    .submitLabel(.done)
                    .onSubmit { done() }
                    .onChange(of: g.plateTitle, initial: true) { _, value in
                        if !editing && draft != value { draft = value }
                    }
                    .task(id: draft) { [value = draft] in
                        let clean = Look.plateText(value)
                        guard editing, value != clean else { return }
                        do { try await Task.sleep(nanoseconds: 110_000_000) } catch { return }
                        guard !Task.isCancelled, editing, draft == value, g.plateTitle == clean else { return }
                        // Only the field is normalised here. A late task
                        // must never roll back a newer plate on the car.
                        draft = clean
                    }
                    .onChange(of: editing) { _, active in
                        if active {
                            if g.shot != .plate { g.camera(.plate) }
                        } else {
                            if g.shot == .plate { g.camera(.studio) }
                            if draft != g.plateTitle { draft = g.plateTitle }
                        }
                    }
                    .onChange(of: g.shot) { _, shot in
                        if editing && shot != .plate { editing = false }
                    }
                    #if os(iOS)
                .textInputAutocapitalization(.characters)
                    #endif
                Text(String(g.plateTitle.count) + " / 10")
                    .font(.numerals(12, .medium))
                    .foregroundStyle(g.plateTitle.count == 10 ? g.color : Color.textSoft)
                    .fixedSize()
                    .accessibilityHidden(true)
                if canEdit && !g.plateTitle.isEmpty {
                    Button {
                        setPlate("")
                        editing = true
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.sf(18)).foregroundStyle(Color.textSoft)
                            .frame(width: 38, height: 44).contentShape(Rectangle())
                    }
                    .padding(.trailing, -8)
                    .accessibilityIdentifier("clearPlate")
                    .accessibilityLabel(L("{0} entfernen", L("Kennzeichen")))
                }
                if editing {
                    Button(L("Fertig")) { done() }
                        .buttonStyle(.plain)
                        .font(.sf(14, .semibold)).foregroundStyle(g.color)
                        .frame(minHeight: 44).contentShape(Rectangle())
                        .accessibilityIdentifier("finishPlate")
                }
            }
            .connector().disabled(!canEdit)
            .preference(key: PlateFocusKey.self, value: editing)
            .overlay {
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .strokeBorder(g.color.opacity(editing ? 0.75 : 0), lineWidth: 1)
                    .allowsHitTesting(false)
            }
            if canEdit && !editing { PlateStudio() }
            HStack(spacing: 16) {
                StripeButton(g.shot == .plate ? L("Auto ansehen") : L("Schild ansehen")) {
                    editing = false
                    g.camera(g.shot == .plate ? .rear : .plate)
                }
                if canEdit && !suggested.isEmpty && suggested != g.plateTitle {
                    StripeButton(L("Namen übernehmen")) {
                        editing = false
                        setPlate(suggested)
                        g.camera(.plate)
                    }
                }
            }
        }
    }
}

struct BrakeSwatches: View {
    @EnvironmentObject private var g: Garage
    @Binding var calipers: String?

    var body: some View {
        Swatches(title: L("Bremssättel"), list: [
            (L("Silber"), "DCE0E5"), (L("Rot"), "D72129"), (L("Gelb"), "FCCA16"),
            (L("Blau"), "236BD1"), (L("Violett"), "9821E4"), (L("Schwarz"), "262930")
        ], followsFactory: calipers == nil, reset: { calipers = nil },
            choice: Binding(get: { calipers ?? g.shownBody.factoryBrake }, set: { calipers = $0 }))
    }
}

struct DesignOptions: View {
    @EnvironmentObject var g: Garage
    @ViewState private var saving = false
    @ViewState private var saved: [Int: Look] = [:]
    var body: some View {
        BodyStudio()
        ModelPlateEditor()
        WinterStudio()
        Hairline()
        Swatches(title: L("Lack"), list: Look.paints, choice: $g.look.paint)
        WheelPanel()
        Swatches(title: L("Felgen"), list: Look.rims, choice: Binding(get: { g.shownRimTint }, set: {
            var next = g.wheelPreview
            next.wheels = $0
            g.look = next
        }))
        BrakeSwatches(calipers: $g.look.calipers)
        Swatches(
            title: L("Innenraum"),
            list: [
                (L("Schnee"), "F1F1E9"), (L("Perle"), "C0C0B9"), (L("Sand"), "A78A65"), (L("Rotbraun"), "863F32"),
                (L("Schwarz"), "222428"),
            ], choice: $g.look.seats)
        VStack(spacing: 1) {
            SwitchLine(L("Mattes Finish"), $g.look.satin)
            SwitchLine(L("Schwarze Zierleisten"),Binding(get:{g.shownTrim},set:{g.studioShell.blackTrim = $0}))
            SwitchLine(L("Dunkles Glas"), $g.look.tinted)
            SwitchLine(L("Lichtsignatur am Modell"), $g.look.runningLights)
            SwitchLine(L("Luftströmung bei aktivem Klima"), $g.look.effects)
        }
        Hairline()
        VStack(alignment: .leading, spacing: 9) {
            Subhead(L("Licht"))
            HStack(alignment: .top, spacing: 5) {
                ForEach(Studio.allCases) { m in
                    let selected = g.look.environment == m
                    Button {
                        g.look.environment = m
                    } label: {
                        VStack(spacing: 6) {
                            RoundedRectangle(cornerRadius: 13, style: .continuous).fill(
                                LinearGradient(
                                    colors: [Color(hex: m.glow), Color(hex: m.secondary), Color.ink],
                                    startPoint: .topLeading, endPoint: .bottomTrailing)
                            )
                            .frame(height: 50)
                            .overlay(
                                RoundedRectangle(cornerRadius: 13, style: .continuous).strokeBorder(
                                    selected ? g.color : Color.white.opacity(0.09), lineWidth: selected ? 2 : 1)
                            )
                            .overlay { if selected { Image(systemName: "checkmark").font(.sf(14, .bold)) } }
                            Text(m.label).lineLimit(1).minimumScaleFactor(0.69).font(.sf(10.5, .medium))
                                .foregroundStyle(selected ? .white : Color.textSoft)
                        }.frame(maxWidth: .infinity)
                    }.help(m.label).accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            SwitchLine(L("Abends abdunkeln"), $g.look.darkAtNight, L("Von 20 bis 7 Uhr auf Mitternacht wechseln."))
        }
        Hairline()
        Swatches(title: L("Akzentfarbe"), list: Look.colors, canCustomize: false, choice: $g.look.accent)
        VStack(alignment: .leading, spacing: 10) {
            Subhead(L("Meine Looks"))
            Hint(
                saving
                    ? L("Wähle einen Platz zum Speichern. Ein vorhandener Look an dieser Stelle wird ersetzt.")
                    : L(
                        "Die drei Plätze speichern das Fahrzeugdesign, das Licht, die Akzentfarbe und den Blickwinkel auf diesem Gerät."
                    )
            )
            HStack(spacing: 9) {
                ForEach(1...3, id: \.self) { slot in
                    Button {
                        if saving {
                            let look = g.look.visualPreset
                            if let encoded = try? JSONEncoder().encode(look) {
                                g.defaults.set(encoded, forKey: "sf.visual.\(slot)")
                                saved[slot] = look
                                g.changedPreferences()
                                saving = false
                                g.announce(L("Look {0} gespeichert.", slot), "checkmark")
                            }
                        } else if let other = saved[slot] {
                            apply(other)
                        }
                    } label: {
                        HStack(spacing: 5) {
                            if let o = saved[slot] {
                                Circle().fill(Color(hex: o.paint)).frame(width: 13, height: 13)
                            } else {
                                Image(systemName: "plus").font(.sf(11))
                            }
                            Text(L("Look {0}", slot)).font(.sf(13, .medium)).lineLimit(1)
                        }.frame(maxWidth: .infinity, minHeight: 44)
                            .background(saving ? g.color.opacity(0.18) : Color.white.opacity(0.065), in: Capsule())
                    }.disabled(!saving && saved[slot] == nil)
                }
            }
            StripeButton(saving ? L("Abbrechen") : L("Diesen Look speichern")) { saving.toggle() }
        }.onChange(of: g.presetRevision, initial: true) { _,_ in
            saved.removeAll()
            for slot in 1...3 {
                if let data = g.defaults.data(forKey: "sf.visual.\(slot)"),
                    let style = try? JSONDecoder().decode(Look.self, from: data)
                {
                    saved[slot] = style
                }
            }
        }
    }
    func apply(_ other: Look) {
        var style = DesignFile(other).applying(to: g.look, controls: false)
        // Preserve old demo presets, without transferring a saved plate
        // to an unrelated connected car.
        if g.isDemo && other.vehiclePlates == nil { style.plate = Look.plateText(other.plate) }
        style.setShell(.init(selection:g.studioShell.selection,lip:style.spoiler,blackTrim:style.trim),for:g.aliasID)
        g.look = style
        g.camera(style.camera)
    }
}
struct DeckOptions: View {
    @EnvironmentObject var g: Garage
    @ViewState private var slot = 0
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(L("Anzeigename")).font(.sf(15, .semibold))
            TextField(g.carLabel, text: $g.alias)
                .entryStyle().disabled(!g.isDemo && g.aliasID == nil)
            Hint(
                L(
                    "Ein Spitzname gilt nur für dieses Auto auf diesem Gerät. Lass das Feld leer, um den Fahrzeugnamen zu übernehmen."
                ))
        }
        Hairline()
        VStack(alignment: .leading, spacing: 12) {
            Subhead(L("Schnellzugriff"))
            Hint(L("Wähle zuerst einen Platz, dann die Funktion. Bereits belegte Plätze tauschen miteinander."))
            HStack(spacing: 4) {
                ForEach(g.look.shortcuts.indices, id: \.self) { i in
                    let item = g.look.shortcuts[i]
                    Button {
                        slot = i
                    } label: {
                        VStack(spacing: 7) {
                            Image(systemName: item.icon()).font(.sf(20, .medium)).frame(height: 23)
                            Text(item.label).font(.sf(11, .medium)).lineLimit(1).minimumScaleFactor(0.76)
                        }.frame(maxWidth: .infinity, minHeight: 62)
                            .foregroundStyle(slot == i ? g.color : .textSoft)
                            .background(
                                slot == i ? g.color.opacity(0.13) : .clear, in: RoundedRectangle(cornerRadius: 16))
                    }.accessibilityLabel(L("Platz {0} · {1}", i + 1, item.label)).accessibilityAddTraits(
                        slot == i ? .isSelected : [])
                }
            }.padding(4).background(.white.opacity(0.047), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], alignment: .leading, spacing: 5) {
                ForEach(Quick.allCases) { q in
                    let current = g.look.shortcuts[slot] == q
                    Button {
                        g.look.assign(q, slot: slot)
                    } label: {
                        HStack(spacing: 7) {
                            Image(systemName: q.icon()).font(.sf(15)).frame(width: 22)
                            Text(q.label).font(.sf(13, .medium))
                            if current { Image(systemName: "checkmark").font(.sf(11, .bold)) }
                        }.foregroundStyle(current ? g.color : .textSoft).frame(
                            maxWidth: .infinity, minHeight: 39, alignment: .leading
                        ).contentShape(Rectangle())
                    }
                }
            }
        }
        Hairline()
        VStack(alignment: .leading, spacing: 11) {
            Subhead(L("Reihenfolge der Übersicht"))
            Hint(L("Verschiebe die Bereiche mit den Pfeilen oder blende sie aus."))
            ForEach(g.look.dashboard) { element in
                let index = g.look.dashboard.firstIndex(of: element) ?? 0
                HStack(spacing: 8) {
                    Text(element.title).font(.sf(14, .medium)).minimumScaleFactor(0.72)
                    Spacer()
                    CircleTool("chevron.up", L("Nach oben"), size: 35) { move(element, -1) }.disabled(index == 0)
                    CircleTool("chevron.down", L("Nach unten"), size: 35) { move(element, 1) }.disabled(
                        index == g.look.dashboard.count - 1)
                    CircleTool("eye.slash", L("Ausblenden"), size: 35) {
                        if g.look.dashboard.count > 1 { g.look.dashboard.removeAll { $0 == element } }
                    }.disabled(g.look.dashboard.count == 1)
                }
            }
            ForEach(Deck.allCases.filter { !g.look.dashboard.contains($0) }) { item in
                StripeButton("+ " + item.title) {
                    if !g.look.dashboard.contains(item) { g.look.dashboard.append(item) }
                }
            }
        }
        Hairline()
        VStack(alignment: .leading, spacing: 11) {
            Subhead(L("Startperspektive"))
            LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 3), spacing: 8) {
                ForEach(Shot.views) { angle in
                    let picked = angle == g.look.camera
                    Button {
                        g.look.camera = angle
                        g.camera(angle)
                    } label: {
                        Text(angle.title).font(.sf(13, .medium)).lineLimit(1).minimumScaleFactor(0.74)
                            .foregroundStyle(picked ? g.color : .white).frame(maxWidth: .infinity, minHeight: 41)
                            .background(picked ? g.color.opacity(0.13) : Color.white.opacity(0.055), in: Capsule())
                    }
                }
            }
            SwitchLine(L("Markierungen am Modell"), $g.look.showMarkers)
            SwitchLine(L("Weniger Bewegung"), $g.look.reduce)
            #if os(iOS)
            SwitchLine(L("Haptisches Feedback"), $g.look.tapFeedback)
            #endif
        }
    }
    func move(_ item: Deck, _ amount: Int) {
        guard let i = g.look.dashboard.firstIndex(of: item), g.look.dashboard.indices.contains(i + amount) else {
            return
        }
        g.look.dashboard.swapAt(i, i + amount)
    }
}
struct OtherOptions: View {
    @EnvironmentObject var g: Garage
    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            Subhead(L("Jahresziel"))
            Text(amount(g.look.kilometreGoal, "km")).font(.numerals(30, .medium))
            SnowSlider(value: $g.look.kilometreGoal, in: 1_000...120_000, step: 500).accessibilityLabel(
                L("Kilometer pro Jahr"))
            HStack {
                ForEach([10_000, 15_000, 20_000, 30_000], id: \.self) { n in
                    Button {
                        g.look.kilometreGoal = Double(n)
                    } label: {
                        Text(digits(Double(n))).font(.sf(12, .semibold)).foregroundStyle(g.color)
                            .frame(maxWidth: .infinity, minHeight: 38).background(
                                .white.opacity(0.058), in: Capsule())
                    }
                }
            }
            Hint(L("Das Ziel ist dein persönlicher Vergleichswert. Die Jahresprognose kommt von Not a Tesla App."))
        }
        Hairline()
        VStack(alignment: .leading, spacing: 10) {
            Subhead(L("Strompreis"))
            HStack {
                Text(amount(g.look.price, "€/kWh", 2)).font(.numerals(26, .medium))
                Spacer(minLength: 1)
                CircleTool("minus", L("Einen Cent weniger"), size: 38) {
                    g.look.price = max(0, (g.look.price * 100 - 1).rounded() / 100)
                }
                CircleTool("plus", L("Einen Cent mehr"), size: 38) {
                    g.look.price = min(2, (g.look.price * 100 + 1).rounded() / 100)
                }
            }
            SnowSlider(value: $g.look.price, in: 0...2, step: 0.01).accessibilityLabel(
                L("Strompreis pro Kilowattstunde"))
            Hint(
                L(
                    "Die Kostenschätzung multipliziert die zugeführte Energie mit diesem Preis. Der Startwert von 0,32 €/kWh ist ein Beispiel."
                )
            )
        }
        Hairline()
        SwitchLine(
            L("Reichweite zuerst"), $g.look.mileageFirst,
            L("Die Reihenfolge kannst du auch direkt am Batteriesymbol ändern."))
        SwitchLine(
            L("Standort verdecken"), $g.look.hideLocation,
            L("Koordinaten in Zeitplänen sind verborgen. Die Karte lädt erst beim Antippen über Apple Karten.")
        )
    }
}

private struct DesignTransfer: View {
    @EnvironmentObject var g: Garage
    @ViewState private var exporting = false
    @ViewState private var selecting = false
    @ViewState private var selected: DesignFile?
    @ViewState private var includeShortcuts = false
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Subhead(L("Zwischen Mac und iPhone"))
            Hint(
                L(
                    "Nimm dein Design, die Schnellzugriffe und die Reihenfolge der Übersicht mit. Name, Schild, Fahrdaten und Anmeldungen bleiben hier."
                )
            )
            HStack(spacing: 18) {
                StripeButton(L("Exportieren")) { exporting = true }
                StripeButton(L("Importieren")) { selecting = true }
            }
            if let file = selected {
                HStack(spacing: 7) {
                    ForEach([file.paint, file.rims, file.interior, file.accent].indices, id: \.self) { i in
                        Circle().fill(Color(hex: [file.paint, file.rims, file.interior, file.accent][i]))
                            .overlay(Circle().strokeBorder(.white.opacity(0.18))).frame(width: 22, height: 22)
                    }
                    Text(file.light.label + " · " + file.camera.title).font(.sf(13, .medium)).lineLimit(1)
                        .minimumScaleFactor(0.7)
                }.padding(.top, 5)
                SwitchLine(
                    L("Bedienung übernehmen"), $includeShortcuts, file.shortcuts.map(\.label).joined(separator: " · ")
                )
                Primary(L("Design anwenden"), "paintpalette") {
                    let imported = file.applying(to: g.look, controls: includeShortcuts)
                    var restored = imported
                    restored.setShell(.init(selection:g.studioShell.selection,lip:imported.spoiler,blackTrim:imported.trim),for:g.aliasID)
                    g.look = restored
                    g.camera(imported.camera)
                    selected = nil
                    g.announce(L("Design übernommen."), "checkmark")
                }
                StripeButton(L("Abbrechen")) { selected = nil }
            }
        }
        .fileExporter(
            isPresented: $exporting, document: DesignFile(g.look), contentType: .json,
            defaultFilename: "VoltLane-Design.json"
        ) { result in
            switch result {
            case .success: g.announce(L("Design gespeichert."), "checkmark")
            case .failure(let e):
                if (e as NSError).code != NSUserCancelledError {
                    g.announce(L("Das Design konnte nicht gespeichert werden."))
                }
            }
        }
        .fileImporter(isPresented: $selecting, allowedContentTypes: [.json]) { result in
            do {
                selected = nil
                includeShortcuts = false
                let url = try result.get()
                selected = try DesignFile.read(url)
            } catch {
                if (error as NSError).code != NSUserCancelledError {
                    g.announce((error as? SnowError)?.message ?? L("Die Designdatei ist nicht lesbar."))
                }
            }
        }
    }
}

private struct ColorMixer: View {
    @Binding var choice: String
    @ViewState private var tone = Pigment("FFFFFF")
    @ViewState private var typed = ""
    @ViewState private var origin = ""
    static let rainbow = (0...12).map { Color(hue: Double($0) / 12, saturation: 0.87, brightness: 1) }
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            channel(L("Farbton"), value: binding(\.hue), colors: Self.rainbow)
            channel(
                L("Sättigung"), value: binding(\.saturation),
                colors: [.white, Color(hue: tone.hue, saturation: 1, brightness: 1)])
            channel(
                L("Helligkeit"), value: binding(\.brightness),
                colors: [.black, Color(hue: tone.hue, saturation: tone.saturation, brightness: 1)])
            HStack(spacing: 8) {
                Circle().fill(Color(hex: choice)).overlay(Circle().strokeBorder(.white.opacity(0.25))).frame(
                    width: 26, height: 26)
                Text("#").foregroundStyle(Color.textSoft)
                TextField(
                    "RRGGBB",
                    text: Binding(
                        get: { typed },
                        set: { v in
                            typed = String(v.uppercased().filter { "0123456789ABCDEF".contains($0) }.prefix(6))
                            if DesignFile.hex(typed) {
                                choice = typed
                                tone = Pigment(typed)
                            }
                        })
                ).font(.system(size: 14, weight: .medium, design: .monospaced))
                    .textFieldStyle(.plain).autocorrectionDisabled().frame(width: 76)
                    .accessibilityLabel(L("Sechsstelliger Farbcode"))
                Spacer(minLength: 3)
                Button {
                    apply(origin)
                } label: {
                    Image(systemName: "arrow.uturn.backward").frame(width: 35, height: 39)
                }.disabled(origin.isEmpty || origin == choice).accessibilityLabel(L("Ausgangsfarbe wiederherstellen"))
            }.padding(.horizontal, 11).background(.white.opacity(0.058), in: Capsule()).padding(.top, 6)
        }.padding(.bottom, 5)
            .onAppear {
                origin = choice
                tone = Pigment(choice)
                typed = choice
            }
            .onChange(of: choice) { _, hex in
                if tone.hex != hex { tone = Pigment(hex) }
                if typed != hex { typed = hex }
            }
    }
    private func binding(_ part: WritableKeyPath<Pigment, Double>) -> Binding<Double> {
        Binding(
            get: { tone[keyPath: part] },
            set: { value in
                var next = tone
                next[keyPath: part] = value
                if next != tone { tone = next }
                let hex = next.hex
                if typed != hex { typed = hex }
                if choice != hex { choice = hex }
            })
    }
    func apply(_ hex: String) {
        guard DesignFile.hex(hex) else { return }
        tone = Pigment(hex)
        if choice != hex { choice = hex }
        typed = hex
    }
    func channel(_ title: String, value: Binding<Double>, colors: [Color]) -> some View {
        HStack(spacing: 10) {
            Text(title).font(.sf(12, .medium)).foregroundStyle(Color.textSoft).frame(width: 65, alignment: .leading)
            GeometryReader { geo in
                let length = max(1, geo.size.width - 20)
                ZStack(alignment: .leading) {
                    Capsule().fill(LinearGradient(colors: colors, startPoint: .leading, endPoint: .trailing))
                        .overlay(Capsule().strokeBorder(.white.opacity(0.15))).frame(height: 11)
                    Circle().fill(.black.opacity(0.16)).overlay(Circle().strokeBorder(.white, lineWidth: 3))
                        .shadow(color: .black.opacity(0.42), radius: 3, y: 1).frame(width: 20, height: 20)
                        .offset(x: length * value.wrappedValue)
                }.frame(width: geo.size.width, height: geo.size.height)
                    .contentShape(Rectangle())
                    .onTapGesture { point in
                        value.wrappedValue = min(1, max(0, (point.x - 10) / length))
                    }
                    .simultaneousGesture(
                        DragGesture(minimumDistance: 6).onChanged { event in
                            guard abs(event.translation.width) > abs(event.translation.height) else { return }
                            value.wrappedValue = min(1, max(0, (event.location.x - 10) / length))
                        })
            }.frame(height: 44)
        }.accessibilityElement(children: .ignore).accessibilityLabel(title)
            .accessibilityValue(amount(value.wrappedValue * 100, "%"))
            .accessibilityAdjustableAction { d in
                value.wrappedValue = max(0, min(1, value.wrappedValue + (d == .increment ? 0.02 : -0.02)))
            }
    }
}

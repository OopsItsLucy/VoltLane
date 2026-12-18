import Foundation

/// A proposal for the studio only. Ignore unfamiliar codes rather than
/// interpreting a missing field as "off", black paint or a standard wheel.
struct VehicleStyle: Equatable {
    enum Field: String, CaseIterable, Identifiable {
        case paint, wheels, seats, trim, spoiler
        var id: String { rawValue }
        var title: String {
            switch self {
            case .paint: return L("Lack")
            case .wheels: return L("Felgen")
            case .seats: return L("Innenraum")
            case .trim: return L("Schwarze Zierleisten")
            case .spoiler: return L("Carbon-Spoilerlippe")
            }
        }
    }
    let paint: String?
    let wheels: WheelStyle?
    let seats: String?
    let trim: Bool?
    let spoiler: Bool?
    var fields: [Field] { Field.allCases.filter { label($0) != nil } }
    func label(_ field: Field) -> String? {
        switch field {
        case .paint: return paint.map { color in Look.paints.first { $0.1 == color }?.0 ?? "#" + color }
        case .wheels: return wheels.map { WheelDesign($0).title }
        case .seats: return seats.map { $0 == "222428" ? L("Schwarz") : ($0 == "F1F1E9" ? L("Schnee") : L("Sand")) }
        case .trim: return trim.map { $0 ? L("An") : L("Aus") }
        case .spoiler: return spoiler.map { $0 ? L("An") : L("Aus") }
        }
    }

    private static let paints: [String: String] = [
        "pearlwhite": "F3F6FC", "pearlwhitemulticoat": "F3F6FC", "pearl": "F3F6FC", "white": "FFFFFF",
        "solidwhite": "F8F9FB", "black": "111419", "solidblack": "111419", "diamondblack": "11131C",
        "obsidianblack": "14151D", "metallicblack": "1C2027", "silvermetallic": "A3AAB1", "silver": "A3AAB1",
        "midnightsilver": "414752", "midnightsilvermetallic": "414752", "steelgrey": "50545D", "grey": "50545D",
        "stealthgrey": "373D47", "stealthgray": "373D47", "quicksilver": "AAADB1", "lunarsilver": "BBC1CA",
        "silkroadsilver": "A8A299", "deepblue": "123368", "deepbluemetallic": "123368", "blue": "123368",
        "glacierblue": "78A8BE", "frostblue": "9CBED7", "marineblue": "203C5E", "coastalblue": "638DA8",
        "redmulticoat": "B11424", "red": "B11424", "ultrared": "990D27", "garnetred": "8F2029",
        "midnightcherryred": "660D22",
    ]
    private static func resolve(_ key: String, caps: Bool?) -> WheelStyle? {
        switch key {
        case "pinwheel18", "aero18", "aero": return caps == false ? .aero : .aeroCover
        case "pinwheel18capkit", "aero18capkit": return .aero
        case "pinwheelrefresh18", "aerorefresh18", "aerov218": return caps == false ? .aero : .aeroRefresh
        case "stiletto19", "sport19", "aeroturbine19": return .stiletto19
        case "stilettorefresh19", "sportrefresh19", "sportv219": return .sportRefresh
        case "stiletto20", "sport20": return .stiletto20
        case "stiletto20dark", "stiletto20darkstaggered", "stiletto20darksquare": return .stilettoDark
        case "gemini19", "gemini19square", "gemini19staggered", "apollo19":
            return caps == false ? .gemini : .geminiCover
        case "gemini19dark", "apollo19metallicshadow": return .geminiDark
        case "apollo19capkit": return .gemini
        case "uberturbine20gunpowder", "uberturbine20", "uberturbine20black", "uberturbine": return .uberturbine
        case "zerog20", "zerog20gunpowder": return .zeroG
        case "glider18", "photon18": return caps == false ? .photon : .photonCover
        case "photon18capkit": return .photon
        case "prismata18": return caps == false ? .prismata : .prismataCover
        case "nova19", "helix19": return .nova
        case "nova19dark", "nova19zerog": return .novaDark
        case "warp19", "wishbone19staggered": return .warp19
        case "warp20", "wishbone20staggered": return caps == true ? .warpAero : .warp20
        default: return nil
        }
    }
    static func radio(_ data: Data, model3: Bool) -> Self? {
        guard !data.isEmpty, data.count <= 2048,
            let reply = try? JSONSerialization.jsonObject(with: data) as? Fields, reply.count == 1,
            let options = reply["vehicle_config"] as? Fields
        else { return nil }
        return Self(options, model3: model3)
    }

    init?(_ config: Fields, model3: Bool) {
        func value(_ key: String) -> String {
            guard let text = config[key] as? String, text.utf8.count <= 64 else { return "" }
            return text.lowercased().replacingOccurrences(of: "ü", with: "u")
                .filter { $0.isASCII && ($0.isLetter || $0.isNumber) }
        }
        let custom = (config["paint_color_override"] as? String ?? "").uppercased()
        let color = custom.hasPrefix("#") ? String(custom.dropFirst()) : custom
        paint = DesignFile.hex(color) ? color : Self.paints[value("exterior_color")]
        wheels = model3 ? Self.resolve(value("wheel_type"), caps: config["wheel_caps_on"] as? Bool) : nil
        switch value("interior_trim_type") {
        case "black", "allblack", "blackconsole2", "carbonblack", "ebonyblack": seats = "222428"
        case "white", "whiteconsole2", "blackandwhite", "carbonwhite", "walnutwhite": seats = "F1F1E9"
        case "cream", "walnutcream", "carboncream": seats = "A78A65"
        default: seats = nil
        }
        let override = value("exterior_trim_override")
        switch override.isEmpty ? value("exterior_trim_type") : override {
        case "chrome", "standardchrome": trim = false
        case "black", "satinblack": trim = true
        default: trim = nil
        }
        switch value("spoiler_type") {
        case "none", "nospoiler": spoiler = false
        case "passive", "carbon", "carbonfiber", "performance": spoiler = model3 ? true : nil
        default: spoiler = nil
        }
        guard !fields.isEmpty else { return nil }
    }
    func applying(_ selected: Set<Field>, to base: Look) -> Look {
        var copy = base
        if let paint, selected.contains(.paint) { copy.paint = paint }
        if let wheels, selected.contains(.wheels) {
            copy.wheelModel = WheelDesign(wheels)
            copy.wheels = wheels.tint
        }
        if let seats, selected.contains(.seats) { copy.seats = seats }
        if let trim, selected.contains(.trim) { copy.trim = trim }
        if let spoiler, selected.contains(.spoiler) { copy.spoiler = spoiler }
        return copy
    }
}

struct StyleProposal: Identifiable {
    let id = UUID()
    enum Origin { case radio, fleet }
    let source: Origin
    let received: Date
    let style: VehicleStyle
    let owner: String
    let vin: String
    func matches(_ token: SessionToken?) -> Bool {
        guard let token, token.provider == .tesla, !owner.isEmpty else { return false }
        return token.vin == vin && owner == token.identity
    }
}

extension Fleet {
    /// Explicit configuration check. It has no location, control or wake
    /// request and never substitutes for the app's normal telemetry.
    static func style(_ session: SessionToken) async throws -> VehicleStyle? {
        try validate(session)
        guard validVIN(session.vin) else { throw SnowError(L("Bitte zuerst einen Tesla auswählen.")) }
        let reply = try await Transport.json(
            session.region + "/api/1/vehicles/" + session.vin + "/vehicle_data?endpoints=vehicle_config",
            token: session.access)
        guard let row = reply["response"] as? Fields, (row["vin"] as? String ?? session.vin) == session.vin,
            let data = row["vehicle_config"] as? Fields
        else { return nil }
        return VehicleStyle(data, model3: model(session.vin) == "Model 3")
    }
}

@MainActor extension Garage {
    var currentProposal: StyleProposal? {
        guard isFleet, let styleProposal, styleProposal.matches(fleetToken),
            styleProposal.vin == vehicle.carID, styleProposal.owner == vehicle.owner
        else { return nil }
        return styleProposal
    }

    func receivedStyle(_ suggestion: VehicleStyle?, from origin: StyleProposal.Origin, for token: SessionToken) {
        guard isFleet, token.vin == vehicle.carID, let owner = token.identity, owner == vehicle.owner, !owner.isEmpty,
            fleetToken?.vin == token.vin, fleetToken?.identity == owner
        else { return }
        guard let suggestion else {
            styleMessage = L("Keine passenden Designangaben erhalten. Du kannst alles selbst auswählen.")
            return
        }
        styleProposal = StyleProposal(source: origin, received: Date(), style: suggestion, owner: owner, vin: token.vin)
        styleMessage = ""
    }

    func useStyle(_ proposal: StyleProposal, fields: Set<VehicleStyle.Field>) {
        guard let current = currentProposal, current.id == proposal.id, !fields.isEmpty else { return }
        var updated = current.style.applying(fields, to: look)
        var body = studioShell
        if fields.contains(.spoiler),let flag = current.style.spoiler { body.lip = flag }
        if fields.contains(.trim),let flag = current.style.trim { body.blackTrim = flag }
        if body != studioShell { updated.setShell(body,for:aliasID) }
        look = updated
        camera(fields.contains(.wheels) ? .side : .studio)
    }

    /// The user chooses Fleet explicitly. A missing Bluetooth field never
    /// starts a network fallback. Always check wake state before a live read.
    func cancelStyleRead() {
        #if os(iOS) && !LOCAL_VERIFICATION
            nearby.cancelStyle()
        #endif
        readingRadioStyle = false
        if let request = readingFleetStyle, epoch == request {
            connectionWork?.cancel()
            connectionWork = nil
            connecting = false
            epoch = UUID()
        }
        readingFleetStyle = nil
        styleMessage = ""
    }

    func requestFleetStyle() {
        guard isFleet, sceneActive, foreground, let original = fleetToken, !networkBusy, !readingRadioStyle,
            original.vin == vehicle.carID, original.identity == vehicle.owner, Fleet.validVIN(original.vin)
        else { return }
        guard Date() >= nextAllowedFetch else {
            styleMessage = L("Nächster Abruf in {0} s.", max(1, Int(ceil(nextAllowedFetch.timeIntervalSinceNow))))
            return
        }
        let id = UUID()
        epoch = id
        readingFleetStyle = id
        nextAllowedFetch = Date().addingTimeInterval(10)
        connecting = true
        styleProposal = nil
        styleMessage = L("Prüfe den Fahrzeugstatus …")
        connectionWork = Task {
            defer {
                if id == epoch {
                    connecting = false
                    connectionWork = nil
                    readingFleetStyle = nil
                }
            }
            do {
                let token = try await activeToken(original, epoch: id)
                let state = try await Fleet.status(token)
                guard !Task.isCancelled, id == epoch, sceneActive, foreground else { return }
                guard state.status == "online" else {
                    styleMessage = L("Das Auto ist nicht online. Versuche es später, wenn es wach ist.")
                    return
                }
                let suggestion = try await Fleet.style(token)
                guard !Task.isCancelled, id == epoch, sceneActive, foreground else { return }
                receivedStyle(suggestion, from: .fleet, for: token)
            } catch {
                guard !Task.isCancelled, id == epoch else { return }
                if (error as? SnowError)?.status == 429 { nextAllowedFetch = Date().addingTimeInterval(900) }
                styleMessage = L("Das Design konnte nicht gelesen werden. Deine Auswahl bleibt erhalten.")
            }
        }
    }
}

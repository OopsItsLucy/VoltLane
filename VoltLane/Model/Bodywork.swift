import Foundation

/// Studio identifiers only. No value from this file selects a vehicle for
/// pairing, identity, authorisation, region routing or any command.
enum BodySeries: String, CaseIterable, Codable, Hashable {
    case classic3, highland, originalY, juniper, standardY, longY
    case noseS, classicS, refreshS, classicX, refreshX, truck
    var family: String {
        switch self {
        case .classic3, .highland: return "Model 3"
        case .originalY, .juniper, .standardY, .longY: return "Model Y"
        case .noseS, .classicS, .refreshS: return "Model S"
        case .classicX, .refreshX: return "Model X"
        case .truck: return "Cybertruck"
        }
    }
    var name: String {
        switch self {
        case .classic3: return "2017–2023"
        case .highland: return "Highland"
        case .originalY: return "2020–2025"
        case .juniper: return "Juniper · Premium"
        case .standardY: return "Juniper · Standard"
        case .longY: return "Juniper · L"
        case .noseS: return "2012–2016"
        case .classicS: return "2016–2020"
        case .classicX: return "2015–2020"
        case .refreshX, .refreshS: return "2021+"
        case .truck: return "Cybertruck"
        }
    }
    var editions: [BodyEdition] {
        switch self {
        case .standardY, .longY: return [.base]
        case .refreshS, .refreshX: return [.base,.plaid]
        case .truck: return [.base,.beast]
        default: return [.base,.performance]
        }
    }
    var isX: Bool { self == .classicX || self == .refreshX }
    var canFitLip: Bool { self != .truck && !isX }
    var darkTrim: Bool { [.highland,.originalY,.juniper,.standardY,.longY,.refreshS,.refreshX,.truck].contains(self) }
}
enum BodyEdition: String, Codable, CaseIterable {
    case base, performance, plaid, beast
    var name: String {
        switch self {
        case .base: return L("Serie")
        case .performance: return "Performance"
        case .plaid: return "Plaid"
        case .beast: return "Cyberbeast"
        }
    }
}

struct BodyFit: Codable, Equatable {
    var series: BodySeries
    var edition: BodyEdition = .base
    var valid: Bool { series.editions.contains(edition) }
    var title: String {
        var tail = series == .truck ? "" : series == .juniper && edition == .performance ? "Juniper" : series.name
        if edition != .base { tail += (tail.isEmpty ? "" : " · ") + edition.name }
        return series.family + (tail.isEmpty ? "" : " · " + tail)
    }
    var factoryBrake: String {
        edition == .performance || edition == .plaid ? "D72129" : "DCE0E5"
    }
    var recommendedWheel: WheelStyle {
        switch series {
        case .classic3: return edition == .performance ? .stiletto20 : .aeroCover
        case .highland: return edition == .performance ? .warp20 : .photonCover
        case .originalY: return edition == .performance ? .uberturbine21 : .geminiCoverY
        case .juniper: return edition == .performance ? .arachnidY : .crossflow
        case .standardY: return .aperture
        case .longY: return .machina19
        case .noseS: return edition == .performance ? .turbine21 : .cyclone
        case .classicS: return edition == .performance ? .twinTurbine : .slipstream19
        case .refreshS: return edition == .plaid ? .arachnidS : .tempest
        case .classicX: return edition == .performance ? .turbine22 : .slipstream20
        case .refreshX: return edition == .plaid ? .turbineBlack22 : .cyberstream
        case .truck: return edition == .beast ? .cyberCover : .core20
        }
    }

    /// Year codes cover the production years of these models. Generation
    /// boundaries overlap in some markets. A matching explicit configuration
    /// outranks the year. A marketing name or custom alias never decides.
    static func modelYear(_ vin: String) -> Int? {
        guard Fleet.validVIN(vin) else { return nil }
        return Array("ABCDEFGHJKLMNPRSTVWXY").firstIndex(of: Array(vin)[9]).map { 2010 + $0 }
    }
    static func inferred(_ vin: String, config: Fields = [:]) -> BodyFit? {
        guard Fleet.validVIN(vin) else { return nil }
        let chars = Array(vin)
        let year = modelYear(vin)
        let motor = chars[7]
        func code(_ key: String) -> String {
            guard let s = config[key] as? String, s.utf8.count < 90 else { return "" }
            return s.lowercased().filter { $0.isASCII && ($0.isLetter || $0.isNumber) }
        }
        let family = code("car_type"), trim = code("trim_badging")
        let wheels = code("wheel_type"), badge = code("performance_package")
        let perf = ["performance","p3d","p74d","p3dl","p100d","p90d","p85d","p85"].contains(trim) ||
                   ["performance","performanceupgrade"].contains(badge)
        let plaid = ["plaid","plaidplus"].contains(trim)
        switch chars[3] {
        case "3":
            let modern = family.contains("highland") ||
                ["photon","warp","nova","glider","helix","prismata","wishbone"].contains(where:{ wheels.hasPrefix($0) }) || motor == "T" || (year ?? 0) >= 2024
            return .init(series:modern ? .highland : .classic3,
                         edition:perf || motor == "C" || motor == "T" ? .performance : .base)
        case "Y":
            let premium = family.contains("juniper") || family == "modelyrefresh" ||
                ["crossflow","helix","helix2","araxy","arachnid","spider","m53","machina","supernova"].contains(where:{ wheels.hasPrefix($0) })
            let legacy = ["gemini","induction","uberturbine","apollo"].contains(where:{ wheels.hasPrefix($0) })
            let modern = premium || (!legacy && (year ?? 0) >= 2025)
            let performance = perf || motor == "F" || motor == "L"
            if !performance {
                if ["modelyl","modelylong","juniperl"].contains(family) || wheels.hasPrefix("machina") { return .init(series:.longY) }
                if family == "modelystandard" || family == "juniperstandard" ||
                   wheels.hasPrefix("aperture") || (modern && ["standard","standardrangebase"].contains(trim)) {
                    return .init(series:.standardY)
                }
            }
            return .init(series:modern ? .juniper : .originalY,edition:performance ? .performance : .base)
        case "S", "X":
            let x = chars[3] == "X"
            let refresh = plaid || motor == "6" || family.contains("palladium") || (year ?? 0) >= 2021
            if refresh { return .init(series:x ? .refreshX : .refreshS,edition:plaid || motor == "6" ? .plaid : .base) }
            return .init(series:x ? .classicX : ((year ?? 2019)<2016 ? .noseS : .classicS),edition:perf ? .performance : .base)
        case "C": return .init(series:.truck,edition:motor == "E" || trim == "cyberbeast" ? .beast : .base)
        default: return nil
        }
    }
}

struct CoachworkChoice: Codable, Equatable {
    var selection: BodyFit?
    var lip: Bool?
    var blackTrim: Bool?
    var winter: WinterMode?
    var earlyConsole: Bool?
    var valid: Bool { selection?.valid != false }
}

struct BodyEvidence: Codable, Equatable {
    var fit: BodyFit
    var wheel: WheelStyle?
    var darkTrim: Bool?
    var lip: Bool?
    var rightHandDrive: Bool?
    init?(_ vin: String, _ config: Fields?) {
        guard let config, !config.isEmpty, let fit = BodyFit.inferred(vin,config:config) else { return nil }
        self.fit = fit
        let appearance = VehicleStyle(config, model3: fit.series.family == "Model 3", family: fit.series.family)
        wheel = appearance?.wheels
        darkTrim = appearance?.trim
        lip = appearance?.spoiler
        rightHandDrive = config["rhd"] as? Bool
    }
}

extension Look {
    func shell(_ profile:String?) -> CoachworkChoice {
        guard let fit = vehicleBody?[profile ?? "demo"], fit.valid else { return CoachworkChoice() }
        return fit
    }
    mutating func setShell(_ fit:CoachworkChoice, for profile:String?) {
        guard fit.valid else { return }
        var copy = vehicleBody ?? [:]
        copy[profile ?? "demo"] = fit
        vehicleBody = copy
    }
}

@MainActor extension Garage {
    var bodyEvidence: BodyEvidence? {
        guard isFleet, let id = aliasID else { return nil }
        return look.recognizedBody?[id]
    }
    func learnBody(_ car:Telemetry) {
        guard let info = car.bodyEvidence, let token = fleetToken, isFleet, let id = aliasID,
              !car.snapshotOnly, token.vin == car.carID, car.owner == token.identity,
              info.fit.valid, info != look.recognizedBody?[id] else { return }
        var map = look.recognizedBody ?? [:]
        map[id] = info
        look.recognizedBody = map
    }
    var studioShell: CoachworkChoice {
        get { look.shell(aliasID) }
        set {
            guard newValue != studioShell, newValue.valid else { return }
            var next = look
            next.setShell(newValue,for:aliasID)
            if let value = newValue.lip { next.spoiler = value }
            if let value = newValue.blackTrim { next.trim = value }
            look = next
        }
    }
    var inferredBody: BodyFit? {
        if isDemo { return BodyFit(series:.classic3) }
        return bodyEvidence?.fit ?? BodyFit.inferred(fleetToken?.vin ?? vehicle.carID)
    }
    var shownBody: BodyFit {
        studioShell.selection ?? inferredBody ?? BodyFit(series:.classic3)
    }
    var shownLip: Bool {
        guard shownBody.series.canFitLip else { return false }
        if let value = studioShell.lip { return value }
        if shownBody.edition != .base { return true }
        return studioShell.selection == nil && bodyEvidence?.lip == true
    }
    var earlyConsole: Bool {
        let series = shownBody.series
        guard series == .classic3 || series == .originalY else { return false }
        if let choice = studioShell.earlyConsole { return choice }
        if isFleet, inferredBody?.series == series, let year = BodyFit.modelYear(fleetToken?.vin ?? vehicle.carID) {
            return year < 2021
        }
        return series == .classic3
    }
    var shownTrim: Bool {
        studioShell.blackTrim ?? (studioShell.selection == nil ? bodyEvidence?.darkTrim : nil) ?? shownBody.series.darkTrim
    }
    var shownWheels: WheelDesign {
        if look.wheelModel.style != .standard { return look.wheelModel }
        if let wheel = bodyEvidence?.wheel, studioShell.selection == nil { return WheelDesign(wheel) }
        return WheelDesign(shownBody.recommendedWheel)
    }
    var shownRimTint: String {
        look.wheelModel.style == .standard && look.wheels == WheelStyle.standard.tint
            ? shownWheels.style.tint : look.wheels
    }
    var wheelPreview: Look {
        var copy = look
        copy.wheelModel = shownWheels
        copy.wheels = shownRimTint
        return copy
    }
    func restoreFactoryWheels() {
        var copy = look
        copy.wheelModel = WheelDesign()
        copy.wheels = WheelStyle.standard.tint
        look = copy
    }
    func chooseBody(_ display: BodyFit?) {
        guard display?.valid != false else { return }
        let changed = studioShell.selection != display
        let console = display?.series == shownBody.series ? studioShell.earlyConsole : nil
        studioShell = CoachworkChoice(selection:display, winter:studioShell.winter, earlyConsole: console)
        if changed && look.wheelModel.style != .photo { restoreFactoryWheels() }
        camera(.studio)
    }
}

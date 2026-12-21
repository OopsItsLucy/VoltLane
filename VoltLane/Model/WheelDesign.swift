import Foundation

/// Visual presets for the studio. Wheel fitment can vary by year and market.
enum WheelStyle: String, Codable, Hashable, Identifiable, CaseIterable, Sendable {
    case standard
    case aero, aeroCover, aeroRefresh, stiletto19, sportRefresh, stiletto20, stilettoDark
    case gemini, geminiCover, geminiDark, uberturbine, zeroG
    case nova, novaDark, photon, photonCover, prismata, prismataCover, warp19, warp20, warpAero
    case geminiY, geminiCoverY, geminiDarkY, induction, uberturbine21
    case aperture, crossflow, crossflowBare, helix20, machina19, arachnidY
    case cyclone, slipstream19, turbine21, twinTurbine, tempest, cardenio, arachnidS, magnetite, velarium
    case slipstream20, turbine22, cyberstream, turbineBlack22, halo22, riptide20
    case core20, cyber20, cyberCover
    case turbine13, photo

    var id: String { rawValue }
    static let classic: [Self] = [
        .aero, .aeroCover, .aeroRefresh, .stiletto19, .sportRefresh, .stiletto20,
        .stilettoDark, .gemini, .geminiCover, .geminiDark, .uberturbine, .zeroG,
    ]
    static let refresh: [Self] = [
        .photon, .photonCover, .prismata, .prismataCover, .nova, .novaDark, .warp19, .warp20, .warpAero,
    ]
    static let originalY: [Self] = [.geminiY, .geminiCoverY, .geminiDarkY, .induction, .uberturbine21]
    static let refreshY: [Self] = [.aperture, .crossflow, .crossflowBare, .helix20, .machina19, .arachnidY]
    static let modelS: [Self] = [.cyclone, .slipstream19, .turbine21, .twinTurbine, .tempest, .cardenio, .arachnidS, .magnetite, .velarium]
    static let modelX: [Self] = [.slipstream20, .turbine22, .cyberstream, .turbineBlack22, .halo22, .riptide20]
    static let truck: [Self] = [.core20, .cyber20, .cyberCover]
    var title: String {
        switch self {
        case .geminiY: return "Gemini"
        case .geminiCoverY: return "Gemini · " + L("Blende")
        case .geminiDarkY: return "Gemini Dark"
        case .induction: return "Induction"
        case .uberturbine21: return "Überturbine"
        case .aperture: return "Aperture"
        case .crossflow: return "Crossflow · " + L("Blende")
        case .crossflowBare: return "Crossflow"
        case .helix20: return "Helix 2.0"
        case .machina19: return "Machina"
        case .arachnidY: return "Arachnid 2.0"
        case .cyclone: return "Cyclone"
        case .slipstream19, .slipstream20: return "Slipstream"
        case .turbine21, .turbine22: return "Turbine"
        case .twinTurbine: return "Twin Turbine"
        case .tempest: return "Tempest"
        case .cardenio: return "Cardenio"
        case .arachnidS: return "Arachnid"
        case .magnetite: return "Magnetite"
        case .velarium: return "Velarium"
        case .cyberstream: return "Cyberstream"
        case .turbineBlack22: return "Turbine Black"
        case .halo22: return "Halo"
        case .riptide20: return "Riptide"
        case .core20: return "Core"
        case .cyber20: return "Cyber"
        case .cyberCover: return "Cyber · " + L("Blende")
        case .standard: return "VoltLane"
        case .aero: return "Aero"
        case .aeroCover: return "Aero · " + L("Blende")
        case .aeroRefresh: return "Aero 2.0"
        case .stiletto19, .stiletto20: return "Stiletto"
        case .sportRefresh: return "Sport 2.0"
        case .stilettoDark: return "Stiletto Dark"
        case .gemini: return "Gemini"
        case .geminiDark: return "Gemini Dark"
        case .geminiCover: return "Gemini · " + L("Blende")
        case .uberturbine: return "Überturbine"
        case .zeroG: return "Zero-G"
        case .nova: return "Nova"
        case .novaDark: return "Nova · Zero G"
        case .photon: return "Photon"
        case .photonCover: return "Photon · " + L("Blende")
        case .prismata: return "Prismata"
        case .prismataCover: return "Prismata · " + L("Blende")
        case .warp19, .warp20: return "Warp"
        case .warpAero: return "Warp · Aero"
        case .turbine13: return L("Turbine") + " 13"
        case .photo: return L("Eigene Felge")
        }
    }
    var inches: Int {
        switch self {
        case .geminiY, .geminiCoverY, .geminiDarkY, .crossflow, .crossflowBare, .machina19, .cyclone, .slipstream19, .tempest, .cardenio, .magnetite: return 19
        case .induction, .helix20, .slipstream20, .cyberstream, .riptide20, .core20, .cyber20, .cyberCover: return 20
        case .uberturbine21, .arachnidY, .turbine21, .twinTurbine, .arachnidS, .velarium: return 21
        case .aperture: return 18
        case .turbine22, .turbineBlack22, .halo22: return 22
        case .aero, .aeroCover, .aeroRefresh, .photon, .photonCover, .prismata, .prismataCover: return 18
        case .stiletto19, .sportRefresh, .gemini, .geminiCover, .geminiDark, .nova, .novaDark, .warp19, .photo:
            return 19
        default: return 20
        }
    }
    var tint: String {
        switch self {
        case .geminiY: return "A6ABB3"
        case .geminiCoverY: return "C7CACE"
        case .geminiDarkY: return "464850"
        case .induction: return "494C53"
        case .uberturbine21: return "53565D"
        case .aperture: return "41434B"
        case .crossflow: return "4C4D54"
        case .crossflowBare: return "51545C"
        case .helix20: return "A9ADB3"
        case .machina19: return "BCC0C5"
        case .arachnidY: return "606369"
        case .cyclone: return "BBC0C8"
        case .slipstream19, .slipstream20: return "B6BDC7"
        case .turbine21: return "BCC1C9"
        case .twinTurbine: return "6C7079"
        case .tempest: return "9DA1AC"
        case .cardenio: return "6A6D75"
        case .arachnidS: return "565962"
        case .magnetite: return "6B6F76"
        case .velarium: return "61636A"
        case .turbine22: return "C2C5CB"
        case .cyberstream: return "55575E"
        case .turbineBlack22: return "50535B"
        case .halo22: return "585C65"
        case .riptide20: return "64676F"
        case .core20, .cyber20: return "51545A"
        case .cyberCover: return "484A51"
        case .aero, .geminiDark, .photon: return "606269"
        case .aeroCover, .aeroRefresh: return "70727B"
        case .photonCover: return "5C5D65"
        case .geminiCover, .gemini, .stiletto19, .stiletto20, .sportRefresh, .nova: return "BFC4CA"
        case .uberturbine, .stilettoDark, .novaDark: return "50535B"
        case .zeroG: return "838995"
        case .prismata, .prismataCover, .warpAero, .warp19, .warp20: return "3B3D45"
        case .standard, .turbine13, .photo: return "A3ABB3"
        }
    }
    var dish: Int {
        switch self {
        case .geminiY, .crossflowBare, .slipstream19, .cardenio, .slipstream20: return 43
        case .geminiCoverY, .geminiDarkY: return 16
        case .induction, .turbine21, .turbine22, .turbineBlack22: return 51
        case .uberturbine21, .twinTurbine: return 56
        case .aperture: return 14
        case .crossflow, .tempest: return 17
        case .helix20: return 48
        case .machina19: return 24
        case .arachnidY: return 61
        case .cyclone: return 47
        case .arachnidS: return 59
        case .magnetite: return 46
        case .velarium: return 35
        case .cyberstream: return 42
        case .halo22: return 45
        case .riptide20: return 41
        case .core20: return 13
        case .cyber20: return 36
        case .cyberCover: return 11
        case .warp19, .warp20, .warpAero, .zeroG: return 68
        case .uberturbine, .turbine13: return 56
        case .aeroCover, .aeroRefresh, .photonCover, .geminiCover, .prismataCover: return 16
        default: return 43
        }
    }
}

struct WheelDesign: Codable, Equatable, Sendable {
    var style: WheelStyle
    var diameter: Int
    var depth: Int
    var shape: SpokeShape?
    var invert = false
    var mirror = false
    var threshold = 8
    // Missing values keep existing files compatible and let a new photo
    // decide between precise straight edges and the free-form silhouette.
    var straight: Bool?
    var silverBrake: Bool?
    var isStraight: Bool { style == .photo && (straight ?? (shape?.walls != nil)) }
    var hasSilverBrake: Bool { style == .photo && (silverBrake ?? (shape?.walls != nil)) }

    init(_ style: WheelStyle = .standard, shape: SpokeShape? = nil) {
        self.style = style
        diameter = style.inches
        depth = style.dish
        self.shape = shape
    }
    var valid: Bool {
        guard (18...22).contains(diameter), (0...100).contains(depth), (4...12).contains(threshold) else {
            return false
        }
        if style == .photo {
            guard (18...20).contains(diameter), let shape, shape.valid else { return false }
            return isStraight || !shape.tracks(inverted: invert, threshold: threshold).isEmpty
        }
        return shape == nil && straight == nil && silverBrake == nil && diameter == style.inches
            && depth == style.dish && !invert && !mirror && threshold == 8
    }
    var title: String { style == .standard ? style.title : style.title + " · \(diameter)″" }
}

/// Polar cross sections shared by SwiftUI and the Three.js mesh builder.
/// Every station contains the radius, clockwise angle and half aperture
/// (thousandths of a radius / radian). Closed faces get depth in the renderer.
struct WheelForm: Encodable, Sendable {
    struct Band: Encodable, Sendable {
        let n, finish, lean, z: Int
        let rows: [[Int]]
    }
    let size: Int
    let depth: Int
    var bands: [Band] = []
    var covered = false
    var studs = false
    var shell = false
    var straight: Bool?
    var silverBrake: Bool?
    var pattern: String?

    mutating func band(
        _ count: Int, _ finish: Int = 0, lean: Int = 0, z: Int = 0,
        start: Double = 0.21, end: Double = 0.985,
        profile: (Double, Double) -> (Double, Double)
    ) {
        let stations = (0..<SpokeShape.rows).map { j -> [Int] in
            let t = Double(j) / Double(SpokeShape.rows - 1)
            let r = start + (end - start) * t
            let (angle, half) = profile(t, r)
            return [r, angle, max(0.008, min(.pi / Double(count), half))].map { Int(($0 * 1000).rounded()) }
        }
        bands.append(Band(n: count, finish: finish, lean: lean, z: z, rows: stations))
    }
}

extension WheelDesign {
    var form: WheelForm {
        var f = WheelForm(size: diameter, depth: depth)
        f.pattern = style.rawValue
        func ease(_ x: Double) -> Double {
            let b = max(0, min(1, x))
            return b * b * (3 - 2 * b)
        }
        let sides = [-1.0, 1.0]
        switch style {
        case .standard:
            // Thumbnail only. The standard style keeps the original meshes.
            f.band(10, lean: 2) { t, r in (0.18 * t, 0.043 / r + 0.042 * t) }
        case .aero, .stiletto19, .stiletto20, .stilettoDark, .sportRefresh:
            let broader = style == .aero || style == .sportRefresh
            for sign in sides {
                f.band(5, lean: sign > 0 ? 2 : -2) { t, r in
                    let a = 0.045 + 0.255 * (1 - exp(-4.3 * t))
                    let w = 0.032 / r + (broader ? 0.119 : 0.085) * pow(t, 1.55)
                    return (sign * a - 0.08 * t, w + (sign > 0 ? 0.009 : 0))
                }
            }
        case .aeroCover, .aeroRefresh, .geminiCover:
            f.covered = true
            let n = 5
            let step = Double.pi * 2 / Double(n)
            let sweep = style == .geminiCover ? 0.26 : (style == .aeroCover ? 0.14 : 0.055)
            let opening = style == .aeroRefresh ? 0.71 : 0.56
            f.band(n, 1, z: -5, start: 0.11) { t, _ in (-sweep * t, step * (0.5 - 0.134 * ease(t * 2.7))) }
            f.band(n, 1, z: -6, start: 0.11, end: 0.48) { _, _ in (step * 0.5, step * 0.23) }
            f.band(n, lean: style == .geminiCover ? 10 : 5, z: 1, start: 0.13) { t, _ in
                (-sweep * t + step * (0.09 - 0.12 * t), step * opening * (0.18 + 0.32 * ease(t * 1.35)))
            }
            f.band(n, 1, z: -4, start: 0.89) { _, _ in (step / 2 - sweep, step * 0.15) }
        case .gemini, .geminiDark:
            f.band(5, lean: 2) { t, r in (0.08 * t, 0.082 / r + 0.19 * t) }
        case .uberturbine, .turbine13:
            let n = style == .uberturbine ? 11 : 13
            f.band(n, lean: 10) { t, r in
                let s = 11 / Double(n)
                return (s * (0.12 * sin(t * 4.4) - 0.07 * t), s * (0.044 / r + 0.156 * pow(t, 2.1)))
            }
case .photonCover:
            // Seven satin sails with a separate piano-black return. The small
            // tapered vents stop at the rim, they are not full-height spokes.
            f.covered = true
            let pitch = Double.pi / 7
            f.band(7, 1, z: -6, start: 0.12, end: 0.47) { _,_ in (0, pitch) }
            f.band(7, 1, z: -6, start: 0.855, end: 0.998) { _,_ in (0, pitch) }
            f.band(7, 1, z: -4, start: 0.13, end: 0.999) { t,r in
                let aperture = (0.046 + 0.016 * t) * ease((r - 0.415) * 14) * ease((0.89 - r) * 22)
                return (pitch + 0.066 * (1 - t) - 0.023, pitch - aperture)
            }
            f.band(7, lean: 2, z: 2, start: 0.21, end: 0.996) { t,r in
                let offset = 0.087 * (1 - t) - 0.018
                return (pitch + offset, (0.245 + 0.04 * t) * (0.28 + 0.72 * ease((r - 0.21) * 4.7)))
            }
        case .photon:
            for sign in sides {
                f.band(7, lean: sign > 0 ? 1 : -1, start: 0.224) { t,r in
                    let fork = ease((r - 0.265) / 0.17)
                    let a = 0.071 + 0.113 * fork + 0.047 * t
                    return (sign * a, 0.038 / r + 0.036 * pow(t, 12) + 0.034 * (1 - fork))
                }
            }
        case .geminiY, .cardenio:
            for sign in sides {
                f.band(7, lean: sign > 0 ? 2 : -2) { t,r in
                    let reach = ease((r - (style == .cardenio ? 0.53 : 0.31)) * 4.7)
                    return (sign * (0.048 + reach * 0.08), 0.035 / r + 0.016 + 0.016 * t)
                }
            }
        case .geminiCoverY, .geminiDarkY, .tempest:
            f.covered = true
            let n = style == .tempest ? 5 : 7
            let half = Double.pi / Double(n)
            f.band(n, 1, z: -6, start: 0.12) { t,r in
                (0.21 * (1 - t), half * (1 - 0.28 * ease((r - 0.38) * 5)))
            }
            f.band(n, lean: 10, start: 0.13, end: 0.998) { t,r in
                let blade = style == .tempest ? 0.43 : 0.29
                return (blade * (1 - t) - 0.075, half * (0.42 + 0.1 * t + 0.27 * (1 - ease(r * 2.4))))
            }
            f.band(n, 1, lean: -4, z: 1, start: 0.15, end: 0.998) { t,_ in
                (half * 0.59 + 0.22 * (1 - t), half * 0.18)
            }
        case .induction, .cyclone, .slipstream19, .slipstream20, .cyberstream:
            let n = 10
            let sweep = style == .induction ? 0.064 : (style == .cyclone ? -0.07 : 0.0)
            let tip = style == .cyberstream ? 0.08 : (style == .cyclone ? 0.067 : 0.106)
            f.band(n, lean: style == .induction ? 4 : 1, start: 0.20) { t,r in
                let base = style == .induction ? 0.052 : 0.042
                return (sweep * sin(t * 3.14), base / r + tip * ease((t - 0.15) / 0.8) + 0.025 * pow(t, 12))
            }
        case .aperture, .core20, .cyberCover:
            let truck = style != .aperture
            let core = style == .core20
            let n = 7
            let half = Double.pi / Double(n)
            f.covered = true
            f.band(n, 1, z: -8, start: 0.10, end: core ? 0.82 : 0.99) { _,r in (0, half) }
            f.band(n, z: -4, start: 0.19, end: core ? 0.81 : 0.992) { t,_ in
                (truck ? 0 : -0.215 * (1 - t), half - (truck ? 0.014 : 0.026))
            }
            f.band(n, lean: truck ? 0 : 4, z: 3, start: 0.18, end: 1) { t,r in
                if truck { return (0, min(half, (core ? 0.149 : 0.166) / r + (core ? 0 : 0.032 * t))) }
                return (-0.31 * (1 - t), 0.115 + 0.036 * (1 - t))
            }
            if core { f.band(n, z: 0, start: 0.92, end: 1) { _,_ in (0, half) } }
        case .cyber20:
            for sign in sides {
                f.band(7, z: 0, start: 0.28) { t,r in
                    (sign * (0.073 + 0.12 * ease((r - 0.43) * 6)), 0.056 / r + 0.02)
                }
            }
            f.band(7, z: -4, start: 0.22, end: 0.49) { _,_ in (0, 0.448) }
        case .crossflow, .crossflowBare, .arachnidY, .arachnidS:
            let cross = style == .crossflow || style == .crossflowBare
            if style == .crossflow {
                f.covered = true
                f.band(5, 1, z: -4, start: 0.12, end: 0.998) { t,r in
                    (-0.25 * t, 0.49 + 0.14 * (1 - ease((r - 0.33) * 5)))
                }
                f.band(5, lean: 8, z: 2, start: 0.15, end: 0.995) { t,_ in
                    (-0.43 * t + 0.091, 0.197 + 0.192 * t)
                }
            } else {
                for sign in sides {
                    f.band(5, lean: sign > 0 ? 3 : -3) { t,r in
                        let s = cross ? 0.22 : 0.135
                        let w = cross ? 0.057 : 0.051
                        return (sign * (0.063 + s * ease(t * 2.55)) - (cross ? 0.22 * t : 0),
                                w / r + 0.028 * t + 0.033 * pow(t, 6))
                    }
                }
                if style == .arachnidY { f.band(5, 1, z: -8, start: 0.72) { t,_ in (0, 0.052 + 0.12 * t) } }
            }
        case .helix20, .twinTurbine, .riptide20:
            let twist = style == .helix20 ? 0.166 : (style == .twinTurbine ? 0.072 : -0.036)
            for sign in sides {
                f.band(5, lean: sign > 0 ? 3 : 6) { t,r in
                    (sign * (0.103 + 0.069 * ease(t * 2.5)) + twist * sin(t * 2.7),
                     0.038 / r + (style == .riptide20 ? 0.026 : 0.074) * t)
                }
            }
            if style == .riptide20 {
                f.band(5, 1, z: -4, start: 0.15, end: 0.96) { t,_ in (0.05, 0.063 + 0.045 * t) }
                f.band(5, 1, z: -6, start: 0.79) { t,_ in (0.6, 0.145 + 0.25 * t) }
            }
        case .machina19, .halo22, .velarium:
            let n = style == .machina19 ? 7 : (style == .halo22 ? 6 : 7)
            let half = Double.pi / Double(n)
            for sign in sides {
                f.band(n, lean: sign > 0 ? 3 : -3) { t,r in
                    let fork = 0.14 * ease((r - 0.42) * 4)
                    let angle = style == .velarium ? -0.24 * t : 0.0
                    return (sign * (0.065 + fork) + angle, 0.043 / r + 0.024 * t)
                }
            }
            f.band(n, 1, z: -6, start: 0.59) { t,_ in
                (style == .velarium ? -0.19 : 0, 0.045 + half * 0.39 * ease(t * 2))
            }
            if style == .machina19 { f.band(n, 1, z: -4, start: 0.71) { t,_ in (half, 0.024 + 0.19 * t) } }
        case .magnetite:
            f.studs = true
            f.band(10, lean: 4) { t,r in (-0.167 * t, 0.036 / r + 0.04 * t) }
            f.band(5, 1, z: -3, start: 0.22) { t,r in (0.38 - 0.21 * t, 0.031 / r + 0.149 * pow(t, 2)) }
            f.band(5, 1, z: -5, start: 0.74) { t,_ in (-0.41, 0.035 + 0.13 * t) }
        case .turbine21, .turbine22, .turbineBlack22, .uberturbine21:
            let n = style == .turbine21 ? 10 : 11
            f.band(n, lean: 9) { t,r in
                (0.104 * sin(4.35 * t) - 0.052 * t, 0.043 / r + 0.101 * pow(t, 1.65) + 0.018 * t * t)
            }
        case .zeroG:
            let count = 5
            for sign in sides {
                f.band(count, lean: sign > 0 ? -1 : 1) { t, r in
                    let split = ease((t - 0.096) * 2.8)
                    let a = 0.14 + 0.085 * t
                    return (sign * (0.034 + split * a), 0.027 / r + 0.012 * (1 - t))
                }
            }
        case .nova, .novaDark, .warp19, .warp20, .warpAero:
            let warp = style == .warp19 || style == .warp20 || style == .warpAero
            let aero = style == .warpAero
            f.studs = warp && !aero
            for sign in sides {
                f.band(5, lean: warp ? 2 : 4) { t, r in
                    let a = 0.074 + 0.21 * ease(t * 3.35)
                    let width = warp ? (style == .warp19 ? 0.031 : 0.023) / r : 0.036 / r + 0.064 * t * t
                    return (sign * a - 0.186 * ease(t * 2), width)
                }
                if aero {
                    f.band(5, 1, lean: 3, z: -4, start: 0.49) { t, _ in
                        (sign * (0.263 - 0.068 * t) - 0.18, 0.018 + 0.158 * t)
                    }
                }
            }
        case .prismata:
            f.shell = true
            f.band(10, z: -7) { t, r in (0, 0.141 + 0.17 * (1 - ease((r - 0.4) * 7)) + 0.172 * ease((t - 0.65) * 8)) }
        case .prismataCover:
            f.covered = true
            f.band(10, 1, z: -8, start: 0.12) { _, _ in (0, 0.32) }
            f.band(10, lean: 9, start: 0.14) { t, _ in (0.23 * (1 - t), 0.17 + 0.143 * ease(t * 1.7)) }
        case .photo:
            guard let shape, valid else { return f }
            if hasSilverBrake { f.silverBrake = true }
            if isStraight {
                f.straight = true
                let pitch = 2 * Double.pi / Double(shape.count)
                let scale = min(1.0, 5 / Double(shape.count))
                let inner = shape.walls.map { Double($0.inner) / 1000 } ?? (0.093 * scale)
                let outer = shape.walls.map { Double($0.outer) / 1000 } ?? (0.122 * scale)
                let phase = Double(shape.walls?.phase ?? 0) * pitch / 1000 * (mirror ? -1 : 1)
                let width = 0.88 * (1 + Double(8 - threshold) * 0.085)
                f.band(shape.count, start: 0.195, end: 0.972) { t, r in
                    // Convert the measured linear half width into an angle
                    // at this exact radius. Blend into the hub and outer lip.
                    let line = inner + (outer - inner) * ((r - 0.34) / 0.46)
                    let fillet = 0.017 * pow(1 - t, 14) + 0.016 * pow(t, 19)
                    let half = (max(0.026 * scale, line) * width + fillet * scale) / r
                    return (phase, min(0.486 * pitch, asin(min(0.92, half))))
                }
                break
            }
            for track in shape.tracks(inverted: invert, threshold: threshold) {
                f.band(shape.count, lean: mirror ? -4 : 4) { t, _ in
                    let station = track[Int((t * Double(track.count - 1)).rounded())]
                    let pitch = 2 * Double.pi / Double(shape.count)
                    return (station.center * pitch * (mirror ? -1 : 1), station.half * pitch)
                }
            }
        }
        return f
    }
    var sceneValue: String {
        guard style != .standard, valid else { return "" }
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        guard let data = try? encoder.encode(form) else { return "" }
        return String(decoding: data, as: UTF8.self)
    }
}

// Wheel codes can occur in multiple families. The family always
// comes from the vehicle, never from a nickname. Android exports this
// same table at build time.
extension WheelStyle {
    struct FactoryCode {
        let standard, bare, covered: WheelStyle
        func value(caps: Bool?) -> WheelStyle {
            guard let caps else { return standard }
            return caps ? covered : bare
        }
    }
    static let factoryCodes: [String: FactoryCode] = {
        var family = "Model 3"
        var codes: [String: FactoryCode] = [:]
        func add(_ labels: String, _ factory: WheelStyle, bare: WheelStyle? = nil, cap: WheelStyle? = nil) {
            for label in labels.split(separator: " ") {
                let key = family + ":" + String(label)
                precondition(codes[key] == nil)
                codes[key] = FactoryCode(standard: factory, bare: bare ?? factory, covered: cap ?? factory)
            }
        }
        add("pinwheel18 aero18 aero", .aeroCover, bare: .aero)
        add("pinwheel18capkit aero18capkit", .aero)
        add("pinwheelrefresh18 aerorefresh18 aerov218", .aeroRefresh, bare: .aero)
        add("stiletto19 sport19 aeroturbine19", .stiletto19)
        add("stilettorefresh19 sportrefresh19 sportv219", .sportRefresh)
        add("stiletto20 sport20", .stiletto20)
        add("stiletto20dark stiletto20darkstaggered stiletto20darksquare", .stilettoDark)
        add("gemini19 gemini19square gemini19staggered apollo19", .geminiCover, bare: .gemini)
        add("gemini19dark apollo19metallicshadow", .geminiDark)
        add("apollo19capkit", .gemini)
        add("uberturbine20gunpowder uberturbine20 uberturbine20black uberturbine", .uberturbine)
        add("zerog20 zerog20gunpowder", .zeroG)
        add("glider18 photon18", .photonCover, bare: .photon)
        add("photon18capkit", .photon)
        add("prismata18", .prismataCover, bare: .prismata)
        add("nova19 helix19", .nova)
        add("nova19dark nova19zerog", .novaDark)
        add("warp19 wishbone19staggered", .warp19)
        add("warp20 wishbone20staggered", .warp20, cap: .warpAero)
        add("glider18capkit", .photon)
        add("glider photon", .photonCover, bare: .photon)
        add("wishbone20 warp", .warp20, cap: .warpAero)
        family = "Model Y"
        add("gemini gemini19 gemini19square gemini19staggered apollo19", .geminiCoverY, bare: .geminiY)
        add("gemini19dark geminidark19 apollo19metallicshadow apollo19dark", .geminiDarkY, bare: .geminiY)
        add("gemini19capkit apollo19capkit", .geminiY)
        add("induction induction20 induction20black", .induction)
        add("uberturbine uberturbine21 uberturbine21staggered uberturbine21gunpowder uberturbine21black", .uberturbine21)
        add("aperture aperture18", .aperture)
        add("crossflow crossflow19", .crossflow, bare: .crossflowBare)
        add("crossflow19capkit", .crossflowBare)
        add("helix helix20 helix20black helix2020", .helix20)
        add("machina machina19", .machina19)
        add("arachnid arachnid21 arachnid21staggered arachnid2021 araxy21", .arachnidY)
        family = "Model S"
        add("cyclone cyclone19", .cyclone)
        add("slipstream slipstream19", .slipstream19)
        add("turbine turbine21 turbine21grey turbine21silver", .turbine21)
        add("twinturbine twinturbine21 twinturbine21staggered", .twinTurbine)
        add("tempest tempest19", .tempest)
        add("cardenio cardenio19", .cardenio)
        add("arachnid arachnid21 arachnid21staggered arachnid21black", .arachnidS)
        add("magnetite magnetite21", .magnetite)
        add("velarium velarium19", .velarium)
        family = "Model X"
        add("slipstream slipstream20 slipstream20silver", .slipstream20)
        add("turbine turbine22 turbine22silver", .turbine22)
        add("turbine22black turbineblack22 turbine22onyx", .turbineBlack22)
        add("cyberstream cyberstream20", .cyberstream)
        add("halo halo22", .halo22)
        add("riptide riptide20", .riptide20)
        family = "Cybertruck"
        add("core core20", .core20)
        add("cyber cyber20 cyberwheel20 cybercover", .cyberCover, bare: .cyber20)
        return codes
    }()
}

/// One photo-derived mesh. The allowlist is intentionally independent of
/// Look, so sharing a wheel also works between completely different studios.
struct WheelProfile: Codable, Equatable, Sendable {
    private let format: String
    let wheel: WheelDesign
    let tint: String
    enum Invalid: Error { case file }
    static let maxBytes = 4096
    init(_ wheel: WheelDesign, tint: String) {
        format = "voltlane.wheel.v1"
        self.wheel = wheel
        self.tint = tint
    }
    var valid: Bool {
        format == "voltlane.wheel.v1" && wheel.style == .photo && wheel.valid && tint.utf8.count == 6
            && tint.utf8.allSatisfy { (48...57).contains($0) || (65...70).contains($0) }
    }
    static func decode(_ data: Data) throws -> Self {
        guard !data.isEmpty, data.count <= maxBytes,
            let parsed = try? JSONDecoder().decode(Self.self, from: data), parsed.valid
        else { throw Invalid.file }
        return parsed
    }
    func encoded() throws -> Data {
        guard valid else { throw Invalid.file }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let bytes = try encoder.encode(self)
        guard bytes.count <= Self.maxBytes else { throw Invalid.file }
        return bytes
    }
}

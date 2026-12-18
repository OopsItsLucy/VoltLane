import Foundation

/// Model 3 visual approximations. The catalog is for the local studio,
/// not an order form or a claim that a wheel will fit a particular VIN.
enum WheelStyle: String, Codable, Hashable, Identifiable, CaseIterable, Sendable {
    case standard
    case aero, aeroCover, aeroRefresh, stiletto19, sportRefresh, stiletto20, stilettoDark
    case gemini, geminiCover, geminiDark, uberturbine, zeroG
    case nova, novaDark, photon, photonCover, prismata, prismataCover, warp19, warp20, warpAero
    case turbine13, photo

    var id: String { rawValue }
    static let classic: [Self] = [
        .aero, .aeroCover, .aeroRefresh, .stiletto19, .sportRefresh, .stiletto20,
        .stilettoDark, .gemini, .geminiCover, .geminiDark, .uberturbine, .zeroG,
    ]
    static let refresh: [Self] = [
        .photon, .photonCover, .prismata, .prismataCover, .nova, .novaDark, .warp19, .warp20, .warpAero,
    ]
    var title: String {
        switch self {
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
        case .aero, .aeroCover, .aeroRefresh, .photon, .photonCover, .prismata, .prismataCover: return 18
        case .stiletto19, .sportRefresh, .gemini, .geminiCover, .geminiDark, .nova, .novaDark, .warp19, .photo:
            return 19
        default: return 20
        }
    }
    var tint: String {
        switch self {
        case .aero, .geminiDark, .photon: return "606269"
        case .aeroCover, .aeroRefresh, .photonCover: return "70727B"
        case .geminiCover, .gemini, .stiletto19, .stiletto20, .sportRefresh, .nova: return "BFC4CA"
        case .uberturbine, .stilettoDark, .novaDark: return "50535B"
        case .zeroG: return "838995"
        case .prismata, .prismataCover, .warpAero, .warp19, .warp20: return "3B3D45"
        case .standard, .turbine13, .photo: return "A3ABB3"
        }
    }
    var dish: Int {
        switch self {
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
        guard (18...20).contains(diameter), (0...100).contains(depth), (4...12).contains(threshold) else {
            return false
        }
        if style == .photo {
            guard let shape, shape.valid else { return false }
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
        case .aeroCover, .aeroRefresh, .geminiCover, .photonCover:
            f.covered = true
            let n = style == .photonCover || style == .geminiCover ? 7 : 5
            let step = Double.pi * 2 / Double(n)
            let sweep = style == .geminiCover ? 0.26 : (style == .aeroCover ? 0.14 : 0.055)
            let opening = style == .aeroRefresh ? 0.71 : (style == .photonCover ? 0.67 : 0.56)
            f.band(n, 1, z: -5, start: 0.11) { t, _ in (-sweep * t, step * (0.5 - 0.134 * ease(t * 2.7))) }
            f.band(n, 1, z: -6, start: 0.11, end: 0.48) { _, _ in (step * 0.5, step * 0.23) }
            f.band(n, lean: style == .geminiCover ? 10 : 5, z: 1, start: 0.13) { t, _ in
                (-sweep * t + step * (0.09 - 0.12 * t), step * opening * (0.18 + 0.32 * ease(t * 1.35)))
            }
            f.band(n, 1, z: -4, start: 0.89) { _, _ in (step / 2 - sweep, step * 0.15) }
        case .gemini, .geminiDark:
            f.band(7, lean: 6) { t, r in (0.22 * t, 0.045 / r + 0.07 * t) }
        case .uberturbine, .turbine13:
            let n = style == .uberturbine ? 11 : 13
            f.band(n, lean: 10) { t, r in
                let s = 11 / Double(n)
                return (s * (0.12 * sin(t * 4.4) - 0.07 * t), s * (0.044 / r + 0.156 * pow(t, 2.1)))
            }
        case .zeroG, .photon:
            let photon = style == .photon
            let count = photon ? 7 : 5
            for sign in sides {
                f.band(count, lean: sign > 0 ? -1 : 1) { t, r in
                    let split = ease((t - 0.096) * 2.8)
                    let a = photon ? 0.22 - 0.06 * t : 0.14 + 0.085 * t
                    return (sign * (0.034 + split * a), (photon ? 0.029 : 0.027) / r + 0.012 * (1 - t))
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

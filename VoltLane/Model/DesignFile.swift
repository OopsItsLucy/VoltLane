import SwiftUI
import UniformTypeIdentifiers

// This is an allowlist, separate from Look and from all account storage.
// Information such as name, plate, price, goal and location settings never leaves.
struct DesignFile: Codable, Equatable, FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    static let maxBytes = 8192
    private let format: String
    var light: Studio
    var paint, rims, interior, accent: String
    var calipers: String?
    var wheel: WheelDesign?
    var satin, carbon, trim, tinted, lamps, air, nightMode: Bool
    var camera: Shot
    var shortcuts: [Quick]
    var overview: [Deck]

    init(_ l: Look) {
        format = "voltlane.design.v1"
        light = l.environment
        paint = l.paint
        rims = l.wheels
        calipers = l.calipers
        wheel = l.wheelModel.style == .standard ? nil : l.wheelModel
        interior = l.seats
        accent = l.accent
        satin = l.satin
        carbon = l.spoiler
        trim = l.trim
        tinted = l.tinted
        lamps = l.runningLights
        air = l.effects
        nightMode = l.darkAtNight
        camera = l.camera
        shortcuts = l.shortcuts
        overview = l.dashboard
    }
    static func hex(_ s: String) -> Bool {
        s.utf8.count == 6 && s.utf8.allSatisfy { (48...57).contains($0) || (65...70).contains($0) }
    }
    var valid: Bool {
        ["voltlane.design.v1", "snowflake.design.v1"].contains(format)
            && calipers.map(Self.hex) != false
            && wheel?.valid != false
            && [paint, rims, interior].allSatisfy(Self.hex)
            && Look.colors.contains(where: { $0.1 == accent }) && Shot.views.contains(camera) && shortcuts.count == 4
            && Set(shortcuts).count == 4 && !overview.isEmpty && Set(overview).count == overview.count
    }
    func applying(to base: Look, controls: Bool = true) -> Look {
        guard valid else { return base }
        var l = base
        l.paint = paint
        l.wheels = rims
        l.calipers = calipers
        l.wheelModel = wheel ?? WheelDesign()
        l.seats = interior
        l.accent = accent
        l.environment = light
        l.satin = satin
        l.spoiler = carbon
        l.trim = trim
        l.tinted = tinted
        l.runningLights = lamps
        l.effects = air
        l.darkAtNight = nightMode
        l.camera = camera
        if controls {
            l.shortcuts = shortcuts
            l.dashboard = overview
        }
        return l
    }
    func encoded() throws -> Data {
        guard valid else { throw SnowError(L("Das Design enthält nicht unterstützte Werte.")) }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(self)
    }
    static func decode(_ data: Data) throws -> Self {
        guard !data.isEmpty, data.count <= maxBytes, let file = try? JSONDecoder().decode(Self.self, from: data),
            file.valid
        else { throw SnowError(L("Das ist keine gültige VoltLane-Designdatei.")) }
        return file
    }
    static func read(_ url: URL) throws -> Self {
        guard url.isFileURL else { throw SnowError(L("Wähle eine lokale Designdatei.")) }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let attrs = try url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
        guard attrs.isRegularFile == true, let size = attrs.fileSize, (1...maxBytes).contains(size) else {
            throw SnowError(L("Die Datei entspricht keinem VoltLane-Design."))
        }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        return try decode(handle.read(upToCount: maxBytes + 1) ?? Data())
    }
    init(configuration: ReadConfiguration) throws {
        self = try Self.decode(configuration.file.regularFileContents ?? Data())
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: try encoded())
    }
}

// HSV values retain a user-selected hue even when saturation or brightness is
// zero. Only the resulting sRGB colour is saved or sent to the renderer.
struct Pigment: Equatable {
    var hue: Double = 0
    var saturation: Double = 0
    var brightness: Double = 0
    init(_ raw: String) {
        guard DesignFile.hex(raw), let bits = Int(raw, radix: 16) else { return }
        let r = Double(bits >> 16) / 255
        let g = Double((bits >> 8) & 255) / 255
        let b = Double(bits & 255) / 255
        let v = max(r, g, b)
        let c = v - min(r, g, b)
        brightness = v
        guard c > 0 else { return }
        saturation = c / v
        let base = v == r ? (g - b) / c : v == g ? 2 + (b - r) / c : 4 + (r - g) / c
        hue = (base < 0 ? base + 6 : base) / 6
    }
    var hex: String {
        func limit(_ n: Double) -> Double { n.isFinite ? min(1, max(0, n)) : 0 }
        let h = limit(hue) * 6
        let v = limit(brightness)
        let c = limit(saturation) * v
        let x = c * (1 - abs(h.truncatingRemainder(dividingBy: 2) - 1))
        let m = v - c
        let rgb: (Double, Double, Double)
        switch Int(h) % 6 {
        case 0: rgb = (c, x, 0)
        case 1: rgb = (x, c, 0)
        case 2: rgb = (0, c, x)
        case 3: rgb = (0, x, c)
        case 4: rgb = (x, 0, c)
        default: rgb = (c, 0, x)
        }
        func byte(_ value: Double) -> Int { Int((limit(value + m) * 255).rounded()) }
        return String(format: "%02X%02X%02X", byte(rgb.0), byte(rgb.1), byte(rgb.2))
    }
}

extension WheelProfile: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    init(configuration: ReadConfiguration) throws {
        self=try Self.decode(configuration.file.regularFileContents ?? Data())
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents:try encoded())
    }
}

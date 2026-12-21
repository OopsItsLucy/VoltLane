import CryptoKit
import Foundation

/// A deliberately closed schema. Never serialize Look, defaults, a Tesla
/// session, notification permission, command state or schedule over the wire.
struct PairedPreferences: Codable, Equatable {
    struct Slot: Codable, Equatable { var preset: DesignFile? }
    var language: String
    var glass: Int
    var wheelModel: WheelDesign
    var plateStyle: PlateArt
    var bodyStyle: CoachworkChoice
    var accent, paint, wheels, seats, calipers: String
    var studio: Studio
    var satin, spoiler, trim, tinted, lamps, air, night: Bool
    var markers, reduce, feedback, distanceFirst: Bool
    var camera: Shot
    var shortcuts: [Quick]
    var overview: [Deck]
    var rate, goal: Double
    var name, plate: String
    var first, second, third: Slot

    init(look: Look = Look(), language: AppLanguage = .system, name: String = "",
         plate: String = Look.standardPlate, profile: String? = nil, slots: [Int: DesignFile] = [:]) {
        self.language = language.rawValue
        glass = look.glass
        wheelModel = look.wheelModel
        calipers = look.calipers ?? ""
        plateStyle = look.plateStyle(for:profile)
        bodyStyle = look.shell(profile)
        (accent,paint,wheels,seats) = (look.accent,look.paint,look.wheels,look.seats)
        studio = look.environment
        (satin, spoiler, trim, tinted) = (look.satin,look.spoiler,look.trim,look.tinted)
        (lamps,air,night) = (look.runningLights,look.effects,look.darkAtNight)
        (markers,reduce,feedback,distanceFirst) = (look.showMarkers,look.reduce,look.tapFeedback,look.mileageFirst)
        (camera,shortcuts,overview) = (look.camera,look.shortcuts,look.dashboard)
        rate = look.price
        goal = look.kilometreGoal
        self.name = name
        self.plate = plate
        (first,second,third) = (.init(preset:slots[1]),.init(preset:slots[2]),.init(preset:slots[3]))
    }
    var valid: Bool {
        guard calipers.isEmpty || DesignFile.hex(calipers), AppLanguage(rawValue: language) != nil, wheelModel.valid, bodyStyle.valid, plateStyle.valid, (0...100).contains(glass),
              name.count <= 24, name.utf8.count <= 180, name.rangeOfCharacter(from:.controlCharacters) == nil,
              plate == Look.plateText(plate), rate.isFinite && (0...2).contains(rate),
              goal.isFinite && (1000...120000).contains(goal),
              [first,second,third].allSatisfy({ $0.preset?.valid != false }) else { return false }
        return DesignFile(applying(to: Look(), profile: nil)).valid
    }
    func applying(to base: Look, profile: String?) -> Look {
        var next = base
        next.wheelModel = wheelModel
        next.calipers = calipers.isEmpty ? nil : calipers
        next.setShell(bodyStyle,for:profile)
        next.setPlateArt(plateStyle,for:profile)
        if next.glass != glass { next.glass = glass }
        (next.paint,next.wheels,next.seats,next.accent) = (paint,wheels,seats,accent)
        next.environment = studio
        (next.satin,next.spoiler,next.trim,next.tinted) = (satin,spoiler,trim,tinted)
        (next.runningLights,next.effects,next.darkAtNight) = (lamps,air,night)
        (next.showMarkers,next.reduce,next.tapFeedback,next.mileageFirst) = (markers,reduce,feedback,distanceFirst)
        (next.camera,next.shortcuts,next.dashboard) = (camera,shortcuts,overview)
        (next.price,next.kilometreGoal) = (rate,goal)
        if let profile {
            var names = next.nicknames ?? [:]
            names[profile] = name.isEmpty ? nil : name
            next.nicknames = names
            var plates = next.vehiclePlates ?? [:]
            plates[profile] = plate == Look.standardPlate ? nil : plate
            next.vehiclePlates = plates
        }
        return next
    }

    /// JSON fragments give each field its own version. Changing the colour
    /// on the Mac and the plate on the iPhone while disconnected keeps both.
    func fields() throws -> [String:Data] {
        let data = try JSONEncoder().encode(self)
        guard valid, let dict = try JSONSerialization.jsonObject(with:data) as? [String: Any] else { throw MergeError.invalid }
        return try dict.mapValues { try JSONSerialization.data(withJSONObject:$0,options:[.fragmentsAllowed,.sortedKeys]) }
    }
}

enum MergeError: Error { case invalid, conflict }

struct PreferenceVersions: Codable, Equatable {
    enum Peer: String, Codable { case mac, phone }
    struct Field: Codable, Equatable {
        let value: Data
        let tick: Int64
        let origin: Peer
        func wins(against old: Field) -> Bool {
            if tick != old.tick { return tick > old.tick }
            if origin != old.origin { return origin == .phone }
            return old.value.lexicographicallyPrecedes(value)
        }
    }
    private(set) var version: Int = 1
    private(set) var items = [String: Field]()
    // Keep the 27-field payload understood by 1.6 intact. A 1.6 peer
    // ignores the new sibling; a missing field never overrides a local edit.
    private enum CodingKeys: String, CodingKey { case version, items, glass, wheelModel, plateStyle, bodyStyle, calipers }
    init() {}
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = try c.decode(Int.self, forKey: .version)
        items = try c.decode([String: Field].self, forKey: .items)
        guard items["glass"] == nil, items["wheelModel"] == nil else { throw MergeError.invalid }
        for key in [CodingKeys.plateStyle, .bodyStyle, .calipers] {
            guard items[key.rawValue] == nil else { throw MergeError.invalid }
            if c.contains(key) {
                items[key.rawValue] = try c.decode(Field.self,forKey:key)
            } else if let fallback = Self.factory[key.rawValue] {
                items[key.rawValue] = Field(value:fallback,tick:0,origin:.mac)
            }
        }
        if c.contains(.wheelModel) {
            items["wheelModel"] = try c.decode(Field.self, forKey: .wheelModel)
        } else if let fallback = Self.factory["wheelModel"] {
            items["wheelModel"] = Field(value:fallback,tick:0,origin:.mac)
        }
        if c.contains(.glass) {
            items["glass"] = try c.decode(Field.self, forKey: .glass)
        } else {
            items["glass"] = Field(value: Data(String(Look.defaultGlass).utf8), tick: 0, origin: .mac)
        }
    }
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        var legacy = items
        let strength = legacy.removeValue(forKey: "glass")
        let wheel = legacy.removeValue(forKey: "wheelModel")
        try c.encodeIfPresent(legacy.removeValue(forKey:"calipers"),forKey:.calipers)
        try c.encodeIfPresent(legacy.removeValue(forKey:"bodyStyle"),forKey:.bodyStyle)
        try c.encodeIfPresent(legacy.removeValue(forKey:"plateStyle"),forKey:.plateStyle)
        try c.encode(version, forKey: .version)
        try c.encode(legacy, forKey: .items)
        try c.encodeIfPresent(strength, forKey: .glass)
        try c.encodeIfPresent(wheel, forKey: .wheelModel)
    }
    static let maxBytes = 32768
    private static let factory = (try? PairedPreferences().fields()) ?? [:]

    private static func milliseconds(_ date: Date) -> Int64 { Int64(date.timeIntervalSince1970 * 1000) }
    mutating func record(_ prefs: PairedPreferences, at date: Date, source: Peer) throws {
        let next = try prefs.fields()
        guard !next.isEmpty, next.keys == Self.factory.keys else { throw MergeError.invalid }
        for (key,value) in next where items[key]?.value != value {
            let previous = items[key]?.tick
            // A real customization supersedes an untouched default. For two
            // pre-existing customizations, the initial tie goes to iPhone.
            let tick = previous.map { max($0 + 1, Self.milliseconds(date)) } ?? (Self.factory[key] == value ? 0 : 1)
            items[key] = Field(value:value,tick:tick,origin:source)
        }
    }
    func values(at now: Date) throws -> PairedPreferences {
        guard version == 1, !items.isEmpty, Set(items.keys) == Set(Self.factory.keys) else { throw MergeError.invalid }
        let maxTick = Self.milliseconds(now) + 300_000
        let raw: [String:Any] = try Dictionary(uniqueKeysWithValues:items.map { name, field -> (String,Any) in
            guard field.tick >= 0, field.tick <= maxTick, field.value.count < (name == "plateStyle" ? 12288 : 4096) else { throw MergeError.invalid }
            return (name,try JSONSerialization.jsonObject(with:field.value, options:[.fragmentsAllowed]))
        })
        let prefs = try JSONDecoder().decode(PairedPreferences.self,from:JSONSerialization.data(withJSONObject:raw))
        guard prefs.valid, try prefs.fields() == items.mapValues({ $0.value }) else { throw MergeError.invalid }
        return prefs
    }
    func merging(_ other: Self, now: Date) throws -> Self {
        _ = try other.values(at:now)
        var merged = self
        for (key,update) in other.items {
            if let local = items[key], !update.wins(against:local) { continue }
            merged.items[key] = update
        }
        _ = try merged.values(at:now)
        return merged
    }

    func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let payload = try encoder.encode(self)
        guard payload.count <= Self.maxBytes else { throw MergeError.invalid }
        return payload
    }
    static func decode(_ data: Data, now: Date) throws -> Self {
        guard !data.isEmpty, data.count <= Self.maxBytes else { throw MergeError.invalid }
        let state = try JSONDecoder().decode(Self.self,from:data)
        _ = try state.values(at:now)
        return state
    }
}

struct PreferencePair: Codable {
    static let account = "prefs.trust.v1"
    static let activeKey = "voltlane.sync.active.v1"
    static let importName = "VoltLane-Preferences-v1.pair"
    let material: Data
    var valid: Bool { material.count == 32 && !material.allSatisfy({ $0 == 0 }) }
    func session(for profile:String) throws -> (key:Data, name:String) {
        guard valid, !profile.isEmpty, profile.utf8.count < 200 else { throw MergeError.invalid }
        let key = HKDF<SHA256>.deriveKey(inputKeyMaterial: SymmetricKey(data:material),
            salt:Data("voltlane.settings.v1".utf8),info:Data(profile.utf8),outputByteCount:32)
        let id = HMAC<SHA256>.authenticationCode(for:Data("bonjour".utf8),using:key)
        let name = "VL-" + Data(id.prefix(12)).map { String(format:"%02x",$0) }.joined()
        return (key.withUnsafeBytes { Data($0) }, name)
    }
}

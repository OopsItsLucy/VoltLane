import CoreGraphics
import Foundation
import ImageIO

// A synthetic, license-free wheel photographed head on. The parameters
// exercise polar folding and opacity, without including personal photos.
enum WheelFixture {
    static func png(_ spokes: Int, ratio: Double = 1, brake: Bool = false) throws -> Data {
        guard
            let ctx = CGContext(
                data: nil, width: 600, height: 600, bitsPerComponent: 8, bytesPerRow: 2400,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { throw CocoaError(.fileReadCorruptFile) }
        func color(_ v: Double) { ctx.setFillColor(red: v, green: v, blue: v, alpha: 1) }
        color(0.10)
        ctx.fill(CGRect(x: 0, y: 0, width: 600, height: 600))
        ctx.translateBy(x: 300, y: 300)
        ctx.scaleBy(x: ratio, y: 1)
        if spokes > 0 {
            func disc(_ radius: Double, _ brightness: Double) {
                color(brightness)
                ctx.fillEllipse(in: CGRect(x: -radius, y: -radius, width: radius * 2, height: radius * 2))
            }
            disc(263, brake ? 0.47 : 0.036)
            disc(216, 0.87)
            disc(208, 0.077)
            if brake {
                disc(143, 0.83)
                disc(126, 0.73)
                color(0.94)
                ctx.fill(CGRect(x:101,y:-65,width:59,height:124))
            }
            for _ in 0..<spokes {
                color(brake ? 0.36 : 0.79)
                ctx.move(to: CGPoint(x: -12, y: 38))
                ctx.addLine(to: CGPoint(x: -22, y: 208))
                ctx.addLine(to: CGPoint(x: 24, y: 211))
                ctx.addLine(to: CGPoint(x: 9, y: 38))
                ctx.closePath()
                ctx.fillPath()
                ctx.rotate(by: 2 * Double.pi / Double(spokes))
            }
            disc(53, 0.86)
            disc(30, 0.14)
        }
        let bytes = NSMutableData()
        guard let image = ctx.makeImage(),
            let out = CGImageDestinationCreateWithData(bytes, "public.png" as CFString, 1, nil)
        else { throw CocoaError(.fileReadCorruptFile) }
        CGImageDestinationAddImage(out, image, nil)
        guard CGImageDestinationFinalize(out) else { throw CocoaError(.fileReadCorruptFile) }
        return bytes as Data
    }
}

extension Check {
    @MainActor static func wheels() async throws {
        let groups: [[WheelStyle]] = [WheelStyle.classic, WheelStyle.refresh, WheelStyle.originalY,
            WheelStyle.refreshY, WheelStyle.modelS, WheelStyle.modelX, WheelStyle.truck, [.standard, .turbine13]]
        let catalog = groups.flatMap { $0 }
        check(
            Set(catalog) == Set(WheelStyle.allCases.filter { $0 != .photo }) && Set(catalog).count == catalog.count,
            "each wheel is reachable")
        for kind in catalog {
            let item = WheelDesign(kind)
            check(item.valid && (kind == .standard || !item.sceneValue.isEmpty), "serializable wheel " + kind.rawValue)
            check(
                item.form.bands.allSatisfy { band in
                    band.rows.count == 18
                        && band.rows.allSatisfy { $0.count == 3 && (0...1000).contains($0[0]) && $0[2] > 0 }
                }, "bounded geometry " + kind.rawValue)
            var style = Look()
            style.wheelModel = item
            let imported = try DesignFile.decode(DesignFile(style).encoded()).applying(to: Look())
            check(imported.wheelModel == item, "wheel preset roundtrip " + kind.rawValue)
        }
        let legacy = try JSONEncoder().encode(Look())
        check(!String(decoding: legacy, as: UTF8.self).contains("wheelStorage"), "legacy style unchanged")
        let empty = try WheelImage(data: WheelFixture.png(0))
        denied("no spoke estimate for a blank image") { _ = try empty.profile(WheelFit(), count: 8) }
        denied("corrupt image") { _ = try WheelImage(data: Data([0, 5, 13, 72])) }
        denied("invalid shape order") { _ = try empty.profile(WheelFit(), count: 0) }
        let (_, estimated, outline, _) = try WheelCrop.scan(WheelFixture.png(7))
        guard let outline else {
            check(false, "missing synthetic rim")
            return
        }
        check(estimated.count == 7 && outline.count == 7, "seven spokes detected")
        check(outline.section.count == 720 && outline.valid, "fixed size sector projection")
        check(outline.tracks(inverted: false, threshold: 8).count == 1, "one track per simple spoke")
        let (_, dark, shape, _) = try WheelCrop.scan(WheelFixture.png(5, brake:true))
        var straight = WheelDesign(.photo,shape:shape)
        check(dark.count == 5 && straight.valid && straight.isStraight && straight.hasSilverBrake,
              "straight dark spokes over bright brake disc")
        check(abs(dark.fit.x - 0.5) < 0.04 && abs(dark.fit.y - 0.5) < 0.04 && abs(dark.fit.radius - 0.36) < 0.035,
              "find rim and hub despite a light sidewall")
        if let band = straight.form.bands.first {
            check(band.n == 5 && Set(band.rows.map { $0[1] }).count == 1, "straight centerline at every radius")
            let widths = band.rows.map { Double($0[0]) * sin(Double($0[2])/1000) }
            check(zip(widths,widths.dropFirst()).allSatisfy{ abs($0 - $1) < 19 }, "no kinks along spoke")
            straight.threshold = 5
            check((straight.form.bands.first?.rows[9][2] ?? 0) > band.rows[9][2], "continuous width control")
        } else { check(false,"missing straight band") }
        straight.straight = false
        straight.silverBrake = false
        check(!straight.isStraight && straight.form.silverBrake == nil, "outline and caliper overrides")
        var legacyPhoto = outline
        legacyPhoto.walls = nil
        var legacyRim = WheelDesign(.photo,shape:legacyPhoto)
        let legacyFile = try WheelProfile(legacyRim,tint:"676767").encoded()
        let upgraded = try WheelProfile.decode(legacyFile)
        check(!upgraded.wheel.isStraight && !upgraded.wheel.hasSilverBrake, "legacy photo keeps free-form settings")
        legacyRim.straight = true
        check(legacyRim.valid && legacyRim.form.straight == true, "existing rim can be straightened without original photo")
        var corrupt = outline
        corrupt.walls = .init(inner:90,outer:600000,phase:0)
        check(!WheelDesign(.photo,shape:corrupt).valid,"invalid measured width rejected")
        let oblique = try WheelImage(data: WheelFixture.png(5, ratio: 0.54))
        let recovered = try oblique.profile(WheelFit(ratio: 0.54), count: 5)
        check(recovered.valid, "oblique rim recovers five rays")
        for wrong in [
            SpokeShape(count: 0, section: outline.section),
            SpokeShape(count: 7, section: Data(repeating: 1, count: 720)),
            SpokeShape(count: 7, section: Data(repeating: 20, count: 720)),
            SpokeShape(count: 7, section: Data([0, 2, 11])),
        ] {
            check(!WheelDesign(.photo, shape: wrong).valid, "invalid or incomplete shape rejected")
        }
        var photo = WheelDesign(.photo, shape: outline)
        photo.mirror = true
        photo.diameter = 20
        photo.depth = 72
        var style = Look()
        style.plate = "NOT SHARED"
        style.name = "PRIVATE"
        style.wheelModel = photo
        let now = Date()
        let design = DesignFile(style)
        let encoded = try design.encoded()
        let raw = String(decoding: encoded, as: UTF8.self)
        check(
            raw.utf8.count < DesignFile.maxBytes && !raw.contains("NOT SHARED") && !raw.contains("PRIVATE")
                && !raw.contains("EXIF") && !raw.contains("file:"), "only mesh and visual settings exported")
        let read = try DesignFile.decode(encoded)
        check(read.applying(to: Look()).wheelModel == photo, "custom wheel design roundtrip")
        let wheelOnly = WheelProfile(photo, tint: "A1B2C3")
        let bytes = try wheelOnly.encoded()
        let members = try JSONSerialization.jsonObject(with: bytes) as! [String: Any]
        check(
            Set(members.keys) == Set(["format", "wheel", "tint"]) && bytes.count <= WheelProfile.maxBytes,
            "wheel only export")
        let receivedWheel = try WheelProfile.decode(bytes)
        check(receivedWheel == wheelOnly, "wheel only import")
        denied("a full look cannot replace a wheel") { _ = try WheelProfile.decode(encoded) }
        denied("a wheel cannot replace an entire look") { _ = try DesignFile.decode(bytes) }
        denied("no embedded URL in color") { _ = try WheelProfile(photo, tint: "file:/").encoded() }
        denied("wrong file type") { _ = try WheelProfile(WheelDesign(.aero), tint: "A1B2C3").encoded() }
        denied("large wheel archive") {
            _ = try WheelProfile.decode(Data(repeating: 1, count: WheelProfile.maxBytes + 1))
        }
        var invalid = design
        invalid.wheel?.depth = 140
        denied("bad relief") { _ = try invalid.encoded() }
        var old = PreferenceVersions()
        var phone = PreferenceVersions()
        try old.record(PairedPreferences(), at: now, source: .mac)
        try phone.record(
            PairedPreferences(look: style, slots: [1: design, 2: design, 3: design]), at: now, source: .phone)
        let data = try phone.encoded()
        let received = try PreferenceVersions.decode(data, now: now)
        let values = try old.merging(received, now: now).values(at: now)
        check(
            data.count < PreferenceVersions.maxBytes && values.wheelModel == photo
                && values.third.preset?.wheel == photo, "all style slots fit the encrypted channel")
        let envelope = try JSONSerialization.jsonObject(with: old.encoded()) as! [String: Any]
        let earlier = try JSONSerialization.data(withJSONObject: envelope.filter { $0.key != "wheelModel" })
        let migrated = try PreferenceVersions.decode(earlier, now: now)
        let same = try phone.merging(migrated, now: now).values(at: now)
        check(same.wheelModel == photo, "old peer cannot remove photo rim")
        try await appearanceChecks()
    }
}

extension Check {
    @MainActor static func appearanceChecks() async throws {
        for family in BodySeries.allCases {
            for edition in family.editions {
                let fit = BodyFit(series: family, edition: edition)
                let red = edition == .performance || edition == .plaid
                check(fit.valid && fit.factoryBrake == (red ? "D72129" : "DCE0E5"),"brake package \(family)")
                check(WheelDesign(fit.recommendedWheel).valid,"factory fit \(family)")
            }
        }
        let combinations: [(String,String,Bool?,WheelStyle)] = [
            ("Model 3","Glider18",nil,.photonCover),
            ("Model 3","Photon18",false,.photon),
            ("Model 3","Gemini19",true,.geminiCover),
            ("Model Y","Gemini19",true,.geminiCoverY),
            ("Model Y","Crossflow19",false,.crossflowBare),
            ("Model Y","Überturbine21",nil,.uberturbine21),
            ("Model S","Arachnid21",nil,.arachnidS),
            ("Model Y","Arachnid21",nil,.arachnidY),
            ("Model X","Turbine22Black",nil,.turbineBlack22),
            ("Cybertruck","Cyber20",false,.cyber20)]
        for (family,code,caps,expected) in combinations {
            var fields: Fields = ["wheel_type":code]
            if let caps {fields["wheel_caps_on"]=caps}
            let json = try JSONSerialization.data(withJSONObject:["vehicle_config":fields])
            check(VehicleStyle.radio(json,model3:family=="Model 3",family:family)?.wheels==expected,
                  "family-dependent wheel code \(family) \(code)")
        }
        check(VehicleStyle(["wheel_type":"Warp20"],model3:false,family:"Model X")==nil,
              "unknown family combinations never borrow an unrelated wheel")

        let options: Fields = [
            "exterior_color": "PearlWhite", "wheel_type": "UberTurbine20Gunpowder",
            "exterior_trim_type": "SatinBlack", "interior_trim_type": "BlackAndWhite", "spoiler_type": "Passive",
        ]
        let radio = try JSONSerialization.data(withJSONObject: ["vehicle_config": options])
        guard let found = VehicleStyle.radio(radio, model3: true) else {
            check(false, "missing local style")
            return
        }
        check(
            found.paint == "F3F6FC" && found.wheels == .uberturbine && found.fields.count == 5,
            "config-only radio projection")
        check(
            VehicleStyle.radio(radio, model3: false)?.wheels == nil,
            "no Model 3 wheel mapping for a different vehicle type")
        check(
            VehicleStyle(
                [
                    "wheel_type": "Unknown", "spoiler_type": "Unknown", "exterior_color": "???",
                    "paint_color_override": "<bad>",
                ], model3: true) == nil, "unknown codes never guess")
        check(
            VehicleStyle(["wheel_type": "Pinwheel18", "wheel_caps_on": false], model3: true)?.wheels == .aero,
            "uncovered wheel")
        check(
            VehicleStyle(["wheel_type": "Pinwheel18", "wheel_caps_on": true], model3: true)?.wheels == .aeroCover,
            "aero wheel cover")
        check(
            VehicleStyle(["paint_color_override": "#edc346", "exterior_color": "PearlWhite"], model3: true)?.paint
                == "EDC346", "hex override wins over factory paint")
        var blank = Look()
        blank.paint = "103C4D"
        blank.wheels = "79899A"
        blank.plate = "EXAMPLE"
        let one = found.applying([.wheels], to: blank)
        check(
            one.wheelModel.style == .uberturbine && one.paint == blank.paint && one.trim == blank.trim
                && one.plate == blank.plate, "selective import")
        var requests = [URLRequest]()
        var status = "asleep"
        var configVIN = sampleVIN
        Transport.fixtureResponse = { request in
            requests.append(request)
            guard request.httpMethod == "GET" else { throw SnowError("unexpected write") }
            switch request.url?.lastPathComponent {
            case sampleVIN: return ["response": ["vin": sampleVIN, "state": status]]
            case "vehicle_data": return ["response": ["vin": configVIN, "vehicle_config": options]]
            default: throw SnowError("unexpected query")
            }
        }
        defer { Transport.fixtureResponse = nil }
        let g = preparationGarage(.personalize)
        g.look = blank
        g.requestFleetStyle()
        await g.connectionWork?.value
        check(
            requests.count == 1 && g.currentProposal == nil && g.look == blank, "asleep car only gets a status lookup")
        status = "offline"
        g.nextAllowedFetch = .distantPast
        g.requestFleetStyle()
        await g.connectionWork?.value
        check(
            requests.count == 2 && g.currentProposal == nil && g.preparation == nil,
            "offline style never offers automatic wake")
        status = "online"
        g.nextAllowedFetch = .distantPast
        g.requestFleetStyle()
        g.requestFleetStyle()
        await g.connectionWork?.value
        check(
            requests.count == 4 && requests.last?.url?.query == "endpoints=vehicle_config"
                && requests.allSatisfy { $0.httpMethod == "GET" }, "single query with no location or wake")
        guard let pick = g.currentProposal else {
            check(false, "missing proposal")
            return
        }
        check(
            pick.style == found && g.look == blank && !g.validDevice, "config does not edit selection or grant control")
        g.useStyle(pick, fields: [.wheels])
        check(g.look == one, "only explicit apply changes look")
        g.receivedStyle(found, from: .radio, for: g.fleetToken!)
        g.useStyle(pick, fields: [.paint])
        check(g.look == one, "no stale confirmation")
        configVIN = "unrelated"
        g.nextAllowedFetch = .distantPast
        g.requestFleetStyle()
        await g.connectionWork?.value
        check(g.currentProposal == nil && g.look == one, "wrong vehicle ignored")
    }
}

import Foundation
import Network
import CryptoKit
import ImageIO
import CoreGraphics

extension Check {
    @MainActor static func pairedSettings() async throws {
        let start = Date()
        try appearance24(now:start)
        let bootstrap = Data((1...32).map(UInt8.init))
        let digest = Data(SHA256.hash(data:bootstrap)).base64EncodedString()
        let imported = try PreferencePair.imported(bootstrap,modified:start,now:start,digest:digest)
        check(imported.material == bootstrap,"bootstrap is bound to the local update")
        for (data,age,claim) in [(bootstrap,1201.0,digest), (bootstrap,-3600.0,digest), (Data(bootstrap.dropLast()),0.0,digest), (bootstrap,0.0,"wrong")] {
            let item = try? PreferencePair.imported(data,modified:start.addingTimeInterval(-age),now:start,digest:claim)
            check(item == nil,"reject expired, invalid or mismatched settings bootstrap")
        }
        let standard = WindowFinish.standard
        check(standard.percent == 65 && standard.hasGlass && standard.reactsToTouch, "material default")
        var previousLight = -1.0
        for intensity in 0...100 {
            let normal = WindowFinish(percent:intensity, tint:.mintLight, reducedTransparency:false,
                                      highContrast:false, reducedMotion:false)
            let accessible = WindowFinish(percent:intensity, tint:.mintLight, reducedTransparency:false,
                                          highContrast:true, reducedMotion:true)
            let opaque = WindowFinish(percent:intensity,tint:.mintLight, reducedTransparency:true,
                                      highContrast:false,reducedMotion:false)
            check(normal.light > previousLight && normal.light <= 1, "continuous glass scale")
            check(!accessible.reactsToTouch && accessible.light <= normal.light, "reduced motion and additional contrast")
            check(!opaque.hasGlass && !opaque.reactsToTouch && opaque.light == 0 && opaque.percent == intensity,
                  "system transparency preference wins without changing the saved value")
            previousLight = normal.light
        }
        var clean = Look()
        clean.paint = "AACCEE"
        let legacy = try JSONEncoder().encode(clean)
        check(!String(decoding: legacy, as: UTF8.self).contains("glassIntensity"), "legacy style sample has no intensity field")
        let upgraded = try JSONDecoder().decode(Look.self,from:legacy)
        check(upgraded.glass == 65 && upgraded.paint == "AACCEE", "1.6 look keeps its custom paint")
        clean.glass = -1
        check(clean.glass == 0, "glass minimum")
        clean.glass = 101
        check(clean.glass == 100, "glass maximum")
        clean.glass = 38
        let restored = try JSONDecoder().decode(Look.self,from:JSONEncoder().encode(clean))
        check(restored.glass == 38, "glass persists")
        let loadedDesign = DesignFile(Look()).applying(to:restored)
        check(loadedDesign.glass == 38 && restored.visualPreset.glass == 65, "car preset is independent of the app material")
        var mac = PreferenceVersions(), phoneGlass = PreferenceVersions()
        try mac.record(PairedPreferences(look: clean),at:start,source:.mac)
        var otherLook = Look()
        otherLook.glass = 83
        try phoneGlass.record(PairedPreferences(look: otherLook),at:start,source:.phone)
        let envelope = try JSONSerialization.jsonObject(with:mac.encoded()) as! [String:Any]
        check((envelope["items"] as? [String:Any])?.count == 27 && envelope["glass"] != nil, "1.6 peer retains its wire format")
        let oldBytes = try JSONSerialization.data(withJSONObject:envelope.filter{["version","items"].contains($0.key)})
        let v16 = try PreferenceVersions.decode(oldBytes,now:start)
        let oldValues = try v16.values(at:start)
        check(oldValues.glass == Look.defaultGlass && oldValues.paint == clean.paint, "existing user defaults migrate")
        let mixed = try mac.merging(v16,now:start).values(at:start)
        check(mixed.glass == 38, "a 1.6 device never resets appearance")
        let mergedGlass = try mac.merging(phoneGlass,now:start).values(at:start)
        check(mergedGlass.glass == 83 && mergedGlass.paint == clean.paint,"initial phone preference wins")
        clean.glass = 0
        try mac.record(PairedPreferences(look:clean),at:start,source:.mac)
        let off = try phoneGlass.merging(mac,now:start).values(at:start)
        check(off.applying(to:otherLook,profile:nil).glass == 0,"later change to solid propagates")
        var invalidGlass = off
        invalidGlass.glass = 101
        denied("out of range peer intensity") { _ = try invalidGlass.fields() }
        var a = Look(), b = Look()
        a.paint = "FF2200"
        b.paint = "DCDBDA"
        a.wheels = "AAAAAA"
        b.seats = "BBBBBB"
        a.hideLocation = false
        let local = PairedPreferences(look:a,plate:"LOCAL")
        var remote = PairedPreferences(look:b,plate:"PHONE")
        var left = PreferenceVersions(), right = PreferenceVersions()
        try left.record(local,at:start,source:.mac)
        try right.record(remote,at:start,source:.phone)
        let fusion = try left.merging(right,now:start)
        let reverse = try right.merging(left,now:start)
        let result = try fusion.values(at:start)
        check(fusion == reverse && result.paint == b.paint && result.plate == "PHONE","prefer phone on initial conflict")
        check(result.wheels == a.wheels && result.seats == b.seats,"unique initial preferences retained")
        var existing = Look()
        existing.vehiclePlates = ["other":"SECRET"]
        let applied = result.applying(to:existing,profile:"test")
        check(applied.hideLocation && applied.vehiclePlates?["other"] == "SECRET" && applied.vehiclePlates?["test"] == "PHONE",
              "never move location permissions or overwrite another vehicle")
        let safe = try JSONEncoder().encode(result)
        for k in ["vin","key","token","locked","location","latitude","identity","secret","password","sentry","vehiclePlates","nicknames","hideLocation","cachePlan","background"] {
            check(!String(decoding:safe,as:UTF8.self).lowercased().contains("\"" + k.lowercased() + "\""),"sync payload excludes " + k)
        }
        let bytes = try fusion.encoded()
        let rebuilt = try PreferenceVersions.decode(bytes,now:start)
        check(rebuilt == fusion,"version round trip")
        denied("reject oversize frame") { _ = try PreferenceVersions.decode(Data(repeating:1,count:32769),now:start) }
        denied("invalid plate") { var p = local; p.plate="123456789012"; _ = try p.fields() }
        denied("bad numeric range") { var p = local; p.rate = -0.5; _ = try p.fields() }
        denied("bad UI language") { var p = local; p.language="xx"; _ = try p.fields() }
        denied("unknown fields") { _ = try PreferenceVersions.decode(Data("{}".utf8),now:start) }
        var x = fusion, y = fusion, macPrefs = result, phonePrefs = result
        macPrefs.plate = "ABC 23"
        phonePrefs.studio = .midnight
        try x.record(macPrefs,at:start,source:.mac)
        try y.record(phonePrefs,at:start.addingTimeInterval(0.5),source:.phone)
        let both = try y.merging(x,now:start.addingTimeInterval(1))
        let bothPrefs = try both.values(at:start)
        check(bothPrefs.plate == macPrefs.plate && bothPrefs.studio == .midnight, "concurrent edits converge")
        let repeatSync = try both.merging(fusion,now:start)
        check(repeatSync == both, "old frame can't undo newer edit")
        let pair = PreferencePair(material:SymmetricKey(size:.bits256).withUnsafeBytes {Data($0)})
        let session = try pair.session(for:"one-car")
        let other = try pair.session(for:"another-car")
        check(session.name != other.name && session.key != other.key && !session.name.contains("car"),"opaque per-car discovery and encryption")
        let host = SettingsLink(), phone = SettingsLink()
        defer { host.stop();phone.stop() }
        var port: NWEndpoint.Port?
        var receivedLeft = 0, receivedRight = 0
        host.loopbackReady = { port = $0 }
        host.initial = {try left.encoded()}
        phone.initial = {try right.encoded()}
        host.incoming = { data in
            receivedLeft += 1
            left = try left.merging(PreferenceVersions.decode(data,now:Date()),now:Date())
            return try left.encoded()
        }
        phone.incoming = { data in
            receivedRight += 1
            right = try right.merging(PreferenceVersions.decode(data,now:Date()),now:Date())
            return try right.encoded()
        }
        try host.start(pair,profile:"one-car",host:true)
        for _ in 0..<90 where port == nil { try await Task.sleep(for:.milliseconds(25)) }
        guard let port else { throw SnowError("Local settings test listener never ready") }
        try phone.start(pair,profile:"another-car",host:false,loopback:port)
        try await Task.sleep(for:.milliseconds(480))
        check(phone.phase != .connected && receivedLeft == 0 && receivedRight == 0,"wrong key cannot receive any preferences")
        phone.stop()
        try await Task.sleep(for:.milliseconds(100))
        try phone.start(pair,profile:"one-car",host:false,loopback:port)
        for _ in 0..<130 where host.phase != .connected || phone.phase != .connected {
            try await Task.sleep(for:.milliseconds(30))
        }
        check(phone.phase == .connected && host.phase == .connected && fusion == left && fusion == right,
              "authenticated TLS settings exchange")
        remote = result
        remote.plate = "1234"
        try right.record(remote,at:Date(),source:.phone)
        phone.send(try right.encoded())
        for _ in 0..<90 where left != right { try await Task.sleep(for:.milliseconds(22)) }
        check(left==right && receivedLeft > 0 && receivedRight > 0 && receivedLeft<6 && receivedRight<6,"change propagates once without a loop")
    }
}
extension Check {
    @MainActor static func appearance24(now:Date) throws {
        func testCar(_ family:Character, _ motor:Character, _ year:Character, _ signals:Fields = [:]) -> BodyFit? {
            var id = Array(String(repeating:"0",count:17))
            id[3]=family
            id[7]=motor
            id[9]=year
            return BodyFit.inferred(String(id),config:signals)
        }
        check(testCar("3","B","K")==BodyFit(series:.classic3), "2019 dual motor")
        check(testCar("3","T","R")==BodyFit(series:.highland,edition:.performance),"Highland")
        check(testCar("Y","L","T")==BodyFit(series:.juniper,edition:.performance),"Juniper performance")
        check(testCar("Y","B","S",["wheel_type":"Gemini19"])?.series == .originalY,"Y carryover")
        check(testCar("Y","B","T",["car_type":"model_y_standard"])?.series == .standardY,"Y standard")
        check(testCar("Y","B","T",["car_type":"model_y_l"])?.series == .longY,"Y L")
        check(testCar("S","B","D")?.series == .noseS && testCar("S","B","K")?.series == .classicS,"S generations")
        check(testCar("X","B","K")?.series == .classicX,"X older")
        check(testCar("X","6","M")==BodyFit(series:.refreshX,edition:.plaid),"X Plaid")
        check(testCar("S","6","T")==BodyFit(series:.refreshS,edition:.plaid),"S Plaid")
        check(testCar("C","E","T")==BodyFit(series:.truck,edition:.beast),"Cyberbeast")
        check(BodyFit.inferred("bad") == nil,"no unknown car identity")
        for family in BodySeries.allCases {
            for edition in family.editions {
                let body=BodyFit(series:family,edition:edition)
                check(body.valid && !body.title.isEmpty,"complete body profile")
            }
        }
        let incoming:Fields = ["timestamp":now.timeIntervalSince1970*1000,"santa_mode":1]
        let active = WinterReading(incoming,at:now)
        check(active?.current(at:now) == true && active?.current(at:now.addingTimeInterval(601)) == nil,"expiring holiday evidence")
        check(WinterReading(["santa_mode":true],at:now)==nil,"need a timestamp")
        check(WinterReading(["santa_mode":2,"timestamp":now.timeIntervalSince1970],at:now)==nil,"unknown mode")
        check(WinterReading(incoming,at:now.addingTimeInterval(-23))==nil,"future sample")
        check(WinterReading(["santa_mode":false,"timestamp":now.timeIntervalSince1970],at:now)?.active == false,"holiday off")
        guard let ctx=CGContext(data:nil,width:1280,height:480,bitsPerComponent:8,bytesPerRow:0,
              space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.noneSkipLast.rawValue)
        else { throw MergeError.invalid }
        for i in 0..<18 {
            ctx.setFillColor(red:CGFloat(i)/19,green:0.44,blue:0.79,alpha:1)
            ctx.fill(CGRect(x:i*72,y:0,width:72,height:480))
        }
        guard let image=ctx.makeImage() else { throw MergeError.invalid }
        let car="A"
        for compact in [true,false] {
            let bytes=try PlateBitmap.crop(image,compact:compact,scale:1.55,x:0.2,y:0.4)
            let other=try PlateBitmap.crop(image,compact:compact,scale:1.55,x:0.9,y:0.4)
            check(bytes != other && bytes.count <= 7168 && PlateBitmap.valid(bytes,compact:compact),"plate crop tracks position")
            check(!PlateBitmap.valid(bytes,compact:!compact),"crop dimension guard")
            check(!PlateBitmap.valid(bytes + Data([1]),compact:compact),"reject appended data")
            guard let src=CGImageSourceCreateWithData(bytes as CFData,nil),
                  let fields=CGImageSourceCopyPropertiesAtIndex(src,0,nil) as? [CFString:Any]
            else {throw MergeError.invalid}
            check(fields[kCGImagePropertyGPSDictionary]==nil &&
                  fields[kCGImagePropertyIPTCDictionary]==nil &&
                  fields[kCGImagePropertyTIFFDictionary]==nil &&
                  fields[kCGImagePropertyExifDictionary]==nil, "plate crop has no source metadata")
            var new=Look()
            let chosen=CoachworkChoice(selection:BodyFit(series:.highland,edition:.performance),winter:.preview)
            new.calipers="FCCA16"
            new.setShell(chosen,for:car)
            let art=PlateArt(theme:.picture,compact:compact,image:bytes)
            new.setPlateArt(art,for:car)
            check(new.plateStyle(for:"B").image==nil && new.shell("B").selection==nil,"per vehicle")
            let pref=PairedPreferences(look:new,profile:car)
            let exported=try JSONEncoder().encode(DesignFile(new))
            let design=try JSONDecoder().decode(DesignFile.self,from:exported)
            check(design.valid && design.applying(to: Look()).calipers=="FCCA16","portable brake finish")
            check(!String(decoding:exported,as:UTF8.self).contains("plateArtwork"),"portable style strips plate")
            let dictionary=try pref.fields()
            check(dictionary.count==32 && (dictionary["plateStyle"]?.count ?? 0)<12288,"bounded style frame")
            var store=PreferenceVersions()
            try store.record(pref,at:now,source:.phone)
            let payload=try store.encoded()
            let copy=try PreferenceVersions.decode(payload,now:now).values(at:now).applying(to:Look(),profile:car)
            check(copy.calipers=="FCCA16" && payload.count<32768 && copy.plateStyle(for:car)==art && copy.shell(car)==chosen,"plate and body cross-device round trip")
            let old=try JSONSerialization.jsonObject(with:payload) as! [String:Any]
            let legacy=try JSONSerialization.data(withJSONObject:old.filter{!["bodyStyle","plateStyle","calipers"].contains($0.key)})
            let peer=try PreferenceVersions.decode(legacy,now:now)
            let merged=try peer.merging(store,now:now).values(at:now)
            check(merged.calipers=="FCCA16" && merged.bodyStyle==chosen && merged.plateStyle==art,"pre 2.0 peer retains new settings")
            var invalid=pref
            invalid.calipers="#00FF00"
            check((try? invalid.fields())==nil,"reject malformed brake tint")
            invalid=pref
            invalid.plateStyle.image=Data([0,1,2])
            check((try? invalid.fields())==nil,"reject non-jpeg payload")
            invalid=pref
            invalid.bodyStyle.selection=BodyFit(series:.classic3,edition:.plaid)
            check((try? invalid.fields())==nil,"reject non-existent edition")
        }
    }
}

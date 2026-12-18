import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

enum PlateTheme: String, Codable, CaseIterable {
    case graphite, europe, midnight, coast, aurora, picture
    var name: String {
        switch self {
        case .graphite: return L("Graphit")
        case .europe: return L("Europa")
        case .midnight: return L("Gold")
        case .coast: return L("Küste")
        case .aurora: return "Aurora"
        case .picture: return L("Foto")
        }
    }
    var colors: (String,String) {
        switch self {
        case .graphite: return ("15212D","F7FBFF")
        case .europe: return ("F4F7FA","17202B")
        case .midnight: return ("101218","FFD478")
        case .coast: return ("FFF4D9","20264F")
        case .aurora: return ("125463","E0FFF9")
        case .picture: return ("242A3B","FFFFFF")
        }
    }
}

struct PlateArt: Codable, Equatable {
    var theme: PlateTheme = .graphite
    var compact = false
    var tag = "D"
    var customInk: String?
    var background: String?
    var image: Data?
    var shadow = 36
    static let tags = ["D","A","B","BG","CY","CZ","DK","E","EST","F","FIN","GR","H","HR","I","IRL","L","LT","LV","M","NL","P","PL","RO","S","SK","SLO"]
    static let inks = ["FFFFFF","131721","FFE0A0","FF997F","8FFFE6","BFCCFF"]
    static let paints = ["F5F7F9","131820","5F1B2C","17375C","27645C","765632"]
    var ink:String { customInk ?? theme.colors.1 }
    var fill:String { background ?? theme.colors.0 }
    var valid: Bool {
        guard Self.tags.contains(tag), (0...85).contains(shadow),
              customInk.map(Self.inks.contains) != false, background.map(Self.paints.contains) != false,
              (theme == .picture) == (image != nil) else { return false }
        if let image { return PlateBitmap.valid(image,compact:compact) }
        return true
    }
    mutating func apply(_ value:PlateTheme) {
        theme = value
        customInk = nil
        background = nil
        if value != .picture { image = nil }
        if value == .coast { compact = true }
        if value == .europe { compact = false }
    }
    var sceneData:Fields {
        var result:Fields = ["theme":theme.rawValue,"compact":compact,"tag":tag,
                             "ink":"#"+ink,"fill":"#"+fill,"shadow":shadow]
        if let image,theme == .picture { result["pixels"] = image.base64EncodedString() }
        return result
    }
}

/// Pixels are drawn into a new sRGB buffer. No source container, EXIF,
/// location, capture date, face data or filename is retained in preferences.
enum PlateBitmap {
    enum Failure:Error { case invalid }
    static let limit = 7168
    static func size(_ compact:Bool) -> CGSize {
        compact ? CGSize(width:320,height:160) : CGSize(width:504,height:90)
    }
    static func preview(_ data:Data) throws -> CGImage {
        guard data.count <= 45_000_000, let src = CGImageSourceCreateWithData(data as CFData,
           [kCGImageSourceShouldCache:false] as CFDictionary),
           CGImageSourceGetCount(src)>0, let type = CGImageSourceGetType(src) as String?,
           UTType(type)?.conforms(to:.image) == true,
           let props = CGImageSourceCopyPropertiesAtIndex(src,0,nil) as? [CFString:Any],
           let w = props[kCGImagePropertyPixelWidth] as? Int, let h = props[kCGImagePropertyPixelHeight] as? Int,
           (32...20000).contains(w), (32...20000).contains(h), w*h <= 120_000_000,
           let image = CGImageSourceCreateThumbnailAtIndex(src,0,[
             kCGImageSourceThumbnailMaxPixelSize:1600,kCGImageSourceCreateThumbnailFromImageAlways:true,
             kCGImageSourceCreateThumbnailWithTransform:true,kCGImageSourceShouldCacheImmediately:true
           ] as CFDictionary) else { throw Failure.invalid }
        return image
    }
    // Even an image created from a clean bitmap can acquire a new EXIF
    // envelope from ImageIO. Remove these segments too. Retain the codec
    // tables and the freshly generated sRGB profile, never a source file.
    private static func stripped(_ data:Data) -> Data? {
        let bytes = [UInt8](data)
        guard bytes.starts(with:[0xff,0xd8]) else {return nil}
        var out=Data(bytes.prefix(2)), i=2
        while i+3 < bytes.count {
            guard bytes[i]==0xff else {return nil}
            let marker=bytes[i+1]
            let n=Int(bytes[i+2])*256+Int(bytes[i+3])
            guard n >= 2, i+2+n <= bytes.count else {return nil}
            if marker == 0xda {
                out.append(contentsOf:bytes[i...])
                return out
            }
            if !(0xe1...0xef).contains(marker) && marker != 0xfe ||
                (marker == 0xe2 && bytes[(i+4)..<(i+2+n)].starts(with:"ICC_PROFILE".utf8)) {
                out.append(contentsOf:bytes[i..<(i+2+n)])
            }
            i += 2+n
        }
        return nil
    }
    static func valid(_ data:Data,compact:Bool)->Bool {
        guard data.count <= limit, data.starts(with:[0xff,0xd8]),data.suffix(2)==Data([0xff,0xd9]),
              let source = CGImageSourceCreateWithData(data as CFData,nil),
              CGImageSourceGetCount(source)==1,CGImageSourceGetType(source) as String? == UTType.jpeg.identifier,
              let p = CGImageSourceCopyPropertiesAtIndex(source,0,nil) as? [CFString:Any],
              p[kCGImagePropertyGPSDictionary] == nil, p[kCGImagePropertyIPTCDictionary] == nil,
              p[kCGImagePropertyExifDictionary] == nil, p[kCGImagePropertyTIFFDictionary] == nil,
              p[kCGImagePropertyPixelWidth] as? Int == Int(size(compact).width),
              p[kCGImagePropertyPixelHeight] as? Int == Int(size(compact).height) else { return false }
        return true
    }
    static func frame(source:CGSize,view:CGSize,scale:Double,x:Double,y:Double)->CGRect {
        let fit = max(view.width/max(1,source.width),view.height/max(1,source.height)) * min(4,max(1,scale))
        let w = source.width*fit,h = source.height*fit
        return CGRect(x:(view.width-w)*min(1,max(0,x)),y:(view.height-h)*min(1,max(0,y)),width:w,height:h)
    }
    static func crop(_ image:CGImage,compact:Bool,scale:Double,x:Double,y:Double) throws -> Data {
        guard scale.isFinite,x.isFinite,y.isFinite else { throw Failure.invalid }
        let size = size(compact)
        guard let space = CGColorSpace(name:CGColorSpace.sRGB),
              let target = CGContext(data:nil,width:Int(size.width),height:Int(size.height),bitsPerComponent:8,
                                bytesPerRow:0,space:space,bitmapInfo:CGImageAlphaInfo.noneSkipLast.rawValue)
        else { throw Failure.invalid }
        target.interpolationQuality = .high
        target.setFillColor(CGColor(gray:0.14,alpha:1))
        target.fill(CGRect(origin:.zero,size:size))
        let draw = frame(source:CGSize(width:image.width,height:image.height),view:size,scale:scale,x:x,y:1-y)
        target.draw(image,in:draw)
        guard let crop = target.makeImage() else { throw Failure.invalid }
        for quality in [0.86,0.72,0.60,0.46,0.32,0.19,0.08] {
            let buffer = NSMutableData()
            guard let dest = CGImageDestinationCreateWithData(buffer,UTType.jpeg.identifier as CFString,1,nil) else {
                throw Failure.invalid
            }
            CGImageDestinationAddImage(dest,crop,[kCGImageDestinationLossyCompressionQuality:quality] as CFDictionary)
            if CGImageDestinationFinalize(dest), let clean=stripped(buffer as Data), valid(clean,compact:compact) { return clean }
        }
        throw Failure.invalid
    }
}
extension Look {
    func plateStyle(for id:String?) -> PlateArt { plateArtwork?[id ?? "demo"] ?? PlateArt() }
    mutating func setPlateArt(_ art:PlateArt,for id:String?) {
        guard art.valid else { return }
        var values = plateArtwork ?? [:]
        values[id ?? "demo"] = art == PlateArt() ? nil : art
        plateArtwork = values.isEmpty ? nil : values
    }
}
@MainActor extension Garage {
    var plateArt:PlateArt {
        get { look.plateStyle(for:aliasID) }
        set {
            guard isDemo || aliasID != nil, plateArt != newValue else { return }
            var next = look
            next.setPlateArt(newValue,for:aliasID)
            look = next
        }
    }
}

import CoreGraphics
// Local vector source for the VoltLane app icon. No online icon assets.
import Foundation
import ImageIO

func ink(_ value: Int, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(
        srgbRed: CGFloat((value >> 16) & 255) / 255, green: CGFloat((value >> 8) & 255) / 255,
        blue: CGFloat(value & 255) / 255, alpha: alpha)
}
let space = CGColorSpace(name: CGColorSpace.sRGB)!
func gradient(_ colors: [CGColor], _ stops: [CGFloat]) -> CGGradient {
    CGGradient(colorsSpace: space, colors: colors as CFArray, locations: stops)!
}
func icon(_ n: Int, mac: Bool, to url: URL) throws {
    let c = CGContext(
        data: nil, width: n, height: n, bitsPerComponent: 8, bytesPerRow: 4 * n, space: space,
        bitmapInfo: mac ? CGImageAlphaInfo.premultipliedLast.rawValue : CGImageAlphaInfo.noneSkipLast.rawValue)!
    c.scaleBy(x: CGFloat(n) / 1024, y: CGFloat(n) / 1024)
    if mac {
        c.translateBy(x: 97, y: 103)
        c.scaleBy(x: 0.81, y: 0.81)
    }
    let center = CGPoint(x: 512, y: 512)
    let rect = CGRect(x: 0, y: 0, width: 1024, height: 1024)
    let square = CGPath(roundedRect: rect, cornerWidth: 222, cornerHeight: 222, transform: nil)
    if mac {
        c.saveGState()
        c.setShadow(
            offset: CGSize(width: 0, height: -16 * CGFloat(n) / 1024), blur: 23 * CGFloat(n) / 1024,
            color: ink(0x030916, 0.44))
        c.addPath(square)
        c.setFillColor(ink(0x0C161C))
        c.fillPath()
        c.restoreGState()
        c.addPath(square)
        c.clip()
    }
    let bg = gradient(
        [ink(0x354964), ink(0x152D3E), ink(0x0D1D2D), ink(0x070F19), ink(0x040C12)], [0, 0.2, 0.38, 0.74, 1])
    c.drawLinearGradient(
        bg, start: CGPoint(x: 128, y: 1110), end: CGPoint(x: 760, y: -25),
        options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    let halo = gradient([ink(0x20D8CA, 0.26), ink(0x289CA3, 0.10), ink(0x081726, 0)], [0, 0.65, 1])
    c.drawRadialGradient(
        halo, startCenter: center, startRadius: 20, endCenter: center, endRadius: 470,
        options: [.drawsBeforeStartLocation])
    let lamp = CGPoint(x: 846, y: 45)
    c.drawRadialGradient(
        gradient([ink(0x19EBC0, 0.17), ink(0x1D7072, 0)], [0, 1]), startCenter: lamp, startRadius: 0, endCenter: lamp,
        endRadius: 740, options: [])
    if mac {
        c.saveGState()
        c.addPath(square)
        c.setLineWidth(16)
        c.replacePathWithStrokedPath()
        c.clip()
        c.drawLinearGradient(
            gradient(
                [ink(0xDAEFFF, 0.77), ink(0xD6E8FF, 0.04), ink(0x476797, 0.09), ink(0x6CBEE0, 0.4)],
                [0, 0.26, 0.80, 1]), start: CGPoint(x: 480, y: 1024), end: CGPoint(x: 520, y: 0), options: [])
        c.restoreGState()
    }
    c.translateBy(x: 0, y: 1024)
    c.scaleBy(x: 1, y: -1)
    func ribbon(_ path: CGPath, _ colors: [Int], _ start: CGPoint, _ end: CGPoint) {
        c.saveGState()
        c.setShadow(offset: CGSize(width: 0, height: -19 * CGFloat(n) / 1024),
                    blur: 45 * CGFloat(n) / 1024, color: ink(0x000D1C, 0.58))
        c.addPath(path)
        c.setFillColor(ink(colors[1]))
        c.fillPath()
        c.restoreGState()
        c.saveGState()
        c.addPath(path)
        c.clip()
        c.drawLinearGradient(gradient(colors.map { ink($0) }, [0, 0.33, 0.68, 1]),
                             start: start, end: end, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        c.addPath(path)
        c.setLineWidth(5)
        c.replacePathWithStrokedPath()
        c.clip()
        c.drawLinearGradient(gradient([ink(0xFBFFFF, 0.85), ink(0xFCFFFF, 0.06), ink(0xD4FFFC, 0.4)],[0,0.44,1]),
                             start: start, end: end, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        c.restoreGState()
    }
    ribbon(LaneGlyph.approach, [0xFBFFFF, 0xC6E4EC, 0x6C9FAF, 0x24516E], CGPoint(x: 236,y: 232), CGPoint(x: 421, y: 719))
    ribbon(LaneGlyph.express, [0xCBFFFB, 0x7CFBDE, 0x21E3B7, 0x08B697], CGPoint(x: 825,y: 236), CGPoint(x: 548,y: 790))
    c.saveGState()
    c.addPath(LaneGlyph.glint)
    c.clip()
    c.drawLinearGradient(gradient([ink(0x0D2433,0.07),ink(0x0D2533,0.93),ink(0x123641,0.26)],[0,0.6,1]),
        start:CGPoint(x:782,y:297),end:CGPoint(x:480,y:741),options:[])
    c.restoreGState()
    guard let image = c.makeImage(),
        let out = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil)
    else { fatalError("Icon-Ausgabe nicht verfügbar.") }
    CGImageDestinationAddImage(out, image, nil)
    precondition(CGImageDestinationFinalize(out))
}
let root = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let assets = URL(fileURLWithPath: "VoltLane/Assets/Assets.xcassets", isDirectory: true)
let catalog = assets.appendingPathComponent("AppIcon.appiconset")
let iconset = root.appendingPathComponent("VoltLane.iconset")
for directory in [assets, catalog, iconset] {
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
}
let info: [String: Any] = ["version": 1, "author": "xcode"]
var images = [[String: String]]()
func dumpJSON(_ fields: [String: Any], to folder: URL) throws {
    let json = try JSONSerialization.data(withJSONObject: fields, options: [.prettyPrinted, .sortedKeys])
    try json.write(to: folder.appendingPathComponent("Contents.json"))
}
try icon(1024, mac: false, to: catalog.appendingPathComponent("iOS.png"))
images.append(["filename": "iOS.png", "platform": "ios", "idiom": "universal", "size": "1024x1024"])
for size in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let filename = "icon_\(size)x\(size)" + (scale == 1 ? "" : "@2x") + ".png"
        try icon(size * scale, mac: true, to: iconset.appendingPathComponent(filename))
        try Data(contentsOf: iconset.appendingPathComponent(filename)).write(
            to: catalog.appendingPathComponent(filename))
        images.append(["filename": filename, "idiom": "mac", "scale": "\(scale)x", "size": "\(size)x\(size)"])
    }
}
try dumpJSON(["info": info], to: assets)
try dumpJSON(["info": info, "images": images], to: catalog)

import CoreGraphics
import Foundation
import ImageIO

/// Normalised to the upright image. A wheel seen from the side can be an
/// ellipse. The centre of the hub can also differ from the centre of its lip.
struct WheelFit: Equatable, Sendable {
    var x: Double = 0.5
    var y: Double = 0.5
    var radius: Double = 0.36
    var ratio: Double = 1
    var tilt: Double = 0
    var hubX: Double = 0
    var hubY: Double = 0

    func point(angle: Double, scale: Double, width: Double, height: Double) -> CGPoint {
        let c = cos(tilt)
        let s = sin(tilt)
        let r = radius * min(width, height)
        // A projective disk map preserves the rim and moves the hub. A
        // linear stretch alone misaligns opposite spokes on oblique views.
        let dx = cos(angle) * scale
        let dy = sin(angle) * scale
        let dot = dx * hubX + dy * hubY
        let k = sqrt(max(0, 1 - hubX * hubX - hubY * hubY))
        let adjust = 1 + dot / (1 + k)
        let a = (k * dx + adjust * hubX) * r * ratio / (1 + dot)
        let b = (k * dy + adjust * hubY) * r / (1 + dot)
        return CGPoint(x: x * width + c * a - s * b, y: y * height + s * a + c * b)
    }
}

/// A folded spoke silhouette. The data is a small quantised mesh control
/// grid for one sector. No original photo, EXIF, filename or full pixel data.
struct SpokeShape: Codable, Equatable, Sendable {
    static let columns = 40
    static let rows = 18
    let count: Int
    let section: Data
    /// Thousandths of the rim radius at 34% and 80% of radius.
    /// Older designs omit these optional measurements.
    struct Walls: Codable, Equatable, Sendable {
        let inner, outer, phase: Int
        var valid: Bool { (30...160).contains(inner) && (40...200).contains(outer) && (0...1000).contains(phase) }
    }
    var walls: Walls?
    var valid: Bool {
        (3...24).contains(count) && (walls == nil || (count <= 12 && walls?.valid == true))
            && section.count == Self.rows * Self.columns
            && section.allSatisfy { $0 <= 15 } && section.contains { $0 >= 10 } && section.contains { $0 <= 5 }
    }
}

struct WheelImage: @unchecked Sendable {
    // All backing buffers are immutable, including the orientation-corrected CGImage.
    let picture: CGImage
    let width: Int
    let height: Int
    private let luminance: [UInt8]
    enum Invalid: Error { case file, featureless }

    init(data: Data) throws {
        guard !data.isEmpty, data.count <= 30 * 1024 * 1024,
            let source = CGImageSourceCreateWithData(
                data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
            let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
            let w = props[kCGImagePropertyPixelWidth] as? Int, let h = props[kCGImagePropertyPixelHeight] as? Int,
            w >= 96, h >= 96, w <= 24000, h <= 24000, max(w, h) <= 6 * min(w, h), w * h <= 120_000_000
        else { throw Invalid.file }
        let options: [CFString: Any] = [
            kCGImageSourceThumbnailMaxPixelSize: 1152, kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceShouldCacheImmediately: true,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            throw Invalid.file
        }
        let cols = image.width
        let rows = image.height
        var pixels = [UInt8](repeating: 0, count: cols * rows)
        let ok = pixels.withUnsafeMutableBytes { p -> Bool in
            guard
                let context = CGContext(
                    data: p.baseAddress, width: cols, height: rows, bitsPerComponent: 8, bytesPerRow: cols,
                    space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)
            else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: cols, height: rows))
            return true
        }
        guard ok else { throw Invalid.file }
        picture = image
        width = cols
        height = rows
        luminance = pixels
    }

    private func ray(_ candidate: WheelFit, at angle: Double, scale: Double) -> Double {
        let p = candidate.point(angle: angle, scale: scale, width: Double(width), height: Double(height))
        let x = Int(p.x.rounded())
        let y = Int(p.y.rounded())
        guard x >= 0, x < width, y >= 0, y < height else { return 0 }
        return Double(luminance[y * width + x])
    }

    // Score the continuous metal lip against the darker rubber outside.
    // Log intensity helps when half of the same wheel is deep in shadow.
    private func certainty(_ fit: WheelFit, steps: Int) -> Double {
        var score = 0.0
        var count = 0.0
        for n in 0..<steps {
            let a = Double(n) * 2 * .pi / Double(steps)
            let lip = max(ray(fit, at: a, scale: 0.99), ray(fit, at: a, scale: 0.974))
            let tyre = (ray(fit, at: a, scale: 1.027) + ray(fit, at: a, scale: 1.062)) * 0.5
            let edge = (lip - tyre) / (20 + tyre * 0.6)
            score += min(1.7, max(-0.9, edge))
            if edge > 0.22 { count += 1 }
        }
        return (score + 0.8 * count) / Double(steps) + fit.radius * 0.24
    }

    func locate() -> WheelFit {
        let w = Double(width)
        let h = Double(height)
        let root = min(w, h)
        var coarse: [(WheelFit, Double)] = []
        let ring = (0..<32).map { (cos(Double($0) * .pi / 16), sin(Double($0) * .pi / 16)) }
        for ratio in [0.42, 0.58, 0.75, 0.88, 1.0] {
            for tilt: Double in (ratio == 1 ? [0] : [-0.24, 0, 0.24]) {
                var best: [(WheelFit, Double)] = []
                let c = cos(tilt)
                let s = sin(tilt)
                let vector = ring.map { a, b in (a * ratio * c - b * s, a * ratio * s + b * c) }
                for percent in stride(from: 12, through: 48, by: 2) {
                    if Task.isCancelled { return WheelFit() }
                    let f = Double(percent) / 100
                    let r = f * root
                    let xBorder = Int(ceil(r * hypot(ratio * c, s) * 1.062)) + 2
                    let yBorder = Int(ceil(r * hypot(ratio * s, c) * 1.062)) + 2
                    guard xBorder * 2 < width, yBorder * 2 < height else { continue }
                    let offsets = vector.map { u, v -> (Int, Int, Int) in
                        func delta(_ k: Double) -> Int {
                            Int((u * r * k).rounded()) + width * Int((v * r * k).rounded())
                        }
                        return (delta(0.956), delta(0.99), delta(1.054))
                    }
                    let step = max(3, Int(root * 0.022))
                    for y in stride(from: yBorder, to: height - yBorder, by: step) {
                        for x in stride(from: xBorder, to: width - xBorder, by: step) {
                            let center = y * width + x
                            var sum = 0.0
                            for (a, b, t) in offsets {
                                let color = Double(max(luminance[center + a], luminance[center + b]))
                                let rubber = Double(luminance[center + t])
                                let edge = (color - rubber) / (19 + rubber * 0.62)
                                sum += min(1.6, max(-1, edge)) + (edge > 0.22 ? 0.9 : 0)
                            }
                            let rank = sum / 32 + f * 0.46 - 0.12 * abs(Double(x) / w - 0.5)
                            if best.count < 4 || rank > best.last!.1 {
                                let guess = WheelFit(
                                    x: Double(x) / w, y: Double(y) / h, radius: f, ratio: ratio, tilt: tilt)
                                best.append((guess, rank))
                                best.sort { $0.1 > $1.1 }
                                if best.count > 4 { best.removeLast() }
                            }
                        }
                    }
                }
                coarse += best
            }
        }
        var best = WheelFit()
        var high = 0.0
        for (start, _) in coarse.sorted(by: { $0.1 > $1.1 }).prefix(52) {
            var refined = start
            var value = certainty(start, steps: 68)
            for increment in [0.016, 0.010, 0.007, 0.004, 0.002, 0.001] {
                for axis in 0..<5 {
                    let before = refined
                    for sign in [-1.0, 1.0] {
                        var test = before
                        let step = increment * sign
                        switch axis {
                        case 0: test.x += step * root / w
                        case 1: test.y += step * root / h
                        case 2: test.radius += step
                        case 3: test.ratio += step * 1.9
                        default: test.tilt += step * 2.7
                        }
                        guard (0.08...0.52).contains(test.radius), (0.30...1.04).contains(test.ratio) else { continue }
                        let rank = certainty(test, steps: 68)
                        if rank > value {
                            value = rank
                            refined = test
                        }
                    }
                }
            }
            let final = certainty(refined, steps: 222)
            if final > high {
                high = final
                best = refined
            }
        }
        return best
    }
}

extension WheelImage {
    /// Each ring may be rotated relative to its neighbours (turbine blades).
    /// Score energy per ring before averaging, so the spoke count is
    /// independent of the twist. Low harmonics include shadows and brakes.
    private func spectrum(_ fit: WheelFit, at order: Int? = nil) -> [Double] {
        let n = 180
        let angles = (0..<n).map { Double($0) * 2 * Double.pi / Double(n) }
        let sine = angles.map(sin)
        let cosine = angles.map(cos)
        var energy = [Double](repeating: 0, count: 49)
        let orders: ClosedRange<Int> = order.map { $0...$0 } ?? (3...48)
        for k in 0..<8 {
            let r = 0.30 + Double(k) * 0.084
            let values = angles.map { log(12 + ray(fit, at: $0, scale: r)) }
            let mean = values.reduce(0, +) / Double(n)
            let variance = max(0.012, values.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(n))
            for m in orders {
                var x = 0.0
                var y = 0.0
                for j in 0..<n {
                    let i = (j * m) % n
                    x += values[j] * cosine[i]
                    y += values[j] * sine[i]
                }
                energy[m] += (x * x + y * y) / (Double(n * n * 4) * variance)
            }
        }
        return energy
    }

    private func orders(_ fit: WheelFit) -> [(Int, Double)] {
        let e = spectrum(fit)
        return (3...24).map { m in
            var power = e[m]
            if e[m] > 0.10 * e[m * 2] { power += 0.79 * e[m * 2] }
            if m * 3 < e.count { power += 0.5 * e[m * 3] }
            if m == 3 { power *= 0.72 }
            return (m, power)
        }.sorted { $0.1 > $1.1 }
    }

    func best(_ input: WheelFit) -> (WheelFit, Int, Double) {
        var ranked = [(WheelFit, Int, Double)]()
        for u in [-0.18, -0.09, 0, 0.09, 0.18] {
            for v in [-0.12, 0, 0.12] {
                var fit = input
                fit.hubX = u
                fit.hubY = v
                let votes = orders(fit)
                for (o, score) in votes.prefix(4) { ranked.append((fit, o, score)) }
            }
        }
        var best = (input, 5, 0.0)
        var used = Set<Int>()
        for (f, n, _) in ranked.sorted(by: { $0.2 > $1.2 }) where used.insert(n).inserted {
            if used.count > 5 || Task.isCancelled { break }
            var fit = f
            var score = spectrum(f, at: n)[n]
            for increment in [0.07, 0.04, 0.024, 0.013, 0.008, 0.004] {
                for axis in 0..<6 {
                    let before = fit
                    for sign in [-1.0, 1.0] {
                        var test = before
                        let step = increment * sign
                        switch axis {
                        case 0: test.hubX += step
                        case 1: test.hubY += step
                        case 2: test.ratio += step * 0.52
                        case 3: test.tilt += step * 0.56
                        case 4: test.x += step * test.radius * Double(min(width, height)) / Double(width) * 0.52
                        default: test.y += step * test.radius * Double(min(width, height)) / Double(height) * 0.52
                        }
                        guard abs(test.hubX) <= 0.19, abs(test.hubY) <= 0.19,
                            test.ratio >= 0.30, test.ratio <= 1.04
                        else { continue }
                        let next = spectrum(test, at: n)[n]
                        if next > score {
                            fit = test
                            score = next
                        }
                    }
                }
            }
            if let pick = orders(fit).first, pick.1 > best.2 { best = (fit, pick.0, pick.1) }
        }
        let n = best.1
        if n >= 6 && n % 2 == 0 {
            let e = spectrum(best.0)
            let sub = n / 2
            let opposing = stride(from: sub, through: min(7 * sub, 48), by: n).reduce(0) { $0 + e[$1] }
            if opposing > 0.19 * e[n] && e[3 * sub] > 0.06 * e[n] { best.1 = sub }
        }
        let fit = best.0
        var polished = fit
        func score(_ f: WheelFit) -> Double {
            var contrast = 0.0
            var match = 0.0
            for k in 0..<120 {
                let t = Double(k) * 2 * Double.pi / 120
                let lip = max(ray(f, at: t, scale: 0.991), ray(f, at: t, scale: 0.982))
                let out = ray(f, at: t, scale: 1.027)
                let inner = ray(f, at: t, scale: 0.935)
                contrast += min(1.0, max(-0.4, (lip - out) / (20 + out * 0.52)))
                if lip > out * 1.12 + 5, lip > inner * 0.8 { match += 1 }
            }
            return (contrast + match) / 120 + 1.9 * spectrum(f, at: n)[n]
        }
        var high = score(fit)
        for inc in [0.07, 0.038, 0.022, 0.014, 0.008, 0.005, 0.003, 0.002] {
            for axis in 0..<7 {
                let old = polished
                for direction in [-1.0, 1.0] {
                    var f = old
                    let sign = inc * direction
                    switch axis {
                    case 0: f.radius *= 1 + sign
                    case 1: f.x += f.radius * sign * Double(min(width, height)) / Double(width)
                    case 2: f.y += f.radius * sign * Double(min(width, height)) / Double(height)
                    case 3: f.ratio += sign
                    case 4: f.tilt += sign
                    case 5: f.hubX += sign
                    default: f.hubY += sign
                    }
                    guard abs(f.hubX) <= 0.22, abs(f.hubY) <= 0.22, (0.30...1.04).contains(f.ratio),
                        (0.08...0.52).contains(f.radius), abs(f.tilt) < 0.6
                    else { continue }
                    let value = score(f)
                    if value > high {
                        high = value
                        polished = f
                    }
                }
            }
        }
        best.0 = polished
        // A dusty sidewall may be brighter than the lip. Only replace the
        // original fit when both the concentric arcs and the independent
        // spoke-wall test agree. Split and turbine profiles keep their sweep.
        if !Task.isCancelled, best.1 <= 12 || best.2 < 0.25 {
            let (round, coverage) = roundSeed()
            if coverage > 0.69 {
                let votes = orders(round)
                let choices = Set([best.1] + votes.prefix(3).map(\.0)).sorted()
                var strongest = 0.0
                for k in choices where (3...12).contains(k) {
                    if Task.isCancelled { break }
                    let line = straight(round, count: k, tuneHub: true)
                    let rank = line.score + (k == best.1 ? 0.03 : 0)
                    if line.confirmed && rank > strongest {
                        strongest = rank
                        best = (line.fit, k, line.score)
                    }
                }
            }
        }
        return best
    }
}

extension WheelImage {
    /// Neutral finish estimate only. Saturated details in the scene such
    /// as brake callipers must never become the finish of a wheel.
    func tint(_ fit: WheelFit) -> String {
        var levels = [Double]()
        for row in 0..<6 {
            for j in 0..<96 {
                levels.append(ray(fit, at: Double(j) * Double.pi / 48, scale: 0.41 + 0.079 * Double(row)))
            }
        }
        let highlight = levels.sorted()[levels.count * 82 / 100]
        if highlight < 67 { return "484C55" }
        if highlight < 126 { return "838995" }
        return "B3B7BC"
    }

    /// Estimate one repeated sector in polar coordinates. Normalise each
    /// blade separately and pool the middle votes to suppress the stationary
    /// calliper, valve, specular highlights and the shadows of the body.
    func profile(_ fit: WheelFit, count: Int) throws -> SpokeShape {
        guard (3...24).contains(count) else { throw Invalid.featureless }
        let cols = SpokeShape.columns
        let rows = SpokeShape.rows
        let cycle = 2 * Double.pi / Double(count)
        var grid = [Double](repeating: 0, count: cols * rows)
        var info = 0
        for row in 0..<rows {
            let radius = 0.235 + Double(row) * 0.647 / Double(rows - 1)
            var pool = [[Double]](repeating: [], count: cols)
            for k in 0..<count {
                let samples: [Double] = (0..<cols).map { j in
                    let a = (Double(k) + Double(j) / Double(cols)) * cycle
                    let left = ray(fit, at: a, scale: radius - 0.007)
                    let mid = ray(fit, at: a, scale: radius)
                    let right = ray(fit, at: a, scale: radius + 0.007)
                    return log(12 + (left + 2 * mid + right) * 0.25)
                }
                let levels = samples.sorted()
                let dark = levels[3]
                let span = levels[cols - 5] - dark
                if span < 0.08 { continue }
                for j in 0..<cols { pool[j].append(min(1, max(0, (samples[j] - dark) / span))) }
            }
            guard pool[0].count >= max(2, count / 3) else { continue }
            var ring = pool.map { sequence -> Double in
                let trim = sequence.count / 4
                let sorted = sequence.sorted()
                let votes = sorted.dropFirst(trim).dropLast(trim)
                return votes.reduce(0, +) / Double(votes.count)
            }
            let smooth = (0..<cols).map { j -> Double in
                (2 * ring[j] + ring[(j + 1) % cols] + ring[(j + cols - 1) % cols]) * 0.25
            }
            let ordered = smooth.sorted()
            let low = ordered[2]
            let high = ordered[cols - 3]
            guard high - low > 0.17 else { continue }
            info += 1
            ring = smooth.map { min(1, max(0, ($0 - low) / (high - low))) }
            for j in 0..<cols { grid[row * cols + j] = ring[j] }
        }
        guard info >= rows / 2 else { throw Invalid.featureless }
        var bytes = Data()
        for row in 0..<rows {
            for j in 0..<cols {
                var value = 0.0
                var sum = 0.0
                for k in max(0, row - 2)...min(rows - 1, row + 2) {
                    let weight = Double([5, 3, 1][abs(row - k)])
                    value += grid[k * cols + j] * weight
                    sum += weight
                }
                bytes.append(UInt8((value * 15 / sum).rounded()))
            }
        }
        var shape = SpokeShape(count: count, section: bytes)
        let line = straight(fit, count: count)
        if line.confirmed {
            // Angle in a single sector measured clockwise from twelve o'clock.
            let turns = line.phase + (fit.tilt + .pi / 2) * Double(count) / (2 * .pi)
            shape.walls = .init(
                inner: Int((line.start * 1000).rounded()), outer: Int((line.end * 1000).rounded()),
                phase: Int(((turns - floor(turns)) * 1000).rounded()))
        }
        guard shape.valid else { throw Invalid.featureless }
        return shape
    }
}

extension SpokeShape {
    struct Station: Equatable, Sendable {
        var center: Double
        var half: Double
    }

    /// Follow connected spoke contours from the hub to the outer lip.
    /// The angular seam can pass straight through a blade. Keep centres
    /// unwrapped and bridge missing rows instead of extruding reflections.
    func tracks(inverted: Bool, threshold: Int) -> [[Station]] {
        guard valid, (4...12).contains(threshold) else { return [] }
        let n = Self.columns
        let rows = Self.rows
        let level = Double(threshold) - 0.5
        func spans(_ row: Int) -> [Station] {
            func sample(_ i: Int) -> Double {
                let v = Double(section[section.startIndex + row * n + (i + n) % n])
                return inverted ? 15 - v : v
            }
            func boundary(_ j: Int) -> Double {
                let left = sample(j - 1)
                let right = sample(j)
                return (Double(j - 1) + (level - left) / (right - left)) / Double(n)
            }
            var found: [Station] = []
            for j in 0..<n where sample(j) >= level && sample(j - 1) < level {
                var end = j + 1
                while end < j + n && sample(end) >= level { end += 1 }
                let a = boundary(j)
                let b = boundary(end)
                if b - a > 0.064, b - a < 0.945 { found.append(Station(center: (a + b) * 0.5, half: (b - a) * 0.5)) }
            }
            return found.sorted { $0.half > $1.half }
        }
        let sections = (0..<rows).map(spans)
        guard sections.filter({ !$0.isEmpty }).count >= rows / 2 else { return [] }
        let repeated = sections.filter { $0.count >= 2 }.count >= rows * 3 / 5 && count <= 12
        let width = repeated ? 2 : 1
        let order = (0..<rows).sorted { abs($0 - rows / 2) < abs($1 - rows / 2) }
        guard
            let anchor = order.first(where: { sections[$0].count == width })
                ?? order.first(where: { sections[$0].count >= width })
        else { return [] }
        let first = Array(sections[anchor].prefix(width))
        var paths = first.map { [Station](repeating: $0, count: rows) }
        for direction in [-1, 1] {
            var j = anchor + direction
            while j >= 0 && j < rows {
                var pool = sections[j]
                for index in 0..<width {
                    let old = paths[index][j - direction]
                    func cost(_ item: Station) -> Double {
                        let shift = item.center - old.center
                        return abs(shift - shift.rounded()) + abs(item.half - old.half) * 0.52
                    }
                    guard let next = pool.indices.min(by: { cost(pool[$0]) < cost(pool[$1]) }), cost(pool[next]) < 0.24
                    else {
                        paths[index][j] = old
                        continue
                    }
                    var station = pool.remove(at: next)
                    station.center += (old.center - station.center).rounded()
                    station.half = min(station.half, 0.46 / Double(width))
                    paths[index][j] = station
                }
                j += direction
            }
        }
        return paths.map { line in
            (0..<rows).map { j in
                var c = 0.0
                var h = 0.0
                var weight = 0.0
                for k in max(0, j - 2)...min(rows - 1, j + 2) {
                    let w = Double([6, 4, 1][abs(k - j)])
                    c += w * line[k].center
                    h += w * line[k].half
                    weight += w
                }
                return Station(center: c / weight, half: max(0.038, min(0.457 / Double(width), h / weight)))
            }
        }
    }
}

extension WheelImage {
    static func localData(_ url: URL, maxBytes: Int = 30 * 1024 * 1024) throws -> Data {
        guard url.isFileURL else { throw Invalid.file }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let attrs = try url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
        let limit = max(96, min(30 * 1024 * 1024, maxBytes))
        guard attrs.isRegularFile == true, let bytes = attrs.fileSize, (96...limit).contains(bytes) else {
            throw Invalid.file
        }
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        guard let data = try file.read(upToCount: limit + 1), data.count <= limit else { throw Invalid.file }
        return data
    }
}

struct WheelCrop: Equatable, Sendable {
    private let id = UUID()
    var fit = WheelFit()
    var count = 5
    static func scan(_ data: Data) throws -> (WheelImage, WheelCrop, SpokeShape?, Bool) {
        let photo = try WheelImage(data: data)
        let (fit, count, strength) = photo.best(photo.locate())
        var crop = WheelCrop()
        crop.fit = fit
        crop.count = count
        let shape = try? photo.profile(fit, count: count)
        return (photo, crop, shape, strength < 0.24 || fit.ratio < 0.62 || abs(fit.hubX) > 0.15)
    }
}

extension WheelImage {
    private func normalCenter() -> (Double, Double) {
        // Normals from several concentric arcs vote together even when rubber
        // is brighter than the lip. Outliers disperse across the voting grid.
        let stridePx = max(1, min(width, height) / 360)
        let step = max(2, min(width, height) / 140)
        let w = width / step + 1
        let h = height / step + 1
        let minRad = max(2, min(w, h) / 9)
        let maxRad = min(w, h) / 2
        var votes = [Double](repeating: 0, count: w * h)
        for y in stride(from: stridePx, to: height - stridePx, by: stridePx) {
            if Task.isCancelled { return (0.5, 0.5) }
            for x in stride(from: stridePx, to: width - stridePx, by: stridePx) {
                let c = y * width + x
                let t = width * stridePx
                let l = stridePx
                func s(_ i: Int) -> Double { Double(luminance[c + i]) }
                let u = s(l - t) - s(-l + t)
                let v = s(l + t) - s(-l - t)
                let dx = u + v + 2 * (s(l) - s(-l))
                let dy = v - u + 2 * (s(t) - s(-t))
                let mag = (dx * dx + dy * dy).squareRoot()
                if mag < 46 { continue }
                let a = dx / mag
                let b = dy / mag
                let weight = min(1.0, mag / 180)
                let px = Double(x) / Double(step)
                let py = Double(y) / Double(step)
                for k in stride(from: minRad, through: maxRad, by: 2) {
                    let vx = a * Double(k)
                    let vy = b * Double(k)
                    let x1 = Int(px + vx + 0.5)
                    let y1 = Int(py + vy + 0.5)
                    let x2 = Int(px - vx + 0.5)
                    let y2 = Int(py - vy + 0.5)
                    if x1 >= 0 && x1 < w && y1 >= 0 && y1 < h { votes[y1 * w + x1] += weight }
                    if x2 >= 0 && x2 < w && y2 >= 0 && y2 < h { votes[y2 * w + x2] += weight }
                }
            }
        }
        var high = 0.0
        var px = w / 2
        var py = h / 2
        for y in minRad..<(h - minRad) {
            for x in minRad..<(w - minRad) {
                let c = y * w + x
                let value =
                    votes[c] * 4 + 2 * (votes[c - 1] + votes[c + 1] + votes[c - w] + votes[c + w]) + votes[c - w - 1]
                    + votes[c - w + 1] + votes[c + w - 1] + votes[c + w + 1]
                if value > high {
                    high = value
                    px = x
                    py = y
                }
            }
        }
        return (Double(px * step) / Double(width), Double(py * step) / Double(height))
    }
}
extension WheelImage {
    private func roundSeed() -> (WheelFit, Double) {
        let (x, y) = normalCenter()
        let unit = min(Double(width), Double(height))
        let shiftX = unit / Double(width)
        let shiftY = unit / Double(height)
        func score(_ f: WheelFit, _ n: Int, _ delta: Double) -> Double {
            var sum = 0.0
            let d = max(1.3 / (unit * f.radius), delta)
            for i in 0..<n {
                let t = Double(i) * Double.pi * 2 / Double(n)
                let l = ray(f, at: t, scale: 1 - d)
                let r = ray(f, at: t, scale: 1 + d)
                let m = ray(f, at: t, scale: 1)
                let e = max(abs(m - l), abs(r - m), abs(l - r))
                sum += min(1.0, e / (26 + 0.18 * min(m, l, r)))
            }
            return sum / Double(n)
        }
        var best = WheelFit(x: x, y: y)
        var high = -1.0
        for ri in 60...217 {
            let radius = Double(ri) * 0.002
            let f = WheelFit(x: x, y: y, radius: radius)
            // The outside of a light tyre may have stronger contrast than
            // the metal. Its silhouette is a single edge. A rolled rim has
            // a second concentric edge a few percent inside the outer one.
            var inner = f
            inner.radius *= 0.961
            let q = score(f, 84, 0.015) + radius * 0.26 + 0.105 * score(inner, 60, 0.014)
            if q > high {
                best = f
                high = q
            }
        }
        for inc in [0.018, 0.011, 0.008, 0.005, 0.003, 0.002, 0.001] {
            let d = inc * 0.6 + 0.005
            high = score(best, 144, d)
            for axis in 0..<7 {
                let start = best
                for dir in [-1.0, 1.0] {
                    var f = start
                    let step = dir * inc
                    switch axis {
                    case 0: f.x += step * shiftX
                    case 1: f.y += step * shiftY
                    case 2: f.radius += step
                    case 3: f.ratio += step * 2.7
                    case 4: f.tilt += step * 8
                    case 5:
                        f.radius += step
                        f.ratio *= start.radius / f.radius
                    default:
                        f.ratio += step
                        f.tilt -= step * 4
                    }
                    guard (0.12...0.47).contains(f.radius), (0.87...1.09).contains(f.ratio), abs(f.tilt) < 0.54 else {
                        continue
                    }
                    let value = score(f, 144, d)
                    if value > high {
                        best = f
                        high = value
                    }
                }
            }
        }
        return (best, score(best, 288, 0.0075))
    }
}
private struct StraightEdges {
    var confirmed: Bool { score >= 0.295 && strength >= 0.43 && support >= 0.68 }
    var fit = WheelFit()
    var start = 0.0, end = 0.0, phase = 0.0, score = 0.0, strength = 0.0, support = 0.0
}
extension WheelImage {
    /// Measure both walls in *linear* radius units. An angular width would
    /// turn a straight sided spoke into a wedge. Absolute gradients survive
    /// contrast reversal where the bright rotor meets a dark opening.
    private func straight(_ start: WheelFit, count: Int, tuneHub: Bool = false) -> StraightEdges {
        guard (3...12).contains(count), start.ratio >= 0.80 else { return StraightEdges() }
        let step = Double.pi * 2 / Double(count)
        let cols = max(48, 432 / count)
        let rows = 13
        let n = cols * count
        let angles = (0..<n).map { Double($0) * 2 * Double.pi / Double(n) }
        let scales = (0..<rows).map { 0.34 + 0.46 * Double($0) / Double(rows - 1) }
        var candidates = [(Double, Double, [Int])]()
        for a in 0..<8 {
            let w0 = 0.038 + Double(a) * 0.014
            for b in 0..<10 {
                let w1 = 0.053 + Double(b) * 0.015
                guard w1 < min(w0 * 2.35, w0 + 0.095), w1 >= w0 * 0.8, w0 < 0.34 * sin(step * 0.418) else { continue }
                let index = scales.map { r in
                    Int((asin((w0 + (w1 - w0) * (r - 0.34) / 0.46) / r) * Double(cols) / step).rounded())
                }
                candidates.append((w0, w1, index))
            }
        }
        var best = StraightEdges()
        func evaluate(_ f: WheelFit) {
            var peaks = [Double](repeating: 0, count: rows * cols * 3)
            var sector = [Double](repeating: 0, count: cols)
            var back = 0.0
            for (j, r) in scales.enumerated() {
                let rays = angles.map { ray(f, at: $0, scale: r) }
                for i in 0..<cols {
                    var value = 0.0
                    for k in 0..<count {
                        let p = k * cols + i
                        let l = rays[(p + n - 2) % n]
                        let m = rays[p]
                        let right = rays[(p + 2) % n]
                        let g = max(abs(right - l), abs(l - m), abs(m - right))
                        value += min(1, g / (50 + min(l, m, right) * 0.38))
                    }
                    sector[i] = value / Double(count)
                    back += sector[i]
                }
                for i in 0..<cols {
                    let s = sector[i] * 0.55 + (sector[(i + 1) % cols] + sector[(i + cols - 1) % cols]) * 0.225
                    let p = j * cols * 3 + i
                    peaks[p] = s
                    peaks[p + cols] = s
                    peaks[p + cols * 2] = s
                }
            }
            back /= Double(cols * rows)
            for (w0, w1, offsets) in candidates {
                for center in 0..<cols {
                    var sum = 0.0
                    var votes = 0.0
                    for j in 0..<rows {
                        let p = j * cols * 3 + cols + center
                        let d = offsets[j]
                        let a = peaks[p - d]
                        let b = peaks[p + d]
                        sum += 0.35 * (a + b) + 0.3 * min(a, b)
                        if min(a, b) > back + 0.05 { votes += 1 }
                    }
                    let v = sum / Double(rows)
                    let support = votes / Double(rows)
                    let quality = v - back + 0.048 * support
                    if quality > best.score {
                        best = StraightEdges(
                            fit: f, start: w0, end: w1, phase: Double(center) / Double(cols), score: quality,
                            strength: v, support: support)
                    }
                }
            }
        }
        evaluate(start)
        guard tuneHub else { return best }
        for u in [-0.08, -0.04, 0.0, 0.04, 0.08] {
            if Task.isCancelled { return StraightEdges() }
            for v in [-0.08, -0.04, 0.0, 0.04, 0.08, 0.12] {
                if u == start.hubX && v == start.hubY { continue }
                var fit = start
                fit.hubX = u
                fit.hubY = v
                evaluate(fit)
            }
        }
        let found = best.fit
        for u in [-0.018, 0.0, 0.018] {
            for v in [-0.018, 0.0, 0.018] {
                if u == 0 && v == 0 { continue }
                var fit = found
                fit.hubX += u
                fit.hubY += v
                evaluate(fit)
            }
        }
        return best
    }
}

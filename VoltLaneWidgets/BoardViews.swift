import SwiftUI
import WidgetKit
import ImageIO

extension LaneBoard {
    var tint: Color {
        guard accent.count == 6, let raw = UInt32(accent, radix: 16) else { return .mint }
        return Color(red: Double(raw >> 16) / 255, green: Double((raw >> 8) & 255) / 255,
                     blue: Double(raw & 255) / 255)
    }
    var locale: Locale { Locale(identifier: language) }
    func label(_ word: String) -> String {
        if let file = Bundle.main.url(forResource: language, withExtension: "lproj"), let source = Bundle(url: file) {
            return source.localizedString(forKey: word, value: word, table: "Widget")
        }
        return Bundle.main.localizedString(forKey: word, value: word, table: "Widget")
    }
    func decimal(_ value: Double?) -> String {
        guard let value else { return "–" }
        return value.formatted(.number.locale(locale).precision(.fractionLength(0...1)))
    }
    var level: String { battery?.level.map { "\($0)%" } ?? "–" }
    var rangeText: String { battery?.range.map { "\($0) km" } ?? "– km" }
    var cabin: String { air?.inside.map { decimal($0) + "°" } ?? "–" }
    var airLabel: String {
        if air?.running != true { return label("Klima") }
        switch air?.mode {
        case "dog": return label("Hundemodus")
        case "camp": return label("Camping")
        case "on": return label("Klima halten")
        default: return label("Klima")
        }
    }
    func flagText(_ value: Bool?) -> String {
        guard let value else { return "–" }
        return label(value ? "An" : "Aus")
    }
    func clock(_ date: Date?) -> String {
        guard let date else { return "–" }
        return date.formatted(.dateTime.locale(locale).hour().minute())
    }
    var mark: String {
        switch focus {
        case .energy: return "bolt.fill"
        case .climate: return "fan.fill"
        case .safety: return "shield.lefthalf.filled"
        case .overview: return "car.side.fill"
        }
    }
    var primary: String {
        switch focus {
        case .energy: return label("Laden")
        case .climate: return airLabel
        case .safety: return label("Wächter")
        case .overview: return "VoltLane"
        }
    }
    var readout: String {
        switch focus {
        case .energy: return level
        case .climate: return cabin
        case .safety: return flagText(sentry?.armed)
        case .overview: return level
        }
    }
    var power: String { battery?.kilowatts.map { decimal($0) + " kW" } ?? "– kW" }
    var target: String { air?.target.map { decimal($0) + "°" } ?? "–" }
}

struct LaneEmblem: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        for polygon in [[[0.0,0.12],[0.27,0.12],[0.54,0.71],[0.43,0.96]],
                        [[0.50,0.94],[0.87,0.06],[1.0,0.06],[0.65,0.94]]] {
            for (i,pair) in polygon.enumerated() {
                let v = CGPoint(x:rect.width * pair[0], y:rect.height * pair[1])
                if i == 0 { p.move(to:v) } else { p.addLine(to:v) }
            }
            p.closeSubpath()
        }
        return p
    }
}

struct PanelGlow: View {
    let board: LaneBoard
    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(red:0.087,green:0.114,blue:0.144), Color(red:0.027,green:0.040,blue:0.060)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            RadialGradient(colors: [board.tint.opacity(0.25), .clear], center: UnitPoint(x:0.79,y:0.31),
                           startRadius: 2, endRadius: 158)
        }
    }
}

private struct CarSilhouette: View {
    let portrait: Data?
    private var image: UIImage? {
        guard let portrait, DashboardStore.validPortrait(portrait) else { return nil }
        return UIImage(data: portrait, scale: 2)
    }
    var body: some View {
        Group {
            if let image {
                Image(uiImage: image).resizable().scaledToFit()
                    .mask(LinearGradient(stops: [.init(color:.white,location:0.77),.init(color:.clear,location:1)],
                                         startPoint:.top,endPoint:.bottom))
            } else { LaneEmblem().fill(.white.opacity(0.18)).scaledToFit().padding(10) }
        }.accessibilityHidden(true)
    }
}

struct LaneProgress: View {
    let board: LaneBoard
    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width
            let progress = CGFloat(board.battery?.level ?? 0) / 100
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.16))
                Capsule().fill(LinearGradient(colors: [board.tint.opacity(0.55),board.tint], startPoint: .leading, endPoint: .trailing))
                    .frame(width:max(0,min(width,width * progress))).widgetAccentable()
                if let limit = board.battery?.limit {
                    Capsule().fill(.white.opacity(0.93)).frame(width: 2)
                        .offset(x: min(max(0, width - 2), max(0, width * CGFloat(limit) / 100)))
                }
            }
        }.frame(height: 5).accessibilityHidden(true)
    }
}

struct BoardStamp: View {
    let board: LaneBoard
    let stale: Bool
    var compact = false
    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: stale ? "clock.badge.exclamationmark" : "clock")
            if !compact && stale { Text(board.label("Letzter Stand")) }
            Text(board.sample ? board.label("Beispiel") : board.clock(board.dates.min()))
        }.font(.system(size: 11, weight: .medium, design:.rounded)).monospacedDigit()
            .foregroundStyle(stale ? Color.orange : .white.opacity(0.73))
            .lineLimit(1).minimumScaleFactor(0.78)
    }
}

struct BoardWidgetView: View {
    let board: LaneBoard
    let family: WidgetFamily
    let stale: Bool
    var portrait: Data? = nil
    private var large: Bool { family == .systemLarge || family == .systemExtraLarge }
    var body: some View {
        Group {
            switch family {
            case .accessoryInline: inline
            case .accessoryRectangular: rectangle
            case .accessoryCircular: ring
            default:
                if board.hasValues { home }
                else { empty }
            }
        }.environment(\.locale, board.locale).privacySensitive()
    }
    private var inline: some View {
        Label(board.hasValues ? board.level + " · " + board.clock(board.battery?.date) : "VoltLane",
              systemImage: stale ? "clock" : board.mark)
    }
    private var ring: some View {
        Gauge(value: Double(board.battery?.level ?? 0), in: 0...100) {
            Image(systemName: stale ? "clock" : board.mark)
        } currentValueLabel: {
            Text(board.level).minimumScaleFactor(0.65)
        }.gaugeStyle(.accessoryCircular)
    }
    private var rectangle: some View {
        VStack(alignment:.leading,spacing:2) {
            Label(board.hasValues ? board.level + "  " + board.rangeText : "VoltLane",
                  systemImage: board.mark).font(.headline)
            if board.hasValues {
                HStack(spacing:7) {
                    if board.air != nil { Label(board.cabin, systemImage:"thermometer.medium") }
                    if board.sentry?.armed == true { Image(systemName:"shield.lefthalf.filled") }
                    Label(board.clock(board.dates.min()), systemImage:stale ? "clock.badge.exclamationmark" : "clock")
                }.font(.caption)
            } else { Text(board.label("App öffnen")).font(.caption) }
        }.lineLimit(1).minimumScaleFactor(0.72).frame(maxWidth:.infinity,alignment:.leading)
    }
    private var empty: some View {
        VStack(alignment:.leading,spacing:10) {
            LaneEmblem().fill(board.tint).frame(width:28,height:26)
            Text("VoltLane").font(.headline)
            Text(board.label("App öffnen")).font(.caption).foregroundStyle(.secondary)
        }.frame(maxWidth:.infinity,alignment:.leading)
    }
    private var home: some View {
        let small = family == .systemSmall
        return VStack(alignment:.leading,spacing:small ? 5 : 10) {
            HStack(spacing:5) {
                LaneEmblem().fill(board.tint).frame(width:19,height:17).widgetAccentable()
                if !small { Text("VoltLane").font(.system(size:14,weight:.semibold)).tracking(-0.2) }
                Spacer(minLength:3)
                BoardStamp(board:board,stale:stale,compact:small)
            }
            ZStack(alignment:.leading) {
                GeometryReader { frame in
                    let size = frame.size
                    CarSilhouette(portrait: portrait)
                        .frame(width: size.width * (small ? 0.79 : 0.70),height:size.height * (small ? 0.84 : 1.55))
                        .offset(x:size.width * (small ? 0.27 : 0.36), y:size.height * (small ? 0.18 : -0.29))
                }
                VStack(alignment:.leading,spacing:small ? 2 : 5) {
                    HStack(alignment:.firstTextBaseline,spacing:3) {
                        Text(board.level).font(.system(size:small ? 33 : large ? 48 : 42,weight:.medium,design:.rounded))
                            .tracking(-1.75).monospacedDigit()
                        if board.battery?.charging == true {
                            Image(systemName:"bolt.fill").foregroundStyle(board.tint).font(.system(size:small ? 12 : 16))
                        }
                    }
                    Text(board.rangeText).font(.system(size:small ? 12 : 15,weight:.medium,design:.rounded))
                        .foregroundStyle(.white.opacity(0.82))
                }.lineLimit(1).minimumScaleFactor(0.70).frame(maxWidth:.infinity,maxHeight:.infinity,alignment:small ? .topLeading : .leading)
            }
            LaneProgress(board:board)
            if large {
                VStack(spacing:0) {
                    detail(.energy,"bolt.fill",board.label("Laden"),board.battery?.charging == true ? board.power : board.flagText(board.battery?.charging),board.battery?.date)
                    if board.air != nil {
                        Divider().overlay(.white.opacity(0.12))
                        detail(.climate,"fan.fill",board.airLabel,board.cabin + (board.air?.running == true ? " → " + board.target : ""),board.air?.date)
                    }
                    if board.sentry != nil {
                        Divider().overlay(.white.opacity(0.12))
                        detail(.safety,"shield.lefthalf.filled",board.label("Wächter"),board.flagText(board.sentry?.armed),board.sentry?.date)
                    }
                }
            } else {
                HStack(spacing:7) {
                    if board.battery?.charging == true {
                        Label(board.power,systemImage:"bolt.fill")
                    } else if let limit = board.battery?.limit {
                        Label("\(limit)%",systemImage:"scope")
                    }
                    Spacer(minLength:2)
                    if let air = board.air {
                        Label(board.cabin,systemImage:air.running == true ? "fan.fill" : "thermometer.medium")
                    }
                    if board.sentry?.armed == true { Image(systemName:"shield.lefthalf.filled").foregroundStyle(board.tint) }
                }.lineLimit(1).minimumScaleFactor(0.7)
                    .font(.system(size:small ? 11 : 13,weight:.medium,design:.rounded))
            }
        }.foregroundStyle(.white).environment(\.colorScheme,.dark)
    }
    private func detail(_ page: LaneBoard.Focus, _ icon: String,_ title:String,_ value:String,_ date:Date?) -> some View {
        Link(destination:LaneBoard.route(page)) {
            HStack(spacing:10) {
                Image(systemName:icon).frame(width:19).foregroundStyle(board.tint)
                Text(title).font(.system(size:14,weight:.medium))
                Spacer(minLength:4)
                Text(value).font(.system(size:15,weight:.semibold,design:.rounded))
                Text(board.clock(date)).font(.caption2).foregroundStyle(.white.opacity(0.6))
            }.lineLimit(1).minimumScaleFactor(0.72).frame(height:39).contentShape(Rectangle())
        }
    }
}

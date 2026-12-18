import ActivityKit
import SwiftUI
import WidgetKit

struct BoardEntry: TimelineEntry {
    let date: Date
    let board: LaneBoard
    var portrait: Data? = nil
    var stale: Bool { board.hasValues && board.isStale(at: date) }
}

struct StatusProvider: TimelineProvider {
    private var code: String {
        let c = Locale.preferredLanguages.first?.prefix(2).lowercased() ?? "en"
        return ["de","en","fr","es","it","nl","pt"].contains(c) ? c : "en"
    }
    private var empty: LaneBoard { LaneBoard(language: code, accent: "78E7CD") }
    func placeholder(in context: Context) -> BoardEntry {
        let now = Date()
        return BoardEntry(date:now,board:.example(now,language:code))
    }
    func getSnapshot(in context: Context, completion: @escaping (BoardEntry) -> Void) {
        if context.isPreview { completion(placeholder(in:context)) }
        else { completion(BoardEntry(date:Date(), board: DashboardStore.load()?.bulletin(at:Date()) ?? empty, portrait:DashboardStore.portrait())) }
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<BoardEntry>) -> Void) {
        let now = Date()
        let board = DashboardStore.load() ?? empty
        // Explicit future entries mark stale readings and remove expired
        // sections even if iOS never grants another app background refresh.
        let art = board.hasValues ? DashboardStore.portrait() : nil
        var entries = [BoardEntry(date: now, board: board.bulletin(at:now), portrait:art)]
        var time = now
        while let due = board.nextExpiry(at: time), entries.count <= 12 {
            time = due
            entries.append(BoardEntry(date:due, board:board.bulletin(at:due), portrait:art))
        }
        completion(Timeline(entries:entries,policy:.never))
    }
}

struct DashboardView: View {
    @Environment(\.widgetFamily) private var family
    let entry: BoardEntry
    var body: some View {
        let board = entry.board
        BoardWidgetView(board: board, family:family, stale:entry.stale, portrait:entry.portrait)
            .containerBackground(for:.widget) { PanelGlow(board:board) }
            .widgetURL(LaneBoard.route(board.focus))
    }
}

struct Dashboard: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: LaneBoard.kind, provider: StatusProvider()) { entry in
            DashboardView(entry: entry)
        }
        .configurationDisplayName("VoltLane")
        .description(Text("Akku, Klima und Wächter mit Messzeit.", tableName:"Widget"))
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .systemExtraLarge,
                            .accessoryInline, .accessoryCircular, .accessoryRectangular])
    }
}

struct VehicleActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: LaneActivity.self) { context in
            LiveCardView(board: context.state, stale: context.isStale || context.state.outdated(at: Date()))
                .activityBackgroundTint(Color(red:0.048, green:0.073, blue:0.094))
                .activitySystemActionForegroundColor(context.state.tint)
                .widgetURL(LaneBoard.route(context.state.focus))
        } dynamicIsland: { context in
            let board = context.state
            let stale = context.isStale || board.outdated(at: Date())
            let title = stale ? board.label("Keine aktuellen Daten") : board.primary
            let icon = stale ? "pause.circle" : board.mark
            let tint = stale ? Color.white.opacity(0.75) : board.tint
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Label(title, systemImage:icon)
                        .font(.subheadline.weight(.semibold)).foregroundStyle(tint)
                        .lineLimit(1).minimumScaleFactor(0.68).padding(.leading,5)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Text(stale ? "VoltLane" : board.readout).font(.subheadline.weight(.semibold)).monospacedDigit().padding(.trailing,5).privacySensitive()
                }
                DynamicIslandExpandedRegion(.bottom) {
                    IslandDetails(board:board,stale:stale)
                }
            } compactLeading: {
                Image(systemName:icon).foregroundStyle(tint).accessibilityLabel(Text(title))
            } compactTrailing: {
                Text(stale ? board.label("Daten alt") : board.readout)
                    .font(.caption2.weight(.semibold)).monospacedDigit().lineLimit(1)
                    .minimumScaleFactor(0.7).foregroundStyle(tint).privacySensitive()
            } minimal: {
                Image(systemName:icon).foregroundStyle(tint).accessibilityLabel(Text(title))
            }.widgetURL(LaneBoard.route(board.focus)).keylineTint(tint)
        }
    }
}

@main
struct VoltLaneWidgets: WidgetBundle {
    var body: some Widget {
        Dashboard()
        VehicleActivity()
    }
}

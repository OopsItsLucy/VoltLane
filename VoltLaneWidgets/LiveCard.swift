import SwiftUI
import WidgetKit

/// Kept separate from ActivityConfiguration so the exact Lock Screen view can
/// be exercised in the app's local simulator-only presentation tests.
struct LiveCardView: View {
    let board: LaneBoard
    let stale: Bool
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 7) {
                LaneEmblem().fill(board.tint).frame(width: 19, height: 17)
                Text("VoltLane").font(.system(size: 14, weight: .semibold)).tracking(-0.2)
                Spacer(minLength: 5)
                if stale {
                    Label(board.label("Keine aktuellen Daten"), systemImage:"pause.circle")
                        .font(.caption.weight(.medium)).foregroundStyle(.secondary)
                        .lineLimit(1).minimumScaleFactor(0.7)
                } else {
                    BoardStamp(board: board, stale: false)
                }
            }
            if stale {
                MeasurementTimes(board:board)
            } else {
                HStack(spacing: 10) {
                if let pack = board.battery {
                    value(board.label("Laden"), "bolt.fill", board.level,
                          pack.kilowatts == nil ? (pack.limit.map { board.label("Ziel") + " \($0)%" } ?? board.rangeText) : board.power)
                }
                if let cabin = board.air {
                    value(board.airLabel, cabin.mode == "dog" ? "pawprint.fill" : "fan.fill",
                          board.cabin, cabin.target != nil ? board.label("Ziel") + " " + board.target : board.clock(cabin.date))
                }
                if let sentry = board.sentry {
                    value(board.label("Wächter"), "shield.lefthalf.filled", board.flagText(sentry.armed), board.clock(sentry.date))
                }
                if board.activeTimes.count == 1 {
                    Image(systemName: board.mark).font(.system(size: 34, weight: .medium))
                        .foregroundStyle(board.tint)
                        .padding(.trailing, 15).accessibilityHidden(true)
                }
            }
                if board.battery?.level != nil { LaneProgress(board:board) }
            }
        }.padding(.horizontal,18).padding(.vertical,13).foregroundStyle(.white)
            .environment(\.locale, board.locale).privacySensitive()
    }
    private func value(_ title:String, _ symbol:String, _ value:String, _ annotation:String) -> some View {
        VStack(alignment:.leading,spacing:3) {
            HStack(spacing:4) {
                Image(systemName:symbol).foregroundStyle(board.tint)
                Text(title)
            }.font(.system(size:12, weight:.medium))
            Text(value).font(.system(size:25, weight:.medium, design:.rounded)).tracking(-0.6)
            Text(annotation).font(.system(size:12, weight:.medium, design:.rounded)).foregroundStyle(.white.opacity(0.7))
        }.monospacedDigit().lineLimit(1).minimumScaleFactor(0.67)
            .frame(maxWidth:.infinity,alignment:.leading).accessibilityElement(children:.combine)
    }
}

/// A stopped feed says nothing about whether the car is still charging or
/// conditioning. Show the last observation for each opted-in channel only.
struct MeasurementTimes: View {
    let board: LaneBoard
    var body: some View {
        VStack(alignment:.leading, spacing:5) {
            HStack(spacing:8) {
                if let b = board.battery, b.charging == true { stamp("Laden", "bolt.fill", b.date) }
                if let a = board.air, a.running == true { stamp("Klima", "fan.fill", a.date) }
                if let s = board.sentry, s.armed { stamp("Wächter", "shield.lefthalf.filled", s.date) }
            }
            Text(board.label("Letzte Messung · Für neue Daten öffnen"))
                .font(.caption).foregroundStyle(.secondary).lineLimit(2).minimumScaleFactor(0.78)
        }.privacySensitive().frame(maxWidth:.infinity,alignment:.leading)
    }
    private func stamp(_ title:String, _ symbol:String, _ date:Date) -> some View {
        VStack(alignment:.leading,spacing:3) {
            Label(board.label(title),systemImage:symbol).font(.caption.weight(.medium))
            Text(board.clock(date)).font(.headline.monospacedDigit())
        }.lineLimit(1).minimumScaleFactor(0.65)
            .frame(maxWidth:.infinity, alignment:.leading).accessibilityElement(children:.combine)
    }
}

struct IslandDetails: View {
    let board: LaneBoard
    let stale: Bool
    var body: some View {
        VStack(spacing:7) {
            if stale {
                MeasurementTimes(board:board)
            } else {
            if board.battery != nil { LaneProgress(board:board) }
            HStack(spacing:10) {
                if board.battery?.kilowatts != nil { Label(board.power,systemImage:"bolt.fill") }
                if board.air != nil { Label(board.cabin + (board.air?.target == nil ? "" : " → " + board.target),systemImage:"fan.fill") }
                if board.sentry?.armed == true { Label(board.label("Wächter"),systemImage:"shield.lefthalf.filled") }
                Spacer(minLength:2)
                BoardStamp(board:board,stale:stale,compact:true)
            }.lineLimit(1).font(.caption).minimumScaleFactor(0.67)
            }
        }.padding(.horizontal,6).padding(.bottom,5).privacySensitive()
    }
}

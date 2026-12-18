#if VOLTLANE_UI_TEST && targetEnvironment(simulator)
import SwiftUI
import WidgetKit

struct PanelGallery: View {
    @EnvironmentObject private var g: Garage
    @State private var reading = Date()
    var body: some View {
        let board = LaneBoard.example(reading, language:g.language.language.rawValue)
        return VStack(spacing: 12) {
            HStack(spacing:8) {
                BoardWidgetView(board:board,family:.systemSmall,stale:false)
                    .padding(14).frame(width:158,height:158)
                    .background(PanelGlow(board:board)).clipShape(RoundedRectangle(cornerRadius:24))
                var parked: LaneBoard { var b=board; b.battery?.charging=false; b.air?.running=false; b.sentry=nil; return b }
                BoardWidgetView(board:parked,family:.systemSmall,stale:true)
                    .padding(14).frame(width:158,height:158)
                    .background(PanelGlow(board:board)).clipShape(RoundedRectangle(cornerRadius:24))
            }
            BoardWidgetView(board:board,family:.systemMedium,stale:false).padding(14)
                .frame(width:332,height:158)
                .background(PanelGlow(board:board)).clipShape(RoundedRectangle(cornerRadius:24))
            LiveCardView(board:board,stale:false).frame(width:332).background(PanelGlow(board:board)).clipShape(RoundedRectangle(cornerRadius:24))
            HStack(spacing: 9) {
                BoardWidgetView(board:board,family:.accessoryRectangular,stale:false)
                    .frame(width:155,height:60)
                BoardWidgetView(board:board,family:.accessoryCircular,stale:false)
                    .frame(width:57,height:57)
            }
            IslandDetails(board:board,stale:false).frame(width:304).padding().background(.black, in:Capsule())
            Text("Gallery").font(.caption).accessibilityIdentifier("demo.gallery")
        }.frame(maxWidth:.infinity,maxHeight:.infinity).background(Color.ink)
    }
}
#endif

#if VOLTLANE_UI_TEST && targetEnvironment(simulator)
import ActivityKit
struct ActivityCheckView: View {
    @EnvironmentObject private var g: Garage
    @Environment(\.scenePhase) private var scene

    private func cabin(_ inside: Double, mode: String = "off", enabled: Bool = true, age: Double = 0) {
        let info: Fields = ["is_climate_on":enabled, "inside_temp":inside, "driver_temp_setting":20.0, "climate_keeper_mode":mode]
        if age == 0 { g.syntheticGroup(.climate,info); return }
        var values = info
        values["timestamp"] = Date().addingTimeInterval(-age).timeIntervalSince1970 * 1000
        let token = g.fleetToken!
        let incoming: Fields = ["vin":token.vin, "state":"online", "climate_state":values]
        var car = try! Fleet.decode(incoming,expected:token.vin,cached:true,location:false)
        car.owner = token.identity!
        g.shareDisplay(car,for:token)
    }
    var body: some View {
        VStack(spacing:12) {
            TimelineView(.periodic(from: .now, by: 0.3)) { context in
                let current = Activity<LaneActivity>.activities.first {
                    $0.attributes.session == g.statusOptions.session && ($0.activityState == .active || $0.activityState == .stale)
                }
                if let current {
                    let state = current.content.state
                    let expiry = current.content.staleDate?.timeIntervalSince(state.air?.date ?? .distantPast) ?? -1
                    Text("open " + (state.air?.mode ?? "none") + " " + (state.sentry?.armed == true ? "guard" : "none")
                         + (abs(expiry-75)<0.001 ? " 75" : "")).accessibilityIdentifier("proof.state")
                    LiveCardView(board:state,stale:state.outdated(at:context.date))
                        .background(PanelGlow(board:state)).clipShape(RoundedRectangle(cornerRadius:23))
                } else {
                    Text("ended").accessibilityIdentifier("proof.state")
                }
            }
            Button("Preheat") { cabin(8) }
            Button("Target") { cabin(19.5) }
            Button("Drift") { cabin(16) }
            Button("Drive") { g.syntheticGroup(.drive,["shift_state":"D","speed":0]) }
            Button("Park") { g.syntheticGroup(.drive,["shift_state":"P","speed":0]) }
            Button("Off") { cabin(14,enabled:false) }
            Button("Keep") { cabin(20,mode:"on") }
            Button("Dog") { cabin(20,mode:"dog") }
            Button("Camp") { cabin(20,mode:"camp") }
            Button("Guard") { g.syntheticGroup(.doors,["sentry_mode":true]) }
            Button("Cached") { cabin(8,age:12) }
            Button("Expiring") { cabin(8,age:68) }
        }
        .padding(12)
        .onChange(of:scene,initial:true) { _, phase in g.life(phase) }
    }
}
#endif

#if VOLTLANE_UI_TEST && targetEnvironment(simulator)
/// The real LiveCardView, side by side in time, for the offline user guide.
struct ActivitySamplesView: View {
    private let time = Date()
    private func example(age:Double, mode:String = "off") -> LaneBoard {
        var b = LaneBoard(language:"de",accent:"80E7C3")
        b.air = .init(date:time.addingTimeInterval(-age),running:true,inside:mode == "off" ? 13 : 20,target:20,mode:mode)
        return b
    }
    private func card(_ b: LaneBoard) -> some View {
        LiveCardView(board:b, stale:b.outdated(at:time))
            .background(PanelGlow(board:b)).clipShape(RoundedRectangle(cornerRadius:23))
    }
    var body: some View {
        VStack(alignment:.leading,spacing:18) {
            Text("VOLTLANE    /    BEISPIELE").font(.caption.bold()).tracking(1).foregroundStyle(Color(hex:"80E7C3"))
            Text("Live-Aktivitäten").font(.title.bold()).accessibilityIdentifier("proof.samples")
            Text("Vorwärmen").font(.headline)
            card(example(age:1))
            Text("Klima halten").font(.headline)
            card(example(age:1,mode:"on"))
            Text("Ohne neue Messung").font(.headline)
            card(example(age:121))
        }.padding(22).frame(maxWidth:.infinity,maxHeight:.infinity).background(Color.ink)
    }
}
#endif

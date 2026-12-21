#if os(iOS) && !LOCAL_VERIFICATION
import SwiftUI
import WebKit
import WidgetKit

/// Only a studio render may leave the main app. No screenshots, imported
/// photos, vehicle identifiers or live sensor data are shared here.
@MainActor final class StudioPortrait: ObservableObject {
    static let shared = StudioPortrait()
    @Published private(set) var image: Data?
    private var saved: Key?
    struct Key: Equatable {
        let session: UUID
        let paint, rims, seats, studio, calipers: String
        let fit: BodyFit
        let wheel: WheelDesign
        let satin, trim, tinted, spoiler: Bool

        @MainActor init?(_ g: Garage) {
            guard g.foreground, g.isFleet, g.statusOptions.widgets,
                  g.statusOptions.owner == g.cachePlan.binding, g.cachePlan.matches(g.fleetToken) else { return nil }
            let l = g.look
            session = g.statusOptions.session
            paint = "#" + l.paint
            rims = "#" + g.shownRimTint
            calipers = l.brakeFinish
            seats = "#" + l.seats
            studio = l.light.rawValue
            fit = g.shownBody
            wheel = g.shownWheels
            satin = l.satin
            trim = g.shownTrim
            tinted = l.tinted
            spoiler = g.shownLip
        }
        var style: Fields {
            ["series":fit.series.rawValue, "edition":fit.edition.rawValue, "paint": paint, "rims": rims, "calipers": calipers, "seats": seats, "studio": studio,
             "wheel": wheel.sceneValue, "satin": satin, "trim": trim, "tinted": tinted, "spoiler": spoiler]
        }
    }

    static func clear() {
        shared.saved = nil
        shared.image = nil
        DashboardStore.storePortrait(nil)
    }

    func capture(_ key: Key?, app: Garage, engine: StudioEngine) async {
        guard let key, saved != key else { return }
        for delay in [900, 1350, 2600, 4600] {
            do { try await Task.sleep(for: .milliseconds(delay)) } catch { return }
            guard !Task.isCancelled, key == Key(app), engine.phase == .live else { return }
            if app.studioWorkbench { continue }
            let result = try? await engine.ui.callAsyncJavaScript(
                "return window.studioPortrait?.(style) ?? null", arguments: ["style": key.style],
                in: nil, contentWorld: .page)
            guard !Task.isCancelled, key == Key(app), engine.phase == .live else { return }
            guard let text = result as? String, text.utf8.count <= 262144,
                  let data = Data(base64Encoded: text), DashboardStore.validPortrait(data) else { continue }
            if !DashboardStore.storePortrait(data) { return }
            image = data
            saved = key
            WidgetCenter.shared.reloadTimelines(ofKind: LaneBoard.kind)
            return
        }
    }
}
#endif

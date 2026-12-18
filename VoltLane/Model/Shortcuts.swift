import Foundation
import SwiftUI

#if !LOCAL_VERIFICATION
import AppIntents
#endif

/// Only an in-memory navigation request. No URL scheme, saved credentials,
/// scheduled tasks or vehicle-control entry points are exposed to Shortcuts.
enum ShortcutScreen: Equatable {
    case departure(Int?)
    case charging, climate, journeys
    static func minute(_ time: Date?, calendar: Calendar = .autoupdatingCurrent) -> Int? {
        guard let time else { return nil }
        return calendar.component(.hour, from: time) * 60 + calendar.component(.minute, from: time)
    }
    func departure(at now: Date, calendar: Calendar = .autoupdatingCurrent) -> Routine? {
        guard case .departure(let time) = self else { return nil }
        guard let time else { return .morning }
        var timing = Routine(kind: .departure, days: Routine.everyDay, first: time, last: nil, once: false)
        guard let due = timing.next(after: now, calendar: calendar),
            let tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)),
            calendar.isDate(now, inSameDayAs: due) || calendar.isDate(tomorrow, inSameDayAs: due)
        else { return nil }
        timing.once = true
        timing.days = Routine.dayBit(due, calendar: calendar)
        return timing
    }
}
@MainActor final class ShortcutInbox: ObservableObject {
    static let shared = ShortcutInbox()
    struct Open: Equatable {
        let id = UUID()
        let screen: ShortcutScreen
        let date = Date()
    }
    @Published var pending: Open?
    func request(_ screen: ShortcutScreen) { pending = Open(screen: screen) }
    func consume(in garage: Garage, now: Date = Date()) {
        guard let open = pending, garage.foreground else { return }
        pending = nil
        guard (-1..<60).contains(now.timeIntervalSince(open.date)) else { return }
        garage.visit(open.screen, now: now)
    }
}
@MainActor extension Garage {
    func visit(_ screen: ShortcutScreen, now: Date = Date()) {
        guard overlay == nil, !networkBusy, !planSaving, !readBusy, foreground else {
            announce("Beende zuerst den offenen Vorgang.")
            return
        }
        if welcome {
            announce("Wähle für den ersten Start ein Konto oder die Demo.")
            return
        }
        switch screen {
        case .departure(let minute):
            go(.planner)
            guard let timing = screen.departure(at: now) else {
                announce("Bitte die gewünschte Abfahrtszeit prüfen.")
                return
            }
            if minute == nil {
                editPlan(timing)
            } else {
                // A requested time is kept even when it conflicts with another plan.
                overlay = .plan(PlanSheetSpec(timing, source: vehicle.source))
            }
        case .charging:
            go(.planner)
            editPlan(.night)
        case .climate: go(.climate)
        case .journeys:
            if isDemo || vehicle.report != nil || nataEnabled { go(.journeys) } else { go(.connections) }
        }
    }
}

#if !LOCAL_VERIFICATION
struct PlanDepartureIntent: AppIntent {
    static var title: LocalizedStringResource = "Abfahrt planen"
    static var description = IntentDescription(
        "Öffnet einen Entwurf für die Vorklimatisierung. Mit einer Uhrzeit wird der nächste einzelne Termin vorgeschlagen. Bestätige den Plan in VoltLane."
    )
    static var openAppWhenRun: Bool { true }
    @available(iOS 26.0, macOS 26.0, *) static var supportedModes: IntentModes { .foreground(.immediate) }
    static var authenticationPolicy: IntentAuthenticationPolicy { .requiresLocalDeviceAuthentication }
    @Parameter(title: "Nächste Abfahrt", kind: .time) var time: Date?
    @MainActor func perform() async throws -> some IntentResult {
        ShortcutInbox.shared.request(.departure(ShortcutScreen.minute(time)))
        return .result()
    }
}

struct PlanChargingIntent: AppIntent {
    static var title: LocalizedStringResource = "Ladezeit planen"
    static var description = IntentDescription(
        "Öffnet einen Entwurf für ein Ladefenster. Bestätige den Plan in VoltLane.")
    static var openAppWhenRun: Bool { true }
    @available(iOS 26.0, macOS 26.0, *) static var supportedModes: IntentModes { .foreground(.immediate) }
    static var authenticationPolicy: IntentAuthenticationPolicy { .requiresLocalDeviceAuthentication }
    @MainActor func perform() async throws -> some IntentResult {
        ShortcutInbox.shared.request(.charging)
        return .result()
    }
}

struct ClimateScreenIntent: AppIntent {
    static var title: LocalizedStringResource = "Klima öffnen"
    static var description = IntentDescription("Öffnet die Klimaansicht. Die Heizung bleibt unverändert.")
    static var openAppWhenRun: Bool { true }
    @available(iOS 26.0, macOS 26.0, *) static var supportedModes: IntentModes { .foreground(.immediate) }
    static var authenticationPolicy: IntentAuthenticationPolicy { .requiresLocalDeviceAuthentication }
    @MainActor func perform() async throws -> some IntentResult {
        ShortcutInbox.shared.request(.climate)
        return .result()
    }
}

struct DriveReportScreenIntent: AppIntent {
    static var title: LocalizedStringResource = "Fahrbericht öffnen"
    static var description = IntentDescription("Öffnet deine Fahrten und deine Jahresprognose.")
    static var openAppWhenRun: Bool { true }
    @available(iOS 26.0, macOS 26.0, *) static var supportedModes: IntentModes { .foreground(.immediate) }
    static var authenticationPolicy: IntentAuthenticationPolicy { .requiresLocalDeviceAuthentication }
    @MainActor func perform() async throws -> some IntentResult {
        ShortcutInbox.shared.request(.journeys)
        return .result()
    }
}
struct GarageShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: PlanDepartureIntent(),
            phrases: ["Plane eine Abfahrt mit \(.applicationName)", "Abfahrt in \(.applicationName) planen"],
            shortTitle: "Abfahrt planen", systemImageName: "calendar.badge.clock")
        AppShortcut(
            intent: PlanChargingIntent(),
            phrases: ["Plane eine Ladezeit mit \(.applicationName)", "Ladezeit in \(.applicationName) planen"],
            shortTitle: "Ladezeit planen", systemImageName: "bolt.fill")
        AppShortcut(
            intent: ClimateScreenIntent(),
            phrases: ["Öffne Klima in \(.applicationName)", "Zeige mir das Klima in \(.applicationName)"],
            shortTitle: "Klima öffnen", systemImageName: "fan.fill")
        AppShortcut(
            intent: DriveReportScreenIntent(),
            phrases: [
                "Öffne meinen Fahrbericht in \(.applicationName)", "Zeige meine Fahrten in \(.applicationName)",
            ],
            shortTitle: "Fahrbericht öffnen", systemImageName: "chart.bar.xaxis")
    }
    static var shortcutTileColor: ShortcutTileColor { .teal }
}
#endif

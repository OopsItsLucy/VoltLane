import Foundation
import UserNotifications

struct PlanSheetSpec: Equatable, Identifiable {
    let id = UUID()
    var timing: Routine
    var local: LocalRoutine?
    var existing: VehicleRoutine?
    var source: Provider
    init(_ timing: Routine, source: Provider, local: LocalRoutine? = nil, existing: VehicleRoutine? = nil) {
        self.timing = timing
        self.source = source
        self.local = local
        self.existing = existing
    }
}

// One request per weekly day. These reminders do not contain a command,
// coordinates, account or VIN. They require a separate explicit opt-in.
struct ReminderMoment: Equatable {
    let components: DateComponents
    let repeats: Bool
    var offset: Int { components.weekday ?? 0 }
    static let leads = [0, 15, 30, 45]
    static func make(_ local: LocalRoutine, now: Date, calendar: Calendar = .autoupdatingCurrent) throws
        -> [ReminderMoment]
    {
        let t = local.timing
        guard t.validation == nil, leads.contains(local.lead) else { throw SnowError(L("Uhrzeit und Tage prüfen.")) }
        guard local.remind, t.enabled else { return [] }
        if t.once {
            guard let due = t.next(after: now, calendar: calendar),
                let when = calendar.date(byAdding: .minute, value: -local.lead, to: due),
                when > now.addingTimeInterval(15)
            else {
                throw SnowError(L("Diese Erinnerung liegt zu früh. Wähle eine spätere Uhrzeit oder weniger Vorlauf."))
            }
            let c = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: when)
            return [ReminderMoment(components: c, repeats: false)]
        }
        let minute = (t.clock - local.lead + 1440) % 1440
        return (0...6).compactMap { i in
            guard t.days & (1 << i) != 0 else { return nil }
            let day = (i + (t.clock < local.lead ? 6 : 0)) % 7
            var c = DateComponents()
            c.hour = minute / 60
            c.minute = minute % 60
            c.weekday = day + 1
            return ReminderMoment(components: c, repeats: true)
        }
    }
}

@MainActor
enum PlanReminders {
    static func prefix(_ local: LocalRoutine) -> String { "snowflake.plan." + local.id.uuidString + "." }
    static func clear(_ local: LocalRoutine) async {
        guard local.remind else { return }
        #if !LOCAL_VERIFICATION
        let center = UNUserNotificationCenter.current()
        let ids = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix(prefix(local)) }
        center.removePendingNotificationRequests(withIdentifiers: ids)
        #endif
    }
    static func save(_ local: LocalRoutine, previous: LocalRoutine?, now: Date) async throws {
        let slots = try ReminderMoment.make(local, now: now)
        #if !LOCAL_VERIFICATION
        if slots.isEmpty {
            if let previous { await clear(previous) }
            return
        }
        let center = UNUserNotificationCenter.current()
        guard try await center.requestAuthorization(options: [.alert, .sound]) else {
            throw SnowError(
                L("Mitteilungen sind aus. Erlaube sie in den Systemeinstellungen oder speichere ohne Erinnerung."))
        }
        let pending = await center.pendingNotificationRequests()
        // Reserve headroom during replacement. Keep the old requests intact if
        // permissions or a new add fail. Never clear another feature's alerts.
        guard pending.count + slots.count <= 60 else {
            throw SnowError(L("Zu viele Erinnerungen. Wähle weniger Tage oder entferne eine andere Erinnerung."))
        }
        let old = pending.map(\.identifier).filter { $0.hasPrefix(prefix(local)) }
        let batch = prefix(local) + UUID().uuidString + "."
        let content = UNMutableNotificationContent()
        content.title = local.timing.kind == .departure ? L("Abfahrt geplant") : L("Ladezeit geplant")
        content.body = local.timing.actionText + L(" · Lokale Erinnerung. Prüfe den Zustand des Autos.")
        content.sound = .default
        var scheduled = [String]()
        do {
            for moment in slots {
                let trigger = UNCalendarNotificationTrigger(dateMatching: moment.components, repeats: moment.repeats)
                guard trigger.nextTriggerDate() != nil else {
                    throw SnowError(L("Diese Erinnerung ist nicht mehr möglich."))
                }
                let id = batch + String(moment.offset)
                try await center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
                scheduled.append(id)
            }
            let installed = Set(await center.pendingNotificationRequests().map(\.identifier))
            guard scheduled.allSatisfy({ installed.contains($0) }) else {
                throw SnowError(L("Die Erinnerung wurde nicht übernommen."))
            }
        } catch {
            center.removePendingNotificationRequests(withIdentifiers: scheduled)
            throw SnowError(L("Erinnerung nicht gespeichert. Prüfe die Uhrzeit und die erlaubten Mitteilungen."))
        }
        center.removePendingNotificationRequests(withIdentifiers: old)
        #endif
    }
}

@MainActor extension Garage {
    var canPlanInCar: Bool {
        isDemo
            || (isFleet && validDevice && readyForSigning && canArmControl && controlEnabled
                && fleetToken?.location == true)
    }
    func editPlan(_ timing: Routine, local: LocalRoutine? = nil, existing: VehicleRoutine? = nil) {
        guard overlay == nil, !networkBusy else { return }
        lastClock = Date()
        let proposed = (local == nil && existing == nil) ? suggestPlan(timing) : timing
        overlay = .plan(PlanSheetSpec(proposed, source: vehicle.source, local: local, existing: existing))
    }
    func suggestPlan(_ timing: Routine) -> Routine {
        guard isDemo || (vehicle.isFresh && !vehicle.afterSubmission) else { return timing }
        return vehicle.plans?.suggestion(timing, at: vehicle.vehiclePlace) ?? timing
    }
    func confirmPlan(_ action: PlanChange, spec: PlanSheetSpec, temperature: Double? = nil) throws {
        guard case .plan(let current) = overlay, current.id == spec.id, spec.source == vehicle.source, !networkBusy,
            canPlanInCar, actionsAvailable
        else { throw SnowError(L("Bitte lade die Pläne erneut.")) }
        switch action {
        case .create: guard spec.existing == nil else { throw SnowError(L("Bitte Plan neu öffnen.")) }
        case .revise(let old, _), .remove(let old):
            guard spec.existing == old else { throw SnowError(L("Dieser Plan hat sich geändert.")) }
        }
        var ticket = try guardState.prepare(.plan(action))
        if let temperature {
            let target = try DepartureTarget(value: temperature, row: action.row, in: guardState)
            try target.authorize(ticket.request, in: guardState)
            ticket.departureTarget = target
        }
        overlay = nil
        submitIntent(ticket)
    }
    func setPlanTemperature(_ value: Double, spec: PlanSheetSpec) throws {
        guard case .plan(let current) = overlay, current.id == spec.id, spec.source == vehicle.source,
              let row = current.existing, !networkBusy, canPlanInCar, actionsAvailable else {
            throw SnowError(L("Bitte lade die Pläne erneut."))
        }
        let target = try DepartureTarget(value: value, row: row, in: guardState)
        let ticket = try target.temperatureTicket(in: guardState)
        overlay = nil
        submitIntent(ticket)
    }
    func storeTemplate(_ item: LocalRoutine, previous: LocalRoutine?) async throws {
        guard !planSaving, item.timing.validation == nil, item.timing.enabled,
            (previous == nil && localPlans.count < LocalRoutine.limit
                && !localPlans.contains(where: { $0.id == item.id }))
                || (previous?.id == item.id && localPlans.contains(where: { $0 == previous }))
        else {
            throw SnowError(L("Bitte Vorlagen prüfen. Bis zu 14 Vorlagen sind möglich."))
        }
        planSaving = true
        defer { planSaving = false }
        let time = Date()
        var saved = item
        saved.expires =
            saved.timing.once ? saved.timing.next(after: time)?.addingTimeInterval(-Double(saved.lead) * 60) : nil
        var all = localPlans.filter { $0.id != item.id }
        all.append(saved)
        let data = try JSONEncoder().encode(all)
        try await PlanReminders.save(saved, previous: previous, now: time)
        localPlans = all
        defaults.set(data, forKey: LocalRoutine.key)
        overlay = nil
        announce(
            saved.remind
                ? L("Vorlage und Erinnerung auf diesem Gerät gespeichert.")
                : L("Vorlage gespeichert. Das Auto bleibt unverändert."), "checkmark.circle")
    }
    func removeTemplate(_ item: LocalRoutine) async {
        guard !planSaving, localPlans.contains(item) else { return }
        planSaving = true
        defer { planSaving = false }
        await PlanReminders.clear(item)
        localPlans.removeAll { $0.id == item.id }
        if let data = try? JSONEncoder().encode(localPlans) { defaults.set(data, forKey: LocalRoutine.key) }
        overlay = nil
        announce(L("Lokale Vorlage entfernt."))
    }
}

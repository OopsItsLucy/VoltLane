import Foundation

extension VehicleRoutine {
    // Tesla serialises coordinates as floats. A matching clock at a different
    // place (or another schedule with a recycled ID) isn't proof of this write.
    func matchesReadback(_ other: VehicleRoutine?) -> Bool {
        guard let other else { return false }
        return other.id == id && other.timing == timing && other.name == name &&
            abs(other.place.lat - place.lat) < 0.00005 && abs(other.place.lon - place.lon) < 0.00005
    }
}

struct CabinTargets: Equatable {
    let driver: Double
    let passenger: Double

    init?(_ car: Telemetry, now: Date = Date()) {
        guard car.isDemo || car.hasCurrentReading(.climate, now: now),
              let knob = car.adjuster(.climate), knob.unit == "°C",
              let second = number(car[.climate]?.attributes["passenger_temperature"]),
              knob.accepts(knob.value), knob.accepts(second) else { return nil }
        driver = knob.value
        passenger = second
    }
    func matches(_ value: Double) -> Bool { driver == value && passenger == value }
    var display: String {
        driver == passenger ? amount(driver, "°C", 1) : amount(driver, "°C", 1) + " / " + amount(passenger, "°C", 1)
    }
}

// One explicit choice in the editor. No persistent queue or deferred execution.
// Tesla's precondition_time is the time to be ready, never the heater start.
struct DepartureTarget {
    let value: Double
    let previous: CabinTargets
    let row: VehicleRoutine
    let expires: Date

    private static var unavailable: SnowError {
        SnowError(L("Klimaziel nicht verfügbar. Prüfe den Klimamodus und lade die Fahrzeugdaten erneut."))
    }
    init(value: Double, row: VehicleRoutine, in gate: SessionGuard) throws {
        guard row.valid, row.timing.enabled, row.timing.kind == .departure,
              let before = CabinTargets(gate.vehicle, now: gate.now) else { throw Self.unavailable }
        self.value = value
        self.row = row
        previous = before
        expires = gate.now.addingTimeInterval(60)
        try check(gate)
    }
    private func check(_ gate: SessionGuard) throws {
        let v = gate.vehicle
        guard gate.directLink == nil, gate.allowed,
              (0...60).contains(expires.timeIntervalSince(gate.now)), gate.now < expires,
              (15...28).contains(value), value * 2 == (value * 2).rounded(),
              v.adjuster(.climate)?.accepts(value) == true, v.text(.keeper) == "off",
              v.flag(.defrost) != true, !v.driving,
              v.isDemo || (v.hasCurrentReading(.keeper, now: gate.now) && v.hasCurrentReading(.plans, now: gate.now)
                  && (-20..<90).contains(gate.now.timeIntervalSince(v.parkedAt ?? .distantPast))),
              CabinTargets(v, now: gate.now) == previous else { throw Self.unavailable }
    }
    func authorize(_ request: Request, in gate: SessionGuard) throws {
        try check(gate)
        switch request {
        case .plan(let change) where !change.removes && change.row == row: return
        case .temperatures(let left, let right) where left == value && right == value:
            guard let plans = gate.vehicle.plans, plans.available.contains(.departure),
                  row.matchesReadback(plans.items.first { $0.id == row.id }) else { throw Self.unavailable }
        default: throw Self.unavailable
        }
    }
    func temperatureTicket(in gate: SessionGuard) throws -> Ticket {
        let action = Request.temperatures(value, value)
        try authorize(action, in: gate)
        var ticket = try gate.prepare(action)
        ticket.departureTarget = self
        return ticket
    }
}

// Session-only receipt. No coordinates, credential or command are stored in defaults.
struct PlanResult {
    let owner: String
    let car: String
    let change: String
    let timing: Routine
    var verified = false
    var climate: String?
    var warning = false
    var checked: Date?
    func applies(to vehicle: Telemetry) -> Bool {
        !vehicle.isDemo && car == vehicle.carID && owner == vehicle.owner
    }
}

@MainActor extension Garage {
    private func stillEditingPlan(_ ticket: Ticket) -> Bool {
        !Task.isCancelled && epoch == ticket.nonce && foreground && sceneActive && page == .planner
            && overlay == nil && approvalBusy && readyForSigning && fleetToken?.location == true
            && fleetToken?.vin == ticket.car && fleetToken?.identity == ticket.subject
            && vehicle.carID == ticket.car && vehicle.owner == ticket.subject
            && (0..<60).contains(Date().timeIntervalSince(ticket.prepared))
    }

    // Only the two GETs can be retried if the first response lags behind the
    // ACK. Neither a plan nor a temperature command is ever resent here.
    private func verifyPlanWrite(_ ticket: Ticket, parent: Ticket) async throws -> Bool {
        guard stillEditingPlan(parent), let original = fleetToken else { throw CancellationError() }
        let token = try await activeToken(original, epoch: parent.nonce)
        for attempt in 0...1 {
            guard stillEditingPlan(parent) else { throw CancellationError() }
            let state = try await Fleet.status(token)
            guard stillEditingPlan(parent) else { throw CancellationError() }
            guard state.status == "online" else {
                if state.status == "asleep" { showSleeping(token, checked: state.checked) }
                else { setOffline(state, token: token) }
                return false
            }
            offlineObservation = nil
            cachePlan.lastAttempt = Date()
            if cachePlan.enabled { saveRefresh() }
            let reading = try await Fleet.data(token, cached: false, schedules: true)
            guard stillEditingPlan(parent), !reading.snapshotOnly, reading.carID == ticket.car else {
                throw CancellationError()
            }
            installReading(reading, token: token)
            if ticket.observed(in: vehicle) { return true }
            #if !LOCAL_VERIFICATION
            if attempt == 0 { try await Task.sleep(for: .seconds(2)) }
            #endif
        }
        return false
    }

    func sendAndVerifyPlan(_ ticket: Ticket) async throws {
        // Face ID may finish a little before SwiftUI marks the scene active.
        // A background transition changes epoch and invalidates the action.
        for _ in 0..<15 where !sceneActive && foreground && epoch == ticket.nonce {
            try await Task.sleep(for: .milliseconds(100))
        }
        guard stillEditingPlan(ticket), ticket.radioLink == nil else { throw CancellationError() }
        let target = ticket.departureTarget
        let update: PlanChange?
        if case .plan(let change) = ticket.request { update = change } else { update = nil }
        guard let row = update?.row ?? target?.row else { throw CancellationError() }
        var result = PlanResult(owner: ticket.subject, car: ticket.car, change: update?.label ?? L("Abfahrtsplan"),
                                timing: row.timing, verified: update == nil)
        if target != nil { result.climate = L("Klimaziel noch nicht geändert.") }
        planResult = result
        var checking = false
        do {
            if update != nil {
                status = L("Speichere den Plan im Fahrzeug …")
                try await submitToFleet(ticket, word: "")
                checking = true
                guard try await verifyPlanWrite(ticket, parent: ticket) else {
                    throw SnowError(L("Plan nicht bestätigt. Bitte vor einem neuen Versuch die Zeitpläne laden."))
                }
                result.verified = true
                result.checked = Date()
                planResult = result
                checking = false
            }
            if let target {
                guard stillEditingPlan(ticket) else { throw CancellationError() }
                if CabinTargets(vehicle)?.matches(target.value) != true {
                    // A change of car, schedule, parking state, keeper mode or
                    // either user's set point invalidates this second step.
                    let climate = try target.temperatureTicket(in: guardState)
                    status = L("Plan bestätigt. Stelle das Klimaziel ein …")
                    try await submitToFleet(climate, word: "")
                    checking = true
                    guard try await verifyPlanWrite(climate, parent: ticket) else {
                        throw SnowError(L("Klimaziel nicht bestätigt. Prüfe die Klimaansicht."))
                    }
                }
                result.climate = L("Klimaziel bestätigt · {0}", amount(target.value, "°C", 1))
            }
            result.checked = Date()
            planResult = result
            lastOutcome = ticket.title + L(" · Bestätigt")
            status = ""
            if page != .planner { announce(lastOutcome, "checkmark.circle") }
        } catch {
            guard epoch == ticket.nonce, !Task.isCancelled else { throw CancellationError() }
            if checking { liveFailure((error as? SnowError)?.status) }
            result.warning = true
            if result.verified && target != nil {
                result.climate = L("Klimaziel nicht bestätigt. Prüfe die Klimaansicht.")
            }
            planResult = result
            status = message(error)
            lastOutcome = status
            throw error
        }
    }
}

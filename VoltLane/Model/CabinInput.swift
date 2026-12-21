import Foundation

// Only absolute cabin targets can be combined. Never store these drafts in
// Telemetry, a widget, a snapshot, a command ticket or the synced preferences.
struct CabinInput {
    private(set) var order: [Entity] = []
    private(set) var edits: [Entity: Request] = [:]
    private var lastTouch: [Entity: ContinuousClock.Instant] = [:]
    var holdingSlider = false
    var pending: Bool { !edits.isEmpty }
    var issued: UUID?
    var accepted: UUID?

    static func supported(_ request: Request) -> Bool {
        switch request {
        case .temperatures(let a, let b): return a.isFinite && b.isFinite
        case .adjust(.climate, let a): return a.isFinite
        case .setLevel(let k, let level):
            return (Entity.seatControls.contains(k) || k == .steering) && ["off","low","medium","high"].contains(level)
        default: return false
        }
    }
    mutating func add(_ request: Request, at now: ContinuousClock.Instant = .now) {
        guard Self.supported(request) else { return }
        let k = request.target
        if edits[k] == nil { order.append(k) }
        edits[k] = request
        lastTouch[k] = now
    }
    mutating func complete(_ request: Request) {
        let k = request.target
        order.removeAll { $0 == k }
        if edits[k] == request {
            edits[k] = nil
            lastTouch[k] = nil
        } else if edits[k] != nil {
            order.append(k)
        }
        issued = nil
        accepted = nil
    }
    func age(_ k: Entity, at now: ContinuousClock.Instant = .now) -> Duration {
        lastTouch[k]?.duration(to: now) ?? .seconds(30)
    }
    func level(_ k: Entity, fallback: String) -> String {
        if case .setLevel(_, let value) = edits[k] { return value }
        return fallback
    }
    func temperature(_ fallback: Double, right: Bool = false) -> Double {
        switch edits[.climate] {
        case .temperatures(let a, let b): return right ? b : a
        case .adjust(.climate, let n): return n
        default: return fallback
        }
    }
    static func matches(_ request: Request, in car: Telemetry) -> Bool {
        switch request {
        case .setLevel(let k, let value): return car[k]?.state == value
        case .temperatures(let a, let b):
            return car.adjuster(.climate)?.value == a && number(car[.climate]?.attributes["passenger_temperature"]) == b
        case .adjust(.climate, let n): return car.adjuster(.climate)?.value == n
        default: return false
        }
    }
}

@MainActor extension Garage {
    func cancelCabinInput() {
        cabinWork?.cancel()
        cabinWork = nil
        cabinRun = nil
        if cabinInput.pending || cabinInput.holdingSlider { cabinInput = CabinInput() }
    }

    var allowCabinChanges: Bool {
        foreground && (isDemo || sceneActive) && page == .climate && overlay == nil &&
            (cabinInput.pending || canAdjust(.climate))
    }

    func canChooseHeat(_ request: Request) -> Bool {
        CabinInput.supported(request) && (cabinInput.pending || can(request))
    }

    func setCabin(_ request: Request) {
        guard CabinInput.supported(request), page == .climate, foreground, isDemo || sceneActive, overlay == nil,
              cabinInput.pending || (request.target == .climate ? canAdjust(.climate) : can(request)) else { return }
        cabinInput.add(request)
        guard cabinWork == nil else { return }
        let run = UUID(), owner = vehicle.owner, car = vehicle.carID, provider = vehicle.source
        cabinRun = run
        cabinWork = Task { @MainActor [weak self] in
            guard let self else { return }
            defer {
                if self.cabinRun == run {
                    self.cabinInput = CabinInput()
                    self.cabinRun = nil
                    self.cabinWork = nil
                }
            }
            @MainActor func valid() -> Bool {
                !Task.isCancelled && self.cabinRun == run && self.foreground && (self.isDemo || self.sceneActive)
                    && self.page == .climate && self.overlay == nil && self.vehicle.carID == car
                    && self.vehicle.owner == owner && self.vehicle.source == provider
            }
            while valid(), let key = self.cabinInput.order.first, let edit = self.cabinInput.edits[key] {
                let age = self.cabinInput.age(key)
                if age > .seconds(15) {
                    self.announce(L("Status oder Verbindung geändert. Bitte nochmals prüfen."))
                    return
                }
                if key == .climate && self.cabinInput.holdingSlider {
                    try? await Task.sleep(for: .milliseconds(90))
                    continue
                }
                if age < .milliseconds(420) {
                    try? await Task.sleep(for: .milliseconds(420) - age)
                    continue
                }
                if CabinInput.matches(edit, in: self.visibleCar) {
                    self.cabinInput.complete(edit)
                    continue
                }
                // Validate again on the normal command path. Never convert an
                // edit to a wake command or reuse an earlier authorisation.
                guard !self.networkBusy, self.commandWork == nil else {
                    self.announce(L("Status oder Verbindung geändert. Bitte nochmals prüfen."))
                    return
                }
                self.stopAutomaticRead()
                do {
                    let ticket = try self.preparePreferred(edit)
                    guard !ticket.needsReview, !ticket.authenticate, valid() else { return }
                    self.cabinInput.issued = ticket.id
                    self.submitIntent(ticket)
                    guard let operation = self.commandWork else { return }
                    await operation.value
                    guard valid(), self.cabinInput.accepted == ticket.id else { return }
                    if self.checkingResult, let read = self.connectionWork { await read.value }
                    guard valid() else { return }
                    guard self.isDemo ? CabinInput.matches(edit, in: self.vehicle) :
                            (ticket.observed(in: self.visibleCar) || ticket.observed(in: self.vehicle)) else {
                        self.announce(L("Befehl bestätigt. Prüfe Fahrzeugstand …"))
                        return
                    }
                    self.cabinInput.complete(edit)
                } catch {
                    if valid() { self.announce(self.message(error)) }
                    return
                }
            }
        }
    }
}

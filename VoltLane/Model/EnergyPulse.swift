import Foundation

/// Deliberately not Telemetry. These are display values, never authority to
/// start/stop charging or to satisfy a control preflight.
struct ChargeObservation: Equatable {
    let time: Date
    let state: String
    let cached: Bool
    var level: Double?
    var range: Double?
    let limit: Double?
    let power: Double?
    let energy: Double?
    let finish: Date?
    var charging: Bool { state == "charging" }
    var plugged: Bool { state != "disconnected" }

    init?(_ car: Telemetry, now: Date) {
        guard car.source == .tesla, car.connected, !car.afterSubmission, !car.chargeConflict,
              let reading = car[.charging], car.deviceIDs[.charging] == car.carID,
              ["charging","complete","starting","stopped","no_power","disconnected"].contains(reading.state),
              (-5..<300).contains(now.timeIntervalSince(reading.updated)) else { return nil }
        time = reading.updated
        state = reading.state
        cached = car.snapshotOnly
        func same(_ key: Entity) -> Bool {
            car.deviceIDs[key] == car.carID && car[key]?.updated == reading.updated
        }
        level = same(.battery) ? car.battery : nil
        range = same(.range) ? car.km(.range) : nil
        limit = same(.limit) ? car.val(.limit) : nil
        power = same(.power) && state == "charging" ? car.power.flatMap { (0...1000).contains($0) ? $0 : nil } : nil
        energy = same(.energy) ? car.val(.energy).flatMap { (0...500).contains($0) ? $0 : nil } : nil
        finish = same(.eta) && state == "charging" ? timestamp(car.text(.eta)) : nil
    }
    func current(at now: Date) -> Bool { (-5..<90).contains(now.timeIntervalSince(time)) }
}

struct EnergyPulse: Equatable {
    static let key = "vl.cableReplay.v1"
    struct Marker: Codable, Equatable {
        let binding: String
        let played: Date
    }
    var binding = ""
    var latest: ChargeObservation?
    var marker: Marker?
    var interrupted = false
    var interruptedAt: Date?
    var waiting: Bool { !interrupted && latest?.charging == true && marker == nil }

    mutating func absorb(_ car: Telemetry, now: Date) {
        if let shot = car.driveSample, car.driving, shot.time >= (latest?.time ?? .distantPast) {
            latest = nil
            marker = nil
            interrupted = true
            interruptedAt = shot.time
            return
        }
        guard let reading = car[.charging], reading.updated >= (latest?.time ?? .distantPast),
              reading.updated >= (interruptedAt ?? .distantPast) else { return }
        guard let next = ChargeObservation(car, now:now) else {
            if car.chargeConflict && (-5..<90).contains(now.timeIntervalSince(reading.updated)) {
                interrupted = true
                interruptedAt = reading.updated
            }
            return
        }
        if let prior = latest, prior.time == next.time, !prior.cached, next.cached { return }
        if !next.charging || (next.energy ?? .infinity) + 0.5 < (latest?.energy ?? 0)
            || next.time.timeIntervalSince(marker?.played ?? next.time) > 12 * 3600 {
            marker = nil
        }
        latest = next
        interrupted = false
        interruptedAt = nil
    }

    /// Keep a labelled last reading for a short loss of signal. A newer
    /// negative observation, driving or an account change wins immediately.
    func display(at now: Date) -> ChargeObservation? {
        guard !interrupted, let latest, (-5..<300).contains(now.timeIntervalSince(latest.time)) else { return nil }
        return latest
    }
}

@MainActor extension Garage {
    var currentPulse: Bool {
        isFleet && !energyPulse.binding.isEmpty && cachePlan.binding == energyPulse.binding
            && vehicle.carID == fleetToken?.vin && vehicle.owner == fleetToken?.identity
    }
    var lastCharge: ChargeObservation? {
        guard currentPulse, !vehicle.afterSubmission else { return nil }
        return energyPulse.display(at:Date())
    }
    var cableWelcome: Bool {
        guard currentPulse, energyPulse.waiting, let lastCharge, lastCharge.current(at:Date()),
              sceneActive, foreground, !welcome, !menuOpen, !choosingCamera, overlay == nil, !tour, !studioWorkbench,
              !look.reduce, !immersive, page == .overview || page == .energy else { return false }
        let car = visibleCar
        return car.connected && !car.driving && !car.chargeConflict && !car.afterSubmission && !car.recentSleep
            && car[.charging]?.updated == lastCharge.time
            && (car.charging || (car.snapshotOnly && lastCharge.cached))
    }
    func saveCableMarker() {
        #if !LOCAL_VERIFICATION && !(VOLTLANE_UI_TEST && targetEnvironment(simulator))
        if let marker = energyPulse.marker {
            defaults.set(try? PropertyListEncoder().encode(marker), forKey:EnergyPulse.key)
        } else {
            defaults.removeObject(forKey:EnergyPulse.key)
        }
        #endif
    }
    func playCableWelcome() {
        guard cableWelcome else { return }
        energyPulse.marker = .init(binding:energyPulse.binding, played:Date())
        saveCableMarker()
        let previous = shot
        camera(.port)
        replay = true
        let handle = serial
        chargeReturn = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 4_150_000_000)
            guard !Task.isCancelled, let self, self.serial == handle else { return }
            self.replay = false
            self.chargeReturn = nil
            if !self.tour && self.shot == .port && previous != .port {
                self.camera(previous, returning:true)
            }
        }
    }
}

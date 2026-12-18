import Foundation

/// Private to the signed-in app. Never sent to a widget, the lock screen,
/// a URL, another driver or the preferences peer.
struct CabinCycle: Codable, Equatable {
    private(set) var lastMotion: Date?
    private(set) var moving = false
    private(set) var lastAir: Date?
    private(set) var target: Double?
    private var heating: Bool?
    private var on: Bool?
    private var preconditioning: Bool?
    private(set) var done = false

    mutating func observe(air: LaneBoard.Air?, preheat: Bool?, drive: MotionEvidence?, at now: Date) {
        if let motion = drive, motion.time > (lastMotion ?? .distantPast),
           (-5..<LaneBoard.widgetLimit).contains(now.timeIntervalSince(motion.time)) {
            moving = motion.moving
            lastMotion = motion.time
            if moving { done = true }
        }
        guard let air, air.date >= (lastAir ?? .distantPast),
              (-5..<LaneBoard.widgetLimit).contains(now.timeIntervalSince(air.date))
        else { return }
        let isLater = air.date > (lastAir ?? .distantPast)
        // Do not infer the start of a second cycle from a change of position
        // or a new connection. Require a later HVAC measurement.
        let prior = lastAir
        let changed = air.target != nil && target != nil && air.target != target
        if let value = air.target { target = value }
        lastAir = air.date
        if air.running == false {
            done = true
            on = false
            heating = nil
            preconditioning = false
            return
        }
        guard air.running == true else { return }
        let start = on == false || (preheat == true && preconditioning == false)
        let gap = prior.map { air.date.timeIntervalSince($0) > 3600 } ?? false
        let parked = !moving || air.date.timeIntervalSince(lastMotion ?? .distantPast) > 1800
        if isLater && parked && (start || changed || gap) {
            done = false
            heating = nil
        }
        if let preheat { preconditioning = preheat }
        on = true
        if !parked { done = true }
        if air.holding || done { return }
        guard let inside = air.inside, let goal = air.target else { return }
        let delta = goal - inside
        // Most Tesla cabin probes report in half-degree steps. Include a
        // crossing between two samples, then latch until a new cycle.
        if abs(delta) <= Self.tolerance || (heating == true && delta < 0) || (heating == false && delta > 0) {
            done = true
        } else if heating == nil { heating = delta > 0 }
    }

    static let tolerance = 0.5
}

/// Display-only evidence. Unlike parkedAt, this can be derived from a
/// cache or Bluetooth and is never used to authorize a command.
struct MotionEvidence: Equatable {
    let time: Date
    let moving: Bool
    init?(_ fields: Fields) {
        guard let stamp = number(fields["timestamp"]), stamp > 0, stamp < 4.2e12 else { return nil }
        time = Date(timeIntervalSince1970: stamp > 1e11 ? stamp / 1000 : stamp)
        let shift = fields["shift_state"] as? String
        let speed = number(fields["speed"])
        if let speed, !speed.isFinite || abs(speed) > 235 { return nil }
        if ["D", "R", "N"].contains(shift ?? "") || abs(speed ?? 0) > 0 {
            moving = true
        } else if shift == "P" || (fields["shift_state"] is NSNull && speed == 0) {
            moving = false
        } else { return nil }
    }
}

extension LaneBoard.Air {
    var holding: Bool { ["on", "dog", "camp"].contains(mode ?? "") }
    var reached: Bool {
        guard let target, let inside else { return false }
        return abs(target - inside) <= CabinCycle.tolerance
    }
}

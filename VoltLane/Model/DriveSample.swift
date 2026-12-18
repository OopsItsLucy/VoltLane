import Foundation

/// A measured point rather than a prediction. Never integrate speed into
/// distance, infer a gear from GPS, or use this display to authorize commands.
struct DriveSample: Equatable {
    enum Direction: String { case forward = "D", reverse = "R" }
    static let lifetime: TimeInterval = 35
    let time: Date
    let direction: Direction
    let speed: Double
    var kmh: Int { Int(speed.rounded()) }
    let expires: Date
    var signedMetresPerSecond: Double { kmh == 0 ? 0 : (direction == .forward ? 1 : -1) * speed / 3.6 }

    init?(drive: Fields, at time: Date, lifetime: TimeInterval = DriveSample.lifetime) {
        guard let gear = drive["shift_state"] as? String, let direction = Direction(rawValue: gear),
              let mph = number(drive["speed"]), mph.isFinite, abs(mph) <= 235,
              mph >= 0 || direction == .reverse else { return nil }
        guard lifetime.isFinite, lifetime > 0, lifetime <= Self.lifetime else { return nil }
        expires = time.addingTimeInterval(lifetime)
        self.time = time
        self.direction = direction
        self.speed = abs(mph) * 1.609344
    }
    func current(at now: Date) -> Bool { now.timeIntervalSince(time) >= -2 && now < expires }
}

extension Telemetry {
    func driveReading(at now: Date) -> DriveSample? {
        guard source == .tesla, connected, !snapshotOnly, !afterSubmission, driving, isFresh,
              flag(.online) == true, !plugged, !charging,
              let reading = driveSample, reading.current(at: now) else { return nil }
        return reading
    }
}

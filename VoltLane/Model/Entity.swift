import Foundation

// Local typed vehicle fields. No external entity registry or server IDs.
enum Entity: String, CaseIterable, Codable, Hashable, Identifiable {
    case keeper, overheat, pressureFL, pressureFR, pressureRL, pressureRR
    case plans, rearLeft, rearCenter, rearRight
    case odometer
    case battery
    case range
    case online
    case charging
    case limit
    case power
    case plugged
    case climate
    case inside
    case outside
    case locked
    case sentry
    case chargePort
    case trunk
    case frunk
    case windows
    case doorFL
    case doorFR
    case doorRL
    case doorRR
    case presence
    case destination
    case tripDistance
    case arrival
    case homeLink
    case keyless
    case boombox
    case software
    case cableLock
    case wake
    case honk
    case autoLeft
    case autoRight
    case steering
    case autoSteering
    case volts
    case current
    case rate
    case winFL
    case winFR
    case winRL
    case winRR
    case amps
    case start
    case energy
    case eta
    case defrost
    case leftSeat
    case rightSeat
    case flash
    case map
    case media
    var id: String { rawValue }
    var requiresPark: Bool {
        [Entity.frunk, .trunk, .windows, .locked, .keyless, .homeLink, .chargePort, .sentry, .keeper,
         .overheat, .plans].contains(self)
    }
    var isButton: Bool { [Entity.wake, .flash, .honk, .homeLink, .keyless, .boombox].contains(self) }
}

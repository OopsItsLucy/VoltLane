#if os(iOS) || LOCAL_VERIFICATION
import Foundation

/// One local GCM transaction. The first message is a challenge. Only the
/// separately identified second message can change the state of a vehicle.
final class RadioAction {
    private let handle: UInt
    private var output = [UInt8](repeating: 0, count: NearbyFraming.maximum)
    private var framing = NearbyFraming()
    private var challenged = false
    private(set) var submitted = false

    enum Event {
        case waiting, write([Data], command: Bool), finish(RadioOutcome)
    }

    init?(_ handle: UInt) {
        guard handle != 0 else { return nil }
        self.handle = handle
    }
    deinit { SnowClose(handle) }

    func receive(_ fragment: Data, at now: Date) -> Bool {
        guard let packets = try? framing.accept(fragment, at: now) else { return false }
        for data in packets {
            let added = data.withUnsafeBytes { bytes in
                LaneActionAccept(handle, bytes.bindMemory(to: UInt8.self).baseAddress, Int32(bytes.count))
            }
            if added != 1 { return false }
        }
        return true
    }

    func markSubmitted() -> Bool {
        guard challenged, !submitted else { return false }
        submitted = true
        return true
    }
    var lost: RadioOutcome { submitted ? .unknown : .unavailable }
    func poll(mtu: Int) -> Event {
        let code = Int(LaneActionTake(handle, &output, Int32(NearbyFraming.maximum)))
        switch code {
        case 0: return .waiting
        case 65536 where submitted: return .finish(.accepted)
        case -3 where submitted: return .finish(.rejected)
        case -2 where !submitted: return .finish(.cancelled)
        default: break
        }
        let operation = code > 131072
        let count = operation ? code - 131072 : code
        guard !submitted, challenged == operation, (1...NearbyFraming.maximum).contains(count),
              let frames = try? NearbyFraming.chunks(Data(output.prefix(count)), mtu: mtu) else {
            return .finish(lost)
        }
        challenged = true
        return .write(frames, command: operation)
    }
}
#endif

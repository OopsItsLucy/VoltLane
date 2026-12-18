#if os(iOS) || LOCAL_VERIFICATION
import Foundation

/// A read-only SDK session, isolated from every command transport. Never takes
/// a bearer token. A new Bluetooth link gets fresh queues, counters and keys.
final class NearbyReader {
    private var handle: UInt
    private var framing = NearbyFraming()
    private var output = [UInt8](repeating: 0, count: NearbyFraming.maximum)
    private(set) var pending: NearbyKind?
    private(set) var issue: MonitorPairing?
    private var deadline: Date?
    enum Event {
        case idle, waiting, write([Data]), awake, sample(NearbyKind, Data), timeout(NearbyKind)
        case missing(NearbyKind, NearbyProblem), stop(NearbyPhase), verified
    }
    convenience init?(vin: String, identity: CommandIdentity) {
        self.init(vin: vin, raw: identity.raw)
    }

    init?(vin: String, raw: Data) {
        let reader = raw.withUnsafeBytes { bytes in
            LaneReaderOpen(vin, bytes.bindMemory(to: UInt8.self).baseAddress, Int32(bytes.count))
        }
        guard reader != 0 else { return nil }
        handle = reader
    }

    deinit { LaneReaderClose(handle) }

    func reset() -> Bool {
        let fresh = LaneReaderRenew(handle)
        guard fresh != 0 else { return false }
        LaneReaderClose(handle)
        handle = fresh
        framing = NearbyFraming()
        issue = nil
        pending = nil
        deadline = nil
        return true
    }

    func start(_ kind: NearbyKind, at now: Date) -> Bool {
        guard pending == nil, LaneReaderBegin(handle, Int32(kind.rawValue)) == 1 else { return false }
        pending = kind
        deadline = now.addingTimeInterval(7)
        return true
    }

    func receive(_ data: Data, at now: Date, pairing: Bool = false) -> Bool {
        guard let frames = try? framing.accept(data, at: now) else { return false }
        for packet in frames {
            if pairing, let result = MonitorIdentity.issue(packet) { issue = result; return true }
            guard pending != nil else { continue }
            let accepted = packet.withUnsafeBytes { bytes in
                LaneReaderAccept(handle, bytes.bindMemory(to: UInt8.self).baseAddress, Int32(bytes.count))
            }
            if accepted != 1 { return false }
        }
        return true
    }

    func poll(at now: Date, mtu: Int) -> Event {
        guard let kind = pending, let deadline else { return .idle }
        guard now < deadline else { return .stop(.interrupted) }
        let count = Int(LaneReaderTake(handle, &output, Int32(NearbyFraming.maximum)))
        if count == 0 { return .waiting }
        if (1...NearbyFraming.maximum).contains(count) {
            guard let chunks = try? NearbyFraming.chunks(Data(output.prefix(count)), mtu: mtu) else {
                return .stop(.interrupted)
            }
            return .write(chunks)
        }
        pending = nil
        self.deadline = nil
        switch count {
        case -2: return .stop(.resting)
        case -3: return .stop(.stale)
        case -4: return .stop(.unavailableKey)
        // The SDK released this request. A Swift watchdog firing while
        // it is still busy instead requires a completely fresh reader.
        case -5: return .timeout(kind)
        case -6 where kind != .body && kind != .proof: return .missing(kind, .empty)
        case -7: return .stop(.denied)
        case -8: return .stop(.unpaired)
        case -9: return .stop(.inactiveKey)
        case -10 where kind != .body && kind != .proof: return .missing(kind, .oversize)
        case -11 where kind == .proof: return .verified
        case -12 where kind != .body && kind != .proof: return .missing(kind, .noTime)
        case 65537...(65536 + NearbyFraming.maximum):
            let data = Data(output.prefix(count - 65536))
            if kind == .body { return data == Data("{\"awake\":true}".utf8) ? .awake : .stop(.stale) }
            return kind == .proof ? .stop(.unavailableKey) : .sample(kind, data)
        default: return .stop(.interrupted)
        }
    }
}
#endif

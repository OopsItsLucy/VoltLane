import Foundation
import Network
import Security

/// One local service for a specific pair and vehicle. Bonjour advertises
/// only a random-looking identifier. Network.framework authenticates both
/// ends with a separate, HKDF-derived pre-shared key before any transfer.
@MainActor final class SettingsLink {
    enum Phase: Equatable { case idle, searching, connected, unavailable, denied }
    static let service = "_voltlane._tcp"
    private var listener: NWListener?
    private var browser: NWBrowser?
    private var channel: NWConnection?
    private var reconnect: Task<Void,Never>?
    private var handshake: Task<Void,Never>?
    private var parameters: NWParameters?
    private var endpoint: NWEndpoint?
    private var hosting = false
    private var established = false
    private var sent: Data?
    private var queued: Data?
    private var generation = UUID()
    private(set) var phase: Phase = .idle {
        didSet { if oldValue != phase { changed?(phase) } }
    }
    var changed: ((Phase) -> Void)?
    var initial: (() throws -> Data)?
    var incoming: ((Data) throws -> Data)?
    #if LOCAL_VERIFICATION
    var loopbackReady: ((NWEndpoint.Port) -> Void)?
    #endif

    static func protected(_ secret: Data) throws -> NWParameters {
        guard secret.count == 32 else { throw MergeError.invalid }
        let options = NWProtocolTLS.Options()
        let tls = options.securityProtocolOptions
        let key = secret.withUnsafeBytes { DispatchData(bytes:$0) }
        let hint = Data("VoltLane-Preferences/1".utf8).withUnsafeBytes { DispatchData(bytes:$0) }
        sec_protocol_options_add_pre_shared_key(tls,key as __DispatchData,hint as __DispatchData)
        let suite: tls_ciphersuite_t? = tls_ciphersuite_t(rawValue:0x00a8) // TLS_PSK_WITH_AES_128_GCM_SHA256
        guard let suite else { throw MergeError.invalid }
        sec_protocol_options_append_tls_ciphersuite(tls,suite)
        sec_protocol_options_set_min_tls_protocol_version(tls,.TLSv12)
        sec_protocol_options_set_max_tls_protocol_version(tls,.TLSv12)
        let tcp = NWProtocolTCP.Options()
        tcp.enableKeepalive = true
        tcp.keepaliveIdle = 35
        tcp.keepaliveCount = 3
        tcp.keepaliveInterval = 10
        let params = NWParameters(tls: options,tcp:tcp)
        params.includePeerToPeer = false
        params.acceptLocalOnly = true
        params.allowFastOpen = false
        #if !LOCAL_VERIFICATION
        params.prohibitedInterfaceTypes = [.cellular,.other]
        #endif
        return params
    }

    func start(_ pair: PreferencePair, profile: String, host: Bool, loopback: NWEndpoint.Port? = nil) throws {
        stop()
        let session = try pair.session(for:profile)
        let params = try Self.protected(session.key)
        parameters = params
        hosting = host
        phase = .searching
        let gen = generation
        if host {
            #if LOCAL_VERIFICATION
            params.requiredLocalEndpoint = .hostPort(host:"127.0.0.1",port:.any)
            #endif
            let server = try NWListener(using: params)
            listener = server
            #if !LOCAL_VERIFICATION
            server.service = .init(name:session.name,type:Self.service,domain:"local.")
            #endif
            server.stateUpdateHandler = { [weak self,weak server] state in
                Task { @MainActor in
                    guard let self, self.generation == gen, let server, self.listener === server else { return }
                    switch state {
                    case .ready:
                        #if LOCAL_VERIFICATION
                        if let port = server.port { self.loopbackReady?(port) }
                        #endif
                        if !self.established { self.phase = .searching }
                    case .failed(let issue), .waiting(let issue): self.notice(issue)
                    default: break
                    }
                }
            }
            server.newConnectionHandler = { [weak self] connection in
                Task { @MainActor in
                    guard let self, self.generation == gen, self.channel == nil else { connection.cancel(); return }
                    self.accept(connection)
                }
            }
            server.start(queue:.main)
        } else {
            #if LOCAL_VERIFICATION
            guard let loopback else { throw MergeError.invalid }
            endpoint = .hostPort(host:"127.0.0.1",port:loopback)
            join()
            #else
            let browse = NWParameters()
            browse.includePeerToPeer = false
            browse.prohibitedInterfaceTypes = [.cellular,.other]
            let search = NWBrowser(for:.bonjour(type:Self.service,domain:"local."),using:browse)
            browser = search
            search.stateUpdateHandler = { [weak self] state in
                Task { @MainActor in
                    guard let self, self.generation == gen else { return }
                    switch state {
                    case .ready: if !self.established { self.phase = .searching }
                    case .failed(let issue), .waiting(let issue): self.notice(issue)
                    default: break
                    }
                }
            }
            search.browseResultsChangedHandler = { [weak self] results, _ in
                Task { @MainActor in
                    guard let self, self.generation == gen else { return }
                    self.endpoint = results.first(where: { result in
                        guard case .service(let name,_,_,_) = result.endpoint else { return false }
                        return name == session.name
                    })?.endpoint
                    self.join()
                }
            }
            search.start(queue:.main)
            #endif
        }
    }

    private func notice(_ issue: NWError) {
        if case .dns(let code) = issue, code == -65570 { phase = .denied }
        else { phase = .unavailable }
    }
    private func join() {
        guard !hosting, let endpoint, let parameters, channel == nil else { return }
        accept(NWConnection(to:endpoint,using:parameters))
    }

    private func accept(_ connection:NWConnection) {
        channel = connection
        phase = .searching
        sent = nil
        established = false
        handshake = Task { [weak self,weak connection] in
            do { try await Task.sleep(for:.seconds(12)) } catch { return }
            if let self, let connection, self.channel === connection, self.phase != .connected { self.drop() }
        }
        connection.stateUpdateHandler = { [weak self, weak connection] state in
            Task { @MainActor in
                guard let self, let connection, self.channel === connection else { return }
                switch state {
                case .ready:
                    guard !self.established,
                          let meta = connection.metadata(definition:NWProtocolTLS.definition) as? NWProtocolTLS.Metadata,
                          sec_protocol_metadata_get_negotiated_tls_ciphersuite(meta.securityProtocolMetadata).rawValue == 0x00a8,
                          let initial = self.initial, let payload = try? initial() else { self.drop(); return }
                    self.established = true
                    self.send(payload)
                    self.receive(4, header:true)
                case .failed, .cancelled: self.drop()
                default: break
                }
            }
        }
        connection.start(queue:.main)
    }

    func send(_ bytes:Data) {
        guard let channel, established, !bytes.isEmpty, bytes.count <= PreferenceVersions.maxBytes else { return }
        if queued != nil { queued = bytes; return }
        guard bytes != sent else { return }
        queued = bytes
        sent = bytes
        var size = UInt32(bytes.count).bigEndian
        var frame = withUnsafeBytes(of:&size) { Data($0) }
        frame.append(bytes)
        channel.send(content:frame,completion:.contentProcessed { [weak self,weak channel] error in
            Task { @MainActor in
                guard let self, let channel, self.channel === channel else { return }
                if error != nil { self.drop(); return }
                let pending = self.queued
                self.queued = nil
                if let pending, pending != self.sent { self.send(pending) }
            }
        })
    }

    private func receive(_ length:Int,header:Bool) {
        guard let channel, length > 0, length <= PreferenceVersions.maxBytes else { drop(); return }
        channel.receive(minimumIncompleteLength:length,maximumLength:length) { [weak self, weak channel] data,_,finished,issue in
            Task { @MainActor in
                guard let self, let channel, self.channel === channel else { return }
                guard let data, data.count == length, !finished, issue == nil else { self.drop(); return }
                if header {
                    let count = data.reduce(0) { ($0 << 8) | Int($1) }
                    self.receive(count,header:false)
                } else {
                    guard let incoming = self.incoming, let resolved = try? incoming(data) else { self.drop(); return }
                    self.handshake?.cancel()
                    self.phase = .connected
                    if resolved != data { self.send(resolved) }
                    self.receive(4,header:true)
                }
            }
        }
    }

    private func drop() {
        handshake?.cancel()
        let old = channel
        channel = nil
        old?.cancel()
        sent = nil
        queued = nil
        established = false
        if phase != .idle { phase = .searching }
        reconnect?.cancel()
        if endpoint != nil && !hosting {
            reconnect = Task { [weak self] in
                do { try await Task.sleep(for:.seconds(6)) } catch { return }
                self?.join()
            }
        }
    }
    func stop() {
        generation = UUID()
        phase = .idle
        endpoint = nil
        drop()
        browser?.cancel()
        browser = nil
        listener?.cancel()
        listener = nil
        parameters = nil
    }
}

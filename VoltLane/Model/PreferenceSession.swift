import Foundation
import CryptoKit

extension PreferencePair {
    static let installed = "voltlane.sync.paired.v1"
    static let marker = "--voltlane-pair14="
    static let record = "voltlane.sync.fields."
    static let stamp = "voltlane.sync.last."

    // The local install process provides a single-use random bootstrap via
    // the already paired, app-specific container, never in the app bundle.
    // The argument is a digest only. Ignore arbitrary documents and URL input.
    static func imported(_ bytes: Data, modified: Date, now: Date, digest: String) throws -> PreferencePair {
        let pair = PreferencePair(material: bytes)
        guard pair.valid, (-3...1200).contains(now.timeIntervalSince(modified)),
              Data(SHA256.hash(data:bytes)).base64EncodedString() == digest else { throw MergeError.invalid }
        return pair
    }

    #if VOLTLANE_PERSONAL_UPDATE && !LOCAL_VERIFICATION && !targetEnvironment(simulator)
    static func install(on defaults: UserDefaults) throws -> PreferencePair? {
        guard let arg = CommandLine.arguments.first(where:{ $0.hasPrefix(marker) }) else { return nil }
        let files = FileManager.default
        #if os(macOS)
        let base = files.homeDirectoryForCurrentUser.appendingPathComponent("Library/Caches", isDirectory:true)
        #else
        let base = try files.url(for:.cachesDirectory,in:.userDomainMask,appropriateFor:nil,create:false)
        #endif
        let url = base.appendingPathComponent(importName)
        guard files.fileExists(atPath:url.path) else { return nil }
        let info = try files.attributesOfItem(atPath:url.path)
        guard info[.type] as? FileAttributeType == .typeRegular, info[.size] as? Int == 32,
              let date = info[.modificationDate] as? Date else { throw MergeError.invalid }
        defer { try? files.removeItem(at:url) }
        let pair = try imported(Data(contentsOf:url),modified:date,now:Date(),digest:String(arg.dropFirst(marker.count)))
        try Vault.put(pair,account:account)
        defaults.set(true,forKey:installed)
        defaults.set(true,forKey:activeKey)
        return pair
    }
    #endif
}

@MainActor extension Garage {
    private static var counterpart: PreferenceVersions.Peer {
        #if os(iOS)
        .phone
        #else
        .mac
        #endif
    }

    func attachPreferences() {
        #if !LOCAL_VERIFICATION && !VOLTLANE_UI_TEST
        guard isFleet, aliasID != nil else { return }
        #if VOLTLANE_PERSONAL_UPDATE && !targetEnvironment(simulator)
        do {
            if let fresh = try PreferencePair.install(on:defaults) { trust = fresh }
        } catch { linkPhase = .unavailable }
        #endif
        hasPair = defaults.bool(forKey: PreferencePair.installed)
        pairEnabled = hasPair && defaults.bool(forKey:PreferencePair.activeKey)
        resumePreferences()
        #endif
    }

    func resumePreferences() {
        #if !LOCAL_VERIFICATION && !VOLTLANE_UI_TEST
        guard foreground, sceneActive, hasPair, pairEnabled, isFleet, let profile = aliasID else { return }
        if syncProfile == profile && settingsLink.phase != .idle { return }
        if trust == nil { trust = Vault.load(PreferencePair.self,account:PreferencePair.account) }
        guard let trust, trust.valid else { linkPhase = .unavailable; return }
        do {
            let name = try trust.session(for:profile).name
            let key = PreferencePair.record + name
            if syncProfile != profile || syncKey != key {
                stopPreferences()
                if let data = defaults.data(forKey:key) {
                    versions = try PreferenceVersions.decode(data,now:Date())
                }
                syncProfile = profile
                syncKey = key
                syncDate = defaults.object(forKey:PreferencePair.stamp + name) as? Date
            }
            settingsLink.changed = { [weak self] in self?.linkPhase = $0 }
            settingsLink.initial = { [weak self] in
                guard let self else { throw MergeError.invalid }
                return try self.synchronize()
            }
            settingsLink.incoming = { [weak self] payload in
                guard let self else { throw MergeError.invalid }
                return try self.synchronize(receiving:payload)
            }
            _ = try synchronize()
            try settingsLink.start(trust,profile:profile,host:Self.counterpart == .mac)
        } catch { linkPhase = .unavailable }
        #endif
    }

    func stopPreferences() {
        syncWork?.cancel()
        syncWork = nil
        if syncProfile != nil { _ = try? synchronize() }
        settingsLink.stop()
        syncProfile = nil
        syncKey = nil
        syncDate = nil
        versions = PreferenceVersions()
    }
    func enablePreferences(_ enable:Bool) {
        guard hasPair else { return }
        stopPreferences()
        pairEnabled = enable
        defaults.set(enable,forKey:PreferencePair.activeKey)
        if enable { resumePreferences() }
        else { trust = nil; linkPhase = .idle }
    }
    func changedPreferences() {
        guard !applyingPreferences, syncProfile != nil else { return }
        syncWork?.cancel()
        syncWork = Task { [weak self] in
            do { try await Task.sleep(for:.milliseconds(320)) } catch { return }
            guard let self, self.pairEnabled, self.foreground, self.syncProfile != nil else { return }
            do { self.settingsLink.send(try self.synchronize()) }
            catch { self.linkPhase = .unavailable }
        }
    }

    private func localPreferences() -> PairedPreferences {
        var slots = [Int:DesignFile]()
        for index in 1...3 {
            if let data = defaults.data(forKey:"sf.visual.\(index)"),
               let look = try? JSONDecoder().decode(Look.self,from:data), DesignFile(look).valid {
                slots[index] = DesignFile(look.visualPreset)
            }
        }
        return PairedPreferences(look:look,language:language,name:alias,plate:plateTitle,profile:aliasID,slots:slots)
    }

    // Merge on the main actor. Capture any edit still being debounced before
    // accepting a peer value, so a message can never roll it back unnoticed.
    @discardableResult func synchronize(receiving bytes: Data? = nil) throws -> Data {
        guard isFleet, pairEnabled, let profile = syncProfile, aliasID == profile,
              let key = syncKey, key.hasPrefix(PreferencePair.record) else { throw MergeError.invalid }
        let local = localPreferences()
        let now = Date()
        var next = versions
        try next.record(local,at:now,source:Self.counterpart)
        if let bytes {
            let remote = try PreferenceVersions.decode(bytes,now:now)
            let merged = try next.merging(remote,now:now)
            let values = try merged.values(at:now)
            let backup = key + ".first"
            if defaults.data(forKey:backup) == nil {
                defaults.set(try JSONEncoder().encode(local),forKey:backup)
            }
            if local != values { applyPreferences(values,from:local,profile:profile) }
            next = merged
            let name = String(key.dropFirst(PreferencePair.record.count))
            defaults.set(now,forKey:PreferencePair.stamp + name)
            syncDate = now
        }
        let payload = try next.encoded()
        // Reading a 1.6 record synthesizes an untouched glass value in
        // memory. Persist that migration even before the first local edit.
        if next != versions || defaults.data(forKey:key) != payload {
            defaults.set(payload,forKey:key)
            versions = next
        }
        return payload
    }

    private func applyPreferences(_ value: PairedPreferences, from local: PairedPreferences, profile:String) {
        guard value.valid, let lang = AppLanguage(rawValue:value.language) else { return }
        applyingPreferences = true
        defer { applyingPreferences = false }
        let oldCamera = look.camera
        let result = value.applying(to:look,profile:profile)
        if result != look { look = result }
        if lang != language { language = lang }
        var changed = false
        let previous = [local.first,local.second,local.third]
        for (i,slot) in [value.first,value.second,value.third].enumerated() where slot != previous[i] {
            let key = "sf.visual.\(i + 1)"
            if let preset = slot.preset {
                let look = preset.applying(to:Look(),controls:false)
                if let data = try? JSONEncoder().encode(look) { defaults.set(data,forKey:key) }
            } else { defaults.removeObject(forKey:key) }
            changed = true
        }
        if changed { presetRevision &+= 1 }
        if oldCamera != result.camera && page == .overview && !immersive { camera(result.camera) }
    }
}

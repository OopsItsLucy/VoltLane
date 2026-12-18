import LocalAuthentication
import SwiftUI
import UniformTypeIdentifiers

struct TransferFile: FileDocument {
    static var readableContentTypes: [UTType] { [.data, .zip] }
    var bytes: Data
    init(_ bytes: Data = Data()) { self.bytes = bytes }
    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents, data.count < 131_072 else {
            throw SnowError(L("Ungültige Datei."))
        }
        bytes = data
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: bytes)
    }
    static func read(_ url: URL) throws -> Data {
        let started = url.startAccessingSecurityScopedResource()
        defer { if started { url.stopAccessingSecurityScopedResource() } }
        guard url.isFileURL, let n = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize, (1..<4096).contains(n)
        else { throw SnowError(L("Wähle die kleine verschlüsselte Übertragungsdatei aus.")) }
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        guard let bytes = try file.read(upToCount: 4096), bytes.count < 4096 else {
            throw SnowError(L("Die Datei passt nicht."))
        }
        return bytes
    }
}

struct DeviceKeys: View {
    var inline = false
    var hideSite = false
    @EnvironmentObject var g: Garage
    @Environment(\.scenePhase) private var phase
    @ViewState private var document = TransferFile()
    @ViewState private var exporting = false
    @ViewState private var loading = false
    @ViewState private var isPublic = true
    @ViewState private var waiting = false
    @ViewState private var progress = ""
    @ViewState private var error = ""
    @ViewState private var code = ""
    @ViewState private var encrypted: Data?
    @ViewState private var input = ""
    @ViewState private var confirmRemoval = false
    @ViewState private var auth: LAContext?
    @ViewState private var transfer: DeviceTransfer?
    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            if let key = g.signingID {
                HStack(spacing: 12) {
                    Image(systemName: "key.fill").font(.sf(21, .medium)).foregroundStyle(g.color)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(L("Schlüssel auf diesem Gerät")).font(.sf(16, .medium))
                        Text(String(key.prefix(8)) + " · " + String(key.suffix(8))).font(
                            .system(size: 12, design: .monospaced)
                        ).foregroundStyle(Color.textSoft)
                    }
                }
                if !hideSite {
                    Primary(L("Website-Dateien sichern"), "arrow.down.doc", quiet: true) { exportSite(key) }
                    Hint(
                        L(
                            "Entpacke die ZIP auf deiner Domain. Sie enthält nur den öffentlichen Schlüssel und die Rückgabeseite."
                        )
                    )
                }
                if !inline {
                    Hairline()
                    Subhead(L("Zweites Gerät"))
                    Hint(
                        L(
                            "Nimm für Mac und iPhone denselben Schlüssel. Übertrage die verschlüsselte Datei und lies den Code auf dem ersten Gerät ab. Du meldest dich auf dem zweiten Gerät neu bei Tesla an."
                        )
                    )
                    Primary(L("Verschlüsselt exportieren"), "lock.doc", quiet: true, working: waiting) {
                        withUnlock(remove: false)
                    }
                    if !code.isEmpty {
                        Eyebrow(L("Übertragungscode"), g.color)
                        Text(code).font(.system(size: 18, weight: .medium, design: .monospaced)).textSelection(
                            .enabled
                        ).fixedSize(horizontal: false, vertical: true).privacySensitive()
                        Hint(
                            L(
                                "Bewahre den Code getrennt von der Datei auf. Jeder mit beiden kann deinen Fahrzeugschlüssel kopieren."
                            ),
                            "lock.shield")
                        StripeButton(L("Code ausblenden")) { code = "" }
                    }
                    Hairline()
                    if !g.fleetSaved {
                        if confirmRemoval {
                            Hint(
                                L(
                                    "Ohne die verschlüsselte Kopie und den Code lässt sich dieser Schlüssel nicht wiederherstellen. Der Eintrag im Auto bleibt bestehen."
                                ),
                                "exclamationmark.triangle", .orange)
                            StripeButton(L("Endgültig von diesem Gerät löschen")) { withUnlock(remove: true) }
                            StripeButton(L("Abbrechen")) { confirmRemoval = false }
                        } else {
                            StripeButton(L("Lokalen Schlüssel entfernen")) { confirmRemoval = true }
                        }
                    } else {
                        Hint(L("Zum Entfernen des Schlüssels zuerst lokal von Tesla abmelden."))
                    }
                }
            } else {
                Hint(
                    L(
                        "Auf dem ersten Gerät erstellst du ein Schlüsselpaar. Der private Teil liegt im Schlüsselbund. Auf deinem zweiten Gerät importierst du die verschlüsselte Kopie."
                    ),
                    "lock.shield")
                if let encrypted {
                    SecureField(L("Übertragungscode"), text: $input).entryStyle()
                    Primary(L("Schlüssel importieren"), "lock.open") { importTransfer(encrypted) }.disabled(
                        input.isEmpty)
                    StripeButton(L("Abbrechen")) {
                        self.encrypted = nil
                        input = ""
                        error = ""
                    }
                } else {
                    Primary(L("Schlüssel erstellen"), "key.fill") { create() }
                    Primary(L("Vom anderen Gerät importieren"), "square.and.arrow.down", quiet: true) {
                        loading = true
                    }
                }
            }
            if !error.isEmpty {
                Hint(error, "exclamationmark.triangle", .orange)
            } else if !progress.isEmpty {
                Hint(progress, "checkmark.circle", g.color)
            }
        }
        .disabled(waiting || g.setupRunning || g.waiting)
        .fileExporter(
            isPresented: $exporting, document: document, contentType: isPublic ? .zip : .data,
            defaultFilename: isPublic ? "VoltLane-Website.zip" : "VoltLane-Geraet.sfkey"
        ) { result in
            defer {
                document = TransferFile()
                transfer = nil
            }
            switch result {
            case .success:
                if isPublic {
                    progress = L("Website-Paket gesichert. Prüfe nach dem Hochladen beide Dateien.")
                } else if let transfer, phase != .background {
                    code = transfer.passcode
                    progress = L("Die verschlüsselte Datei wurde gesichert.")
                } else {
                    progress = L("Öffne den Export erneut, um einen neuen Code mit zugehöriger Datei zu erstellen.")
                }
            case .failure(let e):
                if (e as NSError).code != NSUserCancelledError {
                    error = L("Die Datei konnte nicht gesichert werden.")
                }
            }
        }
        .fileImporter(isPresented: $loading, allowedContentTypes: [.data]) { result in
            do {
                error = ""
                encrypted = try TransferFile.read(result.get())
            } catch {
                if (error as NSError).code != NSUserCancelledError {
                    self.error = L("Bitte die Datei VoltLane-Geraet.sfkey vom ersten Gerät auswählen.")
                }
            }
        }
        .onChange(of: phase) { _, value in if value == .background { clear() } }
        .onDisappear { clear() }
    }
    private func clear() {
        auth?.invalidate()
        auth = nil
        input = ""
        code = ""
        transfer = nil
        confirmRemoval = false
    }
    private func create() {
        do {
            let created = CommandIdentity()
            try created.install()
            g.signingID = created.fingerprint
            progress = L("Schlüssel erstellt.")
            error = ""
        } catch {
            self.error = g.message(error)
            g.signingID = CommandIdentity.localFingerprint()
        }
    }
    private func exportSite(_ key: String) {
        do {
            let identity = try CommandIdentity.load(expected: key)
            document = TransferFile(try PublicSite.make(publicKey: identity.publicPEM, page: PublicSite.page()))
            error = ""
            progress = ""
            isPublic = true
            exporting = true
        } catch { self.error = g.message(error) }
    }
    private func importTransfer(_ data: Data) {
        do {
            let (identity, client, domain, us, route) = try DeviceTransfer.open(data, passcode: input)
            try identity.install()
            g.signingID = identity.fingerprint
            if !g.fleetSaved && (!client.isEmpty || !domain.isEmpty) {
                g.rememberClient(client, domain, us)
                g.personalReturn = route ?? ""
                g.defaults.set(g.personalReturn, forKey: "sf.fleet.personalReturn.v1")
            }
            input = ""
            encrypted = nil
            error = ""
            progress = L("Schlüssel übernommen. Vergleiche den Fingerabdruck auf beiden Geräten.")
        } catch { self.error = g.message(error) }
    }
    private func withUnlock(remove: Bool) {
        guard !waiting, let expected = g.signingID, !g.networkBusy else { return }
        let context = LAContext()
        auth = context
        waiting = true
        code = ""
        error = ""
        progress = ""
        Task { @MainActor in
            defer {
                waiting = false
                auth = nil
            }
            do {
                guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: nil),
                    try await context.evaluatePolicy(
                        .deviceOwnerAuthentication,
                        localizedReason: remove
                            ? L("Lokalen Fahrzeugschlüssel löschen") : L("Fahrzeugschlüssel verschlüsselt übertragen")
                    ),
                    auth === context, g.foreground, g.signingID == expected
                else { throw SnowError(L("Gerätebestätigung fehlt.")) }
                let identity = try CommandIdentity.load(expected: expected)
                if remove {
                    guard !g.fleetSaved else { return }
                    try CommandIdentity.remove()
                    g.signingID = CommandIdentity.localFingerprint()
                    confirmRemoval = false
                    progress = L("Schlüssel auf diesem Gerät gelöscht.")
                } else {
                    let sealed = try DeviceTransfer.seal(
                        identity, client: g.storedClient, domain: g.storedDomain, us: g.regionUS,
                        personalReturn: g.personalReturn.isEmpty ? nil : g.personalReturn)
                    transfer = sealed
                    document = TransferFile(sealed.sealed)
                    isPublic = false
                    exporting = true
                }
            } catch { self.error = (error as? SnowError)?.message ?? L("Die Gerätebestätigung wurde abgebrochen.") }
        }
    }
}

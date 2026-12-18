import Foundation
import LocalAuthentication

@MainActor extension Garage {
    var hasPersonalLogin: Bool {
        setupInbox != nil || (PersonalSetup.allowsReturn(personalReturn) && SetupProgress.clientID(storedClient) != nil)
    }

    // Only the explicit, local setup launch creates a short-lived receiver.
    // Previously linked accounts are left alone, even if a setup file appears.
    func preparePersonalLogin() {
        guard setupInbox == nil, !fleetSaved, !defaults.bool(forKey: keyFor(.tesla)), overlay == nil else { return }
        do {
            guard let inbox = try SetupInbox.start() else { return }
            setupInbox = inbox
            setupPacket = nil
            authError = ""
            overlay = .direct
            setupWatcher = Task { [weak self] in
                while !Task.isCancelled {
                    guard self?.checkSetup() == true else { return }
                    do { try await Task.sleep(nanoseconds: 800_000_000) } catch { return }
                }
            }
        } catch { announce(L("Die Übertragung konnte nicht vorbereitet werden."), "lock.trianglebadge.exclamationmark") }
    }

    private func checkSetup() -> Bool {
        guard let inbox = setupInbox else { return false }
        if Date().timeIntervalSince(inbox.setup.created) >= PersonalSetup.lifetime {
            if waiting { cancelAuthentication() }
            if pendingFleet != nil { cancelFleetSelection() }
            if overlay == .cars || overlay == .direct { overlay = nil }
            finishSetup(.expired)
            announce(L("Die Übertragung ist abgelaufen. Starte die Einrichtung erneut."), "clock")
            return false
        }
        guard !setupArrived, foreground else { return true }
        do {
            if let response = try inbox.takeReply() {
                setupPacket = response
                setupArrived = true
                authError = ""
                inbox.phase(.ready)
                if overlay == nil { overlay = .direct }
            }
        } catch {
            // The paired device can still be writing the encrypted file.
            // Never accept an incomplete or unauthenticated payload.
            authError = L("Die Datei oder der Übertragungscode passt nicht.")
        }
        return true
    }

    func finishSetup(_ phase: SetupInbox.Phase) {
        setupWatcher?.cancel()
        setupWatcher = nil
        setupInbox?.phase(phase)
        setupInbox?.clean()
        setupPacket = nil
        setupArrived = false
        setupInbox = nil
    }
    func beginPersonalLogin(secret: String, commands: Bool, location: Bool, link: Bool, useBrowser: Bool = true) {
        guard hasPersonalLogin, !networkBusy, foreground, overlay == .direct else { return }
        let inbox = setupInbox
        let packet = setupPacket
        if inbox != nil && packet == nil { return }
        authError = ""
        waiting = true
        loginGeneration = UUID()
        let attempt = loginGeneration
        let report: (SignIn.Step) -> Void = { [weak self] step in
            guard let self, self.loginGeneration == attempt, self.waiting else { return }
            self.signInStep = step
            self.setupInbox?.phase(SetupInbox.Phase(rawValue: step.rawValue) ?? .login)
        }
        report(.device)
        shareMatchingReport = link
        authWork = Task {
            do {
                let client: String, oneTime: String, us: Bool, redirect: String
                let keyID: String?
                if let inbox, let packet {
                    let context = LAContext()
                    self.authContext = context
                    defer { if self.authContext === context { self.authContext = nil }; context.invalidate() }
                    guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: nil),
                        (try? await context.evaluatePolicy(
                            .deviceOwnerAuthentication, localizedReason: L("Tesla-Zugang auf diesem Gerät einrichten")
                        )) == true, authContext === context, overlay == .direct, attempt == loginGeneration, !Task.isCancelled
                    else { throw SnowError(L("Die Gerätebestätigung wurde abgebrochen.")) }
                    let data = try inbox.setup.open(packet)
                    client = data.client
                    oneTime = data.secret
                    us = data.region == "na"
                    redirect = data.redirect
                    keyID = inbox.setup.expected
                } else {
                    client = storedClient
                    oneTime = secret
                    us = regionUS
                    redirect = personalReturn
                    keyID = signingID
                }
                try FleetEnrollment.validateClient(client, oneTime)
                if commands && keyID == nil { throw SnowError(L("Richte zuerst den Fahrzeugschlüssel ein.")) }
                guard attempt == loginGeneration, !Task.isCancelled else { return }
                let session = try await signIn.tesla(
                    client: client, partner: "", secret: oneTime, us: us, location: location, commands: commands,
                    keyID: keyID, personalReturn: redirect, useBrowser: useBrowser, report: report)
                guard attempt == loginGeneration, !Task.isCancelled else { return }
                report(.vehicles)
                let choices = try await Fleet.vehicles(session)
                guard attempt == loginGeneration, !Task.isCancelled else { return }
                pendingFleet = session
                cars = choices
                waiting = false
                authWork = nil
                inbox?.phase(.choose)
                if choices.count == 1, let car = choices.first {
                    chooseFleet(car)
                } else {
                    overlay = .cars
                }
            } catch {
                guard attempt == loginGeneration, !Task.isCancelled else { return }
                authWork = nil
                inbox?.phase(SetupInbox.Phase(rawValue: signInStep.rawValue + "Retry") ?? .retry)
                authError = message(error)
                waiting = false
            }
        }
    }

    func acceptVehicleKey(_ token: SessionToken) throws {
        guard token.personalReturn != nil, token.scopeCommands == true, let inbox = setupInbox else { return }
        guard let bytes = setupPacket, token.keyFingerprint == inbox.setup.expected else {
            throw SnowError(L("Der passende Fahrzeugschlüssel fehlt auf diesem Gerät."))
        }
        let payload = try inbox.setup.open(bytes)
        guard token.clientID == payload.client, token.personalReturn == payload.redirect else {
            throw SnowError(L("Die Datei oder der Übertragungscode passt nicht."))
        }
        let matching = try CommandIdentity(raw: payload.key)
        try matching.adoptRegisteredKey()
        signingID = matching.fingerprint
    }
}

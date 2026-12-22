import Foundation

@MainActor extension Garage {
    func keyFor(_ p: Provider) -> String { "store." + p.rawValue }
    func save(_ token: SessionToken) {
        let p = token.provider
        credentials[p.rawValue] = token
        if p == .tesla { fleetSaved = true }
        do {
            try Vault.put(token, account: keyFor(p))
            defaults.set(true, forKey: keyFor(p))
        } catch {
            #if !os(macOS)
            defaults.removeObject(forKey: keyFor(p))
            #endif
            announce(message(error), "exclamationmark.triangle")
        }
    }
    func forget(_ p: Provider) {
        overlay = nil
        if p == .reportOnly {
            nataEnabled = false
            defaults.removeObject(forKey: "sf.nata")
            privateReport = nil
            readBusy = false
            lastReadTrigger = .distantPast
            if !isDemo {
                vehicle.localReport = nil
                vehicle.reportChecked = nil
            }
            let deleted = Vault.delete("last.Report")
            reportsHint = ""
            clearReportCookies()
            if vehicle.source == .reportOnly {
                enter(fleetSaved ? .tesla : .demo, page: .connections)
            }
            announce(
                deleted
                    ? L("Lokale Berichtssitzung entfernt.")
                    : L("Die letzte Kopie konnte im Schlüsselbund nicht entfernt werden."))
            return
        }
        _ = credentials.removeValue(forKey: p.rawValue)
        if p == .tesla {
            resetRefresh()
            fleetSaved = false
            shareMatchingReport = false
            cars = []
        }
        defaults.removeObject(forKey: keyFor(p))
        let removed = Vault.delete(keyFor(p))
        if p == vehicle.source {
            enter(fleetSaved ? .tesla : nataEnabled ? .reportOnly : .demo, page: .connections)
        }
        if !removed {
            announce(L("Der Schlüsselbund konnte nicht bereinigt werden. Bitte widerrufe die Sitzung im Konto."))
            return
        }
        announce(L("Auf diesem Gerät abgemeldet. Die App-Freigabe verwaltest du bei Tesla."))
    }
    func cancelAuthentication() {
        loginGeneration = UUID()
        authWork?.cancel()
        authWork = nil
        signIn.cancel()
        if waiting && setupInbox != nil {
            authContext?.invalidate()
            authContext = nil
            setupInbox?.phase(.ready)
        }
        waiting = false
    }
    func loginFleet(client: String, partner: String, secret: String, us: Bool, location: Bool, commands: Bool) {
        guard !waiting, !inFlight, !connecting, !setupRunning else { return }
        authError = ""
        waiting = true
        loginGeneration = UUID()
        let g = loginGeneration
        authWork = Task {
            do {
                if commands && signingID == nil { throw SnowError(L("Richte zuerst den Fahrzeugschlüssel ein.")) }
                try await FleetEnrollment.checkSite(domain: partner, expected: commands ? signingID : nil)
                guard g == loginGeneration, !Task.isCancelled else { return }
                let session = try await signIn.tesla(
                    client: client, partner: partner, secret: secret, us: us, location: location, commands: commands,
                    keyID: signingID)
                guard g == loginGeneration, !Task.isCancelled else { return }
                let options = try await Fleet.vehicles(session)
                guard g == loginGeneration, !Task.isCancelled else { return }
                pendingFleet = session
                cars = options
                waiting = false
                overlay = .cars
            } catch {
                guard g == loginGeneration else { return }
                authError = message(error)
                waiting = false
            }
        }
    }
    func chooseFleet(_ car: CarChoice) {
        guard cars.contains(car), var token = pendingFleet ?? credentials[Provider.tesla.rawValue] else { return }
        do { try acceptVehicleKey(token) } catch {
            pendingFleet = nil
            cars = []
            authError = message(error)
            setupInbox?.phase(.retry)
            overlay = .direct
            return
        }
        pendingFleet = nil
        token.select(car.vin)
        if !cachePlan.matches(token) { resetRefresh() }
        token.selectionName = car.name
        personalReturn = token.personalReturn ?? ""
        defaults.set(personalReturn, forKey: "sf.fleet.personalReturn.v1")
        rememberClient(token.clientID, token.domain ?? "", token.region == Transport.usa)
        save(token)
        enter(.tesla, page: .connections)
        vehicle.carName = car.name
        vehicle.carID = car.vin
        if car.status == "asleep" { showSleeping(token, checked: car.checked) }
        if token.personalReturn != nil {
            let persisted = defaults.bool(forKey: keyFor(.tesla))
            finishSetup(persisted ? .connected : .sessionOnly)
            connectMatchingReport()
            if persisted { announce(L("Tesla ist auf diesem Gerät verbunden."), "checkmark.circle") }
        } else if readyForSigning {
            announce(L("Auto ausgewählt. Kopple den Schlüssel oder prüfe den Fahrzeugstatus."), "key")
        }
    }
    func cancelFleetSelection() {
        if pendingFleet != nil {
            pendingFleet = nil
            cars = []
        }
    }
    func switchFleet() {
        guard let session = credentials[Provider.tesla.rawValue], !connecting, !waiting, !inFlight else { return }
        if !cars.isEmpty && Date().timeIntervalSince(cars[0].checked) < 60 {
            overlay = .cars
            return
        }
        loginGeneration = UUID()
        let g = loginGeneration
        waiting = true
        authWork = Task {
            do {
                let next = try await Transport.renewed(session)
                guard g == loginGeneration else { return }
                if next != session { save(next) }
                let options = try await Fleet.vehicles(next)
                guard g == loginGeneration else { return }
                cars = options
                waiting = false
                overlay = .cars
            } catch {
                guard g == loginGeneration else { return }
                waiting = false
                authError = message(error)
            }
        }
    }
    func configureReportReader() {
        reports.onProfilePage = { [weak self] in
            guard let self, self.overlay == .nata, self.foreground, !self.readBusy else { return }
            self.readPrivate(login: true)
        }
        reports.onSuccess = { [weak self] report, profile in
            guard let self else { return }
            let signingIn = self.overlay == .nata && self.pendingProfile == profile
            let keepLink = self.pendingProfile == nil && self.privateReport?.profile == profile
            let item = StoredReport(
                data: report, checked: Date(), profile: profile, link: keepLink ? self.privateReport?.link : nil)
            self.privateReport = item
            self.nataEnabled = true
            self.defaults.set(true, forKey: "sf.nata")
            self.defaults.removeObject(forKey: "sf.reportLoginPending")
            self.readBusy = false
            self.connectMatchingReport()
            self.reportsHint = ""
            self.loginHint = L("Fahrbericht geprüft.")
            self.lastReadTrigger = Date()
            if signingIn {
                self.reports.endLogin()
                self.pendingProfile = nil
                self.overlay = nil
                if self.isDemo || self.welcome {
                    self.enter(.reportOnly, page: .journeys)
                } else {
                    self.go(self.isFleet ? .connections : .journeys)
                }
            }
            self.addDirectReport()
            if signingIn {
                self.announce(
                    self.isFleet
                        ? L("Not a Tesla App ist verbunden. Prüfe, ob beide Konten dasselbe Auto zeigen.")
                        : L("Not a Tesla App ist verbunden. Dein Fahrbericht ist aktuell."), "checkmark.circle.fill")
            }
            #if !LOCAL_VERIFICATION
            do { try Vault.put(item, account: "last.Report") } catch {
                self.reportsHint = L("Der Bericht konnte nicht im Schlüsselbund gesichert werden.")
            }
            #endif
        }
        reports.onError = { [weak self] text, _ in
            self?.readBusy = false
            self?.reportsHint = text
            self?.loginHint = text
        }
        reports.onLogin = { [weak self] text in self?.loginHint = text }
    }
    func connectMatchingReport() {
        guard shareMatchingReport, isFleet, !readBusy else { return }
        shareMatchingReport = false
        if privateReport?.link == nil && canLinkReport { linkReport(true) }
    }
    func addDirectReport() {
        guard !isDemo else { return }
        vehicle.localReport = nil
        vehicle.reportChecked = nil
        guard nataEnabled, let privateReport, privateReport.profile?.valid == true else { return }
        if isFleet {
            guard let target = reportTarget, privateReport.link == target else { return }
        }
        vehicle.localReport = privateReport.data
        vehicle.reportChecked = privateReport.checked
        if vehicle.source == .reportOnly {
            vehicle.connected = true
            vehicle.lastContact = privateReport.checked
        }
    }
    func clearReportCookies() {
        guard !cleaningReport else { return }
        cleaningReport = true
        defaults.set(true, forKey: "sf.reportLoginPending")
        Task {
            await reports.forget()
            defaults.removeObject(forKey: "sf.reportLoginPending")
            cleaningReport = false
        }
    }
    func startReportLogin() {
        guard !readBusy else { return }
        guard !cleaningReport else {
            announce(L("Die vorherige Sitzung wird gerade entfernt. Bitte gleich erneut versuchen."))
            return
        }
        pendingProfile = nil
        reportsHint = ""
        loginHint = ""
        overlay = .nata
    }
    func openReportProfile(_ profile: ReportProfile) {
        guard profile.valid, !readBusy, !cleaningReport, overlay == .nata else { return }
        if !nataEnabled { defaults.set(true, forKey: "sf.reportLoginPending") }
        reportsHint = ""
        pendingProfile = profile
        reports.beginLogin(profile)
    }
    func endReportLogin() {
        if readBusy {
            reports.stop()
            readBusy = false
        }
        reports.endLogin()
        let attempted = pendingProfile != nil || defaults.bool(forKey: "sf.reportLoginPending")
        pendingProfile = nil
        if !nataEnabled && attempted { clearReportCookies() }
    }
    func readPrivate(login: Bool = false, manual: Bool = false) {
        guard !reports.busy, login || (nataEnabled && !reports.needsLogin) else { return }
        guard let profile = login ? pendingProfile : privateReport?.profile, profile.valid else {
            reportsHint = L("Bitte das Fahrzeugprofil überprüfen.")
            return
        }
        if login { reportsHint = "" }
        reports.read(profile: profile, fromLogin: login, force: login && manual)
        readBusy = reports.busy
        if readBusy {
            lastReadTrigger = Date()
        } else if manual, !login, let next = reports.nextRead {
            announce(L("Nächster Abruf ab ") + timeLabel(next) + ".")
        }
    }
}

import Foundation

extension FirmwareReading {
    /// Download progress may cycle through 100% multiple times. Only the
    /// separate offer state, bound to a concrete version, can open review.
    var installOffer: String? {
        guard phase == .available, let offered, offered != installed else { return nil }
        return offered
    }
    var headline: String {
        installOffer != nil ? L("Installation angeboten") : phase.title
    }
}

extension Telemetry {
    /// The driver gate and signed command encoder both call this. No
    /// restoration, read-only BLE projection, cached data, report or demo
    /// can authorize an update. Tesla has the final say on eligibility.
    func verifyInstallOffer(_ version:String, at now:Date) throws {
        func recent(_ stamp:Date?) -> Bool {
            guard let stamp else { return false }
            return (-3..<35).contains(now.timeIntervalSince(stamp))
        }
        guard source == .tesla, connected, signedControl, !snapshotOnly, !afterSubmission,
              !carID.isEmpty, !owner.isEmpty, flag(.online) == true, deviceIDs[.online] == carID,
              recent(lastContact), recent(capturedAt), recent(self[.software]?.updated),
              let update = FirmwareReading(self,now:now), update.installOffer == version,
              versionString(version,firmware:true) == version, let installed = update.installed,
              version.compare(installed,options:.numeric) == .orderedDescending else {
            throw SnowError(L("Tesla hat kein aktuelles Installationsangebot bestätigt."))
        }
        guard recent(parkedAt), !driving, motionEvidence?.moving == false else {
            throw SnowError(L("Das Auto muss nachweislich in P stehen. Bitte live aktualisieren."))
        }
        guard deviceIDs[.keeper] == carID, recent(self[.keeper]?.updated), text(.keeper) == "off" else {
            throw SnowError(L("Klima halten, Hund und Camp müssen nachweislich aus sein. Prüfe das Auto."))
        }
    }
}

struct InstallationAttempt: Equatable {
    let binding:String
    let version:String
    let date:Date
    var uncertain = true
}

@MainActor extension Garage {
    var installCandidate: String? {
        guard currentPulse, let r = firmwarePulse.latest, let version = r.installOffer,
              Date().timeIntervalSince(r.time) < 86400, !nearDriving, !vehicle.driving else { return nil }
        if let attempt = installAttempt, attempt.binding == cachePlan.binding,
           attempt.version == version && (r.time <= attempt.date || Date().timeIntervalSince(attempt.date) < 120) {
            return nil
        }
        return version
    }
    func recordInstallSubmission(_ ticket:Ticket) {
        guard case .installFirmware(let version) = ticket.request, currentPulse else { return }
        installAttempt = .init(binding:cachePlan.binding,version:version,date:Date())
    }
    func reviewStillValid(_ t:Ticket) throws {
        guard case .installFirmware(let version) = t.request else { return }
        guard page == .software, foreground, currentPulse, installCandidate == version,
              !nearDriving, t.radioLink == nil, !vehicle.snapshotOnly,
              (0..<35).contains(Date().timeIntervalSince(t.prepared)) else {
            throw SnowError(L("Status oder Verbindung geändert. Bitte nochmals prüfen."))
        }
        if nearLive, let keeper = visibleCar.text(.keeper), keeper != "off" {
            throw SnowError(L("Klima halten, Hund und Camp müssen nachweislich aus sein. Prüfe das Auto."))
        }
    }
}

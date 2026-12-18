import SwiftUI

/// The status above the car is the single entry point for a healthy link.
/// Tapping opens the source, long pressing exposes the existing read options.
struct SourceLink: View {
    @EnvironmentObject var g: Garage
    var setup = false
    private var name: String { setup && g.isDemo && !g.loginsActive ? L("Demo · Einrichten") : g.linkTitle }
    private var label: String {
        if g.nearLive {
            return "Bluetooth · " + (g.localGuard == nil ? L("Live") : L("Live · Steuern")) + L(" · Verbindungen")
        }
        if g.isDemo && setup && !g.loginsActive { return name }
        return name + L(" · Verbindungen")
    }
    private var tint: Color {
        if g.isDemo { return .orange }
        if g.nearLive { return .mintLight }
        if g.isFleet && g.vehicle.isFresh && !g.vehicle.recentSleep { return g.color }
        return .textSoft
    }
    var body: some View {
        let control = g.isFleet && !g.nearLive && g.canUsePanel && g.inlineConnection == false
        Button { g.go(.connections) } label: {
            StatusChip(name:name,color:tint,icon:g.nearLive && g.localGuard != nil ? "key.fill":nil)
                .frame(minHeight:40).contentShape(Rectangle())
        }.buttonStyle(SpringPress()).help(L("Verbindungen")).accessibilityLabel(label)
            .accessibilityValue(control ? g.cadenceText : "")
            .accessibilityIdentifier(g.nearLive ? "nearby.live" : control ? "control.ready" : "source.open")
            .contextMenu {
                if g.isFleet {
                    ReadOptions().disabled(g.networkBusy)
                }
            }
    }
}

@MainActor extension Garage {
    /// Keep actionable warnings, wake, setup and pending results in context.
    var inlineConnection: Bool {
        guard isFleet && [.overview,.climate,.control,.energy,.safety,.media].contains(page) else { return false }
        if inFlight || connecting || vehicle.afterSubmission { return true }
        if nearLive { return false }
        if vehicle.partialLive || !vehicle.connected || vehicle.recentSleep || reportedOffline { return true }
        if cachePlan.cadence != .manual && restingForSleep(at:lastClock) { return true }
        #if os(iOS) && !LOCAL_VERIFICATION
        if page == .overview && statusOptions.nearby == true &&
           [.interrupted,.stale,.denied,.unpaired,.inactiveKey,.unavailableKey].contains(nearbyPhase) { return true }
        #endif
        return !canUsePanel
    }
}

private struct ReadOptions: View {
    @EnvironmentObject var g: Garage
    var body: some View {
        #if os(iOS) && !LOCAL_VERIFICATION
        if g.nearLive {
            Button {
                g.nearby.refreshLocal()
            } label: {
                Label(L("Über Bluetooth aktualisieren"), systemImage: "antenna.radiowaves.left.and.right")
            }.accessibilityIdentifier("nearby.refresh")
            Divider()
        }
        #endif
        Button {
            g.fetch(.live)
        } label: {
            Label((g.nearLive ? "Tesla · " : "") + L("Live-Daten abrufen"), systemImage: "arrow.clockwise")
        }
        Button {
            g.fetch(.cached)
        } label: {
            Label(L("Tesla-Speicher laden"), systemImage: "clock.arrow.circlepath")
        }
        Button {
            g.fetch(.status)
        } label: {
            Label((g.nearLive ? "Tesla · " : "") + L("Fahrzeugstatus prüfen"), systemImage: "moon.zzz")
        }
        Divider()
        Button {
            g.go(.connections)
        } label: {
            Label(L("Verbindungen"), systemImage: "link")
        }
    }
}

struct FetchLine: View {
    @EnvironmentObject var g: Garage
    var showControl: Bool { [.overview, .climate, .energy, .control, .media, .safety].contains(g.page) }
    var body: some View {
        let v = g.vehicle
        VStack(alignment: .leading, spacing: 4) {
            if g.inFlight || g.connecting {
                HStack(spacing: 10) {
                    ProgressView().controlSize(.small)
                    Hint(g.inFlight ? L("Warte auf Rückmeldung vom Auto …") : g.status)
                }.frame(minHeight: 40)
            } else {
                if !g.nearLive && g.cachePlan.cadence != .manual && g.restingForSleep(at: g.lastClock) {
                    Button { g.resumeLive() } label: {
                        Label(L("Live pausiert · Fortsetzen"), systemImage: "moon.zzz")
                            .font(.sf(13, .medium)).foregroundStyle(g.color)
                            .frame(minHeight: 40).contentShape(Rectangle())
                    }.accessibilityIdentifier("fleet.continueLive")
                }
                if !g.nearLive && v.partialLive {
                    Hint(L("Tesla hat nur einen Teil der Live-Daten geliefert."), "exclamationmark.triangle", .orange)
                } else if (!g.nearLive && !v.connected) || v.afterSubmission {
                    Hint(
                        g.status.isEmpty ? L("Wähle einen Abruf für dein Auto.") : g.status,
                        v.afterSubmission ? "arrow.clockwise.circle" : "info.circle",
                        v.afterSubmission ? .orange : .textSoft)
                    if g.page != .overview, let t = v[.battery]?.updated, t != .distantPast {
                        Hint(
                            (v.storedAt == nil ? L("Batteriestand vom ") : L("Lokale Kopie vom "))
                                + timeLabel(t, includeDate: true), "clock")
                    }
                }
                HStack(spacing: 10) {
                    Menu {
                        ReadOptions()
                    } label: {
                        HStack(spacing: 7) {
                            Image(systemName: g.nearLive ? "antenna.radiowaves.left.and.right" : g.reportedOffline ? "wifi.slash" : v.recentSleep ? "moon.zzz" : "arrow.clockwise")
                            Text(refreshTitle).lineLimit(1).minimumScaleFactor(0.75)
                            Image(systemName: "chevron.down").font(.sf(10, .semibold))
                        }.font(.sf(14, .semibold)).foregroundStyle(g.color)
                            .frame(minHeight: 42).contentShape(Rectangle())
                    }
                    .menuStyle(.borderlessButton).menuIndicator(.hidden)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityLabel(L("Fahrzeugdaten abrufen, ") + refreshTitle)
                    .help(L("Live-Daten, gespeicherten Stand oder Fahrzeugstatus abrufen"))
                    Spacer(minLength: 0)
                    if showControl {
                        if g.nearLive {
                            Button { g.go(.connections) } label: {
                                Label(g.localGuard != nil ? L("Live · Steuern") : L("Live"),
                                      systemImage: g.localGuard != nil ? "key.fill" : "waveform").font(.sf(13,.semibold))
                                    .lineLimit(1).minimumScaleFactor(0.75)
                                    .foregroundStyle(.green).frame(minHeight: 44).contentShape(Rectangle())
                            }.buttonStyle(.plain).accessibilityIdentifier("nearby.live")
                        } else if g.canUsePanel {
                            HStack(spacing: 5) {
                                if g.automaticRead { ProgressView().controlSize(.small) }
                                else { Image(systemName: "checkmark.circle.fill") }
                                Text(g.cadenceText)
                            }.font(.sf(13, .semibold)).foregroundStyle(g.color)
                                .lineLimit(1).minimumScaleFactor(0.82)
                                .accessibilityIdentifier("control.ready")
                        } else if !g.readyForSigning {
                            StripeButton(L("Einrichten")) { g.go(.connections) }
                        } else {
                            Button {
                                g.beginPreparation()
                            } label: {
                                Label(v.recentSleep || g.reportedOffline ? g.wakeLabel : L("Aktualisieren"),
                                      systemImage: v.recentSleep || g.reportedOffline ? "power" : "bolt.horizontal.circle")
                                    .font(.sf(14, .semibold)).foregroundStyle(g.color)
                                    .lineLimit(1).minimumScaleFactor(0.82)
                                    .padding(.horizontal, 12).frame(minHeight: 43)
                                    .background(g.color.opacity(0.11), in: Capsule())
                            }.accessibilityIdentifier("control.connect")
                        }
                    }
                }.disabled(g.networkBusy)
                #if os(iOS) && !LOCAL_VERIFICATION
                if g.page == .overview && g.isFleet && g.statusOptions.nearby == true && !g.nearLive,
                   ![.scanning,.connecting,.notFound,.resting,.checking,.off].contains(g.nearbyPhase) {
                    Button { g.go(.connections) } label: {
                        HStack(spacing: 7) {
                            Image(systemName: "antenna.radiowaves.left.and.right")
                            Text("Bluetooth · " + (g.nearbyPhase == .streaming ? NearbyPhase.stale : g.nearbyPhase).title)
                                .lineLimit(2).fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 0)
                            Image(systemName: "chevron.right").font(.sf(11, .semibold))
                        }
                        .font(.sf(13, .medium)).foregroundStyle(Color.textSoft)
                        .frame(minHeight: 40).contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityIdentifier("nearby.source")
                }
                #endif
            }
        }
    }
    private var refreshTitle: String {
        let v = g.vehicle
        if g.nearLive, let stamp = g.nearbyReadings.latest {
            return "Bluetooth · " + stamp.formatted(.dateTime.locale(g.language.locale).hour().minute().second())
        }
        if g.reportedOffline, let stamp = g.offlineObservation?.checked {
            return L("Offline") + " · " + timeLabel(stamp)
        }
        if !v.connected || v.afterSubmission { return L("Daten abrufen") }
        if v.recentSleep { return L("Ruhemodus") }
        let paused = g.cachePlan.cadence != .manual && g.restingForSleep(at:g.lastClock)
        if v.partialLive && !paused { return L("Teilweise live") }
        if let t = v[.battery]?.updated, t != .distantPast {
            let source = g.statusOptions.nearby == true ? "Tesla" : L("Live")
            return (v.isFresh && !paused ? source : v.snapshotOnly ? L("Speicher") : L("Stand")) + " · " + timeLabel(t)
        }
        return L("Daten abrufen")
    }
}

struct TeslaConnection: View {
    @EnvironmentObject var g: Garage
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Subhead("Tesla", g.fleetSaved ? L("Verbunden") : L("Fleet API"))
            if let token = g.fleetToken {
                if g.isFleet {
                    Text(g.vehicleTitle)
                        .font(.sf(20, .medium)).lineLimit(2)
                    if Fleet.validVIN(token.vin) {
                        Label(Fleet.shortVIN(token.vin), systemImage: "number")
                            .font(.sf(13, .medium)).foregroundStyle(Color.textSoft)
                            .monospacedDigit().privacySensitive()
                            .accessibilityIdentifier("account.vehicleSuffix")
                    }
                    if !Fleet.supportsKey(token.vin) {
                        Hint(
                            L(
                                "Dieses Modell unterstützt hier nur den Datenabruf. Der virtuelle Schlüssel ist nicht verfügbar."
                            ))
                    } else if g.readyForSigning {
                        if g.controlEnabled && g.canUsePanel && !g.vehicle.partialLive {
                            LineItem("car.side.lock", L("Türen & Zugang"), detail: L("Steuerung erlaubt"), accent: true)
                            {
                                g.go(.control)
                            }
                        } else {
                            Eyebrow(token.personalReturn != nil ? L("Fahrzeugschlüssel") : L("Schlüssel koppeln"), g.color)
                        }
                        if !g.canArmControl && !g.reportedOffline,
                            let url = FleetEnrollment.pairingURL(domain: token.domain ?? "", vin: token.vin)
                        {
                            #if os(iOS)
                            Link(destination: url) {
                                Label(L("In der Tesla-App koppeln"), systemImage: "key")
                                    .font(.sf(15, .semibold)).foregroundStyle(g.color)
                                    .frame(maxWidth: .infinity, minHeight: 48)
                                    .background(g.color.opacity(0.10), in: Capsule())
                            }
                            #else
                            Hint(
                                L(
                                    "Öffne diesen Link einmal auf dem iPhone mit der Tesla-App und bestätige den Schlüssel für deinen Tesla."
                                )
                            )
                            Text(url.absoluteString).font(.sf(13, .medium)).foregroundStyle(g.color).textSelection(
                                .enabled
                            ).fixedSize(horizontal: false, vertical: true)
                            #endif
                        }
                        if g.canUsePanel && !g.vehicle.partialLive {
                            if g.controlEnabled && g.vehicle.admin {
                                SwitchLine(
                                    L("Erweiterter Zugang"), $g.extraControls,
                                    L(
                                        "Für HomeLink oder schlüsselloses Fahren, falls verfügbar. Bestätigung am Gerät und Prüfwort erforderlich."
                                    )
                                )
                            }
                        } else if !g.nearLive && (g.vehicle.recentSleep || g.reportedOffline) {
                            Primary(g.reportedOffline ? L("Weckversuch") : L("Auto aufwecken"), "power") {
                                g.beginPreparation()
                            }.accessibilityIdentifier("account.connectCar")
                        }
                    } else {
                        Hint(
                            L(
                                "Diese Verbindung zeigt Daten an. Für die Steuerung benötigst du die Freigabe und den passenden Fahrzeugschlüssel."
                            ),
                            "key")
                    }
                    Hairline()
                    Hint(
                        token.location
                            ? L("Der Live-Abruf fragt den Standort ab. Dies ist im Auto sichtbar.")
                            : L("Der Live-Abruf fragt keine Standortdaten an."))
                    Primary(L("Live-Daten abrufen"), "arrow.clockwise", working: g.connecting) { g.fetch(.live) }
                    Primary(L("Tesla-Speicher laden"), "clock.arrow.circlepath", quiet: true) { g.fetch(.cached) }
                    StripeButton(L("Fahrzeugstatus prüfen")) { g.fetch(.status) }
                        .accessibilityIdentifier("account.statusOnly")
                    Hint(
                        L(
                            "Der Speicherabruf weckt dein Auto nicht. Der Status zeigt, ob es schläft. Tesla kann Gebühren für Abrufe und Befehle berechnen."
                        )
                    )
                    Hairline()
                    StorageRefreshPanel()
                    StripeButton(L("Fahrzeug wechseln")) { g.switchFleet() }
                } else {
                    Primary(L("Zu meinem Tesla"), "car.side") { g.enter(.tesla) }
                }
                StripeButton(L("Tesla lokal abmelden")) { g.overlay = .forget(.tesla) }
            } else {
                Hint(
                    L(
                        "Für Live-Daten, Klima und Laden brauchst du eine eigene Tesla Fleet-App und eine HTTPS-Domain."
                    )
                )
            }
            Primary(
                g.setupButton, "person.crop.circle",
                quiet: g.fleetSaved
            ) {
                g.beginSetup()
            }
            LineItem(
                "key", L("Fahrzeugschlüssel"),
                detail: g.signingID == nil
                    ? L("Erstellen oder importieren") : L("Website-Dateien und Geräteübertragung")
            ) { g.overlay = .keys }
        }.disabled(g.networkBusy)
    }
}

private struct StorageRefreshPanel: View {
    @EnvironmentObject private var g: Garage

    var body: some View {
        let plan = g.cachePlan
        VStack(alignment: .leading, spacing: 10) {
            Text(L("Live, wenn online")).font(.sf(16, .semibold))
            Choices(labels: LiveCadence.allCases.map(\.label),
                selected: LiveCadence.allCases.firstIndex(of: plan.cadence) ?? 0) { n in
                g.selectLive(LiveCadence.allCases[n])
            }.accessibilityElement(children: .contain)
                .accessibilityLabel(L("Live, wenn online"))
                .accessibilityIdentifier("fleet.liveCadence")
            Hint(L("Nur in der aktiven App. Tesla kann Gebühren berechnen. Live-Abrufe können das Einschlafen verzögern."))
            if plan.cadence != .manual {
                Hint(L("Live pausiert nach einer Minute ohne Fahrzeugbefehl. Scrollen und Tabwechsel verlängern die Minute nicht."), "moon.zzz")
                if let t = plan.liveSuccess {
                    row("waveform.path.ecg", L("Zuletzt live"), timeLabel(t, includeDate: true))
                }
            }
            Hint(L("Nach einem Befehl prüft VoltLane den Zustand sofort. Aufwecken nur mit deiner Bestätigung."), "checkmark.circle")
            Hairline()
            SwitchLine(
                L("Tesla-Speicher automatisch prüfen"),
                Binding(get: { g.cachePlan.enabled }, set: { g.toggleCache($0) }),
                L("Alle 5 Minuten, wenn Live pausiert. Dein Auto bleibt ungestört. Tesla kann pro Gerät Gebühren berechnen.")
            )
            .accessibilityIdentifier("fleet.autoCache")
            if let error = plan.failure {
                Hint(error.hint, "exclamationmark.triangle", .orange)
            }
            if plan.enabled {
                if let checked = plan.lastSuccess {
                    row("clock.arrow.circlepath", L("Speicher geprüft"), timeLabel(checked))
                }
                if let battery = g.vehicle[.battery], g.vehicle.battery != nil, battery.updated > .distantPast {
                    row("battery.75percent", L("Akkustand von"), timeLabel(battery.updated))
                }
                if g.connecting {
                    Hint(g.status, "arrow.clockwise")
                } else if g.liveWindow(at: g.lastClock) && g.nextPresenceCheck <= g.lastClock {
                    row("waveform.path.ecg", L("Live, wenn online"), plan.cadence.label)
                } else if !g.canCheckCache {
                    Hint(L("Automatik pausiert"), "pause.circle")
                } else if plan.nextCheck > g.lastClock {
                    row("arrow.triangle.2.circlepath", L("Nächste Prüfung"), timeLabel(plan.nextCheck))
                }
            }
        }
        .padding(.bottom, 4)
    }
    private func row(_ icon: String, _ label: String, _ value: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon).frame(width: 19).foregroundStyle(g.color)
            Text(label).foregroundStyle(Color.textSoft)
            Spacer(minLength: 4)
            Text(value).monospacedDigit().multilineTextAlignment(.trailing)
        }.font(.sf(13, .medium)).accessibilityElement(children: .combine)
    }
}

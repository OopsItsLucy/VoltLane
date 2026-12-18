import SwiftUI

extension FirmwareReading {
    var symbol: String {
        switch phase {
        case .wifi: return "wifi"
        case .scheduled: return "calendar.badge.clock"
        case .installing: return "gearshape.2"
        case .installed, .clear: return "checkmark.circle.fill"
        case .unknown: return "clock"
        default: return "arrow.down.circle.fill"
        }
    }
    var datedSource: String {
        (cached ? L("Speicher") : L("Stand")) + " " + timeLabel(time,includeDate:!Calendar.current.isDateInToday(time))
    }
    var subtitle: String {
        var parts = [String]()
        if let version { parts.append(version) }
        if let percent { parts.append("\(percent)%") }
        parts.append(datedSource)
        return parts.joined(separator:"  ·  ")
    }
}

struct ReleaseGauge: View {
    @EnvironmentObject var g: Garage
    @Environment(\.accessibilityReduceMotion) private var reduced
    let reading: FirmwareReading
    var expanded = false
    var body: some View {
        let tint = g.look.accent == "F1F4FA" ? Color.mintLight : g.color
        let diameter: CGFloat = expanded ? 76 : 30
        ZStack {
            if let p = reading.percent {
                let width: CGFloat = expanded ? 5 : 2.5
                Circle().stroke(tint.opacity(0.17),lineWidth:width)
                Circle().trim(from:0,to:CGFloat(max(0,min(100,p)))/100)
                    .stroke(tint,style:StrokeStyle(lineWidth:width,lineCap:.round))
                    .rotationEffect(.degrees(-90))
                    .animation(reduced || g.look.reduce ? nil : .easeInOut(duration:0.35),value:p)
                if expanded {
                    Text("\(p)%").font(.numerals(18,.semibold)).foregroundStyle(Color.primary)
                } else {
                    Image(systemName:reading.phase == .installing ? "gearshape" : "arrow.down")
                        .font(.sf(13,.bold))
                }
            } else {
                Circle().fill(tint.opacity(0.1))
                Image(systemName:reading.installOffer != nil ? "checkmark.shield" : reading.symbol)
                    .font(.sf(expanded ? 33:17,.medium))
            }
        }.foregroundStyle(tint).frame(width:diameter,height:diameter)
            .accessibilityHidden(!expanded || reading.percent == nil)
    }
}

struct ReleaseRibbon: View {
    @EnvironmentObject var g: Garage
    let reading: FirmwareReading
    var body: some View {
        HStack(spacing:0) {
            Button { g.go(.software) } label: {
                HStack(spacing:12) {
                    ReleaseGauge(reading:reading)
                    VStack(alignment:.leading,spacing:4) {
                        Text(reading.headline).font(.sf(15,.semibold)).tracking(-0.2)
                        Text(reading.subtitle).font(.sf(12,.medium)).monospacedDigit().foregroundStyle(Color.textSoft)
                    }.lineLimit(1).minimumScaleFactor(0.75)
                    Spacer(minLength:2)
                    Image(systemName:"chevron.right").font(.sf(11,.semibold)).foregroundStyle(Color.textSoft)
                }.frame(minHeight:56).contentShape(Rectangle())
            }.accessibilityIdentifier("release.open")
            Button { g.dismissRelease() } label: {
                Image(systemName:"xmark").font(.sf(12,.semibold)).foregroundStyle(Color.textSoft)
                    .frame(width:44,height:44).contentShape(Rectangle())
            }.accessibilityLabel(L("Update-Hinweis ausblenden")).accessibilityIdentifier("release.hide")
        }
        .padding(.leading,14).padding(.vertical,4)
        .background {
            RoundedRectangle(cornerRadius:20,style:.continuous).fill(
                LinearGradient(colors:[g.color.opacity(0.13),g.color.opacity(0.045)],startPoint:.leading,endPoint:.trailing))
        }
    }
}

struct ReleaseSettings: View {
    @EnvironmentObject var g: Garage
    var body: some View {
        let enabled = g.firmwarePulse.receipt.enabled && g.updatePermission == .allowed
        VStack(alignment:.leading,spacing:7) {
            if g.updatePermission == .denied {
                LineItem("bell.slash", L("Fahrzeugupdates"), L("Aus"))
                Hint(L("Erlaube Mitteilungen für VoltLane in den Systemeinstellungen."))
                #if os(iOS)
                Button(L("Einstellungen öffnen")) {
                    if let url = URL(string:UIApplication.openNotificationSettingsURLString) {
                        UIApplication.shared.open(url)
                    }
                }.font(.sf(14,.semibold)).foregroundStyle(g.color)
                #endif
            } else {
                Toggle(isOn:Binding(get:{enabled},set:{g.updateAlerts($0)})) {
                    Label(L("Fahrzeugupdates"),systemImage:"bell").font(.sf(16,.medium))
                }.toggleStyle(SnowSwitch(light:g.color)).accessibilityIdentifier("release.notify")
            }
            Hint(L("Eine Mitteilung beim Erkennen und eine weitere, wenn die Installation später angeboten wird. VoltLane weckt das Auto dafür nie."))
        }.task { g.presentUpdate() }
    }
}

/// A battery ruler with a precise fill and a separate charge limit. It is
/// a readout, not a control. All edits stay in the dedicated charging page.
struct EnergyRuler: View {
    let level: Double?
    let target: Double?
    let tint: Color
    var body: some View {
        Canvas { context,size in
            let count = max(25,Int(size.width/6))
            let pitch = size.width / CGFloat(count)
            let fill = max(0,min(1,(level ?? 0)/100))*size.width
            let gradient = Gradient(colors:[tint.opacity(0.55),tint])
            for i in 0..<count {
                let x = CGFloat(i)*pitch
                let h: CGFloat = i % 5 == 0 ? 14 : 10
                let rect = CGRect(x:x,y:(size.height-h)/2,width:max(1,pitch-2),height:h)
                let shape = Path(roundedRect:rect,cornerRadius:1.75)
                context.fill(shape,with:.color(.white.opacity(0.14)))
                if x < fill {
                    var copy = context
                    if x + pitch > fill { copy.clip(to:Path(CGRect(x:0,y:0,width:fill,height:size.height))) }
                    copy.fill(shape,with:.linearGradient(gradient,startPoint:.zero,endPoint:CGPoint(x:max(1,fill),y:0)))
                }
            }
            if let target {
                let x = min(size.width-1.25,max(1.25,target*size.width/100))
                let line = CGRect(x:x-1.25,y:0,width:2.5,height:size.height)
                context.fill(Path(roundedRect:line.insetBy(dx:-1.6,dy:1),cornerRadius:2),with:.color(Color.ink))
                context.fill(Path(roundedRect:line,cornerRadius:1.25),with:.color(.white))
            }
        }.frame(height:20).accessibilityHidden(true)
    }
}

struct EnergyReadout {
    var level:Double?
    var range:Double?
    var limit:Double?
    var power:Double?
    var energy:Double?
    var rate:Double?
    var finish:String?
    var active:Bool
    var plugged:Bool
    var title:String
    var stamp:Date?
    var cached = false
    var last = false
    @MainActor init(_ g:Garage) {
        let v = g.visibleCar
        level = v.battery
        range = v.km(.range)
        limit = v.val(.limit)
        active = v.charging
        plugged = v.plugged
        title = v.chargeLabel
        if active {
            power = v.power
            energy = v.estimatedCostEnergy
            rate = v.km(.rate)
            finish = v.chargeFinish
        }
        if let sample = g.lastCharge, !v.chargeConflict, !v.driving,
           sample.time >= (v[.charging]?.updated ?? .distantPast),
           sample.time >= (v[.battery]?.updated ?? .distantPast) {
            if v[.charging] == nil || !v.available || v.snapshotOnly || sample.time > (v[.charging]?.updated ?? .distantPast) {
                last = true
                active = false
                cached = sample.cached
                level = sample.level ?? level
                range = sample.range ?? range
                limit = sample.limit
                stamp = sample.time
                plugged = sample.plugged
                power = sample.power
                energy = sample.energy
                title = sample.charging ? L("Zuletzt geladen") : sample.cached ? L("Tesla-Speicher") : L("Letzter Stand")
            }
        }
        if !v.isDemo && !last && (!v.available || v.snapshotOnly), let time = v[.battery]?.updated, time != .distantPast {
            stamp = time
            last = true
            cached = v.snapshotOnly
        }
    }
}

struct ChargeSummary: View {
    let big: Bool
    @EnvironmentObject var g: Garage
    @Environment(\.accessibilityReduceMotion) var motion
    @ViewState private var details = false
    private var accent: Color { g.look.accent == "F1F4FA" ? .mintLight : g.color }

    var body: some View {
        let reading = EnergyReadout(g)
        let tint = reading.active ? Color.mintLight : reading.last ? Color.textSoft : accent
        VStack(alignment:.leading, spacing:big ? 15 : 10) {
            if !big && !reading.active && !reading.plugged && !reading.last {
                parkedLine(reading)
            } else if big {
                headline(reading,tint)
            } else {
                Button { g.go(.energy) } label: { headline(reading,tint) }
                    .accessibilityIdentifier("energy.open")
            }
            if big, let stamp = reading.stamp, reading.last {
                HStack(spacing:5) {
                    Image(systemName:reading.cached ? "clock.arrow.circlepath" : "clock")
                    Text((reading.cached ? L("Speicher") : L("Stand")) + " · " + timeLabel(stamp,includeDate:!Calendar.current.isDateInToday(stamp)))
                    if let power = reading.power { Text("·  " + amount(power,"kW",1)) }
                }.font(.sf(12,.medium)).monospacedDigit().foregroundStyle(Color.textSoft)
            }
            if !big, let level = reading.level, reading.active || reading.plugged || reading.last {
                compactGauge(reading,level:level,tint:tint)
            } else if big && reading.level != nil {
                Button {
                    withAnimation(motion || g.look.reduce ? nil : .snappy(duration:0.23)) { details.toggle() }
                } label: {
                    VStack(alignment:.leading, spacing:7) {
                        HStack(alignment:.firstTextBaseline, spacing:9) {
                            if details, let target = reading.limit, let current = reading.level {
                                Text(amount(max(0,target-current),"%")).font(.numerals(big ? 42:29,.medium)).tracking(-1.1)
                                Text(L("bis zum Ziel")).font(.sf(14,.medium)).foregroundStyle(Color.textSoft)
                            } else {
                                Text(amount(reading.level,"%")).font(.numerals(big ? 42:29,.medium)).tracking(-1.1)
                                Text(amount(reading.range,"km")).font(.numerals(big ? 19:16)).foregroundStyle(Color.textSoft)
                            }
                            Spacer(minLength:0)
                            if let limit = reading.limit {
                                Text(details ? amount(reading.level,"%") : L("Ziel ") + amount(limit,"%"))
                                    .font(.sf(13,.medium)).foregroundStyle(Color.textSoft)
                                Image(systemName:"arrow.left.arrow.right").font(.sf(10,.semibold)).foregroundStyle(Color.hint)
                            }
                        }.lineLimit(1).minimumScaleFactor(0.7)
                        EnergyRuler(level:reading.level,target:reading.limit,tint:tint)
                    }.contentShape(Rectangle())
                }.disabled(reading.limit == nil).accessibilityIdentifier("energy.switch")
                    .accessibilityHint(L("Zeigt die fehlenden Prozentpunkte bis zum Ladeziel."))
            }
            if big && reading.active {
                HStack(spacing:7) {
                    if let power = reading.power { Text(amount(power,"kW",1)) }
                    if let rate = reading.rate { Text("·  " + amount(rate,"km/h")) }
                    Spacer(minLength:0)
                    if let energy = reading.energy { Text("+" + amount(energy,"kWh",1)) }
                }.font(.numerals(14,.medium)).foregroundStyle(Color.textSoft).lineLimit(1).minimumScaleFactor(0.8)
            }
        }
    }
    private func parkedLine(_ r:EnergyReadout) -> some View {
        HStack(spacing:8) {
            Button { g.go(.energy) } label: {
                HStack(spacing:11) {
                    Image(systemName:"powerplug").font(.sf(18)).foregroundStyle(Color.textSoft).frame(width:26)
                    Text(r.title).font(.sf(16,.medium)).tracking(-0.15)
                    Spacer(minLength:0)
                }.frame(minHeight:46).contentShape(Rectangle())
            }.buttonStyle(SpringPress()).accessibilityIdentifier("energy.open")
            if let level = r.level, let limit = r.limit {
                Button {
                    withAnimation(motion || g.look.reduce ? nil : .snappy(duration:0.23)) { details.toggle() }
                } label: {
                    HStack(spacing:5) {
                        Text(details ? amount(max(0,limit-level),"%") + " " + L("bis zum Ziel") : L("Ziel ") + amount(limit,"%"))
                        Image(systemName:"arrow.left.arrow.right").font(.sf(10,.semibold))
                    }.font(.sf(14,.medium)).monospacedDigit().foregroundStyle(details ? accent : Color.textSoft)
                        .frame(minHeight:46).contentShape(Rectangle())
                }.buttonStyle(SpringPress()).accessibilityIdentifier("energy.switch")
                    .accessibilityHint(L("Zeigt die fehlenden Prozentpunkte bis zum Ladeziel."))
            }
        }.lineLimit(1).minimumScaleFactor(0.75)
    }
    // The pinned heading already shows the range and percentage. Keep the
    // secondary information in one tap target, in the same position in both modes.
    private func compactGauge(_ r:EnergyReadout,level:Double,tint:Color) -> some View {
        Button {
            withAnimation(motion || g.look.reduce ? nil : .snappy(duration:0.23)) { details.toggle() }
        } label: {
            VStack(spacing:6) {
                EnergyRuler(level:level,target:r.limit,tint:tint)
                HStack(spacing:6) {
                    if details, let limit = r.limit {
                        Text(amount(max(0,limit-level),"%") + " " + L("bis zum Ziel")).foregroundStyle(tint)
                    } else if r.last, let stamp = r.stamp {
                        Image(systemName:r.cached ? "clock.arrow.circlepath":"clock").accessibilityHidden(true)
                        Text(timeLabel(stamp,includeDate:!Calendar.current.isDateInToday(stamp)))
                        if let power = r.power { Text("·  " + amount(power,"kW",1)) }
                    } else if r.active, let energy = r.energy {
                        Text("+" + amount(energy,"kWh",1))
                        if let rate = r.rate { Text("·  " + amount(rate,"km/h")) }
                    } else {
                        Text(amount(level,"%"))
                        if let range = r.range { Text("·  " + amount(range,"km")) }
                    }
                    Spacer(minLength:0)
                    if let limit = r.limit {
                        Text(L("Ziel ") + amount(limit,"%"))
                        Image(systemName:"arrow.left.arrow.right").font(.sf(10,.semibold)).foregroundStyle(Color.hint)
                    }
                }.font(.sf(13,.medium)).monospacedDigit().foregroundStyle(Color.textSoft)
                    .lineLimit(1).minimumScaleFactor(0.78)
            }.frame(minHeight:46).contentShape(Rectangle())
        }.buttonStyle(SpringPress()).disabled(r.limit == nil).accessibilityIdentifier("energy.switch")
            .accessibilityValue(amount(level,"%"))
            .accessibilityHint(L("Zeigt die fehlenden Prozentpunkte bis zum Ladeziel."))
    }
    private func headline(_ reading:EnergyReadout,_ tint:Color) -> some View {
        HStack(spacing:8) {
            Image(systemName:reading.active ? "bolt.fill" : reading.plugged ? "powerplug.fill" : "battery.75")
                .font(.sf(16,.medium)).foregroundStyle(tint)
            if !big, reading.active, let power = reading.power {
                Text(L("Lädt mit ") + amount(power,"kW",1)).font(.sf(17,.semibold)).tracking(-0.25)
            } else {
                Text(reading.title).font(.sf(16,.semibold)).tracking(-0.25)
            }
            Spacer(minLength:4)
            if let eta = reading.finish {
                Text(L("Bis ") + eta).font(.sf(14,.medium)).monospacedDigit().foregroundStyle(Color.textSoft)
            }
            if !big { Image(systemName:"chevron.right").font(.sf(11,.semibold)).foregroundStyle(Color.hint) }
        }.lineLimit(1).minimumScaleFactor(0.72).frame(minHeight:big ? 28:38).contentShape(Rectangle())
    }
}

struct InstallationActions: View {
    @EnvironmentObject var g: Garage
    let observed: FirmwareReading?
    var body: some View {
        VStack(alignment:.leading,spacing:10) {
            if let attempt = g.installAttempt, attempt.binding == g.cachePlan.binding {
                Hint(attempt.uncertain
                    ? L("Antwort ausstehend. Prüfe den Status vor einem weiteren Versuch. VoltLane sendet nichts erneut.")
                    : L("Auftrag angenommen. Eine Bestätigung des Installationsplans steht noch aus."),
                    "clock", .textSoft)
            }
            if g.installCandidate != nil {
                Primary(L("Installation prüfen"),"lock.shield",working:g.preparation?.requested == .software) {
                    g.beginPreparation(for:.software)
                }.disabled(g.networkBusy).accessibilityIdentifier("release.review")
                Hint(L("VoltLane prüft das Angebot über Tesla live. Erst nach Warnung und Gerätebestätigung wird die Installation angefordert. Es können Tesla-Gebühren anfallen."))
            } else if observed?.phase == .installing {
                Hint(L("Das Auto kann während der Installation vorübergehend offline sein."), "clock")
            } else {
                if observed?.phase == .downloading {
                    Hint(L("Ein Download kann mehrmals 100 % erreichen. Warte auf das Installationsangebot."))
                } else if observed?.phase == .wifi {
                    Hint(L("Verbinde das Auto mit WLAN, damit der Download fortgesetzt werden kann."),"wifi")
                } else if observed?.phase == .available {
                    Hint(L("Tesla hat kein aktuelles Installationsangebot bestätigt."))
                }
                Button { g.fetch(.live) } label: {
                    HStack(spacing:8) {
                        if g.connecting { ProgressView().controlSize(.small) }
                        else { Image(systemName:"arrow.clockwise") }
                        Text(L("Live-Daten abrufen"))
                        Spacer()
                    }.frame(minHeight:44).foregroundStyle(g.color).font(.sf(15,.semibold)).contentShape(Rectangle())
                }.disabled(g.networkBusy).accessibilityIdentifier("release.refresh")
                if !g.vehicle.connected && !g.status.isEmpty { Hint(g.status) }
            }
        }
    }
}

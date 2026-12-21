import Foundation

extension Check {
    @MainActor static func testPanels() throws {
        try testNearby()
        let g = preparationGarage()
        let token = g.fleetToken!
        let now = Date()
        let stamp = now.timeIntervalSince1970 * 1000
        var data = completeControlData()
        data["charge_state"] = ["timestamp":stamp, "battery_level":71, "battery_range":180, "charge_limit_soc":90,
                                "charging_state":"Charging", "charger_power":11]
        data["climate_state"] = ["timestamp":stamp, "is_climate_on":false, "climate_keeper_mode":"on",
                                 "inside_temp":19, "driver_temp_setting":21.5]
        data["vehicle_state"] = ["timestamp":stamp,"sentry_mode":true,"df":0,"rt":1,"locked":true]
        data["drive_state"] = ["timestamp":stamp,"shift_state":"P","speed":0,"latitude":47.3,"longitude":10.2]
        var car = try Fleet.decode(data, expected:sampleVIN,cached:false,location:true)
        car.owner = token.identity!
        check(Quick.climate.status(car).caption == L("Halten"), "keep mode while the compressor cycles")
        check(Quick.charge.status(car).caption == L("Aktiv"), "confirmed charging status")
        check(Quick.lock.status(car).caption == L("Verriegelt"), "lock names the current state")
        var copy = car
        copy[.keeper] = nil
        check(Quick.climate.status(copy).caption == L("Inaktiv"), "inactive climate")
        copy[.climate] = Reading(state:"heat_cool")
        check(Quick.climate.status(copy).caption == L("Aktiv") && Quick.climate.status(copy).hint == L("Klima ausschalten"),
              "running climate and stop action are distinct")
        copy[.climate]?.updated = now.addingTimeInterval(-120)
        check(Quick.climate.status(copy).caption == L("Aktiv") && Quick.climate.status(copy).savedAt == copy[.climate]?.updated,
              "last known climate is labelled as stored")
        check(!copy.hasControlInputs(.climate), "displaying old readings grants no control")
        copy[.charging] = nil
        check(Quick.charge.status(copy).caption == L("Unbekannt"), "cable alone does not mean charging")
        copy[.plugged] = Reading(state:"off")
        check(Quick.charge.status(copy).caption == L("Getrennt"), "explicit unplug")
        copy[.charging] = Reading(state:"charging")
        check(Quick.charge.status(copy).caption == L("Unbekannt"), "inconsistent charging state")
        copy.snapshotOnly = true
        for shortcut in [Quick.lock, .climate, .sentry, .trunk] {
            check(shortcut.status(copy).value == true && shortcut.status(copy).savedAt != nil, "saved state visible with clock")
        }
        check(Quick.charge.status(copy,backup:car).value == nil, "conflict remains unknown")
        copy[.locked] = nil
        check(Quick.lock.status(copy,backup:car).value == true && Quick.lock.status(copy,backup:car).savedAt != nil, "same vehicle backup")
        copy.owner = "other"
        check(Quick.lock.status(copy,backup:car).value == nil, "never cross accounts")
        copy = car
        copy.deviceIDs[.locked] = "other"
        check(Quick.lock.status(copy).value == nil, "never use another car's reading")
        copy = car
        copy[.locked]?.updated = now.addingTimeInterval(60)
        check(Quick.lock.status(copy).value == nil, "reject measurements in the future")
        var memory = ShortcutMemory()
        memory.record(car)
        var partial = car
        partial[.locked] = nil
        partial[.climate] = Reading(state:"off")
        partial[.keeper] = nil
        memory.record(partial)
        check(Quick.lock.status(partial,backup:memory.snapshot).value == true &&
              Quick.lock.status(partial,backup:memory.snapshot).savedAt != nil,
              "partial Tesla response preserves only the display value")
        check(Quick.climate.status(memory.snapshot!).caption == L("Inaktiv"), "old keeper mode cannot leak into new climate")
        check(!partial.hasControlInputs(.locked) && !memory.snapshot!.hasControlInputs(.locked), "no control from history")
        partial.owner = "other"
        memory.record(partial)
        check(Quick.lock.status(partial,backup:memory.snapshot).value == nil, "owner switch clears history")
        memory.record(.sample())
        check(memory.snapshot == nil, "demo has no Tesla history")
        check(Quick.media.status(copy).caption == nil && Quick.flash.status(copy).caption == nil, "plain non-toggle actions")
        var b = LaneBoard(language:"de",accent:"78E7CD")
        b.absorb(car, session:token, now:now)
        check(b.battery?.level == 71 && b.battery?.kilowatts == 11 && b.battery?.range == 290, "widget energy units")
        check(b.air?.running == true && b.air?.mode == "on" && b.air?.inside == 19 && b.air?.target == 21.5,
              "keep climate persists when compressor cycles off")
        check(b.sentry?.armed == true && b.activeTimes.count == 3 && b.focus == .energy,"simultaneous live states")
        let bytes = try JSONEncoder().encode(b)
        let json = String(decoding: bytes, as: UTF8.self)
        check(bytes.count < 1500,"small activity payload")
        for text in [sampleVIN,token.access,token.refresh,token.identity!, "Aurora","locked","location","latitude","longitude","plate","owner","trunk","doorFL"] {
            check(!json.contains(text), "sensitive field excluded from dashboard")
        }
        let later = now.addingTimeInterval(301)
        check(!b.isStale(at: now) && b.isStale(at: later), "activity goes stale on measurement time")
        check(!b.bounded(at: now.addingTimeInterval(86401)).hasValues,"expire widget without a new launch")
        var opt = StatusOptions("private")
        check(opt.activity(b,at:now,running:false) == nil && opt.widget(b) == nil,"no public display by default")
        opt.activities = true
        opt.widgets = true
        opt.charging = false
        check(opt.activity(b,at:now,running:false)?.focus == .climate && opt.widget(b)?.battery?.charging == nil, "charging privacy")
        opt.air = false
        check(opt.activity(b,at:now,running:false)?.focus == .safety && opt.widget(b)?.air == nil, "climate privacy")
        opt.guardMode = false
        check(opt.activity(b,at:now,running:false) == nil,"no enabled state exists")
        opt.air = true
        opt.background = true
        check(opt.activity(b,at:later,running:false) == nil && opt.activity(b,at:later,running:true)?.active == true, "stale data may not start a Live Activity")
        check(opt.activity(b,at:now.addingTimeInterval(3601),running:true) == nil, "remove expired activity on next opportunity")
        opt.lastBackground = now
        let due = now.addingTimeInterval(900)
        check(!opt.ready(at: due.addingTimeInterval(-0.1),visibleActivity:true,activeScene:false)
              && opt.ready(at: due,visibleActivity:true,activeScene:false),"at most once per 15 min")
        check(!opt.ready(at: due,visibleActivity:false,activeScene:false)
              && !opt.ready(at: due,visibleActivity:true,activeScene:true),"visible activity and background required")
        let optionStorage = try PropertyListEncoder().encode(opt)
        check(StatusOptions.restore(binding:"private",data:optionStorage) == opt &&
              StatusOptions.restore(binding:"other",data:optionStorage).widgets == false,"display consent bound to identity and car")
        do {
            // A trip to work in winter. Cabin heat continues in the car, but
            // the preconditioning card must never follow the driver to work.
            var warm = StatusOptions("private")
            warm.activities = true
            var live = LaneBoard(language:"de",accent:"FFFFFF")
            func cabin(_ seconds: Double, _ value: Double, _ shift: String = "P",
                       on: Bool = true, mode: String = "off", target: Double = 20,
                       cached: Bool = false) throws -> LaneBoard? {
                let time = now.addingTimeInterval(seconds)
                let stamp = time.timeIntervalSince1970 * 1000
                let raw: Fields = ["vin":sampleVIN, "state":"online",
                    "drive_state":["timestamp":stamp, "shift_state":shift, "speed":0] as Fields,
                    "climate_state":["timestamp":stamp, "is_climate_on":on, "climate_keeper_mode":mode,
                                     "driver_temp_setting":target, "inside_temp":value] as Fields]
                var model = try Fleet.decode(raw,expected:sampleVIN,cached:cached,location:false)
                model.owner = token.identity!
                live.absorb(model,session:token,now:time)
                warm.observe(live,vehicle:model,token:token,now:time)
                return warm.activity(live,at:time,running:true)
            }
            let start = try cabin(0, 7)
            check(start?.air?.target == 20 && start?.air?.inside == 7, "preheating starts")
            check(start?.outdated(at:now.addingTimeInterval(74)) == false &&
                  start?.outdated(at:now.addingTimeInterval(76)) == true, "preheat stale at 75 seconds")
            check(warm.activity(live,at:now.addingTimeInterval(76),running:true) == nil,"normal heat cannot linger")
            let exact = start!.air!.date.addingTimeInterval(75)
            check(start?.bulletin(at:exact).air?.target == nil, "widget timeline also hides expired target")
            check(start?.nextExpiry(at:now) == exact, "first widget timeline event for transient heat")
            var unrelated = live
            unrelated.sentry = .init(date:now.addingTimeInterval(72),armed:true)
            let after = warm.activity(unrelated,at:now.addingTimeInterval(76),running:true)
            check(after?.air == nil && after?.sentry?.armed == true && after?.outdated(at:now.addingTimeInterval(76)) == false,
                  "a new guard measurement cannot extend ordinary heating")
            var newer = live
            newer.air?.date = now.addingTimeInterval(2)
            check(newer.measurements == live.measurements && newer.liveDeadline != live.liveDeadline,
                  "same reading refreshes expiry, not a temperature change")
            newer.air?.inside = 7.5
            check(newer.measurements != live.measurements, "changed temperature goes to ActivityKit without waiting")
            let close = try cabin(5, 19.5)
            check(close == nil && live.air?.running == true,"at target dismiss, never stop car")
            warm.widgets = true
            check(warm.widget(live)?.air?.running == nil && warm.widget(live)?.air?.inside == 19.5, "no widget arrow after target")
            let drifted = try cabin(12, 18)
            check(drifted == nil, "sensor drift cannot reopen card")
            _ = try cabin(17, 18, on:false)
            let restarted = try cabin(20, 17)
            check(restarted != nil, "a new cycle can start")
            let over = try cabin(22, 21.3)
            check(over == nil, "heating crossed target")
            let cool = try cabin(24, 28, target:18)
            check(cool != nil, "new setpoint, cooling")
            let under = try cabin(26, 16, target:18)
            check(under == nil, "cooling crossed target")
            _ = try cabin(27, 8, on:false)
            _ = try cabin(28, 8)
            let drive = try cabin(30, 10, "D")
            check(drive == nil, "drive ends preheat even before the temperature is reached")
            let parked = try cabin(90, 12, "P")
            check(parked == nil, "parking cannot resurrect the last heating target")
            let state = try PropertyListEncoder().encode(warm)
            warm = StatusOptions.restore(binding:"private",data:state)
            let oldCache = try cabin(28, 8, "P", cached:true)
            check(oldCache == nil, "late cache cannot resurrect climate after restart")
            for (index,mode) in ["on","dog","camp"].enumerated() {
                let keeper = try cabin(100+Double(index),20,mode:mode)
                check(keeper?.air?.mode == mode, "holding modes survive reaching the target")
            }
            _ = try cabin(108,20,on:false)
            _ = try cabin(110, 10)
            live.battery = .init(date:now.addingTimeInterval(109), level:30,charging:true)
            live.sentry = .init(date:now.addingTimeInterval(109),armed:true)
            let mixed = try cabin(112, 11, "R", cached:true)
            check(mixed?.air == nil && mixed?.sentry?.armed == true && mixed?.battery?.charging == true,
                  "only the ordinary cabin session ends on a cached reverse reading")
            let privateBytes = try JSONEncoder().encode(live)
            let privateText = String(decoding:privateBytes,as:UTF8.self)
            check(!privateText.contains("motion") && !privateText.contains("moving") &&
                  !privateText.contains("heating") && !privateText.contains("cycle"),"the trip stays off the lock screen")
        }
        var old = car
        old[.battery]?.state="5"
        old[.battery]?.updated = now.addingTimeInterval(-50)
        old[.charging]?.updated = now.addingTimeInterval(-50)
        old[.sentry]?.state = "off"
        old[.sentry]?.updated = now.addingTimeInterval(-50)
        old[.climate] = nil
        old[.keeper] = nil
        let original = b
        b.absorb(old,session:token,now:later)
        check(b == original,"old cache cannot roll back a dashboard or invent an active state")
        old[.sentry]?.updated = now.addingTimeInterval(1)
        old.owner = "other"
        b.absorb(old,session:token,now:later)
        check(b == original,"no sharing across accounts")
        old.owner = car.owner
        b.absorb(old,session:token,now:later)
        check(b.sentry?.armed == false && b.air == original.air && b.battery == original.battery,"new body reading ends one mode without changing the others")
        for item: LaneBoard.Focus in [.overview,.energy,.climate,.safety] {
            check(LaneBoard.destination(LaneBoard.route(item)) == item,"read-only link")
        }
        for suffix in ["/energy?a=1","/open","/overview#secret","/climate/on","/energy%2Fon","/doors"] {
            check(LaneBoard.destination(URL(string:LaneBoard.scheme+"://widget"+suffix)!) == nil, "widget link rejects parameters and actions")
        }

        data["charge_state"] = ["timestamp":stamp, "battery_level":70,"charging_state":"Disconnected"]
        for (shift,mph) in [("D",42.0),("R",3.0),("R",-3.0),("D",0.0),("P",0.0),("N",12.0),("D",-1.0),("D",400.0)] {
            data["drive_state"]=["timestamp":stamp,"shift_state":shift,"speed":mph]
            let d = try Fleet.decode(data,expected:sampleVIN,cached:false,location:false)
            let cached = try Fleet.decode(data,expected:sampleVIN,cached:true,location:false)
            let speed = d.driveReading(at:now)
            if shift=="R" || shift=="D" && mph>=0 && mph<230 {
                check(speed?.kmh == Int((abs(mph) * 1.609344).rounded()), "convert driving sample")
                check((speed?.signedMetresPerSecond ?? 0) * (shift=="R" ? -1 : 1) >= 0,"direction is determined by gear")
            } else { check(speed == nil, "no ambiguous gear or invalid speed") }
            check(cached.driveReading(at:now) == nil && d.driveReading(at:now.addingTimeInterval(35.1)) == nil, "no animation from cache or old data")
        }

        let n = Garage(fixture: ())
        n.welcome = false
        n.go(.journeys); n.go(.personalize,inspector:2); n.go(.connections)
        n.goBack()
        check(n.page == .personalize && n.studioTab == 2, "restore exact previous inspector")
        n.menuOpen=true
        n.goBack()
        check(!n.menuOpen && n.page == .personalize, "close menu first")
        n.immersive=true
        n.goBack()
        check(!n.immersive && n.page == .personalize && n.returningHome, "immersive exit correct camera")
        n.overlay = .manual
        n.goBack()
        check(n.page == .personalize,"modal owns dismissal")
        n.overlay = nil
        n.goBack()
        n.goBack()
        check(n.page == .overview && !n.canGoBack,"stop at main screen")
        check(GarageDestination.finishSwipe(distance:185,velocity:0,width:400)
              && !GarageDestination.finishSwipe(distance:185,velocity:-380,width:400)
              && !GarageDestination.finishSwipe(distance:10,velocity:1600,width:400), "edge swipe completion and cancellation")
    }
}

extension Check {
    @MainActor static func testNearby() throws {
        let g = preparationGarage()
        let token = g.fleetToken!
        let now = Date()
        do {
            let local = MonitorIdentity.disposable()
            let packet = local.offer()
            check(packet != nil && packet == local.offer() && packet != MonitorIdentity.disposable().offer(),
                  "a pairing retry reuses only this public monitor key")
            check(MonitorIdentity.issue(packet!) == nil, "sending is not pairing")
            let binding = MonitorIdentity.account(for: token)
            let session = g.statusOptions.session
            let intent = MonitorIntent(session:session,token:token,now:now)!
            check(binding != nil && !binding!.contains(token.vin), "scoped monitor slot")
            check(intent.matches(session:session,token:token,now:now), "one foreground session")
            check(!intent.matches(session:UUID(),token:token,now:now), "reject switched session")
            check(!intent.matches(session:session,token:token,now:now.addingTimeInterval(-1)), "reject clock rollback")
            check(!intent.matches(session:session,token:token,now:now.addingTimeInterval(22)), "intent expires")
            var other = token
            other.identity = "other"
            check(!intent.matches(session:session,token:other,now:now), "reject changed account")
            other = token
            other.keyFingerprint = "unrelated"
            check(!intent.matches(session:session,token:other,now:now) && binding != MonitorIdentity.account(for:other),
                  "cannot submit on a replaced registration")
            other = token
            other.vin = ""
            check(!intent.matches(session:session,token:other,now:now) && MonitorIdentity.account(for:other) == nil,
                  "no pairing intent or key access for missing VIN")
            let fixture = preparationGarage()
            fixture.vehicle = try Fleet.decode(completeControlData(), expected:token.vin,cached:false,location:false)
            fixture.vehicle.owner = token.identity!
            fixture.vehicle.parkedAt = now
            check(fixture.parkedForMonitor(at:now), "current park confirmation")
            check(!fixture.parkedForMonitor(at:now.addingTimeInterval(60)), "expired park confirmation")
            fixture.vehicle.driving = true
            check(!fixture.parkedForMonitor(at:now), "moving vehicle cannot pair")
            fixture.vehicle.driving = false
            fixture.vehicle.snapshotOnly = true
            check(!fixture.parkedForMonitor(at:now), "cached state cannot pair")
            fixture.vehicle.snapshotOnly = false
            fixture.lastRadioMotion = (token.identity!,token.vin,now.addingTimeInterval(1))
            check(!fixture.parkedForMonitor(at:now.addingTimeInterval(2)), "newer radio sample invalidates park")
            fixture.lastRadioPark = fixture.lastRadioMotion?.at
            check(fixture.parkedForMonitor(at:now.addingTimeInterval(2)), "repeated explicit P agrees during read-to-driver pairing")
            fixture.lastRadioMotion = (token.identity!,token.vin,now.addingTimeInterval(3))
            check(!fixture.parkedForMonitor(at:now.addingTimeInterval(4)), "a newer non-park report still cancels pairing")
            var history = NearbyHistory(session:session)
            for denial in [NearbyPhase.denied, .unpaired, .inactiveKey] {
                history.record(denial,at:now)
                check(history.issue == denial && history.lastRead == nil,"typed access errors are not data")
            }
        }
        check(NearbyDiscovery.name(sampleVIN) == "Sc93d0d1a928ef283C" && NearbyDiscovery.name("garbled") == nil,
              "only the selected car's exact advertisement name")
        do {
            let expected = NearbyDiscovery.name(sampleVIN)!
            let other = "S0000000000000000C"
            let id = UUID(), id2 = UUID()
            let alias = "🔑 Test Car"
            check(NearbyDiscovery.match(expected: expected, local: expected, cached: alias, verified: false),
                  "VIN-derived name in the scan response works despite a cached key alias")
            check(NearbyDiscovery.match(expected: expected, local: nil, cached: expected, verified: false),
                  "name in the second response resolves the peer")
            check(!NearbyDiscovery.match(expected: expected, local: alias, cached: nil, verified: false),
                  "a matching nickname in a general scan is never sufficient")
            check(!NearbyDiscovery.match(expected: expected, local: other, cached: expected, verified: true),
                  "another VIN beacon takes priority over a cached peer")
            check(NearbyDiscovery.match(expected: expected, local: alias, cached: nil, verified: true),
                  "authenticated peripheral survives an iOS rename")
            func pick(_ pairs: [(UUID, String?)], saved: UUID? = nil) -> NearbyDiscovery.Selection {
                NearbyDiscovery.choose(pairs.map { .init(id:$0.0, name:$0.1) }, expected:expected,
                                       verified:saved, vehicleName:"Test Car")
            }
            check(pick([(id,alias)]) == .keyAlias(id), "exact phone key on the connected Tesla service")
            check(pick([(id,"🔑 Test Car 2")]) == .none, "reject a different phone key")
            check(pick([(id,other)]) == .none, "a different car cannot be chosen manually")
            check(pick([(id,nil)]) == .ask(id), "ambiguous alias requires explicit action")
            check(pick([(id,nil)],saved:id) == .known(id), "restore confirmed phone after lock")
            check(pick([(id,alias),(id2,alias)]) == .none, "two connected aliases are never auto-selected")
            check(pick([(id,alias),(id2,expected)]) == .known(id2), "advertisement before alias")
            check(pick([(id,other)],saved:id) == .none, "old identifier cannot override a conflicting beacon")
            var history = NearbyHistory(session:id2)
            history.record(.interrupted, at:now)
            check(history.issue == .interrupted && history.peer == nil, "failed lookup never binds a peripheral")
            history.authenticated(id, at:now)
            let saved = try PropertyListEncoder().encode(history)
            check(NearbyHistory.restore(saved,session:id2) == history && history.issue == nil,
                  "confirmed connection retained without measurements")
            check(NearbyHistory.restore(saved,session:UUID()).peer == nil, "switching vehicle removes old binding")
            for n in 0..<18 {
                history.note(.timeout, kind: .drive, at: now.addingTimeInterval(Double(n) * 31))
            }
            history.note(.timeout, kind: .drive, at: now.addingTimeInterval(528))
            let incidentData = try PropertyListEncoder().encode(history)
            let restored = NearbyHistory.restore(incidentData,session:id2)
            check(restored.incidents?.count == 12 && restored.incidents?.first?.time == now.addingTimeInterval(186),
                  "bounded diagnostic trace, repeated symptoms coalesce")
            check(NearbyHistory.restore(incidentData, session:UUID()).incidents == nil,
                  "diagnostic trace does not cross vehicles")
            var delayed = NearbySchedule()
            delayed.record(.body,at:now,available:true)
            delayed.delayed(.drive,at:now)
            check(delayed.next(at:now,driving:true,active:true) == .climate,
                  "late speed does not starve other fresh categories")
            check(delayed.next(at:now.addingTimeInterval(0.7),driving:true,active:true) == .drive,
                  "a missed speed frame must retry quickly")
            delayed.delayed(.body,at:now)
            delayed.expedite(.doors)
            check(delayed.next(at:now,driving:true,active:true) == .body,
                  "unknown awake state blocks even a priority read")
            var windows = NearbyScanPlan()
            check(windows.window().search == 12 && windows.window().rest == 8
                  && windows.window().search == 6 && windows.window().rest == 18, "bounded foreground retries")
        }
        do {
            var stream = NearbyFraming()
            let data = Data((0..<611).map { UInt8($0 & 255) })
            let chunks = try NearbyFraming.chunks(data,mtu:20)
            var seen = [Data]()
            for chunk in chunks { seen += try stream.accept(chunk,at:now) }
            check(chunks.count == 31 && chunks.first?.prefix(2) == Data([2,99]) && seen == [data],"multiple radio writes and split frame")
            let together = try stream.accept(Data([0,2,1,2,0,1,3]),at:now)
            check(together == [Data([1,2]),Data([3])],"coalesced notification")
            _ = try stream.accept(Data([0,7,5]),at:now)
            let afterGap = try stream.accept(Data([0,1,3]),at:now.addingTimeInterval(1.1))
            check(afterGap == [Data([3])],"abandon partial frame after gap")
            check((try? stream.accept(Data([0,0]),at:now)) == nil && (try? stream.accept(Data([255,254]),at:now)) == nil,
                  "reject empty and oversized radio events")
            check((try? NearbyFraming.chunks(Data(repeating:1,count:16385),mtu:244)) == nil,"reject oversized write")
        }
        do {
            let key = CommandIdentity()
            let handle = NearbyReader(vin:sampleVIN,identity:key)!
            check(handle.start(.body,at:now) && handle.pending == .body,"SDK in-memory reader opens")
            check(!handle.start(.climate,at:now),"GATT reads never overlap")
            check(handle.reset() && handle.pending == nil,"new connection discards in-flight work")
            check(handle.start(.climate,at:now),"read-only C bridge accepts requested category")
            var refused = false
            for _ in 0..<100 {
                if case .stop(.stale) = handle.poll(at:now,mtu:20) { refused = true; break }
                Thread.sleep(forTimeInterval:0.002)
            }
            check(refused,"SDK refuses climate before awake confirmation, including after reconnect")
            check(handle.reset() && handle.start(.body,at:now),"reader can retry without reloading keys")
            var sent = false
            for _ in 0..<200 {
                if case .write(let frames) = handle.poll(at:now,mtu:20) {
                    sent = frames.allSatisfy{$0.count <= 20} && !frames.isEmpty
                    break
                }
                Thread.sleep(forTimeInterval:0.002)
            }
            check(sent,"SDK sends framed low-power status request")
            if case .stop(.interrupted) = handle.poll(at:now.addingTimeInterval(8),mtu:20) {
                check(true,"timeout does not imply awake")
            } else { check(false,"reader timeout") }
        }
        var picker = NearbySchedule()
        check(picker.next(at:now,driving:false,active:true,requestStyle:true) == .body,"sleep check precedes design read")
        for kind in [NearbyKind.body, .drive, .climate, .charge, .doors, .tires] {
            check(picker.next(at:now,driving:true,active:true) == kind,"status gate and priority order")
            picker.record(kind,at:now,available:true)
        }
        check(picker.next(at:now,driving:false,active:true) == nil,"no automatic configuration request")
        var refresh = picker
        refresh.refreshLocal()
        check(refresh.next(at:now,driving:false,active:true) == .drive && refresh.next(at:now.addingTimeInterval(8),driving:false,active:true) == .body,
              "manual radio refresh reuses the awake check until expiry")
        refresh.record(.drive,at:now,available:false)
        refresh.expedite(.doors)
        refresh.refreshLocal()
        check(refresh.next(at:now,driving:false,active:true) == .doors,"manual refresh respects pending action verification")
        refresh.record(.doors,at:now,available:true)
        check(refresh.next(at:now,driving:true,active:true) == .climate,"manual refresh does not override restricted group backoff")
        check(picker.next(at:now,driving:false,active:false,requestStyle:true) == nil,"no configuration request when locked")
        check(picker.next(at:now,driving:false,active:true,requestStyle:true) == .appearance,"manually requested design during local stream")
        check(picker.next(at:now.addingTimeInterval(1.1),driving:true,active:true) == .drive &&
              picker.next(at:now.addingTimeInterval(1.1),driving:false,active:true) == nil,"responsive drive sampling")
        check(picker.next(at:now.addingTimeInterval(1.1),driving:true,active:false) == nil,"slower while locked")
        check(picker.next(at:now.addingTimeInterval(7.01),driving:true,active:true) == .body,"re-check sleep before more reads")
        var delayed = NearbySchedule()
        delayed.record(.body,at:now,available:true)
        delayed.record(.drive,at:now,available:true)
        check(delayed.next(at:now.addingTimeInterval(1.2),driving:true,active:true) == .drive,
              "do not queue overdue moving speed behind optional categories")
        delayed.record(.drive,at:now,available:false)
        check(delayed.next(at:now.addingTimeInterval(1.2),driving:true,active:true) == .climate,
              "no retry storm for an unsupported driving read")
        func sample(_ kind: NearbyKind, _ fields: Fields, _ seconds: Double = 0) throws -> NearbySample? {
            var json = fields
            json["timestamp"] = now.addingTimeInterval(seconds).timeIntervalSince1970*1000
            let data = try JSONSerialization.data(withJSONObject: [kind.group:json])
            return NearbySample(kind:kind,data:data,token:token,now:now)
        }
        let drive = try sample(.drive,["speed":20,"shift_state":"D"])
        let climate = try sample(.climate,["is_climate_on":true,"inside_temp":8.0,"driver_temp_setting":20.0,"climate_keeper_mode":"off"])
        let doors = try sample(.doors,["locked":false,"df":true,"rt":true,"sentry_mode":true])
        let charge = try sample(.charge,["battery_level":62,"battery_range":122.0,"charge_limit_soc":80,"charging_state":"Disconnected"])
        let tires = try sample(.tires,["tpms_pressure_fl":2.8])
        check(drive?.car.driveSample != nil && drive?.car.motionEvidence?.moving == true,"live drive without location consent")
        check(doors?.car.flag(.doorFL) == true && doors?.car.flag(.trunk) == true && doors?.car.flag(.locked) == false, "local door and trunk changes")
        check(climate?.car.degrees(.inside) == 8.0 && climate?.car.flag(.climate) == true,"local cabin measurement")
        check(charge?.car.battery == 62 && charge?.car.plugged == false, "local battery charge")
        check(tires != nil, "local tire reading")
        let old = try sample(.climate,["is_climate_on":true],-35)
        let future = try sample(.drive,["shift_state":"D"],10)
        check(old == nil && future == nil,"discard delayed and future data")
        guard let drive, let climate, let doors, let charge else { return }
        var other = token
        other.identity = "a-different-owner"
        check(!g.nearbyReadings.accept(climate,for:other),"cannot leak another account's data")
        for measurement in [climate,drive,doors,charge] {
            check(g.nearbyReadings.accept(measurement,for:token),"add one authenticated group at a time")
        }
        check(!g.nearbyReadings.accept(drive,for:token),"replayed measurement does not refresh expiry")
        g.nearbyPhase = .streaming
        check(g.nearLive && g.visibleCar.driveReading(at:now) != nil && g.visibleCar.flag(.doorFL) == true, "scene fuses driving and doors")
        check(g.visibleCar.driveReading(at:now.addingTimeInterval(8.1)) == nil,"local speed expires independently of cloud clock")
        check(!g.visibleCar.signedControl && g.visibleCar.parkedAt == nil && !g.actionsAvailable && g.vehicle.battery == nil,
              "local samples cannot grant any command privilege")
        check(!g.liveWindow(at:now) && !g.canCheckCache,"no background Fleet polling while local link is live")
        check(!g.nearbyReadings.active(for:g.vehicle,at:now.addingTimeInterval(13)),"silence drops live indicator")
        var state = LaneBoard(language:"de",accent:"FFFFFF")
        var opts = StatusOptions("test")
        opts.activities = true
        state.absorb(climate.car,session:token,now:now)
        opts.observe(state,vehicle:climate.car,token:token,now:now)
        check(opts.activity(state,at:now,running:false)?.air?.target == 20, "local preheat reaches ActivityKit")
        opts.observe(state,vehicle:drive.car,token:token,now:now)
        check(opts.activity(state,at:now,running:true) == nil, "live gear change ends ordinary heat")
        state.absorb(doors.car,session:token,now:now)
        opts.observe(state,vehicle:doors.car,token:token,now:now)
        check(opts.activity(state,at:now,running:true)?.sentry?.armed == true, "guard remains independent")
        var signed = try Fleet.decode(completeControlData(), expected: sampleVIN,cached:false,location:false)
        signed.owner = token.identity!
        signed.signedControl = true
        signed[.locked]?.state = "locked"
        signed[.locked]?.updated = now.addingTimeInterval(-2)
        signed.parkedAt = now.addingTimeInterval(-2)
        g.vehicle = signed
        g.validDevice = true
        g.controlEnabled = true
        check(g.requiresFleetCheck && !g.can(.change(.locked)), "a different local lock reading never inverts stale Fleet control")
        check(g.nearDriving && g.guardState.vehicle.parkedAt == nil && g.vehicle.parkedAt != nil,
              "an online driving sample can veto old parked status")
        g.nearbyPhase = .interrupted
        check(!g.nearLive && g.visibleCar.driveSample == nil, "disconnect cannot freeze a live speed")
        g.vehicle.driveSample = drive.car.driveSample
        g.lastRadioMotion = (g.vehicle.owner,g.vehicle.carID,now.addingTimeInterval(1))
        check(g.visibleCar.driveSample == nil && g.vehicle.driveSample != nil,"older cloud speed cannot reappear after BLE stop")
        g.vehicle.driveSample = DriveSample(drive:["speed":20,"shift_state":"D"],at:now.addingTimeInterval(2))
        check(g.visibleCar.driveSample != nil,"newer cloud speed may resume")
    }
}

// Network and biometric prompts are replaced with a single in-memory car.
// LOCAL_VERIFICATION cannot invoke the signing implementation.
import Foundation

extension Check {
    @MainActor static func testLocalDriver() async throws {
        let g = preparationGarage()
        let token = g.fleetToken!
        let now = Date()
        let monitor = MonitorIdentity.disposable()
        let driver = MonitorIdentity.disposable(.driver)
        check(monitor.role == .monitor && driver.role == .driver && monitor.fingerprint != driver.fingerprint, "separate radio credentials")
        check(MonitorIdentity.account(for:token) != MonitorIdentity.account(for:token,role:.driver), "keychain slots cannot be promoted")
        check(monitor.transaction(vin:token.vin,job:TeslaJob(name:"heat")) == nil,"read key cannot create transaction")
        for op in ["wake","drive","addPrecondition","garage","bogus","closeTrunk"] {
            check(driver.transaction(vin:token.vin,job:TeslaJob(name:op)) == nil,"radio can never send " + op)
        }
        do {
            let channel = driver.transaction(vin:token.vin,job:TeslaJob(name:"heat"))!
            var seen = false
            for _ in 0..<90 {
                if case .write(let frames, let op) = channel.poll(mtu:20) {
                    seen = !op && frames.count > 1 && frames.allSatisfy{$0.count<=20}
                    break
                }
                try await Task.sleep(for:.milliseconds(2))
            }
            check(seen && channel.lost == .unavailable, "lost challenge is eligible for a safe handover")
            check(channel.markSubmitted() && !channel.markSubmitted() && channel.lost == .unknown, "one way delivery boundary")
        }
        var picker = NearbySchedule()
        picker.expedite(.doors)
        check(picker.next(at:now,driving:false,active:true) == .body,"readback cannot bypass the sleep gate")
        picker.record(.body,at:now,available:true)
        check(picker.next(at:now,driving:false,active:true) == .doors,"targeted readback goes first")
        func inject(_ into:Garage, _ kind:NearbyKind, _ fields:Fields, offset:Double = 0) {
            var body = fields
            let date = Date()
            body["timestamp"] = date.addingTimeInterval(offset).timeIntervalSince1970*1000
            let payload = try! JSONSerialization.data(withJSONObject:[kind.group:body])
            let sample = NearbySample(kind:kind,data:payload,token:token,now:date)!
            check(into.nearbyReadings.accept(sample,for:token),"radio sample accepted")
        }
        func populate(_ g:Garage) {
            g.statusOptions = StatusOptions.restore(binding:g.cachePlan.binding,data:nil)
            g.statusOptions.nearby = true
            g.statusOptions.driverCommands = true
            g.statusOptions.driverKey = true
            g.driverLink = UUID()
            g.nearbyPhase = .streaming
            g.nearbyKey = .verified
            inject(g,.charge,["battery_level":62,"charge_limit_soc":82,"charging_state":"Charging","charge_port_door_open":true,"charge_current_request":9,"charge_current_request_max":13])
            inject(g,.climate,["is_climate_on":true,"driver_temp_setting":20.5,"passenger_temp_setting":20,"climate_keeper_mode":"off","defrost_mode":false])
            inject(g,.doors,["locked":true,"df":false,"pf":false,"rt":false,"ft":false,"sentry_mode":false])
            inject(g,.drive,["shift_state":"P","speed":0])
        }
        populate(g)
        check(g.usingDriver && g.can(.change(.locked)) && g.can(.change(.climate)) && g.can(.adjust(.limit,72)), "driver can work without a cloud observation")
        check(g.localGuard?.vehicle.admin==false && !g.can(.change(.keyless)) && !g.can(.change(.homeLink)) && !g.can(.change(.wake)), "no administrative capabilities")
        check(!g.guardState.allowed && !g.vehicle.signedControl && !g.visibleCar.signedControl, "radio never grants Fleet authority")
        check(g.can(.change(.trunk)) && (try? g.preparePreferred(.change(.trunk)))?.needsReview==true, "one-way opening needs review")
        check(!g.can(.change(.chargePort)) && g.can(.change(.start)), "cable protection still enforced")
        check((try? g.preparePreferred(.change(.locked)))?.authenticate==true,"unlock requires local owner authentication")
        let ticket = try g.preparePreferred(.change(.locked))
        inject(g,.doors,["locked":true,"df":false,"pf":false,"rt":false,"ft":false,"sentry_mode":false])
        check((try? g.revalidate(ticket,word:"")) != nil,"unchanged updates preserve approval")
        inject(g,.doors,["locked":false])
        inject(g,.doors,["locked":true])
        check((try? g.revalidate(ticket,word:"")) == nil, "changed-and-returned state invalidates approval")
        let linkTicket = try g.preparePreferred(.change(.locked))
        g.driverLink = UUID()
        check((try? g.revalidate(linkTicket,word:"")) == nil, "reconnected link invalidates approval")
        g.statusOptions.driverCommands = false
        check(!g.can(.change(.locked)) && g.nearLive,"read-only choice cannot control")
        g.statusOptions.driverCommands = true
        g.statusOptions.driverKey = false
        check(!g.can(.change(.locked)), "monitor cannot control even if preference is on")
        g.statusOptions.driverKey = true
        inject(g,.drive,["shift_state":"D","speed":43.0])
        check(!g.can(.change(.locked)) && g.can(.change(.climate)), "drive gate applies to local actions")
        inject(g,.drive,["shift_state":"N","speed":0])
        check(!g.can(.change(.locked)), "zero speed is not Park")
        inject(g,.drive,["shift_state":"P","speed":3])
        check(!g.can(.change(.locked)), "inconsistent gear and speed never authorize access")
        let stale = g.nearbyReadings.commandSnapshot(for:token,at:Date().addingTimeInterval(13))
        check(stale==nil,"expired local observations cannot authorize")
        var calls = [String]()
        var fallback = 0
        var link = 0
        var externalChange = false
        var online = true
        Transport.fixtureResponse = { req in
            calls.append(req.url!.lastPathComponent)
            check(req.httpMethod=="GET" && !req.url!.absoluteString.contains("location_data"),"private handover uses reads only")
            switch calls.last {
            case sampleVIN: return ["response":["vin":sampleVIN,"state":online ? "online":"asleep"]]
            case "vehicle_data":
                var data = completeControlData()
                var climate = data["climate_state"] as! Fields
                climate["is_climate_on"] = !externalChange
                data["climate_state"] = climate
                return ["response":data]
            default: throw CancellationError()
            }
        }
        defer { Transport.fixtureResponse = nil }
        do {
            // A cold start in a garage may have no internet, expired bearer,
            // no battery and no Fleet contact. The owner's linked device and
            // a new BLE observation are sufficient for the observed feature.
            let offline = preparationGarage(.climate)
            populate(offline)
            offline.nearbyReadings = NearbyReadings()
            offline.nearbyPhase = .scanning
            offline.credentials[Provider.tesla.rawValue]?.expires = .distantPast
            offline.vehicle.connected = false
            offline.vehicle.snapshotOnly = true
            offline.vehicle.lastContact = nil
            offline.preferNearbyOnActivation(at: now)
            offline.refreshIfDue(at: now)
            check(offline.preferNearby(at: now.addingTimeInterval(4)) && !offline.preferNearby(at: now.addingTimeInterval(6)), "bounded radio priority")
            check(!offline.automaticRead && !offline.automaticCache && calls.isEmpty,"no automatic Fleet race on paired startup")
            offline.pairingSheetOpen = true
            offline.refreshIfDue(at: now.addingTimeInterval(9))
            check(!offline.canRefresh && !offline.canCheckCache && !offline.automaticRead, "no automatic Fleet read during device confirmation")
            offline.pairingSheetOpen = false
            offline.nearbyPhase = .streaming
            inject(offline,.drive,["shift_state":"P","speed":0])
            check(offline.nearLive && offline.localGuard == nil, "speed cannot authorize a command")
            inject(offline,.climate,["is_climate_on":false,"driver_temp_setting":19.0,"passenger_temp_setting":19.0])
            check(offline.can(.change(.climate)) && !offline.can(.change(.locked)), "local controls work independently of charge")
            let c = try offline.preparePreferred(.change(.climate))
            check(c.radioLink == offline.driverLink && (try? offline.guardState.validate(c,word:"")) == nil, "local ticket cannot be submitted by Fleet")
            var actions = 0
            offline.simulatedRadio = { [weak offline] _, job in
                actions += 1
                check(job.name == "heat","offline start climate")
                if let offline { inject(offline,.climate,["is_climate_on":true,"driver_temp_setting":19.0]) }
                return .accepted
            }
            try await offline.submitLocal(c,word:"")
            offline.refreshIfDue(at:now.addingTimeInterval(50))
            check(actions == 1 && calls.isEmpty && offline.visibleCar.flag(.climate) == true &&
                  !offline.controlEnabled && !offline.validDevice && !offline.vehicle.signedControl,"no cloud access before or after a direct action")
            inject(offline,.doors,["locked":true,"df":false,"pf":true,"dr":true,"pr":false,"rt":true,"ft":false])
            check(offline.can(.change(.locked)) && offline.visibleCar.flag(.trunk)==true && offline.visibleCar.flag(.doorFL)==false,"door state is local even with missing charge")
            offline.nearbyReadings.drop(.climate)
            check(!offline.can(.change(.climate)) && offline.can(.change(.locked)),"restricted group discarded, rest stays online")
            inject(offline,.media,["media_info":["audio_playback_status":"playing","audio_volume":4.5,
                                                "audio_volume_max":10,"now_playing_title":"Test"] as Fields])
            check(offline.can(.play) && offline.can(.adjust(.media, 40)) &&
                  offline.visibleCar.adjuster(.media)?.value == 45,"local media and volume use the same radio feed")
            offline.vehicle[.plugged] = Reading(state:"on",changed:now,updated:now)
            offline.vehicle[.charging] = Reading(state:"on",changed:now,updated:now)
            offline.vehicle[.climate] = Reading(state:"heat_cool",changed:now,updated:now)
            inject(offline,.drive,["shift_state":"D","speed":65])
            check(offline.visibleCar.driving && !offline.can(.change(.locked)),"movement blocks access without internet")
            check(offline.visibleCar.driveReading(at:Date())?.kmh == 105 && offline.visibleCar[.climate] == nil,
                  "cloud charge conflicts do not block speed or masquerade as live climate readings")
            offline.driverLink=nil
            check(!offline.can(.change(.locked)) && !offline.can(.change(.climate)), "local loss never revives cloud controls")
        }
        // Exercise the real validation, transport and readback path with
        // synthetic acknowledgements, including an edit during a slow ACK.
        for response in [RadioOutcome.accepted, .unknown, .rejected] {
            let app = preparationGarage(.climate)
            populate(app)
            var sent: [Request] = []
            app.simulatedRadio = { [weak app] ticket, _ in
                sent.append(ticket.request)
                if sent.count == 1, let app {
                    app.setCabin(.temperatures(22.5, 21))
                    app.setCabin(.temperatures(23, 21))
                    check(app.cabinInput.temperature(0) == 23, "immediate changes during pending ACK")
                    try? await Task.sleep(for:.milliseconds(130))
                }
                if let app, response == .accepted, case .temperatures(let l,let r) = ticket.request {
                    inject(app,.climate,["is_climate_on":true,"driver_temp_setting":l,"passenger_temp_setting":r])
                }
                return response
            }
            app.setCabin(.temperatures(21, 20))
            app.setCabin(.temperatures(21.5, 20))
            app.setCabin(.temperatures(22, 21))
            check(sent.isEmpty && app.cabinInput.temperature(0) == 22 &&
                  app.visibleCar.adjuster(.climate)?.value == 20.5, "no early send or pretend observation")
            await app.cabinWork?.value
            let expected: [Request] = response == .accepted ? [.temperatures(22,21),.temperatures(23,21)] : [.temperatures(22,21)]
            check(sent == expected && !app.cabinInput.pending, "latest target after ACK only, no repeats on uncertainty")
        }
        do {
            let app = preparationGarage(.climate)
            populate(app)
            app.cabinInput.holdingSlider = true
            app.setCabin(.adjust(.climate,23))
            try await Task.sleep(for:.milliseconds(525))
            check(app.cabinInput.pending && app.cabinInput.issued == nil, "slider held still does not send")
            app.page = .overview
            check(!app.cabinInput.pending && app.cabinWork == nil, "leaving climate discards unsent edits")
            var q = CabinInput()
            q.add(.setLevel(.leftSeat,"high"))
            q.add(.setLevel(.leftSeat,"medium"))
            q.add(.setLevel(.rightSeat,"low"))
            q.add(.setLevel(.leftSeat,"low"))
            q.add(.change(.locked))
            q.add(.setLevel(.keeper,"dog"))
            q.add(.temperatures(.nan,21))
            check(q.order == [.leftSeat,.rightSeat] && q.level(.leftSeat,fallback:"off") == "low", "separate seats, absolute cabin targets only")
        }
        for outcome in [RadioOutcome.accepted,.unknown,.rejected,.cancelled,.unavailable,.unavailable,.unavailable] {
            let app = preparationGarage(.climate)
            populate(app)
            let local = try app.preparePreferred(.change(.climate))
            check(local.radioLink == app.driverLink,"driver preferred")
            calls=[]
            fallback=0
            link=0
            app.simulatedAction = { t in
                fallback+=1
                check(t.radioLink==nil && t.service=="turn_off","same intent through fallback")
            }
            app.simulatedRadio = { [weak app] t,job in
                link+=1
                check(job.name=="off" && t.service=="turn_off","local intent")
                if let app, outcome == .accepted { inject(app,.climate,["is_climate_on":false,"driver_temp_setting":20.5]) }
                if outcome == .unavailable { app?.driverLink = nil; app?.nearbyPhase = .interrupted }
                return outcome
            }
            var success = false
            do { try await app.submitLocal(local,word:""); success=true } catch {}
            check(link==1 && !app.inFlight,"one transport attempt at a time")
            if outcome == .unavailable {
                check(calls == (online ? [sampleVIN,"vehicle_data"]:[sampleVIN]), "preflight-only Fleet check")
                check(fallback == (online && !externalChange ? 1:0) && success == (fallback==1),"no fallback across a state change or sleep")
                if externalChange { online=false }
                externalChange=true
            } else {
                check(calls.isEmpty && fallback==0 && success == (outcome == .accepted), "no replay after a radio response or ambiguity")
                if success { check(app.visibleCar.flag(.climate) == false && !app.vehicle.afterSubmission,"fresh local readback without Fleet") }
                if outcome == .unknown { check(app.vehicle.afterSubmission,"uncertain outcome requires verification") }
            }
        }
    }

    @MainActor static func testLiveSession() async throws {
        var requests: [URLRequest] = []
        var commands: [Ticket] = []
        var carState = "online"
        var climate = false
        var locked = true
        var charging = false
        var moving = false
        var staleOnce = false
        var cabinFixture: (Double,Double,Int,Int)?
        var staleAlways = false
        var code: Int?
        var reject = false
        var auths = 0
        var paths: [String] { requests.compactMap { $0.url?.lastPathComponent } }
        var posts: Int { requests.filter { $0.httpMethod == "POST" }.count }
        func car() -> Fields {
            var data = completeControlData()
            var climateData = data["climate_state"] as! Fields
            climateData["is_climate_on"] = staleOnce || staleAlways ? !climate : climate
            climateData["passenger_temp_setting"] = 20.5
            if let (left,right,l,r) = cabinFixture {
                climateData["driver_temp_setting"] = left
                climateData["passenger_temp_setting"] = right
                climateData["seat_heater_left"] = l
                climateData["seat_heater_right"] = r
            }
            data["climate_state"] = climateData
            var body = data["vehicle_state"] as! Fields
            body["locked"] = locked
            body["sentry_mode"] = false
            data["vehicle_state"] = body
            var charge = data["charge_state"] as! Fields
            charge["charging_state"] = charging ? "Charging" : "Stopped"
            charge["charger_power"] = charging ? 7 : 0
            data["charge_state"] = charge
            if moving {
                data["drive_state"] = ["timestamp": Date().timeIntervalSince1970*1000, "shift_state":"D","speed":33]
            }
            return data
        }
        Transport.fixtureResponse = { req in
            requests.append(req)
            if let code { throw SnowError("fixture", status: code) }
            switch req.url?.lastPathComponent {
            case sampleVIN: return ["response":["vin":sampleVIN, "state":carState]]
            case "vehicle_data":
                guard carState == "online" else { throw SnowError("live read while asleep") }
                defer { staleOnce = false }
                return ["response":car()]
            case "vehicle_data_cached": return ["response":car()]
            case "wake_up":
                guard carState == "asleep" else { throw SnowError("unnecessary wake") }
                carState = "online"
                return ["response":["vin":sampleVIN, "state":"online"]]
            default: throw SnowError("unexpected path")
            }
        }
        defer { Transport.fixtureResponse = nil }

        func create() -> Garage {
            let g = preparationGarage(.climate)
            g.ready = true
            g.simulatedAuthentication = { _ in auths += 1; return true }
            g.simulatedAction = { t in
                commands.append(t)
                if reject { throw SnowError("rejected",status:-3) }
                if t.target == .climate { climate = t.service == "turn_on" }
                if t.target == .locked { locked = t.service == "lock" }
                if t.target == .start { charging = t.service == "turn_on" }
            }
            return g
        }
        func settle(_ g: Garage) async {
            await g.preparationWork?.value
            await g.commandWork?.value
            await g.connectionWork?.value
            await g.connectionWork?.value
        }
        for state in ["asleep", "offline", "online"] {
            carState = state
            let fixture = create()
            fixture.controlEnabled = false
            let started = fixture.liveWindowStart
            fixture.fetch(.pairingCheck)
            await settle(fixture)
            check(paths == (state == "online" ? [sampleVIN,"vehicle_data"] : [sampleVIN]),
                  "monitor park check uses one status and only reads an awake car")
            check(requests.allSatisfy{ $0.httpMethod == "GET" && $0.url?.absoluteString.contains("location_data") == false },
                  "pairing check never wakes, sends a command or asks for location")
            check(fixture.liveWindowStart == started && !fixture.controlEnabled && fixture.overlay == nil,
                  "park check does not enable controls or extend live polling")
            check(fixture.parkedForMonitor(at: Date()) == (state == "online"),"requires actual fresh park data")
            requests = []
        }
        do {
            let fixture = create()
            var dispatched:[Request] = []
            cabinFixture = (20.5,20.5,0,0)
            fixture.selectLive(.half)
            await settle(fixture)
            fixture.simulatedAction = { [weak fixture] t in
                dispatched.append(t.request)
                if dispatched.count == 1 {
                    fixture?.setCabin(.temperatures(22,21))
                    fixture?.setCabin(.temperatures(22.5,21))
                }
                switch t.request {
                case .temperatures(let a,let b): cabinFixture?.0=a; cabinFixture?.1=b
                case .setLevel(.leftSeat,"low"): cabinFixture?.2=1
                case .setLevel(.rightSeat,"medium"): cabinFixture?.3=2
                default: check(false,"unexpected control while batching")
                }
            }
            fixture.setCabin(.temperatures(21,21))
            fixture.setCabin(.temperatures(21.5,21))
            fixture.setCabin(.setLevel(.leftSeat,"high"))
            fixture.setCabin(.setLevel(.leftSeat,"low"))
            fixture.setCabin(.setLevel(.rightSeat,"medium"))
            await fixture.cabinWork?.value
            check(dispatched == [.temperatures(21.5,21),.setLevel(.leftSeat,"low"),
                                  .setLevel(.rightSeat,"medium"),.temperatures(22.5,21)],
                  "fleet: preserve distinct targets and only send the latest intent per seat after readback")
            check(!fixture.cabinInput.pending && fixture.vehicle.adjuster(.climate)?.value == 22.5 &&
                  fixture.vehicle.text(.leftSeat) == "low" && fixture.vehicle.text(.rightSeat) == "medium",
                  "fleet: optimistic draft replaced with actual measured temperatures and levels")
            check(auths == 0 && posts == 0 && !paths.contains("wake_up"), "no authentication or wake for normal heating")
            requests.removeAll()
            cabinFixture = nil
        }
        let g = create()
        g.refreshIfDue()
        check(requests.isEmpty && g.cachePlan.cadence == .manual, "general builds never opt into paid polling")
        g.selectLive(.half)
        await settle(g)
        check(paths == [sampleVIN,"vehicle_data"] && posts == 0, "server status precedes awake-only live data")
        check(!requests.last!.url!.absoluteString.contains("location_data"), "passive check excludes location")
        check(g.can(.change(.locked)) && g.can(.change(.climate)), "ready directly after verified fresh data")
        let cadence = try PropertyListEncoder().encode(g.cachePlan)
        let token = g.fleetToken!
        let restored = CachedRefresh.restore(token, from: cadence)
        check(restored.cadence == .half && restored.liveSuccess != nil, "local cadence and read timestamps saved")
        var other = token
        other.vin = "5YJ3E1EA0LF000002"
        check(CachedRefresh.restore(other, from: cadence).cadence == .manual, "live consent not carried to different car")
        other = token
        other.identity = "other"
        check(CachedRefresh.restore(other, from: cadence).cadence == .manual, "live consent not carried to different owner")
        let due = g.nextLiveDue
        check(abs(due.timeIntervalSince(g.cachePlan.liveAttempt!) - 30) < 0.1, "thirty second cadence")
        check(abs(g.heartbeatInterval(at: due.addingTimeInterval(-2)) - 2) < 0.1, "heartbeat aligns with deadline")
        requests.removeAll()
        g.refreshIfDue(at: due.addingTimeInterval(-0.2))
        check(requests.isEmpty && !g.automaticRead, "no early polling")
        g.refreshIfDue(at: due)
        g.refreshIfDue(at: due)
        await settle(g)
        check(paths == [sampleVIN,"vehicle_data"], "no double fetch on simultaneous ticks")
        requests = []
        g.life(.inactive)
        g.refreshIfDue(at: g.nextLiveDue)
        check(!g.automaticRead && requests.isEmpty, "no live data while inactive")
        g.life(.active)
        g.overlay = .manual
        g.refreshIfDue(at: g.nextLiveDue)
        check(!g.automaticRead, "sheets protect ongoing user operations")
        g.overlay = nil
        g.page = .planner
        g.refreshIfDue(at: g.nextLiveDue)
        check(!g.automaticRead, "planning context preserved")
        g.go(.climate)
        g.liveWindowStart = Date().addingTimeInterval(-61)
        g.refreshIfDue(at: g.nextLiveDue)
        check(!g.automaticRead && g.restingForSleep(at: Date()), "parked car rests after a minute")
        g.cachePlan.enabled = true
        g.cachePlan.lastAttempt = Date().addingTimeInterval(-310)
        g.validDevice = false
        g.controlEnabled = false
        g.vehicle.signedControl = false
        g.refreshIfDue()
        await settle(g)
        check(paths == ["vehicle_data_cached"] && g.vehicle.snapshotOnly, "quiet foreground uses cached data only")
        g.cachePlan.liveAttempt = .distantPast
        let quietStart = g.liveWindowStart
        check(!g.restingForSleep(at: quietStart.addingTimeInterval(59.99))
            && g.restingForSleep(at: quietStart.addingTimeInterval(60))
            && g.restingForSleep(at: quietStart.addingTimeInterval(-1)), "precise one minute bound and clock correction")
        g.go(.energy)
        g.pin("manual")
        g.go(.journeys)
        g.go(.climate)
        g.life(.inactive)
        g.life(.active)
        g.refreshIfDue()
        check(g.liveWindowStart == quietStart && g.restingForSleep(at: Date()) && !g.automaticRead,
              "app switch, tabs, overlays and camera cannot resume polling")
        g.resumeLive()
        g.resumeLive()
        check(!g.restingForSleep(at: g.lastClock), "resume publishes immediately even with two gesture callbacks")
        for _ in 0..<20 where !g.automaticRead && !g.vehicle.isFresh { await Task.yield() }
        await settle(g)
        check(g.vehicle.isFresh && g.controlEnabled, "interaction resumes fresh controls")
        check(paths == ["vehicle_data_cached",sampleVIN,"vehicle_data"], "double callback produced one status and one read")
        requests = []
        for key: Entity in [.climate, .locked, .start, .windows, .sentry, .defrost] {
            let t = try g.guardState.prepare(.change(key))
            check(!t.needsReview, "no app review for \(key.rawValue)")
        }
        for key: Entity in [.trunk, .frunk, .flash, .honk] {
            let t = try g.guardState.prepare(.change(key))
            check(t.needsReview, "review for irreversible \(key.rawValue)")
        }
        let opening = try g.guardState.prepare(.change(.trunk))
        check(opening.explanation.contains("am Fahrzeug") && opening.authenticate, "manual closure and device authentication")
        let temps = try g.guardState.prepare(.temperatures(21.0,21.5))
        check(!temps.needsReview, "temperature save is enough")
        g.useControl(.climate)
        g.useControl(.climate)
        check(g.overlay == nil, "direct climate without app sheet")
        await settle(g)
        check(commands.count == 1 && auths == 0 && g.vehicle.flag(.climate) == true, "one direct climate switch even on double tap")
        check(paths == [sampleVIN,"vehicle_data"] && posts == 0, "manual action triggers immediate GETs only")
        check(g.can(.change(.climate)) && g.vehicle.afterSubmission == false, "next toggle ready after automatic read")
        g.liveWindowStart = Date().addingTimeInterval(-61)
        check(g.restingForSleep(at:Date()), "HVAC does not extend the minute")
        requests = []
        staleOnce = true
        g.useControl(.climate)
        await settle(g)
        check(!g.restingForSleep(at:Date()), "an actual dispatch opens a fresh minute")
        check(commands.count == 2 && !climate && g.vehicle.flag(.climate) == false, "off acknowledged after stale response")
        check(paths == [sampleVIN,"vehicle_data",sampleVIN,"vehicle_data"] && posts == 0, "repeat reads once, never command")
        requests = []
        g.useControl(.locked)
        await settle(g)
        check(auths == 1 && !locked && g.vehicle.flag(.locked) == false, "unlock uses only device authentication")
        g.useControl(.locked)
        await settle(g)
        check(auths == 1 && locked && g.vehicle.flag(.locked) == true, "locking does not add a question")
        g.useControl(.trunk)
        guard case .command(let ref) = g.overlay else { throw SnowError("Missing trunk warning") }
        check(commands.count == 4 && ref.value.target == .trunk, "review precedes irreversible opening")
        g.cancelTicket()
        g.approve(ref.value, word:"")
        await settle(g)
        check(commands.count == 4 && g.overlay == nil, "cancelled trunk cannot be sent")
        requests = []
        g.useControl(.start)
        await settle(g)
        g.liveWindowStart = Date().addingTimeInterval(-61)
        check(g.vehicle.charging && g.restingForSleep(at:Date()), "charging cannot extend the minute")
        g.useControl(.start)
        await settle(g)
        check(!g.vehicle.charging, "stop also refreshes")
        moving = true
        g.refreshIfDue(at:g.nextLiveDue)
        await settle(g)
        g.liveWindowStart = Date().addingTimeInterval(-61)
        check(g.vehicle.driving && g.restingForSleep(at:Date()) && !g.can(.change(.locked)), "driving does not override pause or enable access")
        moving = false
        g.selectLive(.manual)
        requests = []
        g.useControl(.climate)
        await settle(g)
        check(paths == [sampleVIN,"vehicle_data"] && g.vehicle.flag(.climate) == true, "immediate readback even with interval off")
        staleAlways = true
        let sentBefore = commands.count
        requests = []
        g.useControl(.climate)
        await settle(g)
        check(commands.count == sentBefore+1 && paths.count == 4 && g.lastOutcome.contains("offen"), "bounded uncertain state stays honest")
        staleAlways = false
        requests = []
        reject = true
        g.useControl(.climate)
        await settle(g)
        check(commands.count == sentBefore+2 && paths.count == 2 && g.lastOutcome.contains("abgelehnt"), "negative ACK never repeated or hidden")
        reject = false
        requests = []
        commands = []
        carState = "asleep"
        let sleeping = create()
        sleeping.cachePlan.enabled = true
        sleeping.selectLive(.half)
        await settle(sleeping)
        check(paths == [sampleVIN,"vehicle_data_cached"] && posts == 0, "sleep only contacts Tesla status and cache")
        let tries = requests.count
        sleeping.refreshIfDue(at:Date().addingTimeInterval(31))
        await settle(sleeping)
        check(requests.count == tries, "no 30s polling while asleep")
        requests = []
        sleeping.useControl(.climate, desired: true)
        await settle(sleeping)
        check(sleeping.preparation?.step == .asleep && commands.isEmpty && posts == 0, "wake sheet before any control")
        guard let job = sleeping.preparation else { throw SnowError("Missing wake question") }
        sleeping.advancePreparation(job.id)
        sleeping.advancePreparation(job.id)
        await settle(sleeping)
        check(posts == 1 && commands.count == 1 && commands.first?.target == .climate, "one wake approval includes intended climate action")
        check(sleeping.vehicle.flag(.climate) == true && sleeping.overlay == nil, "wake ends on updated climate")
        check(paths == [sampleVIN,"wake_up","vehicle_data",sampleVIN,"vehicle_data"], "no additional confirmation or duplicate request")
        climate = false
        carState = "offline"
        requests = []
        sleeping.refreshIfDue(at: sleeping.nextLiveDue)
        await settle(sleeping)
        check(paths == [sampleVIN] && !sleeping.controlEnabled && !sleeping.vehicle.recentSleep, "offline stops live and never suggests wake")
        let throttle = create()
        code = 429
        requests = []
        throttle.selectLive(.half)
        await settle(throttle)
        throttle.refreshIfDue(at:Date().addingTimeInterval(300))
        await settle(throttle)
        check(requests.count == 1 && throttle.nextLiveDue.timeIntervalSinceNow > 800, "respect quota backoff on free and paid checks")
        let denied = create()
        code = 403
        requests = []
        denied.selectLive(.half)
        await settle(denied)
        check(denied.cachePlan.cadence == .manual && denied.cachePlan.failure == .denied, "revocation stops both loops")
        code = nil
        carState = "online"
        requests = []
        let cancelled = create()
        cancelled.selectLive(.half)
        let previousWork = cancelled.connectionWork
        cancelled.life(.background)
        await previousWork?.value
        check(!cancelled.automaticRead && requests.isEmpty, "no pending background GET")
        let tied = create()
        tied.selectLive(.half)
        await settle(tied)
        requests = []
        commands = []
        tied.simulatedAuthentication = { [weak tied] _ in
            tied?.life(.background)
            return true
        }
        tied.useControl(.locked)
        await settle(tied)
        check(commands.isEmpty && requests.isEmpty && !tied.controlEnabled, "biometric interruption invalidates intent")
        let changed = create()
        changed.selectLive(.half)
        await settle(changed)
        requests = []
        changed.simulatedAuthentication = { [weak changed] _ in
            changed?.credentials[Provider.tesla.rawValue]?.identity = "new-owner"
            return true
        }
        changed.useControl(.locked)
        await settle(changed)
        check(commands.isEmpty && requests.isEmpty, "owner change does not carry an unlock")
        let p = create()
        p.selectLive(.half)
        await settle(p)
        requests = []
        p.refreshIfDue(at:p.nextLiveDue)
        p.useControl(.climate)
        await settle(p)
        check(commands.count == 1 && paths == [sampleVIN, "vehicle_data"], "direct command takes priority over an automatic read")
    }
}

extension Check {
    // All network traffic is intercepted. An offline car, a sleeping car,
    // a disconnected phone and a cached snapshot are intentionally different.
    @MainActor static func testOfflineWake() async throws {
        var requests: [URLRequest] = []
        var commands: [String] = []
        var carState = "offline"
        var awakeAfterRequest = false
        var onlineAfterChecks = 0
        var climate = false
        var authenticated = false
        var code: Int?
        var vin = sampleVIN
        var paths: [String] {requests.map { $0.url!.lastPathComponent }}
        var wakes: Int {requests.filter{$0.httpMethod == "POST" && $0.url?.lastPathComponent=="wake_up"}.count}
        var reads: Int {paths.filter{$0=="vehicle_data"}.count}
        Transport.fixtureResponse = { req in
            requests.append(req)
            if let code { throw SnowError("offline fixture", status:code) }
            switch req.url?.lastPathComponent {
            case sampleVIN:
                if onlineAfterChecks > 0 {
                    onlineAfterChecks -= 1
                    if onlineAfterChecks == 0 { carState = "online" }
                }
                return ["response":["vin":vin,"state":carState]]
            case "wake_up":
                guard carState == "offline" else { throw SnowError("Unexpected wake") }
                if awakeAfterRequest { carState = "online" }
                return ["response":["vin":vin,"state":carState]]
            case "vehicle_data","vehicle_data_cached":
                if req.url!.lastPathComponent == "vehicle_data", carState != "online" { throw SnowError("Not online") }
                var car = completeControlData()
                var hvac = car["climate_state"] as! Fields
                hvac["is_climate_on"] = climate
                car["climate_state"] = hvac
                return ["response":car]
            default: throw SnowError("Unexpected access")
            }
        }
        defer {Transport.fixtureResponse = nil}
        func fresh() -> Garage {
            requests = []
            commands = []
            carState = "offline"
            awakeAfterRequest = false
            onlineAfterChecks = 0
            climate = false
            code = nil
            vin = sampleVIN
            authenticated = false
            let g = preparationGarage(.climate)
            g.ready = true
            g.simulatedAuthentication = { _ in authenticated = true; return true }
            g.simulatedAction = { t in
                commands.append(t.service)
                if t.target == .climate {climate = t.service == "turn_on"}
            }
            return g
        }
        func settle(_ g: Garage) async {
            await g.preparationWork?.value
            await g.commandWork?.value
            await g.connectionWork?.value
            await g.connectionWork?.value
        }
        func failed(_ g: Garage) -> Bool {
            if case .failed = g.preparation?.step {return true}
            return false
        }
        let display = fresh()
        display.cachePlan.enabled = true
        display.selectLive(.half)
        await settle(display)
        check(paths == [sampleVIN,"vehicle_data_cached"] && display.reportedOffline && display.recentOffline, "offline proof survives a cloud snapshot")
        check(!display.vehicle.recentSleep && display.overlay == nil && !display.canArmControl, "offline neither sleep nor permission")
        check(!display.can(.change(.wake)) && !display.can(.change(.locked)), "no generic wake or lock ticket")
        display.beginPreparation()
        guard let passive = display.preparation else { throw SnowError("Missing offline prompt") }
        check(passive.step == .offline && passive.pendingAction == nil && wakes == 0, "offline connection prompt has no hidden action")
        display.cancelPreparation(passive.id)
        display.advancePreparation(passive.id)
        await settle(display)
        check(wakes == 0 && commands.isEmpty && display.overlay == nil, "cancel is final, even with late callbacks")
        display.useControl(.climate, desired:true)
        guard let climateJob = display.preparation else { throw SnowError("Missing climate intent") }
        check(climateJob.step == .offline && climateJob.pendingAction == L("Klima einschalten"), "the intended result is visible")
        awakeAfterRequest = true
        display.advancePreparation(climateJob.id)
        display.advancePreparation(climateJob.id)
        await settle(display)
        check(wakes == 1 && reads == 2 && commands == ["turn_on"] && !authenticated, "one offline wake, one climate action, one automatic refresh")
        check(display.vehicle.flag(.climate) == true && !display.reportedOffline && display.overlay == nil && display.controlEnabled, "verified new status is visible")
        let only = fresh()
        only.fetch(.status)
        await settle(only)
        check(only.recentOffline && paths == [sampleVIN] && only.overlay == nil, "manual status is also read-only")
        only.beginPreparation()
        awakeAfterRequest = true
        only.advancePreparation(only.preparation!.id)
        await settle(only)
        check(wakes == 1 && reads == 1 && only.vehicle.isFresh && commands.isEmpty, "plain offline wake does not turn on climate")
        let never = fresh()
        never.useControl(.climate, desired:true)
        await settle(never)
        check(never.preparation?.step == .offline && reads == 0 && wakes == 0, "unreachable car offers one explicit attempt")
        never.advancePreparation(never.preparation!.id)
        await settle(never)
        check(wakes == 1 && paths.count == 7 && failed(never) && reads == 0 && commands.isEmpty, "no reception has a strict single-wake limit")
        let old = never.preparation!.id
        never.advancePreparation(old)
        never.cancelPreparation(old)
        carState = "online"
        never.selectLive(.half)
        await settle(never)
        check(never.nextLiveDue > Date() && reads == 0 && wakes == 1 && commands.isEmpty,
              "after timeout wait for normal status interval and do not retry")
        // The regular recovery interval exceeds the one-minute window.
        // Expire the simulated cooldown, then explicitly resume.
        never.refreshIfDue(at: never.nextLiveDue)
        check(!never.automaticRead && reads == 0, "offline timer cannot override the quiet minute")
        never.nextPresenceCheck = .distantPast
        never.cachePlan.liveAttempt = .distantPast
        never.resumeLive()
        await settle(never)
        check(never.vehicle.isFresh && reads == 1 && paths.suffix(2) == [sampleVIN, "vehicle_data"],
              "next due check reads fresh data after recovery")
        check(commands.isEmpty && wakes == 1 && !climate && !authenticated,
              "never resume timed-out intent when connectivity returns")
        let slow = fresh()
        slow.useControl(.climate, desired:true)
        await settle(slow)
        onlineAfterChecks = 3
        slow.advancePreparation(slow.preparation!.id)
        await settle(slow)
        check(wakes == 1 && reads == 2 && climate && commands == ["turn_on"], "delayed reconnection performs exactly once")
        let moved = fresh()
        moved.useControl(.climate, desired:true)
        await settle(moved)
        climate = true
        awakeAfterRequest = true
        moved.advancePreparation(moved.preparation!.id)
        await settle(moved)
        check(wakes == 1 && reads == 1 && commands.isEmpty && climate, "already reached state not inverted")
        let review = fresh()
        review.go(.control)
        review.useControl(.trunk)
        await settle(review)
        awakeAfterRequest = true
        review.advancePreparation(review.preparation!.id)
        await settle(review)
        if case .command(let ref) = review.overlay {
            check(ref.value.target == .trunk && ref.value.needsReview && commands.isEmpty && !authenticated, "opening still requires review after waking")
        } else {check(false,"missing manual closure alert after waking")}
        let leave = fresh()
        leave.useControl(.climate, desired:true)
        await settle(leave)
        let oldProof = leave.preparation!.id
        leave.life(.background)
        leave.life(.active)
        leave.advancePreparation(oldProof)
        await settle(leave)
        check(wakes == 0 && !leave.recentOffline && leave.overlay == nil && commands.isEmpty, "background invalidates offline proof and intent")
        let expiry = fresh()
        expiry.useControl(.climate, desired:true)
        await settle(expiry)
        let proof = expiry.offlineObservation!
        check(!proof.matches(expiry.fleetToken,within:90,at:proof.checked.addingTimeInterval(90)), "proof expires before send")
        check(!proof.matches(expiry.fleetToken,within:90,at:proof.checked.addingTimeInterval(-1)), "future date cannot authorize")
        expiry.offlineObservation = nil
        expiry.advancePreparation(expiry.preparation!.id)
        await settle(expiry)
        check(failed(expiry) && wakes == 0 && commands.isEmpty, "cleared proof cannot wake a vehicle")
        for field in 0...2 {
            let mismatch = fresh()
            mismatch.useControl(.climate, desired:true)
            await settle(mismatch)
            switch field {
            case 0: mismatch.credentials[Provider.tesla.rawValue]?.vin = "5YJ3E1EA0LF000002"
            case 1: mismatch.credentials[Provider.tesla.rawValue]?.identity = "other"
            default: mismatch.signingID = "another-key"
            }
            mismatch.advancePreparation(mismatch.preparation!.id)
            await settle(mismatch)
            check(wakes == 0 && reads == 0 && commands.isEmpty, "credentials changed before offline wake \(field)")
        }
        for status in [401,403,408,429,503] {
            let denied = fresh()
            code = status
            denied.useControl(.climate, desired:true)
            await settle(denied)
            check(failed(denied) && wakes == 0 && !denied.reportedOffline, "HTTP error never a server observation \(status)")
        }
        let wrongVIN = fresh()
        vin = "5YJ3E1EA0LF000002"
        wrongVIN.useControl(.climate, desired:true)
        await settle(wrongVIN)
        check(failed(wrongVIN) && wakes == 0 && !wrongVIN.reportedOffline, "unexpected VIN cannot grant wake consent")
        let wrongReply = fresh()
        wrongReply.useControl(.climate, desired:true)
        await settle(wrongReply)
        vin = "5YJ3E1EA0LF000002"
        awakeAfterRequest = true
        wrongReply.advancePreparation(wrongReply.preparation!.id)
        await settle(wrongReply)
        check(failed(wrongReply) && wakes == 1 && reads == 0 && commands.isEmpty, "unexpected wake VIN refuses follow-up")
    }
}

extension Check {
    @MainActor static func testVehiclePulse() async throws {
        let g = preparationGarage(.overview)
        let token = g.fleetToken!
        let now = Date()
        func snapshot(_ age: Double = 0, cached:Bool = false, firmware:String? = "2026.40.4",
                      status:String? = nil, release:String? = nil, charging:String = "Charging") throws -> Telemetry {
            var data = sampleData()
            let date = now.addingTimeInterval(-age).timeIntervalSince1970*1000
            var body:Fields = ["timestamp":date, "locked":true]
            if let firmware { body["car_version"] = firmware + " abcdef" }
            if let status {
                var update:Fields = ["status":status,"install_perc":33,"download_perc":22]
                if let release { update["version"] = release }
                body["software_update"] = update
            }
            data["vehicle_state"] = body
            var charge = data["charge_state"] as! Fields
            charge["charging_state"] = charging
            charge["timestamp"] = date
            data["charge_state"] = charge
            var v = try Fleet.decode(data,expected:token.vin,cached:cached,location:false)
            v.owner = token.identity!
            return v
        }
        g.restorePulses(token)
        check(!g.firmwarePulse.receipt.enabled,"notifications require a device opt-in")
        g.firmwarePulse.receipt.enabled = true
        let cached = try snapshot(5,cached:true,status:"downloading_wifi_wait",release:"2026.44.3 fc")
        g.vehicle = cached
        g.observeVehicle(cached,token:token)
        check(g.cableWelcome && g.lastCharge?.level == 62 && g.lastCharge?.cached == true,"recent cache can stage opening")
        check(!g.vehicle.charging && !g.validDevice && !g.can(.change(.start)), "observation grants no control")
        check(g.releaseBanner?.phase == .wifi && g.releaseBanner?.version == "2026.44.3","vehicle-specific cached update first seen")
        let first = g.firmwarePulse.pending!
        g.firmwarePulse.markDelivered(first)
        g.playCableWelcome()
        check(g.shot == .port && g.replay && !g.cableWelcome,"only one opening")
        g.pin("manual")
        check(g.chargeReturn == nil && !g.replay,"gesture cancels cable auto-return")
        let cameraID = g.serial
        g.replayDemoCable()
        check(!g.canReplayDemoCable && !g.replay && g.serial == cameraID,"manual replay blocked on linked cars")
        g.camera(.port)
        check(!g.replay,"plain port camera never replays a connected cable")
        let sample = try snapshot(4,status:"downloading",release:"2026.44.3")
        g.observeVehicle(sample,token:token)
        check(g.releaseBanner?.percent == 22 && g.firmwarePulse.pending == nil,"no repeat on download")
        g.observeVehicle(cached,token:token)
        check(g.releaseBanner?.phase == .downloading && !g.cableWelcome,"older cache cannot rewind download or replay")
        let mid = try snapshot(3,status:"installing",release:"2026.44.3")
        g.observeVehicle(mid,token:token)
        check(g.releaseBanner?.percent == 33 && g.firmwarePulse.pending == nil,"no repeat on installation")
        let finished = try snapshot(2,firmware:"2026.44.3",status:"")
        g.observeVehicle(finished,token:token)
        check(g.releaseBanner?.phase == .installed && g.firmwarePulse.pending == nil,"already announced installation")
        g.dismissRelease()
        check(g.releaseBanner == nil && g.firmwarePulse.latest?.phase == .installed,"dismiss does not erase the software page")
        let data = try PropertyListEncoder().encode(g.firmwarePulse.receipt)
        var restored = FirmwarePulse.restore(binding:g.cachePlan.binding,token:token,data:data,now:now)
        restored.absorb(finished,now:now)
        check(restored.pending == nil && restored.banner(at:now) == nil,"receipt survives relaunch")
        let upgrade = try snapshot(1,firmware:"2026.48.1",status:"")
        restored.absorb(upgrade,now:now)
        check(restored.pending?.phase == .installed && restored.pending?.version == "2026.48.1","upgrade discovered after parking offline")
        var baseline = FirmwarePulse.restore(binding:g.cachePlan.binding,token:token,data:nil,now:now)
        baseline.receipt.enabled = true
        baseline.absorb(upgrade,now:now)
        check(baseline.pending == nil && baseline.banner(at:now) == nil,"initial installed version is not an update")
        let noVersion = try snapshot(0,status:"available")
        baseline.absorb(noVersion,now:now)
        check(baseline.pending?.phase == .available,"offer without name still notifies")
        baseline.markDelivered(baseline.pending!)
        let explained = try snapshot(0,status:"scheduled",release:"2026.52.9")
        baseline.absorb(explained,now:now)
        check(baseline.pending == nil && baseline.latest?.phase == .scheduled,"late version number is not another update")
        let historic = try snapshot(4200,cached:true,status:"available",release:"2026.52.9")
        var delayed = FirmwarePulse()
        delayed.absorb(historic,now:now)
        check(delayed.pending == nil && delayed.banner(at:now)?.cached == true,"stale update is dated, never a fresh alert")
        var bad = try snapshot(0,status:"arbitrary",release:"2026.44.5")
        check(FirmwareReading(bad,now:now)?.phase == .unknown && bad.flag(.software) == nil,"unknown is not an offer")
        bad[.software]?.updated = now.addingTimeInterval(30)
        check(FirmwareReading(bad,now:now) == nil,"future timestamp refused")
        var other = try snapshot(0,status:"available",release:"2026.52.9",charging:"Disconnected")
        other.owner = "other"
        g.observeVehicle(other,token:token)
        check(g.releaseBanner == nil && g.lastCharge?.charging == true,"wrong account cannot affect UI or alerts")
        g.vehicle = Telemetry(source:.tesla)
        g.setSelectionInfo()
        let fallback = EnergyReadout(g)
        check(fallback.level == 62 && fallback.power == 7 && !fallback.active && fallback.last,"short interruption keeps dated energy")
        check(!g.visibleCar.charging && g.visibleCar[.battery] == nil && !g.can(.change(.start)),"no fallback in vehicle command path")
        check(g.energyPulse.display(at:now.addingTimeInterval(301)) == nil,"old display expires")
        let stopped = try snapshot(1,charging:"Disconnected")
        g.observeVehicle(stopped,token:token)
        check(g.lastCharge?.plugged == false && g.energyPulse.marker == nil,"confirmed disconnect clears marker")
        let resumed = try snapshot()
        g.vehicle = resumed
        g.observeVehicle(resumed,token:token)
        check(g.cableWelcome,"new session can play")
        g.vehicle.connected = false
        check(!g.cableWelcome && g.lastCharge != nil,"a lost link can preserve the reading without starting a flyover")
        g.vehicle = resumed
        g.look.reduce = true
        check(!g.cableWelcome,"respects motion preferences")
        g.look.reduce = false
        g.sceneActive = false
        check(!g.cableWelcome,"will not consume in background")
        g.sceneActive = true
        var conflict = resumed
        conflict[.plugged]?.state = "off"
        g.observeVehicle(conflict,token:token)
        check(g.lastCharge == nil && !g.cableWelcome,"conflict hides cable")
        let ble:Fields = ["vehicle_state":["timestamp":now.timeIntervalSince1970*1000,
            "software_update":["status":"available","version":"2026.52.5"]] as Fields]
        let bleData = try JSONSerialization.data(withJSONObject:ble)
        let projected = NearbySample(kind:.software,data:bleData,token:token,now:now)
        check(projected?.car.values.count == 1 && projected?.car[.software]?.isOn == true,"BLE offer without car_version")
        var radio = NearbyReadings()
        if let projected { check(!radio.accept(projected,for:token),"software alone cannot keep Bluetooth live") }
        var plan = NearbySchedule()
        for kind in [NearbyKind.body,.drive,.climate,.doors,.charge,.tires] { plan.record(kind,at:now,available:true) }
        check(plan.next(at:now,driving:false,active:true,software:true) == .software,"optional update uses free slot")
        check(plan.next(at:now,driving:true,active:true,software:true) == nil,"no optional checks during motion")
        check(plan.next(at:now,driving:false,active:false,software:true) == nil,"no background BLE software request")
        plan.record(.software,at:now,available:false)
        check(plan.next(at:now,driving:false,active:true,software:true) == nil,"unsupported software rate limited")
        plan.delayed(.charge,at:now)
        check(plan.next(at:now.addingTimeInterval(1),driving:false,active:true) == nil,"no immediate repeated reads")
        check(plan.next(at:now.addingTimeInterval(1.7),driving:false,active:true) == .charge,"short recovery on first timeout")
        plan.delayed(.charge,at:now.addingTimeInterval(1.7))
        check(plan.next(at:now.addingTimeInterval(3.5),driving:false,active:true) != .charge,"one retry only")
        check(plan.next(at:now.addingTimeInterval(9),driving:false,active:true) == .body,"sleep probe always first")
        g.clearPulses()
        check(g.lastCharge == nil && g.releaseBanner == nil,"account reset")
    }
}

extension Check {
    @MainActor static func testInstallOffer() async throws {
        let version = "2026.48.5"
        let g = preparationGarage(.software)
        let token = g.fleetToken!
        var stage = "available"
        var keeper = "off"
        var intended = version
        var position = "P"
        var seen = 0, signed = 0, prompted = 0, posts = 0
        var allow = false
        var uncertain = false
        func row() -> Fields {
            var data = completeControlData()
            let t = Date().timeIntervalSince1970*1000
            data["vehicle_state"] = ["timestamp":t,"locked":true,"df":0,"car_version":"2026.40.4 xyz",
                "software_update":["status":stage,"download_perc":100,"version":intended] as Fields] as Fields
            data["drive_state"] = ["timestamp":t,"shift_state":position,"speed":0] as Fields
            data["climate_state"] = ["timestamp":t,"climate_keeper_mode":keeper,"is_climate_on":false] as Fields
            return data
        }
        func car(_ cached:Bool=false) throws -> Telemetry {
            var c = try Fleet.decode(row(),expected:sampleVIN,cached:cached,location:false)
            c.owner = token.identity!
            c.signedControl = !cached
            return c
        }
        let direct = try car()
        var gate = SessionGuard(vehicle:direct,generation:UUID(),canControl:true)
        let ticket = try gate.prepare(.installFirmware(version))
        check(ticket.authenticate && ticket.needsReview && ticket.checkWord == nil && ticket.radioLink == nil,
              "OTA has a review and a device check")
        check((try? TeslaJob.make(ticket,vehicle:direct)) == .init(name:"scheduleFirmware",value:120),"fixed two-minute offset")
        check((try? gate.prepare(.change(.software))) == nil,"no generic software toggle")
        check((try? gate.prepare(.installFirmware("2026.44.7"))) == nil,"release version is pinned")
        gate.now = Date().addingTimeInterval(36)
        check((try? gate.validate(ticket,word:"")) == nil,"installation review expires even before other controls")
        gate.now = Date()
        gate.vehicle = try car(true)
        check((try? gate.prepare(.installFirmware(version))) == nil,"cache cannot authorize scheduling")
        for value in ["D","R","N",""] {
            position = value
            gate.vehicle = try car()
            check((try? gate.prepare(.installFirmware(version))) == nil,"unconfirmed park " + value)
        }
        position = "P"
        for value in ["dog","camp","on","unknown"] {
            keeper = value
            gate.vehicle = try car()
            check((try? gate.prepare(.installFirmware(version))) == nil,"cabin hold excludes update " + value)
        }
        keeper = "off"
        g.restorePulses(token)
        g.firmwarePulse.receipt.enabled = true
        for value in ["downloading","downloading_wifi_wait","scheduled","installing",""] {
            stage = value
            gate.vehicle = try car()
            check((try? gate.prepare(.installFirmware(version))) == nil,"download and schedule states are not installation offers")
        }
        var delivery = g.firmwarePulse
        stage = "downloading"
        let progress = try car(true)
        delivery.absorb(progress,now:Date())
        check(delivery.pending?.percent == 100 && delivery.pending?.installOffer == nil,"100 percent still downloading")
        if let pending = delivery.pending { delivery.markDelivered(pending); delivery.receipt.dismissed = delivery.bannerID(pending) }
        stage = "available"
        let offered = try car(true)
        var rapid = g.firmwarePulse
        rapid.absorb(progress,now:Date())
        let underway = rapid.pending!
        rapid.absorb(offered,now:Date())
        rapid.completeDelivery(underway,now:Date())
        check(rapid.pending?.installOffer == version, "installation offer arriving during the first alert survives")
        rapid.completeDelivery(rapid.pending!,now:Date())
        rapid.absorb(offered,now:Date())
        check(rapid.pending == nil && rapid.receipt.readyAlerts.count == 1 && rapid.receipt.announced.count == 1,
              "only the two requested alerts after a rapid transition")
        delivery.absorb(offered,now:Date())
        check(delivery.pending?.installOffer == version && delivery.banner(at:Date())?.installOffer == version,
              "new installation alert despite dismissed download")
        if let pending = delivery.pending { delivery.markDelivered(pending) }
        let save = try PropertyListEncoder().encode(delivery.receipt)
        delivery = FirmwarePulse.restore(binding:g.cachePlan.binding,token:token,data:save,now:Date())
        delivery.absorb(offered,now:Date())
        check(delivery.pending == nil,"ready notification deduplicated across process restarts")
        stage = "downloading"
        delivery.absorb(try car(),now:Date())
        check(delivery.pending == nil,"no notification on repeated download stages")
        stage = "available"
        g.vehicle = try car(true)
        g.observeVehicle(g.vehicle,token:token)
        Transport.fixtureResponse = { req in
            if req.httpMethod == "POST" { posts += 1; throw CancellationError() }
            switch req.url?.lastPathComponent {
            case sampleVIN: return ["response":["vin":sampleVIN,"state":"online"]]
            case "vehicle_data":
                seen += 1
                return ["response":row()]
            default: throw CancellationError()
            }
        }
        defer { Transport.fixtureResponse = nil }
        g.simulatedAuthentication = { _ in prompted += 1; return allow }
        g.simulatedAction = { request in
            guard request.request == .installFirmware(version) else { throw CancellationError() }
            signed += 1
            if uncertain { throw SnowError("test timeout") }
            stage = "scheduled"
        }
        g.beginPreparation(for:.software)
        await g.preparationWork?.value
        guard case .command(let ref) = g.overlay else { check(false,"live check produces review"); return }
        check(seen == 1 && signed == 0 && prompted == 0, "preflight does not execute")
        g.approve(ref.value,word:"")
        await g.commandWork?.value
        check(prompted == 1 && signed == 0,"denied authentication")
        g.cancelTicket()
        intended = "2026.48.7"
        g.beginPreparation(for:.software)
        await g.preparationWork?.value
        check(signed == 0 && g.overlay == nil, "changed release is never substituted")
        intended = version
        g.observeVehicle(try car(),token:token)
        allow = true
        g.beginPreparation(for:.software)
        await g.preparationWork?.value
        guard case .command(let approved) = g.overlay else { check(false,"review current version");return }
        g.approve(approved.value,word:"")
        g.approve(approved.value,word:"")
        await g.commandWork?.value
        await g.connectionWork?.value
        await g.connectionWork?.value
        check(signed == 1 && prompted == 2 && posts == 0, "only a single approved simulated command, no POST")
        check(g.firmwarePulse.latest?.phase == .scheduled && g.installCandidate == nil,"fresh scheduled readback")
        stage = "available"
        uncertain = true
        g.observeVehicle(try car(),token:token)
        g.beginPreparation(for:.software)
        await g.preparationWork?.value
        guard case .command(let uncertainReview) = g.overlay else { check(false,"uncertain-response fixture");return }
        g.approve(uncertainReview.value,word:"")
        await g.commandWork?.value
        await g.connectionWork?.value
        g.refreshIfDue()
        await g.connectionWork?.value
        check(signed == 2 && posts == 0 && g.installAttempt?.uncertain == true && g.installCandidate == nil,
              "ambiguous result never repeats the installation")
    }
}

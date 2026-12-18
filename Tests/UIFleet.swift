// Only compiled for the disposable, network-isolated UI test bundle.
#if VOLTLANE_UI_TEST && targetEnvironment(simulator)
import Foundation

@MainActor extension Garage {
    func installSimulatedFleet() -> Bool {
        guard Bundle.main.bundleIdentifier == "org.example.voltlane.garagetests",
              let scenario = ProcessInfo.processInfo.environment["VOLTLANE_SIMULATED_CAR"]
                ?? UserDefaults.standard.string(forKey:"fixture.car"),
              ["install","chargeWelcome","cachedUpdate","savedDownload","lostCharge","depart", "sleep", "partial", "studio", "quiet", "cadence", "offline", "display", "forward", "reverse", "pair", "commute", "nearby", "expiry", "search", "linked", "monitor", "noPark", "driver", "localDrive"].contains(scenario) else { return false }
        let vin = "5YJ3E1EA0LF000001"
        let token = SessionToken(
            provider: .tesla, access: "memory-only-test", refresh: "not-a-session", expires: .distantFuture,
            clientID: "test", region: Transport.europe, vin: vin, location: scenario == "depart", scopeCommands: true,
            keyFingerprint: "fixture-key", selectionName: "Aurora", identity: "fixture-a")
        var climateOn = false
        var locked = true
        var trunk = 0
        var plannedUpdate = false
        var departures: [Fields] = []
        var zones = (20.5, 21.0)
        simulatedAuthentication = { _ in true }
        simulatedAction = { ticket in
            switch ticket.target {
            case .software:
                guard scenario == "install", !plannedUpdate, ticket.request == .installFirmware("2026.44.3"),
                      ticket.authenticate, ticket.needsReview else { throw CancellationError() }
                plannedUpdate = true
            case .plans:
                guard scenario == "depart", case .plan(.create(let p)) = ticket.request,
                      p.timing == .morning, departures.isEmpty else { throw CancellationError() }
                departures = [["id": Int(p.token), "enabled": true, "one_time": false, "days_of_week": 62,
                    "precondition_time": 450, "latitude": p.place.lat, "longitude": p.place.lon]]
            case .climate:
                if case .temperatures(let l, let r) = ticket.request { zones = (l, r) }
                else { climateOn = ticket.service == "turn_on" }
            case .locked: locked = ticket.service == "lock"
            case .trunk: trunk = 1
            default: throw CancellationError()
            }
        }
        let data: (Bool) -> Fields = { partial in
            let now = Date().timeIntervalSince1970 * 1000
            var data: Fields = ["vin": vin, "state": "online","display_name":"Aurora",
                "charge_state":["timestamp":now,"battery_level":71,"battery_range":181.0,
                    "charge_limit_soc":90,"charging_state":"Disconnected","charge_port_door_open":false]]
            if !partial {
                data["drive_state"] = ["timestamp":now,"shift_state":NSNull(),"speed": NSNull()]
                data["vehicle_state"] = ["timestamp":now,"locked":locked,"df":0,"pf":0,"dr":0,"pr":0,"ft":0,"rt":trunk,
                    "fd_window":0,"fp_window":0,"rd_window":0,"rp_window":0,"sentry_mode":false]
                if scenario == "depart" {
                    data["location_data"] = ["timestamp":now,"latitude":52.52,"longitude":13.405]
                    data["preconditioning_schedule_data"] = ["precondition_schedules":departures]
                    data["charge_schedule_data"] = ["charge_schedules":[Fields]()]
                }
                data["climate_state"] = ["timestamp":now,"is_climate_on":climateOn,"driver_temp_setting":zones.0,
                    "passenger_temp_setting":zones.1,"defrost_mode":0,"climate_keeper_mode":"off",
                    "inside_temp":17.5,"outside_temp":8.0,"seat_heater_left":0,"seat_heater_right":0]
            }
            if scenario == "install" {
                data["drive_state"] = ["timestamp":now,"shift_state":"P","speed":0] as Fields
                data["vehicle_state"] = ["timestamp":now,"locked":true,"df":0,"car_version":"2026.40.4",
                    "software_update":["status":plannedUpdate ? "scheduled":"available","version":"2026.44.3"]] as Fields
            }
            return data
        }
        var awake = scenario != "sleep" && scenario != "offline" && scenario != "depart"
        var liveReads = 0
        Transport.fixtureResponse = { req in
            switch req.url?.lastPathComponent {
            case vin: return ["response":["vin":vin,"state": awake ? "online" : scenario == "offline" ? "offline" : "asleep"]]
            case "wake_up":
                guard !awake else { throw CancellationError() }
                awake = true
                return ["response":["vin":vin,"state":scenario == "offline" ? "online" : "asleep"]]
            case "vehicle_data":
                guard awake else { throw CancellationError() }
                if req.url?.query == "endpoints=vehicle_config" {
                    return ["response":["vin":vin,"vehicle_config":["exterior_color":"DeepBlue","wheel_type":"UberTurbine20Gunpowder",
                          "interior_trim_type":"White","exterior_trim_type":"SatinBlack","spoiler_type":"Passive"]]]
                }
                liveReads += 1
                // A change made outside VoltLane appears on the second live read.
                if scenario == "cadence" { locked = liveReads < 2 }
                return ["response":data(scenario == "partial" && req.url?.query != nil)]
            case "vehicle_data_cached": return ["response":data(true)]
            default: throw CancellationError()
            }
        }
        ready = true
        welcome = false
        credentials[Provider.tesla.rawValue] = token
        signingID = token.keyFingerprint
        fleetSaved = true
        look = Look()
        look.wheels = "292A30"
        look.accent = "F1F4FA"
        look.environment = .graphite
        cachePlan = CachedRefresh.restore(token, from: nil)
        vehicle = try! Fleet.decode(data(true),expected:vin,cached:scenario != "partial",location:false)
        setSelectionInfo()
        restorePlateIfNeeded()
        if scenario == "partial" {
            validDevice = true
            vehicle.signedControl = true
            controlEnabled = true
        }
        go(scenario == "partial" ? .control : scenario == "sleep" || scenario == "quiet" ? .climate : .overview)
        if scenario == "depart" { go(.planner) }
        if scenario == "install" {
            shareDisplay(vehicle,for:token)
            go(.software)
        }
        if scenario == "offline" {
            cachePlan.live = .half
            go(.climate)
        }
        if scenario == "forward" || scenario == "reverse" {
            var example = data(false)
            let forward = scenario == "forward"
            example["drive_state"] = ["timestamp": Date().timeIntervalSince1970*1000,
                "shift_state": forward ? "D" : "R", "speed": forward ? 42 : 3] as Fields
            vehicle = try! Fleet.decode(example,expected:vin,cached:false,location:false)
            setSelectionInfo()
        }
        if scenario == "pair" {
            hasPair = true
            pairEnabled = true
            syncDate = Date()
            linkPhase = .connected
            go(.connections)
        }
        if ["commute", "nearby", "expiry", "search", "linked", "monitor", "noPark", "driver", "localDrive"].contains(scenario) {
            // Completely synthetic, simulator only. Use actual ActivityKit and
            // the same projection, expiry and view code as the real iPhone.
            defaults.removeObject(forKey:"voltlane.dismissed.status")
            defaults.removeObject(forKey: StatusOptions.key)
            DashboardStore.store(nil)
            DisplayPublisher.shared.attach(self)
            var o = statusOptions
            o.activities = true
            o.widgets = true
            o.nearby = true
            if scenario == "driver" || scenario == "localDrive" { o.driverCommands = true; o.driverKey = true }
            DisplayPublisher.shared.change(o,app:self)
            if scenario == "monitor" || scenario == "noPark" {
                var sample = data(false)
                if scenario == "noPark" {
                    sample["drive_state"] = ["timestamp": Date().timeIntervalSince1970*1000,
                                            "shift_state":"D", "speed": 42] as Fields
                }
                vehicle = try! Fleet.decode(sample,expected:vin,cached:false,location:false)
                setSelectionInfo()
                nearbyPhase = .denied
                go(.overview)
            }
            if scenario == "search" || scenario == "linked" {
                go(.overview)
                nearbyPhase = scenario == "search" ? .notFound : .systemCandidate
                var previous = NearbyHistory(session: o.session)
                previous.authenticated(UUID(), at: Date().addingTimeInterval(-3600))
                previous.record(.interrupted, at: Date().addingTimeInterval(-3540))
                nearbyHistory = previous
            }
            if scenario == "driver" || scenario == "localDrive" {
                nearbyKey = .verified
                driverLink = UUID()
                simulatedRadio = { [weak self] ticket, job in
                    guard let self else { return .cancelled }
                    switch job.name {
                    case "heat", "off":
                        climateOn = job.name == "heat"
                        self.syntheticGroup(.climate,["is_climate_on":climateOn,"inside_temp":13.0,"outside_temp":4.0,
                                "driver_temp_setting":20.0,"passenger_temp_setting":20.0,"climate_keeper_mode":"off"])
                    case "lock", "unlock":
                        locked = job.name == "lock"
                        self.syntheticGroup(.doors, ["locked":locked,"df":false,"pf":false,"dr":false,"pr":false,"rt":false,"ft":false])
                    default: return .rejected
                    }
                    return .accepted
                }
                simulatedAction = { _ in throw SnowError("wrong route") }
                Transport.fixtureResponse = { _ in throw SnowError("unexpected Fleet call") }
            }
            if scenario == "localDrive" {
                go(.overview)
                credentials[Provider.tesla.rawValue]?.expires = .distantPast
                vehicle.connected = false
                Task { [weak self] in
                    for frame in 0..<90 {
                        guard let self, self.statusOptions.nearby == true else { return }
                        let parked = self.page == .control
                        let mph:Double = parked ? 0 : (frame < 5 ? 12.43 : 93.2)
                        self.syntheticGroup(.drive, ["shift_state":parked ? "P" : "D","speed":mph])
                        self.syntheticGroup(.charge,["battery_level":65,"battery_range":163,"charge_limit_soc":90,
                                                    "charging_state":"Disconnected"])
                        self.syntheticGroup(.doors, ["locked":false,"df":parked,"pf":false,"dr":false,"pr":false,"rt":parked,"ft":false])
                        self.syntheticGroup(.climate,["is_climate_on":true,"inside_temp":21.5,"outside_temp":4.0,
                                                     "driver_temp_setting":21.0,"climate_keeper_mode":"off"])
                        do { try await Task.sleep(for:.seconds(1)) } catch { return }
                    }
                }
            }
            if scenario == "nearby" || scenario == "driver" {
                go(.overview)
                Task { [weak self] in
                    for _ in 0..<90 {
                        guard let self, self.statusOptions.nearby == true else { return }
                        self.syntheticGroup(.drive,["shift_state":"P","speed":0])
                        self.syntheticGroup(.charge,["battery_level":71,"battery_range":180,"charge_limit_soc":90,
                                                   "charging_state":"Disconnected"])
                        self.syntheticGroup(.doors,["locked":locked,"df":false,"pf":false,"dr":false,"pr":false,"rt":false,"ft":false])
                        self.syntheticGroup(.climate,["is_climate_on":scenario == "nearby" || climateOn,"inside_temp":13.0,"outside_temp":4.0,
                                                     "driver_temp_setting":20.0,"climate_keeper_mode":"off"])
                        do { try await Task.sleep(for:.seconds(2)) } catch { return }
                    }
                }
            }
        }
        if ["chargeWelcome","cachedUpdate","savedDownload","lostCharge"].contains(scenario) {
            var frame = data(false)
            let cached = scenario == "cachedUpdate" || scenario == "savedDownload"
            let time = Date().addingTimeInterval(cached ? -185 : -2).timeIntervalSince1970*1000
            frame["charge_state"] = ["timestamp":time,"charging_state":"Charging","battery_level":71,
                "charge_limit_soc":90,"battery_range":181.0,"charger_power":11,"charge_rate":32.0,
                "minutes_to_full_charge":74,"charge_energy_added":17.4,"charge_port_door_open":true] as Fields
            var body = frame["vehicle_state"] as! Fields
            body["timestamp"] = time
            body["car_version"] = "2026.40.4 abc"
            body["software_update"] = ["status":scenario == "cachedUpdate" ? "downloading_wifi_wait":"downloading",
                                        "version":"2026.44.3","download_perc":42] as Fields
            frame["vehicle_state"] = body
            vehicle = try! Fleet.decode(frame,expected:vin,cached:cached,location:false)
            setSelectionInfo()
            validDevice = !cached
            vehicle.signedControl = !cached
            controlEnabled = !cached
            shareDisplay(vehicle,for:token)
            if scenario == "lostCharge" {
                vehicle = Telemetry(source:.tesla)
                setSelectionInfo()
            }
        }
        if scenario == "display" {
            defaults.removeObject(forKey:"voltlane.dismissed.status")
            // Real ActivityKit calls, test vehicle only. The test target can
            // never contact Tesla, and does not request background work.
            var example = data(false)
            let stamp=Date().timeIntervalSince1970*1000
            example["charge_state"]=["timestamp":stamp,"battery_level":71,"battery_range":181.0,
                "charge_limit_soc":90,"charging_state":"Charging","charger_power":11]
            example["climate_state"]=["timestamp":stamp,"is_climate_on":true,"inside_temp":20.5,
                "driver_temp_setting":21.0,"climate_keeper_mode":"on"]
            example["vehicle_state"]=["timestamp":stamp,"sentry_mode":true]
            vehicle=try! Fleet.decode(example,expected:vin,cached:false,location:false)
            setSelectionInfo()
            go(.connections)
            DisplayPublisher.shared.attach(self)
            changeStatus(\.widgets,to:true)
            changeStatus(\.activities,to:true)
            shareDisplay(vehicle,for:token)
        }
        if scenario == "cadence" {
            cachePlan.live = .half
            go(.control)
        }
        if scenario == "quiet" {
            cachePlan.live = .half
            // A timer fixture instead of sleeping the entire simulator for a minute.
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(2))
                guard let self else { return }
                self.liveWindowStart = Date().addingTimeInterval(-240)
                self.cachePlan.liveAttempt = .distantPast
                self.lastClock = Date()
                self.expireControlsIfNeeded()
            }
        }
        return true
    }

    func syntheticGroup(_ kind: NearbyKind, _ values: Fields) {
        let now = Date()
        var info = values
        info["timestamp"] = now.timeIntervalSince1970*1000
        let payload = try! JSONSerialization.data(withJSONObject: [kind.group:info])
        guard let token = fleetToken, let sample = NearbySample(kind:kind,data:payload,token:token,now:now),
              nearbyReadings.accept(sample,for:token) else { return }
        nearbyPhase = .streaming
        lastClock = now
        shareDisplay(sample.car,for:token)
    }
}
#endif

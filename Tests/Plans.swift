import Foundation

extension Check {
    static func testPlans() async throws {
        let c = localCalendar
        let exampleSpot = ScheduleBook.demoPlace
        let firstFixture = ScheduleBook.demo
        check(firstFixture.next(after: Date(), near: exampleSpot, kind: .departure) != nil, "preview at the car")
        check(
            firstFixture.next(after: Date(), near: PlanPlace(lat: 48.2, lon: 16.4)) == nil,
            "never label a remote schedule as next")
        check(firstFixture.next(after: Date(), near: exampleSpot, kind: .charging) == nil, "separate plan kinds")
        let bookExample = ScheduleBook.demo
        check(bookExample.suggestion(.morning, at: ScheduleBook.demoPlace).clock == 480, "suggest free time in demo")
        check(bookExample.suggestion(.morning, at: nil) == .morning, "don't shift times without location")
        check(
            bookExample.suggestion(.morning, at: PlanPlace(lat: 48.2, lon: 16.4)) == .morning,
            "allow same time in another city")
        let now = timestamp("2026-12-11T08:00:00+01:00")!  // Friday
        let nextMorning = ShortcutScreen.departure(450).departure(at: now, calendar: c)
        let thisEvening = ShortcutScreen.departure(1190).departure(at: now, calendar: c)
        check(nextMorning?.days == 64 && nextMorning?.once == true, "next departure tomorrow")
        check(thisEvening?.days == 32 && thisEvening?.first == 1190, "next departure today")
        check(ShortcutScreen.departure(-1).departure(at: now, calendar: c) == nil, "reject invalid shortcut time")
        check(ShortcutScreen.minute(now, calendar: c) == 480, "read wall clock shortcut")
        let monday = timestamp("2026-12-14T07:30:00+01:00")!
        check(Routine.morning.next(after: now, calendar: c) == monday, "weekday skips weekend")
        check(Routine.morning.nextText(after: now, calendar: c) == "Montag", "next day label")
        check(Routine.dayBit(now, calendar: c) == 32 && Routine.dayBit(monday, calendar: c) == 2, "Tesla day mask")
        check(Routine.wall(0) == "00:00" && Routine.wall(1439) == "23:59", "midnight and end")
        let weekend = Routine(kind: .departure, days: 65, first: 570, last: nil, once: false)
        check(weekend.nextText(after: now, calendar: c) == "Morgen", "weekend")
        var once = Routine(kind: .departure, days: 1, first: 150, last: nil, once: true)
        check(
            once.next(after: timestamp("2026-03-28T19:00:00+01:00")!, calendar: c) == nil,
            "missing hour, never silently change one-time time")
        check(
            once.next(after: timestamp("2026-10-24T12:00:00+02:00")!, calendar: c)
                == timestamp("2026-10-25T02:30:00+02:00"), "repeated hour")
        once.days = 127
        check(once.validation != nil, "one-time is one day")
        var wind = Routine.night
        wind.days = 1
        let other = Routine(kind: .charging, days: 2, first: 30, last: 165, once: false)
        check(wind.overnight && wind.intersects(other) && other.intersects(wind), "night window Monday")
        wind.days = 64
        var sunday = other
        sunday.days = 1
        check(wind.intersects(sunday) && !wind.intersects(other), "week rollover")
        wind.last = 30
        check(!wind.intersects(sunday), "adjacent half-open intervals")
        wind.first = 30
        check(wind.validation != nil, "equal minutes")
        wind.first = nil
        check(wind.validation == nil && wind.clock == 30, "end only")
        wind.last = nil
        check(wind.validation != nil, "no boundaries")
        var local = LocalRoutine(id: UUID(), timing: .morning, remind: true, lead: 30)
        let slots = try ReminderMoment.make(local, now: now, calendar: c)
        check(
            slots.map(\.offset) == [2, 3, 4, 5, 6]
                && slots.allSatisfy { $0.components.hour == 7 && $0.components.minute == 0 && $0.repeats },
            "weekday reminders")
        local.timing.first = 10
        local.timing.days = 1
        let late = try ReminderMoment.make(local, now: now, calendar: c)
        check(
            late.count == 1 && late[0].components.weekday == 7 && late[0].components.hour == 23
                && late[0].components.minute == 40, "previous-day lead")
        local.timing.once = true
        let one = try ReminderMoment.make(local, now: now, calendar: c)
        check(one.count == 1 && !one[0].repeats && one[0].components.day == 12, "one reminder only")
        denied("past lead time") {
            _ = try ReminderMoment.make(local, now: timestamp("2026-12-13T00:05:00+01:00")!, calendar: c)
        }
        local.remind = false
        let none = try ReminderMoment.make(local, now: now, calendar: c)
        check(none.isEmpty, "no implicit reminder")
        let data = try JSONEncoder().encode([local])
        for unsafe in ["lat", "lon", "vin", "credential", "location", "place", "owner", "domain", "secret"] {
            check(!String(decoding: data, as: UTF8.self).contains("\"\(unsafe)\""), "template excludes " + unsafe)
        }
        let rawDepart: Fields = [
            "id": "1700000000", "enabled": true, "days_of_week": "mon, wed, fri", "one_time": false,
            "precondition_time": 455, "latitude": 1.0, "longitude": 1.0,
        ]
        let rawNight: Fields = [
            "id": 1_700_000_002, "enabled": true, "days_of_week": 127, "one_time": false,
            "start_enabled": true, "start_time": 1320, "end_enabled": true, "end_time": 360,
            "lat": 1, "lon": 1,
        ]
        var raw = sampleData()
        raw["charge_schedule_data"] = ["charge_schedules": [rawNight], "max_num_charge_schedules": 2]
        raw["preconditioning_schedule_data"] = [
            "precondition_schedules": [rawDepart], "max_num_precondition_schedules": 3,
        ]
        var climate = raw["climate_state"] as! Fields
        climate["passenger_temp_setting"] = 20.0
        climate["seat_heater_rear_left"] = 0
        climate["seat_heater_rear_center"] = 2
        climate["seat_heater_rear_right"] = 1
        raw["climate_state"] = climate
        let rawJSON = try JSONSerialization.data(withJSONObject: raw)
        raw = try JSONSerialization.jsonObject(with: rawJSON) as! Fields
        func decode(_ cached: Bool = false, _ location: Bool = true, _ schedules: Bool = true) throws -> Telemetry {
            var v = try Fleet.decode(
                raw, expected: sampleVIN, cached: cached, location: location, schedules: schedules)
            v.signedControl = true
            v.owner = "a"
            return v
        }
        var v = try decode()
        let cached = try decode(true)
        let noLocation = try decode(false, false)
        let notRequested = try decode(false, true, false)
        check(
            cached.plans == nil && noLocation.plans == nil && notRequested.plans == nil,
            "no unintended location or calendar data")
        guard let book = v.plans, let early = book.items.first, let night = book.items.last else {
            throw SnowError("fixture plans")
        }
        check(book.available.count == 2 && book.items.count == 2 && book.capacity[.charging] == 2, "both libraries")
        check(early.timing.days == 42 && night.timing == .night, "multiple API spellings")
        let epoch = UUID()
        func gate(_ allow: Bool = true) -> SessionGuard { .init(vehicle: v, generation: epoch, canControl: allow) }
        var changed = early
        changed.timing.enabled = false
        let add = try v.newPlan(weekend)
        var added = try v.newPlan(Routine(kind: .charging, days: 64, first: nil, last: 720, once: true))
        let real: [(Request, String)] = [
            (.plan(.create(add)), "addPrecondition"), (.plan(.revise(early, changed)), "addPrecondition"),
            (.plan(.remove(early)), "removePrecondition"), (.plan(.create(added)), "addChargePlan"),
            (.plan(.remove(night)), "removeChargePlan"), (.temperatures(22, 18.5), "dualTemp"),
            (.setLevel(.rearLeft, "high"), "rearLeft"), (.setLevel(.rearCenter, "off"), "rearCenter"),
            (.setLevel(.rearRight, "medium"), "rearRight"),
        ]
        let identity = CommandIdentity()
        for (request, operation) in real {
            let ticket = try gate().prepare(request)
            let current = try gate().validate(ticket, word: "")
            let job = try TeslaJob.make(current, vehicle: v)
            check(ticket.service == operation || ticket.service == "select_option", "service " + operation)
            check(job.name == operation && (ticket.target != .plans || ticket.authenticate), "verified " + operation)
            let handle = try SignedCommand.begin(vin: sampleVIN, job: job, identity: identity)
            defer { SnowClose(handle) }
            let hello = try await SignedCommand.next(handle, reply: Data())
            check(hello?.count ?? 0 > 0, "SDK plan transaction " + operation)
        }
        let change = Request.plan(.create(add))
        let ticket = try gate().prepare(change)
        denied("locked schedules") { _ = try gate(false).prepare(change) }
        denied("existing schedule") { _ = try gate().prepare(.plan(.create(early))) }
        denied("can't delete absent") { _ = try gate().prepare(.plan(.remove(add))) }
        denied("can't edit absent") { _ = try gate().prepare(.plan(.revise(add, changed))) }
        denied("can't switch ID") { _ = try gate().prepare(.plan(.revise(early, add))) }
        denied("overlaps") { _ = try gate().prepare(.plan(.create(v.newPlan(.night)))) }
        denied("temperature outside range") { _ = try gate().prepare(.temperatures(10, 21)) }
        denied("zone unchanged") { _ = try gate().prepare(.temperatures(20.5, 20)) }
        denied("invalid seat") { _ = try gate().prepare(.setLevel(.rearCenter, "max")) }
        added.timing.days = 255
        denied("invalid mask") { _ = try gate().prepare(.plan(.create(added))) }
        v.parkedAt = nil
        denied("not parked") { _ = try gate().prepare(change) }
        v = try decode()
        v[.map]?.updated = .distantPast
        denied("stale GPS") { _ = try gate().prepare(change) }
        v = try decode()
        v[.map]?.attributes["longitude"] = 0.1
        denied("location changed") { _ = try gate().prepare(change) }
        v = try decode()
        v.plans?.received = .distantPast
        denied("expired schedule book") { _ = try gate().prepare(change) }
        v = try decode()
        denied("stale book transaction") { _ = try gate().validate(ticket, word: "") }
        v.plans?.capacity[.departure] = 1
        denied("full") { _ = try gate().prepare(change) }
        v = try decode()
        v.plans?.available.remove(.departure)
        denied("missing capability") { _ = try gate().prepare(change) }
        for (key, bad) in [
            ("latitude", -103.0), ("longitude", 181.0), ("precondition_time", 1440), ("id", 0),
            ("days_of_week", 0), ("one_time", 3), ("enabled", 3),
        ] as [(String, Any)] {
            var item = rawDepart
            item[key] = bad
            check(FleetPlans.decode(item, of: .departure) == nil, "malformed field " + key)
        }
        for rows in [[rawDepart, rawDepart], [["id": 123] as Fields]] {
            let rejected = FleetPlans.sections(["preconditioning_schedule_data": ["precondition_schedules": rows]])
            check(rejected.available.isEmpty && rejected.items.isEmpty, "incomplete calendar cannot be edited")
        }
        var demo = Telemetry.sample()
        let knob = demo.adjuster(.climate)!
        var pair = CabinSetpoints(demo)!
        check(pair.together && !pair.passenger && pair.left == 21 && pair.right == 21, "matched cabin temperatures")
        pair.move(35, knob: knob)
        check(pair.right == 28 && pair.left == 28, "linked climate limits")
        pair.link()
        pair.select(true)
        pair.move(20.24, knob: knob)
        check(pair.right == 20 && pair.left == 28, "passenger adjustment and step")
        pair.link()
        check(pair.left == 20 && pair.together, "link uses selected side")
        var missing = demo
        missing[.climate]?.attributes["passenger_temperature"] = nil
        check(CabinSetpoints(missing) == nil, "do not invent unsupported zone")
        missing[.climate]?.attributes["passenger_temperature"] = 110
        check(CabinSetpoints(missing) == nil, "invalid zone")
        let count = demo.plans?.items.count ?? 0
        let new = try demo.newPlan(.night)
        let demoGate = SessionGuard(vehicle: demo, generation: epoch, canControl: true)
        let mock = try demoGate.prepare(.plan(.create(new)))
        demo.simulate(mock)
        check(demo.plans?.items.count == count + 1, "demo creates a plan")
        denied("demo never signs") { _ = try TeslaJob.make(mock, vehicle: demo) }
        try testDemoClock()
    }

    private static func testDemoClock() throws {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Berlin")!
        let now = timestamp("2026-12-19T13:29:31+01:00")!
        let due = now.addingTimeInterval(29)
        let timing = Routine(kind: .charging, days: 64, first: 810, last: 812, once: false)
        func planned(_ p: Routine, _ at: Date) throws -> Telemetry {
            var v = Telemetry.sample()
            let row = try v.newPlan(p, now: at)
            let gate = SessionGuard(vehicle: v, generation: UUID(), canControl: true)
            v.simulate(try gate.prepare(.plan(.create(row))), now: at, calendar: c)
            return v
        }
        let waiting = try planned(timing, now)
        check(!waiting.charging && waiting.power == 0 && waiting.nextDemoTick == due, "armed and waiting")
        var car = waiting
        car.advanceDemo(to: due.addingTimeInterval(-0.2), calendar: c)
        check(!car.charging, "not early")
        car.advanceDemo(to: due, calendar: c)
        check(car.charging && (car.power ?? 0) > 10 && car.val(.current) == 16, "start on the minute")
        car.advanceDemo(to: due.addingTimeInterval(120), calendar: c)
        check(!car.charging && car.val(.current) == 0 && car.val(.energy)! > 19.6, "finish and progress")
        var missed = waiting
        missed.advanceDemo(to: due.addingTimeInterval(300), calendar: c)
        check(missed.battery == car.battery && !missed.charging, "finish across a pause")
        missed.advanceDemo(to: due.addingTimeInterval(7 * 86400), calendar: c)
        check(missed.charging, "recurring")
        var cable = waiting
        cable.simulatePlug(now: now, calendar: c)
        cable.advanceDemo(to: due, calendar: c)
        check(!cable.charging && !cable.plugged, "unplugged")
        cable.simulatePlug(now: due, calendar: c)
        check(cable.charging, "replug in window")
        let eve = timestamp("2026-12-19T23:58:02+01:00")!
        var night = try planned(.init(kind: .charging, days: 64, first: 1439, last: 1, once: true), eve)
        night.advanceDemo(to: eve.addingTimeInterval(120), calendar: c)
        check(night.charging, "past midnight")
        night.advanceDemo(to: eve.addingTimeInterval(180), calendar: c)
        check(!night.charging && night.plans?.items.last?.timing.enabled == false, "one-shot consumed")
        var open = try planned(.init(kind: .charging, days: 64, first: 810, last: nil, once: true), now)
        open.advanceDemo(to: due.addingTimeInterval(36000), calendar: c)
        check(!open.charging && open.battery == 90 && open.nextDemoTick == nil, "limit reached")
        var finish = try planned(.init(kind: .charging, days: 64, first: nil, last: 960, once: false), now)
        check(!finish.charging, "work back from requested end")
        finish.advanceDemo(to: now.addingTimeInterval(5400), calendar: c)
        check(finish.charging, "end-only charge")
        var real = waiting
        real.source = .tesla
        real.advanceDemo(to: due, calendar: c)
        check(real.flag(.charging) == false && real.nextDemoTick == nil, "no real telemetry changes")
    }
}

extension Check {
    @MainActor static func testAutomaticDeparture() async throws {
        // In-memory Tesla, no real network, device key or wall-clock timers.
        let g = preparationGarage(.planner)
        var awake = false, wakeCount = 0, auths = 0, writes = [String](), queries = 0
        var rows: [Fields] = []
        var left = 19.5, right = 21.0
        var scenario = "normal"
        var previous: Ticket?
        Transport.fixtureResponse = { req in
            switch req.url?.lastPathComponent {
            case sampleVIN: return ["response": ["vin":sampleVIN,"state": awake ? "online" : "asleep"]]
            case "wake_up":
                wakeCount += 1
                awake = true
                return ["response": ["vin":sampleVIN,"state":"online"]]
            case "vehicle_data":
                queries += 1
                check(awake && req.httpMethod == "GET" && req.url?.query?.contains("preconditioning_schedule_data") == true
                      && req.url?.query?.contains("location_data") == true, "only authenticated plan reads with location")
                var response = completeControlData()
                var hvac = response["climate_state"] as! Fields
                hvac["driver_temp_setting"] = left
                hvac["passenger_temp_setting"] = right
                hvac["is_climate_on"] = false
                response["climate_state"] = hvac
                response["preconditioning_schedule_data"] = ["precondition_schedules":rows]
                if scenario == "moving" && !rows.isEmpty {
                    var drive = response["drive_state"] as! Fields
                    drive["shift_state"] = "D"
                    response["drive_state"] = drive
                }
                return ["response":response]
            default: throw CancellationError()
            }
        }
        defer { Transport.fixtureResponse = nil }
        g.simulatedAuthentication = { _ in auths += 1; return scenario != "cancel" }
        g.simulatedAction = { t in
            writes.append(t.service)
            switch t.request {
            case .plan(let c):
                previous = t
                let p = c.row
                check(p.timing.first == 450 && p.timing.days == 62, "07:30 is ready time, not 07:20")
                if scenario == "lost" { throw SnowError("fixture") }
                if scenario != "noEcho" {
                    rows = [["id":Int(p.token), "enabled":true, "one_time":false, "days_of_week":62,
                        "precondition_time":450, "latitude":p.place.lat,
                        "longitude":scenario == "otherPlace" ? 11.0 : p.place.lon]]
                }
                if scenario == "external" { right = 22 }
            case .temperatures(let l,let r):
                check(rows.count == 1 && l == r, "both climate zones, only after confirmation")
                if scenario != "noTempEcho" { left = l; right = r }
            default: check(false, "never send climate on, wake, drive, etc. as the plan command")
            }
        }
        func edit() async throws -> PlanSheetSpec {
            g.editPlan(.morning)
            guard case .plan(let sheet) = g.overlay else { throw SnowError("editor not shown") }
            g.beginPreparation(for: .plans, editor: sheet.id)
            await g.preparationWork?.value
            return sheet
        }
        let first = try await edit()
        check(wakeCount == 0 && queries == 0 && writes.isEmpty && g.preparation?.step == .asleep,
              "no implicit wake when opening planner")
        guard let job = g.preparation else { throw SnowError("sleep check") }
        check(job.presented(in:g.overlay) && !job.presented(in:.connectCar(job.id)), "wake is bound to this draft")
        g.advancePreparation(job.id)
        g.advancePreparation(job.id)
        await g.preparationWork?.value
        check(wakeCount == 1 && g.overlay == .plan(first) && g.canPlanInCar && writes.isEmpty,
              "wake once, keep draft and wait for activation")
        let row = try g.vehicle.newPlan(.morning)
        denied("no target outside range") { _ = try DepartureTarget(value:28.5,row:row,in:g.guardState) }
        denied("no fractional injection") { _ = try DepartureTarget(value:19.1,row:row,in:g.guardState) }
        var paused = row
        paused.timing.enabled = false
        denied("no temperature on pause") { _ = try DepartureTarget(value:20,row:paused,in:g.guardState) }
        var changed = g.guardState
        let intent = try DepartureTarget(value:20,row:row,in:changed)
        changed.now = changed.now.addingTimeInterval(61)
        denied("never defer a temperature") { try intent.authorize(.plan(.create(row)),in:changed) }
        changed = g.guardState
        changed.vehicle[.keeper]?.state = "dog"
        denied("preserve keeper mode") { try intent.authorize(.plan(.create(row)),in:changed) }
        try g.confirmPlan(.create(row), spec:first, temperature:20)
        await g.commandWork?.value
        check(writes == ["addPrecondition","dualTemp"] && auths == 1 && wakeCount == 1,
              "one approval, schedule first, one temperature adjustment")
        check(queries == 3 && g.planResult?.verified == true && g.planResult?.warning == false &&
              CabinTargets(g.vehicle)?.matches(20) == true && g.vehicle.flag(.climate) == false,
              "both changes independently confirmed, no HVAC start")
        check(previous?.observed(in:g.vehicle) == true && g.vehicle.plans?.items.count == 1, "verified schedule survives")
        g.editPlan(row.timing, existing:row)
        guard case .plan(let modify) = g.overlay else { throw SnowError("modify") }
        try g.setPlanTemperature(20.5, spec:modify)
        await g.commandWork?.value
        check(writes == ["addPrecondition","dualTemp","dualTemp"] && CabinTargets(g.vehicle)?.matches(20.5) == true,
              "change temperature without duplicate schedule")
        for mode in ["cancel","same","noTarget","otherPlace","noEcho","moving","external","noTempEcho","lost"] {
            scenario = mode
            g.overlay = nil
            g.planResult = nil
            rows = []; writes = []; left = 20; right = mode == "same" ? 20 : 21
            let sheet = try await edit()
            try g.confirmPlan(.create(g.vehicle.newPlan(.morning)), spec:sheet, temperature:mode == "noTarget" ? nil : 20)
            await g.commandWork?.value
            let count = mode == "cancel" ? 0 : (mode == "noTempEcho" ? 2 : 1)
            check(writes.count == count && wakeCount == 1, "no extra write or wake · " + mode)
            if mode != "cancel" {
                check(g.planResult?.verified == !["otherPlace","noEcho","lost"].contains(mode),
                      "confirmation scoped to the actual plan · " + mode)
                check(g.planResult?.warning == !["same","noTarget"].contains(mode), "partial failure shown · " + mode)
            }
        }
    }
}

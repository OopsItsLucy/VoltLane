import XCTest

@MainActor final class VoltLaneTaps: XCTestCase {
    let app = XCUIApplication()
    func launch() {
        continueAfterFailure = false
        app.launchEnvironment.removeValue(forKey:"VOLTLANE_SIMULATED_CAR")
        app.launchArguments = [
            "-AppleLanguages", "(de)", "-AppleLocale", "de_DE", "-sf.didStart.v1", "NO", "-sf.language.v1", "de",
        ]
        app.launch()
    }
    func button(_ label: String, match: String = "==") -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label \(match) %@", label)).firstMatch
    }
    func press(_ label: String, match: String = "==", file: StaticString = #filePath, line: UInt = #line) {
        let control = button(label, match: match)
        guard control.waitForExistence(timeout: 12) else {
            print(
                "AVAILABLE:",
                app.buttons.allElementsBoundByIndex.map { $0.label }.joined(separator: " / ").prefix(520))
            XCTFail("Missing " + label, file: file, line: line)
            return
        }
        control.tap()
    }
    func verify(_ text: String) {
        let found = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
            .waitForExistence(timeout: 10)
        if !found {
            print("OBSERVED labels:", app.staticTexts.allElementsBoundByIndex.map { $0.label }.prefix(12))
            print("OBSERVED buttons:", app.buttons.allElementsBoundByIndex.map { $0.label }.prefix(12))
        }
        XCTAssertTrue(found, text)
    }
    func testWelcomeLanguages() {
        launch()
        for (choice, heading) in [
            ("English", "Your garage."), ("Français", "Ton garage."), ("Español", "Tu garaje."),
            ("Italiano", "Il tuo garage."), ("Nederlands", "Jouw garage."), ("Português", "A tua garagem."),
            ("Deutsch", "Deine Garage."),
        ] {
            let language = app.buttons["languageMenu"].firstMatch
            XCTAssertTrue(language.waitForExistence(timeout: 8))
            language.tap()
            press(choice, match: "CONTAINS")
            verify(heading)
        }
        press("Not a Tesla App verbinden", match: "CONTAINS")
        verify("Welches Auto ist deins?")
        XCTAssertFalse(button("Weiter zur Anmeldung", match: "CONTAINS").isEnabled)
        press("Schließen")
        verify("Deine Garage.")
    }
    func testEnglishFallbackAndChoice() {
        continueAfterFailure = false
        app.launchArguments = [
            "-AppleLanguages", "(sv)", "-AppleLocale", "sv_SE", "-sf.didStart.v1", "NO", "-sf.language.v1", "system",
        ]
        app.launch()
        verify("Your garage.")
        press("Start demo", match: "CONTAINS")
        press("More")
        let chooser = app.buttons["languageMenu"].firstMatch
        XCTAssertTrue(chooser.waitForExistence(timeout: 8))
        chooser.tap()
        press("Português", match: "CONTAINS")
        verify("Mais")
        press("Ligações", match: "CONTAINS")
        verify("Ligar o teu carro")
        // Start again in a different device language. No arguments override
        // the explicit choice persisted by the in-app language menu.
        app.terminate()
        app.launchArguments = ["-AppleLanguages", "(de)", "-AppleLocale", "de_DE", "-sf.didStart.v1", "NO"]
        app.launch()
        verify("A tua garagem.")
    }
    func testPlateEditor() {
        launch()
        press("Demo starten", match: "CONTAINS")
        press("Studio anpassen", match: "CONTAINS")
        verify("Mein Studio")
        let name = button("Namen übernehmen", match: "CONTAINS")
        let scroll = app.scrollViews.firstMatch
        XCTAssertTrue(scroll.waitForExistence(timeout: 8))
        for _ in 0..<7 where !name.isHittable {
            let from = scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.43, dy: 0.77))
            let to = scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.43, dy: 0.28))
            from.press(forDuration: 0.07, thenDragTo: to)
        }
        press("Namen übernehmen", match: "CONTAINS")
        let plate = app.textFields["modelPlate"].firstMatch
        XCTAssertTrue(plate.waitForExistence(timeout: 8))
        XCTAssertEqual(plate.value as? String, "MODEL 3")
        press("Auto ansehen", match: "CONTAINS")
        press("Schild ansehen", match: "CONTAINS")
        XCTAssertTrue(button("Auto ansehen", match: "CONTAINS").waitForExistence(timeout: 6))
        let clear = app.buttons["clearPlate"].firstMatch
        XCTAssertTrue(clear.waitForExistence(timeout: 6))
        clear.tap()
        plate.typeText("lane-12345")
        snap14("typed")
        print("UIRESULT typed plate", plate.value as? String ?? "none", plate.frame)
        let updated = NSPredicate(format: "value == %@", "LANE-12345")
        let expected = XCTNSPredicateExpectation(predicate: updated, object: plate)
        XCTAssertEqual(XCTWaiter.wait(for: [expected], timeout: 4), .completed, "Uppercase text follows the model")
        plate.typeText("!6")
        // The text field deliberately waits for a pause in keyboard input
        // before normalising a burst, even when the model did not change.
        let filtered = XCTNSPredicateExpectation(predicate: updated, object: plate)
        XCTAssertEqual(XCTWaiter.wait(for: [filtered], timeout: 2), .completed)
        XCTAssertEqual(plate.value as? String, "LANE-12345")
        let keyboard = app.keyboards.firstMatch
        if keyboard.exists {
            XCTAssertLessThan(plate.frame.midY, keyboard.frame.minY)
            XCTAssertTrue(plate.isHittable)
        }
        let preview = XCTAttachment(screenshot: app.screenshot())
        preview.name = "VoltLane · Kennzeichen"
        preview.lifetime = .keepAlways
        add(preview)
        plate.typeText("\n")
        XCTAssertEqual(plate.value as? String, "LANE-12345")
    }
    func testWarmDeparture() {
        launchFixture("depart")
        press("Abfahrt", match: "BEGINSWITH")
        press("Temperatur wählen", match: "CONTAINS")
        snap14("planTemp")
        let prepare = app.buttons["plan.prepare"].firstMatch
        XCTAssertTrue(prepare.waitForExistence(timeout: 5))
        prepare.tap()
        let wake = app.buttons["prepare.wake"].firstMatch
        XCTAssertTrue(wake.waitForExistence(timeout: 8))
        snap14("planWake")
        wake.tap()
        let save = app.buttons["plan.save"].firstMatch
        XCTAssertTrue(save.waitForExistence(timeout: 18))
        XCTAssertTrue(save.label.contains("20"))
        snap14("planReady")
        save.tap()
        verify("Klimaziel bestätigt")
        snap14("planSaved")
        press("Fahrbereit um 07:30", match: "CONTAINS")
        press("Temperatur wählen", match: "CONTAINS")
        let adjust = app.buttons["plan.warmer"].firstMatch
        XCTAssertTrue(adjust.waitForExistence(timeout: 6))
        adjust.tap()
        XCTAssertTrue(save.waitForExistence(timeout: 6))
        XCTAssertTrue(save.label.contains("Klimaziel"))
        save.tap()
        verify("Klimaziel bestätigt · 20,5")
    }
    func testPlanningFlow() {
        launch()
        press("Demo starten", match: "CONTAINS")
        press("Planen")
        press("Abfahrt", match: "BEGINSWITH")
        press("Im Demoauto ausprobieren", match: "CONTAINS")
        XCTAssertFalse(button("In der Demo ausführen", match: "CONTAINS").exists)
        press("Fahrbereit um 08:00", match: "CONTAINS")
        press("Demoplan entfernen", match: "CONTAINS")
        verify("Abfahrtsplan entfernen?")
        press("In der Demo ausführen", match: "CONTAINS")
        press("Ladezeit", match: "CONTAINS")
        verify("Folgetag")
        press("Als Vorlage speichern", match: "CONTAINS")
        press("22:00", match: "CONTAINS")
        verify("Vorlage bearbeiten")
        press("Vorlage entfernen", match: "CONTAINS")
        press("Entfernen")
        XCTAssertTrue(button("Abfahrt", match: "BEGINSWITH").waitForExistence(timeout: 8))
    }
    func testSetupEntry() {
        launch()
        snap14("welcome")
        press("Mit Tesla anmelden", match: "CONTAINS")
        verify("Dein Tesla in VoltLane")
        snap14("teslaGuide")
        XCTAssertFalse(app.secureTextFields.firstMatch.exists)
        press("Einrichtung starten", match: "CONTAINS")
        verify("Dein Fahrzeugschlüssel")
        snap14("teslaKey")
        press("Fleet-App schon registriert?", match: "CONTAINS")
        verify("Bei Tesla anmelden")
        XCTAssertTrue(app.secureTextFields.firstMatch.exists)
        snap14("teslaLogin")
        XCTAssertFalse(button("Weiter zu Tesla", match: "CONTAINS").isEnabled)
        press("Schließen")
        press("Demo starten", match: "CONTAINS")
        press("Mehr")
        XCTAssertTrue(button("Verbindungen", match: "CONTAINS").waitForExistence(timeout: 8))
        snap14("moreMenu")
        print("UIRESULT menu", button("Demo · Einrichten").exists)
        XCTAssertFalse(button("Demo · Einrichten").exists, "A dimmed button must not be accessible behind the menu")
        press("Verbindungen", match: "CONTAINS")
        verify("Dein Auto verbinden")
    }
    func testSingleDeparture() {
        launch()
        press("Demo starten", match: "CONTAINS")
        press("Planen")
        press("Abfahrt", match: "BEGINSWITH")
        press("Einmal")
        press("Sonntag")
        press("Fünf Minuten später")
        press("Im Demoauto ausprobieren", match: "CONTAINS")
        XCTAssertTrue(button("Fahrbereit um 08:05", match: "CONTAINS").waitForExistence(timeout: 8))
        press("Fahrbereit um 08:05", match: "CONTAINS")
        XCTAssertTrue(button("Demoplan entfernen", match:"CONTAINS").waitForExistence(timeout: 8))
    }
    func testChargingAndZones() {
        launch()
        press("Demo starten", match: "CONTAINS")
        app.buttons["tab.energy"].firstMatch.tap()
        press("Kabel abziehen", match: "CONTAINS")
        press("Kabel einstecken", match: "CONTAINS")
        press("Anschlussanimation wiederholen")
        app.buttons["tab.climate"].firstMatch.tap()
        press("Temperatur Rechts", match: "CONTAINS")
        press("Wärmer")
        let selected = button("Temperatur Rechts", match:"CONTAINS").value as? String
        RunLoop.current.run(until: Date().addingTimeInterval(0.90))
        XCTAssertEqual(button("Temperatur Rechts", match:"CONTAINS").value as? String, selected)
        XCTAssertFalse(button("In der Demo ausführen", match: "CONTAINS").exists)
        XCTAssertTrue(button("Temperatur Rechts", match: "CONTAINS").waitForExistence(timeout: 8))
    }
}

extension VoltLaneTaps {
    func snap14(_ label: String) {
        // Accessibility can expose a destination before the dismissal or
        // WebGL crossfade has finished. Capture stable help screenshots.
        let settle = ["climateStandby", "partialDoors"].contains(label) ? 2.4 : 0.6
        if label.hasPrefix("climate") || label.hasPrefix("partial") || label == "doorsLive" {
            RunLoop.current.run(until: Date().addingTimeInterval(settle))
        }
        let photo = XCTAttachment(screenshot: label.hasPrefix("wide") ? XCUIScreen.main.screenshot() : app.screenshot())
        photo.name = label
        photo.lifetime = .keepAlways
        add(photo)
    }
    func slide14(_ up: Bool) {
        let area = app.scrollViews.firstMatch
        let a = area.coordinate(withNormalizedOffset: CGVector(dx: 0.87, dy: up ? 0.76 : 0.28))
        let b = area.coordinate(withNormalizedOffset: CGVector(dx: 0.87, dy: up ? 0.33 : 0.71))
        a.press(forDuration: 0.08, thenDragTo: b, withVelocity: .slow, thenHoldForDuration: 0.06)
    }
    func testPaintAfterPlate() {
        testPlateEditor()
        snap14("postEdit")
        let ruby = button("Lack · Rubin", match: "CONTAINS")
        XCTAssertTrue(ruby.waitForExistence(timeout: 6))
        bringToMiddle(ruby)
        snap14("beforeColor")
        print("UIRESULT can tap paint", ruby.frame, ruby.isHittable)
        ruby.tap()
        let picked = NSPredicate(format: "isSelected == true")
        XCTAssertEqual(
            XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: picked, object: ruby)], timeout: 4), .completed)
        snap14("ruby")
        press("Farbe für Lack anpassen", match: "CONTAINS")
        let bar = app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Farbton'")).firstMatch
        XCTAssertTrue(bar.waitForExistence(timeout: 6))
        bringToMiddle(bar)
        let old = bar.value as? String
        let start = bar.coordinate(withNormalizedOffset: CGVector(dx: 0.29, dy: 0.5))
        start.press(
            forDuration: 0.3, thenDragTo: bar.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.5)),
            withVelocity: .slow, thenHoldForDuration: 0.2)
        print("UIRESULT hue", bar.frame, old ?? "nil", bar.value as? String ?? "nil")
        snap14("afterSlider")
        XCTAssertNotEqual(old, bar.value as? String)
    }

    func bringToMiddle(_ item: XCUIElement) {
        let viewport = app.scrollViews.firstMatch
        for _ in 0..<5 {
            let frame = item.frame
            let area = viewport.frame.insetBy(dx: 0, dy: 12)
            if frame.minY > area.minY && frame.maxY < area.maxY && item.isHittable { return }
            slide14(frame.midY > area.midY)
        }
    }
    func testIdleOrbit() {
        launch()
        press("Demo starten", match: "CONTAINS")
        let drawer = app.scrollViews["cockpit.scroll"].firstMatch
        let menu = button("Perspektive wählen", match: "CONTAINS")
        XCTAssertTrue(drawer.waitForExistence(timeout: 10))
        XCTAssertTrue(menu.waitForExistence(timeout: 12))
        let spinner = app.descendants(matching: .any).matching(NSPredicate(format: "label == '3D-Modell wird geladen' OR label == 'Loading 3D model'")).firstMatch
        if spinner.exists { XCTAssertTrue(spinner.waitForNonExistence(timeout: 60)) }
        let resting = menu.value as? String
        XCTAssertEqual(resting, "Studio")
        menu.tap()
        snap14("cameraMenu")
        press("Profil")
        let chosen = NSPredicate(format: "value == %@", "Profil")
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: chosen, object: menu)], timeout: 5), .completed)
        Thread.sleep(forTimeInterval: 5.7)
        XCTAssertEqual(menu.value as? String, "Profil")
        let start = menu.frame.midY
        let scene = (start - drawer.frame.minY) / drawer.frame.height
        func sweep(_ s: CGFloat,_ e: CGFloat) {
            let from = drawer.coordinate(withNormalizedOffset: CGVector(dx: s, dy: 0.62*scene))
            let to = drawer.coordinate(withNormalizedOffset: CGVector(dx: e, dy: 0.64*scene))
            from.press(forDuration: 0.16, thenDragTo: to, withVelocity: .slow, thenHoldForDuration: 0.3)
        }
        snap14("preset")
        sweep(0.65,0.27)
        XCTAssertEqual(menu.frame.midY, start, accuracy: 2)
        Thread.sleep(forTimeInterval: 2.4)
        sweep(0.27,0.54)
        Thread.sleep(forTimeInterval: 2.2)
        XCTAssertEqual(menu.value as? String, "Profil")
        snap14("orbit")
        let home = NSPredicate(format: "value == %@", "Studio")
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: home, object: menu)], timeout: 6), .completed)
        Thread.sleep(forTimeInterval: 1.15)
        XCTAssertEqual(menu.frame.midY, start, accuracy: 2)
        snap14("restored")
    }

    func testOrbitOwnsGesture() {
        launch()
        press("Demo starten", match: "CONTAINS")
        let drawer = app.scrollViews["cockpit.scroll"].firstMatch
        XCTAssertTrue(drawer.waitForExistence(timeout: 8))
        let point = button("Perspektive wählen", match: "CONTAINS")
        XCTAssertTrue(point.waitForExistence(timeout: 10))
        let start = point.frame.midY
        let box = drawer.frame
        let scene = (start - box.minY) / box.height
        func move(_ from: CGFloat, _ to: CGFloat, _ sy: CGFloat, _ ey: CGFloat) {
            let a = drawer.coordinate(withNormalizedOffset: CGVector(dx: from, dy: sy * scene))
            let b = drawer.coordinate(withNormalizedOffset: CGVector(dx: to, dy: ey * scene))
            a.press(forDuration: 0.12, thenDragTo: b, withVelocity: .slow, thenHoldForDuration: 0.11)
        }
        snap14("dragBefore")
        move(0.56, 0.48, 0.82, 0.22)
        snap14("dragAfter")
        print("UIRESULT after orbit", start, point.frame.midY)
        XCTAssertEqual(start, point.frame.midY, accuracy: 2)
        move(0.60, 0.24, 0.67, 0.39)
        XCTAssertEqual(start, point.frame.midY, accuracy: 2)
        move(0.965, 0.965, 0.84, 0.10)
        snap14("dragEdge")
        let end = point.exists ? point.frame.midY : 0
        print("UIRESULT after margin", start, end)
        XCTAssertLessThan(end, start - 60)
    }

    func testPlateWithInlineDone() {
        launch()
        press("Demo starten", match: "CONTAINS")
        press("Studio anpassen", match: "CONTAINS")
        let plate = app.textFields["modelPlate"].firstMatch
        let remove = app.buttons["clearPlate"].firstMatch
        XCTAssertTrue(plate.waitForExistence(timeout: 8))
        if remove.exists { remove.tap() } else { plate.tap() }
        let done = app.buttons["finishPlate"].firstMatch
        XCTAssertTrue(done.waitForExistence(timeout: 6))
        plate.typeText("b-1234")
        plate.typeText(XCUIKeyboardKey.delete.rawValue + "9")
        snap14("inline")
        XCTAssertEqual(plate.value as? String, "B-1239")
        done.tap()
        let viewpoint = button("Perspektive wählen", match: "CONTAINS")
        XCTAssertTrue(viewpoint.waitForExistence(timeout: 6))
        XCTAssertEqual(viewpoint.value as? String, "Studio")
        XCTAssertFalse(done.exists)
        let ruby = button("Lack · Rubin", match: "CONTAINS")
        bringToMiddle(ruby)
        ruby.tap()
        XCTAssertTrue(ruby.isSelected)
        snap14("inlineRed")
        app.buttons["tab.control"].firstMatch.tap()
        XCTAssertTrue(app.buttons["access.doorFL"].waitForExistence(timeout: 5))
        app.buttons["tab.overview"].firstMatch.tap()
        press("Studio anpassen", match: "CONTAINS")
        XCTAssertEqual(plate.value as? String, "B-1239")
        XCTAssertTrue(ruby.isSelected)
        snap14("inlineReturn")
    }

    func testDoorLabelsInAllLanguages() {
        launch()
        press("Demo starten", match: "CONTAINS")
        let controls = app.buttons["tab.control"].firstMatch
        for (locale, title) in [
            ("English", "Doors & access"), ("Français", "Portes et accès"), ("Español", "Puertas y acceso"),
            ("Italiano", "Portiere e accesso"), ("Nederlands", "Portieren en toegang"),
            ("Português", "Portas e acesso"), ("Deutsch", "Türen & Zugang"),
        ] {
            app.buttons["tab.more"].firstMatch.tap()
            let language = app.buttons["languageMenu"].firstMatch
            XCTAssertTrue(language.waitForExistence(timeout: 5))
            language.tap()
            press(locale, match: "CONTAINS")
            controls.tap()
            verify(title)
            let door = app.buttons["access.doorFR"].firstMatch
            XCTAssertTrue(door.waitForExistence(timeout: 6))
            snap14("tab" + String(locale.prefix(2)))
        }
    }

    func testControlDrawer() {
        launch()
        press("Demo starten", match: "CONTAINS")
        let controls = app.buttons["tab.control"].firstMatch
        XCTAssertTrue(controls.waitForExistence(timeout: 8))
        snap14("overview")
        let drawer = app.scrollViews["cockpit.scroll"].firstMatch
        XCTAssertTrue(drawer.waitForExistence(timeout: 5))
        let top = drawer.coordinate(withNormalizedOffset: CGVector(dx: 0.53, dy: 0.10))
        let bottom = drawer.coordinate(withNormalizedOffset: CGVector(dx: 0.54, dy: 0.77))
        bottom.press(forDuration: 0.05, thenDragTo: top, withVelocity: .slow, thenHoldForDuration: 0.10)
        snap14("covered")
        controls.tap()
        let left = app.buttons["access.doorFL"].firstMatch
        XCTAssertTrue(left.waitForExistence(timeout: 6))
        snap14("doorpanel")
        for door in ["doorFL", "doorFR", "doorRL", "doorRR"] {
            let cell = app.buttons["access." + door].firstMatch
            XCTAssertTrue(cell.exists)
            XCTAssertFalse(cell.isSelected)
            cell.tap()
            XCTAssertTrue(cell.isSelected)
            XCTAssertTrue(app.buttons["access.lock"].firstMatch.label.contains("Verriegeln"))
        }
        snap14("doorsopen")
        left.tap()
        XCTAssertFalse(left.isSelected)
        app.buttons["tab.overview"].firstMatch.tap()
        snap14("returned")
        controls.tap()
        XCTAssertTrue(app.buttons["access.doorRR"].firstMatch.isSelected)
    }
}

extension VoltLaneTaps {
    func testRotationAfterScrollingAndTabSwitch() {
        launch()
        press("Demo starten", match: "CONTAINS")
        let controls = app.buttons["tab.control"].firstMatch
        XCTAssertTrue(controls.waitForExistence(timeout: 8))
        controls.tap()
        let left = app.buttons["access.doorFL"].firstMatch
        XCTAssertTrue(left.waitForExistence(timeout: 8))
        let drawer = app.scrollViews["cockpit.scroll"].firstMatch
        XCTAssertTrue(drawer.waitForExistence(timeout: 5))
        let spinner = app.descendants(matching: .any).matching(NSPredicate(format: "label == '3D-Modell wird geladen' OR label == 'Loading 3D model'"))
            .firstMatch
        if spinner.exists {
            XCTAssertTrue(spinner.waitForNonExistence(timeout: 68))
        }
        let start = left.frame.midY
        let box = drawer.frame
        func swipe(_ x: CGFloat, _ sy: CGFloat, _ end: CGFloat, _ ey: CGFloat) {
            let from = drawer.coordinate(withNormalizedOffset: CGVector(dx: x, dy: sy))
            let to = drawer.coordinate(withNormalizedOffset: CGVector(dx: end, dy: ey))
            from.press(forDuration: 0.14, thenDragTo: to, withVelocity: .slow, thenHoldForDuration: 0.25)
        }
        snap14("holdStart")
        swipe(0.5, 0.205, 0.36, 0.032)
        XCTAssertEqual(left.frame.midY, start, accuracy: 2)
        swipe(0.66, 0.16, 0.52, 0.73)
        XCTAssertEqual(left.frame.midY, start, accuracy: 2)
        snap14("holdEnd")
        swipe(0.965, 0.24, 0.963, 0.15)
        let margin = left.frame.midY
        print("UIRESULT doors margin", start, margin, box.height)
        XCTAssertLessThan(margin, start - 16)
        snap14("partStart")
        swipe(0.44, 0.11, 0.69, 0.65)
        XCTAssertEqual(left.frame.midY, margin, accuracy: 2)
        swipe(0.52, 0.123, 0.62, 0.014)
        print("UIRESULT doors partial", margin, left.frame.midY)
        XCTAssertEqual(left.frame.midY, margin, accuracy: 2)
        snap14("partEnd")
        left.tap()
        XCTAssertTrue(left.isSelected)
        app.buttons["tab.overview"].firstMatch.tap()
        XCTAssertTrue(button("Perspektive wählen", match: "CONTAINS").waitForExistence(timeout: 8))
        controls.tap()
        XCTAssertTrue(left.isSelected)
        XCTAssertEqual(left.frame.midY, start, accuracy: 2)
    }
}

extension VoltLaneTaps {
    func testPlateFiltering() {
        launch()
        press("Demo starten", match: "CONTAINS")
        press("Studio anpassen", match: "CONTAINS")
        let plate = app.textFields["modelPlate"].firstMatch
        XCTAssertTrue(plate.waitForExistence(timeout: 8))
        let clear = app.buttons["clearPlate"].firstMatch
        let done = app.buttons["finishPlate"].firstMatch
        for (src, wanted) in [
            ("ab12-aaaaa78", "AB12-AAAAA"), ("te!st.a", "TESTA"), ("abc 1-23", "ABC 1-23"), ("xxxxx", "XXXXX"),
        ] {
            if clear.exists { clear.tap() } else { plate.tap() }
            XCTAssertTrue(done.waitForExistence(timeout: 4))
            plate.typeText(src)
            let expected = XCTNSPredicateExpectation(
                predicate: NSPredicate(format: "value == %@", wanted), object: plate)
            XCTAssertEqual(XCTWaiter.wait(for: [expected], timeout: 3), .completed)
            done.tap()
            XCTAssertEqual(plate.value as? String, wanted)
        }
    }
}

extension VoltLaneTaps {
    func launchFixture(_ name: String) {
        continueAfterFailure = false
        // Discard a previous demo or any background restoration before
        // launching a specific isolated vehicle and reading its first frame.
        if app.state != .notRunning { app.terminate() }
        app.launchEnvironment["VOLTLANE_SIMULATED_CAR"] = name
        app.launchArguments = [
            "-AppleLanguages", "(de)", "-AppleLocale", "de_DE", "-sf.language.v1", "de", "-fixture.car", name
        ]
        app.launch()
    }

    func testSleepingClimate() {
        launchFixture("sleep")
        let begin = app.buttons["climate.prepare"].firstMatch
        XCTAssertTrue(begin.waitForExistence(timeout: 12))
        snap14("climateStandby")
        begin.tap()
        XCTAssertFalse(app.buttons["prepare.check"].firstMatch.exists)
        let wake = app.buttons["prepare.wake"].firstMatch
        XCTAssertTrue(wake.waitForExistence(timeout: 6))
        verify("Danach · Klima einschalten")
        snap14("climateWake")
        app.buttons["prepare.cancel"].firstMatch.tap()
        XCTAssertTrue(begin.waitForExistence(timeout: 6))
        begin.tap()
        XCTAssertTrue(wake.waitForExistence(timeout: 6))
        wake.tap()
        verify("Warte, bis dein Tesla online ist")
        snap14("climateWait")
        let power = button("Klima ein oder aus", match:"CONTAINS")
        XCTAssertTrue(power.waitForExistence(timeout: 18))
        XCTAssertFalse(button("Jetzt bestätigen").exists)
        XCTAssertEqual(power.value as? String, "Klima aktiv")
        snap14("climateLive")
        XCTAssertTrue(power.isHittable, "Power must be accessible without scrolling or dismissing a toast")
        XCTAssertLessThan(power.frame.maxY, app.buttons["tab.climate"].firstMatch.frame.minY)
        bringToMiddle(power)
        power.tap()
        XCTAssertTrue(power.waitForExistence(timeout: 6))
        XCTAssertFalse(button("Jetzt bestätigen").exists)
        XCTAssertEqual(power.value as? String, "Klima aus")
        snap14("climateOff")
    }

    func testPartialControl() {
        launchFixture("partial")
        let lock = app.buttons["access.lock"].firstMatch
        XCTAssertTrue(lock.waitForExistence(timeout: 10))
        verify("Für die Türzustände fehlen aktuelle Daten")
        snap14("partialDoors")
        lock.tap()
        XCTAssertFalse(app.buttons["prepare.check"].firstMatch.exists)
        let retry = app.buttons["prepare.retry"].firstMatch
        XCTAssertTrue(retry.waitForExistence(timeout: 8))
        snap14("partialRetry")
        retry.tap()
        XCTAssertTrue(lock.waitForExistence(timeout: 8))
        XCTAssertTrue(lock.label.contains("Entriegeln"))
        XCTAssertFalse(button("Jetzt bestätigen").exists)
        snap14("doorsLive")
        lock.tap()
        XCTAssertTrue(button("Verriegeln").waitForExistence(timeout: 8))
        XCTAssertFalse(button("Jetzt bestätigen").exists)
        snap14("doorsUnlocked")
        lock.tap()
        XCTAssertTrue(button("Entriegeln").waitForExistence(timeout: 8))
        press("Kofferraum", match: "CONTAINS")
        verify("Kofferraum öffnen?")
        verify("am Fahrzeug schließen")
        snap14("trunkReview")
        press("Abbrechen")
        XCTAssertTrue(lock.waitForExistence(timeout: 8))
        app.buttons["tab.climate"].firstMatch.tap()
        XCTAssertTrue(button("Klima ein oder aus", match:"CONTAINS").waitForExistence(timeout: 6))
    }

    // Only measure the upper studio canvas. Exclude the swatch palette,
    // keyboard, status bar and controls below the car from the test.
    func redBodyPixels() -> Int {
        let photo = app.screenshot().image
        let w = 195, h = Int(195.0 * photo.size.height / photo.size.width)
        var pixels = [UInt8](repeating: 0, count: w*h*4)
        guard let cg = photo.cgImage else { return 0 }
        return pixels.withUnsafeMutableBytes { raw -> Int in
            guard let context = CGContext(data:raw.baseAddress,width:w,height:h,bitsPerComponent:8,bytesPerRow:4*w,
                space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)
            else { return 0 }
            context.draw(cg,in:CGRect(x:0,y:0,width:w,height:h))
            var red = 0
            for y in (h*16/100)..<(h*36/100) {
                for x in (w/8)..<(w*7/8) {
                    let i = 4*(y*w+x)
                    if Int(raw[i]) > 75 && Int(raw[i]) > Int(raw[i+1])+48 && Int(raw[i]) > Int(raw[i+2])+35 {
                        red += 1
                    }
                }
            }
            return red
        }
    }

    func expectRuby(_ red: Bool, file: StaticString = #filePath, line: UInt = #line) {
        let timeout = Date().addingTimeInterval(6)
        var pixels = redBodyPixels()
        while (pixels > 380) != red && Date() < timeout {
            RunLoop.current.run(until: Date().addingTimeInterval(0.20))
            pixels = redBodyPixels()
        }
        print("UIRESULT red body pixels", pixels)
        snap14(red ? "actualRuby" : "actualWhite")
        XCTAssertEqual(pixels > 380,red,"Rendered body colour",file:file,line:line)
    }

    func testFleetStudioPaint() {
        launchFixture("studio")
        press("Studio anpassen", match: "CONTAINS")
        verify("Mein Studio")
        let plate = app.textFields["modelPlate"].firstMatch
        XCTAssertTrue(plate.waitForExistence(timeout: 6))
        bringToMiddle(plate)
        let clear = app.buttons["clearPlate"].firstMatch
        XCTAssertTrue(clear.waitForExistence(timeout: 5))
        clear.tap()
        plate.typeText("LANE 21E")
        snap14("fleetEditing")
        plate.typeText("\n")
        let ruby = button("Lack · Rubin", match:"CONTAINS")
        bringToMiddle(ruby)
        ruby.tap()
        expectRuby(true)
        let pearl = button("Lack · Perlweiß", match:"CONTAINS")
        pearl.tap()
        expectRuby(false)
        app.buttons["tab.overview"].firstMatch.tap()
        XCUIDevice.shared.press(.home)
        app.activate()
        press("Studio anpassen", match:"CONTAINS")
        verify("Mein Studio")
        bringToMiddle(ruby)
        button("Lack · Flieder", match:"CONTAINS").tap()
        ruby.tap()
        expectRuby(true)
        bringToMiddle(plate)
        clear.tap()
        plate.typeText("\n")
        bringToMiddle(pearl)
        pearl.tap()
        expectRuby(false)
        ruby.tap()
        expectRuby(true)
        press("Perspektive wählen", match:"CONTAINS")
        press("3D erneut laden", match:"CONTAINS")
        expectRuby(true)
        XCTAssertEqual(plate.value as? String == "LANE 21E", false)
    }
}

extension VoltLaneTaps {
    func testWeeklyTravel() {
        launch()
        press("Demo starten",match:"CONTAINS")
        let more = app.buttons["tab.more"].firstMatch
        XCTAssertTrue(more.waitForExistence(timeout:8))
        more.tap()
        press("Fahrten",match:"CONTAINS")
        let older = app.buttons["week.older"].firstMatch
        let newer = app.buttons["week.newer"].firstMatch
        let today = app.buttons["week.today"].firstMatch
        let label = app.staticTexts["week.range"].firstMatch
        XCTAssertTrue(label.waitForExistence(timeout:8))
        XCTAssertTrue(older.exists && older.isEnabled)
        XCTAssertFalse(newer.isEnabled)
        let latest = label.label
        let pages = app.scrollViews["week.pages"].firstMatch
        XCTAssertTrue(pages.waitForExistence(timeout:5))
        snap14("weekNow")
        let from = pages.coordinate(withNormalizedOffset:CGVector(dx:0.16,dy:0.44))
        let to = pages.coordinate(withNormalizedOffset:CGVector(dx:0.88,dy:0.45))
        from.press(forDuration:0.07, thenDragTo:to,withVelocity:.slow,thenHoldForDuration:0.1)
        RunLoop.current.run(until:Date().addingTimeInterval(0.6))
        snap14("weekBack")
        let previous = label.label
        print("UIRESULT week",latest,previous)
        XCTAssertNotEqual(latest,previous)
        XCTAssertTrue(newer.isEnabled && today.isEnabled)
        let date = app.staticTexts["week.date"].firstMatch
        let before = date.label
        pages.coordinate(withNormalizedOffset:CGVector(dx:0.216,dy:0.52)).tap()
        XCTAssertNotEqual(date.label,before)
        XCTAssertEqual(label.label,previous)
        snap14("weekDay")
        to.press(forDuration:0.06,thenDragTo:from,withVelocity:.slow,thenHoldForDuration:0.08)
        RunLoop.current.run(until:Date().addingTimeInterval(0.6))
        XCTAssertEqual(label.label,latest)
        older.tap()
        RunLoop.current.run(until:Date().addingTimeInterval(0.5))
        XCTAssertEqual(label.label,previous)
        older.tap()
        RunLoop.current.run(until:Date().addingTimeInterval(0.5))
        XCTAssertNotEqual(label.label,previous)
        today.tap()
        RunLoop.current.run(until:Date().addingTimeInterval(0.5))
        XCTAssertEqual(label.label,latest)
        for option in ["7 T","14 T","30 T"] {
            press(option)
            XCTAssertFalse(older.exists)
            verify("Im Zeitraum")
        }
        press("Woche")
        XCTAssertTrue(older.waitForExistence(timeout:5))
        XCTAssertEqual(label.label,latest)
    }
}

extension VoltLaneTaps {
    func testRealInterval() {
        launchFixture("cadence")
        let start = Date()
        XCTAssertTrue(button("Entriegeln").waitForExistence(timeout: 13))
        XCTAssertFalse(button("Verriegeln").exists)
        let changed = button("Verriegeln")
        XCTAssertTrue(changed.waitForExistence(timeout: 43))
        let elapsed = Date().timeIntervalSince(start)
        print("UIRESULT passive state change", elapsed)
        XCTAssertGreaterThan(elapsed, 20)
        XCTAssertTrue(app.buttons["access.lock"].firstMatch.exists)
        XCTAssertFalse(app.buttons["prepare.wake"].exists)
        XCTAssertFalse(button("Jetzt bestätigen").exists)
        snap14("liveAfterInterval")
        app.buttons["tab.climate"].firstMatch.tap()
        app.swipeUp()
        app.buttons["tab.control"].firstMatch.tap()
        let resume = app.buttons["fleet.continueLive"].firstMatch
        XCTAssertTrue(resume.waitForExistence(timeout: 41))
        let paused = Date().timeIntervalSince(start)
        print("UIRESULT passive pause",paused)
        XCTAssertLessThan(paused,72)
        XCTAssertFalse(app.buttons["prepare.wake"].exists)
        snap14("minuteEnded")
    }

    func testLivePause() {
        launchFixture("quiet")
        let resume = app.buttons["fleet.continueLive"].firstMatch
        XCTAssertTrue(resume.waitForExistence(timeout: 12))
        snap14("livePause")
        resume.tap()
        let ready = app.descendants(matching: .any)["control.ready"].firstMatch
        XCTAssertTrue(ready.waitForExistence(timeout: 8))
        XCTAssertTrue(resume.waitForNonExistence(timeout: 6))
        XCTAssertFalse(app.buttons["prepare.wake"].exists)
        XCTAssertTrue(button("Klima ein oder aus", match: "CONTAINS").exists)
        snap14("liveActive")
        app.buttons["tab.control"].firstMatch.tap()
        let control = app.buttons["access.lock"].firstMatch
        XCTAssertTrue(control.waitForExistence(timeout:8))
        XCTAssertTrue(control.label.contains("Entriegeln"))
        snap14("liveLock")
    }
}

extension VoltLaneTaps {
    func testOfflineClimate() {
        launchFixture("offline")
        let begin = app.buttons["climate.prepare"].firstMatch
        let offer = app.buttons["prepare.offline"].firstMatch
        let link = app.buttons["control.connect"].firstMatch
        XCTAssertTrue(button("Weckversuch", match:"CONTAINS").waitForExistence(timeout: 13))
        XCTAssertTrue(begin.exists)
        XCTAssertFalse(offer.exists)
        snap14("offlineStand")
        link.tap()
        XCTAssertTrue(offer.waitForExistence(timeout: 8))
        XCTAssertFalse(app.buttons["prepare.wake"].exists)
        XCTAssertFalse(app.staticTexts.matching(NSPredicate(format:"label CONTAINS %@", "Danach ·")).firstMatch.exists)
        app.buttons["prepare.cancel"].firstMatch.tap()
        XCTAssertTrue(begin.waitForExistence(timeout: 6))
        begin.tap()
        XCTAssertTrue(offer.waitForExistence(timeout: 6))
        verify("Tesla ist offline")
        verify("Danach · Klima einschalten")
        snap14("offlineQuestion")
        offer.tap()
        let power = button("Klima ein oder aus", match:"CONTAINS")
        XCTAssertTrue(power.waitForExistence(timeout: 16))
        XCTAssertTrue(offer.waitForNonExistence(timeout:5))
        XCTAssertFalse(button("Jetzt bestätigen").exists)
        XCTAssertEqual(power.value as? String, "Klima aktiv")
        snap14("offlineAwake")
        power.tap()
        XCTAssertTrue(power.waitForExistence(timeout: 6))
        XCTAssertEqual(power.value as? String, "Klima aus")
        XCTAssertFalse(offer.exists)
    }
}

extension VoltLaneTaps {
    func fromEdge(_ fraction: CGFloat, at y: CGFloat = 0.46) {
        let start = app.coordinate(withNormalizedOffset: .init(dx: 0.004, dy: y))
        let end = app.coordinate(withNormalizedOffset: .init(dx: fraction, dy: y + 0.008))
        start.press(forDuration: 0.04, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.1)
        Thread.sleep(forTimeInterval: 0.45)
    }
    func testAppleEdge() {
        launch()
        press("Demo starten", match: "CONTAINS")
        let doors = app.buttons["tab.control"].firstMatch
        XCTAssertTrue(doors.waitForExistence(timeout: 10))
        doors.tap()
        let left = app.buttons["access.doorFL"].firstMatch
        XCTAssertTrue(left.waitForExistence(timeout: 10))
        app.buttons["tab.climate"].firstMatch.tap()
        let climate = app.buttons["tab.climate"].firstMatch
        XCTAssertTrue(climate.isSelected)
        fromEdge(0.13)
        XCTAssertTrue(climate.isSelected)
        fromEdge(0.74, at: 0.28)
        XCTAssertTrue(left.waitForExistence(timeout: 7))
        XCTAssertTrue(doors.isSelected)
        fromEdge(0.68, at: 0.66)
        XCTAssertTrue(app.buttons["tab.overview"].firstMatch.isSelected)
        fromEdge(0.71)
        XCTAssertTrue(app.buttons["tab.overview"].firstMatch.isSelected)
        app.buttons["tab.more"].firstMatch.tap()
        XCTAssertTrue(app.buttons["tab.more"].firstMatch.isSelected)
        fromEdge(0.78)
        XCTAssertFalse(app.buttons["tab.more"].firstMatch.isSelected)
    }

    func testWideEdges() {
        launch()
        press("Demo starten", match: "CONTAINS")
        let controls = app.buttons["tab.control"].firstMatch
        XCTAssertTrue(controls.waitForExistence(timeout: 12))
        defer { XCUIDevice.shared.orientation = .portrait }
        let spinner = app.descendants(matching: .any).matching(NSPredicate(format: "label == '3D-Modell wird geladen' OR label == 'Loading 3D model'")).firstMatch
        if spinner.exists { XCTAssertTrue(spinner.waitForNonExistence(timeout: 65)) }
        for left in [true, false] {
            XCUIDevice.shared.orientation = left ? .landscapeLeft : .landscapeRight
            Thread.sleep(forTimeInterval: 2)
            XCTAssertGreaterThan(app.frame.width, app.frame.height)
            XCTAssertTrue(controls.waitForExistence(timeout: 7))
            XCTAssertTrue(controls.isHittable)
            snap14(left ? "wideLeft" : "wideRight")
            controls.tap()
            XCTAssertTrue(controls.isSelected)
            fromEdge(0.65, at: 0.69)
            snap14(left ? "wideReturnLeft" : "wideReturnRight")
            XCTAssertTrue(app.buttons["tab.overview"].firstMatch.isSelected)
        }
    }
}
extension VoltLaneTaps {
    func testBoardGallery() {
        continueAfterFailure = false
        app.launchArguments = ["-AppleLanguages", "(de)", "-AppleLocale", "de_DE", "-sf.language.v1", "de", "--panel-gallery"]
        app.launch()
        XCTAssertTrue(app.staticTexts["demo.gallery"].waitForExistence(timeout:15))
        snap14("gallery")
    }
    func testLocalActivity() {
        launchFixture("display")
        let display = app.buttons["display.settings"].firstMatch
        XCTAssertTrue(display.waitForExistence(timeout:15))
        for _ in 0..<7 where !display.isHittable { app.swipeUp() }
        XCTAssertTrue(display.isHittable)
        print("ACTIVITY", display.label)
        XCTAssertTrue(display.label.contains("Live-Aktivität läuft"))
        snap14("activitySection")
        display.tap()
        let preview = app.buttons["preview.2"].firstMatch
        XCTAssertTrue(preview.waitForExistence(timeout:9))
        if !preview.isHittable { app.swipeUp() }
        preview.tap()
        let mid = app.coordinate(withNormalizedOffset: .init(dx:0.54,dy:0.75))
        mid.press(forDuration:0.15,thenDragTo:app.coordinate(withNormalizedOffset: .init(dx:0.54,dy:0.30)),withVelocity:.slow,thenHoldForDuration:0.15)
        snap14("largeCard")
        XCTAssertFalse(app.staticTexts["Widget-Daten konnten nicht gespeichert werden."].exists)
        XCUIDevice.shared.press(.home)
        Thread.sleep(forTimeInterval:2)
        let island = XCTAttachment(screenshot:XCUIScreen.main.screenshot())
        island.name="island"; island.lifetime = .keepAlways; add(island)
        let spring = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        spring.coordinate(withNormalizedOffset: .init(dx:0.445,dy:0.035)).press(forDuration:1.6)
        Thread.sleep(forTimeInterval:0.36)
        let expanded = XCTAttachment(screenshot:XCUIScreen.main.screenshot())
        expanded.name="expanded"; expanded.lifetime = .keepAlways; add(expanded)
        app.activate()
    }
}

extension VoltLaneTaps {
    func testDrivingInBothDirections() {
        for (scenario, gear, speed) in [("forward", "D", "68 km/h"), ("reverse","R","5 km/h")] {
            launchFixture(scenario)
            XCTAssertTrue(app.staticTexts["Aurora"].firstMatch.waitForExistence(timeout:10))
            let sample = app.descendants(matching: .any)["motion.sample"].firstMatch
            XCTAssertTrue(sample.waitForExistence(timeout:9))
            if sample.exists {
                XCTAssertTrue(sample.label.contains(gear) && sample.label.contains(speed))
                XCTAssertTrue(sample.label.contains(":"))
                Thread.sleep(forTimeInterval: 3)
                snap14(scenario)
            }
            app.terminate()
        }
    }
}


extension VoltLaneTaps {
    func testSettingsPair() {
        launchFixture("pair")
        let pair = app.buttons["sync.settings"].firstMatch
        XCTAssertTrue(pair.waitForExistence(timeout:14))
        for _ in 0..<7 where !pair.isHittable { app.swipeUp() }
        XCTAssertTrue(pair.isHittable)
        XCTAssertTrue(pair.label.contains("Verschlüsselt verbunden"))
        pair.tap()
        let row = app.switches.firstMatch
        XCTAssertTrue(row.waitForExistence(timeout:4))
        let swipe = app.coordinate(withNormalizedOffset:.init(dx:0.5,dy:0.8))
        swipe.press(forDuration:0.13,thenDragTo:app.coordinate(withNormalizedOffset:.init(dx:0.5,dy:0.35)),withVelocity:.slow,thenHoldForDuration:0.15)
        snap14("settingsPair")
    }
}

#if targetEnvironment(simulator)
extension VoltLaneTaps {
    func testLiquidGlass() {
        func openGlass() {
            launch()
            press("Demo starten", match: "CONTAINS")
            press("Studio anpassen", match: "CONTAINS")
            press("Glas")
        }
        let slider = app.sliders["glass.intensity"].firstMatch
        func number() -> Int {
            XCTAssertTrue(slider.waitForExistence(timeout: 4))
            return Int(((slider.value as? String) ?? "").filter(\.isNumber)) ?? -1
        }
        func choose(_ id: String, _ expected: Int, _ label: String) {
            let item = app.buttons["glass." + id].firstMatch
            XCTAssertTrue(item.waitForExistence(timeout: 4))
            XCTAssertTrue(item.isHittable)
            item.tap()
            XCTAssertEqual(number(), expected)
            XCTAssertTrue(item.isSelected)
            RunLoop.current.run(until: Date().addingTimeInterval(0.65))
            snap14(label)
        }
        openGlass()
        choose("off", 0, "glassOff")
        slider.adjust(toNormalizedSliderPosition: 0.42)
        let chosen = number()
        XCTAssertTrue((25...57).contains(chosen))
        snap14("glassCustom")
        app.terminate()
        openGlass()
        XCTAssertEqual(number(), chosen)
        choose("full", 100, "glassFull")
        app.buttons["tab.overview"].firstMatch.tap()
        RunLoop.current.run(until: Date().addingTimeInterval(1.7))
        snap14("glassHomeFull")
        press("Studio anpassen", match: "CONTAINS")
        press("Glas")
        XCTAssertEqual(number(), 100)
        choose("default", 65, "glassDefault")
        press("Design")
        XCTAssertTrue(button("Namen übernehmen").waitForExistence(timeout: 5))
    }
}
#endif

extension VoltLaneTaps {
    func testDriverGuide() {
        launchFixture("monitor")
        let source = app.buttons["nearby.source"].firstMatch
        XCTAssertTrue(source.waitForExistence(timeout:8))
        source.tap()
        let setup = app.buttons["nearby.driver"].firstMatch
        XCTAssertTrue(setup.waitForExistence(timeout:8))
        for _ in 0..<4 where !setup.isHittable { app.swipeUp() }
        snap14("driverEntry")
        setup.tap()
        let offer = app.buttons["monitor.offer"].firstMatch
        XCTAssertTrue(offer.waitForExistence(timeout:6))
        XCTAssertTrue(offer.label.contains("Fahrerschlüssel"))
        snap14("driverOffer")
        offer.tap()
        let cancel = app.buttons["monitor.cancel"].firstMatch
        XCTAssertTrue(cancel.waitForExistence(timeout:5))
        XCTAssertFalse(app.buttons["monitor.done"].firstMatch.exists)
        snap14("driverCard")
        let verify = app.buttons["monitor.verify"].firstMatch
        XCTAssertTrue(verify.waitForExistence(timeout: 5))
        verify.tap()
        let done = app.buttons["monitor.done"].firstMatch
        XCTAssertTrue(done.waitForExistence(timeout: 6))
        XCTAssertFalse(offer.exists)
        snap14("driverAccepted")
        done.tap()
        XCTAssertTrue(setup.waitForExistence(timeout:6))
    }

    func testLocalMotionAndDoors() {
        continueAfterFailure = false
        launchFixture("localDrive")
        let live = app.buttons["nearby.live"].firstMatch
        XCTAssertTrue(live.waitForExistence(timeout: 10))
        let sample = app.descendants(matching: .any)["motion.sample"].firstMatch
        XCTAssertTrue(sample.waitForExistence(timeout: 8))
        XCTAssertTrue(sample.label.contains("20 km/h") && sample.label.contains("D"))
        wait(for:[XCTNSPredicateExpectation(predicate:NSPredicate(format:"label CONTAINS %@", "150 km/h"),object:sample)],timeout:10)
        snap14("localSpeed")
        live.tap()
        let disclosure = button("Lokale Messwerte",match:"CONTAINS")
        XCTAssertTrue(disclosure.waitForExistence(timeout:8))
        disclosure.tap()
        for kind in [1,2,3,4] {
            let row = app.descendants(matching:.any)["nearby.category.\(kind)"].firstMatch
            XCTAssertTrue(row.waitForExistence(timeout:5))
            XCTAssertTrue(row.label.contains(":"))
        }
        snap14("localReadings")
        app.buttons["tab.control"].firstMatch.tap()
        let door = app.descendants(matching:.any)["access.doorFL"].firstMatch
        XCTAssertTrue(door.waitForExistence(timeout:6))
        wait(for:[XCTNSPredicateExpectation(predicate:NSPredicate(format:"value == %@", "Offen"),object:door)],timeout:6)
        XCTAssertEqual(app.descendants(matching:.any)["access.doorFR"].firstMatch.value as? String,"Zu")
        Thread.sleep(forTimeInterval: 2)
        snap14("localDoors")
    }

    func testDriverControls() {
        launchFixture("driver")
        let live = app.descendants(matching:.any)["nearby.live"].firstMatch
        XCTAssertTrue(live.waitForExistence(timeout:8))
        XCTAssertTrue(live.label.contains("Steuern"))
        snap14("driverOverview")
        app.buttons["tab.climate"].firstMatch.tap()
        let power = button("Klima ein oder aus", match:"CONTAINS")
        XCTAssertTrue(power.waitForExistence(timeout:7))
        XCTAssertFalse(app.buttons["climate.prepare"].exists)
        XCTAssertEqual(power.value as? String,"Klima aus")
        power.tap()
        wait(for:[XCTNSPredicateExpectation(predicate:NSPredicate(format:"value == %@", "Klima aktiv"),object:power)],timeout:6)
        snap14("driverClimate")
        power.tap()
        wait(for:[XCTNSPredicateExpectation(predicate:NSPredicate(format:"value == %@", "Klima aus"),object:power)],timeout:6)
        app.buttons["tab.control"].firstMatch.tap()
        let lock = app.buttons["access.lock"].firstMatch
        XCTAssertTrue(lock.waitForExistence(timeout:7))
        XCTAssertTrue(lock.isHittable)
        let label = lock.label
        lock.tap()
        XCTAssertTrue(lock.waitForExistence(timeout:6))
        wait(for:[XCTNSPredicateExpectation(predicate:NSPredicate(format:"label != %@", label),object:lock)],timeout:6)
        snap14("driverControl")
        XCTAssertFalse(app.buttons["prepare.wake"].exists)
    }

    func testMonitorGuide() {
        for scenario in ["monitor", "noPark"] {
            launchFixture(scenario)
            let source = app.buttons["nearby.source"].firstMatch
            XCTAssertTrue(source.waitForExistence(timeout:8))
            XCTAssertFalse(app.descendants(matching:.any)["nearby.live"].firstMatch.exists)
            source.tap()
            let setup = app.buttons["nearby.setup"].firstMatch
            XCTAssertTrue(setup.waitForExistence(timeout:8))
            for _ in 0..<4 where !setup.isHittable { app.swipeUp() }
            XCTAssertTrue(setup.isHittable)
            snap14(scenario + "Entry")
            setup.tap()
            let offer = app.buttons["monitor.offer"].firstMatch
            let check = app.buttons["monitor.checkPark"].firstMatch
            if scenario == "monitor" {
                XCTAssertTrue(offer.waitForExistence(timeout:7))
                XCTAssertFalse(check.exists)
                snap14("monitorOffer")
                offer.tap()
                let cancel = app.buttons["monitor.cancel"].firstMatch
                XCTAssertTrue(cancel.waitForExistence(timeout:7))
                XCTAssertFalse(offer.exists)
                XCTAssertFalse(app.buttons["monitor.done"].firstMatch.exists)
                snap14("monitorCard")
                cancel.tap()
            } else {
                XCTAssertTrue(check.waitForExistence(timeout:7))
                XCTAssertFalse(offer.exists)
                snap14("monitorPark")
                app.buttons["monitor.close"].firstMatch.tap()
            }
            XCTAssertTrue(setup.waitForExistence(timeout:5))
            app.terminate()
        }
    }

    func testBluetoothSearch() {
        for scenario in ["search", "linked"] {
            launchFixture(scenario)
            let source = app.buttons["nearby.source"].firstMatch
            XCTAssertTrue(source.waitForExistence(timeout:8))
            XCTAssertFalse(app.descendants(matching:.any)["nearby.live"].firstMatch.exists)
            XCTAssertTrue(source.label.contains("Bluetooth"))
            snap14(scenario + "Overview")
            source.tap()
            let action = app.descendants(matching:.any)[scenario == "search" ? "nearby.retry" : "nearby.check"].firstMatch
            XCTAssertTrue(action.waitForExistence(timeout:7))
            for _ in 0..<4 where !action.isHittable { app.swipeUp() }
            XCTAssertTrue(action.isHittable)
            snap14(scenario + "Settings")
            app.terminate()
        }
    }

    func testNearbyOverview() {
        launchFixture("nearby")
        XCTAssertTrue(app.staticTexts["nearby.live"].firstMatch.waitForExistence(timeout:8) ||
                      app.descendants(matching:.any)["nearby.live"].firstMatch.waitForExistence(timeout:3))
        XCTAssertFalse(app.buttons["fleet.continueLive"].exists)
        snap14("localOverview")
        app.buttons["tab.climate"].firstMatch.tap()
        XCTAssertTrue(app.buttons["climate.prepare"].firstMatch.waitForExistence(timeout:7))
        snap14("localClimate")
        app.buttons["tab.overview"].firstMatch.tap()
        let settings = app.buttons.matching(NSPredicate(format:"label BEGINSWITH %@", "Bluetooth · ")).firstMatch
        XCTAssertTrue(settings.waitForExistence(timeout:6))
        settings.tap()
        let status = app.descendants(matching:.any)["nearby.status"].firstMatch
        XCTAssertTrue(status.waitForExistence(timeout:8))
        for _ in 0..<7 where !status.isHittable { app.swipeUp() }
        XCTAssertTrue(status.label.contains("Über Bluetooth verbunden"))
        snap14("nearbySettings")
    }

    private func startCycle(_ name:String) {
        continueAfterFailure = false
        app.launchArguments = ["-AppleLanguages", "(de)", "-AppleLocale", "de_DE", "-sf.language.v1", "de",
                               "-fixture.car", name, "--commute-check"]
        app.launch()
        XCTAssertTrue(app.buttons["Preheat"].waitForExistence(timeout:9))
    }
    private func cycle(_ action:String, _ expected:String, timeout:Double = 5) {
        if !action.isEmpty { app.buttons[action].tap() }
        let indicator = app.staticTexts["proof.state"].firstMatch
        let changed = XCTNSPredicateExpectation(predicate:NSPredicate(format:"label == %@", expected), object:indicator)
        XCTAssertEqual(XCTWaiter.wait(for:[changed],timeout:timeout),.completed,action + " · " + indicator.label)
    }
    func testCommuteWithActivityKit() {
        startCycle("commute")
        cycle("Preheat","open off none 75")
        snap14("realPreheat")
        cycle("Target","ended")
        cycle("Drift","ended")
        cycle("Off","ended")
        cycle("Preheat","open off none 75")
        cycle("Drive","ended")
        cycle("Park","ended")
        cycle("Cached","ended")
        cycle("Drift","ended")
        cycle("Keep","open on none")
        cycle("Dog","open dog none")
        cycle("Camp","open camp none")
        cycle("Guard","open camp guard")
        cycle("Off","open none guard")
    }
    func testExpiryWithActivityKit() {
        startCycle("expiry")
        cycle("Expiring","open off none 75")
        cycle("","ended",timeout:11)
    }
}

extension VoltLaneTaps {
    func testDatedLiveSamples() {
        continueAfterFailure = false
        app.launchArguments = ["-AppleLanguages", "(de)", "-AppleLocale", "de_DE", "-sf.language.v1", "de", "--live-gallery"]
        app.launch()
        XCTAssertTrue(app.staticTexts["proof.samples"].firstMatch.waitForExistence(timeout:10))
        XCTAssertTrue(app.descendants(matching:.any).matching(NSPredicate(format:"label CONTAINS %@", "Keine aktuellen Daten")).firstMatch.exists)
        snap14("liveSamples")
    }
}

extension VoltLaneTaps {
    func testRollingTravel() {
        launch()
        press("Demo starten",match:"CONTAINS")
        let more = app.buttons["tab.more"].firstMatch
        XCTAssertTrue(more.waitForExistence(timeout:8))
        more.tap()
        press("Fahrten",match:"CONTAINS")
        XCTAssertTrue(app.staticTexts["week.range"].firstMatch.waitForExistence(timeout:8))
        let pages = app.scrollViews["range.pages"].firstMatch
        let range = app.staticTexts["range.range"].firstMatch
        let date = app.staticTexts["range.date"].firstMatch
        let older = app.buttons["range.older"].firstMatch
        let newer = app.buttons["range.newer"].firstMatch
        let today = app.buttons["range.today"].firstMatch
        var back = ""
        for count in [7,14,30] {
            press("\(count) T")
            XCTAssertTrue(range.waitForExistence(timeout:5))
            XCTAssertTrue(pages.waitForExistence(timeout:6))
            RunLoop.current.run(until:Date().addingTimeInterval(0.42))
            let latest = range.label
            XCTAssertFalse(latest.isEmpty)
            XCTAssertTrue(older.isEnabled && !newer.isEnabled && !today.isEnabled)
            let from = pages.coordinate(withNormalizedOffset:CGVector(dx:0.12,dy:0.45))
            let to = pages.coordinate(withNormalizedOffset:CGVector(dx:0.88,dy:0.45))
            let was = date.label
            pages.coordinate(withNormalizedOffset:CGVector(dx:0.29,dy:0.46)).tap()
            XCTAssertNotEqual(date.label,was)
            XCTAssertEqual(range.label,latest)
            snap14("range\(count)")
            from.press(forDuration:0.07, thenDragTo:to,withVelocity:.slow,thenHoldForDuration:0.1)
            RunLoop.current.run(until:Date().addingTimeInterval(0.60))
            let earlier = range.label
            XCTAssertNotEqual(latest,earlier)
            XCTAssertTrue(newer.isEnabled && today.isEnabled)
            snap14("older\(count)")
            to.press(forDuration:0.06,thenDragTo:from,withVelocity:.slow,thenHoldForDuration:0.08)
            RunLoop.current.run(until:Date().addingTimeInterval(0.55))
            XCTAssertEqual(range.label,latest)
            older.tap()
            RunLoop.current.run(until:Date().addingTimeInterval(0.5))
            XCTAssertEqual(range.label,earlier)
            if count == 7 { back = earlier }
            else {
                today.tap()
                RunLoop.current.run(until:Date().addingTimeInterval(0.5))
                XCTAssertEqual(range.label,latest)
            }
        }
        press("7 T")
        RunLoop.current.run(until:Date().addingTimeInterval(0.6))
        XCTAssertEqual(range.label,back)
        today.tap()
        XCTAssertTrue(app.buttons["range.today"].exists)
        press("Woche")
        XCTAssertTrue(app.staticTexts["week.range"].firstMatch.waitForExistence(timeout:6))
    }
}

extension VoltLaneTaps {
    func openStudioWheel(_ id:String="wheel.open",fixture:String="studio"){
        launchFixture(fixture)
        press("Studio anpassen",match:"CONTAINS")
        verify("Mein Studio")
        visitWheel(id)
    }
    func visitWheel(_ id:String){
        let entry=app.buttons[id].firstMatch
        XCTAssertTrue(entry.waitForExistence(timeout:8))
        bringToMiddle(entry)
        entry.tap()
        XCTAssertTrue(app.buttons["wheel.apply"].firstMatch.waitForExistence(timeout:7))
    }
    func wheelButton(_ id:String)->XCUIElement {
        let control=app.buttons[id].firstMatch
        XCTAssertTrue(control.waitForExistence(timeout:6),id)
        return control
    }
    func stableWheel(_ id:String,_ delay:Double=1.1) {
        RunLoop.current.run(until:Date().addingTimeInterval(delay))
        snap14(id)
    }
    func testWheelCatalog(){
        openStudioWheel()
        stableWheel("wheelCatalog",2.4)
        press("20″")
        wheelButton("wheel.style.uberturbine").tap()
        stableWheel("wheelTurbine")
        wheelButton("wheel.zoom").tap()
        stableWheel("wheelFull")
        press("Aus Foto")
        XCTAssertTrue(wheelButton("wheel.file").isHittable)
        XCTAssertFalse(wheelButton("wheel.apply").isEnabled)
        snap14("wheelFromPhoto")
        press("Serienfelgen")
        wheelButton("wheel.apply").tap()
        verify("Mein Studio")
        XCTAssertTrue(wheelButton("wheel.open").label.contains("Überturbine"))
        stableWheel("wheelApplied")
        visitWheel("wheel.open")
        wheelButton("wheel.style.aero").tap()
        wheelButton("wheel.cancel").tap()
        XCTAssertTrue(wheelButton("wheel.open").label.contains("Überturbine"))
    }
    func testStyleProposal(){
        openStudioWheel("design.open")
        XCTAssertFalse(wheelButton("wheel.apply").isEnabled)
        stableWheel("designBefore",2.0)
        wheelButton("design.fleet").tap()
        let field=wheelButton("design.field.paint")
        XCTAssertTrue(field.isSelected)
        stableWheel("designFound")
        field.tap()
        XCTAssertFalse(field.isSelected)
        stableWheel("designPartial")
        wheelButton("wheel.apply").tap()
        verify("Mein Studio")
        XCTAssertTrue(wheelButton("wheel.open").label.contains("Überturbine"))
        XCTAssertTrue(button("Lack · Perlweiß",match:"CONTAINS").isSelected)
    }
}

extension VoltLaneTaps {
    func testWheelRotation() {
        openStudioWheel()
        wheelButton("wheel.style.aero").tap()
        XCUIDevice.shared.orientation = .landscapeLeft
        defer {XCUIDevice.shared.orientation = .portrait}
        stableWheel("rimWide", 2.3)
        XCTAssertTrue(wheelButton("wheel.apply").isHittable)
        XCTAssertTrue(wheelButton("wheel.style.aero").isSelected)
        XCTAssertTrue(wheelButton("wheel.zoom").isHittable)
        XCUIDevice.shared.orientation = .portrait
        stableWheel("rimUpright", 1.4)
        XCTAssertTrue(wheelButton("wheel.style.aero").isSelected)
        wheelButton("wheel.cancel").tap()
        verify("Mein Studio")
    }
}

extension VoltLaneTaps {
    func testCameraTray() {
        continueAfterFailure = false
        launchFixture("driver")
        let camera = button("Perspektive wählen",match:"CONTAINS")
        XCTAssertTrue(camera.waitForExistence(timeout:15))
        let spinner = app.descendants(matching:.any).matching(NSPredicate(format:"label == '3D-Modell wird geladen' OR label == 'Loading 3D model'")).firstMatch
        if spinner.exists { XCTAssertTrue(spinner.waitForNonExistence(timeout:60)) }
        RunLoop.current.run(until: Date().addingTimeInterval(1.0))
        snap14("clearOverview")
        let frame = camera.frame
        let center = camera.coordinate(withNormalizedOffset:CGVector(dx:0.72,dy:0.5))
        center.press(forDuration:0.1,thenDragTo:center.withOffset(CGVector(dx:-max(55,frame.width*0.65),dy:0)))
        wait(for:[XCTNSPredicateExpectation(predicate:NSPredicate(format:"value == %@", "Front"),object:camera)],timeout:9)
        RunLoop.current.run(until: Date().addingTimeInterval(0.35))
        camera.tap()
        let profile = app.buttons["lens.side"].firstMatch
        XCTAssertTrue(profile.waitForExistence(timeout:6))
        XCTAssertTrue(profile.isHittable)
        XCTAssertEqual(profile.label,"Profil")
        XCTAssertFalse(app.buttons["lens.port"].exists)
        snap14("lenses")
        press("Details")
        let port = app.buttons["lens.port"].firstMatch
        XCTAssertTrue(port.waitForExistence(timeout:6))
        XCTAssertFalse(profile.exists)
        snap14("detailLenses")
        port.tap()
        wait(for:[XCTNSPredicateExpectation(predicate:NSPredicate(format:"value == %@", "Anschluss"),object:camera)],timeout:7)
        camera.tap()
        XCTAssertTrue(port.waitForExistence(timeout:6))
        press("Fahrzeug")
        XCTAssertTrue(profile.waitForExistence(timeout:6))
        profile.tap()
        wait(for:[XCTNSPredicateExpectation(predicate:NSPredicate(format:"value == %@", "Profil"),object:camera)],timeout:7)
        app.buttons["tab.more"].firstMatch.tap()
        XCTAssertTrue(button("Software",match:"CONTAINS").waitForExistence(timeout:6))
        snap14("moreCompact")
    }
    func testShortcutStates() {
        launch()
        press("Demo starten", match: "CONTAINS")
        let climate = app.buttons["quick.climate"].firstMatch
        let charge = app.buttons["quick.charge"].firstMatch
        let lock = app.buttons["quick.lock"].firstMatch
        XCTAssertTrue(climate.waitForExistence(timeout: 13))
        XCTAssertEqual(climate.label, "Klima")
        XCTAssertEqual(climate.value as? String, "Inaktiv")
        XCTAssertEqual(charge.label, "Laden")
        XCTAssertEqual(charge.value as? String, "Aktiv")
        XCTAssertEqual(lock.value as? String, "Verriegelt")
        climate.tap()
        wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format:"value == %@", "Aktiv"), object:climate)],timeout:7)
        XCTAssertEqual(climate.label, "Klima")
        settleStudio24("shortcutOn")
        RunLoop.current.run(until: Date().addingTimeInterval(1.85))
        snap14("shortcutActive")
        climate.tap()
        wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format:"value == %@", "Inaktiv"), object:climate)],timeout:7)
        snap14("shortcutOff")
    }

    func testQuickStatesInEnglish() {
        continueAfterFailure = false
        app.launchEnvironment.removeValue(forKey:"VOLTLANE_SIMULATED_CAR")
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US", "-sf.didStart.v1", "NO", "-sf.language.v1", "en"]
        app.launch()
        press("Start demo", match: "CONTAINS")
        let climate = app.buttons["quick.climate"].firstMatch
        XCTAssertTrue(climate.waitForExistence(timeout: 13))
        XCTAssertEqual(climate.label, "Climate")
        XCTAssertEqual(climate.value as? String, "Inactive")
        XCTAssertEqual(app.buttons["quick.lock"].firstMatch.value as? String, "Locked")
        XCTAssertEqual(app.buttons["quick.charge"].firstMatch.value as? String, "Active")
        settleStudio24("quickEnglish")
    }

    func testStoredShortcutStates() {
        launchFixture("cachedUpdate")
        settleStudio24("stored31")
        for (id, value) in [("lock","Verriegelt"),("climate","Inaktiv"),("charge","Aktiv"),("trunk","Zu")] {
            let item = app.buttons["quick." + id].firstMatch
            XCTAssertTrue(item.waitForExistence(timeout: 6))
            let status = item.value as? String ?? ""
            XCTAssertTrue(status.contains(value) && status.contains("Letzter Stand"), id + " " + status)
        }
    }

    func testRealChargeControls() {
        launchFixture("chargeWelcome")
        let charge = app.buttons["quick.charge"].firstMatch
        XCTAssertTrue(charge.waitForExistence(timeout: 13))
        XCTAssertEqual(charge.label, "Laden")
        XCTAssertEqual(charge.value as? String, "Aktiv")
        charge.tap()
        XCTAssertTrue(button("Laden stoppen", match:"CONTAINS").waitForExistence(timeout: 8))
        XCTAssertFalse(app.buttons["demo.replayCable"].exists)
        XCTAssertFalse(button("Anschlussanimation wiederholen").exists)
        XCTAssertFalse(button("Kabel abziehen", match:"CONTAINS").exists)
        settleStudio24("chargeControls")
        RunLoop.current.run(until: Date().addingTimeInterval(2.0))
        snap14("chargeReady")
    }

    func testWelcomeCharge() {
        launchFixture("chargeWelcome")
        let update = app.buttons["release.open"].firstMatch
        XCTAssertTrue(update.waitForExistence(timeout:18))
        let port = button("Perspektive wählen",match:"CONTAINS")
        wait(for:[XCTNSPredicateExpectation(predicate:NSPredicate(format:"value == %@", "Anschluss"),object:port)],timeout:45)
        RunLoop.current.run(until: Date().addingTimeInterval(1.1))
        snap14("energyCable")
        wait(for:[XCTNSPredicateExpectation(predicate:NSPredicate(format:"value == %@", "Studio"),object:port)],timeout:9)
        RunLoop.current.run(until: Date().addingTimeInterval(1.7))
        snap14("energyHome")
        let ruler = app.buttons["energy.switch"].firstMatch
        XCTAssertTrue(ruler.waitForExistence(timeout:6))
        if !ruler.isHittable || ruler.frame.midY > app.frame.maxY * 0.84 {
            app.coordinate(withNormalizedOffset:CGVector(dx:0.80,dy:0.79)).press(forDuration:0.1,
                thenDragTo:app.coordinate(withNormalizedOffset:CGVector(dx:0.80,dy:0.60)))
        }
        ruler.tap()
        XCTAssertTrue(ruler.label.contains("19"))
        snap14("energyScale")
        if !update.isHittable { app.swipeDown() }
        update.tap()
        XCTAssertTrue(app.staticTexts["release.status"].waitForExistence(timeout:8))
        snap14("releaseInfo")
    }
    func testSavedDownload() {
        launchFixture("savedDownload")
        let update = app.buttons["release.open"].firstMatch
        XCTAssertTrue(update.waitForExistence(timeout:18))
        XCTAssertTrue(update.label.contains("Update wird geladen"))
        XCTAssertTrue(update.label.contains("42%"))
        XCTAssertTrue(update.label.contains("Speicher"))
        let loading = app.descendants(matching:.any).matching(NSPredicate(format:"label == '3D-Modell wird geladen' OR label == 'Loading 3D model'")).firstMatch
        if loading.exists { XCTAssertTrue(loading.waitForNonExistence(timeout:65)) }
        snap14("savedDownload")
        update.tap()
        XCTAssertTrue(app.staticTexts["release.status"].waitForExistence(timeout:12))
        snap14("savedDownloadDetail")
    }
    func testSavedUpdate() {
        launchFixture("cachedUpdate")
        let update = app.buttons["release.open"].firstMatch
        XCTAssertTrue(update.waitForExistence(timeout:18))
        XCTAssertTrue(update.label.contains("WLAN"))
        snap14("savedRelease")
        app.buttons["release.hide"].firstMatch.tap()
        XCTAssertTrue(update.waitForNonExistence(timeout:6))
        snap14("savedHidden")
    }
    func testChargeGap() {
        launchFixture("lostCharge")
        let reading = app.buttons["energy.open"].firstMatch
        XCTAssertTrue(reading.waitForExistence(timeout:18))
        XCTAssertTrue(reading.label.contains("Zuletzt geladen"))
        snap14("chargeGap")
    }
}
extension VoltLaneTaps {
    func testVehicleInstall() {
        launchFixture("install")
        let review = app.buttons["release.review"].firstMatch
        XCTAssertTrue(review.waitForExistence(timeout:18))
        snap14("installReady")
        review.tap()
        let commit = button("Installation bestätigen",match:"CONTAINS")
        XCTAssertTrue(commit.waitForExistence(timeout:16))
        snap14("installWarning")
        press("Abbrechen")
        XCTAssertTrue(review.waitForExistence(timeout:8))
        review.tap()
        XCTAssertTrue(commit.waitForExistence(timeout:16))
        commit.tap()
        let state = app.staticTexts["release.status"].firstMatch
        wait(for:[XCTNSPredicateExpectation(predicate:NSPredicate(format:"label CONTAINS %@", "Installation geplant"),object:state)],timeout:26)
        XCTAssertFalse(review.exists)
        snap14("installScheduled")
    }
}
extension VoltLaneTaps {
    func testCabinInspection() {
        showroomLaunch24()
        press("Demo starten",match:"CONTAINS")
        let climate=app.buttons["tab.climate"].firstMatch
        XCTAssertTrue(climate.waitForExistence(timeout:12))
        climate.tap()
        let zoom=app.buttons["cabin.zoom"].firstMatch
        XCTAssertTrue(zoom.waitForExistence(timeout:60))
        let left=app.buttons["cabin.heat.leftSeat"].firstMatch
        let right=app.buttons["cabin.heat.rightSeat"].firstMatch
        let defrost=app.buttons["cabin.defrost"].firstMatch
        settleStudio24("climate29")
        XCTAssertTrue(left.isHittable && right.isHittable && defrost.isHittable)
        let start=left.frame.midX
        XCTAssertLessThan(start,app.frame.width*0.36)
        zoom.tap()
        XCTAssertTrue(left.waitForExistence(timeout:6))
        XCTAssertGreaterThan(left.frame.midX,start)
        XCTAssertLessThan(left.frame.midX,right.frame.midX)
        let before=left.value as? String, other=right.value as? String
        left.tap()
        let until=XCTNSPredicateExpectation(predicate:NSPredicate(format:"value != %@",before ?? ""),object:left)
        XCTAssertEqual(XCTWaiter.wait(for:[until],timeout:6),.completed)
        XCTAssertEqual(other,right.value as? String)
        settleStudio24("climateZoom29")
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        // Wait for the landscape layout itself. XCUIDevice.orientation may change
        // while the preceding portrait accessibility tree is still visible.
        let wide = XCTNSPredicateExpectation(predicate:NSPredicate { _,_ in
            self.app.frame.width > self.app.frame.height && zoom.exists &&
            zoom.frame.midY < self.app.frame.height - 55 && zoom.frame.midX < self.app.frame.width * 0.65
        },object:app)
        XCTAssertEqual(XCTWaiter.wait(for:[wide],timeout:24),.completed)
        settleStudio24("wideClimate29")
        XCTAssertTrue(zoom.isHittable && defrost.isHittable)
        zoom.tap()
        settleStudio24("wideZoom29")
        XCTAssertTrue(left.isHittable && right.isHittable)
        XCUIDevice.shared.orientation = .portrait
        let upright = XCTNSPredicateExpectation(predicate:NSPredicate { _,_ in
            self.app.frame.width < self.app.frame.height && zoom.exists &&
            zoom.frame.midX > self.app.frame.width * 0.70
        },object:app)
        XCTAssertEqual(XCTWaiter.wait(for:[upright],timeout:24),.completed)
        app.buttons["tab.overview"].firstMatch.tap()
        XCTAssertTrue(zoom.waitForNonExistence(timeout:8))
        settleStudio24("home29")
        climate.tap()
        XCTAssertTrue(zoom.waitForExistence(timeout:8))
        settleStudio24("revisit29")
        XCTAssertEqual(left.frame.midX,start,accuracy:2)
    }

    func testCabin24() {
        launch()
        press("Demo starten", match: "CONTAINS")
        press("Klima")
        let front = app.buttons["cabin.heat.leftSeat"].firstMatch
        XCTAssertTrue(front.waitForExistence(timeout: 60))
        XCTAssertTrue(front.isHittable)
        let before = front.value as? String
        front.tap()
        let changed = NSPredicate(format:"value != %@", before ?? "")
        let until = XCTNSPredicateExpectation(predicate: changed, object: front)
        XCTAssertEqual(XCTWaiter.wait(for:[until],timeout:6), .completed)
        XCTAssertTrue(app.buttons["cabin.defrost"].firstMatch.isHittable)
        RunLoop.current.run(until: Date().addingTimeInterval(2.4))
        snap14("cabin24")
        press("Auto")
        XCTAssertFalse(app.buttons["cabin.heat.leftSeat"].firstMatch.exists)
    }
}
extension VoltLaneTaps {
    // Override the demo's saved look for these independent previews.
    // The test bundle keeps its own persistent profiles for migration tests.
    func showroomLaunch24() {
        continueAfterFailure = false
        app.launchEnvironment.removeValue(forKey:"VOLTLANE_SIMULATED_CAR")
        app.launchArguments=[
            "-AppleLanguages","(de)","-AppleLocale","de_DE","-sf.didStart.v1","NO",
            "-sf.language.v1","de","-snowflake.personal.v1","studio-defaults"
        ]
        app.launch()
    }
    func settleStudio24(_ caption:String) {
        RunLoop.current.run(until: Date().addingTimeInterval(0.76))
        let load = app.descendants(matching:.any).matching(NSPredicate(format:"label == '3D-Modell wird geladen' OR label == 'Loading 3D model'")).firstMatch
        if load.exists { XCTAssertTrue(load.waitForNonExistence(timeout:64)) }
        RunLoop.current.run(until: Date().addingTimeInterval(2.65))
        snap14(caption)
        // The spinner also disappears on failure. Never accept a retry
        // poster in place of a rendered car.
        let failed = app.descendants(matching: .any).matching(NSPredicate(
            format: "label IN %@", ["Ersatzansicht", "Fallback view", "3D erneut laden", "Reload 3D"]
        )).firstMatch
        XCTAssertFalse(failed.exists, "Missing 3D vehicle at " + caption)
        XCTAssertFalse(load.exists, "Still loading at " + caption)
    }

    func testOriginalConsoleInClimate() {
        showroomLaunch24()
        press("Demo starten", match: "CONTAINS")
        press("Studio anpassen", match: "CONTAINS")
        let disclosure = app.buttons["body.open"].firstMatch
        XCTAssertTrue(disclosure.waitForExistence(timeout: 12))
        disclosure.tap()
        let family = app.buttons["body.family.3"].firstMatch
        XCTAssertTrue(family.waitForExistence(timeout: 8))
        family.tap()
        let series = app.buttons["body.series.classic3"].firstMatch
        XCTAssertTrue(series.waitForExistence(timeout: 8))
        series.tap()
        for key in ["early", "auto", "late", "early"] {
            let item = app.buttons["body.console." + key].firstMatch
            XCTAssertTrue(item.waitForExistence(timeout: 6))
            if !item.isHittable { bringToMiddle(item) }
            item.tap()
            XCTAssertTrue(item.isSelected)
        }
        settleStudio24("consoleEarly")
        app.buttons["tab.climate"].firstMatch.tap()
        let zoom = app.buttons["cabin.zoom"].firstMatch
        XCTAssertTrue(zoom.waitForExistence(timeout: 18))
        zoom.tap()
        settleStudio24("consoleOverhead")
        XCTAssertTrue(app.buttons["cabin.heat.leftSeat"].firstMatch.isHittable)
        XCTAssertTrue(app.buttons["cabin.heat.rightSeat"].firstMatch.isHittable)
    }

    func testPull24() {
        launchFixture("driver")
        let camera=button("Perspektive wählen",match:"CONTAINS")
        XCTAssertTrue(camera.waitForExistence(timeout:12))
        settleStudio24("home24")
        let y=camera.frame.midY
        let scroll=app.scrollViews["cockpit.scroll"].firstMatch
        let a=scroll.coordinate(withNormalizedOffset:CGVector(dx:0.21,dy:0.604))
        let b=scroll.coordinate(withNormalizedOffset:CGVector(dx:0.21,dy:0.948))
        for _ in 0..<3 { a.press(forDuration:0.1,thenDragTo:b,withVelocity:.fast,thenHoldForDuration:0.13) }
        XCTAssertEqual(camera.frame.midY,y,accuracy:2)
        XCTAssertTrue(app.buttons["tab.control"].firstMatch.isHittable)
        snap14("afterPull24")
        app.buttons["tab.climate"].firstMatch.tap()
        XCTAssertTrue(app.descendants(matching:.any)["cabin.map"].firstMatch.waitForExistence(timeout:8))
        app.buttons["tab.overview"].firstMatch.tap()
        XCTAssertTrue(camera.waitForExistence(timeout:8))
        XCTAssertEqual(camera.frame.midY,y,accuracy:2)
    }

    func testBodyStudio24() {
        showroomLaunch24()
        press("Demo starten",match:"CONTAINS")
        press("Studio anpassen",match:"CONTAINS")
        let open=app.buttons["body.open"].firstMatch
        XCTAssertTrue(open.waitForExistence(timeout:9))
        open.tap()
        snap14("models24")
        for (code,family) in [("Y","juniper"),("S","classicS"),("X","classicX"),("3","highland")] {
            let item=app.buttons["body.family."+code].firstMatch
            XCTAssertTrue(item.waitForExistence(timeout:5))
            if !item.isHittable { bringToMiddle(item) }
            item.tap()
            let trim=app.buttons["body.series."+family].firstMatch
            XCTAssertTrue(trim.waitForExistence(timeout:8))
            if !trim.isHittable { bringToMiddle(trim) }
            trim.tap()
            XCTAssertTrue(trim.isSelected)
            settleStudio24("body"+code)
        }
        let perf=app.buttons["body.edition.performance"].firstMatch
        XCTAssertTrue(perf.waitForExistence(timeout:8))
        if !perf.isHittable { bringToMiddle(perf) }
        perf.tap()
        settleStudio24("performance24")
        app.buttons["tab.overview"].firstMatch.tap()
        settleStudio24("appearance24")
    }

    func testPlateArt24() {
        showroomLaunch24()
        press("Demo starten",match:"CONTAINS")
        press("Studio anpassen",match:"CONTAINS")
        let select=app.buttons["plate.style"].firstMatch
        XCTAssertTrue(select.waitForExistence(timeout:9))
        if !select.isHittable || select.frame.maxY > app.frame.height - 132 { slide14(true) }
        bringToMiddle(select)
        select.tap()
        snap14("options24")
        let design=app.buttons["plate.aurora"].firstMatch
        if !design.waitForExistence(timeout:1) { slide14(true) }
        XCTAssertTrue(design.waitForExistence(timeout:7))
        if !design.isHittable || design.frame.maxY > app.frame.height - 132 { slide14(true) }
        bringToMiddle(design)
        design.tap()
        settleStudio24("plateArt24")
        XCTAssertTrue(app.buttons["tab.overview"].firstMatch.isHittable)
    }

    func testSanta24() {
        showroomLaunch24()
        press("Demo starten",match:"CONTAINS")
        press("Studio anpassen",match:"CONTAINS")
        let preview=app.segmentedControls["winter.mode"].buttons["Vorschau"].firstMatch
        XCTAssertTrue(preview.waitForExistence(timeout:8))
        if !preview.isHittable { bringToMiddle(preview) }
        preview.tap()
        XCTAssertTrue(preview.isSelected)
        app.buttons["tab.overview"].firstMatch.tap()
        settleStudio24("snow24")
        app.buttons["tab.control"].firstMatch.tap()
        XCTAssertTrue(app.buttons["access.doorFL"].firstMatch.waitForExistence(timeout:8))
        settleStudio24("doorsAfterSnow24")
    }
}
extension VoltLaneTaps {
    func testSlideBar24() {
        showroomLaunch24()
        press("Demo starten",match:"CONTAINS")
        let home=app.buttons["tab.overview"].firstMatch
        let climate=app.buttons["tab.climate"].firstMatch
        let charge=app.buttons["tab.energy"].firstMatch
        XCTAssertTrue(home.waitForExistence(timeout:10))
        XCTAssertTrue(home.isSelected)
        let middle=CGVector(dx:0.5,dy:0.5)
        home.coordinate(withNormalizedOffset:middle).press(forDuration:0.1,thenDragTo:climate.coordinate(withNormalizedOffset:middle),withVelocity:.slow,thenHoldForDuration:0.1)
        XCTAssertTrue(app.buttons["cabin.defrost"].firstMatch.waitForExistence(timeout:6))
        XCTAssertTrue(climate.isSelected)
        let cancel=charge.coordinate(withNormalizedOffset:middle).withOffset(CGVector(dx:40,dy:-74))
        climate.coordinate(withNormalizedOffset:middle).press(forDuration:0.1,thenDragTo:cancel,withVelocity:.slow,thenHoldForDuration:0.1)
        XCTAssertTrue(climate.isSelected)
        charge.tap()
        XCTAssertTrue(charge.isSelected)
        home.tap()
        XCTAssertTrue(home.isSelected)
    }

    func testShowroom24() {
        showroomLaunch24()
        press("Demo starten",match:"CONTAINS")
        settleStudio24("charging24")
        app.buttons["tab.control"].firstMatch.tap()
        let front=app.buttons["access.doorFL"].firstMatch
        XCTAssertTrue(front.waitForExistence(timeout:8))
        front.tap()
        settleStudio24("access24")
        front.tap()
        app.buttons["tab.energy"].firstMatch.tap()
        settleStudio24("energy24")
        app.buttons["tab.planner"].firstMatch.tap()
        settleStudio24("plans24")
        app.buttons["tab.climate"].firstMatch.tap()
        let heat=app.buttons["cabin.heat.leftSeat"].firstMatch
        XCTAssertTrue(heat.waitForExistence(timeout:6))
        heat.tap()
        RunLoop.current.run(until: Date().addingTimeInterval(4.0))
        settleStudio24("heat24")
        app.buttons["tab.overview"].firstMatch.tap()
        press("Studio anpassen",match:"CONTAINS")
        app.buttons["body.open"].firstMatch.tap()
        app.buttons["body.family.CT"].firstMatch.tap()
        settleStudio24("truck24")
    }
}

# VoltLane auf Android testen

**2.0.4 Alpha 33** · [APK herunterladen](https://github.com/OopsItsLucy/VoltLane/releases/download/v2.0.4-alpha.33/VoltLane-2.0.4-Android-Alpha-33.apk) · [Prüfsumme](https://github.com/OopsItsLucy/VoltLane/releases/download/v2.0.4-alpha.33/VoltLane-2.0.4-Android-Alpha-33.apk.sha256)

**In 2.0.4** zeigt die Klimaansicht die Sitzflächen aus dem gewählten Fahrzeugmodell und die gewählte Innenfarbe. Die Rückbank ist durchgehend. Beim ursprünglichen Model 3 und Model Y kannst du in „Mein Studio“ die Mittelkonsole bei Bedarf selbst wählen. Die geschlossene Ladeklappe dunkelt den linken Reflektor nicht mehr ab.

**Seit 2.0.3** bleiben die Namen der Schnellzugriffe gleich. Die zweite Zeile zeigt den aktuellen Zustand. Eine kleine Uhr markiert den letzten bekannten Stand von Tesla. „Unbekannt“ erscheint nur, wenn für diese Taste kein verlässlicher Wert vorliegt. Ein gespeicherter Wert allein gibt keinen Befehl frei.

Temperatur und Sitzheizung reagieren sofort auf deine Eingabe. Nach einer kurzen Pause sendet VoltLane je Regler den zuletzt gewählten Wert. „Ausstehend“ zeigt, dass dieser Wunsch noch nicht bestätigt ist. Die Ladeanimation kannst du nur in der Demo wiederholen. Die Kamera am Ladeanschluss bleibt auch mit deinem Fahrzeug verfügbar.

## Die erste Runde ohne Auto

1. Lade die Datei **VoltLane-2.0.4-Android-Alpha-33.apk** aus dem [Android-Testrelease](https://github.com/OopsItsLucy/VoltLane/releases/tag/v2.0.4-alpha.33) auf dein Smartphone. Du brauchst Android 8 oder neuer auf einem 64-Bit-Gerät mit ARM- oder x86-Prozessor und eine aktuelle Android System WebView.
2. Öffne die APK in den Downloads. Prüfe, dass Android „VoltLane“ anzeigt. Falls das Gerät nach einer Installationsfreigabe fragt, erteile sie nur der verwendeten Quelle und widerrufe sie danach wieder. Lass bestehende Geräteschutz- oder Firmenrichtlinien aktiv. Wenn eine Sperre erscheint, reicht uns zunächst der Wortlaut.
3. Wähle **Demo starten**. Dafür brauchst du weder Tesla-Konto noch Bluetooth oder Internet. Die Aktionen in der Demo wirken nur auf das Modell.
4. Drehe das Auto, tippe unter **Türen** eine Tür an und wechsle zu **Klima**. Schalte die Sitzheizung ein. Probiere unter **Laden** die Animation und unter **Planen** eine Abfahrt aus.
5. Ändere unter **Mehr → Studio** Lack und Felgen. Wische unter **Mehr → Fahrten** durch die Wochen und die Zeiträume 7, 14 und 30 Tage. Prüfe Hochformat, Querformat und die Android-Zurück-Geste.
6. Schließe die App, öffne sie wieder und prüfe deine Gestaltung. Probiere das VoltLane-Widget auf dem Startbildschirm aus. Die eigene Darstellung wird beim Besuch der Garage vorbereitet.
7. Halte das App-Symbol gedrückt. Unterstützte Startbildschirme bieten **Klima**, **Abfahrt**, **Ladezeit** und **Fahrten** an. Die Planungsaktionen öffnen nur einen Entwurf.

## Ladeplan und Fahrzeugdarstellung prüfen

1. Starte die Demo. Unter **Laden** muss das Kabel verbunden sein. Wähle ein Ladelimit über dem aktuellen Akkustand.
2. Tippe auf **Planen → + Ladezeit**. Lege den Start zwei Minuten in die Zukunft und wähle den passenden Wochentag. Tippe auf **In Demo übernehmen**. Eine Vorlage allein startet keine Ladung.
3. Auf der Startseite siehst du die Startzeit und dann den Ladestrom. Wechselst du kurz in eine andere App, holt die Demo die verstrichene Zeit nach. Beim kompletten Neustart der App beginnen die Beispieldaten von vorn.
4. Vergleiche im Studio Model 3 Highland und Performance. Prüfe Lufteinlässe, Spoiler, Felgen und Bremssättel. Der Rundpfeil bei den Bremssätteln stellt die Serienfarbe wieder her.
5. Drehe das Modell zur Heckansicht und verriegle oder entriegle das Demoauto. Prüfe die Spiegel und beide Blinker. Beim Highland und beim Juniper blinken mit geöffneter Heckklappe die unteren Leuchten. Beim Cybertruck bleiben beide Blinker am Fahrzeug.

Spiegel und Blinker sind Animationen der Vorschau. Die Spiegel folgen im Stand dem angezeigten Schlosszustand. Die App sendet dafür keinen Spiegelbefehl.

## So bekommst du ein hilfreiches Fehlerprotokoll

1. Wiederhole den Fehler im Stand oder in der Demo. Öffne **Mehr → Diagnose**. Auf dem Startbildschirm gibt es auch einen direkten Zugang.
2. Du kannst **Gerätemodell angeben** ausschalten. Wähle **Protokoll ansehen** und prüfe die Vorschau.
3. **Speichern** legt eine Textdatei am gewählten Ort ab. **Teilen** öffnet die Android-Auswahl. Erst du entscheidest, an wen die Datei geht.
4. Schreib kurz dazu, welche Schritte du gemacht hast und was du erwartet hast. Nenne außerdem Android- und One-UI-Version sowie Demo oder Fahrzeugbetrieb. Bei einem Fehler in der 3D-Ansicht hilft ein Screenshot aus der Demo.

Die App hält höchstens 160 Ereignisse der vergangenen 48 Stunden vor. Der Export enthält Zeitabstände, feste Ereigniscodes, App- und Systemversion, WebView, Bildschirmgröße, Schriftgröße, Sprache und auf Wunsch das Handymodell. Er enthält keine Fahrgestellnummer, genaue Position, Kennzeichen, Fotos, Fahrzeugmesswerte, Passwörter, Konten, privaten Schlüssel oder Bluetooth-Rohdaten. Es gibt keinen automatischen Upload.

Mit **Protokoll löschen** entfernst du den Verlauf in der App. Du kannst die Aufzeichnung auch abschalten. Bereits gespeicherte oder geteilte Dateien bleiben separate Kopien. [GitHub Issues](https://github.com/OopsItsLucy/VoltLane/issues/new) sind öffentlich. Prüfe auch Screenshots auf private Angaben.

## Wenn du dein eigenes Auto verbinden möchtest

Die Alpha wurde auf einem virtuellen Android-17-Gerät geprüft. Ein echter Test am Galaxy S26 Ultra mit One UI, die Kopplung mit dem Auto, Tesla-Anmeldung, Fahrzeugbefehle und die Zuverlässigkeit von Hintergrundmeldungen stehen noch aus. Bitte teste nur am sicher geparkten Fahrzeug und halte eine funktionierende Schlüsselkarte bereit. Verlass dich bei wichtigen Funktionen auf die Fahrzeuganzeige oder die offizielle App.

**Bluetooth** findest du unter **Mehr → Verbindungen → Bluetooth**. Für erste Messwerte genügt der Leseschlüssel. Ein Fahrerschlüssel hat umfangreiche Rechte. Bestätige eine Koppelanfrage nur, wenn du sie gerade selbst gestartet hast. Die bestehende Freisprecheinrichtung oder der normale Tesla-Handyschlüssel reichen für die Kopplung von VoltLane allein nicht aus.

**Fernzugriff** braucht eine eigene Tesla-Fleet-App. Trage die zusätzliche Rücksprungadresse `io.github.oopsitslucy.voltlane://tesla/voltlane` bei Tesla ein und folge den Schritten in VoltLane. Bestehende Rücksprungadressen und Schlüssel anderer Apps sollten erhalten bleiben. Tesla kann Gebühren berechnen. Für signierte Befehle brauchst du eine eigene passende HTTPS-Domain. Nur die ausdrücklich als öffentlich gekennzeichnete PEM-Datei gehört dorthin. Halte private Schlüssel, Client-Secret, Anmeldecodes und Kopplungsdateien geheim.

**Updates** aus diesem Testkanal sollten dieselbe Signatur verwenden. Die App-ID lautet `io.github.oopsitslucy.voltlane`. Lösche eine Installation mit gekoppelten Schlüsseln nicht vorschnell, da das die lokalen Schlüssel entfernt.

**SHA-256 des Signaturzertifikats**
`F2:39:09:10:6B:D4:4C:38:69:5C:B3:B6:56:57:78:18:13:5C:9B:5D:29:80:83:A1:19:4F:5D:10:10:2F:90:8B`

Die separate Datei mit der Endung `.apk.sha256` prüft den Inhalt der APK. Der obige Fingerabdruck gehört zum Signaturzertifikat und bleibt für künftige Updates mit demselben Schlüssel gleich.

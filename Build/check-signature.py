#!/usr/bin/env python3
"""Check both development profiles and data boundaries. Never log device identifiers."""
from datetime import datetime, timezone
from pathlib import Path
import plistlib
import subprocess
import sys


def expect(ok, reason):
    if not ok:
        raise SystemExit(reason)


def read(*cmd):
    result = subprocess.run(cmd, capture_output=True)
    expect(result.returncode == 0, "Signatur oder Profil ist nicht lesbar.")
    return plistlib.loads(result.stdout)


def verify(path, phone, bid, expected_team=None):
    info = plistlib.loads((path / "Info.plist").read_bytes())
    expect(info.get("CFBundleIdentifier") == bid, "Kennung stimmt nicht.")
    profile = read("security", "cms", "-D", "-i", str(path / "embedded.mobileprovision"))
    rights = read("codesign", "-d", "--entitlements", "-", "--xml", str(path))
    prefix = profile["ApplicationIdentifierPrefix"][0] + "."
    team = profile["TeamIdentifier"][0]
    if expected_team is not None:
        expect(team == expected_team, "Widget und App haben unterschiedliche Teams.")
    expect(rights.get("application-identifier") == prefix + bid, "Unpassende Apple-Signatur.")
    expect(phone in profile.get("ProvisionedDevices", []), "Das Profil passt nicht zum gekoppelten iPhone.")
    until = profile["ExpirationDate"].replace(tzinfo=timezone.utc).astimezone()
    expect(until > datetime.now(timezone.utc), "Das Apple-Profil ist abgelaufen. Bitte erneut signieren.")
    return info, team, until, prefix, rights.get("keychain-access-groups", [prefix + bid])


def check(app, phone):
    bid = "org.example.voltlane"
    ext = app / "PlugIns/VoltLaneWidgets.appex"
    expect((ext / "Info.plist").is_file(), "Das Widget fehlt in VoltLane.")
    main, team, end, prefix, groups = verify(app, phone, bid)
    widget, _, widget_end, widget_prefix, widget_groups = verify(ext, phone, bid + ".status", team)
    expect(all(main[k] == widget[k] for k in ("CFBundleVersion", "CFBundleShortVersionString")),
           "App und Widget haben unterschiedliche Versionen.")
    private = prefix + bid
    status = private + ".status"
    expect(prefix == widget_prefix and groups == [private, status] and widget_groups == [status],
           "Die Schlüsselbundgruppen von App und Widget stimmen nicht.")
    expect(main["VLStatusGroup"] == widget["VLStatusGroup"] == status,
           "Kein gemeinsamer Speicher für die Statusanzeige.")
    expect(main.get("NSSupportsLiveActivities") is True
           and main.get("BGTaskSchedulerPermittedIdentifiers") == [bid + ".status-refresh"]
           and "fetch" in main.get("UIBackgroundModes", []), "Konfiguration der Live-Aktivitäten fehlt.")
    expect(widget["NSExtension"]["NSExtensionPointIdentifier"] == "com.apple.widgetkit-extension",
           "Unerwartete Erweiterung.")
    print("App und Widget sind für dieses iPhone signiert.")
    print("Nächster Profilablauf am " + min(end, widget_end).strftime("%d.%m.%Y um %H:%M Uhr."))
    return min(end, widget_end)


if __name__ == "__main__":
    try:
        check(Path(sys.argv[1]), sys.argv[2])
    except (OSError, KeyError, ValueError, IndexError, plistlib.InvalidFileException):
        raise SystemExit("Die App oder das Widget konnte nicht geprüft werden. Prüfe beide Ziele in Xcode.")

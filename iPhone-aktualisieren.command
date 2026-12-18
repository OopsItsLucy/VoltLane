#!/bin/bash
# Persönliche Xcode-Signatur für VoltLane neu bauen und auf dem eigenen iPhone installieren.
set -euo pipefail
umask 077
cd "$(dirname "$0")"
project="$PWD/VoltLane.xcodeproj"
bundle="org.example.voltlane"
if [ -d /Applications/Xcode.app/Contents/Developer ]; then
    export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
fi
stop() { printf '\n%s\n' "$*" >&2; exit 1; }
[ -f "$project/project.pbxproj" ] || stop "Das Projekt VoltLane.xcodeproj muss neben dieser Datei liegen."
xcrun --find devicectl >/dev/null 2>&1 || stop "Öffne zuerst Xcode und installiere die iOS-Plattform."
grep -Eq 'DEVELOPMENT_TEAM = "?[A-Z0-9]{10}"?;' "$project/project.pbxproj" ||
    stop "Wähle zuerst in Xcode unter VoltLane → Signing & Capabilities dein eigenes Team aus."
temp=$(mktemp -d -t VoltLaneLocal)
trap 'rm -rf -- "$temp"' EXIT
printf 'VoltLane · iPhone aktualisieren\n\nSuche genau ein gekoppeltes iPhone …\n'
xcrun xcdevice list --timeout 7 >"$temp/phones.json" 2>"$temp/find.log" ||
    stop "Xcode kann die Geräteliste gerade nicht lesen. Bitte öffne Device Hub."
phone=$(python3 - "$temp/phones.json" <<'PY'
import json,re,sys
data=json.load(open(sys.argv[1]))
choices=[d for d in data if d.get("available") is True and d.get("simulator") is False
         and d.get("platform","").endswith("iphoneos") and d.get("modelCode","").startswith("iPhone")]
if len(choices)!=1 or not re.fullmatch(r"[a-fA-F0-9-]{15,48}",choices[0].get("identifier","")):
    sys.exit(1)
print(choices[0]["identifier"])
PY
) || stop "Öffne Device Hub. Genau ein echtes iPhone muss gekoppelt, entsperrt und verfügbar sein. Prüfe den Entwicklermodus."
printf 'Ein iPhone ist verfügbar. Team im Projekt gefunden.\n'
if [ "$#" -gt 0 ]; then
    [ "$1" = "--check" ] && exit 0
    stop "Die einzige Option ist --check für die Prüfung ohne Installation."
fi
printf 'Die App wird für dieses iPhone gebaut und mit deinem in Xcode gewählten Team signiert.\n'
printf 'Es wird keine vorhandene App gelöscht. Schließe VoltLane auf dem iPhone vor der Aktualisierung.\n'
printf 'Abbrechen mit Ctrl+C. Zum Installieren die Eingabetaste drücken. '
read -r answer
[ -z "$answer" ] || stop "Abgebrochen."
printf '\nBaue VoltLane. Apple kann nach deinem Schlüsselbund fragen …\n'
if ! xcodebuild -project "$project" -scheme VoltLane -configuration Release \
        -destination "platform=iOS,id=$phone" -derivedDataPath "$temp/BuildData" \
        -allowProvisioningUpdates -allowProvisioningDeviceRegistration DEBUG_INFORMATION_FORMAT=dwarf \
        -quiet build >"$temp/build.log" 2>&1; then
    if grep -Eqi 'agreement|license' "$temp/build.log"; then
        stop "Öffne Xcode und prüfe Apples Hinweis zu den Bedingungen."
    fi
    if grep -Eqi 'locked|passcode|developer mode|disconnected' "$temp/build.log"; then
        stop "Entsperre dein iPhone und prüfe den Entwicklermodus in Device Hub."
    fi
    if grep -Eqi 'signing|provision|certificate|account|codesign|SecInternal' "$temp/build.log"; then
        stop "Apple konnte nicht signieren. Prüfe Xcode → Settings → Apple Accounts und das Team unter Signing & Capabilities."
    fi
    stop "Der Build konnte nicht abgeschlossen werden. Öffne das Projekt in Xcode, wähle dein iPhone aus und drücke ⌘R für die genaue Meldung."
fi
app="$temp/BuildData/Build/Products/Release-iphoneos/VoltLane.app"
[ "$(plutil -extract CFBundleIdentifier raw "$app/Info.plist")" = "$bundle" ] ||
    stop "Es wurde keine passende VoltLane-App gebaut."
codesign --verify --deep --strict "$app" || stop "Die Apple-Signatur ist ungültig."
security cms -D -i "$app/embedded.mobileprovision" >"$temp/profile.plist" 2>/dev/null ||
    stop "Apple hat kein lesbares Profil ausgestellt."
python3 - "$temp/profile.plist" "$phone" "$bundle" <<'PY'
import datetime,plistlib,sys
with open(sys.argv[1],"rb") as f: profile=plistlib.load(f)
until=profile["ExpirationDate"].replace(tzinfo=datetime.timezone.utc).astimezone()
valid=(sys.argv[2] in profile.get("ProvisionedDevices",[]) and until>datetime.datetime.now().astimezone()
       and profile["Entitlements"]["application-identifier"].endswith("."+sys.argv[3]))
if not valid: sys.exit("Das Profil passt nicht zum Gerät oder ist bereits abgelaufen. Bitte in Xcode neu signieren.")
print("Dieses Apple-Profil ist gültig bis "+until.strftime("%d.%m.%Y um %H:%M Uhr."))
PY
printf 'Installiere VoltLane …\n'
xcrun devicectl device install app --device "$phone" "$app" -t 120 >"$temp/setup.log" 2>&1 ||
    stop "Installation fehlgeschlagen. Prüfe die Verbindung und den freien Speicher auf dem entsperrten iPhone."
xcrun devicectl device info apps --device "$phone" --bundle-id "$bundle" -t 30 -j "$temp/receipt.json" >"$temp/receipt.log" 2>&1 ||
    stop "Die Installation ist gemeldet. Bitte prüfe VoltLane direkt auf dem iPhone."
python3 - "$temp/receipt.json" "$bundle" "$app/Info.plist" <<'PY'
import json,sys,plistlib
with open(sys.argv[3],"rb") as f: version=plistlib.load(f)
installed=next((x for x in json.load(open(sys.argv[1]))["result"]["apps"] if x.get("bundleIdentifier")==sys.argv[2]),None)
if installed is None or str(installed.get("bundleVersion"))!=str(version["CFBundleVersion"]):
    sys.exit("Die Version wurde noch nicht bestätigt. Bitte schau auf dem iPhone nach.")
print("\nVoltLane "+str(installed["version"])+" ist installiert. Öffne die App auf dem iPhone.")
PY

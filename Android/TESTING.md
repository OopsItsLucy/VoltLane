# Android alpha test checklist

## Local release checks

The Android 2.0.2 alpha 29 verification used synthetic fixtures and disposable Android 17 (API 37) ARM64 virtual devices. No account login, external message, physical key enrolment, vehicle command, firmware installation or charge session was needed.

| Check | Result |
| --- | --- |
| Kotlin JVM tests | 39 passed. Cases cover climate control positions in both zoom levels, simulated charge windows, manual overrides, overnight charging, trim defaults, stale and mixed-source telemetry, Bluetooth framing, vehicle selection, schedule edits, software confirmation, time ranges, design interchange and encrypted preference sessions. |
| Instrumented debug tests | 13 passed on Android 17. Includes all 12 climate profiles with custom paint, upholstery and right-hand drive, a real-time demo charge crossing a minute boundary, launcher shortcuts, a Keystore round trip, OAuth callback validation, native bridge construction without transport, private diagnostic export, local TLS, demo navigation, languages, body variants, widget portraits, paint changes and clearing portraits on a profile switch. |
| Shared vehicle bridge | 12 Go tests passed with Android key metadata and the simulated vehicle. |
| Shared renderer and report | Scene, charging, motion, gesture, framing, startup, plate and wheel tests passed. Checked both mirror mounts across 21 positions on each of the 12 vehicle profiles. Verified front and rear indicators on both sides, the fallback lamps on Highland and Juniper and the two fixed Cybertruck corners. In 160 pairs of off/on renders across 22 configurations, the lit areas appeared on both sides in front, rear and open-trunk views. Report parser and weekly history fixtures passed. |
| Release checks | Release lint had no errors. Both ABI variants were checked for 16 KiB ELF segment alignment and the APK passed zip alignment. The signature verified under APK schemes v2 and v3. |
| Signed APK | In-place upgrades from build 28 on Android 17 with 4 KiB and 16 KiB memory pages. In the demo, the 4 KiB test tapped the left seat, zoomed and rotated the screen. The 16 KiB test used the right seat. Both highlighted only the selected seat. |

The virtual display was tested at 1440 × 3120 and 1080 × 2340. The two virtual devices reported 4,096 and 16,384 bytes respectively for `getconf PAGE_SIZE`. These visual checks used host graphics acceleration. With software graphics the 4 KiB emulator showed a system UI timeout and the model did not finish loading. These devices do not emulate Samsung firmware. The first is AOSP and the second uses the Google APIs 16 KB image.

## Reproduce the tests

From the repository root, prepare the shared resources and run the local checks. See [the build prerequisites](README.md#build-from-a-clean-checkout).

~~~sh
cd Android
bash prepare.sh
./gradlew :app:testDebugUnitTest :app:lintRelease :app:assembleRelease
./gradlew :app:assembleDebug :app:assembleDebugAndroidTest
~~~

Use a **fresh, disposable emulator with no personal account or car**. The instrumented tests change demo data and settings. Select its exact serial from `adb devices`. Do not select a phone that contains an existing installation or personal car keys.

~~~sh
export VOLTLANE_AVD=emulator-5554
test "$(adb -s "$VOLTLANE_AVD" shell getprop ro.kernel.qemu | tr -d '\r')" = 1 || exit 1
adb -s "$VOLTLANE_AVD" install -r -t app/build/outputs/apk/debug/app-debug.apk
adb -s "$VOLTLANE_AVD" install -r -t app/build/outputs/apk/androidTest/debug/app-debug-androidTest.apk
adb -s "$VOLTLANE_AVD" shell am instrument -w io.github.oopsitslucy.voltlane.test/androidx.test.runner.AndroidJUnitRunner
~~~

For the downloaded signed release, use Android Build Tools from your SDK.

~~~sh
apksigner verify --verbose --print-certs VoltLane-2.0.2-Android-Alpha-29.apk
zipalign -c -P 16 4 VoltLane-2.0.2-Android-Alpha-29.apk
shasum -a 256 -c VoltLane-2.0.2-Android-Alpha-29.apk.sha256
~~~

Compare the signing certificate with the [published fingerprint](README.md). The file hash and signing certificate are distinct.

## Field checks still needed

- **Galaxy S26 Ultra with Android 17 and One UI 9 or 9.5.** Check edge-to-edge insets, font scaling, back gestures, high refresh, screen rotation, resizing a widget and reopening after the screen has been locked.
- **Airplane mode and poor coverage.** Check the offline demo, stale-data labels and reconnect behaviour. Never send a second command until the state of an uncertain first command is known.
- **With the owner present and the car safely parked.** Check a read-only key first. Confirm vehicle and data source, freshness, lock state, climate readings and charging display. Avoid tests that could move the car, expose an opening or start a software update.
- **Account integrations.** Test opt-in Fleet browser return, token renewal, report import and consent boundaries using only the tester’s own accounts. Keep credentials, raw callbacks and pairing files out of feedback.
- **Background behaviour.** Check notifications, expiry of stale values, Android battery restrictions and nearby reconnect. Check paired Android devices separately. The local TLS tests use loopback peers.

## Issue template

- Device, Android and One UI version, app build, language
- Demo, local Bluetooth, Fleet or report view
- Steps and last working action
- Expected and observed result, reproducibility
- Optional reviewed diagnostics text or demo screenshot

Open **More → Diagnostics → Preview log**. Disable **Include phone model** if desired. Check any attachment before choosing a recipient.

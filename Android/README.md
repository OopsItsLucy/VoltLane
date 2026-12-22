# VoltLane for Android

**2.0.4 alpha 33** · [Download the signed APK](https://github.com/OopsItsLucy/VoltLane/releases/download/v2.0.4-alpha.33/VoltLane-2.0.4-Android-Alpha-33.apk) · [SHA-256](https://github.com/OopsItsLucy/VoltLane/releases/download/v2.0.4-alpha.33/VoltLane-2.0.4-Android-Alpha-33.apk.sha256) · [Anleitung auf Deutsch](Testen.md)

**In 2.0.4**, Climate uses seats from the selected car, follows the cabin finish and shows a continuous rear bench. For an original Model 3 or Model Y, adjust **Center console** in Studio if the model year does not match your interior. The closed charge door now leaves the red side reflector visible in the same light as the opposite side.

**Since 2.0.3**, shortcuts show their name and the current state on separate lines. A small clock marks the last known state from Tesla. **Unknown** appears only if there is no reliable reading for that control. A saved state never authorizes a command.

**Adjust the cabin in one go.** The target temperature and seat heat levels change on screen as you tap. After a short pause, VoltLane sends the last setting for each control. **Pending** clears when the result arrives or the request fails. The charge port camera stays available for your car. Manual playback is a demo feature.

<p align="center">
  <img src="../Docs/Android/Home.jpg" width="23%" alt="Model 3 charging in the Android demo">
  <img src="../Docs/Android/Access.jpg" width="23%" alt="Driver's door open in the 3D view">
  <img src="../Docs/Android/Climate.jpg" width="23%" alt="Linked temperature settings and heated driver seat">
  <img src="../Docs/Android/Plan.jpg" width="23%" alt="Simulated departure at 07:30">
</p>

## Try it in two minutes

1. Download **VoltLane-2.0.4-Android-Alpha-33.apk** from the [Android prerelease](https://github.com/OopsItsLucy/VoltLane/releases/tag/v2.0.4-alpha.33). The minimum is Android 8 (API 26) on a 64-bit ARM or x86 device. Use a current Android System WebView for the 3D scene.
2. Open the APK from Downloads and check that Android shows **VoltLane**. Follow your phone’s install prompts for this source only. If your device or administrator blocks sideloading, leave those protections in place.
3. Choose **Start demo**. Rotate the model, open a door in **Doors**, try a seat heater, replay the charging animation and create a departure. No account, car, Internet or Bluetooth permissions are needed for the demo.
4. In **More**, change the body, finish, wheels or plate in Studio. Pick a trip interval and swipe to compare periods. Try rotating the phone into landscape.
5. After the first launch, long-press the VoltLane icon on supported launchers. Try **Climate**, **Departure**, **Charge time** and **Trips**. Planning shortcuts open a draft for review. They do not send commands.

The package ID is `io.github.oopsitslucy.voltlane`. Future builds distributed here should use the same signing certificate. A debug build has a different signature. Keep the installation that holds your real car keys until you understand the consequences of deleting its data.

## Test the update

Set a charging start for two minutes from now with the demo car plugged in, the correct weekday selected and its charge limit above the current percentage. Apply the plan to the demo car. Check that the dashboard changes from the start time to charging power. A saved template does not run. The simulation also advances when you return to the app, until a fresh launch resets the demo.

View the Highland and Performance trims from the front and inspect the wheels. Try the caliper color picker and restore the factory color with the circular arrow. Lock the demo car in rear view to see both indicator strips. Check the bumper lamps with the rear lid open on Model 3 Highland and Model Y Juniper. On Cybertruck, check both fixed corner lights with the tailgate down. Mirrors fold in the scene based on the displayed lock state when parked. No separate mirror command is sent.

**Signing certificate SHA-256**
`F2:39:09:10:6B:D4:4C:38:69:5C:B3:B6:56:57:78:18:13:5C:9B:5D:29:80:83:A1:19:4F:5D:10:10:2F:90:8B`

## What to test

| Area | Android implementation |
| --- | --- |
| Garage | Kotlin and Jetpack Compose, with the same locally bundled Three.js scene as the Apple clients. Body profiles for Model 3, Y, S, X and Cybertruck, including refreshes. Some trims share geometry. |
| Cabin and charging | Seat controls, linked and separate temperatures, defrost, available climate modes, charge limit and current, plug animation and charging progress. Availability depends on hardware and fresh data. |
| Schedules | Demo schedules and local reminders stay local. A vehicle schedule must be sent to the car and read back. Changing the cabin setpoint also affects regular use of the car. |
| Studio | Vehicle and wheel presets, local photo-based wheel approximation, plate crop, visual settings, seasonal scene and portable design exchange. Selecting a body in Studio changes the rendering only. |
| Reports | Simulated daily totals, time ranges, forecasts and optional Not a Tesla App import. This unofficial integration may need updates when the site changes. |
| System | Resizable home-screen widget, Android status notifications, software update notices, device authentication and a connected-device service for optional nearby use. Android controls when background work can run. |
| Languages | English, German, French, Spanish, Italian, Dutch and Portuguese. |

<p align="center"><img src="../Docs/Android/Wide.jpg" width="90%" alt="Android landscape view with the car, climate controls and charging side by side"></p>

## Send feedback without sharing account data

<img src="../Docs/Android/Diag.jpg" align="right" width="165" alt="Android diagnostics options">

1. Reproduce the problem while parked or in the demo. Open **More → Diagnostics**. The welcome screen also has a Diagnostics shortcut.
2. Turn off **Include phone model** if desired. Choose **Preview log** and read the complete text.
3. **Save** writes a text file to a location you choose. **Share** opens your system chooser. Select a trusted recipient yourself. There is no automatic upload.
4. Include the steps, the expected result, what happened, whether it was a demo or a real vehicle and the One UI version if relevant. [GitHub issues](https://github.com/OopsItsLucy/VoltLane/issues/new) are public. Report security issues privately.

The local log keeps up to 160 allowlisted events from the past 48 hours. The export lists relative times, app build, Android API level, architecture, optional phone model, WebView version, display size, font scale and language. It excludes account data, keys, tokens, VINs, coordinates, license plates, raw telemetry, photos, exception messages and raw Bluetooth packets. Clear or disable logging from Diagnostics. Files already saved or sent are separate copies.

<br clear="all">

## Connecting a real vehicle is optional

Start with the demo. This is an independent test build. **Use your own vehicle and credentials only.** Keep an independent working key and use the official app or vehicle display to verify important actions. Do all setup and testing while safely parked. Never test opening a hatch without clearance. Never depend on this alpha for critical alerts or safety.

- **Bluetooth.** In **More → Connections → Bluetooth**, enter your own VIN or select a vehicle from Fleet. Choose the reader role first if you only need data. A driver key carries broad vehicle privileges. Confirm a key request yourself with your key card in the parked car. A phone audio connection alone does not authorise VoltLane. Nearby access and background operation are optional. A confirmed fresh local connection is used for supported actions when enabled. An uncertain command result is never automatically resent over another transport.
- **Fleet.** Internet-based remote access requires your own [Tesla Fleet application](https://developer.tesla.com/docs/fleet-api/getting-started/what-is-fleet-api). Add the Android return URI `io.github.oopsitslucy.voltlane://tesla/voltlane` to your application. Preserve any existing callback entries. Set the correct region (North America or Europe), client ID and secret on your own phone. Sign in through the Tesla browser flow. Tesla may charge for use. No common production credential is distributed with this alpha.
- **Signed commands.** Only if you need control, use a dedicated HTTPS domain, generate a Fleet key in the app and publish **only** the exported public file at `/.well-known/appspecific/com.tesla.3p.public-key.pem`. Do not overwrite another application's key. Follow the in-app registration and Tesla key approval prompts. Keep your secret, tokens and key material private.
- **Pairing.** Optional Android-to-Android preference sync uses a private pairing file and an encrypted connection on the local network. Transfer it securely to your own second device and remove the transfer copy. Never attach a pairing file to an issue. Public Apple builds support portable design files. Automatic sync with an Apple device requires compatible private provisioning.

**Test coverage and limits.** The signed build was installed on Android 17 ARM64 emulators with 4 KB and 16 KB memory pages. A physical Galaxy S26 Ultra, Samsung One UI, real vehicle Bluetooth, live sign-in, charging, vehicle updates and background delivery on a physical phone still require field tests. Android uses its own widget, notification and authentication APIs. Apple's Dynamic Island and WidgetKit are platform-specific. See [the test checklist](TESTING.md).

## Build from a clean checkout

Build from the **whole VoltLane repository**. The Android app shares `RenderSource`, `CommandSDK`, `Tests` and resources with the Apple clients. No Xcode installation or signing key is needed for an Android debug build.

- macOS or Linux, JDK 21, Python 3, Node.js with npm, Go 1.24 or newer
- Android SDK platform 36, Build Tools 36.0.0, NDK 29.0.14206865 and platform-tools
- Set `JAVA_HOME` and `ANDROID_HOME`. If needed, set `ANDROID_NDK_HOME` to the NDK directory. The wrapper downloads Gradle 8.13 and checks its SHA-256 digest.

~~~sh
cd Android
bash prepare.sh
./gradlew :app:assembleDebug :app:testDebugUnitTest :app:lintRelease
~~~

Find the debug APK in `app/build/outputs/apk/debug/app-debug.apk`. Use `./gradlew :app:assembleRelease` to create an unsigned release build for your own certificate. App signing keys, account access, personal settings and compiled native libraries stay out of version control.

Preparation builds and tests the renderer, checks the report parser and Go module checksums, runs the vehicle fixtures with Android key metadata and produces both 64-bit JNI libraries. Repeat it after changing shared assets or the command bridge. The optional `tools/from-ios.py` exporter refreshes the checked-in localisation and wheel catalogues on macOS.

[Project home](../README.md) · [3D asset credits](../RenderSource/Quellen.md) · [Android notices](app/src/main/assets/credits/Android.txt) · [Renderer notices](../VoltLane/Renderer/Lizenzen.txt) · [Vehicle SDK notices](../VoltLane/Renderer/SDK-Lizenzen.txt)

VoltLane is an independent alpha project. Tesla and its model names belong to their respective owners.

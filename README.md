<p align="center">
  <img src="Docs/VoltLane.png" width="100%" alt="VoltLane 2.0 · Your 3D garage for iPhone and Mac">
</p>

<h1 align="center">VoltLane 2.0.4 Alpha</h1>
<p align="center">
  <b><a href="https://github.com/OopsItsLucy/VoltLane/releases/download/v2.0.4-alpha.33/VoltLane-2.0.4-macOS-Universal.dmg">↓ Download for Mac · Universal DMG</a></b> · <a href="Docs/Mac.md">Install &amp; verify</a> · <a href="https://github.com/OopsItsLucy/VoltLane/releases/tag/v2.0.4-alpha.33">Release notes</a> · <a href="#install-on-your-iphone">Build for iPhone</a>
</p>
<p align="center">macOS 14+ · Apple silicon &amp; Intel · iOS 17+ · Build with Xcode for iPhone · Apple build 33</p>

<p align="center">
  <b><a href="https://github.com/OopsItsLucy/VoltLane/releases/download/v2.0.4-alpha.33/VoltLane-2.0.4-Android-Alpha-33.apk">↓ Download for Android · Signed APK</a></b> · <a href="Android/README.md">Install &amp; test</a> · <a href="Android/Testen.md">Deutsch</a> · <a href="https://github.com/OopsItsLucy/VoltLane/releases/tag/v2.0.4-alpha.33">Android alpha 33</a>
</p>
<p align="center">Android 8+ · ARM64 &amp; x86-64 · Offline demo · Optional diagnostics export</p>

<p align="center">
  <a href="VoltLane/Renderer/Guide-en.md">English</a> ·
  <a href="Anleitung.md">Deutsch</a> ·
  <a href="VoltLane/Renderer/Guide-fr.md">Français</a> ·
  <a href="VoltLane/Renderer/Guide-it.md">Italiano</a> ·
  <a href="VoltLane/Renderer/Guide-es.md">Español</a> ·
  <a href="VoltLane/Renderer/Guide-nl.md">Nederlands</a> ·
  <a href="VoltLane/Renderer/Guide-pt.md">Português</a>
</p>

<p align="center">
  <img width="23%" alt="Charging overview in demo mode" src="Docs/Overview.jpg">
  <img width="23%" alt="Open door in the demo" src="Docs/Access.jpg">
  <img width="23%" alt="Cabin with an active seat heater" src="Docs/Climate.jpg">
  <img width="23%" alt="Scheduled departure demo" src="Docs/Departure.jpg">
</p>

**Start with the demo.** Explore the car, open a door, adjust the cabin and try a charging plan with simulated data. The demo needs no Tesla account, payment or vehicle connection. The screenshots above are from the iPhone simulator.

**Android** · [Install the Android alpha](Android/README.md) and choose **Start demo**. The app combines native Android controls with the same 3D garage and command library. To report an issue, open **More → Diagnostics → Preview log**, review the text and choose **Save** or **Share**. [Android screenshots and testing notes](Android/TESTING.md) · [Android testen und Protokoll exportieren](Android/Testen.md)

<p align="center">
  <img width="23%" alt="Android dashboard" src="Docs/Android/Home.jpg">
  <img width="23%" alt="Android cabin controls" src="Docs/Android/Climate.jpg">
  <img width="23%" alt="Android charging animation" src="Docs/Android/Energy.jpg">
  <img width="23%" alt="Android diagnostics and export" src="Docs/Android/Diag.jpg">
</p>

**Mac** · Open the [DMG](https://github.com/OopsItsLucy/VoltLane/releases/download/v2.0.4-alpha.33/VoltLane-2.0.4-macOS-Universal.dmg) and drag VoltLane into Applications. The demo runs without Xcode. This alpha has an ad hoc signature and lacks Apple notarization. macOS may block the first launch. [Check the file and read the installation notes](Docs/Mac.md).

**Deutsch** · [Mac-Version laden](https://github.com/OopsItsLucy/VoltLane/releases/download/v2.0.4-alpha.33/VoltLane-2.0.4-macOS-Universal.dmg), VoltLane in „Programme“ ziehen und „Demo starten“ wählen. Für die Demo brauchst du weder Xcode noch ein Tesla-Konto. Die Alpha ist lokal signiert und hat keine Apple-Notarisierung. macOS kann den Start blockieren. [Installation und Prüfsumme](Docs/Mac.md#deutsch) · [iPhone selbst mit Xcode einrichten](#install-on-your-iphone) · [Anleitung auf Deutsch](Anleitung.md)

## What changed in 2.0.4

* **Climate view.** The seats now use the upholstery mesh from the selected 3D car. The bench, door inserts, dashboard and console follow the cabin and its finish. The dashboard and controls are illustrated. Some generations share a base model and the heat controls still represent five positions.
* **Center console.** On the original Model 3 and Model Y, Auto uses the linked model year when it matches the selected generation. You can override the console in Studio for transition years or retrofits. With no matching year, the original 3 defaults to the earlier console and the original Y to the later one.
* **Rear reflector.** The closed charge door no longer darkens the left reflector. Both sides still respond to studio lighting.
* **Mac sign-in.** Startup checks Keychain silently. A one-time transfer groups existing credentials into a single local item. See the [Mac guide](Docs/Mac.md) for what to expect after an update.

## What changed in 2.0.3

* **See what’s active.** The home controls keep their names. The second line shows the latest confirmed state, such as **Climate · Active** or **Lock · Locked**. A small clock marks the last known state from Tesla. **Unknown** appears only if there is no reliable reading for that control. A saved state never authorizes a command. VoiceOver and TalkBack describe the action separately.
* **Adjust the cabin in one go.** The target temperature and seat heat levels change on screen as you tap. After a short pause, VoltLane sends the last setting for each control. **Pending** clears when the result arrives or the request fails.
* **Charging follows the car.** Open the charge port camera to inspect it. Only the demo has manual playback and cable simulation. A new connection can still animate automatically.
* **Inspect the charge port.** The cover now follows each body profile. The hinge stays behind the closed cover. When it opens, the plug follows the socket axis.

<img src="Docs/ChargePort.jpg" width="100%" alt="Model 3 charge port closed, open and with a cable attached in VoltLane">

## What changed in 2.0.2

* **See your car in Climate.** Choose the model, trim, paint and upholstery in Studio, then open Climate. The car now uses the same 3D body and glass as the dashboard. The roof cutaway follows the selected body, including the paint, mirrors and trim.
* **Zoom in to adjust a seat.** The arrows at the lower right switch between the full car and a close-up. The controls point to the heated seats, steering wheel and windshield. When the car reports right-hand drive, the steering control follows it.
* **Try it in the demo.** Tap one seat, rotate the screen and switch back to the dashboard. Inspecting the car or changing the zoom sends no vehicle commands.

The cutaway keeps the doors closed and leaves out the charging equipment. The five heating zones are a guide to the available controls. Six- and seven-seat cabins can differ from the illustration.

## What changed in 2.0.1

* **Test a charge in two minutes.** In the demo, leave the cable connected and the battery below the limit. Set a charge start two minutes ahead for today and apply the plan to the demo car. Check the scheduled time on the dashboard, then check the power and charging animation. A local template only stores the plan.
* **Compare the trims.** Switch between Model 3 Highland and Performance to see the front air inlets, wheels and brake finish change. Choose the 18-inch Photon with or without its cover. Pick a caliper color or use the circular arrow to restore the trim’s finish.
* **See both ends of the car.** In the demo, rotate to the rear and lock or unlock. The indicator strips follow the lamp housings. Open the rear lid on a Model 3 Highland or a Model Y Juniper to see the indicators switch to the bumper. The Cybertruck keeps the outer lamps on the body as the tailgate drops. The mirrors follow the displayed lock state when parked.

These are visual approximations. The mirror animation sends no command to a car. Some trims share a base mesh, and equipment differs by model year and market.

## What's new in 2.0

- **Garage.** Rotate the model, pull the dashboard and scrub across the bottom tabs. Release above the bar to cancel a page change. Status refreshes no longer play the lock light effect.
- **Cabin.** Adjust the target temperature and tap available seat, steering wheel and windshield controls on the interior view.
- **Studio.** Nine local 3D models cover twelve body profiles across Model 3, Y, S, X and Cybertruck, including Highland and Juniper. Select a year and trim manually if the automatic choice needs adjusting. Some trims share geometry. This is a visual approximation. The model selector never changes which real vehicle receives a command.
- **Plates.** Use a design or crop a picture locally. Paired devices can sync the re-encoded crop over their encrypted local connection. Widgets omit the plate.
- **Santa.** Try the snow scene in Studio. Automatic mode requires a recent Santa status from the vehicle. Some cars and data sources omit this field.

## Build from a clean checkout

### Android

Follow the [Android build guide](Android/README.md#build-from-a-clean-checkout) on macOS or Linux. Android preparation uses the shared scene, tests and Go adapter in this repository.

### iPhone and Mac

Use an Apple silicon Mac with a full Xcode installation, the iOS SDK and a simulator runtime. Install Python 3, Node.js with npm and Go 1.24 or newer. The first preparation downloads dependencies pinned by the npm lockfile and Go checksums.

~~~sh
bash Build/prepare
bash Build/test
open VoltLane.xcodeproj
~~~

Select the **VoltLane** scheme and **My Mac** or an iPhone simulator. Build and run. The public tree excludes generated JavaScript bundles and compiled libraries. Preparation builds them from the included scene sources and the Go adapter for all three targets. Running the local checks uses fixtures.

### Install on your iPhone

1. Start from a clean checkout. Before signing, choose a unique, lowercase reverse-DNS bundle identifier. Use the same one for future builds of your own app. For example, replace the sample prefix in **python3 Build/identifier.py com.yourname.voltlane** with your own. The script updates the app, widget, login scheme and tests. Keep these changes local.
2. In Xcode choose your own Apple team for the app and widget. Connect your iPhone, follow Apple's device prompts and run the VoltLane scheme. The iPhone version is distributed as source code. There is no signed iOS installer or TestFlight invitation in this release.
3. For an update, preserve the same identifier and signing team. Personal development signatures expire. Rebuild before expiry to keep access to the app. Apple's [membership comparison](https://developer.apple.com/support/compare-memberships/) explains the differences.

## Using a real vehicle

Use **Connections** in the app and follow the [Apple setup guide](VoltLane/Renderer/Guide-en.md) or [Android setup guide](Android/README.md#connecting-a-real-vehicle-is-optional). Remote access over Fleet needs your own [Tesla Fleet API application](https://developer.tesla.com/docs/fleet-api/getting-started/what-is-fleet-api), permissions and domain. Follow the callback shown by your own build. Check the current [Fleet API pricing](https://developer.tesla.com/docs/fleet-api/billing-and-limits) before enabling it. This project has no shared Tesla credentials or central login service.

Vehicle features vary with hardware, software, region and permissions. A separate local Bluetooth key on iPhone or Android requires confirmation in the parked car. A driver key can confer significant access. Choose the read-only role if you only want data. The regular Tesla app and an independent physical key remain important. Never test controls while driving.

**Privacy.** Keep client secrets, private keys, device codes, pairing files and tokens out of the repository. Avoid sharing VINs, precise location, plates or private logs when reporting issues. The optional Not a Tesla App connection is unofficial and depends on the provider's page structure.

## Inside the project

| Folder | Purpose |
| --- | --- |
| [Android](Android/README.md) | Native Kotlin and Jetpack Compose app, Android widget and notifications, JNI bridge and tester diagnostics |
| VoltLane | Native SwiftUI app, connections, settings, rendering bridge and localized guides |
| VoltLaneWidgets | WidgetKit and Live Activities |
| RenderSource | Three.js scene, motion, model assets, tests and [3D credits](RenderSource/Quellen.md) |
| CommandSDK | Go bridge to [Tesla's vehicle-command SDK](https://github.com/teslamotors/vehicle-command/tree/v0.4.1) |
| Tests | Local verification, simulated vehicle and UI tests |
| Build | Project generator, resource preparation and build checks |

For scene work, run **npm test** and **npm run build** inside RenderSource. Use **bash Build/ios** for unsigned simulator and hardware compilation. The developer build scripts are intended for Apple silicon.

## Feedback

In [a new issue](https://github.com/OopsItsLucy/VoltLane/issues/new), include the app build, device model, OS version, language, demo or vehicle mode, steps and expected result. A crop from demo mode is ideal. For vehicle-specific behavior, model family and approximate year are enough. Please report security concerns privately.

Pull requests are welcome. You can try changes in the offline demo without a Tesla account. Please mention which platforms you tested and keep credentials and personal vehicle data out of patches, logs and screenshots.

## License

VoltLane's original source code is available under the [MIT License](LICENSE). This covers the iOS, macOS and Android apps, widgets, renderer code, command bridge, build scripts and tests. When sharing copies or substantial portions of the software, include the copyright and permission notice from the license.

The code license does not grant rights to the VoltLane name, logos or app icons. The 3D models and third-party components have their own licenses, listed below.

## Credits and rights

VoltLane is an independent project. It is not affiliated with or endorsed by Tesla, Inc. Tesla and model names belong to their respective owners.

The banner uses a render of the adapted [2024 Tesla Model 3 + Interior](https://sketchfab.com/3d-models/2024-tesla-model-3-interior-61ddcbdbd3854c239e0c95bf60b00022) by [tonielpro520](https://sketchfab.com/tonielpro520) under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/).

The adapted vehicles are credited individually in [3D model sources and changes](RenderSource/Quellen.md) under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/).

See the [rendering notices](VoltLane/Renderer/Lizenzen.txt), [SDK notices](VoltLane/Renderer/SDK-Lizenzen.txt) and [Android notices](Android/app/src/main/assets/credits/Android.txt) for third-party license terms.

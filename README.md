<p align="center">
  <img src="VoltLane/Assets/Assets.xcassets/AppIcon.appiconset/iOS.png" width="104" alt="VoltLane">
</p>

<h1 align="center">VoltLane 2.0</h1>
<p align="center"><b>A personal 3D garage for iPhone and Mac</b><br>Independent alpha · Build 24 · SwiftUI · iOS 17+ · macOS 14+ · Apple silicon</p>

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

**Deutsch** · Wähle zum Ausprobieren „Demo starten“. Die Demo verwendet Beispieldaten. Zum Bauen brauchst du einen Mac mit Apple-Chip, Xcode, Go, Node.js mit npm und Python 3. Führe im Projektordner zunächst **bash Build/prepare** aus. Öffne anschließend **VoltLane.xcodeproj** und wähle das Schema VoltLane. [Anleitung auf Deutsch](Anleitung.md)

## What's new in 2.0

- **Garage.** Rotate the model, pull the dashboard and scrub across the bottom tabs. Release above the bar to cancel a page change. Status refreshes no longer play the lock light effect.
- **Cabin.** Adjust the target temperature and tap available seat, steering wheel and windshield controls on the interior view.
- **Studio.** Nine local 3D models cover twelve body profiles across Model 3, Y, S, X and Cybertruck, including Highland and Juniper. Select a year and trim manually if the automatic choice needs adjusting. Some trims share geometry. This is a visual approximation. The model selector never changes which real vehicle receives a command.
- **Plates.** Use a design or crop a picture locally. Paired devices can sync the re-encoded crop over their encrypted local connection. Widgets omit the plate.
- **Santa.** Try the snow scene in Studio. Automatic mode requires a recent Santa status from the vehicle. Some cars and data sources omit this field.

## Build from a clean checkout

Use an Apple silicon Mac with a full Xcode installation, the iOS SDK and a simulator runtime. Install Python 3, Node.js with npm and Go 1.24 or newer. The first preparation downloads dependencies pinned by the npm lockfile and Go checksums.

~~~sh
bash Build/prepare
bash Build/test
open VoltLane.xcodeproj
~~~

Select the **VoltLane** scheme and **My Mac** or an iPhone simulator. Build and run. The public tree excludes generated JavaScript bundles and compiled libraries. Preparation builds them from the included scene sources and the Go adapter for all three targets. Running the local checks uses fixtures.

### Install on your iPhone

1. Start from a clean checkout. Before signing, choose a unique, lowercase reverse-DNS bundle identifier. Use the same one for future builds of your own app. For example, replace the sample prefix in **python3 Build/identifier.py com.yourname.voltlane** with your own. The script updates the app, widget, login scheme and tests. Keep these changes local.
2. In Xcode choose your own Apple team for the app and widget. Connect your iPhone, follow Apple's device prompts and run the VoltLane scheme. This is a source release. It does not contain a signed installer or a TestFlight invitation.
3. For an update, preserve the same identifier and signing team. Personal development signatures expire. Rebuild before expiry to keep access to the app. Apple's [membership comparison](https://developer.apple.com/support/compare-memberships/) explains the differences.

## Using a real vehicle

Use **Connections** in the app and follow the [setup guide](VoltLane/Renderer/Guide-en.md). A live integration needs your own [Tesla Fleet API application](https://developer.tesla.com/docs/fleet-api/getting-started/what-is-fleet-api), permissions and domain. Follow the callback shown by your own build. Check the current [Fleet API pricing](https://developer.tesla.com/docs/fleet-api/billing-and-limits) before enabling it. This project has no shared Tesla credentials or central login service.

Vehicle features vary with hardware, software, region and permissions. A separate local Bluetooth key on iPhone requires confirmation in the parked car. A driver key can confer significant access. Choose the read-only role if you only want data. The regular Tesla app and an independent physical key remain important. Never test controls while driving.

**Privacy.** Keep client secrets, private keys, device codes, pairing files and tokens out of the repository. Avoid sharing VINs, precise location, plates or private logs when reporting issues. The optional Not a Tesla App connection is unofficial and depends on the provider's page structure.

## Inside the project

| Folder | Purpose |
| --- | --- |
| VoltLane | Native SwiftUI app, connections, settings, rendering bridge and localized guides |
| VoltLaneWidgets | WidgetKit and Live Activities |
| RenderSource | Three.js scene, motion, model assets, tests and [3D credits](RenderSource/Quellen.md) |
| CommandSDK | Go bridge to [Tesla's vehicle-command SDK](https://github.com/teslamotors/vehicle-command/tree/v0.4.1) |
| Tests | Local verification, simulated vehicle and UI tests |
| Build | Project generator, resource preparation and build checks |

For scene work, run **npm test** and **npm run build** inside RenderSource. Use **bash Build/ios** for unsigned simulator and hardware compilation. The developer build scripts are intended for Apple silicon.

## Feedback

In an issue, include the app build, device model, OS version, language, demo or vehicle mode, steps and expected result. A crop from demo mode is ideal. For vehicle-specific behavior, model family and approximate year are enough. Please report security concerns privately.

## Credits and rights

VoltLane is an independent project. It is not affiliated with or endorsed by Tesla, Inc. Tesla and model names belong to their respective owners.

The adapted vehicles are credited individually in [3D model sources and changes](RenderSource/Quellen.md) under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). See the [rendering notices](VoltLane/Renderer/Lizenzen.txt) and [SDK notices](VoltLane/Renderer/SDK-Lizenzen.txt) for third-party components. Those components retain their respective licenses. This public alpha has no separate license for redistribution of the original application code or branding.

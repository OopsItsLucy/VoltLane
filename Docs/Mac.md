# VoltLane for Mac · 2.0.4 Alpha

**[Download the Universal DMG](https://github.com/OopsItsLucy/VoltLane/releases/download/v2.0.4-alpha.33/VoltLane-2.0.4-macOS-Universal.dmg)** · [SHA-256 file](https://github.com/OopsItsLucy/VoltLane/releases/download/v2.0.4-alpha.33/VoltLane-2.0.4-macOS-Universal.dmg.sha256) · [Release notes](https://github.com/OopsItsLucy/VoltLane/releases/tag/v2.0.4-alpha.33)

Build 33 · macOS 14 or later · Apple silicon and Intel · 32.5 MB

[English](#english) · [Deutsch](#deutsch) · [简体中文](#简体中文) · [SHA-256](#sha-256) · [Build checks](#build-checks)

## English

**Keychain after an update** · VoltLane now checks its local credentials silently at launch. If this installation has older entries, select **Transfer once** and review each macOS request. You can resume an interrupted transfer. Original items stay in Keychain for rollback. The demo needs no Tesla account. This public DMG is ad hoc signed, so another binary may require approval for the combined item. Use **Check access** only for a copy you trust.

1. Download the DMG and its checksum file from this release. [Check the download](#sha-256) before opening it.
2. Open the DMG, drag **VoltLane** to **Applications** and eject **VoltLane 2.0.4** in Finder. If you already have a personal build named VoltLane, keep that copy safe. The public alpha has its own settings and does not import your personal build’s keys or accounts.
3. Open VoltLane from **Applications**. Choose **Start demo** to try the garage with sample data. Try opening a door or changing the cabin temperature. No Tesla account, iPhone or Xcode is required for the demo.

**If macOS blocks launch**, this alpha is signed ad hoc and lacks both a Developer ID signature and Apple notarization. Verify the source and checksum. Only proceed if you trust the download and [Apple’s guidance](https://support.apple.com/en-us/102445) applies to the message you see. Stop if macOS reports damage or malware.

To connect your own vehicle, read the [connection guide](../VoltLane/Renderer/Guide-en.md). Live access requires your own configuration. Keep login details and keys private.

## Deutsch

**Schlüsselbund nach einem Update** · VoltLane prüft die lokalen Zugänge beim Start im Hintergrund. Wenn diese Installation ältere Einträge besitzt, wähle **Einmal übernehmen** und prüfe jede Anfrage von macOS. Eine unterbrochene Übernahme lässt sich fortsetzen. Die alten Einträge bleiben für die Rückkehr zur vorherigen Version im Schlüsselbund. Die Demo braucht kein Tesla-Konto. Die öffentliche DMG ist ad hoc signiert. Bei einer neuen Version kann eine Freigabe für den gemeinsamen Eintrag nötig sein. Wähle **Zugriff prüfen** nur bei einer vertrauenswürdigen Kopie.

1. Lade die DMG und die zugehörige Prüfsummendatei aus diesem Release herunter. [Prüfe die Datei](#sha-256) vor dem Öffnen.
2. Öffne die DMG, ziehe **VoltLane** auf **Programme** und wirf **VoltLane 2.0.4** im Finder aus. Falls du schon eine eigene VoltLane-Version hast, bewahre sie auf. Die öffentliche Alpha verwendet eigene Einstellungen und übernimmt keine Schlüssel oder Anmeldungen aus einer persönlichen Version.
3. Öffne VoltLane in **Programme** und wähle **Demo starten**. Öffne eine Tür oder ändere die Innenraumtemperatur. Die Demo läuft mit Beispieldaten, ganz ohne Tesla-Konto, iPhone oder Xcode.

**Falls macOS den Start blockiert**, prüfe die Quelle und die Prüfsumme. Die Alpha ist lokal signiert. Eine Developer-ID-Signatur und die Notarisierung durch Apple fehlen. Fahre nur fort, wenn du dem Download vertraust und [Apples Hinweise](https://support.apple.com/de-de/102445) zur angezeigten Meldung passen. Bei einer Warnung vor Schäden oder Schadsoftware brich den Vorgang ab.

Dein eigenes Fahrzeug richtest du mit der [deutschen Anleitung](../Anleitung.md) ein. Behalte deine Zugangsdaten und Schlüssel für dich.

## 简体中文

1. 下载 DMG 和对应的校验文件，打开前先[核对 SHA-256](#sha-256)。
2. 打开 DMG，将 **VoltLane** 拖入“应用程序”，然后在访达中推出 **VoltLane 2.0.4**。如果已经有同名的个人开发版本，请保留原来的应用。公开测试版使用独立的设置，不会导入原版本的账号或密钥。
3. 从“应用程序”启动 VoltLane，选择 **Start demo** 体验模拟车辆。演示模式无需 Tesla 账号、iPhone 或 Xcode。

此版本仅使用本地签名，未使用 Developer ID 签名，也未通过 Apple 公证。macOS 可能会阻止首次启动。请核对来源和校验值，并阅读 [Apple 的说明](https://support.apple.com/zh-cn/102445)。如果系统提示文件已损坏或含有恶意软件，请停止安装。

## SHA-256

Save both files in the same folder and run this command there.<br>
Speichere beide Dateien im selben Ordner und führe dort diesen Befehl aus.<br>
将两个文件保存在同一文件夹中，然后在该目录下运行以下命令。

~~~sh
shasum -a 256 -c VoltLane-2.0.4-macOS-Universal.dmg.sha256
~~~

Expected result · Erwartetes Ergebnis · 预期结果

~~~text
VoltLane-2.0.4-macOS-Universal.dmg: OK
~~~

~~~text
aca73a22fc33ca7a4a2ea3de96f9c0116cc65973427240f7a60fd481992a018d
~~~

The checksum verifies that the file matches this release. It cannot verify the publisher’s identity.

## Build checks

| Test | Result |
| --- | --- |
| Source | [v2.0.4-alpha.33](https://github.com/OopsItsLucy/VoltLane/tree/v2.0.4-alpha.33) |
| App | VoltLane 2.0.4 (33) · io.github.oopsitslucy.voltlane |
| Packaging | Build identifier set with Build/identifier.py. The command adapter was built separately for arm64 and x86_64 and combined for the Universal release. |
| Disk image | Image verification and read-only mount passed. The copied app matched all 52 files in the packaged app. |
| Signature | Local code integrity verified for both architectures. No Developer ID or Apple notarization. |
| Launch | A window opened on Apple silicon natively and under Rosetta for the Intel build. No separate Intel Mac was tested. |
| Scope | Packaging and launch checks used no real vehicle. Hardware, region and vehicle software can affect live features. |

[Report a bug](https://github.com/OopsItsLucy/VoltLane/issues/new) · [3D credits](../RenderSource/Quellen.md) · [Back to VoltLane](../README.md)

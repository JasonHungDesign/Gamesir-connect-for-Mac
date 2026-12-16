# GameSir Connect for macOS

[简体中文](README.md) · English

## Asset and intellectual property notice

This is an independently maintained, unofficial macOS project. Apart from the generated Nova illustrations, the GameSir branding, application icon, controller images, and localized text used in this project and its installation packages were obtained from the Windows GameSir Connect application package. All related trademarks, copyrights, and other rights belong to GameSir or the respective rights holders. Use of these assets does not imply authorization or endorsement by GameSir.

GameSir retains the final right of interpretation regarding the use of its branding and assets and may request their removal from this project. GameSir or another relevant rights holder may contact the repository maintainer with concerns about asset use. Upon receiving a removal request from a rights holder, the maintainer will promptly remove the relevant assets and withdraw installation packages containing them from distribution channels controlled by this project.

## Downloads and release notes

The current stable version is **v1.0.3**, for Apple silicon Macs.

[Download the latest release and read release notes](https://github.com/JasonHungDesign/Gamesir-connect-for-Mac/releases/latest) · [Previous releases](https://github.com/JasonHungDesign/Gamesir-connect-for-Mac/releases) · [v1.0.3 release notes in the repository](releases/v1.0.3.md)

[Download v1.0.4 Beta 1](https://github.com/JasonHungDesign/Gamesir-connect-for-Mac/releases/tag/v1.0.4-beta.1) · Experimental Nova 2 Lite support in wired USB Xbox mode. Hardware validation pending.

[Download PadLearner 1.2.0 (DMG)](https://github.com/JasonHungDesign/Gamesir-connect-for-Mac/raw/main/releases/PadLearner-1.2.0-arm64.dmg) · [Submit controller data](https://github.com/JasonHungDesign/Gamesir-connect-for-Mac/issues/new?template=padlearner.md)

## Supported controllers

I only have a Super Nova for hardware testing. Experimental Nova 2 Lite features still need a hardware retest.

| Controller | Support |
| --- | --- |
| GameSir Super Nova | USB wired support (Xbox mode). Configuration reads and button-mapping writes verified on hardware |
| Nova 2 Lite (`3537:100F`) | Experimental USB remapping with front, angled and rear views. LT/RT select the angled view and L4/R4 select the rear. The USB test requests and decodes the FF7A live stream for buttons, sticks, triggers and paddles. Testing is limited to wired USB Xbox mode. Hardware retest pending |
| Other Windows catalog models (source groundwork) | Model/protocol/artwork registration; configuration reads and writes are incomplete and not claimed as supported |
| Other unregistered models | Unsupported |

Connect the controller with a USB data cable and switch it to **Xbox mode** as described in its manual. In wired Xbox mode the Super Nova identifies as `3537:100E`, which exposes the vendor configuration channel, so the app can read and write onboard configuration directly. Follow the manual for the exact switching steps. Configuration features currently support only Super Nova.

### Experimental controller support

Nova 2 Lite has experimental stick, trigger and grip vibration settings over wired USB in Xbox mode. Each page reads the device first. Only settings with valid replies are editable. Note the original values before applying changes and check the readback result. If a partial write is reported, reload and verify both sides. Trigger curves require a valid firmware response. Persistence has not been verified on hardware.

Both Nova models need hardware verification. Connect via USB, open Buttons, select a source, wait for a successful read, choose a target and apply. The app checks the original before writing and reads the result back. Test the output and reconnect to check persistence. Existing multi-key mappings are excluded. Nova illustrations are generated product representations. Artwork registration alone does not enable writes.

See [controller adapter development](CONTROLLER_ADAPTERS.md) for implementation status and contribution steps.

### Reauthorize Input Monitoring after rebuilding or upgrading

Current builds use an ad hoc signature. After rebuilding the app or upgrading through a DMG, grant Input Monitoring permission again so the app can connect to the controller.

1. Quit the old GameSir Connect. Before replacing the app, open **System Settings → Privacy & Security → Input Monitoring**, select the old GameSir Connect entry, and click **−** to remove the entire entry.
2. Replace the old app with the rebuilt app or the app from the new DMG, then open it.
3. When prompted, add and enable Input Monitoring permission for the new app. The app can then recognize the Super Nova connected over USB in Xbox mode.

## Help expand controller support

[Download PadLearner 1.2.0 (DMG)](https://github.com/JasonHungDesign/Gamesir-connect-for-Mac/raw/main/releases/PadLearner-1.2.0-arm64.dmg) · [Submit controller data](https://github.com/JasonHungDesign/Gamesir-connect-for-Mac/issues/new?template=padlearner.md)

### Contribute input samples

Apple silicon, macOS 13 or later. The standalone assistant is ad hoc signed and has not been notarized.

1. Connect one controller by USB in Xbox mode. Open PadLearner and grant Input Monitoring access.
2. Follow the button, trigger and stick prompts. Skip missing controls. Select **导出 JSON** to save your samples. No configuration changes are needed.
3. Review raw inputs and notes and remove personal information. Use the submission link above to attach the JSON or ZIP to a **public** issue. Include the model, firmware if known, connection mode and any missing inputs.

**USB detection** Unknown models need no prior HID registration. Try a normal scan first. If the controller or its input is missing, select **插拔识别**, unplug the controller and confirm. Reconnect only that controller, wait a few seconds and select **检测新手柄**. Confirm or enter the controller model and connection mode. This read-only scan uses newly attached USB gamepad and vendor interfaces without sending configuration commands. If frame counts stay at zero, export the JSON and mention this in your report.

[PadLearner](tools/PadLearner/) recognizes 17 wired USB identities across 7 models, guides button, stick and trigger tests, and exports HID interface details and samples. Only matching Super Nova, Nova Lite and Nova 2 Lite interfaces offer configuration. Both Nova Lite models are experimental. Save a separate report for each connection mode and review raw samples before sharing.

### Export interface details only

If you use another GameSir controller, you can help expand the support list by downloading a build with the diagnostic export tool and submitting device information. The tool is available in the app's diagnostics window.

1. Download and install a build containing the export tool. Follow your controller's manual to select Xbox mode, then connect it with a USB data cable.
2. Open the diagnostics window, select **Export adaptation data** (`导出适配资料`), choose the corresponding GameSir HID interface, and save the JSON file. A controller may expose several interfaces. Export each one separately.
3. Review the files and add the controller model, firmware version, connection mode, and features you would like supported.
4. [Open an issue](https://github.com/JasonHungDesign/Gamesir-connect-for-Mac/issues/new) in this repository and attach the exported JSON files and your notes.

The export includes VID/PID, report descriptors, report lengths, and transport information. The tool reads interface descriptions. The file excludes device serial numbers, MAC addresses, and live input recordings. You can try exporting interface information even when configuration features for your model are unsupported. The maintainer will use these details to investigate the protocol, and users with the corresponding hardware will still need to help verify the implementation.

## Development dependencies

| Purpose | Dependencies |
| --- | --- |
| Running or building the native app | An Apple silicon Mac. The current build targets arm64 and macOS 13.0 |
| Swift compilation and resource packaging | Full Xcode installed at `/Applications/Xcode.app` or `/Applications/Xcode-beta.app`. Build with an SDK supporting the macOS 26 APIs. Liquid Glass is enabled on macOS 26 |
| Native frameworks | SwiftUI, AppKit, IOKit HID, GameController, CoreGraphics, Combine, and Foundation, provided by the Apple SDK. The native app has no third-party package dependencies |
| Optional command-line diagnostics | Python 3 and `hidapi`, installed with `python3 -m pip install hidapi`, preferably in a virtual environment. Building and running the native app requires no Python installation |

## Development workflow

1. Fork and clone the repository, then create a development branch from `main`.
2. Build and run from the repository root.

   ```bash
   bash SwiftUI/build.sh
   open "SwiftUI/build/GameSir Connect.app"
   ```

3. After making changes, run the following commands. The self-test covers protocol frame encoding and decoding, along with HID enumeration. Probe output helps inspect physical device interfaces.

   ```bash
   bash SwiftUI/build.sh --selftest
   bash SwiftUI/build.sh --probe
   ```

4. Verify changes on physical hardware and submit a pull request targeting `main`. Document protocol fields and confirmed device behavior in [PROTOCOL.md](PROTOCOL.md).

## Adding support for another controller

1. **Identify the device.** Record the exact model, firmware version, transport and mode, USB VID/PID, HID usage page, report IDs, and report lengths. Confirm the interface and protocol through read-only queries before testing writes. Document Bluetooth and wired USB connections separately.
2. **Implement features.** Device discovery and protocol code are in [HID.swift](SwiftUI/Sources/HID.swift) and [Protocol.swift](SwiftUI/Sources/Protocol.swift). Integrate read/write state in [AppModel.swift](SwiftUI/Sources/AppModel.swift). Confirm the connection and reads first, then enable settings as they are verified. Compare readback after writes. Settings claimed to persist on the controller also need testing after disconnecting and reconnecting.
3. **Integrate the interface.** Reuse the controller views and input test page. Check that image hotspots and selection highlights match the physical controls. Describe support according to the features and connection methods tested on actual hardware.

For models using the same SAPJoy configuration protocol, register the device ID returned by the handshake, display name, artwork directory, and verified features in [SAPJoyHardwareProfile](SwiftUI/Sources/SAPJoyPanels.swift). Place artwork in `SwiftUI/Resources/ModelArt/`, including `parts.json`. The build script packages these directories. After the model is confirmed, the app selects its artwork and status-bar name. VID/PID values filter candidate HID interfaces. Models sharing the same VID/PID must be distinguished through device-information replies. Models using a different protocol also need their own verified configuration transport.

### What to include in a pull request

| Item | Required information |
| --- | --- |
| Device and features | Controller model, firmware, macOS version, tested connection modes and features, and features awaiting verification |
| Protocol changes | VID/PID, HID interface, report format, field definitions, and diagnostic output with device serial numbers and other personal information removed |
| Hardware verification | Test steps and results. Include readback before and after device writes, and disconnect/reconnect results for persistent settings |
| Artwork | Transparent-background PNGs for front and rear views. Include oblique or top-view PNGs when used by the new interface, plus screenshots of the resulting UI |
| Hotspots and highlights | Parts and `parts.json` aligned to the base image, including canvas dimensions, button IDs, positions, and shapes. Include highlight layers and lighting masks where used by the model. See the [existing Super Nova artwork](SwiftUI/Resources/SuperNovaArt) |
| Asset sources | State the source and redistribution permission for new assets. Credit the author of original artwork and provide authorization details for third-party assets |

## Preregistered device identities

The app includes 49 configuration-mode records covering 38 VID/PID pairs extracted from the device table in the Windows GameSir Connect package analyzed for this project. They are stored in `SwiftUI/Resources/controller-identities.json`. Records include model, VID/PID, HID usage page, connection mode, and device type ID. The resource also records the source file's SHA-256.

When an unsupported model is enumerated, the app shows a detected-but-awaiting-support status, an invitation to contribute diagnostic data, and an export entry point. Exports include candidate models to help with issue reports. Configuration features remain gated by verified protocols and device handshakes.

Color variants or different models may share a VID/PID, so the app displays candidate names until the model is confirmed. Entries providing only firmware-update information in the Windows package have no invented configuration-interface IDs. A generic Xbox or DS4 identity alone cannot establish the controller model. These records reflect the analyzed package and can be updated as Windows releases change.

# Porthole

Free, open-source screen mirroring for macOS. Plug in an Android phone, iPhone or iPad and it opens in a window on your Mac. Android is fully controllable (touch, keyboard, Back/Home/Recents). iPhone and iPad are view and audio only.

Porthole is Apache-2.0 licensed and will stay free. Ads may be added later; there is no paid tier and the app does not check a license key.

> **Status: scaffold, v0.1. It has NOT been built or run on a Mac.**
> It was written on a Linux box. The platform-independent core (`MirrorCore`: scrcpy protocol, adb parsing,
> H.264 Annex-B conversion, sockets) compiles with Swift 6.1 on Linux and its unit tests pass.
> Everything else (`MirrorApple`, the SwiftUI app, the Xcode project) is unverified. Expect a few compile
> fixes on first build. Nothing has been tested against a real phone yet.

See `docs/PLAN.md` for the Beaming research, technical approach, architecture and milestones.

## Requirements
- macOS 13+ (Apple silicon or Intel), Xcode 15+ (Xcode 26 is fine; the project uses Swift 5 language mode)
- Homebrew
- Android phone with USB debugging on (Settings > Developer options). iPhone/iPad needs nothing installed.

## Build and run
```bash
brew install xcodegen android-platform-tools

git clone https://github.com/Xdev200/porthole.git
cd porthole
./scripts/fetch-scrcpy-server.sh      # downloads scrcpy-server v5.0.1 into Resources/ and checks its SHA-256
xcodegen generate                      # creates Porthole.xcodeproj from project.yml
open Porthole.xcodeproj                # pick your Team under Signing & Capabilities, then Run (Cmd+R)
```

Run the protocol unit tests without Xcode (works on a Mac or Linux):
```bash
cd Packages/MirrorKit && swift test
```

### First run
1. **Android:** plug in by USB, accept "Allow USB debugging" on the phone. The device appears in the list. Click Mirror.
2. **iPhone/iPad:** plug in, tap Trust on the device, allow Camera access for Porthole when macOS asks
   (macOS treats the device screen as a camera). It can take a few seconds to show up.
3. **Wireless (Android):** click "Go wireless" next to a USB device (uses `adb tcpip` + `adb connect`).

If adb is not on `PATH`, Porthole looks in `$PORTHOLE_ADB`, the app bundle (`Resources/platform-tools/adb`),
`/opt/homebrew/bin`, `/usr/local/bin`, and `~/Library/Android/sdk/platform-tools`.

## Layout
```
LICENSE / NOTICE                     Apache-2.0, with credit to scrcpy / Genymobile
project.yml                          XcodeGen spec (macOS 13, hardened runtime, camera entitlement)
App/                                 SwiftUI app target
  PortholeApp.swift                  @main: hub window, per-device mirror windows, Settings
  Support/AppModel.swift             device lists (adb + CoreMediaIO), adb/scrcpy locations
  Views/DeviceListView.swift         device list, empty state, adb-missing banner, "Go wireless"
  Views/MirrorWindowView.swift       Android view (Back/Home/Recents), iOS view
  Views/SettingsView.swift           about, adb/scrcpy status
  Porthole.entitlements
Packages/MirrorKit/                  Swift package
  Sources/MirrorCore/                pure Foundation + POSIX (builds on Linux)
    Models/MirrorDevice.swift
    Util/ProcessRunner.swift         async process runner + long-running process
    Net/TCPSocket.swift              blocking POSIX loopback socket
    Android/ADB.swift                adb wrapper: devices, push, forward, pair, connect, tcpip
    Android/ScrcpyProtocol.swift     video packet parser + control message encoder
    Android/ScrcpySession.swift      push + launch scrcpy-server, connect sockets, reader threads
    Android/AndroidDeviceProvider.swift  polls `adb devices -l`
    Android/AnnexB.swift             H.264 Annex-B to AVCC
  Sources/MirrorApple/               macOS-only (all wrapped in #if os(macOS))
    H264Decoding.swift               CMSampleBuffer factory (display layer decodes via VideoToolbox)
    AndroidVideoView.swift           AVSampleBufferDisplayLayer + mouse/scroll/keyboard to scrcpy
    AndroidMirrorController.swift    session <-> view glue, ordered event stream
    IOSCaptureProvider.swift         CoreMediaIO opt-in + AVCaptureDevice discovery (muxed)
    IOSMirrorController.swift        AVCaptureSession preview + audio preview + movie recording
  Tests/MirrorCoreTests/             scrcpy test vectors, packet parser, adb parsing, Annex-B
scripts/fetch-scrcpy-server.sh       pinned download with checksum
scripts/fetch-platform-tools.sh      optional: bundle adb
```

## Known gaps (v0.1)
- Audio from Android is off (`audio=false`). Add the audio socket + Opus decode in M1.5.
- No device frames, borderless windows, hub/side-by-side or focus mode yet (M4).
- Android clipboard sync and Cmd+C/V are not wired.
- iOS screenshots are not wired (recording API is included).
- scrcpy's protocol is internal and changes per release. The server jar and `ScrcpyVersion.server` must stay in lockstep.
- QR-code wireless pairing is not implemented (needs an mDNS `_adb-tls-pairing._tcp` advertiser).

## License
Apache License 2.0. See [LICENSE](LICENSE) and [NOTICE](NOTICE). Android mirroring uses [scrcpy](https://github.com/Genymobile/scrcpy) by Genymobile, also Apache-2.0.

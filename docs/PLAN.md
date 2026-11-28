# Porthole: research, approach, architecture, milestones

## 1. What Beaming is (from trybeaming.app, read 2026-11-28)
Tagline: "Any device. Right on your Mac." A Mac app that mirrors iPhone, iPad and Android phones in a real device frame.
Positioned against Apple's iPhone Mirroring ("do what iPhone Mirroring can't").

Features the site lists:
- Plug in by USB; the device opens in its real device frame, sound plays on the Mac.
- Each device in its own borderless window. Hover for screenshot, record and sound. Click and type to control Android,
  with Back, Home, Recents under the frame.
- Focus mode (full screen, only the device on a background; Ctrl+Cmd+F).
- Hub: several devices side by side in one window.
- Wireless: Android via QR code, pairing code, or switching USB to Wi-Fi; iPhone/iPad via AirPlay from Control Center.
- Show the iPhone camera.
- Capture editor (Pro): add device frame, background and layout to screenshots and recordings, trim, export.
- Nothing to install on the phone. Android needs USB debugging or wireless debugging; Beaming "brings its own scrcpy server".
- **Control:** Android only (touch, keyboard and paste, Back/Home/Recents, rotate, power and volume buttons).
  iPhone/iPad are "view and audio only. Not yet" controllable.
- Requires macOS 15+. Liquid Glass controls on macOS 26+.
- Privacy: stream goes device to Mac locally; only network calls are license check (Polar) and update check (GitHub).

Pricing (site shows):
- **Beaming Free, $0:** every feature, but a "Beaming Free" watermark, time-limited sessions ("Mirror Again" starts a new one),
  and screenshots/recordings saved as the bare screen.
- **Beaming Pro, one-time, $9.99 per Mac** (+ tax). Launch offer: 25% off the first 50 licenses, which makes it $7.49 (9.99 x 0.75).
  Pick 1 to 10 Macs. Removes watermark and time limit; unlocks the capture editor. USD, checkout by Polar.
  More than 10 Macs: team pricing "from $6 a Mac" (contact).
- Their comparison table: Bezel $29/year or $99 once; Reflector 4 about $20 once; iPhone Mirroring is built in.
- License keys arrive by email, are pasted in Settings > License; can be deactivated to move to a new Mac.

## 1.1 Porthole monetization

Porthole is free and open source under the Apache License 2.0 (the same license as scrcpy). There is no paid tier, no watermark, no session time limit and no license-key check. The only planned monetization later is ads. The app does not call Polar or any other license server.

## 2. Technical approaches on macOS

### Android: scrcpy server over adb (recommended)
- Push `scrcpy-server` jar to `/data/local/tmp`, start it with `adb shell CLASSPATH=... app_process / com.genymobile.scrcpy.Server <version> key=value...`.
- Tunnel: `adb forward tcp:PORT localabstract:scrcpy_<SCID>` (or `adb reverse`). Sockets open in order: video, [audio], control.
  On the first socket (forward mode) the server sends a dummy byte, then a 64-byte device name.
- Video socket: u32 codec id (`h264` 0x68323634, also h265/av1/vp8/vp9), then 12-byte session packets (width/height; resent on
  rotation) and media packets (12-byte header with config/key flags + PTS, then payload). H.264 is Annex-B.
- Control socket: binary messages (inject keycode/text/touch/scroll, back-or-screen-on, panels, clipboard, rotate, etc.).
  Layouts here match scrcpy's own serialization tests (unit-tested in this repo).
- Decode: convert Annex-B to AVCC, build a format description from SPS/PPS, enqueue CMSampleBuffers on an
  `AVSampleBufferDisplayLayer` (decodes through VideoToolbox, hardware where available). Switch to a raw `VTDecompressionSession` only if
  you need pixel buffers.
- Wireless: `adb pair host:port code` + `adb connect`, or `adb tcpip 5555` while on USB. QR pairing means advertising an
  `_adb-tls-pairing._tcp` mDNS service the phone connects to.
- **Protocol is internal and versioned.** Pin one scrcpy version (v5.0.1 here, the latest release as of 2026-10-08), ship that exact jar,
  re-run the tests on upgrades.
- **Licensing:** scrcpy is Apache 2.0, and so is Porthole. Bundling the server jar is allowed. Keep the license text and
  NOTICE in the app (About screen / bundle) and credit Genymobile. adb is built from Apache-2.0 AOSP source, but Google's prebuilt
  platform-tools download is under the Android SDK license, so confirm the terms before redistributing those binaries. Safe options: build adb
  from source, or download platform-tools on first run.

### iPhone/iPad: USB via CoreMediaIO (recommended for v1, view and audio only)
- This is what QuickTime's "New Movie Recording" uses. Set `kCMIOHardwarePropertyAllowScreenCaptureDevices = 1` on
  `kCMIOObjectSystemObject`; the device then appears as an external **muxed** `AVCaptureDevice` (video + audio).
- Quirks (documented by others): the property takes effect after a few seconds; you must create an
  `AVCaptureDevice.DiscoverySession` before then or the connect notification never arrives; the user must tap Trust on the phone.
- Needs Camera permission (and the camera/audio entitlements under Hardened Runtime). Resolution follows the device screen and is
  not controllable. Audio can be played with `AVCaptureAudioPreviewOutput`.
- Works for iPad too. Cannot tell iPhone from iPad reliably from the device name alone.

### iPhone/iPad: AirPlay receiver (wireless, later, riskier)
- The Mac would have to act as an AirPlay screen-mirroring receiver (what Reflector does and what Beaming says it supports).
  Open-source implementations (UxPlay, RPiPlay, based on shairplay) are **GPL-3**; linking or bundling them in a closed-source app is
  not compatible, and a separate bundled GPL helper still needs source offers and a clear process boundary. They also rely on
  reverse-engineered FairPlay. Options: ship UxPlay as an optional, separately installed GPL helper; write a clean-room receiver
  (large, legally uncertain); or open-source Porthole under GPL. Also conflicts with macOS's built-in AirPlay Receiver (port 7000).
  Treat as a separate, later spike, not a v1 dependency.

### Controlling iOS: not possible (be honest in the product)
- There is no public API to inject touches into an iPhone from a Mac. Apple's own iPhone Mirroring (macOS 15+, with its own device/region requirements) is the only first-party control path and cannot be driven by
  third parties. Third-party routes need jailbreak, a developer-mode helper app with Accessibility/XCUITest/WebDriverAgent tricks, or
  an accessory like a Bluetooth HID emulator. Beaming itself says iPhone/iPad are view and audio only ("not yet"). So should we.

## 3. Proposed v1 architecture
Native SwiftUI app, macOS 13+, not sandboxed (spawns adb), distributed outside the Mac App Store (Developer ID + notarization, DMG, GitHub
releases or Sparkle for updates). The project is Apache-2.0 on GitHub; there are no license checks. Mac App Store is hard here: sandbox vs child-process adb and the camera-style iOS capture.

Modules
- `MirrorCore` (portable): models, adb, scrcpy protocol, sockets, Annex-B, licensing. Portable on purpose so a Windows port can reuse the logic if you move to a cross-platform language later.
- `MirrorApple`: VideoToolbox/AVFoundation/CoreMediaIO/AppKit glue.
- `App`: SwiftUI hub (device list), per-device mirror windows, settings.

Device discovery UI: single list merging adb devices (polled every 2 s) and CoreMediaIO muxed devices, with USB/Wi-Fi and Control/View-only tags,
states like "Allow USB debugging on the phone", Mirror button, Go wireless.
Mirroring window: `AVSampleBufferDisplayLayer` for Android, `AVCaptureVideoPreviewLayer` for iOS. Android has a button bar under the frame; input is mapped
from view coordinates to device pixels through the aspect-fit rect.

Monetization: the app is free. Ads may be added later. Do not add a paid tier or a license-key check.

## 4. Milestones
- **M1 Android USB mirror + control:** run on a real phone; fix compile/runtime issues; audio socket (Opus decode, `AVAudioEngine`); clipboard sync;
  window polish (aspect lock, borderless, hover toolbar). Verify rotation (new session packet) and encoder restarts.
- **M2 iOS USB view:** CoreMediaIO capture, audio preview, handle replug, Trust flow messaging, iPhone vs iPad naming.
- **M3 Wireless:** Android pairing code, USB-to-Wi-Fi (scaffolded), QR pairing via mDNS; iOS AirPlay receiver spike (decide GPL helper vs clean room).
- **M4 Recording, screenshots, frames:** screenshots from the display layer / capture frames; Android recording by muxing the H.264 stream with AVAssetWriter
  (passthrough) or ScreenCaptureKit window capture; device frames, backgrounds, trim editor; focus mode and multi-device hub.
- **M5 Windows port idea:** keep scrcpy + adb for Android (works natively on Windows). For iPhone, Windows has no CoreMediaIO equivalent;
  options are an AirPlay receiver or iTunes/Apple Mobile Device USB + a screen-capture service (libimobiledevice-style, LGPL). UI in WinUI 3/.NET or Tauri/Electron
  reusing a rewritten core (Rust or C#). Decide after M3 whether Android-only on Windows ships first.

## 5. Risks
- scrcpy protocol churn: pin version, test vectors.
- CoreMediaIO capture is a long-standing but undocumented-ish path; Apple could change it.
- Trademark/brand: do not use "Beaming" or its look. The name Porthole is a placeholder; check availability and trademarks.
- Redistribution terms for adb binaries.
- AirPlay helpers under GPL-3 remain incompatible with this Apache-2.0 project unless kept as a separate optional process with source offered, or the project itself is relicensed.

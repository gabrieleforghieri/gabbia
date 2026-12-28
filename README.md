<p align="center">
  <img src=".github/assets/mark.svg" width="96" alt="Gabbia icon">
</p>

<h1 align="center">Gabbia</h1>

<p align="center">
  <b>Android in a cage, on your Mac.</b><br>
  Open the APKs you don't trust: whatever they do, your Mac and your home network stay out of reach.
</p>

<p align="center">
  <a href="https://github.com/gabrieleforghieri/gabbia/commits/main"><img alt="Last commit" src="https://img.shields.io/github/last-commit/gabrieleforghieri/gabbia"></a>
  <img alt="macOS 15+" src="https://img.shields.io/badge/macOS-15%2B-000000?logo=apple&logoColor=white">
  <img alt="Apple Silicon" src="https://img.shields.io/badge/Apple%20Silicon-arm64-555555?logo=apple&logoColor=white">
  <img alt="SwiftUI" src="https://img.shields.io/badge/SwiftUI-F05138?logo=swift&logoColor=white">
  <img alt="Android 5 to 17" src="https://img.shields.io/badge/Android-5%20to%2017-0e9f8e?logo=android&logoColor=white">
</p>

<p align="center">
  <img src=".github/assets/settings.png" width="880" alt="Every Android version as a cover, from 17 down to 5, next to the virtual machine settings and the Google app switches">
</p>

## What it is

Gabbia ("cage" in Italian) is a small native Mac app with a real Android inside its window. Pick a version, download it from
the app, press play. The app itself is about 2 MB: Android and the engine come straight from Google's servers.

## Highlights

**Android**
- Every version Google publishes for Apple Silicon, **from 5 to 17**, always at the latest revision: the list is read from
  Google each time the app opens, so new versions show up on their own.
- With or without **Google services**, and you choose which: only the Play Store, no Chrome, no YouTube…
- Each version keeps its own disk, so switching never loses your apps.

**Using it**
- **Drop an APK or XAPK** on the screen to install it (APKS and APKM too, OBB files included).
- Portrait or landscape: the window follows Android, even when a game turns the screen by itself.
- One click closes the internet, one shows every site contacted, one wipes everything.
- Back, Home and Recents buttons under the screen, only while Android uses gestures.
- Choose where the Android images go, even a **removable disk**: your apps stay on the Mac, so unplugging it never loses them.
- Memory, processors, screen size and internet speed in the settings.

<p align="center">
  <img src=".github/assets/home.png" width="300" alt="The home screen: one button to install or start Android, the version and the Google services switch">
</p>

## Install

> **Status:** no ready-made download yet, it comes when the test round below is finished.

1. With Apple's command line tools (`xcode-select --install`), clone this repository and run `./build.sh`: it installs `~/Applications/Gabbia.app`.
2. Open it, pick an Android and accept Google's SDK licence. The download goes from 211 MB to 2.3 GB, plus about 55 MB of engine the first time.

You need a Mac with Apple Silicon, macOS 15 or later and about 12 GB of free space. The interface is in English, with Italian in the settings.

## How it keeps you safe

<p align="center">
  <img src=".github/assets/cage.svg" width="880" alt="Android runs in a virtual machine inside a macOS sandbox. Its only way out is a filter that lets the public internet through and blocks your network and your Mac">
</p>

| Barrier | What it does |
|---|---|
| Virtual machine | Android has its own kernel and disk, on Apple's Hypervisor.framework |
| [`gabbia.sb`](gabbia.sb) | The engine runs with everything denied: no home files, clipboard, camera or microphone, no launching other programs. It writes only in `~/Library/Application Support/Gabbia/run`; an Android image kept on another disk is read-only |
| VM network | macOS lets the engine reach the app's filter and nothing else: no filter, no network |
| [`Proxy.swift`](Proxy.swift) | Public IPv4 only; no mail, SSH, SMB or remote desktop ports; a speed cap and 96 connections. LAN, VPN and your home's public address are always refused |

`./test/gabbia.sh` runs a probe with and without the sandbox and checks 21 forbidden actions.

### Tested so far

| Android | Boot, internet, rotation, APK install |
|---|---|
| 5, 5.1 | Yes, except the APK: the test one needs Android 6 |
| 6 to 11, 13, 16 | Yes |
| 12, 12L, 14, 15, 17 | Not yet |
| 9, 13, 16 with Google services | Yes |
| Other versions with Google services, single Google app switches | Not yet |

### Limits

- With the internet open, traffic leaves from **your** IP address: with real malware, close it.
- TCP and DNS only, no other UDP: no WebRTC calls.
- 32-bit-only apps don't run: Apple chips can't execute them.
- With Google services on, apps can see the account you sign in with: make one just for this.
- The Play Store is there from Android 9 on, and it needs Play Services. Unwanted Google apps are switched off, not removed: the download is the same size.
- The Android 5 to 10 home screen stays upright; the apps turn.
- No virtual machine is an absolute guarantee: a hole in the hypervisor is always possible.

## How it is built

Six Swift files and no dependencies, compiled with plain `swiftc`.

```sh
./build.sh          # builds and installs ~/Applications/Gabbia.app
./build.sh --dmg    # makes build/Gabbia.dmg
./test/gabbia.sh    # checks the sandbox
```

- Of Google's 400 MB emulator only the 55 MB that are needed get downloaded, file by file, with HTTP ranges into the remote zip.
- The screen is read from the emulator's shared memory; there is no emulator window.
- Every download is checked: SHA-1 from Google's catalogue for Android, CRC for the engine.

Nothing by Google is in this repository or in the app. Android is a trademark of Google LLC; Gabbia is not affiliated with Google.
The typeface is [Plus Jakarta Sans](fonts/OFL-PlusJakartaSans.txt), under the SIL Open Font License.

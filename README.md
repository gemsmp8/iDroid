<p align="center">
  <img src="assets/idroid-logo.svg" alt="iDroid logo" width="88" height="88">
</p>

<h1 align="center">iDroid · RADV Xclipse experiment</h1>

<p align="center">
  An experimental fork of <a href="https://github.com/tiann/iDroid">tiann/iDroid</a>
  exploring app-private Vulkan driver support for Samsung Exynos devices.
</p>

<p align="center">
  <a href="https://github.com/gemsmp8/iDroid/actions/workflows/radv-xclipse.yml?query=branch%3Afeature%2Fradv-xclipse-exynos2200"><img alt="Experimental RADV workflow" src="https://github.com/gemsmp8/iDroid/actions/workflows/radv-xclipse.yml/badge.svg?branch=feature%2Fradv-xclipse-exynos2200"></a>
  <a href="https://github.com/gemsmp8/iDroid/blob/feature/radv-xclipse-exynos2200/LICENSE"><img alt="GPL-3.0-or-later" src="https://img.shields.io/github/license/gemsmp8/iDroid"></a>
  <a href="https://github.com/gemsmp8/iDroid/releases"><img alt="Experimental releases" src="https://img.shields.io/badge/status-experimental-orange"></a>
</p>

<p align="center">
  <a href="https://github.com/gemsmp8/iDroid/releases">Experimental releases</a> ·
  <a href="https://github.com/gemsmp8/iDroid/actions/workflows/radv-xclipse.yml">RADV build workflow</a> ·
  <a href="https://github.com/tiann/iDroid">Original project</a> ·
  <a href="docs/gpu/radv-xclipse.md">RADV technical notes</a>
</p>

> **Unofficial experimental fork.** This repository is not maintained by or affiliated
> with the upstream iDroid project. RADV Xclipse is experimental and has been validated
> on one device only. See the device report, limitations, and migration warning below
> before installing a build.

## About iDroid

iDroid runs an iOS guest on Android. On compatible arm64 devices, iOS user processes run
as Linux processes and iDroid's `ikernel` implements the kernel interface used by the
guest. This is not a CPU emulator or a virtual machine. The Android app supplies the
display, input, audio, networking, and other device services needed by the guest. The app
downloads Apple firmware from Apple's servers during setup; this repository does not
include Apple firmware or Apple binaries.

This fork preserves the upstream project and investigates an optional Android Vulkan
HAL for the AMD Xclipse 920 GPU. The experimental app uses a separate package ID,
`dev.idroid.panel.radv`, so it can be installed alongside the upstream app. It does not
replace Android's system Vulkan driver or modify system partitions.

## Project status

| Area | Status |
| --- | --- |
| iDroid guest on the test phone | Confirmed booting and displaying graphics |
| RADV Xclipse Vulkan initialization | Confirmed by the integrated diagnostic on the test phone |
| Rendering with RADV selected | Confirmed for iOS guest display on the test phone; extended stability is not established |
| RADV performance | Preliminary observation: slower than Samsung's system driver on this device |
| Other Xclipse devices and Android builds | Not validated |
| Production readiness | Experimental; not a stable or optimized release |

Current work focuses on reliable GPU diagnostics, Vulkan compatibility, frame pacing,
stability, and understanding why the initial RADV result is slower than the Samsung
system driver. The experimental workflow builds and signs an APK; it does not publish
a release automatically. Releases are explicitly marked prerelease.

## Tested device and RADV report

The RADV results below are from the developer's reported on-device testing. CI verifies
the APK build and signing, but CI is not a Galaxy S22 hardware test.

| Device | Software | Graphics |
| --- | --- | --- |
| Samsung Galaxy S22 SM-S901B | Android 16, One UI 8; KernelSU is installed on the test setup | Exynos 2200, AMD Xclipse 920 |

With **RADV Xclipse** selected in iDroid Settings, the integrated diagnostic reports
`VK_DRIVER_ID_MESA_RADV`, GPU name `AMD Radeon Graphics (RADV VANGOGHLITE)`, and Vulkan
API `1.4.368`. The Performance overlay reports RADV as the active driver, and the iOS
guest boots and displays graphics while RADV is active. These checks happen inside the
existing iDroid app; no separate diagnostic app is needed.

Preliminary user-observed frame rates on this phone:

| Selected driver | Observed FPS |
| --- | ---: |
| Samsung system Vulkan driver | Up to approximately 80 FPS |
| RADV Xclipse | Approximately 30–40 FPS |

These are informal observations, not controlled or repeatable benchmarks. RADV currently
appears slower than Samsung's system driver here. No claim is made that RADV improves
performance, reaches 120 FPS, or is fully optimized.

## Graphics architecture

The GPU host is a separate process. iDroid's Metal-to-Vulkan path uses
[reims-vgpu](https://github.com/steelbrain/reims-vgpu) and `metal2vulkan`; its Vulkan
shim uses Android's platform Vulkan loader and the existing libadrenotools custom-driver
mechanism. The optional driver choices preserve the Android system driver, Mesa Turnip,
and PanVK behavior. RADV is an explicit experimental choice; Auto remains system-first.

For RADV, the custom Android HAL module is loaded from the app's private native-library
area. iDroid checks the enumerated physical device's driver ID before reporting RADV as
active. A system-driver fallback is reported as fallback, not RADV success. No
system-wide Vulkan configuration is changed. See
[`docs/gpu/radv-xclipse.md`](docs/gpu/radv-xclipse.md) and
[`gpu/README.md`](gpu/README.md) for loader, packaging, diagnostics, and implementation
details.

## Capabilities

The upstream iDroid features remain the basis of this fork. Availability depends on the
Android device, firmware, and the Vulkan driver's supported features.

- Run the iOS guest from an Android app without flashing a replacement system image.
- Use native arm64 guest code with iDroid's `ikernel` compatibility layer.
- Render through Metal translated to Vulkan on supported drivers; GPU selection and
  runtime diagnostics are available in the experimental app's Settings and Performance
  overlay.
- Route touch, volume keys, audio, network access, sensors, keyboards, mice, and game
  controllers through Android services where supported.
- Install supported unencrypted `.ipa` and IPA-format `.tipa` packages. App Store
  downloads are encrypted and are not supported by this installer.
- Optionally share a selected Android folder with the guest Files app through the
  included experimental provider.
- Run a Linux/arm64 or Apple Silicon Docker build with a browser-based viewer; this is a
  separate host mode, not the Android GPU experiment.

For device requirements and upstream GPU compatibility notes, see
[`KNOWN-ISSUES.md`](KNOWN-ISSUES.md). The upstream device matrix is not a RADV
compatibility guarantee for this fork.

## Installation and updates

### Fresh install

Download `iDroid-RADV.apk` from the
[experimental prerelease](https://github.com/gemsmp8/iDroid/releases), then verify the
published checksum in PowerShell:

```powershell
Get-FileHash .\iDroid-RADV.apk -Algorithm SHA256
```

Compare the result with `iDroid-RADV.apk.sha256` from the same release. If the
experimental package is not already installed, install it with:

```powershell
adb install .\iDroid-RADV.apk
```

The package name is `dev.idroid.panel.radv`. This is a separate app from official
iDroid. The RADV library is app-private; installing this APK does not replace
Samsung's system driver or alter Android system partitions. The test device has
KernelSU, but the app-private Vulkan loading path does not require replacing the system
driver.

### Updating an installed experimental app

Ordinary in-place APK updates require both the same package name and the same signing
certificate. Future builds signed with this fork's persistent signing key are intended
to update the same permanently signed installation with `adb install -r`.

**Do not install this release over the earlier experimental APK using `adb install -r`.**
That older APK was signed with a temporary key that is no longer available, so Android
will reject the signature mismatch. Uninstalling or clearing that old app can delete its
private iOS guest, downloaded firmware, settings, and user data. The root-assisted
backup/migration procedure in
[`docs/gpu/radv-xclipse-migration.md`](docs/gpu/radv-xclipse-migration.md) is not
validated on the S22 and is not guaranteed safe. Keep the existing installation and its
data intact unless you have a separately verified backup and have assessed that
migration procedure.

## Known limitations

- RADV's observed performance is lower than the Samsung system Vulkan driver on the
  current S22 test setup; the cause has not been determined.
- Frame pacing, synchronization, thermals, and sustained stability have not been
  comprehensively profiled.
- Successful Vulkan initialization and a RADV driver ID do not prove compatibility
  with every Vulkan extension, feature, or iOS workload.
- Only the Galaxy S22 SM-S901B / Exynos 2200 / Xclipse 920 setup above has been
  validated for this RADV integration. Other models, regional variants, Android builds,
  and GPUs remain untested.
- The original temporary signing key cannot be recovered. The documented root-assisted
  data migration is untested and must not be treated as a guaranteed recovery path.
- Apple firmware is downloaded separately during setup and is subject to Apple's
  terms. Do not redistribute firmware or extracted Apple files.

## Screenshots

No device screenshots are currently committed in this fork. This section will only be
updated with genuine screenshots captured from iDroid on a real device; no mockups or
fabricated benchmark images are used.

## Development and builds

Start with the existing project guides:

| Guide | Covers |
| --- | --- |
| [`docs/architecture.md`](docs/architecture.md) | iDroid components, Android app, guest and host processes |
| [`docs/building.md`](docs/building.md) | SDK/NDK requirements and local build commands |
| [`docs/development.md`](docs/development.md) | Tests, debugging, and developer tools |
| [`gpu/README.md`](gpu/README.md) | GPU build system, drivers, architecture, and tests |
| [`docs/gpu/radv-xclipse.md`](docs/gpu/radv-xclipse.md) | RADV HAL, app-private loading, runtime results, and CI |
| [`docs/gpu/radv-xclipse-migration.md`](docs/gpu/radv-xclipse-migration.md) | Signing mismatch and unvalidated backup/migration notes |
| [`CONTRIBUTING.md`](CONTRIBUTING.md) | Contribution policy, licensing, and sign-off requirements |

To build the experimental APK in GitHub Actions, open the
[Experimental RADV Xclipse workflow](https://github.com/gemsmp8/iDroid/actions/workflows/radv-xclipse.yml),
choose **Run workflow**, and select `feature/radv-xclipse-exynos2200`. The workflow uses
Android SDK/NDK and Xcode-hosted runners, verifies the pinned RADV Android archive,
builds arm64-v8a outputs, requires the repository's persistent signing secrets, and
uploads an artifact. It is manual-only and does not create GitHub releases. A separate
[Publish RADV Xclipse prerelease workflow](https://github.com/gemsmp8/iDroid/actions/workflows/publish-radv.yml)
can publish a validated successful build as a prerelease; it is also manual-only. For
local build prerequisites and commands, use [`docs/building.md`](docs/building.md) and
[`gpu/README.md`](gpu/README.md).

### Roadmap

- Profile RADV frame pacing, synchronization, power, and sustained rendering on the
  SM-S901B.
- Investigate the performance gap against Samsung's system Vulkan driver without
  weakening stability or driver identity checks.
- Expand Vulkan feature and extension validation for iDroid's actual rendering workload.
- Exercise app updates and the data migration process using copied test data before
  recommending migration for an existing installation.
- Validate additional devices only when device-level evidence is available.

## Upstream, credits, and licensing

This is a fork of [tiann/iDroid](https://github.com/tiann/iDroid), an independent
open-source project. The upstream repository, releases, issue tracker, and discussions
remain the authoritative destinations for the original project. Changes here are
experimental and are not upstream releases.

The RADV Android driver is from [JimVulkan/radv-xclipse](https://github.com/JimVulkan/radv-xclipse);
Turnip is Mesa's driver, and PanVK is based on the
[JimVulkan/mali-panvk](https://github.com/JimVulkan/mali-panvk) project. Vulkan support
also uses [libadrenotools](https://github.com/bylaws/libadrenotools). Their licenses and
notices are retained in the app's bundled notices. iDroid itself is licensed under
[GNU GPL v3 or later](LICENSE); other bundled components retain their respective
licenses. See [`CONTRIBUTING.md`](CONTRIBUTING.md) and
[`TRADEMARKS.md`](TRADEMARKS.md) before contributing or redistributing builds.

This project is independent and is not affiliated with Apple, Google, or Samsung.
iOS, iPhone, Android, Galaxy, and Samsung are trademarks of their respective owners.

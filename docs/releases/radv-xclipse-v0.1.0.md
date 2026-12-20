# iDroid RADV Xclipse Experimental v0.1

This prerelease packages the experimental `dev.idroid.panel.radv` build from
[`feature/radv-xclipse-exynos2200`](https://github.com/gemsmp8/iDroid/tree/feature/radv-xclipse-exynos2200).
It adds optional app-private RADV Xclipse support and keeps the integrated Vulkan
identity diagnostic in the existing iDroid Settings screen and Performance overlay.
It is an unofficial fork of [tiann/iDroid](https://github.com/tiann/iDroid), not an
official upstream build. It is not stable or production-ready.

## Device report

The developer reports testing on a Samsung Galaxy S22 SM-S901B with Exynos 2200,
AMD Xclipse 920, Android 16, and One UI 8. With RADV selected, iDroid's diagnostic
reports `VK_DRIVER_ID_MESA_RADV`, `AMD Radeon Graphics (RADV VANGOGHLITE)`, and Vulkan
API `1.4.368`. The iOS guest boots and displays graphics while the Performance overlay
identifies RADV as active. These are reported on-device observations; the CI run tests
build, package, and signing checks, not Galaxy hardware.

## Preliminary performance observation

On this device the developer observed up to approximately 80 FPS with Samsung's system
Vulkan driver and approximately 30–40 FPS with RADV. These are informal, uncontrolled
observations. RADV currently appears slower. This release makes no performance-improvement,
120-FPS, or optimization claim.

## Known limitations

- RADV performance, frame pacing, synchronization, thermals, and extended stability need
  further investigation.
- Successful Vulkan initialization does not imply full Vulkan feature or extension
  compatibility.
- Only the SM-S901B setup above has been validated for this RADV integration. Other
  devices and Android builds are untested.
- The original experimental APK used a temporary signing key that is no longer available.
  This APK has a different certificate and cannot update that older installation in place.
- The root-assisted backup and migration procedure has not been tested on the S22 and is
  not guaranteed safe.

## Installation

Download `iDroid-RADV.apk` and verify it against `iDroid-RADV.apk.sha256`. For a fresh
install when `dev.idroid.panel.radv` is not present:

```powershell
adb install .\iDroid-RADV.apk
```

Future builds signed with the same persistent key and package name can be installed as
ordinary updates with `adb install -r`. **Do not run `adb install -r` over the older
experimental APK signed by the unavailable temporary key.** Android will reject the
signature mismatch. Do not uninstall or clear that existing app as a workaround: its
private iOS guest and data may be removed. Read
[`docs/gpu/radv-xclipse-migration.md`](../gpu/radv-xclipse-migration.md) before considering
any migration; its procedure is unvalidated and offers no safety guarantee.

## Build and attribution

Built by [GitHub Actions run #5](https://github.com/gemsmp8/iDroid/actions/runs/50532385206)
on commit [`727ab8f`](https://github.com/gemsmp8/iDroid/commit/727ab8f88498ff4612b8737f032b41c929670837).
The APK package is `dev.idroid.panel.radv`, version code `1296`; CI verified the APK
signer against the persistent Actions key. No signing key or password is included.

This fork is based on [tiann/iDroid](https://github.com/tiann/iDroid). RADV Xclipse is
from [JimVulkan/radv-xclipse](https://github.com/JimVulkan/radv-xclipse); bundled
components keep their respective licenses and notices. iDroid is GPL-3.0-or-later.

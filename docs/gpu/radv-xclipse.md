# RADV Xclipse app-private loader investigation

## Finding

The v1.9.5 Android library can be tried without changing Android system partitions.
The earlier conclusion that iDroid's loader contract made it incompatible was
incorrect: it treated the custom library as though libadrenotools passed it directly
to iDroid's `vkGetInstanceProcAddr` lookup. The actual path is two loader layers:

1. iDroid's `libidroid_vulkan.so` calls `adrenotools_open_libvulkan` and obtains
   Android's platform `libvulkan.so` loader.
2. libadrenotools intercepts that loader's attempt to open a `vulkan.*.so` module and
   substitutes the app-private custom module.
3. Android's loader reads the custom module's HAL `HMI`, opens its Vulkan HAL device,
   and uses the module's `vk_icdGetInstanceProcAddr` to initialize Vulkan.
4. The platform loader exposes the ordinary `vkGetInstanceProcAddr` API to iDroid.

Thus `vkGetInstanceProcAddr` need not be exported by RADV. RADV's Android module
exports the entrypoints Android actually consumes. No libadrenotools changes are
indicated for module substitution. iDroid's shim and Java selection code would need a
RADV choice and an explicit post-enumeration check for `VK_DRIVER_ID_MESA_RADV`; the
current shim's generic logging cannot by itself distinguish a custom-driver load from
libadrenotools' fallback to the stock module.

This is a source-supported candidate path, **not evidence that RADV initializes on an
SM-S901B**. Driver permissions, gralloc behavior, and the Exynos 2200 DRM interface
still need runtime testing. A minimal Android executable probe is added in
`gpu/tests/radv-probe.cpp` for that first validation. It exits successfully only after
enumerating at least one device whose reported driver ID is Mesa RADV.

## Answers to the investigation questions

### App-private Vulkan loader and HAL/ICD bridge

Yes, in principle. Android's platform Vulkan loader is the bridge. In AOSP
`frameworks/native/vulkan/libvulkan/driver.cpp`, `LoadDriver` opens a module, resolves
`HAL_MODULE_INFO_SYM_AS_STR` (`HMI`), checks `HWVULKAN_HARDWARE_MODULE_ID`, then calls
the module's `open()` method. The returned `hwvulkan_device_t` supplies
`GetInstanceProcAddr` and the Vulkan entrypoints. RADV implements this in
`src/vulkan/runtime/vk_android.c`: `HAL_MODULE_INFO_SYM` is an `HMI` object whose
`open` callback fills the HAL device entrypoints using
`vk_icdGetInstanceProcAddr`.

libadrenotools `src/hook/hook_impl.cpp` intercepts `android_dlopen_ext` for names
containing `vulkan.`. With `ADRENOTOOLS_DRIVER_CUSTOM`, it opens the requested custom
driver name in a linker namespace rooted at the custom-driver directory and returns
that module handle to Android's Vulkan loader. Its public API checks the requested
file exists and documents that the custom driver directory must be app-private (not
shared storage). iDroid already uses this mechanism for Turnip and PanVK.

The RADV Android build in `build.sh` sets `-Dplatforms=android` and builds RADV's
Android HAL/ICD, not a Linux/glibc ICD. The repository separately packages a glibc
ICD for Linux. It does not currently offer a documented Android build that exports a
standalone conventional `vkGetInstanceProcAddr`; that is unnecessary for the Android
HAL loading route above.

### `android_stub` and release dependencies

The directory is not a missing runtime payload. RADV's `src/android_stub/README.md`
explains that these are build-time shared-library stubs used when building out of tree
without Android platform libraries in the NDK. `src/android_stub/meson.build` creates
stubs for `hardware`, `log`, `nativewindow`, and `sync` with `install: false`; the
Android-target binary is intended to resolve those sonames to the real platform
libraries on the device. The release `android/package.py` deliberately puts only
`meta.json`, `vulkan.radeon.so`, and `NOTICE.txt` in the archive.

The release ELF has a RUNPATH containing `$ORIGIN\\..\\..\\android_stub` and
DT_NEEDED entries for Android platform libraries such as `libhardware.so`,
`libnativewindow.so`, and `libsync.so`. The RUNPATH appears to be a build-tree
search-path remnant; the packaged archive does not contain those fake libraries, and
the `android_stub` README says real platform copies must be present at runtime. The
system linker namespace is expected to provide them, but the effective dependency
resolution in libadrenotools' private namespace remains to be verified on device. The
probe will report linker/load errors without treating the system-driver fallback as
RADV success.

### Shim versus libadrenotools

The existing libadrenotools custom-driver mechanism substitutes arbitrary
`vulkan.*.so` modules; its module name and directory are parameters. iDroid now packages
the Android module as `libvulkan.radeon.so`, selects it through the ordinary driver
selection interface, and checks that the actual physical device reports
`VK_DRIVER_ID_MESA_RADV` before accepting `vkCreateDevice`. The loader's startup log
reports the requested path and explicitly says identity is still pending. If the
custom module fails and libadrenotools falls back to Samsung's system module, the
identity check rejects that attempt and normal driver fallback can continue. Turnip,
PanVK, and system selection are retained; Auto remains system-first.

### Standalone executable

`gpu/tests/radv-probe.cpp` directly calls `adrenotools_open_libvulkan`, creates a Vulkan
instance, enumerates physical devices, and prints device name, vendor/device IDs,
Vulkan version, and driver ID/name. It exits successfully only if at least one device
reports `VK_DRIVER_ID_MESA_RADV`. `scripts/build-radv-probe.sh` links it against the
same pinned libadrenotools and linkernsbypass static libraries and NDK toolchain as the
shim.

Build prerequisites are the API 33+ NDK configured by `gpu/env.sh`, plus the pinned
libadrenotools build:

```sh
scripts/gpu-sources.sh libadrenotools
scripts/build-gpu.sh shim
scripts/build-radv-probe.sh
```

The experimental APK places the executable at `libradvprobe.so` beside the hooks and
renamed driver `libvulkan.radeon.so` in its extracted `nativeLibraryDir`. The Windows
PowerShell script installs that APK and runs the extracted executable through
`run-as dev.idroid.panel.radv`, in the package's app UID and private linker-hook
directory:

```powershell
.\scripts\test-radv-xclipse.ps1 -ArtifactDirectory C:\path\to\downloaded-artifacts
```

The target must be Android API 34 or later per RADV's package metadata. A zero exit
status and a `VK_DRIVER_ID_MESA_RADV` line establish that the Android HAL loader found
RADV and enumerated a device in a process running as the experimental app UID. The
script also checks the phone model/SoC, ABI, and API level, and saves stdout, stderr,
and filtered logcat to `radv-device-test.log`. It does not use `/data/local/tmp`, root,
or system/vendor partition changes. Probe success does not establish that
reims-vgpu/metal2vulkan can render correctly; that still requires device rendering tests.

## Experimental workflow and package

`.github/workflows/radv-xclipse.yml` is manual-only and never publishes a release. Its
Ubuntu jobs pin the v1.9.5 Android archive by SHA-256
`fb3e499f9f15ace690423a983f07cb40d7288384895f64a286ba75aed141f216`, build the
libadrenotools probe, and make the separately installable `iDroid RADV` APK. A macOS
Xcode job builds only the existing iOS/Metal bundle outputs required by the complete
iDroid APK. The experimental package ID is `dev.idroid.panel.radv`; provider authorities and
private preferences/data are separate from official iDroid. The launcher shortcut is
built with this package ID so it opens the installed Settings activity. Android's
normal `adb install -r` update retains app-private data, including downloaded images,
extracted guest filesystems, guest user data, and settings; the app's upgrade path does
not clear or reinstall those files.

The old workflow generated a new debug signing key on every run. Its successful APK
artifact (`iDroid-RADV-experimental`, Actions run `50513888539`) therefore cannot be
updated in place by a new build: the old private key was ephemeral and was not
retained. Do not try `adb install -r` with a differently signed APK, and do not
uninstall the app as a workaround; that would remove its private iOS data. A
certificate cannot be reconstructed from the APK. The updated workflow requires a
persistent JKS configured in repository Actions secrets. Create a dedicated key once
and back it up securely:

```powershell
keytool -genkeypair -v -keystore iDroid-RADV.jks -alias idroid-radv `
  -keyalg RSA -keysize 3072 -validity 10000
$bytes = [IO.File]::ReadAllBytes((Resolve-Path .\iDroid-RADV.jks))
[Convert]::ToBase64String($bytes) | Set-Clipboard
```

In `gemsmp8/iDroid` → Settings → Secrets and variables → Actions, add
`ANDROID_RADV_KEYSTORE` (base64 JKS), `ANDROID_RADV_KEYSTORE_PASSWORD`,
`ANDROID_RADV_KEY_ALIAS` (`idroid-radv`), and `ANDROID_RADV_KEY_PASSWORD`. Future
workflow artifacts will use that signer, and CI prints its certificate SHA-256
fingerprint. The signing key must match the installed APK exactly for `adb install -r`
to succeed. The currently installed ephemeral-signed APK is not updateable with a new
signer while preserving app data. Keep it installed until its original signing key is
recovered or its data is backed up and a migration plan is chosen.

On a Windows machine with ADB installed and USB debugging authorized, run:

```powershell
.\scripts\test-radv-xclipse.ps1 -ArtifactDirectory C:\path\to\downloaded-artifacts
```

Only install an update with `adb install -r iDroid-RADV.apk` after confirming its
signer fingerprint matches the installed package's signer. Do not uninstall or clear
app data while the app contains the only copy of the iOS guest data.

The experimental Settings screen includes **Run GPU diagnostic**. Its result and the
`IDROID_GPU_DIAG|` events distinguish the selected driver from the active Vulkan
driver. Active RADV requires successful Vulkan device creation and RADV's driver ID;
a Samsung device after a RADV request is shown as fallback with its reason. The
performance overlay likewise reports selected/active driver, physical-device name,
API version, and status. Diagnostic logging is enabled only in the experimental app.

## Observed release binary

The GitHub v1.9.5 Android asset is `radv-xclipse-27.0.0-devel-1fb017b.zip`; the
glibc and Wayland archives are different targets. Inspection found:

| File/property | Observation |
| --- | --- |
| `vulkan.radeon.so` | AArch64 ELF, Android API 34, NDK r29, SONAME `libvulkan_radeon.so` |
| Exports | `HMI`, `vk_icdGetInstanceProcAddr`, `vk_icdNegotiateLoaderICDInterfaceVersion`, `vk_icdGetPhysicalDeviceProcAddr` |
| Metadata | `minApi: 34`; Vulkan 1.4.368; Mesa 27.0.0-devel |
| Direct Android dependencies | `libhardware.so`, `liblog.so`, `libnativewindow.so`, `libsync.so` |

The release archive itself is not a directly runnable executable and cannot establish
device access or rendering compatibility. This project does not redistribute the
RADV archive.

## Device report and validation status

The developer reports successful on-device testing on a Samsung Galaxy S22
SM-S901B (Exynos 2200 / AMD Xclipse 920) running Android 16 and One UI 8. KernelSU
is installed on that test setup. With RADV Xclipse selected:

- The integrated Settings diagnostic reports `VK_DRIVER_ID_MESA_RADV`.
- The enumerated GPU is `AMD Radeon Graphics (RADV VANGOGHLITE)`.
- The reported Vulkan API version is `1.4.368`.
- The Performance overlay identifies RADV as the active driver.
- The iOS guest boots and displays graphics while RADV is active.
- The diagnostic runs inside iDroid; no separate diagnostic APK is required.

These are device observations reported by the developer, not results from the GitHub
runner. The successful [GitHub Actions run #5](https://github.com/gemsmp8/iDroid/actions/runs/50532385206)
builds the arm64-v8a experimental APK, runs the Android GPU driver policy test, checks
package identity and signing certificate, and uploads an artifact. CI does not test
Xclipse hardware.

The same device has shown up to approximately 80 FPS with Samsung's system Vulkan
driver and approximately 30–40 FPS with RADV Xclipse. These are preliminary user
observations, not controlled benchmarks; RADV currently appears slower. Frame pacing,
synchronization, thermals, and extended stability have not been comprehensively
profiled. Successful Vulkan initialization does not establish support for every
extension, feature, or iOS workload. No other device has been validated for this RADV
integration.

Next validation work is to profile real rendering and frame pacing, assess longer
sessions, exercise the driver's required extensions and features against actual iOS
workloads, and test additional hardware before making broader compatibility claims.

Sources inspected:

- RADV Xclipse tag v1.9.5, `build.sh`, `android/package.py`,
  `src/android_stub/README.md`, `src/android_stub/meson.build`,
  `src/vulkan/runtime/vk_android.c`, and `src/vulkan/vulkan-icd-android-symbols.txt`.
- libadrenotools pinned commit `8fae8ce254dfc1344527e05301e43f37dea2df80`,
  `src/driver.cpp`, `src/hook/hook_impl.cpp`, and `include/adrenotools/driver.h`.
- Android `frameworks/native/vulkan/libvulkan/driver.cpp` HAL loading implementation.
- iDroid `gpu/host/vulkan_shim.c`, `scripts/build-gpu.sh`,
  `app/src/dev/idroid/panel/Gpu.java`, and `tests/android/GpuDriverTest.java`.

## Performance investigation and measurements

### What source inspection establishes

`gpu/host/vulkan_shim.c` resolves the Vulkan loader and adapts calls, but it does not
call `vkQueueWaitIdle` or `vkDeviceWaitIdle` in the frame path. Command recording and
submission are performed inside the pinned `metal2vulkan` and `reims-vgpu` sources
named in `gpu/sources.lock`; they are not visible as individual submission calls in
`gpu/host/gpu-host.cpp`. The existing adapter in `gpu/host/vulkan_adapt.c` changes
selected compatibility behavior, so a software shim call count alone would not
describe the underlying device work.

Two checked-in patch cases can look like general queue drains but are narrower:

- The Adreno compute/BDA drain patch requests `vkQueueWaitIdle` only when
  `VK_DRIVER_ID_QUALCOMM_PROPRIETARY` is detected. It is not the RADV Xclipse path.
- The guarded unowned-texture setup submits an initialization upload and waits for
  that one queue operation to finish. It is not in the recurring frame loop.

No source evidence currently confirms a RADV-specific idle wait or identifies the
reason RADV is slower. Possible causes still need device traces: shader or pipeline
stalls, CPU submission work, GPU execution, display scheduling, memory traffic, and
driver-specific synchronization. Removing barriers or the guarded initialization
wait without measuring and proving the relevant ordering would risk corruption.

### Optional overlay measurements

The Performance overlay already reports guest frames delivered to the Android app per
sampling window. With the overlay visible, it now also reports the mean, population
standard deviation, and maximum interval between GPU frames accepted at the
app's display-link boundary. Collection is disabled when the overlay is hidden. These
intervals describe frame arrival cadence before SurfaceFlinger presentation; they do
not measure CPU rendering time, Vulkan call duration, GPU execution time, or actual
on-glass presentation latency.

The GPU host also has existing opt-in traces: `--trace-frames` timestamps display
request stages and `--trace-pipelines` logs pipeline creation. For a short capture, put
either option on its own line in the app-private `gpu-host.args` file beside the guest
root, then restart the GPU host. `--trace-frames` can help separate display-link stages;
`--trace-pipelines` logs pipeline creation and shader names. Both are log-heavy and
should be removed after a brief capture. `FrameHint` can log measured
swap-to-window-draw latency when Android's performance hint session is available.
Those values have distinct boundaries and should not be added together or called GPU
execution time. The overlay's interval statistics are the lightweight first pass.

The pinned `metal2vulkan` runtime also defines cumulative counters for queue-lock wait,
`vkQueueSubmit2` call duration, pipeline creation, and GPU timestamp spans. Its device
API exposes these to the runtime's Rust callers/tests, but the current Android GPU host
does not export them to the app overlay or a diagnostic log. Wiring those counters
through the host is a possible next step if device captures show frame-arrival timing
alone cannot distinguish CPU queue contention from GPU execution.

### Repeatable driver comparison

Compare Samsung system Vulkan and RADV on the same installed guest, panel resolution,
and active Android display mode. Switch the selected driver in iDroid Settings and
restart the GPU host/guest as requested; do not reinstall iOS or clear app data. Use
the same repeatable animation or application, allow each driver to warm shader and
pipeline caches, and record multiple windows after warm-up. Keep the display mode and
screen brightness fixed, alternate driver order between runs, and record ambient
conditions and device temperature. Repeat the test after the phone has cooled if
thermal throttling is observed. Include the active driver identity with every sample.

Record the overlay's delivered FPS and GPU arrival interval statistics alongside
SurfaceFlinger frame-latency data and the GPU host log. Compare only equivalent runs.
Frame arrival variability is useful for detecting uneven delivery, but a separate
presentation trace is needed to tell whether SurfaceFlinger put those frames on glass.
Do not infer GPU execution duration from CPU timestamps. This workflow has no cloud
access to the Galaxy S22, so no controlled before/after result or performance gain is
claimed. The user-reported ~80 FPS system-driver and ~30–40 FPS RADV figures remain
preliminary observations, not benchmark results.

The existing `gpu/perf/drag.sh` script reads Qualcomm KGSL clock/load nodes and is not
a valid Xclipse GPU-frequency monitor. Do not use its KGSL numbers for this Exynos
comparison. A future device-specific capture should first identify the Samsung Mali
or vendor GPU counter interface actually exposed on the test build.

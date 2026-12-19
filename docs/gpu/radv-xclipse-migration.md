# Preserve iDroid data across a RADV APK signing change

## What is recoverable

The successful earlier Actions artifact `iDroid-RADV-experimental` (run
`50513888539`, artifact `17320998116`) contains only `iDroid-RADV.apk` and its
`.sha256` file. It has no JKS/keystore. The corresponding workflow created a fresh
key on the runner; its temporary filesystem was discarded. The current workspace
contains no keystore either. A public certificate or APK can identify the old signer,
but cannot reconstruct its private key. Thus that APK cannot be updated in place by a
new signer.

Diagnostics are integrated into the existing experimental app's Settings screen and
Performance overlay. The experimental workflow produces one installable app APK;
its other probe/driver artifact is a native test payload, not a second Android app.
Guest files are stored under the app's private `filesDir` (the phone's `files/root`
and `files/firmware` trees). The inspected app code does not put guest data in
external app storage.

## Phase A: read-only backup before any migration

This procedure is prepared only; it has not been run on the phone and changes
nothing there. Use PowerShell 7, an authorized ADB connection, and KernelSU root.
Close iDroid and shut the iOS guest down normally first. Keep the phone unlocked so
credential-encrypted app data is accessible. Have free PC disk space at least as large
as the app data directory; the archive is uncompressed and can be large.

Run the backup script. It only reads app data and installed APKs, streaming tar output
to the PC. It does not force-stop, uninstall, clear, or write to the app/device.
It refuses to proceed unless it finds the installed guest's launchd and firmware
directory in the expected app-private paths, and it verifies the archive can be listed
and contains those paths.

```powershell
adb devices -l
.\scripts\backup-radv-app.ps1 `
  -Serial "YOUR_DEVICE_SERIAL" `
  -ArtifactDirectory C:\iDroid-RADV-backup `
  -GuestStopped
```

The script saves full credential-encrypted data, device-encrypted data if present,
all installed APK splits, their original device paths, and SHA-256 checksums. Retain
the backup on the PC and a second offline disk. Check `SHA256SUMS` and do not proceed
if either archive validation or the presence of `files/root/sbin/launchd` and
`files/firmware` failed. Use `apksigner verify --print-certs` on the saved original
`base.apk` and compare its signer SHA-256 to the new workflow artifact's
`iDroid-RADV-certificate.txt`.

## Phase B: choose the update path

If the signer SHA-256 values match, use Android's regular package update; app data is
retained by Package Manager:

```powershell
adb -s "YOUR_DEVICE_SERIAL" install -r .\iDroid-RADV.apk
```

Do not use this command if the signer fingerprints differ. Android will reject the
APK (`INSTALL_FAILED_UPDATE_INCOMPATIBLE`). The previous random key is not available,
so this is the expected outcome for a build signed with the new persistent key.

## Phase C: one-time root-assisted migration if signers differ

This is a user-run recovery plan, not an action performed during preparation. It
requires the verified backup from Phase A and enough free device storage for the
restored app data. Keep the phone on the same Android user and device. Do not start
iDroid or boot iOS between installation and restoring the data.

1. Verify the backup checksums again on the PC and inspect the archive listing for
   `files/root/sbin/launchd` and `files/firmware`.
2. Save the original APKs and signer fingerprint. Preserve the backup separately
   from the phone.
3. Only after the backup is verified, remove the old package and install the new APK.
   This is the one step that Package Manager cannot perform in place when the signer
   differs. Uninstall deletes the phone's original app data, which is why the verified
   backup is mandatory.
   The commands are:

   ```powershell
   adb -s "YOUR_DEVICE_SERIAL" uninstall dev.idroid.panel.radv
   adb -s "YOUR_DEVICE_SERIAL" install .\iDroid-RADV.apk
   ```

4. Before launching the new app, run the restore script first without `-Apply`; it
   rechecks the local archive hashes and guest paths. Then restore as root to the same
   `/data/user/0/dev.idroid.panel.radv` and (if archived)
   `/data/user_de/0/dev.idroid.panel.radv` locations. Set every restored path's owner
   to the new package UID/GID (read from the newly created data directory), then run
   `restorecon -RF` on both directories. Never restore the old numeric UID blindly;
   Android may assign a different UID after reinstall.

   ```powershell
   .\scripts\restore-radv-app.ps1 `
     -Serial "YOUR_DEVICE_SERIAL" `
     -BackupDirectory C:\iDroid-RADV-backup
   .\scripts\restore-radv-app.ps1 `
     -Serial "YOUR_DEVICE_SERIAL" `
     -BackupDirectory C:\iDroid-RADV-backup `
     -Apply
   ```
5. Verify the restored `files/root/sbin/launchd` and `files/firmware` paths before
   opening iDroid. Launch Settings first and confirm the existing guest is detected.
   Do not select any download/install action. If firmware is reported missing, stop;
   do not download again. Restore from the verified archive and investigate first.
6. Keep the original APK and backup until iDroid has started the existing guest and
   the guest filesystem/user data have been checked.

The root-assisted restore path has not been exercised on an SM-S901B, and must be
tested against a copied archive before relying on it as the sole recovery path. No
uninstall, package install, restore, or other phone command was run in this work.

## Permanent signing and workflow

The updated `.github/workflows/radv-xclipse.yml` uses a fixed keystore supplied by
these repository Actions secrets: `ANDROID_RADV_KEYSTORE` (base64 JKS),
`ANDROID_RADV_KEYSTORE_PASSWORD`, `ANDROID_RADV_KEY_ALIAS`, and
`ANDROID_RADV_KEY_PASSWORD`. The workflow fails before the APK build if any are
missing. It reports package ID, version code, and certificate fingerprint and
uploads one `iDroid-RADV.apk` artifact. It is manual-only and does not publish a
release. Since GitHub secrets are write-only, retain a secure, offline backup of the
JKS and passwords; losing them makes future update-compatible builds impossible.

The authenticated GitHub Actions settings page is currently signed out in the
available cloud browser. Secret setup and dispatch cannot be completed until the
repository owner signs in there; credentials must not be sent in chat. After signing
in, add the four secrets above, then manually run **Experimental RADV Xclipse** on
`feature/radv-xclipse-exynos2200`. The workflow's APK job builds the main app package
with the Settings diagnostics already included; it does not install or download iOS.

# Preserve iDroid data across a RADV APK signing change

## What is recoverable

The earlier experimental workflow generated a fresh signing key on its runner and
did not retain that key in the artifact. Its runner filesystem was discarded. A public
certificate or APK can identify the old signer, but cannot reconstruct its private
key. That original APK cannot be updated in place by a new signer. The current
experimental builds use a separate persistent signing key stored in GitHub Actions
secrets; never commit or publish that key or its passwords.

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
APK (`INSTALL_FAILED_UPDATE_INCOMPATIBLE`). The original temporary key is not
available, so the first APK signed with the persistent key cannot update an app
installed from the old experimental APK. The current release signer fingerprint is
`36938a6ac5f402f31fd03c6f1e8e4c15d7b88594761ebae04c7cad86fff31565`; compare it with
the installed app before considering any update. Builds signed with the same
persistent key can use ordinary in-place updates, provided the package ID remains
unchanged.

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

The manual-only `.github/workflows/radv-xclipse.yml` uses the repository's persistent
Actions signing secrets and checks the APK certificate against the configured
keystore. Successful
[workflow run #5](https://github.com/gemsmp8/iDroid/actions/runs/50532385206) built
package `dev.idroid.panel.radv`, version code `1296`, and uploaded the
`iDroid-RADV-experimental` artifact. When published, the tagged prerelease will appear
on the [repository Releases page](https://github.com/gemsmp8/iDroid/releases). The
APK contains the integrated Settings diagnostic; the workflow neither installs iOS
nor downloads guest firmware on a phone.

GitHub Actions secret values are write-only. Keep an authorized offline backup of the
persistent keystore and its passwords; losing them prevents future signer-compatible
updates. Never put signing credentials in the repository or release assets.

The root-assisted restore procedure above is a prepared recovery plan only. It has not
been exercised on an SM-S901B, and must not be treated as guaranteed safe. Preserve
the old app and its private guest data unless a backup has been independently
verified and you accept the migration risk.

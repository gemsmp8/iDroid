param(
    [Parameter(Mandatory = $true)]
    [string]$BackupDirectory,
    [Parameter(Mandatory = $true)]
    [string]$Serial,
    [switch]$Apply
)

# Root-assisted restore after the new APK has been installed under the same package ID.
# This script never uninstalls, clears data, launches iDroid, or downloads guest files.
$ErrorActionPreference = 'Stop'
$Package = 'dev.idroid.panel.radv'
$backup = [IO.Path]::GetFullPath($BackupDirectory)
$checksums = Join-Path $backup 'SHA256SUMS'
$ce = Join-Path $backup "$Package-credential-encrypted.tar"
if (-not (Test-Path -LiteralPath $checksums -PathType Leaf) -or
    -not (Test-Path -LiteralPath $ce -PathType Leaf)) {
    throw 'Missing verified credential-encrypted backup and SHA256SUMS.'
}

function Test-BackupArchive {
    param([string]$Path, [string[]]$RequiredEntries)
    $leaf = Split-Path -Leaf $Path
    $record = Get-Content -LiteralPath $checksums | Where-Object { $_ -match "\s+$([regex]::Escape($leaf))$" } | Select-Object -First 1
    if (-not $record) { throw "No saved SHA-256 entry for $leaf." }
    $expected = ($record -split '\s+')[0].ToLowerInvariant()
    $actual = (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()
    if ($actual -ne $expected) { throw "Backup checksum mismatch for $leaf." }
    $entries = & tar.exe -tf $Path
    if ($LASTEXITCODE -ne 0) { throw "Cannot verify tar archive $leaf." }
    foreach ($required in $RequiredEntries) {
        if (-not ($entries | Where-Object { $_ -match $required })) {
            throw "Backup archive $leaf is missing required path pattern $required."
        }
    }
}

Test-BackupArchive $ce @('(^|/)files/root/sbin/launchd$', '(^|/)files/firmware(/|$)')
$de = Join-Path $backup "$Package-device-encrypted.tar"
if (Test-Path -LiteralPath $de -PathType Leaf) { Test-BackupArchive $de @() }

$adbCommand = Get-Command adb.exe -ErrorAction SilentlyContinue
if (-not $adbCommand) { $adbCommand = Get-Command adb -ErrorAction Stop }
$adb = $adbCommand.Source
function Invoke-AdbText {
    param([string[]]$Arguments)
    $start = [Diagnostics.ProcessStartInfo]::new()
    $start.FileName = $adb
    $start.UseShellExecute = $false
    $start.RedirectStandardOutput = $true
    $start.RedirectStandardError = $true
    foreach ($argument in $Arguments) { $start.ArgumentList.Add($argument) }
    $process = [Diagnostics.Process]::new()
    $process.StartInfo = $start
    [void]$process.Start()
    $stdoutTask = $process.StandardOutput.ReadToEndAsync()
    $stderrTask = $process.StandardError.ReadToEndAsync()
    $process.WaitForExit()
    $stdout, $stderr = $stdoutTask.Result, $stderrTask.Result
    if ($process.ExitCode -ne 0) { throw "adb failed ($($process.ExitCode)): $stderr`n$stdout" }
    return $stdout.Trim()
}

function Restore-Archive {
    param([string]$Archive, [string]$Destination)
    $command = 'set -e; test -d "__DEST__"; uid=$(stat -c %u "__DEST__"); gid=$(stat -c %g "__DEST__"); tar -xpf - -C "__DEST__"; chown -R "$uid:$gid" "__DEST__"; restorecon -RF "__DEST__"'.Replace('__DEST__', $Destination)
    $start = [Diagnostics.ProcessStartInfo]::new()
    $start.FileName = $adb
    $start.UseShellExecute = $false
    $start.RedirectStandardInput = $true
    $start.RedirectStandardOutput = $true
    $start.RedirectStandardError = $true
    foreach ($argument in @('-s', $Serial, 'exec-in', 'su', '-c', $command)) { $start.ArgumentList.Add($argument) }
    $process = [Diagnostics.Process]::new()
    $process.StartInfo = $start
    [void]$process.Start()
    $stdoutTask = $process.StandardOutput.ReadToEndAsync()
    $stderrTask = $process.StandardError.ReadToEndAsync()
    $stream = [IO.File]::OpenRead($Archive)
    try { $stream.CopyTo($process.StandardInput.BaseStream) }
    finally {
        $stream.Dispose()
        $process.StandardInput.Close()
    }
    $process.WaitForExit()
    $stdout, $stderr = $stdoutTask.Result, $stderrTask.Result
    if ($process.ExitCode -ne 0) {
        throw "Root restore failed for $(Split-Path -Leaf $Archive) ($($process.ExitCode)): $stderr`n$stdout"
    }
}

if (-not $Apply) {
    Write-Host 'Backup checksums and guest paths are valid.'
    Write-Host "Dry run: would stream the backup to /data/user/0/$Package and restore ownership/SELinux labels."
    Write-Host 'After verifying the new APK is installed and iDroid has not been opened, rerun with -Apply to restore.'
    exit 0
}

$packageCheck = Invoke-AdbText @('-s', $Serial, 'shell', 'pm', 'list', 'packages', '--user', '0', $Package)
if ($packageCheck -notmatch "(?m)^package:$([regex]::Escape($Package))$") {
    throw "Install the intended APK with package $Package first; no restore was started."
}
$running = Invoke-AdbText @('-s', $Serial, 'shell', 'pidof', $Package)
if ($running) { throw 'iDroid is running. Stop here; do not restore into active app data.' }

Restore-Archive $ce "/data/user/0/$Package"
if (Test-Path -LiteralPath $de -PathType Leaf) {
    Restore-Archive $de "/data/user_de/0/$Package"
}
$verify = "test -s /data/user/0/$Package/files/root/sbin/launchd && test -d /data/user/0/$Package/files/firmware"
Invoke-AdbText @('-s', $Serial, 'shell', 'su', '-c', $verify) | Out-Null
Write-Host 'Restored guest files verified. Do not select any download/install action; check that Settings detects the existing guest.'

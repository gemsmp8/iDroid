param(
    [Parameter(Mandatory = $true)]
    [string]$ArtifactDirectory,
    [Parameter(Mandatory = $true)]
    [string]$Serial,
    [switch]$GuestStopped
)

# Read-only backup of the experimental app's private data. Requires PowerShell 7 and
# an authorized ADB connection plus KernelSU root. This script never stops the app,
# uninstalls it, or writes to the device.
$ErrorActionPreference = 'Stop'
$Package = 'dev.idroid.panel.radv'
if (-not $GuestStopped) {
    throw 'Exit iDroid and shut down the iOS guest cleanly, then rerun with -GuestStopped.'
}

$adbCommand = Get-Command adb.exe -ErrorAction SilentlyContinue
if (-not $adbCommand) { $adbCommand = Get-Command adb -ErrorAction Stop }
$adb = $adbCommand.Source
$output = [IO.Path]::GetFullPath($ArtifactDirectory)
[IO.Directory]::CreateDirectory($output) | Out-Null

function New-AdbProcess {
    param([string[]]$Arguments, [switch]$RedirectInput)
    $start = [Diagnostics.ProcessStartInfo]::new()
    $start.FileName = $adb
    $start.UseShellExecute = $false
    $start.RedirectStandardOutput = $true
    $start.RedirectStandardError = $true
    $start.RedirectStandardInput = [bool]$RedirectInput
    foreach ($argument in $Arguments) { $start.ArgumentList.Add($argument) }
    $process = [Diagnostics.Process]::new()
    $process.StartInfo = $start
    return $process
}

function Invoke-AdbText {
    param([string[]]$Arguments)
    $process = New-AdbProcess $Arguments
    [void]$process.Start()
    $stdoutTask = $process.StandardOutput.ReadToEndAsync()
    $stderrTask = $process.StandardError.ReadToEndAsync()
    $process.WaitForExit()
    $stdout, $stderr = $stdoutTask.Result, $stderrTask.Result
    if ($process.ExitCode -ne 0) {
        throw "adb $($Arguments -join ' ') failed ($($process.ExitCode)): $stderr`n$stdout"
    }
    return $stdout.Trim()
}

function Invoke-AdbRawToFile {
    param([string[]]$Arguments, [string]$Path)
    $process = New-AdbProcess $Arguments
    [void]$process.Start()
    $stderrTask = $process.StandardError.ReadToEndAsync()
    $file = [IO.File]::Open($Path, [IO.FileMode]::CreateNew, [IO.FileAccess]::Write, [IO.FileShare]::None)
    try { $process.StandardOutput.BaseStream.CopyTo($file) }
    finally { $file.Dispose() }
    $process.WaitForExit()
    $stderr = $stderrTask.Result
    if ($process.ExitCode -ne 0) {
        Remove-Item -LiteralPath $Path -Force -ErrorAction SilentlyContinue
        throw "adb raw export failed ($($process.ExitCode)): $stderr"
    }
}

$packageList = Invoke-AdbText @('-s', $Serial, 'shell', 'pm', 'list', 'packages', '--user', '0', $Package)
if ($packageList -notmatch "(?m)^package:$([regex]::Escape($Package))$") {
    throw "Package $Package is not installed for Android user 0. No device files were changed."
}
$rootCheck = "test -s /data/user/0/$Package/files/root/sbin/launchd && test -d /data/user/0/$Package/files/firmware && test -d /data/user/0/$Package"
Invoke-AdbText @('-s', $Serial, 'shell', 'su', '-c', $rootCheck) | Out-Null

$pmPaths = Invoke-AdbText @('-s', $Serial, 'shell', 'pm', 'path', '--user', '0', $Package)
$apkPaths = @($pmPaths -split "`r?`n" | ForEach-Object {
    if ($_ -match '^package:(.+)$') { $Matches[1] }
} | Where-Object { $_ })
if ($apkPaths.Count -eq 0) { throw 'Package Manager returned no installed APK paths.' }

$apkDirectory = Join-Path $output 'installed-apks'
[IO.Directory]::CreateDirectory($apkDirectory) | Out-Null
for ($i = 0; $i -lt $apkPaths.Count; $i++) {
    $name = [IO.Path]::GetFileName($apkPaths[$i])
    $destination = Join-Path $apkDirectory ('{0:D2}-{1}' -f $i, $name)
    Invoke-AdbText @('-s', $Serial, 'pull', $apkPaths[$i], $destination) | Out-Host
    if (-not (Test-Path -LiteralPath $destination -PathType Leaf) -or (Get-Item $destination).Length -eq 0) {
        throw "Installed APK backup failed: $destination"
    }
}
$apkPaths | Set-Content -LiteralPath (Join-Path $output 'installed-apk-device-paths.txt') -Encoding utf8

foreach ($area in @(@{Name='credential-encrypted'; Path="/data/user/0/$Package"},
                    @{Name='device-encrypted'; Path="/data/user_de/0/$Package"})) {
    $exists = Invoke-AdbText @('-s', $Serial, 'shell', 'su', '-c', "test -d '$($area.Path)' && echo present || echo absent")
    if ($exists -eq 'absent') { continue }
    $archive = Join-Path $output "$Package-$($area.Name).tar"
    $tarCommand = "tar -cpf - -C '$($area.Path)' ."
    Invoke-AdbRawToFile @('-s', $Serial, 'exec-out', 'su', '-c', $tarCommand) $archive
    if ((Get-Item -LiteralPath $archive).Length -eq 0) { throw "Empty data backup: $archive" }
    $listing = & tar.exe -tf $archive
    if ($LASTEXITCODE -ne 0 -or $listing.Count -eq 0) { throw "Archive verification failed: $archive" }
    if ($area.Name -eq 'credential-encrypted') {
        if (-not ($listing | Where-Object { $_ -match '(^|/)files/root/sbin/launchd$' })) {
            throw 'Backup archive does not contain files/root/sbin/launchd; do not migrate.'
        }
        if (-not ($listing | Where-Object { $_ -match '(^|/)files/firmware(/|$)' })) {
            throw 'Backup archive does not contain files/firmware; do not migrate.'
        }
    }
    $digest = (Get-FileHash -LiteralPath $archive -Algorithm SHA256).Hash.ToLowerInvariant()
    "$digest  $(Split-Path -Leaf $archive)" | Add-Content -LiteralPath (Join-Path $output 'SHA256SUMS') -Encoding ascii
    Write-Host "Verified $($area.Name) archive: $archive ($($listing.Count) entries; SHA-256 $digest)"
}

Write-Host "Read-only backup complete at $output"
Write-Host 'No application data was deleted, changed, or restored. Compare the old and new APK signer fingerprints before choosing update or migration.'

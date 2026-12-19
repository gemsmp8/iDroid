param(
    [Parameter(Mandatory = $true)]
    [string]$ArtifactDirectory,
    [string]$Serial
)

$ErrorActionPreference = 'Stop'
$Package = 'dev.idroid.panel.radv'
$DriverArchive = 'radv-xclipse-27.0.0-devel-1fb017b.zip'
$DriverSha256 = 'fb3e499f9f15ace690423a983f07cb40d7288384895f64a286ba75aed141f216'

function Invoke-Adb {
    param([string[]]$Arguments)
    $adb = (Get-Command adb.exe -ErrorAction SilentlyContinue)
    if (-not $adb) { $adb = (Get-Command adb -ErrorAction Stop) }
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $adb.Source
    $psi.UseShellExecute = $false
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.Arguments = (($Arguments | ForEach-Object {
        '"' + ($_ -replace '"', '\"') + '"'
    }) -join ' ')
    $process = New-Object System.Diagnostics.Process
    $process.StartInfo = $psi
    [void]$process.Start()
    $stdoutTask = $process.StandardOutput.ReadToEndAsync()
    $stderrTask = $process.StandardError.ReadToEndAsync()
    $process.WaitForExit()
    $stdout = $stdoutTask.Result
    $stderr = $stderrTask.Result
    if ($process.ExitCode -ne 0) {
        throw "adb $($Arguments -join ' ') failed ($($process.ExitCode)): $stderr`n$stdout"
    }
    return $stdout.TrimEnd()
}

$apk = Join-Path $ArtifactDirectory 'iDroid-RADV.apk'
$zip = Join-Path $ArtifactDirectory $DriverArchive
$probe = Join-Path $ArtifactDirectory 'radv-probe'
foreach ($file in @($apk, $zip, $probe)) {
    if (-not (Test-Path -LiteralPath $file -PathType Leaf)) {
        throw "Missing workflow artifact: $file"
    }
}
$actualHash = (Get-FileHash -LiteralPath $zip -Algorithm SHA256).Hash.ToLowerInvariant()
if ($actualHash -ne $DriverSha256) {
    throw "RADV release SHA-256 mismatch: expected $DriverSha256, got $actualHash"
}

$devices = Invoke-Adb @('devices', '-l')
$online = @($devices -split "`r?`n" | Where-Object { $_ -match '^\S+\s+device\b' })
if (-not $Serial) {
    if ($online.Count -ne 1) {
        throw "Connect one Android device or pass -Serial. Online devices: $($online -join '; ')"
    }
    $Serial = ($online[0] -split '\s+')[0]
}
if (-not ($online | Where-Object { $_ -match ('^' + [regex]::Escape($Serial) + '\s+device\b') })) {
    throw "ADB device $Serial is not online. Run 'adb devices -l' and authorize USB debugging."
}

$model = Invoke-Adb @('-s', $Serial, 'shell', 'getprop', 'ro.product.model')
$device = Invoke-Adb @('-s', $Serial, 'shell', 'getprop', 'ro.product.device')
$soc = Invoke-Adb @('-s', $Serial, 'shell', 'getprop', 'ro.soc.model')
$abi = Invoke-Adb @('-s', $Serial, 'shell', 'getprop', 'ro.product.cpu.abi')
$api = [int](Invoke-Adb @('-s', $Serial, 'shell', 'getprop', 'ro.build.version.sdk'))
if ($model -notmatch 'SM-S901B' -and $device -notmatch '^r0s$') {
    throw "Expected Galaxy S22 Exynos (SM-S901B/r0s); found model=$model device=$device soc=$soc"
}
if ($abi -ne 'arm64-v8a' -or $api -lt 34) {
    throw "RADV needs arm64-v8a and Android API 34+; found abi=$abi API=$api"
}
if ($soc -and $soc -notmatch '2200|S5E9925') {
    throw "Expected Exynos 2200 (S5E9925); found SoC property '$soc'"
}
Write-Host "Device: $model ($device), SoC=$soc, API=$api, ABI=$abi"

# The APK extracts both the probe executable and RADV into its private nativeLibraryDir.
# run-as executes the probe as that package's UID; no /data/local/tmp path, root, or
# system/vendor partition change is used. libadrenotools creates the driver's private linker
# namespace from this exact directory.
Invoke-Adb @('-s', $Serial, 'install', '-r', $apk) | Write-Host
$dump = Invoke-Adb @('-s', $Serial, 'shell', 'dumpsys', 'package', $Package)
$match = [regex]::Match($dump, 'nativeLibraryDir=([^\s]+)')
if (-not $match.Success) { throw "Could not find nativeLibraryDir for $Package in dumpsys package" }
$libDir = $match.Groups[1].Value.TrimEnd('/')
$probeOnDevice = "$libDir/libradvprobe.so"
Invoke-Adb @('-s', $Serial, 'shell', 'run-as', $Package, 'sh', '-c',
    "test -x '$probeOnDevice' && test -r '$libDir/libvulkan.radeon.so' && test -r '$libDir/libmain_hook.so'") | Out-Null

# Run the installed copy from nativeLibraryDir, where Android extracted it as executable
# package code. The standalone radv-probe file beside the APK is retained as a separate artifact;
# this run deliberately uses the APK copy so it shares the tested package UID and library dir.
$probeResult = ''
$probeError = ''
$runArgs = @('-s', $Serial, 'shell', 'run-as', $Package, $probeOnDevice,
    "$libDir/", "$libDir/", 'libvulkan.radeon.so')
$adb = (Get-Command adb.exe -ErrorAction SilentlyContinue)
if (-not $adb) { $adb = (Get-Command adb -ErrorAction Stop) }
$psi = New-Object System.Diagnostics.ProcessStartInfo
$psi.FileName = $adb.Source
$psi.UseShellExecute = $false
$psi.RedirectStandardOutput = $true
$psi.RedirectStandardError = $true
$psi.Arguments = (($runArgs | ForEach-Object { '"' + ($_ -replace '"', '\"') + '"' }) -join ' ')
$process = New-Object System.Diagnostics.Process
$process.StartInfo = $psi
[void]$process.Start()
$stdoutTask = $process.StandardOutput.ReadToEndAsync()
$stderrTask = $process.StandardError.ReadToEndAsync()
$process.WaitForExit()
$probeResult = $stdoutTask.Result
$probeError = $stderrTask.Result
$probeExit = $process.ExitCode

$logcat = Invoke-Adb @('-s', $Serial, 'logcat', '-d', '-s',
    'iDroidRADVProbe:I', 'hook_impl:I', 'linker:E', 'Vulkan:I',
    'RADV_BUILD:I', 'RADV_ARM:I', '*:S')
$logPath = Join-Path $ArtifactDirectory 'radv-device-test.log'
@(
    "Device: $model ($device), SoC=$soc, API=$api, ABI=$abi"
    "Probe exit code: $probeExit"
    '--- stdout ---'
    $probeResult
    '--- stderr ---'
    $probeError
    '--- logcat ---'
    $logcat
) | Set-Content -LiteralPath $logPath -Encoding UTF8
Write-Host "Probe stdout:`n$probeResult"
Write-Host "Probe stderr:`n$probeError"
Write-Host "Relevant logcat:`n$logcat"
Write-Host "Saved device log: $logPath"

if ($probeExit -eq 0 -and ($probeResult + $probeError + $logcat) -match
    'RADV identified by VK_DRIVER_ID_MESA_RADV') {
    Write-Host 'RADV LOAD VERIFIED: physical-device enumeration reported VK_DRIVER_ID_MESA_RADV.' -ForegroundColor Green
    exit 0
}
Write-Error 'RADV LOAD FAILED OR FELL BACK: no successful VK_DRIVER_ID_MESA_RADV verification was recorded.'
exit 1

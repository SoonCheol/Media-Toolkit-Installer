# Real runtime and installation smoke test. Restricted to disposable GitHub Windows runners.
$ErrorActionPreference = 'Stop'
if ($env:GITHUB_ACTIONS -ne 'true' -or $env:RUNNER_OS -ne 'Windows') { throw 'Run this script only in disposable Windows CI.' }
$root = Split-Path -Parent $PSScriptRoot
$installer = Join-Path $root 'Install.ps1'
$local = [Environment]::GetFolderPath('LocalApplicationData')
$destination = Join-Path $local 'MediaToolkit'
if (Test-Path -LiteralPath $destination) { throw 'Expected a clean runner; existing installation will not be touched.' }
function Assert($Condition, [string]$Message) { if (!$Condition) { throw $Message } }
function Run-Installer([string[]]$Options) {
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $installer @Options
    if ($LASTEXITCODE -ne 0) { throw "Installer exited $LASTEXITCODE" }
}
Run-Installer @('-ValidateOnly')
Assert (!(Test-Path -LiteralPath $destination)) 'ValidateOnly changed destination'
Write-Host 'PASS: real staging validation without installation'
Run-Installer @('-NoBrowserLaunch')
foreach ($doc in 'README.md','설치-안내.md') {
    $file = Join-Path $destination $doc
    Assert (Test-Path -LiteralPath $file -PathType Leaf) 'Installed help document missing'
    Assert ((Get-Content -LiteralPath $file -Raw -Encoding UTF8).Contains('%LOCALAPPDATA%\MediaToolkit')) 'Installed help missing common path'
}
$bin = Join-Path $destination 'runtime\bin'
foreach ($name in 'ffmpeg.exe','ffprobe.exe','yt-dlp.exe','deno.exe') {
    Assert (Test-Path -LiteralPath (Join-Path $bin $name) -PathType Leaf) "Missing shared runtime $name"
}
Assert (@(Get-ChildItem -LiteralPath $bin -Filter '*.dll' -File).Count -gt 0) 'Shared DLLs not copied'
foreach ($feature in 'music','video') {
    $hostDir = Join-Path $destination "hosts\$feature"
    Assert (!(Test-Path -LiteralPath (Join-Path $hostDir 'ffmpeg.exe'))) 'Legacy duplicate remains'
    Assert (!(Test-Path -LiteralPath (Join-Path $hostDir 'yt-dlp.exe'))) 'Legacy duplicate remains'
    $name = "com.media_toolkit.$feature"
    $manifestPath = Join-Path $hostDir 'native-host.json'
    $manifest = Get-Content -LiteralPath $manifestPath -Raw | ConvertFrom-Json
    Assert ($manifest.name -eq $name) 'Native host name changed'
    Assert ($manifest.path -eq (Join-Path $hostDir 'launch.cmd')) 'Launcher path invalid'
    Assert ($manifest.type -eq 'stdio') 'Wrong manifest type'
    $id = (Get-Content -LiteralPath (Join-Path $root 'app\extension-id.txt') -Raw).Trim()
    Assert ($manifest.allowed_origins.Count -eq 1 -and $manifest.allowed_origins[0] -eq "chrome-extension://$id/") 'Extension origin changed'
    $registered = 0
    foreach ($registry in 'Software\Google\Chrome\NativeMessagingHosts','Software\Naver\Naver Whale\NativeMessagingHosts','Software\Microsoft\Edge\NativeMessagingHosts') {
        $key = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey("$registry\$name")
        if ($key) {
            try {
                Assert ($key.GetValue('') -eq $manifestPath) 'Native host registration path invalid'
                $registered++
            } finally { $key.Dispose() }
        }
    }
    Assert ($registered -gt 0) 'Native host not registered'
}
$fixture = Join-Path $env:RUNNER_TEMP 'media-toolkit-probe.wav'
& (Join-Path $bin 'ffmpeg.exe') -hide_banner -loglevel error -y -f lavfi -i sine=frequency=440:duration=1 $fixture
if ($LASTEXITCODE -ne 0) { throw 'FFmpeg fixture generation failed' }
$codec = & (Join-Path $bin 'ffprobe.exe') -v error -select_streams a:0 -show_entries stream=codec_name -of default=noprint_wrappers=1:nokey=1 $fixture
Assert ($LASTEXITCODE -eq 0 -and $codec -eq 'pcm_s16le') 'FFprobe fixture verification failed'
Write-Host 'PASS: real shared runtime, DLLs, encode/probe, registry and manifests'
$python = $env:MT_PYTHON
Assert (Test-Path -LiteralPath $python -PathType Leaf) 'Python path missing'
& $python (Join-Path $PSScriptRoot 'check_installed_hosts.py') $destination
if ($LASTEXITCODE -ne 0) { throw 'Native messaging launcher smoke test failed' }
$marker = Join-Path $destination 'test-old-install.txt'
[IO.File]::WriteAllText($marker,'preserve me')
Run-Installer @('-ValidateOnly')
Assert ([IO.File]::ReadAllText($marker) -eq 'preserve me') 'Validation modified prior installation'
Run-Installer @('-NoBrowserLaunch')
$backups = @(Get-ChildItem -LiteralPath $local -Directory -Filter 'MediaToolkit.backup.*')
Assert (@($backups | Where-Object { Test-Path -LiteralPath (Join-Path $_.FullName 'test-old-install.txt') }).Count -eq 1) 'Previous installation not preserved'
Assert (!(Test-Path -LiteralPath $marker)) 'Old-only file remained in new installation'
Write-Host 'PASS: real update and prior installation backup'
# Registry rollback helpers are tested with an isolated key, not a browser key.
$tokens = $null; $errors = $null
$ast = [System.Management.Automation.Language.Parser]::ParseFile($installer,[ref]$tokens,[ref]$errors)
if ($errors.Count) { throw ($errors | Out-String) }
foreach ($fn in $ast.FindAll({param($node) $node -is [System.Management.Automation.Language.FunctionDefinitionAst]},$false)) { . ([scriptblock]::Create($fn.Extent.Text)) }
$testKey = 'Software\MediaToolkitTests-' + [Guid]::NewGuid().ToString('N')
try {
    $key = [Microsoft.Win32.Registry]::CurrentUser.CreateSubKey($testKey)
    try {
        $key.SetValue('', '%TEMP%\original', [Microsoft.Win32.RegistryValueKind]::ExpandString)
        $key.SetValue('Other','keep')
    } finally { $key.Dispose() }
    $snapshot = Read-Registration $testKey
    $key = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey($testKey,$true)
    try { $key.SetValue('','changed') } finally { $key.Dispose() }
    Restore-Registration $snapshot
    $key = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey($testKey)
    try {
        Assert ($key.GetValueKind('') -eq [Microsoft.Win32.RegistryValueKind]::ExpandString) 'Registry kind not restored'
        Assert ($key.GetValue('', $null, [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames) -eq '%TEMP%\original') 'Registry value not restored'
        Assert ($key.GetValue('Other') -eq 'keep') 'Unrelated registry value changed'
    } finally { $key.Dispose() }
    Write-Host 'PASS: real registry snapshot and restore'
} finally { [Microsoft.Win32.Registry]::CurrentUser.DeleteSubKeyTree($testKey,$false) }

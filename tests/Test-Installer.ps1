# Windows PowerShell 5.1 / PowerShell 7. No browser or registry changes.
$ErrorActionPreference = 'Stop'
$installer = Join-Path (Split-Path -Parent $PSScriptRoot) 'Install.ps1'
$tokens = $null
$errors = $null
$ast = [System.Management.Automation.Language.Parser]::ParseFile($installer, [ref]$tokens, [ref]$errors)
if ($errors.Count) { throw ($errors | Out-String) }
$functions = $ast.FindAll({ param($node) $node -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $false)
foreach ($fn in $functions) { . ([scriptblock]::Create($fn.Extent.Text)) }
function Assert($Condition, [string]$Message) { if (!$Condition) { throw $Message } }
$root = Join-Path ([IO.Path]::GetTempPath()) ("MediaToolkitTest-" + [Guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $root | Out-Null
try {
    $old = Join-Path $root 'installed'
    $stage = Join-Path $root 'stage'
    $backup = Join-Path $root 'backup'
    New-Item -ItemType Directory -Path $old,$stage | Out-Null
    [IO.File]::WriteAllText((Join-Path $old 'old.txt'),'old')
    [IO.File]::WriteAllText((Join-Path $stage 'new.txt'),'new')
    $state = @{ Registered=$false; Restored=$false }
    $failed = $false
    try {
        Commit-Installation $stage $old $backup { $state.Registered=$true; throw 'simulated registration failure' } { $state.Restored=$true }
    } catch { $failed = $true }
    Assert $failed 'Expected registration failure'
    Assert $state.Registered 'Registration callback not called'
    Assert $state.Restored 'Restore callback not called'
    Assert (Test-Path -LiteralPath (Join-Path $old 'old.txt')) 'Old installation not restored'
    Assert (Test-Path -LiteralPath (Join-Path $stage 'new.txt')) 'Staged installation lost'
    Assert (!(Test-Path -LiteralPath $backup)) 'Backup should be restored'
    Commit-Installation $stage $old $backup {} { throw 'Unexpected restore' }
    Assert (Test-Path -LiteralPath (Join-Path $old 'new.txt')) 'New installation not activated'
    Assert (Test-Path -LiteralPath (Join-Path $backup 'old.txt')) 'Old installation not preserved'
    Write-Host 'PASS: parser and directory transaction success/failure'
    $fresh = Join-Path $root 'fresh'
    $stage2 = Join-Path $root 'stage2'
    New-Item -ItemType Directory -Path $stage2 | Out-Null
    $failed = $false
    try { Commit-Installation $stage2 $fresh (Join-Path $root 'backup2') { throw 'new install failed' } {} }
    catch { $failed=$true }
    Assert $failed 'Expected fresh install failure'
    Assert (!(Test-Path -LiteralPath $fresh)) 'Failed fresh installation should not be active'
    Assert (Test-Path -LiteralPath $stage2) 'Fresh staging directory lost'
    Write-Host 'PASS: failed fresh installation'

    $pairDir = Join-Path $root 'pair'
    New-Item -ItemType Directory -Path $pairDir | Out-Null
    [IO.File]::WriteAllText((Join-Path $pairDir 'ffmpeg.exe'),'mock')
    [IO.File]::WriteAllText((Join-Path $pairDir 'ffprobe.exe'),'mock')
    $pair = Find-FFmpegPair @($pairDir)
    Assert ($pair.Directory -eq $pairDir) 'Matching FFmpeg pair not found'
    Assert ((Find-Tool 'ffmpeg.exe' @($pairDir)) -eq $pair.FFmpeg) 'Bundled executable not found'
    Write-Host 'PASS: runtime pair resolution'
    $python = Find-Executable 'python.exe'
    if ($python) {
        $verified = Probe-Python $python
        Assert ($null -ne $verified) 'Python probe failed; CI requires Python 3.12+'
        Write-Host 'PASS: Python version/path probe'
    }

    # Synthetic browser profiles: no real user profile is read or changed.
    $profileRoot = Join-Path $root 'BrowserData'
    $default = Join-Path $profileRoot 'Default'
    $second = Join-Path $profileRoot 'Profile 1'
    $third = Join-Path $profileRoot 'Profile 2'
    New-Item -ItemType Directory -Path $default,$second,$third | Out-Null
    $id = 'eachehcgdlahklfcoakccolipldafmdi'
    $extensionDir = Join-Path $root 'Extension'
    New-Item -ItemType Directory -Path $extensionDir | Out-Null
    Copy-Item -LiteralPath (Join-Path (Split-Path -Parent $PSScriptRoot) 'app\manifest.json') -Destination $extensionDir
    $prefs = Join-Path $default 'Secure Preferences'
    $entry = @{ path=$extensionDir.Replace('\','/'); location=4 }
    $data = @{ extensions=@{ settings=@{ $id=$entry } } }
    [IO.File]::WriteAllText($prefs, ($data | ConvertTo-Json -Depth 8))
    $hash = (Get-FileHash -LiteralPath $prefs).Hash
    [IO.File]::WriteAllText((Join-Path $second 'Preferences'),'{"extensions":{"settings":{}}}')
    [IO.File]::WriteAllText((Join-Path $third 'Preferences'),'{invalid')
    $profiles = @(Get-BrowserProfiles $profileRoot $id)
    Assert ($profiles.Count -eq 3) 'Expected three browser profiles'
    Assert (($profiles | Where-Object Name -eq 'Default').State -eq 'Registered') 'Existing extension not detected'
    Assert (($profiles | Where-Object Name -eq 'Profile 1').State -eq 'Missing') 'Missing extension not detected'
    Assert (($profiles | Where-Object Name -eq 'Profile 2').State -eq 'Unknown') 'Unreadable profile not distinguished'
    Assert ((Get-FileHash -LiteralPath $prefs).Hash -eq $hash) 'Browser preferences changed'
    Assert ((Get-BrowserProfiles (Join-Path $root 'not-yet-created') $id).State -eq 'Missing') 'Fresh browser not detected'
    New-Item -ItemType Directory -Path (Join-Path $second "Extensions\$id") -Force | Out-Null
    Assert ((Get-ProfileExtensionState $second $id).State -eq 'Unknown') 'Orphan extension folder treated as installed'
    Assert ((Get-ProfileExtensionState $default $id).Path -eq $extensionDir) 'Path normalization failed'
    $entry.Remove('location')
    [IO.File]::WriteAllText($prefs, ($data | ConvertTo-Json -Depth 8))
    Assert ((Get-ProfileExtensionState $default $id).State -eq 'Unknown') 'Path-only residual entry incorrectly registered'
    $entry.location = 4
    $entry.state = 0
    [IO.File]::WriteAllText($prefs, ($data | ConvertTo-Json -Depth 8))
    Assert ((Get-ProfileExtensionState $default $id).State -eq 'Unknown') 'Disabled extension incorrectly registered'
    $entry.Remove('state')
    $data.extensions.external_uninstalls = @($id)
    [IO.File]::WriteAllText($prefs, ($data | ConvertTo-Json -Depth 8))
    Assert ((Get-ProfileExtensionState $default $id).State -eq 'Missing') 'Removed extension incorrectly registered'
    $data.extensions.Remove('external_uninstalls')
    $entry.path = Join-Path $root 'MissingExtension'
    [IO.File]::WriteAllText($prefs, ($data | ConvertTo-Json -Depth 8))
    Assert ((Get-ProfileExtensionState $default $id).State -eq 'Unknown') 'Missing manifest incorrectly registered'
    Write-Host 'PASS: registered/missing/unknown, residual entries, disabled/removed extension, normalized paths and settings preserved'

    $fakePrograms = Join-Path $root 'Programs'
    foreach ($relative in 'Google\Chrome\Application\chrome.exe','Microsoft\Edge\Application\msedge.exe') {
        $exe = Join-Path $fakePrograms $relative
        New-Item -ItemType Directory -Path (Split-Path -Parent $exe) -Force | Out-Null
        [IO.File]::WriteAllText($exe,'fixture')
    }
    $targets = @(Get-BrowserTargets $root @($fakePrograms) 'All')
    Assert ($targets.Count -eq 2 -and $targets.Name -contains 'Chrome' -and $targets.Name -contains 'Edge') 'Automatic browser detection incorrect'
    Assert ((Get-BrowserTargets $root @($fakePrograms) 'Edge').Name -eq 'Edge') 'Edge selection incorrect'
    Assert (@(Get-BrowserTargets $root @($fakePrograms) 'Whale').Count -eq 0) 'Uninstalled browser not skipped'
    $blocked = $false
    try { Install-Dependency 'test.package' $false } catch { $blocked = $_.Exception.Message -like '*test.package*' }
    Assert $blocked 'Dependency install must be disabled during validation'
    $calls = @{ Probe=0; Register=0; Refresh=0 }
    $result = Resolve-WinGet { $calls.Probe++; 'winget-fixture.exe' } { $calls.Register++ } { $calls.Refresh++ }
    Assert ($result -eq 'winget-fixture.exe' -and $calls.Probe -eq 1 -and $calls.Register -eq 0) 'Existing WinGet should not be registered'
    $calls.Probe = 0
    $result = Resolve-WinGet { $calls.Probe++; if ($calls.Probe -eq 2) { 'recovered-winget.exe' } } { $calls.Register++ } { $calls.Refresh++ }
    Assert ($result -eq 'recovered-winget.exe' -and $calls.Register -eq 1 -and $calls.Refresh -eq 1) 'Missing WinGet should attempt registration and recheck'
    $failed = $false
    try { Resolve-WinGet {} { throw 'simulated App Installer failure' } {} } catch { $failed = $_.Exception.Message -like '*learn.microsoft.com*' }
    Assert $failed 'Failed registration should provide official fallback'
    Write-Host 'PASS: browser targeting, dependency guard and mocked WinGet registration recovery'

} finally { Remove-Item -LiteralPath $root -Recurse -Force }

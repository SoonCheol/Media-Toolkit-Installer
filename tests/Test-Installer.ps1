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
} finally { Remove-Item -LiteralPath $root -Recurse -Force }

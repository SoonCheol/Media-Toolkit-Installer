param(
    [Parameter(Position=0)][ValidateSet('All','Chrome','Whale','Edge')][Alias('Browser')][string]$TargetBrowser = 'All',
    [switch]$ValidateOnly,
    [switch]$NoBrowserLaunch,
    [switch]$NoDependencyInstall
)
$ErrorActionPreference = 'Stop'

function Find-Executable([string]$Name) {
    $command = Get-Command $Name -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($command) { return $command.Source }
}

function Resolve-Executable([string]$Path) {
    if (!$Path) { return }
    for ($i = 0; $i -lt 8; $i++) {
        if (!(Test-Path -LiteralPath $Path -PathType Leaf)) { return }
        $item = Get-Item -LiteralPath $Path -Force
        if ($item.LinkType -ne 'SymbolicLink') { return $item.FullName }
        $target = @($item.Target)[0]
        if (!$target) { throw "Cannot resolve executable link: $Path" }
        if (![IO.Path]::IsPathRooted($target)) { $target = Join-Path $item.DirectoryName $target }
        $Path = $target
    }
    throw "Too many executable links: $Path"
}


function Refresh-ToolPath {
    $paths = @([Environment]::GetEnvironmentVariable('Path','Machine'),
               [Environment]::GetEnvironmentVariable('Path','User'), $env:Path)
    $env:Path = ($paths -join ';')
}

function Install-Dependency([string]$Package, [bool]$Allowed) {
    if (!$Allowed) { throw "Missing dependency $Package. Automatic installation disabled; see README.md." }
    $winget = Find-Executable 'winget.exe'
    if (!$winget) { throw "WinGet unavailable. Install Microsoft App Installer, or install $Package manually." }
    Write-Host "Installing missing dependency: $Package (WinGet)"
    & $winget install --id $Package --exact --source winget --no-upgrade | Out-Host
    if ($LASTEXITCODE -ne 0) { throw "WinGet failed for $Package ($LASTEXITCODE). No Media Toolkit files have been replaced." }
    Refresh-ToolPath
}

function Get-ProfileExtensionState([string]$Profile, [string]$Id) {
    # Read only the extension settings entry. Never write or log browser preferences.
    $found = $false
    $uncertain = $false
    $location = $null
    foreach ($name in 'Secure Preferences','Preferences') {
        $file = Join-Path $Profile $name
        if (!(Test-Path -LiteralPath $file -PathType Leaf)) { continue }
        try {
            $json = Get-Content -LiteralPath $file -Raw -Encoding UTF8 | ConvertFrom-Json
            $settings = $json.extensions.settings
            $entry = if ($settings) { $settings.PSObject.Properties[$Id] }
            if ($entry -and $null -ne $entry.Value) {
                $found = $true
                if ($entry.Value.path) { $location = [string]$entry.Value.path }
            }
        } catch { $uncertain = $true }
    }
    if ($found) {
        return @{ State='Registered'; Path=$location }
    }
    if ($uncertain -or (Test-Path -LiteralPath (Join-Path $Profile "Extensions\$Id"))) {
        return @{ State='Unknown'; Path=$null }
    }
    return @{ State='Missing'; Path=$null }
}

function Get-BrowserProfiles([string]$UserData, [string]$Id) {
    $profiles = @()
    if (Test-Path -LiteralPath $UserData -PathType Container) {
        try {
            $profiles = @(Get-ChildItem -LiteralPath $UserData -Directory -ErrorAction Stop |
                Where-Object { $_.Name -eq 'Default' -or $_.Name -match '^Profile \d+$' })
        } catch {
            return @{ Name='Default'; State='Unknown'; Path=$null }
        }
    }
    if (!$profiles.Count) {
        return @{ Name='Default'; State='Missing'; Path=$null }
    }
    foreach ($profile in $profiles) {
        $result = Get-ProfileExtensionState $profile.FullName $Id
        $result.Name = $profile.Name
        $result
    }
}

function Get-BrowserTargets([string]$Local, [string[]]$Roots, [string]$Selection) {
    $browsers = @(
        @{ Name='Chrome'; Relative='Google\Chrome\Application\chrome.exe'; Registry='Software\Google\Chrome\NativeMessagingHosts'; Page='chrome://extensions/'; Data='Google\Chrome\User Data' },
        @{ Name='Whale'; Relative='Naver\Naver Whale\Application\whale.exe'; Registry='Software\Naver\Naver Whale\NativeMessagingHosts'; Page='whale://extensions'; Data='Naver\Naver Whale\User Data' },
        @{ Name='Edge'; Relative='Microsoft\Edge\Application\msedge.exe'; Registry='Software\Microsoft\Edge\NativeMessagingHosts'; Page='edge://extensions/'; Data='Microsoft\Edge\User Data' }
    )
    foreach ($item in $browsers) {
        if ($Selection -ne 'All' -and $Selection -ne $item.Name) { continue }
        $exe = $Roots | ForEach-Object { Join-Path $_ $item.Relative } |
            Where-Object { Test-Path -LiteralPath $_ -PathType Leaf } | Select-Object -First 1
        if (!$exe) {
            Write-Host "$($item.Name): browser not installed; skipped."
            continue
        }
        $item.Exe = $exe
        $item.UserData = Join-Path $Local $item.Data
        $item
    }
}

function Copy-Tree([string]$From, [string]$To, [string[]]$Extra = @()) {
    & robocopy.exe $From $To /E /XJ /R:1 /W:1 /NFL /NDL /NJH /NJS /NP @Extra | Out-Null
    if ($LASTEXITCODE -ge 8) { throw "Copy failed: $From" }
}

function Check-Tool([string]$Path, [string]$Argument) {
    & $Path $Argument | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "Could not run $Path ($LASTEXITCODE)" }
}

function Find-Tool([string]$Name, [string[]]$Directories, [string[]]$Fallback = @()) {
    foreach ($dir in $Directories) {
        $resolved = Resolve-Executable (Join-Path $dir $Name)
        if ($resolved) { return $resolved }
    }
    $path = Resolve-Executable (Find-Executable $Name)
    if ($path) { return $path }
    foreach ($dir in $Fallback) {
        $path = Resolve-Executable (Join-Path $dir $Name)
        if ($path) { return $path }
    }
}

function Find-FFmpegPair([string[]]$Directories, [string[]]$Fallback = @()) {
    foreach ($dir in $Directories) {
        $ffmpeg = Resolve-Executable (Join-Path $dir 'ffmpeg.exe')
        $ffprobe = Resolve-Executable (Join-Path $dir 'ffprobe.exe')
        if ($ffmpeg -and $ffprobe -and ((Split-Path -Parent $ffmpeg) -eq (Split-Path -Parent $ffprobe))) {
            return @{ FFmpeg=$ffmpeg; FFprobe=$ffprobe; Directory=(Split-Path -Parent $ffmpeg) }
        }
    }
    $ffmpeg = Resolve-Executable (Find-Executable 'ffmpeg.exe')
    $ffprobe = Resolve-Executable (Find-Executable 'ffprobe.exe')
    if ($ffmpeg) {
        $sibling = Resolve-Executable (Join-Path (Split-Path -Parent $ffmpeg) 'ffprobe.exe')
        if ($sibling) { $ffprobe = $sibling }
    }
    if ($ffmpeg -and $ffprobe -and ((Split-Path -Parent $ffmpeg) -eq (Split-Path -Parent $ffprobe))) {
        return @{ FFmpeg=$ffmpeg; FFprobe=$ffprobe; Directory=(Split-Path -Parent $ffmpeg) }
    }
    foreach ($dir in $Fallback) {
        $ffmpeg = Resolve-Executable (Join-Path $dir 'ffmpeg.exe')
        $ffprobe = Resolve-Executable (Join-Path $dir 'ffprobe.exe')
        if ($ffmpeg -and $ffprobe -and ((Split-Path -Parent $ffmpeg) -eq (Split-Path -Parent $ffprobe))) {
            return @{ FFmpeg=$ffmpeg; FFprobe=$ffprobe; Directory=(Split-Path -Parent $ffmpeg) }
        }
    }
    throw 'Missing matching FFmpeg and FFprobe. Install them from the same distribution.'
}

function Probe-Python([string]$Executable, [string[]]$Prefix = @()) {
    if (!$Executable) { return }
    $ErrorActionPreference = 'Continue'
    $code = "import sys,base64; assert (3,12) <= sys.version_info[:2] < (4,0); print('MT_PY:' + base64.b64encode(sys.executable.encode('utf-8')).decode('ascii'))"
    $output = @(& $Executable @Prefix -I -c $code 2>$null)
    if ($LASTEXITCODE -ne 0) { return }
    $markers = @($output | Where-Object { $_ -is [string] -and $_ -match '^MT_PY:[A-Za-z0-9+/=]+$' })
    if ($markers.Count -ne 1) { return }
    try {
        $path = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($markers[0].Substring(6)))
        if (Test-Path -LiteralPath $path -PathType Leaf) { return $path }
    } catch { return }
}

function Find-Python([string]$Stage, [string]$Existing) {
    $bundled = Join-Path $Stage 'runtime\python\python.exe'
    if (!(Test-Path -LiteralPath $bundled -PathType Leaf)) {
        $old = Join-Path $Existing 'runtime\python'
        if (Test-Path -LiteralPath (Join-Path $old 'python.exe') -PathType Leaf) {
            Copy-Tree $old (Split-Path -Parent $bundled)
        }
    }
    if (Test-Path -LiteralPath $bundled -PathType Leaf) {
        if (!(Probe-Python $bundled)) { throw 'Bundled Python must be a working Python 3.12 or newer (Python 3).' }
        return @{ Path=$bundled; Command='%~dp0..\..\runtime\python\python.exe' }
    }
    $py = Find-Executable 'py.exe'
    if ($py) {
        foreach ($selector in '-3','-3.14','-3.13','-3.12') {
            $path = Probe-Python $py @($selector)
            if ($path) {
                $verified = Probe-Python $path
                if ($verified) { return @{ Path=$verified; Command=$verified.Replace('%','%%') } }
            }
        }
    }
    foreach ($name in 'python.exe','python3.exe') {
        $path = Probe-Python (Find-Executable $name)
        if ($path) { return @{ Path=$path; Command=$path.Replace('%','%%') } }
    }
    throw 'A working Python 3.12 or newer (Python 3) is required. See README.md.'
}

function Read-Registration([string]$Path) {
    $key = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey($Path)
    $snapshot = @{ Path=$Path; Exists=($null -ne $key); HasDefault=$false; Value=$null; Kind=$null }
    if ($key) {
        try {
            if ($key.GetValueNames() -contains '') {
                $snapshot.HasDefault = $true
                $snapshot.Kind = $key.GetValueKind('')
                $snapshot.Value = $key.GetValue('', $null, [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
            }
        } finally { $key.Dispose() }
    }
    return $snapshot
}

function Restore-Registration($Snapshot) {
    $key = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey($Snapshot.Path, $true)
    if (!$key -and $Snapshot.Exists) { $key = [Microsoft.Win32.Registry]::CurrentUser.CreateSubKey($Snapshot.Path) }
    if (!$key) { return }
    $empty = $false
    try {
        if ($Snapshot.HasDefault) { $key.SetValue('', $Snapshot.Value, $Snapshot.Kind) }
        else { $key.DeleteValue('', $false) }
        $empty = ($key.ValueCount -eq 0 -and $key.SubKeyCount -eq 0)
    } finally { $key.Dispose() }
    if (!$Snapshot.Exists -and $empty) { [Microsoft.Win32.Registry]::CurrentUser.DeleteSubKey($Snapshot.Path, $false) }
}

function Commit-Installation([string]$Stage, [string]$Destination, [string]$Backup,
                             [scriptblock]$Register, [scriptblock]$Restore) {
    $oldMoved = $false
    $newMoved = $false
    $registrationStarted = $false
    try {
        if (Test-Path -LiteralPath $Destination) {
            [IO.Directory]::Move($Destination, $Backup)
            $oldMoved = $true
        }
        [IO.Directory]::Move($Stage, $Destination)
        $newMoved = $true
        $registrationStarted = $true
        & $Register
    } catch {
        $failure = $_
        $recoveryErrors = @()
        if ($newMoved) {
            try { [IO.Directory]::Move($Destination, $Stage) }
            catch { $recoveryErrors += "New installation could not be moved: $_" }
        }
        if ($oldMoved) {
            try { [IO.Directory]::Move($Backup, $Destination) }
            catch { $recoveryErrors += "Old installation could not be restored: $_" }
        }
        if ($registrationStarted) {
            try { & $Restore } catch { $recoveryErrors += "Registry restoration failed: $_" }
        }
        if ($recoveryErrors.Count) {
            throw "Installation failed: $failure. Recovery incomplete. Backup: $Backup ; Stage: $Stage ; $($recoveryErrors -join '; ')"
        }
        throw $failure
    }
}

$stage = $null
$backup = $null
$lock = $null
$locked = $false
$preserveStage = $false
try {
    $local = [Environment]::GetFolderPath('LocalApplicationData')
    $destination = Join-Path $local 'MediaToolkit'
    $source = Join-Path $PSScriptRoot 'app'
    $lock = [Threading.Mutex]::new($false, "Local\MediaToolkitInstaller-$([Security.Principal.WindowsIdentity]::GetCurrent().User.Value)")
    try { $locked = $lock.WaitOne(0) }
    catch [Threading.AbandonedMutexException] { $locked = $true }
    if (!$locked) { throw 'Another Media Toolkit installation is running.' }
    $token = [Guid]::NewGuid().ToString('N')
    $stage = Join-Path $local "MediaToolkit.stage.$token"
    $backup = Join-Path $local "MediaToolkit.backup.$token"

    Refresh-ToolPath
    $allowDependencyInstall = !$ValidateOnly -and !$NoDependencyInstall
    $roots = @($env:ProgramFiles, ${env:ProgramFiles(x86)}, $local) | Where-Object { $_ } | Select-Object -Unique
    $detected = @(Get-BrowserTargets $local $roots $TargetBrowser)
    if (!$detected.Count) {
        Write-Host 'No selected supported browser installed; nothing to do.'
        exit 0
    }

    $manifest = Get-Content -LiteralPath (Join-Path $source 'manifest.json') -Raw | ConvertFrom-Json
    $sha = [Security.Cryptography.SHA256]::Create()
    try { $hash = $sha.ComputeHash([Convert]::FromBase64String($manifest.key)) } finally { $sha.Dispose() }
    $id = -join ($hash[0..15] | ForEach-Object { [char](97 + ($_ -shr 4)); [char](97 + ($_ -band 15)) })
    $expectedId = (Get-Content -LiteralPath (Join-Path $source 'extension-id.txt') -Raw).Trim()
    if ($id -ne $expectedId) { throw 'Extension ID does not match manifest key.' }

    foreach ($target in $detected) {
        $target.Profiles = @(Get-BrowserProfiles $target.UserData $id)
    }

    # Build a clean sibling directory. Never modify the current installation during preparation.
    $sourceBin = Join-Path $source 'runtime\bin'
    Copy-Tree $source $stage @('/XF','yt-dlp.exe','ffmpeg.exe','ffprobe.exe','deno.exe','launch.cmd','native-host.json','*.pyc','/XD','__pycache__',$sourceBin)
    $bin = Join-Path $stage 'runtime\bin'
    New-Item -ItemType Directory -Path $bin -Force | Out-Null
    if (Test-Path -LiteralPath $sourceBin -PathType Container) {
        Copy-Tree $sourceBin $bin @('/XF','*.exe','*.dll')
    }
    $dirs = @($sourceBin, (Join-Path $source 'hosts\music'), (Join-Path $source 'hosts\video'))
    $fallback = @((Join-Path $destination 'runtime\bin'), (Join-Path $destination 'hosts\music'), (Join-Path $destination 'hosts\video'))
    foreach ($name in 'yt-dlp.exe','deno.exe') {
        $tool = Find-Tool $name $dirs $fallback
        if (!$tool) {
            $package = if ($name -eq 'yt-dlp.exe') { 'yt-dlp.yt-dlp' } else { 'DenoLand.Deno' }
            Install-Dependency $package $allowDependencyInstall
            $tool = Find-Tool $name $dirs $fallback
        }
        if (!$tool) { throw "Missing $name after dependency check. See README.md." }
        Write-Host "Using $name"
        [IO.File]::Copy($tool, (Join-Path $bin $name), $true)
    }
    try { $pair = Find-FFmpegPair $dirs $fallback }
    catch {
        if ($_.Exception.Message -ne 'Missing matching FFmpeg and FFprobe. Install them from the same distribution.') { throw }
        Install-Dependency 'Gyan.FFmpeg' $allowDependencyInstall
        $pair = Find-FFmpegPair $dirs $fallback
    }
    [IO.File]::Copy($pair.FFmpeg, (Join-Path $bin 'ffmpeg.exe'), $true)
    [IO.File]::Copy($pair.FFprobe, (Join-Path $bin 'ffprobe.exe'), $true)
    # Shared FFmpeg builds require companion DLLs from the same distribution.
    Get-ChildItem -LiteralPath $pair.Directory -Filter '*.dll' -File | ForEach-Object {
        [IO.File]::Copy($_.FullName, (Join-Path $bin $_.Name), $true)
    }
    # Remove redundant legacy DLL copies only from our new staging directory.
    foreach ($feature in 'music','video') {
        $legacy = Join-Path $stage "hosts\$feature"
        Get-ChildItem -LiteralPath $legacy -Filter '*.dll' -File | Remove-Item -Force
    }
    Check-Tool (Join-Path $bin 'yt-dlp.exe') '--version'
    Check-Tool (Join-Path $bin 'deno.exe') '--version'
    $ffmpegVersion = @(& (Join-Path $bin 'ffmpeg.exe') -version)
    if ($LASTEXITCODE -ne 0 -or $ffmpegVersion[0] -notmatch '^ffmpeg version (\S+)') { throw 'FFmpeg validation failed.' }
    $version = $Matches[1]
    $ffprobeVersion = @(& (Join-Path $bin 'ffprobe.exe') -version)
    if ($LASTEXITCODE -ne 0 -or $ffprobeVersion[0] -notmatch '^ffprobe version (\S+)' -or $Matches[1] -ne $version) { throw 'FFprobe validation failed or FFmpeg versions differ.' }

    try { $python = Find-Python $stage $destination }
    catch {
        if ($_.Exception.Message -ne 'A working Python 3.12 or newer (Python 3) is required. See README.md.') { throw }
        Install-Dependency 'Python.Python.3.14' $allowDependencyInstall
        $python = Find-Python $stage $destination
    }
    $checkCode = "import pathlib,sys; p=pathlib.Path(sys.argv[1]); files=list(p.rglob('*.py')); assert files; [compile(f.read_bytes(), str(f), 'exec') for f in files]; sys.path.insert(0,str(p)); import native,runtime_paths,paths"
    & ($python.Path) -I -c $checkCode (Join-Path $stage 'hosts')
    if ($LASTEXITCODE -ne 0) { throw 'Host Python validation failed.' }

    $registrations = @()
    foreach ($feature in 'music','video') {
        $hostDir = Join-Path $stage "hosts\$feature"
        $finalDir = Join-Path $destination "hosts\$feature"
        $launcher = Join-Path $hostDir 'launch.cmd'
        $lines = @(
            '@echo off'
            'setlocal DisableDelayedExpansion'
            'chcp 65001 >nul'
            'set "PATH=%~dp0..\..\runtime\bin;%PATH%"'
            ('"{0}" -I "%~dp0Host.py"' -f $python.Command)
            'exit /b %errorlevel%'
        )
        [IO.File]::WriteAllLines($launcher, [string[]]$lines, (New-Object System.Text.UTF8Encoding($false)))
        $name = "com.media_toolkit.$feature"
        $hostManifest = Join-Path $hostDir 'native-host.json'
        $finalManifest = Join-Path $finalDir 'native-host.json'
        $json = @{ name=$name; description="Media Toolkit $feature"; path=(Join-Path $finalDir 'launch.cmd'); type='stdio'; allowed_origins=@("chrome-extension://$id/") } | ConvertTo-Json
        [IO.File]::WriteAllText($hostManifest, $json)
        foreach ($browser in $detected) {
            $registrations += @{ Path="$($browser.Registry)\$name"; Manifest=$finalManifest; Browser=$browser.Name; Feature=$feature }
        }
    }
    if ($ValidateOnly) {
        Write-Host 'Staging validation completed. No installation or registration changed.'
        exit 0
    }

    # Only default values are changed; keep other registry values and preserve prior installation.
    $snapshots = @{}
    foreach ($registration in $registrations) {
        $snapshots[$registration.Path] = Read-Registration $registration.Path
    }
    $touched = New-Object 'System.Collections.Generic.List[string]'
    $register = {
        foreach ($registration in $registrations) {
            $previous = $snapshots[$registration.Path]
            if ($previous.HasDefault -and $previous.Kind -eq [Microsoft.Win32.RegistryValueKind]::String -and $previous.Value -eq $registration.Manifest) {
                Write-Host "$($registration.Browser) / $($registration.Feature) : already registered; skipped"
                continue
            }
            $touched.Add($registration.Path)
            $key = [Microsoft.Win32.Registry]::CurrentUser.CreateSubKey($registration.Path)
            try { $key.SetValue('', $registration.Manifest) } finally { $key.Dispose() }
            Write-Host "$($registration.Browser) / $($registration.Feature) : registered"
        }
    }
    $restore = {
        $errors = @()
        foreach ($path in $touched) {
            try { Restore-Registration $snapshots[$path] }
            catch { $errors += "$path : $_" }
        }
        if ($errors.Count) { throw ($errors -join '; ') }
    }
    # If rollback itself fails, keep every remaining directory for manual recovery.
    $preserveStage = $true
    Commit-Installation $stage $destination $backup $register $restore
    $preserveStage = $false
    if (Test-Path -LiteralPath $backup) {
        Write-Host "Previous installation preserved: $backup"
    }

    Write-Host "Files and native hosts installed: $destination"
    foreach ($target in $detected) {
        foreach ($profile in $target.Profiles) {
            $label = "$($target.Name) / $($profile.Name)"
            if ($profile.State -eq 'Registered') {
                Write-Host "$label : extension already registered; skip loading."
                if ($profile.Path -and $profile.Path -ne $destination) {
                    Write-Warning "$label : existing extension may use a different folder; verify on the extensions page."
                } else {
                    Write-Host "$label : reload existing extension to apply the shared update."
                }
                continue
            }
            if ($profile.State -eq 'Unknown') {
                Write-Warning "$label : extension status unknown; check manually before loading."
            } else {
                Write-Host "$label : extension not detected; manual first-time load required."
            }
            if (!$NoBrowserLaunch) {
                try {
                    if ($target.Name -eq 'Whale' -and $profile.State -eq 'Missing') {
                        Start-Process -FilePath $target.Exe -ArgumentList @("--profile-directory=""$($profile.Name)""", "--load-extension=""$destination""", $target.Page)
                    } else {
                        Start-Process -FilePath $target.Exe -ArgumentList @("--profile-directory=""$($profile.Name)""", $target.Page)
                    }
                } catch { Write-Warning "Open $($target.Page) manually." }
            }
            Write-Host "$label : check extensions page; enable Developer mode and Load unpacked if missing."
        }
    }
    Write-Host "Select: $destination"
    Write-Host 'Browser extension loading is not confirmed by native host registration. Check the browser extensions page.'
    exit 0
} catch {
    Write-Host $_ -ForegroundColor Red
    if ($stage -and (Test-Path -LiteralPath $stage)) { Write-Host "Staging directory: $stage" }
    if ($backup -and (Test-Path -LiteralPath $backup)) { Write-Host "Backup directory: $backup" }
    exit 1
} finally {
    if (!$preserveStage -and $stage -and (Test-Path -LiteralPath $stage)) {
        try { Remove-Item -LiteralPath $stage -Recurse -Force } catch { Write-Warning "Staging cleanup failed: $stage" }
    }
    if ($locked) { $lock.ReleaseMutex() }
    if ($lock) { $lock.Dispose() }
}

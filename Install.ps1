param(
    [Parameter(Position=0)][ValidateSet('All','Chrome','Whale','Edge')][Alias('Browser')][string]$TargetBrowser = 'All',
    [switch]$ValidateOnly,
    [switch]$NoBrowserLaunch,
    [switch]$NoDependencyInstall,
    [switch]$Repair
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
        if (!$target) { throw "실행 파일 링크를 확인할 수 없습니다: $Path" }
        if (![IO.Path]::IsPathRooted($target)) { $target = Join-Path $item.DirectoryName $target }
        $Path = $target
    }
    throw "실행 파일 링크가 너무 많습니다: $Path"
}


function Refresh-ToolPath {
    $paths = @([Environment]::GetEnvironmentVariable('Path','Machine'),
               [Environment]::GetEnvironmentVariable('Path','User'), $env:Path)
    $env:Path = ($paths -join ';')
}

function Find-UsableWinGet {
    $command = Find-Executable 'winget.exe'
    $aliasPath = Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) 'Microsoft\WindowsApps\winget.exe'
    foreach ($candidate in @($command,$aliasPath) | Where-Object { $_ } | Select-Object -Unique) {
        try {
            $version = @(& $candidate --version 2>$null)
            if ($LASTEXITCODE -eq 0 -and ($version -match '^v?\d+\.')) { return $candidate }
        } catch { }
    }
}

function Register-WinGet {
    Write-Host '[복구] WinGet을 찾을 수 없어 앱 설치 관리자 재등록을 시도합니다.'
    Add-AppxPackage -RegisterByFamilyName -MainPackage Microsoft.DesktopAppInstaller_8wekyb3d8bbwe -ErrorAction Stop | Out-Null
}

function Resolve-WinGet([scriptblock]$Probe = { Find-UsableWinGet }, [scriptblock]$Register = { Register-WinGet }, [scriptblock]$Refresh = { Refresh-ToolPath }) {
    $found = & $Probe
    if ($found) { return $found }
    try { & $Register } catch { Write-Warning "앱 설치 관리자 재등록 실패: $($_.Exception.Message)" }
    & $Refresh
    $found = & $Probe
    if ($found) {
        Write-Host '[정상] WinGet 사용 가능'
        return $found
    }
    throw 'WinGet 사용 불가. 공식 앱 설치 관리자 설치/업데이트 안내: https://learn.microsoft.com/ko-kr/windows/msix/app-installer/install-update-app-installer . 완료 후 Install-Media-Toolkit.cmd를 다시 실행하세요.'
}

function Install-Dependency([string]$Package, [bool]$Allowed) {
    if (!$Allowed) { throw "필수 도구 $Package 누락. 자동 설치가 비활성화되었습니다. README.md 참고." }
    try { $winget = Resolve-WinGet }
    catch { throw "필수 도구 $Package 설치 중: $($_.Exception.Message)" }
    Write-Host "[설치] 누락된 필수 도구: $Package (WinGet)"
    & $winget install --id $Package --exact --source winget --no-upgrade | Out-Host
    $code = $LASTEXITCODE
    if ($code -ne 0) {
        Write-Host "[대안] 인터넷 연결, 사용권 동의 및 관리자 승인 여부를 확인하세요."
        Write-Host "[대안] winget install --id $Package --exact --source winget --no-upgrade"
        throw "$Package 설치 실패 (종료 코드: $code). 기존 Media Toolkit 파일은 변경하지 않았습니다. 도구 설치 후 배치를 다시 실행하세요."
    }
    Refresh-ToolPath
}

function Normalize-ExtensionPath([string]$Path, [string]$Profile) {
    if ([string]::IsNullOrWhiteSpace($Path)) { return }
    try {
        if (![IO.Path]::IsPathRooted($Path)) { $Path = Join-Path (Join-Path $Profile 'Extensions') $Path }
        return [IO.Path]::GetFullPath($Path).TrimEnd('\','/')
    } catch { return }
}

function Get-ProfileExtensionState([string]$Profile, [string]$Id) {
    # Preferences are evidence of registration only, never proof of active loading.
    $entries = @()
    $uncertain = $false
    foreach ($name in 'Secure Preferences','Preferences') {
        $file = Join-Path $Profile $name
        if (!(Test-Path -LiteralPath $file -PathType Leaf)) { continue }
        try {
            $json = Get-Content -LiteralPath $file -Raw -Encoding UTF8 | ConvertFrom-Json
            if (@($json.extensions.external_uninstalls) -contains $Id) { return @{ State='Missing'; Path=$null } }
            $settings = $json.extensions.settings
            $entry = if ($settings) { $settings.PSObject.Properties[$Id] }
            if ($entry -and $null -ne $entry.Value) { $entries += $entry.Value }
        } catch { $uncertain = $true }
    }
    $paths = @()
    foreach ($entry in $entries) {
        $path = Normalize-ExtensionPath $entry.path $Profile
        # A path-only residual entry is not an installed extension record.
        if (!$path -or $entry.location -notin @(4,8) -or
            ($null -ne $entry.state -and $entry.state -ne 1) -or
            @($entry.disable_reasons | Where-Object { $_ }).Count -gt 0) {
            $uncertain = $true
            continue
        }
        try {
            $m = Get-Content -LiteralPath (Join-Path $path 'manifest.json') -Raw -Encoding UTF8 | ConvertFrom-Json
            $sha = [Security.Cryptography.SHA256]::Create()
            try { $hash = $sha.ComputeHash([Convert]::FromBase64String($m.key)) } finally { $sha.Dispose() }
            $actual = -join ($hash[0..15] | ForEach-Object { [char](97 + ($_ -shr 4)); [char](97 + ($_ -band 15)) })
            if ($actual -ne $Id) { $uncertain = $true; continue }
            $paths += $path
        } catch { $uncertain = $true }
    }
    $paths = @($paths | Select-Object -Unique)
    if (!$uncertain -and $paths.Count -eq 1) { return @{ State='Registered'; Path=$paths[0] } }
    if ($entries.Count -or $uncertain -or (Test-Path -LiteralPath (Join-Path $Profile "Extensions\$Id"))) {
        return @{ State='Unknown'; Path=($paths | Select-Object -First 1) }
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
            Write-Host "[건너뜀] $($item.Name) 브라우저 미설치"
            continue
        }
        $item.Exe = $exe
        $item.UserData = Join-Path $Local $item.Data
        $item
    }
}

function Copy-Tree([string]$From, [string]$To, [string[]]$Extra = @()) {
    & robocopy.exe $From $To /E /XJ /R:1 /W:1 /NFL /NDL /NJH /NJS /NP @Extra | Out-Null
    if ($LASTEXITCODE -ge 8) { throw "복사 실패: $From" }
}

function Check-Tool([string]$Path, [string]$Argument) {
    & $Path $Argument | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "실행 실패: $Path ($LASTEXITCODE)" }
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
    throw '동일 배포본의 FFmpeg와 FFprobe가 필요합니다.'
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
        if (!(Probe-Python $bundled)) { throw '번들 Python 3.12 이상이 정상 실행되어야 합니다.' }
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
    throw '정상 실행되는 Python 3.12 이상이 필요합니다. README.md 참고.'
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
            catch { $recoveryErrors += "새 설치 폴더 이동 실패: $_" }
        }
        if ($oldMoved) {
            try { [IO.Directory]::Move($Backup, $Destination) }
            catch { $recoveryErrors += "이전 설치 복구 실패: $_" }
        }
        if ($registrationStarted) {
            try { & $Restore } catch { $recoveryErrors += "레지스트리 복구 실패: $_" }
        }
        if ($recoveryErrors.Count) {
            throw "설치 실패: $failure. 복구 미완료. 백업: $Backup ; 준비 폴더: $Stage ; $($recoveryErrors -join '; ')"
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
    if (!$locked) { throw '다른 Media Toolkit 설치가 실행 중입니다.' }
    $token = [Guid]::NewGuid().ToString('N')
    $stage = Join-Path $local "MediaToolkit.stage.$token"
    $backup = Join-Path $local "MediaToolkit.backup.$token"

    Refresh-ToolPath
    $allowDependencyInstall = !$ValidateOnly -and !$NoDependencyInstall
    $roots = @($env:ProgramFiles, ${env:ProgramFiles(x86)}, $local) | Where-Object { $_ } | Select-Object -Unique
    $detected = @(Get-BrowserTargets $local $roots $TargetBrowser)
    if (!$detected.Count) {
        Write-Host '[건너뜀] 선택한 지원 브라우저가 설치되어 있지 않습니다.'
        exit 0
    }

    $manifest = Get-Content -LiteralPath (Join-Path $source 'manifest.json') -Raw | ConvertFrom-Json
    $sha = [Security.Cryptography.SHA256]::Create()
    try { $hash = $sha.ComputeHash([Convert]::FromBase64String($manifest.key)) } finally { $sha.Dispose() }
    $id = -join ($hash[0..15] | ForEach-Object { [char](97 + ($_ -shr 4)); [char](97 + ($_ -band 15)) })
    $expectedId = (Get-Content -LiteralPath (Join-Path $source 'extension-id.txt') -Raw).Trim()
    if ($id -ne $expectedId) { throw '확장 ID와 manifest 공개키가 일치하지 않습니다.' }

    foreach ($target in $detected) {
        $target.Profiles = @(Get-BrowserProfiles $target.UserData $id)
    }

    # Build a clean sibling directory. Never modify the current installation during preparation.
    $sourceBin = Join-Path $source 'runtime\bin'
    Copy-Tree $source $stage @('/XF','yt-dlp.exe','ffmpeg.exe','ffprobe.exe','deno.exe','launch.cmd','native-host.json','*.pyc','/XD','__pycache__',$sourceBin)
    foreach ($doc in 'README.md','설치-안내.md') {
        Copy-Item -LiteralPath (Join-Path $PSScriptRoot $doc) -Destination $stage -Force
    }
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
        if (!$tool) { throw "필수 도구 $name 을 찾지 못했습니다. README.md 참고." }
        Write-Host "[정상] $name 사용"
        [IO.File]::Copy($tool, (Join-Path $bin $name), $true)
    }
    try { $pair = Find-FFmpegPair $dirs $fallback }
    catch {
        if ($_.Exception.Message -ne '동일 배포본의 FFmpeg와 FFprobe가 필요합니다.') { throw }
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
    if ($LASTEXITCODE -ne 0 -or $ffmpegVersion[0] -notmatch '^ffmpeg version (\S+)') { throw 'FFmpeg 검증 실패.' }
    $version = $Matches[1]
    $ffprobeVersion = @(& (Join-Path $bin 'ffprobe.exe') -version)
    if ($LASTEXITCODE -ne 0 -or $ffprobeVersion[0] -notmatch '^ffprobe version (\S+)' -or $Matches[1] -ne $version) { throw 'FFprobe 검증 실패 또는 FFmpeg 버전 불일치.' }

    try { $python = Find-Python $stage $destination }
    catch {
        if ($_.Exception.Message -ne '정상 실행되는 Python 3.12 이상이 필요합니다. README.md 참고.') { throw }
        Install-Dependency 'Python.Python.3.14' $allowDependencyInstall
        $python = Find-Python $stage $destination
    }
    Write-Host '[정상] Python, FFmpeg, FFprobe 검증 완료'
    $checkCode = "import pathlib,sys; p=pathlib.Path(sys.argv[1]); files=list(p.rglob('*.py')); assert files; [compile(f.read_bytes(), str(f), 'exec') for f in files]; sys.path.insert(0,str(p)); import native,runtime_paths,paths"
    & ($python.Path) -I -c $checkCode (Join-Path $stage 'hosts')
    if ($LASTEXITCODE -ne 0) { throw '호스트 Python 검증 실패.' }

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
        Write-Host '[완료] 설치 준비 검증. 실제 설치 및 등록은 변경하지 않았습니다.'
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
                Write-Host "[건너뜀] $($registration.Browser) / $($registration.Feature) 연결 호스트 등록 유지"
                continue
            }
            $touched.Add($registration.Path)
            $key = [Microsoft.Win32.Registry]::CurrentUser.CreateSubKey($registration.Path)
            try { $key.SetValue('', $registration.Manifest) } finally { $key.Dispose() }
            Write-Host "[완료] $($registration.Browser) / $($registration.Feature) 연결 호스트 등록"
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
        Write-Host "[백업] 기존 설치 보존: $backup"
    }

    Write-Host "[완료] 공용 파일 및 연결 호스트 준비: $destination"
    Write-Host "[버전] $($manifest.version_name)"
    $pending = 0
    foreach ($target in $detected) {
        foreach ($profile in $target.Profiles) {
            $label = "$($target.Name) / $($profile.Name)"
            # Re-read after copying files; the previous snapshot may be stale.
            $current = Get-ProfileExtensionState (Join-Path $target.UserData $profile.Name) $id
            $same = $current.State -eq 'Registered' -and $current.Path -eq (Normalize-ExtensionPath $destination $target.UserData)
            if ($same -and !$Repair) {
                Write-Host "[건너뜀] $label : 동일 경로 등록 기록 확인. 실제 활성화는 브라우저에서 확인하세요."
                Write-Host "[안내] $label : 기존 확장 새로고침으로 업데이트 적용"
                continue
            }
            $pending++
            if ($current.State -eq 'Registered' -and !$same) {
                Write-Host "[경로 변경 필요] $label : $($current.Path)"
            } elseif ($current.State -eq 'Unknown') {
                Write-Host "[확인 필요] $label : 등록 기록만으로 설치 여부를 판단할 수 없습니다."
            } else {
                Write-Host "[등록 필요] $label : 확장 관리 화면에서 확인하세요."
            }
            if (!$NoBrowserLaunch) {
                try {
                    if ($target.Name -eq 'Whale' -and $current.State -eq 'Missing') {
                        Start-Process -FilePath $target.Exe -ArgumentList @("--profile-directory=""$($profile.Name)""", "--load-extension=""$destination""", $target.Page)
                    } else {
                        Start-Process -FilePath $target.Exe -ArgumentList @("--profile-directory=""$($profile.Name)""", $target.Page)
                    }
                } catch { Write-Warning "$($target.Page) 주소를 직접 여세요." }
            }
            Write-Host "[안내] $label : 확장 관리 화면에서 Media Toolkit을 확인하세요. 없으면 개발자 모드 > 압축 해제된 확장 로드에서 아래 폴더를 선택하세요."
        }
    }
    Write-Host "[설치 폴더] $destination"
    Write-Host "[설치 안내] $(Join-Path $destination '설치-안내.md')"
    if ($pending) { Write-Host "[등록 확인 대기] $pending 개 프로필. 브라우저 확장 설치 완료를 의미하지 않습니다." }
    else { Write-Host '[파일 설치 완료] 기존 등록 기록 확인. 브라우저에서 실제 실행 상태를 확인하세요.' }
    exit 0
} catch {
    Write-Host "[오류] $($_.Exception.Message)" -ForegroundColor Red
    Write-Host '[안내] 다운로드 작업과 브라우저를 종료한 상태인지 확인하세요.'
    Write-Host '[안내] 설치-안내.md의 오류별 해결 방법을 참고하세요. 백업 폴더는 삭제하지 마세요.'
    Write-Host "[안내] 설치 대상: $destination"
    if ($stage -and (Test-Path -LiteralPath $stage)) { Write-Host "준비 폴더: $stage" }
    if ($backup -and (Test-Path -LiteralPath $backup)) { Write-Host "백업 폴더: $backup" }
    exit 1
} finally {
    if (!$preserveStage -and $stage -and (Test-Path -LiteralPath $stage)) {
        try { Remove-Item -LiteralPath $stage -Recurse -Force } catch { Write-Warning "준비 폴더 정리 실패: $stage" }
    }
    if ($locked) { $lock.ReleaseMutex() }
    if ($lock) { $lock.Dispose() }
}

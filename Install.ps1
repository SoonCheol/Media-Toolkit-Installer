$ErrorActionPreference = 'Stop'

function Find-Executable([string]$Name) {
    $command = Get-Command $Name -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($command) { return $command.Source }
}

function Prepare-Executable([string]$RelativePath, [string]$Name, [string]$VersionArg) {
    $target = Join-Path $destination $RelativePath
    if (!(Test-Path -LiteralPath (Join-Path $source $RelativePath) -PathType Leaf)) {
        $installed = Find-Executable $Name
        if ($installed) {
            New-Item -ItemType Directory -Path (Split-Path -Parent $target) -Force | Out-Null
            if ($installed -ne $target) {
                [IO.File]::Copy($installed, $target, $true)
            }
        }
    }
    if (!(Test-Path -LiteralPath $target -PathType Leaf)) {
        throw "Missing $Name. Install the dependencies in README.md or use a complete distribution."
    }
    & $target $VersionArg | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "Could not run $target" }
}

try {
    $local = [Environment]::GetFolderPath('LocalApplicationData')
    $destination = Join-Path $local 'MediaToolkit'
    $source = Join-Path $PSScriptRoot 'app'

    # Refresh PATH after WinGet installations without requiring a new terminal.
    $env:Path = [Environment]::GetEnvironmentVariable('Path','Machine') + ';' +
                [Environment]::GetEnvironmentVariable('Path','User') + ';' + $env:Path

    $browsers = @(
        @{ Name='Chrome'; Relative='Google\Chrome\Application\chrome.exe'; Registry='Software\Google\Chrome\NativeMessagingHosts'; Page='chrome://extensions/' },
        @{ Name='Whale'; Relative='Naver\Naver Whale\Application\whale.exe'; Registry='Software\Naver\Naver Whale\NativeMessagingHosts'; Page='whale://extensions' }
    )
    $roots = @($env:ProgramFiles, ${env:ProgramFiles(x86)}, $local) | Where-Object { $_ } | Select-Object -Unique
    $detected = @(
        foreach ($browser in $browsers) {
            $exe = $roots | ForEach-Object { Join-Path $_ $browser.Relative } |
                Where-Object { Test-Path -LiteralPath $_ -PathType Leaf } | Select-Object -First 1
            if ($exe) {
                $browser.Exe = $exe
                $browser
            }
        }
    )
    if (!$detected.Count) { throw 'Install Google Chrome or Naver Whale first.' }

    $manifest = Get-Content -LiteralPath (Join-Path $source 'manifest.json') -Raw | ConvertFrom-Json
    $sha = [Security.Cryptography.SHA256]::Create()
    try { $hash = $sha.ComputeHash([Convert]::FromBase64String($manifest.key)) } finally { $sha.Dispose() }
    $id = -join ($hash[0..15] | ForEach-Object { [char](97 + ($_ -shr 4)); [char](97 + ($_ -band 15)) })
    $expectedId = (Get-Content -LiteralPath (Join-Path $source 'extension-id.txt') -Raw).Trim()
    if ($id -ne $expectedId) { throw 'Extension ID does not match manifest key.' }

    New-Item -ItemType Directory -Path $destination -Force | Out-Null
    & robocopy.exe $source $destination /E /XJ /R:1 /W:1 /NFL /NDL /NJH /NJS /NP | Out-Null
    if ($LASTEXITCODE -ge 8) { throw 'Could not copy Media Toolkit files.' }

    $python = Join-Path $destination 'runtime\python\python.exe'
    $pythonCommand = '%~dp0..\..\runtime\python\python.exe'
    if (!(Test-Path -LiteralPath $python -PathType Leaf)) {
        $py = Find-Executable 'py.exe'
        if (!$py) { throw 'Python 3.14 and Python Launcher are required. See README.md.' }
        $python = & $py -3.14 -c 'import sys; print(sys.executable)'
        if ($LASTEXITCODE -ne 0 -or !$python -or !(Test-Path -LiteralPath $python -PathType Leaf)) {
            throw 'Python 3.14 could not be located.'
        }
        $pythonCommand = $python.Replace('%','%%')
    }
    & $python -I --version
    if ($LASTEXITCODE -ne 0) { throw 'Python could not start.' }

    Prepare-Executable 'runtime\bin\deno.exe' 'deno.exe' '--version'
    foreach ($feature in 'music','video') {
        Prepare-Executable "hosts\$feature\yt-dlp.exe" 'yt-dlp.exe' '--version'
        Prepare-Executable "hosts\$feature\ffmpeg.exe" 'ffmpeg.exe' '-version'
        Prepare-Executable "hosts\$feature\ffprobe.exe" 'ffprobe.exe' '-version'
    }

    foreach ($feature in 'music','video') {
        $hostDir = Join-Path $destination "hosts\$feature"
        $launcher = Join-Path $hostDir 'launch.cmd'
        $lines = @(
            '@echo off'
            'setlocal DisableDelayedExpansion'
            'chcp 65001 >nul'
            'set "PATH=%~dp0..\..\runtime\bin;%PATH%"'
            ('"{0}" -I "%~dp0Host.py"' -f $pythonCommand)
        )
        [IO.File]::WriteAllLines($launcher, [string[]]$lines, (New-Object System.Text.UTF8Encoding($false)))
        $name = "com.media_toolkit.$feature"
        $hostManifest = Join-Path $hostDir 'native-host.json'
        $json = @{ name=$name; description="Media Toolkit $feature"; path=$launcher; type='stdio'; allowed_origins=@("chrome-extension://$id/") } | ConvertTo-Json
        [IO.File]::WriteAllText($hostManifest, $json)
        foreach ($browser in $detected) {
            $key = [Microsoft.Win32.Registry]::CurrentUser.CreateSubKey("$($browser.Registry)\$name")
            try { $key.SetValue('', $hostManifest) } finally { $key.Dispose() }
            Write-Host "$($browser.Name) / $feature : registered"
        }
    }

    Write-Host "Files and native hosts installed: $destination"
    foreach ($browser in $detected) {
        try {
            if ($browser.Name -eq 'Whale') {
                Start-Process -FilePath $browser.Exe -WindowStyle Hidden -ArgumentList @("--load-extension=""$destination""", $browser.Page)
            } else {
                Start-Process -FilePath $browser.Exe -ArgumentList $browser.Page
            }
        } catch {
            Write-Warning "Open $($browser.Page) manually."
        }
        Write-Host "In $($browser.Name), enable Developer mode and select Load unpacked if needed."
    }
    Write-Host "Select: $destination"
    Write-Host 'If already loaded from another folder, keep it until you have tested the new installation.'
    exit 0
} catch {
    Write-Host $_ -ForegroundColor Red
    exit 1
}

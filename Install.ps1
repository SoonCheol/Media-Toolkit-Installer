$ErrorActionPreference = 'Stop'
try {
    $local = [Environment]::GetFolderPath('LocalApplicationData')
    $destination = Join-Path $local 'MediaToolkit'
    $whale = @(
        (Join-Path $env:ProgramFiles 'Naver\Naver Whale\Application\whale.exe'),
        (Join-Path $local 'Naver\Naver Whale\Application\whale.exe')
    ) | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
    if (!$whale) { throw 'Install Naver Whale first, then run this installer again.' }
    $source = Join-Path $PSScriptRoot 'app'
    $manifest = Get-Content -LiteralPath (Join-Path $source 'manifest.json') -Raw | ConvertFrom-Json
    $sha = [Security.Cryptography.SHA256]::Create()
    try { $hash = $sha.ComputeHash([Convert]::FromBase64String($manifest.key)) } finally { $sha.Dispose() }
    $id = -join ($hash[0..15] | ForEach-Object { [char](97 + ($_ -shr 4)); [char](97 + ($_ -band 15)) })
    New-Item -ItemType Directory -Path $destination -Force | Out-Null
    & robocopy.exe $source $destination /E /XJ /R:1 /W:1 /NFL /NDL /NJH /NJS /NP | Out-Null
    if ($LASTEXITCODE -ge 8) { throw 'Could not copy Media Toolkit files.' }
    $python = Join-Path $destination 'runtime\python\python.exe'
    & $python -I --version
    if ($LASTEXITCODE -ne 0) { throw 'Bundled Python could not start.' }
    foreach ($feature in 'music','video') {
        $hostDir = Join-Path $destination "hosts\$feature"
        $launcher = Join-Path $hostDir 'launch.cmd'
        @('@echo off', 'setlocal', 'set "PATH=%~dp0..\..\runtime\bin;%PATH%"', '"%~dp0..\..\runtime\python\python.exe" -I "%~dp0Host.py"') | Set-Content -LiteralPath $launcher -Encoding Ascii
        $name = "com.media_toolkit.$feature"
        $hostManifest = Join-Path $hostDir 'native-host.json'
        $json = @{ name=$name; description="Media Toolkit $feature"; path=$launcher; type='stdio'; allowed_origins=@("chrome-extension://$id/") } | ConvertTo-Json
        [IO.File]::WriteAllText($hostManifest, $json)
        $key = [Microsoft.Win32.Registry]::CurrentUser.CreateSubKey("Software\Naver\Naver Whale\NativeMessagingHosts\$name")
        try { $key.SetValue('', $hostManifest) } finally { $key.Dispose() }
    }
    Start-Process -FilePath $whale -WindowStyle Hidden -ArgumentList @("--load-extension=`"$destination`"", 'whale://extensions')
    Write-Host "Files and native hosts installed: $destination"
    Write-Host 'If Media Toolkit is missing in Whale, enable Developer mode and select Load unpacked.'
    Write-Host "Select: $destination"
    Write-Host 'Keep the old extensions until you have tested the new one.'
    exit 0
} catch {
    Write-Host $_ -ForegroundColor Red
    exit 1
}

# 배포 패키지 재구성

이 문서는 Git에서 제외한 타사 바이너리를 다시 배치하여 기존 `Install.ps1`이 실행 가능한 ZIP을 만드는 절차다. Windows x64와 Google Chrome/Naver Whale을 대상으로 한다. 완전한 번들 배포물 대신 시스템에 설치한 도구를 사용하는 절차는 [README](../README.md)를 참고한다. 소스 자체에는 별도 빌드·번들 단계가 없다.

## 소스 전용 시험용 ZIP

1.0.3 Beta 소스 설치 패키지는 타사 바이너리를 포함하지 않는다. 검증된 원본 커밋으로부터 `tests/build_source_package.py`로 생성하며 SHA-256 확인 파일을 함께 제공한다. Python 3.12 이상과 실행 가능한 yt-dlp/FFmpeg/FFprobe/Deno는 기존 설치 또는 시스템 PATH에서 활용한다. 아래 표는 최초 원본의 번들 재구성 기록이다.

## 필요한 도구와 버전 (원본 번들 기록)

| 구성 요소 | 확인한 버전 | 배치 경로 | 취득처 |
| --- | --- | --- | --- |
| CPython Windows x64 | 3.14.6 | `app/runtime/python/` 전체 설치본 | [Python 3.14.6 공식 배포](https://www.python.org/downloads/release/python-3146/) |
| Deno Windows x64 | 2.9.5 | `app/runtime/bin/deno.exe` | [Deno v2.9.5 공식 배포](https://github.com/denoland/deno/releases/tag/v2.9.5) |
| yt-dlp Windows x64 standalone | 2026.08.19 | `app/runtime/bin/yt-dlp.exe` | [yt-dlp 2026.08.19 공식 배포](https://github.com/yt-dlp/yt-dlp/releases/tag/2026.08.19) |
| FFmpeg·FFprobe Windows x64 | `N-125365-g9a01c1cb6a-20260630` | `app/runtime/bin/ffmpeg.exe`, `app/runtime/bin/ffprobe.exe` 및 Shared 빌드 동반 DLL | [FFmpeg Windows 빌드 프로젝트](https://github.com/BtbN/FFmpeg-Builds) |

원본 FFmpeg 파일의 배포 아카이브 출처는 현재 폴더만으로 확정할 수 없다. 위 빌드 프로젝트에서 Windows x64 빌드를 확보하되, 기존 바이너리와 완전히 같은 파일이 필요하면 보존 중인 로컬 배포본을 사용하고 아래 SHA-256으로 대조한다. 다른 FFmpeg 빌드는 지원 코덱과 라이선스 조건이 다를 수 있다.

현재 번들 Python `site-packages`에는 `certifi==2026.7.22`, `charset-normalizer==3.4.9`, `idna==3.18`, `mutagen==1.48.1`, `requests==2.34.2`, `urllib3==2.7.0`, `yt-dlp==2026.8.19`가 있다. 현재 호스트의 직접 import는 Python 표준 라이브러리뿐이며 yt-dlp는 별도 실행 파일로 호출된다. 기존 번들 구성을 재현하려면 같은 버전을 Python 설치본에 설치한다. 패키지 저장소에서 해당 버전이 제공되지 않으면 임의 대체 전에 실제 호환성을 확인한다.

## 배치와 확인

1. 공식 배포처에서 위 버전의 Windows x64 파일을 받는다. CPython은 Windows 설치본을 `app/runtime/python/`에 준비하고, 필요하면 위 Python 패키지를 해당 `python.exe -m pip`으로 설치한다. 기존 `app/runtime/python/LICENSE.txt` 고지를 유지한다.
2. Deno와 세 실행 파일을 공용 `app/runtime/bin/`에 놓는다. FFmpeg Shared 빌드는 동일 배포 폴더의 DLL과 라이선스 고지를 함께 둔다. 기존 호스트별 번들도 설치기 입력으로 지원한다.
3. 다음 명령으로 경로와 버전을 확인한다.

```powershell
$required = @(
  'app/runtime/python/python.exe', 'app/runtime/bin/deno.exe',
  'app/runtime/bin/yt-dlp.exe', 'app/runtime/bin/ffmpeg.exe', 'app/runtime/bin/ffprobe.exe'
)
$required | ForEach-Object { if (-not (Test-Path -LiteralPath $_)) { throw "Missing: $_" } }
& .\app\runtime\python\python.exe --version
& .\app\runtime\bin\deno.exe --version
& .\app\runtime\bin\yt-dlp.exe --version
& .\app\runtime\bin\ffmpeg.exe -version
& .\app\runtime\bin\ffprobe.exe -version
```

4. 저장소 루트에서 설치용 ZIP을 만든다. 출력은 저장소 밖에 둔다. 다른 이름으로 보관 중인 ZIP을 덮어쓰지 않는다.

```powershell
$archive = Join-Path $env:TEMP 'Media-Toolkit-Installer.zip'
if (Test-Path -LiteralPath $archive) { throw "Archive already exists: $archive" }
Compress-Archive -Path 'Install-Media-Toolkit.cmd','Install.ps1','설치-안내.md','app' -DestinationPath $archive
```

압축 해제 후 기존 `설치-안내.md`를 따른다. 실제 설치를 실행하면 `%LOCALAPPDATA%\MediaToolkit`과 설치된 Chrome/Whale의 현재 사용자 Native Messaging 레지스트리가 바뀐다. ZIP에는 각 타사 배포물의 라이선스·고지 파일을 함께 보존한다.

## 현재 로컬 바이너리 확인값

| 파일 | SHA-256 |
| --- | --- |
| `app/runtime/python/python.exe` | `03168C01B7B7491423350E82C26FEE71F35B43694D1319D3C668BDA6903A0C38` |
| `app/runtime/bin/deno.exe` | `98F8C2A2D470E4CCB04C935C86FF8050817D877762AEC5EAEEB9E409CCB3B9FD` |
| `app/hosts/{music,video}/yt-dlp.exe` | `66674953FE251B89F4D08C5F0E35E0728679BD67AB3D7D05C0562AF101DD3E7A` |
| `app/hosts/{music,video}/ffmpeg.exe` | `B2663834D9162F6EE431E7D864D8AFD7AC385EC289DE70463AF67BEAB6F2257E` |
| `app/hosts/{music,video}/ffprobe.exe` | `3A3525DF7F7722E3131A2E0A4C22063F4B2AE50E25A3A2008CF1F7B9F3804AAF` |

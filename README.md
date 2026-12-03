# Media Toolkit Installer

**1.0.7 Beta** — 사용자 PC 실기 시험용 후보. 정식 배포 완료를 의미하지 않습니다. 소스 설치 ZIP은 Python·yt-dlp·FFmpeg·Deno를 포함하지 않으며 기존 설치 또는 시스템 도구를 활용합니다. [실기 검증 목록](docs/TEST-CHECKLIST.md)을 참고하세요.

Naver Whale용으로 제작된 Media Toolkit 확장 프로그램의 설치 저장소입니다. 현재 설치기는 Google Chrome, Naver Whale 및 Microsoft Edge를 대상으로 합니다. Music, Video, Link 화면과 Music/Video Native Messaging 호스트를 포함합니다. 이 저장소는 기존 확장 ID와 정상 기능을 보존하면서 단계별 개발과 검증을 수행합니다.

## 구성

- `Install-Media-Toolkit.cmd`, `Install.ps1`: Windows 설치 진입점과 실제 설치 절차
- `app/manifest.json`, `app/shell.*`, `app/selection.js`, `app/panel.css`, `app/icons/`: 통합 확장 프로그램
- `app/Music/`, `app/Video/`, `app/Link/`: 기능별 UI와 스크립트
- `app/hosts/paths.py`, `app/hosts/music/`, `app/hosts/video/`: Native Messaging 호스트와 다운로드 처리 소스
- `app/extension-id.txt`: 현재 확장 ID 기록. `manifest.json`의 공개키와 함께 확장 ID의 연속성에 필요
- `설치-안내.md`: 기존 배포본의 사용자 설치 안내

## 설치와 업데이트 구조

설치 프로그램은 Chrome, Whale 및 Edge의 설치 여부를 확인하고 `app/`을 `%LOCALAPPDATA%\MediaToolkit`으로 복사합니다. 번들 실행 파일을 우선하고, 다음으로 PATH의 실행 파일을 찾으며, 없으면 기존 설치 런타임을 사용합니다. Python 3.12 이상(Python 3)을 탐색하고 실제 실행 경로 및 호스트 구문을 검증합니다. yt-dlp, FFmpeg, FFprobe, Deno는 `runtime/bin`에 공용 배치하며 FFmpeg/FFprobe는 같은 배포 폴더의 쌍과 동반 DLL을 사용합니다. Music/Video 호스트용 `launch.cmd`와 `native-host.json`을 생성하고 설치된 각 브라우저의 현재 사용자 Native Messaging 레지스트리에 등록합니다. 설치된 브라우저의 기본 프로필과 Profile N의 확장 등록을 읽기 전용으로 확인하고 이미 등록된 프로필은 중복 로드를 생략합니다. Chrome/Edge는 미등록 프로필의 확장 관리 화면을 열고 직접 로드하도록 안내합니다. Whale의 기존 자동 로드 요청은 미등록으로 판단한 프로필에만 시도합니다. 사용자 지정 프로필 경로, 활성화 여부 및 실제 로드 성공은 브라우저에서 확인합니다.

현재 원본에는 별도 자동 업데이트 서비스나 버전 검사기가 없습니다. 업데이트는 새 배포본으로 설치 프로그램을 다시 실행하는 방식입니다. 설치 전 별도 스테이징 폴더에서 실행 파일·호스트 구문을 검증하고, 기존 설치 폴더를 백업한 뒤 교체합니다. 처리 가능한 등록 실패에서는 폴더 및 레지스트리 기본값을 복구합니다. 이전 설치본 백업은 삭제하지 않습니다. 강제 종료·전원 차단 시 자동 복구는 보장하지 않습니다. 확장 새로고침과 기존 확장 제거는 사용자 확인이 필요합니다.

## 패키지 재구성

대용량 타사 런타임과 실행 파일은 Git에서 제외했습니다. 정확한 배치 경로, 확인한 버전, 취득처, 패키징 방법은 [빌드 안내](docs/BUILD.md)에 있습니다. GitHub 소스 ZIP에는 바이너리가 포함되지 않습니다. 설치기가 누락된 도구를 WinGet으로 설치하고 PATH를 새로 읽습니다. 사용권 동의나 UAC가 필요하면 사용자에게 표시될 수 있습니다. 기존 도구가 발견되면 강제 업그레이드하지 않습니다. WinGet이 없거나 자동 설치를 원하지 않으면 다음 명령을 수동 실행할 수 있습니다.

```powershell
winget install --id Python.Python.3.14 -e
winget install --id yt-dlp.yt-dlp -e
winget install --id Gyan.FFmpeg -e
winget install --id DenoLand.Deno -e
```

`Install-Media-Toolkit.cmd` (자동 감지), `Install-Media-Toolkit.cmd Chrome`, `Install-Media-Toolkit.cmd Whale`, `Install-Media-Toolkit.cmd Edge` 중 하나를 실행하고 [설치 안내](설치-안내.md)를 따릅니다. 기존 완전한 배포 ZIP을 사용할 때는 번들 실행 파일을 활용할 수 있습니다.

설치하지 않고 준비 단계만 시험하려면 `powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Install.ps1 -ValidateOnly`를 사용합니다. `-ValidateOnly`는 WinGet 설치도 수행하지 않습니다. `-NoDependencyInstall`은 실제 설치 시 외부 도구 자동 설치를 비활성화합니다. 실제 설치 전 모든 브라우저와 다운로드 작업을 종료하세요. 브라우저별 선택 설치도 공용 파일은 함께 업데이트합니다. 이전에 설치된 다른 브라우저의 레지스트리와 프로필을 삭제하지 않습니다.

현재 확인한 상태와 제외 범위는 [CURRENT-STATUS.md](docs/CURRENT-STATUS.md)를 참고하세요. 확장 ID 및 정상 UI, 다운로드 저장 경로를 유지합니다.

## 브라우저 등록 복구

`Install-Media-Toolkit.cmd Chrome -Repair` 또는 `Install-Media-Toolkit.cmd Edge -Repair`를 사용하면 기존 등록 기록이 있어도 해당 브라우저의 확장 관리 화면을 엽니다. 등록 기록은 실제 로드 증명이 아니며, 최초 로드는 브라우저가 요구하는 사용자 승인 절차를 따릅니다. 등록 경로가 다른 경우 기존 확장을 유지하고 사용자 확인을 요청합니다. 공용 파일 설치와 브라우저 확장 등록 상태를 별도로 표시합니다.

## 설치 폴더 및 문제 해결

- 모든 브라우저의 공용 확장 등록 폴더: `%LOCALAPPDATA%\MediaToolkit`
- 일반적인 실제 경로: `C:\Users\<Windows 사용자명>\AppData\Local\MediaToolkit`
- 탐색기 주소창에 위 환경변수 경로를 입력하면 숨김 폴더도 열 수 있습니다. 압축을 풀었던 원본 app 폴더를 등록하지 마세요.
- 설치 후에도 공용 폴더 안의 README.md 및 설치-안내.md에서 확인할 수 있습니다.

| 문제 | 해결 방법 |
| --- | --- |
| WinGet 미설치 또는 실행 불가 | 설치기가 앱 설치 관리자 재등록을 한 번 시도합니다. 실패하면 [Microsoft 공식 앱 설치 관리자 안내](https://learn.microsoft.com/ko-kr/windows/msix/app-installer/install-update-app-installer)에서 설치 또는 업데이트하고 배치를 다시 실행하세요. |
| 필수 도구 설치 실패 | 화면의 패키지 ID와 종료 코드를 확인하세요. 인터넷 연결, 사용권 동의, 관리자 승인 여부를 확인하고 표시된 수동 설치 명령을 실행한 뒤 배치를 다시 실행하세요. |
| 설치 후 도구 감지 실패 | 설치기를 닫고 새로 실행하세요. 계속 실패하면 PATH와 도구의 정상 실행 여부를 확인하세요. |
| FFmpeg/FFprobe 불일치 | 동일 배포본의 두 실행 파일과 필요한 DLL을 함께 준비하세요. |
| 파일 복사/교체 실패 | 다운로드 작업을 끝내고 모든 브라우저를 종료한 후 다시 실행하세요. 백업 폴더는 삭제하지 마세요. |
| 확장이 목록에 없음 | chrome://extensions/ 또는 edge://extensions/ 또는 whale://extensions 에서 개발자 모드를 켜고 위 공용 폴더를 압축 해제된 확장으로 로드하세요. |
| Native host not found | 설치 배치를 다시 실행한 후 해당 브라우저의 확장을 새로고침하고 재시험하세요. |
| 기존 확장이 다른 경로에 등록됨 | 기존 확장 설정을 보존한 뒤 공용 설치 경로로 전환하세요. 브라우저 설정을 강제 변경하지 않습니다. |

WinGet이 정상 작동할 때 필요한 항목만 직접 설치합니다.

```powershell
winget install --id Python.Python.3.14 --exact --source winget --no-upgrade
winget install --id yt-dlp.yt-dlp --exact --source winget --no-upgrade
winget install --id Gyan.FFmpeg --exact --source winget --no-upgrade
winget install --id DenoLand.Deno --exact --source winget --no-upgrade
```

사용권 동의 및 관리자 승인은 사용자에게 맡깁니다. 외부 도구 설치는 자동 롤백하지 않습니다. 설치 실패 시 Media Toolkit의 복구 메시지 및 백업 경로를 확인하세요.

## 음원 품질 (1.0.7 Beta)

기본값은 원본 최고 음질이며 전체 음원을 원본 컨테이너 및 바이트 그대로 저장합니다. 원본 분할은 패킷 경계 기준 스트림 복사이므로 절단 시점이 조금 다를 수 있습니다. MP3 128/192/320은 최대값으로 적용하고 실제 오디오 평균 비트레이트 이하의 지원 단위로 내림합니다. 98 kbps 원본은 MP3 최대 320 선택 시 96 kbps 목표로 인코딩합니다. 코덱 변환은 손실 가능성이 있으며 원본과 동일 음질을 보장하지 않습니다. M4A는 AAC 원본을 우선 선택하고 전체 AAC는 복사합니다. 필요한 AAC 변환은 원본 비트레이트 및 192 kbps 이하 목표로 수행합니다. WAV는 편집용 PCM이므로 용량 제한 대상이 아닙니다. 앨범아트는 MP3 선택 시만 지원합니다. 원본 저장은 다운로드에 걸리는 시간을 보장하지 않습니다.

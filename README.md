# Media Toolkit Installer

Naver Whale용으로 제작된 Media Toolkit 확장 프로그램의 설치 저장소입니다. 현재 설치기는 Google Chrome과 Naver Whale을 지원합니다. Music, Video, Link 화면과 Music/Video Native Messaging 호스트를 포함합니다. 이 저장소는 설치 및 업데이트 방식을 분석하고 다른 확장 프로그램에서 참고할 수 있도록 보존합니다.

## 구성

- `Install-Media-Toolkit.cmd`, `Install.ps1`: Windows 설치 진입점과 실제 설치 절차
- `app/manifest.json`, `app/shell.*`, `app/selection.js`, `app/panel.css`, `app/icons/`: 통합 확장 프로그램
- `app/Music/`, `app/Video/`, `app/Link/`: 기능별 UI와 스크립트
- `app/hosts/paths.py`, `app/hosts/music/`, `app/hosts/video/`: Native Messaging 호스트와 다운로드 처리 소스
- `app/extension-id.txt`: 현재 확장 ID 기록. `manifest.json`의 공개키와 함께 확장 ID의 연속성에 필요
- `설치-안내.md`: 기존 배포본의 사용자 설치 안내

## 설치와 업데이트 구조

설치 프로그램은 Chrome과 Whale의 설치 여부를 확인하고 `app/`을 `%LOCALAPPDATA%\MediaToolkit`으로 복사합니다. 번들 런타임을 우선 사용하며, 없는 실행 파일은 PATH에서 찾은 설치된 프로그램을 복사합니다. 번들 Python이 없으면 Python Launcher의 `py -3.14`를 사용해 실제 Python 경로를 찾습니다. Music/Video 호스트용 `launch.cmd`와 `native-host.json`을 생성하고 설치된 각 브라우저의 현재 사용자 Native Messaging 레지스트리에 등록합니다. Chrome에서는 확장 관리 화면을 열며 사용자가 개발자 모드에서 설치 폴더를 직접 로드합니다. Whale의 기존 자동 로드 요청은 유지합니다.

현재 원본에는 별도 자동 업데이트 서비스나 버전 검사기가 없습니다. 업데이트는 새 배포본으로 설치 프로그램을 다시 실행하는 방식입니다. `robocopy /E`는 기존 설치 폴더와 병합하므로 배포본에서 제거한 파일도 설치 폴더에 남을 수 있습니다. 확장 새로고침과 기존 확장 제거는 사용자 확인이 필요합니다.

## 패키지 재구성

대용량 타사 런타임과 실행 파일은 Git에서 제외했습니다. 정확한 배치 경로, 확인한 버전, 취득처, 패키징 방법은 [빌드 안내](docs/BUILD.md)에 있습니다. GitHub 소스 ZIP에는 이 바이너리가 포함되지 않으므로 다음 의존성을 먼저 설치할 수 있습니다.

```powershell
winget install --id Python.Python.3.14 -e
winget install --id yt-dlp.yt-dlp -e
winget install --id Gyan.FFmpeg -e
winget install --id DenoLand.Deno -e
```

설치 후 `Install-Media-Toolkit.cmd`를 실행하고 [설치 안내](설치-안내.md)를 따릅니다. 기존 완전한 배포 ZIP을 사용할 때는 번들 실행 파일을 활용할 수 있습니다.

현재 확인한 상태와 제외 범위는 [CURRENT-STATUS.md](docs/CURRENT-STATUS.md)를 참고하세요. 확장 프로그램 및 다운로드 호스트 원본은 유지하며 설치기만 변경했습니다.

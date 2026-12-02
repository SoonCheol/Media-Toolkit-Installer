# 현재 상태

최초 등록 확인일: 2026-11-25 (Asia/Seoul)

## 2026-12-02 01단계: Native Messaging 안정성

- Music/Video의 프레임 입출력과 URL·영상 ID 검증을 `app/hosts/native.py`에 공통화했다. 기존 응답 필드, 호스트 이름, 확장 ID, 설치 경로는 유지한다.
- 양쪽 수신 및 응답의 1 MiB 제한, 불완전한 프레임, JSON 객체 검사, 제목·트랙·옵션 타입 검증을 추가했다. Music/Video의 기존 URL 지원 대상 차이는 03단계에서 검토한다.
- Video의 새 진단 로그에는 URL·전체 요청·명령 인자를 기록하지 않고, 256 KiB 순환 로그(백업 1개)를 사용한다. 기존 로그는 임의 삭제하지 않는다.
- `python -m unittest discover -s tests -v`로 공용 모듈 회귀 테스트를 실행할 수 있다. 실제 Windows Native Messaging 및 브라우저 다운로드 통합 테스트는 별도 필요하다.
- 01단계 자동 검증: Linux / Python 3.13.5에서 구문 검사 및 단위·모의 호스트 테스트 16개 통과. 공용 모듈, Music 4개 음원 형식·분할·목록·선택 요청, Video 단일·목록·선택 요청, 잘못된 요청 차단, 로그 로테이션과 새 로그 개인정보 최소화, 임시 파일 덮어쓰기 방지를 검증했다. yt-dlp 및 워커 실행은 모의 처리했다.
- 기존 수정안의 ASCII 이스케이프가 한글 대형 응답을 불필요하게 1 MiB 초과시키는 사례를 재현하여 실제 UTF-8 인코딩으로 변경했다. 추가 회귀 테스트 포함. Windows 설치·레지스트리·Chrome/Whale 연동 및 실제 다운로드·인코딩·Windows 파일 보존은 미검증.
- 확장 버전은 1.0.2 유지. 01단계 구현·자동 검증을 main에 반영할 수 있으나 실제 배포 및 실기 완료는 별도 검증을 요구한다.

## 확정 개발 로드맵

| 단계 | 작업 | 상태 |
| --- | --- | --- |
| 01 | 안정성·보안 및 공통 모듈 | 구현·자동 검증 통과, Windows 실기 미검증 |
| 02 | 설치기 개선 및 런타임 공용화 | 대기 |
| 03 | 다운로드·타임스탬프 개선 | 대기 |
| 04 | UI 오류 및 규격 통일 | 대기 |
| 05 | 다운로드·인코딩 성능 최적화 | 대기 |
| 06 | 미사용 코드·파일·권한 정리 | 대기 |
| 07 | 통합 테스트 및 배포 | 대기 |

개발 합의: 기존 저장소와 main, 확장 ID 및 호스트 이름, 정상 기능과 UI, 기존 다운로드 파일 보존. 단계별 검증과 커밋, 공통화·표준화 우선, 실기 미검증 사항은 완료로 처리하지 않는다. Gemini는 독립 코드 검토만 수행한다. 최고 화질은 해상도 우선 및 VP9·AV1 MP4 호환성을 검증한다. M4A 스트림 복사는 FFprobe로 실제 코덱 확인 후 적용하고 타임스탬프 분할 정확도를 보존한다. 성능은 실제 측정 결과로 판단한다. 설치 CMD의 pause는 의도된 사용자 확인 절차로 유지한다.

## 2026-12-02 설치기 변경

- Chrome 및 Whale 설치 감지와 각 브라우저의 현재 사용자 Native Messaging 등록을 추가했다. 기존 확장 ID 및 Music/Video 호스트 이름은 유지한다.
- 번들 실행 파일을 우선 사용하고, 번들이 없는 GitHub 소스 ZIP에서는 설치된 Python 3.14(Python Launcher), yt-dlp, FFmpeg/FFprobe, Deno를 활용하도록 변경했다.
- Chrome은 수동 압축해제 확장 로드를 안내하고 Whale은 기존 자동 로드 요청을 유지한다.
- 사용자 제공 로그에서 별도 수동 Chrome 등록 후 Music 다운로드, Deno 처리, MP3 인코딩 및 커버 삽입이 완료된 것을 확인했다. 변경된 통합 설치기의 Windows 실기 설치 및 Video 다운로드 검증은 별도로 필요하다.

## 등록 대상

- 로컬 프로젝트: `E:\Codex\Media-Toolkit-Installer`
- GitHub: `SoonCheol/Media-Toolkit-Installer`, 비공개 저장소, `main` 브랜치
- 등록 전에는 로컬 `.git`과 원격 설정이 없었고, 계정의 기존 저장소 목록에 같은 프로젝트가 없었다.
- 등록 작업은 기존 프로그램 소스와 설치 스크립트의 내용을 바꾸지 않는다.

## 확인한 배포 구조

- 확장 manifest 버전: `1.0.2`. `manifest.json`의 공개키와 `extension-id.txt`는 보존한다.
- 최초 등록 당시 설치: CMD에서 PowerShell을 호출하며 `%LOCALAPPDATA%\MediaToolkit`에 `app/`을 `robocopy /E`로 복사한다. 번들 Python 검사, 두 Native Messaging 호스트의 launcher·manifest 생성, 현재 사용자 레지스트리 등록, Whale 압축해제 확장 로드 요청 순서다.
- 업데이트: 현재 소스에 별도 자동 업데이트·버전 검사·롤백 로직은 없다. 같은 설치 스크립트를 새 배포본에서 다시 실행하는 수동 갱신 경로만 확인했다. 복사 시 제거된 파일은 자동 정리되지 않는다.
- Music/Video 호스트는 각각 로컬 yt-dlp와 FFmpeg를 호출한다. Deno는 번들 실행 경로에 놓이고 생성되는 launcher의 `PATH`에 추가된다.

## Git 제외 범위

| 패턴/경로 | 이유 |
| --- | --- |
| `app/runtime/python/*` 중 `LICENSE.txt` 제외 | 3,438개 파일의 번들 CPython·설치 패키지·캐시. 배포물 재구성 시 필요 |
| `app/runtime/bin/` | Deno 실행 파일 |
| `app/hosts/*/*.exe` | Music/Video 각각의 yt-dlp·FFmpeg·FFprobe 실행 파일 6개 |
| `__pycache__/`, `*.py[cod]` | Python 캐시 |
| `app/hosts/*/launch.cmd`, `app/hosts/*/native-host.json` | 설치 중 생성되는 사용자별 경로·등록 파일 |
| `build/`, `dist/`, `out/`, `release/`, 압축·설치 패키지 | 빌드·배포 산출물 |
| `.env*`, 인증서·개인키·토큰 파일, 로그·임시 파일 | 로컬 설정과 인증정보·실행 기록 |

제외 파일은 로컬에서 삭제하지 않았다. 필수 바이너리의 위치·버전·재구성 절차는 [BUILD.md](BUILD.md)에 기록했다.

## 검증 경계

등록 작업에서는 파일 목록, 바이너리 버전과 SHA-256, 일차 소스의 인증정보 패턴을 확인했다. 실제 설치, 레지스트리 변경, 다운로드 기능 실행은 수행하지 않았다.

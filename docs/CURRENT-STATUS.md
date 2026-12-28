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

## 2026-12-02 02-1단계: 공용 런타임 경로

- Music/Video의 yt-dlp.exe 및 FFmpeg 참조를 공용 경로 선택 모듈로 변경한다. FFprobe를 포함한 세 실행 파일이 모두 runtime/bin에 존재하는 경우에만 공용 경로를 사용하고, 그렇지 않으면 기존 호스트별 경로를 유지한다.
- Linux/Python 3.13.5에서 전체 호스트 구문 검사와 회귀 테스트 24개 통과(기존 16개, 경로 5개, 공유 실행 인자 3개). 다운로드 및 인코딩 명령은 모의 실행. 실제 Windows 실행 파일·DLL·브라우저 연동은 미검증.
- 설치기 자체는 아직 변경하지 않았다. 다음 작업은 Python 탐색, Shared DLL 배치, 스테이징 및 복구 절차의 구현과 검증이다. 기존 CMD pause와 확장 ID, Native Messaging 호스트 이름, 다운로드 경로는 유지한다.

## 2026-12-03 02-2~02-5단계 설치기 개선

- 별도 스테이징 디렉터리에서 의존성 실행 및 Python 호스트 구문 검증 후 기존 설치를 백업하고 교체하는 방식으로 변경. Python 3.12 이상(Python 3) 탐색, 공용 실행 파일 및 동일 FFmpeg/FFprobe 배포 폴더의 DLL 복사, 기존 번들 입력 호환, 레지스트리 기본값 복구 로직 및 `-ValidateOnly` 옵션 작성.
- 설치 CMD pause, 확장 ID, 호스트 이름 및 레지스트리 위치, UI, 다운로드 경로는 유지한다. 이전 설치 백업은 자동 제거하지 않는다. 처리 가능한 설치 예외에서 복구를 시도하며 강제 종료·전원 차단 후 자동 복구는 구현하지 않았다.
- PowerShell 5.1의 Python 인자 인용을 고려하여 Python 검사 코드 내부에 작은따옴표를 사용한다. FFmpeg/FFprobe 실행 버전 일치 확인 및 PATH 우선 탐색(기존 설치는 fallback)을 추가했다. PowerShell 구문·폴더 교체·도구 탐색 모의 테스트 스크립트 작성. GitHub Windows CI #46910655666 및 #46911193133 성공. Python 3.12 회귀 24개, PowerShell 5.1·7 구문/모의 복구, 실제 FFmpeg Shared DLL·yt-dlp·Deno, 스테이징, 신규 설치·재설치 백업, Chrome HKCU 등록, 실제 두 launch.cmd 프레임, WAV 생성/FFprobe, 별도 테스트 키 레지스트리 복구 검증 통과. 실제 브라우저 확장 실행, Whale 등록 실기, WinGet PATH 링크 실기, YouTube 다운로드, 사용자 PC 설치는 미검증.

## 2026-12-03 03-1단계 다운로드 화질 및 타임스탬프 개선

- FFprobe 실제 오디오 스트림 길이 검증, 유효하지 않은 분할 경계 인코딩 전 차단, 해상도 우선 yt-dlp 포맷 선택, MP4 remux 및 후처리 덮어쓰기 방지.
- Windows CI #46912228184: Python 3.12 회귀 32개 전부 통과. 실제 FFmpeg 5초 WAV의 2초/3초 분할, 기존 파일 보존, VP9/AV1 MP4 mux 및 디코딩, 실제 yt-dlp 오프라인 형식 선택(2160p/1080p/720p) 검증. 설치기 회귀도 통과.
- 실제 YouTube 다운로드와 Windows 기본 재생 앱의 코덱 호환성, Chrome/Whale UI 및 사용자 PC 실기 미검증. URL 인식 통일은 03-2단계로 남음.

## 2026-12-03 03-2단계 URL 및 타임스탬프 인식 통일

- Music/Video 팝업 및 양쪽 Python 호스트에 공통 URL 계약 적용: 일반/모바일/Music/단축/Shorts/live/embed 및 플레이리스트 인식, 영상 ID와 목록 ID 검증, HTTPS 표준 대상 전달, 비지원 주소 차단.
- 설명란 자동 추출은 기존 데스크톱 www.youtube.com/watch 콘텐츠 스크립트 범위 유지. 다른 지원 주소에서는 수동 타임라인 가능. 제목 뒤 타임스탬프 인식, 긴 타임스탬프 직렬화 개선, 잘못된 초기 트랙 수와 비지원 페이지 버튼 수정.
- Windows CI #46915336382 통과: Python 회귀 35개(실제 FFmpeg/yt-dlp 포함), Node 공통 URL 사례 23개와 타임라인, JS 구문, 실제 설치기 회귀. 브라우저 UI/실제 서비스 다운로드는 미검증.

## 2026-12-03 04단계 UI 오류 수정

- 기존 500px 폭 및 550px iframe 크기, 탭·버튼 배치를 유지. Music/Video 패널의 강제 600px 높이 및 overflow:hidden을 제거하여 콘텐츠가 넘치면 스크롤로 하단 접근 가능. Music 닫기 버튼은 최상위 창을 대상으로 하고, Video 설치 오류 안내 파일명을 수정했다.
- Windows CI #46916334571 성공: Python 회귀 35개, URL 23개, JS 구문, 실제 설치기 회귀 및 실제 Chrome headless에 HTML/CSS/JS 로드(확장 API는 모의 처리), 탭 전환, URL 버튼 활성화, 푸터 스크롤, 최상위 닫기 호출 확인.
- 사용자 PC의 실제 확장 toolbar 팝업, Whale, 다운로드는 미검증. 첫 CI #46915886834는 테스트 로그 한글 출력 인코딩 실패로 스크립트 수정 후 재검증했다.

## 2026-12-03 05-1단계 스트림 복사

- 실제 FFprobe 코덱이 AAC인 분할 없는 M4A 추출에만 스트림 복사 적용. 분할과 비AAC는 기존 AAC 인코딩 유지. 실제 MJPEG 커버만 패킷 복사, 실패 시 임시 출력 삭제 후 기존 인코딩으로 재시도.
- Windows CI #46916780501 성공. 실제 AAC 및 JPEG 패킷 동일성, AAC 분할 길이, 비AAC 변환, 실패 복구를 검증했다.
- Linux FFmpeg 60초 AAC 스테레오 3회 중앙값: 인코딩 1.193초, 복사 0.078초. MP3 15초 4구간 순차 0.909초, 2개 병렬 0.485초, 4개 병렬 0.313초(출력 SHA-256 동일). 다운로드 시간 제외. 실제 사용자 PC/YouTube 속도는 미측정. 병렬 적용은 별도 검증한다.

## 2026-12-03 05-2단계 병렬 인코딩

- CPU 논리 코어 수의 절반, 트랙 수, 최대 4개 중 최솟값을 사용한다. 인코딩 완료 전에는 최종 출력 폴더에 파일을 게시하지 않으며 순서와 파일 이름은 유지한다.
- Windows CI #46917206256 성공: 회귀 42개 전부 통과. 15초 MP3 4구간 순차 0.710초, 2개 병렬 0.445초, 4개 병렬 0.337초(3회 중앙값). 출력 SHA-256 동일, 분할 길이, 인코더 실패 시 기존 파일 보존 확인. AAC 재검증 0.657초/0.049초.
- 네트워크 다운로드 병렬화는 실제 서비스의 속도·제한·안정성 측정 근거가 없어 적용하지 않는다. 실제 YouTube/사용자 PC 측정은 미검증.

## 2026-12-03 06단계 미사용 코드·파일·권한 정리

- 사용하지 않는 scripting/downloads/offscreen/storage 권한과 호출처 없는 Music 서비스 워커 제거. activeTab/nativeMessaging/tabs와 기존 호스트 권한, 공개키·확장 ID 유지. 미참조 구형 아이콘 5개, playlist.css, 사용하지 않는 스타일/변수 제거.
- Windows CI #46921613457 성공: 회귀 42개, URL 사례 23개, 실제 설치기·FFmpeg·yt-dlp 오프라인 회귀 및 Chrome 렌더링 통과. Chrome for Testing 158.0.8127.91에 실제 설치 확장을 로드하여 확장 ID, 축소 권한, 탭 정보 및 Music/Video 두 호스트에 잘못된 요청을 전송하고 실제 오류 응답을 확인했다. 실제 YouTube 다운로드, Whale, 툴바 팝업/사용자 PC 실기는 별도 확인한다.

## 2026-12-03 07단계 시험용 설치 패키지

- 사용자 PC 실기 시험용으로 manifest version 1.0.3, version_name 1.0.3 Beta를 적용했다. 확장 공개키·ID·호스트 이름·저장 경로 및 기능별 UI 버전 표기는 유지한다.
- 소스 ZIP은 검증한 동일 커밋의 원본 아카이브에서 설치 스크립트, 확장 원본, 안내 문서만 선별한다. 타사 바이너리, 생성된 등록 파일 및 사용자 데이터는 포함하지 않는다. 기존 설치 또는 PATH 의존성을 사용한다.
- 압축 파일 무결성 검사, SHA-256, 설치 준비 검증 및 자동 통합 시험을 통과한 경우에만 시험용 GitHub Actions 산출물을 제공한다. 정식 릴리스와 실기 완료 처리는 별도이다.
- 사용자 PC Chrome/Whale 실제 확장 및 YouTube 다운로드, Windows 기본 재생 앱 VP9/AV1 호환성, 실제 서비스 네트워크 성능은 [실기 검증 목록](TEST-CHECKLIST.md)에 따라 확인한다.

- Windows CI [#46922089354](https://github.com/SoonCheol/Media-Toolkit-Installer/actions/runs/46922089354) 성공: 회귀 42개 전부, 실제 설치기·레지스트리, FFmpeg·yt-dlp 오프라인 시험, URL 23개, Chrome UI 렌더링 및 Chrome for Testing 실제 확장 ID/두 호스트 오류 응답 통과.
- 시험용 설치 패키지 [Media-Toolkit-1.0.3-Beta](https://github.com/SoonCheol/Media-Toolkit-Installer/actions/runs/46922089354/artifacts/15628556492) 생성 및 업로드 확인. 41개 파일, 원본 후보 커밋 `b6aca826e6ea34ab0eece21c6986d3639c109128`, 내부 소스 ZIP SHA-256 `4da80103533ce4b7eea125637dc0220871f1110b7842c328e588bb92d3407f73`. 압축 해제 후 ValidateOnly 실행 통과, 기존 설치 manifest 해시 보존. GitHub Actions 산출물 보존 30일. 정식 릴리스/사용자 PC 실기는 미완료.
- 원본 커밋 `621cb0e`과 비교하여 설치 CMD, 확장 ID 파일 및 공개키, 다운로드 경로 모듈, shell HTML/CSS, Link 스크립트가 동일함을 확인했다.

## 2026-12-03 1.0.4 Beta 수정안

- Music/Video/Link 개별 버전 표시를 제거하고 manifest의 version_name 또는 version을 공통 version.js로 표시한다. 기존 공개키 및 확장 ID 유지.
- Chrome/Whale/Edge 설치 감지와 선택 설치 인자, 기본 경로의 Default 및 Profile N 등록 상태 읽기 전용 검사, 중복 로드 건너뛰기, 동일 Native Messaging 레지스트리 기본값 쓰기 생략. 등록 흔적은 활성화/로드 성공을 보장하지 않는다. 사용자 지정 프로필 경로는 자동 감지하지 않는다.
- 필수 도구가 발견되지 않으면 WinGet의 정확한 패키지 ID로 설치 후 PATH를 재검색한다. ValidateOnly 및 NoDependencyInstall에서는 외부 도구 설치 금지. 이미 발견된 실행 파일이 손상됐으면 기존 검증에서 중단하며 강제 교체하지 않는다.
- Chrome/Edge 최초 등록은 수동 Load unpacked가 필요하다. Whale 자동 로드는 기존 동작을 유지하되 미등록 프로필에 한정한다. WinGet이 설치한 외부 앱은 Media Toolkit 자체 롤백 대상이 아니다.
- Windows CI 및 실제 사용자 PC 검증 전까지 후보 상태로 관리한다.

- 팝업 외곽 높이를 590px로 제한하고 탭 영역 아래 iframe을 남은 높이에 맞춘다. 바깥 스크롤을 제거하고 Music/Video/Link 내부 스크롤바 표시만 숨긴다. 휠·키보드 스크롤 및 하단 접근을 유지한다. Chrome 렌더링 회귀 시험에 추가했다.

## 확정 개발 로드맵

| 단계 | 작업 | 상태 |
| --- | --- | --- |
| 01 | 안정성·보안 및 공통 모듈 | 구현·자동 검증 통과, Windows 실기 미검증 |
| 02 | 설치기 개선 및 런타임 공용화 | 구현·Windows CI 설치 검증 통과, 브라우저/사용자 PC 실기 미검증 |
| 03 | 다운로드·타임스탬프 개선 | 구현·Windows CI 검증 통과, 브라우저/실제 다운로드 미검증 |
| 04 | UI 오류 및 규격 통일 | 구현·Chrome headless 검증 통과, 실제 확장 팝업 미검증 |
| 05 | 다운로드·인코딩 성능 최적화 | 스트림 복사·병렬 인코딩 Windows 검증 통과, 네트워크 최적화 보류 |
| 06 | 미사용 코드·파일·권한 정리 | 구현·실제 Chrome 확장/호스트 자동 검증 통과 |
| 07 | 통합 테스트 및 배포 | 자동 통합 검증·1.0.3 Beta 패키지 완료, 사용자 PC 실기 및 정식 배포 대기 |

개발 합의: 기존 저장소와 main, 확장 ID 및 호스트 이름, 정상 기능과 UI, 기존 다운로드 파일 보존. 단계별 검증과 커밋, 공통화·표준화 우선, 실기 미검증 사항은 완료로 처리하지 않는다. Gemini는 독립 코드 검토만 수행한다. 최고 화질은 해상도 우선 및 VP9·AV1 MP4 호환성을 검증한다. M4A 스트림 복사는 FFprobe로 실제 코덱 확인 후 적용하고 타임스탬프 분할 정확도를 보존한다. 성능은 실제 측정 결과로 판단한다. 설치 CMD의 pause는 의도된 사용자 확인 절차로 유지한다.

## 2026-12-02 설치기 변경

- Chrome 및 Whale 설치 감지와 각 브라우저의 현재 사용자 Native Messaging 등록을 추가했다. 기존 확장 ID 및 Music/Video 호스트 이름은 유지한다.
- 번들 실행 파일을 우선 사용하고, 번들이 없는 GitHub 소스 ZIP에서는 설치된 Python 3.14(Python Launcher), yt-dlp, FFmpeg/FFprobe, Deno를 활용하도록 변경했다.
- Chrome은 수동 압축해제 확장 로드를 안내하고 Whale은 기존 자동 로드 요청을 유지한다.
- 사용자 제공 로그에서 별도 수동 Chrome 등록 후 Music 다운로드, Deno 처리, MP3 인코딩 및 커버 삽입이 완료된 것을 확인했다. 변경된 통합 설치기의 Windows 실기 설치 및 Video 다운로드 검증은 별도로 필요하다.

## 등록 대상

- 로컬 프로젝트: `E:\Codex\Media-Toolkit-Installer`
- GitHub: `SoonCheol/Media-Toolkit-Installer`, 공개 저장소, `main` 브랜치
- 등록 전에는 로컬 `.git`과 원격 설정이 없었고, 계정의 기존 저장소 목록에 같은 프로젝트가 없었다.
- 등록 작업은 기존 프로그램 소스와 설치 스크립트의 내용을 바꾸지 않는다.

## 확인한 배포 구조

- 확장 manifest 후보 버전: `1.0.4` (`1.0.4 Beta`). `manifest.json`의 공개키와 `extension-id.txt`는 보존한다.
- 최초 등록 당시 설치: CMD에서 PowerShell을 호출하며 `%LOCALAPPDATA%\MediaToolkit`에 `app/`을 `robocopy /E`로 복사한다. 번들 Python 검사, 두 Native Messaging 호스트의 launcher·manifest 생성, 현재 사용자 레지스트리 등록, Whale 압축해제 확장 로드 요청 순서다.
- 업데이트: 수동 설치 실행 시 새 스테이징 검증 및 이전 설치 백업/예외 복구를 사용한다. 자동 업데이트 서비스 및 강제 종료 후 자동 복구는 없다.
- Music/Video 호스트는 공용 runtime/bin을 우선 사용하고 기존 배치 경로는 호환용으로 유지한다. Deno는 번들 실행 경로에 놓이고 생성되는 launcher의 `PATH`에 추가된다.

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

## 1.0.5 Beta 설치기 수정 후보

- 사용자 PC에서 Chrome 제거 후 경로 기록만 남아 등록을 오판한 사례 및 Edge 호스트만 등록된 사례를 보고받았다. 등록 기록의 location, 경로, manifest 공개키에서 계산한 ID, 제거·비활성화 흔적을 검사한다. 동일 경로의 유효한 기록도 실제 실행 증명으로 취급하지 않는다.
- `-Repair`로 기록과 무관하게 선택한 브라우저의 관리 화면을 열 수 있다. 사용자 설정을 수정하거나 보안 정책을 우회하지 않는다. 공용 파일과 확장 등록 상태를 별도로 출력한다.
- 사용자용 설치기 출력 한글화 및 PowerShell 5.1 UTF-8 BOM. 외부 도구 자체 출력 언어는 제어하지 않는다. 사용자 PC 실기 미검증.

- 1.0.5 Beta Windows CI #47054842003 성공, 설치 ZIP artifact 15695155691 생성 확인.

## 1.0.6 Beta 설치 편의 개선 후보

- WinGet 실행 확인 및 공식 App Installer 재등록 1회 시도, 실패 시 공식 안내 및 재실행 방법 표시. ValidateOnly 및 NoDependencyInstall에서는 재등록 금지. 사용권/UAC 승인 유지.
- 패키지 ID, 종료 코드, 수동 설치 명령 표시. README 및 설치 안내를 설치 폴더에도 복사. 실제 WinGet 미설치 환경의 복구는 미검증; 모의 회귀와 설치 문서 확인 시험 추가.

- 1.0.6 Beta Windows CI #47061340936 성공.

## 1.0.7 Beta 음원 처리 개선 후보

- 원본 최고 음질 기본값, 원본 전체 무변환 저장 및 패킷 경계 분할. MP3 최대 128/192/320 설정과 실제 오디오 평균 비트레이트 기반 내림. AAC 원본 우선 선택 및 기존 AAC 복사 유지. 비트레이트 미확인 시 강제 변환 금지. WAV/MP3 앨범아트 유지. 실제 사용자 다운로드 및 분할 정확도는 실기 확인 필요. 자동 시험은 별도 CI 결과에 따른다.

## 1.0.8 Beta 후보

- 원본 Opus를 Ogg Opus로 스트림 복사, 제목 및 선택한 JPEG 썸네일을 METADATA_BLOCK_PICTURE에 저장. MP3도 제목 태그 기록. MP3 선택지 하나로 통합(원본 이하, 최대 320 kbps). 이전 품질 값은 자동 옵션으로 호환. 기존 설치기 유지. Music MetaFill 수정 없음. Linux FFmpeg 명령 단독 시험에서 Opus 151개 오디오 패킷 해시, 한글 제목, JPEG 바이트 일치 확인. 전체 Windows CI 및 사용자 PC는 미검증.

- CI #17 (47179342383) failed before FFmpeg invocation because redirected stdout used CP1252 and Korean progress output raised UnicodeEncodeError. Worker-only UTF-8 stdio and safe logging fallback added; native messaging framing untouched. Regression test simulates strict CP1252, then verifies UTF-8 output. Linux FFmpeg 7.1.5 command-level recheck: 151/151 audio packet hashes identical, Korean title exact, attached JPEG packet hash identical. Windows rebuild pending.


## 1.0.8 Beta — 설명란 타임스탬프 추출 URL 호환 수정

- `youtube.com` 및 `www.youtube.com`의 `/watch` 페이지 모두에서 설명란 추출 콘텐츠 스크립트가 주입되도록 manifest matches/host_permissions 확장.
- 팝업의 설명란 추출 활성화 조건도 두 호스트를 허용하도록 공통 URL helper로 통일.
- 댓글 추출은 변경하지 않음. 기존 설명란 확장 및 파싱 로직 유지.
- `tests/test_browser_helpers.cjs`에 두 호스트 허용, HTTP·모바일·Shorts 제외 및 manifest 회귀 테스트 추가. Windows CI 대기.

- Follow-up: popup now injects `Music/timeline.js` and `Music/Content.js` on demand when an already-open YouTube tab has no content-script listener. Added `scripting` permission and an idempotency guard to avoid duplicate listeners. Both video-info initialization and manual description extraction use the same retry/injection helper. Windows CI pending.


## 1.0.8 Beta — 설명란 타임스탬프 형식 및 자동 불러오기 보완

- YouTube 설명란의 `제목 (02:54)` 및 `제목 (아티스트) (02:54)` 형식을 타임스탬프 파서에서 지원하도록 수정.
- 영상 정보 확인 후 설명란 타임스탬프를 자동으로 불러오며, 수동 버튼도 동일한 추출 함수를 사용하도록 통일.
- 설명란 추출 실패 시 수동 버튼에 타임스탬프 미발견 상태를 표시. 댓글 추출 및 다운로드/설치 로직은 변경하지 않음.
- 회귀 테스트에 실제 사용자 화면과 같은 괄호형 챕터 4개를 추가. Windows CI 대기.

## 1.0.10 Beta — 설명란 추출 빌드 복구

- 1.0.8 후보의 원본 오디오 보존, 제목 태그, 설치기 및 공통 버전 표시를 유지.
- 설명란 자동/수동 추출 및 괄호형 타임스탬프 테스트의 줄바꿈 수정.
- CI는 푸시된 커밋을 직접 빌드하도록 변경. Windows CI 및 사용자 실기 검증은 결과 확인 전까지 미완료.

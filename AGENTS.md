# AGENTS.md

## 목적과 범위

이 저장소는 Media Toolkit의 원본을 보존하면서 승인된 개발 로드맵에 따라 개선하는 저장소다. 요청 없이 기존 설치 스크립트, 확장 소스, Native Messaging 호스트, manifest의 공개키와 확장 ID를 수정하지 않는다. 다른 확장에 방식을 적용할 때는 먼저 이 저장소의 실제 설치 흐름을 확인한다.

## 활성 구조

- `Install-Media-Toolkit.cmd`가 `Install.ps1`을 호출한다.
- `Install.ps1`은 `app/`을 사용자별 설치 경로에 복사하고 Music/Video 호스트 launcher·manifest·레지스트리 항목을 생성한다.
- `app/manifest.json`과 `app/Music/`, `app/Video/`, `app/Link/`는 확장 원본이다.
- `app/hosts/paths.py`, `app/hosts/music/Host.py`, `app/hosts/video/Host.py`, `app/hosts/video/downloader.py`는 호스트 원본이다.
- `app/runtime/bin/` 및 번들 Python을 우선 사용하며 기존 호스트별 실행 파일 배치도 호환한다. 타사 바이너리는 Git에서 제외한다. 재구성은 `docs/BUILD.md`를 따른다.

## 작업 규칙

- 통합 확장 버전은 manifest.json의 version 및 version_name만 기준으로 사용한다. Music/Video/Link는 공통 version.js로 읽어 표시하며 개별 기능 버전을 고정하지 않는다.

- 먼저 `git status`, 원격 설정, `README.md`, `docs/CURRENT-STATUS.md`의 관련 부분을 확인한다.
- 설치/업데이트 동작을 바꿀 때 확장 ID, 호스트 이름, allowed_origins, 레지스트리 경로, Python 실행 경로와 실행 파일 배치를 함께 검토한다.
- 현재 설치는 별도 스테이징, 런타임 검증, 이전 설치 백업 및 처리 가능한 예외에서의 복구를 사용한다. 강제 종료 이후 자동 복구, 자동 업데이트 검사 및 자동 제거는 구현하지 않았다. 없는 기능을 있다고 가정하지 않는다.
- 인증정보, 사용자의 다운로드 콘텐츠, 로그, 빌드 산출물, 타사 대형 바이너리를 Git에 추가하지 않는다. 실제 배포물에는 필요한 바이너리와 그 라이선스 고지를 포함한다.
- 임시 분석·테스트 파일은 시스템 임시 폴더에 둔다. 기존 소스·배포본을 임의로 삭제하거나 이동하지 않는다.
- 수정 후 `git diff --check` 및 관련 범위 검증을 수행한다. 실제 설치 검증은 사용자 환경을 변경하므로 별도 요청 범위를 따른다.

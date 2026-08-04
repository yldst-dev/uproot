# Uproot

macOS용 앱 정리 도구입니다. 앱을 삭제할 때 남는 잔여 파일과 디스크 곳곳의 캐시를 찾아 안전하게 정리합니다. Swift 6과 SwiftUI, macOS 26(Tahoe)의 Liquid Glass 디자인으로 만들어졌습니다.

## 기능

### 앱 클리너

- /Applications의 설치된 앱을 Spotlight 기반으로 스캔하고, 사용할 수 없을 때는 디렉터리 탐색으로 대체합니다.
- 앱을 선택하면 캐시, 환경설정, 로그, 컨테이너, 지원 파일, 실행 에이전트 등 앱이 남긴 잔여 파일을 카테고리별로 보여줍니다.
- 삭제 전에 항목별로 선택을 조정할 수 있고, 버튼을 누르기 전에는 아무것도 삭제되지 않습니다.
- 실행 중인 앱은 종료 확인을 거친 뒤에 삭제합니다.

### 캐시 클리너

- 개발자 캐시(Xcode, npm, Homebrew 등), 브라우저 캐시, 로그, 충돌 보고서, 임시 파일, 메일 첨부 파일을 스캔합니다.
- 항목마다 안전도(안전, 주의, 위험)를 표시하고, 위험한 항목은 삭제 전에 한 번 더 확인을 요구합니다.

### 안전장치

- 모든 삭제는 먼저 휴지통으로 이동합니다. 휴지통으로 옮길 수 없는 항목만 명시적 동의 후에 영구 삭제합니다.
- 삭제 전에 대상 목록을 `~/.app-cleaner/`에 JSON 저널로 기록합니다. 기록에 실패하면 삭제하지 않습니다.
- macOS 내장 시스템 앱과 SIP로 보호된 경로는 삭제 대상에서 제외합니다.

### 다국어

영어, 한국어, 일본어, 중국어(간체·번체), 독일어, 프랑스어, 스페인어, 이탈리아어, 포르투갈어(브라질)를 지원합니다.

## 요구 사항

- macOS 26 (Tahoe) 이상

## 설치

[Releases](https://github.com/yldst-dev/uproot/releases)에서 최신 `Uproot.app.zip`을 내려받아 압축을 풀고 `/Applications`로 옮깁니다.

### 서명되지 않은 앱 실행 방법

이 앱은 Apple 개발자 인증서로 서명·공증되지 않았기 때문에 처음 실행할 때 "확인되지 않은 개발자" 또는 "손상되었기 때문에 열 수 없습니다" 경고가 나타날 수 있습니다. 다음 방법 중 하나로 해결합니다.

방법 1 — Finder에서 열기

1. Finder에서 Uproot.app을 Control 키를 누른 채 클릭(또는 우클릭)합니다.
2. 열기를 선택합니다.
3. 경고 대화 상자에서 다시 열기를 누릅니다. 한 번 열고 나면 이후에는 평소처럼 실행됩니다.

방법 2 — 시스템 설정에서 허용

1. 앱을 한 번 실행해 경고가 나타나면 닫습니다.
2. 시스템 설정 > 개인정보 보호 및 보안으로 이동합니다.
3. 보안 항목에서 "그래도 열기"를 누릅니다.

방법 3 — 터미널에서 격리 속성 제거

"손상되었기 때문에 열 수 없습니다" 경고가 나올 때는 다운로드 격리 속성을 제거합니다.

```sh
xattr -cr /Applications/Uproot.app
```

### 전체 디스크 접근 권한

`~/Library/Containers`와 메일 데이터까지 정리하려면 전체 디스크 접근 권한이 필요합니다. 앱의 사이드바 배너를 클릭하면 시스템 설정의 해당 목록이 열리며, Uproot를 추가하고 스위치를 켠 뒤 앱을 다시 실행하면 됩니다. 권한 없이도 나머지 기능은 동작합니다.

## 소스에서 빌드

```sh
xcodebuild -project Uproot/Uproot.xcodeproj -scheme Uproot -configuration Release build
```

테스트 실행:

```sh
xcodebuild -project Uproot/Uproot.xcodeproj -scheme Uproot test
```

## 구조

```
Uproot/
  Uproot.xcodeproj      Xcode 프로젝트
  Uproot/
    App/                진입점, 컴포지션 루트
    Domain/             엔티티, 정책, 오류
    UseCase/            스캔·삭제 유스케이스
    Infrastructure/     파일 시스템, 스캐너, 저널
    Presentation/       SwiftUI 뷰와 뷰모델
    Localizable.xcstrings
  UprootTests/          단위 테스트
```

## 라이선스

[MIT License](LICENSE)

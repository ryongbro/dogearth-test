# DogEarth 아이폰 앱

`DogEarth.xcodeproj`를 Xcode 26 이상에서 엽니다. 앱스토어에 올릴 때는 Xcode 27이 필요합니다.

| 폴더 | 내용 |
|---|---|
| `App/` | 화면과 저장. SwiftUI, SwiftData, MapKit, WeatherKit |
| `DogEarthCore/` | 산책 거리와 시간, 성장, 집 숨김, 인사말, 알림, 서버 호출, 음식 안내. 애플 기능에 기대지 않아 리눅스에서도 시험할 수 있음 |
| `DogMotion/` | 3D 강아지의 움직임과 겉모습 |
| `Widgets/`, `Shared/` | 홈 화면의 강아지 위젯, 잠금화면과 다이내믹 아일랜드의 산책 상태 |
| `UITests/` | 화면을 눌러 보며 그림으로 남기는 시험 |

외부 라이브러리는 쓰지 않습니다.

## 아이폰에 설치

1. Xcode에서 DogEarth 타깃의 Signing & Capabilities에 내 Apple ID 팀을 고릅니다. DogEarthWidgets 타깃에도 같은 팀을 고릅니다.
2. 번들 ID `kr.dogearth.app`이 이미 쓰이고 있다고 나오면 다른 이름으로 바꿉니다. 위젯은 그 뒤에 `.widgets`를 붙입니다. App Groups의 `group.kr.dogearth.app`도 이미 쓰이고 있으면 두 타깃과 `Shared/WidgetDog.swift`에서 같은 이름으로 바꿉니다.
3. 아이폰을 연결하고 실행합니다.

유료 개발자 계정이 없으면 날씨, 애플 로그인, iCloud 보관이 동작하지 않습니다. 산책 기록은 모두 쓸 수 있습니다.

## 개발자 계정이 생기면

- 날씨: 앱 ID에 WeatherKit을 켜고 같은 이름의 권한을 더합니다.
- 친구: Sign in with Apple 권한을 더하고 `Config/App-Info.plist`의 `SharingServerURL`과 `SharingServerKey`(공개용 키)를 채웁니다. 비밀 키는 앱에 넣지 않습니다.
- iCloud: CloudKit 권한을 더하고 `DogEarthApp.swift`의 `cloudKitDatabase`를 `.automatic`으로 바꿉니다.

## 시험

- 핵심 계산: `ios/scripts/test-core.sh` (Docker)
- 앱 빌드와 화면: GitHub Actions의 iOS 작업. 화면 그림은 실행 결과의 screenshots에 있습니다.
- 예시 기록으로 열기: 실행 인자 `-demo`. `-empty`는 처음 시작, `-rain`과 `-snow`는 비와 눈이 오는 날, `-farewell`은 이별한 뒤, `-widgets`는 위젯 모습입니다.

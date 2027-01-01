# AmooPhoto

아이폰 사진을 별 지도처럼 보고 폴더로 정리하는 앱. SwiftUI와 UIKit, iOS 18.

사진과 얼굴 정보는 아이폰 밖으로 나가지 않는다. 사진을 읽는 AI도 모두 기기 안에서 돈다.

- `ios/App`: 앱 화면
- `ios/TidyKit`: 폴더, 배치, 분류 계산. `swift test --package-path ios/TidyKit`
- `ios/FaceKit`: 얼굴 구분. `swift test --package-path ios/FaceKit` (맥 필요)
- 프로젝트 만들기: `cd ios && xcodegen generate`
- 쓴 모델, 글꼴, 지도, 연습용 사진의 출처: [ios/CREDITS.md](ios/CREDITS.md)

따로 적은 것을 빼면 코드의 권리는 만든 사람에게 있다. 쓰고 싶으면 먼저 물어봐 주세요.

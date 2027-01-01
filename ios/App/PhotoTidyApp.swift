import SwiftUI

@main
struct PhotoTidyApp: App {
    init() { Night.register() }

    var body: some Scene {
        WindowGroup { Home() }
    }
}

/// 지도와 지구는 손가락 동작이 달린 UIKit 화면이다. 앱이 다 켜지기 전(`App`의 처음 값)에 만들면 아이폰이 그 동작을 등록하지 못해,
/// 나중에 화면을 끌 때 앱이 꺼진다(UIGestureGraphEdge). 그래서 첫 화면을 그릴 때, 또는 충전 중에 iOS가 깨워 줄 때(`Night`) 만든다.
private struct Home: View {
    var body: some View {
        let app = AppModel.shared
        RootView()
            .environment(app)
            .environment(app.library)
    }
}

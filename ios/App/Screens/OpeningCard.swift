import SwiftUI
import TidyKit

/// 처음 켰을 때 지도 아래쪽에 뜨는 진행 상황. 뒤의 지도는 그대로 만질 수 있다.
struct OpeningCard: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        ZStack {
            if let now = app.opening { card(now).transition(.move(edge: .bottom).combined(with: .opacity)) }
        }
        .animation(.snappy(duration: 0.35), value: stage)
        .padding(.horizontal, 16).padding(.bottom, 12)
    }

    /// 숫자가 오를 때마다 카드가 들썩이지 않게 단계가 바뀔 때만 움직인다.
    private var stage: Int {
        switch app.opening { case nil: 0; case .opening: 1; case .reading: 2; case .sorting: 3; case .found: 4 }
    }

    @ViewBuilder private func card(_ now: AppModel.Opening) -> some View {
        switch now {
        case .opening: progress("사진 여는 중", nil, "잠시만 기다려 주세요")
        case .reading(let done, let total): progress("사진 읽는 중", (done, total), "사진 한 장이 별 하나가 돼요")
        case .sorting(let done, let total): progress("정리하는 중", (done, total), finds.isEmpty ? "어떤 사진인지 이 아이폰 안에서 살펴봐요" : finds)
        case .found(let count): found(count)
        }
    }

    /// 지금까지 찾은 종류. 많은 것부터 세 가지.
    private var finds: String {
        app.sorter.moves.sorted { $0.photos.count > $1.photos.count }.prefix(3).map { "\($0.name) \(Say.count($0.photos.count))" }.joined(separator: "  ")
    }

    private func progress(_ words: String, _ count: (done: Int, total: Int)?, _ note: String) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .firstTextBaseline) {
                Text(words).font(.system(size: 17, weight: .bold))
                Spacer()
                if let count {
                    (Text(Say.count(count.done)).font(.system(size: 17, weight: .bold)) + Text(" / \(Say.count(count.total))").font(.system(size: 14)).foregroundStyle(app.skin.sub.ui))
                        .monospacedDigit().contentTransition(.numericText(value: Double(count.done))).animation(.easeOut(duration: 0.4), value: count.done)
                } else { ProgressView().tint(app.skin.ink.ui) }
            }
            if let count {
                GeometryReader { room in
                    Capsule().fill(app.skin.edge.ui.opacity(0.3))
                        .overlay(alignment: .leading) {
                            Capsule().fill(app.skin.accent.ui).frame(width: max(5, room.size.width * CGFloat(count.done) / CGFloat(max(1, count.total))))
                                .animation(.easeOut(duration: 0.4), value: count.done)
                        }
                }
                .frame(height: 5)
            }
            Text(note).font(.system(size: 14)).monospacedDigit().foregroundStyle(app.skin.sub.ui).lineLimit(1)
            if count != nil, Night.possible { Text("앱을 닫아도 충전해 두면 이어서 해요").font(.system(size: 14)).foregroundStyle(app.skin.sub.ui).lineLimit(1).minimumScaleFactor(0.8) }
        }
        .modifier(Plate(skin: app.skin))
        .allowsHitTesting(false)
        .accessibilityElement(children: .combine)
    }

    private func found(_ count: Int) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(count > 0 ? "폴더 \(count)개로 나눌 수 있어요" : app.sorter.left > 0 ? "최근 사진을 살펴봤어요" : "사진을 다 살펴봤어요").font(.system(size: 17, weight: .bold))
                Text(count > 0 ? finds : "＋를 눌러 폴더를 만들어 보세요").font(.system(size: 14)).monospacedDigit().foregroundStyle(app.skin.sub.ui).lineLimit(1)
            }
            Spacer(minLength: 0)
            Button(count > 0 ? "보기" : "확인") { app.sorter.fresh = false; if count > 0 { app.sheet = .moves } }.buttonStyle(Chip(skin: app.skin, strong: true))
        }
        .modifier(Plate(skin: app.skin))
    }

    private struct Plate: ViewModifier {
        let skin: Skin
        func body(content: Content) -> some View {
            content.foregroundStyle(skin.ink.ui)
                .padding(.horizontal, 16).padding(.vertical, 13)
                .background(skin.card.ui.opacity(0.94), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(skin.edge.ui.opacity(0.45), lineWidth: 1))
        }
    }
}

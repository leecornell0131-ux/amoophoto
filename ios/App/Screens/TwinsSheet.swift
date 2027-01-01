import SwiftUI
import TidyKit

/// "베스트 한 장만 남기고 지울까요?" 묶음마다 가장 잘 나온 한 장을 크게 보여 준다.
/// 똑같은 사진의 사본만 미리 골라 두고, 비슷한 사진은 사용자가 좋다고 한 묶음만 지운다.
struct TwinsSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(Library.self) private var library
    @Environment(\.dismiss) private var dismiss

    /// 지우기로 한 사진.
    @State private var out = Set<PhotoID>()
    /// 사본을 미리 골라 둔 묶음. 사용자가 푼 것을 다시 고르지 않는다.
    @State private var offered = Set<PhotoID>()
    @State private var busy = false
    @AppStorage("twinsOrder") private var order = Twins.Order.most

    private var groups: [SimilarGroup] { app.twins.groups }
    private var chosen: [Photo] { groups.flatMap(\.photos).filter { out.contains($0.id) } }

    var body: some View {
        let shown = Twins.sorted(groups, by: order)
        VStack(spacing: 0) {
            ScrollViewReader { page in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(groups.isEmpty ? app.twins.ready ? "겹친 사진이 없어요" : "겹친 사진을 찾는 중이에요" : "베스트만 남기고 지울까요?").font(.system(size: 22, weight: .bold))
                        Text(groups.isEmpty ? app.twins.ready ? "새로 찾으면 다시 알려 드릴게요." : "이 창을 열어 두면 계속 찾아요. \(Night.possible ? "닫아도 충전해 두면 이어서 찾아요." : "처음 한 번만 오래 걸려요.")" : "사진을 눌러 견주어 보고, 마음에 드는 사진을 베스트로 바꿔도 돼요. 아래 단추를 누르기 전에는 지우지 않아요.")
                            .font(.system(size: 15)).foregroundStyle(Theme.sub.ui).fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.bottom, 10)
                    if groups.isEmpty, !app.twins.ready {
                        VStack(alignment: .leading, spacing: 8) {
                            ProgressView(value: Double(min(app.twins.seen, app.twins.total)), total: Double(max(1, app.twins.total))).tint(Theme.accent.ui)
                            Text(app.twins.pause ?? "\(app.twins.doing) \(Say.count(app.twins.seen))/\(Say.count(app.twins.total))").font(.system(size: 15)).monospacedDigit().foregroundStyle(Theme.sub.ui)
                        }
                        .padding(.top, 12)
                    }
                    if !shown.isEmpty { list(shown) }
                    if app.twins.ready, app.twins.missed > 0 {
                        Text("\(Say.count(app.twins.missed))장은 아이폰에 사진이 없어 살펴보지 못했어요.").font(.system(size: 14)).monospacedDigit().foregroundStyle(Theme.sub.ui).padding(.top, 12)
                    }
                }
                .padding(20)
            }
            #if targetEnvironment(simulator)
            // 비슷한 사진 묶음을 지우기로 한 모습을 찍는다.
            .task {
                guard UserDefaults.standard.integer(forKey: "twins") == 3, let one = shown.first(where: { !$0.isCopies }) else { return }
                thin(one)
                page.scrollTo(one.id, anchor: .top)
            }
            #endif
            }
            bottom
        }
        .overlay(alignment: .bottom) { ToastView().padding(.bottom, 130) }
        .presentationDetents([.large])
        .onAppear {
            offer()
            app.twins.held = true
            app.twins.look(at: library, with: app.learner)
        }
        // 찾는 동안 화면이 꺼지면 일도 멈춘다.
        .onChange(of: app.twins.ready, initial: true) { UIApplication.shared.isIdleTimerDisabled = !$1 }
        .onChange(of: groups.map(\.id)) { offer() }
        .onDisappear { app.twins.held = false; UIApplication.shared.isIdleTimerDisabled = false; if app.asksTwins { app.twinsLater() } }
    }

    private var bottom: some View {
        let own = chosen
        return VStack(spacing: 8) {
            if !own.isEmpty {
                Text("지운 사진은 사진 앱의 ‘최근 삭제된 항목’에 30일 동안 남아요").font(.system(size: 13)).foregroundStyle(Theme.sub.ui)
                Button { clear() } label: { if busy { ProgressView().tint(Theme.onAccent.ui) } else { Text("\(Say.count(own.count))장 지우기, \(Say.size(own.totalBytes))") } }
                    .buttonStyle(BigButton()).monospacedDigit().disabled(busy)
            }
            Button(groups.isEmpty ? "닫기" : "나중에") { dismiss() }.buttonStyle(BigButton(quiet: true))
        }
        .padding(.horizontal, 20).padding(.top, 10).padding(.bottom, 14)
    }

    @ViewBuilder private func list(_ own: [SimilarGroup]) -> some View {
        let all = own.allSatisfy(done)
        if own.count > 1 {
            Picker("순서", selection: $order.animation(.snappy(duration: 0.3))) {
                Text("많은 순").tag(Twins.Order.most)
                Text("날짜순").tag(Twins.Order.recent)
            }
            .pickerStyle(.segmented).padding(.top, 4)
        }
        HStack {
            Text("\(Say.count(own.count))묶음").font(.system(size: 18, weight: .bold)).monospacedDigit()
            Spacer(minLength: 8)
            if own.count > 1 {
                Button(all ? "모두 취소" : "모두 베스트만") { for group in own { if all { out.subtract(group.photos.map(\.id)) } else { thin(group) } } }
                    .font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.accent.ui).buttonStyle(.plain).frame(minHeight: 44).contentShape(Rectangle())
            }
        }
        .padding(.top, 10)
        ForEach(own) { group in
            TwinCard(group: group, out: out, thinned: done(group), toggle: { if out.remove($0) == nil { out.insert($0) } },
                     best: { id in
                         // 베스트가 바뀌면 지우기로 한 묶음은 새 베스트에 맞춰 다시 고른다.
                         let was = done(group)
                         app.twins.choose(id, in: group)
                         out.remove(id)
                         if was, let now = groups.first(where: { $0.id == group.id }) { thin(now) }
                     },
                     thin: { if done(group) { out.subtract(group.photos.map(\.id)) } else { thin(group) } },
                     keep: { out.subtract(group.photos.map(\.id)); withAnimation(.snappy(duration: 0.3)) { app.twins.keep(group) } })
            if group.id != own.last?.id { Theme.line.ui.frame(height: 1) }
        }
    }

    private func done(_ group: SimilarGroup) -> Bool { group.photos.contains { out.contains($0.id) } }
    private func thin(_ group: SimilarGroup) { out.subtract(group.photos.map(\.id)); out.formUnion(group.preselected.map(\.id)) }

    private func offer() {
        for group in groups where group.isCopies && offered.insert(group.id).inserted { thin(group) }
        out.formIntersection(groups.flatMap(\.photos).map(\.id))
    }

    private func clear() {
        busy = true
        Task {
            if await app.thin(out) { out = [] }
            busy = false
        }
    }
}

/// 묶음 하나. 위에 한 장을 크게, 아래에 묶음의 모든 사진.
private struct TwinCard: View {
    @Environment(AppModel.self) private var app
    let group: SimilarGroup
    let out: Set<PhotoID>
    let thinned: Bool
    let toggle: (PhotoID) -> Void
    let best: (PhotoID) -> Void
    let thin: () -> Void
    let keep: () -> Void
    /// 크게 보고 있는 사진. 고르기 전에는 베스트.
    @State private var looking: PhotoID?

    private var shown: PhotoID { looking.flatMap { id in group.photos.contains { $0.id == id } ? id : nil } ?? group.bestID }

    var body: some View {
        let first = group.photos[0], spare = group.preselected
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text("\(Say.count(group.photos.count))장, \(Say.day(first.date))").font(.system(size: 17, weight: .bold)).monospacedDigit()
                Text(group.isCopies ? "똑같은 사진이에요. 가장 큰 것을 남겨요" : "이어서 찍은 비슷한 사진이에요").font(.system(size: 14)).foregroundStyle(Theme.sub.ui)
            }
            big
            ScrollView(.horizontal) {
                HStack(spacing: 6) { ForEach(group.photos) { small($0) } }
            }
            .scrollIndicators(.hidden)
            HStack(spacing: 8) {
                Button(action: thin) {
                    Text(thinned ? "지우지 않기" : "베스트만 남기고 \(spare.count)장 지우기").font(.system(size: 15, weight: .bold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.8)
                        .frame(maxWidth: .infinity, minHeight: 46)
                        .foregroundStyle((thinned ? Theme.ink : Theme.onAccent).ui)
                        .background((thinned ? Theme.soft : Theme.accent).ui, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                }
                .disabled(spare.isEmpty && !thinned).opacity(spare.isEmpty && !thinned ? 0.45 : 1)
                Button(action: keep) {
                    Text("모두 남기기").font(.system(size: 15, weight: .semibold)).padding(.horizontal, 14).frame(minHeight: 46)
                        .background(Theme.soft.ui, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                }
            }
        }
        .buttonStyle(.plain)
        .padding(.vertical, 16)
    }

    private var big: some View {
        let id = shown, top = id == group.bestID, gone = out.contains(id)
        return ThumbCell(id: id, size: .wide, whole: true)
            .frame(maxWidth: .infinity).frame(height: 340)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .onTapGesture {
                let ids = group.photos.map(\.id)
                if let at = ids.firstIndex(of: id) { ViewerHost.open(app, ids, at: at, folder: nil, from: { _ in nil }) }
            }
            .accessibilityElement().accessibilityLabel(top ? "베스트 사진, 크게 보기" : "사진, 크게 보기").accessibilityAddTraits(.isButton)
            .overlay(alignment: .topLeading) {
                if top { tag("베스트", "star.fill").padding(10) }
                else { Button { best(id) } label: { tag("베스트로 바꾸기", "star") }.padding(10) }
            }
            .overlay(alignment: .topTrailing) {
                if !top { Button { toggle(id) } label: { tag(gone ? "남기기" : "지우기", gone ? "arrow.uturn.backward" : "trash") }.padding(10) }
            }
    }

    private func tag(_ words: String, _ icon: String) -> some View {
        Label(words, systemImage: icon).font(.system(size: 14, weight: .bold)).foregroundStyle(.white)
            .padding(.horizontal, 12).frame(height: 36).background(.black.opacity(0.62), in: Capsule())
            .frame(minHeight: 44).contentShape(Rectangle())
    }

    private func small(_ photo: Photo) -> some View {
        let id = photo.id, top = id == group.bestID, gone = out.contains(id), on = id == shown
        return Button { looking = id } label: {
            ThumbCell(id: id).frame(width: 64, height: 64).opacity(gone ? 0.35 : 1)
                .overlay(alignment: .bottomTrailing) {
                    if top || gone || photo.isFavorite {
                        Image(systemName: top ? "star.fill" : gone ? "trash.fill" : "heart.fill").font(.system(size: 11, weight: .bold)).foregroundStyle(.white)
                            .frame(width: 22, height: 22).background((top ? Theme.accent.ui : .black.opacity(0.62)), in: Circle()).padding(3)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                .overlay { if on { RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(Theme.accent.ui, lineWidth: 3) } }
        }
        .accessibilityLabel(top ? "베스트" : gone ? "지울 사진" : "남길 사진").accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
    }
}

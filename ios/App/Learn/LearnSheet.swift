import SwiftUI
import TidyKit

/// 배우는 중이면 지금 무엇을 하는지, 끝났으면 찾은 사진을 보여 준다. 답할 때마다 그 자리에서 다시 배운다.
struct LearnSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(Library.self) private var library
    @Environment(\.dismiss) private var dismiss
    let folder: FolderID

    /// 한 번에 묻는 장수. 끝이 보여야 답할 마음이 난다.
    private static let questions = 10
    private struct Turn: Equatable { var yes: Int; var no: Int; var learning: Bool }

    @State private var finds: Learner.Finds?
    @State private var looked = false
    /// 제각각이어도 찾은 사진을 보겠다고 했다.
    @State private var anyway = false
    @State private var off = Set<PhotoID>()
    @State private var extra = Set<PhotoID>()
    @State private var yes: [PhotoID] = []
    @State private var no: [PhotoID] = []
    @State private var done = false

    private var learner: Learner { app.learner }
    private var name: String { library.tree[folder]?.name ?? "" }
    private var learning: Bool { learner.jobs.contains(folder) }

    var body: some View {
        VStack(spacing: 0) {
            if learning { progress } else if !looked { Spacer(); ProgressView(); Spacer() } else if finds == nil { failure } else if mixed, !anyway { scattered } else { results }
        }
        .padding(20)
        .animation(.snappy(duration: 0.3), value: learning)
        .presentationDetents([.large])
        .onAppear { if !learning { learner.opened(folder) } }
        .onChange(of: learning) { if learning { looked = false } else { learner.opened(folder) } }
        .task(id: Turn(yes: yes.count, no: no.count, learning: learning)) {
            guard !learning else { return }
            let next = await learner.finds(for: folder, in: library, yes: yes, no: no)
            guard !Task.isCancelled else { return }
            withAnimation(.snappy(duration: 0.3)) { finds = next; looked = true }
        }
        // 넣지 않고 닫아도 "아니에요"라고 가르친 것은 남긴다.
        .onDisappear { if !done, !no.isEmpty { library.change { $0.decisions.removed[folder, default: []].formUnion(no) } } }
    }

    // MARK: 배우는 중

    private var progress: some View {
        let mine = learner.jobs.first == folder
        return VStack(spacing: 18) {
            Spacer()
            ZStack {
                ProgressRing(part: mine ? learner.part : 0, line: 14, track: Theme.line.ui, fill: Theme.accent.ui)
                VStack(spacing: 2) {
                    Text("\(mine ? Int(learner.part * 100) : 0)%").font(.system(size: 40, weight: .heavy)).monospacedDigit()
                        .contentTransition(.numericText()).animation(.easeOut(duration: 0.3), value: learner.seen)
                    Text(name).font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.sub.ui).lineLimit(1).frame(maxWidth: 130)
                }
            }
            .frame(width: 210, height: 210)
            VStack(spacing: 6) {
                Text(!mine ? "앞 폴더가 끝나면 시작해요" : learner.total == 0 ? "배울 준비를 하는 중" : words)
                    .font(.system(size: 20, weight: .bold))
                if mine, learner.total > 0 {
                    Text("\(Say.count(learner.seen)) / \(Say.count(learner.total))").font(.system(size: 16)).monospacedDigit().foregroundStyle(Theme.sub.ui)
                }
            }
            Text("그동안 앱을 그대로 쓰셔도 돼요.\n\(Night.possible ? "앱을 나가도 충전해 두면 이어서 해요." : "앱을 나가면 멈추고, 다시 열면 이어서 해요.")")
                .font(.system(size: 15)).multilineTextAlignment(.center).foregroundStyle(Theme.sub.ui)
            Spacer()
            Button("닫고 계속 쓰기") { dismiss() }.buttonStyle(BigButton())
            Button("학습 그만두기") { learner.stop(folder, in: library); dismiss() }.buttonStyle(BigButton(quiet: true))
        }
    }

    private var words: String {
        switch learner.phase {
        case .examples: "예시 \(Say.count(learner.examples))개 보는 중"
        case .fetching: "iCloud에서 예시 받는 중"
        case .searching: "비슷한 사진 찾는 중"
        }
    }

    // MARK: 배우지 못했을 때

    private var failure: some View {
        let report = learner.reports[folder]
        return VStack(alignment: .leading, spacing: 14) {
            Text("배우지 못했어요").font(.system(size: 22, weight: .bold))
            if let report {
                Text(report.failure + ".").font(.system(size: 16)).fixedSize(horizontal: false, vertical: true)
                ForEach(report.reasons, id: \.self) { Text($0).font(.system(size: 15)).foregroundStyle(Theme.sub.ui).fixedSize(horizontal: false, vertical: true) }
                if let code = report.code { Text("오류 번호 \(String(code))").font(.system(size: 13)).foregroundStyle(Theme.sub.ui).monospacedDigit() }
            }
            Spacer()
            Button("다시 학습시키기") { app.teach(folder) }.buttonStyle(BigButton())
            Button("닫기") { dismiss() }.buttonStyle(BigButton(quiet: true))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: 너무 제각각일 때

    /// 예전 빌드에서 배워 둔 폴더도 창을 열 때 다시 재어 본다.
    private var mixed: Bool { learner.scattered(folder) || finds?.scattered == true && !learner.lenient }

    private var scattered: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("사진이 너무 제각각이에요").font(.system(size: 22, weight: .bold))
            Text("\(name)에 든 사진끼리 닮은 점이 거의 없어서, 배워도 엉뚱한 사진을 고르기 쉬워요. 이런 폴더는 학습하지 않고 직접 넣는 편이 나아요.")
                .font(.system(size: 16)).fixedSize(horizontal: false, vertical: true)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 3), count: 3), spacing: 3) {
                ForEach((finds?.typical ?? []).prefix(6), id: \.self) { ThumbCell(id: $0).aspectRatio(1, contentMode: .fit) }
            }
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            Text("한 가지씩 안쪽 폴더로 나누면 나눈 폴더는 학습시킬 수 있어요.")
                .font(.system(size: 15)).foregroundStyle(Theme.sub.ui).fixedSize(horizontal: false, vertical: true)
            Spacer()
            Button("이 폴더는 학습 안 함") { dismiss(); app.rest(folder) }.buttonStyle(BigButton())
            Button("그래도 찾은 사진 보기") { withAnimation(.snappy(duration: 0.3)) { anyway = true } }.buttonStyle(BigButton(quiet: true))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: 무엇을 배웠는지

    @ViewBuilder private var lesson: some View {
        if let typical = finds?.typical, !typical.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text("이런 사진을 배웠어요").font(.system(size: 17, weight: .bold))
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(typical.prefix(10), id: \.self) { ThumbCell(id: $0).frame(width: 72, height: 72).clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous)) }
                    }
                }
                if let report = learner.reports[folder] {
                    Text(taught(report)).font(.system(size: 14)).foregroundStyle(Theme.sub.ui).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private func taught(_ report: LessonReport) -> String {
        var lines = ["\(report.seen)\(report.videos > 0 ? "를" : "을") 보고 배웠어요."]
        if report.videos > 0 { lines.append("영상은 대표 장면 하나만 봤어요.") }
        if report.missed > 0 { lines.append("예시 \(Say.count(report.missed))개는 읽지 못해 빼고 배웠어요.") }
        if report.skipped > 0 { lines.append("보관함에서 \(Say.count(report.skipped))장은 아이폰에 작은 사진이 없어 살펴보지 못했어요.") }
        return lines.joined(separator: " ")
    }

    // MARK: 찾은 사진

    @ViewBuilder private var results: some View {
        let sure = finds?.sure ?? [], elsewhere = finds?.elsewhere ?? []
        // 열 장까지만 하나씩 묻고, 남은 것은 모아서 보여 준다.
        let asking = yes.count + no.count < Self.questions, unsure = finds?.ask ?? []
        let ask = asking ? unsure : [], rest = asking ? [] : unsure
        let own = Set(sure).subtracting(off).union(yes).union(extra)
        VStack(alignment: .leading, spacing: 5) {
            Text(headline).font(.system(size: 22, weight: .bold))
            Text(note).font(.system(size: 15)).foregroundStyle(Theme.sub.ui).fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                lesson
                if let next = ask.first { question(next, left: min(ask.count, Self.questions - yes.count - no.count)) }
                if !sure.isEmpty { section("정리 전에서 옮기면 좋을 사진", sure, has: { !off.contains($0) }, set: { if $1 { off.subtract($0) } else { off.formUnion($0) } }) }
                if !rest.isEmpty { section("헷갈리는 사진", rest, has: { extra.contains($0) }, set: { if $1 { extra.formUnion($0) } else { extra.subtract($0) } }) }
                if !elsewhere.isEmpty {
                    section("다른 폴더에 있는 사진", elsewhere, has: { extra.contains($0) }, set: { if $1 { extra.formUnion($0) } else { extra.subtract($0) } })
                    Text("골라 넣어도 원래 폴더에 그대로 남아요.").font(.system(size: 14)).foregroundStyle(Theme.sub.ui)
                }
                // 엉뚱한 사진만 나왔으면 여기서 바로 끈다. 방금 답한 것은 남기지 않아도 된다.
                Button { done = true; dismiss(); app.rest(folder) } label: {
                    Text("맞는 사진이 별로 없나요? 이 폴더는 학습 안 함").font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.sub.ui).frame(maxWidth: .infinity, minHeight: 48)
                }
                .buttonStyle(.plain)
            }
            .padding(.vertical, 16)
        }
        Button(own.isEmpty ? "닫기" : "\(Say.count(own.count))장 \(name)에 넣기") {
            done = true
            dismiss()
            app.finishLesson(folder, put: own, not: Set(no).union(off.intersection(sure)))
        }
        .buttonStyle(BigButton())
    }

    private var headline: String {
        let count = (finds?.count ?? 0) + yes.count
        return count == 0 ? "정리 전에는 비슷한 사진이 없어요" : "정리 전 사진 \(Say.count(count))장을 \(name)에 넣을까요?"
    }

    private var note: String {
        if finds?.count == 0, yes.isEmpty { return "폴더에 예시를 더 넣고 다시 학습시키면 더 잘 찾아요." }
        return "누르거나 옆으로 쓸어서 고르고 빼 주세요. 뺀 사진도 기억해서 다음에는 더 정확해져요."
    }

    private func question(_ id: PhotoID, left: Int) -> some View {
        VStack(spacing: 12) {
            HStack {
                Text("이 사진도 맞아요?").font(.system(size: 17, weight: .bold))
                Spacer()
                Text("\(left)장 남음").font(.system(size: 14)).foregroundStyle(Theme.sub.ui).monospacedDigit()
            }
            ThumbCell(id: id).frame(height: 230).clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous)).id(id).transition(.opacity)
            HStack(spacing: 10) {
                Button("아니에요") { answer(id, false) }.buttonStyle(BigButton(quiet: true))
                Button("맞아요") { answer(id, true) }.buttonStyle(BigButton())
            }
        }
        .padding(14)
        .background(Theme.soft.ui, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private func answer(_ id: PhotoID, _ right: Bool) {
        // 다시 배우는 동안 같은 사진을 두 번 누르지 않게 먼저 치운다.
        guard finds?.ask.contains(id) == true else { return }
        finds?.ask.removeAll { $0 == id }
        if right { yes.append(id) } else { no.append(id) }
    }

    private func section(_ title: String, _ ids: [PhotoID], has: @escaping (PhotoID) -> Bool, set: @escaping ([PhotoID], Bool) -> Void) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            PickHead(title: title, ids: ids, has: has, set: set)
            PickGrid(ids: ids, has: has, set: set)
        }
    }
}

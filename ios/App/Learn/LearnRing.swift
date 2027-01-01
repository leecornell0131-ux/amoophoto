import SwiftUI
import TidyKit

/// 화면 오른쪽 위에서 차오르는 학습 링. 배우는 동안과, 찾은 사진을 아직 안 봤을 때만 있다.
struct LearnRing: View {
    @Environment(AppModel.self) private var app

    /// 배우는 중인 폴더가 먼저, 없으면 결과를 기다리는 폴더.
    private var folder: FolderID? {
        app.learner.jobs.first ?? app.library.tree.folders.first { app.learner.found[$0.id] != nil }?.id ?? app.learner.news.first { app.library.tree[$0] != nil }
    }

    var body: some View {
        let learner = app.learner
        ZStack {
            if let folder {
                Button { app.sheet = .learn(folder) } label: {
                    ZStack {
                        ProgressRing(part: learner.working ? learner.part : 1, line: 3.5, track: app.skin.edge.ui.opacity(0.35), fill: app.skin.accent.ui)
                        if learner.working {
                            Text("\(Int(learner.part * 100))").font(.system(size: 11, weight: .bold)).monospacedDigit().foregroundStyle(app.skin.ink.ui)
                        } else {
                            Image(systemName: learner.failed(folder) ? "exclamationmark" : "sparkles").font(.system(size: 13, weight: .bold)).foregroundStyle(app.skin.accent.ui)
                                .symbolEffect(.bounce, value: learner.finishes)
                        }
                    }
                    .frame(width: 30, height: 30).frame(width: 46, height: 46).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(learner.working ? "학습 중 \(Int(learner.part * 100))퍼센트" : learner.failed(folder) ? "배우지 못한 까닭 보기" : "학습 결과 보기")
                .transition(.scale.combined(with: .opacity))
            }
        }
        .animation(.snappy(duration: 0.35), value: folder)
        .sensoryFeedback(.success, trigger: learner.finishes)
        .background(HandsWatch())
    }
}

struct ProgressRing: View {
    let part: Double
    let line: CGFloat
    let track: Color
    let fill: Color
    var body: some View {
        ZStack {
            Circle().stroke(track, lineWidth: line)
            Circle().trim(from: 0, to: max(0.02, min(1, part))).stroke(fill, style: StrokeStyle(lineWidth: line, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.easeOut(duration: 0.4), value: part)
        }
        .padding(line / 2)
    }
}

/// 폴더에 들어갔을 때 아래 줄에 보이는 학습 단추. 예시가 모자라면 몇 장 모였는지 보여 준다.
struct LearnTool: View {
    @Environment(AppModel.self) private var app
    let folder: FolderID
    let count: Int

    var body: some View {
        let learner = app.learner, start = app.library.tree[folder]?.start
        if count == 0 || start?.way == .hand || app.library.tree[folder]?.resting == true || learner.broken && start?.way != .faces { EmptyView() }
        else if start?.way == .faces {
            let need = start?.need ?? 0, ready = count >= need
            tool(ready ? "얼굴 찾기" : "얼굴 \(count)/\(need)", ready ? "얼굴로 사진 찾기" : "얼굴 사진 \(count)장, \(need)장부터 찾을 수 있어요", strong: ready) {
                if ready { app.sheet = .faces(folder) } else { app.adding = .init(id: folder) }
            }
        } else if learner.jobs.contains(folder) {
            let now = learner.jobs.first == folder, part = Int(learner.part * 100)
            tool(now ? "학습 \(part)%" : "학습 대기", now ? "학습 중 \(part)%" : "학습 차례 기다리는 중") { app.sheet = .learn(folder) }
        } else if let found = learner.found[folder] {
            let mixed = learner.scattered(folder)
            tool(mixed ? "제각각" : "찾음 \(found > 999 ? "999+" : "\(found)")", mixed ? "너무 제각각이에요, 학습 결과 보기" : "비슷한 사진 \(Say.count(found))장, 학습 결과 보기", strong: true) { app.sheet = .learn(folder) }
        } else if learner.failed(folder) {
            tool("학습 실패", "배우지 못했어요, 까닭 보기", strong: true) { app.sheet = .learn(folder) }
        } else {
            let ready = count >= Lesson.minimum, again = learner.learned.contains(folder)
            tool(!ready ? "학습 \(count)/\(Lesson.minimum)" : again ? "다시 학습" : "학습", ready ? "이 폴더 학습시키기" : "예시 \(count)장, \(Lesson.minimum)장부터 학습시킬 수 있어요", strong: ready && !again) {
                if ready { app.teach(folder) } else { app.adding = .init(id: folder) }
            }
        }
    }

    private func tool(_ words: String, _ label: String, strong: Bool = false, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { ToolFace(icon: "sparkles", words: words, strong: strong) }.accessibilityLabel(label)
    }
}

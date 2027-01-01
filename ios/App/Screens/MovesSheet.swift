import SwiftUI
import TidyKit

/// "이 사진들을 옮길까요?" 어울리는 폴더마다 묶어 보여 주고, 좋다고 한 것만 옮긴다.
struct MovesSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(Library.self) private var library
    @Environment(\.dismiss) private var dismiss

    private struct Turning: Identifiable { let id: String }

    @State private var moves: [Move] = []
    /// 통째로 옮기지 않을 묶음, 묶음에서 뺀 사진, 펼친 묶음.
    @State private var closed = Set<String>()
    @State private var off = Set<PhotoID>()
    @State private var open = Set<String>()
    /// 폴더를 바꾸는 중인 묶음.
    @State private var turning: Turning?
    /// 물어볼 것이 남아 있지 않은 배운 폴더.
    @State private var clear: [FolderID] = []
    @State private var reading = false
    @State private var done = false

    private var chosen: [Move] { moves.filter { !closed.contains($0.id) } }
    private var count: Int { Set(chosen.flatMap(\.photos)).subtracting(off).count }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(moves.isEmpty && !reading ? "옮길 사진이 없어요" : "이 사진들을 옮길까요?").font(.system(size: 22, weight: .bold))
                        Text(moves.isEmpty && !reading ? "새로 찾으면 다시 물어볼게요." : "아직 아무것도 옮기지 않았어요. 사진을 펼치고 옆으로 쓸면 여러 장을 한 번에 빼요.").font(.system(size: 15)).foregroundStyle(Theme.sub.ui).fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.bottom, 12)
                    if reading {
                        HStack(spacing: 10) { ProgressView(); Text("배운 폴더에 맞는 사진을 모으는 중").font(.system(size: 15)).foregroundStyle(Theme.sub.ui) }.frame(minHeight: 48)
                    }
                    if app.sorter.left > 0 {
                        Text("지난 사진과 영상 \(Say.count(app.sorter.left))개는 뒤에서 살펴보는 중이에요. 더 찾으면 다시 물어볼게요.")
                            .font(.system(size: 14)).monospacedDigit().foregroundStyle(Theme.sub.ui).fixedSize(horizontal: false, vertical: true).padding(.bottom, 4)
                    }
                    ForEach(moves) { move in
                        group(move)
                        if move.id != moves.last?.id { Theme.line.ui.frame(height: 1) }
                    }
                }
                .padding(20)
            }
            VStack(spacing: 8) {
                if count > 0 {
                    Button("\(Say.count(count))장 옮기기", action: accept).buttonStyle(BigButton()).monospacedDigit()
                }
                Button(moves.isEmpty ? "닫기" : "나중에") { dismiss() }.buttonStyle(BigButton(quiet: true))
            }
            .padding(.horizontal, 20).padding(.top, 10).padding(.bottom, 14)
        }
        .presentationDetents([.large])
        .task { await load() }
        // 살펴보고 닫은 것도 물어본 것이다. 다시 조르지 않는다.
        .onDisappear { if !done { app.sorter.fresh = false; app.askLater() } }
        .sheet(item: $turning) { turn in
            FolderPicker(title: "어느 폴더로 옮길까요?") { change(turn.id, to: $0) }
                .foregroundStyle(Theme.ink.ui).presentationCornerRadius(26)
        }
    }

    private func load() async {
        moves = app.sorter.moves
        let taught = app.learner.found.keys.filter { library.tree[$0] != nil }.sorted()
        guard !taught.isEmpty else { return }
        reading = true
        var learned: [(folder: FolderID, photos: [PhotoID])] = []
        for folder in taught {
            guard let finds = await app.learner.finds(for: folder, in: library) else { continue }
            if finds.ask.isEmpty { clear.append(folder) }
            learned.append((folder, finds.sure))
        }
        guard !Task.isCancelled else { return }
        withAnimation(.snappy(duration: 0.3)) { moves = library.tree.joining(learned, to: moves); reading = false }
    }

    private func accept() {
        done = true
        let own = chosen
        dismiss()
        app.accept(own, without: off)
        for folder in clear where own.contains(where: { $0.home == folder }) { app.learner.reviewed(folder) }
    }

    /// 앱이 고른 폴더가 아니면 바꾼다. 이미 그 폴더로 가는 묶음이 있으면 합친다.
    private func change(_ id: String, to folder: FolderID) {
        guard let i = moves.firstIndex(where: { $0.id == id }), moves[i].home != folder else { return }
        withAnimation(.snappy(duration: 0.3)) {
            var move = moves.remove(at: i)
            closed.remove(id)
            move.home = folder
            move.group = nil
            move.learned = false
            move.name = library.tree[folder]?.name ?? move.name
            if open.remove(id) != nil { open.insert(move.id) }
            if let j = moves.firstIndex(where: { $0.home == folder }) {
                let there = Set(moves[j].photos)
                moves[j].photos += move.photos.filter { !there.contains($0) }
            } else { moves.insert(move, at: i) }
        }
    }

    // MARK: 묶음

    private func group(_ move: Move) -> some View {
        let on = !closed.contains(move.id), wide = open.contains(move.id), left = move.photos.count { !off.contains($0) }
        return VStack(alignment: .leading, spacing: 12) {
            Button { flip(move.id, in: &closed) } label: {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(move.home == nil ? "새 폴더 \(move.name)" : "\(move.name)에 넣을까요?").font(.system(size: 18, weight: .bold)).lineLimit(2)
                        Text(note(move, left)).font(.system(size: 14)).monospacedDigit().foregroundStyle(Theme.sub.ui)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: on ? "checkmark.circle.fill" : "circle").font(.system(size: 26)).foregroundStyle((on ? Theme.accent : Theme.link).ui)
                }
                .contentShape(Rectangle())
            }
            .accessibilityAddTraits(on ? .isSelected : [])
            Group {
                if wide { grid(move) } else { strip(move) }
            }
            .opacity(on ? 1 : 0.35)
            HStack(spacing: 8) {
                small(wide ? "접기" : "사진 보기", wide ? "chevron.up" : "square.grid.3x3") { withAnimation(.snappy(duration: 0.3)) { flip(move.id, in: &open) } }
                small("다른 폴더로", "folder") { turning = Turning(id: move.id) }
            }
        }
        .buttonStyle(.plain)
        .padding(.vertical, 18)
    }

    private func note(_ move: Move, _ left: Int) -> String {
        let films = move.photos.count { library.photo($0)?.kind.isVideo == true }
        let count = (left == move.photos.count ? "\(Say.count(left))장" : "\(Say.count(move.photos.count))장 중 \(Say.count(left))장") + (films > 0 ? ", 영상 \(Say.count(films))개 포함" : "")
        if move.learned { return count + ", 배운 대로 찾았어요" }
        return move.home != nil ? count : move.group.map { "\(count), \($0) 안에 만들어요" } ?? count
    }

    private func small(_ words: String, _ icon: String, _ act: @escaping () -> Void) -> some View {
        Button(action: act) {
            Label(words, systemImage: icon).font(.system(size: 15, weight: .semibold))
                .padding(.horizontal, 13).frame(height: 44)
                .background(Theme.soft.ui, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
        }
    }

    /// 접었을 때는 다섯 장만.
    private func strip(_ move: Move) -> some View {
        let first = Array(move.photos.lazy.filter { !off.contains($0) }.prefix(5))
        return HStack(spacing: 3) {
            ForEach(first, id: \.self) { ThumbCell(id: $0).aspectRatio(1, contentMode: .fit) }
            ForEach(0..<(5 - first.count), id: \.self) { _ in Color.clear.aspectRatio(1, contentMode: .fit) }
        }
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .accessibilityHidden(true)
    }

    private func grid(_ move: Move) -> some View {
        PickGrid(ids: move.photos, columns: 4, corner: 12, has: { !off.contains($0) }) { if $1 { off.subtract($0) } else { off.formUnion($0) } }
    }

    private func flip<T: Hashable>(_ id: T, in set: inout Set<T>) {
        if set.remove(id) == nil { set.insert(id) }
    }
}

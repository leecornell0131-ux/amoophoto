import SwiftUI
import TidyKit

/// "무슨 폴더예요?" 종류를 고르거나 직접 적는다. 답은 폴더에 남아 사진을 권할 때 앱의 짐작보다 먼저 쓰인다.
struct AboutSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(Library.self) private var library
    @Environment(\.dismiss) private var dismiss
    let id: FolderID

    @State private var topics: [String] = []
    @State private var words = ""
    @State private var writing = false
    @FocusState private var typing: Bool

    private var name: String { library.tree[id]?.name ?? "" }
    private var clean: String { words.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var teachable: Bool { library.tree.allPhotos(in: id).count >= Lesson.minimum }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 5) {
                    Text("\(name), 어떤 폴더예요?").font(.system(size: 22, weight: .bold))
                    Text(writing ? "적은 말만으로는 아직 사진을 찾지 못해요. 이 폴더의 사진을 보고 배워서 찾을게요." : "여기에 모으는 사진을 골라 주세요. 여러 개도 돼요.")
                        .font(.system(size: 15)).foregroundStyle(Theme.sub.ui).fixedSize(horizontal: false, vertical: true)
                }
                strip
                if writing {
                    TextField("예: 회사 장비 점검 사진", text: $words)
                        .font(.system(size: 18)).padding(.horizontal, 16).frame(height: 54)
                        .background(Theme.soft.ui, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Theme.accent.ui, lineWidth: 2))
                        .focused($typing).onAppear { typing = true }
                } else {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                        ForEach(Sorter.topics.map(\.name), id: \.self, content: chip)
                    }
                    VStack(spacing: 0) {
                        row("특정한 사람", "얼굴로 찾아요", "person.crop.circle") { tell(About()); app.sheet = .faces(id) }
                        row("여행, 행사처럼 여러 가지", "학습하지 않고, 사진도 권하지 않아요", "square.stack") { tell(About()); dismiss(); app.rest(id) }
                        row("직접 적기", "배워서 찾아요", "pencil") { withAnimation(.snappy(duration: 0.3)) { writing = true } }
                    }
                }
            }
            .padding(20)
        }
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .bottom) {
            let ready = writing ? !clean.isEmpty : !topics.isEmpty
            Button(writing && teachable ? "저장하고 학습시키기" : "저장", action: save)
                .buttonStyle(BigButton()).disabled(!ready).opacity(ready ? 1 : 0.45)
                .padding(.horizontal, 20).padding(.vertical, 12).background(.bar)
        }
        .presentationDetents([.large])
        .onAppear {
            guard let about = library.tree[id]?.about else { return }
            topics = about.topics
            words = about.words ?? ""
            writing = about.words != nil
        }
        // 답하지 않고 닫아도 다시 조르지 않는다.
        .onDisappear { app.wonder(id) }
    }

    private func save() {
        dismiss()
        if writing { tell(About(words: clean)); if teachable { app.teach(id) } } else { tell(About(topics: topics)) }
    }

    private func tell(_ about: About) { app.tell(id, about) }

    private var strip: some View {
        let own = library.tree.allPhotos(in: id), first = Array(library.photos.lazy.map(\.id).filter(own.contains).prefix(5))
        return HStack(spacing: 3) {
            ForEach(first, id: \.self) { ThumbCell(id: $0).aspectRatio(1, contentMode: .fit) }
            ForEach(0..<(5 - first.count), id: \.self) { _ in Color.clear.aspectRatio(1, contentMode: .fit) }
        }
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .accessibilityHidden(true)
    }

    private func chip(_ topic: String) -> some View {
        let on = topics.contains(topic)
        return Button { if on { topics.removeAll { $0 == topic } } else { topics.append(topic) } } label: {
            Text(topic).font(.system(size: 16, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity, minHeight: 50)
                .foregroundStyle((on ? Theme.onAccent : Theme.ink).ui)
                .background((on ? Theme.accent : Theme.soft).ui, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func row(_ title: String, _ note: String, _ icon: String, _ act: @escaping () -> Void) -> some View {
        Button(action: act) {
            HStack(spacing: 14) {
                Image(systemName: icon).font(.system(size: 20, weight: .semibold)).frame(width: 28)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.system(size: 17, weight: .semibold))
                    Text(note).font(.system(size: 14)).foregroundStyle(Theme.sub.ui)
                }
                Spacer(minLength: 0)
            }
            .frame(minHeight: 64).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

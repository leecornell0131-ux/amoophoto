import SwiftUI
import TidyKit
import UIKit

/// 지도 위에서 바로 여는 나누기 칸. 누른 자리에서 커지고, 지금 고른 칸 모양을 그대로 쓴다.
struct SplitOverlay: View {
    @Environment(AppModel.self) private var app
    @Environment(Library.self) private var library
    @Environment(\.accessibilityReduceMotion) private var calm

    var body: some View {
        GeometryReader { space in
            ZStack {
                if let open = app.splitting, let folder = library.tree[open.folder] {
                    Color.black.opacity(0.18).contentShape(Rectangle())
                        .onTapGesture { app.splitting = nil }
                        .transition(.opacity)
                        .accessibilityLabel("닫기").accessibilityAddTraits(.isButton)
                    Group { if open.lens == .days { DaysPanel(folder: folder) } else { SplitPanel(folder: folder, lens: open.lens) } }
                        .frame(width: min(340, space.size.width - 28))
                        .frame(maxHeight: space.size.height - 16)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .transition(calm ? .opacity : .scale(scale: 0.2, anchor: UnitPoint(x: open.from.midX / max(1, space.size.width), y: open.from.midY / max(1, space.size.height)))
                            .combined(with: .opacity))
                }
            }
            .animation(.spring(duration: 0.38, bounce: 0.2), value: app.splitting)
        }
    }
}

private struct SplitPanel: View {
    @Environment(AppModel.self) private var app
    @Environment(Library.self) private var library
    let folder: Folder
    let lens: Lens
    @State private var photos: [Photo] = []
    @State private var birthday = Date.now
    @State private var groups: [Split] = []
    @State private var names: [String] = []

    private var traits: UITraitCollection { app.map.traitCollection }
    private var tone: NodeShape.Tone { app.shape.tone((folder.cover ?? photos.first?.id).flatMap(app.thumbs.tint) ?? app.skin.edge, app.skin, traits) }

    var body: some View {
        let tone = tone
        VStack(spacing: 0) {
            Text(lens == .age ? "아기 생일이 언제예요?" : "어디서 찍었는지로 나눌까요?").font(.system(size: 19, weight: .bold))
                .accessibilityAddTraits(.isHeader)
            Text(note).font(.system(size: 14.5)).foregroundStyle(tone.sub.ui).multilineTextAlignment(.center).padding(.top, 4)
            if lens == .age { age } else { places }
            HStack(spacing: 8) {
                Button(folder.lens == lens ? "그만 나누기" : "닫기") {
                    if folder.lens == lens { app.split(folder.id, by: nil) } else { app.splitting = nil }
                }
                .buttonStyle(PanelButton(fill: tone.ink.withAlphaComponent(0.1), ink: tone.ink)).fixedSize(horizontal: true, vertical: false)
                Button(lens == .age ? "개월수로 나누기" : "장소로 나누기", action: apply)
                    .buttonStyle(PanelButton(fill: app.skin.accent, ink: app.skin.onAccent))
                    .disabled(lens == .place && groups.allSatisfy { $0.place == nil })
            }
            .padding(.top, 14)
        }
        .foregroundStyle(tone.ink.ui)
        .padding(18)
        .background { ShapePlate(shape: app.shape, tone: tone) }
        .environment(\.colorScheme, tone.dark ? .dark : .light)
        .onAppear(perform: load)
        .onChange(of: birthday) { groups = Split.byAge(photos, birthday: birthday) }
    }

    private var note: String {
        if lens == .age { return folder.birthday == nil ? "가장 오래된 사진 날짜에 맞춰 뒀어요" : "바꾸면 개월수를 다시 계산해요" }
        return groups.allSatisfy { $0.place == nil } ? "위치가 기록된 사진이 없어요" : "이름을 누르면 집, 회사처럼 바꿀 수 있어요"
    }

    private var age: some View {
        VStack(spacing: 8) {
            DatePicker("아기 생일", selection: $birthday, in: ...Date.now, displayedComponents: .date)
                .datePickerStyle(.wheel).labelsHidden()
                .environment(\.locale, Locale(identifier: "ko_KR"))
                .frame(height: 150).clipped()
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(groups, id: \.name) { group in
                        HStack(spacing: 7) {
                            if let first = group.photos.first { Thumb(id: first.id, side: 34) }
                            VStack(alignment: .leading, spacing: 0) {
                                Text(group.name).font(.system(size: 13.5, weight: .bold))
                                Text(Say.count(group.photos.count)).font(.system(size: 12.5)).foregroundStyle(tone.sub.ui)
                            }
                        }
                        .padding(5).padding(.trailing, 6)
                        .background(tone.ink.withAlphaComponent(0.08).ui, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                    }
                }
            }
            .scrollIndicators(.hidden)
            .frame(height: 46)
        }
        .padding(.top, 6)
    }

    private var places: some View {
        ScrollView {
            VStack(spacing: 7) {
                ForEach(groups.indices, id: \.self) { i in
                    HStack(spacing: 10) {
                        if let first = groups[i].photos.first { Thumb(id: first.id, side: 44) }
                        if groups[i].place != nil, names.indices.contains(i) {
                            TextField("장소 이름", text: $names[i]).font(.system(size: 16.5, weight: .bold)).submitLabel(.done)
                                .frame(minHeight: 44)
                        } else {
                            Text(groups[i].name).font(.system(size: 16.5, weight: .bold))
                            Spacer()
                        }
                        Text(Say.count(groups[i].photos.count)).font(.system(size: 15)).foregroundStyle(tone.sub.ui)
                    }
                    .padding(6).padding(.trailing, 8)
                    .background(tone.ink.withAlphaComponent(0.08).ui, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                }
            }
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(maxHeight: CGFloat(groups.count) * 63)
        .padding(.top, 12)
    }

    private func load() {
        photos = library.tree.allPhotos(in: folder.id).compactMap(library.photo).sorted { $0.date > $1.date }
        if lens == .age {
            birthday = min(.now, folder.birthday ?? photos.last { $0.date > .distantPast }?.date ?? .now)
            groups = Split.byAge(photos, birthday: birthday)
        } else {
            groups = Split.byPlace(photos, book: .shared, names: library.tree.places)
            names = groups.map(\.name)
        }
    }

    private func apply() {
        if lens == .age { return app.split(folder.id, by: .age, birthday: birthday) }
        var places = library.tree.places
        for (group, name) in zip(groups, names) {
            let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
            if !clean.isEmpty, clean != group.name { places.set(clean, for: group) }
        }
        app.split(folder.id, by: .place, names: places)
    }
}

/// 사귄 날과 결혼한 날을 넣는 칸.
private struct DaysPanel: View {
    @Environment(AppModel.self) private var app
    @Environment(Library.self) private var library
    let folder: Folder
    @State private var days = Days()
    @State private var turning = Days.Mark.met
    @State private var splitting = false

    var body: some View {
        let cover = folder.cover ?? library.tree.allPhotos(in: folder.id).compactMap(library.photo).max { $0.date < $1.date }?.id
        let tone = app.shape.tone(cover.flatMap(app.thumbs.tint) ?? app.skin.edge, app.skin, app.map.traitCollection)
        VStack(spacing: 0) {
            Text(headline).font(.system(size: 21, weight: .heavy)).monospacedDigit().contentTransition(.numericText())
                .accessibilityAddTraits(.isHeader)
            Text("첫날을 1일로 세요").font(.system(size: 14.5)).foregroundStyle(tone.sub.ui).padding(.top, 3)
            VStack(spacing: 7) { row(.met, "사귄 날", tone); row(.wed, "결혼한 날", tone) }.padding(.top, 12)
            if days[turning] != nil {
                DatePicker("날짜", selection: Binding { days[turning] ?? .now } set: { days[turning] = $0 }, in: ...Date.now, displayedComponents: .date)
                    .datePickerStyle(.wheel).labelsHidden()
                    .environment(\.locale, Locale(identifier: "ko_KR"))
                    .frame(height: 132).clipped()
            }
            if !days.isEmpty {
                VStack(spacing: 0) {
                    Toggle("폴더에 D+ 보이기", isOn: $days.shown).frame(minHeight: 44)
                    Toggle("기간별로 나누기", isOn: $splitting).frame(minHeight: 44)
                }
                .font(.system(size: 16, weight: .semibold)).tint(app.skin.accent.ui).padding(.top, 6)
            }
            HStack(spacing: 8) {
                Button("닫기") { app.splitting = nil }
                    .buttonStyle(PanelButton(fill: tone.ink.withAlphaComponent(0.1), ink: tone.ink)).fixedSize(horizontal: true, vertical: false)
                Button("저장") { app.setDays(days, of: folder.id, splitting: splitting) }
                    .buttonStyle(PanelButton(fill: app.skin.accent, ink: app.skin.onAccent))
                    .disabled(days.isEmpty && folder.days == nil)
            }
            .padding(.top, 12)
        }
        .foregroundStyle(tone.ink.ui)
        .padding(18)
        .background { ShapePlate(shape: app.shape, tone: tone) }
        .environment(\.colorScheme, tone.dark ? .dark : .light)
        .animation(.snappy(duration: 0.25), value: days)
        .onAppear {
            days = folder.days ?? Days()
            turning = days.counting ?? .met
            splitting = folder.lens == .days
        }
    }

    private var headline: String {
        guard let mark = days.counting, let start = days[mark] else { return "언제부터 함께했어요?" }
        return "\(mark == .met ? "사귄 지" : "결혼한 지") \(Say.count(Days.number(of: .now, from: start)))일"
    }

    private func row(_ mark: Days.Mark, _ name: String, _ tone: NodeShape.Tone) -> some View {
        let on = days[mark] != nil && turning == mark
        return HStack(spacing: 0) {
            Button {
                if days[mark] == nil { days[mark] = Calendar.current.startOfDay(for: .now) }
                turning = mark
                days.base = mark
            } label: {
                HStack {
                    Text(name).font(.system(size: 16.5, weight: .bold))
                    Spacer()
                    Text(days[mark].map(Say.day) ?? "넣기").font(.system(size: 16, weight: .medium)).monospacedDigit()
                        .foregroundStyle(tone.sub.ui)
                }
                .frame(minHeight: 48).contentShape(Rectangle())
            }
            if days[mark] != nil {
                Button {
                    days[mark] = nil
                    if let left = days.counting { turning = left; days.base = left } else { splitting = false }
                } label: { Image(systemName: "xmark").font(.system(size: 13, weight: .bold)).frame(width: 40, height: 48).contentShape(Rectangle()) }
                    .accessibilityLabel("\(name) 비우기")
            }
        }
        .buttonStyle(.plain)
        .padding(.leading, 14).padding(.trailing, days[mark] == nil ? 14 : 2)
        .background(tone.ink.withAlphaComponent(0.08).ui, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
        .overlay { if on { RoundedRectangle(cornerRadius: 13, style: .continuous).strokeBorder(app.skin.accent.ui, lineWidth: 2) } }
    }
}

private struct Thumb: View {
    @Environment(AppModel.self) private var app
    let id: PhotoID
    let side: CGFloat
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            app.skin.fill.ui
            if let image { Image(uiImage: image).resizable().scaledToFill() }
        }
        .frame(width: side, height: side)
        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        .task(id: id) {
            for _ in 0..<20 {
                image = app.thumbs.image(id, .tile)
                if image != nil || Task.isCancelled { return }
                try? await Task.sleep(for: .milliseconds(120))
            }
        }
        .accessibilityHidden(true)
    }
}

private struct PanelButton: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    let fill: UIColor
    let ink: UIColor
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size: 16, weight: .bold))
            .padding(.horizontal, 16).frame(maxWidth: .infinity, minHeight: 50)
            .foregroundStyle(ink.ui)
            .background(fill.ui, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
            .opacity(!enabled ? 0.4 : configuration.isPressed ? 0.75 : 1)
    }
}

/// 지도 칸과 똑같은 바탕.
private struct ShapePlate: View {
    let shape: NodeShape
    let tone: NodeShape.Tone
    private let edge: CGFloat = 30

    var body: some View {
        ZStack {
            if shape == .glass { RoundedRectangle(cornerRadius: shape.radius * 1.5).fill(.regularMaterial) }
            Canvas { context, size in
                context.withCGContext { g in
                    UIGraphicsPushContext(g)
                    shape.draw(g, CGRect(origin: .zero, size: size).insetBy(dx: edge, dy: edge), shape.radius * 1.5, tone, 1.5)
                    UIGraphicsPopContext()
                }
            }
            .padding(-edge)
        }
    }
}

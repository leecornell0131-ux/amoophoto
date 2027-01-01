import SwiftUI
import TidyKit

struct RootView: View {
    @Environment(AppModel.self) private var app
    @Environment(Library.self) private var library
    @Environment(\.scenePhase) private var phase

    var body: some View {
        @Bindable var app = app
        ZStack {
            VStack(spacing: 0) {
                header
                ZStack(alignment: .top) {
                    MapHost(view: app.map)
                    if app.places.open {
                        EarthHost(view: app.places.earth)
                        PlaceOverlay()
                    }
                    if let hint = app.hint {
                        Text(hint).font(.system(size: 16, weight: .bold))
                            .padding(.horizontal, 18).padding(.vertical, 9)
                            .foregroundStyle(app.skin.onAccent.ui)
                            .background(app.skin.accent.ui, in: Capsule())
                            .padding(.top, 14)
                            .transition(.move(edge: .top).combined(with: .opacity))
                            .allowsHitTesting(false)
                    }
                    if library.access != .notDetermined, !library.allowed { NoAccess() }
                }
                .animation(.snappy(duration: 0.2), value: app.hint == nil)
                .overlay(alignment: .bottomTrailing) { resetButton }
                // 위쪽에는 별이 모이는 "정리 전"이 있어 아래에 둔다.
                .overlay(alignment: .bottom) { if app.hint == nil, !app.picking, app.focus == nil, app.toast == nil { OpeningCard() } }
                .overlay { EmptyGuide() }
                .overlay(alignment: .bottom) { NextCard() }
                .overlay(alignment: .bottom) { ToastView() }
                .overlay { SplitOverlay() }
                .coordinateSpace(.named("map"))
                Rail()
                tabs
            }
            .background { VStack(spacing: 0) { app.skin.top.ui; app.skin.bottom.ui }.ignoresSafeArea() }
            // 아이폰 설정에서 "버튼 모양"을 켜면 기본 단추 뒤에 회색 판이 덧붙어 늘어난다. 단추 모양은 우리가 그린다.
            .buttonStyle(.plain)
            .accessibilityHidden(app.asking)
            if app.asking { FirstRun().transition(.opacity.combined(with: .scale(scale: 1.12))).zIndex(1) }
        }
        .task { await app.start(); Night.morning(app) }
        .onChange(of: library.revision) {
            app.redraw()
            if library.loaded { app.sorter.gather(library); app.study(); app.whereabouts.look(at: library) }
        }
        .onChange(of: phase) { 
            if phase == .active { if library.allowed { Night.morning(app); app.redraw() } else { Task { await app.start() } } }
            if phase == .background { Night.rest(app) }
        }
        .sheet(item: $app.sheet) { SheetView(sheet: $0).environment(app).environment(library) }
        .fullScreenCover(item: $app.adding) { AddPhotos(folder: $0.id).environment(app).environment(library) }
        .fullScreenCover(item: $app.page) { GridScreen(page: $0).environment(app).environment(library) }
    }

    private var header: some View {
        HStack(spacing: 0) {
            Text(title).font(app.skin.serif ? Font(app.skin.font(27, .bold)) : .system(size: 30, weight: .heavy)).foregroundStyle(app.skin.ink.ui)
                .lineLimit(1).minimumScaleFactor(0.6)
                .accessibilityAddTraits(.isHeader)
            if app.tab == .places, app.places.head.count > 0 {
                Text("\(Say.count(app.places.head.count))장").font(.system(size: 16, weight: .medium)).monospacedDigit().lineLimit(1)
                    .foregroundStyle(app.skin.sub.ui).padding(.leading, 8)
            }
            Spacer()
            LearnRing()
            if Skin.choosable { icon("paintpalette", "꾸미기") { app.sheet = .skins } }
            // 아이폰 사진 앱처럼 시간순으로 쭉 나온다. 최근 것이 맨 아래다.
            Button { app.page = .init(title: "전체 사진", source: .all) } label: {
                HStack(spacing: 6) {
                    Image(systemName: "photo.on.rectangle").font(.system(size: 16, weight: .semibold))
                    Text("전체 보기").font(.system(size: 15, weight: .semibold)).lineLimit(1)
                }
                .fixedSize()
                .padding(.horizontal, 12).frame(height: 38)
                .background(app.skin.button.ui, in: Capsule())
                .frame(height: 46).contentShape(Rectangle())
            }
            .foregroundStyle(app.skin.ink.ui)
            .accessibilityLabel("전체 보기")
            .padding(.leading, 4).padding(.trailing, 6)
        }
        .padding(.leading, 20).padding(.trailing, 8).padding(.vertical, 6)
        .background(app.skin.top.ui)
    }

    /// 장소 지도에서는 지금 보이는 곳의 이름이 된다.
    private var title: String { app.tab == .places ? app.places.head.name ?? app.tab.title : app.tab.title }

    private func icon(_ name: String, _ label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: name).font(.system(size: 20, weight: .semibold)).frame(width: 46, height: 46)
        }
        .foregroundStyle(app.skin.ink.ui)
        .accessibilityLabel(label)
    }

    @ViewBuilder private var resetButton: some View {
        if app.tab == .folders, library.tree.folders.contains(where: { $0.spot != nil }), app.toast == nil, app.opening == nil, app.next == nil, app.offered.isEmpty, !app.asksMoves, !app.asksTwins, app.doubt == nil {
            Button("자리 정돈") { app.resetSpots() }
                .font(.system(size: 14, weight: .semibold))
                .padding(.horizontal, 14).frame(height: 40)
                .foregroundStyle(app.skin.ink.ui)
                .background(app.skin.card.ui, in: Capsule())
                .overlay(Capsule().strokeBorder(app.skin.edge.ui, lineWidth: 1.5))
                .padding(12)
        }
    }

    private var tabs: some View {
        HStack(spacing: 0) {
            ForEach(Tab.allCases, id: \.self) { tab in
                Button {
                    if app.tab != tab { app.tab = tab } else if tab == .places { app.places.earth.wide() } else { app.map.go(to: nil) }
                } label: {
                    VStack(spacing: 3) {
                        Image(systemName: tab.icon).font(.system(size: 20, weight: .semibold))
                            .symbolVariant(app.tab == tab ? .fill : .none)
                        Text(tab.name).font(.system(size: 12.5, weight: .semibold))
                    }
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .contentShape(Rectangle())
                }
                .foregroundStyle((app.tab == tab ? app.skin.accent : app.skin.sub).ui)
                .accessibilityAddTraits(app.tab == tab ? .isSelected : [])
            }
        }
        .buttonStyle(.plain)
        .background(app.skin.bottom.ui)
        .overlay(alignment: .top) { app.skin.edge.withAlphaComponent(0.35).ui.frame(height: 1) }
    }
}

/// 지도 아래 줄. 지금 들어와 있는 폴더와 할 수 있는 일.
struct Rail: View {
    @Environment(AppModel.self) private var app
    @Environment(Library.self) private var library
    @State private var dragging = false

    var body: some View {
        HStack(spacing: 8) {
            if app.tab == .places { PlaceRail() } else if let node = app.focus, !app.picking { tools(node) } else {
                // 단추가 다 안 들어가면 그림만 남기고, 그래도 넘치면 옆으로 민다.
                ViewThatFits(in: .horizontal) {
                    row(tight: false)
                    row(tight: true)
                    ScrollView(.horizontal) { row(tight: true) }.scrollIndicators(.hidden)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            if app.tab == .folders, library.loaded, !app.picking, app.focus == nil { plus { plusSign } .padding(.trailing, 12) }
        }
        .frame(height: 64)
        .background(app.skin.bottom.ui)
        .overlay(alignment: .top) { app.skin.edge.withAlphaComponent(0.35).ui.frame(height: 1) }
    }

    /// 폴더 안에서 할 수 있는 일. 같은 폭으로 나눠 밀지 않아도 한눈에 다 보인다. 이름과 장수는 지도에 있으므로 여기 적지 않는다.
    private func tools(_ node: MapNode) -> some View {
        HStack(spacing: 5) {
            // 어디로 나가는지 단추에 적는다.
            let home = node.parent.flatMap { $0.parent == nil ? nil : $0.name }
            Button { app.map.up() } label: { ToolFace(icon: "chevron.left", words: home ?? "처음으로") }
                .accessibilityLabel(home.map { "\($0)(으)로 나가기" } ?? "처음으로 나가기")
            if case .group(let key) = node.kind, key != "loose?" {
                Button { app.open(node) } label: {
                    Text(key == "twins" ? "베스트만 남기기" : "골라서 지우기").font(.system(size: 16, weight: .bold)).frame(maxWidth: .infinity).frame(height: ToolFace.height)
                        .foregroundStyle(app.skin.onAccent.ui).background(app.skin.accent.ui, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                }
                .containerRelativeFrame(.horizontal) { width, _ in width * 0.7 }
            } else {
                Button { app.open(node) } label: { ToolFace(icon: "square.grid.2x2", words: "목록") }.accessibilityLabel("목록")
            }
            if app.tab == .folders, let id = node.folder, app.places.folders.contains(id) {
                Button { app.showOnEarth(id) } label: { ToolFace(icon: "globe.asia.australia", words: "장소") }.accessibilityLabel("지도로 보기")
            }
            if let id = node.folder { LearnTool(folder: id, count: node.photos.count) }
            if app.tab == .folders, node.kids.isEmpty, node.photos.count > 1 {
                Button { app.map.startPicking() } label: { ToolFace(icon: "checkmark.circle", words: "고르기", strong: node.kind == .loose) }.accessibilityLabel("고르기")
            }
            if let id = node.folder, !node.photos.isEmpty {
                Button { app.sheet = .album(id) } label: { ToolFace(icon: "square.and.arrow.up", words: "앨범으로") }.accessibilityLabel("앨범으로")
            }
            if app.tab == .folders, library.loaded { plus { ToolFace(icon: "plus", words: "새 폴더", strong: true) } }
        }
        .buttonStyle(ToolPress())
        .padding(.horizontal, 10)
    }

    private func row(tight: Bool) -> some View {
        HStack(spacing: 7) { content(tight) }.padding(.leading, 12).frame(height: 64).fixedSize(horizontal: true, vertical: false)
    }

    @ViewBuilder private func content(_ tight: Bool) -> some View {
        if app.picking {
            Button("취소") { app.map.stopPicking() }.buttonStyle(Chip(skin: app.skin))
            Text(app.picks.isEmpty ? "쓸어서 골라요" : "\(Say.count(app.picks.count))장").font(.system(size: 17, weight: .bold)).monospacedDigit()
                .foregroundStyle(app.skin.ink.ui).padding(.horizontal, 4)
            Button("모두") { app.map.pickAll() }.buttonStyle(Chip(skin: app.skin))
            if !app.picks.isEmpty {
                Button { app.sheet = .choose(app.picks) } label: { Label("넣기", systemImage: "folder.badge.plus").labelStyle(Fold(tight: tight)) }
                    .buttonStyle(Chip(skin: app.skin, strong: true)).accessibilityLabel("폴더에 넣기")
                Button { let ids = app.picks; Task { if await app.delete(ids) { app.map.stopPicking() } } } label: { Image(systemName: "trash") }
                    .buttonStyle(Chip(skin: app.skin)).accessibilityLabel("지우기")
            }
        } else if app.tab == .folders, app.movable > 0, !app.asksMoves, !(app.sorter.many && app.sorter.working), !app.tints.working {
            Button { app.sheet = .moves } label: { Label("옮길 사진 \(Say.count(app.movable))장", systemImage: "sparkles") }
                .buttonStyle(Chip(skin: app.skin))
            if app.sorter.working { looking }
        } else if app.tab == .tidy, library.loaded {
            // 찾는 중이거나 겹친 사진이 없어도 늘 여기서 연다.
            Button { app.sheet = .twins } label: { Label(app.twins.extra.isEmpty ? "겹친 사진 찾기" : "겹친 사진 \(Say.count(app.twins.extra.count))장", systemImage: "square.on.square") }
                .buttonStyle(Chip(skin: app.skin, strong: true))
            if !app.twins.ready {
                Text(app.twins.pause == nil && app.twins.working ? "찾는 중 \(Say.count(app.twins.seen))/\(Say.count(app.twins.total))" : "쉬는 중")
                    .font(.system(size: 14)).monospacedDigit().foregroundStyle(app.skin.sub.ui)
            }
        } else if app.tab == .folders, app.sorter.working, !app.sorter.many || !library.tree.folders.isEmpty { looking } else {
            Text(app.tab == .folders ? "벌려서 확대하고, 길게 눌러 옮겨요" : "누르면 큰 것부터 펼쳐져요")
                .font(.system(size: 14.5)).foregroundStyle(app.skin.sub.ui).padding(.leading, 6)
        }
    }

    private var looking: some View {
        Text("사진 살펴보는 중 \(Say.count(app.sorter.seen))/\(Say.count(app.sorter.total))")
            .font(.system(size: 14)).monospacedDigit().foregroundStyle(app.skin.sub.ui)
    }

    private var plusSign: some View {
        Image(systemName: "plus").font(.system(size: 22, weight: .bold))
            .frame(width: 50, height: 50)
            .foregroundStyle(app.skin.onAccent.ui)
            .background(app.skin.accent.ui, in: RoundedRectangle(cornerRadius: 17, style: .continuous))
    }

    /// 누르면 지금 보는 폴더 안에, 끌어다 놓으면 놓은 자리에 만든다.
    private func plus(@ViewBuilder _ face: () -> some View) -> some View {
        face()
            .opacity(dragging ? 0.35 : 1)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .global)
                .onChanged { value in
                    guard dragging || hypot(value.translation.width, value.translation.height) > 10 else { return }
                    dragging = true
                    app.map.aimNewFolder(at: app.map.convert(value.location, from: nil))
                }
                .onEnded { value in
                    if dragging { app.map.dropNewFolder(at: app.map.convert(value.location, from: nil)) }
                    else { app.sheet = .newFolder(parent: app.focus?.nearestFolder, spot: nil) }
                    dragging = false
                })
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("새 폴더")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { app.sheet = .newFolder(parent: app.focus?.nearestFolder, spot: nil) }
    }
}

/// 폴더 안 아래 줄의 단추 하나. 그림 아래에 이름을 적는다.
struct ToolFace: View {
    static let height: CGFloat = 52
    @Environment(AppModel.self) private var app
    let icon: String
    let words: String
    var strong = false

    var body: some View {
        VStack(spacing: 3) {
            Image(systemName: icon).font(.system(size: 18, weight: .semibold)).frame(height: 22)
            Text(words).font(.system(size: 11, weight: .semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.75)
        }
        .padding(.horizontal, 3)
        .frame(maxWidth: .infinity).frame(height: Self.height)
        .foregroundStyle((strong ? app.skin.onAccent : app.skin.ink).ui)
        .background((strong ? app.skin.accent : app.skin.button).ui, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
        .contentShape(Rectangle())
    }
}

struct ToolPress: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { configuration.label.opacity(configuration.isPressed ? 0.7 : 1) }
}

/// 자리가 모자라면 글자를 접는다.
struct Fold: LabelStyle {
    let tight: Bool
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 6) {
            configuration.icon
            if !tight { configuration.title }
        }
    }
}

struct Chip: ButtonStyle {
    let skin: Skin
    var strong = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 15, weight: .semibold)).lineLimit(1)
            .padding(.horizontal, 13).frame(height: 44)
            .foregroundStyle((strong ? skin.onAccent : skin.ink).ui)
            .background((strong ? skin.accent : skin.button).ui, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}

struct ToastView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        ZStack {
            if let toast = app.toast {
                HStack {
                    Text(toast.words).font(.system(size: 15)).frame(maxWidth: .infinity, alignment: .leading)
                    if toast.old != nil { Button("되돌리기") { app.undo() }.font(.system(size: 15, weight: .bold)).foregroundStyle(UIColor(hex: 0x7FE0CD).ui) }
                }
                .padding(.horizontal, 18).padding(.vertical, 14)
                .foregroundStyle(.white)
                .background(UIColor(hex: 0x1B211F).ui, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
                .shadow(color: .black.opacity(0.25), radius: 12, y: 5)
                .padding(12)
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .task(id: toast.id) {
                    try? await Task.sleep(for: .seconds(5))
                    if !Task.isCancelled, app.toast?.id == toast.id { app.toast = nil }
                }
            }
        }
        .animation(.snappy(duration: 0.28), value: app.toast)
    }
}

struct NoAccess: View {
    @Environment(AppModel.self) private var app
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(spacing: 14) {
            Text("사진을 볼 수 있게 허용해 주세요").font(.system(size: 21, weight: .bold))
            Text("폴더를 만들고 정리하려면 전체 사진 접근이 필요해요. 사진은 이 아이폰 밖으로 나가지 않아요.")
                .font(.system(size: 16)).multilineTextAlignment(.center)
            Button("설정 열기") { if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) } }.buttonStyle(BigButton())
        }
        .foregroundStyle(app.skin.ink.ui)
        .padding(28)
        .frame(maxHeight: .infinity)
    }
}

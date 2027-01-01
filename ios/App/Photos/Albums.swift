import Photos
import SwiftUI
import TidyKit

enum Albums {
    /// 사용자가 만든 앨범과 앨범 폴더. 아이폰이 저절로 만든 "사람들", "추억" 같은 것은 다른 앱에 열려 있지 않다.
    static func read() async -> [Album] {
        await Task.detached(priority: .userInitiated) { read(PHCollectionList.fetchTopLevelUserCollections(with: nil)) }.value
    }

    nonisolated private static func read(_ list: PHFetchResult<PHCollection>) -> [Album] {
        var albums: [Album] = []
        list.enumerateObjects { one, _, _ in
            let name = one.localizedTitle ?? "이름 없는 앨범"
            var album = Album(id: one.localIdentifier, name: name)
            if let collection = one as? PHAssetCollection {
                let options = PHFetchOptions()
                options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
                PHAsset.fetchAssets(in: collection, options: options).enumerateObjects { asset, _, _ in
                    if asset.mediaType == .image || asset.mediaType == .video { album.photos.append(asset.localIdentifier) }
                }
            } else if let folder = one as? PHCollectionList {
                album.kids = read(PHCollection.fetchCollections(in: folder, options: nil))
            }
            if !album.photos.isEmpty || !album.kids.isEmpty { albums.append(album) }
        }
        return albums
    }
}

/// 아이폰 앨범을 골라 폴더로 가져온다.
struct AlbumImport: View {
    @Environment(\.dismiss) private var dismiss
    /// 지난번에 고른 것. 처음이면 nil.
    var before: [Album]?
    var button = "폴더로 가져오기"
    let done: ([Album]) -> Void
    @State private var albums: [Album]?
    @State private var on = Set<String>()

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 5) {
                Text("아이폰 앨범 가져오기").font(.system(size: 22, weight: .bold))
                Text("고른 앨범을 같은 이름의 폴더로 만들어요. 사진은 복사하지 않고, 아이폰 앨범도 그대로 있어요.").font(.system(size: 15)).foregroundStyle(Theme.sub.ui).fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading).padding(20)
            if let albums {
                if albums.isEmpty {
                    Spacer()
                    Text("아이폰에 만들어 둔 앨범이 없어요").foregroundStyle(Theme.sub.ui)
                    Spacer()
                } else {
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(albums.filter { !$0.byApp }, content: row)
                            let apps = albums.filter(\.byApp)
                            if !apps.isEmpty {
                                Text("앱이 만든 앨범").font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.sub.ui).frame(maxWidth: .infinity, alignment: .leading).padding(.top, 18).padding(.bottom, 4)
                                ForEach(apps, content: row)
                            }
                        }
                        .padding(.horizontal, 20)
                    }
                }
                Button(albums.isEmpty ? "닫기" : on.isEmpty && before == nil ? "앨범을 골라 주세요" : on.isEmpty ? "가져오지 않기" : "\(on.count)개 \(button)") {
                    dismiss()
                    if !albums.isEmpty { done(albums.filter { on.contains($0.id) }) }
                }
                .buttonStyle(BigButton()).disabled(!albums.isEmpty && on.isEmpty && before == nil).padding(20)
            } else { Spacer(); ProgressView(); Spacer() }
        }
        .foregroundStyle(Theme.ink.ui)
        .presentationDetents([.large]).presentationDragIndicator(.visible)
        .task {
            let found = await Albums.read()
            // 직접 만든 앨범은 미리 골라 둔다.
            on = Set((before ?? found.filter { !$0.byApp }).map(\.id))
            albums = found
        }
    }

    private func row(_ album: Album) -> some View {
        let picked = on.contains(album.id), first = album.photos.first ?? album.kids.lazy.compactMap { $0.photos.first }.first
        return Button { if picked { on.remove(album.id) } else { on.insert(album.id) } } label: {
            HStack(spacing: 14) {
                Group { if let first { ThumbCell(id: first) } else { Theme.soft.ui } }
                    .frame(width: 54, height: 54).clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(album.name).font(.system(size: 17, weight: .semibold)).lineLimit(1)
                    Text((album.kids.isEmpty ? "" : "앨범 \(album.kids.count)개, ") + "\(Say.count(album.all.count))장").font(.system(size: 14)).foregroundStyle(Theme.sub.ui)
                }
                Spacer()
                Image(systemName: picked ? "checkmark.circle.fill" : "circle").font(.system(size: 25)).foregroundStyle((picked ? Theme.accent : Theme.link).ui)
            }
            .frame(minHeight: 70).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityAddTraits(picked ? .isSelected : [])
    }
}

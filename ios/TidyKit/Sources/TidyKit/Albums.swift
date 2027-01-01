import Foundation

/// 아이폰 사진 앱에 이미 있는 앨범 하나. 앨범을 묶은 폴더면 `kids`가 있다.
public struct Album: Equatable, Identifiable, Sendable {
    public let id: String
    public let name: String
    public var photos: [PhotoID]
    public var kids: [Album]
    public init(id: String, name: String, photos: [PhotoID] = [], kids: [Album] = []) { self.id = id; self.name = name; self.photos = photos; self.kids = kids }

    public var all: Set<PhotoID> { kids.reduce(into: Set(photos)) { $0.formUnion($1.all) } }

    /// 다른 앱이 만든 앨범인지. 아이폰은 누가 만들었는지 알려 주지 않아서 이름으로 짐작한다.
    public var byApp: Bool {
        let plain = name.lowercased().filter { !$0.isWhitespace }
        return kids.isEmpty && Self.apps.contains(plain)
    }
    static let apps: Set<String> = ["kakaotalk", "카카오톡", "instagram", "인스타그램", "facebook", "페이스북", "messenger", "whatsapp", "telegram", "line", "라인", "twitter", "x", "snapchat",
                                    "tiktok", "band", "밴드", "naver", "네이버", "snow", "스노우", "b612", "soda", "foodie", "ulike", "vsco", "snapseed", "lightroom", "capcut", "picsart",
                                    "meitu", "discord", "slack", "pinterest", "threads", "wechat", "weixin", "라인카메라", "linecamera", "캔디카메라", "epik", "canva"]
}

public extension FolderTree {
    /// 앨범을 같은 모양의 폴더로 들여온다. 같은 이름의 폴더가 있으면 거기에 더하고, 앱이 만든 앨범이 여럿이면 한데 묶는다.
    mutating func adopt(_ albums: [Album]) {
        for album in albums where !album.byApp { adopt(album, in: nil) }
        let apps = albums.filter(\.byApp)
        guard !apps.isEmpty else { return }
        let home = apps.count > 1 ? children(of: nil).first { $0.name == Self.appHome }?.id ?? create(Self.appHome) : nil
        for album in apps { adopt(album, in: home) }
    }
    /// 아직 가져오지 않은 직접 만든 앨범. 같은 이름의 폴더에 사진이 다 들어 있으면 이미 가져왔거나 이 앱에서 내보낸 것이다.
    func missing(_ albums: [Album], seen: Set<String>) -> [Album] {
        albums.filter { album in
            !album.byApp && !album.all.isEmpty && !seen.contains(album.id)
                && !folders.contains { $0.name == album.name && album.all.isSubset(of: allPhotos(in: $0.id)) }
        }
    }
    static var appHome: String { "앱에서 저장" }

    private mutating func adopt(_ album: Album, in parent: FolderID?) {
        guard !album.all.isEmpty else { return }
        let id = children(of: parent).first { $0.name == album.name }?.id ?? create(album.name, in: parent)
        if !album.photos.isEmpty { put(Set(album.photos), in: id) }
        for kid in album.kids { adopt(kid, in: id) }
    }
}

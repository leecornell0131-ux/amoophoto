import Photos
import SwiftUI
import TidyKit

/// 작은 사진 창고. 지도와 목록이 함께 쓴다.
@MainActor
final class Thumbs {
    enum Size: Int, CaseIterable { case tile = 180, card = 520, wide = 1206 }

    /// 사진이 도착하면 부른다.
    var arrived: ((PhotoID) -> Void)?
    var asset: (PhotoID) -> PHAsset? = { _ in nil }
    private var watchers: [Int: (PhotoID) -> Void] = [:]
    private var tickets = 0

    private let manager = PHCachingImageManager()
    private let cache = NSCache<NSString, UIImage>()
    private var asked = Set<String>()
    var quiet: Bool { asked.isEmpty }
    private var tints: [PhotoID: UIColor] = [:]

    init() { cache.totalCostLimit = 220 * 1_024 * 1_024 }

    /// 지도 말고도 사진이 도착하기를 기다리는 화면이 있을 때.
    func watch(_ arrived: @escaping (PhotoID) -> Void) -> Int {
        tickets += 1
        watchers[tickets] = arrived
        return tickets
    }

    func unwatch(_ ticket: Int) { watchers[ticket] = nil }

    /// 있으면 바로 주고, 없으면 불러오기 시작한다. 그동안은 다른 크기라도 준다.
    func image(_ id: PhotoID, _ size: Size) -> UIImage? {
        let key = "\(id)@\(size.rawValue)"
        if let hit = cache.object(forKey: key as NSString) { return hit }
        if !asked.contains(key), let asset = asset(id) {
            asked.insert(key)
            let options = PHImageRequestOptions()
            options.deliveryMode = .opportunistic
            options.resizeMode = .fast
            options.isNetworkAccessAllowed = true
            let side = CGFloat(size.rawValue)
            #if targetEnvironment(simulator)
            // 시뮬레이터는 늘 나중에 주므로, 두 번에 한 번은 아이폰처럼 부르는 도중에 바로 받는다.
            asks += 1
            if asks % 2 == 0, UserDefaults.standard.bool(forKey: "rude") { options.isSynchronous = true }
            #endif
            // 아이폰은 흐린 사진을 이 함수가 끝나기도 전에 줄 때가 있다. 그 자리에서 알리면 그리던 도중에 또 그리게 되므로 한 박자 뒤에 알린다.
            var early = true
            defer { early = false }
            manager.requestImage(for: asset, targetSize: CGSize(width: side, height: side), contentMode: .aspectFill, options: options) { [weak self] image, info in
                let rough = (info?[PHImageResultIsDegradedKey] as? Bool) ?? false
                MainActor.assumeIsolated {
                    guard let self else { return }
                    if !rough { self.asked.remove(key) }
                    guard let image else { return }
                    self.cache.setObject(image, forKey: key as NSString, cost: Int(image.size.width * image.size.height * image.scale * image.scale * 4))
                    if self.tints[id] == nil { self.tints[id] = Self.tint(of: image) }
                    guard early else { return self.announce(id) }
                    self.earlies += 1
                    DispatchQueue.main.async { self.announce(id) }
                }
            }
        }
        if let now = cache.object(forKey: key as NSString) { return now }
        for other in Size.allCases.reversed() where other != size {
            if let rough = cache.object(forKey: "\(id)@\(other.rawValue)" as NSString) { return rough }
        }
        return nil
    }

    private func announce(_ id: PhotoID) {
        arrived?(id)
        for watcher in watchers.values { watcher(id) }
    }

    /// 부르는 도중에 바로 도착한 횟수. 화면을 찍어 확인할 때 본다.
    private(set) var earlies = 0
    #if targetEnvironment(simulator)
    private var asks = 0
    #endif
    func forget() { cache.removeAllObjects() }

    /// 대표 사진에서 고른 가지 색.
    func tint(_ id: PhotoID) -> UIColor? { tints[id] }

    nonisolated static func tint(of image: UIImage) -> UIColor? {
        guard let cg = image.cgImage else { return nil }
        let side = 16
        var px = [UInt8](repeating: 0, count: side * side * 4)
        let drawn = px.withUnsafeMutableBytes { raw -> Bool in
            guard let context = CGContext(data: raw.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                                          space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.interpolationQuality = .medium
            context.draw(cg, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        guard drawn else { return nil }
        var r = 0.0, g = 0.0, b = 0.0, sum = 0.0
        for i in stride(from: 0, to: px.count, by: 4) {
            let c = [Double(px[i]), Double(px[i + 1]), Double(px[i + 2])]
            let spread = c.max()! - c.min()!, w = spread * spread + 1
            r += c[0] * w; g += c[1] * w; b += c[2] * w; sum += w
        }
        var hue: CGFloat = 0, sat: CGFloat = 0
        UIColor(red: r / sum / 255, green: g / sum / 255, blue: b / sum / 255, alpha: 1).getHue(&hue, saturation: &sat, brightness: nil, alpha: nil)
        return UIColor(hue: hue, saturation: sat < 0.08 ? 0.1 : 0.55, brightness: 0.74, alpha: 1)
    }

    /// 한 장을 크게. 먼저 흐린 것이, 이어서 또렷한 것이 온다.
    @discardableResult
    func full(_ asset: PHAsset, side: CGFloat, _ show: @escaping (UIImage) -> Void) -> PHImageRequestID {
        let options = PHImageRequestOptions()
        options.deliveryMode = .opportunistic
        options.isNetworkAccessAllowed = true
        return manager.requestImage(for: asset, targetSize: CGSize(width: side, height: side), contentMode: .aspectFit, options: options) { image, _ in
            if let image { show(image) }
        }
    }

    func cancel(_ id: PHImageRequestID) { manager.cancelImageRequest(id) }
}

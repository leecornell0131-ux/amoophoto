import UIKit

/// 이어 붙이지 않고 화면에 한 장으로 까는 배경.
@MainActor
extension Skin {
    private static var made: [String: UIImage] = [:]

    var picture: UIImage? {
        if let known = Self.made[id] { return known }
        let image: UIImage?
        switch pattern {
        case .space: image = Self.milkyWay()
        case .celadon: image = Self.glaze()
        case .gallery: image = Self.wall()
        default: image = nil
        }
        Self.made[id] = image
        return image
    }

    /// 희미한 은하수. 기울어진 띠의 밝기를 점마다 셈한다.
    private static func milkyWay() -> UIImage? {
        let n = 256, cells = 20
        var seed = 11
        func random() -> Double { seed = seed * 16_807 % 2_147_483_647; return Double(seed) / 2_147_483_647 }
        let lattice = (0..<4).map { _ in (0..<(cells + 1) * (cells + 1)).map { _ in random() } }
        func smooth(_ a: Double, _ b: Double, _ v: Double) -> Double { let t = max(0, min(1, (v - a) / (b - a))); return t * t * (3 - 2 * t) }
        func noise(_ layer: Int, _ u: Double, _ v: Double) -> Double {
            let x = u.truncatingRemainder(dividingBy: Double(cells)), y = v.truncatingRemainder(dividingBy: Double(cells)), i = Int(x), j = Int(y)
            let p = smooth(0, 1, x - Double(i)), q = smooth(0, 1, y - Double(j)), row = cells + 1, all = lattice[layer]
            let top = all[j * row + i] * (1 - p) + all[j * row + i + 1] * p
            let low = all[(j + 1) * row + i] * (1 - p) + all[(j + 1) * row + i + 1] * p
            return top * (1 - q) + low * q
        }
        var px = [UInt8](repeating: 255, count: n * n * 4)
        for j in 0..<n {
            for i in 0..<n {
                let u = Double(i) / Double(n), v = Double(j) / Double(n)
                let e = u * 0.86 + v * 0.5 - 0.66 + (noise(0, u * 4, v * 4) - 0.5) * 0.2
                let f = noise(1, u * 6, v * 6) * 0.5 + noise(2, u * 12, v * 12) * 0.32 + noise(3, u * 19, v * 19) * 0.18
                let lane = e + 0.02 + (f - 0.5) * 0.16
                let band = exp(-(e * e) / 0.03) * (1 - 0.75 * exp(-(lane * lane) / 0.0016)) * (0.25 + f * 1.3)
                let warm = exp(-(e * e) / 0.006) * f, grain = (random() - 0.5) * 3, k = (j * n + i) * 4
                func put(_ at: Int, _ value: Double) { px[k + at] = UInt8(max(0, min(255, value))) }
                put(0, 3 + band * 24 + warm * 20 + grain)
                put(1, 4 + band * 29 + warm * 13 + grain)
                put(2, 8 + band * 44 + warm * 8 + grain)
            }
        }
        return px.withUnsafeMutableBytes { raw in
            CGContext(data: raw.baseAddress, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4, space: CGColorSpaceCreateDeviceRGB(),
                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)?.makeImage().map { UIImage(cgImage: $0) }
        }
    }

    private static func draw(_ size: CGSize, _ body: (CGContext) -> Void) -> UIImage { UIGraphicsImageRenderer(size: size).image { body($0.cgContext) } }

    nonisolated static func radial(_ g: CGContext, _ stops: [(CGFloat, UIColor)], _ a: CGPoint, _ from: CGFloat, _ b: CGPoint, _ to: CGFloat, after: Bool = false) {
        guard let wash = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: stops.map(\.1.cgColor) as CFArray, locations: stops.map(\.0)) else { return }
        g.drawRadialGradient(wash, startCenter: a, startRadius: from, endCenter: b, endRadius: to, options: after ? [.drawsAfterEndLocation, .drawsBeforeStartLocation] : [])
    }

    nonisolated static func linear(_ g: CGContext, _ stops: [(CGFloat, UIColor)], _ a: CGPoint, _ b: CGPoint) {
        guard let wash = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: stops.map(\.1.cgColor) as CFArray, locations: stops.map(\.0)) else { return }
        g.drawLinearGradient(wash, start: a, end: b, options: [.drawsAfterEndLocation, .drawsBeforeStartLocation])
    }

    /// 액자 틀이 흰 여백에 드리우는 그늘.
    nonisolated static func linearBand(_ g: CGContext, _ rect: CGRect) {
        g.saveGState()
        g.clip(to: rect)
        linear(g, [(0, UIColor.black.withAlphaComponent(0.2)), (1, UIColor.black.withAlphaComponent(0))], rect.origin, CGPoint(x: rect.minX, y: rect.maxY))
        g.restoreGState()
    }

    /// 빛을 받는 청자 유약.
    private static func glaze() -> UIImage {
        draw(CGSize(width: 200, height: 380)) { g in
            radial(g, [(0, UIColor(hex: 0xC6DCCF)), (0.5, UIColor(hex: 0xA7C6B6)), (1, UIColor(hex: 0x83AA98))], CGPoint(x: 64, y: 60), 5, CGPoint(x: 100, y: 190), 296, after: true)
        }
    }

    /// 천장 조명 세 개가 떨어진 흰 벽.
    private static func wall() -> UIImage {
        let w: CGFloat = 200, h: CGFloat = 380
        return draw(CGSize(width: w, height: h)) { g in
            UIColor(hex: 0xECECEA).setFill()
            g.fill(CGRect(x: 0, y: 0, width: w, height: h))
            for u in [CGFloat(0.16), 0.5, 0.84] {
                g.saveGState()
                g.translateBy(x: w * u, y: 0)
                g.scaleBy(x: 0.62, y: 1)
                radial(g, [(0, .white), (0.55, UIColor.white.withAlphaComponent(0.5)), (1, UIColor.white.withAlphaComponent(0))],
                       CGPoint(x: 0, y: -h * 0.12), 10, CGPoint(x: 0, y: h * 0.12), h * 0.62)
                g.restoreGState()
            }
            linear(g, [(0, UIColor(hex: 0x3C3C42).withAlphaComponent(0)), (1, UIColor(hex: 0x3C3C42).withAlphaComponent(0.1))], CGPoint(x: 0, y: h * 0.6), CGPoint(x: 0, y: h))
        }
    }
}

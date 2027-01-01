import SwiftUI
import UIKit

/// 지도 배경과 노드 색. 사용자가 고르고 이 기기에 기억한다.
struct Skin: Identifiable, Equatable {
    enum Pattern: Equatable { case dots, grid(CGFloat, CGFloat), cork, rings, stars, contours, none, photo, space, celadon, gallery }

    let id: String
    let name: String
    /// nil이면 아이폰의 밝고 어두운 화면을 따른다.
    var dark: Bool?
    var back: [UIColor]
    var pattern: Pattern
    var line = UIColor.white
    var ink = Theme.ink, sub = Theme.sub, card = Theme.card, edge = Theme.edge
    var accent = Theme.green, onAccent = Theme.onGreen
    /// 꾸미기를 쓸 수 있는지. 지금은 우주만 써서 꺼 두었다. 다른 모습을 골라 둔 폰도 우주로 열린다.
    /// 연습 장면을 찍을 때는 실행 옵션으로 고른 모습을 그대로 쓴다.
    static let choosable: Bool = {
        #if targetEnvironment(simulator)
        UserDefaults.standard.bool(forKey: "demo") && UserDefaults.standard.string(forKey: "only") == nil
        #else
        false
        #endif
    }()

    /// 이 배경과 한 벌인 칸 모양.
    var home: NodeShape?
    /// 이름과 숫자를 명조로 쓴다.
    var serif = false

    var red: UIColor { dark == nil ? Theme.red : UIColor(hex: dark == true ? 0xFF9D96 : 0xC9302C) }
    var fill: UIColor { dark == nil ? Theme.fill : edge.withAlphaComponent(0.28) }
    var top: UIColor { dark == nil ? Theme.page : pattern == .photo ? UIColor(hex: 0x1D2524) : back[0] }
    var bottom: UIColor { dark == nil ? Theme.page : pattern == .photo ? UIColor(hex: 0x1D2524) : back[back.count - 1] }
    var button: UIColor { dark == nil ? Theme.soft : card }
    var style: UIUserInterfaceStyle { dark.map { $0 ? .dark : .light } ?? .unspecified }

    private static func make(_ id: String, _ name: String, dark: Bool, _ back: [UInt32], _ pattern: Pattern, line: UInt32 = 0xFFFFFF,
                             ink: UInt32, sub: UInt32, card: UInt32, edge: UInt32, accent: UInt32, on: UInt32,
                             home: NodeShape? = nil, serif: Bool = false) -> Skin {
        Skin(id: id, name: name, dark: dark, back: back.map { UIColor(hex: $0) }, pattern: pattern, line: UIColor(hex: line),
             ink: UIColor(hex: ink), sub: UIColor(hex: sub), card: UIColor(hex: card), edge: UIColor(hex: edge),
             accent: UIColor(hex: accent), onAccent: UIColor(hex: on), home: home, serif: serif)
    }

    static let all: [Skin] = [
        make("space", "우주", dark: true, [0x030408, 0x030408], .space, ink: 0xF5F7FB, sub: 0xB4BDCC, card: 0x121722, edge: 0x8FA0C0, accent: 0xFFE2BE, on: 0x2A1A06, home: .orb),
        make("celadon", "청자", dark: false, [0xC0D8CA, 0x8DB3A1], .celadon, ink: 0x12302A, sub: 0x2F5348, card: 0xDCEBE1, edge: 0x4E8570, accent: 0x1D5443, on: 0xFFFFFF, home: .jade, serif: true),
        make("gallery", "전시실", dark: false, [0xF6F6F5, 0xE4E4E3], .gallery, ink: 0x161616, sub: 0x5F5F5B, card: 0xFFFFFF, edge: 0x8A8A86, accent: 0x161616, on: 0xFFFFFF, home: .frame, serif: true),
        Skin(id: "auto", name: "점 보드", dark: nil, back: [Theme.map, Theme.map], pattern: .dots, line: Theme.dot),
        make("grid", "모눈종이", dark: false, [0xFBFCFE, 0xEEF3FA], .grid(0.45, 1), line: 0xB9CBE4, ink: 0x1B2740, sub: 0x61708C, card: 0xFFFFFF, edge: 0x93A9CC, accent: 0x2456D6, on: 0xFFFFFF),
        make("cork", "코르크 보드", dark: false, [0xD9AE7E, 0xC4925F], .cork, ink: 0x3A2412, sub: 0x573A20, card: 0xFFFAF1, edge: 0x8F6237, accent: 0xA8321F, on: 0xFFFFFF),
        make("sun", "노을", dark: false, [0xFFD7A8, 0xF6A5A0, 0xA487C9], .none, ink: 0x4A1F3D, sub: 0x5E3354, card: 0xFFF8F4, edge: 0xC4647C, accent: 0x9C2C5C, on: 0xFFFFFF),
        make("mint", "민트", dark: false, [0xD8F3E6, 0xA9DFCB], .rings, ink: 0x0D3B31, sub: 0x3C685D, card: 0xFFFFFF, edge: 0x4FA48C, accent: 0x0A6B5D, on: 0xFFFFFF),
        make("blue", "청사진", dark: true, [0x1D4F94, 0x133768], .grid(0.09, 0.22), ink: 0xFFFFFF, sub: 0xBCD2F2, card: 0x1B478A, edge: 0xA9C8F7, accent: 0xFFD45E, on: 0x33260A),
        make("star", "밤하늘", dark: true, [0x141233, 0x3A2263, 0x7A3A78], .stars, ink: 0xFFFFFF, sub: 0xCFC3EA, card: 0x2C2156, edge: 0xA58CE0, accent: 0xFFC6E6, on: 0x3D1038),
        make("topo", "등고선", dark: true, [0x1B5447, 0x103A32], .contours, ink: 0xF3FBF7, sub: 0xB2D3C8, card: 0x1F5E50, edge: 0x8FD0BB, accent: 0xFFD58A, on: 0x3A2600),
        make("mine", "내 사진", dark: true, [0x40504C, 0x1F2927], .photo, ink: 0xFFFFFF, sub: 0xDFE4E2, card: 0x1F2625, edge: 0xC9D1CE, accent: 0xFFFFFF, on: 0x141A18),
    ]

    static func named(_ id: String) -> Skin { all.first { $0.id == id } ?? all[0] }

    /// 이름과 숫자에 쓰는 글꼴.
    func font(_ size: CGFloat, _ weight: UIFont.Weight) -> UIFont {
        if serif, weight.rawValue >= UIFont.Weight.semibold.rawValue, let own = UIFont(name: "NanumMyeongjoBold", size: size) { return own }
        return .systemFont(ofSize: size, weight: weight)
    }

    /// 이어 붙일 수 있는 무늬 한 장.
    func tile(_ traits: UITraitCollection) -> UIImage? {
        let side: CGFloat
        switch pattern {
        case .none, .photo, .gallery: return nil
        case .space: side = 460
        case .celadon: side = 270
        case .dots: side = 32
        case .grid: side = 120
        case .rings: side = 96
        case .cork: side = 240
        case .stars: side = 300
        case .contours: side = 320
        }
        var seed = 77
        func random() -> CGFloat { seed = seed * 16_807 % 2_147_483_647; return CGFloat(seed) / 2_147_483_647 }
        let color = line.resolvedColor(with: traits)
        return UIGraphicsImageRenderer(size: CGSize(width: side, height: side)).image { context in
            let g = context.cgContext
            switch pattern {
            case .none, .photo, .gallery: break
            case .space:
                for i in 0..<420 {
                    let near = i % 7 == 0, s = near ? 0.35 + pow(random(), 5) * 0.8 : 0.25 + pow(random(), 5) * 0.45, t = random()
                    let tone = t < 0.18 ? UIColor(hex: 0xFFDEBE) : t < 0.4 ? UIColor(hex: 0xBED4FF) : UIColor(hex: 0xEEF2FF)
                    tone.withAlphaComponent((near ? 0.85 : 0.5) * (0.25 + random() * 0.75)).setFill()
                    g.fillEllipse(in: CGRect(x: 2 + random() * (side - 4) - s, y: 2 + random() * (side - 4) - s, width: s * 2, height: s * 2))
                }
            case .celadon:
                // 빙렬: 유약에 생기는 가는 금. 끝과 끝이 이어지게 그린다.
                let n = 10, step = side / CGFloat(n)
                let knots = (0..<n * n).map { _ in CGPoint(x: random() * 0.9, y: random() * 0.9) }
                func knot(_ i: Int, _ j: Int) -> CGPoint {
                    let k = knots[((j % n + n) % n) * n + (i % n + n) % n]
                    return CGPoint(x: (CGFloat(i) - 0.45 + k.x) * step, y: (CGFloat(j) - 0.45 + k.y) * step)
                }
                let bends = (0..<n * n * 2).map { _ in (random(), (random() - 0.5) * 12) }
                for (tint, off, width) in [(UIColor.white.withAlphaComponent(0.2), CGFloat(0.7), CGFloat(0.7)), (UIColor(hex: 0x265042).withAlphaComponent(0.13), 0, 0.6)] {
                    tint.setStroke()
                    g.setLineWidth(width)
                    for j in -1...n {
                        for i in -1...n {
                            let a = knot(i, j)
                            for (way, b) in [knot(i + 1, j), knot(i, j + 1)].enumerated() {
                                let (chance, bend) = bends[(((j % n + n) % n) * n + (i % n + n) % n) * 2 + way]
                                guard chance < 0.8 else { continue }
                                g.move(to: CGPoint(x: a.x + off, y: a.y + off))
                                g.addQuadCurve(to: CGPoint(x: b.x + off, y: b.y + off), control: CGPoint(x: (a.x + b.x) / 2 + bend, y: (a.y + b.y) / 2 - bend))
                            }
                        }
                    }
                    g.strokePath()
                }
            case .dots:
                color.setFill()
                g.fill(CGRect(x: 0, y: 0, width: 2, height: 2))
            case .grid(let thin, let thick):
                for i in 0..<5 {
                    color.withAlphaComponent(i == 0 ? thick : thin).setFill()
                    let at = CGFloat(i) * 24, w: CGFloat = i == 0 ? 1.6 : 1
                    g.fill(CGRect(x: at, y: 0, width: w, height: side))
                    g.fill(CGRect(x: 0, y: at, width: side, height: w))
                }
            case .rings:
                color.withAlphaComponent(0.55).setStroke()
                g.setLineWidth(2)
                for c in [CGFloat(24), 72] { g.strokeEllipse(in: CGRect(x: c - 13, y: c - 13, width: 26, height: 26)) }
            case .cork:
                let bits = [UIColor(hex: 0xA8743F).withAlphaComponent(0.33), UIColor(hex: 0xE9C79A).withAlphaComponent(0.4), UIColor(hex: 0x8A5A2C).withAlphaComponent(0.27)]
                for i in 0..<900 {
                    bits[i % 3].setFill()
                    let s = 1 + random() * 3.4
                    g.saveGState()
                    g.translateBy(x: random() * side, y: random() * side)
                    g.rotate(by: random() * 3)
                    g.fillEllipse(in: CGRect(x: -s, y: -s * 0.6, width: s * 2, height: s * 1.2))
                    g.restoreGState()
                }
            case .stars:
                for _ in 0..<110 {
                    let s = 0.4 + random() * random() * 1.7
                    UIColor(red: 1, green: 0.9 + random() * 0.1, blue: 0.85 + random() * 0.15, alpha: 0.35 + random() * 0.65).setFill()
                    g.fillEllipse(in: CGRect(x: 4 + random() * (side - 8) - s, y: 4 + random() * (side - 8) - s, width: s * 2, height: s * 2))
                }
            case .contours:
                color.withAlphaComponent(0.13).setStroke()
                g.setLineWidth(1.2)
                for (cx, cy, k) in [(CGFloat(90), CGFloat(100), CGFloat(1)), (240, 230, 0.8)] {
                    for ring in 1..<7 {
                        for i in 0...60 {
                            let t = CGFloat(i) / 60 * .pi * 2
                            let w = CGFloat(ring) * 13 * k * (1 + 0.16 * sin(t * 3 + cx) + 0.1 * cos(t * 2 + CGFloat(ring) * 0.3))
                            let p = CGPoint(x: cx + cos(t) * w, y: cy + sin(t) * w * 0.8)
                            if i == 0 { g.move(to: p) } else { g.addLine(to: p) }
                        }
                        g.strokePath()
                    }
                }
            }
        }
    }
}

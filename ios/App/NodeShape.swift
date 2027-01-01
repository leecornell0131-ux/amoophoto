import UIKit

/// 지도에 놓이는 칸의 생김새. 배경 스킨과 따로 고른다.
enum NodeShape: String, CaseIterable, Identifiable {
    case orb, jade, frame, clay, line, glass, film, pop, file

    var id: String { rawValue }
    var name: String {
        switch self {
        case .orb: "별"
        case .jade: "도자기"
        case .frame: "액자"
        case .clay: "클레이"
        case .line: "또렷한 선"
        case .glass: "유리"
        case .film: "인화지"
        case .pop: "팝"
        case .file: "서류철"
        }
    }
    /// 카드 폭을 100으로 봤을 때의 모서리와 안쪽 여백.
    var radius: CGFloat {
        switch self {
        case .orb: 18
        case .jade: 23
        case .frame: 1
        case .clay: 20
        case .line: 13
        case .glass: 17
        case .film: 2
        case .pop, .file: 7
        }
    }
    var pad: CGFloat {
        switch self {
        case .orb: 0
        case .jade: 8.4
        case .frame: 9
        case .clay: 7.5
        case .line: 5.5
        case .glass, .pop: 6
        case .film, .file: 6.5
        }
    }
    /// 이름이 칸 밖, 바로 아래에 온다.
    var bare: Bool { self == .orb || self == .frame }
    /// 사진 자리의 크기. 별은 둘레에 다른 별이 놓일 틈을 남긴다.
    var face: CGFloat { self == .orb ? 0.6 : 1 }
    /// 가운데로 갔을 때의 폭. 화면 폭을 1로 본다.
    var hub: Double { self == .orb ? 0.255 : 0.3155 }

    /// 칸 바탕에 색이 있어서 붉은 글씨가 묻히는 모양.
    var tinted: Bool { self == .clay || self == .file }

    /// 칸 하나의 색. 글씨가 늘 읽히도록 밝기는 고정하고 색만 대표 사진에서 가져온다.
    struct Tone {
        var fill: UIColor, ink: UIColor, sub: UIColor, edge: UIColor
        var dark: Bool, hue: CGFloat
    }

    func tone(_ edge: UIColor, _ skin: Skin, _ traits: UITraitCollection) -> Tone {
        let edge = edge.resolvedColor(with: traits), card = skin.card.resolvedColor(with: traits)
        let dark = Self.hsl(card).l < 0.45
        let own = Self.hsl(edge), h = own.s < 0.1 ? Self.hsl(skin.edge.resolvedColor(with: traits)).h : own.h
        var tone = Tone(fill: card, ink: skin.ink.resolvedColor(with: traits), sub: skin.sub.resolvedColor(with: traits), edge: edge, dark: dark, hue: h)
        switch self {
        case .line, .pop, .orb, .frame: break
        case .jade:
            tone.dark = false
            tone.fill = UIColor(hex: 0xC6DDD0)
            tone.ink = UIColor(hex: 0x12302A)
            tone.sub = UIColor(hex: 0x2F5348)
        case .clay:
            tone.fill = dark ? Self.color(h, 0.36, 0.37) : Self.color(h, 0.68, 0.86)
            tone.ink = dark ? .white : Self.color(h, 0.5, 0.15)
            tone.sub = dark ? Self.color(h, 0.45, 0.87) : Self.color(h, 0.32, 0.33)
        case .file:
            tone.fill = dark ? Self.color(h, 0.4, 0.33) : Self.color(h, 0.6, 0.8)
            tone.ink = dark ? .white : Self.color(h, 0.5, 0.14)
            tone.sub = dark ? Self.color(h, 0.4, 0.86) : Self.color(h, 0.35, 0.29)
        case .glass:
            if dark { tone.ink = .white }
            tone.sub = dark ? UIColor.white.withAlphaComponent(0.82) : Self.color(h, 0.25, 0.3)
        case .film:
            tone.dark = false
            tone.fill = UIColor(hex: 0xFFFDF8)
            tone.ink = UIColor(hex: 0x26211D)
            tone.sub = UIColor(hex: 0x6B635C)
        }
        return tone
    }

    /// 칸 바탕을 그린다. `u`는 카드 폭의 100분의 1.
    func draw(_ g: CGContext, _ rect: CGRect, _ radius: CGFloat, _ tone: Tone, _ u: CGFloat) {
        func path(_ inset: CGFloat = 0) -> UIBezierPath { UIBezierPath(roundedRect: rect.insetBy(dx: inset, dy: inset), cornerRadius: max(0, radius - inset)) }
        func fill(_ path: UIBezierPath, _ color: UIColor, _ shadow: UIColor, _ blur: CGFloat, _ dx: CGFloat, _ dy: CGFloat) {
            g.saveGState()
            g.setShadow(offset: CGSize(width: dx * u, height: dy * u), blur: blur * u, color: shadow.cgColor)
            color.setFill()
            path.fill()
            g.restoreGState()
        }
        func stroke(_ path: UIBezierPath, _ color: UIColor, _ width: CGFloat) {
            path.lineWidth = width * u
            color.setStroke()
            path.stroke()
        }
        /// 칸 안쪽 가장자리에 드리우는 빛이나 그늘. 찰흙이 도톰해 보이게 한다.
        func inner(_ color: UIColor, _ blur: CGFloat, _ dx: CGFloat, _ dy: CGFloat) {
            g.saveGState()
            path().addClip()
            let hole = UIBezierPath(rect: rect.insetBy(dx: -rect.width, dy: -rect.height))
            hole.append(path())
            hole.usesEvenOddFillRule = true
            g.setShadow(offset: CGSize(width: dx * u, height: dy * u), blur: blur * u, color: color.cgColor)
            UIColor.black.setFill()
            hole.fill()
            g.restoreGState()
        }
        let h = tone.hue, white = UIColor.white, black = UIColor.black
        switch self {
        case .orb:
            fill(path(), tone.dark ? UIColor(hex: 0x0D111B) : tone.fill, black.withAlphaComponent(0.5), 10, 0, 3)
            stroke(path(0.5 * u), tone.edge.withAlphaComponent(0.7), 1)
        case .frame:
            fill(path(), white, UIColor(hex: 0x1E1E26).withAlphaComponent(0.3), 12, 3, 7)
            stroke(path(0.9 * u), UIColor(hex: 0x161616), 1.8)
        case .jade:
            fill(path(), UIColor(hex: 0x9FC1B0), UIColor(hex: 0x14382C).withAlphaComponent(0.5), 11, 0, 6)
            g.saveGState()
            path().addClip()
            Skin.linear(g, [(0, UIColor(hex: 0xE3F0E7)), (0.35, UIColor(hex: 0xC6DDD0)), (1, UIColor(hex: 0x94B9A7))], rect.origin, CGPoint(x: rect.midX, y: rect.maxY))
            g.restoreGState()
            // 위는 빛, 아래는 유약이 고인 짙은 색.
            inner(UIColor(hex: 0x32604E).withAlphaComponent(0.55), 5, -1.5, -3)
            inner(white.withAlphaComponent(0.95), 3.5, 1.4, 1.8)
            let glint = UIBezierPath(arcCenter: CGPoint(x: rect.minX + radius, y: rect.minY + radius), radius: max(1, radius - 3 * u), startAngle: .pi * 1.08, endAngle: .pi * 1.42, clockwise: true)
            glint.lineCapStyle = .round
            stroke(glint, white.withAlphaComponent(0.95), 1.5)
        case .clay:
            fill(path(), tone.fill, tone.dark ? black.withAlphaComponent(0.55) : Self.color(h, 0.45, 0.28, 0.42), 9, 3, 5)
            inner(tone.dark ? Self.color(h, 0.5, 0.12, 0.75) : Self.color(h, 0.55, 0.5, 0.55), 7, -3.2, -4)
            inner(tone.dark ? Self.color(h, 0.6, 0.75, 0.55) : white.withAlphaComponent(0.9), 5, 2.6, 3)
        case .line:
            fill(path(), tone.fill, black.withAlphaComponent(0.18), 7, 0, 2.5)
            stroke(path(1.1 * u), tone.edge, 2.2)
        case .glass:
            fill(path(), tone.dark ? UIColor(hex: 0x101A22) : white, black.withAlphaComponent(0.22), 9, 0, 3)
            g.saveGState()
            g.setBlendMode(.destinationOut)
            black.withAlphaComponent(tone.dark ? 0.24 : 0.2).setFill()
            path().fill()
            g.restoreGState()
            g.saveGState()
            path().addClip()
            let light = [white.withAlphaComponent(tone.dark ? 0.32 : 0.72), white.withAlphaComponent(0.04), white.withAlphaComponent(tone.dark ? 0.15 : 0.4)]
            if let wash = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: light.map(\.cgColor) as CFArray, locations: [0, 0.45, 1]) {
                g.drawLinearGradient(wash, start: rect.origin, end: CGPoint(x: rect.maxX, y: rect.maxY), options: [])
            }
            g.restoreGState()
            stroke(path(0.65 * u), tone.dark ? white.withAlphaComponent(0.66) : tone.edge, 1.3)
        case .film:
            fill(path(), tone.fill, black.withAlphaComponent(0.32), 7, 0.6, 3)
            stroke(path(0.3 * u), black.withAlphaComponent(0.12), 0.6)
            g.saveGState()
            g.translateBy(x: rect.midX, y: rect.minY)
            g.rotate(by: -0.05)
            tone.edge.withAlphaComponent(0.82).setFill()
            g.fill(CGRect(x: -13 * u, y: -4 * u, width: 26 * u, height: 8 * u))
            g.restoreGState()
        case .pop:
            let under = path()
            under.apply(CGAffineTransform(translationX: 4 * u, y: 4.5 * u))
            tone.edge.setFill()
            under.fill()
            stroke(under, tone.ink, 1)
            tone.fill.setFill()
            path().fill()
            stroke(path(1.2 * u), tone.ink, 2.4)
        case .file:
            let tab = 5.5 * u, w = rect.width * 0.46, x = rect.minX, y = rect.minY, p = UIBezierPath()
            p.move(to: CGPoint(x: x, y: rect.maxY - radius))
            p.addLine(to: CGPoint(x: x, y: y - tab + 4 * u))
            p.addQuadCurve(to: CGPoint(x: x + 4 * u, y: y - tab), controlPoint: CGPoint(x: x, y: y - tab))
            p.addLine(to: CGPoint(x: x + w - 5 * u, y: y - tab))
            p.addQuadCurve(to: CGPoint(x: x + w + 2 * u, y: y), controlPoint: CGPoint(x: x + w - u, y: y - tab))
            p.addLine(to: CGPoint(x: rect.maxX - radius, y: y))
            p.addQuadCurve(to: CGPoint(x: rect.maxX, y: y + radius), controlPoint: CGPoint(x: rect.maxX, y: y))
            p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - radius))
            p.addQuadCurve(to: CGPoint(x: rect.maxX - radius, y: rect.maxY), controlPoint: CGPoint(x: rect.maxX, y: rect.maxY))
            p.addLine(to: CGPoint(x: x + radius, y: rect.maxY))
            p.addQuadCurve(to: CGPoint(x: x, y: rect.maxY - radius), controlPoint: CGPoint(x: x, y: rect.maxY))
            p.close()
            fill(p, tone.fill, black.withAlphaComponent(0.28), 7, 0, 3)
            stroke(p, tone.dark ? Self.color(h, 0.4, 0.55) : Self.color(h, 0.45, 0.52), 1.1)
            white.withAlphaComponent(tone.dark ? 0.14 : 0.52).setFill()
            g.fill(CGRect(x: x + radius, y: y + 0.9 * u, width: rect.width - radius * 2, height: 1.2 * u))
        }
    }

    private static func hsl(_ color: UIColor) -> (h: CGFloat, s: CGFloat, l: CGFloat) {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        color.getRed(&r, green: &g, blue: &b, alpha: &a)
        let top = max(r, g, b), low = min(r, g, b), d = top - low, l = (top + low) / 2
        guard d > 0.001 else { return (160 / 360, 0, l) }
        let h = top == r ? (g - b) / d : top == g ? (b - r) / d + 2 : (r - g) / d + 4
        return ((h / 6 + 1).truncatingRemainder(dividingBy: 1), d / max(0.001, 1 - abs(2 * l - 1)), l)
    }

    private static func color(_ h: CGFloat, _ s: CGFloat, _ l: CGFloat, _ a: CGFloat = 1) -> UIColor {
        let v = l + s * min(l, 1 - l)
        return UIColor(hue: h, saturation: v == 0 ? 0 : 2 * (1 - l / v), brightness: v, alpha: a)
    }
}

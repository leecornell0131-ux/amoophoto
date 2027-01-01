import SwiftUI
import TidyKit
import UIKit

/// 가운데 카드에 적는 것.
struct HubInfo: Equatable {
    struct Line: Equatable { var label: String; var count: String; var size: String }
    var title: String
    var big: String?
    var lines: [Line] = []
    var fan: [PhotoID] = []
    var videos: Set<PhotoID> = []
    var button: String?
    /// 맨 아랫줄. 폰과 아이클라우드의 용량.
    var foot: String?
}

/// 지도 조각을 그림으로 만든다. 움직일 때는 이미 그린 그림을 옮기고 키우기만 해서 손을 바로 따라온다.
@MainActor
struct MapArt {
    let thumbs: Thumbs
    let traits: UITraitCollection
    let screenScale: CGFloat
    let skin: Skin
    let shape: NodeShape

    /// 카드 그림의 크기. 카드 자리의 폭을 100으로 본다.
    static let cardSize = CGSize(width: 144, height: 164)
    var hubSize: CGSize { shape == .orb ? CGSize(width: 380, height: 380) : CGSize(width: 210, height: 276) }

    private func paint(_ size: CGSize, zoom: CGFloat, _ draw: (CGContext) -> Void) -> CGImage? {
        let format = UIGraphicsImageRendererFormat()
        format.scale = screenScale * zoom
        format.opaque = false
        format.preferredRange = .standard
        var image: UIImage?
        traits.performAsCurrent {
            image = UIGraphicsImageRenderer(size: size, format: format).image { draw($0.cgContext) }
        }
        return image?.cgImage
    }

    // MARK: 닫힌 폴더

    func card(_ node: MapNode, badges shows: Bool = true, uses: (PhotoID) -> Void) -> CGImage? {
        paint(Self.cardSize, zoom: 1.7) { g in
            let z = 80 * CGFloat(node.size), pad = shape.pad, label: CGFloat = 34, cx = Self.cardSize.width / 2
            let panel = CGRect(x: cx - z / 2 - pad, y: (Self.cardSize.height - z - label - pad * 2) / 2, width: z + pad * 2, height: z + label + pad * 2)
            let face = CGRect(x: cx - z / 2, y: panel.minY + pad, width: z, height: z), corner = shape.radius, r = max(0.8, corner - pad * 0.7)
            if shape.bare { return bare(g, node, face, badges: shows, uses) }
            let edge = node.warns ? skin.red : node.kind == .loose ? skin.sub : node.cover.flatMap(thumbs.tint) ?? skin.edge

            let tone = shape.tone(edge, skin, traits)
            if !node.kids.isEmpty {
                // 안에 폴더가 더 있으면 뒤에 한 장 겹쳐 보인다.
                let behind = CGRect(x: panel.minX + panel.width * 0.08, y: panel.minY - (shape == .file ? 8 : 5), width: panel.width * 0.84, height: panel.height * 0.5)
                switch shape {
                case .clay:
                    g.saveGState()
                    g.setAlpha(0.8)
                    g.beginTransparencyLayer(auxiliaryInfo: nil)
                    shape.draw(g, behind, corner * 0.8, tone, 1)
                    g.endTransparencyLayer()
                    g.restoreGState()
                case .film, .file: plate(g, behind, corner, UIColor(hex: 0xFFFDF8))
                default: plate(g, behind, corner, edge)
                }
            }
            shape.draw(g, panel, corner, tone, 1)

            if node.kind == .loose, !node.photos.isEmpty {
                let picks = Self.distinct(node.photos, 3)
                for (i, (q, d)) in [(CGFloat(-0.2), CGFloat(-0.05)), (0.17, 0.02), (-0.02, 0.05)].enumerated() {
                    let id = picks.indices.contains(i) ? picks[i] : picks[0], e = z * 0.68
                    g.saveGState()
                    g.translateBy(x: cx + q * z * 0.72, y: face.midY + d * z)
                    g.rotate(by: q * 1.1)
                    let at = CGRect(x: -e / 2, y: -e / 2, width: e, height: e)
                    plate(g, at.insetBy(dx: -2, dy: -2), 3, .white)
                    photo(g, id, at, 0, .card, uses)
                    g.restoreGState()
                }
            } else {
                if let cover = node.cover { photo(g, cover, face, r, .card, uses) } else {
                    skin.fill.setFill()
                    UIBezierPath(roundedRect: face, cornerRadius: r).fill()
                    let dash = UIBezierPath(roundedRect: face.insetBy(dx: 4, dy: 4), cornerRadius: r - 3)
                    dash.setLineDash([5, 5], count: 2, phase: 0)
                    dash.lineWidth = 1.6
                    skin.sub.setStroke()
                    dash.stroke()
                }
                if shows { badges(g, node, face, uses) }
                if case .single = node.kind { play(g, CGPoint(x: cx, y: face.midY), z * 0.15) }
            }
            if let tag = node.tag { pill(g, tag, 10.5, CGPoint(x: cx, y: panel.minY), tone) }
            text(node.name, 12.3, .bold, node.warns && !shape.tinted ? skin.red : tone.ink, CGPoint(x: cx, y: face.maxY + 3), width: z + pad)
            text(node.caption ?? node.bytes.map(Say.size) ?? Say.count(node.photos.count), 10.8, .medium, tone.sub, CGPoint(x: cx, y: face.maxY + 18), width: z + pad)
        }
    }

    /// 이름이 밖에 놓이는 칸. 별은 빛나는 둥근 사진이고, 액자는 흰 여백을 둔 검은 틀이다.
    private func bare(_ g: CGContext, _ node: MapNode, _ face: CGRect, badges shows: Bool, _ uses: (PhotoID) -> Void) {
        let round = shape == .orb, z = face.width * shape.face * (round && node.kind == .loose ? 0.82 : 1)
        let at = CGRect(x: face.midX - z / 2, y: face.midY - z / 2, width: z, height: z)
        let edge = node.cover.flatMap(thumbs.tint) ?? skin.edge
        let ink = node.warns ? skin.red : skin.ink
        var low = at.maxY + 6
        if round {
            orb(g, node.cover, at, edge, uses)
            // 별이 많아도 이름이 읽히게 아래를 눌러 둔다.
            g.saveGState()
            g.translateBy(x: at.midX, y: low + 15)
            g.scaleBy(x: 1, y: 0.42)
            let dark = skin.back[0].resolvedColor(with: traits)
            Skin.radial(g, [(0, dark.withAlphaComponent(0.92)), (0.5, dark.withAlphaComponent(0.62)), (1, dark.withAlphaComponent(0))], .zero, 0, .zero, 50)
            g.restoreGState()
        } else {
            framed(g, node.cover, at.insetBy(dx: -shape.pad * 0.55, dy: -shape.pad * 0.55), 1, uses)
            low = at.maxY + shape.pad * 0.55 + 5
        }
        if shows { badges(g, node, at, uses) }
        if case .single = node.kind { play(g, CGPoint(x: at.midX, y: at.midY), z * 0.15) }
        if let tag = node.tag { pill(g, tag, 10.5, CGPoint(x: at.midX, y: at.minY - (round ? 1 : 5)), shape.tone(edge, skin, traits)) }
        let note = node.caption ?? node.bytes.map(Say.size) ?? Say.count(node.photos.count)
        text(node.name, 12.3, .bold, ink, CGPoint(x: at.midX, y: low), width: 96)
        text(note, 10.8, .medium, skin.sub, CGPoint(x: at.midX, y: low + 15), width: 96)
    }

    /// 빛나는 둥근 사진.
    private func orb(_ g: CGContext, _ id: PhotoID?, _ at: CGRect, _ edge: UIColor, _ uses: (PhotoID) -> Void) {
        let c = CGPoint(x: at.midX, y: at.midY), r = at.width / 2
        g.saveGState()
        g.setBlendMode(.plusLighter)
        Skin.radial(g, [(0, edge.withAlphaComponent(0.5)), (0.4, edge.withAlphaComponent(0.42)), (0.7, edge.withAlphaComponent(0.1)), (1, edge.withAlphaComponent(0))], c, 0, c, r * 2.1)
        g.restoreGState()
        if let id { photo(g, id, at, r, .card, uses) } else {
            skin.card.setFill()
            g.fillEllipse(in: at)
        }
        g.saveGState()
        g.setLineWidth(max(1, r * 0.05))
        g.addEllipse(in: at.insetBy(dx: -0.4, dy: -0.4))
        g.replacePathWithStrokedPath()
        g.clip()
        Skin.linear(g, [(0, UIColor.white.withAlphaComponent(0.95)), (0.45, edge.withAlphaComponent(0.5)), (1, edge)], at.origin, CGPoint(x: at.maxX, y: at.maxY))
        g.restoreGState()
    }

    /// 검은 틀, 흰 여백, 사진.
    private func framed(_ g: CGContext, _ id: PhotoID?, _ rect: CGRect, _ u: CGFloat, _ uses: (PhotoID) -> Void) {
        for (blur, x, y) in [(CGFloat(13), CGFloat(4), CGFloat(8)), (3.5, 1, 2)] {
            g.saveGState()
            g.setShadow(offset: CGSize(width: x * u, height: y * u), blur: blur * u, color: UIColor(hex: 0x1E1E26).withAlphaComponent(0.3).cgColor)
            UIColor(hex: 0x111111).setFill()
            g.fill(rect)
            g.restoreGState()
        }
        g.saveGState()
        g.clip(to: rect)
        Skin.linear(g, [(0, UIColor(hex: 0x3A3A3C)), (0.3, UIColor(hex: 0x151516)), (1, UIColor(hex: 0x050505))], rect.origin, CGPoint(x: rect.maxX, y: rect.maxY))
        g.restoreGState()
        let mat = rect.insetBy(dx: 2.2 * u, dy: 2.2 * u), own = mat.insetBy(dx: rect.width * 0.09, dy: rect.width * 0.09)
        UIColor(hex: 0xFDFDFC).setFill()
        g.fill(mat)
        Skin.linearBand(g, CGRect(x: mat.minX, y: mat.minY, width: mat.width, height: 4 * u))
        UIColor(hex: 0xC9C9C4).setFill()
        g.fill(own.insetBy(dx: -0.6 * u, dy: -0.6 * u))
        if let id { photo(g, id, own, 0, .card, uses) } else {
            skin.fill.setFill()
            g.fill(own)
        }
    }

    /// 카드 위쪽 가장자리에 걸치는 D+ 표시.
    private func pill(_ g: CGContext, _ words: String, _ size: CGFloat, _ at: CGPoint, _ tone: NodeShape.Tone) {
        let line = attributed(words, size, .heavy, skin.onAccent), w = line.size().width + size * 1.1, h = size * 1.65
        let box = CGRect(x: at.x - w / 2, y: at.y - h / 2, width: w, height: h)
        g.saveGState()
        g.setShadow(offset: CGSize(width: 0, height: size * 0.12), blur: size * 0.35, color: UIColor.black.withAlphaComponent(0.28).cgColor)
        skin.accent.setFill()
        UIBezierPath(roundedRect: box, cornerRadius: h / 2).fill()
        g.restoreGState()
        line.draw(at: CGPoint(x: box.minX + size * 0.55, y: box.midY - line.size().height / 2))
    }

    static func inner(_ node: MapNode) -> [MapNode] {
        node.kids.filter { kid in
            if case .single = kid.kind { return false }
            if case .rest = kid.kind { return false }
            return kid.cover != nil
        }
    }

    /// 안에 든 폴더를 작은 사진으로 미리 보여준다.
    private func badges(_ g: CGContext, _ node: MapNode, _ face: CGRect, _ uses: (PhotoID) -> Void) {
        let inner = Self.inner(node)
        guard !inner.isEmpty else { return }
        let e = face.width * 0.27, shown = min(3, inner.count), bend = shape == .orb ? e / 2 : shape == .frame ? 0 : e * 0.3
        for i in 0..<shown {
            let at = CGRect(x: face.maxX - e * 1.12 - CGFloat(shown - 1 - i) * e * 1.1, y: face.maxY - e * 1.12, width: e, height: e)
            plate(g, at.insetBy(dx: -1.6, dy: -1.6), bend + (shape == .frame ? 0 : 1.6), skin.card)
            if i == 2, inner.count > 3 {
                skin.accent.setFill()
                UIBezierPath(roundedRect: at, cornerRadius: bend).fill()
                text("+\(inner.count - 2)", e * 0.46, .bold, skin.onAccent, CGPoint(x: at.midX, y: at.midY - e * 0.28), width: e)
            } else if let cover = inner[i].cover {
                photo(g, cover, at, bend, .tile, uses)
            }
        }
    }

    // MARK: 가운데

    func hub(_ node: MapNode, _ info: HubInfo?, uses: (PhotoID) -> Void) -> CGImage? {
        paint(hubSize, zoom: shape == .orb ? 1.2 : 1.35) { g in
            g.translateBy(x: hubSize.width / 2, y: hubSize.height / 2)
            if let info {
                switch shape {
                case .orb: eclipse(g, info, uses)
                case .jade: platter(g, info, uses)
                case .frame: caption(g, info, uses)
                default: root(g, info, uses)
                }
            } else if shape.bare {
                let round = shape == .orb, at = CGRect(x: -50, y: -66, width: 100, height: 100)
                let edge = node.cover.flatMap(thumbs.tint) ?? skin.edge
                if round { orb(g, node.cover, at, edge, uses) } else { framed(g, node.cover, at.insetBy(dx: -8, dy: -8), 1.35, uses) }
                if let tag = node.tag { pill(g, tag, 17, CGPoint(x: 0, y: round ? -68 : -76), shape.tone(edge, skin, traits)) }
                text(node.name, 18, .bold, skin.ink, CGPoint(x: 0, y: round ? 41 : 51), width: 150)
                text(node.bytes.map(Say.size) ?? Say.count(node.photos.count) + "장", 14.5, .medium, skin.sub, CGPoint(x: 0, y: round ? 64 : 74), width: 150)
            } else {
                let tone = shape.tone(node.cover.flatMap(thumbs.tint) ?? skin.edge, skin, traits), corner = shape.radius * 1.5, inside = max(1, corner - 7)
                shape.draw(g, CGRect(x: -62, y: -84, width: 124, height: 168), corner, tone, 1.35)
                let at = CGRect(x: -53, y: -75, width: 106, height: 106)
                if let cover = node.cover { photo(g, cover, at, inside, .card, uses) } else {
                    skin.fill.setFill()
                    UIBezierPath(roundedRect: at, cornerRadius: inside).fill()
                }
                if let tag = node.tag { pill(g, tag, 17, CGPoint(x: 0, y: -84), tone) }
                text(node.name, 18, .bold, tone.ink, CGPoint(x: 0, y: 36), width: 112)
                text(node.bytes.map(Say.size) ?? Say.count(node.photos.count) + "장", 14.5, .medium, tone.sub, CGPoint(x: 0, y: 59), width: 112)
            }
        }
    }

    /// 가운데 글. 크게 쓸 숫자와 그 아래 줄들.
    private func summary(_ info: HubInfo) -> (big: String, lines: [String]) {
        let lines = info.lines.map { [$0.label, $0.count, $0.size].filter { !$0.isEmpty }.joined(separator: " ") }, foot = info.foot.map { [$0] } ?? []
        if let big = info.big { return (big, lines + foot) }
        return (info.lines.first?.count ?? "", (info.lines.dropFirst().isEmpty ? [info.lines.first?.label ?? ""] : lines) + foot)
    }

    /// 우주의 가운데. 개기일식의 검은 원 안에 숫자가 있고, 가장자리에 최근 사진이 걸린다.
    private func eclipse(_ g: CGContext, _ info: HubInfo, _ uses: (PhotoID) -> Void) {
        let r: CGFloat = 74, warm = UIColor(hex: 0xFFEED6)
        g.saveGState()
        g.setBlendMode(.plusLighter)
        Skin.radial(g, [(0, warm.withAlphaComponent(0.62)), (0.1, UIColor(hex: 0xFFDCB4).withAlphaComponent(0.3)), (0.35, UIColor(hex: 0xBEC4E1).withAlphaComponent(0.1)), (1, UIColor(hex: 0x788CC8).withAlphaComponent(0))],
                    .zero, r * 0.94, .zero, r * 2.4)
        var seed = 5
        func random() -> CGFloat { seed = seed * 16_807 % 2_147_483_647; return CGFloat(seed) / 2_147_483_647 }
        for _ in 0..<420 {
            // 코로나의 가는 빛줄기.
            let a = random() * .pi * 2, reach = pow(random(), 2.5) * (0.5 + 0.75 * abs(cos(a - 0.5))), l = r * (0.12 + reach)
            let b = a + (random() + random() + random() + random() - 2) * 0.09, w = 0.01 + random() * 0.035
            func at(_ angle: CGFloat, _ d: CGFloat) -> CGPoint { CGPoint(x: cos(angle) * d, y: sin(angle) * d) }
            UIColor(red: 1, green: 0.89 + random() * 0.08, blue: 0.78 + random() * 0.2, alpha: 0.02 + random() * 0.05).setFill()
            g.move(to: at(a - w, r))
            g.addQuadCurve(to: at(b, r + l), control: at(a, r + l * 0.5))
            g.addLine(to: at(a + w, r))
            g.closePath()
            g.fillPath()
        }
        g.restoreGState()
        let disc = CGRect(x: -r, y: -r, width: r * 2, height: r * 2)
        UIColor(hex: 0x020306).setFill()
        g.fillEllipse(in: disc)
        g.saveGState()
        g.setLineWidth(1.3)
        g.addEllipse(in: disc)
        g.replacePathWithStrokedPath()
        g.clip()
        Skin.linear(g, [(0, UIColor(hex: 0xFFFAF0)), (0.5, UIColor(hex: 0xFFE2BE).withAlphaComponent(0.45)), (1, UIColor(hex: 0xFFF0DC).withAlphaComponent(0.85))], disc.origin, CGPoint(x: r, y: r))
        g.restoreGState()
        // 다이아몬드 반지처럼 한 점이 빛난다.
        let gem = CGPoint(x: -r * 0.707, y: -r * 0.707)
        g.saveGState()
        g.setBlendMode(.plusLighter)
        Skin.radial(g, [(0, .white), (0.08, UIColor(hex: 0xFFF8EB).withAlphaComponent(0.9)), (0.3, UIColor(hex: 0xFFE1B9).withAlphaComponent(0.22)), (1, UIColor(hex: 0xFFDCB4).withAlphaComponent(0))], gem, 0, gem, 36)
        g.restoreGState()
        for (i, id) in info.fan.prefix(3).enumerated() {
            let a = [CGFloat(-0.35), 1.95, 3.3][i], d: CGFloat = 23
            orb(g, id, CGRect(x: cos(a) * r - d / 2, y: sin(a) * r - d / 2, width: d, height: d), thumbs.tint(id) ?? warm, uses)
        }
        // 세 줄이면 제목을 빼고 위로 올려, 맨 아랫줄이 원의 넓은 곳에 오게 한다.
        let (big, lines) = summary(info), tall = lines.count > 2, top: CGFloat = tall ? -64 : lines.count > 1 ? -46 : -37
        if !tall { text(info.title, 14, .medium, skin.sub, CGPoint(x: 0, y: top), width: 110) }
        text(big, 27, .bold, .white, CGPoint(x: 0, y: top + 18), width: 128)
        for (i, line) in lines.enumerated() { text(line, 12, .medium, skin.sub, CGPoint(x: 0, y: top + 54 + CGFloat(i) * 17), width: i == 0 ? 132 : 118) }
    }

    /// 청자의 가운데. 흰 상감 무늬를 두른 접시.
    private func platter(_ g: CGContext, _ info: HubInfo, _ uses: (PhotoID) -> Void) {
        let r: CGFloat = 84
        func ring(_ d: CGFloat) -> CGRect { CGRect(x: -d, y: -d, width: d * 2, height: d * 2) }
        g.saveGState()
        g.setShadow(offset: CGSize(width: 0, height: 9), blur: 17, color: UIColor(hex: 0x14382C).withAlphaComponent(0.55).cgColor)
        UIColor(hex: 0x9FC1B0).setFill()
        g.fillEllipse(in: ring(r - 1))
        g.restoreGState()
        let plates: [(CGFloat, [(CGFloat, UIColor)])] = [
            (r, [(0, UIColor(hex: 0xECF5EF)), (0.4, UIColor(hex: 0xC9DFD3)), (1, UIColor(hex: 0x8FB5A3))]),
            (r - 19, [(0, UIColor(hex: 0x94B8A7)), (0.45, UIColor(hex: 0xB7D3C4)), (1, UIColor(hex: 0xD9E9DF))])]
        for (d, stops) in plates {
            g.saveGState()
            g.addEllipse(in: ring(d))
            g.clip()
            Skin.linear(g, stops, CGPoint(x: -d * 0.7, y: -d * 0.7), CGPoint(x: d * 0.6, y: d * 0.8))
            g.restoreGState()
        }
        Skin.radial(g, [(0, UIColor(hex: 0xD5E6DC)), (0.75, UIColor(hex: 0xC2DACD)), (1, UIColor(hex: 0xB0CEBE).withAlphaComponent(0))], CGPoint(x: -10, y: -14), 8, .zero, r - 21)
        UIColor.white.withAlphaComponent(0.92).setStroke()
        g.setLineWidth(1.1)
        g.strokeEllipse(in: ring(r - 5))
        g.strokeEllipse(in: ring(r - 15.5))
        for i in 0..<48 {
            let a = CGFloat(i) / 48 * .pi * 2, d: CGFloat = i % 4 == 0 ? 1.7 : 1.15
            (i % 4 == 0 ? UIColor(hex: 0x183E32).withAlphaComponent(0.75) : UIColor.white.withAlphaComponent(0.95)).setFill()
            g.fillEllipse(in: CGRect(x: cos(a) * (r - 10.2) - d, y: sin(a) * (r - 10.2) - d, width: d * 2, height: d * 2))
        }
        let (big, lines) = summary(info), tall = lines.count > 2, top: CGFloat = tall ? -47 : info.fan.isEmpty ? -30 : -22
        // 세 줄이면 접시에 사진을 놓을 자리가 없다.
        for (i, id) in (tall ? [] : info.fan.prefix(3)).enumerated() {
            let d: CGFloat = 27, at = CGRect(x: CGFloat(i - 1) * 26 - d / 2, y: -43 + abs(CGFloat(i - 1)) * 5 - d / 2, width: d, height: d)
            plate(g, at.insetBy(dx: -1.8, dy: -1.8), d / 2 + 1.8, UIColor(hex: 0xEAF4ED))
            photo(g, id, at, d / 2, .tile, uses)
        }
        text(big, 25, .bold, skin.ink, CGPoint(x: 0, y: top), width: 118)
        for (i, line) in lines.enumerated() { text(line, 12, .medium, skin.sub, CGPoint(x: 0, y: top + 34 + CGFloat(i) * 17), width: i == 0 ? 122 : 110) }
    }

    /// 전시실의 가운데. 벽에 붙은 작품 설명처럼 글만 둔다.
    private func caption(_ g: CGContext, _ info: HubInfo, _ uses: (PhotoID) -> Void) {
        let left: CGFloat = -64
        UIColor(hex: 0xF7F7F6).setFill()
        g.fill(CGRect(x: -72, y: -66, width: 144, height: 132))
        for (i, id) in info.fan.prefix(3).enumerated() { photo(g, id, CGRect(x: left + CGFloat(i) * 25, y: -58, width: 21, height: 21), 0, .tile, uses) }
        let (big, lines) = summary(info), top: CGFloat = info.fan.isEmpty ? -46 : -32
        text(big, 36, .bold, skin.ink, CGPoint(x: left, y: top), width: 132, align: .left)
        for (i, line) in lines.enumerated() { text(line, 13, .medium, i == 0 ? skin.ink : skin.sub, CGPoint(x: left, y: top + 47 + CGFloat(i) * (lines.count > 2 ? 16 : 19)), width: 132, align: .left) }
    }

    static func hubHeight(_ info: HubInfo) -> CGFloat {
        let foot: CGFloat = info.foot == nil ? 0 : 22
        if info.big != nil { return 116 + foot }
        return 50 + (info.fan.isEmpty ? 0 : 74) + CGFloat(info.lines.count) * (info.lines.count > 1 ? 38 : 22) + (info.button == nil ? 0 : 50) + foot
    }

    private func root(_ g: CGContext, _ info: HubInfo, _ uses: (PhotoID) -> Void) {
        let w: CGFloat = 150, h = Self.hubHeight(info), y = -h / 2
        let tone = shape.tone(shape == .line ? skin.edge : skin.accent, skin, traits)
        shape.draw(g, CGRect(x: -w / 2, y: y, width: w, height: h), shape.radius * 1.4, tone, 1.3)
        if let big = info.big {
            text(info.title, 15, .semibold, tone.sub, CGPoint(x: 0, y: y + 16), width: 130)
            text(big, 35, .heavy, tone.ink, CGPoint(x: 0, y: y + 34), width: 138)
            text(info.lines.first?.count ?? "", 14, .medium, tone.sub, CGPoint(x: 0, y: y + 80), width: 130)
            text(info.foot ?? "", 13, .medium, tone.sub, CGPoint(x: 0, y: y + 101), width: 134)
            return
        }
        var q = y + 14
        if !info.fan.isEmpty {
            for (i, (dx, turn)) in [(CGFloat(-31), CGFloat(-0.15)), (31, 0.14), (0, -0.02)].enumerated() {
                let pick = i == 2 ? 0 : i + 1
                let id = info.fan.indices.contains(pick) ? info.fan[pick] : info.fan[0]
                g.saveGState()
                g.translateBy(x: dx, y: q + 34)
                g.rotate(by: turn)
                let at = CGRect(x: -28, y: -28, width: 56, height: 56)
                plate(g, at.insetBy(dx: -2.5, dy: -2.5), 6, .white)
                photo(g, id, at, 0, .card, uses)
                if info.videos.contains(id) { play(g, .zero, 12) }
                g.restoreGState()
            }
            q += 74
        }
        text(info.title, 18, .bold, tone.ink, CGPoint(x: 0, y: q), width: 134)
        q += 27
        for line in info.lines {
            if info.lines.count > 1 {
                text(line.label, 13, .medium, tone.sub, CGPoint(x: -w / 2 + 14, y: q), width: 60, align: .left)
                text(line.count, 13, .medium, tone.sub, CGPoint(x: -w / 2 + 14, y: q + 15.5), width: 62, align: .left)
                text(line.size, 19, .bold, tone.ink, CGPoint(x: w / 2 - 12, y: q + 5), width: 72, align: .right)
                q += 38
            } else {
                text([line.label, line.count].filter { !$0.isEmpty }.joined(separator: " "), 14, .medium, tone.sub, CGPoint(x: 0, y: q), width: 134)
                q += 22
            }
        }
        if let foot = info.foot { text(foot, 13, .medium, tone.sub, CGPoint(x: 0, y: q), width: 134); q += 22 }
        if let button = info.button {
            let at = CGRect(x: -w / 2 + 13, y: q + 6, width: w - 26, height: 38)
            skin.accent.setFill()
            UIBezierPath(roundedRect: at, cornerRadius: 19).fill()
            text(button, 15, .bold, skin.onAccent, CGPoint(x: 0, y: at.minY + 10), width: at.width - 16)
        }
    }

    /// 펼친 폴더의 이름 줄.
    func heading(_ name: String, _ note: String) -> CGImage? {
        paint(CGSize(width: 360, height: 34), zoom: 1.2) { _ in
            let a = attributed(name, 22, .bold, skin.ink), b = attributed(note, 19, .medium, skin.sub)
            let w = min(a.size().width, 270)
            a.draw(with: CGRect(x: 0, y: 2, width: w, height: 30), options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], context: nil)
            b.draw(at: CGPoint(x: w + 8, y: 4.5))
        }
    }

    // MARK: 나누기 칸과 사진 글씨

    func chipWidth(_ words: String) -> CGFloat { attributed(words, 15, .bold, .black).size().width + 52 }

    /// 둘레 12는 그늘 자리다.
    func chip(_ node: MapNode, _ icon: String, _ words: String) -> CGImage? {
        let w = chipWidth(words)
        return paint(CGSize(width: w + 24, height: 68), zoom: 1.3) { g in
            let tone = shape.tone(node.cover.flatMap(thumbs.tint) ?? skin.edge, skin, traits)
            shape.draw(g, CGRect(x: 12, y: 12, width: w, height: 44), min(22, shape.radius * 1.1), tone, 0.9)
            let config = UIImage.SymbolConfiguration(pointSize: 15, weight: .bold)
            if let image = UIImage(systemName: icon, withConfiguration: config)?.withTintColor(tone.ink, renderingMode: .alwaysOriginal) {
                image.draw(at: CGPoint(x: 12 + 24 - image.size.width / 2, y: 34 - image.size.height / 2))
            }
            attributed(words, 15, .bold, tone.ink).draw(at: CGPoint(x: 12 + 38, y: 25))
        }
    }

    /// 든 사진 장수.
    func count(_ n: Int) -> CGImage? {
        paint(CGSize(width: 64, height: 34), zoom: 1.3) { g in
            let line = attributed(Say.count(n), 16, .heavy, skin.onAccent), w = max(28, line.size().width + 16)
            let box = CGRect(x: 32 - w / 2, y: 3, width: w, height: 28)
            g.setShadow(offset: CGSize(width: 0, height: 1), blur: 3, color: UIColor.black.withAlphaComponent(0.35).cgColor)
            skin.accent.setFill()
            UIBezierPath(roundedRect: box, cornerRadius: 14).fill()
            g.setShadow(offset: .zero, blur: 0, color: nil)
            line.draw(at: CGPoint(x: 32 - line.size().width / 2, y: 17 - line.size().height / 2))
        }
    }

    func note(_ words: String) -> CGImage? {
        paint(CGSize(width: 300, height: 44), zoom: 1.2) { _ in
            text(words, 15, .medium, skin.sub, CGPoint(x: 150, y: 4), width: 296)
        }
    }

    // MARK: 붓

    private func plate(_ g: CGContext, _ rect: CGRect, _ radius: CGFloat, _ color: UIColor) {
        g.saveGState()
        g.setShadow(offset: CGSize(width: 0, height: 2.5), blur: 7, color: UIColor.black.withAlphaComponent(0.2).cgColor)
        color.setFill()
        UIBezierPath(roundedRect: rect, cornerRadius: radius).fill()
        g.restoreGState()
    }

    private func photo(_ g: CGContext, _ id: PhotoID, _ rect: CGRect, _ radius: CGFloat, _ size: Thumbs.Size, _ uses: (PhotoID) -> Void) {
        uses(id)
        g.saveGState()
        if radius > 0 { UIBezierPath(roundedRect: rect, cornerRadius: radius).addClip() } else { g.clip(to: rect) }
        if let image = thumbs.image(id, size) {
            let k = max(rect.width / image.size.width, rect.height / image.size.height)
            let w = image.size.width * k, h = image.size.height * k
            image.draw(in: CGRect(x: rect.midX - w / 2, y: rect.minY - (h - rect.height) * 0.42, width: w, height: h))
        } else {
            skin.fill.setFill()
            g.fill(rect)
        }
        g.restoreGState()
    }

    private func play(_ g: CGContext, _ c: CGPoint, _ r: CGFloat) {
        UIColor.black.withAlphaComponent(0.6).setFill()
        g.fillEllipse(in: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2))
        UIColor.white.setFill()
        g.move(to: CGPoint(x: c.x - r * 0.3, y: c.y - r * 0.48))
        g.addLine(to: CGPoint(x: c.x + r * 0.55, y: c.y))
        g.addLine(to: CGPoint(x: c.x - r * 0.3, y: c.y + r * 0.48))
        g.closePath()
        g.fillPath()
    }

    private func attributed(_ words: String, _ size: CGFloat, _ weight: UIFont.Weight, _ color: UIColor, _ align: NSTextAlignment = .left) -> NSAttributedString {
        let style = NSMutableParagraphStyle()
        style.alignment = align
        style.lineBreakMode = .byTruncatingTail
        return NSAttributedString(string: words, attributes: [.font: skin.font(size, weight), .foregroundColor: color, .paragraphStyle: style])
    }

    /// `at`은 글자의 윗변 가운데(왼쪽 맞춤이면 왼쪽, 오른쪽 맞춤이면 오른쪽)다. 조금 넘치면 줄이고, 그래도 넘치면 자른다.
    private func text(_ words: String, _ size: CGFloat, _ weight: UIFont.Weight, _ color: UIColor, _ at: CGPoint, width: CGFloat, align: NSTextAlignment = .center) {
        guard !words.isEmpty else { return }
        let natural = attributed(words, size, weight, color, align).size().width
        let fit = natural > width ? max(0.78, width / natural * 0.98) : 1
        let x = align == .center ? at.x - width / 2 : align == .left ? at.x : at.x - width
        attributed(words, size * fit, weight, color, align)
            .draw(with: CGRect(x: x, y: at.y + size * (1 - fit) * 0.6, width: width, height: size * 1.35),
                  options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], context: nil)
    }

    /// 몰아 찍은 비슷한 사진이 나란히 나오지 않게 띄엄띄엄 고른다.
    static func distinct(_ ids: [PhotoID], _ count: Int) -> [PhotoID] {
        guard ids.count > count else { return ids }
        let step = max(1, min(7, ids.count / count))
        return (0..<count).map { ids[$0 * step] }
    }
}

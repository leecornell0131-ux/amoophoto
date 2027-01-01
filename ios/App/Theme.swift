import SwiftUI
import UIKit

enum Theme {
    static func pair(_ light: UInt32, _ dark: UInt32) -> UIColor {
        UIColor { UIColor(hex: $0.userInterfaceStyle == .dark ? dark : light) }
    }
    static let page = pair(0xFFFFFF, 0x000000)
    static let map = pair(0xECEFF0, 0x0C0E0E)
    static let dot = pair(0xCDD4D3, 0x282E2C)
    static let card = pair(0xFFFFFF, 0x262B2A)
    static let cardBack = pair(0xFFFFFF, 0x39403E)
    static let ink = pair(0x121615, 0xF3F6F5)
    static let sub = pair(0x66706D, 0x98A29F)
    static let fill = pair(0xDFE4E3, 0x1D2221)
    static let soft = pair(0xEEF1F0, 0x2C3130)
    static let line = pair(0xDFE4E2, 0x2B312F)
    static let edge = pair(0x9FB0AB, 0x5D6D68)
    static let link = pair(0xA9B4B1, 0x56615D)
    static let green = pair(0x0A6B5D, 0x54CDB7)
    static let onGreen = pair(0xFFFFFF, 0x00251F)
    /// 강조색은 고른 스킨을 따른다. 목록, 한 장 보기, 아래에서 올라오는 창까지 한 벌로 보이게 한다.
    nonisolated(unsafe) static var own = (accent: green, on: onGreen)
    static let accent = UIColor { own.accent.resolvedColor(with: $0) }
    static let onAccent = UIColor { own.on.resolvedColor(with: $0) }
    static let red = pair(0xC9302C, 0xFF6B63)
}

extension UIColor {
    convenience init(hex: UInt32) {
        self.init(red: CGFloat((hex >> 16) & 255) / 255, green: CGFloat((hex >> 8) & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: 1)
    }
    var ui: Color { Color(uiColor: self) }
}

enum Say {
    static func count(_ n: Int) -> String { n.formatted(.number.grouping(.automatic)) }

    static func size(_ bytes: Int64) -> String {
        let b = Double(bytes)
        if b >= 1e9 { return String(format: "%.1fGB", b / 1e9) }
        if b >= 1e6 { return String(format: "%.0fMB", b / 1e6) }
        return String(format: "%.0fKB", max(b, 0) / 1e3)
    }

    /// 좁은 자리에 적는 용량. 10GB부터는 소수점을 뺀다.
    static func brief(_ bytes: Int64) -> String { bytes >= 10_000_000_000 ? String(format: "%.0fGB", Double(bytes) / 1e9) : size(bytes) }

    static func day(_ date: Date) -> String { date.formatted(.dateTime.locale(Locale(identifier: "ko_KR")).year().month(.defaultDigits).day()) }

    static func time(_ seconds: TimeInterval) -> String {
        let s = Int(seconds.rounded())
        return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60)
    }
}

/// 화면 전체에서 쓰는 큰 단추.
struct BigButton: ButtonStyle {
    var quiet = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 17, weight: .bold))
            .frame(maxWidth: .infinity, minHeight: 52)
            .background((quiet ? Theme.soft : Theme.accent).ui, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .foregroundStyle((quiet ? Theme.ink : Theme.onAccent).ui)
            .opacity(configuration.isPressed ? 0.75 : 1)
    }
}

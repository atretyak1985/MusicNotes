import CoreText
import SwiftUI
import UIKit

/// Кольори й шрифти застосунку. Кожен колір має світлий і темний варіант.
enum Theme {
    /// Назва застосунку. Задається в одному місці: «Display Name» у налаштуваннях цілі.
    static let appName = Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? "My Notes"

    static let ground = color(0xF1F2F0, 0x15110F)
    static let sheet = color(0xFFFFFF, 0x1F1916)
    static let ink = color(0x211A17, 0xF3ECE6)
    static let muted = color(0x655E59, 0xB3A89F)
    /// Струни у змісті, штилі й ребра.
    static let line = color(0x8C847E, 0x7F736B)
    /// Тонкі струни й риски у вигляді «Екран».
    static let string = color(0xBDB8B3, 0x5E534C)
    static let hairline = color(0xD9D8D4, 0x3A312C)
    static let accent = color(0xB3521F, 0xF2945A)
    static let onAccent = color(0xFFFFFF, 0x2A1206)
    /// Лише для «звірити».
    static let amber = color(0xF7D88A, 0x5C4414)
    static let onAmber = color(0x3A2A05, 0xFFE3A1)
    /// Крапка на кнопці «Ще»: на світлій панелі блідий бурштин губиться.
    static let dot = color(0xE0A21B, 0xFFC94D)
    /// Тюнер: струна строїть.
    static let tuned = color(0x2C7A4B, 0x7ACB97)
    static let control = color(0xFFFFFF, 0x2B2420)
    static let loop = color(0xECEBE8, 0x332A25)

    private static func color(_ light: UInt32, _ dark: UInt32) -> UIColor {
        UIColor { $0.userInterfaceStyle == .dark ? rgb(dark) : rgb(light) }
    }

    private static func rgb(_ hex: UInt32) -> UIColor {
        UIColor(red: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }

    /// Бурштиновий значок першого пункту меню «Ще»; меню фарбує звичайні символи у свій колір, тож це готове зображення.
    static let checkIcon = UIGraphicsImageRenderer(size: CGSize(width: 24, height: 24)).image { context in
        rgb(0xF7D88A).setFill()
        context.cgContext.fillEllipse(in: CGRect(x: 1, y: 1, width: 22, height: 22))
        let mark = NSAttributedString(string: "!", attributes: [.font: UIFont.systemFont(ofSize: 16, weight: .bold), .foregroundColor: rgb(0x3A2A05)])
        mark.draw(at: CGPoint(x: 12 - mark.size().width / 2, y: 12 - mark.size().height / 2))
    }.withRenderingMode(.alwaysOriginal)

    // MARK: Шрифт

    private static let bold = "FiraSansCondensed-Bold", heavy = "FiraSansCondensed-ExtraBold"

    /// Реєструє шрифт зі збірки. Викликати один раз, до першого екрана.
    @MainActor static func install() {
        let urls = [bold, heavy].compactMap { Bundle.main.url(forResource: $0, withExtension: "ttf") }
        CTFontManagerRegisterFontURLs(urls as CFArray, .process, true, nil)
    }

    /// Цифри на аркуші: розмір задає розкладка, а не Dynamic Type.
    static func digits(_ size: CGFloat) -> UIFont { UIFont(name: bold, size: size) ?? .systemFont(ofSize: size, weight: .bold) }

    /// Заголовок, що росте разом із Dynamic Type.
    static func uiTitle(_ size: CGFloat, style: UIFont.TextStyle) -> UIFont {
        UIFontMetrics(forTextStyle: style).scaledFont(for: UIFont(name: heavy, size: size) ?? .systemFont(ofSize: size, weight: .heavy))
    }

    /// «…» з бурштиновою крапкою: є місця, які варто звірити.
    static func moreWithDot(dark: Bool) -> UIImage {
        let traits = UITraitCollection(userInterfaceStyle: dark ? .dark : .light)
        return UIGraphicsImageRenderer(size: CGSize(width: 30, height: 26)).image { context in
            for x in [4.5, 13, 21.5] {
                accent.resolvedColor(with: traits).setFill()
                context.cgContext.fillEllipse(in: CGRect(x: x - 2.2, y: 13 - 2.2, width: 4.4, height: 4.4))
            }
            dot.resolvedColor(with: traits).setFill()
            context.cgContext.fillEllipse(in: CGRect(x: 19, y: 0, width: 10, height: 10))
        }.withRenderingMode(.alwaysOriginal)
    }

    static func playIcon(playing: Bool, dark: Bool) -> UIImage {
        let color = onAccent.resolvedColor(with: UITraitCollection(userInterfaceStyle: dark ? .dark : .light))
        return (UIImage(systemName: playing ? "pause.fill" : "play.fill") ?? UIImage()).withTintColor(color, renderingMode: .alwaysOriginal)
    }

    /// Число як значок для системної панелі.
    static func number(_ value: Int) -> UIImage {
        let text = NSAttributedString(string: "\(value)", attributes: [.font: digits(21)])
        return UIGraphicsImageRenderer(size: text.size()).image { _ in text.draw(at: .zero) }.withRenderingMode(.alwaysTemplate)
    }

    static func title(_ size: CGFloat, relativeTo style: Font.TextStyle = .title2) -> Font { .custom(heavy, size: size, relativeTo: style) }
    static func name(_ size: CGFloat, relativeTo style: Font.TextStyle = .title3) -> Font { .custom(bold, size: size, relativeTo: style) }
}

extension Color {
    static let ground = Color(uiColor: Theme.ground), sheet = Color(uiColor: Theme.sheet), ink = Color(uiColor: Theme.ink)
    static let muted = Color(uiColor: Theme.muted), line = Color(uiColor: Theme.line), hairline = Color(uiColor: Theme.hairline)
    static let rust = Color(uiColor: Theme.accent), onRust = Color(uiColor: Theme.onAccent)
    static let amber = Color(uiColor: Theme.amber), onAmber = Color(uiColor: Theme.onAmber)
    static let tuned = Color(uiColor: Theme.tuned)
    static let control = Color(uiColor: Theme.control), loopFill = Color(uiColor: Theme.loop)
}

/// Кнопка-плашка: у панелі керування, фільтрах змісту й на екрані «Звірити».
struct ChipStyle: ButtonStyle {
    var selected = false
    var outlined = false
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.callout.weight(.semibold))
            .lineLimit(1)
            .padding(.horizontal, 13)
            .frame(minWidth: 44, minHeight: 44)
            .foregroundStyle(selected ? Color.sheet : .ink)
            .background(selected ? Color.ink : outlined ? .loopFill : .control, in: .rect(cornerRadius: 12))
            .overlay {
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(outlined ? Color.rust : selected ? .ink : .hairline, lineWidth: outlined ? 2 : 1)
            }
            .contentShape(.rect)
            .opacity(!isEnabled ? 0.4 : configuration.isPressed ? 0.6 : 1)
    }
}

/// Бурштинова позначка «Звірити 2 місця».
struct CheckBadge: View {
    let count: Int
    var body: some View {
        Text(Plural.check(count))
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Color.onAmber)
            .padding(.horizontal, 7)
            .background(Color.amber, in: .rect(cornerRadius: 6))
            .fixedSize()
    }
}

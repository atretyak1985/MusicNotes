import SwiftUI
import UIKit

/// Тема, вибрана в налаштуваннях. Належить пристрою, а не блокноту, тож в експорт не потрапляє.
enum AppearanceChoice: String, CaseIterable, Identifiable {
    case system, light, dark

    static let key = "appearance"
    var id: Self { self }

    var title: String {
        switch self {
        case .system: "Як у системі"
        case .light: "Світла"
        case .dark: "Темна"
        }
    }

    var style: UIUserInterfaceStyle {
        switch self {
        case .system: .unspecified
        case .light: .light
        case .dark: .dark
        }
    }
}

/// Ставить тему на все вікно, а з ним і на відкриті аркуші, меню та системні екрани.
/// `preferredColorScheme(nil)` тут не годиться: відкритий аркуш не повертається до системної теми.
struct WindowAppearance: UIViewRepresentable {
    let style: UIUserInterfaceStyle

    func makeUIView(context: Context) -> Probe {
        let view = Probe()
        view.isUserInteractionEnabled = false
        view.style = style
        return view
    }

    func updateUIView(_ view: Probe, context: Context) { view.style = style }

    final class Probe: UIView {
        var style = UIUserInterfaceStyle.unspecified { didSet { apply() } }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            apply()
        }

        private func apply() {
            guard let window, window.overrideUserInterfaceStyle != style else { return }
            window.overrideUserInterfaceStyle = style
        }
    }
}

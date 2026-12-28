import SwiftUI
import UIKit

/// Ловить клавіші педалі або клавіатури, коли їх більше ніхто не чекає: текстове поле, відкритий аркуш чи вікно
/// отримують свої клавіші як звичайно. Дотики не перехоплює.
struct KeyCatcher: UIViewRepresentable {
    /// Код клавіші (`UIKeyboardHIDUsage`); `false` — клавіша не наша, хай іде далі.
    let onKey: (Int) -> Bool

    func makeUIView(context: Context) -> Catcher {
        let view = Catcher()
        view.onKey = onKey
        return view
    }

    func updateUIView(_ view: Catcher, context: Context) {
        view.onKey = onKey
        view.acquire(after: 0.1)
    }

    final class Catcher: UIView {
        var onKey: (Int) -> Bool = { _ in false }
        private var observers: [any NSObjectProtocol] = []
        private lazy var watcher = WindowTouches.Watcher()

        init() {
            super.init(frame: .zero)
            isUserInteractionEnabled = false
            focusEffect = nil
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

        deinit { observers.forEach(NotificationCenter.default.removeObserver) }

        override var canBecomeFirstResponder: Bool { true }

        /// Клавіші йдуть до того, хто тримає фокус вводу. Він переходить до інших із кожним текстовим полем, меню чи аркушем,
        /// тож повертаємо його, коли вони закрились, і після дотику до екрана.
        override func didMoveToWindow() {
            super.didMoveToWindow()
            observers.forEach(NotificationCenter.default.removeObserver)
            observers = []
            watcher.view?.removeGestureRecognizer(watcher)
            guard let window else { return }
            let names = [UITextField.textDidEndEditingNotification, UITextView.textDidEndEditingNotification, UIWindow.didBecomeKeyNotification,
                         UIApplication.didBecomeActiveNotification, UIResponder.keyboardDidHideNotification]
            observers = names.map { name in
                NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.acquire(after: 0.2) }
                }
            }
            watcher.action = { [weak self] in self?.acquire(after: 0.6) }
            window.addGestureRecognizer(watcher)
            acquire(after: 0.1)
        }

        func acquire(after delay: TimeInterval) {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                guard let self, let window, window.isKeyWindow, !isFirstResponder, !isCovered, !(UIResponder.current is any UIKeyInput) else { return }
                becomeFirstResponder()
            }
        }

        /// Поверх екрана цього вигляду відкрито інший: аркуш, запит чи повноекранне вікно. Активний пошук у змісті не рахується.
        private var isCovered: Bool {
            var top = window?.rootViewController
            while let next = top?.presentedViewController, !(next is UISearchController), !next.isBeingDismissed { top = next }
            return top.map { !isDescendant(of: $0.view) } ?? true
        }

        override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
            let shortcut: UIKeyModifierFlags = [.command, .control, .alternate]
            let keys = presses.compactMap(\.key).filter { $0.modifierFlags.isDisjoint(with: shortcut) }
            guard !isCovered, keys.contains(where: { onKey($0.keyCode.rawValue) }) else { return super.pressesBegan(presses, with: event) }
        }
    }
}

private extension UIResponder {
    private static weak var found: UIResponder?

    static var current: UIResponder? {
        found = nil
        UIApplication.shared.sendAction(#selector(report), to: nil, from: nil, for: nil)
        return found
    }

    @objc private func report() { UIResponder.found = self }
}

/// Гортає ноти на екран уперед чи назад. Аркуш, який зараз показано, реєструється сам.
@MainActor
final class ScreenTurner {
    weak var view: UIView?

    func turn(forward: Bool) {
        if let sheet = view as? SheetScrollView {
            sheet.turn(forward: forward)
        } else if let scroll = view?.subviews.lazy.compactMap({ $0 as? UIScrollView }).first {
            scroll.turn(forward: forward)
        }
    }
}

extension UIScrollView {
    /// `rows` — рядки в координатах вмісту.
    func turn(forward: Bool, rows: [ClosedRange<CGFloat>] = []) {
        let inset = adjustedContentInset, height = bounds.height - inset.top - inset.bottom
        guard height > 0, let top = ScreenPaging.top(rows: rows, top: contentOffset.y + inset.top, height: height,
                                                     content: contentSize.height, forward: forward) else { return }
        setContentOffset(CGPoint(x: contentOffset.x, y: top - inset.top), animated: !UIAccessibility.isReduceMotionEnabled)
    }
}

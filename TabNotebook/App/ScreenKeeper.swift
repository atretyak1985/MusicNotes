import SwiftUI
import UIKit

/// Єдине місце, де вмикається й вимикається `isIdleTimerDisabled`. Коли саме, вирішує `ScreenAwake`.
/// Один об'єкт на вікно: на iPad їх може бути кілька, а прапорець спільний на застосунок.
@MainActor
@Observable
final class ScreenKeeper {
    @ObservationIgnored private static var awake: Set<ObjectIdentifier> = []
    @ObservationIgnored private var state = ScreenAwake()
    @ObservationIgnored private var timer: Timer?

    func setPageOpen(_ value: Bool) { state.setPageOpen(value, at: .now); apply() }
    func setActive(_ value: Bool) { state.setActive(value, at: .now); apply() }
    func setPlaying(_ value: Bool) { state.setPlaying(value, at: .now); apply() }
    func touched() { state.touch(at: .now); apply() }

    private func apply() {
        let now = Date.now
        if state.keepsAwake(at: now) { Self.awake.insert(ObjectIdentifier(self)) } else { Self.awake.remove(ObjectIdentifier(self)) }
        let disabled = !Self.awake.isEmpty
        if UIApplication.shared.isIdleTimerDisabled != disabled { UIApplication.shared.isIdleTimerDisabled = disabled }

        timer?.invalidate()
        timer = state.deadline(at: now).map { deadline in
            Timer.scheduledTimer(withTimeInterval: deadline.timeIntervalSince(now), repeats: false) { [weak self] _ in
                MainActor.assumeIsolated { self?.apply() }
            }
        }
    }
}

/// Помічає кожен дотик у вікні, зокрема на аркушах поверх сторінки, і нічого не перехоплює.
struct WindowTouches: UIViewRepresentable {
    let action: () -> Void

    func makeUIView(context: Context) -> Probe {
        let view = Probe()
        view.isUserInteractionEnabled = false
        view.watcher.action = action
        return view
    }

    func updateUIView(_ view: Probe, context: Context) { view.watcher.action = action }

    static func dismantleUIView(_ view: Probe, coordinator: ()) { view.watcher.view?.removeGestureRecognizer(view.watcher) }

    final class Probe: UIView {
        let watcher = Watcher()

        override func didMoveToWindow() {
            super.didMoveToWindow()
            watcher.view?.removeGestureRecognizer(watcher)
            window?.addGestureRecognizer(watcher)
        }
    }

    final class Watcher: UIGestureRecognizer {
        var action: () -> Void = {}

        init() {
            super.init(target: nil, action: nil)
            cancelsTouchesInView = false
            delaysTouchesEnded = false
        }

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
            action()
            state = .failed
        }
    }
}

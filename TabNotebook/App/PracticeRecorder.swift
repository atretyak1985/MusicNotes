import QuartzCore

/// Рахує, скільки сторінка справді грала, і раз на пів хвилини віддає це у щоденник: якщо система закриє застосунок
/// посеред гри, пропаде не більше.
@MainActor
final class PracticeRecorder {
    /// Секунди й найвищий темп, які ще не записано.
    var save: ((Int, Int?) -> Void)?
    private var since: CFTimeInterval?
    /// Частка секунди, що чекає на наступний запис.
    private var rest = 0.0
    private var best: Int?
    private var timer: Timer?

    func setPlaying(_ playing: Bool) {
        guard playing != (since != nil) else { return }
        if playing {
            since = CACurrentMediaTime()
            timer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.flush() }
            }
        } else {
            flush()
            since = nil
            timer?.invalidate()
            timer = nil
        }
    }

    func passed(at tempo: Int) {
        best = max(best ?? 0, tempo)
        // Кінець п'єси приходить разом зі зупинкою, а коло циклу запишеться за таймером.
        if since == nil { flush() }
    }

    func flush() {
        if let since {
            let now = CACurrentMediaTime()
            rest += now - since
            self.since = now
        }
        let seconds = Int(rest)
        guard seconds > 0 || best != nil else { return }
        rest -= Double(seconds)
        save?(seconds, best)
        best = nil
    }
}

import AVFoundation

/// Відрізок треку в одному темпі для розгону: `frames` кадрів виходу з долі `startTime` по колу.
struct StretchStage: Equatable {
    /// Секунда треку, з якої почати, і коло, по якому йти далі.
    var startTime: TimeInterval
    var loopStart: TimeInterval
    var loopDuration: TimeInterval
    var rate: Double
    /// Довжина відрізка в кадрах виходу, рівно як у нот; `nil` — без кінця.
    var frames: Int64?
}

/// Трек, розтягнутий наперед: для розгону темп має змінитися рівно на межі кола, а живий `AVAudioUnitTimePitch`
/// швидкість у точному кадрі не міняє. Тож кожен відрізок розтягує окремий офлайн-рушій, а звичайний плеєр грає
/// готові буфери поспіль, без зазору. Наперед готові лише кілька буферів, тож пам'яті йде мало й на довгих циклах.
///
/// Усе після `init` відбувається на власній черзі.
final class StretchedTrack: @unchecked Sendable {
    static let format = AVAudioFormat(standardFormatWithSampleRate: PlaybackEngine.sampleRate, channels: 2)!
    private static let chunk: AVAudioFrameCount = 24_000
    private static let ahead = 4

    private let queue = DispatchQueue(label: "stretched-track", qos: .userInitiated)
    private let player: AVAudioPlayerNode
    private let url: URL
    private let stages: [StretchStage]
    private var index = 0
    /// Скільки кадрів поточного відрізка вже віддано.
    private var done: Int64 = 0
    private var stretcher: Stretcher?
    private var cancelled = false

    /// Відкриває запис і готує перші буфери; далі сам тримає `ahead` буферів попереду.
    init(url: URL, stages: [StretchStage], player: AVAudioPlayerNode) throws {
        self.url = url
        self.stages = stages
        self.player = player
        stretcher = try stages.first.map { try Stretcher(url: url, stage: $0) }
        queue.sync { for _ in 0..<Self.ahead { feed() } }
    }

    /// Після повернення нових буферів не буде. Плеєр зупиняє той, хто викликав.
    func cancel() { queue.sync { cancelled = true } }

    private func feed() {
        guard !cancelled, let buffer = next() else { return }
        player.scheduleBuffer(buffer, completionCallbackType: .dataConsumed) { [weak self] _ in
            guard let self else { return }
            self.queue.async { self.feed() }
        }
    }

    private func next() -> AVAudioPCMBuffer? {
        while index < stages.count, let frames = stages[index].frames, done >= frames {
            index += 1
            done = 0
            stretcher = index < stages.count ? try? Stretcher(url: url, stage: stages[index]) : nil
        }
        guard index < stages.count, let stretcher else { return nil }
        let left = stages[index].frames.map { $0 - done } ?? Int64(Self.chunk)
        let buffer = stretcher.render(AVAudioFrameCount(min(left, Int64(Self.chunk))))
        done += Int64(buffer?.frameLength ?? 0)
        return buffer
    }
}

/// Офлайн-рушій одного відрізка: `AVAudioPlayerNode → AVAudioUnitTimePitch` без виходу на динамік.
private final class Stretcher {
    private static let block: AVAudioFrameCount = 4_096

    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private let timePitch = AVAudioUnitTimePitch()
    private let file: AVAudioFile
    private let lap: Range<Int64>
    private let rate: Double
    /// Кадри файлу: скільки поставлено в чергу й скільки з них уже спожито.
    private var queued: Int64 = 0
    private var consumed = 0.0

    init(url: URL, stage: StretchStage) throws {
        file = try AVAudioFile(forReading: url)
        let format = file.processingFormat
        let start = TrackSegment.frame(seconds: stage.loopStart, sampleRate: format.sampleRate)
        lap = start..<(start + max(1, TrackSegment.frame(seconds: stage.loopDuration, sampleRate: format.sampleRate)))
        rate = stage.rate
        try engine.enableManualRenderingMode(.offline, format: StretchedTrack.format, maximumFrameCount: Self.block)
        engine.attach(player)
        engine.attach(timePitch)
        engine.connect(player, to: timePitch, format: format)
        engine.connect(timePitch, to: engine.mainMixerNode, format: format)
        let lag = TrackSegment.stretchLag(unity: timePitch.latency, rate: rate) / rate
        timePitch.rate = Float(rate)
        try engine.start()
        let from = TrackSegment.frame(seconds: stage.startTime, sampleRate: format.sampleRate)
        schedule(min(max(from, lap.lowerBound), lap.upperBound - 1)..<lap.upperBound)
        player.play()
        // Початок виходу — ще порожній хвіст time pitch: відкидаємо його, і перший кадр збігається з першою долею.
        var skip = AVAudioFrameCount((lag * StretchedTrack.format.sampleRate).rounded())
        while skip > 0, let part = render(min(skip, Self.block)) { skip -= min(skip, part.frameLength) }
    }

    func render(_ frames: AVAudioFrameCount) -> AVAudioPCMBuffer? {
        guard frames > 0, let out = AVAudioPCMBuffer(pcmFormat: StretchedTrack.format, frameCapacity: frames),
              let part = AVAudioPCMBuffer(pcmFormat: StretchedTrack.format, frameCapacity: Self.block) else { return nil }
        while out.frameLength < frames {
            let count = min(Self.block, frames - out.frameLength)
            consumed += Double(count) * rate * file.processingFormat.sampleRate / StretchedTrack.format.sampleRate
            // Запас у секунду покриває те, що time pitch читає наперед.
            while Double(queued) < consumed + file.processingFormat.sampleRate { schedule(lap) }
            guard (try? engine.renderOffline(count, to: part)) == .success, part.frameLength > 0,
                  let from = part.floatChannelData, let to = out.floatChannelData else { return nil }
            for channel in 0..<Int(StretchedTrack.format.channelCount) {
                (to[channel] + Int(out.frameLength)).update(from: from[channel], count: Int(part.frameLength))
            }
            out.frameLength += part.frameLength
        }
        return out
    }

    private func schedule(_ range: Range<Int64>) {
        queued += Int64(range.count)
        for piece in TrackSegment.split(range, fileLength: file.length) {
            if !piece.isSilence {
                player.scheduleSegment(file, startingFrame: piece.frames.lowerBound, frameCount: AVAudioFrameCount(clamping: piece.frames.count), at: nil)
            } else if let silence = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(piece.frames.count)) {
                silence.frameLength = silence.frameCapacity
                for channel in 0..<Int(silence.format.channelCount) {
                    silence.floatChannelData?[channel].update(repeating: 0, count: Int(silence.frameLength))
                }
                player.scheduleBuffer(silence)
            }
        }
    }
}

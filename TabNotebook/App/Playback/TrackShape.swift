import Accelerate
import AVFoundation

/// Тривалість запису й піки гучності для його обрисів.
struct TrackShape: Equatable, Sendable {
    var duration: TimeInterval = 0
    var peaks = [Float](repeating: 0, count: Self.buckets)

    static let buckets = 120

    /// Спершу одразу тривалість, потім, коли файл прочитано у фоні, — обриси. Файл, який не читається, не дає нічого.
    static func load(_ url: URL) -> AsyncStream<TrackShape> {
        AsyncStream { continuation in
            let task = Task.detached(priority: .userInitiated) {
                defer { continuation.finish() }
                guard let file = try? AVAudioFile(forReading: url), file.length > 0 else { return }
                var shape = TrackShape(duration: Double(file.length) / file.processingFormat.sampleRate)
                continuation.yield(shape)
                guard let peaks = try? read(file) else { return }
                shape.peaks = Waveform.normalized(peaks)
                continuation.yield(shape)
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    private static func read(_ file: AVAudioFile) throws -> [Float] {
        var peaks = [Float](repeating: 0, count: buckets)
        // Шматок не довший за стовпчик, щоб короткий запис не злився в один.
        let chunk = AVAudioFrameCount(min(max(file.length / Int64(buckets), 256), 32_768))
        guard let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: chunk) else { return peaks }
        while file.framePosition < file.length {
            try Task.checkCancellation()
            let index = Waveform.bucket(frame: file.framePosition, length: file.length, buckets: buckets)
            try file.read(into: buffer, frameCount: chunk)
            guard buffer.frameLength > 0, let channels = buffer.floatChannelData else { break }
            for channel in 0..<Int(buffer.format.channelCount) {
                var peak: Float = 0
                vDSP_maxmgv(channels[channel], 1, &peak, vDSP_Length(buffer.frameLength))
                peaks[index] = max(peaks[index], peak)
            }
        }
        return peaks
    }
}

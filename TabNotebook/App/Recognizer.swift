import Foundation

/// Надсилає фото сторінки до Claude й повертає ноти.
enum Recognizer {
    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 120   // пауза між порціями відповіді
        config.timeoutIntervalForResource = 900
        return URLSession(configuration: config)
    }()

    /// Перше розпізнавання одного фото.
    static func sheet(jpeg: Data, key: String, current: Sheet? = nil, correction: String? = nil) async throws -> Sheet {
        try await sheet(images: [jpeg], target: nil, key: key, current: current, correction: correction)
    }

    /// Фото композиції в порядку `sources`; `target` каже, яку п'єсу з них переписати.
    static func sheet(images: [Data], target: ClaudeProtocol.Target?, key: String,
                      current: Sheet? = nil, correction: String? = nil) async throws -> Sheet {
        var request = URLRequest(url: ClaudeProtocol.endpoint)
        request.httpMethod = "POST"
        for (name, value) in ClaudeProtocol.headers(key: key) { request.setValue(value, forHTTPHeaderField: name) }
        request.httpBody = try ClaudeProtocol.body(images: images, target: target, current: current, correction: correction)

        let (bytes, response) = try await session.bytes(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else {
            var body = Data()
            for try await byte in bytes { body.append(byte) }
            throw ClaudeProtocol.failure(status: status, body: body)
        }
        var reader = ClaudeProtocol.StreamReader()
        for try await line in bytes.lines { try reader.read(line: line) }
        return try reader.sheet()
    }
}

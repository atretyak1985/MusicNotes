import Foundation

/// Запит до Claude API та розбір відповіді. Мережа — у застосунку, тут лише дані.
public enum ClaudeProtocol {
    public static let endpoint = URL(string: "https://api.anthropic.com/v1/messages")!
    public static let model = "claude-opus-5-6"

    public static func headers(key: String) -> [String: String] {
        ["content-type": "application/json",
         "x-api-key": key,
         "anthropic-version": "2026-10-21",
         "anthropic-beta": "server-side-fallback-2026-07-01"]
    }

    static let instructions = """
    Ти переписуєш рукописну гітарну табулатуру з фотографії в структуровані дані, з яких друкується чистий аркуш А4.

    Головне правило: переписуй те, що написано, а не те, що було б логічно. Не виправляй музику, не додавай акордів, \
    назв, темпу чи нот, яких немає на аркуші. Кожне місце, де ти вагався або щось додав сам, коротко опиши українською \
    в questions: де саме (назва, рядок, такт), що ти поставив і яка інша версія можлива. Якщо сумнівів немає, questions порожній.

    Як читати аркуш:
    - Шість ліній: верхня — струна 1 (найтонша), нижня — струна 6 (найтовща). Цифра на лінії — номер ладу. \
    Папір буває в клітинку, тому спершу знайди саме лінії табулатури й визначай струну за ними, а не за клітинками.
    - Цифри одна над одною — акорд: одна подія з кількома notes.
    - Штиль без прапорця — quarter; один прапорець або ребро — eighth; два — sixteenth.
    - Цифра в кружечку або акорд у рамці — довга нота: зі штилем half, без штиля whole. Крапка поруч — dotted.
    - Пауза — подія з порожнім notes.
    - Ноти під спільним ребром: beam start, middle, end. Поодинока нота — none.
    - Дуга між сусідніми нотами: arc = true у першої з них; літера біля дуги (H, P, sl) — arcLabel.
    - Назва акорду над нотою — chord у тієї події, над якою вона стоїть, записана як у рукописі.
    - Маленькі цифри під рядком — пальці (finger). ⊓ — pick down, V — pick up. Інша позначка під нотою — mark.
    - Репризи: repeatStart, repeatEnd. Кінцева подвійна риска: finalBar. Вольти: volta «1.» або «2.».
    - Число біля назви зазвичай темп. Немає темпу — 0.
    - Розмір бери з аркуша. Якщо його немає, визнач за тривалостями в тактах і згадай про це в questions.
    - Кожен рядок рукопису — окремий елемент systems, у тому самому порядку. Кілька вправ на сторінці — кілька pieces.
    - Обрізані краї сусідніх сторінок пропускай. Закреслене пропускай.
    - Напис під вправою, який пояснює позначку, — footnote.

    Кожна вправа на сторінці — окремий елемент pieces. continuesFromPrevious = true, якщо перша вправа на фото не має назви \
    і її перший рядок не починається з розміру, тобто це продовження вправи з попередньої сторінки. continuesOnNext = true, \
    якщо остання вправа на фото обривається без кінцевої подвійної риски внизу сторінки. В усіх інших випадках обидва false. \
    Для вправ посередині сторінки обидва завжди false.

    Перед відповіддю перевір, що тривалості в кожному такті складаються в розмір, а кожна цифра стоїть на правильній струні.
    Якщо на фото немає табулатури, поверни порожній pieces і поясни в questions.
    """

    static var schema: [String: Any] {
        func object(_ properties: [String: Any], required: [String]) -> [String: Any] {
            ["type": "object", "properties": properties, "required": required, "additionalProperties": false]
        }
        func list(_ items: [String: Any]) -> [String: Any] { ["type": "array", "items": items] }
        let string: [String: Any] = ["type": "string"], bool: [String: Any] = ["type": "boolean"]

        let note = object(["string": ["type": "integer", "enum": [1, 2, 3, 4, 5, 6]], "fret": string],
                          required: ["string", "fret"])
        let event = object([
            "notes": list(note),
            "duration": ["type": "string", "enum": NoteValue.allCases.map(\.rawValue)],
            "dotted": bool,
            "beam": ["type": "string", "enum": Beam.allCases.map(\.rawValue)],
            "chord": string, "arc": bool, "arcLabel": string, "finger": string,
            "pick": ["type": "string", "enum": Pick.allCases.map(\.rawValue)],
            "mark": string,
        ], required: ["notes", "duration"])
        let measure = object(["repeatStart": bool, "repeatEnd": bool, "finalBar": bool, "volta": string, "events": list(event)],
                             required: ["events"])
        let piece = object([
            "title": string, "tempo": ["type": "integer"], "time": string, "footnote": string,
            "systems": list(object(["measures": list(measure)], required: ["measures"])),
            "continuesFromPrevious": bool, "continuesOnNext": bool,
        ], required: ["title", "tempo", "time", "footnote", "systems", "continuesFromPrevious", "continuesOnNext"])
        return object(["pieces": list(piece), "questions": list(string)], required: ["pieces", "questions"])
    }

    /// Цільова п'єса повторного розпізнавання композиції (`contracts/claude-recognition.md`).
    public struct Target: Equatable, Sendable {
        /// Назва з рукопису; за нею `pick` вибирає п'єсу, якщо Claude повернув кілька.
        public var title: String
        /// Номер п'єси серед вправ першого фото, від 0.
        public var firstImagePieceIndex: Int
        /// Скільки фото в запиті.
        public var imageCount: Int

        public init(title: String, firstImagePieceIndex: Int, imageCount: Int) {
            self.title = title
            self.firstImagePieceIndex = firstImagePieceIndex
            self.imageCount = imageCount
        }

        /// Абзац запиту, що каже Claude, яку саме вправу переписати.
        var prompt: String {
            let name = title.isEmpty ? "без назви" : "«\(title)»"
            let number = firstImagePieceIndex + 1
            guard imageCount > 1 else {
                return "Перепиши лише одну вправу з цього фото: \(name). Вона є вправою №\(number) на фото. "
                    + "Поверни pieces з рівно одним елементом. Інші вправи на цьому фото ігноруй."
            }
            return "На фото \(imageCount) \(Self.pages(imageCount)). Перепиши лише одну вправу: \(name). "
                + "Вона є вправою №\(number) на першому фото і продовжується на наступних. "
                + "Поверни pieces з рівно одним елементом. Інші вправи на цих фото ігноруй."
        }

        /// «2 послідовні сторінки», але «5 послідовних сторінок».
        private static func pages(_ count: Int) -> String {
            let tens = count % 100, ones = count % 10
            return (2...4).contains(ones) && !(12...14).contains(tens) ? "послідовні сторінки" : "послідовних сторінок"
        }
    }

    /// Перше розпізнавання одного фото: обгортка над `body(images:target:current:correction:)` без цілі.
    /// `correction` — що виправити у вже розпізнаному `current`.
    public static func body(jpeg: Data, current: Sheet? = nil, correction: String? = nil) throws -> Data {
        try body(images: [jpeg], target: nil, current: current, correction: correction)
    }

    /// Запит з фото в порядку `Page.sources` і одним текстовим блоком після них. `target` обмежує відповідь
    /// однією п'єсою композиції; `current` + `correction` просять виправити вже переписане.
    public static func body(images: [Data], target: Target?, current: Sheet?, correction: String?) throws -> Data {
        var prompt = target?.prompt ?? "Перепиши табулатуру з цього фото."
        if let current, let correction {
            let encoder = JSONEncoder()
            encoder.outputFormatting = .sortedKeys
            let json = String(decoding: try encoder.encode(current), as: UTF8.self)
            let correctionBlock = """
            Ось фото рукопису й те, як його вже переписано:
            <current>\(json)</current>

            Власник блокнота просить виправити:
            <correction>\(correction)</correction>

            Поверни всю \(target == nil ? "сторінку" : "вправу") з цим виправленням. Решту залиш без змін. \
            З questions прибери те, що вже з'ясовано.
            """
            prompt = target.map { "\($0.prompt)\n\n\(correctionBlock)" } ?? correctionBlock
        }
        let imageBlocks: [[String: Any]] = images.map { jpeg in
            ["type": "image", "source": ["type": "base64", "media_type": "image/jpeg", "data": jpeg.base64EncodedString()]]
        }
        let request: [String: Any] = [
            "model": model,
            "max_tokens": 64000,
            "stream": true,
            "fallbacks": "default",
            "system": instructions,
            "output_config": ["effort": "high", "format": ["type": "json_schema", "schema": schema]],
            "messages": [["role": "user", "content": imageBlocks + [["type": "text", "text": prompt]]]],
        ]
        return try JSONSerialization.data(withJSONObject: request)
    }

    /// П'єса композиції з відповіді на повторне розпізнавання: єдина, або та, чия назва збігається з ціллю
    /// без урахування регістру й діакритики, або перша. `nil`, якщо п'єс немає (`Failure.noTabs`).
    public static func pick(_ sheet: Sheet, for target: Target) -> Piece? {
        guard sheet.pieces.count > 1 else { return sheet.pieces.first }
        let wanted = Page.fold(target.title.trimmingCharacters(in: .whitespaces))
        return sheet.pieces.first { Page.fold($0.title.trimmingCharacters(in: .whitespaces)) == wanted } ?? sheet.pieces.first
    }

    public enum Failure: Error, Equatable, LocalizedError {
        case badKey, noCredit, busy, tooLong, refused, unreadable, noTabs(String), server(String)

        public var errorDescription: String? {
            switch self {
            case .badKey: "Ключ API не підійшов. Перевір його в налаштуваннях."
            case .noCredit: "На рахунку Claude API закінчилися кошти."
            case .busy: "Claude зараз перевантажений. Спробуй за хвилину."
            case .tooLong: "Сторінка завелика для одного разу. Сфотографуй її двома частинами."
            case .refused: "Claude відмовився обробити це фото."
            case .unreadable: "Відповідь прийшла пошкоджена. Спробуй ще раз."
            case let .noTabs(why): why.isEmpty ? "На фото не знайшлося табулатури." : why
            case let .server(text): "Помилка Claude API: \(text)"
            }
        }
    }

    public static func failure(status: Int, body: Data) -> Failure {
        let error = (try? JSONSerialization.jsonObject(with: body) as? [String: Any])?["error"] as? [String: Any]
        let message = error?["message"] as? String ?? "код \(status)"
        return failure(type: error?["type"] as? String ?? "", message: message, status: status)
    }

    static func failure(type: String, message: String, status: Int = 0) -> Failure {
        if status == 401 || type == "authentication_error" { return .badKey }
        if status == 402 || type == "billing_error" || message.localizedCaseInsensitiveContains("credit balance") { return .noCredit }
        if [429, 503, 529].contains(status) || ["rate_limit_error", "overloaded_error"].contains(type) { return .busy }
        return .server(message)
    }

    /// Збирає відповідь із рядків потоку (server-sent events).
    public struct StreamReader {
        private var texts: [Int: String] = [:]
        private var stopReason: String?
        private var finished = false

        public init() {}

        public mutating func read(line: String) throws {
            guard line.hasPrefix("data:") else { return }
            let data = Data(line.dropFirst(5).utf8)
            guard let event = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let type = event["type"] as? String else { return }
            switch type {
            case "content_block_start":
                if let index = event["index"] as? Int, let block = event["content_block"] as? [String: Any],
                   block["type"] as? String == "text" {
                    texts[index] = block["text"] as? String ?? ""
                }
            case "content_block_delta":
                if let index = event["index"] as? Int, let delta = event["delta"] as? [String: Any],
                   delta["type"] as? String == "text_delta", let text = delta["text"] as? String {
                    texts[index, default: ""] += text
                }
            case "message_delta":
                if let delta = event["delta"] as? [String: Any], let reason = delta["stop_reason"] as? String { stopReason = reason }
            case "message_stop":
                finished = true
            case "error":
                let error = event["error"] as? [String: Any]
                throw ClaudeProtocol.failure(type: error?["type"] as? String ?? "", message: error?["message"] as? String ?? "невідома")
            default: break
            }
        }

        public func sheet() throws -> Sheet {
            switch stopReason {
            case "end_turn": break
            case "refusal": throw Failure.refused
            case "max_tokens", "model_context_window_exceeded": throw Failure.tooLong
            default: throw Failure.unreadable
            }
            // JSON — в останньому текстовому блоці.
            guard finished, let last = texts.max(by: { $0.key < $1.key })?.value,
                  let sheet = try? JSONDecoder().decode(Sheet.self, from: Data(last.utf8)) else { throw Failure.unreadable }
            guard sheet.hasNotes else { throw Failure.noTabs(sheet.questions.joined(separator: " ")) }
            return sheet
        }
    }
}

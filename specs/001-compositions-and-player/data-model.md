# Data model — Композиції як окремі аркуші + синхронний плеєр

Усі збережені типи — `Codable, Equatable, Sendable` у `TabNotebook/Core`. Нові поля декодуються адитивно (`decodeIfPresent ?? default`), як уже зроблено в `Score.swift`. Формат файлу описано в `contracts/notebook-json-v2.md`.

## Entities

### Notebook (`Core/Notebook.swift`)
| Field | Type | Notes |
|---|---|---|
| version | Int | `2`. Якщо поля немає, це v1, і запускається міграція |
| pages | [Page] | Порядок змісту, кожен елемент — композиція |
| scans | [Scan] | Реєстр фото |
| seeded | Bool | Без змін |

### Page — композиція (`Core/Notebook.swift`)
| Field | Type | Notes |
|---|---|---|
| id | UUID | Ім'я файлу чистого аркуша `<id>.pdf` |
| title, titleEdited, createdAt, tags, note | — | Без змін |
| piece | Piece? | Одна п'єса. `nil`, якщо сторінка — заглушка, фото без розпізнавання або готовий PDF |
| questions | [String] | Сумніви Claude щодо цієї п'єси |
| sources | [ScanRef] | Скани-джерела в порядку рядків. Порожньо для стартових PDF |
| hasClean | Bool | `<id>.pdf` існує |
| knownChords, knownTempos | [String], [Int] | Без змін, для сторінок без `piece` |
| loops | [LoopRange] | Збережені цикли (D-8) |
| backtracks | [Backtrack] | Бектреки (D-9) |
| activeBacktrackID | UUID? | `nil` = «Без треку». Має посилатися на елемент `backtracks` |

Обчислювані поля: `hasOriginal = !sources.isEmpty`, `sheet = piece.map { Sheet(pieces: [$0], questions: questions) }`, `chords`/`tempos` (з `piece` або `known*`), `barCount` (сума тактів усіх систем).

### ScanRef
| Field | Type | Notes |
|---|---|---|
| scanID | UUID | → `Scan.id` |
| pieceIndex | Int | Індекс п'єси в розпізнаному `Sheet.pieces` цього скана (0 для заглушки) |
| systems | Range<Int>? | Діапазон систем композиції, що прийшли з цього скана. Використовується для «Розділити» й підказки цільової п'єси Claude |

### Scan
| Field | Type | Notes |
|---|---|---|
| id | UUID | Файл `scans/<id>.jpg` |
| importID | UUID | Пакет імпорту. Склеювання працює лише в межах одного |
| importIndex | Int | Порядок у пакеті |
| createdAt | Date | |

### Piece (`Core/Score.swift`) — нові поля
| Field | Type | Notes |
|---|---|---|
| tempoSource | TempoSource (`recognized` \| `user`) | Дефолт `recognized`. `user` захищає `tempo` від повторного розпізнавання (D-7) |
| continuesFromPrevious | Bool | Лише з відповіді Claude, дефолт `false`. Після склеювання не зберігається (скидається в `false`) |
| continuesOnNext | Bool | Те саме |

### LoopRange (`Core/Loops.swift`)
| Field | Type | Notes |
|---|---|---|
| id | UUID | |
| name | String | Непорожня після trim |
| firstBar, lastBar | Int | Лінійні індекси тактів у п'єсі (від 0, наскрізно через системи), `0 ≤ firstBar ≤ lastBar < barCount` |

### Backtrack (`Core/Backtrack.swift`)
| Field | Type | Notes |
|---|---|---|
| id | UUID | Файл `audio/<id>.<ext>` |
| name | String | За замовчуванням — ім'я файлу без розширення |
| fileExtension | String | `mp3`, `m4a`, `wav`, `aac` |
| offsetSeconds | Double | Секунда треку, де починається такт 1. Дефолт 0 |
| bpm | Double | Темп треку в чвертях. Дефолт — `effectiveTempo` композиції на момент додавання |

Відображення часу: `trackTime(beat) = offsetSeconds + beat × 60 / bpm`. Під час програвання `rate = tempo × speed / bpm`.

## Non-persisted (runtime)

| Type | Where | Fields |
|---|---|---|
| Timeline | Core | `events: [TimedEvent {bar, system, measure, event, startBeat, beats, notes}]`, `bars: [TimedBar {bar, startBeat, beats}]`, `totalBeats` |
| PlaybackSchedule | Core | `notes: [(frame, string, fret, velocity)]`, `clicks: [(frame, accent)]`, `lengthFrames`, `countInFrames` |
| LayoutMap | Core | `events: [EventKey: EventBox {page, x, staffTop, staffBottom}]`, `bars: [Int: [BarBox {page, rect}]]` (такт може мати кілька прямокутників, якщо він розірваний між сторінками — на практиці один) |
| PlaybackController | App (@Observable) | `state`, `beat`, `speed` (0.5…1.5), `metronome`, `countIn`, `volumes {notes, metronome, track}`, `selection: ClosedRange<Int>?` |

## Relations

- `Page.sources[*].scanID` → `Notebook.scans[*].id` (багато до одного; фото спільне, FR-3).
- `Page.backtracks` належить одній сторінці (один до багатьох; файл не спільний).
- `Page.activeBacktrackID` → `Page.backtracks[*].id` або `nil`.
- `LoopRange` належить сторінці, межі — такти її `piece`.
- Інваріанти (перевіряються тестом після кожної мутації Store):
  1. кожен `scanID` у `sources` є в `scans`, і файл `scans/<id>.jpg` існує;
  2. кожен `Scan` має щонайменше одне посилання, інакше він і файл видаляються;
  3. кожен файл у `scans/` і `audio/` має власника в `notebook.json`;
  4. для кожного циклу `lastBar < barCount`.

## State transitions

### Page (композиція)
```
[photo added] → placeholder (piece nil, sources [scan], working)
placeholder --recognize ok--> recognized ×K (перша успадковує id заглушки; можливе дописування до хвоста попереднього скана)
placeholder --recognize fail--> placeholder + failure (кнопка «Ще раз»)
placeholder --no API key--> placeholder (як зараз: «Додати ключ»)
recognized --re-recognize/correct--> recognized (лише piece/questions; tempo зберігається, якщо tempoSource=user; цикли поза barCount відкидаються з попередженням)
recognized + next --merge--> recognized (sources ∪, systems ++, loops зсунуті, backtracks ∪)
recognized --split(k)--> recognized A (systems < k) + recognized B (systems ≥ k)
any --delete--> removed (скани без посилань і аудіо сторінки видаляються)
v1 page --migrate--> N recognized | 1 placeholder/ready-PDF
```

### Transport (PlaybackController.state)
```
idle --play--> countingIn (якщо countIn) --> playing
idle --play--> playing
playing --pause--> paused --play--> playing
playing --end of piece--> idle (позиція на початок)
playing --end of selection--> playing (наступне коло, той самий start)
paused --tap bar--> paused (позиція = перша подія такту)
any --speed/tempo change--> той самий стан, розклад перебудовано від поточної долі
```

### Backtrack
```
imported (bpm = effectiveTempo, offset 0) --align (taps)--> aligned --fine-tune ±--> aligned
aligned --check--> aligned (програвання з метрономом, без змін)
any --delete--> removed (файл видалено; якщо він був активним, activeBacktrackID = nil)
```

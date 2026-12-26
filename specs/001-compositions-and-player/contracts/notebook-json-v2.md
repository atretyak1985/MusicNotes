# Contract — `notebook.json` v2 і розкладка теки Notebook

Власник — `TabNotebook/Core/Notebook.swift` (типи) + `TabNotebook/Core/Migration.swift` (v1→v2) + `TabNotebook/App/NotebookStore.swift` (файли). Тека: `Documents/Notebook/`.

## Розкладка теки

| Шлях | Що | Власник |
|---|---|---|
| `notebook.json` | Індекс v2 (нижче) | — |
| `notebook.v1.json` | Байтова копія v1 до переходу. Лишається після переходу як резервна | міграція |
| `scans/<scanId>.jpg` | Фото рукопису (`UIImage.notebookJPEG()`) | `Notebook.scans` |
| `<pageId>.pdf` | Чистий аркуш однієї композиції | `Page` з `hasClean` |
| `audio/<backtrackId>.<ext>` | Бектрек | `Page.backtracks` |

## Формат v2 (JSON, `JSONEncoder` за замовчуванням, дати — `Double` секунд від 2001)

```json
{
  "version": 2,
  "seeded": true,
  "scans": [
    {"id": "UUID", "importID": "UUID", "importIndex": 0, "createdAt": 0.0}
  ],
  "pages": [
    {
      "id": "UUID", "title": "Блюз у G", "titleEdited": false, "createdAt": 0.0,
      "tags": ["блюз"], "note": "", "hasClean": true,
      "piece": {"title": "Блюз у G", "tempo": 90, "tempoSource": "recognized", "time": "4/4", "footnote": "", "systems": []},
      "questions": [],
      "sources": [{"scanID": "UUID", "pieceIndex": 0, "systems": [0, 4]}],
      "knownChords": [], "knownTempos": [],
      "loops": [{"id": "UUID", "name": "соло", "firstBar": 8, "lastBar": 11}],
      "backtracks": [{"id": "UUID", "name": "Мінус 90", "fileExtension": "m4a", "offsetSeconds": 2.04, "bpm": 90.0}],
      "activeBacktrackID": "UUID"
    }
  ]
}
```

`ScanRef.systems` — стандартне кодування Swift `Range<Int>`: масив `[lowerBound, upperBound]`, або `null`.

Під час декодування всі поля, крім `id`, `title` і `createdAt`, необов'язкові й мають дефолти. `continuesFromPrevious`/`continuesOnNext` у збереженому `piece` не записуються: кодування їх пропускає.

## Визначення версії

- Ключ `version` відсутній, а ключ `pages[*].sheet` або `pages[*].hasOriginal` присутній → v1. Тоді запускається міграція.
- `version == 2` → v2.
- `version > 2` → `loadError = "Блокнот створено новішою версією застосунку."`, і жодного запису не відбувається.

## Міграція v1 → v2 (кожна сторінка v1, у порядку змісту)

| Сторінка v1 | Результат v2 |
|---|---|
| `sheet` з N ≥ 1 п'єсами, `hasOriginal` | N сторінок. Перша зберігає `id` v1, решта отримують нові UUID. `Scan.id` = `id` v1, `importID` = новий UUID на сторінку, `importIndex` = 0. Кожна сторінка: `sources = [ScanRef(scanID, pieceIndex: i, systems: 0..<systems.count)]`, `piece = pieces[i]`, `questions` скопійовано, `tags` і `note` скопійовано |
| те саме, N == 1 | Назва й `titleEdited` без змін, `<id>.pdf` лишається, перемальовувати не треба |
| те саме, N > 1, `titleEdited == false` | `title = piece.title`, а якщо назва п'єси порожня — `"<стара назва> (i/N)"`. Усі N PDF перемальовуються з `piece` |
| те саме, N > 1, `titleEdited == true` | `title = "<змінена назва> · <piece.title або i>"`, `titleEdited = true`. Усі N PDF перемальовуються |
| `sheet == nil`, `hasOriginal` | 1 сторінка-заглушка, `sources = [ScanRef(scanID: id, pieceIndex: 0, systems: nil)]` |
| `sheet == nil`, `!hasOriginal` (стартовий PDF) | 1 сторінка без `sources`, `knownChords`/`knownTempos` і `<id>.pdf` без змін |

Порядок файлових операцій (`FileOp` повертає чиста функція, виконує Store):
1. скопіювати `notebook.json` → `notebook.v1.json`, якщо копії ще немає;
2. скопіювати `<id>.jpg` → `scans/<id>.jpg`, перезаписуючи наявний;
3. записати перемальовані `<pageId>.pdf`;
4. атомарно записати `notebook.json` v2;
5. видалити старі `<id>.jpg`.

Збій на кроках 1–4 → `notebook.json` v1 лишається байт у байт незмінним, і наступний запуск повторює кроки 1–5. Збій на кроці 5 → лишаються зайві `<id>.jpg`; наступний запуск v2 видаляє `*.jpg` у корені теки, якщо такий самий файл є в `scans/`.

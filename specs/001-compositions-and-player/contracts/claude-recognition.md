# Contract — запит і відповідь розпізнавання (Claude Messages API)

Власник — `TabNotebook/Core/ClaudeProtocol.swift`. Мережу виконує `TabNotebook/App/Recognizer.swift`. Ендпоінт, модель, заголовки, потокове читання (`StreamReader`) і коди помилок (`Failure`) не змінюються.

## Схема відповіді (`ClaudeProtocol.schema`)

До об'єкта `piece` додаються два обов'язкові поля, решта схеми без змін:

```json
"piece": {
  "type": "object",
  "properties": {
    "title": {"type": "string"}, "tempo": {"type": "integer"}, "time": {"type": "string"},
    "footnote": {"type": "string"}, "systems": {"type": "array", "items": "…без змін…"},
    "continuesFromPrevious": {"type": "boolean"},
    "continuesOnNext": {"type": "boolean"}
  },
  "required": ["title", "tempo", "time", "footnote", "systems", "continuesFromPrevious", "continuesOnNext"],
  "additionalProperties": false
}
```

## Правило в `instructions` (додається одним абзацом)

> Кожна вправа на сторінці — окремий елемент pieces. continuesFromPrevious = true, якщо перша вправа на фото не має назви і її перший рядок не починається з розміру, тобто це продовження вправи з попередньої сторінки. continuesOnNext = true, якщо остання вправа на фото обривається без кінцевої подвійної риски внизу сторінки. В усіх інших випадках обидва false. Для вправ посередині сторінки обидва завжди false.

## Запит першого розпізнавання (одне фото)

Без змін: `ClaudeProtocol.body(jpeg:)` — один image-блок + текст «Перепиши табулатуру з цього фото.».

## Запит повторного розпізнавання або виправлення композиції

Нова сигнатура: `ClaudeProtocol.body(images: [Data], target: Target?, current: Sheet?, correction: String?)`. Стара `body(jpeg:current:correction:)` лишається обгорткою для одного фото без `target`.

- `content` містить image-блоки в порядку `Page.sources`, за ними — один текстовий блок.
- `Target { title: String, firstImagePieceIndex: Int, imageCount: Int }`. Текст додає:

> На фото <imageCount> послідовні сторінки. Перепиши лише одну вправу: «<title>». Вона є вправою №<firstImagePieceIndex + 1> на першому фото і продовжується на наступних. Поверни pieces з рівно одним елементом. Інші вправи на цих фото ігноруй.

- Коли є `current` + `correction`, додається наявний блок `<current>…</current><correction>…</correction>`, а `current` містить лише цю п'єсу.

## Обробка відповіді

- Повторне розпізнавання композиції: якщо `pieces.count == 1`, береться ця п'єса. Якщо більше, береться та, чия назва без урахування регістру й діакритики збігається з `target.title`, інакше перша. Якщо 0 → `Failure.noTabs`.
- Заглушка (сторінка без `piece`): відповідь обробляється як імпорт. K п'єс → K композицій, далі працює склеювання (`Stitcher`).
- Під час збереження `continuesFromPrevious`/`continuesOnNext` скидаються в `false`.
- `tempoSource == user` у поточній п'єсі → `tempo` з відповіді ігнорується.

## Фікстури тестів

- `Tests/Fixtures/continued-a.json`: одна п'єса з `continuesOnNext: true`.
- `Tests/Fixtures/continued-b.json`: перша п'єса `continuesFromPrevious: true` без назви, друга — нова вправа.
- `Tests/Fixtures/two-pieces.json`: дві вправи, обидва прапорці `false`.
- Наявні `sample.json`, `g-blues.json`, `all-marks.json` без нових полів мають декодуватися без змін (прапорці = `false`).

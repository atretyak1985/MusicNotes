# Мої ноти

Блокнот гітарних табулатур для iPhone, iPhone Duo та iPad. Скануєш рукопис, отримуєш чистий аркуш А4.

## Запуск

1. Відкрий `TabNotebook.xcodeproj` у Xcode 27.1 або новішому. Старіший SDK теж підходить, але тоді застосунок не займе весь екран iPhone Duo.
2. У Signing & Capabilities вибери свою команду.
3. Вибери iPhone чи симулятор і натисни Run. У симуляторі немає камери, там доступний лише вибір фото.
4. Для перемальовування додай ключ Claude API в налаштуваннях застосунку.

## Будова

- `TabNotebook/Core` — ноти, розкладка на А4, пошук, запит до Claude. Без UIKit, перевіряється командою `swift test`.
- `TabNotebook/App` — екрани, зберігання, сканер, PDF.
- `TabNotebook/Resources` — значок. Стартові аркуші (`StarterPages.pdf`) у репозиторій не входять: без них застосунок починає з порожнього блокнота.
- `Tools/Preview` — малює аркуш у SVG: `swift run Preview Tests/Fixtures/sample.json out`.

Дані лежать у Documents/Notebook застосунку: `notebook.json`, фото `.jpg` і чисті аркуші `.pdf`.

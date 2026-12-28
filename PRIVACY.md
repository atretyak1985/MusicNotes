# Політика приватності My Notes

Діє з 28 грудня 2026 року. [English version below](#my-notes-privacy-policy).

My Notes — блокнот гітарних табулатур. Реєстрації, реклами й аналітики в ньому немає. Розробник не отримує твоїх нот, фото чи записів.

## Що лежить на пристрої

- **Блокнот:** ноти, назви, теги, нотатки, цикли, щоденник занять (скільки й у якому темпі ти граєш), фото рукописів і додані аудіозаписи — у пам'яті застосунку на твоєму iPhone чи iPad. Вони можуть потрапити до резервної копії пристрою, якщо її ввімкнено.
- **Ключ Claude API**, якщо ти його додаєш, — у Keychain цього пристрою. На інші пристрої він не переноситься й до експортованого блокнота не потрапляє.

Камера потрібна лише для сканування сторінок. Фото з медіатеки застосунок бачить лише ті, які ти вибираєш.

Мікрофон працює лише тоді, коли відкрито тюнер. Застосунок визначає висоту звуку на самому пристрої; звук не записується, не зберігається й нікуди не надсилається.

## Що надсилається до Anthropic

Перемальовування рукопису робить Claude, модель штучного інтелекту компанії Anthropic. Воно необов'язкове й працює лише тоді, коли ти додаєш власний ключ Claude API **і** даєш згоду на окремому екрані. Без згоди нічого не надсилається.

Тоді застосунок надсилає напряму на `api.anthropic.com`:

- фото сторінки, яку треба прочитати (кожну нову додану сторінку або ту, яку просиш прочитати ще раз);
- назву композиції, коли читаєш її повторно;
- твої виправлення й уже розпізнані ноти, коли просиш виправити аркуш.

Дані обробляє Anthropic за умовами твого рахунку й [своєю політикою приватності](https://www.anthropic.com/legal/privacy). Інших отримувачів немає.

Згоду можна відкликати будь-коли: «Налаштування» → «Відкликати згоду». Це зупиняє нові запити, але не видаляє того, що вже надіслано. Про видалення таких даних звертайся до Anthropic.

## Як видалити дані

- Одну композицію: «…» → «Видалити». Разом із нею зникають її фото й записи.
- Ключ: «Налаштування» → «Видалити ключ». Зроби це до видалення застосунку, бо система може зберегти запис Keychain.
- Усе інше: видали застосунок. Файли, які ти експортував чи надіслав, і резервні копії треба видалити окремо.

## Запитання

Напиши в [GitHub Issues](https://github.com/atretyak1985/MusicNotes/issues). Вони публічні, тож не додавай туди ключ чи особисті дані. Зміни політики з'являться на цій сторінці.

---

# My Notes Privacy Policy

Effective December 28, 2026.

My Notes is a guitar tablature notebook. It has no accounts, no ads and no analytics. The developer does not receive your notes, photos or recordings.

## What stays on your device

- **Your notebook:** notes, titles, tags, comments, loops, the practice diary (how long and at what tempo you play), photos of handwritten pages and audio files you add are stored in the app on your iPhone or iPad. They may be included in your device backup if backups are turned on.
- **Your Claude API key**, if you add one, is stored in this device's Keychain. It is not transferred to other devices and is never part of an exported notebook.

The camera is used only to scan pages. The app sees only the photos you pick from your library.

The microphone is used only while the tuner is open. The app detects the pitch on the device itself; audio is never recorded, stored or sent anywhere.

## What is sent to Anthropic

Redrawing a handwritten page is done by Claude, an AI model made by Anthropic. It is optional and works only after you add your own Claude API key **and** give consent on a separate screen. Nothing is sent without that consent.

The app then sends directly to `api.anthropic.com`:

- the photo of the page to read (each new page you add, or a page you ask to read again);
- the title of the piece when it is read again;
- your corrections and the notes recognized so far, when you ask for a correction.

Anthropic processes this data under the terms of your account and [its privacy policy](https://www.anthropic.com/legal/privacy). There are no other recipients.

You can withdraw consent at any time: Settings («Налаштування») → «Відкликати згоду». This stops new requests but does not delete what was already sent. Contact Anthropic about deleting that data.

## How to delete your data

- One piece: «…» → «Видалити». Its photos and recordings are deleted with it.
- The key: Settings → «Видалити ключ». Do this before deleting the app, because the system may keep the Keychain item.
- Everything else: delete the app. Files you exported or shared, and device backups, must be deleted separately.

## Questions

Open an issue on [GitHub Issues](https://github.com/atretyak1985/MusicNotes/issues). Issues are public, so do not include your key or personal data. Changes to this policy will appear on this page.

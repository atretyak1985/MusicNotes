# Requirements checklist — Композиції як окремі аркуші + синхронний плеєр

- [x] spec.md holds no implementation detail — перевірено: у spec.md немає назв типів, файлів, API чи фреймворків (AVAudioEngine, LayoutMap, `notebook.json`, Karplus–Strong тощо); вони лишаються в research.md і будуть у README.md. Згадано лише продуктові поняття: Claude, PDF, iPhone Duo, «Файли».
- [x] every FR-n is testable — перевірено: кожна з FR-1…FR-19 описує спостережувану поведінку з конкретною умовою (кількість сторінок, наявність файлу, темп, швидкість, гучність, список циклів чи треків).
- [x] every SC-n is measurable and names its FR-n — перевірено: кожна з SC-1…SC-28 має числовий або бінарний критерій (кількість, мс, %, «байт у байт», наявність файлу) і в дужках посилається на FR; кожна FR-1…FR-19 покрита щонайменше одним SC.
- [x] every user story is testable on its own — перевірено: кожна з US-1…US-9 має рядок **Independent test:** з окремою перевіркою; US-3, US-8 і US-9 потребують лише розпізнаної сторінки, а не інших історій.
- [x] no NEEDS CLARIFICATION marker is left — перевірено: маркерів `NEEDS CLARIFICATION` у spec.md немає; відкриті перевірки винесено в research.md → «Not verified».

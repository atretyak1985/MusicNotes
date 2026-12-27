import Foundation

/// Позначка композиції; одна сторінка може мати обидві.
public enum PageMark: String, CaseIterable, Sendable {
    case learning, favorite

    public var title: String {
        switch self {
        case .learning: "На навчанні"
        case .favorite: "Обрані"
        }
    }

    /// Напис дії для сторінки, яка вже має (`on`) чи ще не має цієї позначки.
    public func action(on: Bool) -> String {
        switch self {
        case .learning: on ? "Прибрати з «На навчанні»" : "Додати до «На навчанні»"
        case .favorite: on ? "Прибрати з обраних" : "Додати до обраних"
        }
    }

    var since: WritableKeyPath<Page, Date?> {
        switch self {
        case .learning: \.learningSince
        case .favorite: \.favoriteSince
        }
    }
}

extension Page {
    public func has(_ mark: PageMark) -> Bool { self[keyPath: mark.since] != nil }

    public mutating func set(_ mark: PageMark, _ on: Bool, at now: Date = Date()) {
        guard on != has(mark) else { return }
        self[keyPath: mark.since] = on ? now : nil
    }

    /// Позначки з `other`, яких тут немає.
    mutating func adoptMarks(of other: Page) {
        for mark in PageMark.allCases { self[keyPath: mark.since] = self[keyPath: mark.since] ?? other[keyPath: mark.since] }
    }

    /// Те, що стосується людини, а не нот: під час порівняння вмісту не враховується.
    var withoutMarks: Page {
        var page = self
        page.learningSince = nil
        page.favoriteSince = nil
        page.openedAt = nil
        return page
    }
}

extension Notebook {
    /// Розділ угорі змісту: спершу відкриті останніми, тоді ще не відкривані в порядку змісту.
    /// Композиція з обома позначками є лише в «На навчанні».
    public func shelf(_ mark: PageMark) -> [(number: Int, page: Page)] {
        pages.enumerated()
            .filter { $0.element.has(mark) && !(mark == .favorite && $0.element.has(.learning)) }
            .sorted { a, b in
                let (x, y) = (a.element.openedAt ?? .distantPast, b.element.openedAt ?? .distantPast)
                return x == y ? a.offset < b.offset : x > y
            }
            .map { (number: $0.offset + 1, page: $0.element) }
    }
}

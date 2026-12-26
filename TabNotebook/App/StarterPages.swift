import Foundation
import PDFKit

/// Аркуші, перемальовані 26.12.2026. Додаються один раз, під час першого запуску.
enum StarterPages {
    private static let list: [(title: String, chords: [String], tempos: [Int])] = [
        ("G Blues", ["G7", "C7", "D7", "G"], [120]),
        ("Openings, Minor Melody, Onto Blues", [], [70, 90, 110]),
        ("Basically A-minor, The Pedal", [], [118, 110]),
        ("Chord Tones, Aura Lee (Love Me Tender)", [], [100, 120]),
        ("Арпеджіо Em на 3/4", ["Em", "G", "Am", "C+7", "G/B"], []),
        ("Hold For Two", ["Em7", "Am7", "B7"], [150]),
        ("Accidental Boogie", ["E7", "A7", "B7"], [100]),
        ("Catalonian Song", ["G", "D", "C", "Am", "Bm7", "Em", "Bm"], [85]),
        ("Careless Love", ["G", "D", "C"], [130]),
        ("High Pedal In G", ["G", "D"], [110]),
        ("Chord Play", ["C", "Dm", "G7", "Am"], [60]),
        ("D-melody, Arpeggiation", ["D", "D+7", "D7", "G", "Em", "A7", "Asus4"], []),
        ("Ring Tones, Waltz in G", [], [100, 123]),
        ("8 Bars of Blues, When The Saints Go Marching In", [], [120, 160]),
        ("Major Scale Melody, Straight Eight Blues", ["A7", "D7", "E7"], [90, 100]),
        ("Will The Circle Be Unbroken", [], [160]),
    ]

    static func load() -> [(page: Page, pdf: Data)] {
        guard let url = Bundle.main.url(forResource: "StarterPages", withExtension: "pdf"),
              let document = PDFDocument(url: url) else { return [] }
        return list.enumerated().compactMap { index, item in
            guard let source = document.page(at: index)?.copy() as? PDFPage else { return nil }
            let single = PDFDocument()
            single.insert(source, at: 0)
            guard let data = single.dataRepresentation() else { return nil }
            return (Page(title: item.title, hasClean: true, knownChords: item.chords, knownTempos: item.tempos), data)
        }
    }
}

import XCTest
@testable import Core

final class LayoutMapTests: XCTestCase {
    private func fixture(_ name: String) throws -> Sheet {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Fixtures/\(name).json")
        return try JSONDecoder().decode(Sheet.self, from: Data(contentsOf: url))
    }

    // MARK: Аркуш не змінився

    /// Значення зафіксовано на `ScoreLayout.pages(for:)` до фази 4 (коміт 479f69c).
    func testLayoutMarksUnchanged() throws {
        struct Expected {
            let name: String
            let counts: [Int]
            let checksum: Double
            let first: Mark
            let last: Mark
        }
        let expected: [Expected] = [
            Expected(name: "sample", counts: [343], checksum: 21466662.354,
                     first: .text("Проба пера", CGPoint(x: 297.64, y: 55.599999999999994), size: 17.599999999999994, bold: true, anchor: .middle),
                     last: .text("C", CGPoint(x: 71.6, y: 730.2175), size: 11.199999999999998, bold: true, anchor: .start)),
            Expected(name: "all-marks", counts: [194], checksum: 13625649.63,
                     first: .text("Усі знаки", CGPoint(x: 297.64, y: 55.0), size: 17.0, bold: true, anchor: .middle),
                     last: .text("Gmaj7", CGPoint(x: 322.64000000000004, y: 661.6514285714286), size: 14.0, bold: true, anchor: .start)),
            // `g-blues.json` не відстежується git (.gitignore), тож третьою фікстурою служить `blues-shuffle.json`.
            Expected(name: "blues-shuffle", counts: [521], checksum: 24294074.061,
                     first: .text("Shuffle in G", CGPoint(x: 297.64, y: 60.0), size: 22.0, bold: true, anchor: .middle),
                     last: .text("Shuffle feel: play eighths swung.", CGPoint(x: 38.0, y: 728.0), size: 10.0, bold: false, anchor: .start)),
        ]
        for e in expected {
            let pages = ScoreLayout.pages(for: try fixture(e.name))
            XCTAssertEqual(pages.map(\.count), e.counts, e.name)
            XCTAssertEqual(LayoutFingerprint.checksum(pages), e.checksum, accuracy: 0.01, e.name)
            XCTAssertEqual(pages.first?.first, e.first, e.name)
            XCTAssertEqual(pages.last?.last, e.last, e.name)
        }

        // Кілька сторінок: той самий шлях розбиття на сторінки.
        var long = try fixture("sample")
        long.pieces = Array(repeating: long.pieces[0], count: 4)
        let pages = ScoreLayout.pages(for: long)
        XCTAssertEqual(pages.map(\.count), [343, 343, 343, 343])
        XCTAssertEqual(LayoutFingerprint.checksum(pages), 87932510.878, accuracy: 0.01)
    }
}

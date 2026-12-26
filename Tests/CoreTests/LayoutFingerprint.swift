import CoreGraphics
@testable import Core

/// Toolchain-stable fingerprint of laid-out marks: every coordinate, width and size, weighted by position.
enum LayoutFingerprint {
    static func numbers(_ mark: Mark) -> [CGFloat] {
        func pt(_ p: CGPoint) -> [CGFloat] { [p.x, p.y] }
        func rc(_ r: CGRect) -> [CGFloat] { [r.minX, r.minY, r.width, r.height] }
        switch mark {
        case let .line(a, b, w): return [1] + pt(a) + pt(b) + [w]
        case let .fill(r, white): return [2] + rc(r) + [white ? 1 : 0]
        case let .frame(r, radius, w): return [3] + rc(r) + [radius, w]
        case let .ellipse(r): return [4] + rc(r)
        case let .path(steps, w):
            return [5, w ?? -1] + steps.flatMap { step -> [CGFloat] in
                switch step {
                case let .move(p): return [1] + pt(p)
                case let .line(p): return [2] + pt(p)
                case let .curve(a, b, c): return [3] + pt(a) + pt(b) + pt(c)
                case .close: return [4]
                }
            }
        case let .text(t, p, size, bold, anchor):
            let a: CGFloat = switch anchor { case .start: 0; case .middle: 1; case .end: 2 }
            return [6, CGFloat(t.unicodeScalars.reduce(0) { $0 + Int($1.value) })] + pt(p) + [size, bold ? 1 : 0, a]
        }
    }

    /// Weighted sum rounded to 1e-3 so that it does not depend on float printing.
    static func checksum(_ pages: [[Mark]]) -> Double {
        var sum = 0.0
        var k = 0
        for page in pages {
            for mark in page {
                for n in numbers(mark) {
                    k += 1
                    sum += Double(n) * Double(k % 97 + 1)
                }
            }
        }
        return (sum * 1000).rounded() / 1000
    }
}

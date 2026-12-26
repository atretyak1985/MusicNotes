import CoreGraphics
import Foundation

public enum Anchor: Sendable { case start, middle, end }

public enum PathStep: Equatable, Sendable {
    case move(CGPoint)
    case line(CGPoint)
    case curve(CGPoint, CGPoint, CGPoint)
    case close
}

/// Примітиви малювання. Розкладка не залежить від UIKit, тому її можна перевіряти окремо.
public enum Mark: Equatable, Sendable {
    case line(CGPoint, CGPoint, width: CGFloat)
    case fill(CGRect, white: Bool)
    case frame(CGRect, radius: CGFloat, width: CGFloat)
    case ellipse(CGRect)
    case path([PathStep], width: CGFloat?)   // nil — залити
    case text(String, CGPoint, size: CGFloat, bold: Bool, anchor: Anchor) // точка — базова лінія

    func moved(_ dx: CGFloat, _ dy: CGFloat, scale s: CGFloat) -> Mark {
        func p(_ q: CGPoint) -> CGPoint { CGPoint(x: q.x * s + dx, y: q.y * s + dy) }
        func r(_ q: CGRect) -> CGRect {
            CGRect(x: q.minX * s + dx, y: q.minY * s + dy, width: q.width * s, height: q.height * s)
        }
        switch self {
        case let .line(a, b, w): return .line(p(a), p(b), width: w * s)
        case let .fill(q, white): return .fill(r(q), white: white)
        case let .frame(q, radius, w): return .frame(r(q), radius: radius * s, width: w * s)
        case let .ellipse(q): return .ellipse(r(q))
        case let .path(steps, w):
            return .path(steps.map {
                switch $0 {
                case let .move(a): return .move(p(a))
                case let .line(a): return .line(p(a))
                case let .curve(a, b, c): return .curve(p(a), p(b), p(c))
                case .close: return .close
                }
            }, width: w.map { $0 * s })
        case let .text(t, q, size, bold, anchor):
            return .text(t, p(q), size: size * s, bold: bold, anchor: anchor)
        }
    }
}

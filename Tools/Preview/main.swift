import Core
import Foundation

// swift run Preview sheet.json out  →  out-1.svg, out-2.svg…
let args = CommandLine.arguments
guard args.count == 3 else { fatalError("Preview <sheet.json> <префікс>") }
let sheet = try JSONDecoder().decode(Sheet.self, from: Data(contentsOf: URL(fileURLWithPath: args[1])))

func esc(_ s: String) -> String {
    s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
}
func path(_ steps: [PathStep]) -> String {
    steps.map {
        switch $0 {
        case let .move(p): "M\(p.x) \(p.y)"
        case let .line(p): "L\(p.x) \(p.y)"
        case let .curve(a, b, c): "C\(a.x) \(a.y) \(b.x) \(b.y) \(c.x) \(c.y)"
        case .close: "Z"
        }
    }.joined()
}
func svg(_ mark: Mark) -> String {
    switch mark {
    case let .line(a, b, w): return "<line x1='\(a.x)' y1='\(a.y)' x2='\(b.x)' y2='\(b.y)' stroke='black' stroke-width='\(w)'/>"
    case let .fill(r, white): return "<rect x='\(r.minX)' y='\(r.minY)' width='\(r.width)' height='\(r.height)' fill='\(white ? "white" : "black")'/>"
    case let .frame(r, q, w): return "<rect x='\(r.minX)' y='\(r.minY)' width='\(r.width)' height='\(r.height)' rx='\(q)' fill='none' stroke='black' stroke-width='\(w)'/>"
    case let .ellipse(r): return "<ellipse cx='\(r.midX)' cy='\(r.midY)' rx='\(r.width / 2)' ry='\(r.height / 2)'/>"
    case let .path(s, w): return "<path d='\(path(s))' " + (w.map { "fill='none' stroke='black' stroke-width='\($0)'" } ?? "fill='black'") + "/>"
    case let .text(t, p, size, bold, anchor):
        return "<text x='\(p.x)' y='\(p.y)' font-family='Liberation Sans, Arial' font-size='\(size)' font-weight='\(bold ? 700 : 400)' text-anchor='\(anchor)'>\(esc(t))</text>"
    }
}
let size = ScoreLayout.pageSize
for (i, page) in ScoreLayout.pages(for: sheet).enumerated() {
    let body = page.map(svg).joined(separator: "\n")
    let doc = "<svg xmlns='http://www.w3.org/2000/svg' width='\(size.width)' height='\(size.height)'><rect width='100%' height='100%' fill='white'/>\(body)</svg>"
    try doc.write(toFile: "\(args[2])-\(i + 1).svg", atomically: true, encoding: .utf8)
}
print("Сторінок: \(ScoreLayout.pages(for: sheet).count)")

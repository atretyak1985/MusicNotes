import PDFKit
import UIKit

enum PDFRenderer {
    private static let page = CGRect(origin: .zero, size: ScoreLayout.pageSize)

    static func pdf(sheet: Sheet) -> Data { pdf(pages: ScoreLayout.pages(for: sheet)) }

    static func pdf(pages: [[Mark]]) -> Data {
        UIGraphicsPDFRenderer(bounds: page).pdfData { context in
            for marks in pages {
                context.beginPage()
                marks.forEach { draw($0, in: context.cgContext) }
            }
        }
    }

    /// Фото рукопису, кожне вписане в окремий аркуш А4, у заданому порядку.
    static func pdf(images: [UIImage]) -> Data {
        UIGraphicsPDFRenderer(bounds: page).pdfData { context in
            let area = page.insetBy(dx: 14, dy: 14)
            for image in images where image.size.width > 0 && image.size.height > 0 {
                context.beginPage()
                let scale = min(area.width / image.size.width, area.height / image.size.height)
                let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
                image.draw(in: CGRect(x: area.midX - size.width / 2, y: area.midY - size.height / 2,
                                      width: size.width, height: size.height))
            }
        }
    }

    /// Увесь блокнот одним файлом зі змістом на початку.
    static func book(_ items: [(title: String, document: PDFDocument)]) -> Data? {
        var start = ContentsLayout.pageCount(for: items.count) + 1
        var starts: [Int] = []
        for item in items {
            starts.append(start)
            start += item.document.pageCount
        }
        guard let book = PDFDocument(data: pdf(pages: ContentsLayout.pages(titles: items.map(\.title), starts: starts))) else { return nil }
        for item in items {
            for index in 0..<item.document.pageCount {
                if let copy = item.document.page(at: index)?.copy() as? PDFPage { book.insert(copy, at: book.pageCount) }
            }
        }
        return book.dataRepresentation()
    }

    /// PDF малюється чорним системним шрифтом; вигляд «Екран» передає свій колір і шрифт.
    static func draw(_ mark: Mark, in context: CGContext, color: UIColor = .black,
                     font makeFont: (CGFloat, Bool) -> UIFont = { .systemFont(ofSize: $0, weight: $1 ? .bold : .regular) }) {
        context.setStrokeColor(color.cgColor)
        context.setFillColor(color.cgColor)
        switch mark {
        case let .line(a, b, width):
            context.setLineWidth(width)
            context.move(to: a)
            context.addLine(to: b)
            context.strokePath()
        case let .fill(rect, white):
            if white { context.setFillColor(UIColor.white.cgColor) }
            context.fill(rect)
        case let .frame(rect, radius, width):
            context.setLineWidth(width)
            context.addPath(UIBezierPath(roundedRect: rect, cornerRadius: radius).cgPath)
            context.strokePath()
        case let .ellipse(rect):
            context.fillEllipse(in: rect)
        case let .path(steps, width):
            for step in steps {
                switch step {
                case let .move(p): context.move(to: p)
                case let .line(p): context.addLine(to: p)
                case let .curve(a, b, end): context.addCurve(to: end, control1: a, control2: b)
                case .close: context.closePath()
                }
            }
            if let width {
                context.setLineWidth(width)
                context.strokePath()
            } else {
                context.fillPath()
            }
        case let .text(text, point, size, bold, anchor):
            let font = makeFont(size, bold)
            let string = NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: color])
            var x = point.x
            switch anchor {
            case .start: break
            case .middle: x -= string.size().width / 2
            case .end: x -= string.size().width
            }
            string.draw(at: CGPoint(x: x, y: point.y - font.ascender))
        }
    }
}

extension UIImage {
    /// JPEG для зберігання й розпізнавання: правильно повернутий, до 2576 px по довгій стороні
    /// (більше Claude однаково зменшує).
    func notebookJPEG() -> Data? {
        let pixels = CGSize(width: size.width * scale, height: size.height * scale)
        guard pixels.width > 0, pixels.height > 0 else { return nil }
        let ratio = min(1, 2576 / max(pixels.width, pixels.height))
        let target = CGSize(width: (pixels.width * ratio).rounded(), height: (pixels.height * ratio).rounded())
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: target, format: format).jpegData(withCompressionQuality: 0.85) { _ in
            draw(in: CGRect(origin: .zero, size: target))
        }
    }
}

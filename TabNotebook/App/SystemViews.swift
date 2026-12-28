import PDFKit
import SwiftUI
import VisionKit

/// Системний сканер документів: сам знаходить краї аркуша й вирівнює його.
struct DocumentScanner: UIViewControllerRepresentable {
    static var isSupported: Bool { VNDocumentCameraViewController.isSupported }
    let onFinish: ([UIImage]) -> Void
    let onFailure: (Error) -> Void

    func makeUIViewController(context: Context) -> VNDocumentCameraViewController {
        let controller = VNDocumentCameraViewController()
        controller.delegate = context.coordinator
        return controller
    }

    func updateUIViewController(_ controller: VNDocumentCameraViewController, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, VNDocumentCameraViewControllerDelegate {
        let parent: DocumentScanner
        init(_ parent: DocumentScanner) { self.parent = parent }

        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFinishWith scan: VNDocumentCameraScan) {
            parent.onFinish((0..<scan.pageCount).map(scan.imageOfPage))
        }

        func documentCameraViewControllerDidCancel(_ controller: VNDocumentCameraViewController) { parent.onFinish([]) }

        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFailWithError error: Error) {
            parent.onFailure(error)
        }
    }
}

/// PDFView не завжди перераховує масштаб, коли Duo згинають: аркуш лишається дрібним. Тому вписуємо його самі.
final class FittingPDFView: PDFView {
    private var fittedSize = CGSize.zero

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.size != fittedSize else { return }
        fittedSize = bounds.size
        // Під час самої розкладки PDFKit ще повертає старий масштаб, правильний буде лише після неї.
        DispatchQueue.main.async { [weak self] in
            guard let self, autoScales else { return }
            autoScales = false
            autoScales = true
        }
    }
}

struct PDFPreview: UIViewRepresentable {
    let document: PDFDocument
    /// Програвач і карта аркуша. Задані обидва лише для чистого аркуша: тоді поверх PDF лежить `PlaybackOverlay`
    /// з курсором і циклом. Без них (рукопис) — звичайний перегляд.
    var playback: PlaybackController?
    var map: LayoutMap?
    var loops: [LoopRange] = []
    var turner: ScreenTurner?

    func makeCoordinator() -> PDFSurface { PDFSurface() }

    func makeUIView(context: Context) -> PDFView {
        let view = FittingPDFView()
        view.displayMode = .singlePageContinuous
        view.backgroundColor = Theme.ground
        view.autoScales = true   // перераховує масштаб, коли екран складають чи повертають
        view.document = document
        updateOverlay(on: view, context: context)
        return view
    }

    func updateUIView(_ view: PDFView, context: Context) {
        if view.document !== document {
            view.document = document
            view.autoScales = true
        }
        updateOverlay(on: view, context: context)
    }

    static func dismantleUIView(_ view: PDFView, coordinator: PDFSurface) { coordinator.detach() }

    /// Шар лише додається поверх `FittingPDFView`: масштабування самого PDFView не змінюється.
    private func updateOverlay(on view: PDFView, context: Context) {
        turner?.view = view
        let surface = context.coordinator
        if let playback, let map {
            surface.overlay.controller = playback
            surface.overlay.map = map
            surface.overlay.loops = loops
            surface.attach(to: view)
        } else {
            surface.detach()
        }
    }
}

struct ShareItem: Identifiable {
    let url: URL
    var id: URL { url }
}

/// Поширення, збереження у Файли та друк.
struct ShareSheet: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

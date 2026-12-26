import Observation
import PDFKit
import UIKit

/// Прозорий шар поверх `FittingPDFView` (D-4): курсор, підсвічування виділеного циклу, тап по такту,
/// довге натискання з перетягуванням і автоскрол.
///
/// Сам шар не приймає дотиків (`isUserInteractionEnabled = false`): жести стоять на `PDFView`, тож прокрутка
/// й масштаб лишаються звичайними. Курсор і виділення перераховуються щоразу з нуля, без кешу:
/// щокадру під час гри (`CADisplayLink`), а також на зміну масштабу, прокрутку, розкладку (складання Duo)
/// і зміну стану програвача.
@MainActor
final class PlaybackOverlay: UIView, UIGestureRecognizerDelegate {
    /// Програвач сторінки; позиція й виділення беруться з нього.
    var controller: PlaybackController? {
        didSet {
            guard controller !== oldValue else { return }
            observeController()
            refresh()
        }
    }

    /// Карта чистого аркуша, з якого зроблено PDF.
    var map: LayoutMap? {
        didSet {
            guard map != oldValue else { return }
            refresh()
        }
    }

    /// `PlaybackController` грає першу п'єсу аркуша (`sheet.pieces.first`), тож такти інших п'єс не відповідають на жести.
    private let piece = 0
    /// Відступ навколо рядка, до якого прокручується аркуш.
    private let scrollPadding: CGFloat = 24

    private weak var pdfView: PDFView?
    private weak var scrollView: UIScrollView?
    private let cursorLayer = CALayer()
    private let selectionLayer = CAShapeLayer()
    private var displayLink: CADisplayLink?
    private var offsetObservation: NSKeyValueObservation?
    private var scaleObserver: NSObjectProtocol?
    private var tap: UITapGestureRecognizer?
    private var longPress: UILongPressGestureRecognizer?
    /// Довгі натискання самого PDFView (вибір тексту), вимкнені, поки шар показано.
    private var disabledRecognizers: [UIGestureRecognizer] = []
    private var observationGeneration = 0

    private var dragStart: (page: Int, point: CGPoint)?
    /// Діапазон під пальцем під час перетягування; у програвач іде лише на `.ended`.
    private var dragRange: ClosedRange<Int>?
    /// Рядок, для якого вже вирішено про автоскрол: не частіше разу на рядок.
    private var lastLine: LineKey?
    /// Курсор на зупиненому програвачі показується після тапу по такту, навіть якщо це перший такт.
    private var showsIdleCursor = false
    private var lastState: PlaybackController.State?

    private struct LineKey: Equatable {
        var page: Int
        var top: Int
    }

    init() {
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        backgroundColor = .clear
        autoresizingMask = [.flexibleWidth, .flexibleHeight]
        let still: [String: CAAction] = ["position": NSNull(), "bounds": NSNull(), "frame": NSNull(),
                                         "hidden": NSNull(), "path": NSNull(), "backgroundColor": NSNull(),
                                         "fillColor": NSNull()]
        cursorLayer.actions = still
        selectionLayer.actions = still
        cursorLayer.isHidden = true
        layer.addSublayer(selectionLayer)
        layer.addSublayer(cursorLayer)
        applyTint()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    // MARK: Підключення

    /// Ставить шар поверх `pdfView` і підключає жести та спостерігачів. Повторний виклик безпечний:
    /// після зміни документа заново вимикає довгі натискання нового `documentView`.
    func attach(to pdfView: PDFView) {
        if self.pdfView !== pdfView {
            detach()
            self.pdfView = pdfView
            frame = pdfView.bounds
            pdfView.addSubview(self)
            installGestures(on: pdfView)
            scaleObserver = NotificationCenter.default.addObserver(forName: .PDFViewScaleChanged, object: pdfView,
                                                                   queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.refresh() }
            }
        }
        pdfView.bringSubviewToFront(self)
        observeScrolling(in: pdfView)
        disableTextSelection(in: pdfView)
        waitForDoubleTap(in: pdfView)
        refresh()
    }

    /// Знімає шар і все, що він підключив; довгі натискання PDFView знову працюють.
    func detach() {
        stopDisplayLink()
        if let pdfView {
            let own: [UIGestureRecognizer?] = [tap, longPress]
            own.compactMap { $0 }.forEach(pdfView.removeGestureRecognizer)
        }
        tap = nil
        longPress = nil
        disabledRecognizers.forEach { $0.isEnabled = true }
        disabledRecognizers = []
        scrollView?.panGestureRecognizer.isEnabled = true
        offsetObservation = nil
        scrollView = nil
        if let scaleObserver { NotificationCenter.default.removeObserver(scaleObserver) }
        scaleObserver = nil
        dragStart = nil
        dragRange = nil
        lastLine = nil
        pdfView = nil
        removeFromSuperview()
    }

    // MARK: UIView

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil { startDisplayLink() } else { stopDisplayLink() }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        refresh() // складання й розкладання Duo, поворот
    }

    override func tintColorDidChange() {
        super.tintColorDidChange()
        applyTint()
    }

    // MARK: Малювання

    /// Перераховує курсор, виділення й автоскрол з поточного стану. Без кешу (README, Risks).
    private func refresh() {
        guard let pdfView, pdfView.document != nil, let map, let controller,
              let timeline = controller.cursorTimeline else {
            cursorLayer.isHidden = true
            selectionLayer.path = nil
            return
        }

        let path = UIBezierPath()
        if let range = dragRange ?? controller.selection {
            for item in CursorGeometry.selectionRects(range, map: map, piece: piece) {
                if let rect = viewRect(item.rect, page: item.page) { path.append(UIBezierPath(rect: rect)) }
            }
        }
        selectionLayer.path = path.cgPath

        if controller.state == .idle, controller.beat == 0, controller.selection == nil, !showsIdleCursor {
            cursorLayer.isHidden = true
        } else if let cursor = CursorGeometry.cursorRect(beat: controller.beat, timeline: timeline, map: map, piece: piece),
                  let rect = viewRect(cursor.rect, page: cursor.page) {
            cursorLayer.frame = rect
            cursorLayer.isHidden = false
        } else {
            cursorLayer.isHidden = true
        }

        if controller.isActive {
            autoscroll(beat: controller.beat, timeline: timeline, map: map, in: pdfView)
        } else {
            lastLine = nil
        }
    }

    /// Прокручує аркуш до рядка курсора, якщо той не повністю видно (SC-9). Рішення — раз на рядок,
    /// тож аркуш не смикається щокадру й не бореться з пальцем, що прокрутив його вбік.
    private func autoscroll(beat: Double, timeline: Timeline, map: LayoutMap, in pdfView: PDFView) {
        guard let line = CursorGeometry.lineRect(beat: beat, timeline: timeline, map: map, piece: piece) else { return }
        let key = LineKey(page: line.page, top: Int(line.rect.minY.rounded()))
        guard key != lastLine else { return }
        lastLine = key
        guard let shown = viewRect(line.rect, page: line.page), let page = pdfView.document?.page(at: line.page) else { return }
        let visible = convert(pdfView.bounds.inset(by: pdfView.safeAreaInsets), from: pdfView)
        guard CursorGeometry.needsScroll(line: shown, visible: visible) else { return }
        pdfView.go(to: pageRect(line.rect.insetBy(dx: 0, dy: -scrollPadding), page: page, in: pdfView), on: page)
    }

    /// Прямокутник А4 на аркуші `index` → координати цього шару: перевертання y → `PDFView.convert(_:from:)`.
    private func viewRect(_ rect: CGRect, page index: Int) -> CGRect? {
        guard let pdfView, let page = pdfView.document?.page(at: index) else { return nil }
        return convert(pdfView.convert(pageRect(rect, page: page, in: pdfView), from: page), from: pdfView)
    }

    /// Прямокутник А4 → система координат `PDFPage` (початок унизу, з урахуванням зсуву рамки сторінки).
    private func pageRect(_ rect: CGRect, page: PDFPage, in pdfView: PDFView) -> CGRect {
        let box = page.bounds(for: pdfView.displayBox)
        return CursorGeometry.pdfRect(rect, pageHeight: box.height).offsetBy(dx: box.minX, dy: box.minY)
    }

    private func applyTint() {
        cursorLayer.backgroundColor = tintColor.cgColor
        selectionLayer.fillColor = tintColor.withAlphaComponent(0.15).cgColor
    }

    // MARK: Програвач

    /// Стежить за станом і виділенням, а на зупиненому програвачі — і за позицією (тап, кінець п'єси).
    /// Під час гри позицію оновлює `CADisplayLink`, тож щокадрових сповіщень немає.
    private func observeController() {
        observationGeneration += 1
        guard let controller else { return }
        let generation = observationGeneration
        withObservationTracking {
            _ = controller.selection
            if !controller.isActive { _ = controller.beat }
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in self?.controllerChanged(generation) }
        }
    }

    private func controllerChanged(_ generation: Int) {
        guard generation == observationGeneration else { return } // спостереження за попереднім програвачем
        observeController()
        displayLink?.isPaused = !(controller?.isActive ?? false)
        // Кінець п'єси або вихід зі сторінки (гра → idle) знову ховає курсор на початку.
        let state = controller?.state
        if state == .idle, let lastState, lastState != .idle { showsIdleCursor = false }
        lastState = state
        refresh()
    }

    private func startDisplayLink() {
        guard displayLink == nil else { return }
        let link = CADisplayLink(target: self, selector: #selector(step))
        link.isPaused = !(controller?.isActive ?? false)
        link.add(to: .main, forMode: .common)
        displayLink = link
    }

    /// `CADisplayLink` тримає ціль, тож його треба зупинити, коли шар зникає з вікна.
    private func stopDisplayLink() {
        displayLink?.invalidate()
        displayLink = nil
    }

    @objc private func step() {
        controller?.tick()
        refresh()
        if !(controller?.isActive ?? false) { displayLink?.isPaused = true }
    }

    // MARK: Жести

    private func installGestures(on pdfView: PDFView) {
        let tap = UITapGestureRecognizer(target: self, action: #selector(handleTap(_:)))
        tap.cancelsTouchesInView = false
        tap.delegate = self
        let press = UILongPressGestureRecognizer(target: self, action: #selector(handleLongPress(_:)))
        press.minimumPressDuration = 0.3
        press.delegate = self
        pdfView.addGestureRecognizer(tap)
        pdfView.addGestureRecognizer(press)
        self.tap = tap
        longPress = press
    }

    /// Подвійний тап PDFView масштабує аркуш: одинарний тап чекає, поки той не впізнається. Повторюється на кожному
    /// `attach`, бо PDFKit може перебудувати свої жести після зміни документа; повторний `require(toFail:)` безпечний.
    private func waitForDoubleTap(in pdfView: PDFView) {
        guard let tap else { return }
        for case let double as UITapGestureRecognizer in recognizers(in: pdfView) where double.numberOfTapsRequired == 2 {
            tap.require(toFail: double)
        }
    }

    /// Вимикає власні довгі натискання PDFView (вибір тексту), щоб вони не перехоплювали виділення тактів.
    /// Прокрутка й масштаб не чіпаються.
    private func disableTextSelection(in pdfView: PDFView) {
        for recognizer in pdfView.documentView?.gestureRecognizers ?? [] where recognizer is UILongPressGestureRecognizer {
            guard recognizer !== longPress, recognizer.isEnabled else { continue }
            recognizer.isEnabled = false
            disabledRecognizers.append(recognizer)
        }
    }

    private func observeScrolling(in pdfView: PDFView) {
        let found = firstScrollView(in: pdfView)
        guard found !== scrollView else { return }
        scrollView = found
        offsetObservation = found?.observe(\.contentOffset, options: []) { [weak self] _, _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
    }

    @objc private func handleTap(_ gesture: UITapGestureRecognizer) {
        guard gesture.state == .ended, let controller, let map, let at = sheetPoint(gesture) else { return }
        if let hit = map.hit(at: at.point, page: at.page), hit.piece == piece {
            // Позиція переноситься лише на паузі (SC-10); під час гри тап по такту нічого не робить.
            guard !controller.isActive else { return }
            controller.seek(toBar: hit.bar)
            showsIdleCursor = true
        } else {
            controller.selection = nil
        }
        refresh()
    }

    @objc private func handleLongPress(_ gesture: UILongPressGestureRecognizer) {
        guard let controller, let map else { return }
        switch gesture.state {
        case .began:
            guard let at = sheetPoint(gesture), let hit = map.hit(at: at.point, page: at.page), hit.piece == piece else {
                // Довге натискання поза тактом не починає виділення.
                gesture.isEnabled = false
                gesture.isEnabled = true
                return
            }
            dragStart = at
            dragRange = hit.bar...hit.bar
            scrollView?.panGestureRecognizer.isEnabled = false // поки виділяємо, аркуш не їде під пальцем
        case .changed:
            guard let start = dragStart, let at = sheetPoint(gesture),
                  let range = map.bars(from: start, to: at) else { return }
            dragRange = range
        case .ended:
            if let dragRange { controller.selection = dragRange }
            endDrag()
        case .cancelled, .failed:
            endDrag()
        default:
            break
        }
        refresh()
    }

    private func endDrag() {
        dragStart = nil
        dragRange = nil
        scrollView?.panGestureRecognizer.isEnabled = true
    }

    /// Точка жесту → номер аркуша й координати А4 (початок угорі) на ньому.
    private func sheetPoint(_ gesture: UIGestureRecognizer) -> (page: Int, point: CGPoint)? {
        guard let pdfView, let document = pdfView.document else { return nil }
        let location = gesture.location(in: pdfView)
        guard let page = pdfView.page(for: location, nearest: true) else { return nil }
        let box = page.bounds(for: pdfView.displayBox)
        let point = pdfView.convert(location, to: page)
        let a4 = CursorGeometry.a4Point(CGPoint(x: point.x - box.minX, y: point.y - box.minY), pageHeight: box.height)
        return (document.index(for: page), a4)
    }

    // MARK: UIGestureRecognizerDelegate

    /// Тап не заважає власним тапам PDFView. Довге натискання — виключне: коли воно почалося, прокрутка не стартує.
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
        gestureRecognizer === tap
    }

    // MARK: Пошук у дереві PDFView

    private func recognizers(in view: UIView) -> [UIGestureRecognizer] {
        (view.gestureRecognizers ?? []) + view.subviews.filter { $0 !== self }.flatMap(recognizers(in:))
    }

    private func firstScrollView(in view: UIView) -> UIScrollView? {
        for subview in view.subviews where subview !== self {
            if let scroll = subview as? UIScrollView { return scroll }
            if let nested = firstScrollView(in: subview) { return nested }
        }
        return nil
    }
}

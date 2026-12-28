import Observation
import PDFKit
import UIKit

/// Аркуш, поверх якого лежать курсор і цикл: вигляд «Екран» (`SheetScrollView`) або PDF А4 (`PDFSurface`).
/// Координати карти (`LayoutMap`) переводяться в координати `host`.
@MainActor
protocol SheetSurface: AnyObject {
    /// Куди ставиться шар і де стоять жести.
    var host: UIView { get }
    var scroll: UIScrollView? { get }
    /// На якому місці серед шарів `host` лежить ділянка циклу; `nil` — напівпрозоро поверх нот.
    var regionLayerIndex: UInt32? { get }
    func viewRect(_ rect: CGRect, page: Int) -> CGRect?
    func sheetPoint(_ location: CGPoint) -> (page: Int, point: CGPoint)?
    /// Видима частина аркуша в координатах `host`.
    var visibleRect: CGRect { get }
    /// Прокручує аркуш до рядка, якщо той не повністю видно.
    func reveal(_ rect: CGRect, page: Int)
}

/// Шар поверх аркуша (D-4): курсор-рамка, ділянка циклу з ручками, тап і подвійний тап по такту, довге натискання
/// з перетягуванням і автоскрол.
///
/// Дотики приймають лише ручки циклу; решта жестів стоїть на `host`, тож прокрутка й масштаб лишаються звичайними.
/// Усе перераховується щоразу з нуля, без кешу: щокадру під час гри (`CADisplayLink`), а також на зміну масштабу,
/// прокрутку, розкладку (складання Duo) і зміну стану програвача.
@MainActor
final class PlaybackOverlay: UIView, UIGestureRecognizerDelegate {
    /// Програвач сторінки; позиція й виділення беруться з нього.
    var controller: PlaybackController? {
        didSet {
            guard controller !== oldValue else { return }
            lastSelection = controller?.selection
            focus = .cursor
            observeController()
            refresh()
        }
    }

    var map: LayoutMap? {
        didSet {
            guard map != oldValue else { return }
            lastLine = nil
            refresh()
        }
    }

    /// Збережені цикли сторінки: звідси назва в підписі.
    var loops: [LoopRange] = [] {
        didSet { if loops != oldValue { refresh() } }
    }

    /// `PlaybackController` грає першу п'єсу аркуша (`sheet.pieces.first`), тож такти інших п'єс не відповідають на жести.
    private let piece = 0

    private weak var surface: (any SheetSurface)?
    private let regionLayer = CAShapeLayer()
    private let cursorLayer = CAShapeLayer()
    private let tagLabel = LoopTag()
    private let startHandle = LoopHandle(edge: .start), endHandle = LoopHandle(edge: .end)
    var handles: [UIView] { [startHandle, endHandle] }

    private var displayLink: CADisplayLink?
    private var tap: UITapGestureRecognizer?
    private var longPress: UILongPressGestureRecognizer?
    /// Поточний дотик: коли почався і чи припав на такт.
    private var touch = (time: TimeInterval(0), onBar: false)
    /// Останній тап по такту й чи грала тоді музика: наступний може зробити його подвійним.
    private var firstTap: (tap: BarTap, playing: Bool)?
    /// Власні подвійні тапи PDFView (масштаб).
    var zoomTaps: [UITapGestureRecognizer] = []
    private var observationGeneration = 0

    private var dragStart: (page: Int, point: CGPoint)?
    /// Діапазон під пальцем під час перетягування; у програвач іде лише на `.ended`.
    private var dragRange: ClosedRange<Int>?
    private var edgeDrag: EdgeDrag?
    private let haptics = UISelectionFeedbackGenerator()
    /// Рядок, для якого вже вирішено про автоскрол: не частіше разу на рядок.
    private var lastLine: LineKey?
    /// Курсор на зупиненому програвачі показується після тапу по такту, навіть якщо це перший такт.
    private var showsIdleCursor = false
    private var lastState: PlaybackController.State?
    /// Що людина вибрала останнім: ноту чи цикл. Саме це має лишатися видимим над панеллю керування.
    private var focus = Focus.cursor
    private var lastSelection: ClosedRange<Int>?
    /// Розмір видимої частини аркуша під час останньої розкладки.
    private var shownSize = CGSize.zero
    private var pendingReveal: Task<Void, Never>?
    private var lastReveal: CFTimeInterval = -.infinity

    private enum Focus { case cursor, loop }

    private struct LineKey: Equatable {
        var page: Int
        var top: Int
    }

    private struct EdgeDrag {
        var edge: LoopEdge
        /// Від точки дотику до краю циклу: ручка не стрибає під палець.
        var grab: CGPoint
        /// Палець у вікні: під час автоскролу він стоїть, а аркуш їде.
        var finger: CGPoint
        var link: CADisplayLink
    }

    init() {
        super.init(frame: .zero)
        backgroundColor = .clear
        autoresizingMask = [.flexibleWidth, .flexibleHeight]
        let still: [String: CAAction] = ["position": NSNull(), "bounds": NSNull(), "frame": NSNull(), "hidden": NSNull(),
                                         "path": NSNull(), "strokeColor": NSNull(), "fillColor": NSNull(), "lineWidth": NSNull()]
        cursorLayer.actions = still
        regionLayer.actions = still
        cursorLayer.fillColor = nil
        cursorLayer.isHidden = true
        layer.addSublayer(cursorLayer)
        addSubview(tagLabel)
        for handle in [startHandle, endHandle] {
            let pan = UIPanGestureRecognizer(target: self, action: #selector(handleEdge(_:)))
            pan.maximumNumberOfTouches = 1
            handle.addGestureRecognizer(pan)
            handle.pan = pan
            handle.onStep = { [weak self] in self?.step(handle.edge, by: $0) }
            addSubview(handle)
        }
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (view: PlaybackOverlay, _: UITraitCollection) in view.refresh() }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// Лише ручки перехоплюють дотик.
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let hit = super.hitTest(point, with: event)
        return hit is LoopHandle ? hit : nil
    }

    // MARK: Підключення

    /// Ставить шар на `surface` і підключає жести. Повторний виклик безпечний.
    func attach(to surface: any SheetSurface) {
        let host = surface.host
        if superview !== host {
            detach()
            frame = host.bounds
            host.addSubview(self)
            if let index = surface.regionLayerIndex { host.layer.insertSublayer(regionLayer, at: index) } else { layer.insertSublayer(regionLayer, at: 0) }
            installGestures(on: host)
        }
        self.surface = surface
        host.bringSubviewToFront(self)
        // Перетягування ручки не прокручує аркуш.
        for handle in [startHandle, endHandle] {
            if let pan = handle.pan { surface.scroll?.panGestureRecognizer.require(toFail: pan) }
        }
        refresh()
    }

    /// Знімає шар і все, що він підключив.
    func detach() {
        stopDisplayLink()
        endDrag()
        endEdgeDrag()
        pendingReveal?.cancel()
        pendingReveal = nil
        shownSize = .zero
        [tap, longPress].compactMap { $0 }.forEach { $0.view?.removeGestureRecognizer($0) }
        tap = nil
        longPress = nil
        firstTap = nil
        zoomTaps = []
        lastLine = nil
        surface = nil
        regionLayer.removeFromSuperlayer()
        removeFromSuperview()
    }

    // MARK: UIView

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil { startDisplayLink() } else { stopDisplayLink() }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        viewportChanged()
        refresh() // складання й розкладання Duo, поворот
    }

    // MARK: Малювання

    /// Перераховує курсор, цикл й автоскрол з поточного стану.
    func refresh() {
        guard let surface, let map, let controller, let timeline = controller.cursorTimeline else {
            cursorLayer.isHidden = true
            regionLayer.path = nil
            [startHandle, endHandle, tagLabel].forEach { $0.isHidden = true }
            return
        }
        drawLoop(dragRange ?? controller.selection, map: map, surface: surface)

        if controller.state == .idle, controller.beat == 0, controller.selection == nil, !showsIdleCursor {
            cursorLayer.isHidden = true
        } else if let column = CursorGeometry.columnRect(beat: controller.beat, timeline: timeline, map: map, piece: piece),
                  let rect = surface.viewRect(column.rect, page: column.page),
                  let staff = CursorGeometry.lineRect(beat: controller.beat, timeline: timeline, map: map, piece: piece),
                  let shownStaff = surface.viewRect(staff.rect, page: staff.page) {
            cursorLayer.path = Self.pill(x: rect.midX, top: rect.minY, bottom: rect.maxY, unit: shownStaff.height)
            cursorLayer.lineWidth = max(1.5, shownStaff.height * 0.036)
            cursorLayer.strokeColor = Theme.accent.resolvedColor(with: traitCollection).cgColor
            cursorLayer.isHidden = false
        } else {
            cursorLayer.isHidden = true
        }

        if controller.isActive, edgeDrag == nil {
            autoscroll(beat: controller.beat, timeline: timeline, map: map, surface: surface)
        } else {
            lastLine = nil
        }
    }

    /// Рамка навколо цифр з вістрям унизу, без заливки. `unit` — висота нотоносця на екрані.
    private static func pill(x: CGFloat, top: CGFloat, bottom: CGFloat, unit: CGFloat) -> CGPath {
        let half = unit * 0.2, y0 = top - unit * 0.1, y1 = bottom - unit * 0.05, tip = unit * 0.13
        let path = UIBezierPath()
        path.move(to: CGPoint(x: x - half, y: y0 + half))
        path.addArc(withCenter: CGPoint(x: x, y: y0 + half), radius: half, startAngle: .pi, endAngle: 0, clockwise: true)
        path.addLine(to: CGPoint(x: x + half, y: y1 - half * 0.5))
        path.addQuadCurve(to: CGPoint(x: x + half * 0.55, y: y1 + tip * 0.25), controlPoint: CGPoint(x: x + half, y: y1))
        path.addLine(to: CGPoint(x: x, y: y1 + tip))
        path.addLine(to: CGPoint(x: x - half * 0.55, y: y1 + tip * 0.25))
        path.addQuadCurve(to: CGPoint(x: x - half, y: y1 - half * 0.5), controlPoint: CGPoint(x: x - half, y: y1))
        path.close()
        return path.cgPath
    }

    private func drawLoop(_ range: ClosedRange<Int>?, map: LayoutMap, surface: any SheetSurface) {
        let regions = range.map { CursorGeometry.regionRects($0, map: map, piece: piece) } ?? []
        let rects = regions.compactMap { surface.viewRect($0.rect, page: $0.page) }
        let path = UIBezierPath()
        rects.forEach { path.append(UIBezierPath(rect: $0)) }
        regionLayer.path = path.cgPath
        // Поверх PDF — той самий відтінок, але прозорий, щоб ноти лишалися видними.
        let fill = surface.regionLayerIndex == nil ? Theme.ink.withAlphaComponent(0.09) : Theme.loop
        regionLayer.fillColor = fill.resolvedColor(with: traitCollection).cgColor
        guard let range, let first = rects.first, let last = rects.last else {
            [startHandle, endHandle, tagLabel].forEach { $0.isHidden = true }
            return
        }
        startHandle.place(x: first.minX, in: first, bar: range.lowerBound)
        endHandle.place(x: last.maxX, in: last, bar: range.upperBound)
        // Посеред рядка вушко кінця лежить усередині циклу: назовні воно закрило б першу ноту наступного такту.
        let end = map.boxes(bar: range.upperBound, piece: piece).last, next = map.boxes(bar: range.upperBound + 1, piece: piece).first
        endHandle.tabInside = end != nil && next != nil && end?.page == next?.page && abs((end?.rect.minY ?? 0) - (next?.rect.minY ?? 0)) < 0.001
        // На А4 між рядками немає місця: підпис закривав би акорди, тож він з'являється лише під час перетягування.
        tagLabel.isHidden = surface.regionLayerIndex == nil && dragRange == nil
        tagLabel.show(name(of: range), numbers: Self.numbers(range), maxWidth: min(260, bounds.width - 8))
        // Під першим рядком циклу: номерів тактів і акордів там немає.
        var bottom = first.maxY
        if let outer = map.boxes(bar: range.lowerBound, piece: piece).first?.outer, let page = regions.first?.page,
           let shown = surface.viewRect(outer, page: page) { bottom = max(bottom, shown.maxY) }
        let size = tagLabel.intrinsicContentSize
        tagLabel.frame = CGRect(x: min(first.minX, max(4, bounds.width - size.width - 4)), y: bottom, width: size.width, height: size.height)
    }

    private func name(of range: ClosedRange<Int>) -> String {
        loops.first { $0.firstBar...$0.lastBar == range }?.name ?? "Цикл"
    }

    static func numbers(_ range: ClosedRange<Int>) -> String {
        range.count == 1 ? "\(range.lowerBound + 1)" : "\(range.lowerBound + 1)–\(range.upperBound + 1)"
    }

    /// Прокручує аркуш до рядка курсора (SC-9). Рішення — раз на рядок, тож аркуш не смикається щокадру
    /// й не бореться з пальцем, що прокрутив його вбік.
    private func autoscroll(beat: Double, timeline: Timeline, map: LayoutMap, surface: any SheetSurface) {
        guard let line = CursorGeometry.lineRect(beat: beat, timeline: timeline, map: map, piece: piece) else { return }
        let key = LineKey(page: line.page, top: Int(line.rect.minY.rounded()))
        guard key != lastLine else { return }
        lastLine = key
        surface.reveal(outerRow(line.rect, page: line.page, map: map), page: line.page)
    }

    /// Увесь рядок разом з акордами й смугою тривалостей.
    private func outerRow(_ staff: CGRect, page: Int, map: LayoutMap) -> CGRect {
        map.bars.values.joined().filter { $0.page == page && abs($0.rect.minY - staff.minY) < 0.001 }
            .compactMap(\.outer).reduce(staff) { $0.union($1) }
    }

    // MARK: Вибране місце

    /// Видима частина аркуша змінила розмір. Якщо панель керування закрила вибрану ноту чи початок циклу, аркуш прокручується до них.
    /// Місце, яке людина сама прокрутила геть ще до цього, лишається там, де є.
    func viewportChanged() {
        guard let surface else { return }
        let visible = surface.visibleRect, before = shownSize
        guard visible.size != before else { return }
        shownSize = visible.size
        guard before.width == visible.width, visible.height < before.height, let row = focusRow else { return }
        let wasShown = CursorGeometry.showsRow(row.shown, visible: CGRect(origin: visible.origin, size: before))
        // Аркуш ще їде до вибраного місця, а висота вже інша: кінцеву точку треба порахувати заново.
        let moving = CACurrentMediaTime() - lastReveal < 0.5
        guard wasShown || moving || pendingReveal != nil else { return }
        pendingReveal?.cancel()
        // Панель виїжджає кілька кадрів: чекаємо остаточної висоти.
        pendingReveal = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(60))
            guard !Task.isCancelled else { return }
            self?.pendingReveal = nil
            self?.revealFocus()
        }
    }

    /// Прокручує аркуш до вибраної ноти чи початку циклу, якщо їх не видно й аркуша зараз не торкаються.
    private func revealFocus() {
        guard let surface, let row = focusRow, !CursorGeometry.showsRow(row.shown, visible: surface.visibleRect) else { return }
        if let scroll = surface.scroll, scroll.isTracking || scroll.isDecelerating { return }
        guard dragRange == nil else { return }
        lastReveal = CACurrentMediaTime()
        surface.reveal(row.rect, page: row.page)
    }

    /// Рядок вибраної ноти або першого такту циклу: на аркуші та в координатах `host`.
    private var focusRow: (page: Int, rect: CGRect, shown: CGRect)? {
        guard let surface, let map, let controller else { return nil }
        let line: (page: Int, rect: CGRect)?
        if focus == .loop, let bars = controller.selection {
            line = CursorGeometry.lineRect(bar: bars.lowerBound, map: map, piece: piece)
        } else if !cursorLayer.isHidden, let timeline = controller.cursorTimeline {
            line = CursorGeometry.lineRect(beat: controller.beat, timeline: timeline, map: map, piece: piece)
        } else {
            line = nil
        }
        guard let line else { return nil }
        let rect = outerRow(line.rect, page: line.page, map: map)
        return surface.viewRect(rect, page: line.page).map { (line.page, rect, $0) }
    }

    /// Виділення з жесту: палець уже на місці, тож аркуш не рухається.
    private func selectByHand(_ range: ClosedRange<Int>) {
        lastSelection = range
        focus = .loop
        controller?.selection = range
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
        let selection = controller?.selection, chosen = selection != nil && selection != lastSelection
        lastSelection = selection
        if chosen { focus = .loop }
        if controller?.isActive == true { focus = .cursor } // за курсором стежить автоскрол
        refresh()
        if chosen, focus == .loop { revealFocus() }
    }

    private func startDisplayLink() {
        guard displayLink == nil else { return }
        let link = CADisplayLink(target: self, selector: #selector(frameStep))
        link.isPaused = !(controller?.isActive ?? false)
        link.add(to: .main, forMode: .common)
        displayLink = link
    }

    /// `CADisplayLink` тримає ціль, тож його треба зупинити, коли шар зникає з вікна.
    private func stopDisplayLink() {
        displayLink?.invalidate()
        displayLink = nil
    }

    @objc private func frameStep() {
        controller?.tick()
        refresh()
        if !(controller?.isActive ?? false) { displayLink?.isPaused = true }
    }

    /// Позиція на ноту біля `x` (тап) або на початок такту (VoiceOver); під час гри музика йде далі звідти.
    func go(toBar bar: Int, x: CGFloat? = nil) {
        guard let controller else { return }
        controller.seek(toBar: bar, x: x, map: map)
        showsIdleCursor = true
        focus = .cursor
        refresh()
        revealFocus()
    }

    /// Подвійний тап або дія VoiceOver: цикл на одному такті; якщо такт уже в циклі, цикл знімається.
    /// `x` — нота, з якої тоді йде далі музика; без `x` (VoiceOver) вона лишається на своєму місці.
    func toggleLoop(atBar bar: Int, x: CGFloat? = nil) {
        guard let controller else { return }
        if !isLooping(bar: bar) {
            selectByHand(bar...bar)
        } else if let x {
            controller.seek(toBar: bar, x: x, map: map, leavingLoop: true)
            focus = .cursor
        } else {
            controller.selection = nil
        }
        haptics.selectionChanged()
        refresh()
        // Другий дотик зупинив прокрутку, яку почав перший: докручуємо, коли палець піднято.
        DispatchQueue.main.async { [weak self] in self?.revealFocus() }
    }

    func isLooping(bar: Int) -> Bool { controller?.selection?.contains(bar) ?? false }

    // MARK: Жести аркуша

    private func installGestures(on host: UIView) {
        let tap = UITapGestureRecognizer(target: self, action: #selector(handleTap(_:)))
        tap.cancelsTouchesInView = false
        tap.delegate = self
        let press = UILongPressGestureRecognizer(target: self, action: #selector(handleLongPress(_:)))
        press.minimumPressDuration = 0.3
        press.delegate = self
        host.addGestureRecognizer(tap)
        host.addGestureRecognizer(press)
        self.tap = tap
        longPress = press
    }

    func owns(_ gesture: UIGestureRecognizer) -> Bool { gesture === tap || gesture === longPress }

    @objc private func handleTap(_ gesture: UITapGestureRecognizer) {
        guard gesture.state == .ended, let controller, let map, let at = sheetPoint(gesture) else { return }
        let location = gesture.location(in: nil), first = firstTap
        firstTap = nil
        if let first, first.tap.isDoubled(by: location, at: touch.time, scale: scale(page: first.tap.page), map: map, piece: piece) {
            toggleLoop(atBar: first.tap.bar, x: first.tap.point.x)
            // Між двома тапами п'єса могла дограти до кінця.
            if first.playing, controller.state == .idle { controller.play() }
        } else if let hit = map.hit(at: at.point, page: at.page), hit.piece == piece {
            go(toBar: hit.bar, x: at.point.x)
            firstTap = (BarTap(bar: hit.bar, page: at.page, point: at.point, location: location, time: touch.time), controller.isActive)
        } else {
            controller.selection = nil
        }
        refresh()
    }

    /// Скільки точок екрана в одиниці аркуша.
    private func scale(page: Int) -> CGFloat {
        (surface?.viewRect(CGRect(x: 0, y: 0, width: 100, height: 100), page: page)?.width ?? 0) / 100
    }

    @objc private func handleLongPress(_ gesture: UILongPressGestureRecognizer) {
        guard let map else { return }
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
            haptics.selectionChanged()
            surface?.scroll?.panGestureRecognizer.isEnabled = false // поки виділяємо, аркуш не їде під пальцем
        case .changed:
            guard let start = dragStart, let at = sheetPoint(gesture),
                  let range = map.bars(from: start, to: at) else { return }
            update(range)
        case .ended:
            if let dragRange { selectByHand(dragRange) }
            endDrag()
        case .cancelled, .failed:
            endDrag()
        default:
            break
        }
        refresh()
    }

    private func update(_ range: ClosedRange<Int>) {
        guard range != dragRange else { return }
        dragRange = range
        haptics.selectionChanged()
        refresh()
    }

    private func endDrag() {
        guard dragStart != nil else { return }
        dragStart = nil
        dragRange = nil
        surface?.scroll?.panGestureRecognizer.isEnabled = true
    }

    private func sheetPoint(_ gesture: UIGestureRecognizer) -> (page: Int, point: CGPoint)? {
        guard let surface else { return nil }
        return surface.sheetPoint(gesture.location(in: surface.host))
    }

    // MARK: Ручки циклу

    @objc private func handleEdge(_ gesture: UIPanGestureRecognizer) {
        guard let handle = gesture.view as? LoopHandle, let controller, let window else { return }
        switch gesture.state {
        case .began:
            guard let range = controller.selection else { return }
            let touch = gesture.location(in: self), moved = gesture.translation(in: self)
            // Дотик почався раніше, ніж жест упізнався: відступ рахуємо від початкової точки.
            let start = CGPoint(x: touch.x - moved.x, y: touch.y - moved.y)
            let link = CADisplayLink(target: self, selector: #selector(edgeStep(_:)))
            link.add(to: .main, forMode: .common)
            edgeDrag = EdgeDrag(edge: handle.edge, grab: CGPoint(x: handle.frame.midX - start.x, y: handle.frame.midY - start.y),
                                finger: gesture.location(in: window), link: link)
            dragRange = range
            haptics.prepare()
            followFinger()
        case .changed:
            edgeDrag?.finger = gesture.location(in: window)
            followFinger()
        case .ended:
            // Збережений цикл не змінюється: новий діапазон стає незбереженим виділенням.
            if let dragRange { selectByHand(dragRange) }
            endEdgeDrag()
            refresh()
        case .cancelled, .failed:
            endEdgeDrag()
            refresh()
        default:
            break
        }
    }

    private func followFinger() {
        guard let drag = edgeDrag, let range = dragRange, let surface, let map, let window else { return }
        let at = convert(drag.finger, from: window)
        guard let target = surface.sheetPoint(convert(CGPoint(x: at.x + drag.grab.x, y: at.y + drag.grab.y), to: surface.host)) else { return }
        update(map.moving(drag.edge, of: range, to: target.point, page: target.page, piece: piece))
    }

    /// Біля верхнього чи нижнього краю аркуш прокручується сам: що ближче до краю, то швидше.
    @objc private func edgeStep(_ link: CADisplayLink) {
        guard let drag = edgeDrag, let scroll = surface?.scroll, let window else { return }
        let visible = scroll.convert(scroll.bounds.inset(by: scroll.adjustedContentInset), to: window)
        let zone: CGFloat = 56
        let depth: CGFloat = drag.finger.y > visible.maxY - zone ? drag.finger.y - (visible.maxY - zone)
            : drag.finger.y < visible.minY + zone ? drag.finger.y - (visible.minY + zone) : 0
        guard depth != 0 else { return }
        let speed = min(max(depth / zone, -1), 1) * 480
        let top = -scroll.adjustedContentInset.top
        let limit = max(top, scroll.contentSize.height - scroll.bounds.height + scroll.adjustedContentInset.bottom)
        let y = min(max(top, scroll.contentOffset.y + speed * CGFloat(link.targetTimestamp - link.timestamp)), limit)
        guard y != scroll.contentOffset.y else { return }
        scroll.contentOffset.y = y
        followFinger()
    }

    private func endEdgeDrag() {
        edgeDrag?.link.invalidate()
        guard edgeDrag != nil else { return }
        edgeDrag = nil
        dragRange = nil
    }

    /// VoiceOver: край на один такт далі чи ближче.
    private func step(_ edge: LoopEdge, by delta: Int) {
        guard let controller, let range = controller.selection, let map else { return }
        let count = map.bars.filter { $0.value.contains { $0.piece == piece } }.count
        selectByHand(LoopRange.moved(edge, of: range, by: delta, barCount: count))
        refresh()
    }

    // MARK: UIGestureRecognizerDelegate

    /// Довге натискання на ручці не починає нового циклу. Короткий тап по ручці — звичайний тап по такту.
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        if gestureRecognizer === tap {
            // Дотик, що зупиняє прокрутку за інерцією, не переставляє курсор.
            if surface?.scroll?.isDecelerating == true { return false }
            let at = surface.flatMap { $0.sheetPoint(touch.location(in: $0.host)) }
            let hit = at.flatMap { at in map?.hit(at: at.point, page: at.page) }
            self.touch = (touch.timestamp, hit?.piece == piece)
            // На такті подвійний тап відкриває цикл, тож лічильник тапів PDFView скидається з кожним дотиком. Залежність між
            // жестами тут не годиться: поки PDFView чекає другого тапу, наш жест не отримав би нового дотику.
            if self.touch.onBar {
                for zoom in zoomTaps where zoom.isEnabled {
                    zoom.isEnabled = false
                    zoom.isEnabled = true
                }
            }
        }
        return !(gestureRecognizer === longPress && touch.view is LoopHandle)
    }

    /// Тап не заважає власним тапам PDFView. Довге натискання — виключне: коли воно почалося, прокрутка не стартує.
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
        gestureRecognizer === tap
    }

    /// Поза тактами подвійний тап лишається масштабом PDFView, тож одинарний чекає на нього.
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRequireFailureOf other: UIGestureRecognizer) -> Bool {
        gestureRecognizer === tap && !touch.onBar && zoomTaps.contains { $0 === other }
    }
}

// MARK: - Ручка й підпис

/// Край циклу: вертикальна лінія й вушко зі стрілкою всередину. Зона дотику 44 pt завширшки.
private final class LoopHandle: UIView {
    let edge: LoopEdge
    weak var pan: UIPanGestureRecognizer?
    var onStep: (Int) -> Void = { _ in }
    var tabInside = false {
        didSet { if tabInside != oldValue { setNeedsDisplay() } }
    }

    init(edge: LoopEdge) {
        self.edge = edge
        super.init(frame: .zero)
        isOpaque = false
        backgroundColor = .clear
        contentMode = .redraw
        isHidden = true
        isAccessibilityElement = true
        accessibilityTraits = .adjustable
        accessibilityLabel = edge == .start ? "Початок циклу" : "Кінець циклу"
        accessibilityIdentifier = edge == .start ? "loop-start" : "loop-end"
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (view: LoopHandle, _: UITraitCollection) in view.setNeedsDisplay() }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func place(x: CGFloat, in region: CGRect, bar: Int) {
        isHidden = false
        accessibilityValue = "такт \(bar + 1)"
        let frame = CGRect(x: x - 22, y: region.minY, width: 44, height: region.height)
        if self.frame != frame { self.frame = frame }
    }

    /// Дрібний аркуш А4: зона дотику все одно щонайменше 44 pt заввишки.
    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        !isHidden && bounds.insetBy(dx: 0, dy: min(0, (bounds.height - 44) / 2)).contains(point)
    }

    override func accessibilityIncrement() { onStep(1) }
    override func accessibilityDecrement() { onStep(-1) }

    override func draw(_ rect: CGRect) {
        guard let context = UIGraphicsGetCurrentContext() else { return }
        let scale = min(1, bounds.height / 80), inward: CGFloat = edge == .start ? 1 : -1, out = tabInside ? inward : -inward
        let x = bounds.midX, y = bounds.midY, width = 17 * scale, half = 20 * scale
        context.setFillColor(Theme.accent.cgColor)
        let line = max(1.5, 3 * scale)
        context.fill(CGRect(x: x - line / 2, y: 0, width: line, height: bounds.height))
        let tab = UIBezierPath()
        tab.move(to: CGPoint(x: x, y: y - half - 7 * scale))
        tab.addCurve(to: CGPoint(x: x + out * width, y: y - half * 0.45),
                     controlPoint1: CGPoint(x: x, y: y - half), controlPoint2: CGPoint(x: x + out * width, y: y - half))
        tab.addLine(to: CGPoint(x: x + out * width, y: y + half * 0.45))
        tab.addCurve(to: CGPoint(x: x, y: y + half + 7 * scale),
                     controlPoint1: CGPoint(x: x + out * width, y: y + half), controlPoint2: CGPoint(x: x, y: y + half))
        tab.close()
        tab.fill()
        let chevron = UIBezierPath(), cx = x + out * width * 0.5, d = 5.5 * scale
        chevron.move(to: CGPoint(x: cx - inward * d * 0.5, y: y - d))
        chevron.addLine(to: CGPoint(x: cx + inward * d * 0.5, y: y))
        chevron.addLine(to: CGPoint(x: cx - inward * d * 0.5, y: y + d))
        chevron.lineWidth = max(1, 2.4 * scale)
        chevron.lineCapStyle = .round
        chevron.lineJoinStyle = .round
        Theme.onAccent.setStroke()
        chevron.stroke()
    }
}

/// «Соло · 5–6».
private final class LoopTag: UILabel {
    private static let padding = UIEdgeInsets(top: 1, left: 8, bottom: 2, right: 8)

    init() {
        super.init(frame: .zero)
        font = UIFontMetrics(forTextStyle: .footnote).scaledFont(for: .systemFont(ofSize: 14, weight: .semibold), maximumPointSize: 18)
        textColor = Theme.ink
        backgroundColor = Theme.loop
        layer.cornerRadius = 6
        layer.maskedCorners = [.layerMinXMaxYCorner, .layerMaxXMaxYCorner]
        clipsToBounds = true
        isHidden = true
        isAccessibilityElement = false // те саме кажуть ручки
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    private var shown: (name: String, numbers: String, maxWidth: CGFloat)?

    /// Довга назва скорочується, номери тактів видно завжди.
    func show(_ name: String, numbers: String, maxWidth: CGFloat) {
        if let shown, shown == (name, numbers, maxWidth) { return }
        shown = (name, numbers, maxWidth)
        var short = name
        text = "\(name) · \(numbers)"
        while intrinsicContentSize.width > maxWidth, !short.isEmpty {
            short.removeLast()
            text = "\(short.trimmingCharacters(in: .whitespaces))… · \(numbers)"
        }
    }

    override var intrinsicContentSize: CGSize {
        let size = super.intrinsicContentSize
        return CGSize(width: size.width + Self.padding.left + Self.padding.right, height: size.height + Self.padding.top + Self.padding.bottom)
    }

    override func drawText(in rect: CGRect) { super.drawText(in: rect.inset(by: Self.padding)) }
}

// MARK: - PDF

/// Чистий аркуш А4 у `PDFView`: перевертання координат, масштаб і власні жести PDFKit.
@MainActor
final class PDFSurface: SheetSurface {
    let overlay = PlaybackOverlay()
    private weak var pdfView: PDFView?
    private(set) weak var scroll: UIScrollView?
    private var offsetObservation: NSKeyValueObservation?
    private var scaleObserver: NSObjectProtocol?
    /// Довгі натискання й тапи самого PDFView для вибору тексту, вимкнені, поки шар показано.
    private var disabledRecognizers: [UIGestureRecognizer] = []
    /// Відступ навколо рядка, до якого прокручується аркуш.
    private let scrollPadding: CGFloat = 24

    init() { overlay.overrideUserInterfaceStyle = .light } // папір білий і в темній темі

    /// Повторний виклик безпечний: після зміни документа PDFKit перебудовує свої жести, тож їх шукаємо заново.
    func attach(to pdfView: PDFView) {
        if self.pdfView !== pdfView {
            detach()
            self.pdfView = pdfView
            scaleObserver = NotificationCenter.default.addObserver(forName: .PDFViewScaleChanged, object: pdfView, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.overlay.refresh() }
            }
        }
        observeScrolling(in: pdfView)
        overlay.attach(to: self)
        disableTextSelection(in: pdfView)
        overlay.zoomTaps = recognizers(in: pdfView).compactMap { $0 as? UITapGestureRecognizer }.filter { $0.numberOfTapsRequired == 2 }
    }

    func detach() {
        overlay.detach()
        disabledRecognizers.forEach { $0.isEnabled = true }
        disabledRecognizers = []
        offsetObservation = nil
        scroll = nil
        if let scaleObserver { NotificationCenter.default.removeObserver(scaleObserver) }
        scaleObserver = nil
        pdfView = nil
    }

    var host: UIView { pdfView ?? overlay }
    var regionLayerIndex: UInt32? { nil }
    var visibleRect: CGRect { pdfView.map { $0.bounds.inset(by: $0.safeAreaInsets) } ?? .zero }

    func viewRect(_ rect: CGRect, page index: Int) -> CGRect? {
        guard let pdfView, let page = pdfView.document?.page(at: index) else { return nil }
        return pdfView.convert(pageRect(rect, page: page, in: pdfView), from: page)
    }

    func sheetPoint(_ location: CGPoint) -> (page: Int, point: CGPoint)? {
        guard let pdfView, let document = pdfView.document, let page = pdfView.page(for: location, nearest: true) else { return nil }
        let box = page.bounds(for: pdfView.displayBox), point = pdfView.convert(location, to: page)
        return (document.index(for: page), CursorGeometry.a4Point(CGPoint(x: point.x - box.minX, y: point.y - box.minY), pageHeight: box.height))
    }

    func reveal(_ rect: CGRect, page index: Int) {
        guard let pdfView, let shown = viewRect(rect, page: index), let page = pdfView.document?.page(at: index) else { return }
        guard CursorGeometry.needsScroll(line: shown, visible: visibleRect) else { return }
        pdfView.go(to: pageRect(rect.insetBy(dx: 0, dy: -scrollPadding), page: page, in: pdfView), on: page)
    }

    /// Прямокутник А4 → система координат `PDFPage` (початок унизу, з урахуванням зсуву рамки сторінки).
    private func pageRect(_ rect: CGRect, page: PDFPage, in pdfView: PDFView) -> CGRect {
        let box = page.bounds(for: pdfView.displayBox)
        return CursorGeometry.pdfRect(rect, pageHeight: box.height).offsetBy(dx: box.minX, dy: box.minY)
    }

    /// Вимикає вибір тексту в PDFView: довгі натискання перехоплювали б виділення тактів, а тапи тексту чекають на провал
    /// нашого тапу й тримають його зайнятим, поки не мине час подвійного, тож другий тап по такту губився б.
    private func disableTextSelection(in pdfView: PDFView) {
        for recognizer in pdfView.documentView?.gestureRecognizers ?? [] where recognizer is UILongPressGestureRecognizer || recognizer is UITapGestureRecognizer {
            guard !overlay.owns(recognizer), recognizer.isEnabled else { continue }
            recognizer.isEnabled = false
            disabledRecognizers.append(recognizer)
        }
    }

    private func observeScrolling(in pdfView: PDFView) {
        let found = firstScrollView(in: pdfView)
        guard found !== scroll else { return }
        scroll = found
        offsetObservation = found?.observe(\.contentOffset, options: []) { [weak self] _, _ in
            MainActor.assumeIsolated { self?.overlay.refresh() }
        }
    }

    private func recognizers(in view: UIView) -> [UIGestureRecognizer] {
        (view.gestureRecognizers ?? []) + view.subviews.filter { $0 !== overlay }.flatMap(recognizers(in:))
    }

    private func firstScrollView(in view: UIView) -> UIScrollView? {
        for subview in view.subviews where subview !== overlay {
            if let scroll = subview as? UIScrollView { return scroll }
            if let nested = firstScrollView(in: subview) { return nested }
        }
        return nil
    }
}

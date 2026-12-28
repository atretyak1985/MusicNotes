import SwiftUI
import UIKit

/// «Екран»: ноти на всю ширину без полів А4, з вертикальною прокруткою. Назва стоїть над нотами й прокручується разом з ними.
struct SheetView: UIViewRepresentable {
    let title: String
    let piece: Piece
    var playback: PlaybackController?
    var loops: [LoopRange] = []
    /// Підставка: цифри меншають, щоб на висоту вмістилися два рядки.
    var twoRows = false
    /// Такт, позначений бурштином на екрані «Звірити».
    var marked: Int?
    var turner: ScreenTurner?

    func makeUIView(context: Context) -> SheetScrollView { SheetScrollView() }

    func updateUIView(_ view: SheetScrollView, context: Context) {
        view.show(title: title, piece: piece, twoRows: twoRows, marked: marked)
        view.overlay.loops = loops
        view.overlay.controller = playback
        turner?.view = view
    }

    static func dismantleUIView(_ view: SheetScrollView, coordinator: ()) { view.overlay.detach() }
}

final class SheetScrollView: UIScrollView, SheetSurface {
    let overlay = PlaybackOverlay()
    private let titleLabel = UILabel()
    /// Полотно з рядками нот; координати розкладки — це його координати.
    private let canvas = UIView()
    private let markedLayer = CALayer()
    private var piece: Piece?
    private var layout: ScreenLayout?
    private var twoRows = false
    private var marked: Int?
    private var laidSize = CGSize.zero
    private var rowViews: [RowView] = []
    private var barElements: [BarElement] = []

    init() {
        super.init(frame: .zero)
        backgroundColor = Theme.sheet
        alwaysBounceVertical = true
        titleLabel.numberOfLines = 1 // довга назва скорочується трьома крапками, VoiceOver читає її повністю
        titleLabel.textAlignment = .center
        titleLabel.textColor = Theme.ink
        titleLabel.adjustsFontForContentSizeCategory = true
        titleLabel.font = Theme.uiTitle(30, style: .title1)
        titleLabel.accessibilityTraits = .header
        addSubview(titleLabel)
        addSubview(canvas)
        canvas.layer.addSublayer(markedLayer)
        markedLayer.isHidden = true
        accessibilityIdentifier = "sheet"
        registerForTraitChanges([UITraitUserInterfaceStyle.self, UITraitPreferredContentSizeCategory.self]) { (view: SheetScrollView, _: UITraitCollection) in
            view.laidSize = .zero
            view.setNeedsLayout()
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func show(title: String, piece: Piece, twoRows: Bool, marked: Int?) {
        guard titleLabel.text != title || self.piece != piece || self.twoRows != twoRows || self.marked != marked else { return }
        titleLabel.text = title
        self.piece = piece
        self.twoRows = twoRows
        self.marked = marked
        laidSize = .zero
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        overlay.viewportChanged()
        let width = bounds.width - safeAreaInsets.left - safeAreaInsets.right
        let height = bounds.height - adjustedContentInset.top - adjustedContentInset.bottom
        // Висота важить лише для підставки: інакше панель керування перемальовувала б ноти.
        let size = CGSize(width: width, height: twoRows ? height : 0)
        guard width > 0, size != laidSize, let piece else { return }
        laidSize = size
        relayout(piece, width: width, height: twoRows ? height : nil)
    }

    private func relayout(_ piece: Piece, width: CGFloat, height: CGFloat?) {
        let firstBar = topBar
        let hasTitle = !(titleLabel.text ?? "").isEmpty
        let titleHeight = hasTitle ? titleLabel.sizeThatFits(CGSize(width: width - 32, height: .greatestFiniteMagnitude)).height : 0
        titleLabel.frame = CGRect(x: 16, y: 6, width: width - 32, height: titleHeight)
        let top = hasTitle ? titleLabel.frame.maxY + 14 : 8
        let layout = ScreenLayout(piece: piece, width: width, height: height)
        self.layout = layout
        canvas.frame = CGRect(x: 0, y: top, width: width, height: layout.size.height)
        contentSize = CGSize(width: width, height: canvas.frame.maxY + 8)

        rowViews.forEach { $0.removeFromSuperview() }
        rowViews = layout.rows.map { row in
            let view = RowView(marks: row.marks)
            // Запас по краях: дуги, назви акордів і підписи можуть трохи виступати за рядок.
            view.frame = row.frame.insetBy(dx: 0, dy: -RowView.bleed)
            canvas.addSubview(view)
            return view
        }
        let markedBox = marked.flatMap { layout.map.boxes(bar: $0).first }
        markedLayer.isHidden = markedBox == nil
        if let markedBox {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            markedLayer.frame = markedBox.outer ?? markedBox.rect
            markedLayer.backgroundColor = Theme.amber.resolvedColor(with: traitCollection).cgColor
            markedLayer.cornerRadius = 4
            CATransaction.commit()
        }
        overlay.map = layout.map
        overlay.attach(to: self)
        barElements = makeBarElements(piece, map: layout.map)
        accessibilityElements = (hasTitle ? [titleLabel] : []) + barElements + overlay.handles

        // Після повороту чи складання лишаємося на тому самому такті; на підставці назва ховається над першим рядком.
        var target: CGFloat = 0
        if let bar = marked ?? firstBar, let box = layout.map.boxes(bar: bar).first {
            target = top + (box.outer ?? box.rect).minY - 6
        } else if height != nil {
            target = top
        }
        setContentOffset(CGPoint(x: 0, y: clampedOffset(target)), animated: false)
    }

    /// Перший такт верхнього видимого рядка; `nil`, поки аркуш не прокручено.
    private var topBar: Int? {
        guard let layout, contentOffset.y + adjustedContentInset.top > canvas.frame.minY else { return nil }
        let top = contentOffset.y + adjustedContentInset.top - canvas.frame.minY
        return layout.map.bars.filter { $0.value.contains { ($0.outer ?? $0.rect).maxY > top + 20 } }.keys.min()
    }

    private func clampedOffset(_ y: CGFloat) -> CGFloat {
        let top = -adjustedContentInset.top
        return min(max(top, y + top), max(top, contentSize.height - bounds.height + adjustedContentInset.bottom))
    }

    /// На екран уперед чи назад, від цілого рядка.
    func turn(forward: Bool) {
        let top = canvas.frame.minY
        turn(forward: forward, rows: layout?.rows.map { row in
            let frame = row.frame.offsetBy(dx: 0, dy: top - 6)
            return frame.minY...max(frame.minY, frame.maxY)
        } ?? [])
    }

    // MARK: SheetSurface

    var host: UIView { canvas }
    var scroll: UIScrollView? { self }
    /// Ділянка циклу лежить під нотами.
    var regionLayerIndex: UInt32? { 0 }
    var visibleRect: CGRect { convert(bounds.inset(by: adjustedContentInset), to: canvas) }
    func viewRect(_ rect: CGRect, page: Int) -> CGRect? { rect }
    func sheetPoint(_ location: CGPoint) -> (page: Int, point: CGPoint)? { (0, location) }

    func reveal(_ rect: CGRect, page: Int) {
        let shown = convert(rect, from: canvas)
        let visible = bounds.inset(by: adjustedContentInset)
        guard CursorGeometry.needsScroll(line: shown, visible: visible) else { return }
        setContentOffset(CGPoint(x: 0, y: clampedOffset(shown.minY - 6)), animated: !UIAccessibility.isReduceMotionEnabled)
    }

    // MARK: VoiceOver

    private func makeBarElements(_ piece: Piece, map: LayoutMap) -> [BarElement] {
        let measures = piece.systems.flatMap(\.measures)
        return measures.enumerated().compactMap { index, measure in
            guard let box = map.boxes(bar: index).first else { return nil }
            let element = BarElement(accessibilityContainer: canvas)
            let chords = measure.events.map(\.chord).filter { !$0.isEmpty }.joined(separator: ", ")
            element.accessibilityLabel = "Такт \(index + 1)" + (chords.isEmpty ? "" : ", \(chords)")
            element.accessibilityValue = measure.events.map { event in
                event.isRest ? "пауза" : event.notes.map { "\($0.string) струна, лад \($0.fret)" }.joined(separator: " і ")
            }.joined(separator: "; ")
            element.accessibilityFrameInContainerSpace = box.rect.insetBy(dx: 0, dy: -box.rect.height / 3)
            element.accessibilityTraits = .button
            element.accessibilityHint = "Ставить програвач на цей такт"
            element.onActivate = { [weak self] in self?.overlay.go(toBar: index) }
            element.isLooping = { [weak self] in self?.overlay.isLooping(bar: index) ?? false }
            element.onToggleLoop = { [weak self] in self?.overlay.toggleLoop(atBar: index) }
            return element
        }
    }

    private final class BarElement: UIAccessibilityElement {
        var onActivate: () -> Void = {}
        var isLooping: () -> Bool = { false }
        var onToggleLoop: () -> Void = {}

        override var accessibilityCustomActions: [UIAccessibilityCustomAction]? {
            get {
                [UIAccessibilityCustomAction(name: isLooping() ? "Прибрати цикл" : "Цикл на цьому такті") { [weak self] _ in
                    self?.onToggleLoop()
                    return true
                }]
            }
            set {}
        }

        override func accessibilityActivate() -> Bool {
            onActivate()
            return true
        }
    }
}

/// Один рядок нот.
private final class RowView: UIView {
    static let bleed: CGFloat = 4
    private let marks: [StyledMark]

    init(marks: [StyledMark]) {
        self.marks = marks
        super.init(frame: .zero)
        isOpaque = false
        backgroundColor = .clear
        isUserInteractionEnabled = false
        contentMode = .redraw
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func draw(_ rect: CGRect) {
        guard let context = UIGraphicsGetCurrentContext() else { return }
        context.translateBy(x: 0, y: Self.bleed)
        for item in marks {
            let color = switch item.role {
            case .ink: Theme.ink
            case .stem: Theme.line
            case .string: Theme.string
            case .number, .chord, .note: Theme.muted
            }
            PDFRenderer.draw(item.mark, in: context, color: color.resolvedColor(with: traitCollection)) { size, bold in
                item.role == .ink ? Theme.digits(size) : .systemFont(ofSize: size, weight: bold ? .bold : .regular)
            }
        }
    }
}

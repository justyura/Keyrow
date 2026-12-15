import AppKit

struct LabelItem {
    /// Frame of the target element in Quartz coordinates.
    let frame: CGRect
    let label: String
    /// Number of leading characters already typed.
    var typedCount: Int = 0
    var highlighted = false
    /// Draw a box around the element (candidate while typing / selected in search).
    var outline = false
}

/// Where a label sits relative to its element, shared by the overlay (drawing) and the
/// click code (so the click lands exactly where the label is shown).
enum LabelLayout {
    static let padX: CGFloat = 4, padY: CGFloat = 1.5

    static func font(_ size: CGFloat) -> NSFont { .systemFont(ofSize: size, weight: .bold) }

    private struct MetricsKey: Hashable { let label: String, fontSize: CGFloat }
    private static let metricsLock = NSLock()
    private static var metricsCache: [MetricsKey: CGSize] = [:]
    private static var metricsMeasurements = 0

    static var metricsMeasurementsForTesting: Int {
        metricsLock.lock(); defer { metricsLock.unlock() }
        return metricsMeasurements
    }

    static func resetMetricsForTesting() {
        metricsLock.lock(); metricsCache.removeAll(); metricsMeasurements = 0; metricsLock.unlock()
    }

    private static func textSize(for label: String, font: NSFont) -> CGSize {
        let key = MetricsKey(label: label, fontSize: font.pointSize)
        metricsLock.lock()
        if let cached = metricsCache[key] {
            metricsLock.unlock()
            return cached
        }
        metricsMeasurements += 1
        metricsLock.unlock()
        let size = (label as NSString).size(withAttributes: [.font: font])
        metricsLock.lock()
        if metricsCache.count >= 2048 { metricsCache.removeAll() }
        metricsCache[key] = size
        metricsLock.unlock()
        return size
    }

    /// Label box in Quartz coordinates. `left`: at the element's left edge, vertically centred;
    /// `center`: over the element's centre; `above`: floating just above the element, centred.
    static func box(for frame: CGRect, label: String, fontSize: CGFloat, position: LabelPosition = Settings.shared.labelPosition) -> CGRect {
        box(for: frame, label: label, font: font(fontSize), position: position)
    }

    /// Reuses the draw pass's font and the bounded exact-metrics cache.
    static func box(for frame: CGRect, label: String, font: NSFont, position: LabelPosition) -> CGRect {
        let size = textSize(for: label, font: font)
        let w = size.width + padX * 2, h = size.height + padY * 2
        switch position {
        case .left: return CGRect(x: frame.minX - 2, y: frame.midY - h / 2, width: w, height: h)
        case .center: return CGRect(x: frame.midX - w / 2, y: frame.midY - h / 2, width: w, height: h)
        case .above: return CGRect(x: frame.midX - w / 2, y: frame.minY - h - 2, width: w, height: h)
        }
    }

    /// The point to click: under the label, kept inside the element (for `above`, the element's own centre line).
    static func clickPoint(for frame: CGRect, label: String, fontSize: CGFloat, position: LabelPosition = Settings.shared.labelPosition) -> CGPoint {
        clickPoint(for: frame, box: box(for: frame, label: label, fontSize: fontSize, position: position), position: position)
    }

    /// `clickPoint` for an already computed label box (same coordinate space as `frame`).
    static func clickPoint(for frame: CGRect, box b: CGRect, position: LabelPosition) -> CGPoint {
        let x = min(max(b.midX, frame.minX + 1), frame.maxX - 1)
        let y = position == .above ? frame.midY : min(max(b.midY, frame.minY + 1), frame.maxY - 1)
        return CGPoint(x: x, y: y)
    }

    /// Index of the one display that draws a label: the one containing its click point, else the
    /// nearest one (an element slightly off every display). `screens` and `point` share a coordinate
    /// space. Without a single owner, an element near the edge between two displays got a second
    /// copy of its label clamped onto the neighbouring display.
    static func owningScreen(of point: CGPoint, among screens: [CGRect]) -> Int? {
        if let i = screens.firstIndex(where: { $0.contains(point) }) { return i }
        func distance(_ r: CGRect) -> CGFloat {
            let dx = max(r.minX - point.x, 0, point.x - r.maxX)
            let dy = max(r.minY - point.y, 0, point.y - r.maxY)
            return dx * dx + dy * dy
        }
        return screens.indices.min(by: { distance(screens[$0]) < distance(screens[$1]) })
    }
}

/// Everything the overlay needs to draw.
struct OverlayState {
    var labels: [LabelItem] = []
    var scrollAreas: [CGRect] = []
    var activeScrollIndex: Int?
    var showScrollNumbers = true
    var searchQuery: String?
    var statusText: String?
    var theme: LabelTheme = .original
    var fontSize: CGFloat = 12
    var labelOpacity: CGFloat = 1
    var labelBorder = false
    var labelPosition: LabelPosition = .left
}

/// Manages one transparent, click-through window per screen.
final class OverlayController {
    private var windows: [OverlayWindow] = []
    private var currentState: OverlayState?
    private var revision = 0
    private var spaceObserver: NSObjectProtocol?

    init() {
        spaceObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            guard let self, self.currentState != nil else { return }
            let rev = self.revision
            // AppKit updates isOnActiveSpace asynchronously during a Space transition.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
                guard let self, rev == self.revision, let state = self.currentState else { return }
                self.show(state)
            }
        }
    }

    deinit {
        if let spaceObserver { NSWorkspace.shared.notificationCenter.removeObserver(spaceObserver) }
    }

    func show(_ state: OverlayState) {
        revision += 1
        currentState = state
        render(state)
        repairVisibilityIfNeeded(revision: revision)
    }

    func hide() {
        revision += 1
        currentState = nil
        for w in windows { w.orderOut(nil) }
    }

    private func render(_ state: OverlayState) {
        syncWindows()
        let screens = NSScreen.screens
        let primaryHeight = Geometry.primaryHeight
        // Quartz frames of every display, so each window can tell which labels it owns.
        let quartzScreens = screens.map { Geometry.cocoaRect(fromQuartz: $0.frame, primaryHeight: primaryHeight) }
        for (i, (w, screen)) in zip(windows, screens).enumerated() {
            if w.frame != screen.frame { w.setFrame(screen.frame, display: false) }
            w.overlayView.frame = NSRect(origin: .zero, size: screen.frame.size)
            w.overlayView.screens = quartzScreens
            w.overlayView.screenIndex = i
            w.overlayView.primaryHeight = primaryHeight
            w.overlayView.state = state
            w.overlayView.needsDisplay = true
            w.orderFrontRegardless()
        }
    }

    /// Checking immediately after orderFrontRegardless races the window server during Space changes.
    /// Recheck once AppKit has caught up; a later active-Space notification schedules another pass.
    private func repairVisibilityIfNeeded(revision rev: Int) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { [weak self] in
            guard let self, rev == self.revision, let state = self.currentState else { return }
            let invalid = self.windows.contains { !$0.isVisible || !$0.isOnActiveSpace }
            guard invalid else { return }
            Log.write("overlay: windows still not visible on the active Space \(self.windows.map { "\($0.isVisible)/\($0.isOnActiveSpace)" }) — recreating")
            self.windows.forEach { $0.orderOut(nil) }
            self.windows = []
            self.render(state)
        }
    }

    private func syncWindows() {
        let screens = NSScreen.screens
        if windows.count != screens.count || zip(windows, screens).contains(where: { $0.frame != $1.frame }) {
            windows.forEach { $0.orderOut(nil) }
            windows = screens.map(OverlayWindow.init(screen:))
        }
    }
}

final class OverlayWindow: NSPanel {
    let overlayView: OverlayView

    init(screen: NSScreen) {
        overlayView = OverlayView(frame: NSRect(origin: .zero, size: screen.frame.size))
        super.init(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        setFrame(screen.frame, display: false)
        sharingType = .readOnly
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        ignoresMouseEvents = true
        level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.assistiveTechHighWindow)))
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        // Labels appear and disappear at once, whatever the system's Reduce Motion setting.
        animationBehavior = .none
        contentView = overlayView
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

final class OverlayView: NSView {
    var state = OverlayState() {
        didSet {
            if state.theme != oldValue.theme || state.fontSize != oldValue.fontSize || state.labelOpacity != oldValue.labelOpacity {
                attributedTextCache.removeAll()
            }
        }
    }
    private struct AttributedTextKey: Hashable { let label: String, typedCount: Int, highlighted: Bool }
    private var attributedTextCache: [AttributedTextKey: NSAttributedString] = [:]
    private static let scrollNumberAttributes: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: 13, weight: .bold), .foregroundColor: NSColor.white,
    ]
    private static let scrollNumberBackground = NSColor(white: 0.25, alpha: 0.92)
    /// Quartz frames of all displays and the index of this view's own, so each label is drawn
    /// by exactly one overlay window (see `LabelLayout.owningScreen`).
    var screens: [CGRect] = []
    var screenIndex = 0
    var primaryHeight: CGFloat = 0

    override var isFlipped: Bool { false }

    private struct Palette {
        let background: NSColor
        let border: NSColor
        let text: NSColor
        let typed: NSColor
    }

    private func palette(for theme: LabelTheme) -> Palette {
        switch theme {
        case .original:
            return Palette(background: NSColor(red: 1.0, green: 0.89, blue: 0.30, alpha: 1),
                           border: NSColor(red: 0.72, green: 0.58, blue: 0.0, alpha: 1),
                           text: .black, typed: NSColor.black.withAlphaComponent(0.35))
        case .dark:
            return Palette(background: NSColor(white: 0.12, alpha: 0.96),
                           border: NSColor(white: 0.45, alpha: 1),
                           text: .white, typed: NSColor.white.withAlphaComponent(0.35))
        case .light:
            return Palette(background: NSColor(white: 1.0, alpha: 0.97),
                           border: NSColor(white: 0.6, alpha: 1),
                           text: NSColor(white: 0.1, alpha: 1), typed: NSColor(white: 0.1, alpha: 0.35))
        }
    }

    private func attributedText(for item: LabelItem, palette p: Palette, font: NSFont, alpha: CGFloat) -> NSAttributedString {
        let key = AttributedTextKey(label: item.label, typedCount: item.typedCount, highlighted: item.highlighted)
        if let cached = attributedTextCache[key] { return cached }
        let str = NSMutableAttributedString(string: item.label, attributes: [.font: font, .foregroundColor: p.text.withAlphaComponent(alpha)])
        if item.typedCount > 0 {
            str.addAttribute(.foregroundColor, value: p.typed.withAlphaComponent(alpha), range: NSRange(location: 0, length: min(item.typedCount, item.label.count)))
        }
        if item.highlighted {
            str.addAttribute(.foregroundColor, value: NSColor.white, range: NSRange(location: 0, length: str.length))
        }
        if attributedTextCache.count >= 512 { attributedTextCache.removeAll() }
        attributedTextCache[key] = str
        return str
    }

    /// Converts a Quartz-space rect to this view's coordinates.
    private func local(_ quartz: CGRect) -> CGRect {
        guard let win = window else { return .zero }
        let cocoa = Geometry.cocoaRect(fromQuartz: quartz, primaryHeight: primaryHeight)
        return CGRect(x: cocoa.minX - win.frame.minX, y: cocoa.minY - win.frame.minY, width: cocoa.width, height: cocoa.height)
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        drawScrollAreas(ctx)
        drawLabels(ctx)
        drawSearchBox()
        drawStatus()
    }

    private func drawScrollAreas(_ ctx: CGContext) {
        let accent = Settings.shared.accentColor
        for (i, area) in state.scrollAreas.enumerated() {
            let r = local(area)
            guard r.intersects(bounds) else { continue }
            let isActive = state.activeScrollIndex == i
            if isActive {
                let path = NSBezierPath(roundedRect: r.insetBy(dx: 1.5, dy: 1.5), xRadius: 4, yRadius: 4)
                path.lineWidth = 3
                accent.setStroke()
                path.stroke()
            }
            if state.showScrollNumbers {
                let text = "\(i + 1)"
                let size = (text as NSString).size(withAttributes: Self.scrollNumberAttributes)
                let box = CGRect(x: r.minX + 6, y: r.maxY - size.height - 12, width: size.width + 12, height: size.height + 6)
                let bg = NSBezierPath(roundedRect: box, xRadius: 5, yRadius: 5)
                (isActive ? accent : Self.scrollNumberBackground).setFill()
                bg.fill()
                (text as NSString).draw(at: CGPoint(x: box.minX + 6, y: box.minY + 3), withAttributes: Self.scrollNumberAttributes)
            }
        }
    }

    private func drawLabels(_ ctx: CGContext) {
        guard !state.labels.isEmpty else { return }
        let p = palette(for: state.theme)
        let font = LabelLayout.font(state.fontSize)
        let accent = Settings.shared.accentColor
        let alpha = state.labelOpacity
        let outlineFill = accent.withAlphaComponent(0.12)
        let shadowColor = NSColor.black.withAlphaComponent(0.25 * alpha)
        let background = p.background.withAlphaComponent(alpha)
        let highlightedBackground = accent.withAlphaComponent(alpha)
        let border = (state.labelBorder ? NSColor.black.withAlphaComponent(alpha) : p.border.withAlphaComponent(alpha))
        let lineWidth: CGFloat = state.labelBorder ? 1.2 : 0.5
        let labelBounds = bounds.insetBy(dx: -40, dy: -40)

        // Outlines first so labels sit on top of them.
        for item in state.labels where item.outline {
            let r = local(item.frame)
            guard r.intersects(bounds) else { continue }
            let path = NSBezierPath(roundedRect: r.insetBy(dx: -1, dy: -1), xRadius: 3, yRadius: 3)
            outlineFill.setFill()
            path.fill()
            accent.setStroke()
            path.lineWidth = 2
            path.stroke()
        }

        for item in state.labels {
            let r = local(item.frame)
            guard r.intersects(labelBounds) else { continue }
            // Same geometry as the click point (LabelLayout). Only the display holding the click point
            // draws the label; the others skip it rather than clamp a duplicate onto their edge.
            let quartzBox = LabelLayout.box(for: item.frame, label: item.label, font: font, position: state.labelPosition)
            let point = LabelLayout.clickPoint(for: item.frame, box: quartzBox, position: state.labelPosition)
            if let owner = LabelLayout.owningScreen(of: point, among: screens), owner != screenIndex { continue }
            let str = attributedText(for: item, palette: p, font: font, alpha: alpha)
            var box = local(quartzBox)
            box.origin.x = min(max(box.minX, 0), bounds.width - box.width)
            box.origin.y = min(max(box.minY, 0), bounds.height - box.height)
            let path = NSBezierPath(roundedRect: box, xRadius: 3, yRadius: 3)
            shadowColor.setFill()
            NSBezierPath(roundedRect: box.offsetBy(dx: 0, dy: -1), xRadius: 3, yRadius: 3).fill()
            (item.highlighted ? highlightedBackground : background).setFill()
            path.fill()
            border.setStroke()
            path.lineWidth = lineWidth
            path.stroke()
            str.draw(at: CGPoint(x: box.minX + LabelLayout.padX, y: box.minY + LabelLayout.padY))
        }
    }

    private func drawSearchBox() {
        guard let query = state.searchQuery else { return }
        let font = NSFont.systemFont(ofSize: 18, weight: .medium)
        let text = query.isEmpty ? L("Search…") : query
        let color: NSColor = query.isEmpty ? NSColor.white.withAlphaComponent(0.5) : .white
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
        let size = (text as NSString).size(withAttributes: attrs)
        let w = max(320, size.width + 40)
        let box = CGRect(x: (bounds.width - w) / 2, y: bounds.height - 120, width: w, height: 44)
        let path = NSBezierPath(roundedRect: box, xRadius: 10, yRadius: 10)
        NSColor(white: 0.1, alpha: 0.92).setFill()
        path.fill()
        NSColor(white: 1, alpha: 0.25).setStroke()
        path.lineWidth = 1
        path.stroke()
        (text as NSString).draw(at: CGPoint(x: box.minX + 16, y: box.minY + (box.height - size.height) / 2), withAttributes: attrs)
    }

    private func drawStatus() {
        guard let text = state.statusText else { return }
        let font = NSFont.systemFont(ofSize: 13, weight: .semibold)
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.white]
        let size = (text as NSString).size(withAttributes: attrs)
        let box = CGRect(x: (bounds.width - size.width - 24) / 2, y: 40, width: size.width + 24, height: size.height + 12)
        let path = NSBezierPath(roundedRect: box, xRadius: 8, yRadius: 8)
        NSColor(white: 0.1, alpha: 0.9).setFill()
        path.fill()
        (text as NSString).draw(at: CGPoint(x: box.minX + 12, y: box.minY + 6), withAttributes: attrs)
    }
}

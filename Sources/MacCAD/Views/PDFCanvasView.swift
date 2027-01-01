import AppKit
import PDFKit
import SwiftUI

// MARK: - Transparent Vector Overlay View (Measurements, Markups, Zoom Box & Magnetic Snap)

final class CADOverlayView: NSView {
    weak var pdfView: CADPDFView?

    override var isFlipped: Bool { false }
    override var isOpaque: Bool { false }

    // Pass all mouse events down to CADPDFView
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func draw(_ dirtyRect: NSRect) {
        guard let pdfView,
              let doc = pdfView.document,
              let page = pdfView.currentPage,
              let ctx = NSGraphicsContext.current?.cgContext
        else { return }

        let pageIdx = doc.index(for: page)
        if pageIdx != NSNotFound,
           let mapping = pdfView.pageMappings.first(where: { $0.pageIndex == pageIdx }) {

            let toView: (CADPoint) -> CGPoint = { cadPt in
                let pdfPt = mapping.cadToPDF(cadPt)
                return pdfView.convert(pdfPt, from: page)
            }

            // 1. Committed measurements & markups on current page
            if pdfView.showMarkups {
                let pageItems = pdfView.reviewItems.filter { $0.pageIndex == pageIdx && $0.isVisible }
                if !pageItems.isEmpty {
                    ReviewDrawingRenderer.draw(
                        items: pageItems,
                        selectedItemID: pdfView.selectedReviewItemID,
                        unit: pdfView.measurementUnit,
                        calibrationFactor: pdfView.calibrationFactor,
                        in: ctx,
                        pointTransform: toView,
                        isFlipped: false
                    )
                }
            }

            // 2. Live rubber-band draft preview (measure / markup)
            if pdfView.draftPageIndex == pageIdx {
                drawDraft(in: ctx, pdfView: pdfView, toView: toView)
            }

            // 3. Magnetic Snap indicator (OSNAP glyph + badge)
            if pdfView.hoverPageIndex == pageIdx, let snap = pdfView.activeSnap {
                let pt = toView(snap.point)
                drawSnapIndicator(snap: snap, at: pt, in: ctx)
            }
        }

        // 4. Live Marquee Zoom Box (works even without pageMappings)
        if pdfView.isDraggingZoomBox {
            drawZoomBox(
                from: pdfView.zoomDragStartViewPt,
                to: pdfView.zoomDragCurrentViewPt,
                in: ctx
            )
        }

        // 5. Live Export Crop Box with dimmed exterior mask
        if pdfView.interactionTool == .exportCrop {
            drawExportCropOverlay(pdfView: pdfView, in: ctx)
        }
    }

    private func drawExportCropOverlay(pdfView: CADPDFView, in ctx: CGContext) {
        guard pdfView.isDraggingExportCrop else { return }
        let p0 = pdfView.exportCropStartViewPt
        let p1 = pdfView.exportCropCurrentViewPt
        let rect = CGRect(
            x: min(p0.x, p1.x),
            y: min(p0.y, p1.y),
            width: abs(p1.x - p0.x),
            height: abs(p1.y - p0.y)
        )
        guard rect.width > 2 || rect.height > 2 else { return }

        // Dim outside the crop box using even-odd fill
        let maskPath = CGMutablePath()
        maskPath.addRect(bounds)
        maskPath.addRect(rect)
        ctx.saveGState()
        ctx.addPath(maskPath)
        ctx.setFillColor(NSColor.black.withAlphaComponent(0.42).cgColor)
        ctx.fillPath(using: .evenOdd)

        let accent = NSColor(red: 0.184, green: 0.486, blue: 0.965, alpha: 1.0)
        ctx.setStrokeColor(accent.cgColor)
        ctx.setLineWidth(2.0)
        ctx.stroke(rect)

        // Crisp white L-corner handles
        let handleLen: CGFloat = min(14.0, min(rect.width, rect.height) * 0.35)
        ctx.setStrokeColor(NSColor.white.cgColor)
        ctx.setLineWidth(2.5)
        let corners: [(CGPoint, CGFloat, CGFloat)] = [
            (CGPoint(x: rect.minX, y: rect.minY), 1, 1),
            (CGPoint(x: rect.maxX, y: rect.minY), -1, 1),
            (CGPoint(x: rect.minX, y: rect.maxY), 1, -1),
            (CGPoint(x: rect.maxX, y: rect.maxY), -1, -1),
        ]
        for (c, sx, sy) in corners {
            ctx.beginPath()
            ctx.move(to: CGPoint(x: c.x + sx * handleLen, y: c.y))
            ctx.addLine(to: c)
            ctx.addLine(to: CGPoint(x: c.x, y: c.y + sy * handleLen))
            ctx.strokePath()
        }
        ctx.restoreGState()

        if rect.width >= 24 && rect.height >= 24 {
            ReviewDrawingRenderer.drawPillLabel(
                "松开确认导出范围",
                at: CGPoint(x: rect.midX, y: rect.maxY + 16),
                accent: accent,
                in: ctx,
                isFlipped: false
            )
        }
    }

    private func drawZoomBox(from p0: NSPoint, to p1: NSPoint, in ctx: CGContext) {
        let rect = CGRect(
            x: min(p0.x, p1.x),
            y: min(p0.y, p1.y),
            width: abs(p1.x - p0.x),
            height: abs(p1.y - p0.y)
        )
        guard rect.width > 2 || rect.height > 2 else { return }

        let accent = NSColor(red: 0.184, green: 0.486, blue: 0.965, alpha: 1.0)
        ctx.saveGState()
        ctx.setFillColor(accent.withAlphaComponent(0.14).cgColor)
        ctx.fill(rect)

        ctx.setStrokeColor(accent.cgColor)
        ctx.setLineWidth(1.6)
        ctx.setLineDash(phase: 0, lengths: [6, 4])
        ctx.stroke(rect)
        ctx.restoreGState()

        if rect.width >= 20 && rect.height >= 20 {
            ReviewDrawingRenderer.drawPillLabel(
                "松开鼠标放大选区",
                at: CGPoint(x: rect.midX, y: rect.maxY + 14),
                accent: accent,
                in: ctx,
                isFlipped: false
            )
        }
    }

    private func drawDraft(in ctx: CGContext, pdfView: CADPDFView, toView: (CADPoint) -> CGPoint) {
        let tool = pdfView.interactionTool
        let draft = pdfView.draftPoints
        let hover = pdfView.hoverCADPoint
        let unit = pdfView.measurementUnit
        let cal = pdfView.calibrationFactor

        switch tool {
        case .measureDistance:
            guard let p0 = draft.first, let p1 = hover else { return }
            let dist = p0.distance(to: p1)
            let dx = abs(p1.x - p0.x)
            let dy = abs(p1.y - p0.y)
            let label = unit.formatLength(dist, calibrationFactor: cal)
            let sub = "ΔX \(unit.formatLength(dx, calibrationFactor: cal))  ΔY \(unit.formatLength(dy, calibrationFactor: cal))"
            ReviewDrawingRenderer.drawDistance(
                from: toView(p0),
                to: toView(p1),
                label: label,
                sublabel: sub,
                color: NSColor.fromHex("#38BDF8"),
                lineWidth: 2.0,
                in: ctx,
                isFlipped: false
            )

        case .calibrateScale:
            guard let p0 = draft.first, let p1 = hover else { return }
            let rawDist = p0.distance(to: p1)
            let label = String(format: "校准基准原始值: %.2f", rawDist)
            ReviewDrawingRenderer.drawDistance(
                from: toView(p0),
                to: toView(p1),
                label: label,
                sublabel: nil,
                color: NSColor.fromHex("#FF9F1C"),
                lineWidth: 2.2,
                in: ctx,
                isFlipped: false
            )

        case .measurePolyline:
            guard !draft.isEmpty else { return }
            var pts = draft
            if let hover { pts.append(hover) }
            guard pts.count >= 2 else {
                drawVertexDot(at: toView(pts[0]), color: NSColor.fromHex("#38BDF8"), in: ctx)
                return
            }
            var total = 0.0
            for i in 0..<(pts.count - 1) {
                total += pts[i].distance(to: pts[i + 1])
            }
            let label = "总长 \(unit.formatLength(total, calibrationFactor: cal))（双击/回车结束）"
            ReviewDrawingRenderer.drawPolyline(
                points: pts.map(toView),
                label: label,
                color: NSColor.fromHex("#38BDF8"),
                lineWidth: 2.0,
                in: ctx,
                isFlipped: false
            )

        case .measureAngle:
            guard !draft.isEmpty else { return }
            if draft.count == 1, let hover {
                let v0 = toView(draft[0])
                let v1 = toView(hover)
                ctx.saveGState()
                ctx.setStrokeColor(NSColor.fromHex("#FACC15").cgColor)
                ctx.setLineWidth(1.8)
                ctx.setLineDash(phase: 0, lengths: [5, 4])
                ctx.beginPath()
                ctx.move(to: v0)
                ctx.addLine(to: v1)
                ctx.strokePath()
                ctx.restoreGState()
                drawVertexDot(at: v0, color: NSColor.fromHex("#FACC15"), in: ctx)
            } else if draft.count >= 2, let hover {
                let deg = CADGeometryMath.angleDegrees(a: draft[0], vertex: draft[1], b: hover)
                ReviewDrawingRenderer.drawAngle(
                    a: toView(draft[0]),
                    vertex: toView(draft[1]),
                    b: toView(hover),
                    label: String(format: "%.1f°", deg),
                    color: NSColor.fromHex("#FACC15"),
                    lineWidth: 2.0,
                    in: ctx,
                    isFlipped: false
                )
            }

        case .measureArea:
            guard !draft.isEmpty else { return }
            var pts = draft
            if let hover { pts.append(hover) }
            if pts.count >= 3 {
                let area = CADGeometryMath.polygonArea(pts)
                let perim = CADGeometryMath.polygonPerimeter(pts)
                let label = "\(unit.formatArea(area, calibrationFactor: cal)) · 周长 \(unit.formatLength(perim, calibrationFactor: cal))"
                ReviewDrawingRenderer.drawAreaPolygon(
                    points: pts.map(toView),
                    label: label,
                    color: NSColor.fromHex("#22C55E"),
                    lineWidth: 2.0,
                    in: ctx,
                    isFlipped: false
                )
            } else if pts.count == 2 {
                ReviewDrawingRenderer.drawPolyline(
                    points: pts.map(toView),
                    label: "继续点击第 3 个顶点",
                    color: NSColor.fromHex("#22C55E"),
                    lineWidth: 2.0,
                    in: ctx,
                    isFlipped: false
                )
            } else {
                drawVertexDot(at: toView(pts[0]), color: NSColor.fromHex("#22C55E"), in: ctx)
            }

        case .markupArrow:
            guard draft.count >= 2 else { return }
            ReviewDrawingRenderer.drawArrow(
                from: toView(draft[0]),
                to: toView(draft[1]),
                note: "",
                color: pdfView.activeMarkupColor.nsColor,
                lineWidth: CGFloat(pdfView.activeLineWidth),
                in: ctx,
                isFlipped: false
            )

        case .markupRect:
            guard draft.count >= 2 else { return }
            ReviewDrawingRenderer.drawRectMarkup(
                from: toView(draft[0]),
                to: toView(draft[1]),
                note: "",
                color: pdfView.activeMarkupColor.nsColor,
                lineWidth: CGFloat(pdfView.activeLineWidth),
                in: ctx,
                isFlipped: false
            )

        case .markupCloud:
            guard draft.count >= 2 else { return }
            ReviewDrawingRenderer.drawRevisionCloud(
                from: toView(draft[0]),
                to: toView(draft[1]),
                note: "",
                color: pdfView.activeMarkupColor.nsColor,
                lineWidth: CGFloat(pdfView.activeLineWidth),
                in: ctx,
                isFlipped: false
            )

        case .markupFreehand:
            guard draft.count >= 2 else { return }
            let pts = draft.map(toView)
            ctx.saveGState()
            ctx.setStrokeColor(pdfView.activeMarkupColor.nsColor.cgColor)
            ctx.setLineWidth(CGFloat(pdfView.activeLineWidth))
            ctx.setLineCap(.round)
            ctx.setLineJoin(.round)
            ctx.beginPath()
            ctx.move(to: pts[0])
            for p in pts.dropFirst() {
                ctx.addLine(to: p)
            }
            ctx.strokePath()
            ctx.restoreGState()

        default:
            break
        }
    }

    private func drawVertexDot(at pt: CGPoint, color: NSColor, in ctx: CGContext) {
        ctx.saveGState()
        ctx.setFillColor(color.cgColor)
        ctx.fillEllipse(in: CGRect(x: pt.x - 3.5, y: pt.y - 3.5, width: 7, height: 7))
        ctx.restoreGState()
    }

    private func drawSnapIndicator(snap: CADSnapPoint, at pt: CGPoint, in ctx: CGContext) {
        let color = snap.kind.nsColor
        ctx.saveGState()
        ctx.setShadow(offset: .zero, blur: 5, color: color.withAlphaComponent(0.9).cgColor)
        ctx.setStrokeColor(color.cgColor)
        ctx.setLineWidth(2.0)

        let r: CGFloat = 5.5
        switch snap.kind {
        case .endpoint:
            ctx.stroke(CGRect(x: pt.x - r, y: pt.y - r, width: r * 2, height: r * 2))
        case .midpoint:
            ctx.beginPath()
            ctx.move(to: CGPoint(x: pt.x, y: pt.y + r + 1))
            ctx.addLine(to: CGPoint(x: pt.x - r - 1, y: pt.y - r))
            ctx.addLine(to: CGPoint(x: pt.x + r + 1, y: pt.y - r))
            ctx.closePath()
            ctx.strokePath()
        case .center:
            ctx.strokeEllipse(in: CGRect(x: pt.x - r, y: pt.y - r, width: r * 2, height: r * 2))
            ctx.setLineWidth(1.3)
            ctx.beginPath()
            ctx.move(to: CGPoint(x: pt.x - r - 3, y: pt.y))
            ctx.addLine(to: CGPoint(x: pt.x + r + 3, y: pt.y))
            ctx.move(to: CGPoint(x: pt.x, y: pt.y - r - 3))
            ctx.addLine(to: CGPoint(x: pt.x, y: pt.y + r + 3))
            ctx.strokePath()
        case .quadrant:
            ctx.beginPath()
            ctx.move(to: CGPoint(x: pt.x, y: pt.y + r + 1))
            ctx.addLine(to: CGPoint(x: pt.x + r + 1, y: pt.y))
            ctx.addLine(to: CGPoint(x: pt.x, y: pt.y - r - 1))
            ctx.addLine(to: CGPoint(x: pt.x - r - 1, y: pt.y))
            ctx.closePath()
            ctx.strokePath()
        }
        ctx.restoreGState()

        ReviewDrawingRenderer.drawPillLabel(
            snap.kind.title,
            at: CGPoint(x: pt.x + 24, y: pt.y + 18),
            accent: color,
            in: ctx,
            isFlipped: false
        )
    }
}

// MARK: - Interactive CAD PDF View

final class CADPDFView: PDFView {
    private enum CursorCategory: Equatable {
        case pan
        case crosshair
        case select
    }

    var interactionTool: CanvasTool = .pan {
        didSet {
            if oldValue != interactionTool {
                let oldCat = cursorCategory(for: oldValue)
                let newCat = cursorCategory(for: interactionTool)
                cancelDraft()
                if oldCat != newCat {
                    window?.invalidateCursorRects(for: self)
                    updateCursorNow()
                }
            }
        }
    }

    var pageMappings: [CADPageMapping] = [] {
        didSet { overlayView.needsDisplay = true }
    }
    var snapIndex: CADSnapIndex = CADSnapIndex(points: [])
    var snapEnabled: Bool = true
    var reviewItems: [ReviewItem] = [] {
        didSet { overlayView.needsDisplay = true }
    }
    var showMarkups: Bool = true {
        didSet { overlayView.needsDisplay = true }
    }
    var selectedReviewItemID: UUID? {
        didSet { overlayView.needsDisplay = true }
    }
    var measurementUnit: MeasurementUnit = .mm {
        didSet { overlayView.needsDisplay = true }
    }
    var calibrationFactor: Double = 1.0 {
        didSet { overlayView.needsDisplay = true }
    }
    var activeMarkupColor: MarkupColorPreset = .red
    var activeLineWidth: Double = 2.2

    // Callbacks back to SwiftUI / ViewModel
    var onToolShortcut: ((CanvasTool) -> Void)?
    var onMeasureShortcut: (() -> Void)?
    var onMarkupShortcut: (() -> Void)?
    var onCommitReviewItem: ((ReviewItem) -> Void)?
    var onRequestTextMarkup: ((Int, CADPoint) -> Void)?
    var onRequestCalibration: ((Int, CADPoint, CADPoint, Double) -> Void)?
    var onCommitExportCrop: ((ExportCropSelection) -> Void)?
    var onCancelExportCrop: (() -> Void)?
    var onHoverStatus: ((String?) -> Void)?

    // Live interactive state read by CADOverlayView
    private(set) var draftPageIndex: Int = 0
    private(set) var draftPoints: [CADPoint] = []
    private(set) var hoverPageIndex: Int = -1
    private(set) var hoverCADPoint: CADPoint? = nil
    private(set) var activeSnap: CADSnapPoint? = nil
    private(set) var isDraggingZoomBox: Bool = false
    private(set) var zoomDragStartViewPt: NSPoint = .zero
    private(set) var zoomDragCurrentViewPt: NSPoint = .zero
    private(set) var isDraggingExportCrop: Bool = false
    private(set) var exportCropStartViewPt: NSPoint = .zero
    private(set) var exportCropCurrentViewPt: NSPoint = .zero

    private var isSpacePressed = false
    private var isPanning = false
    private var isDrawingMarkup = false
    private var dragStartWindowPoint: NSPoint = .zero
    private var dragStartClipOrigin: NSPoint = .zero
    private var lastFreehandViewPoint: NSPoint = .zero
    private var lastPublishedHint: String? = nil
    private var lastHintTimestamp: CFTimeInterval = 0
    private weak var activeScrollView: NSScrollView?
    private weak var observedClipView: NSClipView?
    private var eventMonitor: Any?
    private var hoverTrackingArea: NSTrackingArea?

    let overlayView = CADOverlayView()

    private var isEffectivePanMode: Bool {
        interactionTool == .pan || isSpacePressed
    }

    private var isInteractiveTool: Bool {
        interactionTool.isMeasureTool || interactionTool.isMarkupTool || interactionTool == .zoomBox || interactionTool == .exportCrop
    }

    func captureVisiblePDFRect() -> ExportCropSelection? {
        guard let doc = document, let page = currentPage else { return nil }
        let idx = doc.index(for: page)
        guard idx != NSNotFound else { return nil }
        let p0 = convert(CGPoint(x: bounds.minX, y: bounds.minY), to: page)
        let p1 = convert(CGPoint(x: bounds.maxX, y: bounds.maxY), to: page)
        let rawRect = CGRect(
            x: min(p0.x, p1.x),
            y: min(p0.y, p1.y),
            width: abs(p1.x - p0.x),
            height: abs(p1.y - p0.y)
        )
        let clamped = rawRect.intersection(page.bounds(for: .mediaBox))
        guard !clamped.isNull, clamped.width >= 4, clamped.height >= 4 else { return nil }
        return ExportCropSelection(pageIndex: idx, pdfRect: clamped)
    }

    private func cursorCategory(for tool: CanvasTool) -> CursorCategory {
        if tool == .pan { return .pan }
        if tool == .select { return .select }
        return .crosshair
    }

    override var acceptsFirstResponder: Bool { true }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setupOverlay()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        setupOverlay()
    }

    private func setupOverlay() {
        overlayView.pdfView = self
        overlayView.frame = bounds
        overlayView.autoresizingMask = [.width, .height]
        addSubview(overlayView)

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleViewportChanged),
            name: .PDFViewScaleChanged,
            object: self
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleViewportChanged),
            name: .PDFViewPageChanged,
            object: self
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleViewportChanged),
            name: .PDFViewDocumentChanged,
            object: self
        )
    }

    override func layout() {
        super.layout()
        ensureOverlayOnTop()
        attachScrollObserverIfNeeded()
        if overlayView.frame != bounds {
            overlayView.frame = bounds
            overlayView.needsDisplay = true
        }
    }

    func ensureOverlayOnTop() {
        if overlayView.superview !== self || subviews.last !== overlayView {
            overlayView.removeFromSuperview()
            overlayView.frame = bounds
            addSubview(overlayView, positioned: .above, relativeTo: nil)
        }
    }

    private func attachScrollObserverIfNeeded() {
        guard let sv = findScrollView() else { return }
        // Disable PDFView's internal NSScrollView magnification so our cursor-anchored pinch handler has full control without conflicts
        if sv.allowsMagnification {
            sv.allowsMagnification = false
        }
        let clip = sv.contentView
        guard observedClipView !== clip else { return }
        if let old = observedClipView {
            NotificationCenter.default.removeObserver(self, name: NSView.boundsDidChangeNotification, object: old)
        }
        clip.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleViewportChanged),
            name: NSView.boundsDidChangeNotification,
            object: clip
        )
        observedClipView = clip
    }

    @objc private func handleViewportChanged() {
        ensureOverlayOnTop()
        attachScrollObserverIfNeeded()
        overlayView.needsDisplay = true
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = hoverTrackingArea {
            removeTrackingArea(existing)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.activeInKeyWindow, .mouseMoved, .mouseEnteredAndExited, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        hoverTrackingArea = area
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        attachScrollObserverIfNeeded()
        if window != nil && eventMonitor == nil {
            eventMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp, .magnify, .smartMagnify]) { [weak self] event in
                guard let self, let win = self.window, event.window === win, win.attachedSheet == nil else {
                    return event
                }

                // Trackpad two-finger pinch zoom & double-tap smart zoom across ALL tool modes (Pan/Select/Measure/Markup/ZoomBox)
                if event.type == .magnify {
                    let loc = self.convert(event.locationInWindow, from: nil)
                    if self.bounds.contains(loc), self.document != nil {
                        let factor = CGFloat(exp(Double(event.magnification)))
                        self.zoom(by: max(0.5, min(2.0, factor)), aroundViewPoint: loc)
                        return nil
                    }
                    return event
                }

                if event.type == .smartMagnify {
                    let loc = self.convert(event.locationInWindow, from: nil)
                    if self.bounds.contains(loc), self.document != nil {
                        self.handleSmartMagnify(aroundViewPoint: loc)
                        return nil
                    }
                    return event
                }

                guard win.isKeyWindow else { return event }
                // Never intercept keyboard when typing inside a TextField / search field
                if let responder = win.firstResponder, responder is NSTextView {
                    return event
                }

                if event.keyCode == 49 { // Spacebar temporary pan
                    if event.type == .keyDown && !event.isARepeat {
                        self.isSpacePressed = true
                        self.window?.invalidateCursorRects(for: self)
                        self.updateCursorNow()
                        return nil
                    } else if event.type == .keyUp {
                        self.isSpacePressed = false
                        self.window?.invalidateCursorRects(for: self)
                        self.updateCursorNow()
                        return nil
                    }
                }

                if event.type == .keyDown {
                    // Return / Enter finishes polyline or area measurement
                    if event.keyCode == 36 || event.keyCode == 76 {
                        if self.finishMultiPointDraft() {
                            return nil
                        }
                    }
                    // Esc cancels in-progress draft or exits back to Pan
                    if event.keyCode == 53 {
                        if self.interactionTool == .exportCrop {
                            self.cancelDraft()
                            self.onCancelExportCrop?()
                            return nil
                        }
                        if !self.draftPoints.isEmpty || self.isDraggingZoomBox {
                            self.cancelDraft()
                            return nil
                        } else if self.interactionTool != .pan {
                            self.onToolShortcut?(.pan)
                            return nil
                        }
                    }

                    if event.modifierFlags.intersection([.command, .option, .control]).isEmpty {
                        let chars = event.charactersIgnoringModifiers?.lowercased()
                        if chars == "h" {
                            self.onToolShortcut?(.pan)
                            return nil
                        } else if chars == "v" {
                            self.onToolShortcut?(.select)
                            return nil
                        } else if chars == "z" {
                            self.onToolShortcut?(.zoomBox)
                            return nil
                        } else if chars == "m" {
                            self.onMeasureShortcut?()
                            return nil
                        } else if chars == "r" {
                            self.onMarkupShortcut?()
                            return nil
                        }
                    }
                }
                return event
            }
        } else if window == nil, let monitor = eventMonitor {
            NSEvent.removeMonitor(monitor)
            eventMonitor = nil
        }
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
        if let monitor = eventMonitor {
            NSEvent.removeMonitor(monitor)
        }
    }

    private func findScrollView() -> NSScrollView? {
        if let sv = documentView?.enclosingScrollView {
            return sv
        }
        return subviews.compactMap { $0 as? NSScrollView }.first
    }

    private func updateCursorNow() {
        if isPanning {
            NSCursor.closedHand.set()
        } else if isEffectivePanMode {
            NSCursor.openHand.set()
        } else if isInteractiveTool {
            NSCursor.crosshair.set()
        } else {
            NSCursor.arrow.set()
        }
    }

    // MARK: - Smooth Cursor-Anchored Zoom & Marquee Zoom

    func zoom(by factor: CGFloat, aroundViewPoint anchor: NSPoint) {
        let target = min(max(scaleFactor * factor, minScaleFactor), maxScaleFactor)
        zoom(to: target, aroundViewPoint: anchor)
    }

    func zoom(to targetScale: CGFloat, aroundViewPoint anchor: NSPoint) {
        let clamped = min(max(targetScale, minScaleFactor), maxScaleFactor)
        guard abs(clamped - scaleFactor) > 1e-5 else { return }

        guard let page = currentPage, let sv = findScrollView() else {
            autoScales = false
            scaleFactor = clamped
            overlayView.needsDisplay = true
            return
        }

        let pdfAnchor = convert(anchor, to: page)
        autoScales = false
        scaleFactor = clamped

        // Keep the exact CAD point beneath the pointer stationary
        let newAnchorInSelf = convert(pdfAnchor, from: page)
        let dx = newAnchorInSelf.x - anchor.x
        let dy = newAnchorInSelf.y - anchor.y
        if abs(dx) > 0.01 || abs(dy) > 0.01 {
            let clipView = sv.contentView
            var proposed = clipView.bounds
            proposed.origin.x += dx
            proposed.origin.y += (clipView.isFlipped ? -dy : dy)
            let constrained = clipView.constrainBoundsRect(proposed)
            clipView.scroll(to: constrained.origin)
            sv.reflectScrolledClipView(clipView)
        }
        overlayView.needsDisplay = true
    }

    private func handleSmartMagnify(aroundViewPoint anchor: NSPoint) {
        let fit = max(minScaleFactor, scaleFactorForSizeToFit)
        if scaleFactor <= fit * 1.15 {
            zoom(to: min(maxScaleFactor, fit * 2.5), aroundViewPoint: anchor)
        } else {
            autoScales = true
            scaleFactor = fit
            overlayView.needsDisplay = true
        }
    }

    private func zoomToViewRect(_ viewRect: CGRect) {
        guard let page = currentPage,
              let sv = findScrollView(),
              viewRect.width > 4, viewRect.height > 4
        else { return }

        let p0 = convert(CGPoint(x: viewRect.minX, y: viewRect.minY), to: page)
        let p1 = convert(CGPoint(x: viewRect.maxX, y: viewRect.maxY), to: page)
        let pdfMinX = min(p0.x, p1.x), pdfMaxX = max(p0.x, p1.x)
        let pdfMinY = min(p0.y, p1.y), pdfMaxY = max(p0.y, p1.y)
        let pdfW = max(1e-3, pdfMaxX - pdfMinX)
        let pdfH = max(1e-3, pdfMaxY - pdfMinY)
        let pdfCenter = CGPoint(x: (pdfMinX + pdfMaxX) * 0.5, y: (pdfMinY + pdfMaxY) * 0.5)

        let targetScaleW = (bounds.width * 0.92) / pdfW
        let targetScaleH = (bounds.height * 0.92) / pdfH
        let newScale = min(max(min(targetScaleW, targetScaleH), minScaleFactor), maxScaleFactor)

        autoScales = false
        scaleFactor = newScale
        layoutDocumentView()

        let centerInSelf = convert(pdfCenter, from: page)
        let clipView = sv.contentView
        let centerInClip = clipView.convert(centerInSelf, from: self)
        var proposed = clipView.bounds
        proposed.origin.x = centerInClip.x - proposed.width * 0.5
        proposed.origin.y = centerInClip.y - proposed.height * 0.5
        let constrained = clipView.constrainBoundsRect(proposed)
        clipView.scroll(to: constrained.origin)
        sv.reflectScrolledClipView(clipView)
        overlayView.needsDisplay = true
    }

    // Also override NSResponder magnify directly as belt-and-suspenders fallback
    override func magnify(with event: NSEvent) {
        let loc = convert(event.locationInWindow, from: nil)
        let factor = CGFloat(exp(Double(event.magnification)))
        zoom(by: max(0.5, min(2.0, factor)), aroundViewPoint: loc)
    }

    override func smartMagnify(with event: NSEvent) {
        let loc = convert(event.locationInWindow, from: nil)
        handleSmartMagnify(aroundViewPoint: loc)
    }

    // Intercept mouse hits in Pan / ZoomBox / Measure / Markup modes so PDFDocumentView never steals events
    override func hitTest(_ point: NSPoint) -> NSView? {
        let localPoint = convert(point, from: superview)
        guard bounds.contains(localPoint) else { return nil }
        if isEffectivePanMode || isInteractiveTool {
            return self
        }
        return super.hitTest(point)
    }

    override func resetCursorRects() {
        super.resetCursorRects()
        if isEffectivePanMode {
            discardCursorRects()
            addCursorRect(bounds, cursor: isPanning ? .closedHand : .openHand)
        } else if isInteractiveTool {
            discardCursorRects()
            addCursorRect(bounds, cursor: .crosshair)
        }
    }

    override func cursorUpdate(with event: NSEvent) {
        if isEffectivePanMode || isInteractiveTool {
            updateCursorNow()
        } else {
            super.cursorUpdate(with: event)
        }
    }

    // MARK: - Coordinate & Snap Resolution

    private func resolveCADPoint(from event: NSEvent, allowSnap: Bool) -> (pageIndex: Int, cad: CADPoint, snap: CADSnapPoint?, viewPt: NSPoint)? {
        guard let doc = document,
              let page = currentPage
        else { return nil }
        let pageIdx = doc.index(for: page)
        guard pageIdx != NSNotFound,
              let mapping = pageMappings.first(where: { $0.pageIndex == pageIdx })
        else { return nil }

        let viewPt = convert(event.locationInWindow, from: nil)
        let pdfPt = convert(viewPt, to: page)
        let rawCAD = mapping.pdfToCAD(pdfPt)

        var matchedSnap: CADSnapPoint? = nil
        let shouldSnap = allowSnap && snapEnabled && !event.modifierFlags.contains(.option) && snapIndex.totalCount > 0
        if shouldSnap {
            let pA = convert(mapping.cadToPDF(CADPoint(x: mapping.cadMinX, y: mapping.cadMinY)), from: page)
            let pB = convert(mapping.cadToPDF(CADPoint(x: mapping.cadMinX + 1.0, y: mapping.cadMinY)), from: page)
            let pxPerCAD = max(1e-6, hypot(Double(pB.x - pA.x), Double(pB.y - pA.y)))
            let maxRadiusCAD = 14.0 / pxPerCAD
            matchedSnap = snapIndex.nearest(to: rawCAD, maxRadius: maxRadiusCAD)
        }

        return (pageIdx, matchedSnap?.point ?? rawCAD, matchedSnap, viewPt)
    }

    private func emitHintThrottled(_ text: String?, force: Bool = false) {
        if text == lastPublishedHint { return }
        let now = CACurrentMediaTime()
        if !force && text != nil && (now - lastHintTimestamp) < 0.032 {
            return
        }
        lastPublishedHint = text
        lastHintTimestamp = now
        onHoverStatus?(text)
    }

    private func publishHoverHint(cad: CADPoint, snap: CADSnapPoint?) {
        let coord = String(format: "X: %.2f  Y: %.2f", cad.x * calibrationFactor, cad.y * calibrationFactor)
        var parts: [String] = []
        if let snap {
            parts.append("磁吸捕捉[\(snap.kind.title)]")
        }
        parts.append(coord)

        switch interactionTool {
        case .zoomBox:
            parts.append("按住左键框选区域放大 · 单击放大 · ⌥单击缩小")
        case .exportCrop:
            parts.append("按住左键拖出要导出的区域 · 松开返回导出面板 · Esc 取消")
        case .measureDistance:
            parts.append(draftPoints.isEmpty ? "点击确定起点" : "点击确定终点（Esc 取消）")
        case .calibrateScale:
            parts.append(draftPoints.isEmpty ? "点击已知尺寸线段起点" : "点击终点以输入实际长度")
        case .measurePolyline:
            parts.append(draftPoints.isEmpty ? "依次点击折线各顶点" : "继续点击添点 · 双击/右键/回车完成")
        case .measureAngle:
            if draftPoints.isEmpty {
                parts.append("步骤 1/3：点击第一条边上的点")
            } else if draftPoints.count == 1 {
                parts.append("步骤 2/3：点击角顶点")
            } else {
                parts.append("步骤 3/3：点击第二条边上的点")
            }
        case .measureArea:
            parts.append(draftPoints.count < 3 ? "依次点击多边形顶点（至少 3 点）" : "继续添点 · 双击/右键/回车闭合计算面积")
        case .measurePoint:
            parts.append("点击拾取点坐标")
        case .markupArrow, .markupRect, .markupCloud, .markupFreehand:
            parts.append("按住左键拖动绘制\(interactionTool.title)")
        case .markupText:
            parts.append("点击图纸放置文字批注")
        default:
            break
        }
        emitHintThrottled(parts.joined(separator: "  ·  "))
    }

    func cancelDraft() {
        let hadDraft = !draftPoints.isEmpty || isDrawingMarkup || isDraggingZoomBox || isDraggingExportCrop || activeSnap != nil
        draftPoints.removeAll()
        isDrawingMarkup = false
        isDraggingZoomBox = false
        isDraggingExportCrop = false
        activeSnap = nil
        if hadDraft {
            overlayView.needsDisplay = true
        }
    }

    @discardableResult
    func finishMultiPointDraft() -> Bool {
        if interactionTool == .measurePolyline, draftPoints.count >= 2 {
            let item = ReviewItem(
                pageIndex: draftPageIndex,
                kind: .polyline,
                points: draftPoints,
                colorHex: "#38BDF8",
                lineWidth: 2.0,
                note: ""
            )
            draftPoints.removeAll()
            overlayView.needsDisplay = true
            onCommitReviewItem?(item)
            return true
        }
        if interactionTool == .measureArea, draftPoints.count >= 3 {
            let item = ReviewItem(
                pageIndex: draftPageIndex,
                kind: .area,
                points: draftPoints,
                colorHex: "#22C55E",
                lineWidth: 2.0,
                note: ""
            )
            draftPoints.removeAll()
            overlayView.needsDisplay = true
            onCommitReviewItem?(item)
            return true
        }
        return false
    }

    // MARK: - Pan Helpers

    private func beginPan(with event: NSEvent) {
        guard let sv = findScrollView() else { return }
        activeScrollView = sv
        isPanning = true
        dragStartWindowPoint = event.locationInWindow
        dragStartClipOrigin = sv.contentView.bounds.origin
        NSCursor.closedHand.set()
    }

    private func continuePan(with event: NSEvent) {
        guard isPanning, let sv = activeScrollView ?? findScrollView() else { return }
        let clipView = sv.contentView
        let dx = event.locationInWindow.x - dragStartWindowPoint.x
        let dy = event.locationInWindow.y - dragStartWindowPoint.y

        var proposed = clipView.bounds
        proposed.origin.x = dragStartClipOrigin.x - dx
        proposed.origin.y = dragStartClipOrigin.y + (clipView.isFlipped ? dy : -dy)

        let constrained = clipView.constrainBoundsRect(proposed)
        clipView.scroll(to: constrained.origin)
        sv.reflectScrolledClipView(clipView)
        overlayView.needsDisplay = true
    }

    private func endPan() {
        isPanning = false
        activeScrollView = nil
        window?.invalidateCursorRects(for: self)
        updateCursorNow()
        overlayView.needsDisplay = true
    }

    // MARK: - Mouse Events

    override func mouseMoved(with event: NSEvent) {
        guard isInteractiveTool, !isEffectivePanMode else {
            if activeSnap != nil || hoverCADPoint != nil || lastPublishedHint != nil {
                activeSnap = nil
                hoverCADPoint = nil
                hoverPageIndex = -1
                emitHintThrottled(nil, force: true)
                overlayView.needsDisplay = true
            }
            super.mouseMoved(with: event)
            return
        }

        let allowSnap = interactionTool.isMeasureTool
        if let resolved = resolveCADPoint(from: event, allowSnap: allowSnap) {
            hoverPageIndex = resolved.pageIndex
            hoverCADPoint = resolved.cad
            activeSnap = resolved.snap
            publishHoverHint(cad: resolved.cad, snap: resolved.snap)
            if allowSnap || !draftPoints.isEmpty {
                overlayView.needsDisplay = true
            }
        }
    }

    override func mouseExited(with event: NSEvent) {
        activeSnap = nil
        hoverCADPoint = nil
        hoverPageIndex = -1
        emitHintThrottled(nil, force: true)
        overlayView.needsDisplay = true
        super.mouseExited(with: event)
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        if isEffectivePanMode {
            beginPan(with: event)
            return
        }
        guard isInteractiveTool else {
            super.mouseDown(with: event)
            return
        }

        // Marquee Zoom Box tool
        if interactionTool == .zoomBox {
            let viewPt = convert(event.locationInWindow, from: nil)
            isDraggingZoomBox = true
            zoomDragStartViewPt = viewPt
            zoomDragCurrentViewPt = viewPt
            overlayView.needsDisplay = true
            return
        }

        // Export Crop Marquee tool
        if interactionTool == .exportCrop {
            let viewPt = convert(event.locationInWindow, from: nil)
            isDraggingExportCrop = true
            exportCropStartViewPt = viewPt
            exportCropCurrentViewPt = viewPt
            overlayView.needsDisplay = true
            return
        }

        let allowSnap = interactionTool.isMeasureTool
        guard let resolved = resolveCADPoint(from: event, allowSnap: allowSnap) else { return }
        hoverPageIndex = resolved.pageIndex
        hoverCADPoint = resolved.cad
        activeSnap = resolved.snap

        switch interactionTool {
        case .measureDistance:
            if draftPoints.isEmpty || draftPageIndex != resolved.pageIndex {
                draftPageIndex = resolved.pageIndex
                draftPoints = [resolved.cad]
            } else {
                let p0 = draftPoints[0]
                let item = ReviewItem(
                    pageIndex: resolved.pageIndex,
                    kind: .distance,
                    points: [p0, resolved.cad],
                    colorHex: "#38BDF8",
                    lineWidth: 2.0,
                    note: ""
                )
                draftPoints.removeAll()
                onCommitReviewItem?(item)
            }
            overlayView.needsDisplay = true

        case .calibrateScale:
            if draftPoints.isEmpty || draftPageIndex != resolved.pageIndex {
                draftPageIndex = resolved.pageIndex
                draftPoints = [resolved.cad]
            } else {
                let p0 = draftPoints[0]
                let rawDist = p0.distance(to: resolved.cad)
                draftPoints.removeAll()
                if rawDist > 1e-6 {
                    onRequestCalibration?(resolved.pageIndex, p0, resolved.cad, rawDist)
                }
            }
            overlayView.needsDisplay = true

        case .measureAngle:
            if draftPoints.isEmpty || draftPageIndex != resolved.pageIndex {
                draftPageIndex = resolved.pageIndex
                draftPoints = [resolved.cad]
            } else if draftPoints.count == 1 {
                draftPoints.append(resolved.cad)
            } else {
                let item = ReviewItem(
                    pageIndex: resolved.pageIndex,
                    kind: .angle,
                    points: [draftPoints[0], draftPoints[1], resolved.cad],
                    colorHex: "#FACC15",
                    lineWidth: 2.0,
                    note: ""
                )
                draftPoints.removeAll()
                onCommitReviewItem?(item)
            }
            overlayView.needsDisplay = true

        case .measurePolyline, .measureArea:
            if draftPageIndex != resolved.pageIndex {
                draftPoints.removeAll()
                draftPageIndex = resolved.pageIndex
            }
            if event.clickCount >= 2 {
                if let last = draftPoints.last, last.distance(to: resolved.cad) > 1e-4 {
                    draftPoints.append(resolved.cad)
                }
                _ = finishMultiPointDraft()
            } else {
                if let last = draftPoints.last, last.distance(to: resolved.cad) < 1e-6 {
                    return
                }
                draftPoints.append(resolved.cad)
            }
            overlayView.needsDisplay = true

        case .measurePoint:
            let item = ReviewItem(
                pageIndex: resolved.pageIndex,
                kind: .coordinate,
                points: [resolved.cad],
                colorHex: "#A78BFA",
                lineWidth: 2.0,
                note: ""
            )
            onCommitReviewItem?(item)
            overlayView.needsDisplay = true

        case .markupArrow, .markupRect, .markupCloud:
            isDrawingMarkup = true
            draftPageIndex = resolved.pageIndex
            draftPoints = [resolved.cad, resolved.cad]
            lastFreehandViewPoint = resolved.viewPt
            overlayView.needsDisplay = true

        case .markupFreehand:
            isDrawingMarkup = true
            draftPageIndex = resolved.pageIndex
            draftPoints = [resolved.cad]
            lastFreehandViewPoint = resolved.viewPt
            overlayView.needsDisplay = true

        case .markupText:
            onRequestTextMarkup?(resolved.pageIndex, resolved.cad)

        default:
            break
        }
    }

    override func mouseDragged(with event: NSEvent) {
        if isPanning {
            continuePan(with: event)
            return
        }
        if isDraggingZoomBox {
            zoomDragCurrentViewPt = convert(event.locationInWindow, from: nil)
            overlayView.needsDisplay = true
            return
        }
        if isDraggingExportCrop {
            exportCropCurrentViewPt = convert(event.locationInWindow, from: nil)
            overlayView.needsDisplay = true
            return
        }
        guard isDrawingMarkup else {
            super.mouseDragged(with: event)
            return
        }

        guard let resolved = resolveCADPoint(from: event, allowSnap: false) else { return }
        hoverPageIndex = resolved.pageIndex
        hoverCADPoint = resolved.cad

        switch interactionTool {
        case .markupArrow, .markupRect, .markupCloud:
            if draftPoints.count >= 2 {
                draftPoints[1] = resolved.cad
            }
            overlayView.needsDisplay = true

        case .markupFreehand:
            let dx = resolved.viewPt.x - lastFreehandViewPoint.x
            let dy = resolved.viewPt.y - lastFreehandViewPoint.y
            if hypot(dx, dy) >= 3.5 {
                draftPoints.append(resolved.cad)
                lastFreehandViewPoint = resolved.viewPt
                overlayView.needsDisplay = true
            }

        default:
            break
        }
    }

    override func mouseUp(with event: NSEvent) {
        if isPanning {
            endPan()
            return
        }
        if isDraggingZoomBox {
            isDraggingZoomBox = false
            let endPt = convert(event.locationInWindow, from: nil)
            let rect = CGRect(
                x: min(zoomDragStartViewPt.x, endPt.x),
                y: min(zoomDragStartViewPt.y, endPt.y),
                width: abs(endPt.x - zoomDragStartViewPt.x),
                height: abs(endPt.y - zoomDragStartViewPt.y)
            )
            if rect.width >= 10 && rect.height >= 10 {
                zoomToViewRect(rect)
            } else {
                // Single click in ZoomBox tool: zoom in 1.5x (or Option+click zoom out)
                let factor: CGFloat = event.modifierFlags.contains(.option) ? (1.0 / 1.5) : 1.5
                zoom(by: factor, aroundViewPoint: endPt)
            }
            overlayView.needsDisplay = true
            return
        }
        if isDraggingExportCrop {
            isDraggingExportCrop = false
            let endPt = convert(event.locationInWindow, from: nil)
            let viewRect = CGRect(
                x: min(exportCropStartViewPt.x, endPt.x),
                y: min(exportCropStartViewPt.y, endPt.y),
                width: abs(endPt.x - exportCropStartViewPt.x),
                height: abs(endPt.y - exportCropStartViewPt.y)
            )
            overlayView.needsDisplay = true
            if viewRect.width >= 12 && viewRect.height >= 12,
               let doc = document,
               let page = currentPage {
                let pageIdx = doc.index(for: page)
                let p0 = convert(CGPoint(x: viewRect.minX, y: viewRect.minY), to: page)
                let p1 = convert(CGPoint(x: viewRect.maxX, y: viewRect.maxY), to: page)
                let rawPDF = CGRect(
                    x: min(p0.x, p1.x),
                    y: min(p0.y, p1.y),
                    width: abs(p1.x - p0.x),
                    height: abs(p1.y - p0.y)
                )
                let clamped = rawPDF.intersection(page.bounds(for: .mediaBox))
                if pageIdx != NSNotFound && !clamped.isNull && clamped.width >= 4 && clamped.height >= 4 {
                    onCommitExportCrop?(ExportCropSelection(pageIndex: pageIdx, pdfRect: clamped))
                }
            }
            return
        }
        guard isDrawingMarkup else {
            super.mouseUp(with: event)
            return
        }
        isDrawingMarkup = false

        let endViewPt = convert(event.locationInWindow, from: nil)
        let screenDragDist = hypot(endViewPt.x - lastFreehandViewPoint.x, endViewPt.y - lastFreehandViewPoint.y)

        switch interactionTool {
        case .markupArrow:
            if draftPoints.count >= 2 && screenDragDist >= 6.0 {
                let item = ReviewItem(
                    pageIndex: draftPageIndex,
                    kind: .arrow,
                    points: Array(draftPoints.prefix(2)),
                    colorHex: activeMarkupColor.rawValue,
                    lineWidth: activeLineWidth,
                    note: ""
                )
                onCommitReviewItem?(item)
            }
        case .markupRect:
            if draftPoints.count >= 2 && screenDragDist >= 6.0 {
                let item = ReviewItem(
                    pageIndex: draftPageIndex,
                    kind: .rect,
                    points: Array(draftPoints.prefix(2)),
                    colorHex: activeMarkupColor.rawValue,
                    lineWidth: activeLineWidth,
                    note: ""
                )
                onCommitReviewItem?(item)
            }
        case .markupCloud:
            if draftPoints.count >= 2 && screenDragDist >= 8.0 {
                let item = ReviewItem(
                    pageIndex: draftPageIndex,
                    kind: .cloud,
                    points: Array(draftPoints.prefix(2)),
                    colorHex: activeMarkupColor.rawValue,
                    lineWidth: activeLineWidth,
                    note: ""
                )
                onCommitReviewItem?(item)
            }
        case .markupFreehand:
            if draftPoints.count >= 2 {
                let item = ReviewItem(
                    pageIndex: draftPageIndex,
                    kind: .freehand,
                    points: draftPoints,
                    colorHex: activeMarkupColor.rawValue,
                    lineWidth: activeLineWidth,
                    note: ""
                )
                onCommitReviewItem?(item)
            }
        default:
            break
        }

        draftPoints.removeAll()
        overlayView.needsDisplay = true
    }

    override func rightMouseDown(with event: NSEvent) {
        if finishMultiPointDraft() {
            return
        }
        if !draftPoints.isEmpty || isDraggingZoomBox {
            cancelDraft()
            return
        }
        super.rightMouseDown(with: event)
    }

    override func otherMouseDown(with event: NSEvent) {
        if event.buttonNumber == 2 {
            window?.makeFirstResponder(self)
            beginPan(with: event)
            return
        }
        super.otherMouseDown(with: event)
    }

    override func otherMouseDragged(with event: NSEvent) {
        if isPanning {
            continuePan(with: event)
            return
        }
        super.otherMouseDragged(with: event)
    }

    override func otherMouseUp(with event: NSEvent) {
        if isPanning {
            endPan()
            return
        }
        super.otherMouseUp(with: event)
    }

    override func scrollWheel(with event: NSEvent) {
        let anchor = convert(event.locationInWindow, from: nil)
        if event.modifierFlags.contains(.command) {
            if event.hasPreciseScrollingDeltas {
                let factor = CGFloat(exp(Double(event.scrollingDeltaY) * 0.01))
                zoom(by: max(0.7, min(1.4, factor)), aroundViewPoint: anchor)
            } else if abs(event.scrollingDeltaY) > 0 {
                let factor: CGFloat = event.scrollingDeltaY > 0 ? 1.12 : (1.0 / 1.12)
                zoom(by: factor, aroundViewPoint: anchor)
            }
            return
        }
        if !event.hasPreciseScrollingDeltas && abs(event.scrollingDeltaY) > 0 {
            let factor: CGFloat = event.scrollingDeltaY > 0 ? 1.12 : (1.0 / 1.12)
            zoom(by: factor, aroundViewPoint: anchor)
            return
        }
        if let sv = findScrollView() {
            sv.scrollWheel(with: event)
            overlayView.needsDisplay = true
        } else {
            super.scrollWheel(with: event)
        }
    }
}

// MARK: - SwiftUI Bridge

struct PDFCanvasView: NSViewRepresentable {
    let document: PDFDocument?
    let theme: CADTheme
    @Binding var tool: CanvasTool
    @Binding var currentPageIndex: Int
    let hud: CanvasHUDState
    let viewportBridge: CanvasViewportBridge
    let zoomCommand: ZoomCommand?

    // Measure & Review data
    let pageMappings: [CADPageMapping]
    let snapIndex: CADSnapIndex
    let snapEnabled: Bool
    let reviewItems: [ReviewItem]
    let reviewRevision: Int
    let showMarkups: Bool
    let selectedReviewItemID: UUID?
    let measurementUnit: MeasurementUnit
    let calibrationFactor: Double
    let activeMarkupColor: MarkupColorPreset
    let activeLineWidth: Double

    // Callbacks
    let onActivateMeasure: () -> Void
    let onActivateMarkup: () -> Void
    let onCommitReviewItem: (ReviewItem) -> Void
    let onRequestTextMarkup: (Int, CADPoint) -> Void
    let onRequestCalibration: (Int, CADPoint, CADPoint, Double) -> Void
    let onCommitExportCrop: (ExportCropSelection) -> Void
    let onCancelExportCrop: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeNSView(context: Context) -> CADPDFView {
        let pdfView = CADPDFView()
        pdfView.interactionTool = tool
        pdfView.onToolShortcut = { newTool in
            DispatchQueue.main.async {
                context.coordinator.parent.tool = newTool
            }
        }
        pdfView.onMeasureShortcut = {
            DispatchQueue.main.async {
                context.coordinator.parent.onActivateMeasure()
            }
        }
        pdfView.onMarkupShortcut = {
            DispatchQueue.main.async {
                context.coordinator.parent.onActivateMarkup()
            }
        }
        pdfView.onCommitReviewItem = { item in
            DispatchQueue.main.async {
                context.coordinator.parent.onCommitReviewItem(item)
            }
        }
        pdfView.onRequestTextMarkup = { pageIdx, pt in
            DispatchQueue.main.async {
                context.coordinator.parent.onRequestTextMarkup(pageIdx, pt)
            }
        }
        pdfView.onRequestCalibration = { pageIdx, p0, p1, rawDist in
            DispatchQueue.main.async {
                context.coordinator.parent.onRequestCalibration(pageIdx, p0, p1, rawDist)
            }
        }
        pdfView.onCommitExportCrop = { sel in
            DispatchQueue.main.async {
                context.coordinator.parent.onCommitExportCrop(sel)
            }
        }
        pdfView.onCancelExportCrop = {
            DispatchQueue.main.async {
                context.coordinator.parent.onCancelExportCrop()
            }
        }
        viewportBridge.captureVisiblePDFRect = { [weak pdfView] in
            pdfView?.captureVisiblePDFRect()
        }
        pdfView.onHoverStatus = { hint in
            Task { @MainActor in
                context.coordinator.parent.hud.cursorHintText = hint
            }
        }

        pdfView.autoScales = true
        pdfView.displayMode = .singlePage
        pdfView.displayDirection = .horizontal
        pdfView.displaysPageBreaks = false
        pdfView.displaysAsBook = false
        pdfView.interpolationQuality = .high
        pdfView.minScaleFactor = 0.05
        pdfView.maxScaleFactor = 32.0
        pdfView.backgroundColor = canvasBackground(for: theme)
        context.coordinator.lastAppliedTheme = theme

        NotificationCenter.default.addObserver(
            context.coordinator,
            selector: #selector(Coordinator.pageChanged(_:)),
            name: .PDFViewPageChanged,
            object: pdfView
        )
        NotificationCenter.default.addObserver(
            context.coordinator,
            selector: #selector(Coordinator.scaleChanged(_:)),
            name: .PDFViewScaleChanged,
            object: pdfView
        )
        return pdfView
    }

    func updateNSView(_ pdfView: CADPDFView, context: Context) {
        context.coordinator.parent = self
        viewportBridge.captureVisiblePDFRect = { [weak pdfView] in
            pdfView?.captureVisiblePDFRect()
        }

        if pdfView.interactionTool != tool {
            pdfView.interactionTool = tool
        }

        // CRITICAL: Only touch PDFView.backgroundColor when theme actually changed; setting it unconditionally triggers full PDF tile re-render!
        if context.coordinator.lastAppliedTheme != theme {
            context.coordinator.lastAppliedTheme = theme
            pdfView.backgroundColor = canvasBackground(for: theme)
        }

        if pdfView.pageMappings != pageMappings {
            pdfView.pageMappings = pageMappings
        }
        if pdfView.snapIndex !== snapIndex {
            pdfView.snapIndex = snapIndex
        }
        pdfView.snapEnabled = snapEnabled

        // O(1) revision check instead of deep array equality
        if context.coordinator.lastReviewRevision != reviewRevision {
            context.coordinator.lastReviewRevision = reviewRevision
            pdfView.reviewItems = reviewItems
        }
        if pdfView.showMarkups != showMarkups {
            pdfView.showMarkups = showMarkups
        }
        if pdfView.selectedReviewItemID != selectedReviewItemID {
            pdfView.selectedReviewItemID = selectedReviewItemID
        }
        if pdfView.measurementUnit != measurementUnit {
            pdfView.measurementUnit = measurementUnit
        }
        if pdfView.calibrationFactor != calibrationFactor {
            pdfView.calibrationFactor = calibrationFactor
        }
        pdfView.activeMarkupColor = activeMarkupColor
        pdfView.activeLineWidth = activeLineWidth

        if pdfView.document !== document {
            pdfView.document = document
            pdfView.autoScales = true
            pdfView.cancelDraft()
            if let doc = document, let page = doc.page(at: min(currentPageIndex, max(0, doc.pageCount - 1))) {
                pdfView.go(to: page)
            }
            pdfView.ensureOverlayOnTop()
            DispatchQueue.main.async {
                let fit = pdfView.scaleFactorForSizeToFit
                if fit > 0 {
                    pdfView.scaleFactor = fit
                    context.coordinator.publishScale(pdfView)
                }
                pdfView.overlayView.needsDisplay = true
            }
        } else if let doc = document,
                  currentPageIndex >= 0,
                  currentPageIndex < doc.pageCount,
                  let targetPage = doc.page(at: currentPageIndex),
                  pdfView.currentPage !== targetPage {
            pdfView.go(to: targetPage)
            pdfView.autoScales = true
            DispatchQueue.main.async {
                context.coordinator.publishScale(pdfView)
                pdfView.overlayView.needsDisplay = true
            }
        }

        if let cmd = zoomCommand, cmd.id != context.coordinator.lastHandledZoomID {
            context.coordinator.lastHandledZoomID = cmd.id
            let center = NSPoint(x: pdfView.bounds.midX, y: pdfView.bounds.midY)
            switch cmd.action {
            case .zoomIn:
                pdfView.zoom(by: 1.25, aroundViewPoint: center)
            case .zoomOut:
                pdfView.zoom(by: 1.0 / 1.25, aroundViewPoint: center)
            case .fitToWindow:
                pdfView.autoScales = true
                pdfView.scaleFactor = pdfView.scaleFactorForSizeToFit
            case .actualSize:
                pdfView.zoom(to: 1.0, aroundViewPoint: center)
            }
            context.coordinator.publishScale(pdfView)
            pdfView.overlayView.needsDisplay = true
        }
    }

    private func canvasBackground(for theme: CADTheme) -> NSColor {
        switch theme {
        case .dark:
            return NSColor(red: 0.085, green: 0.090, blue: 0.102, alpha: 1.0)
        case .color, .bw:
            return NSColor(red: 0.135, green: 0.142, blue: 0.158, alpha: 1.0)
        }
    }

    final class Coordinator: NSObject {
        var parent: PDFCanvasView
        var lastHandledZoomID: UUID?
        var lastAppliedTheme: CADTheme?
        var lastReviewRevision: Int = -1

        init(_ parent: PDFCanvasView) {
            self.parent = parent
        }

        deinit {
            NotificationCenter.default.removeObserver(self)
        }

        func publishScale(_ pdfView: PDFView) {
            let pct = max(1, Int(round(pdfView.scaleFactor * 100)))
            Task { @MainActor in
                if self.parent.hud.zoomPercent != pct {
                    self.parent.hud.zoomPercent = pct
                }
            }
        }

        @objc func pageChanged(_ notification: Notification) {
            guard let pdfView = notification.object as? PDFView,
                  let doc = pdfView.document,
                  let page = pdfView.currentPage
            else { return }
            let idx = doc.index(for: page)
            if idx != NSNotFound && idx != parent.currentPageIndex {
                DispatchQueue.main.async {
                    self.parent.currentPageIndex = idx
                }
            }
        }

        @objc func scaleChanged(_ notification: Notification) {
            guard let pdfView = notification.object as? PDFView else { return }
            publishScale(pdfView)
        }
    }
}

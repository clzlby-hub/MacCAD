import AppKit
import PDFKit
import SwiftUI

final class CADPDFView: PDFView {
    var interactionTool: CanvasTool = .pan {
        didSet {
            if oldValue != interactionTool {
                window?.invalidateCursorRects(for: self)
                updateCursorNow()
            }
        }
    }

    var onToolShortcut: ((CanvasTool) -> Void)?
    private var isSpacePressed = false
    private var isPanning = false
    private var dragStartWindowPoint: NSPoint = .zero
    private var dragStartClipOrigin: NSPoint = .zero
    private weak var activeScrollView: NSScrollView?
    private var keyMonitor: Any?

    private var isEffectivePanMode: Bool {
        interactionTool == .pan || isSpacePressed
    }

    override var acceptsFirstResponder: Bool { true }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil && keyMonitor == nil {
            keyMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp]) { [weak self] event in
                guard let self, self.window?.isKeyWindow == true else { return event }
                // Do not steal spacebar when user is typing in a TextField / search field
                if let responder = self.window?.firstResponder, responder is NSTextView {
                    return event
                }
                if event.keyCode == 49 { // Spacebar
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
                if event.type == .keyDown, event.modifierFlags.intersection([.command, .option, .control]).isEmpty {
                    let chars = event.charactersIgnoringModifiers?.lowercased()
                    if chars == "h" {
                        self.onToolShortcut?(.pan)
                        return nil
                    } else if chars == "v" {
                        self.onToolShortcut?(.select)
                        return nil
                    }
                }
                return event
            }
        } else if window == nil, let monitor = keyMonitor {
            NSEvent.removeMonitor(monitor)
            keyMonitor = nil
        }
    }

    deinit {
        if let monitor = keyMonitor {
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
        } else {
            NSCursor.arrow.set()
        }
    }

    // Intercept mouse hits in Pan mode so PDFDocumentView's text selection never steals dragging
    override func hitTest(_ point: NSPoint) -> NSView? {
        let localPoint = convert(point, from: superview)
        guard bounds.contains(localPoint) else { return nil }
        if isEffectivePanMode {
            return self
        }
        return super.hitTest(point)
    }

    override func resetCursorRects() {
        super.resetCursorRects()
        if isEffectivePanMode {
            discardCursorRects()
            addCursorRect(bounds, cursor: isPanning ? .closedHand : .openHand)
        }
    }

    override func cursorUpdate(with event: NSEvent) {
        if isEffectivePanMode {
            updateCursorNow()
        } else {
            super.cursorUpdate(with: event)
        }
    }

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
    }

    private func endPan() {
        isPanning = false
        activeScrollView = nil
        window?.invalidateCursorRects(for: self)
        updateCursorNow()
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        if isEffectivePanMode {
            beginPan(with: event)
            return
        }
        super.mouseDown(with: event)
    }

    override func mouseDragged(with event: NSEvent) {
        if isPanning {
            continuePan(with: event)
            return
        }
        super.mouseDragged(with: event)
    }

    override func mouseUp(with event: NSEvent) {
        if isPanning {
            endPan()
            return
        }
        super.mouseUp(with: event)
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
        // Mouse wheel (discrete) or Command+scroll zooms smoothly; trackpad two-finger scroll pans smoothly
        if event.modifierFlags.contains(.command) || (!event.hasPreciseScrollingDeltas && abs(event.scrollingDeltaY) > 0) {
            let factor: CGFloat = event.scrollingDeltaY > 0 ? 1.12 : (1.0 / 1.12)
            autoScales = false
            scaleFactor = min(max(scaleFactor * factor, minScaleFactor), maxScaleFactor)
            return
        }
        if let sv = findScrollView() {
            sv.scrollWheel(with: event)
        } else {
            super.scrollWheel(with: event)
        }
    }
}

struct PDFCanvasView: NSViewRepresentable {
    let document: PDFDocument?
    let theme: CADTheme
    @Binding var tool: CanvasTool
    @Binding var currentPageIndex: Int
    @Binding var zoomPercent: Int
    let zoomCommand: ZoomCommand?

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
        pdfView.autoScales = true
        pdfView.displayMode = .singlePage
        pdfView.displayDirection = .horizontal
        pdfView.displaysPageBreaks = false
        pdfView.displaysAsBook = false
        pdfView.interpolationQuality = .high
        pdfView.minScaleFactor = 0.05
        pdfView.maxScaleFactor = 32.0
        pdfView.backgroundColor = canvasBackground(for: theme)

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
        pdfView.interactionTool = tool
        pdfView.backgroundColor = canvasBackground(for: theme)

        if pdfView.document !== document {
            pdfView.document = document
            pdfView.autoScales = true
            if let doc = document, let page = doc.page(at: min(currentPageIndex, max(0, doc.pageCount - 1))) {
                pdfView.go(to: page)
            }
            DispatchQueue.main.async {
                let fit = pdfView.scaleFactorForSizeToFit
                if fit > 0 {
                    pdfView.scaleFactor = fit
                    context.coordinator.publishScale(pdfView)
                }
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
            }
        }

        if let cmd = zoomCommand, cmd.id != context.coordinator.lastHandledZoomID {
            context.coordinator.lastHandledZoomID = cmd.id
            switch cmd.action {
            case .zoomIn:
                pdfView.autoScales = false
                pdfView.scaleFactor = min(pdfView.scaleFactor * 1.25, pdfView.maxScaleFactor)
            case .zoomOut:
                pdfView.autoScales = false
                pdfView.scaleFactor = max(pdfView.scaleFactor / 1.25, pdfView.minScaleFactor)
            case .fitToWindow:
                pdfView.autoScales = true
                pdfView.scaleFactor = pdfView.scaleFactorForSizeToFit
            case .actualSize:
                pdfView.autoScales = false
                pdfView.scaleFactor = 1.0
            }
            context.coordinator.publishScale(pdfView)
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

        init(_ parent: PDFCanvasView) {
            self.parent = parent
        }

        deinit {
            NotificationCenter.default.removeObserver(self)
        }

        func publishScale(_ pdfView: PDFView) {
            let pct = max(1, Int(round(pdfView.scaleFactor * 100)))
            if pct != parent.zoomPercent {
                DispatchQueue.main.async {
                    self.parent.zoomPercent = pct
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

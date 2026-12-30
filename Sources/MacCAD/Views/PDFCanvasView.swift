import AppKit
import PDFKit
import SwiftUI

struct PDFCanvasView: NSViewRepresentable {
    let document: PDFDocument?
    let theme: CADTheme
    @Binding var currentPageIndex: Int
    let zoomCommand: ZoomCommand?

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeNSView(context: Context) -> PDFView {
        let pdfView = PDFView()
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
        return pdfView
    }

    func updateNSView(_ pdfView: PDFView, context: Context) {
        context.coordinator.parent = self
        pdfView.backgroundColor = canvasBackground(for: theme)

        if pdfView.document !== document {
            pdfView.document = document
            pdfView.autoScales = true
            if let doc = document, let page = doc.page(at: min(currentPageIndex, max(0, doc.pageCount - 1))) {
                pdfView.go(to: page)
            }
            DispatchQueue.main.async {
                pdfView.scaleFactor = pdfView.scaleFactorForSizeToFit
            }
        } else if let doc = document,
                  currentPageIndex >= 0,
                  currentPageIndex < doc.pageCount,
                  let targetPage = doc.page(at: currentPageIndex),
                  pdfView.currentPage !== targetPage {
            pdfView.go(to: targetPage)
            pdfView.autoScales = true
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
        }
    }

    private func canvasBackground(for theme: CADTheme) -> NSColor {
        switch theme {
        case .dark:
            return NSColor(red: 0.06, green: 0.07, blue: 0.08, alpha: 1.0)
        case .color, .bw:
            return NSColor.windowBackgroundColor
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
    }
}

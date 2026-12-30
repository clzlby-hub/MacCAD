import AppKit
import PDFKit
import SwiftUI

struct PDFCanvasView: NSViewRepresentable {
    let document: PDFDocument?
    let theme: CADTheme
    @Binding var currentPageIndex: Int
    @Binding var zoomPercent: Int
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
        NotificationCenter.default.addObserver(
            context.coordinator,
            selector: #selector(Coordinator.scaleChanged(_:)),
            name: .PDFViewScaleChanged,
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

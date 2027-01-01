import AppKit
import CoreGraphics
import Foundation
import PDFKit

enum CADExportService {
    private static let previewDir: URL = {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("MacCADExportPreview", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()

    /// Resolves source rendered PDF matching the requested color mode and frame mode.
    static func resolveSourceRender(
        fileURL: URL,
        colorMode: ExportColorMode,
        splitFrames: Bool,
        layout: String,
        isolatedLayer: String?,
        showGrid: Bool,
        customBinaryPath: String,
        shxDir: String
    ) async throws -> CADRenderOutput {
        try await CADEngine.shared.renderToPDF(
            fileURL: fileURL,
            theme: colorMode.cadTheme,
            splitFrames: splitFrames,
            layout: layout,
            layer: isolatedLayer,
            showGrid: showGrid,
            customBinaryPath: customBinaryPath,
            shxDir: shxDir
        )
    }

    // MARK: - Export Single-Page PDF

    @MainActor
    static func exportSinglePagePDF(
        sourceRender: CADRenderOutput,
        pageIndex: Int,
        cropRect: CGRect?,
        config: ExportConfiguration,
        reviewItems: [ReviewItem],
        unit: MeasurementUnit,
        calibrationFactor: Double,
        destinationURL: URL
    ) throws {
        guard let doc = PDFDocument(url: sourceRender.pdfURL) else {
            throw CADEngineError.outputMissing("无法读取源矢量 PDF")
        }
        let safeIdx = min(max(0, pageIndex), max(0, doc.pageCount - 1))
        guard let page = doc.page(at: safeIdx) else {
            throw CADEngineError.outputMissing("无法定位导出页面")
        }

        let pageBox = page.bounds(for: .mediaBox)
        let srcRect = clampedSourceRect(cropRect, inside: pageBox)
        let aspect = srcRect.width / max(1.0, srcRect.height)
        let targetSize = config.paperSize.pageSize(orientation: config.orientation, contentAspect: aspect)
        var mediaBox = CGRect(origin: .zero, size: targetSize)

        guard let pdfCtx = CGContext(destinationURL as CFURL, mediaBox: &mediaBox, nil) else {
            throw CADEngineError.outputMissing("无法创建导出 PDF 文件")
        }

        let mapping = sourceRender.pageMappings.first(where: { $0.pageIndex == safeIdx })
        let pageItems = config.includeMarkups ? reviewItems.filter { $0.pageIndex == safeIdx && $0.isVisible } : []

        var box = mediaBox
        let boxData = Data(bytes: &box, count: MemoryLayout<CGRect>.size) as CFData
        pdfCtx.beginPDFPage([kCGPDFContextMediaBox: boxData] as CFDictionary)
        drawFormattedPage(
            page: page,
            srcRect: srcRect,
            destSize: targetSize,
            margin: config.paperSize == .auto ? 0.0 : 18.0,
            colorMode: config.colorMode,
            thickenLines: config.thickenLines,
            mapping: mapping,
            items: pageItems,
            unit: unit,
            calibrationFactor: calibrationFactor,
            in: pdfCtx
        )
        pdfCtx.endPDFPage()
        pdfCtx.closePDF()
    }

    // MARK: - Export Multi-Page PDF

    @MainActor
    static func exportMultiPagePDF(
        sourceRender: CADRenderOutput,
        frameIndices: [Int],
        config: ExportConfiguration,
        reviewItems: [ReviewItem],
        unit: MeasurementUnit,
        calibrationFactor: Double,
        destinationURL: URL
    ) throws {
        guard let doc = PDFDocument(url: sourceRender.pdfURL), doc.pageCount > 0 else {
            throw CADEngineError.outputMissing("无法读取多图框 PDF")
        }

        let validIndices = frameIndices.filter { $0 >= 0 && $0 < doc.pageCount }
        let pagesToExport = validIndices.isEmpty ? Array(0..<doc.pageCount) : validIndices

        guard let firstPage = doc.page(at: pagesToExport[0]) else {
            throw CADEngineError.outputMissing("没有可导出的图框页面")
        }
        let firstBox = firstPage.bounds(for: .mediaBox)
        let firstTarget = config.paperSize.pageSize(
            orientation: config.orientation,
            contentAspect: firstBox.width / max(1.0, firstBox.height)
        )
        var defaultBox = CGRect(origin: .zero, size: firstTarget)

        guard let pdfCtx = CGContext(destinationURL as CFURL, mediaBox: &defaultBox, nil) else {
            throw CADEngineError.outputMissing("无法创建多页 PDF 文件")
        }

        for idx in pagesToExport {
            guard let page = doc.page(at: idx) else { continue }
            let pageBox = page.bounds(for: .mediaBox)
            let targetSize = config.paperSize.pageSize(
                orientation: config.orientation,
                contentAspect: pageBox.width / max(1.0, pageBox.height)
            )
            var pageMediaBox = CGRect(origin: .zero, size: targetSize)
            let boxData = Data(bytes: &pageMediaBox, count: MemoryLayout<CGRect>.size) as CFData
            let mapping = sourceRender.pageMappings.first(where: { $0.pageIndex == idx })
            let pageItems = config.includeMarkups ? reviewItems.filter { $0.pageIndex == idx && $0.isVisible } : []

            pdfCtx.beginPDFPage([kCGPDFContextMediaBox: boxData] as CFDictionary)
            drawFormattedPage(
                page: page,
                srcRect: pageBox,
                destSize: targetSize,
                margin: config.paperSize == .auto ? 0.0 : 18.0,
                colorMode: config.colorMode,
                thickenLines: config.thickenLines,
                mapping: mapping,
                items: pageItems,
                unit: unit,
                calibrationFactor: calibrationFactor,
                in: pdfCtx
            )
            pdfCtx.endPDFPage()
        }
        pdfCtx.closePDF()
    }

    // MARK: - Export High-Res Image (PNG / JPEG)

    @MainActor
    static func exportImage(
        sourceRender: CADRenderOutput,
        pageIndex: Int,
        cropRect: CGRect?,
        config: ExportConfiguration,
        reviewItems: [ReviewItem],
        unit: MeasurementUnit,
        calibrationFactor: Double,
        destinationURL: URL
    ) throws {
        guard let doc = PDFDocument(url: sourceRender.pdfURL) else {
            throw CADEngineError.outputMissing("无法读取源矢量 PDF")
        }
        let safeIdx = min(max(0, pageIndex), max(0, doc.pageCount - 1))
        guard let page = doc.page(at: safeIdx) else {
            throw CADEngineError.outputMissing("无法定位导出页面")
        }

        let pageBox = page.bounds(for: .mediaBox)
        let srcRect = clampedSourceRect(cropRect, inside: pageBox)
        let (pixelW, pixelH) = config.imagePixelSize(for: srcRect)

        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: pixelW,
            pixelsHigh: pixelH,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: config.imageFormat == .png,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ), let nsCtx = NSGraphicsContext(bitmapImageRep: rep) else {
            throw CADEngineError.outputMissing("无法创建高清图片位图缓冲区")
        }

        let mapping = sourceRender.pageMappings.first(where: { $0.pageIndex == safeIdx })
        let pageItems = config.includeMarkups ? reviewItems.filter { $0.pageIndex == safeIdx && $0.isVisible } : []

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = nsCtx
        let ctx = nsCtx.cgContext
        ctx.interpolationQuality = .high
        ctx.setAllowsAntialiasing(true)
        ctx.setShouldAntialias(true)

        // Render in logical PDF scale scaled cleanly into pixels so markup pill fonts stay proportional
        let baseLogicalEdge: CGFloat = 1190.55
        let pixelScale = CGFloat(max(pixelW, pixelH)) / baseLogicalEdge
        let logicalSize = CGSize(width: CGFloat(pixelW) / pixelScale, height: CGFloat(pixelH) / pixelScale)

        ctx.scaleBy(x: pixelScale, y: pixelScale)
        drawFormattedPage(
            page: page,
            srcRect: srcRect,
            destSize: logicalSize,
            margin: 0.0,
            colorMode: config.colorMode,
            thickenLines: config.thickenLines,
            mapping: mapping,
            items: pageItems,
            unit: unit,
            calibrationFactor: calibrationFactor,
            in: ctx
        )
        NSGraphicsContext.restoreGraphicsState()

        let fileType: NSBitmapImageRep.FileType = (config.imageFormat == .png) ? .png : .jpeg
        let props: [NSBitmapImageRep.PropertyKey: Any] = (config.imageFormat == .jpeg) ? [.compressionFactor: 0.94] : [:]
        guard let encoded = rep.representation(using: fileType, properties: props) else {
            throw CADEngineError.outputMissing("图片编码失败")
        }
        try encoded.write(to: destinationURL, options: .atomic)
    }

    // MARK: - Live Sheet Thumbnail Preview

    @MainActor
    static func renderPreviewThumbnail(
        sourceRender: CADRenderOutput,
        pageIndex: Int,
        cropRect: CGRect?,
        config: ExportConfiguration,
        reviewItems: [ReviewItem],
        unit: MeasurementUnit,
        calibrationFactor: Double,
        maxDimension: CGFloat = 520
    ) -> NSImage? {
        guard let doc = PDFDocument(url: sourceRender.pdfURL) else { return nil }
        let safeIdx = min(max(0, pageIndex), max(0, doc.pageCount - 1))
        guard let page = doc.page(at: safeIdx) else { return nil }

        let pageBox = page.bounds(for: .mediaBox)
        let srcRect = clampedSourceRect(cropRect, inside: pageBox)
        let aspect = srcRect.width / max(1.0, srcRect.height)

        let logicalSize: CGSize
        let margin: CGFloat
        if config.tab == .image {
            let longEdge: CGFloat = 720
            logicalSize = aspect >= 1.0
                ? CGSize(width: longEdge, height: longEdge / aspect)
                : CGSize(width: longEdge * aspect, height: longEdge)
            margin = 0.0
        } else {
            logicalSize = config.paperSize.pageSize(orientation: config.orientation, contentAspect: aspect)
            margin = config.paperSize == .auto ? 0.0 : 18.0
        }

        let thumbScale = maxDimension / max(1.0, max(logicalSize.width, logicalSize.height))
        let pixelW = max(1, Int(round(logicalSize.width * thumbScale)))
        let pixelH = max(1, Int(round(logicalSize.height * thumbScale)))

        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: pixelW,
            pixelsHigh: pixelH,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ), let nsCtx = NSGraphicsContext(bitmapImageRep: rep) else { return nil }

        let mapping = sourceRender.pageMappings.first(where: { $0.pageIndex == safeIdx })
        let pageItems = config.includeMarkups ? reviewItems.filter { $0.pageIndex == safeIdx && $0.isVisible } : []

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = nsCtx
        let ctx = nsCtx.cgContext
        ctx.interpolationQuality = .high
        ctx.scaleBy(x: thumbScale, y: thumbScale)
        drawFormattedPage(
            page: page,
            srcRect: srcRect,
            destSize: logicalSize,
            margin: margin,
            colorMode: config.colorMode,
            thickenLines: config.thickenLines,
            mapping: mapping,
            items: pageItems,
            unit: unit,
            calibrationFactor: calibrationFactor,
            in: ctx
        )
        NSGraphicsContext.restoreGraphicsState()

        let image = NSImage(size: NSSize(width: logicalSize.width * thumbScale / 2.0, height: logicalSize.height * thumbScale / 2.0))
        image.addRepresentation(rep)
        return image
    }

    static func makeTemporaryPreviewURL(baseName: String, ext: String) -> URL {
        let safe = baseName.replacingOccurrences(of: "/", with: "_")
        return previewDir.appendingPathComponent("\(safe)_预览.\(ext)")
    }

    // MARK: - Core Vector Page Composer

    private static func clampedSourceRect(_ cropRect: CGRect?, inside pageBox: CGRect) -> CGRect {
        guard let cropRect else { return pageBox }
        let inter = cropRect.intersection(pageBox)
        guard !inter.isNull, inter.width >= 4, inter.height >= 4 else { return pageBox }
        return inter
    }

    private static func drawFormattedPage(
        page: PDFPage,
        srcRect: CGRect,
        destSize: CGSize,
        margin: CGFloat,
        colorMode: ExportColorMode,
        thickenLines: Bool,
        mapping: CADPageMapping?,
        items: [ReviewItem],
        unit: MeasurementUnit,
        calibrationFactor: Double,
        in ctx: CGContext
    ) {
        // 1. Solid paper/canvas background
        ctx.saveGState()
        ctx.setFillColor(colorMode.backgroundColor.cgColor)
        ctx.fill(CGRect(origin: .zero, size: destSize))

        // 2. Fit srcRect cleanly inside destination paper bounds
        let availW = max(1.0, destSize.width - margin * 2.0)
        let availH = max(1.0, destSize.height - margin * 2.0)
        let scale = min(availW / max(1.0, srcRect.width), availH / max(1.0, srcRect.height))
        let drawW = srcRect.width * scale
        let drawH = srcRect.height * scale
        let offsetX = (destSize.width - drawW) * 0.5
        let offsetY = (destSize.height - drawH) * 0.5
        let contentFrame = CGRect(x: offsetX, y: offsetY, width: drawW, height: drawH)

        // 3. Draw CAD vector page clipped to contentFrame
        ctx.saveGState()
        ctx.clip(to: contentFrame)

        func drawVectorPass(dx: CGFloat, dy: CGFloat) {
            ctx.saveGState()
            ctx.translateBy(x: offsetX - srcRect.minX * scale + dx, y: offsetY - srcRect.minY * scale + dy)
            ctx.scaleBy(x: scale, y: scale)
            page.draw(with: .mediaBox, to: ctx)
            ctx.restoreGState()
        }

        drawVectorPass(dx: 0, dy: 0)

        // Subtle fine-line thickening ("细线防模糊") using non-destructive blend mode
        if thickenLines {
            let d: CGFloat = 0.34
            ctx.saveGState()
            ctx.setBlendMode(colorMode.isDarkBackground ? .lighten : .multiply)
            ctx.setAlpha(0.70)
            drawVectorPass(dx: d, dy: 0)
            drawVectorPass(dx: 0, dy: d)
            ctx.restoreGState()
        }

        // 4. Overlay review measurements & markups
        if let mapping, !items.isEmpty {
            ReviewDrawingRenderer.draw(
                items: items,
                selectedItemID: nil,
                unit: unit,
                calibrationFactor: calibrationFactor,
                in: ctx,
                pointTransform: { cadPt in
                    let pdfPt = mapping.cadToPDF(cadPt)
                    return CGPoint(
                        x: offsetX + (pdfPt.x - srcRect.minX) * scale,
                        y: offsetY + (pdfPt.y - srcRect.minY) * scale
                    )
                },
                isFlipped: false
            )
        }

        ctx.restoreGState()
        ctx.restoreGState()
    }
}

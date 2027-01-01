import AppKit
import CoreGraphics
import Foundation
import PDFKit
import zlib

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

    /// Loads source PDFDocument, optionally scaling vector stroke widths (`<num> w`) directly inside PDF streams
    /// so exported PDFs remain 100% single-pass pure vector with zero rasterization and zero duplicated text.
    private static func loadVectorDocument(from url: URL, thickenLines: Bool) -> PDFDocument? {
        guard let original = PDFDocument(url: url) else { return nil }
        guard thickenLines else { return original }
        if let thickened = thickenPDFVectorLines(sourceURL: url, expectedPageCount: original.pageCount, factor: 1.8) {
            return thickened
        }
        return original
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
        guard let doc = loadVectorDocument(from: sourceRender.pdfURL, thickenLines: config.thickenLines) else {
            throw CADEngineError.outputMissing("无法读取源矢量 PDF")
        }
        let safeIdx = min(max(0, pageIndex), max(0, doc.pageCount - 1))
        guard let page = doc.page(at: safeIdx) else {
            throw CADEngineError.outputMissing("无法定位导出页面")
        }

        let pageBox = page.bounds(for: .mediaBox)
        let srcRect = clampedSourceRect(cropRect, inside: pageBox)
        let pageItems = config.includeMarkups ? reviewItems.filter { $0.pageIndex == safeIdx && $0.isVisible } : []

        // Fast-path: single-page full auto-size without markups preserves exact native single-pass vector PDF directly
        if doc.pageCount == 1 && config.paperSize == .auto && cropRect == nil && pageItems.isEmpty {
            if config.thickenLines {
                guard doc.write(to: destinationURL) else {
                    throw CADEngineError.outputMissing("写入矢量 PDF 失败")
                }
            } else {
                if FileManager.default.fileExists(atPath: destinationURL.path) {
                    try FileManager.default.removeItem(at: destinationURL)
                }
                try FileManager.default.copyItem(at: sourceRender.pdfURL, to: destinationURL)
            }
            return
        }

        let aspect = srcRect.width / max(1.0, srcRect.height)
        let targetSize = config.paperSize.pageSize(orientation: config.orientation, contentAspect: aspect)
        var mediaBox = CGRect(origin: .zero, size: targetSize)

        guard let pdfCtx = CGContext(destinationURL as CFURL, mediaBox: &mediaBox, nil) else {
            throw CADEngineError.outputMissing("无法创建导出 PDF 文件")
        }

        let mapping = sourceRender.pageMappings.first(where: { $0.pageIndex == safeIdx })

        var box = mediaBox
        let boxData = Data(bytes: &box, count: MemoryLayout<CGRect>.size) as CFData
        pdfCtx.beginPDFPage([kCGPDFContextMediaBox: boxData] as CFDictionary)
        drawFormattedPage(
            page: page,
            srcRect: srcRect,
            destSize: targetSize,
            margin: config.paperSize == .auto ? 0.0 : 18.0,
            colorMode: config.colorMode,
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
        guard let doc = loadVectorDocument(from: sourceRender.pdfURL, thickenLines: config.thickenLines),
              doc.pageCount > 0
        else {
            throw CADEngineError.outputMissing("无法读取多图框 PDF")
        }

        let validIndices = frameIndices.filter { $0 >= 0 && $0 < doc.pageCount }
        let pagesToExport = validIndices.isEmpty ? Array(0..<doc.pageCount) : validIndices

        let hasAnyVisibleMarkups = config.includeMarkups && reviewItems.contains(where: { $0.isVisible && pagesToExport.contains($0.pageIndex) })
        if config.paperSize == .auto && pagesToExport.count == doc.pageCount && !hasAnyVisibleMarkups {
            if config.thickenLines {
                guard doc.write(to: destinationURL) else {
                    throw CADEngineError.outputMissing("写入多页矢量 PDF 失败")
                }
            } else {
                if FileManager.default.fileExists(atPath: destinationURL.path) {
                    try FileManager.default.removeItem(at: destinationURL)
                }
                try FileManager.default.copyItem(at: sourceRender.pdfURL, to: destinationURL)
            }
            return
        }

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
        guard let doc = loadVectorDocument(from: sourceRender.pdfURL, thickenLines: config.thickenLines) else {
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
        maxDimension: CGFloat = 920
    ) -> NSImage? {
        guard let doc = loadVectorDocument(from: sourceRender.pdfURL, thickenLines: config.thickenLines) else { return nil }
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

    // MARK: - Core Single-Pass Pure Vector Page Composer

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

        // 3. Single-pass pure vector CAD page draw (zero rasterization, infinite zoom, single clean text layer)
        ctx.saveGState()
        ctx.clip(to: contentFrame)
        ctx.saveGState()
        ctx.translateBy(x: offsetX - srcRect.minX * scale, y: offsetY - srcRect.minY * scale)
        ctx.scaleBy(x: scale, y: scale)
        page.draw(with: .mediaBox, to: ctx)
        ctx.restoreGState()

        // 4. Overlay vector review measurements & markups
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

    // MARK: - Pure-Vector PDF Stroke Width Scaling (`<num> w`)

    private static func thickenPDFVectorLines(sourceURL: URL, expectedPageCount: Int, factor: Double) -> PDFDocument? {
        guard let raw = try? Data(contentsOf: sourceURL),
              let latin = String(data: raw, encoding: .isoLatin1),
              let objRegex = try? NSRegularExpression(pattern: "(\\d+\\s+\\d+\\s+obj\\b[\\s\\S]*?\\bendobj)"),
              let wRegex = try? NSRegularExpression(pattern: "(?<=\\s)([0-9]+(?:\\.[0-9]+)?)(\\s+w)(?=\\s|$)"),
              let lenRegex = try? NSRegularExpression(pattern: "/Length\\s+(\\d+)(?!\\s+\\d+\\s+R)")
        else { return nil }

        let matches = objRegex.matches(in: latin, range: NSRange(latin.startIndex..., in: latin))
        guard !matches.isEmpty else { return nil }

        guard let headerBytes = "%PDF-1.4\n%\u{00E2}\u{00E3}\u{00CF}\u{00D3}\n".data(using: .isoLatin1),
              let streamTag = "stream\n".data(using: .isoLatin1),
              let newlineByte = "\n".data(using: .isoLatin1)
        else { return nil }

        var out = Data(headerBytes)
        var offsets: [Int: Int] = [:]
        var maxObjNum = 0

        for m in matches {
            let objStr = (latin as NSString).substring(with: m.range)
            let objNum = Int(objStr.split(separator: " ").first ?? "") ?? 0
            if objNum > maxObjNum { maxObjNum = objNum }
            offsets[objNum] = out.count

            if let sStart = objStr.range(of: "stream\n") ?? objStr.range(of: "stream\r\n"),
               let sEnd = objStr.range(of: "\nendstream") ?? objStr.range(of: "\r\nendstream"),
               sStart.upperBound <= sEnd.lowerBound {
                let header = String(objStr[..<sStart.lowerBound])
                let footer = String(objStr[sEnd.lowerBound...])
                let bodyStr = String(objStr[sStart.upperBound..<sEnd.lowerBound])
                let isFlate = header.contains("/FlateDecode")
                let isFontOrImage = header.contains("/Subtype /Image") || header.contains("/Length1")
                let hasDirectLength = lenRegex.firstMatch(in: header, range: NSRange(location: 0, length: (header as NSString).length)) != nil

                if !isFontOrImage && hasDirectLength,
                   let rawBody = bodyStr.data(using: .isoLatin1),
                   let decodedData = isFlate ? decompressZlib(rawBody) : rawBody,
                   let decodedStr = String(data: decodedData, encoding: .isoLatin1) {
                    let ns = NSMutableString(string: decodedStr)
                    let hits = wRegex.matches(in: decodedStr, range: NSRange(location: 0, length: ns.length))
                    if !hits.isEmpty {
                        for hit in hits.reversed() {
                            let valStr = ns.substring(with: hit.range(at: 1))
                            if let v = Double(valStr), v > 0 {
                                let scaled = max(0.6, v * factor)
                                ns.replaceCharacters(in: hit.range, with: String(format: "%.3f w", scaled))
                            }
                        }
                        if let modData = (ns as String).data(using: .isoLatin1),
                           let reEncoded = isFlate ? compressZlib(modData) : modData,
                           let newHeaderData = lenRegex.stringByReplacingMatches(
                               in: header,
                               range: NSRange(location: 0, length: (header as NSString).length),
                               withTemplate: "/Length \(reEncoded.count)"
                           ).data(using: .isoLatin1),
                           let footerData = footer.data(using: .isoLatin1) {
                            out.append(newHeaderData)
                            out.append(streamTag)
                            out.append(reEncoded)
                            out.append(footerData)
                            out.append(newlineByte)
                            continue
                        }
                    }
                }
            }

            if let objData = objStr.data(using: .isoLatin1) {
                out.append(objData)
                out.append(newlineByte)
            }
        }

        guard let trailerRange = latin.range(of: "trailer"),
              let startxrefRange = latin.range(of: "startxref", range: trailerRange.lowerBound..<latin.endIndex)
        else { return nil }

        let trailerDict = String(latin[trailerRange.lowerBound..<startxrefRange.lowerBound])
        let xrefOffset = out.count
        var xref = "xref\n0 \(maxObjNum + 1)\n0000000000 65535 f \n"
        for n in 1...maxObjNum {
            if let off = offsets[n] {
                xref += String(format: "%010d 00000 n \n", off)
            } else {
                xref += "0000000000 65535 f \n"
            }
        }
        xref += trailerDict
        xref += "startxref\n\(xrefOffset)\n%%EOF\n"
        guard let xrefData = xref.data(using: .isoLatin1) else { return nil }
        out.append(xrefData)

        guard let doc = PDFDocument(data: out), doc.pageCount == expectedPageCount else { return nil }
        return doc
    }

    private static func decompressZlib(_ data: Data) -> Data? {
        var stream = z_stream()
        guard inflateInit_(&stream, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size)) == Z_OK else { return nil }
        defer { inflateEnd(&stream) }

        var out = Data()
        let chunkSize = 65536
        var buffer = [UInt8](repeating: 0, count: chunkSize)

        let status: Int32 = data.withUnsafeBytes { rawBuf in
            guard let base = rawBuf.bindMemory(to: Bytef.self).baseAddress else { return Z_DATA_ERROR }
            stream.next_in = UnsafeMutablePointer(mutating: base)
            stream.avail_in = uInt(data.count)
            while true {
                let ret: Int32 = buffer.withUnsafeMutableBytes { outBuf in
                    stream.next_out = outBuf.bindMemory(to: Bytef.self).baseAddress
                    stream.avail_out = uInt(chunkSize)
                    return inflate(&stream, Z_NO_FLUSH)
                }
                let produced = chunkSize - Int(stream.avail_out)
                if produced > 0 { out.append(buffer, count: produced) }
                if ret == Z_STREAM_END { return Z_OK }
                if ret != Z_OK { return ret }
            }
        }
        return status == Z_OK ? out : nil
    }

    private static func compressZlib(_ data: Data) -> Data? {
        var stream = z_stream()
        guard deflateInit_(&stream, Z_DEFAULT_COMPRESSION, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size)) == Z_OK else { return nil }
        defer { deflateEnd(&stream) }

        var out = Data()
        let chunkSize = 65536
        var buffer = [UInt8](repeating: 0, count: chunkSize)

        let status: Int32 = data.withUnsafeBytes { rawBuf in
            guard let base = rawBuf.bindMemory(to: Bytef.self).baseAddress else { return Z_DATA_ERROR }
            stream.next_in = UnsafeMutablePointer(mutating: base)
            stream.avail_in = uInt(data.count)
            while true {
                let ret: Int32 = buffer.withUnsafeMutableBytes { outBuf in
                    stream.next_out = outBuf.bindMemory(to: Bytef.self).baseAddress
                    stream.avail_out = uInt(chunkSize)
                    return deflate(&stream, Z_FINISH)
                }
                let produced = chunkSize - Int(stream.avail_out)
                if produced > 0 { out.append(buffer, count: produced) }
                if ret == Z_STREAM_END { return Z_OK }
                if ret != Z_OK { return ret }
            }
        }
        return status == Z_OK ? out : nil
    }
}

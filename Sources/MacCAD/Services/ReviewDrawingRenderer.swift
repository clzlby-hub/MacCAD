import AppKit
import CoreGraphics
import Foundation
import PDFKit

enum ReviewDrawingRenderer {
    static func draw(
        items: [ReviewItem],
        selectedItemID: UUID?,
        unit: MeasurementUnit,
        calibrationFactor: Double,
        in ctx: CGContext,
        pointTransform: (CADPoint) -> CGPoint,
        isFlipped: Bool
    ) {
        for item in items where item.isVisible {
            let isSelected = (item.id == selectedItemID)
            let baseColor = NSColor.fromHex(item.colorHex)
            let strokeWidth = CGFloat(item.lineWidth) + (isSelected ? 1.2 : 0.0)
            let pts = item.points.map(pointTransform)
            guard !pts.isEmpty else { continue }

            ctx.saveGState()
            if isSelected {
                ctx.setShadow(offset: .zero, blur: 6, color: baseColor.withAlphaComponent(0.75).cgColor)
            }

            switch item.kind {
            case .distance:
                if pts.count >= 2 {
                    drawDistance(
                        from: pts[0],
                        to: pts[1],
                        label: item.primarySummary(unit: unit, calibration: calibrationFactor),
                        sublabel: item.note.isEmpty ? nil : item.note,
                        color: baseColor,
                        lineWidth: strokeWidth,
                        in: ctx,
                        isFlipped: isFlipped
                    )
                }

            case .polyline:
                if pts.count >= 2 {
                    drawPolyline(
                        points: pts,
                        label: item.primarySummary(unit: unit, calibration: calibrationFactor),
                        color: baseColor,
                        lineWidth: strokeWidth,
                        in: ctx,
                        isFlipped: isFlipped
                    )
                }

            case .angle:
                if pts.count >= 3 {
                    drawAngle(
                        a: pts[0],
                        vertex: pts[1],
                        b: pts[2],
                        label: item.primarySummary(unit: unit, calibration: calibrationFactor),
                        color: baseColor,
                        lineWidth: strokeWidth,
                        in: ctx,
                        isFlipped: isFlipped
                    )
                }

            case .area:
                if pts.count >= 3 {
                    drawAreaPolygon(
                        points: pts,
                        label: item.primarySummary(unit: unit, calibration: calibrationFactor),
                        color: baseColor,
                        lineWidth: strokeWidth,
                        in: ctx,
                        isFlipped: isFlipped
                    )
                }

            case .coordinate:
                drawCoordinatePin(
                    at: pts[0],
                    label: item.primarySummary(unit: unit, calibration: calibrationFactor),
                    color: baseColor,
                    in: ctx,
                    isFlipped: isFlipped
                )

            case .arrow:
                if pts.count >= 2 {
                    drawArrow(
                        from: pts[0],
                        to: pts[1],
                        note: item.note,
                        color: baseColor,
                        lineWidth: strokeWidth,
                        in: ctx,
                        isFlipped: isFlipped
                    )
                }

            case .rect:
                if pts.count >= 2 {
                    drawRectMarkup(
                        from: pts[0],
                        to: pts[1],
                        note: item.note,
                        color: baseColor,
                        lineWidth: strokeWidth,
                        in: ctx,
                        isFlipped: isFlipped
                    )
                }

            case .cloud:
                if pts.count >= 2 {
                    drawRevisionCloud(
                        from: pts[0],
                        to: pts[1],
                        note: item.note,
                        color: baseColor,
                        lineWidth: strokeWidth,
                        in: ctx,
                        isFlipped: isFlipped
                    )
                }

            case .freehand:
                if pts.count >= 2 {
                    ctx.setStrokeColor(baseColor.cgColor)
                    ctx.setLineWidth(strokeWidth)
                    ctx.setLineCap(.round)
                    ctx.setLineJoin(.round)
                    ctx.beginPath()
                    ctx.move(to: pts[0])
                    for p in pts.dropFirst() {
                        ctx.addLine(to: p)
                    }
                    ctx.strokePath()
                    if !item.note.isEmpty, let last = pts.last {
                        drawPillLabel(item.note, at: CGPoint(x: last.x, y: last.y + (isFlipped ? -14 : 14)), accent: baseColor, in: ctx, isFlipped: isFlipped)
                    }
                }

            case .text:
                let text = item.note.isEmpty ? "批注" : item.note
                drawCoordinatePin(at: pts[0], label: text, color: baseColor, in: ctx, isFlipped: isFlipped)
            }

            ctx.restoreGState()
        }
    }

    // MARK: - Primitive Renderers

    static func drawDistance(
        from p0: CGPoint,
        to p1: CGPoint,
        label: String,
        sublabel: String?,
        color: NSColor,
        lineWidth: CGFloat,
        in ctx: CGContext,
        isFlipped: Bool
    ) {
        ctx.setStrokeColor(color.cgColor)
        ctx.setLineWidth(lineWidth)
        ctx.setLineCap(.round)
        ctx.beginPath()
        ctx.move(to: p0)
        ctx.addLine(to: p1)
        ctx.strokePath()

        // Perpendicular end ticks + crisp endpoint dots
        let angle = atan2(p1.y - p0.y, p1.x - p0.x)
        let perp = angle + .pi / 2.0
        let tickLen: CGFloat = 6.0
        for p in [p0, p1] {
            ctx.beginPath()
            ctx.move(to: CGPoint(x: p.x - cos(perp) * tickLen, y: p.y - sin(perp) * tickLen))
            ctx.addLine(to: CGPoint(x: p.x + cos(perp) * tickLen, y: p.y + sin(perp) * tickLen))
            ctx.strokePath()

            ctx.setFillColor(color.cgColor)
            ctx.fillEllipse(in: CGRect(x: p.x - 3, y: p.y - 3, width: 6, height: 6))
        }

        let mid = CGPoint(x: (p0.x + p1.x) / 2.0, y: (p0.y + p1.y) / 2.0)
        let fullText = sublabel.map { "\(label) · \($0)" } ?? label
        drawPillLabel(fullText, at: CGPoint(x: mid.x, y: mid.y + (isFlipped ? -14 : 14)), accent: color, in: ctx, isFlipped: isFlipped)
    }

    static func drawPolyline(
        points: [CGPoint],
        label: String,
        color: NSColor,
        lineWidth: CGFloat,
        in ctx: CGContext,
        isFlipped: Bool
    ) {
        ctx.setStrokeColor(color.cgColor)
        ctx.setLineWidth(lineWidth)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        ctx.beginPath()
        ctx.move(to: points[0])
        for p in points.dropFirst() {
            ctx.addLine(to: p)
        }
        ctx.strokePath()

        ctx.setFillColor(color.cgColor)
        for p in points {
            ctx.fillEllipse(in: CGRect(x: p.x - 3, y: p.y - 3, width: 6, height: 6))
        }

        if let last = points.last {
            drawPillLabel(label, at: CGPoint(x: last.x, y: last.y + (isFlipped ? -16 : 16)), accent: color, in: ctx, isFlipped: isFlipped)
        }
    }

    static func drawAngle(
        a: CGPoint,
        vertex: CGPoint,
        b: CGPoint,
        label: String,
        color: NSColor,
        lineWidth: CGFloat,
        in ctx: CGContext,
        isFlipped: Bool
    ) {
        ctx.setStrokeColor(color.cgColor)
        ctx.setLineWidth(lineWidth)
        ctx.setLineCap(.round)
        ctx.beginPath()
        ctx.move(to: a)
        ctx.addLine(to: vertex)
        ctx.addLine(to: b)
        ctx.strokePath()

        // Arc sector near vertex
        let a1 = atan2(a.y - vertex.y, a.x - vertex.x)
        let a2 = atan2(b.y - vertex.y, b.x - vertex.x)
        let d1 = hypot(a.x - vertex.x, a.y - vertex.y)
        let d2 = hypot(b.x - vertex.x, b.y - vertex.y)
        let arcR = max(14.0, min(36.0, min(d1, d2) * 0.4))

        var delta = a2 - a1
        while delta > .pi { delta -= 2 * .pi }
        while delta < -.pi { delta += 2 * .pi }

        ctx.setStrokeColor(color.withAlphaComponent(0.85).cgColor)
        ctx.setLineWidth(max(1.2, lineWidth - 0.5))
        ctx.beginPath()
        ctx.addArc(center: vertex, radius: arcR, startAngle: a1, endAngle: a1 + delta, clockwise: delta < 0)
        ctx.strokePath()

        let midAngle = a1 + delta / 2.0
        let labelPt = CGPoint(x: vertex.x + cos(midAngle) * (arcR + 18), y: vertex.y + sin(midAngle) * (arcR + 18))
        drawPillLabel(label, at: labelPt, accent: color, in: ctx, isFlipped: isFlipped)
    }

    static func drawAreaPolygon(
        points: [CGPoint],
        label: String,
        color: NSColor,
        lineWidth: CGFloat,
        in ctx: CGContext,
        isFlipped: Bool
    ) {
        ctx.beginPath()
        ctx.move(to: points[0])
        for p in points.dropFirst() {
            ctx.addLine(to: p)
        }
        ctx.closePath()

        ctx.setFillColor(color.withAlphaComponent(0.14).cgColor)
        ctx.setStrokeColor(color.cgColor)
        ctx.setLineWidth(lineWidth)
        ctx.setLineJoin(.round)
        ctx.drawPath(using: .fillStroke)

        ctx.setFillColor(color.cgColor)
        for p in points {
            ctx.fillEllipse(in: CGRect(x: p.x - 3, y: p.y - 3, width: 6, height: 6))
        }

        let cx = points.map(\.x).reduce(0, +) / CGFloat(points.count)
        let cy = points.map(\.y).reduce(0, +) / CGFloat(points.count)
        drawPillLabel(label, at: CGPoint(x: cx, y: cy), accent: color, in: ctx, isFlipped: isFlipped)
    }

    static func drawCoordinatePin(
        at p: CGPoint,
        label: String,
        color: NSColor,
        in ctx: CGContext,
        isFlipped: Bool
    ) {
        ctx.setFillColor(color.cgColor)
        ctx.fillEllipse(in: CGRect(x: p.x - 4, y: p.y - 4, width: 8, height: 8))
        ctx.setStrokeColor(NSColor.white.cgColor)
        ctx.setLineWidth(1.5)
        ctx.strokeEllipse(in: CGRect(x: p.x - 4, y: p.y - 4, width: 8, height: 8))

        drawPillLabel(label, at: CGPoint(x: p.x + 12, y: p.y + (isFlipped ? -16 : 16)), accent: color, in: ctx, isFlipped: isFlipped)
    }

    static func drawArrow(
        from p0: CGPoint,
        to p1: CGPoint,
        note: String,
        color: NSColor,
        lineWidth: CGFloat,
        in ctx: CGContext,
        isFlipped: Bool
    ) {
        let angle = atan2(p1.y - p0.y, p1.x - p0.x)
        let headLen: CGFloat = max(10.0, lineWidth * 5.0)
        let headSpread: CGFloat = .pi / 6.5

        let shaftEnd = CGPoint(x: p1.x - cos(angle) * headLen * 0.7, y: p1.y - sin(angle) * headLen * 0.7)
        ctx.setStrokeColor(color.cgColor)
        ctx.setLineWidth(lineWidth)
        ctx.setLineCap(.round)
        ctx.beginPath()
        ctx.move(to: p0)
        ctx.addLine(to: shaftEnd)
        ctx.strokePath()

        let leftWing = CGPoint(x: p1.x - cos(angle - headSpread) * headLen, y: p1.y - sin(angle - headSpread) * headLen)
        let rightWing = CGPoint(x: p1.x - cos(angle + headSpread) * headLen, y: p1.y - sin(angle + headSpread) * headLen)
        ctx.setFillColor(color.cgColor)
        ctx.beginPath()
        ctx.move(to: p1)
        ctx.addLine(to: leftWing)
        ctx.addLine(to: rightWing)
        ctx.closePath()
        ctx.fillPath()

        if !note.isEmpty {
            drawPillLabel(note, at: CGPoint(x: p0.x, y: p0.y + (isFlipped ? -14 : 14)), accent: color, in: ctx, isFlipped: isFlipped)
        }
    }

    static func drawRectMarkup(
        from p0: CGPoint,
        to p1: CGPoint,
        note: String,
        color: NSColor,
        lineWidth: CGFloat,
        in ctx: CGContext,
        isFlipped: Bool
    ) {
        let rect = CGRect(
            x: min(p0.x, p1.x),
            y: min(p0.y, p1.y),
            width: abs(p1.x - p0.x),
            height: abs(p1.y - p0.y)
        )
        ctx.setFillColor(color.withAlphaComponent(0.08).cgColor)
        ctx.setStrokeColor(color.cgColor)
        ctx.setLineWidth(lineWidth)
        let path = CGPath(roundedRect: rect, cornerWidth: 3, cornerHeight: 3, transform: nil)
        ctx.addPath(path)
        ctx.drawPath(using: .fillStroke)

        if !note.isEmpty {
            let yAnchor = isFlipped ? (rect.minY - 12) : (rect.maxY + 12)
            drawPillLabel(note, at: CGPoint(x: rect.midX, y: yAnchor), accent: color, in: ctx, isFlipped: isFlipped)
        }
    }

    static func drawRevisionCloud(
        from p0: CGPoint,
        to p1: CGPoint,
        note: String,
        color: NSColor,
        lineWidth: CGFloat,
        in ctx: CGContext,
        isFlipped: Bool
    ) {
        let minX = min(p0.x, p1.x), maxX = max(p0.x, p1.x)
        let minY = min(p0.y, p1.y), maxY = max(p0.y, p1.y)
        let w = maxX - minX, h = maxY - minY
        guard w > 4, h > 4 else { return }

        // Trace perimeter clockwise with outward scalloped cloud arcs
        let corners: [CGPoint] = isFlipped
            ? [CGPoint(x: minX, y: minY), CGPoint(x: maxX, y: minY), CGPoint(x: maxX, y: maxY), CGPoint(x: minX, y: maxY)]
            : [CGPoint(x: minX, y: maxY), CGPoint(x: maxX, y: maxY), CGPoint(x: maxX, y: minY), CGPoint(x: minX, y: minY)]

        let desiredChord: CGFloat = max(12.0, min(26.0, min(w, h) / 3.0))
        let cloudPath = CGMutablePath()
        cloudPath.move(to: corners[0])

        for edgeIdx in 0..<4 {
            let start = corners[edgeIdx]
            let end = corners[(edgeIdx + 1) % 4]
            let edgeLen = hypot(end.x - start.x, end.y - start.y)
            let n = max(2, Int(round(edgeLen / desiredChord)))
            let dx = (end.x - start.x) / CGFloat(n)
            let dy = (end.y - start.y) / CGFloat(n)
            let chord = edgeLen / CGFloat(n)
            let bulge = chord * 0.42
            // Outward normal for clockwise traversal
            let ux = (end.x - start.x) / max(1e-5, edgeLen)
            let uy = (end.y - start.y) / max(1e-5, edgeLen)
            let nx: CGFloat = isFlipped ? uy : -uy
            let ny: CGFloat = isFlipped ? -ux : ux

            for s in 0..<n {
                let a = CGPoint(x: start.x + dx * CGFloat(s), y: start.y + dy * CGFloat(s))
                let b = CGPoint(x: start.x + dx * CGFloat(s + 1), y: start.y + dy * CGFloat(s + 1))
                let c1 = CGPoint(x: a.x + dx * 0.25 + nx * bulge, y: a.y + dy * 0.25 + ny * bulge)
                let c2 = CGPoint(x: a.x + dx * 0.75 + nx * bulge, y: a.y + dy * 0.75 + ny * bulge)
                cloudPath.addCurve(to: b, control1: c1, control2: c2)
            }
        }
        cloudPath.closeSubpath()

        ctx.setFillColor(color.withAlphaComponent(0.08).cgColor)
        ctx.setStrokeColor(color.cgColor)
        ctx.setLineWidth(lineWidth)
        ctx.setLineJoin(.round)
        ctx.addPath(cloudPath)
        ctx.drawPath(using: .fillStroke)

        if !note.isEmpty {
            let yAnchor = isFlipped ? (minY - 14) : (maxY + 14)
            drawPillLabel(note, at: CGPoint(x: (minX + maxX) / 2.0, y: yAnchor), accent: color, in: ctx, isFlipped: isFlipped)
        }
    }

    static func drawPillLabel(
        _ text: String,
        at center: CGPoint,
        accent: NSColor,
        in ctx: CGContext,
        isFlipped: Bool
    ) {
        let font = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .semibold)
        let attrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: NSColor.white,
        ]
        let nsStr = text as NSString
        let size = nsStr.size(withAttributes: attrs)
        let padX: CGFloat = 7
        let padY: CGFloat = 3
        let rect = CGRect(
            x: center.x - (size.width + padX * 2) / 2.0,
            y: center.y - (size.height + padY * 2) / 2.0,
            width: size.width + padX * 2,
            height: size.height + padY * 2
        )

        ctx.saveGState()
        let bgPath = CGPath(roundedRect: rect, cornerWidth: 5, cornerHeight: 5, transform: nil)
        ctx.setFillColor(NSColor(red: 0.08, green: 0.09, blue: 0.11, alpha: 0.90).cgColor)
        ctx.setStrokeColor(accent.withAlphaComponent(0.9).cgColor)
        ctx.setLineWidth(1.0)
        ctx.addPath(bgPath)
        ctx.drawPath(using: .fillStroke)

        NSGraphicsContext.saveGraphicsState()
        let nsCtx = NSGraphicsContext(cgContext: ctx, flipped: isFlipped)
        NSGraphicsContext.current = nsCtx
        let textOrigin = CGPoint(x: rect.minX + padX, y: rect.minY + padY)
        nsStr.draw(at: textOrigin, withAttributes: attrs)
        NSGraphicsContext.restoreGraphicsState()
        ctx.restoreGState()
    }

    // MARK: - Annotated Export (Vector PDF & High-Res PNG)

    static func exportAnnotatedPDF(
        sourcePDFURL: URL,
        destinationURL: URL,
        pageMappings: [CADPageMapping],
        items: [ReviewItem],
        unit: MeasurementUnit,
        calibrationFactor: Double
    ) throws {
        guard let doc = PDFDocument(url: sourcePDFURL) else {
            throw CADEngineError.outputMissing("无法读取源渲染 PDF")
        }
        var mediaBox = doc.page(at: 0)?.bounds(for: .mediaBox) ?? CGRect(x: 0, y: 0, width: 1190.55, height: 841.89)
        guard let pdfCtx = CGContext(destinationURL as CFURL, mediaBox: &mediaBox, nil) else {
            throw CADEngineError.outputMissing("无法创建导出 PDF 上下文")
        }

        for idx in 0..<doc.pageCount {
            guard let page = doc.page(at: idx) else { continue }
            var pageBox = page.bounds(for: .mediaBox)
            let boxData = Data(bytes: &pageBox, count: MemoryLayout<CGRect>.size) as CFData
            let pageInfo: [CFString: Any] = [kCGPDFContextMediaBox: boxData]
            pdfCtx.beginPDFPage(pageInfo as CFDictionary)
            page.draw(with: .mediaBox, to: pdfCtx)

            let mapping = pageMappings.first(where: { $0.pageIndex == idx })
            if let mapping {
                let pageItems = items.filter { $0.pageIndex == idx && $0.isVisible }
                if !pageItems.isEmpty {
                    draw(
                        items: pageItems,
                        selectedItemID: nil,
                        unit: unit,
                        calibrationFactor: calibrationFactor,
                        in: pdfCtx,
                        pointTransform: { mapping.cadToPDF($0) },
                        isFlipped: false
                    )
                }
            }
            pdfCtx.endPDFPage()
        }
        pdfCtx.closePDF()
    }

    static func exportAnnotatedPNG(
        sourcePDFURL: URL,
        pageIndex: Int,
        destinationURL: URL,
        pageMappings: [CADPageMapping],
        items: [ReviewItem],
        unit: MeasurementUnit,
        calibrationFactor: Double,
        theme: CADTheme
    ) throws {
        guard let doc = PDFDocument(url: sourcePDFURL),
              let page = doc.page(at: min(max(0, pageIndex), max(0, doc.pageCount - 1)))
        else {
            throw CADEngineError.outputMissing("无法读取渲染页面")
        }
        let pageBox = page.bounds(for: .mediaBox)
        let maxEdge: CGFloat = 3200.0
        let scale = maxEdge / max(pageBox.width, pageBox.height)
        let pixelW = max(1, Int(round(pageBox.width * scale)))
        let pixelH = max(1, Int(round(pageBox.height * scale)))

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
        ), let nsCtx = NSGraphicsContext(bitmapImageRep: rep) else {
            throw CADEngineError.outputMissing("无法创建 PNG 位图上下文")
        }

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = nsCtx
        let ctx = nsCtx.cgContext
        ctx.setFillColor((theme == .dark ? NSColor(red: 0.085, green: 0.090, blue: 0.102, alpha: 1.0) : NSColor.white).cgColor)
        ctx.fill(CGRect(x: 0, y: 0, width: pixelW, height: pixelH))
        ctx.scaleBy(x: scale, y: scale)
        page.draw(with: .mediaBox, to: ctx)

        if let mapping = pageMappings.first(where: { $0.pageIndex == pageIndex }) {
            let pageItems = items.filter { $0.pageIndex == pageIndex && $0.isVisible }
            if !pageItems.isEmpty {
                draw(
                    items: pageItems,
                    selectedItemID: nil,
                    unit: unit,
                    calibrationFactor: calibrationFactor,
                    in: ctx,
                    pointTransform: { mapping.cadToPDF($0) },
                    isFlipped: false
                )
            }
        }
        NSGraphicsContext.restoreGraphicsState()

        guard let pngData = rep.representation(using: .png, properties: [:]) else {
            throw CADEngineError.outputMissing("PNG 编码失败")
        }
        try pngData.write(to: destinationURL, options: .atomic)
    }
}

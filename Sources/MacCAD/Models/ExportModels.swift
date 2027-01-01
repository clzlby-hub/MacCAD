import AppKit
import CoreGraphics
import Foundation
import SwiftUI

enum ExportTab: String, CaseIterable, Identifiable {
    case singlePDF = "singlePDF"
    case multiPDF = "multiPDF"
    case image = "image"
    case original = "original"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .singlePDF: return "单页 PDF"
        case .multiPDF: return "多页 PDF"
        case .image: return "导出图片"
        case .original: return "原图纸"
        }
    }
}

enum ExportScope: String, CaseIterable, Identifiable {
    case fullDrawing = "fullDrawing"
    case currentView = "currentView"
    case cropRegion = "cropRegion"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .fullDrawing: return "全图"
        case .currentView: return "当前视图"
        case .cropRegion: return "框选范围"
        }
    }

    var systemImage: String? {
        switch self {
        case .cropRegion: return "crop"
        default: return nil
        }
    }
}

enum ExportPaperSize: String, CaseIterable, Identifiable {
    case auto = "auto"
    case a4 = "a4"
    case a3 = "a3"
    case a2 = "a2"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .auto: return "自适应"
        case .a4: return "A4"
        case .a3: return "A3"
        case .a2: return "A2"
        }
    }

    /// ISO 216 page dimensions in PDF points (72 pt = 25.4 mm)
    func pageSize(orientation: ExportOrientation, contentAspect: CGFloat) -> CGSize {
        let safeAspect = max(0.2, min(5.0, contentAspect))
        switch self {
        case .auto:
            let longEdge: CGFloat = 1190.55
            if safeAspect >= 1.0 {
                return CGSize(width: longEdge, height: longEdge / safeAspect)
            } else {
                return CGSize(width: longEdge * safeAspect, height: longEdge)
            }
        case .a4:
            return orientation == .landscape
                ? CGSize(width: 841.89, height: 595.28)
                : CGSize(width: 595.28, height: 841.89)
        case .a3:
            return orientation == .landscape
                ? CGSize(width: 1190.55, height: 841.89)
                : CGSize(width: 841.89, height: 1190.55)
        case .a2:
            return orientation == .landscape
                ? CGSize(width: 1683.78, height: 1190.55)
                : CGSize(width: 1190.55, height: 1683.78)
        }
    }
}

enum ExportOrientation: String, CaseIterable, Identifiable {
    case landscape = "landscape"
    case portrait = "portrait"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .landscape: return "横向"
        case .portrait: return "纵向"
        }
    }
}

enum ExportColorMode: String, CaseIterable, Identifiable {
    case whiteColor = "whiteColor"
    case whiteBW = "whiteBW"
    case darkOriginal = "darkOriginal"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .whiteColor: return "白底彩色"
        case .whiteBW: return "白底黑白"
        case .darkOriginal: return "暗底原色"
        }
    }

    var cadTheme: CADTheme {
        switch self {
        case .whiteColor: return .color
        case .whiteBW: return .bw
        case .darkOriginal: return .dark
        }
    }

    var isDarkBackground: Bool {
        self == .darkOriginal
    }

    var backgroundColor: NSColor {
        switch self {
        case .whiteColor, .whiteBW:
            return NSColor.white
        case .darkOriginal:
            return NSColor(red: 0.085, green: 0.090, blue: 0.102, alpha: 1.0)
        }
    }
}

enum ExportImageClarity: String, CaseIterable, Identifiable {
    case hd2x = "hd2x"
    case uhd4x = "uhd4x"
    case print6x = "print6x"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .hd2x: return "高清 2×"
        case .uhd4x: return "超清 4×"
        case .print6x: return "印刷 6×"
        }
    }

    var maxPixelEdge: CGFloat {
        switch self {
        case .hd2x: return 2048
        case .uhd4x: return 3840
        case .print6x: return 5760
        }
    }
}

enum ExportImageFormat: String, CaseIterable, Identifiable {
    case png = "png"
    case jpeg = "jpg"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .png: return "PNG"
        case .jpeg: return "JPEG"
        }
    }
}

struct ExportCropSelection: Equatable {
    let pageIndex: Int
    let pdfRect: CGRect
}

struct ExportConfiguration: Equatable {
    var tab: ExportTab = .singlePDF
    var scope: ExportScope = .fullDrawing
    var paperSize: ExportPaperSize = .a3
    var orientation: ExportOrientation = .landscape
    var colorMode: ExportColorMode = .whiteColor
    var thickenLines: Bool = false
    var includeMarkups: Bool = true
    var clarity: ExportImageClarity = .uhd4x
    var imageFormat: ExportImageFormat = .png
    var selectedFrameIndices: Set<Int> = [0]

    func pdfBadgeText(contentAspect: CGFloat) -> String {
        if paperSize == .auto {
            return "自适应 · 矢量"
        }
        return "\(paperSize.title) \(orientation.title) · 矢量"
    }

    func imagePixelSize(for sourceRect: CGRect) -> (width: Int, height: Int) {
        let w = max(1.0, sourceRect.width)
        let h = max(1.0, sourceRect.height)
        let scale = clarity.maxPixelEdge / max(w, h)
        let pxW = max(1, Int(round(w * scale)))
        let pxH = max(1, Int(round(h * scale)))
        return (pxW, pxH)
    }
}

final class CanvasViewportBridge {
    var captureVisiblePDFRect: (() -> ExportCropSelection?)?
}

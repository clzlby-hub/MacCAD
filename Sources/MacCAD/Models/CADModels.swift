import Foundation
import SwiftUI

enum AppAppearance: String, CaseIterable, Identifiable {
    case dark = "dark"
    case light = "light"
    case system = "system"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .dark: return "深色专业"
        case .light: return "浅色"
        case .system: return "跟随系统"
        }
    }

    var colorScheme: ColorScheme? {
        switch self {
        case .dark: return .dark
        case .light: return .light
        case .system: return nil
        }
    }
}

enum CanvasTool: String, CaseIterable, Identifiable {
    case pan = "pan"
    case select = "select"
    case zoomBox = "zoomBox"
    case exportCrop = "exportCrop"
    // Measurement tools
    case measureDistance = "measureDistance"
    case measurePolyline = "measurePolyline"
    case measureAngle = "measureAngle"
    case measureArea = "measureArea"
    case measurePoint = "measurePoint"
    case calibrateScale = "calibrateScale"
    // Review markup tools
    case markupArrow = "markupArrow"
    case markupRect = "markupRect"
    case markupCloud = "markupCloud"
    case markupFreehand = "markupFreehand"
    case markupText = "markupText"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .pan: return "抓手平移"
        case .select: return "选择文本"
        case .zoomBox: return "框选放大"
        case .exportCrop: return "框选导出范围"
        case .measureDistance: return "两点测距"
        case .measurePolyline: return "连续测距"
        case .measureAngle: return "角度测量"
        case .measureArea: return "面积周长"
        case .measurePoint: return "点坐标"
        case .calibrateScale: return "比例校准"
        case .markupArrow: return "箭头批注"
        case .markupRect: return "矩形框"
        case .markupCloud: return "修订云线"
        case .markupFreehand: return "手绘线"
        case .markupText: return "文字批注"
        }
    }

    var shortTitle: String {
        switch self {
        case .pan: return "抓手"
        case .select: return "选择"
        case .zoomBox: return "框选"
        case .exportCrop: return "框选导出"
        case .measureDistance: return "距离"
        case .measurePolyline: return "连续"
        case .measureAngle: return "角度"
        case .measureArea: return "面积"
        case .measurePoint: return "坐标"
        case .calibrateScale: return "校准"
        case .markupArrow: return "箭头"
        case .markupRect: return "矩形"
        case .markupCloud: return "云线"
        case .markupFreehand: return "手绘"
        case .markupText: return "文字"
        }
    }

    var systemImage: String {
        switch self {
        case .pan: return "hand.raised"
        case .select: return "cursorarrow"
        case .zoomBox: return "viewfinder"
        case .exportCrop: return "crop"
        case .measureDistance: return "ruler"
        case .measurePolyline: return "point.topleft.down.to.point.bottomright.curvepath"
        case .measureAngle: return "angle"
        case .measureArea: return "pentagon"
        case .measurePoint: return "scope"
        case .calibrateScale: return "tuningfork"
        case .markupArrow: return "arrow.up.right"
        case .markupRect: return "rectangle"
        case .markupCloud: return "cloud"
        case .markupFreehand: return "scribble.variable"
        case .markupText: return "textformat"
        }
    }

    var isZoomTool: Bool {
        self == .zoomBox
    }

    var isMeasureTool: Bool {
        switch self {
        case .measureDistance, .measurePolyline, .measureAngle, .measureArea, .measurePoint, .calibrateScale:
            return true
        default:
            return false
        }
    }

    var isMarkupTool: Bool {
        switch self {
        case .markupArrow, .markupRect, .markupCloud, .markupFreehand, .markupText:
            return true
        default:
            return false
        }
    }

    static let measureTools: [CanvasTool] = [
        .measureDistance, .measurePolyline, .measureAngle, .measureArea, .measurePoint, .calibrateScale
    ]

    static let markupTools: [CanvasTool] = [
        .markupArrow, .markupRect, .markupCloud, .markupFreehand, .markupText
    ]
}

enum CADTheme: String, CaseIterable, Identifiable {
    case dark = "dark"
    case color = "color"
    case bw = "bw"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .dark: return "暗黑"
        case .color: return "彩色"
        case .bw: return "黑白"
        }
    }

    var next: CADTheme {
        switch self {
        case .dark: return .color
        case .color: return .bw
        case .bw: return .dark
        }
    }
}

enum CADExportFormat: String, CaseIterable, Identifiable {
    case pdf = "pdf"
    case png = "png"
    case svg = "svg"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .pdf: return "PDF"
        case .png: return "PNG"
        case .svg: return "SVG"
        }
    }
}

enum InspectorTab: String, CaseIterable, Identifiable {
    case layers = "layers"
    case review = "review"
    case text = "text"
    case info = "info"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .layers: return "图层"
        case .review: return "审阅"
        case .text: return "文本"
        case .info: return "信息"
        }
    }
}

struct SavedLocation: Identifiable, Codable, Hashable {
    let path: String
    let isDirectory: Bool
    var lastOpenedAt: Date

    var id: String { path }
    var url: URL { URL(fileURLWithPath: path) }
    var name: String { url.lastPathComponent }
    var ext: String { isDirectory ? "目录" : url.pathExtension.uppercased() }

    var displayPath: String {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        if path.hasPrefix(home) {
            return "~" + String(path.dropFirst(home.count))
        }
        return path
    }
}

struct CADFileItem: Identifiable, Hashable {
    let url: URL
    let relativeFolder: String

    var id: String { url.standardizedFileURL.path }
    var name: String { url.lastPathComponent }
    var ext: String { url.pathExtension.uppercased() }

    init(url: URL, baseFolder: URL? = nil) {
        self.url = url.standardizedFileURL
        if let base = baseFolder?.standardizedFileURL {
            let dir = url.standardizedFileURL.deletingLastPathComponent().path
            let basePath = base.path
            if dir.hasPrefix(basePath) {
                let rel = String(dir.dropFirst(basePath.count)).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
                self.relativeFolder = rel.isEmpty ? base.lastPathComponent : rel
            } else {
                self.relativeFolder = url.deletingLastPathComponent().lastPathComponent
            }
        } else {
            self.relativeFolder = url.deletingLastPathComponent().lastPathComponent
        }
    }
}

struct CADLayerInfo: Identifiable, Hashable {
    let name: String
    let entityCount: Int
    var id: String { name }
}

struct CADLayoutInfo: Identifiable, Hashable {
    let name: String
    let entities: Int
    let annotations: Int
    var id: String { name }
}

struct CADEntityTypeCount: Identifiable, Hashable {
    let typeName: String
    let count: Int
    var id: String { typeName }
}

struct CADTextItem: Identifiable, Hashable {
    let id: String
    let text: String
    let layer: String
    let x: Double
    let y: Double
}

struct CADBoundingBox: Codable, Hashable {
    let xmin: Double
    let ymin: Double
    let xmax: Double
    let ymax: Double
    let width: Double
    let height: Double
}

struct CADPageMapping: Codable, Hashable {
    let pageIndex: Int
    let widthPt: Double
    let heightPt: Double
    let cadMinX: Double
    let cadMinY: Double
    let cadMaxX: Double
    let cadMaxY: Double

    static let pdfMarginPt: Double = 22.0

    var cadWidth: Double { max(1e-6, cadMaxX - cadMinX) }
    var cadHeight: Double { max(1e-6, cadMaxY - cadMinY) }

    var scalePtPerCAD: Double {
        let usableW = max(1.0, widthPt - 2.0 * Self.pdfMarginPt)
        let usableH = max(1.0, heightPt - 2.0 * Self.pdfMarginPt)
        return min(usableW / cadWidth, usableH / cadHeight)
    }

    var offsetX: Double {
        (widthPt - cadWidth * scalePtPerCAD) / 2.0
    }

    var offsetY: Double {
        (heightPt - cadHeight * scalePtPerCAD) / 2.0
    }

    func cadToPDF(_ pt: CADPoint) -> CGPoint {
        let s = scalePtPerCAD
        return CGPoint(
            x: offsetX + (pt.x - cadMinX) * s,
            y: offsetY + (pt.y - cadMinY) * s
        )
    }

    func pdfToCAD(_ pt: CGPoint) -> CADPoint {
        let s = scalePtPerCAD
        return CADPoint(
            x: cadMinX + (Double(pt.x) - offsetX) / s,
            y: cadMinY + (Double(pt.y) - offsetY) / s
        )
    }
}

struct CADInspectionResult {
    let versionCode: String
    let fileSizeBytes: Int64
    let activeLayout: String
    let visibleEntities: Int
    let unknownEntities: Int
    let bbox: CADBoundingBox?
    let layouts: [CADLayoutInfo]
    let layers: [CADLayerInfo]
    let entityTypes: [CADEntityTypeCount]
    let texts: [CADTextItem]
    let degradedReasons: [String]
}

struct CADRenderOutput {
    let pdfURL: URL
    let pageCount: Int
    let frameModeUsed: Bool
    let pageMappings: [CADPageMapping]
    let degradedReasons: [String]
}

enum ZoomAction: Equatable {
    case zoomIn
    case zoomOut
    case fitToWindow
    case actualSize
}

struct ZoomCommand: Equatable {
    let id = UUID()
    let action: ZoomAction
}

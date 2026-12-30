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

    var id: String { rawValue }

    var title: String {
        switch self {
        case .pan: return "抓手平移"
        case .select: return "选择文本"
        }
    }

    var systemImage: String {
        switch self {
        case .pan: return "hand.raised"
        case .select: return "cursorarrow"
        }
    }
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
        case .pdf: return "矢量 PDF (.pdf)"
        case .png: return "高清图片 (.png)"
        case .svg: return "矢量图 (.svg)"
        }
    }
}

enum InspectorTab: String, CaseIterable, Identifiable {
    case layers = "layers"
    case text = "text"
    case info = "info"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .layers: return "图层"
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

struct CADBoundingBox: Hashable {
    let xmin: Double
    let ymin: Double
    let xmax: Double
    let ymax: Double
    let width: Double
    let height: Double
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

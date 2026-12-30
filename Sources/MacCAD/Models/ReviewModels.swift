import AppKit
import Foundation
import SwiftUI

struct CADPoint: Codable, Hashable {
    var x: Double
    var y: Double

    func distance(to other: CADPoint) -> Double {
        hypot(other.x - x, other.y - y)
    }
}

enum MeasurementUnit: String, CaseIterable, Codable, Identifiable {
    case mm = "mm"
    case cm = "cm"
    case m = "m"

    var id: String { rawValue }
    var title: String { rawValue }

    /// Multiplier from raw mm (assuming standard mechanical CAD drawing units = mm) to display unit
    var lengthDivisorFromMM: Double {
        switch self {
        case .mm: return 1.0
        case .cm: return 10.0
        case .m: return 1000.0
        }
    }

    var areaLabel: String {
        switch self {
        case .mm: return "mm²"
        case .cm: return "cm²"
        case .m: return "m²"
        }
    }

    func formatLength(_ rawCADLength: Double, calibrationFactor: Double) -> String {
        let calibratedMM = rawCADLength * calibrationFactor
        let val = calibratedMM / lengthDivisorFromMM
        switch self {
        case .mm:
            return String(format: "%.2f mm", val)
        case .cm:
            return String(format: "%.2f cm", val)
        case .m:
            return String(format: "%.3f m", val)
        }
    }

    func formatArea(_ rawCADArea: Double, calibrationFactor: Double) -> String {
        let calibratedMM2 = rawCADArea * calibrationFactor * calibrationFactor
        let div = lengthDivisorFromMM * lengthDivisorFromMM
        let val = calibratedMM2 / div
        if val >= 10000 {
            return String(format: "%.1f %@", val, areaLabel)
        }
        return String(format: "%.2f %@", val, areaLabel)
    }
}

enum SnapKind: Int, Codable, Hashable {
    case endpoint = 0
    case midpoint = 1
    case center = 2
    case quadrant = 3

    var title: String {
        switch self {
        case .endpoint: return "端点"
        case .midpoint: return "中点"
        case .center: return "圆心"
        case .quadrant: return "象限点"
        }
    }

    var nsColor: NSColor {
        switch self {
        case .endpoint: return NSColor(red: 0.16, green: 0.88, blue: 0.48, alpha: 1.0) // Vivid CAD green
        case .midpoint: return NSColor(red: 0.15, green: 0.78, blue: 0.98, alpha: 1.0) // Cyan
        case .center: return NSColor(red: 1.00, green: 0.72, blue: 0.16, alpha: 1.0)   // Amber
        case .quadrant: return NSColor(red: 0.78, green: 0.46, blue: 1.00, alpha: 1.0) // Violet
        }
    }
}

struct CADSnapPoint: Hashable {
    let x: Double
    let y: Double
    let kind: SnapKind

    var point: CADPoint { CADPoint(x: x, y: y) }
}

final class CADSnapIndex: @unchecked Sendable {
    private let cellSize: Double
    private let buckets: [Int64: [CADSnapPoint]]
    let totalCount: Int

    init(points: [CADSnapPoint]) {
        self.totalCount = points.count
        guard !points.isEmpty else {
            self.cellSize = 10.0
            self.buckets = [:]
            return
        }

        var minX = Double.infinity, maxX = -Double.infinity
        var minY = Double.infinity, maxY = -Double.infinity
        for p in points {
            if p.x < minX { minX = p.x }
            if p.x > maxX { maxX = p.x }
            if p.y < minY { minY = p.y }
            if p.y > maxY { maxY = p.y }
        }
        let span = max(1.0, max(maxX - minX, maxY - minY))
        let cs = max(1.0, span / 80.0)
        self.cellSize = cs

        var map: [Int64: [CADSnapPoint]] = [:]
        map.reserveCapacity(min(points.count, 4096))
        for p in points {
            let key = Self.cellKey(
                cx: Int32(floor(p.x / cs)),
                cy: Int32(floor(p.y / cs))
            )
            map[key, default: []].append(p)
        }
        self.buckets = map
    }

    private static func cellKey(cx: Int32, cy: Int32) -> Int64 {
        (Int64(cx) << 32) ^ Int64(UInt32(bitPattern: cy))
    }

    func nearest(to query: CADPoint, maxRadius: Double) -> CADSnapPoint? {
        guard totalCount > 0, maxRadius > 0 else { return nil }
        let searchCells = max(1, min(4, Int(ceil(maxRadius / cellSize))))
        let cx0 = Int32(floor(query.x / cellSize))
        let cy0 = Int32(floor(query.y / cellSize))

        let maxR2 = maxRadius * maxRadius
        var best: CADSnapPoint?
        var bestScore = Double.infinity

        for dx in -searchCells...searchCells {
            for dy in -searchCells...searchCells {
                let key = Self.cellKey(cx: cx0 &+ Int32(dx), cy: cy0 &+ Int32(dy))
                guard let list = buckets[key] else { continue }
                for pt in list {
                    let ddx = pt.x - query.x
                    let ddy = pt.y - query.y
                    let d2 = ddx * ddx + ddy * ddy
                    guard d2 <= maxR2 else { continue }
                    // Slightly prioritize endpoints & centers over midpoints/quadrants when coincident
                    let priorityBias: Double
                    switch pt.kind {
                    case .endpoint: priorityBias = 0.90
                    case .center: priorityBias = 0.92
                    case .midpoint: priorityBias = 1.00
                    case .quadrant: priorityBias = 1.05
                    }
                    let score = d2 * priorityBias
                    if score < bestScore {
                        bestScore = score
                        best = pt
                    }
                }
            }
        }
        return best
    }
}

enum ReviewItemKind: String, Codable, Hashable {
    // Measurements
    case distance = "distance"
    case polyline = "polyline"
    case angle = "angle"
    case area = "area"
    case coordinate = "coordinate"
    // Review markups
    case arrow = "arrow"
    case rect = "rect"
    case cloud = "cloud"
    case freehand = "freehand"
    case text = "text"

    var isMeasurement: Bool {
        switch self {
        case .distance, .polyline, .angle, .area, .coordinate:
            return true
        default:
            return false
        }
    }

    var title: String {
        switch self {
        case .distance: return "距离测量"
        case .polyline: return "连续测距"
        case .angle: return "角度测量"
        case .area: return "面积测量"
        case .coordinate: return "点坐标"
        case .arrow: return "箭头批注"
        case .rect: return "矩形框"
        case .cloud: return "修订云线"
        case .freehand: return "手绘线"
        case .text: return "文字批注"
        }
    }

    var systemImage: String {
        switch self {
        case .distance: return "ruler"
        case .polyline: return "point.topleft.down.to.point.bottomright.curvepath"
        case .angle: return "angle"
        case .area: return "pentagon"
        case .coordinate: return "scope"
        case .arrow: return "arrow.up.right"
        case .rect: return "rectangle"
        case .cloud: return "cloud"
        case .freehand: return "scribble.variable"
        case .text: return "textformat"
        }
    }
}

enum MarkupColorPreset: String, CaseIterable, Identifiable {
    case red = "#FF4D4F"
    case orange = "#FF9F1C"
    case yellow = "#FACC15"
    case green = "#22C55E"
    case cyan = "#06B6D4"
    case blue = "#3B82F6"

    var id: String { rawValue }

    var swiftColor: Color {
        Color(nsColor: nsColor)
    }

    var nsColor: NSColor {
        NSColor.fromHex(rawValue)
    }
}

struct ReviewItem: Identifiable, Codable, Hashable {
    var id: UUID = UUID()
    var pageIndex: Int
    var kind: ReviewItemKind
    var points: [CADPoint]
    var colorHex: String
    var lineWidth: Double
    var note: String
    var isVisible: Bool = true
    var createdAt: Date = Date()

    func primarySummary(unit: MeasurementUnit, calibration: Double) -> String {
        switch kind {
        case .distance:
            guard points.count >= 2 else { return "—" }
            let d = points[0].distance(to: points[1])
            return unit.formatLength(d, calibrationFactor: calibration)
        case .polyline:
            guard points.count >= 2 else { return "—" }
            var total = 0.0
            for i in 0..<(points.count - 1) {
                total += points[i].distance(to: points[i + 1])
            }
            return "总长 \(unit.formatLength(total, calibrationFactor: calibration))"
        case .angle:
            guard points.count >= 3 else { return "—" }
            let deg = CADGeometryMath.angleDegrees(a: points[0], vertex: points[1], b: points[2])
            return String(format: "%.1f°", deg)
        case .area:
            guard points.count >= 3 else { return "—" }
            let area = CADGeometryMath.polygonArea(points)
            let perim = CADGeometryMath.polygonPerimeter(points)
            return "\(unit.formatArea(area, calibrationFactor: calibration)) · 周长 \(unit.formatLength(perim, calibrationFactor: calibration))"
        case .coordinate:
            guard let p = points.first else { return "—" }
            return String(format: "X: %.2f, Y: %.2f", p.x * calibration, p.y * calibration)
        case .text:
            return note.isEmpty ? "文字批注" : note
        case .arrow, .rect, .cloud, .freehand:
            return note.isEmpty ? kind.title : note
        }
    }

    func secondaryDetail(unit: MeasurementUnit, calibration: Double) -> String? {
        switch kind {
        case .distance:
            guard points.count >= 2 else { return nil }
            let dx = abs(points[1].x - points[0].x)
            let dy = abs(points[1].y - points[0].y)
            return "ΔX \(unit.formatLength(dx, calibrationFactor: calibration))  ΔY \(unit.formatLength(dy, calibrationFactor: calibration))"
        case .polyline:
            return "\(max(0, points.count - 1)) 段折线"
        case .area:
            return "\(points.count) 顶点封闭多边形"
        case .angle, .coordinate:
            return note.isEmpty ? nil : note
        default:
            return note.isEmpty ? nil : kind.title
        }
    }
}

struct CADAuditFinding: Identifiable, Hashable {
    let id: String
    let title: String
    let detail: String
    let severity: String
}

struct DrawingReviewDocument: Codable {
    var filePath: String
    var unit: MeasurementUnit = .mm
    var calibrationFactor: Double = 1.0
    var calibrationNote: String? = nil
    var items: [ReviewItem] = []
    var updatedAt: Date = Date()
}

enum CADGeometryMath {
    static func angleDegrees(a: CADPoint, vertex: CADPoint, b: CADPoint) -> Double {
        let v1x = a.x - vertex.x
        let v1y = a.y - vertex.y
        let v2x = b.x - vertex.x
        let v2y = b.y - vertex.y
        let m1 = hypot(v1x, v1y)
        let m2 = hypot(v2x, v2y)
        guard m1 > 1e-9, m2 > 1e-9 else { return 0 }
        let dot = (v1x * v2x + v1y * v2y) / (m1 * m2)
        let clamped = max(-1.0, min(1.0, dot))
        return acos(clamped) * 180.0 / .pi
    }

    static func polygonArea(_ pts: [CADPoint]) -> Double {
        guard pts.count >= 3 else { return 0 }
        var sum = 0.0
        for i in 0..<pts.count {
            let j = (i + 1) % pts.count
            sum += pts[i].x * pts[j].y - pts[j].x * pts[i].y
        }
        return abs(sum) * 0.5
    }

    static func polygonPerimeter(_ pts: [CADPoint]) -> Double {
        guard pts.count >= 2 else { return 0 }
        var sum = 0.0
        for i in 0..<pts.count {
            let j = (i + 1) % pts.count
            sum += pts[i].distance(to: pts[j])
        }
        return sum
    }
}

extension NSColor {
    static func fromHex(_ hex: String) -> NSColor {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&int)
        let r = CGFloat((int >> 16) & 0xFF) / 255.0
        let g = CGFloat((int >> 8) & 0xFF) / 255.0
        let b = CGFloat(int & 0xFF) / 255.0
        return NSColor(red: r, green: g, blue: b, alpha: 1.0)
    }
}

import AppKit
import SwiftUI

enum StudioPalette {
    private static func dynamic(dark: NSColor, light: NSColor) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let match = appearance.bestMatch(from: [.darkAqua, .aqua])
            return match == .darkAqua ? dark : light
        })
    }

    static let canvasVoid = dynamic(
        dark: NSColor(red: 0.085, green: 0.090, blue: 0.102, alpha: 1.0),
        light: NSColor(red: 0.905, green: 0.914, blue: 0.928, alpha: 1.0)
    )
    static let topBar = dynamic(
        dark: NSColor(red: 0.115, green: 0.122, blue: 0.138, alpha: 1.0),
        light: NSColor(red: 0.955, green: 0.960, blue: 0.970, alpha: 1.0)
    )
    static let optionsBar = dynamic(
        dark: NSColor(red: 0.138, green: 0.146, blue: 0.165, alpha: 1.0),
        light: NSColor(red: 0.980, green: 0.983, blue: 0.988, alpha: 1.0)
    )
    static let railBackground = dynamic(
        dark: NSColor(red: 0.112, green: 0.118, blue: 0.133, alpha: 1.0),
        light: NSColor(red: 0.950, green: 0.956, blue: 0.966, alpha: 1.0)
    )
    static let panelBackground = dynamic(
        dark: NSColor(red: 0.125, green: 0.132, blue: 0.150, alpha: 1.0),
        light: NSColor(red: 0.968, green: 0.972, blue: 0.980, alpha: 1.0)
    )
    static let cardSurface = dynamic(
        dark: NSColor(red: 0.158, green: 0.168, blue: 0.190, alpha: 1.0),
        light: NSColor(red: 1.000, green: 1.000, blue: 1.000, alpha: 1.0)
    )
    static let elevatedSurface = dynamic(
        dark: NSColor(red: 0.178, green: 0.188, blue: 0.212, alpha: 1.0),
        light: NSColor(red: 0.922, green: 0.930, blue: 0.945, alpha: 1.0)
    )
    static let hoverSurface = dynamic(
        dark: NSColor(white: 1.0, alpha: 0.07),
        light: NSColor(white: 0.0, alpha: 0.05)
    )
    static let subtleFill = dynamic(
        dark: NSColor(white: 1.0, alpha: 0.05),
        light: NSColor(white: 0.0, alpha: 0.04)
    )
    static let statusBar = dynamic(
        dark: NSColor(red: 0.102, green: 0.108, blue: 0.122, alpha: 1.0),
        light: NSColor(red: 0.945, green: 0.951, blue: 0.962, alpha: 1.0)
    )
    static let divider = dynamic(
        dark: NSColor(white: 1.0, alpha: 0.085),
        light: NSColor(white: 0.0, alpha: 0.09)
    )
    static let accent = Color(red: 0.184, green: 0.486, blue: 0.965)
    static let textPrimary = dynamic(
        dark: NSColor(white: 1.0, alpha: 0.93),
        light: NSColor(white: 0.08, alpha: 0.95)
    )
    static let textSecondary = dynamic(
        dark: NSColor(white: 1.0, alpha: 0.58),
        light: NSColor(white: 0.15, alpha: 0.62)
    )
    static let textTertiary = dynamic(
        dark: NSColor(white: 1.0, alpha: 0.36),
        light: NSColor(white: 0.20, alpha: 0.42)
    )
}

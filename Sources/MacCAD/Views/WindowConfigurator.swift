import AppKit
import SwiftUI

struct WindowDragArea: NSViewRepresentable {
    let allowDoubleClickZoom: Bool

    init(allowDoubleClickZoom: Bool = true) {
        self.allowDoubleClickZoom = allowDoubleClickZoom
    }

    func makeNSView(context: Context) -> NSView {
        let view = DraggableHeaderNSView()
        view.allowDoubleClickZoom = allowDoubleClickZoom
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        if let v = nsView as? DraggableHeaderNSView {
            v.allowDoubleClickZoom = allowDoubleClickZoom
        }
    }

    private final class DraggableHeaderNSView: NSView {
        var allowDoubleClickZoom: Bool = true

        override var mouseDownCanMoveWindow: Bool { false }

        override func mouseDown(with event: NSEvent) {
            if event.clickCount == 2 && allowDoubleClickZoom {
                let action = UserDefaults.standard.string(forKey: "AppleActionOnDoubleClick") ?? "Maximize"
                if action == "Minimize" {
                    window?.miniaturize(nil)
                } else if action != "None" {
                    window?.performZoom(nil)
                }
                return
            }
            window?.performDrag(with: event)
        }
    }
}

struct WindowConfigurator: NSViewRepresentable {
    let isWelcome: Bool
    let appearance: AppAppearance

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> NSView {
        let view = NSView(frame: .zero)
        DispatchQueue.main.async {
            if let window = view.window {
                context.coordinator.configure(window: window, isWelcome: isWelcome, appearance: appearance, animated: false)
            }
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        DispatchQueue.main.async {
            if let window = nsView.window {
                context.coordinator.configure(window: window, isWelcome: isWelcome, appearance: appearance, animated: true)
            }
        }
    }

    final class Coordinator {
        private var lastModeWasWelcome: Bool?
        private var savedStudioFrame: NSRect?

        func configure(window: NSWindow, isWelcome: Bool, appearance: AppAppearance, animated: Bool) {
            window.titleVisibility = .hidden
            window.titlebarAppearsTransparent = true
            window.styleMask.insert(.fullSizeContentView)
            window.isMovableByWindowBackground = false
            window.toolbar = nil

            switch appearance {
            case .dark:
                window.appearance = NSAppearance(named: .darkAqua)
                window.backgroundColor = NSColor(red: 0.112, green: 0.118, blue: 0.133, alpha: 1.0)
            case .light:
                window.appearance = NSAppearance(named: .aqua)
                window.backgroundColor = NSColor(red: 0.96, green: 0.965, blue: 0.975, alpha: 1.0)
            case .system:
                window.appearance = nil
                window.backgroundColor = .windowBackgroundColor
            }

            guard lastModeWasWelcome != isWelcome else { return }

            if let prev = lastModeWasWelcome, !prev, isWelcome {
                savedStudioFrame = window.frame
            }
            lastModeWasWelcome = isWelcome

            let visibleScreen = (window.screen ?? NSScreen.main)?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)

            if isWelcome {
                let targetSize = NSSize(width: 740, height: 480)
                window.minSize = NSSize(width: 680, height: 440)
                let origin = NSPoint(
                    x: visibleScreen.midX - targetSize.width / 2,
                    y: visibleScreen.midY - targetSize.height / 2 + 24
                )
                let frame = NSRect(origin: origin, size: targetSize)
                window.setFrame(frame, display: true, animate: animated)
            } else {
                window.minSize = NSSize(width: 980, height: 640)
                let targetFrame: NSRect
                if let saved = savedStudioFrame, saved.width >= 980, saved.height >= 640 {
                    targetFrame = saved
                } else {
                    let w = min(1380, visibleScreen.width * 0.90)
                    let h = min(880, visibleScreen.height * 0.88)
                    targetFrame = NSRect(
                        x: visibleScreen.midX - w / 2,
                        y: visibleScreen.midY - h / 2,
                        width: w,
                        height: h
                    )
                }
                window.setFrame(targetFrame, display: true, animate: animated)
            }
        }
    }
}

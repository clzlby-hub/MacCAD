import AppKit
import SwiftUI

struct WindowDragArea: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        DraggableHeaderNSView()
    }

    func updateNSView(_ nsView: NSView, context: Context) {}

    private final class DraggableHeaderNSView: NSView {
        override var mouseDownCanMoveWindow: Bool { true }

        override func mouseDown(with event: NSEvent) {
            window?.performDrag(with: event)
        }
    }
}

struct WindowConfigurator: NSViewRepresentable {
    let isWelcome: Bool

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> NSView {
        let view = NSView(frame: .zero)
        DispatchQueue.main.async {
            if let window = view.window {
                context.coordinator.configure(window: window, isWelcome: isWelcome, animated: false)
            }
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        DispatchQueue.main.async {
            if let window = nsView.window {
                context.coordinator.configure(window: window, isWelcome: isWelcome, animated: true)
            }
        }
    }

    final class Coordinator {
        private var lastModeWasWelcome: Bool?
        private var savedStudioFrame: NSRect?

        func configure(window: NSWindow, isWelcome: Bool, animated: Bool) {
            window.titleVisibility = .hidden
            window.titlebarAppearsTransparent = true
            window.styleMask.insert(.fullSizeContentView)
            window.isMovableByWindowBackground = isWelcome
            window.toolbar = nil

            if isWelcome {
                window.appearance = nil
                window.backgroundColor = .windowBackgroundColor
            } else {
                window.appearance = NSAppearance(named: .darkAqua)
                window.backgroundColor = NSColor(red: 0.10, green: 0.11, blue: 0.125, alpha: 1.0)
            }

            guard lastModeWasWelcome != isWelcome else { return }

            if let prev = lastModeWasWelcome, !prev, isWelcome {
                savedStudioFrame = window.frame
            }
            lastModeWasWelcome = isWelcome

            let visibleScreen = (window.screen ?? NSScreen.main)?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)

            if isWelcome {
                let targetSize = NSSize(width: 460, height: 540)
                window.minSize = NSSize(width: 420, height: 460)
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

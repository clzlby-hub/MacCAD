import AppKit
import SwiftUI

final class MacCADAppDelegate: NSObject, NSApplicationDelegate {
    var onOpenURLs: (([URL]) -> Void)?
    private var pendingURLs: [URL] = []

    func application(_ application: NSApplication, open urls: [URL]) {
        if let handler = onOpenURLs {
            handler(urls)
        } else {
            pendingURLs.append(contentsOf: urls)
        }
    }

    func drainPendingURLs() -> [URL] {
        let copy = pendingURLs
        pendingURLs.removeAll()
        return copy
    }
}

@main
struct MacCADApp: App {
    @NSApplicationDelegateAdaptor(MacCADAppDelegate.self) private var appDelegate
    @State private var vm = WorkspaceViewModel()

    var body: some Scene {
        WindowGroup {
            ContentView(vm: vm)
                .frame(minWidth: 960, minHeight: 640)
                .onAppear {
                    appDelegate.onOpenURLs = { urls in
                        Task { @MainActor in
                            vm.openURLs(urls)
                        }
                    }
                    let pending = appDelegate.drainPendingURLs()
                    if !pending.isEmpty {
                        vm.openURLs(pending)
                    }
                }
                .onOpenURL { url in
                    vm.openURLs([url])
                }
        }
        .windowToolbarStyle(.unified)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("打开图纸…") {
                    vm.openFilesPanel()
                }
                .keyboardShortcut("o", modifiers: [.command])

                Button("打开文件夹…") {
                    vm.openFolderPanel()
                }
                .keyboardShortcut("o", modifiers: [.command, .shift])

                Divider()

                Button("导出为矢量 PDF…") {
                    vm.exportCurrent(format: .pdf)
                }
                .keyboardShortcut("e", modifiers: [.command])
                .disabled(vm.selectedFile == nil)

                Button("导出为高清 PNG…") {
                    vm.exportCurrent(format: .png)
                }
                .keyboardShortcut("e", modifiers: [.command, .shift])
                .disabled(vm.selectedFile == nil)
            }

            CommandGroup(after: .toolbar) {
                Button("放大") {
                    vm.triggerZoom(.zoomIn)
                }
                .keyboardShortcut("+", modifiers: [.command])
                .disabled(vm.pdfDocument == nil)

                Button("缩小") {
                    vm.triggerZoom(.zoomOut)
                }
                .keyboardShortcut("-", modifiers: [.command])
                .disabled(vm.pdfDocument == nil)

                Button("适合窗口") {
                    vm.triggerZoom(.fitToWindow)
                }
                .keyboardShortcut("0", modifiers: [.command])
                .disabled(vm.pdfDocument == nil)

                Button("实际大小") {
                    vm.triggerZoom(.actualSize)
                }
                .keyboardShortcut("1", modifiers: [.command])
                .disabled(vm.pdfDocument == nil)

                Divider()

                Button("显示/隐藏检查器") {
                    vm.isInspectorPresented.toggle()
                }
                .keyboardShortcut("i", modifiers: [.command, .option])
            }
        }

        Settings {
            SettingsView(vm: vm)
        }
    }
}

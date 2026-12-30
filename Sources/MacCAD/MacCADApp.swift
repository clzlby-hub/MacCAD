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

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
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
        .windowStyle(.hiddenTitleBar)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("显示起始页") {
                    vm.showWelcomeDialog()
                }
                .keyboardShortcut("n", modifiers: [.command, .shift])

                Divider()

                Button("打开图纸…") {
                    vm.openFilesPanel()
                }
                .keyboardShortcut("o", modifiers: [.command])

                Button("打开文件夹…") {
                    vm.openFolderPanel()
                }
                .keyboardShortcut("o", modifiers: [.command, .shift])

                Divider()

                Button("导出 PDF…") {
                    vm.exportCurrent(format: .pdf, includeMarkups: true)
                }
                .keyboardShortcut("e", modifiers: [.command])
                .disabled(vm.selectedFile == nil)

                Button("导出 PNG…") {
                    vm.exportCurrent(format: .png, includeMarkups: true)
                }
                .keyboardShortcut("e", modifiers: [.command, .shift])
                .disabled(vm.selectedFile == nil)

                Divider()

                Button("关闭当前标签页") {
                    if let current = vm.selectedFile {
                        vm.closeTab(current)
                    }
                }
                .keyboardShortcut("w", modifiers: [.command])
                .disabled(vm.selectedFile == nil)
            }

            CommandGroup(replacing: .undoRedo) {
                Button("撤销") {
                    if NSApp.keyWindow?.firstResponder is NSTextView {
                        NSApp.sendAction(Selector(("undo:")), to: nil, from: nil)
                    } else {
                        vm.undoReview()
                    }
                }
                .keyboardShortcut("z", modifiers: [.command])
                .disabled(vm.isShowingWelcome)

                Button("重做") {
                    if NSApp.keyWindow?.firstResponder is NSTextView {
                        NSApp.sendAction(Selector(("redo:")), to: nil, from: nil)
                    } else {
                        vm.redoReview()
                    }
                }
                .keyboardShortcut("z", modifiers: [.command, .shift])
                .disabled(vm.isShowingWelcome)
            }

            CommandGroup(after: .textEditing) {
                Button("搜索图纸文字") {
                    vm.inspectorTab = .text
                    vm.isInspectorVisible = true
                }
                .keyboardShortcut("f", modifiers: [.command])
                .disabled(vm.isShowingWelcome)
            }

            CommandGroup(after: .toolbar) {
                Button("抓手平移工具 (H)") {
                    vm.canvasTool = .pan
                }
                .disabled(vm.isShowingWelcome)

                Button("选择文本工具 (V)") {
                    vm.canvasTool = .select
                }
                .disabled(vm.isShowingWelcome)

                Button("框选放大工具 (Z)") {
                    vm.canvasTool = .zoomBox
                }
                .disabled(vm.pdfDocument == nil)

                Button("测量工具 (M)") {
                    vm.activateMeasureGroup()
                }
                .disabled(vm.pdfDocument == nil)

                Button("审阅批注工具 (R)") {
                    vm.activateMarkupGroup()
                }
                .disabled(vm.pdfDocument == nil)

                Divider()

                Button("一键自动审图") {
                    vm.inspectorTab = .review
                    vm.isInspectorVisible = true
                    vm.runAutoAudit()
                }
                .disabled(vm.selectedFile == nil || vm.isAuditing)

                Button(vm.showMarkups ? "隐藏所有测量与批注" : "显示所有测量与批注") {
                    vm.showMarkups.toggle()
                }
                .disabled(vm.selectedFile == nil)

                Divider()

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

                Button("适应窗口") {
                    vm.triggerZoom(.fitToWindow)
                }
                .keyboardShortcut("0", modifiers: [.command])
                .disabled(vm.pdfDocument == nil)

                Button("实际大小 (100%)") {
                    vm.triggerZoom(.actualSize)
                }
                .keyboardShortcut("1", modifiers: [.command])
                .disabled(vm.pdfDocument == nil)

                Divider()

                Button("显示/隐藏文件列表") {
                    vm.isFilesDrawerVisible.toggle()
                }
                .keyboardShortcut("s", modifiers: [.command, .option])
                .disabled(vm.isShowingWelcome)

                Button("显示/隐藏检查器") {
                    vm.isInspectorVisible.toggle()
                }
                .keyboardShortcut("i", modifiers: [.command, .option])
                .disabled(vm.isShowingWelcome)
            }
        }

        Settings {
            SettingsView(vm: vm)
        }
    }
}

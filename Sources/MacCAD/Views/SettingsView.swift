import AppKit
import SwiftUI

struct SettingsView: View {
    @Bindable var vm: WorkspaceViewModel
    @State private var cacheSizeBytes: Int64 = 0

    var body: some View {
        Form {
            Section("CAD 渲染引擎 (maiyulao-cad)") {
                LabeledContent("检测状态") {
                    if let ver = vm.engineVersion {
                        Label(ver, systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                            .font(.caption.monospaced())
                    } else {
                        Label("未检测到可执行文件", systemImage: "xmark.circle.fill")
                            .foregroundStyle(.red)
                    }
                }

                HStack {
                    TextField("自定义引擎路径（留空自动查找）", text: $vm.customBinaryPath)
                        .textFieldStyle(.roundedBorder)
                    Button("选择…") {
                        pickBinary()
                    }
                }

                HStack {
                    TextField("AutoCAD SHX 字体目录（可选）", text: $vm.shxFontsDir)
                        .textFieldStyle(.roundedBorder)
                    Button("选择…") {
                        pickSHXFolder()
                    }
                }

                Button("重新检测引擎") {
                    Task { await vm.refreshEngineInfo() }
                }
            }

            Section("渲染缓存") {
                LabeledContent("当前临时缓存", value: ByteCountFormatter.string(fromByteCount: cacheSizeBytes, countStyle: .file))
                Button("清空缓存", role: .destructive) {
                    CADEngine.shared.clearCache()
                    refreshCacheSize()
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 520, height: 300)
        .onAppear {
            refreshCacheSize()
            Task { await vm.refreshEngineInfo() }
        }
    }

    private func refreshCacheSize() {
        cacheSizeBytes = CADEngine.shared.cacheDirectorySizeBytes()
    }

    private func pickBinary() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            vm.customBinaryPath = url.path
            Task { await vm.refreshEngineInfo() }
        }
    }

    private func pickSHXFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            vm.shxFontsDir = url.path
        }
    }
}

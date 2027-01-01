import AppKit
import SwiftUI

private enum SettingsCategory: String, CaseIterable, Identifiable {
    case general = "general"
    case engine = "engine"
    case storage = "storage"
    case shortcuts = "shortcuts"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: return "通用与外观"
        case .engine: return "引擎与字体"
        case .storage: return "缓存与存储"
        case .shortcuts: return "快捷键与关于"
        }
    }

    var systemImage: String {
        switch self {
        case .general: return "gearshape"
        case .engine: return "cpu"
        case .storage: return "internaldrive"
        case .shortcuts: return "command"
        }
    }
}

struct SettingsView: View {
    @Bindable var vm: WorkspaceViewModel
    @State private var selectedCategory: SettingsCategory = .general
    @State private var cacheSizeBytes: Int64 = 0

    private var appVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.5.3"
    }

    var body: some View {
        HStack(spacing: 0) {
            // Left Native Pro Sidebar (macOS System Settings pattern)
            VStack(alignment: .leading, spacing: 4) {
                ForEach(SettingsCategory.allCases) { cat in
                    let active = selectedCategory == cat
                    Button {
                        selectedCategory = cat
                    } label: {
                        HStack(spacing: 9) {
                            Image(systemName: cat.systemImage)
                                .font(.system(size: 13))
                                .foregroundStyle(active ? .white : StudioPalette.textSecondary)
                                .frame(width: 18)
                            Text(cat.title)
                                .font(.system(size: 12.5, weight: active ? .semibold : .regular))
                                .foregroundStyle(active ? .white : StudioPalette.textPrimary)
                            Spacer()
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .background(active ? StudioPalette.accent : Color.clear, in: RoundedRectangle(cornerRadius: 7))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }

                Spacer()

                HStack(spacing: 8) {
                    Image(nsImage: NSApp.applicationIconImage)
                        .resizable()
                        .frame(width: 24, height: 24)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("MacCAD")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(StudioPalette.textPrimary)
                        Text("版本 \(appVersion)")
                            .font(.system(size: 10).monospacedDigit())
                            .foregroundStyle(StudioPalette.textTertiary)
                    }
                }
                .padding(.horizontal, 8)
                .padding(.bottom, 4)
            }
            .padding(12)
            .frame(width: 176)
            .background(StudioPalette.panelBackground)

            Rectangle()
                .fill(StudioPalette.divider)
                .frame(width: 1)

            // Right Detail Pane
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text(selectedCategory.title)
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(StudioPalette.textPrimary)

                    switch selectedCategory {
                    case .general:
                        generalPane
                    case .engine:
                        enginePane
                    case .storage:
                        storagePane
                    case .shortcuts:
                        shortcutsPane
                    }
                }
                .padding(22)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(StudioPalette.canvasVoid)
        }
        .frame(width: 650, height: 460)
        .preferredColorScheme(vm.appAppearance.colorScheme)
        .onAppear {
            refreshCacheSize()
            Task { await vm.refreshEngineInfo() }
        }
    }

    // MARK: - Panes

    private var generalPane: some View {
        VStack(alignment: .leading, spacing: 14) {
            settingsCard("界面外观") {
                settingsRow(
                    title: "应用外观主题",
                    subtitle: "起始窗口、看图工作区与设置窗口保持统一配色"
                ) {
                    Picker("", selection: $vm.appAppearance) {
                        ForEach(AppAppearance.allCases) { mode in
                            Text(mode.title).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(width: 210)
                }

                cardDivider

                settingsRow(
                    title: "默认图纸配色",
                    subtitle: "打开图纸时的矢量渲染主题"
                ) {
                    Picker("", selection: Binding(
                        get: { vm.theme },
                        set: { vm.setTheme($0) }
                    )) {
                        ForEach(CADTheme.allCases) { t in
                            Text(t.title).tag(t)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(width: 170)
                }
                cardDivider

                settingsRow(
                    title: "启动时直接进入主工作区",
                    subtitle: "打开 MacCAD 时跳过起始页，直接显示主程序界面"
                ) {
                    Toggle("", isOn: $vm.launchDirectlyToWorkspace)
                        .toggleStyle(.switch)
                        .labelsHidden()
                }
            }

            settingsCard("画布交互与测量选项") {
                settingsRow(
                    title: "默认画布工具",
                    subtitle: "放大图纸后使用“抓手平移”可直接左键拖动移动图纸"
                ) {
                    Picker("", selection: Binding(
                        get: { vm.defaultCanvasTool },
                        set: { vm.setDefaultBrowseTool($0) }
                    )) {
                        ForEach([CanvasTool.pan, CanvasTool.select]) { tool in
                            Text(tool.title).tag(tool)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(width: 170)
                }

                cardDivider

                settingsRow(
                    title: "测量时开启磁吸捕捉",
                    subtitle: "自动吸附直线端点、中点、圆心与象限点（按住 Option 可临时暂停）"
                ) {
                    Toggle("", isOn: $vm.snapEnabled)
                        .toggleStyle(.switch)
                        .labelsHidden()
                }

                cardDivider

                settingsRow(
                    title: "默认启用自动分框",
                    subtitle: "自动识别真实图框、忽略框外离群废线并支持多图框分页"
                ) {
                    Toggle("", isOn: Binding(
                        get: { vm.splitFrames },
                        set: { vm.setSplitFrames($0) }
                    ))
                    .toggleStyle(.switch)
                    .labelsHidden()
                }

                cardDivider

                settingsRow(
                    title: "默认显示坐标网格",
                    subtitle: "叠加 CAD 世界坐标标尺参考线"
                ) {
                    Toggle("", isOn: Binding(
                        get: { vm.showGrid },
                        set: { vm.setShowGrid($0) }
                    ))
                    .toggleStyle(.switch)
                    .labelsHidden()
                }
            }
        }
    }

    private var enginePane: some View {
        VStack(alignment: .leading, spacing: 14) {
            settingsCard("CAD 底层引擎状态") {
                HStack(spacing: 10) {
                    Image(systemName: vm.engineVersion != nil ? "checkmark.seal.fill" : "exclamationmark.triangle.fill")
                        .font(.system(size: 18))
                        .foregroundStyle(vm.engineVersion != nil ? .green : .orange)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(vm.engineVersion ?? "未检测到 maiyulao-cad 可执行文件")
                            .font(.system(size: 12.5, weight: .semibold).monospaced())
                            .foregroundStyle(StudioPalette.textPrimary)
                        Text(vm.resolvedEnginePath ?? "请指定自定义路径，或重新下载完整打包版")
                            .font(.system(size: 11))
                            .foregroundStyle(StudioPalette.textSecondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    Spacer()
                    Button("重新检测") {
                        Task { await vm.refreshEngineInfo() }
                    }
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(StudioPalette.textPrimary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(StudioPalette.elevatedSurface, in: RoundedRectangle(cornerRadius: 6))
                    .buttonStyle(.plain)
                }
            }

            settingsCard("路径与字体配置") {
                VStack(alignment: .leading, spacing: 6) {
                    Text("自定义引擎路径（留空则优先使用内置引擎）")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(StudioPalette.textPrimary)
                    HStack(spacing: 8) {
                        TextField("自动查找内置或 ~/.local/bin/maiyulao-cad", text: $vm.customBinaryPath)
                            .textFieldStyle(.plain)
                            .font(.system(size: 12).monospaced())
                            .foregroundStyle(StudioPalette.textPrimary)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 6)
                            .background(StudioPalette.panelBackground, in: RoundedRectangle(cornerRadius: 6))
                            .overlay(RoundedRectangle(cornerRadius: 6).stroke(StudioPalette.divider, lineWidth: 1))
                        Button("浏览…") { pickBinary() }
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(StudioPalette.textPrimary)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(StudioPalette.elevatedSurface, in: RoundedRectangle(cornerRadius: 6))
                            .buttonStyle(.plain)
                    }
                }

                cardDivider

                VStack(alignment: .leading, spacing: 6) {
                    Text("AutoCAD SHX 字体目录（可选）")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(StudioPalette.textPrimary)
                    Text("如果图纸包含老国标特殊符号（如钢筋符号、直径符号 ∅），可指定包含 .shx 字体的目录。")
                        .font(.system(size: 11))
                        .foregroundStyle(StudioPalette.textSecondary)
                    HStack(spacing: 8) {
                        TextField("例如 ~/Fonts/shx", text: $vm.shxFontsDir)
                            .textFieldStyle(.plain)
                            .font(.system(size: 12).monospaced())
                            .foregroundStyle(StudioPalette.textPrimary)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 6)
                            .background(StudioPalette.panelBackground, in: RoundedRectangle(cornerRadius: 6))
                            .overlay(RoundedRectangle(cornerRadius: 6).stroke(StudioPalette.divider, lineWidth: 1))
                        Button("选择目录…") { pickSHXFolder() }
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(StudioPalette.textPrimary)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(StudioPalette.elevatedSurface, in: RoundedRectangle(cornerRadius: 6))
                            .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private var storagePane: some View {
        VStack(alignment: .leading, spacing: 14) {
            settingsCard("矢量渲染缓存") {
                settingsRow(
                    title: "临时缓存占用",
                    subtitle: "加速同一图纸切换配色与反复打开，不改动原图目录"
                ) {
                    HStack(spacing: 10) {
                        Text(ByteCountFormatter.string(fromByteCount: cacheSizeBytes, countStyle: .file))
                            .font(.system(size: 12, weight: .medium).monospacedDigit())
                            .foregroundStyle(StudioPalette.textSecondary)
                        Button("清空缓存") {
                            CADEngine.shared.clearCache()
                            refreshCacheSize()
                        }
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Color.red.opacity(0.82), in: RoundedRectangle(cornerRadius: 6))
                        .buttonStyle(.plain)
                    }
                }
            }

            settingsCard("审阅批注本地存储") {
                settingsRow(
                    title: "非破坏性批注记录",
                    subtitle: "每张图纸的测量与批注独立保存在 ~/Library/Application Support/MacCAD/Reviews，绝不改写原 DWG 文件"
                ) {
                    Button("在访达中打开") {
                        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                        if let dir = appSupport?.appendingPathComponent("MacCAD/Reviews", isDirectory: true) {
                            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                            NSWorkspace.shared.open(dir)
                        }
                    }
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(StudioPalette.textPrimary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(StudioPalette.elevatedSurface, in: RoundedRectangle(cornerRadius: 6))
                    .buttonStyle(.plain)
                }
            }

            settingsCard("起始页历史记录") {
                settingsRow(
                    title: "最近打开列表",
                    subtitle: "当前共记录 \(vm.recentItems.count) 项最近打开的文件或目录"
                ) {
                    Button("清空最近记录") {
                        vm.clearRecentItems()
                    }
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(StudioPalette.textPrimary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(StudioPalette.elevatedSurface, in: RoundedRectangle(cornerRadius: 6))
                    .buttonStyle(.plain)
                    .disabled(vm.recentItems.isEmpty)
                }
            }
        }
    }

    private var shortcutsPane: some View {
        VStack(alignment: .leading, spacing: 14) {
            settingsCard("画布操作、测量与审阅快捷键") {
                shortcutRow("抓手平移", "H / 左键拖动 / 中键拖动")
                cardDivider
                shortcutRow("临时抓手平移", "按住 空格键 + 拖动")
                cardDivider
                shortcutRow("选择文本", "V")
                cardDivider
                shortcutRow("框选放大", "Z")
                cardDivider
                shortcutRow("测量工具", "M")
                cardDivider
                shortcutRow("审阅批注", "R")
                cardDivider
                shortcutRow("临时暂停磁吸捕捉", "按住 ⌥")
                cardDivider
                shortcutRow("结束连续测量 / 取消绘制", "双击 / 右键 / 回车 · Esc")
                cardDivider
                shortcutRow("撤销 / 重做", "⌘Z / ⇧⌘Z")
                cardDivider
                shortcutRow("缩放画布", "双指张合 / 双指双击 / ⌘滚轮 / ⌘±")
                cardDivider
                shortcutRow("适应窗口 / 100%", "⌘0 / ⌘1")
                cardDivider
                shortcutRow("双击窗口顶栏", "最大化或恢复窗口")
                cardDivider
                shortcutRow("搜索图纸文字", "⌘F")
                cardDivider
                shortcutRow("打开图纸 / 文件夹", "⌘O / ⇧⌘O")
                cardDivider
                shortcutRow("导出 PDF / PNG", "⌘E / ⇧⌘E")
                cardDivider
                shortcutRow("返回起始页 / 偏好设置", "⇧⌘N / ⌘,")
            }

            settingsCard("关于 MacCAD") {
                HStack(spacing: 12) {
                    Image(nsImage: NSApp.applicationIconImage)
                        .resizable()
                        .frame(width: 40, height: 40)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("MacCAD v\(appVersion)")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(StudioPalette.textPrimary)
                        Text("纯原生 SwiftUI + PDFKit 构建，底层驱动开源纯 Rust 引擎 maiyulao-cad。")
                            .font(.system(size: 11))
                            .foregroundStyle(StudioPalette.textSecondary)
                    }
                    Spacer()
                }
            }
        }
    }

    // MARK: - Helpers

    private func settingsCard<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(StudioPalette.textSecondary)
                .padding(.horizontal, 2)
            VStack(alignment: .leading, spacing: 10) {
                content()
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(StudioPalette.cardSurface, in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(StudioPalette.divider, lineWidth: 1))
        }
    }

    private func settingsRow<Control: View>(title: String, subtitle: String, @ViewBuilder control: () -> Control) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(StudioPalette.textPrimary)
                Text(subtitle)
                    .font(.system(size: 11))
                    .foregroundStyle(StudioPalette.textSecondary)
            }
            Spacer(minLength: 8)
            control()
        }
    }

    private func shortcutRow(_ action: String, _ keys: String) -> some View {
        HStack {
            Text(action)
                .font(.system(size: 12))
                .foregroundStyle(StudioPalette.textPrimary)
            Spacer()
            Text(keys)
                .font(.system(size: 11).monospaced())
                .foregroundStyle(StudioPalette.textSecondary)
                .padding(.horizontal, 7)
                .padding(.vertical, 2)
                .background(StudioPalette.subtleFill, in: RoundedRectangle(cornerRadius: 4))
        }
    }

    private var cardDivider: some View {
        Rectangle()
            .fill(StudioPalette.divider)
            .frame(height: 1)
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

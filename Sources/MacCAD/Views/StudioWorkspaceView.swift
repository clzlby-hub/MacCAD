import SwiftUI
import UniformTypeIdentifiers

struct StudioWorkspaceView: View {
    @Bindable var vm: WorkspaceViewModel
    @State private var isDropTargeted = false
    @State private var hoveredTabID: String?

    var body: some View {
        VStack(spacing: 0) {
            // Row 1: Integrated dark document tab bar (Compositor style)
            topTabBar

            Rectangle().fill(StudioPalette.divider).frame(height: 1)

            // Row 2: Slim CAD options control strip (Compositor style)
            optionsStrip

            Rectangle().fill(StudioPalette.divider).frame(height: 1)

            // Main Studio Body: Left Tool Rail + Optional Files Drawer + Expansive Canvas + Right Inspector
            HStack(spacing: 0) {
                leftToolRail

                Rectangle().fill(StudioPalette.divider).frame(width: 1)

                if vm.isFilesDrawerVisible {
                    FilesDrawerView(vm: vm)
                    Rectangle().fill(StudioPalette.divider).frame(width: 1)
                }

                canvasArea

                if vm.isInspectorVisible {
                    Rectangle().fill(StudioPalette.divider).frame(width: 1)
                    InspectorView(vm: vm)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            Rectangle().fill(StudioPalette.divider).frame(height: 1)

            // Row 3: Slim bottom status bar
            bottomStatusBar
        }
        .background(StudioPalette.canvasVoid)
        .ignoresSafeArea(.all, edges: .top)
        .preferredColorScheme(.dark)
        .onDrop(of: [UTType.fileURL], isTargeted: $isDropTargeted) { providers in
            handleDrop(providers)
        }
    }

    // MARK: - Top Tab Bar

    private var topTabBar: some View {
        HStack(spacing: 6) {
            // Safe space for macOS native window traffic lights
            Color.clear
                .frame(width: 72, height: 1)

            Button {
                vm.showWelcomeDialog()
            } label: {
                Image(systemName: "house")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(StudioPalette.textSecondary)
                    .frame(width: 26, height: 24)
                    .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 5))
            }
            .buttonStyle(.plain)
            .help("返回起始页 (⇧⌘N)")

            Menu {
                Button("打开图纸文件… (⌘O)") { vm.openFilesPanel() }
                Button("打开图纸文件夹… (⇧⌘O)") { vm.openFolderPanel() }
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(StudioPalette.textSecondary)
                    .frame(width: 26, height: 24)
                    .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 5))
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .frame(width: 26, height: 24)
            .help("打开图纸或文件夹")

            // Multi-document horizontal tab strip
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 4) {
                    ForEach(vm.openTabs) { tab in
                        let isActive = vm.activeTabID == tab.id
                        let isHovered = hoveredTabID == tab.id
                        HStack(spacing: 6) {
                            Image(systemName: tab.ext == "DWG" ? "doc.richtext" : "doc.plaintext")
                                .font(.system(size: 10.5))
                                .foregroundStyle(isActive ? StudioPalette.accent : StudioPalette.textTertiary)
                            Text(tab.name)
                                .font(.system(size: 11.5, weight: isActive ? .medium : .regular))
                                .foregroundStyle(isActive ? StudioPalette.textPrimary : StudioPalette.textSecondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                                .frame(maxWidth: 180)

                            Button {
                                vm.closeTab(tab)
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.system(size: 8.5, weight: .bold))
                                    .foregroundStyle(StudioPalette.textSecondary)
                                    .frame(width: 14, height: 14)
                                    .background(isHovered ? Color.white.opacity(0.12) : Color.clear, in: Circle())
                            }
                            .buttonStyle(.plain)
                            .opacity(isActive || isHovered ? 1 : 0)
                        }
                        .padding(.horizontal, 10)
                        .frame(height: 26)
                        .background(
                            RoundedRectangle(cornerRadius: 6)
                                .fill(isActive ? StudioPalette.elevatedSurface : (isHovered ? StudioPalette.hoverSurface : Color.clear))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 6)
                                .stroke(isActive ? Color.white.opacity(0.09) : Color.clear, lineWidth: 1)
                        )
                        .contentShape(Rectangle())
                        .onTapGesture {
                            vm.selectFile(tab)
                        }
                        .onHover { hovering in
                            hoveredTabID = hovering ? tab.id : nil
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            // Right-aligned Zoom Cluster (Compositor style: Fit | 100% | - | +)
            HStack(spacing: 4) {
                topMiniButton("Fit") { vm.triggerZoom(.fitToWindow) }
                    .disabled(vm.pdfDocument == nil)
                    .help("适合窗口 (⌘0)")

                topMiniButton("\(vm.zoomPercent)%") { vm.triggerZoom(.actualSize) }
                    .disabled(vm.pdfDocument == nil)
                    .help("实际大小 100% (⌘1)")

                Button {
                    vm.triggerZoom(.zoomOut)
                } label: {
                    Image(systemName: "minus.magnifyingglass")
                        .font(.system(size: 11.5))
                        .foregroundStyle(StudioPalette.textSecondary)
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(.plain)
                .disabled(vm.pdfDocument == nil)
                .help("缩小 (⌘-)")

                Button {
                    vm.triggerZoom(.zoomIn)
                } label: {
                    Image(systemName: "plus.magnifyingglass")
                        .font(.system(size: 11.5))
                        .foregroundStyle(StudioPalette.textSecondary)
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(.plain)
                .disabled(vm.pdfDocument == nil)
                .help("放大 (⌘+)")

                Rectangle().fill(StudioPalette.divider).frame(width: 1, height: 14)
                    .padding(.horizontal, 2)

                Button {
                    vm.isInspectorVisible.toggle()
                } label: {
                    Image(systemName: "sidebar.trailing")
                        .font(.system(size: 12))
                        .foregroundStyle(vm.isInspectorVisible ? StudioPalette.textPrimary : StudioPalette.textSecondary)
                        .frame(width: 26, height: 24)
                        .background(vm.isInspectorVisible ? StudioPalette.elevatedSurface : Color.clear, in: RoundedRectangle(cornerRadius: 5))
                }
                .buttonStyle(.plain)
                .help("显示/隐藏右侧检查器 (⌥⌘I)")
            }
            .padding(.trailing, 10)
        }
        .frame(height: 38)
        .background(
            ZStack {
                StudioPalette.topBar
                WindowDragArea()
            }
        )
    }

    private func topMiniButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11, weight: .medium).monospacedDigit())
                .foregroundStyle(StudioPalette.textSecondary)
                .padding(.horizontal, 7)
                .frame(height: 22)
                .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 5))
        }
        .buttonStyle(.plain)
    }

    // MARK: - Options Strip

    private var optionsStrip: some View {
        HStack(spacing: 12) {
            // Format badge
            HStack(spacing: 6) {
                Text(vm.selectedFile?.ext ?? "CAD")
                    .font(.system(size: 11, weight: .semibold).monospaced())
                    .foregroundStyle(StudioPalette.textPrimary)
                if let ins = vm.inspection {
                    Text(ins.versionCode)
                        .font(.system(size: 10.5).monospaced())
                        .foregroundStyle(StudioPalette.textTertiary)
                }
            }
            .padding(.leading, 12)

            Rectangle().fill(StudioPalette.divider).frame(width: 1, height: 16)

            // Compact theme selector pills
            HStack(spacing: 2) {
                ForEach(CADTheme.allCases) { t in
                    let active = vm.theme == t
                    Button {
                        vm.setTheme(t)
                    } label: {
                        Text(t.title)
                            .font(.system(size: 11, weight: active ? .semibold : .regular))
                            .foregroundStyle(active ? .white : StudioPalette.textSecondary)
                            .padding(.horizontal, 8)
                            .frame(height: 22)
                            .background(active ? StudioPalette.accent : Color.clear, in: RoundedRectangle(cornerRadius: 4))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(2)
            .background(StudioPalette.topBar, in: RoundedRectangle(cornerRadius: 6))

            // Compact checkboxes (Compositor style)
            studioCheckbox(title: "自动分框", isOn: Binding(
                get: { vm.splitFrames },
                set: { vm.setSplitFrames($0) }
            ))
            .help("自动识别真实图框、忽略框外废线并支持多图框分页")

            studioCheckbox(title: "坐标网格", isOn: Binding(
                get: { vm.showGrid },
                set: { vm.setShowGrid($0) }
            ))
            .help("叠加 CAD 世界坐标网格")

            // Layout selector
            if let layouts = vm.inspection?.layouts, layouts.count > 1 {
                Menu {
                    Button("自动 (auto)") { vm.setLayout("auto") }
                    Button("全部布局 (all)") { vm.setLayout("all") }
                    Divider()
                    ForEach(layouts) { layout in
                        Button("\(layout.name) (\(layout.entities))") {
                            vm.setLayout(layout.name)
                        }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text("布局: \(vm.selectedLayout)")
                            .font(.system(size: 11))
                            .foregroundStyle(StudioPalette.textSecondary)
                        Image(systemName: "chevron.down")
                            .font(.system(size: 8.5))
                            .foregroundStyle(StudioPalette.textTertiary)
                    }
                    .padding(.horizontal, 8)
                    .frame(height: 22)
                    .background(StudioPalette.elevatedSurface, in: RoundedRectangle(cornerRadius: 5))
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
            }

            // Active layer isolation indicator pill
            if let isolated = vm.isolatedLayer {
                HStack(spacing: 5) {
                    Image(systemName: "eye.fill")
                        .font(.system(size: 10))
                    Text("图层: \(isolated)")
                        .font(.system(size: 11, weight: .medium))
                        .lineLimit(1)
                    Button {
                        vm.toggleIsolatedLayer(nil)
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 8.5, weight: .bold))
                    }
                    .buttonStyle(.plain)
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 8)
                .frame(height: 22)
                .background(StudioPalette.accent, in: Capsule())
            }

            Spacer()

            // Export menu on right
            Menu {
                ForEach(CADExportFormat.allCases) { fmt in
                    Button("导出为 \(fmt.title)") {
                        vm.exportCurrent(format: fmt)
                    }
                }
                Divider()
                Button("用系统“预览”打开") {
                    vm.openCurrentPDFInPreview()
                }
                Button("在访达中显示原图") {
                    vm.revealSelectedInFinder()
                }
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "square.and.arrow.up")
                        .font(.system(size: 11))
                    Text("导出")
                        .font(.system(size: 11.5, weight: .medium))
                }
                .foregroundStyle(vm.selectedFile == nil ? StudioPalette.textTertiary : StudioPalette.textPrimary)
                .padding(.horizontal, 9)
                .frame(height: 22)
                .background(StudioPalette.elevatedSurface, in: RoundedRectangle(cornerRadius: 5))
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .disabled(vm.selectedFile == nil)
            .padding(.trailing, 10)
        }
        .frame(height: 34)
        .background(StudioPalette.optionsBar)
    }

    private func studioCheckbox(title: String, isOn: Binding<Bool>) -> some View {
        Button {
            isOn.wrappedValue.toggle()
        } label: {
            HStack(spacing: 5) {
                Image(systemName: isOn.wrappedValue ? "checkmark.square.fill" : "square")
                    .font(.system(size: 12))
                    .foregroundStyle(isOn.wrappedValue ? StudioPalette.accent : StudioPalette.textTertiary)
                Text(title)
                    .font(.system(size: 11.5))
                    .foregroundStyle(StudioPalette.textSecondary)
            }
        }
        .buttonStyle(.plain)
    }

    // MARK: - Left Vertical Tool Rail (Compositor Style)

    private var leftToolRail: some View {
        VStack(spacing: 6) {
            railButton(
                icon: "folder",
                active: vm.isFilesDrawerVisible,
                help: "显示/隐藏文件夹图纸列表"
            ) {
                vm.isFilesDrawerVisible.toggle()
            }

            railDivider

            railButton(
                icon: "square.3.layers.3d",
                active: vm.isInspectorVisible && vm.inspectorTab == .layers,
                help: "图层检查器"
            ) {
                vm.openInspectorTab(.layers)
            }

            railButton(
                icon: "magnifyingglass",
                active: vm.isInspectorVisible && vm.inspectorTab == .text,
                help: "搜索图纸文字 (⌘F)"
            ) {
                vm.openInspectorTab(.text)
            }

            railButton(
                icon: "info.circle",
                active: vm.isInspectorVisible && vm.inspectorTab == .info,
                help: "图纸属性与诊断信息"
            ) {
                vm.openInspectorTab(.info)
            }

            railDivider

            railButton(icon: "plus.magnifyingglass", active: false, help: "放大 (⌘+)") {
                vm.triggerZoom(.zoomIn)
            }
            .disabled(vm.pdfDocument == nil)

            railButton(icon: "minus.magnifyingglass", active: false, help: "缩小 (⌘-)") {
                vm.triggerZoom(.zoomOut)
            }
            .disabled(vm.pdfDocument == nil)

            railButton(icon: "viewfinder", active: false, help: "适合窗口 (⌘0)") {
                vm.triggerZoom(.fitToWindow)
            }
            .disabled(vm.pdfDocument == nil)

            railDivider

            railButton(icon: "rectangle.split.2x1", active: vm.splitFrames, help: "开关自动分框") {
                vm.setSplitFrames(!vm.splitFrames)
            }

            railButton(icon: "grid", active: vm.showGrid, help: "开关坐标网格") {
                vm.setShowGrid(!vm.showGrid)
            }

            railButton(icon: "circle.lefthalf.filled", active: false, help: "切换配色（暗黑 / 彩色 / 黑白）") {
                vm.cycleTheme()
            }

            Spacer()

            railButton(icon: "square.and.arrow.up", active: false, help: "导出 PDF (⌘E)") {
                vm.exportCurrent(format: .pdf)
            }
            .disabled(vm.selectedFile == nil)

            SettingsLink {
                Image(systemName: "gearshape")
                    .font(.system(size: 14))
                    .foregroundStyle(StudioPalette.textSecondary)
                    .frame(width: 30, height: 30)
            }
            .buttonStyle(.plain)
            .help("引擎与字体设置 (⌘,)")
        }
        .padding(.vertical, 8)
        .frame(width: 44)
        .background(StudioPalette.railBackground)
    }

    private var railDivider: some View {
        Rectangle()
            .fill(StudioPalette.divider)
            .frame(width: 22, height: 1)
            .padding(.vertical, 2)
    }

    private func railButton(icon: String, active: Bool, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 14))
                .foregroundStyle(active ? .white : StudioPalette.textSecondary)
                .frame(width: 30, height: 30)
                .background(active ? StudioPalette.accent : Color.clear, in: RoundedRectangle(cornerRadius: 6))
        }
        .buttonStyle(.plain)
        .help(help)
    }

    // MARK: - Center Canvas

    private var canvasArea: some View {
        ZStack {
            StudioPalette.canvasVoid

            if let doc = vm.pdfDocument {
                PDFCanvasView(
                    document: doc,
                    theme: vm.theme,
                    currentPageIndex: $vm.currentPageIndex,
                    zoomPercent: $vm.zoomPercent,
                    zoomCommand: vm.zoomCommand
                )
            } else if let err = vm.errorMessage {
                VStack(spacing: 12) {
                    Image(systemName: "exclamationmark.triangle")
                        .font(.system(size: 28))
                        .foregroundStyle(.orange)
                    Text("无法渲染图纸")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(StudioPalette.textPrimary)
                    Text(err)
                        .font(.system(size: 12))
                        .foregroundStyle(StudioPalette.textSecondary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 360)
                    Button("重试") {
                        vm.reloadCurrentDrawing(includeInspect: true)
                    }
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
                    .background(StudioPalette.accent, in: Capsule())
                    .buttonStyle(.plain)
                }
            } else {
                // Minimal Compositor-style centered prompt card if all tabs closed while folder open
                VStack(spacing: 14) {
                    Text("打开 CAD 图纸")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(StudioPalette.textPrimary)
                    Text("从左侧列表选择图纸，或直接拖入 .dwg / .dxf 文件")
                        .font(.system(size: 12))
                        .foregroundStyle(StudioPalette.textSecondary)
                    HStack(spacing: 10) {
                        Button("打开文件夹…") { vm.openFolderPanel() }
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(StudioPalette.textPrimary)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(StudioPalette.elevatedSurface, in: Capsule())
                            .buttonStyle(.plain)

                        Button("打开图纸…") { vm.openFilesPanel() }
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 6)
                            .background(StudioPalette.accent, in: Capsule())
                            .buttonStyle(.plain)
                    }
                }
                .padding(24)
                .background(StudioPalette.panelBackground, in: RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(StudioPalette.divider, lineWidth: 1))
            }

            if vm.isLoading {
                HStack(spacing: 10) {
                    ProgressView()
                        .controlSize(.small)
                    Text(vm.statusMessage)
                        .font(.system(size: 12))
                        .foregroundStyle(StudioPalette.textPrimary)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(StudioPalette.panelBackground.opacity(0.94), in: Capsule())
                .overlay(Capsule().stroke(StudioPalette.divider, lineWidth: 1))
                .shadow(color: .black.opacity(0.4), radius: 12)
            }

            if vm.pageCount > 1 && vm.pdfDocument != nil {
                VStack {
                    Spacer()
                    HStack(spacing: 12) {
                        Button {
                            if vm.currentPageIndex > 0 { vm.currentPageIndex -= 1 }
                        } label: {
                            Image(systemName: "chevron.left")
                                .font(.system(size: 11, weight: .semibold))
                        }
                        .buttonStyle(.plain)
                        .disabled(vm.currentPageIndex <= 0)

                        Text("图框 \(vm.currentPageIndex + 1) / \(vm.pageCount)")
                            .font(.system(size: 11.5, weight: .medium).monospacedDigit())

                        Button {
                            if vm.currentPageIndex < vm.pageCount - 1 { vm.currentPageIndex += 1 }
                        } label: {
                            Image(systemName: "chevron.right")
                                .font(.system(size: 11, weight: .semibold))
                        }
                        .buttonStyle(.plain)
                        .disabled(vm.currentPageIndex >= vm.pageCount - 1)
                    }
                    .foregroundStyle(StudioPalette.textPrimary)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .background(StudioPalette.panelBackground.opacity(0.92), in: Capsule())
                    .overlay(Capsule().stroke(StudioPalette.divider, lineWidth: 1))
                    .shadow(color: .black.opacity(0.35), radius: 8)
                    .padding(.bottom, 16)
                }
            }

            if isDropTargeted {
                RoundedRectangle(cornerRadius: 10)
                    .stroke(StudioPalette.accent, style: StrokeStyle(lineWidth: 2.5, dash: [8]))
                    .padding(10)
                    .allowsHitTesting(false)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Bottom Status Bar

    private var bottomStatusBar: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(vm.isLoading ? StudioPalette.accent : (vm.errorMessage != nil ? Color.orange : Color.green))
                .frame(width: 6, height: 6)

            Text(vm.statusMessage)
                .font(.system(size: 11))
                .foregroundStyle(StudioPalette.textSecondary)
                .lineLimit(1)

            Spacer()

            Text("双指/滚轮缩放 · 拖动平移 · ⌘0 适合窗口 · ⌘F 搜索 · ⌘E 导出 PDF")
                .font(.system(size: 10.5))
                .foregroundStyle(StudioPalette.textTertiary)
                .lineLimit(1)
        }
        .padding(.horizontal, 12)
        .frame(height: 24)
        .background(StudioPalette.statusBar)
    }

    private func handleDrop(_ providers: [NSItemProvider]) -> Bool {
        let group = DispatchGroup()
        var urls: [URL] = []
        let lock = NSLock()

        for provider in providers {
            if provider.canLoadObject(ofClass: URL.self) {
                group.enter()
                _ = provider.loadObject(ofClass: URL.self) { url, _ in
                    if let url {
                        lock.lock()
                        urls.append(url)
                        lock.unlock()
                    }
                    group.leave()
                }
            }
        }

        group.notify(queue: .main) {
            if !urls.isEmpty {
                vm.openURLs(urls)
            }
        }
        return true
    }
}

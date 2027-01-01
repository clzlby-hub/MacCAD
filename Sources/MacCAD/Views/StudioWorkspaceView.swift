import SwiftUI
import UniformTypeIdentifiers

struct StudioWorkspaceView: View {
    @Bindable var vm: WorkspaceViewModel
    @State private var isDropTargeted = false

    var body: some View {
        VStack(spacing: 0) {
            // Row 1: Isolated Top Tab Bar (hovering tabs & pinch-zoom percent never re-render canvas)
            TopTabBarView(vm: vm)

            Rectangle().fill(StudioPalette.divider).frame(height: 1)

            // Row 2: Isolated Context-Aware CAD Options Strip
            OptionsStripView(vm: vm)

            Rectangle().fill(StudioPalette.divider).frame(height: 1)

            // Main Studio Body: Left Tool Rail + Optional Files Drawer + Expansive Canvas + Right Inspector
            HStack(spacing: 0) {
                LeftToolRailView(vm: vm)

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

            // Row 3: Isolated Bottom Status Bar (120Hz cursor coordinates only redraw this strip)
            BottomStatusBarView(vm: vm, hud: vm.hud)
        }
        .background(StudioPalette.canvasVoid)
        .ignoresSafeArea(.all, edges: .top)
        .onDrop(of: [UTType.fileURL], isTargeted: $isDropTargeted) { providers in
            handleDrop(providers)
        }
        .sheet(item: $vm.pendingTextMarkup) { _ in
            TextMarkupSheet(vm: vm)
                .preferredColorScheme(vm.appAppearance.colorScheme)
        }
        .sheet(item: $vm.pendingCalibration) { cal in
            ScaleCalibrationSheet(vm: vm, pending: cal)
                .preferredColorScheme(vm.appAppearance.colorScheme)
        }
        .sheet(item: $vm.pendingNoteEdit) { edit in
            EditNoteSheet(vm: vm, edit: edit)
                .preferredColorScheme(vm.appAppearance.colorScheme)
        }
        .sheet(isPresented: $vm.isExportSheetPresented) {
            ExportSheetView(vm: vm)
                .preferredColorScheme(vm.appAppearance.colorScheme)
        }
    }

    // MARK: - Center Canvas

    private var canvasArea: some View {
        ZStack {
            StudioPalette.canvasVoid

            if let doc = vm.pdfDocument {
                PDFCanvasView(
                    document: doc,
                    theme: vm.theme,
                    tool: $vm.canvasTool,
                    currentPageIndex: $vm.currentPageIndex,
                    hud: vm.hud,
                    viewportBridge: vm.viewportBridge,
                    zoomCommand: vm.zoomCommand,
                    pageMappings: vm.pageMappings,
                    snapIndex: vm.snapIndex,
                    snapEnabled: vm.snapEnabled,
                    reviewItems: vm.reviewDoc.items,
                    reviewRevision: vm.reviewRevision,
                    showMarkups: vm.showMarkups,
                    selectedReviewItemID: vm.selectedReviewItemID,
                    measurementUnit: vm.reviewDoc.unit,
                    calibrationFactor: vm.reviewDoc.calibrationFactor,
                    activeMarkupColor: vm.activeMarkupColor,
                    activeLineWidth: vm.activeLineWidth,
                    onActivateMeasure: { vm.activateMeasureGroup() },
                    onActivateMarkup: { vm.activateMarkupGroup() },
                    onCommitReviewItem: { item in vm.addReviewItem(item) },
                    onRequestTextMarkup: { pageIdx, pt in vm.requestTextMarkup(pageIndex: pageIdx, point: pt) },
                    onRequestCalibration: { pageIdx, p0, p1, rawDist in
                        vm.requestScaleCalibration(pageIndex: pageIdx, p0: p0, p1: p1, rawDistance: rawDist)
                    },
                    onCommitExportCrop: { sel in vm.finishExportCropSelection(sel) },
                    onCancelExportCrop: { vm.cancelExportCropSelection() }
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
                VStack(spacing: 14) {
                    Text("选择或拖入 CAD 图纸")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(StudioPalette.textPrimary)
                    Text("从左侧目录列表选择图纸，或直接拖入 .dwg / .dxf 文件")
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

            if vm.canvasTool == .exportCrop && vm.pdfDocument != nil {
                VStack {
                    HStack(spacing: 10) {
                        Image(systemName: "crop")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(StudioPalette.accent)
                        Text("拖动框选导出范围，松开自动返回导出面板")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(StudioPalette.textPrimary)
                        Button("取消") {
                            vm.cancelExportCropSelection()
                        }
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(StudioPalette.textSecondary)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 3)
                        .background(StudioPalette.elevatedSurface, in: Capsule())
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(StudioPalette.panelBackground.opacity(0.95), in: Capsule())
                    .overlay(Capsule().stroke(StudioPalette.accent.opacity(0.6), lineWidth: 1))
                    .shadow(color: .black.opacity(0.32), radius: 10)
                    .padding(.top, 14)
                    Spacer()
                }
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
                .shadow(color: .black.opacity(0.35), radius: 12)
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
                    .shadow(color: .black.opacity(0.3), radius: 8)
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

// MARK: - Isolated Top Tab Bar

private struct TopTabBarView: View {
    @Bindable var vm: WorkspaceViewModel
    @State private var hoveredTabID: String?

    var body: some View {
        ZStack {
            StudioPalette.topBar
            WindowDragArea(allowDoubleClickZoom: true)

            HStack(spacing: 6) {
                Color.clear
                    .frame(width: 72, height: 1)
                    .allowsHitTesting(false)

                Button {
                    vm.showWelcomeDialog()
                } label: {
                    Image(systemName: "house")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(StudioPalette.textSecondary)
                        .frame(width: 26, height: 24)
                        .background(StudioPalette.subtleFill, in: RoundedRectangle(cornerRadius: 5))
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
                        .background(StudioPalette.subtleFill, in: RoundedRectangle(cornerRadius: 5))
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .frame(width: 26, height: 24)
                .help("打开图纸或文件夹")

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
                                        .background(isHovered ? StudioPalette.hoverSurface : Color.clear, in: Circle())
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
                                    .stroke(isActive ? StudioPalette.divider : Color.clear, lineWidth: 1)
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
                .fixedSize(horizontal: true, vertical: false)

                WindowDragArea(allowDoubleClickZoom: true)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                // Right-aligned Zoom Cluster
                HStack(spacing: 4) {
                    Button {
                        vm.triggerZoom(.fitToWindow)
                    } label: {
                        Text("适配")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(StudioPalette.textSecondary)
                            .padding(.horizontal, 7)
                            .frame(height: 22)
                            .background(StudioPalette.subtleFill, in: RoundedRectangle(cornerRadius: 5))
                    }
                    .buttonStyle(.plain)
                    .disabled(vm.pdfDocument == nil)
                    .help("适应窗口大小 (⌘0)")

                    ZoomPercentButton(vm: vm, hud: vm.hud)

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
        }
        .frame(height: 38)
    }
}

private struct ZoomPercentButton: View {
    let vm: WorkspaceViewModel
    var hud: CanvasHUDState

    var body: some View {
        Button {
            vm.triggerZoom(.actualSize)
        } label: {
            Text("\(hud.zoomPercent)%")
                .font(.system(size: 11, weight: .medium).monospacedDigit())
                .foregroundStyle(StudioPalette.textSecondary)
                .padding(.horizontal, 7)
                .frame(height: 22)
                .background(StudioPalette.subtleFill, in: RoundedRectangle(cornerRadius: 5))
        }
        .buttonStyle(.plain)
        .disabled(vm.pdfDocument == nil)
        .help("恢复 100% 实际大小 (⌘1)")
    }
}

// MARK: - Isolated Context-Aware Options Strip

private struct OptionsStripView: View {
    @Bindable var vm: WorkspaceViewModel

    var body: some View {
        HStack(spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: vm.canvasTool.systemImage)
                    .font(.system(size: 11))
                    .foregroundStyle(StudioPalette.accent)
                Text(vm.canvasTool.title)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(StudioPalette.textPrimary)
            }
            .padding(.leading, 12)

            Rectangle().fill(StudioPalette.divider).frame(width: 1, height: 16)

            Group {
                if vm.canvasTool.isMeasureTool {
                    measureOptionsControls
                } else if vm.canvasTool.isMarkupTool {
                    markupOptionsControls
                } else if vm.canvasTool.isZoomTool {
                    zoomBoxOptionsControls
                } else {
                    browseOptionsControls
                }
            }
            .animation(.easeOut(duration: 0.12), value: vm.canvasTool)

            Spacer(minLength: 6)

            exportMenuButton
                .padding(.trailing, 10)
        }
        .frame(height: 34)
        .background(StudioPalette.optionsBar)
    }

    @ViewBuilder
    private var zoomBoxOptionsControls: some View {
        Text("按住左键拖出选框放大 · 单击局部放大 · 按住 Option 单击缩小")
            .font(.system(size: 11))
            .foregroundStyle(StudioPalette.textSecondary)
            .lineLimit(1)

        Rectangle().fill(StudioPalette.divider).frame(width: 1, height: 16)

        Button("适应窗口") {
            vm.triggerZoom(.fitToWindow)
        }
        .font(.system(size: 11, weight: .medium))
        .foregroundStyle(StudioPalette.textPrimary)
        .padding(.horizontal, 8)
        .frame(height: 22)
        .background(StudioPalette.elevatedSurface, in: RoundedRectangle(cornerRadius: 5))
        .buttonStyle(.plain)

        Button("100%") {
            vm.triggerZoom(.actualSize)
        }
        .font(.system(size: 11, weight: .medium).monospacedDigit())
        .foregroundStyle(StudioPalette.textPrimary)
        .padding(.horizontal, 8)
        .frame(height: 22)
        .background(StudioPalette.elevatedSurface, in: RoundedRectangle(cornerRadius: 5))
        .buttonStyle(.plain)

        Button("完成") {
            vm.canvasTool = .pan
        }
        .font(.system(size: 11, weight: .medium))
        .foregroundStyle(StudioPalette.textSecondary)
        .padding(.horizontal, 8)
        .frame(height: 22)
        .background(StudioPalette.elevatedSurface, in: RoundedRectangle(cornerRadius: 5))
        .buttonStyle(.plain)
        .help("切回抓手平移 (Esc)")
    }

    @ViewBuilder
    private var browseOptionsControls: some View {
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
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(2)
        .background(StudioPalette.topBar, in: RoundedRectangle(cornerRadius: 6))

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

        if let layouts = vm.inspection?.layouts, layouts.count > 1 {
            let layoutLabel = vm.selectedLayout == "auto" ? "自动" : (vm.selectedLayout == "all" ? "全部布局" : vm.selectedLayout)
            Menu {
                Button("自动") { vm.setLayout("auto") }
                Button("全部布局") { vm.setLayout("all") }
                Divider()
                ForEach(layouts) { layout in
                    Button("\(layout.name) (\(layout.entities))") {
                        vm.setLayout(layout.name)
                    }
                }
            } label: {
                HStack(spacing: 4) {
                    Text("布局: \(layoutLabel)")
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

        if let isolated = vm.isolatedLayer {
            HStack(spacing: 5) {
                Image(systemName: "eye.fill")
                    .font(.system(size: 10))
                Text("隔离图层: \(isolated)")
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

        if !vm.reviewDoc.items.isEmpty {
            Button {
                vm.inspectorTab = .review
                vm.isInspectorVisible = true
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: vm.showMarkups ? "checklist" : "eye.slash")
                        .font(.system(size: 10.5))
                    Text("审阅 \(vm.reviewDoc.items.count) 项")
                        .font(.system(size: 11, weight: .medium).monospacedDigit())
                }
                .foregroundStyle(StudioPalette.textSecondary)
                .padding(.horizontal, 8)
                .frame(height: 22)
                .background(StudioPalette.elevatedSurface, in: Capsule())
            }
            .buttonStyle(.plain)
            .help("查看本图所有测量与审阅批注记录")
        }
    }

    @ViewBuilder
    private var measureOptionsControls: some View {
        HStack(spacing: 2) {
            ForEach(CanvasTool.measureTools) { subTool in
                let active = vm.canvasTool == subTool
                Button {
                    vm.canvasTool = subTool
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: subTool.systemImage)
                            .font(.system(size: 10.5))
                        Text(subTool.shortTitle)
                            .font(.system(size: 11, weight: active ? .semibold : .regular))
                    }
                    .foregroundStyle(active ? .white : StudioPalette.textSecondary)
                    .padding(.horizontal, 7)
                    .frame(height: 22)
                    .background(active ? StudioPalette.accent : Color.clear, in: RoundedRectangle(cornerRadius: 4))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(subTool.title)
            }
        }
        .padding(2)
        .background(StudioPalette.topBar, in: RoundedRectangle(cornerRadius: 6))

        Rectangle().fill(StudioPalette.divider).frame(width: 1, height: 16)

        HStack(spacing: 5) {
            studioCheckbox(title: "磁吸捕捉", isOn: $vm.snapEnabled)
                .help("自动吸附端点、中点、圆心与象限点（按住 Option 可临时关闭）")

            if vm.isExtractingSnap {
                ProgressView()
                    .controlSize(.mini)
            } else if vm.snapIndex.totalCount > 0 {
                Text("\(vm.snapIndex.totalCount)点")
                    .font(.system(size: 10).monospacedDigit())
                    .foregroundStyle(StudioPalette.textTertiary)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .background(StudioPalette.subtleFill, in: Capsule())
            }
        }

        Rectangle().fill(StudioPalette.divider).frame(width: 1, height: 16)

        HStack(spacing: 2) {
            ForEach(MeasurementUnit.allCases) { u in
                let active = vm.reviewDoc.unit == u
                Button {
                    vm.setMeasurementUnit(u)
                } label: {
                    Text(u.title)
                        .font(.system(size: 10.5, weight: active ? .semibold : .regular).monospaced())
                        .foregroundStyle(active ? .white : StudioPalette.textSecondary)
                        .padding(.horizontal, 6)
                        .frame(height: 20)
                        .background(active ? StudioPalette.accent : Color.clear, in: RoundedRectangle(cornerRadius: 4))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(2)
        .background(StudioPalette.topBar, in: RoundedRectangle(cornerRadius: 5))

        if abs(vm.reviewDoc.calibrationFactor - 1.0) > 1e-4 {
            Text(String(format: "×%.2f", vm.reviewDoc.calibrationFactor))
                .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
                .foregroundStyle(.green)
                .padding(.horizontal, 6)
                .frame(height: 20)
                .background(Color.green.opacity(0.14), in: Capsule())
                .help(vm.reviewDoc.calibrationNote ?? "已应用自定义比例校准")
        }

        Button("完成") {
            vm.canvasTool = .pan
        }
        .font(.system(size: 11, weight: .medium))
        .foregroundStyle(StudioPalette.textSecondary)
        .padding(.horizontal, 8)
        .frame(height: 22)
        .background(StudioPalette.elevatedSurface, in: RoundedRectangle(cornerRadius: 5))
        .buttonStyle(.plain)
        .help("退出测量并切回抓手平移 (Esc)")
    }

    @ViewBuilder
    private var markupOptionsControls: some View {
        HStack(spacing: 2) {
            ForEach(CanvasTool.markupTools) { subTool in
                let active = vm.canvasTool == subTool
                Button {
                    vm.canvasTool = subTool
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: subTool.systemImage)
                            .font(.system(size: 10.5))
                        Text(subTool.shortTitle)
                            .font(.system(size: 11, weight: active ? .semibold : .regular))
                    }
                    .foregroundStyle(active ? .white : StudioPalette.textSecondary)
                    .padding(.horizontal, 7)
                    .frame(height: 22)
                    .background(active ? StudioPalette.accent : Color.clear, in: RoundedRectangle(cornerRadius: 4))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(subTool.title)
            }
        }
        .padding(2)
        .background(StudioPalette.topBar, in: RoundedRectangle(cornerRadius: 6))

        Rectangle().fill(StudioPalette.divider).frame(width: 1, height: 16)

        HStack(spacing: 5) {
            ForEach(MarkupColorPreset.allCases) { preset in
                let active = vm.activeMarkupColor == preset
                Button {
                    vm.activeMarkupColor = preset
                } label: {
                    Circle()
                        .fill(preset.swiftColor)
                        .frame(width: 14, height: 14)
                        .overlay(
                            Circle()
                                .stroke(Color.white, lineWidth: active ? 2 : 0)
                                .padding(-2)
                        )
                }
                .buttonStyle(.plain)
            }
        }

        Rectangle().fill(StudioPalette.divider).frame(width: 1, height: 16)

        HStack(spacing: 2) {
            ForEach([(label: "细", width: 1.6), (label: "中", width: 2.2), (label: "粗", width: 3.4)], id: \.label) { opt in
                let active = abs(vm.activeLineWidth - opt.width) < 0.2
                Button {
                    vm.activeLineWidth = opt.width
                } label: {
                    Text(opt.label)
                        .font(.system(size: 10.5, weight: active ? .semibold : .regular))
                        .foregroundStyle(active ? .white : StudioPalette.textSecondary)
                        .padding(.horizontal, 6)
                        .frame(height: 20)
                        .background(active ? StudioPalette.accent : Color.clear, in: RoundedRectangle(cornerRadius: 4))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(2)
        .background(StudioPalette.topBar, in: RoundedRectangle(cornerRadius: 5))

        studioCheckbox(title: "显示批注", isOn: $vm.showMarkups)

        HStack(spacing: 4) {
            Button {
                vm.undoReview()
            } label: {
                Image(systemName: "arrow.uturn.backward")
                    .font(.system(size: 11))
                    .foregroundStyle(vm.canUndoReview ? StudioPalette.textPrimary : StudioPalette.textTertiary)
                    .frame(width: 22, height: 22)
                    .background(StudioPalette.elevatedSurface, in: RoundedRectangle(cornerRadius: 4))
            }
            .buttonStyle(.plain)
            .disabled(!vm.canUndoReview)
            .help("撤销 (⌘Z)")

            Button {
                vm.redoReview()
            } label: {
                Image(systemName: "arrow.uturn.forward")
                    .font(.system(size: 11))
                    .foregroundStyle(vm.canRedoReview ? StudioPalette.textPrimary : StudioPalette.textTertiary)
                    .frame(width: 22, height: 22)
                    .background(StudioPalette.elevatedSurface, in: RoundedRectangle(cornerRadius: 4))
            }
            .buttonStyle(.plain)
            .disabled(!vm.canRedoReview)
            .help("重做 (⇧⌘Z)")
        }

        Button("完成") {
            vm.canvasTool = .pan
        }
        .font(.system(size: 11, weight: .medium))
        .foregroundStyle(StudioPalette.textSecondary)
        .padding(.horizontal, 8)
        .frame(height: 22)
        .background(StudioPalette.elevatedSurface, in: RoundedRectangle(cornerRadius: 5))
        .buttonStyle(.plain)
        .help("退出批注并切回抓手平移 (Esc)")
    }

    private var exportMenuButton: some View {
        Button {
            vm.openExportSheet()
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "square.and.arrow.up")
                    .font(.system(size: 11))
                Text("导出")
                    .font(.system(size: 11.5, weight: .medium))
            }
            .foregroundStyle(vm.selectedFile == nil ? StudioPalette.textTertiary : StudioPalette.textPrimary)
            .padding(.horizontal, 10)
            .frame(height: 22)
            .background(StudioPalette.elevatedSurface, in: RoundedRectangle(cornerRadius: 5))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(vm.selectedFile == nil)
        .help("导出与分享 (⌘E)")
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
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Isolated Left Vertical Tool Rail

private struct LeftToolRailView: View {
    @Bindable var vm: WorkspaceViewModel

    var body: some View {
        VStack(spacing: 4) {
            // Canvas interaction tools
            RailIconButton(
                icon: "hand.raised",
                active: vm.canvasTool == .pan,
                help: "抓手平移工具 (H) — 放大后按住左键拖动图纸"
            ) {
                vm.canvasTool = .pan
            }

            RailIconButton(
                icon: "cursorarrow",
                active: vm.canvasTool == .select,
                help: "文本选择工具 (V) — 框选图纸内文字复制（按住空格可临时平移）"
            ) {
                vm.canvasTool = .select
            }

            RailIconButton(
                icon: "ruler",
                active: vm.canvasTool.isMeasureTool,
                help: "精确测量工具 (M) — 磁吸捕捉端点/中点/圆心测距、角度、面积、坐标"
            ) {
                vm.activateMeasureGroup()
            }
            .disabled(vm.pdfDocument == nil)

            RailIconButton(
                icon: "pencil.tip.crop.circle",
                active: vm.canvasTool.isMarkupTool,
                help: "审阅批注工具 (R) — 箭头、矩形框、修订云线、手绘与文字批注"
            ) {
                vm.activateMarkupGroup()
            }
            .disabled(vm.pdfDocument == nil)

            railDivider

            // Panels & Inspector tabs
            RailIconButton(
                icon: "folder",
                active: vm.isFilesDrawerVisible,
                help: "显示/隐藏文件夹图纸列表 (⌥⌘S)"
            ) {
                vm.isFilesDrawerVisible.toggle()
            }

            RailIconButton(
                icon: "square.3.layers.3d",
                active: vm.isInspectorVisible && vm.inspectorTab == .layers,
                help: "图层检查器"
            ) {
                vm.openInspectorTab(.layers)
            }

            ZStack(alignment: .topTrailing) {
                RailIconButton(
                    icon: "checklist",
                    active: vm.isInspectorVisible && vm.inspectorTab == .review,
                    help: "审阅与测量记录、自动审图"
                ) {
                    vm.openInspectorTab(.review)
                }
                if !vm.reviewDoc.items.isEmpty {
                    Circle()
                        .fill(StudioPalette.accent)
                        .frame(width: 6, height: 6)
                        .offset(x: -2, y: 2)
                        .allowsHitTesting(false)
                }
            }

            RailIconButton(
                icon: "magnifyingglass",
                active: vm.isInspectorVisible && vm.inspectorTab == .text,
                help: "搜索图纸文字 (⌘F)"
            ) {
                vm.openInspectorTab(.text)
            }

            RailIconButton(
                icon: "info.circle",
                active: vm.isInspectorVisible && vm.inspectorTab == .info,
                help: "图纸属性与诊断信息"
            ) {
                vm.openInspectorTab(.info)
            }

            railDivider

            // Zoom tools (Plus, Minus, Marquee Zoom Box!)
            RailIconButton(icon: "plus.magnifyingglass", active: false, help: "放大 (⌘+)") {
                vm.triggerZoom(.zoomIn)
            }
            .disabled(vm.pdfDocument == nil)

            RailIconButton(icon: "minus.magnifyingglass", active: false, help: "缩小 (⌘-)") {
                vm.triggerZoom(.zoomOut)
            }
            .disabled(vm.pdfDocument == nil)

            RailIconButton(
                icon: "viewfinder",
                active: vm.canvasTool == .zoomBox,
                help: "框选放大工具 (Z) — 按住左键拖出矩形区域精确放大"
            ) {
                vm.canvasTool = (vm.canvasTool == .zoomBox) ? .pan : .zoomBox
            }
            .disabled(vm.pdfDocument == nil)

            railDivider

            RailIconButton(icon: "rectangle.split.2x1", active: vm.splitFrames, help: "开关自动分框") {
                vm.setSplitFrames(!vm.splitFrames)
            }

            RailIconButton(icon: "grid", active: vm.showGrid, help: "开关坐标网格") {
                vm.setShowGrid(!vm.showGrid)
            }

            RailIconButton(icon: "circle.lefthalf.filled", active: false, help: "切换配色（暗黑 / 彩色 / 黑白）") {
                vm.cycleTheme()
            }

            Spacer(minLength: 4)

            RailIconButton(icon: "square.and.arrow.up", active: false, help: "导出与分享 (⌘E)") {
                vm.openExportSheet()
            }
            .disabled(vm.selectedFile == nil)

            SettingsLink {
                Image(systemName: "gearshape")
                    .font(.system(size: 13.5))
                    .foregroundStyle(StudioPalette.textSecondary)
                    .frame(width: 30, height: 28)
                    .contentShape(RoundedRectangle(cornerRadius: 6))
            }
            .buttonStyle(.plain)
            .help("偏好设置 (⌘,)")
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
}

private struct RailIconButton: View {
    let icon: String
    let active: Bool
    let help: String
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 13.5))
                .foregroundStyle(active ? .white : (isHovered ? StudioPalette.textPrimary : StudioPalette.textSecondary))
                .frame(width: 30, height: 28)
                .background(
                    RoundedRectangle(cornerRadius: 6)
                        .fill(active ? StudioPalette.accent : (isHovered ? StudioPalette.hoverSurface : Color.clear))
                )
                .contentShape(RoundedRectangle(cornerRadius: 6))
        }
        .buttonStyle(.plain)
        .animation(.easeOut(duration: 0.12), value: active)
        .onHover { isHovered = $0 }
        .help(help)
    }
}

// MARK: - Isolated Bottom Status Bar

private struct BottomStatusBarView: View {
    let vm: WorkspaceViewModel
    var hud: CanvasHUDState

    var body: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(vm.isLoading ? StudioPalette.accent : (vm.errorMessage != nil ? Color.orange : Color.green))
                .frame(width: 6, height: 6)

            Text(hud.cursorHintText ?? vm.statusMessage)
                .font(.system(size: 11).monospacedDigit())
                .foregroundStyle(hud.cursorHintText != nil ? StudioPalette.textPrimary : StudioPalette.textSecondary)
                .lineLimit(1)

            Spacer()

            Text("H 抓手 · V 选择 · Z 框选放大 · M 测量 · R 批注 · 双指捏合缩放 · Esc 退出")
                .font(.system(size: 10.5))
                .foregroundStyle(StudioPalette.textTertiary)
                .lineLimit(1)
        }
        .padding(.horizontal, 12)
        .frame(height: 24)
        .background(StudioPalette.statusBar)
    }
}

// MARK: - Review & Calibration Sheets

private struct TextMarkupSheet: View {
    @Bindable var vm: WorkspaceViewModel
    @State private var text: String = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                Image(systemName: "textformat")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(StudioPalette.accent)
                Text("添加文字批注")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(StudioPalette.textPrimary)
            }

            TextField("输入审阅意见或尺寸备注（例如：此处倒角改 C2）", text: $text)
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .foregroundStyle(StudioPalette.textPrimary)
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(StudioPalette.panelBackground, in: RoundedRectangle(cornerRadius: 7))
                .overlay(RoundedRectangle(cornerRadius: 7).stroke(StudioPalette.divider, lineWidth: 1))
                .focused($isFocused)
                .onSubmit {
                    submit()
                }

            HStack(spacing: 8) {
                Text("标记颜色")
                    .font(.system(size: 11.5))
                    .foregroundStyle(StudioPalette.textSecondary)
                ForEach(MarkupColorPreset.allCases) { preset in
                    let active = vm.activeMarkupColor == preset
                    Button {
                        vm.activeMarkupColor = preset
                    } label: {
                        Circle()
                            .fill(preset.swiftColor)
                            .frame(width: 16, height: 16)
                            .overlay(Circle().stroke(Color.white, lineWidth: active ? 2 : 0).padding(-2))
                    }
                    .buttonStyle(.plain)
                }
                Spacer()
            }

            HStack {
                Spacer()
                Button("取消") {
                    vm.pendingTextMarkup = nil
                }
                .keyboardShortcut(.cancelAction)

                Button("添加批注") {
                    submit()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(20)
        .frame(width: 380)
        .background(StudioPalette.canvasVoid)
        .onAppear { isFocused = true }
    }

    private func submit() {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        vm.commitTextMarkup(text: trimmed)
    }
}

private struct ScaleCalibrationSheet: View {
    @Bindable var vm: WorkspaceViewModel
    let pending: PendingCalibration
    @State private var inputMM: String = ""
    @FocusState private var isFocused: Bool

    private var parsedMM: Double? {
        Double(inputMM.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                Image(systemName: "tuningfork")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(StudioPalette.accent)
                Text("图纸比例校准")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(StudioPalette.textPrimary)
            }

            Text("适用于非 1:1 比例绘制的图纸（如 1:2、1:10 装配图）。输入刚才量取线段的图纸真实标注值（毫米），后续所有测量自动按实际尺寸换算。")
                .font(.system(size: 11.5))
                .foregroundStyle(StudioPalette.textSecondary)

            HStack {
                Text("刚才量取的原始图元长度")
                    .font(.system(size: 12))
                    .foregroundStyle(StudioPalette.textSecondary)
                Spacer()
                Text(String(format: "%.3f", pending.rawDistance))
                    .font(.system(size: 12.5, weight: .semibold).monospacedDigit())
                    .foregroundStyle(StudioPalette.textPrimary)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(StudioPalette.panelBackground, in: RoundedRectangle(cornerRadius: 7))

            HStack(spacing: 8) {
                Text("实际标注长度")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(StudioPalette.textPrimary)
                TextField("例如 185", text: $inputMM)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13).monospacedDigit())
                    .foregroundStyle(StudioPalette.textPrimary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(StudioPalette.panelBackground, in: RoundedRectangle(cornerRadius: 7))
                    .overlay(RoundedRectangle(cornerRadius: 7).stroke(StudioPalette.divider, lineWidth: 1))
                    .focused($isFocused)
                    .onSubmit { apply() }
                Text("mm")
                    .font(.system(size: 12).monospaced())
                    .foregroundStyle(StudioPalette.textSecondary)
            }

            if let mm = parsedMM, mm > 0 {
                let factor = mm / pending.rawDistance
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(.green)
                    Text(String(format: "校准换算系数：×%.4f", factor))
                        .font(.system(size: 11.5, weight: .medium).monospacedDigit())
                        .foregroundStyle(.green)
                }
            }

            HStack {
                Spacer()
                Button("取消") {
                    vm.pendingCalibration = nil
                }
                .keyboardShortcut(.cancelAction)

                Button("应用比例") {
                    apply()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled((parsedMM ?? 0) <= 0)
            }
        }
        .padding(20)
        .frame(width: 400)
        .background(StudioPalette.canvasVoid)
        .onAppear { isFocused = true }
    }

    private func apply() {
        guard let mm = parsedMM, mm > 0 else { return }
        vm.applyScaleCalibration(knownRealMM: mm)
    }
}

private struct EditNoteSheet: View {
    @Bindable var vm: WorkspaceViewModel
    let edit: PendingNoteEdit
    @State private var noteText: String = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                Image(systemName: "pencil")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(StudioPalette.accent)
                Text("编辑\(edit.title)备注")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(StudioPalette.textPrimary)
            }

            TextField("输入备注文字（留空清除备注）", text: $noteText)
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .foregroundStyle(StudioPalette.textPrimary)
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(StudioPalette.panelBackground, in: RoundedRectangle(cornerRadius: 7))
                .overlay(RoundedRectangle(cornerRadius: 7).stroke(StudioPalette.divider, lineWidth: 1))
                .focused($isFocused)
                .onSubmit {
                    vm.saveEditedNote(id: edit.id, note: noteText)
                }

            HStack {
                Spacer()
                Button("取消") {
                    vm.pendingNoteEdit = nil
                }
                .keyboardShortcut(.cancelAction)

                Button("保存") {
                    vm.saveEditedNote(id: edit.id, note: noteText)
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 360)
        .background(StudioPalette.canvasVoid)
        .onAppear {
            noteText = edit.initialNote
            isFocused = true
        }
    }
}

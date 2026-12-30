import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @Bindable var vm: WorkspaceViewModel
    @State private var isDropTargeted = false

    var body: some View {
        NavigationSplitView {
            SidebarView(vm: vm)
                .navigationSplitViewColumnWidth(min: 220, ideal: 260, max: 360)
        } detail: {
            viewportArea
                .inspector(isPresented: $vm.isInspectorPresented) {
                    InspectorView(vm: vm)
                }
        }
        .navigationTitle(vm.selectedFile?.name ?? "MacCAD")
        .navigationSubtitle(vm.statusMessage)
        .toolbar {
            ToolbarItemGroup(placement: .navigation) {
                Button {
                    vm.openFilesPanel()
                } label: {
                    Label("打开图纸", systemImage: "doc.badge.plus")
                }
                .help("打开 .dwg / .dxf 文件 (⌘O)")

                Button {
                    vm.openFolderPanel()
                } label: {
                    Label("打开文件夹", systemImage: "folder")
                }
                .help("打开图纸文件夹 (⇧⌘O)")
            }

            ToolbarItemGroup(placement: .principal) {
                Picker("主题", selection: Binding(
                    get: { vm.theme },
                    set: { vm.setTheme($0) }
                )) {
                    ForEach(CADTheme.allCases) { t in
                        Text(t.title).tag(t)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 170)
                .help("切换图纸显示配色（暗黑 / 彩色 / 黑白）")

                Toggle(isOn: Binding(
                    get: { vm.splitFrames },
                    set: { vm.setSplitFrames($0) }
                )) {
                    Label("自动分框", systemImage: "rectangle.split.2x1")
                }
                .toggleStyle(.button)
                .help("自动识别图框、裁切框外废线并支持多图框分页")

                Toggle(isOn: Binding(
                    get: { vm.showGrid },
                    set: { vm.setShowGrid($0) }
                )) {
                    Label("坐标网格", systemImage: "grid")
                }
                .toggleStyle(.button)
                .help("叠加 CAD 世界坐标标尺网格")
            }

            ToolbarItemGroup(placement: .primaryAction) {
                Button {
                    vm.triggerZoom(.zoomOut)
                } label: {
                    Label("缩小", systemImage: "minus.magnifyingglass")
                }
                .disabled(vm.pdfDocument == nil)
                .help("缩小 (⌘-)")

                Button {
                    vm.triggerZoom(.fitToWindow)
                } label: {
                    Label("适合窗口", systemImage: "arrow.up.left.and.arrow.down.right")
                }
                .disabled(vm.pdfDocument == nil)
                .help("适合窗口 (⌘0)")

                Button {
                    vm.triggerZoom(.zoomIn)
                } label: {
                    Label("放大", systemImage: "plus.magnifyingglass")
                }
                .disabled(vm.pdfDocument == nil)
                .help("放大 (⌘+)")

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
                    Label("导出", systemImage: "square.and.arrow.up")
                }
                .disabled(vm.selectedFile == nil)
                .help("导出 PDF / PNG / SVG")

                Button {
                    vm.isInspectorPresented.toggle()
                } label: {
                    Label("检查器", systemImage: "sidebar.trailing")
                }
                .help("显示/隐藏右侧图层与信息检查器 (⌥⌘I)")
            }
        }
        .onDrop(of: [UTType.fileURL], isTargeted: $isDropTargeted) { providers in
            handleDrop(providers)
        }
    }

    @ViewBuilder
    private var viewportArea: some View {
        ZStack {
            if let doc = vm.pdfDocument {
                PDFCanvasView(
                    document: doc,
                    theme: vm.theme,
                    currentPageIndex: $vm.currentPageIndex,
                    zoomCommand: vm.zoomCommand
                )
            } else if let err = vm.errorMessage {
                ContentUnavailableView {
                    Label("无法显示图纸", systemImage: "exclamationmark.triangle")
                } description: {
                    Text(err)
                } actions: {
                    Button("重试") {
                        vm.reloadCurrentDrawing(includeInspect: true)
                    }
                    .buttonStyle(.borderedProminent)
                }
            } else {
                ContentUnavailableView {
                    Label("MacCAD", systemImage: "ruler")
                } description: {
                    Text("将 .dwg / .dxf 图纸或文件夹拖入窗口，即可离线矢量浏览、切换图层与导出。")
                } actions: {
                    HStack(spacing: 12) {
                        Button("打开图纸…") {
                            vm.openFilesPanel()
                        }
                        .buttonStyle(.borderedProminent)
                        Button("打开文件夹…") {
                            vm.openFolderPanel()
                        }
                    }
                }
            }

            if vm.isLoading {
                VStack(spacing: 10) {
                    ProgressView()
                        .controlSize(.large)
                    Text(vm.statusMessage)
                        .font(.callout)
                }
                .padding(.horizontal, 22)
                .padding(.vertical, 16)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
                .shadow(radius: 10)
            }

            if vm.pageCount > 1 && vm.pdfDocument != nil {
                VStack {
                    Spacer()
                    HStack(spacing: 12) {
                        Button {
                            if vm.currentPageIndex > 0 {
                                vm.currentPageIndex -= 1
                            }
                        } label: {
                            Image(systemName: "chevron.left")
                        }
                        .buttonStyle(.borderless)
                        .disabled(vm.currentPageIndex <= 0)

                        Text("图框 \(vm.currentPageIndex + 1) / \(vm.pageCount)")
                            .font(.callout.monospacedDigit())

                        Button {
                            if vm.currentPageIndex < vm.pageCount - 1 {
                                vm.currentPageIndex += 1
                            }
                        } label: {
                            Image(systemName: "chevron.right")
                        }
                        .buttonStyle(.borderless)
                        .disabled(vm.currentPageIndex >= vm.pageCount - 1)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(.regularMaterial, in: Capsule())
                    .shadow(radius: 6)
                    .padding(.bottom, 16)
                }
            }

            if isDropTargeted {
                RoundedRectangle(cornerRadius: 12)
                    .stroke(Color.accentColor, style: StrokeStyle(lineWidth: 3, dash: [8]))
                    .padding(12)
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

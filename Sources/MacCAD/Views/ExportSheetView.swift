import AppKit
import SwiftUI

struct ExportSheetView: View {
    @Bindable var vm: WorkspaceViewModel

    private var configBinding: Binding<ExportConfiguration> {
        $vm.exportConfig
    }

    private var needsCropFirst: Bool {
        (vm.exportConfig.tab == .singlePDF || vm.exportConfig.tab == .image)
            && vm.exportConfig.scope == .cropRegion
            && vm.customExportCrop == nil
    }

    private var stageCaption: String {
        let srcRect = vm.currentExportSourceRectForMetrics
        switch vm.exportConfig.tab {
        case .singlePDF:
            let paperLabel = paperDimensionsLabel(for: vm.exportConfig.paperSize, orientation: vm.exportConfig.orientation)
            let scopePrefix = vm.exportConfig.scope == .fullDrawing ? "" : "\(vm.exportConfig.scope.title) · "
            return "\(scopePrefix)\(paperLabel) · 矢量 PDF · \(vm.exportConfig.colorMode.title)"
        case .multiPDF:
            let count = max(1, vm.exportConfig.selectedFrameIndices.count)
            let paperLabel = paperDimensionsLabel(for: vm.exportConfig.paperSize, orientation: vm.exportConfig.orientation)
            return "已选 \(count) 页 · \(paperLabel) · 矢量 PDF · \(vm.exportConfig.colorMode.title)"
        case .image:
            let px = vm.exportConfig.imagePixelSize(for: srcRect)
            let scopePrefix = vm.exportConfig.scope == .fullDrawing ? "" : "\(vm.exportConfig.scope.title) · "
            return "\(scopePrefix)\(px.width) × \(px.height) px · \(vm.exportConfig.clarity.title) · \(vm.exportConfig.imageFormat.title)"
        case .original:
            if let file = vm.selectedFile {
                let sz = ByteCountFormatter.string(fromByteCount: currentFileSizeBytes, countStyle: .file)
                return "\(file.name) · \(sz) · 原始无损文件"
            }
            return "原始 CAD 图纸"
        }
    }

    private var currentFileSizeBytes: Int64 {
        if let ins = vm.inspection { return ins.fileSizeBytes }
        if let url = vm.selectedFile?.url,
           let sz = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize {
            return Int64(sz)
        }
        return 0
    }

    private var primaryButtonTitle: String {
        if vm.isExportWorking { return "正在导出…" }
        switch vm.exportConfig.tab {
        case .singlePDF:
            return needsCropFirst ? "框选范围…" : "导出 PDF…"
        case .multiPDF:
            return "导出多页 PDF…"
        case .image:
            return needsCropFirst ? "框选范围…" : "导出图片…"
        case .original:
            return "存储原图纸…"
        }
    }

    private func paperDimensionsLabel(for size: ExportPaperSize, orientation: ExportOrientation) -> String {
        switch size {
        case .auto:
            return "自适应纸张"
        case .a4:
            return orientation == .landscape ? "A4 横向 (297 × 210 mm)" : "A4 纵向 (210 × 297 mm)"
        case .a3:
            return orientation == .landscape ? "A3 横向 (420 × 297 mm)" : "A3 纵向 (297 × 420 mm)"
        case .a2:
            return orientation == .landscape ? "A2 横向 (594 × 420 mm)" : "A2 纵向 (420 × 594 mm)"
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            // Main Native macOS Two-Column Split (Left Live Stage + Right Compact Inspector)
            HStack(spacing: 0) {
                leftPreviewStage
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(StudioPalette.canvasVoid)

                Rectangle()
                    .fill(StudioPalette.divider)
                    .frame(width: 1)

                rightInspectorPane
                    .frame(width: 348)
                    .frame(maxHeight: .infinity)
                    .background(StudioPalette.panelBackground)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            Rectangle()
                .fill(StudioPalette.divider)
                .frame(height: 1)

            // Standard macOS Sheet Footer (Left auxiliary action, Right Cancel + Default Primary)
            nativeSheetFooter
        }
        .frame(width: 820, height: 520)
        .background(StudioPalette.panelBackground)
        .onChange(of: vm.exportConfig) { _, _ in
            vm.refreshExportPreview()
        }
    }

    // MARK: - Left Large Preview Stage

    private var leftPreviewStage: some View {
        VStack(spacing: 0) {
            ZStack {
                if let img = vm.exportPreviewImage {
                    Image(nsImage: img)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .clipShape(RoundedRectangle(cornerRadius: 4))
                        .overlay(
                            RoundedRectangle(cornerRadius: 4)
                                .stroke(Color.black.opacity(0.18), lineWidth: 0.75)
                        )
                        .shadow(color: .black.opacity(0.32), radius: 14, y: 5)
                        .padding(.horizontal, 26)
                        .padding(.vertical, 22)
                } else {
                    VStack(spacing: 8) {
                        ProgressView()
                            .controlSize(.small)
                        Text("正在生成预览…")
                            .font(.system(size: 11.5))
                            .foregroundStyle(StudioPalette.textSecondary)
                    }
                }

                if vm.isRenderingExportPreview && vm.exportPreviewImage != nil {
                    VStack {
                        HStack {
                            Spacer()
                            ProgressView()
                                .controlSize(.small)
                                .padding(12)
                        }
                        Spacer()
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            // Multi-page frame stepper directly below preview
            if vm.exportConfig.tab == .multiPDF && vm.detectedMultiFrameCount > 1 {
                HStack(spacing: 10) {
                    Button {
                        if vm.exportPreviewFrameIndex > 0 {
                            vm.exportPreviewFrameIndex -= 1
                            vm.refreshExportPreview()
                        }
                    } label: {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 10.5, weight: .semibold))
                            .frame(width: 22, height: 22)
                            .background(StudioPalette.elevatedSurface, in: RoundedRectangle(cornerRadius: 5))
                    }
                    .buttonStyle(.plain)
                    .disabled(vm.exportPreviewFrameIndex <= 0)

                    Text("预览图框 \(vm.exportPreviewFrameIndex + 1) / \(vm.detectedMultiFrameCount)")
                        .font(.system(size: 11, weight: .medium).monospacedDigit())
                        .foregroundStyle(StudioPalette.textPrimary)

                    Button {
                        if vm.exportPreviewFrameIndex < vm.detectedMultiFrameCount - 1 {
                            vm.exportPreviewFrameIndex += 1
                            vm.refreshExportPreview()
                        }
                    } label: {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 10.5, weight: .semibold))
                            .frame(width: 22, height: 22)
                            .background(StudioPalette.elevatedSurface, in: RoundedRectangle(cornerRadius: 5))
                    }
                    .buttonStyle(.plain)
                    .disabled(vm.exportPreviewFrameIndex >= vm.detectedMultiFrameCount - 1)
                }
                .padding(.bottom, 6)
            }

            // Crisp single-line spec metadata bar
            Text(stageCaption)
                .font(.system(size: 11).monospacedDigit())
                .foregroundStyle(StudioPalette.textSecondary)
                .lineLimit(1)
                .truncationMode(.middle)
                .padding(.horizontal, 16)
                .padding(.bottom, 12)
        }
    }

    // MARK: - Right Native macOS Inspector Form (Zero Scrolling!)

    private var rightInspectorPane: some View {
        VStack(alignment: .leading, spacing: 14) {
            // Top native segmented tab control
            Picker("", selection: Binding(
                get: { vm.exportConfig.tab },
                set: { newTab in
                    vm.exportConfig.tab = newTab
                    if newTab == .multiPDF && !vm.splitFrames {
                        vm.redetectMultiFrames()
                    } else {
                        vm.refreshExportPreview()
                    }
                }
            )) {
                Text("单页 PDF").tag(ExportTab.singlePDF)
                Text("多页 PDF").tag(ExportTab.multiPDF)
                Text("图片").tag(ExportTab.image)
                Text("原图纸").tag(ExportTab.original)
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            formDivider

            Group {
                switch vm.exportConfig.tab {
                case .singlePDF:
                    singlePDFForm
                case .multiPDF:
                    multiPDFForm
                case .image:
                    imageForm
                case .original:
                    originalForm
                }
            }

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 16)
    }

    // MARK: - Tab Forms

    private var singlePDFForm: some View {
        VStack(alignment: .leading, spacing: 12) {
            scopeControlRow

            formDivider

            formRow("纸张规格") {
                Picker("", selection: configBinding.paperSize) {
                    ForEach(ExportPaperSize.allCases) { sz in
                        Text(sz.title).tag(sz)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }

            formRow("页面方向") {
                Picker("", selection: configBinding.orientation) {
                    ForEach(ExportOrientation.allCases) { ori in
                        Text(ori.title).tag(ori)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .disabled(vm.exportConfig.paperSize == .auto)
                .opacity(vm.exportConfig.paperSize == .auto ? 0.45 : 1.0)
            }

            formDivider

            colorModeSection

            formDivider

            checkboxOptionsSection
        }
    }

    private var multiPDFForm: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Frame detection & selection row
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("自动图框")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(StudioPalette.textSecondary)
                        .frame(width: 60, alignment: .trailing)

                    HStack(spacing: 6) {
                        Text("共识别 \(vm.detectedMultiFrameCount) 个图框")
                            .font(.system(size: 12))
                            .foregroundStyle(StudioPalette.textPrimary)
                        Spacer()
                        Button {
                            vm.redetectMultiFrames()
                        } label: {
                            if vm.isDetectingFrames {
                                ProgressView().controlSize(.mini)
                            } else {
                                Text("重新识别")
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(StudioPalette.accent)
                            }
                        }
                        .buttonStyle(.plain)
                        .disabled(vm.isDetectingFrames)
                    }
                }

                if vm.detectedMultiFrameCount > 1 {
                    HStack(alignment: .center, spacing: 8) {
                        let allSelected = vm.exportConfig.selectedFrameIndices.count == vm.detectedMultiFrameCount
                        Button(allSelected ? "仅首框" : "全选") {
                            vm.exportConfig.selectedFrameIndices = allSelected
                                ? [0]
                                : Set(0..<vm.detectedMultiFrameCount)
                        }
                        .font(.system(size: 11))
                        .foregroundStyle(StudioPalette.accent)
                        .frame(width: 60, alignment: .trailing)
                        .buttonStyle(.plain)

                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 5) {
                                ForEach(0..<vm.detectedMultiFrameCount, id: \.self) { idx in
                                    let checked = vm.exportConfig.selectedFrameIndices.contains(idx)
                                    Button {
                                        if checked {
                                            if vm.exportConfig.selectedFrameIndices.count > 1 {
                                                vm.exportConfig.selectedFrameIndices.remove(idx)
                                            }
                                        } else {
                                            vm.exportConfig.selectedFrameIndices.insert(idx)
                                        }
                                        vm.exportPreviewFrameIndex = idx
                                        vm.refreshExportPreview()
                                    } label: {
                                        Text("\(idx + 1)")
                                            .font(.system(size: 11, weight: checked ? .semibold : .regular).monospacedDigit())
                                            .foregroundStyle(checked ? .white : StudioPalette.textSecondary)
                                            .frame(minWidth: 24, minHeight: 22)
                                            .padding(.horizontal, 5)
                                            .background(checked ? StudioPalette.accent : StudioPalette.elevatedSurface, in: RoundedRectangle(cornerRadius: 5))
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                }
            }

            formDivider

            formRow("纸张规格") {
                Picker("", selection: configBinding.paperSize) {
                    ForEach(ExportPaperSize.allCases) { sz in
                        Text(sz.title).tag(sz)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }

            formRow("页面方向") {
                Picker("", selection: configBinding.orientation) {
                    ForEach(ExportOrientation.allCases) { ori in
                        Text(ori.title).tag(ori)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .disabled(vm.exportConfig.paperSize == .auto)
                .opacity(vm.exportConfig.paperSize == .auto ? 0.45 : 1.0)
            }

            formDivider

            colorModeSection

            formDivider

            checkboxOptionsSection
        }
    }

    private var imageForm: some View {
        VStack(alignment: .leading, spacing: 12) {
            scopeControlRow

            formDivider

            formRow("清晰度") {
                Picker("", selection: configBinding.clarity) {
                    ForEach(ExportImageClarity.allCases) { c in
                        Text(c.title).tag(c)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }

            formRow("图片格式") {
                Picker("", selection: configBinding.imageFormat) {
                    ForEach(ExportImageFormat.allCases) { f in
                        Text(f.title).tag(f)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }

            formDivider

            colorModeSection

            formDivider

            checkboxOptionsSection
        }
    }

    private var originalForm: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let file = vm.selectedFile {
                infoRow("文件名", file.name)
                infoRow("格式", "\(file.ext) 原始图纸")
                infoRow("大小", ByteCountFormatter.string(fromByteCount: currentFileSizeBytes, countStyle: .file))
                if let ver = vm.inspection?.versionCode, !ver.isEmpty {
                    infoRow("版本", ver)
                }

                formDivider

                HStack(alignment: .top, spacing: 7) {
                    Image(systemName: "checkmark.shield.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(.green)
                        .padding(.top, 1)
                    Text("逐字节保留原始 CAD 图纸，不改动图层、块定义与几何精度。")
                        .font(.system(size: 11.5))
                        .foregroundStyle(StudioPalette.textSecondary)
                }

                formDivider

                VStack(alignment: .leading, spacing: 8) {
                    Text("其他桌面操作")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(StudioPalette.textSecondary)

                    HStack(spacing: 8) {
                        Button("导出矢量 SVG…") {
                            vm.isExportSheetPresented = false
                            vm.exportCurrent(format: .svg, includeMarkups: false)
                        }
                        .controlSize(.regular)

                        Button("在访达中显示") {
                            vm.revealSelectedInFinder()
                        }
                        .controlSize(.regular)
                    }
                }
            }
        }
    }

    // MARK: - Shared macOS Form Controls

    private var scopeControlRow: some View {
        VStack(alignment: .leading, spacing: 6) {
            formRow("导出范围") {
                Picker("", selection: configBinding.scope) {
                    Text("全图").tag(ExportScope.fullDrawing)
                    Text("当前视图").tag(ExportScope.currentView)
                    Text("框选").tag(ExportScope.cropRegion)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }

            if vm.exportConfig.scope == .cropRegion {
                HStack(spacing: 8) {
                    Spacer().frame(width: 60)
                    Image(systemName: vm.customExportCrop != nil ? "checkmark.circle.fill" : "crop")
                        .font(.system(size: 11))
                        .foregroundStyle(vm.customExportCrop != nil ? .green : StudioPalette.accent)
                    Text(vm.customExportCrop != nil ? "已选定自定义区域" : "尚未框选导出区域")
                        .font(.system(size: 11))
                        .foregroundStyle(StudioPalette.textSecondary)
                    Spacer()
                    Button(vm.customExportCrop != nil ? "重新框选…" : "去框选…") {
                        vm.startExportCropSelection()
                    }
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(StudioPalette.accent)
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var colorModeSection: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text("色彩模式")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(StudioPalette.textSecondary)

            HStack(spacing: 8) {
                ForEach(ExportColorMode.allCases) { mode in
                    let active = vm.exportConfig.colorMode == mode
                    Button {
                        vm.exportConfig.colorMode = mode
                    } label: {
                        VStack(spacing: 4) {
                            ColorModeMiniPreview(mode: mode)
                                .frame(height: 36)
                                .clipShape(RoundedRectangle(cornerRadius: 5))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 5)
                                        .stroke(active ? StudioPalette.accent : StudioPalette.divider, lineWidth: active ? 2 : 1)
                                )
                            Text(mode.title)
                                .font(.system(size: 11, weight: active ? .semibold : .regular))
                                .foregroundStyle(active ? StudioPalette.textPrimary : StudioPalette.textSecondary)
                        }
                        .frame(maxWidth: .infinity)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var checkboxOptionsSection: some View {
        let visibleCount = vm.reviewDoc.items.filter(\.isVisible).count
        return VStack(alignment: .leading, spacing: 8) {
            Toggle(isOn: configBinding.thickenLines) {
                HStack(spacing: 6) {
                    Text("线条加粗")
                        .font(.system(size: 12))
                        .foregroundStyle(StudioPalette.textPrimary)
                    Text("细线防模糊")
                        .font(.system(size: 11))
                        .foregroundStyle(StudioPalette.textTertiary)
                }
            }
            .toggleStyle(.checkbox)

            Toggle(isOn: configBinding.includeMarkups) {
                HStack(spacing: 6) {
                    Text("包含测量与批注")
                        .font(.system(size: 12))
                        .foregroundStyle(StudioPalette.textPrimary)
                    Text(visibleCount > 0 ? "共 \(visibleCount) 条" : "无标记")
                        .font(.system(size: 11).monospacedDigit())
                        .foregroundStyle(StudioPalette.textTertiary)
                }
            }
            .toggleStyle(.checkbox)
        }
    }

    // MARK: - Native macOS Footer Bar

    private var nativeSheetFooter: some View {
        HStack(spacing: 10) {
            if vm.exportConfig.tab == .original {
                if let fileURL = vm.selectedFile?.url {
                    ShareFileButton(fileURL: fileURL)
                        .fixedSize()
                }
            } else {
                Button {
                    vm.previewConfiguredExport()
                } label: {
                    Label("在“预览”中打开", systemImage: "eye")
                }
                .controlSize(.regular)
                .disabled(vm.isExportWorking)
            }

            Spacer()

            if vm.isExportWorking {
                ProgressView()
                    .controlSize(.small)
            }

            Button("取消") {
                vm.isExportSheetPresented = false
            }
            .keyboardShortcut(.cancelAction)
            .controlSize(.regular)

            Button(primaryButtonTitle) {
                vm.executeConfiguredExport()
            }
            .buttonStyle(.borderedProminent)
            .keyboardShortcut(.defaultAction)
            .controlSize(.regular)
            .disabled(vm.isExportWorking || vm.selectedFile == nil)
        }
        .padding(.horizontal, 18)
        .frame(height: 50)
        .background(StudioPalette.topBar)
    }

    // MARK: - Helpers

    private func formRow<Control: View>(_ label: String, @ViewBuilder control: () -> Control) -> some View {
        HStack(spacing: 10) {
            Text(label)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(StudioPalette.textSecondary)
                .frame(width: 60, alignment: .trailing)
            control()
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func infoRow(_ label: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(label)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(StudioPalette.textSecondary)
                .frame(width: 52, alignment: .trailing)
            Text(value)
                .font(.system(size: 12).monospacedDigit())
                .foregroundStyle(StudioPalette.textPrimary)
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer(minLength: 0)
        }
    }

    private var formDivider: some View {
        Rectangle()
            .fill(StudioPalette.divider)
            .frame(height: 1)
    }
}

// MARK: - Miniature Schematic Swatches for Color Mode

private struct ColorModeMiniPreview: View {
    let mode: ExportColorMode

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            let pad: CGFloat = 5

            let bgColor: Color = mode.isDarkBackground ? Color(red: 0.08, green: 0.09, blue: 0.11) : .white
            let primaryLine: Color = {
                switch mode {
                case .whiteColor: return Color(red: 0.22, green: 0.36, blue: 0.78)
                case .whiteBW: return Color(white: 0.14)
                case .darkOriginal: return Color(red: 0.32, green: 0.78, blue: 0.96)
                }
            }()
            let accentLine: Color = {
                switch mode {
                case .whiteColor: return Color(red: 0.92, green: 0.56, blue: 0.18)
                case .whiteBW: return Color(white: 0.34)
                case .darkOriginal: return Color(red: 0.98, green: 0.78, blue: 0.24)
                }
            }()

            ZStack {
                bgColor
                Path { path in
                    let rect = CGRect(x: pad, y: pad, width: w - pad * 2, height: h - pad * 2)
                    path.addRect(rect)
                    let splitX = rect.minX + rect.width * 0.52
                    path.move(to: CGPoint(x: splitX, y: rect.minY))
                    path.addLine(to: CGPoint(x: splitX, y: rect.maxY))
                    let midY = rect.midY
                    path.move(to: CGPoint(x: rect.minX, y: midY))
                    path.addLine(to: CGPoint(x: splitX, y: midY))
                }
                .stroke(primaryLine, lineWidth: 1.0)

                Path { path in
                    let cx = pad + (w - pad * 2) * 0.68
                    let cy = h * 0.52
                    let r: CGFloat = min(w, h) * 0.12
                    path.addEllipse(in: CGRect(x: cx - r, y: cy - r, width: r * 2, height: r * 2))
                    path.move(to: CGPoint(x: pad + (w - pad * 2) * 0.56, y: pad - 1.5))
                    path.addLine(to: CGPoint(x: w - pad - 4, y: pad - 1.5))
                }
                .stroke(accentLine, lineWidth: 1.0)
            }
        }
    }
}

// MARK: - Native macOS Share Button (NSSharingServicePicker)

private struct ShareFileButton: NSViewRepresentable {
    let fileURL: URL

    func makeNSView(context: Context) -> NSButton {
        let btn = NSButton(title: "分享…", target: context.coordinator, action: #selector(Coordinator.share(_:)))
        btn.image = NSImage(systemSymbolName: "square.and.arrow.up", accessibilityDescription: "分享")
        btn.imagePosition = .imageLeading
        btn.bezelStyle = .rounded
        btn.controlSize = .regular
        return btn
    }

    func updateNSView(_ nsView: NSButton, context: Context) {
        context.coordinator.fileURL = fileURL
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(fileURL: fileURL)
    }

    final class Coordinator: NSObject {
        var fileURL: URL

        init(fileURL: URL) {
            self.fileURL = fileURL
        }

        @objc func share(_ sender: NSButton) {
            let picker = NSSharingServicePicker(items: [fileURL])
            picker.show(relativeTo: sender.bounds, of: sender, preferredEdge: .minY)
        }
    }
}

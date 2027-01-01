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

    private var previewBadgeText: String {
        let srcRect = vm.currentExportSourceRectForMetrics
        switch vm.exportConfig.tab {
        case .singlePDF:
            return vm.exportConfig.pdfBadgeText(contentAspect: srcRect.width / max(1, srcRect.height))
        case .multiPDF:
            let count = max(1, vm.exportConfig.selectedFrameIndices.count)
            let base = vm.exportConfig.pdfBadgeText(contentAspect: srcRect.width / max(1, srcRect.height))
            return "\(count) 页 · \(base)"
        case .image:
            let px = vm.exportConfig.imagePixelSize(for: srcRect)
            return "\(px.width) × \(px.height) px · \(vm.exportConfig.clarity.title)"
        case .original:
            return ""
        }
    }

    private var primaryButtonTitle: String {
        if vm.isExportWorking {
            return "正在导出…"
        }
        switch vm.exportConfig.tab {
        case .singlePDF:
            return needsCropFirst ? "框选导出 PDF" : "导出单页 PDF"
        case .multiPDF:
            return "导出多页 PDF"
        case .image:
            return needsCropFirst ? "框选导出图片" : "导出图片"
        case .original:
            return "保存原图纸"
        }
    }

    private var primaryButtonIcon: String {
        if needsCropFirst { return "crop" }
        switch vm.exportConfig.tab {
        case .original: return "square.and.arrow.down"
        default: return "square.and.arrow.up"
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            // Header
            ZStack {
                Text("导出与分享")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(StudioPalette.textPrimary)

                HStack {
                    Spacer()
                    Button {
                        vm.isExportSheetPresented = false
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(StudioPalette.textSecondary)
                            .frame(width: 26, height: 26)
                            .background(StudioPalette.elevatedSurface, in: Circle())
                    }
                    .buttonStyle(.plain)
                    .keyboardShortcut(.cancelAction)
                }
            }
            .padding(.horizontal, 18)
            .padding(.top, 14)
            .padding(.bottom, 10)

            // 4-Tab Segmented Selector (单页 PDF | 多页 PDF | 导出图片 | 原图纸)
            HStack(spacing: 3) {
                ForEach(ExportTab.allCases) { tab in
                    let active = vm.exportConfig.tab == tab
                    Button {
                        vm.exportConfig.tab = tab
                        if tab == .multiPDF && !vm.splitFrames {
                            vm.redetectMultiFrames()
                        } else {
                            vm.refreshExportPreview()
                        }
                    } label: {
                        Text(tab.title)
                            .font(.system(size: 12.5, weight: active ? .semibold : .medium))
                            .foregroundStyle(active ? Color.black.opacity(0.92) : StudioPalette.textSecondary)
                            .frame(maxWidth: .infinity)
                            .frame(height: 30)
                            .background(
                                RoundedRectangle(cornerRadius: 7)
                                    .fill(active ? Color.white : Color.clear)
                                    .shadow(color: active ? .black.opacity(0.14) : .clear, radius: 2, y: 1)
                            )
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(3)
            .background(StudioPalette.elevatedSurface.opacity(0.75), in: RoundedRectangle(cornerRadius: 9))
            .overlay(RoundedRectangle(cornerRadius: 9).stroke(StudioPalette.divider, lineWidth: 1))
            .padding(.horizontal, 18)
            .padding(.bottom, 12)

            // Scrollable Tab Content
            ScrollView {
                VStack(spacing: 12) {
                    switch vm.exportConfig.tab {
                    case .singlePDF:
                        previewCard
                        scopeCard
                        pdfPageStyleCard
                    case .multiPDF:
                        multiFrameCard
                        pdfPageStyleCard
                    case .image:
                        previewCard
                        scopeCard
                        imageClarityStyleCard
                    case .original:
                        originalFileCard
                    }
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 14)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            Rectangle().fill(StudioPalette.divider).frame(height: 1)

            // Sticky Bottom Action Bar
            bottomActionBar
                .padding(.horizontal, 18)
                .padding(.vertical, 12)
                .background(StudioPalette.panelBackground)
        }
        .frame(width: 540, height: 660)
        .background(StudioPalette.canvasVoid)
        .onChange(of: vm.exportConfig) { _, _ in
            vm.refreshExportPreview()
        }
    }

    // MARK: - Live Preview Card

    private var previewCard: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 11)
                .fill(StudioPalette.panelBackground)
                .overlay(RoundedRectangle(cornerRadius: 11).stroke(StudioPalette.divider, lineWidth: 1))

            VStack(spacing: 0) {
                ZStack(alignment: .bottomTrailing) {
                    if let img = vm.exportPreviewImage {
                        Image(nsImage: img)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .frame(maxWidth: 300, maxHeight: 158)
                            .clipShape(RoundedRectangle(cornerRadius: 6))
                            .overlay(
                                RoundedRectangle(cornerRadius: 6)
                                    .stroke(StudioPalette.divider, lineWidth: 0.8)
                            )
                            .shadow(color: .black.opacity(0.28), radius: 8, y: 3)
                    } else {
                        RoundedRectangle(cornerRadius: 6)
                            .fill(vm.exportConfig.colorMode.isDarkBackground ? Color(red: 0.09, green: 0.1, blue: 0.11) : Color.white)
                            .frame(width: 220, height: 148)
                            .overlay(ProgressView().controlSize(.small))
                    }

                    if !previewBadgeText.isEmpty {
                        Text(previewBadgeText)
                            .font(.system(size: 10.5, weight: .medium).monospacedDigit())
                            .foregroundStyle(.white)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Color.black.opacity(0.72), in: Capsule())
                            .padding(6)
                    }
                }
            }
            .padding(.vertical, 14)

            if vm.isRenderingExportPreview {
                VStack {
                    HStack {
                        Spacer()
                        ProgressView()
                            .controlSize(.mini)
                            .padding(10)
                    }
                    Spacer()
                }
            }
        }
        .frame(height: 184)
    }

    // MARK: - Export Scope Card (全图 | 当前视图 | 框选范围)

    private var scopeCard: some View {
        exportCard("导出范围", trailing: {
            if vm.exportConfig.scope == .cropRegion {
                Button(vm.customExportCrop == nil ? "去框选" : "重新框选") {
                    vm.startExportCropSelection()
                }
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(StudioPalette.accent)
                .buttonStyle(.plain)
            }
        }) {
            HStack(spacing: 8) {
                ForEach(ExportScope.allCases) { scope in
                    let active = vm.exportConfig.scope == scope
                    Button {
                        vm.exportConfig.scope = scope
                    } label: {
                        HStack(spacing: 5) {
                            if let icon = scope.systemImage {
                                Image(systemName: icon)
                                    .font(.system(size: 11.5))
                            }
                            Text(scope.title)
                                .font(.system(size: 12.5, weight: active ? .semibold : .medium))
                        }
                        .foregroundStyle(active ? StudioPalette.textPrimary : StudioPalette.textSecondary)
                        .frame(maxWidth: .infinity)
                        .frame(height: 36)
                        .background(
                            RoundedRectangle(cornerRadius: 8)
                                .fill(active ? StudioPalette.accent.opacity(0.18) : StudioPalette.elevatedSurface)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 8)
                                .stroke(active ? StudioPalette.accent : StudioPalette.divider, lineWidth: active ? 1.4 : 1)
                        )
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    // MARK: - Multi-Page Frame Detection Card

    private var multiFrameCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: "rectangle.3.group")
                    .font(.system(size: 18))
                    .foregroundStyle(StudioPalette.accent)
                    .frame(width: 28)

                VStack(alignment: .leading, spacing: 2) {
                    Text("已自动识别 \(vm.detectedMultiFrameCount) 个图框")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(StudioPalette.textPrimary)
                    Text(vm.detectedMultiFrameCount > 1
                         ? "勾选需要合并导出的图框，每个图框自动排为一页。"
                         : "当前图纸包含 1 个主图框，将按所选纸张规格导出。")
                        .font(.system(size: 11))
                        .foregroundStyle(StudioPalette.textSecondary)
                }

                Spacer()

                Button {
                    vm.redetectMultiFrames()
                } label: {
                    if vm.isDetectingFrames {
                        ProgressView().controlSize(.mini)
                    } else {
                        Text("重新识别")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(StudioPalette.accent)
                    }
                }
                .buttonStyle(.plain)
                .disabled(vm.isDetectingFrames)
            }

            if vm.detectedMultiFrameCount > 1 {
                Rectangle().fill(StudioPalette.divider).frame(height: 1)

                HStack(spacing: 6) {
                    let allSelected = vm.exportConfig.selectedFrameIndices.count == vm.detectedMultiFrameCount
                    Button(allSelected ? "取消全选" : "全选") {
                        if allSelected {
                            vm.exportConfig.selectedFrameIndices = [0]
                        } else {
                            vm.exportConfig.selectedFrameIndices = Set(0..<vm.detectedMultiFrameCount)
                        }
                    }
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(StudioPalette.accent)
                    .buttonStyle(.plain)

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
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
                                } label: {
                                    HStack(spacing: 4) {
                                        Image(systemName: checked ? "checkmark.circle.fill" : "circle")
                                            .font(.system(size: 11))
                                        Text("图框 \(idx + 1)")
                                            .font(.system(size: 11.5, weight: checked ? .semibold : .regular).monospacedDigit())
                                    }
                                    .foregroundStyle(checked ? .white : StudioPalette.textSecondary)
                                    .padding(.horizontal, 9)
                                    .frame(height: 24)
                                    .background(checked ? StudioPalette.accent : StudioPalette.elevatedSurface, in: Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }
        }
        .padding(14)
        .background(StudioPalette.panelBackground, in: RoundedRectangle(cornerRadius: 11))
        .overlay(RoundedRectangle(cornerRadius: 11).stroke(StudioPalette.divider, lineWidth: 1))
    }

    // MARK: - PDF Page & Style Card

    private var pdfPageStyleCard: some View {
        exportCard("页面与样式") {
            VStack(spacing: 12) {
                // 纸张规格
                HStack {
                    Text("纸张规格")
                        .font(.system(size: 12.5))
                        .foregroundStyle(StudioPalette.textPrimary)
                    Spacer()
                    pillSegment(ExportPaperSize.allCases, selection: configBinding.paperSize) { $0.title }
                }

                Rectangle().fill(StudioPalette.divider).frame(height: 1)

                // 页面方向
                HStack {
                    Text("页面方向")
                        .font(.system(size: 12.5))
                        .foregroundStyle(vm.exportConfig.paperSize == .auto ? StudioPalette.textTertiary : StudioPalette.textPrimary)
                    Spacer()
                    pillSegment(ExportOrientation.allCases, selection: configBinding.orientation) { $0.title }
                        .disabled(vm.exportConfig.paperSize == .auto)
                        .opacity(vm.exportConfig.paperSize == .auto ? 0.45 : 1.0)
                }

                Rectangle().fill(StudioPalette.divider).frame(height: 1)

                colorModeSelector

                Rectangle().fill(StudioPalette.divider).frame(height: 1)

                commonStyleToggles
            }
        }
    }

    // MARK: - Image Clarity & Style Card

    private var imageClarityStyleCard: some View {
        exportCard("清晰度与样式") {
            VStack(spacing: 12) {
                HStack {
                    Text("清晰度")
                        .font(.system(size: 12.5))
                        .foregroundStyle(StudioPalette.textPrimary)
                    Spacer()
                    pillSegment(ExportImageClarity.allCases, selection: configBinding.clarity) { $0.title }
                }

                Rectangle().fill(StudioPalette.divider).frame(height: 1)

                HStack {
                    Text("图片格式")
                        .font(.system(size: 12.5))
                        .foregroundStyle(StudioPalette.textPrimary)
                    Spacer()
                    pillSegment(ExportImageFormat.allCases, selection: configBinding.imageFormat) { $0.title }
                }

                Rectangle().fill(StudioPalette.divider).frame(height: 1)

                colorModeSelector

                Rectangle().fill(StudioPalette.divider).frame(height: 1)

                commonStyleToggles
            }
        }
    }

    // MARK: - Visual Color Mode Cards (白底彩色 | 白底黑白 | 暗底原色)

    private var colorModeSelector: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("色彩模式")
                .font(.system(size: 12.5))
                .foregroundStyle(StudioPalette.textPrimary)

            HStack(spacing: 10) {
                ForEach(ExportColorMode.allCases) { mode in
                    let active = vm.exportConfig.colorMode == mode
                    Button {
                        vm.exportConfig.colorMode = mode
                    } label: {
                        VStack(spacing: 5) {
                            ColorModeMiniPreview(mode: mode)
                                .frame(height: 44)
                                .clipShape(RoundedRectangle(cornerRadius: 7))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 7)
                                        .stroke(active ? StudioPalette.accent : StudioPalette.divider, lineWidth: active ? 2.2 : 1)
                                )
                            Text(mode.title)
                                .font(.system(size: 11.5, weight: active ? .semibold : .regular))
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

    private var commonStyleToggles: some View {
        VStack(spacing: 10) {
            HStack {
                VStack(alignment: .leading, spacing: 1.5) {
                    Text("线条加粗")
                        .font(.system(size: 12.5))
                        .foregroundStyle(StudioPalette.textPrimary)
                    Text("细线防模糊")
                        .font(.system(size: 10.5))
                        .foregroundStyle(StudioPalette.textTertiary)
                }
                Spacer()
                Toggle("", isOn: configBinding.thickenLines)
                    .toggleStyle(.switch)
                    .labelsHidden()
            }

            Rectangle().fill(StudioPalette.divider).frame(height: 1)

            HStack {
                let visibleCount = vm.reviewDoc.items.filter(\.isVisible).count
                VStack(alignment: .leading, spacing: 1.5) {
                    Text("包含测量与批注")
                        .font(.system(size: 12.5))
                        .foregroundStyle(StudioPalette.textPrimary)
                    Text(visibleCount > 0 ? "当前图纸共 \(visibleCount) 条标记" : "当前图纸无标记")
                        .font(.system(size: 10.5))
                        .foregroundStyle(StudioPalette.textTertiary)
                }
                Spacer()
                Toggle("", isOn: configBinding.includeMarkups)
                    .toggleStyle(.switch)
                    .labelsHidden()
            }
        }
    }

    // MARK: - Original CAD Tab

    private var originalFileCard: some View {
        VStack(spacing: 12) {
            if let file = vm.selectedFile {
                let sizeBytes = vm.inspection?.fileSizeBytes
                    ?? (try? file.url.resourceValues(forKeys: [.fileSizeKey]).fileSize).map(Int64.init)
                    ?? 0
                let sizeStr = ByteCountFormatter.string(fromByteCount: sizeBytes, countStyle: .file)

                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 12) {
                        Text(file.ext)
                            .font(.system(size: 12, weight: .bold).monospaced())
                            .foregroundStyle(StudioPalette.accent)
                            .frame(width: 44, height: 44)
                            .background(StudioPalette.accent.opacity(0.14), in: RoundedRectangle(cornerRadius: 10))

                        VStack(alignment: .leading, spacing: 3) {
                            Text(file.name)
                                .font(.system(size: 13.5, weight: .semibold))
                                .foregroundStyle(StudioPalette.textPrimary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                            HStack(spacing: 8) {
                                Text(sizeStr)
                                if let ver = vm.inspection?.versionCode, !ver.isEmpty {
                                    Text("·")
                                    Text(ver)
                                }
                            }
                            .font(.system(size: 11.5).monospacedDigit())
                            .foregroundStyle(StudioPalette.textSecondary)
                        }
                        Spacer()
                    }

                    Rectangle().fill(StudioPalette.divider).frame(height: 1)

                    HStack(spacing: 8) {
                        Image(systemName: "checkmark.shield")
                            .font(.system(size: 13))
                            .foregroundStyle(.green)
                        Text("导出未经修改的原始 CAD 图纸，完整保留图层、块定义与几何精度。")
                            .font(.system(size: 11.5))
                            .foregroundStyle(StudioPalette.textSecondary)
                    }
                }
                .padding(14)
                .background(StudioPalette.panelBackground, in: RoundedRectangle(cornerRadius: 11))
                .overlay(RoundedRectangle(cornerRadius: 11).stroke(StudioPalette.divider, lineWidth: 1))

                // Companion desktop actions
                VStack(spacing: 0) {
                    Button {
                        vm.isExportSheetPresented = false
                        vm.exportCurrent(format: .svg, includeMarkups: false)
                    } label: {
                        HStack {
                            Image(systemName: "scribble")
                                .font(.system(size: 12.5))
                                .foregroundStyle(StudioPalette.accent)
                                .frame(width: 20)
                            Text("导出矢量 SVG")
                                .font(.system(size: 12.5))
                                .foregroundStyle(StudioPalette.textPrimary)
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundStyle(StudioPalette.textTertiary)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 11)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    Rectangle().fill(StudioPalette.divider).frame(height: 1).padding(.horizontal, 14)

                    Button {
                        vm.revealSelectedInFinder()
                    } label: {
                        HStack {
                            Image(systemName: "folder")
                                .font(.system(size: 12.5))
                                .foregroundStyle(StudioPalette.textSecondary)
                                .frame(width: 20)
                            Text("在访达中显示原文件")
                                .font(.system(size: 12.5))
                                .foregroundStyle(StudioPalette.textPrimary)
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundStyle(StudioPalette.textTertiary)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 11)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                .background(StudioPalette.panelBackground, in: RoundedRectangle(cornerRadius: 11))
                .overlay(RoundedRectangle(cornerRadius: 11).stroke(StudioPalette.divider, lineWidth: 1))
            }
        }
    }

    // MARK: - Bottom Action Bar

    private var bottomActionBar: some View {
        HStack(spacing: 10) {
            if vm.exportConfig.tab == .original {
                if let fileURL = vm.selectedFile?.url {
                    ShareFileButton(fileURL: fileURL)
                        .frame(width: 104, height: 38)
                }
            } else {
                Button {
                    vm.previewConfiguredExport()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "eye")
                            .font(.system(size: 12.5))
                        Text("预览")
                            .font(.system(size: 13, weight: .medium))
                    }
                    .foregroundStyle(StudioPalette.textPrimary)
                    .frame(width: 104, height: 38)
                    .background(StudioPalette.elevatedSurface, in: RoundedRectangle(cornerRadius: 9))
                    .overlay(RoundedRectangle(cornerRadius: 9).stroke(StudioPalette.divider, lineWidth: 1))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(vm.isExportWorking)
            }

            Button {
                vm.executeConfiguredExport()
            } label: {
                HStack(spacing: 7) {
                    if vm.isExportWorking {
                        ProgressView()
                            .controlSize(.small)
                            .tint(.white)
                    } else {
                        Image(systemName: primaryButtonIcon)
                            .font(.system(size: 13, weight: .semibold))
                    }
                    Text(primaryButtonTitle)
                        .font(.system(size: 13.5, weight: .semibold))
                }
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .frame(height: 38)
                .background(StudioPalette.accent, in: RoundedRectangle(cornerRadius: 9))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(vm.isExportWorking || vm.selectedFile == nil)
            .keyboardShortcut(.defaultAction)
        }
    }

    // MARK: - Reusable Layout Helpers

    private func exportCard<Trailing: View, Content: View>(
        _ title: String,
        @ViewBuilder trailing: () -> Trailing = { EmptyView() },
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(title)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(StudioPalette.textSecondary)
                Spacer()
                trailing()
            }
            content()
        }
        .padding(14)
        .background(StudioPalette.panelBackground, in: RoundedRectangle(cornerRadius: 11))
        .overlay(RoundedRectangle(cornerRadius: 11).stroke(StudioPalette.divider, lineWidth: 1))
    }

    private func pillSegment<Item: Identifiable & Hashable>(
        _ items: [Item],
        selection: Binding<Item>,
        label: @escaping (Item) -> String
    ) -> some View {
        HStack(spacing: 2) {
            ForEach(items) { item in
                let active = selection.wrappedValue == item
                Button {
                    selection.wrappedValue = item
                } label: {
                    Text(label(item))
                        .font(.system(size: 11.5, weight: active ? .semibold : .regular))
                        .foregroundStyle(active ? .white : StudioPalette.textSecondary)
                        .padding(.horizontal, 10)
                        .frame(height: 24)
                        .background(active ? StudioPalette.accent : Color.clear, in: RoundedRectangle(cornerRadius: 6))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(2)
        .background(StudioPalette.elevatedSurface, in: RoundedRectangle(cornerRadius: 8))
    }
}

// MARK: - Miniature Schematic Cards for Color Mode Selector

private struct ColorModeMiniPreview: View {
    let mode: ExportColorMode

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            let pad: CGFloat = 6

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
                case .whiteBW: return Color(white: 0.32)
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
                .stroke(primaryLine, lineWidth: 1.1)

                // Accent circle & top callout bar
                Path { path in
                    let cx = pad + (w - pad * 2) * 0.68
                    let cy = h * 0.52
                    let r: CGFloat = min(w, h) * 0.12
                    path.addEllipse(in: CGRect(x: cx - r, y: cy - r, width: r * 2, height: r * 2))
                    path.move(to: CGPoint(x: pad + (w - pad * 2) * 0.56, y: pad - 1.5))
                    path.addLine(to: CGPoint(x: w - pad - 4, y: pad - 1.5))
                }
                .stroke(accentLine, lineWidth: 1.1)
            }
        }
    }
}

// MARK: - Native macOS Share Sheet Button (NSSharingServicePicker)

private struct ShareFileButton: NSViewRepresentable {
    let fileURL: URL

    func makeNSView(context: Context) -> NSButton {
        let btn = NSButton(title: "分享", target: context.coordinator, action: #selector(Coordinator.share(_:)))
        btn.image = NSImage(systemSymbolName: "square.and.arrow.up", accessibilityDescription: "分享")
        btn.imagePosition = .imageLeading
        btn.bezelStyle = .rounded
        btn.controlSize = .large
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

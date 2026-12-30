import AppKit
import SwiftUI

struct InspectorView: View {
    @Bindable var vm: WorkspaceViewModel
    @State private var hoveredLayer: String?
    @State private var copiedTextID: String?

    var body: some View {
        VStack(spacing: 0) {
            // Compositor-style dark panel header tabs
            HStack(spacing: 2) {
                ForEach(InspectorTab.allCases) { tab in
                    let active = vm.inspectorTab == tab
                    Button {
                        vm.inspectorTab = tab
                    } label: {
                        Text(tab.title)
                            .font(.system(size: 12, weight: active ? .semibold : .regular))
                            .foregroundStyle(active ? StudioPalette.textPrimary : StudioPalette.textSecondary)
                            .frame(maxWidth: .infinity)
                            .frame(height: 24)
                            .background(active ? StudioPalette.elevatedSurface : Color.clear, in: RoundedRectangle(cornerRadius: 5))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 8)
            .frame(height: 34)

            Rectangle().fill(StudioPalette.divider).frame(height: 1)

            // Tab body
            Group {
                switch vm.inspectorTab {
                case .layers:
                    layersTab
                case .text:
                    textTab
                case .info:
                    infoTab
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            Rectangle().fill(StudioPalette.divider).frame(height: 1)

            // Bottom panel action bar (Compositor style)
            HStack(spacing: 12) {
                Button {
                    vm.reloadCurrentDrawing(includeInspect: true)
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 11.5))
                        .foregroundStyle(StudioPalette.textSecondary)
                }
                .buttonStyle(.plain)
                .disabled(vm.selectedFile == nil)
                .help("重新解析当前图纸")

                Button {
                    vm.toggleIsolatedLayer(nil)
                } label: {
                    Image(systemName: "eye")
                        .font(.system(size: 11.5))
                        .foregroundStyle(vm.isolatedLayer != nil ? StudioPalette.accent : StudioPalette.textSecondary)
                }
                .buttonStyle(.plain)
                .disabled(vm.isolatedLayer == nil)
                .help("显示全部图层")

                Spacer()

                Button {
                    vm.openCurrentPDFInPreview()
                } label: {
                    Image(systemName: "macwindow.badge.plus")
                        .font(.system(size: 11.5))
                        .foregroundStyle(StudioPalette.textSecondary)
                }
                .buttonStyle(.plain)
                .disabled(vm.currentPDFURL == nil)
                .help("在系统“预览”中打开")

                Button {
                    vm.revealSelectedInFinder()
                } label: {
                    Image(systemName: "folder")
                        .font(.system(size: 11.5))
                        .foregroundStyle(StudioPalette.textSecondary)
                }
                .buttonStyle(.plain)
                .disabled(vm.selectedFile == nil)
                .help("在访达中显示原图")
            }
            .padding(.horizontal, 12)
            .frame(height: 28)
        }
        .frame(width: 268)
        .background(StudioPalette.panelBackground)
    }

    // MARK: - Layers Tab

    private var layersTab: some View {
        VStack(spacing: 0) {
            // Filter field
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 11))
                    .foregroundStyle(StudioPalette.textTertiary)
                TextField("筛选图层…", text: $vm.layerSearchText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
                    .foregroundStyle(StudioPalette.textPrimary)
                if !vm.layerSearchText.isEmpty {
                    Button {
                        vm.layerSearchText = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(StudioPalette.textSecondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(StudioPalette.elevatedSurface, in: RoundedRectangle(cornerRadius: 6))
            .padding(8)

            if let ins = vm.inspection, !ins.layers.isEmpty {
                ScrollView {
                    LazyVStack(spacing: 2) {
                        // All layers row
                        let isAll = vm.isolatedLayer == nil
                        HStack(spacing: 8) {
                            Image(systemName: isAll ? "eye.fill" : "eye")
                                .font(.system(size: 11))
                                .foregroundStyle(isAll ? .white : StudioPalette.textSecondary)
                                .frame(width: 14)
                            Text("全部图层")
                                .font(.system(size: 12, weight: isAll ? .semibold : .regular))
                                .foregroundStyle(isAll ? .white : StudioPalette.textPrimary)
                            Spacer()
                            Text("\(ins.layers.count) 层")
                                .font(.system(size: 10.5).monospacedDigit())
                                .foregroundStyle(isAll ? .white.opacity(0.8) : StudioPalette.textTertiary)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 6)
                        .background(
                            RoundedRectangle(cornerRadius: 5)
                                .fill(isAll ? StudioPalette.elevatedSurface : Color.clear)
                        )
                        .padding(.horizontal, 6)
                        .contentShape(Rectangle())
                        .onTapGesture {
                            if vm.isolatedLayer != nil {
                                vm.toggleIsolatedLayer(nil)
                            }
                        }

                        Rectangle()
                            .fill(StudioPalette.divider)
                            .frame(height: 1)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)

                        ForEach(vm.filteredLayers) { layer in
                            let isSelected = vm.isolatedLayer == layer.name
                            HStack(spacing: 8) {
                                Image(systemName: isSelected ? "eye.fill" : "square.3.layers.3d")
                                    .font(.system(size: 11))
                                    .foregroundStyle(isSelected ? .white : StudioPalette.textSecondary)
                                    .frame(width: 14)
                                Text(layer.name)
                                    .font(.system(size: 12, weight: isSelected ? .medium : .regular))
                                    .foregroundStyle(isSelected ? .white : StudioPalette.textPrimary)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                Spacer(minLength: 4)
                                Text("\(layer.entityCount)")
                                    .font(.system(size: 10.5).monospacedDigit())
                                    .foregroundStyle(isSelected ? .white.opacity(0.85) : StudioPalette.textTertiary)
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .background(
                                RoundedRectangle(cornerRadius: 5)
                                    .fill(
                                        isSelected
                                            ? StudioPalette.accent
                                            : (hoveredLayer == layer.name ? StudioPalette.hoverSurface : Color.clear)
                                    )
                            )
                            .padding(.horizontal, 6)
                            .contentShape(Rectangle())
                            .onTapGesture {
                                vm.toggleIsolatedLayer(layer.name)
                            }
                            .onHover { hovering in
                                hoveredLayer = hovering ? layer.name : nil
                            }
                            .help("点击隔离查看该图层，再次点击恢复全部")
                        }
                    }
                    .padding(.bottom, 10)
                }
            } else {
                emptyInspectorState(
                    icon: "square.3.layers.3d",
                    title: "暂无图层",
                    subtitle: "打开 .dwg 或 .dxf 图纸后显示全部图层"
                )
            }
        }
    }

    // MARK: - Text Search Tab

    private var textTab: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 11))
                    .foregroundStyle(StudioPalette.textTertiary)
                TextField("搜索零件号/文字，回车检索", text: $vm.drawingTextQuery)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
                    .foregroundStyle(StudioPalette.textPrimary)
                    .onSubmit {
                        vm.runTextSearch()
                    }
                if vm.isSearchingText {
                    ProgressView()
                        .controlSize(.mini)
                } else if !vm.drawingTextQuery.isEmpty {
                    Button {
                        vm.drawingTextQuery = ""
                        vm.queriedTexts = []
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(StudioPalette.textSecondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(StudioPalette.elevatedSurface, in: RoundedRectangle(cornerRadius: 6))
            .padding(8)

            if vm.displayedTexts.isEmpty {
                emptyInspectorState(
                    icon: "text.magnifyingglass",
                    title: "暂无匹配文本",
                    subtitle: "输入图号、材质或标准号后按回车检索"
                )
            } else {
                ScrollView {
                    LazyVStack(spacing: 4) {
                        ForEach(vm.displayedTexts) { item in
                            VStack(alignment: .leading, spacing: 4) {
                                HStack(alignment: .top, spacing: 6) {
                                    Text(item.text)
                                        .font(.system(size: 12))
                                        .foregroundStyle(StudioPalette.textPrimary)
                                        .textSelection(.enabled)
                                        .frame(maxWidth: .infinity, alignment: .leading)

                                    Button {
                                        NSPasteboard.general.clearContents()
                                        NSPasteboard.general.setString(item.text, forType: .string)
                                        copiedTextID = item.id
                                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                                            if copiedTextID == item.id { copiedTextID = nil }
                                        }
                                    } label: {
                                        Image(systemName: copiedTextID == item.id ? "checkmark" : "doc.on.doc")
                                            .font(.system(size: 10.5))
                                            .foregroundStyle(copiedTextID == item.id ? .green : StudioPalette.textTertiary)
                                    }
                                    .buttonStyle(.plain)
                                    .help("复制文本")
                                }

                                HStack {
                                    Text(item.layer)
                                        .font(.system(size: 10))
                                        .foregroundStyle(StudioPalette.textSecondary)
                                        .padding(.horizontal, 5)
                                        .padding(.vertical, 1)
                                        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 3))
                                    Spacer()
                                    Text(String(format: "X:%.0f  Y:%.0f", item.x, item.y))
                                        .font(.system(size: 10).monospacedDigit())
                                        .foregroundStyle(StudioPalette.textTertiary)
                                }
                            }
                            .padding(.horizontal, 9)
                            .padding(.vertical, 7)
                            .background(StudioPalette.elevatedSurface.opacity(0.65), in: RoundedRectangle(cornerRadius: 6))
                            .padding(.horizontal, 8)
                        }
                    }
                    .padding(.bottom, 10)
                }
            }
        }
    }

    // MARK: - Info Tab

    private var infoTab: some View {
        Group {
            if let ins = vm.inspection, let file = vm.selectedFile {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        infoSection("图纸概要") {
                            infoRow("文件名称", file.name)
                            infoRow("DWG 版本", ins.versionCode)
                            infoRow("文件大小", ByteCountFormatter.string(fromByteCount: ins.fileSizeBytes, countStyle: .file))
                            infoRow("可见图元", "\(ins.visibleEntities)")
                            if ins.unknownEntities > 0 {
                                infoRow("代理/未知", "\(ins.unknownEntities)")
                            }
                            if let bbox = ins.bbox {
                                infoRow("图幅包络", String(format: "%.1f × %.1f", bbox.width, bbox.height))
                            }
                        }

                        if !ins.layouts.isEmpty {
                            infoSection("模型与布局") {
                                ForEach(ins.layouts) { layout in
                                    let active = vm.selectedLayout == layout.name
                                    HStack {
                                        Text(layout.name)
                                            .font(.system(size: 11.5, weight: active ? .semibold : .regular))
                                            .foregroundStyle(active ? .white : StudioPalette.textPrimary)
                                        Spacer()
                                        Text("\(layout.entities) 图元")
                                            .font(.system(size: 10.5).monospacedDigit())
                                            .foregroundStyle(active ? .white.opacity(0.85) : StudioPalette.textTertiary)
                                    }
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 5)
                                    .background(active ? StudioPalette.accent : Color.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 5))
                                    .contentShape(Rectangle())
                                    .onTapGesture {
                                        vm.setLayout(layout.name)
                                    }
                                }
                            }
                        }

                        if !ins.entityTypes.isEmpty {
                            infoSection("图元分布") {
                                let maxCount = max(1, ins.entityTypes.first?.count ?? 1)
                                ForEach(ins.entityTypes.prefix(10)) { et in
                                    VStack(alignment: .leading, spacing: 3) {
                                        HStack {
                                            Text(et.typeName)
                                                .font(.system(size: 11).monospaced())
                                                .foregroundStyle(StudioPalette.textSecondary)
                                            Spacer()
                                            Text("\(et.count)")
                                                .font(.system(size: 11).monospacedDigit())
                                                .foregroundStyle(StudioPalette.textPrimary)
                                        }
                                        GeometryReader { geo in
                                            ZStack(alignment: .leading) {
                                                Capsule().fill(Color.white.opacity(0.06))
                                                Capsule()
                                                    .fill(StudioPalette.accent.opacity(0.75))
                                                    .frame(width: max(4, geo.size.width * CGFloat(et.count) / CGFloat(maxCount)))
                                            }
                                        }
                                        .frame(height: 3.5)
                                    }
                                }
                            }
                        }

                        if !ins.degradedReasons.isEmpty {
                            infoSection("诊断提示") {
                                ForEach(ins.degradedReasons, id: \.self) { reason in
                                    HStack(spacing: 6) {
                                        Image(systemName: "exclamationmark.triangle.fill")
                                            .font(.system(size: 10.5))
                                            .foregroundStyle(.orange)
                                        Text(reason)
                                            .font(.system(size: 11))
                                            .foregroundStyle(StudioPalette.textSecondary)
                                    }
                                }
                            }
                        }
                    }
                    .padding(10)
                }
            } else {
                emptyInspectorState(
                    icon: "info.circle",
                    title: "暂无图纸信息",
                    subtitle: "打开图纸后查看版本、图元与布局"
                )
            }
        }
    }

    private func infoSection<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(StudioPalette.textTertiary)
                .padding(.horizontal, 2)
            VStack(alignment: .leading, spacing: 6) {
                content()
            }
            .padding(9)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(StudioPalette.elevatedSurface.opacity(0.6), in: RoundedRectangle(cornerRadius: 7))
        }
    }

    private func infoRow(_ label: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label)
                .font(.system(size: 11.5))
                .foregroundStyle(StudioPalette.textSecondary)
            Spacer(minLength: 8)
            Text(value)
                .font(.system(size: 11.5).monospacedDigit())
                .foregroundStyle(StudioPalette.textPrimary)
                .lineLimit(1)
                .truncationMode(.middle)
        }
    }

    private func emptyInspectorState(icon: String, title: String, subtitle: String) -> some View {
        VStack(spacing: 8) {
            Spacer()
            Image(systemName: icon)
                .font(.system(size: 22))
                .foregroundStyle(StudioPalette.textTertiary)
            Text(title)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(StudioPalette.textSecondary)
            Text(subtitle)
                .font(.system(size: 11))
                .foregroundStyle(StudioPalette.textTertiary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 20)
            Spacer()
        }
        .frame(maxWidth: .infinity)
    }
}

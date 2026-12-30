import AppKit
import SwiftUI

private enum ReviewListFilter: String, CaseIterable, Identifiable {
    case all = "all"
    case measurements = "measurements"
    case markups = "markups"
    case audit = "audit"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: return "全部"
        case .measurements: return "测量"
        case .markups: return "批注"
        case .audit: return "审图"
        }
    }
}

struct InspectorView: View {
    @Bindable var vm: WorkspaceViewModel
    @State private var hoveredLayer: String?
    @State private var hoveredReviewID: UUID?
    @State private var copiedTextID: String?
    @State private var copiedReviewID: UUID?
    @State private var reviewFilter: ReviewListFilter = .all

    private var filteredReviewItems: [ReviewItem] {
        switch reviewFilter {
        case .all:
            return Array(vm.reviewDoc.items.reversed())
        case .measurements:
            return Array(vm.reviewDoc.items.filter { $0.kind.isMeasurement }.reversed())
        case .markups:
            return Array(vm.reviewDoc.items.filter { !$0.kind.isMeasurement }.reversed())
        case .audit:
            return []
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            // 4-tab panel header: 图层 | 审阅 | 文本 | 信息
            HStack(spacing: 2) {
                ForEach(InspectorTab.allCases) { tab in
                    let active = vm.inspectorTab == tab
                    Button {
                        vm.inspectorTab = tab
                    } label: {
                        HStack(spacing: 3) {
                            Text(tab.title)
                                .font(.system(size: 11.5, weight: active ? .semibold : .regular))
                            if tab == .review && !vm.reviewDoc.items.isEmpty {
                                Text("\(vm.reviewDoc.items.count)")
                                    .font(.system(size: 9.5, weight: .semibold).monospacedDigit())
                                    .foregroundStyle(active ? StudioPalette.accent : StudioPalette.textTertiary)
                            }
                        }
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
                case .review:
                    reviewTab
                case .text:
                    textTab
                case .info:
                    infoTab
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            Rectangle().fill(StudioPalette.divider).frame(height: 1)

            // Bottom panel action bar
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
        .frame(width: 280)
        .background(StudioPalette.panelBackground)
    }

    // MARK: - Review & Measurement Tab

    private var reviewTab: some View {
        VStack(spacing: 0) {
            if vm.selectedFile == nil {
                emptyInspectorState(
                    icon: "ruler",
                    title: "暂无图纸",
                    subtitle: "打开图纸后可使用磁吸测量、批注审阅与自动审图"
                )
            } else {
                // Top quick action strip (Show/Hide, Undo, Redo, Clear, Auto Audit)
                HStack(spacing: 6) {
                    Button {
                        vm.showMarkups.toggle()
                    } label: {
                        Image(systemName: vm.showMarkups ? "eye" : "eye.slash")
                            .font(.system(size: 11.5))
                            .foregroundStyle(vm.showMarkups ? StudioPalette.accent : StudioPalette.textTertiary)
                            .frame(width: 24, height: 24)
                            .background(StudioPalette.elevatedSurface, in: RoundedRectangle(cornerRadius: 5))
                    }
                    .buttonStyle(.plain)
                    .help(vm.showMarkups ? "隐藏所有测量与批注" : "显示所有测量与批注")

                    Button {
                        vm.undoReview()
                    } label: {
                        Image(systemName: "arrow.uturn.backward")
                            .font(.system(size: 11))
                            .foregroundStyle(vm.canUndoReview ? StudioPalette.textPrimary : StudioPalette.textTertiary)
                            .frame(width: 24, height: 24)
                            .background(StudioPalette.elevatedSurface, in: RoundedRectangle(cornerRadius: 5))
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
                            .frame(width: 24, height: 24)
                            .background(StudioPalette.elevatedSurface, in: RoundedRectangle(cornerRadius: 5))
                    }
                    .buttonStyle(.plain)
                    .disabled(!vm.canRedoReview)
                    .help("重做 (⇧⌘Z)")

                    Button {
                        vm.clearAllReviewItems()
                    } label: {
                        Image(systemName: "trash")
                            .font(.system(size: 11))
                            .foregroundStyle(vm.reviewDoc.items.isEmpty ? StudioPalette.textTertiary : Color.red.opacity(0.85))
                            .frame(width: 24, height: 24)
                            .background(StudioPalette.elevatedSurface, in: RoundedRectangle(cornerRadius: 5))
                    }
                    .buttonStyle(.plain)
                    .disabled(vm.reviewDoc.items.isEmpty)
                    .help("清空本图所有测量与批注")

                    Spacer()

                    Button {
                        reviewFilter = .audit
                        vm.runAutoAudit()
                    } label: {
                        HStack(spacing: 4) {
                            if vm.isAuditing {
                                ProgressView().controlSize(.mini)
                            } else {
                                Image(systemName: "checkmark.shield")
                                    .font(.system(size: 11))
                            }
                            Text("自动审图")
                                .font(.system(size: 11, weight: .medium))
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 9)
                        .frame(height: 24)
                        .background(StudioPalette.accent, in: RoundedRectangle(cornerRadius: 5))
                    }
                    .buttonStyle(.plain)
                    .disabled(vm.isAuditing)
                    .help("扫描图纸中疑似被修改的假尺寸与锚点异常")
                }
                .padding(.horizontal, 8)
                .padding(.top, 8)
                .padding(.bottom, 6)

                // Unit & Scale Calibration Compact Card
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        Text("单位")
                            .font(.system(size: 11))
                            .foregroundStyle(StudioPalette.textSecondary)
                        HStack(spacing: 2) {
                            ForEach(MeasurementUnit.allCases) { u in
                                let active = vm.reviewDoc.unit == u
                                Button {
                                    vm.setMeasurementUnit(u)
                                } label: {
                                    Text(u.title)
                                        .font(.system(size: 10.5, weight: active ? .semibold : .regular).monospaced())
                                        .foregroundStyle(active ? .white : StudioPalette.textSecondary)
                                        .padding(.horizontal, 7)
                                        .frame(height: 20)
                                        .background(active ? StudioPalette.accent : Color.clear, in: RoundedRectangle(cornerRadius: 4))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(2)
                        .background(StudioPalette.panelBackground, in: RoundedRectangle(cornerRadius: 5))

                        Spacer()

                        Button {
                            vm.canvasTool = .calibrateScale
                        } label: {
                            HStack(spacing: 3) {
                                Image(systemName: "tuningfork")
                                    .font(.system(size: 10))
                                Text("校准")
                                    .font(.system(size: 10.5, weight: .medium))
                            }
                            .foregroundStyle(vm.canvasTool == .calibrateScale ? .white : StudioPalette.textPrimary)
                            .padding(.horizontal, 7)
                            .frame(height: 20)
                            .background(
                                vm.canvasTool == .calibrateScale ? StudioPalette.accent : StudioPalette.subtleFill,
                                in: RoundedRectangle(cornerRadius: 4)
                            )
                        }
                        .buttonStyle(.plain)
                        .help("量取一段已知标注的线段，输入实际长度即可自动换算比例")
                    }

                    HStack(spacing: 6) {
                        let isCalibrated = abs(vm.reviewDoc.calibrationFactor - 1.0) > 1e-4
                        Image(systemName: isCalibrated ? "checkmark.circle.fill" : "ruler")
                            .font(.system(size: 10))
                            .foregroundStyle(isCalibrated ? .green : StudioPalette.textTertiary)
                        Text(isCalibrated
                             ? (vm.reviewDoc.calibrationNote ?? String(format: "已校准 ×%.4f", vm.reviewDoc.calibrationFactor))
                             : "默认 1:1 比例（原始图元坐标）")
                            .font(.system(size: 10.5))
                            .foregroundStyle(StudioPalette.textSecondary)
                            .lineLimit(1)
                        Spacer()
                        if isCalibrated {
                            Button("重置") {
                                vm.resetScaleCalibration()
                            }
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(StudioPalette.accent)
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(8)
                .background(StudioPalette.elevatedSurface.opacity(0.6), in: RoundedRectangle(cornerRadius: 7))
                .padding(.horizontal, 8)
                .padding(.bottom, 6)

                // Sub-filter pills: 全部 | 测量 | 批注 | 审图
                HStack(spacing: 2) {
                    ForEach(ReviewListFilter.allCases) { f in
                        let active = reviewFilter == f
                        Button {
                            reviewFilter = f
                        } label: {
                            HStack(spacing: 3) {
                                Text(f.title)
                                    .font(.system(size: 10.5, weight: active ? .semibold : .regular))
                                let badgeCount: Int = {
                                    switch f {
                                    case .all: return vm.reviewDoc.items.count
                                    case .measurements: return vm.measurementItemCount
                                    case .markups: return vm.markupItemCount
                                    case .audit: return vm.auditFindings.count
                                    }
                                }()
                                if badgeCount > 0 {
                                    Text("\(badgeCount)")
                                        .font(.system(size: 9.5).monospacedDigit())
                                        .opacity(0.8)
                                }
                            }
                            .foregroundStyle(active ? StudioPalette.textPrimary : StudioPalette.textSecondary)
                            .frame(maxWidth: .infinity)
                            .frame(height: 22)
                            .background(active ? StudioPalette.elevatedSurface : Color.clear, in: RoundedRectangle(cornerRadius: 5))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(2)
                .background(StudioPalette.topBar, in: RoundedRectangle(cornerRadius: 6))
                .padding(.horizontal, 8)
                .padding(.bottom, 6)

                Rectangle().fill(StudioPalette.divider).frame(height: 1)

                // Content list
                if reviewFilter == .audit {
                    auditResultsList
                } else if filteredReviewItems.isEmpty {
                    emptyInspectorState(
                        icon: reviewFilter == .markups ? "pencil.tip.crop.circle" : "ruler",
                        title: reviewFilter == .markups ? "暂无审阅批注" : "暂无测量与批注",
                        subtitle: "点击左侧标尺 (M) 或批注笔 (R) 工具在图纸上直接测量或圈注，记录自动本地保存，不改动原 DWG"
                    )
                } else {
                    ScrollView {
                        LazyVStack(spacing: 6) {
                            ForEach(filteredReviewItems) { item in
                                reviewItemCard(item)
                            }
                        }
                        .padding(8)
                    }
                }
            }
        }
    }

    private func reviewItemCard(_ item: ReviewItem) -> some View {
        let isSelected = vm.selectedReviewItemID == item.id
        let isHovered = hoveredReviewID == item.id
        let summary = item.primarySummary(unit: vm.reviewDoc.unit, calibration: vm.reviewDoc.calibrationFactor)
        let detail = item.secondaryDetail(unit: vm.reviewDoc.unit, calibration: vm.reviewDoc.calibrationFactor)

        return VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .top, spacing: 6) {
                Circle()
                    .fill(Color(nsColor: NSColor.fromHex(item.colorHex)))
                    .frame(width: 7, height: 7)
                    .padding(.top, 4)

                Image(systemName: item.kind.systemImage)
                    .font(.system(size: 11))
                    .foregroundStyle(isSelected ? StudioPalette.accent : StudioPalette.textSecondary)
                    .frame(width: 14)
                    .padding(.top, 1)

                VStack(alignment: .leading, spacing: 2) {
                    Text(summary)
                        .font(.system(size: 12, weight: .semibold).monospacedDigit())
                        .foregroundStyle(item.isVisible ? StudioPalette.textPrimary : StudioPalette.textTertiary)
                        .lineLimit(2)

                    if let detail, !detail.isEmpty {
                        Text(detail)
                            .font(.system(size: 10.5).monospacedDigit())
                            .foregroundStyle(StudioPalette.textSecondary)
                            .lineLimit(2)
                    }
                }

                Spacer(minLength: 4)

                if vm.pageCount > 1 {
                    Text("P\(item.pageIndex + 1)")
                        .font(.system(size: 9.5, weight: .medium).monospacedDigit())
                        .foregroundStyle(StudioPalette.textTertiary)
                        .padding(.horizontal, 4)
                        .padding(.vertical, 1)
                        .background(StudioPalette.subtleFill, in: RoundedRectangle(cornerRadius: 3))
                }
            }

            HStack(spacing: 10) {
                Text(item.kind.title)
                    .font(.system(size: 10))
                    .foregroundStyle(StudioPalette.textTertiary)

                Spacer()

                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(summary, forType: .string)
                    copiedReviewID = item.id
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                        if copiedReviewID == item.id { copiedReviewID = nil }
                    }
                } label: {
                    Image(systemName: copiedReviewID == item.id ? "checkmark" : "doc.on.doc")
                        .font(.system(size: 10.5))
                        .foregroundStyle(copiedReviewID == item.id ? .green : StudioPalette.textSecondary)
                }
                .buttonStyle(.plain)
                .help("复制数值/文本")

                Button {
                    vm.beginEditingNote(for: item)
                } label: {
                    Image(systemName: "pencil")
                        .font(.system(size: 10.5))
                        .foregroundStyle(StudioPalette.textSecondary)
                }
                .buttonStyle(.plain)
                .help("编辑备注文字")

                Button {
                    vm.toggleReviewItemVisibility(id: item.id)
                } label: {
                    Image(systemName: item.isVisible ? "eye" : "eye.slash")
                        .font(.system(size: 10.5))
                        .foregroundStyle(item.isVisible ? StudioPalette.textSecondary : StudioPalette.textTertiary)
                }
                .buttonStyle(.plain)
                .help(item.isVisible ? "隐藏此项" : "显示此项")

                Button {
                    vm.deleteReviewItem(id: item.id)
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 10.5))
                        .foregroundStyle(Color.red.opacity(0.8))
                }
                .buttonStyle(.plain)
                .help("删除此项")
            }
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 7)
                .fill(isSelected ? StudioPalette.elevatedSurface : (isHovered ? StudioPalette.hoverSurface : StudioPalette.elevatedSurface.opacity(0.55)))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 7)
                .stroke(isSelected ? StudioPalette.accent : StudioPalette.divider, lineWidth: isSelected ? 1.2 : 0.8)
        )
        .contentShape(Rectangle())
        .onTapGesture {
            vm.selectReviewItem(item)
        }
        .onHover { hovering in
            hoveredReviewID = hovering ? item.id : nil
        }
    }

    private var auditResultsList: some View {
        Group {
            if vm.isAuditing {
                VStack(spacing: 10) {
                    Spacer()
                    ProgressView()
                    Text("正在执行机械图纸自动审图…")
                        .font(.system(size: 12))
                        .foregroundStyle(StudioPalette.textSecondary)
                    Spacer()
                }
                .frame(maxWidth: .infinity)
            } else if !vm.hasRunAudit {
                emptyInspectorState(
                    icon: "checkmark.shield",
                    title: "机械图纸一键自动审图",
                    subtitle: "点击上方“自动审图”按钮，自动排查假尺寸（手工改字与几何实测不符）及引线锚点偏离"
                )
            } else if vm.auditFindings.isEmpty {
                VStack(spacing: 8) {
                    Spacer()
                    Image(systemName: "checkmark.seal.fill")
                        .font(.system(size: 26))
                        .foregroundStyle(.green)
                    Text("未发现假尺寸或明显异常")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(StudioPalette.textPrimary)
                    Text("当前图纸的尺寸标注与实际几何长度校验一致。")
                        .font(.system(size: 11))
                        .foregroundStyle(StudioPalette.textSecondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 20)
                    Spacer()
                }
                .frame(maxWidth: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 6) {
                        ForEach(vm.auditFindings) { f in
                            let isCritical = (f.severity == "critical" || f.severity == "high" || f.severity == "error")
                            let isWarn = (f.severity == "warning")
                            HStack(alignment: .top, spacing: 8) {
                                Image(systemName: (isCritical || isWarn) ? "exclamationmark.triangle.fill" : "info.circle.fill")
                                    .font(.system(size: 12))
                                    .foregroundStyle(isCritical ? .red : (isWarn ? .orange : StudioPalette.accent))
                                    .padding(.top, 1)

                                VStack(alignment: .leading, spacing: 3) {
                                    Text(f.title)
                                        .font(.system(size: 11.5, weight: .semibold))
                                        .foregroundStyle(StudioPalette.textPrimary)
                                    Text(f.detail)
                                        .font(.system(size: 11))
                                        .foregroundStyle(StudioPalette.textSecondary)
                                        .textSelection(.enabled)
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(9)
                            .background(StudioPalette.elevatedSurface.opacity(0.65), in: RoundedRectangle(cornerRadius: 7))
                        }
                    }
                    .padding(8)
                }
            }
        }
    }

    // MARK: - Layers Tab

    private var layersTab: some View {
        VStack(spacing: 0) {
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
                        let isAll = vm.isolatedLayer == nil
                        HStack(spacing: 8) {
                            Image(systemName: isAll ? "eye.fill" : "eye")
                                .font(.system(size: 11))
                                .foregroundStyle(isAll ? StudioPalette.accent : StudioPalette.textSecondary)
                                .frame(width: 14)
                            Text("全部图层")
                                .font(.system(size: 12, weight: isAll ? .semibold : .regular))
                                .foregroundStyle(StudioPalette.textPrimary)
                            Spacer()
                            Text("\(ins.layers.count) 层")
                                .font(.system(size: 10.5).monospacedDigit())
                                .foregroundStyle(StudioPalette.textSecondary)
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
                                        .background(StudioPalette.subtleFill, in: RoundedRectangle(cornerRadius: 3))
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
                            infoRow("捕捉特征点", vm.isExtractingSnap ? "提取中…" : "\(vm.snapIndex.totalCount) 点")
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
                                    .background(active ? StudioPalette.accent : StudioPalette.subtleFill, in: RoundedRectangle(cornerRadius: 5))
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
                                                Capsule().fill(StudioPalette.subtleFill)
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

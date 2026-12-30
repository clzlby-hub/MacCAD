import AppKit
import SwiftUI

struct InspectorView: View {
    @Bindable var vm: WorkspaceViewModel

    var body: some View {
        VStack(spacing: 0) {
            Picker("检查器", selection: $vm.inspectorTab) {
                ForEach(InspectorTab.allCases) { tab in
                    Text(tab.title).tag(tab)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(10)

            Divider()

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
        }
        .inspectorColumnWidth(min: 240, ideal: 280, max: 360)
    }

    private var layersTab: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                TextField("筛选图层", text: $vm.layerSearchText)
                    .textFieldStyle(.plain)
                if !vm.layerSearchText.isEmpty {
                    Button {
                        vm.layerSearchText = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(8)
            .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 7))
            .padding(.horizontal, 10)
            .padding(.top, 10)
            .padding(.bottom, 6)

            if let isolated = vm.isolatedLayer {
                HStack {
                    Label("已隔离：\(isolated)", systemImage: "eye")
                        .font(.caption)
                        .lineLimit(1)
                    Spacer()
                    Button("显示全部") {
                        vm.toggleIsolatedLayer(nil)
                    }
                    .font(.caption)
                    .buttonStyle(.link)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(Color.accentColor.opacity(0.12))
            }

            if let ins = vm.inspection, !ins.layers.isEmpty {
                List {
                    HStack {
                        Image(systemName: vm.isolatedLayer == nil ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(vm.isolatedLayer == nil ? Color.accentColor : .secondary)
                        Text("全部图层")
                            .fontWeight(vm.isolatedLayer == nil ? .semibold : .regular)
                        Spacer()
                        Text("\(ins.layers.count) 层")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    .contentShape(Rectangle())
                    .onTapGesture {
                        if vm.isolatedLayer != nil {
                            vm.toggleIsolatedLayer(nil)
                        }
                    }

                    ForEach(vm.filteredLayers) { layer in
                        let isSelected = vm.isolatedLayer == layer.name
                        HStack {
                            Image(systemName: isSelected ? "eye.fill" : "square.3.layers.3d")
                                .foregroundStyle(isSelected ? Color.accentColor : .secondary)
                                .frame(width: 16)
                            Text(layer.name)
                                .lineLimit(1)
                                .truncationMode(.middle)
                                .fontWeight(isSelected ? .semibold : .regular)
                            Spacer()
                            Text("\(layer.entityCount)")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        .contentShape(Rectangle())
                        .onTapGesture {
                            vm.toggleIsolatedLayer(layer.name)
                        }
                        .help("点击单独隔离查看该图层，再次点击恢复全部")
                    }
                }
                .listStyle(.inset)
            } else {
                ContentUnavailableView("无图层数据", systemImage: "square.3.layers.3d")
            }
        }
    }

    private var textTab: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                TextField("搜索零件号/文字 (回车检索)", text: $vm.drawingTextQuery)
                    .textFieldStyle(.plain)
                    .onSubmit {
                        vm.runTextSearch()
                    }
                if vm.isSearchingText {
                    ProgressView()
                        .controlSize(.small)
                } else if !vm.drawingTextQuery.isEmpty {
                    Button {
                        vm.drawingTextQuery = ""
                        vm.queriedTexts = []
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(8)
            .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 7))
            .padding(10)

            if vm.displayedTexts.isEmpty {
                ContentUnavailableView("暂无匹配文本", systemImage: "text.magnifyingglass")
            } else {
                List(vm.displayedTexts) { item in
                    VStack(alignment: .leading, spacing: 3) {
                        Text(item.text)
                            .font(.callout)
                            .textSelection(.enabled)
                        HStack {
                            Text(item.layer)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text(String(format: "(%.0f, %.0f)", item.x, item.y))
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.tertiary)
                        }
                    }
                    .padding(.vertical, 2)
                    .contextMenu {
                        Button("复制文本") {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(item.text, forType: .string)
                        }
                    }
                }
                .listStyle(.inset)
            }
        }
    }

    private var infoTab: some View {
        Group {
            if let ins = vm.inspection, let file = vm.selectedFile {
                Form {
                    Section("文件") {
                        LabeledContent("文件名", value: file.name)
                        LabeledContent("格式版本", value: ins.versionCode)
                        LabeledContent("文件大小", value: ByteCountFormatter.string(fromByteCount: ins.fileSizeBytes, countStyle: .file))
                        LabeledContent("可见图元", value: "\(ins.visibleEntities)")
                        if ins.unknownEntities > 0 {
                            LabeledContent("代理/未知图元", value: "\(ins.unknownEntities)")
                        }
                        if let bbox = ins.bbox {
                            LabeledContent("图幅范围", value: String(format: "%.1f × %.1f", bbox.width, bbox.height))
                        }
                    }

                    if !ins.layouts.isEmpty {
                        Section("布局切换") {
                            Picker("当前布局", selection: Binding(
                                get: { vm.selectedLayout },
                                set: { vm.setLayout($0) }
                            )) {
                                Text("自动 (auto)").tag("auto")
                                Text("全部布局 (all)").tag("all")
                                ForEach(ins.layouts) { layout in
                                    Text("\(layout.name) (\(layout.entities))").tag(layout.name)
                                }
                            }
                        }
                    }

                    if !ins.entityTypes.isEmpty {
                        Section("图元统计") {
                            ForEach(ins.entityTypes.prefix(12)) { et in
                                LabeledContent(et.typeName, value: "\(et.count)")
                            }
                        }
                    }

                    if !ins.degradedReasons.isEmpty {
                        Section("诊断提示") {
                            ForEach(ins.degradedReasons, id: \.self) { reason in
                                Label(reason, systemImage: "exclamationmark.triangle")
                                    .font(.caption)
                                    .foregroundStyle(.orange)
                            }
                        }
                    }
                }
                .formStyle(.grouped)
            } else {
                ContentUnavailableView("未打开图纸", systemImage: "info.circle")
            }
        }
    }
}

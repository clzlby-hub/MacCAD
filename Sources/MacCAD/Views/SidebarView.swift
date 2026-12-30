import SwiftUI

struct SidebarView: View {
    @Bindable var vm: WorkspaceViewModel

    var body: some View {
        Group {
            if vm.files.isEmpty {
                ContentUnavailableView {
                    Label("暂无图纸", systemImage: "doc.text.magnifyingglass")
                } description: {
                    Text("拖入 .dwg / .dxf 文件或文件夹，或点击下方按钮打开。")
                } actions: {
                    VStack(spacing: 8) {
                        Button("打开图纸…") {
                            vm.openFilesPanel()
                        }
                        .buttonStyle(.borderedProminent)
                        Button("打开文件夹…") {
                            vm.openFolderPanel()
                        }
                    }
                }
            } else {
                List(selection: Binding(
                    get: { vm.selectedFileID },
                    set: { newID in
                        if let id = newID, let item = vm.files.first(where: { $0.id == id }) {
                            vm.selectFile(item)
                        }
                    }
                )) {
                    ForEach(vm.groupedFiles, id: \.folder) { group in
                        Section(header: Text(group.folder).lineLimit(1)) {
                            ForEach(group.items) { item in
                                HStack(spacing: 8) {
                                    Image(systemName: item.ext == "DWG" ? "doc.richtext" : "doc.plaintext")
                                        .foregroundStyle(.secondary)
                                        .frame(width: 16)
                                    Text(item.name)
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                    Spacer(minLength: 4)
                                    Text(item.ext)
                                        .font(.caption2.monospaced())
                                        .foregroundStyle(.secondary)
                                        .padding(.horizontal, 5)
                                        .padding(.vertical, 1)
                                        .background(.quaternary, in: Capsule())
                                }
                                .tag(item.id)
                                .contextMenu {
                                    Button("在访达中显示") {
                                        NSWorkspace.shared.activateFileViewerSelecting([item.url])
                                    }
                                }
                            }
                        }
                    }
                }
                .listStyle(.sidebar)
                .searchable(text: $vm.sidebarSearchText, placement: .sidebar, prompt: "筛选图纸名称")
            }
        }
        .navigationTitle(vm.rootFolderURL?.lastPathComponent ?? "图纸列表")
        .safeAreaInset(edge: .bottom) {
            HStack {
                Text("共 \(vm.filteredFiles.count) 份")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button {
                    vm.openFilesPanel()
                } label: {
                    Image(systemName: "doc.badge.plus")
                }
                .buttonStyle(.borderless)
                .help("打开图纸 (⌘O)")

                Button {
                    vm.openFolderPanel()
                } label: {
                    Image(systemName: "folder.badge.plus")
                }
                .buttonStyle(.borderless)
                .help("打开文件夹 (⇧⌘O)")
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(.bar)
        }
    }
}

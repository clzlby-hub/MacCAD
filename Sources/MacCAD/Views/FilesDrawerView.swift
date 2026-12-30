import AppKit
import SwiftUI

struct FilesDrawerView: View {
    @Bindable var vm: WorkspaceViewModel
    @State private var hoveredID: String?

    var body: some View {
        VStack(spacing: 0) {
            // Header
            HStack(spacing: 6) {
                Image(systemName: "folder.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(StudioPalette.accent)
                Text(vm.rootFolderURL?.lastPathComponent ?? "图纸文件")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(StudioPalette.textPrimary)
                    .lineLimit(1)
                Text("\(vm.filteredFolderFiles.count)")
                    .font(.system(size: 10.5).monospacedDigit())
                    .foregroundStyle(StudioPalette.textSecondary)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .background(StudioPalette.elevatedSurface, in: Capsule())

                Spacer(minLength: 4)

                if let root = vm.rootFolderURL {
                    let isPinned = vm.pinnedFolders.contains(where: { $0.path == root.standardizedFileURL.path })
                    Button {
                        if isPinned, let match = vm.pinnedFolders.first(where: { $0.path == root.standardizedFileURL.path }) {
                            vm.removePinnedFolder(match)
                        } else {
                            vm.addPinnedFolder(root)
                        }
                    } label: {
                        Image(systemName: isPinned ? "pin.fill" : "pin")
                            .font(.system(size: 11))
                            .foregroundStyle(isPinned ? StudioPalette.accent : StudioPalette.textSecondary)
                    }
                    .buttonStyle(.plain)
                    .help(isPinned ? "取消固定此文件夹" : "固定到起始页")
                }

                Button {
                    vm.isFilesDrawerVisible = false
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(StudioPalette.textSecondary)
                }
                .buttonStyle(.plain)
                .help("收起文件列表")
            }
            .padding(.horizontal, 10)
            .frame(height: 34)

            Rectangle().fill(StudioPalette.divider).frame(height: 1)

            // Dark inline filter box
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 11))
                    .foregroundStyle(StudioPalette.textTertiary)
                TextField("筛选图纸…", text: $vm.sidebarSearchText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
                    .foregroundStyle(StudioPalette.textPrimary)
                if !vm.sidebarSearchText.isEmpty {
                    Button {
                        vm.sidebarSearchText = ""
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

            // File list
            if vm.folderFiles.isEmpty {
                VStack(spacing: 10) {
                    Spacer()
                    Image(systemName: "folder.badge.plus")
                        .font(.system(size: 22))
                        .foregroundStyle(StudioPalette.textTertiary)
                    Text("未打开文件夹")
                        .font(.system(size: 12))
                        .foregroundStyle(StudioPalette.textSecondary)
                    Button("打开文件夹…") {
                        vm.openFolderPanel()
                    }
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 5)
                    .background(StudioPalette.accent, in: Capsule())
                    .buttonStyle(.plain)
                    Spacer()
                }
                .frame(maxWidth: .infinity)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        ForEach(vm.groupedFolderFiles, id: \.folder) { group in
                            Text(group.folder)
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundStyle(StudioPalette.textTertiary)
                                .lineLimit(1)
                                .padding(.horizontal, 10)
                                .padding(.top, 8)
                                .padding(.bottom, 3)

                            ForEach(group.items) { item in
                                let isActive = vm.activeTabID == item.id
                                HStack(spacing: 7) {
                                    Image(systemName: item.ext == "DWG" ? "doc.richtext" : "doc.plaintext")
                                        .font(.system(size: 11))
                                        .foregroundStyle(isActive ? .white : StudioPalette.textSecondary)
                                        .frame(width: 14)

                                    Text(item.name)
                                        .font(.system(size: 12, weight: isActive ? .medium : .regular))
                                        .foregroundStyle(isActive ? .white : StudioPalette.textPrimary)
                                        .lineLimit(1)
                                        .truncationMode(.middle)

                                    Spacer(minLength: 4)

                                    Text(item.ext)
                                        .font(.system(size: 9.5, weight: .medium).monospaced())
                                        .foregroundStyle(isActive ? .white.opacity(0.85) : StudioPalette.textTertiary)
                                }
                                .padding(.horizontal, 8)
                                .padding(.vertical, 5)
                                .background(
                                    RoundedRectangle(cornerRadius: 5)
                                        .fill(
                                            isActive
                                                ? StudioPalette.accent
                                                : (hoveredID == item.id ? StudioPalette.hoverSurface : Color.clear)
                                        )
                                )
                                .padding(.horizontal, 6)
                                .contentShape(Rectangle())
                                .onTapGesture {
                                    vm.selectFile(item)
                                }
                                .onHover { hovering in
                                    hoveredID = hovering ? item.id : nil
                                }
                                .contextMenu {
                                    Button("在访达中显示") {
                                        NSWorkspace.shared.activateFileViewerSelecting([item.url])
                                    }
                                }
                            }
                        }
                    }
                    .padding(.bottom, 10)
                }
            }

            Rectangle().fill(StudioPalette.divider).frame(height: 1)

            // Slim drawer footer
            HStack(spacing: 10) {
                Button {
                    vm.openFolderPanel()
                } label: {
                    Label("切换目录", systemImage: "folder")
                        .font(.system(size: 11))
                        .foregroundStyle(StudioPalette.textSecondary)
                }
                .buttonStyle(.plain)

                Spacer()

                Button {
                    vm.openFilesPanel()
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(StudioPalette.textSecondary)
                }
                .buttonStyle(.plain)
                .help("添加图纸文件 (⌘O)")
            }
            .padding(.horizontal, 10)
            .frame(height: 28)
        }
        .frame(width: 236)
        .background(StudioPalette.panelBackground)
    }
}

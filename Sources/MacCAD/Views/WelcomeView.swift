import SwiftUI
import UniformTypeIdentifiers

struct WelcomeView: View {
    @Bindable var vm: WorkspaceViewModel
    @State private var isDropTargeted = false
    @State private var isHelpPopoverPresented = false
    @State private var hoveredPinID: String?
    @State private var hoveredRecentID: String?

    private let primaryAccent = Color(red: 0.18, green: 0.47, blue: 0.95)

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            VStack(spacing: 0) {
                // Clean native macOS header bar (Louppe style)
                ZStack {
                    WindowDragArea()
                    Text("MacCAD")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.primary)
                        .allowsHitTesting(false)
                }
                .frame(height: 44)
                .frame(maxWidth: .infinity)

                Divider()

                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        // Primary action pills
                        VStack(spacing: 10) {
                            Button {
                                vm.openFolderPanel()
                            } label: {
                                HStack(spacing: 8) {
                                    Image(systemName: "folder")
                                        .font(.system(size: 15, weight: .medium))
                                    Text("打开文件夹…")
                                        .font(.system(size: 15, weight: .semibold))
                                }
                                .foregroundStyle(.white)
                                .frame(maxWidth: .infinity)
                                .frame(height: 40)
                                .background(
                                    LinearGradient(
                                        colors: [primaryAccent, primaryAccent.opacity(0.86)],
                                        startPoint: .top,
                                        endPoint: .bottom
                                    ),
                                    in: Capsule()
                                )
                            }
                            .buttonStyle(.plain)

                            Button {
                                vm.openFilesPanel()
                            } label: {
                                HStack(spacing: 8) {
                                    Image(systemName: "doc.richtext")
                                        .font(.system(size: 15, weight: .medium))
                                    Text("打开图纸 (.dwg / .dxf)…")
                                        .font(.system(size: 15, weight: .medium))
                                }
                                .foregroundStyle(primaryAccent)
                                .frame(maxWidth: .infinity)
                                .frame(height: 40)
                                .background(primaryAccent.opacity(0.10), in: Capsule())
                            }
                            .buttonStyle(.plain)

                            HStack(spacing: 6) {
                                Image(systemName: "arrow.down.doc")
                                    .font(.system(size: 12))
                                Text("或将 CAD 图纸 / 文件夹拖入此窗口")
                                    .font(.system(size: 12.5))
                            }
                            .foregroundStyle(.secondary)
                            .padding(.top, 4)
                        }
                        .padding(.top, 22)
                        .padding(.bottom, 18)

                        Divider()

                        // Pinned Folders section
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Text("固定的文件夹")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(.secondary)
                                Spacer()
                                Button {
                                    vm.pinFolderPanel()
                                } label: {
                                    HStack(spacing: 4) {
                                        Image(systemName: "pin")
                                            .font(.system(size: 11))
                                        Text("固定文件夹…")
                                            .font(.system(size: 12, weight: .medium))
                                    }
                                    .foregroundStyle(primaryAccent)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(primaryAccent.opacity(0.09), in: Capsule())
                                }
                                .buttonStyle(.plain)
                            }

                            if vm.pinnedFolders.isEmpty {
                                Text("选择“固定文件夹…”以添加常用图纸目录快捷方式。")
                                    .font(.system(size: 12.5))
                                    .foregroundStyle(.secondary)
                                    .padding(.vertical, 4)
                            } else {
                                VStack(spacing: 4) {
                                    ForEach(vm.pinnedFolders) { item in
                                        savedRow(
                                            item: item,
                                            icon: "folder.fill",
                                            iconColor: primaryAccent,
                                            isHovered: hoveredPinID == item.id,
                                            onTap: { vm.openSavedLocation(item) },
                                            onRemove: { vm.removePinnedFolder(item) }
                                        )
                                        .onHover { hovering in
                                            hoveredPinID = hovering ? item.id : nil
                                        }
                                    }
                                }
                            }
                        }
                        .padding(.vertical, 16)

                        Divider()

                        // Recent Items section
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Text("最近打开")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(.secondary)
                                Spacer()
                                if !vm.recentItems.isEmpty {
                                    Button("清除") {
                                        vm.clearRecentItems()
                                    }
                                    .font(.system(size: 12))
                                    .foregroundStyle(.secondary)
                                    .buttonStyle(.plain)
                                }
                            }

                            if vm.recentItems.isEmpty {
                                Text("暂无最近打开的图纸或文件夹。")
                                    .font(.system(size: 12.5))
                                    .foregroundStyle(.secondary)
                                    .padding(.vertical, 4)
                            } else {
                                VStack(spacing: 4) {
                                    ForEach(vm.recentItems) { item in
                                        savedRow(
                                            item: item,
                                            icon: item.isDirectory ? "clock" : "doc.text",
                                            iconColor: .secondary,
                                            isHovered: hoveredRecentID == item.id,
                                            onTap: { vm.openSavedLocation(item) },
                                            onRemove: nil
                                        )
                                        .onHover { hovering in
                                            hoveredRecentID = hovering ? item.id : nil
                                        }
                                    }
                                }
                            }
                        }
                        .padding(.top, 16)
                        .padding(.bottom, 36)
                    }
                    .padding(.horizontal, 28)
                }
            }

            // Bottom-right circular help / engine info button (Louppe style)
            Button {
                isHelpPopoverPresented.toggle()
            } label: {
                Image(systemName: "questionmark")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 28, height: 28)
                    .background(.quaternary.opacity(0.75), in: Circle())
            }
            .buttonStyle(.plain)
            .padding(16)
            .popover(isPresented: $isHelpPopoverPresented, arrowEdge: .top) {
                VStack(alignment: .leading, spacing: 10) {
                    Text("MacCAD · 原生离线 CAD 看图")
                        .font(.headline)
                    if let ver = vm.engineVersion {
                        Label("引擎就绪：\(ver)", systemImage: "checkmark.circle.fill")
                            .font(.caption.monospaced())
                            .foregroundStyle(.green)
                    } else {
                        Label("未检测到 maiyulao-cad 引擎", systemImage: "exclamationmark.triangle.fill")
                            .font(.caption)
                            .foregroundStyle(.orange)
                    }
                    Divider()
                    Text("支持离线浏览 AutoCAD .dwg / .dxf，自动分框裁切、图层隔离、文本检索与无损导出 PDF/PNG/SVG。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack {
                        Spacer()
                        SettingsLink {
                            Text("打开设置 (⌘,)")
                        }
                    }
                }
                .padding(14)
                .frame(width: 280)
            }

            if isDropTargeted {
                RoundedRectangle(cornerRadius: 12)
                    .stroke(primaryAccent, style: StrokeStyle(lineWidth: 2.5, dash: [7]))
                    .padding(8)
                    .allowsHitTesting(false)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .windowBackgroundColor))
        .ignoresSafeArea(.all, edges: .top)
        .onDrop(of: [UTType.fileURL], isTargeted: $isDropTargeted) { providers in
            handleDrop(providers)
        }
    }

    private func savedRow(
        item: SavedLocation,
        icon: String,
        iconColor: Color,
        isHovered: Bool,
        onTap: @escaping () -> Void,
        onRemove: (() -> Void)?
    ) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 16))
                .foregroundStyle(iconColor)
                .frame(width: 24)

            VStack(alignment: .leading, spacing: 1) {
                Text(item.name)
                    .font(.system(size: 13.5, weight: .medium))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Text(item.displayPath)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }

            Spacer(minLength: 6)

            if let onRemove, isHovered {
                Button {
                    onRemove()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("取消固定")
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(isHovered ? Color.primary.opacity(0.06) : Color.clear, in: RoundedRectangle(cornerRadius: 8))
        .contentShape(Rectangle())
        .onTapGesture {
            onTap()
        }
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

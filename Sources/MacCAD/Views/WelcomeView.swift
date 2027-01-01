import AppKit
import SwiftUI
import UniformTypeIdentifiers

private enum WelcomeListFilter: String, CaseIterable, Identifiable {
    case recent = "recent"
    case pinned = "pinned"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .recent: return "最近打开"
        case .pinned: return "固定目录"
        }
    }
}

struct WelcomeView: View {
    @Bindable var vm: WorkspaceViewModel
    @State private var filter: WelcomeListFilter = .recent
    @State private var searchText: String = ""
    @State private var hoveredID: String?
    @State private var isDropTargeted = false

    private var appVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.5.3"
    }

    private var displayedLocations: [SavedLocation] {
        let source = filter == .recent ? vm.recentItems : vm.pinnedFolders
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return source }
        return source.filter {
            $0.name.localizedCaseInsensitiveContains(q) ||
            $0.displayPath.localizedCaseInsensitiveContains(q)
        }
    }

    var body: some View {
        ZStack {
            HStack(spacing: 0) {
                // MARK: - Left Hero & Action Column (Xcode / Shapr3D Pro Launcher Pattern)
                leftHeroColumn
                    .frame(width: 296)
                    .background(StudioPalette.panelBackground)

                Rectangle()
                    .fill(StudioPalette.divider)
                    .frame(width: 1)

                // MARK: - Right Recents & Pinned Hub
                rightQuickAccessColumn
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(StudioPalette.canvasVoid)
            }

            if isDropTargeted {
                RoundedRectangle(cornerRadius: 12)
                    .stroke(StudioPalette.accent, style: StrokeStyle(lineWidth: 2.5, dash: [8]))
                    .padding(10)
                    .allowsHitTesting(false)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .ignoresSafeArea(.all, edges: .top)
        .onDrop(of: [UTType.fileURL], isTargeted: $isDropTargeted) { providers in
            handleDrop(providers)
        }
    }

    private var leftHeroColumn: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Draggable top header gutter for traffic lights
            WindowDragArea(allowDoubleClickZoom: false)
                .frame(height: 36)

            // Brand Identity
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 12) {
                    Image(nsImage: NSApp.applicationIconImage)
                        .resizable()
                        .interpolation(.high)
                        .frame(width: 54, height: 54)
                        .shadow(color: .black.opacity(0.35), radius: 8, y: 3)

                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text("MacCAD")
                                .font(.system(size: 20, weight: .bold))
                                .foregroundStyle(StudioPalette.textPrimary)
                            Text("v\(appVersion)")
                                .font(.system(size: 10.5, weight: .medium).monospacedDigit())
                                .foregroundStyle(StudioPalette.textSecondary)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(StudioPalette.elevatedSurface, in: Capsule())
                        }
                        Text("原生离线 CAD 矢量看图工作台")
                            .font(.system(size: 11.5))
                            .foregroundStyle(StudioPalette.textSecondary)
                    }
                }
            }
            .padding(.horizontal, 22)
            .padding(.top, 8)
            .padding(.bottom, 18)

            // Action Buttons (Pro macOS launcher cards with shortcut badges)
            VStack(spacing: 8) {
                launcherActionButton(
                    icon: "folder.fill",
                    title: "打开图纸文件夹…",
                    subtitle: "浏览整个项目目录并连续切图",
                    shortcut: "⇧⌘O",
                    prominent: true
                ) {
                    vm.openFolderPanel()
                }

                launcherActionButton(
                    icon: "doc.richtext",
                    title: "打开单个图纸…",
                    subtitle: "支持 .dwg / .dxf 矢量直开",
                    shortcut: "⌘O",
                    prominent: false
                ) {
                    vm.openFilesPanel()
                }

                launcherActionButton(
                    icon: "macwindow",
                    title: vm.openTabs.isEmpty ? "进入主工作区" : "返回主工作区",
                    subtitle: vm.openTabs.isEmpty ? "直接打开主程序界面，随时拖入图纸" : "回到已打开的 \(vm.openTabs.count) 份图纸",
                    shortcut: "⌘N",
                    prominent: false
                ) {
                    vm.enterStudioWorkspace()
                }

                launcherActionButton(
                    icon: "pin",
                    title: "固定常用目录…",
                    subtitle: "添加到右侧固定快捷入口",
                    shortcut: nil,
                    prominent: false
                ) {
                    vm.pinFolderPanel()
                    filter = .pinned
                }
            }
            .padding(.horizontal, 18)

            Spacer()

            Rectangle()
                .fill(StudioPalette.divider)
                .frame(height: 1)

            // Bottom Engine Status & Settings Row
            HStack(spacing: 8) {
                Circle()
                    .fill(vm.engineVersion != nil ? Color.green : Color.orange)
                    .frame(width: 7, height: 7)

                Text(vm.engineVersion != nil ? "引擎已就绪" : "未检测到引擎")
                    .font(.system(size: 11.5))
                    .foregroundStyle(StudioPalette.textSecondary)
                    .lineLimit(1)

                Spacer()

                SettingsLink {
                    HStack(spacing: 4) {
                        Image(systemName: "gearshape")
                            .font(.system(size: 11.5))
                        Text("设置")
                            .font(.system(size: 11.5, weight: .medium))
                    }
                    .foregroundStyle(StudioPalette.textSecondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(StudioPalette.subtleFill, in: RoundedRectangle(cornerRadius: 5))
                }
                .buttonStyle(.plain)
                .help("偏好设置 (⌘,)")
            }
            .padding(.horizontal, 16)
            .frame(height: 40)
        }
    }

    private func launcherActionButton(
        icon: String,
        title: String,
        subtitle: String,
        shortcut: String?,
        prominent: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 11) {
                Image(systemName: icon)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(prominent ? .white : StudioPalette.accent)
                    .frame(width: 28, height: 28)
                    .background(
                        prominent ? Color.white.opacity(0.18) : StudioPalette.accent.opacity(0.14),
                        in: RoundedRectangle(cornerRadius: 7)
                    )

                VStack(alignment: .leading, spacing: 1.5) {
                    Text(title)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(prominent ? .white : StudioPalette.textPrimary)
                    Text(subtitle)
                        .font(.system(size: 10.5))
                        .foregroundStyle(prominent ? .white.opacity(0.78) : StudioPalette.textSecondary)
                        .lineLimit(1)
                }

                Spacer(minLength: 4)

                if let shortcut {
                    Text(shortcut)
                        .font(.system(size: 10.5, weight: .medium).monospaced())
                        .foregroundStyle(prominent ? .white.opacity(0.85) : StudioPalette.textTertiary)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(
                            prominent ? Color.white.opacity(0.14) : StudioPalette.subtleFill,
                            in: RoundedRectangle(cornerRadius: 4)
                        )
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 10)
                    .fill(prominent ? StudioPalette.accent : StudioPalette.cardSurface)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .stroke(prominent ? Color.white.opacity(0.15) : StudioPalette.divider, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }

    private var rightQuickAccessColumn: some View {
        VStack(spacing: 0) {
            // Draggable top bar + Filter Segmented Tabs
            ZStack {
                WindowDragArea(allowDoubleClickZoom: false)
                HStack(spacing: 8) {
                    HStack(spacing: 2) {
                        ForEach(WelcomeListFilter.allCases) { tab in
                            let active = filter == tab
                            Button {
                                filter = tab
                            } label: {
                                HStack(spacing: 4) {
                                    Text(tab.title)
                                        .font(.system(size: 12, weight: active ? .semibold : .regular))
                                    let count = tab == .recent ? vm.recentItems.count : vm.pinnedFolders.count
                                    if count > 0 {
                                        Text("\(count)")
                                            .font(.system(size: 10).monospacedDigit())
                                            .opacity(0.75)
                                    }
                                }
                                .foregroundStyle(active ? StudioPalette.textPrimary : StudioPalette.textSecondary)
                                .padding(.horizontal, 10)
                                .frame(height: 24)
                                .background(active ? StudioPalette.elevatedSurface : Color.clear, in: RoundedRectangle(cornerRadius: 6))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(2)
                    .background(StudioPalette.panelBackground, in: RoundedRectangle(cornerRadius: 8))

                    Spacer()

                    if filter == .recent && !vm.recentItems.isEmpty {
                        Button("清除记录") {
                            vm.clearRecentItems()
                        }
                        .font(.system(size: 11.5))
                        .foregroundStyle(StudioPalette.textSecondary)
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 18)
            }
            .frame(height: 48)

            Rectangle()
                .fill(StudioPalette.divider)
                .frame(height: 1)

            // Search bar when list has items
            if (filter == .recent ? !vm.recentItems.isEmpty : !vm.pinnedFolders.isEmpty) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 11))
                        .foregroundStyle(StudioPalette.textTertiary)
                    TextField("快速筛选记录…", text: $searchText)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12))
                        .foregroundStyle(StudioPalette.textPrimary)
                    if !searchText.isEmpty {
                        Button {
                            searchText = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 11))
                                .foregroundStyle(StudioPalette.textSecondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(StudioPalette.panelBackground, in: RoundedRectangle(cornerRadius: 7))
                .overlay(RoundedRectangle(cornerRadius: 7).stroke(StudioPalette.divider, lineWidth: 1))
                .padding(.horizontal, 18)
                .padding(.top, 12)
                .padding(.bottom, 6)
            }

            // Content list or elegant blueprint dropzone
            if displayedLocations.isEmpty {
                VStack(spacing: 12) {
                    Spacer()
                    VStack(spacing: 10) {
                        Image(systemName: filter == .pinned ? "pin.slash" : "arrow.down.doc")
                            .font(.system(size: 26, weight: .light))
                            .foregroundStyle(StudioPalette.textTertiary)
                        Text(filter == .pinned ? "暂无固定目录" : "拖入 .dwg / .dxf 图纸或文件夹")
                            .font(.system(size: 13.5, weight: .medium))
                            .foregroundStyle(StudioPalette.textSecondary)
                        Text(filter == .pinned
                             ? "点击左侧“固定常用目录…”保存高频项目文件夹，下次一键直达"
                             : "支持多图框自动裁切、暗黑矢量渲染、抓手平移与图层隔离")
                            .font(.system(size: 11.5))
                            .foregroundStyle(StudioPalette.textTertiary)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: 270)
                    }
                    .padding(28)
                    .frame(maxWidth: .infinity)
                    .background(
                        RoundedRectangle(cornerRadius: 12)
                            .stroke(StudioPalette.divider, style: StrokeStyle(lineWidth: 1, dash: [6]))
                    )
                    .padding(.horizontal, 24)
                    Spacer()
                }
            } else {
                ScrollView {
                    LazyVStack(spacing: 6) {
                        ForEach(displayedLocations) { item in
                            locationCard(item)
                        }
                    }
                    .padding(.horizontal, 18)
                    .padding(.vertical, 10)
                }
            }
        }
    }

    private func locationCard(_ item: SavedLocation) -> some View {
        let isHovered = hoveredID == item.id
        let isPinned = vm.pinnedFolders.contains(where: { $0.path == item.path })

        return HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 8)
                    .fill(item.isDirectory ? StudioPalette.accent.opacity(0.14) : StudioPalette.elevatedSurface)
                    .frame(width: 36, height: 36)
                Image(systemName: item.isDirectory ? "folder.fill" : "doc.richtext")
                    .font(.system(size: 15))
                    .foregroundStyle(item.isDirectory ? StudioPalette.accent : StudioPalette.textSecondary)
            }

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(item.name)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(StudioPalette.textPrimary)
                        .lineLimit(1)
                        .truncationMode(.middle)

                    Text(item.ext)
                        .font(.system(size: 9.5, weight: .semibold).monospaced())
                        .foregroundStyle(StudioPalette.textSecondary)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(StudioPalette.subtleFill, in: Capsule())
                }

                Text(item.displayPath)
                    .font(.system(size: 11))
                    .foregroundStyle(StudioPalette.textTertiary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }

            Spacer(minLength: 6)

            if isHovered {
                HStack(spacing: 6) {
                    if item.isDirectory {
                        Button {
                            if isPinned {
                                vm.removePinnedFolder(item)
                            } else {
                                vm.addPinnedFolder(item.url)
                            }
                        } label: {
                            Image(systemName: isPinned ? "pin.slash" : "pin")
                                .font(.system(size: 11.5))
                                .foregroundStyle(StudioPalette.textSecondary)
                                .frame(width: 24, height: 24)
                                .background(StudioPalette.subtleFill, in: RoundedRectangle(cornerRadius: 5))
                        }
                        .buttonStyle(.plain)
                        .help(isPinned ? "取消固定" : "固定目录")
                    }

                    Image(systemName: "chevron.right")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(StudioPalette.textTertiary)
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(
            RoundedRectangle(cornerRadius: 9)
                .fill(isHovered ? StudioPalette.elevatedSurface : StudioPalette.panelBackground.opacity(0.75))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 9)
                .stroke(isHovered ? StudioPalette.accent.opacity(0.45) : StudioPalette.divider, lineWidth: 1)
        )
        .contentShape(Rectangle())
        .onTapGesture {
            vm.openSavedLocation(item)
        }
        .onHover { hovering in
            hoveredID = hovering ? item.id : nil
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

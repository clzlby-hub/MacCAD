import AppKit
import Foundation
import Observation
import PDFKit
import UniformTypeIdentifiers

@MainActor
@Observable
final class WorkspaceViewModel {
    // App Mode: Welcome dialog vs Pro Studio Workspace
    var isShowingWelcome: Bool = true

    // Unified App Appearance (applies across Welcome, Studio, AND Settings)
    var appAppearance: AppAppearance {
        didSet { UserDefaults.standard.set(appAppearance.rawValue, forKey: "MacCAD.appAppearance") }
    }

    // Active Canvas Interaction Tool (Pan/Hand by default!)
    var canvasTool: CanvasTool {
        didSet { UserDefaults.standard.set(canvasTool.rawValue, forKey: "MacCAD.defaultCanvasTool") }
    }

    // Saved locations for Welcome dialog (persisted)
    var pinnedFolders: [SavedLocation] = []
    var recentItems: [SavedLocation] = []

    // Opened workspace folder & multi-tab documents
    var rootFolderURL: URL?
    var folderFiles: [CADFileItem] = []
    var openTabs: [CADFileItem] = []
    var activeTabID: String?
    var sidebarSearchText: String = ""

    // Studio panels visibility
    var isFilesDrawerVisible: Bool = false
    var isInspectorVisible: Bool = true
    var inspectorTab: InspectorTab = .layers

    // Render controls (also saved as defaults)
    var theme: CADTheme {
        didSet { UserDefaults.standard.set(theme.rawValue, forKey: "MacCAD.defaultCADTheme") }
    }
    var splitFrames: Bool {
        didSet { UserDefaults.standard.set(splitFrames, forKey: "MacCAD.defaultSplitFrames") }
    }
    var showGrid: Bool {
        didSet { UserDefaults.standard.set(showGrid, forKey: "MacCAD.defaultShowGrid") }
    }
    var selectedLayout: String = "auto"
    var isolatedLayer: String? = nil

    // Inspector search
    var layerSearchText: String = ""
    var drawingTextQuery: String = ""
    var queriedTexts: [CADTextItem] = []
    var isSearchingText: Bool = false

    // Viewport state
    var pdfDocument: PDFDocument?
    var currentPDFURL: URL?
    var currentPageIndex: Int = 0
    var pageCount: Int = 0
    var zoomCommand: ZoomCommand?
    var zoomPercent: Int = 100

    // Metadata & Status
    var inspection: CADInspectionResult?
    var isLoading: Bool = false
    var statusMessage: String = "就绪"
    var errorMessage: String?
    var engineVersion: String?
    var resolvedEnginePath: String?

    // Preferences
    var customBinaryPath: String {
        didSet { UserDefaults.standard.set(customBinaryPath, forKey: "MacCAD.customBinaryPath") }
    }
    var shxFontsDir: String {
        didSet { UserDefaults.standard.set(shxFontsDir, forKey: "MacCAD.shxFontsDir") }
    }

    private var loadTask: Task<Void, Never>?
    private var queryTask: Task<Void, Never>?

    private let pinnedKey = "MacCAD.pinnedFolders.v1"
    private let recentKey = "MacCAD.recentItems.v1"

    init() {
        let ud = UserDefaults.standard
        self.appAppearance = AppAppearance(rawValue: ud.string(forKey: "MacCAD.appAppearance") ?? "") ?? .dark
        self.canvasTool = CanvasTool(rawValue: ud.string(forKey: "MacCAD.defaultCanvasTool") ?? "") ?? .pan
        self.theme = CADTheme(rawValue: ud.string(forKey: "MacCAD.defaultCADTheme") ?? "") ?? .dark
        self.splitFrames = ud.object(forKey: "MacCAD.defaultSplitFrames") as? Bool ?? true
        self.showGrid = ud.object(forKey: "MacCAD.defaultShowGrid") as? Bool ?? false
        self.customBinaryPath = ud.string(forKey: "MacCAD.customBinaryPath") ?? ""
        self.shxFontsDir = ud.string(forKey: "MacCAD.shxFontsDir") ?? ""
        loadSavedLocations()
        Task {
            await refreshEngineInfo()
        }
    }

    var selectedFile: CADFileItem? {
        guard let id = activeTabID else { return nil }
        return openTabs.first(where: { $0.id == id }) ?? folderFiles.first(where: { $0.id == id })
    }

    var filteredFolderFiles: [CADFileItem] {
        let q = sidebarSearchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return folderFiles }
        return folderFiles.filter {
            $0.name.localizedCaseInsensitiveContains(q) ||
            $0.relativeFolder.localizedCaseInsensitiveContains(q)
        }
    }

    var groupedFolderFiles: [(folder: String, items: [CADFileItem])] {
        let dict = Dictionary(grouping: filteredFolderFiles, by: { $0.relativeFolder })
        return dict.keys.sorted { $0.localizedStandardCompare($1) == .orderedAscending }.map { key in
            let sortedItems = (dict[key] ?? []).sorted {
                $0.name.localizedStandardCompare($1.name) == .orderedAscending
            }
            return (folder: key, items: sortedItems)
        }
    }

    var filteredLayers: [CADLayerInfo] {
        guard let layers = inspection?.layers else { return [] }
        let q = layerSearchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return layers }
        return layers.filter { $0.name.localizedCaseInsensitiveContains(q) }
    }

    var displayedTexts: [CADTextItem] {
        let q = drawingTextQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        if q.isEmpty {
            return inspection?.texts ?? []
        }
        if !queriedTexts.isEmpty {
            return queriedTexts
        }
        return (inspection?.texts ?? []).filter {
            $0.text.localizedCaseInsensitiveContains(q) || $0.layer.localizedCaseInsensitiveContains(q)
        }
    }

    func refreshEngineInfo() async {
        resolvedEnginePath = CADEngine.shared.resolveBinaryPath(customPath: customBinaryPath)
        engineVersion = await CADEngine.shared.engineVersion(customPath: customBinaryPath)
    }

    // MARK: - Welcome & Saved Locations

    func showWelcomeDialog() {
        isShowingWelcome = true
    }

    func pinFolderPanel() {
        let panel = NSOpenPanel()
        panel.title = "固定常用图纸目录"
        panel.prompt = "固定"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let folder = panel.url {
            addPinnedFolder(folder)
        }
    }

    func addPinnedFolder(_ folderURL: URL) {
        let std = folderURL.standardizedFileURL.path
        guard !pinnedFolders.contains(where: { $0.path == std }) else { return }
        pinnedFolders.insert(SavedLocation(path: std, isDirectory: true, lastOpenedAt: Date()), at: 0)
        persistSavedLocations()
    }

    func removePinnedFolder(_ item: SavedLocation) {
        pinnedFolders.removeAll { $0.path == item.path }
        persistSavedLocations()
    }

    func clearRecentItems() {
        recentItems.removeAll()
        persistSavedLocations()
    }

    func openSavedLocation(_ item: SavedLocation) {
        let url = item.url
        guard FileManager.default.fileExists(atPath: url.path) else {
            recentItems.removeAll { $0.path == item.path }
            persistSavedLocations()
            errorMessage = "找不到路径：\(item.displayPath)"
            return
        }
        if item.isDirectory {
            openFolder(url)
        } else {
            openURLs([url])
        }
    }

    private func recordRecent(_ url: URL, isDirectory: Bool) {
        let std = url.standardizedFileURL.path
        recentItems.removeAll { $0.path == std }
        recentItems.insert(SavedLocation(path: std, isDirectory: isDirectory, lastOpenedAt: Date()), at: 0)
        if recentItems.count > 16 {
            recentItems = Array(recentItems.prefix(16))
        }
        persistSavedLocations()
    }

    private func loadSavedLocations() {
        let fm = FileManager.default
        if let data = UserDefaults.standard.data(forKey: pinnedKey),
           let decoded = try? JSONDecoder().decode([SavedLocation].self, from: data) {
            pinnedFolders = decoded.filter { fm.fileExists(atPath: $0.path) }
        }
        if let data = UserDefaults.standard.data(forKey: recentKey),
           let decoded = try? JSONDecoder().decode([SavedLocation].self, from: data) {
            recentItems = decoded.filter { fm.fileExists(atPath: $0.path) }
        }
    }

    private func persistSavedLocations() {
        if let data = try? JSONEncoder().encode(pinnedFolders) {
            UserDefaults.standard.set(data, forKey: pinnedKey)
        }
        if let data = try? JSONEncoder().encode(recentItems) {
            UserDefaults.standard.set(data, forKey: recentKey)
        }
    }

    // MARK: - Open Files & Folders

    func openFilesPanel() {
        let panel = NSOpenPanel()
        panel.title = "打开 CAD 图纸"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        panel.allowedContentTypes = [
            UTType(filenameExtension: "dwg") ?? .data,
            UTType(filenameExtension: "dxf") ?? .data,
        ]
        if panel.runModal() == .OK, !panel.urls.isEmpty {
            openURLs(panel.urls)
        }
    }

    func openFolderPanel() {
        let panel = NSOpenPanel()
        panel.title = "打开图纸文件夹"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let folder = panel.url {
            openFolder(folder)
        }
    }

    func openURLs(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        if urls.count == 1, isDirectory(urls[0]) {
            openFolder(urls[0])
            return
        }

        var collected: [CADFileItem] = []
        for url in urls {
            if isDirectory(url) {
                collected.append(contentsOf: scanCADFiles(in: url))
                recordRecent(url, isDirectory: true)
            } else if isSupportedCADFile(url) {
                collected.append(CADFileItem(url: url))
                recordRecent(url, isDirectory: false)
            }
        }
        guard !collected.isEmpty else { return }

        isShowingWelcome = false
        for item in collected {
            if !openTabs.contains(where: { $0.id == item.id }) {
                openTabs.append(item)
            }
        }
        if let first = collected.first {
            selectFile(first)
        }
    }

    func openFolder(_ folderURL: URL) {
        let found = scanCADFiles(in: folderURL)
        rootFolderURL = folderURL
        folderFiles = found
        recordRecent(folderURL, isDirectory: true)
        isShowingWelcome = false
        isFilesDrawerVisible = true

        if let first = found.first {
            if !openTabs.contains(where: { $0.id == first.id }) {
                openTabs.append(first)
            }
            selectFile(first)
        } else {
            activeTabID = nil
            pdfDocument = nil
            inspection = nil
            errorMessage = "所选文件夹中未找到 .dwg 或 .dxf 图纸文件。"
            statusMessage = "文件夹为空"
        }
    }

    func selectFile(_ item: CADFileItem) {
        if !openTabs.contains(where: { $0.id == item.id }) {
            openTabs.append(item)
        }
        let changed = activeTabID != item.id
        activeTabID = item.id
        isShowingWelcome = false

        if changed {
            selectedLayout = "auto"
            isolatedLayer = nil
            drawingTextQuery = ""
            queriedTexts = []
            currentPageIndex = 0
        }
        reloadCurrentDrawing(includeInspect: true)
    }

    func closeTab(_ item: CADFileItem) {
        guard let idx = openTabs.firstIndex(where: { $0.id == item.id }) else { return }
        let wasActive = (activeTabID == item.id)
        openTabs.remove(at: idx)

        if openTabs.isEmpty {
            activeTabID = nil
            pdfDocument = nil
            currentPDFURL = nil
            inspection = nil
            pageCount = 0
            statusMessage = "就绪"
            if folderFiles.isEmpty {
                isShowingWelcome = true
            }
            return
        }

        if wasActive {
            let nextIdx = min(idx, openTabs.count - 1)
            selectFile(openTabs[nextIdx])
        }
    }

    // MARK: - View & Render Controls

    func setTheme(_ newTheme: CADTheme) {
        guard theme != newTheme else { return }
        theme = newTheme
        reloadCurrentDrawing(includeInspect: false)
    }

    func cycleTheme() {
        setTheme(theme.next)
    }

    func setSplitFrames(_ enabled: Bool) {
        guard splitFrames != enabled else { return }
        splitFrames = enabled
        reloadCurrentDrawing(includeInspect: false)
    }

    func setShowGrid(_ enabled: Bool) {
        guard showGrid != enabled else { return }
        showGrid = enabled
        reloadCurrentDrawing(includeInspect: false)
    }

    func setLayout(_ layoutName: String) {
        guard selectedLayout != layoutName else { return }
        selectedLayout = layoutName
        isolatedLayer = nil
        reloadCurrentDrawing(includeInspect: true)
    }

    func toggleIsolatedLayer(_ layerName: String?) {
        if isolatedLayer == layerName {
            isolatedLayer = nil
        } else {
            isolatedLayer = layerName
        }
        reloadCurrentDrawing(includeInspect: false)
    }

    func openInspectorTab(_ tab: InspectorTab) {
        if isInspectorVisible && inspectorTab == tab {
            isInspectorVisible = false
        } else {
            inspectorTab = tab
            isInspectorVisible = true
        }
    }

    func runTextSearch() {
        queryTask?.cancel()
        guard let file = selectedFile else { return }
        let pattern = drawingTextQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !pattern.isEmpty else {
            queriedTexts = []
            isSearchingText = false
            return
        }
        isSearchingText = true
        let layout = selectedLayout
        let binPath = customBinaryPath
        let shx = shxFontsDir
        queryTask = Task {
            do {
                let hits = try await CADEngine.shared.queryTexts(
                    fileURL: file.url,
                    pattern: pattern,
                    layout: layout,
                    customBinaryPath: binPath,
                    shxDir: shx
                )
                guard !Task.isCancelled else { return }
                queriedTexts = hits
            } catch {
                guard !Task.isCancelled else { return }
                queriedTexts = []
            }
            isSearchingText = false
        }
    }

    func triggerZoom(_ action: ZoomAction) {
        zoomCommand = ZoomCommand(action: action)
    }

    func reloadCurrentDrawing(includeInspect: Bool) {
        loadTask?.cancel()
        guard let file = selectedFile else { return }

        isLoading = true
        errorMessage = nil
        statusMessage = "正在解析并渲染 \(file.name)…"

        let currentTheme = theme
        let useSplit = splitFrames
        let layout = selectedLayout
        let layer = isolatedLayer
        let grid = showGrid
        let binPath = customBinaryPath
        let shx = shxFontsDir

        loadTask = Task {
            do {
                async let renderTask = CADEngine.shared.renderToPDF(
                    fileURL: file.url,
                    theme: currentTheme,
                    splitFrames: useSplit,
                    layout: layout,
                    layer: layer,
                    showGrid: grid,
                    customBinaryPath: binPath,
                    shxDir: shx
                )

                if includeInspect {
                    async let inspectTask = CADEngine.shared.inspect(
                        fileURL: file.url,
                        layout: layout == "all" ? nil : layout,
                        customBinaryPath: binPath,
                        shxDir: shx
                    )
                    let (rendered, inspected) = try await (renderTask, inspectTask)
                    guard !Task.isCancelled else { return }
                    applyRenderedPDF(rendered)
                    inspection = inspected
                } else {
                    let rendered = try await renderTask
                    guard !Task.isCancelled else { return }
                    applyRenderedPDF(rendered)
                }

                isLoading = false
                if let layer {
                    statusMessage = "隔离图层：\(layer)"
                } else if let ins = inspection {
                    if let bb = ins.bbox {
                        statusMessage = "\(ins.versionCode) · \(ins.visibleEntities) 图元 · \(Int(bb.width)) × \(Int(bb.height))"
                    } else {
                        statusMessage = "\(ins.versionCode) · \(ins.visibleEntities) 图元"
                    }
                } else {
                    statusMessage = "就绪"
                }
            } catch {
                guard !Task.isCancelled else { return }
                isLoading = false
                errorMessage = error.localizedDescription
                statusMessage = "渲染失败"
            }
        }
    }

    private func applyRenderedPDF(_ output: CADRenderOutput) {
        if let doc = PDFDocument(url: output.pdfURL) {
            pdfDocument = doc
            currentPDFURL = output.pdfURL
            pageCount = doc.pageCount
            if currentPageIndex >= doc.pageCount {
                currentPageIndex = 0
            }
        } else {
            errorMessage = "无法载入渲染后的矢量 PDF 文档。"
        }
    }

    // MARK: - Export & Finder

    func exportCurrent(format: CADExportFormat) {
        guard let file = selectedFile else { return }
        let panel = NSSavePanel()
        panel.title = "导出 \(format.title)"
        let baseName = file.url.deletingPathExtension().lastPathComponent
        panel.nameFieldStringValue = "\(baseName).\(format.rawValue)"
        panel.allowedContentTypes = [UTType(filenameExtension: format.rawValue) ?? .data]

        guard panel.runModal() == .OK, let dest = panel.url else { return }

        statusMessage = "正在导出 \(dest.lastPathComponent)…"
        let currentTheme = theme
        let useSplit = splitFrames
        let layout = selectedLayout
        let layer = isolatedLayer
        let grid = showGrid
        let binPath = customBinaryPath
        let shx = shxFontsDir

        Task {
            do {
                try await CADEngine.shared.exportDrawing(
                    fileURL: file.url,
                    destinationURL: dest,
                    format: format,
                    theme: currentTheme,
                    splitFrames: useSplit,
                    layout: layout,
                    layer: layer,
                    showGrid: grid,
                    customBinaryPath: binPath,
                    shxDir: shx
                )
                statusMessage = "已导出：\(dest.lastPathComponent)"
                NSWorkspace.shared.activateFileViewerSelecting([dest])
            } catch {
                errorMessage = error.localizedDescription
                statusMessage = "导出失败"
            }
        }
    }

    func openCurrentPDFInPreview() {
        guard let pdfURL = currentPDFURL else { return }
        NSWorkspace.shared.open(pdfURL)
    }

    func revealSelectedInFinder() {
        guard let file = selectedFile else { return }
        NSWorkspace.shared.activateFileViewerSelecting([file.url])
    }

    private func isDirectory(_ url: URL) -> Bool {
        var isDir: ObjCBool = false
        return FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) && isDir.boolValue
    }

    private func isSupportedCADFile(_ url: URL) -> Bool {
        let ext = url.pathExtension.lowercased()
        return ext == "dwg" || ext == "dxf"
    }

    private func scanCADFiles(in folderURL: URL) -> [CADFileItem] {
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(
            at: folderURL,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }

        var items: [CADFileItem] = []
        for case let fileURL as URL in enumerator {
            if isSupportedCADFile(fileURL) {
                items.append(CADFileItem(url: fileURL, baseFolder: folderURL))
            }
        }
        return items.sorted {
            if $0.relativeFolder != $1.relativeFolder {
                return $0.relativeFolder.localizedStandardCompare($1.relativeFolder) == .orderedAscending
            }
            return $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
    }
}

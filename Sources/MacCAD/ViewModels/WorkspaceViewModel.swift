import AppKit
import Foundation
import Observation
import PDFKit
import UniformTypeIdentifiers

@MainActor
@Observable
final class WorkspaceViewModel {
    // Workspace files
    var rootFolderURL: URL?
    var files: [CADFileItem] = []
    var selectedFileID: String?
    var sidebarSearchText: String = ""

    // Render controls
    var theme: CADTheme = .dark
    var splitFrames: Bool = true
    var showGrid: Bool = false
    var selectedLayout: String = "auto"
    var isolatedLayer: String? = nil

    // Inspector state
    var isInspectorPresented: Bool = true
    var inspectorTab: InspectorTab = .layers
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

    // Metadata & Status
    var inspection: CADInspectionResult?
    var isLoading: Bool = false
    var statusMessage: String = "就绪"
    var errorMessage: String?
    var engineVersion: String?

    // Preferences (persisted via UserDefaults)
    var customBinaryPath: String {
        didSet { UserDefaults.standard.set(customBinaryPath, forKey: "MacCAD.customBinaryPath") }
    }
    var shxFontsDir: String {
        didSet { UserDefaults.standard.set(shxFontsDir, forKey: "MacCAD.shxFontsDir") }
    }

    private var loadTask: Task<Void, Never>?
    private var queryTask: Task<Void, Never>?

    init() {
        self.customBinaryPath = UserDefaults.standard.string(forKey: "MacCAD.customBinaryPath") ?? ""
        self.shxFontsDir = UserDefaults.standard.string(forKey: "MacCAD.shxFontsDir") ?? ""
        Task {
            await refreshEngineInfo()
        }
    }

    var selectedFile: CADFileItem? {
        guard let id = selectedFileID else { return nil }
        return files.first(where: { $0.id == id })
    }

    var filteredFiles: [CADFileItem] {
        let q = sidebarSearchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return files }
        return files.filter {
            $0.name.localizedCaseInsensitiveContains(q) ||
            $0.relativeFolder.localizedCaseInsensitiveContains(q)
        }
    }

    var groupedFiles: [(folder: String, items: [CADFileItem])] {
        let dict = Dictionary(grouping: filteredFiles, by: { $0.relativeFolder })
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
        engineVersion = await CADEngine.shared.engineVersion(customPath: customBinaryPath)
    }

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
            } else if isSupportedCADFile(url) {
                collected.append(CADFileItem(url: url))
            }
        }
        guard !collected.isEmpty else { return }

        var existingSet = Set(files.map(\.id))
        for item in collected where !existingSet.contains(item.id) {
            files.append(item)
            existingSet.insert(item.id)
        }
        if let first = collected.first {
            selectFile(first)
        }
    }

    func openFolder(_ folderURL: URL) {
        let found = scanCADFiles(in: folderURL)
        rootFolderURL = folderURL
        files = found
        if let first = found.first {
            selectFile(first)
        } else {
            selectedFileID = nil
            pdfDocument = nil
            inspection = nil
            errorMessage = "所选文件夹中未找到 .dwg 或 .dxf 图纸文件。"
        }
    }

    func selectFile(_ item: CADFileItem) {
        let changed = selectedFileID != item.id
        selectedFileID = item.id
        if changed {
            selectedLayout = "auto"
            isolatedLayer = nil
            drawingTextQuery = ""
            queriedTexts = []
            currentPageIndex = 0
        }
        reloadCurrentDrawing(includeInspect: true)
    }

    func setTheme(_ newTheme: CADTheme) {
        guard theme != newTheme else { return }
        theme = newTheme
        reloadCurrentDrawing(includeInspect: false)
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
                    statusMessage = "已隔离图层：\(layer)"
                } else if let ins = inspection {
                    statusMessage = "\(ins.versionCode) · \(ins.visibleEntities) 图元 · \(pageCount) 页"
                } else {
                    statusMessage = "渲染完成"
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

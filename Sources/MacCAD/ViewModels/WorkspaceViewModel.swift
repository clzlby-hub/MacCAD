import AppKit
import Foundation
import Observation
import PDFKit
import UniformTypeIdentifiers

struct PendingTextMarkup: Identifiable {
    let id = UUID()
    let pageIndex: Int
    let point: CADPoint
}

struct PendingCalibration: Identifiable {
    let id = UUID()
    let pageIndex: Int
    let p0: CADPoint
    let p1: CADPoint
    let rawDistance: Double
}

struct PendingNoteEdit: Identifiable {
    let id: UUID
    let title: String
    let initialNote: String
}

@MainActor
@Observable
final class CanvasHUDState {
    var zoomPercent: Int = 100
    var cursorHintText: String? = nil
}

@MainActor
@Observable
final class WorkspaceViewModel {
    // App Mode: Welcome dialog vs Pro Studio Workspace
    var isShowingWelcome: Bool = true

    // Startup behavior preference: Welcome launcher vs Direct Studio Workspace
    var launchDirectlyToWorkspace: Bool {
        didSet { UserDefaults.standard.set(launchDirectlyToWorkspace, forKey: "MacCAD.launchDirectlyToWorkspace") }
    }

    // Unified App Appearance (applies across Welcome, Studio, AND Settings)
    var appAppearance: AppAppearance {
        didSet { UserDefaults.standard.set(appAppearance.rawValue, forKey: "MacCAD.appAppearance") }
    }

    // Default startup browsing tool (Pan or Select only)
    var defaultCanvasTool: CanvasTool {
        didSet {
            let safe: CanvasTool = (defaultCanvasTool == .select) ? .select : .pan
            UserDefaults.standard.set(safe.rawValue, forKey: "MacCAD.defaultCanvasTool")
        }
    }

    // Active Canvas Interaction Tool (Pan/Hand by default)
    var canvasTool: CanvasTool = .pan {
        didSet {
            if canvasTool.isMeasureTool {
                lastMeasureTool = canvasTool
            } else if canvasTool.isMarkupTool {
                lastMarkupTool = canvasTool
            } else if canvasTool != .zoomBox {
                hud.cursorHintText = nil
            }
        }
    }
    var lastMeasureTool: CanvasTool = .measureDistance
    var lastMarkupTool: CanvasTool = .markupArrow

    // High-frequency HUD state isolated so 120Hz mouse moves & pinch zoom never re-render the workspace
    let hud = CanvasHUDState()
    let viewportBridge = CanvasViewportBridge()

    // Export & Share sheet state (aligned with DraftCAD iOS/iPadOS)
    var isExportSheetPresented: Bool = false
    var exportConfig: ExportConfiguration = ExportConfiguration()
    var capturedCurrentViewCrop: ExportCropSelection? = nil
    var customExportCrop: ExportCropSelection? = nil
    var exportPreviewImage: NSImage? = nil
    var isRenderingExportPreview: Bool = false
    var isExportWorking: Bool = false
    var detectedMultiFrameCount: Int = 1
    var isDetectingFrames: Bool = false
    var exportPreviewFrameIndex: Int = 0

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
    var pageMappings: [CADPageMapping] = []
    var zoomCommand: ZoomCommand?

    // Magnetic Snap state
    var snapIndex: CADSnapIndex = CADSnapIndex(points: [])
    var snapEnabled: Bool {
        didSet { UserDefaults.standard.set(snapEnabled, forKey: "MacCAD.snapEnabled") }
    }
    var isExtractingSnap: Bool = false

    // Review & Measurement state (persisted per drawing in Application Support)
    var reviewDoc: DrawingReviewDocument = DrawingReviewDocument(filePath: "")
    var reviewRevision: Int = 0
    var showMarkups: Bool = true
    var selectedReviewItemID: UUID? = nil
    var activeMarkupColor: MarkupColorPreset = .red
    var activeLineWidth: Double = 2.2
    var auditFindings: [CADAuditFinding] = []
    var isAuditing: Bool = false
    var hasRunAudit: Bool = false

    // Interactive sheets
    var pendingTextMarkup: PendingTextMarkup? = nil
    var pendingCalibration: PendingCalibration? = nil
    var pendingNoteEdit: PendingNoteEdit? = nil

    // Undo / Redo for review items
    private var undoStack: [[ReviewItem]] = []
    private var redoStack: [[ReviewItem]] = []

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
    private var snapTask: Task<Void, Never>?
    private var auditTask: Task<Void, Never>?
    private var exportPreviewTask: Task<Void, Never>?
    private var exportRenderCache: [String: CADRenderOutput] = [:]

    private let pinnedKey = "MacCAD.pinnedFolders.v1"
    private let recentKey = "MacCAD.recentItems.v1"

    init() {
        let ud = UserDefaults.standard
        let directWorkspace = ud.object(forKey: "MacCAD.launchDirectlyToWorkspace") as? Bool ?? false
        self.launchDirectlyToWorkspace = directWorkspace
        self.isShowingWelcome = !directWorkspace
        self.appAppearance = AppAppearance(rawValue: ud.string(forKey: "MacCAD.appAppearance") ?? "") ?? .dark
        let savedDefaultTool = CanvasTool(rawValue: ud.string(forKey: "MacCAD.defaultCanvasTool") ?? "") ?? .pan
        let safeDefault: CanvasTool = (savedDefaultTool == .select) ? .select : .pan
        self.defaultCanvasTool = safeDefault
        self.canvasTool = safeDefault
        self.theme = CADTheme(rawValue: ud.string(forKey: "MacCAD.defaultCADTheme") ?? "") ?? .dark
        self.splitFrames = ud.object(forKey: "MacCAD.defaultSplitFrames") as? Bool ?? true
        self.showGrid = ud.object(forKey: "MacCAD.defaultShowGrid") as? Bool ?? false
        self.snapEnabled = ud.object(forKey: "MacCAD.snapEnabled") as? Bool ?? true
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

    var canUndoReview: Bool { !undoStack.isEmpty }
    var canRedoReview: Bool { !redoStack.isEmpty }

    var hasVisibleMarkups: Bool {
        showMarkups && reviewDoc.items.contains(where: \.isVisible)
    }

    var measurementItemCount: Int {
        reviewDoc.items.filter { $0.kind.isMeasurement }.count
    }

    var markupItemCount: Int {
        reviewDoc.items.filter { !$0.kind.isMeasurement }.count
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

    // MARK: - Tool Activation Helpers

    func activateMeasureGroup() {
        canvasTool = lastMeasureTool
    }

    func activateMarkupGroup() {
        canvasTool = lastMarkupTool
    }

    func setDefaultBrowseTool(_ tool: CanvasTool) {
        let safe: CanvasTool = (tool == .select) ? .select : .pan
        defaultCanvasTool = safe
        if !canvasTool.isMeasureTool && !canvasTool.isMarkupTool {
            canvasTool = safe
        }
    }

    // MARK: - Welcome & Saved Locations

    func showWelcomeDialog() {
        isShowingWelcome = true
    }

    func enterStudioWorkspace() {
        isShowingWelcome = false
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
            pageMappings = []
            snapIndex = CADSnapIndex(points: [])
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
            pageMappings = []
            snapIndex = CADSnapIndex(points: [])
            hud.cursorHintText = nil
            customExportCrop = nil
            capturedCurrentViewCrop = nil
            exportPreviewImage = nil
            exportRenderCache.removeAll()

            // Load persisted review document for this drawing
            reviewDoc = ReviewStore.shared.load(for: item.url)
            reviewRevision &+= 1
            undoStack.removeAll()
            redoStack.removeAll()
            selectedReviewItemID = nil
            auditTask?.cancel()
            auditFindings = []
            isAuditing = false
            hasRunAudit = false
        }
        reloadCurrentDrawing(includeInspect: true)
    }

    func closeTab(_ item: CADFileItem) {
        guard let idx = openTabs.firstIndex(where: { $0.id == item.id }) else { return }
        let wasActive = (activeTabID == item.id)
        openTabs.remove(at: idx)

        if openTabs.isEmpty {
            loadTask?.cancel()
            snapTask?.cancel()
            auditTask?.cancel()
            activeTabID = nil
            pdfDocument = nil
            currentPDFURL = nil
            inspection = nil
            pageCount = 0
            pageMappings = []
            snapIndex = CADSnapIndex(points: [])
            reviewDoc = DrawingReviewDocument(filePath: "")
            reviewRevision &+= 1
            undoStack.removeAll()
            redoStack.removeAll()
            selectedReviewItemID = nil
            auditFindings = []
            hasRunAudit = false
            isAuditing = false
            hud.cursorHintText = nil
            statusMessage = "就绪"
            return
        }

        if wasActive {
            let nextIdx = min(idx, openTabs.count - 1)
            selectFile(openTabs[nextIdx])
        }
    }

    // MARK: - Review, Measurement & Audit

    private func pushUndoSnapshot() {
        undoStack.append(reviewDoc.items)
        if undoStack.count > 60 {
            undoStack.removeFirst()
        }
        redoStack.removeAll()
    }

    private func persistReviewDoc() {
        reviewRevision &+= 1
        guard let file = selectedFile else { return }
        ReviewStore.shared.save(reviewDoc, for: file.url)
    }

    func addReviewItem(_ item: ReviewItem) {
        pushUndoSnapshot()
        reviewDoc.items.append(item)
        selectedReviewItemID = item.id
        showMarkups = true
        persistReviewDoc()
        let summary = item.primarySummary(unit: reviewDoc.unit, calibration: reviewDoc.calibrationFactor)
        statusMessage = "已添加\(item.kind.title)：\(summary)"
    }

    func requestTextMarkup(pageIndex: Int, point: CADPoint) {
        pendingTextMarkup = PendingTextMarkup(pageIndex: pageIndex, point: point)
    }

    func commitTextMarkup(text: String) {
        guard let pending = pendingTextMarkup else { return }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        pendingTextMarkup = nil
        guard !trimmed.isEmpty else { return }
        let item = ReviewItem(
            pageIndex: pending.pageIndex,
            kind: .text,
            points: [pending.point],
            colorHex: activeMarkupColor.rawValue,
            lineWidth: activeLineWidth,
            note: trimmed
        )
        addReviewItem(item)
    }

    func requestScaleCalibration(pageIndex: Int, p0: CADPoint, p1: CADPoint, rawDistance: Double) {
        guard rawDistance > 1e-6 else { return }
        pendingCalibration = PendingCalibration(pageIndex: pageIndex, p0: p0, p1: p1, rawDistance: rawDistance)
    }

    func applyScaleCalibration(knownRealMM: Double) {
        guard let pending = pendingCalibration, knownRealMM > 0, pending.rawDistance > 1e-6 else {
            pendingCalibration = nil
            return
        }
        let factor = knownRealMM / pending.rawDistance
        reviewDoc.calibrationFactor = factor
        reviewDoc.calibrationNote = String(format: "按 %.2f mm 校准 (×%.4f)", knownRealMM, factor)
        pendingCalibration = nil
        persistReviewDoc()

        // Drop a calibrated reference measurement so user immediately sees the verified value
        let refItem = ReviewItem(
            pageIndex: pending.pageIndex,
            kind: .distance,
            points: [pending.p0, pending.p1],
            colorHex: "#22C55E",
            lineWidth: 2.0,
            note: "校准基准"
        )
        addReviewItem(refItem)
        canvasTool = .measureDistance
        statusMessage = String(format: "比例已校准（×%.4f），后续测量自动按真实尺寸换算", factor)
    }

    func resetScaleCalibration() {
        reviewDoc.calibrationFactor = 1.0
        reviewDoc.calibrationNote = nil
        persistReviewDoc()
        statusMessage = "已恢复默认 1:1 比例"
    }

    func setMeasurementUnit(_ unit: MeasurementUnit) {
        guard reviewDoc.unit != unit else { return }
        reviewDoc.unit = unit
        persistReviewDoc()
    }

    func selectReviewItem(_ item: ReviewItem) {
        selectedReviewItemID = item.id
        if item.pageIndex >= 0 && item.pageIndex < pageCount {
            currentPageIndex = item.pageIndex
        }
    }

    func toggleReviewItemVisibility(id: UUID) {
        guard let idx = reviewDoc.items.firstIndex(where: { $0.id == id }) else { return }
        pushUndoSnapshot()
        reviewDoc.items[idx].isVisible.toggle()
        persistReviewDoc()
    }

    func deleteReviewItem(id: UUID) {
        guard reviewDoc.items.contains(where: { $0.id == id }) else { return }
        pushUndoSnapshot()
        reviewDoc.items.removeAll { $0.id == id }
        if selectedReviewItemID == id {
            selectedReviewItemID = nil
        }
        persistReviewDoc()
    }

    func beginEditingNote(for item: ReviewItem) {
        pendingNoteEdit = PendingNoteEdit(id: item.id, title: item.kind.title, initialNote: item.note)
    }

    func saveEditedNote(id: UUID, note: String) {
        pendingNoteEdit = nil
        guard let idx = reviewDoc.items.firstIndex(where: { $0.id == id }) else { return }
        pushUndoSnapshot()
        reviewDoc.items[idx].note = note.trimmingCharacters(in: .whitespacesAndNewlines)
        persistReviewDoc()
    }

    func clearAllReviewItems() {
        guard !reviewDoc.items.isEmpty else { return }
        pushUndoSnapshot()
        reviewDoc.items.removeAll()
        selectedReviewItemID = nil
        persistReviewDoc()
        statusMessage = "已清空当前图纸的所有测量与批注"
    }

    func undoReview() {
        guard let prev = undoStack.popLast() else { return }
        redoStack.append(reviewDoc.items)
        reviewDoc.items = prev
        if let sel = selectedReviewItemID, !reviewDoc.items.contains(where: { $0.id == sel }) {
            selectedReviewItemID = nil
        }
        persistReviewDoc()
        statusMessage = "已撤销上一步批注/测量"
    }

    func redoReview() {
        guard let next = redoStack.popLast() else { return }
        undoStack.append(reviewDoc.items)
        reviewDoc.items = next
        persistReviewDoc()
        statusMessage = "已重做批注/测量"
    }

    func runAutoAudit() {
        auditTask?.cancel()
        guard let file = selectedFile else { return }
        isAuditing = true
        statusMessage = "正在执行自动审图（检查假尺寸/锚点异常）…"
        let layout = selectedLayout
        let binPath = customBinaryPath
        let shx = shxFontsDir

        auditTask = Task {
            do {
                let findings = try await CADEngine.shared.auditDrawing(
                    fileURL: file.url,
                    layout: layout,
                    customBinaryPath: binPath,
                    shxDir: shx
                )
                guard !Task.isCancelled else { return }
                auditFindings = findings
                hasRunAudit = true
                isAuditing = false
                if findings.isEmpty {
                    statusMessage = "自动审图完成：未发现假尺寸或明显规范异常"
                } else {
                    statusMessage = "自动审图完成：发现 \(findings.count) 项待核对提示"
                }
            } catch {
                guard !Task.isCancelled else { return }
                isAuditing = false
                errorMessage = error.localizedDescription
                statusMessage = "自动审图失败"
            }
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

        if includeInspect {
            startSnapExtraction(for: file, layout: layout, customBinaryPath: binPath, shxDir: shx)
        }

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

    private func startSnapExtraction(for file: CADFileItem, layout: String, customBinaryPath: String, shxDir: String) {
        snapTask?.cancel()
        isExtractingSnap = true
        snapTask = Task {
            let index = await CADEngine.shared.extractSnapIndex(
                fileURL: file.url,
                layout: layout,
                customBinaryPath: customBinaryPath,
                shxDir: shxDir
            )
            guard !Task.isCancelled else { return }
            snapIndex = index
            isExtractingSnap = false
        }
    }

    private func applyRenderedPDF(_ output: CADRenderOutput) {
        if let doc = PDFDocument(url: output.pdfURL) {
            pdfDocument = doc
            currentPDFURL = output.pdfURL
            pageCount = doc.pageCount
            pageMappings = output.pageMappings
            if output.frameModeUsed {
                detectedMultiFrameCount = max(1, doc.pageCount)
                exportConfig.selectedFrameIndices = Set(0..<detectedMultiFrameCount)
            }
            if currentPageIndex >= doc.pageCount {
                currentPageIndex = 0
            }
        } else {
            errorMessage = "无法载入渲染后的矢量 PDF 文档。"
        }
    }

    // MARK: - Export & Share Sheet (DraftCAD Parity)

    func openExportSheet(initialTab: ExportTab? = nil) {
        guard selectedFile != nil else { return }
        if let initialTab {
            exportConfig.tab = initialTab
        }
        capturedCurrentViewCrop = viewportBridge.captureVisiblePDFRect?()
        if splitFrames && pageCount > 0 {
            detectedMultiFrameCount = pageCount
            let valid = exportConfig.selectedFrameIndices.filter { $0 >= 0 && $0 < pageCount }
            if valid.isEmpty {
                exportConfig.selectedFrameIndices = Set(0..<pageCount)
            }
        }
        isExportSheetPresented = true
        refreshExportPreview()
        if exportConfig.tab == .multiPDF && !splitFrames {
            redetectMultiFrames()
        }
    }

    func startExportCropSelection() {
        isExportSheetPresented = false
        canvasTool = .exportCrop
        statusMessage = "拖动框选导出范围，松开后自动返回导出面板（Esc 取消）"
    }

    func finishExportCropSelection(_ selection: ExportCropSelection) {
        customExportCrop = selection
        exportConfig.scope = .cropRegion
        canvasTool = .pan
        isExportSheetPresented = true
        refreshExportPreview()
    }

    func cancelExportCropSelection() {
        canvasTool = .pan
        isExportSheetPresented = true
    }

    func activeExportSourcePageAndCrop() -> (pageIndex: Int, cropRect: CGRect?) {
        switch exportConfig.scope {
        case .fullDrawing:
            return (currentPageIndex, nil)
        case .currentView:
            if let cap = capturedCurrentViewCrop {
                return (cap.pageIndex, cap.pdfRect)
            }
            return (currentPageIndex, nil)
        case .cropRegion:
            if let custom = customExportCrop {
                return (custom.pageIndex, custom.pdfRect)
            }
            return (currentPageIndex, nil)
        }
    }

    var currentExportSourceRectForMetrics: CGRect {
        let (pIdx, crop) = activeExportSourcePageAndCrop()
        if let crop, crop.width >= 4, crop.height >= 4 {
            return crop
        }
        if let doc = pdfDocument,
           let page = doc.page(at: min(max(0, pIdx), max(0, doc.pageCount - 1))) {
            return page.bounds(for: .mediaBox)
        }
        return CGRect(x: 0, y: 0, width: 1190.55, height: 841.89)
    }

    private func resolveCachedExportRender(colorMode: ExportColorMode, forceSplitFrames: Bool) async throws -> CADRenderOutput {
        guard let file = selectedFile else {
            throw CADEngineError.outputMissing("未打开图纸")
        }
        let useSplit = forceSplitFrames ? true : splitFrames
        let key = "\(file.id)|\(colorMode.rawValue)|\(useSplit)|\(selectedLayout)|\(isolatedLayer ?? "")|\(showGrid)"
        if let cached = exportRenderCache[key],
           FileManager.default.fileExists(atPath: cached.pdfURL.path) {
            return cached
        }
        let rendered = try await CADExportService.resolveSourceRender(
            fileURL: file.url,
            colorMode: colorMode,
            splitFrames: useSplit,
            layout: selectedLayout,
            isolatedLayer: isolatedLayer,
            showGrid: showGrid,
            customBinaryPath: customBinaryPath,
            shxDir: shxFontsDir
        )
        exportRenderCache[key] = rendered
        return rendered
    }

    func refreshExportPreview() {
        exportPreviewTask?.cancel()
        guard selectedFile != nil else { return }

        let config = exportConfig
        let (pageIdx, cropRect) = activeExportSourcePageAndCrop()
        let items = reviewDoc.items
        let unit = reviewDoc.unit
        let cal = reviewDoc.calibrationFactor
        let forceSplit = (config.tab == .multiPDF)
        let previewColorMode: ExportColorMode = (config.tab == .original)
            ? (theme == .dark ? .darkOriginal : (theme == .bw ? .whiteBW : .whiteColor))
            : config.colorMode

        isRenderingExportPreview = true
        exportPreviewTask = Task {
            do {
                let render = try await resolveCachedExportRender(colorMode: previewColorMode, forceSplitFrames: forceSplit)
                guard !Task.isCancelled else { return }
                if forceSplit {
                    detectedMultiFrameCount = max(1, render.pageCount)
                    let valid = exportConfig.selectedFrameIndices.filter { $0 >= 0 && $0 < detectedMultiFrameCount }
                    if valid.isEmpty {
                        exportConfig.selectedFrameIndices = Set(0..<detectedMultiFrameCount)
                    }
                    if exportPreviewFrameIndex >= detectedMultiFrameCount {
                        exportPreviewFrameIndex = 0
                    }
                }
                let thumbPage: Int
                let thumbCrop: CGRect?
                var previewCfg = config
                if config.tab == .original {
                    thumbPage = currentPageIndex
                    thumbCrop = nil
                    previewCfg.tab = .image
                    previewCfg.colorMode = previewColorMode
                    previewCfg.thickenLines = false
                    previewCfg.includeMarkups = false
                } else if forceSplit {
                    thumbPage = min(max(0, exportPreviewFrameIndex), max(0, render.pageCount - 1))
                    thumbCrop = nil
                } else {
                    thumbPage = pageIdx
                    thumbCrop = cropRect
                }
                let img = CADExportService.renderPreviewThumbnail(
                    sourceRender: render,
                    pageIndex: thumbPage,
                    cropRect: thumbCrop,
                    config: previewCfg,
                    reviewItems: items,
                    unit: unit,
                    calibrationFactor: cal,
                    maxDimension: 920
                )
                guard !Task.isCancelled else { return }
                exportPreviewImage = img
            } catch {
                guard !Task.isCancelled else { return }
            }
            isRenderingExportPreview = false
        }
    }

    func redetectMultiFrames() {
        guard selectedFile != nil else { return }
        isDetectingFrames = true
        let colorMode = exportConfig.colorMode
        Task {
            do {
                let render = try await resolveCachedExportRender(colorMode: colorMode, forceSplitFrames: true)
                detectedMultiFrameCount = max(1, render.pageCount)
                exportConfig.selectedFrameIndices = Set(0..<detectedMultiFrameCount)
                refreshExportPreview()
            } catch {
                errorMessage = error.localizedDescription
            }
            isDetectingFrames = false
        }
    }

    func previewConfiguredExport() {
        guard let file = selectedFile else { return }
        let config = exportConfig
        guard config.tab != .original else {
            openCurrentPDFInPreview()
            return
        }

        if (config.tab == .singlePDF || config.tab == .image) && config.scope == .cropRegion && customExportCrop == nil {
            startExportCropSelection()
            return
        }

        isExportWorking = true
        let baseName = file.url.deletingPathExtension().lastPathComponent
        let ext = (config.tab == .image) ? config.imageFormat.rawValue : "pdf"
        let tempURL = CADExportService.makeTemporaryPreviewURL(baseName: baseName, ext: ext)
        let (pageIdx, cropRect) = activeExportSourcePageAndCrop()
        let items = reviewDoc.items
        let unit = reviewDoc.unit
        let cal = reviewDoc.calibrationFactor
        let frames = Array(config.selectedFrameIndices).sorted()

        Task {
            do {
                let render = try await resolveCachedExportRender(
                    colorMode: config.colorMode,
                    forceSplitFrames: config.tab == .multiPDF
                )
                switch config.tab {
                case .singlePDF:
                    try CADExportService.exportSinglePagePDF(
                        sourceRender: render,
                        pageIndex: pageIdx,
                        cropRect: cropRect,
                        config: config,
                        reviewItems: items,
                        unit: unit,
                        calibrationFactor: cal,
                        destinationURL: tempURL
                    )
                case .multiPDF:
                    try CADExportService.exportMultiPagePDF(
                        sourceRender: render,
                        frameIndices: frames,
                        config: config,
                        reviewItems: items,
                        unit: unit,
                        calibrationFactor: cal,
                        destinationURL: tempURL
                    )
                case .image:
                    try CADExportService.exportImage(
                        sourceRender: render,
                        pageIndex: pageIdx,
                        cropRect: cropRect,
                        config: config,
                        reviewItems: items,
                        unit: unit,
                        calibrationFactor: cal,
                        destinationURL: tempURL
                    )
                case .original:
                    break
                }
                NSWorkspace.shared.open(tempURL)
            } catch {
                errorMessage = error.localizedDescription
                statusMessage = "预览生成失败"
            }
            isExportWorking = false
        }
    }

    func executeConfiguredExport() {
        guard let file = selectedFile else { return }
        let config = exportConfig

        // If user selected 框选范围 without having drawn a crop box yet, jump right to canvas cropping
        if (config.tab == .singlePDF || config.tab == .image) && config.scope == .cropRegion && customExportCrop == nil {
            startExportCropSelection()
            return
        }

        let baseName = file.url.deletingPathExtension().lastPathComponent
        let ext: String
        let panelTitle: String
        switch config.tab {
        case .singlePDF:
            ext = "pdf"
            panelTitle = "导出单页 PDF"
        case .multiPDF:
            ext = "pdf"
            panelTitle = "导出多页 PDF"
        case .image:
            ext = config.imageFormat.rawValue
            panelTitle = "导出图片"
        case .original:
            ext = file.url.pathExtension.isEmpty ? "dwg" : file.url.pathExtension
            panelTitle = "保存原图纸副本"
        }

        let panel = NSSavePanel()
        panel.title = panelTitle
        panel.nameFieldStringValue = "\(baseName).\(ext)"
        panel.allowedContentTypes = [UTType(filenameExtension: ext) ?? .data]

        guard panel.runModal() == .OK, let dest = panel.url else { return }

        if config.tab == .original {
            do {
                if FileManager.default.fileExists(atPath: dest.path) {
                    try FileManager.default.removeItem(at: dest)
                }
                try FileManager.default.copyItem(at: file.url, to: dest)
                isExportSheetPresented = false
                statusMessage = "已保存原图纸：\(dest.lastPathComponent)"
                NSWorkspace.shared.activateFileViewerSelecting([dest])
            } catch {
                errorMessage = error.localizedDescription
                statusMessage = "保存失败"
            }
            return
        }

        isExportWorking = true
        statusMessage = "正在导出 \(dest.lastPathComponent)…"
        let (pageIdx, cropRect) = activeExportSourcePageAndCrop()
        let items = reviewDoc.items
        let unit = reviewDoc.unit
        let cal = reviewDoc.calibrationFactor
        let frames = Array(config.selectedFrameIndices).sorted()

        Task {
            do {
                let render = try await resolveCachedExportRender(
                    colorMode: config.colorMode,
                    forceSplitFrames: config.tab == .multiPDF
                )
                switch config.tab {
                case .singlePDF:
                    try CADExportService.exportSinglePagePDF(
                        sourceRender: render,
                        pageIndex: pageIdx,
                        cropRect: cropRect,
                        config: config,
                        reviewItems: items,
                        unit: unit,
                        calibrationFactor: cal,
                        destinationURL: dest
                    )
                case .multiPDF:
                    try CADExportService.exportMultiPagePDF(
                        sourceRender: render,
                        frameIndices: frames,
                        config: config,
                        reviewItems: items,
                        unit: unit,
                        calibrationFactor: cal,
                        destinationURL: dest
                    )
                case .image:
                    try CADExportService.exportImage(
                        sourceRender: render,
                        pageIndex: pageIdx,
                        cropRect: cropRect,
                        config: config,
                        reviewItems: items,
                        unit: unit,
                        calibrationFactor: cal,
                        destinationURL: dest
                    )
                case .original:
                    break
                }
                isExportSheetPresented = false
                statusMessage = "已导出：\(dest.lastPathComponent)"
                NSWorkspace.shared.activateFileViewerSelecting([dest])
            } catch {
                errorMessage = error.localizedDescription
                statusMessage = "导出失败"
            }
            isExportWorking = false
        }
    }

    // MARK: - Legacy Quick Export (SVG / Finder / Preview)

    func exportCurrent(format: CADExportFormat, includeMarkups: Bool = true) {
        guard let file = selectedFile else { return }
        let useAnnotated = includeMarkups && hasVisibleMarkups && (format == .pdf || format == .png) && currentPDFURL != nil

        let panel = NSSavePanel()
        panel.title = "导出 \(format.title)"
        let baseName = file.url.deletingPathExtension().lastPathComponent
        let suffix = useAnnotated ? "_审阅批注" : ""
        panel.nameFieldStringValue = "\(baseName)\(suffix).\(format.rawValue)"
        panel.allowedContentTypes = [UTType(filenameExtension: format.rawValue) ?? .data]

        guard panel.runModal() == .OK, let dest = panel.url else { return }

        statusMessage = "正在导出 \(dest.lastPathComponent)…"

        if useAnnotated, let srcPDF = currentPDFURL {
            do {
                if format == .pdf {
                    try ReviewDrawingRenderer.exportAnnotatedPDF(
                        sourcePDFURL: srcPDF,
                        destinationURL: dest,
                        pageMappings: pageMappings,
                        items: reviewDoc.items,
                        unit: reviewDoc.unit,
                        calibrationFactor: reviewDoc.calibrationFactor
                    )
                } else if format == .png {
                    try ReviewDrawingRenderer.exportAnnotatedPNG(
                        sourcePDFURL: srcPDF,
                        pageIndex: currentPageIndex,
                        destinationURL: dest,
                        pageMappings: pageMappings,
                        items: reviewDoc.items,
                        unit: reviewDoc.unit,
                        calibrationFactor: reviewDoc.calibrationFactor,
                        theme: theme
                    )
                }
                statusMessage = "已导出带批注文件：\(dest.lastPathComponent)"
                NSWorkspace.shared.activateFileViewerSelecting([dest])
            } catch {
                errorMessage = error.localizedDescription
                statusMessage = "导出失败"
            }
            return
        }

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

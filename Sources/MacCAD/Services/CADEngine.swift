import CryptoKit
import Foundation

enum CADEngineError: LocalizedError {
    case binaryNotFound
    case processFailed(String)
    case outputMissing(String)
    case invalidJSON(String)

    var errorDescription: String? {
        switch self {
        case .binaryNotFound:
            return "未找到 maiyulao-cad 引擎。请在设置 (⌘,) 中指定路径，或先安装 maiyulao-cad。"
        case .processFailed(let msg):
            return "CAD 引擎执行失败：\(msg)"
        case .outputMissing(let msg):
            return "未生成有效输出文件：\(msg)"
        case .invalidJSON(let msg):
            return "解析引擎输出失败：\(msg)"
        }
    }
}

final class CADEngine: @unchecked Sendable {
    static let shared = CADEngine()

    private let cacheRoot: URL = {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("MacCADCache", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()

    func resolveBinaryPath(customPath: String = "") -> String? {
        let fm = FileManager.default
        var candidates: [String] = []

        let trimmed = customPath.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            candidates.append((trimmed as NSString).expandingTildeInPath)
        }

        if let bundled = Bundle.main.url(forResource: "maiyulao-cad", withExtension: nil)?.path {
            candidates.append(bundled)
        }

        let home = fm.homeDirectoryForCurrentUser.path
        candidates.append(contentsOf: [
            "\(home)/.local/bin/maiyulao-cad",
            "/opt/homebrew/bin/maiyulao-cad",
            "/usr/local/bin/maiyulao-cad",
            "/usr/bin/maiyulao-cad",
        ])

        for path in candidates where fm.isExecutableFile(atPath: path) {
            return path
        }
        return nil
    }

    func engineVersion(customPath: String = "") async -> String? {
        guard let bin = resolveBinaryPath(customPath: customPath) else { return nil }
        do {
            let (stdout, _) = try await runProcess(executable: bin, arguments: ["--version"], shxDir: "")
            let first = stdout.split(separator: "\n").first.map(String.init)
            return first?.trimmingCharacters(in: .whitespacesAndNewlines)
        } catch {
            return nil
        }
    }

    func inspect(
        fileURL: URL,
        layout: String? = nil,
        customBinaryPath: String = "",
        shxDir: String = ""
    ) async throws -> CADInspectionResult {
        guard let bin = resolveBinaryPath(customPath: customBinaryPath) else {
            throw CADEngineError.binaryNotFound
        }

        var args = ["inspect", fileURL.path, "--max-texts", "200", "--json"]
        if let layout, !layout.isEmpty, layout != "auto" {
            args.append(contentsOf: ["--layout", layout])
        }

        let (stdout, stderr) = try await runProcess(executable: bin, arguments: args, shxDir: shxDir)
        guard let data = stdout.data(using: .utf8),
              let rootObj = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else {
            throw CADEngineError.invalidJSON(stderr.isEmpty ? "无法解析 inspect JSON" : stderr)
        }

        let ins = (rootObj["inspect"] as? [String: Any]) ?? rootObj
        let probe = ins["probe"] as? [String: Any] ?? [:]

        let versionCode = (probe["version_code"] as? String) ?? "未知"
        let fileSizeBytes = (probe["file_size_bytes"] as? NSNumber)?.int64Value ?? (try? fileURL.resourceValues(forKeys: [.fileSizeKey]).fileSize).map(Int64.init) ?? 0
        let unknownEntities = (probe["unknown_entities"] as? Int) ?? 0
        let activeLayout = (ins["active_layout"] as? String) ?? "Model"
        let visibleEntities = (ins["visible_entities"] as? Int) ?? 0

        var parsedBBox: CADBoundingBox?
        if let b = ins["bbox"] as? [String: Any],
           let xmin = (b["xmin"] as? NSNumber)?.doubleValue,
           let ymin = (b["ymin"] as? NSNumber)?.doubleValue,
           let xmax = (b["xmax"] as? NSNumber)?.doubleValue,
           let ymax = (b["ymax"] as? NSNumber)?.doubleValue {
            let width = (b["width"] as? NSNumber)?.doubleValue ?? abs(xmax - xmin)
            let height = (b["height"] as? NSNumber)?.doubleValue ?? abs(ymax - ymin)
            parsedBBox = CADBoundingBox(xmin: xmin, ymin: ymin, xmax: xmax, ymax: ymax, width: width, height: height)
        }

        let layoutsRaw = ins["layouts"] as? [[String: Any]] ?? []
        let layouts: [CADLayoutInfo] = layoutsRaw.compactMap { row in
            guard let name = row["name"] as? String else { return nil }
            let entities = (row["entities"] as? Int) ?? 0
            let annotations = (row["annotations"] as? Int) ?? 0
            return CADLayoutInfo(name: name, entities: entities, annotations: annotations)
        }

        let layersMap = ins["layers_counts"] as? [String: Any] ?? [:]
        let layers: [CADLayerInfo] = layersMap.compactMap { key, value in
            guard let cnt = (value as? NSNumber)?.intValue else { return nil }
            return CADLayerInfo(name: key, entityCount: cnt)
        }.sorted { lhs, rhs in
            if lhs.entityCount != rhs.entityCount {
                return lhs.entityCount > rhs.entityCount
            }
            return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
        }

        let entityTypesMap = ins["entity_types"] as? [String: Any] ?? [:]
        let entityTypes: [CADEntityTypeCount] = entityTypesMap.compactMap { key, value in
            guard let cnt = (value as? NSNumber)?.intValue else { return nil }
            return CADEntityTypeCount(typeName: key, count: cnt)
        }.sorted { $0.count > $1.count }

        let textsRaw = ins["texts"] as? [[String: Any]] ?? []
        let texts: [CADTextItem] = textsRaw.enumerated().compactMap { idx, row in
            guard let text = row["text"] as? String else { return nil }
            let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !clean.isEmpty else { return nil }
            let layer = (row["layer"] as? String) ?? "0"
            let x = (row["x"] as? NSNumber)?.doubleValue ?? 0
            let y = (row["y"] as? NSNumber)?.doubleValue ?? 0
            let handle = (row["handle"] as? String) ?? "\(idx)"
            return CADTextItem(id: "\(handle)_\(idx)", text: clean, layer: layer, x: x, y: y)
        }

        let degradedReasons = ins["degraded_reasons"] as? [String] ?? []

        return CADInspectionResult(
            versionCode: versionCode,
            fileSizeBytes: fileSizeBytes,
            activeLayout: activeLayout,
            visibleEntities: visibleEntities,
            unknownEntities: unknownEntities,
            bbox: parsedBBox,
            layouts: layouts,
            layers: layers,
            entityTypes: entityTypes,
            texts: texts,
            degradedReasons: degradedReasons
        )
    }

    func queryTexts(
        fileURL: URL,
        pattern: String,
        layout: String? = nil,
        customBinaryPath: String = "",
        shxDir: String = ""
    ) async throws -> [CADTextItem] {
        guard let bin = resolveBinaryPath(customPath: customBinaryPath) else {
            throw CADEngineError.binaryNotFound
        }
        var args = ["query", fileURL.path, "--text", pattern, "--json"]
        if let layout, !layout.isEmpty, layout != "auto", layout != "all" {
            args.append(contentsOf: ["--layout", layout])
        }
        let (stdout, _) = try await runProcess(executable: bin, arguments: args, shxDir: shxDir)
        guard let data = stdout.data(using: .utf8),
              let rootObj = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else {
            return []
        }

        let items = (rootObj["matches"] as? [[String: Any]])
            ?? (rootObj["results"] as? [[String: Any]])
            ?? (rootObj["texts"] as? [[String: Any]])
            ?? []

        return items.enumerated().compactMap { idx, row in
            guard let text = (row["text"] as? String) ?? (row["value"] as? String) else { return nil }
            let layer = (row["layer"] as? String) ?? "0"
            let x = (row["x"] as? NSNumber)?.doubleValue ?? 0
            let y = (row["y"] as? NSNumber)?.doubleValue ?? 0
            let handle = (row["handle"] as? String) ?? "q\(idx)"
            return CADTextItem(id: "\(handle)_\(idx)", text: text, layer: layer, x: x, y: y)
        }
    }

    func renderToPDF(
        fileURL: URL,
        theme: CADTheme,
        splitFrames: Bool,
        layout: String,
        layer: String?,
        showGrid: Bool,
        customBinaryPath: String = "",
        shxDir: String = ""
    ) async throws -> CADRenderOutput {
        guard let bin = resolveBinaryPath(customPath: customBinaryPath) else {
            throw CADEngineError.binaryNotFound
        }

        let attrs = try? FileManager.default.attributesOfItem(atPath: fileURL.path)
        let mtime = (attrs?[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
        let fsize = (attrs?[.size] as? NSNumber)?.int64Value ?? 0

        let cacheKeyRaw = "\(fileURL.standardizedFileURL.path)|\(mtime)|\(fsize)|\(theme.rawValue)|\(splitFrames)|\(layout)|\(layer ?? "")|\(showGrid)|\(shxDir)"
        let digest = SHA256.hash(data: Data(cacheKeyRaw.utf8)).prefix(12).map { String(format: "%02x", $0) }.joined()
        let jobDir = cacheRoot.appendingPathComponent(digest, isDirectory: true)
        try? FileManager.default.createDirectory(at: jobDir, withIntermediateDirectories: true)

        let cachedPDF = jobDir.appendingPathComponent("render.pdf")
        if FileManager.default.fileExists(atPath: cachedPDF.path),
           let size = (try? FileManager.default.attributesOfItem(atPath: cachedPDF.path)[.size] as? NSNumber)?.intValue,
           size > 0 {
            return CADRenderOutput(pdfURL: cachedPDF, pageCount: 1, frameModeUsed: splitFrames, degradedReasons: [])
        }

        var extraFlags: [String] = ["--theme", theme.rawValue]
        if let layer, !layer.isEmpty {
            extraFlags.append(contentsOf: ["--layer", layer])
        }
        if showGrid {
            extraFlags.append("--grid")
        }
        if !shxDir.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            extraFlags.append(contentsOf: ["--shx-dir", (shxDir as NSString).expandingTildeInPath])
        }

        // First try split-frames when enabled and no isolated layer override forces full canvas
        if splitFrames && (layer == nil || layer?.isEmpty == true) && (layout == "auto" || layout == "Model") {
            let splitDir = jobDir.appendingPathComponent("split", isDirectory: true)
            try? FileManager.default.removeItem(at: splitDir)
            var splitArgs = ["render", fileURL.path, "-o", splitDir.path, "--split-frames", "--format", "pdf", "--json"]
            splitArgs.append(contentsOf: extraFlags)

            if let (stdout, _) = try? await runProcess(executable: bin, arguments: splitArgs, shxDir: shxDir) {
                let combined = splitDir.appendingPathComponent("frames_all.pdf")
                if FileManager.default.fileExists(atPath: combined.path) {
                    try? FileManager.default.removeItem(at: cachedPDF)
                    try FileManager.default.copyItem(at: combined, to: cachedPDF)
                    try? FileManager.default.removeItem(at: splitDir)

                    var frameCount = 1
                    var degraded: [String] = []
                    if let data = stdout.data(using: .utf8),
                       let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                        frameCount = (obj["frame_count"] as? Int) ?? 1
                        degraded = (obj["pdf_degraded_reasons"] as? [String]) ?? []
                    }
                    return CADRenderOutput(pdfURL: cachedPDF, pageCount: frameCount, frameModeUsed: true, degradedReasons: degraded)
                }
            }
            try? FileManager.default.removeItem(at: splitDir)
        }

        // Standard direct PDF render
        var directArgs = ["render", fileURL.path, "-o", cachedPDF.path, "--layout", layout, "--json"]
        directArgs.append(contentsOf: extraFlags)

        let (stdout, stderr) = try await runProcess(executable: bin, arguments: directArgs, shxDir: shxDir)
        guard FileManager.default.fileExists(atPath: cachedPDF.path) else {
            throw CADEngineError.outputMissing(stderr.isEmpty ? "渲染未输出 PDF" : stderr)
        }

        var pageCount = 1
        var degraded: [String] = []
        if let data = stdout.data(using: .utf8),
           let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            pageCount = (obj["total_pages"] as? Int) ?? 1
            degraded = (obj["degraded_reasons"] as? [String]) ?? []
        }

        return CADRenderOutput(pdfURL: cachedPDF, pageCount: pageCount, frameModeUsed: false, degradedReasons: degraded)
    }

    func exportDrawing(
        fileURL: URL,
        destinationURL: URL,
        format: CADExportFormat,
        theme: CADTheme,
        splitFrames: Bool,
        layout: String,
        layer: String?,
        showGrid: Bool,
        customBinaryPath: String = "",
        shxDir: String = ""
    ) async throws {
        if format == .pdf {
            let rendered = try await renderToPDF(
                fileURL: fileURL,
                theme: theme,
                splitFrames: splitFrames,
                layout: layout,
                layer: layer,
                showGrid: showGrid,
                customBinaryPath: customBinaryPath,
                shxDir: shxDir
            )
            if FileManager.default.fileExists(atPath: destinationURL.path) {
                try FileManager.default.removeItem(at: destinationURL)
            }
            try FileManager.default.copyItem(at: rendered.pdfURL, to: destinationURL)
            return
        }

        guard let bin = resolveBinaryPath(customPath: customBinaryPath) else {
            throw CADEngineError.binaryNotFound
        }

        var args = ["render", fileURL.path, "-o", destinationURL.path, "--theme", theme.rawValue, "--json"]
        if format == .png {
            args.append(contentsOf: ["--max-px", "3600"])
        }
        if layout != "auto" && layout != "all" {
            args.append(contentsOf: ["--layout", layout])
        }
        if let layer, !layer.isEmpty {
            args.append(contentsOf: ["--layer", layer])
        }
        if showGrid {
            args.append("--grid")
        }
        if !shxDir.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            args.append(contentsOf: ["--shx-dir", (shxDir as NSString).expandingTildeInPath])
        }

        let (_, stderr) = try await runProcess(executable: bin, arguments: args, shxDir: shxDir)
        guard FileManager.default.fileExists(atPath: destinationURL.path) else {
            throw CADEngineError.outputMissing(stderr.isEmpty ? "导出失败" : stderr)
        }
    }

    func cacheDirectorySizeBytes() -> Int64 {
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(at: cacheRoot, includingPropertiesForKeys: [.fileSizeKey]) else {
            return 0
        }
        var total: Int64 = 0
        for case let url as URL in enumerator {
            if let sz = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize {
                total += Int64(sz)
            }
        }
        return total
    }

    func clearCache() {
        try? FileManager.default.removeItem(at: cacheRoot)
        try? FileManager.default.createDirectory(at: cacheRoot, withIntermediateDirectories: true)
    }

    private func runProcess(
        executable: String,
        arguments: [String],
        shxDir: String
    ) async throws -> (String, String) {
        try await withCheckedThrowingContinuation { continuation in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: executable)
            process.arguments = arguments

            var env = ProcessInfo.processInfo.environment
            let home = FileManager.default.homeDirectoryForCurrentUser.path
            let extraPath = "\(home)/.local/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin"
            env["PATH"] = extraPath + ":" + (env["PATH"] ?? "")
            if !shxDir.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                env["MAIYULAO_SHX_DIR"] = (shxDir as NSString).expandingTildeInPath
            }
            process.environment = env

            let outPipe = Pipe()
            let errPipe = Pipe()
            process.standardOutput = outPipe
            process.standardError = errPipe

            let outBuffer = LockedData()
            let errBuffer = LockedData()

            outPipe.fileHandleForReading.readabilityHandler = { handle in
                let chunk = handle.availableData
                if !chunk.isEmpty { outBuffer.append(chunk) }
            }
            errPipe.fileHandleForReading.readabilityHandler = { handle in
                let chunk = handle.availableData
                if !chunk.isEmpty { errBuffer.append(chunk) }
            }

            process.terminationHandler = { proc in
                outPipe.fileHandleForReading.readabilityHandler = nil
                errPipe.fileHandleForReading.readabilityHandler = nil
                let remOut = outPipe.fileHandleForReading.readDataToEndOfFile()
                let remErr = errPipe.fileHandleForReading.readDataToEndOfFile()
                if !remOut.isEmpty { outBuffer.append(remOut) }
                if !remErr.isEmpty { errBuffer.append(remErr) }

                let stdout = String(data: outBuffer.value, encoding: .utf8) ?? ""
                let stderr = String(data: errBuffer.value, encoding: .utf8) ?? ""

                if proc.terminationStatus == 0 {
                    continuation.resume(returning: (stdout, stderr))
                } else {
                    let detail = stderr.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        ? stdout.trimmingCharacters(in: .whitespacesAndNewlines)
                        : stderr.trimmingCharacters(in: .whitespacesAndNewlines)
                    continuation.resume(throwing: CADEngineError.processFailed(detail.isEmpty ? "退出码 \(proc.terminationStatus)" : detail))
                }
            }

            do {
                try process.run()
            } catch {
                continuation.resume(throwing: CADEngineError.processFailed(error.localizedDescription))
            }
        }
    }
}

private final class LockedData: @unchecked Sendable {
    private let lock = NSLock()
    private var data = Data()

    func append(_ chunk: Data) {
        lock.lock()
        data.append(chunk)
        lock.unlock()
    }

    var value: Data {
        lock.lock()
        defer { lock.unlock() }
        return data
    }
}

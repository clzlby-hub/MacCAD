import CryptoKit
import Foundation
import PDFKit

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

private struct CachedRenderMeta: Codable {
    let pageCount: Int
    let frameModeUsed: Bool
    let pageMappings: [CADPageMapping]
    let degradedReasons: [String]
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

    func extractSnapIndex(
        fileURL: URL,
        layout: String = "Model",
        customBinaryPath: String = "",
        shxDir: String = ""
    ) async -> CADSnapIndex {
        guard let bin = resolveBinaryPath(customPath: customBinaryPath) else {
            return CADSnapIndex(points: [])
        }
        let targetLayout = (layout == "auto" || layout == "all" || layout.isEmpty) ? "Model" : layout
        let escapedPath = jsStringLiteral(fileURL.path)
        let escapedLayout = jsStringLiteral(targetLayout)

        let script = """
        const doc = cad.open(\(escapedPath), { layout: \(escapedLayout) });
        const ents = doc.entities();
        const pts = [];
        const seen = new Set();
        const add = (x, y, k) => {
          if (!Number.isFinite(x) || !Number.isFinite(y)) return;
          const key = Math.round(x * 100) + "," + Math.round(y * 100) + "," + k;
          if (seen.has(key)) return;
          seen.add(key);
          pts.push([Math.round(x * 10000) / 10000, Math.round(y * 10000) / 10000, k]);
        };
        const limit = 25000;
        for (let i = 0; i < ents.length && pts.length < limit; i++) {
          const e = ents[i];
          if (e.layer_hidden || e.layer_frozen) continue;
          const t = e.type;
          if (t === "LINE") {
            const s = e.start, en = e.end;
            if (s && en) {
              add(s[0], s[1], 0);
              add(en[0], en[1], 0);
              add((s[0] + en[0]) * 0.5, (s[1] + en[1]) * 0.5, 1);
            }
          } else if (t === "CIRCLE") {
            const c = e.center, r = e.radius;
            if (c) {
              add(c[0], c[1], 2);
              if (Number.isFinite(r) && r > 0) {
                add(c[0] + r, c[1], 3);
                add(c[0] - r, c[1], 3);
                add(c[0], c[1] + r, 3);
                add(c[0], c[1] - r, 3);
              }
            }
          } else if (t === "ARC") {
            if (e.center) add(e.center[0], e.center[1], 2);
            if (Array.isArray(e.vertices) && e.vertices.length >= 2) {
              const first = e.vertices[0];
              const last = e.vertices[e.vertices.length - 1];
              add(first[0], first[1], 0);
              add(last[0], last[1], 0);
            }
          } else if ((t === "LWPOLYLINE" || t === "POLYLINE") && Array.isArray(e.vertices)) {
            const vs = e.vertices;
            const step = vs.length > 64 ? Math.ceil(vs.length / 64) : 1;
            for (let j = 0; j < vs.length && pts.length < limit; j += step) {
              add(vs[j][0], vs[j][1], 0);
              if (j + 1 < vs.length && vs.length <= 32) {
                add((vs[j][0] + vs[j + 1][0]) * 0.5, (vs[j][1] + vs[j + 1][1]) * 0.5, 1);
              }
            }
          }
        }
        doc.close();
        return pts;
        """

        guard let (stdout, _) = try? await runProcess(executable: bin, arguments: ["eval", "--code", script, "--json"], shxDir: shxDir),
              let data = stdout.data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let rawPts = root["result"] as? [[Any]]
        else {
            return CADSnapIndex(points: [])
        }

        var parsed: [CADSnapPoint] = []
        parsed.reserveCapacity(rawPts.count)
        for row in rawPts where row.count >= 3 {
            guard let x = (row[0] as? NSNumber)?.doubleValue,
                  let y = (row[1] as? NSNumber)?.doubleValue,
                  let kRaw = (row[2] as? NSNumber)?.intValue,
                  let kind = SnapKind(rawValue: kRaw)
            else { continue }
            parsed.append(CADSnapPoint(x: x, y: y, kind: kind))
        }
        return CADSnapIndex(points: parsed)
    }

    func auditDrawing(
        fileURL: URL,
        layout: String = "auto",
        customBinaryPath: String = "",
        shxDir: String = ""
    ) async throws -> [CADAuditFinding] {
        guard let bin = resolveBinaryPath(customPath: customBinaryPath) else {
            throw CADEngineError.binaryNotFound
        }
        var args = ["audit", fileURL.path, "--domain", "mcad", "--json"]
        if layout != "auto" && layout != "all" && !layout.isEmpty {
            args.append(contentsOf: ["--layout", layout])
        }
        let (stdout, _) = try await runProcess(executable: bin, arguments: args, shxDir: shxDir)
        guard let data = stdout.data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else {
            return []
        }

        var findings: [CADAuditFinding] = []
        if let dimAnoms = root["dim_anomalies"] as? [[String: Any]] {
            for (idx, row) in dimAnoms.enumerated() {
                let shown = (row["display_text"] as? String) ?? (row["text"] as? String) ?? "未知标注"
                let meas = (row["measured_value"] as? NSNumber)?.doubleValue ?? (row["measured"] as? NSNumber)?.doubleValue
                let delta = (row["mismatch_delta"] as? NSNumber)?.doubleValue
                var detail = "标注文本：\(shown)"
                if let meas { detail += String(format: "，实测几何：%.2f", meas) }
                if let delta { detail += String(format: "（偏差 %.2f）", delta) }
                findings.append(CADAuditFinding(
                    id: "dim_\(idx)",
                    title: "疑似修改/失真标注",
                    detail: detail,
                    severity: "warning"
                ))
            }
        }
        if let anchorCount = (root["dim_anchor_anomalies_total"] as? Int), anchorCount > 0 {
            findings.append(CADAuditFinding(
                id: "anchor_total",
                title: "尺寸引线锚点偏离",
                detail: "检测到 \(anchorCount) 处尺寸界线/锚点未精确落在线段端点上。",
                severity: "info"
            ))
        }
        if let health = root["health"] as? [String: Any],
           let issues = health["findings"] as? [[String: Any]] {
            for (idx, row) in issues.prefix(20).enumerated() {
                let msg = (row["message"] as? String) ?? (row["title"] as? String) ?? ""
                let sev = (row["severity"] as? String) ?? "info"
                if !msg.isEmpty {
                    findings.append(CADAuditFinding(
                        id: "health_\(idx)",
                        title: (row["code"] as? String) ?? "规范检查项",
                        detail: msg,
                        severity: sev
                    ))
                }
            }
        }
        return findings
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

        let cacheKeyRaw = "v2|\(fileURL.standardizedFileURL.path)|\(mtime)|\(fsize)|\(theme.rawValue)|\(splitFrames)|\(layout)|\(layer ?? "")|\(showGrid)|\(shxDir)"
        let digest = SHA256.hash(data: Data(cacheKeyRaw.utf8)).prefix(12).map { String(format: "%02x", $0) }.joined()
        let jobDir = cacheRoot.appendingPathComponent(digest, isDirectory: true)
        try? FileManager.default.createDirectory(at: jobDir, withIntermediateDirectories: true)

        let cachedPDF = jobDir.appendingPathComponent("render.pdf")
        let cachedMetaURL = jobDir.appendingPathComponent("meta.json")
        if FileManager.default.fileExists(atPath: cachedPDF.path),
           let metaData = try? Data(contentsOf: cachedMetaURL),
           let meta = try? JSONDecoder().decode(CachedRenderMeta.self, from: metaData),
           !meta.pageMappings.isEmpty {
            return CADRenderOutput(
                pdfURL: cachedPDF,
                pageCount: meta.pageCount,
                frameModeUsed: meta.frameModeUsed,
                pageMappings: meta.pageMappings,
                degradedReasons: meta.degradedReasons
            )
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

                    let doc = PDFDocument(url: cachedPDF)
                    var frameCount = doc?.pageCount ?? 1
                    var degraded: [String] = []
                    var mappings: [CADPageMapping] = []

                    if let data = stdout.data(using: .utf8),
                       let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                        frameCount = (obj["frame_count"] as? Int) ?? frameCount
                        degraded = (obj["pdf_degraded_reasons"] as? [String]) ?? []
                        if let items = obj["items"] as? [[String: Any]] {
                            for (idx, row) in items.enumerated() {
                                let bb = (row["padded_bbox"] as? [NSNumber]) ?? (row["bbox"] as? [NSNumber])
                                if let bb, bb.count == 4 {
                                    let mediaBox = doc?.page(at: idx)?.bounds(for: .mediaBox) ?? CGRect(x: 0, y: 0, width: 1190.55, height: 841.89)
                                    mappings.append(CADPageMapping(
                                        pageIndex: idx,
                                        widthPt: Double(mediaBox.width),
                                        heightPt: Double(mediaBox.height),
                                        cadMinX: bb[0].doubleValue,
                                        cadMinY: bb[1].doubleValue,
                                        cadMaxX: bb[2].doubleValue,
                                        cadMaxY: bb[3].doubleValue
                                    ))
                                }
                            }
                        }
                    }

                    let meta = CachedRenderMeta(pageCount: frameCount, frameModeUsed: true, pageMappings: mappings, degradedReasons: degraded)
                    if let encoded = try? JSONEncoder().encode(meta) {
                        try? encoded.write(to: cachedMetaURL, options: .atomic)
                    }
                    return CADRenderOutput(pdfURL: cachedPDF, pageCount: frameCount, frameModeUsed: true, pageMappings: mappings, degradedReasons: degraded)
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
        var mappings: [CADPageMapping] = []
        if let data = stdout.data(using: .utf8),
           let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            pageCount = (obj["total_pages"] as? Int) ?? 1
            degraded = (obj["degraded_reasons"] as? [String]) ?? []
            if let pages = obj["pages"] as? [[String: Any]] {
                for (idx, p) in pages.enumerated() {
                    if let w = (p["width_pt"] as? NSNumber)?.doubleValue,
                       let h = (p["height_pt"] as? NSNumber)?.doubleValue,
                       let bb = p["bbox"] as? [NSNumber], bb.count == 4 {
                        mappings.append(CADPageMapping(
                            pageIndex: idx,
                            widthPt: w,
                            heightPt: h,
                            cadMinX: bb[0].doubleValue,
                            cadMinY: bb[1].doubleValue,
                            cadMaxX: bb[2].doubleValue,
                            cadMaxY: bb[3].doubleValue
                        ))
                    }
                }
            }
        }

        let meta = CachedRenderMeta(pageCount: pageCount, frameModeUsed: false, pageMappings: mappings, degradedReasons: degraded)
        if let encoded = try? JSONEncoder().encode(meta) {
            try? encoded.write(to: cachedMetaURL, options: .atomic)
        }
        return CADRenderOutput(pdfURL: cachedPDF, pageCount: pageCount, frameModeUsed: false, pageMappings: mappings, degradedReasons: degraded)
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

    private func jsStringLiteral(_ str: String) -> String {
        if let data = try? JSONSerialization.data(withJSONObject: [str]),
           let arr = String(data: data, encoding: .utf8),
           arr.count >= 2 {
            return String(arr.dropFirst().dropLast())
        }
        return "\"\(str)\""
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

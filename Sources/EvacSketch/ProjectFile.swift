import AppKit
import CoreGraphics
import CryptoKit
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

enum FileKind {
    static let evacuation = UTType(filenameExtension: "evac") ?? UTType(exportedAs: "org.evacsketch.project", conformingTo: .archive)

    static func isProjectURL(_ url: URL) -> Bool {
        url.isFileURL && url.pathExtension.caseInsensitiveCompare("evac") == .orderedSame
    }

    static func safeStem(_ name: String, fallback: String) -> String {
        let disallowed = CharacterSet(charactersIn: "/:\\").union(.controlCharacters)
        let safe = name.components(separatedBy: disallowed).joined(separator: "-")
            .trimmingCharacters(in: CharacterSet(charactersIn: ". "))
        return safe.isEmpty ? fallback : safe
    }
}

enum ProjectFileError: LocalizedError {
    case invalidArchive, oversized, invalidImage, invalidPDF, invalidPNG

    var errorDescription: String? {
        switch self {
        case .invalidArchive: "无法打开此 .evac 工程，请选取原型保存的工程文件。"
        case .oversized: "选取的文件超出了原型支持的大小。"
        case .invalidImage: "无法读取此底图，请选取有效的 JPG 或 PNG 图片。"
        case .invalidPDF: "无法创建 PDF。请选择可写入的位置。"
        case .invalidPNG: "无法创建 PNG。请选择可写入的位置。"
        }
    }
}

enum ProjectFile {
    private static let metadataLimit = 64 * 1024 * 1024
    static let imageLimit = 24 * 1024 * 1024
    private static let multiSheetVersion = 4
    private static let routeBranchesVersion = 5
    private static let sharedRiskTitleVersion = 6
    private static let independentRiskTitleVersion = 7
    private static let customNoticeSizeVersion = 8
    private static let exitArrowVersion = 9
    private static let extraThinRoutesVersion = 10
    private static let compassAndCustomRoutesVersion = 11
    private static let routeRiskVersion = 12

    private struct Version: Decodable { let version: Int }

    private struct ArchivedSheet: Codable {
        let id: UUID
        let name: String
        let project: Project
        let overviewHighlight: OverviewHighlight?
        let hasReference: Bool

        init(_ sheet: PlanSheet) {
            id = sheet.id
            name = sheet.name
            project = sheet.snapshot.project
            overviewHighlight = sheet.overviewHighlight
            hasReference = sheet.snapshot.baseData != nil
        }

        var referenceName: String { "reference-\(id.uuidString.lowercased()).image" }

        func read(from url: URL) throws -> PlanSheet {
            let cleaned = PlanSheet.cleanedName(name)
            guard !cleaned.isEmpty, project.safeToOpen(), overviewHighlight?.isValid != false else {
                throw ProjectFileError.invalidArchive
            }
            let data = hasReference ? try ProjectFile.unzip(referenceName, from: url, limit: ProjectFile.imageLimit) : nil
            let snapshot = try ProjectFile.snapshot(project, data: data)
            return PlanSheet(id: id, name: cleaned, snapshot: snapshot, overviewHighlight: overviewHighlight)
        }
    }

    private struct Manifest: Codable {
        let version: Int
        let overview: ArchivedSheet
        let evacuations: [ArchivedSheet]
        let activeID: UUID
        let name: String?
        let defaultFormat: DefaultSheetFormat?
        let lastEditedID: UUID?
    }

    static func read(_ url: URL) throws -> ProjectBook {
        let raw = try unzip("project.json", from: url, limit: metadataLimit)
        let decoder = JSONDecoder()
        guard let version = try? decoder.decode(Version.self, from: raw).version else {
            throw ProjectFileError.invalidArchive
        }
        if (multiSheetVersion...routeRiskVersion).contains(version) {
            guard let manifest = try? decoder.decode(Manifest.self, from: raw) else { throw ProjectFileError.invalidArchive }
            let ids = [manifest.overview.id] + manifest.evacuations.map(\.id)
            guard Set(ids).count == ids.count else { throw ProjectFileError.invalidArchive }
            var overview = try manifest.overview.read(from: url)
            overview.name = ProjectBook.overviewName
            overview.overviewHighlight = nil
            let evacuations = try manifest.evacuations.map { entry in
                var sheet = try entry.read(from: url)
                if version == sharedRiskTitleVersion {
                    var project = sheet.snapshot.project
                    for (risk, evacuation) in [(TitleField.riskDate, TitleField.date), (.riskRevision, .revision)]
                    where project.title[risk.rawValue] == nil {
                        project.title[risk.rawValue] = project.title[evacuation.rawValue]
                    }
                    sheet.snapshot.project = project
                }
                return sheet
            }
            let name = manifest.name.map(PlanSheet.cleanedName).flatMap { $0.isEmpty ? nil : $0 }
            let lastEdited = manifest.defaultFormat == nil ? (manifest.lastEditedID ?? manifest.activeID) : manifest.lastEditedID
            return ProjectBook(overview: overview, evacuations: evacuations, activeID: manifest.activeID,
                               name: name, defaultFormat: manifest.defaultFormat, lastEditedID: lastEdited)
        }
        guard (1...3).contains(version), let project = try? decoder.decode(Project.self, from: raw),
              project.safeToOpen() else { throw ProjectFileError.invalidArchive }

        let data = try unzip("reference.image", from: url, limit: imageLimit, optional: true)
        let legacy = ProjectBook(single: try snapshot(project, data: data.isEmpty ? nil : data))
        // The old archive has no page IDs. Stable IDs let local tab history survive reopening it.
        let digest = Array(SHA256.hash(data: raw))
        func id(at i: Int) -> UUID {
            UUID(uuid: (digest[i], digest[i + 1], digest[i + 2], digest[i + 3],
                        digest[i + 4], digest[i + 5], digest[i + 6], digest[i + 7],
                        digest[i + 8], digest[i + 9], digest[i + 10], digest[i + 11],
                        digest[i + 12], digest[i + 13], digest[i + 14], digest[i + 15]))
        }
        var overview = legacy.overview
        var floor = legacy.activeSheet
        overview.id = id(at: 0)
        floor.id = id(at: 16)
        return ProjectBook(overview: overview, evacuations: [floor], activeID: floor.id,
                           defaultFormat: legacy.defaultFormat, lastEditedID: legacy.lastEditedID == nil ? nil : floor.id)
    }

    private static func snapshot(_ project: Project, data: Data?) throws -> Snapshot {
        let image = data.flatMap(NSImage.init(data:))
        guard data == nil || image != nil else { throw ProjectFileError.invalidImage }
        return Snapshot(project: project.upgraded(referenceSize: image?.size), baseData: data)
    }

    static func write(_ book: ProjectBook, to url: URL) throws {
        let scratch = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: scratch) }

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        let overview = ArchivedSheet(book.overview)
        let evacuations = book.evacuations.map(ArchivedSheet.init)
        let sheets = [overview] + evacuations
        let hasRouteBranches = sheets.contains { sheet in
            sheet.project.marks.contains { $0.routeBranches != nil }
        }
        let version: Int
        if sheets.contains(where: { $0.project.marks.contains(where: \.hasRouteRisk) }) {
            version = routeRiskVersion
        } else if sheets.contains(where: { sheet in
            sheet.project.marks.contains { $0.tool == .northArrow || $0.customRouteMultiplier != nil }
        }) {
            version = compassAndCustomRoutesVersion
        } else if sheets.contains(where: { $0.project.marks.contains(where: { $0.routeWeight == .extraThin }) }) {
            version = extraThinRoutesVersion
        } else if sheets.contains(where: { $0.project.marks.contains(where: \.hasExitArrow) }) {
            version = exitArrowVersion
        } else if sheets.contains(where: { $0.project.effectiveNoticeTextHeight != Project.defaultNoticeTextHeight }) {
            version = customNoticeSizeVersion
        } else if sheets.contains(where: { $0.project.hasRiskData }) {
            version = independentRiskTitleVersion
        } else {
            version = hasRouteBranches ? routeBranchesVersion : multiSheetVersion
        }
        let manifest = Manifest(version: version,
                                overview: overview, evacuations: evacuations, activeID: book.activeID,
                                name: book.name, defaultFormat: book.defaultFormat, lastEditedID: book.lastEditedID)
        let raw = try encoder.encode(manifest)
        guard raw.count <= metadataLimit else { throw ProjectFileError.oversized }
        try raw.write(to: scratch.appendingPathComponent("project.json"))
        var content = ["project.json"]
        for (sheet, entry) in zip([book.overview] + book.evacuations, [manifest.overview] + manifest.evacuations) {
            guard let image = sheet.snapshot.baseData else { continue }
            guard image.count <= imageLimit else { throw ProjectFileError.oversized }
            try image.write(to: scratch.appendingPathComponent(entry.referenceName))
            content.append(entry.referenceName)
        }

        let archive = scratch.appendingPathComponent("out.zip")
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
        process.currentDirectoryURL = scratch
        process.arguments = ["-q", archive.path] + content
        process.standardInput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw ProjectFileError.invalidArchive }
        try Data(contentsOf: archive, options: .mappedIfSafe).write(to: url, options: .atomic)
    }

    static func image(_ url: URL) throws -> Data {
        let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize
        guard let size, size <= imageLimit else { throw ProjectFileError.oversized }
        let data = try Data(contentsOf: url)
        guard data.count <= imageLimit else { throw ProjectFileError.oversized }
        guard let image = NSImage(data: data), image.isValid, image.size.width > 0, image.size.height > 0 else {
            throw ProjectFileError.invalidImage
        }
        return data
    }

    private static func unzip(_ name: String, from archive: URL, limit: Int, optional: Bool = false) throws -> Data {
        let pipe = Pipe()
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
        process.arguments = ["-p", archive.path, name]
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        try process.run()
        var data = Data()
        let handle = pipe.fileHandleForReading
        defer { try? handle.close() }

        while let part = try handle.read(upToCount: 64 * 1024), !part.isEmpty {
            guard data.count + part.count <= limit else {
                if process.isRunning { process.terminate() }
                process.waitUntilExit()
                throw ProjectFileError.oversized
            }
            data.append(part)
        }
        process.waitUntilExit()
        if optional && process.terminationStatus == 11 && data.isEmpty { return Data() }
        guard process.terminationStatus == 0, !data.isEmpty else { throw ProjectFileError.invalidArchive }
        return data
    }
}

@MainActor
enum PlanPDF {
    static func write(_ plan: PaperView, to url: URL) throws {
        try write([plan], to: url)
    }

    static func write<Plans: Collection>(_ plans: Plans, to url: URL) throws where Plans.Element == PaperView {
        guard let first = plans.first else { throw ProjectFileError.invalidPDF }
        let data = NSMutableData()
        guard let consumer = CGDataConsumer(data: data) else { throw ProjectFileError.invalidPDF }
        let metadata = [kCGPDFContextTitle as String: first.mode.title] as CFDictionary
        guard let pdf = CGContext(consumer: consumer, mediaBox: nil, metadata) else { throw ProjectFileError.invalidPDF }
        var rendered = 0
        for plan in plans {
            let millimeters = plan.project.paper.dimensions(portrait: plan.project.portrait)
            let factor: CGFloat = 72 / 25.4
            let size = CGSize(width: millimeters.width * factor, height: millimeters.height * factor)
            var box = CGRect(origin: .zero, size: size)
            let mediaBox = withUnsafeBytes(of: &box) { Data($0) }
            let paper = plan.frame(width: size.width, height: size.height).environment(\.colorScheme, .light)
            let renderer = ImageRenderer(content: paper)
            renderer.proposedSize = ProposedViewSize(size)
            renderer.render { _, draw in
                pdf.beginPDFPage([kCGPDFContextMediaBox as String: mediaBox] as CFDictionary)
                draw(pdf)
                pdf.endPDFPage()
                rendered += 1
            }
        }
        pdf.closePDF()
        guard rendered == plans.count else { throw ProjectFileError.invalidPDF }
        try (data as Data).write(to: url, options: .atomic)
    }
}

private extension PlanMode {
    var exportSuffix: String { self == .risk ? " - " + rawValue : "" }
}

extension PlanSheet {
    var hasMultiplePositionMarkers: Bool {
        snapshot.project.marks.lazy.filter { $0.tool == .you }.prefix(2).count == 2
    }

    func positionVariants(in mode: PlanMode) -> [(id: UUID, stem: String)] {
        let project = snapshot.project
        let markers = project.marks.filter { $0.tool == .you }
        guard markers.count > 1 else { return [] }
        let facility = FileKind.safeStem(project[.facility], fallback: "设施")
        let floor = FileKind.safeStem(project[.floor], fallback: name)
        let suffix = mode.exportSuffix
        let maximumStemBytes = 225
        let componentBytes = min(72, (maximumStemBytes - suffix.utf8.count - 2) / 3)
        return markers.enumerated().map { index, marker in
            let position = FileKind.safeStem(marker.text ?? "", fallback: "点位\(index + 1)")
            let components = [facility, floor, position]
            let full = components.joined(separator: "-") + suffix
            guard full.utf8.count > maximumStemBytes else { return (marker.id, full) }
            let shortened = zip(components, ["设施", "楼层", "点位\(index + 1)"]).map { component, fallback in
                var result = ""
                for character in component {
                    guard result.utf8.count + String(character).utf8.count <= componentBytes else { break }
                    result.append(character)
                }
                return result.isEmpty ? fallback : result
            }
            return (marker.id, shortened.joined(separator: "-") + suffix)
        }
    }

    func keepingPosition(_ id: UUID) -> PlanSheet {
        var sheet = self
        sheet.snapshot.project.marks.removeAll { $0.tool == .you && $0.id != id }
        return sheet
    }
}


enum PlanFormat: String, CaseIterable, Identifiable {
    case pdf, svg, png
    var id: Self { self }
    var title: String { self == .png ? "PNG（300 DPI）" : rawValue.uppercased() }

    func fileStem(_ name: String, mode: PlanMode = .evacuation) -> String {
        let name = FileKind.safeStem(name, fallback: mode == .risk ? "楼层图纸" : "疏散图")
        return name + mode.exportSuffix
    }

    var contentType: UTType {
        switch self {
        case .pdf: .pdf
        case .svg: .svg
        case .png: .png
        }
    }

    @MainActor
    func write(_ sheet: PlanSheet, overview: OverviewArtwork?, mode: PlanMode = .evacuation,
               includePositionMarkers: Bool = true, to url: URL) throws {
        if self == .pdf, includePositionMarkers {
            let variants = sheet.positionVariants(in: mode)
            if !variants.isEmpty {
                let plans = variants.lazy.map { drawing(sheet.keepingPosition($0.id), overview: overview, mode: mode) }
                try PlanPDF.write(plans, to: url)
                return
            }
        }
        try write(drawing(sheet, overview: overview, mode: mode, includePositionMarkers: includePositionMarkers), to: url)
    }

    @MainActor
    private func drawing(_ sheet: PlanSheet, overview: OverviewArtwork?, mode: PlanMode,
                         includePositionMarkers: Bool = true) -> PaperView {
        let snapshot = sheet.snapshot
        var project = snapshot.project
        var sitePlan = overview
        if !includePositionMarkers {
            project.marks.removeAll { $0.tool == .you }
            if let overview, overview.project.marks.contains(where: { $0.tool == .you }) {
                var site = overview.project
                site.marks.removeAll { $0.tool == .you }
                sitePlan = OverviewArtwork(project: site)
            }
        }
        return PaperView(project: project, reference: snapshot.baseData.flatMap(NSImage.init(data:)),
                         overviewArtwork: sitePlan, overviewHighlight: sheet.overviewHighlight, mode: mode)
    }

    @MainActor
    func write(_ sheets: [PlanSheet], overview: OverviewArtwork?, mode: PlanMode = .evacuation,
               includePositionMarkers: Bool = true, in directory: URL) throws -> [URL] {
        let manager = FileManager.default
        let staging = directory.appendingPathComponent(".evac-export-\(UUID().uuidString)", isDirectory: true)
        try manager.createDirectory(at: staging, withIntermediateDirectories: false)
        defer { try? manager.removeItem(at: staging) }

        let jobs: [(sheet: PlanSheet, marker: UUID?, stem: String)] = sheets.flatMap { sheet in
            let variants = includePositionMarkers && self != .pdf ? sheet.positionVariants(in: mode) : []
            return variants.isEmpty ? [(sheet, nil, fileStem(sheet.name, mode: mode))] : variants.map { (sheet, $0.id, $0.stem) }
        }
        let staged = try jobs.enumerated().map { index, job in
            let file = staging.appendingPathComponent("\(index).\(rawValue)")
            let sheet = job.marker.map { job.sheet.keepingPosition($0) } ?? job.sheet
            try write(sheet, overview: overview, mode: mode, includePositionMarkers: includePositionMarkers, to: file)
            return (file, job.stem)
        }
        var exported: [URL] = []
        do {
            for (file, stem) in staged {
                var suffix = 1
                while true {
                    let name = suffix == 1 ? stem : "\(stem) (\(suffix))"
                    let target = directory.appendingPathComponent(name).appendingPathExtension(rawValue)
                    if !manager.fileExists(atPath: target.path) {
                        do {
                            try manager.moveItem(at: file, to: target)
                            exported.append(target)
                            break
                        } catch where manager.fileExists(atPath: target.path) {
                            // An existing file keeps its name, including one created during export.
                        }
                    }
                    suffix += 1
                }
            }
        } catch {
            for file in exported { try? manager.removeItem(at: file) }
            throw error
        }
        return exported
    }

    @MainActor
    func write(_ project: Project, reference: NSImage?, to url: URL) throws {
        try write(PaperView(project: project, reference: reference), to: url)
    }

    @MainActor
    private func write(_ plan: PaperView, to url: URL) throws {
        let project = plan.project
        let physical = project.paper.dimensions(portrait: project.portrait)
        switch self {
        case .pdf:
            try PlanPDF.write(plan, to: url)
        case .svg:
            let view = PaperGeometry(portrait: project.portrait).size
            let svg = SVGPage(millimeters: physical, view: view)
            plan.draw(PlanCanvas(svg: svg), size: view)
            try svg.save(to: url, title: plan.mode.title)
        case .png:
            let pointsPerMillimeter: CGFloat = 72 / 25.4
            let size = CGSize(width: physical.width * pointsPerMillimeter, height: physical.height * pointsPerMillimeter)
            let imageView = plan
                .frame(width: size.width, height: size.height)
                .environment(\.colorScheme, .light)
            let renderer = ImageRenderer(content: imageView)
            renderer.proposedSize = ProposedViewSize(size)
            renderer.scale = 300 / 72
            guard let image = renderer.cgImage else { throw ProjectFileError.invalidPNG }
            try PlanPNG.data(for: image).write(to: url, options: .atomic)
        }
    }
}

enum PlanPNG {
    static func data(for image: CGImage) throws -> Data {
        let buffer = NSMutableData()
        guard let target = CGImageDestinationCreateWithData(buffer, UTType.png.identifier as CFString, 1, nil) else {
            throw ProjectFileError.invalidPNG
        }
        let properties = [kCGImagePropertyDPIWidth: 300, kCGImagePropertyDPIHeight: 300] as CFDictionary
        CGImageDestinationAddImage(target, image, properties)
        guard CGImageDestinationFinalize(target) else { throw ProjectFileError.invalidPNG }
        return buffer as Data
    }
}

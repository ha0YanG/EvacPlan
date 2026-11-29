import AppKit
import Foundation
import ImageIO

enum SafetySignCategory: String, CaseIterable, Identifiable {
    case prohibition = "禁止标志", warning = "警告标志", mandatory = "指令标志", information = "提示标志"
    var id: Self { self }
}

struct SafetySign: Identifiable {
    let id: String
    let name: String
    let category: SafetySignCategory
    let url: URL
}

enum SafetySignLayout: String, Codable, CaseIterable {
    case row, column, twoRows, twoColumns

    var next: Self {
        switch self {
        case .row: .column
        case .column: .twoRows
        case .twoRows: .twoColumns
        case .twoColumns: .row
        }
    }

    var title: String {
        switch self {
        case .row: "从左到右"
        case .column: "从上到下"
        case .twoRows: "2 行多列"
        case .twoColumns: "2 列多行"
        }
    }

    func cell(for index: Int) -> (column: Int, row: Int) {
        switch self {
        case .row: (index, 0)
        case .column: (0, index)
        case .twoRows: (index / 2, index % 2)
        case .twoColumns: (index % 2, index / 2)
        }
    }
}

@MainActor
final class SafetySignLibrary {
    static let shared = SafetySignLibrary()
    let signs: [SafetySign]
    private let signsByID: [String: SafetySign]
    private let images = NSCache<NSString, NSImage>()

    private init() {
        let root: URL?
        #if SWIFT_PACKAGE
        root = Bundle.module.resourceURL?.appendingPathComponent("SafetySigns", isDirectory: true)
        #elseif DEBUG
        root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("Resources/SafetySigns", isDirectory: true)
        #else
        root = Bundle.main.resourceURL?.appendingPathComponent("SafetySigns", isDirectory: true)
        #endif
        let entries = SafetySignCategory.allCases.flatMap { category -> [SafetySign] in
            let folder = root?.appendingPathComponent(category.rawValue, isDirectory: true)
            let files = folder.flatMap {
                try? FileManager.default.contentsOfDirectory(at: $0, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])
            } ?? []
            return files.filter { $0.pathExtension.lowercased() == "png" }.sorted {
                $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending
            }.map { file in
                let stem = file.deletingPathExtension().lastPathComponent
                let name = stem.replacingOccurrences(of: #"^\d+-\d+\s*"#, with: "", options: .regularExpression)
                return SafetySign(id: category.rawValue + "/" + file.lastPathComponent,
                                  name: name.isEmpty ? stem : name, category: category, url: file)
            }
        }
        signs = entries
        signsByID = Dictionary(uniqueKeysWithValues: entries.map { ($0.id, $0) })
        images.totalCostLimit = 38 * 1024 * 1024
    }

    func sign(_ id: String) -> SafetySign? { signsByID[id] }

    func search(_ query: String, category: SafetySignCategory?) -> [SafetySign] {
        let terms = query.split(whereSeparator: \.isWhitespace)
        return signs.filter { sign in
            (category == nil || category == sign.category) && terms.allSatisfy { term in
                sign.id.localizedCaseInsensitiveContains(term)
            }
        }
    }

    func image(for id: String) -> NSImage? {
        if let image = images.object(forKey: id as NSString) { return image }
        guard let entry = signsByID[id],
              let source = CGImageSourceCreateWithURL(entry.url as CFURL, nil),
              let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true,
                  kCGImageSourceThumbnailMaxPixelSize: 512
              ] as CFDictionary) else { return nil }
        let image = NSImage(cgImage: thumbnail, size: NSSize(width: thumbnail.width, height: thumbnail.height))
        images.setObject(image, forKey: id as NSString, cost: thumbnail.bytesPerRow * thumbnail.height)
        return image
    }
}

extension Mark {
    var safetySignPlacements: [(String, CGPoint)] {
        let step = max(10, height * 2) + 4
        let layout = safetySignLayout ?? .row
        return (safetySigns ?? []).enumerated().map { index, id in
            let cell = layout.cell(for: index)
            return (id, CGPoint(x: CGFloat(cell.column) * step, y: CGFloat(cell.row) * step))
        }
    }

    var safetySignBounds: CGRect {
        safetySignPlacements.reduce(.null) { bounds, item in
            bounds.union(CGRect(x: item.1.x - height, y: item.1.y - height, width: height * 2, height: height * 2))
        }
    }

    var validSafetySigns: Bool {
        guard tool == .riskSign else { return safetySigns == nil && safetySignLayout == nil }
        guard let safetySigns, (1...256).contains(safetySigns.count), points.count == 1,
              (5...100).contains(height) else { return false }
        return safetySigns.allSatisfy { !$0.isEmpty && $0.utf8.count <= 512 }
    }
}

extension Project {
    func hitSafetySign(at point: CGPoint, tolerance: CGFloat) -> Mark? {
        marks.last { mark in
            guard mark.tool == .riskSign, let origin = mark.points.first else { return false }
            let local = (point - origin).rotated(by: angle * .pi / 180)
            return mark.safetySignBounds.insetBy(dx: -tolerance * 0.6, dy: -tolerance * 0.6).contains(local)
        }
    }
}

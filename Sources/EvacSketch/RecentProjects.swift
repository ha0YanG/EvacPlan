import AppKit
import SwiftUI

struct RecentProject: Codable, Equatable, Identifiable {
    var path: String
    var name: String
    var sheetNames: [String]
    var evacuationCount: Int
    var modifiedAt: Date
    var thumbnail: Data?
    var thumbnailModifiedAt: Date
    var overviewID: UUID
    var lastViewedID: UUID

    var id: String { path }
    var url: URL { URL(fileURLWithPath: path) }

    var subtitle: String {
        let calendar = Calendar.current
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        let date: String
        if calendar.isDateInToday(modifiedAt) || calendar.isDateInYesterday(modifiedAt) {
            formatter.dateFormat = "HH:mm"
            let prefix = calendar.isDateInToday(modifiedAt) ? "今天" : "昨天"
            date = prefix + " " + formatter.string(from: modifiedAt)
        } else {
            let year = calendar.component(.year, from: modifiedAt) == calendar.component(.year, from: Date())
            formatter.dateFormat = year ? "M月d日 HH:mm" : "yyyy年M月d日 HH:mm"
            date = formatter.string(from: modifiedAt)
        }
        return "\(evacuationCount) 张疏散图 + 总图 · \(date)"
    }
}

@MainActor
final class RecentProjects: ObservableObject {
    private struct Index: Codable { let projects: [RecentProject] }

    static let shared = RecentProjects(indexURL: FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("EvacSketch", isDirectory: true)
        .appendingPathComponent("recent-projects.json"))

    @Published private(set) var projects: [RecentProject] = []
    @Published private(set) var missingPaths: Set<String> = []
    @Published private(set) var error: String?
    private let indexURL: URL

    init(indexURL: URL) {
        self.indexURL = indexURL
        guard FileManager.default.fileExists(atPath: indexURL.path) else { return }
        do {
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .millisecondsSince1970
            let index = try decoder.decode(Index.self, from: Data(contentsOf: indexURL))
            var seen = Set<String>()
            projects = index.projects.filter { $0.path.hasPrefix("/") && seen.insert($0.path).inserted }
            refresh()
        } catch {
            self.error = "无法读取最近项目记录。"
        }
    }

    static func path(for url: URL) -> String { url.standardizedFileURL.path }

    func search(_ query: String) -> [RecentProject] {
        let terms = query.split(whereSeparator: \.isWhitespace).map(String.init)
        return projects.filter { project in
            terms.allSatisfy { term in
                project.name.localizedStandardContains(term) || project.sheetNames.contains { $0.localizedStandardContains(term) }
            }
        }
    }

    func refresh() {
        var available = Set<String>()
        let refreshed = projects.map { item in
            guard let date = Self.modificationDate(for: item.url) else { return item }
            available.insert(item.path)
            guard !Self.sameTimestamp(item.modifiedAt, date) else { return item }
            var updated = item
            updated.modifiedAt = date
            return updated
        }
        updateMissing(Set(refreshed.map(\.path)).subtracting(available))
        if Self.sorted(refreshed) != projects { store(refreshed) }
    }

    func resume(_ book: ProjectBook, at url: URL, previousPath: String? = nil) -> ProjectBook {
        let path = Self.path(for: url)
        let choices = [previousPath, path].compactMap { $0 }
        for choice in choices {
            guard let record = projects.first(where: { $0.path == choice && $0.overviewID == book.overview.id }),
                  book.sheet(id: record.lastViewedID) != nil else { continue }
            var resumed = book
            resumed.activeID = record.lastViewedID
            return resumed
        }
        return book
    }

    func record(_ book: ProjectBook, at url: URL, replacing previousPath: String? = nil, saved: Bool = false) {
        let path = Self.path(for: url)
        let previous = projects.first { $0.path == path || $0.path == previousPath }
        let date = Self.modificationDate(for: url) ?? previous?.modifiedAt ?? Date()
        let canReuse = !saved && previous.map {
            $0.overviewID == book.overview.id && Self.sameTimestamp($0.thumbnailModifiedAt, date)
        } == true
        let thumbnail = canReuse ? previous?.thumbnail : Self.thumbnail(for: book)
        let record = RecentProject(path: path, name: book.name ?? url.deletingPathExtension().lastPathComponent,
                                   sheetNames: [book.overview.name] + book.evacuations.map(\.name),
                                   evacuationCount: book.evacuations.count, modifiedAt: date, thumbnail: thumbnail,
                                   thumbnailModifiedAt: date, overviewID: book.overview.id, lastViewedID: book.activeID)
        store(projects.filter { $0.path != path && $0.path != previousPath } + [record])
        updateMissing(missingPaths.subtracting([path, previousPath].compactMap { $0 }))
    }

    func remember(_ sheet: UUID, at url: URL, book: ProjectBook) {
        guard book.sheet(id: sheet) != nil else { return }
        let path = Self.path(for: url)
        guard let index = projects.firstIndex(where: { $0.path == path && $0.overviewID == book.overview.id }),
              projects[index].lastViewedID != sheet else { return }
        var updated = projects
        updated[index].lastViewedID = sheet
        store(updated)
    }

    func remove(_ project: RecentProject) {
        store(projects.filter { $0.path != project.path })
        updateMissing(missingPaths.subtracting([project.path]))
    }

    static func modificationDate(for url: URL) -> Date? {
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .contentModificationDateKey]
        let unCachedURL = URL(fileURLWithPath: url.path).resolvingSymlinksInPath()
        guard let result = try? unCachedURL.resourceValues(forKeys: keys), result.isRegularFile == true else { return nil }
        return result.contentModificationDate
    }

    private static func sorted(_ projects: [RecentProject]) -> [RecentProject] {
        projects.sorted {
            if $0.modifiedAt != $1.modifiedAt { return $0.modifiedAt > $1.modifiedAt }
            return $0.path < $1.path
        }
    }

    private static func sameTimestamp(_ first: Date, _ second: Date) -> Bool {
        // JSON and filesystem timestamps can round in opposite directions at sub-millisecond precision.
        abs(first.timeIntervalSince(second)) < 0.000_001
    }

    private func updateMissing(_ paths: Set<String>) {
        if missingPaths != paths { missingPaths = paths }
    }

    private func store(_ updated: [RecentProject]) {
        let sorted = Self.sorted(updated)
        projects = sorted
        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
            encoder.dateEncodingStrategy = .millisecondsSince1970
            let data = try encoder.encode(Index(projects: sorted))
            try FileManager.default.createDirectory(at: indexURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: indexURL, options: .atomic)
            error = nil
        } catch {
            self.error = "无法写入最近项目记录。"
        }
    }

    static func thumbnail(for book: ProjectBook) -> Data? {
        let page = book.previewSheet
        let snapshot = page.snapshot
        let isOverview = page.id == book.overview.id
        let project = snapshot.project
        let size = PaperGeometry(portrait: project.portrait, isOverview: isOverview).size
        let content = PaperView(project: project, reference: snapshot.baseData.flatMap(NSImage.init(data:)),
                                isOverview: isOverview,
                                overviewArtwork: isOverview ? nil : OverviewArtwork(project: book.overview.snapshot.project),
                                overviewHighlight: page.overviewHighlight)
            .frame(width: size.width, height: size.height)
            .environment(\.colorScheme, .light)
        let renderer = ImageRenderer(content: content)
        renderer.proposedSize = ProposedViewSize(size)
        renderer.scale = 512 / max(size.width, size.height)
        guard let image = renderer.cgImage else { return nil }
        return NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
    }
}

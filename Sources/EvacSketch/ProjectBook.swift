import CoreGraphics
import Foundation

struct OverviewHighlight: Codable, Equatable {
    let corners: [CGPoint]

    var isValid: Bool {
        corners.count == 4 && corners.allSatisfy { point in
            point.x.isFinite && point.y.isFinite && abs(point.x) < 1_000_000 && abs(point.y) < 1_000_000
        }
    }
}

struct PlanSheet: Identifiable, Equatable {
    var id = UUID()
    var name: String
    var snapshot: Snapshot
    var overviewHighlight: OverviewHighlight?

    static func cleanedName(_ name: String) -> String {
        String(name.split(whereSeparator: \.isWhitespace).joined(separator: " ").prefix(60))
    }
}

struct DefaultSheetFormat: Codable, Equatable {
    var paper: Paper = .a3
    var portrait = false
}

struct NewProjectSetup {
    static let firstSheetName = "1F 疏散图"

    var name = ""
    var format = DefaultSheetFormat()
    var firstSheetName = ""

    var cleanedName: String { PlanSheet.cleanedName(name) }

    func makeBook() -> ProjectBook? {
        let name = cleanedName
        guard !name.isEmpty else { return nil }
        let firstName = PlanSheet.cleanedName(firstSheetName)
        let floor = PlanSheet(name: firstName.isEmpty ? Self.firstSheetName : firstName,
                              snapshot: Snapshot(project: Project(paper: format.paper, portrait: format.portrait,
                                                                  title: [TitleField.facility.rawValue: name,
                                                                          TitleField.floor.rawValue: firstName.isEmpty ? "1F" : firstName])))
        let overview = PlanSheet(name: ProjectBook.overviewName,
                                 snapshot: Snapshot(project: Project(title: [TitleField.facility.rawValue: name])))
        return ProjectBook(overview: overview, evacuations: [floor], activeID: floor.id, name: name, defaultFormat: format)
    }
}

struct ProjectBook: Equatable {
    static let overviewName = "总平面图"

    var overview: PlanSheet
    var evacuations: [PlanSheet]
    var activeID: UUID
    var name: String?
    var defaultFormat: DefaultSheetFormat
    var lastEditedID: UUID?

    init(overview: PlanSheet, evacuations: [PlanSheet], activeID: UUID?, name: String? = nil,
         defaultFormat: DefaultSheetFormat? = nil, lastEditedID: UUID? = nil) {
        self.overview = overview
        self.evacuations = evacuations
        self.name = name
        let first = evacuations.first?.snapshot.project
        self.defaultFormat = defaultFormat ?? DefaultSheetFormat(paper: first?.paper ?? .a3, portrait: first?.portrait ?? false)
        self.lastEditedID = lastEditedID
        let fallback = evacuations.first?.id ?? overview.id
        self.activeID = activeID ?? fallback
        if sheet(id: self.activeID) == nil { self.activeID = fallback }
        if let lastEditedID, sheet(id: lastEditedID) == nil { self.lastEditedID = nil }
    }

    init(single snapshot: Snapshot) {
        let name = PlanSheet.cleanedName(snapshot.project[.floor])
        var overview = PlanSheet(name: Self.overviewName, snapshot: Snapshot(project: Project()))
        var floor = PlanSheet(name: name.isEmpty ? "疏散图 1" : name, snapshot: snapshot)
        if snapshot.project.sample {
            let building = CGRect(x: 162, y: 166, width: 149, height: 99)
            let other = CGRect(x: 396, y: 155, width: 97, height: 104)
            func shape(_ box: CGRect) -> Mark {
                Mark(tool: .rectangle, points: [box.origin, CGPoint(x: box.maxX, y: box.maxY)], wallWidth: 4)
            }
            overview.snapshot.project.marks = [
                shape(building), shape(other),
                Mark(tool: .label, points: [CGPoint(x: 236, y: 215)], height: 13, text: "A 栋"),
                Mark(tool: .label, points: [CGPoint(x: 443, y: 207)], height: 13, text: "B 栋"),
                Mark(tool: .wall, points: [CGPoint(x: 146, y: 277), CGPoint(x: 528, y: 277)], wallWidth: 3),
                Mark(tool: .wall, points: [CGPoint(x: 146, y: 316), CGPoint(x: 528, y: 316)], wallWidth: 3),
                Mark(tool: .label, points: [CGPoint(x: 331, y: 297)], height: 10, text: "厂区道路"),
                Mark(tool: .assembly, points: [CGPoint(x: 529, y: 206)], height: 16)
            ]
            floor.overviewHighlight = OverviewHighlight(corners: building.insetBy(dx: -7, dy: -7).vertices)
        }
        self.init(overview: overview, evacuations: [floor], activeID: floor.id,
                  lastEditedID: snapshot.project.marks.isEmpty ? nil : floor.id)
    }

    var activeSheet: PlanSheet {
        get { sheet(id: activeID) ?? overview }
        set {
            if activeID == overview.id { overview = newValue }
            else if let index = evacuations.firstIndex(where: { $0.id == activeID }) { evacuations[index] = newValue }
        }
    }

    var isOverview: Bool { activeID == overview.id }

    var previewSheet: PlanSheet {
        if let lastEditedID, let sheet = sheet(id: lastEditedID), !sheet.snapshot.project.marks.isEmpty { return sheet }
        return overview
    }

    func hasChanges(comparedTo original: ProjectBook) -> Bool {
        name != original.name || defaultFormat != original.defaultFormat || overview != original.overview || evacuations != original.evacuations
    }

    func sheet(id: UUID) -> PlanSheet? {
        id == overview.id ? overview : evacuations.first { $0.id == id }
    }
}

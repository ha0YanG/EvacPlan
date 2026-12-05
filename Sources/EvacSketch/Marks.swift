import CoreGraphics
import Foundation

enum RouteWeight: String, Codable, CaseIterable, Identifiable {
    case extraThin = "极细", thin = "细", medium = "中", thick = "粗"
    static let customRange: ClosedRange<Double> = 0.01...100
    var id: Self { self }

    var multiplier: CGFloat {
        switch self {
        case .extraThin: 0.25
        case .thin: 0.5
        case .medium: 1
        case .thick: 1.5
        }
    }
}

enum SignLayout: String, Codable, CaseIterable {
    case row, column, grid

    var next: SignLayout {
        switch self {
        case .row: .column
        case .column: .grid
        case .grid: .row
        }
    }

    var title: String {
        switch self {
        case .row: "横排"
        case .column: "竖排"
        case .grid: "2×2 网格"
        }
    }
}

enum ExitArrowDirection: String, CaseIterable, Codable {
    case none, up, down, left, right

    var title: String {
        switch self {
        case .none: "无箭头"
        case .up: "上箭头"
        case .down: "下箭头"
        case .left: "左箭头"
        case .right: "右箭头"
        }
    }

    // The stored direction is in floor-plan coordinates. These are the menu's
    // directions in the current view, using the nearest quadrant for custom angles.
    func turned(by degrees: Double) -> Self {
        let clockwise: [Self] = [.right, .down, .left, .up]
        guard let index = clockwise.firstIndex(of: self) else { return self }
        let turns = Int((degrees.truncatingRemainder(dividingBy: 360) / 90).rounded())
        return clockwise[(index + turns + 4) % 4]
    }

    func radians(inViewAt degrees: Double) -> CGFloat {
        let direction: Double
        switch self {
        case .none, .right: direction = 0
        case .down: direction = 90
        case .left: direction = 180
        case .up: direction = -90
        }
        return (direction + degrees.truncatingRemainder(dividingBy: 360)) * .pi / 180
    }
}

struct FacilitySign: Codable, Equatable {
    let tool: Tool
    var height: Double
    var exitArrow: ExitArrowDirection?

    var arrowDirection: ExitArrowDirection { tool == .exit ? exitArrow ?? .none : .none }

    var face: CGRect { CGRect(x: -height, y: -height, width: height * 2, height: height * 2) }

    func arrowFrame(at angle: Double) -> CGRect? {
        guard arrowDirection != .none else { return nil }
        let radians = arrowDirection.radians(inViewAt: angle)
        let dx = cos(radians)
        let dy = sin(radians)
        // Move the upright tiles along the direction of travel until their edges touch.
        let distance = face.width / max(abs(dx), abs(dy))
        return face.offsetBy(dx: abs(dx) > 1e-10 ? dx * distance : 0,
                             dy: abs(dy) > 1e-10 ? dy * distance : 0)
    }

    func bounds(at angle: Double) -> CGRect { arrowFrame(at: angle).map { face.union($0) } ?? face }
}

extension Tool {
    var isRoom: Bool { [.rectangle, .ellipse, .room].contains(self) }
    var isDoor: Bool { self == .door || self == .doubleDoor }
    var needsWall: Bool { isDoor || self == .window }
    var isFacilitySign: Bool { isSign && self != .you }
    var isTopLayerSign: Bool { isSign || self == .assembly || self == .signGroup || self == .riskSign }

    var attachmentLength: CGFloat {
        switch self {
        case .door: 26
        case .doubleDoor: 46
        default: 28
        }
    }

    var displayName: String {
        switch self {
        case .door: "单开门"
        case .split: "分割房间"
        case .alarm: "消防手报"
        case .assembly: "应急集合点"
        default: rawValue
        }
    }
}

extension Mark {
    static let positionLabelBounds = CGRect(x: -29, y: -30, width: 58, height: 17)
    var positionLabelScale: CGFloat { height > 0 ? height / 7 : 1 }

    var facilityItems: [FacilitySign] {
        if tool == .signGroup { return signs ?? [] }
        return tool.isFacilitySign || tool == .assembly ? [FacilitySign(tool: tool, height: height, exitArrow: exitArrow)] : []
    }

    var hasExitArrow: Bool { facilityItems.contains { $0.arrowDirection != .none } }

    func symbolPlacements(at angle: Double) -> [(FacilitySign, CGPoint)] {
        let items = facilityItems
        guard items.count > 1 else { return items.map { ($0, .zero) } }
        let radius = CGFloat(items.map(\.height).max() ?? 7)
        let cells: [(column: Int, row: Int)] = items.indices.map { index in
            switch signLayout ?? .row {
            case .row: (index, 0)
            case .column: (0, index)
            case .grid: ((index / 4) * 3 + index % 2, (index % 4) / 2)
            }
        }
        let bounds = items.map { $0.bounds(at: angle) }
        // Keep the original pitch for plain signs. An arrow extends its row or
        // column enough to preserve the gap to adjacent signs.
        func centers(for indices: [Int], minimum: KeyPath<CGRect, CGFloat>, maximum: KeyPath<CGRect, CGFloat>) -> [CGFloat] {
            let count = (indices.max() ?? 0) + 1
            var leading = Array(repeating: radius, count: count)
            var trailing = leading
            for (index, frame) in zip(indices, bounds) {
                leading[index] = max(leading[index], -frame[keyPath: minimum])
                trailing[index] = max(trailing[index], frame[keyPath: maximum])
            }
            var result: [CGFloat] = [0]
            for index in 1..<count {
                result.append(result[index - 1] + trailing[index - 1] + leading[index] + radius * 4 / 7)
            }
            return result
        }
        let x = centers(for: cells.map(\.column), minimum: \.minX, maximum: \.maxX)
        let y = centers(for: cells.map(\.row), minimum: \.minY, maximum: \.maxY)
        return zip(items, cells).map { item, cell in (item, CGPoint(x: x[cell.column], y: y[cell.row])) }
    }

    func facilityBounds(at angle: Double) -> CGRect {
        symbolPlacements(at: angle).reduce(.null) { box, placement in
            let (item, center) = placement
            return box.union(item.bounds(at: angle).offsetBy(dx: center.x, dy: center.y))
        }
    }

    func hitSign(_ point: CGPoint, angle: Double, tolerance: CGFloat) -> Bool {
        guard let origin = points.first else { return false }
        let local = (point - origin).rotated(by: angle * .pi / 180)
        let margin = tolerance * 0.6
        if tool == .you {
            let label = Self.positionLabelBounds.applying(CGAffineTransform(scaleX: positionLabelScale, y: positionLabelScale))
            return origin.distance(to: point) <= max(tolerance, height) ||
                label.insetBy(dx: -margin, dy: -margin).contains(local)
        }
        if tool == .exit, let item = facilityItems.first {
            return item.face.insetBy(dx: -margin, dy: -margin).contains(local) ||
                item.arrowFrame(at: angle)?.insetBy(dx: -margin, dy: -margin).contains(local) == true
        }
        let bounds = tool == .riskSign ? safetySignBounds : facilityBounds(at: angle)
        return bounds.insetBy(dx: -margin, dy: -margin).contains(local)
    }

    var labelHeight: Double {
        textHeight ?? (tool == .equipment ? 3.5 : height)
    }

    var labelCenter: CGPoint {
        tool == .equipment ? CGPoint(x: bounds.midX, y: bounds.midY) : (points.first ?? .zero)
    }

    var labelValue: String {
        let original = text ?? (tool == .equipment ? "生产设备" : "房间")
        return verticalText == true ? original.map(String.init).joined(separator: "\n") : original
    }

    func hitLabel(_ point: CGPoint, angle: Double, margin: CGFloat) -> Bool {
        if tool == .equipment { return bounds.insetBy(dx: -margin, dy: -margin).contains(point) }
        let p = (point - labelCenter).rotated(by: angle * .pi / 180)
        let count = max(1, min(120, (text ?? "房间").count))
        let size = labelHeight * 2
        let wide = verticalText == true ? size : size * Double(count)
        let high = verticalText == true ? size * Double(count) * 1.14 : size
        return abs(p.x) <= wide / 2 + margin && abs(p.y) <= high / 2 + margin
    }
}

extension Project {
    func hitFacility(at point: CGPoint, tolerance: CGFloat) -> Mark? {
        marks.last { mark in
            (mark.tool.isFacilitySign || mark.tool == .signGroup || mark.tool == .assembly) &&
                mark.hitSign(point, angle: angle, tolerance: tolerance)
        }
    }

    func hitLabel(at point: CGPoint, tolerance: CGFloat) -> Mark? {
        marks.last { [.label, .equipment].contains($0.tool) && $0.hitLabel(point, angle: angle, margin: tolerance) }
    }
}

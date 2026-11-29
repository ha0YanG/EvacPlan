import CoreGraphics
import Foundation

enum RouteWeight: String, Codable, CaseIterable, Identifiable {
    case thin = "细", medium = "中", thick = "粗"
    var id: Self { self }

    var multiplier: CGFloat {
        switch self {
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

struct FacilitySign: Codable, Equatable {
    let tool: Tool
    var height: Double
}

extension Tool {
    var isRoom: Bool { [.rectangle, .ellipse, .room].contains(self) }
    var isDoor: Bool { self == .door || self == .doubleDoor }
    var needsWall: Bool { isDoor || self == .window }
    var isFacilitySign: Bool { isSign && self != .you }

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
    var facilityItems: [FacilitySign] {
        if tool == .signGroup { return signs ?? [] }
        return tool.isFacilitySign || tool == .assembly ? [FacilitySign(tool: tool, height: height)] : []
    }

    var symbolPlacements: [(FacilitySign, CGPoint)] {
        let items = facilityItems
        let step = (items.map(\.height).max() ?? 7) * 2 + 4
        return items.enumerated().map { index, sign in
            switch signLayout ?? .row {
            case .row: (sign, CGPoint(x: Double(index) * step, y: 0))
            case .column: (sign, CGPoint(x: 0, y: Double(index) * step))
            case .grid: (sign, CGPoint(x: Double((index / 4) * 3 + index % 2) * step,
                                      y: Double((index % 4) / 2) * step))
            }
        }
    }

    var facilityBounds: CGRect {
        symbolPlacements.reduce(.null) { box, item in
            let size = item.0.height
            return box.union(CGRect(x: item.1.x - size, y: item.1.y - size, width: size * 2, height: size * 2))
        }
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
            guard !mark.facilityItems.isEmpty, let origin = mark.points.first else { return false }
            let local = (point - origin).rotated(by: angle * .pi / 180)
            return mark.facilityBounds.insetBy(dx: -tolerance * 0.6, dy: -tolerance * 0.6).contains(local)
        }
    }

    func hitLabel(at point: CGPoint, tolerance: CGFloat) -> Mark? {
        marks.last { [.label, .equipment].contains($0.tool) && $0.hitLabel(point, angle: angle, margin: tolerance) }
    }
}

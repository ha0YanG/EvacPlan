import Foundation

extension Tool {
    var placementSize: Double? {
        if needsWall { return attachmentLength }
        if isSign { return 7 }
        switch self {
        case .assembly: return 13
        case .riskSign: return 11
        default: return nil
        }
    }

    var sizeRange: ClosedRange<Double> {
        if needsWall { return 1...1_000 }
        return self == .riskSign ? 5...100 : 1...200
    }

    func boundedSize(_ value: Double) -> Double {
        min(max(sizeRange.lowerBound, value), sizeRange.upperBound)
    }
}

extension Mark {
    var signSize: Double {
        tool == .signGroup ? signs?.map(\.height).max() ?? height : height
    }
}

@MainActor
extension Workspace {
    func sizeForPlacement(_ tool: Tool) -> Double {
        placementSizes[tool] ?? tool.placementSize ?? 7
    }

    @discardableResult
    func adjustPlacementSize(by steps: Double) -> Bool {
        guard tool.placementSize != nil else { return false }
        let step: Double = tool.needsWall ? 2 : 0.5
        let size = tool.boundedSize(sizeForPlacement(tool) + step * steps)
        placementSizes[tool] = size
        status = tool.displayName + " · 尺寸 " + size.formatted(.number.precision(.fractionLength(0...2)))
        return true
    }

    func editMark(_ id: UUID, _ transform: (inout Mark) -> Void) {
        guard let index = project.marks.firstIndex(where: { $0.id == id }) else { return }
        update { transform(&$0.marks[index]) }
    }

    func resizeSign(_ id: UUID, to requested: Double) {
        guard requested.isFinite, let mark = project.marks.first(where: { $0.id == id }),
              mark.tool.isTopLayerSign else { return }
        let value = mark.tool.boundedSize(requested)
        editMark(id) { item in
            if let signs = item.signs, item.tool == .signGroup {
                let original = item.signSize
                item.signs = signs.map { sign in
                    var adjusted = sign
                    adjusted.height = original > 0 ? min(value, sign.height / original * value) : value
                    return adjusted
                }
            } else {
                item.height = value
            }
        }
    }

    func editFixture(_ id: UUID, length: Double? = nil, doorTool: Tool? = nil, flip: Bool = false) {
        guard let mark = project.marks.first(where: { $0.id == id && $0.tool.needsWall }),
              doorTool.map({ $0.isDoor && mark.tool.isDoor }) ?? true,
              length?.isFinite != false else { return }
        let style = project.fixtureStyle(for: mark)
        let kind = doorTool ?? mark.tool
        let width = kind.boundedSize(length ?? style.length)
        let reversed = flip ? !style.reversed : style.reversed
        if let anchor = mark.anchor, let curve = project.curve(for: anchor.key) {
            var position = anchor.position
            if width != anchor.length {
                guard let part = project.wallParts(ignoringOpeningOf: id).first(where: {
                    $0.key == anchor.key && $0.span.contains(anchor.position)
                }), let fitted = part.fittingPosition(for: width, near: anchor.position) else {
                    status = "当前墙段没有足够空间容纳这个尺寸"
                    return
                }
                position = fitted
            }
            let next = WallAnchor(key: anchor.key, position: position, length: width, reversed: reversed)
            editMark(id) {
                $0.tool = kind
                $0.anchor = next
                $0.points = [curve.point(next.position)]
            }
        } else {
            editMark(id) {
                $0.tool = kind
                $0.fixtureStyle = FixtureStyle(length: width, radians: style.radians, reversed: reversed)
            }
        }
    }

    func editRisk(for id: UUID, to level: RiskLevel?) {
        guard mode == .risk, let index = project.marks.firstIndex(where: { $0.id == id && $0.canHoldRisk }) else { return }
        let mark = project.marks[index]
        let face = mark.tool.isRoom ? project.riskFaces().first(where: { $0.matches(mark) }) : nil
        guard level == nil || mark.cuts?.isEmpty != false || face != nil else {
            status = "请先闭合该房间的墙体"
            return
        }
        update {
            $0.marks[index].riskLevel = level
            if let face { $0.setRisk(nil, on: face, at: mark.labelCenter) }
        }
    }
}

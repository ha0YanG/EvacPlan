import AppKit
import CoreText

extension Project {
    static let defaultNoticeTextHeight: Double = 3
    static let noticeTextHeightRange: ClosedRange<Double> = 1...12

    var effectiveNoticeTextHeight: Double { noticeTextHeight ?? Self.defaultNoticeTextHeight }
    var hasAssemblyPoint: Bool { marks.contains { $0.tool == .assembly || $0.signs?.contains(where: { $0.tool == .assembly }) == true } }

    var noticeSizeCheck: CheckItem {
        let size = effectiveNoticeTextHeight
        let scripts = NoticeScripts(notice)
        let chineseBelow = scripts.hasChinese && size < 3
        let englishBelow = scripts.hasEnglish && scripts.englishHeight(at: size) < 2
        let warnings = [chineseBelow ? "中文低于 3 mm" : nil, englishBelow ? "英文低于 2 mm" : nil].compactMap { $0 }
        let value = size.formatted(.number.precision(.fractionLength(0...1))) + " mm"
        let detail = warnings.isEmpty ? value + " · 中文最低 3 mm，英文最低 2 mm"
            : value + " · " + warnings.joined(separator: "、")
        return CheckItem(id: .noticeSize, title: "安全通告字号", detail: detail, warning: !warnings.isEmpty)
    }

    func legendTools(in mode: PlanMode, sharedAssembly: Bool = false) -> [Tool] {
        let order: [Tool] = mode == .risk ? [.exit, .extinguisher, .hydrant, .alarm, .firstAid]
            : [.route, .exit, .extinguisher, .hydrant, .alarm, .firstAid, .you, .stairs, .elevator, .assembly]
        var installed = Set(marks.map(\.tool))
        for mark in marks where mark.tool == .signGroup {
            installed.formUnion(mark.facilityItems.map(\.tool))
        }
        if sharedAssembly { installed.insert(.assembly) }
        return order.filter { installed.contains($0) }
    }
}

private struct NoticeScripts {
    let hasChinese: Bool
    let hasEnglish: Bool

    private static let chineseRatio = glyphRatio("国")
    private static let englishRatio = glyphRatio("H")

    init(_ text: String) {
        hasChinese = text.range(of: #"\p{Han}"#, options: .regularExpression) != nil
        hasEnglish = text.range(of: #"\p{Latin}"#, options: .regularExpression) != nil
    }

    var glyphRatio: CGFloat { hasChinese || !hasEnglish ? Self.chineseRatio : Self.englishRatio }

    func englishHeight(at size: Double) -> Double { size * Self.englishRatio / glyphRatio }

    private static func glyphRatio(_ glyph: String) -> CGFloat {
        let reference: CGFloat = 100
        let line = CTLineCreateWithAttributedString(NSAttributedString(
            string: glyph, attributes: [.font: NSFont.systemFont(ofSize: reference)]
        ))
        return max(0.5, CTLineGetBoundsWithOptions(line, [.useGlyphPathBounds]).height / reference)
    }
}

extension PaperGeometry {
    var evacuationSidebar: CGRect {
        if portrait {
            let top = portraitPanelTop + 6
            return CGRect(x: 25, y: top, width: 173, height: overviewFrame.maxY + 1 - top)
        }
        return CGRect(x: 656, y: 88, width: 156, height: Self.landscapeLegendBottom - 88)
    }
}

struct EvacuationSidebarLayout {
    static let headingHeight: CGFloat = 24
    static let legendRowHeight: CGFloat = 17
    static let gap: CGFloat = 8

    let notice: CGRect
    let legend: CGRect
    let noticeFontSize: CGFloat
    let noticeLineHeight: CGFloat
    let lines: [String]
    let legendTools: [Tool]
    let columns: Int
    let isTruncated: Bool

    init(project: Project, paper: PaperGeometry, sharedAssembly: Bool) {
        let area = paper.evacuationSidebar
        let tools = project.legendTools(in: .evacuation, sharedAssembly: sharedAssembly)
        let scripts = NoticeScripts(project.notice)
        let fontSize = project.effectiveNoticeTextHeight / paper.millimetersPerPageUnit(for: project.paper) / scripts.glyphRatio
        let lineHeight = fontSize * 1.35
        let font = NSFont.systemFont(ofSize: fontSize)
        // Leave room for glyph overhang and renderer rounding at either edge.
        let textWidth = area.width - 5
        let limit = Int(area.height / lineHeight) + 1
        let wrapped = Self.wrap(project.notice, width: textWidth, font: font, limit: limit)
        let noticeHeight = Self.headingHeight + CGFloat(wrapped.count) * lineHeight
        func neededLegendHeight(_ columns: Int) -> CGFloat {
            Self.headingHeight + CGFloat((tools.count + columns - 1) / columns) * Self.legendRowHeight
        }
        columns = noticeHeight + neededLegendHeight(1) + Self.gap <= area.height ? 1 : 2
        let legendHeight = neededLegendHeight(columns)
        let noticeSpace = area.height - legendHeight - Self.gap
        let maxLines = max(0, Int(((noticeSpace - Self.headingHeight) / lineHeight).rounded(.down)))
        isTruncated = wrapped.count > maxLines
        var shown = Array(wrapped.prefix(maxLines))
        if isTruncated, let last = shown.indices.last {
            shown[last] = Self.withEllipsis(shown[last], width: textWidth, font: font)
        }
        lines = isTruncated && shown.isEmpty ? ["…"] : shown
        notice = CGRect(x: area.minX, y: area.minY, width: area.width, height: min(noticeSpace, noticeHeight))
        legend = CGRect(x: area.minX, y: notice.maxY + Self.gap, width: area.width, height: legendHeight)
        // At very large sizes, use the remaining line space just for the overflow indicator.
        let bodyHeight = max(0, noticeSpace - Self.headingHeight)
        noticeFontSize = isTruncated && maxLines == 0 ? bodyHeight / 1.35 : fontSize
        noticeLineHeight = isTruncated && maxLines == 0 ? bodyHeight : lineHeight
        legendTools = tools
    }

    private static func wrap(_ text: String, width: CGFloat, font: NSFont, limit: Int) -> [String] {
        let text = text.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return [] }
        var lines: [String] = []
        for paragraph in text.split(separator: "\n", omittingEmptySubsequences: false) {
            let value = String(paragraph)
            if value.isEmpty {
                lines.append("")
                if lines.count == limit { return lines }
                continue
            }
            let attributed = NSAttributedString(string: value, attributes: [.font: font])
            let typesetter = CTTypesetterCreateWithAttributedString(attributed)
            let source = value as NSString
            var start = 0
            while start < source.length {
                let proposed = CTTypesetterSuggestLineBreak(typesetter, start, Double(width))
                let count = proposed > 0 ? proposed : source.rangeOfComposedCharacterSequence(at: start).length
                lines.append(source.substring(with: NSRange(location: start, length: count))
                    .trimmingCharacters(in: .whitespaces))
                if lines.count == limit { return lines }
                start += count
            }
        }
        return lines
    }

    private static func withEllipsis(_ line: String, width: CGFloat, font: NSFont) -> String {
        var content = line
        while !content.isEmpty, ((content + "…") as NSString).size(withAttributes: [.font: font]).width > width {
            content.removeLast()
        }
        return content + "…"
    }
}

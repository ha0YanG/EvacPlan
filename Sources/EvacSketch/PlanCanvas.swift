import AppKit
import SwiftUI

final class DrawingBounds {
    var rect = CGRect.null
}

/// The page drawing uses the same coordinates and primitives for SwiftUI and SVG.
struct PlanCanvas {
    private var native: GraphicsContext?
    private let svg: SVGPage?
    private var bounds: DrawingBounds?
    private var boundsClip: CGRect?
    private var transform = CGAffineTransform.identity
    private var clipIDs: [String] = []

    var opacity = 1.0 {
        didSet { native?.opacity = opacity }
    }

    init(_ context: GraphicsContext) { native = context; svg = nil }
    init(svg: SVGPage) { self.svg = svg }
    init(measuring bounds: DrawingBounds) { self.bounds = bounds; svg = nil }

    mutating func translateBy(x: CGFloat, y: CGFloat) {
        native?.translateBy(x: x, y: y)
        transform = transform.translatedBy(x: x, y: y)
    }

    mutating func scaleBy(x: CGFloat, y: CGFloat) {
        native?.scaleBy(x: x, y: y)
        transform = transform.scaledBy(x: x, y: y)
    }

    mutating func rotate(by angle: Angle) {
        native?.rotate(by: angle)
        transform = transform.rotated(by: angle.radians)
    }

    mutating func clip(to path: Path, evenOdd: Bool = false) {
        native?.clip(to: path, style: FillStyle(eoFill: evenOdd))
        if let svg, let transformed = path.cgPath.copy(using: &transform) {
            clipIDs.append(svg.addClip(transformed, evenOdd: evenOdd))
        }
        if bounds != nil, let transformed = path.cgPath.copy(using: &transform) {
            let rect = transformed.boundingBoxOfPath
            boundsClip = boundsClip?.intersection(rect) ?? rect
        }
    }

    func fill(_ path: Path, color: Color, evenOdd: Bool = false) {
        native?.fill(path, with: .color(color), style: FillStyle(eoFill: evenOdd))
        if bounds != nil { includeInBounds(path.cgPath) }
        if svg != nil {
            let paint = svgColor(color)
            let rule = evenOdd ? " fill-rule=\"evenodd\"" : ""
            add("<path d=\"\(SVGPage.pathData(path.cgPath))\" fill=\"\(paint.ink)\" fill-opacity=\"\(svgNumber(paint.alpha))\"\(rule)/>")
        }
    }

    func stroke(_ path: Path, color: Color, lineWidth: CGFloat) {
        stroke(path, color: color, style: StrokeStyle(lineWidth: lineWidth))
    }

    func stroke(_ path: Path, color: Color, style: StrokeStyle) {
        native?.stroke(path, with: .color(color), style: style)
        if bounds != nil {
            let stroke = path.cgPath.copy(strokingWithWidth: style.lineWidth, lineCap: style.lineCap,
                                          lineJoin: style.lineJoin, miterLimit: style.miterLimit)
            includeInBounds(stroke)
        }
        if svg != nil {
            let paint = svgColor(color)
            let cap = style.lineCap == .round ? "round" : style.lineCap == .square ? "square" : "butt"
            let join = style.lineJoin == .round ? "round" : style.lineJoin == .bevel ? "bevel" : "miter"
            let miterLimit = style.lineJoin == .miter ? " stroke-miterlimit=\"\(svgNumber(style.miterLimit))\"" : ""
            let dash = style.dash.isEmpty ? "" :
                " stroke-dasharray=\"\(style.dash.map(svgNumber).joined(separator: ","))\" stroke-dashoffset=\"\(svgNumber(style.dashPhase))\""
            add("<path d=\"\(SVGPage.pathData(path.cgPath))\" fill=\"none\" stroke=\"\(paint.ink)\" stroke-opacity=\"\(svgNumber(paint.alpha))\" stroke-width=\"\(svgNumber(style.lineWidth))\" stroke-linecap=\"\(cap)\" stroke-linejoin=\"\(join)\"\(miterLimit)\(dash)/>")
        }
    }

    func image(_ image: NSImage, in rect: CGRect) {
        native?.draw(Image(nsImage: image), in: rect)
        if bounds != nil { includeInBounds(CGPath(rect: rect, transform: nil)) }
        guard svg != nil, let raw = image.tiffRepresentation, let bitmap = NSBitmapImageRep(data: raw),
              let png = bitmap.representation(using: .png, properties: [:]) else { return }
        add("<image x=\"\(svgNumber(rect.minX))\" y=\"\(svgNumber(rect.minY))\" width=\"\(svgNumber(rect.width))\" height=\"\(svgNumber(rect.height))\" preserveAspectRatio=\"none\" href=\"data:image/png;base64,\(png.base64EncodedString())\"/>")
    }

    func text(_ value: String, at point: CGPoint, size: CGFloat, anchor: UnitPoint, color: Color, weight: Font.Weight) {
        native?.draw(Text(value).font(.system(size: size, weight: weight)).foregroundColor(color), at: point, anchor: anchor)
        if bounds != nil, !value.isEmpty, size > 0 {
            let font = NSFont.systemFont(ofSize: size, weight: weight == .bold ? .bold : weight == .semibold ? .semibold : .regular)
            let measured = (value as NSString).boundingRect(with: CGSize(width: CGFloat.greatestFiniteMagnitude,
                                                                        height: CGFloat.greatestFiniteMagnitude),
                                                            options: [.usesLineFragmentOrigin, .usesFontLeading],
                                                            attributes: [.font: font]).size
            let rect = CGRect(x: point.x - measured.width * anchor.x, y: point.y - measured.height * anchor.y,
                              width: measured.width, height: measured.height)
            includeInBounds(CGPath(rect: rect, transform: nil))
        }
        guard svg != nil else { return }
        let paint = svgColor(color)
        let fontWeight = weight == .bold ? "700" : weight == .semibold ? "600" : "400"
        let horizontal = anchor.x <= 0 ? "start" : anchor.x >= 1 ? "end" : "middle"
        let lines = value.split(separator: "\n", omittingEmptySubsequences: false)
        let leading = size * 1.14
        let first = point.y - leading * CGFloat(lines.count - 1) / 2
        let spans = lines.enumerated().map { index, text in
            "<tspan x=\"\(svgNumber(point.x))\" y=\"\(svgNumber(first + CGFloat(index) * leading))\">\(SVGPage.escape(String(text)))</tspan>"
        }.joined()
        add("<text fill=\"\(paint.ink)\" fill-opacity=\"\(svgNumber(paint.alpha))\" font-size=\"\(svgNumber(size))\" font-weight=\"\(fontWeight)\" text-anchor=\"\(horizontal)\" dominant-baseline=\"central\">\(spans)</text>")
    }

    func includeInBounds(_ path: CGPath) {
        guard let bounds else { return }
        var transform = transform
        if let path = path.copy(using: &transform), !path.isEmpty {
            let rect = path.boundingBoxOfPath
            bounds.rect = bounds.rect.union(boundsClip?.intersection(rect) ?? rect)
        }
    }

    private func add(_ element: String) {
        guard let svg else { return }
        let values = [transform.a, transform.b, transform.c, transform.d, transform.tx, transform.ty].map(svgNumber)
        let clip = clipIDs.map { "<g clip-path=\"url(#\($0))\">" }.joined()
        let item = "<g transform=\"matrix(\(values.joined(separator: " ")))\" opacity=\"\(svgNumber(opacity))\">\(element)</g>"
        svg.elements.append(clip + item + String(repeating: "</g>", count: clipIDs.count))
    }

    private func svgColor(_ color: Color) -> (ink: String, alpha: CGFloat) {
        guard let rgb = NSColor(color).usingColorSpace(.sRGB) else { return ("#000000", 1) }
        let values = [rgb.redComponent, rgb.greenComponent, rgb.blueComponent].map {
            Int(($0.clamped(to: 0...1) * 255).rounded())
        }
        return (String(format: "#%02x%02x%02x", values[0], values[1], values[2]), rgb.alphaComponent)
    }
}

private func svgNumber(_ number: CGFloat) -> String {
    String(format: "%.5f", locale: Locale(identifier: "en_US_POSIX"), Double(number))
}

final class SVGPage {
    let millimeters: CGSize
    let view: CGSize
    var elements: [String] = []
    private var definitions: [String] = []

    init(millimeters: CGSize, view: CGSize) {
        self.millimeters = millimeters
        self.view = view
    }

    func addClip(_ path: CGPath, evenOdd: Bool = false) -> String {
        let name = "c\(definitions.count)"
        let rule = evenOdd ? " clip-rule=\"evenodd\"" : ""
        definitions.append("<clipPath id=\"\(name)\"><path d=\"\(Self.pathData(path))\"\(rule)/></clipPath>")
        return name
    }

    func save(to url: URL, title: String = "疏散平面图") throws {
        let output = """
        <?xml version="1.0" encoding="UTF-8"?>
        <svg xmlns="http://www.w3.org/2000/svg" version="2.0" width="\(svgNumber(millimeters.width))mm" height="\(svgNumber(millimeters.height))mm" viewBox="0 0 \(svgNumber(view.width)) \(svgNumber(view.height))" font-family="PingFang SC, Microsoft YaHei, sans-serif">
        <title>\(Self.escape(title))</title>
        <defs>\(definitions.joined())</defs>
        \(elements.joined(separator: "\n"))
        </svg>
        """
        try Data(output.utf8).write(to: url, options: .atomic)
    }

    static func pathData(_ path: CGPath) -> String {
        var output: [String] = []
        func point(_ p: CGPoint) -> String { svgNumber(p.x) + " " + svgNumber(p.y) }
        path.applyWithBlock { p in
            let element = p.pointee
            switch element.type {
            case .moveToPoint: output.append("M" + point(element.points[0]))
            case .addLineToPoint: output.append("L" + point(element.points[0]))
            case .addQuadCurveToPoint: output.append("Q" + point(element.points[0]) + " " + point(element.points[1]))
            case .addCurveToPoint:
                output.append("C" + point(element.points[0]) + " " + point(element.points[1]) + " " + point(element.points[2]))
            case .closeSubpath: output.append("Z")
            @unknown default: break
            }
        }
        return output.joined(separator: " ")
    }

    static func escape(_ text: String) -> String {
        let valid = text.unicodeScalars.filter { $0.value == 9 || $0.value == 10 || $0.value == 13 || $0.value >= 32 }
        return String(String.UnicodeScalarView(valid))
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
    }
}

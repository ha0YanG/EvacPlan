import SwiftUI

/// Vector pictograms for the indoor evacuation workbench.
/// These four outline designs follow the Safehoo reference chosen for this prototype.
enum FireSymbol {
    static func draw(_ symbol: Tool, in bounds: CGRect, context: PlanCanvas,
                     arrow: (frame: CGRect, radians: CGFloat)? = nil) {
        var g = context
        g.translateBy(x: bounds.minX, y: bounds.minY)
        g.scaleBy(x: bounds.width / 48, y: bounds.height / 48)
        let red = [.extinguisher, .hydrant, .alarm].contains(symbol)
        let background = symbol == .firstAid ? Color(red: 30.0 / 255, green: 149.0 / 255, blue: 90.0 / 255)
            : (red ? Theme.safetyRed : Theme.green)
        if symbol == .exit, let arrow {
            var backing = Path(bounds)
            backing.addRect(arrow.frame)
            context.fill(backing, color: background)
            var direction = context
            direction.translateBy(x: arrow.frame.midX, y: arrow.frame.midY)
            direction.rotate(by: .radians(arrow.radians))
            direction.scaleBy(x: arrow.frame.width / 48, y: arrow.frame.height / 48)
            polygon(direction, [(-16, -4), (1, -4), (1, -14), (17, 0), (1, 14), (1, 4), (-16, 4)])
        } else {
            g.fill(Path(CGRect(x: 0, y: 0, width: 48, height: 48)), color: background)
        }

        switch symbol {
        case .exit: runningExit(g)
        case .extinguisher: extinguisher(g)
        case .hydrant: hose(g)
        case .alarm: alarm(g)
        case .assembly: assembly(g)
        case .firstAid:
            box(g, 5.25, 17.75, 37.5, 12.5)
            box(g, 17.75, 5.25, 12.5, 37.5)
        default: break
        }
    }

    private static func runningExit(_ g: PlanCanvas) {
        box(g, 8.5, 4, 28, 39.5)
        let runner = Theme.green
        g.fill(Path(ellipseIn: CGRect(x: 14, y: 6, width: 6, height: 6)), color: runner)
        var legs = Path()
        legs.move(to: CGPoint(x: 22, y: 21))
        legs.addLine(to: CGPoint(x: 22, y: 26))
        legs.addLine(to: CGPoint(x: 16, y: 38))
        legs.move(to: CGPoint(x: 22, y: 25))
        legs.addLine(to: CGPoint(x: 26, y: 33))
        legs.addLine(to: CGPoint(x: 36, y: 33))
        g.stroke(legs, color: runner, style: StrokeStyle(lineWidth: 3.8, lineCap: .round, lineJoin: .round))
        var arm = Path()
        arm.move(to: CGPoint(x: 10, y: 21))
        arm.addLine(to: CGPoint(x: 14, y: 21))
        arm.addLine(to: CGPoint(x: 18, y: 15))
        arm.addLine(to: CGPoint(x: 27, y: 15))
        arm.addLine(to: CGPoint(x: 33, y: 21))
        g.stroke(arm, color: runner, style: StrokeStyle(lineWidth: 3.0, lineCap: .round, lineJoin: .round))
        g.stroke(Path { leg in
            leg.move(to: CGPoint(x: 19, y: 15))
            leg.addLine(to: CGPoint(x: 23, y: 25))
        }, color: runner, style: StrokeStyle(lineWidth: 4, lineCap: .round))
    }

    private static func extinguisher(_ g: PlanCanvas) {
        g.fill(Path(roundedRect: CGRect(x: 11, y: 17, width: 14, height: 23), cornerRadius: 4), color: .white)
        g.fill(Path(CGRect(x: 12.5, y: 21, width: 11, height: 3.5)), color: Theme.safetyRed)
        box(g, 15, 12, 6, 6)
        polygon(g, [(14,12),(15,8),(25,8),(25,11),(20,12)])
        stroke(g, [(15,13),(10,14),(7,20),(7,25)], width: 2.8)
        polygon(g, [(6,23),(9,23),(9,28),(6,28)])
        flame(g, x: 30)
    }

    private static func hose(_ g: PlanCanvas) {
        for index in 0..<7 {
            let x = 10 + 3.15 * CGFloat(index)
            let end: CGFloat = index == 1 ? 39 : index == 0 ? 34 : 32
            stroke(g, [(x,7),(x,end)], width: 1.75)
        }
        let wheel = CGRect(x: 32.5, y: 16, width: 6, height: 6)
        g.stroke(Path(ellipseIn: wheel), color: .white, lineWidth: 1.2)
        stroke(g, [(35.5,16.7),(35.5,21.3)], width: 1)
        stroke(g, [(33,19),(38,19)], width: 1)
        stroke(g, [(30,19),(32.5,19)], width: 1.2)
        box(g, 12, 41, 2, 3)
    }

    private static func alarm(_ g: PlanCanvas) {
        box(g, 4.5, 5.5, 39, 37)
        g.fill(Path(ellipseIn: CGRect(x: 7.5, y: 8, width: 33, height: 32)), color: Theme.safetyRed)
        circle(g, 24, 24, 4.5)
    }

    private static func assembly(_ g: PlanCanvas) {
        // GB 2894—2025, table C.4, sign 4-04 on page 47.
        let arrow: [(CGFloat, CGFloat)] = [(6.4, 4.4), (4.4, 6.4), (10, 11.8), (4.4, 11.8), (7.2, 14.5),
                                          (14.5, 14.5), (14.5, 7.2), (11.8, 4.4), (11.8, 10)]
        for turn in 0..<4 {
            var corner = g
            corner.translateBy(x: 24, y: 24)
            corner.rotate(by: .degrees(Double(turn) * 90))
            corner.translateBy(x: -24, y: -24)
            polygon(corner, arrow)
        }
        circle(g, 24, 13.95, 1.5)
        for x: CGFloat in [19.5, 28.5] {
            circle(g, x, 16.75, 1.5)
            g.fill(Path(roundedRect: CGRect(x: x - 3.55, y: 18.45, width: 7.1, height: 5.2), cornerRadius: 1.9), color: .white)
            box(g, x - 2.02, 20.5, 4.04, 7.05)
            for direction: CGFloat in [-1, 1] {
                let arm = x + direction * 2.74
                let leg = x + direction * 1.12
                stroke(g, [(arm, 21), (arm, 26.65)], width: 1.58)
                stroke(g, [(leg, 26.8), (leg, 34.7)], width: 1.75)
            }
        }
    }

    private static func flame(_ g: PlanCanvas, x: CGFloat) {
        let profiles: [(CGFloat, CGFloat, CGFloat)] = [(0,11,8),(2,20,9),(-1,27,11),(1,34,9)]
        for (left, top, rise) in profiles {
            let a = CGPoint(x: x + left, y: top)
            var path = Path()
            path.move(to: a)
            path.addQuadCurve(to: CGPoint(x: x + 12, y: top + rise),
                              control: CGPoint(x: x + left + 5, y: top + rise * 0.18))
            path.addLine(to: CGPoint(x: x + 12, y: top + rise + 3))
            path.addQuadCurve(to: a, control: CGPoint(x: x + left + 4, y: top + rise + 3))
            path.closeSubpath()
            g.fill(path, color: .white)
        }
    }

    private static func box(_ g: PlanCanvas, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) {
        g.fill(Path(CGRect(x: x, y: y, width: w, height: h)), color: .white)
    }

    private static func circle(_ g: PlanCanvas, _ x: CGFloat, _ y: CGFloat, _ r: CGFloat) {
        g.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)), color: .white)
    }

    private static func polygon(_ g: PlanCanvas, _ vertices: [(CGFloat, CGFloat)]) {
        var path = Path()
        path.addLines(vertices.map { CGPoint(x: $0.0, y: $0.1) })
        path.closeSubpath()
        g.fill(path, color: .white)
    }

    private static func stroke(_ g: PlanCanvas, _ vertices: [(CGFloat, CGFloat)], width: CGFloat) {
        var path = Path()
        path.addLines(vertices.map { CGPoint(x: $0.0, y: $0.1) })
        g.stroke(path, color: .white, style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
    }
}

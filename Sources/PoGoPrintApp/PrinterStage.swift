import SwiftUI

/// The picture at the top of the panel: the PoGo itself, showing what it is doing.
struct PrinterStage: View {
    enum Scene: Equatable {
        case printing(since: Date)
        case ready, test, sending, checking, noAnswer, refused, tooManySheets, stopped
    }

    let scene: Scene
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var isDark: Bool { colorScheme == .dark }
    private var background: Color { isDark ? Color(hex: 0x4A4B50) : Color(hex: 0xE3E6EA) }
    private var hasProblem: Bool { [.noAnswer, .refused, .tooManySheets, .stopped].contains(scene) }
    private var isUnreachable: Bool { scene == .noAnswer || scene == .stopped }

    /// How far the photo is out. Decoration, not real progress.
    private var photoOffset: CGFloat {
        switch scene {
        case .printing: return 34
        case .sending, .refused: return 16
        case .ready, .checking: return 8
        default: return 0
        }
    }

    var body: some View {
        ZStack {
            background
            if scene == .test {
                Canvas(renderer: drawOutline)
            } else {
                if case .printing(let start) = scene, !reduceMotion {
                    TimelineView(.periodic(from: start, by: 0.1)) { context in
                        let progress = min(1, max(0, context.date.timeIntervalSince(start) / PrinterServer.paperTime))
                        Canvas(renderer: drawPhoto).offset(y: 16 + (photoOffset - 16) * progress)
                    }
                } else {
                    Canvas(renderer: drawPhoto)
                        .opacity(isUnreachable || scene == .tooManySheets ? 0 : 1)
                        .offset(y: photoOffset)
                        .animation(scene == .sending && !reduceMotion ? .easeOut(duration: 3) : nil, value: photoOffset)
                }
                Canvas(renderer: drawPrinter).opacity(isUnreachable ? 0.45 : 1)
                if scene == .checking { Canvas(renderer: drawWaves) }
                if hasProblem { Canvas(renderer: drawBadge) }
            }
        }
        .frame(width: 272, height: 142)
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .accessibilityHidden(true)
    }

    private func drawPhoto(_ context: inout GraphicsContext, _ size: CGSize) {
        let paper = Path(CGRect(x: 88, y: 52, width: 96, height: 48))
        context.fill(paper, with: .color(.white))
        context.stroke(paper, with: .color(Color(hex: 0xA9ABB1)), lineWidth: 1)
        context.fill(Path(CGRect(x: 94, y: 57, width: 84, height: 37)), with: .color(Color(hex: 0x2F8FB8)))
        context.fill(Path(ellipseIn: CGRect(x: 142.7, y: 58.8, width: 20.2, height: 20.2)), with: .color(Color(hex: 0xFFE08A)))
        var hills = Path()
        hills.addLines([CGPoint(x: 94, y: 83.6), CGPoint(x: 122.6, y: 72.5), CGPoint(x: 146.1, y: 84.4),
                        CGPoint(x: 157.8, y: 79.2), CGPoint(x: 178, y: 87.3), CGPoint(x: 178, y: 94), CGPoint(x: 94, y: 94)])
        context.fill(hills, with: .color(Color(hex: 0x123B4A)))
    }

    private func drawPrinter(_ context: inout GraphicsContext, _ size: CGSize) {
        func box(_ rect: CGRect, _ radius: CGFloat, _ color: Color) {
            context.fill(Path(roundedRect: rect, cornerRadius: radius), with: .color(color))
        }
        box(CGRect(x: 66, y: 16, width: 140, height: 86), 11, Color(hex: isDark ? 0xE4E5E9 : 0xC3C6CC))
        box(CGRect(x: 66, y: 16, width: 140, height: 78), 10, Color(hex: 0x1B1C1F))
        box(CGRect(x: 66, y: 58, width: 140, height: 15), 0, Color(hex: 0xD5D7DC))
        box(CGRect(x: 82, y: 96, width: 108, height: 3), 1.5, Color(hex: 0x1B1C1F))
    }

    private func drawOutline(_ context: inout GraphicsContext, _ size: CGSize) {
        let body = Path(roundedRect: CGRect(x: 67.5, y: 17.5, width: 137, height: 83), cornerRadius: 10)
        context.stroke(body, with: .color(.primary), lineWidth: 3)
        context.fill(Path(CGRect(x: 67.5, y: 59, width: 137, height: 14)), with: .color(.primary))
        var paper = Path()
        paper.addLines([CGPoint(x: 89, y: 102), CGPoint(x: 89, y: 126), CGPoint(x: 183, y: 126), CGPoint(x: 183, y: 102)])
        context.stroke(paper, with: .color(.primary), style: StrokeStyle(lineWidth: 2.5, dash: [5, 5]))
    }

    private func drawWaves(_ context: inout GraphicsContext, _ size: CGSize) {
        for (radius, distance) in [(24.0, 82.0), (40.0, 94.0)] {
            // Half the height of each arc: 16 and 25.
            let half = radius == 24 ? 16.0 : 25.0
            let angle = asin(half / radius), inset = radius * cos(angle)
            for side in [1.0, -1.0] {
                var arc = Path()
                let middle = side > 0 ? 0 : Double.pi
                arc.addArc(center: CGPoint(x: 136 + side * (distance - inset), y: 54), radius: radius,
                           startAngle: .radians(middle - angle), endAngle: .radians(middle + angle), clockwise: false)
                context.stroke(arc, with: .color(.primary), style: StrokeStyle(lineWidth: 3, lineCap: .round))
            }
        }
    }

    private func drawBadge(_ context: inout GraphicsContext, _ size: CGSize) {
        func circle(_ radius: CGFloat) -> Path {
            Path(ellipseIn: CGRect(x: 202 - radius, y: 92 - radius, width: radius * 2, height: radius * 2))
        }
        context.fill(circle(17), with: .color(background))
        context.fill(circle(13), with: .color(.problem(isDark)))
        var mark = Path()
        mark.move(to: CGPoint(x: 202, y: 85)); mark.addLine(to: CGPoint(x: 202, y: 93))
        mark.move(to: CGPoint(x: 202, y: 98)); mark.addLine(to: CGPoint(x: 202, y: 98.5))
        context.stroke(mark, with: .color(isDark ? Color(hex: 0x2B2B2E) : .white), style: StrokeStyle(lineWidth: 3, lineCap: .round))
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }

    static func problem(_ isDark: Bool) -> Color { Color(hex: isDark ? 0xFF9A8C : 0xB3261E) }
}

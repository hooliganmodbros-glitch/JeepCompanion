import SwiftUI

/// Tire size, lift and wheel color used by the outlines. Set in Settings.
/// Defaults match Brian's Gladiator: 35" tires, 2" lift on Rubicon height, bronze wheels.
struct TruckLook {
    var tireInches: Int
    var liftInches: Double
    var wheel: String

    static let defaultTire = 35
    static let defaultLift = 2.0
    static let defaultWheel = "bronze"

    static let wheelColors: [(key: String, name: String, color: Color)] = [
        ("bronze", "Bronze", Color(red: 0.70, green: 0.53, blue: 0.30)),
        ("black", "Black", Color(white: 0.25)),
        ("gunmetal", "Gunmetal", Color(white: 0.45)),
        ("silver", "Silver", Color(white: 0.78)),
        ("none", "Same as outline", .clear),
    ]

    var wheelColor: Color { Self.wheelColors.first { $0.key == wheel }?.color ?? Self.wheelColors[0].color }
    var tireScale: CGFloat { CGFloat(tireInches) / 35 }
}

struct TruckLookReader<Content: View>: View {
    @AppStorage("truckTireInches") private var tireInches = TruckLook.defaultTire
    @AppStorage("truckLiftInches") private var liftInches = TruckLook.defaultLift
    @AppStorage("truckWheel") private var wheel = TruckLook.defaultWheel
    @ViewBuilder var content: (TruckLook) -> Content

    var body: some View {
        content(TruckLook(tireInches: tireInches, liftInches: liftInches, wheel: wheel))
    }
}

/// Green when level, to yellow at the caution angle, to red at the danger angle and beyond.
enum Severity {
    static func color(angle: Double, caution: Double, danger: Double) -> Color {
        let a = abs(angle)
        let hue: Double
        if a <= caution {
            hue = 0.33 - 0.17 * (a / max(caution, 1))                       // green → yellow
        } else {
            hue = 0.16 * (1 - min(1, (a - caution) / max(danger - caution, 1)))   // yellow → red
        }
        return Color(hue: hue, saturation: 0.85, brightness: 0.95)
    }

    static func pitchColor(_ angle: Double) -> Color {
        color(angle: angle, caution: Prefs.double(Prefs.pitchCaution), danger: Prefs.double(Prefs.pitchDanger))
    }

    static func rollColor(_ angle: Double) -> Color {
        color(angle: angle, caution: Prefs.double(Prefs.rollCaution), danger: Prefs.double(Prefs.rollDanger))
    }
}

// MARK: - Side outline (from the original simulator), faces right

/// The Gladiator side outline from the first version of the app: bed, cab, hood, roof rack,
/// windows, door lines, mirror, rock rail and both wheels. 400 × 170 drawing space, ground at y = 160.
struct JeepSideOutline: View {
    var look: TruckLook
    var color: Color
    var showGround = true

    var body: some View {
        Canvas { ctx, size in
            let s = min(size.width / 400, size.height / 170)
            ctx.translateBy(x: (size.width - 400 * s) / 2, y: (size.height - 170 * s) / 2)
            ctx.scaleBy(x: s, y: s)

            let ts = look.tireScale
            let rearR: CGFloat = 33 * ts, frontR: CGFloat = 36 * ts
            // Raise the body for lift above 2" and for bigger tires, so the fender gap stays right.
            let shift = -CGFloat(look.liftInches - 2) * 4 - (ts - 1) * 34
            let thin = StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round)
            let bold = StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round)
            let shade = GraphicsContext.Shading.color(color)

            var bc = ctx
            bc.translateBy(x: 0, y: shift)

            bc.stroke(Path(roundedRect: CGRect(x: 92, y: 7, width: 186, height: 14), cornerRadius: 7), with: shade, style: thin)
            bc.stroke(lines([(146, 22, 256, 22), (160, 22, 160, 28), (240, 22, 240, 28)]), with: shade, style: thin)

            // Main body with both wheel arches
            var hull = Path()
            hull.move(to: CGPoint(x: 20, y: 113))
            hull.addLine(to: CGPoint(x: 20, y: 67))
            hull.addLine(to: CGPoint(x: 136, y: 67))
            hull.addLine(to: CGPoint(x: 141, y: 30))
            hull.addQuadCurve(to: CGPoint(x: 146, y: 28), control: CGPoint(x: 142, y: 28))
            hull.addLine(to: CGPoint(x: 252, y: 28))
            hull.addLine(to: CGPoint(x: 258, y: 30))
            hull.addLine(to: CGPoint(x: 286, y: 60))
            hull.addLine(to: CGPoint(x: 366, y: 64))
            hull.addQuadCurve(to: CGPoint(x: 384, y: 78), control: CGPoint(x: 382, y: 66))
            hull.addLine(to: CGPoint(x: 384, y: 96))
            hull.addArc(center: CGPoint(x: 353, y: 124), radius: 42, startAngle: .degrees(-42), endAngle: .degrees(-164.6), clockwise: true)
            hull.addLine(to: CGPoint(x: 140, y: 113))
            hull.addArc(center: CGPoint(x: 96, y: 127), radius: 46, startAngle: .degrees(-17.6), endAngle: .degrees(-162.4), clockwise: true)
            hull.closeSubpath()
            bc.stroke(hull, with: shade, style: bold)

            bc.stroke(Path(roundedRect: CGRect(x: 8, y: 106, width: 44, height: 9), cornerRadius: 3), with: shade, style: thin)
            bc.stroke(Path(roundedRect: CGRect(x: 372, y: 94, width: 14, height: 10), cornerRadius: 2), with: shade, style: thin)
            bc.stroke(Path(roundedRect: CGRect(x: 142, y: 115, width: 164, height: 7), cornerRadius: 3), with: shade, style: thin)
            bc.stroke(Path(roundedRect: CGRect(x: 162, y: 35, width: 42, height: 28), cornerRadius: 3), with: shade, style: thin)
            var frontWindow = Path()
            frontWindow.move(to: CGPoint(x: 217, y: 35))
            frontWindow.addLine(to: CGPoint(x: 257, y: 35))
            frontWindow.addLine(to: CGPoint(x: 273, y: 58))
            frontWindow.addLine(to: CGPoint(x: 217, y: 62))
            frontWindow.closeSubpath()
            bc.stroke(frontWindow, with: shade, style: thin)
            bc.stroke(lines([(156, 35, 156, 108), (211, 30, 211, 110), (284, 62, 284, 110), (164, 76, 179, 76), (217, 75, 232, 75)]),
                        with: shade, style: thin)
            bc.stroke(Path(roundedRect: CGRect(x: 274, y: 46, width: 8, height: 11), cornerRadius: 2), with: shade, style: thin)
            bc.stroke(Path(roundedRect: CGRect(x: 21, y: 76, width: 4, height: 14), cornerRadius: 1), with: shade, style: thin)

            // Wheels sit on the ground; rim filled in your wheel color
            for (cx, r) in [(CGFloat(96), rearR), (CGFloat(353), frontR)] {
                let cy = 160 - r
                let rim = r * 0.58
                ctx.fill(Path(ellipseIn: CGRect(x: cx - rim, y: cy - rim, width: rim * 2, height: rim * 2)),
                         with: .color(look.wheelColor.opacity(0.85)))
                ctx.stroke(Path(ellipseIn: CGRect(x: cx - r, y: cy - r, width: r * 2, height: r * 2)), with: shade, style: bold)
                ctx.stroke(Path(ellipseIn: CGRect(x: cx - rim, y: cy - rim, width: rim * 2, height: rim * 2)), with: shade, style: thin)
                ctx.stroke(Path(ellipseIn: CGRect(x: cx - 5, y: cy - 5, width: 10, height: 10)), with: shade, style: thin)
            }
            if showGround {
                ctx.stroke(lines([(0, 160, 400, 160)]), with: shade, style: thin)
            }
        }
        .accessibilityLabel("Side outline of your Gladiator")
    }
}

// MARK: - Rear outline, same drawing style

/// The back of Brian's Gladiator in the same outline style: hardtop with big rear glass and the
/// slider, tailgate with third brake light and handle, vertical taillights, flares, steel bumper
/// with tow hooks, hitch, differential and wide tires. 220 × 180 drawing space, ground at y = 172.
struct JeepRearOutline: View {
    var look: TruckLook
    var color: Color
    var showGround = true

    var body: some View {
        Canvas { ctx, size in
            let s = min(size.width / 220, size.height / 180)
            ctx.translateBy(x: (size.width - 220 * s) / 2, y: (size.height - 180 * s) / 2)
            ctx.scaleBy(x: s, y: s)

            let ts = look.tireScale
            let tireH = 66 * ts, tireW = 34 * ts
            let shift = -CGFloat(look.liftInches - 2) * 4 - (ts - 1) * 30
            let thin = StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round)
            let bold = StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round)
            let shade = GraphicsContext.Shading.color(color)

            // Tires (drawn first so the body sits in front)
            for x in [CGFloat(31), 189] {
                let rect = CGRect(x: x - tireW / 2, y: 172 - tireH, width: tireW, height: tireH)
                ctx.stroke(Path(roundedRect: rect, cornerRadius: 12), with: shade, style: bold)
                var tread = Path()
                for dx in [-tireW * 0.28, tireW * 0.28] {
                    tread.move(to: CGPoint(x: x + dx, y: rect.minY + 12))
                    tread.addLine(to: CGPoint(x: x + dx, y: rect.maxY - 10))
                }
                ctx.stroke(tread, with: shade, style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: [6, 5]))
                // Wheel lip toward the inside
                let lipX = x < 110 ? rect.maxX - 6 : rect.minX + 1
                ctx.fill(Path(roundedRect: CGRect(x: lipX, y: rect.midY - tireH * 0.22, width: 5, height: tireH * 0.44), cornerRadius: 2),
                         with: .color(look.wheelColor.opacity(0.85)))
            }
            // Axle and differential
            ctx.stroke(lines([(48, 140, 92, 140), (128, 140, 172, 140)]), with: shade, style: thin)
            ctx.stroke(Path(ellipseIn: CGRect(x: 92, y: 128, width: 36, height: 26)), with: shade, style: thin)

            var bc = ctx
            bc.translateBy(x: 0, y: shift)

            // Hardtop with rear glass and sliding window
            var top = Path()
            top.move(to: CGPoint(x: 56, y: 56))
            top.addLine(to: CGPoint(x: 60, y: 24))
            top.addQuadCurve(to: CGPoint(x: 66, y: 19), control: CGPoint(x: 61, y: 19))
            top.addLine(to: CGPoint(x: 154, y: 19))
            top.addQuadCurve(to: CGPoint(x: 160, y: 24), control: CGPoint(x: 159, y: 19))
            top.addLine(to: CGPoint(x: 164, y: 56))
            bc.stroke(top, with: shade, style: bold)
            bc.stroke(Path(roundedRect: CGRect(x: 67, y: 25, width: 86, height: 26), cornerRadius: 3), with: shade, style: thin)
            bc.stroke(Path(roundedRect: CGRect(x: 98, y: 30, width: 24, height: 13), cornerRadius: 2), with: shade, style: thin)

            // Bed and tailgate
            bc.stroke(Path(roundedRect: CGRect(x: 48, y: 56, width: 124, height: 52), cornerRadius: 3), with: shade, style: bold)
            bc.stroke(Path(roundedRect: CGRect(x: 62, y: 60, width: 96, height: 42), cornerRadius: 2), with: shade, style: thin)
            bc.fill(Path(roundedRect: CGRect(x: 96, y: 61, width: 28, height: 3), cornerRadius: 1.5), with: .color(.red.opacity(0.85)))
            bc.stroke(Path(roundedRect: CGRect(x: 100, y: 67, width: 20, height: 5), cornerRadius: 2), with: shade, style: thin)

            // Vertical taillights
            for x in [CGFloat(51), 161] {
                bc.stroke(Path(roundedRect: CGRect(x: x, y: 60, width: 8, height: 26), cornerRadius: 2), with: shade, style: thin)
                bc.fill(Path(roundedRect: CGRect(x: x + 2, y: 62, width: 4, height: 22), cornerRadius: 1), with: .color(.red.opacity(0.75)))
            }

            // Tall fender flares
            var flares = Path()
            flares.move(to: CGPoint(x: 12, y: 108))
            flares.addLine(to: CGPoint(x: 16, y: 82))
            flares.addQuadCurve(to: CGPoint(x: 26, y: 74), control: CGPoint(x: 17, y: 74))
            flares.addLine(to: CGPoint(x: 48, y: 74))
            flares.move(to: CGPoint(x: 208, y: 108))
            flares.addLine(to: CGPoint(x: 204, y: 82))
            flares.addQuadCurve(to: CGPoint(x: 194, y: 74), control: CGPoint(x: 203, y: 74))
            flares.addLine(to: CGPoint(x: 172, y: 74))
            bc.stroke(flares, with: shade, style: bold)

            // Steel bumper, tow hooks, hitch receiver
            bc.stroke(Path(roundedRect: CGRect(x: 42, y: 108, width: 136, height: 14), cornerRadius: 3), with: shade, style: bold)
            for x in [CGFloat(68), 142] {
                bc.fill(Path(roundedRect: CGRect(x: x, y: 112, width: 10, height: 6), cornerRadius: 2), with: .color(.red.opacity(0.85)))
            }
            bc.stroke(Path(roundedRect: CGRect(x: 101, y: 122, width: 18, height: 10), cornerRadius: 1.5), with: shade, style: thin)
            bc.stroke(Path(CGRect(x: 106, y: 125, width: 8, height: 5)), with: shade, style: thin)

            if showGround {
                ctx.stroke(lines([(0, 172, 220, 172)]), with: shade, style: thin)
            }
        }
        .accessibilityLabel("Rear outline of your Gladiator")
    }
}

private func lines(_ segments: [(CGFloat, CGFloat, CGFloat, CGFloat)]) -> Path {
    var p = Path()
    for (x1, y1, x2, y2) in segments {
        p.move(to: CGPoint(x: x1, y: y1))
        p.addLine(to: CGPoint(x: x2, y: y2))
    }
    return p
}

// MARK: - Tilting outlines for the gauges

/// Side outline that tilts with pitch. It faces right, so nose up turns it counter-clockwise.
struct PitchOutline: View {
    var look: TruckLook
    var angle: Double
    var color: Color
    var body: some View {
        JeepSideOutline(look: look, color: color)
            .rotationEffect(.degrees(-max(-60, min(60, angle))), anchor: UnitPoint(x: 0.5, y: 160.0 / 170))
    }
}

/// Rear outline that tilts with roll. Seen from behind, right side down turns it clockwise.
struct RollOutline: View {
    var look: TruckLook
    var angle: Double
    var color: Color
    var body: some View {
        JeepRearOutline(look: look, color: color)
            .rotationEffect(.degrees(max(-60, min(60, angle))), anchor: UnitPoint(x: 0.5, y: 172.0 / 180))
    }
}

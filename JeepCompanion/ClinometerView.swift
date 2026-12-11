import SwiftUI

/// Late-90s dash-top clinometer: black housing, dark green-gray faces, gray and red segment
/// scales, white 40–0–40 number scales and a compass ball with a glowing green N.
/// Angles come from the phone's motion sensor; heading from GPS (or the magnetic compass).
/// The Gladiator's own incline and compass data sit behind its Secure Gateway.
struct ClinometerView: View {
    @EnvironmentObject private var motion: MotionModel
    @EnvironmentObject private var gps: GPSHeading
    @Environment(\.verticalSizeClass) private var verticalSize
    @AppStorage("compassSource") private var compassSource = "gps"

    private var heading: Double? { compassSource == "gps" ? gps.heading : motion.heading }
    private var headingIsLive: Bool { compassSource == "gps" ? gps.isLive : motion.heading != nil }

    var body: some View {
        NavigationStack {
            ScrollView {
                TruckLookReader { look in
                    VStack(spacing: 16) {
                        RetroHousing {
                            if verticalSize == .compact {
                                HStack(spacing: 6) {
                                    RetroClinoDial(kind: .pitch, angle: motion.pitch, look: look)
                                    RetroNumberScale()
                                    RetroCompassBall(heading: heading, live: headingIsLive).frame(maxWidth: 200)
                                    RetroNumberScale()
                                    RetroClinoDial(kind: .roll, angle: motion.roll, look: look)
                                }
                                .frame(maxHeight: 230)
                            } else {
                                VStack(spacing: 14) {
                                    RetroCompassBall(heading: heading, live: headingIsLive).frame(maxWidth: 230)
                                    HStack(spacing: 4) {
                                        RetroClinoDial(kind: .pitch, angle: motion.pitch, look: look)
                                        RetroNumberScale()
                                        RetroClinoDial(kind: .roll, angle: motion.roll, look: look)
                                    }
                                }
                            }
                        }
                        Text(footnote)
                            .font(.footnote)
                            .foregroundStyle(Retro.white.opacity(0.6))
                            .multilineTextAlignment(.center)
                            .padding(.horizontal)
                    }
                    .padding()
                    .frame(maxWidth: .infinity)
                }
            }
            .background(Retro.panel.ignoresSafeArea())
            .navigationTitle("Clinometer")
            .toolbarBackground(Retro.panel, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .connectionToolbar("Clinometer")
        }
    }

    private var footnote: String {
        var text = motion.isCalibrated
            ? "Pitch and roll from the phone's motion sensor."
            : "Calibrate on flat ground from the Off-Road screen for accurate pitch and roll."
        if compassSource == "gps" {
            text += headingIsLive ? " Heading from GPS." : " Heading from GPS: shows the last direction you drove until you're moving."
        } else {
            text += " Magnetic heading. Unreliable on a MagSafe mount."
        }
        return text
    }
}

enum Retro {
    static let panel = Color(red: 0.07, green: 0.08, blue: 0.075)
    static let housing = Color(red: 0.10, green: 0.11, blue: 0.105)
    static let face = Color(red: 0.16, green: 0.20, blue: 0.18)
    static let white = Color(red: 0.93, green: 0.94, blue: 0.91)
    static let gray = Color(red: 0.72, green: 0.74, blue: 0.71)
    static let orange = Color(red: 0.91, green: 0.42, blue: 0.13)
    static let red = Color(red: 0.84, green: 0.16, blue: 0.12)
    static let green = Color(red: 0.42, green: 0.94, blue: 0.40)

    static func label(_ size: CGFloat) -> Font { .system(size: size, weight: .heavy, design: .rounded) }
    static func digits(_ size: CGFloat) -> Font { .system(size: size, weight: .semibold, design: .monospaced) }
}

/// The molded black housing the gauges sit in.
struct RetroHousing<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(16)
            .background(
                RoundedRectangle(cornerRadius: 34, style: .continuous)
                    .fill(Retro.housing)
                    .overlay(
                        RoundedRectangle(cornerRadius: 34, style: .continuous)
                            .strokeBorder(LinearGradient(colors: [Color.white.opacity(0.18), Color.black.opacity(0.6)],
                                                         startPoint: .top, endPoint: .bottom), lineWidth: 2)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 26, style: .continuous)
                            .strokeBorder(Color.black.opacity(0.7), lineWidth: 3)
                            .padding(8)
                    )
            )
    }
}

// MARK: - Clinometer dial

/// One dial: the Jeep outline tilts with the truck, and the ring lights up from 0° to the
/// current angle on both sides, each 5° segment green through yellow to red.
struct RetroClinoDial: View {
    enum Kind { case pitch, roll }
    let kind: Kind
    let angle: Double
    let look: TruckLook

    /// On-screen rotation, clockwise positive. The side outline faces right, so nose up turns it counter-clockwise.
    private var rotation: Double { max(-60, min(60, kind == .pitch ? -angle : angle)) }
    private var caution: Double { Prefs.double(kind == .pitch ? Prefs.pitchCaution : Prefs.rollCaution) }
    private var danger: Double { Prefs.double(kind == .pitch ? Prefs.pitchDanger : Prefs.rollDanger) }
    private var color: Color { Severity.color(angle: angle, caution: caution, danger: danger) }

    var body: some View {
        VStack(spacing: 6) {
            GeometryReader { geo in
                let size = min(geo.size.width, geo.size.height)
                let w = size * (kind == .pitch ? 0.62 : 0.42)
                let h = w * (kind == .pitch ? 170.0 / 400 : 180.0 / 220)
                let groundFrac = kind == .pitch ? 160.0 / 170 : 172.0 / 180
                ZStack {
                    SegmentRing(size: size, rotation: rotation, caution: caution, danger: danger)
                    Circle().fill(Color.black).padding(size * 0.11)
                    Circle().fill(Retro.face).padding(size * 0.14)
                    Group {
                        if kind == .pitch {
                            JeepSideOutline(look: look, color: color, showGround: false)
                        } else {
                            JeepRearOutline(look: look, color: color, showGround: false)
                        }
                    }
                    .frame(width: w, height: h)
                    .overlay(alignment: .top) {
                        // The indicator line the outline sits on, reaching out toward the lit segments
                        Capsule().fill(color).frame(width: size * 0.72, height: 2)
                            .offset(y: groundFrac * h - 1)
                    }
                    .shadow(color: color.opacity(0.7), radius: 5)
                    .rotationEffect(.degrees(rotation), anchor: UnitPoint(x: 0.5, y: groundFrac))
                    .offset(y: size * 0.1 - (groundFrac * h - h / 2))
                    .animation(.interpolatingSpring(stiffness: 60, damping: 9), value: rotation)
                    Text(kind == .pitch ? "PITCHING" : "ROLLING")
                        .font(Retro.label(size * 0.065))
                        .tracking(1)
                        .foregroundStyle(Retro.white.opacity(0.85))
                        .offset(y: size * 0.25)
                }
                .frame(width: size, height: size)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .aspectRatio(1, contentMode: .fit)

            Text("\(abs(angle).formatted(.number.precision(.fractionLength(1))))°")
                .font(Retro.digits(22))
                .foregroundStyle(color)
                .shadow(color: color.opacity(0.6), radius: 4)
                .contentTransition(.numericText())
            Text(caption)
                .font(Retro.label(10))
                .tracking(1)
                .foregroundStyle(Retro.white.opacity(0.6))
        }
    }

    private var caption: String {
        if abs(angle) < 0.5 { return "LEVEL" }
        if abs(angle) >= danger { return "DANGER" }
        switch kind {
        case .pitch: return angle > 0 ? "NOSE UP" : "NOSE DOWN"
        case .roll: return angle > 0 ? "RIGHT SIDE DOWN" : "LEFT SIDE DOWN"
        }
    }
}

/// Ring of 5° segments. 3 and 9 o'clock are 0°. Segments between 0° and the current tilt light up
/// on both sides in their own severity color; the unlit danger zone shows faint red.
struct SegmentRing: View {
    let size: CGFloat
    let rotation: Double
    let caution: Double
    let danger: Double

    var body: some View {
        Canvas { ctx, _ in
            let c = CGPoint(x: size / 2, y: size / 2)
            let outer = size / 2 - 1
            let inner = outer - size * 0.085
            for i in 0..<72 {
                let mid = Double(i) * 5 + 2.5 - 180          // −180…180, 0 = 3 o'clock, clockwise positive
                // Degree this segment stands for, measured from the nearer horizontal (3 or 9 o'clock)
                var value = mid
                if value > 90 { value -= 180 } else if value < -90 { value += 180 }
                let lit = abs(value) <= abs(rotation) + 0.01 && (value == 0 || (value > 0) == (rotation > 0)) && abs(rotation) >= 2.5
                let color: Color
                if lit {
                    color = Severity.color(angle: value, caution: caution, danger: danger)
                } else if abs(value) >= danger && abs(value) <= 60 {
                    color = Retro.red.opacity(0.3)
                } else {
                    color = Retro.gray.opacity(abs(value) <= 60 ? 0.22 : 0.1)
                }
                var seg = Path()
                seg.addArc(center: c, radius: outer, startAngle: .degrees(mid - 2), endAngle: .degrees(mid + 2), clockwise: false)
                seg.addArc(center: c, radius: inner, startAngle: .degrees(mid + 2), endAngle: .degrees(mid - 2), clockwise: true)
                seg.closeSubpath()
                ctx.fill(seg, with: .color(color))
            }
        }
        .frame(width: size, height: size)
    }
}

/// The white "40 30 20 10 0 10 20 30 40" scale printed between the dials.
struct RetroNumberScale: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array([40, 30, 20, 10, 0, 10, 20, 30, 40].enumerated()), id: \.offset) { _, n in
                HStack(spacing: 2) {
                    Text("-").foregroundStyle(Retro.white.opacity(0.6))
                    Text("\(n)")
                        .foregroundStyle(n >= 30 ? Retro.orange : Retro.white)
                }
                .font(Retro.label(11))
                .frame(maxHeight: .infinity)
            }
        }
        .frame(width: 30)
        .padding(.vertical, 6)
        .accessibilityHidden(true)
    }
}

// MARK: - Compass ball

/// A dark compass ball seen from the side: a heading band that scrolls past a center line,
/// with a glowing green N, like the floating card in a dash compass.
struct RetroCompassBall: View {
    let heading: Double?
    let live: Bool

    private static let points = ["N", "NE", "E", "SE", "S", "SW", "W", "NW"]

    private var headingText: String {
        guard let h = heading else { return "---" }
        let point = Self.points[Int((h + 22.5) / 45) % 8]
        return String(format: "%@ %03d°", point, Int(h.rounded()) % 360)
    }

    var body: some View {
        VStack(spacing: 8) {
            GeometryReader { geo in
                let size = min(geo.size.width, geo.size.height)
                ZStack {
                    Circle().fill(Color.black)
                    Circle()
                        .fill(RadialGradient(colors: [Color(red: 0.16, green: 0.20, blue: 0.18), Color(red: 0.03, green: 0.04, blue: 0.035)],
                                             center: UnitPoint(x: 0.4, y: 0.3), startRadius: 2, endRadius: size * 0.55))
                        .padding(size * 0.05)
                    CompassBand(heading: heading ?? 0, size: size)
                        .clipShape(Circle().inset(by: size * 0.06))
                        .opacity(heading == nil ? 0.35 : 1)
                    // Center line and glass highlight
                    Rectangle().fill(Retro.white).frame(width: 1.5, height: size * 0.42).offset(y: -size * 0.02)
                    Ellipse()
                        .fill(Color.white.opacity(0.08))
                        .frame(width: size * 0.55, height: size * 0.22)
                        .offset(x: -size * 0.08, y: -size * 0.27)
                    Circle().strokeBorder(Retro.white.opacity(0.35), lineWidth: 1.5).padding(size * 0.05)
                }
                .frame(width: size, height: size)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .aspectRatio(1, contentMode: .fit)

            Text(headingText)
                .font(Retro.digits(22))
                .foregroundStyle(Retro.green.opacity(live ? 1 : 0.55))
                .shadow(color: Retro.green.opacity(live ? 0.6 : 0), radius: 4)
            Text(heading == nil ? "WAITING FOR GPS" : (live ? "HEADING" : "LAST HEADING"))
                .font(Retro.label(10))
                .tracking(1)
                .foregroundStyle(Retro.white.opacity(0.6))
        }
    }
}

/// The scrolling band: letters and ticks for ±80° around the current heading, squeezed toward
/// the edges so it reads like the curved surface of a ball.
struct CompassBand: View {
    let heading: Double
    let size: CGFloat

    var body: some View {
        Canvas { ctx, _ in
            let cx = size / 2
            let bandY = size * 0.5
            let radius = size * 0.44
            let labels: [Int: String] = [0: "N", 45: "NE", 90: "E", 135: "SE", 180: "S", 225: "SW", 270: "W", 315: "NW"]
            for step in stride(from: -80, through: 80, by: 5) {
                let raw = heading + Double(step)
                let deg = ((Int((raw / 5).rounded()) * 5) % 360 + 360) % 360
                let delta = Double(deg) - heading
                let wrapped = (delta + 540).truncatingRemainder(dividingBy: 360) - 180
                guard abs(wrapped) <= 80 else { continue }
                let x = cx + CGFloat(sin(wrapped * .pi / 180)) * radius
                let fade = 1 - abs(wrapped) / 95
                if let label = labels[deg] {
                    let isNorth = label == "N"
                    let text = Text(label)
                        .font(Retro.label(size * (label.count == 1 ? 0.15 : 0.09)))
                        .foregroundStyle(isNorth ? Retro.green : Retro.white)
                    ctx.opacity = fade
                    if isNorth {
                        var glow = ctx
                        glow.addFilter(.shadow(color: Retro.green.opacity(0.9), radius: 6))
                        glow.draw(text, at: CGPoint(x: x, y: bandY - size * 0.11))
                    } else {
                        ctx.draw(text, at: CGPoint(x: x, y: bandY - size * 0.11))
                    }
                } else if deg % 30 == 0 {
                    ctx.opacity = fade
                    ctx.draw(Text("\(deg / 10)").font(Retro.label(size * 0.06)).foregroundStyle(Retro.white.opacity(0.8)),
                             at: CGPoint(x: x, y: bandY - size * 0.11))
                }
                ctx.opacity = fade
                let long = deg % 15 == 0
                var tick = Path()
                tick.move(to: CGPoint(x: x, y: bandY + size * 0.02))
                tick.addLine(to: CGPoint(x: x, y: bandY + size * (long ? 0.13 : 0.08)))
                ctx.stroke(tick, with: .color(Retro.white.opacity(0.9)), lineWidth: long ? 1.6 : 0.9)
            }
            ctx.opacity = 1
            // Thin band edges
            for y in [bandY + size * 0.015, bandY + size * 0.145] {
                ctx.fill(Path(CGRect(x: size * 0.08, y: y, width: size * 0.84, height: 0.8)), with: .color(Retro.white.opacity(0.25)))
            }
        }
        .frame(width: size, height: size)
    }
}

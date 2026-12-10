import SwiftUI

struct CampingView: View {
    @EnvironmentObject private var vehicle: VehicleModel
    @EnvironmentObject private var motion: MotionModel

    var body: some View {
        NavigationStack {
            List {
                if vehicle.isDemo {
                    SimulatedBanner().listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
                }

                Section {
                    BubbleLevel(pitch: motion.pitch, roll: motion.roll)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                    ForEach(levelAdvice, id: \.self) { line in
                        Label(line, systemImage: line == "Level for sleeping" ? "checkmark.circle.fill" : "arrow.up.circle")
                            .foregroundStyle(line == "Level for sleeping" ? .green : .primary)
                    }
                } header: {
                    Text("Campsite level")
                } footer: {
                    Text("From the phone's motion sensor. Calibrate on the Off-Road tab first.")
                }

                Section {
                    LabeledContent {
                        if vehicle.isConnected && !vehicle.isSupported(.ambient) {
                            Text("Not reported by this Jeep").foregroundStyle(.secondary)
                        } else {
                            Text(vehicle.display(.ambient) + (vehicle.values[.ambient] != nil ? " °F" : ""))
                                .monospacedDigit()
                        }
                    } label: {
                        Label("Outside temp", systemImage: "thermometer.sun.fill")
                    }
                } header: {
                    Text("Outside")
                } footer: {
                    Text("From the Jeep's ambient air sensor (OBD-II PID 46). It reads high after driving until air flows over it.")
                }
            }
            .navigationTitle("Camping")
            .connectionToolbar()
        }
    }

    /// Plain-language directions for leveling, using a 1° tolerance.
    private var levelAdvice: [String] {
        var lines: [String] = []
        if motion.pitch > 1 { lines.append("Front is high by \(deg(motion.pitch)). Raise the rear or lower the front.") }
        if motion.pitch < -1 { lines.append("Rear is high by \(deg(-motion.pitch)). Raise the front.") }
        if motion.roll > 1 { lines.append("Right side is low by \(deg(motion.roll)). Raise the right side.") }
        if motion.roll < -1 { lines.append("Left side is low by \(deg(-motion.roll)). Raise the left side.") }
        return lines.isEmpty ? ["Level for sleeping"] : lines
    }

    private func deg(_ v: Double) -> String { "\(v.formatted(.number.precision(.fractionLength(1))))°" }
}

/// Top-down bubble level. The bubble drifts toward the high side, like a real one.
struct BubbleLevel: View {
    let pitch: Double
    let roll: Double
    private let size: CGFloat = 200
    private let maxDegrees = 10.0

    var body: some View {
        let scale = Double(size / 2 - 22) / maxDegrees
        let x = -max(-maxDegrees, min(maxDegrees, roll)) * scale     // right side low → bubble moves left
        let y = -max(-maxDegrees, min(maxDegrees, pitch)) * scale    // nose high → bubble moves to the front (up)
        let level = abs(pitch) <= 1 && abs(roll) <= 1

        ZStack {
            Circle().fill(Color(.tertiarySystemFill))
            Circle().stroke(Color.secondary.opacity(0.3), lineWidth: 1).frame(width: size * 0.25)
            Circle().stroke(Color.secondary.opacity(0.15), lineWidth: 1).frame(width: size * 0.6)
            Text("FRONT").font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                .offset(y: -size / 2 + 14)
            Circle()
                .fill(level ? Color.green : Color.orange)
                .frame(width: 34, height: 34)
                .shadow(radius: 2)
                .offset(x: x, y: y)
                .animation(.spring(duration: 0.3), value: x)
                .animation(.spring(duration: 0.3), value: y)
        }
        .frame(width: size, height: size)
    }
}

import SwiftUI

struct OffRoadView: View {
    @EnvironmentObject private var vehicle: VehicleModel
    @EnvironmentObject private var motion: MotionModel
    @State private var confirmCalibrate = false

    var body: some View {
        NavigationStack {
            List {
                if vehicle.isDemo {
                    SimulatedBanner().listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
                }

                Section {
                    HStack(spacing: 0) {
                        AttitudeDial(title: "Pitch", symbol: "car.side.fill", angle: motion.pitch,
                                     caption: motion.pitch >= 0 ? "Nose up" : "Nose down")
                        Divider()
                        AttitudeDial(title: "Roll", symbol: "car.rear.fill", angle: motion.roll,
                                     caption: motion.roll >= 0 ? "Right side down" : "Left side down")
                    }
                    .padding(.vertical, 8)
                    Button("Calibrate on flat ground", systemImage: "scope") { confirmCalibrate = true }
                } header: {
                    Text("Angle")
                } footer: {
                    Text(motion.isCalibrated
                         ? "From the phone's motion sensor, not OBD-II. Keep the phone in the same mount you calibrated in."
                         : "From the phone's motion sensor, not OBD-II. Put the phone in its mount, park on flat ground and calibrate.")
                }

                Section("Temperatures") {
                    TempRow(pid: .coolant, warnAbove: Prefs.double(Prefs.coolantWarn))
                    TempRow(pid: .intake, warnAbove: 150)
                }

                TrailSection()
            }
            .navigationTitle("Off-Road")
            .connectionToolbar("Off-Road")
            .confirmationDialog("Is the Jeep parked on flat, level ground with the phone in its mount?",
                                isPresented: $confirmCalibrate, titleVisibility: .visible) {
                Button("Calibrate now") { motion.calibrate() }
            }
        }
    }
}

struct AttitudeDial: View {
    let title: String
    let symbol: String
    let angle: Double
    let caption: String

    private var isPitch: Bool { title == "Pitch" }
    private var color: Color { isPitch ? Severity.pitchColor(angle) : Severity.rollColor(angle) }

    var body: some View {
        VStack(spacing: 8) {
            Text(title).font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
            ZStack {
                Circle().stroke(color.opacity(0.35), lineWidth: 2)
                TruckLookReader { look in
                    if isPitch {
                        PitchOutline(look: look, angle: angle, color: color).frame(width: 104, height: 46)
                    } else {
                        RollOutline(look: look, angle: angle, color: color).frame(width: 76, height: 62)
                    }
                }
                .shadow(color: color.opacity(0.6), radius: 4)
            }
            .frame(width: 116, height: 116)
            .animation(.easeOut(duration: 0.25), value: angle)
            Text("\(abs(angle).formatted(.number.precision(.fractionLength(1))))°")
                .font(.system(.title2, design: .rounded).weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(color)
                .contentTransition(.numericText())
            Text(abs(angle) < 0.5 ? "Level" : caption).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }
}

struct TempRow: View {
    @EnvironmentObject private var vehicle: VehicleModel
    let pid: PID
    let warnAbove: Double

    var body: some View {
        let v = vehicle.isConnected ? vehicle.values[pid] : nil
        let hot = (v ?? 0) > warnAbove
        LabeledContent {
            HStack(spacing: 4) {
                if hot { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.red) }
                Text(vehicle.display(pid) + (v != nil ? " °F" : ""))
                    .monospacedDigit()
                    .foregroundStyle(hot ? Color.red : .primary)
            }
        } label: {
            Label(pid.title, systemImage: pid.symbol)
        }
    }
}

private struct TotalTile: View {
    let value: String
    let unit: String
    let label: String

    var body: some View {
        VStack(spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(value).font(.system(.title2, design: .rounded).weight(.semibold)).monospacedDigit()
                if !unit.isEmpty { Text(unit).font(.caption).foregroundStyle(.secondary) }
            }
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }
}

struct TrailSection: View {
    @EnvironmentObject private var vehicle: VehicleModel
    @State private var confirmEnd = false

    var body: some View {
        Section {
            if let trail = vehicle.activeTrail {
                LabeledContent("Started", value: trail.start.formatted(date: .omitted, time: .shortened))
                LabeledContent("Distance", value: "\(trail.miles.formatted(.number.precision(.fractionLength(1)))) mi")
                LabeledContent("Engine time", value: Duration.seconds(trail.engineSeconds).formatted(.time(pattern: .hourMinute)))
                LabeledContent("Stalls", value: "\(trail.stalls)")
                Button("End trail", systemImage: "flag.checkered", role: .destructive) { confirmEnd = true }
            } else {
                Button("Start a trail", systemImage: "flag.fill") { vehicle.startTrail() }
            }
        } header: {
            Text("Trail tracker")
        } footer: {
            Text("Miles come from the speed reading. Trail time runs from Start to End, through stalls and restarts.")
        }

        Section {
            let totals = vehicle.offRoadTotals
            HStack(spacing: 0) {
                TotalTile(value: totals.miles.formatted(.number.precision(.fractionLength(1))), unit: "mi", label: "Miles")
                Divider()
                TotalTile(value: (totals.seconds / 3600).formatted(.number.precision(.fractionLength(1))), unit: "h", label: "Hours")
                Divider()
                TotalTile(value: "\(totals.trails)", unit: "", label: "Trails")
            }
            .padding(.vertical, 4)
            if vehicle.trailHistory.isEmpty {
                Text("Finished trails show here.").foregroundStyle(.secondary)
            }
            ForEach(vehicle.trailHistory.prefix(5)) { t in
                HStack(alignment: .firstTextBaseline) {
                    Text(t.start.formatted(.dateTime.month(.abbreviated).day()))
                        .font(.subheadline.weight(.semibold))
                        .frame(width: 64, alignment: .leading)
                    Text("\(t.miles.formatted(.number.precision(.fractionLength(1)))) mi · \(Duration.seconds(t.duration).formatted(.time(pattern: .hourMinute)))")
                        .monospacedDigit()
                    Spacer()
                    Text("\(t.stalls) stall\(t.stalls == 1 ? "" : "s")").font(.caption).foregroundStyle(.secondary)
                }
            }
        } header: {
            Text("Lifetime off-road")
        } footer: {
            Text("Totals include every trail you've finished, plus the one you're on. The list shows your last 5.")
        }
        .confirmationDialog("End this trail?", isPresented: $confirmEnd, titleVisibility: .visible) {
            Button("End trail", role: .destructive) { vehicle.endTrail() }
        }
    }
}

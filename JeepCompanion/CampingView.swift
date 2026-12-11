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

                CampPrepSections(isCalibrated: motion.isCalibrated)
            }
            .navigationTitle("Camping")
            .connectionToolbar("Camping")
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

// MARK: - Camp prep (ported from the simulator's Camp Prep screen)

enum CampChecklist {
    static let groups: [(name: String, items: [String])] = [
        ("Core gear", ["Water", "Meals", "Beer", "Cooler", "Jacket / warm layers", "Extra fuel", "Spare batteries",
                       "Tent", "Sleeping bag", "Sleeping pad"]),
        ("Safety and recovery", ["First-aid kit", "Headlamp / flashlight", "Recovery strap and shackles",
                                 "Tire repair kit and air compressor", "Fire extinguisher", "Offline maps downloaded",
                                 "Phone and power bank charged"]),
        ("Camp comfort", ["Camp stove and fuel", "Fire starter / lighter", "Camp chairs", "Trash bags",
                          "Toilet paper and trowel", "Bug spray and sunscreen"]),
    ]
    static let all = groups.flatMap(\.items)
    /// A checked item stays checked this long after you tick it, then clears for the next trip.
    static let keepFor: TimeInterval = 24 * 3600

    /// Stored as one "item<TAB>time ticked" line per checked item.
    static func parse(_ raw: String) -> [String: Date] {
        var out: [String: Date] = [:]
        for line in raw.split(separator: "\n") {
            let parts = line.split(separator: "\t", maxSplits: 1)
            let name = String(parts[0])
            let at = parts.count > 1 ? Double(parts[1]).map(Date.init(timeIntervalSince1970:)) ?? Date() : Date()
            out[name] = at
        }
        return out
    }

    static func encode(_ items: [String: Date]) -> String {
        items.sorted { $0.key < $1.key }
            .map { "\($0.key)\t\(Int($0.value.timeIntervalSince1970))" }
            .joined(separator: "\n")
    }

    /// Items ticked within the last 24 hours.
    static func checked(_ raw: String, now: Date = Date()) -> Set<String> {
        Set(parse(raw).filter { now.timeIntervalSince($0.value) < keepFor }.keys)
    }
    /// Fuel is worth this many checklist items toward the readiness score.
    static let fuelPoints = 5.0
}

struct CampPrepSections: View {
    let isCalibrated: Bool
    @EnvironmentObject private var vehicle: VehicleModel
    @AppStorage("campChecked") private var checkedRaw = ""
    @AppStorage("goingCamping") private var going = false
    @State private var confirmReset = false

    private var checked: Set<String> { CampChecklist.checked(checkedRaw) }

    var body: some View {
        Section {
            Toggle(isOn: $going) { Label("I'm going camping", systemImage: "tent.fill") }
            if going && !isCalibrated {
                Label("Calibrate on flat ground before you leave (your driveway works) so the level reads true at camp. It's on the Off-Road screen.",
                      systemImage: "scope")
                    .font(.footnote)
                    .foregroundStyle(.orange)
            }
            readiness
        } header: {
            Text("Camp prep")
        }

        ForEach(CampChecklist.groups, id: \.name) { group in
            Section {
                ForEach(group.items, id: \.self) { item in
                    let on = checked.contains(item)
                    Button { toggle(item) } label: {
                        HStack(spacing: 12) {
                            Image(systemName: on ? "checkmark.circle.fill" : "circle")
                                .font(.title3)
                                .foregroundStyle(on ? Color.green : Color.secondary)
                            Text(item).foregroundStyle(.primary)
                        }
                    }
                    .sensoryFeedback(.selection, trigger: on)
                }
            } header: {
                Text(group.name)
            } footer: {
                if group.name == CampChecklist.groups.last?.name {
                    Text("Ticked items stay ticked for 24 hours, then clear for the next trip.")
                }
            }
        }

        Section {
            Button("Reset checklist", systemImage: "arrow.counterclockwise", role: .destructive) { confirmReset = true }
                .confirmationDialog("Uncheck every item?", isPresented: $confirmReset, titleVisibility: .visible) {
                    Button("Reset checklist", role: .destructive) { checkedRaw = "" }
                }
        }
    }

    private var readiness: some View {
        // Live reading when connected; otherwise the last one read from the Jeep, so the list works at home.
        let live = vehicle.isConnected ? vehicle.values[.fuelLevel] : nil
        let saved = live == nil ? vehicle.lastFuel : nil
        let fuel = live ?? saved?.percent                       // OBD-II PID 2F, percent
        let packed = CampChecklist.all.filter(checked.contains).count
        let fuelScore = fuel.map { CampChecklist.fuelPoints * min(1, $0 / 100) } ?? 0
        let total = Double(CampChecklist.all.count) + CampChecklist.fuelPoints
        let score = (Double(packed) + fuelScore) / total
        let fuelOK = (fuel ?? 0) >= 75
        let color = Color(hue: score * 120 / 360, saturation: 0.72, brightness: 0.78)
        let verdict = score >= 0.9 && fuelOK ? "Ready to roll"
            : score > 0.7 ? "Good enough"
            : score > 0.5 ? "Fuck it, good enough"
            : score >= 0.3 ? "Getting started" : "Not ready"

        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 16) {
                TruckLookReader { look in
                    JeepRearOutline(look: look, color: color)
                        .frame(width: 96, height: 80)
                        .shadow(color: color.opacity(0.6), radius: 6)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(Int((score * 100).rounded()))%")
                        .font(.system(size: 36, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(color)
                    Text(verdict).font(.headline)
                    Text("\(packed) of \(CampChecklist.all.count) packed")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            Label {
                if let fuel {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(fuelOK ? "Fuel \(Int(fuel))%: at or above ¾, fuel check passed"
                                    : "Fuel \(Int(fuel))%: below ¾, top off before heading out")
                        if let saved {
                            Text("Last read from the Jeep \(saved.at.formatted(.relative(presentation: .named))). Updates when you start it.")
                                .foregroundStyle(.secondary)
                        }
                    }
                } else {
                    Text("Fuel not read yet. Connect to the Jeep once to count it.")
                }
            } icon: {
                Image(systemName: "fuelpump.fill").foregroundStyle(fuel == nil ? Color.secondary : fuelOK ? Color.green : Color.orange)
            }
            .font(.footnote)
        }
        .padding(.vertical, 4)
        .animation(.snappy, value: score)
    }

    private func toggle(_ item: String) {
        let now = Date()
        var items = CampChecklist.parse(checkedRaw).filter { now.timeIntervalSince($0.value) < CampChecklist.keepFor }
        if items[item] != nil { items[item] = nil } else { items[item] = now }
        checkedRaw = CampChecklist.encode(items)
    }
}

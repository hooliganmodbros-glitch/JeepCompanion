import SwiftUI

struct DashboardView: View {
    @EnvironmentObject private var vehicle: VehicleModel
    @AppStorage(Prefs.coolantWarn.0) private var coolantWarn = Prefs.coolantWarn.1
    @Environment(\.verticalSizeClass) private var verticalSize

    private var landscape: Bool { verticalSize == .compact }
    private var columns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: 12), count: landscape ? 4 : 2)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    SimulatedBanner()
                    if let error = vehicle.lastError {
                        Label(error, systemImage: "exclamationmark.circle.fill")
                            .font(.footnote)
                            .foregroundStyle(.red)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    if vehicle.mode == .disconnected {
                        NotConnectedCard()
                    }
                    WarningLightsCard()

                    if landscape {
                        HStack(alignment: .top, spacing: 12) {
                            FuelCard()
                            CodesSummaryCard()
                        }
                    } else {
                        FuelCard()
                        CodesSummaryCard()
                    }

                    LazyVGrid(columns: columns, spacing: 12) {
                        ReadingTile(pid: .rpm, range: 0...6500, warnAbove: 6000)
                        ReadingTile(pid: .speed, range: 0...100)
                        ReadingTile(pid: .coolant, range: 100...260, warnAbove: coolantWarn)
                        ReadingTile(pid: .oilTemp, range: 100...300, warnAbove: 260)
                        ReadingTile(pid: .throttle, range: 0...100)
                        ReadingTile(pid: .load, range: 0...100)
                        ReadingTile(pid: .maf, range: 0...150)
                        ReadingTile(pid: .intake, range: 0...200, warnAbove: 150)
                        ReadingTile(pid: .moduleVoltage, range: 11...15.5, warnBelow: 12.0)
                        ReadingTile(pid: .fuelRate, range: 0...10)
                    }

                    if landscape {
                        HStack(alignment: .top, spacing: 12) {
                            FuelTrimCard()
                            TripCard()
                        }
                    } else {
                        FuelTrimCard()
                        TripCard()
                    }
                }
                .padding()
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Dashboard")
            .connectionToolbar("Dashboard")
        }
    }
}

struct NotConnectedCard: View {
    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 6) {
                Label("Not connected", systemImage: "antenna.radiowaves.left.and.right.slash")
                    .font(.headline)
                Text("Plug in the adapter, turn the key on, then tap Connect.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

struct ReadingTile: View {
    @EnvironmentObject private var vehicle: VehicleModel
    let pid: PID
    var range: ClosedRange<Double>? = nil
    var warnAbove: Double? = nil
    var warnBelow: Double? = nil

    private var value: Double? { vehicle.isConnected ? vehicle.values[pid] : nil }
    private var isWarning: Bool {
        guard let v = value else { return false }
        if let hi = warnAbove, v > hi { return true }
        if let lo = warnBelow, v < lo { return true }
        return false
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(pid.title, systemImage: pid.symbol)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(vehicle.display(pid))
                    .font(.system(.title, design: .rounded).weight(.semibold))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .foregroundStyle(isWarning ? Color.red : .primary)
                if value != nil {
                    Text(pid.unit).font(.subheadline).foregroundStyle(.secondary)
                }
            }
            if let range {
                Gauge(value: min(max(value ?? range.lowerBound, range.lowerBound), range.upperBound), in: range) {
                    EmptyView()
                }
                .gaugeStyle(.accessoryLinearCapacity)
                .tint(isWarning ? Color.red : Color.accentColor)
                .opacity(value == nil ? 0.3 : 1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .animation(.default, value: value)
    }
}

struct FuelCard: View {
    @EnvironmentObject private var vehicle: VehicleModel

    var body: some View {
        Card {
            HStack(spacing: 16) {
                Gauge(value: (vehicle.isConnected ? vehicle.values[.fuelLevel] : nil) ?? 0, in: 0...100) {
                    Image(systemName: "fuelpump.fill")
                } currentValueLabel: {
                    Text(vehicle.display(.fuelLevel))
                }
                .gaugeStyle(.accessoryCircularCapacity)
                .tint(fuelColor)
                .scaleEffect(1.2)
                .frame(width: 64, height: 64)

                VStack(alignment: .leading, spacing: 4) {
                    Text("Fuel").font(.headline)
                    if !vehicle.isSupported(.fuelLevel) {
                        Text("This Jeep doesn't report fuel level over OBD-II.")
                            .font(.subheadline).foregroundStyle(.secondary)
                    } else if let gal = vehicle.fuelGallons, let range = vehicle.estimatedRange {
                        Text("\(gal.formatted(.number.precision(.fractionLength(1)))) gal · about \(Int(range)) mi to empty")
                            .font(.subheadline)
                        Text("Estimated at \(VehicleModel.estimatedMPG.formatted(.number.precision(.fractionLength(0...1)))) MPG; change it in Settings")
                            .font(.caption).foregroundStyle(.secondary)
                    } else {
                        Text("Waiting for the Jeep…").font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 0)
            }
        }
    }

    private var fuelColor: Color {
        let v = vehicle.values[.fuelLevel] ?? 100
        let low = Prefs.double(Prefs.lowFuel)
        return v < low ? .red : v < low * 2 ? .orange : .green
    }
}

/// Trouble codes on the Dashboard. Press and hold a code to ignore it here.
struct CodesSummaryCard: View {
    @EnvironmentObject private var vehicle: VehicleModel

    var body: some View {
        if vehicle.isConnected {
            let codes = vehicle.activeCodes
            let ignored = vehicle.ignoredCodes.filter { (vehicle.storedCodes + vehicle.pendingCodes).contains($0) }.count
            Card {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 12) {
                        Image(systemName: codes.isEmpty ? "checkmark.seal.fill" : "engine.combustion.fill")
                            .font(.title2)
                            .foregroundStyle(codes.isEmpty ? .green : .orange)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(codes.isEmpty ? "No trouble codes" : "\(codes.count) trouble code\(codes.count == 1 ? "" : "s")")
                                .font(.headline)
                            Text(vehicle.milOn ? "Check engine light is on" : "Check engine light is off")
                                .font(.subheadline).foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 0)
                    }
                    ForEach(codes, id: \.self) { code in
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            Text(code).font(.subheadline.monospaced().weight(.semibold))
                            Text(DTCInfo.describe(code)).font(.footnote).foregroundStyle(.secondary).lineLimit(2)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(10)
                        .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .contentShape(.contextMenuPreview, RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .contextMenu {
                            Button("Ignore \(code)", systemImage: "eye.slash") {
                                withAnimation { vehicle.ignore(code) }
                            }
                            if let url = DTCInfo.videoSearchURL(for: code) {
                                Link(destination: url) { Label("Repair videos", systemImage: "play.rectangle") }
                            }
                        } preview: {
                            VStack(alignment: .leading, spacing: 6) {
                                Text(code).font(.title3.monospaced().weight(.semibold))
                                Text(DTCInfo.describe(code)).font(.subheadline)
                            }
                            .padding()
                            .frame(width: 300, alignment: .leading)
                        }
                    }
                    if !codes.isEmpty || ignored > 0 {
                        Text(ignored > 0
                             ? "\(ignored) ignored. Press and hold a code to ignore it; see ignored codes on Status."
                             : "Press and hold a code to ignore it.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        }
    }
}

struct FuelTrimCard: View {
    @EnvironmentObject private var vehicle: VehicleModel

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 10) {
                Label("Fuel trims", systemImage: "slider.horizontal.3").font(.headline)
                Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 6) {
                    GridRow {
                        Text("")
                        Text("Short").foregroundStyle(.secondary)
                        Text("Long").foregroundStyle(.secondary)
                    }
                    GridRow {
                        Text("Bank 1")
                        trim(.stft1)
                        trim(.ltft1)
                    }
                    GridRow {
                        Text("Bank 2")
                        trim(.stft2)
                        trim(.ltft2)
                    }
                }
                .font(.subheadline)
                Text("Within about ±10% is normal.").font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func trim(_ pid: PID) -> some View {
        let v = vehicle.values[pid]
        let text = vehicle.display(pid) + (v != nil ? "%" : "")
        return Text(text)
            .monospacedDigit()
            .foregroundStyle(v.map { abs($0) > 10 } == true ? Color.orange : .primary)
    }
}

struct TripCard: View {
    @EnvironmentObject private var vehicle: VehicleModel

    var body: some View {
        Card {
            HStack {
                stat("This drive", "\(vehicle.tripMiles.formatted(.number.precision(.fractionLength(1)))) mi", "road.lanes")
                Divider()
                stat("Engine time", Duration.seconds(vehicle.engineSeconds).formatted(.time(pattern: .hourMinute)), "timer")
                Divider()
                stat("Since codes cleared", vehicle.display(.distanceSinceClear) + (vehicle.values[.distanceSinceClear] != nil ? " mi" : ""), "arrow.counterclockwise")
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func stat(_ title: String, _ value: String, _ symbol: String) -> some View {
        VStack(spacing: 4) {
            Image(systemName: symbol).foregroundStyle(.secondary)
            Text(value).font(.headline).monospacedDigit()
            Text(title).font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
    }
}

import SwiftUI

/// A row of dash-style warning lights. Dark when all is well; they glow like the real ones when
/// something's wrong. Tap a light to see what it means.
struct WarningLightsCard: View {
    @EnvironmentObject private var vehicle: VehicleModel

    var body: some View {
        if vehicle.isConnected {
            HStack(spacing: 0) {
                ForEach(lights) { light in
                    WarningLamp(light: light).frame(maxWidth: .infinity)
                }
            }
            .padding(.vertical, 12)
            .background(Color.black.opacity(0.88), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
    }

    private var lights: [WarningLight] {
        let codes = vehicle.storedCodes + vehicle.pendingCodes
        let oil = codes.filter { DTCInfo.oilCodes.contains($0) }
        let coolant = vehicle.values[.coolant]
        let fuel = vehicle.values[.fuelLevel]
        let volts = vehicle.values[.moduleVoltage] ?? vehicle.adapterVoltage
        let voltsBad: Bool = {
            guard let v = volts else { return false }
            return vehicle.engineRunning ? (v < 12.5 || v > 15.2) : v < 11.8
        }()

        return [
            WarningLight(id: "engine", symbol: "engine.combustion.fill", color: .orange, lit: vehicle.milOn,
                         title: "Check engine",
                         detail: vehicle.milOn ? "The engine computer has turned on the check engine light. See Status for the codes."
                                               : "Off. No emissions fault is lighting the check engine light."),
            WarningLight(id: "oil", symbol: "oilcan.fill", color: .red, lit: !oil.isEmpty,
                         title: "Oil",
                         detail: oil.isEmpty
                            ? "Off. No oil pressure or oil temperature codes. The Jeep doesn't share live oil pressure or temperature over OBD-II, so this light watches its oil warning codes."
                            : oil.map { "\($0): \(DTCInfo.describe($0))" }.joined(separator: "\n")),
            WarningLight(id: "battery", symbol: "minus.plus.batteryblock.fill", color: .red, lit: voltsBad,
                         title: "Charging",
                         detail: volts.map { "System voltage \($0.formatted(.number.precision(.fractionLength(1)))) V. " } .map {
                             $0 + (voltsBad ? "Outside the normal range (about 13.5 to 14.8 V running, 12.4 V or more off)." : "Normal.")
                         } ?? "No voltage reading yet."),
            WarningLight(id: "temp", symbol: "thermometer.high", color: .red,
                         lit: (coolant ?? 0) >= Prefs.double(Prefs.coolantWarn),
                         title: "Engine temperature",
                         detail: coolant.map { "Coolant \(Int($0)) °F. Warning at \(Int(Prefs.double(Prefs.coolantWarn))) °F (change it in Settings)." }
                            ?? "No coolant reading yet."),
            WarningLight(id: "fuel", symbol: "fuelpump.fill", color: .orange,
                         lit: (fuel ?? 100) <= Prefs.double(Prefs.lowFuel),
                         title: "Low fuel",
                         detail: fuel.map { "Fuel \(Int($0))%. Warning at \(Int(Prefs.double(Prefs.lowFuel)))% (change it in Settings)." }
                            ?? "This Jeep isn't reporting fuel level."),
        ]
    }
}

struct WarningLight: Identifiable {
    let id: String
    let symbol: String
    let color: Color
    let lit: Bool
    let title: String
    let detail: String
}

struct WarningLamp: View {
    let light: WarningLight
    var size: CGFloat = 26
    @State private var showing = false

    var body: some View {
        Button { showing = true } label: {
            Image(systemName: light.symbol)
                .font(.system(size: size))
                .foregroundStyle(light.lit ? light.color : Color.white.opacity(0.14))
                .shadow(color: light.lit ? light.color.opacity(0.9) : .clear, radius: 6)
                .shadow(color: light.lit ? light.color.opacity(0.5) : .clear, radius: 12)
                .frame(minWidth: 44, minHeight: 44)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(light.title) light, \(light.lit ? "on" : "off")")
        .popover(isPresented: $showing) {
            VStack(alignment: .leading, spacing: 8) {
                Label(light.title, systemImage: light.symbol)
                    .font(.headline)
                    .foregroundStyle(light.lit ? light.color : .primary)
                Text(light.detail).font(.subheadline)
            }
            .padding()
            .frame(width: 280, alignment: .leading)
            .presentationCompactAdaptation(.popover)
        }
    }
}

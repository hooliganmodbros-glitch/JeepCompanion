import SwiftUI
import UIKit

/// Watches for things worth interrupting you for and speaks and/or vibrates once per minute per warning:
/// danger angles, hot coolant, low fuel, odd battery voltage, new trouble codes.
struct AlertMonitor: ViewModifier {
    @EnvironmentObject private var vehicle: VehicleModel
    @EnvironmentObject private var motion: MotionModel
    @State private var lastFired: [String: Date] = [:]
    @State private var knownCodes: Set<String> = []

    func body(content: Content) -> some View {
        content
            .onChange(of: motion.roll) { _, roll in
                if abs(roll) >= Prefs.double(Prefs.rollDanger) {
                    fire("roll", "Careful. Side slope \(Int(abs(roll))) degrees.")
                }
            }
            .onChange(of: motion.pitch) { _, pitch in
                if abs(pitch) >= Prefs.double(Prefs.pitchDanger) {
                    fire("pitch", "Careful. \(pitch > 0 ? "Climbing" : "Descending") at \(Int(abs(pitch))) degrees.")
                }
            }
            .onChange(of: vehicle.values[.coolant]) { _, temp in
                guard vehicle.mode == .live, let temp, temp >= Prefs.double(Prefs.coolantWarn) else { return }
                fire("coolant", "Engine temperature is high, \(Int(temp)) degrees.")
            }
            .onChange(of: vehicle.values[.fuelLevel]) { _, fuel in
                guard vehicle.mode == .live, let fuel, fuel <= Prefs.double(Prefs.lowFuel) else { return }
                let miles = vehicle.estimatedRange.map { " About \(Int($0)) miles left." } ?? ""
                fire("fuel", "Fuel is low.\(miles)", every: 600)
            }
            .onChange(of: vehicle.values[.moduleVoltage]) { _, volts in
                guard vehicle.mode == .live, let volts, vehicle.engineRunning else { return }
                if volts < 12.5 { fire("volts", "Charging voltage is low. Check the battery and alternator.", every: 300) }
                if volts > 15.2 { fire("volts", "Charging voltage is high.", every: 300) }
            }
            .onChange(of: vehicle.activeCodes) { _, codes in
                let new = Set(codes).subtracting(knownCodes)
                knownCodes = Set(codes)
                guard vehicle.mode == .live, let code = new.first else { return }
                if DTCInfo.oilCodes.contains(code) {
                    fire("oil-\(code)", "Oil warning. \(DTCInfo.describe(code))", every: 600)
                } else {
                    fire("code-\(code)", "New engine code, \(code). \(DTCInfo.describe(code))", every: 3600)
                }
            }
    }

    private func fire(_ key: String, _ message: String, every seconds: TimeInterval = 60) {
        if let last = lastFired[key], Date().timeIntervalSince(last) < seconds { return }
        lastFired[key] = Date()
        if Prefs.bool(Prefs.vibrateWarnings) {
            UINotificationFeedbackGenerator().notificationOccurred(.warning)
        }
        if Prefs.bool(Prefs.speakWarnings) {
            Speaker.shared.speak(message)
        }
    }
}

extension View {
    func alertMonitor() -> some View { modifier(AlertMonitor()) }
}

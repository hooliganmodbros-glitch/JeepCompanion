import SwiftUI

/// The spoken start-up briefing and the "heading out camping?" question, following the simulator's rules:
/// - It runs when the Jeep comes on (the adapter connects), but not if it was off under a minute (a stall restart).
/// - The briefing isn't spoken again within 4 hours of a camping trip you're already on; the question still shows.
/// - "Continue camping trip" is offered whenever "I'm going camping" is still on.
@MainActor
final class StartupBriefing: ObservableObject {
    @Published var asking = false

    private let offKey = "lastVehicleOffAt"
    private let campKey = "campingChosenAt"
    private var pending: Task<Void, Never>?

    var goingCamping: Bool { UserDefaults.standard.bool(forKey: "goingCamping") }

    func vehicleCameOn(_ vehicle: VehicleModel) {
        let d = UserDefaults.standard
        if let off = d.object(forKey: offKey) as? Date, Date().timeIntervalSince(off) < 60 { return }   // stall restart
        pending?.cancel()
        pending = Task { [weak self] in
            // Give the first readings (fuel, codes) a moment to arrive.
            try? await Task.sleep(for: .seconds(5))
            guard let self, !Task.isCancelled, vehicle.isConnected else { return }
            self.asking = true
            if Prefs.bool(Prefs.startupBriefing) && !self.onRecentCampingTrip {
                Speaker.shared.speak(self.briefing(vehicle))
            }
        }
    }

    func vehicleWentOff() {
        pending?.cancel()
        UserDefaults.standard.set(Date(), forKey: offKey)
    }

    private var onRecentCampingTrip: Bool {
        guard goingCamping else { return false }
        let d = UserDefaults.standard
        let times = [d.object(forKey: offKey) as? Date, d.object(forKey: campKey) as? Date].compactMap { $0 }
        guard let latest = times.max() else { return false }
        return Date().timeIntervalSince(latest) < 4 * 3600
    }

    // MARK: Answers

    func answerYes(vehicle: VehicleModel) {
        asking = false
        setCamping(true)
        Speaker.shared.speak("Heading to camp prep. " + prepPrompt(vehicle))
    }

    func answerNo() {
        asking = false
        setCamping(false)
    }

    func answerContinue() {
        asking = false
        setCamping(true)
        Speaker.shared.speak("Continuing your camping trip.")
    }

    private func setCamping(_ on: Bool) {
        let d = UserDefaults.standard
        d.set(on, forKey: "goingCamping")
        if on { d.set(Date(), forKey: campKey) }
    }

    // MARK: What gets said

    func briefing(_ vehicle: VehicleModel) -> String {
        var s = vehicle.isDemo ? "Simulated data. " : ""
        s += "Alright, the vehicle is on. "
        if let gal = vehicle.fuelGallons, let range = vehicle.estimatedRange {
            let miles = Int((range / 5).rounded()) * 5
            s += "You have about \(miles) miles to empty, with \(gal.formatted(.number.precision(.fractionLength(1)))) gallons in the tank. "
        } else {
            s += "I can't read the fuel level yet. "
        }
        let codes = vehicle.activeCodes
        if codes.isEmpty {
            s += "The engine is clear, with no codes and no check engine light. "
        } else {
            s += "Heads up, the check engine light is on. "
            if codes.count > 1 { s += "There are \(codes.count) codes. " }
            for c in codes {
                let spelled = c.map(String.init).joined(separator: " ")
                s += "\(codes.count > 1 ? "Code" : "The code is") \(spelled). That means \(DTCInfo.describe(c)). "
            }
        }
        s += goingCamping
            ? "So, are you heading out camping, or do you want to continue your camping trip? Tap yes, no, or continue."
            : "So, are you heading out camping? Tap yes or no."
        return s
    }

    private func prepPrompt(_ vehicle: VehicleModel) -> String {
        var s = UserDefaults.standard.bool(forKey: "motionCalibrated") ? "" : "Calibrate on flat ground before you leave. "
        if let f = vehicle.values[.fuelLevel] ?? vehicle.lastFuel?.percent {
            s += f < 75 ? "Fuel is at \(Int(f)) percent, so top off before you head out. " : "Fuel is at \(Int(f)) percent. "
        }
        let checked = Set((UserDefaults.standard.string(forKey: "campChecked") ?? "").split(separator: "\n").map(String.init))
        let left = CampChecklist.all.filter { !checked.contains($0) }.map { $0.replacingOccurrences(of: " / ", with: " or ") }
        if left.isEmpty {
            s += "Everything on your checklist is packed."
        } else {
            s += "\(left.count) item\(left.count > 1 ? "s are" : " is") still unchecked"
            s += left.count <= 4 ? ": \(left.joined(separator: ", "))." : ", including \(left.prefix(3).joined(separator: ", "))."
        }
        return s
    }
}

/// Watches the connection and starts the briefing when the Jeep comes on.
struct BriefingWatcher: View {
    @EnvironmentObject private var vehicle: VehicleModel
    @ObservedObject var briefing: StartupBriefing

    var body: some View {
        Color.clear
            .onChange(of: vehicle.isConnected) { was, now in
                if now && !was { briefing.vehicleCameOn(vehicle) }
                if was && !now { briefing.vehicleWentOff() }
            }
    }
}

/// The "heading out camping?" card shown after start-up.
struct CampingQuestionCard: View {
    @EnvironmentObject private var vehicle: VehicleModel
    @ObservedObject var briefing: StartupBriefing
    var openCamping: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Heading out camping?", systemImage: "tent.fill").font(.headline)
                Spacer()
                Button { briefing.asking = false } label: {
                    Image(systemName: "xmark.circle.fill").font(.title3).foregroundStyle(.secondary)
                }
                .accessibilityLabel("Close")
            }
            HStack(spacing: 10) {
                Button("Yes") { briefing.answerYes(vehicle: vehicle); openCamping() }
                    .buttonStyle(.borderedProminent)
                Button("No, just driving") { briefing.answerNo() }
                    .buttonStyle(.bordered)
            }
            if briefing.goingCamping {
                Button("Continue camping trip", systemImage: "arrow.uturn.forward") {
                    briefing.answerContinue(); openCamping()
                }
                .buttonStyle(.bordered)
            }
        }
        .padding()
        .frame(maxWidth: 420)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .shadow(color: .black.opacity(0.2), radius: 12, y: 4)
        .padding()
    }
}

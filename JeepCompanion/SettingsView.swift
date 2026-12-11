import SwiftUI
import AVFoundation

struct SettingsView: View {
    // Plain references, not observed: watching live readings redrew this whole form many times a second.
    let vehicle: VehicleModel
    let motion: MotionModel
    @ObservedObject private var speaker = Speaker.shared
    @Environment(\.dismiss) private var dismiss

    // Display
    @AppStorage(Prefs.appearance.0) private var appearance = Prefs.appearance.1
    @AppStorage(Prefs.keepAwake.0) private var keepAwake = Prefs.keepAwake.1
    @AppStorage(Prefs.startPage.0) private var startPage = Prefs.startPage.1

    // Warnings
    @AppStorage(Prefs.rollCaution.0) private var rollCaution = Prefs.rollCaution.1
    @AppStorage(Prefs.rollDanger.0) private var rollDanger = Prefs.rollDanger.1
    @AppStorage(Prefs.pitchCaution.0) private var pitchCaution = Prefs.pitchCaution.1
    @AppStorage(Prefs.pitchDanger.0) private var pitchDanger = Prefs.pitchDanger.1
    @AppStorage(Prefs.coolantWarn.0) private var coolantWarn = Prefs.coolantWarn.1
    @AppStorage(Prefs.lowFuel.0) private var lowFuel = Prefs.lowFuel.1
    @AppStorage(Prefs.speakWarnings.0) private var speakWarnings = Prefs.speakWarnings.1
    @AppStorage(Prefs.vibrateWarnings.0) private var vibrateWarnings = Prefs.vibrateWarnings.1

    // Fuel
    @AppStorage(Prefs.tankGallons.0) private var tankGallons = Prefs.tankGallons.1
    @AppStorage(Prefs.mpg.0) private var mpg = Prefs.mpg.1

    // Truck
    @AppStorage("truckTireInches") private var tireInches = TruckLook.defaultTire
    @AppStorage("truckLiftInches") private var liftInches = TruckLook.defaultLift
    @AppStorage("truckWheel") private var wheel = TruckLook.defaultWheel

    // Voice, compass, connection
    @AppStorage(Prefs.voiceRate.0) private var voiceRate = Prefs.voiceRate.1
    @AppStorage(Prefs.voiceVolume.0) private var voiceVolume = Prefs.voiceVolume.1
    @AppStorage(Prefs.pauseMusic.0) private var pauseMusic = Prefs.pauseMusic.1
    @AppStorage(Prefs.startupBriefing.0) private var startupBriefing = Prefs.startupBriefing.1
    @AppStorage(Prefs.compassSource.0) private var compassSource = Prefs.compassSource.1
    @AppStorage(Prefs.autoConnect.0) private var autoConnect = Prefs.autoConnect.1

    @State private var hasSavedAdapter = false
    @State private var confirmForget = false
    @State private var confirmCalibrate = false
    @State private var confirmReset = false

    var body: some View {
        NavigationStack {
            Form {
                displaySection
                warningsSection
                alertsSection
                fuelSection
                truckSection
                clinometerSection
                voiceSection
                connectionSection
                Section {
                    Button("Reset all settings", role: .destructive) { confirmReset = true }
                }
            }
            .navigationTitle("Settings")
            .onAppear { hasSavedAdapter = vehicle.link.savedAdapterID != nil }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .confirmationDialog("Forget the saved adapter?", isPresented: $confirmForget, titleVisibility: .visible) {
                Button("Forget adapter", role: .destructive) {
                    vehicle.disconnect()
                    vehicle.link.forgetSaved()
                    hasSavedAdapter = false
                }
            } message: {
                Text("You'll need to choose it again from Connect.")
            }
            .confirmationDialog("Is the Jeep parked on flat, level ground with the phone in its mount?",
                                isPresented: $confirmCalibrate, titleVisibility: .visible) {
                Button("Calibrate now") { motion.calibrate() }
            }
            .confirmationDialog("Put every setting back to its default?", isPresented: $confirmReset, titleVisibility: .visible) {
                Button("Reset settings", role: .destructive) { resetAll() }
            } message: {
                Text("Your saved adapter, calibration, trails and ignored codes stay as they are.")
            }
        }
    }

    // MARK: Sections

    private var displaySection: some View {
        Section("Display") {
            Picker("Appearance", selection: $appearance) {
                Text("Match iPhone").tag("system")
                Text("Light").tag("light")
                Text("Dark").tag("dark")
            }
            Toggle("Keep screen on", isOn: $keepAwake)
            Picker("Open to", selection: $startPage) {
                ForEach(AppPage.allCases) { Text($0.title).tag($0.rawValue) }
            }
        }
    }

    private var warningsSection: some View {
        Section {
            degreeStepper("Roll caution", value: $rollCaution, range: 5...40)
            degreeStepper("Roll danger", value: $rollDanger, range: max(rollCaution + 5, 10)...50)
            degreeStepper("Pitch caution", value: $pitchCaution, range: 5...45)
            degreeStepper("Pitch danger", value: $pitchDanger, range: max(pitchCaution + 5, 10)...55)
            Stepper(value: $coolantWarn, in: 200...260, step: 5) {
                LabeledContent("Coolant too hot", value: "\(Int(coolantWarn)) °F")
            }
            Stepper(value: $lowFuel, in: 5...40, step: 5) {
                LabeledContent("Low fuel", value: "\(Int(lowFuel))%")
            }
        } header: {
            Text("Warning levels")
        } footer: {
            Text("The angle gauges go green to yellow at caution and red at danger. Side slopes are usually the bigger rollover risk, so roll is set lower than pitch. Adjust to your build and comfort.")
        }
    }

    private var alertsSection: some View {
        Section {
            Toggle("Speak warnings", isOn: $speakWarnings)
            Toggle("Vibrate on warnings", isOn: $vibrateWarnings)
        } header: {
            Text("Alerts")
        } footer: {
            Text("Warns when you pass a danger angle, the coolant gets too hot, fuel gets low, the battery voltage looks wrong, or a new trouble code appears. Each warning repeats at most once a minute.")
        }
    }

    private var fuelSection: some View {
        Section {
            Stepper(value: $tankGallons, in: 15...40, step: 0.5) {
                LabeledContent("Tank size", value: "\(tankGallons.formatted(.number.precision(.fractionLength(1)))) gal")
            }
            Stepper(value: $mpg, in: 8...30, step: 0.5) {
                LabeledContent("Your average MPG", value: mpg.formatted(.number.precision(.fractionLength(1))))
            }
        } header: {
            Text("Fuel and range")
        } footer: {
            Text("Miles to empty = fuel left × your average MPG. Bigger tires and a lift usually lower it.")
        }
    }

    private var truckSection: some View {
        Section {
            TruckLookReader { look in
                HStack(spacing: 16) {
                    JeepSideOutline(look: look, color: .accentColor).frame(height: 64)
                    JeepRearOutline(look: look, color: .accentColor).frame(width: 64, height: 54)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
            }
            Picker("Tire size", selection: $tireInches) {
                Text("33\"").tag(33)
                Text("35\"").tag(35)
                Text("37\"").tag(37)
            }
            .pickerStyle(.segmented)
            Stepper(value: $liftInches, in: 0...4.5, step: 0.5) {
                LabeledContent("Lift over Rubicon height", value: liftInches == 0 ? "None" : "\(liftInches.formatted(.number.precision(.fractionLength(1))))\"")
            }
            Picker("Wheels", selection: $wheel) {
                ForEach(TruckLook.wheelColors, id: \.key) { c in Text(c.name).tag(c.key) }
            }
            Button("Calibrate pitch and roll", systemImage: "scope") { confirmCalibrate = true }
        } header: {
            Text("Your truck")
        } footer: {
            Text("Used for the outlines on the Off-Road and Clinometer screens. Calibrate with the phone in its mount on flat ground.")
        }
    }

    private var clinometerSection: some View {
        Section {
            Picker("Compass", selection: $compassSource) {
                Text("GPS (MagSafe mounts)").tag("gps")
                Text("Magnetic").tag("magnetic")
            }
        } header: {
            Text("Compass")
        } footer: {
            Text("A MagSafe mount's magnets throw off the phone's magnetic compass. GPS heading isn't affected, but it only updates while you're moving; stopped, it holds the last direction you drove.")
        }
    }

    private var voiceSection: some View {
        Section {
            Toggle("Start-up briefing", isOn: $startupBriefing)
            Picker("Voice", selection: Binding(
                get: { speaker.voiceID ?? "" },
                set: { speaker.voiceID = $0.isEmpty ? nil : $0 }
            )) {
                Text("Automatic (best British male)").tag("")
                ForEach(Speaker.englishVoices, id: \.identifier) { v in
                    Text("\(v.name) · \(Self.accent(v.language)) · \(Speaker.qualityLabel(v))").tag(v.identifier)
                }
            }
            .pickerStyle(.navigationLink)
            VStack(alignment: .leading) {
                LabeledContent("Speaking speed", value: voiceRate < 0.85 ? "Slow" : voiceRate > 1.0 ? "Fast" : "Normal")
                Slider(value: $voiceRate, in: 0.7...1.15, step: 0.05)
            }
            VStack(alignment: .leading) {
                LabeledContent("Voice volume", value: "\(Int((voiceVolume * 100).rounded()))%")
                HStack {
                    Image(systemName: "speaker.fill").foregroundStyle(.secondary)
                    Slider(value: $voiceVolume, in: 0.2...1, step: 0.05)
                    Image(systemName: "speaker.wave.3.fill").foregroundStyle(.secondary)
                }
            }
            Picker("Music while speaking", selection: $pauseMusic) {
                Text("Pause").tag(true)
                Text("Lower").tag(false)
            }
            Button(speaker.isSpeaking ? "Stop" : "Play a sample briefing",
                   systemImage: speaker.isSpeaking ? "stop.fill" : "play.fill") {
                if speaker.isSpeaking { speaker.stop() } else { speaker.speak(sampleBriefing) }
            }
        } header: {
            Text("Voice")
        } footer: {
            Text("The briefing plays when the Jeep comes on (not after a restart within a minute) and asks if you're heading out camping. 100% volume is as loud as the phone's own volume allows. Apple keeps the Siri voice for its own apps, so no other app can use it. To get close: Settings › Accessibility › Spoken Content › Voices › English, download a Premium or Enhanced voice in your Siri accent, then pick it here.")
        }
    }

    private var connectionSection: some View {
        Section {
            Toggle("Connect automatically", isOn: $autoConnect)
            LabeledContent("Saved adapter", value: hasSavedAdapter ? "Remembered" : "None")
            if hasSavedAdapter {
                Button("Forget adapter", role: .destructive) { confirmForget = true }
            }
        } header: {
            Text("Connection")
        } footer: {
            Text("With Connect automatically on, the app links to the saved adapter whenever it's open and keeps waiting until the Jeep is on.")
        }
    }

    // MARK: Helpers

    private func degreeStepper(_ title: String, value: Binding<Double>, range: ClosedRange<Double>) -> some View {
        Stepper(value: value, in: range, step: 1) {
            LabeledContent(title, value: "\(Int(value.wrappedValue))°")
        }
    }

    private func resetAll() {
        let keys = [Prefs.appearance.0, Prefs.keepAwake.0, Prefs.startPage.0, Prefs.rollCaution.0, Prefs.rollDanger.0,
                    Prefs.pitchCaution.0, Prefs.pitchDanger.0, Prefs.coolantWarn.0, Prefs.lowFuel.0, Prefs.speakWarnings.0,
                    Prefs.vibrateWarnings.0, Prefs.tankGallons.0, Prefs.mpg.0, Prefs.voiceRate.0, Prefs.voiceVolume.0,
                    Prefs.pauseMusic.0, Prefs.startupBriefing.0, Prefs.compassSource.0,
                    Prefs.autoConnect.0, "truckTireInches", "truckLiftInches", "truckWheel", "voiceID"]
        keys.forEach { UserDefaults.standard.removeObject(forKey: $0) }
        speaker.voiceID = nil
    }

    private static func accent(_ language: String) -> String {
        switch language {
        case "en-GB": return "British"
        case "en-US": return "American"
        case "en-AU": return "Australian"
        case "en-IE": return "Irish"
        case "en-IN": return "Indian"
        case "en-ZA": return "South African"
        default: return language
        }
    }

    /// A short briefing using what the app knows right now.
    private var sampleBriefing: String {
        var parts = ["Good day."]
        if let range = vehicle.estimatedRange, let gal = vehicle.fuelGallons {
            parts.append("You have about \(Int(range)) miles to empty, with \(gal.formatted(.number.precision(.fractionLength(1)))) gallons in the tank.")
        } else {
            parts.append("I'm not connected to the Jeep at the moment.")
        }
        let codes = vehicle.activeCodes
        if vehicle.isConnected {
            parts.append(codes.isEmpty ? "There are no engine codes." :
                "There \(codes.count == 1 ? "is one engine code" : "are \(codes.count) engine codes"). \(codes.map { "\($0): \(DTCInfo.describe($0))" }.joined(separator: " "))")
        }
        parts.append("Are we heading out camping?")
        return parts.joined(separator: " ")
    }
}

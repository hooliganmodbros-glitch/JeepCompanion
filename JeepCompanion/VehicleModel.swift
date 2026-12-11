import Foundation
import CoreBluetooth

/// Everything the screens show about the Jeep, from the adapter or from clearly labeled demo data.
@MainActor
final class VehicleModel: ObservableObject {
    enum Mode: Equatable {
        case disconnected
        case connecting(String)
        case live
        case demo
    }

    struct Trail: Codable, Identifiable {
        var id = UUID()
        var start: Date
        var end: Date?
        var miles: Double = 0
        var engineSeconds: Double = 0
        var stalls: Int = 0

        /// Trail time: start to end (or now), through stalls and restarts.
        var duration: TimeInterval { (end ?? Date()).timeIntervalSince(start) }
    }

    // MARK: Odometer (entered once, then kept up from the speed reading; the Jeep doesn't share it)

    @Published private(set) var odometer: Double? = UserDefaults.standard.object(forKey: "odometerMiles") as? Double
    private var odometerSavedAt = Date.distantPast

    func setOdometer(_ miles: Double) {
        odometer = miles
        UserDefaults.standard.set(miles, forKey: "odometerMiles")
    }

    /// Every finished trail plus the one in progress.
    var offRoadTotals: (miles: Double, seconds: TimeInterval, trails: Int) {
        let all = trailHistory + (activeTrail.map { [$0] } ?? [])
        return (all.reduce(0) { $0 + $1.miles }, all.reduce(0) { $0 + $1.duration }, trailHistory.count)
    }

    // Placeholders until real figures replace them (see handoff "Known caveats").
    static var tankGallons: Double { Prefs.double(Prefs.tankGallons) }
    static var estimatedMPG: Double { Prefs.double(Prefs.mpg) }

    @Published private(set) var mode: Mode = .disconnected
    @Published private(set) var values: [PID: Double] = [:]
    @Published private(set) var supported: Set<UInt8> = []
    @Published private(set) var vin: String?
    @Published private(set) var protocolName = ""
    @Published private(set) var adapterVoltage: Double?
    @Published private(set) var milOn = false
    @Published private(set) var reportedCodeCount = 0
    @Published private(set) var incompleteMonitors: Int?
    @Published private(set) var storedCodes: [String] = []
    @Published private(set) var pendingCodes: [String] = []
    @Published private(set) var readingCodes = false
    @Published private(set) var tripMiles: Double = 0
    @Published private(set) var engineSeconds: Double = 0
    @Published private(set) var lastUpdate: Date?
    @Published var lastError: String?

    @Published private(set) var activeTrail: Trail?
    @Published private(set) var trailHistory: [Trail] = []

    let link = BLETransport()
    private lazy var elm = ELM327(link: link)
    private var pollTask: Task<Void, Never>?
    private var demoTask: Task<Void, Never>?
    private var wasRunning = false
    /// Readings the Jeep lists as supported but never answers (shown as "n/a", no longer polled).
    @Published private(set) var silentPIDs: Set<PID> = []
    private var noDataCounts: [PID: Int] = [:]

    init() {
        loadTrails()
        link.onDisconnect = { [weak self] in self?.handleDrop() }
        link.onPoweredOn = { [weak self] in
            Task { await self?.autoConnect() }
        }
        link.onReadyUnprompted = { [weak self] in
            guard let self, self.mode != .live else { return }
            Task { await self.startSession(waitForKeyOn: true) }
        }
    }

    // MARK: Reading values for the screens

    var isConnected: Bool { mode == .live || mode == .demo }
    var isDemo: Bool { mode == .demo }

    /// False when the Jeep has said it doesn't report this reading, or keeps answering "no data" for it.
    func isSupported(_ pid: PID) -> Bool {
        guard mode == .live else { return true }
        if silentPIDs.contains(pid) { return false }
        return supported.isEmpty || supported.contains(pid.rawValue)
    }

    /// Text for a tile: a number, "n/a" if the Jeep doesn't report it, or a dash when not connected.
    func display(_ pid: PID) -> String {
        guard isConnected else { return "—" }
        guard isSupported(pid) else { return "n/a" }
        guard let v = values[pid] else { return "…" }
        return pid.format(v)
    }

    var fuelGallons: Double? { values[.fuelLevel].map { $0 / 100 * Self.tankGallons } }

    // MARK: Last fuel reading (so camp prep works away from the Jeep)

    /// The last fuel level read from the Jeep itself (never demo data), and when.
    @Published private(set) var lastFuel: (percent: Double, at: Date)? = VehicleModel.loadLastFuel()

    nonisolated private static func loadLastFuel() -> (percent: Double, at: Date)? {
        let d = UserDefaults.standard
        guard let at = d.object(forKey: "lastFuelAt") as? Date, d.object(forKey: "lastFuelPercent") != nil else { return nil }
        return (d.double(forKey: "lastFuelPercent"), at)
    }

    private func saveLastFuel(_ percent: Double) {
        let d = UserDefaults.standard
        d.set(percent, forKey: "lastFuelPercent")
        d.set(Date(), forKey: "lastFuelAt")
        // Publish at most once a minute; the reading barely moves and this keeps redraws down.
        if lastFuel == nil || Date().timeIntervalSince(lastFuel!.at) > 60 || abs(lastFuel!.percent - percent) >= 1 {
            lastFuel = (percent, Date())
        }
    }
    var estimatedRange: Double? { fuelGallons.map { $0 * Self.estimatedMPG } }
    var engineRunning: Bool { (values[.rpm] ?? 0) > 400 }

    // MARK: Connecting

    func connect(_ peripheral: CBPeripheral) {
        stopDemo()
        Task {
            mode = .connecting("Connecting to adapter…")
            lastError = nil
            do {
                try await link.connect(peripheral)
                await startSession(waitForKeyOn: false)
            } catch {
                lastError = error.localizedDescription
                link.disconnect()
                mode = .disconnected
            }
        }
    }

    /// Connects to the last adapter used as soon as the app opens. It waits as long as needed:
    /// iOS completes the request when the adapter powers up, even if that's minutes later,
    /// and the Bluetooth background mode lets this carry on with the screen locked.
    func autoConnect() async {
        guard mode == .disconnected, link.savedAdapterID != nil, Prefs.bool(Prefs.autoConnect) else { return }
        mode = .connecting("Waiting for the adapter…")
        do {
            guard try await link.reconnectSaved(waitForever: true) else { mode = .disconnected; return }
            await startSession(waitForKeyOn: true)
        } catch {
            if case .connecting = mode { mode = .disconnected }
        }
    }

    /// Stops an automatic connection that is still waiting.
    func cancelConnecting() {
        link.disconnect()
        mode = .disconnected
    }

    /// Sets up the adapter and starts live data once the Bluetooth link is up.
    /// The adapter is powered all the time from the OBD port, so the link can come up while the
    /// key is off. With waitForKeyOn, it keeps retrying every few seconds until the Jeep answers.
    func startSession(waitForKeyOn: Bool) async {
        mode = .connecting("Talking to the Jeep…")
        lastError = nil
        while true {
            do {
                try await elm.initialize()
                break
            } catch {
                guard waitForKeyOn, link.isReady else {
                    lastError = error.localizedDescription
                    link.disconnect()
                    mode = .disconnected
                    return
                }
                mode = .connecting("Adapter found. Waiting for the key to turn on…")
                try? await Task.sleep(for: .seconds(4))
                guard link.isReady, case .connecting = mode else { return }
            }
        }
        protocolName = elm.protocolName
        supported = (try? await elm.supportedPIDs()) ?? []
        vin = try? await elm.vin()
        adapterVoltage = try? await elm.adapterVoltage()
        values = [:]
        silentPIDs = []
        noDataCounts = [:]
        mode = .live
        await refreshCodes()
        startPolling()
    }

    func disconnect() {
        pollTask?.cancel()
        stopDemo()
        link.disconnect()
        mode = .disconnected
        values = [:]
    }

    private func handleDrop() {
        pollTask?.cancel()
        mode = .disconnected
        lastError = nil
        // Usually the key was turned off. Go straight back to waiting for the adapter.
        Task { await autoConnect() }
    }

    // MARK: Live polling

    private func startPolling() {
        pollTask?.cancel()
        pollTask = Task { [weak self] in
            var cycle = 0
            var last = Date()
            while !Task.isCancelled {
                guard let self, self.mode == .live else { return }
                let list = cycle % 5 == 0 ? PID.fast + PID.slow : PID.fast
                for pid in list where self.isSupported(pid) {
                    if Task.isCancelled { return }
                    do {
                        if let data = try await self.elm.readPID(pid.rawValue) {
                            self.noDataCounts[pid] = 0
                            self.apply(pid, data)
                        } else {
                            // "NO DATA": after 3 in a row, treat it as not reported.
                            let n = (self.noDataCounts[pid] ?? 0) + 1
                            self.noDataCounts[pid] = n
                            if n >= 3 { self.silentPIDs.insert(pid) }
                        }
                    } catch OBDError.timeout {
                        continue
                    } catch {
                        return
                    }
                }
                let now = Date()
                self.integrate(dt: now.timeIntervalSince(last))
                last = now
                self.lastUpdate = now
                cycle += 1
            }
        }
    }

    private func apply(_ pid: PID, _ data: [UInt8]) {
        if pid == .monitorStatus {
            guard data.count >= 4 else { return }
            milOn = data[0] & 0x80 != 0
            reportedCodeCount = Int(data[0] & 0x7F)
            // Count monitors that are supported but not yet complete (spark-ignition layout).
            let b = data[1], c = data[2], d = data[3]
            var incomplete = 0
            for bit in 0..<3 where (b >> bit) & 1 == 1 && (b >> (bit + 4)) & 1 == 1 { incomplete += 1 }
            for bit in 0..<8 where (c >> bit) & 1 == 1 && (d >> bit) & 1 == 1 { incomplete += 1 }
            incompleteMonitors = incomplete
            return
        }
        values[pid] = pid.decode(data)
        if pid == .fuelLevel, mode == .live, let f = values[pid] { saveLastFuel(f) }
    }

    /// Adds distance and engine time since the last cycle; also drives the trail tracker.
    private func integrate(dt rawDT: TimeInterval) {
        let dt = min(rawDT, 5)
        let miles = (values[.speed] ?? 0) * dt / 3600
        tripMiles += miles
        if mode == .live, miles > 0, let odo = odometer {
            odometer = odo + miles
            if Date().timeIntervalSince(odometerSavedAt) > 15 {
                UserDefaults.standard.set(odometer, forKey: "odometerMiles")
                odometerSavedAt = Date()
            }
        }
        let running = engineRunning
        if running { engineSeconds += dt }

        if var t = activeTrail {
            t.miles += miles
            if running { t.engineSeconds += dt }
            if wasRunning && !running && (values[.speed] ?? 0) < 1 { t.stalls += 1 }
            activeTrail = t
            saveTrails()
        }
        wasRunning = running
    }

    // MARK: Trouble codes

    /// Codes the user chose to hide from the Dashboard. They still show on the Status tab.
    @Published private(set) var ignoredCodes: Set<String> =
        Set(UserDefaults.standard.stringArray(forKey: "ignoredCodes") ?? [])

    /// Stored and pending codes that aren't ignored.
    var activeCodes: [String] {
        (storedCodes + pendingCodes.filter { !storedCodes.contains($0) }).filter { !ignoredCodes.contains($0) }
    }

    func ignore(_ code: String) {
        ignoredCodes.insert(code)
        UserDefaults.standard.set(Array(ignoredCodes), forKey: "ignoredCodes")
    }

    func stopIgnoring(_ code: String) {
        ignoredCodes.remove(code)
        UserDefaults.standard.set(Array(ignoredCodes), forKey: "ignoredCodes")
    }

    func refreshCodes() async {
        if mode == .demo { return }
        guard mode == .live else { return }
        readingCodes = true
        defer { readingCodes = false }
        if let codes = try? await elm.troubleCodes(mode: "03") { storedCodes = codes }
        if let codes = try? await elm.troubleCodes(mode: "07") { pendingCodes = codes }
    }

    func clearCodes() async {
        if mode == .demo { storedCodes = []; pendingCodes = []; milOn = false; return }
        guard mode == .live else { return }
        do {
            try await elm.clearCodes()
            try? await Task.sleep(for: .seconds(1))
            await refreshCodes()
        } catch {
            lastError = "Couldn't clear codes: \(error.localizedDescription)"
        }
    }

    // MARK: Trail tracker

    func startTrail() {
        activeTrail = Trail(start: Date())
        saveTrails()
    }

    func endTrail() {
        guard var t = activeTrail else { return }
        t.end = Date()
        trailHistory.insert(t, at: 0)
        activeTrail = nil
        saveTrails()
    }

    private func saveTrails() {
        let d = UserDefaults.standard
        d.set(try? JSONEncoder().encode(activeTrail), forKey: "activeTrail")
        d.set(try? JSONEncoder().encode(trailHistory), forKey: "trailHistory")
    }

    private func loadTrails() {
        let d = UserDefaults.standard
        if let data = d.data(forKey: "activeTrail") { activeTrail = try? JSONDecoder().decode(Trail?.self, from: data) ?? nil }
        if let data = d.data(forKey: "trailHistory") { trailHistory = (try? JSONDecoder().decode([Trail].self, from: data)) ?? [] }
    }

    // MARK: Demo data (always labeled "Simulated" on screen)

    func startDemo() {
        disconnect()
        mode = .demo
        vin = "1C6JJTAG0ML000000"
        protocolName = "Simulated"
        supported = Set(PID.allCases.map(\.rawValue))
        storedCodes = ["P0456"]
        pendingCodes = []
        milOn = true
        incompleteMonitors = 1
        adapterVoltage = 14.1
        demoTask = Task { [weak self] in
            var t = 0.0
            var last = Date()
            while !Task.isCancelled {
                guard let self, self.mode == .demo else { return }
                t += 0.5
                let cruise = 0.5 + 0.5 * sin(t / 12)
                self.values[.rpm] = 850 + cruise * 1800 + Double.random(in: -40...40)
                self.values[.speed] = cruise * 45
                self.values[.throttle] = 12 + cruise * 30
                self.values[.load] = 25 + cruise * 35
                self.values[.maf] = 4 + cruise * 18
                self.values[.coolant] = 205 + sin(t / 30) * 6
                self.values[.intake] = 88
                self.values[.fuelLevel] = 62
                self.values[.ambient] = 58
                self.values[.moduleVoltage] = 14.1
                self.values[.stft1] = 1.6; self.values[.ltft1] = -0.8
                self.values[.stft2] = 2.3; self.values[.ltft2] = 0.0
                self.values[.fuelRate] = 0.6 + cruise * 2.2
                self.values[.distanceSinceClear] = 1240
                let now = Date()
                self.integrate(dt: now.timeIntervalSince(last))
                last = now
                self.lastUpdate = now
                try? await Task.sleep(for: .milliseconds(500))
            }
        }
    }

    func stopDemo() {
        demoTask?.cancel()
        demoTask = nil
        if mode == .demo {
            mode = .disconnected
            values = [:]
            vin = nil
            storedCodes = []
            pendingCodes = []
            milOn = false
            incompleteMonitors = nil
        }
    }
}

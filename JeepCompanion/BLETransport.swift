import Foundation
import CoreBluetooth

enum OBDError: LocalizedError {
    case notConnected
    case timeout
    case bluetoothOff
    case noSerialService
    case noResponse(String)

    var errorDescription: String? {
        switch self {
        case .notConnected: return "The adapter isn't connected."
        case .timeout: return "The adapter didn't answer in time. Is the key on?"
        case .bluetoothOff: return "Bluetooth is off or not allowed for this app."
        case .noSerialService: return "Connected, but that device doesn't look like an OBD-II adapter."
        case .noResponse(let raw): return "The Jeep didn't answer (\(raw.isEmpty ? "no reply" : raw)). Turn the key on and try again."
        }
    }
}

/// Bluetooth LE link to an ELM327-style adapter.
/// iPhones can't use the Bluetooth Classic (serial) side of the adapter, so this talks
/// to its BLE side: one characteristic we write commands to, one that notifies replies.
@MainActor
final class BLETransport: NSObject, ObservableObject {
    enum LinkState: Equatable {
        case unavailable(String)
        case idle
        case scanning
        case connecting(String)
        case ready(String)
    }

    struct Discovered: Identifiable {
        let id: UUID
        let name: String
        var rssi: Int
        let peripheral: CBPeripheral
        var looksLikeOBD: Bool { BLETransport.looksLikeOBD(name) }
    }

    @Published private(set) var state: LinkState = .idle
    @Published private(set) var discovered: [Discovered] = []

    /// Called when an established link drops on its own.
    var onDisconnect: (@MainActor () -> Void)?
    /// Called when Bluetooth becomes available (used for auto-reconnect at launch).
    var onPoweredOn: (@MainActor () -> Void)?
    /// Called when the link becomes ready without anyone waiting on connect(), e.g. after iOS
    /// relaunched the app in the background because the saved adapter came into range.
    var onReadyUnprompted: (@MainActor () -> Void)?

    private var central: CBCentralManager!
    private var peripheral: CBPeripheral?
    private var writeChar: CBCharacteristic?
    private var notifyChar: CBCharacteristic?
    private var servicesLeft = 0
    private var candidates: [(service: CBService, write: CBCharacteristic?, notify: CBCharacteristic?)] = []

    private var rxBuffer = ""
    private var pending: CheckedContinuation<String, Error>?
    private var pendingID = 0
    private var connectWaiter: CheckedContinuation<Void, Error>?
    private var busy = false

    private static let savedKey = "lastAdapterUUID"
    /// Serial services used by common BLE OBD adapters (Vgate, Veepeak, vLinker, OBDLink CX, clones).
    private static let preferredServices = ["FFF0", "FFE0", "18F0", "E7810A71-73AE-499D-8C15-FAA9AEF0C3F2"]
    /// Standard services that are never the serial link.
    private static let ignoredServices = ["1800", "1801", "180A", "180F"]

    nonisolated static func looksLikeOBD(_ name: String) -> Bool {
        let n = name.uppercased()
        return ["OBD", "ELM", "VLINK", "V-LINK", "VEEPEAK", "VGATE", "ICAR", "KIWI", "CARISTA", "IOS-", "BLE"]
            .contains { n.contains($0) }
    }

    var savedAdapterID: UUID? {
        UserDefaults.standard.string(forKey: Self.savedKey).flatMap(UUID.init(uuidString:))
    }

    var isReady: Bool {
        if case .ready = state { return true }
        return false
    }

    override init() {
        super.init()
        // The restore identifier lets iOS keep a pending connection to the adapter while the app
        // is suspended or closed, and relaunch it in the background when the Jeep wakes the adapter.
        central = CBCentralManager(delegate: self, queue: .main,
                                   options: [CBCentralManagerOptionRestoreIdentifierKey: "JeepCompanionCentral"])
    }

    // MARK: Scanning and connecting

    func startScan() {
        guard central.state == .poweredOn, !isReady else { return }
        discovered.removeAll()
        state = .scanning
        central.scanForPeripherals(withServices: nil, options: nil)
    }

    func stopScan() {
        central.stopScan()
        if state == .scanning { state = .idle }
    }

    /// - Parameter timeout: seconds to wait, or nil to wait until the adapter shows up
    ///   (iOS keeps the request open and completes it when the adapter powers on).
    func connect(_ p: CBPeripheral, timeout: Double? = 12) async throws {
        guard central.state == .poweredOn else { throw OBDError.bluetoothOff }
        central.stopScan()
        if peripheral != nil { disconnect() }
        peripheral = p
        p.delegate = self
        state = .connecting(p.name ?? "Adapter")

        try await withCheckedThrowingContinuation { (c: CheckedContinuation<Void, Error>) in
            connectWaiter = c
            central.connect(p, options: nil)
            // iOS never times out a connection attempt by itself.
            guard let timeout else { return }
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(timeout))
                guard let self, let waiter = self.connectWaiter, self.peripheral === p else { return }
                self.connectWaiter = nil
                self.central.cancelPeripheralConnection(p)
                self.cleanup(error: OBDError.timeout)
                self.state = .idle
                waiter.resume(throwing: OBDError.timeout)
            }
        }
        UserDefaults.standard.set(p.identifier.uuidString, forKey: Self.savedKey)
    }

    /// Reconnects to the last adapter used, without scanning. Returns false if there isn't one.
    func reconnectSaved(waitForever: Bool = false) async throws -> Bool {
        guard central.state == .poweredOn, let id = savedAdapterID,
              let p = central.retrievePeripherals(withIdentifiers: [id]).first else { return false }
        try await connect(p, timeout: waitForever ? nil : 12)
        return true
    }

    func forgetSaved() {
        UserDefaults.standard.removeObject(forKey: Self.savedKey)
    }

    func disconnect() {
        if let p = peripheral { central.cancelPeripheralConnection(p) }
        cleanup(error: OBDError.notConnected)
        if case .unavailable = state { return }
        state = .idle
    }

    private func cleanup(error: Error) {
        peripheral = nil
        writeChar = nil
        notifyChar = nil
        candidates = []
        rxBuffer = ""
        busy = false
        if let c = pending { pending = nil; c.resume(throwing: error) }
        if let c = connectWaiter { connectWaiter = nil; c.resume(throwing: error) }
    }

    // MARK: Commands

    /// Sends one ELM327 command and returns everything the adapter printed before its ">" prompt.
    /// Calls are serialized: a second caller waits until the first one has its answer.
    func send(_ command: String, timeout: Double = 4) async throws -> String {
        while busy { try await Task.sleep(for: .milliseconds(15)) }
        guard isReady, let p = peripheral, let w = writeChar else { throw OBDError.notConnected }
        busy = true
        defer { busy = false }

        rxBuffer = ""
        pendingID += 1
        let id = pendingID
        let data = Data((command + "\r").utf8)
        let type: CBCharacteristicWriteType = w.properties.contains(.writeWithoutResponse) ? .withoutResponse : .withResponse
        let chunk = max(20, p.maximumWriteValueLength(for: type))

        return try await withCheckedThrowingContinuation { (c: CheckedContinuation<String, Error>) in
            pending = c
            var i = 0
            while i < data.count {
                p.writeValue(data.subdata(in: i..<min(i + chunk, data.count)), for: w, type: type)
                i += chunk
            }
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(timeout))
                guard let self, self.pendingID == id, let waiting = self.pending else { return }
                self.pending = nil
                waiting.resume(throwing: OBDError.timeout)
            }
        }
    }

    // MARK: Picking the serial characteristics

    private func chooseSerialCharacteristics() {
        func rank(_ s: CBService) -> Int {
            let id = s.uuid.uuidString.uppercased()
            return Self.preferredServices.firstIndex(of: id) ?? 100
        }
        let usable = candidates
            .filter { !Self.ignoredServices.contains($0.service.uuid.uuidString.uppercased()) }
            .filter { $0.write != nil && $0.notify != nil }
            .sorted { rank($0.service) < rank($1.service) }

        guard let best = usable.first, let p = peripheral, let n = best.notify else {
            failConnect(OBDError.noSerialService)
            return
        }
        writeChar = best.write
        notifyChar = n
        p.setNotifyValue(true, for: n)
    }

    private func failConnect(_ error: Error) {
        if let p = peripheral { central.cancelPeripheralConnection(p) }
        cleanup(error: error)
        state = .idle
    }
}

// MARK: - CBCentralManagerDelegate

extension BLETransport: CBCentralManagerDelegate {
    nonisolated func centralManager(_ central: CBCentralManager, willRestoreState dict: [String: Any]) {
        let restored = (dict[CBCentralManagerRestoredStatePeripheralsKey] as? [CBPeripheral])?.first
        MainActor.assumeIsolated {
            guard let p = restored else { return }
            peripheral = p
            p.delegate = self
            state = .connecting(p.name ?? "Adapter")
            if p.state == .connected { p.discoverServices(nil) }
        }
    }

    nonisolated func centralManagerDidUpdateState(_ central: CBCentralManager) {
        let s = central.state
        MainActor.assumeIsolated {
            switch s {
            case .poweredOn:
                if case .unavailable = state { state = .idle }
                onPoweredOn?()
            case .unauthorized:
                state = .unavailable("Bluetooth permission is off. Turn it on in Settings › Jeep Companion.")
            case .poweredOff:
                state = .unavailable("Bluetooth is turned off.")
            case .unsupported:
                state = .unavailable("This device has no Bluetooth LE. (The iOS Simulator doesn't; use demo data there.)")
            default:
                state = .unavailable("Bluetooth isn't ready yet.")
            }
            if s != .poweredOn { cleanup(error: OBDError.bluetoothOff) }
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                                    advertisementData: [String: Any], rssi RSSI: NSNumber) {
        let advertisedName = advertisementData[CBAdvertisementDataLocalNameKey] as? String
        let rssi = RSSI.intValue
        MainActor.assumeIsolated {
            guard let name = peripheral.name ?? advertisedName, !name.isEmpty else { return }
            if let i = discovered.firstIndex(where: { $0.id == peripheral.identifier }) {
                discovered[i].rssi = rssi
            } else {
                discovered.append(Discovered(id: peripheral.identifier, name: name, rssi: rssi, peripheral: peripheral))
                discovered.sort { $0.looksLikeOBD && !$1.looksLikeOBD }
            }
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        MainActor.assumeIsolated {
            guard peripheral === self.peripheral else { return }
            peripheral.discoverServices(nil)
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        MainActor.assumeIsolated {
            guard peripheral === self.peripheral else { return }
            cleanup(error: error ?? OBDError.notConnected)
            state = .idle
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        MainActor.assumeIsolated {
            guard peripheral === self.peripheral else { return }
            let wasReady = isReady
            cleanup(error: OBDError.notConnected)
            state = .idle
            if wasReady { onDisconnect?() }
        }
    }
}

// MARK: - CBPeripheralDelegate

extension BLETransport: CBPeripheralDelegate {
    nonisolated func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        MainActor.assumeIsolated {
            guard peripheral === self.peripheral else { return }
            let services = peripheral.services ?? []
            guard !services.isEmpty else { failConnect(OBDError.noSerialService); return }
            servicesLeft = services.count
            candidates = []
            for s in services { peripheral.discoverCharacteristics(nil, for: s) }
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        MainActor.assumeIsolated {
            guard peripheral === self.peripheral else { return }
            let chars = service.characteristics ?? []
            let notify = chars.first { $0.properties.contains(.notify) || $0.properties.contains(.indicate) }
            let write = chars.first { $0.properties.contains(.write) || $0.properties.contains(.writeWithoutResponse) }
            candidates.append((service, write, notify))
            servicesLeft -= 1
            if servicesLeft == 0 { chooseSerialCharacteristics() }
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic, error: Error?) {
        let ok = error == nil && characteristic.isNotifying
        MainActor.assumeIsolated {
            guard peripheral === self.peripheral, characteristic === notifyChar else { return }
            guard ok else { failConnect(OBDError.noSerialService); return }
            state = .ready(peripheral.name ?? "Adapter")
            if let c = connectWaiter {
                connectWaiter = nil
                c.resume()
            } else {
                onReadyUnprompted?()
            }
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard let data = characteristic.value else { return }
        let text = String(decoding: data, as: UTF8.self)
        MainActor.assumeIsolated {
            guard peripheral === self.peripheral, characteristic === notifyChar else { return }
            rxBuffer += text
            if let prompt = rxBuffer.firstIndex(of: ">") {
                let reply = String(rxBuffer[..<prompt])
                rxBuffer = ""
                if let c = pending { pending = nil; c.resume(returning: reply) }
            }
        }
    }
}

import Foundation

/// Standard OBD-II mode 01 readings this app uses. Values are converted to US units.
enum PID: UInt8, CaseIterable, Identifiable {
    case monitorStatus = 0x01
    case load = 0x04
    case coolant = 0x05
    case stft1 = 0x06
    case ltft1 = 0x07
    case stft2 = 0x08
    case ltft2 = 0x09
    case rpm = 0x0C
    case speed = 0x0D
    case intake = 0x0F
    case maf = 0x10
    case throttle = 0x11
    case fuelLevel = 0x2F
    case distanceSinceClear = 0x31
    case moduleVoltage = 0x42
    case ambient = 0x46
    case oilTemp = 0x5C
    case fuelRate = 0x5E

    var id: UInt8 { rawValue }

    /// Read every cycle.
    static let fast: [PID] = [.rpm, .speed, .throttle, .load, .maf]
    /// Read every few cycles.
    static let slow: [PID] = [.coolant, .intake, .oilTemp, .fuelLevel, .ambient, .moduleVoltage,
                              .stft1, .ltft1, .stft2, .ltft2, .fuelRate, .distanceSinceClear, .monitorStatus]

    var title: String {
        switch self {
        case .monitorStatus: return "Monitor status"
        case .load: return "Engine load"
        case .coolant: return "Coolant"
        case .stft1: return "Short trim B1"
        case .ltft1: return "Long trim B1"
        case .stft2: return "Short trim B2"
        case .ltft2: return "Long trim B2"
        case .rpm: return "RPM"
        case .speed: return "Speed"
        case .intake: return "Intake air"
        case .maf: return "Airflow (MAF)"
        case .throttle: return "Throttle"
        case .fuelLevel: return "Fuel level"
        case .distanceSinceClear: return "Miles since codes cleared"
        case .moduleVoltage: return "System voltage"
        case .ambient: return "Outside temp"
        case .oilTemp: return "Oil temp"
        case .fuelRate: return "Fuel rate"
        }
    }

    var unit: String {
        switch self {
        case .coolant, .intake, .ambient, .oilTemp: return "°F"
        case .load, .throttle, .fuelLevel, .stft1, .ltft1, .stft2, .ltft2: return "%"
        case .rpm: return "rpm"
        case .speed: return "mph"
        case .maf: return "g/s"
        case .distanceSinceClear: return "mi"
        case .moduleVoltage: return "V"
        case .fuelRate: return "gal/h"
        case .monitorStatus: return ""
        }
    }

    var symbol: String {
        switch self {
        case .coolant: return "thermometer.medium"
        case .intake: return "wind"
        case .oilTemp: return "drop.fill"
        case .ambient: return "sun.max.fill"
        case .rpm: return "gauge.with.dots.needle.67percent"
        case .speed: return "speedometer"
        case .throttle: return "pedal.accelerator"
        case .load: return "scalemass.fill"
        case .maf: return "fan.fill"
        case .fuelLevel: return "fuelpump.fill"
        case .moduleVoltage: return "bolt.car.fill"
        case .fuelRate: return "flame.fill"
        case .stft1, .ltft1, .stft2, .ltft2: return "slider.horizontal.3"
        case .distanceSinceClear: return "road.lanes"
        case .monitorStatus: return "checklist"
        }
    }

    var decimals: Int {
        switch self {
        case .maf, .moduleVoltage, .stft1, .ltft1, .stft2, .ltft2, .fuelRate: return 1
        default: return 0
        }
    }

    func format(_ v: Double) -> String {
        v.formatted(.number.precision(.fractionLength(decimals)).grouping(self == .rpm || self == .distanceSinceClear ? .automatic : .never))
    }

    /// Turns the data bytes of a "41 xx" reply into a number in display units.
    func decode(_ d: [UInt8]) -> Double? {
        guard let first = d.first else { return nil }
        let a = Double(first)
        let b = d.count > 1 ? Double(d[1]) : nil
        func fahrenheit(_ c: Double) -> Double { c * 9 / 5 + 32 }
        switch self {
        case .monitorStatus: return nil
        case .load, .throttle, .fuelLevel: return a * 100 / 255
        case .coolant, .intake, .ambient, .oilTemp: return fahrenheit(a - 40)
        case .stft1, .ltft1, .stft2, .ltft2: return (a - 128) * 100 / 128
        case .rpm: guard let b else { return nil }; return (a * 256 + b) / 4
        case .speed: return a * 0.621371
        case .maf: guard let b else { return nil }; return (a * 256 + b) / 100
        case .distanceSinceClear: guard let b else { return nil }; return (a * 256 + b) * 0.621371
        case .moduleVoltage: guard let b else { return nil }; return (a * 256 + b) / 1000
        case .fuelRate: guard let b else { return nil }; return (a * 256 + b) / 20 * 0.264172
        }
    }
}

/// ELM327 command layer: setup, PID reads, VIN, trouble codes.
@MainActor
final class ELM327 {
    private let link: BLETransport
    private(set) var protocolName = ""
    private(set) var isCAN = true

    init(link: BLETransport) { self.link = link }

    private static let protocolNames: [String: String] = [
        "1": "SAE J1850 PWM", "2": "SAE J1850 VPW", "3": "ISO 9141-2",
        "4": "ISO 14230-4 KWP (5-baud)", "5": "ISO 14230-4 KWP (fast)",
        "6": "ISO 15765-4 CAN (11-bit, 500k)", "7": "ISO 15765-4 CAN (29-bit, 500k)",
        "8": "ISO 15765-4 CAN (11-bit, 250k)", "9": "ISO 15765-4 CAN (29-bit, 250k)",
    ]

    func initialize() async throws {
        _ = try? await link.send("ATZ", timeout: 6)          // reset; some clones answer slowly
        try? await Task.sleep(for: .milliseconds(500))
        for cmd in ["ATE0", "ATL0", "ATS0", "ATH0", "ATAT1", "ATSP0"] {
            _ = try await link.send(cmd)
        }
        // The first real request makes the adapter search for the protocol (ATSP0 = automatic).
        let probe = try await link.send("0100", timeout: 15)
        guard !Self.payloads(probe, mode: 0x41, pid: 0x00).isEmpty else {
            throw OBDError.noResponse(Self.clean(probe).joined(separator: " "))
        }
        let dpn = Self.clean((try? await link.send("ATDPN")) ?? "").first ?? ""
        let number = dpn.count == 2 && dpn.hasPrefix("A") ? String(dpn.dropFirst()) : dpn
        isCAN = ["6", "7", "8", "9"].contains(number)
        protocolName = Self.protocolNames[number] ?? (number.isEmpty ? "Unknown" : "Protocol \(number)")
    }

    func readPID(_ pid: UInt8) async throws -> [UInt8]? {
        let raw = try await link.send(String(format: "01%02X", pid))
        return Self.payloads(raw, mode: 0x41, pid: pid).first
    }

    /// Asks the ECUs which mode 01 PIDs they support (0100, 0120, 0140, ...).
    func supportedPIDs() async throws -> Set<UInt8> {
        var supported = Set<UInt8>()
        var base: UInt8 = 0
        while base <= 0xC0 {
            let raw = try await link.send(String(format: "01%02X", base), timeout: 6)
            let replies = Self.payloads(raw, mode: 0x41, pid: base).filter { $0.count >= 4 }
            guard !replies.isEmpty else { break }
            for d in replies {
                for i in 0..<32 where (d[i / 8] >> (7 - UInt8(i % 8))) & 1 == 1 {
                    supported.insert(base + UInt8(i) + 1)
                }
            }
            guard supported.contains(base + 0x20) else { break }
            base += 0x20
        }
        return supported
    }

    func vin() async throws -> String? {
        let raw = try await link.send("0902", timeout: 6)
        var bytes: [UInt8] = []
        for m in Self.messages(raw) where m.count > 2 && m[0] == 0x49 && m[1] == 0x02 {
            bytes += m.dropFirst(2)
        }
        let chars = bytes
            .filter { (0x30...0x39).contains($0) || (0x41...0x5A).contains($0) }
            .map { Character(UnicodeScalar($0)) }
        guard chars.count >= 17 else { return nil }
        return String(chars.suffix(17))
    }

    /// mode "03" = stored codes, "07" = pending codes, "0A" = permanent codes.
    func troubleCodes(mode: String) async throws -> [String] {
        let raw = try await link.send(mode, timeout: 6)
        guard let m = UInt8(mode, radix: 16) else { return [] }
        let replyMode = m + 0x40
        var codes: [String] = []
        for msg in Self.messages(raw) where msg.first == replyMode {
            var data = Array(msg.dropFirst())
            if isCAN, !data.isEmpty { data.removeFirst() }   // CAN replies start with a code count
            var i = 0
            while i + 1 < data.count {
                let a = data[i], b = data[i + 1]
                i += 2
                if a == 0 && b == 0 { continue }
                let code = Self.decodeDTC(a, b)
                if !codes.contains(code) { codes.append(code) }
            }
        }
        return codes
    }

    func clearCodes() async throws {
        _ = try await link.send("04", timeout: 8)
    }

    /// Voltage at the OBD port as measured by the adapter itself.
    func adapterVoltage() async throws -> Double? {
        let raw = try await link.send("ATRV")
        let digits = (Self.clean(raw).first ?? "").filter { $0.isNumber || $0 == "." }
        return Double(digits)
    }

    // MARK: Parsing

    static func decodeDTC(_ a: UInt8, _ b: UInt8) -> String {
        let letter = ["P", "C", "B", "U"][Int(a >> 6)]
        return letter + String((a >> 4) & 0x3) + String(format: "%X%02X", a & 0x0F, b)
    }

    /// Splits a reply into cleaned lines and drops adapter chatter.
    static func clean(_ raw: String) -> [String] {
        raw.uppercased()
            .replacingOccurrences(of: "\n", with: "\r")
            .split(separator: "\r")
            .map { $0.replacingOccurrences(of: " ", with: "").trimmingCharacters(in: .whitespaces) }
            .filter { line in
                !line.isEmpty && line != "OK" && line != "?" && line != "STOPPED"
                    && !line.hasPrefix("SEARCHING") && !line.hasPrefix("BUSINIT")
            }
    }

    /// Turns a reply into whole messages, joining multi-frame CAN replies ("0:...", "1:...").
    static func messages(_ raw: String) -> [[UInt8]] {
        var result: [[UInt8]] = []
        var current: [UInt8]?
        for line in clean(raw) {
            if let colon = line.firstIndex(of: ":"), line.distance(from: line.startIndex, to: colon) <= 2 {
                let index = line[..<colon]
                let body = hexBytes(line[line.index(after: colon)...])
                if index == "0" {
                    if let c = current { result.append(c) }
                    current = body
                } else {
                    current = (current ?? []) + body
                }
            } else if line.count == 3, Int(line, radix: 16) != nil {
                continue   // byte count that comes before a multi-frame reply
            } else {
                if let c = current { result.append(c); current = nil }
                let bytes = hexBytes(Substring(line))
                if !bytes.isEmpty { result.append(bytes) }
            }
        }
        if let c = current { result.append(c) }
        return result
    }

    /// Data bytes of each reply to a mode/PID request (header bytes removed).
    static func payloads(_ raw: String, mode: UInt8, pid: UInt8) -> [[UInt8]] {
        messages(raw)
            .filter { $0.count >= 2 && $0[0] == mode && $0[1] == pid }
            .map { Array($0.dropFirst(2)) }
    }

    static func hexBytes(_ s: Substring) -> [UInt8] {
        guard s.count % 2 == 0, s.allSatisfy(\.isHexDigit) else { return [] }
        var out: [UInt8] = []
        var i = s.startIndex
        while i < s.endIndex {
            let j = s.index(i, offsetBy: 2)
            if let v = UInt8(s[i..<j], radix: 16) { out.append(v) }
            i = j
        }
        return out
    }
}

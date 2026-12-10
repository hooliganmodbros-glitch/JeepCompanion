import Foundation

/// Plain-language meanings for common trouble codes on the 3.6L Pentastar, with a fallback by code family.
enum DTCInfo {
    private static let known: [String: String] = [
        "P0011": "Intake cam timing over-advanced (bank 1). Often low oil or a sticking cam phaser solenoid.",
        "P0014": "Exhaust cam timing over-advanced (bank 1).",
        "P0016": "Crankshaft and camshaft positions don't agree (bank 1 intake).",
        "P0017": "Crankshaft and camshaft positions don't agree (bank 1 exhaust).",
        "P0018": "Crankshaft and camshaft positions don't agree (bank 2 intake).",
        "P0019": "Crankshaft and camshaft positions don't agree (bank 2 exhaust).",
        "P0021": "Intake cam timing over-advanced (bank 2).",
        "P0101": "Airflow (MAF) sensor reading out of range. Check the air filter and intake for leaks.",
        "P0106": "Manifold pressure (MAP) sensor reading out of range.",
        "P0113": "Intake air temperature sensor reading high (circuit).",
        "P0118": "Coolant temperature sensor reading high (circuit).",
        "P0128": "Engine is warming up too slowly. Usually a thermostat stuck open.",
        "P0171": "Running lean on bank 1. Vacuum leak, weak fuel delivery or a dirty MAF.",
        "P0172": "Running rich on bank 1.",
        "P0174": "Running lean on bank 2. Vacuum leak, weak fuel delivery or a dirty MAF.",
        "P0175": "Running rich on bank 2.",
        "P0196": "Oil temperature sensor reading out of range.",
        "P0197": "Oil temperature sensor reading low (circuit).",
        "P0198": "Oil temperature sensor reading high (circuit).",
        "P0520": "Oil pressure sensor circuit fault.",
        "P0521": "Oil pressure sensor reading out of range.",
        "P0522": "Oil pressure sensor reading low (circuit).",
        "P0523": "Oil pressure sensor reading high (circuit).",
        "P0524": "Engine oil pressure too low. Stop and check the oil level before driving on.",
        "P1239": "Engine oil temperature too low (often after long idling).",
        "P1D83": "Implausible engine oil temperature signal.",
        "P0300": "Random or multiple cylinder misfire.",
        "P0301": "Misfire in cylinder 1.",
        "P0302": "Misfire in cylinder 2.",
        "P0303": "Misfire in cylinder 3.",
        "P0304": "Misfire in cylinder 4.",
        "P0305": "Misfire in cylinder 5.",
        "P0306": "Misfire in cylinder 6.",
        "P0335": "Crankshaft position sensor circuit.",
        "P0340": "Camshaft position sensor circuit.",
        "P0420": "Catalytic converter efficiency low (bank 1).",
        "P0430": "Catalytic converter efficiency low (bank 2).",
        "P0441": "Evaporative system purge flow incorrect.",
        "P0455": "Large evaporative system leak. Check the gas cap first.",
        "P0456": "Very small evaporative system leak. Check the gas cap is tight and its seal is clean.",
        "P0457": "Evaporative leak: fuel cap loose or missing.",
        "P0500": "Vehicle speed sensor signal.",
        "P0562": "System voltage low. Check the battery and alternator.",
        "P0563": "System voltage high.",
        "P0700": "Transmission control fault reported.",
    ]

    /// Codes the engine computer sets for oil pressure or oil temperature problems. The Jeep doesn't
    /// share live oil pressure or temperature over standard OBD-II, but it does report these.
    static let oilCodes: Set<String> = ["P0196", "P0197", "P0198", "P0520", "P0521", "P0522", "P0523", "P0524", "P1239", "P1D83"]

    static func describe(_ code: String) -> String {
        if let text = known[code] { return text }
        let family = code.prefix(2)
        switch family {
        case "P0", "P2", "P3": return "Generic powertrain code. Look it up with the repair videos link."
        case "P1": return "Chrysler/Jeep-specific powertrain code. A Jeep-specific lookup gives the exact meaning."
        case "C0", "C1", "C2", "C3": return "Chassis code (brakes, steering or suspension)."
        case "B0", "B1", "B2", "B3": return "Body code (interior, airbags, lighting)."
        default: return "Network communication code between modules."
        }
    }

    static func system(for code: String) -> String {
        switch code.first {
        case "P": return "Powertrain"
        case "C": return "Chassis"
        case "B": return "Body"
        default: return "Network"
        }
    }

    static func videoSearchURL(for code: String) -> URL? {
        var parts = URLComponents(string: "https://www.youtube.com/results")
        parts?.queryItems = [URLQueryItem(name: "search_query", value: "2021 Jeep Gladiator 3.6 \(code)")]
        return parts?.url
    }
}

import Foundation

/// Every user setting in one place: the key it's saved under and its default.
enum Prefs {
    // Angles (degrees)
    static let rollCaution = ("rollCaution", 15.0)
    static let rollDanger = ("rollDanger", 30.0)
    static let pitchCaution = ("pitchCaution", 20.0)
    static let pitchDanger = ("pitchDanger", 35.0)

    // Engine and fuel
    static let coolantWarn = ("coolantWarnF", 230.0)
    static let lowFuel = ("lowFuelPercent", 15.0)
    static let tankGallons = ("tankGallons", 22.0)
    static let mpg = ("averageMPG", 17.0)

    // Alerts
    static let speakWarnings = ("speakWarnings", true)
    static let vibrateWarnings = ("vibrateWarnings", true)

    // Display
    static let keepAwake = ("keepScreenOn", true)
    static let appearance = ("appearance", "system")     // system, light, dark
    static let startPage = ("startPage", 0)              // AppPage raw value

    // Voice
    static let voiceRate = ("voiceRate", 0.92)           // multiple of the normal speaking rate
    static let voiceVolume = ("voiceVolume", 1.0)        // 0…1 of the phone's media volume
    static let pauseMusic = ("pauseMusicWhileSpeaking", true)
    static let startupBriefing = ("startupBriefing", true)

    // Connection and compass
    static let autoConnect = ("autoConnect", true)
    static let compassSource = ("compassSource", "gps")  // gps, magnetic

    static func double(_ p: (String, Double)) -> Double {
        UserDefaults.standard.object(forKey: p.0) as? Double ?? p.1
    }

    static func bool(_ p: (String, Bool)) -> Bool {
        UserDefaults.standard.object(forKey: p.0) as? Bool ?? p.1
    }
}

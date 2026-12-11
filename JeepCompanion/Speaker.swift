import Foundation
import AVFoundation

/// Spoken announcements. Apple doesn't let other apps use the Siri voice itself, so this uses the
/// best installed voice of the same kind: by default the highest-quality British male voice.
/// Downloading a "Premium" or "Enhanced" voice (Settings › Accessibility › Spoken Content › Voices)
/// makes it sound much closer to Siri.
@MainActor
final class Speaker: ObservableObject {
    static let shared = Speaker()

    @Published var voiceID: String? {
        didSet { UserDefaults.standard.set(voiceID, forKey: "voiceID") }
    }
    @Published private(set) var isSpeaking = false

    private let synth = AVSpeechSynthesizer()
    private let watcher = SpeechWatcher()

    private init() {
        voiceID = UserDefaults.standard.string(forKey: "voiceID")
        synth.delegate = watcher
        watcher.onChange = { [weak self] speaking in self?.isSpeaking = speaking }
    }

    /// English voices on this phone, best quality first, British first.
    /// Looked up once: asking the system for its voices is slow.
    static let englishVoices: [AVSpeechSynthesisVoice] = {
        AVSpeechSynthesisVoice.speechVoices()
            .filter { $0.language.hasPrefix("en") }
            .sorted { a, b in
                if a.quality != b.quality { return a.quality.rawValue > b.quality.rawValue }
                if (a.language == "en-GB") != (b.language == "en-GB") { return a.language == "en-GB" }
                return a.name < b.name
            }
    }()

    /// Highest-quality British male voice installed, then any British voice, then the system default.
    static var preferredVoice: AVSpeechSynthesisVoice? {
        let voices = englishVoices
        return voices.first { $0.language == "en-GB" && $0.gender == .male }
            ?? voices.first { $0.language == "en-GB" }
            ?? AVSpeechSynthesisVoice(language: "en-GB")
    }

    var currentVoice: AVSpeechSynthesisVoice? {
        voiceID.flatMap(AVSpeechSynthesisVoice.init(identifier:)) ?? Self.preferredVoice
    }

    func speak(_ text: String) {
        let session = AVAudioSession.sharedInstance()
        // Plays through the truck speakers over Bluetooth or CarPlay. By default music pauses while it
        // talks and resumes after; the other choice lowers the music instead.
        if Prefs.bool(Prefs.pauseMusic) {
            try? session.setCategory(.playback, mode: .spokenAudio, options: [])
        } else {
            try? session.setCategory(.playback, mode: .voicePrompt, options: [.duckOthers, .interruptSpokenAudioAndMixWithOthers])
        }
        try? session.setActive(true)

        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = currentVoice
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate * Float(Prefs.double(Prefs.voiceRate))   // a little slower, less robotic
        utterance.pitchMultiplier = 0.95
        utterance.volume = Float(Prefs.double(Prefs.voiceVolume))
        utterance.postUtteranceDelay = 0.2
        synth.speak(utterance)
    }

    func stop() { synth.stopSpeaking(at: .immediate) }

    static func qualityLabel(_ v: AVSpeechSynthesisVoice) -> String {
        switch v.quality {
        case .premium: return "Premium"
        case .enhanced: return "Enhanced"
        default: return "Standard"
        }
    }
}

/// Lets the app release the audio session (so music comes back up) after speaking.
private final class SpeechWatcher: NSObject, AVSpeechSynthesizerDelegate {
    var onChange: (@MainActor (Bool) -> Void)?

    func speechSynthesizer(_ s: AVSpeechSynthesizer, didStart utterance: AVSpeechUtterance) {
        Task { @MainActor in onChange?(true) }
    }

    func speechSynthesizer(_ s: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) { done(s) }
    func speechSynthesizer(_ s: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) { done(s) }

    /// When nothing else is queued, hand the audio back so paused music resumes.
    private func done(_ s: AVSpeechSynthesizer) {
        let stillTalking = s.isSpeaking
        Task { @MainActor in
            guard !stillTalking else { return }
            onChange?(false)
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
    }
}

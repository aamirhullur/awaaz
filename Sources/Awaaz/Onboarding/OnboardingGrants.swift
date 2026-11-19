import AwaazCore
import AwaazSpeech

/// What the steps' rules read: the two grants, the chosen key, the Globe key setting and the
/// speech model, as one value.
struct OnboardingGrants: Equatable {
    var microphone: Bool
    var accessibility: Bool
    var hotkey: Settings.Hotkey
    /// What the Globe key does on its own; nil until it has been read.
    var globeKey: GlobeKeyUsage?
    /// The speech model for the chosen language; nil until it has been read.
    var speech: SpeechAssetStatus?
    /// Whether takes in the chosen language go to Apple's recognizer, which needs `speech`.
    var hearsWithApple = true

    /// Whether the Globe key is out of the way: always for Right Option, at Do Nothing for Fn.
    var isGlobeKeyDone: Bool {
        PermissionsModel.isGlobeKeyDone(hotkey: hotkey, globeKey: globeKey)
    }
}

import AwaazCore
import AwaazSpeech

struct OnboardingGrants: Equatable {
    var microphone: Bool
    var accessibility: Bool
    var hotkey: Settings.Hotkey
    var globeKey: GlobeKeyUsage?
    var speech: SpeechAssetStatus?
    var hearsWithApple = true

    var isGlobeKeyDone: Bool {
        PermissionsModel.isGlobeKeyDone(hotkey: hotkey, globeKey: globeKey)
    }
}

import AwaazSpeech
import Foundation
import Testing

@testable import Awaaz

@Suite struct LiveEngineTests {
    private func heard(by router: RoutedRecognizer, in locale: String) async throws -> String {
        _ = try await router.start(locale: Locale(identifier: locale), vocabulary: [])
        return try await router.finish()
    }

    @Test func englishGoesToUnifiedAndEverythingElseToApple() async throws {
        let router = RoutedRecognizer(
            apple: FakeRecognizer(takes: ["apple", "apple"]),
            unified: FakeRecognizer(takes: ["unified", "unified"]))
        #expect(try await heard(by: router, in: "en_US") == "unified")
        #expect(try await heard(by: router, in: "de_DE") == "apple")
        #expect(try await heard(by: router, in: "en_IN") == "unified")
    }

    @Test func aBuildWithoutUnifiedHearsEverythingWithApple() async throws {
        let router = RoutedRecognizer(apple: FakeRecognizer(takes: ["apple"]), unified: nil)
        #expect(try await heard(by: router, in: "en_US") == "apple")
    }

    /// A take refused while Unified's models load is refused, not handed to Apple: Apple hears
    /// English differently, and the app says the model is preparing instead.
    @Test func aRefusedEnglishTakeIsNotHandedToApple() async throws {
        let apple = FakeRecognizer(takes: ["apple"])
        let router = RoutedRecognizer(
            apple: apple, unified: FakeRecognizer(takes: ["unified"], refusals: 1))
        await #expect(throws: RecognitionError.modelsPreparing) {
            _ = try await router.start(locale: Locale(identifier: "en_US"), vocabulary: [])
        }
        await #expect(throws: RecognitionError.notStarted) { _ = try await router.finish() }
        #expect(try await heard(by: router, in: "en_US") == "unified")
        #expect(apple.violations.isEmpty)
    }

    @Test func finishingWithoutATakeFails() async {
        let router = RoutedRecognizer(apple: FakeRecognizer(takes: []), unified: nil)
        await #expect(throws: RecognitionError.notStarted) { _ = try await router.finish() }
    }
}

import AwaazCore
import AwaazStore
import AwaazWriting
import Foundation

// ADR 0017 D25
struct LineDictionary {
    let locale: Locale
    let screen: ScreenWords
    let vocabulary: Vocabulary
    let replacements: [Replacement]
    let given: Set<String>
    let plain: DictionaryMatcher?
    let withScreen: DictionaryMatcher?
}

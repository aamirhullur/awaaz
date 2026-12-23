// ADR 0008 D144
/// The words that hold a sentence together and say nothing alone. One of these said twice in a row is a slip.
public enum SmallWords {
    public static let all: Set<String> = [
        "a", "an", "the", "and", "or", "but", "if", "then", "so", "of", "to", "in", "on", "at",
        "by", "for", "with", "from", "as", "is", "are", "was", "were", "be", "been", "it", "its",
        "this", "that", "these", "those", "i", "you", "he", "she", "we", "they", "me", "him", "her",
        "us", "them", "my", "your", "his", "our", "their", "do", "does", "did", "have", "has",
        "had", "will", "would", "can", "could", "should", "may", "might", "there",
    ]

    // ADR 0008 D144
    /// Whether `word`, in lowercase, is one of these, alone or with an ending such as the one in "it's".
    static func contains(_ word: String) -> Bool {
        word == "let's" || all.contains(String(word.prefix { $0 != "'" }))
    }
}

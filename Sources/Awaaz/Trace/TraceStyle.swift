/// How the trace and its caret are drawn in each phase of a take.
enum TraceStyle: Equatable {
    /// Capture is running: the line in listening, the caret solid in textPrimary.
    case live
    /// Released and the writer runs: the line in textTertiary draining into a caret that
    /// blinks in the writing color.
    case draining
    /// Nothing heard: the line at rest in textTertiary, the caret solid.
    case resting
}

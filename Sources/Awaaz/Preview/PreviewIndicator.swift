/// What the caption row's leading slot shows: the trace, a symbol for the outcome states, or the
/// time a carried take has left.
enum PreviewIndicator: Equatable {
    case trace(TraceStyle)
    case inserted
    case clipboard
    case countdown
    case error
}

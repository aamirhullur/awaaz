/// What the caption row's leading slot shows: the trace, or a symbol for the outcome states.
enum PreviewIndicator: Equatable {
    case trace(TraceStyle)
    case inserted
    case clipboard
    case error
}

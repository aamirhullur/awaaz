enum PermissionRowState {
    case checking
    case granted(String)
    case action(String, prominent: Bool, () -> Void)
    case downloading
    case progress(Double)
    case preparing
    case unavailable(String)
}

extension PermissionRowState {
    var isGranted: Bool {
        if case .granted = self {
            return true
        }
        return false
    }

    // ADR 0011 D223
    var isPending: Bool {
        switch self {
        case .action, .downloading, .progress, .preparing, .unavailable: true
        case .checking, .granted: false
        }
    }
}

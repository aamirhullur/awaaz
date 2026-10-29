/// What the trailing column of a permission row shows.
enum PermissionRowState {
    /// The grant is being read.
    case checking
    /// Granted, or Installed for the speech model, with the checkmark.
    case granted(String)
    /// A button: Allow for the system prompt, Open System Settings, or Download.
    case action(String, prominent: Bool, () -> Void)
    /// The speech model is downloading.
    case downloading
    /// The English model is downloading, this share of it so far.
    case progress(Double)
    /// The English model is being checked, unpacked or loaded.
    case preparing
    /// Nothing can be done here, with a short reason.
    case unavailable(String)
}

extension PermissionRowState {
    /// Whether the row shows the check.
    var isGranted: Bool {
        if case .granted = self {
            return true
        }
        return false
    }

    /// Whether the row shows something short of the check that the person can see: a button, the
    /// download, or a reason. Only a row that has shown one of these animates its check in; a row
    /// whose first known state is the check, read as the window appears, just shows it.
    var isPending: Bool {
        switch self {
        case .action, .downloading, .progress, .preparing, .unavailable: true
        case .checking, .granted: false
        }
    }
}

import ServiceManagement

/// The login item registration for the app bundle itself.
enum LaunchAtLogin {
    static var isEnabled: Bool {
        if E2EMode.isActive { return E2EMode.launchAtLogin }
        return SMAppService.mainApp.status == .enabled
    }

    static func set(_ enabled: Bool) throws {
        // An E2E run only remembers the choice; it never registers a login item.
        if E2EMode.isActive {
            E2EMode.launchAtLogin = enabled
            return
        }
        if enabled {
            try SMAppService.mainApp.register()
        } else {
            try SMAppService.mainApp.unregister()
        }
    }
}

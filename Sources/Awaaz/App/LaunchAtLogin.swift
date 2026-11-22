import ServiceManagement

enum LaunchAtLogin {
    static var isEnabled: Bool {
        if E2EMode.isActive { return E2EMode.launchAtLogin }
        return SMAppService.mainApp.status == .enabled
    }

    static func set(_ enabled: Bool) throws {
        // ADR 0013 D19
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

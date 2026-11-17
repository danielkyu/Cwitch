//
//  LaunchAtLogin.swift
//  Cwitch
//
//  Created by Daniel on 11/16/26.
//

import Observation
import ServiceManagement

/// Whether Cwitch opens automatically when you log in, using the system's
/// Login Items (System Settings → General → Login Items & Extensions).
@Observable
final class LaunchAtLogin {
    /// Whether Cwitch is registered to open at login.
    private(set) var isEnabled = false

    init() {
        refresh()
    }

    /// Re-reads the setting from the system, which can also be changed in System Settings.
    func refresh() {
        isEnabled = SMAppService.mainApp.status == .enabled
    }

    /// Turns opening at login on or off.
    ///
    /// If macOS needs the user's approval first, System Settings opens at Login Items.
    func setEnabled(_ enabled: Bool) throws {
        defer { refresh() }
        let service = SMAppService.mainApp

        if enabled {
            try service.register()
            if service.status == .requiresApproval {
                SMAppService.openSystemSettingsLoginItems()
            }
        } else if service.status != .notRegistered {
            try service.unregister()
        }
    }
}

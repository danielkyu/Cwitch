//
//  MenuBarMenu.swift
//  Cwitch
//
//  Created by Daniel on 11/9/26.
//

import AppKit
import SwiftUI

/// The contents of the menu shown when the menu bar icon is clicked.
///
/// Lists each configured environment alphabetically (the active one shows a
/// checkmark), followed by a divider and the app's commands.
struct MenuBarMenu: View {
    let switcher: EnvironmentSwitcher
    let launchAtLogin: LaunchAtLogin

    @Environment(\.openWindow) private var openWindow

    /// The environments sorted by name the way Finder sorts: case-insensitively,
    /// and with numbers in numeric order ("env2" before "env10").
    private var sortedEnvironments: [AppConfig.Environment] {
        switcher.environments.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// Shows the active environment; choosing another one starts a switch.
    /// The checkmark only moves once the switch succeeds.
    private var selection: Binding<AppConfig.Environment.ID?> {
        Binding(
            get: { switcher.activeEnvironmentID },
            set: { switchTo($0) }
        )
    }

    /// Shows whether Cwitch opens at login; toggling it updates the system setting.
    private var launchesAtLogin: Binding<Bool> {
        Binding(
            get: { launchAtLogin.isEnabled },
            set: { setLaunchAtLogin($0) }
        )
    }

    var body: some View {
        if !switcher.environments.isEmpty {
            // An inline picker renders as menu items with a checkmark on the selection.
            Picker("Environment", selection: selection) {
                ForEach(sortedEnvironments) { environment in
                    Text(environment.name)
                        .tag(Optional(environment.id))
                }
            }
            .pickerStyle(.inline)
            .labelsHidden()
            .disabled(switcher.isSwitching)

            Divider()
        }

        Button("Console") {
            openWindow(id: ConsoleView.windowID)
            // Menu bar apps aren't frontmost by default; bring the window forward.
            NSApplication.shared.activate()
        }
        .keyboardShortcut("c")

        Button("Unload") {
            switchTo(nil)
        }
        .keyboardShortcut("u")
        .disabled(switcher.isSwitching || switcher.activeEnvironmentID == nil)

        // Unloads the active environment, then re-reads the config file from disk.
        Button("Reset") {
            perform { () async throws(EnvironmentSwitcher.Failure) in try await switcher.reload() }
        }
        .keyboardShortcut("r")
        .disabled(switcher.isSwitching)

        // Shown with a checkmark when on. Opens Cwitch when you log in.
        Toggle("Launch on Startup", isOn: launchesAtLogin)
            // Pick up changes made in System Settings since the menu was last shown.
            .onAppear { launchAtLogin.refresh() }

        Button("Install Command Line Tool…") {
            installCommandLineTool()
        }

        // The standard About window shows the version and Resources/Credits.rtf,
        // which holds the notices for bundled open-source software.
        Button("About Cwitch") {
            NSApplication.shared.activate()
            NSApplication.shared.orderFrontStandardAboutPanel(nil)
        }

        Button("Quit") {
            NSApplication.shared.terminate(nil)
        }
        .keyboardShortcut("q")
    }

    private func switchTo(_ id: AppConfig.Environment.ID?) {
        perform { () async throws(EnvironmentSwitcher.Failure) in try await switcher.switchTo(id) }
    }

    /// Runs a switcher action in the background, showing an alert if it fails.
    ///
    /// Swift doesn't infer a closure's typed `throws` from its body, so callers
    /// spell it out: `perform { () async throws(EnvironmentSwitcher.Failure) in … }`.
    private func perform(_ action: @escaping () async throws(EnvironmentSwitcher.Failure) -> Void) {
        Task {
            do throws(EnvironmentSwitcher.Failure) {
                try await action()
            } catch {
                AppAlert.present(title: error.title, message: error.message, details: error.details)
            }
        }
    }

    private func setLaunchAtLogin(_ enabled: Bool) {
        do {
            try launchAtLogin.setEnabled(enabled)
        } catch {
            AppAlert.present(
                title: enabled
                    ? String(localized: "Couldn't turn on Launch on Startup")
                    : String(localized: "Couldn't turn off Launch on Startup"),
                message: error.localizedDescription
            )
        }
    }

    private func installCommandLineTool() {
        do throws(CommandLineToolInstaller.InstallError) {
            try CommandLineToolInstaller.install()
            AppAlert.present(
                title: String(localized: "The cwitch command is installed"),
                message: String(localized: "Run “cwitch --help” in Terminal to get started. “\(CommandLineToolInstaller.linkURL.path(percentEncoded: false))” links to the copy inside Cwitch, so it updates along with the app."),
                style: .informational
            )
        } catch .cancelled {
            // The user dismissed the password prompt; nothing to report.
        } catch {
            AppAlert.present(
                title: String(localized: "Couldn't install the cwitch command"),
                message: error.localizedDescription
            )
        }
    }
}

#Preview {
    MenuBarMenu(
        switcher: EnvironmentSwitcher(
            loadConfiguration: {
                try AppConfig(yaml: """
                    environments:
                      prod:
                        overlay: { enabled: true }
                      sandbox:
                        overlay: { enabled: true, text: { color: "FFB900" } }
                    """)
            },
            hooks: HookRunner(console: ConsoleLog()),
            processes: ProcessSupervisor(console: ConsoleLog()),
            overlay: OverlayController()
        ),
        launchAtLogin: LaunchAtLogin()
    )
}

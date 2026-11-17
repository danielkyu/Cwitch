//
//  CwitchApp.swift
//  Cwitch
//
//  Created by Daniel on 11/9/26.
//

import SwiftUI

/// The app's entry point.
///
/// Cwitch is a menu bar–only (agent) app: `LSUIElement` is set in the target's
/// build settings, so there is no Dock icon and no main window. The only UI is
/// the menu bar item declared below.
@main
struct CwitchApp: App {
    /// The transcript shown in the Console window.
    @State private var console: ConsoleLog
    /// Runs hook scripts and forwards input typed in the Console window to them.
    @State private var hookRunner: HookRunner
    /// Loads the environments, owns the active one, and runs hooks and processes when it changes.
    @State private var switcher: EnvironmentSwitcher
    /// Whether Cwitch opens automatically at login.
    @State private var launchAtLogin = LaunchAtLogin()
    /// Receives commands from the `cwitch` command-line tool.
    @State private var commandServer: CommandServer

    init() {
        SingleInstance.ensureOnlyCopy()
        TerminationSignals.quitNormallyOnSignal()

        let console = ConsoleLog()
        let hookRunner = HookRunner(console: console)
        let processes = ProcessSupervisor(console: console)
        processes.stopLeftoverProcesses()
        processes.onUnexpectedExit = { exit in
            AppAlert.present(title: exit.title, message: exit.message, details: exit.failure.output)
        }

        // Always read from disk, so Reset (and function lookups) pick up edits to the file.
        let loadConfiguration = { try AppConfigFile.loadOrCreate() }
        let switcher = EnvironmentSwitcher(
            loadConfiguration: loadConfiguration,
            hooks: hookRunner,
            processes: processes,
            overlay: OverlayController()
        )
        let commandServer = CommandServer(handler: CommandHandler(switcher: switcher, loadConfiguration: loadConfiguration))
        commandServer.start()

        _console = State(initialValue: console)
        _hookRunner = State(initialValue: hookRunner)
        _switcher = State(initialValue: switcher)
        _commandServer = State(initialValue: commandServer)
    }

    var body: some Scene {
        // `MenuBarIcon` is a template image (the app icon's chevrons in one color),
        // so macOS tints it to match the menu bar.
        MenuBarExtra("Cwitch", image: "MenuBarIcon") {
            MenuBarMenu(switcher: switcher, launchAtLogin: launchAtLogin)
        }

        Window("Console", id: ConsoleView.windowID) {
            ConsoleView(console: console, hookRunner: hookRunner)
        }
        .defaultSize(width: 640, height: 400)
        // Only open when chosen from the menu, not at launch or on relaunch.
        .defaultLaunchBehavior(.suppressed)
        .restorationBehavior(.disabled)
    }
}

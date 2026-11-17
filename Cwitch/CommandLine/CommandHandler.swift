//
//  CommandHandler.swift
//  Cwitch
//
//  Created by Daniel on 11/16/26.
//

import CwitchIPC
import Foundation

/// Carries out commands from the `cwitch` tool using the same switching logic as the menu.
///
/// Failures are reported back to the tool rather than shown as alerts.
final class CommandHandler {
    private let switcher: EnvironmentSwitcher
    /// Reads the configuration file from disk, for looking up functions.
    private let loadConfiguration: () throws -> AppConfig

    init(switcher: EnvironmentSwitcher, loadConfiguration: @escaping () throws -> AppConfig) {
        self.switcher = switcher
        self.loadConfiguration = loadConfiguration
    }

    /// The reply to a request from a `cwitch` built for a different protocol version.
    static let incompatibleVersionResponse = CommandResponse.failure(
        title: String(localized: "This version of cwitch doesn't match the Cwitch app"),
        message: String(localized: "Reinstall it by choosing Install Command Line Tool… from the Cwitch menu."),
        details: nil
    )

    func handle(_ request: CommandRequest) async -> CommandResponse {
        guard request.protocolVersion == CwitchIPC.protocolVersion else {
            return Self.incompatibleVersionResponse
        }

        switch request.command {
        case .load(let name):
            return await whenNotSwitching { await load(name) }
        case .unload:
            return await whenNotSwitching { await unload() }
        case .reset:
            return await whenNotSwitching { await reset() }
        case .function(let name):
            return function(named: name)
        }
    }

    /// Runs `action`, unless a switch is already in progress.
    private func whenNotSwitching(_ action: () async -> CommandResponse) async -> CommandResponse {
        guard !switcher.isSwitching else {
            return .failure(
                title: String(localized: "Cwitch is busy"),
                message: String(localized: "Another switch is in progress. Try again when it finishes."),
                details: nil
            )
        }
        return await action()
    }

    private func load(_ name: String) async -> CommandResponse {
        guard let environment = switcher.environments.first(where: { $0.name == name }) else {
            return .failure(
                title: String(localized: "There's no environment named “\(name)”"),
                message: availableEnvironmentsDescription,
                details: nil
            )
        }

        guard switcher.activeEnvironmentID != environment.id else {
            return .success(message: String(localized: "\(name) is already loaded."))
        }

        do throws(EnvironmentSwitcher.Failure) {
            try await switcher.switchTo(environment.id)
            return .success(message: String(localized: "Loaded: \(name)."))
        } catch {
            return CommandResponse(error)
        }
    }

    private func unload() async -> CommandResponse {
        guard let active = switcher.activeEnvironmentID else {
            return .success(message: String(localized: "No environment is loaded."))
        }

        do throws(EnvironmentSwitcher.Failure) {
            try await switcher.switchTo(nil)
            return .success(message: String(localized: "Unloaded: \(active)."))
        } catch {
            return CommandResponse(error)
        }
    }

    private func reset() async -> CommandResponse {
        let previouslyActive = switcher.activeEnvironmentID

        do throws(EnvironmentSwitcher.Failure) {
            try await switcher.reload()
        } catch {
            return CommandResponse(error)
        }

        let reloaded = String(localized: "Reloaded the configuration. \(availableEnvironmentsDescription)")
        guard let previouslyActive else {
            return .success(message: reloaded)
        }
        return .success(message: String(localized: "Unloaded “\(previouslyActive)”.") + "\n" + reloaded)
    }

    /// Looks up a function in a fresh read of the configuration file, so edits to
    /// functions take effect without a Reset. The active environment's `vars` come
    /// from the loaded configuration, matching the hooks and processes that ran.
    private func function(named name: String) -> CommandResponse {
        let configuration: AppConfig
        do {
            configuration = try loadConfiguration()
        } catch {
            return .failure(
                title: String(localized: "Couldn't load the configuration"),
                message: String(localized: "“\(AppConfigFile.defaultURL.path(percentEncoded: false))” couldn't be loaded."),
                details: AppConfigFile.describe(error)
            )
        }

        guard let function = configuration.functions.first(where: { $0.name == name }) else {
            let names = configuration.functions.map(\.name).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
            return .failure(
                title: String(localized: "There's no function named “\(name)”"),
                message: names.isEmpty
                    ? String(localized: "No functions are configured in ~/.cwitch/config.yaml.")
                    : String(localized: "Available functions: \(names.joined(separator: ", "))."),
                details: nil
            )
        }
        return .function(command: function.command, variables: switcher.activeEnvironment?.vars ?? [:])
    }

    private var availableEnvironmentsDescription: String {
        let names = switcher.environments
            .map(\.name)
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        guard !names.isEmpty else {
            return String(localized: "No environments are configured in ~/.cwitch/config.yaml.")
        }
        return String(localized: "Available environments: \(names.joined(separator: ", ")).")
    }
}

extension CommandResponse {
    /// A failure response describing a switch that didn't complete.
    init(_ error: EnvironmentSwitcher.Failure) {
        self = .failure(
            title: error.title,
            message: error.message,
            details: error.details.isEmpty ? nil : error.details
        )
    }
}

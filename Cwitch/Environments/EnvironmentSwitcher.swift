//
//  EnvironmentSwitcher.swift
//  Cwitch
//
//  Created by Daniel on 11/16/26.
//

import Foundation
import Observation
import OSLog

/// Loads the configured environments, tracks the active one, and switches
/// between them by running their hooks and starting or stopping their processes.
@Observable
final class EnvironmentSwitcher {
    /// Why a switch or reload didn't complete.
    nonisolated enum Failure: Error, Sendable {
        /// An unload hook for `environment` failed; it's still the active environment.
        case unloadFailed(environment: String, failure: HookRunner.Failure)
        /// A load hook for `environment` failed; no environment is active.
        case loadFailed(environment: String, failure: HookRunner.Failure)
        /// A process for `environment` couldn't be started; no environment is active.
        case processFailed(environment: String, failure: ProcessSupervisor.Failure)
        /// The configuration file couldn't be loaded; the previous environments are kept.
        case configurationFailed(description: String)

        /// A short summary, suitable for an alert's title.
        var title: String {
            switch self {
            case .unloadFailed(let environment, _):
                String(localized: "Couldn't switch away from “\(environment)”")
            case .loadFailed(let environment, _), .processFailed(let environment, _):
                String(localized: "Couldn't switch to “\(environment)”")
            case .configurationFailed:
                String(localized: "Couldn't reload the configuration")
            }
        }

        /// What failed, how, and what state the app is now in.
        var message: String {
            switch self {
            case .unloadFailed(let environment, let failure):
                String(localized: "The unload hook “\(failure.path)” \(failure.reasonDescription).\n\n“\(environment)” is still the active environment. Any processes it started have been stopped.")
            case .loadFailed(_, let failure):
                String(localized: "The load hook “\(failure.path)” \(failure.reasonDescription).\n\nNo environment is active.")
            case .processFailed(_, let failure):
                String(localized: "The process “\(failure.name)” \(failure.reasonDescription).\n\nNo environment is active.")
            case .configurationFailed:
                String(localized: "“\(AppConfigFile.defaultURL.path(percentEncoded: false))” couldn't be loaded, so the previous configuration is still in use. No environment is active.")
            }
        }

        /// Supporting detail: everything a failed hook or process printed, or why
        /// the configuration was invalid.
        var details: String {
            switch self {
            case .unloadFailed(_, let failure), .loadFailed(_, let failure):
                failure.output
            case .processFailed(_, let failure):
                failure.output
            case .configurationFailed(let description):
                description
            }
        }
    }

    /// All configured environments, in config-file order.
    private(set) var environments: [AppConfig.Environment] = []

    /// The active environment's ID, or `nil` if none is active.
    ///
    /// The overlay always reflects this: it shows the active environment's name
    /// (if its overlay is enabled) and disappears when no environment is active.
    private(set) var activeEnvironmentID: AppConfig.Environment.ID? {
        didSet {
            overlay.update(for: environment(withID: activeEnvironmentID))
        }
    }

    /// The active environment, or `nil` if none is active.
    var activeEnvironment: AppConfig.Environment? {
        environment(withID: activeEnvironmentID)
    }

    /// Whether a switch or reload is in progress. New requests are ignored meanwhile.
    private(set) var isSwitching = false

    /// Runs hook scripts and records their output for the Console window.
    private let hooks: HookRunner

    /// Starts and stops each environment's long-running processes.
    private let processes: ProcessSupervisor

    /// Shows the active environment's name on screen.
    private let overlay: OverlayController

    /// Reads and parses the configuration file from disk.
    @ObservationIgnored private let loadConfiguration: () throws -> AppConfig

    /// Creates a switcher and loads the environments.
    ///
    /// If the configuration can't be loaded, the error is logged and there are no environments.
    ///
    /// - Parameter loadConfiguration: Reads the configuration from disk. Called now and on every ``reload()``.
    init(
        loadConfiguration: @escaping () throws -> AppConfig,
        hooks: HookRunner,
        processes: ProcessSupervisor,
        overlay: OverlayController
    ) {
        self.loadConfiguration = loadConfiguration
        self.hooks = hooks
        self.processes = processes
        self.overlay = overlay

        do {
            try loadEnvironments()
        } catch {
            let description = AppConfigFile.describe(error)
            Logger.configuration.error("Failed to load configuration: \(description, privacy: .public)")
        }
    }

    /// Unloads the active environment, then re-reads the configuration file from disk.
    ///
    /// - If an unload hook fails, the reload stops and the active environment doesn't change.
    /// - If the file can't be loaded, the previous environments are kept and none is active.
    ///
    /// Does nothing if a switch or reload is already in progress.
    func reload() async throws(Failure) {
        guard !isSwitching else { return }
        try await switchTo(nil)

        do {
            try loadEnvironments()
        } catch {
            let description = AppConfigFile.describe(error)
            Logger.configuration.error("Failed to reload configuration: \(description, privacy: .public)")
            throw .configurationFailed(description: description)
        }
    }

    /// Replaces ``environments`` with a fresh read of the configuration file.
    private func loadEnvironments() throws {
        environments = try loadConfiguration().environments
        let count = environments.count
        let path = AppConfigFile.defaultURL.path(percentEncoded: false)
        Logger.configuration.info("Loaded \(count) environment(s) from \(path, privacy: .public)")
    }

    /// Makes the environment with `id` active, or deactivates the current one if `id` is `nil`.
    ///
    /// 1. The active environment's processes are stopped, most recently started
    ///    first (SIGTERM, then SIGKILL if needed).
    /// 2. Its unload hooks run in order. If one fails, the switch stops there
    ///    and it stays the active environment (with its processes stopped).
    /// 3. The new environment's load hooks run in order, then its processes
    ///    start in order. If anything fails, no environment is left active.
    ///
    /// Each environment's `vars` are given to its hooks (both load and unload) and
    /// processes, so they're in effect from before its first load hook until after
    /// its last unload hook.
    ///
    /// Does nothing if `id` is already active or another switch is in progress.
    func switchTo(_ id: AppConfig.Environment.ID?) async throws(Failure) {
        guard !isSwitching, id != activeEnvironmentID else { return }
        isSwitching = true
        defer { isSwitching = false }

        if let outgoing = environment(withID: activeEnvironmentID) {
            await processes.stopAll()
            do throws(HookRunner.Failure) {
                try await hooks.runAll(outgoing.hooks.unload, variables: outgoing.vars)
            } catch {
                throw .unloadFailed(environment: outgoing.name, failure: error)
            }
            activeEnvironmentID = nil
        }

        if let incoming = environment(withID: id) {
            do throws(HookRunner.Failure) {
                try await hooks.runAll(incoming.hooks.load, variables: incoming.vars)
            } catch {
                throw .loadFailed(environment: incoming.name, failure: error)
            }
            do throws(ProcessSupervisor.Failure) {
                try await processes.start(incoming.processes, variables: incoming.vars, for: incoming.name)
            } catch {
                throw .processFailed(environment: incoming.name, failure: error)
            }
            activeEnvironmentID = incoming.id
        }
    }

    private func environment(withID id: AppConfig.Environment.ID?) -> AppConfig.Environment? {
        guard let id else { return nil }
        return environments.first { $0.id == id }
    }
}

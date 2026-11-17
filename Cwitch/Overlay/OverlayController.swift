//
//  OverlayController.swift
//  Cwitch
//
//  Created by Daniel on 11/16/26.
//

import AppKit
import SwiftUI

/// Shows the active environment's name in the upper-left corner of every screen.
///
/// The overlay is a transparent, click-through panel per screen that floats above
/// other windows (including full-screen apps and every Space) without taking
/// focus, so the computer can be used normally underneath it.
final class OverlayController {
    /// One panel per screen while the overlay is visible.
    private var panels: [NSPanel] = []

    /// The environment whose overlay is shown, if any.
    private var environment: AppConfig.Environment?

    init() {
        // Rebuild the panels when displays are added, removed or rearranged.
        // The observer lives as long as the app, so it's never removed.
        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.rebuildPanels()
            }
        }
    }

    /// Shows the overlay for `environment` if its overlay is enabled; otherwise
    /// (including when `environment` is `nil`) hides it.
    func update(for environment: AppConfig.Environment?) {
        self.environment = environment
        rebuildPanels()
    }

    private func rebuildPanels() {
        for panel in panels {
            panel.close()
        }
        panels.removeAll()

        guard let environment, environment.overlay.enabled else { return }
        panels = NSScreen.screens.map { screen in
            makePanel(on: screen, showing: environment.name, style: environment.overlay.text)
        }
    }

    private func makePanel(
        on screen: NSScreen,
        showing name: String,
        style: AppConfig.Environment.Overlay.TextStyle
    ) -> NSPanel {
        let panel = NSPanel(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true  // Clicks pass through to the windows behind.
        panel.isReleasedWhenClosed = false
        panel.level = .statusBar  // Above normal and floating windows.
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]

        let hostingView = NSHostingView(rootView: OverlayView(name: name, style: style))
        hostingView.sizingOptions = []  // The panel sets the size, not the text.
        panel.contentView = hostingView

        // The visible frame excludes the menu bar and Dock, so the name sits just below the menu bar.
        panel.setFrame(screen.visibleFrame, display: false)
        panel.orderFrontRegardless()
        return panel
    }
}

/// The content of an overlay panel: the environment's name in the upper-left corner.
private struct OverlayView: View {
    let name: String
    let style: AppConfig.Environment.Overlay.TextStyle

    var body: some View {
        Group {
            if style.blinks {
                // Each tick flips the text between shown and hidden. Ticks are aligned to a
                // fixed start date, so overlays on different screens blink in sync.
                TimelineView(.periodic(from: Self.blinkEpoch, by: style.blink)) { context in
                    label.opacity(isShown(at: context.date) ? 1 : 0)
                }
            } else {
                label
            }
        }
        .padding(.top, 8)
        .padding(.horizontal, 32)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .accessibilityHidden(true)
    }

    /// The reference point that blink ticks are counted from.
    private static let blinkEpoch = Date(timeIntervalSinceReferenceDate: 0)

    /// Whether blinking text is in its "shown" half at `date`: shown for one
    /// `blink` interval, hidden for the next, and so on.
    private func isShown(at date: Date) -> Bool {
        // Rounding (rather than truncating) keeps a tick that lands a hair before an
        // interval boundary from being counted in the previous interval.
        let intervals = (date.timeIntervalSince(Self.blinkEpoch) / style.blink).rounded()
        return Int(intervals).isMultiple(of: 2)
    }

    /// The environment's name, styled according to the config.
    private var label: some View {
        Text(name)
            .font(.system(size: style.size, weight: .heavy))
            .foregroundStyle(Color(style.color))
            // A soft shadow keeps the name legible over backgrounds close to its color.
            .shadow(color: .black.opacity(0.25), radius: 3, y: 1)
            .lineLimit(1)
            .minimumScaleFactor(0.2)  // Shrink rather than truncate long names.
            // `transparency` runs from 0 (opaque) to 1 (invisible); opacity is the reverse.
            .opacity(1 - style.transparency)
    }
}

extension Color {
    /// Creates a SwiftUI color from a color in the config.
    init(_ hexColor: AppConfig.HexColor) {
        self.init(
            .sRGB,
            red: Double(hexColor.red) / 255,
            green: Double(hexColor.green) / 255,
            blue: Double(hexColor.blue) / 255
        )
    }
}

#Preview("Steady") {
    OverlayView(name: "prod", style: .default)
        .frame(width: 800, height: 400)
        .background(.white)
}

#Preview("Blinking") {
    let defaults = AppConfig.Environment.Overlay.TextStyle.default
    let style = AppConfig.Environment.Overlay.TextStyle(
        blink: 0.5,
        color: defaults.color,
        size: defaults.size,
        transparency: defaults.transparency
    )

    OverlayView(name: "prod", style: style)
        .frame(width: 800, height: 400)
        .background(.white)
}

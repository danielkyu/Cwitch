//
//  ConsoleView.swift
//  Cwitch
//
//  Created by Daniel on 11/16/26.
//

import SwiftUI

/// The Console window: a live transcript of script and process output, with a
/// field for sending input to the running hook.
struct ConsoleView: View {
    /// The identifier used to open the Console window.
    static let windowID = "console"

    let console: ConsoleLog
    /// Receives input typed in the window.
    let hookRunner: HookRunner

    @State private var input = ""
    @FocusState private var isInputFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            transcript
            Divider()
            inputField
        }
        .frame(minWidth: 480, minHeight: 240)
        .toolbar {
            Button("Clear", systemImage: "trash") {
                console.clear()
            }
            .disabled(console.entries.isEmpty)
        }
    }

    private var transcript: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 4) {
                ForEach(console.entries) { entry in
                    TranscriptEntryRow(entry: entry)
                }
            }
            .padding(10)
        }
        // Start at, and stay pinned to, the newest output.
        .defaultScrollAnchor(.bottom)
        .defaultScrollAnchor(.bottom, for: .sizeChanges)
        .overlay {
            if console.entries.isEmpty {
                ContentUnavailableView(
                    "No Output",
                    systemImage: "terminal",
                    description: Text("Output from environment hooks and processes appears here.")
                )
            }
        }
    }

    private var inputField: some View {
        TextField(
            "Input",
            text: $input,
            prompt: Text(hookRunner.isAcceptingInput ? "Type input for the running hook and press Return" : "No hook is running")
        )
        .textFieldStyle(.plain)
        .font(.body.monospaced())
        .focused($isInputFocused)
        .disabled(!hookRunner.isAcceptingInput)
        .onSubmit(sendInput)
        .padding(10)
        .onChange(of: hookRunner.isAcceptingInput) { _, isAcceptingInput in
            if isAcceptingInput { isInputFocused = true }
        }
    }

    private func sendInput() {
        hookRunner.send(input)
        input = ""
        isInputFocused = true
    }
}

/// A single line or block of the console transcript.
private struct TranscriptEntryRow: View {
    let entry: ConsoleLog.Entry

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            // Process output is labeled with the process's name; script output isn't.
            if let source = entry.source {
                Text(source)
                    .foregroundStyle(.secondary)
            }
            Text(displayText)
                .fontWeight(entry.kind == .command ? .semibold : .regular)
                .foregroundStyle(color)
                .textSelection(.enabled)
        }
        .font(.body.monospaced())
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// The entry's text, without the trailing newline most output ends with
    /// (which would otherwise render as a blank line).
    private var displayText: String {
        entry.text.hasSuffix("\n") ? String(entry.text.dropLast()) : entry.text
    }

    private var color: Color {
        switch entry.kind {
        case .command, .output: .primary
        case .input: .accentColor
        case .success: .green
        case .failure: .red
        }
    }
}

#Preview {
    let console = ConsoleLog()
    ConsoleView(console: console, hookRunner: HookRunner(console: console))
}

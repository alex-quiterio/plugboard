import AppKit
import PlugboardCore
import SwiftUI

enum Theme {
    static let glow = LinearGradient(
        colors: [Color(red: 1.0, green: 0.72, blue: 0.30), Color(red: 1.0, green: 0.43, blue: 0.31)],
        startPoint: .topLeading, endPoint: .bottomTrailing
    )
    static let on = Color(red: 1.0, green: 0.62, blue: 0.25)
}

/// The menu bar panel: a switch per plug.
struct PanelView: View {
    @EnvironmentObject private var state: AppState

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            if state.looksBlocked { blockedBanner }
            if state.rows.isEmpty {
                emptyState
            } else {
                VStack(spacing: 6) {
                    ForEach(state.rows) { row in PlugRow(row: row) }
                }
            }
            Divider().opacity(0.5)
            footer
        }
        .padding(14)
        .frame(width: 300)
        .onAppear {
            state.reload()
            state.refresh()
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Theme.glow)
                Image(systemName: "powerplug.fill")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(.white)
            }
            .frame(width: 30, height: 30)
            .shadow(color: .orange.opacity(0.35), radius: 6, y: 2)

            VStack(alignment: .leading, spacing: 1) {
                Text("Plugboard").font(.system(size: 15, weight: .bold, design: .rounded))
                Text(state.rows.isEmpty ? "No plugs yet" : "\(state.onCount) of \(state.rows.count) on")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if !state.rows.isEmpty {
                Button("All off", action: state.allOff)
                    .buttonStyle(.borderless)
                    .font(.system(size: 12, weight: .medium))
                    .disabled(!state.anyOn)
            }
        }
    }

    private var blockedBanner: some View {
        Button {
            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_LocalNetwork")!)
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "wifi.exclamationmark").foregroundStyle(.orange)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Allow Local Network access").font(.system(size: 12, weight: .semibold))
                    Text("No plug answers. Turn on Plugboard in Privacy & Security → Local Network.")
                        .font(.system(size: 11)).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                Image(systemName: "arrow.up.forward.app").foregroundStyle(.secondary)
            }
            .padding(10)
            .background(.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Set up your plugs once").font(.system(size: 12, weight: .semibold))
            Text("Run this in Terminal; it fetches each plug's name and key from Tuya. See the README.")
                .font(.system(size: 11)).foregroundStyle(.secondary)
            HStack {
                Text(setupCommand)
                    .font(.system(size: 10, design: .monospaced))
                    .lineLimit(1).truncationMode(.middle)
                Spacer()
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(setupCommand, forType: .string)
                } label: { Image(systemName: "doc.on.doc") }
                    .buttonStyle(.borderless)
                    .help("Copy")
            }
            .padding(8)
            .background(.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
    }

    private var setupCommand: String {
        "\"\(Bundle.main.executablePath ?? "Plugboard")\" setup"
    }

    private var footer: some View {
        HStack {
            Toggle(isOn: Binding(get: { state.launchAtLogin }, set: state.setLaunchAtLogin)) {
                Text("Launch at login").font(.system(size: 12))
            }
            .toggleStyle(.switch)
            .controlSize(.mini)
            Spacer()
            Button { state.reload(); state.refresh() } label: { Image(systemName: "arrow.clockwise") }
                .buttonStyle(.borderless)
                .help("Refresh")
            Button("Quit") { NSApp.terminate(nil) }
                .buttonStyle(.borderless)
                .font(.system(size: 12))
                .keyboardShortcut("q")
        }
    }
}

private struct PlugRow: View {
    @EnvironmentObject private var state: AppState
    let row: AppState.Row
    @StateObject private var edit = EditState()

    private var on: Bool { row.isOn == true }

    var body: some View {
        HStack(spacing: 10) {
            ZStack {
                Circle().fill(on ? AnyShapeStyle(Theme.glow) : AnyShapeStyle(.primary.opacity(0.08)))
                Image(systemName: "powerplug.fill")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(on ? .white : .secondary)
            }
            .frame(width: 30, height: 30)
            .shadow(color: on ? Theme.on.opacity(0.45) : .clear, radius: 6)
            .animation(.easeOut(duration: 0.2), value: on)

            VStack(alignment: .leading, spacing: 1) {
                if edit.active {
                    TextField(row.plug.name, text: $edit.text)
                        .textFieldStyle(.plain)
                        .font(.system(size: 13, weight: .medium))
                        .onSubmit { state.rename(row.id, to: edit.text); edit.active = false }
                        .onExitCommand { edit.active = false }
                } else {
                    Text(row.plug.displayName)
                        .font(.system(size: 13, weight: .medium))
                        .lineLimit(1)
                        .onTapGesture(count: 2, perform: startRenaming)
                        .help("Double-click to rename")
                }
                Text(row.error ?? (row.isOn == nil ? "Checking…" : row.plug.ip))
                    .font(.system(size: 10.5))
                    .foregroundStyle(row.error == nil ? AnyShapeStyle(.secondary) : AnyShapeStyle(.orange))
                    .lineLimit(1)
            }
            Spacer()
            if row.busy {
                ProgressView().controlSize(.small)
            }
            Toggle("", isOn: Binding(get: { on }, set: { state.set(row.id, on: $0) }))
                .toggleStyle(.switch)
                .labelsHidden()
                .tint(Theme.on)
                .disabled(row.busy)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        .contextMenu {
            Button("Rename…", action: startRenaming)
            if row.plug.alias != nil {
                Button("Use the app's name (\(row.plug.name))") { state.rename(row.id, to: "") }
            }
        }
    }

    private func startRenaming() {
        edit.text = row.plug.displayName
        edit.active = true
    }
}

/// Plain ObservableObject instead of @State: @State is a macro on newer SDKs
/// and the Command Line Tools ship without SwiftUI's macro plugin.
private final class EditState: ObservableObject {
    @Published var active = false
    @Published var text = ""
}

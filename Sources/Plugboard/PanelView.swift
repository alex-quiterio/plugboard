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
                plugList
            }
            Divider().opacity(0.5)
            footer
        }
        .padding(14)
        .frame(width: 300)
        .background(PanelAnchor())
        // The panel opens with focus on its first button, drawing a stray ring around "All off".
        .focusEffectDisabled()
        .onAppear {
            state.reload()
            state.refresh()
        }
    }

    /// Past a handful of plugs the list scrolls instead of running off the screen.
    @ViewBuilder private var plugList: some View {
        let list = VStack(spacing: 6) {
            ForEach(state.rows) { row in PlugRow(row: row) }
        }
        if state.rows.count > Self.visibleRows {
            ScrollView { list }
                .frame(height: CGFloat(Self.visibleRows) * 52)
                .scrollIndicators(.automatic)
        } else {
            list
        }
    }

    private static let visibleRows = 7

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
                Button(action: state.allOff) {
                    Label("All off", systemImage: "power")
                        .font(.system(size: 11, weight: .semibold))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(!state.anyOn)
                .help("Turn every plug off")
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
            .tint(Theme.on)
            Spacer()
            Button { state.reload(); state.refresh() } label: { Image(systemName: "arrow.clockwise") }
                .buttonStyle(.borderless)
                .help("Refresh (⌘R)")
                .keyboardShortcut("r")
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
    @StateObject private var ui = RowState()

    private var on: Bool { row.isOn == true }
    /// Asked and got no answer: the switch shows a guess, so the row steps back.
    private var unreachable: Bool { row.isOn == nil && row.error != nil }

    private var status: String {
        if let error = row.error { return error }
        switch row.isOn {
        case .some(true): return "On"
        case .some(false): return "Off"
        case .none: return "Checking…"
        }
    }

    var body: some View {
        HStack(spacing: 10) {
            Button { state.set(row.id, on: !on) } label: { icon }
                .buttonStyle(.plain)
                .disabled(row.busy)
                .help(on ? "Turn off" : "Turn on")

            VStack(alignment: .leading, spacing: 1) {
                if ui.renaming {
                    TextField(row.plug.name, text: $ui.text)
                        .textFieldStyle(.plain)
                        .font(.system(size: 13, weight: .medium))
                        .onSubmit { state.rename(row.id, to: ui.text); ui.renaming = false }
                        .onExitCommand { ui.renaming = false }
                } else {
                    Text(row.plug.displayName)
                        .font(.system(size: 13, weight: .medium))
                        .lineLimit(1)
                        .onTapGesture(count: 2, perform: startRenaming)
                        .help("Double-click to rename")
                }
                Text(status)
                    .font(.system(size: 10.5))
                    .foregroundStyle(row.error == nil ? AnyShapeStyle(.secondary) : AnyShapeStyle(.orange))
                    .lineLimit(1)
                    .help(row.error.map { "\($0) (\(row.plug.ip))" } ?? row.plug.ip)
            }
            Spacer(minLength: 4)
            Toggle("", isOn: Binding(get: { on }, set: { state.set(row.id, on: $0) }))
                .toggleStyle(.switch)
                .labelsHidden()
                .tint(Theme.on)
                .disabled(row.busy)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(
            .primary.opacity(ui.hovering ? 0.08 : 0.04),
            in: RoundedRectangle(cornerRadius: 11, style: .continuous)
        )
        .opacity(unreachable ? 0.6 : 1)
        .onHover { ui.hovering = $0 }
        .animation(.easeOut(duration: 0.15), value: ui.hovering)
        .contextMenu {
            Button(on ? "Turn off" : "Turn on") { state.set(row.id, on: !on) }
                .disabled(row.busy)
            Divider()
            Button("Rename…", action: startRenaming)
            if row.plug.alias != nil {
                Button("Use the app's name (\(row.plug.name))") { state.rename(row.id, to: "") }
            }
            Button("Copy IP address (\(row.plug.ip))") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(row.plug.ip, forType: .string)
            }
        }
    }

    /// The plug glyph doubles as a big switch; the spinner sits on it so nothing shifts.
    private var icon: some View {
        ZStack {
            Circle().fill(on ? AnyShapeStyle(Theme.glow) : AnyShapeStyle(.primary.opacity(0.08)))
            if row.busy {
                ProgressView().controlSize(.small).tint(on ? .white : nil)
            } else {
                Image(systemName: "powerplug.fill")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(on ? .white : .secondary)
            }
        }
        .frame(width: 30, height: 30)
        .contentShape(Circle())
        .shadow(color: on ? Theme.on.opacity(0.45) : .clear, radius: 6)
        .animation(.easeOut(duration: 0.2), value: on)
    }

    private func startRenaming() {
        ui.text = row.plug.displayName
        ui.renaming = true
    }
}

/// Plain ObservableObject instead of @State: @State is a macro on newer SDKs
/// and the Command Line Tools ship without SwiftUI's macro plugin.
private final class RowState: ObservableObject {
    @Published var renaming = false
    @Published var text = ""
    @Published var hovering = false
}

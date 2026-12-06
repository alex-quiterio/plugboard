import AppKit
import PlugboardCore
import ServiceManagement
import SwiftUI

struct PlugboardApp: App {
    @StateObject private var state = AppState()

    var body: some Scene {
        MenuBarExtra {
            PanelView()
                .environmentObject(state)
        } label: {
            Image(systemName: state.anyOn ? "powerplug.fill" : "powerplug")
        }
        .menuBarExtraStyle(.window)
    }
}

/// The plugs and what we last heard from each. Every plug gets its own serial queue:
/// they accept one connection at a time.
@MainActor
final class AppState: ObservableObject {
    struct Row: Identifiable {
        var plug: Plug
        var isOn: Bool?
        var busy = false
        var error: String?
        var id: String { plug.id }
    }

    @Published private(set) var rows: [Row] = []
    @Published private(set) var launchAtLogin = SMAppService.mainApp.status == .enabled

    var anyOn: Bool { rows.contains { $0.isOn == true } }
    /// Every plug timed out: most likely macOS is blocking local network access for the app.
    var looksBlocked: Bool { !rows.isEmpty && rows.allSatisfy { $0.error == TuyaError.timeout.description } }
    var onCount: Int { rows.filter { $0.isOn == true }.count }

    private var queues: [String: DispatchQueue] = [:]

    init() {
        reload()
        refresh()
        Discovery.listenForever { [weak self] found in
            Task { @MainActor in self?.heard(found) }
        }
        // Keep the menu bar icon honest when plugs are switched from the phone.
        Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
    }

    /// Re-reads plugs.json, keeping what we know about plugs already listed.
    func reload() {
        let old = Dictionary(uniqueKeysWithValues: rows.map { ($0.id, $0) })
        rows = Store.load().map { plug in
            var row = old[plug.id] ?? Row(plug: plug)
            row.plug = plug
            return row
        }
    }

    func refresh() {
        for row in rows where !row.busy { fetch(row.plug) }
    }

    func set(_ id: String, on: Bool) {
        guard let i = rows.firstIndex(where: { $0.id == id }) else { return }
        let plug = rows[i].plug
        rows[i].busy = true
        rows[i].isOn = on // optimistic: the switch moves at once
        queue(for: id).async { [weak self] in
            let result = Result { try Plugs.set(plug, on: on) }
            Task { @MainActor in self?.apply(id, result.map { Optional($0) }, afterSwitch: true) }
        }
    }

    func rename(_ id: String, to name: String) {
        try? Store.rename(id, to: name)
        reload()
    }

    func allOff() {
        for row in rows where row.isOn != false { set(row.id, on: false) }
    }

    func setLaunchAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            NSLog("Plugboard: launch at login failed: \(error)")
        }
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }

    private func fetch(_ plug: Plug) {
        queue(for: plug.id).async { [weak self] in
            let result = Result { try Plugs.isOn(plug) }
            Task { @MainActor in self?.apply(plug.id, result) }
        }
    }

    private func apply(_ id: String, _ result: Result<Bool?, Error>, afterSwitch: Bool = false) {
        guard let i = rows.firstIndex(where: { $0.id == id }) else { return }
        rows[i].busy = false
        switch result {
        case .success(let on):
            rows[i].isOn = on
            rows[i].error = nil
        case .failure(let error):
            rows[i].error = (error as? TuyaError)?.description ?? error.localizedDescription
            if afterSwitch {
                fetch(rows[i].plug) // the optimistic switch may be wrong: ask
            } else {
                rows[i].isOn = nil
            }
        }
        reload() // picks up a new address the retry may have saved
    }

    /// A plug announced itself: note a new address.
    private func heard(_ found: Found) {
        guard let i = rows.firstIndex(where: { $0.id == found.id }), rows[i].plug.ip != found.ip else { return }
        rows[i].plug.ip = found.ip
        Store.update(ip: found.ip, for: found.id)
    }

    private func queue(for id: String) -> DispatchQueue {
        if let q = queues[id] { return q }
        let q = DispatchQueue(label: "plugboard.\(id)")
        queues[id] = q
        return q
    }
}

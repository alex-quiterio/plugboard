import Foundation
import PlugboardCore

/// `Plugboard setup | discover | list | on <plug> | off <plug> | toggle <plug>`
enum CLI {
    static func run(_ args: [String]) -> Int32 {
        switch args.first {
        case "setup": return setup()
        case "discover": return discover()
        case "list", "status": return list()
        case "on", "off", "toggle": return switchPlug(args[0], args.dropFirst().joined(separator: " "))
        default:
            print("""
            usage: Plugboard setup              fetch your plugs' names and keys from Tuya (once)
                   Plugboard discover           show the plugs announcing themselves on this network
                   Plugboard list               show each plug and whether it is on
                   Plugboard on|off|toggle <plug>   by number or name
            """)
            return args.first == "help" ? 0 : 1
        }
    }

    // MARK: Setup

    private static func setup() -> Int32 {
        print("""
        Plugboard setup
        ───────────────
        Tuya encrypts each plug with a local key that only its cloud knows. This asks for it once,
        using a free Tuya developer project linked to your app account (see the README).
        After this, Plugboard talks to your plugs directly; nothing goes to the cloud.

        """)
        print("Data center of your Tuya project:")
        for (i, r) in TuyaCloud.regions.enumerated() { print("  \(i + 1). \(r.name)") }
        let choice = prompt("Number [1]: ")
        let region = TuyaCloud.regions[max(0, min(TuyaCloud.regions.count - 1, (Int(choice) ?? 1) - 1))]
        let clientID = prompt("Access ID / Client ID: ")
        guard let raw = getpass("Access Secret / Client Secret (hidden): ") else { return 1 }
        let secret = String(cString: raw).trimmingCharacters(in: .whitespaces)
        guard !clientID.isEmpty, !secret.isEmpty else { print("Both are needed."); return 1 }

        print("\nListening for plugs on this network (10 s)…")
        var found: [String: Found] = [:]
        Discovery.listen(for: 10) { found[$0.id] = $0 }
        guard !found.isEmpty else {
            print("No plugs heard. Are you on the same Wi-Fi as them?")
            return 1
        }
        print("Heard \(found.count): \(found.values.map(\.ip).sorted().joined(separator: ", "))\n")

        var cloud = TuyaCloud(baseURL: region.url, clientID: clientID, secret: secret)
        do { try cloud.login() } catch {
            print("Couldn't sign in to Tuya: \(error)")
            print("Check the Access ID and Secret, and that the data center matches your project.")
            return 1
        }

        var plugs = Store.load()
        for f in found.values.sorted(by: { $0.ip.compare($1.ip, options: .numeric) == .orderedAscending }) {
            do {
                let device = try cloud.device(f.id)
                let plug = Plug(id: f.id, name: device.name, ip: f.ip, key: device.key, version: f.version)
                if let i = plugs.firstIndex(where: { $0.id == f.id }) { plugs[i] = plug } else { plugs.append(plug) }
                print("  ✓ \(device.name)  (\(f.ip))")
            } catch {
                print("  ✗ \(f.ip): \(error)")
            }
        }
        if !plugs.contains(where: { found[$0.id] != nil }) {
            let linked = cloud.linkedDeviceIDs()
            print("\nNo keys fetched. Devices your Tuya project can see: "
                + (linked.isEmpty ? "none (is your app account linked under Devices → Link App Account?)"
                    : linked.map { "\($1) (\($0))" }.joined(separator: ", ")))
            return 1
        }
        do { try Store.save(plugs) } catch { print("Couldn't save: \(error)"); return 1 }
        print("\nSaved to \(Store.url.path) (readable only by you).\n")
        return list()
    }

    // MARK: Everyday

    private static func discover() -> Int32 {
        print("Listening for plugs (10 s)…")
        var found: [String: Found] = [:]
        Discovery.listen(for: 10) { found[$0.id] = $0 }
        let known = Dictionary(uniqueKeysWithValues: Store.load().map { ($0.id, $0.name) })
        for f in found.values.sorted(by: { $0.ip < $1.ip }) {
            print("\(f.ip.padding(toLength: 16, withPad: " ", startingAt: 0)) \(f.id)  v\(f.version)  \(known[f.id] ?? "(not set up)")")
        }
        if found.isEmpty { print("None heard.") }
        return 0
    }

    private static func list() -> Int32 {
        let plugs = Store.load()
        guard !plugs.isEmpty else { print("No plugs yet. Run: Plugboard setup"); return 1 }
        for (i, plug) in plugs.enumerated() {
            let state: String
            do { state = try Plugs.isOn(plug).map { $0 ? "● on " : "○ off" } ?? "?" } catch { state = "⚠︎ \(error)" }
            print("\(i + 1). \(plug.name.padding(toLength: 24, withPad: " ", startingAt: 0)) \(state)")
        }
        return 0
    }

    private static func switchPlug(_ verb: String, _ target: String) -> Int32 {
        let plugs = Store.load()
        let match = Int(target).flatMap { plugs.indices.contains($0 - 1) ? plugs[$0 - 1] : nil }
            ?? plugs.first { $0.name.localizedCaseInsensitiveCompare(target) == .orderedSame }
            ?? plugs.first { $0.name.localizedCaseInsensitiveContains(target) && !target.isEmpty }
        guard let plug = match else { print("No plug called \"\(target)\". Try: Plugboard list"); return 1 }
        do {
            let on = verb == "toggle" ? !(try Plugs.isOn(plug) ?? false) : verb == "on"
            let now = try Plugs.set(plug, on: on)
            print("\(plug.name): \(now ? "on" : "off")")
            return 0
        } catch {
            print("\(plug.name): \(error)")
            return 1
        }
    }

    private static func prompt(_ text: String) -> String {
        print(text, terminator: "")
        return (readLine() ?? "").trimmingCharacters(in: .whitespaces)
    }
}

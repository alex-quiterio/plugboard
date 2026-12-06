import Foundation
import PlugboardCore

/// `Plugboard setup | discover | list | on <plug> | off <plug> | toggle <plug>`
enum CLI {
    static func run(_ args: [String]) -> Int32 {
        switch args.first {
        case "setup": return setup(new: args.contains("--new"))
        case "forget": Credentials.forget(); print("Forgot the saved Tuya project."); return 0
        case "discover": return discover()
        case "list", "status": return list()
        case "on", "off", "toggle": return switchPlug(args[0], args.dropFirst().joined(separator: " "))
        case "rename": return rename(Array(args.dropFirst()))
        default:
            print("""
            usage: Plugboard setup              fetch your plugs' names and keys from Tuya
                   Plugboard setup --new        …asking again for the Tuya project (Access ID and Secret)
                   Plugboard forget             remove the saved Access ID and Secret
                   Plugboard discover           show the plugs announcing themselves on this network
                   Plugboard list               show each plug and whether it is on
                   Plugboard on|off|toggle <plug>   by number or name
                   Plugboard rename <number> <new name>   (no name: back to the app's name)
            """)
            return args.first == "help" ? 0 : 1
        }
    }

    // MARK: Setup

    private static func setup(new: Bool) -> Int32 {
        print("""
        Plugboard setup
        ───────────────
        Tuya encrypts each plug with a local key that only its cloud knows. This asks for it once,
        using a free Tuya developer project linked to your app account (see the README).
        After this, Plugboard talks to your plugs directly; nothing goes to the cloud.

        """)
        let account: CloudAccount
        let secret: String
        let saved = new ? nil : Credentials.load()
        if let saved {
            account = saved.account
            secret = saved.secret
            let region = TuyaCloud.regions.first { $0.code == account.region }?.name ?? account.region
            print("Using your saved Tuya project: \(region), Access ID \(account.clientID.prefix(6))…")
            print("(To use another one: Plugboard setup --new)")
        } else {
            print("Data center of your Tuya project:")
            for (i, r) in TuyaCloud.regions.enumerated() { print("  \(i + 1). \(r.name)") }
            let choice = prompt("Number [1]: ")
            let region = TuyaCloud.regions[max(0, min(TuyaCloud.regions.count - 1, (Int(choice) ?? 1) - 1))]
            let clientID = prompt("Access ID / Client ID: ")
            guard let raw = getpass("Access Secret / Client Secret (hidden): ") else { return 1 }
            secret = String(cString: raw).trimmingCharacters(in: .whitespaces)
            guard !clientID.isEmpty, !secret.isEmpty else { print("Both are needed."); return 1 }
            account = CloudAccount(region: region.code, clientID: clientID)
        }
        guard let regionURL = TuyaCloud.regions.first(where: { $0.code == account.region })?.url else {
            print("Unknown data center \(account.region). Run: Plugboard setup --new")
            return 1
        }

        print("\nListening for plugs on this network (10 s)…")
        var found: [String: Found] = [:]
        Discovery.listen(for: 10) { found[$0.id] = $0 }
        guard !found.isEmpty else {
            print("No plugs heard. Are you on the same Wi-Fi as them?")
            return 1
        }
        print("Heard \(found.count): \(found.values.map(\.ip).sorted().joined(separator: ", "))\n")

        var cloud = TuyaCloud(baseURL: regionURL, clientID: account.clientID, secret: secret)
        do { try cloud.login() } catch {
            print("Couldn't sign in to Tuya: \(error)")
            print(saved == nil
                ? "Check the Access ID and Secret, and that the data center matches your project."
                : "The saved Access ID and Secret were refused. Run: Plugboard setup --new")
            return 1
        }
        if saved == nil {
            do {
                try Credentials.save(account, secret: secret)
                print("Saved the Access ID, and the Secret in your Keychain: next time setup won't ask.\n")
            } catch {
                print("\(error); you'll be asked again next time.\n")
            }
        }

        var plugs = Store.load()
        for f in found.values.sorted(by: { $0.ip.compare($1.ip, options: .numeric) == .orderedAscending }) {
            do {
                let device = try cloud.device(f.id)
                var plug = Plug(id: f.id, name: device.name, ip: f.ip, key: device.key, version: f.version)
                if let i = plugs.firstIndex(where: { $0.id == f.id }) {
                    plug.alias = plugs[i].alias // your own name survives a new setup
                    plugs[i] = plug
                } else {
                    plugs.append(plug)
                }
                print("  ✓ \(plug.displayName)  (\(f.ip))")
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
        let known = Dictionary(uniqueKeysWithValues: Store.load().map { ($0.id, $0.displayName) })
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
            print("\(i + 1). \(plug.displayName.padding(toLength: 24, withPad: " ", startingAt: 0)) \(state)")
        }
        return 0
    }

    private static func switchPlug(_ verb: String, _ target: String) -> Int32 {
        let plugs = Store.load()
        guard let plug = Plug.find(target, in: plugs) else { print("No plug called \"\(target)\". Try: Plugboard list"); return 1 }
        do {
            let on = verb == "toggle" ? !(try Plugs.isOn(plug) ?? false) : verb == "on"
            let now = try Plugs.set(plug, on: on)
            print("\(plug.displayName): \(now ? "on" : "off")")
            return 0
        } catch {
            print("\(plug.displayName): \(error)")
            return 1
        }
    }

    private static func rename(_ args: [String]) -> Int32 {
        let plugs = Store.load()
        guard let target = args.first, let plug = Plug.find(target, in: plugs) else {
            print("usage: Plugboard rename <number> <new name>   (see: Plugboard list)")
            return 1
        }
        let alias = args.dropFirst().joined(separator: " ")
        do { try Store.rename(plug.id, to: alias) } catch { print("Couldn't save: \(error)"); return 1 }
        print(alias.isEmpty ? "\(plug.displayName) → \(plug.name) (the app's name)" : "\(plug.displayName) → \(alias)")
        return 0
    }

    private static func prompt(_ text: String) -> String {
        print(text, terminator: "")
        return (readLine() ?? "").trimmingCharacters(in: .whitespaces)
    }
}

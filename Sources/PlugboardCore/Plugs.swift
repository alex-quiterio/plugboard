import Foundation

/// A plug Plugboard knows: what setup learned from Tuya once, plus its current address.
public struct Plug: Codable, Identifiable, Hashable, Sendable {
    public var id: String
    public var name: String
    public var ip: String
    public var key: String
    public var version: String
    /// Your own name for it in Plugboard. `name` is the one from the Tuya / Smart Life app.
    public var alias: String?

    public var displayName: String { alias.flatMap { $0.isEmpty ? nil : $0 } ?? name }

    public init(id: String, name: String, ip: String, key: String, version: String, alias: String? = nil) {
        self.id = id
        self.name = name
        self.ip = ip
        self.key = key
        self.version = version
        self.alias = alias
    }

    /// Matches "2" (position in `plugs`, from 1), an exact name, or a part of one.
    public static func find(_ target: String, in plugs: [Plug]) -> Plug? {
        let target = target.trimmingCharacters(in: .whitespaces)
        guard !target.isEmpty else { return nil }
        if let n = Int(target) { return plugs.indices.contains(n - 1) ? plugs[n - 1] : nil }
        return plugs.first { $0.displayName.localizedCaseInsensitiveCompare(target) == .orderedSame }
            ?? plugs.first { $0.name.localizedCaseInsensitiveCompare(target) == .orderedSame }
            ?? plugs.first { $0.displayName.localizedCaseInsensitiveContains(target) }
    }
}

/// The plug list lives in ~/Library/Application Support/Plugboard/plugs.json, readable only by you
/// (it holds the local keys).
public enum Store {
    public static let url = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/Plugboard/plugs.json")

    public static func load() -> [Plug] {
        guard let data = try? Data(contentsOf: url) else { return [] }
        return (try? JSONDecoder().decode([Plug].self, from: data)) ?? []
    }

    public static func save(_ plugs: [Plug]) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(plugs).write(to: url, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }

    /// Gives a plug your own name; an empty one goes back to the app's name.
    public static func rename(_ id: String, to alias: String) throws {
        var plugs = load()
        guard let i = plugs.firstIndex(where: { $0.id == id }) else { return }
        let alias = alias.trimmingCharacters(in: .whitespacesAndNewlines)
        plugs[i].alias = alias.isEmpty || alias == plugs[i].name ? nil : alias
        try save(plugs)
    }

    /// Records a new address for a plug (routers hand out new ones now and then).
    public static func update(ip: String, for id: String) {
        var plugs = load()
        guard let i = plugs.firstIndex(where: { $0.id == id }), plugs[i].ip != ip else { return }
        plugs[i].ip = ip
        try? save(plugs)
    }
}

/// Operations on one plug. If it doesn't answer, listens for its announcement once,
/// picks up a new address if it moved, and tries again.
public enum Plugs {
    public static func isOn(_ plug: Plug) throws -> Bool? {
        try withRetry(plug) { try $0.status()["1"] as? Bool }
    }

    @discardableResult
    public static func set(_ plug: Plug, on: Bool) throws -> Bool {
        try withRetry(plug) { try $0.set(on) }
    }

    private static func withRetry<T>(_ plug: Plug, _ op: (TuyaPlug) throws -> T) throws -> T {
        guard plug.version == "3.4" else {
            throw TuyaError.unsupported("Protocol \(plug.version) isn't supported yet (3.4 only)")
        }
        do {
            return try op(TuyaPlug(host: plug.ip, key: plug.key))
        } catch TuyaError.timeout, TuyaError.network {
            var moved: String?
            Discovery.listen(for: 6) { if $0.id == plug.id { moved = $0.ip } }
            guard let ip = moved, ip != plug.ip else { throw TuyaError.timeout }
            Store.update(ip: ip, for: plug.id)
            return try op(TuyaPlug(host: ip, key: plug.key))
        }
    }
}

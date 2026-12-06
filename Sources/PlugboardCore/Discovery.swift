import CryptoKit
import Darwin
import Foundation

/// A plug announcing itself on the network.
public struct Found: Hashable, Sendable {
    public let id: String
    public let ip: String
    public let version: String
}

/// Tuya devices broadcast who they are on UDP port 6667 every few seconds, encrypted with a key
/// that is the same for every device. This reads those announcements, so we learn each plug's
/// id, address and protocol version without asking anyone.
public enum Discovery {
    static let broadcastKey = Data(Insecure.MD5.hash(data: Data("yGAdlopoPVldABfn".utf8)))

    public static func decode(_ packet: Data) -> Found? {
        // 16-byte header + 4-byte return code, then the ciphertext, then CRC and suffix (8 bytes).
        guard packet.count > 28, packet.u32(at: 0) == Frame.prefix, (packet.count - 28) % 16 == 0,
              let plain = try? Crypto.aes(packet.subdata(in: 20..<packet.count - 8), key: broadcastKey, encrypt: false),
              let json = try? JSONSerialization.jsonObject(with: plain) as? [String: Any],
              let id = json["gwId"] as? String, let ip = json["ip"] as? String
        else { return nil }
        return Found(id: id, ip: ip, version: json["version"] as? String ?? "?")
    }

    /// Listens for `seconds`, calling `found` for every announcement (repeats included).
    public static func listen(for seconds: TimeInterval, found: (Found) -> Void) {
        guard let fd = openSocket() else { return }
        defer { close(fd) }
        let deadline = Date().addingTimeInterval(seconds)
        while Date() < deadline {
            if let f = receive(fd) { found(f) }
        }
    }

    /// Listens on a background thread for as long as the app runs.
    public static func listenForever(found: @escaping @Sendable (Found) -> Void) {
        Thread.detachNewThread {
            while true {
                guard let fd = openSocket() else { sleep(30); continue }
                while true { if let f = receive(fd) { found(f) } }
            }
        }
    }

    private static func openSocket() -> Int32? {
        let fd = socket(AF_INET, SOCK_DGRAM, 0)
        guard fd >= 0 else { return nil }
        var one: Int32 = 1
        // Several listeners (the app, the command line) can share the port; broadcasts reach all of them.
        setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &one, socklen_t(MemoryLayout<Int32>.size))
        setsockopt(fd, SOL_SOCKET, SO_REUSEPORT, &one, socklen_t(MemoryLayout<Int32>.size))
        var tv = timeval(tv_sec: 1, tv_usec: 0)
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
        var addr = sockaddr_in()
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = in_port_t(6667).bigEndian
        addr.sin_addr.s_addr = INADDR_ANY
        let ok = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
        }
        guard ok == 0 else { close(fd); return nil }
        return fd
    }

    private static func receive(_ fd: Int32) -> Found? {
        var buf = [UInt8](repeating: 0, count: 2048)
        let n = recv(fd, &buf, buf.count, 0)
        guard n > 0 else { return nil }
        return decode(Data(buf[0..<n]))
    }
}

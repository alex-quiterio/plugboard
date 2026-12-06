import CommonCrypto
import CryptoKit
import Darwin
import Foundation

public enum TuyaError: Error, CustomStringConvertible {
    case network(String)
    case timeout
    case wrongKey
    case unsupported(String)
    case protocolError(String)

    public var description: String {
        switch self {
        case .network(let s): "Network: \(s)"
        case .timeout: "No answer"
        case .wrongKey: "Wrong local key"
        case .unsupported(let s): s
        case .protocolError(let s): s
        }
    }
}

/// Tuya's local protocol, version 3.4, over TCP port 6668.
///
/// Every connection starts with a session-key handshake signed with the plug's local key:
/// we send a nonce (cmd 3), the plug answers with its own nonce and an HMAC of ours (cmd 4),
/// we confirm with an HMAC of its nonce (cmd 5). The session key is AES-ECB(localKey, ourNonce ^ theirNonce).
/// After that, every message is AES-ECB with the session key and signed with HMAC-SHA256.
public final class TuyaPlug {
    public let host: String
    private let localKey: Data
    private var fd: Int32 = -1
    private var seq: UInt32 = 1
    private var sessionKey = Data()
    private var buffer = Data()

    private enum Command {
        static let sessionStart: UInt32 = 0x03, sessionResponse: UInt32 = 0x04, sessionFinish: UInt32 = 0x05
        static let status: UInt32 = 0x08, control: UInt32 = 0x0D, query: UInt32 = 0x10
    }

    public init(host: String, key: String) throws {
        guard key.utf8.count == 16 else { throw TuyaError.protocolError("A local key has 16 characters") }
        self.host = host
        localKey = Data(key.utf8)
    }

    deinit { close() }

    /// The plug's data points, e.g. ["1": true] for the relay.
    public func status() throws -> [String: Any] {
        try open()
        defer { close() }
        try send(Command.query, Data("{}".utf8))
        return try dps(receive(until: [Command.query, Command.status]))
    }

    /// Switches a data point (1 is the relay) and returns the state the plug reports back.
    @discardableResult
    public func set(_ on: Bool, dp: String = "1") throws -> Bool {
        try open()
        defer { close() }
        let json = try JSONSerialization.data(withJSONObject: [
            "protocol": 5, "t": Int(Date().timeIntervalSince1970), "data": ["dps": [dp: on]],
        ])
        try send(Command.control, Data("3.4".utf8) + Data(count: 12) + json)
        if let reply = try? receive(until: [Command.status], timeout: 2), let value = try? dps(reply)[dp] as? Bool {
            return value
        }
        // No status push: ask.
        try send(Command.query, Data("{}".utf8))
        guard let value = try dps(receive(until: [Command.query, Command.status]))[dp] as? Bool else { return on }
        return value
    }

    // MARK: Session

    private func open() throws {
        try openSocket()
        let localNonce = Data((0..<16).map { _ in Array("0123456789abcdef".utf8).randomElement()! })
        seq = 1
        do {
            try send(Command.sessionStart, localNonce, key: localKey)
            let reply = try receive(until: [Command.sessionResponse], key: localKey)
            guard reply.count >= 48 else { throw TuyaError.protocolError("Short handshake reply") }
            let remoteNonce = reply.prefix(16)
            guard reply.subdata(in: 16..<48) == Crypto.hmac(localNonce, key: localKey) else { throw TuyaError.wrongKey }
            try send(Command.sessionFinish, Crypto.hmac(remoteNonce, key: localKey), key: localKey)
            let mixed = Data(zip(localNonce, remoteNonce).map { $0 ^ $1 })
            sessionKey = try Crypto.aes(mixed, key: localKey, encrypt: true, pad: false)
        } catch TuyaError.network(let reason) where reason == "Connection closed" {
            // A plug hangs up on a handshake signed with the wrong key.
            throw TuyaError.wrongKey
        }
    }

    private func send(_ cmd: UInt32, _ plaintext: Data, key: Data? = nil) throws {
        let key = key ?? sessionKey
        let frame = Frame.pack(seq: seq, cmd: cmd, body: try Crypto.aes(plaintext, key: key, encrypt: true), key: key)
        seq += 1
        try frame.withUnsafeBytes { raw in
            var sent = 0
            while sent < frame.count {
                let n = Darwin.send(fd, raw.baseAddress! + sent, frame.count - sent, 0)
                guard n > 0 else { throw TuyaError.network(String(cString: strerror(errno))) }
                sent += n
            }
        }
    }

    /// Reads frames until one of `cmds` arrives, and returns its decrypted body. Others (heartbeats, acks) are skipped.
    private func receive(until cmds: Set<UInt32>, key: Data? = nil, timeout: TimeInterval = 5) throws -> Data {
        let key = key ?? sessionKey
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if let message = try Frame.unpack(&buffer, key: key) {
                guard cmds.contains(message.cmd) else { continue }
                return message.body.isEmpty ? Data() : try Crypto.aes(message.body, key: key, encrypt: false)
            }
            try readMore()
        }
        throw TuyaError.timeout
    }

    private func dps(_ plaintext: Data) throws -> [String: Any] {
        guard let start = plaintext.firstIndex(of: UInt8(ascii: "{")),
              let json = try JSONSerialization.jsonObject(with: plaintext[start...]) as? [String: Any]
        else { throw TuyaError.protocolError("Unreadable status") }
        if let dps = json["dps"] as? [String: Any] { return dps }
        if let dps = (json["data"] as? [String: Any])?["dps"] as? [String: Any] { return dps }
        throw TuyaError.protocolError("Status without data points")
    }

    // MARK: Socket

    private func openSocket(timeoutMs: Int32 = 3000) throws {
        close()
        var addr = sockaddr_in()
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = in_port_t(6668).bigEndian
        guard inet_pton(AF_INET, host, &addr.sin_addr) == 1 else { throw TuyaError.network("Bad address \(host)") }
        fd = socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else { throw TuyaError.network(String(cString: strerror(errno))) }
        var one: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size))

        // Connect with a timeout: non-blocking connect, then poll.
        let flags = fcntl(fd, F_GETFL)
        _ = fcntl(fd, F_SETFL, flags | O_NONBLOCK)
        let result = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.connect(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        if result != 0 {
            guard errno == EINPROGRESS else { throw TuyaError.network(String(cString: strerror(errno))) }
            var p = pollfd(fd: fd, events: Int16(POLLOUT), revents: 0)
            guard poll(&p, 1, timeoutMs) == 1 else { throw TuyaError.timeout }
            var err: Int32 = 0
            var len = socklen_t(MemoryLayout<Int32>.size)
            getsockopt(fd, SOL_SOCKET, SO_ERROR, &err, &len)
            guard err == 0 else { throw TuyaError.network(String(cString: strerror(err))) }
        }
        _ = fcntl(fd, F_SETFL, flags)

        var tv = timeval(tv_sec: 3, tv_usec: 0)
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
        setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
        buffer.removeAll()
    }

    private func readMore() throws {
        var chunk = [UInt8](repeating: 0, count: 4096)
        let n = recv(fd, &chunk, chunk.count, 0)
        if n > 0 { buffer.append(contentsOf: chunk[0..<n]); return }
        if n == 0 { throw TuyaError.network("Connection closed") }
        if errno == EAGAIN || errno == EWOULDBLOCK { throw TuyaError.timeout }
        throw TuyaError.network(String(cString: strerror(errno)))
    }

    private func close() {
        if fd >= 0 { Darwin.close(fd) }
        fd = -1
    }
}

/// The 0x55AA frame: prefix, sequence, command, length, body, HMAC-SHA256, suffix.
enum Frame {
    static let prefix: UInt32 = 0x0000_55AA
    static let suffix: UInt32 = 0x0000_AA55

    struct Message {
        let cmd: UInt32
        let body: Data
    }

    static func pack(seq: UInt32, cmd: UInt32, body: Data, key: Data) -> Data {
        var data = Data()
        for value in [prefix, seq, cmd, UInt32(body.count + 32 + 4)] { data.append(bigEndian(value)) }
        data.append(body)
        data.append(Crypto.hmac(data, key: key))
        data.append(bigEndian(suffix))
        return data
    }

    /// Takes one message off the front of `buffer`, or returns nil if more bytes are needed.
    static func unpack(_ buffer: inout Data, key: Data) throws -> Message? {
        guard buffer.count >= 16 else { return nil }
        guard buffer.u32(at: 0) == prefix else { throw TuyaError.protocolError("Bad frame") }
        let total = 16 + Int(buffer.u32(at: 12))
        guard total >= 16 + 36, total < 1 << 16 else { throw TuyaError.protocolError("Bad frame length") }
        guard buffer.count >= total else { return nil }

        let frame = Data(buffer.prefix(total))
        buffer = Data(buffer.dropFirst(total))
        guard frame.u32(at: total - 4) == suffix else { throw TuyaError.protocolError("Bad frame end") }
        guard Crypto.hmac(frame.prefix(total - 36), key: key) == frame.subdata(in: total - 36..<total - 4) else {
            throw TuyaError.wrongKey
        }
        var body = frame.subdata(in: 16..<total - 36)
        // Replies start with a 4-byte return code before the ciphertext (which is a multiple of 16 bytes).
        if body.count >= 4, (body.count - 4) % 16 == 0, body.u32(at: 0) & 0xFFFF_FF00 == 0 {
            body = body.subdata(in: 4..<body.count)
        }
        return Message(cmd: frame.u32(at: 8), body: body)
    }
}

enum Crypto {
    static func aes(_ data: Data, key: Data, encrypt: Bool, pad: Bool = true) throws -> Data {
        var out = Data(count: data.count + kCCBlockSizeAES128)
        let capacity = out.count
        var moved = 0
        let options = CCOptions(kCCOptionECBMode | (pad ? kCCOptionPKCS7Padding : 0))
        let status = out.withUnsafeMutableBytes { o in
            data.withUnsafeBytes { d in
                key.withUnsafeBytes { k in
                    CCCrypt(CCOperation(encrypt ? kCCEncrypt : kCCDecrypt), CCAlgorithm(kCCAlgorithmAES), options,
                            k.baseAddress, key.count, nil, d.baseAddress, data.count, o.baseAddress, capacity, &moved)
                }
            }
        }
        guard status == kCCSuccess else { throw TuyaError.protocolError("AES failed (\(status))") }
        return Data(out.prefix(moved))
    }

    static func hmac(_ data: Data, key: Data) -> Data {
        Data(HMAC<SHA256>.authenticationCode(for: data, using: SymmetricKey(data: key)))
    }
}

func bigEndian(_ value: UInt32) -> Data {
    withUnsafeBytes(of: value.bigEndian) { Data($0) }
}

extension Data {
    func u32(at offset: Int) -> UInt32 {
        let i = startIndex + offset
        return UInt32(self[i]) << 24 | UInt32(self[i + 1]) << 16 | UInt32(self[i + 2]) << 8 | UInt32(self[i + 3])
    }

    var hex: String { map { String(format: "%02x", $0) }.joined() }
}

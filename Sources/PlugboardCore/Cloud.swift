import CryptoKit
import Foundation

/// Tuya's cloud API, used once during setup to learn each plug's name and local key.
/// Requests are signed with HMAC-SHA256 over the client id, token, timestamp and request.
public struct TuyaCloud {
    public static let regions: [(code: String, name: String, url: String)] = [
        ("eu", "Central Europe", "https://openapi.tuyaeu.com"),
        ("weu", "Western Europe", "https://openapi-weaz.tuyaeu.com"),
        ("us", "Western America", "https://openapi.tuyaus.com"),
        ("ueaz", "Eastern America", "https://openapi-ueaz.tuyaus.com"),
        ("cn", "China", "https://openapi.tuyacn.com"),
        ("in", "India", "https://openapi.tuyain.com"),
    ]

    private let base: String
    private let clientID: String
    private let secret: String
    private var token = ""

    public init(baseURL: String, clientID: String, secret: String) {
        base = baseURL
        self.clientID = clientID
        self.secret = secret
    }

    public mutating func login() throws {
        let reply = try get("/v1.0/token?grant_type=1")
        guard let token = (reply["result"] as? [String: Any])?["access_token"] as? String else {
            throw TuyaError.protocolError("Tuya sent no access token")
        }
        self.token = token
    }

    /// The plug's name in the app and its local key.
    /// Tries the older device API, then the newer "thing" API: projects differ in which they allow.
    public func device(_ id: String) throws -> (name: String, key: String) {
        var errors: [String] = []
        for path in ["/v1.0/devices/\(id)", "/v2.0/cloud/thing/\(id)"] {
            do {
                let reply = try get(path)
                guard let result = reply["result"] as? [String: Any], let key = result["local_key"] as? String,
                      !key.isEmpty
                else { errors.append("\(path): no local key in the answer"); continue }
                return (result["name"] as? String ?? id, key)
            } catch {
                errors.append("\(path): \(error)")
            }
        }
        throw TuyaError.protocolError(errors.joined(separator: "\n      "))
    }

    /// The devices this project can see (those of the linked app accounts), for telling the user what's linked.
    public func linkedDeviceIDs() -> [String: String] {
        guard let reply = try? get("/v2.0/cloud/thing/device?page_size=20"),
              let list = reply["result"] as? [[String: Any]] else { return [:] }
        var out: [String: String] = [:]
        for d in list { if let id = d["id"] as? String { out[id] = d["name"] as? String ?? id } }
        return out
    }

    private func get(_ path: String) throws -> [String: Any] {
        let t = String(Int(Date().timeIntervalSince1970 * 1000))
        let emptyBodyHash = Data(SHA256.hash(data: Data())).hex
        let stringToSign = "GET\n\(emptyBodyHash)\n\n\(path)"
        let sign = Crypto.hmac(Data((clientID + token + t + stringToSign).utf8), key: Data(secret.utf8)).hex.uppercased()

        var request = URLRequest(url: URL(string: base + path)!, timeoutInterval: 15)
        request.setValue(clientID, forHTTPHeaderField: "client_id")
        request.setValue(sign, forHTTPHeaderField: "sign")
        request.setValue(t, forHTTPHeaderField: "t")
        request.setValue("HMAC-SHA256", forHTTPHeaderField: "sign_method")
        if !token.isEmpty { request.setValue(token, forHTTPHeaderField: "access_token") }

        var result: Result<Data, Error> = .failure(TuyaError.timeout)
        let done = DispatchSemaphore(value: 0)
        URLSession.shared.dataTask(with: request) { data, _, error in
            result = data.map { .success($0) } ?? .failure(error ?? TuyaError.timeout)
            done.signal()
        }.resume()
        done.wait()

        guard let json = try JSONSerialization.jsonObject(with: result.get()) as? [String: Any] else {
            throw TuyaError.protocolError("Unreadable answer from Tuya")
        }
        guard json["success"] as? Bool == true else {
            let code = json["code"].map { "\($0)" } ?? "?"
            throw TuyaError.protocolError("Tuya: \(json["msg"] as? String ?? "request failed") (code \(code))")
        }
        return json
    }
}

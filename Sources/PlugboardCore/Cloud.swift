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
    public func device(_ id: String) throws -> (name: String, key: String) {
        let reply = try get("/v1.0/devices/\(id)")
        guard let result = reply["result"] as? [String: Any], let key = result["local_key"] as? String else {
            throw TuyaError.protocolError("Tuya sent no local key for \(id)")
        }
        return (result["name"] as? String ?? id, key)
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

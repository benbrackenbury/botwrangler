import CryptoKit
import Foundation

/// RFC 9449 DPoP proofs with a P-256 key kept in the Keychain, matching the React Native client.
enum DPoP {
  private static let storageKey = "t3code.cloud.dpop-proof-key"

  struct PublicJWK: Codable {
    var kty = "EC"
    var crv = "P-256"
    var x: String
    var y: String
  }

  private struct PrivateJWK: Codable {
    var kty = "EC"
    var crv = "P-256"
    var x: String
    var y: String
    var d: String
  }

  static func createProof(method: String, url: String, accessToken: String? = nil) throws -> String {
    let key = try loadOrCreateKey()
    guard let htu = normalizeHtu(url) else {
      throw AppError("DPoP URL is invalid.")
    }
    let header = encodeSegment([
      "typ": "dpop+jwt",
      "alg": "ES256",
      "jwk": [
        "kty": "EC",
        "crv": "P-256",
        "x": key.publicJwk.x,
        "y": key.publicJwk.y,
      ],
    ])
    var payload: [String: Any] = [
      "htm": method.uppercased(),
      "htu": htu,
      "jti": UUID().uuidString.lowercased(),
      "iat": Int(Date().timeIntervalSince1970),
    ]
    if let accessToken {
      payload["ath"] = sha256Base64Url(Data(accessToken.utf8))
    }
    let payloadSegment = encodeSegment(payload)
    let signingInput = Data("\(header).\(payloadSegment)".utf8)
    let signature = try key.privateKey.signature(for: signingInput)
    return "\(header).\(payloadSegment).\(base64URL(signature.rawRepresentation))"
  }

  private struct LoadedKey {
    var privateKey: P256.Signing.PrivateKey
    var publicJwk: PublicJWK
  }

  private static func loadOrCreateKey() throws -> LoadedKey {
    if let stored = KeychainStore.shared.get(storageKey),
      let data = stored.data(using: .utf8),
      let jwk = try? JSONDecoder().decode(PrivateJWK.self, from: data),
      let scalar = Data(base64URL: jwk.d)
    {
      let privateKey = try P256.Signing.PrivateKey(rawRepresentation: scalar)
      let point = privateKey.publicKey.x963Representation
      let publicJwk = publicJWK(from: point)
      if publicJwk.x == jwk.x, publicJwk.y == jwk.y {
        return LoadedKey(privateKey: privateKey, publicJwk: publicJwk)
      }
    }
    let privateKey = P256.Signing.PrivateKey()
    let publicJwk = publicJWK(from: privateKey.publicKey.x963Representation)
    let stored = PrivateJWK(
      x: publicJwk.x, y: publicJwk.y, d: base64URL(privateKey.rawRepresentation))
    let encoded = try JSONEncoder().encode(stored)
    KeychainStore.shared.set(storageKey, value: String(decoding: encoded, as: UTF8.self))
    return LoadedKey(privateKey: privateKey, publicJwk: publicJwk)
  }

  private static func publicJWK(from point: Data) -> PublicJWK {
    let bytes = [UInt8](point)
    let x = Data(bytes[1..<33])
    let y = Data(bytes[33..<65])
    return PublicJWK(x: base64URL(x), y: base64URL(y))
  }

  private static func normalizeHtu(_ url: String) -> String? {
    guard var parsed = URLComponents(string: url) else { return nil }
    parsed.fragment = nil
    parsed.query = nil
    return parsed.string
  }

  private static func encodeSegment(_ value: Any) -> String {
    let data = (try? JSONSerialization.data(withJSONObject: value, options: [.sortedKeys])) ?? Data()
    return base64URL(data)
  }

  private static func sha256Base64Url(_ data: Data) -> String {
    base64URL(Data(SHA256.hash(data: data)))
  }

  private static func base64URL(_ data: Data) -> String {
    data.base64EncodedString()
      .replacingOccurrences(of: "+", with: "-")
      .replacingOccurrences(of: "/", with: "_")
      .replacingOccurrences(of: "=", with: "")
  }
}

private extension Data {
  init?(base64URL value: String) {
    var encoded = value.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
    let pad = encoded.count % 4
    if pad > 0 { encoded += String(repeating: "=", count: 4 - pad) }
    self.init(base64Encoded: encoded)
  }
}

import Foundation
import UIKit

enum Pairing {
  struct Target {
    var credential: String
    var httpBaseUrl: String
    var wsBaseUrl: String
  }

  static func resolve(input: String) throws -> Target {
    let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
    if trimmed.isEmpty { throw AppError("Enter a pairing URL or host and code.") }
    if let appLink = readPairingAppLink(trimmed) {
      return try resolvePairingURL(appLink)
    }
    if trimmed.contains("://") || trimmed.contains("/pair") || trimmed.contains("token=") {
      return try resolvePairingURL(trimmed)
    }
    throw AppError("Paste a pairing URL from t3 pair, or a t3code://pair link.")
  }

  static func resolve(host: String, code: String) throws -> Target {
    let hostText = host.trimmingCharacters(in: .whitespacesAndNewlines)
    let credential = code.trimmingCharacters(in: .whitespacesAndNewlines)
    if hostText.isEmpty { throw AppError("Enter a backend URL.") }
    if credential.isEmpty { throw AppError("Enter a pairing code.") }
    let url = try normalizeBaseURL(hostText)
    return Target(
      credential: credential,
      httpBaseUrl: httpBase(url),
      wsBaseUrl: wsBase(url)
    )
  }

  static func pair(_ target: Target) async throws -> SavedEnvironment {
    let descriptor = try await fetchDescriptor(httpBaseUrl: target.httpBaseUrl)
    let metadata = clientMetadata()
    let token: (access: String, type: SavedEnvironment.TokenType, expiresIn: TimeInterval)
    if descriptor.accessTokenRenewal, let proof = try? DPoP.createProof(
      method: "POST", url: endpoint(target.httpBaseUrl, "/oauth/token")
    ) {
      token = try await exchangeToken(
        httpBaseUrl: target.httpBaseUrl,
        credential: target.credential,
        metadata: metadata,
        dpopProof: proof
      )
    } else {
      token = try await exchangeToken(
        httpBaseUrl: target.httpBaseUrl,
        credential: target.credential,
        metadata: metadata,
        dpopProof: nil
      )
    }
    return SavedEnvironment(
      environmentId: descriptor.environmentId,
      label: descriptor.label,
      httpBaseUrl: target.httpBaseUrl,
      wsBaseUrl: target.wsBaseUrl,
      accessToken: token.access,
      tokenType: token.type,
      expiresAt: Date().addingTimeInterval(token.expiresIn),
      alwaysOn: descriptor.alwaysOn
    )
  }

  static func fetchDescriptor(httpBaseUrl: String) async throws -> EnvironmentDescriptor {
    let url = URL(string: endpoint(httpBaseUrl, "/.well-known/t3/environment"))!
    var request = URLRequest(url: url)
    request.httpMethod = "GET"
    request.setValue(Wire.orchestrationProtocolVersion, forHTTPHeaderField: Wire.orchestrationProtocolHeader)
    request.timeoutInterval = 10
    let (data, response) = try await URLSession.shared.data(for: request)
    try throwIfFailed(response, data: data)
    let object = try JSON.object(JSON.decode(data)) ?? [:]
    let capabilities = JSON.object(object["capabilities"]) ?? [:]
    guard let environmentId = JSON.string(object["environmentId"]),
      let label = JSON.string(object["label"])
    else {
      throw AppError("That host did not return an environment descriptor.")
    }
    return EnvironmentDescriptor(
      environmentId: environmentId,
      label: label,
      serverVersion: JSON.string(object["serverVersion"]),
      accessTokenRenewal: JSON.bool(capabilities["accessTokenRenewal"]) == true,
      alwaysOn: JSON.bool(object["alwaysOn"])
    )
  }

  private static func exchangeToken(
    httpBaseUrl: String,
    credential: String,
    metadata: [String: String],
    dpopProof: String?
  ) async throws -> (access: String, type: SavedEnvironment.TokenType, expiresIn: TimeInterval) {
    let url = URL(string: endpoint(httpBaseUrl, "/oauth/token"))!
    var request = URLRequest(url: url)
    request.httpMethod = "POST"
    request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
    request.setValue(Wire.orchestrationProtocolVersion, forHTTPHeaderField: Wire.orchestrationProtocolHeader)
    if let dpopProof {
      request.setValue(dpopProof, forHTTPHeaderField: "DPoP")
    }
    var fields: [String: String] = [
      "grant_type": Wire.tokenExchangeGrant,
      "subject_token": credential,
      "subject_token_type": Wire.bootstrapTokenType,
      "requested_token_type": Wire.accessTokenType,
      "client_label": metadata["label"] ?? "iPhone",
      "client_device_type": metadata["deviceType"] ?? "mobile",
      "client_os": "ios",
    ]
    request.httpBody = formBody(fields)
    request.timeoutInterval = 15
    let (data, response) = try await URLSession.shared.data(for: request)
    try throwIfFailed(response, data: data)
    let object = try JSON.object(JSON.decode(data)) ?? [:]
    guard let access = JSON.string(object["access_token"]) else {
      throw AppError("The host did not return an access token.")
    }
    let tokenType = JSON.string(object["token_type"])?.lowercased() == "dpop" ? SavedEnvironment.TokenType.dpop : .bearer
    let expiresIn = TimeInterval(JSON.int(object["expires_in"]) ?? 3600)
    return (access, tokenType, expiresIn)
  }

  static func issueSocketURL(environment: SavedEnvironment) async throws -> URL {
    var ticketURL = URL(string: endpoint(environment.httpBaseUrl, "/api/auth/websocket-ticket/rpc"))!
    var request = URLRequest(url: ticketURL)
    request.httpMethod = "POST"
    request.setValue(Wire.orchestrationProtocolVersion, forHTTPHeaderField: Wire.orchestrationProtocolHeader)
    if environment.tokenType == .dpop {
      let proof = try DPoP.createProof(
        method: "POST", url: ticketURL.absoluteString, accessToken: environment.accessToken)
      request.setValue("DPoP \(environment.accessToken)", forHTTPHeaderField: "Authorization")
      request.setValue(proof, forHTTPHeaderField: "DPoP")
    } else {
      request.setValue("Bearer \(environment.accessToken)", forHTTPHeaderField: "Authorization")
    }
    request.timeoutInterval = 10
    var (data, response) = try await URLSession.shared.data(for: request)
    if let http = response as? HTTPURLResponse, http.statusCode == 404 {
      ticketURL = URL(string: endpoint(environment.httpBaseUrl, "/api/auth/websocket-ticket"))!
      request.url = ticketURL
      if environment.tokenType == .dpop {
        let proof = try DPoP.createProof(
          method: "POST", url: ticketURL.absoluteString, accessToken: environment.accessToken)
        request.setValue(proof, forHTTPHeaderField: "DPoP")
      }
      (data, response) = try await URLSession.shared.data(for: request)
    }
    try throwIfFailed(response, data: data)
    let object = try JSON.object(JSON.decode(data)) ?? [:]
    guard let ticket = JSON.string(object["ticket"]), !ticket.isEmpty else {
      throw AppError("The host did not issue a WebSocket ticket.")
    }
    guard var socket = URLComponents(string: rpcSocketURL(environment.wsBaseUrl)) else {
      throw AppError("The WebSocket URL is invalid.")
    }
    var items = socket.queryItems ?? []
    items.append(URLQueryItem(name: "wsTicket", value: ticket))
    items.append(URLQueryItem(name: "frameParts", value: "1"))
    items.append(URLQueryItem(name: "ackWindow", value: "4"))
    items.append(URLQueryItem(name: "clientSurface", value: Wire.clientSurface))
    items.append(URLQueryItem(name: "clientOs", value: "ios"))
    items.append(URLQueryItem(name: "clientDeviceType", value: UIDevice.current.userInterfaceIdiom == .pad ? "tablet" : "phone"))
    if let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String {
      items.append(URLQueryItem(name: "clientAppVersion", value: version))
    }
    let major = Int(UIDevice.current.systemVersion.split(separator: ".").first ?? "18") ?? 18
    items.append(URLQueryItem(name: "clientOsMajorVersion", value: String(major)))
    items.append(URLQueryItem(name: "clientDeviceModel", value: UIDevice.current.model))
    socket.queryItems = items
    if environment.tokenType == .dpop {
      let upgradeURL = "\(socket.scheme == "wss" ? "https" : "http")://\(socket.host ?? "")\(socket.path.isEmpty ? "/ws" : socket.path)"
      let upgradeProof = try DPoP.createProof(method: "GET", url: upgradeURL, accessToken: ticket)
      socket.queryItems?.append(URLQueryItem(name: "dpop", value: upgradeProof))
    }
    guard let url = socket.url else { throw AppError("The WebSocket URL is invalid.") }
    return url
  }

  private static func readPairingAppLink(_ value: String) -> String? {
    guard let url = URL(string: value) else { return nil }
    let scheme = url.scheme ?? ""
    guard scheme == "t3code" || scheme.hasPrefix("t3code-") else { return nil }
    guard url.host == "pair" else { return nil }
    return url.queryParameters["pairingUrl"]
  }

  private static func resolvePairingURL(_ value: String) throws -> Target {
    guard let url = URL(string: value) else {
      throw AppError("Pairing URL is invalid.")
    }
    if let host = url.queryParameters["host"], let token = pairingToken(from: url) {
      let backend = try normalizeBaseURL(host)
      return Target(credential: token, httpBaseUrl: httpBase(backend), wsBaseUrl: wsBase(backend))
    }
    guard let token = pairingToken(from: url) else {
      throw AppError("Pairing URL is missing its token.")
    }
    return Target(credential: token, httpBaseUrl: httpBase(url), wsBaseUrl: wsBase(url))
  }

  private static func pairingToken(from url: URL) -> String? {
    if let hash = URLComponents(url: url, resolvingAgainstBaseURL: false)?.fragment,
      let token = URLComponents(string: "?\(hash)")?.queryItems?.first(where: { $0.name == "token" })?.value,
      !token.isEmpty
    {
      return token
    }
    return url.queryParameters["token"]
  }

  private static func normalizeBaseURL(_ raw: String) throws -> URL {
    let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    if trimmed.isEmpty { throw AppError("Enter a backend URL.") }
    let withScheme = trimmed.contains("://") ? trimmed : "https://\(trimmed)"
    guard var url = URL(string: withScheme) else { throw AppError("Backend URL is invalid.") }
    guard let scheme = url.scheme, ["http", "https", "ws", "wss"].contains(scheme) else {
      throw AppError("Backend URL is invalid.")
    }
    var components = URLComponents(url: url, resolvingAgainstBaseURL: false)!
    components.path = "/"
    components.query = nil
    components.fragment = nil
    guard let normalized = components.url else { throw AppError("Backend URL is invalid.") }
    return normalized
  }

  private static func httpBase(_ url: URL) -> String {
    var components = URLComponents(url: url, resolvingAgainstBaseURL: false)!
    if components.scheme == "ws" { components.scheme = "http" }
    if components.scheme == "wss" { components.scheme = "https" }
    components.path = "/"
    components.query = nil
    components.fragment = nil
    return components.url!.absoluteString
  }

  private static func wsBase(_ url: URL) -> String {
    var components = URLComponents(url: url, resolvingAgainstBaseURL: false)!
    if components.scheme == "http" { components.scheme = "ws" }
    if components.scheme == "https" { components.scheme = "wss" }
    components.path = "/"
    components.query = nil
    components.fragment = nil
    return components.url!.absoluteString
  }

  private static func rpcSocketURL(_ wsBaseUrl: String) -> String {
    var components = URLComponents(string: wsBaseUrl)!
    if components.path.isEmpty || components.path == "/" {
      components.path = "/ws"
    }
    return components.string ?? wsBaseUrl
  }

  static func endpoint(_ httpBaseUrl: String, _ path: String) -> String {
    var components = URLComponents(string: httpBaseUrl)!
    components.path = path
    components.query = nil
    components.fragment = nil
    return components.string ?? httpBaseUrl
  }

  private static func clientMetadata() -> [String: String] {
    [
      "label": UIDevice.current.name,
      "deviceType": UIDevice.current.userInterfaceIdiom == .pad ? "tablet" : "mobile",
    ]
  }

  private static func formBody(_ fields: [String: String]) -> Data {
    let allowed = CharacterSet.urlQueryAllowed.subtracting(CharacterSet(charactersIn: "&+="))
    let body = fields.map { key, value in
      let encodedKey = key.addingPercentEncoding(withAllowedCharacters: allowed) ?? key
      let encodedValue = value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
      return "\(encodedKey)=\(encodedValue)"
    }.joined(separator: "&")
    return Data(body.utf8)
  }

  private static func throwIfFailed(_ response: URLResponse, data: Data) throws {
    guard let http = response as? HTTPURLResponse else { return }
    if (200..<300).contains(http.statusCode) { return }
    let object = (try? JSON.object(JSON.decode(data))) ?? [:]
    if let message = JSON.string(object["message"]) ?? JSON.string(object["error"]) {
      throw AppError(message)
    }
    throw AppError("The host answered with HTTP \(http.statusCode).")
  }
}

private extension URL {
  var queryParameters: [String: String] {
    URLComponents(url: self, resolvingAgainstBaseURL: false)?.queryItems?.reduce(into: [:]) {
      if let value = $1.value { $0[$1.name] = value }
    } ?? [:]
  }
}

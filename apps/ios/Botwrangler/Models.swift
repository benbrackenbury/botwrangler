import Foundation

struct SavedEnvironment: Codable, Hashable, Identifiable {
  var id: String { environmentId }

  var environmentId: String
  var label: String
  var httpBaseUrl: String
  var wsBaseUrl: String
  var accessToken: String
  var tokenType: TokenType
  var expiresAt: Date?
  var alwaysOn: Bool?

  enum TokenType: String, Codable {
    case bearer
    case dpop
  }
}

struct EnvironmentDescriptor {
  var environmentId: String
  var label: String
  var serverVersion: String?
  var accessTokenRenewal: Bool
  var alwaysOn: Bool?
}

struct ServerProvider {
  var instanceId: String
  var driver: String
  var enabled: Bool
  var installed: Bool
  var status: String
  var models: [ServerModel]
  var authStatus: String?
}

struct ServerModel {
  var slug: String
  var name: String
}

struct ProjectRow: Hashable {
  var id: String
  var title: String
  var workspaceRoot: String
  var defaultInstanceId: String?
  var defaultModel: String?
  var archived: Bool
}

struct ThreadRow: Hashable {
  var id: String
  var projectId: String
  var title: String
  var status: String
  var preview: String
  var updatedAt: Date
  var archived: Bool
  var pinned: Bool
  var snoozedUntil: Date?
  var model: String?
  var instanceId: String?
}

struct ChatMessage: Hashable {
  var id: String
  var role: Role
  var text: String
  var streaming: Bool
  var type: String

  enum Role: String {
    case user
    case assistant
    case system
  }
}

struct ModelPick: Hashable {
  var instanceId: String
  var model: String
  var label: String
}

enum ConnectionStatus: Equatable {
  case idle
  case connecting
  case live
  case retrying(String)
  case failed(String)
}

enum Wire {
  static let orchestrationProtocolHeader = "x-t3-orchestration-protocol"
  static let orchestrationProtocolVersion = "2"
  static let tokenExchangeGrant = "urn:ietf:params:oauth:grant-type:token-exchange"
  static let accessTokenType = "urn:ietf:params:oauth:token-type:access_token"
  static let bootstrapTokenType = "urn:t3:params:oauth:token-type:environment-bootstrap"
  static let subscribeServerConfig = "subscribeServerConfig"
  static let subscribeShell = "orchestration.subscribeShell"
  static let subscribeThread = "orchestration.subscribeThread"
  static let dispatchCommand = "orchestration.dispatchCommand"
  static let launchThread = "orchestration.launchThread"
  static let pingFrame = "{\"_tag\":\"Ping\"}"
  static let pongFrame = "{\"_tag\":\"Pong\"}"
  static let clientSurface = "mobile"
}

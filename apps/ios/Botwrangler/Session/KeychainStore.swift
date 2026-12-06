import Foundation
import Security

final class KeychainStore: @unchecked Sendable {
  static let shared = KeychainStore()

  private let service: String
  private let catalogKey = "t3code.ios.environments"

  private init() {
    service = Bundle.main.bundleIdentifier ?? "com.t3tools.t3code"
  }

  func loadEnvironments() -> [SavedEnvironment] {
    guard let text = get(catalogKey), let data = text.data(using: .utf8) else { return [] }
    return (try? JSONDecoder().decode([SavedEnvironment].self, from: data)) ?? []
  }

  func saveEnvironments(_ environments: [SavedEnvironment]) {
    let data = (try? JSONEncoder().encode(environments)) ?? Data("[]".utf8)
    set(catalogKey, value: String(decoding: data, as: UTF8.self))
  }

  func get(_ key: String) -> String? {
    var query = baseQuery(key)
    query[kSecReturnData as String] = true
    query[kSecMatchLimit as String] = kSecMatchLimitOne
    var result: AnyObject?
    let status = SecItemCopyMatching(query as CFDictionary, &result)
    guard status == errSecSuccess, let data = result as? Data else { return nil }
    return String(decoding: data, as: UTF8.self)
  }

  func set(_ key: String, value: String) {
    let data = Data(value.utf8)
    let update = [kSecValueData as String: data] as CFDictionary
    var status = SecItemUpdate(baseQuery(key) as CFDictionary, update)
    if status == errSecItemNotFound {
      var insert = baseQuery(key)
      insert[kSecValueData as String] = data
      insert[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
      status = SecItemAdd(insert as CFDictionary, nil)
    }
    _ = status
  }

  func remove(_ key: String) {
    SecItemDelete(baseQuery(key) as CFDictionary)
  }

  private func baseQuery(_ key: String) -> [String: Any] {
    [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: service,
      kSecAttrAccount as String: key,
    ]
  }
}

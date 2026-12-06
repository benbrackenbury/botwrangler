import Foundation
import UIKit

@MainActor
final class AppStore {
  static let shared = AppStore()

  private(set) var environments: [SavedEnvironment] = []
  private(set) var sessions: [String: EnvironmentSession] = [:]
  var selectedEnvironmentId: String?
  private var observers: [ObjectIdentifier: Observer] = [:]

  private struct Observer {
    weak var owner: AnyObject?
    let handler: () -> Void
  }

  func observe(_ owner: AnyObject, _ handler: @escaping () -> Void) {
    observers[ObjectIdentifier(owner)] = Observer(owner: owner, handler: handler)
  }

  private init() {
    environments = KeychainStore.shared.loadEnvironments()
    selectedEnvironmentId = environments.first?.environmentId
    for environment in environments {
      attach(environment)
    }
  }

  var selectedSession: EnvironmentSession? {
    guard let selectedEnvironmentId else { return sessions.values.first }
    return sessions[selectedEnvironmentId]
  }

  var isEmpty: Bool { environments.isEmpty }

  func start() {
    for session in sessions.values { session.start() }
  }

  func handleOpenURL(_ url: URL) {
    let text = url.absoluteString
    Task {
      do {
        try await pair(text)
      } catch {
        NotificationCenter.default.post(
          name: .pairingFailed, object: nil, userInfo: ["message": error.localizedDescription])
      }
    }
  }

  func pair(_ input: String) async throws {
    let target = try Pairing.resolve(input: input)
    let saved = try await Pairing.pair(target)
    upsert(saved)
  }

  func pair(host: String, code: String) async throws {
    let target = try Pairing.resolve(host: host, code: code)
    let saved = try await Pairing.pair(target)
    upsert(saved)
  }

  func remove(_ environmentId: String) {
    sessions[environmentId]?.stop()
    sessions.removeValue(forKey: environmentId)
    environments.removeAll { $0.environmentId == environmentId }
    if selectedEnvironmentId == environmentId {
      selectedEnvironmentId = environments.first?.environmentId
    }
    persist()
    notify()
  }

  func select(_ environmentId: String) {
    selectedEnvironmentId = environmentId
    notify()
  }

  private func upsert(_ saved: SavedEnvironment) {
    if let index = environments.firstIndex(where: { $0.environmentId == saved.environmentId }) {
      environments[index] = saved
      sessions[saved.environmentId]?.stop()
    } else {
      environments.append(saved)
    }
    attach(saved)
    sessions[saved.environmentId]?.start()
    selectedEnvironmentId = saved.environmentId
    persist()
    notify()
  }

  private func attach(_ environment: SavedEnvironment) {
    let session = EnvironmentSession(environment: environment)
    session.onChange = { [weak self] in self?.notify() }
    sessions[environment.environmentId] = session
  }

  private func persist() {
    KeychainStore.shared.saveEnvironments(environments)
  }

  private func notify() {
    observers = observers.filter { $0.value.owner != nil }
    observers.values.forEach { $0.handler() }
  }
}

extension Notification.Name {
  static let pairingFailed = Notification.Name("Botwrangler.pairingFailed")
}

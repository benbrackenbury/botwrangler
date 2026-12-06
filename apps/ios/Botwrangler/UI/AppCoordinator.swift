import UIKit

@MainActor
final class AppCoordinator {
  private let window: UIWindow
  private var root: UIViewController?

  init(window: UIWindow) {
    self.window = window
  }

  func start() {
    AppStore.shared.observe(self) { [weak self] in self?.render() }
    render()
  }

  private func render() {
    if AppStore.shared.isEmpty {
      show(PairingViewController())
      return
    }
    if root is WorkspaceController { return }
    show(WorkspaceController())
  }

  private func show(_ controller: UIViewController) {
    root = controller
    window.rootViewController = controller
    window.backgroundColor = Theme.screen
  }
}

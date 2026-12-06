import UIKit

final class WorkspaceController: UISplitViewController, UISplitViewControllerDelegate {
  private let chats = UINavigationController(rootViewController: ThreadListViewController())
  private let settings = UINavigationController(rootViewController: SettingsViewController())
  private let tabs = UITabBarController()
  private let placeholder = UINavigationController(rootViewController: EmptyDetailViewController())

  init() {
    super.init(style: .doubleColumn)
    delegate = self
    preferredDisplayMode = .oneBesideSecondary
    preferredSplitBehavior = .tile
    minimumPrimaryColumnWidth = 280
    maximumPrimaryColumnWidth = 420
    preferredPrimaryColumnWidthFraction = 0.38

    chats.tabBarItem = UITabBarItem(
      title: "Chats", image: UIImage(systemName: "bubble.left.and.bubble.right"), tag: 0)
    settings.tabBarItem = UITabBarItem(
      title: "Settings", image: UIImage(systemName: "gearshape"), tag: 1)
    tabs.viewControllers = [chats, settings]
    tabs.tabBar.tintColor = Theme.primary

    setViewController(tabs, for: .primary)
    setViewController(placeholder, for: .secondary)
    presentsWithGesture = true
    displayModeButtonVisibility = .automatic
  }

  required init?(coder: NSCoder) { nil }

  func showThread(_ thread: ThreadRow, session: EnvironmentSession) {
    let controller = ThreadViewController(session: session, thread: thread)
    let navigation = UINavigationController(rootViewController: controller)
    showDetailViewController(navigation, sender: self)
  }

  func showNewChat(session: EnvironmentSession) {
    let controller = NewChatViewController(session: session)
    let navigation = UINavigationController(rootViewController: controller)
    navigation.modalPresentationStyle = .formSheet
    present(navigation, animated: true)
  }
}

final class EmptyDetailViewController: UIViewController {
  override func viewDidLoad() {
    super.viewDidLoad()
    view.backgroundColor = Theme.screen
    let label = UILabel()
    label.text = "Select a thread"
    label.font = Theme.bodyFont
    label.textColor = Theme.muted
    label.translatesAutoresizingMaskIntoConstraints = false
    view.addSubview(label)
    NSLayoutConstraint.activate([
      label.centerXAnchor.constraint(equalTo: view.centerXAnchor),
      label.centerYAnchor.constraint(equalTo: view.centerYAnchor),
    ])
  }
}

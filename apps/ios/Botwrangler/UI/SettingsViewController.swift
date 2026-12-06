import UIKit

final class SettingsViewController: UITableViewController {
  private enum Section: Int, CaseIterable {
    case environments
    case add
    case about
  }

  init() {
    super.init(style: .insetGrouped)
  }

  required init?(coder: NSCoder) { nil }

  override func viewDidLoad() {
    super.viewDidLoad()
    title = "Settings"
    view.backgroundColor = Theme.screen
    tableView.register(UITableViewCell.self, forCellReuseIdentifier: "cell")
    AppStore.shared.observe(self) { [weak self] in self?.tableView.reloadData() }
  }

  override func numberOfSections(in tableView: UITableView) -> Int {
    Section.allCases.count
  }

  override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
    switch Section(rawValue: section) {
    case .environments:
      return max(AppStore.shared.environments.count, 1)
    case .add, .about:
      return 1
    case nil:
      return 0
    }
  }

  override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
    switch Section(rawValue: section) {
    case .environments: return "Machines"
    case .about: return "About"
    default: return nil
    }
  }

  override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath)
    -> UITableViewCell
  {
    let cell = tableView.dequeueReusableCell(withIdentifier: "cell", for: indexPath)
    var content = cell.defaultContentConfiguration()
    cell.accessoryType = .none
    switch Section(rawValue: indexPath.section) {
    case .environments:
      if AppStore.shared.environments.isEmpty {
        content.text = "None paired"
        content.secondaryText = "Pair a host from Chats or Add machine."
      } else {
        let environment = AppStore.shared.environments[indexPath.row]
        let session = AppStore.shared.sessions[environment.environmentId]
        content.text = environment.label
        content.secondaryText = statusText(session?.status) + " · " + host(environment.httpBaseUrl)
        cell.accessoryType =
          environment.environmentId == AppStore.shared.selectedEnvironmentId ? .checkmark : .none
      }
    case .add:
      content.text = "Add machine"
      content.image = UIImage(systemName: "plus")
    case .about:
      content.text = "Botwrangler"
      content.secondaryText = versionText()
    default:
      break
    }
    cell.contentConfiguration = content
    return cell
  }

  override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
    tableView.deselectRow(at: indexPath, animated: true)
    switch Section(rawValue: indexPath.section) {
    case .environments:
      guard AppStore.shared.environments.indices.contains(indexPath.row) else { return }
      AppStore.shared.select(AppStore.shared.environments[indexPath.row].environmentId)
    case .add:
      let pairing = PairingViewController()
      let navigation = UINavigationController(rootViewController: pairing)
      navigation.modalPresentationStyle = .formSheet
      present(navigation, animated: true)
    default:
      break
    }
  }

  override func tableView(
    _ tableView: UITableView, trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath
  ) -> UISwipeActionsConfiguration? {
    guard Section(rawValue: indexPath.section) == .environments,
      AppStore.shared.environments.indices.contains(indexPath.row)
    else { return nil }
    let environment = AppStore.shared.environments[indexPath.row]
    let forget = UIContextualAction(style: .destructive, title: "Forget") { _, _, done in
      AppStore.shared.remove(environment.environmentId)
      done(true)
    }
    return UISwipeActionsConfiguration(actions: [forget])
  }

  private func statusText(_ status: ConnectionStatus?) -> String {
    switch status {
    case .live: return "Connected"
    case .connecting: return "Connecting"
    case .retrying: return "Reconnecting"
    case .failed: return "Failed"
    default: return "Idle"
    }
  }

  private func host(_ url: String) -> String {
    URL(string: url)?.host ?? url
  }

  private func versionText() -> String {
    let info = Bundle.main.infoDictionary ?? [:]
    let version = info["CFBundleShortVersionString"] as? String ?? ""
    let build = info["CFBundleVersion"] as? String ?? ""
    return "UIKit · \(version) (\(build))"
  }
}

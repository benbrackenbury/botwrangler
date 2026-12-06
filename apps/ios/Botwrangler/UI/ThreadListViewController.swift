import UIKit

final class ThreadListViewController: UITableViewController {
  private var threads: [ThreadRow] = []
  private var search = ""
  private let searchController = UISearchController(searchResultsController: nil)

  init() {
    super.init(style: .plain)
  }

  required init?(coder: NSCoder) { nil }

  override func viewDidLoad() {
    super.viewDidLoad()
    view.backgroundColor = Theme.screen
    tableView.backgroundColor = Theme.screen
    tableView.separatorInset = UIEdgeInsets(top: 0, left: 16, bottom: 0, right: 16)
    tableView.separatorColor = Theme.hairline
    tableView.register(ThreadRowCell.self, forCellReuseIdentifier: ThreadRowCell.reuseID)
    tableView.rowHeight = UITableView.automaticDimension
    tableView.estimatedRowHeight = 88
    definesPresentationContext = true
    navigationController?.navigationBar.prefersLargeTitles = false
    navigationItem.title = "Botwrangler"
    navigationItem.searchController = searchController
    navigationItem.preferredSearchBarPlacement = .integrated
    searchController.searchBar.placeholder = "Search threads"
    searchController.obscuresBackgroundDuringPresentation = false
    searchController.searchResultsUpdater = self
    navigationItem.rightBarButtonItem = UIBarButtonItem(
      image: UIImage(systemName: "square.and.pencil"), style: .plain, target: self,
      action: #selector(newChat))
    navigationItem.leftBarButtonItem = UIBarButtonItem(
      image: UIImage(systemName: "desktopcomputer"), style: .plain, target: self,
      action: #selector(pickEnvironment))
    AppStore.shared.observe(self) { [weak self] in self?.reload() }
    reload()
    refreshControl = UIRefreshControl()
    refreshControl?.addTarget(self, action: #selector(refresh), for: .valueChanged)
  }

  @objc private func refresh() {
    AppStore.shared.selectedSession?.start()
    refreshControl?.endRefreshing()
  }

  @objc private func newChat() {
    guard let session = AppStore.shared.selectedSession else { return }
    workspace()?.showNewChat(session: session)
  }

  @objc private func pickEnvironment() {
    let sheet = UIAlertController(title: "Environments", message: nil, preferredStyle: .actionSheet)
    for environment in AppStore.shared.environments {
      let selected = environment.environmentId == AppStore.shared.selectedEnvironmentId
      sheet.addAction(
        UIAlertAction(
          title: selected ? "✓ \(environment.label)" : environment.label, style: .default
        ) { _ in
          AppStore.shared.select(environment.environmentId)
        })
    }
    sheet.addAction(UIAlertAction(title: "Cancel", style: .cancel))
    sheet.popoverPresentationController?.barButtonItem = navigationItem.leftBarButtonItem
    present(sheet, animated: true)
  }

  private func reload() {
    let session = AppStore.shared.selectedSession
    let title = session?.environment.label ?? "Botwrangler"
    switch session?.status {
    case .live:
      navigationItem.title = title
    case .connecting:
      navigationItem.title = "Connecting…"
    case .retrying:
      navigationItem.title = "Reconnecting…"
    case .failed(let message):
      navigationItem.title = message
    default:
      navigationItem.title = title
    }
    let all = session?.threads ?? []
    if search.isEmpty {
      threads = all
    } else {
      let needle = search.lowercased()
      threads = all.filter {
        $0.title.lowercased().contains(needle) || $0.preview.lowercased().contains(needle)
      }
    }
    tableView.reloadData()
    if threads.isEmpty {
      tableView.backgroundView = emptyView(session)
    } else {
      tableView.backgroundView = nil
    }
  }

  private func emptyView(_ session: EnvironmentSession?) -> UIView {
    let label = UILabel()
    label.textAlignment = .center
    label.numberOfLines = 0
    label.textColor = Theme.muted
    label.font = Theme.bodyFont
    if session == nil {
      label.text = "Pair a machine to see its threads."
    } else if case .retrying(let message) = session?.status {
      label.text = message
    } else if case .connecting = session?.status {
      label.text = "Connecting…"
    } else {
      label.text = "No threads yet.\nTap + to start one."
    }
    return label
  }

  override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
    threads.count
  }

  override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath)
    -> UITableViewCell
  {
    let cell = tableView.dequeueReusableCell(withIdentifier: ThreadRowCell.reuseID, for: indexPath)
      as! ThreadRowCell
    let thread = threads[indexPath.row]
    let project = AppStore.shared.selectedSession?.projects.first { $0.id == thread.projectId }
    cell.render(thread, projectTitle: project?.title)
    return cell
  }

  override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
    tableView.deselectRow(at: indexPath, animated: true)
    guard let session = AppStore.shared.selectedSession else { return }
    let thread = threads[indexPath.row]
    if splitViewController?.isCollapsed == true {
      navigationController?.pushViewController(
        ThreadViewController(session: session, thread: thread), animated: true)
    } else {
      workspace()?.showThread(thread, session: session)
    }
  }

  override func tableView(
    _ tableView: UITableView, trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath
  ) -> UISwipeActionsConfiguration? {
    let thread = threads[indexPath.row]
    let archive = UIContextualAction(style: .normal, title: "Archive") { _, _, done in
      Task {
        try? await AppStore.shared.selectedSession?.archiveThread(thread.id)
        done(true)
      }
    }
    archive.backgroundColor = Theme.muted
    let stop = UIContextualAction(style: .destructive, title: "Stop") { _, _, done in
      Task {
        try? await AppStore.shared.selectedSession?.stopThread(thread.id)
        done(true)
      }
    }
    return UISwipeActionsConfiguration(actions: [archive, stop])
  }

  private func workspace() -> WorkspaceController? {
    splitViewController as? WorkspaceController
      ?? parent?.splitViewController as? WorkspaceController
  }
}

extension ThreadListViewController: UISearchResultsUpdating {
  func updateSearchResults(for searchController: UISearchController) {
    search = searchController.searchBar.text ?? ""
    reload()
  }
}

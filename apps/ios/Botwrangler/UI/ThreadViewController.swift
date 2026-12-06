import UIKit

final class ThreadViewController: UIViewController, UITableViewDataSource, UITableViewDelegate {
  private let session: EnvironmentSession
  private var thread: ThreadRow
  private let table = UITableView(frame: .zero, style: .plain)
  private let composer = ComposerBar()
  private var messages: [ChatMessage] = []

  init(session: EnvironmentSession, thread: ThreadRow) {
    self.session = session
    self.thread = thread
    super.init(nibName: nil, bundle: nil)
  }

  required init?(coder: NSCoder) { nil }

  override func viewDidLoad() {
    super.viewDidLoad()
    view.backgroundColor = Theme.screen
    title = thread.title
    navigationItem.largeTitleDisplayMode = .never
    navigationItem.rightBarButtonItem = UIBarButtonItem(
      image: UIImage(systemName: "ellipsis.circle"), style: .plain, target: self,
      action: #selector(more))

    table.translatesAutoresizingMaskIntoConstraints = false
    table.dataSource = self
    table.delegate = self
    table.separatorStyle = .none
    table.backgroundColor = Theme.screen
    table.keyboardDismissMode = .interactive
    table.contentInsetAdjustmentBehavior = .automatic
    table.register(MessageCell.self, forCellReuseIdentifier: MessageCell.reuseID)
    table.transform = CGAffineTransform(scaleX: 1, y: -1)
    view.addSubview(table)

    composer.translatesAutoresizingMaskIntoConstraints = false
    composer.onSend = { [weak self] text in
      Task { await self?.send(text) }
    }
    composer.onStop = { [weak self] in
      Task { try? await self?.session.stopThread(self?.thread.id ?? "") }
    }
    view.addSubview(composer)

    NSLayoutConstraint.activate([
      table.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
      table.leadingAnchor.constraint(equalTo: view.leadingAnchor),
      table.trailingAnchor.constraint(equalTo: view.trailingAnchor),
      table.bottomAnchor.constraint(equalTo: composer.topAnchor),
      composer.leadingAnchor.constraint(equalTo: view.leadingAnchor),
      composer.trailingAnchor.constraint(equalTo: view.trailingAnchor),
      composer.bottomAnchor.constraint(equalTo: view.keyboardLayoutGuide.topAnchor),
    ])

    AppStore.shared.observe(self) { [weak self] in self?.reload() }
    session.openThread(thread.id)
    reload()
  }

  override func viewDidDisappear(_ animated: Bool) {
    super.viewDidDisappear(animated)
    if isMovingFromParent {
      session.closeThread(thread.id)
    }
  }

  private func reload() {
    if let live = session.threads.first(where: { $0.id == thread.id })
      ?? session.archivedThreads.first(where: { $0.id == thread.id })
    {
      thread = live
      title = live.title
      composer.setRunning(["running", "starting", "preparing", "waiting"].contains(live.status))
    }
    messages = Array((session.messages[thread.id] ?? []).reversed())
    table.reloadData()
  }

  private func send(_ text: String) async {
    composer.clear()
    do {
      try await session.send(threadId: thread.id, text: text)
    } catch {
      presentError(error.localizedDescription)
    }
  }

  @objc private func more() {
    let sheet = UIAlertController(title: thread.title, message: thread.status, preferredStyle: .actionSheet)
    sheet.addAction(
      UIAlertAction(title: "Stop", style: .destructive) { [weak self] _ in
        Task { try? await self?.session.stopThread(self?.thread.id ?? "") }
      })
    sheet.addAction(
      UIAlertAction(title: "Archive", style: .default) { [weak self] _ in
        Task { try? await self?.session.archiveThread(self?.thread.id ?? "") }
      })
    sheet.addAction(UIAlertAction(title: "Cancel", style: .cancel))
    sheet.popoverPresentationController?.barButtonItem = navigationItem.rightBarButtonItem
    present(sheet, animated: true)
  }

  func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
    messages.count
  }

  func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
    let cell = tableView.dequeueReusableCell(withIdentifier: MessageCell.reuseID, for: indexPath)
      as! MessageCell
    cell.render(messages[indexPath.row])
    cell.contentView.transform = CGAffineTransform(scaleX: 1, y: -1)
    return cell
  }

  private func presentError(_ message: String) {
    let alert = UIAlertController(title: "Could not send", message: message, preferredStyle: .alert)
    alert.addAction(UIAlertAction(title: "OK", style: .default))
    present(alert, animated: true)
  }
}

import UIKit

final class NewChatViewController: UIViewController, UITableViewDataSource, UITableViewDelegate {
  private let session: EnvironmentSession
  private let editor = UITextView()
  private var projects: [ProjectRow] = []
  private var models: [ModelPick] = []
  private var project: ProjectRow?
  private var model: ModelPick?
  private let table = UITableView(frame: .zero, style: .insetGrouped)

  init(session: EnvironmentSession) {
    self.session = session
    super.init(nibName: nil, bundle: nil)
  }

  required init?(coder: NSCoder) { nil }

  override func viewDidLoad() {
    super.viewDidLoad()
    view.backgroundColor = Theme.screen
    title = "New chat"
    navigationItem.leftBarButtonItem = UIBarButtonItem(
      systemItem: .close, primaryAction: UIAction { [weak self] _ in
        self?.dismiss(animated: true)
      })
    navigationItem.rightBarButtonItem = UIBarButtonItem(
      title: "Send", style: .done, target: self, action: #selector(send))

    projects = session.projects.filter { !$0.archived }
    models = session.modelPicks
    project = projects.first
    if let project,
      let match = models.first(where: {
        $0.instanceId == project.defaultInstanceId && $0.model == project.defaultModel
      })
    {
      model = match
    } else {
      model = models.first
    }

    editor.font = Theme.bodyFont
    editor.textColor = Theme.foreground
    editor.backgroundColor = Theme.grouped
    editor.layer.cornerRadius = 14
    editor.layer.cornerCurve = .continuous
    editor.textContainerInset = UIEdgeInsets(top: 12, left: 8, bottom: 12, right: 8)
    editor.translatesAutoresizingMaskIntoConstraints = false
    editor.heightAnchor.constraint(equalToConstant: 160).isActive = true

    table.dataSource = self
    table.delegate = self
    table.backgroundColor = .clear
    table.translatesAutoresizingMaskIntoConstraints = false
    table.register(UITableViewCell.self, forCellReuseIdentifier: "cell")

    let stack = UIStackView(arrangedSubviews: [editor, table])
    stack.axis = .vertical
    stack.spacing = 12
    stack.translatesAutoresizingMaskIntoConstraints = false
    view.addSubview(stack)
    NSLayoutConstraint.activate([
      stack.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 12),
      stack.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16),
      stack.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),
      stack.bottomAnchor.constraint(equalTo: view.keyboardLayoutGuide.topAnchor, constant: -12),
    ])
  }

  override func viewDidAppear(_ animated: Bool) {
    super.viewDidAppear(animated)
    editor.becomeFirstResponder()
  }

  @objc private func send() {
    let text = editor.text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard let project, let model, !text.isEmpty else { return }
    navigationItem.rightBarButtonItem?.isEnabled = false
    Task {
      do {
        let title = String(text.prefix(48))
        let threadId = try await session.launchThread(
          project: project, model: model, text: text, title: title)
        let thread = ThreadRow(
          id: threadId, projectId: project.id, title: title, status: "starting", preview: text,
          updatedAt: Date(), archived: false, pinned: false, snoozedUntil: nil, model: model.model,
          instanceId: model.instanceId)
        let workspace = self.presentingWorkspace()
        let session = self.session
        dismiss(animated: true) {
          workspace?.showThread(thread, session: session)
        }
      } catch {
        navigationItem.rightBarButtonItem?.isEnabled = true
        let alert = UIAlertController(
          title: "Could not start thread", message: error.localizedDescription, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .default))
        present(alert, animated: true)
      }
    }
  }

  func numberOfSections(in tableView: UITableView) -> Int { 2 }

  func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
    section == 0 ? max(projects.count, 1) : max(models.count, 1)
  }

  func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
    section == 0 ? "Project" : "Model"
  }

  func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
    let cell = tableView.dequeueReusableCell(withIdentifier: "cell", for: indexPath)
    var content = cell.defaultContentConfiguration()
    if indexPath.section == 0 {
      if projects.isEmpty {
        content.text = "No projects on this machine"
      } else {
        let item = projects[indexPath.row]
        content.text = item.title
        content.secondaryText = item.workspaceRoot
        cell.accessoryType = item.id == project?.id ? .checkmark : .none
      }
    } else if models.isEmpty {
      content.text = "No models yet"
    } else {
      let item = models[indexPath.row]
      content.text = item.label
      cell.accessoryType = item == model ? .checkmark : .none
    }
    cell.contentConfiguration = content
    return cell
  }

  func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
    tableView.deselectRow(at: indexPath, animated: true)
    if indexPath.section == 0, projects.indices.contains(indexPath.row) {
      project = projects[indexPath.row]
    } else if models.indices.contains(indexPath.row) {
      model = models[indexPath.row]
    }
    tableView.reloadData()
  }

  private func presentingWorkspace() -> WorkspaceController? {
    presentingViewController as? WorkspaceController
      ?? presentingViewController?.splitViewController as? WorkspaceController
  }
}

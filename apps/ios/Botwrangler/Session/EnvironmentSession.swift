import Foundation

@MainActor
final class EnvironmentSession {
  let environment: SavedEnvironment
  private(set) var status: ConnectionStatus = .idle
  private(set) var threads: [ThreadRow] = []
  private(set) var archivedThreads: [ThreadRow] = []
  private(set) var projects: [ProjectRow] = []
  private(set) var providers: [ServerProvider] = []
  private(set) var messages: [String: [ChatMessage]] = [:]
  private(set) var threadTitles: [String: String] = [:]

  var onChange: (() -> Void)?

  private var client: RpcClient?
  private var shellRequest: String?
  private var threadRequests: [String: String] = [:]
  private var reconnectTask: Task<Void, Never>?

  init(environment: SavedEnvironment) {
    self.environment = environment
  }

  func start() {
    reconnectTask?.cancel()
    reconnectTask = Task { await connectLoop() }
  }

  func stop() {
    reconnectTask?.cancel()
    reconnectTask = nil
    client?.close()
    client = nil
    status = .idle
    notify()
  }

  func openThread(_ threadId: String) {
    guard threadRequests[threadId] == nil, let client else { return }
    let id = client.subscribe(
      Wire.subscribeThread,
      payload: [
        "threadId": threadId,
        "acceptBoundedSnapshot": true,
        "acceptTextDeltas": true,
      ]
    ) { [weak self] chunk in
      Task { @MainActor in
        self?.applyThreadChunk(threadId: threadId, chunk: chunk)
      }
    }
    threadRequests[threadId] = id
  }

  func closeThread(_ threadId: String) {
    if let id = threadRequests.removeValue(forKey: threadId) {
      client?.interrupt(id)
    }
  }

  func send(threadId: String, text: String) async throws {
    guard let client else { throw AppError("Not connected.") }
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return }
    let running = threads.first(where: { $0.id == threadId })?.status
    let dispatchMode: [String: Any]
    if let running, ["preparing", "starting", "running", "waiting"].contains(running) {
      dispatchMode = ["type": "queue_after_active"]
    } else {
      dispatchMode = ["type": "start_immediately"]
    }
    _ = try await client.request(
      Wire.dispatchCommand,
      payload: [
        "type": "message.dispatch",
        "commandId": UUIDString.make(),
        "threadId": threadId,
        "messageId": UUIDString.make(),
        "text": trimmed,
        "attachments": [Any](),
        "createdBy": "user",
        "creationSource": "mobile",
        "dispatchMode": dispatchMode,
      ]
    )
  }

  func stopThread(_ threadId: String) async throws {
    guard let client else { throw AppError("Not connected.") }
    _ = try await client.request(
      Wire.dispatchCommand,
      payload: [
        "type": "thread.stop",
        "commandId": UUIDString.make(),
        "threadId": threadId,
      ]
    )
  }

  func archiveThread(_ threadId: String) async throws {
    guard let client else { throw AppError("Not connected.") }
    _ = try await client.request(
      Wire.dispatchCommand,
      payload: [
        "type": "thread.archive",
        "commandId": UUIDString.make(),
        "threadId": threadId,
      ]
    )
  }

  func launchThread(project: ProjectRow, model: ModelPick, text: String, title: String) async throws -> String {
    guard let client else { throw AppError("Not connected.") }
    let result = try await client.request(
      Wire.launchThread,
      payload: [
        "commandId": UUIDString.make(),
        "projectId": project.id,
        "title": title,
        "generateTitle": true,
        "modelSelection": ["instanceId": model.instanceId, "model": model.model],
        "runtimeMode": "full-access",
        "interactionMode": "default",
        "workspaceStrategy": ["type": "root"],
        "initialMessage": [
          "text": text,
          "attachments": [Any](),
        ],
        "creationSource": "mobile",
      ]
    )
    let object = JSON.object(result) ?? [:]
    guard let threadId = JSON.string(object["threadId"]) else {
      throw AppError("The host did not return a thread.")
    }
    return threadId
  }

  var modelPicks: [ModelPick] {
    providers.filter(\.enabled).flatMap { provider in
      provider.models.map {
        ModelPick(
          instanceId: provider.instanceId,
          model: $0.slug,
          label: "\(provider.instanceId) · \($0.name)"
        )
      }
    }
  }

  private func connectLoop() async {
    var delay: TimeInterval = 1
    while !Task.isCancelled {
      status = .connecting
      notify()
      do {
        let url = try await Pairing.issueSocketURL(environment: environment)
        let client = RpcClient(url: url)
        self.client = client
        let disconnects = AsyncStream<Error?> { continuation in
          client.onDisconnect { error in
            continuation.yield(error)
            continuation.finish()
          }
        }
        try await client.connect()
        if Task.isCancelled { break }
        status = .live
        delay = 1
        notify()
        subscribeConfig(client)
        subscribeShell(client)
        for await error in disconnects {
          status = .retrying(error?.localizedDescription ?? "Disconnected.")
          notify()
          break
        }
      } catch {
        status = .retrying(error.localizedDescription)
        notify()
      }
      client?.close()
      client = nil
      shellRequest = nil
      threadRequests.removeAll()
      if Task.isCancelled { return }
      try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
      delay = min(delay * 2, 15)
    }
  }

  private func subscribeConfig(_ client: RpcClient) {
    _ = client.subscribe(
      Wire.subscribeServerConfig,
      payload: [
        "omitKeybindings": true,
        "sparseSettings": true,
        "workspaceSnapshotsOnDemand": true,
      ]
    ) { [weak self] chunk in
      Task { @MainActor in self?.applyConfigChunk(chunk) }
    }
  }

  private func subscribeShell(_ client: RpcClient) {
    shellRequest = client.subscribe(
      Wire.subscribeShell,
      payload: [
        "omitIdleSubagents": true,
        "omitOlderSettled": true,
        "acceptShellDeltas": true,
      ]
    ) { [weak self] chunk in
      Task { @MainActor in self?.applyShellChunk(chunk) }
    }
  }

  private func applyConfigChunk(_ chunk: Any) {
    let object = JSON.object(chunk) ?? [:]
    let type = JSON.string(object["type"])
    let config = JSON.object(object["config"]) ?? object
    if type == "snapshot" || type == "compactSnapshot" || JSON.array(config["providers"]) != nil {
      if let providers = JSON.array(config["providers"]) {
        self.providers = providers.compactMap(Self.parseProvider)
        notify()
      }
    }
  }

  private func applyShellChunk(_ chunk: Any) {
    let object = JSON.object(chunk) ?? [:]
    switch JSON.string(object["kind"]) {
    case "snapshot":
      let snapshot = JSON.object(object["snapshot"]) ?? [:]
      projects = (JSON.array(snapshot["projects"]) ?? []).compactMap(Self.parseProject)
      threads = (JSON.array(snapshot["threads"]) ?? []).compactMap(Self.parseThread)
      archivedThreads = (JSON.array(snapshot["archivedThreads"]) ?? []).compactMap(Self.parseThread)
      notify()
    case "thread.updated":
      if let thread = Self.parseThread(JSON.object(object["thread"]) as Any) {
        upsert(thread, location: JSON.string(object["location"]))
        notify()
      }
    case "thread.patched":
      if let id = JSON.string(object["threadId"]), let patch = JSON.object(object["patch"]) {
        patchThread(id, patch: patch, location: JSON.string(object["location"]))
        notify()
      }
    case "thread.removed":
      if let id = JSON.string(object["threadId"]) {
        threads.removeAll { $0.id == id }
        archivedThreads.removeAll { $0.id == id }
        notify()
      }
    case "project.updated":
      if let project = Self.parseProject(JSON.object(object["project"]) as Any) {
        projects.removeAll { $0.id == project.id }
        projects.append(project)
        notify()
      }
    case "project.removed":
      if let id = JSON.string(object["projectId"]) {
        projects.removeAll { $0.id == id }
        notify()
      }
    default:
      break
    }
  }

  private func applyThreadChunk(threadId: String, chunk: Any) {
    let object = JSON.object(chunk) ?? [:]
    switch JSON.string(object["kind"]) {
    case "snapshot":
      let projection = JSON.object(object["projection"]) ?? [:]
      if let title = JSON.string(JSON.object(projection["thread"])?["title"]) {
        threadTitles[threadId] = title
      }
      messages[threadId] = parseMessages(projection)
      notify()
    case "text-delta":
      let id = JSON.string(object["id"]) ?? threadId
      let chunkText = JSON.string(object["chunk"]) ?? ""
      var list = messages[threadId] ?? []
      if let index = list.lastIndex(where: { $0.id == id && $0.role == .assistant }) {
        list[index].text += chunkText
        list[index].streaming = true
      } else {
        list.append(ChatMessage(id: id, role: .assistant, text: chunkText, streaming: true, type: "assistant_message"))
      }
      messages[threadId] = list
      notify()
    case "event":
      if let event = JSON.object(object["event"]), JSON.string(event["type"]) == "turn-item.updated" {
        if let item = JSON.object(event["payload"]) {
          upsertMessage(threadId: threadId, item: item)
          notify()
        }
      }
    default:
      break
    }
  }

  private func parseMessages(_ projection: [String: Any]) -> [ChatMessage] {
    let visible = JSON.array(projection["visibleTurnItems"]) ?? JSON.array(projection["turnItems"]) ?? []
    return visible.compactMap { row in
      let object = JSON.object(row) ?? [:]
      let item = JSON.object(object["item"]) ?? object
      return Self.parseMessage(item)
    }
  }

  private func upsertMessage(threadId: String, item: [String: Any]) {
    guard let message = Self.parseMessage(item) else { return }
    var list = messages[threadId] ?? []
    if let index = list.firstIndex(where: { $0.id == message.id }) {
      list[index] = message
    } else {
      list.append(message)
    }
    messages[threadId] = list
  }

  private static func parseMessage(_ item: [String: Any]) -> ChatMessage? {
    let type = JSON.string(item["type"]) ?? ""
    let id = JSON.string(item["id"]) ?? JSON.string(item["messageId"]) ?? UUIDString.make()
    switch type {
    case "user_message":
      return ChatMessage(
        id: id, role: .user, text: JSON.string(item["text"]) ?? "", streaming: false, type: type)
    case "assistant_message":
      return ChatMessage(
        id: id, role: .assistant, text: JSON.string(item["text"]) ?? "",
        streaming: JSON.bool(item["streaming"]) == true, type: type)
    case "reasoning":
      return ChatMessage(
        id: id, role: .assistant, text: JSON.string(item["text"]) ?? "",
        streaming: JSON.bool(item["streaming"]) == true, type: type)
    default:
      if let text = JSON.string(item["text"]), !text.isEmpty {
        return ChatMessage(id: id, role: .system, text: text, streaming: false, type: type)
      }
      return nil
    }
  }

  private static func parseProvider(_ value: Any) -> ServerProvider? {
    let object = JSON.object(value) ?? [:]
    guard let instanceId = JSON.string(object["instanceId"]) else { return nil }
    let models = (JSON.array(object["models"]) ?? []).compactMap { row -> ServerModel? in
      let model = JSON.object(row) ?? [:]
      guard let slug = JSON.string(model["slug"]) else { return nil }
      return ServerModel(slug: slug, name: JSON.string(model["name"]) ?? slug)
    }
    return ServerProvider(
      instanceId: instanceId,
      driver: JSON.string(object["driver"]) ?? instanceId,
      enabled: JSON.bool(object["enabled"]) ?? true,
      installed: JSON.bool(object["installed"]) ?? true,
      status: JSON.string(object["status"]) ?? "ready",
      models: models,
      authStatus: JSON.string(JSON.object(object["auth"])?["status"])
    )
  }

  private static func parseProject(_ value: Any) -> ProjectRow? {
    let object = JSON.object(value) ?? [:]
    guard let id = JSON.string(object["id"]), let title = JSON.string(object["title"]) else {
      return nil
    }
    let selection = JSON.object(object["defaultModelSelection"])
    return ProjectRow(
      id: id,
      title: title,
      workspaceRoot: JSON.string(object["workspaceRoot"]) ?? "",
      defaultInstanceId: JSON.string(selection?["instanceId"]),
      defaultModel: JSON.string(selection?["model"]),
      archived: JSON.string(object["archivedAt"]) != nil
    )
  }

  private static func parseThread(_ value: Any) -> ThreadRow? {
    let object = JSON.object(value) ?? [:]
    guard let id = JSON.string(object["id"]) else { return nil }
    let previewObject = JSON.object(object["latestVisibleMessage"])
    let updated = parseDate(JSON.string(object["updatedAt"])) ?? Date()
    let selection = JSON.object(object["modelSelection"])
    return ThreadRow(
      id: id,
      projectId: JSON.string(object["projectId"]) ?? "",
      title: JSON.string(object["title"]).flatMap { $0.isEmpty ? nil : $0 } ?? "Untitled",
      status: JSON.string(object["status"]) ?? "idle",
      preview: JSON.string(previewObject?["text"]) ?? "",
      updatedAt: updated,
      archived: JSON.string(object["archivedAt"]) != nil,
      pinned: JSON.string(object["pinnedAt"]) != nil,
      snoozedUntil: parseDate(JSON.string(object["snoozedUntil"])),
      model: JSON.string(selection?["model"]),
      instanceId: JSON.string(object["providerInstanceId"]) ?? JSON.string(selection?["instanceId"])
    )
  }

  private static func parseDate(_ value: String?) -> Date? {
    guard let value, !value.isEmpty, value != "<null>" else { return nil }
    let formatter = ISO8601DateFormatter()
    formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    if let date = formatter.date(from: value) { return date }
    formatter.formatOptions = [.withInternetDateTime]
    return formatter.date(from: value)
  }

  private func upsert(_ thread: ThreadRow, location: String?) {
    threads.removeAll { $0.id == thread.id }
    archivedThreads.removeAll { $0.id == thread.id }
    if location == "archive" || thread.archived {
      archivedThreads.insert(thread, at: 0)
    } else {
      threads.insert(thread, at: 0)
      threads.sort { lhs, rhs in
        if lhs.pinned != rhs.pinned { return lhs.pinned }
        return lhs.updatedAt > rhs.updatedAt
      }
    }
    threadTitles[thread.id] = thread.title
  }

  private func patchThread(_ id: String, patch: [String: Any], location: String?) {
    func apply(_ thread: ThreadRow) -> ThreadRow {
      var next = thread
      if let title = JSON.string(patch["title"]) { next.title = title }
      if let status = JSON.string(patch["status"]) { next.status = status }
      if let preview = JSON.object(patch["latestVisibleMessage"]) {
        next.preview = JSON.string(preview["text"]) ?? next.preview
      }
      if let updated = Self.parseDate(JSON.string(patch["updatedAt"])) { next.updatedAt = updated }
      if patch["archivedAt"] != nil { next.archived = JSON.string(patch["archivedAt"]) != nil }
      if patch["pinnedAt"] != nil { next.pinned = JSON.string(patch["pinnedAt"]) != nil }
      return next
    }
    if let index = threads.firstIndex(where: { $0.id == id }) {
      let next = apply(threads[index])
      threads.remove(at: index)
      upsert(next, location: location)
    } else if let index = archivedThreads.firstIndex(where: { $0.id == id }) {
      let next = apply(archivedThreads[index])
      archivedThreads.remove(at: index)
      upsert(next, location: location)
    }
  }

  private func notify() {
    onChange?()
  }
}

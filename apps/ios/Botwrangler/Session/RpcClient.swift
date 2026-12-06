import Foundation

/// Effect RPC over a Botwrangler WebSocket: JSON frames tagged Request / Chunk / Exit / Ack / Ping.
final class RpcClient: NSObject, URLSessionWebSocketDelegate, @unchecked Sendable {
  private let url: URL
  private var session: URLSession?
  private var task: URLSessionWebSocketTask?
  private var nextId = 1
  private var pending: [String: Pending] = [:]
  private var streams: [String: (Any) -> Void] = [:]
  private var onClose: ((Error?) -> Void)?
  private var pingTimer: Timer?
  private var lastInbound = Date()
  private var partBuffer = ""
  private var opened = false
  private var closed = false
  private var onOpen: (() -> Void)?
  private var onOpenFailure: ((Error) -> Void)?
  private let lock = NSLock()
  private let queue = DispatchQueue(label: "com.t3tools.t3code.rpc")

  private struct Pending {
    var resume: CheckedContinuation<Any, Error>
  }

  init(url: URL) {
    self.url = url
  }

  func connect() async throws {
    try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
      queue.async {
        let config = URLSessionConfiguration.default
        config.waitsForConnectivity = false
        let session = URLSession(configuration: config, delegate: self, delegateQueue: nil)
        self.session = session
        let task = session.webSocketTask(with: self.url)
        self.task = task
        self.onOpen = { continuation.resume() }
        self.onOpenFailure = { continuation.resume(throwing: $0) }
        task.resume()
        self.listen()
        self.startPing()
        self.queue.asyncAfter(deadline: .now() + 15) {
          guard !self.opened, !self.closed else { return }
          self.finishOpen(error: AppError("Timed out waiting for the host WebSocket."))
        }
      }
    }
  }

  func urlSession(
    _ session: URLSession, webSocketTask: URLSessionWebSocketTask,
    didOpenWithProtocol _: String?
  ) {
    queue.async { self.markOpened() }
  }

  func urlSession(
    _ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?
  ) {
    queue.async {
      let reason = error ?? AppError("Disconnected.")
      if !self.opened {
        self.finishOpen(error: reason)
      }
      self.failAll(reason)
    }
  }

  func close() {
    queue.async {
      self.failAll(AppError("Disconnected."))
      self.task?.cancel(with: .goingAway, reason: nil)
      self.session?.invalidateAndCancel()
    }
  }

  func onDisconnect(_ handler: @escaping (Error?) -> Void) {
    queue.async { self.onClose = handler }
  }

  func request(_ tag: String, payload: Any = [String: Any]()) async throws -> Any {
    let id = nextRequestId()
    return try await withCheckedThrowingContinuation { continuation in
      queue.async {
        self.pending[id] = Pending(resume: continuation)
        self.send(["_tag": "Request", "id": id, "tag": tag, "payload": payload])
      }
    }
  }

  func subscribe(
    _ tag: String, payload: Any = [String: Any](), onChunk: @escaping (Any) -> Void
  ) -> String {
    let id = nextRequestId()
    queue.async {
      self.streams[id] = onChunk
      self.send(["_tag": "Request", "id": id, "tag": tag, "payload": payload])
    }
    return id
  }

  func interrupt(_ requestId: String) {
    queue.async {
      self.streams.removeValue(forKey: requestId)
      self.send(["_tag": "Interrupt", "requestId": requestId])
    }
  }

  private func nextRequestId() -> String {
    lock.lock()
    defer { lock.unlock() }
    let id = nextId
    nextId += 1
    return String(id)
  }

  private func listen() {
    task?.receive { [weak self] result in
      guard let self else { return }
      switch result {
      case .failure(let error):
        self.queue.async {
          if !self.opened {
            self.finishOpen(error: error)
          }
          self.failAll(error)
        }
      case .success(let message):
        self.queue.async {
          self.markOpened()
          self.lastInbound = Date()
          self.handle(message)
          if !self.closed { self.listen() }
        }
      }
    }
  }

  private func markOpened() {
    guard !opened else { return }
    opened = true
    lastInbound = Date()
    onOpen?()
    onOpen = nil
    onOpenFailure = nil
  }

  private func finishOpen(error: Error) {
    guard !opened else { return }
    opened = true
    onOpenFailure?(error)
    onOpen = nil
    onOpenFailure = nil
  }

  private func handle(_ message: URLSessionWebSocketTask.Message) {
    let text: String
    switch message {
    case .string(let value): text = value
    case .data(let data):
      guard let value = String(data: data, encoding: .utf8) else { return }
      text = value
    @unknown default:
      return
    }
    if text.hasPrefix("\u{1e}") {
      partBuffer += String(text.dropFirst())
      sendRaw(Wire.pongFrame)
      return
    }
    let frame = partBuffer.isEmpty ? text : partBuffer + text
    partBuffer = ""
    guard let decoded = try? JSON.decodeString(frame), let object = JSON.object(decoded) else {
      return
    }
    let tag = JSON.string(object["_tag"])
    if tag == "Pong" || tag == "Ping" {
      if tag == "Ping" { sendRaw(Wire.pongFrame) }
      return
    }
    let requestId = stringId(object["requestId"] ?? object["id"])
    if tag == "Chunk" {
      if let values = JSON.array(object["values"]) {
        for value in values {
          streams[requestId]?(value)
        }
      }
      send(["_tag": "Ack", "requestId": requestId])
      return
    }
    if tag == "Exit" {
      streams.removeValue(forKey: requestId)
      let exit = JSON.object(object["exit"]) ?? [:]
      if JSON.string(exit["_tag"]) == "Success" {
        pending.removeValue(forKey: requestId)?.resume.resume(returning: exit["value"] as Any)
      } else {
        let message = failureMessage(exit) ?? "The request failed."
        pending.removeValue(forKey: requestId)?.resume.resume(throwing: AppError(message))
      }
    }
  }

  private func failureMessage(_ exit: [String: Any]) -> String? {
    let cause = JSON.object(exit["cause"]) ?? exit
    if let message = JSON.string(cause["message"]) { return message }
    if let failures = JSON.array(JSON.object(cause["failure"])?["failures"] ?? cause["failures"]) {
      for failure in failures {
        if let message = JSON.string(JSON.object(failure)?["message"]) { return message }
      }
    }
    return JSON.string(cause["_tag"])
  }

  private func send(_ value: [String: Any]) {
    guard let text = try? JSON.encodeString(value) else { return }
    sendRaw(text)
  }

  private func sendRaw(_ text: String) {
    task?.send(.string(text)) { _ in }
  }

  private func startPing() {
    DispatchQueue.main.async {
      self.pingTimer?.invalidate()
      self.pingTimer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
        guard let self else { return }
        self.queue.async {
          if Date().timeIntervalSince(self.lastInbound) >= 5 {
            self.sendRaw(Wire.pingFrame)
          }
          if Date().timeIntervalSince(self.lastInbound) >= 20 {
            self.failAll(AppError("The host stopped responding."))
            self.task?.cancel(with: .goingAway, reason: nil)
          }
        }
      }
    }
  }

  private func failAll(_ error: Error) {
    guard !closed else { return }
    closed = true
    DispatchQueue.main.async { self.pingTimer?.invalidate() }
    let pending = pending
    self.pending.removeAll()
    streams.removeAll()
    onOpen = nil
    onOpenFailure = nil
    for item in pending.values {
      item.resume.resume(throwing: error)
    }
    onClose?(error)
    onClose = nil
  }

  private func stringId(_ value: Any?) -> String {
    if let text = value as? String { return text }
    if let number = value as? Int { return String(number) }
    if let number = value as? NSNumber { return number.stringValue }
    return ""
  }
}

import UIKit

final class ComposerBar: UIView, UITextViewDelegate {
  var onSend: ((String) -> Void)?
  var onStop: (() -> Void)?

  private let editor = UITextView()
  private let sendButton = UIButton(type: .system)
  private let placeholder = UILabel()
  private var editorHeight: NSLayoutConstraint!
  private var running = false

  override init(frame: CGRect) {
    super.init(frame: frame)
    backgroundColor = Theme.composerSurface
    let blur = UIVisualEffectView(effect: UIBlurEffect(style: .systemChromeMaterial))
    blur.translatesAutoresizingMaskIntoConstraints = false
    insertSubview(blur, at: 0)

    editor.delegate = self
    editor.font = Theme.bodyFont
    editor.textColor = Theme.foreground
    editor.backgroundColor = Theme.grouped
    editor.layer.cornerRadius = 18
    editor.layer.cornerCurve = .continuous
    editor.textContainerInset = UIEdgeInsets(top: 10, left: 10, bottom: 10, right: 10)
    editor.isScrollEnabled = false
    editor.translatesAutoresizingMaskIntoConstraints = false
    editorHeight = editor.heightAnchor.constraint(equalToConstant: 40)

    placeholder.text = "Message"
    placeholder.font = Theme.bodyFont
    placeholder.textColor = Theme.muted
    placeholder.translatesAutoresizingMaskIntoConstraints = false

    var config = UIButton.Configuration.filled()
    config.image = UIImage(systemName: "arrow.up")
    config.baseBackgroundColor = Theme.foreground
    config.baseForegroundColor = Theme.screen
    config.cornerStyle = .capsule
    sendButton.configuration = config
    sendButton.translatesAutoresizingMaskIntoConstraints = false
    sendButton.addTarget(self, action: #selector(sendTapped), for: .touchUpInside)

    addSubview(editor)
    addSubview(placeholder)
    addSubview(sendButton)
    NSLayoutConstraint.activate([
      blur.topAnchor.constraint(equalTo: topAnchor),
      blur.leadingAnchor.constraint(equalTo: leadingAnchor),
      blur.trailingAnchor.constraint(equalTo: trailingAnchor),
      blur.bottomAnchor.constraint(equalTo: bottomAnchor),
      editor.topAnchor.constraint(equalTo: topAnchor, constant: 10),
      editor.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
      editor.bottomAnchor.constraint(equalTo: safeAreaLayoutGuide.bottomAnchor, constant: -10),
      editorHeight,
      sendButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
      sendButton.bottomAnchor.constraint(equalTo: editor.bottomAnchor),
      sendButton.widthAnchor.constraint(equalToConstant: 34),
      sendButton.heightAnchor.constraint(equalToConstant: 34),
      editor.trailingAnchor.constraint(equalTo: sendButton.leadingAnchor, constant: -10),
      placeholder.leadingAnchor.constraint(equalTo: editor.leadingAnchor, constant: 16),
      placeholder.centerYAnchor.constraint(equalTo: editor.centerYAnchor),
    ])
    updateSend()
  }

  required init?(coder: NSCoder) { nil }

  var text: String {
    editor.text.trimmingCharacters(in: .whitespacesAndNewlines)
  }

  func setRunning(_ running: Bool) {
    self.running = running
    updateSend()
  }

  func clear() {
    editor.text = ""
    textViewDidChange(editor)
  }

  func textViewDidChange(_ textView: UITextView) {
    placeholder.isHidden = !textView.text.isEmpty
    let size = textView.sizeThatFits(CGSize(width: textView.bounds.width, height: 140))
    editorHeight.constant = min(max(40, size.height), 140)
    textView.isScrollEnabled = size.height > 140
    updateSend()
  }

  @objc private func sendTapped() {
    if running {
      onStop?()
      return
    }
    let value = text
    guard !value.isEmpty else { return }
    onSend?(value)
  }

  private func updateSend() {
    var config = sendButton.configuration ?? .filled()
    if running {
      config.image = UIImage(systemName: "stop.fill")
      config.baseBackgroundColor = Theme.danger
      sendButton.isEnabled = true
    } else {
      config.image = UIImage(systemName: "arrow.up")
      config.baseBackgroundColor = text.isEmpty ? Theme.border : Theme.foreground
      sendButton.isEnabled = !text.isEmpty
    }
    sendButton.configuration = config
  }
}

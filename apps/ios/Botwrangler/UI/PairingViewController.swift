import UIKit

final class PairingViewController: UIViewController, UITextViewDelegate {
  private let scroll = UIScrollView()
  private let stack = UIStackView()
  private let mark = UIImageView()
  private let titleLabel = UILabel()
  private let bodyLabel = UILabel()
  private let urlField = UITextView()
  private let hostField = UITextField()
  private let codeField = UITextField()
  private let pairButton = UIButton(configuration: .filled())
  private let scanButton = UIButton(configuration: .plain())
  private let statusLabel = UILabel()
  private var pairing = false

  override func viewDidLoad() {
    super.viewDidLoad()
    view.backgroundColor = Theme.screen
    scroll.translatesAutoresizingMaskIntoConstraints = false
    view.addSubview(scroll)
    NSLayoutConstraint.activate([
      scroll.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
      scroll.leadingAnchor.constraint(equalTo: view.leadingAnchor),
      scroll.trailingAnchor.constraint(equalTo: view.trailingAnchor),
      scroll.bottomAnchor.constraint(equalTo: view.keyboardLayoutGuide.topAnchor),
    ])

    stack.axis = .vertical
    stack.spacing = 16
    stack.translatesAutoresizingMaskIntoConstraints = false
    scroll.addSubview(stack)
    NSLayoutConstraint.activate([
      stack.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor, constant: 48),
      stack.leadingAnchor.constraint(equalTo: scroll.frameLayoutGuide.leadingAnchor, constant: 24),
      stack.trailingAnchor.constraint(equalTo: scroll.frameLayoutGuide.trailingAnchor, constant: -24),
      stack.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor, constant: -24),
      stack.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor, constant: -48),
    ])

    mark.image = UIImage(systemName: "dot.radiowaves.left.and.right")
    mark.tintColor = Theme.primary
    mark.contentMode = .scaleAspectFit
    mark.translatesAutoresizingMaskIntoConstraints = false
    mark.heightAnchor.constraint(equalToConstant: 48).isActive = true

    titleLabel.text = "Connect a machine"
    titleLabel.font = UIFont.systemFont(ofSize: 32, weight: .heavy)
    titleLabel.textColor = Theme.foreground
    titleLabel.numberOfLines = 0

    bodyLabel.text = "Run t3 pair on the host, then paste the link or scan its QR code. You can also type the host and pairing code."
    bodyLabel.font = Theme.bodyFont
    bodyLabel.textColor = Theme.muted
    bodyLabel.numberOfLines = 0

    styleTextView(urlField)
    urlField.text = ""
    urlField.delegate = self
    urlField.heightAnchor.constraint(greaterThanOrEqualToConstant: 88).isActive = true
    urlField.font = Theme.bodyFont

    styleField(hostField, placeholder: "Host, like 192.168.1.12:8787")
    hostField.keyboardType = .URL
    hostField.autocapitalizationType = .none
    hostField.autocorrectionType = .no
    styleField(codeField, placeholder: "Pairing code")
    codeField.autocapitalizationType = .allCharacters
    codeField.autocorrectionType = .no

    var pairConfig = UIButton.Configuration.filled()
    pairConfig.title = "Pair"
    pairConfig.baseBackgroundColor = Theme.foreground
    pairConfig.baseForegroundColor = Theme.screen
    pairConfig.cornerStyle = .large
    pairConfig.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
      var outgoing = incoming
      outgoing.font = UIFont.systemFont(ofSize: 17, weight: .semibold)
      return outgoing
    }
    pairButton.configuration = pairConfig
    pairButton.addTarget(self, action: #selector(pairTapped), for: .touchUpInside)

    var scanConfig = UIButton.Configuration.plain()
    scanConfig.title = "Scan QR code"
    scanConfig.image = UIImage(systemName: "qrcode.viewfinder")
    scanConfig.imagePadding = 8
    scanConfig.baseForegroundColor = Theme.primary
    scanButton.configuration = scanConfig
    scanButton.addTarget(self, action: #selector(scanTapped), for: .touchUpInside)

    statusLabel.font = Theme.secondaryFont
    statusLabel.textColor = Theme.danger
    statusLabel.numberOfLines = 0
    statusLabel.isHidden = true

    let urlCaption = caption("Pairing URL")
    let hostCaption = caption("Or host and code")
    stack.addArrangedSubview(mark)
    stack.addArrangedSubview(titleLabel)
    stack.addArrangedSubview(bodyLabel)
    stack.setCustomSpacing(28, after: bodyLabel)
    stack.addArrangedSubview(urlCaption)
    stack.addArrangedSubview(urlField)
    stack.addArrangedSubview(hostCaption)
    stack.addArrangedSubview(hostField)
    stack.addArrangedSubview(codeField)
    stack.addArrangedSubview(pairButton)
    stack.addArrangedSubview(scanButton)
    stack.addArrangedSubview(statusLabel)
    pairButton.heightAnchor.constraint(equalToConstant: 50).isActive = true

    NotificationCenter.default.addObserver(
      self, selector: #selector(pairingFailed(_:)), name: .pairingFailed, object: nil)
    if navigationController?.presentingViewController != nil {
      navigationItem.title = "Add machine"
      navigationItem.leftBarButtonItem = UIBarButtonItem(
        systemItem: .close,
        primaryAction: UIAction { [weak self] _ in
          self?.dismiss(animated: true)
        })
    }
  }

  @objc private func pairTapped() {
    let url = urlField.text.trimmingCharacters(in: .whitespacesAndNewlines)
    let host = hostField.text ?? ""
    let code = codeField.text ?? ""
    Task { await pair { store in
      if !url.isEmpty {
        try await store.pair(url)
      } else {
        try await store.pair(host: host, code: code)
      }
    } }
  }

  @objc private func scanTapped() {
    let scanner = QRScannerViewController()
    scanner.onCode = { [weak self] value in
      self?.dismiss(animated: true) {
        self?.urlField.text = value
        Task { await self?.pair { try await $0.pair(value) } }
      }
    }
    let navigation = UINavigationController(rootViewController: scanner)
    present(navigation, animated: true)
  }

  @objc private func pairingFailed(_ notification: Notification) {
    if let message = notification.userInfo?["message"] as? String {
      showError(message)
    }
  }

  private func pair(_ work: @escaping (AppStore) async throws -> Void) async {
    guard !pairing else { return }
    pairing = true
    pairButton.isEnabled = false
    statusLabel.isHidden = true
    do {
      try await work(AppStore.shared)
      if navigationController?.presentingViewController != nil {
        dismiss(animated: true)
      }
    } catch {
      showError(error.localizedDescription)
    }
    pairing = false
    pairButton.isEnabled = true
  }

  private func showError(_ message: String) {
    statusLabel.text = message
    statusLabel.isHidden = false
  }

  private func caption(_ text: String) -> UILabel {
    let label = UILabel()
    label.text = text
    label.font = Theme.captionFont
    label.textColor = Theme.muted
    return label
  }

  private func styleTextView(_ view: UITextView) {
    view.backgroundColor = Theme.grouped
    view.textColor = Theme.foreground
    view.layer.cornerRadius = 14
    view.layer.cornerCurve = .continuous
    view.textContainerInset = UIEdgeInsets(top: 12, left: 10, bottom: 12, right: 10)
    view.keyboardType = .URL
    view.autocapitalizationType = .none
    view.autocorrectionType = .no
  }

  private func styleField(_ field: UITextField, placeholder: String) {
    field.placeholder = placeholder
    field.backgroundColor = Theme.grouped
    field.textColor = Theme.foreground
    field.font = Theme.bodyFont
    field.borderStyle = .none
    field.layer.cornerRadius = 14
    field.layer.cornerCurve = .continuous
    field.heightAnchor.constraint(equalToConstant: 48).isActive = true
    let pad = UIView(frame: CGRect(x: 0, y: 0, width: 14, height: 48))
    field.leftView = pad
    field.leftViewMode = .always
    field.rightView = UIView(frame: CGRect(x: 0, y: 0, width: 14, height: 48))
    field.rightViewMode = .always
  }
}

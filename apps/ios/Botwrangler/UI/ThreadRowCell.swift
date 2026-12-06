import UIKit

final class ThreadRowCell: UITableViewCell {
  static let reuseID = "ThreadRowCell"

  private let titleLabel = UILabel()
  private let previewLabel = UILabel()
  private let metaLabel = UILabel()
  private let statusDot = UIView()

  override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
    super.init(style: style, reuseIdentifier: reuseIdentifier)
    backgroundColor = .clear
    selectionStyle = .default
    selectedBackgroundView = {
      let view = UIView()
      view.backgroundColor = Theme.grouped
      view.layer.cornerRadius = 12
      view.layer.cornerCurve = .continuous
      return view
    }()

    statusDot.translatesAutoresizingMaskIntoConstraints = false
    statusDot.layer.cornerRadius = 4
    statusDot.widthAnchor.constraint(equalToConstant: 8).isActive = true
    statusDot.heightAnchor.constraint(equalToConstant: 8).isActive = true

    titleLabel.font = UIFont.systemFont(ofSize: 16, weight: .semibold)
    titleLabel.textColor = Theme.foreground
    titleLabel.numberOfLines = 1
    previewLabel.font = Theme.secondaryFont
    previewLabel.textColor = Theme.muted
    previewLabel.numberOfLines = 2
    metaLabel.font = Theme.captionFont
    metaLabel.textColor = Theme.muted

    let header = UIStackView(arrangedSubviews: [statusDot, titleLabel])
    header.axis = .horizontal
    header.alignment = .center
    header.spacing = 8
    let stack = UIStackView(arrangedSubviews: [header, previewLabel, metaLabel])
    stack.axis = .vertical
    stack.spacing = 4
    stack.translatesAutoresizingMaskIntoConstraints = false
    contentView.addSubview(stack)
    NSLayoutConstraint.activate([
      stack.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 12),
      stack.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 16),
      stack.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -16),
      stack.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -12),
    ])
  }

  required init?(coder: NSCoder) { nil }

  func render(_ thread: ThreadRow, projectTitle: String?) {
    titleLabel.text = thread.title
    previewLabel.text = thread.preview.isEmpty ? "No messages yet" : thread.preview
    previewLabel.isHidden = false
    var meta: [String] = []
    if thread.pinned { meta.append("Pinned") }
    if let projectTitle, !projectTitle.isEmpty { meta.append(projectTitle) }
    if let model = thread.model, !model.isEmpty { meta.append(model) }
    meta.append(Self.relative(thread.updatedAt))
    metaLabel.text = meta.joined(separator: " · ")
    switch thread.status {
    case "running", "starting", "preparing", "waiting":
      statusDot.backgroundColor = Theme.working
      statusDot.isHidden = false
    case "failed":
      statusDot.backgroundColor = Theme.danger
      statusDot.isHidden = false
    default:
      statusDot.backgroundColor = .clear
      statusDot.isHidden = true
    }
  }

  private static let formatter: RelativeDateTimeFormatter = {
    let formatter = RelativeDateTimeFormatter()
    formatter.unitsStyle = .short
    return formatter
  }()

  private static func relative(_ date: Date) -> String {
    formatter.localizedString(for: date, relativeTo: Date())
  }
}

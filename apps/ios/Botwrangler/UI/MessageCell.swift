import UIKit

final class MessageCell: UITableViewCell {
  static let reuseID = "MessageCell"

  private let roleLabel = UILabel()
  private let bodyLabel = UILabel()
  private let bubble = UIView()

  override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
    super.init(style: style, reuseIdentifier: reuseIdentifier)
    backgroundColor = .clear
    selectionStyle = .none
    bubble.translatesAutoresizingMaskIntoConstraints = false
    bubble.layer.cornerRadius = 16
    bubble.layer.cornerCurve = .continuous
    contentView.addSubview(bubble)

    roleLabel.font = Theme.captionFont
    roleLabel.textColor = Theme.muted
    bodyLabel.font = Theme.bodyFont
    bodyLabel.textColor = Theme.foreground
    bodyLabel.numberOfLines = 0
    let stack = UIStackView(arrangedSubviews: [roleLabel, bodyLabel])
    stack.axis = .vertical
    stack.spacing = 4
    stack.translatesAutoresizingMaskIntoConstraints = false
    bubble.addSubview(stack)
    NSLayoutConstraint.activate([
      bubble.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 8),
      bubble.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -8),
      bubble.leadingAnchor.constraint(greaterThanOrEqualTo: contentView.leadingAnchor, constant: 16),
      bubble.trailingAnchor.constraint(lessThanOrEqualTo: contentView.trailingAnchor, constant: -16),
      bubble.widthAnchor.constraint(lessThanOrEqualTo: contentView.widthAnchor, multiplier: 0.92),
      stack.topAnchor.constraint(equalTo: bubble.topAnchor, constant: 12),
      stack.leadingAnchor.constraint(equalTo: bubble.leadingAnchor, constant: 14),
      stack.trailingAnchor.constraint(equalTo: bubble.trailingAnchor, constant: -14),
      stack.bottomAnchor.constraint(equalTo: bubble.bottomAnchor, constant: -12),
    ])
    leadingConstraint = bubble.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 16)
    trailingConstraint = bubble.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -16)
    leadingConstraint.isActive = true
  }

  private var leadingConstraint: NSLayoutConstraint!
  private var trailingConstraint: NSLayoutConstraint!

  required init?(coder: NSCoder) { nil }

  func render(_ message: ChatMessage) {
    bodyLabel.text = message.text.isEmpty && message.streaming ? "Thinking…" : message.text
    switch message.role {
    case .user:
      roleLabel.text = "You"
      bubble.backgroundColor = Theme.grouped
      leadingConstraint.isActive = false
      trailingConstraint.isActive = true
    case .assistant:
      roleLabel.text = message.type == "reasoning" ? "Reasoning" : "Agent"
      bubble.backgroundColor = Theme.card
      leadingConstraint.isActive = true
      trailingConstraint.isActive = false
    case .system:
      roleLabel.text = message.type.replacingOccurrences(of: "_", with: " ")
      bubble.backgroundColor = Theme.grouped
      leadingConstraint.isActive = true
      trailingConstraint.isActive = false
    }
    if message.streaming {
      roleLabel.textColor = Theme.working
    } else {
      roleLabel.textColor = Theme.muted
    }
  }
}

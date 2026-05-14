import UIKit

final class ReplyCommentCell: UICollectionViewCell {
    static let reuseIdentifier = "ReplyCommentCell"

    private let authorLabel = UILabel()
    private let contentLabel = UILabel()
    private let divider = UIView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        setupViews()
        setupLayout()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configure(with reply: CommentReply) {
        authorLabel.text = reply.authorName
        contentLabel.text = reply.content
    }

    private func setupViews() {
        backgroundColor = .clear
        authorLabel.font = .systemFont(ofSize: 13, weight: .medium)
        authorLabel.textColor = .secondaryLabel
        contentLabel.font = .systemFont(ofSize: 13)
        contentLabel.numberOfLines = 0
        contentLabel.textColor = .secondaryLabel
        divider.backgroundColor = .separator

        contentView.addSubview(authorLabel)
        contentView.addSubview(contentLabel)
        contentView.addSubview(divider)
    }

    private func setupLayout() {
        [authorLabel, contentLabel, divider].forEach { $0.translatesAutoresizingMaskIntoConstraints = false }
        NSLayoutConstraint.activate([
            authorLabel.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 10),
            authorLabel.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 32),
            authorLabel.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -16),

            contentLabel.topAnchor.constraint(equalTo: authorLabel.bottomAnchor, constant: 4),
            contentLabel.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 32),
            contentLabel.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -16),
            contentLabel.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -10),

            divider.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 32),
            divider.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -16),
            divider.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
            divider.heightAnchor.constraint(equalToConstant: 0.5)
        ])
    }
}

import UIKit

final class CommentCell: UICollectionViewCell {
    static let reuseIdentifier = "CommentCell"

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

    func configure(with comment: Comment) {
        authorLabel.text = comment.authorName
        contentLabel.text = comment.content
    }

    private func setupViews() {
        backgroundColor = .clear
        authorLabel.font = .systemFont(ofSize: 14, weight: .semibold)
        contentLabel.font = .systemFont(ofSize: 14)
        contentLabel.numberOfLines = 0
        divider.backgroundColor = .separator

        contentView.addSubview(authorLabel)
        contentView.addSubview(contentLabel)
        contentView.addSubview(divider)
    }

    private func setupLayout() {
        [authorLabel, contentLabel, divider].forEach { $0.translatesAutoresizingMaskIntoConstraints = false }
        NSLayoutConstraint.activate([
            authorLabel.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 12),
            authorLabel.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 16),
            authorLabel.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -16),

            contentLabel.topAnchor.constraint(equalTo: authorLabel.bottomAnchor, constant: 6),
            contentLabel.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 16),
            contentLabel.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -16),
            contentLabel.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -12),

            divider.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 16),
            divider.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -16),
            divider.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
            divider.heightAnchor.constraint(equalToConstant: 0.5)
        ])
    }
}

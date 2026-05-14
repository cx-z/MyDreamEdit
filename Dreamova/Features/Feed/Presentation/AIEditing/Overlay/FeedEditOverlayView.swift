import UIKit

final class FeedEditOverlayView: UIView {
    private let statusLabel = UILabel()
    private let controlPanelView = FeedEditControlPanelView()

    var onAction: ((FeedCardEditAction) -> Void)? {
        didSet {
            controlPanelView.onAction = onAction
        }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        setupViews()
        setupLayout()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func apply(state: FeedCardEditOverlayState) {
        isHidden = !state.isPanelVisible
        statusLabel.text = "v\(state.currentVersion) · \(state.statusText)"
        controlPanelView.apply(state: state)
    }

    private func setupViews() {
        backgroundColor = UIColor.systemBackground.withAlphaComponent(0.88)
        layer.cornerRadius = 12
        layer.masksToBounds = true

        statusLabel.font = .systemFont(ofSize: 11, weight: .medium)
        statusLabel.textColor = .label
        statusLabel.numberOfLines = 2

        addSubview(statusLabel)
        addSubview(controlPanelView)
    }

    private func setupLayout() {
        statusLabel.translatesAutoresizingMaskIntoConstraints = false
        controlPanelView.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            statusLabel.topAnchor.constraint(equalTo: topAnchor, constant: 10),
            statusLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            statusLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),

            controlPanelView.topAnchor.constraint(equalTo: statusLabel.bottomAnchor, constant: 8),
            controlPanelView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            controlPanelView.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
            controlPanelView.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -10)
        ])
    }
}
